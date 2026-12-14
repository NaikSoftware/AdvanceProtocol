extends Node
## Кадри лісу для порівняння «до/після» й з референсом: екран бою (світло, небо, запечена земля карти) камерою гри,
## без MSAA і з масштабом 1, як на телефоні. Один запуск — серія кадрів:
##   tools/godot_run.sh --path . res://tools/forest_shot.tscn --fixed-fps 30 -- <out_dir> <кадр> [<кадр> ...]
## Кадр — `назва=карта:зум:x,y[:lane=x0-x1,y][:unit=x,y][:msaa=n]`:
## - lane: клітинки x0..x1 рядка y — проламаний ліс (просіка танка), показаний так, ніби глядач її знає;
## - unit: перший юніт активного гравця стоїть у клітинці x,y (юніт під кроною) — лише в цьому кадрі;
## - msaa: Viewport.MSAA цього кадру (2 — 4×; решта кадрів — без MSAA). Перемикання перезбирає шейдери крон,
##   тож такий кадр — останнім.
## Кадр — <out_dir>/<назва>.png; у лог іде FOREST_SHOT <назва> renderer msaa scale.

const SETTLE_FRAMES: int = 60

var _screen: BattleScreen
var _map: String = ""
## Начальні клітинки юнітів (id -> Vector2i): `unit=` діє лише на свій кадр.
var _home: Dictionary = {}


func _ready() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 2:
		push_error("forest_shot: <out_dir> <назва=карта:зум:x,y[:lane=x0-x1,y][:unit=x,y]> ...")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(a[0])
	get_window().size = Vector2i(1600, 900)
	var vp: Viewport = get_viewport()
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.scaling_3d_scale = 1.0
	for spec: String in a.slice(1):
		await _shot(a[0], spec)
	get_tree().quit()


func _shot(out_dir: String, spec: String) -> void:
	var name_: String = spec.get_slice("=", 0)
	var parts: PackedStringArray = spec.substr(name_.length() + 1).split(":")
	if parts[0] != _map:
		if _screen != null:
			_screen.queue_free()
			await get_tree().process_frame
		_map = parts[0]
		_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
		add_child(_screen)
		_screen.setup(load("res://maps/%s.tres" % _map) as MapData, 2, 1)
		_home.clear()
		for u: Unit in MatchService.state.units.values():
			_home[u.id] = u.pos
	for n: String in ["UI", "ReplayLayer"]:
		var c: Node = _screen.get_node_or_null(n)
		if c is CanvasLayer:
			(c as CanvasLayer).visible = false
	var board_view: BoardView = _screen.get_node("%BoardView")
	var msaa: int = Viewport.MSAA_DISABLED
	for extra: String in parts.slice(3):
		if extra.begins_with("msaa="):
			msaa = int(extra.get_slice("=", 1))
	get_viewport().msaa_3d = msaa as Viewport.MSAA
	board_view.apply_msaa(get_viewport().msaa_3d)
	var state: BattleState = MatchService.state
	var moved: bool = false
	for u: Unit in state.units.values():
		if u.pos != _home[u.id]:
			u.pos = _home[u.id]
			moved = true
	if moved:
		_screen.call("_rebuild_units_for_active_player", true)
	var broken: Dictionary = {}
	for extra: String in parts.slice(3):
		var v: String = extra.get_slice("=", 1)
		if extra.begins_with("lane="):
			var xs: String = v.get_slice(",", 0)
			for x in range(int(xs.get_slice("-", 0)), int(xs.get_slice("-", 1)) + 1):
				broken[Vector2i(x, int(v.get_slice(",", 1)))] = true
		elif extra.begins_with("unit="):
			var cell := Vector2i(int(v.get_slice(",", 0)), int(v.get_slice(",", 1)))
			for u: Unit in state.units.values():
				if u.owner == state.active_player:
					u.pos = cell
					break
			_screen.call("_rebuild_units_for_active_player", true)
	board_view.set_forest_broken(broken)
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	var z: float = float(parts[1])
	rig.zoom_level = z
	rig.set("_zoom_target", z)
	rig.center_on(Vector2i(int(parts[2].get_slice(",", 0)), int(parts[2].get_slice(",", 1))))
	rig._place_camera()
	if GroundBake.can_bake():
		var rig_w: WeatherRig = _screen.get_node("WeatherRig")
		await board_view.bake_ground(rig_w.applied_globals)
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name_])
	print("FOREST_SHOT %s renderer=%s msaa=%d scale=%.2f" % [name_, ProjectSettings.get_setting("rendering/renderer/rendering_method"),
			get_viewport().msaa_3d, get_viewport().scaling_3d_scale])
