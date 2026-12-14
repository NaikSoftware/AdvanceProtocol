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
	# Кільце: крона проксі ширша в RING_WIDE раз. Очікувані крони — з розкиду кільця тим самим відбором (висота намету,
	# проріджування далекого кільця RING_KEEP, сітка форми є), мінус ті, чия розширена крона заходить у смугу; порівнюються
	# в обидва боки, тож зайве знята крона кільця так само помилка, як і лишена в смузі.
	var want: Dictionary = {}
	var by_fence: Dictionary = {}
	for e: Dictionary in f._ring_plan():
		var pos: Vector2 = e["pos"]
		var node: String = e["node"]
		if f._in_board(pos) or e["ground"] or not f._lib.has(node):
			continue
		if near_fence.call(e):
			by_fence[pos] = true
			continue
		var species: String = node.get_slice("_", 0)
		if not species in ForestLayer.TREES or float(f._lib[node]["h"]) * (e["xf"] as Transform3D).basis.get_scale().y < ForestLayer.UNDER_TOP:
			continue
		var d: float = f._board_distance(pos)
		var key: String = species + "_A_Shadow"
		if species in ForestLayer.BROADLEAF and d <= ForestLayer.RING_DETAIL and node in ForestLayer.FORMS and f._season != "late":
			key = node
		elif d > ForestLayer.RING_NEAR and hash(pos) % ForestLayer.RING_KEEP != 0:
			continue
		if not f._mesh.has(key) or _span_dist(pos, spans) - float(e["r"]) * ForestLayer.RING_WIDE < STRIP:
			continue
		want[pos] = true
	var got: Dictionary = {}
	for c: Dictionary in f._ring_crowns:
		if not by_fence.has(c["pos"]):
			got[c["pos"]] = true
	for pos: Vector2 in want:
		if not got.has(pos):
			bad.append("крону кільця знято поза смугою: %s" % pos)
	for pos: Vector2 in got:
		if not want.has(pos):
			bad.append("крона кільця лишилась у смузі чи зайва: %s" % pos)
	assert_gt(want.size(), 0, "%s: передумова — крони кільця є" % p)
	gut.p("%s: знято високих дерев дошки %d" % [p, cut])
	assert_eq(bad, [] as Array[String], p)
	if p != "crossroads":
		assert_gt(cut, 0, "%s: смуга знімає дерева" % p)


## Той самий план дошки й крони кільця — з будь-якого зуму, після повної перебудови на ньому й після проламу,
## перепланованого й знятого: правило смуги не дивиться на камеру. Порівнюється після кожного кроку: зайве знята на
## зумі 6 крона, повернена перебудовою на зумі 20, інакше не помітна. Порядок записів після місцевого переплану
## інший, тож порівнюються набори.
func test_the_strip_does_not_depend_on_the_camera() -> void:
	var f: ForestLayer = _view("ridge").forest()
	var before: Dictionary = _plan_set(f.board_plan)
	var ring: Dictionary = _plan_set(f._ring_crowns)
	for z: float in [6.0, 20.0]:
		f.set_zoom(z)
		f._build_ring()
		f._rebuild_board()
		assert_eq(_set_diff(_plan_set(f.board_plan), before), [] as Array[String], "зум %d, повна перебудова: план той самий" % z)
		assert_eq(_set_diff(_plan_set(f._ring_crowns), ring), [] as Array[String], "зум %d: крони кільця ті самі" % z)
		f.set_broken({Vector2i(23, 16): true})
		f.set_broken({})
		assert_eq(_set_diff(_plan_set(f.board_plan), before), [] as Array[String], "зум %d, пролам і назад: план той самий" % z)
	f.set_zoom(12.0)


## Різниця двох наборів _plan_set: зайві, відсутні й зміщені записи (до п'яти кожного роду).
static func _set_diff(got: Dictionary, want: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for k: Array in want:
		if not got.has(k):
			out.append("нема %s %s" % k)
		elif not (got[k] as Transform3D).is_equal_approx(want[k]):
			out.append("зміщено %s %s" % k)
	for k: Array in got:
		if not want.has(k):
			out.append("зайве %s %s" % k)
	return out.slice(0, 15)


## Висота постановки не входить: крони кільця стоять на рельєфі (TerrainHeight.active), а інші карти цього скрипту
## його підміняють — висота залежала б від порядку тестів, а не від камери.
static func _plan_set(plan: Array[Dictionary]) -> Dictionary:
	var out: Dictionary = {}
	for e: Dictionary in plan:
		var xf: Transform3D = e["xf"]
		out[[e["node"], e["pos"]]] = Transform3D(xf.basis, Vector3(xf.origin.x, 0.0, xf.origin.z))
	return out


## Густота лісу на кожній клітинці стоячого лісу карти (сезон — як у бою), і на типовому зумі, і понад DETAIL_ZOOM, де
## підлісок під наметом не малюється: сума кругів крон видимої рослинності клітинки (листя від FADE_MIN_TOP заввишки) —
## не менше COVER_MIN її площі. Це замінник покриву, а не покрив: круги, що налягають один на одного чи виходять за
## клітинку, лічаться повністю, тож кущі, збиті в один її край, теж пройдуть. Що клітинка читається лісом на екрані,
## судять кадри. Судиться остаточний план, який малює шар (`_fadable`, з видимістю вузлів), а не розкид до просіки й
## парканів. Клітинка без високого дерева в плані дошки (`board_plan`) мусить мати на це причину: вона лежить при смузі
## просіки (ближче за STRIP і найбільший радіус крони від прольоту) — скільки таких на карті, тест фіксує числом.
const COVER_MIN: float = 1.0
const NO_TALL: Dictionary = {"river": 8, "ridge": 7, "crossroads": 0}


func test_every_standing_forest_cell_has_canopy_density(p = use_parameters(["river", "ridge", "crossroads"])) -> void:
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


## Масштаб дерева доходить до його карток однаково і в злитій сітці, і в розчиненій копії: картка розгортається до
## камери на UV2 · масштаб, у злитій сітці — з таблиці батча (текстель 1, R), у розчиненій копії — уже в UV2 вершин.
## Інакше крона змінювала б розмір, щойно над юнітом розчиняється, чи збігалась би в точку, якби шейдер узяв масштаб
## не з того каналу. Звичайне дерево з масштабом вшир не 1, щоб множник було видно.
func test_tree_scale_reaches_its_cards_in_the_batch_and_the_fade_copy() -> void:
	var f: ForestLayer = _view("ridge").forest()
	var pick: Dictionary = {}
	for g: Dictionary in f._fadable:
		var src: PackedVector2Array = (g["mesh"] as Mesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
		if src.is_empty() or Array(src).all(func(u: Vector2) -> bool: return u == Vector2.ZERO):
			continue
		var list: Array = g["list"]
		for i in list.size():
			var s: float = (list[i]["xf"] as Transform3D).basis.x.length()
			if float(list[i]["top"]) >= ForestLayer.UNDER_TOP and absf(s - 1.0) > 0.1:
				pick = {"g": g, "i": i, "s": s}
				break
		if not pick.is_empty():
			break
	assert_false(pick.is_empty(), "передумова: на Ridge є дерево намету з масштабом не 1")
	if pick.is_empty():
		return
	var g: Dictionary = pick["g"]
	var it: Dictionary = (g["list"] as Array)[pick["i"]]
	var s: float = pick["s"]
	var batch: FoliageBatch = g["batch"]
	var t: Vector2i = batch._at(int(g["first"]) + int(pick["i"]), 1)
	assert_almost_eq(batch.image.get_pixelv(t).r, s, 1e-4, "злита сітка: масштаб картки в таблиці")
	# Сама злита сітка: вершини цього екземпляра (CUSTOM0 = його номер) несуть UV2 форми без масштабу — масштаб додає
	# шейдер з таблиці. UV2, уже помножений у сітці, шейдер помножив би ще раз.
	var id: int = int(g["first"]) + int(pick["i"])
	var merged: Array = ((g["mmi"] as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)
	var ids: Variant = merged[Mesh.ARRAY_CUSTOM0]
	if ids is PackedByteArray:
		ids = (ids as PackedByteArray).to_float32_array()
	var merged_uv2: PackedVector2Array = merged[Mesh.ARRAY_TEX_UV2]
	var mine := PackedVector2Array()
	for k in (ids as PackedFloat32Array).size():
		if roundi((ids as PackedFloat32Array)[k]) == id:
			mine.append(merged_uv2[k])
	var form_uv2: PackedVector2Array = (g["mesh"] as Mesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	assert_eq(mine.size(), form_uv2.size(), "злита сітка: усі вершини екземпляра")
	var bad: int = 0
	for k in mine.size():
		if not mine[k].is_equal_approx(form_uv2[k]):
			bad += 1
	assert_eq(bad, 0, "злита сітка: UV2 форми без масштабу")
	var code: String = ForestLayer.batch_code("mobile")
	assert_true(code.contains("float s = batch_scale;"), "шейдер бере масштаб картки з таблиці")
	assert_true(code.contains("v.xy += UV2 * s;"), "картка розгортається на UV2 · масштаб")
	var src: PackedVector2Array = (g["mesh"] as Mesh).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	var got: PackedVector2Array = f._fade_mesh([{"mesh": g["mesh"], "xf": it["xf"], "rgb": it["rgb"], "alpha": 0.35}]).surface_get_arrays(0)[Mesh.ARRAY_TEX_UV2]
	assert_eq(got.size(), src.size(), "розчинена копія — ті самі вершини")
	var off: int = 0
	for i in src.size():
		if not got[i].is_equal_approx(src[i] * s):
			off += 1
	assert_eq(off, 0, "розчинена копія: UV2 вершин помножено на масштаб")


## Група батча з мешем форми `node` і екземпляр у ній, що задовольняє `ok`; порожній словник — нема.
func _pick_in(f: ForestLayer, node: String, ok: Callable = func(_it: Dictionary) -> bool: return true) -> Dictionary:
	for g: Dictionary in f._fadable:
		if g["mesh"] != f._mesh.get(node):
			continue
		var list: Array = g["list"]
		for i in list.size():
			if ok.call(list[i]):
				return {"g": g, "i": i, "it": list[i]}
	return {}


## Тон кори в таблиці батча (текстель 1, GBA) і прапорець голої крони (текстель 2, A) екземпляра з `_pick_in`.
func _texels(pick: Dictionary) -> Array[Color]:
	var g: Dictionary = pick["g"]
	var batch: FoliageBatch = g["batch"]
	var id: int = int(g["first"]) + int(pick["i"])
	return [batch.image.get_pixelv(batch._at(id, 0)), batch.image.get_pixelv(batch._at(id, 1)), batch.image.get_pixelv(batch._at(id, 2))]


## Бурий тон голої крони пізньої осені (LATE_BARE_CROWN) — лише для карток, кора лишається нейтральною: на River z6
## стовбури голих беріз інакше лягали лососево-рудими смугами. Нейтральна кора — яскравість тону (G) без відтінку, і в
## злитій сітці (таблиця батча), і в розчиненій копії (CUSTOM0 вершин кори). Колода — сама кора, і її бурий відтінок
## (LATE_LOG_WARM) — задуманий, тож лишається.
func test_bark_of_a_late_bare_birch_takes_no_tint() -> void:
	var f: ForestLayer = _view("river").forest()
	var pick: Dictionary = _pick_in(f, "Birch_A")
	assert_false(pick.is_empty(), "передумова: на River є гола береза Birch_A")
	if pick.is_empty():
		return
	var it: Dictionary = pick["it"]
	var rgb: Color = it["rgb"]
	assert_gt(rgb.r / rgb.g, 1.3, "передумова: крона голої берези бура")
	var t: Array[Color] = _texels(pick)
	assert_almost_eq(t[0].r, rgb.r, 1e-4, "картки — бурий тон")
	for ch: float in [t[1].g, t[1].b, t[1].a]:
		assert_almost_eq(ch, rgb.g, 1e-4, "кора в таблиці — сіра, яскравості тону")
	var code: String = ForestLayer.batch_code("mobile")
	assert_true(code.contains("inst_tone = dot(UV2, UV2) > 0.0 ? batch_a.rgb : batch_b.gba;"), "кора бере свій тон із таблиці")
	var src: Array = (pick["g"]["mesh"] as Mesh).surface_get_arrays(0)
	var got: Array = f._fade_mesh([f._fade_item(pick["g"]["mesh"], it, 0.35)]).surface_get_arrays(0)
	var uv2: PackedVector2Array = src[Mesh.ARRAY_TEX_UV2]
	var tone: PackedFloat32Array = got[Mesh.ARRAY_CUSTOM0]
	var bark: int = 0
	var bad: int = 0
	for i in uv2.size():
		var want: Color = rgb if uv2[i] != Vector2.ZERO else Color(rgb.g, rgb.g, rgb.g)
		bark += 1 if uv2[i] == Vector2.ZERO else 0
		if not Color(tone[i * 4], tone[i * 4 + 1], tone[i * 4 + 2]).is_equal_approx(want):
			bad += 1
	assert_gt(bark, 0, "передумова: у берези є кора")
	assert_eq(bad, 0, "розчинена копія: кора сіра, картки бурі")
	var log: Dictionary = _pick_in(f, "Log_B")
	if log.is_empty():
		log = _pick_in(f, "Log_A")
	assert_false(log.is_empty(), "передумова: на River є колода")
	if log.is_empty():
		return
	var lr: Color = log["it"]["rgb"]
	var lt: Array[Color] = _texels(log)
	assert_true(Color(lt[1].g, lt[1].b, lt[1].a).is_equal_approx(Color(lr.r, lr.g, lr.b)), "колода лишає бурий тон кори: %s / %s" % [lt[1], lr])


## Гола крона пізньої осені на ближньому зумі тримає мереживо гілок: зміщення mip у неї росте пізніше, на lace рівнів
## mip (bare_lod_shift), і z6 (mip ≈ 1,6, p90 2,5) лишається різким. Листяна крона (`*_R`) — без зсуву: її рябіння
## здаля зміщення й гасить. Прапорець — у таблиці батча (текстель 2, A) і в CUSTOM0.a розчиненої копії.
func test_bare_crowns_keep_their_twig_lace_near() -> void:
	var f: ForestLayer = _view("river").forest()
	var bare: Dictionary = _pick_in(f, "Birch_A")
	var leafy: Dictionary = _pick_in(f, "Birch_R")
	assert_false(bare.is_empty() or leafy.is_empty(), "передумова: на River є і гола, і листяна береза")
	if bare.is_empty() or leafy.is_empty():
		return
	assert_eq(_texels(bare)[2].a, 1.0, "гола крона позначена в таблиці")
	assert_eq(_texels(leafy)[2].a, 0.0, "листяна — ні")
	var tone: PackedFloat32Array = f._fade_mesh([f._fade_item(bare["g"]["mesh"], bare["it"], 0.35)]).surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0]
	assert_eq(tone[3], 1.0, "розчинена копія голої крони теж позначена")
	var code: String = (load("res://assets/props/forest/forest_crown.gdshader") as Shader).code
	assert_true(code.contains("uniform float bare_lod_shift = 1.0;"), "зсув голої крони — 1 рівень mip")
	assert_true(code.contains("smoothstep(bias_lo, bias_hi, lod - lace)"), "зсув віднімається від рівня mip")
	assert_true(ForestLayer.batch_code("mobile").contains("lace = batch_c.a * bare_lod_shift;"), "злита сітка — з таблиці")
