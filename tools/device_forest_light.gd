extends Node
## Світло крон лісу на пристрої (Pixel) і на ПК: шейдер крони без розсіяного світла й тіней рушія
## (`ambient_light_disabled`, `shadows_disabled` + власне розсіяне світло `foliage_ambient`) проти шейдера до зміни.
##
## - Стани шейдера лісу (злитий, розчинення кольору й глибини): `old` — як було; `new` — як зараз; `amb` — лише розсіяне
##   світло крони своє, тіні рушія лишаються; `shd` — лише без тіней, розсіяне світло рушія.
## - Заміри: River z12, запечена земля, без MSAA. Рядки `FL <набір> <стан> <мс> base <a>/<b> delta <різниця>`,
##   кожен стан стоїть між двома замірами `old`. Частоту GPU роздільно пише device_forest_light.sh.
## - Кадри: River, Crossroads, Ridge на z6/z12/z20 з контуром зон, кільцем і мітками поверх лісу, плюс River z12
##   з проломленою просікою. Час стоїть, дощ схований. Стани `old`, `new`, `old2` (шум); PNG у SAVE_DIR на Android.
##   Рядки `FLFRAME <кадр> msaa<n> <a>_vs_<b> <метрики>`.
## `-- --frames-only` / `-- --measure-only` / `--only=river_z12,ridge_z6` на ПК.

const ROUNDS: int = 10
const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
## Набори замірів: [назва, масштаб 3D, MSAA, стани].
const SETS: Array = [
	["s50", 0.5, Viewport.MSAA_DISABLED, ["new", "amb", "shd"]],
	["s60", 0.6, Viewport.MSAA_DISABLED, ["new", "amb", "shd"]],
]
## [мапа, зум, просіка].
const SHOTS: Array = [
	["river", 6.0, false], ["river", 12.0, false], ["river", 20.0, false],
	["crossroads", 6.0, false], ["crossroads", 12.0, false], ["crossroads", 20.0, false],
	["ridge", 6.0, false], ["ridge", 12.0, false], ["ridge", 20.0, false],
	["river", 12.0, true], ["crossroads", 12.0, true],
]
const AMB_LINE: String = "EMISSION += ALBEDO * foliage_ambient;"
const MODES: String = ", ambient_light_disabled, shadows_disabled"

var _vp: RID
var _screen: BattleScreen
var _bv: BoardView
var _shaders: Array[Shader] = []
var _new_code: Array[String] = []


## Аргументи: на ПК — після `--`, на Android — слова з fl_args.txt у SAVE_DIR (adb push).
func _args() -> PackedStringArray:
	var path: String = SAVE_DIR + "/fl_args.txt"
	if OS.get_name() == "Android" and FileAccess.file_exists(path):
		return FileAccess.get_file_as_string(path).strip_edges().split(" ", false)
	return OS.get_cmdline_user_args()


func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var args: PackedStringArray = _args()
	if not args.has("--frames-only"):
		await _measure()
	if not args.has("--measure-only"):
		await _frames()
	print("FL DONE")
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


func _metrics(a: Image, b: Image) -> String:
	var m: Dictionary = a.compute_image_metrics(b, false)
	return "max %d mean %.4f rms %.3f" % [int(m["max"]), m["mean"], m["root_mean_squared"]]


func _save(img: Image, name: String) -> void:
	var dir: String = SAVE_DIR if OS.get_name() == "Android" else ProjectSettings.globalize_path("res://build/fl_desktop")
	DirAccess.make_dir_recursive_absolute(dir)
	print("FLFRAME save %s %s" % [name, error_string(img.save_png("%s/%s.png" % [dir, name]))])


func _shot(wait: float = 3.0) -> Image:
	await get_tree().create_timer(wait, true, false, true).timeout
	for f in 10:
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()



## Медіана GPU 15 кадрів; дві медіани поспіль мусять збігтися в межах 3 %. [мс, чи збіглися].
func _gpu() -> Array:
	# Перекомпіляція шейдера — поза заміром.
	await get_tree().create_timer(2.0).timeout
	var prev: float = -1.0
	var t0: float = Time.get_unix_time_from_system()
	for attempt in 4:
		for f in 20:
			await RenderingServer.frame_post_draw
		var t: Array[float] = []
		for f in 15:
			await RenderingServer.frame_post_draw
			t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
		t.sort()
		if prev > 0.0 and absf(t[7] - prev) <= 0.03 * prev:
			return [t[7], true, t0, Time.get_unix_time_from_system()]
		prev = t[7]
	return [prev, false, t0, Time.get_unix_time_from_system()]

## Шейдери крон лісу бою: злитий і розчинення (колір, глибина).
func _collect() -> void:
	var f: ForestLayer = _bv.forest()
	_shaders.clear()
	_new_code.clear()
	var list: Array[Shader] = [f._batch_shader]
	for m: ShaderMaterial in f._fade_color.values():
		list.append(m.shader)
	for m: ShaderMaterial in f._fade_mat.values():
		list.append(m.shader)
	for s: Shader in list:
		if not _shaders.has(s):
			_shaders.append(s)
			_new_code.append(s.code)


## Стан шейдера лісу з коду «як зараз»: див. заголовок.
func _shader_state(state: String) -> void:
	for i in _shaders.size():
		var c: String = _new_code[i]
		var line_gone: String = c.replace(AMB_LINE, "")
		if state.begins_with("g"):
			_shaders[i].code = c.replace(AMB_LINE, "EMISSION += ALBEDO * foliage_ambient * %s;" % state.substr(1))
			continue
		match state:
			"new":
				_shaders[i].code = c
			"old":
				_shaders[i].code = line_gone.replace(MODES, "")
			"amb":
				_shaders[i].code = c.replace(", shadows_disabled", "")
			"shd":
				_shaders[i].code = line_gone.replace(", ambient_light_disabled", "")


func _measure() -> void:
	await _open("river", 12.0, false)
	await get_tree().create_timer(10.0).timeout
	var rounds: int = ROUNDS
	var variants: PackedStringArray = []
	for a: String in _args():
		if a.begins_with("--rounds="):
			rounds = int(a.trim_prefix("--rounds="))
		if a.begins_with("--variants="):
			variants = a.trim_prefix("--variants=").split(",")
	for set: Array in SETS:
		get_tree().root.scaling_3d_scale = set[1]
		get_tree().root.msaa_3d = set[2]
		# Шейдери лишились у стані попереднього набору (`old`): без повернення в `new` _collect() збирає старий код,
		# і другий набір міряє `old` проти `old` (так «60 %» показав 0 мс).
		if not _shaders.is_empty():
			_shader_state("new")
		_bv.apply_msaa(set[2])
		# «Як зараз» — код після apply_msaa: з MSAA на старті бою шейдери стоять зі світлом рушія, і «new» = «old».
		_collect()
		for r in rounds:
			for name: String in set[3]:
				if not variants.is_empty() and not name in variants:
					continue
				_shader_state("old")
				var a: Array = await _gpu()
				_shader_state(name)
				var off: Array = await _gpu()
				_shader_state("old")
				var b: Array = await _gpu()
				var flag: String = "" if a[1] and off[1] and b[1] and absf(a[0] - b[0]) <= 0.05 * a[0] else " UNSTABLE"
				print("FL %s %s %.2f base %.2f/%.2f delta %.2f%s" % [set[0], name, off[0], a[0], b[0], off[0] - (a[0] + b[0]) * 0.5, flag])
				# Окремі заміри з межами в epoch: частоту GPU телефон плаває, тож аналіз бере лише ті, де в усьому проміжку
				# частота максимальна (device_forest_light.sh пише її з тими ж мітками).
				print("FLR %s %s %.3f %.3f %.3f %.3f %.3f %.3f %.2f %.2f %.2f" % [set[0], name, a[2], a[3], off[2], off[3], b[2], b[3], a[0], off[0], b[0]])
	_shader_state("new")


func _frames() -> void:
	get_tree().root.scaling_3d_scale = 1.0
	var only: PackedStringArray = []
	for a: String in _args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=").split(",")
	for shot: Array in SHOTS:
		var tag: String = "%s_z%d%s" % [shot[0], int(shot[1]), "_lane" if shot[2] else ""]
		if not only.is_empty() and not tag in only:
			continue
		Engine.time_scale = 1.0
		await _open(shot[0], shot[1], true)
		if shot[2]:
			_break_lane()
		await get_tree().create_timer(8.0).timeout
		Engine.time_scale = 0.0
		for r: Node in get_tree().root.find_children("Rain", "Node3D", true, false):
			(r as Node3D).visible = false
		if _args().has("--calib"):
			_collect()
			await _calib(shot)
			continue
		for msaa: int in [Viewport.MSAA_DISABLED, Viewport.MSAA_2X]:
			get_tree().root.msaa_3d = msaa
			_bv.apply_msaa(msaa)
			# Код «як зараз» — той, що дав apply_msaa: з MSAA крона на світлі рушія, `new` тоді збігається з `old`.
			_collect()
			_bv._request_probe_capture()
			var shots: Dictionary = {}
			for s: String in ["old", "new", "old2"]:
				_shader_state(s.trim_suffix("2"))
				await _shot()
				shots[s] = await _shot()
				_save(shots[s], "%s_msaa%d_%s" % [tag, msaa, s])
			for pair: Array in [["old2", "old"], ["new", "old"]]:
				print("FLFRAME %s msaa%d %s_vs_%s %s" % [tag, msaa, pair[0], pair[1], _metrics(shots[pair[0]], shots[pair[1]])])
	_shader_state("new")
	Engine.time_scale = 1.0


## Просіка: шість лісових клітинок найближчого ряду до вогнища кадру — як після проходу танка.
func _break_lane() -> void:
	var b: Board = MatchService.state.board
	var c: Vector2i = _forest_near(MatchService.state.units_of(0)[0].pos)
	var known: Dictionary = {}
	for dx in range(-3, 4):
		var p := c + Vector2i(dx, 0)
		if b.in_bounds(p) and b.kind_at(p) == Terrain.Kind.FOREST:
			known[p] = true
	_bv.set_forest_broken(known)
	print("FL lane %s" % [known.keys()])



## Підбір множника розсіяного світла крони: кадр кожного g проти `old`, середнє зі знаком і rms.
func _calib(shot: Array) -> void:
	get_tree().root.msaa_3d = Viewport.MSAA_DISABLED
	_bv.apply_msaa(Viewport.MSAA_DISABLED)
	_bv._request_probe_capture()
	_shader_state("old")
	await _shot()
	var ref: Image = await _shot()
	for g: String in ["1.0", "1.1", "1.2", "1.3", "1.4", "1.6"]:
		_shader_state("g" + g)
		await _shot()
		var img: Image = await _shot()
		print("FLCAL %s_z%d g%s %s signed %s" % [shot[0], int(shot[1]), g, _metrics(img, ref), _signed(img, ref)])
	_shader_state("new")


func _signed(a: Image, b: Image) -> String:
	var sum := Vector3.ZERO
	var n: int = 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var ca: Color = a.get_pixel(x, y)
			var cb: Color = b.get_pixel(x, y)
			if ca != cb:
				sum += Vector3(ca.r - cb.r, ca.g - cb.g, ca.b - cb.b)
				n += 1
	return "%.4f %.4f %.4f n%d" % [sum.x / maxf(n, 1), sum.y / maxf(n, 1), sum.z / maxf(n, 1), n]
