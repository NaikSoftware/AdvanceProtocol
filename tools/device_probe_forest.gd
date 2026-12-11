extends Node
## Зонд відбиття й ліс бою на пристрої (Pixel): заміри GPU і кадри дешевшого шляху листя без MSAA
## (BoardView.apply_msaa) проти попередньої поведінки в одному APK.
##
## - Заміри: River, запечена земля, зум 12. Кожен варіант стоїть між двома замірами бази (частота GPU плаває);
##   рядки `PF <набір> <варіант> <мс> base <a>/<b> delta <різниця>`. База набору — стан, який дає apply_msaa для
##   його MSAA; `old` — зонд світить на листя (як до зміни), `cheap` — apply_msaa без MSAA.
## - Кадри: River z6/z12/z20, Crossroads і Ridge z12, з контуром зон, кільцем і мітками поверх лісу; час стоїть
##   (time_scale 0), дощ схований. Для кожного MSAA — `true_old` (листя на шарі 1, зонд як до зміни), `old` і
##   `cheap`. Рядки `PFFRAME <кадр> msaa<n> <a>_vs_<b> <метрики>`; на Android ще й PNG у SAVE_DIR (adb pull).
## `-- --frames-only` на ПК — лише кадри.

const ROUNDS: int = 2
const FRAMES_ONLY: bool = false
const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
## Набори замірів: [назва, масштаб 3D, MSAA, варіанти].
const SETS: Array = [
	["s60", 0.6, Viewport.MSAA_DISABLED, ["old", "a2c_off", "forest_hide", "veg_hide", "rain_hide", "probe_off"]],
	["s50", 0.5, Viewport.MSAA_DISABLED, ["old", "a2c_off", "forest_hide"]],
	["s60msaa", 0.6, Viewport.MSAA_2X, ["cheap", "a2c_off", "forest_hide"]],
]
const SHOTS: Array = [["river", 12.0], ["river", 6.0], ["river", 20.0], ["crossroads", 12.0], ["ridge", 12.0]]
const A2C: Array = [
	["render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform, alpha_to_coverage;", "render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform;"],
	["ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));", "if (t.a < cut) { discard; }"]]

var _vp: RID
var _screen: BattleScreen
var _bv: BoardView


func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var frames_only: bool = FRAMES_ONLY or OS.get_cmdline_user_args().has("--frames-only")
	if not frames_only:
		await _measure()
	await _frames()
	print("PF DONE")
	get_tree().quit()


func _open(map: String, zoom: float, overlays: bool) -> void:
	if _screen != null:
		_screen.free()
		await get_tree().process_frame
	get_tree().root.msaa_3d = Viewport.MSAA_2X
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	_bv = _screen.get_node("%BoardView")
	var ground: GroundSurface = _bv.get_node("Ground")
	ground.visible = false
	await ground.bake((_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	var unit_at: Vector2i = MatchService.state.units_of(0)[0].pos
	var focus: Vector2i = _forest_near(unit_at) if overlays else unit_at
	rig.center_on(focus)
	rig.zoom_by(zoom / rig.zoom_level)
	if overlays:
		_draw_overlays(focus)


## Лісова клітинка, найближча до p (щоб лінії лягли на крони).
func _forest_near(p: Vector2i) -> Vector2i:
	var b: Board = MatchService.state.board
	var best: Vector2i = p
	var bd: int = 1 << 30
	for y in b.height:
		for x in b.width:
			var c := Vector2i(x, y)
			if b.kind_at(c) == Terrain.Kind.FOREST and (c - p).length_squared() < bd:
				bd = (c - p).length_squared()
				best = c
	return best


## Контур зон (квадрат 7 × 7 клітинок), кільце дальності й мітки цілей довкола лісової клітинки.
func _draw_overlays(c: Vector2i) -> void:
	var segs: Array[Dictionary] = []
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var p := c + Vector2i(dx, dy)
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var q := p + d
				if absi(q.x - c.x) > 3 or absi(q.y - c.y) > 3:
					segs.append({"cell": p, "dir": d, "color": Color(0.95, 0.75, 0.2)})
	_bv.draw_contour(segs, BoardView.LAYER_ZONES)
	_bv.draw_circles([{"center": c, "radius": 5, "color": Color.WHITE}] as Array[Dictionary], BoardView.LAYER_INSPECT)
	var marks: Array[Dictionary] = []
	for k in 3:
		marks.append({"center": c + Vector2i(k - 1, 1), "shape": k, "color": Color(0.9, 0.2, 0.2)})
	_bv.draw_marks(marks)


## Стани листя. true_old — листя на шарі 1, зонд знімає лише шар 1 і світить на все: збірка до зміни. old —
## те саме на шарі листя. cheap — apply_msaa без MSAA. Кожен стан перезнімає зонд.
func _state(s: String) -> void:
	var probe: ReflectionProbe = _bv.reflection_probe()
	var foliage: Array[Node] = []
	for n: String in ["Forest", "Vegetation"]:
		foliage.append_array(_bv.get_node(n).find_children("*", "VisualInstance3D", true, false))
	var layer: int = 1 if s == "true_old" else BoardView.FOLIAGE_BIT
	for v: VisualInstance3D in foliage:
		v.layers = layer
	probe.cull_mask = 1 if s == "true_old" else 1 | BoardView.FOLIAGE_BIT
	_bv.apply_msaa(Viewport.MSAA_DISABLED if s == "cheap" else Viewport.MSAA_2X)
	# Зонд UPDATE_ONCE: на зміну масок покладатися не можна, тож перезйомку просимо явно, як BoardView після
	# перебудови, — інакше кадр могли б порівнювати зі знімком попереднього стану.
	_bv._request_probe_capture()


func _measure() -> void:
	await _open("river", 12.0, false)
	await get_tree().create_timer(10.0).timeout
	var forest: Node3D = _bv.get_node("Forest")
	var veg: Node3D = _bv.get_node("Vegetation")
	var fshader: Shader = _bv.forest()._batch_shader
	var vshader: Shader = VegetationLayer._batch_shader(&"plant")
	var vsrc: String = vshader.code
	var rain: Node3D = _screen.get_node("WeatherRig/Rain")
	var probe: ReflectionProbe = _bv.reflection_probe()
	var base_msaa: Array = [Viewport.MSAA_2X]
	var toggles: Dictionary = {
		"old": func(on: bool) -> void: _bv.apply_msaa(Viewport.MSAA_2X if on else base_msaa[0]),
		"cheap": func(on: bool) -> void: _bv.apply_msaa(Viewport.MSAA_DISABLED if on else base_msaa[0]),
		"probe_off": func(on: bool) -> void: probe.visible = not on,
		"a2c_off": func(on: bool) -> void:
			var src: String = ForestLayer.batch_code(RenderingServer.get_current_rendering_method())
			fshader.code = _apply(src, A2C) if on else src
			vshader.code = _apply(vsrc, A2C) if on else vsrc,
		"forest_hide": func(on: bool) -> void: forest.visible = not on,
		"veg_hide": func(on: bool) -> void: veg.visible = not on,
		"rain_hide": func(on: bool) -> void: rain.visible = not on,
	}
	for set: Array in SETS:
		get_tree().root.scaling_3d_scale = set[1]
		get_tree().root.msaa_3d = set[2]
		base_msaa[0] = set[2]
		_bv.apply_msaa(set[2])
		for r in ROUNDS:
			for name: String in set[3]:
				var t: Callable = toggles[name]
				var a: Array = await _gpu()
				t.call(true)
				var off: Array = await _gpu()
				t.call(false)
				var b: Array = await _gpu()
				var flag: String = "" if a[1] and off[1] and b[1] and absf(a[0] - b[0]) <= 0.05 * a[0] else " UNSTABLE"
				print("PF %s %s %.2f base %.2f/%.2f delta %.2f%s" % [set[0], name, off[0], a[0], b[0], off[0] - (a[0] + b[0]) * 0.5, flag])
	_bv.apply_msaa(Viewport.MSAA_2X)


func _frames() -> void:
	get_tree().root.scaling_3d_scale = 1.0
	for shot: Array in SHOTS:
		Engine.time_scale = 1.0
		await _open(shot[0], shot[1], true)
		await get_tree().create_timer(8.0).timeout
		Engine.time_scale = 0.0
		for r: Node in get_tree().root.find_children("Rain", "Node3D", true, false):
			(r as Node3D).visible = false
		var tag: String = "%s_z%d" % [shot[0], int(shot[1])]
		for msaa: int in [Viewport.MSAA_2X, Viewport.MSAA_DISABLED]:
			get_tree().root.msaa_3d = msaa
			var shots: Dictionary = {}
			for s: String in ["true_old", "old", "true_old2", "cheap"]:
				_state(s.trim_suffix("2"))
				await _shot()
				shots[s] = await _shot()
				_save(shots[s], "%s_msaa%d_%s" % [tag, msaa, s])
			for pair: Array in [["true_old2", "true_old"], ["old", "true_old"], ["cheap", "true_old"]]:
				print("PFFRAME %s msaa%d %s_vs_%s %s" % [tag, msaa, pair[0], pair[1], _metrics(shots[pair[0]], shots[pair[1]])])
	_state("old")
	Engine.time_scale = 1.0


func _metrics(a: Image, b: Image) -> String:
	var m: Dictionary = a.compute_image_metrics(b, false)
	return "max %d mean %.4f rms %.3f" % [int(m["max"]), m["mean"], m["root_mean_squared"]]


func _save(img: Image, name: String) -> void:
	if OS.get_name() == "Android":
		DirAccess.make_dir_recursive_absolute(SAVE_DIR)
		print("PFFRAME save %s %s" % [name, error_string(img.save_png("%s/%s.png" % [SAVE_DIR, name]))])


func _shot(wait: float = 3.0) -> Image:
	await get_tree().create_timer(wait, true, false, true).timeout
	for f in 10:
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


func _apply(src: String, pairs: Array) -> String:
	var code: String = src
	for p: Array in pairs:
		if not code.contains(p[0]):
			print("PF MISSING ", p[0])
		code = code.replace(p[0], p[1])
	return code


## Медіана GPU 15 кадрів; дві медіани поспіль мусять збігтися в межах 3 %. [мс, чи збіглися].
func _gpu() -> Array:
	# Перекомпіляція шейдера — поза заміром.
	await get_tree().create_timer(2.0).timeout
	var prev: float = -1.0
	for attempt in 4:
		for f in 20:
			await RenderingServer.frame_post_draw
		var t: Array[float] = []
		for f in 15:
			await RenderingServer.frame_post_draw
			t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
		t.sort()
		if prev > 0.0 and absf(t[7] - prev) <= 0.03 * prev:
			return [t[7], true]
		prev = t[7]
	return [prev, false]
