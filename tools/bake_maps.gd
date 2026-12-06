extends SceneTree
## Запікає кеші побудови дошки однієї карти в res://maps/bakes (BuildCache.ship) тим самим шляхом,
## що й бій (BattleScreen.setup), тож ключі інструмента дорівнюють ключам гри. Одна карта на запуск:
## tools/godot_run.sh обмежує запуск 180 с. Чужих файлів не стирає — це робить tools/export.sh.
##   godot --headless -s res://tools/bake_maps.gd -- <map>
## --previews: кадр дошки для меню в res://assets/ui/maps/<map>.jpg; потрібен рендер, тож у вікні:
##   godot -s res://tools/bake_maps.gd -- --previews <map>

const PREVIEW_SIZE := Vector2i(1920, 1080)
const PREVIEW_DIR := "res://assets/ui/maps"
## Клітинка й зум кадру: сюжет карти (міст, село, хутір) і щонайменше 6 клітинок від краю дошки,
## бо ближче в кадр лізе серпанок кільця. Невідома карта — центр дошки.
const FOCUS: Dictionary = {
	"river": [Vector2i(13, 9), 11.0],
	"crossroads": [Vector2i(13, 11), 10.0],
	"ridge": [Vector2i(12, 10), 11.0],
}
## Кадри до знімка: тіні, вода, дощ і дим мусять устигнути розвинутися.
const SETTLE_FRAMES := 150
const SHOT_FRAMES := 60


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var previews: bool = args.has("--previews")
	var name: String = ""
	for a in args:
		if not a.begins_with("--"):
			name = a
	var map: MapData = load("res://maps/%s.tres" % name) as MapData if ResourceLoader.exists("res://maps/%s.tres" % name) else null
	if map == null:
		printerr("BAKE нема карти «%s»" % name)
		quit(1)
		return
	if previews:
		root.size = PREVIEW_SIZE
	else:
		BuildCache.ship = true
		BuildCache.shipped_dir = "res://maps/bakes"
	# Власний сервіс і шлях збереження: інструмент не чіпає «Продовжити» гравця.
	var service: Node = (load("res://game/autoload/match_service.gd") as GDScript).new()
	root.add_child(service)
	# Без типу: у скрипті -s присвоєння в змінну типу BattleScreen падає («Node3D» замість battle_screen.gd).
	var screen: Node = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	screen.save_path = "user://bake_maps_save.json"
	var before: PackedStringArray = DirAccess.get_files_at(BuildCache.shipped_dir) if not previews and DirAccess.dir_exists_absolute(BuildCache.shipped_dir) else PackedStringArray()
	root.add_child(screen)
	# Двоє гравців і на карті на трьох: запечене від кількості гравців не залежить.
	if not screen.setup(map, 2, 1, service):
		printerr("BAKE карта «%s» зламана" % name)
		quit(1)
		return
	var ok: bool = true
	if previews:
		ok = await _preview(screen, map, name)
	else:
		BuildCache.mark_shipped(map.resource_path)
		for f in DirAccess.get_files_at(BuildCache.shipped_dir):
			if not before.has(f):
				print("BAKE %s %s" % [name, f])
	screen.free()
	service.free()
	quit(0 if ok else 1)


func _preview(screen: Node, map: MapData, name: String) -> bool:
	for path in ["%Units", "%MineLayer", "%WreckLayer"]:
		(screen.get_node(path) as Node3D).visible = false
	(screen.get_node("UI") as CanvasLayer).visible = false
	(screen.get_node("ReplayLayer") as CanvasLayer).visible = false
	_no_edge_line(screen)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await process_frame
	var focus: Array = FOCUS.get(name, [Vector2i(map.width / 2, map.height / 2), 11.0])
	rig.center_on(focus[0])
	rig.set_zoom(focus[1])
	for f in SHOT_FRAMES:
		await process_frame
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	if img.get_size() != PREVIEW_SIZE:
		# Віконний менеджер урізав вікно: розтягнутий кадр був би м'яким, тож краще без нього.
		printerr("PREVIEW %s кадр %s замість %s" % [name, img.get_size(), PREVIEW_SIZE])
		return false
	DirAccess.make_dir_recursive_absolute(PREVIEW_DIR)
	var out: String = "%s/%s.jpg" % [PREVIEW_DIR, name]
	img.save_jpg(out, 0.85)
	print("PREVIEW saved %s %s" % [out, img.get_size()])
	return true


## Червона межа гри — uniform line_color у матеріалах землі, води й лісу; на прев'ю вона не належить.
func _no_edge_line(n: Node) -> void:
	if n is GeometryInstance3D:
		var gi := n as GeometryInstance3D
		var mats: Array = [gi.material_override]
		if gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null:
			for i in (gi as MeshInstance3D).mesh.get_surface_count():
				mats.append((gi as MeshInstance3D).get_active_material(i))
		for m in mats:
			if m is ShaderMaterial and (m as ShaderMaterial).get_shader_parameter("line_color") != null:
				(m as ShaderMaterial).set_shader_parameter("line_color", Vector4(0, 0, 0, 0))
	for c in n.get_children():
		_no_edge_line(c)
