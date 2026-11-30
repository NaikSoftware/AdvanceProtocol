class_name MoveCommand
extends Command

var unit_id: int = 0
var target: Vector2i = Vector2i.ZERO

## Напрямку в наказі немає навмисно: після ходу юніт дивиться вздовж останнього
## кроку. Обраний напрямок на ході, що витрачає останні AP, був би поворотом на 0 AP
## в обхід TurnCommand (§3.4).
static func create(p_unit_id: int, p_target: Vector2i) -> MoveCommand:
	var c := MoveCommand.new()
	c.unit_id = p_unit_id
	c.target = p_target
	return c

func validate(state: BattleState) -> String:
	if state.is_over():
		return "ERR_MATCH_OVER"
	var u: Unit = state.get_unit(unit_id)
	if u == null or not u.is_alive():
		return "ERR_NO_SUCH_UNIT"
	if u.owner != state.active_player:
		return "ERR_NOT_YOUR_UNIT"
	if u.has_fired:
		return "ERR_ALREADY_FIRED"
	if not state.board.in_bounds(target):
		return "ERR_OFF_BOARD"
	# Хід на місці нічого не робить: поворот на місці — це TurnCommand.
	if target == u.pos:
		return "ERR_OWN_TILE"
	# §3.5: планування — з того, що гравець знає, а не з того, що є. Тайл, зайнятий
	# невидимим ворогом, лишається законною ціллю: команда проходить перевірку, а
	# рух зупиниться перед ним у apply(). Помилки на це немає навмисно — вона
	# повідомляла б рівно те, чого гравець не має знати. «Невидимим» тут означає
	# «на нерозвіданій землі»: ворог на давно розвіданому тайлі у карту знання
	# входить, і маршрут законно його обходить.
	# Відома міна — своя чи знайдена чужа — така сама перешкода, як видимий юніт
	# (§3.11): на неї не прокладають маршрут і не роблять її ціллю, бо рве вона будь-кого.
	# Просіки — так само з відомого (§3.2): маршрут крізь ліс, повалений невидимим
	# танком, доніс би, куди той танк поїхав.
	var occupied: Dictionary = state.known_blocked_map(u.owner)
	occupied.erase(u.pos)
	var zones: Pathing.Zones = Pathing.compute_zones(state.board, u, occupied, state.known_broken_map(u.owner))
	if not zones.can_reach(target):
		return "ERR_OUT_OF_RANGE"
	return ""

func apply(state: BattleState) -> Array[Events.BattleEvent]:
	assert(validate(state) == "", "apply() без успішного validate()")
	var out: Array[Events.BattleEvent] = []
	var u: Unit = state.get_unit(unit_id)
	# Маршрут будується з тієї ж неправдивої карти, що й у validate(): гравець веде
	# юніт крізь землю, яка ВИГЛЯДАЄ порожньою. Правда перевіряється потайлово нижче.
	var occupied: Dictionary = state.known_blocked_map(u.owner)
	occupied.erase(u.pos)
	var zones: Pathing.Zones = Pathing.compute_zones(state.board, u, occupied, state.known_broken_map(u.owner))
	var path: Array[Vector2i] = Pathing.path_to(zones, target)

	var walked: Array[Vector2i] = []
	var spent: int = 0
	# Усе, що сталося ДОРОГОЮ, збирається окремо: подія руху йде заголовком, а цей
	# хвіст — за нею, у порядку кроків. Складати одразу в out не можна, бо UnitMoved
	# знає свій шлях лише тоді, коли хід уже завершився.
	var trail: Array[Events.BattleEvent] = []

	# Хід крокує тайл за тайлом, і кожен крок може виявитись останнім. Обидва
	# обриви — заблокований тайл і міна — живуть у цьому одному циклі навмисно:
	# два окремі проходи по шляху мусили б повторювати умови одне одного й
	# розійшлися б при першій же правці.
	for step: Vector2i in path:
		# §3.5: правдива зайнятість, а не та, з якої будувався маршрут. Юніт, якого
		# гравець не бачив, спиняє колону перед собою — рівно так само, як міна
		# спиняє її на собі: рух обривається там, де дійсність не збіглася з планом.
		#
		# Зайнятість перевіряється ДО міни на тому ж тайлі: юніт, який не може туди
		# в'їхати, не може там і підірватися.
		#
		# Відома міна спиняє так само, як невидимий юніт. Маршрут її вже
		# обминав, тож спрацьовує це лише тоді, коли інженер знайшов міну ДОРОГОЮ
		# (reveal_near() нижче, на попередньому кроці): знайдена міна — перешкода
		# (§3.11), і в'їхати в неї за старим планом означало б покарати гравця за
		# те, що він розвідав.
		#
		# Уламки, яких гравець не знав (§3.14), спиняють техніку так само, як невидимий
		# юніт: план вів крізь них, бо тайл не розвіданий.
		if (state.unit_at(step) != null or Mines.is_known(state, step, u.owner)
				or Wrecks.blocks(state, u, step)):
			# Обрив — це подія, а не мовчанка. Без неї вигляд відрізняв би недоїзд від
			# коротшого наказу лише порівнянням target із довжиною шляху, а обрив на
			# першому кроці не відрізнив би від повороту TurnCommand ніяк. Міна собі такої
			# події не потребує: MineTriggered уже називає і юніт, і тайл, на якому все
			# скінчилось, тобто говорить те саме й ще й причину.
			trail.append(Events.MoveBlocked.new(unit_id, step))
			break
		# Ціна — за правдою про ліс, як і зайнятість. Знання лише відстає від правди, тож
		# ця ціна ніколи не вища за заплановану: просіка дешевша за цілий ліс.
		spent += Rules.entry_cost_at(u, state.board, step, state.broken_forest.has(step))
		# Напрям — покроково, а не раз після ходу: техніка, що гине на міні посеред
		# шляху, лишає уламки (§3.14) за напрямком саме того кроку.
		u.facing = Board.facing_towards(u.pos, step)
		u.pos = step
		u.found_by = 0
		walked.append(step)
		# Знахідка укриття — на кожному кроці й в обидва боки: і цей юніт міг пройти повз
		# будинок із ворогом, і сам він міг увійти в будинок поруч із ворогом.
		trail.append_array(state.discover_cover(walked.size() - 1))

		# §3.5/§6: туман оновлюється ЩОЙНО юніт став на новий тайл — до всього, що
		# на тому тайлі станеться, і на КОЖНОМУ кроці, а не лише на останньому.
		# Інакше подія про тайл (MineTriggered, MineRevealed) випереджає TileRevealed
		# цього ж тайла, і вигляд, програючи список по черзі, малює вибух чи міну на
		# тайлі, який для гравця ще в тумані. Перерахунок саме покроковий, бо seen
		# накопичується: те, що юніт побачив із середини шляху й лишив позаду, з
		# кінцевої позиції вже не видно — при перерахунку раз на хід воно зникло б
		# із пам'яті гравця, хоч юніт повз нього й проїхав.
		trail.append_array(state.refresh_vision(u.owner))
		# §3.2: танк валить ліс на вході, уже заплативши за цілий. Після туману — щоб
		# ForestBroken не випередив TileRevealed свого тайла; до міни — бо дерева падають
		# від самого в'їзду, навіть коли міна тут же спинить танк.
		if u.unit_class() == UnitTypes.UnitClass.TANK and state.board.kind_at(step) == Terrain.Kind.FOREST \
				and not state.broken_forest.has(step):
			state.broken_forest[step] = true
			trail.append(Events.ForestBroken.new(step))
		# §3.11: детонація — на вході в тайл, а не в кінці шляху, тож мінне поле не
		# переїдеш, просто не спиняючись на ньому. Умова обриву — рівно та, за якою
		# детонує Mines.step_on(): порожній список означає, що не вибухнуло нічого.
		var blast: Array[Events.BattleEvent] = Mines.step_on(state, u)
		trail.append_array(blast)
		# Смерть на міні гасить власний огляд юніта, тож перерахунок потрібен ще раз —
		# і лише на цій гілці: нових тайлів він не відкриває, отже й подій не додає,
		# але visible мертвого юніта мусить згаснути. Міна на переправі валить і чужих,
		# що стоять на ній, — тоді гасне й їхній огляд (BattleState.refresh_vision_all()).
		if blast.any(func(x: Events.BattleEvent) -> bool: return x is Events.UnitDestroyed and x.unit_id != u.id):
			trail.append_array(state.refresh_vision_all())
		elif not u.is_alive():
			trail.append_array(state.refresh_vision(u.owner))
		# Стоїть ПІСЛЯ перерахунку туману: розкрита міна завжди лежить на тайлі, який
		# гравець бачить, і потік подій має говорити те саме, що й кінцевий стан.
		trail.append_array(Mines.reveal_near(state, u.owner))
		if not blast.is_empty() or not u.is_alive():
			break

	# AP списується за тайли, у які юніт СПРАВДІ ввійшов, — тому воно й додається
	# покроково, а не береться з zones.cost_to(): обірваний хід не має коштувати як
	# запланований. Ця сума заразом закриває те, заради чого тут раніше стояла
	# перевірка can_reach(): cost_to() для недосяжного тайла повертає −1 (assert
	# вирізається в release-збірці), а spend_ap(−1) ДОДАВ би юнітові очко дії —
	# нелегальний хід ставав би вигіднішим за легальний. Вартість входу завжди
	# додатна, отже spent >= 0 і жоден обрив не може нагородити рухом; а що кожен
	# крок оплачується рівно своєю ціною, обірваний хід коштує рівно стільки ж, як
	# коштував би окремий законний хід до тієї самої точки.
	assert(spent <= u.ap, "хід не може коштувати більше за наявний AP: %d > %d" % [spent, u.ap])

	# Обличчя — від кроку, який юніт СПРАВДІ зробив, а не куди його вели: після обриву
	# останній крок шляху може так і не відбутися. Обрив на першому ж кроці лишає
	# напрям як був.
	var final_facing: int = u.facing
	u.spend_ap(spent)

	# Порожній шлях буває лише від обриву на першому ж кроці: юніт нікуди не зрушив,
	# і заголовком іде UnitTurned (напрямок не змінився), а не UnitMoved з порожнім
	# шляхом, — щоб вигляд не розрізняв ці випадки за довжиною масиву. Причину
	# називає MoveBlocked у хвості.
	if walked.is_empty():
		out.append(Events.UnitTurned.new(unit_id, final_facing))
	else:
		out.append(Events.UnitMoved.new(unit_id, walked, final_facing))
	out.append(Events.ApChanged.new(unit_id, u.ap))
	out.append_array(trail)
	return out
