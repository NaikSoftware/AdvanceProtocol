extends GutTest

var state: BattleState

func before_each() -> void:
	state = BattleState.create(Board.create(10, 10, Terrain.GroundState.DRY), 2, 21)
	state.active_player = 0

func _engineer(pos: Vector2i) -> Unit:
	return state.add_unit(11, 0, pos, 0)

func test_lay_mine_on_adjacent_tile() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var cmd: EngineerCommand = EngineerCommand.create(e.id, EngineerCommand.Action.LAY_MINE, Vector2i(4, 3))
	assert_eq(cmd.validate(state), "")
	cmd.apply(state)
	assert_not_null(Mines.mine_at(state, Vector2i(4, 3)))
	assert_true(e.ap < e.max_ap(), "дія коштує fire_cost")

func test_diagonal_target_is_rejected() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var cmd: EngineerCommand = EngineerCommand.create(e.id, EngineerCommand.Action.LAY_MINE, Vector2i(5, 5))
	assert_eq(cmd.validate(state), "ERR_NOT_ADJACENT", "§3.8: лише ортогонально сусідній тайл")

func test_clear_mine_removes_it() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	Mines.place(state, Vector2i(4, 3), 1)
	EngineerCommand.create(e.id, EngineerCommand.Action.CLEAR_MINE, Vector2i(4, 3)).apply(state)
	assert_null(Mines.mine_at(state, Vector2i(4, 3)))

## Переправа (4,1)–(4,3) з'єднана по вертикалі; міст на (6,3) — окрема переправа.
func _crossing(kind: int = Terrain.Kind.BRIDGE) -> void:
	for y in range(1, 4):
		state.board.set_kind(Vector2i(4, y), kind)
	state.board.set_kind(Vector2i(6, 3), kind)

func _of(events: Array, cls: Variant) -> Array:
	return events.filter(func(ev: Events.BattleEvent) -> bool: return is_instance_of(ev, cls))

func _first(events: Array, cls: Variant) -> int:
	for i in events.size():
		if is_instance_of(events[i], cls):
			return i
	return -1

func _last(events: Array, cls: Variant) -> int:
	for i in range(events.size() - 1, -1, -1):
		if is_instance_of(events[i], cls):
			return i
	return -1

## Підривають не клітинку, а всю переправу: часткового стану мосту не буває.
func test_demolishing_one_cell_drops_the_whole_crossing() -> void:
	_crossing()
	var e: Unit = _engineer(Vector2i(4, 4))
	var events: Array = EngineerCommand.create(e.id, EngineerCommand.Action.DEMOLISH_BRIDGE, Vector2i(4, 3)).apply(state)
	var cells: Array = []
	for y in range(1, 4):
		assert_eq(state.board.kind_at(Vector2i(4, y)), Terrain.Kind.BRIDGE_DESTROYED, "клітинка (4,%d)" % y)
		assert_false(state.board.penalty_at(Vector2i(4, y)) < Terrain.IMPASSABLE)
	for ev in _of(events, Events.BridgeChanged):
		assert_true(ev.destroyed)
		cells.append(ev.pos)
	cells.sort()
	assert_eq(cells, [Vector2i(4, 1), Vector2i(4, 2), Vector2i(4, 3)], "одна BridgeChanged на клітинку")
	assert_eq(state.board.kind_at(Vector2i(6, 3)), Terrain.Kind.BRIDGE, "інша переправа ціла")

## Ворог на будь-якій клітинці переправи йде в річку разом із нею: та сама низка подій,
## що й від смертельного влучання, а всі обвали — раніше за перших загиблих.
func test_demolishing_a_crossing_destroys_every_enemy_on_it() -> void:
	_crossing()
	var e: Unit = _engineer(Vector2i(4, 4))
	var near: Unit = state.add_unit(5, 1, Vector2i(4, 3), 0)
	var far: Unit = state.add_unit(0, 1, Vector2i(4, 1), 0)
	var reserve: Unit = state.add_unit(5, 1, Vector2i(9, 9), 0)
	var hp: Dictionary = {near.id: near.hp, far.id: far.hp}
	var cmd: EngineerCommand = EngineerCommand.create(e.id, EngineerCommand.Action.DEMOLISH_BRIDGE, Vector2i(4, 3))
	assert_eq(cmd.validate(state), "", "ворог на переправі не заважає підриву")
	var events: Array = cmd.apply(state)

	for victim: Unit in [near, far]:
		assert_false(victim.is_alive(), "юніт на %s гине з переправою" % victim.pos)
		var dealt: int = -1
		var destroyed: int = -1
		for i in events.size():
			if events[i] is Events.DamageDealt and events[i].unit_id == victim.id:
				dealt = i
				assert_eq(events[i].amount, hp[victim.id])
			if events[i] is Events.UnitDestroyed and events[i].unit_id == victim.id:
				destroyed = i
		assert_true(dealt >= 0 and destroyed > dealt, "DamageDealt, потім UnitDestroyed — як від смертельного влучання")
	assert_true(_last(events, Events.BridgeChanged) < _first(events, Events.DamageDealt), "спершу обвал усієї переправи")
	assert_eq(_of(events, Events.WreckLeft).size(), 0, "техніка в річці уламків не лишає")
	assert_true(reserve.is_alive() and not state.is_over(), "у гравця 1 лишився юніт — матч триває")

func test_demolishing_a_crossing_under_the_last_enemy_units_ends_the_match() -> void:
	_crossing()
	var e: Unit = _engineer(Vector2i(4, 4))
	state.add_unit(5, 1, Vector2i(4, 3), 0)
	state.add_unit(0, 1, Vector2i(4, 2), 0)
	var events: Array = EngineerCommand.create(e.id, EngineerCommand.Action.DEMOLISH_BRIDGE, Vector2i(4, 3)).apply(state)
	assert_eq(state.winner, 0, "останні юніти гравця 1 загинули — check_elimination() завершує матч")
	assert_eq(_of(events, Events.PlayerEliminated).size(), 1)
	assert_eq(_of(events, Events.MatchEnded).size(), 1)
	assert_true(_first(events, Events.PlayerEliminated) > _last(events, Events.UnitDestroyed),
		"вибуття — після всіх загиблих")

## Інженер не скидає своїх у річку: свій юніт на будь-якій клітинці переправи забороняє підрив.
func test_demolishing_a_crossing_with_an_own_unit_anywhere_on_it_is_rejected() -> void:
	_crossing()
	var e: Unit = _engineer(Vector2i(4, 4))
	var own: Unit = state.add_unit(5, 0, Vector2i(4, 1), 0)
	var cmd: EngineerCommand = EngineerCommand.create(e.id, EngineerCommand.Action.DEMOLISH_BRIDGE, Vector2i(4, 3))
	assert_eq(cmd.validate(state), "ERR_OWN_UNIT_ON_CROSSING")
	assert_eq(state.board.kind_at(Vector2i(4, 3)), Terrain.Kind.BRIDGE, "міст цілий")
	assert_true(own.is_alive())
	assert_eq(e.ap, e.max_ap(), "AP не списано")

func test_an_engineer_on_the_crossing_cannot_demolish_it_under_itself() -> void:
	_crossing()
	var e: Unit = _engineer(Vector2i(4, 2))
	assert_eq(EngineerCommand.create(e.id, EngineerCommand.Action.DEMOLISH_BRIDGE, Vector2i(4, 3)).validate(state),
		"ERR_OWN_UNIT_ON_CROSSING")

## Ремонт відновлює всю переправу, інакше він сам створив би частковий міст.
func test_repair_bridge_restores_the_whole_crossing() -> void:
	_crossing(Terrain.Kind.BRIDGE_DESTROYED)
	var e: Unit = _engineer(Vector2i(4, 4))
	var events: Array = EngineerCommand.create(e.id, EngineerCommand.Action.REPAIR_BRIDGE, Vector2i(4, 3)).apply(state)
	for y in range(1, 4):
		assert_eq(state.board.kind_at(Vector2i(4, y)), Terrain.Kind.BRIDGE, "клітинка (4,%d)" % y)
	var cells: Array = []
	for ev in _of(events, Events.BridgeChanged):
		assert_false(ev.destroyed)
		cells.append(ev.pos)
	cells.sort()
	assert_eq(cells, [Vector2i(4, 1), Vector2i(4, 2), Vector2i(4, 3)], "одна BridgeChanged на клітинку")
	assert_eq(state.board.kind_at(Vector2i(6, 3)), Terrain.Kind.BRIDGE_DESTROYED, "інша переправа так і лежить")

func test_repair_heals_a_damaged_friendly_unit() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var friend: Unit = state.add_unit(5, 0, Vector2i(4, 3), 0)
	friend.hp = 100
	EngineerCommand.create(e.id, EngineerCommand.Action.REPAIR_UNIT, Vector2i(4, 3)).apply(state)
	assert_true(friend.hp > 100)
	assert_true(friend.hp <= friend.max_hp(), "лікування не перевищує максимум")

func test_repair_amount_at_full_ap_ranges_up_to_the_ap_bonus() -> void:
	# §3.8: (40 + rand(0, ap_left - fire_cost)) / 2. Engineer vehicle (type 11):
	# max_ap 76, fire_cost 30 -> n = 46 at full AP.
	# roll=0   (mininum of rand(0,46))  -> (40+0)/2  = 20  — the floor.
	# roll=46  (maximum of rand(0,46))  -> (40+46)/2 = 43  — the ceiling.
	# Sampled across many seeds (same idiom as test_rules_damage.gd's _samples()),
	# so the assertion is on the formula's exact analytical bounds, not on one
	# seed's arbitrary output.
	var fresh: Unit = _engineer(Vector2i(1, 1))
	var lo: int = 999999
	var hi: int = -999999
	for s in 200:
		var rng := RandomNumberGenerator.new()
		rng.seed = s
		var v: int = EngineerCommand.repair_amount(rng, fresh)
		lo = mini(lo, v)
		hi = maxi(hi, v)
	assert_eq(lo, 20, "roll=0 -> (40+0)/2 = 20")
	assert_eq(hi, 43, "roll=46 -> (40+46)/2 = 43 — повні AP піднімають стелю")

func test_repair_amount_is_exactly_the_floor_when_ap_is_spent() -> void:
	# ap_left == fire_cost -> n = 0. Rules.roll() returns 0 for n <= 0 WITHOUT
	# reading the rng at all, so this is deterministic regardless of seed —
	# no sampling needed to know it is exactly 20 every time.
	var tired: Unit = _engineer(Vector2i(8, 8))
	tired.ap = tired.fire_cost()
	for s in 5:
		var rng := RandomNumberGenerator.new()
		rng.seed = s
		assert_eq(EngineerCommand.repair_amount(rng, tired), 20,
			"§3.8: інженер, що весь хід їхав, ремонтує рівно на підлогу формули")

func test_repair_apply_produces_the_hand_derived_hp_delta() -> void:
	# Integration test through the real apply(), to catch an AP/repair
	# ordering regression that a pure repair_amount() test cannot see (it
	# never touches AP state at all).
	#
	# Ground truth for the derivation: BattleState.create(..., 21) in
	# before_each seeds state.rng with 21. Nothing before this call consumes
	# state.rng (BattleState.create()/add_unit() never touch it), so this is
	# the very first draw. Independently probed with RandomNumberGenerator
	# directly (NOT via EngineerCommand/repair_amount — the RNG primitive
	# Rules.roll() itself wraps, not the code under test):
	#   seed=21, first randi_range(0, 46) == 41
	# n = 46 because the engineer vehicle (type 11) is at full AP (76) minus its
	# fire_cost (30). repair_amount = (40 + 41) / 2 = 40 (int division of
	# 81/2 truncates). friend starts at hp=100, so hp_left = 140.
	var e: Unit = _engineer(Vector2i(4, 4))
	var friend: Unit = state.add_unit(5, 0, Vector2i(4, 3), 0)
	friend.hp = 100
	EngineerCommand.create(e.id, EngineerCommand.Action.REPAIR_UNIT, Vector2i(4, 3)).apply(state)
	assert_eq(friend.hp, 140, "seed 21: roll=41 -> (40+41)/2=40 -> 100+40")

func test_repair_of_enemy_unit_is_rejected() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var enemy: Unit = state.add_unit(5, 1, Vector2i(4, 3), 0)
	enemy.hp = 1  # damaged, not merely undamaged — isolates the ownership check:
	# an enemy at full HP would also be rejected as "undamaged", which would
	# pass even if the ownership check were deleted outright.
	assert_eq(EngineerCommand.create(e.id, EngineerCommand.Action.REPAIR_UNIT, Vector2i(4, 3)).validate(state),
		"ERR_NO_FRIENDLY_UNIT_THERE")

func test_non_engineer_cannot_use_engineer_actions() -> void:
	var tank: Unit = state.add_unit(5, 0, Vector2i(4, 4), 0)
	assert_eq(EngineerCommand.create(tank.id, EngineerCommand.Action.LAY_MINE, Vector2i(4, 3)).validate(state),
		"ERR_NOT_AN_ENGINEER")

func test_action_without_enough_ap_is_rejected() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	e.ap = 1
	assert_eq(EngineerCommand.create(e.id, EngineerCommand.Action.LAY_MINE, Vector2i(4, 3)).validate(state),
		"ERR_NOT_ENOUGH_AP")

# --- Запити для панелі інженера (Task 4a) ---

const A := EngineerCommand.Action

func test_lay_mine_status_lists_free_adjacent_tiles_only() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	state.add_unit(5, 1, Vector2i(4, 3), 0)
	var st: Dictionary = EngineerCommand.action_status(state, e.id, A.LAY_MINE)
	assert_eq(st["tiles"].size(), 3)
	assert_false(st["tiles"].has(Vector2i(4, 3)))
	assert_eq(st["reason"], "")

func test_status_reason_when_no_ap() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	e.ap = 20
	var st: Dictionary = EngineerCommand.action_status(state, e.id, A.LAY_MINE)
	assert_eq(st["tiles"], [])
	assert_eq(st["reason"], "ERR_NOT_ENOUGH_AP")

func test_clear_mine_reason_without_mine() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	assert_eq(EngineerCommand.action_status(state, e.id, A.CLEAR_MINE)["reason"], "ERR_NO_MINE_THERE")

func test_demolish_bridge_forbidden_with_own_unit_on_it() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	state.board.set_kind(Vector2i(4, 3), Terrain.Kind.BRIDGE)
	state.add_unit(5, 0, Vector2i(4, 3), 0)
	var st: Dictionary = EngineerCommand.action_status(state, e.id, A.DEMOLISH_BRIDGE)
	assert_eq(st["tiles"], [])
	# Сусіди відмовляють з різних причин (зайнято / немає мосту) — жодна з них не
	# головна, тож загальна причина.
	assert_eq(st["reason"], "ERR_NO_ADJACENT_TARGET")

func test_status_unit_reason_wins_over_tile_reasons() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	e.has_fired = true
	assert_eq(EngineerCommand.action_status(state, e.id, A.CLEAR_MINE)["reason"], "ERR_ALREADY_FIRED")
	var foe: Unit = state.add_unit(11, 1, Vector2i(8, 8), 0)
	assert_eq(EngineerCommand.action_status(state, foe.id, A.LAY_MINE),
		{"tiles": [] as Array[Vector2i], "reason": "ERR_NOT_YOUR_UNIT"})

func test_status_same_tile_reason_on_every_neighbour_is_kept() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	assert_eq(EngineerCommand.action_status(state, e.id, A.REPAIR_BRIDGE)["reason"], "ERR_NOTHING_TO_REPAIR")

func test_status_mixed_tile_reasons_give_no_adjacent_target() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	state.add_unit(5, 0, Vector2i(4, 3), 0)  # неушкоджений свій танк
	assert_eq(EngineerCommand.action_status(state, e.id, A.REPAIR_UNIT)["reason"], "ERR_NO_ADJACENT_TARGET")

func test_status_specific_reason_on_one_neighbour_still_gives_no_adjacent_target() -> void:
	# Один сусід відмовляє своєю причиною (міна), решта — іншою (зайнято): жодна
	# не головна, тож панель показує загальну причину, а не першу в DIRS_4.
	var e: Unit = _engineer(Vector2i(4, 4))
	Mines.place(state, Vector2i(4, 3), 0)
	for p in [Vector2i(5, 4), Vector2i(4, 5), Vector2i(3, 4)]:
		state.add_unit(5, 0, p, 0)
	assert_eq(EngineerCommand.create(e.id, A.LAY_MINE, Vector2i(4, 3)).validate(state), "ERR_MINE_ALREADY_THERE")
	assert_eq(EngineerCommand.action_status(state, e.id, A.LAY_MINE),
		{"tiles": [] as Array[Vector2i], "reason": "ERR_NO_ADJACENT_TARGET"})

func test_status_never_changes_state_or_rng() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var before: String = JSON.stringify(BattleSerializer.to_dict(state))
	var rng_before: int = state.rng.state
	for a: int in A.values():
		EngineerCommand.action_status(state, e.id, a)
	EngineerCommand.repair_bounds(e, e)
	assert_eq(JSON.stringify(BattleSerializer.to_dict(state)), before)
	assert_eq(state.rng.state, rng_before)

func test_status_matches_validate_for_every_action_and_tile() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	state.board.set_kind(Vector2i(4, 3), Terrain.Kind.BRIDGE)
	state.board.set_kind(Vector2i(5, 4), Terrain.Kind.BRIDGE_DESTROYED)
	Mines.place(state, Vector2i(3, 4), 1)
	var hurt: Unit = state.add_unit(5, 0, Vector2i(4, 3), 0)
	hurt.hp -= 10
	for a: int in A.values():
		var tiles: Array = EngineerCommand.action_status(state, e.id, a)["tiles"]
		for d in Board.DIRS_4:
			var p: Vector2i = e.pos + d
			assert_eq(tiles.has(p), EngineerCommand.create(e.id, a, p).validate(state) == "", "action %d tile %s" % [a, p])

func test_repair_bounds_full_ap() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var t: Unit = state.add_unit(5, 0, Vector2i(4, 3), 0)
	t.hp = t.max_hp() - 400
	assert_eq(e.ap, 76)
	assert_eq(EngineerCommand.repair_bounds(e, t), Vector2i(20, 43))

func test_repair_bounds_after_one_field_step() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var t: Unit = state.add_unit(5, 0, Vector2i(4, 3), 0)
	t.hp = t.max_hp() - 400
	e.ap = 51
	assert_eq(EngineerCommand.repair_bounds(e, t), Vector2i(20, 30))

func test_repair_bounds_capped_by_missing_hp() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var t: Unit = state.add_unit(5, 0, Vector2i(4, 3), 0)
	t.hp = t.max_hp() - 12
	assert_eq(EngineerCommand.repair_bounds(e, t), Vector2i(12, 12))

func test_repair_bounds_bracket_actual_roll() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	var t: Unit = state.add_unit(5, 0, Vector2i(4, 3), 0)
	t.hp = t.max_hp() - 400
	var b: Vector2i = EngineerCommand.repair_bounds(e, t)
	var rng := RandomNumberGenerator.new()
	for s in 200:
		rng.seed = s
		var r: int = EngineerCommand.repair_amount(rng, e)
		assert_true(r >= b.x and r <= b.y, "seed %d: %d" % [s, r])

## Прихована міна ворога поруч із власним інженером: begin_turn розкриває її
## гравцеві (known_to), а LAY/CLEAR_MINE бачать її так само, як відому — жодної
## окремої поведінки для «нерозкритої».
func test_enemy_mine_next_to_engineer_is_known_after_begin_turn_and_statuses_match() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	state.add_unit(5, 1, Vector2i(9, 9), 0)
	Mines.place(state, Vector2i(4, 3), 1)
	state.begin_turn()
	var mine = Mines.mine_at(state, Vector2i(4, 3))
	assert_true(mine.known_to[0])
	var lay: Dictionary = EngineerCommand.action_status(state, e.id, A.LAY_MINE)
	var clear: Dictionary = EngineerCommand.action_status(state, e.id, A.CLEAR_MINE)
	# еталон: те саме, коли міна відома заздалегідь
	var s2: BattleState = BattleState.create(Board.create(10, 10, Terrain.GroundState.DRY), 2, 21)
	s2.active_player = 0
	var e2: Unit = s2.add_unit(11, 0, Vector2i(4, 4), 0)
	Mines.place(s2, Vector2i(4, 3), 1)
	Mines.mine_at(s2, Vector2i(4, 3)).known_to[0] = true
	assert_eq(lay, EngineerCommand.action_status(s2, e2.id, A.LAY_MINE))
	assert_eq(clear, EngineerCommand.action_status(s2, e2.id, A.CLEAR_MINE))
	assert_false(lay["tiles"].has(Vector2i(4, 3)))
	assert_true(clear["tiles"].has(Vector2i(4, 3)))

## Міну не ставлять туди, куди не в'їде жоден клас: там вона ніколи не вибухне.
func test_a_mine_cannot_be_laid_where_no_unit_can_enter() -> void:
	var e: Unit = _engineer(Vector2i(4, 4))
	for kind: int in [Terrain.Kind.WATER, Terrain.Kind.BRIDGE_DESTROYED, Terrain.Kind.MARSH]:
		state.board.set_kind(Vector2i(4, 3), kind)
		assert_eq(EngineerCommand.create(e.id, A.LAY_MINE, Vector2i(4, 3)).validate(state),
			"ERR_MINE_CANNOT_BE_LAID_HERE", "вид тайла %d" % kind)

func test_a_mine_can_be_laid_on_frozen_marsh() -> void:
	state = BattleState.create(Board.create(10, 10, Terrain.GroundState.FROZEN), 2, 21)
	state.board.set_kind(Vector2i(4, 3), Terrain.Kind.MARSH)
	var e: Unit = _engineer(Vector2i(4, 4))
	assert_eq(EngineerCommand.create(e.id, A.LAY_MINE, Vector2i(4, 3)).validate(state), "",
		"мерзле болото прохідне, тож міна там має сенс")

## Прогін іде в річку разом із міною на ньому: відремонтований міст не має
## повертати міну, про яку інженер, що його ремонтує, і не знає.
func test_demolishing_a_mined_bridge_takes_the_mine_along() -> void:
	_crossing()
	var e: Unit = _engineer(Vector2i(4, 4))
	Mines.place(state, Vector2i(4, 3), 1)
	Mines.place(state, Vector2i(4, 1), 0)
	var events: Array = EngineerCommand.create(e.id, A.DEMOLISH_BRIDGE, Vector2i(4, 3)).apply(state)
	assert_null(Mines.mine_at(state, Vector2i(4, 3)))
	assert_null(Mines.mine_at(state, Vector2i(4, 1)), "міна з дальньої клітинки переправи — теж у річці")
	assert_eq(_of(events, Events.MineCleared).size(), 2)

func test_a_mine_can_be_laid_on_a_bridge() -> void:
	state.board.set_kind(Vector2i(4, 3), Terrain.Kind.BRIDGE)
	var e: Unit = _engineer(Vector2i(4, 4))
	assert_eq(EngineerCommand.create(e.id, A.LAY_MINE, Vector2i(4, 3)).validate(state), "")

## Відмова верба не має нічого казати про те, чого гравець не бачить. validate() читає
## правду (unit_at(), mine_at()), тож тест порівнює її відповідь із відповіддю на
## дошці, з якої прибрано все, чого активний гравець не знає: невидимі чужі юніти й
## нерозкриті чужі міни. Збіг на кожному вербі й кожному сусідньому тайлі означає, що
## правда тут нічого не виказує: сусідній тайл лежить у ромбі огляду інженера, піхоту
## в будинку поруч знаходить сусідство, а міну поруч — пошук на початку ходу. Підрив
## дивиться на всю переправу, але відмовляє лише через своїх, а свої завжди відомі.
func test_no_engineer_verb_refusal_depends_on_what_the_player_cannot_see() -> void:
	var b: Board = Board.create(10, 10, Terrain.GroundState.DRY)
	b.set_kind(Vector2i(5, 4), Terrain.Kind.BUILDING)
	# Переправа (4,0)–(4,3): відмову в підриві вирішує вся вона, а не сусідній тайл.
	for y in 4:
		b.set_kind(Vector2i(4, y), Terrain.Kind.BRIDGE)
	for x in 10:
		if x != 4:
			b.set_kind(Vector2i(x, 3), Terrain.Kind.WATER)
	state = BattleState.create(b, 3, 21)
	var e: Unit = state.add_unit(11, 0, Vector2i(4, 4), 0)
	state.add_unit(5, 0, Vector2i(0, 9), 0)
	var p1_inf: Unit = state.add_unit(0, 1, Vector2i(7, 4), 0)   # далі від інженера, ніж його огляд
	var p1_eng: Unit = state.add_unit(11, 1, Vector2i(4, 7), 0)
	var p2_car: Unit = state.add_unit(2, 2, Vector2i(0, 4), 0)
	var p2_inf: Unit = state.add_unit(0, 2, Vector2i(4, 1), 0)   # за річкою, на мосту стане поруч
	# Ворог на дальньому кінці переправи, поза ромбом огляду інженера (0 + 4 > 3).
	var far_on_crossing: Unit = state.add_unit(0, 1, Vector2i(4, 0), 0)
	# Те, чого гравець 0 справді не бачить, просто за сусідніми тайлами: без цього
	# порівняння нижче звіряло б validate() саму з собою. Загін P2 у будинку на (6,5)
	# лежить у ромбі огляду інженера (2 + 1 = 3), але не поруч (d² = 5), тож не знайдений;
	# міна P2 на (7,5) — поза ромбом (3 + 1 = 4 > 3).
	b.set_kind(Vector2i(6, 5), Terrain.Kind.BUILDING)
	var hidden_inf: Unit = state.add_unit(0, 2, Vector2i(6, 5), 0)
	Mines.place(state, Vector2i(7, 5), 2)
	state.start()
	state.active_player = 1
	state.begin_turn()
	# Гравець 1 заводить піхоту в будинок поруч з інженером і ставить міну під бік.
	_do(MoveCommand.create(p1_inf.id, Vector2i(5, 4)))
	_do(MoveCommand.create(p1_eng.id, Vector2i(4, 6)))
	_do(EngineerCommand.create(p1_eng.id, A.LAY_MINE, Vector2i(4, 5)))
	state.pass_turn()
	# Гравець 2: техніка — впритул збоку, піхота — на міст.
	_do(MoveCommand.create(p2_car.id, Vector2i(3, 4)))
	_do(MoveCommand.create(p2_inf.id, Vector2i(4, 3)))
	state.pass_turn()
	assert_eq(state.active_player, 0)
	assert_false(state.can_see_unit(0, hidden_inf), "передумова: загін у будинку прихований")
	assert_false(state.can_see_unit(0, far_on_crossing), "передумова: ворог на переправі невидимий")
	assert_false(Mines.mine_at(state, Vector2i(7, 5)).known_to[0], "передумова: міна P2 невідома")
	for d in Board.DIRS_4:
		var p: Vector2i = e.pos + d
		var u: Unit = state.unit_at(p)
		assert_true(u != null or Mines.mine_at(state, p) != null, "передумова: на %s щось є" % p)
		if u != null:
			assert_true(state.can_see_unit(0, u), "юніт на %s видно" % p)
		if Mines.mine_at(state, p) != null:
			assert_true(Mines.mine_at(state, p).known_to[0], "міна на %s відома" % p)
		for action: int in A.values():
			var cmd: EngineerCommand = EngineerCommand.create(e.id, action, p)
			assert_eq(cmd.validate(state), _validate_blind(cmd, 0),
				"верб %d на %s відповідає однаково й без невидимого" % [action, p])

func _do(cmd: Command) -> void:
	assert_eq(cmd.validate(state), "", "передумова: %s" % cmd)
	cmd.apply(state)

func _validate_blind(cmd: EngineerCommand, player: int) -> String:
	var hidden_units: Array[Unit] = []
	for u in state.alive_units():
		if not state.can_see_unit(player, u):
			hidden_units.append(u)
	var hidden_mines: Array[Mines.Mine] = []
	for m in state.mines:
		if not m.known_to[player]:
			hidden_mines.append(m)
	# Порожні списки зробили б порівняння викликом самого себе.
	assert_gt(hidden_units.size(), 0, "є що ховати: юніти")
	assert_gt(hidden_mines.size(), 0, "є що ховати: міни")
	for u in hidden_units:
		state.units.erase(u.id)
	for m in hidden_mines:
		state.mines.erase(m)
	var r: String = cmd.validate(state)
	for u in hidden_units:
		state.units[u.id] = u
	state.mines.append_array(hidden_mines)
	return r
