extends GutTest
## Просіка ЛЕП у лісі: на справжніх картах жодне дерево не стоїть стовбуром ближче за TRUNK_CLEAR
## до прольоту, а клітинка лісу під прольотом лишається лісом.

const WireClearance = preload("res://tests/game/test_wire_clearance.gd")

var _views: Dictionary = {}


func _view(map: String) -> BoardView:
	if not _views.has(map):
		var m: MapData = load("res://maps/%s.tres" % map) as MapData
		var view: BoardView = (load("res://game/battle/board_view.tscn") as PackedScene).instantiate()
		add_child(view)
		view.ring_map = m
		view.surface = m.surface
		view.relief_seed = m.name_key.hash()
		# Сезон — як у бою (Ridge — рання осінь, Crossroads — літо), а не типовий пізній.
		view.season = BattleLook.for_map_path(m.resource_path).season
		view.build(m.to_board())
		_views[map] = view
	return _views[map]


func after_all() -> void:
	for v: BoardView in _views.values():
		v.free()
	_views.clear()


func _is_crown(f: ForestLayer, e: Dictionary) -> bool:
	var node: String = e["node"]
	if e["ground"] or not f._lib.has(node) or not node.get_slice("_", 0) in ForestLayer.TREES:
		return false
	return float(f._lib[node]["h"]) * e["xf"].basis.get_scale().y >= ForestLayer.UNDER_TOP


func test_no_crown_over_spans(p = use_parameters(["river", "ridge", "crossroads"])) -> void:
	var view: BoardView = _view(p)
	var f: ForestLayer = view.forest()
	var spans: Array = view.props().span_lines()
	var board: Board = (load("res://maps/%s.tres" % p) as MapData).to_board()
	# Клітинки лісу, чий центр лежить не далі за 1,5 тайла від прольоту: туди просіка заходить.
	var crossed: Dictionary = {}
	for w: Array in spans:
		for y in board.height:
			for x in board.width:
				var c := Vector2i(x, y)
				if board.kind_at(c) == Terrain.Kind.FOREST and Vector2(c).distance_to(Geometry2D.get_closest_point_to_segment(Vector2(c), w[0], w[1])) < 1.5:
					crossed[c] = true
	if p != "crossroads":
		assert_gt(crossed.size(), 0, "%s: проліт перетинає ліс" % p)
	var bad: int = 0
	for e: Dictionary in f.board_plan:
		if not _is_crown(f, e):
			continue
		for w: Array in spans:
			var q: Vector2 = Geometry2D.get_closest_point_to_segment(e["pos"], w[0], w[1])
			if q.distance_to(e["pos"]) < ForestLayer.TRUNK_CLEAR:
				bad += 1
				break
	assert_eq(bad, 0, "%s: крон у просіці" % p)
	for c: Vector2i in crossed:
		var left: int = 0
		for e: Dictionary in f.board_plan:
			if not e["ground"] and Vector2i(roundi(e["pos"].x), roundi(e["pos"].y)) == c:
				left += 1
		assert_gt(left, 0, "%s: клітинка лісу %s під прольотом спорожніла" % [p, c])


## Дерево поза самою просікою, чия висока крона на екрані лягає на дріт, нижчає, а не стає кущем: інакше просіка
## на екрані розросталась на весь гай (Ridge: 32 дерева, зокрема половина південно-західного гаю, ставали кущами).
func test_a_tree_beside_the_corridor_is_lowered_not_replaced(p = use_parameters(["river", "ridge"])) -> void:
	var view: BoardView = _view(p)
	var f: ForestLayer = view.forest()
	var raw: Array[Dictionary] = ForestScatter.plan(f._cells, f._wood_at, f._broken, f._season, f._seed, f._lib, [],
			Rect2i(f._board.position - Vector2i.ONE, f._board.size + Vector2i(2, 2)))
	var lowered: int = 0
	for e: Dictionary in raw:
		var node: String = e["node"]
		if e["ground"] or not node.get_slice("_", 0) in ForestLayer.TREES or not f._lib.has(node):
			continue
		var pos: Vector2 = e["pos"]
		var top: float = float(f._lib[node]["h"]) * (e["xf"] as Transform3D).basis.get_scale().y
		if top <= ForestLayer.LOW_KEEP or f._ground_gap(pos) < ForestLayer.TRUNK_CLEAR:
			continue
		if ForestLayer.screen_gap(pos, top, float(e["r"]), f.spans, node) >= ForestLayer.CROWN_MARGIN:
			continue
		# Найвищий із кроків зниження, на якому крона вже не лягає на дріт: дерево нижчає рівно настільки, а не до межі.
		var want: float = -1.0
		for k: float in [0.85, 0.7, ForestLayer.WIRE_LOW_MIN]:
			if ForestLayer.screen_gap(pos, top * k, float(e["r"]) * k, f.spans, node) >= ForestLayer.CROWN_MARGIN:
				want = k
				break
		if want < 0.0:
			continue
		if f.fences.any(func(r: Rect2) -> bool: return VegetationLayer._rect_dist(r, pos) < float(e["r"]) + VegetationLayer.FENCE_CROWN_PAD):
			continue  # біля паркану рослина меншає ще й за іншим правилом
		var c: Dictionary = f._cleared(e)
		assert_eq(c["node"], node, "%s: дерево в %s стало %s" % [p, pos, c["node"]])
		var s: float = (c["xf"] as Transform3D).basis.get_scale().y / (e["xf"] as Transform3D).basis.get_scale().y
		assert_almost_eq(s, want, 1e-4, "%s: дерево в %s нижчає до %.2f" % [p, pos, want])
		var ctop: float = float(f._lib[node]["h"]) * (c["xf"] as Transform3D).basis.get_scale().y
		# Зазор — незалежною проєкцією камери (test_wire_clearance), а не тією, якою його рахує просіка.
		var g: float = WireClearance.camera_gap(pos, WireClearance._foot(node, ctop), ctop, float(c["r"]), f.spans)
		assert_gte(g, ForestLayer.CROWN_MARGIN - 0.03, "%s: нижче дерево в %s ще лягає на дріт" % [p, pos])
		lowered += 1
	assert_gt(lowered, 0, "%s: біля просіки є дерева, яким досить стати нижчими" % p)


## Кущ на місці дерева під проводом ширший за звичайний лише вшир: і в плані, і в картках, що його малюють. Картка
## розгортається до камери в шейдері на UV2 · (масштаб вшир, масштаб картки вгору) — у злитій сітці з таблиці батча
## (текстель 1: R і G), у розчиненій копії — уже в UV2 вершин. Якби картка бралась на масштаб вшир обома осями, кущ на
## екрані був би на ~0,15 тайла вищим.
func test_wire_shrub_is_wider_not_taller() -> void:
	var view: BoardView = _view("ridge")
	var f: ForestLayer = view.forest()
	var wide: float = ForestLayer.WIRE_SHRUB_R / ForestLayer.SHRUB_R
	var shrubs: Array[Vector2] = []
	for e: Dictionary in f.board_plan:
		if String(e["node"]).begins_with("Shrub_") and is_equal_approx(float(e["r"]), ForestLayer.WIRE_SHRUB_R):
			var b: Basis = e["xf"].basis
			assert_almost_eq(b.get_scale().x, wide, 1e-4)
			assert_almost_eq(b.get_scale().y, 1.0, 1e-4)
			assert_almost_eq(b.get_scale().z, wide, 1e-4)
			shrubs.append(e["pos"])
	assert_gt(shrubs.size(), 0, "на Ridge є кущі під проводом")
	# Злита сітка: масштаб картки вшир і вгору в таблиці батча.
	var seen: int = 0
	for g: Dictionary in f._fadable:
		var list: Array = g["list"]
		for i in list.size():
			if not shrubs.has(list[i]["pos"]):
				continue
			var batch: FoliageBatch = g["batch"]
			var t: Vector2i = batch._at(int(g["first"]) + i, 1)
			var px: Color = batch.image.get_pixelv(t)
			assert_almost_eq(px.r, wide, 1e-4, "картка вшир")
			assert_almost_eq(px.g, 1.0, 1e-4, "картка вгору — масштаб куща вгору")
			seen += 1
	assert_eq(seen, shrubs.size(), "кожен кущ під проводом — у злитій сітці")
	var code: String = ForestLayer.batch_code("mobile")
	assert_true(code.contains("v.xy += UV2 * vec2(s, s_v);"), "шейдер розгортає картку двома масштабами")
	assert_true(code.contains("float s_v = batch_card_v;"), "масштаб картки вгору — з таблиці батча")
	# Розчинена копія: UV2 вершин уже помножено на масштаб вшир і вгору окремо.
	var it: Dictionary = {}
	for g: Dictionary in f._fadable:
		for x: Dictionary in g["list"]:
			if x["pos"] == shrubs[0]:
				it = {"mesh": g["mesh"], "xf": x["xf"], "rgb": x["rgb"], "alpha": 0.35, "card_v": x.get("card_v", -1.0)}
	assert_false(it.is_empty())
	var src: PackedVector2Array = (it["mesh"] as Mesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	var got: PackedVector2Array = f._fade_mesh([it]).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	for i in src.size():
		assert_almost_eq(got[i], src[i] * Vector2(wide, 1.0), Vector2(1e-4, 1e-4), "розчинена картка %d" % i)


## Кожна клітинка стоячого лісу карти (сезон — як у бою) читається лісом і на типовому зумі, і понад DETAIL_ZOOM, де
## підлісок під наметом не малюється: видима рослинність клітинки (листя від FADE_MIN_TOP заввишки) вкриває не менше
## COVER_MIN її площі сумою кругів крон. Судиться остаточний план, який малює шар (`_fadable`, з видимістю вузлів), а не
## розкид до просіки й парканів. Клітинка без високого дерева мусить мати на це причину: високе дерево в її середині
## лягло б на дріт (правило просіки).
const COVER_MIN: float = 1.0


func test_every_standing_forest_cell_reads_as_forest(p = use_parameters(["river", "ridge", "crossroads"])) -> void:
	var view: BoardView = _view(p)
	var f: ForestLayer = view.forest()
	var board: Board = (load("res://maps/%s.tres" % p) as MapData).to_board()
	var standing: Array[Vector2i] = []
	for y in board.height:
		for x in board.width:
			if board.kind_at(Vector2i(x, y)) == Terrain.Kind.FOREST:
				standing.append(Vector2i(x, y))
	assert_gt(standing.size(), 0, "%s: передумова — ліс є" % p)
	var lean: Array[String] = []
	for z: float in [12.0, ForestLayer.DETAIL_ZOOM + 1.0]:
		f.set_zoom(z)
		var cover: Dictionary = {}
		var tall: Dictionary = {}
		for g: Dictionary in f._fadable:
			if not (g["mmi"] as Node3D).visible:
				continue
			for it: Dictionary in g["list"]:
				if float(it["top"]) < ForestLayer.FADE_MIN_TOP:
					continue
				var c := Vector2i(roundi(it["pos"].x), roundi(it["pos"].y))
				cover[c] = float(cover.get(c, 0.0)) + PI * float(it["r"]) * float(it["r"])
				if float(it["top"]) > ForestLayer.LOW_KEEP:
					tall[c] = true
		var thin: Array[String] = []
		for c: Vector2i in standing:
			if float(cover.get(c, 0.0)) < COVER_MIN:
				thin.append("%s %.2f" % [c, cover.get(c, 0.0)])
			elif not tall.has(c) and z == 12.0:
				# Ялина 1,2 тайла (r 0,5) у середині клітинки: просіка її б не лишила.
				if ForestLayer.screen_gap(Vector2(c), 1.2, 0.5, f.spans, "Spruce_A") >= ForestLayer.CROWN_MARGIN:
					lean.append("%s %.2f" % [c, cover[c]])
		f.set_zoom(12.0)
		assert_eq(thin, [] as Array[String], "%s, зум %d: клітинки лісу з рідким видимим покривом" % [p, z])
	assert_eq(lean, [] as Array[String], "%s: клітинки лісу без високого дерева далеко від дроту" % p)
