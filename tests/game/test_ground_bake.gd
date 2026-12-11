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
