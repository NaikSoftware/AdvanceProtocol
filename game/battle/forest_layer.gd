class_name ForestLayer
extends Node3D
## Ліс на клітинках FOREST дошки й кільця: розкид `ForestScatter.plan()`, форми з бібліотек
## (forest_conifer.glb, forest_broadleaf_<сезон>.glb) злиті в один меш на атлас (`FoliageBatch`).
##
## - Дошка: дерева, кущі, підріст, смуги узлісся, колоди, по дві форми на породу. Проломи — ті,
##   що знає глядач (`BattleState.known_broken_map`), а не правда: інакше ліс видав би, де
##   пройшов ворог. Розкид має зерно на кожну точку, тож новий пролам змінює лише дерева біля нього.
## - Кільце: намет по одній формі на породу сітками проксі (~16 трикутників замість 50–100),
##   далі від дошки — удвічі рідше й ширшими кронами, та сама зімкнутість. Біля дошки
##   (`RING_NEAR`) — ще смуги узлісся й пояс кущів, а листяні в смузі `RING_DETAIL` — справжніми
##   сітками: проксі пожовклої крони з камери читалась пласкою латкою. Туди юніти не заходять.
##   Дошка — один меш на атлас: ~10 тис. трикутників дешевші за зайві виклики.
## - Крони кільця тонуть в імлі (`Surroundings.apply`), як земля й будинки.
## - Понад `DETAIL_ZOOM` підлісок під наметом не малюється: з такої висоти його не видно.
## - Підріст і низькі дерева (нижче `UNDER_TOP`) — однією сіткою проксі на породу: з такої
##   висоти пучків не розрізнити, а вони найчисленніші.
## - Тінь лісу запечена (§8: справжню тінь кидають лише юніти): маска плям крон у напрямку сонця
##   карти лягає на землю одним напівпрозорим шаром (`_bake_shadow`).
## - Усе листя (крони, узлісся, кущі, підріст — дошки й кільця) між камерою й показаним юнітом
##   стає напівпрозорим — цілими деревами й кущами, без растру; показані — ті самі, що й під
##   дахами (`set_reveal_cells`), тож невидимий ворог себе не видає.

## Запечена тінь лісу — раніше за прозорий паркан (PropLayer.FENCE_ALPHA_PRIORITY, −1) і дим (0).
## Звичайні крони теж у прозорому проході на −1 (BATCH_PRIORITY), тож із сітчастим
## парканом сортуються за відстанню. shortcut: паркан перед лісом може сховатися за кроною;
## розвести пріоритети, якщо це трапиться на мапі.
const FOREST_PRIORITY: int = -2
## Злита крона в прозорому проході (Mobile кладе туди поріг альфи з краєм alpha-to-coverage,
## Compatibility — batch_code) — один меш на всю дошку, і за відстанню до його центру дим перед лісом
## сортувався б раніше за крони позаду й зникав під ними. Одразу після запеченої тіні крона пише
## глибину раніше за дим і наліпки, а ті вже перевіряють її: дим позаду крони сховано, перед нею — видно.
const BATCH_PRIORITY: int = FOREST_PRIORITY + 1
const _SHADER: Shader = preload("res://assets/props/forest/forest_crown.gdshader")
const _DIR: String = "res://assets/props/forest/"
## Типовий зум гри — 12 (IsoCameraRig.zoom_level); до цього зуму включно ліс повний.
const DETAIL_ZOOM: float = 15.0
## Розчинення над юнітом — лише крони, що справді закривають бійців (`covers_slots`): крона — стовп свого
## радіуса від `CROWN_LOW` висоти до верху, і крізь нього проходить промінь до камери від когось із бійців
## (ступні–голова, бійці в межах `SLOT_SPREAD` від середини клітинки). Позаду юніта така крона лише та,
## під якою він стоїть. Повний радіус крони й поле довкола клітинки розчиняли шмат лісу 6 × 4 клітинки.
const UNIT_HALF: float = 0.25
const FADE_MARGIN: float = 0.1
## Бійці відділення — у квадраті ±0,2 від середини клітинки (місця й розкладки); ступні й голова (0,16 й 1,6 м)
## — межі променя до камери.
const SLOT_SPREAD: float = 0.2
const FIGURE_LOW: float = 0.02
const FIGURE_HIGH: float = 0.2
## Середина фігури бійця над землею (0,9 м): довкола цієї точки розчинена крона прозора.
const FIGURE_MID_Y: float = 0.11
## Нижня чверть дерева — стовбур і рідкі гілки; вище промінь до юніта вже йде крізь листя.
const CROWN_LOW: float = 0.25
const FADE_SOFT: float = 0.08
## Розчинена крона м'яко напівпрозора, на 35 %: юніт під нею читається цілим, а ліс не має дірки.
## Стос крон не множиться — прохід глибини пропускає лише найближчу поверхню.
const FADE_ALPHA: float = 0.35
## Розчинення перераховується, коли зум змінився більше ніж на стільки.
const FADE_ZOOM_STEP: float = 0.5
## Склад лісу клітинки за MapData.ForestSurface (MIXED, PINE, DECIDUOUS).
const WOOD_OF_SURFACE: PackedStringArray = ["mixed", "pine", "deciduous"]
const TREES: PackedStringArray = ["Pine", "Spruce", "Birch", "Oak"]
## Форми порід у бою: по дві на породу (кожна форма — виклик малювання).
## `*_R` — лише в бібліотеці пізньої осені: листяні, що ще тримають буре листя.
const FORMS: PackedStringArray = ["Pine_A", "Pine_B", "Spruce_A", "Spruce_B", "Birch_A", "Birch_B", "Oak_A", "Oak_B", "Birch_R", "Oak_R"]
const BROADLEAF: PackedStringArray = ["Birch", "Oak"]
## Освітлений верх листяної крони (forest_crown.gdshader: cap_gain, cap_lo, cap_hi): верхні пучки світліші, і крона читається
## куполом. Нормалі карток бібліотеки — лише ±Y, тож купол береться з відносної висоти пучка (`with_cap_height`), а не з
## нормалі. Вікно — у частках власної висоти форми. Сила 0,45: верхні пучки крони на екрані світлішають на ~15 %, бо
## на верхівці лежить лише частка видимих пучків, а нижчі прикриті сусідніми кронами. Сила тут — типова (похмура River);
## карта ставить свою (`foliage_cap`).
const BROADLEAF_CAP := Vector3(0.45, 0.4, 1.0)
## Медіана лінійної яскравості непрозорих текселів атласу (forest_crown.gdshader: leaf_mid) — до неї стискається
## яскравість карток. Число з самого PNG; зміниться атлас — перерахувати (тест порівнює з файлом).
const ATLAS_LEAF_MID: Dictionary = {"forest_conifer": 0.0664, "forest_broadleaf_early": 0.1205,
		"forest_broadleaf_summer": 0.0620, "forest_broadleaf_late": 0.0512}
## Частка зсуву кута картки на екрані, що у світі йде вгору (`corner_height`).
const CORNER_UP: float = 0.7
## Нижче цієї висоти (тайли) і глибше `UNDER_DEPTH` у лісі — підлісок під наметом.
const UNDER_TOP: float = 0.45
const UNDER_DEPTH: float = 0.7
## Клітинка, чиї видимі на кожному зумі рослини вкривають менше за стільки (сума кругів крон, тайли²), тримає підлісок
## і понад DETAIL_ZOOM.
const UNDER_COVER: float = 1.2
## Кільце: у смузі `RING_NEAR` клітинок від дошки (її камера бачить біля краю) — повна густота,
## крона ширша в `RING_NEAR_WIDE` раза (у кільці немає поясу кущів, смуг узлісся й підросту, що на
## дошці закривають просвіти); далі кожне друге дерево з кроною, ширшою ще в √2 раза.
const RING_NEAR: float = 5.0
## Смуга кільця з узліссям і поясом кущів (її камера бачить біля краю дошки) і смуга, де листяні
## в сезон листя — справжніми сітками (голі дерева пізньої осені проксі передають і так).
const RING_EDGE: float = 3.0
const RING_DETAIL: float = 1.5
## Розчиняється листя від цієї висоти (тайли, ~0,8 м): кущ у півтора метра ховає пригнутого бійця
## (1,42 м), а нижчий підріст — ні; кожна група розчинення — виклик малювання.
const FADE_MIN_TOP: float = 0.1
## Просіка ЛЕП у лісі — смуга на землі завширшки 2 × WIRE_STRIP тайла вздовж прольоту: високе дерево, чий край крони
## заходить у неї, знято. Смуга на землі, а не зазор на екрані: зазор залежить від зуму й місця в кадрі, а дріт на
## висоті опори лягає на основу всього, що стоїть до ~3 тайлів за ним, тож просіка за екраном рубала б гаї до лугу, і
## жодне зниження дерева за дротом не рятує. Дріт над кронами за смугою видно, як і в справжньому лісі.
const WIRE_STRIP: float = 0.75
## Зазор на екрані між краєм рослини й проводом (тайли) для дерев лугів і дворів (VegetationLayer.power_on_screen).
const CROWN_MARGIN: float = 0.1
## Рослина біля паркану меншає до цієї частки, щоб крона не нависала над ним; ще менша — знімається.
const FENCE_SHRINK_MIN: float = 0.4
## Найближча до камери глибина (тайли), до якої проєкція `screen_gap` відсікає проліт.
const NEAR_DEPTH: float = 0.1
## Висота проводу над землею (тайли) й додатковий зазор до опори: траверса, розтяжка й гілки, що виходять за радіус крони.
const POLE_PAD: float = 0.5
const WIRE_HEIGHT: float = 1.2
## Частка висоти листяного дерева від землі, нижче якої крона ще рідка (стовбур): дріт над ним крону не ховає. Хвойні сягають землі.
const CROWN_FOOT: float = 0.25
## Низьким вважається підлісок не вищий за стільки (тайли): просіка його не чіпає, він тримає клітину лісом під проводом.
const LOW_KEEP: float = 0.4
## Проєкції, на яких `screen_gap` шукає крону на дроті: зуми гри до IsoCameraRig.MAX_ZOOM і дерево вгорі, посередині й унизу
## кадру (`view_samples`). Найгірший випадок не один: дерево перед дротом лягає на нього на ближньому зумі вгорі кадру
## (зсув висоти найбільший), а низьке дерево за дротом — на далекому зумі внизу кадру (нахил крутіший, і дріт
## проєктується ближче до крони). Одна опорна проєкція (зум 8, верх кадру) пропускала друге.
## shortcut: від зуму 8, а не від MIN_ZOOM 6, і лише в середній вертикалі кадру. Угорі кадру на зумі 6 (K 3,3 проти 2,8
## на зумі 8) крона перед дротом лягає на нього ще на ~13 клітинках лісу трьох карт, і Ridge лишається без жодного дерева
## на луках; на краях кадру перспектива нахиляє вертикалі вбік — ще ~40 клітинок. Переробити, якщо дріт на кроні стане
## видно на зумі 6 чи біля краю кадру.
const VIEW_ZOOMS: Array[float] = [8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 20.0]
const VIEW_V: Array[float] = [-1.0, -0.5, 0.0, 0.5, 1.0]
## Новий пролам перепланує лише клітинки в межах стількох від зміни (ForestScatter.LANE_NEAR + крона).
const REPLAN_MARGIN: int = 3
const RING_NEAR_WIDE: float = 1.3
const RING_KEEP: int = 2
const RING_WIDE: float = 1.84
## Шматок землі просіки — сітка DRAPE × DRAPE по рельєфу, на DRAPE_LIFT над землею.
const DRAPE: int = 10
const DRAPE_LIFT: float = 0.01
## Запечена тінь: пікселів маски на тайл, підйом над землею (над шматками просіки; квад на тайл
## рельєф між кутами не повторює) і розмиття.
const SHADOW_PX: int = 4
const SHADOW_LIFT: float = 0.05
const SHADOW_BLUR: int = 2

## Напрям НА сонце (WeatherRig: sun.basis.z) і сила тіні (частка світла, яку забирає крона);
## ставить дошка з вигляду карти до build().
var sun_dir := Vector3(0.5, 0.7071, 0.5)
var shadow_strength: float = 0.15
## Світло крони з вигляду карти (BattleLook.foliage_floor, foliage_wrap): тінь у глибині крони й огортання світлом.
## Типові — похмурої River, як і в шейдері.
var foliage_floor: float = 0.12
var foliage_wrap: float = 0.3
## Сила освітленого верху листяної крони (BattleLook.foliage_cap).
var foliage_cap: float = BROADLEAF_CAP.x
## Проліти ЛЕП (PropLayer.span_lines(), тайли дошки): уздовж них ліс вирубано смугою, а підлісок
## і кущі лишаються — справжні лінії йдуть через ліс просікою.
var spans: Array = []
## Прямокутники XZ секцій парканів (VegetationLayer.obstacles): крона не нависає над жодною.
var fences: Array[Rect2] = []

var _season: String = ""
var _seed: int = 0
var _cells: Dictionary = {}  ## Vector2i -> true: увесь ліс (дошка й кільце), координати дошки
var _wood: Dictionary = {}  ## Vector2i -> склад лісу
var _board := Rect2i()
var _world := Rect2i()  ## дошка разом із кільцем, координати дошки
var _lib: Dictionary = {}  ## ім'я вузла -> {"h", "half"}
var _mesh: Dictionary = {}  ## ім'я вузла -> Mesh (і проксі `<вузол>_Shadow`)
## Злиті сітки: шейдер із таблицею даних екземплярів і поріг альфи на атлас.
var _batch_shader: Shader
## Шейдери крон і їхній код «як у файлі» (з дешевим світлом): [Shader, String]. Світло рушія — той самий код без нього.
var _light_codes: Array = []
## Чи крони зараз на дешевому світлі (сталий колір замість розсіяного світла й тіней рушія); за замовчуванням так,
## а BoardView.apply_msaa вимикає його з MSAA. У Compatibility дешевого світла немає взагалі.
var _cheap_light: bool = true
var _cheap_possible: bool = true
## Варіант, що зараз стоїть у шейдерах: -1 — ще жодного, 0 — світло рушія, 1 — дешеве.
var _light_applied: int = -1
var _atlas_cut: Dictionary = {}
## Розчинення: атлас -> ShaderMaterial прохід лише глибини (`_fade_color` — прохід кольору; окремі вузли, не
## next_pass: next_pass малюється одразу за своїм проходом, і колір ближчого атласу ліг би поверх кольору
## дальшого — крони різних порід нашаровувались би)
## з прозорістю. Mesh -> атлас; Mesh -> масиви поверхні (для злиття розчинених екземплярів).
var _fade_mat: Dictionary = {}
var _fade_color: Dictionary = {}
## Висота землі під клітинками показаних юнітів — раз на перерахунок розчинення, а не на кожну крону.
var _reveal_ground: Dictionary = {}
## Клітинки юнітів, над якими останній перерахунок справді розчинив крону: лише вони — точки шейдера.
var _fading: Dictionary = {}
var _atlas_of: Dictionary = {}
var _arrays: Dictionary = {}
var _ground_mesh: Mesh
var _signature: String = ""
var _broken: Dictionary = {}
var _ring: int = 0
var _ring_crowns: Array[Dictionary] = []  ## крони кільця для запеченої тіні
## Групи листя, що розчиняються: {"mmi" (вузол батча), "batch", "first" (номер першого
## екземпляра групи в батчі), "list", "mesh"} — кільця й дошки.
var _ring_fadable: Array[Dictionary] = []
var _fadable: Array[Dictionary] = []
var _ring_nodes: Array[Node] = []
var _board_nodes: Array[Node] = []
var _soft_nodes: Array[Node] = []
var _shadow: MeshInstance3D
var _under: Array[Node3D] = []
var _reveal: Array[Vector2i] = []
var _zoom: float = 12.0
var _fade_zoom: float = -100.0  ## зум, з яким розчинення рахували востаннє
## Записи плану дошки після останньої перебудови — для тестів і бюджету.
var board_plan: Array[Dictionary] = []
## План дошки без жодного пролому (перша повна побудова): з нього затінення землі (`intact_crowns`).
var _intact_plan: Array[Dictionary] = []
## Лінії під кронами (BoardView): картка ребер контурів (null — контурів немає) і кільця дальності —
## центр і радіус у Vector4.xyz, колір sRGB. Розчинена крона над юнітом їх не отримує: промінь
## крізь неї до землі йде через юніта, і лінія лягла б на нього.
var _contour_edges: Texture2D
var contour_rings := PackedVector4Array()
var contour_ring_colors := PackedColorArray()
## Рамка всіх ліній на землі (xy — мінімум, zw — максимум): крона, чий промінь до землі її не
## перетинає, землі під собою не шукає. Порожня — EMPTY_RECT.
var line_rect := EMPTY_RECT
## Скінченні межі замість INF: не кожен мобільний драйвер чесно порівнює нескінченність у uniform.
const EMPTY_RECT := Vector4(1e30, 1e30, -1e30, -1e30)
## Клітинки показаних юнітів (set_reveal_cells) картою дошки: лінію за юнітом юніт ховає, тож крона,
## чий промінь до землі йде крізь його клітинку, її не малює.
var _unit_img: Image
var _mines: Array[Vector2i] = []
var _solid: Array[Vector2i] = []
var _unit_tex: ImageTexture
## Мітки цілей під юнітами (BoardView.mark_cells); null — міток немає.
var _mark_tex: Texture2D


func _init() -> void:
	# Кожна сітка шару — на шарі листя (BoardView.FOLIAGE_LAYER): і ті, що з'являються при перебудові.
	# Ґрунт просіки шар світу повертає собі сам (_rebuild_board).
	child_entered_tree.connect(func(n: Node) -> void:
		if n is VisualInstance3D:
			(n as VisualInstance3D).layers = BoardView.FOLIAGE_BIT)


## `world` — дошка разом із кільцем (Surroundings.world_board), `ring` — ширина кільця;
## клітинка дошки (x, y) лежить у світі на (x + ring, y + ring).
func build(world: Board, world_surface: PackedByteArray, ring: int, board_size: Vector2i, season: StringName, seed: int) -> void:
	var cells: Dictionary = {}
	var wood: Dictionary = {}
	for y in world.height:
		for x in world.width:
			if world.kind_at(Vector2i(x, y)) != Terrain.Kind.FOREST:
				continue
			var c := Vector2i(x - ring, y - ring)
			cells[c] = true
			var i: int = y * world.width + x
			var s: int = world_surface[i] if i < world_surface.size() else 0
			wood[c] = WOOD_OF_SURFACE[clampi(s, 0, WOOD_OF_SURFACE.size() - 1)]
	var signature: String = "%s:%d:%d:%d:%s:%f:%d:%d" % [season, seed, hash(cells.keys()), hash(wood.values()), sun_dir, shadow_strength, hash(spans), hash(fences)]
	if signature == _signature:
		return
	_signature = signature
	# Інший ліс: план без пролому від попередньої побудови вже не його.
	_intact_plan = []
	_cells = cells
	_wood = wood
	_board = Rect2i(Vector2i.ZERO, board_size)
	_world = Rect2i(-Vector2i(ring, ring), Vector2i(world.width, world.height))
	_ring = ring
	_seed = seed
	if String(season) != _season:
		_season = String(season)
		_load_library()
	if ring > 0:
		var mats: Array = []
		mats.append_array(_fade_mat.values())
		mats.append_array(_fade_color.values())
		for m: ShaderMaterial in mats:
			Surroundings.apply(m, board_size)
	_build_ring()
	_rebuild_board()


## Проломи, які знає глядач: перебудова лише якщо вони змінились (порядок ключів — ні).
func set_broken(known: Dictionary) -> void:
	if known.size() == _broken.size() and known.keys().all(func(k: Vector2i) -> bool: return _broken.has(k)):
		return
	# Перепланується лише ділянка навколо змінених клітинок: пролам змінює дерева не далі
	# `ForestScatter.LANE_NEAR` + крона (~3 клітинки), а весь план дошки — ривок посеред руху танка.
	var changed: Array[Vector2i] = []
	for c: Vector2i in known:
		if not _broken.has(c):
			changed.append(c)
	for c: Vector2i in _broken:
		if not known.has(c):
			changed.append(c)
	_broken = known.duplicate()
	if _cells.is_empty():
		return
	var region := Rect2i(changed[0], Vector2i.ONE)
	for c in changed:
		region = region.expand(c).expand(c + Vector2i.ONE)
	_rebuild_board(region.grow(REPLAN_MARGIN))


## Картка ребер контурів (BoardView.contour_edges); null — жодного контуру, крона лінію не шукає.
## Вміст картки BoardView оновлює сам: матеріали тримають ту саму текстуру.
func set_contour_edges(tex: Texture2D) -> void:
	_contour_edges = tex
	_wire_all()


## Кільця дальності (BoardView.draw_circles): шейдер крони бере до чотирьох.
func set_contour_rings(rings: PackedVector4Array, colors: PackedColorArray) -> void:
	contour_rings = rings
	contour_ring_colors = colors
	for mat: ShaderMaterial in _wired():
		_wire_rings(mat)


## Картка міток цілей (BoardView.mark_cells): null — міток немає, крона їх не шукає.
func set_mark_cells(tex: Texture2D) -> void:
	_mark_tex = tex
	for mat: ShaderMaterial in _wired_marks():
		_wire_marks(mat)


func _wire_marks(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("marks_on", _mark_tex != null)
	mat.set_shader_parameter("mark_cells", _mark_tex)


## Рамка ліній (BoardView._publish_line_rect).
func set_line_rect(rect: Vector4) -> void:
	line_rect = rect
	for mat: ShaderMaterial in _wired_marks():
		mat.set_shader_parameter("line_rect", rect)


func _wire_all() -> void:
	for mat: ShaderMaterial in _wired():
		_wire(mat)


## Матеріали крон, що малюють лінії: злиті крони дошки й кільця (розчинені — ні).
func _wired() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	for n: Node in _ring_nodes + _board_nodes:
		var mat := (n as GeometryInstance3D).material_override as ShaderMaterial
		if mat != null and mat.shader == _batch_shader:
			out.append(mat)
	return out


## Висоти ґрунту для пошуку землі під пікселем (line_ground у кроні, mark_ground у рослинності).
static func wire_height(mat: ShaderMaterial) -> void:
	var th: TerrainHeight = TerrainHeight.active
	mat.set_shader_parameter("use_height", th != null)
	if th != null:
		mat.set_shader_parameter("height_map", th.texture())
		mat.set_shader_parameter("height_samples", float(th.samples))
		mat.set_shader_parameter("height_origin", -0.5 - th.margin)
	# Стрічка контуру й сітка кільця над річкою лежать на воді (BoardView), тож і земля не нижче за неї.
	mat.set_shader_parameter("water_level", TerrainHeight.WATER_LEVEL)


## Матеріали крон, що малюють мітки цілей: ті самі, що лінії, і кольорові проходи розчинених.
func _wired_marks() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = _wired()
	for m: ShaderMaterial in _fade_color.values():
		out.append(m)
	return out


func _wire(mat: ShaderMaterial) -> void:
	_wire_light(mat)
	mat.set_shader_parameter("contour_on", _contour_edges != null)
	mat.set_shader_parameter("contour_edges", _contour_edges)
	mat.set_shader_parameter("contour_half", BoardView._CONTOUR_WIDTH * 0.5)
	_wire_marks_only(mat)
	_wire_rings(mat)


## Світло крони на всіх її матеріалах, і тих, що пролом перебудує пізніше (_wire): під сонцем крона світліша в глибині й
## м'якше огортає світлом, ніж під хмарами — інакше нижні лопаті на сонці чорніли поруч з освітленими шапками; і шапка
## листяної крони під сонцем слабша, бо додається до сонячних плям.
func set_foliage_light(floor_k: float, wrap_k: float, cap_k: float) -> void:
	foliage_floor = floor_k
	foliage_wrap = wrap_k
	foliage_cap = cap_k
	var mats: Array[ShaderMaterial] = _wired_marks()
	mats.append_array(_fade_mat.values())
	for mat: ShaderMaterial in mats:
		_wire_light(mat)


func _wire_light(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("crown_floor", foliage_floor)
	mat.set_shader_parameter("wrap", foliage_wrap)
	# Освітлений верх листяної крони — на атласі листяних (кущі й живопліт у ньому теж куполи); хвоя лишається як була.
	var atlas: Texture2D = mat.get_shader_parameter("albedo_tex")
	var cap := Vector3(0.0, 0.85, 1.0)
	if atlas != null and atlas.resource_path.contains("broadleaf"):
		cap = Vector3(foliage_cap, BROADLEAF_CAP.y, BROADLEAF_CAP.z)
	if atlas != null:
		mat.set_shader_parameter("leaf_mid", float(ATLAS_LEAF_MID.get(atlas.resource_path.get_file().get_basename(), 0.08)))
	mat.set_shader_parameter("cap_gain", cap.x)
	mat.set_shader_parameter("cap_lo", cap.y)
	mat.set_shader_parameter("cap_hi", cap.z)


## Усе, що бере шейдер крони для міток цілей: точка ґрунту під пікселем, юніти між ним і міткою, самі мітки.
func _wire_marks_only(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("contour_lift", BoardView._CONTOUR_Y)
	mat.set_shader_parameter("overlay_layers", 1 << (BoardView.OVERLAY_LAYER - 1))
	wire_height(mat)
	mat.set_shader_parameter("line_rect", line_rect)
	_wire_units(mat)
	_wire_marks(mat)


func _wire_rings(mat: ShaderMaterial) -> void:
	# shortcut: шейдер малює не більше чотирьох кілець (огляд — два, режим дрона — одне).
	mat.set_shader_parameter("ring_count", mini(contour_rings.size(), 4))
	mat.set_shader_parameter("rings", contour_rings)
	mat.set_shader_parameter("ring_colors", contour_ring_colors)


## Клітинки показаних глядачеві юнітів: крони між ними й камерою стають напівпрозорими.
## `mines` — клітинки мін серед `cells`: вони розчиняють крони як юніт, але корпусу не мають.
func set_reveal_cells(cells: Array[Vector2i], mines: Array[Vector2i] = []) -> void:
	_reveal = cells.duplicate()
	_mines = mines.duplicate()
	_apply_fade()
	_publish_unit_cells()


## Клітинки, де стоїть те, що не листя й не юніт, але лежить у непрозорій глибині кадру: будівлі й уламки.
func set_solid_cells(cells: Array[Vector2i]) -> void:
	_solid = cells.duplicate()
	_publish_unit_cells()


## Картка клітинок показаних юнітів (R = 1): її ж бере розчинена рослинність (VegetationLayer.set_unit_cells).
func unit_cells_texture() -> Texture2D:
	return _unit_tex


func _publish_unit_cells() -> void:
	if _board.size.x <= 0 or _board.size.y <= 0:
		return
	if _unit_img == null or _unit_img.get_size() != _board.size:
		_unit_img = Image.create(_board.size.x, _board.size.y, false, Image.FORMAT_RG8)
		_unit_tex = null
	_unit_img.fill(Color(0, 0, 0))
	# R — клітинки, що розчиняють крони (юніти й міни); G — те, що перекриває мітку в глибині кадру: юніти без мін,
	# будівлі, уламки (див. `_MARK_HULL_GLSL`).
	for c: Vector2i in _reveal:
		if _board.has_point(c):
			_unit_img.set_pixelv(c, Color(1, 0 if _mines.has(c) else 1, 0))
	for c: Vector2i in _solid:
		if _board.has_point(c):
			_unit_img.set_pixelv(c, Color(_unit_img.get_pixelv(c).r, 1, 0))
	if _unit_tex == null:
		_unit_tex = ImageTexture.create_from_image(_unit_img)
	else:
		_unit_tex.update(_unit_img)
	for mat: ShaderMaterial in _wired_marks():
		_wire_units(mat)


func _wire_units(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("units_on", _unit_tex != null and not _reveal.is_empty())
	mat.set_shader_parameter("unit_cells", _unit_tex)


## Скільки точок бере шейдер розчинення (`fade_points`).
const FADE_POINTS: int = 32


## Точки, довкола яких прозора розчинена крона (veg_body.gdshaderinc, VEG_FADE; `_FADE_GLSL`): клітинки
## юнітів, над якими справді розчинено крону, на висоті середини фігури. Якщо їх більше за FADE_POINTS,
## шейдер отримує fade_count = −1 і розчиняє кожну вибрану крону цілою до 35 %: інакше юніт поза списком
## лишився б під непрозорою кроною.
static func set_fade_points(m: ShaderMaterial, cells: Array) -> void:
	var pts := PackedVector4Array()
	var count: int = cells.size()
	if count > FADE_POINTS:
		push_warning("розчинення: %d юнітів під кронами, шейдер бере %d — крони гаснуть цілими" % [count, FADE_POINTS])
		count = -1
	else:
		for c: Vector2i in cells:
			pts.append(Vector4(c.x, TerrainHeight.ground_y(c.x, c.y) + FIGURE_MID_Y, c.y, 0.0))
	pts.resize(FADE_POINTS)
	m.set_shader_parameter("fade_points", pts)
	m.set_shader_parameter("fade_count", count)


## Зум камери (IsoCameraRig.zoom_level): підлісок лише до DETAIL_ZOOM. Розчинення залежить
## від нахилу камери (з зумом), а не від пану — камера не обертається (`_cover`); тож воно
## перераховується лише на помітну зміну зуму, а не на кожен кадр перетягування.
func set_zoom(zoom: float) -> void:
	_zoom = zoom
	for n in _under:
		n.visible = zoom <= DETAIL_ZOOM
	# і на перетині DETAIL_ZOOM: підлісок там з'являється чи зникає, а розчинення його пропускає далі за ним
	if absf(zoom - _fade_zoom) > FADE_ZOOM_STEP or (zoom <= DETAIL_ZOOM) != (_fade_zoom <= DETAIL_ZOOM):
		_apply_fade()


## Розчинена крона прозора лише довкола показаних юнітів (`set_fade_points`): відстань — у площині екрана,
## перерахована в одиниці світу на глибині юніта, від 0,25 (35 %) до 0,6 (непрозора). Ціла крона зникала,
## лишаючи голу галявину з чітким краєм листя.
const _FADE_GLSL: String = """uniform vec4 fade_points[32];
uniform int fade_count = 0;
float fade_far(vec3 v, mat4 view) {
	if (fade_count < 0) {
		return 0.0;
	}
	vec2 frag = v.xy / max(-v.z, 0.001);
	float d = 1e6;
	for (int i = 0; i < fade_count; i++) {
		vec3 q = (view * vec4(fade_points[i].xyz, 1.0)).xyz;
		d = min(d, length(frag - q.xy / max(-q.z, 0.001)) * -q.z);
	}
	return smoothstep(0.25, 0.6, d);
}"""
## Чи не стоїть між камерою й точкою мітки w непрозоре — корпус юніта, будинок: глибина кадру перед прозорим
## проходом, порівняна з глибиною мітки із запасом на нерівність ґрунту. Крони в неї не потрапляють — і на Mobile,
## і в Compatibility (batch_code) вони в прозорому проході.
const _MARK_CLEAR_GLSL: String = """uniform sampler2D fade_depth : hint_depth_texture, filter_nearest;
float mark_clear(vec3 w, vec2 suv, mat4 inv_proj, mat4 view) {
	float d = texture(fade_depth, suv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	d = d * 2.0 - 1.0;
#endif
	vec4 o = inv_proj * vec4(suv * 2.0 - 1.0, d, 1.0);
	return step(o.z / o.w, (view * vec4(w, 1.0)).z + 0.05);
}"""
## Без MSAA на Mobile (`opaque_cut`) звичайні крони й рослини лежать в непрозорому проході, а отже й у глибині кадру:
## «щось ближче за мітку» там ще не корпус. Корпусом (чи стіною, уламком) вважається лише те, що в світовій точці
## глибини стоїть над клітинкою з маски `unit_cells.g` — юніти (без мін), будівлі, уламки — із запасом на кути й
## стики сусідніх клітинок (`hull_at`, 2 × 2 найближчі клітинки). Решта — листя: мітку під ним видно. Текст шейдера
## на шляху з MSAA й у Compatibility лишається тим, що був.
const _MARK_HULL_GLSL: String = """const float HULL_REACH = 0.6;
bool hull_at(vec2 p) {
	ivec2 c = ivec2(floor(p + 0.5));
	ivec2 ts = textureSize(unit_cells, 0);
	ivec2 n = c + ivec2(p.x < float(c.x) ? -1 : 1, p.y < float(c.y) ? -1 : 1);
	for (int i = 0; i < 4; i++) {
		ivec2 q = ivec2((i & 1) == 0 ? c.x : n.x, (i & 2) == 0 ? c.y : n.y);
		if (q.x >= 0 && q.y >= 0 && q.x < ts.x && q.y < ts.y && texelFetch(unit_cells, q, 0).g > 0.5 && length(p - vec2(q)) < HULL_REACH) {
			return true;
		}
	}
	return false;
}
float mark_hull_clear(vec3 w, vec2 suv, mat4 inv_proj, mat4 view, mat4 inv_view) {
	float d = texture(fade_depth, suv).r;
	vec4 o = inv_proj * vec4(suv * 2.0 - 1.0, d, 1.0);
	float nearer = 1.0 - step(o.z / o.w, (view * vec4(w, 1.0)).z + 0.05);
	return (nearer > 0.5 && units_on && hull_at((inv_view * vec4(o.xyz / o.w, 1.0)).xz)) ? 0.0 : 1.0;
}"""
const _FADE_ALPHA_LINE: String = "ALPHA = mix(COLOR.a, 1.0, fade_far(VERTEX, VIEW_MATRIX));"


func _load_library() -> void:
	_lib.clear()
	_mesh.clear()
	_fade_mat.clear()
	_fade_color.clear()
	_atlas_cut.clear()
	_atlas_of.clear()
	_arrays.clear()
	# Розчинення: розчинені екземпляри всіх форм одного атласу — одна злита сітка (тон — у CUSTOM0,
	# прозорість — в альфі кольору вершини). Два проходи: спершу лише глибина розчинених крон,
	# потім колір із прозорістю — проходить лише найближча поверхня, тож над юнітом лягає один
	# шар 30–40 %, а не стос із трьох-чотирьох крон, крізь який юніта вже не видно.
	var color_code: String = _replace_checked(_SHADER.code, [
			["depth_draw_opaque, ", ""], [", alpha_to_coverage", ""],
			["|| (!shadow_pass && piece_hash > COLOR.a)", ""],
			["varying flat float piece_hash;", "varying flat float piece_hash;\n" + _FADE_GLSL],
			# Розчинена крона малює лише мітки цілей: їх під нею мусить бути видно цілими, а не в просвітах листя
			# там, де розчинення вже майже непрозоре. Юніта між кроною й міткою шейдер перевіряє сам.
			["COLOR.a > 0.999 && (contour_on || ring_count > 0 || marks_on)", "marks_on"],
			# Чи закриває мітку юніт, видно з глибини непрозорого кадру, а не з циліндра юніта (unit_at): циліндр ширший
			# за корпус і гасить мітку й там, де промінь іде повз нього, — на бічних дугах кільця.
			["varying flat float piece_hash;", "varying flat float piece_hash;\n" + _MARK_CLEAR_GLSL],
			["\t\t\tfloat above_mark = above;", "\t\t\tfloat above_mark = above * mark_clear(vec3(g.x, (use_height ? line_ground(g) : max(base_y, water_level)) + contour_lift, g.y), SCREEN_UV, INV_PROJECTION_MATRIX, VIEW_MATRIX);"],
			["\t\t\t\tif (over) {\n\t\t\t\t\tabove_mark = 0.0;\n\t\t\t\t}\n", ""],
			["ROUGHNESS = 1.0;", "ROUGHNESS = 1.0;\n\t" + _FADE_ALPHA_LINE],
			["ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));", "if (t.a < cut) { discard; }"],
			["inst_tone = dot(INSTANCE_CUSTOM.rgb, INSTANCE_CUSTOM.rgb) > 0.0 ? INSTANCE_CUSTOM.rgb : vec3(1.0);", "inst_tone = CUSTOM0.rgb;"],
			["lace = INSTANCE_CUSTOM.a * bare_lod_shift;", "lace = CUSTOM0.a * bare_lod_shift;"]])
	var depth_code: String = _replace_checked(color_code, [
			["render_mode cull_disabled, skip_vertex_transform", "render_mode cull_disabled, depth_draw_always, skip_vertex_transform"],
			[_FADE_ALPHA_LINE, "ALPHA = 0.0;"]])
	var renderer: String = RenderingServer.get_current_rendering_method()
	_cheap_possible = renderer != "gl_compatibility"
	_batch_shader = Shader.new()
	var color_shader := Shader.new()
	var depth_shader := Shader.new()
	# Обидва варіанти шейдера крони (дешеве світло й світло рушія) збирає цей клас; шейдер лишається тим самим
	# об'єктом, міняється лише код, тож матеріали й `_wired()` нічого не помічають.
	_light_codes = [[_batch_shader, batch_code(renderer)], [color_shader, color_code], [depth_shader, depth_code]]
	# Шейдери щойно створені й порожні: код ставиться завжди.
	_light_applied = -1
	set_cheap_light(_cheap_light)
	for path: String in [_DIR + "forest_conifer.glb", _DIR + "forest_broadleaf_%s.glb" % _season]:
		var root: Node = (load(path) as PackedScene).instantiate()
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			var name: String = String(mi.name)
			var base: String = name.trim_suffix("_Shadow")
			if name.begins_with("Hero") or (base.get_slice("_", 0) in TREES and not base in FORMS):
				continue  # поодинокі дерева ставить рука; третя форма породи — лише стенд
			_mesh[name] = mi.mesh
			if not name.ends_with("_Shadow"):
				var a: AABB = mi.mesh.get_aabb()
				_lib[name] = {"h": a.end.y, "half": maxf(maxf(-a.position.x, a.end.x), maxf(-a.position.z, a.end.z))}
			var src: StandardMaterial3D = mi.mesh.surface_get_material(0) as StandardMaterial3D
			_atlas_of[mi.mesh] = src.albedo_texture
			_atlas_cut[src.albedo_texture] = src.alpha_scissor_threshold
			if not _fade_mat.has(src.albedo_texture):
				var color := ShaderMaterial.new()
				color.shader = color_shader
				var depth := ShaderMaterial.new()
				depth.shader = depth_shader
				# Після контуру зон (BoardView.CONTOUR_PRIORITY), як і розчинені рослини: глибина розчиненої крони
				# інакше ховала б контур під нею.
				depth.render_priority = PropLayer.FADE_DEPTH_PRIORITY
				color.render_priority = PropLayer.FADE_DEPTH_PRIORITY + 1
				for fm: ShaderMaterial in [color, depth]:
					fm.set_shader_parameter("albedo_tex", src.albedo_texture)
					fm.set_shader_parameter("alpha_cutoff", src.alpha_scissor_threshold)
					_wire_light(fm)
				_fade_mat[src.albedo_texture] = depth
				_fade_color[src.albedo_texture] = color
		root.free()
	var g: Node = (load(_DIR + "forest_ground.glb") as PackedScene).instantiate()
	for mi: MeshInstance3D in g.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name) == "Soil_Lane":
			_ground_mesh = mi.mesh
	g.free()


func _wood_at(p: Vector2) -> String:
	return _wood.get(Vector2i(roundi(p.x), roundi(p.y)), "mixed")


func _in_board(p: Vector2) -> bool:
	return p.x >= -0.5 and p.y >= -0.5 and p.x < _board.size.x - 0.5 and p.y < _board.size.y - 0.5


## Запис плану після просіки під прольотом ЛЕП: високе дерево, чий край крони заходить у смугу WIRE_STRIP, знято;
## решта — як була, підлісок (до LOW_KEEP) і кущі лишаються й у смузі. Порожній словник — запису нема. Відводи до хат сюди
## не входять. widen — у скільки разів проксі може розширити крону пізніше (кільце). Кільце передає найбільше розширення
## (RING_WIDE, далеке кільце) для кожної своєї крони, тож ближня проксі (RING_NEAR_WIDE) і справжня листяна сітка біля
## дошки звільняють смугу з запасом: міряється не видима крона, а найширша з можливих.
func _cleared(e: Dictionary, widen: float = 1.0) -> Dictionary:
	var node: String = e["node"]
	if not e["ground"] and not fences.is_empty():
		var d: float = INF
		for r: Rect2 in fences:
			d = minf(d, VegetationLayer._rect_dist(r, e["pos"]))
		var k: float = (d - VegetationLayer.FENCE_CROWN_PAD) / maxf(float(e["r"]), 1e-3)
		if k < 1.0:
			# Крона над парканом читається рослиною, що проросла крізь нього; рослина впритул до паркану стає меншою, а не
			# зникає: клітинка лісу, обнесена парканом (Ridge, (9, 16)), інакше лишалась голою.
			if k < FENCE_SHRINK_MIN:
				return {}
			var xf: Transform3D = e["xf"]
			e = e.duplicate()
			e["xf"] = Transform3D(xf.basis.scaled(Vector3(k, k, k)), xf.origin)
			e["r"] = float(e["r"]) * k
	if spans.is_empty() or e["ground"] or not node.get_slice("_", 0) in TREES or not _lib.has(node):
		return e
	# Підлісок лишається й під самим проводом: без нього клітина лісу при смузі читалась би лугом.
	if float(_lib[node]["h"]) * e["xf"].basis.get_scale().y <= LOW_KEEP:
		return e
	if _ground_gap(e["pos"]) - float(e["r"]) * widen < WIRE_STRIP:
		return {}
	return e


## Відстань у плані від точки до найближчого проліту.
func _ground_gap(p: Vector2) -> float:
	var d: float = INF
	for w: Array in spans:
		d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, w[0], w[1])))
	return d


## Рослині лугу чи двору (VegetationLayer) основою в p, заввишки top і завширшки r (тайли) — зазор на екрані до
## найближчого дроту з spans на найгіршій із проєкцій `view_samples()`: тіло (від землі до верхівки: ялини сягають
## землі) й дріт на висоті опори проєктуються перспективою камери гри, відстань — в екранних ширинах тайла вшир біля
## рослини, мінус радіус. Від'ємний — рослина лежить на дроті. Перспектива, а не лінійне наближення: збоку кадру
## вертикаль нахиляється вбік, і стовп за кілька тайлів від дерева нахилений інакше, ніж воно.
static func screen_gap(p: Vector2, top: float, r: float, span_list: Array, node: String = "") -> float:
	var fwd: Vector2 = _view_fwd()
	var side := Vector2(-fwd.y, fwd.x)
	var foot: float = CROWN_FOOT * top if node.get_slice("_", 0) in BROADLEAF and top > LOW_KEEP else 0.0
	# Далі за стільки дріт не дотягнеться до крони на жодній проєкції: найбільший зсув висоти вглиб (найближчий із
	# VIEW_ZOOMS, верх кадру) плюс радіус і запас опори, перераховані з екранних одиниць у тайли вглиб (найкоротший на
	# екрані тайл вглиб — S).
	view_samples()
	var reach: float = _k_max * maxf(top, WIRE_HEIGHT) + (r + POLE_PAD + CROWN_MARGIN) / _s_min + 1.0
	var near: Array[Vector2] = []
	for w: Array in span_list:
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, w[0], w[1])) <= reach:
			# Кінці прольоту відносно p у (вшир, вглиб).
			var q0: Vector2 = w[0] - p
			var q1: Vector2 = w[1] - p
			near.append(Vector2(q0.dot(side), q0.dot(fwd)))
			near.append(Vector2(q1.dot(side), q1.dot(fwd)))
	if near.is_empty():
		return INF
	var best: float = INF
	for v: PackedVector3Array in view_samples():
		var a: Vector2 = _project(v, Vector3(0.0, 0.0, foot))
		var b: Vector2 = _project(v, Vector3(0.0, 0.0, top))
		for i in range(0, near.size(), 2):
			var c0 := Vector3(near[i].x, near[i].y, 0.0)
			var c1 := Vector3(near[i].x, near[i].y, WIRE_HEIGHT)
			var d0 := Vector3(near[i + 1].x, near[i + 1].y, 0.0)
			var d1 := Vector3(near[i + 1].x, near[i + 1].y, WIRE_HEIGHT)
			var wire: PackedVector2Array = _project_seg(v, c1, d1)
			if not wire.is_empty():
				best = minf(best, _seg_dist(a, b, wire[0], wire[1]))
			# Стовп — вертикаль від землі до дроту на кінцях прольоту: крона не лягає й на нього.
			for pole: PackedVector2Array in [_project_seg(v, c0, c1), _project_seg(v, d0, d1)]:
				if not pole.is_empty():
					best = minf(best, _seg_dist(a, b, pole[0], pole[1]) - POLE_PAD)
	return best - r


## Точка (вшир, вглиб, вгору) відносно рослини → екран проєкції `v` (view_sample): у ширинах тайла вшир біля рослини.
static func _project(v: PackedVector3Array, q: Vector3) -> Vector2:
	var rel: Vector3 = v[0] + q
	var depth: float = rel.dot(v[1])
	return Vector2(rel.x, rel.dot(v[2])) / (depth * v[3].x)


## Відрізок a–b (як у `_project`) на екрані, відсічений площиною перед камерою: точка за камерою не має проєкції, і без
## відсікання проліт, що тягнеться за камеру (кільце), перекидався через увесь кадр. Порожній — відрізок цілком за камерою.
static func _project_seg(v: PackedVector3Array, a: Vector3, b: Vector3) -> PackedVector2Array:
	var da: float = (v[0] + a).dot(v[1]) - NEAR_DEPTH
	var db: float = (v[0] + b).dot(v[1]) - NEAR_DEPTH
	if da <= 0.0 and db <= 0.0:
		return PackedVector2Array()
	if da < 0.0:
		a = a.lerp(b, da / (da - db))
	elif db < 0.0:
		b = b.lerp(a, db / (db - da))
	return PackedVector2Array([_project(v, a), _project(v, b)])


## Камера гри на зумі `zoom`, коли рослина стоїть на екрані в (u, v) (половини висоти кадру від центру, v угору):
## [рослина відносно камери, вісь погляду, вісь угору, (екранна ширина тайла вшир біля рослини, 0, 0)] у координатах
## (вшир, вглиб, вгору). Нахил — IsoCameraRig.pitch_for(zoom), відстань — за FOV.
static func view_sample(zoom: float, u: float, v: float) -> PackedVector3Array:
	var pitch: float = deg_to_rad(IsoCameraRig.PITCH_NEAR_DEG + (IsoCameraRig.PITCH_FAR_DEG - IsoCameraRig.PITCH_NEAR_DEG) \
			* inverse_lerp(IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM, zoom))
	var tan_half: float = tan(deg_to_rad(IsoCameraRig.FOV_DEG) * 0.5)
	var dist: float = zoom / (2.0 * tan_half)
	var cam := Vector3(0.0, -dist * cos(pitch), dist * sin(pitch))
	var fwd := Vector3(0.0, cos(pitch), -sin(pitch))
	var up := Vector3(0.0, sin(pitch), cos(pitch))
	# Глибина точки землі на висоті екрана v: бісекція по d (висота на екрані від x не залежить).
	var lo: float = -dist * 0.5
	var hi: float = dist * 4.0
	for i in 40:
		var mid: float = (lo + hi) * 0.5
		var rel: Vector3 = Vector3(0.0, mid, 0.0) - cam
		if rel.dot(up) / rel.dot(fwd) / tan_half < v:
			lo = mid
		else:
			hi = mid
	var d: float = (lo + hi) * 0.5
	var o: Vector3 = Vector3(0.0, d, 0.0) - cam
	o.x = u * tan_half * o.dot(fwd)
	var s := PackedVector3Array([o, fwd, up, Vector3(1.0, 0.0, 0.0)])
	# Ширина тайла вшир біля рослини — одиниця екрана.
	var e: float = 0.001
	s[3] = Vector3((_project(s, Vector3(e, 0.0, 0.0)) - _project(s, Vector3.ZERO)).length() / e, 0.0, 0.0)
	return s


## Перспективна проєкція для точки землі на екранній висоті v (−1 низ, +1 верх кадру) — Vector2(K, S): K — на скільки
## тайлів вглиб зсуває точку на екрані тайл її висоти, S — скільки екрана займає тайл вглиб відносно тайла вшир.
static func view_k(zoom: float, v: float) -> Vector2:
	var s: PackedVector3Array = view_sample(zoom, 0.0, v)
	var e: float = 0.001
	var o: Vector2 = _project(s, Vector3.ZERO)
	var dd: float = (_project(s, Vector3(0.0, e, 0.0)) - o).y / e
	var dy: float = (_project(s, Vector3(0.0, 0.0, e)) - o).y / e
	return Vector2(dy / dd, dd)


## Проєкції `screen_gap` (VIEW_ZOOMS × VIEW_V), один раз.
## Найбільший K і найменший S серед них — межа, далі за яку дріт до крони не дотягується.
static var _samples: Array[PackedVector3Array] = []
static var _k_max: float = 0.0
static var _s_min: float = 1.0


static func view_samples() -> Array[PackedVector3Array]:
	if _samples.is_empty():
		for z: float in VIEW_ZOOMS:
			for v: float in VIEW_V:
				_samples.append(view_sample(z, 0.0, v))
				var ks: Vector2 = view_k(z, v)
				_k_max = maxf(_k_max, ks.x)
				_s_min = minf(_s_min, ks.y)
	return _samples


## Напрям погляду камери в плані: від камери вглиб.
static func _view_fwd() -> Vector2:
	var yaw: float = deg_to_rad(IsoCameraRig.YAW_DEGREES)
	return -Vector2(sin(yaw), cos(yaw))


## Найменша відстань між відрізками a–b та c–d.
static func _seg_dist(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
		return 0.0
	return minf(minf(a.distance_to(Geometry2D.get_closest_point_to_segment(a, c, d)), b.distance_to(Geometry2D.get_closest_point_to_segment(b, c, d))),
			minf(c.distance_to(Geometry2D.get_closest_point_to_segment(c, a, b)), d.distance_to(Geometry2D.get_closest_point_to_segment(d, a, b))))


## Відстань від точки до дошки (тайли), 0 — на дошці.
func _board_distance(p: Vector2) -> float:
	var lo := Vector2(-0.5, -0.5)
	return p.distance_to(p.clamp(lo, lo + Vector2(_board.size)))


func _free(nodes: Array[Node]) -> void:
	for n in nodes:
		n.free()
	nodes.clear()


## План лісу всього світу без проламів: чиста функція клітинок, порід, сезону, зерна й бібліотеки —
## тож береться з дискового кешу (BuildCache), а не рахується щоразу.
func _ring_plan() -> Array:
	var k: String = BuildCache.key([_cells.keys(), _wood.values(), _season, _seed, _lib], ["res://game/battle/forest_scatter.gd", "res://game/battle/forest_layer.gd"])
	var cached: Variant = BuildCache.fetch("forest_ring", k)
	if cached is Array:
		return cached
	var plan: Array = ForestScatter.plan(_cells, _wood_at, {}, _season, _seed, _lib)
	BuildCache.store("forest_ring", k, plan)
	return plan


## Кільце: намет проксі-кронами однієї форми на породу; біля дошки — узлісся, пояс кущів і
## листяні справжніми сітками. Власний батч, будується раз.
func _build_ring() -> void:
	_free(_ring_nodes)
	_ring_crowns.clear()
	_ring_fadable.clear()
	var groups: Dictionary = {}  ## вузол -> Array[Dictionary]
	for e: Dictionary in _ring_plan():
		var p: Vector2 = e["pos"]
		var node: String = e["node"]
		if _in_board(p) or e["ground"] or not _lib.has(node):
			continue
		e = _cleared(e, RING_WIDE)
		if e.is_empty():
			continue
		node = e["node"]
		var species: String = node.get_slice("_", 0)
		var d: float = _board_distance(p)
		var xf: Transform3D = e["xf"]
		var top: float = float(_lib[node]["h"]) * xf.basis.get_scale().y
		var key: String = ""
		var crown: bool = false
		if species in TREES and top >= UNDER_TOP:
			crown = true
			if species in BROADLEAF and d <= RING_DETAIL and node in FORMS and _season != "late":
				key = node
			else:
				key = species + "_A_Shadow"
				var far: bool = d > RING_NEAR
				if far and hash(p) % RING_KEEP != 0:
					continue
				var wide: float = RING_WIDE if far else RING_NEAR_WIDE
				xf.basis = xf.basis.scaled(Vector3(wide, 1.0, wide))
		elif d <= RING_EDGE and species == "Hedge":
			key = node
		elif d <= RING_EDGE and top < UNDER_TOP and ForestScatter.depth(_cells, p) <= UNDER_DEPTH:
			# Пояс кущів на краю лісу кільця; підріст під наметом кільця не видно.
			key = (species + "_A_Shadow") if species in TREES else node + "_Shadow"
		if key.is_empty() or not _mesh.has(key):
			continue
		if not groups.has(key):
			groups[key] = []
		var it: Dictionary = {"xf": _on_ground(xf), "rgb": e["rgb"], "pos": p, "r": float(e["r"]) * xf.basis.get_scale().x / maxf(e["xf"].basis.get_scale().x, 1e-3),
				"top": top, "node": node, "own_r": float(e["r"]), "bark": bark_tone(node, e["rgb"]), "lace": 1.0 if draws_lace(key, _season) else 0.0}
		(groups[key] as Array).append(it)
		if crown:
			_ring_crowns.append(it)
	var entries: Array[Dictionary] = []
	for key: String in groups:
		entries.append({"mesh": _mesh[key], "list": groups[key]})
	# Кільце статичне: власна сітка, щоб кожен пролам не зливав його наново разом із дошкою.
	_ring_fadable.append_array(_batch("Ring", entries, _ring_nodes))


## `region` (клітинки) — перепланувати лише її, решту плану взяти з попереднього; порожня —
## увесь план дошки.
func _rebuild_board(region: Rect2i = Rect2i()) -> void:
	_free(_board_nodes)
	_free(_soft_nodes)
	_fadable.clear()
	_under.clear()
	var plan: Array[Dictionary] = []
	if region.has_area() and not board_plan.is_empty():
		# Ділянка в тайлах: клітинка c — [c − 0,5; c + 0,5). Площа плану на клітинку ширша: точки
		# з-за краю ділянки, що зсунулись у неї, — теж її.
		var rr := Rect2(Vector2(region.position) - Vector2(0.5, 0.5), Vector2(region.size))
		for e: Dictionary in board_plan:
			if not rr.has_point(e["pos"]):
				plan.append(e)
		for e: Dictionary in ForestScatter.plan(_cells, _wood_at, _broken, _season, _seed, _lib, [], region.grow(1)):
			if rr.has_point(e["pos"]) and _in_board(e["pos"]):
				var c: Dictionary = _cleared(e)
				if not c.is_empty():
					plan.append(c)
	else:
		# Площа на клітинку ширша за дошку: точки з краю кільця, що зсунулись на дошку, — теж її.
		var area := Rect2i(_board.position - Vector2i.ONE, _board.size + Vector2i(2, 2))
		for e: Dictionary in ForestScatter.plan(_cells, _wood_at, _broken, _season, _seed, _lib, [], area):
			if _in_board(e["pos"]):
				var c: Dictionary = _cleared(e)
				if not c.is_empty():
					plan.append(c)
	board_plan = plan
	if not region.has_area() and _broken.is_empty():
		_intact_plan = plan
	var groups: Dictionary = {}  ## "клас/вузол" -> Array[Dictionary]
	var lanes: Array[Transform3D] = []
	var crowns: Array[Dictionary] = _ring_crowns.duplicate()
	var placed: Array = []  ## [клас, вузол, запис]
	var main_cover: Dictionary = {}  ## клітинка -> площа кругів крон, що видно на будь-якому зумі
	for e: Dictionary in board_plan:
		var p: Vector2 = e["pos"]
		var xf: Transform3D = _on_ground(e["xf"])
		if e["ground"]:
			lanes.append(xf)
			continue
		var node: String = e["node"]
		if not _mesh.has(node):
			continue
		var top: float = float(_lib[node]["h"]) * xf.basis.get_scale().y
		var tree: bool = node.get_slice("_", 0) in TREES
		var small: String = node.get_slice("_", 0) + "_A_Shadow"
		if top < UNDER_TOP and tree and _mesh.has(small):
			node = small
		var cls: String = "other"
		if tree and top >= UNDER_TOP:
			cls = "canopy"
		elif top < UNDER_TOP and ForestScatter.depth(_cells, p) > UNDER_DEPTH:
			cls = "under"
		var it: Dictionary = {"xf": xf, "rgb": e["rgb"], "pos": p, "r": e["r"], "top": top,
				"bark": bark_tone(e["node"], e["rgb"]), "lace": 1.0 if draws_lace(node, _season) else 0.0}
		placed.append([cls, node, it])
		if cls != "under" and top >= FADE_MIN_TOP:
			var c := Vector2i(roundi(p.x), roundi(p.y))
			main_cover[c] = float(main_cover.get(c, 0.0)) + PI * float(e["r"]) * float(e["r"])
	for pl: Array in placed:
		var cls: String = pl[0]
		var it: Dictionary = pl[2]
		# Клітинка, яку без підліску намет не вкриває (дерева при смузі просіки ЛЕП знято), тримає підлісок і
		# понад DETAIL_ZOOM: інакше на далекому зумі вона лисіла б до ґрунту.
		if cls == "under" and float(main_cover.get(Vector2i(roundi(it["pos"].x), roundi(it["pos"].y)), 0.0)) < UNDER_COVER:
			cls = "other"
		var key: String = cls + "/" + String(pl[1])
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(it)
		if cls == "canopy":
			crowns.append(it)
	var main_entries: Array[Dictionary] = []
	var under_entries: Array[Dictionary] = []
	for key: String in groups:
		var entry: Dictionary = {"mesh": _mesh[key.get_slice("/", 1)], "list": groups[key]}
		(under_entries if key.get_slice("/", 0) == "under" else main_entries).append(entry)
	_fadable.append_array(_batch("Forest", main_entries, _board_nodes))
	for g: Dictionary in _batch("Forest_under", under_entries, _board_nodes):
		(g["mmi"] as Node3D).visible = _zoom <= DETAIL_ZOOM
		if not _under.has(g["mmi"]):
			_under.append(g["mmi"])
		_fadable.append(g)
	if not lanes.is_empty() and _ground_mesh != null:
		var g := MeshInstance3D.new()
		g.name = "Forest_Soil_Lane"
		g.mesh = _drape(_ground_mesh, lanes)
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(g)
		# Ґрунт просіки — освітлена земля, не листя: на шарі світу він бере зонд, як земля довкола, і край
		# просіки не стає сходинкою тону там, де листя зонда не бере (BoardView.apply_msaa).
		g.layers = 1
		_board_nodes.append(g)
	_bake_shadow(crowns)
	_apply_fade()


## Дерева й кущі цілого лісу, дошки й кільця, як карта їх ставить без жодного пролому: (x, z, радіус
## крони). Затінення землі печеться з них, і пролом (знання гравця, §3.5) його не міняє. `bare` — лише
## голі дерева (береза пізньої осені: крізь крону видно небо), інакше — усі решта.
func intact_crowns(bare: bool = false) -> PackedVector3Array:
	var plan: Array[Dictionary] = _intact_plan
	if plan.is_empty() and not _cells.is_empty():
		var area := Rect2i(_board.position - Vector2i.ONE, _board.size + Vector2i(2, 2))
		for e: Dictionary in ForestScatter.plan(_cells, _wood_at, {}, _season, _seed, _lib, [], area):
			if _in_board(e["pos"]):
				var c: Dictionary = _cleared(e)
				if not c.is_empty():
					plan.append(c)
		_intact_plan = plan
	var out := PackedVector3Array()
	# Дальнє кільце малює лише частину дерев, розтягнутих ушир (RING_WIDE), — пляма йде за власною
	# кроною дерева, а не за розтягнутою: інакше весь ліс кільця лягав чорною заливкою з прямим краєм.
	for c: Dictionary in _ring_crowns:
		if _is_bare(c["node"]) == bare:
			out.append(Vector3(c["pos"].x, c["pos"].y, float(c["own_r"])))
	for e: Dictionary in plan:
		# Колода лежить на землі й неба не закриває. Підлісок (до LOW_KEEP) закриває його не більше за голе дерево: де високі
		# дерева знято (смуга просіки), глибина намету під самим підліском лягала б чорною дірою посеред лісу.
		if e["ground"] or String(e["node"]).begins_with("Log"):
			continue
		var low: bool = float(_lib[e["node"]]["h"]) * (e["xf"] as Transform3D).basis.get_scale().y <= LOW_KEEP
		if (_is_bare(e["node"]) or low) == bare:
			out.append(Vector3(e["pos"].x, e["pos"].y, float(e["r"])))
	return out


## Пізньої осені береза, дуб і кущі підліску стоять без листя (хвоя й живопліт — завжди): голі гілки,
## крізь які видно землю, а не намет. Форма `*_R` ще тримає листя. Дуби `Oak_A`/`Oak_B` пізньої бібліотеки
## зроблено з голих джерел (oak_*_bare), тож і тінь під ними — як під голою березою.
func _is_bare(node: String) -> bool:
	return _season == "late" and node.get_slice("_", 0) in ["Birch", "Oak", "Shrub"] and not node.ends_with("_R")


## Чи сітка `mesh_name` пізньої осені — голі гілки, чиє мереживо тримає bare_lod_shift (forest_crown.gdshader): прапорець —
## від сітки, яку малюють, а не від дерева плану. Проксі кільця малює й листяне `*_R` голою `*_A_Shadow`, а кущ живоплоту
## (`Hedge_Shrub`) — ті самі голі гілки, що й кущ підліску. Затінення землі класифікує `_is_bare`, окремо.
static func draws_lace(mesh_name: String, season: String) -> bool:
	if season != "late" or mesh_name.ends_with("_R"):
		return false
	return mesh_name.get_slice("_", 0) in ["Birch", "Oak", "Shrub"] or mesh_name.begins_with("Hedge_Shrub")


## Усе листя шару одним мешем на атлас, а не MultiMesh на форму: кожна форма була окремим викликом
## малювання. Вершини екземплярів переносяться у світ масово (`Transform3D * Packed…`), тож
## перебудова дошки після пролому — десятки мілісекунд. Повертає групи для розчинення: номер першого
## екземпляра групи в батчі лежить у "first".
func _batch(label: String, entries: Array[Dictionary], nodes: Array[Node]) -> Array[Dictionary]:
	var by_atlas: Dictionary = {}  ## атлас -> Array[Dictionary]
	for e: Dictionary in entries:
		var atlas: Texture2D = _atlas_of[e["mesh"]]
		if not by_atlas.has(atlas):
			by_atlas[atlas] = []
		if not _arrays.has(e["mesh"]):
			_arrays[e["mesh"]] = with_cap_height((e["mesh"] as Mesh).surface_get_arrays(0))
		e["arrays"] = _arrays[e["mesh"]]
		(by_atlas[atlas] as Array).append(e)
	var out: Array[Dictionary] = []
	var k: int = 0
	for atlas: Texture2D in by_atlas:
		var total: int = 0
		for e: Dictionary in by_atlas[atlas]:
			total += (e["list"] as Array).size()
		if total == 0:
			continue
		var batch: FoliageBatch = FoliageBatch.create(total)
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, batch.merge(by_atlas[atlas], true), [], {}, FoliageBatch.custom_flags())
		batch.texture.update(batch.image)
		var mat := ShaderMaterial.new()
		mat.shader = _batch_shader
		mat.set_shader_parameter("albedo_tex", atlas)
		mat.set_shader_parameter("alpha_cutoff", _atlas_cut[atlas])
		mat.set_shader_parameter("inst_data", batch.texture)
		mat.render_priority = BATCH_PRIORITY
		if _ring > 0:
			Surroundings.apply(mat, _board.size)
		_wire(mat)
		var n := MeshInstance3D.new()
		n.name = "%s_%d" % [label, k]
		k += 1
		n.mesh = m
		n.material_override = mat
		# Тінь лісу запечена: справжню тінь кидають лише юніти (§8).
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Картки розгортаються в шейдері, тож AABB меша не містить країв пучків.
		n.extra_cull_margin = 0.4
		add_child(n)
		nodes.append(n)
		for e: Dictionary in by_atlas[atlas]:
			out.append({"mmi": n, "batch": batch, "first": e["first"], "list": e["list"], "mesh": e["mesh"]})
	return out


## Масиви форми для злиття з відносною висотою пучка в COLOR.g вершин картки: місце пучка в кроні (COLOR.r, як у
## forest_crown.gdshader), поділене на найвище в цій формі. Шапка крони (cap_lo–cap_hi) читає саме її: пучки дуба сягають
## лише половини шкали, берези — 0,8, і спільне вікно світлило одні й обминало інші. COLOR.b — висота кута картки в кроні
## форми (0 — найнижчий кут, 1 — найвищий, `corner_height`): небо крони (sky_floor–sky_top) іде за нею. COLOR.r до неї не
## годиться — у ньому й глибина, і глибокі пучки, що проглядають крізь крону, лягали б темними цятками. На картці
## COLOR.rgb колір не множить, тож канали вільні; кора (вершини без UV2) лишається як у бібліотеці.
static func with_cap_height(a: Array) -> Array:
	var col: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2] if a[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
	if col.is_empty() or uv2.size() != col.size():
		return a
	var top: float = 0.0
	for i in col.size():
		if uv2[i] != Vector2.ZERO:
			top = maxf(top, clampf((col[i].r - 0.55) / 0.45, 0.0, 1.0))
	if top <= 0.0:
		return a
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var lo: float = INF
	var hi: float = -INF
	for i in col.size():
		if uv2[i] != Vector2.ZERO:
			lo = minf(lo, corner_height(v[i], uv2[i]))
			hi = maxf(hi, corner_height(v[i], uv2[i]))
	col = col.duplicate()
	for i in col.size():
		if uv2[i] != Vector2.ZERO:
			col[i].g = clampf((col[i].r - 0.55) / 0.45, 0.0, 1.0) / top
			col[i].b = (corner_height(v[i], uv2[i]) - lo) / maxf(hi - lo, 1e-4)
	var out: Array = a.duplicate()
	out[Mesh.ARRAY_COLOR] = col
	return out


## Висота кута картки над її центром у моделі: картка розгортається до камери, і зсув кута вгору на екрані (UV2.y) у
## світі — це UV2.y · CORNER_UP (косинус нахилу камери ≈ 45–55°). Тож градієнт неба крони суцільний через картки, а не
## ступінчастий по картці.
static func corner_height(centre: Vector3, corner: Vector2) -> float:
	return centre.y + corner.y * CORNER_UP


## Запечена тінь лісу: на кожну крону — м'яка пляма, зсунута від сонця на висоту крони ·
## котангенс висоти сонця; маска лягає на землю сіткою по рельєфу напівпрозорим чорним.
## Плями не додаються, а беруть більшу: у зімкнутому лісі тінь одна, а не темніша в кілька шарів.
func _bake_shadow(crowns: Array[Dictionary]) -> void:
	if _shadow != null:
		_shadow.free()
		_shadow = null
	if crowns.is_empty() or shadow_strength <= 0.0:
		return
	var w: int = _world.size.x * SHADOW_PX
	var h: int = _world.size.y * SHADOW_PX
	var mask := PackedFloat32Array()
	mask.resize(w * h)
	var flat := Vector2(sun_dir.x, sun_dir.z)
	var away: Vector2 = -flat.normalized() * flat.length() / maxf(sun_dir.y, 0.2)
	for c: Dictionary in crowns:
		# Центр крони — на ~0,6 висоти дерева; пляма — ~0,8 її радіуса, край м'який.
		var at: Vector2 = (c["pos"] as Vector2) + away * float(c["top"]) * 0.6 - Vector2(_world.position)
		var r: float = float(c["r"]) * 0.8 * SHADOW_PX
		var cx: float = (at.x + 0.5) * SHADOW_PX
		var cy: float = (at.y + 0.5) * SHADOW_PX
		for y in range(maxi(0, floori(cy - r)), mini(h, ceili(cy + r) + 1)):
			for x in range(maxi(0, floori(cx - r)), mini(w, ceili(cx + r) + 1)):
				var d: float = Vector2(x + 0.5 - cx, y + 0.5 - cy).length() / maxf(r, 0.01)
				if d < 1.0:
					var i: int = y * w + x
					mask[i] = maxf(mask[i], smoothstep(1.0, 0.55, d))
	var img := Image.create(w, h, false, Image.FORMAT_L8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, Color(mask[y * w + x], 0, 0))
	for k in SHADOW_BLUR:
		img.resize(w / 2, h / 2, Image.INTERPOLATE_BILINEAR)
		img.resize(w, h, Image.INTERPOLATE_BILINEAR)
	# Сітка лише на тайлах із тінню, квад на тайл, кути — на рельєфі.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n: int = 0
	for ty in _world.size.y:
		for tx in _world.size.x:
			var any: bool = false
			for y in range(ty * SHADOW_PX, (ty + 1) * SHADOW_PX):
				for x in range(tx * SHADOW_PX, (tx + 1) * SHADOW_PX):
					if img.get_pixel(x, y).r > 0.02:
						any = true
						break
				if any:
					break
			if not any:
				continue
			var o := Vector2(_world.position) + Vector2(tx, ty) - Vector2(0.5, 0.5)
			var q: Array[Vector2] = [o, o + Vector2(1, 0), o + Vector2(1, 1), o + Vector2(0, 1)]
			for k: int in [0, 1, 2, 0, 2, 3]:
				st.set_uv((q[k] + Vector2(0.5, 0.5) - Vector2(_world.position)) / Vector2(_world.size))
				st.add_vertex(Vector3(q[k].x, TerrainHeight.ground_y(q[k].x, q[k].y) + SHADOW_LIFT, q[k].y))
			n += 1
	if n == 0:
		return
	var mat := ShaderMaterial.new()
	mat.shader = _shadow_shader()
	mat.set_shader_parameter("mask", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("strength", shadow_strength)
	if _ring > 0:
		Surroundings.apply(mat, _board.size)
	_shadow = MeshInstance3D.new()
	_shadow.name = "Forest_Shadow"
	_shadow.mesh = st.commit()
	# Раніше за напівпрозорі крони: тінь лягає лише на землю, а не на розчинену крону над нею.
	mat.render_priority = FOREST_PRIORITY
	_shadow.material_override = mat
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shadow)


static var _shadow_shader_cache: Shader


static func _shadow_shader() -> Shader:
	if _shadow_shader_cache == null:
		_shadow_shader_cache = Shader.new()
		# Чорне з прозорістю strength · маска — те саме, що множення кольору землі на (1 − a): тінь
		# лягає й на шрами, колії та просіку. blend_mul на мобільному рендері малювався не множенням.
		_shadow_shader_cache.code = """shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;
#include "res://game/battle/shaders/surroundings.gdshaderinc"
uniform sampler2D mask : filter_linear, repeat_disable;
uniform float strength = 0.15;
varying vec3 world_pos;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = strength * texture(mask, UV).r;
	// Під імлою кільця тіні немає: темна пляма крізь імлу читалась би брудом.
	if (surround) {
		ALPHA *= 1.0 - fog_bank(world_pos, CAMERA_POSITION_WORLD, normalize(-INV_VIEW_MATRIX[2].xz)).a;
	}
}
"""
	return _shadow_shader_cache


## Наскільки крона закриває показаних юнітів: 1 — не закриває, 0 — повністю. `back` — напрям
## від сцени до камери (вісь погляду): він залежить лише від нахилу, тобто від зуму, а не від
## пану, тож розчинення не треба перераховувати, поки гравець тягне камеру.
func _cover(entry: Dictionary, back: Vector3) -> float:
	var flat := Vector2(back.x, back.z)
	var dir: Vector2 = flat.normalized()
	# Висота променя над землею на кожну клітинку вздовж погляду; без нахилу (погляд згори) — крона
	# закриває юніта, лише стоячи над ним.
	var slope: float = back.y / flat.length() if flat.length() > 0.05 else -1.0
	var p: Vector2 = entry["pos"]
	var top: float = entry["top"]
	var r: float = float(entry.get("r", 0.0))
	var a: float = 1.0
	for c in _reveal:
		var u := Vector2(c)
		if slope <= 0.0:
			var reach: float = FADE_MARGIN + UNIT_HALF
			var k: float = smoothstep(reach, reach + FADE_SOFT, p.distance_to(u))
			if k < 0.999:
				_fading[c] = true
			a = minf(a, k)
			continue
		# дешеве відсіювання вбік — до рельєфу
		if absf((p - u).dot(Vector2(-dir.y, dir.x))) - SLOT_SPREAD >= r:
			continue
		# рельєф: крона стоїть на своїй землі, юніт — на своїй (кущ на схилі до камери сягає вище в погляд)
		var base: float = (entry["xf"] as Transform3D).origin.y - float(_reveal_ground[c])
		# усі юніти під цією кроною, не лише перший: точка потрібна кожному
		if covers_slots(p, r, top, u, dir, slope, base):
			_fading[c] = true
			a = 0.0
	return a


## Чи закриває крона (стовп радіусом `r` від `CROWN_LOW` висоти до верху) хоч якийсь промінь до камери від
## бійців юніта на клітинці `u`: бійці — у квадраті ±SLOT_SPREAD довкола середини, промінь — від ступень
## (FIGURE_LOW) до голови (FIGURE_HIGH). Над кругом крони промінь іде відрізком s ∈ [t − w, t + w]
## уздовж погляду (лише до камери, s ≥ 0) і піднімається на slope · s.
## `base` — на скільки земля під кроною вища за землю під юнітом.
static func covers_slots(p: Vector2, r: float, top: float, u: Vector2, dir: Vector2, slope: float, base: float = 0.0) -> bool:
	var t: float = (p - u).dot(dir)
	var lat: float = maxf(absf((p - u).dot(Vector2(-dir.y, dir.x))) - SLOT_SPREAD, 0.0)
	if lat >= r:
		return false
	var w: float = sqrt(r * r - lat * lat)
	var s0: float = maxf(t - SLOT_SPREAD - w, 0.0)
	var s1: float = t + SLOT_SPREAD + w
	if s1 <= s0:
		return false
	return FIGURE_LOW + slope * s0 <= base + top and FIGURE_HIGH + slope * s1 >= base + top * CROWN_LOW


func _apply_fade() -> void:
	_fade_zoom = _zoom
	_free(_soft_nodes)
	var cam3d: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var back: Vector3 = cam3d.global_transform.basis.z if cam3d != null else Vector3.UP
	var faded: Dictionary = {}  ## атлас -> Array[{mesh, xf, rgb, alpha}]
	_reveal_ground.clear()
	_fading.clear()
	for c: Vector2i in _reveal:
		_reveal_ground[c] = TerrainHeight.ground_y(c.x, c.y)
	for g: Dictionary in _ring_fadable + _fadable:
		var batch: FoliageBatch = g["batch"]
		var list: Array = g["list"]
		# підлісок далі за DETAIL_ZOOM не малюється — і нема чого розчиняти; set_zoom перерахує на наближенні
		if _zoom > DETAIL_ZOOM and _under.has(g.get("mmi")):
			for i in list.size():
				batch.set_alive(int(g["first"]) + i, true)
			var whole := PackedFloat32Array()
			whole.resize(list.size())
			whole.fill(1.0)
			g["alpha"] = whole
			continue
		# Альфа екземплярів зберігається і тут: тести читають її, не зазираючи в таблицю батча.
		var alpha := PackedFloat32Array()
		alpha.resize(list.size())
		for i in list.size():
			var k: float = _cover(list[i], back) if not _reveal.is_empty() and float(list[i]["top"]) >= FADE_MIN_TOP else 1.0
			alpha[i] = 1.0 if k >= 0.999 else 0.0
			batch.set_alive(int(g["first"]) + i, alpha[i] >= 1.0)
			if k < 0.999:
				var atlas: Texture2D = _atlas_of[g["mesh"]]
				if not faded.has(atlas):
					faded[atlas] = []
				(faded[atlas] as Array).append(_fade_item(g["mesh"], list[i], lerpf(FADE_ALPHA, 1.0, k)))
		g["alpha"] = alpha
	for g: Dictionary in _ring_fadable + _fadable:
		(g["batch"] as FoliageBatch).upload()
	_show_fade(faded)
	for m: ShaderMaterial in _fade_color.values():
		set_fade_points(m, _fading.keys())
		_wire_marks_only(m)


## Прогрів за гейтом (BattleScreen._warm_board): розчинена крона кожного атласу — найближча до
## `near` — показана, щоб прохід глибини й колір розчинення скомпілювались до першого юніта під
## кроною. Повертає клітинку крони (−1, −1 — лісу немає); показане скидає set_reveal_cells.
func warm_fade(near: Vector2i) -> Vector2i:
	var pick: Dictionary = {}  ## атлас -> [відстань², запис]
	for g: Dictionary in _fadable:
		var atlas: Texture2D = _atlas_of[g["mesh"]]
		for it: Dictionary in g["list"]:
			if float(it["top"]) < FADE_MIN_TOP:
				continue
			var d: float = (it["pos"] as Vector2).distance_squared_to(Vector2(near))
			if not pick.has(atlas) or d < float(pick[atlas][0]):
				pick[atlas] = [d, _fade_item(g["mesh"], it, FADE_ALPHA)]
	_free(_soft_nodes)
	var faded: Dictionary = {}
	var cell := Vector2i(-1, -1)
	for atlas: Texture2D in pick:
		var it: Dictionary = pick[atlas][1]
		faded[atlas] = [it]
		var p: Vector2 = it["pos"]
		cell = Vector2i(roundi(p.x), roundi(p.y))
	_show_fade(faded)
	return cell


func _show_fade(faded: Dictionary) -> void:
	var idx: int = 0
	for atlas: Texture2D in faded:
		var n := MeshInstance3D.new()
		n.name = "Fade_%d" % idx
		idx += 1
		n.mesh = _fade_mesh(faded[atlas])
		n.material_override = _fade_mat[atlas]
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.extra_cull_margin = 0.4
		n.set_meta("alphas", (faded[atlas] as Array).map(func(it: Dictionary) -> float: return it["alpha"]))
		add_child(n)
		_soft_nodes.append(n)
		# той самий меш кольором — окремим вузлом, щоб пріоритет ставив його після глибини всіх атласів
		var c := MeshInstance3D.new()
		c.name = n.name + "_c"
		c.mesh = n.mesh
		c.material_override = _fade_color[atlas]
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.extra_cull_margin = 0.4
		add_child(c)
		_soft_nodes.append(c)


## Запис розчиненої копії для `_fade_mesh`: екземпляр `it` форми `mesh` із прозорістю `alpha`.
func _fade_item(mesh: Mesh, it: Dictionary, alpha: float) -> Dictionary:
	return {"mesh": mesh, "xf": it["xf"], "rgb": it["rgb"], "bark": it["bark"], "lace": it["lace"], "alpha": alpha, "pos": it["pos"]}


## Тон кори екземпляра з тоном `rgb` від розсадки: відтінок тону (бура гола крона, жовтий чи помаранчевий лист) —
## колір листя, а кора бере лише його яскравість (G): інакше стовбури голих беріз River лягали лососевими смугами.
## Колода — сама кора, і її бурий тон (ForestScatter.LATE_LOG_WARM) задуманий для кори.
static func bark_tone(node: String, rgb: Color) -> Color:
	return Color(rgb.r, rgb.g, rgb.b) if node.begins_with("Log") else Color(rgb.g, rgb.g, rgb.g)


## Розчинені екземпляри одного атласу — одна сітка у світових координатах: вершини й нормалі
## перетворені, зсув кута картки (UV2) помножено на горизонтальний масштаб екземпляра (шейдер
## множить на масштаб моделі, а в злитої сітки він 1), тон — у CUSTOM0 (у вершин кори — тон кори), прапорець голої
## крони — у CUSTOM0.a, прозорість — в альфі кольору.
func _fade_mesh(items: Array) -> ArrayMesh:
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var col := PackedColorArray()
	var tone := PackedFloat32Array()
	var idx := PackedInt32Array()
	for it: Dictionary in items:
		var mesh: Mesh = it["mesh"]
		if not _arrays.has(mesh):
			_arrays[mesh] = with_cap_height(mesh.surface_get_arrays(0))
		var a: Array = _arrays[mesh]
		var xf: Transform3D = it["xf"]
		var s: float = xf.basis.x.length()
		var rgb: Color = it["rgb"]
		var bark: Color = it.get("bark", rgb)
		var lace: float = float(it.get("lace", 0.0))
		var base: int = v.size()
		var src_v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var src_n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var src_uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		var src_uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var src_c: PackedColorArray = a[Mesh.ARRAY_COLOR]
		for i in src_v.size():
			v.append(xf * src_v[i])
			nrm.append((xf.basis * src_n[i]).normalized())
			uv.append(src_uv[i])
			uv2.append(src_uv2[i] * s)
			var c: Color = src_c[i] if not src_c.is_empty() else Color.WHITE
			col.append(Color(c.r, c.g, c.b, float(it["alpha"])))
			var c_tone: Color = rgb if src_uv2[i] != Vector2.ZERO else bark
			tone.append_array([c_tone.r, c_tone.g, c_tone.b, lace])
		for i: int in a[Mesh.ARRAY_INDEX]:
			idx.append(base + i)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_CUSTOM0] = tone
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
			Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return m


## Дешеве світло крон (BoardView.apply_msaa): без MSAA — розсіяне світло й тіні крона рахує сама, з MSAA — рушій,
## бо тоді старі крони ще брали світло зонда, якого стале розсіяне світло не замінює. Діє наживо.
func set_cheap_light(on: bool) -> void:
	_cheap_light = on
	var cheap: bool = on and _cheap_possible
	# Кожне присвоєння Shader.code перекомпільовує шейдер навіть із тим самим кодом, а apply_msaa
	# приходить після будь-якої зміни графіки — без цієї перевірки бій гальмував би на трьох компіляціях.
	if int(cheap) == _light_applied:
		return
	_light_applied = int(cheap)
	for e: Array in _light_codes:
		(e[0] as Shader).code = opaque_cut(e[1]) if cheap else without_cheap_light(e[1])


## Код шейдера крони з світлом рушія: без `ambient_light_disabled, shadows_disabled` і власного розсіяного світла.
static func without_cheap_light(code: String) -> String:
	if not code.contains(", ambient_light_disabled, shadows_disabled"):
		return code
	return _replace_checked(code, [
			[", ambient_light_disabled, shadows_disabled", ""],
			["\tEMISSION += ALBEDO * foliage_ambient;\n", ""]])


## Крона без alpha-to-coverage (дешевий шлях без MSAA, разом із дешевим світлом): непрозорий прохід і відсікання за
## порогом наприкінці fragment(), після блоку ліній — ранній discard на Pixel ламає контури й мітки, бо блок бере
## похідні. Код без `alpha_to_coverage` (копії розчинення) лишається як є.
static func opaque_cut(code: String) -> String:
	if not code.contains(", alpha_to_coverage"):
		# Копія розчинення: глибина кадру без MSAA містить і звичайні крони, тож корпус від листя відрізняє маска клітинок.
		if code.contains("float mark_clear("):
			return _replace_checked(code, [
					["// Точка землі, яку закриває точка крони p: перший перетин", _MARK_HULL_GLSL + "\n// Точка землі, яку закриває точка крони p: перший перетин"],
					["float above_mark = above * mark_clear(", "float above_mark = above * mark_hull_clear("],
					["INV_PROJECTION_MATRIX, VIEW_MATRIX);", "INV_PROJECTION_MATRIX, VIEW_MATRIX, INV_VIEW_MATRIX);"]])
		return code
	return _replace_checked(code, [
			[", alpha_to_coverage", ""],
			["ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));",
					"if (t.a < cut) { discard; }"]])


## Розсіяне світло й тіні рушія крона вимикає лише на Mobile (де тінь коштує ≈5 мс на Pixel, розсіяне світло ≈2,5 мс). У Compatibility
## (запасний шлях старих телефонів) рушій рахує розсіяне світло інакше — не сталим кольором, і жоден множник
## не збігся з ним у кадрі (розбіжність до 50 рівнів), тож там шейдер лишається з розсіяним світлом і тінями рушія.
static func engine_light(code: String, renderer: String) -> String:
	if renderer != "gl_compatibility":
		return code
	return without_cheap_light(code)


## Шейдер злитих крон для рендерера `renderer` (RenderingServer.get_current_rendering_method()).
static func batch_code(renderer: String) -> String:
	# Злита сітка: тон, масштаб картки й видимість екземпляра беруться з таблиці за номером у
	# CUSTOM0.x (у MultiMesh це були б INSTANCE_CUSTOM і масштаб матриці).
	var fetch: String = (FoliageBatch.glsl_fetch(true) + "\n\tinst_tone = dot(UV2, UV2) > 0.0 ? batch_a.rgb : batch_b.gba;"
			+ "\n\tCOLOR.a *= batch_a.a;\n\tbase_y = batch_origin.y;")
	var code: String = _replace_checked(_SHADER.code, [
			["varying flat float piece_hash;", "varying flat float piece_hash;\n" + FoliageBatch.glsl_decl()],
			["inst_tone = dot(INSTANCE_CUSTOM.rgb, INSTANCE_CUSTOM.rgb) > 0.0 ? INSTANCE_CUSTOM.rgb : vec3(1.0);", fetch],
			["lace = INSTANCE_CUSTOM.a * bare_lod_shift;", "lace = batch_c.a * bare_lod_shift;"],
			["float s = length(MODEL_MATRIX[0].xyz);", "float s = batch_scale;"]])
	if renderer != "gl_compatibility":
		return code
	# Юніта під кронами відкриває прохід глибини розчинення (FOREST_PRIORITY): за найближчою
	# розчиненою кроною він закриває все, що прозорий прохід малює після нього. Mobile кладе крону з
	# порогом альфи й краєм alpha-to-coverage у прозорий прохід, а Compatibility — у непрозорий, до
	# маски, і крони між розчиненою та юнітом лишались цілими. Тут крона прозора сама: та сама
	# вирізка, ALPHA 1 (змішування нічого не міняє), глибину пише, як і непрозора.
	return engine_light(_replace_checked(code, [
			["render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform, alpha_to_coverage,",
					"render_mode cull_disabled, depth_draw_always, skip_vertex_transform,"],
			["ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));",
					"if (t.a < cut) { discard; }\n\tALPHA = 1.0;"]]), renderer)


## Шейдер розчинення збирається заміною рядків forest_crown.gdshader; заміна, що не знайшла
## рядка, — помилка навіть у релізі (assert у релізі зникає), і ліс тоді лишається без розчинення.
static func _replace_checked(code: String, pairs: Array) -> String:
	for pair: Array in pairs:
		if not code.contains(pair[0]):
			push_error("ForestLayer: у forest_crown.gdshader немає рядка «%s» — шейдер розчинення не зібрано" % pair[0])
			continue
		code = code.replace(pair[0], pair[1])
	return code


func _on_ground(xf: Transform3D) -> Transform3D:
	xf.origin.y += TerrainHeight.ground_y(xf.origin.x, xf.origin.z)
	return xf


## Плоский шматок землі не може лишатись пласким квадом: рельєф прорізав би його прямими
## лініями. Усі шматки — один меш, один виклик малювання.
func _drape(src: Mesh, xfs: Array[Transform3D]) -> ArrayMesh:
	var a: Array = src.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for t in uv:
		lo = lo.min(t)
		hi = hi.max(t)
	var corner: Dictionary = {}
	for i in v.size():
		corner[Vector2i(int(uv[i].x > (lo.x + hi.x) * 0.5), int(uv[i].y > (lo.y + hi.y) * 0.5))] = v[i]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var base: int = 0
	for xf: Transform3D in xfs:
		for j in DRAPE + 1:
			for i in DRAPE + 1:
				var fx: float = float(i) / DRAPE
				var fy: float = float(j) / DRAPE
				var local: Vector3 = (corner[Vector2i(0, 0)] as Vector3).lerp(corner[Vector2i(1, 0)], fx).lerp(
						(corner[Vector2i(0, 1)] as Vector3).lerp(corner[Vector2i(1, 1)], fx), fy)
				var w: Vector3 = xf * local
				w.y = TerrainHeight.ground_y(w.x, w.z) + DRAPE_LIFT
				st.set_uv(Vector2(lerpf(lo.x, hi.x, fx), lerpf(lo.y, hi.y, fy)))
				st.set_normal(Vector3.UP)
				st.add_vertex(w)
		for j in DRAPE:
			for i in DRAPE:
				var k: int = base + j * (DRAPE + 1) + i
				for idx: int in [k, k + 1, k + DRAPE + 2, k, k + DRAPE + 2, k + DRAPE + 1]:
					st.add_index(idx)
		base += (DRAPE + 1) * (DRAPE + 1)
	var m: ArrayMesh = st.commit()
	m.surface_set_material(0, src.surface_get_material(0))
	return m
