extends GutTest
## Просіка ЛЕП у лісі: на справжніх картах жодне дерево не стоїть стовбуром ближче за TRUNK_CLEAR
## до прольоту, а клітинка лісу під прольотом лишається лісом.

var _views: Dictionary = {}


func _view(map: String) -> BoardView:
	if not _views.has(map):
		var m: MapData = load("res://maps/%s.tres" % map) as MapData
		var view: BoardView = (load("res://game/battle/board_view.tscn") as PackedScene).instantiate()
		add_child(view)
		view.ring_map = m
		view.surface = m.surface
		view.relief_seed = m.name_key.hash()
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
		var k: float = ForestLayer.WIRE_LOW_MIN
		if ForestLayer.screen_gap(pos, top * k, float(e["r"]) * k, f.spans, node) < ForestLayer.CROWN_MARGIN:
			continue
		var c: Dictionary = f._cleared(e)
		if c.is_empty():
			continue  # знята біля паркану — то інше правило
		assert_eq(c["node"], node, "%s: дерево в %s стало %s" % [p, pos, c["node"]])
		var s: float = (c["xf"] as Transform3D).basis.get_scale().y / (e["xf"] as Transform3D).basis.get_scale().y
		assert_between(s, ForestLayer.WIRE_LOW_MIN - 1e-4, 1.0 - 1e-4, "%s: дерево в %s нижче, ніж було" % [p, pos])
		var ctop: float = float(f._lib[node]["h"]) * (c["xf"] as Transform3D).basis.get_scale().y
		assert_gte(ForestLayer.screen_gap(pos, ctop, float(c["r"]), f.spans, node), ForestLayer.CROWN_MARGIN, "%s: нижче дерево в %s ще лягає на дріт" % [p, pos])
		lowered += 1
	assert_gt(lowered, 0, "%s: біля просіки є дерева, яким досить стати нижчими" % p)


## Клітинка лісу під проводом, де дерева стали кущами, лишається вкритою: сума площ кущів і дерев (π·r²) на клітинку
## не менша за WIRE_COVER. Межа — ознака, а не правило: Ridge і River нині тримають ≥ 1,5, звичайні кущі (r 0,3)
## на тих самих місцях — ні. Рідкі кущі на місці рідших тепер дерев лишали світлий ґрунт посеред гаю (Ridge, сонце).
const WIRE_COVER: float = 1.5


func test_wire_shrub_is_wider_not_taller() -> void:
	var view: BoardView = _view("ridge")
	var n: int = 0
	for e: Dictionary in view.forest().board_plan:
		if String(e["node"]).begins_with("Shrub_") and is_equal_approx(float(e["r"]), ForestLayer.WIRE_SHRUB_R):
			var b: Basis = e["xf"].basis
			assert_almost_eq(b.get_scale().x, 1.4, 1e-4)
			assert_almost_eq(b.get_scale().y, 1.0, 1e-4)
			assert_almost_eq(b.get_scale().z, 1.4, 1e-4)
			n += 1
	assert_gt(n, 0, "на Ridge є кущі під проводом")


func test_cells_under_the_wire_stay_covered(p = use_parameters(["river", "ridge"])) -> void:
	var view: BoardView = _view(p)
	var f: ForestLayer = view.forest()
	var cover: Dictionary = {}
	var shrubbed: Dictionary = {}
	for e: Dictionary in f.board_plan:
		if e["ground"]:
			continue
		var c := Vector2i(roundi(e["pos"].x), roundi(e["pos"].y))
		cover[c] = float(cover.get(c, 0.0)) + PI * float(e["r"]) * float(e["r"])
		if String(e["node"]).begins_with("Shrub_") and is_equal_approx(float(e["r"]), ForestLayer.WIRE_SHRUB_R):
			shrubbed[c] = true
	var thin: Array[String] = []
	for c: Vector2i in shrubbed:
		if float(cover[c]) < WIRE_COVER:
			thin.append("%s %.2f" % [c, cover[c]])
	assert_gt(shrubbed.size(), 0, "%s: під проводом є клітинки з кущами замість дерев" % p)
	assert_eq(thin, [] as Array[String], "%s: клітинки під проводом із рідким покривом" % p)
