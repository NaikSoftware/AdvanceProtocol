class_name GroundBake
extends RefCounted
## Запікання статичної частини землі: повний шейдер землі (ground.gdshader) рахує кожен піксель кожного
## кадру, хоч земля нерухома, — на телефоні це ~190 мс GPU на кадр. Тут ті самі статичні тіла шейдера
## (ground_bake.gdshader) один раз пишуть результат у текстури світу, а в кадрі земля бере їх легким
## шейдером (ground_baked.gdshader).
##
## Пише на GPU пристрою, бо експорт без вікна рендерити не вміє: шматками CHUNK², по кадру на шматок і
## прохід, щоб жоден кадр не тримав GPU довго і смуга завантаження жила.
##
## §3.5: у запечене не йде нічого, що залежить від глядача: шрами (`scar_map`, `scar_seen`) лишаються в
## кадрі. Стежки (`path_map`) публічні, проламаний ліс малює ForestLayer, не земля.

const _BAKE_SHADER: Shader = preload("res://game/battle/shaders/ground_bake.gdshader")
const BAKED_SHADER: Shader = preload("res://game/battle/shaders/ground_baked.gdshader")

const CHUNK: int = 1024
## Найбільша щільність: 64 текселі на клітинку (12,5 см) — на z12 (~90 px на клітинку в центрі кадру
## 1080 px) запечене вже не розмите, ближче різкість дає деталь біля камери.
const PX_MAX: int = 64
## Стеля текселів на шар: світ River з кільцем (50×46 клітинок) бере 48 текселів на клітинку. Три шари
## RGBA8 з мипмапами (~27 МБ кожен) і шар деталі RG8 без мипмап (~10 МБ) — ~91 МБ на River; без
## калюж і багна (суха карта) шару масок нема — ~64 МБ. Більша карта отримує меншу щільність, а не
## більше пам'яті.
const TEXEL_CAP: int = 5_500_000
## Найбільша сторона текстури, яку беруть усі цільові GPU.
const SIDE_MAX: int = 4096

## Для дослідів і тестів: >0 — ця щільність замість обчисленої.
static var px_override: int = 0
## Мс останнього запікання за частинами: очікування кадру (і кожного шматка окремо), читання з GPU,
## складання, мипмапи; ground_shot і заміри на пристрої друкують їх.
static var timing: Dictionary = {}


## Щільність (текселів на клітинку, кратна 8) для світу `world` клітинок.
static func density(world: Vector2i) -> int:
	if px_override > 0:
		return px_override
	var tiles: float = maxf(1.0, float(world.x * world.y))
	var px: int = mini(PX_MAX, int(sqrt(float(TEXEL_CAP) / tiles)))
	px = mini(px, SIDE_MAX / maxi(1, maxi(world.x, world.y)))
	return maxi(8, px - px % 8)


## Чи може цей процес рендерити: без вікна (тести, експорт) запікання нема, земля лишається повною.
static func can_bake() -> bool:
	return DisplayServer.get_name() != "headless"


## Пише запечене для матеріалу `full` (параметри повного шейдера землі): світ від `origin` (клітинки, кут
## текстури) розміром `world` клітинок, вузол землі в `node_xz`. Повертає [альбедо, нормаль, маски або null,
## шар деталі].
static func run(host: Node, full: ShaderMaterial, origin: Vector2, world: Vector2i, node_xz: Vector2, with_mask: bool) -> Array:
	var px: int = density(world)
	var w: int = world.x * px
	var h: int = world.y * px
	var mat := ShaderMaterial.new()
	mat.shader = _BAKE_SHADER
	copy_parameters(full, mat)
	mat.set_shader_parameter("bake_origin", origin)
	mat.set_shader_parameter("bake_px", float(px))
	mat.set_shader_parameter("bake_chunk", Vector2(CHUNK, CHUNK))
	mat.set_shader_parameter("bake_node", node_xz)
	var vp := SubViewport.new()
	vp.size = Vector2i(CHUNK, CHUNK)
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var rect := ColorRect.new()
	rect.size = Vector2(CHUNK, CHUNK)
	rect.material = mat
	vp.add_child(rect)
	host.add_child(vp)
	# Кадри мусять іти й без руху на екрані (low_processor_mode проєкту інакше не малює).
	var low: bool = OS.low_processor_usage_mode
	OS.low_processor_usage_mode = false
	var out: Array = []
	timing = {"wait": 0, "read": 0, "blit": 0, "mips": 0, "chunks": 0, "per_chunk": []}
	var passes: Array[int] = [0, 1, 3]
	if with_mask:
		passes.insert(2, 2)
	for pass_i in passes:
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		mat.set_shader_parameter("bake_pass", pass_i)
		for cy in ceili(float(h) / CHUNK):
			for cx in ceili(float(w) / CHUNK):
				mat.set_shader_parameter("bake_offset", Vector2(cx * CHUNK, cy * CHUNK))
				vp.render_target_update_mode = SubViewport.UPDATE_ONCE
				var t: int = Time.get_ticks_msec()
				await RenderingServer.frame_post_draw
				timing.wait += Time.get_ticks_msec() - t
				(timing.per_chunk as Array).append(Time.get_ticks_msec() - t)
				t = Time.get_ticks_msec()
				var part: Image = vp.get_texture().get_image()
				if part.get_format() != Image.FORMAT_RGBA8:
					part.convert(Image.FORMAT_RGBA8)
				timing.read += Time.get_ticks_msec() - t
				t = Time.get_ticks_msec()
				timing.chunks += 1
				img.blit_rect(part, Rect2i(0, 0, mini(CHUNK, w - cx * CHUNK), mini(CHUNK, h - cy * CHUNK)), Vector2i(cx * CHUNK, cy * CHUNK))
				timing.blit += Time.get_ticks_msec() - t
		var tm: int = Time.get_ticks_msec()
		if pass_i == 3:
			# Код шару не змішується, тож мипмап нема; двох каналів досить.
			img.convert(Image.FORMAT_RG8)
		else:
			img.generate_mipmaps()
		if pass_i == 3 and not with_mask:
			out.append(null)
		out.append(ImageTexture.create_from_image(img))
		timing.mips += Time.get_ticks_msec() - tm
	OS.low_processor_usage_mode = low
	vp.queue_free()
	return out


## Матеріал легкого шейдера з тими самими параметрами, що й повний, і запеченими текстурами.
static func baked_material(full: ShaderMaterial, tex: Array, origin: Vector2, world: Vector2i) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = BAKED_SHADER
	copy_parameters(full, mat)
	mat.set_shader_parameter("bake_albedo", tex[0])
	mat.set_shader_parameter("bake_normal", tex[1])
	mat.set_shader_parameter("bake_mask", tex[2])
	mat.set_shader_parameter("bake_has_mask", tex[2] != null)
	mat.set_shader_parameter("bake_detail", tex[3])
	mat.set_shader_parameter("bake_has_detail", true)
	mat.set_shader_parameter("bake_px", float(tex[0].get_width()) / float(world.x))
	mat.set_shader_parameter("bake_origin", origin)
	mat.set_shader_parameter("bake_size", Vector2(world))
	return mat


static func copy_parameters(from: ShaderMaterial, to: ShaderMaterial) -> void:
	for u: Dictionary in from.shader.get_shader_uniform_list():
		var v: Variant = from.get_shader_parameter(u.name)
		if v != null:
			to.set_shader_parameter(u.name, v)
