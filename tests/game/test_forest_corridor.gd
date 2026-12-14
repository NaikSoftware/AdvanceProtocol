extends GutTest
## Просіка ЛЕП у лісі: смуга на землі вздовж прольоту, з якої знято високі дерева, а клітинка лісу при ній лишається
## лісом.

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


## Просіка ЛЕП — смуга на землі завширшки 2 × STRIP тайла вздовж прольоту. Межа тут задана числом, а відстань крони до
## прольоту рахується тут же, не через ForestLayer.
const STRIP: float = 0.75


## Відстань у плані від точки до відрізка a–b.
static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var t: float = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _span_dist(p: Vector2, spans: Array) -> float:
	var d: float = INF
	for w: Array in spans:
		d = minf(d, _seg_dist(p, w[0], w[1]))
	return d


## Ліс без дошки: один проліт уздовж осі x і бібліотека з ялиною та кущем.
func _strip_layer() -> ForestLayer:
	var f := ForestLayer.new()
	f.spans = [[Vector2(0.0, 0.0), Vector2(8.0, 0.0)]]
	f._lib = {"Spruce_A": {"h": 1.2, "half": 0.5}, "Shrub_Hazel": {"h": 0.35, "half": 0.3}}
	return f


func _entry(node: String, p: Vector2, r: float, scale: float = 1.0) -> Dictionary:
	return {"node": node, "pos": p, "r": r, "ground": false, "rgb": Color.WHITE,
			"xf": Transform3D(Basis().scaled(Vector3(scale, scale, scale)), Vector3(p.x, 0.0, p.y))}


## Високе дерево знімається лише тоді, коли край його крони (стовбур мінус радіус) заходить у смугу; дерево за смугою
## лишається цілим, як було, з будь-якого боку прольоту — і за дротом відносно камери, і перед ним, і за кінцем прольоту.
func test_a_tall_tree_is_cleared_only_when_its_crown_edge_enters_the_strip() -> void:
	var f := _strip_layer()
	var out: Array[String] = []
	for p: Vector2 in [Vector2(4.0, 1.24), Vector2(4.0, -1.24), Vector2(4.0, 0.3), Vector2(8.6, 0.8), Vector2(-0.8, -0.9)]:
		if not f._cleared(_entry("Spruce_A", p, 0.5)).is_empty():
			out.append("лишилась %s (край крони за %.3f)" % [p, _span_dist(p, f.spans) - 0.5])
	for p: Vector2 in [Vector2(4.0, 1.26), Vector2(4.0, -1.26), Vector2(4.0, -2.5), Vector2(4.0, 3.0), Vector2(9.0, 0.9)]:
		var e: Dictionary = _entry("Spruce_A", p, 0.5)
		var c: Dictionary = f._cleared(e)
		if c.is_empty():
			out.append("знята %s (край крони за %.3f)" % [p, _span_dist(p, f.spans) - 0.5])
		elif c["xf"] != e["xf"] or c["node"] != e["node"] or float(c["r"]) != 0.5:
			out.append("змінена %s: %s %s" % [p, c["node"], c["xf"]])
	f.free()
	assert_eq(out, [] as Array[String])


## Кільце розширює крону проксі (RING_WIDE): смуга міряє край крони, яку буде видно, а не власної.
func test_the_strip_measures_the_widened_ring_crown() -> void:
	var f := _strip_layer()
	var edge: float = 0.5 * ForestLayer.RING_WIDE
	assert_true(f._cleared(_entry("Spruce_A", Vector2(4.0, edge + STRIP - 0.01), 0.5), ForestLayer.RING_WIDE).is_empty(),
			"розширена крона заходить у смугу")
	assert_false(f._cleared(_entry("Spruce_A", Vector2(4.0, edge + STRIP + 0.01), 0.5), ForestLayer.RING_WIDE).is_empty(),
			"розширена крона за смугою")
	assert_false(f._cleared(_entry("Spruce_A", Vector2(4.0, 0.5 + STRIP + 0.01), 0.5)).is_empty(), "без розширення дерево там лишається")
	f.free()


## Підлісок (до LOW_KEEP) лишається й посеред смуги, і під самим проводом: він тримає клітинку лісом.
func test_low_plants_stay_in_the_strip() -> void:
	var f := _strip_layer()
	for e: Dictionary in [_entry("Shrub_Hazel", Vector2(4.0, 0.0), 0.3), _entry("Spruce_A", Vector2(4.0, 0.1), 0.2, 0.3)]:
		var c: Dictionary = f._cleared(e)
		assert_false(c.is_empty(), "%s лишився" % e["node"])
		if not c.is_empty():
			assert_eq(c["xf"], e["xf"], "%s не змінений" % e["node"])
	f.free()


## На справжніх картах (сезон — як у бою) план дошки й крони кільця — це рівно розкид без проламів, з якого знято високі
## дерева, чий край крони (у кільці — розширеної) заходить у смугу; більше не знято й не змінено нічого. Рослини біля
## паркану меншають ще й за іншим правилом — їх тест не судить.
func test_board_and_ring_lose_exactly_the_tall_trees_in_the_strip(p = use_parameters(["river", "ridge", "crossroads"])) -> void:
	var view: BoardView = _view(p)
	var f: ForestLayer = view.forest()
	var spans: Array = view.props().span_lines()
	assert_gt(spans.size(), 0, "%s: передумова — прольоти є" % p)
	var near_fence := func(e: Dictionary) -> bool:
		return f.fences.any(func(r: Rect2) -> bool: return VegetationLayer._rect_dist(r, e["pos"]) < float(e["r"]) + VegetationLayer.FENCE_CROWN_PAD)
	var tall := func(e: Dictionary) -> bool:
		return not e["ground"] and f._lib.has(e["node"]) and String(e["node"]).get_slice("_", 0) in ForestLayer.TREES \
				and float(f._lib[e["node"]]["h"]) * (e["xf"] as Transform3D).basis.get_scale().y > ForestLayer.LOW_KEEP
	var kept: Dictionary = {}
	for e: Dictionary in f.board_plan:
		kept[[e["node"], e["pos"]]] = e
	var raw: Array[Dictionary] = ForestScatter.plan(f._cells, f._wood_at, {}, f._season, f._seed, f._lib, [],
			Rect2i(f._board.position - Vector2i.ONE, f._board.size + Vector2i(2, 2)))
	var cut: int = 0
	var bad: Array[String] = []
	for e: Dictionary in raw:
		if not f._in_board(e["pos"]) or near_fence.call(e):
			continue
		var gone: bool = tall.call(e) and _span_dist(e["pos"], spans) - float(e["r"]) < STRIP
		var k: Array = [e["node"], e["pos"]]
		if gone:
			cut += 1
			if kept.has(k):
				bad.append("лишилось у смузі: %s %s" % k)
		elif not kept.has(k):
			bad.append("знято поза смугою: %s %s" % k)
		elif kept[k]["xf"] != e["xf"]:
			bad.append("змінено: %s %s" % k)
	# Кільце: крона проксі ширша в RING_WIDE раз.
	var ring: Dictionary = {}
	for c: Dictionary in f._ring_crowns:
		ring[c["pos"]] = true
	for c: Dictionary in f._ring_crowns:
		if _span_dist(c["pos"], spans) - float(c["own_r"]) * ForestLayer.RING_WIDE < STRIP:
			bad.append("крона кільця в смузі: %s %s" % [c["node"], c["pos"]])
	gut.p("%s: знято високих дерев дошки %d" % [p, cut])
	assert_eq(bad, [] as Array[String], p)
	if p != "crossroads":
		assert_gt(cut, 0, "%s: смуга знімає дерева" % p)


## Той самий план — з будь-якого зуму й після проламу, перепланованого й знятого: правило смуги не дивиться на камеру.
## Порядок записів після місцевого переплану інший, тож порівнюються набори.
func test_the_strip_does_not_depend_on_the_camera() -> void:
	var f: ForestLayer = _view("ridge").forest()
	var before: Dictionary = _plan_set(f.board_plan)
	for z: float in [6.0, 20.0]:
		f.set_zoom(z)
		f.set_broken({Vector2i(23, 16): true})
		f.set_broken({})
	f.set_zoom(12.0)
	assert_eq(_plan_set(f.board_plan), before, "план той самий")


static func _plan_set(plan: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for e: Dictionary in plan:
		out[[e["node"], e["pos"]]] = e["xf"]
	return out


## Кожна клітинка стоячого лісу карти (сезон — як у бою) читається лісом і на типовому зумі, і понад DETAIL_ZOOM, де
## підлісок під наметом не малюється: видима рослинність клітинки (листя від FADE_MIN_TOP заввишки) вкриває не менше
## COVER_MIN її площі сумою кругів крон. Судиться остаточний план, який малює шар (`_fadable`, з видимістю вузлів), а не
## розкид до просіки й парканів. Клітинка без високого дерева мусить мати на це причину: вона лежить при смузі просіки
## (ближче за STRIP і найбільший радіус крони від прольоту) — скільки таких на карті, тест фіксує числом.
const COVER_MIN: float = 1.0
const NO_TALL: Dictionary = {"river": 8, "ridge": 7, "crossroads": 0}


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
	var spans: Array = view.props().span_lines()
	var r_max: float = 0.0
	for e: Dictionary in ForestScatter.plan(f._cells, f._wood_at, {}, f._season, f._seed, f._lib):
		if not e["ground"] and String(e["node"]).get_slice("_", 0) in ForestLayer.TREES:
			r_max = maxf(r_max, float(e["r"]))
	# Високе дерево — порода з TREES вище за LOW_KEEP (кущ до 0,5 тайла дерева не заміняє).
	var tall: Dictionary = {}
	for e: Dictionary in f.board_plan:
		if not e["ground"] and String(e["node"]).get_slice("_", 0) in ForestLayer.TREES \
				and float(f._lib[e["node"]]["h"]) * (e["xf"] as Transform3D).basis.get_scale().y > ForestLayer.LOW_KEEP:
			tall[Vector2i(roundi(e["pos"].x), roundi(e["pos"].y))] = true
	var lean: Array[String] = []
	var no_tall: int = 0
	for z: float in [12.0, ForestLayer.DETAIL_ZOOM + 1.0]:
		f.set_zoom(z)
		var cover: Dictionary = {}
		for g: Dictionary in f._fadable:
			if not (g["mmi"] as Node3D).visible:
				continue
			for it: Dictionary in g["list"]:
				if float(it["top"]) < ForestLayer.FADE_MIN_TOP:
					continue
				var c := Vector2i(roundi(it["pos"].x), roundi(it["pos"].y))
				cover[c] = float(cover.get(c, 0.0)) + PI * float(it["r"]) * float(it["r"])
		var thin: Array[String] = []
		for c: Vector2i in standing:
			if float(cover.get(c, 0.0)) < COVER_MIN:
				thin.append("%s %.2f" % [c, cover.get(c, 0.0)])
			elif not tall.has(c) and z == 12.0:
				no_tall += 1
				var d: float = INF
				for w: Array in spans:
					d = minf(d, _square_dist(c, w[0], w[1]))
				if d >= STRIP + r_max:
					lean.append("%s %.2f" % [c, cover[c]])
		f.set_zoom(12.0)
		assert_eq(thin, [] as Array[String], "%s, зум %d: клітинки лісу з рідким видимим покривом" % [p, z])
	gut.p("%s: клітинок лісу без високого дерева %d (найбільший радіус крони %.2f)" % [p, no_tall, r_max])
	assert_eq(lean, [] as Array[String], "%s: клітинки лісу без високого дерева далеко від прольоту" % p)
	assert_eq(no_tall, NO_TALL[p], "%s: клітинок лісу без високого дерева" % p)


## Відстань від квадрата клітинки c до відрізка a–b: 0, якщо відрізок його перетинає, інакше найменша з відстаней від
## кутів квадрата до відрізка й від кінців відрізка до квадрата.
static func _square_dist(c: Vector2i, a: Vector2, b: Vector2) -> float:
	var lo: Vector2 = Vector2(c) - Vector2(0.5, 0.5)
	var hi: Vector2 = Vector2(c) + Vector2(0.5, 0.5)
	var corners: Array[Vector2] = [lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)]
	var d: float = minf(a.distance_to(a.clamp(lo, hi)), b.distance_to(b.clamp(lo, hi)))
	for i in 4:
		if Geometry2D.segment_intersects_segment(a, b, corners[i], corners[(i + 1) % 4]) != null:
			return 0.0
		d = minf(d, _seg_dist(corners[i], a, b))
	return d


## Шапка листяної крони — своя на карті: під сонцем Ridge і Crossroads сильна шапка рябила ліс світлими плямами, під
## хмарами River вона ж дає крону куполом. Вигляд карти ставить її через BoardView на кожен матеріал листяних.
const CAP: Dictionary = {"river": 0.45, "ridge": 0.1, "crossroads": 0.1}
## Тінь у глибині крони: під сонцем Ridge і Crossroads нижні пучки за 0,25 чорніли поруч з освітленими (p10 яскравості
## листя 39 при p90 91), під хмарами River глибока тінь дає крону куполом.
const FLOOR: Dictionary = {"river": 0.12, "ridge": 0.4, "crossroads": 0.4}


func test_each_map_lights_the_broadleaf_top_by_its_look(p = use_parameters(["river", "ridge", "crossroads"])) -> void:
	var look: BattleLook = BattleLook.for_map_path("res://maps/%s.tres" % p)
	assert_eq(look.foliage_cap, CAP[p], p)
	assert_eq(look.foliage_floor, FLOOR[p], p)
	var view: BoardView = _view(p)
	view.set_foliage_light(look.foliage_floor, look.foliage_wrap, look.foliage_cap)
	var f: ForestLayer = view.forest()
	var broad: int = 0
	for n: Node in f.get_children():
		var m := (n as GeometryInstance3D).material_override as ShaderMaterial if n is GeometryInstance3D else null
		if m == null or m.get_shader_parameter("albedo_tex") == null:
			continue
		if (m.get_shader_parameter("albedo_tex") as Texture2D).resource_path.contains("broadleaf"):
			broad += 1
			# Параметр шейдера — float32.
			assert_almost_eq(float(m.get_shader_parameter("cap_gain")), float(CAP[p]), 1e-6, "%s: %s" % [p, n.name])
		assert_almost_eq(float(m.get_shader_parameter("crown_floor")), float(FLOOR[p]), 1e-6, "%s: %s, тінь у глибині" % [p, n.name])
	assert_gt(broad, 0, "%s: передумова — листяні є" % p)
