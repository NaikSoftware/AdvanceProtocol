extends GutTest
## Запікання землі: щільність за розміром світу і те, що без вікна земля лишається повною.


func test_density_for_river_world_is_48() -> void:
	# River з кільцем: 50×46 клітинок; sqrt(5 500 000 / 2300) = 48,9 → кратне 8.
	assert_eq(GroundBake.density(Vector2i(50, 46)), 48)


func test_density_is_capped_at_64_on_small_worlds() -> void:
	assert_eq(GroundBake.density(Vector2i(10, 10)), 64)


func test_density_keeps_the_texture_side_within_4096() -> void:
	# Вузький довгий світ: за текселями 64 влізло б, за стороною — лише 4096 / 100 = 40.
	assert_eq(GroundBake.density(Vector2i(100, 8)), 40)


func test_density_never_drops_below_8() -> void:
	assert_eq(GroundBake.density(Vector2i(2000, 2000)), 8)


func test_headless_never_bakes() -> void:
	assert_false(GroundBake.can_bake(), "тести йдуть без вікна")


## Без вікна (тести, експорт) запікання нема: земля малюється повним шейдером і видна, навіть якщо бій
## просив тримати її до запікання.
func test_ground_without_bake_stays_full_and_visible() -> void:
	var g := GroundSurface.new()
	g.hold_until_baked = true
	add_child_autofree(g)
	g.build(Board.create(6, 5, Terrain.GroundState.DRY), 0)
	await g.bake({})
	assert_true(g.visible)
	assert_eq(g.material_override, g.full_material())
	assert_eq(g.active_shader_name(), "ground.gdshader")
	assert_false(g.is_baked())


func after_each() -> void:
	GroundBake.force_bake = false
	GroundBake.chunk_timeout_s = GroundBake.CHUNK_TIMEOUT_S


func _full(g: GroundSurface) -> ShaderMaterial:
	g.build(Board.create(6, 5, Terrain.GroundState.DRY), 0)
	return g.full_material()


## Без кадру (тут — без вікна: frame_post_draw не приходить) запікання не висить вічно: шматок чекає
## chunk_timeout_s, а тоді все повертається як було — режим малювання, жодного SubViewport.
func test_run_gives_up_without_a_frame_and_restores_state() -> void:
	GroundBake.chunk_timeout_s = 0.05
	var host := Node.new()
	add_child_autofree(host)
	var g := GroundSurface.new()
	add_child_autofree(g)
	var low: bool = OS.low_processor_usage_mode
	OS.low_processor_usage_mode = true
	var out: Array = await GroundBake.run(host, _full(g), Vector2.ZERO, Vector2i(6, 5), Vector2.ZERO, false)
	var after: bool = OS.low_processor_usage_mode
	OS.low_processor_usage_mode = low
	assert_eq(out, [])
	assert_true(after, "режим малювання повернуто")
	await get_tree().process_frame
	assert_eq(host.get_child_count(), 0, "SubViewport прибрано")


## Вузол, під яким пеклось, зник між шматками (вихід з бою під час завантаження): запікання кидається,
## а не пише в звільнений SubViewport, і режим малювання теж повертається.
func test_run_survives_its_host_being_freed() -> void:
	GroundBake.chunk_timeout_s = 0.05
	var host := Node.new()
	add_child(host)
	var g := GroundSurface.new()
	add_child_autofree(g)
	var low: bool = OS.low_processor_usage_mode
	OS.low_processor_usage_mode = true
	var job: Callable = func() -> Array:
		return await GroundBake.run(host, _full(g), Vector2.ZERO, Vector2i(6, 5), Vector2.ZERO, false)
	job.call()
	host.free()
	for i in 10:
		await get_tree().create_timer(0.02).timeout
	var after: bool = OS.low_processor_usage_mode
	OS.low_processor_usage_mode = low
	assert_true(after, "режим малювання повернуто")


## Запікання не вдалося: земля лишається повною і видною, а наступний запит знову пробує пекти.
func test_failed_bake_leaves_the_full_ground_visible() -> void:
	GroundBake.force_bake = true
	GroundBake.chunk_timeout_s = 0.05
	var g := GroundSurface.new()
	g.hold_until_baked = true
	add_child_autofree(g)
	g.build(Board.create(6, 5, Terrain.GroundState.DRY), 0)
	assert_false(g.visible, "до запікання земля схована")
	await g.bake({})
	assert_true(g.visible)
	assert_eq(g.material_override, g.full_material())
	assert_false(g.is_baked())
	assert_false(g.is_baking())


## Підпис запеченого не читає текстур з GPU: кожна текстура землі несе хеш своїх даних із CPU.
func test_signature_reads_nothing_back() -> void:
	var g := GroundSurface.new()
	add_child_autofree(g)
	var board := Board.create(6, 5, Terrain.GroundState.DRY)
	g.build(board, 0)
	var reads: int = GroundSurface.signature_readbacks
	var a: int = g.bake_signature({})
	g.build(board, 0)
	assert_eq(g.bake_signature({}), a, "та сама дошка — той самий підпис")
	assert_eq(GroundSurface.signature_readbacks, reads, "жодного читання з GPU")
	board.set_kind(Vector2i(2, 2), Terrain.Kind.MARSH)
	g.build(board, 0)
	assert_ne(g.bake_signature({}), a, "інша дошка — інший підпис")


## Запечена земля малює ті самі динамічні тіла, що й повна: шрами під маскою `seen` (§3.5) — у
## ground_tail, брижа й небо — у ground_dynamic. Копія замість include розійшлася б із повним шейдером.
func test_baked_shader_shares_the_per_frame_parts() -> void:
	for f in ["ground.gdshader", "ground_baked.gdshader"]:
		var code: String = (load("res://game/battle/shaders/" + f) as Shader).code
		for part in ["ground_lib", "ground_dynamic", "ground_tail"]:
			assert_true(code.contains("#include \"res://game/battle/shaders/%s.gdshaderinc\"" % part), "%s бере %s" % [f, part])
	var tail: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_tail.gdshaderinc")
	assert_true(tail.contains("texture(scar_seen"), "шрами під маскою seen")


## Світло-тінь схилу, її згасання з відстанню й дзеркальність — одна функція на всі шейдери землі, а не
## копія в запеченому чи в запіканні.
func test_shade_and_specular_are_shared_functions() -> void:
	var lib: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_lib.gdshaderinc")
	for fn in ["float hill_shade_term(", "float shade_fade_at(", "float ground_specular("]:
		assert_true(lib.contains(fn), fn)
	var files: Dictionary = {
		"ground.gdshader": ["shade_fade_at(", "ground_specular("],
		"ground_baked.gdshader": ["shade_fade_at(", "hill_shade_term("],
		"ground_bake.gdshader": ["ground_specular("],
		"ground_static.gdshaderinc": ["hill_shade_term("],
	}
	for f: String in files:
		var code: String = FileAccess.get_file_as_string("res://game/battle/shaders/" + f)
		for fn: String in files[f]:
			assert_true(code.contains(fn), "%s бере %s" % [f, fn])
		assert_false(code.contains("mix(1.0, 9.0, smoothstep(0.18, 0.4, slope_tan))"), f + ": без копії світло-тіні")


## Камінці схилу дрібніші за тексель запеченого, тож їх малює кадр тим самим тілом, що й повна земля, а
## не копія і не шар деталі.
func test_slope_stones_are_drawn_per_frame_by_the_shared_function() -> void:
	var lib: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_lib.gdshaderinc")
	assert_true(lib.contains("float slope_stones("))
	var stat: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_static.gdshaderinc")
	assert_true(stat.contains("slope_stones("))
	var baked: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_baked.gdshader")
	assert_true(baked.contains("slope_stones("))
	for f in ["ground_bake.gdshader", "ground_baked.gdshader"]:
		var code: String = FileAccess.get_file_as_string("res://game/battle/shaders/" + f)
		assert_false(code.contains("STONE_CODE"), f + ": камінь — не шар деталі")


## Край дороги запечене розмиває на тексель, тож кадр рахує його знову — тим самим тілом відстані до краю,
## що й повна земля, без копії.
func test_road_edge_is_redrawn_with_the_shared_edge_model() -> void:
	var lib: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_lib.gdshaderinc")
	for fn in ["float road_edge_distance(", "float road_edge_soft(", "float asphalt_edge(", "vec4 asphalt_cut(", "float shoulder_edge(", "float shoulder_grain(", "float shoulder_cover("]:
		assert_true(lib.contains(fn), fn)
	var stat: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_static.gdshaderinc")
	var baked: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_baked.gdshader")
	for fn in ["road_edge_distance(", "road_edge_soft(", "asphalt_cut(", "shoulder_edge(", "shoulder_grain(", "shoulder_cover("]:
		assert_true(stat.contains(fn), "ground_static бере " + fn)
		assert_true(baked.contains(fn), "ground_baked бере " + fn)
	assert_false(stat.contains("float e_bite ="), "ground_static: без копії краю дороги")
	assert_false(baked.contains("vnoise(p * 17.0)"), "ground_baked: без копії узбіччя")


## Колії, калюжі в них і обідки вужчі за три текселі запеченого, тож кадр рахує їх знову тими самими
## тілами, що й повна земля, без копії.
func test_ruts_are_redrawn_with_the_shared_rut_model() -> void:
	var lib: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_lib.gdshaderinc")
	for fn in ["void rut_shape(", "void rut_marks("]:
		assert_true(lib.contains(fn), fn)
	var stat: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_static.gdshaderinc")
	var baked: String = FileAccess.get_file_as_string("res://game/battle/shaders/ground_baked.gdshader")
	for fn in ["rut_shape(", "rut_marks("]:
		assert_true(stat.contains(fn), "ground_static бере " + fn)
		assert_true(baked.contains(fn), "ground_baked бере " + fn)
	for code: String in [stat, baked]:
		assert_false(code.contains("floor(u / RUT_CELL_M)"), "без копії калюж у коліях")


## Варіанти легшої землі для порівняння на телефоні: без вимикачів — той самий шейдер, що й у грі.
func test_variant_shader_without_switches_is_the_game_shader() -> void:
	assert_eq(GroundBake.variant_shader(PackedStringArray()), GroundBake.BAKED_SHADER)


func test_variant_shader_defines_each_switch_after_the_shader_type() -> void:
	var head: String = "shader_type spatial;\n"
	var code: String = GroundBake.variant_shader(PackedStringArray(["A2", "C3"])).code
	var game: String = GroundBake.BAKED_SHADER.code
	assert_eq(game.count(head), 1, "рядок типу в шейдері гри один")
	assert_eq(code, game.replace(head, head + "#define GP_A2\n#define GP_C3\n"))


## Кожен вимикач зі списку справді є в шейдері землі чи його включеннях: одрук у назві мірявся б як база.
func test_every_listed_variant_switch_exists_in_the_ground_shader() -> void:
	var text: String = ""
	for f in ["ground_baked.gdshader", "ground_dynamic.gdshaderinc", "ground_tail.gdshaderinc", "ground_lib.gdshaderinc"]:
		text += FileAccess.get_file_as_string("res://game/battle/shaders/" + f)
	assert_eq(GroundBake.VARIANTS.size(), 9)
	for v: String in GroundBake.VARIANTS:
		assert_true(text.contains("#ifdef GP_%s\n" % v) or text.contains("#ifndef GP_%s\n" % v), v)
