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
	assert_eq(setup._cards.size(), 3)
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


func test_switching_maps_resets_the_player_count_to_capacity() -> void:
	var setup: MatchSetup = _table(THREE_SEAT_DIR)
	assert_eq(setup.players(), 3)
	# Каталог з однією картою: повернення на двомісну перевіряємо прямим вибором стану.
	setup._cards["res://maps/river.tres"] = _card(RIVER)
	setup.select_map("res://maps/river.tres")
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
