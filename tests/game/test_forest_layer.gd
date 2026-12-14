extends GutTest
## Ліс на дошці бою (ForestLayer): стоїть лише на клітинках FOREST, той самий світ дає той
## самий ліс, а туман війни через ліс нічого не видає — ні проломи, яких глядач не бачив,
## ні юніти, яких йому не показано.


func _world() -> Board:
	# 12 × 10, ліс — прямокутник 2..9 × 2..7 і окрема клітинка 0,0.
	var b: Board = Board.create(12, 10, Terrain.GroundState.DRY)
	for y in range(2, 8):
		for x in range(2, 10):
			b.tiles[y * b.width + x] = Terrain.Kind.FOREST
	b.tiles[0] = Terrain.Kind.FOREST
	return b


func _layer(season: StringName = &"summer") -> ForestLayer:
	var f := ForestLayer.new()
	add_child_autofree(f)
	var b := _world()
	f.build(b, PackedByteArray(), 0, Vector2i(b.width, b.height), season, 7)
	return f


## Клітинка в глибині лісу, найближча до (5, 5), чий центр під деревом: без камери крону розчиняє лише стовбур
## ближче за FADE_MARGIN + UNIT_HALF, а дерева стоять із відстанню (ForestScatter.SPACING_*), не в кожній клітинці.
func _under_tree(f: ForestLayer) -> Vector2i:
	var best := Vector2i(5, 5)
	var best_d: float = INF
	for e: Dictionary in f.board_plan:
		var p: Vector2 = e["pos"]
		var c := Vector2i(roundi(p.x), roundi(p.y))
		# Лише дерево намету чи узлісся: кущ чи колода в клітинці не дають крони, що розчиняється.
		if e["ground"] or not e.get("tree", false) or p.distance_to(Vector2(c)) > ForestLayer.FADE_MARGIN + ForestLayer.UNIT_HALF - ForestLayer.FADE_SOFT:
			continue
		if c.x < 3 or c.x > 8 or c.y < 3 or c.y > 6:
			continue
		var d: float = Vector2(c).distance_to(Vector2(5, 5))
		if d < best_d:
			best_d = d
			best = c
	return best


func _keys(plan: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for e: Dictionary in plan:
		out.append("%s %s" % [e["node"], e["xf"]])
	out.sort()
	return out


func _fade_alphas(f: ForestLayer) -> Array[float]:
	var out: Array[float] = []
	for n: Node in f.get_children():
		if String(n.name).begins_with("Fade_") and n.has_meta("alphas"):
			for a: float in n.get_meta("alphas"):
				out.append(a)
	return out


func test_only_on_forest_cells() -> void:
	var b := _world()
	for season: StringName in [&"late", &"summer", &"early"]:
		var f := _layer(season)
		assert_gt(f.board_plan.size(), 50, "%s: ліс розставлено" % season)
		for e: Dictionary in f.board_plan:
			var p: Vector2 = e["pos"]
			var c := Vector2i(roundi(p.x), roundi(p.y))
			assert_eq(b.kind_at(c), Terrain.Kind.FOREST, "%s: %s стоїть на %s, а не в лісі" % [season, e["node"], c])


func test_same_world_same_forest() -> void:
	assert_eq(_keys(_layer().board_plan), _keys(_layer().board_plan), "той самий світ — той самий ліс")


func test_unseen_break_changes_nothing() -> void:
	# Глядач розвідав пролам на 3,3; ворог проламав ще 8,6, якої глядач не бачив. Ліс глядача —
	# рівно ліс із самим 3,3: будь-який слід 8,6 видав би, де пройшов ворог.
	var state := BattleState.create(_world(), 2, 1)
	state.broken_forest = {Vector2i(3, 3): true, Vector2i(8, 6): true}
	state.vision[0].reveal(Vector2i(3, 3))
	var known: Dictionary = state.known_broken_map(0)
	assert_eq(known.keys(), [Vector2i(3, 3)], "знає лише розвіданий пролам")
	var f := _layer()
	f.set_broken(known)
	var g := _layer()
	g.set_broken({Vector2i(3, 3): true})
	assert_eq(_keys(f.board_plan), _keys(g.board_plan), "ліс глядача — лише з розвіданим проламом")
	var truth := _layer()
	truth.set_broken(state.broken_forest)
	assert_ne(_keys(f.board_plan), _keys(truth.board_plan), "правда (з невидимим проламом) інша — інакше тест нічого б не ловив")
	var standing: bool = f.board_plan.any(func(e: Dictionary) -> bool:
		var p: Vector2 = e["pos"]
		return Vector2i(roundi(p.x), roundi(p.y)) == Vector2i(3, 3) and String(e["node"]).get_slice("_", 0) in ForestLayer.TREES)
	assert_false(standing, "у проламаній клітинці не лишається стоячих дерев")


func test_local_replan_equals_full_plan() -> void:
	# Новий пролам перепланує лише ділянку навколо себе — і дає той самий ліс, що й повне планування.
	var f := _layer(&"late")
	f.set_broken({Vector2i(4, 4): true})
	f.set_broken({Vector2i(4, 4): true, Vector2i(5, 4): true, Vector2i(8, 6): true})
	var local := _keys(f.board_plan)
	f._rebuild_board()
	assert_eq(local, _keys(f.board_plan), "план ділянки збігається з повним")


func test_fade_only_over_shown_units() -> void:
	for with_camera: bool in [false, true]:
		var f := _layer()
		if with_camera:
			# Камера гри: погляд згори під ~50°, з боку −x −z — розчинення за віссю погляду.
			var cam := Camera3D.new()
			add_child_autofree(cam)
			cam.look_at_from_position(Vector3(-4.0, 14.0, -4.0), Vector3(5.0, 0.0, 5.0))
			cam.make_current()
		var tag: String = "з камерою" if with_camera else "без камери"
		f.set_reveal_cells([])
		assert_eq(_fade_alphas(f).size(), 0, "%s: нікого не показано — жодна крона не розчиняється" % tag)
		var u := _under_tree(f)
		f.set_reveal_cells([u] as Array[Vector2i])
		assert_gt(_fade_alphas(f).size(), 0, "%s: над показаним юнітом крони розчиняються" % tag)
		# Далекі крони (далі 4 клітинок від юніта) лишаються цілими.
		for g: Dictionary in f._fadable:
			var list: Array = g["list"]
			var alpha: PackedFloat32Array = g["alpha"]
			for i in list.size():
				if (list[i]["pos"] as Vector2).distance_to(Vector2(u)) > 4.0:
					assert_eq(alpha[i], 1.0, "%s: далека крона %s лишається цілою" % [tag, (g["mmi"] as Node).name])
					break


func test_no_realtime_shadow_and_budget_forms() -> void:
	# §8: справжню тінь кидають лише юніти — тінь лісу запечена. Форми — лише з FORMS (по дві на
	# породу й бура пізньої осені): кожна — виклик малювання.
	var f := _layer(&"late")
	var forms: Dictionary = {}
	for n: Node in f.get_children():
		if n is GeometryInstance3D:
			assert_eq((n as GeometryInstance3D).cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s кидає тінь" % n.name)
	for e: Dictionary in f.board_plan:
		var species: String = String(e["node"]).get_slice("_", 0)
		if species in ForestLayer.TREES:
			if not forms.has(species):
				forms[species] = {}
			forms[species][e["node"]] = true
	for species: String in forms:
		for node: String in forms[species]:
			assert_true(node in ForestLayer.FORMS, "%s: форма не з бюджету бою" % node)
	assert_not_null(f.get_node_or_null("Forest_Shadow"), "запечена тінь лісу є")


func test_fade_reaches_every_foliage_group() -> void:
	# Над показаним юнітом напівпрозорим стає все листя від ~1,6 м, а не лише намет: крони (й
	# пожовклі осінні), смуги узлісся, кущі. Кожну групу перевіряємо юнітом на її першому досить
	# високому екземплярі: той зникає з головної групи й з'являється в злитій сітці розчинення з
	# альфою 30–40 %, з проходом глибини й проходом кольору з прозорістю.
	for season: StringName in [&"early", &"late"]:
		var f := _layer(season)
		var tested: int = 0
		for g: Dictionary in f._fadable:
			var list: Array = g["list"]
			# Екземпляр близько центру своєї клітинки: юніт стоїть у центрі, а без камери (погляд згори)
			# крона закриває його, лише стоячи над ним.
			var i: int = list.find_custom(func(it: Dictionary) -> bool:
				var q: Vector2 = it["pos"]
				return float(it["top"]) >= ForestLayer.FADE_MIN_TOP and q.distance_to(Vector2(roundi(q.x), roundi(q.y))) < 0.25)
			if i < 0:
				continue
			tested += 1
			var node: Node = g["mmi"]
			var p: Vector2 = list[i]["pos"]
			f.set_reveal_cells([Vector2i(roundi(p.x), roundi(p.y))] as Array[Vector2i])
			assert_almost_eq((g["alpha"] as PackedFloat32Array)[i], 0.0, 0.001, "%s/%s: у головній групі зник" % [season, node.name])
			var alphas := _fade_alphas(f)
			assert_false(alphas.is_empty(), "%s/%s: є сітка розчинення" % [season, node.name])
			if alphas.is_empty():
				continue
			# майже прозора: число стоячих бійців — це HP, і напівпрозоре листя робило б їх привидами
			assert_almost_eq(alphas.min(), ForestLayer.FADE_ALPHA, 0.001, "%s/%s: альфа над юнітом" % [season, node.name])
			for n: Node in f.get_children():
				if String(n.name).begins_with("Fade_"):
					var m := (n as GeometryInstance3D).material_override as ShaderMaterial
					if String(n.name).ends_with("_c"):
						assert_true(m.shader.code.contains("fade_far(VERTEX, VIEW_MATRIX)"), "%s: колір із прозорістю" % n.name)
						assert_eq(m.render_priority, PropLayer.FADE_DEPTH_PRIORITY + 1, "%s: колір після глибини" % n.name)
					else:
						assert_true(m.shader.code.contains("depth_draw_always"), "%s: спершу прохід глибини" % n.name)
						assert_null(m.next_pass, "%s: колір — окремим вузлом, не next_pass" % n.name)
		assert_gt(tested, 3, "%s: груп листя перевірено" % season)


## Камера гри на нахилі `pitch_deg` (той самий кут повороту, що й у IsoCameraRig), дивиться на `target`.
func _rig_camera(pitch_deg: float, target: Vector3) -> Camera3D:
	var cam := Camera3D.new()
	add_child_autofree(cam)
	var back: Vector3 = Basis(Vector3.UP, deg_to_rad(IsoCameraRig.YAW_DEGREES)) * Basis(Vector3.RIGHT, -deg_to_rad(pitch_deg)) * Vector3.BACK
	cam.look_at_from_position(target + back * 14.0, target)
	cam.make_current()
	return cam


## Чи закриває крона бійця в точці `o` (світ, XZ): промінь від ступень до голови до камери проходить крізь
## стовп крони. Незалежно від ForestLayer.covers_slots — дрібним кроком уздовж променя.
func _ray_hits(e: Dictionary, o: Vector2, dir: Vector2, slope: float) -> bool:
	var p: Vector2 = e["pos"]
	var r: float = float(e["r"])
	var top: float = float(e["top"])
	for k in 400:
		var sd: float = float(k) * 0.01
		var q: Vector2 = o + dir * sd
		if q.distance_to(p) >= r:
			continue
		# висоти променів бійця над цією точкою: від ступень до голови
		if ForestLayer.FIGURE_LOW + slope * sd <= top and ForestLayer.FIGURE_HIGH + slope * sd >= top * ForestLayer.CROWN_LOW:
			return true
	return false


## Скільки крон (з підростом) розчиняється над одним юнітом у тестовому лісі — стеля за сезоном і нахилом
## (38° і 55°): більше означало б, що розчиняється шмат лісу, а не те, що закриває бійців.
const FADE_CEILING: Dictionary = {&"summer": {38: 23, 55: 17}, &"late": {38: 32, 55: 28}}
## Те саме над трьома юнітами поряд (літо).
const FADE_CEILING_THREE: Dictionary = {38: 38, 55: 35}


## Для юнітів `units` на нахилі `pitch`: кожна крона, що закриває якесь місце бійця (сітка точок у межах
## місць), розчинена, і кожна розчинена закриває якесь (з запасом сітки на межі SLOT_SPREAD).
func _check_fade_matches_slot_rays(f: ForestLayer, units: Array[Vector2i], cam: Camera3D, tag: String) -> int:
	var back: Vector3 = cam.global_transform.basis.z
	var dir := Vector2(back.x, back.z).normalized()
	var slope: float = back.y / Vector2(back.x, back.z).length()
	var faded: int = 0
	for g: Dictionary in f._fadable:
		var list: Array = g["list"]
		var alpha: PackedFloat32Array = g["alpha"]
		for i in list.size():
			var e: Dictionary = list[i]
			if float(e["top"]) < ForestLayer.FADE_MIN_TOP:
				continue
			var in_slots: bool = false  # закриває справжнє місце бійця (до 0,16 від середини)
			var in_band: bool = false   # закриває квадрат ±SLOT_SPREAD, яким міряє шар
			for u in units:
				for gy in range(-4, 5):
					for gx in range(-4, 5):
						# квадрат у системі погляду: уздовж і поперек променя, як міряє шар
						var off: Vector2 = (dir * float(gx) + Vector2(-dir.y, dir.x) * float(gy)) * (ForestLayer.SLOT_SPREAD + 0.01) / 4.0
						if _ray_hits(e, Vector2(u) + off, dir, slope):
							in_band = true
							if off.length() <= 0.16:
								in_slots = true
			if alpha[i] < 1.0:
				faded += 1
				assert_true(in_band, "%s: розчинена крона %s нікого не закриває" % [tag, e["pos"]])
			else:
				assert_false(in_slots, "%s: крона %s закриває бійця, але не розчинена" % [tag, e["pos"]])
	return faded


## Над юнітом розчиняються рівно ті крони, що закривають бійців: на краю лісу й у ньому, на обох нахилах.
func test_fade_selects_exactly_the_crowns_over_the_slot_rays() -> void:
	for season: StringName in [&"summer", &"late"]:
		for pitch: float in [IsoCameraRig.PITCH_NEAR_DEG, IsoCameraRig.PITCH_FAR_DEG]:
			for u: Vector2i in [Vector2i(5, 5), Vector2i(10, 5), Vector2i(5, 8), Vector2i(1, 4)]:
				var f := _layer(season)
				var cam := _rig_camera(pitch, Vector3(u.x, 0.0, u.y))
				f.set_reveal_cells([u] as Array[Vector2i])
				var faded: int = _check_fade_matches_slot_rays(f, [u] as Array[Vector2i], cam, "%s %d° %s" % [season, pitch, u])
				# сторож від плями-«привида»: зафіксовані кількості для цього лісу (з підростом від 0,8 м)
				assert_between(faded, 0, int(FADE_CEILING[season][int(pitch)]), "%s %d° %s: розчинено крон" % [season, pitch, u])
				if u == Vector2i(5, 5):
					assert_gt(faded, 0, "у лісі над юнітом щось розчиняється")
				cam.free()


## Розчинені крони не нашаровуються, хай з якого атласу чи шару (ліс, садові дерева, окремі злиті сітки):
## спершу всі проходи глибини (найближча поверхня), потім усі проходи кольору — колір проходить лише там, де
## його поверхня найближча. Тож і пріоритети тих самих двох рівнів, що в рослин (PropLayer).
func test_faded_crowns_of_every_atlas_blend_only_the_nearest_surface() -> void:
	var f := _layer(&"summer")
	assert_gt(f._fade_mat.size(), 1, "передумова: кілька атласів")
	for atlas: Texture2D in f._fade_mat:
		var depth: ShaderMaterial = f._fade_mat[atlas]
		var color: ShaderMaterial = f._fade_color[atlas]
		assert_null(depth.next_pass, "колір — окремим вузлом: next_pass малюється одразу за своєю глибиною")
		assert_true(depth.shader.code.contains("depth_draw_always"), "прохід глибини пише глибину")
		assert_eq(depth.render_priority, PropLayer.FADE_DEPTH_PRIORITY, "глибина — на рівні рослин")
		assert_eq(color.render_priority, PropLayer.FADE_DEPTH_PRIORITY + 1, "колір — після всіх проходів глибини")
		assert_gt(depth.render_priority, BoardView.CONTOUR_PRIORITY, "контур зон — до розчиненої крони")


## На рельєфі крона на вищій землі сягає вище в погляд: та сама крона, що на рівній землі промінь бійця минає
## згори, на пагорбі перед юнітом його закриває.
func test_crown_on_higher_ground_covers_a_slot_it_would_miss_on_flat() -> void:
	var dir := Vector2(1, 1).normalized()
	var slope: float = 0.78
	var u := Vector2(4, 15)
	var p: Vector2 = u + dir * 1.4
	assert_false(ForestLayer.covers_slots(p, 0.5, 0.44, u, dir, slope), "передумова: на рівному промінь іде над кущем")
	assert_true(ForestLayer.covers_slots(p, 0.5, 0.44, u, dir, slope, 0.15), "кущ на 1,2 м вище — закриває")


## Розчинена крона прозора лише довкола юнітів під нею: матеріал кольору отримує їхні точки (клітинка на
## висоті середини фігури) — лише тих, над ким крону справді розчинено; юніт у полі точки не займає.
func test_fade_colour_gets_only_the_units_under_a_faded_crown() -> void:
	var f := _layer(&"summer")
	var u := _under_tree(f)
	f.set_reveal_cells([u, Vector2i(-40, -40)] as Array[Vector2i])
	assert_true(f._fading.has(u), "передумова: над %s крону розчинено" % u)
	assert_false(f._fading.has(Vector2i(-40, -40)), "далеко від лісу — нічого не розчинено")
	for m: ShaderMaterial in f._fade_color.values():
		assert_eq(m.get_shader_parameter("fade_count"), f._fading.size())
		var pts: PackedVector4Array = m.get_shader_parameter("fade_points")
		assert_eq(pts[0], Vector4(u.x, ForestLayer.FIGURE_MID_Y, u.y, 0.0), "середина фігури над клітинкою")
	f.set_reveal_cells([] as Array[Vector2i])
	for m: ShaderMaterial in f._fade_color.values():
		assert_eq(m.get_shader_parameter("fade_count"), 0)


## Наближення через DETAIL_ZOOM навіть на крок, менший за FADE_ZOOM_STEP, перераховує розчинення: підлісок,
## пропущений далі за DETAIL_ZOOM, мусить розчинитись над юнітом, щойно з'являється.
func test_crossing_detail_zoom_refades_even_on_a_small_step() -> void:
	var f := _layer(&"summer")
	var step: float = ForestLayer.FADE_ZOOM_STEP * 0.25
	f.set_zoom(ForestLayer.DETAIL_ZOOM + step)
	f.set_reveal_cells([Vector2i(5, 5)] as Array[Vector2i])
	assert_almost_eq(f._fade_zoom, ForestLayer.DETAIL_ZOOM + step, 1e-6, "передумова: розчинено на дальньому зумі")
	f.set_zoom(ForestLayer.DETAIL_ZOOM - step)
	assert_almost_eq(f._fade_zoom, ForestLayer.DETAIL_ZOOM - step, 1e-6, "перетин DETAIL_ZOOM — перерахунок")
	f.set_zoom(ForestLayer.DETAIL_ZOOM - step * 2.0)
	assert_almost_eq(f._fade_zoom, ForestLayer.DETAIL_ZOOM - step, 1e-6, "малий крок без перетину — без перерахунку")


## Юнітів під кронами більше, ніж точок у шейдері: розчинені крони гаснуть цілими до 35 % (fade_count −1),
## а не стають непрозорими над тим, хто не вліз у список.
func test_more_units_than_points_fade_whole_crowns_never_opaque() -> void:
	var f := _layer(&"summer")
	var cells: Array[Vector2i] = []
	for y in range(1, 11):
		for x in range(1, 11):
			cells.append(Vector2i(x, y))
	f.set_reveal_cells(cells)
	assert_gt(f._fading.size(), ForestLayer.FADE_POINTS, "передумова: під кронами більше юнітів, ніж точок")
	for m: ShaderMaterial in f._fade_color.values():
		assert_eq(m.get_shader_parameter("fade_count"), -1, "ціла крона, а не непрозора")
		assert_true(m.shader.code.contains("if (fade_count < 0)"), "шейдер знає про переповнення")


## Три юніти поряд — те саме для кожного.
func test_fade_over_adjacent_units_covers_every_slot() -> void:
	for pitch: float in [IsoCameraRig.PITCH_NEAR_DEG, IsoCameraRig.PITCH_FAR_DEG]:
		var f := _layer(&"summer")
		var units: Array[Vector2i] = [Vector2i(4, 5), Vector2i(5, 5), Vector2i(5, 6)]
		var cam := _rig_camera(pitch, Vector3(5.0, 0.0, 5.0))
		f.set_reveal_cells(units)
		var n3: int = _check_fade_matches_slot_rays(f, units, cam, "троє, %d°" % pitch)
		assert_between(n3, 1, int(FADE_CEILING_THREE[int(pitch)]), "троє, %d°: розчинено крон" % pitch)
		cam.free()


## Світ 18 × 14 із кільцем у 3 клітинки: дошка 12 × 8, ліс і на дошці, і в кільці.
func _ring_layer(season: StringName = &"summer") -> ForestLayer:
	var f := ForestLayer.new()
	add_child_autofree(f)
	var w: Board = Board.create(18, 14, Terrain.GroundState.DRY)
	for y in 14:
		for x in 18:
			if (x < 3 or y < 3 or x >= 15 or y >= 11) or (x in range(6, 12) and y in range(5, 9)):
				w.tiles[y * w.width + x] = Terrain.Kind.FOREST
	f.build(w, PackedByteArray(), 3, Vector2i(12, 8), season, 7)
	return f


func _drawn(f: ForestLayer) -> Array[Node]:
	var out: Array[Node] = []
	for n: Node in f.get_children():
		if n is GeometryInstance3D and not (String(n.name).begins_with("Fade_") or n.name == &"Forest_Shadow" or n.name == &"Forest_Soil_Lane"):
			out.append(n)
	return out


## Бюджет кадру (§8): ліс — один виклик малювання на атлас і шар (кільце з дошкою, підлісок), а не на
## кожну форму. Без цього тридцять з гаком MultiMesh з'їдали третину ліміту викликів.
func test_foliage_is_one_mesh_per_atlas_and_layer() -> void:
	for season: StringName in [&"early", &"late"]:
		var f := _ring_layer(season)
		var drawn := _drawn(f)
		assert_gt(f.board_plan.size(), 20, "%s: ліс на дошці" % season)
		for n: Node in drawn:
			assert_false(n is MultiMeshInstance3D, "%s: %s — MultiMesh на форму" % [season, n.name])
		# 2 атласи × (кільце, дошка, підлісок).
		assert_lte(drawn.size(), 6, "%s: %d вузлів листя" % [season, drawn.size()])
		assert_gt(f._ring_fadable.size(), 0, "%s: кільце в злитій сітці" % season)


## Звичайні крони малюються до розчинених копій (їхня глибина лягає поверх), а крони над юнітом
## замінено розчиненими копіями. Mobile кладе звичайні крони (поріг альфи з краєм alpha-to-coverage)
## у прозорий прохід, Compatibility такі крони вважає непрозорими: там крона кладе прозорість сама
## (відкидання за порогом і ALPHA 1), щоб `BATCH_PRIORITY` ставив її перед димом і наліпками на обох рендерерах.
func test_ordinary_crowns_draw_before_the_fade_copies_on_every_renderer() -> void:
	var mobile: String = ForestLayer.batch_code("mobile")
	var gl: String = ForestLayer.batch_code("gl_compatibility")
	assert_true(mobile.contains("ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge;"), "Mobile: поріг із краєм a2c, як був")
	assert_true(mobile.contains("render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform, alpha_to_coverage, ambient_light_disabled, shadows_disabled;"), "Mobile: режими")
	assert_false(mobile.contains("ALPHA = 1.0;"), "Mobile: без ручної прозорості")
	assert_false(gl.contains("ALPHA_SCISSOR_THRESHOLD"), "Compatibility: поріг альфи зробив би крону непрозорою")
	assert_true(gl.contains("if (t.a < cut) { discard; }\n\tALPHA = 1.0;"), "Compatibility: та сама вирізка, прозорий прохід")
	assert_true(gl.contains("render_mode cull_disabled, depth_draw_always, skip_vertex_transform;"), "Compatibility: прозора крона пише глибину, розсіяне світло й тіні рушія")
	# Злита крона — один меш на всю дошку, і за відстанню до його центру дим перед лісом сортувався б
	# під крони за ним: крона малюється одразу після запеченої тіні, раніше за дим і наліпки.
	assert_eq(ForestLayer.BATCH_PRIORITY, ForestLayer.FOREST_PRIORITY + 1, "одразу після запеченої тіні")
	assert_lt(ForestLayer.BATCH_PRIORITY, 0, "раніше за дим уламка (0)")
	var f := _ring_layer()
	var depth_priority: int = (f._fade_mat.values()[0] as ShaderMaterial).render_priority
	var drawn := _drawn(f)
	assert_gt(drawn.size(), 0)
	for n: Node in drawn:
		var mat := (n as GeometryInstance3D).material_override as ShaderMaterial
		assert_eq(mat.shader.code, ForestLayer.opaque_cut(ForestLayer.batch_code(RenderingServer.get_current_rendering_method())), "%s: шейдер свого рендерера" % n.name)
		assert_lt(mat.render_priority, depth_priority, "%s: до розчинених копій, їхня глибина лягає поверх" % n.name)
		assert_eq(mat.render_priority, ForestLayer.BATCH_PRIORITY, "%s: раніше за дим" % n.name)


## Розчинення працює і зі злитою сіткою: розчинений екземпляр гасне в таблиці даних батча (й
## вертає, коли юніт іде), а решта лишається.
func test_fade_hides_the_instance_inside_the_merged_mesh() -> void:
	var f := _ring_layer()
	var cam := Camera3D.new()
	add_child_autofree(cam)
	cam.look_at_from_position(Vector3(-4.0, 14.0, -4.0), Vector3(5.0, 0.0, 5.0))
	cam.make_current()
	for g: Dictionary in f._fadable:
		for i in (g["list"] as Array).size():
			assert_true((g["batch"] as FoliageBatch).is_alive(int(g["first"]) + i), "до розчинення всі цілі")
	var u := Vector2i(5, 3)
	f.set_reveal_cells([u] as Array[Vector2i])
	var gone: int = 0
	for g: Dictionary in f._fadable + f._ring_fadable:
		var alpha: PackedFloat32Array = g["alpha"]
		for i in alpha.size():
			var alive: bool = (g["batch"] as FoliageBatch).is_alive(int(g["first"]) + i)
			assert_eq(alive, alpha[i] >= 1.0, "таблиця батча збігається з альфою")
			if not alive:
				gone += 1
	assert_gt(gone, 0, "над юнітом щось розчинилось")
	f.set_reveal_cells([] as Array[Vector2i])
	for g: Dictionary in f._fadable + f._ring_fadable:
		for i in (g["list"] as Array).size():
			assert_true((g["batch"] as FoliageBatch).is_alive(int(g["first"]) + i), "юніт пішов — усе знову ціле")


## Контур зони й кільця дальності під кронами (BoardView.contour_edges, draw_circles): їх отримує кожна
## крона дошки й кільця, і після перебудови пролому теж; розчинена крона над юнітом лінії не малює — промінь
## крізь неї до землі проходить через юніта, і лінія лягла б на нього.
func test_contour_edges_reach_every_crown_but_not_the_fade() -> void:
	var f := _ring_layer()
	var tex := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))
	f.set_contour_edges(tex)
	var rings := PackedVector4Array([Vector4(5.0, 3.0, 3.0, 0.0)])
	f.set_contour_rings(rings, PackedColorArray([Color(0.25, 0.5, 0.75, 0.5)]))
	f.set_line_rect(Vector4(1.0, 2.0, 8.0, 9.0))
	# Юніти — до пролому: перебудовані пролом крони мусять отримати і їхні клітинки.
	f.set_reveal_cells([Vector2i(5, 3)] as Array[Vector2i])
	f.set_broken({Vector2i(7, 6): true})
	var drawn := _drawn(f)
	assert_gt(drawn.size(), 0)
	for n: Node in drawn:
		var mat := (n as GeometryInstance3D).material_override as ShaderMaterial
		assert_same(mat.get_shader_parameter("contour_edges"), tex, "%s: картка ребер" % n.name)
		assert_eq(mat.get_shader_parameter("contour_on"), true, "%s: лінія увімкнена" % n.name)
		assert_eq(mat.get_shader_parameter("ring_count"), 1, "%s: одне кільце" % n.name)
		assert_eq(mat.get_shader_parameter("overlay_layers"), 1 << (BoardView.OVERLAY_LAYER - 1), "%s: лише камера накладок, не зонд" % n.name)
		assert_eq(mat.get_shader_parameter("rings"), rings, "%s: центр і радіус кільця" % n.name)
		assert_eq(mat.get_shader_parameter("line_rect"), Vector4(1.0, 2.0, 8.0, 9.0), "%s: рамка ліній і після перебудови пролому" % n.name)
		# Лінію за юнітом юніт ховає: крона, чий промінь до землі йде крізь його клітинку, її не малює.
		assert_eq(mat.get_shader_parameter("units_on"), true, "%s: юніти під кронами" % n.name)
		var cells: Texture2D = mat.get_shader_parameter("unit_cells")
		assert_not_null(cells, "%s: картка клітинок юнітів" % n.name)
		if cells != null:
			var img: Image = cells.get_image()
			assert_eq(img.get_pixel(5, 3).r8, 255, "%s: клітинка юніта" % n.name)
			assert_eq(img.get_pixel(4, 3).r8, 0, "%s: сусідня порожня" % n.name)
		# Колір — той самий sRGB, що й у матеріалу кільця на землі: юніформа source_color, і кожен рендерер
		# переводить його так само, як ring_color кільця (лінійним Mobile темнів би, Compatibility — ні).
		assert_eq(mat.get_shader_parameter("ring_colors"), PackedColorArray([Color(0.25, 0.5, 0.75, 0.5)]), "%s: колір кільця" % n.name)
		# Стрічка контуру й сітка кільця над річкою лежать на воді, не на дні: крона шукає землю так само.
		assert_eq(mat.get_shader_parameter("water_level"), TerrainHeight.WATER_LEVEL, "%s: рівень води" % n.name)
	var fades: int = 0
	for n: Node in f.get_children():
		if String(n.name).begins_with("Fade_"):
			fades += 1
			# Глибина (`Fade_N`) і колір (`Fade_N_c`) — окремі вузли, кожен зі своїм матеріалом.
			var m := (n as GeometryInstance3D).material_override as ShaderMaterial
			assert_ne(m.get_shader_parameter("contour_on"), true, "%s: розчинена крона без лінії" % n.name)
			assert_ne(m.get_shader_parameter("ring_count"), 1, "%s: розчинена крона без кільця" % n.name)
	assert_gt(fades, 0, "є розчинена крона")

	f.set_contour_edges(null)
	for n: Node in _drawn(f):
		assert_eq(((n as GeometryInstance3D).material_override as ShaderMaterial).get_shader_parameter("contour_on"), false,
				"%s: без контуру крона лінію не шукає" % n.name)


## Розсіяне світло й тіні рушія на кроні — п'ята частина кадру телефона (ліс 8–12 мс). Кожен шейдер крони
## (злитий, розчинення кольору й глибини, обидва рендерери) вимикає їх і додає розсіяне світло сам, у fragment().
func test_every_crown_shader_skips_the_engine_ambient_and_shadows_and_adds_its_own() -> void:
	var f := _layer(&"summer")
	var codes: Dictionary = {"mobile": ForestLayer.batch_code("mobile")}
	for atlas: Texture2D in f._fade_mat:
		codes["depth"] = (f._fade_mat[atlas] as ShaderMaterial).shader.code
		codes["color"] = (f._fade_color[atlas] as ShaderMaterial).shader.code
	assert_eq(codes.size(), 3)
	for k: String in codes:
		var code: String = codes[k]
		assert_true(code.contains("ambient_light_disabled"), "%s: без розсіяного світла рушія" % k)
		assert_true(code.contains("shadows_disabled"), "%s: без тіней, що падають на крону" % k)
		assert_true(code.contains("global uniform vec3 foliage_ambient;"), "%s: розсіяне світло — глобальний uniform" % k)
		assert_true(code.contains("EMISSION += ALBEDO * foliage_ambient;"), "%s: розсіяне світло додано в fragment()" % k)


## Compatibility лишає рушієві розсіяне світло й тіні: сталий колір там не збігся з рушієм у кадрі (до 50 рівнів).
func test_compatibility_crowns_keep_the_engine_ambient_and_shadows() -> void:
	var gl: String = ForestLayer.batch_code("gl_compatibility")
	assert_false(gl.contains("ambient_light_disabled"))
	assert_false(gl.contains("shadows_disabled"))
	assert_false(gl.contains("EMISSION += ALBEDO * foliage_ambient;"), "інакше розсіяне світло вдвічі")
	var mobile_fade: String = ForestLayer.engine_light("render_mode a, ambient_light_disabled, shadows_disabled;\n\tEMISSION += ALBEDO * foliage_ambient;\n}", "mobile")
	assert_true(mobile_fade.contains("ambient_light_disabled"), "Mobile не чіпаємо")


func _crown_codes(f: ForestLayer) -> Array[String]:
	var out: Array[String] = [f._batch_shader.code]
	for atlas: Texture2D in f._fade_mat:
		out.append((f._fade_mat[atlas] as ShaderMaterial).shader.code)
		out.append((f._fade_color[atlas] as ShaderMaterial).shader.code)
	return out


## Дешеве світло крон іде за тим самим перемикачем, що й маска зонда (BoardView.apply_msaa): з MSAA крона, як
## і раніше, бере розсіяне світло й тіні рушія, без нього — своє, стале. Перемикання діє наживо.
func test_crown_light_follows_the_msaa_switch_on_every_shader() -> void:
	var f := _layer(&"summer")
	f.set_cheap_light(false)
	for code: String in _crown_codes(f):
		assert_false(code.contains("ambient_light_disabled"), "MSAA: розсіяне світло рушія")
		assert_false(code.contains("shadows_disabled"), "MSAA: тіні рушія")
		assert_false(code.contains("EMISSION += ALBEDO * foliage_ambient;"), "MSAA: без власного, інакше удвічі")
	f.set_cheap_light(true)
	for code: String in _crown_codes(f):
		assert_true(code.contains("ambient_light_disabled, shadows_disabled"), "без MSAA: дешеве світло")
		assert_true(code.contains("EMISSION += ALBEDO * foliage_ambient;"), "без MSAA: власне розсіяне світло")
	f.set_cheap_light(false)
	assert_false(f._batch_shader.code.contains("ambient_light_disabled"), "знову з MSAA")


const _A2C_LINE: String = "ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));"
const _CUT_LINE: String = "if (t.a < cut) { discard; }"


## Без MSAA (Mobile) злита крона без alpha-to-coverage: відсікання наприкінці fragment(), після блоку ліній, щоб
## контури й мітки над лісом не рвались. З MSAA — alpha-to-coverage, як було. Копії розчинення не міняються.
func test_batch_crown_drops_alpha_to_coverage_only_without_msaa() -> void:
	var f := _layer(&"summer")
	f.set_cheap_light(false)
	var fades_msaa: Array[String] = _crown_codes(f).slice(1)
	var msaa: String = f._batch_shader.code
	assert_true(msaa.contains(", alpha_to_coverage"), "MSAA: alpha-to-coverage")
	assert_true(msaa.contains(_A2C_LINE), "MSAA: поріг і край a2c")
	f.set_cheap_light(true)
	var code: String = f._batch_shader.code
	assert_false(code.contains(", alpha_to_coverage"), "без MSAA: режиму нема")
	assert_false(code.contains(_A2C_LINE), "без MSAA: альфа не пишеться, крона лишається в непрозорому проході")
	assert_eq(code.count(_CUT_LINE), 1, "одне відсікання")
	assert_true(code.rfind(_CUT_LINE) > code.find("EMISSION += ALBEDO * foliage_ambient;"), "відсікання — після блоку ліній")
	assert_true(code.find("}", code.rfind(_CUT_LINE)) > 0 and code.substr(code.rfind(_CUT_LINE) + _CUT_LINE.length(), 8).strip_edges().begins_with("}"), "відсікання — останній рядок fragment()")
	f.set_cheap_light(false)
	assert_eq(f._batch_shader.code, msaa, "знову з MSAA — той самий код")
	assert_eq(_crown_codes(f).slice(1), fades_msaa, "копії розчинення не міняються")


func test_crown_light_stays_with_the_engine_on_compatibility() -> void:
	var gl: String = ForestLayer.batch_code("gl_compatibility")
	assert_eq(ForestLayer.without_cheap_light(gl), gl, "уже без дешевого світла — без змін")


# Shader.code перекомпільовує шейдер навіть із тим самим кодом: повторний виклик з тим самим станом
# не має чіпати шейдери, бо apply_msaa приходить після будь-якої зміни графіки.
func test_same_light_state_leaves_the_shaders_alone() -> void:
	var layer := _layer(&"summer")
	layer.set_cheap_light(false)
	var changes: Array[int] = [0]
	var on_changed := func() -> void: changes[0] += 1
	for e: Array in layer._light_codes:
		(e[0] as Shader).changed.connect(on_changed)
	layer.set_cheap_light(false)
	assert_eq(changes[0], 0, "той самий стан — без перекомпіляції")
	layer.set_cheap_light(true)
	assert_eq(changes[0], 3, "інший стан міняє всі три шейдери")
	for e: Array in layer._light_codes:
		(e[0] as Shader).changed.disconnect(on_changed)


## Без MSAA звичайні крони лежать у глибині кадру, тож копія розчинення відрізняє корпус від листя маскою клітинок
## (`hull_at` у світовій точці глибини); з MSAA й у Compatibility текст шейдера — той самий, що був, без жодної добавки.
func test_fade_copy_tells_hulls_from_foliage_only_on_the_opaque_cut_path() -> void:
	var f := _ring_layer()
	var color_shader: Shader = (f._fade_color.values()[0] as ShaderMaterial).shader
	var code: String = ""
	for e: Array in f._light_codes:
		if e[0] == color_shader:
			code = e[1]
	assert_true(code.contains("float above_mark = above * mark_clear("), "передумова: код копії розчинення")
	var full: String = ForestLayer.opaque_cut(code)
	var engine: String = ForestLayer.without_cheap_light(code)
	assert_eq(engine, code.replace(", ambient_light_disabled, shadows_disabled", "").replace("\tEMISSION += ALBEDO * foliage_ambient;\n", ""), "з MSAA: лише світло рушія, жодної іншої різниці")
	assert_false(engine.contains("hull_at"), "з MSAA корпус — будь-що ближче за мітку")
	assert_true(full.contains("float above_mark = above * mark_hull_clear("), "без MSAA: корпус — над клітинкою маски")
	assert_true(full.contains("texelFetch(unit_cells, q, 0).g > 0.5"), "маска — канал G")


## Маска корпусів: юніти без мін, будівлі й уламки в G; R лишається тим, що було (юніти й міни розчиняють крони).
func test_hull_mask_excludes_mines_and_adds_solids() -> void:
	var f := _ring_layer()
	f.set_reveal_cells([Vector2i(1, 1), Vector2i(2, 2)] as Array[Vector2i], [Vector2i(2, 2)] as Array[Vector2i])
	f.set_solid_cells([Vector2i(3, 1)] as Array[Vector2i])
	var img: Image = f._unit_img
	assert_eq(img.get_pixelv(Vector2i(1, 1)), Color(1, 1, 0), "юніт: розчиняє й закриває")
	assert_eq(img.get_pixelv(Vector2i(2, 2)), Color(1, 0, 0), "міна: розчиняє, корпусу нема")
	assert_eq(img.get_pixelv(Vector2i(3, 1)), Color(0, 1, 0), "будівля чи уламок: лише закриває")


## Світло крони (BattleLook.foliage_floor, foliage_wrap) — на кожному матеріалі крони: дошки, кільця, розчинення.
## Злиті сітки пролом перебудовує з новими матеріалами, і вони мусять взяти те саме світло, а не типове шейдера.
func test_foliage_light_reaches_every_crown_and_survives_a_rebuild() -> void:
	var f := _ring_layer()
	f.set_foliage_light(0.25, 0.5, ForestLayer.BROADLEAF_CAP.x)
	f.set_broken({Vector2i(7, 6): true})
	# Юніт під кронами гаю: розчинені крони — окремі вузли з власними матеріалами (глибина й колір), і вони теж мусять
	# узяти світло карти.
	f.set_reveal_cells([Vector2i(5, 3), Vector2i(4, 4)] as Array[Vector2i])
	var mats: Array[ShaderMaterial] = []
	var faded: int = 0
	for n: Node in f.get_children():
		if n is GeometryInstance3D and n.name != &"Forest_Shadow" and n.name != &"Forest_Soil_Lane":
			var m := (n as GeometryInstance3D).material_override as ShaderMaterial
			if m != null and not mats.has(m):
				mats.append(m)
				faded += 1 if String(n.name).begins_with("Fade_") else 0
	assert_gt(faded, 1, "передумова: розчинені крони (глибина й колір) є серед матеріалів")
	assert_gt(mats.size(), 3)
	for m: ShaderMaterial in mats:
		assert_eq(m.get_shader_parameter("crown_floor"), 0.25, "%s: тінь крони" % m.resource_name)
		assert_eq(m.get_shader_parameter("wrap"), 0.5, "%s: огортання світлом" % m.resource_name)


## Листяна крона читається куполом: верхні пучки світліші (cap_gain від cap_lo до cap_hi місця пучка в кроні) на кожному
## матеріалі атласу листяних — злитих сітках і розчиненні; хвоя без шапки (її пучки сягають верху крони й так). Сила
## шапки — з вигляду карти (BattleLook.foliage_cap, set_foliage_light): вона доходить і до матеріалів, які пролом
## перебудовує пізніше, і до розчинених крон.
func test_broadleaf_crowns_have_a_lit_top() -> void:
	var f := _ring_layer(&"late")
	assert_almost_eq(f.foliage_cap, 0.45, 1e-6, "типова шапка — похмурої River")
	f.set_foliage_light(0.25, 0.5, 0.2)
	f.set_broken({Vector2i(7, 6): true})
	f.set_reveal_cells([Vector2i(5, 3), Vector2i(4, 4)] as Array[Vector2i])
	var broad: int = 0
	var conifer: int = 0
	var mats: Array = f._fade_mat.values() + f._fade_color.values()
	for n: Node in f.get_children():
		if n is GeometryInstance3D and (n as GeometryInstance3D).material_override is ShaderMaterial:
			mats.append((n as GeometryInstance3D).material_override)
	for m: ShaderMaterial in mats:
		var atlas: Texture2D = m.get_shader_parameter("albedo_tex")
		if atlas == null:
			continue
		if atlas.resource_path.contains("broadleaf"):
			broad += 1
			assert_almost_eq(float(m.get_shader_parameter("cap_gain")), 0.2, 1e-6, "листяна: шапка карти")
			assert_eq(m.get_shader_parameter("cap_lo"), ForestLayer.BROADLEAF_CAP.y)
			assert_eq(m.get_shader_parameter("cap_hi"), ForestLayer.BROADLEAF_CAP.z)
		else:
			conifer += 1
			assert_eq(m.get_shader_parameter("cap_gain"), 0.0, "хвоя без шапки")
	assert_gt(broad, 2, "передумова: матеріали листяних")
	assert_gt(conifer, 2, "передумова: матеріали хвої")


## Шапка листяної крони йде за власною висотою форми: у COLOR.g вершин картки — місце пучка в кроні (COLOR.r), поділене
## на найвище в цій формі. Без цього вікно шапки, спільне для атласу, світлило верх берези на ~45 %, а дуба (пучки до 0,5
## крони) — ледве на 12 %. Кора (вершини без UV2) не змінюється.
func test_crown_cap_height_is_relative_to_each_form() -> void:
	var f := _ring_layer(&"late")
	for name: String in ["Oak_A", "Birch_A", "Shrub_Hazel"]:
		var src: Array = (f._mesh[name] as Mesh).surface_get_arrays(0)
		var got: Array = ForestLayer.with_cap_height(src)
		var col: PackedColorArray = src[Mesh.ARRAY_COLOR]
		var uv2: PackedVector2Array = src[Mesh.ARRAY_TEX_UV2]
		var top: float = 0.0
		for i in col.size():
			if uv2[i] != Vector2.ZERO:
				top = maxf(top, clampf((col[i].r - 0.55) / 0.45, 0.0, 1.0))
		assert_gt(top, 0.0, "передумова: %s має картки" % name)
		var v: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
		var lo: float = INF
		var hi: float = -INF
		for i in col.size():
			if uv2[i] != Vector2.ZERO:
				lo = minf(lo, v[i].y + uv2[i].y * 0.7)
				hi = maxf(hi, v[i].y + uv2[i].y * 0.7)
		var out: PackedColorArray = got[Mesh.ARRAY_COLOR]
		for i in col.size():
			var want: Color = col[i]
			if uv2[i] != Vector2.ZERO:
				want.g = clampf((col[i].r - 0.55) / 0.45, 0.0, 1.0) / top
				want.b = (v[i].y + uv2[i].y * 0.7 - lo) / (hi - lo)
			assert_almost_eq(out[i].r, want.r, 1e-6, "%s: вершина %d, R" % [name, i])
			assert_almost_eq(out[i].g, want.g, 1e-6, "%s: вершина %d, G" % [name, i])
			assert_almost_eq(out[i].b, want.b, 1e-5, "%s: вершина %d, B — висота кута в кроні" % [name, i])
			assert_eq(out[i].a, want.a, "%s: вершина %d, A" % [name, i])
	var shader: String = (load("res://assets/props/forest/forest_crown.gdshader") as Shader).code
	assert_true(shader.contains("smoothstep(cap_lo, cap_hi, COLOR.g)"), "шапка читає відносну висоту")


## Крона читається об'ємом: небо крони (sky_floor → sky_top) іде за висотою кута картки в кроні (COLOR.b з
## `with_cap_height`), а не за нормаллю картки. Нормалі карток бібліотеки — лише ±Y з випадковим знаком: картка з −Y
## лягала темною поруч зі світлою сусідкою, і крона рябіла крапом. Тож і світло сонця бере нормаль угору, а не нормаль
## картки, а різниця між картками стиснута (card_contrast).
func test_crown_shade_follows_height_in_the_crown_not_the_card_normal() -> void:
	var code: String = (load("res://assets/props/forest/forest_crown.gdshader") as Shader).code
	var vert: String = code.substr(code.find("void vertex()"), code.find("void fragment()") - code.find("void vertex()"))
	assert_true(vert.contains("NORMAL = normalize((1.0 + card_up) * up_v + card_round * vec3(normalize(UV2), 0.0));"),
			"картка бере нормаль угору")
	assert_false(vert.contains("normalize(NORMAL + card_round"), "нормаль картки з бібліотеки не світить")
	assert_true(vert.contains("mix(sky_floor, sky_top, clamp(COLOR.b, 0.0, 1.0))"), "небо — за висотою в кроні")
	assert_true(vert.contains("pow(mix(1.0 - lobe_depth, 1.0, lobe) * occ_c, card_contrast)"), "різниця карток стиснута")
	for r: String in ["mobile", "gl_compatibility"]:
		assert_true(ForestLayer.batch_code(r).contains("mix(sky_floor, sky_top, clamp(COLOR.b, 0.0, 1.0))"), r)


## Дрібний малюнок листя в атласі — від темних до світлих листків у п'ять разів (p10–p90 яскравості): на різкому mip
## він рябів крапом, а розмитий mip гасив і сам малюнок. Тож яскравість картки стискається до медіани листя атласу
## (leaf_mid, leaf_contrast) — малюнок лишається, крап гасне. Медіана — з самого PNG атласу, лінійна, бо шейдер бере
## колір після source_color; кора (не картка) не стискається.
func test_leaf_brightness_is_compressed_toward_the_atlas_median() -> void:
	var code: String = (load("res://assets/props/forest/forest_crown.gdshader") as Shader).code
	assert_true(code.contains("t.rgb *= mix(1.0, mix(1.0, leaf_mid_tex / max(dot(t.rgb, vec3(0.2126, 0.7152, 0.0722)), 1e-3), (1.0 - leaf_contrast) * smoothstep(leaf_lo, leaf_hi, lod)), is_card);"),
			"стискання яскравості картки, лише здаля")
	# Mobile — лінійна медіана як є; Compatibility не переводить вибірку в лінійний простір, тож ціль там у sRGB.
	assert_true(code.contains("#else\n\tfloat leaf_mid_tex = leaf_mid;\n#endif"), "Mobile: ціль — лінійна leaf_mid")
	assert_true(code.contains("#if CURRENT_RENDERER == RENDERER_COMPATIBILITY\n") and code.contains("1.055 * pow(leaf_mid, 1.0 / 2.4) - 0.055"),
			"Compatibility: ціль — sRGB-кодування leaf_mid")
	# Зблизька (z6, mip ≈ 1,6) малюнок листя — деталь, а не крап: стискання вмикається від mip 1,6 до повного на 2,2 (z12).
	for u: String in ["leaf_contrast = 0.65;", "leaf_lo = 1.6;", "leaf_hi = 2.2;"]:
		assert_true(code.contains("uniform float " + u), u)
	for season: StringName in [&"late", &"early", &"summer"]:
		var f := _ring_layer(season)
		var checked: int = 0
		for n: Node in f.find_children("*", "GeometryInstance3D", true, false):
			var m := (n as GeometryInstance3D).material_override as ShaderMaterial
			if m == null or m.get_shader_parameter("albedo_tex") == null:
				continue
			var atlas: Texture2D = m.get_shader_parameter("albedo_tex")
			assert_almost_eq(float(m.get_shader_parameter("leaf_mid")), _atlas_median(atlas.resource_path), 0.003,
					"%s: %s" % [season, atlas.resource_path])
			checked += 1
		assert_gt(checked, 0, "%s: передумова — є матеріали крон" % season)


## Медіана лінійної яскравості непрозорих текселів PNG атласу.
func _atlas_median(path: String) -> float:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	img.convert(Image.FORMAT_RGBA8)
	var lum := PackedFloat32Array()
	var data: PackedByteArray = img.get_data()
	for i in range(0, data.size(), 4 * 7):
		if data[i + 3] > 127:
			var c := Color8(data[i], data[i + 1], data[i + 2]).srgb_to_linear()
			lum.append(0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b)
	lum.sort()
	return lum[lum.size() / 2]


## Висота кута в кроні нормована на форму: від найнижчого кута (0) до найвищого (1), тож небо крони (sky_floor →
## sky_top) однаково охоплює і низький дуб, і високу березу.
func test_corner_height_spans_each_form() -> void:
	var f := _ring_layer(&"late")
	for name: String in ["Oak_R", "Birch_R", "Pine_A"]:
		var src: Array = (f._mesh[name] as Mesh).surface_get_arrays(0)
		var col: PackedColorArray = ForestLayer.with_cap_height(src)[Mesh.ARRAY_COLOR]
		var uv2: PackedVector2Array = src[Mesh.ARRAY_TEX_UV2]
		var lo: float = INF
		var hi: float = -INF
		for i in col.size():
			if uv2[i] != Vector2.ZERO:
				lo = minf(lo, col[i].b)
				hi = maxf(hi, col[i].b)
		assert_almost_eq(lo, 0.0, 1e-6, "%s: найнижчий кут — 0" % name)
		assert_almost_eq(hi, 1.0, 1e-6, "%s: найвищий кут — 1" % name)


## Мереживо гілок (bare_lod_shift) — властивість сітки, яку малюють, а не дерева з плану: проксі кільця пізньої осені
## малює й листяне `*_R` голою `*_A_Shadow`, тож і прапорець — голий. Кущ живоплоту (`Hedge_Shrub`) — ті самі голі гілки,
## що й кущ підліску. Затінення землі (`_is_bare`) — окрема класифікація і від цього не змінюється.
func test_lace_flag_follows_the_drawn_mesh() -> void:
	assert_true(ForestLayer.draws_lace("Birch_A_Shadow", &"late"), "проксі берези — голе")
	assert_true(ForestLayer.draws_lace("Oak_B", &"late"), "голий дуб")
	assert_true(ForestLayer.draws_lace("Hedge_Shrub", &"late"), "кущ живоплоту — голі гілки")
	assert_true(ForestLayer.draws_lace("Shrub_Hazel", &"late"), "кущ підліску")
	assert_false(ForestLayer.draws_lace("Birch_R", &"late"), "листяна береза")
	assert_false(ForestLayer.draws_lace("Hedge_Spruce", &"late"), "хвойний живопліт")
	assert_false(ForestLayer.draws_lace("Pine_A_Shadow", &"late"), "хвоя")
	assert_false(ForestLayer.draws_lace("Hedge_Shrub", &"summer"), "улітку кущ у листі")
	var f := _ring_layer(&"late")
	var leafy_on_bare: int = 0
	for g: Dictionary in f._ring_fadable + f._fadable:
		var drawn: String = ""
		for name: String in f._mesh:
			if f._mesh[name] == g["mesh"]:
				drawn = name
		for it: Dictionary in g["list"]:
			assert_eq(float(it["lace"]), 1.0 if ForestLayer.draws_lace(drawn, &"late") else 0.0, "%s малюється як %s" % [it.get("node", "?"), drawn])
			if String(it.get("node", "")).ends_with("_R") and drawn.ends_with("_A_Shadow"):
				leafy_on_bare += 1
	assert_gt(leafy_on_bare, 0, "передумова: листяну крону кільце малює голим проксі")
	assert_false(f._is_bare("Hedge_Shrub"), "затінення землі під живоплотом — як було")


## Стенд розсадки (tools/forest_scatter_preview.gd) — той самий шейдер крони, і альфа custom data там — прапорець голої
## крони, а не «ціле дерево»: з 1 у кожного дерева листяні крони стенда бралися б у рампу mip пізніше, ніж у бою.
func test_scatter_preview_flags_lace_like_the_battle() -> void:
	var code: String = (load("res://tools/forest_scatter_preview.gd") as GDScript).source_code
	assert_false(code.contains("Color(c.r, c.g, c.b, 1.0)"), "альфа custom data — не стала 1")
	assert_true(code.contains("ForestLayer.draws_lace("), "прапорець — тим самим правилом, що в бою")


## Атлас крони читається одним texture() на фрагмент (ліс — найдорожчий за фрагментами шар кадру на телефоні), а
## зміщення mip цієї вибірки росте з рівнем mip: зблизька −0,5, здаля +1. Із −0,5 і здаля дрібний малюнок пучка рябів
## крапом. Числа точні: зсунута межа розмиває крони z6 або повертає крап на z12.
func test_crown_samples_the_atlas_once_with_a_bias_rising_with_distance() -> void:
	var code: String = (load("res://assets/props/forest/forest_crown.gdshader") as Shader).code
	for u: String in ["near_bias = -0.5;", "far_bias = 0.5;", "bias_lo = 2.0;", "bias_hi = 3.0;"]:
		assert_true(code.contains("uniform float " + u), u)
	# Кожен код, який збирає шар: злиті крони обох рендерерів, дешеве світло й світло рушія, колір і глибина розчинення.
	var f := _ring_layer(&"late")
	var codes: Dictionary = {"файл": code, "batch mobile": ForestLayer.batch_code("mobile"),
			"batch compatibility": ForestLayer.batch_code("gl_compatibility")}
	for k in f._light_codes.size():
		var c: String = f._light_codes[k][1]
		codes["шар %d, дешеве світло" % k] = ForestLayer.opaque_cut(c)
		codes["шар %d, світло рушія" % k] = ForestLayer.without_cheap_light(c)
	for name: String in codes:
		assert_eq(_fetch_problems(codes[name]), [] as Array[String], name)
	# Перевірка сама ловить те, від чого береже: рівень mip без похідних, вибірку в допоміжній функції, другу вибірку.
	var lod_line: String = "float lod = max(0.5 * log2(max(dot(dFdx(texel), dFdx(texel)), dot(dFdy(texel), dFdy(texel)))), 0.0);"
	assert_ne(_fetch_problems(code.replace(lod_line, "float lod = 0.0;")), [] as Array[String], "мутант: lod = 0")
	assert_ne(_fetch_problems(code.replace(lod_line, "")), [] as Array[String], "мутант: lod не оголошено")
	assert_ne(_fetch_problems(code.replace("void vertex() {", "vec4 peek(vec2 uv) { return texture(albedo_tex, uv); }\n\nvoid vertex() {")),
			[] as Array[String], "мутант: вибірка в допоміжній функції")
	assert_ne(_fetch_problems(code.replace("ROUGHNESS = 1.0;", "ROUGHNESS = textureLod(albedo_tex, UV, 4.0).a;")),
			[] as Array[String], "мутант: друга вибірка")
	assert_ne(_fetch_problems(code.replace("ROUGHNESS = 1.0;", "ROUGHNESS = texture( albedo_tex, UV ).a;")),
			[] as Array[String], "мутант: друга вибірка з пробілами")
	assert_ne(_fetch_problems(code.replace("ROUGHNESS = 1.0;", "ROUGHNESS = textureOffset(albedo_tex, UV, ivec2(1, 0)).a;")),
			[] as Array[String], "мутант: друга вибірка textureOffset")
	assert_ne(_fetch_problems(code.replace("vec2 texel = UV", "if (COLOR.a < 0.5) { discard; }\n\tvec2 texel = UV")),
			[] as Array[String], "мутант: ранній discard")


## Чому код крони порушує правило «одна вибірка атласу, зміщення mip від рівня з похідних, рівень — до вибірки».
func _fetch_problems(code: String) -> Array[String]:
	const FETCH: String = "vec4 t = texture(albedo_tex, UV, mix(near_bias, far_bias, smoothstep(bias_lo, bias_hi, lod - lace)));"
	const LOD: String = "float lod = max(0.5 * log2(max(dot(dFdx(texel), dFdx(texel)), dot(dFdy(texel), dFdy(texel)))), 0.0);"
	var out: Array[String] = []
	# Будь-яка вибірка атласу, хоч з пробілами чи в формі textureLod/Offset/Grad/Gather/Proj/texelFetch; textureSize і
	# textureQueryLod пікселя не читають, тож не рахуються.
	var fetch_re := RegEx.new()
	fetch_re.compile("\\b(?:texture(?!Size|QueryLod|QueryLevels)\\w*|texelFetch)\\s*\\(\\s*albedo_tex\\b")
	var fetches: int = fetch_re.search_all(code).size()
	if fetches != 1:
		out.append("вибірок атласу: %d" % fetches)
	# Раннього discard до вибірки нема: відкидання до неї не заощадило б вибірку, а лише змінило б, що вона читає.
	var discard_re := RegEx.new()
	discard_re.compile("\\bdiscard\\s*;")
	var first: RegExMatch = discard_re.search(code)
	var first_discard: int = first.get_start() if first != null else -1
	if first_discard >= 0 and code.find(FETCH) >= 0 and first_discard < code.find(FETCH):
		out.append("discard до вибірки")
	if code.count(FETCH) != 1:
		out.append("вибірка не та")
	if code.count(LOD) != 1:
		out.append("рівень mip не з похідних")
	elif code.find(LOD) > code.find(FETCH):
		out.append("рівень mip після вибірки")
	var frag: int = code.find("void fragment()")
	if frag < 0 or code.find(FETCH) < frag or code.find(FETCH) > code.find("void light()"):
		out.append("вибірка не у fragment()")
	return out
