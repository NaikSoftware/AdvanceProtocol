extends GutTest
## Дисковий кеш побудови дошки: ті самі вхідні дані дають ті самі байти, що й обчислення без кешу.

const TAG: String = "test_build_cache"


## Номер процесу в імені: user:// спільний для всіх робочих копій проєкту, і паралельні прогони
## інакше стирали б файли одне одного.
var _test_dir: String = "user://build_cache_test_%d" % OS.get_process_id()
var _ship_dir: String = "user://bakes_test_%d" % OS.get_process_id()
var _saved_dir: String = ""
var _saved_shipped_dir: String = ""
var _saved_ship: bool = false


## Свій каталог кешу, чистий на кожен тест: тести не читають справжній і не залежать від попередніх запусків.
func before_each() -> void:
	_saved_dir = BuildCache.dir
	_saved_shipped_dir = BuildCache.shipped_dir
	_saved_ship = BuildCache.ship
	BuildCache.dir = _test_dir
	BuildCache.shipped_dir = _ship_dir
	BuildCache.ship = false
	BuildCache.misses.clear()
	_clear()


func after_each() -> void:
	_clear()
	for d: String in [_test_dir, _ship_dir]:
		DirAccess.remove_absolute(d)
	BuildCache.dir = _saved_dir
	BuildCache.shipped_dir = _saved_shipped_dir
	BuildCache.ship = _saved_ship
	BuildCache.misses.clear()


func _clear() -> void:
	for d: String in [_test_dir, _ship_dir]:
		if not DirAccess.dir_exists_absolute(d):
			continue
		for name in DirAccess.get_files_at(d):
			DirAccess.remove_absolute("%s/%s" % [d, name])


func _shipped(prefix: String) -> int:
	var n := 0
	if not DirAccess.dir_exists_absolute(_ship_dir):
		return n
	for name in DirAccess.get_files_at(_ship_dir):
		if name.begins_with(prefix) and name.ends_with(".res"):
			n += 1
	return n


func _files(prefix: String) -> int:
	var n := 0
	if not DirAccess.dir_exists_absolute(_test_dir):
		return n
	for name in DirAccess.get_files_at(_test_dir):
		if name.begins_with(prefix) and name.ends_with(".bin"):
			n += 1
	return n


func test_key_follows_the_inputs() -> void:
	var a: String = BuildCache.key([1, "x", PackedByteArray([1, 2])], [])
	assert_eq(a, BuildCache.key([1, "x", PackedByteArray([1, 2])], []))
	assert_ne(a, BuildCache.key([2, "x", PackedByteArray([1, 2])], []))
	assert_ne(a, BuildCache.key([1, "x", PackedByteArray([1, 3])], []))
	assert_ne(a, BuildCache.key([1, "x", PackedByteArray([1, 2])], ["res://game/battle/footpaths.gd"]))


func test_miss_is_null_and_hit_returns_the_stored_value() -> void:
	var k: String = BuildCache.key(["roundtrip"], [])
	assert_null(BuildCache.fetch(TAG, k))
	var value: Dictionary = {"cells": [Vector2i(1, 2)], "h": PackedFloat32Array([0.5, 1.25]), "n": 0.1}
	BuildCache.store(TAG, k, value)
	assert_eq(BuildCache.fetch(TAG, k), value)


func test_old_files_of_a_tag_are_pruned() -> void:
	for i in BuildCache.KEEP_PER_TAG + 3:
		BuildCache.store(TAG, BuildCache.key([i], []), i)
	var left := 0
	for name in DirAccess.get_files_at(_test_dir):
		if name.begins_with(TAG):
			left += 1
	assert_eq(left, BuildCache.KEEP_PER_TAG)


func test_footpaths_from_cache_match_a_fresh_bake_with_dry() -> void:
	var pts: PackedVector2Array = Footpaths.meander(Vector2(2, 5), Vector2(11, 5), 0.1, 1.2, 5)
	var hw := PackedFloat32Array()
	hw.resize(pts.size())
	hw.fill(0.0375)
	var walks: Array = [{"kind": &"yard", "pts": pts, "half": hw, "seed": 5}]
	var patches := PackedVector3Array([Vector3(6, 5, 0.3)])
	var dry := func(p: Vector2) -> bool: return p.x < 7.0
	var size := Vector2i(14, 10)
	var fresh: Image = Footpaths.bake(walks, patches, size, dry)
	var first: Image = Footpaths.bake(walks, patches, size, dry, true)
	var second: Image = Footpaths.bake(walks, patches, size, dry, true)
	assert_eq(first.get_data(), fresh.get_data())
	assert_eq(second.get_data(), fresh.get_data())
	assert_eq(_files("footpaths_"), 1, "перший виклик записав кеш, другий узяв з нього")


func test_height_from_cache_equals_a_fresh_bake() -> void:
	var m: MapData = load("res://maps/crossroads.tres")
	var board: Board = m.to_board()
	var seed_value: int = m.name_key.hash()
	var fresh := TerrainHeight.bake(board, 0, seed_value, m.surface)
	var first := TerrainHeight.bake(board, 0, seed_value, m.surface, 0, true)
	var second := TerrainHeight.bake(board, 0, seed_value, m.surface, 0, true)
	assert_eq(var_to_bytes(first._to_cache()), var_to_bytes(fresh._to_cache()))
	assert_eq(var_to_bytes(second._to_cache()), var_to_bytes(fresh._to_cache()))
	assert_eq(second.at(10.3, 7.7), fresh.at(10.3, 7.7))
	assert_not_null(second.roads, "дорога в зліпку")
	assert_eq(second.roads.d_grid(), fresh.roads.d_grid())
	assert_eq(_files("height_"), 1, "кеш записано один раз")
	assert_not_null(BuildCache.fetch("height", TerrainHeight._cache_key(board, 0, seed_value, m.surface, 0)), "другий виклик — справжнє влучання")


func test_height_from_cache_keeps_the_river_course() -> void:
	var m: MapData = load("res://maps/river.tres")
	var board: Board = m.to_board()
	var seed_value: int = m.name_key.hash()
	var fresh := TerrainHeight.bake(board, 0, seed_value, m.surface)
	TerrainHeight.bake(board, 0, seed_value, m.surface, 0, true)
	var second := TerrainHeight.bake(board, 0, seed_value, m.surface, 0, true)
	assert_not_null(second.course, "вісь річки в зліпку")
	assert_eq(second.course.lines, fresh.course.lines)
	assert_eq(second.course.axis_lines, fresh.course.axis_lines)
	assert_eq(second.course._warp_x.get_noise_2d(1.5, 2.5), fresh.course._warp_x.get_noise_2d(1.5, 2.5))
	assert_eq(var_to_bytes(second._to_cache()), var_to_bytes(fresh._to_cache()))


func test_height_cache_with_a_ring_equals_a_fresh_bake() -> void:
	var m: MapData = load("res://maps/river.tres")
	var ring: int = Surroundings.ring_of(m)
	assert_gt(ring, 0)
	var world: Board = Surroundings.world_board(m.to_board(), m)
	var surface: PackedByteArray = Surroundings.world_surface(m)
	var seed_value: int = m.name_key.hash()
	var fresh := TerrainHeight.bake(world, 0, seed_value, surface, ring)
	TerrainHeight.bake(world, 0, seed_value, surface, ring, true)
	var second := TerrainHeight.bake(world, 0, seed_value, surface, ring, true)
	assert_eq(_files("height_"), 1)
	assert_eq(var_to_bytes(second._to_cache()), var_to_bytes(fresh._to_cache()))
	assert_eq(second.mesh_quads(), fresh.mesh_quads())
	assert_eq(second.min_height(), fresh.min_height())


## Кожен вхідний параметр бере участь у ключі: випало б одне — інша карта віддала б чужі висоти.
func test_height_key_depends_on_every_input() -> void:
	var m: MapData = load("res://maps/crossroads.tres")
	var board: Board = m.to_board()
	var surface: PackedByteArray = m.surface.duplicate()
	if surface.is_empty():
		surface.resize(board.width * board.height)
	var base: String = TerrainHeight._cache_key(board, 0, 5, surface, 0)
	assert_ne(base, "")
	assert_eq(base, TerrainHeight._cache_key(board, 0, 5, surface, 0))
	var other_surface: PackedByteArray = surface.duplicate()
	other_surface[0] = 1 - other_surface[0]
	assert_ne(base, TerrainHeight._cache_key(board, 0, 5, other_surface, 0), "surface")
	var other_board: Board = Board.create(board.width, board.height, Terrain.GroundState.DRY)
	other_board.tiles = board.tiles.duplicate()
	other_board.tiles[0] = Terrain.Kind.WATER if board.tiles[0] != Terrain.Kind.WATER else Terrain.Kind.FIELD
	assert_ne(base, TerrainHeight._cache_key(other_board, 0, 5, surface, 0), "tiles")
	assert_ne(base, TerrainHeight._cache_key(board, 0, 6, surface, 0), "seed")
	assert_ne(base, TerrainHeight._cache_key(board, 0, 5, surface, 1), "ring")
	assert_ne(base, TerrainHeight._cache_key(board, 1, 5, surface, 0), "margin")


func test_forest_ring_plan_is_cached_and_equal() -> void:
	var board: Board = Board.create(12, 10, Terrain.GroundState.DRY)
	for y in range(2, 8):
		for x in range(2, 10):
			board.tiles[y * board.width + x] = Terrain.Kind.FOREST
	var plans: Array = []
	for i in 2:
		var f := ForestLayer.new()
		add_child_autofree(f)
		f.build(board, PackedByteArray(), 0, Vector2i(board.width, board.height), &"summer", 7)
		plans.append(f.board_plan)
	assert_eq(_files("forest_ring_"), 1, "план кільця записано раз і взято з кешу")
	assert_gt((plans[0] as Array).size(), 0)
	assert_eq(var_to_bytes(plans[0]), var_to_bytes(plans[1]))


## Без коду скриптів (експорт) ключа нема, і кеш нічого не читає й не пише.
func test_missing_script_source_disables_the_cache() -> void:
	assert_eq(BuildCache.key([1], ["res://no_such_script.gd"]), "")
	BuildCache.store(TAG, "", 1)
	assert_eq(_files(TAG), 0)
	assert_null(BuildCache.fetch(TAG, ""))


func test_stray_tmp_files_are_removed_on_store() -> void:
	DirAccess.make_dir_recursive_absolute(_test_dir)
	var f := FileAccess.open("%s/%s_dead.bin.1.tmp" % [_test_dir, TAG], FileAccess.WRITE)
	f.store_8(1)
	f.close()
	BuildCache.store(TAG, BuildCache.key(["a"], []), 1)
	assert_false(FileAccess.file_exists("%s/%s_dead.bin.1.tmp" % [_test_dir, TAG]))
	assert_eq(_files(TAG), 1)


func _object_vars(obj: Object) -> Array:
	var out: Array = []
	for p: Dictionary in obj.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(p["type"]) == TYPE_OBJECT:
			out.append(p["name"])
	out.sort()
	return out


## dump_vars мовчки відкидає об'єкти: новий член-об'єкт у цих класах мусить потрапити сюди — і або
## в зліпок (TerrainHeight._to_cache), або в явний список пропущеного.
func test_dump_vars_skips_exactly_the_known_object_members() -> void:
	assert_eq(_object_vars(TerrainHeight.new()), ["_gradient_texture", "_texture", "course", "roads"])
	assert_eq(_object_vars(RoadCourse.new()), [])
	assert_eq(_object_vars(RiverCourse.new()), ["_warp_x", "_warp_x2", "_warp_z", "_warp_z2"])


## Запечене при експорті: у збірці коду скриптів нема, тож ключ — лише з даних карти й версії рушія.
func test_ship_key_needs_no_script_source() -> void:
	BuildCache.ship = true
	var k: String = BuildCache.key([1], ["res://no_such_script.gd"])
	assert_ne(k, "")
	assert_eq(k, BuildCache.key([1], []))
	assert_ne(k, BuildCache.key([2], []))


func test_ship_round_trip_writes_one_resource_and_no_user_cache() -> void:
	BuildCache.ship = true
	var k: String = BuildCache.key(["ship"], [])
	assert_null(BuildCache.fetch(TAG, k))
	var value: Dictionary = {"cells": [Vector2i(1, 2)], "h": PackedFloat32Array([0.5, 1.25])}
	BuildCache.store(TAG, k, value)
	assert_eq(BuildCache.fetch(TAG, k), value)
	assert_eq(_shipped(TAG), 1)
	assert_eq(_files(TAG), 0, "у режимі збірки user:// кеш не пишеться")


## Промах запеченого видно інструменту перевірки: у редакторі store тихо дописав би файл.
func test_ship_miss_is_recorded_once_per_tag() -> void:
	BuildCache.ship = true
	BuildCache.fetch(TAG, BuildCache.key(["a"], []))
	BuildCache.fetch(TAG, BuildCache.key(["b"], []))
	assert_eq(BuildCache.misses, PackedStringArray([TAG]))
	BuildCache.store(TAG, BuildCache.key(["a"], []), 1)
	BuildCache.misses.clear()
	BuildCache.fetch(TAG, BuildCache.key(["a"], []))
	assert_eq(BuildCache.misses.size(), 0, "влучання не промах")


func test_shipped_height_with_a_ring_equals_a_fresh_bake() -> void:
	var m: MapData = load("res://maps/river.tres")
	var ring: int = Surroundings.ring_of(m)
	var world: Board = Surroundings.world_board(m.to_board(), m)
	var surface: PackedByteArray = Surroundings.world_surface(m)
	var seed_value: int = m.name_key.hash()
	var fresh := TerrainHeight.bake(world, 0, seed_value, surface, ring)
	BuildCache.ship = true
	TerrainHeight.bake(world, 0, seed_value, surface, ring, true)
	BuildCache.misses.clear()
	var second := TerrainHeight.bake(world, 0, seed_value, surface, ring, true)
	assert_eq(BuildCache.misses.size(), 0, "другий виклик узяв запечене")
	assert_eq(_shipped("height_"), 1)
	assert_eq(var_to_bytes(second._to_cache()), var_to_bytes(fresh._to_cache()))
	assert_eq(second.mesh_quads(), fresh.mesh_quads())
	assert_eq(second.min_height(), fresh.min_height())


func test_shipped_forest_ring_plan_is_equal() -> void:
	BuildCache.ship = true
	var board: Board = Board.create(12, 10, Terrain.GroundState.DRY)
	for y in range(2, 8):
		for x in range(2, 10):
			board.tiles[y * board.width + x] = Terrain.Kind.FOREST
	var plans: Array = []
	for i in 2:
		if i == 1:
			BuildCache.misses.clear()
		var f := ForestLayer.new()
		add_child_autofree(f)
		f.build(board, PackedByteArray(), 0, Vector2i(board.width, board.height), &"summer", 7)
		plans.append(f.board_plan)
	assert_eq(BuildCache.misses, PackedStringArray(), "другий план узято з запеченого")
	assert_eq(_shipped("forest_ring_"), 1)
	assert_gt((plans[0] as Array).size(), 0)
	assert_eq(var_to_bytes(plans[0]), var_to_bytes(plans[1]))


## Підірваний міст не міняє рельєфу: «Продовжити» після підриву бере те саме запечене поле.
func test_blown_bridge_bakes_the_same_relief() -> void:
	var m: MapData = load("res://maps/river.tres")
	var ring: int = Surroundings.ring_of(m)
	var board: Board = m.to_board()
	var bridge: int = board.tiles.find(Terrain.Kind.BRIDGE)
	assert_gt(bridge, -1, "на River є міст")
	var blown: Board = m.to_board()
	blown.tiles[bridge] = Terrain.Kind.BRIDGE_DESTROYED
	var world: Board = Surroundings.world_board(board, m)
	var blown_world: Board = Surroundings.world_board(blown, m)
	var surface: PackedByteArray = Surroundings.world_surface(m)
	var seed_value: int = m.name_key.hash()
	assert_eq(TerrainHeight._cache_key(blown_world, 0, seed_value, surface, ring), TerrainHeight._cache_key(world, 0, seed_value, surface, ring))
	var intact := TerrainHeight.bake(world, 0, seed_value, surface, ring)
	var after := TerrainHeight.bake(blown_world, 0, seed_value, surface, ring)
	assert_eq(var_to_bytes(after._to_cache()), var_to_bytes(intact._to_cache()))


func _walks(jitter: float) -> Array:
	var pts: PackedVector2Array = Footpaths.meander(Vector2(2, 5), Vector2(11, 5), 0.1, 1.2, 5)
	pts[1] += Vector2(jitter, 0.0)
	var hw := PackedFloat32Array()
	hw.resize(pts.size())
	hw.fill(0.0375)
	return [{"kind": &"yard", "pts": pts, "half": hw, "seed": 5}]


## Ключ збірки — з даних карти, а не з дробових точок стежок: на ARM вони можуть розійтися в останньому біті.
func test_shipped_footpaths_key_comes_from_ship_parts() -> void:
	BuildCache.ship = true
	var patches := PackedVector3Array([Vector3(6, 5, 0.3)])
	var size := Vector2i(14, 10)
	var first: Image = Footpaths.bake(_walks(0.0), patches, size, Callable(), true, ["river", 1])
	var second: Image = Footpaths.bake(_walks(1e-3), patches, size, Callable(), true, ["river", 1])
	assert_eq(_shipped("footpaths_"), 1, "інші точки, ті самі частини — один ключ")
	assert_true(second.get_data() == first.get_data(), "другий виклик узяв маску першого")


## Без частин ключа збірки нема: усі три карти 26x22, спільний ключ віддав би одній чужу маску.
func test_shipped_footpaths_without_parts_are_not_cached() -> void:
	BuildCache.ship = true
	Footpaths.bake(_walks(0.0), PackedVector3Array(), Vector2i(14, 10), Callable(), true)
	assert_eq(_shipped("footpaths_"), 0)
	assert_eq(_files("footpaths_"), 0)


func test_dev_footpaths_key_still_follows_the_walks() -> void:
	var size := Vector2i(14, 10)
	Footpaths.bake(_walks(0.0), PackedVector3Array(), size, Callable(), true, ["river", 1])
	Footpaths.bake(_walks(0.25), PackedVector3Array(), size, Callable(), true, ["river", 1])
	assert_eq(_files("footpaths_"), 2)


func _view(path: String) -> BoardView:
	var m: MapData = load(path)
	var view := BoardView.new()
	view.surface = m.surface
	view.relief_seed = m.name_key.hash()
	view.ring_map = m
	view.season = BattleLook.for_map_path(m.resource_path).season
	add_child_autofree(view)
	view.build(m.to_board())
	return view


## Розстановка пропсів і рослин — найдовші етапи після рельєфу; із запеченого дошка мусить вийти та сама
## на кожній карті: розставник пише різні змінні шару залежно від того, що на карті є.
func test_shipped_props_and_vegetation_build_the_same_board() -> void:
	BuildCache.ship = true
	var maps: Array[String] = []
	for f in DirAccess.get_files_at("res://maps"):
		if f.ends_with(".tres"):
			maps.append("res://maps/" + f)
	assert_gt(maps.size(), 0)
	for path in maps:
		_clear()
		BuildCache.misses.clear()
		_check_shipped_board(path)


func _check_shipped_board(path: String) -> void:
	var live: BoardView = _view(path)
	assert_eq(_shipped("props_"), 1, path)
	assert_eq(_shipped("vegetation_"), 1, path)
	BuildCache.misses.clear()
	var shipped: BoardView = _view(path)
	assert_eq(BuildCache.misses, PackedStringArray(), "%s: усе взято з запеченого" % path)
	assert_eq(_h(shipped.props().all_instances()), _h(live.props().all_instances()))
	assert_eq(_h([shipped.props().footpaths, shipped.props().trodden]), _h([live.props().footpaths, live.props().trodden]))
	assert_eq(_h(shipped.vegetation().placements), _h(live.vegetation().placements))
	var hs: TerrainHeight = shipped.get("_height")
	var hl: TerrainHeight = live.get("_height")
	assert_true(hs.heights() == hl.heights(), "майданчики будівель лягли так само")
	assert_eq(hs.at(13.3, 9.7), hl.at(13.3, 9.7))
	# Розставник лишається в шарі після побудови (дороги, анкери, шафи), тож і він мусить відновитись.
	var skip := PackedStringArray(["layer", "world", "height"])
	assert_eq(_h(BuildCache.dump_vars(shipped.props().get("_placer"), skip)), _h(BuildCache.dump_vars(live.props().get("_placer"), skip)))
	var layer_names: Array = []
	for name in DirAccess.get_files_at(_ship_dir):
		if name.begins_with("props_") or name.begins_with("vegetation_"):
			var bake: MapBake = ResourceLoader.load("%s/%s" % [_ship_dir, name], "", ResourceLoader.CACHE_MODE_IGNORE)
			var v: Variant = bytes_to_var(bake.data.decompress(bake.raw_size, FileAccess.COMPRESSION_ZSTD))
			assert_true(var_to_bytes_with_objects(v) == var_to_bytes(v), "%s без об'єктів: var_to_bytes їх не зберігає" % name)
			if name.begins_with("props_"):
				layer_names = (v["layer"] as Dictionary).keys()
	assert_gt(layer_names.size(), 0)
	for name: String in layer_names:
		assert_eq(_h(shipped.props().get(name)), _h(live.props().get(name)), name)
	# Одразу, а не наприкінці тесту: шість дошок разом тримали б зайву пам'ять.
	live.free()
	shipped.free()


## Мітка запеченої карти: екран завантаження питає її до першого кадру, не будуючи дошки.
func test_shipped_needs_ship_mode_and_the_map_marker() -> void:
	assert_false(BuildCache.shipped("res://maps/river.tres"), "у розробці запеченого нема")
	BuildCache.ship = true
	assert_false(BuildCache.shipped("res://maps/river.tres"), "без мітки")
	BuildCache.mark_shipped("res://maps/river.tres")
	assert_true(BuildCache.shipped("res://maps/river.tres"))
	assert_false(BuildCache.shipped("res://maps/ridge.tres"), "мітка лише своєї карти")
	BuildCache.ship = false
	assert_false(BuildCache.shipped("res://maps/river.tres"))


func _h(v: Variant) -> String:
	return var_to_str(v).sha256_text()
