extends Node
## Частота кадрів на пристрої (Pixel): чи доходить кадр до 120 Гц, коли екран рухається. Фази по PHASE_S секунд,
## кожна з рядком `HZ <фаза> fps <кадрів/с> refresh <Гц екрана за DisplayServer> max_fps <ліміт>`.
## Аргументи (на Android — слова з hz_args.txt у SAVE_DIR): --phases=a,b — набір фаз (за замовчуванням усі).
## Фази: `uncapped` (max_fps 0), `cap120` (max_fps 120), `cap60` (max_fps 60), `cap120_vsync_off`.
## dumpsys зовні знімає device_hz.sh; цей скрипт лише крутить рух і лічить кадри.

const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
const PHASE_S: float = 8.0

var _box: ColorRect
var _t: float = 0.0


func _args() -> PackedStringArray:
	var path: String = SAVE_DIR + "/hz_args.txt"
	if OS.get_name() == "Android" and FileAccess.file_exists(path):
		return FileAccess.get_file_as_string(path).strip_edges().split(" ", false)
	return OS.get_cmdline_user_args()


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_box = ColorRect.new()
	_box.size = Vector2(200, 200)
	add_child(_box)
	var phases: PackedStringArray = "uncapped,cap120,cap60,cap120".split(",")
	for a: String in _args():
		if a.begins_with("--phases="):
			phases = a.trim_prefix("--phases=").split(",")
	print("HZ cfg renderer ", RenderingServer.get_current_rendering_method(), " phases ", ",".join(phases))
	for ph: String in phases:
		match ph:
			"uncapped": Engine.max_fps = 0
			"cap120": Engine.max_fps = 120
			"cap60": Engine.max_fps = 60
		var f0: int = Engine.get_frames_drawn()
		var t0: float = Time.get_ticks_msec() / 1000.0
		print("HZ start %s epoch %.3f" % [ph, Time.get_unix_time_from_system()])
		await get_tree().create_timer(PHASE_S, true, false, true).timeout
		var dt: float = Time.get_ticks_msec() / 1000.0 - t0
		print("HZ %s fps %.1f refresh %.1f max_fps %d" % [ph, (Engine.get_frames_drawn() - f0) / dt, DisplayServer.screen_get_refresh_rate(), Engine.max_fps])
	print("HZ DONE")
	get_tree().quit()


func _process(delta: float) -> void:
	_t += delta
	_box.position = Vector2(300.0 + 200.0 * sin(_t * 3.0), 200.0)
	_box.color = Color.from_hsv(fmod(_t * 0.2, 1.0), 0.8, 0.9)
