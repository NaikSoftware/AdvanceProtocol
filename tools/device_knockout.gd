extends Node
## Звідки сталий час кадру бою на пристрої: River, запечена земля, зум 12. По черзі ховає кожну 3D-частину
## бою (прямі діти BoardView і сцени бою) і міряє GPU за двох масштабів 3D. Частка, що не падає з
## масштабом, — геометрія, тіні й проходи, а не пікселі. Рядки KO у logcat: `<масштаб> <частина> <мс>`.

const ROUNDS: int = 3
const SCALES: Array[float] = [0.5]

var _vp: RID


func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/river.tres") as MapData, 2, 1)
	var bv: Node = screen.get_node("%BoardView")
	var ground: GroundSurface = bv.get_node("Ground")
	ground.visible = false
	await ground.bake((screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	rig.zoom_by(12.0 / rig.zoom_level)
	var parts: Array[Node3D] = []
	for parent: Node in [bv, screen]:
		for n: Node in parent.get_children():
			if n is Node3D and n != bv and n != rig and (n as Node3D).visible:
				parts.append(n)
	var names: PackedStringArray = []
	for p: Node3D in parts:
		names.append("%s(%s)" % [p.name, p.get_class()])
	print("KO parts ", ", ".join(names))
	var suns: Array[Node] = screen.find_children("*", "DirectionalLight3D", true, false)
	# Частота GPU телефона плаває: кожен вимкнений варіант стоїть між двома замірами бази, різниця — від їх
	# середнього.
	var hide_all := func(on: bool) -> void:
		for p: Node3D in parts:
			p.visible = not on
	var shadow_off := func(on: bool) -> void:
		for l: Node in suns:
			(l as DirectionalLight3D).shadow_enabled = not on
	var toggles: Array[Array] = []
	for p: Node3D in parts:
		toggles.append([p.name, func(on: bool) -> void: p.visible = not on])
	toggles.append(["sun_shadow", shadow_off])
	toggles.append(["everything", hide_all])
	for s: float in SCALES:
		get_tree().root.scaling_3d_scale = s
		for r in ROUNDS:
			for t: Array in toggles:
				var a: float = await _gpu()
				(t[1] as Callable).call(true)
				var off: float = await _gpu()
				(t[1] as Callable).call(false)
				var b: float = await _gpu()
				print("KO %.1f -%s %.2f base %.2f/%.2f delta %.2f" % [s, t[0], off, a, b, off - (a + b) * 0.5])
	print("KO DONE")
	get_tree().quit()


func _gpu() -> float:
	for f in 30:
		await RenderingServer.frame_post_draw
	var t: Array[float] = []
	for f in 15:
		await RenderingServer.frame_post_draw
		t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
	t.sort()
	return t[7]
