extends GutTest
## Повзунки гучності пишуть на диск лише по відпусканню, а не на кожен крок драгу.

var _saves: int = 0
var _screen: SettingsScreen
var _music_before: float
var _sfx_before: float


func before_each() -> void:
	_music_before = SettingsService.music_volume
	_sfx_before = SettingsService.sfx_volume
	_screen = preload("res://game/ui/settings_screen.tscn").instantiate()
	add_child_autofree(_screen)
	_screen.overlay = true
	_saves = 0
	# Ніколи не пишемо в справжній user://settings.cfg.
	_screen._persist = func() -> void: _saves += 1


func after_each() -> void:
	SettingsService.music_volume = _music_before
	SettingsService.sfx_volume = _sfx_before


func test_slider_drag_saves_once_on_drag_ended_not_per_value_change() -> void:
	var music: HSlider = _screen.get_node("%MusicSlider")
	for v in [0.1, 0.2, 0.3, 0.4, 0.5]:
		music.value = v
	assert_eq(SettingsService.music_volume, 0.5, "гучність застосовується наживо")
	assert_eq(_saves, 0, "жодного запису посеред драгу")
	music.drag_ended.emit(true)
	assert_eq(_saves, 1)
	var sfx: HSlider = _screen.get_node("%SfxSlider")
	sfx.value = 0.3
	assert_eq(_saves, 1)
	sfx.drag_ended.emit(true)
	assert_eq(_saves, 2)


## Клавіатура/геймпад міняють значення без драгу — Назад страхує від втрати.
func test_back_persists() -> void:
	(_screen.get_node("%MusicSlider") as HSlider).value = 0.2
	_screen._on_back_pressed()
	assert_eq(_saves, 1)


func test_back_without_changes_or_after_drag_end_does_not_save() -> void:
	var scr := preload("res://game/ui/settings_screen.tscn").instantiate() as SettingsScreen
	add_child_autofree(scr)
	scr.overlay = true
	var n: Array = [0]
	scr._persist = func() -> void: n[0] += 1
	var music: HSlider = scr.get_node("%MusicSlider")
	music.value = 0.3
	music.drag_ended.emit(true)
	assert_eq(n[0], 1)
	scr._on_back_pressed()
	assert_eq(n[0], 1, "після drag_ended нічого незбереженого — Назад не пише вдруге")


# --- Графіка: дотик лише міняє вибір, застосування — одне, при закритті -------------------------

var _graphics_before: Dictionary = {}
var _sink_before: Callable


func _stash_graphics() -> Array[Dictionary]:
	var got: Array[Dictionary] = []
	_graphics_before = SettingsService.graphics()
	_sink_before = SettingsService.sink
	SettingsService.sink = func(g: Dictionary) -> void: got.append(g)
	return got


func _restore_graphics() -> void:
	SettingsService.sink = _sink_before
	SettingsService.render_scale = _graphics_before["scaling_3d_scale"]
	SettingsService.msaa = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X].find(_graphics_before["msaa_3d"])
	var atlas: int = _graphics_before["shadow_atlas"]
	SettingsService.shadows = SettingsService.Shadows.HIGH if atlas == SettingsService.shadow_atlas_base \
			else SettingsService.Shadows.LOW
	SettingsService.fps_cap = _graphics_before["max_fps"]
	SettingsService.fx_sky_reflection = _graphics_before["fx_sky_reflection"] > 0.0
	SettingsService.fx_rain_ripples = _graphics_before["fx_rain_ripples"] > 0.0
	SettingsService.fx_cloud_shadows = _graphics_before["fx_cloud_shadows"] > 0.0
	SettingsService.show_fps = _graphics_before["show_fps"]


func test_graphics_taps_apply_once_on_back() -> void:
	var got: Array[Dictionary] = _stash_graphics()
	_screen.choice_buttons(&"msaa")[SettingsService.Msaa.X4].pressed.emit()
	_screen.choice_buttons(&"render_scale")[0].pressed.emit()
	_screen.choice_buttons(&"fps_cap")[1].pressed.emit()
	_screen.toggle(&"fx_rain_ripples").button_pressed = false
	_screen.toggle(&"show_fps").button_pressed = false
	assert_eq(got.size(), 0, "дотик не застосовує")
	assert_eq(_saves, 0, "і не пише на диск")
	_screen._on_back_pressed()
	assert_eq(got.size(), 1, "закриття застосовує рівно раз")
	assert_eq(got[0]["msaa_3d"], Viewport.MSAA_4X)
	assert_eq(got[0]["scaling_3d_scale"], 0.5)
	assert_eq(got[0]["max_fps"], 90)
	assert_eq(got[0]["fx_rain_ripples"], 0.0)
	assert_eq(got[0]["show_fps"], false)
	assert_eq(_saves, 1, "і зберігає")
	_restore_graphics()


## Телефонний тип показується в екрані: 50 % і «Вимкнено» вибрані, а не жодна кнопка.
func test_phone_default_shows_50_percent_and_msaa_off_selected() -> void:
	var got: Array[Dictionary] = _stash_graphics()
	SettingsService.render_scale = SettingsService.PHONE_RENDER_SCALE
	SettingsService.msaa = SettingsService.Msaa.OFF
	var scr := preload("res://game/ui/settings_screen.tscn").instantiate() as SettingsScreen
	add_child_autofree(scr)
	scr.overlay = true
	var scale_buttons: Array = scr.choice_buttons(&"render_scale")
	assert_eq(scale_buttons.size(), SettingsService.RENDER_SCALES.size())
	for i in scale_buttons.size():
		assert_eq((scale_buttons[i] as Button).button_pressed, SettingsService.RENDER_SCALES[i] == 0.5)
	assert_true(scr.choice_buttons(&"msaa")[SettingsService.Msaa.OFF].button_pressed)
	_restore_graphics()
	assert_eq(got.size(), 0)


func test_back_without_graphics_change_does_not_apply() -> void:
	var got: Array[Dictionary] = _stash_graphics()
	_screen._on_back_pressed()
	assert_eq(got.size(), 0)
	_restore_graphics()


func test_preset_tap_updates_every_option_row() -> void:
	var got: Array[Dictionary] = _stash_graphics()
	_screen.choice_buttons(&"quality")[SettingsService.Preset.LOW].pressed.emit()
	assert_true(_screen.choice_buttons(&"msaa")[SettingsService.Msaa.OFF].button_pressed)
	assert_true(_screen.choice_buttons(&"shadows")[0].button_pressed)
	assert_true(_screen.choice_buttons(&"render_scale")[0].button_pressed)
	assert_false(_screen.toggle(&"fx_sky_reflection").button_pressed)
	# Опція поодинці — набору вже нема.
	_screen.choice_buttons(&"msaa")[SettingsService.Msaa.X2].pressed.emit()
	for b: Button in _screen.choice_buttons(&"quality"):
		assert_false(b.button_pressed)
	assert_eq(got.size(), 0)
	_restore_graphics()
