extends GutTest
## Головне меню оживає: дощ + брижі в калюжах + дим + мерехтіння/спалахи пожеж
## поверх статичної картинки (Background/Puddles, FireGlow, Smoke, Rain). Тут —
## лише те, що безпечно
## перевірити headless: кепування частоти кадрів (§8 CLAUDE.md, «battery life
## is a feature»), детермінований розкид «спалахів» за затравленим RNG,
## і структура фонових шарів. Сам дрейф диму й мерехтіння шейдера — рух на
## GPU, який перевіряється окремо знімками через tools/ui_seq.gd, не тут.

const MainMenuScene := preload("res://game/ui/main_menu.tscn")

var menu: MainMenu


func before_each() -> void:
	menu = MainMenuScene.instantiate()


func after_each() -> void:
	DirAccess.remove_absolute(_save_path)
	if is_instance_valid(menu) and not menu.is_queued_for_deletion():
		menu.free()
	menu = null


## Емітери-частинки висять під якірними Control-маркерами (щоб їхати з фоном при
## ресайзі), тож шукаємо їх рекурсивно, а не лише прямими дітьми шару.
func _collect_gpu_particles(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is GPUParticles2D:
			out.append(child)
		_collect_gpu_particles(child, out)


## Емітер має сидіти під Control-маркером (позицію якого задає cover-перенос
## фону) — саме це тримає ефект на місці відносно намальованих пожеж при ресайзі.
func _assert_under_marker(emitter: Node) -> void:
	var parent: Node = emitter.get_parent()
	assert_true(parent is Control, "емітер має висіти під Control-маркером (щоб їхати з фоном)")


## Рекурсивно: чи є десь під вузлом ColorRect із ShaderMaterial (старий
## шейдер-«трикутник» вогню, який відхилив product owner).
func _has_shader_colorrect(node: Node) -> bool:
	for child in node.get_children():
		if child is ColorRect and (child as ColorRect).material is ShaderMaterial:
			return true
		if _has_shader_colorrect(child):
			return true
	return false


# --- Кепування частоти кадрів (перф-бюджет §8) --------------------------

func test_caps_frame_rate_while_menu_is_active() -> void:
	var previous: int = Engine.max_fps
	Engine.max_fps = 0
	add_child_autofree(menu)

	assert_eq(Engine.max_fps, MainMenu.FRAME_CAP_FPS)

	Engine.max_fps = previous


func test_restores_previous_frame_rate_on_exit() -> void:
	Engine.max_fps = 30
	get_tree().root.add_child(menu)

	assert_eq(Engine.max_fps, MainMenu.FRAME_CAP_FPS)

	get_tree().root.remove_child(menu)
	menu.free()
	assert_eq(Engine.max_fps, 30)
	menu = null


func test_disables_low_processor_mode_while_active() -> void:
	OS.low_processor_usage_mode = true
	add_child_autofree(menu)

	assert_false(OS.low_processor_usage_mode)

	OS.low_processor_usage_mode = false


func test_restores_low_processor_mode_on_exit() -> void:
	OS.low_processor_usage_mode = true
	get_tree().root.add_child(menu)

	get_tree().root.remove_child(menu)
	menu.free()

	assert_true(OS.low_processor_usage_mode)
	OS.low_processor_usage_mode = false
	menu = null


# --- Розкид «спалахів» артилерії: чиста функція від rng, без сцени -------

func test_flash_x_fraction_reproduces_exact_seeded_value() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var got: float = MainMenu.flash_x_fraction(rng)

	var expected := RandomNumberGenerator.new()
	expected.seed = 42
	assert_eq(got, expected.randf_range(MainMenu.FLASH_X_MIN_FRAC, MainMenu.FLASH_X_MAX_FRAC))


func test_flash_y_fraction_reproduces_exact_seeded_value() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var got: float = MainMenu.flash_y_fraction(rng)

	var expected := RandomNumberGenerator.new()
	expected.seed = 7
	assert_eq(got, expected.randf_range(MainMenu.FLASH_Y_MIN_FRAC, MainMenu.FLASH_Y_MAX_FRAC))


func test_next_flash_wait_reproduces_exact_seeded_value() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var got: float = MainMenu.next_flash_wait(rng)

	var expected := RandomNumberGenerator.new()
	expected.seed = 99
	assert_eq(got, expected.randf_range(MainMenu.FLASH_INTERVAL_MIN, MainMenu.FLASH_INTERVAL_MAX))


# --- Структура шарів (Photo → Puddles → FireGlow → Smoke → Rain → …) ---

## Порядок шарів не косметика, і найдорожче коштує позиція Puddles:
## над Photo — бо брижі є частиною намальованої води; під Darken/LeftScrim/
## Vignette — бо їх має приглушувати те саме, що й решту картини, інакше вони
## світять крізь затемнення й читаються як наклейки поверх фону.
func test_background_layer_order() -> void:
	add_child_autofree(menu)
	var background: Node = menu.get_node("Background")
	var names: Array = []
	for child in background.get_children():
		names.append(String(child.name))

	assert_eq(names, ["Photo", "Puddles", "FireGlow", "Smoke", "Rain", "Darken",
		"LeftScrim", "Vignette"])


# --- Брижі від крапель у калюжах ------------------------------------------

func test_puddle_mask_marks_a_sane_amount_of_water_below_the_horizon() -> void:
	# Без води в масці шейдер усюди бачить нуль і сам себе вимикає (discard):
	# ефект зникає МОВЧКИ, без жодної помилки в логах. Сценарій не вигаданий —
	# досить замінити фонову картину й перегенерувати маску інструментом
	# tools/gen_puddle_mask.py, не переміривши зони: всі вони опиняться на
	# суходолі, маска вийде майже чорна, а текстура — цілком «валідна».
	# Тому перевіряємо ВМІСТ, а не існування й розміри.
	add_child_autofree(menu)
	var puddles: ColorRect = menu.get_node("Background/Puddles")
	var mat: ShaderMaterial = puddles.material
	assert_not_null(mat, "шар калюж має ShaderMaterial")

	var mask: Texture2D = mat.get_shader_parameter("puddle_mask")
	assert_not_null(mask, "шейдеру брижів потрібна маска калюж")
	var img: Image = mask.get_image()
	assert_not_null(img, "маска має віддавати Image для перевірки")

	var width: int = img.get_width()
	var height: int = img.get_height()
	# Крок 2 — 66 тис. проб замість 264 тис.: маска розмита, дрібніше не треба,
	# а суцільний обхід помітно сповільнив би сюїту.
	var step: int = 2
	var water: int = 0
	var sampled: int = 0
	var topmost_water_v: float = 1.0
	for y in range(0, height, step):
		for x in range(0, width, step):
			sampled += 1
			if img.get_pixel(x, y).r > 0.5:
				water += 1
				topmost_water_v = minf(topmost_water_v, float(y) / float(height))

	var share: float = float(water) / float(sampled)
	assert_true(share > 0.004,
		"маска має справді містити воду, інакше брижі зникають мовчки (частка %.4f)" % share)
	assert_true(share < 0.15,
		"маска не має заливати пів кадру — це вже не калюжі (частка %.4f)" % share)

	# Вода вище лінії горизонту — певна ознака, що зони поїхали: шейдер там
	# краплі й так відсікає, тож такі пікселі маски нічого не малюють.
	var horizon: float = mat.get_shader_parameter("horizon_v")
	assert_true(topmost_water_v > horizon,
		"вода в масці не має бути вище горизонту %.2f (найвища %.3f)"
			% [horizon, topmost_water_v])


func test_puddle_mask_aspect_matches_the_background_painting() -> void:
	# Шейдер САМ повторює KEEP_ASPECT_COVERED фонової картини, щоб маска лягла
	# на намальовані калюжі за будь-якого аспекту вікна — і для цього знає її
	# пропорції окремою уніформою. Якщо картину колись замінять на іншу за
	# пропорціями, а уніформу забудуть, маска поїде і брижі підуть по багну.
	# Ламатись це має тут, а не на очах у гравця.
	add_child_autofree(menu)
	var puddles: ColorRect = menu.get_node("Background/Puddles")
	var declared: float = puddles.material.get_shader_parameter("image_aspect")
	var photo: TextureRect = menu.get_node("Background/Photo")
	var actual: float = float(photo.texture.get_width()) / float(photo.texture.get_height())

	assert_almost_eq(declared, actual, 0.001,
		"image_aspect має збігатися з пропорціями menu_background.jpg")


func test_smoke_layer_has_one_capped_particle_emitter_per_fire_point() -> void:
	# Дим знову частинки (GPUParticles2D) — по одному емітеру на кожну намальовану
	# точку вогню (MainMenu.FIRE_POINTS), а не суцільний шейдер-band. Кожен
	# емітер має обмежену кількість частинок (перф-бюджет §8 CLAUDE.md).
	add_child_autofree(menu)
	var smoke: Node = menu.get_node("Background/Smoke")
	var emitters: Array = []
	_collect_gpu_particles(smoke, emitters)

	assert_eq(emitters.size(), MainMenu.FIRE_POINTS.size(),
		"один емітер диму на кожну точку вогню")

	var total: int = 0
	for emitter in emitters:
		var particles: GPUParticles2D = emitter
		assert_true(particles.amount <= MainMenu.SMOKE_PARTICLES_PER_POINT,
			"кількість частинок на емітер має бути в межах перф-бюджету")
		assert_true(particles.amount > 0, "емітер має справді щось випускати")
		assert_not_null(particles.process_material, "емітер має мати ParticleProcessMaterial")
		assert_not_null(particles.texture, "емітер має мати текстуру диму")
		_assert_under_marker(particles)
		total += particles.amount

	assert_true(total <= 600, "сумарна кількість частинок диму має лишатись у перф-бюджеті")


func test_fire_points_render_localized_flame_quads_not_a_band() -> void:
	# Вогонь — ЧАСТИНКИ в точках FIRE_POINTS (полум'я + іскри), а не шейдер-квад
	# з трикутним силуетом (те, що раз за разом відхиляв product owner) і не
	# суцільна смуга на весь горизонт. Полум'яний емітер на кожну точку має
	# additive-бленд (яскраве ядро складається з накладання частинок).
	add_child_autofree(menu)
	var glow: Node = menu.get_node("Background/FireGlow")
	var flame_emitters: Array = []
	_collect_gpu_particles(glow, flame_emitters)

	# Жодного шейдер-квада полум'я НІДЕ під FireGlow (трикутників більше нема).
	assert_false(_has_shader_colorrect(glow),
		"жодного шейдер-квада полум'я — вогонь тепер частинки")
	# Полум'я + іскри = мінімум по одному емітеру на точку (тут два на точку).
	assert_true(flame_emitters.size() >= MainMenu.FIRE_POINTS.size(),
		"щонайменше один вогняний емітер на кожну точку вогню")
	for emitter in flame_emitters:
		var p: GPUParticles2D = emitter
		assert_true(p.amount > 0, "вогняний емітер має щось випускати")
		assert_not_null(p.process_material, "вогняний емітер має мати ParticleProcessMaterial")
		assert_true(p.material is CanvasItemMaterial
			and (p.material as CanvasItemMaterial).blend_mode == CanvasItemMaterial.BLEND_MODE_ADD,
			"вогонь має рендеритись адитивно (яскраве ядро з накладання)")
		_assert_under_marker(p)


func test_cover_map_matches_hand_computed_values() -> void:
	# Незалежний оракул: числа пораховані руками, НЕ викликом тієї ж функції.
	# Картина 2000x1000 у вікні 1000x500 — той самий аспект (2:1), тож cover
	# нічого не обрізає: s = max(1000/2000, 500/1000) = 0.5, disp = 1000x500,
	# off = (0,0) → точка (0.5, 0.35) лягає в (500, 175).
	var img := Vector2(2000.0, 1000.0)
	var same_aspect := MainMenu.cover_map(Vector2(0.5, 0.35), img, Vector2(1000.0, 500.0))
	assert_almost_eq(same_aspect.x, 500.0, 0.01, "X за однакового аспекту")
	assert_almost_eq(same_aspect.y, 175.0, 0.01, "Y за однакового аспекту")

	# Картина 1000x500 у квадратному вікні 1000x1000: s = max(1.0, 2.0) = 2.0,
	# disp = 2000x1000, off = (-500, 0) → точка (0.25, 0.8) лягає в (0, 800).
	var tall := MainMenu.cover_map(Vector2(0.25, 0.8), Vector2(1000.0, 500.0), Vector2(1000.0, 1000.0))
	assert_almost_eq(tall.x, 0.0, 0.01, "X за обрізання по ширині")
	assert_almost_eq(tall.y, 800.0, 0.01, "Y за обрізання по ширині")


func test_wider_window_moves_point_up_not_to_a_fixed_window_fraction() -> void:
	# САМЕ ця регресія: фон тягнеться KEEP_ASPECT_COVERED, тож у ШИРШОМУ вікні
	# картина масштабується по ширині й обрізається зверху/знизу — намальований
	# горизонт піднімається. Ефект, прибитий до частки ВІКНА, лишився б на місці
	# й «поїхав би вниз» відносно пожеж (репорт product owner).
	#
	# Руками: картина 2000x1000, вікно 2000x500 (аспект 4:1).
	#   s = max(2000/2000, 500/1000) = 1.0; disp = 2000x1000;
	#   off.y = (500 - 1000)/2 = -250 → точка y=0.35 лягає в 0.35*1000 - 250 = 100.
	# Наївна частка вікна дала б 0.35 * 500 = 175, тобто на 75 px НИЖЧЕ.
	var wide := MainMenu.cover_map(Vector2(0.5, 0.35), Vector2(2000.0, 1000.0), Vector2(2000.0, 500.0))
	assert_almost_eq(wide.y, 100.0, 0.01, "у ширшому вікні точка має піднятись разом із картиною")
	assert_true(absf(wide.y - 175.0) > 1.0,
		"позиція НЕ сміє збігатися з наївною часткою вікна (0.35 * висоту)")


func test_effect_markers_are_positioned_on_the_horizon_band() -> void:
	# Інтеграція: маркери справді розставлені (а не лишились у (0,0)) і сидять
	# у правій верхній частині екрана — там, де на картині лінія пожеж.
	add_child_autofree(menu)
	assert_true(menu._effect_markers.size() >= MainMenu.FIRE_POINTS.size(),
		"мають бути зареєстровані маркери ефектів (вогонь + дим)")
	var win: Vector2 = menu.get_viewport_rect().size
	for entry in menu._effect_markers:
		var marker: Control = entry["marker"]
		assert_true(marker.position != Vector2.ZERO, "маркер має бути позиціонований, а не в (0,0)")
		assert_true(marker.position.x > win.x * 0.4,
			"пожежі — у правій частині картини, не під меню")
		assert_true(marker.position.y > 0.0 and marker.position.y < win.y * 0.5,
			"пожежі — на горизонті (верхня половина), а не в багні")


func test_rain_shader_defaults_match_spec() -> void:
	add_child_autofree(menu)
	var rain: ColorRect = menu.get_node("Background/Rain")
	var mat: ShaderMaterial = rain.material

	assert_eq(mat.get_shader_parameter("opacity"), 0.16)
	assert_eq(mat.get_shader_parameter("density"), 110.0)
	assert_eq(mat.get_shader_parameter("fall_speed"), 0.9)
	assert_eq(mat.get_shader_parameter("angle"), 0.14)
	assert_eq(mat.get_shader_parameter("streak_length"), 0.18)
	assert_eq(mat.get_shader_parameter("wind"), 0.08)


# --- Спалахи: таймер, спавн, і детермінований fade-out через ручний крок -

func test_flash_timer_starts_within_configured_interval() -> void:
	add_child_autofree(menu)
	var timer: Timer = menu.get_node("FlashTimer")

	assert_true(timer.time_left > 0.0)
	assert_true(timer.wait_time >= MainMenu.FLASH_INTERVAL_MIN and timer.wait_time <= MainMenu.FLASH_INTERVAL_MAX)


func test_flash_timeout_spawns_a_flash_and_reschedules() -> void:
	add_child_autofree(menu)
	var glow: Control = menu.get_node("Background/FireGlow")
	var before: int = glow.get_child_count()

	menu._on_flash_timer_timeout()

	assert_eq(glow.get_child_count(), before + 1)
	var timer: Timer = menu.get_node("FlashTimer")
	assert_true(timer.time_left > 0.0)


func test_flash_glow_fades_out_and_frees_itself() -> void:
	add_child_autofree(menu)
	var glow: Control = menu.get_node("Background/FireGlow")
	var tween: Tween = menu._spawn_flash()
	var flash: Node = glow.get_children().back()
	assert_not_null(flash)

	# Тестова нотатка: не чекаємо tween.finished у реальному часі — прокручуємо
	# сам об'єкт tween вручну на весь час згасання одним детермінованим кроком.
	tween.custom_step(MainMenu.FLASH_FADE_IN_TIME + MainMenu.FLASH_FADE_OUT_TIME + 0.05)
	await get_tree().process_frame

	assert_true(not is_instance_valid(flash) or flash.is_queued_for_deletion())


# --- «Продовжити»: показуємо лише коли є збереження, інакше ховаємо ------
# Обидві гілки перевіряємо явно: тест впаде, якщо умову інвертувати
# (`not file_exists`) — саме та регресія, яку легко пропустити.

## Власний шлях на процес: справжній user://save.json тест не чіпає.
var _save_path: String = "user://test_main_menu_save_%d.json" % OS.get_process_id()


func test_continue_button_hidden_when_no_save() -> void:
	menu.save_path = _save_path
	add_child_autofree(menu)

	assert_false((menu.get_node("%ContinueButton") as Button).visible,
		"без збереження кнопку «Продовжити» треба ховати, а не лишати задісейбленою")


func test_continue_button_shown_when_save_exists() -> void:
	var f := FileAccess.open(_save_path, FileAccess.WRITE)
	f.store_string("{}")
	f.close()

	menu.save_path = _save_path
	add_child_autofree(menu)

	assert_true((menu.get_node("%ContinueButton") as Button).visible,
		"за наявності збереження «Продовжити» має бути видимою")


# --- Картка «Продовжити» і головна дія ----------------------------------------

const FIXTURE_SAVE: String = "res://tests/fixtures/continue_save.json"


func _with_locale(locale: String) -> String:
	var prev: String = TranslationServer.get_locale()
	TranslationServer.set_locale(locale)
	return prev


func test_continue_card_names_the_map_and_round_and_shows_the_thumbnail() -> void:
	var prev: String = _with_locale("uk")
	menu.save_path = FIXTURE_SAVE
	add_child_autofree(menu)

	assert_true((menu.get_node("%ContinueButton") as Button).visible)
	assert_eq((menu.get_node("%ContinueSub") as Label).text, "Річка, хід 7")
	assert_true((menu.get_node("%ContinueThumb") as Control).get_parent().visible)
	var thumb: MapThumb = menu.get_node("%ContinueThumb")
	assert_not_null(thumb.texture, "знімок збереженої карти (river)")
	assert_eq((menu.get_node("%NewMatchButton") as Button).theme_type_variation, &"StartSecondaryButton")
	assert_eq((menu.get_node("%NewMatchButton") as Button).text, "+  Новий бій")

	TranslationServer.set_locale("en")
	menu.notification(Node.NOTIFICATION_TRANSLATION_CHANGED)
	assert_eq((menu.get_node("%ContinueSub") as Label).text, "River, turn 7")
	TranslationServer.set_locale(prev)


func test_without_a_save_new_battle_is_the_primary_plate() -> void:
	var prev: String = _with_locale("uk")
	menu.save_path = _save_path
	add_child_autofree(menu)

	var button: Button = menu.get_node("%NewMatchButton")
	assert_false((menu.get_node("%ContinueButton") as Button).visible)
	assert_eq(button.theme_type_variation, &"StartPrimaryButton")
	assert_eq(button.text, "НОВИЙ БІЙ")
	TranslationServer.set_locale(prev)


func test_continue_card_without_sidecar_shows_only_the_round() -> void:
	var prev: String = _with_locale("uk")
	# Збереження без сайдкара: карти поруч нема, лишається лише номер раунду.
	var f := FileAccess.open(_save_path, FileAccess.WRITE)
	f.store_string('{"turn_number": 7}')
	f.close()
	menu.save_path = _save_path
	add_child_autofree(menu)

	assert_eq((menu.get_node("%ContinueSub") as Label).text, "Хід 7")
	assert_false((menu.get_node("%ContinueThumb") as Control).get_parent().visible)
	TranslationServer.set_locale(prev)


func test_back_closes_about_before_anything_else() -> void:
	menu.save_path = _save_path
	add_child_autofree(menu)
	menu.get_node("%AboutButton").pressed.emit()
	assert_true(menu.get_node("%AboutPanel").visible)

	menu.notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)

	assert_false(menu.get_node("%AboutPanel").visible)



func _menu_in(size: Vector2) -> Control:
	var host := Control.new()
	host.size = size
	add_child_autofree(host)
	menu.save_path = FIXTURE_SAVE
	host.add_child(menu)
	return host


func test_title_is_large_on_a_wide_screen_and_shrinks_beside_the_icons_on_a_narrow_one() -> void:
	for locale: String in ["uk", "en"]:
		var prev: String = _with_locale(locale)
		if locale != "uk":
			menu = MainMenuScene.instantiate()
		var host: Control = _menu_in(Vector2(1280, 720))
		await wait_frames(3)
		var title: Label = menu.get_node("%Title")
		assert_eq(title.get_theme_font_size("font_size"), MainMenu.TITLE_SIZE, locale + ": на широкому екрані назва повного кеглю")

		host.size = Vector2(800, 360)
		await wait_frames(3)
		var icons: Control = menu.get_node("%IconRow")
		assert_lt(title.get_theme_font_size("font_size"), MainMenu.TITLE_SIZE, locale + ": на вузькому назва менша")
		assert_lte(title.position.x + title.get_combined_minimum_size().x + MainMenu.TITLE_GAP, icons.position.x + 0.5,
			locale + ": назва не заходить під іконки")
		host.queue_free()
		await wait_frames(1)
		TranslationServer.set_locale(prev)


func test_menu_block_sits_just_under_the_title() -> void:
	var sizes: Array[Vector2] = [Vector2(1280, 720), Vector2(800, 360)]
	for i in sizes.size():
		if i > 0:
			menu = MainMenuScene.instantiate()
		var host: Control = _menu_in(sizes[i])
		await wait_frames(3)
		var title: Label = menu.get_node("%Title")
		var block: Control = menu.get_node("SafeArea/Layout/MenuBlock")
		var gap: float = block.position.y - (title.position.y + title.size.y)
		assert_between(gap, 12.0, 48.0, "%s: кнопки одразу під назвою" % sizes[i])
		assert_lte(block.position.y + block.size.y, block.get_parent().size.y, "%s: блок у межах екрана" % sizes[i])
		host.queue_free()
		await wait_frames(1)
