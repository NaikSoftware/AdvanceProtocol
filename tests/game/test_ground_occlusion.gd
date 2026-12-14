extends GutTest
## Запечене затінення землі (GroundOcclusion): темні м'які плями під лісом і довкола будівель,
## парканів, мостів і кущів. Маска — видимість неба (255 — відкрите поле), лише з даних карти, тож
## однакова для всіх гравців (§3.5).

const PX: int = GroundOcclusion.PX


func _v(img: Image, p: Vector2, origin: Vector2i = Vector2i.ZERO) -> int:
	var x: int = int((p.x - origin.x + 0.5) * PX)
	var y: int = int((p.y - origin.y + 0.5) * PX)
	return int(round(img.get_pixel(x, y).r * 255.0))


## Глибина джерела: шар — чорне з альфою k у 8 бітах, тож 255 − round(255·k), а не round(255·(1 − k)).
func _full(k: float) -> int:
	return 255 - roundi(255.0 * k)


## Зімкнутий ліс: крона (x, z, радіус) на кожну клітинку квадрата n × n, радіус 0.55 — крони сходяться.
func _forest_block(at: Vector2i, n: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for y in n:
		for x in n:
			out.append(Vector3(at.x + x, at.y + y, 0.55))
	return out


func test_mask_is_l8_at_px_per_tile_and_open_ground_is_fully_visible() -> void:
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(12, 10), PackedVector3Array(), [], [], PackedVector3Array())
	assert_eq(img.get_format(), Image.FORMAT_L8)
	assert_eq(img.get_size(), Vector2i(12 * PX, 10 * PX))
	assert_eq(img.get_data().count(255), 12 * PX * 10 * PX, "без джерел затінення нема")


## Глибина лісу — повна сила лісу; пляма виходить за край крон, але згасає за ~0.6 клітинки: далі поле
## відкрите, тож галявина не заливається.
func test_forest_pool_is_full_inside_and_fades_within_a_tile_past_the_crowns() -> void:
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(24, 24), _forest_block(Vector2i(6, 6), 11), [], [], PackedVector3Array())
	assert_eq(_v(img, Vector2(11, 11)), _full(GroundOcclusion.FOREST_K))
	# Край крон — 5.45: одразу за ним ще темно, за 0.7 клітинки — уже ні.
	assert_lt(_v(img, Vector2(5.4, 11)), 200, "пляма виходить за край крон")
	assert_eq(_v(img, Vector2(4.75, 11)), 255, "за 0.7 клітинки від крон")


## Галявина ~1.9 клітинки між двома гаями лишається світлою посередині, а не темною плямою.
func test_a_glade_between_woods_keeps_a_lit_centre() -> void:
	var crowns: PackedVector3Array = _forest_block(Vector2i(0, 4), 6)
	crowns.append_array(_forest_block(Vector2i(8, 4), 6))
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(16, 14), crowns, [], [Rect2(5.5, 4, 0.05, 6)], PackedVector3Array([Vector3(6.6, 9, 0.4)]))
	assert_eq(_v(img, Vector2(6.5, 6.5)), 255)


func test_building_contact_is_full_under_it_and_gone_two_tiles_away() -> void:
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(16, 16), PackedVector3Array(), [Rect2(5.5, 5.5, 4, 4)], [], PackedVector3Array())
	assert_eq(_v(img, Vector2(7.5, 7.5)), _full(GroundOcclusion.BLOCK_K))
	assert_eq(_v(img, Vector2(12, 7.5)), 255)
	assert_lt(_v(img, Vector2(9.6, 7.5)), 255, "темна смуга одразу біля стіни")


func test_fence_and_plant_darken_only_next_to_them() -> void:
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(16, 16), PackedVector3Array(), [], [Rect2(2, 8, 10, 0.05)], PackedVector3Array([Vector3(12, 3, 0.4)]))
	assert_lt(_v(img, Vector2(6, 8)), 255)
	assert_eq(_v(img, Vector2(6, 10)), 255)
	assert_lt(_v(img, Vector2(12, 3)), 255)
	assert_eq(_v(img, Vector2(12, 5.5)), 255)


## Джерела не множаться: де лягають кілька, темніє до найсильнішого з них, не глибше — кущ і паркан у
## гаю не роблять чорної плями.
func test_overlapping_sources_take_the_strongest_not_the_product() -> void:
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(24, 24), _forest_block(Vector2i(6, 6), 11), [Rect2(9.5, 9.5, 4, 4)], [Rect2(8, 14, 8, 0.05)], PackedVector3Array([Vector3(14, 14, 0.5)]))
	var strongest: float = maxf(GroundOcclusion.FOREST_K, maxf(GroundOcclusion.BLOCK_K, maxf(GroundOcclusion.FENCE_K, GroundOcclusion.PLANT_K)))
	assert_eq(_v(img, Vector2(11.5, 11.5)), _full(strongest))
	assert_eq(_v(img, Vector2(14, 14)), _full(strongest))


## Світ із кільцем починається з від'ємних клітинок дошки: джерела в координатах дошки.
func test_origin_shifts_board_coordinates_into_the_texture() -> void:
	var origin := Vector2i(-6, -6)
	var img: Image = GroundOcclusion.visibility(origin, Vector2i(24, 24), _forest_block(Vector2i(-1, -1), 11), [], [], PackedVector3Array())
	assert_eq(_v(img, Vector2(4, 4), origin), _full(GroundOcclusion.FOREST_K))
	assert_eq(_v(img, Vector2(17, 4), origin), 255)


func test_same_sources_give_the_same_bytes() -> void:
	var a: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(16, 16), _forest_block(Vector2i(3, 3), 4), [Rect2(9, 9, 2, 2)], [Rect2(1, 12, 6, 0.05)], PackedVector3Array([Vector3(12, 3, 0.4)]))
	var b: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(16, 16), _forest_block(Vector2i(3, 3), 4), [Rect2(9, 9, 2, 2)], [Rect2(1, 12, 6, 0.05)], PackedVector3Array([Vector3(12, 3, 0.4)]))
	assert_eq(a.get_data(), b.get_data())


const MAPS: Array[String] = ["river", "crossroads", "ridge"]
const BoardViewScene := preload("res://game/battle/board_view.tscn")
var _views: Dictionary = {}


func _cached(name: String) -> BoardView:
	if not _views.has(name):
		var m: MapData = load("res://maps/%s.tres" % name)
		var view: BoardView = BoardViewScene.instantiate()
		add_child(view)
		view.ring_map = m
		view.surface = m.surface
		view.relief_seed = m.name_key.hash()
		# Сезон — як у бою (Ridge — рання осінь, Crossroads — літо), а не типовий пізній.
		view.season = BattleLook.for_map_path(m.resource_path).season
		view.build(m.to_board())
		_views[name] = view
	return _views[name]


func after_all() -> void:
	for v: BoardView in _views.values():
		v.free()
	_views.clear()


## Маска лягає на повний матеріал землі до запікання, з хешем з CPU (підпис запеченого не читає GPU), і
## покриває весь світ разом із кільцем: ліс кільця теж кладе пляму.
func test_ground_gets_the_occlusion_of_the_whole_world(p = use_parameters(MAPS)) -> void:
	var view: BoardView = _cached(p)
	var mat: ShaderMaterial = view._ground.full_material()
	assert_true(mat.get_shader_parameter("has_occlusion"))
	var tex: Texture2D = mat.get_shader_parameter("occlusion_map")
	assert_not_null(tex)
	assert_true(tex.has_meta(&"content_hash"))
	var world: Vector2i = view._ground._world
	assert_eq(tex.get_size(), Vector2(world * GroundOcclusion.PX))
	assert_eq(mat.get_shader_parameter("occlusion_size"), Vector2(world))
	var img: Image = tex.get_image()
	assert_lt(img.get_data().count(255), img.get_data().size(), "на карті є що затінювати")


## Крони для плями — цілий ліс без пролому, однаковий для всіх: пролом їх не міняє.
func test_intact_crowns_ignore_broken_forest() -> void:
	var view: BoardView = _cached("river")
	var before: PackedVector3Array = view.forest().intact_crowns()
	assert_gt(before.size(), 100)
	var board: Board = (load("res://maps/river.tres") as MapData).to_board()
	var broken: Dictionary = {}
	for y in board.height:
		for x in board.width:
			if board.kind_at(Vector2i(x, y)) == Terrain.Kind.FOREST and broken.size() < 4:
				broken[Vector2i(x, y)] = true
	view.set_forest_broken(broken)
	assert_eq(view.forest().intact_crowns(), before)
	view.set_forest_broken({})


## Пролом лісу й розчавлене — знання гравця (§3.5): перебудова дошки дає ту саму маску.
func test_occlusion_ignores_what_a_player_knows(p = use_parameters(MAPS)) -> void:
	var view: BoardView = _cached(p)
	var before: int = (view._ground.full_material().get_shader_parameter("occlusion_map") as Texture2D).get_meta(&"content_hash")
	var forest: Array[Vector2i] = []
	var board: Board = (load("res://maps/%s.tres" % p) as MapData).to_board()
	for y in board.height:
		for x in board.width:
			if board.kind_at(Vector2i(x, y)) == Terrain.Kind.FOREST:
				forest.append(Vector2i(x, y))
	var broken: Dictionary = {}
	for c in forest.slice(0, 3):
		broken[c] = true
	view.set_forest_broken(broken)
	var crushed: Array[Vector2i] = []
	for y in board.height:
		for x in board.width:
			if board.kind_at(Vector2i(x, y)) != Terrain.Kind.FOREST and crushed.size() < 40:
				crushed.append(Vector2i(x, y))
	view.set_crushed_cells(crushed, true)
	view.build(board)
	var after: int = (view._ground.full_material().get_shader_parameter("occlusion_map") as Texture2D).get_meta(&"content_hash")
	# Кешований вигляд іде далі в інші тести — повертаємо його до незнання.
	view.set_forest_broken({})
	view.set_crushed_cells([] as Array[Vector2i], true)
	view.build(board)
	assert_eq(after, before)


func test_occlusion_strength_is_a_look_global_in_the_bake_signature() -> void:
	var rig := WeatherRig.new()
	add_child_autofree(rig)
	var look := BattleLook.new()
	look.occlusion = 0.8
	rig.apply(look)
	assert_eq(rig.applied_globals[&"ground_occlusion"], 0.8)
	var g: GroundSurface = _cached("river")._ground
	var a: int = g.bake_signature({&"ground_occlusion": 0.8})
	assert_ne(g.bake_signature({&"ground_occlusion": 0.5}), a)


const OCCLUSION_OF: Dictionary = {"river": 0.9, "crossroads": 1.0, "ridge": 0.88}


func test_every_map_look_sets_its_occlusion() -> void:
	for m in MAPS:
		assert_eq(BattleLook.for_map_path("res://maps/%s.tres" % m).occlusion, OCCLUSION_OF[m], m)


## На сонці пляма зсунута від сонця (art-direction: затінення лягає з тіньового боку); під хмарами — ні.
func test_sunny_look_shifts_the_pool_away_from_the_sun() -> void:
	var rig := WeatherRig.new()
	add_child_autofree(rig)
	var look := BattleLook.new()
	look.sky_clear = 1.0
	rig.apply(look)
	assert_ne(WeatherRig.sun_ground, Vector2.ZERO)
	assert_eq(rig.applied_globals[&"ground_occlusion_shift"], WeatherRig.sun_ground * GroundOcclusion.SUN_SHIFT)
	look.sky_clear = 0.0
	rig.apply(look)
	assert_eq(rig.applied_globals[&"ground_occlusion_shift"], Vector2.ZERO)
	var g: GroundSurface = _cached("river")._ground
	assert_ne(g.bake_signature({&"ground_occlusion_shift": Vector2(0.3, 0.1)}), g.bake_signature({&"ground_occlusion_shift": Vector2.ZERO}))


## Затінення лише в запечене: шейдер запеченої землі не отримує ще одного семплера (їх там уже 19, а
## в gl_compatibility — 16 одиниць).
func test_baked_runtime_shader_has_no_occlusion_sampler() -> void:
	var names: Array = (load("res://game/battle/shaders/ground_baked.gdshader") as Shader).get_shader_uniform_list().map(func(u: Dictionary) -> String: return u["name"])
	assert_false("occlusion_map" in names)
	assert_false("has_occlusion" in names)
	for path in ["res://game/battle/shaders/ground.gdshader", "res://game/battle/shaders/ground_bake.gdshader"]:
		var full: Array = (load(path) as Shader).get_shader_uniform_list().map(func(u: Dictionary) -> String: return u["name"])
		assert_true("occlusion_map" in full, path)


## Тонмапінг — поле вигляду карти: типовий лінійний, як було, і жодна карта його поки не міняє.
func test_look_tonemap_reaches_the_environment_and_defaults_to_linear() -> void:
	var rig := WeatherRig.new()
	add_child_autofree(rig)
	rig.apply(BattleLook.new())
	assert_eq(rig.environment.tonemap_mode, Environment.TONE_MAPPER_LINEAR)
	assert_eq(rig.environment.tonemap_exposure, 1.0)
	var look := BattleLook.new()
	look.tonemap_mode = Environment.TONE_MAPPER_ACES
	look.tonemap_exposure = 1.15
	look.tonemap_white = 6.0
	rig.apply(look)
	assert_eq(rig.environment.tonemap_mode, Environment.TONE_MAPPER_ACES)
	assert_almost_eq(rig.environment.tonemap_exposure, 1.15, 1e-6)
	assert_almost_eq(rig.environment.tonemap_white, 6.0, 1e-6)
	for m in MAPS:
		assert_eq(BattleLook.for_map_path("res://maps/%s.tres" % m).tonemap_mode, Environment.TONE_MAPPER_LINEAR, m)


## Інша карта чи зерно — інший ліс: крони для плями не лишаються від попередньої побудови, навіть коли
## глядач уже знає проломи.
func test_intact_crowns_follow_a_new_seed_even_with_broken_forest() -> void:
	var m: MapData = load("res://maps/river.tres")
	var a: BoardView = BoardViewScene.instantiate()
	add_child_autofree(a)
	a.ring_map = m
	a.surface = m.surface
	a.relief_seed = m.name_key.hash()
	a.build(m.to_board())
	var broken: Dictionary = {}
	var board: Board = m.to_board()
	for y in board.height:
		for x in board.width:
			if board.kind_at(Vector2i(x, y)) == Terrain.Kind.FOREST and broken.size() < 4:
				broken[Vector2i(x, y)] = true
	a.set_forest_broken(broken)
	a.relief_seed = m.name_key.hash() + 1
	a.build(m.to_board())
	var b: BoardView = BoardViewScene.instantiate()
	add_child_autofree(b)
	b.ring_map = m
	b.surface = m.surface
	b.relief_seed = m.name_key.hash() + 1
	b.build(m.to_board())
	assert_eq(a.forest().intact_crowns(), b.forest().intact_crowns())


## Точні тексели розмиття (детерміновані): смуга біля стіни й пляма за узліссям.
func test_blur_falloff_texels_are_pinned() -> void:
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(24, 24), _forest_block(Vector2i(6, 6), 11), [Rect2(18.5, 2.5, 3, 3)], [], PackedVector3Array())
	var got: Array[int] = [_v(img, Vector2(5.4, 11)), _v(img, Vector2(4.5, 11)), _v(img, Vector2(3, 11)), _v(img, Vector2(21.6, 4)), _v(img, Vector2(22, 4))]
	assert_eq(got, [168, 255, 255, 203, 255] as Array[int])


## Дальнє кільце розтягує свої дерева вшир (RING_WIDE), щоб рідший ліс читався зімкнутим; пляма йде за
## власною кроною, тож жодна крона кільця не ширша за найширшу крону дошки.
func test_ring_trees_shade_with_their_own_crown_not_the_widened_one() -> void:
	var view: BoardView = _cached("river")
	var board_max: float = 0.0
	var ring_max: float = 0.0
	var b: Board = (load("res://maps/river.tres") as MapData).to_board()
	var size := Vector2i(b.width, b.height)
	for c: Vector3 in view.forest().intact_crowns():
		if Rect2(Vector2(-0.5, -0.5), Vector2(size)).has_point(Vector2(c.x, c.y)):
			board_max = maxf(board_max, c.z)
		else:
			ring_max = maxf(ring_max, c.z)
	assert_gt(ring_max, 0.0)
	assert_lte(ring_max, board_max * 1.05)


## Голе дерево (береза пізньої осені) неба майже не закриває: під ним слабка пляма, а не глибина лісу.
func test_bare_trees_shade_lightly() -> void:
	var img: Image = GroundOcclusion.visibility(Vector2i.ZERO, Vector2i(24, 24), PackedVector3Array(), [], [], PackedVector3Array(), _forest_block(Vector2i(6, 6), 11))
	assert_eq(_v(img, Vector2(11, 11)), _full(GroundOcclusion.BARE_K))
	assert_lt(GroundOcclusion.BARE_K, GroundOcclusion.FOREST_K)


## Пізньої осені береза й кущі підліску голі (береза з листям, `Birch_R`, — ні): їх крони — окремо від листяних
## і хвойних, і на River їх приблизно стільки ж, скільки решти (~680 проти ~720). Колоди лежать на землі й неба не закривають — їх нема в жодному.
func test_late_birches_and_shrubs_are_bare_and_logs_shade_nothing() -> void:
	var f: ForestLayer = _cached("river").forest()
	var leafy: PackedVector3Array = f.intact_crowns()
	var bare: PackedVector3Array = f.intact_crowns(true)
	# Голих крон на Ріці 531 (берези, дуби й кущі без листя та підлісок до LOW_KEEP): точне число ловить і зниклі голі
	# дуби, і зайвий підріст.
	assert_eq(bare.size(), 531)
	for c: Vector3 in bare:
		assert_false(c in leafy)
	assert_true(f._is_bare("Birch_A"), "гола береза")
	assert_false(f._is_bare("Birch_R"), "береза з листям не гола: під нею тінь намету")
	assert_true(f._is_bare("Oak_A"), "голий дуб пізньої бібліотеки (oak_a_bare)")
	assert_true(f._is_bare("Oak_B"), "голий дуб пізньої бібліотеки (oak_b_bare)")
	assert_false(f._is_bare("Oak_R"), "дуб з листям")
	assert_false(f._is_bare("Spruce_A"), "хвоя не гола")
	for e: Dictionary in f.board_plan:
		if String(e["node"]).begins_with("Log"):
			var at := Vector3(e["pos"].x, e["pos"].y, float(e["r"]))
			assert_false(at in leafy or at in bare, "колода")


## Підлісок (не вищий за ForestLayer.LOW_KEEP) неба не закриває, як і голе дерево: під ним слабка пляма BARE_K, а не
## глибина намету. Інакше там, де дерево біля дроту стало кущем (Ridge, південно-східний гай), земля між кущами лягала
## майже чорними дірами посеред лісу.
func test_low_undergrowth_shades_like_a_bare_tree() -> void:
	var f: ForestLayer = _cached("ridge").forest()
	var leafy: PackedVector3Array = f.intact_crowns()
	var bare: PackedVector3Array = f.intact_crowns(true)
	var low: int = 0
	for e: Dictionary in f._intact_plan:
		if e["ground"] or String(e["node"]).begins_with("Log"):
			continue
		var top: float = float(f._lib[e["node"]]["h"]) * (e["xf"] as Transform3D).basis.get_scale().y
		var at := Vector3(e["pos"].x, e["pos"].y, float(e["r"]))
		if top <= ForestLayer.LOW_KEEP:
			low += 1
			assert_true(at in bare and not at in leafy, "%s %.2f: підлісок" % [e["node"], top])
		elif not f._is_bare(e["node"]):
			assert_true(at in leafy, "%s %.2f: дерево" % [e["node"], top])
	assert_gt(low, 20, "передумова: підлісок на Ridge")
