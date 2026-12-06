class_name MapThumb
extends TextureRect
## Картинка карти для картки вибору, прев'ю й «Продовжити»: готовий знімок дошки з камери гри,
## а коли його нема — схема, яку малює сам клас. Схема повернута на 45°, як бачить камера, і
## розмита кубічним масштабуванням: розкреслена по клітинках вона читалась би як сітка, а карта
## ховає клітинки (CLAUDE.md §8). Жодних спавнів і ґрунту на ній нема: вони не для вибору карти.

const ART_DIR: String = "res://assets/ui/maps/%s.jpg"
const INK: Color = Color(0.051, 0.063, 0.075)
## Пікселів схеми на клітинку: з 1 піксель/клітинка кубічне масштабування дає м'які краї.
const SCHEMATIC_SCALE: int = 8
## Частка меншої сторони, яку займає ромб схеми.
const DIAMOND_FILL: float = 0.9

const _ROAD: Array[Color] = [Color("3f4247"), Color("7c6d4d"), Color("5b5d5f")]
const _FIELD: Array[Color] = [Color("6d6249"), Color("5f5039")]
const _FOREST: Array[Color] = [Color("46543a"), Color("3b4a38"), Color("5d6538")]
const _FALLBACK: Color = Color("6d6249")

## Показувати лише схему, навіть коли знімок є (друга половина повного прев'ю).
@export var schematic_only: bool = false

var _schematic: ImageTexture = null
var _map_size: Vector2 = Vector2.ZERO


func _init() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	clip_contents = true


## Шлях знімка карти: файл з тим самим базовим іменем у assets/ui/maps/.
static func art_path(map_path: String) -> String:
	return ART_DIR % map_path.get_file().get_basename()


func show_map(path: String, map: MapData) -> void:
	var art: String = art_path(path)
	texture = null
	if not schematic_only and path != "" and ResourceLoader.exists(art):
		texture = load(art) as Texture2D
	if texture == null and map != null:
		_schematic = ImageTexture.create_from_image(schematic_image(map))
		_map_size = Vector2(map.width, map.height)
	else:
		_schematic = null
	queue_redraw()


## 1 піксель на клітинку кольором виду з поправкою на підтип, далі кубічне масштабування.
static func schematic_image(map: MapData) -> Image:
	var img: Image = Image.create(map.width, map.height, false, Image.FORMAT_RGB8)
	for y in map.height:
		for x in map.width:
			var i: int = y * map.width + x
			var sub: int = map.surface[i] if i < map.surface.size() else 0
			img.set_pixel(x, y, _tile_color(map.tiles[i], sub))
	img.resize(map.width * SCHEMATIC_SCALE, map.height * SCHEMATIC_SCALE, Image.INTERPOLATE_CUBIC)
	return img


static func _tile_color(kind: int, sub: int) -> Color:
	match kind:
		Terrain.Kind.ROAD:
			return _ROAD[clampi(sub, 0, _ROAD.size() - 1)]
		Terrain.Kind.FIELD:
			return _FIELD[clampi(sub, 0, _FIELD.size() - 1)]
		Terrain.Kind.FOREST:
			return _FOREST[clampi(sub, 0, _FOREST.size() - 1)]
		Terrain.Kind.HILL:
			return Color("7d7050")
		Terrain.Kind.MARSH:
			return Color("5f6652")
		Terrain.Kind.WATER:
			return Color("808789")
		Terrain.Kind.BUILDING:
			return Color("756b63")
		Terrain.Kind.RUBBLE:
			return Color("6a625a")
		Terrain.Kind.BRIDGE, Terrain.Kind.BRIDGE_DESTROYED:
			return Color("4a4d51")
	return _FALLBACK


func _draw() -> void:
	if _schematic == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	var diamond: float = (_map_size.x + _map_size.y) * 0.7071
	var s: float = minf(size.x, size.y) * DIAMOND_FILL / diamond
	draw_set_transform(size / 2.0, PI / 4.0, Vector2(s, s))
	draw_texture_rect(_schematic, Rect2(-_map_size / 2.0, _map_size), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
