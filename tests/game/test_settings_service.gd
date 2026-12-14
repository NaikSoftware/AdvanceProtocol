extends GutTest
## Task 3.4: налаштування переживають збереження. Тестовий шлях, не справжній
## user://settings.cfg — прогін тестів не мусить чіпати налаштування гравця.

const SettingsScript := preload("res://game/autoload/settings_service.gd")
var _test_path: String = "user://test_settings_%d.cfg" % OS.get_process_id()

var _orig_locale: String = ""


func before_all() -> void:
	_orig_locale = TranslationServer.get_locale()


func after_all() -> void:
	TranslationServer.set_locale(_orig_locale)


var _fps_before: int = 0
var _scale_before: float = 1.0
var _msaa_before: Viewport.MSAA = Viewport.MSAA_DISABLED


func before_each() -> void:
	_fps_before = Engine.max_fps
	_scale_before = get_tree().root.scaling_3d_scale
	_msaa_before = get_tree().root.msaa_3d


## Застосування міняє стан усього процесу: решта набору не мусить його успадкувати.
func after_each() -> void:
	DirAccess.remove_absolute(_test_path)
	Engine.max_fps = _fps_before
	get_tree().root.scaling_3d_scale = _scale_before
	get_tree().root.msaa_3d = _msaa_before
	for fx: StringName in [&"fx_sky_reflection", &"fx_rain_ripples", &"fx_cloud_shadows"]:
		RenderingServer.global_shader_parameter_set(fx, 1.0)


## Вузол у дереві читає файл у _ready: лише тестовий, не справжній файл гравця.
func _in_tree() -> Node:
	var s: Node = SettingsScript.new()
	s.config_path = _test_path
	add_child_autofree(s)
	return s


func test_round_trip_restores_every_field() -> void:
	var a: Node = autofree(SettingsScript.new())
	a.locale = "en"
	a.music_volume = 0.25
	a.sfx_volume = 0.5
	a.render_scale = 0.75
	a.msaa = SettingsScript.Msaa.X4
	a.shadows = SettingsScript.Shadows.LOW
	a.fps_cap = 120
	a.fx_sky_reflection = false
	a.fx_rain_ripples = false
	a.fx_cloud_shadows = false
	a.show_fps = false
	assert_eq(a.save(_test_path), OK)

	var b: Node = autofree(SettingsScript.new())
	b.load(_test_path)

	assert_eq(b.locale, "en")
	assert_eq(b.music_volume, 0.25)
	assert_eq(b.sfx_volume, 0.5)
	assert_eq(b.render_scale, 0.75)
	assert_eq(b.msaa, SettingsScript.Msaa.X4)
	assert_eq(b.shadows, SettingsScript.Shadows.LOW)
	assert_eq(b.fps_cap, 120)
	assert_false(b.fx_sky_reflection)
	assert_false(b.fx_rain_ripples)
	assert_false(b.fx_cloud_shadows)
	assert_false(b.show_fps)


## Без файлу — сьогоднішній вигляд: повна роздільність, MSAA 2x, повні тіні, усі ефекти, 60 кадрів,
## лічильник кадрів увімкнено.
func test_load_without_file_keeps_defaults() -> void:
	var s: Node = autofree(SettingsScript.new())
	s.load(_test_path)
	assert_eq(s.music_volume, 0.8)
	assert_eq(s.sfx_volume, 0.9)
	assert_eq(s.render_scale, 1.0)
	assert_eq(s.msaa, SettingsScript.Msaa.X2)
	assert_eq(s.shadows, SettingsScript.Shadows.HIGH)
	assert_eq(s.fps_cap, 120)
	assert_true(s.fx_sky_reflection)
	assert_true(s.fx_rain_ripples)
	assert_true(s.fx_cloud_shadows)
	assert_true(s.show_fps, "лічильник кадрів типово ввімкнено")
	assert_eq(s.preset(), SettingsScript.Preset.HIGH)


## Телефон без збережених налаштувань: 50 % роздільності й без MSAA (так бій тримає кадр), решта —
## як на ПК. Типові значення ставить сервіс до читання файлу, тож файл гравця їх перекриває.
func test_phone_without_file_defaults_to_50_percent_and_no_msaa() -> void:
	var s: Node = autofree(SettingsScript.new())
	s.is_mobile = true
	s.apply_device_defaults()
	s.load(_test_path)
	assert_eq(s.render_scale, 0.5)
	assert_eq(s.msaa, SettingsScript.Msaa.OFF)
	assert_eq(s.shadows, SettingsScript.Shadows.HIGH)
	assert_eq(s.fps_cap, 120)
	var g: Dictionary = s.graphics()
	assert_eq(g["scaling_3d_scale"], 0.5)
	assert_eq(g["msaa_3d"], Viewport.MSAA_DISABLED)


func test_phone_saved_settings_are_not_overridden() -> void:
	var a: Node = autofree(SettingsScript.new())
	a.render_scale = 1.0
	a.msaa = SettingsScript.Msaa.X4
	a.save(_test_path)
	var s: Node = autofree(SettingsScript.new())
	s.is_mobile = true
	s.apply_device_defaults()
	s.load(_test_path)
	assert_eq(s.render_scale, 1.0)
	assert_eq(s.msaa, SettingsScript.Msaa.X4)


## Проводка в _ready: типові до читання файлу. Без виклику типових файлу немає чим перекрити, а з
## переставленим порядком типові затирають збережене гравцем.
func _ready_node(mobile: bool) -> Node:
	var s: Node = autofree(SettingsScript.new())
	s.is_mobile = mobile
	s.config_path = _test_path
	s.sink = func(_g: Dictionary) -> void: pass
	s._ready()
	return s


func test_ready_applies_phone_defaults_without_a_file() -> void:
	var s: Node = _ready_node(true)
	assert_eq(s.render_scale, 0.5)
	assert_eq(s.msaa, SettingsScript.Msaa.OFF)


func test_ready_lets_the_saved_file_win_over_phone_defaults() -> void:
	var a: Node = autofree(SettingsScript.new())
	a.render_scale = 1.0
	a.msaa = SettingsScript.Msaa.X4
	a.save(_test_path)
	var s: Node = _ready_node(true)
	assert_eq(s.render_scale, 1.0)
	assert_eq(s.msaa, SettingsScript.Msaa.X4)


## Файл без версії на телефоні: один раз типові 50 % / без MSAA / лічильник, решту лишаємо.
func test_old_settings_file_migrates_once_on_a_phone() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "render_scale", 1.0)
	cfg.set_value("graphics", "msaa", SettingsScript.Msaa.X2)
	cfg.set_value("graphics", "shadows", SettingsScript.Shadows.LOW)
	cfg.set_value("graphics", "fps_cap", 90)
	cfg.set_value("graphics", "show_fps", false)
	cfg.save(_test_path)
	var s: Node = _ready_node(true)
	assert_eq(s.render_scale, 0.5)
	assert_eq(s.msaa, SettingsScript.Msaa.OFF)
	assert_true(s.show_fps)
	assert_eq(s.shadows, SettingsScript.Shadows.LOW, "решта налаштувань лишається")
	assert_eq(s.fps_cap, 90)
	# Далі виграє вибір гравця: він міняє налаштування, зберігає, і міграція вдруге не стається.
	s.render_scale = 0.75
	s.msaa = SettingsScript.Msaa.X4
	s.show_fps = false
	s.save()
	var t: Node = _ready_node(true)
	assert_eq(t.render_scale, 0.75)
	assert_eq(t.msaa, SettingsScript.Msaa.X4)
	assert_false(t.show_fps)


func _v2_file(scale: float) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("general", "settings_version", 2)
	cfg.set_value("graphics", "render_scale", scale)
	cfg.set_value("graphics", "msaa", SettingsScript.Msaa.X2)
	cfg.set_value("graphics", "show_fps", false)
	cfg.save(_test_path)


## Файл версії 2 на телефоні: збережене 60 % — колишнє типове, а не вибір, тож воно стає 50 %;
## MSAA й лічильник гравця лишаються, а файл переписується версією 3, щоб міграція не повторилась.
func test_v2_phone_file_moves_only_the_old_default_scale() -> void:
	_v2_file(0.6)
	var s: Node = _ready_node(true)
	assert_eq(s.render_scale, 0.5)
	assert_eq(s.msaa, SettingsScript.Msaa.X2, "MSAA гравця лишається")
	assert_false(s.show_fps, "лічильник гравця лишається")
	var cfg := ConfigFile.new()
	cfg.load(_test_path)
	assert_eq(int(cfg.get_value("general", "settings_version", 0)), 3)
	assert_eq(float(cfg.get_value("graphics", "render_scale", 0.0)), 0.5)


func test_v2_phone_file_keeps_any_other_chosen_scale() -> void:
	for scale: float in [0.5, 0.75, 1.0]:
		_v2_file(scale)
		var s: Node = _ready_node(true)
		assert_eq(s.render_scale, scale, "вибране %s лишається" % scale)
		assert_eq(s.msaa, SettingsScript.Msaa.X2)
		assert_false(s.show_fps)


## Після міграції 60 % — уже вибір гравця.
func test_v3_phone_file_keeps_60_percent() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("general", "settings_version", 3)
	cfg.set_value("graphics", "render_scale", 0.6)
	cfg.save(_test_path)
	var s: Node = _ready_node(true)
	assert_eq(s.render_scale, 0.6)


func test_v2_desktop_file_keeps_60_percent() -> void:
	_v2_file(0.6)
	var s: Node = _ready_node(false)
	assert_eq(s.render_scale, 0.6)


func test_old_settings_file_is_left_alone_on_desktop() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "render_scale", 1.0)
	cfg.set_value("graphics", "msaa", SettingsScript.Msaa.X4)
	cfg.set_value("graphics", "show_fps", false)
	cfg.save(_test_path)
	var s: Node = _ready_node(false)
	assert_eq(s.render_scale, 1.0)
	assert_eq(s.msaa, SettingsScript.Msaa.X4)
	assert_false(s.show_fps)


func test_capture_runs_do_not_get_the_fps_counter() -> void:
	assert_true(SettingsScript.is_capture_run(PackedStringArray(["--path", ".", "res://tools/hud_shot.tscn"]), false))
	assert_true(SettingsScript.is_capture_run(PackedStringArray(["-s", "tools/ground_shot.gd"]), false))
	assert_true(SettingsScript.is_capture_run(PackedStringArray(["--no-fps"]), true), "прапорець діє й на телефоні")
	assert_false(SettingsScript.is_capture_run(PackedStringArray(["--path", ".", "res://tools/hud_shot.tscn"]), true), "проба на телефоні лічильник показує")
	assert_false(SettingsScript.is_capture_run(PackedStringArray(["--path", ".", "-s", "addons/gut/gut_cmdln.gd"]), false), "тести не знімальний запуск")
	assert_false(SettingsScript.is_capture_run(PackedStringArray(["--path", "."]), false), "звичайна гра")


func test_phone_partial_file_keeps_phone_default_for_missing_keys() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "fps_cap", 60)
	cfg.save(_test_path)
	var s: Node = autofree(SettingsScript.new())
	s.is_mobile = true
	s.apply_device_defaults()
	s.load(_test_path)
	assert_eq(s.render_scale, 0.5)
	assert_eq(s.msaa, SettingsScript.Msaa.OFF)
	assert_eq(s.fps_cap, 60)


func test_desktop_defaults_stay_full_resolution_with_msaa() -> void:
	var s: Node = autofree(SettingsScript.new())
	s.is_mobile = false
	s.apply_device_defaults()
	assert_eq(s.render_scale, 1.0)
	assert_eq(s.msaa, SettingsScript.Msaa.X2)


func test_fifty_percent_is_a_render_scale_option() -> void:
	assert_true(SettingsScript.RENDER_SCALES.has(0.5))
	assert_eq(SettingsScript.PHONE_RENDER_SCALE, 0.5)


func test_sixty_percent_is_a_render_scale_option() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "render_scale", 0.6)
	cfg.save(_test_path)
	var s: Node = autofree(SettingsScript.new())
	s.load(_test_path)
	assert_eq(s.render_scale, 0.6)


func test_load_applies_locale_to_translation_server() -> void:
	var a: Node = autofree(SettingsScript.new())
	a.locale = "en"
	a.save(_test_path)
	TranslationServer.set_locale("uk")

	var b: Node = autofree(SettingsScript.new())
	b.load(_test_path)

	assert_eq(TranslationServer.get_locale(), "en")


func test_load_clamps_out_of_range_values() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music_volume", 7.0)
	cfg.set_value("graphics", "render_scale", 0.7)
	cfg.set_value("graphics", "msaa", 9)
	cfg.set_value("graphics", "shadows", 0)
	cfg.set_value("graphics", "fps_cap", 75)
	cfg.save(_test_path)

	var s: Node = autofree(SettingsScript.new())
	s.load(_test_path)

	assert_eq(s.music_volume, 1.0)
	# Значення поза списком — найближче зі списку, а не довільне число.
	assert_eq(s.render_scale, 0.75)
	assert_eq(s.msaa, SettingsScript.Msaa.X4)
	# Збережені колись «тіні вимкнено» (0) стають простими: тіні юнітів є завжди (§8).
	assert_eq(s.shadows, SettingsScript.Shadows.LOW)
	assert_eq(s.fps_cap, 60)


## Старий ключ якості нічого не робив і в кожного збережений як 1: він не міняє графіку.
func test_old_quality_key_is_ignored() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "quality", 0)
	cfg.save(_test_path)
	var s: Node = autofree(SettingsScript.new())
	s.load(_test_path)
	assert_eq(s.preset(), SettingsScript.Preset.HIGH)


func test_preset_sets_every_graphics_option() -> void:
	var s: Node = autofree(SettingsScript.new())
	s.set_preset(SettingsScript.Preset.LOW)
	assert_eq(s.render_scale, 0.5)
	assert_eq(s.msaa, SettingsScript.Msaa.OFF)
	# §8: юніти кидають справжню тінь на кожній мапі — і в найнижчому наборі.
	assert_eq(s.shadows, SettingsScript.Shadows.LOW)
	assert_false(s.fx_sky_reflection)
	assert_false(s.fx_rain_ripples)
	assert_false(s.fx_cloud_shadows)
	assert_eq(s.preset(), SettingsScript.Preset.LOW)
	s.set_preset(SettingsScript.Preset.MEDIUM)
	assert_eq(s.render_scale, 0.75)
	assert_eq(s.msaa, SettingsScript.Msaa.X2)
	assert_eq(s.shadows, SettingsScript.Shadows.LOW)
	assert_true(s.fx_sky_reflection)
	assert_eq(s.preset(), SettingsScript.Preset.MEDIUM)


## Набір не зачіпає частоту кадрів і лічильник: це не якість картинки.
func test_preset_leaves_fps_cap_and_counter() -> void:
	var s: Node = autofree(SettingsScript.new())
	s.fps_cap = 90
	s.show_fps = true
	s.set_preset(SettingsScript.Preset.LOW)
	assert_eq(s.fps_cap, 90)
	assert_true(s.show_fps)


func test_changed_option_leaves_no_preset() -> void:
	var s: Node = autofree(SettingsScript.new())
	s.set_preset(SettingsScript.Preset.HIGH)
	s.msaa = SettingsScript.Msaa.X4
	assert_eq(s.preset(), SettingsScript.Preset.CUSTOM)


## Застосування — одним викликом стоку з точними значеннями для рушія.
func test_apply_sends_exact_engine_values() -> void:
	var s: Node = autofree(SettingsScript.new())
	var got: Array[Dictionary] = []
	s.sink = func(g: Dictionary) -> void: got.append(g)
	s.shadow_atlas_base = 2048
	s.render_scale = 0.75
	s.msaa = SettingsScript.Msaa.OFF
	s.shadows = SettingsScript.Shadows.LOW
	s.fps_cap = 90
	s.fx_sky_reflection = false
	s.fx_rain_ripples = true
	s.fx_cloud_shadows = false
	s.show_fps = true
	s.apply_graphics()
	assert_eq(got.size(), 1)
	assert_eq(got[0], {
		"scaling_3d_scale": 0.75,
		"msaa_3d": Viewport.MSAA_DISABLED,
		"shadow_atlas": 1024,
		"max_fps": 90,
		"fx_sky_reflection": 0.0,
		"fx_rain_ripples": 1.0,
		"fx_cloud_shadows": 0.0,
		"show_fps": true,
	})


func test_apply_high_then_msaa_4x() -> void:
	var s: Node = autofree(SettingsScript.new())
	var got: Array[Dictionary] = []
	s.sink = func(g: Dictionary) -> void: got.append(g)
	s.shadow_atlas_base = 2048
	s.set_preset(SettingsScript.Preset.HIGH)
	s.apply_graphics()
	assert_eq(got[0]["scaling_3d_scale"], 1.0)
	assert_eq(got[0]["msaa_3d"], Viewport.MSAA_2X)
	assert_eq(got[0]["shadow_atlas"], 2048, "повні тіні — атлас, який проєкт уже дає цьому пристрою")
	s.msaa = SettingsScript.Msaa.X4
	s.apply_graphics()
	assert_eq(got[1]["msaa_3d"], Viewport.MSAA_4X)


func test_apply_emits_graphics_applied() -> void:
	var s: Node = autofree(SettingsScript.new())
	s.sink = func(_g: Dictionary) -> void: pass
	watch_signals(s)
	s.apply_graphics()
	assert_signal_emit_count(s, "graphics_applied", 1)


## Справжній стік: значення доходять до кореневого вікна й рушія. Глобальні uniform-и поза редактором
## не читаються (global_shader_parameter_get), їхні значення перевіряє тест стоку вище.
func test_engine_sink_applies_to_root_and_engine() -> void:
	var root: Window = get_tree().root
	var s: Node = _in_tree()
	s.render_scale = 0.5
	s.msaa = SettingsScript.Msaa.X4
	s.fps_cap = 120
	s.fx_rain_ripples = false
	s.apply_graphics()
	assert_eq(root.scaling_3d_scale, 0.5)
	assert_eq(root.msaa_3d, Viewport.MSAA_4X)
	assert_eq(Engine.max_fps, 120)


func test_fps_counter_follows_setting() -> void:
	var s: Node = _in_tree()
	s.counter_allowed = true
	s.show_fps = true
	s.apply_graphics()
	assert_not_null(s.fps_counter())
	assert_true(s.fps_counter().visible)
	s.show_fps = false
	s.apply_graphics()
	assert_false(s.fps_counter().visible)


## Повні тіні — розмір атласу з налаштувань проєкту для цього пристрою (на Mobile 2048), а не стала:
## інакше «Висока» на телефоні важча за гру без налаштувань.
func test_shadow_atlas_follows_the_project_setting() -> void:
	var s: Node = autofree(SettingsScript.new())
	assert_eq(s.shadow_atlas_base, ProjectSettings.get_setting_with_override("rendering/lights_and_shadows/directional_shadow/size"))
