extends GutTest
## Грубі рівні (LOD) моделей юнітів: на далекому зумі юніт — кілька десятків пікселів, і повна сітка
## там лише з'їдає бюджет трикутників кадру. Рівні — лише інший набір індексів у тому самому буфері
## вершин, тож маски коліс і траків (COLOR_0) і осі коліс (UV2) не міняються.

## Найгрубший рівень кожної моделі — щонайменше вдвічі легший за повну сітку. Глибше спрощення, що вкоротило б
## ствол чи антену, відкидається, тож окремі моделі лишаються на половині.
const COARSE_SHARE_MAX: float = 0.55
## А вся техніка разом — на чверті з невеликим запасом: стволи, що лишаються повними, додають кілька відсотків.
const VEHICLE_SHARE_MAX: float = 0.35
## Ствол, станини й антени — крайні точки моделі: грубий рівень не вкорочує їх більше ніж на 8 см, менше
## за піксель там, де він уже діє (зум 12).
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
	assert_eq(lods.size(), UnitSilhouettes.LOD_LEVELS.size(), "%s: рівнів стільки, скільки в таблиці" % label)
	var n: int = (m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	for key: float in lods:
		var idx: PackedInt32Array = lods[key]
		assert_eq(idx.size() % 3, 0, "%s: рівень %s — цілі трикутники" % [label, key])
		assert_gt(idx.size(), 0, "%s: рівень %s не порожній" % [label, key])
		var lo: int = n
		var hi: int = -1
		for i: int in idx:
			lo = mini(lo, i)
			hi = maxi(hi, i)
		assert_true(lo >= 0 and hi < n, "%s: рівень %s у межах буфера вершин (%d..%d з %d)" % [label, key, lo, hi, n])


func _extent(v: PackedVector3Array, idx: PackedInt32Array) -> AABB:
	var box := AABB(v[idx[0]], Vector3.ZERO)
	for i: int in idx:
		box = box.expand(v[i])
	return box


func test_every_unit_model_carries_a_coarse_level_with_the_full_extent() -> void:
	var paths: Array[String] = _model_paths()
	assert_gt(paths.size(), 50, "моделі трьох наборів на диску")
	var vehicle_full: int = 0
	var vehicle_coarse: int = 0
	for path: String in paths:
		var m: ArrayMesh = UnitSilhouettes._load_model(path)
		_assert_valid_levels(m, path)
		var a: Array = m.surface_get_arrays(0)
		var full: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var coarse: PackedInt32Array = _coarsest(m)
		assert_true(_tris(coarse) <= int(_tris(full) * COARSE_SHARE_MAX), "%s: грубий рівень %d із %d трикутників" % [path, _tris(coarse), _tris(full)])
		if not path.get_file().begins_with("rifle_soldier") and not path.get_file().begins_with("assault_soldier"):
			vehicle_full += _tris(full)
			vehicle_coarse += _tris(coarse)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var want: AABB = _extent(v, full)
		var got: AABB = _extent(v, coarse)
		for axis in 3:
			assert_almost_eq(got.position[axis], want.position[axis], EXTENT_EPS, "%s: мінімум осі %d" % [path, axis])
			assert_almost_eq(got.end[axis], want.end[axis], EXTENT_EPS, "%s: максимум осі %d" % [path, axis])
	assert_true(vehicle_coarse <= int(vehicle_full * VEHICLE_SHARE_MAX), "техніка: грубі рівні %d із %d трикутників" % [vehicle_coarse, vehicle_full])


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


## Злите відділення й розрахунок гармати — копії моделей бійців: грубий рівень злитої сітки — це рівно
## грубі рівні її копій, зсунуті на їхнє місце в буфері.
func test_squad_and_crew_meshes_keep_the_levels_of_their_figures() -> void:
	for set_id in UnitSilhouettes.SET_COUNT:
		var plain: ArrayMesh = UnitSilhouettes.model_mesh(UnitSilhouettes.PLAIN_FIGURE, set_id)
		var tube: ArrayMesh = UnitSilhouettes.model_mesh(1, set_id)
		var crouch: ArrayMesh = UnitSilhouettes.crouch_mesh(set_id)
		var p: int = _tris(_coarsest(plain))
		var t: int = _tris(_coarsest(tube))
		var c: int = _tris(_coarsest(crouch))
		for face in [0, 3]:
			var rifle: ArrayMesh = UnitSilhouettes.merged_mesh(0, 4, set_id, 0, 1, face)
			_assert_valid_levels(rifle, "стрілецьке, набір %d" % set_id)
			assert_eq(_tris(_coarsest(rifle)), 2 * p + 2 * c, "стрілецьке: двоє стоять, двоє в присіді")
			var assault: ArrayMesh = UnitSilhouettes.merged_mesh(1, 4, set_id, 4, 2, face)
			_assert_valid_levels(assault, "штурмове, набір %d" % set_id)
			assert_eq(_tris(_coarsest(assault)), 4 * t, "штурмове: усі четверо з трубою")
			var two: ArrayMesh = UnitSilhouettes.merged_mesh(1, 2, set_id, 1, 3, face)
			_assert_valid_levels(two, "штурмове з двома, набір %d" % set_id)
			assert_eq(_tris(_coarsest(two)), t + c, "штурмове: один із трубою, другий у присіді")
		for gun: int in [9, 10]:
			for travel: bool in [false, true]:
				var crew: ArrayMesh = UnitSilhouettes.crew_mesh(gun, set_id, travel)
				_assert_valid_levels(crew, "розрахунок %d, набір %d" % [gun, set_id])
				assert_eq(_tris(_coarsest(crew)), p + c, "розрахунок: стоячий і в присіді")


## Сітки тестів (і коробки без моделі) рівнів не мають: злиття бере їх повністю й рівнів не вигадує.
func test_meshes_without_levels_merge_without_levels() -> void:
	var man: ArrayMesh = preload("res://tests/fixtures/unit_model_fixture.gd").soldier()
	UnitSilhouettes.use_models({0: man})
	assert_true(_lods(UnitSilhouettes.merged_mesh(0, 4)).is_empty())
	assert_true(_lods(UnitSilhouettes.crew_mesh(9)).is_empty())
