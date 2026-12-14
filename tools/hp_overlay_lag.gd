extends Node
## Чи не відстає число HP (2D-шар `UnitHpOverlay`) від юніта й камери: на кожному кадрі порівнює точку,
## з якої шар малював, з точкою Label3D на екрані в мить після малювання. Юніт їде маршрутом, далі камера
## панорамується. Рядки `LAG <фаза> frames <n> lagged <n> max_px <px>`. Не входить у гру.
## Запуск (вікно, не --headless): tools/godot_run.sh --path . res://tools/hp_overlay_lag.tscn

var _view: UnitView
var _rig: IsoCameraRig
var _overlay: UnitHpOverlay
var _drawn: Vector2 = Vector2.INF
var _phase: String = "idle"
var _stats: Dictionary = {}


func _ready() -> void:
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	screen.setup(load("res://maps/river.tres") as MapData, 2, 1)
	_rig = screen.get_node("%CameraRig")
	_overlay = screen.get("_hp_overlay")
	var unit: Unit = MatchService.state.units_of(0)[0]
	_view = (screen.get("_unit_views") as Dictionary)[unit.id]
	_rig.center_on(unit.pos)
	_overlay.draw.connect(func() -> void: _drawn = _rig.unproject(_view.hp_label().global_position))
	RenderingServer.frame_post_draw.connect(_check)
	for f in 60:
		await get_tree().process_frame
	_phase = "move"
	var path: Array[Vector2i] = []
	var p: Vector2i = unit.pos
	for i in 4:
		p += Vector2i(1, 0)
		path.append(p)
	await _view.move_along(path, 0.4)
	_phase = "pan"
	for f in 90:
		_rig.pan(Vector2(4.0, 2.0))
		await get_tree().process_frame
	_phase = "zoom"
	_rig.zoom_by(0.6)
	for f in 90:
		await get_tree().process_frame
	for k: String in _stats:
		var s: Array = _stats[k]
		print("LAG %s frames %d lagged %d max_px %.2f" % [k, s[0], s[1], s[2]])
	get_tree().quit()


func _check() -> void:
	if _phase == "idle" or not is_instance_valid(_view):
		return
	var now: Vector2 = _rig.unproject(_view.hp_label().global_position)
	var d: float = now.distance_to(_drawn) if _drawn != Vector2.INF else 0.0
	var s: Array = _stats.get(_phase, [0, 0, 0.0])
	s[0] += 1
	if d > 0.01:
		s[1] += 1
	s[2] = maxf(s[2], d)
	_stats[_phase] = s
