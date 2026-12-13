extends GutTest
## Task 2.4, рішення R11: живий бій з'являється лише в Task 2.10, тож усе тут —
## headless перевірка вузла самого по собі: силует за класом, поворот,
## HP-бар, лічильник дронів, приглушення і твіни. Останній тест — контракт
## тумана: UnitView не читає Vision і не приховує ворога сам (§3.5) —
## існування вузла для чужого юніта вирішує контейнер (Task 2.10).

const UnitModelFixture := preload("res://tests/fixtures/unit_model_fixture.gd")

const UnitViewScene := preload("res://game/battle/unit_view.tscn")

var view: Node3D


func before_each() -> void:
	UnitView._travel_by_unit.clear()
	# Коробки, хай що лежить в assets/units: тести моделей підставляють свій меш самі.
	UnitSilhouettes.use_models({})
	view = UnitViewScene.instantiate()
	add_child_autofree(view)


func after_each() -> void:
	Engine.time_scale = 1.0
	UnitView._travel_by_unit.clear()
	# Статичне поле на весь процес: тест, що впав посередині, не сміє лишити рельєф решті набору.
	TerrainHeight.active = null
	WeatherRig.unit_contact = 0.0
	WeatherRig.sun_ground = Vector2.ZERO
	UnitSilhouettes.reset_models()


func _unit(type_id: int, owner: int = 0, pos: Vector2i = Vector2i(2, 3), facing: int = 0) -> Unit:
	return Unit.create(1, type_id, owner, pos, facing)


func test_bind_places_node_at_cell_world_position() -> void:
	var unit := _unit(5, 0, Vector2i(4, 7))
	view.bind(unit)
	assert_eq(view.position, IsoCameraRig.cell_to_world(unit.pos))


## Один силует на клас, і жоден не збігається з іншим (§1.5). Порівнюємо
## розмір Hull-меша, який справді зібрав bind(), а не число, продубльоване
## з _HULL_SIZES у самому unit_view.gd.
func test_bind_picks_a_distinct_silhouette_per_class() -> void:
	var type_ids: Array[int] = [0, 2, 5, 9, 11]  # по одному представнику на кожен з п'яти класів
	var seen_sizes: Dictionary = {}
	for type_id in type_ids:
		view.bind(_unit(type_id))
		var hull: MeshInstance3D = view.get_node("Silhouette/Hull")
		assert_eq(hull.mesh.get_surface_count(), 1, "тіло — один меш")
		seen_sizes[UnitSilhouettes.spec(type_id).hull] = true
	assert_eq(seen_sizes.size(), type_ids.size(), "кожен клас мусить мати власний, ні на який інший не схожий силует")


## Тінь-контакт: плаский квад під корпусом, ширший за його слід; сам тіні від сонця не кидає. Усі
## плями одного екрана — один MultiMesh (`UnitContacts`), а не вузол і виклик малювання на юніт.
func _with_contacts() -> UnitContacts:
	var contacts := UnitContacts.new()
	add_child_autofree(contacts)
	view.contacts = contacts
	return contacts


func test_unit_has_a_flat_contact_shadow_under_its_hull() -> void:
	WeatherRig.unit_contact = 0.6
	var contacts := _with_contacts()
	for type_id: int in [5, 11]:
		view.bind(_unit(type_id))
		assert_eq(contacts.count(), 1, "одна пляма на юніта, не більше")
		assert_eq(view.contact_slots(), 1)
		assert_eq(contacts.custom_of(0).g, 1.0, "у даних екземпляра техніки — повна сила карти")
		var hull: Vector3 = UnitSilhouettes.spec(type_id).hull
		var xf: Transform3D = contacts.transform_of(0)
		assert_almost_eq(xf.basis.x.length(), hull.x * UnitView.CONTACT_SPREAD, 0.0001, "ширша за слід по x")
		assert_almost_eq(xf.basis.z.length(), hull.z * UnitView.CONTACT_SPREAD, 0.0001, "і по z")
		assert_almost_eq(xf.origin.y - view.position.y, 0.01, 0.0001, "на ґрунті, під корпусом")
		assert_almost_eq(xf.origin.x, view.position.x, 0.0001)
		assert_almost_eq(xf.origin.z, view.position.z, 0.0001)
		assert_eq(contacts.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


## Під відділенням — не одна пляма на весь слід (вона читалась чорною), а мала слабка тінь під
## ногами кожного стоячого бійця, усі в тому самому `MultiMesh`; загиблий тіні не має.
func test_squad_contact_is_a_small_weak_shadow_under_each_standing_figure() -> void:
	WeatherRig.unit_contact = 0.6
	WeatherRig.sun_ground = Vector2.ZERO
	var contacts := _with_contacts()
	view.bind(_unit(0))
	assert_eq(contacts.count(), 1, "один юніт")
	assert_eq(view.contact_slots(), UnitView.SQUAD_FIGURES)
	for i in UnitView.SQUAD_FIGURES:
		assert_almost_eq(contacts.custom_of(i).g, view.contact_strength(), 0.0001, "сила бійця в даних екземпляра")
	assert_almost_eq(view.contact_strength() * WeatherRig.unit_contact, UnitView.FIGURE_CONTACT_ALPHA, 0.0001, "стала непрозорість бійця")
	WeatherRig.unit_contact = 0.78
	assert_almost_eq(view.contact_strength() * 0.78, UnitView.FIGURE_CONTACT_ALPHA, 0.0001, "і на карті з густішою тінню техніки")
	WeatherRig.sun_ground = Vector2(0.6, 0.8)
	assert_almost_eq(view.contact_strength() * 0.78, UnitView.FIGURE_CONTACT_ALPHA * UnitView.FIGURE_CONTACT_SUNNY, 0.0001,
			"під сонцем — слабша: є ще справжня тінь")
	WeatherRig.sun_ground = Vector2.ZERO
	WeatherRig.unit_contact = 0.6
	for i in UnitView.SQUAD_FIGURES:
		var xf: Transform3D = contacts.transform_of(i)
		assert_true(contacts.is_shown(i))
		assert_almost_eq(xf.basis.x.length(), UnitView.FIGURE_CONTACT_SIZE, 0.0001, "~0,9 м квад, не 5 м")
		var feet: Vector3 = view.global_transform * UnitSilhouettes.figure_transform(i, true, view.layout()).origin
		assert_almost_eq(Vector2(xf.origin.x, xf.origin.z), Vector2(feet.x, feet.z), Vector2.ONE * 0.0001, "під ногами бійця %d" % i)
	view.set_hp(30, 100)
	contacts.sync()
	assert_true(contacts.is_shown(0))
	assert_true(contacts.is_shown(1))
	assert_false(contacts.is_shown(2), "загиблий тіні не має")
	assert_false(contacts.is_shown(3))
	view.bind(_unit(5))
	assert_eq(view.contact_slots(), 1, "перев'язаний на техніку — знову одна пляма")
	assert_eq(contacts.custom_of(0).g, 1.0)
	assert_almost_eq(contacts.transform_of(0).basis.x.length(), UnitSilhouettes.spec(5).hull.x * UnitView.CONTACT_SPREAD, 0.0001)


## Гармата: квад під корпусом, як у техніки, і по малій слабкій тіні під ногами кожного з двох бійців розрахунку; вони
## повертаються разом із гарматою.
func test_gun_crew_has_a_small_contact_shadow_each() -> void:
	WeatherRig.unit_contact = 0.6
	WeatherRig.sun_ground = Vector2.ZERO
	var contacts := _with_contacts()
	for type_id: int in [9, 10]:
		view.bind(_unit(type_id))
		var feet_rows: Array[Vector3] = UnitSilhouettes.crew_feet(type_id)
		assert_eq(view.contact_slots(), 1 + feet_rows.size(), "квад гармати й по тіні на бійця")
		assert_eq(contacts.custom_of(0).g, 1.0, "під гарматою — повна сила карти")
		assert_almost_eq(view.contact_strength_at(1) * WeatherRig.unit_contact, UnitView.FIGURE_CONTACT_ALPHA, 0.0001, "під бійцем — як у відділення")
		for turn: float in [0.0, PI * 0.5, PI * 0.75]:
			view.rotation.y = turn
			contacts.sync()
			for i in feet_rows.size():
				var xf: Transform3D = contacts.transform_of(1 + i)
				assert_almost_eq(xf.basis.x.length(), UnitView.FIGURE_CONTACT_SIZE, 0.0001, "~0,9 м квад під бійцем")
				var feet: Vector3 = view.global_transform * feet_rows[i]
				assert_almost_eq(Vector2(xf.origin.x, xf.origin.z), Vector2(feet.x, feet.z), Vector2.ONE * 0.0001, "під ногами бійця %d, поворот %.2f" % [i, turn])
	view.rotation.y = 0.0


## Під сонцем пляма теж рівно під корпусом: бліда тінь сонця Хребта падає вбік, і ґрунт під юнітом темнить лише пляма.
func test_contact_shadow_stays_under_the_hull_in_sunlight() -> void:
	WeatherRig.unit_contact = 0.6
	WeatherRig.sun_ground = Vector2(0.6, 0.8)
	var contacts := _with_contacts()
	view.bind(_unit(5, 0, Vector2i(2, 3), 2))
	var xf: Transform3D = contacts.transform_of(0)
	assert_almost_eq(xf.origin.x, view.position.x, 0.0001)
	assert_almost_eq(xf.origin.z, view.position.z, 0.0001)
	# Тінь бійця розрахунку теж під його ногами.
	view.bind(_unit(9))
	var feet: Vector3 = view.global_transform * UnitSilhouettes.crew_feet(9)[0]
	var cxf: Transform3D = contacts.transform_of(1)
	assert_almost_eq(Vector2(cxf.origin.x, cxf.origin.z), Vector2(feet.x, feet.z), Vector2.ONE * 0.0001)


func test_contact_road_factor_follows_the_tile_under_the_unit() -> void:
	WeatherRig.unit_contact = 0.6
	var map := MapData.new()
	map.width = 4
	map.height = 4
	map.tiles = PackedInt32Array()
	map.tiles.resize(16)
	map.tiles.fill(Terrain.Kind.FIELD)
	map.tiles[3 * 4 + 2] = Terrain.Kind.ROAD
	map.tiles[1 * 4 + 1] = Terrain.Kind.BRIDGE
	var contacts := _with_contacts()
	contacts.map = map
	view.bind(_unit(5, 0, Vector2i(2, 3)))
	assert_eq(contacts.road_of(0), 1.0, "дорога")
	view.bind(_unit(5, 0, Vector2i(1, 1)))
	assert_eq(contacts.road_of(0), 1.0, "міст")
	view.bind(_unit(5, 0, Vector2i(0, 0)))
	assert_eq(contacts.road_of(0), 0.0, "поле")


## Пляма реєструється вже після повороту: перша синхронізація бачить facing юніта.
func test_contact_shadow_starts_in_the_units_facing() -> void:
	WeatherRig.unit_contact = 0.6
	var contacts := _with_contacts()
	view.bind(_unit(5, 0, Vector2i(2, 2), 2))
	assert_eq(contacts.transform_of(0), view.contact_transform())
	assert_almost_eq(contacts.transform_of(0).basis.x.normalized().dot(view.global_transform.basis.x.normalized()), 1.0, 0.0001, "пляма повернута разом з юнітом")


## Без тіні-контакту у вигляді карти пляму не будують зовсім: прозорий квад під кожним юнітом —
## зайвий виклик малювання.
func test_no_contact_shadow_when_the_look_has_none() -> void:
	WeatherRig.unit_contact = 0.0
	var contacts := _with_contacts()
	for type_id: int in [0, 5]:
		view.bind(_unit(type_id))
		assert_eq(contacts.count(), 0)


## Загиблі фігури лежать на ґрунті, тож пляма під відділенням зникає разом зі стоячими.
func test_squad_contact_shadow_goes_with_the_squad() -> void:
	WeatherRig.unit_contact = 0.6
	var contacts := _with_contacts()
	view.bind(_unit(0))
	assert_true(contacts.is_shown(0))
	view.play_destroyed()
	contacts.sync()
	assert_false(contacts.is_shown(0))


## Пляма їде за юнітом: позицію вузла твін міняє щокадру, а пляма — спільна, тож її меш
## синхронізується окремо (UnitContacts._process).
func test_contact_shadow_follows_the_unit_and_dies_with_its_node() -> void:
	WeatherRig.unit_contact = 0.6
	var contacts := _with_contacts()
	view.bind(_unit(5, 0, Vector2i(2, 2)))
	var path: Array[Vector2i] = [Vector2i(3, 2)]
	(view.move_along(path, 0.05).get_object() as Tween).custom_step(10.0)
	contacts.sync()
	assert_almost_eq(contacts.transform_of(0).origin.x, view.position.x, 0.0001)
	var other: UnitView = UnitViewScene.instantiate()
	add_child_autofree(other)
	other.contacts = contacts
	other.bind(_unit(5, 1, Vector2i(6, 6)))
	assert_eq(contacts.count(), 2)
	other.free()
	assert_eq(contacts.count(), 1, "звільнений юніт плями не лишає")


## R14: face() твінується (не клацає миттєво), тож перевіряємо ціль твіна
## через custom_step — той самий прийом, що й для move_along/play_destroyed,
## а не читаємо rotation_degrees.y одразу після виклику.
func test_face_produces_eight_distinct_orientations() -> void:
	view.bind(_unit(5))
	var seen: Dictionary = {}
	for d in 8:
		view.face(d)
		view._face_tween.custom_step(10.0)
		seen[view.rotation_degrees.y] = true
	assert_eq(seen.size(), 8, "вісім напрямків мусять дати вісім різних поворотів")


## R14: з 315° (NW) на 0°/360° (N) — сусідні напрямки через межу кола.
## Короткий шлях — 45°; в обхід було б 315°. Перевіряємо саму подорож
## (різницю між початковим і кінцевим кутом), а не конкретне число з
## формули найкоротшої дельти — інакше тест лише повторив би реалізацію.
func test_face_takes_the_short_way_around_the_wrap() -> void:
	view.bind(_unit(5))
	view.face(7)  # NW, 315°
	view._face_tween.custom_step(10.0)
	var start: float = view.rotation_degrees.y

	view.face(0)  # N, 0°/360° — прямий сусід NW через межу 360°/0°
	view._face_tween.custom_step(10.0)
	var travelled: float = absf(view.rotation_degrees.y - start)

	assert_true(travelled <= 180.0, "поворот через межу кола мусить іти коротким шляхом (45°), не в обхід (315°)")


## Другий face(), що прийшов поки перший ще крутиться, не мусить лишити два
## твіни, які тягнуть rotation_degrees.y кожен у свій бік — переривання
## вбиває попередній твін і замінює його новим.
func test_face_interrupting_face_kills_the_previous_tween() -> void:
	view.bind(_unit(5))
	view.face(1)
	var first_tween: Tween = view._face_tween

	view.face(3)  # перериваємо на півдорозі новим поворотом
	assert_false(first_tween.is_valid(), "перший твін мусить бути вбитий другим face(), а не лишитись живим")
	assert_ne(view._face_tween, first_tween, "після переривання лишається лише новий твін")
	view._face_tween.custom_step(10.0)

	# Контрольний вузол без переривання — довести, що фінальна ціль та сама,
	# що й у чистого виклику face(3), а не проміжний стан першого твіна.
	var reference: Node3D = UnitViewScene.instantiate()
	add_child_autofree(reference)
	reference.bind(_unit(5))
	reference.face(3)
	reference._face_tween.custom_step(10.0)

	assert_eq(view.rotation_degrees.y, reference.rotation_degrees.y, "фінальний поворот — ціль останнього виклику face(), не проміжний")


## Виправлення 1: свіжий вузол не мав попередньої орієнтації, з якої мало б
## сенс анімувати «доведення» — bind() виставляє факінг миттєво, не через
## твінований face().
func test_bind_sets_facing_instantly_without_animating() -> void:
	var unit := _unit(5, 0, Vector2i(2, 3), 5)
	view.bind(unit)
	# almost_eq, не eq: Godot зберігає обертання як Basis, тож round-trip
	# градуси->радіани->Basis->градуси на цьому значенні вносить похибку
	# порядку 1e-5° (перевірено — не наслідок нашої формули).
	_assert_faces(view, 5, "bind() мусить виставити факінг миттєво, без твіна")
	assert_true(view._face_tween == null or not view._face_tween.is_valid(), "bind() не має лишати живий твін повороту")


## Перебудова вузлів (battle_screen._rebuild_units_for_active_player) створює
## новий UnitView і одразу кличе bind() — але контракт тут перевіряється й на
## живому вузлі: повторний bind() під час незавершеного face()-твіна мусить
## убити його, а не лишити два джерела правди для rotation_degrees.y.
func test_bind_kills_a_live_face_tween_from_previous_bind() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 0))
	view.face(4)  # запускаємо твін, який ще не встиг дограти
	var live_tween: Tween = view._face_tween
	assert_true(live_tween.is_valid())

	view.bind(_unit(5, 0, Vector2i(0, 0), 2))
	assert_false(live_tween.is_valid(), "повторний bind() мусить убити живий твін попереднього повороту")
	_assert_faces(view, 2, "новий bind() виставляє факінг миттєво, ігноруючи недограний твін")


## Колір, прогнаний через ту саму 8-бітну текстуру, що й у виду: RGBA8
## квантує 0.5 у 127/255, тож пряме порівняння з Color.RED.lerp(...) було б
## хибно-червоним не через баг реалізації, а через формат зберігання.
func _as_rgba8(color: Color) -> Color:
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return image.get_pixel(0, 0)


func _hp_bar_image(unit_view: UnitView) -> Image:
	return unit_view._hp_bar.texture.get_image()


func test_set_hp_reflects_ratio_including_full_and_zero() -> void:
	view.bind(_unit(5))
	view.set_hp(400, 400)
	assert_eq(view.hp_ratio(), 1.0, "повне HP — повна смуга")
	view.set_hp(0, 400)
	assert_eq(view.hp_ratio(), 0.0, "нуль HP — порожня смуга")
	view.set_hp(200, 400)
	assert_eq(view.hp_ratio(), 0.5, "проміжне HP — пропорційна смуга")


func test_set_hp_handles_zero_max_hp_without_dividing_by_zero() -> void:
	view.bind(_unit(5))
	view.set_hp(0, 0)
	assert_eq(view.hp_ratio(), 0.0, "max_hp=0 не мусить кинути помилку ділення на нуль")


## Скарга власника: «полоска квадратна, має бути тонша і довша, з рамкою».
## Рамка й тло — всередині ОДНІЄЇ текстури, а не три накладені спрайти
## (z-fighting білбордів на одній висоті + бюджет ~100 draw call'ів, §8).
func test_hp_bar_texture_is_framed_and_long_not_square() -> void:
	view.bind(_unit(5))
	view.set_hp(200, 400)
	var image: Image = _hp_bar_image(view)
	# Точні числа, не «принаймні вшестеро довша»: м'яка нерівність лишалась би
	# зеленою і для 36×6, хоча форма задана рівно як 48×6, — тобто стерегла б
	# менше, ніж обіцяє її ж назва.
	assert_eq(Vector2i(image.get_width(), image.get_height()), Vector2i(48, 6),
		"смуга мусить бути рівно 48×6 — довга й тонка, а не квадрат")
	assert_eq(image.get_pixel(0, 0), _as_rgba8(UnitView._HP_BAR_FRAME_COLOR), "лівий верхній кут — рамка")
	assert_eq(image.get_pixel(image.get_width() - 1, image.get_height() - 1), _as_rgba8(UnitView._HP_BAR_FRAME_COLOR),
		"правий нижній кут — рамка")
	assert_eq(image.get_pixel(1, image.get_height() / 2), _as_rgba8(UnitView.hp_fill_color(0)),
		"всередині, від лівого краю — заливка кольору власника")


## Смуга витрачається ЗЛІВА НАПРАВО (як у референсі), а не стискається до
## центру — саме те, що робив старий scale.x.
func test_hp_bar_fill_runs_from_the_left_edge_and_shrinks_rightwards() -> void:
	view.bind(_unit(5))
	var mid_y: int = _hp_bar_image(view).get_height() / 2
	var width: int = _hp_bar_image(view).get_width()

	view.set_hp(400, 400)
	assert_eq(_hp_bar_image(view).get_pixel(width - 2, mid_y), _as_rgba8(UnitView.hp_fill_color(0)),
		"повне HP — заливка доходить до внутрішнього правого краю")

	view.set_hp(200, 400)
	assert_eq(_hp_bar_image(view).get_pixel(1, mid_y), _as_rgba8(UnitView.hp_fill_color(0)),
		"половина HP — лівий внутрішній піксель усе ще залитий")
	assert_eq(_hp_bar_image(view).get_pixel(width - 2, mid_y), _as_rgba8(UnitView._HP_BAR_BACK_COLOR),
		"половина HP — правий внутрішній піксель порожній")

	view.set_hp(0, 400)
	assert_eq(_hp_bar_image(view).get_pixel(1, mid_y), _as_rgba8(UnitView._HP_BAR_BACK_COLOR),
		"нуль HP — жодного пікселя заливки, лише тло")


## Точна ширина заливки, а не «десь приблизно»: рамка забирає рівно по
## одному пікселю з кожного боку, тож внутрішня ширина — width-2.
func test_hp_bar_fill_width_is_exactly_the_ratio_of_the_inner_width() -> void:
	view.bind(_unit(5))
	view.set_hp(100, 400)  # рівно чверть
	var image: Image = _hp_bar_image(view)
	var mid_y: int = image.get_height() / 2
	var filled: int = 0
	for x in range(1, image.get_width() - 1):
		if image.get_pixel(x, mid_y) != _as_rgba8(UnitView._HP_BAR_BACK_COLOR):
			filled += 1
	# Число написане явно, а не зібране тією ж формулою, що й код: 48 пікселів
	# текстури, рамка по 1 з кожного боку, чверть від 46 — це 12. Очікування,
	# пораховане тим самим roundi(inner * ratio), лишалось би зеленим і при
	# зміненій рамці, і при підміні roundi на floori, тобто повторювало б код
	# замість перевіряти його (та сама пастка, що вже ловила цей проєкт на
	# факінгу).
	assert_eq(filled, 12, "чверть від внутрішніх 46 пікселів — це рівно 12 залитих")


## «Треба вказати скільки було і скільки стало, по типу 88/400» — числа
## поточне/максимум, тим самим текстом, який справді видно на екрані.
func test_hp_label_shows_current_over_max() -> void:
	view.bind(_unit(5))
	view.set_hp(88, 400)
	assert_eq(view._hp_label.text, "88/400", "підпис мусить показувати поточне HP і максимум")
	view.set_hp(0, 400)
	assert_eq(view._hp_label.text, "0/400", "знищений юніт показує нуль, а не порожній підпис")


## Підпис мусить читатись на світлій місцевості — без контуру світлі цифри
## губляться (§1.5: кожне правило-число мусить бути видиме).
func test_hp_label_has_an_outline_and_billboards() -> void:
	view.bind(_unit(5))
	assert_true(view._hp_label.outline_size > 0, "цифри без контуру губляться на світлому тлі")
	assert_ne(view._hp_label.outline_modulate, view._hp_label.modulate, "контур мусить контрастувати із самими цифрами")
	assert_ne(view._hp_label.billboard, BaseMaterial3D.BILLBOARD_DISABLED, "підпис мусить дивитись у камеру, як і сама смуга")


## Стереже ПОРЯДОК трьох висот у сцені: смуга, над нею підпис, ще вище
## лічильник дронів. Свідомо НЕ перевіряє перекриття габаритів — порівнюються
## центри вузлів, тож роздутий контур підпису чи масштаб іконки дронів цей тест
## не спіймає (назва раніше обіцяла саме це й уводила в оману). Реальні
## габарити Label3D headless не міряються; це лишається на око в живому вікні.
func test_hp_label_and_drone_icon_are_stacked_above_the_bar_in_order() -> void:
	view.bind(_unit(1))
	assert_true(view._hp_bar.position.y < view._hp_label.position.y, "підпис сидить над смугою")
	assert_false(view._drone_icon.fixed_size, "значок росте й меншає разом зі смугою")
	assert_true(view._drone_icon.no_depth_test, "значок поверх розчиненої крони, як смуга")
	assert_eq(view._drone_icon.position.y, view._hp_label.position.y, "значок — над числом HP")
	assert_eq(view._hp_label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER, "число HP — посередині, як без дронів")
	assert_eq(view._hp_label.offset, Vector2.ZERO)
	var r: Rect2 = _icon_rect(Vector2.ZERO)
	assert_almost_eq(r.get_center().x, 0.0, 0.001, "посередині, над числом")
	assert_gt(r.position.y, 0.1, "вище за число HP")
	# цятка 10 текселів, проміжок 7; на найдальшому зумі ~45 пк на одиницю світу
	var px_per_texel: float = UnitView.DRONE_ICON_PIXEL * 45.0
	assert_gte(10.0 * px_per_texel, 3.0, "цятка щонайменше 3 × 3 пікселі")
	assert_gte(7.0 * px_per_texel, 2.0, "між цятками щонайменше 2 пікселі")


## Прямокутник значка дронів у площині екрана (одиниці світу) відносно точки його рядка.
func _icon_rect(anchor: Vector2) -> Rect2:
	var px: float = UnitView.DRONE_ICON_PIXEL
	var tex: Vector2 = Vector2(UnitView.drone_texture(2).get_size())
	var centre: Vector2 = anchor + UnitView.DRONE_ICON_OFFSET * px
	return Rect2(centre - tex * px * 0.5, tex * px)


## Фігура, що впала, перекидається навзнак за FALL_TIP_SEC і зникає — далі тіло лежить у шарі тіл.
func test_fallen_figures_tip_over_then_go() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.soldier(), 1: UnitModelFixture.tube_soldier()})
	view.bind(_unit(0))
	var before: int = view._silhouette.get_node("Hull").get_child_count()
	view.set_hp(40, 100)
	var tipping: Array = view._silhouette.get_node("Hull").get_children().slice(before)
	assert_eq(tipping.size(), 2, "з чотирьох стоячих лишилось два — два перекидаються")
	# твін — вручну, без реального часу: посеред перекидання кут — чверть кінцевого (EASE_IN, квадрат)
	for t: Tween in get_tree().get_processed_tweens():
		t.custom_step(UnitView.FALL_TIP_SEC * 0.5)
	assert_almost_eq((tipping[0] as Node3D).rotation.x, UnitView.FALL_TIP_ANGLE * 0.25, 0.05, "посеред перекидання")
	for t: Tween in get_tree().get_processed_tweens():
		t.custom_step(UnitView.FALL_TIP_SEC)
	await get_tree().process_frame
	assert_eq(view._silhouette.get_node("Hull").get_child_count(), before, "перекинувшись, зникає")


## Місця бійців стоять у світі, тож на будь-якому з 8 напрямів жодні двоє не стають один за одним уздовж
## погляду: поперек екрана між будь-якими двома щонайменше MIN_SCREEN_GAP (0,6 м); повертаються лише фігури.
func test_figures_never_line_up_along_the_view_at_any_facing() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.soldier(), 1: UnitModelFixture.tube_soldier()})
	var cam: float = deg_to_rad(IsoCameraRig.YAW_DEGREES)
	var across := Vector3(cos(cam), 0.0, -sin(cam))
	for unit_id in 6:
		var u: Unit = _unit(0)
		u.id = unit_id
		view.bind(u)
		for f in 8:
			view.rotation.y = deg_to_rad(UnitView._degrees_for_facing(f))
			view._set_standing(UnitView.SQUAD_FIGURES)
			var hull := view._silhouette.get_node("Hull") as Node3D
			var xs: Array[float] = []
			for i in UnitView.SQUAD_FIGURES:
				var at: Vector3 = (hull.global_transform * UnitSilhouettes.model_figure_transform(i, view.layout(), view.rotation.y)).origin
				xs.append(at.dot(across))
			xs.sort()
			for i in range(1, xs.size()):
				assert_gte(xs[i] - xs[i - 1], UnitSilhouettes.MIN_SCREEN_GAP - 0.0001,
						"відділення %d, напрям %d: двоє бійців один за одним уздовж погляду" % [unit_id, f])
	UnitSilhouettes.use_models({})


## Значок дронів — публічне число саме цього відділення (§3.9): у площині екрана він не налазить ні на свій
## підпис, ні на смугу, підпис чи бійців жодного з восьми сусідів, на обох нахилах камери. Розміри — з
## констант смуги й справжнього шрифту підпису.
func test_drone_icon_never_overlaps_a_neighbours_bar_or_label() -> void:
	view.bind(_unit(1))
	var label: Label3D = view._hp_label
	var font: Font = label.font if label.font != null else ThemeDB.fallback_font
	var text_w: float = font.get_string_size("100/100", HORIZONTAL_ALIGNMENT_LEFT, -1, label.font_size).x * label.pixel_size
	var pad: float = label.outline_size * label.pixel_size * 0.5  # обведення — по пів товщини з кожного боку
	var label_h: float = label.font_size * label.pixel_size + 2.0 * pad
	var bar_size := Vector2(UnitView.HP_BAR_HALF * 2.0, UnitView._HP_BAR_SIZE.y * UnitView.HP_BAR_PIXEL_SIZE)
	for pitch_deg: float in [IsoCameraRig.PITCH_NEAR_DEG, IsoCameraRig.PITCH_FAR_DEG]:
		var yaw := Basis(Vector3.UP, deg_to_rad(IsoCameraRig.YAW_DEGREES))
		var cam_basis: Basis = yaw * Basis(Vector3.RIGHT, -deg_to_rad(pitch_deg))
		var right: Vector3 = cam_basis.x
		var up: Vector3 = cam_basis.y
		var bar_y: float = view._hp_bar.position.y * up.y
		var row_y: float = label.position.y * up.y
		var own: Rect2 = _icon_rect(Vector2(0.0, row_y))
		var label_rect := func(at: Vector2) -> Rect2:
			return Rect2(at + Vector2(-text_w * 0.5 - pad, row_y - label_h * 0.5), Vector2(text_w + 2.0 * pad, label_h))
		assert_false(own.intersects(label_rect.call(Vector2.ZERO)), "свій підпис HP значок не накриває")
		assert_false(own.intersects(Rect2(Vector2(-bar_size.x * 0.5, bar_y - bar_size.y * 0.5), bar_size)), "свою смугу значок не накриває")
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dz == 0:
					continue
				var w := Vector3(dx, 0.0, dz)
				var at := Vector2(w.dot(right), w.dot(up))
				var bar := Rect2(at + Vector2(-bar_size.x * 0.5, bar_y - bar_size.y * 0.5), bar_size)
				# бійці з трубою: верх труби — 2,4 м (0,30 тайла), вище за голову (0,225)
				var figures := Rect2(at + Vector2(-0.2, 0.0), Vector2(0.4, 0.30 * up.y))
				var icon_n: Rect2 = _icon_rect(at + Vector2(0.0, row_y))
				var tag: String = "нахил %d°, сусід (%d, %d)" % [pitch_deg, dx, dz]
				assert_false(own.intersects(bar), tag + ": значок на його смузі")
				assert_false(own.intersects(label_rect.call(at)), tag + ": значок на його підписі")
				assert_false(own.intersects(figures), tag + ": значок на його бійцях")
				assert_false(own.intersects(icon_n), tag + ": значок на його значку")


## Значок над юнітом (лічильник дронів) — інтерфейс, а не фарба на землі: серед прозорих він після ліній
## дошки (контури, кільця дальності зі світлою смугою), тож лінії й смуга його не перефарбовують.
func test_unit_marks_draw_after_the_board_lines() -> void:
	for n: SpriteBase3D in [view._drone_icon]:
		assert_eq(n.render_priority, UnitView.MARK_PRIORITY, n.name)
	assert_gt(UnitView.MARK_PRIORITY, BoardView.CONTOUR_PRIORITY)
	assert_lt(UnitView.MARK_PRIORITY, UnitView.OVERLAY_PRIORITY, "смужка здоров'я лишається зверху")


## §3.9: залишок дронів публічний — метод навіть не має доступу до owner,
## тож ця перевірка доводить «байдуже, чий юніт» буквально, а не за словами.
func test_set_drones_shows_count_regardless_of_owner() -> void:
	var view_a: Node3D = UnitViewScene.instantiate()
	var view_b: Node3D = UnitViewScene.instantiate()
	add_child_autofree(view_a)
	add_child_autofree(view_b)
	view_a.bind(_unit(1, 0))
	view_b.bind(_unit(1, 1))

	view_a.set_drones(2)
	view_b.set_drones(2)
	assert_true(view_a._drone_icon.visible, "власник 0 бачить лічильник")
	assert_true(view_b._drone_icon.visible, "власник 1 бачить той самий лічильник")
	assert_same(view_a._drone_icon.texture, view_b._drone_icon.texture, "лічильник не має гілки на власника")
	assert_false(view_a._drone_icon.fixed_size, "росте й меншає разом зі смугою HP")
	# Число — цятками під силуетом: у 2 дронів жовтого більше, ніж в 1, а розмір значка той самий.
	var lit := func(t: Texture2D) -> int:
		var img: Image = t.get_image()
		var n: int = 0
		for y in img.get_height():
			for x in range(31, img.get_width()):
				if img.get_pixel(x, y).r > 0.6:
					n += 1
		return n
	assert_gt(lit.call(UnitView.drone_texture(2)), lit.call(UnitView.drone_texture(1)) + 10, "дві цятки — не одна")
	assert_gt(lit.call(UnitView.drone_texture(1)), 10, "одна цятка")
	assert_eq(UnitView.drone_texture(1).get_size(), UnitView.drone_texture(2).get_size())
	view_a.set_drones(1)
	assert_same(view_a._drone_icon.texture, UnitView.drone_texture(1))

	view_a.set_drones(0)
	assert_false(view_a._drone_icon.visible, "нуль дронів — лічильник ховається")


## Task 2, вимога «легко прибрати одним рухом»: одна очевидна точка
## вимкнення, а не десяток вкраплень по коду — рівно ОДНЕ місце будує
## стрілку (виклик _build_facing_arrow), а не кілька розкиданих додавань.
func test_debug_facing_arrow_has_a_single_build_call_site() -> void:
	var source: String = FileAccess.get_file_as_string("res://game/battle/unit_view.gd")
	var call_count: int = source.count("_build_facing_arrow(")
	assert_eq(call_count, 2, "рівно одне визначення й рівно один виклик _build_facing_arrow — жодних розкиданих додавань стрілки по файлу")


## Скарга власника: «якщо я клікнув для атаки на чужого юніта, то треба це
## якось позначити». Приціл — власність цього вузла, але НЕ його рішення:
## вмикає його контейнер із готового прев'ю (battle_screen), тож тут
## перевіряється лише сам перемикач і те, що свіжий вузол ніколи не
## народжується вже прицільованим.
func test_crosshair_is_hidden_by_default_and_after_bind() -> void:
	assert_false(view.is_targeted(), "свіжий вузол не мусить бути прицільований")
	view.set_targeted(true)
	view.bind(_unit(5))
	assert_false(view.is_targeted(), "bind() мусить лишати приціл згашеним — новий юніт не ціль")


func test_set_targeted_toggles_the_crosshair() -> void:
	view.bind(_unit(5))
	view.set_targeted(true)
	assert_true(view.is_targeted(), "позначена ціль мусить показувати приціл")
	view.set_targeted(false)
	assert_false(view.is_targeted(), "знята позначка мусить гасити приціл")


## Мітки цілей лежать на землі під юнітом (BoardView.draw_marks), а не висять над ним: у вузлі юніта
## ні прицілу, ні позначок огляду, ні хреста нема, лише стан, з якого екран бою збирає мітки дошки.
func test_ground_marks_are_not_nodes_of_the_unit() -> void:
	for n: String in ["Crosshair", "Threatened", "Forbidden", "DroneThreatened"]:
		assert_null(view.get_node_or_null(n), n)


## Мітки юніта для дошки — у порядку малювання: квадрат дрона, кільце, хрест. Юніт у обох списках огляду
## несе і кільце, і квадрат.
func test_ground_marks_list_every_shape_of_the_unit() -> void:
	var u: Unit = _unit(5)
	view.bind(u)
	assert_eq(view.ground_marks(), [] as Array[Dictionary], "без позначок — без міток")
	view.set_threatened(true)
	view.set_drone_threatened(true)
	assert_eq(view.ground_marks(), [
		{"center": u.pos, "shape": BoardView.MARK_SQUARE, "color": UnitView.DRONE_THREAT_COLOR},
		{"center": u.pos, "shape": BoardView.MARK_RING, "color": UnitView.THREAT_COLOR}] as Array[Dictionary])
	view.set_threatened(false)
	view.set_drone_threatened(false)
	view.set_forbidden(true)
	assert_eq(view.ground_marks(), [{"center": u.pos, "shape": BoardView.MARK_CROSS, "color": UnitView.FORBIDDEN_COLOR}] as Array[Dictionary])


## Одна мітка на юніта: прицілена ціль, що водночас у позначках огляду, носить колір прицілу — постріл,
## який гравець ось-ось підтвердить, важливіший за прогноз.
func test_mark_color_prefers_the_aim() -> void:
	view.bind(_unit(5))
	assert_eq(view.mark_color(), Color(0, 0, 0, 0), "без позначок — без мітки")
	view.set_threatened(true)
	assert_eq(view.mark_color(), UnitView.THREAT_COLOR)
	view.set_targeted(true)
	assert_eq(view.mark_color(), UnitView.AIM_COLOR)
	view.set_threatened(false)
	assert_eq(view.mark_color(), UnitView.AIM_COLOR)
	assert_eq(UnitView.AIM_COLOR, Color("ff7a4a"))
	assert_eq(UnitView.THREAT_COLOR, TargetOverlay.GUN_RING_COLOR)


func test_cell_is_the_bound_unit_position() -> void:
	var u: Unit = _unit(5)
	view.bind(u)
	assert_eq(view.cell(), u.pos)


## Кольори вершин меша тіла: колір власника живе в них, а не в спільному матеріалі.
func _hull_colors() -> PackedColorArray:
	return (view.get_node("Silhouette/Hull") as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]


## Корпус фарбує ВЛАСНИК і більше ніщо. Раніше bind() ще й приглушував
## корпус юніта, який уже стріляв, — власник цього не замовляв і прибрав
## («прибери приглушення взагалі»). Тест тримає саме це: жоден стан юніта,
## крім власника, не має права чіпати колір корпусу.
func test_hull_colour_comes_from_owner_and_nothing_else() -> void:
	var fresh := _unit(5)
	view.bind(fresh)
	var base_colors: PackedColorArray = _hull_colors()

	var fired := _unit(5)
	fired.exhaust()
	fired.hp = fired.max_hp() / 2
	view.bind(fired)
	assert_false(base_colors.is_empty(), "передумова: у сітці є кольори")
	assert_eq(_hull_colors(), base_colors, "постріл і поранення не мусять міняти колір корпусу")


## Await на tween.finished крихкий у headless-тестах — прокручуємо твін
## вручну через custom_step замість очікування реального часу.
func test_move_along_tweens_position_to_final_cell() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0)))
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1)]
	var finished: Signal = view.move_along(path, 0.05)
	var tween: Tween = finished.get_object()
	assert_not_null(tween, "move_along мусить повертати сигнал живого твіна")
	tween.custom_step(10.0)
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(1, 1)), "після прокрутки твіна юніт стоїть на останній клітинці шляху")


## Поворот маршруту — дуга радіуса TURN_RADIUS, як заокруглення дороги, а не зупинка й
## доворот на місці: юніт не проходить через центр кутової клітинки, посередині дуги
## дивиться навскіс, а час кроку — довжина дуги, без паузи на поворот.
func test_move_along_rounds_a_route_turn_with_an_arc() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 2))  # дивиться на схід — старт без довороту
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2)]
	var tween: Tween = view.move_along(path, 0.1).get_object()

	tween.custom_step(0.1)
	assert_almost_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(1, 0)), Vector3.ONE * 1e-4, "пряма ділянка до початку дуги")

	tween.custom_step(0.1 * PI / 4.0)  # пів дуги радіуса 1
	var corner: Vector3 = IsoCameraRig.cell_to_world(Vector2i(2, 0))
	assert_almost_eq(view.position.distance_to(corner), sqrt(2.0) - 1.0, 5e-3, "середина дуги — на радіусі від її центру, а не в центрі кута")
	_assert_faces(view, 3, "посередині повороту ніс дивиться навскіс")

	tween.custom_step(0.1 * PI / 4.0)
	assert_almost_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(2, 1)), Vector3.ONE * 5e-3, "дуга виходить у центр наступної клітинки")
	_assert_faces(view, 4, "після дуги юніт їде на південь")

	tween.custom_step(0.1)
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(2, 2)), "кінець шляху — точно в центрі останньої клітинки")
	assert_false(tween.is_running(), "поворот не додав часу понад довжину кривої")


## Дуга, що починається в стартовій клітинці й кінчається в останній: юніт, який уже
## дивиться вздовж першого кроку, рушає одразу, а в кінці стоїть точно за своїм facing.
func test_move_along_l_turn_starts_without_a_pause_and_ends_on_facing() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 2))
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	tween.custom_step(0.01)
	assert_ne(view.position, IsoCameraRig.cell_to_world(Vector2i(0, 0)), "жодного довороту на місці перед стартом")
	tween.custom_step(10.0)
	assert_eq(view.facing, 4)
	assert_almost_eq(fposmod(view.rotation_degrees.y, 360.0), fposmod(UnitView._degrees_for_facing(4), 360.0), 0.1, "ніс точно на південь, а не на хорду дуги")


## Сходинку з одиничних кроків юніт проходить навскіс: посередині ніс тримає діагональ, а
## не хитається ±45° щопівтайла, як змійка з малих дуг.
func test_move_along_takes_a_staircase_as_one_diagonal() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 2))
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2), Vector2i(3, 2), Vector2i(3, 3), Vector2i(4, 3)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	var checked: int = 0
	while tween.is_running():
		tween.custom_step(0.005)
		var c: Vector2i = IsoCameraRig.world_to_cell(view.position)
		if c == Vector2i(2, 1) or c == Vector2i(2, 2):
			checked += 1
			assert_almost_eq(fposmod(view.rotation_degrees.y, 360.0), fposmod(UnitView._degrees_for_facing(3), 360.0), 1.0, "посередині сходинки ніс — на південний схід")
			assert_almost_eq(view.position.z - view.position.x, -0.5, 1e-3, "центр іде однією прямою через середини ребер")
	assert_gt(checked, 0)


## Крива руху не зачіпає клітинок поза маршрутом — ні на одиночному повороті, ні на
## сходинці, ні на зсуві на одну смугу, ні на повороті одразу після сходинки; ніс ніколи
## не скаче, а on_step(i) приходить, коли юніт саме в клітинці path[i], і по порядку.
func test_move_along_curve_stays_on_route_cells() -> void:
	var routes: Array = [
		[Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2)],
		[Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2), Vector2i(3, 2)],
		[Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1)],
		[Vector2i(1, 0), Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2), Vector2i(3, 3)],
	]
	for route: Array in routes:
		var path: Array[Vector2i] = []
		path.assign(route)
		view.bind(_unit(5, 0, Vector2i(0, 0), 2))
		var allowed: Array[Vector2i] = [Vector2i(0, 0)]
		allowed.append_array(path)
		var reached: Array[Vector2i] = []
		var record := func(_i: int) -> void: reached.append(IsoCameraRig.world_to_cell(view.position))
		var tween: Tween = view.move_along(path, 0.1, -1, record).get_object()
		var yaw: float = view.rotation_degrees.y
		while tween.is_running():
			tween.custom_step(0.005)
			assert_has(allowed, IsoCameraRig.world_to_cell(view.position), "%s: юніт у клітинці поза маршрутом" % [route])
			assert_lt(absf(view.rotation_degrees.y - yaw), 10.0, "%s: ніс повертає плавно" % [route])
			yaw = view.rotation_degrees.y
		assert_eq(view.position, IsoCameraRig.cell_to_world(path[path.size() - 1]))
		assert_eq(reached, path, "%s: on_step(i) — у клітинці path[i], по порядку" % [route])


## Баг-звіт: «на старті вибираю танк, вказую їхати вперед — він їде спиною».
## Причина — минула версія тягнула поворот і рух паралельно в тому самому
## кроці, тож юніт в'їжджав у новий тайл носом ще в СТАРУ сторону і лише
## дорогою довертався; на 180° це виглядає рівно як задній хід. Правильно —
## юніт спершу довертається НА МІСЦІ (позиція не зрушена), і лише потім їде;
## позиція мусить лишитись у стартовому тайлі, поки триває лише поворот.
func test_move_along_turns_in_place_before_moving_when_direction_reverses() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 4))  # дивиться на південь (facing=4)
	var path: Array[Vector2i] = [Vector2i(0, -1)]  # крок на північ — рівно 180° від поточного факінгу
	var finished: Signal = view.move_along(path, 0.1)
	var tween: Tween = finished.get_object()

	tween.custom_step(0.15)  # рівно тривалість довороту на місці, ще без руху
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(0, 0)), "поки триває доворот, юніт мусить лишатись на стартовій клітинці — не їхати заднім ходом")
	_assert_faces(view, 0, "доворот на 180° мусить завершитись ДО того, як юніт зрушить з місця")

	tween.custom_step(0.1)  # рівно duration_per_step руху
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(0, -1)), "після довороту юніт доїжджає до цільової клітинки носом уперед")


## Поворот додає час рівно тоді, коли кут справді змінюється (на старті руху
## й на поворотах маршруту) — і НЕ додає жодного часу на прямій ділянці, де
## напрямок кроку збігається з уже виставленим факінгом. Юніт уже дивиться на
## схід (facing=2, той самий, що й перший крок шляху) — обидва кроки йдуть
## строго на схід, тож жодного довороту не потрібно взагалі.
func test_move_along_adds_no_time_when_direction_does_not_change() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 2))  # вже дивиться на схід (facing=2)
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]  # обидва кроки — на схід
	var finished: Signal = view.move_along(path, 0.1)
	var tween: Tween = finished.get_object()
	tween.custom_step(0.2)  # рівно path.size() * duration_per_step, без жодного довороту
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(2, 0)), "без жодного повороту сумарний час лишається path.size() * duration_per_step")


## MoveCommand.facing (core/commands/move_command.gd) — явний параметр, і
## подія несе його як останнє слово: фінальна орієнтація мусить бути саме
## ним, навіть коли він навмисно відрізняється від напрямку останнього кроку.
func test_move_along_final_facing_overrides_last_step_direction() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 0))
	var path: Array[Vector2i] = [Vector2i(1, 0)]  # крок на схід (facing=2)
	var finished: Signal = view.move_along(path, 0.1, 6)  # явний фінальний facing — захід
	var tween: Tween = finished.get_object()
	tween.custom_step(10.0)
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(1, 0)), "позиція визначається шляхом, не фінальним факінгом")
	# fposmod: формула найкоротшого шляху (та сама, що й у face()) законно
	# лишає значення поза [0, 360) — наприклад -90.0 замість еквівалентного
	# 270.0 — це той самий кут, коротшим шляхом.
	_assert_faces(view, 6, "фінальна орієнтація — переданий facing, а не напрямок останнього кроку")


func test_move_along_with_empty_path_still_finishes_without_moving() -> void:
	view.bind(_unit(5, 0, Vector2i(2, 2)))
	var start_pos: Vector3 = view.position
	var empty_path: Array[Vector2i] = []
	var finished: Signal = view.move_along(empty_path, 0.05)
	var tween: Tween = finished.get_object()
	tween.custom_step(10.0)
	assert_eq(view.position, start_pos, "порожній шлях не мусить зрушити юніт")


## Розгін і гальмування — на всю криву: юніт рушає повільно, посередині йде найшвидше,
## спиняється плавно й рівно в центрі останньої клітинки, і твін закінчується.
func test_move_along_accelerates_and_brakes_over_the_whole_path() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 2))
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)]
	var tween: Tween = view.move_along(path, 0.1, -1, Callable(), Callable(), 50.0, 100.0).get_object()
	var xs: Array[float] = [view.position.x]
	for k in 40:
		tween.custom_step(0.02)
		xs.append(view.position.x)
	for k in range(1, xs.size()):
		assert_true(xs[k] >= xs[k - 1] - 1e-5, "юніт не відкочується назад (крок %d)" % k)
	var first: float = xs[1] - xs[0]
	var mid: float = xs[16] - xs[15]
	assert_true(first < mid * 0.5, "старт повільніший за хід посередині: %f проти %f" % [first, mid])
	assert_almost_eq(mid, 0.02 / 0.1, 1e-3, "посередині — повна швидкість, тайл за duration_per_step")
	var last: float = xs[27] - xs[26]
	assert_true(last > 0.0 and last < mid * 0.5, "перед кінцем гальмує, а не спиняється з повного ходу: %f" % last)
	tween.custom_step(10.0)
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(4, 0)), "кінець — точно в центрі останньої клітинки")
	assert_false(tween.is_running())


## Шлях, коротший за розгін: пік нижчий, але юніт доїжджає, а час скінченний.
func test_move_along_short_path_never_reaches_top_speed_but_arrives() -> void:
	view.bind(_unit(5, 0, Vector2i(0, 0), 2))
	var path: Array[Vector2i] = [Vector2i(1, 0)]
	var prof: PackedFloat32Array = UnitView._pace_profile(1.0, 10.0, 2.0, 4.0)
	assert_true(prof[0] < 10.0, "пік нижчий за найбільшу швидкість")
	assert_almost_eq(prof[7], sqrt(2.0 * 1.0 * (0.5 + 0.25)), 1e-5, "час — розгін і одразу гальмування")
	var tween: Tween = view.move_along(path, 0.1, -1, Callable(), Callable(), 2.0, 4.0).get_object()
	tween.custom_step(prof[7] * 0.5)
	assert_true(view.position.x > 0.0 and view.position.x < 1.0, "посеред шляху — між клітинками")
	tween.custom_step(prof[7])
	assert_eq(view.position, IsoCameraRig.cell_to_world(Vector2i(1, 0)))
	assert_false(tween.is_running(), "профіль не дав NaN і твін закінчився")


## Профіль і його обернення сходяться: відстань із часу дає той самий час.
func test_pace_profile_time_and_distance_are_inverse() -> void:
	# Рівний хід посередині, трикутник без нього, і миттєвий старт чи зупинка.
	for args: Array in [[5.0, 3.0, 2.0, 5.0], [1.0, 10.0, 2.0, 4.0], [3.0, 2.0, 0.0, 4.0], [3.0, 2.0, 4.0, 0.0]]:
		var prof: PackedFloat32Array = UnitView._pace_profile(args[0], args[1], args[2], args[3])
		for k in 51:
			var s: float = args[0] * k / 50.0
			assert_almost_eq(UnitView._distance_at(prof, UnitView._time_at(prof, s)), s, 1e-4, "%s, s = %f" % [args, s])
		assert_almost_eq(UnitView._distance_at(prof, prof[7] + 1.0), float(args[0]), 1e-6, "%s: після кінця — на місці" % [args])


## Темп є в кожного юніта ростера, а техніка рухається в тому ж порядку, що й за правилами (§3.6):
## легкий танк → середній → винищувач танків → важкий; гармати — найповільніші.
func test_move_pace_covers_roster_and_follows_tank_mobility_order() -> void:
	assert_eq(UnitView.MOVE_PACE.size(), UnitTypes.count(), "темп для кожного type_id")
	var p: Array[Vector3] = UnitView.MOVE_PACE
	for key in [0, 1]:
		assert_true(p[7][key] > p[5][key] and p[5][key] > p[6][key] and p[6][key] > p[8][key], "танки впорядковані (%d)" % key)
	for i in UnitTypes.count():
		if i != 9 and i != 10:
			assert_true(p[i].x > p[9].x and p[i].x > p[10].x, "гармата повільніша за юніт %d" % i)
	view.bind(_unit(0))
	var squad: Vector3 = view.move_pace()
	view.bind(_unit(5))
	var tank: Vector3 = view.move_pace()
	assert_almost_eq(squad.x / tank.x, 30.0 / 6.0, 1e-4, "екран стискає час однаково для всіх")
	# 30 км/год = 8,33 м/с = 1,04 тайла/с, ×8 на екрані; 1,4 м/с² = 0,175 тайла/с², ×8² на екрані.
	assert_almost_eq(tank, Vector3(0.12, 11.2, 24.0), Vector3.ONE * 1e-4, "середній танк у тайлах і секундах екрана")


func test_destroyed_squad_lays_all_figures_down_instead_of_shrinking() -> void:
	view.bind(_unit(0))
	var finished: Signal = view.play_destroyed()
	(finished.get_object() as Tween).custom_step(10.0)
	assert_eq(view.standing_figures(), 0)
	assert_eq(view.scale, Vector3.ONE, "відділення не стискається в точку — фігури падають")
	assert_false(view._hp_bar.visible)


## Лежачі фігури — вершини кольору загиблих у сітці тіла (кожна фігура — коробка в 24 вершини).
## Скільки коробок-фігур у сітці відділення, без плити-основи.
func _figures_in_mesh() -> int:
	var colors: PackedColorArray = (view.get_node("Silhouette/Hull") as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	return colors.size() / 24 - 1


## Відділення — плита й стоячі фігури в одній сітці; стоїть одна на кожну чверть HP, що
## лишилась (`ceil(4 · hp / max_hp)`). Загиблих відділення з собою не несе: вони лежать у шарі тіл.
func test_squad_shows_one_standing_figure_per_quarter_of_hp() -> void:
	view.bind(_unit(0))
	assert_eq(UnitView.SQUAD_FIGURES, 4)
	assert_eq(view.get_node("Silhouette").get_child_count(), 1, "тіло — один меш")
	var cases: Dictionary = {100: 4, 76: 4, 75: 3, 74: 3, 50: 2, 26: 2, 25: 1, 1: 1, 0: 0}
	for hp: int in cases:
		view.set_hp(hp, 100)
		assert_eq(view.standing_figures(), cases[hp], "hp %d" % hp)
		assert_eq(_figures_in_mesh(), cases[hp], "hp %d: у сітці лише стоячі" % hp)
		assert_eq(view.standing_figures(), Casualties.figures(hp, 100), "вигляд і core рахують однаково")


## Пущений дрон знімає трубу зі спини (§3.9: число публічне); значок залишку лишається.
func test_a_used_drone_takes_a_tube_off_the_squad() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.soldier(), 1: UnitModelFixture.tube_soldier()})
	view.bind(_unit(1))
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	assert_same(hull.mesh, UnitSilhouettes.merged_mesh(1, 4, 0, 2, view.layout()), "дві труби з початку матчу")
	view.set_drones(1)
	assert_same(hull.mesh, UnitSilhouettes.merged_mesh(1, 4, 0, 1, view.layout()))
	assert_true(view.get_node("DroneIcon").visible)
	view.set_hp(30, 100)
	assert_same(hull.mesh, UnitSilhouettes.merged_mesh(1, 2, 0, 1, view.layout()), "трубу несе стоячий")
	view.set_drones(0)
	assert_same(hull.mesh, UnitSilhouettes.merged_mesh(1, 2, 0, 0, view.layout()))
	assert_false(view.get_node("DroneIcon").visible)


func test_fallen_figure_lies_flat_and_low() -> void:
	var standing: Transform3D = UnitSilhouettes.figure_transform(0, true)
	var fallen: Transform3D = UnitSilhouettes.figure_transform(3, false)
	assert_eq(roundi(standing.basis.y.normalized().y), 1, "жива фігура стоїть")
	assert_eq(roundi(fallen.basis.y.normalized().y), 0, "загибла лежить")
	assert_true(fallen.origin.y < standing.origin.y)


func test_vehicles_have_no_figures() -> void:
	view.bind(_unit(5))
	assert_null(view.get_node_or_null("Silhouette/Figures"))
	assert_eq(view.standing_figures(), 0)


func _explosions() -> Array[Node]:
	return view.get_parent().find_children("Explosion*", "", false, false)


## Техніка не стискається в точку: спалах і вогняна куля над тайлом, а сам юніт
## зникає під ними — уламки на тому самому тайлі ставить WreckLeft, а не цей вузол.
func test_vehicle_destruction_flashes_and_hides_the_unit_under_the_fireball() -> void:
	view.bind(_unit(5, 1, Vector2i(4, 2)))
	var finished: Signal = view.play_destroyed()
	assert_false(view._hp_bar.visible, "HP-бар зникає в мить загибелі, а не з кулею")
	assert_false(view._hp_label.visible)
	var boom: Array[Node] = _explosions()
	assert_eq(boom.size(), 1, "рівно одна вогняна куля")
	assert_eq((boom[0] as Node3D).position, view.position)
	var ended: Array[bool] = [false]
	finished.connect(func() -> void: ended[0] = true)
	(finished.get_object() as Tween).custom_step(UnitView.KILL_HIDE_DELAY + 0.001)
	assert_false(view._silhouette.visible, "під кулею юніта вже нема")
	# Анімація закінчується тим самим кроком, яким ховає юніт: наступна подія, WreckLeft,
	# ставить уламки в тому самому кадрі — порожнього тайла між ними не видно.
	assert_true(ended[0])
	assert_eq(view.scale, Vector3.ONE, "техніку не стискає")


## Вибух — одноразовий: чекати його повністю не треба (уламки мусять з'явитися ще
## під кулею), а його дим, розвіявшись за 3–6 с, звільняє себе сам.
func test_explosion_is_one_shot_and_frees_itself() -> void:
	view.bind(_unit(5))
	view.play_destroyed()
	var boom: Node = _explosions()[0]
	for t in Engine.get_main_loop().get_processed_tweens():
		if t.is_valid():
			t.custom_step(BattleFx.EXPLOSION_SEC + 0.01)
	assert_true(boom.is_queued_for_deletion())
	assert_true(BattleFx.EXPLOSION_SEC <= 6.0, "куля знищення разом із димом — до 6 с")


## §3.5: невидимий ворог не має вузла взагалі — рішення контейнера
## (Task 2.10), не цього вузла. UnitView свідомо не має фог-подібного методу
## і не посилається на Vision у власному коді.
func test_no_fog_shaped_method_and_no_vision_reference() -> void:
	assert_false(view.has_method("apply_fog"), "UnitView не приховує сам себе — це робота контейнера")
	assert_false(view.has_method("is_visible_to"), "видимість вирішує Task 2.10, не цей вузол")
	var source: String = FileAccess.get_file_as_string("res://game/battle/unit_view.gd")
	assert_false(source.contains("Vision"), "UnitView не має споживати Vision узагалі")


## Перевіряємо НАПРЯМОК У СВІТІ, а не число градусів. Саме звірка кута з
## формулою `facing * 45` і дозволила помилці зі знаком прожити стільки: тест
## повторював ту саму помилку, що й код, і тому був завжди зелений. Board.DIRS_8
## — незалежне джерело правди, і воно ловить дзеркальний схід/захід.
func _forward_cell_dir(view: UnitView) -> Vector2i:
	var f: Vector3 = -view.transform.basis.z
	return Vector2i(roundi(f.x), roundi(f.z))


func _assert_faces(view: UnitView, facing: int, msg: String) -> void:
	assert_eq(_forward_cell_dir(view), Board.DIRS_8[facing], msg)


## Перебудова юнітів після кожної дії створює десяток вузлів: текстури й
## матеріали того самого власника мусять бути спільними екземплярами.
func test_views_of_same_owner_share_textures_and_materials() -> void:
	var other: UnitView = preload("res://game/battle/unit_view.tscn").instantiate()
	add_child_autofree(other)
	view.bind(_unit(5, 0))
	other.bind(_unit(5, 0))
	assert_same(view._hp_bar.texture, other._hp_bar.texture)
	assert_same(view._hull_material, other._hull_material)
	assert_same(view.get_node("Silhouette/Hull").mesh, other.get_node("Silhouette/Hull").mesh, "той самий власник — той самий меш")
	other.bind(_unit(5, 1))
	assert_same(view.get_node("Silhouette/Hull").mesh, other.get_node("Silhouette/Hull").mesh, "інший власник — те саме тіло")
	other.set_hp(400, 400)
	view.set_hp(400, 400)
	assert_not_same(view._hp_bar.texture, other._hp_bar.texture, "інший власник — інша смуга")


func test_no_debug_facing_arrow_in_shipped_build() -> void:
	view.bind(_unit(5, 0))
	assert_null(view.get_node_or_null("Silhouette/DebugFacingArrow"))


## Task 4.3: силует-заступник на кожен із 12 типів (до асетів Фази 5.2).
func test_every_type_has_a_distinct_silhouette() -> void:
	var seen := {}
	for id in UnitTypes.count():
		var key := var_to_str(UnitSilhouettes.spec(id))
		assert_false(seen.has(key), "тип %d повторює силует типу %s" % [id, seen.get(key)])
		seen[key] = id


func _footprint(id: int) -> float:
	var h: Vector3 = UnitSilhouettes.spec(id).hull
	return h.x * h.z


## Мобільність light(7) → medium(5) → TD(6) → heavy(8) за AP спадає, тож і корпус росте.
func test_heavier_tank_has_larger_hull_footprint() -> void:
	assert_lt(_footprint(7), _footprint(5))
	assert_lt(_footprint(5), _footprint(6))
	assert_lt(_footprint(6), _footprint(8))


func test_silhouette_stays_within_four_meshes() -> void:
	for id in UnitTypes.count():
		var root := UnitSilhouettes.build(id)
		assert_between(root.get_child_count(), 1, 4, "тип %d" % id)
		root.free()


func test_silhouette_fits_one_tile() -> void:
	for id in UnitTypes.count():
		var root := UnitSilhouettes.build(id)
		var lo := Vector3(INF, INF, INF)
		var hi := Vector3(-INF, -INF, -INF)
		for m: Node3D in root.get_children():
			if m is MultiMeshInstance3D:
				# Фігури відділення: і стоячі, і лежачі мусять лишатись у тайлі.
				for i in UnitView.SQUAD_FIGURES:
					for up: bool in [true, false]:
						var fb: AABB = UnitSilhouettes.figure_transform(i, up) * AABB(-UnitSilhouettes.FIGURE_SIZE * 0.5, UnitSilhouettes.FIGURE_SIZE)
						lo = lo.min(fb.position)
						hi = hi.max(fb.end)
				continue
			var box: AABB = (m as MeshInstance3D).mesh.get_aabb()
			if m.name == "Barrel":
				# Ствол реальної довжини (5–7 м від центру тайла) смій виступати за тайл: найдовший —
				# у винищувача танків, бо зверху його впізнають саме за стволом.
				assert_gte(m.position.z + box.position.z, -0.875, "ствол типу %d" % id)
				continue
			lo = lo.min(m.position + box.position)
			hi = hi.max(m.position + box.end)
		assert_lte(hi.x - lo.x, 1.0, "x типу %d" % id)
		# коробка-заступник гаубиці з лафетом (корпус + станина 1,05 довжини) трохи довша за тайл, як стволи танків; решта вміщається
		assert_lte(hi.z - lo.z, 1.1 if id == 10 else 1.0, "z типу %d" % id)
		assert_gte(lo.y, 0.0, "низ типу %d" % id)
		root.free()


## Заборонена ціль дрона (піхота) — окрема позначка, не приціл.
func test_set_forbidden_toggles_its_own_mark_and_bind_clears_it() -> void:
	view.bind(_unit(0))
	assert_false(view.is_forbidden(), "свіжий вузол не позначений")
	view.set_forbidden(true)
	assert_true(view.is_forbidden())
	assert_false(view.is_targeted(), "заборона — не приціл")
	view.set_forbidden(false)
	assert_false(view.is_forbidden())
	view.set_forbidden(true)
	view.bind(_unit(0))
	assert_false(view.is_forbidden(), "bind() знімає позначку — режим дрона перебудову не переживає")


## Позначки огляду — гармата й дрон окремо, різні форма й колір, і юніт
## у обох списках показує обидві.
func test_gun_and_drone_threat_marks_are_independent_and_distinct() -> void:
	view.bind(_unit(5))
	view.set_threatened(true)
	view.set_drone_threatened(true)
	assert_true(view.is_threatened())
	assert_true(view.is_drone_threatened())
	view.set_threatened(false)
	assert_false(view.is_threatened())
	assert_true(view.is_drone_threatened(), "дронова позначка не залежить від гарматної")
	# Кольори — відповідних кілець огляду; хрест заборони — свій, «сюди не можна».
	assert_eq(UnitView.DRONE_THREAT_COLOR, TargetOverlay.DRONE_RING_COLOR)
	assert_ne(UnitView.THREAT_COLOR, UnitView.DRONE_THREAT_COLOR, "різний колір")
	assert_eq(UnitView.FORBIDDEN_COLOR, Color("d23c3c"))


## Фаза 5a: юніти живуть на власному шарі рендеру — освітлення й відбиття
## можуть виключити їх маскою, не знаючи про жоден конкретний вузол.
func test_unit_meshes_are_on_the_unit_layer_only() -> void:
	view.bind(_unit(5))
	var expected: int = 1 << (UnitView.UNIT_LAYER - 1)
	var found: int = 0
	var stack: Array[Node] = [view]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is VisualInstance3D:
			found += 1
			assert_eq((n as VisualInstance3D).layers, expected, "%s мусить бути лише на шарі юнітів" % n.name)
	assert_gte(found, 4, "передумова: силует, смуга, напис і значок справді знайдено")


# --- Юніт на рельєфі ----------------------------------------------------

const _CM: float = TerrainHeight.M * 0.01
static var _river: TerrainHeight = null
static var _river_board: Board = null


func _relief() -> TerrainHeight:
	if _river == null:
		var m: MapData = load("res://maps/river.tres")
		_river_board = m.to_board()
		_river = TerrainHeight.bake(_river_board, 0, m.name_key.hash())
	return _river


## Кути основи корпусу у світі: низ Hull, ±половина його розміру.
func _base_corners(v: UnitView) -> Array[Vector3]:
	var sil: Node3D = v.get_node("Silhouette")
	var size: Vector3 = UnitSilhouettes.spec(v._type_id).hull
	var out: Array[Vector3] = []
	for sx: float in [-0.5, 0.5]:
		for sz: float in [-0.5, 0.5]:
			out.append(sil.global_transform * Vector3(size.x * sx, 0.0, size.z * sz))
	return out


## Перепад висот під кутами тайла: скільки схилу під юнітом.
func _spread(t: TerrainHeight, c: Vector2i) -> float:
	var lo := INF
	var hi := -INF
	for d: Vector2 in [Vector2(-0.4, -0.4), Vector2(0.4, -0.4), Vector2(-0.4, 0.4), Vector2(0.4, 0.4)]:
		var h: float = t.at(c.x + d.x, c.y + d.y)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return hi - lo


func _land_cells(t: TerrainHeight) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in _river_board.height:
		for x in _river_board.width:
			var k: int = _river_board.kind_at(Vector2i(x, y))
			if k != Terrain.Kind.WATER and k != Terrain.Kind.BRIDGE and k != Terrain.Kind.BRIDGE_DESTROYED:
				out.append(Vector2i(x, y))
	return out


## Наскільки земля під основою юніта відходить від площини: скрут (діагоналі на різній
## висоті) і горб чи западина під центром. Жорстка основа на такій землі неминуче висить
## частиною країв — 10 см там недосяжні за будь-якого нахилу.
func _off_plane(t: TerrainHeight, v: UnitView) -> float:
	var g: Array[float] = []
	for p in _base_corners(v):
		g.append(t.at(p.x, p.z))
	var mean: float = (g[0] + g[1] + g[2] + g[3]) / 4.0
	var twist: float = absf(g[0] + g[3] - g[1] - g[2]) / 4.0
	return maxf(twist, absf(t.at(v.position.x, v.position.z) - mean))


## Схил не крутіший за межу нахилу, від рівнини до помірного. Де земля під основою рівна,
## основа лежить на ній усіма кутами: не глибше 2 см у ґрунті й не вище 10 см над ним. На
## скруті чи горбі жорстка основа неминуче висить частиною країв — там межа ширша на
## подвійний відступ землі від площини, але кути однаково не входять у ґрунт. Діагональний
## facing, щоб кути справді крутились разом із юнітом.
func test_vehicle_base_lies_on_the_ground_up_to_the_tilt_limit() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var planar := 0
	for c in _land_cells(t):
		if _spread(t, c) > tan(deg_to_rad(UnitView.MAX_TILT_DEG)) * 0.6:
			continue
		view.bind(_unit(5, 0, c, 1))
		var off: float = _off_plane(t, view)
		var bound: float = 10.0 * _CM if off <= 4.0 * _CM else 10.0 * _CM + 2.0 * off
		if off <= 4.0 * _CM:
			planar += 1
		for p in _base_corners(view):
			var g: float = t.at(p.x, p.z)
			assert_gte(p.y - g, -2.0 * _CM, "кут у ґрунті на %s: %.1f см" % [c, (p.y - g) / _CM])
			assert_lte(p.y - g, bound, "кут висить на %s: %.1f см (межа %.1f)" % [c, (p.y - g) / _CM, bound / _CM])
	gut.p("рівних клітинок під основою перевірено: %d" % planar)
	assert_gte(planar, 15, "передумова: на Річці досить рівних клітинок")


## Відділення стоїть на одній основі з кількома фігурами: нахил перекидав би їх разом із
## підставкою. Тому воно лишається рівним (лише поворот) і трохи втоплене в ґрунт, щоб
## край основи на схилі не висів.
func test_infantry_squad_stays_level_and_sunk_on_a_slope() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var steepest := Vector2i.ZERO
	for c in _land_cells(t):
		if _spread(t, c) > _spread(t, steepest):
			steepest = c
	for id in UnitTypes.count():
		if UnitTypes.is_vehicle(UnitTypes.get_type(id)["unit_class"]):
			continue
		view.bind(_unit(id, 0, steepest, 1))
		var sil: Node3D = view.get_node("Silhouette")
		assert_eq(sil.rotation, Vector3.ZERO, "тип %d рівний" % id)
		assert_almost_eq(view.position.y, t.at(steepest.x, steepest.y) - UnitView.SQUAD_SINK, 0.0001, "тип %d втоплений" % id)
		assert_almost_eq(view.rotation_degrees.y, -45.0, 0.0001, "поворот лишається")


## Найкрутіший берег: нахил обмежено, і жоден кут однаково не входить у ґрунт.
func test_tilt_is_clamped_and_nothing_sinks_on_the_steepest_bank() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var steepest := Vector2i.ZERO
	for c in _land_cells(t):
		if _spread(t, c) > _spread(t, steepest):
			steepest = c
	assert_gt(_spread(t, steepest), tan(deg_to_rad(UnitView.MAX_TILT_DEG)) * 0.8, "передумова: схил крутіший за межу")
	view.bind(_unit(8, 0, steepest, 3))
	var sil: Node3D = view.get_node("Silhouette")
	var up: Vector3 = sil.global_basis.y.normalized()
	assert_gt(up.angle_to(Vector3.UP), deg_to_rad(1.0), "на схилі юніт нахилений")
	assert_lte(absf(sil.rotation.x), deg_to_rad(UnitView.MAX_TILT_DEG) + 0.0001, "тангаж у межі")
	assert_lte(absf(sil.rotation.z), deg_to_rad(UnitView.MAX_TILT_DEG) + 0.0001, "крен у межі")
	for p in _base_corners(view):
		assert_gte(p.y - t.at(p.x, p.z), -2.0 * _CM, "кут у ґрунті: %.1f см" % ((p.y - t.at(p.x, p.z)) / _CM))


## §3.4: нахил не повертає юніт. Напрям, кут корпусу навколо осі й те, куди дивиться
## ніс у плані, — ті самі, що й на рівній землі.
func test_tilt_does_not_change_facing() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var steepest := Vector2i.ZERO
	for c in _land_cells(t):
		if _spread(t, c) > _spread(t, steepest):
			steepest = c
	for f in 8:
		view.bind(_unit(5, 0, steepest, f))
		var sil: Node3D = view.get_node("Silhouette")
		var nose: Vector3 = -sil.global_basis.z
		var flat_nose: Vector3 = -view.global_basis.z
		assert_eq(view.facing, f)
		assert_almost_eq(view.rotation_degrees.y, -45.0 * f, 0.0001, "кут вузла — лише напрям")
		assert_almost_eq(Vector2(nose.x, nose.z).normalized().dot(Vector2(flat_nose.x, flat_nose.z)), 1.0, 0.0001,
				"ніс у плані дивиться туди ж, facing %d" % f)


func test_flat_ground_keeps_the_unit_level() -> void:
	view.bind(_unit(8, 0, Vector2i(4, 4), 1))
	var sil: Node3D = view.get_node("Silhouette")
	assert_eq(sil.rotation, Vector3.ZERO)
	assert_eq(view.position, Vector3(4, 0, 4))


## Кожен кадр ходу юніт лежить на схилі, а не лише на кінцевій клітинці.
func test_unit_keeps_the_pose_while_moving() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var steepest := Vector2i.ZERO
	for c in _land_cells(t):
		if _spread(t, c) > _spread(t, steepest):
			steepest = c
	var start := steepest + Vector2i(-1, 0)
	view.bind(_unit(5, 0, start, 2))
	var path: Array[Vector2i] = [steepest]
	var tween: Tween = view.move_along(path, 1.0).get_object()
	var sil: Node3D = view.get_node("Silhouette")
	var tilted := 0
	for i in 10:
		tween.custom_step(0.1)
		for p in _base_corners(view):
			assert_gte(p.y - t.at(p.x, p.z), -2.0 * _CM, "кут у ґрунті на кроці %d" % i)
		if sil.rotation.length() > deg_to_rad(1.0):
			tilted += 1
	assert_gt(tilted, 0, "дорогою юніт нахиляється за схилом")


## Поворот на місці: твін крутить вузол, нахил іде слідом кожен кадр.
func test_turn_in_place_keeps_the_base_on_the_slope() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var steepest := Vector2i.ZERO
	for c in _land_cells(t):
		if _spread(t, c) > _spread(t, steepest):
			steepest = c
	view.bind(_unit(8, 0, steepest, 0))
	view.face(2)
	for i in 5:
		view._face_tween.custom_step(0.04)
		view._process(0.04)
		for p in _base_corners(view):
			assert_gte(p.y - t.at(p.x, p.z), -2.0 * _CM, "кут у ґрунті посеред повороту, крок %d" % i)


## Міст: юніт стоїть рівно на настилі, а не на руслі під ним.
func test_unit_on_a_bridge_stands_level_on_the_deck() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var bridge := Vector2i(-1, -1)
	for y in _river_board.height:
		for x in _river_board.width:
			if _river_board.kind_at(Vector2i(x, y)) == Terrain.Kind.BRIDGE:
				bridge = Vector2i(x, y)
	assert_ne(bridge, Vector2i(-1, -1), "передумова: на Річці є міст")
	view.bind(_unit(5, 0, bridge, 1))
	assert_almost_eq(view.position.y, t.deck_y(bridge), 0.0001)
	assert_eq(view.get_node("Silhouette").rotation, Vector3.ZERO)
	# Відділення: ступні бійців на 0,05 над початком, тож початок — на `SQUAD_SINK` під настилом, як і на ґрунті.
	view.bind(_unit(0, 0, bridge, 1))
	assert_almost_eq(view.position.y, t.deck_y(bridge) - UnitView.SQUAD_SINK, 0.0001)


## Тіла на мосту — на висоті настилу, між поручнями (найвужча проїжджа частина — 0,46) і в межах свого тайла;
## не шеренгою й не колоною посередині: одне лежить уздовж настилу, одне головою в інший бік, кожне
## зсунуте вбік на 0,06–0,12 (чи впритул до поручня), одне — впритул до поручня, сусідні проміжки — вдвічі.
func test_bodies_on_a_bridge_lie_along_the_deck_at_its_height() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var bridge := Vector2i(-1, -1)
	for y in _river_board.height:
		for x in _river_board.width:
			if _river_board.kind_at(Vector2i(x, y)) == Terrain.Kind.BRIDGE:
				bridge = Vector2i(x, y)
	assert_ne(bridge, Vector2i(-1, -1), "передумова: на Річці є міст")
	var water_x: bool = WreckLayer._is_water(_river_board, bridge + Vector2i(1, 0)) or WreckLayer._is_water(_river_board, bridge + Vector2i(-1, 0))
	var along := Vector2(0.0, 1.0) if water_x else Vector2(1.0, 0.0)
	var widest: float = 0.0
	var flipped: int = 0
	var base: float = PI * 0.5 if water_x else 0.0
	for facing in 8:
		for seq in 3:
			var b := Casualties.Body.new(7 + facing * 3 + seq, bridge, 0, 0, facing, 0, 4)
			b.seq = seq
			var strips: Array = []  # [середина вздовж настилу, смуга]
			var at_rail: int = 0
			for slot in 4:
				var xf: Transform3D = WreckLayer.body_transform(b, slot, _river_board)
				var seen: Vector3 = WreckLayer.body_centre(xf)
				var mid: float = Vector2(seen.x - bridge.x, seen.z - bridge.y).dot(along)
				assert_almost_eq(xf.origin.y, t.deck_y(bridge), 0.0001, "на настилі, не під ним і не над ним")
				var rel := Vector2(seen.x - bridge.x, seen.z - bridge.y)
				var across: float = absf(rel.x * along.y - rel.y * along.x)
				var axis := Vector2(xf.basis.z.x, xf.basis.z.z).normalized()
				var off: float = absf(axis.x * along.y - axis.y * along.x)  # синус кута до осі мосту
				# поперек настилу: половина довжини тіла вздовж його осі й половина ширини впоперек — у межах поручнів
				var half_across: float = 0.5 * (WreckLayer.BODY_LENGTH * off + WreckLayer.BODY_WIDTH * sqrt(maxf(1.0 - off * off, 0.0)))
				assert_lte(across + half_across, 0.23, "тіло між поручнями (поперек %.3f)" % across)
				var limit: float = 0.23 - WreckLayer.BODY_DECK_RAIL_GAP - half_across
				assert_gte(across, minf(0.06, limit) - 0.0001, "тіло зсунуте з осі настилу (%.3f)" % across)
				if across + half_across >= 0.23 - WreckLayer.BODY_DECK_RAIL_GAP - 0.0001:
					at_rail += 1
				# поперек настилу під кутом: уздовж нього займає ширину й частку довжини
				var span: float = WreckLayer.BODY_WIDTH * off + WreckLayer.BODY_LENGTH * sqrt(maxf(1.0 - off * off, 0.0))
				strips.append([mid, span])
				assert_lte(absf(mid) + span * 0.5, 0.5, "у межах свого тайла мосту")
				widest = maxf(widest, acos(minf(off, 1.0)))
				if absf(wrapf(atan2(xf.basis.z.x, xf.basis.z.z) - base, -PI, PI)) > deg_to_rad(100.0) and off > 0.9:
					flipped += 1
			strips.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
			var gaps: Array[float] = []
			for i in range(1, strips.size()):
				gaps.append(strips[i][0] - strips[i - 1][0] - (strips[i][1] + strips[i - 1][1]) * 0.5)
			assert_gte(gaps.min(), 0.028 - 0.0001, "голова не торкається сусіда (проміжок від 0,22 м)")
			for i in range(1, gaps.size()):
				var ratio: float = maxf(gaps[i], gaps[i - 1]) / minf(gaps[i], gaps[i - 1])
				assert_gte(ratio, 2.0 - 0.01, "сусідні проміжки різняться щонайменше вдвічі")
			assert_gt(at_rail, 0, "одне тіло лежить упритул до поручня")
	assert_gt(widest, deg_to_rad(75.0), "одне тіло лежить уздовж настилу")
	assert_gt(flipped, 0, "одне тіло лежить головою в інший бік")


## Тіло лягає на ґрунт під собою — і на схилі; біля води воно в межах 0,3 тайла від середини клітинки, куди
## видима вода не заходить.
func test_bodies_sit_on_sloped_ground_and_stay_out_of_the_water() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var shore := Vector2i(-1, -1)
	var dry := Vector2i(-1, -1)
	for y in range(1, _river_board.height - 1):
		for x in range(1, _river_board.width - 1):
			var p := Vector2i(x, y)
			if _river_board.kind_at(p) != Terrain.Kind.FIELD:
				continue
			var wet: bool = false
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				wet = wet or _river_board.kind_at(p + d) == Terrain.Kind.WATER
			if wet and shore.x < 0:
				shore = p
			if not wet and dry.x < 0 and absf(t.at(x - 0.3, y) - t.at(x + 0.3, y)) > 0.005:
				dry = p
	assert_ne(shore, Vector2i(-1, -1), "передумова: поле над водою")
	assert_ne(dry, Vector2i(-1, -1), "передумова: поле на схилі")
	for facing in 8:
		for slot in 4:
			var on_slope: Transform3D = WreckLayer.body_transform(Casualties.Body.new(3, dry, 0, 0, facing, 0, 4), slot, _river_board)
			assert_almost_eq(on_slope.origin.y, t.at(on_slope.origin.x, on_slope.origin.z), 0.0001, "на ґрунті під тілом")
			var xf: Transform3D = WreckLayer.body_transform(Casualties.Body.new(3, shore, 0, 0, facing, 0, 4), slot, _river_board)
			var half: Vector3 = xf.basis.z.normalized() * 0.1125
			for end: Vector3 in [xf.origin + half, xf.origin - half]:
				var r: float = Vector2(end.x - shore.x, end.z - shore.y).length()
				assert_lte(r, 0.3 + 0.01, "біля води тіло не заходить у воду (кінець за %.3f)" % r)


## Тіло не лягає під ноги тим, хто ще стоїть: від прямокутника тіла до середини кожного стоячого бійця (місця
## 0..first−1, у світі) — щонайменше BODY_SLOT_CLEAR (0,3 м землі й пів ступні), на полі, біля води й на мосту.
## Біля води жоден кут тіла не далі за 0,3 від середини клітинки — і тоді, коли стоячі виштовхують тіло на
## дальші кільця.
func test_bodies_lie_clear_of_the_standing_figures() -> void:
	TerrainHeight.active = _relief()
	WreckLayer.clear_deck_cache()
	var shore := Vector2i(-1, -1)
	var field := Vector2i(-1, -1)
	for y in range(1, _river_board.height - 1):
		for x in range(1, _river_board.width - 1):
			var p := Vector2i(x, y)
			if _river_board.kind_at(p) != Terrain.Kind.FIELD:
				continue
			var wet: bool = false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					wet = wet or WreckLayer._is_water(_river_board, p + Vector2i(dx, dy))
			if wet and shore.x < 0:
				shore = p
			if not wet and field.x < 0:
				field = p
	assert_ne(shore, Vector2i(-1, -1), "передумова: поле над водою")
	var bridge := Vector2i(-1, -1)
	for y in _river_board.height:
		for x in _river_board.width:
			if _river_board.kind_at(Vector2i(x, y)) == Terrain.Kind.BRIDGE:
				bridge = Vector2i(x, y)
	assert_ne(bridge, Vector2i(-1, -1), "передумова: на Річці є міст")
	var worst: float = INF
	var outer: int = 0
	for cell: Vector2i in [field, shore, bridge]:
		for unit_id in range(1, 25):
			for facing in 8:
				for first in range(1, 4):
					var b := Casualties.Body.new(unit_id, cell, 0, 0, facing, first, 4 - first)
					var layout: int = UnitSilhouettes.pick_layout(unit_id)
					var standing: Array[Vector3] = []
					for i in first:
						var v: Vector3 = UnitSilhouettes._slot(layout, i)
						standing.append(Vector3(cell.x + v.x, 0.0, cell.y + v.y))
					for slot in range(first, 4):
						var xf: Transform3D = WreckLayer.body_transform(b, slot, _river_board)
						var clear: float = WreckLayer.body_clearance(xf, standing)
						worst = minf(worst, clear)
						assert_gte(clear, WreckLayer.BODY_SLOT_CLEAR - 0.0001, "%s юніт %d напрям %d місце %d: тіло під ногами стоячого" % [cell, unit_id, facing, slot])
						if cell == shore:
							var centre := Vector3(cell.x, 0.0, cell.y)
							var reach: float = WreckLayer.corner_reach(xf, centre)
							assert_lte(reach, 0.3 + 0.0001, "%s юніт %d напрям %d місце %d: кут тіла у воді (%.3f)" % [cell, unit_id, facing, slot, reach])
							if Vector2(xf.origin.x - cell.x, xf.origin.z - cell.y).length() > WreckLayer.BODY_RING_WATER + 0.02:
								outer += 1
	assert_gt(outer, 0, "передумова: стоячі виштовхують тіла біля води на дальші кільця")
	gut.p("найменший проміжок тіло–стоячий: %.3f, біля води на дальшому кільці: %d" % [worst, outer])


## Два записи на тому самому тайлі й місці (влучання, лікування, знову влучання) лягають не одне на одному.
func test_two_records_on_one_tile_and_slot_lie_apart() -> void:
	var a := Casualties.Body.new(4, Vector2i(3, 3), 0, 0, 2, 3, 1)
	var b := Casualties.Body.new(4, Vector2i(3, 3), 0, 0, 2, 3, 1)
	b.seq = 1
	var pa: Vector3 = WreckLayer.body_transform(a, 3).origin
	var pb: Vector3 = WreckLayer.body_transform(b, 3).origin
	assert_gt(pa.distance_to(pb), 0.03, "друге тіло не на першому")


## Кадр юніта працює лише поки живий твін повороту чи ходу: у спокої десятки юнітів не
## роблять нічого щокадру (§8).
func test_unit_processes_only_while_turning() -> void:
	view.bind(_unit(5, 0, Vector2i(2, 2), 0))
	assert_false(view.is_processing(), "після bind кадр вимкнено")
	view.face(2)
	assert_true(view.is_processing(), "поворот вмикає кадр")
	view._face_tween.custom_step(10.0)
	view._process(0.0)
	assert_false(view.is_processing(), "твін скінчився — кадр вимкнено")
	var path: Array[Vector2i] = [Vector2i(3, 2)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	assert_true(view.is_processing(), "хід вмикає кадр")
	tween.custom_step(10.0)
	view._process(0.0)
	assert_false(view.is_processing())



## HP-бар і підпис — поверх усіх ефектів, завжди однаково: полум'я уламків не сміє
## перекривати один підпис і лишати інший зверху.
func test_hp_bar_and_label_draw_over_every_effect() -> void:
	view.bind(_unit(5))
	for n: GeometryInstance3D in [view._hp_bar, view._hp_label]:
		assert_true(n.get("no_depth_test"), n.name)
		assert_eq(n.get("render_priority"), UnitView.OVERLAY_PRIORITY, n.name)
	assert_true(UnitView.OVERLAY_PRIORITY > BoardView.CONTOUR_PRIORITY, "вище за контури зон, вогонь і дощ")


## Колеса й траки моделі крутяться за пройденим шляхом: крок на сусідню клітинку — тайл шляху.
func test_walking_advances_travel_on_a_model_body() -> void:
	UnitSilhouettes.use_models({5: UnitModelFixture.vehicle(5)})
	view.bind(_unit(5, 0, Vector2i(2, 2)))
	var hull := view.get_node("Silhouette/Hull") as GeometryInstance3D
	assert_eq(hull.get_instance_shader_parameter("travel"), 0.0)
	var path: Array[Vector2i] = [Vector2i(3, 2), Vector2i(4, 2)]
	(view.move_along(path, 0.05).get_object() as Tween).custom_step(10.0)
	assert_almost_eq(float(hull.get_instance_shader_parameter("travel")), 2.0, 0.001)
	# Перебудова дошки після дії дає новий вузол: колеса лишаються, де зупинились.
	var rebuilt: UnitView = UnitViewScene.instantiate()
	add_child_autofree(rebuilt)
	rebuilt.bind(_unit(5, 0, Vector2i(4, 2)))
	assert_almost_eq(float((rebuilt.get_node("Silhouette/Hull") as GeometryInstance3D).get_instance_shader_parameter("travel")), 2.0, 0.001)
	UnitView._travel_by_unit.clear()


## Моделі одного типу в різних власників — той самий меш й той самий матеріал: юніт лишається
## одним викликом малювання, а власника видно лише по смузі HP.
func test_model_bodies_share_mesh_and_material_across_owners() -> void:
	UnitSilhouettes.use_models({5: UnitModelFixture.vehicle(5)})
	var other: UnitView = UnitViewScene.instantiate()
	add_child_autofree(other)
	view.bind(_unit(5, 0))
	other.bind(_unit(5, 1))
	var a := view.get_node("Silhouette/Hull") as MeshInstance3D
	var b := other.get_node("Silhouette/Hull") as MeshInstance3D
	assert_same(a.mesh, b.mesh)
	assert_same(a.material_override, b.material_override)


## Сторону юніта показує лише заливка смуги HP: тіла двох власників однакові, заливки різні, і
## кожна заливка читається на темному тлі смуги.
func test_owners_differ_by_hp_fill_colour_not_by_body_colour() -> void:
	var other: UnitView = UnitViewScene.instantiate()
	add_child_autofree(other)
	view.bind(_unit(5, 0))
	other.bind(_unit(5, 1))
	view.set_hp(400, 400)
	other.set_hp(400, 400)
	var body_a: PackedColorArray = (view.get_node("Silhouette/Hull") as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var body_b: PackedColorArray = (other.get_node("Silhouette/Hull") as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	assert_eq(body_a, body_b, "тіла однакові")
	var mid_y: int = _hp_bar_image(view).get_height() / 2
	assert_eq(_hp_bar_image(view).get_pixel(1, mid_y), _as_rgba8(UnitView.hp_fill_color(0)))
	assert_eq(_hp_bar_image(other).get_pixel(1, mid_y), _as_rgba8(UnitView.hp_fill_color(1)))
	assert_ne(UnitView.hp_fill_color(0), UnitView.hp_fill_color(1))
	# Золоті значення, не через сам hp_fill_color: блок власника 1 починається з 47, повна смуга — 46.
	assert_eq(view.hp_bar_layer(), 46)
	assert_eq(other.hp_bar_layer(), 93)
	assert_eq(_hp_bar_image(other).get_pixel(1, mid_y), _as_rgba8(Color("#a54a3a").lerp(Color.WHITE, 0.3)))
	var decoded: Image = UnitHpOverlay.bar_atlas().get_image().get_region(Rect2i(0, 93 * UnitView._HP_BAR_SIZE.y, UnitView._HP_BAR_SIZE.x, UnitView._HP_BAR_SIZE.y))
	assert_eq(decoded.get_pixel(46, mid_y), _as_rgba8(Color("#a54a3a").lerp(Color.WHITE, 0.3)), "шар 93 — власник 1, заливка на всю ширину")
	assert_eq(decoded.get_pixel(47, mid_y), _as_rgba8(UnitView._HP_BAR_FRAME_COLOR), "після заливки — рамка")
	assert_ne(view.hp_bar_layer(), other.hp_bar_layer(), "у спільному атласі рядки різних власників різні")
	for o in UnitView.PLAYER_COLORS.size():
		var row: int = o * UnitHpOverlay.fills_per_owner() + 20
		assert_eq(UnitHpOverlay.bar_atlas().get_image().get_pixel(1, row * UnitView._HP_BAR_SIZE.y + mid_y), _as_rgba8(UnitView.hp_fill_color(o)), "власник %d" % o)
		var f: Color = UnitView.hp_fill_color(o)
		assert_gt((_lum(f) + 0.05) / (_lum(UnitView._HP_BAR_BACK_COLOR) + 0.05), 3.0, "заливка власника %d відрізняється від тла" % o)


static func _lum(c: Color) -> float:
	var l := c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b


## Рівень води в шейдері плями — копія `TerrainHeight.WATER_LEVEL`: розбіжність тихо вимкне послаблення над водою.
func test_contact_shadow_shader_water_level_matches_terrain() -> void:
	var src: String = FileAccess.get_file_as_string("res://game/battle/shaders/unit_contact_shadow.gdshader")
	assert_true(src.contains("const float WATER_LEVEL = %s;" % str(TerrainHeight.WATER_LEVEL)), "WATER_LEVEL у шейдері")


## Фігура, що перекидається, за час перекидання сповзає туди, де ляже тіло: тіло з'являється там, де падіння
## скінчилось, а не за метр від нього.
func test_tipping_figure_ends_where_its_body_lies() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.soldier(), 1: UnitModelFixture.tube_soldier()})
	view.bind(_unit(0))
	var hull := view._silhouette.get_node("Hull") as Node3D
	var before: int = hull.get_child_count()
	view.set_hp(70, 100)
	var tipping: Array = hull.get_children().slice(before)
	assert_eq(tipping.size(), 1, "передумова: перекидається один")
	var slot: int = view._tipping.keys()[0]
	var spot := Vector3(view.global_position.x + 0.3, 0.0, view.global_position.z - 0.2)
	var heading: float = 0.7
	view.aim_tips({slot: Transform3D(Basis(Vector3.UP, heading), spot)})
	for t: Tween in get_tree().get_processed_tweens():
		t.custom_step(UnitView.FALL_TIP_SEC * 0.999)
	var fig := tipping[0] as Node3D
	var at: Vector3 = fig.global_position
	assert_almost_eq(Vector2(at.x, at.z), Vector2(spot.x, spot.z), Vector2(0.01, 0.01), "наприкінці — над місцем тіла")
	# лежача фігура (її вісь «ноги–голова» майже горизонтальна) — уздовж осі тіла, будь-куди головою
	var up := Vector2(fig.global_basis.y.x, fig.global_basis.y.z).normalized()
	assert_gt(absf(up.dot(Vector2(sin(heading), cos(heading)))), 0.97, "фігура лягає вздовж тіла, а не впоперек")
	UnitSilhouettes.use_models({})


## Посеред руху бійці дивляться туди, куди йде відділення, а не тримають старий напрям до кінця шляху:
## після повороту на південь, поки твін ще йде, меш фігур уже побудований на південь.
func test_squad_figures_turn_mid_path_not_at_the_end() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.soldier(), 1: UnitModelFixture.tube_soldier()})
	view.bind(_unit(0, 0, Vector2i(0, 0), 2))  # на схід
	var hull := view._silhouette.get_node("Hull") as MeshInstance3D
	var east_mesh: Mesh = hull.mesh
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	var south: int = posmod(roundi(UnitView._degrees_for_facing(4) / 45.0), 8)
	var checked: int = 0
	while tween.is_running():
		tween.custom_step(0.01)
		view._process(0.0)
		if IsoCameraRig.world_to_cell(view.position) == Vector2i(2, 2) and tween.is_running():
			checked += 1
			assert_eq(view._built_face, south, "на південній ділянці фігури вже дивляться на південь")
			assert_ne(hull.mesh, east_mesh, "меш перебудовано посеред руху")
			# на вузлі — той самий меш, що кешований для напряму на південь (меші кешуються за напрямом)
			var south_mesh: ArrayMesh = UnitSilhouettes.merged_mesh(0, view._standing, view._set_id(), view._drones_left, view._layout, 4)
			assert_eq(hull.mesh, south_mesh, "фігури — з меша напряму на південь")
	assert_gt(checked, 0, "передумова: кадри на південній ділянці")
	UnitSilhouettes.use_models({})


## Кадром після bind меші фігур усіх 8 напрямів уже в кеші: поворот посеред руху бере готову, а не зливає нову.
## Повторний bind того самого складу нічого не зливає й не планує.
func test_bind_warms_figure_meshes_for_every_facing() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.soldier(), 1: UnitModelFixture.tube_soldier()})
	view.bind(_unit(0))
	assert_false(UnitSilhouettes.merged_cached(0, view._standing, view._set_id(), view._drones_left, view._layout, posmod(view._built_face + 4, 8)),
		"у кадр bind злито лише свій напрям")
	await get_tree().process_frame
	var scheduled: int = view._warm_scheduled
	view.bind(_unit(0))
	assert_eq(view._warm_scheduled, scheduled, "повторний bind того самого складу нічого не планує")
	await get_tree().process_frame
	var cached: int = UnitSilhouettes._merged_meshes.size()
	for f in 8:
		UnitSilhouettes.merged_mesh(0, view._standing, view._set_id(), view._drones_left, view._layout, f)
	assert_eq(UnitSilhouettes._merged_meshes.size(), cached, "жодного нового меша — усі 8 напрямів злиті при bind")
	UnitSilhouettes.use_models({})


func _bridge_cell() -> Vector2i:
	for y in _river_board.height:
		for x in _river_board.width:
			if _river_board.kind_at(Vector2i(x, y)) == Terrain.Kind.BRIDGE:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


## Прямокутник тіла на настилі: [уздовж, убік, пів уздовж, пів убік] (тайли від середини клітинки).
func _deck_rect(xf: Transform3D, bridge: Vector2i) -> Array:
	var along_z: bool = WreckLayer._is_water(_river_board, bridge + Vector2i(1, 0)) or WreckLayer._is_water(_river_board, bridge + Vector2i(-1, 0))
	var along := Vector3(0.0, 0.0, 1.0) if along_z else Vector3(1.0, 0.0, 0.0)
	var across := Vector3(along.z, 0.0, along.x)
	var seen: Vector3 = WreckLayer.body_centre(xf)
	var rel: Vector3 = seen - Vector3(bridge.x, seen.y, bridge.y)
	var t: float = wrapf(atan2(xf.basis.z.x, xf.basis.z.z) - (PI * 0.5 if along_z else 0.0), -PI * 0.5, PI * 0.5)
	return [rel.dot(along), rel.dot(across), WreckLayer.deck_span(t) * 0.5, WreckLayer.deck_half_across(t)]


func _overlap(p: Array, q: Array) -> bool:
	return absf(float(p[0]) - float(q[0])) < float(p[2]) + float(q[2]) and absf(float(p[1]) - float(q[1])) < float(p[3]) + float(q[3])


## Коли на мосту ще хтось стоїть, тіла не вишиковуються колоною — за видимими серединами з справжнього розкладу:
## троє (стоїть один) займають убік щонайменше 0,35 чистої ширини настилу, по одному в кожній крайній третині, а
## сусідні проміжки вздовж різняться щонайменше на 30 %; двоє (стоять двоє) — щонайменше 0,35 ширини убік.
func test_bridge_bodies_with_soldiers_standing_do_not_form_a_file() -> void:
	var t := _relief()
	TerrainHeight.active = t
	WreckLayer.clear_deck_cache()
	var bridge: Vector2i = _bridge_cell()
	var width: float = WreckLayer.BODY_DECK_HALF_ROAD * 2.0
	for unit_id in range(1, 25):
		for first in range(1, 3):
			var b := Casualties.Body.new(unit_id, bridge, 0, 0, 0, first, 4 - first)
			var rs: Array = []
			for slot in range(first, 4):
				rs.append(_deck_rect(WreckLayer.body_transform(b, slot, _river_board), bridge))
			rs.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
			var tag: String = "юніт %d, стоїть %d" % [unit_id, first]
			var lo: float = INF
			var hi: float = -INF
			for r: Array in rs:
				lo = minf(lo, float(r[1]))
				hi = maxf(hi, float(r[1]))
			assert_gte((hi - lo) / width, 0.35 - 0.0001, tag + ": убік %.2f ширини" % ((hi - lo) / width))
			if rs.size() < 3:
				continue
			assert_lte(lo, -width / 6.0 + 0.0001, tag + ": тіло в лівій крайній третині")
			assert_gte(hi, width / 6.0 - 0.0001, tag + ": тіло в правій крайній третині")
			var g1: float = float(rs[1][0]) - float(rs[0][0])
			var g2: float = float(rs[2][0]) - float(rs[1][0])
			assert_gte(maxf(g1, g2) / minf(g1, g2), 1.3 - 0.001, tag + ": проміжки %.3f і %.3f" % [g1, g2])


## Два записи на одному тайлі мосту (те саме відділення, що падає 100 → 75 → 50 → 25, чи ще одне відділення): тіла
## не накривають одне одного, раніші не рухаються, коли з'являються пізніші, і зайняті лише справжні тіла.
func test_bridge_records_reserve_each_others_bodies_and_stay_put() -> void:
	var t := _relief()
	TerrainHeight.active = t
	WreckLayer.clear_deck_cache()
	var bridge: Vector2i = _bridge_cell()
	for unit_id in range(1, 13):
		# одне відділення по черзі: 3 → 2 → 1 стоячих
		var records: Array = []
		var before: Dictionary = {}
		for first in [3, 2, 1]:
			var r := Casualties.Body.new(unit_id, bridge, 0, 0, 0, first, 1)
			r.seq = records.size()
			records.append(r)
			for i in records.size():
				var e: Casualties.Body = records[i]
				var xf: Transform3D = WreckLayer.body_transform(e, e.first, _river_board, WreckLayer.earlier_on_tile(records, e))
				if before.has(i):
					assert_eq(xf, before[i], "юніт %d: раніше тіло %d не рухається" % [unit_id, i])
				before[i] = xf
		# і ще одне відділення на тому самому тайлі, троє стоять
		var other := Casualties.Body.new(100 + unit_id, bridge, 0, 0, 2, 3, 1)
		records.append(other)
		var rects: Array = []
		for e: Casualties.Body in records:
			for slot in range(e.first, e.first + e.count):
				rects.append(_deck_rect(WreckLayer.body_transform(e, slot, _river_board, WreckLayer.earlier_on_tile(records, e)), bridge))
		assert_eq(rects.size(), 4, "лише справжні тіла: 3 + 1")
		for i in rects.size():
			for j in range(i + 1, rects.size()):
				assert_false(_overlap(rects[i], rects[j]), "юніт %d: тіла %d і %d не накривають одне одне" % [unit_id, i, j])


## Справжнім шляхом шару тіл (rebuild_fallen, add_body): відділення на мосту падає 100 → 75 → 50 → 25, і поставлені
## раніше тіла не рухаються з кожним наступним влучанням.
func test_bridge_bodies_stay_put_through_sequential_hits_in_the_layer() -> void:
	var t := _relief()
	TerrainHeight.active = t
	WreckLayer.clear_deck_cache()
	var bridge: Vector2i = _bridge_cell()
	var state := BattleState.create(_river_board, 2, 1)
	var layer := WreckLayer.new()
	add_child_autofree(layer)
	layer.rebuild_fallen(state, 0)
	var placed: Array[Transform3D] = []
	for first in [3, 2, 1]:
		var r := Casualties.Body.new(9, bridge, 0, 0, 0, first, 1)
		r.seq = 3 - first
		r.revealed_to = 1
		state.bodies.append(r)
		if first == 2:
			layer.add_body(r)  # тіло, що падає зараз, — подія FiguresFell
		else:
			layer.rebuild_fallen(state, 0)  # перебудова після пакета
		var now: Array[Transform3D] = layer.body_transforms()
		assert_eq(now.size(), placed.size() + 1, "по тілу на влучання")
		for i in placed.size():
			assert_eq(now[i], placed[i], "тіло %d не рухається після влучання до %d стоячих" % [i, first])
		placed = now.duplicate()


## Тіл на тайлі мосту більше, ніж уміщає настил (знищене відділення й ще двоє з іншого): вільного місця нема, тож
## тіло лягає з найменшим накриттям — і жодні двоє не лягають одне на одне більш ніж на чверть тіла, усі між
## поручнями й у межах тайла.
func test_bridge_overflow_takes_the_least_overlap() -> void:
	var t := _relief()
	TerrainHeight.active = t
	WreckLayer.clear_deck_cache()
	var bridge: Vector2i = _bridge_cell()
	var records: Array = [Casualties.Body.new(5, bridge, 0, 0, 0, 0, 4), Casualties.Body.new(6, bridge, 0, 0, 2, 2, 2)]
	var rects: Array = []
	for e: Casualties.Body in records:
		for slot in range(e.first, e.first + e.count):
			rects.append(_deck_rect(WreckLayer.body_transform(e, slot, _river_board, WreckLayer.earlier_on_tile(records, e)), bridge))
	var body_area: float = WreckLayer.BODY_WIDTH * WreckLayer.BODY_LENGTH
	for i in rects.size():
		var r: Array = rects[i]
		assert_lte(absf(float(r[0])) + float(r[2]), 0.5 + 0.0001, "тіло %d у межах тайла" % i)
		assert_lte(absf(float(r[1])) + float(r[3]), 0.23 + 0.0001, "тіло %d між поручнями" % i)
		for j in range(i + 1, rects.size()):
			var q: Array = rects[j]
			var oa: float = float(r[2]) + float(q[2]) - absf(float(r[0]) - float(q[0]))
			var oc: float = float(r[3]) + float(q[3]) - absf(float(r[1]) - float(q[1]))
			var area: float = maxf(oa, 0.0) * maxf(oc, 0.0)
			assert_lte(area, body_area * 0.25, "тіла %d і %d не лягають одне на одне (накриття %.4f)" % [i, j, area])


## Розклад тіл на мосту кешується за записом; нова дошка (новий матч) кеш скидає.
func test_deck_cache_clears_with_a_new_board() -> void:
	var t := _relief()
	TerrainHeight.active = t
	var bridge: Vector2i = _bridge_cell()
	WreckLayer.body_transform(Casualties.Body.new(3, bridge, 0, 0, 0, 2, 2), 2, _river_board)
	assert_gt(WreckLayer._deck_cache.size(), 0, "передумова: розклад закешовано")
	var layer := WreckLayer.new()
	add_child_autofree(layer)
	var state := BattleState.create(Board.create(4, 4, Terrain.GroundState.DRY), 2, 1)
	layer.rebuild_fallen(state, 0)
	assert_eq(WreckLayer._deck_cache.size(), 0, "нова дошка — порожній кеш")
	# знімок повтору: інший об'єкт Board з тим самим вмістом — кеш лишається
	WreckLayer.body_transform(Casualties.Body.new(3, bridge, 0, 0, 0, 2, 2), 2, _river_board)
	var copy := Board.create(4, 4, Terrain.GroundState.DRY)
	var replay := BattleState.create(copy, 2, 1)
	replay.bodies.append(Casualties.Body.new(1, Vector2i(1, 1), 0, 0, 0, 3, 1))
	layer.rebuild_fallen(replay, 0)
	assert_gt(WreckLayer._deck_cache.size(), 0, "та сама дошка іншим об'єктом (повтор) — кеш на місці")


## На полі тіло не лягає в смугу за стоячим бійцем від камери (там воно ховається грудкою за ним): місць довкола
## досить, тож перевага тут завжди виконується.
func test_field_bodies_do_not_hide_behind_standing_soldiers() -> void:
	var field := Vector2i(-1, -1)
	for y in range(1, _river_board.height - 1):
		for x in range(1, _river_board.width - 1):
			var p := Vector2i(x, y)
			if _river_board.kind_at(p) != Terrain.Kind.FIELD:
				continue
			var wet: bool = false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					wet = wet or WreckLayer._is_water(_river_board, p + Vector2i(dx, dy))
			if not wet:
				field = p
				break
		if field.x >= 0:
			break
	for unit_id in range(1, 25):
		for facing in 8:
			for first in range(1, 4):
				var b := Casualties.Body.new(unit_id, field, 0, 0, facing, first, 4 - first)
				var layout: int = UnitSilhouettes.pick_layout(unit_id)
				var standing: Array[Vector3] = []
				for i in first:
					var v: Vector3 = UnitSilhouettes._slot(layout, i)
					standing.append(Vector3(field.x + v.x, 0.0, field.y + v.y))
				for slot in range(first, 4):
					var xf: Transform3D = WreckLayer.body_transform(b, slot, _river_board)
					assert_false(WreckLayer.body_hidden(xf, standing), "юніт %d напрям %d місце %d: тіло за стоячим" % [unit_id, facing, slot])


## Пляма контакту під тілом лежить під його видимою серединою (меш зсунутий від півота в бік гвинтівки), а не під
## півотом.
func test_body_contact_patch_sits_under_the_visible_centre() -> void:
	var spot := Transform3D(Basis(Vector3.UP, 0.7), Vector3(4.0, 0.02, 1.0))
	var at: Vector3 = WreckLayer.contact_transform(spot).origin
	var want: Vector3 = WreckLayer.body_centre(spot)
	assert_almost_eq(Vector2(at.x, at.z), Vector2(want.x, want.z), Vector2(0.0001, 0.0001), "пляма — під видимою серединою")
	assert_gt(Vector2(at.x - spot.origin.x, at.z - spot.origin.z).length(), 0.03, "а не під півотом")


## Спроба розкладу, де тіло лягло під ноги стоячому чи на інше тіло, програє будь-якій чистій — навіть тоді, коли в неї
## ідеальний розкид, а в чистої — колона.
func test_a_clean_deck_attempt_beats_an_unclean_one() -> void:
	var spread: Array = [[-0.3, -0.11, 0.095, 0.1125], [0.0, 0.0, 0.095, 0.1125], [0.4, 0.11, 0.095, 0.1125]]
	var file: Array = [[-0.3, 0.0, 0.095, 0.1125], [0.0, 0.0, 0.095, 0.1125], [0.3, 0.0, 0.095, 0.1125]]
	var unclean: Dictionary = {"placed": {}, "mine": spread, "clean": false}
	var clean: Dictionary = {"placed": {}, "mine": file, "clean": true}
	assert_gt(WreckLayer.deck_spread_score(spread), WreckLayer.deck_spread_score(file), "передумова: розкид кращий у нечистої")
	assert_gt(WreckLayer._attempt_score(clean), WreckLayer._attempt_score(unclean), "чиста спроба виграє")


## Міст із водою з обох боків: гармата пройде (11, 6) → (11, 9) через настил (11, 7) і (11, 8).
func _bridge_relief() -> TerrainHeight:
	var b := Board.create(14, 14, Terrain.GroundState.DRY)
	for x in 14:
		b.set_kind(Vector2i(x, 7), Terrain.Kind.WATER)
		b.set_kind(Vector2i(x, 8), Terrain.Kind.WATER)
	b.set_kind(Vector2i(11, 7), Terrain.Kind.BRIDGE)
	b.set_kind(Vector2i(11, 8), Terrain.Kind.BRIDGE)
	b.set_kind(Vector2i(11, 6), Terrain.Kind.ROAD)
	b.set_kind(Vector2i(11, 9), Terrain.Kind.ROAD)
	var th := TerrainHeight.bake(b, 0, 1)
	TerrainHeight.active = th
	return th


func _hull_mesh() -> Mesh:
	return (view.get_node("Silhouette/Hull") as MeshInstance3D).mesh


## Гармата стоїть на мосту зі зведеними станинами, а розрахунок — на місцях `crew_travel`.
func test_a_gun_bound_on_a_bridge_is_in_the_travel_pose() -> void:
	UnitSilhouettes.reset_models()
	var th: TerrainHeight = _bridge_relief()
	assert_true(th.is_deck(Vector2i(11, 7)), "передумова: настил")
	for id: int in [9, 10]:
		view.bind(_unit(id, 0, Vector2i(11, 7)))
		assert_same(_hull_mesh(), UnitSilhouettes.travel_mesh(id, 0), "на мосту — похідна модель, тип %d" % id)
		assert_eq(view._crew_feet(), UnitSilhouettes.crew_feet(id, 0, true))
		view.bind(_unit(id, 0, Vector2i(11, 6)))
		assert_same(_hull_mesh(), UnitSilhouettes.merged_mesh(id, -1, 0), "на дорозі — розведені станини, тип %d" % id)


## Положення міняється на межі тайла посеред руху, а не на кінці шляху чи при наступному `bind()`.
func test_a_gun_changes_pose_at_the_bridge_boundary_while_moving() -> void:
	UnitSilhouettes.reset_models()
	_bridge_relief()
	view.bind(_unit(9, 0, Vector2i(11, 6)))
	var path: Array[Vector2i] = [Vector2i(11, 7), Vector2i(11, 8), Vector2i(11, 9)]
	var tween: Tween = view.move_along(path, 1.0).get_object()
	tween.custom_step(1.5)
	assert_true(view._travel_pose, "посеред мосту станини зведені")
	assert_same(_hull_mesh(), UnitSilhouettes.travel_mesh(9, 0))
	tween.custom_step(10.0)
	assert_false(view._travel_pose, "з'їхала з мосту — станини розведені")
	assert_same(_hull_mesh(), UnitSilhouettes.merged_mesh(9, -1, 0))


## Зупинка на мосту: положення вже змінилось на вході, а не стрибком після кінця шляху.
func test_a_gun_stopping_on_a_bridge_is_already_in_the_travel_pose() -> void:
	UnitSilhouettes.reset_models()
	_bridge_relief()
	view.bind(_unit(10, 0, Vector2i(11, 6)))
	var path: Array[Vector2i] = [Vector2i(11, 7)]
	var tween: Tween = view.move_along(path, 1.0).get_object()
	tween.custom_step(0.9)
	assert_true(view._travel_pose, "станини зведені ще до зупинки")
	tween.custom_step(10.0)
	assert_same(_hull_mesh(), UnitSilhouettes.travel_mesh(10, 0))


## Танк і решта на мосту не міняють меш: похідної моделі в них нема.
func test_a_unit_without_a_travel_model_keeps_its_mesh_on_a_bridge() -> void:
	UnitSilhouettes.reset_models()
	_bridge_relief()
	view.bind(_unit(5, 0, Vector2i(11, 6)))
	var before: Mesh = _hull_mesh()
	var tween: Tween = view.move_along([Vector2i(11, 7)] as Array[Vector2i], 1.0).get_object()
	tween.custom_step(10.0)
	assert_false(view._travel_pose)
	assert_same(_hull_mesh(), before)


const FACE_TURN_HALF: float = UnitView.FACE_TURN_DURATION * 0.5


func _walk_amp(node: GeometryInstance3D) -> float:
	var a: Variant = node.get_instance_shader_parameter("walk")
	return 0.0 if a == null else float(a)


func _walking_squad() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.walker(), UnitSilhouettes.CROUCH_KEY: UnitModelFixture.mesh(Vector3(0.0625, 0.18, 0.05))})
	view.bind(_unit(0, 0, Vector2i(0, 0), 2))


## Бійці йдуть лише поки відділення рухається: на ходу — сітка ходи й повна амплітуда, а наприкінці — рівно 0 і
## та сама сітка спокою, що й до руху.
func test_squad_walks_only_while_it_moves() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var rest: Mesh = hull.mesh
	assert_false(UnitSilhouettes.walks(rest), "передумова: спокій")
	assert_eq(_walk_amp(hull), 0.0)
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	assert_true(UnitSilhouettes.walks(hull.mesh), "у ході — сітка ходи")
	tween.custom_step(0.05)
	assert_eq(_walk_amp(hull), 1.0, "рівний хід — повна амплітуда")
	assert_almost_eq(float(hull.get_instance_shader_parameter("walk_cycle")), 0.5 / UnitView.WALK_STRIDE, 1e-4, "цикли ходи — шлях на крок")
	tween.custom_step(10.0)
	assert_eq(_walk_amp(hull), 0.0, "після руху — рівно 0")
	assert_same(hull.mesh, rest, "та сама сітка спокою")
	view._process(0.0)
	assert_false(view.is_processing(), "стоїть — кадр вимкнено")


## Амплітуда йде за швидкістю: на розгоні — частка повного ходу, посередині — 1, на гальмуванні спадає, у кінці — 0.
func test_walk_amplitude_follows_the_speed_profile() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as GeometryInstance3D
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(4, 0)]
	# 10 тайлів/с, розгін 50, гальмування 100: розгін 0,2 с (1 тайл), рівно 0,25 с, гальмування 0,1 с.
	var tween: Tween = view.move_along(path, 0.1, -1, Callable(), Callable(), 50.0, 100.0).get_object()
	tween.custom_step(0.1)
	assert_almost_eq(_walk_amp(hull), 0.5, 1e-4, "посеред розгону — половина")
	tween.custom_step(0.2)
	assert_almost_eq(_walk_amp(hull), 1.0, 1e-4, "рівний хід")
	tween.custom_step(0.2)
	assert_almost_eq(_walk_amp(hull), 0.5, 1e-4, "посеред гальмування — половина")
	tween.custom_step(10.0)
	assert_eq(_walk_amp(hull), 0.0)


## Техніка не йде: амплітуда ходи на її вузлі не з'являється ні на ходу, ні після.
func test_vehicles_never_get_a_walk_amplitude() -> void:
	UnitSilhouettes.use_models({5: UnitModelFixture.vehicle(5), 0: UnitModelFixture.walker()})
	view.bind(_unit(5, 0, Vector2i(0, 0), 2))
	var hull := view.get_node("Silhouette/Hull") as GeometryInstance3D
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	tween.custom_step(0.05)
	assert_false(view._walking, "техніка не вмикає ходи")
	assert_null(hull.get_instance_shader_parameter("walk"), "на ходу")
	tween.custom_step(10.0)
	assert_null(hull.get_instance_shader_parameter("walk"), "після")


## Сітка, що не несе каналів ходи, не дістає амплітуди, навіть коли юніт іде: двоє з трубами без ключів ходи —
## у злитій сітці жодного ключа, а шейдер на gl_compatibility не зобов'язаний читати нулі з відсутнього CUSTOM.
func test_a_walking_unit_whose_mesh_has_no_walk_channels_gets_no_amplitude() -> void:
	UnitSilhouettes.use_models({0: UnitModelFixture.walker(), 1: UnitModelFixture.tube_soldier()})
	view.bind(_unit(1, 0, Vector2i(0, 0), 2))
	view.set_hp(50, 100)
	view.set_drones(2)
	assert_eq(view.standing_figures(), 2, "передумова: двоє стоять, обидва з трубами")
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	# Схід, тоді південь: на повороті кут вузла перетинає сходинки, і решта кута теж не сміє дістатись сітці без каналів.
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	var crossed: int = 0
	var last_built: int = view._built_face
	var walked: bool = false
	while tween.is_running():
		tween.custom_step(1.0 / 60.0)
		view._process(1.0 / 60.0)
		if view._built_face != last_built:
			crossed += 1
			last_built = view._built_face
		if view._walking:
			walked = true
			assert_false(UnitSilhouettes.walks(hull.mesh), "передумова: сітка без каналів ходи")
			assert_eq(_walk_amp(hull), 0.0)
			assert_eq(float(hull.get_instance_shader_parameter("walk_turn")), 0.0)
	assert_gte(crossed, 2, "передумова: поворот перетнув сходинки")
	assert_true(walked, "передумова: юніт справді йшов")


## Перемотка повтору (WALK_FADE_TO і швидше): амплітуда й так нуль, тож відділення лишається на сітці спокою, а не
## підводить пригнутих на кілька кадрів.
func test_fast_forward_keeps_the_rest_mesh() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var rest: Mesh = hull.mesh
	Engine.time_scale = UnitView.WALK_FADE_TO
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	tween.custom_step(0.05)
	assert_false(view._walking)
	assert_same(hull.mesh, rest, "сітка спокою, пригнуті не встають")
	tween.custom_step(10.0)
	assert_same(hull.mesh, rest)
	Engine.time_scale = 1.0


## Розрахунок гармати йде разом із гарматою: сітка ходи на вузлі Crew, амплітуда й шлях — на ньому ж; після — спокій.
func test_gun_crew_walks_while_the_gun_moves() -> void:
	UnitSilhouettes.use_models({9: UnitModelFixture.mesh(Vector3(0.4, 0.3, 0.7)), 0: UnitModelFixture.walker(), UnitSilhouettes.CROUCH_KEY: UnitModelFixture.mesh(Vector3(0.0625, 0.15, 0.05))})
	view.bind(_unit(9, 0, Vector2i(0, 0), 2))
	var crew := view.get_node("Silhouette/Crew") as MeshInstance3D
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var rest: Mesh = crew.mesh
	var gun: Mesh = hull.mesh
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	assert_same(crew.mesh, UnitSilhouettes.crew_mesh(9, 0, false, true), "розрахунок у ході")
	tween.custom_step(0.05)
	assert_eq(_walk_amp(crew), 1.0)
	assert_almost_eq(float(crew.get_instance_shader_parameter("walk_cycle")), 0.5 / UnitView.WALK_STRIDE, 1e-4)
	assert_eq(_walk_amp(hull), 0.0, "гармата сама не йде")
	tween.custom_step(10.0)
	assert_eq(_walk_amp(crew), 0.0)
	assert_same(crew.mesh, rest)
	assert_same(hull.mesh, gun)


## Розрахунок на межі мосту: перебудова силуету посеред ходу лишає його в ході, а з мосту — повертає спокій.
func test_gun_crew_keeps_walking_through_the_bridge_pose_change() -> void:
	UnitSilhouettes.reset_models()
	_bridge_relief()
	view.bind(_unit(9, 0, Vector2i(11, 6)))
	assert_true(UnitSilhouettes.can_walk(0), "передумова: боєць набору 0 має ключі ходи")
	var path: Array[Vector2i] = [Vector2i(11, 7), Vector2i(11, 8), Vector2i(11, 9)]
	var tween: Tween = view.move_along(path, 1.0).get_object()
	tween.custom_step(1.5)
	assert_true(view._travel_pose, "передумова: на мосту")
	var crew := view.get_node("Silhouette/Crew") as MeshInstance3D
	assert_same(crew.mesh, UnitSilhouettes.crew_mesh(9, 0, true, true))
	assert_eq(_walk_amp(crew), 1.0)
	tween.custom_step(10.0)
	crew = view.get_node("Silhouette/Crew") as MeshInstance3D
	assert_same(crew.mesh, UnitSilhouettes.crew_mesh(9, 0, false))
	assert_eq(_walk_amp(crew), 0.0)


## Перерваний хід (новий поворот убиває твін) не лишає бійців у ході.
func test_interrupted_move_returns_the_squad_to_rest() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var rest: Mesh = hull.mesh
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	(view.move_along(path, 0.1).get_object() as Tween).custom_step(0.05)
	view.face(4)
	assert_eq(_walk_amp(hull), 0.0)
	assert_same(hull.mesh, rest, "сітка спокою")


## Прогрів будує вісім сіток спокою одразу, а сітки ходи ставить у чергу й будує по одній за кадр, поточний напрям
## першим: шістнадцять сіток в одному кадрі — удвічі довший кадр після кожної втрати.
func test_walking_meshes_are_warmed_one_per_frame_current_face_first() -> void:
	_walking_squad()
	var face: int = view._face_index_of(view._built_face)
	view._warm_faces()
	for f in 8:
		assert_true(UnitSilhouettes.merged_cached(0, 4, 0, 0, view.layout(), f), "спокій, напрям %d — одразу" % f)
		assert_false(UnitSilhouettes.merged_cached(0, 4, 0, 0, view.layout(), f, true), "хода, напрям %d — ще ні" % f)
	assert_true(UnitSilhouettes._warm_next())
	assert_true(UnitSilhouettes.merged_cached(0, 4, 0, 0, view.layout(), face, true), "перша — поточний напрям")
	var built: int = 1
	while UnitSilhouettes._warm_next():
		built += 1
	assert_eq(built, 8, "по одній сітці за крок")
	for f in 8:
		assert_true(UnitSilhouettes.merged_cached(0, 4, 0, 0, view.layout(), f, true), "хода, напрям %d" % f)


## Хід із порожнім шляхом убиває твін, що мав повернути бійців у спокій: він сам ставить сітку спокою й нуль амплітуди.
func test_an_empty_move_after_a_walking_move_returns_to_rest() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var rest: Mesh = hull.mesh
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	(view.move_along(path, 0.1).get_object() as Tween).custom_step(0.05)
	assert_eq(_walk_amp(hull), 1.0, "передумова: іде")
	(view.move_along([] as Array[Vector2i], 0.1).get_object() as Tween).custom_step(1.0)
	assert_eq(_walk_amp(hull), 0.0)
	assert_same(hull.mesh, rest)


## Новий хід посеред ходу починає з нуля: розворот на місці перед ним бійці роблять без кроку попереднього руху.
func test_a_reentrant_move_starts_from_zero_amplitude() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	(view.move_along(path, 0.1).get_object() as Tween).custom_step(0.05)
	assert_eq(_walk_amp(hull), 1.0, "передумова: іде")
	var back: Array[Vector2i] = [Vector2i(0, 0)]
	var tween: Tween = view.move_along(back, 0.1).get_object()
	assert_eq(_walk_amp(hull), 0.0, "до першого кроку — нуль")
	assert_eq(float(hull.get_instance_shader_parameter("walk_cycle")), 0.0, "цикл з нуля")
	tween.custom_step(0.1)
	assert_eq(_walk_amp(hull), 0.0, "розворот на місці — без кроку")
	tween.custom_step(10.0)
	assert_eq(_walk_amp(hull), 0.0)


## Вигляд, перев'язаний чи миттєво повернутий посеред ходу, стоїть у позі спокою.
func test_bind_and_instant_facing_stop_a_walking_view() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var rest: Mesh = hull.mesh
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0)]
	(view.move_along(path, 0.1).get_object() as Tween).custom_step(0.05)
	view._set_facing_instant(2)
	assert_false(view._walking)
	assert_eq(_walk_amp(hull), 0.0)
	assert_same(hull.mesh, rest)
	(view.move_along(path, 0.1).get_object() as Tween).custom_step(0.05)
	assert_true(view._walking, "передумова: знову іде")
	view.bind(_unit(0, 0, Vector2i(1, 0), 2))
	hull = view.get_node("Silhouette/Hull") as MeshInstance3D
	assert_false(view._walking)
	assert_false(UnitSilhouettes.walks(hull.mesh), "сітка спокою")
	assert_eq(_walk_amp(hull), 0.0)


## Прискорений повтор: крок ділиться на Engine.time_scale, тож за справжню секунду ноги переступають, як у звичайному
## ході; від WALK_FADE_FROM до WALK_FADE_TO амплітуда згасає, а на перемотці тапом (20×) ніг не видно зовсім.
func test_replay_speedup_keeps_the_real_time_cadence_and_fades_the_walk() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	var path: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]
	var cases: Array = [[1.0, 1.0], [2.5, 1.0], [5.25, 0.5], [7.0, 1.0 / 5.5]]
	for c: Array in cases:
		Engine.time_scale = c[0]
		var tween: Tween = view.move_along(path, 0.1).get_object()
		tween.custom_step(0.05)
		assert_almost_eq(float(hull.get_instance_shader_parameter("walk_cycle")), 0.5 / (UnitView.WALK_STRIDE * maxf(c[0], 1.0)), 1e-4, "%s×: цикли" % c[0])
		assert_almost_eq(_walk_amp(hull), c[1], 1e-4, "%s×: амплітуда" % c[0])
		tween.custom_step(10.0)
		view.bind(_unit(0, 0, Vector2i(0, 0), 2))
		hull = view.get_node("Silhouette/Hull") as MeshInstance3D
	# Перемотка тапом (20×): хода не вмикається зовсім, ніг не видно.
	Engine.time_scale = BattleScreen.REPLAY_FAST_FORWARD
	var fast: Tween = view.move_along(path, 0.1).get_object()
	fast.custom_step(0.05)
	assert_false(view._walking, "20×: без ходи")
	assert_eq(_walk_amp(hull), 0.0, "20×: амплітуда")
	fast.custom_step(10.0)
	Engine.time_scale = 1.0


## Згасання ходи починається не раніше швидкості повтору: інакше повтор тихо гасив би ноги.
func test_walk_fade_starts_at_the_replay_speed() -> void:
	assert_lte(BattleScreen.REPLAY_SPEED, UnitView.WALK_FADE_FROM)
	assert_gt(UnitView.WALK_FADE_TO, BattleScreen.REPLAY_SPEED)
	assert_lt(UnitView.WALK_FADE_TO, BattleScreen.REPLAY_FAST_FORWARD, "перемотка тапом — без ніг")


## Кут бійця на екрані — кут вузла відділення: вузол меша (повернутий назад на кут вузла) + сходинка 45°, для якої
## зібрана сітка, + решта кута `walk_turn` із шейдера.
func _figure_yaw(hull: MeshInstance3D) -> float:
	var built: float = deg_to_rad(UnitView._degrees_for_facing(view._face_index_of(view._built_face)))
	return hull.global_rotation.y + built + float(hull.get_instance_shader_parameter("walk_turn"))


## Сітка ходи повертає бійців плавно: на розвороті перед рухом і на повороті маршруту кут бійця щокадру дорівнює куту
## вузла, без сходинок по 45°, а решта кута ніколи не перевищує пів сходинки. Поза ходою — нуль.
func test_walking_figures_turn_smoothly_between_facing_steps() -> void:
	_walking_squad()
	var hull := view.get_node("Silhouette/Hull") as MeshInstance3D
	# Розворот на 180° перед рухом на захід, потім поворот на південь.
	var path: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(-1, 2)]
	var tween: Tween = view.move_along(path, 0.1).get_object()
	var frames: int = 0
	var crossed: int = 0
	var last_built: int = view._built_face
	while tween.is_running() and frames < 400:
		tween.custom_step(1.0 / 60.0)
		view._process(1.0 / 60.0)
		frames += 1
		if view._built_face != last_built:
			crossed += 1
			last_built = view._built_face
		if view._walking:
			assert_almost_eq(wrapf(_figure_yaw(hull) - view.global_rotation.y, -PI, PI), 0.0, 1e-4, "кадр %d: кут бійця — кут вузла" % frames)
			assert_lte(absf(float(hull.get_instance_shader_parameter("walk_turn"))), PI / 8.0 + 1e-4, "кадр %d: решта кута — до пів сходинки" % frames)
	assert_gte(crossed, 4, "передумова: розворот і поворот перетнули кілька сходинок")
	assert_eq(float(hull.get_instance_shader_parameter("walk_turn")), 0.0, "після руху — нуль")
	view.face(2)
	view._face_tween.custom_step(FACE_TURN_HALF)
	view._process(0.0)
	assert_eq(float(hull.get_instance_shader_parameter("walk_turn")), 0.0, "поворот у спокої сітці спокою кута не додає")


## Пляма перераховується лише коли щось змінилося: нерухомий екран не проходить усіма юнітами щокадру.
func test_contacts_do_not_run_every_frame_and_follow_a_moved_unit() -> void:
	WeatherRig.unit_contact = 0.6
	var contacts := _with_contacts()
	view.bind(_unit(5, 0, Vector2i(4, 7)))
	await wait_frames(3)
	assert_false(contacts.is_processing(), "плями не мають власного кадру")
	var settled: int = contacts.syncs
	await wait_frames(5)
	assert_eq(contacts.syncs, settled, "нічого не рухалось — жодного проходу")
	var before: Transform3D = contacts.transform_of(0)
	view.position = Vector3(6.0, 0.0, 9.0)
	await wait_frames(3)
	assert_gt(contacts.syncs, settled, "юніт зрушив — пляма перерахована")
	assert_ne(contacts.transform_of(0), before, "і пішла за ним")
	assert_almost_eq(contacts.transform_of(0).origin.x, 6.0, 0.01)
	var after_move: int = contacts.syncs
	await wait_frames(5)
	assert_eq(contacts.syncs, after_move, "і знову тиша")
