extends Node
## Кадри й темп п'яти видів мапи River на пристрої для порівняння з UE: типові налаштування гри без підмін,
## жодного HUD (UI і ReplayLayer приховано), фокус-тайл і зум на вид. На вид: збереження кадру
## (viewport texture, рідна роздільність), 10 с нерухомо, 10 с пану справжніми дотиками (InputEventScreenDrag).
## Пише в SAVE_DIR: <вид>.png, frametimes.csv (вид,фаза,мс на кадр), cams.txt; у logcat — рядки `UE`.

const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
const VIEWS: Array = [
	["centre_bridge_z6", Vector2i(13, 10), 6.0],
	["centre_bridge_z12", Vector2i(13, 10), 12.0],
	["centre_bridge_z20", Vector2i(13, 10), 20.0],
	["village_z12", Vector2i(12, 5), 12.0],
	["west_bridge_z12", Vector2i(4, 10), 12.0],
]
const SETTLE_S: float = 3.0
const STATIC_S: float = 10.0
const PAN_S: float = 10.0
const PAN_PX_PER_S: float = 500.0

var _screen: BattleScreen
var _rig: IsoCameraRig
var _frames: PackedFloat64Array = PackedFloat64Array()
var _cap_seen: Dictionary = {}
var _last_usec: int = 0
var _recording: bool = false
var _csv: String = "view,phase,frame_ms,max_fps\n"
var _cams: String = ""
var _phase: String = ""
var _view: String = ""


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var root: Window = get_tree().root
	# Масштаб 3D для варіанта «50 %»: --scale=0.5 в ue_args.txt; без нього — типові налаштування гри.
	var args: String = _args_text()
	var at: int = args.find("--scale=")
	if at >= 0:
		root.scaling_3d_scale = args.substr(at + 8).get_slice(" ", 0).get_slice("\n", 0).to_float()
	_cams += "settings: renderer %s scaling_3d_scale %.2f scaling_3d_mode %d msaa_3d %d screen_space_aa %d use_taa %s fxaa-n/a vsync %d refresh %.1f Engine.max_fps %d window %s viewport_tex %s os %s model %s\n" % [
			RenderingServer.get_current_rendering_method(), root.scaling_3d_scale, root.scaling_3d_mode, root.msaa_3d,
			root.screen_space_aa, str(root.use_taa), DisplayServer.window_get_vsync_mode(), DisplayServer.screen_get_refresh_rate(),
			Engine.max_fps, str(DisplayServer.window_get_size()), str(root.get_texture().get_size()), OS.get_name(), OS.get_model_name()]
	print("UE cfg ", _cams.strip_edges())
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/river.tres") as MapData, 2, 1)
	var ground: GroundSurface = (_screen.get_node("%BoardView") as Node).get_node("Ground")
	ground.visible = false
	await ground.bake((_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	# Без HUD і шарів інтерфейсу.
	(_screen.get_node("UI") as CanvasLayer).visible = false
	(_screen.get_node("ReplayLayer") as CanvasLayer).visible = false
	_rig = _screen.get_node("%CameraRig")
	if _sweep_arg():
		await _sweep()
		print("UE DONE")
		get_tree().quit()
		return
	# Прогрів шейдерів і кешів на всіх видах без запису, щоб перший вид не ніс компіляцію.
	for v: Array in VIEWS:
		await _goto(v)
		await get_tree().create_timer(1.5, true, false, true).timeout
	for v: Array in VIEWS:
		await _measure(v)
	_write("frametimes.csv", _csv)
	_write("cams.txt", _cams)
	print("UE DONE")
	get_tree().quit()


func _args_text() -> String:
	var path: String = SAVE_DIR + "/ue_args.txt"
	if OS.get_name() != "Android" or not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path)


func _sweep_arg() -> bool:
	return _args_text().contains("--sweep")


## Для відеозапису екрана: дотиковий пан зуму 12 по всій дошці (кутами й центром), камера веде палець до точки.
func _sweep() -> void:
	for v: Array in VIEWS:
		await _goto(v)
		await get_tree().create_timer(1.0, true, false, true).timeout
	await _goto(["sweep", Vector2i(13, 10), 12.0])
	var b: Board = MatchService.state.board
	var m: float = 3.0
	var pts: Array[Vector3] = []
	for c: Vector2 in [Vector2(m, m), Vector2(b.width - 1 - m, m), Vector2(b.width - 1 - m, b.height - 1 - m), Vector2(m, b.height - 1 - m),
			Vector2(b.width * 0.5, b.height * 0.5)]:
		pts.append(Vector3(c.x, 0.0, c.y))
	print("UE sweep START")
	var cam: Camera3D = get_viewport().get_camera_3d()
	var vis: Rect2 = get_viewport().get_visible_rect()
	var centre: Vector2 = vis.size * 0.5
	_send_touch(centre, true)
	for p: Vector3 in pts:
		var guard: float = 0.0
		while guard < 8.0:
			await get_tree().process_frame
			var dt: float = 0.0166
			guard += dt
			var f: Vector3 = _rig.global_position
			if Vector2(p.x - f.x, p.z - f.z).length() < 0.6:
				break
			var d: Vector2 = cam.unproject_position(2.0 * f - p) - centre
			d = d.limit_length(PAN_PX_PER_S * 2.0 * dt)
			var drag := InputEventScreenDrag.new()
			drag.index = 0
			drag.position = centre + d
			drag.relative = d
			drag.velocity = d / dt
			Input.parse_input_event(drag)
	_send_touch(centre, false)
	print("UE sweep END")


func _goto(v: Array) -> void:
	_rig.center_on(v[1])
	_rig.zoom_by(float(v[2]) / _rig.zoom_level)
	await get_tree().create_timer(SETTLE_S, true, false, true).timeout
	# Зум наздогнав ціль (експоненційно, ZOOM_SNAP_EPSILON); фокус вертаємо точно на тайл.
	_rig.center_on(v[1])
	await get_tree().create_timer(0.5, true, false, true).timeout


func _measure(v: Array) -> void:
	_view = v[0]
	await _goto(v)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var pitch: float = -cam.global_rotation_degrees.x
	var line: String = "%s focus_tile %s zoom_level %.4f rig_pos %s cam_pos %s cam_rot_deg %s pitch_deg %.3f fov_v_deg %.2f keep_aspect %d pitch_for %.3f" % [
			_view, str(v[1]), _rig.zoom_level, str(_rig.global_position), str(cam.global_position),
			str(cam.global_rotation_degrees), pitch, cam.fov, cam.keep_aspect, _rig.pitch_for(_rig.zoom_level)]
	_cams += line + "\n"
	print("UE cam ", line)
	# Кадр без HUD: дві кадри затримки, щоб ввід/анімація не заважали.
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var err: Error = img.save_png(SAVE_DIR + "/" + _view + ".png")
	print("UE shot ", _view, " ", img.get_size(), " err ", err)
	# Нерухомо.
	await _record("static", STATIC_S, false)
	# Пан дотиками навколо фокуса.
	await _record("pan", PAN_S, true)
	_rig.center_on(v[1])


func _record(phase: String, secs: float, pan: bool) -> void:
	_phase = phase
	_frames = PackedFloat64Array()
	_cap_seen = {}
	_last_usec = 0
	_recording = true
	var vis: Rect2 = get_viewport().get_visible_rect()
	var finger: Vector2 = vis.size * 0.5
	if pan:
		_send_touch(finger, true)
	var t: float = 0.0
	while t < secs:
		await get_tree().process_frame
		var dt: float = _frames[_frames.size() - 1] / 1000.0 if not _frames.is_empty() else 0.016
		t += dt
		if pan:
			# Вісімка навколо фокуса, як у device_pacing --mode=touch: relative — чесний рух пальця.
			var vv := Vector2(cos(t * 0.9), sin(t * 0.6) * 0.7) * PAN_PX_PER_S * dt
			finger = (finger + vv).clamp(vis.position + vis.size * 0.15, vis.end - vis.size * 0.15)
			var drag := InputEventScreenDrag.new()
			drag.index = 0
			drag.position = finger
			drag.relative = vv
			drag.velocity = vv / maxf(dt, 0.001)
			Input.parse_input_event(drag)
	_recording = false
	if pan:
		_send_touch(finger, false)
	print("UE %s %s %s caps %s" % [_view, phase, _stats(_frames), str(_cap_seen)])


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	if _recording and _last_usec > 0:
		var ms: float = float(now - _last_usec) / 1000.0
		_frames.append(ms)
		var cap: int = Engine.max_fps
		_cap_seen[cap] = int(_cap_seen.get(cap, 0)) + 1
		_csv += "%s,%s,%.3f,%d\n" % [_view, _phase, ms, cap]
	_last_usec = now


func _send_touch(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = pos
	ev.pressed = pressed
	Input.parse_input_event(ev)


func _write(name: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(SAVE_DIR + "/" + name, FileAccess.WRITE)
	if f == null:
		print("UE write failed ", name, " ", FileAccess.get_open_error())
		return
	f.store_string(text)


func _stats(f: PackedFloat64Array) -> String:
	if f.is_empty():
		return "n 0"
	var s: PackedFloat64Array = f.duplicate()
	s.sort()
	var n: int = f.size()
	var over33: int = 0
	var worst: float = 0.0
	var acc: float = 0.0
	var cnt: int = 0
	for ms: float in f:
		over33 += int(ms > 33.4)
		acc += ms
		cnt += 1
		if acc >= 1000.0:
			worst = maxf(worst, acc / cnt)
			acc = 0.0
			cnt = 0
	return "n %d over33 %d p50 %.2f p95 %.2f p99 %.2f max %.2f worst1s_mean %.2f" % [n, over33, s[n / 2], s[int(n * 0.95)], s[int(n * 0.99)], s[n - 1], worst]
