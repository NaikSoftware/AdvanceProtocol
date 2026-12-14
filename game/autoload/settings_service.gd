extends Node
## Налаштування гравця у user://settings.cfg (ConfigFile). Гучність лише зберігається — споживачі
## з'являться у Фазі 5. Графіку застосовує apply_graphics(): на старті й коли екран налаштувань
## закривається, а не на кожен дотик — зміна MSAA чи тіней посеред бою перебудовує конвеєри.

## Кореневе вікно, рушій і шейдери прочитали нові значення графіки (бій оновлює тінь сонця й свою
## частоту кадрів).
signal graphics_applied

const PATH: String = "user://settings.cfg"

enum Msaa { OFF, X2, X4 }
## Числа — збережені значення. Вимкнених тіней нема: юніти кидають справжню тінь на кожній мапі
## (§8), тож найдешевші — прості; старе збережене 0 читається як прості.
enum Shadows { LOW = 1, HIGH = 2 }
## Набір якості — значення кількох опцій разом; CUSTOM — опції змінено поодинці.
enum Preset { CUSTOM = -1, LOW, MEDIUM, HIGH }

## Роздільність 3D (частка екрана). На телефоні 0.75 економить ~35 % часу GPU бою, 0.5 — ~60 %.
## 0.5 — типове на телефоні (PHONE_RENDER_SCALE), тому воно мусить бути в списку: екран налаштувань
## показує вибране через find(). 0.6 лишається вибором гравця.
const RENDER_SCALES: Array[float] = [0.5, 0.6, 0.75, 1.0]
## Типове на телефоні, коли гравець ще нічого не зберігав: 50 % роздільності й без MSAA тримають
## кадр бою; на ПК типові значення лишаються повними. Числа HP малює 2D-шар на повній роздільності
## (`UnitHpOverlay`), тож нижчий масштаб не розмиває їх.
const PHONE_RENDER_SCALE: float = 0.5
## Типове на телефоні у файлах версії 2: збережене 0.6 там — не вибір гравця, а колишнє типове.
const _V2_PHONE_RENDER_SCALE: float = 0.6
## Версія файлу налаштувань. 2 — типові значення телефона (без MSAA, лічильник кадрів): файл без версії на
## телефоні один раз отримує їх замість збережених 1.0 / MSAA 2x. 3 — типове 50 %: файл версії 2 міняє лише
## збережене 0.6 на 0.5, решту вибору гравця лишає. Далі виграє збережене гравцем.
const SETTINGS_VERSION: int = 3
const FPS_CAPS: Array[int] = [60, 90, 120]
## Якість м'якого фільтра тіні не міняємо: її зміна наживо коштувала на телефоні +78 мс на кадр.
## Повні тіні (HIGH) — атлас, який проєкт уже дає цьому пристрою, прості (LOW) — удвічі менший.
const _SHADOW_SIZE_SETTING: String = "rendering/lights_and_shadows/directional_shadow/size"
const _MSAA_MODES: Array[Viewport.MSAA] = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X]
## Набори: [render_scale, msaa, shadows, ефекти]. HIGH — вигляд гри без налаштувань. Жоден набір не
## гасить тіні: юніти кидають справжню тінь на кожній мапі (§8).
const PRESETS: Array[Array] = [
	[0.5, Msaa.OFF, Shadows.LOW, false],
	[0.75, Msaa.X2, Shadows.LOW, true],
	[1.0, Msaa.X2, Shadows.HIGH, true],
]
const _FpsCounter: GDScript = preload("res://game/ui/fps_counter.gd")

## Куди пишуть save()/load() без явного шляху; тести підміняють, щоб не чіпати справжній файл.
var config_path: String = PATH

var locale: String = "uk"
var music_volume: float = 0.8
var sfx_volume: float = 0.9

var render_scale: float = 1.0
var msaa: int = Msaa.X2
## Телефон чи планшет (Android/iOS): лише від цього залежать типові значення графіки. Тести підміняють.
var is_mobile: bool = OS.has_feature("mobile")
var shadows: int = Shadows.HIGH
## Типово найвища частота: на 120-герцових екранах бій плавний; у спокої кадри однаково
## скидає низькопроцесорний режим.
var fps_cap: int = 120
## Перемикачі ефектів, що йдуть за часом і камерою (глобальні uniform-и fx_* шейдерів землі й води).
var fx_sky_reflection: bool = true
var fx_rain_ripples: bool = true
var fx_cloud_shadows: bool = true
## Лічильник кадрів у куті кожного екрана; типово ввімкнено (власник дивиться на нього під час гри).
var show_fps: bool = true

## Атлас тіні сонця без налаштувань (на Mobile 2048, на ПК 4096): «Повні» тіні не важчі за гру без них.
var shadow_atlas_base: int = int(ProjectSettings.get_setting_with_override(_SHADOW_SIZE_SETTING))
## Куди йдуть значення графіки; тести підміняють, щоб перевірити точні значення без рушія.
var sink: Callable = _apply_to_engine
## Лічильник у кадрах знімальних інструментів (tools/*) забруднює їх: його не створюємо, коли Godot
## запущено зі сценою чи скриптом з tools/ або з `--no-fps`. На телефоні (проби) лічильник лишається.
var counter_allowed: bool = not is_capture_run(OS.get_cmdline_args(), OS.has_feature("mobile"))
var _fps_counter: CanvasLayer = null


func _ready() -> void:
	# Немає файлу — лишається мова, з якою стартував двигун, а не жорсткий "uk".
	locale = TranslationServer.get_locale().substr(0, 2)
	# Типові — до читання файлу: збережене гравцем перекриває їх, а відсутні ключі лишаються типовими.
	apply_device_defaults()
	self.load()  # голе load() — глобальна функція двигуна
	apply_graphics()


## Типові значення графіки цього пристрою. На телефоні — 50 % роздільності без MSAA.
func apply_device_defaults() -> void:
	if is_mobile:
		render_scale = PHONE_RENDER_SCALE
		msaa = Msaa.OFF


func save(path: String = "") -> Error:
	if path == "":
		path = config_path
	var cfg := ConfigFile.new()
	cfg.set_value("general", "settings_version", SETTINGS_VERSION)
	cfg.set_value("general", "locale", locale)
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("graphics", "render_scale", render_scale)
	cfg.set_value("graphics", "msaa", msaa)
	cfg.set_value("graphics", "shadows", shadows)
	cfg.set_value("graphics", "fps_cap", fps_cap)
	cfg.set_value("graphics", "fx_sky_reflection", fx_sky_reflection)
	cfg.set_value("graphics", "fx_rain_ripples", fx_rain_ripples)
	cfg.set_value("graphics", "fx_cloud_shadows", fx_cloud_shadows)
	cfg.set_value("graphics", "show_fps", show_fps)
	return cfg.save(path)


## Відсутній або зіпсований файл — не помилка: лишаються типові значення. Старий ключ `quality`
## нічого не вмикав і збережений у кожного як 1, тож його не читаємо.
func load(path: String = "") -> void:
	if path == "":
		path = config_path
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		locale = str(cfg.get_value("general", "locale", locale))
		music_volume = clampf(float(cfg.get_value("audio", "music_volume", music_volume)), 0.0, 1.0)
		sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", sfx_volume)), 0.0, 1.0)
		render_scale = _nearest_f(RENDER_SCALES, float(cfg.get_value("graphics", "render_scale", render_scale)))
		msaa = clampi(int(cfg.get_value("graphics", "msaa", msaa)), Msaa.OFF, Msaa.X4)
		shadows = clampi(int(cfg.get_value("graphics", "shadows", shadows)), Shadows.LOW, Shadows.HIGH)
		fps_cap = _nearest_i(FPS_CAPS, int(cfg.get_value("graphics", "fps_cap", fps_cap)))
		fx_sky_reflection = bool(cfg.get_value("graphics", "fx_sky_reflection", fx_sky_reflection))
		fx_rain_ripples = bool(cfg.get_value("graphics", "fx_rain_ripples", fx_rain_ripples))
		fx_cloud_shadows = bool(cfg.get_value("graphics", "fx_cloud_shadows", fx_cloud_shadows))
		show_fps = bool(cfg.get_value("graphics", "show_fps", show_fps))
		var version: int = int(cfg.get_value("general", "settings_version", 1))
		if is_mobile and version < 2:
			apply_device_defaults()
			show_fps = true
			save(path)
		elif is_mobile and version < SETTINGS_VERSION:
			if is_equal_approx(render_scale, _V2_PHONE_RENDER_SCALE):
				render_scale = PHONE_RENDER_SCALE
			save(path)
	apply_locale()


func apply_locale() -> void:
	TranslationServer.set_locale(locale)


## Ставить усі опції набору; частоту кадрів і лічильник не чіпає — це не якість картинки.
func set_preset(p: int) -> void:
	if p < Preset.LOW or p > Preset.HIGH:
		return
	var v: Array = PRESETS[p]
	render_scale = v[0]
	msaa = v[1]
	shadows = v[2]
	fx_sky_reflection = v[3]
	fx_rain_ripples = v[3]
	fx_cloud_shadows = v[3]


## Набір, якому відповідають поточні опції, або CUSTOM.
func preset() -> int:
	for p in PRESETS.size():
		var v: Array = PRESETS[p]
		if is_equal_approx(render_scale, v[0]) and msaa == v[1] and shadows == v[2] \
				and fx_sky_reflection == v[3] and fx_rain_ripples == v[3] and fx_cloud_shadows == v[3]:
			return p
	return Preset.CUSTOM


## Значення для рушія одним словником: так їх і перевіряють тести.
func graphics() -> Dictionary:
	return {
		"scaling_3d_scale": render_scale,
		"msaa_3d": _MSAA_MODES[msaa],
		"shadow_atlas": shadow_atlas(),
		"max_fps": fps_cap,
		"fx_sky_reflection": 1.0 if fx_sky_reflection else 0.0,
		"fx_rain_ripples": 1.0 if fx_rain_ripples else 0.0,
		"fx_cloud_shadows": 1.0 if fx_cloud_shadows else 0.0,
		"show_fps": show_fps,
	}


func apply_graphics() -> void:
	sink.call(graphics())
	graphics_applied.emit()


## Розмір атласу тіні сонця для вибраних тіней.
func shadow_atlas() -> int:
	return shadow_atlas_base if shadows == Shadows.HIGH else shadow_atlas_base / 2


## Лічильник кадрів (створюється, коли його вперше ввімкнено).
func fps_counter() -> CanvasLayer:
	return _fps_counter


func _apply_to_engine(g: Dictionary) -> void:
	var root: Window = get_tree().root if is_inside_tree() else null
	if root != null:
		root.scaling_3d_scale = g["scaling_3d_scale"]
		root.msaa_3d = g["msaa_3d"]
	RenderingServer.directional_shadow_atlas_set_size(g["shadow_atlas"], true)
	Engine.max_fps = g["max_fps"]
	for fx: String in ["fx_sky_reflection", "fx_rain_ripples", "fx_cloud_shadows"]:
		RenderingServer.global_shader_parameter_set(StringName(fx), g[fx])
	if g["show_fps"] and counter_allowed and _fps_counter == null and is_inside_tree():
		_fps_counter = _FpsCounter.new()
		add_child(_fps_counter)
	if _fps_counter != null:
		_fps_counter.visible = g["show_fps"]


## Чи це запуск знімального інструмента: сцена або скрипт (-s/--script) з tools/, або прапорець --no-fps.
## Прапорець діє й на телефоні; решта лише на ПК, бо на телефоні проби самі ховають лічильник на мить знімка.
static func is_capture_run(args: PackedStringArray, mobile: bool) -> bool:
	if args.has("--no-fps"):
		return true
	if mobile:
		return false
	for a: String in args:
		if a.begins_with("res://tools/") or a.begins_with("tools/"):
			return true
	return false


static func _nearest_f(options: Array[float], v: float) -> float:
	var best: float = options[0]
	for o in options:
		if absf(o - v) < absf(best - v):
			best = o
	return best


static func _nearest_i(options: Array[int], v: int) -> int:
	var best: int = options[0]
	for o in options:
		if absi(o - v) < absi(best - v):
			best = o
	return best
