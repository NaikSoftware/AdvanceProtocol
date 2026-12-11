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
