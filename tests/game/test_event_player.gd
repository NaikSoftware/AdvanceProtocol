extends GutTest
## Task 2.6: EventPlayer програє впорядкований потік подій core/ так, як
## вирішив core/ — без власних розрахунків. Тут перевіряємо: повноту
## таблиці обробників і самого розгалуження диспетчеризації (R6/R20, обидва
## проти списку, добутого з самого core/events.gd), збереження порядку,
## контракт is_playing()/playback_finished, легальний no-op для юніта поза
## туманом (R18), максимум HP винятково з ростера, ніколи з наглянутого
## трафіку подій (R19), і поведінку повторного виклику play() під час
## програвання.
##
## Твіни прокручуються вручну через Tween.custom_step (той самий прийом, що
## й tests/game/test_unit_view.gd) — await на реальному сигналі тут не
## використовується, щоб тест не міг зависнути.

const UnitModelFixture := preload("res://tests/fixtures/unit_model_fixture.gd")

var player: EventPlayer


func before_each() -> void:
	player = EventPlayer.new()


func _unit(id: int, type_id: int = 5, owner: int = 0, pos: Vector2i = Vector2i(0, 0)) -> Unit:
	return Unit.create(id, type_id, owner, pos, 0)


func _spawn_view(id: int, type_id: int = 5, owner: int = 0, pos: Vector2i = Vector2i(0, 0)) -> UnitView:
	var scene := preload("res://game/battle/unit_view.tscn")
	var view: UnitView = scene.instantiate()
	# Свій батько, що звільняється сам: миті влучання й спалахи лягають поруч із вузлом
	# юніта, і без нього лишались би дітьми самого тесту.
	var box := Node3D.new()
	add_child_autofree(box)
	box.add_child(view)
	view.bind(_unit(id, type_id, owner, pos))
	return view


## Прокручує вручну (Tween.custom_step, той самий прийом, що й
## test_unit_view.gd) усі твіни, які зараз обробляє дерево сцени —
## EventPlayer не віддає посилання на конкретний твін, а bind() сам собі
## заводить короткий _face_tween (навіть нульового повороту), тож "рівно
## один твін" — крихке припущення. Прокрутка до кінця байдужого твіна не
## шкодить: він і так має завершитись, просто раніше, ніж тест його чекав.
func _finish_all_processed_tweens() -> void:
	for t in Engine.get_main_loop().get_processed_tweens():
		if t.is_valid():
			t.custom_step(10.0)


# --- Ruling R6: повнота таблиці обробників ------------------------------

## Список імен класів подій, добутий безпосередньо з core/events.gd текстом файлу.
func _event_class_names_from_source() -> Array[String]:
	var source: String = FileAccess.get_file_as_string("res://core/events.gd")
	var rx := RegEx.new()
	rx.compile("\\nclass (\\w+) extends (\\w+):")
	var names: Array[String] = []
	for m in rx.search_all(source):
		var found: String = m.get_string(1)
		if found == "BattleEvent":
			continue
		names.append(found)
	return names


## Розгалуження в _dispatch — вручну веденний if/elif (Godot не дає рефлексії
## імені для анонімних вкладених класів core/events.gd). Ця перевірка ловить
## пропущену гілку: по одному екземпляру кожного з 24 конкретних класів
## (той самий набір, що й tests/core/test_events.gd) мусить пройти через
## play() без застрягання на "необроблений тип" — жодна подія тут не
## посилається на існуючий юніт, тож усі обробники відпрацюють як no-op,
## і единий провал буде саме пропущена гілка диспетчеризації.
##
## R20: масив екземплярів нижче написаний вручну (GDScript не вміє
## сконструювати анонімний вкладений клас за рядком з назвою — та сама
## причина, чому в event_player.gd є if/elif), але його ПОКРИТТЯ перевіряємо
## не рахунком, а звіркою зі списком імен, добутим з самого events.gd (R6) —
## інакше 25-й клас міг би непомітно пройти повз розмір цього масиву,
## лишивши _dispatch без гілки.
func test_dispatch_handles_every_concrete_event_instance_without_falling_through() -> void:
	var all_events: Array[Events.BattleEvent] = [
		Events.UnitMoved.new(1, [Vector2i(0, 0)], 0),
		Events.UnitTurned.new(1, 3),
		Events.MoveBlocked.new(1, Vector2i(2, 0)),
		Events.ShotFired.new(1, 2, UnitTypes.ArmourSector.FRONT),
		Events.ShotRetaliated.new(2, 1, UnitTypes.ArmourSector.SIDE),
		Events.DroneLaunched.new(1, 2, 1),
		Events.DamageDealt.new(2, 40, 60),
		Events.UnitDestroyed.new(2, Vector2i(3, 3)),
		Events.WreckLeft.new(Vector2i(3, 3), 5, 2),
		Events.FiguresFell.new(Casualties.Body.new(1, Vector2i(3, 3), 0, 0, 2, 3, 1)),
		Events.WreckRemoved.new(Vector2i(3, 3), Wrecks.Reason.BURNED_OUT),
		Events.TileRevealed.new(0, [Vector2i(1, 1), Vector2i(1, 2)]),
		Events.UnitFound.new(3, 0, 1),
		Events.MinePlaced.new(Vector2i(4, 4), 0),
		Events.MineCleared.new(Vector2i(4, 4)),
		Events.MineTriggered.new(Vector2i(5, 5), 3),
		Events.MineRevealed.new(Vector2i(5, 5), 1),
		Events.BridgeChanged.new(Vector2i(6, 6), true),
		Events.ForestBroken.new(Vector2i(7, 7)),
		Events.UnitRepaired.new(4, 20, 80),
		Events.ApChanged.new(1, 30),
		Events.TurnEnded.new(0),
		Events.TurnStarted.new(1, 5),
		Events.PlayerEliminated.new(2),
		Events.MatchEnded.new(0),
	]

	# Script.get_script_constant_map() дає ім'я → сам об'єкт вкладеного
	# класу (перевірено окремо: те саме посилання, що й Events.X, і те, що
	# instance.get_script() повертає для екземпляра цього класу) — тож
	# можна звірити покриття імен без ручного реєстру "ім'я -> конструктор".
	var expected_names: Array[String] = _event_class_names_from_source()
	var constant_map: Dictionary = load("res://core/events.gd").get_script_constant_map()
	for name in expected_names:
		var covered: bool = false
		for event in all_events:
			if event.get_script() == constant_map.get(name):
				covered = true
				break
		assert_true(covered, "у масиві екземплярів для перевірки диспетчеризації бракує %s" % name)
	# Разом із перевіркою покриття вище це дає бієкцію: рівно один екземпляр
	# на кожен конкретний клас із джерела, без дублів і без зайвих.
	assert_eq(all_events.size(), expected_names.size(),
		"екземплярів мусить бути рівно стільки, скільки конкретних класів у core/events.gd")

	await player.play(all_events)
	assert_false(player.is_playing(), "порожній лукап без жодного видимого юніта все одно доводить масив до кінця")


# --- is_playing() / playback_finished контракт ---------------------------

func test_is_playing_false_before_and_after_empty_playback() -> void:
	assert_false(player.is_playing(), "до play() програвання не йде")
	var empty: Array[Events.BattleEvent] = []
	await player.play(empty)
	assert_false(player.is_playing(), "після завершення play() програвання не йде")


func test_is_playing_true_during_animated_playback_and_signal_fires_after() -> void:
	var view: UnitView = _spawn_view(1)
	player = EventPlayer.new(func(unit_id: int) -> UnitView:
		return view if unit_id == 1 else null)

	var events: Array[Events.BattleEvent] = [
		Events.UnitMoved.new(1, [Vector2i(1, 0)], 0),
	]

	# Масив, не bool: лямбда в GDScript захоплює локальні змінні ЗА ЗНАЧЕННЯМ
	# (копія на момент створення), тож `finished_signal_seen = true` всередині
	# лямбди змінило б лише її власну копію. Array/Dictionary — посилання,
	# тож мутація вмісту видна й зовні лямбди.
	var finished_signal_seen: Array[bool] = [false]
	player.playback_finished.connect(func(): finished_signal_seen[0] = true)

	player.play(events)  # не await — хочемо перевірити стан ПІД час програвання
	assert_true(player.is_playing(), "is_playing() мусить бути true від входу в play() до playback_finished")
	assert_false(finished_signal_seen[0], "сигнал ще не мав прийти — твін ще не прокручений")

	_finish_all_processed_tweens()

	assert_true(finished_signal_seen[0], "playback_finished мусить прийти по завершенню програвання")
	assert_false(player.is_playing(), "is_playing() мусить стати false не пізніше playback_finished — вікна, де воно false, а анімація ще йде, бути не може")


# --- Виправлення 2: UnitMoved несе facing, і подія має останнє слово ------

## core/events.gd.UnitMoved.facing існує саме для цього: фейсинг вирішує
## core/, і вигляд не має виводити його з напрямку останнього кроку path. _handle_unit_moved мусить прокинути event.facing у move_along, а
## не покластися на напрямок останнього кроку (facing=2, схід), який тут
## навмисно суперечить події (facing=6, захід).
func test_unit_moved_event_sets_final_facing_from_the_event_not_last_step_direction() -> void:
	var view: UnitView = _spawn_view(1, 5, 0, Vector2i(0, 0))
	player = EventPlayer.new(func(unit_id: int) -> UnitView:
		return view if unit_id == 1 else null)

	var events: Array[Events.BattleEvent] = [
		Events.UnitMoved.new(1, [Vector2i(1, 0)], 6),
	]
	# Не await: UnitMoved анімується (move_along повертає живий tween.finished),
	# а очікування реального сигналу в headless-тесті — саме та пастка, що
	# описана нагорі файлу. Прокручуємо вручну, той самий прийом, що й в
	# усіх інших тестах цього файлу з анімованою подією.
	player.play(events)
	_finish_all_processed_tweens()

	# Перевіряємо НАПРЯМОК У СВІТІ, а не градуси: звірка кута з формулою
	# `facing * 45` колись уже пропустила помилку зі знаком, бо тест повторював
	# ту саму помилку, що й код. Board.DIRS_8 — незалежне джерело правди.
	var fwd: Vector3 = -view.transform.basis.z
	assert_eq(Vector2i(roundi(fwd.x), roundi(fwd.z)), Board.DIRS_8[6],
		"фінальна орієнтація мусить прийти з event.facing, не з напрямку кроку")


# --- Порядок програвання ---------------------------------------------------

## R19: максимум завжди йде з ростера, тож він однаковий незалежно від
## порядку — порядок довше не можна довести через нього (стара версія цього
## тесту так і робила, і рішення R19/finding 2 це якраз і закрили). Натомість
## доводимо порядок через "останній елемент масиву визначає кінцевий
## стан": два DamageDealt на той самий юніт із різним hp_left — якби
## перестановка сталась, на екрані лишився б hp_left не з того виклику.
func test_play_preserves_event_order() -> void:
	var view: UnitView = _spawn_view(1)
	var unit := _unit(1)
	player = EventPlayer.new(
		func(unit_id: int) -> UnitView: return view if unit_id == 1 else null,
		func(unit_id: int) -> Unit: return unit if unit_id == 1 else null)

	var events: Array[Events.BattleEvent] = [
		Events.DamageDealt.new(1, 40, 60),
		Events.DamageDealt.new(1, 30, 30),
	]
	await player.play(events)

	var expected_ratio: float = 30.0 / float(unit.max_hp())
	assert_almost_eq(view.hp_ratio(), expected_ratio, 0.001,
		"кінцевий стан мусить відповідати останній події масиву (hp_left=30), не першій (hp_left=60)")


## Пряме доведення порядку через журнал резолюцій пошуку: масив із різними
## unit_id мусить дати той самий порядок звернень до пошуку.
##
## Послідовність навмисно НЕ паліндром ([1, 2, 2], не [2, 1, 2]): перевірено
## мутацією — на паліндромі повний розворот масиву подій проходив цей тест
## непоміченим, а розворот і є найімовірніша поломка порядку.
func test_play_resolves_units_in_array_order_not_reshuffled() -> void:
	var view_a: UnitView = _spawn_view(1)
	var view_b: UnitView = _spawn_view(2)
	var resolved_order: Array[int] = []
	player = EventPlayer.new(func(unit_id: int) -> UnitView:
		resolved_order.append(unit_id)
		if unit_id == 1:
			return view_a
		if unit_id == 2:
			return view_b
		return null)

	var events: Array[Events.BattleEvent] = [
		Events.DamageDealt.new(1, 10, 90),
		Events.DamageDealt.new(2, 10, 90),
		Events.DamageDealt.new(2, 10, 80),
	]
	await player.play(events)

	assert_eq(resolved_order, [1, 2, 2], "порядок звернень до лукапа мусить точно повторювати порядок масиву подій")


## Доводить, що play() справді ЧЕКАЄ анімацію (не лише запускає її) —
## наступна подія в масиві не має торкнутись свого юніта, поки твін
## попередньої не прокручено вручну.
func test_play_awaits_animation_before_dispatching_next_event() -> void:
	var view: UnitView = _spawn_view(1)
	var resolved_order: Array[int] = []
	player = EventPlayer.new(func(unit_id: int) -> UnitView:
		resolved_order.append(unit_id)
		return view if unit_id == 1 else null)

	var events: Array[Events.BattleEvent] = [
		Events.UnitMoved.new(1, [Vector2i(1, 0)], 0),
		Events.UnitTurned.new(1, 2),
	]
	player.play(events)  # не await — перевіряємо проміжний стан

	assert_eq(resolved_order, [1], "другу подію не можна торкати, поки перша анімація не завершилась")

	_finish_all_processed_tweens()

	assert_eq(resolved_order, [1, 1], "після завершення твіна наступна подія в черзі мусить розв'язатись")
	assert_false(player.is_playing(), "по завершенню обох подій програвання закінчено")


# --- §3.3.1: відповідь мусить бути ВИДНО --------------------------------

## Скарга власника: «атака у відповідь не відбувається». Core її проводив —
## німим був вигляд: обидва обробники пострілу були no-op, тож обмін читався
## як два тихі стрибки HP-барів. Тест тримає саме те, що поламалось: той, хто
## відповів, мусить це ПОКАЗАТИ, і показ мусить бути очікуваним (Signal), бо
## інакше відповідь злипнеться з першим пострілом в один кадр.
func test_retaliation_is_animated_on_the_retaliator_and_is_awaited() -> void:
	var view: UnitView = _spawn_view(2)
	player = EventPlayer.new(func(unit_id: int) -> UnitView:
		return view if unit_id == 2 else null)

	player.play([Events.ShotRetaliated.new(2, 1, UnitTypes.ArmourSector.FRONT)] as Array[Events.BattleEvent])
	assert_true(player.is_playing(), "відповідь мусить триматися твіном, а не проскакувати за один кадр")

	_finish_all_processed_tweens()
	assert_false(player.is_playing(), "після твіна програвання мусить завершитись")


# --- R18: юніт поза туманом — легальний no-op -----------------------------

func test_event_naming_unknown_unit_id_is_skipped_without_error_and_rest_still_plays() -> void:
	var view: UnitView = _spawn_view(2)
	var unit_2 := _unit(2)
	# Лукапи навмисно не знають unit_id=1 — імітує ворога поза `seen` (§3.5):
	# core/ однаково шле подію, вузла (і запису в ростері для показу) для
	# неї просто нема.
	player = EventPlayer.new(
		func(unit_id: int) -> UnitView: return view if unit_id == 2 else null,
		func(unit_id: int) -> Unit: return unit_2 if unit_id == 2 else null)

	var events: Array[Events.BattleEvent] = [
		Events.DamageDealt.new(1, 10, 90),  # юніт поза туманом — має тихо пропуститись
		Events.DamageDealt.new(2, 30, 70),  # цей мусить все одно відіграти
	]
	await player.play(events)

	var expected_ratio: float = 70.0 / float(unit_2.max_hp())
	assert_almost_eq(view.hp_ratio(), expected_ratio, 0.001, "подія для видимого юніта після пропущеної мусить все одно застосуватись")


func test_no_lookup_injected_is_also_a_legal_no_op() -> void:
	# Конструктор без аргументів (як у brief-тесті) — Callable типово
	# невалідний; жодна подія, що звертається до юніта, не має кинути помилку.
	var events: Array[Events.BattleEvent] = [
		Events.DamageDealt.new(1, 10, 90),
		Events.UnitTurned.new(1, 3),
	]
	await player.play(events)
	assert_false(player.is_playing(), "порожній лукап не має завадити програванню завершитись")


# --- R19: максимум HP — з ростера, ніколи з трафіку подій -----------------

## Пряме доведення R19. DamageDealt несе hp_left і amount, і спокуса вивести
## максимум як їхню суму велика (попередня реалізація так і робила) — але
## сума правдива лише для першого влучання по неушкодженому юніту, а вигляд
## не має права вирішувати число, яким показує чужий стан. Ростер — єдине
## джерело: Unit.max_hp() → core/unit_types.gd.
func test_hp_bar_reads_max_hp_from_the_roster_not_from_event_traffic() -> void:
	var view: UnitView = _spawn_view(1)
	var unit := _unit(1)
	player = EventPlayer.new(
		func(unit_id: int) -> UnitView: return view if unit_id == 1 else null,
		func(unit_id: int) -> Unit: return unit if unit_id == 1 else null)

	# Захист самого тесту: якби ростер випадково давав рівно hp_left+amount,
	# різниця між двома джерелами зникла б і тест перестав би щось доводити.
	assert_ne(unit.max_hp(), 150, "тест втрачає сенс, якщо ростерний максимум збігається з hp_left+amount")

	var damage: Array[Events.BattleEvent] = [Events.DamageDealt.new(1, 50, 100)]
	await player.play(damage)
	assert_almost_eq(view.hp_ratio(), 100.0 / float(unit.max_hp()), 0.001,
		"бар мусить показати 100 із ростерного максимуму, а не із виведених з події 150")
	# Той самий контракт, але текстом, який справді видно на екрані: 150
	# праворуч від скісної означало б, що максимум вивели з трафіку подій.
	assert_eq(view._hp_label.text, "100/%d" % unit.max_hp(),
		"підпис мусить називати ростерний максимум, а не hp_left+amount із події")

	# Друге програвання окремим викликом: ремонт бере той самий ростерний
	# максимум, а не пам'ять про попередні події (її більше немає — і не має
	# з'явитись знову).
	var repair: Array[Events.BattleEvent] = [Events.UnitRepaired.new(1, 100, 200)]
	await player.play(repair)
	assert_almost_eq(view.hp_ratio(), 200.0 / float(unit.max_hp()), 0.001,
		"ремонт читає той самий ростер; будь-який стан, накопичений між викликами play(), дав би інше число")


## Грань R18/R19: вузол є, а ростерного пошуку нема — максимум невідомий,
## тож малювати нічого. Тихий no-op, не помилка й не порожній бар: бар
## лишається тим, що поставив bind().
func test_hp_event_without_unit_lookup_leaves_the_bar_untouched() -> void:
	var view: UnitView = _spawn_view(1)
	player = EventPlayer.new(func(unit_id: int) -> UnitView:
		return view if unit_id == 1 else null)

	var events: Array[Events.BattleEvent] = [
		Events.DamageDealt.new(1, 50, 100),
	]
	await player.play(events)

	assert_almost_eq(view.hp_ratio(), 1.0, 0.001,
		"без ростерного лукапа максимум невідомий — бар не оновлюється й лишається таким, яким його поставив bind()")


# --- Знахідка укриття посеред ходу ------------------------------------------------

## Загін, знайдений на кроці at_step, з'являється тоді, коли ходок доїхав до цього кроку,
## а не після всього шляху; знахідка іншого боку не показується; пізніша UnitFound у хвості
## пакета вдруге нічого не кличе.
func test_unit_found_is_shown_at_its_step_for_the_viewer_only() -> void:
	var view: UnitView = _spawn_view(1, 5, 0, Vector2i(0, 0))
	var calls: Array[int] = []
	player = EventPlayer.new(func(unit_id: int) -> UnitView: return view if unit_id == 1 else null,
		Callable(), Callable(), Callable(), Callable(), func(unit_id: int) -> void: calls.append(unit_id))
	player.viewer = 0
	var events: Array[Events.BattleEvent] = [
		Events.UnitMoved.new(1, [Vector2i(1, 0), Vector2i(2, 0)], 2),
		Events.ApChanged.new(1, 10),
		Events.UnitFound.new(9, 0, 1),
		Events.UnitFound.new(8, 1, 0),
	]
	player.play(events)
	var move: Tween = view._face_tween
	# Поворот на схід, тоді хід танка з розгоном (UnitView.move_pace): ходок на path[0], знахідка — на path[1].
	var pace: Vector3 = view.move_pace()
	var prof: PackedFloat32Array = UnitView._pace_profile(2.0, 1.0 / pace.x, pace.y, pace.z)
	move.custom_step(UnitView.FACE_TURN_DURATION + UnitView._time_at(prof, 1.0) + 0.005)
	assert_eq(calls, [] as Array[int], "на першому кроці ще нічого не знайдено")
	move.custom_step(prof[7] - UnitView._time_at(prof, 1.0))
	assert_eq(calls, [9] as Array[int], "з'являється на кроці знахідки, ще до кінця пакета")
	_finish_all_processed_tweens()
	assert_false(player.is_playing())
	assert_eq(calls, [9] as Array[int], "знахідка боку 1 не для глядача 0, а повтор у хвості — no-op")


## Ходок без вузла (анімації шляху немає) — загін показується самою подією в хвості.
func test_unit_found_without_a_move_animation_is_shown_by_the_event_itself() -> void:
	var calls: Array[int] = []
	player = EventPlayer.new(Callable(), Callable(), Callable(), Callable(), Callable(),
		func(unit_id: int) -> void: calls.append(unit_id))
	player.viewer = 1
	var events: Array[Events.BattleEvent] = [
		Events.UnitMoved.new(1, [Vector2i(1, 0)], 2),
		Events.UnitFound.new(9, 0, 0),
		Events.UnitFound.new(7, 1, 0),
	]
	await player.play(events)
	assert_eq(calls, [7] as Array[int])


# --- Повторний виклик play() під час програвання --------------------------

## Рішення: реентрантний виклик — помилка виклику (наступний коментар у
## самому event_player.gd пояснює чому), а не легітимна черга. Тут
## перевіряємо релізну (без assert) поведінку: другий виклик тихо
## ігнорується, перше програвання не переривається і завершується штатно.
func test_reentrant_play_call_is_ignored_and_first_playback_completes() -> void:
	var view: UnitView = _spawn_view(1)
	player = EventPlayer.new(func(unit_id: int) -> UnitView:
		return view if unit_id == 1 else null)

	var first_events: Array[Events.BattleEvent] = [
		Events.UnitMoved.new(1, [Vector2i(1, 0)], 0),
	]
	var second_events: Array[Events.BattleEvent] = [
		Events.UnitTurned.new(1, 5),
	]

	player.play(first_events)  # не await — лишається "у польоті"
	assert_true(player.is_playing())

	player.play(second_events)  # реентрантний виклик — має бути проігнорований
	assert_true(player.is_playing(), "перше програвання мусить лишитись активним після проігнорованого другого виклику")

	_finish_all_processed_tweens()

	assert_false(player.is_playing(), "перше програвання таки завершується штатно")


## Task 8: зміна мосту — перебудова дошки крізь інжектований Callable.
func test_bridge_changed_calls_board_rebuild() -> void:
	var calls: Array[int] = [0]
	var at: Array[Vector2i] = []
	player = EventPlayer.new(Callable(), Callable(), func(pos: Vector2i) -> void:
		calls[0] += 1
		at.append(pos))
	await player.play([Events.BridgeChanged.new(Vector2i(1, 1), true)] as Array[Events.BattleEvent])
	assert_eq(calls[0], 1)
	assert_eq(at, [Vector2i(1, 1)] as Array[Vector2i], "клітинка мосту йде з подією")


## Уламки показує контейнер (BattleScreen): лише він знає, чиє розвідане зараз на
## екрані. Програвач лише передає подію далі, нічого не вирішуючи.
func test_wreck_events_reach_the_injected_callables_unchanged() -> void:
	var left: Array = []
	var removed: Array = []
	player = EventPlayer.new(Callable(), Callable(), Callable(),
		func(pos: Vector2i, type_id: int, facing: int, owner: int) -> void: left.append([pos, type_id, facing, owner]),
		func(pos: Vector2i, reason: int) -> void: removed.append([pos, reason]))
	await player.play([
		Events.WreckLeft.new(Vector2i(3, 4), 8, 6, 4),
		Events.WreckRemoved.new(Vector2i(5, 1), Wrecks.Reason.BRIDGE_DEMOLISHED),
	] as Array[Events.BattleEvent])
	assert_eq(left, [[Vector2i(3, 4), 8, 6, 4]])
	assert_eq(removed, [[Vector2i(5, 1), Wrecks.Reason.BRIDGE_DEMOLISHED]])


## Вузол польоту, а не значок залишку дронів на UnitView: той теж зветься Drone*.
func _drone_fx() -> Array[Node]:
	return _fx_named("Drone").filter(func(n: Node) -> bool: return n.is_in_group(BattleFx.GROUP))


func _fx_named(prefix: String) -> Array[Node]:
	return get_tree().root.find_children(prefix + "*", "", true, false).filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())


## Влучання видно на цілі, а дульний спалах — лише на стрільці, якого глядач бачить: спалах
## на нерозвіданому тайлі показав би, звідки стріляли (§3.3.1).
func test_unseen_shooter_gets_no_muzzle_flash_but_the_hit_still_shows() -> void:
	var target: UnitView = _spawn_view(2, 5, 0, Vector2i(3, 3))
	var shooter_unit := _unit(1, 5, 1, Vector2i(5, 3))
	var target_unit := _unit(2, 5, 0, Vector2i(3, 3))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return target if id == 2 else null,
		func(id: int) -> Unit: return shooter_unit if id == 1 else (target_unit if id == 2 else null))
	player.play([Events.ShotRetaliated.new(1, 2, UnitTypes.ArmourSector.FRONT)] as Array[Events.BattleEvent])
	assert_eq(_fx_named("Muzzle").size(), 0, "стрілець поза розвіданим — жодного спалаху біля нього")
	var hits: Array[Node] = _fx_named("Hit")
	assert_eq(hits.size(), 1)
	assert_eq((hits[0] as Node3D).position, target.position)
	_finish_all_processed_tweens()


func test_seen_tank_shooter_flashes_at_its_muzzle() -> void:
	var shooter: UnitView = _spawn_view(1, 5, 0, Vector2i(2, 2))
	var shooter_unit := _unit(1, 5, 0, Vector2i(2, 2))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return shooter if id == 1 else null,
		func(id: int) -> Unit: return shooter_unit if id == 1 else null)
	player.play([Events.ShotFired.new(1, 2, UnitTypes.ArmourSector.FRONT)] as Array[Events.BattleEvent])
	assert_eq(_fx_named("Muzzle").size(), 1)
	assert_eq(_fx_named("Hit").size(), 0, "ціль поза розвіданим — влучання не малюємо")
	_finish_all_processed_tweens()


## Спалах влучання — раніше, ніж ціль обертається на стрільця: поворот іде наступною подією
## й чекає, доки мить влучання не дограє.
func test_the_target_turns_only_after_the_hit_moment() -> void:
	var target: UnitView = _spawn_view(2, 5, 0, Vector2i(3, 3))
	var shooter_unit := _unit(1, 5, 1, Vector2i(5, 3))
	var target_unit := _unit(2, 5, 0, Vector2i(3, 3))
	var resolved: Array[String] = []
	player = EventPlayer.new(
		func(id: int) -> UnitView:
			resolved.append("view%d" % id)
			return target if id == 2 else null,
		func(id: int) -> Unit: return shooter_unit if id == 1 else (target_unit if id == 2 else null))
	player.play([
		Events.ShotFired.new(1, 2, UnitTypes.ArmourSector.FRONT),
		Events.UnitTurned.new(2, 2),
	] as Array[Events.BattleEvent])
	assert_eq(_fx_named("Hit").size(), 1, "влучання вже видно")
	assert_eq(target.facing, 0, "а ціль ще не повернулась")
	_finish_all_processed_tweens()
	_finish_all_processed_tweens()
	assert_eq(target.facing, 2)


## §3.4: ціль спершу розвертається до стрільця, і лише тоді відповідає — постріл у
## відповідь не може вилетіти з корпусу, що ще крутиться.
func test_retaliation_waits_for_the_retaliators_turn() -> void:
	var red: UnitView = _spawn_view(2, 5, 1, Vector2i(3, 3))
	var red_unit := _unit(2, 5, 1, Vector2i(3, 3))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return red if id == 2 else null,
		func(id: int) -> Unit: return red_unit if id == 2 else null)
	player.play([
		Events.UnitTurned.new(2, 4),
		Events.ShotRetaliated.new(2, 1, UnitTypes.ArmourSector.FRONT),
	] as Array[Events.BattleEvent])
	assert_eq(_fx_named("Muzzle").size(), 0, "поки корпус крутиться, пострілу нема")
	_finish_all_processed_tweens()
	assert_eq(_fx_named("Muzzle").size(), 1, "розвернувся — тоді стріляє")
	_finish_all_processed_tweens()


## Просіка: подія не фільтрована за спостерігачем (§6), тож вигляд лише сповіщається
## сигналом без даних події; що малювати, вирішує known_broken_map(глядача).
func test_forest_broken_emits_forest_changed_without_payload() -> void:
	var seen: Array[int] = [0]
	player.forest_changed.connect(func() -> void: seen[0] += 1)
	await player.play([Events.ForestBroken.new(Vector2i(1, 1))] as Array[Events.BattleEvent])
	assert_eq(seen[0], 1)


## Бійці лягають у мить влучання, а не на перебудові після пакета: програвач віддає тіло з
## події далі, а чи бачить його глядач, вирішує екран.
func test_figures_fell_hands_the_body_on() -> void:
	var got: Array[Casualties.Body] = []
	player.figures_fell.connect(func(b: Casualties.Body) -> void: got.append(b))
	var body := Casualties.Body.new(3, Vector2i(2, 4), 1, 0, 6, 3, 1)
	await player.play([Events.FiguresFell.new(body)] as Array[Events.BattleEvent])
	assert_eq(got.size(), 1)
	assert_same(got[0], body)


## Удар дрона з загону, якого глядач не бачить, однаково показує влучання — як і гармата з
## невидимого стрільця. Запуску біля загону нема: його вузла нема.
func test_drone_from_an_unseen_squad_still_shows_the_hit() -> void:
	var target: UnitView = _spawn_view(2, 5, 0, Vector2i(3, 3))
	var target_unit := _unit(2, 5, 0, Vector2i(3, 3))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return target if id == 2 else null,
		func(id: int) -> Unit: return target_unit if id == 2 else null)
	player.play([Events.DroneLaunched.new(1, 2, 1)] as Array[Events.BattleEvent])
	assert_eq(_fx_named("Hit").size(), 1)
	assert_eq(_fx_named("Muzzle").size(), 0)
	_finish_all_processed_tweens()


## Видимий загін: дрон летить від нього до цілі (вузол у контейнері юнітів), а влучання
## грається лише по прильоті; по завершенні вузол польоту звільняється.
func test_drone_from_a_visible_squad_flies_then_hits_and_frees_itself() -> void:
	var shooter: UnitView = _spawn_view(1, 9, 0, Vector2i(1, 1))
	var target: UnitView = _spawn_view(2, 5, 1, Vector2i(4, 3))
	var shooter_unit := _unit(1, 9, 0, Vector2i(1, 1))
	var target_unit := _unit(2, 5, 1, Vector2i(4, 3))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return shooter if id == 1 else (target if id == 2 else null),
		func(id: int) -> Unit: return shooter_unit if id == 1 else (target_unit if id == 2 else null))
	player.play([Events.DroneLaunched.new(1, 2, 1)] as Array[Events.BattleEvent])
	assert_eq(_drone_fx().size(), 1)
	var puff: Array[Node] = _fx_named("LaunchPuff")
	assert_eq(puff.size(), 1)
	assert_eq(puff[0].get_parent(), shooter.get_parent(), "дим старту в контейнері, а не дитина дрона: переживає його")
	assert_eq(_fx_named("Hit").size(), 0, "поки дрон летить, влучання нема")
	assert_lt(BattleFx.DRONE_FLIGHT_SEC, 1.2, "політ короткий: хід читають, а не женуть")
	_finish_all_processed_tweens()
	assert_eq(_fx_named("Hit").size(), 1)
	await get_tree().process_frame
	assert_eq(_drone_fx().size(), 0)
	_finish_all_processed_tweens()


## Політ не стартує з тайла, якого глядач не бачить (§3.3.1): вузла польоту нема зовсім.
func test_drone_from_an_unseen_squad_has_no_flight_node() -> void:
	var target: UnitView = _spawn_view(2, 5, 0, Vector2i(3, 3))
	var target_unit := _unit(2, 5, 0, Vector2i(3, 3))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return target if id == 2 else null,
		func(id: int) -> Unit: return target_unit if id == 2 else null)
	player.play([Events.DroneLaunched.new(1, 2, 1)] as Array[Events.BattleEvent])
	assert_eq(_drone_fx().size(), 0)
	assert_eq(_fx_named("LaunchPuff").size(), 0, "пил старту теж не показує, звідки пустили")
	_finish_all_processed_tweens()


## Кладення міни не лишає на дошці жодного сліду для інших гравців (§3.11): подія нічого не малює.
func test_mine_placed_draws_nothing() -> void:
	var before: int = get_tree().root.find_children("*", "", true, false).size()
	await player.play([Events.MinePlaced.new(Vector2i(2, 2), 0)] as Array[Events.BattleEvent])
	assert_eq(get_tree().root.find_children("*", "", true, false).size(), before)


## «Зберегти й вийти» посеред паузи влучання: екран звільнено, і програвач після паузи не
## сміє грати решту подій чи кликати завершення в мертвий екран.
func test_stop_ends_playback_at_the_next_pause() -> void:
	var target: UnitView = _spawn_view(2, 5, 0, Vector2i(3, 3))
	var target_unit := _unit(2, 5, 0, Vector2i(3, 3))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return target if id == 2 else null,
		func(id: int) -> Unit: return target_unit if id == 2 else null)
	var finished: Array[bool] = [false]
	player.playback_finished.connect(func() -> void: finished[0] = true)
	player.play([
		Events.ShotFired.new(1, 2, UnitTypes.ArmourSector.FRONT),
		Events.DamageDealt.new(2, 300, 100),
	] as Array[Events.BattleEvent])
	player.stop()
	_finish_all_processed_tweens()
	assert_false(player.is_playing())
	assert_false(finished[0], "зупинене програвання не повідомляє про завершення")
	assert_eq(target.hp_ratio(), 1.0, "подія після паузи вже не грається")



## Гаубиця по піхоті грає саму мить розриву (що слід на ґрунті не лишається, стереже
## test_a_shell_on_infantry_leaves_no_ground_mark у test_battle_screen).
func test_shots_leave_no_crater() -> void:
	var target: UnitView = _spawn_view(2, 0, 0, Vector2i(3, 3))
	var target_unit := _unit(2, 0, 0, Vector2i(3, 3))
	var gun := _unit(1, 9, 1, Vector2i(7, 3))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return target if id == 2 else null,
		func(id: int) -> Unit: return gun if id == 1 else (target_unit if id == 2 else null))
	player.play([Events.ShotFired.new(1, 2, UnitTypes.ArmourSector.FRONT)] as Array[Events.BattleEvent])
	assert_eq(target.get_parent().find_children("Hit*", "", false, false).size(), 1, "розрив видно")
	_finish_all_processed_tweens()


## Спалах стрільця береться з виміру набору власника (4 — набір 1), не набору 0.
func test_muzzle_flash_uses_the_shooters_set() -> void:
	var row: Dictionary = {"hull": Vector3(0.5, 0.2, 0.9), "barrel": 0.7, "wheel": 0.05, "extras": [&"turret"]}
	UnitSilhouettes.use_models({Vector2i(1, 5): UnitModelFixture.mesh(row.hull)})
	UnitSilhouettes.use_set_specs({1: {5: row}})
	var shooter: UnitView = _spawn_view(1, 5, 4, Vector2i(2, 2))
	var shooter_unit := _unit(1, 5, 4, Vector2i(2, 2))
	player = EventPlayer.new(
		func(id: int) -> UnitView: return shooter if id == 1 else null,
		func(id: int) -> Unit: return shooter_unit if id == 1 else null)
	player.play([Events.ShotFired.new(1, 2, UnitTypes.ArmourSector.FRONT)] as Array[Events.BattleEvent])
	var flashes: Array[Node] = _fx_named("Muzzle")
	assert_eq(flashes.size(), 1)
	assert_ne(UnitSilhouettes.muzzle(5, 1), UnitSilhouettes.muzzle(5, 0), "передумова: набори різняться")
	assert_eq((flashes[0] as Node3D).position, shooter.transform * UnitSilhouettes.muzzle(5, 1))
	_finish_all_processed_tweens()


## Пакет чекає перекидання бійця лише тоді, коли перед падінням було влучання в це відділення; здача теж кладе
## тіла, але без влучання — там чекати нічого.
func test_figures_fell_pauses_only_after_a_hit_on_that_squad() -> void:
	player.figures_fell.connect(func(_b: Casualties.Body) -> void: pass)
	var body := Casualties.Body.new(5, Vector2i(2, 2), 1, 0, 0, 2, 2)
	var fell := Events.FiguresFell.new(body)
	player._batch = [Events.DamageDealt.new(5, 50, 50), fell] as Array[Events.BattleEvent]
	player._batch_index = 1
	assert_true(player._dispatch(fell) is Signal, "після влучання — чекає перекидання")
	player._batch = [fell] as Array[Events.BattleEvent]
	player._batch_index = 0
	assert_null(player._dispatch(fell), "здача без влучання — не чекає")
	player._batch = [Events.DamageDealt.new(9, 50, 50), fell] as Array[Events.BattleEvent]
	player._batch_index = 1
	assert_null(player._dispatch(fell), "влучання в інше відділення — не чекає")
	player._batch = [Events.DamageDealt.new(5, 50, 50), Events.UnitTurned.new(5, 2), fell] as Array[Events.BattleEvent]
	player._batch_index = 2
	assert_null(player._dispatch(fell), "влучання не просто перед падінням — не те падіння, не чекає")
