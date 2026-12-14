extends Node
## Звірка двох замірів вартості лісу на пристрої (Pixel): нокаутів device_diag і «старе проти нового» device_forest_light — в одному
## APK, на одному коміті, на тих самих масштабах. River z12, запечена земля, без MSAA, налаштування графіки як у device_diag.
##
## Кожен стан стоїть між двома замірами бази (`old` — шейдер крон зі світлом рушія): `FC <масштаб> <стан> <мс> base <a>/<b> delta <різниця>`.
## Додатково в кожному заміру — час кадру на годиннику (медіана різниць між frame_post_draw) і CPU-час вʼюпорта: якщо GPU-мс
## не рухається разом із годинником, міряється не робота GPU.
## Стани «d_*» — рівно те, що робив device_diag (правка лише злитого шейдера крон), «l_*» — що робить device_forest_light (усі шейдери крон).
## Аргументи (fc_args.txt у SAVE_DIR на Android, після `--` на ПК): --scale=0.5 --rounds=4 --variants=a,b --vsync=off --warm=0
## Частоту GPU пише device_forest_cost.sh з тими ж мітками epoch (FCR-рядки).

const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
const ALL_VARIANTS: PackedStringArray = ["hidden", "d_amb", "d_shd", "d_ambshd", "d_a2c", "d_unsh", "l_new_batch", "l_new", "l_amb", "l_shd", "veg_hidden", "v_amb", "v_shd", "v_ambshd", "n_noaniso", "n_triv_disc", "n_nolight"]
const AMB_LINE: String = "EMISSION += ALBEDO * foliage_ambient;"
const MODES: String = ", ambient_light_disabled, shadows_disabled"
const RM: String = "render_mode cull_disabled, depth_draw_opaque,"
const A2C: Array = [
	["alpha_to_coverage, ambient_light_disabled, shadows_disabled;", "ambient_light_disabled, shadows_disabled;"],
	["ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));", "if (t.a < cut) { discard; }"]]

var _vp: RID
var _screen: BattleScreen
var _bv: BoardView
var _settings: Node
var _forest_node: Node3D
var _veg_node: Node3D
var _batch: Shader
var _fades: Array[Shader] = []
## Код «світло рушія» для злитого шейдера й шейдерів розчинення, у тому ж порядку, що й `_all`.
var _old: Array[String] = []
var _new: Array[String] = []
var _vshader: Shader
var _vsrc: String = ""


func _args() -> PackedStringArray:
	var path: String = SAVE_DIR + "/fc_args.txt"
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
	Engine.max_fps = 0
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	print("FC cfg ", " ".join(_args()), " renderer ", RenderingServer.get_current_rendering_method(), " vsync ", DisplayServer.window_get_vsync_mode(), " hz ", DisplayServer.screen_get_refresh_rate())
	await _open()
	await _measure()
	print("FC DONE")
	get_tree().quit()


func _open() -> void:
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/river.tres") as MapData, 2, 1)
	_bv = _screen.get_node("%BoardView")
	var ground: GroundSurface = _bv.get_node("Ground")
	ground.visible = false
	await ground.bake((_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	_settings = get_node(^"/root/SettingsService")
	_settings.set("render_scale", 0.6)
	_settings.set("msaa", 0)
	_settings.set("shadows", 1)
	for fx: String in ["fx_sky_reflection", "fx_rain_ripples", "fx_cloud_shadows"]:
		_settings.set(fx, true)
	_settings.call("apply_graphics")
	get_tree().root.msaa_3d = Viewport.MSAA_DISABLED
	_bv.apply_msaa(Viewport.MSAA_DISABLED)
	Engine.max_fps = 0
	if _arg("vsync", "") == "off":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	print("FC vsync now ", DisplayServer.window_get_vsync_mode())
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	rig.zoom_by(12.0 / rig.zoom_level)
	_forest_node = _bv.get_node("Forest")
	_veg_node = _bv.get_node("Vegetation")
	var f: ForestLayer = _bv.forest()
	_batch = f._batch_shader
	_fades.append_array([])
	for m: ShaderMaterial in f._fade_color.values():
		if not _fades.has(m.shader):
			_fades.append(m.shader)
	for m: ShaderMaterial in f._fade_mat.values():
		if not _fades.has(m.shader):
			_fades.append(m.shader)
	for s: Shader in [_batch] + _fades:
		_new.append(s.code)
		_old.append(ForestLayer.without_cheap_light(s.code))
	_vshader = VegetationLayer._batch_shader(&"plant")
	_vsrc = _vshader.code
	print("FC shaders batch+%d fades, new!=old %s, batch has amb %s" % [_fades.size(), _new[0] != _old[0], _new[0].contains(MODES)])
	await get_tree().create_timer(6.0).timeout


func _all() -> Array[Shader]:
	var out: Array[Shader] = [_batch]
	out.append_array(_fades)
	return out


func _set_codes(codes: Array[String]) -> void:
	var sh: Array[Shader] = _all()
	for i in sh.size():
		sh[i].code = codes[i]


func _apply(src: String, pairs: Array) -> String:
	var code: String = src
	for p: Array in pairs:
		if not code.contains(p[0]):
			print("FC MISSING ", p[0])
		code = code.replace(p[0], p[1])
	return code


## Лише злитий шейдер (як device_diag) зі змінами `pairs` над кодом «світло рушія».
func _batch_only(pairs: Array) -> void:
	_set_codes(_old)
	_batch.code = _apply(_old[0], pairs)


func _state(name: String) -> void:
	_forest_node.visible = true
	_vshader.code = _vsrc
	_veg_node.visible = true
	match name:
		"n_noaniso":
			_set_codes(_old)
			_batch.code = _apply(_new[0], [["filter_linear_mipmap_anisotropic", "filter_linear_mipmap"]])
		"n_triv_disc":
			_set_codes(_old)
			_batch.code = _swap_frag(_new[0], "void fragment() {\n\tvec4 t = texture(albedo_tex, UV);\n\tALBEDO = vec3(0.2, 0.3, 0.1) * t.rgb;\n\tROUGHNESS = 1.0;\n\tALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = alpha_cutoff; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));\n}\n\n")
		"n_nolight":
			_set_codes(_old)
			var c3: String = _new[0]
			var i: int = c3.find("void light() {")
			_batch.code = c3.substr(0, i) if i > 0 else c3
		"veg_hidden":
			_set_codes(_old)
			_veg_node.visible = false
		"v_amb":
			_set_codes(_old)
			_vshader.code = _apply(_vsrc, [[RM, "render_mode ambient_light_disabled, cull_disabled, depth_draw_opaque,"]])
		"v_shd":
			_set_codes(_old)
			_vshader.code = _apply(_vsrc, [[RM, "render_mode shadows_disabled, cull_disabled, depth_draw_opaque,"]])
		"v_ambshd":
			_set_codes(_old)
			_vshader.code = _apply(_vsrc, [[RM, "render_mode ambient_light_disabled, shadows_disabled, cull_disabled, depth_draw_opaque,"]])
		"old":
			_set_codes(_old)
		"hidden":
			_set_codes(_old)
			_forest_node.visible = false
		"d_amb":
			_batch_only([[RM, "render_mode ambient_light_disabled, cull_disabled, depth_draw_opaque,"]])
		"d_shd":
			_batch_only([[RM, "render_mode shadows_disabled, cull_disabled, depth_draw_opaque,"]])
		"d_ambshd":
			_batch_only([[RM, "render_mode ambient_light_disabled, shadows_disabled, cull_disabled, depth_draw_opaque,"]])
		"d_unsh":
			_batch_only([[RM, "render_mode unshaded, cull_disabled, depth_draw_opaque,"]])
		"d_a2c":
			_set_codes(_old)
			# Рівно як у device_diag: пара A2C шукалась у коді з уже вимкненим світлом; тут — у коді з світлом рушія.
			_batch.code = _apply(_old[0], [[", alpha_to_coverage;", ";"], A2C[1]])
		"l_new_batch":
			_set_codes(_old)
			_batch.code = _new[0]
		"l_new":
			_set_codes(_new)
		"l_amb":
			var c: Array[String] = []
			for s: String in _new:
				c.append(s.replace(", shadows_disabled", ""))
			_set_codes(c)
		"l_shd":
			var c2: Array[String] = []
			for s: String in _old:
				c2.append(s.replace(RM, "render_mode shadows_disabled, cull_disabled, depth_draw_opaque,").replace("render_mode cull_disabled, depth_draw_always,", "render_mode shadows_disabled, cull_disabled, depth_draw_always,"))
			_set_codes(c2)


## Тіло fragment() від початку до light() (чи до кінця коду) замінюється на `body`.
func _swap_frag(code: String, body: String) -> String:
	var i: int = code.find("void fragment() {")
	var j: int = code.find("void light() {")
	if i < 0:
		print("FC MISSING fragment()")
		return code
	if j < 0 or j < i:
		return code.substr(0, i) + body
	return code.substr(0, i) + body + code.substr(j)


## Медіани 15 кадрів: GPU, годинник між кадрами, CPU вʼюпорта. Дві медіани GPU поспіль у межах 3 %.
func _read() -> Dictionary:
	await get_tree().create_timer(2.0).timeout
	var prev: float = -1.0
	var t0: float = Time.get_unix_time_from_system()
	var res: Dictionary = {}
	for attempt in 4:
		for f in 20:
			await RenderingServer.frame_post_draw
		var g: Array[float] = []
		var w: Array[float] = []
		var c: Array[float] = []
		var last: int = Time.get_ticks_usec()
		for f in 15:
			await RenderingServer.frame_post_draw
			var now: int = Time.get_ticks_usec()
			w.append((now - last) / 1000.0)
			last = now
			g.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
			c.append(RenderingServer.viewport_get_measured_render_time_cpu(_vp))
		g.sort()
		w.sort()
		c.sort()
		res = {"gpu": g[7], "wall": w[7], "cpu": c[7], "ok": prev > 0.0 and absf(g[7] - prev) <= 0.03 * prev, "t0": t0, "t1": Time.get_unix_time_from_system()}
		if res["ok"]:
			return res
		prev = g[7]
	return res


func _luma() -> String:
	var img: Image = get_viewport().get_texture().get_image()
	var s := Vector3.ZERO
	var n: int = 0
	for y in range(0, img.get_height(), 8):
		for x in range(0, img.get_width(), 8):
			var col: Color = img.get_pixel(x, y)
			s += Vector3(col.r, col.g, col.b)
			n += 1
	return "%.4f/%.4f/%.4f" % [s.x / n, s.y / n, s.z / n]


func _measure() -> void:
	var rounds: int = int(_arg("rounds", "4"))
	var scale: float = float(_arg("scale", "0.5"))
	var variants: PackedStringArray = ALL_VARIANTS
	if _arg("variants", "") != "":
		variants = _arg("variants", "").split(",")
	get_tree().root.scaling_3d_scale = scale
	_state("old")
	await get_tree().create_timer(4.0).timeout
	var a: Dictionary = await _read()
	for r in rounds:
		for v: String in variants:
			_state(v)
			var off: Dictionary = await _read()
			var shot: String = ""
			if r == 0:
				shot = " luma " + _luma()
			_state("old")
			var b: Dictionary = await _read()
			var flag: String = "" if a["ok"] and off["ok"] and b["ok"] and absf(a["gpu"] - b["gpu"]) <= 0.05 * a["gpu"] else " UNSTABLE"
			var base: float = (a["gpu"] + b["gpu"]) * 0.5
			print("FC %.2f %s %.2f base %.2f/%.2f delta %.2f wall %.1f/%.1f/%.1f cpu %.1f%s%s" % [scale, v, off["gpu"], a["gpu"], b["gpu"], off["gpu"] - base, a["wall"], off["wall"], b["wall"], off["cpu"], flag, shot])
			print("FCR %.2f %s %.3f %.3f %.3f %.3f %.3f %.3f %.2f %.2f %.2f %.1f %.1f %.1f" % [scale, v, a["t0"], a["t1"], off["t0"], off["t1"], b["t0"], b["t1"], a["gpu"], off["gpu"], b["gpu"], a["wall"], off["wall"], b["wall"]])
			a = b
