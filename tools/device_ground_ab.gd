extends Node
## Час GPU землі на пристрої: бій River (чи карта з аргументу `--map`), камера на юнітах, повний шейдер
## землі проти запеченого й пласкої заглушки, по черзі кілька разів (телефон гріється, тож кожен варіант
## стоїть між двома замірами бази). Рядки GROUNDAB у logcat: `<зум> <варіант> <мс>` (медіана 15 кадрів), а
## на початку — час запікання. Запуск: головна сцена експорту — tools/device_ground_ab.tscn.

const ROUNDS: int = 3
const MAPS: Array[String] = ["river"]

var _vp: RID
var _label: Label


func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	var layer := CanvasLayer.new()
	layer.layer = 128
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(40, 40)
	_label.add_theme_font_size_override("font_size", 28)
	_label.add_theme_color_override("font_color", Color.YELLOW)
	layer.add_child(_label)
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/%s.tres" % MAPS[0]) as MapData, 2, 1)
	var ground: GroundSurface = (screen.get_node("%BoardView") as Node).get_node("Ground")
	var full: Material = ground.material_override
	# Земля схована під час запікання: перший кадр повного шейдера (його компіляція і ~250 мс GPU) інакше
	# лягає в час запікання. Його міряємо окремо, одразу після.
	ground.visible = false
	var t0: int = Time.get_ticks_msec()
	await ground.bake((screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	print("GROUNDAB bake_ms %d px_per_tile %d shader %s" % [Time.get_ticks_msec() - t0, GroundBake.density(ground._world), ground.active_shader_name()])
	print("GROUNDAB timing ", GroundBake.timing)
	var baked: Material = ground.material_override
	ground.material_override = full
	ground.visible = true
	for f in 3:
		var tf: int = Time.get_ticks_msec()
		await RenderingServer.frame_post_draw
		print("GROUNDAB full_first_frame%d_ms %d" % [f, Time.get_ticks_msec() - tf])
	var flat := StandardMaterial3D.new()
	flat.albedo_color = Color(0.35, 0.4, 0.25)
	var variants: Dictionary = {"full": full, "baked": baked, "flat": flat}
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	for z: float in [12.0, IsoCameraRig.MAX_ZOOM, IsoCameraRig.MIN_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		# Конвеєри кожного матеріалу — до замірів: перша поява шейдера компілюється.
		for v: String in variants:
			ground.material_override = variants[v]
			for f in 30:
				await get_tree().process_frame
		for r in ROUNDS:
			for v: String in ["full", "baked", "flat"]:
				ground.material_override = variants[v]
				var ms: float = await _gpu()
				print("GROUNDAB z%d %s %.2f" % [int(z), v, ms])
	print("GROUNDAB DONE")
	get_tree().quit()


func _process(_delta: float) -> void:
	if _label != null:
		_label.text = "FPS %d  GPU %.1f ms" % [Engine.get_frames_per_second(), RenderingServer.viewport_get_measured_render_time_gpu(_vp)]


func _gpu() -> float:
	for f in 6:
		await RenderingServer.frame_post_draw
	var t: Array[float] = []
	for f in 15:
		await RenderingServer.frame_post_draw
		t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
	t.sort()
	return t[7]
