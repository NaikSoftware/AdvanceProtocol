extends Node
## Ритм кадрів боя на пристрої (Pixel): як гра, без підмін — типові налаштування SettingsService, вертикальна
## синхронізація ввімкнена, ліміт кадрів із налаштувань. Для кожної мапи й зуму камера 20 с безперервно панорамується
## (скрипт), кадр міряється між двома _process. Рядки:
##   `PC <мапа> z<зум> n <кадрів> over16.7 <%> over20 <%> over33 <шт> p50 <мс> p95 <мс> p99 <мс> max <мс> open_max <мс>`
## open_max — найдовший кадр у перші 3 с після відкриття бою (компіляція шейдерів, перемикання світла й A2C).
## `--mode=touch` (типово) — пан як гравець: InputEventScreenTouch + щокадру InputEventScreenDrag через Input.parse_input_event,
## тож працює справжній шлях BattleScreen (`_input`, стеження за простоєм, ріг). `--mode=ext` — див. EXT_SWIPE у device_pacing.sh. `--mode=script` — старий пан викликом
## rig.pan() без жодного вводу (знімає й не знімає обмеження спокою — див. `cap_*`). У рядку `PC`: `cap_min/cap_max` —
## найменше й найбільше Engine.max_fps за кадри запису, `capped` — скільки кадрів обмеження було нижче за початкове.
## `--jit` — розбивка кожного кадру: wall (між двома _process), proc (від _process до frame_pre_draw: усі _process, ввід, сигнали),
## draw (frame_pre_draw..frame_post_draw: CPU рендера й очікування present), tail (після post_draw до наступного _process:
## ліміт кадрів і vsync), монітор TIME_PROCESS, CPU- і GPU-час вʼюпорта. Рядки `PCJ` — підсумок по складових і за типом довгих кадрів
## (>20 мс), `PCJW` — найгірші кадри. `--off=bars,contacts,props,units` вимикає _process цих вузлів (bars — ховає 2D-шар HP) (вартість = різниця TIME_PROCESS).
## `--sustain=N` — лише River z12, N секунд пану; `PCW <с> ...` — вікно за 30 с тих самих метрик (нагрів).
## Аргументи на Android — слова з pc_args.txt у SAVE_DIR. `--only=river_z12,...`
## `--variants=a,b --rounds=N --pan=S` — варіанти (`_variant`, `nosel` — без вибраного юніта) по черзі на кожній мапі, N кіл,
## S секунд пану; мітка `PCF <мапа_зум>@<варіант>`. ГП-час порівнювати лише за однакового ритму кадрів: вище за ≈16,7 мс
## гра падає на 25/33 мс, частота ГП знижується, і заміряний ГП-час кожного варіанта там ≈19,5/≈22 мс незалежно від шейдера.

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
var _cap0: int = 0
## Ліміт кадрів на початку запису поточного проходу (з варіантом `f<N>` — не початковий).
var _scene_cap: int = 0
## Початок запису пану (мкс): стовпчик часу в рядках `--jit`, щоб відділити кадри старту пану від решти.
var _rec_start_usec: int = 0
var _jit: bool = false
var _j_start: float = 0.0
var _j_pre: float = 0.0
var _j_post: float = 0.0
var _j_rows: Array = []
## Секундні вікна для зіставлення з частотою GPU (logcat -v epoch + freq_<тег>.log): `PCF <мапа_зум> <ГП мс середнє> <кадри мс...>`.
var _tag: String = ""
var _win: PackedFloat64Array = PackedFloat64Array()
var _win_ms: float = 0.0
var _win_gpu: float = 0.0
var _cap_min: int = 0
var _cap_max: int = 0
var _capped: int = 0
var _cur_variant: String = ""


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
			" refresh ", DisplayServer.screen_get_refresh_rate(),
			" swappy ", ProjectSettings.get_setting("display/window/frame_pacing/android/enable_frame_pacing", "-"),
			"/", ProjectSettings.get_setting("display/window/frame_pacing/android/swappy_mode", "-"))
	_cap0 = Engine.max_fps
	_jit = _args().has("--jit")
	if _jit:
		RenderingServer.frame_pre_draw.connect(func() -> void: _j_pre = Time.get_ticks_usec() / 1000.0)
		RenderingServer.frame_post_draw.connect(func() -> void: _j_post = Time.get_ticks_usec() / 1000.0)
	var sustain: float = float(_arg("sustain", "0"))
	if sustain > 0.0:
		await _scene("river", 12.0, sustain)
	else:
		var only: PackedStringArray = _arg("only", "").split(",", false)
		# `--variants=a,b,c --rounds=N` — варіанти по черзі на кожній мапі, N кіл: A/B в одному процесі й одному нагріві.
		var variants: PackedStringArray = _arg("variants", _arg("variant", "")).split(",", false)
		if variants.is_empty():
			variants = PackedStringArray([""])
		var pan_s: float = float(_arg("pan", str(PAN_S)))
		for r: int in int(_arg("rounds", "1")):
			for s: Array in SCENES:
				var tag: String = "%s_z%d" % [s[0], int(s[1])]
				if only.is_empty() or tag in only:
					for v: String in variants:
						_cur_variant = v
						await _scene(s[0], s[1], pan_s)
	print("PC DONE")
	get_tree().quit()


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()
	if _recording and _last_usec > 0:
		_frames.append(float(now - _last_usec) / 1000.0)
		var cap: int = Engine.max_fps
		_cap_min = mini(_cap_min, cap) if _cap_min != -1 else cap
		_cap_max = maxi(_cap_max, cap)
		_capped += int(cap != _scene_cap)
		var ms: float = _frames[_frames.size() - 1]
		_win.append(ms)
		_win_ms += ms
		if _jit and _tag != "" and _j_start > 0.0:
			var st: float = now / 1000.0
			_j_rows.append([st - _j_start, _j_pre - _j_start, _j_post - _j_pre, st - _j_post,
					Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
					RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()),
					RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()),
					(Time.get_ticks_usec() - _rec_start_usec) / 1e6])
		_win_gpu += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		if _win_ms >= 1000.0 and _tag != "":
			var parts: PackedStringArray = PackedStringArray()
			for f: float in _win:
				parts.append("%.1f" % f)
			print("PCF %s %.1f %s" % [_tag, _win_gpu / _win.size(), " ".join(parts)])
			_win = PackedFloat64Array()
			_win_ms = 0.0
			_win_gpu = 0.0
	_last_usec = now
	_j_start = now / 1000.0


func _scene(map: String, zoom: float, pan_s: float) -> void:
	if _arg("scale", "") != "":
		get_tree().root.scaling_3d_scale = float(_arg("scale", "0.6"))
	# Варіант `s0.55` — масштаб 3D-рендера на цей прохід: масштаби по черзі в одному процесі й одному нагріві.
	# Частини через «/»: `s0.50/g:A1+C3` — масштаб і вимикачі легшої землі (GroundBake.VARIANTS).
	var ground_defs: PackedStringArray = []
	for part: String in _cur_variant.split("/", false):
		if part.begins_with("s") and part.substr(1).is_valid_float():
			get_tree().root.scaling_3d_scale = float(part.substr(1))
		elif part.begins_with("g:"):
			ground_defs = part.substr(2).split("+", false)
	if _screen != null:
		_screen.free()
		await get_tree().process_frame
	# Варіант `f60` — ліміт кадрів на цей прохід (BattleScreen бере його за свій при setup): ціль Swappy
	# max(період панелі, 1/max_fps), тож 120 на панелі 120 Гц при примусових 60 Гц від SurfaceFlinger — інша сітка, ніж 60.
	Engine.max_fps = _cap0
	if _cur_variant.begins_with("f") and _cur_variant.substr(1).is_valid_int():
		Engine.max_fps = int(_cur_variant.substr(1))
	_scene_cap = Engine.max_fps
	_frames = PackedFloat64Array()
	_last_usec = 0
	_tag = ""
	_recording = true
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	# Запечена земля — як на екрані завантаження гри (BoardView.bake_ground): без неї живий шейдер землі 4× важчий.
	var ground: GroundSurface = (_screen.get_node("%BoardView") as Node).get_node("Ground")
	ground.visible = false
	await ground.bake((_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	if not ground_defs.is_empty():
		var gm := ground.material_override as ShaderMaterial
		var vm := ShaderMaterial.new()
		vm.shader = GroundBake.variant_shader(ground_defs)
		GroundBake.copy_parameters(gm, vm)
		ground.material_override = vm
	_apply_hide(_screen)
	_apply_off(_screen)
	# `--sel=crossroads_z12,...` — вибраний юніт лише на цих мапах і зумах.
	var sel_only: PackedStringArray = _arg("sel", "").split(",", false)
	if (_args().has("--select") or "%s_z%d" % [map, int(zoom)] in sel_only) and _cur_variant != "nosel":
		# Як у партії: вибраний юніт показує зони руху (§3.13) — контури лягають поверх землі й лісу.
		var sel: Unit = MatchService.state.units_of(0)[0]
		_screen.input_controller().select_unit(sel)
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
	_tag = "%s_z%d%s" % [map, int(zoom), "" if _cur_variant == "" else "@" + _cur_variant]
	_win = PackedFloat64Array()
	_win_ms = 0.0
	_win_gpu = 0.0
	_cap_min = -1
	_cap_max = 0
	_capped = 0
	_rec_start_usec = Time.get_ticks_usec()
	var touch: bool = _arg("mode", "touch") == "touch"
	var vis: Rect2 = get_viewport().get_visible_rect()
	var finger: Vector2 = vis.size * 0.5
	if touch:
		_send_touch(finger, true)
	var t: float = 0.0
	# `--mode=ext` — пан ведуть ззовні (device_pacing.sh EXT_SWIPE=1: `adb shell input swipe` іде системним шляхом
	# вводу, як палець, разом із підсиленням частот на дотик; Input.parse_input_event цей шлях оминає).
	var nopan: bool = _args().has("--nopan") or _arg("mode", "touch") == "ext"
	var window_start: int = 0
	var next_window: float = 30.0
	while t < pan_s:
		await get_tree().process_frame
		var dt: float = _frames[_frames.size() - 1] / 1000.0 if not _frames.is_empty() else 0.016
		t += dt
		# Вісімка: камера ходить туди й назад по дошці, не впираючись у межі.
		var v := Vector2(cos(t * 0.9), sin(t * 0.6) * 0.7) * PAN_PX_PER_S * dt
		if not nopan:
			if touch:
				# Позиція лишається на екрані, а relative — чесний рух пальця.
				finger = (finger + v).clamp(vis.position + vis.size * 0.15, vis.end - vis.size * 0.15)
				var drag := InputEventScreenDrag.new()
				drag.index = 0
				drag.position = finger
				drag.relative = v
				drag.velocity = v / maxf(dt, 0.001)
				Input.parse_input_event(drag)
			else:
				_rig.pan(v)
		if pan_s > 60.0 and t >= next_window:
			print("PCW %d %s" % [int(next_window), _stats(_frames.slice(window_start))])
			window_start = _frames.size()
			next_window += 30.0
	_recording = false
	var tag_done: String = _tag
	_tag = ""
	if _jit:
		_print_jit(tag_done)
	if touch:
		_send_touch(finger, false)
	print("PCT process_ms %.1f physics_ms %.1f gpu_ms %.1f cpu_render_ms %.1f draws %d prims %d" % [
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()),
			RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))])
	print("PC %s z%d @%s scale %.2f [hide=%s] %s cap_min %d cap_max %d capped %d cap0 %d cam %s open_max %.1f" % [
			map, int(zoom), _cur_variant, get_tree().root.scaling_3d_scale, _arg("hide", "-"), _stats(_frames), _cap_min, _cap_max, _capped, _cap0, str(_rig.global_position), open_max])


## `--hide=forest,veg,shadow` — розбивка вартості кадру (лише для діагностики, не для заміру гри): ліс, рослинність, тіні сонця.
func _apply_hide(screen: Node) -> void:
	var what: PackedStringArray = _arg("hide", "").split(",", false)
	var bv: Node = screen.get_node("%BoardView")
	if "forest" in what:
		(bv.get_node("Forest") as Node3D).visible = false
	if "veg" in what:
		(bv.get_node("Vegetation") as Node3D).visible = false
	if "shadow" in what:
		for l: Node in screen.find_children("*", "DirectionalLight3D", true, false):
			(l as DirectionalLight3D).shadow_enabled = false
	# Розбивка бази (кожен пункт окремо від решти): вода, юніти з плямами/смугами, земля плоска без світла, небо кольором,
	# зонд відбиттів, дощ, тіні хмар, будівлі/реквізит.
	if "water" in what:
		(bv.get_node("Water") as Node3D).visible = false
	if "units" in what:
		(screen.get_node("Units") as Node3D).visible = false
		screen._contacts.visible = false
		screen._hp_overlay.visible = false
	if "ground" in what:
		var flat := StandardMaterial3D.new()
		flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flat.albedo_color = Color(0.35, 0.37, 0.25)
		(bv.get_node("Ground") as GeometryInstance3D).material_override = flat
	if "sky" in what:
		var env: Environment = (screen.get_node("WeatherRig") as WorldEnvironment).environment
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.5, 0.52, 0.55)
	if "probe" in what:
		(bv.get_node("ReflectionProbe") as Node3D).visible = false
	if "rain" in what:
		((screen.get_node("WeatherRig") as WeatherRig).rain as Node3D).visible = false
	if "cloudsh" in what:
		RenderingServer.global_shader_parameter_set(&"cloud_shadow_strength", 0.0)
	if "props" in what:
		(bv.get_node("Props") as Node3D).visible = false


func _col(rows: Array, i: int) -> PackedFloat64Array:
	var c := PackedFloat64Array()
	for r: Array in rows:
		c.append(r[i])
	return c


func _pcts(c: PackedFloat64Array) -> String:
	if c.is_empty():
		return "-"
	var s: PackedFloat64Array = c.duplicate()
	s.sort()
	var n: int = s.size()
	var sum: float = 0.0
	for v: float in s:
		sum += v
	return "mean %.2f p50 %.2f p95 %.2f p99 %.2f max %.2f" % [sum / n, s[n / 2], s[int(n * 0.95)], s[int(n * 0.99)], s[n - 1]]


## Рядок: [wall, proc, draw, tail, TIME_PROCESS, cpu_render, gpu] (мс), [7] — секунди від початку пану. Довгий кадр (>20 мс) — до складової, що його пояснює.
func _print_jit(tag: String) -> void:
	var rows: Array = _j_rows
	_j_rows = []
	for i: int in 7:
		print("PCJ %s %s %s" % [tag, ["wall", "proc", "draw", "tail", "TIME_PROCESS", "cpu_render", "gpu"][i], _pcts(_col(rows, i))])
	var kinds: Dictionary = {}
	var long_rows: Array = []
	for r: Array in rows:
		if r[0] <= 20.0:
			continue
		long_rows.append(r)
		var k: String = "other"
		if r[1] > 10.0:
			k = "proc>10"
		elif r[2] > 12.0:
			k = "draw>12"
		elif r[6] > 15.0:
			k = "gpu>15"
		elif r[3] > 10.0:
			k = "tail>10"
		kinds[k] = int(kinds.get(k, 0)) + 1
	print("PCJ %s long(>20ms) %d of %d kinds %s" % [tag, long_rows.size(), rows.size(), str(kinds)])
	# `--jitctx` — кожен довгий кадр із сусідами (i-4..i+2): ГП-час вʼюпорта читається із запізненням на кадр-два,
	# тож перевантаження ГП видно в рядках перед довгим кадром, а не в ньому самому.
	if _args().has("--jitctx"):
		for i: int in rows.size():
			if rows[i][0] <= 25.0:
				continue
			var ctx: PackedStringArray = PackedStringArray()
			for j: int in range(maxi(0, i - 4), mini(rows.size(), i + 3)):
				ctx.append("%s%.1f/%.1f/%.1f" % ["*" if j == i else "", rows[j][0], rows[j][2], rows[j][6]])
			print("PCJC %s %d t %.2f %s" % [tag, i, rows[i][7], " ".join(ctx)])
	long_rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for r: Array in long_rows.slice(0, 8):
		print("PCJW %s wall %.1f proc %.1f draw %.1f tail %.1f TP %.2f cpu_r %.2f gpu %.1f" % [tag, r[0], r[1], r[2], r[3], r[4], r[5], r[6]])


## `--off=bars,contacts,props,units` — вимкнути _process цих вузлів (розбивка вартості, не для гри).
func _apply_off(screen: Node) -> void:
	var what: PackedStringArray = _arg("off", "").split(",", false)
	if "bars" in what:
		# 2D-шар смуг і чисел кадру не має: вимкнути його — сховати.
		screen._hp_overlay.visible = false
	if "contacts" in what:
		screen._contacts.set_process(false)
	if "props" in what:
		(screen.get_node("%BoardView")._props as Node).set_process(false)
	if "units" in what:
		for u: Node in screen.find_children("*", "UnitView", true, false):
			u.set_process(false)


func _send_touch(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = pos
	ev.pressed = pressed
	Input.parse_input_event(ev)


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
