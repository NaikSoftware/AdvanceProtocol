extends RefCounted
## Сітка-замінник GLB юніта за контрактом моделей: низ по центру на y = 0, COLOR і UV2 як у
## справжньої моделі. Верх — панель власника (R), правий бік — колесо (B, вісь у UV2, альфа 0,5 — швидкість опорного котка),
## лівий — трак (G, довжина по контуру в UV2.x). Тести не залежать від файлів на диску.

const SPECULAR: float = 0.3


static func mesh(size: Vector3) -> ArrayMesh:
	var box := BoxMesh.new()
	box.size = size
	var a: Array = box.get_mesh_arrays()
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var c := PackedColorArray()
	var uv2 := PackedVector2Array()
	for i in v.size():
		v[i].y += size.y * 0.5
		var col := Color.BLACK
		var u2 := Vector2.ZERO
		if n[i].y > 0.5:
			col.r = 1.0
		elif n[i].x > 0.5:
			col.b = 1.0
			col.a = 0.5
			u2 = Vector2(size.y * 0.5, 0.0)
		elif n[i].x < -0.5:
			col.g = 1.0
			u2 = Vector2(-v[i].z, 0.0)
		c.append(col)
		uv2.append(u2)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_TEX_UV2] = uv2
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	var mat := StandardMaterial3D.new()
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.5, 0.45, 0.4))
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.metallic_specular = SPECULAR
	out.surface_set_material(0, mat)
	return out


## Корпус машини за розміром `_SPECS.hull` типу.
static func vehicle(type_id: int) -> ArrayMesh:
	return mesh(UnitSilhouettes.spec(type_id).hull)


## Один боєць: 1,8 м заввишки, ступні на y = 0.
static func soldier() -> ArrayMesh:
	return mesh(UnitSilhouettes.FIGURE_SIZE)


## Штурмовик із трубою дрона: той самий боєць, вищий на трубу (верх 2,4 м = 0,3 одиниці).
static func tube_soldier() -> ArrayMesh:
	return mesh(Vector3(UnitSilhouettes.FIGURE_SIZE.x, 0.3, UnitSilhouettes.FIGURE_SIZE.z))


## Зсуви ключів ходи `walk0..3` для вершин нижньої половини (ноги): у кожного ключа свій, без симетрії
## осей, тож переплутаний порядок ключів чи поворот не пройдуть непоміченими.
const WALK_KEYS: Array[Vector3] = [Vector3(0.010, 0.0, -0.020), Vector3(-0.004, 0.003, 0.0), Vector3(0.0, -0.002, 0.015), Vector3(0.006, 0.001, 0.007)]


## Боєць із морф-цілями ходи, як їх віддає імпорт GLB: режим NORMALIZED, ключі — абсолютні позиції.
## `relative` — режим RELATIVE, ключі — самі зсуви. Верхня половина (тулуб) не рухається.
static func walker(size: Vector3 = UnitSilhouettes.FIGURE_SIZE, relative: bool = false) -> ArrayMesh:
	var base: ArrayMesh = mesh(size)
	var a: Array = base.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var out := ArrayMesh.new()
	out.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE if relative else Mesh.BLEND_SHAPE_MODE_NORMALIZED
	var shapes: Array = []
	for k in WALK_KEYS.size():
		out.add_blend_shape(StringName("walk%d" % k))
		var sv := PackedVector3Array()
		for p: Vector3 in v:
			var d: Vector3 = leg_delta(p, size, k)
			sv.append(d if relative else p + d)
		var s: Array = []
		s.resize(Mesh.ARRAY_MAX)
		s[Mesh.ARRAY_VERTEX] = sv
		s[Mesh.ARRAY_NORMAL] = a[Mesh.ARRAY_NORMAL]
		s[Mesh.ARRAY_TANGENT] = a[Mesh.ARRAY_TANGENT]
		shapes.append(s)
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, shapes)
	out.surface_set_material(0, base.surface_get_material(0))
	return out


## Зсув ключа `k` у вершині `p` бійця `walker()`: лише ноги (нижня половина).
static func leg_delta(p: Vector3, size: Vector3, k: int) -> Vector3:
	return WALK_KEYS[k] if p.y < size.y * 0.5 else Vector3.ZERO
