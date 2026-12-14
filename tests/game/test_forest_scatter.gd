extends GutTest
## Правила розкидання лісу (`ForestScatter.plan`): відтворюваність, локальність проламу і
## частки осінніх крон. Бібліотека — розміри вузлів без самих мешів: план від мешів не залежить.

const LIB: Dictionary = {
	"Pine_A": {"h": 1.6, "half": 0.35}, "Pine_B": {"h": 1.7, "half": 0.35},
	"Spruce_A": {"h": 1.6, "half": 0.3}, "Spruce_B": {"h": 1.5, "half": 0.3},
	"Birch_A": {"h": 1.2, "half": 0.3}, "Oak_A": {"h": 1.3, "half": 0.4},
	"Shrub_Hazel": {"h": 0.45, "half": 0.25}, "Shrub_Thorn": {"h": 0.3, "half": 0.2},
	"Hedge_Spruce": {"h": 0.45, "half": 0.6}, "Hedge_Shrub": {"h": 0.45, "half": 0.6},
	"Log_A": {"h": 0.05, "half": 0.4}, "Log_B": {"h": 0.05, "half": 0.3}, "Litter_A": {"h": 0.02, "half": 0.6},
	"Hero_Oak": {"h": 1.5, "half": 1.0},
}


func _cells(w: int, h: int) -> Dictionary:
	var cells: Dictionary = {}
	for y in h:
		for x in w:
			cells[Vector2i(x, y)] = true
	return cells


func _plan(cells: Dictionary, broken: Dictionary, season: String, seed: int = 7) -> Array[Dictionary]:
	return ForestScatter.plan(cells, func(_p: Vector2) -> String: return "mixed", broken, season, seed, LIB)


## Запис як рядок: однакові дерева — однакові рядки, незалежно від порядку.
func _keys(plan: Array[Dictionary], skip_near: Vector2 = Vector2(INF, INF), radius: float = 0.0) -> Array[String]:
	var out: Array[String] = []
	for e: Dictionary in plan:
		if (e["pos"] as Vector2).distance_to(skip_near) <= radius:
			continue
		out.append("%s %s %s %s" % [e["node"], e["xf"], e["rgb"], e["turn"]])
	out.sort()
	return out


func test_same_input_same_forest() -> void:
	var cells := _cells(10, 8)
	var broken: Dictionary = {Vector2i(4, 4): true, Vector2i(4, 3): true}
	for season: String in ["late", "summer", "early"]:
		var a := _plan(cells, broken, season)
		assert_gt(a.size(), 100, "%s: ліс не порожній" % season)
		assert_eq(_keys(a), _keys(_plan(cells, broken, season)), "%s: той самий вхід — той самий ліс" % season)
	assert_ne(_keys(_plan(cells, broken, "summer", 7)), _keys(_plan(cells, broken, "summer", 8)), "інше зерно — інший ліс")


func test_break_changes_only_nearby_trees() -> void:
	# Проломи свої в кожного гравця: ліс далі від нового проламу мусить лишитись тим самим,
	# інакше різниця видала б, де пройшов ворог. Радіус — LANE_NEAR (крони біля просіки
	# вужчі) плюс найширша крона.
	var cells := _cells(14, 10)
	var base: Dictionary = {Vector2i(3, 5): true}
	var more: Dictionary = base.duplicate()
	var c := Vector2i(10, 4)
	more[c] = true
	var radius: float = ForestScatter.LANE_NEAR + 1.0
	for season: String in ["late", "summer", "early"]:
		var a := _keys(_plan(cells, base, season), Vector2(c), radius)
		var b := _keys(_plan(cells, more, season), Vector2(c), radius)
		assert_eq(a, b, "%s: пролам у %s змінив дерева далі %.1f тайла" % [season, c, radius])


func test_autumn_shares() -> void:
	var counts: Dictionary = {"orange": 0, "green": 0, "": 0}
	for e: Dictionary in _plan(_cells(24, 20), {}, "early"):
		var species: String = String(e["node"]).get_slice("_", 0)
		if species in ["Birch", "Oak"]:
			counts[e["turn"]] += 1
	var total: float = float(counts["orange"] + counts["green"] + counts[""])
	assert_gt(total, 200.0, "листяних досить для частки")
	assert_almost_eq(counts["orange"] / total, ForestScatter.TURN_ORANGE_SHARE, 0.1, "частка жовто-помаранчевих")
	assert_almost_eq(counts["green"] / total, ForestScatter.TURN_GREEN_SHARE, 0.1, "частка ще зелених")
	for e: Dictionary in _plan(_cells(6, 6), {}, "summer"):
		assert_eq(e["turn"], "", "влітку осені немає")


func test_fixed_trees_get_every_autumn_tone() -> void:
	# П'ять поодиноких дерев за частками 22 / 58 / 20 %: одне жовто-помаранчеве, три оливкові,
	# одне зелене.
	var fixed: Array = []
	for i in 5:
		fixed.append(["Hero_Oak", Vector2(30 + 3 * i, 2)])
	var counts: Dictionary = {"orange": 0, "green": 0, "": 0}
	for e: Dictionary in ForestScatter.plan(_cells(4, 4), func(_p: Vector2) -> String: return "mixed", {}, "early", 7, LIB, fixed):
		if e["node"] == "Hero_Oak":
			counts[e["turn"]] += 1
	assert_eq(counts, {"orange": 1, "green": 1, "": 3}, "частки осені серед поставлених вручну")


func test_species_follow_weights() -> void:
	# Пізня осінь: половина листяних (голих і з листям), половина хвої у верхньому ярусі (намет і крайовий ряд — дерева з
	# масштабом ≥ 0,85; підріст і крони біля просіки менші).
	var broad: int = 0
	var all: int = 0
	for e: Dictionary in _plan(_cells(24, 20), {}, "late"):
		var species: String = String(e["node"]).get_slice("_", 0)
		if species in ["Pine", "Spruce", "Birch", "Oak"] and (e["xf"] as Transform3D).basis.get_scale().y >= 0.85:
			all += 1
			if species in ["Birch", "Oak"]:
				broad += 1
	assert_gt(all, 300, "дерев досить для частки")
	assert_almost_eq(float(broad) / all, 0.5, 0.1, "частка листяних у верхньому ярусі пізньої осені")


func test_break_clears_only_its_own_cells() -> void:
	# Танк трощить лише свої клітинки: крона не нависає над проламом, а сусідні клітинки
	# обабіч просіки лишаються лісом. Окрема клітинка буває порожньою (ліс рідшає до просіки
	# поступово), тож з шести сусідніх дерева мусять стояти щонайменше в чотирьох.
	var cells := _cells(12, 9)
	var broken: Dictionary = {Vector2i(4, 4): true, Vector2i(5, 4): true, Vector2i(6, 4): true}
	for season: String in ["late", "summer", "early"]:
		for seed in [3, 7, 11]:
			var near: Dictionary = {}
			for x in range(4, 7):
				near[Vector2i(x, 3)] = 0
				near[Vector2i(x, 5)] = 0
			for e: Dictionary in _plan(cells, broken, season, seed):
				var node: String = e["node"]
				if e["ground"] or not node.get_slice("_", 0) in ["Pine", "Spruce", "Birch", "Oak", "Hero"]:
					continue
				var p: Vector2 = e["pos"]
				assert_true(ForestScatter.broken_distance(broken, p) >= float(e["r"]) - 1e-4,
						"%s/%d: крона %s у %s нависає над проламом" % [season, seed, node, p])
				var c := Vector2i(roundi(p.x), roundi(p.y))
				if near.has(c):
					near[c] += 1
			var wooded: int = near.values().filter(func(n: int) -> bool: return n > 0).size()
			assert_gte(wooded, 4, "%s/%d: клітинок з деревами обабіч просіки %s" % [season, seed, near])


## Дерева намету й узлісся (не кущі й не підріст): прапорець `tree` у записі плану.
func _trees(plan: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in plan:
		if e.get("tree", false):
			out.append(e)
	return out


func test_trees_keep_their_spacing() -> void:
	# Крони стоять окремими деревами, а не зливаються шарами: стовбури не ближче за відстань породи (хвойні
	# ширші), і пару розводить більша з двох. Проламаний ліс лише прибирає дерева, тож і з проломом так само.
	var cells := _cells(12, 10)
	for season: String in ["late", "summer", "early"]:
		for broken: Dictionary in [{}, {Vector2i(5, 5): true, Vector2i(6, 5): true}]:
			# Запасне дерево клітинки (fallback) стає там, де відстань уже нікого не пустила, і тримає її, як може.
			var trees := _trees(_plan(cells, broken, season)).filter(func(e: Dictionary) -> bool: return not e.get("fallback", false))
			assert_gt(trees.size(), 0, "%s: дерева є" % season)
			var bad: int = 0
			for i in trees.size():
				for j in range(i + 1, trees.size()):
					var a: Dictionary = trees[i]
					var b: Dictionary = trees[j]
					var need: float = maxf(ForestScatter.spacing_of(a["node"]), ForestScatter.spacing_of(b["node"]))
					if (a["pos"] as Vector2).distance_to(b["pos"]) < need - 1e-5:
						bad += 1
			assert_eq(bad, 0, "%s, проломів %d: пар дерев ближче за відстань породи" % [season, broken.size()])


func test_spacing_by_species() -> void:
	# Відстані з UE-референсу: листяні 4 м, хвойні 4,5 м (тайл — 8 м).
	assert_eq(ForestScatter.spacing_of("Birch_A"), 0.5)
	assert_eq(ForestScatter.spacing_of("Oak_R"), 0.5)
	assert_eq(ForestScatter.spacing_of("Spruce_B"), 0.5625)
	assert_eq(ForestScatter.spacing_of("Pine_A"), 0.5625)


func test_area_plan_matches_whole() -> void:
	# Перепланування ділянки (новий пролам) мусить дати рівно ту частину лісу, що й план цілого, інакше
	# на межі ділянки дерева мінялися б, і різниця видала б, де пройшов ворог. План ділянки ширший на клітинку,
	# як у ForestLayer._rebuild_board: точки з-за краю, що зсунулись у неї, — теж її.
	var cells := _cells(14, 10)
	var broken: Dictionary = {Vector2i(7, 5): true}
	var area := Rect2i(4, 2, 6, 5)
	var rr := Rect2(Vector2(area.position) - Vector2(0.5, 0.5), Vector2(area.size))
	for season: String in ["late", "summer", "early"]:
		var whole: Array[Dictionary] = []
		for e: Dictionary in _plan(cells, broken, season):
			if rr.has_point(e["pos"]):
				whole.append(e)
		var part: Array[Dictionary] = []
		for e: Dictionary in ForestScatter.plan(cells, func(_p: Vector2) -> String: return "mixed", broken, season, 7, LIB, [], area.grow(1)):
			if rr.has_point(e["pos"]):
				part.append(e)
		assert_eq(_keys(part), _keys(whole), "%s: план ділянки — та сама частина плану цілого" % season)


func test_late_broadleaf_mostly_keeps_leaves() -> void:
	# Пізня осінь у референсі: три чверті листяних крон ще з листям (`*_R`), решта голі — ліс не сірий.
	var lib: Dictionary = LIB.duplicate()
	lib["Birch_R"] = {"h": 1.15, "half": 0.15}
	lib["Oak_R"] = {"h": 1.2, "half": 0.22}
	var leafy: int = 0
	var broad: int = 0
	for e: Dictionary in ForestScatter.plan(_cells(24, 20), func(_p: Vector2) -> String: return "mixed", {}, "late", 7, lib):
		if e.get("tree", false) and String(e["node"]).get_slice("_", 0) in ["Birch", "Oak"]:
			broad += 1
			if String(e["node"]).ends_with("_R"):
				leafy += 1
	assert_gt(broad, 200, "листяних досить для частки")
	assert_almost_eq(float(leafy) / broad, ForestScatter.LATE_LEAFY, 0.06, "частка крон із листям")


func test_late_leafy_tints() -> void:
	# Крони з листям пізньої осені — трьома тонами цілими деревами (помаранчеві, вохристі, оливкові), хвойні — без.
	var lib: Dictionary = LIB.duplicate()
	lib["Birch_R"] = {"h": 1.15, "half": 0.15}
	lib["Oak_R"] = {"h": 1.2, "half": 0.22}
	var counts: Dictionary = {}
	var total: float = 0.0
	for e: Dictionary in ForestScatter.plan(_cells(24, 20), func(_p: Vector2) -> String: return "mixed", {}, "late", 7, lib):
		var node: String = e["node"]
		if node.get_slice("_", 0) in ForestScatter.CONIFERS:
			assert_eq(e["turn"], "", "хвоя без осіннього тону")
		elif node.ends_with("_R") and e.get("tree", false):
			counts[e["turn"]] = int(counts.get(e["turn"], 0)) + 1
			total += 1.0
	assert_gt(total, 150.0)
	for tone: String in ForestScatter.LATE_TINTS:
		assert_almost_eq(float(counts.get(tone, 0)) / total, float(ForestScatter.LATE_TINTS[tone]["share"]), 0.08, "частка тону %s" % tone)


func test_late_orange_crowns_are_few_and_dark() -> void:
	# Помаранчеві крони River — рідкі й темні, як іржаві в референсі UE: частка 0,4 і повний тон давали світлі
	# лососеві плями вдвічі частіше (теплих пікселів 9 % проти 4,6 %, медіана яскравості 54 проти 46). Тон — множник
	# тону дерева: розкид дерева (TREE_GAIN) знімається тим самим хешем позиції, лишається шум ±TONE_VAR.
	var orange: Dictionary = ForestScatter.LATE_TINTS["orange"]
	assert_lte(float(orange["share"]), 0.25, "помаранчевих — до чверті листяних")
	var lib: Dictionary = LIB.duplicate()
	lib["Birch_R"] = {"h": 1.15, "half": 0.15}
	lib["Oak_R"] = {"h": 1.2, "half": 0.22}
	var want: Color = ForestScatter.late_tint("orange")
	assert_lte(0.2126 * want.r + 0.7152 * want.g + 0.0722 * want.b, 0.9, "помаранчевий тон темніший за білий на 10 % і більше")
	var n: int = 0
	for e: Dictionary in ForestScatter.plan(_cells(24, 20), func(_p: Vector2) -> String: return "mixed", {}, "late", 7, lib):
		if e["turn"] != "orange":
			continue
		var p: Vector2 = e["pos"]
		var h: float = fposmod(sin(p.x * 12.9898 + p.y * 78.233) * 43758.5453, 1.0)
		var g: float = (e["rgb"] as Color).g / (1.0 + ForestScatter.TREE_GAIN * (2.0 * h - 1.0))
		assert_almost_eq(g, want.g, ForestScatter.TONE_VAR * want.g + 1e-4, "тон помаранчевої крони, G")
		n += 1
	assert_gt(n, 20)


func test_late_bare_trees_darker() -> void:
	# Голі берези пізньої осені — у LATE_BARE_CROWN від свого тону: світло-сірі голі гілки читались ряботинням, а
	# сірий множник на темній глибині крони давав на River z6 сіро-чорну, обвуглену крону замість темно-бурої.
	# Розкид дерева (TREE_GAIN, TREE_WARM) знімається тим самим хешем позиції; лишається лише великий шум ±TONE_VAR.
	var n: int = 0
	var bare: Color = ForestScatter.LATE_BARE_CROWN
	assert_gt(bare.r / bare.g, 1.3, "гола крона бура, а не сіра")
	for e: Dictionary in ForestScatter.plan(_cells(24, 20), func(_p: Vector2) -> String: return "mixed", {}, "late", 7, LIB):
		if e["node"] != "Birch_A" and e["node"] != "Birch_B":
			continue
		var p: Vector2 = e["pos"]
		var h: float = fposmod(sin(p.x * 12.9898 + p.y * 78.233) * 43758.5453, 1.0)
		var c: Color = e["rgb"]
		var g: float = c.g / (1.0 + ForestScatter.TREE_GAIN * (2.0 * h - 1.0))
		assert_almost_eq(g, bare.g, ForestScatter.TONE_VAR * bare.g + 1e-4, "тон голої берези")
		var warm: float = ForestScatter.TREE_WARM * (2.0 * fposmod(h * 7.31, 1.0) - 1.0)
		assert_almost_eq(c.r / c.g, (1.0 + warm) * bare.r / bare.g, 1e-5, "гола береза, R")
		assert_almost_eq(c.b / c.g, (1.0 - warm) * bare.b / bare.g, 1e-5, "гола береза, B")
		n += 1
	assert_gt(n, 20)


func test_late_floor_logs_darker() -> void:
	# Колоди на підлозі пізнього лісу — у LATE_LOG_TONE від свого тону: сірі колоди світились на темній підлозі.
	# Влітку колода лишається в своєму тоні (на сонці підлога світла). Розкид дерева знімається тим самим хешем.
	for season: String in ["late", "summer"]:
		var n: int = 0
		for e: Dictionary in ForestScatter.plan(_cells(24, 20), func(_p: Vector2) -> String: return "mixed", {}, season, 7, LIB):
			if not String(e["node"]).begins_with("Log_"):
				continue
			var p: Vector2 = e["pos"]
			var h: float = fposmod(sin(p.x * 12.9898 + p.y * 78.233) * 43758.5453, 1.0)
			var g: float = (e["rgb"] as Color).g / (1.0 + ForestScatter.TREE_GAIN * (2.0 * h - 1.0))
			var want: float = ForestScatter.LATE_LOG_TONE if season == "late" else 1.0
			assert_almost_eq(g, want, ForestScatter.TONE_VAR * want + 1e-4, "%s: тон колоди" % season)
			# Кора бура, а не сіра: нейтрально-сіра колода на темній підлозі читалась жердиною. Пізньої осені R і B
			# відходять від G рівно на LATE_LOG_WARM поверх теплоти дерева (TREE_WARM, той самий хеш).
			var warm: float = ForestScatter.TREE_WARM * (2.0 * fposmod(h * 7.31, 1.0) - 1.0)
			var lift := ForestScatter.LATE_LOG_WARM if season == "late" else Color.WHITE
			var c: Color = e["rgb"]
			assert_almost_eq(c.r / c.g, (1.0 + warm) * lift.r, 1e-5, "%s: колода, R" % season)
			assert_almost_eq(c.b / c.g, (1.0 - warm) * lift.b, 1e-5, "%s: колода, B" % season)
			n += 1
		assert_gt(n, 10, "%s: колоди на підлозі є" % season)


func test_every_standing_forest_cell_has_a_tree() -> void:
	# §8: кожна клітинка лісу читається лісом. Відстань між деревами й просіка разом могли лишити клітинку
	# без жодного дерева — тоді в ній стає запасне, менше, але не над просікою. Дві паралельні просіки
	# лишають між собою смугу в одну клітинку.
	var cells := _cells(14, 12)
	var lanes: Array[Dictionary] = [{}, {}, {}]
	for x in range(2, 12):
		lanes[1][Vector2i(x, 5)] = true
		lanes[2][Vector2i(x, 4)] = true
		lanes[2][Vector2i(x, 6)] = true
	for season: String in ["late", "summer", "early"]:
		for seed in [3, 7, 11, 19]:
			for broken: Dictionary in lanes:
				var crowned: Dictionary = {}
				for e: Dictionary in _plan(cells, broken, season, seed):
					if e.get("tree", false):
						var p: Vector2 = e["pos"]
						crowned[Vector2i(roundi(p.x), roundi(p.y))] = true
						assert_true(ForestScatter.broken_distance(broken, p) >= float(e["r"]) - 1e-4, "%s/%d: крона %s над просікою" % [season, seed, p])
				var empty: Array[Vector2i] = []
				for c: Vector2i in cells:
					if not broken.has(c) and not crowned.has(c):
						empty.append(c)
				assert_eq(empty, [] as Array[Vector2i], "%s/%d, просік %d: клітинки лісу без дерева" % [season, seed, broken.size()])
