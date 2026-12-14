extends CanvasLayer
## Лічильник кадрів (налаштування «Лічильник кадрів»): частота й середній кадр за останні пів секунди,
## у лівому верхньому куті під плашкою гравця — плашка не кнопка, а до паузи праворуч далеко, тож
## поруч немає цілей дотику. Над усіма екранами, бо живе в SettingsService, а не в сцені.
##
## Сам не будить екран: low_processor_mode малює кадр лише на зміну, і кожна зміна напису — кадр. Тож
## напис міняється, лише коли за вікно намальовано більше, ніж його власний кадр; у спокої лишається
## останнє значення.

const PERIOD_S: float = 0.5
## Під плашкою гравця HUD (верх 12, висота 32) з проміжком 8 dp.
const TOP: float = 52.0
const LEFT: float = 24.0
const FONT_SIZE: int = 12

var _label: Label
var _timer: Timer
var _last_frames: int = 0
var _last_usec: int = 0


func _init() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.85))
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
	_label.add_theme_constant_override("outline_size", 3)
	_label.text = TranslationServer.translate(&"fps_counter_idle")
	add_child(_label)
	_timer = Timer.new()
	_timer.wait_time = PERIOD_S
	_timer.autostart = true
	_timer.timeout.connect(_tick)
	add_child(_timer)


func _ready() -> void:
	_place()
	get_viewport().size_changed.connect(_place)
	_last_frames = Engine.get_frames_drawn()
	_last_usec = Time.get_ticks_usec()


func label() -> Label:
	return _label


static func text_for(frames: int, usec: int) -> String:
	var sec: float = maxf(float(usec), 1.0) / 1_000_000.0
	return TranslationServer.translate(&"fps_counter_value") % [roundi(float(frames) / sec), 1000.0 * sec / maxf(float(frames), 1.0)]


## Один кадр за вікно — це кадр, який намалювала попередня зміна напису.
static func should_update(frames_drawn: int) -> bool:
	return frames_drawn > 2


func _tick() -> void:
	var frames: int = Engine.get_frames_drawn() - _last_frames
	var usec: int = Time.get_ticks_usec() - _last_usec
	if should_update(frames):
		var t: String = text_for(frames, usec)
		if t != _label.text:
			_label.text = t
	_last_frames = Engine.get_frames_drawn()
	_last_usec = Time.get_ticks_usec()


## Виріз екрана в альбомній орієнтації буває ліворуч: відступ рахуємо від безпечної зони.
func _place() -> void:
	var left: float = LEFT
	var top: float = TOP
	var win: Vector2 = Vector2(DisplayServer.window_get_size())
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	if win.x > 0.0 and win.y > 0.0 and safe.size.x > 0:
		var k: Vector2 = get_viewport().get_visible_rect().size / win
		left = maxf(LEFT, float(safe.position.x) * k.x + 8.0)
		top = maxf(TOP, float(safe.position.y) * k.y + TOP)
	_label.position = Vector2(left, top)
