extends GutTest
## Картка карти: знімок, а без нього схема з тих самих тайлів (м'яка, без сітки і спавнів).

const THREE_SEAT_MAP: String = "res://tests/fixtures/three_player_map.tres"


func _water_block() -> MapData:
	var m := MapData.new()
	m.width = 3
	m.height = 3
	m.tiles = PackedInt32Array([5, 5, 5, 5, 5, 5, 5, 5, 5])
	return m


func test_schematic_image_is_eight_pixels_per_tile() -> void:
	var m: MapData = load("res://maps/river.tres")
	var img: Image = MapThumb.schematic_image(m)
	assert_eq(img.get_width(), m.width * 8)
	assert_eq(img.get_height(), m.height * 8)


func test_uniform_water_block_keeps_the_water_colour() -> void:
	var img: Image = MapThumb.schematic_image(_water_block())
	var c: Color = img.get_pixel(12, 12)
	var want := Color("808789")
	assert_almost_eq(c.r, want.r, 0.03)
	assert_almost_eq(c.g, want.g, 0.03)
	assert_almost_eq(c.b, want.b, 0.03)


func test_schematic_ignores_spawns() -> void:
	var m: MapData = load(THREE_SEAT_MAP).duplicate()
	var with_spawns: PackedByteArray = MapThumb.schematic_image(m).get_data()
	m.spawns = [] as Array[Dictionary]
	assert_eq(MapThumb.schematic_image(m).get_data(), with_spawns)


func test_art_path_uses_the_map_basename() -> void:
	assert_eq(MapThumb.art_path("res://maps/river.tres"), "res://assets/ui/maps/river.jpg")


func test_map_without_art_shows_the_schematic() -> void:
	var thumb := MapThumb.new()
	add_child_autofree(thumb)
	thumb.show_map(THREE_SEAT_MAP, load(THREE_SEAT_MAP))
	assert_null(thumb.texture)
	assert_not_null(thumb._schematic)


func test_schematic_only_ignores_existing_art() -> void:
	var thumb := MapThumb.new()
	thumb.schematic_only = true
	add_child_autofree(thumb)
	# Карта river має знімок, коли його встигли запекти; з schematic_only він не береться.
	thumb.show_map("res://maps/river.tres", load("res://maps/river.tres"))
	assert_null(thumb.texture)
	assert_not_null(thumb._schematic)
