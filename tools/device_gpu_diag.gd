extends Node
## Розклад часу GPU на пристрої: бій River, камера на юнітах (z12); база, потім по черзі вимикаються групи
## вузлів і налаштування рендеру. Рядки GPUDIAG <що> <мс> (медіана 15 кадрів) у logcat.

var _vp: RID


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	print("GPUDIAG empty %.2f" % await _gpu())
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/river.tres") as MapData, 2, 1)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	rig.zoom_by(12.0 / rig.zoom_level)
	for f in 60:
		await get_tree().process_frame
	var base: float = await _gpu()
	print("GPUDIAG base %.2f size=%s" % [base, get_viewport().get_visible_rect().size])
	var vp: Viewport = get_viewport()
	vp.scaling_3d_scale = 0.5
	print("GPUDIAG scale_0.5 %.2f" % await _gpu())
	vp.scaling_3d_scale = 1.0
	for light: DirectionalLight3D in screen.find_children("*", "DirectionalLight3D", true, false):
		light.shadow_enabled = false
	print("GPUDIAG no_sun_shadow %.2f" % await _gpu())
	for light: DirectionalLight3D in screen.find_children("*", "DirectionalLight3D", true, false):
		light.shadow_enabled = true
	for env: WorldEnvironment in screen.find_children("*", "WorldEnvironment", true, false):
		var e: Environment = env.environment
		env.environment = null
		print("GPUDIAG no_environment %.2f" % await _gpu())
		env.environment = e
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
		print("GPUDIAG -%s %.2f (saves %.2f)" % [g, t, base - t])
		for n: Node in hidden:
			n.visible = true
	print("GPUDIAG DONE")
	get_tree().quit()


func _gpu() -> float:
	for f in 4:
		await RenderingServer.frame_post_draw
	var t: Array[float] = []
	for f in 15:
		await RenderingServer.frame_post_draw
		t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
	t.sort()
	return t[7]
