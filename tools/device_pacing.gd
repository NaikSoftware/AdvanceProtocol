extends Node
## Ритм кадрів боя на пристрої (Pixel): як гра, без підмін — типові налаштування SettingsService, вертикальна
## синхронізація ввімкнена, ліміт кадрів із налаштувань. Для кожної мапи й зуму камера 20 с безперервно панорамується
## (скрипт), кадр міряється між двома _process. Рядки:
##   `PC <мапа> z<зум> n <кадрів> over16.7 <%> over20 <%> over33 <шт> p50 <мс> p95 <мс> p99 <мс> max <мс> open_max <мс>`
## open_max — найдовший кадр у перші 3 с після відкриття бою (компіляція шейдерів, перемикання світла й A2C).
## `--sustain=N` — лише River z12, N секунд пану; `PCW <с> ...` — вікно за 30 с тих самих метрик (нагрів).
## Аргументи на Android — слова з pc_args.txt у SAVE_DIR. `--only=river_z12,...`

const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
const SCENES: Array = [
	["river", 6.0], ["river", 12.0], ["river", 20.0],
	["crossroads", 6.0], ["crossroads", 12.0], ["crossroads", 20.0],
	["ridge", 6.0], ["ridge", 12.0], ["ridge", 20.0],
]
const PAN_S: float = 20.0
const OPEN_S: float = 3.0
const PAN_PX_PER_S: float = 500.0

var _screen: BattleScreen
var _rig: IsoCameraRig
var _frames: PackedFloat64Array = PackedFloat64Array()
var _last_usec: int = 0
var _recording: bool = false


func _args() -> PackedStringArray:
	var path: String = SAVE_DIR + "/pc_args.txt"
	if OS.get_name() == "Android" and FileAccess.file_exists(path):
		return FileAccess.get_file_as_string(path).strip_edges().split(" ", false)
	return OS.get_cmdline_user_args()


func _arg(key: String, def: String) -> String:
	for a: String in _args():
		if a.begins_with("--%s=" % key):
			return a.trim_prefix("--%s=" % key)
	return def


func _ready() -> void:
	OS.low_processor_usage_mode = false
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	print("PC cfg renderer ", RenderingServer.get_current_rendering_method(), " scale ", get_tree().root.scaling_3d_scale,
			" msaa ", get_tree().root.msaa_3d, " fps_cap ", Engine.max_fps, " vsync ", DisplayServer.window_get_vsync_mode(),
			" refresh ", DisplayServer.screen_get_refresh_rate())
	var sustain: float = float(_arg("sustain", "0"))
	if sustain > 0.0:
		await _scene("river", 12.0, sustain)
	else:
		var only: PackedStringArray = _arg("only", "").split(",", false)
		for s: Array in SCENES:
			var tag: String = "%s_z%d" % [s[0], int(s[1])]
			if only.is_empty() or tag in only:
				await _scene(s[0], s[1], PAN_S)
	print("PC DONE")
	get_tree().quit()


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	if _recording and _last_usec > 0:
		_frames.append(float(now - _last_usec) / 1000.0)
	_last_usec = now


func _scene(map: String, zoom: float, pan_s: float) -> void:
	if _screen != null:
		_screen.free()
		await get_tree().process_frame
	_frames = PackedFloat64Array()
	_last_usec = 0
	_recording = true
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	# Запечена земля — як на екрані завантаження гри (BoardView.bake_ground): без неї живий шейдер землі 4× важчий.
	var ground: GroundSurface = (_screen.get_node("%BoardView") as Node).get_node("Ground")
	ground.visible = false
	await ground.bake((_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	_frames = PackedFloat64Array()
	_rig = _screen.get_node("%CameraRig")
	var unit_at: Vector2i = MatchService.state.units_of(0)[0].pos
	_rig.center_on(unit_at)
	_rig.zoom_by(zoom / _rig.zoom_level)
	await get_tree().create_timer(OPEN_S, true, false, true).timeout
	var open_max: float = 0.0
	for ms: float in _frames:
		open_max = maxf(open_max, ms)
	_frames = PackedFloat64Array()
	var t: float = 0.0
	var nopan: bool = _args().has("--nopan")
	var window_start: int = 0
	var next_window: float = 30.0
	while t < pan_s:
		await get_tree().process_frame
		var dt: float = _frames[_frames.size() - 1] / 1000.0 if not _frames.is_empty() else 0.016
		t += dt
		# Вісімка: камера ходить туди й назад по дошці, не впираючись у межі.
		var v := Vector2(cos(t * 0.9), sin(t * 0.6) * 0.7) * PAN_PX_PER_S * dt
		if not nopan:
			_rig.pan(v)
		if pan_s > 60.0 and t >= next_window:
			print("PCW %d %s" % [int(next_window), _stats(_frames.slice(window_start))])
			window_start = _frames.size()
			next_window += 30.0
	_recording = false
	print("PCT process_ms %.1f physics_ms %.1f gpu_ms %.1f cpu_render_ms %.1f draws %d" % [
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()),
			RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
	print("PC %s z%d %s open_max %.1f" % [map, int(zoom), _stats(_frames), open_max])


func _stats(f: PackedFloat64Array) -> String:
	if f.is_empty():
		return "n 0"
	var s: PackedFloat64Array = f.duplicate()
	s.sort()
	var over167: int = 0
	var over20: int = 0
	var over33: int = 0
	for ms: float in f:
		over167 += int(ms > 16.9)
		over20 += int(ms > 20.0)
		over33 += int(ms > 33.4)
	var n: int = f.size()
	return "n %d over16.7 %.1f over20 %.1f over33 %d p50 %.1f p95 %.1f p99 %.1f max %.1f" % [
			n, 100.0 * over167 / n, 100.0 * over20 / n, over33, s[n / 2], s[int(n * 0.95)], s[int(n * 0.99)], s[n - 1]]
