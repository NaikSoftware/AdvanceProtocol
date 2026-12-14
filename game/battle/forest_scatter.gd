class_name ForestScatter
extends RefCounted
## Правила розкидання лісу: де стоїть яке дерево, кущ, смуга узлісся, колода й шматок землі
## просіки, якого масштабу й тону. Чиста функція `plan()`: ті самі клітинки, проломи, сезон і
## зерно дають той самий ліс.
##
## Кожна точка сітки, клітинка й сторона узлісся має власне зерно `hash([зерно, шар, x, y])`,
## а не один послідовний генератор: новий пролам змінює лише дерева біля нього. Проломи
## на дошці свої для кожного гравця (з його `seen`), і перемішаний після пролому ліс видав
## би, де пройшов ворог. `Rules.roll` тут не використовується: дерева не зсувають кидки бою.
##
## Глибина `depth` — відстань у тайлах до найближчої клітинки без лісу (назовні — мінус
## відстань до лісу), плюс шум ±`EDGE_NOISE`: край не йде по межах клітинок. Проламані
## клітинки для глибини лишаються лісом.

const TILE_M: float = 8.0

const EDGE_NOISE: float = 0.3
const JITTER: float = 0.4
## Намет: `depth` > `CANOPY_FROM`, масштаб меша 0,9–1,1; крайовий ряд — `EDGE_FROM`–`EDGE_TO`.
const CANOPY_FROM: float = 0.35
const CANOPY_GRID: float = 4.8
## Кандидатів намету й узлісся в стільки разів густіше, ніж дерев: відстань (`SPACING_*`) проріджує їх до
## майже щільного пакування. На рідшій сітці розріджування лишало ~1,3 дерева на клітинку з медіаною 5 м.
const OVERSAMPLE: float = 2.0
## Дерева вищі, а крона вужча за висоту (`WIDE`): окремі крони на 4–5 м одна від одної з видимими стовбурами
## й темною землею між ними, а не суцільна шапка широких пласких крон.
const CANOPY_SCALE: Vector2 = Vector2(1.15, 1.4)
const EDGE_FROM: float = 0.15
const EDGE_TO: float = 0.4
const EDGE_DENSITY: float = 3.5
const EDGE_SCALE: Vector2 = Vector2(1.05, 1.25)
## Кущі біля краю (`depth` 0…`SHRUB_BAND`) і підлісок усередині; висоти — у метрах.
const SHRUB_BAND: float = 0.6
const SHRUB_DENSITY: float = 4.5
const SHRUB_H: Vector2 = Vector2(2.0, 4.0)
const UNDERSTORY_DENSITY: float = 1.0
const UNDERSTORY_H: Vector2 = Vector2(1.5, 2.5)
const LOG_DENSITY: float = 0.25
## Смуга узлісся: відступ від сторони клітинки ± шум, уздовж сторони ±10°.
const HEDGE_INSET: float = 0.2
const HEDGE_WANDER: float = 0.25
## Вид — із шуму насаджень (10–30 м), тон — великий спокійний шум ±`TONE_VAR`.
const STAND_FREQ: float = 1.0 / 3.0
const TONE_FREQ: float = 1.0 / 2.5
const TONE_VAR: float = 0.03
## Розкид окремих дерев: яскравість ±TREE_GAIN, тепліше чи холодніше на ±TREE_WARM.
const TREE_GAIN: float = 0.12
const TREE_WARM: float = 0.06
## У скільки разів крона ширша за масштаб висоти. Ширші крони за відстані 4–5 м налягають одна на одну
## й зливаються в пласку шапку (і множать перекриття фрагментів); вужчі (0,75) — розсипаються конфеті.
const WIDE: float = 0.9
## Біля просіки: крони тоншають до неї поступово (`LANE_THIN`) і не нависають над нею; обабіч —
## `LANE_SHRUBS` кущів на тайл (0,3–1,2 тайла від проламу). Танк трощить лише свою клітинку, тож
## сусідні клітинки лишаються лісом; крона, що нависала б над проламом, з камери накривала б танк.
const LANE_THIN: float = 0.15
const LANE_SHRUBS: float = 4.0
## Ближче за `LANE_NEAR` тайла до проламу крона вужча й нижча (`LANE_SCALE`): широка не вміщалась між
## проламом і краєм сусідньої клітинки, і та лишалась порожньою. Множник — від вищих дерев намету, тож
## біля просіки дерева того ж розміру, що й до них.
const LANE_NEAR: float = 2.0
const LANE_SCALE: float = 0.55
## Тон повалених стовбурів просіки (множник кольору екземпляра) за порою року — кожна пора має
## свою карту й своє світло. Під похмурим небом пізньої осені тонкий циліндр світлішав до сірої
## жердини; на сонячних картах низьке сонце світить у тіньовий бік, що бере блакитне небо, і
## стовбур синів до чорного. Тон теплий — кора сіро-бура, освітлений бік не світліший за траву
## довкола: світла деревина на просіці читалась свіжим зламом.
const LOG_TONE: Dictionary = {"late": Color(0.75, 0.64, 0.5), "summer": Color(1.15, 0.95, 0.74), "early": Color(1.15, 0.95, 0.74)}

## Склад лісу: частки видів (префікс вузла або ім'я вузла) у наметі й у крайовому ряду.
const WOODS: Dictionary = {
	"pine": {"canopy": {"Pine": 0.35, "Spruce": 0.55, "Birch": 0.1}, "edge": {"Spruce_B": 0.45, "Pine": 0.3, "Birch": 0.25}, "belt": {"Shrub": 1.0}, "hedge_evergreen": 0.85, "density": 4.8},
	"mixed": {"canopy": {"Pine": 0.2, "Spruce": 0.4, "Birch": 0.2, "Oak": 0.2}, "edge": {"Spruce_B": 0.35, "Birch": 0.4, "Oak": 0.25}, "belt": {"Shrub": 1.0}, "hedge_evergreen": 0.6, "density": 4.6},
	"deciduous": {"canopy": {"Oak": 0.6, "Birch": 0.3, "Spruce": 0.1}, "edge": {"Birch": 0.45, "Oak": 0.3, "Spruce_B": 0.25}, "belt": {"Shrub": 1.0}, "hedge_evergreen": 0.4, "density": 3.4},
}

## Пізня осінь, як у референсі: три чверті листяних — ще з листям (форми `*_R`), решта голі. Крони з листям —
## трьома тонами цілими деревами (множник кольору екземпляра, частки за хешем місця); хвоя — без них.
const LATE_LEAFY: float = 0.75
## `gain` — яскравість тону: помаранчеві крони темніші й рідші, як іржаві в референсі; світлі й часті лягали
## лососевими плямами. Оливковий тон зеленіший: атлас листяних пізньої осені бурий, і з м'якшим оливковим крона
## лишалась бурою — теплою була майже кожна листяна.
const LATE_TINTS: Dictionary = {
	"orange": {"share": 0.22, "rgb": Color(1.41, 0.96, 0.6), "gain": 0.8},
	"ochre": {"share": 0.23, "rgb": Color(1.3, 1.12, 0.62), "gain": 1.0},
	"olive": {"share": 0.55, "rgb": Color(0.7, 1.2, 0.75), "gain": 1.0},
}
## Наскільки тони пізньої осені (LATE_TINTS) відходять від білого. Повні тони (1) робили верхні картки
## крон яскраво-помаранчевими наліпками.
const LATE_TINT_MIX: float = 0.4

## Пізня осінь: листяний ліс з хвойною домішкою (~30 %): зелені лише хвойні, а листяні на дві
## третини голі, решта з бурим листям (форми `*_R` у бібліотеці пізньої осені).
const LATE_CANOPY: Dictionary = {"Spruce": 0.3, "Pine": 0.2, "Birch": 0.25, "Oak": 0.25}
const LATE_DENSITY: float = 5.0
const LATE_EDGE: Dictionary = {"Spruce_B": 0.4, "Birch": 0.3, "Oak": 0.3}
## Ширина крони ялини пізньої осені (замість WIDE): вужчі шпилі, але без просвітів голої
## землі між ними.
const LATE_SPRUCE_W: float = 0.85
const LATE_SPRUCE := Color(0.62, 0.68, 0.76)
## Кущі й смуги узлісся пізньої осені темніші: світло-сірі голі гілки й смуга довкола гаю читались сірим ряботинням
## поверх темної підлоги, а в референсі голе гілля — тьмяно-буре. Темніший тон читався цілими чорними плямами.
const LATE_BARE_TONE: float = 0.78
## Голі листяні крони пізньої осені — бурі, а не сірі: сірий множник на глибокій тіні крони (River z6) давав
## сіро-чорну, ніби обвуглену крону (~20 рівнів), а голе гілля в референсі темно-буре. G трохи нижче за 1, тож крона
## світліша за LATE_BARE_TONE лише на третину, і голе гілля вгорі не стає світлим ряботинням.
const LATE_BARE_CROWN := Color(1.4, 0.98, 0.7)
## Колоди на підлозі пізнього лісу темніші й бурі: сіра кора під похмурим небом світилась на темній підлозі світлими
## жердинами. Але й не темніша: на піднятій підлозі River (`occlusion` 0,9) колода в 0,22 лише в 1,4 раза світліша
## за землю й під юнітом не читалась. Колода читається вдвічі світлішою за підлогу: тон лінійний, а яскравість кадру —
## приблизно його корінь 2,2 степеня. Відтінок G не змінює: тон колоди — у G,
## як в інших рослин.
const LATE_LOG_TONE: float = 0.47
const LATE_LOG_WARM := Color(1.35, 1.0, 0.7)
## Підріст по всій підлозі пізнього лісу (0,1–0,2 тайла заввишки): голі бурі кущі з рідкою
## молодою ялиною — земля під голими кронами не світить, а зеленого — лише хвоя.
const LATE_FLOOR_DENSITY: float = 1.0
const LATE_FLOOR_H: Vector2 = Vector2(0.8, 1.6)
const LATE_FLOOR: Dictionary = {"Shrub": 0.7, "Spruce_B": 0.3}
## Пояс узлісся, підлісок і смуга біля просіки пізньої осені.
const LATE_UNDER: Dictionary = {"Shrub": 0.7, "Spruce_B": 0.3}
const LATE_HEDGE_EVERGREEN: float = 0.35

## Рання осінь: атлас листяних крон оливково-жовтий; цілими кронами частка `TURN_ORANGE_SHARE`
## жовто-помаранчеві, `TURN_GREEN_SHARE` ще зелені. Пороги — квантилі шуму `TURN_FREQ` по
## лісових клітинках цієї карти, тож частки ті самі на будь-якій карті. Яскравість тонів та
## сама (≈ 1): різниться відтінок, а не світлість, інакше крони лягають плямами.
const TURN_FREQ: float = 1.0 / 2.0
const TURN_ORANGE_SHARE: float = 0.22
const TURN_GREEN_SHARE: float = 0.2
const TURN_ORANGE := Color(1.08, 0.94, 0.76)
const TURN_GREEN := Color(0.84, 1.04, 0.9)
const AUTUMN_SPECIES: PackedStringArray = ["Birch", "Oak", "Hero"]
## Літо: береза світліша й жовтіша, дуб темніший — породи не зливаються в один тон.
const SUMMER_TONE: Dictionary = {"Birch": Color(1.07, 1.08, 0.9), "Oak": Color(0.9, 0.95, 0.88)}

## Найменша відстань між стовбурами дерев намету й узлісся (тайли): листяні 4 м, хвойні 4,5 м, як у референсі
## UE (медіана найближчого сусіда там 4,56 м). Без неї крони сітки з кроком 3,6 м лягали одна на одну, і ліс
## читався суцільними шарами, а не окремими деревами; просвіти між кронами — темна підлога лісу.
const SPACING_BROADLEAF: float = 0.5
const SPACING_CONIFER: float = 0.5625
const CONIFERS: PackedStringArray = ["Pine", "Spruce"]
## Шари, дерева яких тримають відстань одне від одного (і від поставлених вручну).
const SPACED: Array[int] = [Layer.CANOPY, Layer.EDGE]

## Номери шарів для зерна точки: однакова точка різних шарів не має однакових кидків.
enum Layer { CANOPY, EDGE, BELT, LOGS, UNDER, FLOOR, LANE, HEDGE, BROKEN, FIXED, FALLBACK }

var _cells: Dictionary
var _wood_at: Callable
var _broken: Dictionary
var _season: String
var _seed: int
var _lib: Dictionary
var _prefixes: Dictionary = {}  ## префікс виду -> Array[String] імен вузлів
var _noise := FastNoiseLite.new()
var _stand := FastNoiseLite.new()
var _tone := FastNoiseLite.new()
var _turn := FastNoiseLite.new()
var _turn_hi: float = 0.0
var _turn_lo: float = 0.0
var _stand_sorted: PackedFloat32Array = []  ## шум насаджень по лісу карти, для квантилів
var _out: Array[Dictionary] = []
var _limit := Rect2i()
var _fixed_u: Dictionary = {}  ## Vector2 -> частка в розподілі осені для поставлених вручну
var _fixed: Array = []
## Розріджування: параметри шарів із відстанню (шар -> Dictionary), кандидати (Vector3i(шар, ix, iy) -> запис
## або {} — точки немає) і пам'ять «локальний мінімум» / «лишається».
var _spec: Dictionary = {}
var _cand: Dictionary = {}
var _minimum: Dictionary = {}
var _kept: Dictionary = {}
var _conf: Dictionary = {}
## Клітинки, у яких уже стоїть дерево (Vector2i -> true).
var _crowned: Dictionary = {}


## План лісу.
## - `cells`: Vector2i -> true — лісові клітинки;
## - `wood_at`: (Vector2) -> String — склад лісу в точці (ключ `WOODS`);
## - `broken`: Vector2i -> true — проламані клітинки того, хто дивиться;
## - `season`: late | summer | early; `seed` — зерно карти;
## - `library`: ім'я вузла -> {"h": висота AABB, "half": півширина AABB} (тайли, масштаб 1);
## - `fixed`: [[ім'я вузла, Vector2]] — поодинокі дерева, поставлені вручну;
## - `area`: лише ця частина карти (тайли); порожня — увесь ліс. Зерна точок ті самі, тож
##   план частини збігається з тією самою частиною плану цілого.
## Повертає записи {"node", "xf" (Transform3D у тайлах, y = 0 — земля), "pos", "r" (радіус
## крони), "rgb" (тон), "turn" ("orange" | "green" | ""), "ground" (шматок землі просіки)}.
static func plan(cells: Dictionary, wood_at: Callable, broken: Dictionary, season: String, seed: int,
		library: Dictionary, fixed: Array = [], area: Rect2i = Rect2i()) -> Array[Dictionary]:
	var f := ForestScatter.new()
	f._limit = area
	f._cells = cells
	f._wood_at = wood_at
	f._broken = broken
	f._season = season
	f._seed = seed
	f._lib = library
	f._fixed = fixed
	for name: String in library:
		var prefix: String = name.get_slice("_", 0)
		if not f._prefixes.has(prefix):
			f._prefixes[prefix] = []
		(f._prefixes[prefix] as Array).append(name)
	f._init_noise()
	f._scatter()
	# Поставлених вручну дерев мало, і випадковий тон давав їм усім один колір: частки осені
	# розкладено по них рівно (u = (i + 0,5) / n) і перемішано зерном.
	var us: Array[float] = []
	for i in fixed.size():
		us.append((i + 0.5) / fixed.size())
	var shuffle := f._rng(Layer.FIXED, fixed.size(), 1)
	for i in range(us.size() - 1, 0, -1):
		var j: int = shuffle.randi_range(0, i)
		var t: float = us[i]
		us[i] = us[j]
		us[j] = t
	for i in fixed.size():
		f._fixed_u[fixed[i][1]] = us[i]
	for i in fixed.size():
		var rng := f._rng(Layer.FIXED, i, 0)
		if library.has(fixed[i][0]):
			f._place(fixed[i][0], fixed[i][1], 1.0, rng, true)
	return f._out


## Глибина точки в лісі (тайли): усередині — до найближчої клітинки без лісу, назовні — мінус.
static func depth(cells: Dictionary, p: Vector2) -> float:
	var c := Vector2i(floori(p.x + 0.5), floori(p.y + 0.5))
	var inside: bool = cells.has(c)
	var best: float = 99.0
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var n := c + Vector2i(dx, dy)
			if cells.has(n) == inside:
				continue
			var lo := Vector2(n) - Vector2(0.5, 0.5)
			best = minf(best, p.distance_to(p.clamp(lo, lo + Vector2.ONE)))
	return best if inside else -best


## Відстань від точки до найближчої проламаної клітинки (тайли), 99 — немає поруч.
static func broken_distance(broken: Dictionary, p: Vector2) -> float:
	var best: float = 99.0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c := Vector2i(floori(p.x + 0.5) + dx, floori(p.y + 0.5) + dy)
			if broken.has(c):
				var lo := Vector2(c) - Vector2(0.5, 0.5)
				best = minf(best, p.distance_to(p.clamp(lo, lo + Vector2.ONE)))
	return best


func _rng(layer: int, x: int, y: int, z: int = 0) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([_seed, layer, x, y, z])
	return r


func _init_noise() -> void:
	var noises: Array[FastNoiseLite] = [_noise, _stand, _tone, _turn]
	for i in noises.size():
		noises[i].seed = _seed + i
	_noise.frequency = 1.0 / 1.5
	_stand.frequency = STAND_FREQ
	_tone.frequency = TONE_FREQ
	_turn.frequency = TURN_FREQ
	# Квантилі шуму осені й насаджень по лісових клітинках (4 × 4 точки на клітинку).
	var v: Array[float] = []
	var st: Array[float] = []
	for c: Vector2i in _cells:
		for k in 16:
			var q := Vector2(c.x - 0.375 + 0.25 * (k % 4), c.y - 0.375 + 0.25 * floorf(k / 4.0))
			v.append(_turn.get_noise_2d(q.x, q.y))
			st.append(_stand.get_noise_2d(q.x, q.y))
	v.sort()
	st.sort()
	_stand_sorted = PackedFloat32Array(st)
	if not v.is_empty():
		_turn_hi = v[clampi(int(v.size() * (1.0 - TURN_ORANGE_SHARE)), 0, v.size() - 1)]
		_turn_lo = v[clampi(int(v.size() * TURN_GREEN_SHARE), 0, v.size() - 1)]


func _area() -> Rect2i:
	if _limit.has_area():
		return _limit
	var lo := Vector2i(1 << 20, 1 << 20)
	var hi := -lo
	for c: Vector2i in _cells:
		lo = lo.min(c)
		hi = hi.max(c)
	return Rect2i(lo - Vector2i(2, 2), hi - lo + Vector2i(5, 5))


func _scatter() -> void:
	if _cells.is_empty():
		return
	var late: bool = _season == "late"
	var canopy := func(d: float) -> bool: return d > CANOPY_FROM
	var edge := func(d: float) -> bool: return d > EDGE_FROM and d <= EDGE_TO
	var shrub := func(d: float) -> bool: return d > 0.0 and d <= SHRUB_BAND
	var under: Dictionary = LATE_UNDER if late else {"Shrub": 1.0}
	var edge_species := func(p: Vector2) -> Dictionary: return LATE_EDGE if late else WOODS[_wood_at.call(p)]["edge"]
	# Узлісся реєструється раніше за намет: дерева намету тримають відстань і від дерев узлісся.
	_register(Layer.EDGE, EDGE_DENSITY * OVERSAMPLE, edge, edge_species, EDGE_SCALE, true)
	_layer(Layer.CANOPY, CANOPY_GRID * OVERSAMPLE, canopy, func(p: Vector2) -> Dictionary: return LATE_CANOPY if late else WOODS[_wood_at.call(p)]["canopy"],
			CANOPY_SCALE, true, func(p: Vector2) -> float: return LATE_DENSITY if late else float(WOODS[_wood_at.call(p)]["density"]))
	_layer(Layer.EDGE, EDGE_DENSITY * OVERSAMPLE, edge, edge_species, EDGE_SCALE, true)
	_fallback()
	# Пам'ять розріджування потрібна лише намету й узліссю: на карті 100×100 вона тримала б сотні тисяч записів.
	_cand.clear()
	_conf.clear()
	_minimum.clear()
	_kept.clear()
	_layer(Layer.BELT, SHRUB_DENSITY, shrub, func(p: Vector2) -> Dictionary: return LATE_UNDER if late else WOODS[_wood_at.call(p)]["belt"], SHRUB_H, false)
	if _prefixes.has("Log"):
		_layer(Layer.LOGS, LOG_DENSITY, func(d: float) -> bool: return d > 0.3, func(_p: Vector2) -> Dictionary: return {"Log": 1.0}, Vector2.ONE, true)
	_layer(Layer.UNDER, UNDERSTORY_DENSITY, func(d: float) -> bool: return d > SHRUB_BAND, func(_p: Vector2) -> Dictionary: return under, UNDERSTORY_H, false)
	if late:
		_layer(Layer.FLOOR, LATE_FLOOR_DENSITY, func(d: float) -> bool: return d > 0.1,
				func(_p: Vector2) -> Dictionary: return LATE_FLOOR, LATE_FLOOR_H, false)
	# Підлісок обабіч просіки, темний: заповнює поле між просікою й кронами, щоб пролам
	# лишався смугою, а не галявиною.
	_layer(Layer.LANE, LANE_SHRUBS, func(d: float) -> bool: return d > 0.0, func(_p: Vector2) -> Dictionary: return under, SHRUB_H, false,
			func(p: Vector2) -> float:
				var bd: float = broken_distance(_broken, p)
				return LANE_SHRUBS if bd > 0.3 and bd < 1.2 else 0.0)
	_hedges()
	_broken_cells()


## Сітка з кроком 1/√густини, прив'язана до початку координат карти (не до краю лісу): точка
## (ix, iy) і її зерно не залежать від того, які ще клітинки є лісом.
## `sizes` — масштаб меша (by_scale) або висота в метрах.
func _layer(layer: int, density: float, band: Callable, species_at: Callable, sizes: Vector2, by_scale: bool, density_at: Callable = Callable()) -> void:
	_register(layer, density, band, species_at, sizes, by_scale, density_at)
	var step: float = _spec[layer]["step"]
	var area: Rect2i = _area()
	var spaced: bool = layer in SPACED
	for iy in range(floori(area.position.y / step), ceili(area.end.y / step)):
		for ix in range(floori(area.position.x / step), ceili(area.end.x / step)):
			var key := Vector3i(layer, ix, iy)
			var c: Dictionary = _candidate(key)
			if c.is_empty() or (spaced and not _is_kept(key)):
				continue
			_place(c["name"], c["p"], c["s"], _resume(c), false, spaced)


func _register(layer: int, density: float, band: Callable, species_at: Callable, sizes: Vector2, by_scale: bool, density_at: Callable = Callable()) -> void:
	_spec[layer] = {"step": 1.0 / sqrt(density), "band": band, "species_at": species_at, "sizes": sizes, "by_scale": by_scale, "density_at": density_at, "density": density}


## Точка сітки шару: місце, вид і масштаб, або {} — тут нічого не росте. Залежить лише від зерна точки й
## даних карти (клітинки, склад лісу, поставлені вручну), не від проломів і не від ділянки плану: так
## розріджування сусідів дає той самий ліс і в плані ділянки, і в плані цілого.
func _candidate(key: Vector3i) -> Dictionary:
	if _cand.has(key):
		return _cand[key]
	var spaced: bool = key.x in SPACED
	var sp: Dictionary = _spec[key.x]
	var step: float = sp["step"]
	var rng := _rng(key.x, key.y, key.z)
	var p := Vector2(key.y * step, key.z * step) + Vector2(rng.randf_range(-JITTER, JITTER), rng.randf_range(-JITTER, JITTER)) * step
	var out: Dictionary = {}
	# Дерево з відстанню стоїть лише на клітинці лісу (як у _place): поза нею глибину й вид не рахуємо.
	if spaced and not _cells.has(Vector2i(roundi(p.x), roundi(p.y))):
		_cand[key] = out
		return out
	var d: float = depth(_cells, p) + _noise.get_noise_2d(p.x, p.y) * EDGE_NOISE
	var density_at: Callable = sp["density_at"]
	var keep: bool = density_at.is_null() or rng.randf() < float(density_at.call(p)) / (float(sp["density"]) / (OVERSAMPLE if key.x in SPACED else 1.0))
	if (sp["band"] as Callable).call(d) and keep:
		var k: String = _pick((sp["species_at"] as Callable).call(p), p, rng)
		if not k.is_empty():
			var name: String = _form(k, rng, key.x in SPACED)
			var sizes: Vector2 = sp["sizes"]
			var v: float = rng.randf_range(sizes.x, sizes.y)
			var s: float = v if sp["by_scale"] else v / TILE_M / float(_lib[name]["h"])
			# Не сам генератор, а його стан: _place продовжує ту саму послідовність (_resume).
			out = {"name": name, "p": p, "s": s, "seed": rng.seed, "state": rng.state, "space": spacing_of(name), "mark": hash([_seed, key, 77])}
			if spaced and _near_fixed(p, out["space"]):
				out = {}
	# Пам'ятаємо лише шари з відстанню: розріджування питає ті самі точки багато разів, решту — по разу.
	if spaced:
		_cand[key] = out
	return out


func _resume(c: Dictionary) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = c["seed"]
	r.state = c["state"]
	return r


## Клітинка лісу, яку не проламано, лишається лісом на око (§8): без жодного дерева — бо його витіснила
## відстань, а сусіда — просіка, — вона читалась би галявиною. Тоді в ній стає одне дерево там, де
## найдалі від просіки й сусідніх дерев, і не більше, ніж вміщається до просіки. Рішення залежить лише від
## самої клітинки й сусідів, тож план ділянки й план цілого дають те саме.
func _fallback() -> void:
	for c: Vector2i in _cells:
		if (_limit.has_area() and not _limit.has_point(c)) or _broken.has(c) or _crowned.has(c) or _has_crown(c):
			continue
		var best := Vector2(c)
		var score: float = -1.0
		for k in 9:
			var q := Vector2(c) + Vector2(k % 3 - 1, k / 3 - 1) * 0.3
			var v: float = minf(broken_distance(_broken, q), _clearance(q))
			if v > score + 1e-6:
				score = v
				best = q
		var rng := _rng(Layer.FALLBACK, c.x, c.y)
		var d: float = depth(_cells, best)
		var at: Dictionary = (_spec[Layer.EDGE if d <= EDGE_TO else Layer.CANOPY]["species_at"] as Callable).call(best)
		var k: String = _pick(at, best, rng)
		if k.is_empty():
			continue
		var name: String = _form(k, rng, true)
		var s: float = rng.randf_range(CANOPY_SCALE.x, CANOPY_SCALE.y)
		var bd: float = broken_distance(_broken, best)
		var f: Vector3 = _fit(name, best, s, bd)
		if f.z > bd:
			# Менше дерево, а не жодного: крона стає впритул до просіки, але не над нею.
			s *= (bd - 0.26) / (f.z - 0.25)
			f = _fit(name, best, s, bd)
		_emit(name, best, f.x, f.y, f.z, rng, false, true)
		_out.back()["fallback"] = true


## Чи стоїть у клітинці дерево намету чи узлісся (або поставлене вручну): те саме рішення, що й _place,
## але з кандидатів, а не з уже поставленого — дерево з-поза ділянки плану теж рахується.
func _has_crown(c: Vector2i) -> bool:
	for f: Array in _fixed:
		if _lib.has(f[0]) and Vector2i(roundi(f[1].x), roundi(f[1].y)) == c:
			return true
	for layer: int in SPACED:
		var step: float = _spec[layer]["step"]
		for iy in range(floori((c.y - 0.5) / step - JITTER) - 1, ceili((c.y + 0.5) / step + JITTER) + 2):
			for ix in range(floori((c.x - 0.5) / step - JITTER) - 1, ceili((c.x + 0.5) / step + JITTER) + 2):
				var key := Vector3i(layer, ix, iy)
				var a: Dictionary = _candidate(key)
				if a.is_empty() or Vector2i(roundi(a["p"].x), roundi(a["p"].y)) != c or not _is_kept(key):
					continue
				var bd: float = broken_distance(_broken, a["p"])
				var gap: float = bd - _fit(a["name"], a["p"], a["s"], bd).z
				if gap >= 0.0 and _resume(a).randf() <= smoothstep(0.0, LANE_THIN, gap):
					return true
	return false


## Відстань від точки до найближчого дерева, що лишилось після розріджування (до 1 тайла).
func _clearance(q: Vector2) -> float:
	var best: float = 1.0
	for layer: int in SPACED:
		var step: float = _spec[layer]["step"]
		for iy in range(floori((q.y - 1.0) / step - JITTER), ceili((q.y + 1.0) / step + JITTER) + 1):
			for ix in range(floori((q.x - 1.0) / step - JITTER), ceili((q.x + 1.0) / step + JITTER) + 1):
				var key := Vector3i(layer, ix, iy)
				var a: Dictionary = _candidate(key)
				if not a.is_empty() and _is_kept(key):
					best = minf(best, q.distance_to(a["p"]))
	return best


## Форма виду `k` (префікс чи ім'я вузла). Дерево намету чи узлісся пізньої осені з листям — з частиною LATE_LEAFY.
func _form(k: String, rng: RandomNumberGenerator, tree: bool) -> String:
	if _lib.has(k):
		return k
	var forms: Array = _prefixes[k]
	if tree and _season == "late" and _lib.has(k + "_R"):
		var bare: Array = forms.filter(func(n: String) -> bool: return not n.ends_with("_R"))
		if rng.randf() < LATE_LEAFY or bare.is_empty():
			return k + "_R"
		return bare[rng.randi() % bare.size()]
	return forms[rng.randi() % forms.size()]


func _near_fixed(p: Vector2, space: float) -> bool:
	for f: Array in _fixed:
		if _lib.has(f[0]) and p.distance_to(f[1]) < maxf(space, spacing_of(f[0])):
			return true
	return false


## Сусіди точки `key` з усіх шарів із відстанню, ближчі за більшу з двох відстаней порід.
func _conflicts(key: Vector3i) -> Array[Vector3i]:
	if _conf.has(key):
		return _conf[key]
	var a: Dictionary = _candidate(key)
	var p: Vector2 = a["p"]
	var reach: float = maxf(SPACING_BROADLEAF, SPACING_CONIFER)
	var out: Array[Vector3i] = []
	for layer: int in SPACED:
		if not _spec.has(layer):
			continue
		var step: float = _spec[layer]["step"]
		for iy in range(floori((p.y - reach) / step - JITTER), ceili((p.y + reach) / step + JITTER) + 1):
			for ix in range(floori((p.x - reach) / step - JITTER), ceili((p.x + reach) / step + JITTER) + 1):
				var k := Vector3i(layer, ix, iy)
				if k == key:
					continue
				var b: Dictionary = _candidate(k)
				if not b.is_empty() and p.distance_to(b["p"]) < maxf(a["space"], b["space"]):
					out.append(k)
	_conf[key] = out
	return out


## Чи `b` раніше за `a` у черзі розріджування (менша мітка, нічия — за ключем).
func _before(b: Vector3i, a: Vector3i) -> bool:
	var mb: int = _cand[b]["mark"]
	var ma: int = _cand[a]["mark"]
	return mb < ma or (mb == ma and (b.x < a.x or (b.x == a.x and (b.y < a.y or (b.y == a.y and b.z < a.z)))))


## Жоден конфліктний сусід не стоїть раніше в черзі.
func _is_minimum(key: Vector3i) -> bool:
	if not _minimum.has(key):
		var ok: bool = true
		for b: Vector3i in _conflicts(key):
			if _before(b, key):
				ok = false
				break
		_minimum[key] = ok
	return _minimum[key]


## Розріджування на три кроки, без послідовного кидання точок: точка лишається, якщо кожного раніших за неї
## конфліктних сусідів уже витіснив локальний мінімум. Це гарантує відстань: якби лишились обидві A і B (B
## раніше), то B витіснив би мінімум C, а C, раніший за B, не дає лишитися й B. Залежить лише від сусідів до
## двох відстаней — пролам і ділянка плану її не міняють.
func _is_kept(key: Vector3i) -> bool:
	if not _kept.has(key):
		var ok: bool = true
		for b: Vector3i in _conflicts(key):
			if not _before(b, key):
				continue
			var gone: bool = false
			for c: Vector3i in _conflicts(b):
				if _before(c, b) and _is_minimum(c):
					gone = true
					break
			if not gone:
				ok = false
				break
		_kept[key] = ok
	return _kept[key]


## Відстань між стовбурами для породи вузла (тайли).
static func spacing_of(node: String) -> float:
	return SPACING_CONIFER if node.get_slice("_", 0) in CONIFERS else SPACING_BROADLEAF


## Вид за шумом насаджень: сусідні дерева здебільшого одного виду. Шум береться як квантиль
## по лісу карти: значення шуму скупчені посередині, і без цього види з кінця списку (берези й
## дуби) майже не траплялись — частки видів не відповідали вагам.
func _pick(weights: Dictionary, p: Vector2, rng: RandomNumberGenerator) -> String:
	var q: float = float(_stand_sorted.bsearch(_stand.get_noise_2d(p.x, p.y))) / maxf(_stand_sorted.size(), 1.0)
	var r: float = clampf(q + rng.randf_range(-0.08, 0.08), 0.0, 1.0)
	var acc: float = 0.0
	var total: float = 0.0
	for k: String in weights:
		total += weights[k]
	for k: String in weights:
		acc += weights[k] / total
		if r <= acc and (_prefixes.has(k) or _lib.has(k)):
			return k
	for k: String in weights:
		if _prefixes.has(k) or _lib.has(k):
			return k
	return ""


## Масштаб s (по висоті); дерева ширші за свою висоту в WIDE разів, щоб ліс зімкнувся.
## Крона не нависає над проламом.
func _place(name: String, p: Vector2, s: float, rng: RandomNumberGenerator, fixed: bool = false, tree: bool = false) -> void:
	# Ліс стоїть лише на клітинках лісу: край рваний (шум глибини), але не заходить у поле, де
	# дерево стояло б на чужій клітинці й плутало б, де ліс за правилами.
	if not fixed and not _cells.has(Vector2i(roundi(p.x), roundi(p.y))):
		return
	var bd: float = broken_distance(_broken, p)
	var f: Vector3 = _fit(name, p, s, bd)
	# Нічого в коридорі просіки; далі дерева рідшають поступово, а не обриваються по межі клітинки.
	var gap: float = bd - f.z
	if gap < 0.0 or rng.randf() > smoothstep(0.0, LANE_THIN, gap):
		return
	_emit(name, p, f.x, f.y, f.z, rng, fixed, tree)


## Масштаб по висоті, ширина й радіус крони вузла в точці з відстанню `bd` до просіки.
func _fit(name: String, p: Vector2, s: float, bd: float) -> Vector3:
	var species: String = name.get_slice("_", 0)
	var w: float = 1.0
	if bd < LANE_NEAR:
		s *= LANE_SCALE
	elif species == "Spruce" and _season == "late":
		w = LATE_SPRUCE_W
	elif species in ["Pine", "Spruce", "Birch", "Oak", "Hero"]:
		w = WIDE
	elif species == "Shrub":
		w = 1.3
	# AABB меша — центри карток; пучки виходять за нього ще на ~1,2 м угору й до 2 м убік.
	return Vector3(s, w, float(_lib[name]["half"]) * s * w + 0.25)


func _emit(name: String, p: Vector2, s: float, w: float, r: float, rng: RandomNumberGenerator, fixed: bool, tree: bool) -> void:
	var species: String = name.get_slice("_", 0)
	var bd: float = broken_distance(_broken, p)
	if tree or fixed:
		_crowned[Vector2i(roundi(p.x), roundi(p.y))] = true
	var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * w, s, s * w)), Vector3(p.x, 0.0, p.y))
	var tone: float = 1.0 + TONE_VAR * _tone.get_noise_2d(p.x, p.y)
	# Кожне дерево трохи світліше чи темніше й тепліше чи холодніше за сусіда: інакше крони зливаються в одну
	# масу, а не читаються окремими деревами. Хеш позиції, а не rng: план розсадки від цього не міняється.
	var h: float = fposmod(sin(p.x * 12.9898 + p.y * 78.233) * 43758.5453, 1.0)
	var k: float = fposmod(h * 7.31, 1.0)
	tone *= 1.0 + TREE_GAIN * (2.0 * h - 1.0)
	var warm: float = TREE_WARM * (2.0 * k - 1.0)
	var rgb := Color(tone * (1.0 + warm), tone, tone * (1.0 - warm))
	if _season == "late" and species in ["Shrub", "Hedge"]:
		rgb *= LATE_BARE_TONE
	elif _season == "late" and species in ["Birch", "Oak"] and not name.ends_with("_R"):
		rgb *= LATE_BARE_CROWN
	if _season == "late" and species == "Log":
		rgb = Color(rgb.r * LATE_LOG_WARM.r, rgb.g, rgb.b * LATE_LOG_WARM.b) * LATE_LOG_TONE
	if species == "Shrub" and bd < 1.2:
		rgb *= 0.7  # темний підлісок біля просіки: світлі кущі читались мазками фарби
	if _season == "late" and species == "Spruce":
		rgb *= LATE_SPRUCE  # похмуре світло: ялини темніші й холодніші
	if _season == "summer" and SUMMER_TONE.has(species):
		rgb *= SUMMER_TONE[species]
	var turn: String = ""
	if _season == "late" and (tree or fixed) and (name.ends_with("_R") or species == "Hero"):
		# Окремий хеш, не той, що в яскравості: тон і яскравість не йдуть разом.
		var u: float = fposmod(sin(p.x * 39.346 + p.y * 11.135) * 24634.6345, 1.0)
		var acc: float = 0.0
		for tint: String in LATE_TINTS:
			acc += float(LATE_TINTS[tint]["share"])
			if u < acc or tint == LATE_TINTS.keys().back():
				turn = tint
				rgb *= late_tint(tint)
				break
	if _season == "early" and species in AUTUMN_SPECIES:
		turn = _turn_of(species, p)
		if turn == "orange":
			rgb *= TURN_ORANGE
		elif turn == "green":
			rgb *= TURN_GREEN
	_out.append({"node": name, "xf": xf, "pos": p, "r": r, "rgb": rgb, "turn": turn, "ground": false, "tree": tree or fixed})


## Множник тону крони пізньої осені `tint` (ключ LATE_TINTS).
static func late_tint(tint: String) -> Color:
	var t: Dictionary = LATE_TINTS[tint]
	var c: Color = Color.WHITE.lerp(t["rgb"], LATE_TINT_MIX) * float(t["gain"])
	return Color(c.r, c.g, c.b)


func _turn_of(species: String, p: Vector2) -> String:
	if _fixed_u.has(p):
		var u: float = _fixed_u[p]
		return "orange" if u < TURN_ORANGE_SHARE else ("green" if u >= 1.0 - TURN_GREEN_SHARE else "")
	var t: float = _turn.get_noise_2d(p.x, p.y)
	return "orange" if t > _turn_hi else ("green" if t < _turn_lo else "")


func _add(name: String, xf: Transform3D, p: Vector2, r: float, rgb: Color = Color.WHITE) -> void:
	if _lib.has(name) and _cells.has(Vector2i(roundi(p.x), roundi(p.y))):
		_out.append({"node": name, "xf": xf, "pos": p, "r": r, "rgb": rgb, "turn": "", "ground": false})


## Узлісся: на кожну сторону лісової клітинки, що дивиться в поле, — шматок смуги.
func _hedges() -> void:
	var area: Rect2i = _area()
	for c: Vector2i in _cells:
		if _broken.has(c) or not area.has_point(c):
			continue
		var open: Array[Vector2i] = []
		for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not _cells.has(c + dir):
				open.append(dir)
		var corner: bool = open.size() >= 2
		for dir: Vector2i in open:
			var rng := _rng(Layer.HEDGE, c.x, c.y, dir.x * 3 + dir.y)
			if corner and rng.randf() < 0.15:
				continue  # опуклий кут заокруглюється
			var base: Vector2 = Vector2(c) + Vector2(dir) * 0.5
			# Не менше 0,15: смуга (і її зсув біля виходу просіки) лишається у своїй клітинці лісу.
			var inset: float = maxf(0.15, HEDGE_INSET + _noise.get_noise_2d(base.x * 3.1, base.y * 3.1) * HEDGE_WANDER)
			var p: Vector2 = Vector2(c) + Vector2(dir) * (0.5 - inset)
			var share: float = WOODS[_wood_at.call(p)]["hedge_evergreen"]
			if _season == "late":
				share = maxf(share, LATE_HEDGE_EVERGREEN)  # голі кущі пізньої осені нічого не ховають
			var name: String = "Hedge_Spruce" if rng.randf() < share else "Hedge_Shrub"
			var yaw: float = (PI / 2.0 if dir.x != 0 else 0.0) + deg_to_rad(rng.randf_range(-10.0, 10.0))
			# Біля входу просіки з поля смуга розвернута назовні й зсунута від просіки: вхід
			# розірваний і розкиданий, а не охайний отвір.
			for q: Vector2i in [Vector2i(dir.y, dir.x), Vector2i(-dir.y, -dir.x)]:
				if _broken.has(c + q) and not _cells.has(c + q + dir):
					p -= Vector2(q) * 0.15
					p += Vector2(dir) * 0.1
					yaw += deg_to_rad(rng.randf_range(15.0, 25.0)) * (1.0 if rng.randf() < 0.5 else -1.0)
			var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(rng.randf_range(0.9, 1.15), rng.randf_range(0.85, 1.15), 1.0))
			var tone: Color = Color.WHITE * LATE_BARE_TONE if _season == "late" else Color.WHITE
			tone.a = 1.0
			_add(name, Transform3D(basis, Vector3(p.x, 0.0, p.y)), p, 0.45, tone)


## Напрям проламу в клітинці: уздовж сусідньої проламаної клітинки.
func _lane_yaw(c: Vector2i, rng: RandomNumberGenerator) -> float:
	if _broken.has(c + Vector2i(1, 0)) or _broken.has(c - Vector2i(1, 0)):
		return 0.0
	if _broken.has(c + Vector2i(0, 1)) or _broken.has(c - Vector2i(0, 1)):
		return PI / 2.0
	return rng.randf() * PI


## Проламана клітинка: розрита земля (`Soil_Lane`), гілля, 2–3 стовбури уздовж проламу по краях.
func _broken_cells() -> void:
	var area: Rect2i = _area()
	for c: Vector2i in _broken:
		if not _cells.has(c) or not area.has_point(c):
			continue
		var rng := _rng(Layer.BROKEN, c.x, c.y)
		var yaw: float = _lane_yaw(c, rng)
		var jit: float = deg_to_rad(rng.randf_range(-8.0, 8.0))
		var off := Vector3(rng.randf_range(-0.08, 0.08), 0.0, rng.randf_range(-0.08, 0.08))
		_out.append({"node": "Soil_Lane", "xf": Transform3D(Basis(Vector3.UP, yaw + jit), Vector3(c.x, 0.0, c.y) + off),
				"pos": Vector2(c), "r": 0.5, "rgb": Color.WHITE, "turn": "", "ground": true})
		_add("Litter_A", Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(c.x, 0.0, c.y)), Vector2(c), 0.5)
		var along := Vector2(cos(yaw), -sin(yaw))
		var across := Vector2(-along.y, along.x)
		_lane_damage(c, along, across, rng)
		# Один-два повалені стовбури вздовж просіки, по різних її боках.
		for k in rng.randi_range(1, 2):
			var p := Vector2(c) + across * (1.0 if k % 2 == 0 else -1.0) * rng.randf_range(0.2, 0.35) + along * rng.randf_range(-0.2, 0.2)
			_pressed_log(p, yaw + deg_to_rad(rng.randf_range(-15.0, 15.0)), rng)


## Межа просіки рвана, а не по лінії клітинки: по боках — гілля на 0,3–0,5 тайла за краєм під
## стоячими деревами. Нічого стоячого чи прим'ятого, що стирчить, усередині просіки: прим'ятий
## кущ з камери читався кущем, що стоїть. Там, де просіка виходить у поле, — гілля врозкид біля
## виходу (ще в лісовій клітинці): вхід розірваний, а не двері.
func _lane_damage(c: Vector2i, along: Vector2, across: Vector2, rng: RandomNumberGenerator) -> void:
	for side: float in [1.0, -1.0]:
		var n := Vector2i(roundi(c.x + across.x * side), roundi(c.y + across.y * side))
		if _broken.has(n) or not _cells.has(n):
			continue
		var lp: Vector2 = Vector2(c) + across * side * rng.randf_range(0.8, 1.0) + along * rng.randf_range(-0.3, 0.3)
		_add("Litter_A", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(0.55, 1.0, 0.55)), Vector3(lp.x, 0.0, lp.y)), lp, 0.3)
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if _cells.has(c + dir):
			continue
		for k in 2:
			var p: Vector2 = Vector2(c) + Vector2(dir) * rng.randf_range(0.3, 0.45) + across * rng.randf_range(-0.45, 0.45)
			_add("Litter_A", Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(0.6, 1.0, 0.6)), Vector3(p.x, 0.0, p.y)), p, 0.3)


## Повалений стовбур на просіці: 1,5–2,5 клітинки завдовжки (Log_B — 4,5 м уздовж x), товщий у
## 1,3 раза (тонкий з камери читався жердиною), втиснутий у глину на ~10 см. Шейдер крони темнить
## кору стоячих стовбурів (bark_dark 0,45: вони в тіні крони), а цей лежить на відкритій просіці,
## тож тон `LOG_TONE` повертає йому сіро-бурий колір кори, а не чорний і не світлий.
func _pressed_log(p: Vector2, yaw: float, rng: RandomNumberGenerator) -> void:
	var b := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(rng.randf_range(2.7, 4.4), 1.3, 1.3))
	_add("Log_B", Transform3D(b, Vector3(p.x, -0.012, p.y)), p, 0.3, LOG_TONE.get(_season, Color.WHITE))
