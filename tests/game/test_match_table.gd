extends GutTest
## Стіл: картка карти, місця гравців, довге втримання, «назад». Чисті дані (look, capacity) —
## теж тут, бо картка й місця читають їх звідти.

const SetupScene: PackedScene = preload("res://game/ui/match_setup.tscn")
const CardScene: PackedScene = preload("res://game/ui/map_card.tscn")
const RIVER: String = "res://maps/river.tres"
const CROSSROADS: String = "res://maps/crossroads.tres"
const THREE_SEAT_DIR: String = "res://tests/fixtures"
const THREE_SEAT_MAP: String = "res://tests/fixtures/three_player_map.tres"

var _locale: String = ""


class SpyRouter:
	extends Node
	var calls: Array[String] = []

	func goto_main_menu() -> void:
		calls.append("menu")


func before_each() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("uk")


func after_each() -> void:
	TranslationServer.set_locale(_locale)


func _table(dir: String = "res://maps", router: Node = null) -> MatchSetup:
	var setup: MatchSetup = SetupScene.instantiate()
	setup.maps_dir = dir
	setup.router = router
	var service: Node = autofree(load("res://game/autoload/match_service.gd").new())
	setup.match_service = service
	add_child_autofree(setup)
	return setup


func _card(path: String) -> MapCard:
	var card: MapCard = CardScene.instantiate()
	add_child_autofree(card)
	card.show_map(path, load(path))
	return card


# --- BattleLook --------------------------------------------------------------

func test_weather_comes_from_the_look_file() -> void:
	assert_eq(BattleLook.own_for_map_path(RIVER).weather(), &"rain")
	assert_eq(BattleLook.own_for_map_path(CROSSROADS).weather(), &"clear")
	assert_eq(BattleLook.own_for_map_path("res://maps/ridge.tres").weather(), &"clear")
	assert_null(BattleLook.own_for_map_path(THREE_SEAT_MAP))


# --- Картка -------------------------------------------------------------------

func test_river_card_shows_name_size_players_pips_and_season() -> void:
	var card: MapCard = _card(RIVER)
	assert_eq((card.get_node("%Name") as Label).text, "Річка")
	assert_eq((card.get_node("%Size") as Label).text, "26×22")
	assert_eq((card.get_node("%Players") as Label).text, "2 гравці")
	assert_eq((card.get_node("%Season") as Label).text, "ПІЗНЯ ОСІНЬ · ДОЩ")
	var pips: Array = card.get_node("%Pips").get_children()
	assert_eq((pips[0] as ColorRect).color, UnitView.PLAYER_COLORS[0])
	assert_eq((pips[1] as ColorRect).color, UnitView.PLAYER_COLORS[1])
	assert_eq((pips[2] as ColorRect).color, Color("3a4043"), "третього спавну нема: порожня позначка")


func test_season_line_never_reads_ground_state() -> void:
	var dry: MapData = (load(RIVER) as MapData).duplicate()
	dry.ground_state = Terrain.GroundState.DRY
	var mud: MapData = dry.duplicate()
	mud.ground_state = Terrain.GroundState.MUD
	var a: MapCard = CardScene.instantiate()
	var b: MapCard = CardScene.instantiate()
	add_child_autofree(a)
	add_child_autofree(b)
	a.show_map(RIVER, dry)
	b.show_map(RIVER, mud)
	assert_eq((a.get_node("%Season") as Label).text, (b.get_node("%Season") as Label).text)


func test_map_without_own_look_hides_the_season_line() -> void:
	var card: MapCard = _card(THREE_SEAT_MAP)
	assert_false((card.get_node("%Season") as Label).visible)
	assert_eq((card.get_node("%Players") as Label).text, "3 гравці")


func test_card_relabels_after_locale_switch() -> void:
	var card: MapCard = _card(RIVER)
	TranslationServer.set_locale("en")
	card.relabel()
	assert_eq((card.get_node("%Name") as Label).text, "River")
	assert_eq((card.get_node("%Season") as Label).text, "LATE AUTUMN · RAIN")


# --- Стіл: карти і попередній вибір -------------------------------------------

func test_one_card_per_map_and_first_is_preselected() -> void:
	var setup: MatchSetup = _table()
	assert_eq(setup._cards.size(), setup._paths.size())
	assert_eq(setup._paths.size(), _map_files("res://maps"))
	assert_eq(setup.selected_map().name_key, (load(setup._paths[0]) as MapData).name_key)
	assert_true((setup._cards[setup._paths[0]] as MapCard).button_pressed)
	assert_true((setup.get_node("%ModeOnline") as Button).disabled, "онлайн поки недоступний")
	assert_ne((setup.get_node("%OnlineReason") as Label).text, "")


func test_last_played_map_is_preselected() -> void:
	var setup: MatchSetup = SetupScene.instantiate()
	var service: Node = autofree(load("res://game/autoload/match_service.gd").new())
	service.map_path = RIVER
	setup.match_service = service
	add_child_autofree(setup)
	assert_eq(setup._selected, RIVER)


# --- Місця --------------------------------------------------------------------

func test_two_spawn_map_shows_seat_three_off_with_its_reason() -> void:
	var setup: MatchSetup = _table()
	setup.select_map(RIVER)
	var reason: Label = setup.get_node("%Seat3").get_node("Row/Text/Reason")
	assert_eq(reason.text, "Карта на двох")
	assert_false(setup.get_node("%RemoveSeat3").visible)
	assert_false(setup.get_node("%AddSeat3").visible)
	setup.set_players(3)
	assert_eq(setup.players(), 2)
	var service: Node = autofree(load("res://game/autoload/match_service.gd").new())
	assert_true(setup.configure_from_choice(service))
	assert_eq(service.players, 2)


func test_three_spawn_map_starts_at_three_and_seat_three_can_be_removed_and_added() -> void:
	var setup: MatchSetup = _table(THREE_SEAT_DIR)
	assert_eq(setup.players(), 3)
	assert_true(setup.get_node("%RemoveSeat3").visible)
	var service: Node = autofree(load("res://game/autoload/match_service.gd").new())
	assert_true(setup.configure_from_choice(service))
	assert_eq(service.players, 3)

	setup.get_node("%RemoveSeat3").pressed.emit()
	assert_eq(setup.players(), 2)
	assert_true(setup.get_node("%AddSeat3").visible)
	assert_true(setup.configure_from_choice(service))
	assert_eq(service.players, 2)
	assert_eq(service.launch_mode, MatchService.Launch.NEW)

	setup.get_node("%AddSeat3").pressed.emit()
	assert_eq(setup.players(), 3)


func test_switching_maps_through_the_strip_resets_the_player_count_to_capacity() -> void:
	var dir: String = _mixed_dir()
	var setup: MatchSetup = _table(dir)
	var three: String = dir + "/three_player_map.tres"
	setup.select_map(three)
	assert_eq(setup.players(), 3)
	(setup._cards[dir + "/river.tres"] as MapCard).pressed.emit()
	assert_eq(setup.players(), 2)
	(setup._cards[three] as MapCard).pressed.emit()
	assert_eq(setup.players(), 3)


func test_selecting_the_selected_map_again_keeps_seat_three_removed() -> void:
	var setup: MatchSetup = _table(THREE_SEAT_DIR)
	setup.set_players(2)
	setup.select_map(THREE_SEAT_MAP)
	assert_eq(setup.players(), 2)


# --- Довге втримання і «назад» -------------------------------------------------

func test_long_press_opens_the_preview_of_that_card() -> void:
	var setup: MatchSetup = _table()
	var card: MapCard = setup._cards[CROSSROADS]
	card.button_down.emit()
	assert_false(setup.get_node("%HoldTimer").is_stopped())
	setup.get_node("%HoldTimer").timeout.emit()
	assert_true(setup.get_node("%Preview").visible)
	assert_eq((setup.get_node("%PreviewName") as Label).text, "Перехрестя")


## Справжній натиск і відпускання пальця по картці у viewport-і з розміром телефона.
func _mounted_table(dir: String) -> Array:
	var vp := SubViewport.new()
	vp.size = Vector2i(985, 442)
	add_child_autofree(vp)
	var setup: MatchSetup = SetupScene.instantiate()
	setup.maps_dir = dir
	setup.match_service = autofree(load("res://game/autoload/match_service.gd").new())
	setup.router = SpyRouter.new()
	autofree(setup.router)
	vp.add_child(setup)
	await get_tree().process_frame
	await get_tree().process_frame
	return [vp, setup]


func _touch(vp: Viewport, p: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = p
	ev.global_position = p
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	vp.push_input(ev, true)


func test_real_tap_on_the_selected_card_keeps_seat_three_removed() -> void:
	var m: Array = await _mounted_table(THREE_SEAT_DIR)
	var setup: MatchSetup = m[1]
	setup.set_players(2)
	var at: Vector2 = (setup._cards[THREE_SEAT_MAP] as MapCard).get_global_rect().get_center()
	_touch(m[0], at, true)
	_touch(m[0], at, false)
	assert_eq(setup.players(), 2)


func test_real_long_press_previews_without_selecting_or_resetting_seats() -> void:
	var dir: String = _mixed_dir()
	var m: Array = await _mounted_table(dir)
	var setup: MatchSetup = m[1]
	var three: String = dir + "/three_player_map.tres"
	setup.select_map(three)
	setup.set_players(2)
	var other: MapCard = setup._cards[dir + "/river.tres"]
	var at: Vector2 = other.get_global_rect().get_center()
	_touch(m[0], at, true)
	setup.get_node("%HoldTimer").timeout.emit()
	assert_true(setup.get_node("%Preview").visible)
	_touch(m[0], at, false)
	assert_eq(setup._selected, three, "довге втримання не міняє вибір")
	assert_true((setup._cards[three] as MapCard).button_pressed)
	assert_false(other.button_pressed)
	assert_eq(setup.players(), 2)
	# Після нього звичайний тап вибирає, як і раніше.
	setup.close_preview()
	_touch(m[0], at, true)
	_touch(m[0], at, false)
	assert_eq(setup._selected, dir + "/river.tres")


func test_a_cancelled_hold_does_not_swallow_the_next_tap() -> void:
	var dir: String = _mixed_dir()
	var m: Array = await _mounted_table(dir)
	var setup: MatchSetup = m[1]
	var other: MapCard = setup._cards[dir + "/river.tres"]
	var at: Vector2 = other.get_global_rect().get_center()
	_touch(m[0], at, true)
	setup.get_node("%HoldTimer").timeout.emit()
	setup.close_preview()
	_touch(m[0], Vector2(2, 2), false)
	_touch(m[0], at, true)
	_touch(m[0], at, false)
	assert_eq(setup._selected, dir + "/river.tres")


## Дві карти до карти з трьома спавнами: тимчасовий каталог із посиланнями на ті самі ресурси.
func _mixed_dir() -> String:
	var dir: String = "user://mixed_maps_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	for src: String in [RIVER, THREE_SEAT_MAP]:
		DirAccess.copy_absolute(src, "%s/%s" % [dir, src.get_file()])
	return dir


func _map_files(dir: String) -> int:
	var n: int = 0
	for f in DirAccess.get_files_at(dir):
		if f.trim_suffix(".remap").ends_with(".tres"):
			n += 1
	return n


# --- Ширина стрічки ------------------------------------------------------------

func test_cards_share_the_strip_width_edge_to_edge_when_all_fit() -> void:
	for size: Vector2i in [Vector2i(800, 360), Vector2i(985, 442)]:
		var vp := SubViewport.new()
		vp.size = size
		add_child_autofree(vp)
		var setup: MatchSetup = SetupScene.instantiate()
		setup.match_service = autofree(load("res://game/autoload/match_service.gd").new())
		setup.router = SpyRouter.new()
		autofree(setup.router)
		vp.add_child(setup)
		await get_tree().process_frame
		await get_tree().process_frame
		await get_tree().process_frame
		var strip: Rect2 = (setup.get_node("%Strip") as Control).get_global_rect()
		assert_eq(strip.position.x, 24.0, "екран не ширший за вікно %s" % size)
		assert_eq(strip.end.x, size.x - 24.0, "екран не ширший за вікно %s" % size)
		var first: Rect2 = (setup._cards[setup._paths[0]] as MapCard).get_global_rect()
		var last: Rect2 = (setup._cards[setup._paths[-1]] as MapCard).get_global_rect()
		assert_almost_eq(first.position.x - strip.position.x, 4.0, 0.6, "ліве поле %s" % size)
		assert_between(strip.end.x - last.end.x, 4.0, 4.0 + setup._cards.size(), "праве поле %s" % size)


func test_long_press_preview_carries_the_same_meta_line_as_the_card() -> void:
	var setup: MatchSetup = _table()
	setup.open_preview(RIVER)
	assert_eq((setup.get_node("%PreviewSize") as Label).text, "26×22")
	assert_eq((setup.get_node("%PreviewPlayers") as Label).text, "2 гравці")
	assert_eq((setup.get_node("%PreviewSeason") as Label).text, "ПІЗНЯ ОСІНЬ · ДОЩ")
	var pips: Array = setup.get_node("%PreviewPips").get_children()
	assert_eq((pips[1] as ColorRect).color, UnitView.PLAYER_COLORS[1])
	assert_eq((pips[2] as ColorRect).color, Color("3a4043"))
	TranslationServer.set_locale("en")
	setup.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq((setup.get_node("%PreviewName") as Label).text, "River")


func test_map_without_a_localised_name_shows_a_readable_fallback() -> void:
	var card: MapCard = _card(THREE_SEAT_MAP)
	assert_eq((card.get_node("%Name") as Label).text, "Three Player Map")


func test_empty_seat_three_is_an_open_slot_only_when_it_can_be_added() -> void:
	var setup: MatchSetup = _table(THREE_SEAT_DIR)
	setup.set_players(2)
	assert_true(setup.get_node("%OpenSlot").visible)
	assert_eq((setup.get_node("%Seat3") as Control).theme_type_variation, &"StartSeatOpen", "без суцільної рамки плити")
	setup.set_players(3)
	assert_false(setup.get_node("%OpenSlot").visible)
	var two: MatchSetup = _table()
	assert_false(two.get_node("%OpenSlot").visible, "двомісна карта — не відкрите місце")
	assert_eq((two.get_node("%Seat3") as Control).theme_type_variation, &"StartSeatOff", "рамку плити зберігає лише глуха")


func test_all_seats_have_the_same_width_with_and_without_seat_three() -> void:
	var m: Array = await _mounted_table(THREE_SEAT_DIR)
	var setup: MatchSetup = m[1]
	for n: int in [3, 2]:
		setup.set_players(n)
		await get_tree().process_frame
		await get_tree().process_frame
		var w1: float = (setup.get_node("%Seat1") as Control).size.x
		assert_eq((setup.get_node("%Seat2") as Control).size.x, w1)
		assert_eq((setup.get_node("%Seat3") as Control).size.x, w1)


func test_scrolling_before_the_timeout_cancels_the_hold() -> void:
	var setup: MatchSetup = _table()
	(setup._cards[CROSSROADS] as MapCard).button_down.emit()
	setup.get_node("%Strip").scroll_started.emit()
	assert_true(setup.get_node("%HoldTimer").is_stopped())
	assert_false(setup.get_node("%Preview").visible)


func test_back_closes_the_preview_first_then_goes_to_the_menu() -> void:
	var spy := SpyRouter.new()
	add_child_autofree(spy)
	var setup: MatchSetup = _table("res://maps", spy)
	setup.open_preview(RIVER)
	setup.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert_false(setup.get_node("%Preview").visible)
	assert_eq(spy.calls.size(), 0)
	setup.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert_eq(spy.calls, ["menu"] as Array[String])


func test_quit_on_go_back_is_restored_on_exit() -> void:
	get_tree().quit_on_go_back = true
	var setup: MatchSetup = _table()
	assert_false(get_tree().quit_on_go_back)
	remove_child(setup)
	assert_true(get_tree().quit_on_go_back)
