class_name GroundOcclusion
extends RefCounted
## Запечене затінення землі: м'які темні плями там, куди не доходить світло неба, — під кронами лісу й
## між ними, біля стін будівель і устоїв мостів, уздовж парканів, під кущами. Під хмарами світло
## розсіяне, і без цього земля лежала рівною заливкою: на River темне кадру не опускалося нижче ~45
## (з 255), а в референсі земля між кронами майже чорна.
##
## Маска — видимість неба, 255 — відкрите поле. Шейдер землі множить на неї альбедо в статичній частині,
## тож вона йде в запечене й у кадрі нічого не коштує. Джерела — лише дані карти й розставлене з них при
## побудові: ні проламаного лісу, ні розчавленого, ні знайденого (§3.5) — маска однакова для всіх гравців.

## Текселів на клітинку: 1 м — тонша за смугу біля стіни (~2 м) і досить груба для CPU.
const PX: int = 8
## Сила кожного джерела. Джерела не множаться: кожне ставить свою глибину поверх слабших, тож де лягає
## кілька, темніє до найсильнішого, а не глибше, — кущ і паркан на галявині в гаю не робили чорної плями.
## Ліс найсильніший: земля між кронами й під ними, видна з камери між окремими деревами, — найтемніше
## місце кадру, як у референсі. Смуга біля стіни темніша за паркан.
const FOREST_K: float = 0.83
## Голе дерево (береза пізньої осені): гілля й підлісок під ним, але небо крізь крону видно.
const BARE_K: float = 0.3
const BLOCK_K: float = 0.55
const FENCE_K: float = 0.3
const PLANT_K: float = 0.5
## Розмиття: стільки разів шар зменшується вдвічі й повертається назад. 2 — пляма згасає за ~0.5–0.6
## клітинки від краю крони чи стіни, тож галявина ширша за ~1.5 клітинки лишається світлою посередині.
const BLUR: int = 2
## Кущ — квадрат зі стороною в таку частку діаметра крони; розмиття робить його круглим.
const PLANT_CORE: float = 0.9
## На сонці пляма зсувається від сонця на стільки клітинок (WeatherRig — глобальна ground_occlusion_shift):
## під кроною й біля стіни темніше з тіньового боку. Під хмарами зсуву нема.
const SUN_SHIFT: float = 0.3


## Видимість неба над світом `size` клітинок, чия клітинка (0, 0) — це клітинка дошки `origin`; L8,
## PX текселів на клітинку, тексель (0, 0) — кут клітинки в (origin − 0.5). Джерела в координатах дошки:
## `crowns` — дерева лісу (x, z, радіус крони): пляма йде за кронами, а не за клітинками, тож узлісся не
## стає прямою вздовж сітки (§8); `blocks` і `fences` — прямокутники XZ, `plants` — кущі й дерева поза лісом,
## `bare` — голі дерева лісу (слабша пляма, BARE_K).
static func visibility(origin: Vector2i, size: Vector2i, crowns: PackedVector3Array, blocks: Array, fences: Array, plants: PackedVector3Array,
		bare: PackedVector3Array = PackedVector3Array()) -> Image:
	var w: int = size.x * PX
	var h: int = size.y * PX
	var out := Image.create(w, h, false, Image.FORMAT_RGBA8)
	out.fill(Color.WHITE)
	if w > 0 and h > 0:
		# Один шар: fill_rect замінює тексель, а не накладає, тож від слабшого до сильнішого — у кожному
		# текселі лишається найсильніше джерело (максимум, а не добуток), і розмиття однакове для всіх.
		var dark := Image.create(w, h, false, Image.FORMAT_RGBA8)
		for c: Vector3 in bare:
			dark.fill_rect(_texels(Rect2(c.x - c.z, c.y - c.z, 2.0 * c.z, 2.0 * c.z), origin), Color(0, 0, 0, BARE_K))
		for r: Rect2 in fences:
			dark.fill_rect(_texels(r, origin), Color(0, 0, 0, FENCE_K))
		for p: Vector3 in plants:
			var half: float = p.z * PLANT_CORE
			dark.fill_rect(_texels(Rect2(p.x - half, p.y - half, 2.0 * half, 2.0 * half), origin), Color(0, 0, 0, PLANT_K))
		for r: Rect2 in blocks:
			dark.fill_rect(_texels(r, origin), Color(0, 0, 0, BLOCK_K))
		for c: Vector3 in crowns:
			dark.fill_rect(_texels(Rect2(c.x - c.z, c.y - c.z, 2.0 * c.z, 2.0 * c.z), origin), Color(0, 0, 0, FOREST_K))
		_soften(dark, BLUR)
		out.blend_rect(dark, Rect2i(0, 0, w, h), Vector2i.ZERO)
	out.convert(Image.FORMAT_L8)
	return out


## Прямокутник у текселях, не тонший за тексель: паркан (5 см) інакше не лягав би зовсім.
static func _texels(r: Rect2, origin: Vector2i) -> Rect2i:
	var a: Vector2 = (r.position - Vector2(origin) + Vector2(0.5, 0.5)) * PX
	var b: Vector2 = (r.end - Vector2(origin) + Vector2(0.5, 0.5)) * PX
	var lo := Vector2i(roundi(a.x), roundi(a.y))
	var hi := Vector2i(maxi(roundi(b.x), lo.x + 1), maxi(roundi(b.y), lo.y + 1))
	return Rect2i(lo, hi - lo)


## Розмиття зменшенням удвічі й назад: кожне зменшення усереднює 2×2, збільшення — білінійне. Усе в C++
## (Image.resize), тож світ River (~50×46 клітинок) розмивається за мілісекунди, а не за секунду циклу.
static func _soften(img: Image, steps: int) -> void:
	var size: Vector2i = img.get_size()
	var sizes: Array[Vector2i] = []
	for k in steps:
		sizes.append(img.get_size())
		img.resize(maxi(1, img.get_width() / 2), maxi(1, img.get_height() / 2), Image.INTERPOLATE_BILINEAR)
	for k in range(steps - 1, -1, -1):
		img.resize(sizes[k].x, sizes[k].y, Image.INTERPOLATE_BILINEAR)
	assert(img.get_size() == size)
