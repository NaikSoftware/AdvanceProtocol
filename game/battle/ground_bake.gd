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
## Вимикачі варіантів легшої землі (`#define GP_<X>` у ground_baked і його включеннях) — для заміру на телефоні й
## рішення власника; гра їх не вмикає. Що кожен міняє — у шапці ground_baked.gdshader.
const VARIANTS: PackedStringArray = ["A1", "A2", "A3", "B1", "B2", "B3", "C1", "C2", "C3"]

const CHUNK: int = 1024
## Найбільша щільність: 64 текселі на клітинку (12,5 см) — на z12 (~90 px на клітинку в центрі кадру
## 1080 px) запечене вже не розмите, ближче різкість дає деталь біля камери.
const PX_MAX: int = 64
## Стеля текселів на шар: світ River з кільцем (50×46 клітинок) бере 48 текселів на клітинку. Три шари
## RGBA8 з мипмапами (~27 МБ кожен) і шар деталі RGBA8 без мипмап (~20 МБ) — ~101 МБ на River; без
## калюж і багна (суха карта) шару масок нема — ~74 МБ. Більша карта отримує меншу щільність, а не
## більше пам'яті.
const TEXEL_CAP: int = 5_500_000
## Найбільша сторона текстури, яку беруть усі цільові GPU.
const SIDE_MAX: int = 4096

## Скільки чекати кадру одного шматка, поки не кинути запікання (земля тоді лишається повною). Перший шматок
## на телефоні чекав 33 с — компіляція шейдера, — тож межа далеко за цим.
const CHUNK_TIMEOUT_S: float = 120.0

## Для дослідів і тестів: >0 — ця щільність замість обчисленої.
static var px_override: int = 0
## Для тестів: межа очікування шматка замість CHUNK_TIMEOUT_S.
static var chunk_timeout_s: float = CHUNK_TIMEOUT_S
## Для тестів: пекти й без вікна (кадр тоді не приходить, і запікання кидається за chunk_timeout_s).
static var force_bake: bool = false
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
	return force_bake or DisplayServer.get_name() != "headless"


## Хеш даних зображення, записаний у текстуру: підпис запеченого (GroundSurface) бере його, а не читає
## текстуру назад з GPU.
static func tagged(img: Image) -> ImageTexture:
	var tex := ImageTexture.create_from_image(img)
	tag(tex, img)
	return tex


static func tag(tex: Texture2D, img: Image) -> void:
	tex.set_meta(&"content_hash", hash([img.get_size(), img.get_format(), img.get_data()]))


## Кадр після draw або кінець очікування, що настане раніше.
class _FrameWait:
	signal done(drawn: bool)
	var _over: bool = false

	func _init(tree: SceneTree, timeout_s: float) -> void:
		RenderingServer.frame_post_draw.connect(_on_drawn, CONNECT_ONE_SHOT)
		tree.create_timer(timeout_s, true, false, true).timeout.connect(_finish.bind(false), CONNECT_ONE_SHOT)

	func _on_drawn() -> void:
		_finish(true)

	func _finish(drawn: bool) -> void:
		if _over:
			return
		_over = true
		if RenderingServer.frame_post_draw.is_connected(_on_drawn):
			RenderingServer.frame_post_draw.disconnect(_on_drawn)
		done.emit(drawn)


## Пише запечене для матеріалу `full` (параметри повного шейдера землі): світ від `origin` (клітинки, кут
## текстури) розміром `world` клітинок, вузол землі в `node_xz`. Повертає [альбедо, нормаль, маски або null,
## шар деталі] або [], якщо запікання кинуто: кадр не прийшов за chunk_timeout_s, GPU нічого не віддав чи
## `host` звільнено між шматками. `progress` отримує частку готових шматків, 0–1.
static func run(host: Node, full: ShaderMaterial, origin: Vector2, world: Vector2i, node_xz: Vector2, with_mask: bool, progress: Callable = Callable()) -> Array:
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
	var tree: SceneTree = host.get_tree()
	# Кадри мусять іти й без руху на екрані (low_processor_mode проєкту інакше не малює).
	var low: bool = OS.low_processor_usage_mode
	OS.low_processor_usage_mode = false
	var out: Array = []
	timing = {"wait": 0, "read": 0, "blit": 0, "mips": 0, "chunks": 0, "per_chunk": []}
	var passes: Array[int] = [0, 1, 3]
	if with_mask:
		passes.insert(2, 2)
	var cols: int = ceili(float(w) / CHUNK)
	var rows: int = ceili(float(h) / CHUNK)
	var total: int = passes.size() * cols * rows
	var ok: bool = true
	for pass_i in passes:
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		mat.set_shader_parameter("bake_pass", pass_i)
		for cy in rows:
			for cx in cols:
				mat.set_shader_parameter("bake_offset", Vector2(cx * CHUNK, cy * CHUNK))
				vp.render_target_update_mode = SubViewport.UPDATE_ONCE
				var t: int = Time.get_ticks_msec()
				var wait := _FrameWait.new(tree, chunk_timeout_s)
				var drawn: bool = await wait.done
				timing.wait += Time.get_ticks_msec() - t
				(timing.per_chunk as Array).append(Time.get_ticks_msec() - t)
				if not drawn or not is_instance_valid(vp):
					ok = false
					break
				t = Time.get_ticks_msec()
				var part: Image = vp.get_texture().get_image()
				if part == null or part.is_empty():
					ok = false
					break
				if part.get_format() != Image.FORMAT_RGBA8:
					part.convert(Image.FORMAT_RGBA8)
				timing.read += Time.get_ticks_msec() - t
				t = Time.get_ticks_msec()
				timing.chunks += 1
				img.blit_rect(part, Rect2i(0, 0, mini(CHUNK, w - cx * CHUNK), mini(CHUNK, h - cy * CHUNK)), Vector2i(cx * CHUNK, cy * CHUNK))
				timing.blit += Time.get_ticks_msec() - t
				if progress.is_valid():
					progress.call(float(timing.chunks) / float(total))
			if not ok:
				break
		if not ok:
			break
		var tm: int = Time.get_ticks_msec()
		# Код шару не змішується, тож у шару деталі мипмап нема.
		if pass_i != 3:
			img.generate_mipmaps()
		if pass_i == 3 and not with_mask:
			out.append(null)
		out.append(ImageTexture.create_from_image(img))
		timing.mips += Time.get_ticks_msec() - tm
	OS.low_processor_usage_mode = low
	if is_instance_valid(vp):
		vp.queue_free()
	if not ok:
		timing["aborted"] = true
		return []
	return out


## Шейдер запеченої землі з вимикачами `defines` (`GP_<X>` одразу за рядком типу); без них — шейдер гри.
static func variant_shader(defines: PackedStringArray) -> Shader:
	if defines.is_empty():
		return BAKED_SHADER
	var head: String = "shader_type spatial;\n"
	var inject: String = ""
	for d: String in defines:
		inject += "#define GP_%s\n" % d
	var sh := Shader.new()
	sh.code = BAKED_SHADER.code.replace(head, head + inject)
	return sh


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
	mat.set_shader_parameter("bake_detail_lin", tex[3])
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
