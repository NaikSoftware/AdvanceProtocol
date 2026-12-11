extends Node
## Розклад часу GPU на пристрої: бій River, камера на юнітах (z12); база, потім по черзі вимикаються групи
## вузлів і налаштування рендеру. Рядки GPUDIAG <що> <мс> (медіана 15 кадрів) у logcat.

var _vp: RID


var _fps_label: Label


func _ready() -> void:
	OS.low_processor_usage_mode = false
	# FPS на екрані телефона: видно під час заміру, і той самий рядок іде в лог.
	var layer := CanvasLayer.new()
	layer.layer = 128
	add_child(layer)
	_fps_label = Label.new()
	_fps_label.position = Vector2(40, 40)
	_fps_label.add_theme_font_size_override("font_size", 28)
	_fps_label.add_theme_color_override("font_color", Color.YELLOW)
	_fps_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_fps_label.add_theme_constant_override("outline_size", 6)
	layer.add_child(_fps_label)
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	_say("empty", await _gpu())
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/river.tres") as MapData, 2, 1)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	rig.zoom_by(12.0 / rig.zoom_level)
	for f in 60:
		await get_tree().process_frame
	var base: float = await _gpu()
	_say("base", base)
	var vp: Viewport = get_viewport()
	vp.scaling_3d_scale = 0.5
	_say("scale_0.5", await _gpu())
	vp.scaling_3d_scale = 1.0
	for light: DirectionalLight3D in screen.find_children("*", "DirectionalLight3D", true, false):
		light.shadow_enabled = false
	_say("no_sun_shadow", await _gpu())
	for light: DirectionalLight3D in screen.find_children("*", "DirectionalLight3D", true, false):
		light.shadow_enabled = true
	for env: WorldEnvironment in screen.find_children("*", "WorldEnvironment", true, false):
		var e: Environment = env.environment
		env.environment = null
		_say("no_environment", await _gpu())
		env.environment = e
	# Діагностика, не план: скільки коштує сам шейдер землі (матеріал — одна текстура), паралакс і деталь.
	var ground: Node = screen.get_node("%BoardView").get_node_or_null("Ground")
	var meshes: Array = ground.find_children("*", "GeometryInstance3D", true, false) if ground != null else []
	if ground is GeometryInstance3D:
		meshes.append(ground)
	var cheap := StandardMaterial3D.new()
	cheap.albedo_color = Color(0.35, 0.4, 0.25)
	var orig: Array = []
	for m: GeometryInstance3D in meshes:
		orig.append(m.material_override)
		m.material_override = cheap
	_say("ground_flat_material", await _gpu())
	for i in meshes.size():
		(meshes[i] as GeometryInstance3D).material_override = orig[i]
	var mats: Array = []
	for o in orig:
		if o is ShaderMaterial:
			mats.append(o)
	for m: GeometryInstance3D in meshes:
		if m is MeshInstance3D and (m as MeshInstance3D).mesh != null:
			for si in (m as MeshInstance3D).mesh.get_surface_count():
				var mat: Material = (m as MeshInstance3D).get_active_material(si)
				if mat is ShaderMaterial and not mats.has(mat):
					mats.append(mat)
	print("GPUDIAG ground meshes=%d shader_mats=%d" % [meshes.size(), mats.size()])
	for mat: ShaderMaterial in mats:
		mat.set_shader_parameter("pom_fade_start", -2.0)
		mat.set_shader_parameter("pom_fade_end", -1.0)
	_say("ground_no_parallax", await _gpu())
	for mat: ShaderMaterial in mats:
		mat.set_shader_parameter("detail_fade_start", -2.0)
		mat.set_shader_parameter("detail_fade_end", -1.0)
	_say("ground_no_parallax_no_detail", await _gpu())
	for mat: ShaderMaterial in mats:
		mat.set_shader_parameter("pom_fade_start", 12.0)
		mat.set_shader_parameter("pom_fade_end", 20.0)
		mat.set_shader_parameter("detail_fade_start", 10.0)
		mat.set_shader_parameter("detail_fade_end", 16.0)
	rig.zoom_by(IsoCameraRig.MAX_ZOOM / rig.zoom_level)
	for f in 60:
		await get_tree().process_frame
	_say("far_base", await _gpu())
	for m: GeometryInstance3D in meshes:
		m.material_override = cheap
	_say("far_ground_flat_material", await _gpu())
	for i in meshes.size():
		(meshes[i] as GeometryInstance3D).material_override = orig[i]
	rig.zoom_by(12.0 / rig.zoom_level)
	for f in 60:
		await get_tree().process_frame
	_say("base_again", await _gpu())
	await _knockouts(mats[0] as ShaderMaterial)
	print("GPUDIAG DONE")
	get_tree().quit()
	return
	var groups: Dictionary = {}
	var bv: BoardView = screen.get_node("%BoardView")
	for n: Node in bv.get_children():
		if n is Node3D:
			groups["board/" + String(n.name)] = [n]
	if bv.forest() != null:
		for n: Node in bv.forest().get_children():
			if n is Node3D:
				groups["forest/" + String(n.name)] = [n]
	for n: Node in screen.get_children():
		if n is Node3D and n != bv:
			groups["screen/" + String(n.name)] = [n]
		elif n is CanvasLayer or n is Control:
			groups["ui/" + String(n.name)] = [n]
	for g: String in groups:
		var hidden: Array = []
		for n: Node in groups[g]:
			if "visible" in n and n.visible:
				n.visible = false
				hidden.append(n)
		if hidden.is_empty():
			continue
		var t: float = await _gpu()
		_say("-" + g, t)
		for n: Node in hidden:
			n.visible = true
	print("GPUDIAG DONE")
	get_tree().quit()


func _process(_delta: float) -> void:
	if _fps_label != null:
		_fps_label.text = "FPS %d   GPU %.1f ms" % [Engine.get_frames_per_second(), RenderingServer.viewport_get_measured_render_time_gpu(_vp)]


func _gpu() -> float:
	for f in 4:
		await RenderingServer.frame_post_draw
	var t: Array[float] = []
	for f in 15:
		await RenderingServer.frame_post_draw
		t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
	t.sort()
	return t[7]


## Час GPU кадру і FPS, яку він дозволяє (1000 / мс).
func _say(what: String, ms: float) -> void:
	print("GPUDIAG %-28s %7.2f ms  = %5.1f FPS" % [what, ms, 1000.0 / maxf(ms, 0.01)])


## Ділить фрагментний шейдер землі: варіант коду з `return` після рядка N показує, скільки коштує
## все до N. Плюс варіант без анізотропної фільтрації.
func _bisect(mat: ShaderMaterial) -> void:
	var orig: Shader = mat.shader
	var params: Dictionary = {}
	for u: Dictionary in orig.get_shader_uniform_list():
		params[u.name] = mat.get_shader_parameter(u.name)
	var code: String = orig.code
	var lines: PackedStringArray = code.split("\n")
	var start: int = -1
	for i in lines.size():
		if lines[i].begins_with("void fragment()"):
			start = i
	var cuts: Array[int] = []
	var depth: int = 0
	for i in range(start, lines.size()):
		var l: String = lines[i]
		depth += l.count("{") - l.count("}")
		if i > start and depth == 0:
			break
		var t: String = l.strip_edges()
		if depth >= 1 and depth <= 2 and t.ends_with(";") and not t.begins_with("for") and not t.begins_with("//"):
			cuts.append(i)
	var picks: Array[int] = []
	for k in 16:
		picks.append(cuts[int(float(k) * float(cuts.size() - 1) / 15.0)])
	var variants: Array = []
	variants.append(["no_aniso", code.replace("filter_linear_mipmap_anisotropic", "filter_linear_mipmap")])
	# `return` у fragment() Godot не приймає: решту блоку після рядка N вирізаємо. Змінні блоку
	# живуть лише в ньому, тож після його дужки їх ніхто не читає.
	for n: int in picks:
		var d: int = 0
		for i in range(start, n + 1):
			d += lines[i].count("{") - lines[i].count("}")
		var close: int = n + 1
		var dd: int = d
		while close < lines.size():
			dd += lines[close].count("{") - lines[close].count("}")
			if dd < d:
				break
			close += 1
		var v: PackedStringArray = PackedStringArray()
		for i in lines.size():
			if i > n and i < close:
				continue
			v.append(lines[i])
			if i == n:
				v.append("ALBEDO = vec3(0.3);")
		variants.append(["cut_%d_to_%d_d%d" % [n + 1, close + 1, d], "\n".join(v)])
	for item: Array in variants:
		var sh := Shader.new()
		sh.code = item[1]
		mat.shader = sh
		for k: String in params:
			mat.set_shader_parameter(k, params[k])
		for f in 20:
			await RenderingServer.frame_post_draw
		_say(item[0], await _gpu())
	mat.shader = orig
	for k: String in params:
		mat.set_shader_parameter(k, params[k])
	_say("orig_again", await _gpu())


const _INC_NOISE := "res://game/battle/shaders/terrain_noise.gdshaderinc"
const _INC_SKY := "res://game/battle/shaders/overcast_sky.gdshaderinc"
const _K_NOISE := ["float vnoise(vec2 p) {", "float vnoise(vec2 p) { return 0.5; }\nfloat vnoise_off(vec2 p) {"]
const _K_SKY := ["vec3 overcast_sky_at(vec3 r, float t, float clear) {", "vec3 overcast_sky_at(vec3 r, float t, float clear) { return vec3(0.15); }\nvec3 overcast_sky_at_off(vec3 r, float t, float clear) {"]
const _K_LAYER := ["void sample_layer(int layer, vec2 p, vec2 dpx, vec2 dpy, vec2 pom_w, float dfade, out vec3 alb, out vec2 nxy, out float hgt, out float cav) {", "void sample_layer(int layer, vec2 p, vec2 dpx, vec2 dpy, vec2 pom_w, float dfade, out vec3 alb, out vec2 nxy, out float hgt, out float cav) { alb = vec3(0.3); nxy = vec2(0.0); hgt = 0.5; cav = 0.0; }\nvoid sample_layer_off(int layer, vec2 p, vec2 dpx, vec2 dpy, vec2 pom_w, float dfade, out vec3 alb, out vec2 nxy, out float hgt, out float cav) {"]
const _K_STONE := ["void stone_sample(vec2 p, vec2 dpx, vec2 dpy, bool full, out vec3 col, out vec2 nrm, out float hgt) {", "void stone_sample(vec2 p, vec2 dpx, vec2 dpy, bool full, out vec3 col, out vec2 nrm, out float hgt) { col = vec3(0.3); nrm = vec2(0.0); hgt = 0.5; }\nvoid stone_sample_off(vec2 p, vec2 dpx, vec2 dpy, bool full, out vec3 col, out vec2 nrm, out float hgt) {"]


## Вимикає по одній важкі частини шейдера землі (шум, небо у відбитті, шари, каміння) і міряє.
## Вигляд при цьому неправильний: це лише ціна кожної частини.
func _knockouts(mat: ShaderMaterial) -> void:
	var orig: Shader = mat.shader
	var params: Dictionary = {}
	for u: Dictionary in orig.get_shader_uniform_list():
		params[u.name] = mat.get_shader_parameter(u.name)
	var sky: String = (load(_INC_SKY) as ShaderInclude).code
	var noise: String = (load(_INC_NOISE) as ShaderInclude).code
	var sets: Array = [
		["k_none", []],
		["k_noise", [_K_NOISE]],
		["k_sky", [_K_SKY]],
		["k_layers", [_K_LAYER]],
		["k_stone", [_K_STONE]],
		["k_noise_sky", [_K_NOISE, _K_SKY]],
		["k_all4", [_K_NOISE, _K_SKY, _K_LAYER, _K_STONE]],
	]
	for item: Array in sets:
		var sk: String = sky
		var nz: String = noise
		var code: String = orig.code
		for k: Array in item[1]:
			assert(sk.contains(k[0]) or nz.contains(k[0]) or code.contains(k[0]))
			sk = sk.replace(k[0], k[1])
			nz = nz.replace(k[0], k[1])
			code = code.replace(k[0], k[1])
		nz = nz.replace("#include \"%s\"" % _INC_SKY, sk)
		code = code.replace("#include \"%s\"" % _INC_NOISE, nz)
		var sh := Shader.new()
		sh.code = code
		mat.shader = sh
		for k: String in params:
			mat.set_shader_parameter(k, params[k])
		for f in 20:
			await RenderingServer.frame_post_draw
		_say(item[0], await _gpu())
	mat.shader = orig
	for k: String in params:
		mat.set_shader_parameter(k, params[k])
	_say("orig_again", await _gpu())
