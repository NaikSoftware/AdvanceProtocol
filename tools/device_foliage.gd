extends Node
## Листя на пристрої (Pixel): дешеве світло рослинності й alpha-to-coverage крон і рослин, в одному APK.
##
## Стани (кожен повністю задає код шейдерів листя, тож порядок не має значення):
## - `base` — рослинність зі світлом рушія (ліс уже на дешевому світлі);
## - `vcheap` — гра до зміни: дешеве світло, alpha-to-coverage лишається (без MSAA код «як у файлі»; з MSAA — як у грі);
## - `a2coff` — гра як є: без MSAA крони й рослини без alpha-to-coverage, відсікання наприкінці fragment().
## Заміри: River z12, запечена земля, без MSAA, масштаб 60 %. Кожен стан стоїть між двома замірами еталона `--ref=`:
## `FL <стан> <мс> base <a>/<b> delta <різниця>`; `FLR` — те саме з межами в epoch для відбору за частотою GPU.
## Кадри: River, Crossroads, Ridge на z6/z12/z20 з контуром зон, кільцем і мітками поверх лісу, плюс просіка;
## стани `--ref=`, `--cmp=` і повтор еталона (шум). PNG у SAVE_DIR; рядки `FLFRAME <кадр> msaa<n> <a>_vs_<b> <метрики>`.
## Аргументи: --measure-only --frames-only --rounds=4 --ref=base --cmp=vcheap --only=river_z12 --msaas=0,2 --scale=0.6

const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
## [мапа, зум, "" / "lane" (просіка) / "reveal" (юніти під кронами)].
const SHOTS: Array = [
	["river", 6.0, ""], ["river", 12.0, ""], ["river", 20.0, ""],
	["crossroads", 6.0, ""], ["crossroads", 12.0, ""], ["crossroads", 20.0, ""],
	["ridge", 6.0, ""], ["ridge", 12.0, ""], ["ridge", 20.0, ""],
	["river", 12.0, "lane"], ["crossroads", 12.0, "lane"],
	["river", 12.0, "reveal"], ["crossroads", 12.0, "reveal"], ["ridge", 12.0, "reveal"],
	["river", 12.0, "hull"], ["crossroads", 12.0, "hull"], ["ridge", 12.0, "hull"],
	["river", 12.0, "hullcrown"], ["crossroads", 12.0, "hullcrown"], ["ridge", 12.0, "hullcrown"],
	["crossroads", 12.0, "wallcrown"], ["river", 12.0, "wallcrown"], ["ridge", 12.0, "wallcrown"],
]

var _vp: RID
var _screen: BattleScreen
var _bv: BoardView
var _scale: float = 0.6
var _msaa: int = Viewport.MSAA_DISABLED


## Аргументи: на ПК — після `--`, на Android — слова з fl_args.txt у SAVE_DIR (adb push).
func _args() -> PackedStringArray:
	var path: String = SAVE_DIR + "/fl_args.txt"
	if OS.get_name() == "Android" and FileAccess.file_exists(path):
		return FileAccess.get_file_as_string(path).strip_edges().split(" ", false)
	return OS.get_cmdline_user_args()


func _arg(key: String, def: String) -> String:
	for a: String in _args():
		if a.begins_with("--%s=" % key):
			return a.trim_prefix("--%s=" % key)
	return def


func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	_scale = float(_arg("scale", "0.6"))
	# Вертикальна синхронізація тримає кадр на 60 Гц, GPU простоює, а драйвер зменшує його частоту: заміри «пливуть».
	if _arg("vsync", "off") == "off":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var args: PackedStringArray = _args()
	print("FL cfg ", " ".join(args), " renderer ", RenderingServer.get_current_rendering_method())
	if not args.has("--frames-only"):
		await _measure()
	if not args.has("--measure-only"):
		await _frames()
	print("FL DONE")
	get_tree().quit()


func _open(map: String, zoom: float, overlays: bool, mode: String = "") -> void:
	if _screen != null:
		_screen.free()
		await get_tree().process_frame
	# --cold: дошка будується з вимкненим MSAA, як у грі після запуску; далі стан не чіпається (див. _frames).
	get_tree().root.msaa_3d = Viewport.MSAA_DISABLED if _args().has("--cold") else Viewport.MSAA_2X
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
	var hull: bool = mode == "hull"
	var focus: Vector2i = _forest_near(unit_at) if overlays and not hull else unit_at
	if mode == "hullcrown":
		focus = _dense_forest_cell(unit_at)
	var wall: Vector2i = Vector2i(-1, -1)
	if mode == "wallcrown":
		var pair: Array = _forest_beside_building(unit_at)
		focus = pair[0]
		wall = pair[1]
		print("FL wallcrown forest %s building %s" % [focus, wall])
	rig.center_on(focus)
	rig.zoom_by(zoom / rig.zoom_level)
	if overlays and mode != "hullcrown" and mode != "wallcrown":
		_draw_overlays(focus)
	if mode == "hullcrown" or mode == "wallcrown":
		# Юніт ставиться в ліс (для wallcrown — на клітинку мітки), тіло стоїть між кроною й міткою на ґрунті.
		for v: Node in _screen.find_children("*", "UnitView", true, false):
			(v as Node3D).call("_pose", Vector3(focus.x, 0.0, focus.y))
			break
		_bv.set_reveal_cells([focus] as Array[Vector2i], true)
		var shapes: Array[Dictionary] = [{"center": focus, "shape": 1, "color": Color(0.9, 0.2, 0.2)}]
		if mode == "hullcrown":
			shapes.append({"center": focus + Vector2i(0, 2), "shape": 0, "color": Color(0.9, 0.2, 0.2)})
			shapes.append({"center": focus + Vector2i(2, 0), "shape": 2, "color": Color(0.9, 0.2, 0.2)})
		_bv.draw_marks(shapes)
	if hull:
		# Метки на самому юніті й поряд: корпус стоїть між кроною й міткою, мітка під ним мусить лишитись прихованою.
		_bv.draw_marks([{"center": focus, "shape": 1, "color": Color(0.9, 0.2, 0.2)},
				{"center": focus + Vector2i(1, 0), "shape": 0, "color": Color(0.9, 0.2, 0.2)},
				{"center": focus + Vector2i(0, 1), "shape": 2, "color": Color(0.9, 0.2, 0.2)}] as Array[Dictionary])


## Лісова клітинка з лісом у всіх восьми сусідах, найближча до p: крона над юнітом буде суцільною.
func _dense_forest_cell(p: Vector2i) -> Vector2i:
	var b: Board = MatchService.state.board
	var best: Vector2i = _forest_near(p)
	var bd: int = 1 << 30
	for y in range(1, b.height - 1):
		for x in range(1, b.width - 1):
			var c := Vector2i(x, y)
			var ok: bool = true
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					ok = ok and b.kind_at(c + Vector2i(dx, dy)) == Terrain.Kind.FOREST
			if ok and (c - p).length_squared() < bd:
				bd = (c - p).length_squared()
				best = c
	return best


## Пара [лісова клітинка, будівля] поруч (до двох клітинок), найближча до p.
func _forest_beside_building(p: Vector2i) -> Array:
	var b: Board = MatchService.state.board
	var best: Array = [_forest_near(p), Vector2i(-1, -1)]
	var bd: int = 1 << 30
	for y in b.height:
		for x in b.width:
			var c := Vector2i(x, y)
			if b.kind_at(c) != Terrain.Kind.FOREST:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
				if b.in_bounds(c + d) and b.kind_at(c + d) == Terrain.Kind.BUILDING and (c - p).length_squared() < bd:
					bd = (c - p).length_squared()
					best = [c, c + d]
	return best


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
	# Лічильник кадрів ховається лише на мить знімка: цифри, що міняються, забруднили б різницю кадрів.
	var counter: CanvasLayer = SettingsService.fps_counter()
	if counter != null:
		counter.visible = false
	for f in 10:
		await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if counter != null:
		counter.visible = SettingsService.show_fps
	return img


## Медіана GPU 15 кадрів; дві медіани поспіль мусять збігтися в межах 3 %. [мс, чи збіглися, початок, кінець].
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


## Стан листя. Кожен виклик спершу повертає шейдерам «не застосовано», тож apply_msaa справді переписує код, а не
## бачить застарілий прапорець після ручної підміни A2C.
func _state(name: String) -> void:
	_bv.forest()._light_applied = -1
	for e: Array in VegetationLayer._light_shaders:
		e[3] = -1
	_bv.apply_msaa(_msaa)
	if name == "base":
		VegetationLayer.set_cheap_light(false)
	if name == "prefix" and _msaa == Viewport.MSAA_DISABLED:
		# Як до 2a5194d5: копії розчинення (крони, рослини) без розрізнення корпусу й листя в глибині кадру.
		for e: Array in _bv.forest()._light_codes:
			if not (e[1] as String).contains(", alpha_to_coverage"):
				(e[0] as Shader).code = e[1]
		for e: Array in VegetationLayer._light_shaders:
			if (e[1] as String).contains("#define VEG_FADE\n"):
				(e[0] as Shader).code = e[1]
		return
	if name != "vcheap" or _msaa != Viewport.MSAA_DISABLED:
		return
	# vcheap без MSAA — гра до зміни: дешеве світло, alpha-to-coverage на місці (код «як у файлі»).
	var list: Array[Array] = [_bv.forest()._light_codes[0]]
	for e: Array in VegetationLayer._light_shaders:
		list.append(e)
	var n: int = 0
	for e: Array in list:
		if (e[1] as String).contains(", alpha_to_coverage"):
			(e[0] as Shader).code = e[1]
			n += 1
	print("FL vcheap a2c shaders ", n)


func _measure() -> void:
	await _open("river", 12.0, false)
	# Настройки як у device_forest_cost: прості тіні (кадр легший, частота GPU рівніша); решта — типові.
	SettingsService.shadows = SettingsService.Shadows.LOW
	SettingsService.apply_graphics()
	Engine.max_fps = 0
	get_tree().root.scaling_3d_scale = _scale
	get_tree().root.msaa_3d = Viewport.MSAA_DISABLED
	_msaa = Viewport.MSAA_DISABLED
	_bv.apply_msaa(_msaa)
	await get_tree().create_timer(10.0).timeout
	var rounds: int = int(_arg("rounds", "4"))
	var ref: String = _arg("ref", "base")
	var variants: PackedStringArray = _arg("cmp", "vcheap").split(",")
	for r in rounds:
		for name: String in variants:
			_state(ref)
			var a: Array = await _gpu()
			_state(name)
			var off: Array = await _gpu()
			_state(ref)
			var b: Array = await _gpu()
			var flag: String = "" if a[1] and off[1] and b[1] and absf(a[0] - b[0]) <= 0.05 * a[0] else " UNSTABLE"
			print("FL %s %.2f base %.2f/%.2f delta %.2f%s" % [name, off[0], a[0], b[0], off[0] - (a[0] + b[0]) * 0.5, flag])
			# Межі кожного вікна в epoch: частоту GPU пише device_foliage.sh, аналіз бере лише раунди на максимумі.
			print("FLR %s %.3f %.3f %.3f %.3f %.3f %.3f %.2f %.2f %.2f" % [name, a[2], a[3], off[2], off[3], b[2], b[3], a[0], off[0], b[0]])
	_state("a2coff")


func _frames() -> void:
	get_tree().root.scaling_3d_scale = _scale
	var only: PackedStringArray = []
	var msaas: PackedStringArray = _arg("msaas", "0").split(",")
	var ref: String = _arg("ref", "base")
	var cmp: String = _arg("cmp", "vcheap").split(",")[0]
	if _arg("only", "") != "":
		only = _arg("only", "").split(",")
	for shot: Array in SHOTS:
		var tag: String = "%s_z%d%s" % [shot[0], int(shot[1]), ("_" + String(shot[2])) if shot[2] != "" else ""]
		if not only.is_empty() and not tag in only:
			continue
		Engine.time_scale = 1.0
		await _open(shot[0], shot[1], true, String(shot[2]) if String(shot[2]) in ["hull", "hullcrown", "wallcrown"] else "")
		get_tree().root.scaling_3d_scale = _scale
		if shot[2] == "lane":
			_break_lane()
		elif shot[2] == "hullcrown" or shot[2] == "wallcrown":
			pass  # розкриття вже поставив _open
		elif shot[2] == "hull":
			_bv.set_reveal_cells([MatchService.state.units_of(0)[0].pos] as Array[Vector2i], true)
		elif shot[2] == "reveal":
			# Юніти (їхні клітинки) під кронами: крони між ними й камерою стають розчиненими копіями.
			var fc: Vector2i = _forest_near(MatchService.state.units_of(0)[0].pos)
			_bv.set_reveal_cells([fc, fc + Vector2i(1, 0)] as Array[Vector2i], true)
		await get_tree().create_timer(8.0).timeout
		Engine.time_scale = 0.0
		for r: Node in get_tree().root.find_children("Rain", "Node3D", true, false):
			(r as Node3D).visible = false
		if _args().has("--cold"):
			# Свіжий запуск без перемикання MSAA: те, що гра малює одразу; потім — після явного перемикання стану.
			get_tree().root.msaa_3d = Viewport.MSAA_DISABLED
			var diag: PackedStringArray = []
			for e: Array in VegetationLayer._light_shaders:
				diag.append("%s=%d:%s" % [String(e[2]).get_file(), int(e[3]), (e[0] as Shader).code.contains("#define VEG_OPAQUE_CUT")])
			print("FL cold shaders ", " ".join(diag))
			await _shot()
			var cold_img: Image = await _shot()
			_save(cold_img, "%s_msaa0_cold" % tag)
			_msaa = Viewport.MSAA_DISABLED
			_bv.apply_msaa(_msaa)
			_bv._request_probe_capture()
			_state("a2coff")
			await _shot()
			var tog: Image = await _shot()
			_save(tog, "%s_msaa0_toggled" % tag)
			print("FLFRAME %s msaa0 cold_vs_toggled %s" % [tag, _metrics(cold_img, tog)])
			continue
		for m: String in msaas:
			_msaa = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][int(m)]
			get_tree().root.msaa_3d = _msaa
			_bv.apply_msaa(_msaa)
			_bv._request_probe_capture()
			var shots: Dictionary = {}
			for s: String in [ref, cmp, ref + "2"]:
				_state(s.trim_suffix("2"))
				await _shot()
				shots[s] = await _shot()
				_save(shots[s], "%s_msaa%s_%s" % [tag, m, s])
			for pair: Array in [[ref + "2", ref], [cmp, ref]]:
				print("FLFRAME %s msaa%s %s_vs_%s %s" % [tag, m, pair[0], pair[1], _metrics(shots[pair[0]], shots[pair[1]])])
	_state("a2coff")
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
