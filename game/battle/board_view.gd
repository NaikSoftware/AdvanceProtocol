class_name BoardView
extends Node3D
## Рендерить дошку: одну суцільну землю (GroundSurface, Phase 5a) і поверх неї
## контури та кола оверлеїв — так тримається бюджет ~100 draw calls (§8).
##
## §3.5: туман ховає ворожих юнітів і їхні міни, ніколи місцевість. Вона
## публічна з першого ходу й на повній яскравості, тож у BoardView свідомо
## немає ані apply_fog, ані будь-якого зв'язку з тайловою видимістю —
## приглушений тайл сам був би підказкою, а контур зони руху, що огинає
## нерозвідану перешкоду, видав би її не гірше за сам тайл. Ховати юнітів —
## робота інших вузлів (Task 2.4, Task 2.10), не цього.

## LAYER_PATH — окремий шар для контуру шляху (§3.13): шлях лежить УСЕРЕДИНІ
## зони руху, тобто малюється поверх її контурів, тож у нього власний шар.
## LAYER_INSPECT — кільця оглянутого юніта (Task 14): окремо від LAYER_TARGETS, бо
## режими верби й дрона замінюють свої тайли, а кільце вибраного юніта живе поруч.
enum { LAYER_ZONES, LAYER_PATH, LAYER_TARGETS, LAYER_INSPECT }

## Шар рендеру для накладок (контури, кільця). Не шар світу (1): зонд відбиттів
## знімає шар 1, і накладки активного гравця в знімку побачив би наступний гравець
## у річці. Шар 2 — юніти, 3 — міни (MineLayer.MARKER_LAYER). Лінії, які домальовують крони лісу
## (шар листя, FOLIAGE_LAYER), шейдер крони малює лише для камери з цим шаром — зонд їх теж не бачить.
const OVERLAY_LAYER: int = 4
## Шар листя (ForestLayer, VegetationLayer): зонд його знімає завжди, а відбиває на ньому лише з MSAA
## (`apply_msaa`).
const FOLIAGE_LAYER: int = 5
const FOLIAGE_BIT: int = 1 << (FOLIAGE_LAYER - 1)

## Крок часу імли (`fog_time` у surroundings.gdshaderinc), секунд. Кожне оновлення коштує
## один намальований кадр: на 10 Гц дошка без руху малює 10 кадрів на секунду, а крок не міняє
## жодного пікселя більш як на 2/255; на 5 Гц край клуба вже стрибає, на 2 Гц — видимо.
const FOG_TICK: float = 0.1

## Контури зон руху малюються поверх усіх ефектів (вогонь, дим, дощ, дроти, спалахи BattleFx):
## серед рівних пріоритетів порядок залежить від камери, а зони мають бути видно завжди (§3.2).
## Нижче за UnitView.OVERLAY_PRIORITY, щоб смужки здоров'я лишались зверху.
const CONTOUR_PRIORITY: int = 4

## Геометрія лінії контуру (§3.13, draw_contour нижче): тонка суцільна лінія точно по межі
## клітинок, а не ще один пофарбований тайл. Спільне ребро двох клітинок малюється один раз.
## Лінія зони тонка й напівпрозора: підказка шляху на ґрунті, а не головний акцент кадру.
const _CONTOUR_WIDTH: float = 0.02
const _CONTOUR_ALPHA: float = 0.7
## Compatibility змішує прозоре в sRGB: тонка лінія з альфою 0,7 там на землі й на кронах ледь
## відрізнялась від тла. Вища альфа дає той самий контраст, що 0,7 на Mobile.
const _CONTOUR_ALPHA_COMPAT: float = 0.85
## Кільце дальності: тонка межа на радіусі й легка смуга від неї всередину, тайлів — ті самі
## FR_LINE_W і FR_GRAD_W у fire_ring.gdshaderinc (тест звіряє). Смуга сталої ширини, не від радіуса:
## вона гасне задовго до юніта, і більша частина круга лишається чистою.
const RING_LINE_W: float = 0.045
const RING_GRAD_W: float = 0.6
## Сітка кільця виходить за радіус на стільки: на найдальшому зумі (піксель на ґрунті до ~0,05 тайла)
## межа суцільна на 1,5 пікселя, тож півширина 1,25 пікселя плюс пів пікселя згладжування.
const RING_OUTER: float = 0.15
## Запас сітки всередину за смугою: згладжування її внутрішнього краю.
const RING_INNER_MARGIN: float = 0.05
## Зсув сортування кільця: серед прозорих того самого пріоритету воно завжди перше, тобто під
## контурами зон, хоч як далеко від камери кожне. Більший за будь-яку різницю відстаней на дошці.
const RING_SORT_OFFSET: float = -100.0
const _RING_SHADER: Shader = preload("res://game/battle/shaders/fire_ring.gdshader")
## Відрізок клітинки на кожен відлік поля висот: вершини стрічки лягають на ті самі відліки, з яких
## крона лісу шукає землю під собою, і лінія на вході під крону не ламається.
const _CONTOUR_PIECES: int = TerrainHeight.SAMPLES_PER_TILE
## Над землею (y = 0) і над маркерами мін (MineLayer.MARKER_Y = 0.06), щоб не
## z-fight'ити ні з тим, ні з іншим.
const _CONTOUR_Y: float = 0.04
## Покриття настилу на 6.4 см над deck_y (TerrainHeight, коментар SEAT_TOP): риска трохи вище за нього.
const _CONTOUR_Y_BRIDGE: float = 0.09
const _CONTOUR_BRIDGE_SHADER: Shader = preload("res://game/battle/shaders/contour_bridge.gdshader")
## Форми міток цілей під юнітом (draw_marks): квадрат загрози дрона, кільце прицілу й загроз гармати, хрест
## забороненої цілі. Номер — порядок малювання (кільце над квадратом, де вони торкаються) і стовпець у
## картці для крон; ті самі UM_SQUARE, UM_RING, UM_CROSS у unit_mark.gdshaderinc (тест звіряє).
const MARK_SQUARE: int = 0
const MARK_RING: int = 1
const MARK_CROSS: int = 2
const _MARK_SHAPES: int = 3
## Розміри — ті самі UM_RADIUS, UM_LINE_W, UM_HALO_W, UM_SQUARE_HALF і UM_CROSS_HALF (тест звіряє). Кільце й
## квадрат у межах клітинки; підкладку шейдер обрізає на UM_CELL_IN (0,4925) від центру по осі на будь-якому зумі.
const MARK_RADIUS: float = 0.44
const MARK_LINE_W: float = 0.055
const MARK_HALO_W: float = 0.105
const MARK_SQUARE_HALF: float = 0.44
const MARK_CROSS_HALF: float = 0.30
## Сітка мітки сягає від центру на стільки: підкладка з згладжуванням на найдальшому зумі, углиб
## ракурсу найпологішої камери (38°), де піксель на ґрунті найдовший.
const MARK_REACH: float = 0.6
## Мітка — над контурами й кільцем серед прозорих того самого пріоритету: вона про юніта, а не про
## місцевість. Більший за будь-яку різницю відстаней на дошці.
const MARK_SORT_OFFSET: float = 100.0
const _MARK_SHADER: Shader = preload("res://game/battle/shaders/unit_mark.gdshader")

## Косметичний підтип клітинок (MapData.surface); лише вигляд землі, тримається між перебудовами.
var surface: PackedByteArray = PackedByteArray()
## Seed косметичного рельєфу — з імені карти (battle_screen), щоб та сама карта мала той самий рельєф.
var relief_seed: int = 0
## Карта, з якої береться кільце довкола дошки (MapData.outer_*); null чи карта без кільця — світ
## закінчується краєм дошки. Лише вигляд: Board кільця не має.
var ring_map: MapData = null
## Пора року землі (BattleLook.season): `late` — звичайні файли, `summer` / `early` — сезонні.
## Ставити до першого build(): текстури землі вантажаться один раз.
var season: StringName = &"late"
## Будівлі кидають тінь сонця (PropLayer.structure_shadows): на сонячній карті без неї дім висить.
## Ставить екран бою з вигляду карти до першого build().
var structure_shadows: bool = false
## Сонце карти для запеченої тіні лісу (ForestLayer): напрям НА сонце й частка світла, яку
## забирає крона. Ставить екран бою з вигляду карти до першого build().
var sun_dir := Vector3(0.5, 0.7071, 0.5)
var forest_shadow: float = 0.15
## Світло крон лісу з вигляду карти (BattleLook.foliage_floor, foliage_wrap, foliage_cap); set_foliage_light ставить і
## на ліс.
var foliage_floor: float = 0.12
var foliage_wrap: float = 0.3
var foliage_cap: float = ForestLayer.BROADLEAF_CAP.x
## Мокра карта (PropLayer.wet): ставить екран бою з вигляду карти до першого build().
var wet: bool = false
## Час імли для всіх матеріалів світу; з боєм не скидається, бо візерунку однаково, з якого
## часу пливти.
static var fog_time: float = 0.0
## Таймер `FOG_TICK`; лише з кільцем — без нього імли нема.
var _fog_clock: Timer
## Кільце й розмір дошки останньої побудови: для імли на руїнах мостів кільця й лінії межі на
## настилах дошки.
var _ring: int = 0
var _board_size: Vector2i = Vector2i.ZERO
## Карта висот поточної дошки; ця ж поверхня — TerrainHeight.active для всіх, хто лежить на землі.
var _height: TerrainHeight
## Поле висот, спечене заздалегідь (height_job на робочому потоці): наступний крок TERRAIN бере його
## замість власного запікання й обнуляє.
var prebaked_height: TerrainHeight
var _height_signature: String = ""
## Клас кожної клітинки (вода/пагорб/дорога/майданчик/інше), з яких складається рельєф: міст
## ціле/підірваний — той самий клас, тож перебудова мосту карту не перебакує.
var _height_kind_classes: PackedByteArray = PackedByteArray()
## Земля переживає build(): масиви її текстур не перевантажуються на кожен міст.
var _ground: GroundSurface
## Шрами бою (ScarMap) — їх тримає екран бою; земля отримує текстури на кожен build(),
## бо build() створює їй новий матеріал.
var scar_map: ScarMap
var _water: WaterSurface
## Зонд відбиттів знімає світ (шар 1) рівно один раз і теж переживає build():
## новий знімок посеред партії міг би захопити тимчасові вузли на дошці.
## §3.5: шар юнітів (UnitView.UNIT_LAYER) у cull_mask не входить ніколи.
var _probe: ReflectionProbe
## Скільки разів зонд просили зняти світ (створення + кожна перебудова) — для тестів.
var probe_captures_requested: int = 0
## Будівлі, мости й дрібні пропси (PropLayer). Переживає build(): набір клітинок під юнітами й
## розчавлених лишається між перебудовами мосту.
var _props: PropLayer
## Очерет, рогіз і кущі на берегах (VegetationLayer); перебудовується з кожним build().
var _vegetation: VegetationLayer
## Ліс на клітинках FOREST дошки й кільця (ForestLayer); переживає build(): розкид дорогий, а
## перебудова мосту лісу не міняє.
var _forest: ForestLayer
## тайл -> вид тайлу під ним.
var _kind_by_cell: Dictionary = {}
## шар контуру -> Array[Dictionary] сегментів {cell, dir, color}, які зараз
## намальовані draw_contour(). Читається тестами напряму — той самий прийом,
## що й решта стану вигляду: колір екземпляра мультимешу
## не читається назад під headless (R4/R16), тож перевіряється те, ЩО туди
## подали, а не намальований піксель.
var _contour_segments: Dictionary = {}
## шар контуру -> MultiMeshInstance3D цього шару, щоб clear_contour() міг
## звільнити рівно свій вузол, не займаючи вузли інших шарів контуру.
var _contour_nodes: Dictionary = {}
## шар -> Array[Dictionary] кіл {center: Vector2i, radius: int, color: Color}
## (draw_circles) і їхні вузли — той самий прийом, що й у контурів.
var _circles: Dictionary = {}
var _circle_nodes: Dictionary = {}
## Мітки цілей {center: Vector2i, shape: int, color: Color} (draw_marks) і їхній один вузол.
var _marks: Array[Dictionary] = []
var _mark_node: MeshInstance3D
## Картка міток для крон (mark_cells): клітинка дошки — тексель.
var _mark_image: Image
## Та сама картка текстурою — для крон і кілець дальності; null — міток нема.
var _mark_tex: ImageTexture
## Усі шари контурів, зведені в картку ребер для крон лісу (ForestLayer.set_contour_edges): крона
## закрила б стрічку на землі, тож лінію під собою малює сама. Одна текстура на розмір дошки.
var _edge_image: Image
var _edge_tex: ImageTexture


func _exit_tree() -> void:
	if TerrainHeight.active == _height:
		TerrainHeight.active = null


static func _classes(board: Board) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(board.width * board.height)
	for y in board.height:
		for x in board.width:
			var kind: int = board.kind_at(Vector2i(x, y))
			var c := 0
			if kind == Terrain.Kind.WATER or kind == Terrain.Kind.BRIDGE or kind == Terrain.Kind.BRIDGE_DESTROYED:
				c = 1
			elif kind == Terrain.Kind.HILL:
				c = 2
			elif kind == Terrain.Kind.ROAD:
				c = 3
			elif kind == Terrain.Kind.BUILDING or kind == Terrain.Kind.RUBBLE:
				c = 4
			out[y * board.width + x] = c
	return out


## Прогрів поля висот на робочому потоці. Не чиста: з кільцем > 0 `GroundLod.axes` дописує статичну
## пам'ять осей (під м'ютексом, бо її читає й головний потік, коли будує землю), а
## `TerrainHeight.bake(cache = true)` читає й пише диск через `BuildCache`. Безпечно, бо дерева
## сцени, `_height` та інших полів вигляду завдання не торкається, а головний потік за час завдання
## лише опитує лічильник `progress`. Порожній Callable — поле вже відповідає дошці й запікати
## нічого. Результат кладуть у prebaked_height до кроку TERRAIN з build_steps().
func height_job(board: Board, progress: TerrainHeight.BakeProgress = null) -> Callable:
	if board.width <= 0 or board.height <= 0:
		return Callable()
	var plan: Dictionary = _plan(board)
	if _height != null and plan["signature"] == _height_signature and _height_kind_classes == _classes(board):
		return Callable()
	var world: Board = plan["world"]
	var world_surface: PackedByteArray = plan["world_surface"]
	var ring: int = plan["ring"]
	var seed_value: int = relief_seed
	return func() -> TerrainHeight:
		return TerrainHeight.bake(world, 0, seed_value, world_surface, ring, true, progress)


## Усе, що кроки побудови й height_job беруть від дошки: кільце, світ, його поверхня й підпис поля.
func _plan(board: Board) -> Dictionary:
	var ring: int = Surroundings.ring_of(ring_map) if board.width > 0 and board.height > 0 else 0
	return {
		"ring": ring,
		"world": Surroundings.world_board(board, ring_map) if ring > 0 else board,
		"world_surface": Surroundings.world_surface(ring_map) if ring > 0 else surface,
		"signature": "%d:%d:%d:%d:%d" % [board.width, board.height, relief_seed, hash(surface), ring],
	}


func build(board: Board) -> void:
	for step in build_steps(board):
		step.call()


## Побудова дошки впорядкованим списком кроків: build() проганяє їх підряд, а завантажувач — із
## кадром між ними. Без await всередині, щоб синхронні виклики (тести, setup()) лишились
## синхронними. Кроки ділять ctx: те, що крок виніс, наступний бере звідси.
func build_steps(board: Board) -> Array[Callable]:
	var ctx: Dictionary = _plan(board)
	var steps: Array[Callable] = []
	steps.append(func() -> void:
		_build_terrain(board, ctx))
	steps.append(func() -> void:
		_build_buildings(board, ctx))
	steps.append(func() -> void:
		_build_fields(board, ctx))
	steps.append(func() -> void:
		_build_forest(board, ctx))
	steps.append(func() -> void:
		_build_paths(board, ctx))
	steps.append(func() -> void:
		_build_finish(board, ctx))
	return steps


func _build_terrain(board: Board, ctx: Dictionary) -> void:
	# free(), не queue_free(): відкладене звільнення лишає щойно відкріплений
	# вузол «сиротою» до наступного кадру, а тести це фіксують як витік.
	for child in get_children():
		if child != _ground and child != _water and child != _probe and child != _fog_clock and child != _props and child != _forest:
			child.free()
	_kind_by_cell.clear()
	# Вузли контуру щойно звільнені циклом free() вище (вони теж діти цього
	# Node3D) — без цього _contour_nodes лишав би посилання на вже мертві
	# вузли, і наступний clear_contour() спробував би звільнити їх удруге.
	_contour_segments.clear()
	_contour_nodes.clear()
	_circles.clear()
	_circle_nodes.clear()
	_marks.clear()
	_mark_node = null

	for y in board.height:
		for x in board.width:
			_kind_by_cell[Vector2i(x, y)] = board.kind_at(Vector2i(x, y))

	_ring = ctx["ring"]
	_board_size = Vector2i(board.width, board.height)
	if _ground == null:
		_ground = GroundSurface.new()
		_ground.hold_until_baked = hold_ground_until_baked
		_ground.name = "Ground"
		_ground.season = &"" if season == &"late" else season
		add_child(_ground)
	# Рельєф бакається раз на карту: підірваний міст міняє вид клітинки, але не форму землі.
	# Підтип покриття (surface) теж міняє рельєф: від нього залежать тип і ширина дороги, а з
	# ними вирівнювання землі.
	# Світ — дошка разом із кільцем автора: рельєф, вода й дороги течуть крізь нього одним
	# запіканням.
	var ring: int = ctx["ring"]
	var world: Board = ctx["world"]
	var world_surface: PackedByteArray = ctx["world_surface"]
	var signature: String = ctx["signature"]
	if board.width <= 0 or board.height <= 0:
		_height = null
	elif prebaked_height != null:
		# Поле щойно спечене на робочому потоці (height_job): беремо його як є, без другого запікання.
		_height = prebaked_height
		_height_signature = signature
		_height_kind_classes = _classes(board)
	elif _height == null or signature != _height_signature or _height_kind_classes != _classes(board):
		_height = TerrainHeight.bake(world, 0, relief_seed, world_surface, ring, true)
		_height_signature = signature
		_height_kind_classes = _classes(board)
	prebaked_height = null
	TerrainHeight.active = _height
	_ground.build(world, 0, world_surface, _height, ring)
	if scar_map != null and _ground.full_material() != null:
		scar_map.apply(_ground.full_material())

	if _water == null:
		_water = WaterSurface.new()
		_water.name = "Water"
		add_child(_water)
	var kinds: Image = _ground.kind_image()
	_water.build(world, 0, null if kinds.is_empty() else ImageTexture.create_from_image(kinds), _height, ring)


func _build_buildings(board: Board, ctx: Dictionary) -> void:
	var ring: int = ctx["ring"]
	var world: Board = ctx["world"]
	var world_surface: PackedByteArray = ctx["world_surface"]
	if _props == null:
		_props = PropLayer.new()
		_props.name = "Props"
		add_child(_props)
	_props.structure_shadows = structure_shadows
	_props.wet = wet
	_props.garden_green = {&"summer": 1.0, &"early": 0.5}.get(season, 0.15)
	var fields: Array[Rect2] = []
	for r in _ground.field_edges:
		fields.append(Rect2(r.position - Vector2(ring, ring), r.size))
	var spawns: Array[Vector2i] = []
	if ring_map != null:
		for sp: Dictionary in ring_map.spawns:
			spawns.append(sp["pos"])
	# Ключ запеченого — усе, з чого PropLayer і рослини розставляються і з чого PropLayer рахує стежки;
	# підірвані мости не зводяться до цілих, бо PropLayer їх розрізняє.
	var ship_parts: Array = [world.tiles, world_surface, ring, relief_seed, _map_key(), spawns, season, _board_size]
	_props.build(world, ring, _board_size, _height, _map_key(), _half_dir(board), fields, spawns, ship_parts)
	# Майданчики під будівлями змінили поле висот: меш землі лягає на нього.
	_ground.refit(_height, _board_size, ring)
	ctx["fields"] = fields
	ctx["ship_parts"] = ship_parts


func _build_fields(board: Board, ctx: Dictionary) -> void:
	var fields: Array[Rect2] = ctx["fields"]
	var ship_parts: Array = ctx["ship_parts"]
	_vegetation = VegetationLayer.new()
	_vegetation.name = "Vegetation"
	_vegetation.cast_shadows = structure_shadows
	add_child(_vegetation)
	_vegetation.build(board, _height, fields, relief_seed, season, _props, VillageLayout.for_map(_map_key()).get("homes", []), ship_parts)
	_water.set_reeds(VegetationLayer.reed_mask(_vegetation.placements, Vector2i(board.width, board.height)),
			Vector2i(board.width, board.height))


func _build_forest(board: Board, ctx: Dictionary) -> void:
	_building_cells.clear()
	for y in board.height:
		for x in board.width:
			if board.kind_at(Vector2i(x, y)) == Terrain.Kind.BUILDING:
				_building_cells.append(Vector2i(x, y))
	var ring: int = ctx["ring"]
	var world: Board = ctx["world"]
	var world_surface: PackedByteArray = ctx["world_surface"]
	if _forest == null:
		_forest = ForestLayer.new()
		_forest.name = "Forest"
		add_child(_forest)
	_forest.sun_dir = sun_dir
	_forest.shadow_strength = forest_shadow
	_forest.set_foliage_light(foliage_floor, foliage_wrap, foliage_cap)
	_forest.spans = _props.span_lines()
	_forest.fences.assign(VegetationLayer.obstacles(_props)["fences"])
	if board.width > 0 and board.height > 0:
		_forest.build(world, world_surface, ring, _board_size, season, relief_seed)
	_publish_solid_cells()


func _build_paths(board: Board, ctx: Dictionary) -> void:
	var ship_parts: Array = ctx["ship_parts"]
	# Стежки публічні (§3.5): маска зносу не залежить від туману й ставиться разом із землею.
	if _ground.full_material() != null and not _props.footpaths.is_empty():
		Footpaths.apply(_ground.full_material(), Footpaths.bake(_props.footpaths, _props.trodden, _board_size, _dry_grid(), true, ship_parts), _board_size)
	_apply_occlusion(ctx)


## Затінення землі (GroundOcclusion) на повний матеріал, до запікання. Лише з даних карти й розставленого з
## них при побудові — крони цілого лісу (без пролому), будівлі, мости, паркани, кущі й дерева поза лісом, — а
## не з проламаного чи розчавленого (§3.5): маска однакова для всіх гравців.
func _apply_occlusion(ctx: Dictionary) -> void:
	var mat: ShaderMaterial = _ground.full_material()
	if mat == null:
		return
	var world: Board = ctx["world"]
	var ring: int = ctx["ring"]
	var origin := Vector2i(-ring, -ring)
	var crowns: PackedVector3Array = _forest.intact_crowns() if _forest != null else PackedVector3Array()
	var bare: PackedVector3Array = _forest.intact_crowns(true) if _forest != null else PackedVector3Array()
	var obst: Dictionary = VegetationLayer.obstacles(_props)
	var plants := PackedVector3Array()
	if _vegetation != null:
		for pl: Dictionary in _vegetation.placements:
			# Очерет стоїть у воді: темну воду під ним малює шейдер води (reed_mask).
			if pl["kind"] == "bush" or pl["kind"] == "tree":
				var at: Vector3 = pl["pos"]
				plants.append(Vector3(at.x, at.z, VegetationLayer.crown_of(pl["node"]) * float(pl.get("scale", 1.0))))
	var img: Image = GroundOcclusion.visibility(origin, Vector2i(world.width, world.height), crowns, obst["roofs"], obst["fences"], plants, bare)
	mat.set_shader_parameter("has_occlusion", true)
	mat.set_shader_parameter("occlusion_map", GroundBake.tagged(img))
	mat.set_shader_parameter("occlusion_size", Vector2(world.width, world.height))


func _build_finish(board: Board, ctx: Dictionary) -> void:
	var ring: int = ctx["ring"]
	if ring > 0:
		# Під найнижчою точкою землі: усередині кільця його закриває земля, за ним — лише він.
		add_child(Surroundings.skirt(Vector2i(board.width, board.height), _height.min_height() - 0.5))
		if _fog_clock == null:
			_fog_clock = Timer.new()
			_fog_clock.name = "FogClock"
			_fog_clock.wait_time = FOG_TICK
			_fog_clock.autostart = true
			_fog_clock.timeout.connect(_tick_fog)
			add_child(_fog_clock)
	if _fog_clock != null:
		# Без кільця імли нема: годинник стоїть і не будить кадр.
		_fog_clock.paused = ring == 0
	# Ліс переживає build(), а контури й кола щойно зняті: крони не мусять тримати старі лінії.
	_publish_contours()
	_publish_circles()
	_publish_marks()

	# Розмір дошки сталий у межах партії, тож коробку задаємо лише раз; перезйомку
	# після перебудови просить rebuild_tiles явно (_request_probe_capture).
	if _probe == null:
		_probe = ReflectionProbe.new()
		_probe.name = "ReflectionProbe"
		_probe.update_mode = ReflectionProbe.UPDATE_ONCE
		_probe.cull_mask = 1 | FOLIAGE_BIT
		_probe.box_projection = true
		# З кільцем зонд гасне плавно за 1.5 клітинки від краю коробки (дошка + 2): інакше вода
		# кільця міняла б яскравість різкою прямою лінією. Клітинки дошки лишаються в неослабленій
		# частині.
		_probe.blend_distance = 1.5 if ring > 0 else 0.0
		# Коробка від y = -1 до 11 і на 2 клітинки ширша за дошку: на межі коробки
		# зонд гасне, і вода крайніх клітинок чорніла б. Знімок — з висоти 1.5.
		_probe.size = Vector3(board.width + 4, 12.0, board.height + 4)
		_probe.position = Vector3((board.width - 1) * 0.5, 5.0, (board.height - 1) * 0.5)
		_probe.origin_offset = Vector3(0.0, -3.5, 0.0)
		add_child(_probe)
		probe_captures_requested += 1

## Малює контур шару з тонких рисок, а не заливкою тайлів (§3.13: «контур,
## не заливка» — і зони руху, і шлях мусять лишати місцевість та бойові сліди під
## собою видимими). Кожен сегмент — {cell: Vector2i, dir: Vector2i, color:
## Color}: тонка риска вздовж ребра `cell` з боку `dir`, а не перефарбування
## всього тайла. Замінює попередній контур цього шару —
## §3.2 «перемальовується після кожної дії» означає заміну.
##
## Один MultiMeshInstance3D на шар (не на сегмент) — ті самі draw-call міркування,
## що й у суцільної землі: дошка складається з десятків сегментів
## контуру за раз, і кожен окремим вузлом уже помітно проти бюджету §8.
func draw_contour(segments: Array[Dictionary], layer: int) -> void:
	clear_contour(layer)
	var kept: Array[Dictionary] = []
	for seg in segments:
		if _kind_by_cell.has(seg["cell"]):
			kept.append(seg)
	_contour_segments[layer] = kept
	_publish_contours()
	if kept.is_empty():
		return

	# Усі відрізки шару — один стрічковий меш, накладений на ґрунт (кожна вершина бере висоту з
	# карти висот), у MultiMesh з одним екземпляром. Відрізки клітинок складаються в суцільну
	# лінію: кінці стикуються з сусідом на прямій і сходяться на кутах без хрестиків (_stroke_end).
	# Кожне фізичне ребро — одна лінія: спільне ребро двох клітинок шляху, межа золотої й червоної
	# зон. Перемагає пізніший сегмент (ZoneOverlay кладе золото після червоного).
	var edges: Dictionary = {}
	var lines: Array[Dictionary] = []
	for i in range(kept.size() - 1, -1, -1):
		var key: String = _edge_key(kept[i]["cell"], kept[i]["dir"])
		if not edges.has(key):
			edges[key] = true
			lines.append(kept[i])
	# Дві поверхні: [0] на ґрунті — з тестом глибини: будівлі, огорожі й юніти її закривають, а під
	# кроною лінію малює сама крона (_publish_contours); [1] на мосту —
	# поверх поручнів і бордюрів, але під юнітами (contour_bridge.gdshader), тим самим квадратом
	# клітинки, що й на ґрунті, навіть де він ширший за настил.
	var verts: Array[PackedVector3Array] = [PackedVector3Array(), PackedVector3Array()]
	var colors: Array[PackedColorArray] = [PackedColorArray(), PackedColorArray()]
	var indices: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
	for seg in lines:
		var cell: Vector2i = seg["cell"]
		var dir: Vector2i = seg["dir"]
		var along := Vector3(1.0, 0.0, 0.0) if dir.x == 0 else Vector3(0.0, 0.0, 1.0)
		var side := Vector3(0.0, 0.0, 1.0) if dir.x == 0 else Vector3(1.0, 0.0, 0.0)
		# На мосту лінія лежить на висоті настилу, а не в руслі під ним.
		var on_bridge: bool = _kind_by_cell[cell] == Terrain.Kind.BRIDGE and TerrainHeight.active != null
		var deck: float = TerrainHeight.active.deck_y(cell) if on_bridge else 0.0
		var surf: int = 1 if on_bridge else 0
		var mid := Vector3(cell.x + dir.x * 0.5, 0.0, cell.y + dir.y * 0.5)
		var along_i := Vector2i(int(along.x), int(along.z))
		var from: float = _stroke_end(edges, seg, -along_i)
		var to: float = _stroke_end(edges, seg, along_i)
		var base: int = verts[surf].size()
		# Колір зони — лінійний; у вершину він іде в sRGB (vertex_color_is_srgb), бо Compatibility лінійний
		# колір вершин бере як є й темнить, а sRGB обидва рендерери переводять однаково.
		var color: Color = (seg["color"] as Color).linear_to_srgb()
		color.a *= _contour_alpha()
		for k in _CONTOUR_PIECES + 1:
			var c: Vector3 = mid + along * lerpf(from, to, float(k) / _CONTOUR_PIECES)
			for sgn: float in [-1.0, 1.0]:
				var p: Vector3 = c + side * (sgn * _CONTOUR_WIDTH * 0.5)
				var y: float = deck + _CONTOUR_Y_BRIDGE if on_bridge else maxf(TerrainHeight.ground_y(p.x, p.z), TerrainHeight.WATER_LEVEL) + _CONTOUR_Y
				verts[surf].append(Vector3(p.x, y, p.z))
				colors[surf].append(color)
			if k > 0:
				var i: int = base + k * 2
				indices[surf].append_array([i - 2, i - 1, i, i - 1, i + 1, i])
	var ribbon := ArrayMesh.new()
	for surf in 2:
		if verts[surf].is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts[surf]
		arrays[Mesh.ARRAY_COLOR] = colors[surf]
		arrays[Mesh.ARRAY_INDEX] = indices[surf]
		ribbon.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		ribbon.surface_set_material(ribbon.get_surface_count() - 1, _contour_material(surf == 1))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = ribbon
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D.IDENTITY)

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Contour%d" % layer
	mmi.multimesh = mm
	mmi.layers = 1 << (OVERLAY_LAYER - 1)
	# Лінії різних шарів можуть лягти на те саме ребро (шлях по межі зони): пізніший шар завжди
	# зверху, а не за відстанню до камери, що міняла б колір лінії при прокручуванні.
	mmi.sorting_offset = float(layer) * 0.01
	add_child(mmi)
	_contour_nodes[layer] = mmi


## Ключ фізичного ребра: те саме ребро з боку будь-якої з двох клітинок дає той самий ключ.
static func _edge_key(cell: Vector2i, dir: Vector2i) -> String:
	if dir.x < 0 or dir.y < 0:
		cell += dir
		dir = -dir
	return "%d,%d,%d,%d" % [cell.x, cell.y, dir.x, dir.y]


## Де кінчається лінія ребра в бік `toward` (у частках клітинки від середини ребра). Далі по
## прямій є ребро — рівно до кута, впритул до нього. Інакше це кут: ребро вздовж X заходить на
## півширини за кут і накриває його, ребро вздовж Z не доходить на півширини — кут зафарбований
## рівно один раз, без хрестика й без темної плями від подвійної прозорості.
static func _stroke_end(edges: Dictionary, seg: Dictionary, toward: Vector2i) -> float:
	var sgn: float = float(toward.x + toward.y)
	if edges.has(_edge_key(seg["cell"] + toward, seg["dir"])):
		return sgn * 0.5
	var along_x: bool = toward.x != 0
	return sgn * (0.5 + (_CONTOUR_WIDTH * 0.5 if along_x else -_CONTOUR_WIDTH * 0.5))


## Перебудова тайлів після зміни виду (міст підірвано чи відновлено, BridgeChanged).
## build() знімає й контури, а зони й цілі в цю мить досі правдиві — тож
## малюємо їх наново тими самими сегментами.
## Земля пектиметься (GroundSurface.hold_until_baked): ставить бій, що вантажиться поетапно на пристрої.
var hold_ground_until_baked: bool = false


## Пече статичну частину землі (GroundSurface.bake) з глобальними uniform-ами вигляду `globals`.
func bake_ground(globals: Dictionary, progress: Callable = Callable()) -> void:
	if _ground == null:
		return
	await _ground.bake(globals, progress)
	# Зонд знімає світ раз, а під завантаженням земля до запікання схована: без нової зйомки у відбитті
	# води землі не було б.
	if _probe != null:
		_request_probe_capture()


## Скільки тривало останнє запікання землі, мс.
func ground_bake_msec() -> int:
	return _ground.bake_msec if _ground != null else 0


func rebuild_tiles(board: Board) -> void:
	var kept: Dictionary = _contour_segments.duplicate()
	var kept_circles: Dictionary = _circles.duplicate()
	var kept_marks: Array[Dictionary] = _marks.duplicate()
	build(board)
	_request_probe_capture()
	for layer: int in kept:
		var segs: Array[Dictionary] = []
		segs.assign(kept[layer])
		draw_contour(segs, layer)
	for layer: int in kept_circles:
		var circles: Array[Dictionary] = []
		circles.assign(kept_circles[layer])
		draw_circles(circles, layer)
	draw_marks(kept_marks)


## Кільце дальності (§3.13, docs/ui/overlays.md): одне геометричне коло, не контур
## тайлів — радіус у тайлах (тайл — 1.0 світу), центр у середині тайла. Радіус
## приходить готовим із core/ (Targeting.inspection); тут лише геометрія малювання.
## Один вузол і один draw call на коло (§8). Замінює кола шару. Кільце статичне: легка смуга
## всередині біля радіуса й тонка межа на ньому (fire_ring.gdshaderinc).
func draw_circles(circles: Array[Dictionary], layer: int) -> void:
	for node: Node in _circle_nodes.get(layer, []):
		if is_instance_valid(node):
			node.free()
	_circles[layer] = circles
	var nodes: Array[Node] = []
	for c in circles:
		var r: float = float(c["radius"])
		var centre: Vector3 = IsoCameraRig.cell_to_world(c["center"])
		var sm := ShaderMaterial.new()
		sm.shader = _RING_SHADER
		sm.render_priority = CONTOUR_PRIORITY
		sm.set_shader_parameter(&"ring_color", c["color"])
		sm.set_shader_parameter(&"radius", r)
		sm.set_shader_parameter(&"grad_gain", _grad_gain(c["color"]))
		sm.set_shader_parameter(&"ring_center", Vector2(centre.x, centre.z))
		_wire_ring_marks(sm)
		var mi := MeshInstance3D.new()
		mi.name = "Circle%d_%d" % [layer, nodes.size()]
		mi.mesh = _ring_grid_mesh(centre, Vector2(maxf(r - RING_GRAD_W - RING_INNER_MARGIN, 0.0), r + RING_OUTER))
		mi.material_override = sm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.layers = 1 << (OVERLAY_LAYER - 1)
		# Вершини кільця — у світі (висота за ґрунтом), тож вузол стоїть у центрі колом на y = 0.
		mi.position = Vector3(centre.x, 0.0, centre.z)
		mi.sorting_offset = RING_SORT_OFFSET
		add_child(mi)
		nodes.append(mi)
	_circle_nodes[layer] = nodes
	_publish_circles()
	_publish_line_rect()


## Мітки цілей під юнітами (§3.13, docs/ui/overlays.md): на ґрунті в клітинці кожного позначеного юніта —
## кільце з чотирма рисками, квадрат загрози дрона чи хрест забороненої цілі (shape: MARK_*); на одному юніті
## їх може бути кілька. Кого позначено, якою формою й кольором, вирішено до виклику (Targeting крізь
## battle_screen); тут лише геометрія. Усі мітки — один меш у одному вузлі: огляд позначає до десятка
## юнітів, і вузол на юніта коштував би виклик малювання на кожного (§8). Замінює попередні мітки.
func draw_marks(marks: Array[Dictionary]) -> void:
	if _mark_node != null and is_instance_valid(_mark_node):
		_mark_node.free()
	_mark_node = null
	_marks = marks.duplicate()
	_publish_marks()
	_publish_line_rect()
	if marks.is_empty():
		return
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var th: TerrainHeight = TerrainHeight.active
	# Прозорі трикутники одного меша змішуються в порядку індексів: квадрат першим, кільце над ним.
	var ordered: Array[Dictionary] = marks.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["shape"]) < int(b["shape"]))
	for m: Dictionary in ordered:
		var cell: Vector2i = m["center"]
		var centre: Vector3 = IsoCameraRig.cell_to_world(cell)
		# На мосту — рівно на настилі, а не в руслі під ним. Без зсуву глибини, як у лінії зони
		# (contour_bridge.gdshader): мітка лежить під самим юнітом, і зсув вивів би її дугу поверх корпусу.
		var on_deck: bool = th != null and th.is_deck(cell)
		var patch: Array = _ring_grid_mesh(centre, Vector2(0.0, _mark_reach(m["shape"]))).surface_get_arrays(0)
		var base: int = verts.size()
		for v: Vector3 in patch[Mesh.ARRAY_VERTEX]:
			var x: float = centre.x + v.x
			var z: float = centre.z + v.z
			# Висота — з ground_y, як у стрічки контуру й у самого юніта (UnitView._pose): одна поверхня на всіх.
			var y: float = th.deck_y(cell) + _CONTOUR_Y_BRIDGE if on_deck else maxf(TerrainHeight.ground_y(x, z), TerrainHeight.WATER_LEVEL) + _CONTOUR_Y
			verts.append(Vector3(x, y, z))
			uvs.append(Vector2(v.x, v.z))
			uv2s.append(Vector2(float(m["shape"]), 0.0))
			colors.append(m["color"])
		for i: int in patch[Mesh.ARRAY_INDEX]:
			indices.append(base + i)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sm := ShaderMaterial.new()
	sm.shader = _MARK_SHADER
	# Пріоритет ліній дошки, а не значків юніта: розчинена крона (PropLayer.FADE_DEPTH_PRIORITY) пише
	# глибину після нього, і мітка під нею лишається видно крізь її прозорість.
	sm.render_priority = CONTOUR_PRIORITY
	mesh.surface_set_material(0, sm)
	_mark_node = MeshInstance3D.new()
	_mark_node.name = "UnitMarks"
	_mark_node.mesh = mesh
	_mark_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mark_node.layers = 1 << (OVERLAY_LAYER - 1)
	_mark_node.sorting_offset = MARK_SORT_OFFSET
	add_child(_mark_node)


func marks() -> Array[Dictionary]:
	return _marks


## Сітка мітки сягає від центру на стільки. Сторона квадрата там, де кільце, тож його кут бере той самий запас
## по кожній осі, що й бік кільця.
static func _mark_reach(shape: int) -> float:
	return MARK_REACH * (sqrt(2.0) if shape == MARK_SQUARE else 1.0)


## Картка міток для крон лісу: три текселі на клітинку дошки в ряд (x · 3 + форма), у кожному — колір мітки
## цієї форми (sRGB, альфа 1), без мітки — нуль.
func mark_cells() -> Image:
	return _mark_image


func _publish_marks() -> void:
	if _board_size.x <= 0 or _board_size.y <= 0:
		return
	var size := Vector2i(_board_size.x * _MARK_SHAPES, _board_size.y)
	if _mark_image == null or _mark_image.get_size() != size:
		_mark_image = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	_mark_image.fill(Color(0, 0, 0, 0))
	for m: Dictionary in _marks:
		var c: Vector2i = m["center"]
		if Rect2i(Vector2i.ZERO, _board_size).has_point(c):
			_mark_image.set_pixel(c.x * _MARK_SHAPES + int(m["shape"]), c.y, Color(m["color"], 1.0))
	_mark_tex = null if _marks.is_empty() else ImageTexture.create_from_image(_mark_image)
	if _forest != null:
		_forest.set_mark_cells(_mark_tex)
	if _vegetation != null:
		_vegetation.set_mark_cells(_mark_tex)
	for nodes: Array in _circle_nodes.values():
		for n: Node in nodes:
			if is_instance_valid(n):
				_wire_ring_marks((n as MeshInstance3D).material_override as ShaderMaterial)


## Кільце дальності гасне в межах мітки (fire_ring.gdshader): мітка бере гору, де юніт стоїть на кільці.
func _wire_ring_marks(sm: ShaderMaterial) -> void:
	sm.set_shader_parameter(&"marks_on", _mark_tex != null)
	sm.set_shader_parameter(&"mark_cells", _mark_tex)


## Сітка під кільце: клітинки сітки висот (TerrainHeight, SAMPLES_PER_TILE на тайл), що перетинають
## смугу band = [внутрішній, зовнішній радіус]. Вершини стоять рівно на відліках висот, тож і широка
## смуга лягає на ґрунт, а не протинає схил хордою. Над водою — на її поверхні, як лінії зон: з дна
## кільце просвічувало б крізь воду зсунутим. Вершини — відносно центру в XZ.
func _ring_grid_mesh(centre: Vector3, band: Vector2) -> ArrayMesh:
	var th: TerrainHeight = TerrainHeight.active
	var si: int = th.samples if th != null else TerrainHeight.SAMPLES_PER_TILE
	var s: float = float(si)
	var c := Vector2(centre.x, centre.z)
	# Лінії відліків: x = k / s - 0.5 (поле висот починається з краю клітинки, margin цілий).
	var k0 := Vector2i(floori((c.x - band.y + 0.5) * s), floori((c.y - band.y + 0.5) * s))
	var k1 := Vector2i(ceili((c.x + band.y + 0.5) * s), ceili((c.y + band.y + 0.5) * s))
	# Висота вершини — прямо з відліку поля (ground_y у вузлі ґратки дає те саме), а номер вершини — з
	# плаского масиву: смуга кола дрона — тисячі вершин, і будується вона в мить натиску.
	var heights: PackedFloat32Array = th.heights() if th != null else PackedFloat32Array()
	var off: int = th.margin * si if th != null else 0
	var cols: int = th.cols if th != null else 0
	var rows: int = th.rows if th != null else 0
	var nx: int = k1.x - k0.x + 1
	var index_of := PackedInt32Array()
	index_of.resize(nx * (k1.y - k0.y + 1))
	index_of.fill(-1)
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	var inv: float = 1.0 / s
	for kz in range(k0.y, k1.y):
		var span: Vector2i = _row_span(kz, k0.x, k1.x, c, band.y, s)
		# Клітинки, що цілком ближчі за band.x, рядок пропускає цілим відрізком.
		var skip: Vector2i = _row_hole(kz, c, band.x, s)
		for kx in range(span.x, span.y):
			if kx >= skip.x and kx < skip.y:
				continue
			var lo := Vector2(kx * inv - 0.5, kz * inv - 0.5) - c
			var hi := lo + Vector2(inv, inv)
			var near := Vector2(clampf(0.0, lo.x, hi.x), clampf(0.0, lo.y, hi.y)).length()
			var far := Vector2(maxf(-lo.x, hi.x), maxf(-lo.y, hi.y)).length()
			if near > band.y or far < band.x:
				continue
			var q: Array[int] = [0, 0, 0, 0]
			for n in 4:
				var vx: int = kx + (n & 1)
				var vz: int = kz + (n >> 1)
				var slot: int = (vz - k0.y) * nx + (vx - k0.x)
				if index_of[slot] < 0:
					index_of[slot] = verts.size()
					var y: float = maxf(_lattice_h(heights, cols, rows, vx + off, vz + off), TerrainHeight.WATER_LEVEL) + _CONTOUR_Y
					verts.append(Vector3(vx * inv - 0.5 - c.x, y, vz * inv - 0.5 - c.y))
				q[n] = index_of[slot]
			indices.append_array([q[0], q[1], q[2], q[1], q[3], q[2]])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Відрізок [від, до) номерів клітинок рядка kz, що можуть зачепити круг радіуса r.
static func _row_span(kz: int, kx0: int, kx1: int, c: Vector2, r: float, s: float) -> Vector2i:
	var lo: float = kz / s - 0.5 - c.y
	var hi: float = lo + 1.0 / s
	var minz: float = 0.0 if lo <= 0.0 and hi >= 0.0 else minf(absf(lo), absf(hi))
	if minz > r:
		return Vector2i(kx0, kx0)
	var xo: float = sqrt(r * r - minz * minz)
	return Vector2i(maxi(kx0, floori((c.x - xo + 0.5) * s) - 1), mini(kx1, ceili((c.x + xo + 0.5) * s) + 1))


## Відрізок [від, до) клітинок рядка kz, що цілком лежать у крузі радіуса r (порожній, коли таких немає).
static func _row_hole(kz: int, c: Vector2, r: float, s: float) -> Vector2i:
	var lo: float = kz / s - 0.5 - c.y
	var maxz: float = maxf(absf(lo), absf(lo + 1.0 / s))
	if r <= maxz:
		return Vector2i.ZERO
	var xi: float = sqrt(r * r - maxz * maxz)
	return Vector2i(ceili((c.x - xi + 0.5) * s), floori((c.x + xi + 0.5) * s) - 1)


## Відлік поля висот за індексами з відступом; без карти висот — 0.
static func _lattice_h(heights: PackedFloat32Array, cols: int, rows: int, ix: int, iz: int) -> float:
	if cols == 0:
		return 0.0
	return heights[clampi(iz, 0, rows - 1) * cols + clampi(ix, 0, cols - 1)]


## Множник світлої смуги кільця за яскравістю його кольору: біле кільце на темних кронах читалося
## матовим склом, тож світлий колір дає 0,7 смуги; фіолетове кільце дрона (яскравість ~0,5) — повну.
static func _grad_gain(color: Color) -> float:
	var luma: float = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b
	return lerpf(1.0, 0.7, smoothstep(0.6, 0.95, luma))


## Альфа лінії зони: на Compatibility вища (див. _CONTOUR_ALPHA_COMPAT).
static func _contour_alpha() -> float:
	return _CONTOUR_ALPHA_COMPAT if RenderingServer.get_current_rendering_method() == "gl_compatibility" else _CONTOUR_ALPHA


func circles(layer: int) -> Array:
	return _circles.get(layer, [])


## Вид тайла, який зараз намальовано (-1 — тайла немає).
func kind_at(cell: Vector2i) -> int:
	return _kind_by_cell.get(cell, -1)


func clear_contour(layer: int) -> void:
	_contour_segments[layer] = []
	if _contour_nodes.has(layer):
		var node: Node = _contour_nodes[layer]
		if is_instance_valid(node):
			node.free()
		_contour_nodes.erase(layer)
	_publish_contours()


func contour_segments(layer: int) -> Array:
	return _contour_segments.get(layer, [])


## Картка ребер усіх шарів контуру: (2·(W + 1)) × (H + 1), у (2k, j) — ребро x− клітинки (k, j), у
## (2i + 1, k) — ребро y− клітинки (i, k); колір із альфою стрічки. Те саме правило, що в стрічки:
## у шарі пізніший сегмент перемагає, а шари зведені змішуванням, як їхні напівпрозорі стрічки на
## землі (пізніший шар поверх), тож крона й земля не розходяться в кольорі.
func contour_edges() -> Image:
	return _edge_image


func _publish_contours() -> void:
	var size := Vector2i(2 * (_board_size.x + 1), _board_size.y + 1)
	if _edge_image == null or _edge_image.get_size() != size:
		_edge_image = Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
		_edge_tex = null
	_edge_image.fill(Color(0, 0, 0, 0))
	# Зведення в float, а запис раз у кінці: перечитаний з RGBA8 колір нижнього шару вже округлений.
	var comp: Dictionary = {}
	var layers: Array = _contour_segments.keys()
	layers.sort()
	for layer: int in layers:
		var texels: Dictionary = {}
		for seg: Dictionary in _contour_segments[layer]:
			var cell: Vector2i = seg["cell"]
			var dir: Vector2i = seg["dir"]
			# Ребро з боку меншої координати сусіда — те саме, що й у _edge_key.
			if dir.x < 0 or dir.y < 0:
				cell += dir
				dir = -dir
			var color: Color = seg["color"]
			color.a *= _contour_alpha()
			texels[Vector2i(2 * cell.x + 2, cell.y) if dir.x > 0 else Vector2i(2 * cell.x + 1, cell.y + 1)] = color
		for t: Vector2i in texels:
			# Color.blend — «поверх» із тією самою альфою, з якою стрічка шару лягає на попередні.
			comp[t] = (comp.get(t, Color(0, 0, 0, 0)) as Color).blend(texels[t])
	# У картку — sRGB, як у вершини стрічки: крона читає її через source_color.
	for t: Vector2i in comp:
		_edge_image.set_pixelv(t, (comp[t] as Color).linear_to_srgb())
	var lit: bool = not comp.is_empty()
	if _edge_tex == null:
		_edge_tex = ImageTexture.create_from_image(_edge_image)
	else:
		_edge_tex.update(_edge_image)
	if _forest != null:
		_forest.set_contour_edges(_edge_tex if lit else null)
	_publish_line_rect()


## Кола всіх шарів для крон лісу: центр і радіус у світі (xyz), у w — множник смуги (_grad_gain); колір — той самий sRGB з альфою, що й
## ring_color кільця на ґрунті: в обох шейдерах він source_color.
func _publish_circles() -> void:
	if _forest == null:
		return
	var rings := PackedVector4Array()
	var colors := PackedColorArray()
	var layers: Array = _circles.keys()
	layers.sort()
	for layer: int in layers:
		for c: Dictionary in _circles[layer]:
			var centre: Vector3 = IsoCameraRig.cell_to_world(c["center"])
			rings.append(Vector4(centre.x, centre.z, float(c["radius"]), _grad_gain(c["color"])))
			colors.append(c["color"])
	_forest.set_contour_rings(rings, colors)


## Рамка всіх контурів і кілець у XZ світу для крон лісу: крона, чий промінь до землі її не
## перетинає, лінії не несе й кроком променя не платить. Запас — на ширину лінії й згладжування.
func _publish_line_rect() -> void:
	if _forest == null:
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for layer: int in _contour_segments:
		for seg: Dictionary in _contour_segments[layer]:
			var c := Vector2(seg["cell"])
			lo = lo.min(c - Vector2.ONE * 0.55)
			hi = hi.max(c + Vector2.ONE * 0.55)
	for layer: int in _circles:
		for c: Dictionary in _circles[layer]:
			var centre := Vector2(c["center"])
			var reach: float = float(c["radius"]) + RING_OUTER + 0.05
			lo = lo.min(centre - Vector2.ONE * reach)
			hi = hi.max(centre + Vector2.ONE * reach)
	for m: Dictionary in _marks:
		var reach: float = _mark_reach(m["shape"])
		lo = lo.min(Vector2(m["center"]) - Vector2.ONE * reach)
		hi = hi.max(Vector2(m["center"]) + Vector2.ONE * reach)
	# Без ліній — порожня рамка: жоден відрізок променя її не перетинає.
	_forest.set_line_rect(ForestLayer.EMPTY_RECT if lo.x > hi.x else Vector4(lo.x, lo.y, hi.x, hi.y))


func _contour_material(over_bridge: bool = false) -> Material:
	if over_bridge:
		var sm := ShaderMaterial.new()
		sm.shader = _CONTOUR_BRIDGE_SHADER
		sm.render_priority = CONTOUR_PRIORITY
		return sm
	# Колір іде з екземпляра мультимешу (use_colors), матеріал лише вмикає його
	# читання — сам він лишається білим, щоб не домішувати власний тон.
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# Стрічка без нормалей: освітлення дало б чорні ділянки; контур — позначка, не матеріал.
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Риска лежить лише на ґрунті: будівлі, огорожі й юніти її закривають, як закрили б фарбу на
	# землі; крони — ні, крізь них її домальовує шейдер крони. Пріоритет лишається — серед прозорих
	# ефектів (дим, дощ) риска зверху.
	mat.render_priority = CONTOUR_PRIORITY
	return mat


func reflection_probe() -> ReflectionProbe:
	return _probe


func props() -> PropLayer:
	return _props


func vegetation() -> VegetationLayer:
	return _vegetation


## Клітинки юнітів, що зараз на дошці: будівлі над ними й між ними та камерою розчиняються.
## instant — без переходу (гейт передачі, §3.5): див. PropLayer.set_reveal_cells.
## mines — клітинки мін серед cells: крони над ними розчиняються, але корпусу в них немає (ForestLayer.set_reveal_cells).
func set_reveal_cells(cells: Array[Vector2i], instant: bool = false, mines: Array[Vector2i] = []) -> void:
	_props.set_reveal_cells(cells, instant)
	if _forest != null:
		_forest.set_reveal_cells(cells, mines)
	if _vegetation != null:
		# Клітинки юнітів — раніше за самі розчинені рослини: їхні матеріали беруть текстуру під час збирання.
		_vegetation.set_unit_cells(_forest.unit_cells_texture() if _forest != null else null, not cells.is_empty())
		_vegetation.set_reveal_cells(cells)


func forest() -> ForestLayer:
	return _forest


## Уламки на дошці: разом із будівлями вони лежать у глибині кадру й закривають мітку (ForestLayer.set_solid_cells).
func set_wreck_cells(cells: Array[Vector2i]) -> void:
	_wreck_cells = cells.duplicate()
	_publish_solid_cells()


var _building_cells: Array[Vector2i] = []
var _wreck_cells: Array[Vector2i] = []


func _publish_solid_cells() -> void:
	if _forest == null:
		return
	var all: Array[Vector2i] = _building_cells.duplicate()
	all.append_array(_wreck_cells)
	_forest.set_solid_cells(all)


## Без MSAA зонд не світить на листя (ліс і рослинність): кадр той самий, а на телефоні це близько −7 мс
## кадру River z12 (масштаб 60 %) — вибірка зонда в кожному пікселі кількох шарів карток крон. З MSAA край
## крони — alpha-to-coverage, і на Pixel та сама маска помітно рідшала голі крони, тож там зонд світить на все.
## Compatibility не змінюється: там листя поза зондом бере інше розсіяне світло й темнішає на ~12 рівнів.
## `msaa` — Viewport.msaa_3d кореня; `renderer` — RenderingServer.get_current_rendering_method() (тести
## підставляють інший).
func apply_msaa(msaa: Viewport.MSAA, renderer: String = RenderingServer.get_current_rendering_method()) -> void:
	var cheap: bool = msaa == Viewport.MSAA_DISABLED and renderer != "gl_compatibility"
	if _probe != null:
		_probe.reflection_mask = (0xFFFFF & ~FOLIAGE_BIT) if cheap else 0xFFFFF
	# Крони лісу без зонда світять сталим кольором, а з MSAA — як раніше, рушієм (інакше з MSAA темнішають на ~8 рівнів).
	if _forest != null:
		_forest.set_cheap_light(cheap)
	# Рослинність так само (на телефоні без MSAA це близько −1,4 мс кадру на 60 %); шейдери спільні для всіх дощок.
	VegetationLayer.set_cheap_light(cheap, renderer)


## Світло крон лісу з вигляду карти (BattleLook.foliage_floor, foliage_wrap, foliage_cap) — на кожен матеріал крони.
func set_foliage_light(floor_k: float, wrap_k: float, cap_k: float) -> void:
	foliage_floor = floor_k
	foliage_wrap = wrap_k
	foliage_cap = cap_k
	if _forest != null:
		_forest.set_foliage_light(floor_k, wrap_k, cap_k)


## Проламаний ліс, який знає глядач (BattleState.known_broken_map), — ніколи не правда.
func set_forest_broken(known: Dictionary) -> void:
	if _forest != null:
		_forest.set_broken(known)


## Зум камери: підлісок лише до ForestLayer.DETAIL_ZOOM.
func set_forest_zoom(zoom: float) -> void:
	if _forest != null:
		_forest.set_zoom(zoom)


## Позиція камери: будівлі розчиняються, лише коли справді стоять між нею та юнітом.
func set_view_eye(eye: Vector3) -> void:
	if _props != null:
		_props.set_eye(eye)


## Клітинки з розчавленими пропсами, уже обрізані розвіданим глядача (§3.5).
## instant — передача ходу: падіння, що йдуть, обриваються (PropLayer.set_crushed).
func set_crushed_cells(cells: Array[Vector2i], instant: bool = false, edges: Array[Vector4i] = [], seen: Callable = Callable(),
		marks: Array[Vector3] = []) -> void:
	_props.set_crushed(cells, instant, edges, seen, marks)
	if _vegetation != null:
		_vegetation.set_crushed(cells)


## Ім'я файлу карти без розширення: мости своєї карти й сіль хешу розстановки.
func _map_key() -> StringName:
	return StringName(ring_map.resource_path.get_file().get_basename()) if ring_map != null else &""


## Від центру дошки до баз гравця 0: половини дошки мають власний набір пропсів.
func _half_dir(board: Board) -> Vector2:
	if ring_map == null:
		return Vector2.ZERO
	var sum := Vector2.ZERO
	var n: int = 0
	for sp: Dictionary in ring_map.spawns:
		if int(sp.get("owner", 0)) == 0:
			sum += Vector2(sp["pos"] as Vector2i)
			n += 1
	if n == 0:
		return Vector2.ZERO
	return sum / n - (Vector2(board.width, board.height) * 0.5 - Vector2(0.5, 0.5))


## Імла пливе лише цим кроком, а не за `TIME`: матеріал з `TIME` змушує Mobile малювати
## кожен кадр, і дошка без руху не відпочивала б зовсім.
func _tick_fog() -> void:
	fog_time += FOG_TICK
	RenderingServer.global_shader_parameter_set(&"fog_time", fog_time)


## Вісь дороги через міст: та, де за суцільним рядом клітинок мосту стоїть
## дорога з обох боків. Широкий міст (кілька клітинок) так не плутає вісь із
## сусідньою клітинкою того ж мосту. Руїни беруть ту саму вісь.
static func _bridge_axis(board: Board, cell: Vector2i) -> Vector2i:
	var best := Vector2i(1, 0)
	var best_score := -1
	for axis: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
		var score := 0
		for dir: Vector2i in [axis, -axis]:
			var p := cell + dir
			while board.in_bounds(p) and board.kind_at(p) == Terrain.Kind.BRIDGE:
				p += dir
			if board.in_bounds(p) and board.kind_at(p) == Terrain.Kind.ROAD:
				score += 1
		if score > best_score:
			best = axis
			best_score = score
	return best


## Перезнімає світ один раз (підірваний чи відновлений міст мусить бути й у
## відбитті). Безпечно посеред партії: накладки (OVERLAY_LAYER), юніти
## (UnitView.UNIT_LAYER) і міни (MineLayer.MARKER_LAYER) — поза маскою зонда.
## Повторне присвоєння UPDATE_ONCE знову позначає зонд у RenderingServer до зйомки.
func _request_probe_capture() -> void:
	_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe_captures_requested += 1


## Де суха земля й не дорога, для маски стежок: сітка 8 відліків на клітинку, пораховано раз (а не
## `height.at` на кожен піксель). Без рельєфу вода не відсікається, але дорога відсікається завжди:
## широкі плями біля воріт дотягуються до полотна.
func _dry_grid() -> Callable:
	const PER: int = 8
	var w: int = _board_size.x * PER
	var h: int = _board_size.y * PER
	var grid := PackedByteArray()
	if _height != null:
		grid.resize(w * h)
		for y in h:
			for x in w:
				grid[y * w + x] = 1 if _height.at((x + 0.5) / PER - 0.5, (y + 0.5) / PER - 0.5) >= TerrainHeight.WATER_LEVEL else 0
	var props: PropLayer = _props
	return func(q: Vector2) -> bool:
		if not grid.is_empty():
			var x: int = clampi(floori((q.x + 0.5) * PER), 0, w - 1)
			var y: int = clampi(floori((q.y + 0.5) * PER), 0, h - 1)
			if grid[y * w + x] != 1:
				return false
		return props == null or not props.on_road(q, 0.0)
