extends Node
## Час кадру бою на пристрої для наборів графічних налаштувань: River, запечена земля, камера на юнітах.
## Кожен варіант міряється в кількох раундах по черзі (телефон гріється). Рядки SWEEP у logcat:
## `<зум> <варіант> gpu <мс> cpu <мс>` — медіана 15 кадрів. Запуск: головна сцена експорту —
## tools/device_settings_sweep.tscn.

const ROUNDS: int = 2
## [назва, масштаб 3D, MSAA, тіні, ефекти]. Масштаби поза списком налаштувань — щоб знайти поріг.
const VARIANTS: Array[Array] = [
	["high", 1.0, 1, 2, true],
	["medium", 0.75, 1, 1, true],
	["low", 0.5, 0, 1, false],
	["s75_noaa", 0.75, 0, 1, true],
	["s67_noaa", 0.67, 0, 1, true],
	["s60_noaa", 0.6, 0, 1, true],
	["s50_noaa", 0.5, 0, 1, true],
	["s50_aa2", 0.5, 1, 1, true],
	["s50_noaa_fullshadow", 0.5, 0, 2, true],
	["s40_noaa", 0.4, 0, 1, true],
]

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
	var settings: Node = get_node(^"/root/SettingsService")
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/river.tres") as MapData, 2, 1)
	var ground: GroundSurface = (screen.get_node("%BoardView") as Node).get_node("Ground")
	ground.visible = false
	await ground.bake((screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	print("SWEEP baked shader %s" % ground.active_shader_name())
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	for z: float in [12.0, IsoCameraRig.MAX_ZOOM, IsoCameraRig.MIN_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for r in ROUNDS:
			for v: Array in VARIANTS:
				settings.set("render_scale", v[1])
				settings.set("msaa", v[2])
				settings.set("shadows", v[3])
				for fx: String in ["fx_sky_reflection", "fx_rain_ripples", "fx_cloud_shadows"]:
					settings.set(fx, v[4])
				settings.call("apply_graphics")
				Engine.max_fps = 0
				get_tree().root.scaling_3d_scale = v[1]
				# Зміна атласу тіні перебудовує конвеєри: перші кадри після неї не міряємо.
				for f in 40:
					await RenderingServer.frame_post_draw
				var m: Vector2 = await _measure()
				print("SWEEP z%d %s gpu %.2f cpu %.2f" % [int(z), v[0], m.x, m.y])
	print("SWEEP DONE")
	get_tree().quit()


func _process(_delta: float) -> void:
	if _label != null:
		_label.text = "FPS %d  GPU %.1f ms" % [Engine.get_frames_per_second(), RenderingServer.viewport_get_measured_render_time_gpu(_vp)]


## Медіана 15 кадрів: x — GPU, y — CPU рендеру плюс кадр скриптів.
func _measure() -> Vector2:
	var g: Array[float] = []
	var c: Array[float] = []
	for f in 15:
		await RenderingServer.frame_post_draw
		g.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
		c.append(RenderingServer.viewport_get_measured_render_time_cpu(_vp)
				+ Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	g.sort()
	c.sort()
	return Vector2(g[7], c[7])
