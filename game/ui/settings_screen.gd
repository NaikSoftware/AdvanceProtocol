class_name SettingsScreen
extends Control
## Task 3.4: екран налаштувань. Мова застосовується миттєво (Control-и самі
## перекладаються на зміну локалі) й одразу пишеться в SettingsService →
## user://settings.cfg, окремої кнопки «Зберегти» немає. Графіку дотик лише
## вибирає: застосовується й пишеться вона раз, коли екран закривається, бо
## зміна MSAA, тіней чи роздільності посеред бою перебудовує конвеєри рушія.
##
## overlay = true — екран відкритий поверх бою з паузи: «Назад» лише закриває
## його, а не веде в меню, тож матч, що чекає під ним, не губиться.

var overlay: bool = false
## Запис налаштувань; змінна, щоб тест не писав у справжній user://settings.cfg.
## Є незбережена зміна повзунка (клавіатура/геймпад не дають drag_ended).
var _dirty: bool = false
var _persist: Callable = func() -> void: SettingsService.save()
## Вибрано іншу графіку, ще не застосовану.
var _graphics_dirty: bool = false
## Рядки вибору графіки: ключ → кнопки в порядку значень (quality — набори з QualityRow).
var _choices: Dictionary = {}
var _toggles: Dictionary = {}
## Загальне й графіка — дві колонки поруч, коли влазять (ПК, планшет), і одна під одною на телефоні:
## однією колонкою картка на ПК не влазить у висоту й відривається від футера.
var _columns: BoxContainer
const COLUMN_WIDTH: float = 460.0
## Найвужчий екран (dp), де дві колонки з полями безпечної зони стають поруч.
const TWO_COLUMNS_MIN_WIDTH: float = 1180.0

## [ключ, підпис, підписи кнопок]; підписи без ключа перекладу — числа.
const _CHOICE_ROWS: Array[Array] = [
	[&"render_scale", "settings_render_scale", ["settings_scale_50", "settings_scale_60", "settings_scale_75", "settings_scale_100"]],
	[&"msaa", "settings_msaa", ["settings_off", "settings_msaa_2x", "settings_msaa_4x"]],
	[&"shadows", "settings_shadows", ["settings_shadows_low", "settings_shadows_high"]],
	[&"fps_cap", "settings_fps_cap", ["60", "90", "120"]],
]
const _TOGGLE_ROWS: Array[Array] = [
	[&"fx_sky_reflection", "settings_fx_sky_reflection"],
	[&"fx_rain_ripples", "settings_fx_rain_ripples"],
	[&"fx_cloud_shadows", "settings_fx_cloud_shadows"],
	[&"show_fps", "settings_show_fps"],
]

@onready var _uk_button: Button = %LangUk
@onready var _en_button: Button = %LangEn
@onready var _music: HSlider = %MusicSlider
@onready var _sfx: HSlider = %SfxSlider
@onready var _quality: Array[Button] = [%QLow, %QMed, %QHigh]


func _ready() -> void:
	_sync_from_service()
	_uk_button.pressed.connect(_on_language_pressed.bind("uk"))
	_en_button.pressed.connect(_on_language_pressed.bind("en"))
	_music.value_changed.connect(func(v: float) -> void:
		_dirty = true
		SettingsService.music_volume = v)
	# Диск — лише по відпусканню: value_changed іде на кожен піксель драгу.
	_music.drag_ended.connect(_on_slider_released)
	_sfx.value_changed.connect(func(v: float) -> void:
		_dirty = true
		SettingsService.sfx_volume = v)
	_sfx.drag_ended.connect(_on_slider_released)
	_build_graphics_rows()
	%BackButton.pressed.connect(_on_back_pressed)


func _sync_from_service() -> void:
	_music.set_value_no_signal(SettingsService.music_volume)
	_sfx.set_value_no_signal(SettingsService.sfx_volume)
	_sync_language_buttons()


func _sync_language_buttons() -> void:
	var locale: String = TranslationServer.get_locale()
	_uk_button.button_pressed = locale.begins_with("uk")
	_en_button.button_pressed = locale.begins_with("en")


func _on_language_pressed(locale: String) -> void:
	SettingsService.locale = locale
	SettingsService.apply_locale()
	SettingsService.save()
	_sync_language_buttons()


## Кнопки рядка вибору `key` (тести натискають їх).
func choice_buttons(key: StringName) -> Array:
	return _choices[key]


func toggle(key: StringName) -> CheckButton:
	return _toggles[key]


func _build_graphics_rows() -> void:
	var body: VBoxContainer = _quality[0].get_parent().get_parent()
	var card: Control = body.get_parent()
	_columns = BoxContainer.new()
	_columns.name = "Columns"
	_columns.add_theme_constant_override("separation", 32)
	card.add_child(_columns)
	# reparent, а не remove_child/add_child: так вузли лишають власника сцени й унікальні імена (%MusicSlider).
	body.reparent(_columns)
	var gfx := VBoxContainer.new()
	gfx.name = "Graphics"
	gfx.add_theme_constant_override("separation", body.get_theme_constant("separation"))
	_columns.add_child(gfx)
	for column: Control in [body, gfx]:
		column.custom_minimum_size.x = COLUMN_WIDTH
	var quality_row: Control = _quality[0].get_parent()
	quality_row.reparent(gfx)
	body = gfx
	_choices[&"quality"] = _quality
	for i in _quality.size():
		_quality[i].pressed.connect(_on_choice.bind(&"quality", i))
	for r: Array in _CHOICE_ROWS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var caption := Label.new()
		caption.custom_minimum_size = Vector2(150, 0)
		caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		caption.text = r[1]
		row.add_child(caption)
		var group := ButtonGroup.new()
		var buttons: Array[Button] = []
		var labels: Array = r[2]
		for i in labels.size():
			var b := Button.new()
			b.custom_minimum_size = Vector2(0, 48)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.toggle_mode = true
			b.button_group = group
			b.text = labels[i]
			if not (labels[i] as String).begins_with("settings_"):
				b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			b.pressed.connect(_on_choice.bind(r[0], i))
			row.add_child(b)
			buttons.append(b)
		_choices[r[0]] = buttons
		body.add_child(row)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	for t: Array in _TOGGLE_ROWS:
		var c := CheckButton.new()
		c.custom_minimum_size = Vector2(0, 48)
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.text = t[1]
		c.toggled.connect(_on_toggle.bind(t[0]))
		_toggles[t[0]] = c
		grid.add_child(c)
	body.add_child(grid)
	_sync_graphics()
	resized.connect(_fit_columns)
	_fit_columns()


func _fit_columns() -> void:
	_columns.vertical = size.x < TWO_COLUMNS_MIN_WIDTH
	# Футер завширшки з картку: «Назад» стоїть під її лівим краєм і з двома колонками.
	var footer: Control = (%BackButton as Control).get_parent()
	footer.custom_minimum_size.x = (_columns.get_parent() as Control).get_combined_minimum_size().x


func _on_choice(key: StringName, i: int) -> void:
	match key:
		&"quality":
			SettingsService.set_preset(i)
		&"render_scale":
			SettingsService.render_scale = SettingsService.RENDER_SCALES[i]
		&"msaa":
			SettingsService.msaa = i
		&"shadows":
			SettingsService.shadows = SettingsService.Shadows.LOW + i
		&"fps_cap":
			SettingsService.fps_cap = SettingsService.FPS_CAPS[i]
	_graphics_dirty = true
	_sync_graphics()


func _on_toggle(on: bool, key: StringName) -> void:
	SettingsService.set(key, on)
	_graphics_dirty = true
	_sync_graphics()


## Кнопки показують вибране в SettingsService; набір — лише коли опції збігаються з ним.
func _sync_graphics() -> void:
	var picked: Dictionary = {
		&"quality": SettingsService.preset(),
		&"render_scale": SettingsService.RENDER_SCALES.find(SettingsService.render_scale),
		&"msaa": SettingsService.msaa,
		&"shadows": SettingsService.shadows - SettingsService.Shadows.LOW,
		&"fps_cap": SettingsService.FPS_CAPS.find(SettingsService.fps_cap),
	}
	for key: StringName in _choices:
		var buttons: Array = _choices[key]
		for i in buttons.size():
			(buttons[i] as Button).set_pressed_no_signal(i == picked[key])
	for key: StringName in _toggles:
		(_toggles[key] as CheckButton).set_pressed_no_signal(bool(SettingsService.get(key)))


func _on_slider_released(_changed: bool) -> void:
	if _dirty:
		_dirty = false
		_persist.call()


func _on_back_pressed() -> void:
	# Клавіатурна зміна повзунка не дає drag_ended — зберігаємо при виході,
	# але лише якщо є що зберігати (зайвий запис на кожен вихід не потрібен).
	var applied: bool = _graphics_dirty
	if _graphics_dirty:
		_graphics_dirty = false
		SettingsService.apply_graphics()
	if _dirty or applied:
		_dirty = false
		_persist.call()
	if overlay:
		queue_free()
	else:
		SceneRouter.goto_main_menu()
