class_name UnitSilhouettes
extends RefCounted
## Тимчасові примітиви-заступники до асетів Фази 5.2: мінімум, що відрізняє 12 типів
## з фіксованого ізо-ракурсу. Ціна — кількість мешів (§8: <= 4 на юніт). Перед — -Z.

## Єдиний колір тіла для всіх власників: сторону показує смуга HP, не фарба юніта.
const BODY_COLOR := Color("4f5240")
const _BARREL_COLOR := Color("2e2b27")  # нейтральний метал
const _STRIPE_COLOR := Color("d9b23a")

## hull — розмір корпусу (1 тайл = 8 м, тож 3,6 м = 0,45); barrel — довжина ствола від центру
## корпусу/башти вперед (0 — без); extras — деталі. Ствол може виступати за корпус: у танка він
## 3,5–7 м від центру тайла. Висота танка = корпус + башта (TURRET_HEIGHT = 0,8 м). `roof_gun` —
## гармата чи кулемет на даху колісної машини: вісь ствола на висоті башти, а коробки-башти немає,
## бо модель тримає ствол у межах корпусу; корінь полум'я на уламках стоїть на висоті башти, як у
## башти. `flame` (лише гармати): два корені полум'я уламка — точки на металі моделі в системі юніта
## (формула з корпусу потрапила б у порожнечу між циліндром і колесом). `crew` (лише гармати): де
## стоять двоє розрахунків у системі юніта — (x, z) і поворот у градусах; ноги на землі, 1,8 м, без
## масштабування. Вони не входять до корпусу: уламки, тінь і дуло рахуються без них. `crew_travel`
## (лише гармати): те саме для похідного положення (станини зведені, на мосту): біля лафета, збоку
## від ствола, не ближче 0,4 м від моделі, і так, щоб камера бачила обох (свій рядок на гармату:
## ширша гаубиця ховає за лафетом бійця, якого видно біля польової; в одних гармат боєць стоїть
## перед лафетом, в інших — позаду). Між поручнями — лише поперек настилу: вздовж нього тайл не
## обмежений поручнями. `body_spots` (лише гармати): місця тіл розрахунку, коли гармату знищено, у
## системі гармати — (x, z) і курс у градусах; `body_legal` — для кожного з восьми напрямів гармати
## маска тих, що дозволені: поза уламком, яким його малюють, у тайлі й на виду з камери. Маску
## складає tools/crew_body_table.gd; тест порівнює її з перерахунком.
const _SPECS: Array[Dictionary] = [
	{"hull": Vector3(0.40, 0.05, 0.40), "barrel": 0.0, "extras": [&"figures"]},  # 0 стрілецький загін
	{"hull": Vector3(0.40, 0.05, 0.40), "barrel": 0.0, "extras": [&"figures", &"drone_rack"]},  # 1 штурмовий
	{"hull": Vector3(0.3375, 0.30, 0.825), "barrel": 0.33, "wheel": 0.0828, "extras": [&"wheels", &"roof_gun"]},  # 2 бронеавто 2,7×2,4×6,6 м
	{"hull": Vector3(0.3375, 0.325, 0.95), "barrel": 0.10, "wheel": 0.0796, "extras": [&"wheels", &"roof_gun"]},  # 3 транспортер 2,7×2,6×7,6 м
	{"hull": Vector3(0.275, 0.25, 0.6125), "barrel": 0.15, "wheel": 0.0606, "extras": [&"wheels", &"roof_gun"]},  # 4 розвідувальне 2,2×2,0×4,9 м
	{"hull": Vector3(0.43, 0.20, 0.84), "barrel": 0.625, "wheel": 0.036, "extras": [&"turret"]},  # 5 середній танк 3,4×2,4×6,7 м
	{"hull": Vector3(0.4375, 0.1875, 0.9375), "barrel": 0.86, "wheel": 0.045, "extras": [&"turret"]},  # 6 винищувач танків 3,5×2,3×7,5 м
	{"hull": Vector3(0.3675, 0.1875, 0.70), "barrel": 0.46, "wheel": 0.034, "extras": [&"turret"]},  # 7 легкий танк 2,9×2,3×5,6 м
	{"hull": Vector3(0.475, 0.25, 0.90), "barrel": 0.75, "wheel": 0.039, "extras": [&"turret"]},  # 8 важкий танк 3,8×2,8×(корпус 7,2) м
	{"hull": Vector3(0.27, 0.28, 0.34), "barrel": 0.36, "wheel": 0.067, "bore": 0.317, "flame": [Vector3(0.0, 0.27, -0.08), Vector3(0.0, 0.24, 0.02)], "extras": [&"trail"], "crew": [Vector3(0.02, 0.27, 0.0), Vector3(0.0, 0.42, 0.0)], "crew_travel": [Vector3(0.0, -0.28, 0.0), Vector3(0.12, -0.28, 0.0)], "body_spots": [Vector3(-0.36, 0.08, 0.0), Vector3(-0.32, -0.08, 135.0), Vector3(-0.2, -0.32, 135.0), Vector3(-0.08, -0.36, 0.0), Vector3(0.2, -0.32, 135.0), Vector3(0.24, -0.28, 45.0), Vector3(0.36, -0.08, 90.0), Vector3(0.36, 0.0, 0.0), Vector3(-0.28, -0.2, 45.0), Vector3(0.36, -0.16, 135.0)], "body_legal": [755, 764, 1022, 895, 1023, 287, 463, 1015]},  # 9 польова гармата: лафет з колесами й щитом; ствол і станини за його межами
	{"hull": Vector3(0.305, 0.40, 0.52), "barrel": 0.73, "wheel": 0.075, "bore": 0.487, "flame": [Vector3(0.0, 0.37, -0.13), Vector3(0.0, 0.34, 0.02)], "extras": [&"trail"], "crew": [Vector3(-0.09, 0.33, 0.0), Vector3(0.13, 0.40, 0.0)], "crew_travel": [Vector3(-0.07, -0.44, 0.0), Vector3(0.10, -0.34, 0.0)], "body_spots": [Vector3(0.0, -0.36, 90.0), Vector3(0.2, -0.32, 135.0), Vector3(-0.16, -0.32, 135.0), Vector3(0.16, -0.32, 45.0), Vector3(-0.32, -0.2, 45.0), Vector3(0.36, -0.16, 135.0), Vector3(0.36, -0.04, 0.0), Vector3(-0.36, -0.16, 45.0), Vector3(-0.12, -0.36, 0.0), Vector3(0.28, -0.24, 45.0)], "body_legal": [619, 875, 891, 958, 413, 407, 469, 762]},  # 10 гаубиця: лафет з колесами; ствол і станини за його межами
	{"hull": Vector3(0.45, 0.22, 0.92), "barrel": 0.0, "wheel": 0.04, "extras": [&"stripe"]},  # 11 інженерна машина: корпус без плуга
]

## Башта: 0,8 м заввишки.
const TURRET_HEIGHT: float = 0.10

## Справжні моделі (docs/art-direction.md, «Unit models»): є файл — тіло з нього, нема — коробки.
## `_SPECS` лишаються метаданими для спалахів, уламків і плям тіні. `wheel` — радіус коліс моделі.
const MODEL_DIR: String = "res://assets/units/"
## Три набори техніки; набір 0 — моделі й `_SPECS` вище, набори 1 і 2 — у підкаталогах set1/, set2/.
const SET_COUNT: int = 3
## Виміри наборів: набір → {тип → рядок як у `_SPECS`}. Модель набору діє лише разом із рядком —
## без нього тип повністю береться з набору 0; тож рядок додають у тому самому коміті, що й GLB.
const _SET_SPECS: Dictionary = {
	1: {
		# відділення набору: ті самі мірки, що в набору 0, бо фігура — 1,8 м на будь-якому наборі;
		# рядок вмикає й моделі
		0: {"hull": Vector3(0.40, 0.05, 0.40), "barrel": 0.0, "extras": [&"figures"]},
		1: {"hull": Vector3(0.40, 0.05, 0.40), "barrel": 0.0, "extras": [&"figures", &"drone_rack"]},
		# важкий танк набору 1: корпус і висота осі ствола виміряні з моделі, дуло й колесо — як у _SPECS
		8: {"hull": Vector3(0.4793, 0.1903, 0.8877), "barrel": 0.75, "wheel": 0.039, "extras": [&"turret"]},
		# середній: корпус і висота осі ствола виміряні з моделі; дуло коротше за _SPECS, щоб відрізнятися від важкого
		5: {"hull": Vector3(0.4260, 0.1605, 0.7830), "barrel": 0.61, "wheel": 0.036, "extras": [&"turret"]},
		# винищувач: без башти, але extras як у _SPECS
		6: {"hull": Vector3(0.4299, 0.2238, 0.8971), "barrel": 0.86, "wheel": 0.045, "extras": [&"turret"]},
		# легкий: корпус вужчий за коробку, бо джерело довше за свою ширину; вісь ствола виміряна
		7: {"hull": Vector3(0.3390, 0.1705, 0.7020), "barrel": 0.46, "wheel": 0.034, "extras": [&"turret"]},
		# бронеавто, транспортер і розвідувальна машина набору 1: корпус виміряний з моделі, висота осі ствола — з осі гармати, колесо — радіус осей
		2: {"hull": Vector3(0.3273, 0.2519, 0.8280), "barrel": 0.30, "wheel": 0.0808, "extras": [&"wheels", &"roof_gun"]},
		3: {"hull": Vector3(0.3331, 0.3276, 0.9540), "barrel": 0.12, "wheel": 0.0753, "extras": [&"wheels", &"roof_gun"]},
		4: {"hull": Vector3(0.2385, 0.2163, 0.6180), "barrel": 0.12, "wheel": 0.0624, "extras": [&"wheels", &"roof_gun"]},
		9: {"hull": Vector3(0.2252, 0.34, 0.30), "barrel": 0.27, "wheel": 0.0677, "bore": 0.357, "flame": [Vector3(0.0, 0.32, -0.08), Vector3(0.0, 0.261, 0.04)], "extras": [&"trail"], "crew": [Vector3(0.02, 0.28, 0.0), Vector3(-0.26, 0.18, 0.0)], "crew_travel": [Vector3(-0.02, -0.26, 0.0), Vector3(0.12, -0.26, 0.0)], "body_spots": [Vector3(-0.2, -0.28, 135.0), Vector3(0.08, -0.36, 90.0), Vector3(0.24, -0.28, 45.0), Vector3(-0.12, -0.36, 0.0), Vector3(0.36, -0.04, 0.0), Vector3(0.32, -0.2, 135.0), Vector3(-0.28, -0.24, 45.0), Vector3(0.36, 0.04, 90.0), Vector3(-0.04, -0.36, 0.0), Vector3(-0.04, -0.28, 90.0)], "body_legal": [438, 895, 991, 1007, 959, 335, 987, 245]},  # 9 польова гармата набору 1: лафет з колесами; ствол, станини й ящики за його межами
		10: {"hull": Vector3(0.317, 0.39, 0.30), "barrel": 0.785, "wheel": 0.0813, "bore": 0.537, "flame": [Vector3(0.0, 0.374, -0.08), Vector3(0.0, 0.336, 0.04)], "extras": [&"trail"], "crew": [Vector3(-0.18, 0.44, 0.0), Vector3(-0.34, 0.2, 0.0)], "crew_travel": [Vector3(-0.04, -0.34, 0.0), Vector3(0.1, -0.28, 0.0)], "body_spots": [Vector3(-0.04, -0.36, 90.0), Vector3(0.04, -0.36, 90.0), Vector3(-0.36, -0.12, 45.0), Vector3(0.36, -0.08, 0.0), Vector3(-0.28, -0.16, 135.0), Vector3(-0.04, -0.28, 0.0), Vector3(-0.16, -0.36, 135.0), Vector3(0.32, -0.2, 45.0), Vector3(0.12, -0.32, 45.0)], "body_legal": [427, 491, 443, 471, 311, 375, 111, 220]},  # 10 гаубиця набору 1: лафет з колесами; ствол і станини за його межами
		11: {"hull": Vector3(0.44, 0.185, 0.89), "barrel": 0.0, "wheel": 0.0469, "flame": [Vector3(-0.08, 0.39, -0.1), Vector3(0.0, 0.228, 0.05)], "extras": [&"stripe"]},  # 11 інженерна машина набору 1: корпус без відвалу й стріли
	},
	2: {
		# відділення набору: ті самі мірки, що в набору 0, бо фігура — 1,8 м на будь-якому наборі;
		# рядок вмикає й моделі
		0: {"hull": Vector3(0.40, 0.05, 0.40), "barrel": 0.0, "extras": [&"figures"]},
		1: {"hull": Vector3(0.40, 0.05, 0.40), "barrel": 0.0, "extras": [&"figures", &"drone_rack"]},
		5: {"hull": Vector3(0.4083, 0.1487, 0.8040), "barrel": 0.625, "wheel": 0.036, "extras": [&"turret"]},  # середній (набір 2) 3,4×6,7 м
		6: {"hull": Vector3(0.4350, 0.2726, 0.9423), "barrel": 0.86, "wheel": 0.045, "extras": [&"turret"]},  # винищувач (набір 2) 3,5×7,6 м
		7: {"hull": Vector3(0.3585, 0.153, 0.705), "barrel": 0.46, "wheel": 0.034, "extras": [&"turret"]},  # легкий (набір 2) 2,9×5,6 м
		8: {"hull": Vector3(0.4712, 0.175, 0.9031), "barrel": 0.75, "wheel": 0.0391, "extras": [&"turret"]},  # важкий (набір 2) 3,8×7,2 м
		# бронеавто, транспортер і розвідувальна машина набору 2: так само виміряні з моделей
		2: {"hull": Vector3(0.3271, 0.2734, 0.8280), "barrel": 0.30, "wheel": 0.0833, "extras": [&"wheels", &"roof_gun"]},
		3: {"hull": Vector3(0.3348, 0.3633, 0.9450), "barrel": 0.12, "wheel": 0.0813, "extras": [&"wheels", &"roof_gun"]},
		4: {"hull": Vector3(0.2530, 0.2315, 0.6192), "barrel": 0.12, "wheel": 0.0642, "extras": [&"wheels", &"roof_gun"]},
		9: {"hull": Vector3(0.237, 0.29, 0.30), "barrel": 0.383, "wheel": 0.0632, "bore": 0.319, "flame": [Vector3(0.0, 0.275, -0.08), Vector3(0.0, 0.233, 0.04)], "extras": [&"trail"], "crew": [Vector3(0.02, 0.3, 0.0), Vector3(-0.22, 0.16, 0.0)], "crew_travel": [Vector3(0.18, 0.3, 0.0), Vector3(-0.18, 0.2, 0.0)], "body_spots": [Vector3(-0.08, -0.36, 90.0), Vector3(0.24, -0.28, 135.0), Vector3(-0.36, 0.08, 90.0), Vector3(0.36, -0.08, 0.0), Vector3(-0.36, 0.16, 45.0), Vector3(-0.36, -0.04, 90.0), Vector3(-0.2, -0.28, 135.0), Vector3(-0.32, -0.12, 135.0), Vector3(0.08, -0.36, 90.0), Vector3(0.32, -0.2, 135.0)], "body_legal": [830, 843, 1007, 1023, 1023, 215, 253, 766]},  # 9 польова гармата набору 2: лафет з колесами; ствол, станини й ящики за його межами
		10: {"hull": Vector3(0.348, 0.435, 0.30), "barrel": 0.59, "wheel": 0.067, "bore": 0.581, "flame": [Vector3(0.0, 0.425, -0.08), Vector3(0.0, 0.359, 0.04)], "extras": [&"trail"], "crew": [Vector3(-0.04, 0.36, 0.0), Vector3(-0.38, 0.14, 0.0)], "crew_travel": [Vector3(-0.04, -0.34, 0.0), Vector3(0.12, -0.26, 0.0)], "body_spots": [Vector3(0.03, -0.36, 90.0), Vector3(-0.03, -0.36, 90.0), Vector3(-0.36, 0.12, 90.0), Vector3(0.36, -0.06, 0.0), Vector3(-0.36, 0.06, 90.0), Vector3(-0.36, -0.06, 150.0), Vector3(-0.09, -0.33, 60.0), Vector3(-0.36, 0.0, 90.0), Vector3(0.33, 0.0, 0.0), Vector3(-0.36, 0.18, 60.0), Vector3(0.09, -0.33, 120.0), Vector3(-0.03, -0.3, 60.0), Vector3(0.36, 0.15, 60.0), Vector3(0.36, 0.09, 0.0), Vector3(0.36, 0.21, 0.0), Vector3(0.03, -0.3, 120.0), Vector3(-0.33, 0.24, 150.0), Vector3(0.36, -0.15, 150.0), Vector3(-0.36, 0.12, 150.0), Vector3(-0.36, -0.03, 150.0), Vector3(0.0, -0.36, 90.0), Vector3(-0.36, 0.12, 60.0)], "body_legal": [1172895, 1060171, 1075531, 1088759, 1148055, 3670049, 1075679, 135324]},  # 10 гаубиця набору 2: лафет з колесами; ствол і станини за його межами
		11: {"hull": Vector3(0.475, 0.225, 0.9475), "barrel": 0.0, "wheel": 0.0463, "flame": [Vector3(0.0, 0.322, -0.04), Vector3(0.0, 0.32, 0.08)], "extras": [&"stripe"]},  # 11 інженерна машина набору 2: корпус без плуга
	},
}
## Чинні рядки: таблиця вище, а тести підміняють їх через `use_set_specs()`.
static var _set_specs: Dictionary = _SET_SPECS.duplicate(true)
const MODEL_SLUGS: Array[String] = [
	"rifle_soldier", "assault_soldier", "armoured_car", "troop_carrier", "scout_car", "medium_tank",
	"tank_destroyer", "light_tank", "heavy_tank", "field_gun", "howitzer", "engineer_vehicle",
]
const _MODEL_SHADER: Shader = preload("res://game/battle/shaders/unit_model.gdshader")
const _FALLEN_SHADER: Shader = preload("res://game/battle/shaders/unit_fallen.gdshader")
## Меш моделі за (набір, тип) у системі юніта (null — файлу нема); у відділення — одна фігура.
static var _models: Dictionary = {}
## Тести підставляють меші самі: тоді типи поза словником — без моделі, диск не читається.
static var _models_pinned: bool = false
static var _model_materials: Dictionary = {}

static var _materials: Dictionary = {}
## Злитий меш тіла за типом і кольором власника: один меш на всі юніти того самого вигляду.
static var _merged_meshes: Dictionary = {}
static var _merged_material: StandardMaterial3D
static var _figure_mesh: BoxMesh
static var _figure_material: StandardMaterial3D

## Фігура відділення: 1,8 × 0,5 м (1 тайл = 8 м). Колір дає екземпляр MultiMesh — живі в
## кольорі власника, загиблі темні (L* 20–28), тож уся четвірка — один виклик малювання.
const FIGURE_SIZE: Vector3 = Vector3(0.0625, 0.225, 0.05)
const FALLEN_COLOR: Color = Color("3a342c")
## Квадрат зі стороною 0,2 (1,6 м), повернутий на 22,5°: кожна пара бійців лежить під 22,5° до будь-якого з
## восьми напрямів погляду камери на відділення, тож поперек погляду їх розділяє щонайменше 0,38 сторони.
## Рівний ромб по осях ставив двох одного за одним на кожному другому напрямі. Перші два — передні.
const _FIGURE_SLOTS: Array[Vector2] = [Vector2(-0.0541, -0.1306), Vector2(0.1306, -0.0541), Vector2(-0.1306, 0.0541), Vector2(0.0541, 0.1306)]
## Сталий поворот кожного місця, рад: четверо однаково повернутих бійців читаються як клони. Середнє
## близьке до нуля, тож відділення далі дивиться туди, куди його напрям.
const _FIGURE_YAW: Array[float] = [-0.24, 0.12, 0.3, -0.12]
## Куди лежить кожен загиблий (рад від напряму відділення): різні напрями читаються як «упали», а не «лягли строєм».
const _LIE_YAW: Array[float] = [0.35, -1.9, 2.6, -0.6]
## Тип, чия модель — простий боєць кожного відділення: у штурмовому без труби дрона стоїть він. Тіла
## лягають теж ним — трубу загиблий лишає.
const PLAIN_FIGURE: int = 0


## Кінчик ствола в локальних координатах юніта: звідси вилітає спалах.
static func muzzle(type_id: int, set_id: int = 0) -> Vector3:
	return Vector3(0.0, barrel_y(type_id, set_id), -float(spec(type_id, set_id).barrel))


## Висота осі ствола: у башті — посередині неї, у піднятого ствола — виміряна `bore` рядка, інакше — з корпусу.
static func barrel_y(type_id: int, set_id: int = 0) -> float:
	var s: Dictionary = spec(type_id, set_id)
	if s.has("bore"):
		# піднятий ствол: висота дульного зрізу виміряна з моделі, а не виведена з корпусу
		return float(s.bore)
	var h: float = (s.hull as Vector3).y
	var extras: Array = s.extras
	if extras.has(&"turret") or extras.has(&"roof_gun"):
		return h + TURRET_HEIGHT * 0.5
	return h * 0.5


## Рядок набору діє лише разом з його моделлю: без неї тип — це модель і рядок набору 0.
static func spec(type_id: int, set_id: int = 0) -> Dictionary:
	var resolved: int = _resolved_set(type_id, set_id)
	return _SPECS[type_id] if resolved == 0 else (_set_specs[resolved] as Dictionary)[type_id]


## Набір — це місце гравця: власник 4 носить набір 1.
static func set_of(owner: int) -> int:
	return owner % SET_COUNT


## Матеріали спільні між усіма юнітами одного кольору (батчинг).
static func shared_material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		_materials[color] = mat
	return _materials[color]


static func build(type_id: int, set_id: int = 0) -> Node3D:
	var s: Dictionary = spec(type_id, set_id)
	var hull_size: Vector3 = s.hull
	var extras: Array = s.extras
	var root := Node3D.new()
	var hull := _box(root, "Hull", hull_size, Vector3(0, hull_size.y * 0.5, 0), BODY_COLOR)

	var top := hull_size.y
	if extras.has(&"turret"):
		_box(root, "Turret", Vector3(hull_size.x * 0.6, TURRET_HEIGHT, hull_size.z * 0.5), Vector3(0, top + TURRET_HEIGHT * 0.5, 0), BODY_COLOR)
		top += TURRET_HEIGHT
	if extras.has(&"stripe"):
		_box(root, "Stripe", Vector3(hull_size.x + 0.01, 0.02, hull_size.z * 0.3), Vector3(0, hull_size.y + 0.01, 0), _STRIPE_COLOR)
	if extras.has(&"figures"):
		root.add_child(figures(4, BODY_COLOR))
	if extras.has(&"drone_rack"):
		_box(root, "DroneRack", Vector3(0.30, 0.10, 0.12), Vector3(0, hull_size.y + 0.05, hull_size.z * 0.5 - 0.06), _BARREL_COLOR)
	if extras.has(&"wheels"):
		# одна ширша плита під корпусом замість чотирьох коліс — економія мешів
		_box(root, "Wheels", Vector3(hull_size.x + 0.05, 0.10, hull_size.z * 0.75), Vector3(0, 0.05, 0), _BARREL_COLOR)
	if extras.has(&"trail"):
		# станина лафета позаду гармати: разом з корпусом дає 5–6 м довжини
		var trail_len: float = hull_size.z * 1.05
		_box(root, "Trail", Vector3(hull_size.x * 0.25, 0.03, trail_len), Vector3(0, 0.015, (hull_size.z + trail_len) * 0.5), _BARREL_COLOR)

	var barrel_len: float = s.barrel
	if barrel_len > 0.0:
		var thick := 0.07 if barrel_len > 0.6 else 0.05
		_box(root, "Barrel", Vector3(thick, thick, barrel_len), Vector3(0, barrel_y(type_id, set_id), -barrel_len * 0.5), _BARREL_COLOR)
	return root


## Той самий силует, але корпус, башта, ствол, ходова й фігури відділення — один меш `Hull` з
## кольорами у вершинах (однаковими для всіх власників):
## один виклик малювання й один у тіні замість трьох-п'яти на юніт (§8). `standing` — скільки
## фігур стоїть; `drones` — скільки з них несе трубу дрона; `walk` — розрахунок гармати йде (`crew_mesh`).
static func build_merged(type_id: int, standing: int = -1, set_id: int = 0, drones: int = 0, layout: int = 0, travel: bool = false, walk: bool = false) -> Node3D:
	var hull := MeshInstance3D.new()
	hull.name = "Hull"
	# `travel`: гармата на мосту — у похідному положенні (станини зведені), якщо модель такого вигляду є
	travel = travel and travel_mesh(type_id, set_id) != null
	if travel:
		hull.mesh = travel_mesh(type_id, set_id)
		hull.material_override = model_material(type_id, set_id, true)
	else:
		hull.mesh = merged_mesh(type_id, standing, set_id, drones, layout)
		if has_model(type_id, set_id):
			hull.material_override = model_material(type_id, set_id)
		else:
			hull.material_override = _merged_mat()
	var out := Node3D.new()
	out.add_child(hull)
	var crew_m: ArrayMesh = crew_mesh(type_id, set_id, travel, walk)
	if crew_m != null:
		# Розрахунок — окремий вузол зі своїм матеріалом: атлас бійця не дістати з атласу гармати. Це один виклик
		# малювання зверху на гармату, а не на бійця.
		var crew := MeshInstance3D.new()
		crew.name = "Crew"
		crew.mesh = crew_m
		crew.material_override = model_material(PLAIN_FIGURE, set_id) if has_model(PLAIN_FIGURE, set_id) else _merged_mat()
		out.add_child(crew)
	return out


static func _merged_mat() -> StandardMaterial3D:
	if _merged_material == null:
		_merged_material = StandardMaterial3D.new()
		_merged_material.vertex_color_use_as_albedo = true
		_merged_material.vertex_color_is_srgb = true
	return _merged_material


## Меш тіла на тип і кількість стоячих фігур; спільний для всіх юнітів того
## самого вигляду, тож падіння фігури — підміна меша, а не новий. Відділення несе лише
## стоячих: загиблі лежать там, де впали (шар тіл WreckLayer), а не йдуть із ним.
## Труб дрона на відділенні стільки, скільки дронів лишилось (§3.9, число публічне), і несуть їх
## перші стоячі місця — вони падають останніми; решта — простий боєць (`PLAIN_FIGURE`). Модель із
## трубою має той самий атлас, що й простий боєць, тож обидва малює її матеріал одним викликом.
## Ключ кешу злитих мешів (merged_mesh): набір, тип, стоячі, труби, розкладка, напрям, хода.
static func _merged_key(type_id: int, standing: int, set_id: int, drones: int, layout: int, face: int, walk: bool = false) -> String:
	var has_figures: bool = (spec(type_id, set_id).extras as Array).has(&"figures")
	var up: int = _FIGURE_SLOTS.size() if standing < 0 else clampi(standing, 0, _FIGURE_SLOTS.size())
	var model: ArrayMesh = model_mesh(type_id, set_id)
	var plain: ArrayMesh = model_mesh(PLAIN_FIGURE, set_id) if model != null else null
	var tubes: int = clampi(drones, 0, up) if plain != null and plain != model else 0
	return "%d:%d:%s:%d:%d:%d:%d:%s" % [_resolved_set(type_id, set_id), type_id, "model" if model != null else "box", up if has_figures else 0, tubes, layout, face if has_figures else 0, walk and has_figures and unit_walks(type_id, set_id)]


## Чи меш уже злитий (кеш merged_mesh): тоді виклик нічого не будує.
static func merged_cached(type_id: int, standing: int, set_id: int, drones: int, layout: int, face: int, walk: bool = false) -> bool:
	return _merged_meshes.has(_merged_key(type_id, standing, set_id, drones, layout, face, walk))


## `face` — напрям відділення (0–7): меш будується у світових осях (вузол відділення повертають назад), і в
## неї вписаний поворот самих фігур. `walk` — сітка ходи: усі стоять (пригнуті місця беруть простого бійця),
## дивляться в бік руху без сталого повороту місця і несуть ключі ходи з фазою свого місця (`WALK_PHASE`).
## Боєць без ключів ходи не йде: тоді й запит ходи віддає сітку спокою.
static func merged_mesh(type_id: int, standing: int = -1, set_id: int = 0, drones: int = 0, layout: int = 0, face: int = 0, walk: bool = false) -> ArrayMesh:
	var has_figures: bool = (spec(type_id, set_id).extras as Array).has(&"figures")
	var up: int = _FIGURE_SLOTS.size() if standing < 0 else clampi(standing, 0, _FIGURE_SLOTS.size())
	var model: ArrayMesh = model_mesh(type_id, set_id)
	if model != null and not has_figures:
		return model
	var plain: ArrayMesh = model_mesh(PLAIN_FIGURE, set_id) if model != null else null
	var tubes: int = clampi(drones, 0, up) if plain != null and plain != model else 0
	walk = walk and has_figures and unit_walks(type_id, set_id)
	var key: String = _merged_key(type_id, standing, set_id, drones, layout, face, walk)
	if _merged_meshes.has(key):
		return _merged_meshes[key]
	if model != null:
		var bare_mesh: ArrayMesh = plain if plain != null else model
		var crouch: ArrayMesh = crouch_mesh(set_id)
		var with_tube: Array[Transform3D] = []
		var bare: Array[Transform3D] = []
		var crouched: Array[Transform3D] = []
		var tube_phase: Array[Vector2] = []
		var bare_phase: Array[Vector2] = []
		for i in up:
			var xf: Transform3D = model_figure_transform(i, layout, deg_to_rad(UnitView._degrees_for_facing(face)), not walk)
			if i < tubes:
				with_tube.append(xf)
				tube_phase.append(walk_slot(i))
			elif crouch != null and CROUCH_SLOTS.has(i) and not walk:
				crouched.append(xf)
			else:
				bare.append(xf)
				bare_phase.append(walk_slot(i))
		# Без жодного стоячого — порожній меш: вузол знищеного відділення нічого не малює.
		_merged_meshes[key] = _merge_parts([[model, with_tube, tube_phase], [bare_mesh, bare, bare_phase], [crouch, crouched]], walk) if up > 0 else ArrayMesh.new()
		return _merged_meshes[key]
	var root := build(type_id, set_id)
	var pieces: Array[Array] = []  ## [масиви меша, перетворення, колір]
	for part: Node in root.get_children():
		if part is MeshInstance3D:
			var mi := part as MeshInstance3D
			pieces.append([mi.mesh.surface_get_arrays(0), Transform3D(Basis(), mi.position), (mi.material_override as StandardMaterial3D).albedo_color])
		elif part is MultiMeshInstance3D:
			for i in up:
				pieces.append([_figure_mesh.surface_get_arrays(0), figure_transform(i, true, layout), BODY_COLOR])
	root.free()
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	for piece: Array in pieces:
		var src: Array = piece[0]
		var xf: Transform3D = piece[1]
		var base: int = v.size()
		var src_v: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var src_n: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
		for i in src_v.size():
			v.append(xf * src_v[i])
			n.append(xf.basis * src_n[i])
			c.append(piece[2])
		for i: int in src[Mesh.ARRAY_INDEX]:
			idx.append(base + i)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_COLOR] = c
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_merged_meshes[key] = mesh
	return mesh


## Боєць розрахунку гармати: стоїть на землі в точці (x, z), обличчям у бік `yaw` (градуси довкола Y), `lift` — висота центру меша.
static func _crew_transform(c: Vector3, lift: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(c.z)), Vector3(c.x, lift, c.y))


static func _crew_box() -> BoxMesh:
	var b := BoxMesh.new()
	b.size = FIGURE_SIZE
	return b


## Двоє бійців розрахунку гармати одним мешем (рядок `crew`): справжній боєць набору (`PLAIN_FIGURE`, ступні на землі,
## 1,8 м, без масштабування), поки є його модель, інакше коробка-фігура. Другий боєць — у присіді (як заряджаючий), коли
## набір його має: стоячі з гвинтівками разом читались двома стрілками. Меш має атлас бійця, тож малюється його
## матеріалом. Кеш — за гарматою й розв'язаним набором бійця: набір без власного бійця бере набір 0. `walk` — гармата
## їде: обидва стоять, дивляться вперед, як вона, і несуть ключі ходи (як у `merged_mesh`).
static func crew_mesh(type_id: int, set_id: int = 0, travel: bool = false, walk: bool = false) -> ArrayMesh:
	var crew: Array = crew_rows(type_id, set_id, travel)
	if crew.is_empty():
		return null
	walk = walk and unit_walks(type_id, set_id)
	var key := "crew:%d:%d:%d:%s:%s:%s" % [_resolved_set(type_id, set_id), type_id, _resolved_set(PLAIN_FIGURE, set_id), has_model(PLAIN_FIGURE, set_id), travel, walk]
	if _merged_meshes.has(key):
		return _merged_meshes[key]
	var soldier: ArrayMesh = model_mesh(PLAIN_FIGURE, set_id)
	var xfs: Array[Transform3D] = []
	for c: Vector3 in crew:
		xfs.append(_crew_transform(Vector3(c.x, c.y, 0.0) if walk else c, 0.0 if soldier != null else FIGURE_SIZE.y * 0.5))
	var parts: Array = []
	if soldier == null:
		parts.append([_crew_box(), xfs])
	else:
		var kneel: ArrayMesh = null if walk else crouch_mesh(set_id)
		for i in xfs.size():
			var one: Array[Transform3D] = [xfs[i]]
			# Рядків розрахунку більше, ніж його місць у циклі, — зайві беруть останнє.
			var phase: Array[Vector2] = [walk_slot(CREW_WALK_SLOTS[mini(i, CREW_WALK_SLOTS.size() - 1)])]
			parts.append([kneel if i == 1 and kneel != null else soldier, one, phase])
	var built: Array = _merge_arrays(parts, walk)
	var a: Array = built[0]
	# Маски колеса й гусениці та вісь UV2 — для техніки: боєць їх не має й крутитись не мусить.
	var n: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var colours := PackedColorArray()
	colours.resize(n)
	colours.fill(Color.BLACK if soldier != null else BODY_COLOR)
	a[Mesh.ARRAY_COLOR] = colours
	var zero := PackedVector2Array()
	zero.resize(n)
	a[Mesh.ARRAY_TEX_UV2] = zero
	var mesh: ArrayMesh = _surface_mesh(built)
	_merged_meshes[key] = mesh
	return mesh


## Місця розрахунку гармати: у похідному положенні (на мосту) — рядок `crew_travel`, бо між станинами, зведеними докупи, стояти ніде.
static func crew_rows(type_id: int, set_id: int = 0, travel: bool = false) -> Array:
	var row: Dictionary = spec(type_id, set_id)
	if travel and row.has("crew_travel"):
		return row.crew_travel
	return row.get("crew", [])


## Де стоїть розрахунок у системі юніта: стопи кожного — для тіні-контакту.
static func crew_feet(type_id: int, set_id: int = 0, travel: bool = false) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for c: Vector3 in crew_rows(type_id, set_id, travel):
		out.append(Vector3(c.x, 0.0, c.y))
	return out


## Четвірка фігур одним MultiMesh: стоять перші `standing`, решта лежить на тих самих місцях.
static func figures(standing: int, stand_color: Color) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _figure_box()
	mm.instance_count = _FIGURE_SLOTS.size()
	var mi := MultiMeshInstance3D.new()
	mi.name = "Figures"
	mi.multimesh = mm
	mi.material_override = _figure_material
	set_standing(mi, standing, stand_color)
	return mi


static func _figure_box() -> BoxMesh:
	if _figure_mesh == null:
		_figure_mesh = BoxMesh.new()
		_figure_mesh.size = FIGURE_SIZE
		_figure_material = StandardMaterial3D.new()
		_figure_material.vertex_color_use_as_albedo = true
		_figure_material.vertex_color_is_srgb = true
	return _figure_mesh


## Загибла фігура лежить уздовж землі на своєму місці, ледь зсунута вбік: не стоїть і не
## здіймається над основою — загиблі не перешкода.
static func set_standing(mi: MultiMeshInstance3D, standing: int, stand_color: Color) -> void:
	var mm: MultiMesh = mi.multimesh
	for i in mm.instance_count:
		mm.set_instance_transform(i, figure_transform(i, i < standing))
		mm.set_instance_color(i, stand_color if i < standing else FALLEN_COLOR)


## Коробка-заступник на місці `i` розкладки `layout` (центр коробки) у системі відділення, чия основа на 0,05
## над його початком. Лежачу коробку малює лише `build()`: тіла в бою — шар тіл (WreckLayer).
static func figure_transform(i: int, standing: bool, layout: int = 0) -> Transform3D:
	var s: Vector3 = _slot(layout, i)
	if standing:
		return Transform3D(Basis(Vector3.UP, s.z), Vector3(s.x, 0.05 + FIGURE_SIZE.y * 0.5, s.y))
	var b := Basis(Vector3.UP, _LIE_YAW[i]) * Basis(Vector3.RIGHT, PI * 0.5)
	return Transform3D(b, Vector3(s.x * 1.2, 0.05 + FIGURE_SIZE.z * 0.5, s.y * 1.2))


## Стоячий боєць-модель на місці `i` розкладки `layout` (ступні моделі на y = 0) у тій самій системі;
## `face_yaw` — напрям відділення: місце в світі стале, повертається лише фігура. Без `slot_yaw` боєць дивиться
## точно в напрям відділення: у ході сталий поворот місця дав би ходу боком.
static func model_figure_transform(i: int, layout: int = 0, face_yaw: float = 0.0, slot_yaw: bool = true) -> Transform3D:
	var s: Vector3 = _slot(layout, i)
	return Transform3D(Basis(Vector3.UP, (s.z if slot_yaw else 0.0) + face_yaw), Vector3(s.x, 0.05, s.y))


## Розкладки місць — у світі, не в системі відділення: камера не обертається, тож місця розставлені вздовж
## осі «поперек погляду» через ~0,76 м і зигзагом уздовж погляду, і жоден поворот відділення не ставить двох
## бійців один за одним (повертаються лише самі фігури, `face_yaw`). Розкладка — перестановка місць між
## бійцями, сталий зсув до ±0,06 м поперек і ±0,24 м уздовж і поворот фігури до ±20°; сід — номер розкладки.
const LAYOUT_COUNT: int = 8
const _ACROSS: Array[float] = [-0.1425, -0.0475, 0.0475, 0.1425]
const _ALONG: Array[float] = [0.045, -0.06, 0.06, -0.045]
const _LAYOUT_SHIFT: float = 0.0075
const _LAYOUT_DEPTH: float = 0.03
const _LAYOUT_TURN: float = 0.35
## Щонайменше стільки (одиниць світу поперек погляду камери, 0,6 м) між стоячими: ширина бійця з проміжком.
const MIN_SCREEN_GAP: float = 0.075
static var _layouts: Array = []


## (x, z, поворот) місця `i` розкладки `layout` у світових осях (поворот — фігури відносно напряму відділення).
static func _slot(layout: int, i: int) -> Vector3:
	if _layouts.is_empty():
		var cam: float = deg_to_rad(IsoCameraRig.YAW_DEGREES)
		var across := Vector2(cos(cam), -sin(cam))
		var along := Vector2(sin(cam), cos(cam))
		for k in LAYOUT_COUNT:
			var rng := RandomNumberGenerator.new()
			rng.seed = 7919 * (k + 1)
			var order: Array[int] = [0, 1, 2, 3]
			if k > 0:
				for n in range(order.size() - 1, 0, -1):
					var m: int = rng.randi_range(0, n)
					var t: int = order[n]
					order[n] = order[m]
					order[m] = t
			var slots: Array[Vector3] = []
			for j in order.size():
				var u: float = _ACROSS[order[j]]
				var w: float = _ALONG[order[j]]
				var turn: float = _FIGURE_YAW[j]
				if k > 0:
					u += rng.randf_range(-_LAYOUT_SHIFT, _LAYOUT_SHIFT)
					w += rng.randf_range(-_LAYOUT_DEPTH, _LAYOUT_DEPTH)
					turn += rng.randf_range(-_LAYOUT_TURN, _LAYOUT_TURN)
				var at: Vector2 = across * u + along * w
				slots.append(Vector3(at.x, at.y, turn))
			_layouts.append(slots)
	return _layouts[layout][i]


## Найменший проміжок між першими `up` стоячими розкладки `layout` поперек погляду камери: менший за ширину
## бійця — і з камери двоє зливаються в одну фігуру з двома головами. Напряму відділення тут нема — місця
## стоять у світі, повертаються лише фігури.
static func screen_gap(layout: int, up: int) -> float:
	var cam: float = deg_to_rad(IsoCameraRig.YAW_DEGREES)
	var across := Vector2(cos(cam), -sin(cam))
	var xs: Array[float] = []
	for i in up:
		var s: Vector3 = _slot(layout, i)
		xs.append(Vector2(s.x, s.y).dot(across))
	var gap: float = INF
	for i in xs.size():
		for j in range(i + 1, xs.size()):
			gap = minf(gap, absf(xs[i] - xs[j]))
	return gap


## Розкладка відділення `seed` (id юніта): перша, починаючи від сіда, де жодні два з
## чотирьох не стоять один за одним уздовж погляду; коли такої нема — найкраща. Обирається за всіма чотирма,
## тож годиться для будь-якої кількості стоячих: коли фігура падає, решта не перескакує.
static func pick_layout(seed: int) -> int:
	var up: int = _FIGURE_SLOTS.size()
	var best: int = 1
	var best_gap: float = -1.0
	for n in LAYOUT_COUNT - 1:
		var k: int = 1 + posmod(seed + n, LAYOUT_COUNT - 1)
		var gap: float = screen_gap(k, up)
		if gap >= MIN_SCREEN_GAP:
			return k
		if gap > best_gap:
			best_gap = gap
			best = k
	return best


## Загиблий — окрема модель (`rifle_soldier_body.glb`): лежить на боці, ноги зігнуті, гвинтівка поруч, а
## не стоячий боєць, покладений долілиць. Той самий атлас, що й у простого бійця, тож матеріал — його ж,
## лише з `fallen`. Без файлу — коробка-заступник плазом.
const BODY_SLUG: String = "rifle_soldier_body"
## Ключ меша тіла в `use_models()` для тестів (тип такого номера не існує).
const BODY_KEY: int = 100
## Місця, де простий боєць пригнувся (друга поза); решта стоїть.
const CROUCH_SLOTS: Array[int] = [1, 3]


## Меш загиблого набору (null — файлу нема): найнижча точка на y = 0, середина тіла на початку.
## Рівнів тіло не має: вантажиться посеред ходу, коли падає перший боєць, і їхня побудова (~10 мс) була б
## ривком кадру, а тіло й так — дрібна фігура на землі.
static func body_mesh(set_id: int, pose: int = 0) -> ArrayMesh:
	return _figure_variant(set_id, BODY_KEY + pose * 10, BODY_SLUG + BODY_POSES[pose], false)


## Пози загиблого: на боці, ниць, на спині — різні, щоб тіла знищеного відділення не лежали парадом. Ключ
## у `use_models()` — `BODY_KEY + 10 · поза`.
const BODY_POSES: Array[String] = ["", "_prone", "_back"]


## Скільки поз загиблого має набір (щонайменше одна: без файлів — коробка).
static func body_pose_count(set_id: int) -> int:
	var n: int = 1
	for pose in range(1, BODY_POSES.size()):
		if body_mesh(set_id, pose) != null:
			n = pose + 1
		else:
			break
	return n


## Друга поза простого бійця — пригнувся (`rifle_soldier_crouch.glb`): та сама модель і атлас, лише ноги
## зігнуті, тож відділення з обома позами — один матеріал і один виклик. Її беруть непарні місця без труби
## дрона (`CROUCH_SLOTS`), щоб четверо не стояли в одній позі. Null — файлу нема: усі стоять.
const CROUCH_SLUG: String = "rifle_soldier_crouch"
const CROUCH_KEY: int = 101


static func crouch_mesh(set_id: int) -> ArrayMesh:
	return _figure_variant(set_id, CROUCH_KEY, CROUCH_SLUG)


## Окрема модель бійця набору (загиблий, друга поза) — поруч із простим бійцем і з його набору.
static func _figure_variant(set_id: int, key_id: int, slug: String, lods: bool = true) -> ArrayMesh:
	var resolved: int = _resolved_set(PLAIN_FIGURE, set_id)
	var key := Vector2i(resolved, key_id)
	if not _models.has(key):
		var path: String = model_dir(resolved) + slug + ".glb"
		_models[key] = _load_model(path, lods) if not _models_pinned and ResourceLoader.exists(path) else null
	return _models[key]


static var _fallen_materials: Dictionary = {}


const FALLEN_SPECULAR: float = 0.1
## Відтінок альбедо загиблих набору — множник кольору в sRGB: `albedo_color` у шейдері має підказку
## `source_color`, тож Godot переводить колір у лінійний простір сам. Піскова тканина набору 2
## темніла до тону ґрунту під хмарами (L* 24,5 на ґрунті 25,2), і тіло читалось грудкою землі:
## світліше, але не вище за ґрунт + 2 L*. У набору 1 тепле забарвлення загиблих зсувало тон зеленої
## тканини жовтіше за живих, і трохи холодніший множник гасить цей зсув.
const FALLEN_TINT: Dictionary = {1: Color(0.985, 1.0, 1.015), 2: Color(1.08, 1.08, 1.08)}


## Матеріал загиблих набору: матеріал простого бійця з шейдером `unit_fallen` (темнить), один на набір, тож
## увесь шар тіл набору — один виклик малювання. Без моделі — темний колір коробок.
static func fallen_material(set_id: int) -> Material:
	var key: int = _resolved_set(PLAIN_FIGURE, set_id)
	if not _fallen_materials.has(key):
		if body_mesh(set_id) != null and has_model(PLAIN_FIGURE, set_id):
			var m := model_material(PLAIN_FIGURE, set_id).duplicate() as ShaderMaterial
			m.shader = _FALLEN_SHADER
			# Мокра від багна тканина не блищить: з відблиском бійця тіло під сонцем сіріло.
			m.set_shader_parameter("specular", FALLEN_SPECULAR)
			m.set_shader_parameter("roughness", 1.0)
			var tint: Variant = m.get_shader_parameter("albedo_color")
			if FALLEN_TINT.has(key) and tint is Color:
				var c: Color = tint
				var t: Color = FALLEN_TINT[key]
				m.set_shader_parameter("albedo_color", Color(c.r * t.r, c.g * t.g, c.b * t.b, c.a))
			_fallen_materials[key] = m
		else:
			var box := StandardMaterial3D.new()
			box.albedo_color = FALLEN_COLOR
			_fallen_materials[key] = box
	return _fallen_materials[key]


## Перетворення меша загиблого відносно його місця на землі: модель лежить як є, коробку кладемо плазом.
static func body_pose(set_id: int, pose: int = 0) -> Transform3D:
	if body_mesh(set_id, pose) != null:
		return Transform3D()
	return Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, FIGURE_SIZE.z * 0.5, 0.0))


static func body_or_box(set_id: int, pose: int = 0) -> Mesh:
	var m: ArrayMesh = body_mesh(set_id, pose)
	return m if m != null else _figure_box()


static func _box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	m.mesh = mesh
	m.position = pos
	m.material_override = shared_material(color)
	parent.add_child(m)
	return m


static func model_dir(set_id: int) -> String:
	return MODEL_DIR if set_id == 0 else "%sset%d/" % [MODEL_DIR, set_id]


static func model_path(type_id: int, set_id: int = 0) -> String:
	return model_dir(set_id) + MODEL_SLUGS[type_id] + ".glb"


static func has_model(type_id: int, set_id: int = 0) -> bool:
	return model_mesh(type_id, set_id) != null


## Набір, чия модель і чий рядок справді діють: свій, коли має і модель, і рядок типу, інакше 0.
static func _resolved_set(type_id: int, set_id: int) -> int:
	if set_id == 0 or not (_set_specs.get(set_id, {}) as Dictionary).has(type_id):
		return 0
	return set_id if _own_model(type_id, set_id) != null else 0


## Меш моделі в системі юніта (перетворення вузлів GLB уже впечені), або null, коли файлу нема.
## Матеріал поверхні — імпортований: з нього `model_material()` бере текстури.
static func model_mesh(type_id: int, set_id: int = 0) -> ArrayMesh:
	return _own_model(type_id, _resolved_set(type_id, set_id))


## Похідне положення гармати (станини зведені докупи): на мосту, де розведені станини стирчали б за
## поручні. Є в наборів, що мають файл `<slug>_travel.glb` (набори 0, 1 і 2); без файлу гармата
## лишається як є.
const TRAVEL_SLUG_SUFFIX: String = "_travel"
const TRAVEL_KEY: int = 1000
static var _travel_models: Dictionary = {}


static func travel_mesh(type_id: int, set_id: int = 0) -> ArrayMesh:
	var resolved: int = _resolved_set(type_id, set_id)
	var key := Vector2i(resolved, type_id)
	if not _travel_models.has(key):
		var path: String = model_dir(resolved) + MODEL_SLUGS[type_id] + TRAVEL_SLUG_SUFFIX + ".glb"
		_travel_models[key] = _load_model(path) if not _models_pinned and ResourceLoader.exists(path) else null
	return _travel_models[key]


static func _own_model(type_id: int, set_id: int) -> ArrayMesh:
	var key := Vector2i(set_id, type_id)
	if not _models.has(key):
		var path: String = model_path(type_id, set_id)
		_models[key] = _load_model(path) if not _models_pinned and ResourceLoader.exists(path) else null
		# Похідне положення гармати вантажиться разом із нею, на завантаженні бою: інакше його рівні
		# (~35 мс) будувались би посеред ходу, коли гармата вперше в'їжджає на міст.
		if _models[key] != null and spec(type_id, set_id).has("crew_travel"):
			travel_mesh(type_id, set_id)
	return _models[key]


## Моделі типу набору — в кеш наперед, на завантаженні бою: інакше чужу техніку, сховану туманом, уперше
## вантажило б (з рівнями й похідним положенням гармати, ~25–60 мс) посеред ходу, коли її помітять. Кеш нічого
## не показує на екрані, тож туман не витікає. Відділення й розрахунок — ще й бійці набору з присідом.
static func warm(type_id: int, set_id: int) -> void:
	model_mesh(type_id, set_id)
	if (spec(type_id, set_id).extras as Array).has(&"figures") or spec(type_id, set_id).has("crew"):
		model_mesh(PLAIN_FIGURE, set_id)
		crouch_mesh(set_id)
	# Розрахунок у ході — для обох положень гармати: інакше перший хід зливав би його посеред кадру. Сітки ходи
	# відділень залежать від розкладки й гріються з виглядом (UnitView._warm_faces).
	if spec(type_id, set_id).has("crew"):
		crew_mesh(type_id, set_id, false, true)
		crew_mesh(type_id, set_id, true, true)


## Черга сіток ходи відділень на прогрів: {ключ кешу: [тип, стоячі, набір, труби, розкладка, напрям]}, по одній за
## кадр (`_warm_next` на process_frame), щоб прогрів після втрати не будував усі шістнадцять сіток в одному кадрі.
static var _walk_warm: Dictionary = {}


static func queue_walk_warm(type_id: int, standing: int, set_id: int, drones: int, layout: int, face: int) -> void:
	if not unit_walks(type_id, set_id) or merged_cached(type_id, standing, set_id, drones, layout, face, true):
		return
	_walk_warm[_merged_key(type_id, standing, set_id, drones, layout, face, true)] = [type_id, standing, set_id, drones, layout, face]
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and not tree.process_frame.is_connected(_warm_next):
		tree.process_frame.connect(_warm_next)


## Будує одну сітку з черги; false — черга порожня (тоді й від кадру відключається).
static func _warm_next() -> bool:
	if _walk_warm.is_empty():
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and tree.process_frame.is_connected(_warm_next):
			tree.process_frame.disconnect(_warm_next)
		return false
	var key: String = _walk_warm.keys()[0]
	var e: Array = _walk_warm[key]
	_walk_warm.erase(key)
	merged_mesh(e[0], e[1], e[2], e[3], e[4], e[5], true)
	return true


## Для тестів: лише ці меші, решта — коробки, хай що лежить на диску. Ключ — тип (набір 0)
## або Vector2i(набір, тип).
static func use_models(models: Dictionary) -> void:
	reset_models()
	for k: Variant in models:
		_models[k if k is Vector2i else Vector2i(0, k as int)] = models[k]
	_models_pinned = true


## Для тестів: рядки наборів замість таблиці; `reset_models()` повертає таблицю.
static func use_set_specs(rows: Dictionary) -> void:
	_set_specs = rows.duplicate(true)
	_merged_meshes.clear()
	_model_materials.clear()
	_fallen_materials.clear()


static func reset_models() -> void:
	_walk_warm.clear()
	_travel_models.clear()
	_set_specs = _SET_SPECS.duplicate(true)
	_models.clear()
	_models_pinned = false
	_model_materials.clear()
	_fallen_materials.clear()
	_merged_meshes.clear()


static func _load_model(path: String, lods: bool = true) -> ArrayMesh:
	var root: Node = (load(path) as PackedScene).instantiate()
	var found: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	var out: ArrayMesh = null
	if found.is_empty():
		push_error("%s: немає сітки" % path)
	else:
		var mi := found[0] as MeshInstance3D
		var xf := Transform3D()
		var n: Node = mi
		while n != root:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var xfs: Array[Transform3D] = [xf]
		var built: Array = _merge_arrays([[mi.mesh, xfs]])
		if lods_enabled and lods:
			if not _lod_cache.has(path):
				_lod_cache[path] = _model_lods(built[0])
			built[1] = _lod_cache[path]
		out = _surface_mesh(built)
		out.surface_set_material(0, mi.get_active_material(0))
		# Ключі ходи (морф-цілі `walk0..3`) — у мету, повернуті вузлом, як вершини: сітка спокою лишається без каналів
		# ходи, а злиття сіток ходи бере їх звідти, не перечитуючи морф-цілей.
		if mi.mesh is ArrayMesh and not _walk_shape_ids(mi.mesh as ArrayMesh).is_empty():
			var keys: PackedVector3Array = _walk_keys(mi.mesh, (mi.mesh.surface_get_arrays(0) as Array)[Mesh.ARRAY_VERTEX])
			if not keys.is_empty():
				out.set_meta(WALK_META, Transform3D(xf.basis, Vector3.ZERO) * keys)
	root.free()
	return out


## Грубі рівні сітки (LOD) моделі: [частка трикутників повної сітки, ключ рівня]. Godot бере рівень, коли
## ключ (розмір у світі) на екрані не більший за `threshold_pixels` (1 px), тобто перемикає за пікселями на
## одиницю світу: перший рівень — коли тайл на екрані менший за 1 / 0,011 ≈ 91 px, другий — за 67 px. У кадрі
## 900 px заввишки це відстань камери 12,9 і 17,6 (зум 9,9 і 13,5 у центрі кадру); на вищому екрані — далі, а
## дальні ряди перемикаються раніше. Частка — ціль: береться найближчий рівень, що проходить усі перевірки,
## здебільшого той самий для обох ключів (63–84 % трикутників), а в більшості техніки такого нема. Імпорт LOD не
## генерує (`generate_lods=false`): рівні з імпорту зникли б при злитті, а самі вони міняють буфер вершин.
const LOD_LEVELS: Array[Vector2] = [Vector2(0.5, 0.011), Vector2(0.25, 0.015)]
## Ключ мети меша з рівнями {ключ: індекси}: Godot їх назад не віддає, а злиттю копій вони потрібні.
const LOD_META: StringName = &"unit_lods"
## Тести вимикають рівні, щоб порівняти буфер вершин зі збіркою без них.
static var lods_enabled: bool = true
## Рівні за шляхом GLB: файл той самий — і рівні ті самі, тож `reset_models()` їх не скидає (тести
## перечитують моделі десятки разів, а спрощення — найдорожча частина завантаження).
static var _lod_cache: Dictionary = {}


## Рівні йдуть і в поверхню, і в мету: малює рендер ті, що в поверхні, а назад їх не віддає, тоді як злиттю
## відділень і розрахунку потрібні рівні кожної копії.
static func _surface_mesh(built: Array) -> ArrayMesh:
	var lods: Dictionary = built[1]
	var mesh := ArrayMesh.new()
	var walking: bool = (built[0] as Array)[Mesh.ARRAY_CUSTOM0] != null
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, built[0], [], lods, _WALK_FORMAT if walking else 0)
	if walking:
		# Рамка сітки — з пози спокою: крок і доворот виносять бійця за неї, і його відсікало б біля краю кадру й у тіні.
		# На скільки рости — рахує `_merge_arrays` (`WALK_OVERSHOOT`, `WALK_TURN_CHORD`).
		mesh.custom_aabb = mesh.get_aabb().grow(built[2])
	if not lods.is_empty():
		mesh.set_meta(LOD_META, lods)
	return mesh


## Рівні — індекси в той самий буфер вершин, тож маски коліс і траків та осі коліс не міняються. Спрощують
## зварену сітку: модель розбита на грані з власними вершинами, і без зварювання кожна межа граней була б краєм,
## якого спрощення не чіпає. Зварюються лише копії з тією самою UV (на траку — і UV2), тим самим класом маски
## й нормалями в межах 30°; шов атласу й жорстке ребро лишаються краями навмисно. Трикутник через шов тягнув би
## текстуру з різних островів атласу (дах башти блідне, на корму лягає світлий хрест), а перекинутий через
## злам світить подушкою — жодна перестановка вершин цього не виправить.
static func _model_lods(a: Array) -> Dictionary:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var col: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		return {}
	var weld: Array = _weld(a)
	var points: PackedVector3Array = weld[0]
	var twins: Array[Array] = weld[1]
	var of_vertex: PackedInt32Array = weld[2]
	var welded := PackedInt32Array()
	welded.resize(idx.size())
	for k in idx.size():
		welded[k] = of_vertex[idx[k]]
	var island: PackedInt32Array = _islands_of(points.size(), welded)
	var kept: PackedInt32Array = _kept_triangles(points, welded, col, idx, island)
	# Знак нормалі грані з порядку обходу: вибирати копію вершини треба за нормаллю, що дивиться туди ж.
	var facing: float = 0.0
	var rest := PackedInt32Array()
	var is_kept: Dictionary = {}
	for k: int in kept:
		is_kept[k] = true
	for k in range(0, idx.size(), 3):
		facing += (v[idx[k + 1]] - v[idx[k]]).cross(v[idx[k + 2]] - v[idx[k]]).dot(nrm[idx[k]] + nrm[idx[k + 1]] + nrm[idx[k + 2]])
		if not is_kept.has(k):
			rest.append_array([welded[k], welded[k + 1], welded[k + 2]])
	if rest.is_empty():
		return {}
	var flip: float = 1.0 if facing >= 0.0 else -1.0
	var whole := PackedInt32Array()
	for k: int in kept:
		whole.append_array([idx[k], idx[k + 1], idx[k + 2]])
	# Нормаль звареної точки — середня з її копій: спрощення зважує нормалі, тож гострий кут (дуло, край
	# башти) коштує йому дорожче за рівну панель і живе довше.
	var normals := PackedVector3Array()
	normals.resize(points.size())
	for i in v.size():
		normals[of_vertex[i]] += nrm[i]
	for w in normals.size():
		normals[w] = normals[w].normalized() if not normals[w].is_zero_approx() else Vector3.UP
	# UV іде в спрощення теж: без неї воно саме зварює точки з близькою нормаллю — і шов атласу разом з ними.
	# UV2 не йде: вона різниться лише на траках, а їх рівень бере як є.
	var point_uv := PackedVector2Array()
	point_uv.resize(points.size())
	for w in points.size():
		point_uv[w] = uv[twins[w][0]]
	var wa: Array = []
	wa.resize(Mesh.ARRAY_MAX)
	wa[Mesh.ARRAY_VERTEX] = points
	wa[Mesh.ARRAY_NORMAL] = normals
	wa[Mesh.ARRAY_TEX_UV] = point_uv
	wa[Mesh.ARRAY_INDEX] = rest
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, wa)
	im.generate_lods(25.0, 60.0, [])
	if (im.get_surface_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != points.size():
		# Рівні вказують у зварений буфер лише доти, доки спрощення не додало вершин.
		push_error("UnitSilhouettes: спрощення змінило буфер вершин, модель без рівнів")
		return {}
	var full_box: AABB = _box_of(points, welded, AABB(points[welded[0]], Vector3.ZERO))
	var island_area: Dictionary = _island_areas(points, rest, island)
	var kept_idx := PackedInt32Array()
	for k: int in kept:
		kept_idx.append_array([welded[k], welded[k + 1], welded[k + 2]])
	# Трикутник, що пережив спрощення без змін, бере свої ж вершини: шукати копії треба лише для нових.
	var n: int = points.size()
	var source: Dictionary = {}
	for k in range(0, idx.size(), 3):
		for r in 3:
			source[(welded[k + r] * n + welded[k + (r + 1) % 3]) * n + welded[k + (r + 2) % 3]] = k * 3 + r
	# Кандидати — рівні спрощення (половинки: 50, 25, 12 %…), що не вкорочують модель (ствол, кулемет чи
	# антена, з'їдені з кінця, міняють силует), не з'їдають острівця й не ламають світла на гранях.
	var shade_limit: float = _worst_corner_turn(v, nrm, idx, flip, -1.0).x
	var candidates: Array = []
	for l in im.get_surface_lod_count(0):
		var li: PackedInt32Array = im.get_surface_lod_indices(0, l)
		if li.is_empty() or li.size() >= rest.size():
			continue
		if not _same_extent(_box_of(points, kept_idx, _box_of(points, li, AABB(points[li[0]], Vector3.ZERO))), full_box) \
				or not _keeps_islands(points, li, island, island_area) or _crosses_islands(li, island):
			continue
		var mapped := whole.duplicate()
		for k in range(0, li.size(), 3):
			var same: int = source.get((li[k] * n + li[k + 1]) * n + li[k + 2], -1)
			if same >= 0:
				var t: int = same / 3
				var r: int = same % 3
				mapped.append_array([idx[t + r], idx[t + (r + 1) % 3], idx[t + (r + 2) % 3]])
			else:
				for w: int in [li[k], li[k + 1], li[k + 2]]:
					mapped.append(_pick_twin(points, twins, nrm, li[k], li[k + 1], li[k + 2], w, flip))
		if _worst_corner_turn(v, nrm, mapped, flip, shade_limit).y > LOD_SHADE_SPILL_AREA:
			continue
		candidates.append([li.size(), mapped])
	var out: Dictionary = {}
	for level: Vector2 in LOD_LEVELS:
		var best: Array = []
		for c: Array in candidates:
			if best.is_empty() or absf(float(c[0]) / rest.size() - level.x) < absf(float(best[0]) / rest.size() - level.x):
				best = c
		if not best.is_empty():
			out[level.y] = best[1]
	return out


## Трикутник рівня, чия нормаль у куті відхиляється від нормалі грані більше, ніж будь-де в повній сітці,
## перекинутий через злам: грань світлішає подушкою, ребро зникає. Рівень, де такі трикутники вкривають
## понад `LOD_SHADE_SPILL_AREA` (0,002 тайла², 0,13 м², ~16 px там, де рівні вмикаються), не береться.
const LOD_SHADE_SPILL_AREA: float = 0.002


## x — найбільше відхилення нормалі кута від нормалі грані (градуси) серед трикутників сітки; y — площа
## трикутників, де воно більше за `limit` на 1° (з `limit` < 0 — нуль).
static func _worst_corner_turn(v: PackedVector3Array, nrm: PackedVector3Array, idx: PackedInt32Array, flip: float, limit: float) -> Vector2:
	var worst: float = 0.0
	var spill: float = 0.0
	for t in range(0, idx.size(), 3):
		var c: Vector3 = (v[idx[t + 1]] - v[idx[t]]).cross(v[idx[t + 2]] - v[idx[t]]) * flip
		var area: float = c.length() * 0.5
		if area < 1.0e-6:
			continue
		var face: Vector3 = c.normalized()
		var turn: float = 0.0
		for j in 3:
			turn = maxf(turn, rad_to_deg(acos(clampf(face.dot(nrm[idx[t + j]].normalized()), -1.0, 1.0))))
		worst = maxf(worst, turn)
		if limit >= 0.0 and turn > limit + 1.0:
			spill += area
	return Vector2(worst, spill)


## Жорстке ребро — копії в одній точці, чиї нормалі розходяться більше ніж на 30°: їх не зварюють, тож ребро
## лишається краєм. Інакше спрощення перекидає трикутник через злам (дах — борт рубки), і грань, нахилена до
## неба, світлішає подушкою, а різке ребро зникає.
const LOD_HARD_EDGE_COS: float = 0.866


## Найбільша відстань в UV (і UV2 на траку), за якої копії в одній точці ще зварюються: дві-чотири текселі
## атласу. Шов атласу — стрибок у десятки разів більший.
const LOD_SEAM_UV: float = 0.002


## Зварювання копій у точки спрощення: [точки, копії кожної точки, точка кожної вершини]. Зварюються копії в
## одній точці з тим самим класом маски, тією самою UV (на траку — і UV2) і нормаллю в межах жорсткого ребра.
static func _weld(a: Array) -> Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var nrm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var col: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var slot: Dictionary = {}
	var points := PackedVector3Array()
	var twins: Array[Array] = []
	var of_vertex := PackedInt32Array()
	of_vertex.resize(v.size())
	for i in v.size():
		var key := Vector4(v[i].x, v[i].y, v[i].z, float(int(col[i].g > 0.5) + 2 * int(col[i].b > 0.5)))
		if not slot.has(key):
			slot[key] = []
		var w: int = -1
		for cand: int in slot[key]:
			var j: int = twins[cand][0]
			if uv[j].distance_to(uv[i]) <= LOD_SEAM_UV and (col[i].g <= 0.5 or uv2[j].distance_to(uv2[i]) <= LOD_SEAM_UV) \
					and nrm[j].dot(nrm[i]) >= LOD_HARD_EDGE_COS:
				w = cand
				break
		if w < 0:
			w = points.size()
			(slot[key] as Array).append(w)
			points.append(v[i])
			twins.append([])
		of_vertex[i] = w
		twins[w].append(i)
	return [points, twins, of_vertex]


## Перші індекси трикутників, які рівень бере як є: ходова й тонкі довгі острівці — зв'язні частини звареної
## сітки; шов атласу її розрізає, тож острівець — це острів атласу, а не цілий вузол моделі. Колеса й траки (маски B і
## G) — дрібна темна деталь високого контрасту, і спрощення першим зводить котки з проміжками між ними чи
## темну шину гармати в одну рівну смугу. Ствол чи кулемет — тонкий острівець: спрощення ковзає вершиною
## вздовж площин, а вздовж ствола всі його грані — одна площина, тож він першим вкорочується до зрізу; з ним і
## зникла б гармата, що виступає за ніс.
static func _kept_triangles(points: PackedVector3Array, welded: PackedInt32Array, col: PackedColorArray, idx: PackedInt32Array, root: PackedInt32Array) -> PackedInt32Array:
	var n: int = points.size()
	var lo := PackedVector3Array()
	lo.resize(n)
	lo.fill(Vector3.INF)
	var hi := PackedVector3Array()
	hi.resize(n)
	hi.fill(-Vector3.INF)
	var masked := PackedByteArray()
	masked.resize(n)
	for k in welded.size():
		var r: int = root[welded[k]]
		lo[r] = lo[r].min(points[welded[k]])
		hi[r] = hi[r].max(points[welded[k]])
		if col[idx[k]].g > 0.5 or col[idx[k]].b > 0.5:
			masked[r] = 1
	var keep := PackedByteArray()
	keep.resize(n)
	for r in n:
		if root[r] != r or hi[r].x < lo[r].x:
			continue
		if masked[r] == 1:
			keep[r] = 1
			continue
		var s: Vector3 = hi[r] - lo[r]
		var dims: Array[float] = [s.x, s.y, s.z]
		dims.sort()
		keep[r] = int(dims[2] >= SLENDER_RATIO * dims[1])
	var out := PackedInt32Array()
	for k in range(0, welded.size(), 3):
		if keep[root[welded[k]]] == 1:
			out.append(k)
	return out


## Острівець звареної сітки (острів атласу) площею від `LOD_ISLAND_MIN_AREA` (0,001 тайла² = 0,064 м²: стійка, станина, щиток)
## не сміє втратити на рівні більше половини площі: спрощення зводить тонку деталь у ніщо, і вона зникає з
## кадру, хоч рамка моделі та сама. Такий кандидат відкидається.
const LOD_ISLAND_MIN_AREA: float = 0.001


static func _keeps_islands(points: PackedVector3Array, lod: PackedInt32Array, island: PackedInt32Array, full: Dictionary) -> bool:
	var got: Dictionary = _island_areas(points, lod, island)
	for r: int in full:
		if full[r] >= LOD_ISLAND_MIN_AREA and float(got.get(r, 0.0)) < 0.5 * full[r]:
			return false
	return true


## Спрощення само зварює точки в одній позиції з близькою нормаллю; рідко воно так зшиває два острови, і
## трикутник через шов тягне текстуру між ними. Кандидат із таким трикутником відкидається.
static func _crosses_islands(lod: PackedInt32Array, island: PackedInt32Array) -> bool:
	for t in range(0, lod.size(), 3):
		if island[lod[t]] != island[lod[t + 1]] or island[lod[t + 1]] != island[lod[t + 2]]:
			return true
	return false


static func _island_areas(points: PackedVector3Array, idx: PackedInt32Array, island: PackedInt32Array) -> Dictionary:
	var out: Dictionary = {}
	for t in range(0, idx.size(), 3):
		var r: int = island[idx[t]]
		out[r] = float(out.get(r, 0.0)) + (points[idx[t + 1]] - points[idx[t]]).cross(points[idx[t + 2]] - points[idx[t]]).length() * 0.5
	return out


## Острівець кожної звареної точки: точки, з'єднані трикутниками.
static func _islands_of(count: int, welded: PackedInt32Array) -> PackedInt32Array:
	var root := PackedInt32Array(range(count))
	for k in range(0, welded.size(), 3):
		var a: int = _root_of(root, welded[k])
		for b: int in [_root_of(root, welded[k + 1]), _root_of(root, welded[k + 2])]:
			if b != a:
				root[b] = a
	for i in count:
		root[i] = _root_of(root, i)
	return root


## На скільки рівень може зсунути край рамки моделі: 8 см, менше за піксель від зуму 9,9, де рівні вмикаються.
const LOD_EXTENT_EPS: float = 0.01


static func _box_of(points: PackedVector3Array, idx: PackedInt32Array, start: AABB) -> AABB:
	var box: AABB = start
	for i: int in idx:
		box = box.expand(points[i])
	return box


static func _same_extent(a: AABB, b: AABB) -> bool:
	var lo: Vector3 = (a.position - b.position).abs()
	var hi: Vector3 = (a.end - b.end).abs()
	return maxf(lo[lo.max_axis_index()], hi[hi.max_axis_index()]) <= LOD_EXTENT_EPS


## Острівець тонкий, коли найдовша сторона його рамки — щонайменше втричі за середню: так виходять і
## піднятий ствол гаубиці (рамка навскіс), і кулемет на даху.
const SLENDER_RATIO: float = 3.0


## Корінь острівця з укороченням шляху: без нього ланцюжки злиття тягнуться на тисячі кроків.
static func _root_of(root: PackedInt32Array, i: int) -> int:
	while root[i] != i:
		root[i] = root[root[i]]
		i = root[i]
	return i


## Котра копія звареної точки бере кут трикутника рівня: копії мають ту саму UV і нормалі в межах 30° (м'яке
## ребро), тож береться та, що дивиться найближче до грані: так світло на ній найменше відхиляється.
static func _pick_twin(points: PackedVector3Array, twins: Array[Array], nrm: PackedVector3Array, w0: int, w1: int, w2: int, w: int, flip: float) -> int:
	var t: Array = twins[w]
	if t.size() == 1:
		return t[0]
	var face: Vector3 = ((points[w1] - points[w0]).cross(points[w2] - points[w0]) * flip).normalized()
	var best: int = t[0]
	for i: int in t:
		if nrm[i].dot(face) > nrm[best].dot(face):
			best = i
	return best


## Копії мешів в одну поверхню з усіма атрибутами: дотичні й UV2 потрібні карті нормалей, гусеницям і
## колесам. `parts` — пари [меш, Array[Transform3D]]. Так відділення збирає в одну
## поверхню бійців із трубою й без неї (їхні GLB мають один атлас, тож і матеріал один).
static func _merge_parts(parts: Array, walk: bool = false) -> ArrayMesh:
	return _surface_mesh(_merge_arrays(parts, walk))


## Масиви злитої поверхні й її рівні: рівень злиття — рівні копій, зсунуті на їхнє місце в буфері. Частина
## без такого рівня бере свій найгрубший, а без жодного — повні індекси. З `walk` поверхня несе ключі ходи
## (`_walk_keys`), повернуті з копією, як нормалі, місце копії в циклі (`walk_slot`) — третій елемент частини,
## Array[Vector2] поряд із перетвореннями (без нього — нуль і 1), — і точку на землі, довкола якої шейдер доводить
## бійця до справжнього кута вузла (початок копії); копія без ключів стоїть (нулі). Без жодних ключів каналів ходи нема
## зовсім. Третій елемент результату — на скільки бієць у ході може вийти за сітку спокою: ключ із виходом
## Catmull-Rom за нього й доворот на решту кута довкола точки на землі; на стільки росте рамка сітки.
static func _merge_arrays(parts: Array, walk: bool = false) -> Array:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var t := PackedFloat32Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var wk := PackedVector3Array()  ## 4 ключі на вершину
	var wp := PackedVector4Array()  ## на вершину: зсув фази, темп, точка повороту x, z
	var any_keys: bool = false
	var grow: float = 0.0
	var copies: Array = []  ## [індекси джерела, його рівні, зсув копії в буфері]
	var tangents: bool = true
	for part: Array in parts:
		if part[0] == null or (part[1] as Array).is_empty():
			continue
		var a: Array = (part[0] as Mesh).surface_get_arrays(0)
		var sv: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var count: int = sv.size()
		var sn: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var st: PackedFloat32Array = a[Mesh.ARRAY_TANGENT] if a[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
		var sc: PackedColorArray = a[Mesh.ARRAY_COLOR] if a[Mesh.ARRAY_COLOR] != null else PackedColorArray()
		var su: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var su2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2] if a[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		var si: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(count))
		tangents = tangents and st.size() == count * 4
		var keys: PackedVector3Array = _walk_keys(part[0] as Mesh, sv) if walk else PackedVector3Array()
		any_keys = any_keys or not keys.is_empty()
		if walk:
			# Вершина зсувається на ключ (до WALK_OVERSHOOT найдовшого) і довертається на решту кута довкола точки
			# бійця: хорда кута на найдальшу від неї точку разом із зсувом.
			var step: float = WALK_OVERSHOOT * (_key_reach(part[0] as Mesh, keys) if not keys.is_empty() else 0.0)
			grow = maxf(grow, step + WALK_TURN_CHORD * (_turn_radius(part[0] as Mesh, sv) + step))
		var phases: Array = part[2] if part.size() > 2 else []
		for copy in (part[1] as Array).size():
			var xf: Transform3D = part[1][copy]
			var base: int = v.size()
			if walk:
				# Зсув — вектор, як нормаль: повертається з копією без перенесення й без нормалізації, усім масивом разом.
				var turned := PackedVector3Array()
				turned.resize(count * WALK_SHAPES.size())
				wk.append_array(Transform3D(xf.basis, Vector3.ZERO) * keys if not keys.is_empty() else turned)
				var slot: Vector2 = phases[copy] if copy < phases.size() else Vector2(0.0, 1.0)
				var phase := PackedVector4Array()
				phase.resize(count)
				phase.fill(Vector4(slot.x, slot.y, xf.origin.x, xf.origin.z))
				wp.append_array(phase)
			for i in count:
				v.append(xf * sv[i])
				n.append((xf.basis * sn[i]).normalized())
				if st.size() == count * 4:
					var tg: Vector3 = (xf.basis * Vector3(st[i * 4], st[i * 4 + 1], st[i * 4 + 2])).normalized()
					t.append_array([tg.x, tg.y, tg.z, st[i * 4 + 3]])
				var col: Color = sc[i] if sc.size() == count else Color.BLACK
				c.append(col)
				uv.append(su[i] if su.size() == count else Vector2.ZERO)
				var u2: Vector2 = su2[i] if su2.size() == count else Vector2.ZERO
				if col.b > 0.5:
					# Вісь колеса їде разом із вершинами. shortcut: вісь лишається паралельною X лише
					# без повороту довкола Y/Z; у GLB вузли без такого повороту, тож поки досить.
					var axle: Vector3 = xf * Vector3(0.0, u2.x, u2.y)
					u2 = Vector2(axle.y, axle.z)
				uv2.append(u2)
			for i: int in si:
				idx.append(base + i)
			copies.append([si, (part[0] as Mesh).get_meta(LOD_META, {}), base])
	var levels: Dictionary = {}
	for cp: Array in copies:
		for key: float in cp[1]:
			levels[key] = PackedInt32Array()
	for key: float in levels:
		var li: PackedInt32Array = levels[key]
		for cp: Array in copies:
			var own: Dictionary = cp[1]
			var src: PackedInt32Array = cp[0]
			if own.has(key):
				src = own[key]
			elif not own.is_empty():
				src = own[own.keys().max()]
			for i: int in src:
				li.append(cp[2] + i)
		levels[key] = li
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	if tangents and t.size() == v.size() * 4:
		arrays[Mesh.ARRAY_TANGENT] = t
	arrays[Mesh.ARRAY_COLOR] = c
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = idx
	if any_keys:
		# 12 чисел вершини лягають у CUSTOM0..2 по чотири підряд, місце в циклі й точка повороту — у CUSTOM3 (формат
		# `_WALK_FORMAT`). Картинка 3 × N пікселів RGBAF лежить у пам'яті рівно як ці 12 чисел на рядок, тож стовпець c
		# — це канал c, і вирізає його рушій: цикл по вершинах у GDScript утричі здорожчив би злиття сітки ходи.
		# Повні float, не половинні: з RGBA_HALF gl_compatibility розкидає вершини бійців у ході (на Mobile — правильно).
		var img := Image.create_from_data(3, v.size(), false, Image.FORMAT_RGBAF, wk.to_byte_array())
		for ch in 3:
			arrays[Mesh.ARRAY_CUSTOM0 + ch] = img.get_region(Rect2i(ch, 0, 1, v.size())).get_data().to_float32_array()
		arrays[Mesh.ARRAY_CUSTOM3] = wp.to_byte_array().to_float32_array()
	return [arrays, levels, grow]


## Хода бійців (docs/art-direction.md, «Unit models»): GLB бійця, що ходить, несе морф-цілі `walk0..3` — чотири
## ключі одного циклу ходи (два кроки), зсуви ніг в одиницях моделі. Скелета нема: злиті сітки ходи несуть ключі
## кожної вершини в CUSTOM0..2 і місце в циклі в CUSTOM3, а шейдер змішує їх за циклом ходи (unit_model.gdshader).
const WALK_SHAPES: Array[StringName] = [&"walk0", &"walk1", &"walk2", &"walk3"]
## Зсув фази циклу кожного місця (і бійця розрахунку): за модулем пів циклу (крок) місця розходяться щонайменше на
## чверть кроку, тож ніхто не йде в ногу, ні в дзеркальну ногу з сусідом.
const WALK_PHASE: Array[float] = [0.0, 0.625, 0.25, 0.875]
## Темп кожного місця — множник циклу ходи: з однаковим темпом візерунок фаз четвірки не міняється й читається
## стройовим кроком. ±3 %: за найдовший хід відділення (3 тайли, 3,75 циклу) жодні двоє не сходяться ближче ніж на
## 0,100 циклу до кроку в ногу і на 0,050 — до дзеркального, а перше й останнє місця розходяться на 0,225 (тест).
const WALK_CADENCE: Array[float] = [1.03, 1.01, 0.99, 0.97]
## Ключ мети завантаженої моделі бійця з ключами ходи (PackedVector3Array, як `_walk_keys`).
const WALK_META: StringName = &"unit_walk_keys"
const _WALK_FORMAT: int = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) \
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) \
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT) \
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT)
## Найбільший вихід рівномірної кривої Catmull-Rom за свої ключі (частка найдовшого ключа): посередині відрізка ваги
## −1/16, 9/16, 9/16, −1/16, і сума їхніх модулів — 1,25.
const WALK_OVERSHOOT: float = 1.25
## Хорда довороту на найбільшу решту кута (22,5°) на одиницю відстані від точки бійця: 2 sin(22,5° / 2).
const WALK_TURN_CHORD: float = 0.39018064
## Ключ мети: найдальша від точки бійця вершина моделі в плані (рахується раз на модель).
const _TURN_RADIUS_META: StringName = &"unit_walk_turn_radius"
## Ключ мети: найдовший зсув ключа моделі (рамка сітки ходи росте на нього; рахується раз на модель).
const _WALK_REACH_META: StringName = &"unit_walk_reach"


## Місця циклу ходи двох бійців розрахунку: другий на чверть циклу від першого. Місця 0 і 1 відділення в межах кроку
## розходяться лише на 0,125 циклу, і двоє поруч на такій відстані читаються майже кроком у ногу.
const CREW_WALK_SLOTS: Array[int] = [0, 2]


## Місце `i` (відділення чи розрахунку) в циклі ходи: (зсув фази, темп).
static func walk_slot(i: int) -> Vector2:
	return Vector2(WALK_PHASE[i], WALK_CADENCE[i])


static func _turn_radius(mesh: Mesh, verts: PackedVector3Array) -> float:
	if mesh.has_meta(_TURN_RADIUS_META):
		return mesh.get_meta(_TURN_RADIUS_META)
	var r: float = 0.0
	for p: Vector3 in verts:
		r = maxf(r, Vector2(p.x, p.z).length())
	mesh.set_meta(_TURN_RADIUS_META, r)
	return r


static func _key_reach(mesh: Mesh, keys: PackedVector3Array) -> float:
	if mesh.has_meta(_WALK_REACH_META):
		return mesh.get_meta(_WALK_REACH_META)
	var reach: float = 0.0
	for d: Vector3 in keys:
		reach = maxf(reach, d.length())
	mesh.set_meta(_WALK_REACH_META, reach)
	return reach


## Сітка несе канали ходи (злита сітка ходи відділення чи розрахунку).
static func walks(mesh: Mesh) -> bool:
	return mesh is ArrayMesh and mesh.get_surface_count() > 0 and ((mesh as ArrayMesh).surface_get_format(0) & Mesh.ARRAY_FORMAT_CUSTOM0) != 0


## Простий боєць набору має ключі ходи: без них ніхто з набору не йде (решта стоїть, як раніше).
static func can_walk(set_id: int) -> bool:
	var m: ArrayMesh = model_mesh(PLAIN_FIGURE, set_id)
	return m != null and (m.has_meta(WALK_META) or not _walk_shape_ids(m).is_empty())


## Юніт іде ногами: відділення з моделлю чи гармата з розрахунком, коли боєць набору має ключі ходи.
static func unit_walks(type_id: int, set_id: int) -> bool:
	var s: Dictionary = spec(type_id, set_id)
	var men: bool = ((s.extras as Array).has(&"figures") and model_mesh(type_id, set_id) != null) or s.has("crew")
	return men and can_walk(set_id)


## Номери морф-цілей `walk0..3` за іменем (порядок імпорту не гарантований); бракує хоч одної — порожньо.
static func _walk_shape_ids(m: ArrayMesh) -> Array[int]:
	var out: Array[int] = []
	for shape: StringName in WALK_SHAPES:
		for b in m.get_blend_shape_count():
			if m.get_blend_shape_name(b) == shape:
				out.append(b)
				break
	if out.size() != WALK_SHAPES.size():
		out.clear()
	return out


## Зсуви чотирьох ключів кожної вершини (вершина за вершиною, ключ за ключем) або порожньо. Завантажена модель
## бійця несе їх у меті `WALK_META`; сира сітка (імпорт GLB, тести) — у морф-цілях. NORMALIZED (так їх віддає
## імпорт glTF) зберігає ключ абсолютною позицією, RELATIVE — самим зсувом.
static func _walk_keys(mesh: Mesh, base: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	if not mesh is ArrayMesh:
		return out
	if mesh.has_meta(WALK_META):
		return mesh.get_meta(WALK_META)
	var m := mesh as ArrayMesh
	var n: int = WALK_SHAPES.size()
	var ids: Array[int] = _walk_shape_ids(m)
	if ids.is_empty():
		return out
	var shapes: Array = m.surface_get_blend_shape_arrays(0)
	var absolute: bool = m.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED
	out.resize(base.size() * n)
	for k in n:
		var p: PackedVector3Array = (shapes[ids[k]] as Array)[Mesh.ARRAY_VERTEX]
		if p.size() != base.size():
			push_error("UnitSilhouettes: ключ ходи %s має %d вершин, а сітка — %d" % [WALK_SHAPES[k], p.size(), base.size()])
			return PackedVector3Array()
		for i in base.size():
			out[i * n + k] = p[i] - base[i] if absolute else p[i]
	return out


## Відблиск тканини бійця: зі звичайних 0,5 шолом і плечі під сонцем горіли білими цятками.
const FIGURE_SPECULAR: float = 0.2


## Один матеріал на тип: текстури, шорсткість і specular — з імпортованого матеріалу моделі.
static func model_material(type_id: int, set_id: int = 0, travel: bool = false) -> ShaderMaterial:
	var key := Vector2i(_resolved_set(type_id, set_id), type_id + (TRAVEL_KEY if travel else 0))
	if _model_materials.has(key):
		return _model_materials[key]
	var m := ShaderMaterial.new()
	m.shader = _MODEL_SHADER
	m.set_shader_parameter("wheel_radius", float(spec(type_id, set_id).get("wheel", 0.06)))
	var src := (travel_mesh(type_id, set_id) if travel else model_mesh(type_id, set_id)).surface_get_material(0) as BaseMaterial3D
	if src != null:
		m.set_shader_parameter("albedo_tex", src.albedo_texture)
		m.set_shader_parameter("albedo_color", src.albedo_color)
		if src.normal_enabled:
			m.set_shader_parameter("normal_tex", src.normal_texture)
			m.set_shader_parameter("normal_scale", src.normal_scale)
		m.set_shader_parameter("orm_tex", src.roughness_texture)
		m.set_shader_parameter("roughness_channel", _channel(src.roughness_texture_channel))
		m.set_shader_parameter("metallic_channel", _channel(src.metallic_texture_channel))
		m.set_shader_parameter("roughness", src.roughness)
		m.set_shader_parameter("metallic", src.metallic)
		var cloth: bool = (spec(type_id, set_id).extras as Array).has(&"figures")
		m.set_shader_parameter("specular", minf(src.metallic_specular, FIGURE_SPECULAR) if cloth else src.metallic_specular)
	_model_materials[key] = m
	return m


static func _channel(ch: BaseMaterial3D.TextureChannel) -> Vector4:
	if ch == BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE:
		return Vector4(1.0, 1.0, 1.0, 0.0) / 3.0
	var out := Vector4.ZERO
	out[ch] = 1.0
	return out
