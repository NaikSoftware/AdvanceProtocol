extends GutTest
## Поетапна побудова бою (launch_staged/resume_staged): та сама дошка, що й у синхронних
## launch()/resume(), етапи звітують по порядку, зламана карта зупиняє прогін.

const BattleScreenScene := preload("res://game/battle/battle_screen.tscn")
const MatchServiceScript := preload("res://game/autoload/match_service.gd")
const MAP_PATH: String = "res://tests/fixtures/three_player_map.tres"
const RIVER: String = "res://maps/river.tres"
## Номер процесу в іменах: user:// спільний для робочих копій, паралельні прогони стирали б файли одне одного.
var _test_save: String = "user://test_staged_save_%d.json" % OS.get_process_id()
var _cache_a: String = "user://staged_cache_a_%d" % OS.get_process_id()
var _cache_b: String = "user://staged_cache_b_%d" % OS.get_process_id()
var _ship_dir: String = "user://staged_bakes_%d" % OS.get_process_id()
var _saved_dir: String = ""
var _saved_shipped_dir: String = ""
var _saved_ship: bool = false


func before_each() -> void:
	_saved_dir = BuildCache.dir
	_saved_shipped_dir = BuildCache.shipped_dir
	_saved_ship = BuildCache.ship
	BuildCache.dir = _cache_a
	BuildCache.shipped_dir = _ship_dir
	BuildCache.ship = false
	BuildCache.misses.clear()


func after_each() -> void:
	for p in [_test_save, _test_save + ".map", _test_save + ".replay"]:
		DirAccess.remove_absolute(p)
	for d: String in [_cache_a, _cache_b, _ship_dir]:
		if DirAccess.dir_exists_absolute(d):
			for f in DirAccess.get_files_at(d):
				DirAccess.remove_absolute("%s/%s" % [d, f])
			DirAccess.remove_absolute(d)
	BuildCache.dir = _saved_dir
	BuildCache.shipped_dir = _saved_shipped_dir
	BuildCache.ship = _saved_ship
	BuildCache.misses.clear()
	BuildCache.hits.clear()
	UnitSilhouettes.reset_models()


func _service() -> Node:
	var s: Node = MatchServiceScript.new()
	add_child_autofree(s)
	return s


func _screen() -> BattleScreen:
	var screen: BattleScreen = BattleScreenScene.instantiate()
	add_child_autofree(screen)
	screen.save_path = _test_save
	return screen


func _height_bytes(screen: BattleScreen) -> PackedByteArray:
	return screen._board_view._height.image().get_data()


func _height_files(dir: String) -> int:
	var n := 0
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if f.begins_with("height_"):
				n += 1
	return n


## Усе, що кроки побудови виносять із запечених результатів: рельєф, пропси, стежки, рослини.
func _board_hash(screen: BattleScreen) -> int:
	var view: BoardView = screen._board_view
	return hash(var_to_bytes([
		_height_bytes(screen), view.props().all_instances(), view.props().footpaths,
		view.props().trodden, view.vegetation().placements]))


## Теги всього, що запікання поклало в shipped_dir (без мітки карти).
func _shipped_tags() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(_ship_dir):
		if f.begins_with("map_") or not f.ends_with(".res"):
			continue
		var tag: String = f.get_basename().rsplit("_", true, 1)[0]
		if not out.has(tag):
			out.append(tag)
	out.sort()
	return out


func _sorted(a: PackedStringArray) -> PackedStringArray:
	var out := a.duplicate()
	out.sort()
	return out


## Шлях телефона: запечене лежить у shipped_dir, а дошка з нього має вийти тією самою, що й жива.
func test_phone_path_builds_the_live_board_from_shipped_bakes() -> void:
	BuildCache.ship = true
	var live_service: Node = _service()
	live_service.configure(RIVER, 2, 1)
	var live: BattleScreen = _screen()
	live.launch(live_service)
	BuildCache.mark_shipped(RIVER)
	assert_true(BuildCache.shipped(RIVER))
	live_service.save_current(_test_save)
	var live_hash: int = _board_hash(live)
	var tags: PackedStringArray = _shipped_tags()
	assert_true(tags.has("height"), "передумова: рельєф запечено")

	BuildCache.misses.clear()
	BuildCache.hits.clear()
	var service: Node = _service()
	service.configure(RIVER, 2, 1)
	var screen: BattleScreen = _screen()
	assert_true(await screen.launch_staged(service, func(_s: int, _p: float) -> void: pass))
	assert_eq(BuildCache.misses, PackedStringArray(), "новий матч: усе взято із запеченого")
	assert_eq(_sorted(BuildCache.hits), tags, "новий матч: кожне запечене справді прочитано")
	assert_eq(_board_hash(screen), live_hash)

	BuildCache.misses.clear()
	BuildCache.hits.clear()
	var saved: Node = _service()
	assert_true(saved.load_saved(_test_save))
	var resumed: BattleScreen = _screen()
	assert_true(await resumed.resume_staged(saved, func(_s: int, _p: float) -> void: pass))
	assert_eq(BuildCache.misses, PackedStringArray(), "«Продовжити»: усе взято із запеченого")
	assert_eq(_sorted(BuildCache.hits), tags, "«Продовжити»: кожне запечене справді прочитано")
	assert_eq(_board_hash(resumed), live_hash)


func test_launch_staged_gives_the_same_match_as_launch() -> void:
	var sync_service: Node = _service()
	sync_service.configure(MAP_PATH, 2, 5)
	var sync_screen: BattleScreen = _screen()
	sync_screen.launch(sync_service)

	# Інший порожній кеш для поетапного прогону: робочий потік справді запікає рельєф, а не читає
	# те, що щойно записав синхронний.
	BuildCache.dir = _cache_b
	var service: Node = _service()
	service.configure(MAP_PATH, 2, 5)
	var screen: BattleScreen = _screen()
	var ok: bool = await screen.launch_staged(service, func(_stage: int, _part: float) -> void: pass)
	assert_true(ok)
	assert_false(screen.get_node("%HandoverGate").visible, "гейт показує завантажувач, не побудова")
	screen.reveal_gate()

	assert_true(screen.get_node("%HandoverGate").visible)
	assert_eq(BattleSerializer.to_dict(service.state), BattleSerializer.to_dict(sync_service.state))
	assert_eq(service.launch_mode, MatchServiceScript.Launch.NONE)
	assert_gt(_height_files(_cache_b), 0, "рельєф запечено, а не взято з кешу")
	assert_eq(_height_bytes(screen), _height_bytes(sync_screen), "рельєф з робочого потоку = синхронне запікання")
	screen.get_node("%HandoverGate").confirmed.emit()
	sync_screen.get_node("%HandoverGate").confirmed.emit()
	for u: Unit in service.state.units_of(0):
		assert_eq(screen.unit_view_for(u.id) != null, sync_screen.unit_view_for(u.id) != null, "вигляд юніта %d" % u.id)


func test_resume_staged_gives_the_same_match_as_resume() -> void:
	var a: Node = _service()
	a.configure(MAP_PATH, 2, 9)
	_screen().launch(a)
	a.save_current(_test_save)

	var sync_b: Node = _service()
	sync_b.load_saved(_test_save)
	var sync_screen: BattleScreen = _screen()
	sync_screen.resume(sync_b)

	var b: Node = _service()
	b.load_saved(_test_save)
	var screen: BattleScreen = _screen()
	assert_true(await screen.resume_staged(b, func(_stage: int, _part: float) -> void: pass))
	screen.reveal_gate()

	assert_true(screen.get_node("%HandoverGate").visible)
	assert_eq(BattleSerializer.to_dict(b.state), BattleSerializer.to_dict(sync_b.state))
	assert_eq(b.launch_mode, MatchServiceScript.Launch.NONE)
	assert_eq(_height_bytes(screen), _height_bytes(sync_screen))


func test_stages_are_reported_in_order_with_a_frame_between() -> void:
	var service: Node = _service()
	service.configure(MAP_PATH, 2, 5)
	var screen: BattleScreen = _screen()
	var seen: Array[int] = []
	var frames: Array[int] = []
	await screen.launch_staged(service, func(stage: int, _part: float) -> void:
		if seen.is_empty() or seen[-1] != stage:
			seen.append(stage)
			frames.append(Engine.get_process_frames()))
	assert_eq(seen, [0, 1, 2, 3, 4, 5, 6] as Array[int], "ASSETS..UNITS по порядку")
	for i in range(1, frames.size()):
		assert_gt(frames[i], frames[i - 1], "між етапами %d і %d є кадр" % [i - 1, i])


func test_a_false_step_stops_the_run() -> void:
	var screen: BattleScreen = _screen()
	var ran: Array[int] = []
	var steps: Array[Array] = [
		[BattleScreen.LoadStage.ASSETS, func() -> bool:
			ran.append(0)
			return true],
		[BattleScreen.LoadStage.TERRAIN, func() -> bool:
			ran.append(1)
			return false],
		[BattleScreen.LoadStage.BUILDINGS, func() -> bool:
			ran.append(2)
			return true],
	]
	assert_false(screen._run_now(steps))
	assert_eq(ran, [0, 1] as Array[int], "після false далі не йдемо")
	ran.clear()
	var ok: bool = await screen._run_staged(steps, func(_s: int, _p: float) -> void: pass)
	assert_false(ok)
	assert_eq(ran, [0, 1] as Array[int])
	assert_false(screen._loading, "збій знімає блокування вводу")


func test_broken_map_in_a_staged_run_asks_for_the_menu() -> void:
	var service: Node = _service()
	var screen: BattleScreen = _screen()
	var m := MapData.new()
	m.width = 6
	m.height = 6
	var tiles := PackedInt32Array()
	tiles.resize(36)
	tiles.fill(Terrain.Kind.FIELD)
	m.tiles = tiles
	m.spawns = [{"type_id": 5, "owner": 0, "pos": Vector2i(2, 2), "facing": 9}] as Array[Dictionary]
	watch_signals(screen)

	var ok: bool = await screen._run_staged(screen._setup_steps(m, 2, 1, service), func(_s: int, _p: float) -> void: pass)

	assert_push_error("напрям")
	assert_false(ok)
	assert_signal_emitted(screen, "left_to_menu")
	assert_null(service.state)


func test_go_back_and_taps_are_ignored_while_loading() -> void:
	var service: Node = _service()
	service.configure(MAP_PATH, 2, 5)
	var screen: BattleScreen = _screen()
	var probes: Array[bool] = []
	await screen.launch_staged(service, func(stage: int, _part: float) -> void:
		if stage == BattleScreen.LoadStage.UNITS:
			screen.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			screen._unhandled_input(click)
			probes.append(screen._loading))
	assert_eq(probes, [true] as Array[bool])
	assert_false(screen.get_node("%PauseMenu").visible, "пауза під завантажувачем не відкривається")
	screen.reveal_gate()
	assert_false(screen._loading, "гейт знімає блокування")
