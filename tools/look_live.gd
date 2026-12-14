extends Node
## Живий перегляд вигляду бою для підбору параметрів у редакторі (godot-ai `project_run`,
## `editor_screenshot source=game`): гра стартує один раз, а параметри перечитуються з файлу
## налаштувань щоразу, як він змінюється, — без холодного старту Godot на кожну спробу.
## Файл — змінна середовища LOOK_LIVE_CFG (типово `user://look_live.cfg`), формат ConfigFile:
## [scene] map, zoom, cell (Vector2i), units, ui, msaa (Viewport.MSAA), scale (масштаб 3D); [look] поля BattleLook; [env] властивості
## Environment; [global] глобальні uniform; [ground] параметри матеріалу землі; [crown] uniform-и крон лісу.
## Кадри-докази й заміри цим не знімають: вони йдуть чистими запусками tools/*_shot.gd.

const POLL_S: float = 0.4

var _cfg_path: String = ""
var _mtime: int = -1
var _map: String = ""
var _screen: BattleScreen
var _base_look: BattleLook
var _logged: bool = false
## Застосування чекає запікання землі: таймер, що спрацював у цей час, не починає друге поверх першого.
var _busy: bool = false


func _ready() -> void:
	OS.low_processor_usage_mode = false
	_cfg_path = OS.get_environment("LOOK_LIVE_CFG")
	if _cfg_path == "":
		_cfg_path = "user://look_live.cfg"
	var t := Timer.new()
	t.wait_time = POLL_S
	t.timeout.connect(_poll)
	add_child(t)
	t.start()
	_poll()


func _poll() -> void:
	if _busy or not FileAccess.file_exists(_cfg_path):
		return
	var m: int = FileAccess.get_modified_time(_cfg_path)
	if m == _mtime:
		return
	_mtime = m
	_busy = true
	await _load_and_apply(m)
	_busy = false


func _load_and_apply(m: int) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(_cfg_path) != OK:
		push_error("look_live: не читається %s" % _cfg_path)
		return
	var map: String = cfg.get_value("scene", "map", "river")
	if map != _map:
		if _screen != null:
			_screen.queue_free()
			await get_tree().process_frame
		_map = map
		_logged = false
		_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
		add_child(_screen)
		_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
		var rig_w: WeatherRig = _screen.get_node("WeatherRig")
		_base_look = (rig_w.get("_look") as BattleLook).duplicate()
	await _apply(cfg)
	print("LOOKLIVE applied %d" % m)


func _apply(cfg: ConfigFile) -> void:
	(_screen.get_node("%Units") as Node3D).visible = cfg.get_value("scene", "units", true)
	for n: String in ["UI", "ReplayLayer"]:
		var c: Node = _screen.get_node_or_null(n)
		if c is CanvasLayer:
			(c as CanvasLayer).visible = cfg.get_value("scene", "ui", false)
	var rig_w: WeatherRig = _screen.get_node("WeatherRig")
	# Кожне застосування — від вигляду карти, а не від попереднього: прибраний з файлу ключ
	# повертається до значення карти.
	var look: BattleLook = _base_look.duplicate()
	for k: String in _keys(cfg, "look"):
		look.set(k, cfg.get_value("look", k))
	rig_w.apply(look)
	_apply_forest_sun(look)
	for k: String in _keys(cfg, "env"):
		rig_w.environment.set(k, cfg.get_value("env", k))
	# Запечена земля бере uniform-и з applied_globals (і за ними — підпис запікання): [global] іде і туди, в копію.
	var globals: Dictionary = rig_w.applied_globals.duplicate()
	for k: String in _keys(cfg, "global"):
		RenderingServer.global_shader_parameter_set(StringName(k), cfg.get_value("global", k))
		globals[StringName(k)] = cfg.get_value("global", k)
	var board_view: BoardView = _screen.get_node("%BoardView")
	var ground: MeshInstance3D = board_view.get_node("Ground")
	for k: String in _keys(cfg, "ground"):
		(ground.material_override as ShaderMaterial).set_shader_parameter(k, cfg.get_value("ground", k))
	# Телефон іде без MSAA (дешеве світло листя й відсікання наприкінці fragment), вікно редактора — як налаштовано:
	# без цих ключів кадр перегляду міг бути не на тому шляху шейдера, що й на телефоні.
	var vp: Viewport = get_viewport()
	if cfg.has_section_key("scene", "msaa"):
		vp.msaa_3d = cfg.get_value("scene", "msaa") as Viewport.MSAA
	if cfg.has_section_key("scene", "scale"):
		vp.scaling_3d_scale = cfg.get_value("scene", "scale")
	board_view.apply_msaa(vp.msaa_3d)
	_crown_params(board_view.forest(), cfg)
	var board: Board = MatchService.state.board
	var cell: Vector2i = cfg.get_value("scene", "cell", Vector2i(board.width / 2, board.height / 2))
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	var z: float = cfg.get_value("scene", "zoom", 12.0)
	rig.zoom_level = z
	rig.set("_zoom_target", z)
	rig.center_on(cell)
	rig._place_camera()
	# Гра пече землю після WeatherRig.apply (BattleScreen._run_staged), а setup() — синхронний і не пече:
	# без цього перегляд показував живу, не запечену землю, і кадр не збігався з грою.
	if GroundBake.can_bake():
		await board_view.bake_ground(globals)
	if not _logged:
		_logged = true
		_log_render()


## Запечена тінь лісу береться з сонця карти (BattleScreen._apply_forest_sun): світло з файлу без цього
## рухало б сонце, а тінь лишалась би від старого. Перебудова лісу — лише коли сонце справді змінилось.
func _apply_forest_sun(look: BattleLook) -> void:
	_screen.call("_apply_forest_sun", look)
	var bv: BoardView = _screen.get_node("%BoardView")
	var forest: ForestLayer = bv.forest()
	if forest == null or (forest.sun_dir.is_equal_approx(bv.sun_dir) and is_equal_approx(forest.shadow_strength, bv.forest_shadow)):
		return
	forest.sun_dir = bv.sun_dir
	forest.shadow_strength = bv.forest_shadow
	forest.call("_rebuild_board")


func _log_render() -> void:
	var vp: Viewport = get_viewport()
	var shadow: MeshInstance3D = (_screen.get_node("%BoardView") as BoardView).forest().find_child("Forest_Shadow", false, false)
	var strength: Variant = (shadow.material_override as ShaderMaterial).get_shader_parameter("strength") if shadow != null else null
	print("LOOKLIVE renderer=%s msaa_3d=%d scale_3d=%.2f scaling_mode=%d forest_shadow=%s" % [RenderingServer.get_current_rendering_method(),
			vp.msaa_3d, vp.scaling_3d_scale, vp.scaling_3d_mode, strength])


## [crown] — uniform-и шейдерів крон лісу: на кожному ShaderMaterial шару, чий шейдер такий uniform має.
func _crown_params(forest: ForestLayer, cfg: ConfigFile) -> void:
	var keys: PackedStringArray = _keys(cfg, "crown")
	if forest == null or keys.is_empty():
		return
	var mats: Array[ShaderMaterial] = []
	for n: Node in forest.find_children("*", "GeometryInstance3D", true, false):
		var m: Material = (n as GeometryInstance3D).material_override
		if m == null and n is MeshInstance3D and (n as MeshInstance3D).mesh != null and (n as MeshInstance3D).mesh.get_surface_count() > 0:
			m = (n as MeshInstance3D).mesh.surface_get_material(0)
		if m is ShaderMaterial and not mats.has(m):
			mats.append(m)
	for m: ShaderMaterial in mats:
		var names: Array = m.shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return u["name"])
		for k: String in keys:
			if names.has(k):
				m.set_shader_parameter(k, cfg.get_value("crown", k))


func _keys(cfg: ConfigFile, section: String) -> PackedStringArray:
	return cfg.get_section_keys(section) if cfg.has_section(section) else PackedStringArray()
