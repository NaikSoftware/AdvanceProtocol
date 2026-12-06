class_name LoadingScreen
extends Node
## Екран між меню й гейтом передачі. Смуга показує лише зроблену роботу: частку завантаження сцени
## бою, завершені етапи побудови й рядки запікання рельєфу. Часом її не рухає ніщо.
##
## Знає лише карту (назву й картину), ніколи — стан матчу, гравців, хід чи юнітів: гейт ще
## не показано, а чужі дані тут були б витоком. Бій будується під цим екраном, гейт показується під
## ним же, і лише тоді екран вицвітає — дошка не видна жодного кадру.

## Бій готовий і стоїть під гейтом; завантажувач зараз себе прибере.
signal handed_over(battle: BattleScreen)

const BATTLE_SCENE: String = "res://game/battle/battle_screen.tscn"
const STAGES: int = 8
const FADE_S: float = 0.35
## Скільки секунд частка завантаження може не змінюватись, перш ніж читаємо сцену синхронно. Не
## загальний час: повільний телефон чесно повільний.
const STALL_S: float = 20.0
## Частки етапів: ресурси, рельєф, забудова, поля, ліс, стежки, юніти, поле бою. Для запеченої карти
## рельєф, стежки й ліс коротші, тож і їхні частки.
const _UNBAKED: Array[float] = [12.0, 22.0, 21.0, 10.0, 9.0, 19.0, 6.0, 1.0]
const _BAKED: Array[float] = [12.0, 5.0, 21.0, 10.0, 8.0, 5.0, 6.0, 1.0]
const _ART_DIR: String = "res://assets/ui/loading/%s.jpg"
const _STAGE_KEYS: Array[String] = [
	"loading_stage_assets", "loading_stage_terrain", "loading_stage_buildings",
	"loading_stage_fields", "loading_stage_forest", "loading_stage_paths",
	"loading_stage_units", "loading_stage_battlefield",
]
const _HINT_COUNT: int = 3
const _BONE := Color(0.8902, 0.8745, 0.8275)
const _PLATE := Color(0.0706, 0.0824, 0.0863)
const _EDGE := Color(0.3412, 0.3686, 0.3804)
const _CAP_W: float = 12.0
## Найвужчий етап на смузі: частка в 1 % (поле бою) інакше лишала б від себе пасмо в 1–2 пікселі.
const MIN_SEGMENT: float = 7.0

## Після зависання потоку решту сесії читаємо сцену синхронно.
static var _threaded_ok: bool = true
static var _hint_index: int = 0

## Для тестів: опитування читання, синхронне читання, поріг зависання.
var status_of: Callable = ResourceLoader.load_threaded_get_status
var fetch_sync: Callable = func(path: String) -> PackedScene:
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
var stall_s: float = STALL_S
## false — екран лише показується, прогін не стартує (тести й знімки).
var autostart: bool = true
## Джерело карти й режиму запуску; тести підставляють свій екземпляр.
var service: Node = null
var fade_tween: Tween
var battle: BattleScreen
var map_path: String = ""
var weights_in_use: PackedFloat32Array
var value: float = 0.0
var stage: int = 0
var _prev_quit_on_go_back: bool = true
var _back_held: bool = false

@onready var _fade: CanvasGroup = %Fade
@onready var _root: Control = %Root
@onready var _art: TextureRect = %Art
@onready var _caption: Label = %Caption
@onready var _map_name: Label = %MapName
@onready var _stage_label: Label = %StageLabel
@onready var _count_label: Label = %CountLabel
@onready var _hint: Label = %Hint
@onready var _bar: Control = %Bar


## Ваги етапів, зведені до одиниці. Таблицю обирають до першого кадру й посеред завантаження
## не перераховують: смуга не стрибає.
static func weights(stored: bool) -> PackedFloat32Array:
	var src: Array[float] = _BAKED if stored else _UNBAKED
	var total: float = 0.0
	for v in src:
		total += v
	var out := PackedFloat32Array()
	for v in src:
		out.append(v / total)
	return out


## Місце смуги: завершені етапи плюс частка поточного.
static func bar_value(w: PackedFloat32Array, at_stage: int, part: float) -> float:
	var s: float = 0.0
	for i in mini(at_stage, w.size()):
		s += w[i]
	if at_stage < w.size():
		s += w[at_stage] * clampf(part, 0.0, 1.0)
	return s


## Позиції рисок між етапами (на одну менше, ніж етапів).
static func notches(w: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var s: float = 0.0
	for i in w.size() - 1:
		s += w[i]
		out.append(s)
	return out


## Межі етапів на смузі завдовжки `track`: кожен етап бере `MIN_SEGMENT` і ділить решту за вагами,
## тож найкоротший етап лишається видимим. Усередині етапу заповнення рівномірне.
static func segment_edges(w: PackedFloat32Array, track: float) -> PackedFloat32Array:
	var edges := PackedFloat32Array([0.0])
	var spare: float = track - MIN_SEGMENT * w.size()
	for v in w:
		edges.append(edges[-1] + MIN_SEGMENT + spare * v)
	return edges


## Місце на смузі для значення `v` (частка ваги, як у `bar_value`) за межами `segment_edges`.
static func bar_x(w: PackedFloat32Array, track: float, v: float) -> float:
	var edges: PackedFloat32Array = segment_edges(w, track)
	var cum: float = 0.0
	for i in w.size():
		if v <= cum + w[i] or i == w.size() - 1:
			return lerpf(edges[i], edges[i + 1], clampf((v - cum) / w[i], 0.0, 1.0))
		cum += w[i]
	return track


## Картина за виглядом карти: дощ, літо, інакше осінь. Карта без власного вигляду — осінь.
static func art_for(path: String) -> Texture2D:
	var look: BattleLook = BattleLook.own_for_map_path(path)
	var kind: String = "autumn"
	if look != null:
		if look.weather() == &"rain":
			kind = "rain"
		elif look.season == &"summer":
			kind = "summer"
	return load(_ART_DIR % kind) as Texture2D


func _ready() -> void:
	# Поки сцену бою читають, її власного _ready ще немає: «назад» інакше виходить із гри.
	_prev_quit_on_go_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false
	_back_held = true
	if service == null:
		service = MatchService
	# Нова гра без шляху вантажить типову карту (річка); збереження без сайдкара — невідому.
	map_path = service.map_path
	var known: bool = map_path != "" or service.launch_mode != MatchService.Launch.RESUME
	if map_path == "" and known:
		map_path = "res://maps/river.tres"
	weights_in_use = weights(BuildCache.shipped(map_path))
	_art.texture = art_for(map_path if known else "")
	_caption.text = tr("loading_caption").to_upper()
	_map_name.text = _map_name_text(known)
	_hint.text = tr("loading_hint_%d" % (_hint_index % _HINT_COUNT + 1))
	_hint_index += 1
	_bar.draw.connect(_draw_bar)
	# CanvasGroup — Node2D: його діти-Control не мають батьківського прямокутника, тож на весь екран
	# розтягуємо корінь самі й стежимо за розміром вікна.
	_fit_root()
	get_viewport().size_changed.connect(_fit_root)
	progress(0, 0.0)
	if autostart:
		_run()


func _fit_root() -> void:
	_root.size = get_viewport().get_visible_rect().size


func _map_name_text(known: bool) -> String:
	if not known or not ResourceLoader.exists(map_path):
		return "-"
	var map: MapData = load(map_path) as MapData
	return tr(map.name_key) if map != null and map.name_key != "" else "-"


## Звіт бою: (етап, частка в етапі). Смуга лише росте.
func progress(at_stage: int, part: float) -> void:
	stage = clampi(at_stage, 0, STAGES - 1)
	value = maxf(value, bar_value(weights_in_use, at_stage, part))
	_stage_label.text = tr(_STAGE_KEYS[stage])
	_count_label.text = "%d / %d" % [stage + 1, STAGES]
	_bar.queue_redraw()


func _draw_bar() -> void:
	var w: float = _bar.size.x
	var h: float = _bar.size.y
	var cap := Color(_BONE, 0.45)
	_bar.draw_rect(Rect2(0, 0, _CAP_W, h), cap)
	_bar.draw_rect(Rect2(w - _CAP_W, 0, _CAP_W, h), cap)
	var x0: float = _CAP_W + 2.0
	var track: float = w - 2.0 * (_CAP_W + 2.0)
	var x: float = 0.0
	while x < track:
		_bar.draw_rect(Rect2(x0 + x, h * 0.5 - 1.0, minf(2.0, track - x), 2.0), _EDGE)
		x += 5.0
	_bar.draw_rect(Rect2(x0, 0, bar_x(weights_in_use, track, value), h), _BONE)
	var edges: PackedFloat32Array = segment_edges(weights_in_use, track)
	for i in range(1, edges.size() - 1):
		_bar.draw_rect(Rect2(x0 + edges[i] - 1.0, 0, 2.0, h), _PLATE)


## Повертає типове значення рівно раз: бій бере «назад» на себе власним _ready.
func _release_go_back() -> void:
	if _back_held and get_tree() != null:
		get_tree().quit_on_go_back = _prev_quit_on_go_back
	_back_held = false


func _exit_tree() -> void:
	_release_go_back()
	# Бій, який не передано (карта зламана, вихід посеред завантаження), нікому більше звільнити.
	if battle != null and is_instance_valid(battle) and get_tree().current_scene != battle:
		battle.queue_free()


func _run() -> void:
	await get_tree().process_frame
	var packed: PackedScene = await _fetch_scene()
	if packed == null:
		push_error("LoadingScreen: сцену бою не прочитано")
		SceneRouter.goto_main_menu()
		return
	progress(BattleScreen.LoadStage.ASSETS, 0.9)
	await get_tree().process_frame
	battle = packed.instantiate() as BattleScreen
	_release_go_back()
	get_tree().root.add_child(battle)
	battle.use_router()
	var report := Callable(self, "progress")
	var ok: bool
	if service.launch_mode == MatchService.Launch.RESUME:
		ok = await battle.resume_staged(service, report)
	else:
		ok = await battle.launch_staged(service, report)
	if not ok:
		# Бій уже попросив вихід у меню; решту робить роутер.
		return
	await _hand_over()


## Гейт ставимо під екран, малюємо кадри його й дошки, і лише тоді вицвітаємо: дошка не видна.
func _hand_over() -> void:
	progress(BattleScreen.LoadStage.BATTLEFIELD, 0.0)
	await get_tree().process_frame
	battle.reveal_gate()
	# Вхід гейта тримаємо до початку вицвітання: два важкі кадри під екраном з'їли б його.
	var gate: HandoverGate = battle.get_node("%HandoverGate")
	gate.entrance_tween.pause()
	progress(BattleScreen.LoadStage.BATTLEFIELD, 1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	# Підписи під вицвітанням вийшли б двічі: екран і гейт розмовляють однією мовою.
	for l: Label in [_caption, _map_name, _stage_label, _count_label, _hint]:
		l.visible = false
	if gate.entrance_tween.is_valid():
		gate.entrance_tween.play()
	fade_tween = create_tween()
	fade_tween.tween_property(_fade, "modulate:a", 0.0, FADE_S) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await fade_tween.finished
	get_tree().current_scene = battle
	battle.start_warm_tour()
	handed_over.emit(battle)
	queue_free()


## Сцена бою потоком; без зміни частки довше за `stall_s` — синхронне читання без кешу.
## Покинутий запит ніколи не забираємо.
func _fetch_scene() -> PackedScene:
	if _threaded_ok:
		ResourceLoader.load_threaded_request(BATTLE_SCENE)
		var prog: Array = []
		var last: float = -1.0
		var changed: int = Time.get_ticks_msec()
		while true:
			var st: int = status_of.call(BATTLE_SCENE, prog)
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				return ResourceLoader.load_threaded_get(BATTLE_SCENE) as PackedScene
			if st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				break
			var ratio: float = prog[0] if not prog.is_empty() else 0.0
			if not is_equal_approx(ratio, last):
				last = ratio
				changed = Time.get_ticks_msec()
			elif float(Time.get_ticks_msec() - changed) > stall_s * 1000.0:
				break
			progress(0, 0.9 * ratio)
			await get_tree().process_frame
		_threaded_ok = false
	# Мітку етапу малюємо до виклику, що блокує головний потік.
	progress(0, 0.0)
	await get_tree().process_frame
	return fetch_sync.call(BATTLE_SCENE) as PackedScene
