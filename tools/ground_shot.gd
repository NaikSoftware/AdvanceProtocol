extends Node
## Кадри землі бою для порівняння (повний шейдер землі проти запеченого): камерою гри, без юнітів і HUD.
## Запуск (потрібне вікно, не --headless; --fixed-fps робить TIME шейдера однаковим у різних прогонах):
##   tools/godot_run.sh --path . --resolution 1920x1080 --fixed-fps 30 res://tools/ground_shot.tscn -- \
##       <out_dir> <map> <zoom,zoom,...> [--mode full|baked] [--tag name] [--cell x,y] [--set key=value]...
## Кадр <out_dir>/<map>_<tag>_z<zoom>.png знімається на сталому номері кадру процесу (FRAME_AT + крок
## на зум), тож TIME і fog_time у кадрах різних прогонів однакові, хоч скільки кадрів забрало запікання.
## --set name=value — параметр матеріалу землі (float), --global name=value — глобальний uniform (float),
## для дослідів (перемикачі ефектів fx_*).
## У лог: GROUNDSHOT mode=<активний шейдер> bake_ms=<час запікання> і GROUNDSHOT frame <файл>.
## Змінна середовища GROUNDSHOT_DUMP=1 у режимі baked ще й пише запечені текстури: <map>_bake<i>.png.

const FRAME_AT: int = 400
const FRAME_STEP: int = 60

var _screen: BattleScreen


func _ready() -> void:
	OS.low_processor_usage_mode = false
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 3:
		push_error("ground_shot: <out_dir> <map> <zooms> [--mode full|baked] [--tag name] [--cell x,y]")
		get_tree().quit(1)
		return
	var out: String = a[0]
	var map: String = a[1]
	var zooms: PackedStringArray = a[2].split(",")
	var mode: String = _opt(a, "--mode", "full")
	var tag: String = _opt(a, "--tag", mode)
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
	var cell := Vector2i(board.width / 2, board.height / 2)
	var cs: String = _opt(a, "--cell", "")
	if cs != "":
		cell = Vector2i(int(cs.get_slice(",", 0)), int(cs.get_slice(",", 1)))
	var ground: MeshInstance3D = (_screen.get_node("%BoardView") as Node).get_node("Ground")
	# --look name=value — поле вигляду карти (BattleLook) до запікання, --env name=value — властивість
	# Environment (str_to_var: 1.4, true, 4 для enum), --hide rain — без дощу: для дослідів, що підіймає темне.
	var rig_w: WeatherRig = _screen.get_node("WeatherRig")
	var look_changed: bool = false
	var look: BattleLook = (rig_w.get("_look") as BattleLook).duplicate()
	for i in a.size():
		if i + 1 >= a.size():
			continue
		var kv: PackedStringArray = a[i + 1].split("=")
		if a[i] == "--look":
			look.set(kv[0], str_to_var(kv[1]))
			look_changed = true
		elif a[i] == "--env":
			rig_w.environment.set(kv[0], str_to_var(kv[1]))
	if look_changed:
		rig_w.apply(look)
	if a.has("--hide"):
		rig_w.rain.visible = false
	var t0: int = Time.get_ticks_msec()
	if mode == "baked" and ground.has_method("bake"):
		await ground.call("bake", (_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	var bake_ms: int = Time.get_ticks_msec() - t0
	print("GROUNDSHOT timing ", GroundBake.timing)
	if OS.get_environment("GROUNDSHOT_DUMP") != "" and mode == "baked":
		for i in (ground.get("_baked") as Array).size():
			var t: Texture2D = (ground.get("_baked") as Array)[i]
			if t != null:
				t.get_image().save_png("%s/%s_bake%d.png" % [out, map, i])
	for i in a.size():
		if a[i] == "--global" and i + 1 < a.size():
			var gv: PackedStringArray = a[i + 1].split("=")
			RenderingServer.global_shader_parameter_set(StringName(gv[0]), float(gv[1]))
		if a[i] == "--set" and i + 1 < a.size():
			var kv: PackedStringArray = a[i + 1].split("=")
			(ground.material_override as ShaderMaterial).set_shader_parameter(kv[0], float(kv[1]))
	print("GROUNDSHOT mode=%s shader=%s bake_ms=%d" % [mode, ((ground.material_override as ShaderMaterial).shader.resource_path.get_file()), bake_ms])
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	rig.center_on(cell)
	# Імла пливе за годинником реального часу (BoardView._tick_fog), не за кадром: без цього клуби імли
	# в різних прогонах різні й засмічують порівняння.
	var fog_clock: Timer = (_screen.get_node("%BoardView") as Node).get_node_or_null("FogClock")
	if fog_clock != null:
		fog_clock.stop()
	BoardView.fog_time = 0.0
	RenderingServer.global_shader_parameter_set(&"fog_time", 0.0)
	for zi in zooms.size():
		var z: float = float(zooms[zi])
		rig.zoom_level = z
		rig.set("_zoom_target", z)
		rig.center_on(cell)
		rig._place_camera()
		var at: int = FRAME_AT + FRAME_STEP * zi
		if Engine.get_process_frames() >= at:
			push_error("ground_shot: frame %d already passed (%d)" % [at, Engine.get_process_frames()])
		while Engine.get_process_frames() < at:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		var path: String = "%s/%s_%s_z%s.png" % [out, map, tag, zooms[zi]]
		img.save_png(path)
		print("GROUNDSHOT frame %s at=%d" % [path, Engine.get_process_frames()])
	get_tree().quit()


func _opt(a: PackedStringArray, key: String, def: String) -> String:
	var i: int = a.find(key)
	return a[i + 1] if i >= 0 and i + 1 < a.size() else def
