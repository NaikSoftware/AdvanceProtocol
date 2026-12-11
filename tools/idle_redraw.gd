extends Node
## Скільки кадрів малює бій у спокої з низькопроцесорним режимом і що не дає йому спати: рахує кадри за
## 6 с без руху, потім ховає по одній частині сцени бою й рахує знову. Рядки IR: `IR <частина> <кадрів>`.
## Запуск (потрібне вікно): tools/godot_run.sh --path . res://tools/idle_redraw.tscn -- river

const SPAN_S: float = 6.0

var _frames: int = 0


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var map: String = args[0] if args.size() > 0 else "river"
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	var bv: Node = screen.get_node("%BoardView")
	var ground: GroundSurface = bv.get_node("Ground")
	ground.visible = false
	await ground.bake((screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	RenderingServer.frame_post_draw.connect(func() -> void: _frames += 1)
	await get_tree().create_timer(6.0).timeout
	OS.low_processor_usage_mode = true
	print("IR all %d" % await _count())
	var parts: Array[Node3D] = []
	for parent: Node in [bv, screen]:
		for n: Node in parent.get_children():
			if n is Node3D and (n as Node3D).visible and not n is Camera3D and not n is IsoCameraRig:
				parts.append(n)
	for p: Node3D in parts:
		p.visible = false
		await get_tree().create_timer(0.5).timeout
		print("IR -%s(%s) %d" % [p.name, p.get_class(), await _count()])
		p.visible = true
	print("IR DONE")
	get_tree().quit()


func _count() -> int:
	await get_tree().create_timer(1.0).timeout
	var a: int = _frames
	await get_tree().create_timer(SPAN_S).timeout
	return _frames - a
