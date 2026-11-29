extends GutTest
## Грубі рівні (LOD) моделей юнітів: на далекому зумі юніт — кілька десятків пікселів, і повна сітка
## там лише з'їдає бюджет трикутників кадру. Рівні — лише інший набір індексів у тому самому буфері
## вершин, тож маски коліс і траків (COLOR_0) і осі коліс (UV2) не міняються.

## Спрощення не зварює шви атласу й жорсткі ребра, не чіпає ходової, не з'їдає острівців і не перекидає
## трикутників через злам, тож рівень є не в кожної моделі: найгрубший рівень моделі — не більше 90 % її
## трикутників, а вся техніка разом (моделі без рівнів — повною сіткою) — не більше 95 %.
const COARSE_SHARE_MAX: float = 0.9
const VEHICLE_SHARE_MAX: float = 0.95
## Техніка й гармати, що мають рівні; решта техніки тримає повну сітку. Бійці мають рівні всі, крім цих.
const FIGURES_WITHOUT_LEVELS: Array[String] = ["res://assets/units/set2/rifle_soldier_crouch.glb"]
const VEHICLES_WITH_LEVELS: Array[String] = [
	"res://assets/units/heavy_tank.glb", "res://assets/units/howitzer_travel.glb",
	"res://assets/units/tank_destroyer.glb", "res://assets/units/set1/light_tank.glb", "res://assets/units/set1/troop_carrier.glb",
	"res://assets/units/set2/armoured_car.glb", "res://assets/units/set2/scout_car.glb", "res://assets/units/set2/tank_destroyer.glb",
]
## Ствол, станини й антени — крайні точки моделі: грубий рівень не вкорочує їх більше ніж на 8 см, менше
## за піксель від зуму 9,9, де рівні вмикаються.
const EXTENT_EPS: float = 0.01


func before_each() -> void:
	UnitSilhouettes.reset_models()


func after_each() -> void:
	UnitSilhouettes.lods_enabled = true
	UnitSilhouettes.reset_models()


## Кожен GLB юнітів кожного набору: техніка, похідні гармати, бійці, присід і тіла.
func _model_paths() -> Array[String]:
	var out: Array[String] = []
	for set_id in UnitSilhouettes.SET_COUNT:
		var dir := DirAccess.open(UnitSilhouettes.model_dir(set_id))
		for f: String in dir.get_files():
			if f.ends_with(".glb"):
				out.append(UnitSilhouettes.model_dir(set_id) + f)
	return out


func _lods(m: ArrayMesh) -> Dictionary:
	return m.get_meta(UnitSilhouettes.LOD_META, {})


func _tris(idx: PackedInt32Array) -> int:
	return idx.size() / 3


func _coarsest(m: ArrayMesh) -> PackedInt32Array:
	var lods: Dictionary = _lods(m)
	var keys: Array = lods.keys()
	keys.sort()
	return lods[keys.back()]


func _assert_valid_levels(m: ArrayMesh, label: String) -> void:
	var lods: Dictionary = _lods(m)
	var want_keys: Array = []
	for level: Vector2 in UnitSilhouettes.LOD_LEVELS:
		want_keys.append(level.y)
	var keys: Array = lods.keys()
	keys.sort()
	assert_eq(keys, want_keys, "%s: ключі рівнів — із таблиці" % label)
	var n: int = (m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var finer: int = _tris(m.surface_get_arrays(0)[Mesh.ARRAY_INDEX])
	for key: float in keys:
		var idx: PackedInt32Array = lods[key]
		assert_eq(idx.size() % 3, 0, "%s: рівень %s — цілі трикутники" % [label, key])
		assert_gt(idx.size(), 0, "%s: рівень %s не порожній" % [label, key])
		assert_true(_tris(idx) <= finer, "%s: рівень %s не важчий за попередній (%d > %d)" % [label, key, _tris(idx), finer])
		finer = _tris(idx)
		var lo: int = n
		var hi: int = -1
		for i: int in idx:
			lo = mini(lo, i)
			hi = maxi(hi, i)
		assert_true(lo >= 0 and hi < n, "%s: рівень %s у межах буфера вершин (%d..%d з %d)" % [label, key, lo, hi, n])
	_assert_surface_carries(m, lods, label)


## Мета лише записує рівні; малює те, що отримав рендер, тож рівні мусять бути й у самій поверхні.
func _assert_surface_carries(m: ArrayMesh, lods: Dictionary, label: String) -> void:
	var surface: Dictionary = RenderingServer.mesh_get_surface(m.get_rid(), 0)
	var got: Array = surface.get("lods", [])
	assert_eq(got.size(), lods.size(), "%s: рівнів у поверхні рендера" % label)
	if got.size() != lods.size():
		return
	var keys: Array = lods.keys()
	keys.sort()
	# Розмір індексу (2 чи 4 байти) — такий самий, як у повних індексів поверхні.
	var width: int = (surface["index_data"] as PackedByteArray).size() / int(surface["index_count"])
	for i in keys.size():
		var lod: Dictionary = got[i]
		assert_almost_eq(float(lod["edge_length"]), float(keys[i]), 0.00001, "%s: ключ рівня %d у поверхні" % [label, i])
		var data: PackedByteArray = lod["index_data"]
		var idx := PackedInt32Array()
		for k in range(0, data.size(), width):
			idx.append(data.decode_u16(k) if width == 2 else data.decode_u32(k))
		assert_eq(idx, lods[keys[i]] as PackedInt32Array, "%s: індекси рівня %d у поверхні" % [label, i])


## Кожен рівень злитої сітки складається з рівнів її копій, кожна у своєму відрізку буфера вершин: трикутник
## не перетинає межу копії, у копії стільки трикутників, скільки в рівні її моделі, і рамка рівня — рамка
## всієї сітки.
func _assert_copies(m: ArrayMesh, parts: Array, label: String) -> void:
	var lods: Dictionary = _lods(m)
	var v: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var full_box: AABB = _extent(v, m.surface_get_arrays(0)[Mesh.ARRAY_INDEX])
	var starts: Array[int] = [0]
	for part: ArrayMesh in parts:
		starts.append(starts.back() + (part.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	assert_eq(starts.back(), v.size(), "%s: копії заповнюють буфер" % label)
	for key: float in lods:
		var idx: PackedInt32Array = lods[key]
		var per_copy: Array[int] = []
		per_copy.resize(parts.size())
		per_copy.fill(0)
		var crossing: int = 0
		for t in range(0, idx.size(), 3):
			var copy: int = starts.bsearch(idx[t], false) - 1
			if idx[t + 1] < starts[copy] or idx[t + 1] >= starts[copy + 1] or idx[t + 2] < starts[copy] or idx[t + 2] >= starts[copy + 1]:
				crossing += 1
			per_copy[copy] += 1
		assert_eq(crossing, 0, "%s: рівень %s не зшиває копії" % [label, key])
		for c in parts.size():
			var own: Dictionary = _lods(parts[c] as ArrayMesh)
			# копія без рівнів іде на кожен рівень повною сіткою
			var want: PackedInt32Array = own[key] if own.has(key) else (parts[c] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_INDEX]
			assert_eq(per_copy[c], _tris(want), "%s: рівень %s копії %d" % [label, key, c])
		var box: AABB = _extent(v, idx)
		for axis in 3:
			assert_almost_eq(box.position[axis], full_box.position[axis], EXTENT_EPS, "%s: рівень %s, мінімум осі %d" % [label, key, axis])
			assert_almost_eq(box.end[axis], full_box.end[axis], EXTENT_EPS, "%s: рівень %s, максимум осі %d" % [label, key, axis])


## Знак нормалі грані з порядку обходу — як у коді рівнів.
func _flip(v: PackedVector3Array, nrm: PackedVector3Array, idx: PackedInt32Array) -> float:
	var facing: float = 0.0
	for t in range(0, idx.size(), 3):
		facing += (v[idx[t + 1]] - v[idx[t]]).cross(v[idx[t + 2]] - v[idx[t]]).dot(nrm[idx[t]] + nrm[idx[t + 1]] + nrm[idx[t + 2]])
	return 1.0 if facing >= 0.0 else -1.0


func _extent(v: PackedVector3Array, idx: PackedInt32Array) -> AABB:
	var box := AABB(v[idx[0]], Vector3.ZERO)
	for i: int in idx:
		box = box.expand(v[i])
	return box


func test_unit_models_carry_coarse_levels_with_the_full_extent() -> void:
	var paths: Array[String] = _model_paths()
	assert_gt(paths.size(), 50, "моделі трьох наборів на диску")
	var vehicle_full: int = 0
	var vehicle_coarse: int = 0
	for path: String in paths:
		var m: ArrayMesh = UnitSilhouettes._load_model(path)
		var a: Array = m.surface_get_arrays(0)
		var full: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var figure: bool = path.get_file().begins_with("rifle_soldier") or path.get_file().begins_with("assault_soldier")
		if (figure and path in FIGURES_WITHOUT_LEVELS) or (not figure and not path in VEHICLES_WITH_LEVELS):
			assert_true(_lods(m).is_empty(), "%s: без рівнів" % path)
			assert_eq(RenderingServer.mesh_get_surface(m.get_rid(), 0).get("lods", []).size(), 0, "%s: без рівнів і в поверхні" % path)
			if not figure:
				vehicle_full += _tris(full)
				vehicle_coarse += _tris(full)
			continue
		_assert_valid_levels(m, path)
		var coarse: PackedInt32Array = _coarsest(m)
		var nrm: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
		var flip: float = _flip(a[Mesh.ARRAY_VERTEX], nrm, full)
		var full_turn: float = UnitSilhouettes._worst_corner_turn(a[Mesh.ARRAY_VERTEX], nrm, full, flip, -1.0).x
		assert_true(_tris(coarse) <= int(_tris(full) * COARSE_SHARE_MAX), "%s: грубий рівень %d із %d трикутників" % [path, _tris(coarse), _tris(full)])
		if not figure:
			vehicle_full += _tris(full)
			vehicle_coarse += _tris(coarse)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var want: AABB = _extent(v, full)
		for key: float in _lods(m):
			var level: PackedInt32Array = _lods(m)[key]
			var got: AABB = _extent(v, level)
			for axis in 3:
				assert_almost_eq(got.position[axis], want.position[axis], EXTENT_EPS, "%s: рівень %s, мінімум осі %d" % [path, key, axis])
				assert_almost_eq(got.end[axis], want.end[axis], EXTENT_EPS, "%s: рівень %s, максимум осі %d" % [path, key, axis])
			# Трикутник, перекинутий через злам, світить подушкою: нормаль кута відходить від грані далі, ніж
			# будь-де в повній сітці. Таких на рівні — не більше за поріг коду.
			var spill: float = UnitSilhouettes._worst_corner_turn(v, nrm, level, flip, full_turn).y
			assert_true(spill <= UnitSilhouettes.LOD_SHADE_SPILL_AREA, "%s: рівень %s, трикутники через злам %.4f" % [path, key, spill])
	assert_true(vehicle_coarse <= int(vehicle_full * VEHICLE_SHARE_MAX), "техніка: грубі рівні %d із %d трикутників" % [vehicle_coarse, vehicle_full])


## Трикутник рівня не перетинає шва атласу: усі три кути — з одного острова повної сітки. Острови рахує тест
## сам, не кодом рівнів: вершини, з'єднані трикутниками, і копії з точно тією самою точкою, UV, класом маски
## (на траку — й UV2). Трикутник через шов тягнув би через себе текстуру між островами — бліда пляма на даху.
func test_level_triangles_stay_inside_one_atlas_island() -> void:
	var checked: int = 0
	for path: String in _model_paths():
		var m: ArrayMesh = UnitSilhouettes._load_model(path)
		var lods: Dictionary = _lods(m)
		if lods.is_empty():
			continue
		checked += 1
		var island: PackedInt32Array = _exact_islands(m.surface_get_arrays(0))
		for key: float in lods:
			var idx: PackedInt32Array = lods[key]
			var crossing: int = 0
			for t in range(0, idx.size(), 3):
				if island[idx[t]] != island[idx[t + 1]] or island[idx[t + 1]] != island[idx[t + 2]]:
					crossing += 1
			assert_eq(crossing, 0, "%s: рівень %s, трикутники через шов атласу" % [path, key])
	assert_eq(checked, VEHICLES_WITH_LEVELS.size() + 18 - FIGURES_WITHOUT_LEVELS.size(), "моделі з рівнями: техніка зі списку й бійці трьох наборів")


func _exact_islands(a: Array) -> PackedInt32Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var col: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var root := PackedInt32Array(range(v.size()))
	for t in range(0, idx.size(), 3):
		for j: int in [1, 2]:
			_join(root, idx[t], idx[t + j])
	var first: Dictionary = {}
	for i in v.size():
		var track: bool = col[i].g > 0.5
		var key: Array = [v[i], uv[i], uv2[i] if track else Vector2.ZERO, int(track) + 2 * int(col[i].b > 0.5)]
		if first.has(key):
			_join(root, first[key], i)
		else:
			first[key] = i
	for i in v.size():
		root[i] = _find(root, i)
	return root


func _join(root: PackedInt32Array, x: int, y: int) -> void:
	var a: int = _find(root, x)
	var b: int = _find(root, y)
	if a != b:
		root[b] = a


func _find(root: PackedInt32Array, x: int) -> int:
	while root[x] != x:
		root[x] = root[root[x]]
		x = root[x]
	return x


## Копії в одній точці з тією самою UV зварюються, коли нормалі розходяться до 30°, і лишаються окремими —
## жорстке ребро, — коли більше.
func test_weld_splits_copies_at_a_hard_edge() -> void:
	var up := Vector3.UP
	var n20 := Vector3(sin(deg_to_rad(20.0)), cos(deg_to_rad(20.0)), 0.0)
	var n40 := Vector3(sin(deg_to_rad(40.0)), cos(deg_to_rad(40.0)), 0.0)
	var a: Array = []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ONE])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([up, n20, n40, up])
	a[Mesh.ARRAY_COLOR] = PackedColorArray([Color.BLACK, Color.BLACK, Color.BLACK, Color.BLACK])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ONE])
	a[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var weld: Array = UnitSilhouettes._weld(a)
	assert_eq((weld[0] as PackedVector3Array).size(), 3, "20° — одна точка, 40° — друга, четверта вершина — третя")
	assert_eq(weld[2], PackedInt32Array([0, 0, 1, 2]))


## Кандидат, чий трикутник зшиває два острови, відкидається; трикутник у межах острова — ні.
func test_triangle_joining_two_islands_is_caught() -> void:
	var island := PackedInt32Array([0, 0, 0, 3])
	assert_false(UnitSilhouettes._crosses_islands(PackedInt32Array([0, 1, 2]), island))
	assert_true(UnitSilhouettes._crosses_islands(PackedInt32Array([0, 1, 2, 0, 1, 3]), island))


## Колеса й траки (маски B і G) — дрібна темна деталь, яку спрощення зводить у смугу першою: кожен рівень
## несе всі їхні трикутники повної сітки як є, ті самі вершини, і лише їх.
func test_running_gear_survives_every_level_unchanged() -> void:
	var checked: int = 0
	for path: String in _model_paths():
		var m: ArrayMesh = UnitSilhouettes._load_model(path)
		var lods: Dictionary = _lods(m)
		if lods.is_empty():
			continue
		var a: Array = m.surface_get_arrays(0)
		var col: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var gear: Dictionary = _gear_triangles(a[Mesh.ARRAY_INDEX], col)
		if gear.is_empty():
			continue
		checked += 1
		for key: float in lods:
			assert_eq(_gear_triangles(lods[key], col), gear, "%s: ходова рівня %s" % [path, key])
	assert_eq(checked, VEHICLES_WITH_LEVELS.size(), "моделі з ходовою й рівнями")


## Трикутники з маскою колеса чи траку, кожен як трійка вершин від найменшої (поворот кута не рахується).
func _gear_triangles(idx: PackedInt32Array, col: PackedColorArray) -> Dictionary:
	var out: Dictionary = {}
	for t in range(0, idx.size(), 3):
		var tri: Array[int] = [idx[t], idx[t + 1], idx[t + 2]]
		var masked: bool = false
		for i: int in tri:
			masked = masked or col[i].g > 0.5 or col[i].b > 0.5
		if not masked:
			continue
		var r: int = tri.find(tri.min())
		var key := Vector3i(tri[r], tri[(r + 1) % 3], tri[(r + 2) % 3])
		out[key] = int(out.get(key, 0)) + 1
	return out


func test_levels_leave_the_vertex_arrays_and_full_indices_untouched() -> void:
	var with_lods: Dictionary = {}
	for path: String in _model_paths():
		with_lods[path] = UnitSilhouettes._load_model(path).surface_get_arrays(0)
	UnitSilhouettes.lods_enabled = false
	for path: String in with_lods:
		var plain: ArrayMesh = UnitSilhouettes._load_model(path)
		assert_true(_lods(plain).is_empty(), "%s: без рівнів, коли їх вимкнено" % path)
		var a: Array = plain.surface_get_arrays(0)
		var b: Array = with_lods[path]
		for slot: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_INDEX]:
			assert_eq(b[slot], a[slot], "%s: масив %d той самий" % [path, slot])


## Злите відділення й розрахунок гармати — копії моделей бійців: кожен рівень злитої сітки — це рівно рівні
## її копій, зсунуті на їхнє місце в буфері. Порядок копій — як у `merged_mesh()` і `crew_mesh()`: з трубою,
## прості, у присіді.
func test_squad_and_crew_meshes_keep_the_levels_of_their_figures() -> void:
	for set_id in UnitSilhouettes.SET_COUNT:
		var plain: ArrayMesh = UnitSilhouettes.model_mesh(UnitSilhouettes.PLAIN_FIGURE, set_id)
		var tube: ArrayMesh = UnitSilhouettes.model_mesh(1, set_id)
		var crouch: ArrayMesh = UnitSilhouettes.crouch_mesh(set_id)
		for face: int in [0, 3]:
			var rifle: ArrayMesh = UnitSilhouettes.merged_mesh(0, 4, set_id, 0, 1, face)
			_assert_valid_levels(rifle, "стрілецьке, набір %d" % set_id)
			_assert_copies(rifle, [plain, plain, crouch, crouch], "стрілецьке: двоє стоять, двоє в присіді, набір %d" % set_id)
			var assault: ArrayMesh = UnitSilhouettes.merged_mesh(1, 4, set_id, 4, 2, face)
			_assert_valid_levels(assault, "штурмове, набір %d" % set_id)
			_assert_copies(assault, [tube, tube, tube, tube], "штурмове: усі четверо з трубою, набір %d" % set_id)
			var two: ArrayMesh = UnitSilhouettes.merged_mesh(1, 2, set_id, 1, 3, face)
			_assert_valid_levels(two, "штурмове з двома, набір %d" % set_id)
			_assert_copies(two, [tube, crouch], "штурмове: один із трубою, другий у присіді, набір %d" % set_id)
		for gun: int in [9, 10]:
			for travel: bool in [false, true]:
				var crew: ArrayMesh = UnitSilhouettes.crew_mesh(gun, set_id, travel)
				_assert_valid_levels(crew, "розрахунок %d, набір %d" % [gun, set_id])
				_assert_copies(crew, [plain, crouch], "розрахунок %d: стоячий і в присіді, набір %d" % [gun, set_id])


## Тіло вантажиться посеред ходу, коли падає перший боєць: рівні там були б ривком кадру, тож їх нема.
func test_fallen_bodies_load_without_levels() -> void:
	for set_id in UnitSilhouettes.SET_COUNT:
		for pose in UnitSilhouettes.body_pose_count(set_id):
			var body: ArrayMesh = UnitSilhouettes.body_mesh(set_id, pose)
			assert_not_null(body, "тіло набору %d, поза %d" % [set_id, pose])
			assert_true(_lods(body).is_empty(), "тіло набору %d, поза %d — без рівнів" % [set_id, pose])
			assert_eq(RenderingServer.mesh_get_surface(body.get_rid(), 0).get("lods", []).size(), 0, "тіло набору %d, поза %d — без рівнів у поверхні" % [set_id, pose])


## Рівень, що забирає понад половину площі острівця від порогу, відкидається; дрібний острівець і рівень, що
## лишає острівець цілим, проходять.
func test_level_that_eats_an_island_is_rejected() -> void:
	var side: float = sqrt(UnitSilhouettes.LOD_ISLAND_MIN_AREA * 2.0) * 1.5
	var points := PackedVector3Array([
		Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(1, 0, 1),  # великий острівець: квадрат 1 × 1
		Vector3(2, 0, 0), Vector3(2 + side, 0, 0), Vector3(2, 0, side),  # острівець трохи понад поріг
		Vector3(3, 0, 0), Vector3(3.001, 0, 0), Vector3(3, 0, 0.001),  # крихта під порогом
	])
	var island := PackedInt32Array([0, 0, 0, 0, 4, 4, 4, 7, 7, 7])
	var full := PackedInt32Array([0, 1, 2, 1, 3, 2, 4, 5, 6, 7, 8, 9])
	var areas: Dictionary = UnitSilhouettes._island_areas(points, full, island)
	assert_true(UnitSilhouettes._keeps_islands(points, full, island, areas), "повна сітка")
	assert_true(UnitSilhouettes._keeps_islands(points, PackedInt32Array([0, 1, 2, 1, 3, 2, 4, 5, 6]), island, areas), "без крихти")
	assert_false(UnitSilhouettes._keeps_islands(points, PackedInt32Array([0, 1, 2, 1, 3, 2, 7, 8, 9]), island, areas), "без острівця понад поріг")
	assert_true(UnitSilhouettes._keeps_islands(points, PackedInt32Array([0, 1, 2, 4, 5, 6]), island, areas), "рівно половина великого острівця ще проходить")
	assert_false(UnitSilhouettes._keeps_islands(points, PackedInt32Array([4, 5, 6, 7, 8, 9]), island, areas), "без великого острівця")


## Сітки тестів (і коробки без моделі) рівнів не мають: злиття бере їх повністю й рівнів не вигадує.
func test_meshes_without_levels_merge_without_levels() -> void:
	var man: ArrayMesh = preload("res://tests/fixtures/unit_model_fixture.gd").soldier()
	UnitSilhouettes.use_models({0: man})
	assert_true(_lods(UnitSilhouettes.merged_mesh(0, 4)).is_empty())
	assert_true(_lods(UnitSilhouettes.crew_mesh(9)).is_empty())
