extends GutTest
## Мітки цілей на землі (§3.13, docs/ui/overlays.md): кільце з чотирма рисками, квадрат загрози дрона й хрест
## забороненої цілі під юнітом. Хто позначений,
## вирішує core/ (Targeting, прев'ю InputController); BoardView лише кладе на ґрунт те, що йому подали.

const BoardViewScene := preload("res://game/battle/board_view.tscn")
const INC := "res://game/battle/shaders/unit_mark.gdshaderinc"

var view: BoardView


func before_each() -> void:
	view = BoardViewScene.instantiate()
	add_child_autofree(view)


func _marks(cells: Array, color: Color = Color("ff7a4a"), shape: int = BoardView.MARK_RING) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Vector2i in cells:
		out.append({"center": c, "shape": shape, "color": color})
	return out


func _mark_nodes() -> Array[Node]:
	return view.get_children().filter(func(n: Node) -> bool: return String(n.name).begins_with("UnitMarks"))


## Огляд позначає до десятка юнітів разом: усі мітки — один вузол і один меш, не вузол на юніта (§8).
func test_ten_marks_are_one_node() -> void:
	view.build(Board.create(12, 12, Terrain.GroundState.DRY))
	var cells: Array = []
	for i in 10:
		cells.append(Vector2i(i, i % 3 + 2))
	view.draw_marks(_marks(cells))
	var nodes: Array[Node] = _mark_nodes()
	assert_eq(nodes.size(), 1)
	var mi := nodes[0] as MeshInstance3D
	assert_not_null(mi)
	if mi == null:
		return
	assert_eq(mi.mesh.get_surface_count(), 1, "без мосту — одна поверхня, один виклик малювання")
	assert_eq(mi.layers, 1 << (BoardView.OVERLAY_LAYER - 1), "шар накладок: зонд відбиттів міток не бачить")
	assert_eq(mi.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_eq(view.marks(), _marks(cells))


## Мітка лежить серед ліній дошки (до розчиненої крони, інакше її глибина сховала б мітку), але поверх
## контурів і кілець: вона про юніта, а не про місцевість.
func test_marks_draw_with_the_board_lines_and_above_them() -> void:
	view.build(Board.create(6, 6, Terrain.GroundState.DRY))
	view.draw_marks(_marks([Vector2i(2, 2)]))
	var mi := _mark_nodes()[0] as MeshInstance3D
	var mat := mi.mesh.surface_get_material(0) as ShaderMaterial
	assert_eq(mat.render_priority, BoardView.CONTOUR_PRIORITY)
	assert_lt(mat.render_priority, PropLayer.FADE_DEPTH_PRIORITY)
	assert_eq(mi.sorting_offset, BoardView.MARK_SORT_OFFSET)
	var board_diagonal: float = Vector2(6, 6).length()
	assert_gt(BoardView.MARK_SORT_OFFSET - board_diagonal, float(BoardView.LAYER_INSPECT) * 0.01, "над усіма шарами контурів")


func test_empty_list_removes_the_marks() -> void:
	view.build(Board.create(6, 6, Terrain.GroundState.DRY))
	view.draw_marks(_marks([Vector2i(2, 2)]))
	view.draw_marks([] as Array[Dictionary])
	assert_eq(_mark_nodes().size(), 0)
	assert_eq(view.marks(), [])


func test_rebuild_tiles_keeps_marks() -> void:
	var board := Board.create(6, 6, Terrain.GroundState.DRY)
	view.build(board)
	view.draw_marks(_marks([Vector2i(2, 2)]))
	view.rebuild_tiles(board)
	assert_eq(view.marks(), _marks([Vector2i(2, 2)]))
	assert_eq(_mark_nodes().size(), 1)


## Сітка мітки — клітинки поля висот довкола центру клітинки: кожна вершина на ґрунті (чи на воді), UV —
## точка ґрунту відносно центру мітки, колір — sRGB, як записаний.
func test_mark_mesh_drapes_on_the_ground_around_the_cell_centre() -> void:
	var board: Board = (load("res://maps/ridge.tres") as MapData).to_board()
	view.build(board)
	# Найкрутіша клітинка Ridge: мітка мусить лягти на схил, а не протнути його площиною.
	var cell := Vector2i.ZERO
	var steep: float = -1.0
	for y in board.height:
		for x in board.width:
			var s: float = absf(TerrainHeight.ground_y(x + 0.4, y) - TerrainHeight.ground_y(x - 0.4, y)) \
				+ absf(TerrainHeight.ground_y(x, y + 0.4) - TerrainHeight.ground_y(x, y - 0.4))
			if s > steep:
				steep = s
				cell = Vector2i(x, y)
	var color := Color("eef2f5")
	view.draw_marks(_marks([cell], color))
	var arrays: Array = (_mark_nodes()[0] as MeshInstance3D).mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	assert_gt(verts.size(), 0)
	var lattice: float = sqrt(2.0) / TerrainHeight.SAMPLES_PER_TILE
	var spread: float = 0.0
	for i in verts.size():
		var v: Vector3 = verts[i]
		assert_almost_eq(uvs[i].x, v.x - cell.x, 1e-5)
		assert_almost_eq(uvs[i].y, v.z - cell.y, 1e-5)
		assert_true(uvs[i].length() <= BoardView.MARK_REACH + lattice + 1e-5, "вершина %s — біля мітки" % uvs[i])
		assert_almost_eq(v.y, maxf(TerrainHeight.ground_y(v.x, v.z), TerrainHeight.WATER_LEVEL) + BoardView._CONTOUR_Y, 1e-4,
			"вершина лягає на ґрунт")
		assert_eq(colors[i], color, "колір мітки — sRGB, як записані сталі кольорів")
		spread = maxf(spread, absf(v.y - verts[0].y))
	assert_gt(spread, 0.01, "передумова: клітинка на схилі Ridge")


## На мосту мітка лежить на настилі, а не в руслі (ground_y там — дно). Без зсуву глибини, як у лінії зони
## на мосту: мітка під самим юнітом, і зсув вивів би її дальню дугу поверх корпусу.
func test_mark_on_a_bridge_lies_on_the_deck() -> void:
	view.build((load("res://maps/river.tres") as MapData).to_board())
	var th: TerrainHeight = TerrainHeight.active
	var cell: Vector2i = th.bridge_groups()[0]["cells"][0]
	var land := Vector2i(1, 1)
	assert_false(th.is_deck(land), "передумова")
	view.draw_marks(_marks([cell, land]))
	var mesh: Mesh = (_mark_nodes()[0] as MeshInstance3D).mesh
	assert_eq(mesh.get_surface_count(), 1, "міст не додає виклику малювання")
	var arrays: Array = mesh.surface_get_arrays(0)
	var on_deck: int = 0
	for i in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		var v: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
		var uv: Vector2 = arrays[Mesh.ARRAY_TEX_UV][i]
		if Vector2i(roundi(v.x - uv.x), roundi(v.z - uv.y)) == cell:
			on_deck += 1
			assert_almost_eq(v.y, th.deck_y(cell) + BoardView._CONTOUR_Y_BRIDGE, 1e-5)
	assert_gt(on_deck, 0)
	assert_false(FileAccess.get_file_as_string("res://game/battle/shaders/unit_mark.gdshader").contains("POSITION"),
		"без зсуву глибини")


# --- Форма мітки: одна функція для ґрунту й крони -----------------------------------------------------

func _const(code: String, name: String) -> float:
	var m: RegExMatch = RegEx.create_from_string("const float %s = ([0-9.]+);" % name).search(code)
	return float(m.get_string(1)) if m != null else NAN


func test_shape_numbers_match_the_board() -> void:
	var code: String = FileAccess.get_file_as_string(INC)
	assert_eq(_const(code, "UM_RADIUS"), BoardView.MARK_RADIUS)
	assert_eq(_const(code, "UM_LINE_W"), BoardView.MARK_LINE_W)
	assert_eq(_const(code, "UM_HALO_W"), BoardView.MARK_HALO_W)
	assert_eq(_const(code, "UM_HALO_A"), 0.55)
	assert_eq(_const(code, "UM_TICK_IN"), 0.66)
	assert_eq(_const(code, "UM_SQUARE_HALF"), BoardView.MARK_SQUARE_HALF)
	assert_eq(_const(code, "UM_CROSS_HALF"), BoardView.MARK_CROSS_HALF)
	assert_almost_eq(_const(code, "UM_CELL_IN"), BoardView.MARK_RADIUS + BoardView.MARK_HALO_W * 0.5, 1e-6)
	for k: String in ["UM_SQUARE", "UM_RING", "UM_CROSS"]:
		var m: RegExMatch = RegEx.create_from_string("const int %s = ([0-9]+);" % k).search(code)
		assert_not_null(m, k)
		if m != null:
			assert_eq(int(m.get_string(1)), {"UM_SQUARE": BoardView.MARK_SQUARE, "UM_RING": BoardView.MARK_RING,
				"UM_CROSS": BoardView.MARK_CROSS}[k], k)
	# Квадрат описаний довкола кільця: сторони торкаються його там, де починаються риски, кути — за ним;
	# лінії й підкладка лишаються в клітинці, як у кільця, і не лягають на контур зони на її краю.
	assert_almost_eq(BoardView.MARK_SQUARE_HALF, BoardView.MARK_RADIUS, 1e-6)
	assert_almost_eq(BoardView.MARK_CROSS_HALF, 0.30, 1e-6)
	assert_almost_eq(BoardView.MARK_RADIUS, 0.44, 1e-6)
	assert_almost_eq(BoardView.MARK_LINE_W, 0.055, 1e-6)
	assert_almost_eq(BoardView.MARK_HALO_W, 0.105, 1e-6, "темна підкладка ширша за лінію на 0,05 тайла")
	# Сітка накриває підкладку з її згладжуванням углиб ракурсу: на найближчому зумі (нахил 38°, піксель
	# ~0,005 тайла) і на найдальшому (55°, піксель до 0,05 тайла, підкладка — 1,25 пікселя від осі лінії).
	var near: float = BoardView.MARK_RADIUS + (BoardView.MARK_HALO_W * 0.5 + 0.5 * 0.005) / sin(deg_to_rad(IsoCameraRig.PITCH_NEAR_DEG))
	var far: float = BoardView.MARK_RADIUS + (1.25 + 0.5) * 0.05 / sin(deg_to_rad(IsoCameraRig.PITCH_FAR_DEG))
	assert_true(BoardView.MARK_REACH >= maxf(near, far), "сітка %.3f проти %.3f / %.3f" % [BoardView.MARK_REACH, near, far])


func test_canopy_and_ground_draw_the_mark_with_one_function() -> void:
	for path: String in ["res://game/battle/shaders/unit_mark.gdshader", "res://assets/props/forest/forest_crown.gdshader"]:
		var code: String = FileAccess.get_file_as_string(path)
		assert_true(code.contains("#include \"%s\"" % INC), path)
		assert_true(code.contains("unit_mark("), path)
	assert_false(FileAccess.get_file_as_string(INC).contains("TIME"), "мітка статична")


# Відбиток unit_mark() на GDScript: вирази, яких він дотримується, тест шукає в коді шейдера.
func _cov(v: float) -> float:
	return clampf(v + 0.5, 0.0, 1.0)


func _px(n: Vector2, jx: Vector2, jy: Vector2) -> float:
	return maxf(Vector2(jx.dot(n), jy.dot(n)).length(), 1e-6)


func _seg(w: float, along: float, across: float, lo: float, hi: float, n_along: Vector2, n_across: Vector2,
		jx: Vector2, jy: Vector2) -> float:
	return _cov(w - across / _px(n_across, jx, jy)) * _cov(w + (along - lo) / _px(n_along, jx, jy)) \
		* _cov(w + (hi - along) / _px(n_along, jx, jy))


func _shape(w: float, p: Vector2, shape: int, jx: Vector2, jy: Vector2) -> float:
	var a := p.abs()
	var x := Vector2.RIGHT
	var z := Vector2.DOWN
	match shape:
		BoardView.MARK_SQUARE:
			var h: float = BoardView.MARK_SQUARE_HALF
			return maxf(_seg(w, a.y, absf(a.x - h), -h, h, z, x, jx, jy), _seg(w, a.x, absf(a.y - h), -h, h, x, z, jx, jy))
		BoardView.MARK_CROSS:
			var c: float = BoardView.MARK_CROSS_HALF
			return maxf(_seg(w, a.x, a.y, -c, c, x, z, jx, jy), _seg(w, a.y, a.x, -c, c, z, x, jx, jy))
	var r: float = p.length()
	var rr: float = BoardView.MARK_RADIUS
	var ring: float = absf(r - rr) / _px(p / maxf(r, 1e-6), jx, jy)
	return maxf(_cov(w - ring), maxf(_seg(w, a.x, a.y, 0.66 * rr, rr, x, z, jx, jy), _seg(w, a.y, a.x, 0.66 * rr, rr, z, x, jx, jy)))


func _widths(jx: Vector2) -> Vector2:
	var tpp: float = maxf(jx.length(), 1e-6)
	var lw: float = maxf(BoardView.MARK_LINE_W * 0.5 / tpp, 0.75)
	return Vector2(lw, lw + (BoardView.MARK_HALO_W - BoardView.MARK_LINE_W) * 0.5 / tpp)


# Межа клітинки для підкладки: на BoardView.MARK_RADIUS + MARK_HALO_W / 2 від центру по кожній осі, у тайлах ґрунту.
func _box(p: Vector2, jx: Vector2, jy: Vector2) -> float:
	var lim: float = BoardView.MARK_RADIUS + BoardView.MARK_HALO_W * 0.5
	var a := p.abs()
	return _cov((lim - a.x) / _px(Vector2.RIGHT, jx, jy) - 0.5) * _cov((lim - a.y) / _px(Vector2.DOWN, jx, jy) - 0.5)


func _mark(p: Vector2, jx: Vector2, jy: Vector2, shape: int = BoardView.MARK_RING) -> Vector2:
	var w: Vector2 = _widths(jx)
	return Vector2(_shape(w.x, p, shape, jx, jy), _shape(w.y, p, shape, jx, jy) * _box(p, jx, jy))


# Форма, залита до краю підкладки: тут мітка бере гору над кільцем дальності.
func _fill(p: Vector2, jx: Vector2, jy: Vector2, shape: int) -> float:
	var hw: float = _widths(jx).y
	var a := p.abs()
	var f: float
	match shape:
		BoardView.MARK_SQUARE:
			var h: float = BoardView.MARK_SQUARE_HALF
			f = minf(_cov(hw - (a.x - h) / _px(Vector2.RIGHT, jx, jy)), _cov(hw - (a.y - h) / _px(Vector2.DOWN, jx, jy)))
		BoardView.MARK_CROSS:
			f = _shape(hw, p, shape, jx, jy)
		_:
			var r: float = p.length()
			f = _cov(hw - (r - BoardView.MARK_RADIUS) / _px(p / maxf(r, 1e-6), jx, jy))
	return f * _box(p, jx, jy)


# Зсув точки ґрунту на піксель екрана для камери гри: поворот 45°, нахил pitch, tpp тайлів на піксель поперек.
func _cam(pitch_deg: float, tpp: float) -> Array[Vector2]:
	return [Vector2(1.0, -1.0).normalized() * tpp, Vector2(1.0, 1.0).normalized() * tpp / sin(deg_to_rad(pitch_deg))]


func test_shape_profile_numbers() -> void:
	var code: String = FileAccess.get_file_as_string(INC)
	for expr: String in ["max(UM_LINE_W * 0.5 / tpp, 0.75)", "lw + (UM_HALO_W - UM_LINE_W) * 0.5 / tpp",
			"abs(r - UM_RADIUS) / um_px(p / max(r, 1e-6), jx, jy)", "um_cov(w + (along - lo) / um_px(n_along, jx, jy))",
			"um_cov(w + (hi - along) / um_px(n_along, jx, jy))", "um_cov(w - across / um_px(n_across, jx, jy))",
			"um_seg(w, a.x, a.y, UM_TICK_IN * UM_RADIUS, UM_RADIUS, X, Z, jx, jy)",
			"um_seg(w, a.y, abs(a.x - UM_SQUARE_HALF), -UM_SQUARE_HALF, UM_SQUARE_HALF, Z, X, jx, jy)",
			"um_seg(w, a.x, a.y, -UM_CROSS_HALF, UM_CROSS_HALF, X, Z, jx, jy)",
			"um_cov(w - ring)", "um_seg(w, a.y, a.x, UM_TICK_IN * UM_RADIUS, UM_RADIUS, Z, X, jx, jy)",
			"um_seg(w, a.x, abs(a.y - UM_SQUARE_HALF), -UM_SQUARE_HALF, UM_SQUARE_HALF, X, Z, jx, jy)",
			"um_seg(w, a.y, a.x, -UM_CROSS_HALF, UM_CROSS_HALF, Z, X, jx, jy)",
			"um_cov((UM_CELL_IN - a.x) / um_px(X, jx, jy) - 0.5) * um_cov((UM_CELL_IN - a.y) / um_px(Z, jx, jy) - 0.5)",
			"vec2(um_shape(lw, p, shape, jx, jy), um_shape(hw, p, shape, jx, jy) * um_box(p, jx, jy))",
			"min(um_cov(hw - (a.x - UM_SQUARE_HALF) / um_px(X, jx, jy)), um_cov(hw - (a.y - UM_SQUARE_HALF) / um_px(Z, jx, jy)))",
			"um_cov(hw - (r - UM_RADIUS) / um_px(p / max(r, 1e-6), jx, jy))",
			"float a = m.x + UM_HALO_A * m.y * (1.0 - m.x);", "return vec4(color * m.x, a);"]:
		assert_true(code.contains(expr), "шейдер: %s" % expr)
	# Піксель — 0,01 тайла поперек екрана й 0,012 углиб (ракурс камери): лінія однакової ширини на екрані.
	var jx := Vector2(0.01, 0.0)
	var jy := Vector2(0.0, 0.012)
	assert_eq(_mark(Vector2(0.44, 0.0), jx, jy), Vector2(1.0, 1.0), "на кільці — суцільна лінія")
	# Півширина лінії — 2,75 пікселя: збоку це 0,0275 тайла, углиб — 0,033 (той самий піксельний край).
	assert_almost_eq(_mark(Vector2(-0.44 - 0.0275, 0.0), jx, jy).x, 0.5, 1e-5, "край лінії збоку")
	assert_almost_eq(_mark(Vector2(0.0, 0.44 + 0.033), jx, jy).x, 0.5, 1e-5, "край лінії углиб")
	# Підкладка — 5,25 пікселя від осі лінії, але не далі за 0,4925 від центру по осі: углиб вона вже обрізана.
	assert_eq(_mark(Vector2(0.4825, 0.0), jx, jy).y, 1.0, "підкладка за лінією збоку")
	assert_eq(_mark(Vector2(0.4925, 0.0), jx, jy).y, 0.0, "межа підкладки збоку")
	assert_eq(_mark(Vector2(0.0, 0.4925 - 0.015), jx, jy).y, 1.0, "підкладка за лінією углиб")
	assert_eq(_mark(Vector2(0.0, -0.4925), jx, jy).y, 0.0, "межа підкладки углиб")
	assert_eq(_mark(Vector2(0.44 + 0.0525 + 0.01, 0.0), jx, jy), Vector2.ZERO, "поза підкладкою — нічого")
	# Риски — від кільця до 0,66 радіуса (квадратний кінець на півширини лінії), до центру не доходять.
	assert_eq(_mark(Vector2(0.35, 0.0), jx, jy).x, 1.0, "риска по осі X")
	assert_eq(_mark(Vector2(0.0, -0.35), jx, jy).x, 1.0, "риска по осі Z")
	assert_almost_eq(_mark(Vector2(0.66 * 0.44 - 0.0275, 0.0), jx, jy).x, 0.5, 1e-6, "внутрішній кінець риски")
	assert_eq(_mark(Vector2(0.2, 0.0), jx, jy), Vector2.ZERO, "біля центру порожньо")
	assert_eq(_mark(Vector2.ZERO, jx, jy), Vector2.ZERO, "центр порожній")
	assert_eq(_mark(Vector2(0.2, 0.2), jx, jy), Vector2.ZERO, "між рисками порожньо")
	# На найдальшому зумі лінія не тонша за півтора пікселя.
	assert_almost_eq(_mark(Vector2(0.44 + 0.75 * 0.05, 0.0), Vector2(0.05, 0.0), Vector2(0.0, 0.05)).x, 0.5, 1e-6)


## Квадрат загрози дрона: сторони вздовж осей сітки (на екрані — ромб), описаний довкола кільця. Кути — далеко
## за кільцем, сторона торкається його лише в корені риски; підкладка, як у кільця, не виходить із клітинки.
func test_square_profile_numbers() -> void:
	var jx := Vector2(0.01, 0.0)
	var jy := Vector2(0.0, 0.012)
	var sq: int = BoardView.MARK_SQUARE
	var h: float = BoardView.MARK_SQUARE_HALF
	assert_eq(_mark(Vector2(h, 0.2), jx, jy, sq), Vector2(1.0, 1.0), "бокова сторона")
	assert_eq(_mark(Vector2(-0.3, -h), jx, jy, sq), Vector2(1.0, 1.0), "сторона углиб")
	assert_eq(_mark(Vector2(h, h), jx, jy, sq), Vector2(1.0, 1.0), "кут")
	assert_almost_eq(_mark(Vector2(h + 0.0275, 0.1), jx, jy, sq).x, 0.5, 1e-5, "край лінії збоку")
	assert_almost_eq(_mark(Vector2(0.1, h + 0.033), jx, jy, sq).x, 0.5, 1e-5, "край лінії углиб — той самий піксель")
	assert_eq(_mark(Vector2(0.4925, 0.1), jx, jy, sq).y, 0.0, "межа підкладки")
	assert_eq(_mark(Vector2(0.4925, 0.4925), jx, jy, sq).y, 0.0, "межа підкладки в куті")
	# Кут квадратний: лінії обох сторін виходять за нього на свою півширину.
	assert_eq(_mark(Vector2(h + 0.02, h + 0.025), jx, jy, sq).x, 1.0, "кут гострий, не зрізаний")
	assert_eq(_mark(Vector2.ZERO, jx, jy, sq), Vector2.ZERO, "центр порожній")
	assert_eq(_mark(Vector2(0.3, 0.0), jx, jy, sq), Vector2.ZERO, "там, де риска кільця, квадрата нема")
	assert_eq(_mark(Vector2(0.2, 0.2), jx, jy, sq), Vector2.ZERO)
	assert_lt(h + BoardView.MARK_HALO_W * 0.5, 0.5, "підкладка в межах клітинки")
	# Кут квадрата — за кільцем із його підкладкою: дві фігури розходяться, а не злипаються в кутах.
	assert_gt(h * sqrt(2.0) - BoardView.MARK_LINE_W * 0.5, BoardView.MARK_RADIUS + BoardView.MARK_HALO_W * 0.5)
	assert_eq(_mark(Vector2(h, h), jx, jy, BoardView.MARK_RING), Vector2.ZERO, "кільце до кута квадрата не дістає")


## Хрест забороненої цілі: дві лінії крізь центр уздовж осей сітки (на екрані — косий хрест), півдовжина 0,30.
func test_cross_profile_numbers() -> void:
	var jx := Vector2(0.01, 0.0)
	var jy := Vector2(0.0, 0.012)
	var cr: int = BoardView.MARK_CROSS
	assert_eq(_mark(Vector2.ZERO, jx, jy, cr), Vector2(1.0, 1.0), "центр хреста")
	assert_eq(_mark(Vector2(0.2, 0.0), jx, jy, cr), Vector2(1.0, 1.0))
	assert_eq(_mark(Vector2(0.0, -0.2), jx, jy, cr), Vector2(1.0, 1.0))
	assert_almost_eq(_mark(Vector2(-0.30 - 0.0275, 0.0), jx, jy, cr).x, 0.5, 1e-5, "кінець лінії збоку")
	assert_almost_eq(_mark(Vector2(0.0, 0.30 + 0.033), jx, jy, cr).x, 0.5, 1e-5, "кінець лінії углиб")
	assert_almost_eq(_mark(Vector2(0.1, 0.033), jx, jy, cr).x, 0.5, 1e-5, "край лінії вздовж X — углиб екрана")
	assert_almost_eq(_mark(Vector2(0.0275, -0.1), jx, jy, cr).x, 0.5, 1e-5, "край лінії вздовж Z — збоку")
	assert_eq(_mark(Vector2(0.44, 0.0), jx, jy, cr), Vector2.ZERO, "до кільця не дістає")
	assert_eq(_mark(Vector2(0.2, 0.2), jx, jy, cr), Vector2.ZERO)


## Підкладка ширша за лінію на сталу кількість пікселів, тож углиб екрана вона довша на ґрунті. Для камери гри
## (поворот 45°, нахил від найближчого до найдальшого зуму) вона ніде не виходить за 0,4925 від центру по осі:
## межу клітинки, де лежать контури зон, не перетинає жодна форма.
func test_halo_never_leaves_the_cell() -> void:
	for cam: Array[Vector2] in [_cam(IsoCameraRig.PITCH_NEAR_DEG, 0.005), _cam(IsoCameraRig.PITCH_FAR_DEG, 0.05),
			_cam(IsoCameraRig.PITCH_NEAR_DEG, 0.02)]:
		for shape: int in [BoardView.MARK_SQUARE, BoardView.MARK_RING, BoardView.MARK_CROSS]:
			for i in range(-49, 50):
				var t: float = i * 0.01
				for p: Vector2 in [Vector2(0.4925, t), Vector2(-0.4925, t), Vector2(t, 0.4925), Vector2(t, -0.4925)]:
					assert_eq(_mark(p, cam[0], cam[1], shape).y, 0.0, "форма %d, %s, камера %s" % [shape, p, cam])
	# Передумова: без межі підкладка кільця на найближчому зумі сягнула б далі.
	var near: Array[Vector2] = _cam(IsoCameraRig.PITCH_NEAR_DEG, 0.005)
	assert_gt(_shape(_widths(near[0]).y, Vector2(0.4925, 0.0), BoardView.MARK_RING, near[0], near[1]), 0.0)


## Де юніт стоїть на кільці дальності, мітка бере гору: кільце гасне в межах форми до краю її підкладки.
func test_mark_fill_profile() -> void:
	var jx := Vector2(0.01, 0.0)
	var jy := Vector2(0.0, 0.012)
	assert_eq(_fill(Vector2.ZERO, jx, jy, BoardView.MARK_RING), 1.0, "усередині кільця")
	assert_eq(_fill(Vector2(0.3, 0.3), jx, jy, BoardView.MARK_RING), 1.0)
	assert_eq(_fill(Vector2(0.4, 0.4), jx, jy, BoardView.MARK_RING), 0.0, "за кільцем, у куті клітинки, — ні")
	assert_eq(_fill(Vector2(0.4925, 0.0), jx, jy, BoardView.MARK_RING), 0.0, "межа — край клітинки")
	assert_eq(_fill(Vector2(0.45, 0.45), jx, jy, BoardView.MARK_SQUARE), 1.0, "квадрат — до кута")
	assert_eq(_fill(Vector2(0.4925, 0.0), jx, jy, BoardView.MARK_SQUARE), 0.0)
	assert_eq(_fill(Vector2(0.2, 0.0), jx, jy, BoardView.MARK_CROSS), 1.0, "хрест — лише свої лінії")
	assert_eq(_fill(Vector2(0.2, 0.2), jx, jy, BoardView.MARK_CROSS), 0.0)
	for path: String in ["res://game/battle/shaders/fire_ring.gdshader", "res://assets/props/forest/forest_crown.gdshader"]:
		assert_true(FileAccess.get_file_as_string(path).contains("unit_mark_cut("), path)
	var inc: String = FileAccess.get_file_as_string("res://game/battle/shaders/unit_mark.gdshaderinc")
	for expr: String in [
			"vec2 c = floor(w + 0.5);",
			"if (t.x >= 0 && t.y >= 0 && t.x * 3 < s.x && t.y < s.y) {",
			"if (texelFetch(cells, ivec2(t.x * 3 + k, t.y), 0).a > 0.0) {",
			"cut = max(cut, fill ? unit_mark_fill(w - c, jx, jy, k) : unit_mark(w - c, jx, jy, k).y);",
			"return um_cells(w, jx, jy, cells, true);",
			"return um_cells(w, jx, jy, cells, false);"]:
		assert_true(inc.contains(expr), "шейдер: " + expr)
	assert_true(FileAccess.get_file_as_string("res://game/battle/shaders/fire_ring.gdshader").contains(
			"a *= 1.0 - unit_mark_cut(ground + ring_center, dFdx(ground), dFdy(ground), mark_cells);"), "кільце на землі")
	var crown: String = FileAccess.get_file_as_string("res://assets/props/forest/forest_crown.gdshader")
	assert_true(crown.contains("float mark_cut = marks_on && ring_count > 0 ? unit_mark_cut(g, jx, jy, mark_cells) : 0.0;"), "кільце на кроні")
	assert_true(crown.contains("rings[i].z, rings[i].w, px) * (1.0 - mark_cut);"), "кільце на кроні гасне в мітці")


## Кільце дальності знає мітки дошки: та сама картка, що в крон, і центр кільця у світі.
func test_marks_reach_the_range_rings() -> void:
	view.build(Board.create(8, 8, Terrain.GroundState.DRY))
	view.draw_circles([{"center": Vector2i(2, 2), "radius": 3, "color": Color.WHITE}] as Array[Dictionary], BoardView.LAYER_INSPECT)
	view.draw_marks(_marks([Vector2i(5, 2)]))
	var mat := (view.get_node("Circle%d_0" % BoardView.LAYER_INSPECT) as MeshInstance3D).material_override as ShaderMaterial
	assert_true(mat.get_shader_parameter("marks_on"))
	assert_same(mat.get_shader_parameter("mark_cells"), view.forest()._mark_tex)
	assert_eq(mat.get_shader_parameter("ring_center"), Vector2(2.0, 2.0))
	view.draw_circles([{"center": Vector2i(3, 3), "radius": 2, "color": Color.WHITE}] as Array[Dictionary], BoardView.LAYER_INSPECT)
	mat = (view.get_node("Circle%d_0" % BoardView.LAYER_INSPECT) as MeshInstance3D).material_override as ShaderMaterial
	assert_true(mat.get_shader_parameter("marks_on"), "нове кільце бере мітки, що вже лежать")
	view.draw_marks([] as Array[Dictionary])
	assert_false(mat.get_shader_parameter("marks_on"))


## Крона, розчинена над юнітом, малює мітку сама, як звичайна: інакше там, де розчинення вже майже непрозоре,
## мітку видно лише в просвітах листя. Контурів і кілець вона не малює: промінь крізь неї до землі йде через юніта.
func test_faded_crowns_draw_the_marks() -> void:
	view.build(Board.create(8, 8, Terrain.GroundState.DRY))
	var forest: ForestLayer = view.forest()
	assert_false(forest._fade_color.is_empty(), "передумова: матеріали розчинення є")
	view.draw_circles([{"center": Vector2i(2, 2), "radius": 3, "color": Color.WHITE}] as Array[Dictionary], BoardView.LAYER_INSPECT)
	assert_false(forest.contour_rings.is_empty(), "передумова: кільце є для крон")
	view.draw_marks(_marks([Vector2i(3, 3)]))
	for m: ShaderMaterial in forest._fade_color.values():
		assert_true(m.get_shader_parameter("marks_on"))
		assert_same(m.get_shader_parameter("mark_cells"), forest._mark_tex)
		assert_eq(m.get_shader_parameter("line_rect"), forest.line_rect)
		assert_eq(m.get_shader_parameter("overlay_layers"), 1 << (BoardView.OVERLAY_LAYER - 1))
		assert_ne(m.get_shader_parameter("contour_on"), true, "контури — ні")
		assert_true([null, 0].has(m.get_shader_parameter("ring_count")), "кільця — ні")
		assert_true(m.shader.code.contains("(!shadow_pass && marks_on && (CAMERA_VISIBLE_LAYERS"), "розчинена крона — лише мітки")
		assert_true(m.shader.code.contains("float above_mark = above * mark_clear("), "юніта між кроною й міткою видно з глибини кадру")
		assert_false(m.shader.code.contains("above_mark = 0.0;"), "а не з наближення циліндром")
	view.draw_marks([] as Array[Dictionary])
	for m: ShaderMaterial in forest._fade_color.values():
		assert_false(m.get_shader_parameter("marks_on"))


## Розчинений кущ чи очерет над міткою прозорий на самій мітці: мітка лежить на ґрунті й малюється раніше, і
## майже непрозорий край рослини інакше сірить її.
func test_faded_plants_clear_the_marks() -> void:
	view.build(Board.create(8, 8, Terrain.GroundState.DRY))
	var veg: VegetationLayer = view.vegetation()
	var faded := MultiMeshInstance3D.new()
	faded.name = "bush_c_faded"
	var mat := ShaderMaterial.new()
	mat.shader = load("res://assets/props/vegetation/veg_fade.gdshader")
	faded.material_override = mat
	veg.add_child(faded)
	view.draw_marks(_marks([Vector2i(3, 3)]))
	assert_true(mat.get_shader_parameter("marks_on"))
	assert_same(mat.get_shader_parameter("mark_cells"), view.forest()._mark_tex)
	assert_almost_eq(float(mat.get_shader_parameter("mark_lift")), BoardView._CONTOUR_Y, 1e-6)
	assert_almost_eq(float(mat.get_shader_parameter("water_level")), TerrainHeight.WATER_LEVEL, 1e-6)
	view.draw_marks([] as Array[Dictionary])
	assert_false(mat.get_shader_parameter("marks_on"))
	var body: String = FileAccess.get_file_as_string("res://assets/props/vegetation/veg_body.gdshaderinc")
	assert_true(body.contains("ALPHA *= 1.0 - unit_mark_cover(g, dFdx(g), dFdy(g), mark_cells) * on_ground;"), "за рослиною корпус чи стіна — мітки там не видно")
	assert_true(body.contains("float on_ground = step(behind.y, h + MARK_ON_GROUND);"), "з MSAA — за глибиною кадру")
	assert_true(body.contains("(units_on && unit_at(behind.xz)) ? step(behind.y, h + MARK_ON_GROUND) : 1.0;"), "без MSAA корпус — лише над клітинкою юніта")
	assert_true(body.contains("vec2 g = mix(eye.xz, behind.xz, (eye.y - h - mark_lift) / max(eye.y - behind.y, 1e-4));"), "мітка — на висоті, на яку її кладе дошка")
	assert_true(body.contains("return max(textureLod(height_map, ((g - height_origin) * height_samples + 0.5) / hs, 0.0).r, water_level);"), "ґрунт, як у крони, не нижче за воду")


## Мітки різної форми — одна поверхня: форма йде в UV2.x вершини. Квадрат лягає першим, кільце над ним, хрест
## останнім: де квадрат торкається кільця, лінія кільця ціла.
func test_shapes_share_one_surface_in_draw_order() -> void:
	view.build(Board.create(8, 8, Terrain.GroundState.DRY))
	var cell := Vector2i(3, 3)
	var given: Array[Dictionary] = _marks([cell], Color("eef2f5"), BoardView.MARK_RING) \
		+ _marks([Vector2i(5, 5)], Color("d23c3c"), BoardView.MARK_CROSS) \
		+ _marks([cell], Color("a46be0"), BoardView.MARK_SQUARE)
	view.draw_marks(given)
	assert_eq(view.marks(), given, "список — як подали")
	var nodes: Array[Node] = _mark_nodes()
	assert_eq(nodes.size(), 1)
	var mesh: Mesh = (nodes[0] as MeshInstance3D).mesh
	assert_eq(mesh.get_surface_count(), 1, "один виклик малювання на всі форми")
	var arrays: Array = mesh.surface_get_arrays(0)
	var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var order: Array[int] = []
	var reach := {}
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		var shape: int = roundi(uv2[i].x)
		if order.is_empty() or order.back() != shape:
			order.append(shape)
		var want: Color = {BoardView.MARK_SQUARE: Color("a46be0"), BoardView.MARK_RING: Color("eef2f5"),
			BoardView.MARK_CROSS: Color("d23c3c")}[shape]
		assert_eq(colors[i], want)
		var local: Vector2 = uvs[i]
		reach[shape] = maxf(reach.get(shape, 0.0), local.length())
	assert_eq(order, [BoardView.MARK_SQUARE, BoardView.MARK_RING, BoardView.MARK_CROSS] as Array[int])
	# Сітка квадрата накриває його кут із тим самим запасом по кожній осі, що сітка кільця — бік кільця
	# (сторона квадрата там, де кільце); кільце й хрест обходяться меншою.
	var lattice: float = sqrt(2.0) / TerrainHeight.SAMPLES_PER_TILE
	assert_true(reach[BoardView.MARK_SQUARE] >= BoardView.MARK_REACH * sqrt(2.0), "квадрат: %.3f" % reach[BoardView.MARK_SQUARE])
	assert_true(reach[BoardView.MARK_RING] <= BoardView.MARK_REACH + lattice + 1e-5, "кільце: %.3f" % reach[BoardView.MARK_RING])
	assert_true(reach[BoardView.MARK_CROSS] <= BoardView.MARK_REACH + lattice + 1e-5, "хрест: %.3f" % reach[BoardView.MARK_CROSS])


# --- Крона малює мітку сама ----------------------------------------------------------------------------

## Картка міток для крон: три текселі на клітинку дошки в ряд — квадрат, кільце, хрест (номер форми), у кожному
## колір мітки цієї форми в sRGB з альфою 1, порожньо — нуль. Крона бере мітки свого місця трьома читаннями,
## без списку й без стелі на кількість.
func test_marks_are_published_for_the_canopy() -> void:
	view.build(Board.create(6, 5, Terrain.GroundState.DRY))
	view.draw_marks(_marks([Vector2i(2, 3)], Color("ff7a4a")) + _marks([Vector2i(4, 1)], Color("eef2f5"))
		+ _marks([Vector2i(4, 1)], Color("a46be0"), BoardView.MARK_SQUARE) + _marks([Vector2i(1, 1)], Color("d23c3c"), BoardView.MARK_CROSS))
	var img: Image = view.mark_cells()
	assert_eq(img.get_size(), Vector2i(6 * 3, 5))
	assert_eq(img.get_pixel(2 * 3 + BoardView.MARK_RING, 3), Color("ff7a4a"), "колір — sRGB, як записані сталі кольорів")
	assert_eq(img.get_pixel(2 * 3 + BoardView.MARK_SQUARE, 3).a8, 0, "у цілі прицілу квадрата нема")
	assert_eq(img.get_pixel(4 * 3 + BoardView.MARK_RING, 1), Color("eef2f5"))
	assert_eq(img.get_pixel(4 * 3 + BoardView.MARK_SQUARE, 1), Color("a46be0"), "дві мітки на одному юніті")
	assert_eq(img.get_pixel(1 * 3 + BoardView.MARK_CROSS, 1), Color("d23c3c"))
	assert_eq(img.get_pixel(1 * 3 + BoardView.MARK_RING, 1).a8, 0)
	assert_eq(img.get_pixel(0, 0).a8, 0)
	assert_not_null(view.forest()._mark_tex, "крона отримала картку")
	var sq: float = BoardView.MARK_REACH * sqrt(2.0)
	_assert_vec4(view.forest().line_rect, Vector4(1.0 - BoardView.MARK_REACH, 1.0 - sq,
		4.0 + sq, 3.0 + BoardView.MARK_REACH))
	view.draw_marks([] as Array[Dictionary])
	assert_null(view.forest()._mark_tex, "без міток крона їх не шукає")
	assert_eq(view.forest().line_rect, ForestLayer.EMPTY_RECT)


func _assert_vec4(got: Vector4, want: Vector4) -> void:
	for i in 4:
		assert_almost_eq(got[i], want[i], 1e-5, "%s проти %s" % [got, want])
