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
