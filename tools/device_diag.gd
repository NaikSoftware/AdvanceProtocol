extends Node
## Діагностика сталої частки кадру бою на пристрої (River z12, запечена земля, без MSAA). Режим і набір
## варіантів беруться з diag.json у SAVE_DIR (adb push), без нього — `DEFAULT`. Рядки DIAG у logcat.
##
## Режими:
## - `ts`: лічильники кадру (об'єкти, примітиви, виклики малювання — видимі й тіньові) і мітки часу
##   RenderingDevice, якщо рендерер їх віддає, для кожного з `scales`.
## - `ko`: кожен варіант з `variants` вимикається між двома замірами бази на кожному з `scales`;
##   `DIAG <масштаб> <варіант> off <мс> base <a>/<b> delta <різниця>`. Раунд, де бази розійшлися більш ніж на
##   `tol` (частка), позначено UNSTABLE.

const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
const DEFAULT: Dictionary = {
	"mode": "ko", "scales": [0.35, 0.75], "rounds": 3, "tol": 0.04, "msaa": 0,
	"variants": ["sun_shadow", "part:Forest", "part:Vegetation", "part:Ground", "probe_off"],
}
const A2C: Array = [
	["render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform, alpha_to_coverage;", "render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform;"],
	["ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));", "if (t.a < cut) { discard; }"]]
## Фрагмент без роботи: колір сталий, без відкидання. Вершини, таблиця батча й тіні лишаються.
const TRIV_FRAG: String = "void fragment() {\n\tALBEDO = vec3(0.2, 0.3, 0.1);\n\tROUGHNESS = 1.0;\n}\n\n"
## Те саме, але з відкиданням за альфою атласу: рештки alpha-test без решти шейдера.
const TRIV_DISC: String = "void fragment() {\n\tvec4 t = texture(albedo_tex, UV);\n\tif (t.a < alpha_cutoff) { discard; }\n\tALBEDO = vec3(0.2, 0.3, 0.1) * t.rgb;\n\tROUGHNESS = 1.0;\n}\n\n"

var _cfg: Dictionary = {}
var _vp: RID
var _screen: BattleScreen
var _bv: BoardView
var _settings: Node
var _toggles: Dictionary = {}
var _orig_cast: Dictionary = {}


func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	_cfg = DEFAULT.duplicate(true)
	var path: String = SAVE_DIR + "/diag.json"
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			_cfg.merge(parsed, true)
	print("DIAG cfg ", JSON.stringify(_cfg))
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	_settings = get_node(^"/root/SettingsService")
	await _open()
	match String(_cfg["mode"]):
		"ts":
			await _ts()
		"ko":
			await _ko()
		"inv":
			_inventory()
		"ref":
			await _ref()
	print("DIAG DONE")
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
	_settings.set("render_scale", 0.6)
	_settings.set("msaa", int(_cfg["msaa"]))
	_settings.set("shadows", 1)
	for fx: String in ["fx_sky_reflection", "fx_rain_ripples", "fx_cloud_shadows"]:
		_settings.set(fx, true)
	_settings.call("apply_graphics")
	get_tree().root.msaa_3d = int(_cfg["msaa"]) as Viewport.MSAA
	Engine.max_fps = 0
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	rig.zoom_by(float(_cfg.get("zoom", 12.0)) / rig.zoom_level)
	_build_toggles(rig)
	await get_tree().create_timer(6.0).timeout


func _build_toggles(rig: IsoCameraRig) -> void:
	var parts: Array[Node3D] = []
	for parent: Node in [_bv, _screen]:
		for n: Node in parent.get_children():
			if n is Node3D and n != _bv and n != rig and (n as Node3D).visible:
				parts.append(n)
	var names: PackedStringArray = []
	for p: Node3D in parts:
		names.append("%s(%s)" % [p.name, p.get_class()])
		_toggles["part:" + String(p.name)] = func(on: bool) -> void: p.visible = not on
	print("DIAG parts ", ", ".join(names))
	var suns: Array[Node] = _screen.find_children("*", "DirectionalLight3D", true, false)
	_toggles["sun_shadow"] = func(on: bool) -> void:
		for l: Node in suns:
			(l as DirectionalLight3D).shadow_enabled = not on
	_toggles["ui_off"] = func(on: bool) -> void:
		for cl: String in ["UI", "ReplayLayer"]:
			(_screen.get_node(cl) as CanvasLayer).visible = not on
	var env: Environment = (_screen.get_node("WeatherRig") as WorldEnvironment).environment
	_toggles["sky_off"] = func(on: bool) -> void:
		env.background_mode = Environment.BG_COLOR if on else Environment.BG_SKY
	_toggles["sun_off"] = func(on: bool) -> void:
		for l: Node in suns:
			(l as DirectionalLight3D).visible = not on
	var probe: ReflectionProbe = _bv.reflection_probe()
	_toggles["probe_off"] = func(on: bool) -> void: probe.visible = not on
	for root_name: String in ["Forest", "Vegetation"]:
		for g: Node in _bv.get_node(root_name).get_children():
			if g is Node3D:
				_toggles["geom:" + String(g.name)] = func(on: bool) -> void: (g as Node3D).visible = not on
	# Хто кидає тінь: листя лісу, рослини, решта (юніти, пропи, будівлі).
	var forest: Node3D = _bv.get_node("Forest")
	var veg: Node3D = _bv.get_node("Vegetation")
	var casters: Dictionary = {"forest": _geoms(forest), "veg": _geoms(veg)}
	var rest: Array = []
	for g: Node in _screen.find_children("*", "GeometryInstance3D", true, false):
		if not (casters["forest"] as Array).has(g) and not (casters["veg"] as Array).has(g):
			rest.append(g)
	casters["rest"] = rest
	for k: String in casters:
		var list: Array = casters[k]
		_toggles["cast_" + k] = func(on: bool) -> void:
			for g: GeometryInstance3D in list:
				if not _orig_cast.has(g):
					_orig_cast[g] = g.cast_shadow
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if on else _orig_cast[g]
		print("DIAG casters ", k, " ", list.size())
	# Шейдери листя: правимо код злитих батчів, як зонд лісу.
	var fshader: Shader = _bv.forest()._batch_shader
	var vshader: Shader = VegetationLayer._batch_shader(&"plant")
	var fsrc: String = ForestLayer.batch_code(RenderingServer.get_current_rendering_method())
	var vsrc: String = vshader.code
	_toggles["a2c_off"] = func(on: bool) -> void:
		fshader.code = _apply(fsrc, A2C) if on else fsrc
		vshader.code = _apply(vsrc, A2C) if on else vsrc
	_toggles["f_triv"] = func(on: bool) -> void:
		fshader.code = _swap_frag(_apply(fsrc, [A2C[0]]), TRIV_FRAG) if on else fsrc
	_toggles["f_triv_disc"] = func(on: bool) -> void:
		fshader.code = _swap_frag(_apply(fsrc, [A2C[0]]), TRIV_DISC) if on else fsrc
	# Усі змінні, що йдуть із вершинного шейдера, лишаються читаними: драйвер не викине їхні обчислення.
	var consume: String = "void fragment() {\n\tALBEDO = inst_tone * mix(COLOR.rgb, vec3(1.0), is_card) * (0.5 + 0.5 * piece_hash) + world_pos * 0.0001 + vec3(card_half + base_y + float(NORMAL.x)) * 0.0001;\n\tROUGHNESS = 1.0;\n}\n\n"
	_toggles["f_triv_consume"] = func(on: bool) -> void:
		fshader.code = _swap_frag(_apply(fsrc, [A2C[0]]), consume) if on else fsrc
	# Лише частка карток лишається: решта зсувається за кліп-простір (вироджені трикутники), решта шейдера — повна.
	for keep: int in [90, 75, 50, 25]:
		_toggles["forest_keep%d" % keep] = func(on: bool) -> void:
			fshader.code = _apply(fsrc, [["\n}\n\nvoid fragment() {", "\n\tif (piece_hash > %.2f) { POSITION = vec4(2.0, 2.0, 2.0, 1.0); }\n}\n\nvoid fragment() {" % (keep / 100.0)]]) if on else fsrc
	_toggles["f_unshaded"] = func(on: bool) -> void:
		fshader.code = _apply(fsrc, [["render_mode cull_disabled, depth_draw_opaque,", "render_mode unshaded, cull_disabled, depth_draw_opaque,"]]) if on else fsrc
	for mode: String in ["shadows_disabled", "vertex_lighting", "ambient_light_disabled", "specular_disabled", "ambient_light_disabled, shadows_disabled, specular_disabled"]:
		_toggles["f_rm_" + mode.get_slice(",", 0)] = func(on: bool) -> void:
			fshader.code = _apply(fsrc, [["render_mode cull_disabled, depth_draw_opaque,", "render_mode %s, cull_disabled, depth_draw_opaque," % mode]]) if on else fsrc
	_toggles["f_rm_all3"] = func(on: bool) -> void:
		fshader.code = _apply(fsrc, [["render_mode cull_disabled, depth_draw_opaque,", "render_mode ambient_light_disabled, shadows_disabled, specular_disabled, cull_disabled, depth_draw_opaque,"]]) if on else fsrc
	_toggles["env_refl_off"] = func(on: bool) -> void:
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED if on else Environment.REFLECTION_SOURCE_SKY
	_toggles["v_rm_ambient"] = func(on: bool) -> void:
		vshader.code = _apply(vsrc, [["render_mode cull_disabled, depth_draw_opaque,", "render_mode ambient_light_disabled, cull_disabled, depth_draw_opaque,"]]) if on else vsrc
	var gmat: ShaderMaterial = _bv.get_node("Ground").material_override as ShaderMaterial
	var gsrc: String = gmat.shader.code
	_toggles["g_rm_ambient"] = func(on: bool) -> void:
		gmat.shader.code = _apply(gsrc, [["render_mode blend_mix, cull_back;", "render_mode blend_mix, cull_back, ambient_light_disabled;"]]) if on else gsrc
	_toggles["g_rm_noshadow"] = func(on: bool) -> void:
		gmat.shader.code = _apply(gsrc, [["render_mode blend_mix, cull_back;", "render_mode blend_mix, cull_back, shadows_disabled;"]]) if on else gsrc
	_toggles["f_nooverlay"] = func(on: bool) -> void:
		fshader.code = _apply(fsrc, [["if (!shadow_pass && COLOR.a > 0.999 && (contour_on || ring_count > 0 || marks_on) &&", "if (false &&"]]) if on else fsrc
	_toggles["f_nolodmath"] = func(on: bool) -> void:
		fshader.code = _apply(fsrc, [["vec3 coarse = textureLod(albedo_tex, UV, lod + 2.0).rgb;", "vec3 coarse = t.rgb;"], ["float edge = textureLod(albedo_tex, UV, lod + 1.0).a;", "float edge = t.a;"]]) if on else fsrc
	_toggles["v_triv"] = func(on: bool) -> void:
		vshader.code = _swap_frag(_apply(vsrc, [A2C[0]]), TRIV_FRAG) if on else vsrc
	_toggles["v_triv_disc"] = func(on: bool) -> void:
		vshader.code = _swap_frag(_apply(vsrc, [A2C[0]]), TRIV_DISC) if on else vsrc
	# Читання глибини в рослин: прибираємо і uniform, і вибірку, щоб шейдер не просив копії глибини.
	_toggles["veg_nodepth"] = func(on: bool) -> void:
		vshader.code = _apply(vsrc, [["uniform sampler2D mark_depth : hint_depth_texture, filter_nearest;", ""], ["float z = texture(mark_depth, SCREEN_UV).r;", "float z = 0.5;"]]) if on else vsrc
	# Кожне джерело рендерера, що читає глибину/екран, — окремо: назви змінних беремо з коду.


func _geoms(root: Node) -> Array:
	var out: Array = []
	for g: Node in root.find_children("*", "GeometryInstance3D", true, false):
		out.append(g)
	return out


func _apply(src: String, pairs: Array) -> String:
	var code: String = src
	for p: Array in pairs:
		if not code.contains(p[0]):
			print("DIAG MISSING ", p[0])
		code = code.replace(p[0], p[1])
	return code


## Тіло fragment() від початку до light() (чи до кінця коду, коли light() нема) замінюється на `body`.
func _swap_frag(code: String, body: String) -> String:
	var i: int = code.find("void fragment() {")
	var j: int = code.find("void light() {")
	if i < 0:
		print("DIAG MISSING fragment()")
		return code
	if j < 0 or j < i:
		return code.substr(0, i) + body
	return code.substr(0, i) + body + code.substr(j)


## Медіана GPU 21 кадру після 40 кадрів на стабілізацію (перекомпіляцію шейдера чекаємо окремо).
func _gpu() -> float:
	for f in 40:
		await RenderingServer.frame_post_draw
	var t: Array[float] = []
	for f in 21:
		await RenderingServer.frame_post_draw
		t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
	t.sort()
	return t[10]


func _ko() -> void:
	var variants: Array = _cfg["variants"]
	for v: String in variants:
		if not _toggles.has(v):
			print("DIAG UNKNOWN variant ", v)
	for s: float in _cfg["scales"]:
		get_tree().root.scaling_3d_scale = s
		await get_tree().create_timer(1.0).timeout
		for r in int(_cfg["rounds"]):
			for v: String in variants:
				if not _toggles.has(v):
					continue
				var t: Callable = _toggles[v]
				var a: float = await _gpu()
				t.call(true)
				await get_tree().create_timer(2.0).timeout
				var off: float = await _gpu()
				if r == 0 and _cfg.get("shots", false):
					_save_shot("ko_%d_%s" % [int(s * 100), v.replace(":", "_")])
				t.call(false)
				await get_tree().create_timer(2.0).timeout
				var b: float = await _gpu()
				var flag: String = "" if absf(a - b) <= float(_cfg["tol"]) * (a + b) * 0.5 else " UNSTABLE"
				print("DIAG %.2f %s off %.2f base %.2f/%.2f delta %.2f%s" % [s, v, off, a, b, off - (a + b) * 0.5, flag])


func _save_shot(name: String) -> void:
	if OS.get_name() != "Android":
		return
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [SAVE_DIR, name])


func _counts(tag: String) -> void:
	var parts: PackedStringArray = []
	for ty: int in [RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW]:
		var row: PackedStringArray = []
		for k: int in [RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME]:
			row.append(str(RenderingServer.viewport_get_render_info(_vp, ty as RenderingServer.ViewportRenderInfoType, k as RenderingServer.ViewportRenderInfo)))
		parts.append("%s[obj/prim/dc]=%s" % ["vis" if ty == 0 else "shadow", "/".join(row)])
	print("DIAG counts %s %s" % [tag, " ".join(parts)])


func _ts() -> void:
	var rd: RenderingDevice = RenderingServer.get_rendering_device()
	print("DIAG rd ", rd != null)
	for s: float in _cfg["scales"]:
		get_tree().root.scaling_3d_scale = s
		await get_tree().create_timer(2.0).timeout
		for shadows: bool in [true, false]:
			(_toggles["sun_shadow"] as Callable).call(not shadows)
			await get_tree().create_timer(2.0).timeout
			for f in 30:
				await RenderingServer.frame_post_draw
			_counts("s%.2f shadow=%s" % [s, shadows])
			print("DIAG gpu s%.2f shadow=%s %.2f" % [s, shadows, await _gpu()])
			if rd != null:
				var acc: Dictionary = {}
				var n_frames: int = 0
				var last_frame: int = -1
				for f in 60:
					await RenderingServer.frame_post_draw
					var fr: int = rd.get_captured_timestamps_frame()
					var c: int = rd.get_captured_timestamps_count()
					if f == 5:
						var names: PackedStringArray = []
						for i in c:
							names.append("%s@%d" % [rd.get_captured_timestamp_name(i), rd.get_captured_timestamp_gpu_time(i)])
						print("DIAG ts count=%d frame=%d %s" % [c, fr, " | ".join(names)])
					if fr == last_frame or c < 2:
						continue
					last_frame = fr
					n_frames += 1
					for i in range(1, c):
						var key: String = rd.get_captured_timestamp_name(i)
						var d: int = rd.get_captured_timestamp_gpu_time(i) - rd.get_captured_timestamp_gpu_time(i - 1)
						if not acc.has(key):
							acc[key] = []
						(acc[key] as Array).append(d)
				for key: String in acc:
					var arr: Array = acc[key]
					arr.sort()
					print("DIAG ts s%.2f shadow=%s %s median_ns %d n %d" % [s, shadows, key, arr[arr.size() / 2], arr.size()])
		(_toggles["sun_shadow"] as Callable).call(false)


## Склад геометрії лісу, рослин і пропів: ім'я, клас, тінь, поверхні, трикутники, матеріал і його проходу.
func _inventory() -> void:
	for root_name: String in ["Forest", "Vegetation", "Props"]:
		var tot: int = 0
		for g: Node in _bv.get_node(root_name).find_children("*", "GeometryInstance3D", true, false):
			var tris: int = 0
			var mat: String = "-"
			var inst: int = 1
			if g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
				var m: Mesh = (g as MeshInstance3D).mesh
				for s in m.get_surface_count():
					var arr: Array = m.surface_get_arrays(s)
					var idx: Variant = arr[Mesh.ARRAY_INDEX]
					tris += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
				var mt: Material = (g as MeshInstance3D).material_override
				if mt == null and m.get_surface_count() > 0:
					mt = m.surface_get_material(0)
				if mt is ShaderMaterial:
					mat = "shader prio %d" % mt.render_priority
				elif mt != null:
					mat = mt.get_class()
			elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null:
				var mm: MultiMesh = (g as MultiMeshInstance3D).multimesh
				inst = mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
				if mm.mesh != null:
					var arr2: Array = mm.mesh.surface_get_arrays(0)
					var idx2: Variant = arr2[Mesh.ARRAY_INDEX]
					tris = (idx2.size() if idx2 != null else 0) / 3
			tot += tris * inst
			print("DIAG inv %s/%s %s tris %d x %d cast %d vis %s %s" % [root_name, g.name, g.get_class(), tris, inst, (g as GeometryInstance3D).cast_shadow, (g as GeometryInstance3D).visible, mat])
		print("DIAG inv %s total tris %d" % [root_name, tot])


## Еталон: усе приховано, лишаються небо й тіні; N карток-квадів з атласом лісу, розкиданих довкола камери, у
## чотирьох матеріалах. Кожен міряється між двома замірами порожньої сцени: `DIAG ref <масштаб> <матеріал> <N> on <мс>
## base <a>/<b> cost <різниця>`. Показує, чи повільна сама пара «рендерер Mobile + ця GPU», а не наш вміст.
const REF_SHADER: String = """shader_type spatial;
render_mode cull_disabled%s;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb;
	ROUGHNESS = 1.0;
%s
}
"""
const REF_MODES: Dictionary = {
	"opaque": [", unshaded", ""],
	"lit_opaque": ["", ""],
	"lit_discard": ["", "\tif (t.a < 0.5) { discard; }"],
	"lit_scissor_pass": ["", "\tALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = 0.5;"],
	"lit_a2c": [", alpha_to_coverage", "\tALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = 0.5; ALPHA_ANTIALIASING_EDGE = 0.1; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(tex, 0));"],
}


func _ref() -> void:
	for n: String in _toggles:
		if n.begins_with("part:"):
			(_toggles[n] as Callable).call(true)
	(_toggles["ui_off"] as Callable).call(true)
	var tex: Texture2D = load("res://assets/props/forest/forest_conifer.png")
	var c: Vector2i = MatchService.state.units_of(0)[0].pos
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var mmis: Dictionary = {}
	for count_f: Variant in _cfg.get("counts", [15000, 30000]):
		var count: int = int(count_f)
		for mode: String in REF_MODES:
			var sh := Shader.new()
			sh.code = REF_SHADER % [REF_MODES[mode][0], REF_MODES[mode][1]]
			var mat := ShaderMaterial.new()
			mat.shader = sh
			mat.set_shader_parameter("tex", tex)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			var q := QuadMesh.new()
			q.size = Vector2(0.45, 0.45)
			mm.mesh = q
			mm.instance_count = count
			for i in count:
				var a: float = rng.randf() * TAU
				var r: float = sqrt(rng.randf()) * 8.0
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(c.x + cos(a) * r, rng.randf() * 1.3, c.y + sin(a) * r)))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.material_override = mat
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visible = false
			add_child(mmi)
			mmis["%s/%d" % [mode, count]] = mmi
	for s: float in _cfg["scales"]:
		get_tree().root.scaling_3d_scale = s
		await get_tree().create_timer(1.0).timeout
		for r in int(_cfg["rounds"]):
			for k: String in mmis:
				var mmi: MultiMeshInstance3D = mmis[k]
				var a: float = await _gpu()
				mmi.visible = true
				await get_tree().create_timer(2.0).timeout
				var on: float = await _gpu()
				mmi.visible = false
				await get_tree().create_timer(2.0).timeout
				var b: float = await _gpu()
				var flag: String = "" if absf(a - b) <= float(_cfg["tol"]) * (a + b) * 0.5 else " UNSTABLE"
				print("DIAG %.2f ref:%s off %.2f base %.2f/%.2f delta %.2f%s" % [s, k, on, a, b, on - (a + b) * 0.5, flag])
