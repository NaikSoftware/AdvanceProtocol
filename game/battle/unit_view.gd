class_name UnitView
extends Node3D
## Юніт на дошці: примітив-заступник майбутнього 3D-асета, факінг, HP-бар,
## лічильник дронів і твін руху (§1.5, Task 2.4).
##
## Туман живе не тут. `UnitView` не читає й не питає тайлову видимість — вирішує, чи
## існувати цьому вузлу взагалі, власник контейнера (Task 2.10): ворожий
## юніт отримує вузол лише коли він є в known_occupied_map активного
## гравця (§3.5). Невидимий ворог не лишає силует — у нього просто нема вузла.

## Крок факінгу: вісім напрямків Board.DIRS_8 рівномірно по колу.
const _DEGREES_PER_FACING: float = 45.0
## Фаза 5a: усе видиме в юніті — лише на цьому шарі рендеру, щоб відбиття й
## тіні могли відсікти юнітів маскою (відбиття не сміють показати прихований юніт).
const UNIT_LAYER: int = 2
## Найбільший нахил корпусу за схилом, окремо вздовж і впоперек. Крутіший берег
## перекинув би модель на бік; там юніт лягає під цим кутом, а нижній край висить.
const MAX_TILT_DEG: float = 20.0
## Відділення стоїть рівно й на стільки нижче землі під центром: на схилі край основи не висить.
const SQUAD_SINK: float = 0.05

## Board.DIRS_8 іде ЗА годинниковою стрілкою (0 N, 2 E, 4 S, 6 W), а поворот
## навколо Y у Godot — ПРОТИ. Тому знак обов'язковий: `facing * 45` збігається
## з правдою лише для N і S, а схід зі заходом міняє місцями — юніт, що їде на
## схід, показує корму. Перевірено в рушії перебором усіх восьми напрямків.
##
## Чому це прожило довго: і ствол, і стрілка-інструмент розробника — діти того самого вузла,
## тож вони крутились разом і виглядали узгодженими між собою. Помилку видно
## лише порівнянням з НАПРЯМКОМ РУХУ, а не з іншою деталлю силуету.
static func _degrees_for_facing(direction: int) -> float:
	return -float(direction) * _DEGREES_PER_FACING

## §3.9: 2 дрони на загін за матч — більше ніколи не буває, тож це стеля
## відображення, а не число з ростера.
const _MAX_DRONES: int = 2

## Розмір текстури HP-смуги в пікселях. Довга й тонка (8:1), а не квадрат:
## при pixel_size=0.02 виходить 0.96×0.12 світової одиниці — майже на всю
## ширину тайла, як у референсі (там смуга рівно `tile_width - 1` завширшки
## і 3 px заввишки).
const _HP_BAR_SIZE: Vector2i = Vector2i(48, 6)
## Розмір пікселя смуги у світі (тайли): той самий у спрайті-носії стану й у спільного MultiMesh.
const HP_BAR_PIXEL_SIZE: float = 0.02

## Рамка й порожнє тло — всередині ТІЄЇ САМОЇ текстури, що й заливка.
## Три накладені білборд-спрайти на одній висоті дали б z-fighting і три
## різні центри обертання, а §8 тримає бюджет ~100 draw call'ів на екран.
const _HP_BAR_FRAME_COLOR: Color = Color("14120f")
const _HP_BAR_BACK_COLOR: Color = Color("3b3833")
const _HP_FILL_LIFT: float = 0.3

const _DESTROY_DURATION: float = 0.6
## HP-бар і підпис — поверх усіх ефектів (вогонь уламків має пріоритет 1) і без перевірки
## глибини: інакше полум'я перекривало б одні підписи, а інші лишались зверху.
const OVERLAY_PRIORITY: int = 10
## Позначки юніта (лічильник дронів, приціл, хрест, загрози) — інтерфейс, а не фарба на землі: серед
## прозорих вони після контурів зон і кілець дальності (BoardView.CONTOUR_PRIORITY), тож ні лінії, ні
## світла смуга кільця їх не перефарбовують; під смужкою здоров'я.
const MARK_PRIORITY: int = OVERLAY_PRIORITY - 2
## Фігур у відділенні; стоїть одна на кожну чверть HP, що лишилась (правило — Casualties у core).
const SQUAD_FIGURES: int = Casualties.SQUAD_FIGURES
const _FALL_SEC: float = 0.5
## Перекидання бійця, що впав: 0,2 с — помітно на справжній швидкості й не затримує хід.
const FALL_TIP_SEC: float = 0.2
const FALL_TIP_ANGLE: float = -1.45
## Знищена техніка зникає під спалахом, і саме тим кроком анімація закінчується:
## програвач одразу грає WreckLeft, тож уламки стають на тайл у тому самому кадрі, ще
## під кулею, а не після того, як дим розійшовся.
const KILL_HIDE_DELAY: float = 0.06

## Постріл і відповідь (§3.3.1): короткий поштовх силуету. Скарга власника —
## «атака у відповідь не відбувається»: вона відбувалась, але на дошці її було
## видно рівно як тихий стрибок HP-бара свого юніта, і найдорожче правило гри
## читалось як зламане. Це не снаряд (його ще нема), це мінімальний такт «цей
## юніт вистрілив» — і саме він відділяє відповідь від власного пострілу.
const _SHOT_PUNCH_SCALE: float = 1.18
const _SHOT_PUNCH_UP: float = 0.07
const _SHOT_PUNCH_DOWN: float = 0.13

## R14: хід чекає на гравця, не навпаки — поворот твінується, але лишається
## коротким, щоб не виглядав як затримка вводу.
const FACE_TURN_DURATION: float = 0.15
## Радіус дуги, якою юніт проходить поворот маршруту, у тайлах. 1 тайл = 8 м — у межах
## заокруглень доріг (RoadCourse, 6–14 м), тож техніка на дорозі йде її вигином.
const TURN_RADIUS: float = 1.0
## Хорд на чверть кола: ніс інтерполюється між ними, хорди лише тримають позицію на дузі.
const _ARC_SEGMENTS: int = 8

## Темп руху юніта за type_id (core/unit_types.gd): швидкість по пересіченій місцевості, км/год;
## розгін, м/с²; гальмування, м/с². Справжні величини: відділення йде бойовим кроком, гармату
## котить обслуга, легка техніка розганяється швидше за важку. Правил це не торкається.
const MOVE_PACE: Array[Vector3] = [
	Vector3(6.0, 1.5, 2.0),   # стрілецьке відділення
	Vector3(6.0, 1.5, 2.0),   # штурмове відділення
	Vector3(40.0, 1.8, 3.5),  # бронеавтомобіль
	Vector3(35.0, 1.6, 3.0),  # бронетранспортер
	Vector3(50.0, 2.2, 4.0),  # розвідувальна машина
	Vector3(30.0, 1.4, 3.0),  # середній танк
	Vector3(28.0, 1.3, 3.0),  # винищувач танків
	Vector3(35.0, 1.6, 3.0),  # легкий танк
	Vector3(25.0, 1.1, 2.5),  # важкий танк
	Vector3(3.0, 0.5, 1.0),   # польова гармата
	Vector3(3.0, 0.4, 0.8),   # гаубиця
	Vector3(30.0, 1.2, 3.0),  # інженерна машина
]
## Наскільки рух на екрані швидший за справжній. Усі юніти стиснуті однаково, тож їхні швидкості
## й розгони співвідносяться як у житті, а відділення не йде через тайл (8 м) п'ять секунд.
const MOVE_TIME_SCALE: float = 8.0
## Шлях (одиниці світу, тайли) на повний цикл ходи бійця — два кроки. Цикл без ковзання ступень — 0,17–0,18
## тайла, і з MOVE_TIME_SCALE це ~9 циклів за секунду, тобто мерехтіння. Крок на екрані довший: відділення на
## марші (~1,7 тайла/с) робить ~2,1 цикла (~4 кроки) за секунду — швидка хода, а розрахунок гармати (~0,8 тайла/с)
## — ~1 цикл, звичайна хода. Коротший крок дрібнить ногами (0,5 — ~6,7 кроку за секунду); ступні ковзають.
const WALK_STRIDE: float = 0.8
## Чинний крок ходи: WALK_STRIDE; знімки (tools/unit_shot.gd walkseq) підміняють його для порівняння.
static var walk_stride: float = WALK_STRIDE
## Прискорена гра (Engine.time_scale): до WALK_FADE_FROM ноги йдуть повністю, до WALK_FADE_TO хода згасає до
## нуля. Тап прискорює повтор ходу противника до 20×: там хода на секунду була б десятками циклів і ноги стробили б.
const WALK_FADE_FROM: float = 2.5
const WALK_FADE_TO: float = 8.0

## Абстрактні кольори гравців-плейсхолдерів (§2 — жодного реального прапора
## чи армії). Індекс — Unit.owner. Колір несе лише заливка смуги HP: юніти
## різняться власником за нею, корпус однаковий для всіх.
const PLAYER_COLORS: Array[Color] = [
	Color("3a6ea5"),
	Color("a54a3a"),
	Color("5a8a4a"),
]

## --- ЧАСОВИЙ ІНСТРУМЕНТ РОЗРОБНИКА (Task 2), почало ---------------------------------
## Примітиви-заступники (§1.5, коментар зверху файлу) не мають переду, який
## читається з фіксованого ізо-ракурсу так само однозначно, як читатиметься
## справжня модель — звідси скарга «де перед». Стрілка на даху корпусу —
## тимчасовий інструмент розробки, не ігрова інформація (є на кожному
## юніті, і своєму, і чужому, §3.13 — напрямок чужого юніта й так публічний).
##
## Одна точка вимкнення, а не вкраплення по коду: щоб прибрати стрілку,
## коли з'являться справжні моделі, досить (а) поставити прапорець нижче в
## false, або (б) видалити геть увесь цей блок разом із єдиним місцем, де
## стрілку будують і додають на дошку, — у _build_silhouette() нижче.
const _DEBUG_SHOW_FACING_ARROW: bool = false

## Яскравий, ненатуральний магента — свідомо поза палітрою решти юніта
## (кольори гравців лише на смузі HP, інженер — жовтий, ствол —
## темний метал), щоб стрілка ніколи не «зливалась із корпусом» і не
## читалась як щось ігрове. Той самий дух, що й «текстура відсутня» магента
## в інших рушіях — колір, який кричить «це заступник».
const _DEBUG_ARROW_COLOR: Color = Color("ff26d6")

## Трохи вище даху корпусу (уникнути z-fighting граней), і однозначно нижче
## HpBar (y=0.55) / HpLabel (y=0.65) / DroneIcon (y=0.8) з unit_view.tscn —
## стрілка не має перекривати жоден із них.
const _DEBUG_ARROW_Y_OFFSET: float = 0.02
## --- ЧАСОВИЙ ІНСТРУМЕНТ РОЗРОБНИКА (Task 2), кінець блоку констант -------------------

## Колір прицілу: тепле «сюди прилетить», яке не плутається ні з золотом і червоним зон руху, ні з
## холодними кільцями огляду.
const _CROSSHAIR_COLOR: Color = Color("ff7a4a")
## Заборонена ціль дрона (§3.13): хрест, а не приціл, і інший колір — «сюди не можна»
## мусить читатись інакше, ніж «сюди прилетить».
const _FORBIDDEN_COLOR: Color = Color("d23c3c")
## Позначки огляду (§3.13) — кольори відповідних кілець, щоб читались як «у цьому кільці».
const _THREAT_COLOR: Color = TargetOverlay.GUN_RING_COLOR
const _DRONE_THREAT_COLOR: Color = TargetOverlay.DRONE_RING_COLOR

## Поточний факінг (0..7, порядок Board.DIRS_8). Читається ззовні для UI цілей.
var facing: int = 0
## Юніт гине (play_destroyed): дим довкола вже не береже його як сусіда (BattleFx).
var destroyed: bool = false

@onready var _silhouette: Node3D = $Silhouette
@onready var _crosshair: Sprite3D = $Crosshair
@onready var _forbidden: Sprite3D = $Forbidden
@onready var _threatened: Sprite3D = $Threatened
@onready var _drone_threatened: Sprite3D = $DroneThreatened
@onready var _hp_bar: Sprite3D = $HpBar
@onready var _hp_label: Label3D = $HpLabel
@onready var _drone_icon: Sprite3D = $DroneIcon

var _hull_material: Material
## Юніт стоїть на мосту: гармата — у похідному положенні (UnitSilhouettes.travel_mesh).
var _travel_pose: bool = false
## Тіло — модель GLB (а не коробки): лише її шейдер крутить колеса й траки за пройденим шляхом.
var _has_model: bool = false
## Пройдений шлях в одиницях світу: від нього колеса й траки моделі крутяться в такт руху.
var _travel: float = 0.0
## Шлях за id юніта: дошка перебудовує вузли після кожної дії, і новий вузол інакше повертав би
## колеса в нульове положення одразу після руху.
static var _travel_by_unit: Dictionary = {}
## Бійці відділення чи розрахунку йдуть (сітка ходи, UnitSilhouettes.unit_walks): лише всередині move_along.
var _walking: bool = false
## Амплітуда ходи — частка маршової швидкості: ноги сходяться на розгоні й гальмуванні, у спокої рівно 0.
var _walk_amp: float = 0.0
## Пройдені цикли ходи від початку руху (шейдер — `walk_cycle`). Крок ділиться на Engine.time_scale: у
## прискореному повторі ноги переступають у справжніх секундах так само часто, як у звичайному ході.
var _walk_cycle: float = 0.0
var _unit_id: int = -1
var _type_id: int = 0
var _owner: int = 0
var _standing: int = 0
## Розкладка місць відділення (`UnitSilhouettes.pick_layout()`); її ж бере тінь-контакт під ногами.
var _layout: int = 0
var _drones_left: int = 0
## Останнє показане співвідношення HP. Джерело правди замість колишнього
## _hp_bar.scale.x — заливка тепер намальована ВСЕРЕДИНІ текстури, тож
## масштаб вузла більше нічого про HP не каже.
var _hp_ratio: float = 1.0
## Живий твін останнього face(); тримаємо посилання, щоб наступний виклик
## міг убити цей замість того, щоб два твіни змагались за rotation_degrees.y.
var _face_tween: Tween
## Напрям (кроки по 45°), з яким збудований меш відділення: поворот фігур у ній.
var _built_face: int = 0
## Фігури, що зараз перекидаються, за місцем: їх веде aim_tips().
var _tipping: Dictionary = {}
## Скільки разів bind запланував прогрів мешів напрямів (тести: повторний bind складу, що вже в кеші, — не планує).
var _warm_scheduled: int = 0
## Половини основи корпусу (x — ширина, y — довжина): по її кутах юніт ставиться на схил.
var _half_base: Vector2 = Vector2.ZERO
## Кут повороту, для якого востаннє рахувався нахил; NAN — ще не ставився.
var _posed_yaw: float = NAN
## Техніка нахиляється за схилом; відділення на одній основі лишається рівним.
var _tilts: bool = true


func _ready() -> void:
	# Кадр потрібен лише поки твін крутить юніт (див. _process).
	set_process(false)
	# Заступники текстур: суцільний колір замість реального арту, той самий
	# підхід, що й нейтральні кольори-плейсхолдери мін (MineLayer). HP-смуга сюди не
	# входить — її текстуру повністю володіє set_hp(), який і так кличеться
	# з кожного bind().
	_hp_bar.pixel_size = HP_BAR_PIXEL_SIZE
	_drone_icon.texture = drone_texture(_MAX_DRONES)
	# Росте й меншає разом зі смугою HP і стоїть над числом HP (`DRONE_ICON_OFFSET`): число дронів читається
	# як число саме цього відділення, а не сусіда.
	_drone_icon.fixed_size = false
	_drone_icon.pixel_size = DRONE_ICON_PIXEL
	_drone_icon.position.y = _hp_label.position.y
	_drone_icon.offset = DRONE_ICON_OFFSET
	_drone_icon.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	# Значки й смуга — інтерфейс, не тіло: у проході тіней кожен з них був би ще одним викликом.
	for n: GeometryInstance3D in [_crosshair, _forbidden, _threatened, _drone_threatened, _hp_bar, _hp_label, _drone_icon]:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n: SpriteBase3D in [_drone_icon, _crosshair, _forbidden, _threatened, _drone_threatened]:
		n.render_priority = MARK_PRIORITY
	# Розчинена крона пише глибину (проходить лише найближча поверхня) — значок дронів поверх неї, як смуга.
	_drone_icon.no_depth_test = true
	for n: Node in [_hp_bar, _hp_label]:
		n.set("no_depth_test", true)
		n.set("render_priority", OVERLAY_PRIORITY)
	_hp_label.outline_render_priority = OVERLAY_PRIORITY - 1
	# Форма — біла, колір дає modulate (той самий прийом, що й у HP-барі вище):
	# одне місце, де живе _CROSSHAIR_COLOR, і його видно в інспекторі.
	_crosshair.texture = _crosshair_texture()
	_crosshair.modulate = _CROSSHAIR_COLOR
	_forbidden.texture = _cross_texture()
	_forbidden.modulate = _FORBIDDEN_COLOR
	_threatened.texture = _crosshair_texture()
	_threatened.modulate = _THREAT_COLOR
	_drone_threatened.texture = _diamond_texture()
	_drone_threatened.modulate = _DRONE_THREAT_COLOR


func bind(unit: Unit) -> void:
	position = IsoCameraRig.cell_to_world(unit.pos)
	_type_id = unit.type_id
	_unit_id = unit.id
	_travel = _travel_by_unit.get(unit.id, 0.0)
	_owner = unit.owner
	_travel_pose = _travel_pose_at(unit.pos)
	_build_silhouette(unit.type_id, unit.owner)
	_tilts = UnitTypes.is_vehicle(UnitTypes.get_type(unit.type_id)["unit_class"])
	# Свіжий вузол (чи перебудований battle_screen._rebuild_units_for_active_player)
	# не має попередньої орієнтації, з якої мало б сенс анімувати «доведення» —
	# твінований face() тут дав би видиме crank-довертання щоразу, коли дошка
	# перебудовується. Миттєве виставлення, не face().
	_set_facing_instant(unit.facing)
	_pose(position)
	set_hp(unit.hp, unit.max_hp())
	set_drones(unit.drones_left)
	# Лише коли меші цього складу (стоячі, труби, розкладка) ще не злиті, і кадром пізніше: перебудова
	# виглядів іде після кожного пакета, і злиття восьми сіток просто в мить падіння бійця — зайвий ривок.
	var far: int = posmod(_built_face + 4, 8)
	if _has_figures() and not (UnitSilhouettes.merged_cached(_type_id, _standing, _set_id(), _drones_left, _layout, far)
			and UnitSilhouettes.merged_cached(_type_id, _standing, _set_id(), _drones_left, _layout, far, true)):
		_warm_scheduled += 1
		_warm_faces.call_deferred()
	# Свіжий (чи перебудований) вузол не є ціллю жодного прев'ю: прев'ю живе в
	# InputController і перебудову не переживає — лишити приціл увімкненим
	# означало б показувати намір, якого вже немає.
	set_targeted(false)
	set_forbidden(false)
	_put_on_unit_layer(self)
	# Плями стежать за вже виставленим поворотом і позою, тож реєструються наприкінці bind().
	if contacts != null:
		if _contact_on:
			contacts.track(self)
		else:
			contacts.untrack(self)
	if hp_bars != null:
		# Спрайт лишається вузлом стану (текстура, видимість), а малює смугу спільний MultiMesh.
		_hp_bar.layers = 0
		hp_bars.track(self)


## Силует перебудовується на кожен bind(), тож шар ставиться після нього.
static func _put_on_unit_layer(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers = 1 << (UNIT_LAYER - 1)
	for child: Node in node.get_children():
		_put_on_unit_layer(child)


## Твін по шляху, повертає tween.finished. AP і туман сюди не заглядають —
## контролер вирішує, коли рухати, view лише показує вже прийняте рішення.
##
## Юніт їде кривою, а не ламаною через центри клітинок: прямі ділянки, а на кожному
## повороті маршруту — дуга радіуса TURN_RADIUS, дотична до обох відрізків. Так машина
## на дорозі повторює її заокруглення, а не стає й не крутиться на перехресті. Ніс
## дивиться вздовж дотичної. Дуга лишається в клітинках маршруту: вона огинає центр
## діагональної клітинки на відстані радіуса, тож у сусідню клітинку не заходить.
## Сходинку з одиничних кроків юніт проходить навскіс, однією прямою.
##
## На місці юніт довертається лише перед стартом, коли перший крок іде не туди, куди він
## дивиться: розворот на 180° дугою — це задній хід або петля по чужих клітинках.
##
## final_facing — останнє слово: фейсинг, який вирішив core/, а не здогад вигляду з path.
## Якщо він інший, ніж напрямок останнього кроку, юніт довертається на місці в кінці.
## -1 (типово) — орієнтація лишається такою, якою її поставив останній крок.
##
## on_step(i) — у мить, коли юніт доїхав до path[i] (на повороті — до точки кривої,
## найближчої до центру клітинки): те, що core/ вирішило на цьому кроці (знахідка
## укриття), показується тут, а не після всього шляху. Колбек живе в цьому ж твіні.
##
## accel і brake — розгін і гальмування в тайлах за секунду², на всю криву, а не на кожен
## тайл: юніт рушає й спиняється поступово, а коротким шляхом не встигає розігнатися.
## 0 — без розгону, рівно тайл за duration_per_step від старту до кінця.
func move_along(path: Array[Vector2i], duration_per_step: float, final_facing: int = -1,
		on_step: Callable = Callable(), on_enter: Callable = Callable(),
		accel: float = 0.0, brake: float = 0.0) -> Signal:
	# Той самий власник rotation_degrees.y, що й face(): живий твін повороту вбиваємо, а
	# цей зберігаємо, щоб наступний face() убив уже його.
	if _face_tween != null and _face_tween.is_valid():
		_face_tween.kill()
	# Убитий хід не поставить бійців у спокій сам; новий хід починає з нуля амплітуди й циклу.
	_set_walking(false)
	var tween: Tween = create_tween()
	_face_tween = tween
	set_process(true)
	if path.is_empty():
		# Твін без жодного кроку міг би ніколи не подати finished.
		tween.tween_interval(0.0)
		return tween.finished
	_set_walking(true)

	var start_cell: Vector2i = IsoCameraRig.world_to_cell(position)
	var pts: Array[Vector2] = [Vector2(position.x, position.z)]
	for cell: Vector2i in path:
		var w: Vector3 = IsoCameraRig.cell_to_world(cell)
		pts.append(Vector2(w.x, w.z))
	var n: int = pts.size()
	# Опорна ламана. Самотній кут маршруту лишається вершиною. Кут, сусідній крок якого —
	# теж кут (сходинка, зсув на одну смугу), зрізаний між серединами ребер: сходинка
	# стає однією діагоналлю, а не змійкою дуг, що смикала б ніс щопівтайла. Діагональ
	# через середини ребер не торкається кутів клітинок, тож лишається в маршруті.
	# Розвороту на 180° посеред шляху не буває: шлях — найкоротший (Pathing.path_to).
	var corner := PackedByteArray()
	corner.resize(n + 1)
	for k in range(1, n - 1):
		if absf((pts[k] - pts[k - 1]).normalized().dot((pts[k + 1] - pts[k]).normalized())) < 0.01:
			corner[k] = 1
	var q := PackedVector2Array([pts[0]])
	for k in range(1, n):
		if corner[k] == 1 and (corner[k - 1] == 1 or corner[k + 1] == 1):
			_push(q, pts[k].lerp(pts[k - 1], 0.5))
			_push(q, pts[k].lerp(pts[k + 1], 0.5))
		else:
			_push(q, pts[k])

	# Кожен злам ламаної — дуга радіуса TURN_RADIUS, дотична до обох відрізків; відрізок
	# між двома дугами ділиться навпіл, і на тісному місці радіус менший.
	var m: int = q.size()
	var turn := PackedFloat32Array()
	turn.resize(m)
	var tl := PackedFloat32Array()
	tl.resize(m)
	for k in range(1, m - 1):
		turn[k] = (q[k] - q[k - 1]).angle_to(q[k + 1] - q[k])
		var t: float = TURN_RADIUS * tan(absf(turn[k]) * 0.5)
		t = minf(t, q[k].distance_to(q[k - 1]) * (0.5 if k > 1 else 1.0))
		tl[k] = minf(t, q[k].distance_to(q[k + 1]) * (0.5 if k < m - 2 else 1.0))

	# Дотична в кожній вершині — точна: на прямій це її напрям, на дузі — дотична кола.
	# Ніс між вершинами інтерполюється, тож не скаче сходинками по хордах.
	var line := PackedVector2Array([q[0]])
	var acc := PackedFloat32Array([0.0])
	var tangents := PackedVector2Array([(q[1] - q[0]).normalized()])
	for k in range(1, m):
		var d_in: Vector2 = (q[k] - q[k - 1]).normalized()
		var entry: Vector2 = q[k] - d_in * tl[k]
		_extend(line, acc, tangents, entry, d_in)
		if tl[k] <= 0.0:
			continue
		var r: float = tl[k] / tan(absf(turn[k]) * 0.5)
		var centre: Vector2 = entry + d_in.rotated(signf(turn[k]) * PI * 0.5) * r
		var segs: int = maxi(1, ceili(_ARC_SEGMENTS * absf(turn[k]) / (PI * 0.5)))
		for j in range(1, segs + 1):
			var a: float = turn[k] * float(j) / segs
			_extend(line, acc, tangents, centre + (entry - centre).rotated(a), d_in.rotated(a))

	# Клітинка шляху «досягнута» в найближчій до її центру точці кривої.
	var stations := PackedFloat32Array()
	var seg: int = 1
	for i in path.size():
		var c: Vector2 = pts[i + 1]
		var best: float = INF
		var best_s: float = 0.0
		var best_seg: int = seg
		for j in range(seg, line.size()):
			var ab: Vector2 = line[j] - line[j - 1]
			var u: float = clampf((c - line[j - 1]).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var dist: float = c.distance_squared_to(line[j - 1] + ab * u)
			if dist < best - 1e-9:
				best = dist
				best_s = acc[j - 1] + (acc[j] - acc[j - 1]) * u
				best_seg = j
		seg = best_seg
		stations.append(maxf(best_s, stations[i - 1] if i > 0 else 0.0))
	stations[stations.size() - 1] = acc[acc.size() - 1]

	# Твін ще не виконався в момент побудови графа — кут доводиться передбачати, а не
	# перечитувати властивість (той самий прийом найкоротшої дельти, що й у face()).
	var predicted: float = rotation_degrees.y
	var start_delta: float = wrapf(_yaw_of(tangents[0]) - predicted, -180.0, 180.0)
	if absf(start_delta) > 0.01:
		tween.tween_property(self, "rotation_degrees:y", predicted + start_delta, FACE_TURN_DURATION)
	predicted += start_delta
	for t: Vector2 in tangents:
		predicted += wrapf(_yaw_of(t) - predicted, -180.0, 180.0)

	# Без розгону твін веде саму відстань рівним ходом; з розгоном — час, а відстань із нього
	# рахує профіль. Твін-сегменти лишаються по клітинках, а розгін — один на всю криву.
	var steady: bool = accel <= 0.0 and brake <= 0.0
	var prof: PackedFloat32Array = _pace_profile(acc[acc.size() - 1], 1.0 / duration_per_step, accel, brake)
	var follow: Callable = _follow.bind(line, acc, tangents) if steady else _follow_at_time.bind(prof, 1.0 / duration_per_step, line, acc, tangents)
	var key: Callable = func(s: float) -> float: return s if steady else _time_at(prof, s)
	var span: Callable = func(a: float, b: float) -> float:
		return duration_per_step * (b - a) if steady else _time_at(prof, b) - _time_at(prof, a)
	var from_s: float = 0.0
	var posed: bool = _travel_pose
	for i in path.size():
		# Корпус торкається опор клітинки, щойно ніс входить у неї: на кривій — за PropLayer.BAND_NOSE (ніс корпусу) до першої точки
		# всередині квадрата клітинки, а не в рівномірний момент кроку.
		var enter_s: float = clampf(_enter_station(line, acc, pts[i + 1]) - PropLayer.BAND_NOSE, from_s, stations[i])
		# Гармата міняє положення на межі тайла: на міст — зі зведеними станинами, з мосту — з розведеними.
		var deck: bool = _travel_pose_at(path[i])
		var switch: bool = deck != posed
		if on_enter.is_valid() or switch:
			if enter_s > from_s:
				tween.tween_method(follow, key.call(from_s), key.call(enter_s), span.call(from_s, enter_s))
			if switch:
				tween.tween_callback(_set_travel_pose.bind(deck))
				posed = deck
			if on_enter.is_valid():
				tween.tween_callback(on_enter.bind(path[i - 1] if i > 0 else start_cell, path[i]))
			from_s = enter_s
		# Час іде вздовж кривої, а не по клітинках: дуга коротша за ламану, і крок через неї теж.
		tween.tween_method(follow, key.call(from_s), key.call(stations[i]), span.call(from_s, stations[i]))
		if on_step.is_valid():
			tween.tween_callback(on_step.bind(i))
		from_s = stations[i]
	# Дійшли — стоять: поворот на місці в кінці бійці роблять уже в позі спокою.
	tween.tween_callback(_set_walking.bind(false))

	var before_last: Vector2i = path[path.size() - 2] if path.size() > 1 else start_cell
	facing = Board.facing_towards(before_last, path[path.size() - 1])
	if final_facing >= 0 and final_facing != facing:
		var end_delta: float = wrapf(_degrees_for_facing(final_facing) - predicted, -180.0, 180.0)
		tween.tween_property(self, "rotation_degrees:y", predicted + end_delta, FACE_TURN_DURATION)
		facing = final_facing
	return tween.finished


## Темп руху цього юніта для move_along: [секунд на тайл, розгін, гальмування] — у тайлах і секундах
## екрана, з MOVE_PACE через MOVE_TIME_SCALE.
func move_pace() -> Vector3:
	var p: Vector3 = MOVE_PACE[_type_id]
	var k: float = MOVE_TIME_SCALE / GroundSurface.METRES_PER_TILE
	return Vector3(3.6 / (p.x * k), p.y * k * MOVE_TIME_SCALE, p.z * k * MOVE_TIME_SCALE)


## Профіль швидкості на кривій довжини length: розгін accel до v, рівний хід, гальмування brake.
## Коротка крива не дає вийти на v — пік нижчий, і розгін одразу переходить у гальмування.
## [пік, 1/розгін, 1/гальмування, довжина розгону, початок гальмування, кінець розгону (с),
## початок гальмування (с), кінець (с), довжина]. Нульовий розгін чи гальмування — миттєві.
static func _pace_profile(length: float, v: float, accel: float, brake: float) -> PackedFloat32Array:
	var inv_a: float = 1.0 / accel if accel > 0.0 else 0.0
	var inv_b: float = 1.0 / brake if brake > 0.0 else 0.0
	var vp: float = v
	if inv_a + inv_b > 0.0:
		vp = minf(v, sqrt(maxf(2.0 * length / (inv_a + inv_b), 1e-12)))
	var d_a: float = 0.5 * vp * vp * inv_a
	var d_b: float = 0.5 * vp * vp * inv_b
	var t_a: float = vp * inv_a
	var t_b: float = t_a + maxf(length - d_a - d_b, 0.0) / vp
	return PackedFloat32Array([vp, inv_a, inv_b, d_a, length - d_b, t_a, t_b, t_b + vp * inv_b, length])


## Мить, коли юніт на відстані s від старту кривої (профіль — _pace_profile).
static func _time_at(prof: PackedFloat32Array, s: float) -> float:
	if s < prof[3]:
		return sqrt(maxf(2.0 * s * prof[1], 0.0))
	if s <= prof[4]:
		return prof[5] + (s - prof[3]) / prof[0]
	return prof[7] - sqrt(maxf(2.0 * (prof[8] - s) * prof[2], 0.0))


## Відстань від старту кривої в мить t — обернене до _time_at.
static func _distance_at(prof: PackedFloat32Array, t: float) -> float:
	if t < prof[5]:
		return 0.5 * prof[0] * t * t / prof[5]
	if t <= prof[6] or prof[2] == 0.0:
		return minf(prof[3] + (t - prof[5]) * prof[0], prof[8])
	var r: float = maxf(prof[7] - t, 0.0)
	return clampf(prof[8] - 0.5 * prof[0] * r * r / (prof[7] - prof[6]), 0.0, prof[8])


## Швидкість у мить t (профіль — _pace_profile): похідна _distance_at.
static func _speed_at(prof: PackedFloat32Array, t: float) -> float:
	if t < prof[5]:
		return prof[0] * t / prof[5]
	if t <= prof[6] or prof[2] == 0.0:
		return prof[0]
	return prof[0] * maxf(prof[7] - t, 0.0) / (prof[7] - prof[6])


## `cruise` — маршова швидкість (тайлів за секунду): амплітуда ходи — частка від неї.
func _follow_at_time(t: float, prof: PackedFloat32Array, cruise: float, line: PackedVector2Array, acc: PackedFloat32Array,
		tangents: PackedVector2Array) -> void:
	_follow(_distance_at(prof, t), line, acc, tangents, clampf(_speed_at(prof, t) / cruise, 0.0, 1.0))


## Довжина шляху до першої точки кривої всередині квадрата клітинки з центром c (1 × 1 тайл).
static func _enter_station(line: PackedVector2Array, acc: PackedFloat32Array, c: Vector2) -> float:
	for j in range(1, line.size()):
		var ab: Vector2 = line[j] - line[j - 1]
		var steps: int = maxi(1, ceili(ab.length() / 0.05))
		for k in range(steps + 1):
			var p: Vector2 = line[j - 1] + ab * (float(k) / steps)
			if absf(p.x - c.x) <= 0.5 and absf(p.y - c.y) <= 0.5:
				return acc[j - 1] + ab.length() * (float(k) / steps)
	return acc[acc.size() - 1]


## Додає вершину до опорної ламаної: збіг із попередньою відкидає, а продовження того
## самого відрізка зливає з ним, щоб дуги ставали лише на справжніх зламах.
static func _push(q: PackedVector2Array, p: Vector2) -> void:
	var last: int = q.size() - 1
	if q[last].distance_to(p) < 1e-4:
		return
	if last > 0 and absf((q[last] - q[last - 1]).normalized().cross((p - q[last]).normalized())) < 1e-4 \
			and (q[last] - q[last - 1]).dot(p - q[last]) > 0.0:
		q[last] = p
		return
	q.append(p)


## Додає вершину до кривої руху разом із довжиною шляху до неї й дотичною в ній. Вершина,
## що майже збігається з попередньою, заміняє її: кінець дуги лягає точно в центр клітинки,
## а не за похибку обертання від нього, і нульових відрізків без напрямку не буває.
static func _extend(line: PackedVector2Array, acc: PackedFloat32Array, tangents: PackedVector2Array,
		p: Vector2, tangent: Vector2) -> void:
	var last: int = line.size() - 1
	if line[last].distance_to(p) < 1e-4:
		if last > 0:
			line[last] = p
			acc[last] = acc[last - 1] + line[last - 1].distance_to(p)
			tangents[last] = tangent
		return
	line.append(p)
	acc.append(acc[last] + line[last].distance_to(p))
	tangents.append(tangent)


## Кут вузла для напрямку в площині XZ (x, z): ніс — це -Z, північ — кут 0.
static func _yaw_of(d: Vector2) -> float:
	return rad_to_deg(atan2(-d.x, -d.y))


## Точка кривої на відстані s від старту: XZ — з кривої, висота й нахил — з рельєфу під
## юнітом (а не пряма між центрами клітинок, що протикала б горб). `walk` — амплітуда ходи бійців.
func _follow(s: float, line: PackedVector2Array, acc: PackedFloat32Array, tangents: PackedVector2Array, walk: float = 1.0) -> void:
	var last: int = line.size() - 1
	var i: int = clampi(acc.bsearch(s), 1, last)
	var t: float = clampf((s - acc[i - 1]) / (acc[i] - acc[i - 1]), 0.0, 1.0)
	var p: Vector2 = line[last] if s >= acc[last] else line[i - 1].lerp(line[i], t)
	var d: Vector2 = tangents[i - 1].lerp(tangents[i], t)
	rotation_degrees.y += wrapf(_yaw_of(d) - rotation_degrees.y, -180.0, 180.0)
	# Лише в плані: висота рельєфу під юнітом не є шляхом ні коліс, ні ніг.
	var step: float = Vector2(p.x - position.x, p.y - position.z).length()
	if _has_model:
		_travel += step
		_travel_by_unit[_unit_id] = _travel
		(_silhouette.get_node("Hull") as GeometryInstance3D).set_instance_shader_parameter("travel", _travel)
	if _walking:
		var speedup: float = maxf(Engine.time_scale, 1.0)
		_walk_cycle += step / (walk_stride * speedup)
		_walk_amp = walk * clampf((WALK_FADE_TO - speedup) / (WALK_FADE_TO - WALK_FADE_FROM), 0.0, 1.0)
		_apply_walk()
	_pose(Vector3(p.x, 0.0, p.y))


## Твін повороту крутить лише кут вузла; нахил залежить від нього, тож іде слідом. Кадр
## вмикають face() і move_along() і вимикає перший кадр після кінця твіна.
func _process(_delta: float) -> void:
	if rotation.y != _posed_yaw:
		_pose(position)
	# Фігури повертаються разом із вузлом — і посеред руху (move_along веде той самий твін), а не
	# ривком наприкінці: щойно кут перейшов у сусідні 45°, ставимо меш того напряму (кеш за напрямом).
	if _has_figures() and posmod(roundi(rad_to_deg(rotation.y) / 45.0), 8) != _built_face:
		_set_standing(_standing)
	_hold_slots()
	if _face_tween == null or not _face_tween.is_running():
		set_process(false)


## Місця бійців стоять у світі, а не повертаються з відділенням: вузол меша крутиться назад на кут вузла. Меш
## повертає бійців лише сходинками по 45° (кеш за напрямом), тож сітці ходи шейдер довертає кожного бійця довкола
## його точки на землі на решту кута (`walk_turn`): на повороті маршруту й на розвороті перед рухом бійці
## повертаються плавно, а ноги не перескакують на межі сходинки. Сітка спокою так і повертається сходинками.
func _hold_slots() -> void:
	if not _has_figures():
		return
	var hull := _silhouette.get_node("Hull") as MeshInstance3D
	hull.rotation.y = -rotation.y
	var built: float = deg_to_rad(_degrees_for_facing(_face_index_of(_built_face)))
	hull.set_instance_shader_parameter("walk_turn", wrapf(rotation.y - built, -PI, PI) if _walking and UnitSilhouettes.walks(hull.mesh) else 0.0)


## Індекс напряму (0–7) з кута вузла в градусах, кратних 45°, — той самий, що в UnitView._degrees_for_facing.
func _face_index_of(step: int) -> int:
	for f in 8:
		if posmod(roundi(_degrees_for_facing(f) / 45.0), 8) == step:
			return f
	return 0


## Ставить юніт у точці `at` на рельєф усією основою. Нахил — лише в силуеті, тангаж і
## крен у його власних осях: кут вузла навколо Y лишається напрямом (§3.4), а ніс у плані
## дивиться туди ж, куди й без нахилу. Висота — найменша, за якої жоден кут основи і
## центр не входять у ґрунт; на схилі, крутішому за MAX_TILT_DEG, нижній край висить.
## Відділення не нахиляється: фігури на одній основі завалювались би разом із нею.
func _pose(at: Vector3) -> void:
	_posed_yaw = rotation.y
	var th: TerrainHeight = TerrainHeight.active
	if th == null:
		position = Vector3(at.x, 0.0, at.z)
		_silhouette.rotation = Vector3.ZERO
		return
	var cell: Vector2i = IsoCameraRig.world_to_cell(at)
	var deck: float = th.deck_y(cell)
	if deck > th.at(float(cell.x), float(cell.y)) + 0.001:
		# Міст: настил рівний, а рельєф під ним — русло. Відділення й тут опущене на `SQUAD_SINK`: ступні
		# бійців — на 0,05 над його початком, інакше вони висіли б над настилом.
		position = Vector3(at.x, deck - (0.0 if _tilts else SQUAD_SINK), at.z)
		_silhouette.rotation = Vector3.ZERO
		return
	if not _tilts:
		position = Vector3(at.x, th.at(at.x, at.z) - SQUAD_SINK, at.z)
		_silhouette.rotation = Vector3.ZERO
		return
	var yaw := Basis(Vector3.UP, rotation.y)
	var corners: Array[Vector3] = []
	var h: Array[float] = []
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var c := Vector3(_half_base.x * sx, 0.0, _half_base.y * sz)
			var w: Vector3 = at + yaw * c
			corners.append(c)
			h.append(th.at(w.x, w.z))
	# Порядок кутів: (-x,-z), (-x,+z), (+x,-z), (+x,+z); ніс — це -Z.
	var limit: float = deg_to_rad(MAX_TILT_DEG)
	var pitch: float = 0.0
	var roll: float = 0.0
	if _half_base.y > 0.0:
		pitch = atan(((h[0] + h[2]) - (h[1] + h[3])) / (4.0 * _half_base.y))
	if _half_base.x > 0.0:
		roll = atan(((h[2] + h[3]) - (h[0] + h[1])) / (4.0 * _half_base.x))
	_silhouette.rotation = Vector3(clampf(pitch, -limit, limit), 0.0, clampf(roll, -limit, limit))
	var tilt: Basis = _silhouette.basis
	var y: float = th.at(at.x, at.z)
	for c: Vector3 in corners:
		# Нахилений кут зсувається в плані (cos < 1), тож ґрунт беремо під ним, а не під
		# рівним: на крутому березі різниця — кілька сантиметрів, і кут інакше тоне.
		var tc: Vector3 = tilt * c
		var w: Vector3 = at + yaw * tc
		y = maxf(y, th.at(w.x, w.z) - tc.y)
	position = Vector3(at.x, y, at.z)


## R14: поворот твінується, а не клацає миттєво — «Твіни руху й повороту»
## (Task 2.4, Step 2) називає поворот окремо від руху, і атмосфера (§1.4) не
## терпить дерев'яного корпусу. Гравець на це не чекає (сигнатура лишається
## void, виклик fire-and-forget), тож твін лишається коротким.
func face(direction: int) -> void:
	assert(direction >= 0 and direction < 8, "напрямок поза межами 8 фейсингів: %d" % direction)
	facing = direction
	var current: float = rotation_degrees.y
	var target: float = _degrees_for_facing(direction)
	# Найкоротший шлях, не абсолютний кут: з 350° у 10° крутимось на +20°,
	# а не в обхід на -340°. Стандартна формула найкоротшої дельти кута.
	var delta: float = fposmod(target - current + 180.0, 360.0) - 180.0

	# Другий face() під час першого — це заміна, а не перегони: попередній
	# твін вбиваємо, інакше обидва тягнутимуть той самий rotation_degrees.y.
	if _face_tween != null and _face_tween.is_valid():
		_face_tween.kill()
	# Убитий твін ходу вже не поставить бійців у спокій сам.
	_set_walking(false)
	_face_tween = create_tween()
	_face_tween.tween_property(self, "rotation_degrees:y", current + delta, FACE_TURN_DURATION)
	set_process(true)


## Виправлення 1: bind() кличе це замість face() — щойно створений (чи
## перебудований) вузол не має орієнтації, з якої мало б сенс довертатись, і
## гасить будь-який живий _face_tween, щоб не лишити два джерела правди для
## rotation_degrees.y.
func _set_facing_instant(direction: int) -> void:
	assert(direction >= 0 and direction < 8, "напрямок поза межами 8 фейсингів: %d" % direction)
	if _face_tween != null and _face_tween.is_valid():
		_face_tween.kill()
	_set_walking(false)
	facing = direction
	rotation_degrees.y = _degrees_for_facing(direction)


## Миттєво, без твінів: сцена перебудовує ВСІ вузли юнітів після кожної дії
## (див. коментар у bind()), тож анімована смуга щоразу починала б з нуля.
func set_hp(hp: int, max_hp: int) -> void:
	var ratio: float = 0.0
	if max_hp > 0:
		ratio = clampf(float(hp) / float(max_hp), 0.0, 1.0)
	_hp_ratio = ratio
	# Текстура кешована за шириною заливки й власником (скінченна множина).
	_hp_bar.texture = _hp_bar_texture(ratio, _owner)
	# Білий: колір тепер живе всередині текстури (рамка, тло й заливка мають
	# кожен свій), і modulate поверх нього перефарбував би й рамку теж.
	_hp_bar.modulate = Color.WHITE
	_hp_label.text = "%d/%d" % [hp, max_hp]
	_set_standing(Casualties.figures(hp, max_hp))


## Єдине джерело правди про показане HP — для UI й тестів. Колишнє
## _hp_bar.scale.x більше нічого не означає (§бриф, скарга власника).
func hp_ratio() -> float:
	return _hp_ratio


## Рамка (1 px по периметру), темне тло всередині й заливка від ЛІВОГО краю
## завширшки ratio — одна текстура, один спрайт. Заливка росте зліва
## направо, як у референсі; старий scale.x стискав смугу до центру.
static func _hp_bar_texture(ratio: float, owner: int = 0) -> ImageTexture:
	var fill_width: int = _hp_fill(ratio)
	# Ключ — ширина заливки й власник: колір заливки — його, тож без власника в ключі
	# юніти двох гравців ділили б одну текстуру.
	var key: Array = ["hp", fill_width, owner % PLAYER_COLORS.size()]
	if not _texture_cache.has(key):
		_texture_cache[key] = ImageTexture.create_from_image(hp_bar_image(fill_width, owner))
	return _texture_cache[key]


## Ширина заливки в пікселях для співвідношення HP.
static func _hp_fill(ratio: float) -> int:
	return roundi(float(_HP_BAR_SIZE.x - 2) * ratio)


## Колір заливки смуги власника. Світліший за колір гравця: на темному тлі смуги синій і
## червоний давали контраст ~2:1 і тонули на мокрій землі та асфальті.
static func hp_fill_color(owner: int) -> Color:
	return PLAYER_COLORS[owner % PLAYER_COLORS.size()].lerp(Color.WHITE, _HP_FILL_LIFT)


## Малюнок смуги з заливкою завширшки `fill_width` пікселів: рамка, тло й заливка кольору власника.
static func hp_bar_image(fill_width: int, owner: int = 0) -> Image:
	var inner := Rect2i(Vector2i.ONE, _HP_BAR_SIZE - Vector2i(2, 2))
	var image := Image.create(_HP_BAR_SIZE.x, _HP_BAR_SIZE.y, false, Image.FORMAT_RGBA8)
	image.fill(_HP_BAR_FRAME_COLOR)
	image.fill_rect(inner, _HP_BAR_BACK_COLOR)
	if fill_width > 0:
		image.fill_rect(Rect2i(inner.position, Vector2i(fill_width, inner.size.y)), hp_fill_color(owner))
	return image


## §3.9: залишок дронів публічний — показується на будь-якому видимому
## загоні для будь-якого гравця, тож метод свідомо не питає й не знає, чий
## це юніт.
func set_drones(count: int) -> void:
	_drones_left = clampi(count, 0, _MAX_DRONES)
	_drone_icon.visible = _drones_left > 0
	_drone_icon.texture = drone_texture(_drones_left)
	# Скільки дронів, стільки труб на спинах: пущений дрон знімає трубу з відділення.
	_set_standing(_standing)


## Ціль прев'ю пострілу, яке гравець ще не підтвердив (§3.13): вузол лише
## вмикає позначку, ніколи не вирішує, чи він ціль. Рішення приходить готовим
## із InputController.action_preview крізь контейнер (battle_screen) — вигляд
## не питає ні дальності, ні видимості, ні шкоди (§6 CLAUDE.md).
func set_targeted(targeted: bool) -> void:
	_crosshair.visible = targeted


## Ціль, яку озброєний дрон бити не може (піхота, §3.9). Рішення — з
## Targeting.drone_marks() крізь battle_screen; вузол лише показує.
func set_forbidden(on: bool) -> void:
	_forbidden.visible = on


## Позначений оглядом юніта (§3.13): рішення — з Targeting крізь
## InputController.inspected і battle_screen; вузол лише показує.
func set_threatened(on: bool) -> void:
	_threatened.visible = on


func is_threatened() -> bool:
	return _threatened.visible


## Позначка дрона — окрема від гарматної (§3.13): юніт в обох списках несе обидві.
func set_drone_threatened(on: bool) -> void:
	_drone_threatened.visible = on


func is_drone_threatened() -> bool:
	return _drone_threatened.visible


func standing_figures() -> int:
	return _standing


func layout() -> int:
	return _layout


## Відділення несе лише стоячих: хто впав, лежить у шарі тіл (`WreckLayer`) там, де впав.
func _set_standing(count: int) -> void:
	if not (UnitSilhouettes.spec(_type_id, _set_id()).extras as Array).has(&"figures"):
		_standing = 0
		return
	if count < _standing and is_inside_tree():
		_tip_over(count, _standing, _layout)
	_standing = count
	# Розкладка — за id юніта: місця стоять у світі, тож від напряму не залежить і посеред руху не скаче.
	_layout = UnitSilhouettes.pick_layout(_unit_id)
	_built_face = posmod(roundi(rad_to_deg(rotation.y) / 45.0), 8)
	var hull := _silhouette.get_node("Hull") as MeshInstance3D
	hull.mesh = UnitSilhouettes.merged_mesh(_type_id, count, _set_id(), _drones_left, _layout, _face_index_of(_built_face), _walking)
	_hold_slots()


## Меші фігур усіх 8 напрямів — у кеш заздалегідь (UnitSilhouettes.merged_mesh кешує за напрямом): інакше перший
## поворот у новий бік зливав би фігури посеред руху, саме тоді, коли кадр мусить бути рівним.
func _warm_faces() -> void:
	if not _has_figures():
		return
	for f in 8:
		UnitSilhouettes.merged_mesh(_type_id, _standing, _set_id(), _drones_left, _layout, f)
	# Сітки ходи — по одній за кадр, поточний напрям першим: шістнадцять сіток в одному кадрі — удвічі довший кадр
	# після кожної втрати й пуску дрона.
	for k: int in [0, 1, 7, 2, 6, 3, 5, 4]:
		UnitSilhouettes.queue_walk_warm(_type_id, _standing, _set_id(), _drones_left, _layout, _face_index_of(posmod(_built_face + k, 8)))


## Бійці місць `from .. to - 1` перекидаються навзнак довкола ступень за FALL_TIP_SEC; тіло на землі з'являється
## слідом (BattleScreen._on_figures_fell). Лише вигляд: правила вже вирішили, хто впав.
func _tip_over(from: int, to: int, layout: int) -> void:
	var mesh: ArrayMesh = UnitSilhouettes.model_mesh(UnitSilhouettes.PLAIN_FIGURE, _set_id())
	if mesh == null:
		return
	for i in range(from, to):
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = UnitSilhouettes.model_material(UnitSilhouettes.PLAIN_FIGURE, _set_id())
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.transform = UnitSilhouettes.model_figure_transform(i, layout, rotation.y)
		_silhouette.get_node("Hull").add_child(mi)
		var tween: Tween = mi.create_tween()
		tween.tween_property(mi, "rotation:x", FALL_TIP_ANGLE, FALL_TIP_SEC).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.tween_callback(mi.queue_free)
		_tipping[i] = mi


## Де й як лягає тіло місця (світ, `WreckLayer.body_transform`): фігура, що перекидається, за той самий час
## сповзає туди й повертається вздовж тіла, і тіло з'являється там, де перекидання скінчилось, а не за метр
## від нього і не впоперек.
func aim_tips(targets: Dictionary) -> void:
	var hull := _silhouette.get_node("Hull") as Node3D
	var hull_yaw: float = atan2(hull.global_basis.z.x, hull.global_basis.z.z)
	for slot: int in targets:
		var mi: MeshInstance3D = _tipping.get(slot)
		if mi == null or not is_instance_valid(mi):
			continue
		var xf: Transform3D = targets[slot]
		var at: Vector3 = hull.global_transform.affine_inverse() * xf.origin
		at.y = mi.position.y
		# вісь тіла без напрямку: з двох протилежних кутів — ближчий, щоб фігура не крутилась на півоберта
		var yaw: float = atan2(xf.basis.z.x, xf.basis.z.z) - hull_yaw
		var d: float = wrapf(yaw - mi.rotation.y, -PI, PI)
		if absf(d) > PI * 0.5:
			d -= signf(d) * PI
		var tw: Tween = mi.create_tween().set_parallel()
		tw.tween_property(mi, "position", at, FALL_TIP_SEC)
		tw.tween_property(mi, "rotation:y", mi.rotation.y + d, FALL_TIP_SEC)


## Твінує _silhouette, а не self: self.scale належить play_destroyed() відділення, і два
## твіни на одну властивість змагались би на пострілі, який убиває.
func play_shot() -> Signal:
	var tween: Tween = create_tween()
	tween.tween_property(_silhouette, "scale", Vector3.ONE * _SHOT_PUNCH_SCALE, _SHOT_PUNCH_UP)
	tween.tween_property(_silhouette, "scale", Vector3.ONE, _SHOT_PUNCH_DOWN)
	return tween.finished


func play_destroyed() -> Signal:
	destroyed = true
	var tween: Tween = create_tween()
	var cls: int = UnitTypes.get_type(_type_id)["unit_class"]
	if not UnitTypes.is_vehicle(cls):
		# Відділення падає, а не стискається: лежачі фігури далі малює шар загиблих зі стану.
		for n: Node3D in [_hp_bar, _hp_label, _drone_icon]:
			n.visible = false
		_set_standing(0)
		_contact_on = false
		tween.tween_interval(_FALL_SEC)
		return tween.finished
	# Куля — у контейнері, не в цьому вузлі: вузол юніта звільнить перебудова дошки,
	# а куля мусить догоріти над уламками.
	BattleFx.spawn_explosion(get_parent(), position, BattleFx.fireball_size(cls))
	for n: Node3D in [_hp_bar, _hp_label, _drone_icon]:
		n.visible = false
	tween.tween_interval(KILL_HIDE_DELAY)
	tween.tween_callback(func() -> void: _silhouette.visible = false)
	return tween.finished


func _set_id() -> int:
	return UnitSilhouettes.set_of(_owner)


## Гармата на мосту стоїть у похідному положенні (станини зведені): розведені стирчали б за поручні.
## Лише коли така модель є, і лише на настилі; решта юнітів і тайлів — як є.
func _travel_pose_at(cell: Vector2i) -> bool:
	var th: TerrainHeight = TerrainHeight.active
	return th != null and th.is_deck(cell) and UnitSilhouettes.travel_mesh(_type_id, UnitSilhouettes.set_of(_owner)) != null


## Вмикає й вимикає ходу бійців: сітка ходи на час руху (пригнуті встають, дивляться в бік руху), а наприкінці —
## та сама сітка спокою й амплітуда рівно 0. Юніт без бійців чи боєць без ключів ходи лишається як є.
func _set_walking(on: bool) -> void:
	# На перемотці (WALK_FADE_TO і швидше) амплітуда й так нуль: сітка ходи лише підняла б пригнутих на кілька кадрів.
	on = on and Engine.time_scale < WALK_FADE_TO and UnitSilhouettes.unit_walks(_type_id, _set_id())
	if on == _walking:
		return
	_walking = on
	_walk_amp = 0.0
	_walk_cycle = 0.0
	if _has_figures():
		_set_standing(_standing)
	var crew := _silhouette.get_node_or_null("Crew") as MeshInstance3D
	if crew != null:
		crew.mesh = UnitSilhouettes.crew_mesh(_type_id, _set_id(), _travel_pose, on)
	_apply_walk()


## Вузол, чиї бійці йдуть: відділення — тіло, гармата — розрахунок; цикл і амплітуда — на ньому. Амплітуда
## ненульова лише на сітці, що справді несе канали ходи: шейдер читає CUSTOM лише тоді, а сітка без них (труба без
## ключів, ключі не тієї довжини) на gl_compatibility не зобов'язана читати там нулі.
func _apply_walk() -> void:
	var node := (_silhouette.get_node("Hull") if _has_figures() else _silhouette.get_node_or_null("Crew")) as MeshInstance3D
	if node == null:
		return
	node.set_instance_shader_parameter("walk_cycle", _walk_cycle)
	node.set_instance_shader_parameter("walk", _walk_amp if UnitSilhouettes.walks(node.mesh) else 0.0)


## Міняє положення гармати (меш і розрахунок) на місці: викликається на межі тайла під час руху.
func _set_travel_pose(on: bool) -> void:
	if on == _travel_pose:
		return
	_travel_pose = on
	_build_silhouette(_type_id, _owner)
	_put_on_unit_layer(_silhouette)
	if contacts != null and _contact_on:
		contacts.track(self)


func _build_silhouette(type_id: int, owner: int) -> void:
	# free(), не queue_free(): відкладене звільнення лишає щойно відкріплений
	# вузол «сиротою» до наступного кадру, і headless-тести це фіксують.
	for child in _silhouette.get_children():
		child.free()

	_owner = owner
	var built := UnitSilhouettes.build_merged(type_id, -1, UnitSilhouettes.set_of(owner), 0, 0, _travel_pose, _walking)
	for part in built.get_children():
		built.remove_child(part)
		_silhouette.add_child(part)
	built.free()
	var hull := _silhouette.get_node("Hull") as MeshInstance3D
	var hull_size: Vector3 = UnitSilhouettes.spec(type_id, _set_id()).hull
	_half_base = Vector2(hull_size.x, hull_size.z) * 0.5
	_hull_material = hull.material_override
	_has_model = UnitSilhouettes.has_model(type_id, _set_id())
	if _has_model:
		hull.set_instance_shader_parameter("travel", _travel)
	if _walking:
		# Гармата міняє положення посеред ходу: новий розрахунок іде далі з тієї самої фази й амплітуди.
		_apply_walk()
	_hull_size = hull_size
	_contact_on = contacts != null and WeatherRig.unit_contact > 0.0

	# ЧАСОВИЙ ІНСТРУМЕНТ РОЗРОБНИКА (Task 2) — єдиний виклик, єдине місце, де стрілку
	# додають на дошку. Прибрати стрілку — це прибрати рівно ці два рядки
	# (або поставити _DEBUG_SHOW_FACING_ARROW у false), а не шукати по файлу.
	if _DEBUG_SHOW_FACING_ARROW:
		_silhouette.add_child(_build_facing_arrow(hull_size))


## Пляма тіні-контакту ширша за слід корпусу: край гасне вже за корпусом.
const CONTACT_SPREAD: float = 1.6
## Зсув плями за сонцем, у частках корпусу: пляма показує, звідки світить, і сусідні не зливаються.
const CONTACT_SUN_SHIFT: float = 0.18
## Спільний MultiMesh плям екрана (`UnitContacts`); без нього — без плям. Ставить власник
## вигляду до bind().
var contacts: UnitContacts = null
## Спільний MultiMesh смуг HP екрана (`UnitHpBars`); без нього смугу малює сам спрайт HpBar.
var hp_bars: UnitHpBars = null
## Нема, коли вигляд карти тіні-контакту не має: інакше кожен юніт платить прозорий виклик малювання.
var _contact_on: bool = false
var _hull_size: Vector3 = Vector3.ZERO


## Тінь-контакт: квад під корпусом у системі силуету, тож нахиляється разом із ним на схилі й
## ховається разом із юнітом; де ґрунт вищий за квад, шейдер кладе вершини на рельєф. Центр
## зсунуто за сонцем уже у світових осях (не в системі силуету), тож поворот юніта тінь не крутить.
## Силу ставить вигляд карти глобальним uniform. Світове перетворення для `UnitContacts`.
func contact_transform() -> Transform3D:
	if not _contact_on or not is_visible_in_tree() or not _silhouette.visible:
		return UnitContacts.HIDDEN
	var size := Basis.from_scale(Vector3(_hull_size.x * CONTACT_SPREAD, 1.0, _hull_size.z * CONTACT_SPREAD))
	var xf: Transform3D = _silhouette.global_transform * Transform3D(size, Vector3(0.0, 0.01, 0.0))
	var shift: Vector2 = WeatherRig.sun_ground * CONTACT_SUN_SHIFT * maxf(_hull_size.x, _hull_size.z)
	xf.origin += Vector3(shift.x, 0.0, shift.y)
	return xf


## Під людиною — не пляма на весь слід відділення (на 5 м вона читалась чорною), а маленька м'яка тінь
## під ногами кожного стоячого бійця, ~0,6 м видимого ядра, слабша за тінь техніки
## (`FIGURE_CONTACT_ALPHA`). Лежачий плаский — без тіні. Скільки квадів дає юніт — `contact_slots()`.
const FIGURE_CONTACT_SIZE: float = 0.11
## Непрозорість тіні бійця на будь-якій карті: сила карти для техніки різна (0,6–0,78), а під людиною
## ґрунт має темніти на 5–10 L*, не більше, тож ця — стала, а не частка карти.
const FIGURE_CONTACT_ALPHA: float = 0.39
## Під сонцем боєць кидає й справжню тінь, і дві разом темнили ґрунт під ним до ~20 L*: там плями менше.
const FIGURE_CONTACT_SUNNY: float = 0.65


func contact_slots() -> int:
	return SQUAD_FIGURES if _has_figures() else 1 + _crew_feet().size()


## Стопи розрахунку гармати в системі силуету (їх повертає разом із гарматою сам силует); у решти юнітів їх нема.
func _crew_feet() -> Array[Vector3]:
	return UnitSilhouettes.crew_feet(_type_id, _set_id(), _travel_pose)


## Сила плями слота `i`: квад під гарматою — як у техніки, під розрахунком — як під бійцем відділення.
func contact_strength_at(i: int) -> float:
	if _has_figures() or i == 0:
		return contact_strength()
	if WeatherRig.unit_contact <= 0.0:
		return 0.0
	var alpha: float = FIGURE_CONTACT_ALPHA * (FIGURE_CONTACT_SUNNY if WeatherRig.sun_ground != Vector2.ZERO else 1.0)
	return clampf(alpha / WeatherRig.unit_contact, 0.0, 1.0)


## Сила плями відносно тіні техніки (множник у шейдері через дані екземпляра).
func contact_strength() -> float:
	if not _has_figures():
		return 1.0
	if WeatherRig.unit_contact <= 0.0:
		return 0.0
	var alpha: float = FIGURE_CONTACT_ALPHA * (FIGURE_CONTACT_SUNNY if WeatherRig.sun_ground != Vector2.ZERO else 1.0)
	return clampf(alpha / WeatherRig.unit_contact, 0.0, 1.0)


func contact_transforms() -> Array[Transform3D]:
	if not _has_figures():
		var out_gun: Array[Transform3D] = [contact_transform()]
		var crew_shown: bool = _contact_on and is_visible_in_tree() and _silhouette.visible
		var crew_shift: Vector2 = WeatherRig.sun_ground * CONTACT_SUN_SHIFT * FIGURE_CONTACT_SIZE
		for feet: Vector3 in _crew_feet():
			if not crew_shown:
				out_gun.append(UnitContacts.HIDDEN)
				continue
			var cxf: Transform3D = _silhouette.global_transform * Transform3D(Basis.from_scale(Vector3(FIGURE_CONTACT_SIZE, 1.0, FIGURE_CONTACT_SIZE)), Vector3(feet.x, 0.06, feet.z))
			cxf.origin += Vector3(crew_shift.x, 0.0, crew_shift.y)
			out_gun.append(cxf)
		return out_gun
	var out: Array[Transform3D] = []
	var shown: bool = _contact_on and is_visible_in_tree() and _silhouette.visible
	var shift: Vector2 = WeatherRig.sun_ground * CONTACT_SUN_SHIFT * FIGURE_CONTACT_SIZE
	for i in SQUAD_FIGURES:
		if not shown or i >= _standing:
			out.append(UnitContacts.HIDDEN)
			continue
		var feet: Vector3 = UnitSilhouettes.figure_transform(i, true, _layout).origin
		var xf: Transform3D = (_silhouette.get_node("Hull") as Node3D).global_transform * Transform3D(Basis.from_scale(Vector3(FIGURE_CONTACT_SIZE, 1.0, FIGURE_CONTACT_SIZE)), Vector3(feet.x, 0.06, feet.z))
		xf.origin += Vector3(shift.x, 0.0, shift.y)
		out.append(xf)
	return out


func _has_figures() -> bool:
	return (UnitSilhouettes.spec(_type_id, _set_id()).extras as Array).has(&"figures")


func _exit_tree() -> void:
	if contacts != null and is_instance_valid(contacts):
		contacts.untrack(self)
	if hp_bars != null and is_instance_valid(hp_bars):
		hp_bars.untrack(self)


## Стан смуги HP для `UnitHpBars`: шар — власник і ширина заливки (текстура спрайта — той самий малюнок),
## точка — там, де стоїть спрайт, показ — як у спрайта.
func hp_bar_layer() -> int:
	return (_owner % PLAYER_COLORS.size()) * UnitHpBars.fills_per_owner() + _hp_fill(_hp_ratio)


func hp_bar_world() -> Vector3:
	return global_position + Vector3(0.0, _hp_bar.position.y, 0.0)


func hp_bar_shown() -> bool:
	return _hp_bar.visible and is_visible_in_tree()


## Перебудова юнітів після кожної дії створює десяток вузлів: матеріал і
## текстури спільні між ними (один колір — один екземпляр), інакше кожен вигляд
## платить за власний ресурс і не батчиться. Ніхто не змінює їх після створення.
static var _texture_cache: Dictionary = {}


## ЧАСОВИЙ ІНСТРУМЕНТ РОЗРОБНИКА (Task 2): плаский трикутник на даху корпусу, носиком у
## локальний -Z — той самий «перед», що й у _build_barrel вище, тож стрілка
## завжди узгоджена з рештою силуету й із самим rotation_degrees.y (жодної
## окремої логіки повороту тут нема — вузол крутить її разом з усім
## Silhouette). SurfaceTool, не BoxMesh: стрілоподібний контур (а не
## прямокутник) — щоб форма сама, без кольору чи підпису, читалась як «перед»
## з фіксованого ізо-ракурсу зверху.
func _build_facing_arrow(hull_size: Vector3) -> MeshInstance3D:
	var arrow := MeshInstance3D.new()
	arrow.name = "DebugFacingArrow"

	var length: float = hull_size.z * 0.45
	var half_width: float = hull_size.x * 0.28
	var tip := Vector3(0.0, 0.0, -length)
	var left := Vector3(-half_width, 0.0, length * 0.35)
	var right := Vector3(half_width, 0.0, length * 0.35)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)  # площина лежить в XZ — нормаль дивиться туди, звідки й камера
	# Порядок вершин (носик, ліва, права) — лише для читабельності коду, не
	# для контролю лицьової грані: яка сторона в Godot вважається «лицьовою»
	# — не той бій, який варто вести заради тимчасового маркера (нижче
	# CULL_DISABLED прибирає це питання геть).
	st.add_vertex(tip)
	st.add_vertex(left)
	st.add_vertex(right)
	arrow.mesh = st.commit()
	arrow.position = Vector3(0.0, hull_size.y + _DEBUG_ARROW_Y_OFFSET, 0.0)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = _DEBUG_ARROW_COLOR
	# Без освітлення: інструмент розробника мусить читатись однаково чітко в тіні й на сонці,
	# а не губитись під directional-light рушія (§8 CLAUDE.md).
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Без відсікання граней: єдина трикутна площина лежить строго в XZ, і
	# фіксована камера завжди дивиться на неї трохи збоку (§8 CLAUDE.md, кут
	# рига не змінюється) — покладатись на те, який бік трикутника Godot
	# вважає «лицьовим», зайвий ризик для тимчасового маркера, де це геть не
	# важливо.
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	arrow.material_override = mat
	return arrow


## Кільце з чотирма рисками, що дивляться до центру — форма, а не пляма:
## на ~100 px силуету (§1.5) суцільна крапка читалась би як маркер юніта, а
## приціл мусить читатись як приціл із одного погляду. Мальовано в код, як і
## решта заступників тут (_flat_texture нижче), поки нема справжнього арту.
static func _crosshair_texture(size: int = 32) -> ImageTexture:
	var key: Array = ["cross", size]
	if _texture_cache.has(key):
		return _texture_cache[key]
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 0.0))
	var center: float = float(size - 1) * 0.5
	var radius: float = float(size) * 0.42
	var thickness: float = float(size) * 0.045
	for y in size:
		for x in size:
			var dx: float = float(x) - center
			var dy: float = float(y) - center
			var distance: float = sqrt(dx * dx + dy * dy)
			var on_ring: bool = absf(distance - radius) <= thickness
			# Риски йдуть по осях від кільця всередину і НЕ доходять до центру
			# (distance > radius * 0.4) — перехрестя посеред корпусу ховало б
			# сам силует, який гравець і намагається впізнати.
			var on_tick: bool = (
				distance < radius
				and distance > radius * 0.4
				and (absf(dx) <= thickness or absf(dy) <= thickness)
			)
			if on_ring or on_tick:
				image.set_pixel(x, y, Color.WHITE)
	_texture_cache[key] = ImageTexture.create_from_image(image)
	return _texture_cache[key]


## Діагональний хрест — той самий біло-прозорий прийом, що й приціл.
static func _cross_texture(size: int = 32) -> ImageTexture:
	var key: Array = ["forbid", size]
	if _texture_cache.has(key):
		return _texture_cache[key]
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 0.0))
	var thickness: int = maxi(1, size / 10)
	for i in range(thickness, size - thickness):
		for t in range(-thickness, thickness + 1):
			image.set_pixel(clampi(i + t, 0, size - 1), i, Color.WHITE)
			image.set_pixel(clampi(size - 1 - i + t, 0, size - 1), i, Color.WHITE)
	_texture_cache[key] = ImageTexture.create_from_image(image)
	return _texture_cache[key]


## Контур ромба — дронова позначка: форма, якої немає ні в прицілу, ні в хреста.
static func _diamond_texture(size: int = 32) -> ImageTexture:
	var key: Array = ["diamond", size]
	if _texture_cache.has(key):
		return _texture_cache[key]
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(Color(1.0, 1.0, 1.0, 0.0))
	var center: float = float(size - 1) * 0.5
	var radius: float = float(size) * 0.42
	var thickness: float = float(size) * 0.06
	for y in size:
		for x in size:
			var d: float = absf(float(x) - center) + absf(float(y) - center)
			if absf(d - radius) <= thickness:
				image.set_pixel(x, y, Color.WHITE)
	_texture_cache[key] = ImageTexture.create_from_image(image)
	return _texture_cache[key]


## Значок дронів — над числом HP свого відділення, посередині, у світових одиницях: 0,42 × 0,15 (на найдальшому
## зумі ~19 пікселів, цятка 3 × 3 з проміжком 2). Не в рядку числа: дрібний шрифт поруч зі значком розмазувався.
## Над числом, бо всюди довкола смуги на пологому нахилі вже стоять смуги й бійці сусідів, а тут між смугами
## сусідів зліва й справа лишається ±0,22, і відділення позаду стоїть на 0,87 вище.
const DRONE_ICON_PIXEL: float = 0.42 / 61.0
const DRONE_ICON_SIZE: Vector2i = Vector2i(61, 22)
const HP_BAR_HALF: float = _HP_BAR_SIZE.x * HP_BAR_PIXEL_SIZE * 0.5
## Зсув значка від середини числа HP у площині екрана (текселі): над верхом числа (0,08 + обведення) із зазором.
const DRONE_ICON_OFFSET: Vector2 = Vector2(0.0, (0.08 + 0.04 + 0.01 + DRONE_ICON_SIZE.y * DRONE_ICON_PIXEL * 0.5) / DRONE_ICON_PIXEL)
## Колір силуету й цяток — той самий жовтий, що й позначка дрона (DroneThreatened), обведений темним.
const _DRONE_FILL: Color = Color("e2bd45")
const _DRONE_INK: Color = Color("1d1a14")


## Піктограма залишку дронів (§3.9, число публічне): силует барражуючого боєприпасу (фюзеляж, хрестоподібні
## крила, хвостове оперення) з темним обведенням і під ним по цятці на кожен дрон, що лишився.
static func drone_texture(count: int) -> ImageTexture:
	var key: Array = ["drone", count]
	if _texture_cache.has(key):
		return _texture_cache[key]
	var w: int = DRONE_ICON_SIZE.x
	var h: int = DRONE_ICON_SIZE.y
	var fill := Image.create(w, h, false, Image.FORMAT_RGBA8)
	fill.fill(Color(0, 0, 0, 0))
	# фюзеляж і носовий обтічник
	fill.fill_rect(Rect2i(3, 9, 22, 4), _DRONE_FILL)
	fill.fill_rect(Rect2i(25, 10, 3, 2), _DRONE_FILL)
	# крила посередині, хвостове оперення ззаду
	fill.fill_rect(Rect2i(13, 2, 4, 18), _DRONE_FILL)
	fill.fill_rect(Rect2i(3, 5, 3, 12), _DRONE_FILL)
	# цятки праворуч, по одній на дрон: 10 текселів (3 пікселі на найдальшому зумі) і 7 між ними
	for i in clampi(count, 0, _MAX_DRONES):
		fill.fill_rect(Rect2i(33 + i * 17, 6, 10, 10), _DRONE_FILL)
	# темне обведення на 1 піксель довкола всього, що залите: читається на будь-якому ґрунті
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			if fill.get_pixel(x, y).a > 0.5:
				out.set_pixel(x, y, _DRONE_FILL)
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < w and q.y < h and fill.get_pixelv(q).a > 0.5:
					out.set_pixel(x, y, _DRONE_INK)
					break
	_texture_cache[key] = ImageTexture.create_from_image(out)
	return _texture_cache[key]


static func _flat_texture(color: Color, size: int = 8) -> ImageTexture:
	var key: Array = ["flat", color, size]
	if _texture_cache.has(key):
		return _texture_cache[key]
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	image.fill(color)
	_texture_cache[key] = ImageTexture.create_from_image(image)
	return _texture_cache[key]
