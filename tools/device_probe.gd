extends Node
## Замір кадру на пристрої: справжній екран бою на кожній карті, без участі людини. Друкує в лог
## (logcat на Android) рядки PROBE. Не входить у гру: збірка для заміру ставить цю сцену головною.
## Режим економії процесора вимкнено, тож кадр малюється щоразу — замір бачить найгірший випадок.
##   static  — камера стоїть: інтервал між кадрами, CPU кадру (process) і час рендеру CPU/GPU в'юпорта;
##   select  — вибір кожного свого юніта з перельотом камери: найдовший кадр після вибору;
##   pan     — камера безперервно їде дошкою.

const MAPS: Array[String] = ["river", "crossroads", "ridge"]
const SETTLE: int = 90
const SAMPLE: int = 180
const BUDGET_MS: float = 1000.0 / 90.0

var _vp: RID


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	print("PROBE device %s %s screen=%s refresh=%.1f renderer=%s" % [OS.get_model_name(), OS.get_processor_name(),
		DisplayServer.screen_get_size(), DisplayServer.screen_get_refresh_rate(), RenderingServer.get_video_adapter_name()])
	await _frames(30)
	for map in MAPS:
		await _probe_map(map)
	print("PROBE DONE")
	get_tree().quit()


func _probe_map(map: String) -> void:
	var t0: int = Time.get_ticks_usec()
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	print("PROBE %s setup %.0f ms" % [map, (Time.get_ticks_usec() - t0) / 1000.0])
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	var board: Board = MatchService.state.board
	var mid := Vector2i(board.width / 2, board.height / 2)
	var own: Array[Unit] = MatchService.state.units_of(0)
	var views: Array = [[mid, IsoCameraRig.MAX_ZOOM, "centre_far"], [mid, IsoCameraRig.MIN_ZOOM, "centre_near"],
		[own[0].pos, 12.0, "units_z12"], [own[0].pos, 20.0, "units_z20"]]
	for v: Array in views:
		rig.center_on(v[0])
		rig.zoom_by(float(v[1]) / rig.zoom_level)
		await _frames(SETTLE)
		_report(map, "static " + String(v[2]), await _sample(SAMPLE))
	# Вибір: кадр вибору і переліт камери — тут живе пошук місця тега й розрахунок зон руху.
	var controller: InputController = screen.get("_controller")
	for unit: Unit in own:
		rig.center_on(mid)
		await _frames(30)
		controller.select_unit(unit)
		rig.fly_to(unit.pos)
		_report(map, "select unit%d type%d" % [unit.id, unit.type_id], await _sample(90))
	# Панорама: камера рівно їде дошкою, як під пальцем.
	rig.center_on(Vector2i(2, 2))
	await _frames(30)
	rig.begin_hold()
	var pan_frames: Array = []
	var last: int = Time.get_ticks_usec()
	for f in 240:
		rig.pan(Vector2(14.0, 7.0) if f < 120 else Vector2(-14.0, -7.0))
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		pan_frames.append(_frame_row((now - last) / 1000.0))
		last = now
	rig.end_hold()
	rig.end_pan()
	_report(map, "pan", pan_frames)
	screen.queue_free()
	await _frames(10)


func _frames(n: int) -> void:
	for f in n:
		await get_tree().process_frame


func _frame_row(interval_ms: float) -> PackedFloat64Array:
	return PackedFloat64Array([interval_ms, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		RenderingServer.viewport_get_measured_render_time_cpu(_vp), RenderingServer.viewport_get_measured_render_time_gpu(_vp)])


func _sample(n: int) -> Array:
	var rows: Array = []
	var last: int = Time.get_ticks_usec()
	for f in n:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		rows.append(_frame_row((now - last) / 1000.0))
		last = now
	return rows


## Стовпці: інтервал кадру, process, рендер CPU, рендер GPU. Медіана, 99-й перцентиль і максимум, і скільки кадрів
## вийшло за бюджет 90 FPS.
func _report(map: String, what: String, rows: Array) -> void:
	var cols: Array[String] = ["frame", "process", "rcpu", "gpu"]
	var parts: Array[String] = []
	for c in 4:
		var v: Array[float] = []
		for r: PackedFloat64Array in rows:
			v.append(r[c])
		v.sort()
		parts.append("%s med=%.2f p99=%.2f max=%.2f" % [cols[c], v[v.size() / 2], v[mini(v.size() - 1, int(v.size() * 0.99))], v[-1]])
	var over: int = 0
	for r: PackedFloat64Array in rows:
		if r[0] > BUDGET_MS:
			over += 1
	print("PROBE %s %s n=%d over11ms=%d | %s" % [map, what, rows.size(), over, " | ".join(parts)])
