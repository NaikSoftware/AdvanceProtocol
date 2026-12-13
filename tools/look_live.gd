extends Node
## Живий перегляд вигляду бою для підбору параметрів у редакторі (godot-ai `project_run`,
## `editor_screenshot source=game`): гра стартує один раз, а параметри перечитуються з файлу
## налаштувань щоразу, як він змінюється, — без холодного старту Godot на кожну спробу.
## Файл — змінна середовища LOOK_LIVE_CFG (типово `user://look_live.cfg`), формат ConfigFile:
## [scene] map, zoom, cell (Vector2i), units, ui; [look] поля BattleLook; [env] властивості
## Environment; [global] глобальні uniform; [ground] параметри матеріалу землі.
## Кадри-докази й заміри цим не знімають: вони йдуть чистими запусками tools/*_shot.gd.

const POLL_S: float = 0.4

var _cfg_path: String = ""
var _mtime: int = -1
var _map: String = ""
var _screen: BattleScreen
var _base_look: BattleLook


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
	if not FileAccess.file_exists(_cfg_path):
		return
	var m: int = FileAccess.get_modified_time(_cfg_path)
	if m == _mtime:
		return
	_mtime = m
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
		_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
		add_child(_screen)
		_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
		var rig_w: WeatherRig = _screen.get_node("WeatherRig")
		_base_look = (rig_w.get("_look") as BattleLook).duplicate()
	_apply(cfg)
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
	for k: String in _keys(cfg, "env"):
		rig_w.environment.set(k, cfg.get_value("env", k))
	for k: String in _keys(cfg, "global"):
		RenderingServer.global_shader_parameter_set(StringName(k), cfg.get_value("global", k))
	var ground: MeshInstance3D = (_screen.get_node("%BoardView") as Node).get_node("Ground")
	for k: String in _keys(cfg, "ground"):
		(ground.material_override as ShaderMaterial).set_shader_parameter(k, cfg.get_value("ground", k))
	var board: Board = MatchService.state.board
	var cell: Vector2i = cfg.get_value("scene", "cell", Vector2i(board.width / 2, board.height / 2))
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	var z: float = cfg.get_value("scene", "zoom", 12.0)
	rig.zoom_level = z
	rig.set("_zoom_target", z)
	rig.center_on(cell)
	rig._place_camera()


func _keys(cfg: ConfigFile, section: String) -> PackedStringArray:
	return cfg.get_section_keys(section) if cfg.has_section(section) else PackedStringArray()
