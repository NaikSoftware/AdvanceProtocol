class_name Board
extends RefCounted
## Сітка тайлів. Логічні координати цілі (x, y); ізометрію дає камера, не дані (§3.1).

const DIRS_4: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0),
]

## Індекс у цьому масиві — це значення facing. Порядок фіксований назавжди:
## 0 N, 1 NE, 2 E, 3 SE, 4 S, 5 SW, 6 W, 7 NW.
const DIRS_8: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
	Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1),
]

var width: int = 0
var height: int = 0
var ground_state: int = Terrain.GroundState.DRY
var tiles: PackedInt32Array = PackedInt32Array()

static func create(p_width: int, p_height: int, p_ground_state: int) -> Board:
	var b := Board.new()
	b.width = p_width
	b.height = p_height
	b.ground_state = p_ground_state
	b.tiles.resize(p_width * p_height)
	b.tiles.fill(Terrain.Kind.FIELD)
	return b

func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height

func _index(p: Vector2i) -> int:
	assert(in_bounds(p), "board access out of bounds: %v" % p)
	return p.y * width + p.x

func kind_at(p: Vector2i) -> int:
	return tiles[_index(p)]

func set_kind(p: Vector2i, kind: int) -> void:
	tiles[_index(p)] = kind

func penalty_at(p: Vector2i) -> int:
	if not in_bounds(p):
		return Terrain.IMPASSABLE
	return Terrain.penalty(kind_at(p), ground_state)

func neighbours4(p: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in DIRS_4:
		var n: Vector2i = p + d
		if in_bounds(n):
			out.append(n)
	return out

## Переправа — зв'язна по чотирьох напрямках група клітинок мосту, цілих і підірваних, що
## містить p; без мосту на p — порожньо. Підрив і ремонт діють на неї всю (§3.8): частково
## підірваного мосту не буває. Порядок — за y, потім за x, хоч би з якої клітинки почали: від нього
## залежить черга подій обвалу, і черга від цілі виказала б на повторі, з якого берега підривав
## невидимий інженер.
func crossing(p: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not _is_bridge(p):
		return out
	out.append(p)
	var i: int = 0
	while i < out.size():
		for n in neighbours4(out[i]):
			if _is_bridge(n) and not out.has(n):
				out.append(n)
		i += 1
	out.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	return out

func _is_bridge(p: Vector2i) -> bool:
	var k: int = kind_at(p)
	return k == Terrain.Kind.BRIDGE or k == Terrain.Kind.BRIDGE_DESTROYED

static func facing_towards(from: Vector2i, to: Vector2i) -> int:
	var v: Vector2i = to - from
	if v == Vector2i.ZERO:
		return 0
	var best: int = 0
	var best_dot: float = -INF
	var vf := Vector2(v).normalized()
	for i in DIRS_8.size():
		var d := Vector2(DIRS_8[i]).normalized()
		var dot: float = vf.dot(d)
		if dot > best_dot:
			best_dot = dot
			best = i
	return best
