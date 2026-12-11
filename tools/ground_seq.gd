extends Node
## Послідовність кадрів землі в русі (повний шейдер землі проти запеченого): пан з одночасним зумом 6 → 20
## і назад, з реальною швидкістю пальця, камерою гри, без юнітів і HUD. Для перевірки, що межа різкого й
## м'якого на запеченому не «повзе» під час руху. Запуск (вікно, не --headless; --fixed-fps 30 дає 30 кадрів
## на секунду руху й однаковий TIME у прогонах обох режимів):
##   tools/godot_run.sh --path . --resolution 1280x720 --fixed-fps 30 res://tools/ground_seq.tscn -- \
##       <out_dir> <map> [--mode full|baked] [--tag name] [--seconds 4]
## Кадри: <out_dir>/<map>_<tag>_NNN.png, починаючи зі сталого номера кадру процесу, тож кадри двох
## режимів з тим самим номером показують ту саму камеру.

const FRAME_AT: int = 400
## Швидкість пану, пікселів екрана за секунду: спокійний помах пальцем.
const PAN_PX_S: Vector2 = Vector2(420.0, -160.0)

var _screen: BattleScreen


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 2:
		push_error("ground_seq: <out_dir> <map> [--mode full|baked] [--tag name] [--seconds s]")
		get_tree().quit(1)
		return
	var out: String = a[0]
	var map: String = a[1]
	var mode: String = _opt(a, "--mode", "full")
	var tag: String = _opt(a, "--tag", mode)
	var seconds: float = float(_opt(a, "--seconds", "4"))
	DirAccess.make_dir_recursive_absolute(out)
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	(_screen.get_node("%Units") as Node3D).visible = false
	for n: String in ["UI", "ReplayLayer"]:
		var c: Node = _screen.get_node_or_null(n)
		if c is CanvasLayer:
			(c as CanvasLayer).visible = false
	var board: Board = MatchService.state.board
	var ground: MeshInstance3D = (_screen.get_node("%BoardView") as Node).get_node("Ground")
	if mode == "baked" and ground.has_method("bake"):
		await ground.call("bake", (_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	print("GROUNDSEQ mode=%s shader=%s" % [mode, (ground.material_override as ShaderMaterial).shader.resource_path.get_file()])
	var fog_clock: Timer = (_screen.get_node("%BoardView") as Node).get_node_or_null("FogClock")
	if fog_clock != null:
		fog_clock.stop()
	BoardView.fog_time = 0.0
	RenderingServer.global_shader_parameter_set(&"fog_time", 0.0)
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	rig.set_zoom(IsoCameraRig.MIN_ZOOM)
	rig.center_on(Vector2i(board.width / 3, board.height * 2 / 3))
	if Engine.get_process_frames() >= FRAME_AT:
		push_error("ground_seq: frame %d already passed (%d)" % [FRAME_AT, Engine.get_process_frames()])
	while Engine.get_process_frames() < FRAME_AT:
		await get_tree().process_frame
	var n: int = int(seconds * 30.0)
	var dt: float = 1.0 / 30.0
	for i in n:
		# Зум 6 → 20 → 6 за весь прохід (плавно, як щипок), пан сталий.
		var t: float = float(i) / float(maxi(n - 1, 1))
		rig.set_zoom(lerpf(IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM, 0.5 - 0.5 * cos(TAU * t)))
		rig.pan(PAN_PX_S * dt)
		rig.cancel_inertia()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_%s_%03d.png" % [out, map, tag, i])
	print("GROUNDSEQ frames %d" % n)
	get_tree().quit()


func _opt(a: PackedStringArray, key: String, def: String) -> String:
	var i: int = a.find(key)
	return a[i + 1] if i >= 0 and i + 1 < a.size() else def
