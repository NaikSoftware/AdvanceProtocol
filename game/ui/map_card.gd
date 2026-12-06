class_name MapCard
extends Button
## Картка карти в стрічці вибору: знімок, назва, скільки гравців і розмір, пора року й погода.
## Вся картка — одна кнопка-перемикач; вміст лише малює (mouse IGNORE), тож тап і довге
## втримання ловить сама кнопка.

## Висота підпису під знімком (назва, рядок фактів, пора року і проміжки).
const CAPTION_H: float = 72.0
const PRINT_ASPECT: float = 1.6
const _PIP_EMPTY: Color = Color("3a4043")
const _DIM_THUMB: Color = Color(0.7, 0.7, 0.7)
const _DIM_PAPER: Color = Color(0.55, 0.55, 0.55)

var map_path: String = ""
var _map: MapData = null

@onready var _thumb: MapThumb = %Thumb
@onready var _ring: Control = %Ring
@onready var _ring_inner: Control = %RingInner
@onready var _name: Label = %Name
@onready var _pips: HBoxContainer = %Pips
@onready var _players: Label = %Players
@onready var _size: Label = %Size
@onready var _season: Label = %Season
@onready var _print: Control = %Print


func _ready() -> void:
	toggled.connect(func(_on: bool) -> void: _sync_selection())
	_sync_selection()
	if _map != null:
		_fill()


func show_map(path: String, map: MapData) -> void:
	map_path = path
	_map = map
	if is_node_ready():
		_fill()


## Розмір друку задає стіл; сама кнопка підсумовує друк і підпис, бо вміст кнопки розміру їй не дає.
func set_print_size(print_size: Vector2) -> void:
	_print.custom_minimum_size = print_size
	custom_minimum_size = print_size + Vector2(0.0, CAPTION_H)


## Рядки фактів про карту: ті самі в картці й у повному прев'ю.
static func display_name(path: String, map: MapData) -> String:
	if map.name_key != "":
		return TranslationServer.translate(map.name_key)
	return path.get_file().get_basename().capitalize()


static func size_text(map: MapData) -> String:
	return "%d×%d" % [map.width, map.height]


static func players_text(map: MapData) -> String:
	return TranslationServer.translate("setup_players_count") % MatchSetup.capacity(map)


## Пора року й погода — з вигляду карти, не з ґрунту (§3.12); без власного вигляду підпису нема.
static func season_text(path: String) -> String:
	var look: BattleLook = BattleLook.own_for_map_path(path)
	if look == null:
		return ""
	return ("%s · %s" % [TranslationServer.translate("map_season_%s" % look.season),
			TranslationServer.translate("map_weather_%s" % look.weather())]).to_upper()


static func pip_color(map: MapData, player: int) -> Color:
	for spawn in map.spawns:
		if int(spawn["owner"]) == player:
			return UnitView.PLAYER_COLORS[player]
	return _PIP_EMPTY


## Мова змінилась: підписи беруться з ключів заново.
func relabel() -> void:
	if _map != null and is_node_ready():
		_fill_text()


func _fill() -> void:
	_thumb.show_map(map_path, _map)
	for i in _pips.get_child_count():
		(_pips.get_child(i) as ColorRect).color = pip_color(_map, i)
	_fill_text()


func _fill_text() -> void:
	_name.text = display_name(map_path, _map)
	_players.text = players_text(_map)
	_size.text = size_text(_map)
	_season.text = season_text(map_path)
	_season.visible = _season.text != ""


func _sync_selection() -> void:
	_ring.visible = button_pressed
	_ring_inner.visible = button_pressed
	_thumb.self_modulate = Color.WHITE if button_pressed else _DIM_THUMB
	# Біла рамка знімка теж тьмяніє: інакше вибрану картку видно лише по подвійній лінії.
	_print.self_modulate = Color.WHITE if button_pressed else _DIM_PAPER


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		relabel()
