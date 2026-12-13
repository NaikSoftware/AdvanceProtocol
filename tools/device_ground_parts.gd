extends Node
## Розбивка вартості запеченої землі на пристрої й порівняння кадрів двох версій її шейдера в одному запуску.
## Аргументи — слова з gp_args.txt у SAVE_DIR (Android) чи користувацькі аргументи командного рядка.
##
## `--mode=ko` (типово): для кожної пари `--shots` (`карта:зум`, кілька через «;») мірить GPU-час (медіана 15 кадрів)
## варіантів `--v=імя:ВИМИКАЧ+ВИМИКАЧ,...` проти бази між двома замірами бази: `GP ko <карта_зум> <імя> <мс> база <мс>/<мс>
## різниця <мс>`. Вимикач `X` — `#define GP_X` у шейдері; його читає лише еталон tools/ground_ref (пункти K_X).
## `--base=ref|new` — який шейдер база (типово ref), `--vsh=ref|new` — на чому варіанти (типово ref).
## `--mode=ab`: ref проти new в одному запуску по колу (роль a/b — ref, v — new, імʼя new_minus_ref), щоб частота GPU не розводила.
## `--mode=cap`: кадри ref і new на зупиненому часі (`Engine.time_scale = 0`), `GP cap <мітка> <метрики>` і PNG
## `<мітка>_ref.png`, `<мітка>_new.png` у SAVE_DIR. `--shots=карта:зум[:x,y[:вигляд]];...`, `--global=імя=число`.
## `--scale=0.6` — масштаб 3D, типово 0.6 без MSAA, як на телефоні. `--rounds=3` — кіл замірів.
## `--mode=cap --v=імя:ВИМИКАЧ+...` — кадри шейдера гри без вимикачів (`<мітка>_base.png`) і кожного варіанта
## (`<мітка>_<імя>.png`, `GP cap <мітка> <імя>_vs_base <метрики>`): варіанти легшої землі (GroundBake.VARIANTS).
## `--scales=0.5,0.6` — те саме для кожного масштабу 3D в одному запуску (мітка з `_s0.5`).

const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
const REF_SHADER: String = "res://tools/ground_ref/ground_baked.gdshader"
const NEW_SHADER: String = "res://game/battle/shaders/ground_baked.gdshader"
const DEFAULT_V: String = "near:NEAR,detail:DETAIL,stones:STONES,roads:ROADS,redge:REDGE,rut:RUT,hill:HILL," \
		+ "rip:RIP,splash:SPLASH,sky:SKY,scars:SCARS,cloud:CLOUD,wind:WIND,coarse:COARSE,fine:FINE,detn:DET_N,t2:T2," \
		+ "dyn:RIP+SPLASH+SKY+SCARS+CLOUD+WIND,road_all:ROADS+REDGE+RUT," \
		+ "all:NEAR+STONES+ROADS+HILL+RIP+SPLASH+SKY+SCARS+CLOUD+WIND"

var _vp: RID
var _screen: BattleScreen
var _ground: GroundSurface
var _base_mat: ShaderMaterial


func _args() -> PackedStringArray:
	var path: String = SAVE_DIR + "/gp_args.txt"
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
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var root: Window = get_tree().root
	root.scaling_3d_scale = float(_arg("scale", "0.6"))
	root.msaa_3d = Viewport.MSAA_DISABLED
	print("GP cfg renderer ", RenderingServer.get_current_rendering_method(), " scale ", root.scaling_3d_scale,
			" msaa ", root.msaa_3d, " args ", " ".join(_args()))
	var mode: String = _arg("mode", "ko")
	var shots: PackedStringArray = _arg("shots", "river:12").split(";", false)
	var done: Array = []
	for s: String in shots:
		var f: PackedStringArray = s.split(":")
		var tag: String = "%s_z%s" % [f[0], f[1]]
		if f.size() > 2:
			tag += "_" + f[2].replace(",", "x")
		await _load_map(f[0], f[3] if f.size() > 3 else "")
		await _place(f[0], float(f[1]), f[2] if f.size() > 2 else "")
		var scales: PackedStringArray = _arg("scales", "").split(",", false)
		if scales.is_empty():
			scales = PackedStringArray([""])
		for sc: String in scales:
			var stag: String = tag
			if sc != "":
				get_tree().root.scaling_3d_scale = float(sc)
				stag = "%s_s%s" % [tag, sc]
				for i in 10:
					await get_tree().process_frame
			match mode:
				"ko":
					await _ko(stag)
				"ab":
					await _ab(stag)
				"cap":
					await _cap(stag)
			done.append(stag)
	print("GP DONE")
	get_tree().quit()


func _load_map(map: String, look: String) -> void:
	if _screen != null:
		_screen.free()
		await get_tree().process_frame
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	var weather := _screen.get_node("WeatherRig") as WeatherRig
	if look != "":
		weather.apply(load("res://game/battle/look/%s.tres" % look) as BattleLook)
	for g: String in _arg("global", "").split(",", false):
		var kv: PackedStringArray = g.split("=")
		RenderingServer.global_shader_parameter_set(StringName(kv[0]), float(kv[1]))
	_ground = (_screen.get_node("%BoardView") as Node).get_node("Ground")
	_ground.visible = false
	await _ground.bake(weather.applied_globals)
	_ground.visible = true
	_base_mat = _ground.material_override as ShaderMaterial
	SettingsService.shadows = SettingsService.Shadows.LOW
	SettingsService.apply_graphics()
	var root: Window = get_tree().root
	root.scaling_3d_scale = float(_arg("scale", "0.6"))
	root.msaa_3d = Viewport.MSAA_DISABLED
	_screen._board_view.apply_msaa(Viewport.MSAA_DISABLED)
	_pin()
	print("GP map %s look %s shader %s" % [map, look, _base_mat.shader.resource_path.get_file()])
	var rc: PackedStringArray = []
	var b: Board = MatchService.state.board
	for y in b.height:
		for x in b.width:
			if b.kind_at(Vector2i(x, y)) == Terrain.Kind.ROAD and (x * 7 + y * 3) % 11 == 0:
				rc.append("%d,%d" % [x, y])
	print("GP roads ", " ".join(rc))


## Бій сам гальмує кадри на нерухомому екрані (таймер спокою) і вмикає вертикальну синхронізацію: GPU тоді простоює, його
## частота скаче 396–1094 МГц, і заміри пливуть. Тримаємо кадри без обмежень і без синхронізації.
func _pin() -> void:
	var idle: Timer = _screen.get("_idle_timer") as Timer
	if idle != null:
		idle.stop()
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func _place(map: String, zoom: float, cell_s: String) -> void:
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	var cell: Vector2i = MatchService.state.units_of(0)[0].pos
	if cell_s != "":
		cell = Vector2i(int(cell_s.get_slice(",", 0)), int(cell_s.get_slice(",", 1)))
	rig.zoom_level = zoom
	rig.set("_zoom_target", zoom)
	rig.center_on(cell)
	rig._place_camera()
	for i in 20:
		await get_tree().process_frame


## Матеріал землі з шейдера `path` і вимикачами `defs` (`#define GP_<X>`): параметри — з запеченого матеріалу.
func _mat(path: String, defs: PackedStringArray) -> ShaderMaterial:
	var src: String = (load(path) as Shader).code
	var head: String = "shader_type spatial;\n"
	var inject: String = ""
	for d: String in defs:
		inject += "#define GP_%s\n" % d
	var sh := Shader.new()
	src = src.replace(head, head + inject)
	# Вимикачі, що правлять сам текст шейдера: NOANISO_BAKE — трилінійний фільтр без анізотропії для запечених текстур.
	if "NOANISO_BAKE" in defs:
		for n: String in ["bake_albedo", "bake_normal", "bake_mask"]:
			src = src.replace("uniform sampler2D %s : source_color, filter_linear_mipmap_anisotropic" % n, "uniform sampler2D %s : source_color, filter_linear_mipmap" % n)
			src = src.replace("uniform sampler2D %s : filter_linear_mipmap_anisotropic" % n, "uniform sampler2D %s : filter_linear_mipmap" % n)
	sh.code = src
	var m := ShaderMaterial.new()
	m.shader = sh
	GroundBake.copy_parameters(_base_mat, m)
	return m


## Заміри з часом (unix, с): частота GPU телефона пливе, тож аналіз лишає лише заміри на сталій максимальній частоті
## за журналом частоти з телефона (`GP m <мітка> <раунд> <імʼя> <роль> <t0> <t1> <мс>`).
func _m(tag: String, round_i: int, name: String, role: String) -> float:
	_pin()
	var t0: float = Time.get_unix_time_from_system()
	var ms: float = await _gpu()
	print("GP m %s %d %s %s %.3f %.3f %.2f" % [tag, round_i, name, role, t0, Time.get_unix_time_from_system(), ms])
	return ms


func _gpu() -> float:
	for f in 6:
		await RenderingServer.frame_post_draw
	var t: Array[float] = []
	for f in 15:
		await RenderingServer.frame_post_draw
		t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
	t.sort()
	return t[7]


func _warm(mats: Array) -> void:
	for m: ShaderMaterial in mats:
		_ground.material_override = m
		for f in 30:
			await get_tree().process_frame


func _ko(tag: String) -> void:
	var path_base: String = REF_SHADER if _arg("base", "ref") == "ref" else NEW_SHADER
	var path_v: String = REF_SHADER if _arg("vsh", "ref") == "ref" else NEW_SHADER
	var base: ShaderMaterial = _mat(path_base, PackedStringArray())
	var names: PackedStringArray = []
	var mats: Array = []
	for v: String in _arg("v", DEFAULT_V).split(",", false):
		names.append(v.get_slice(":", 0))
		mats.append(_mat(path_v, v.get_slice(":", 1).split("+", false)))
	await _warm([base] + mats)
	for r in int(_arg("rounds", "3")):
		for i in names.size():
			_ground.material_override = base
			await _m(tag, r, names[i], "a")
			_ground.material_override = mats[i]
			await _m(tag, r, names[i], "v")
			_ground.material_override = base
			await _m(tag, r, names[i], "b")


func _ab(tag: String) -> void:
	var mats: Dictionary = {"ref": _mat(REF_SHADER, PackedStringArray()), "new": _mat(NEW_SHADER, PackedStringArray())}
	await _warm(mats.values())
	for r in int(_arg("rounds", "3")) * 2:
		for k: Array in [["ref", "a"], ["new", "v"], ["ref", "b"]]:
			_ground.material_override = mats[k[0]]
			await _m(tag, r, "new_minus_ref", k[1])


func _cap(tag: String) -> void:
	for n: String in ["UI", "ReplayLayer"]:
		var c: Node = _screen.get_node_or_null(n)
		if c is CanvasLayer:
			(c as CanvasLayer).visible = false
	(_screen.get_node("%Units") as Node3D).visible = false
	((_screen.get_node("WeatherRig") as WeatherRig).rain as Node3D).visible = false
	var fog_clock: Timer = (_screen.get_node("%BoardView") as Node).get_node_or_null("FogClock")
	if fog_clock != null:
		fog_clock.stop()
	BoardView.fog_time = 0.0
	RenderingServer.global_shader_parameter_set(&"fog_time", 0.0)
	if _arg("v", "") != "":
		await _cap_variants(tag)
		return
	var mats: Dictionary = {"ref": _mat(REF_SHADER, PackedStringArray()), "new": _mat(NEW_SHADER, PackedStringArray())}
	await _warm(mats.values())
	Engine.time_scale = 0.0
	var imgs: Dictionary = {}
	for k: String in ["ref", "new", "ref"]:
		_ground.material_override = mats[k]
		for f in 8:
			await get_tree().process_frame
		var img: Image = get_viewport().get_texture().get_image()
		if k == "ref" and imgs.has("ref"):
			var m: Dictionary = img.compute_image_metrics(imgs["ref"], false)
			print("GP cap %s ref_vs_ref mean %.4f max %.1f rms %.4f" % [tag, m.mean, m.max, m.root_mean_squared])
			continue
		imgs[k] = img
		img.save_png("%s/%s_%s.png" % [SAVE_DIR if OS.get_name() == "Android" else "/tmp", tag, k])
	var d: Dictionary = (imgs["new"] as Image).compute_image_metrics(imgs["ref"], false)
	print("GP cap %s new_vs_ref mean %.4f max %.1f rms %.4f" % [tag, d.mean, d.max, d.root_mean_squared])
	Engine.time_scale = 1.0


## Кадри варіантів легшої землі проти шейдера гри на зупиненому часі.
func _cap_variants(tag: String) -> void:
	var names: PackedStringArray = ["base"]
	var mats: Array = [_mat(NEW_SHADER, PackedStringArray())]
	for v: String in _arg("v", "").split(",", false):
		names.append(v.get_slice(":", 0))
		mats.append(_mat(NEW_SHADER, v.get_slice(":", 1).split("+", false)))
	await _warm(mats)
	Engine.time_scale = 0.0
	var base: Image
	for i in names.size():
		_ground.material_override = mats[i]
		for f in 8:
			await get_tree().process_frame
		var img: Image = get_viewport().get_texture().get_image()
		img.save_png("%s/%s_%s.png" % [SAVE_DIR if OS.get_name() == "Android" else _arg("out", "/tmp"), tag, names[i]])
		if i == 0:
			base = img
		else:
			var d: Dictionary = img.compute_image_metrics(base, false)
			print("GP cap %s %s_vs_base mean %.4f max %.1f rms %.4f" % [tag, names[i], d.mean, d.max, d.root_mean_squared])
	_ground.material_override = mats[0]
	Engine.time_scale = 1.0
