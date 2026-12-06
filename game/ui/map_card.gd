class_name MapCard
extends Button
## Картка карти в стрічці вибору: знімок, назва, скільки гравців і розмір, пора року й погода.
## Вся картка — одна кнопка-перемикач; вміст лише малює (mouse IGNORE), тож тап і довге
## втримання ловить сама кнопка.

## Висота підпису під знімком (назва, рядок фактів, пора року і проміжки).
const CAPTION_H: float = 72.0
const PRINT_ASPECT: float = 1.6
const _PIP_EMPTY: Color = Color("3a4043")
const _DIM_THUMB: Color = Color(0.88, 0.88, 0.88)

var map_path: String = ""
var _map: MapData = null

@onready var _thumb: MapThumb = %Thumb
@onready var _ring: Control = %Ring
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


## Ширина друку — з його висоти за пропорцією знімка; сама кнопка підсумовує друк і підпис,
## бо вміст кнопки розміру їй не дає.
func set_print_height(h: float) -> void:
	_print.custom_minimum_size = Vector2(h * PRINT_ASPECT, h)
	custom_minimum_size = Vector2(h * PRINT_ASPECT, h + CAPTION_H)


## Мова змінилась: підписи беруться з ключів заново.
func relabel() -> void:
	if _map != null and is_node_ready():
		_fill_text()


func _fill() -> void:
	_thumb.show_map(map_path, _map)
	for i in _pips.get_child_count():
		(_pips.get_child(i) as ColorRect).color = \
				UnitView.PLAYER_COLORS[i] if _owner_present(i) else _PIP_EMPTY
	_fill_text()


func _fill_text() -> void:
	_name.text = tr(_map.name_key) if _map.name_key != "" else map_path.get_file().get_basename()
	_players.text = tr("setup_players_count") % MatchSetup.capacity(_map)
	_size.text = "%d×%d" % [_map.width, _map.height]
	# Пора року й погода — з вигляду карти, не з ґрунту (§3.12); без власного вигляду підпису нема.
	var look: BattleLook = BattleLook.own_for_map_path(map_path)
	_season.visible = look != null
	if look != null:
		_season.text = ("%s · %s" % [tr("map_season_%s" % look.season),
				tr("map_weather_%s" % look.weather())]).to_upper()


func _owner_present(player: int) -> bool:
	for spawn in _map.spawns:
		if int(spawn["owner"]) == player:
			return true
	return false


func _sync_selection() -> void:
	_ring.visible = button_pressed
	_thumb.self_modulate = Color.WHITE if button_pressed else _DIM_THUMB


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		relabel()
