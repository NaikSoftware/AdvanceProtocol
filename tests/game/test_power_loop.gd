extends GutTest
## ЛЕП без павутини: мережа опор — ліс без циклів (лінії не замикають кільце навколо поля), а дроти не лежать під кронами.

const MAPS: Array[String] = ["river", "crossroads", "ridge"]
var _views: Dictionary = {}


func _props(name: String) -> PropLayer:
	if not _views.has(name):
		var m: MapData = load("res://maps/%s.tres" % name) as MapData
		var view: BoardView = (load("res://game/battle/board_view.tscn") as PackedScene).instantiate()
		add_child(view)
		view.ring_map = m
		view.surface = m.surface
		view.relief_seed = m.name_key.hash()
		# Сезон — як у бою (Ridge — рання осінь, Crossroads — літо), а не типовий пізній.
		view.season = BattleLook.for_map_path(m.resource_path).season
		view.build(m.to_board())
		_views[name] = view
	return (_views[name] as BoardView).props()


func after_all() -> void:
	for v: BoardView in _views.values():
		v.free()
	_views.clear()


func _grid(p: String) -> PowerGrid:
	var g := PowerGrid.new()
	g.plan(_props(p)._placer)
	return g


## Гілка 0.4 кВ не йде назад до магістралі: її вільний кінець ближче за LEAF_CLEAR до траси 10 кВ можливий лише коли
## гілка починається поруч (не далі HOOK_NEAR) — відвід до хати біля траси. Інакше вона обводила б з трасою поле.
func test_branches_do_not_double_back_to_the_trunk(p = use_parameters(MAPS)) -> void:
	var g: PowerGrid = _grid(p)
	var ends: Dictionary = {}
	var trunk: Array = []
	for line: Dictionary in g.lines:
		var pts: Array = line["points"]
		if line["kind"] == &"10kv":
			for k in range(1, pts.size()):
				trunk.append([pts[k - 1], pts[k]])
		else:
			for q: Vector2 in [pts.front(), pts.back()]:
				ends[q] = int(ends.get(q, 0)) + 1
	var near: int = 0
	for line: Dictionary in g.lines:
		if line["kind"] != &"04kv":
			continue
		var pts: Array = line["points"]
		var leaf: Vector2 = pts.back()
		if int(ends[leaf]) > 1 or g.transformers.has(leaf) or trunk.any(func(e: Array) -> bool: return e[0] == leaf or e[1] == leaf):
			continue
		for e: Array in trunk:
			var d: float = Geometry2D.get_closest_point_to_segment(leaf, e[0], e[1]).distance_to(leaf)
			if d < PowerGrid.LEAF_CLEAR:
				near += 1
				assert_lte((pts.front() as Vector2).distance_to(leaf), PowerGrid.HOOK_NEAR, "%s: гілка від %s кінчається %s за %.2f від магістралі, ідучи назад" % [p, pts.front(), leaf, d])
	gut.p("%s: вільних кінців гілок біля траси: %d" % [p, near])
	if near == 0:
		pass_test("%s: гілок з кінцем біля траси нема" % p)


## Скільки хат живить мережа й скільки ТП вона ставить: ці числа не падають, коли гілку перекладено, а не зрізано.
func test_fed_homes_per_map() -> void:
	# Хребет: хати (14, 5.15) і (11, 15.85) стоять біля кутів магістралі (13.5, 6.5) і (11.5, 14.5) — ТП на кожному, відвід
	# прямо з її стовпа, гілок 0.4 кВ нема (див. test_lone_home_by_the_trunk_is_dropped_from_the_corner); хата кільця
	# живиться від своєї гілки.
	var want: Dictionary = {"river": [7, 0, 5], "crossroads": [10, 4, 4], "ridge": [3, 0, 3]}
	for p: String in want:
		var g: PowerGrid = _grid(p)
		assert_eq([g.fed.size(), g.skipped.size(), g.transformers.size()], want[p], "%s: живлені хати, пропущені, ТП" % p)


## Крони дерев (вищих за LOW_KEEP) дошки й кільця лежать на екрані поза дротом: тіло крони й дріт на висоті опори
## проєктуються вздовж погляду, і зазор між ними не менший за CROWN_MARGIN. Низький підлісок під дротом лишається.
func test_no_tree_crown_under_a_power_line_on_screen(p = use_parameters(MAPS)) -> void:
	_props(p)
	var view: BoardView = _views[p]
	var spans: Array = view.props().span_lines()
	var f: ForestLayer = view.forest()
	var items: Array[Dictionary] = []
	for e: Dictionary in f.board_plan:
		var species: String = str(e["node"]).get_slice("_", 0)
		if e["ground"] or not f._lib.has(e["node"]) or not species in ForestLayer.TREES:
			continue
		var top: float = float(f._lib[e["node"]]["h"]) * e["xf"].basis.get_scale().y
		if top > ForestLayer.LOW_KEEP:
			items.append({"pos": e["pos"], "r": e["r"], "top": top, "node": e["node"]})
	for e: Dictionary in f._ring_crowns:
		items.append({"pos": e["pos"], "r": e["r"], "top": e["top"], "node": e["node"]})
	assert_gt(items.size(), 0, "%s: передумова — крони є" % p)
	for it: Dictionary in items:
		var gap: float = ForestLayer.screen_gap(it["pos"], it["top"], it["r"], spans, it["node"])
		assert_gte(gap, ForestLayer.CROWN_MARGIN - 1e-4, "%s: %s (h=%.2f) %s на екрані за %.2f від дроту" % [p, it["node"], it["top"], it["pos"], gap])


## Підлісок під проводом лишається: просіка не знімає низьких кущів і живоплоту — вони тримають клітину лісом. Скільки
## рослин лишилось у лісовій клітині під прольотом (на екрані тут видно, що ліс не лисіє), тест лише друкує.
func test_low_undergrowth_stays_under_the_wires(p = use_parameters(MAPS)) -> void:
	_props(p)
	var view: BoardView = _views[p]
	var spans: Array = view.props().span_lines()
	var f: ForestLayer = view.forest()
	var low_under: int = 0
	var bare: Array[Vector2i] = []
	var count: Dictionary = {}
	for e: Dictionary in f.board_plan:
		if e["ground"] or not f._lib.has(e["node"]):
			continue
		var c := Vector2i(roundi(e["pos"].x), roundi(e["pos"].y))
		count[c] = int(count.get(c, 0)) + 1
		var top: float = float(f._lib[e["node"]]["h"]) * e["xf"].basis.get_scale().y
		if top <= ForestLayer.LOW_KEEP and ForestLayer.screen_gap(e["pos"], top, e["r"], spans, e["node"]) < 0.0:
			low_under += 1
	for c: Vector2i in f._cells:
		if f._in_board(Vector2(c)) and int(count.get(c, 0)) < 3 and f._ground_gap(Vector2(c)) < 1.5:
			bare.append(c)
	gut.p("%s: низького підліску на дроті %d; лісових клітин під прольотом майже без рослин: %s" % [p, low_under, bare])
	if p == "river":
		var tall: Dictionary = {}
		for e: Dictionary in f.board_plan:
			var species: String = str(e["node"]).get_slice("_", 0)
			if not e["ground"] and f._lib.has(e["node"]) and species in ForestLayer.TREES and float(f._lib[e["node"]]["h"]) * e["xf"].basis.get_scale().y > ForestLayer.LOW_KEEP:
				var c := Vector2i(roundi(e["pos"].x), roundi(e["pos"].y))
				tall[c] = int(tall.get(c, 0)) + 1
		gut.p("river, лісосмуга x=13: рослин (13,0) %d, (13,1) %d, (13,2) %d; високих дерев (13,0) %d, (13,1) %d, (13,2) %d" % [count.get(Vector2i(13, 0), 0), count.get(Vector2i(13, 1), 0), count.get(Vector2i(13, 2), 0), tall.get(Vector2i(13, 0), 0), tall.get(Vector2i(13, 1), 0), tall.get(Vector2i(13, 2), 0)])
	assert_eq(bare, [] as Array[Vector2i], "%s: лісові клітини під прольотом без рослин" % p)
	if p != "crossroads":
		assert_gt(low_under, 0, "%s: низький підлісок під дротом лишається" % p)


## Група дерев Ріки біля (17, 1) стоїть за дротом (13.9, 3.51)–(20.51, 3.51) на 2.5 тайла вглиб, але на екрані дріт
## на висоті опори лягає їй на крони: камера гри зсуває точку на K тайлів вглиб (ForestLayer.view_k) на кожен тайл висоти. Такого
## дерева в плані немає, а штучне — лягає на дріт.
func test_tree_behind_the_wire_lies_on_it_on_screen() -> void:
	var wire: Array = [[Vector2(13.9, 3.51), Vector2(20.51, 3.51)]]
	assert_lt(ForestLayer.screen_gap(Vector2(17.0, 1.0), 1.4, 0.5, wire, "Spruce_B"), ForestLayer.CROWN_MARGIN, "крона 1.4 тайла за дротом на екрані лежить на ньому")
	# За 5 тайлів перед дротом (17, 8.5) крона на зумі 6 угорі кадру ще лягає на низ стовпа (13.9, 3.51); за 6,5 — ні.
	assert_gt(ForestLayer.screen_gap(Vector2(17.0, 10.0), 1.4, 0.5, wire, "Spruce_B"), ForestLayer.CROWN_MARGIN, "а далеко перед дротом (ближче до камери) — ні")
	_props("river")
	var f: ForestLayer = (_views["river"] as BoardView).forest()
	for e: Dictionary in f.board_plan:
		var h: float = float(f._lib[e["node"]]["h"]) * e["xf"].basis.get_scale().y if f._lib.has(e["node"]) else 0.0
		# Ялини групи, на чиї крони лягали три дроти.
		for at: Vector2 in [Vector2(16.8126, 1.02538), Vector2(17.00087, 1.391728), Vector2(17.43409, 1.265139)]:
			if h > 1.0 and (e["pos"] as Vector2).distance_to(at) < 0.05:
				fail_test("дерево %s %s за дротом лишилось" % [e["node"], e["pos"]])
				return
	pass_test("ok")


## Береза Ріки (20.35, 1.68) біля дроту у пізню осінь стоїть без листя: це одне ціле дерево з однієї сітки (стовбур і крона — один
## екземпляр), просіка знімає рослину цілою, а не крону окремо від стовбура. Тож білий стовбур без крони — голе дерево.
func test_plants_are_culled_whole() -> void:
	_props("river")
	var f: ForestLayer = (_views["river"] as BoardView).forest()
	assert_eq(f._season, "late", "Ріка — пізня осінь: береза гола")
	for name: String in ["Birch_A", "Birch_B", "Birch_R", "Spruce_A", "Spruce_B", "Pine_A"]:
		assert_eq((f._mesh[name] as Mesh).get_surface_count(), 1, "%s: стовбур і крона — одна поверхня" % name)
	var kept: bool = false
	for e: Dictionary in f.board_plan:
		if e["node"] == "Birch_A" and (e["pos"] as Vector2).distance_to(Vector2(20.354836, 1.6815603)) < 0.01:
			kept = true
	assert_true(kept, "береза (20.35, 1.68) лишилась цілою: на дроті її крони нема")



## Опора теж не стоїть у кроні: крона впритул до опори лягає на неї на екрані, далека — ні.
func test_crown_beside_a_pole_lies_on_it() -> void:
	var span: Array = [[Vector2(0.0, 0.0), Vector2(5.0, 0.0)]]
	assert_lt(ForestLayer.screen_gap(Vector2(0.3, -1.2), 1.2, 0.5, span, "Birch_A"), ForestLayer.CROWN_MARGIN, "крона впритул до опори")
	assert_gt(ForestLayer.screen_gap(Vector2(0.3, 4.0), 1.2, 0.5, span, "Birch_A"), ForestLayer.CROWN_MARGIN, "а на камерному боці далеко — ні")


## Проєкція просіки береться з рига, а не з руки: на верху кадру тайл висоти зсуває точку вглиб сильніше, ніж у центрі, і
## тим сильніше, чим ближчий зум; вглиб на екрані тайл коротший за тайл вшир. Центр кадру збігається з ортографічним cot(нахил).
func test_view_projection_follows_the_rig() -> void:
	var near: float = IsoCameraRig.MIN_ZOOM
	var centre: Vector2 = ForestLayer.view_k(near, 0.0)
	var pitch: float = deg_to_rad(IsoCameraRig.PITCH_NEAR_DEG)
	assert_almost_eq(centre.y, sin(pitch), 0.01, "у центрі кадру тайл вглиб — sin(нахил)")
	assert_almost_eq(centre.x, 1.0 / tan(pitch), 0.01, "у центрі кадру K = ctg(нахил)")
	assert_gt(ForestLayer.view_k(near, 1.0).x, centre.x, "угорі кадру K більший")
	assert_gt(ForestLayer.view_k(near, 0.9).x, ForestLayer.view_k(IsoCameraRig.MAX_ZOOM, 0.9).x, "на ближчому зумі K більший")
	assert_eq(ForestLayer.VIEW_ZOOMS.back(), IsoCameraRig.MAX_ZOOM, "просіка дивиться й з найдальшого зуму гри")


## Дерева й високі кущі лугів і дворів (VegetationLayer) теж не лежать кроною під дротом на екрані: як і в лісі, зазор між тілом
## крони й дротом на висоті опори, спроєктованими вздовж погляду, не менший за CROWN_MARGIN. Низьке (до LOW_KEEP) лишається.
func test_vegetation_crowns_are_off_the_wires_on_screen(p = use_parameters(MAPS)) -> void:
	_props(p)
	var view: BoardView = _views[p]
	var spans: Array = view.props().span_lines()
	var bad: Array = []
	var trees: int = 0
	for pl: Dictionary in view.vegetation().placements:
		if pl["kind"] == "reed":
			continue
		var crown: float = VegetationLayer.crown_of(pl["node"]) * VegetationLayer.SCALE_MAX
		var top: float = VegetationLayer.CROWN_H_K * crown
		if top <= ForestLayer.LOW_KEEP:
			continue
		trees += 1
		var q := Vector2(pl["pos"].x, pl["pos"].z)
		var gap: float = ForestLayer.screen_gap(q, top, crown, spans, "Birch_A")
		if gap < ForestLayer.CROWN_MARGIN - 1e-4:
			bad.append([pl["node"], q, snappedf(gap, 0.01)])
	gut.p("%s: високих рослин %d, на дроті %d" % [p, trees, bad.size()])
	assert_eq(bad, [], "%s: крона рослини на дроті" % p)


## Проліти йдуть лише вздовж осей карти (на екрані вони діагональні через поворот камери на 45°); по діагоналі — тільки відводи до хат.
func test_spans_run_on_map_axes(p = use_parameters(MAPS)) -> void:
	for s: Array in _props(p).span_lines():
		var d: Vector2 = (s[1] as Vector2) - (s[0] as Vector2)
		assert_true(absf(d.x) < 0.02 or absf(d.y) < 0.02, "%s: проліт %s не вздовж осі" % [p, s])


## Хати Хребта (14, 5.15) і (11, 15.85) біля кутів магістралі живляться кожна одним коротким відводом із ТП на куті, а не
## гілкою 0.4 кВ, що з трасою замикала б навколо поля майже прямокутник; шафа ТП на куті стоїть уздовж прольоту.
func test_lone_home_by_the_trunk_is_dropped_from_the_corner() -> void:
	var g: PowerGrid = _grid("ridge")
	var props: PropLayer = _props("ridge")
	# [кут, хата, смуга, де гілки 0.4 кВ нема: x0, x1 і рядок y0 — на північ (−1) чи на південь (+1) від нього]; південна смуга —
	# дзеркало північної на 180°.
	for pair: Array in [[Vector2(13.5, 6.5), Vector2(14.0, 5.15), 9.0, 15.0, 6.0, -1.0], [Vector2(11.5, 14.5), Vector2(11.0, 15.85), 10.0, 16.0, 15.0, 1.0]]:
		var corner: Vector2 = pair[0]
		var home: Vector2 = pair[1]
		var band := func(q: Vector2) -> bool: return (q.y - float(pair[4])) * float(pair[5]) > 0.0 and q.x > float(pair[2]) and q.x < float(pair[3])
		assert_true(g.transformers.has(corner), "ТП на куті магістралі %s" % corner)
		assert_true(g.fed.has(home), "хата %s живиться" % home)
		assert_eq(g.lines.filter(func(l: Dictionary) -> bool: return l["kind"] == &"04kv" and (l["points"] as Array).any(band)).size(), 0, "гілки 0.4 кВ біля хати %s нема" % home)
		var drops: int = 0
		for d: Array in props._drops:
			if ((props._instances[d[0]]["transform"] as Transform3D).origin as Vector3).distance_to(Vector3(corner.x, 0.0, corner.y)) < 0.1:
				drops += 1
				assert_lt(Vector2(d[1].x, d[1].z).distance_to(corner), 1.5, "відвід короткий")
		assert_eq(drops, 1, "один відвід від стовпа на куті %s" % corner)
