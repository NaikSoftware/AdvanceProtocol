class_name UnitHpOverlay
extends Control
## Смуги й числа HP усіх юнітів екрана — 2D-шар на повній роздільності екрана. У 3D-виді їх
## знижував би масштаб рендера (`scaling_3d_scale`): на 50 % цифри розпадались («100/1C0»).
##
## Юніт (`UnitView`) лишає собі Label3D `HpLabel` і Sprite3D `HpBar` як вузли стану (текст, видимість,
## місце над корпусом), але їх не малює камера. Шар бере їхні екранні прямокутники тими самими формулами,
## що й тег (`UnitScreenBox.part_rect`): розмір і місце ті самі на кожному зумі, і тег обходить рівно те,
## що намальовано. Нічого не кешується: на перемальовці все читається з вузлів, тож схований чи
## звільнений юніт зникає з першим же кадром (§3.5).
##
## Перемальовка — лише на зміну: камера (`IsoCameraRig.view_changed`), розмір вікна, юніт (рух,
## видимість, HP) і склад. Нерухомий екран не будить кадр.

## Під усім іншим полотном: зерно повтору (шар 0), HUD, гейт і пауза лягають поверх, як і поверх
## колишніх 3D-підписів.
const CANVAS_LAYER: int = -1

var rig: IsoCameraRig = null:
	set(value):
		if rig != null and rig.view_changed.is_connected(request_redraw):
			rig.view_changed.disconnect(request_redraw)
		rig = value
		if rig != null:
			rig.view_changed.connect(request_redraw)
		request_redraw()
## Скільки разів просили перемальовку: тести перевіряють, що нерухомий екран її не просить.
var redraw_requests: int = 0

var _views: Array[UnitView] = []

static var _atlas: ImageTexture
static var _bold: Dictionary = {}

## Потовщення штрихів цифр (`FontVariation.variation_embolden`): підібране порівнянням кадрів із Label3D.
const EMBOLDEN: float = 0.7
## Частка `outline_size` Label3D для обводки того самого кегля в 2D: повна обводка 2D-рядка на екрані
## товща за розмиту обводку Label3D. Підібрано порівнянням кадрів на зумах 6, 12 і 20.
const OUTLINE_SHARE: float = 0.75


func _init() -> void:
	name = "UnitHpOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR


func _ready() -> void:
	get_viewport().size_changed.connect(request_redraw)


func request_redraw() -> void:
	redraw_requests += 1
	queue_redraw()


## Рядків атласу на власника: по одному на ширину заливки 0…внутрішня ширина смуги.
static func fills_per_owner() -> int:
	return UnitView._HP_BAR_SIZE.x - 2 + 1


static func layer_count() -> int:
	return fills_per_owner() * UnitView.PLAYER_COLORS.size()


## Усі стани смуги одним атласом (рядок на власника й ширину заливки): смуги всіх юнітів ідуть одним
## пакетом полотна, а не текстурою на юніта. Сусідні рядки стикаються рамкою, тож лінійна вибірка на
## межі рядка бере той самий колір рамки.
static func bar_atlas() -> ImageTexture:
	if _atlas == null:
		var size: Vector2i = UnitView._HP_BAR_SIZE
		var image := Image.create(size.x, size.y * layer_count(), false, Image.FORMAT_RGBA8)
		for row in layer_count():
			var bar: Image = UnitView.hp_bar_image(row % fills_per_owner(), row / fills_per_owner())
			image.blit_rect(bar, Rect2i(Vector2i.ZERO, size), Vector2i(0, row * size.y))
		_atlas = ImageTexture.create_from_image(image)
	return _atlas


func count() -> int:
	return _views.size()


func track(view: UnitView) -> void:
	if not _views.has(view):
		_views.append(view)
	request_redraw()


func untrack(view: UnitView) -> void:
	_views.erase(view)
	request_redraw()


## Що малюється зараз, від дальнього до ближнього: ближчий підпис лягає поверх, як у 3D-проході прозорих.
## Рядок: view, text, row, label_shown, bar_shown, label_rect, bar_rect, origin (точка Label3D на екрані),
## scale (екранних пікселів на піксель шрифту Label3D), depth.
func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if rig == null or not is_inside_tree():
		return out
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return out
	for v: UnitView in _views:
		if not is_instance_valid(v) or v.is_queued_for_deletion() or not v.is_inside_tree():
			continue
		var label_on: bool = v.hp_label_shown()
		var bar_on: bool = v.hp_bar_shown()
		if not label_on and not bar_on:
			continue
		var label: Label3D = v.hp_label()
		var label_rect: Rect2 = UnitScreenBox.part_rect(label, rig)
		var width: float = _font(label).get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, label.font_size).x
		out.append({
			"view": v, "text": label.text, "row": v.hp_bar_layer(),
			"label_shown": label_on, "bar_shown": bar_on,
			"label_rect": label_rect, "bar_rect": UnitScreenBox.part_rect(v.hp_bar(), rig),
			"origin": rig.unproject(label.global_position),
			"scale": label_rect.size.x / width if width > 0.0 else 0.0,
			"depth": camera.global_position.distance_to(label.global_position),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["depth"]) > float(b["depth"]))
	return out


static func _font(label: Label3D) -> Font:
	return label.font if label.font != null else ThemeDB.fallback_font


## Шрифт малювання: той самий, що в Label3D, але грубший. Label3D розтеризує цифри кеглем 32 і стискає
## текстуру з мипмапами — на дошці штрихи виходять ширшими за гострі однопіксельні штрихи кегля 8–12 px,
## і без потовщення число читалося б блідішим, ніж було.
static func _draw_font(label: Label3D) -> Font:
	var base: Font = _font(label)
	if not _bold.has(base):
		var v := FontVariation.new()
		v.base_font = base
		v.variation_embolden = EMBOLDEN
		_bold[base] = v
	return _bold[base]


## Смуги, далі всі обводки, далі всі цифри: три пакети полотна на весь екран. Обводки під усіма цифрами,
## як у Label3D (`outline_render_priority` нижче за пріоритет цифр).
func _draw() -> void:
	var list: Array[Dictionary] = entries()
	var atlas: ImageTexture = bar_atlas()
	var size: Vector2 = Vector2(UnitView._HP_BAR_SIZE)
	for e: Dictionary in list:
		if e["bar_shown"]:
			draw_texture_rect_region(atlas, e["bar_rect"], Rect2(0.0, float(e["row"]) * size.y, size.x, size.y))
	for outline: bool in [true, false]:
		for e: Dictionary in list:
			if e["label_shown"]:
				_draw_text(e, outline)
	draw_set_transform(Vector2.ZERO)


## Кегль — ціле число фізичних пікселів, тож рядок розтеризується на найближчому більшому й стискається на
## решту (<1 px): цифри лишаються різкими, а розмір іде за зумом плавно, без стрибків на кожен піксель кегля.
func _draw_text(e: Dictionary, outline: bool) -> void:
	var label: Label3D = (e["view"] as UnitView).hp_label()
	var font: Font = _draw_font(label)
	var target: float = float(label.font_size) * float(e["scale"])
	if target <= 0.0:
		return
	# Кегль у фізичних пікселях: перетворення малювання шрифт не перерастеризує (`draw_set_transform`
	# не входить в `oversampling`), тож розтеризуємо одразу в розмірі екрана й стискаємо в логічні одиниці.
	var phys: float = get_viewport().get_final_transform().get_scale().x if is_inside_tree() else 1.0
	var fs: int = maxi(1, ceili(target * phys))
	var text: String = e["text"]
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x
	# Label3D центрує рядок (висхідна + низхідна частини) на своїй точці; базова лінія — нижче центру.
	var baseline := Vector2(-w * 0.5, (font.get_ascent(fs) - font.get_descent(fs)) * 0.5)
	var k: float = target / float(fs)
	draw_set_transform(e["origin"], 0.0, Vector2(k, k))
	if outline:
		var o: int = roundi(float(label.outline_size) * OUTLINE_SHARE * float(fs) / float(label.font_size))
		if o > 0:
			draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs, o, label.outline_modulate)
	else:
		draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs, label.modulate)
