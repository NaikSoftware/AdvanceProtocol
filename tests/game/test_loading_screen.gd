extends GutTest
## Екран завантаження: ваги й смуга (чисті функції), вибір картини за картою, відступ на
## синхронне читання сцени після зависання, і наскрізний прогін до гейта без жодного
## відомостей про хід чи гравця.

const LoadingScene := preload("res://game/ui/loading_screen.tscn")
const MatchServiceScript := preload("res://game/autoload/match_service.gd")
const MAP_PATH: String = "res://tests/fixtures/three_player_map.tres"

var _saved_scene: Node = null
var _saved_ship: bool = false
var _saved_shipped_dir: String = ""


func before_each() -> void:
	_saved_scene = get_tree().current_scene
	_saved_ship = BuildCache.ship
	_saved_shipped_dir = BuildCache.shipped_dir
	LoadingScreen._threaded_ok = true


func after_each() -> void:
	LoadingScreen._threaded_ok = true
	get_tree().current_scene = _saved_scene
	BuildCache.ship = _saved_ship
	BuildCache.shipped_dir = _saved_shipped_dir
	UnitSilhouettes.reset_models()


func _sum(a: PackedFloat32Array) -> float:
	var s: float = 0.0
	for v in a:
		s += v
	return s


func test_weights_sum_to_one_for_both_tables() -> void:
	assert_almost_eq(_sum(LoadingScreen.weights(false)), 1.0, 0.0001)
	assert_almost_eq(_sum(LoadingScreen.weights(true)), 1.0, 0.0001)
	assert_eq(LoadingScreen.weights(false).size(), LoadingScreen.STAGES)
	assert_eq(LoadingScreen.weights(true).size(), LoadingScreen.STAGES)


func test_unbaked_weights_are_the_measured_shares() -> void:
	var w: PackedFloat32Array = LoadingScreen.weights(false)
	assert_almost_eq(w[0], 0.12, 0.0001)
	assert_almost_eq(w[1], 0.22, 0.0001)
	assert_almost_eq(w[5], 0.19, 0.0001)
	var b: PackedFloat32Array = LoadingScreen.weights(true)
	assert_almost_eq(b[1], 5.0 / 68.0, 0.0001, "запечений рельєф — менша частка")
	assert_almost_eq(b[2], 21.0 / 68.0, 0.0001)


func test_bar_value_is_the_sum_of_finished_stages_plus_part() -> void:
	var w: PackedFloat32Array = LoadingScreen.weights(false)
	assert_almost_eq(LoadingScreen.bar_value(w, 0, 0.0), 0.0, 0.0001)
	assert_almost_eq(LoadingScreen.bar_value(w, 0, 0.5), 0.06, 0.0001)
	assert_almost_eq(LoadingScreen.bar_value(w, 2, 0.0), 0.34, 0.0001)
	assert_almost_eq(LoadingScreen.bar_value(w, 2, 1.0), 0.55, 0.0001)
	assert_almost_eq(LoadingScreen.bar_value(w, 7, 1.0), 1.0, 0.0001)
	assert_almost_eq(LoadingScreen.bar_value(w, 1, 7.0), 0.34, 0.0001, "частка обмежена одиницею")


func test_notches_sit_on_the_cumulative_boundaries() -> void:
	var n: PackedFloat32Array = LoadingScreen.notches(LoadingScreen.weights(false))
	assert_eq(n.size(), 7)
	assert_almost_eq(n[0], 0.12, 0.0001)
	assert_almost_eq(n[1], 0.34, 0.0001)
	assert_almost_eq(n[6], 0.99, 0.0001)


func test_every_segment_keeps_a_visible_width() -> void:
	var w: PackedFloat32Array = LoadingScreen.weights(false)
	var e: PackedFloat32Array = LoadingScreen.segment_edges(w, 400.0)
	assert_eq(e.size(), 9)
	assert_eq(e[0], 0.0)
	assert_almost_eq(e[8], 400.0, 0.001, "смуга вичерпується повністю")
	for i in 8:
		assert_gte(e[i + 1] - e[i], LoadingScreen.MIN_SEGMENT, "етап %d не вужчий за мінімум" % i)
	# Останній етап важить 1 %: 7 + (400 - 8 * 7) * 0.01 = 10,44 px.
	assert_almost_eq(e[8] - e[7], 7.0 + 344.0 * 0.01, 0.001)


func test_bar_x_follows_the_segments_not_the_raw_share() -> void:
	var w: PackedFloat32Array = LoadingScreen.weights(false)
	var e: PackedFloat32Array = LoadingScreen.segment_edges(w, 400.0)
	assert_eq(LoadingScreen.bar_x(w, 400.0, 0.0), 0.0)
	assert_almost_eq(LoadingScreen.bar_x(w, 400.0, 0.12), e[1], 0.001, "межа першого етапу")
	assert_almost_eq(LoadingScreen.bar_x(w, 400.0, 0.06), e[1] * 0.5, 0.001, "половина першого етапу")
	assert_almost_eq(LoadingScreen.bar_x(w, 400.0, 0.99), e[7], 0.001)
	assert_almost_eq(LoadingScreen.bar_x(w, 400.0, 1.0), 400.0, 0.001)


func test_the_bar_never_goes_back() -> void:
	var s: LoadingScreen = LoadingScene.instantiate()
	s.autostart = false
	add_child_autofree(s)
	s.progress(2, 0.5)
	var v: float = s.value
	s.progress(1, 0.9)
	assert_eq(s.value, v, "частка, що менша за досягнуту, смугу не відводить")
	s.progress(2, 0.75)
	assert_eq(s.value, LoadingScreen.bar_value(s.weights_in_use, 2, 0.75))


func test_art_follows_the_map_look() -> void:
	assert_eq(LoadingScreen.art_for("res://maps/river.tres").resource_path, "res://assets/ui/loading/rain.jpg")
	assert_eq(LoadingScreen.art_for("res://maps/crossroads.tres").resource_path, "res://assets/ui/loading/summer.jpg")
	assert_eq(LoadingScreen.art_for("res://maps/ridge.tres").resource_path, "res://assets/ui/loading/autumn.jpg")
	assert_eq(LoadingScreen.art_for("res://tests/fixtures/three_player_map.tres").resource_path,
		"res://assets/ui/loading/autumn.jpg", "карта без власного вигляду — осінь")
	assert_eq(LoadingScreen.art_for("").resource_path, "res://assets/ui/loading/autumn.jpg")


func test_stored_bakes_pick_the_baked_table() -> void:
	BuildCache.ship = true
	BuildCache.shipped_dir = "user://test_loading_bakes_%d" % OS.get_process_id()
	var service: Node = MatchServiceScript.new()
	add_child_autofree(service)
	service.configure(MAP_PATH, 2, 5)
	var plain: LoadingScreen = LoadingScene.instantiate()
	plain.autostart = false
	plain.service = service
	add_child_autofree(plain)
	assert_eq(plain.weights_in_use, LoadingScreen.weights(false), "без мітки — таблиця незапеченої")

	BuildCache.mark_shipped(MAP_PATH)
	var baked: LoadingScreen = LoadingScene.instantiate()
	baked.autostart = false
	baked.service = service
	add_child_autofree(baked)
	assert_eq(baked.weights_in_use, LoadingScreen.weights(true), "з міткою — таблиця запеченої")

	DirAccess.remove_absolute(BuildCache.shipped_dir + "/map_three_player_map.res")
	DirAccess.remove_absolute(BuildCache.shipped_dir)


func test_a_stalled_threaded_load_falls_back_to_the_sync_read() -> void:
	var s: LoadingScreen = LoadingScene.instantiate()
	s.autostart = false
	s.stall_s = 0.05
	s.status_of = func(_p: String, progress: Array) -> int:
		progress.clear()
		progress.append(0.0625)
		return ResourceLoader.THREAD_LOAD_IN_PROGRESS
	var stub := PackedScene.new()
	var calls: Array[String] = []
	s.fetch_sync = func(path: String) -> PackedScene:
		calls.append(path)
		return stub
	add_child_autofree(s)

	var got: PackedScene = await s._fetch_scene()

	assert_eq(got, stub)
	assert_eq(calls, [LoadingScreen.BATTLE_SCENE] as Array[String])
	assert_false(LoadingScreen._threaded_ok, "решту сесії вантажимо синхронно")


func test_after_a_stall_later_loads_skip_the_thread() -> void:
	LoadingScreen._threaded_ok = false
	var s: LoadingScreen = LoadingScene.instantiate()
	s.autostart = false
	var stub := PackedScene.new()
	s.fetch_sync = func(_p: String) -> PackedScene: return stub
	s.status_of = func(_p: String, _a: Array) -> int:
		fail_test("потік не мав опитуватися")
		return ResourceLoader.THREAD_LOAD_FAILED
	add_child_autofree(s)
	assert_eq(await s._fetch_scene(), stub)


# --- Наскрізний прогін -----------------------------------------------------------

func _labels(n: Node, out: Array[String]) -> void:
	if n is Label and (n as Label).visible:
		out.append((n as Label).text)
	for c in n.get_children():
		_labels(c, out)


## Крутить кадри й гасить твін вицвітання вручну: реального часу не чекаємо.
func _drive(loader: LoadingScreen, texts: Array[String], at_fade: Dictionary = {}) -> BattleScreen:
	var done: Array[BattleScreen] = []
	loader.handed_over.connect(func(b: BattleScreen) -> void: done.append(b))
	for i in 6000:
		_labels(loader, texts)
		if loader.fade_tween != null and loader.fade_tween.is_valid():
			if at_fade.is_empty():
				# Гейт мусить бути під екраном до першого кроку вицвітання: інакше під ним видно дошку.
				var gate: HandoverGate = loader.battle.get_node("%HandoverGate")
				at_fade["visible"] = gate.visible
				at_fade["alpha"] = gate.modulate.a
				at_fade["fade_alpha"] = loader._fade.modulate.a
			loader.fade_tween.custom_step(1.0)
		await get_tree().process_frame
		if not done.is_empty():
			return done[0]
	return null


func _assert_no_match_info(texts: Array[String]) -> void:
	assert_gt(texts.size(), 0)
	for t in texts:
		assert_false(t.contains(tr("hud_player")), "завантажувач не знає гравця: " + t)
		assert_false(t.to_upper().contains(tr("hud_turn").to_upper()), "завантажувач не знає ходу: " + t)


func test_new_match_reaches_the_gate_and_leaks_nothing() -> void:
	var service: Node = MatchServiceScript.new()
	add_child_autofree(service)
	service.configure(MAP_PATH, 2, 5)
	var loader: LoadingScreen = LoadingScene.instantiate()
	loader.service = service
	add_child(loader)
	var texts: Array[String] = []
	var at_fade: Dictionary = {}

	var battle: BattleScreen = await _drive(loader, texts, at_fade)
	assert_not_null(battle, "перехід до бою відбувся")
	assert_eq(at_fade["visible"], true, "гейт видно до початку вицвітання")
	assert_eq(at_fade["alpha"], 1.0, "гейт непрозорий до початку вицвітання")
	assert_almost_eq(at_fade["fade_alpha"], 1.0, 0.05, "екран завантаження ще повний")
	autofree(battle)
	assert_true(battle.get_node("%HandoverGate").visible)
	assert_eq(get_tree().current_scene, battle)
	assert_eq(service.launch_mode, MatchServiceScript.Launch.NONE)
	_assert_no_match_info(texts)
	await get_tree().process_frame
	assert_false(is_instance_valid(loader) and loader.is_inside_tree(), "завантажувач прибрано")


func test_resume_reaches_the_gate_and_leaks_nothing() -> void:
	var save: String = "user://test_loading_save_%d.json" % OS.get_process_id()
	var seeder: Node = MatchServiceScript.new()
	add_child_autofree(seeder)
	seeder.configure(MAP_PATH, 2, 9)
	var service: Node = MatchServiceScript.new()
	add_child_autofree(service)
	var screen: BattleScreen = preload("res://game/battle/battle_screen.tscn").instantiate()
	add_child_autofree(screen)
	screen.launch(seeder)
	seeder.save_current(save)
	assert_true(service.load_saved(save))
	var loader: LoadingScreen = LoadingScene.instantiate()
	loader.service = service
	add_child(loader)
	var texts: Array[String] = []

	var battle: BattleScreen = await _drive(loader, texts)
	assert_not_null(battle)
	autofree(battle)
	assert_true(battle.get_node("%HandoverGate").visible)
	_assert_no_match_info(texts)
	for p in [save, save + ".map", save + ".replay"]:
		DirAccess.remove_absolute(p)


func test_go_back_before_the_battle_exists_neither_quits_nor_routes() -> void:
	get_tree().quit_on_go_back = true
	var screen: LoadingScreen = LoadingScene.instantiate()
	screen.autostart = false
	add_child_autofree(screen)
	assert_false(get_tree().quit_on_go_back, "поки бою немає, «назад» не виходить із гри")
	screen.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	assert_null(screen.battle)
	remove_child(screen)
	assert_true(get_tree().quit_on_go_back, "вихід повертає типове значення")
	screen.free()
