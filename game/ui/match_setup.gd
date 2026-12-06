class_name MatchSetup
extends Control
## Стіл: режим, карта і місця гравців на одному екрані. Карта береться зі стрічки карток, місця
## — з її спавнів: карта без третього гравця не дає запустити матч утрьох. Стан ґрунту — з самої
## карти (MapData.ground_state), окремого вибору немає.
##
## Сід на екрані НЕ показується: він генерується випадково під капотом при старті матчу
## (детермінізм лишається). Гравцеві в хот-сит сирий сід не потрібен.

## Старт матчу налаштовано; у справжньому запуску веде в бій (тести підміняють).
signal started

const MapCardScene: PackedScene = preload("res://game/ui/map_card.tscn")
## Висота знімка в картці: від стрічки без підпису й полів, у межах читабельного.
const MIN_PRINT: float = 96.0
const MAX_PRINT: float = 220.0
const _CARDS_MARGIN: float = 16.0
## Поля стрічки зліва й справа: у них вміщається кільце вибору, яке виходить за картку.
const _STRIP_SIDE: float = 4.0
const _CARDS_GAP: float = 14.0
## Найширша картка: одна карта в каталозі не розтягується на весь екран смугою.
const _MAX_PRINT_ASPECT: float = 2.5
const _SEAT_DIM: Color = Color(1, 1, 1, 0.55)

## null — автолоад; тести підставляють свій сервіс і шлях збереження.
var match_service: Node = null
var save_path: String = MatchService.SAVE_PATH
## Каталог карт: тести й знімки підставляють інший.
var maps_dir: String = "res://maps"
## null — SceneRouter; тести підставляють свій.
var router: Node = null

var _paths: Array[String] = []
var _cards: Dictionary = {}
var _selected: String = ""
var _players: int = 2
var _held: MapCard = null
## Довге втримання вже відкрило прев'ю: відпускання пальця після нього не вибирає картку.
var _hold_fired: bool = false
var _previewed: String = ""
var _prev_quit_on_go_back: bool = true
var _group := ButtonGroup.new()

@onready var _strip: ScrollContainer = %Strip
@onready var _card_row: HBoxContainer = %Cards
@onready var _preview: Control = %Preview
@onready var _hold_timer: Timer = %HoldTimer


func _ready() -> void:
	if match_service == null:
		match_service = MatchService
	if router == null:
		router = SceneRouter
	if get_tree().current_scene == self:
		started.connect(SceneRouter.goto_battle)
	# Android «назад» інакше виходить із гри; тут воно веде в меню. Значення повертає _exit_tree().
	_prev_quit_on_go_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false

	_populate_maps()
	%BackButton.pressed.connect(func() -> void: router.goto_main_menu())
	%StartButton.pressed.connect(_on_start_pressed)
	%RemoveSeat3.pressed.connect(func() -> void: set_players(2))
	%AddSeat3.pressed.connect(func() -> void: set_players(3))
	_strip.resized.connect(_fit_cards)
	_strip.scroll_started.connect(_hold_timer.stop)
	_hold_timer.timeout.connect(_on_hold_timeout)
	_preview.gui_input.connect(_on_preview_input)

	if not _paths.is_empty():
		var first: String = match_service.map_path if _paths.has(match_service.map_path) else _paths[0]
		select_map(first)
	_relabel()
	_fit_cards.call_deferred()


func _exit_tree() -> void:
	if get_tree() != null:
		get_tree().quit_on_go_back = _prev_quit_on_go_back


func _populate_maps() -> void:
	_paths.clear()
	var dir: DirAccess = DirAccess.open(maps_dir)
	if dir == null:
		return
	var files: PackedStringArray = dir.get_files()
	files.sort()
	for file in files:
		# .tres у редакторі, .tres.remap у експортованій збірці — беремо базове ім'я.
		var map_name: String = file.trim_suffix(".remap")
		if not map_name.ends_with(".tres"):
			continue
		var path: String = "%s/%s" % [maps_dir, map_name]
		var map: MapData = load(path) as MapData
		if map == null:
			continue
		_paths.append(path)
		var card: MapCard = MapCardScene.instantiate()
		card.button_group = _group
		_card_row.add_child(card)
		card.show_map(path, map)
		card.pressed.connect(_on_card_pressed.bind(path))
		card.button_down.connect(_on_card_down.bind(card))
		card.button_up.connect(_hold_timer.stop)
		_cards[path] = card


## Висота друку залежить від висоти стрічки, а та — від екрана; перераховується при кожній зміні.
## Коли всі картки вміщаються, вони ділять ширину стрічки порівну: край у край, без порожньої смуги.
func _fit_cards() -> void:
	var h: float = clampf(_strip.size.y - _CARDS_MARGIN - MapCard.CAPTION_H, MIN_PRINT, MAX_PRINT)
	var w: float = h * MapCard.PRINT_ASPECT
	var n: int = _cards.size()
	if n > 0:
		var avail: float = _strip.size.x - 2.0 * _STRIP_SIDE - (n - 1) * _CARDS_GAP
		if n * w <= avail + 8.0:
			# Ціле число: контейнер округлює ширини, і дробова сума виходила б за стрічку.
			w = minf(floorf(avail / n), h * _MAX_PRINT_ASPECT)
	for card in _cards.values():
		(card as MapCard).set_print_size(Vector2(w, h))


# --- Вибір ---------------------------------------------------------------

func _on_card_pressed(path: String) -> void:
	if _hold_fired:
		# Відпускання після довгого втримання лише закриває жест: вибір лишається за тією, що була.
		_hold_fired = false
		if _selected != "":
			(_cards[_selected] as MapCard).button_pressed = true
		return
	select_map(path)


func select_map(path: String) -> void:
	# Повторний вибір тієї самої карти не чіпає місць: двоє на карті з трьома спавнами лишаються двома.
	if not _cards.has(path) or path == _selected:
		return
	_selected = path
	(_cards[path] as MapCard).button_pressed = true
	# Нова карта — місць стільки, скільки вона вміщує: третє місце не лишається від попередньої.
	_players = capacity(selected_map())
	_sync_seats()
	_strip.ensure_control_visible.call_deferred(_cards[path])


## 3 приймається лише там, де карта вміщує трьох; решта значень — це 2.
func set_players(count: int) -> void:
	if count == 3 and capacity(selected_map()) < 3:
		return
	_players = 3 if count == 3 else 2
	_sync_seats()


func selected_map() -> MapData:
	return load(_selected) as MapData if _selected != "" else null


func players() -> int:
	return _players


## Скільки гравців карта вміщує: кожен має мати хоч один спавн.
static func capacity(map: MapData) -> int:
	return 3 if map_supports(map, 3) else 2


## Карта придатна на N гравців, лише якщо кожен із них має хоч один спавн.
static func map_supports(map: MapData, player_count: int) -> bool:
	if map == null:
		return false
	var owners: Dictionary = {}
	for spawn in map.spawns:
		owners[int(spawn["owner"])] = true
	for p in player_count:
		if not owners.has(p):
			return false
	return true


# --- Місця ---------------------------------------------------------------

func _seat_parts(seat: int) -> Dictionary:
	var node: Control = get_node("%%Seat%d" % (seat + 1))
	var text: Node = node.get_node("Row/Text") if seat == 2 else node.get_node("Row")
	return {
		"bar": node.get_node("Row/Bar") as ColorRect,
		"name": text.get_node("Name") as Label,
		"silhouette": node.get_node("Row/Silhouette") as TextureRect,
	}


func _sync_seats() -> void:
	var cap: int = capacity(selected_map())
	for i in 3:
		var parts: Dictionary = _seat_parts(i)
		var on: bool = i < _players
		(parts["bar"] as ColorRect).color = UnitView.PLAYER_COLORS[i] if on else Color(0, 0, 0, 0)
		var sil := parts["silhouette"] as TextureRect
		sil.texture = load("res://assets/ui/seats/tank_set%d.png" % UnitSilhouettes.set_of(i))
		sil.modulate = UnitView.PLAYER_COLORS[i]
		sil.visible = on
		(parts["name"] as Label).modulate = Color.WHITE if on else _SEAT_DIM
	var addable: bool = cap == 3 and _players == 2
	# Вільне місце малює лише штрихова рамка: суцільна рамка плити поряд з нею подвоїлась би.
	%Seat3.theme_type_variation = &"StartSeat" if _players == 3 else (&"StartSeatOpen" if addable else &"StartSeatOff")
	%RemoveSeat3.visible = _players == 3
	%AddSeat3.visible = addable
	%OpenSlot.visible = addable
	var reason: Label = %Seat3.get_node("Row/Text/Reason")
	reason.visible = _players < 3
	reason.text = tr("setup_seat_add") if addable else tr("setup_seat_two_only")
	# Додати можна — підпис світлий і місце штрихове; «на двох» — тьмяне й глухе.
	reason.theme_type_variation = &"HudLabel" if addable else &"HudDim"


func _relabel() -> void:
	for i in 3:
		(_seat_parts(i)["name"] as Label).text = tr("results_player") % (i + 1)
	if _selected != "":
		_sync_seats()
	if _preview.visible:
		open_preview(_previewed)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_relabel()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _preview.visible:
			close_preview()
		else:
			router.goto_main_menu()


# --- Довге втримання: вся карта --------------------------------------------

func _on_card_down(card: MapCard) -> void:
	_held = card
	_hold_fired = false
	_hold_timer.start()


func _on_hold_timeout() -> void:
	if _held != null:
		_hold_fired = true
		open_preview(_held.map_path)


func open_preview(path: String) -> void:
	var map: MapData = load(path) as MapData
	if map == null:
		return
	%PreviewArt.show_map(path, map)
	# Схема поруч зі знімком — лише коли знімок є; без нього вся картинка й так схема.
	var has_art: bool = ResourceLoader.exists(MapThumb.art_path(path))
	%PreviewSchematic.visible = has_art
	if has_art:
		%PreviewSchematic.show_map(path, map)
	_previewed = path
	%PreviewName.text = MapCard.display_name(path, map)
	%PreviewSize.text = MapCard.size_text(map)
	%PreviewPlayers.text = MapCard.players_text(map)
	%PreviewSeason.text = MapCard.season_text(path)
	%PreviewSeason.visible = %PreviewSeason.text != ""
	for i in %PreviewPips.get_child_count():
		(%PreviewPips.get_child(i) as ColorRect).color = MapCard.pip_color(map, i)
	_preview.visible = true


func close_preview() -> void:
	_preview.visible = false


func _on_preview_input(event: InputEvent) -> void:
	if (event is InputEventMouseButton or event is InputEventScreenTouch) and event.is_pressed():
		close_preview()


# --- Старт ---------------------------------------------------------------

func _on_start_pressed() -> void:
	if configure_from_choice(match_service):
		# Новий матч витісняє старе збереження: інакше «Продовжити» після виходу
		# з нового, незбереженого матчу відновило б зовсім інший.
		match_service.delete_save(save_path)
		started.emit()


## Переносить вибір гравця в сервіс; сід випадковий (configure без сіда).
func configure_from_choice(service: Node) -> bool:
	if _selected == "":
		return false
	if _players == 3 and capacity(selected_map()) < 3:
		return false
	service.configure(_selected, _players)
	return true
