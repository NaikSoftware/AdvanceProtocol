extends GutTest
## Крона поза дротом на кожному зумі гри й у кожній точці кадру. Проєкція тут незалежна від ForestLayer.view_k: справжня
## перспектива камери (Projection з констант IsoCameraRig) і піксельна відстань між кроною й дротом на висоті опори,
## перерахована в тайли вшир. Опорний зум самої просіки (8, верх кадру) пропускав крону, що лягала на дріт на далекому
## зумі в центрі кадру: на крутішому нахилі дріт проєктується ближче до низьких крон за ним.

## Співвідношення сторін кадру телефона (Pixel 10 Pro XL, ландшафт).
const ASPECT: float = 2992.0 / 1344.0
const H: float = 900.0
## Зуми гри від 8 (нижче просіка не дивиться — shortcut у ForestLayer.VIEW_ZOOMS) до найдальшого, кроком 1.
const ZOOMS: Array[float] = [8.0, 9.0, 10.0, 11.0, 12.0, 13.0, 14.0, 15.0, 16.0, 17.0, 18.0, 19.0, 20.0]


## Камера рига, що дивиться в точку `focus`: [Projection, Transform3D вигляду].
static func _cam(zoom: float, focus: Vector2) -> Array:
	var pitch: float = deg_to_rad(lerpf(IsoCameraRig.PITCH_NEAR_DEG, IsoCameraRig.PITCH_FAR_DEG,
			inverse_lerp(IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM, zoom)))
	var d: float = zoom / (2.0 * tan(deg_to_rad(IsoCameraRig.FOV_DEG) * 0.5))
	var yaw := Basis(Vector3.UP, deg_to_rad(IsoCameraRig.YAW_DEGREES))
	var xf := Transform3D(yaw * Basis(Vector3.RIGHT, -pitch), Vector3(focus.x, 0.0, focus.y) + yaw * Vector3(0.0, d * sin(pitch), d * cos(pitch)))
	return [Projection.create_perspective(IsoCameraRig.FOV_DEG, ASPECT, 0.05, 500.0), xf.affine_inverse()]


## Точка світу → пікселі кадру висотою H (квадратний піксель), Vector3.z — чи в кадрі.
static func _px(cam: Array, w: Vector3) -> Vector3:
	return _pv(cam, (cam[1] as Transform3D) * w)


static func _pv(cam: Array, v: Vector3) -> Vector3:
	var c: Vector4 = (cam[0] as Projection) * Vector4(v.x, v.y, v.z, 1.0)
	var n := Vector2(c.x, c.y) / c.w
	return Vector3(n.x * ASPECT * H * 0.5, n.y * H * 0.5, 1.0 if absf(n.x) <= 1.0 and absf(n.y) <= 1.0 and c.w > 0.0 else 0.0)


## Відрізок світу → пікселі, обрізаний площиною перед камерою: кінець за камерою проєкція перевертає. Порожній — увесь позаду.
static func _seg_px(cam: Array, a: Vector3, b: Vector3) -> PackedVector2Array:
	var va: Vector3 = (cam[1] as Transform3D) * a
	var vb: Vector3 = (cam[1] as Transform3D) * b
	const NEAR: float = -0.1
	if va.z > NEAR and vb.z > NEAR:
		return PackedVector2Array()
	if va.z > NEAR:
		va = vb.lerp(va, (NEAR - vb.z) / (va.z - vb.z))
	elif vb.z > NEAR:
		vb = va.lerp(vb, (NEAR - va.z) / (vb.z - va.z))
	var pa: Vector3 = _pv(cam, va)
	var pb: Vector3 = _pv(cam, vb)
	return PackedVector2Array([Vector2(pa.x, pa.y), Vector2(pb.x, pb.y)])


static func _seg(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
		return 0.0
	return minf(minf(a.distance_to(Geometry2D.get_closest_point_to_segment(a, c, d)), b.distance_to(Geometry2D.get_closest_point_to_segment(b, c, d))),
			minf(c.distance_to(Geometry2D.get_closest_point_to_segment(c, a, b)), d.distance_to(Geometry2D.get_closest_point_to_segment(d, a, b))))


## Найменший зазор (тайли вшир) між кроною й дротами на всіх зумах гри, з деревом угорі, посередині й унизу середньої
## вертикалі кадру (краї кадру просіка не бере — ForestLayer.VIEW_ZOOMS). Тіло рослини —
## вертикаль від `foot` до `top`, товщиною r; дріт — на WIRE_HEIGHT між опорами, опора — вертикаль мінус POLE_PAD.
static func camera_gap(p: Vector2, foot: float, top: float, r: float, spans: Array) -> float:
	var fwd := -Vector2(sin(deg_to_rad(IsoCameraRig.YAW_DEGREES)), cos(deg_to_rad(IsoCameraRig.YAW_DEGREES)))
	var side := Vector2(-fwd.y, fwd.x)
	var best: float = INF
	for zoom: float in ZOOMS:
		for t: float in [-0.45, -0.2, 0.0, 0.2, 0.45]:
			for s: float in [0.0]:
				# Фокус зсунутий так, щоб дерево лягло вище/нижче й лівіше/правіше центру кадру.
				var cam: Array = _cam(zoom, p - fwd * t * zoom - side * s * zoom * ASPECT)
				var a: Vector3 = _px(cam, Vector3(p.x, foot, p.y))
				var b: Vector3 = _px(cam, Vector3(p.x, top, p.y))
				if a.z < 0.5 or b.z < 0.5:
					continue
				# Тайл вшир біля основи рослини — одиниця зазору, як у правилі просіки.
				var mid := 0.0
				var ppt: float = Vector2(_px(cam, Vector3(p.x + side.x * 0.5, mid, p.y + side.y * 0.5)).x - _px(cam, Vector3(p.x - side.x * 0.5, mid, p.y - side.y * 0.5)).x,
						_px(cam, Vector3(p.x + side.x * 0.5, mid, p.y + side.y * 0.5)).y - _px(cam, Vector3(p.x - side.x * 0.5, mid, p.y - side.y * 0.5)).y).length()
				var a2 := Vector2(a.x, a.y)
				var b2 := Vector2(b.x, b.y)
				for w: Array in spans:
					var w0: Vector2 = w[0]
					var w1: Vector2 = w[1]
					var wire: PackedVector2Array = _seg_px(cam, Vector3(w0.x, ForestLayer.WIRE_HEIGHT, w0.y), Vector3(w1.x, ForestLayer.WIRE_HEIGHT, w1.y))
					if not wire.is_empty():
						best = minf(best, _seg(a2, b2, wire[0], wire[1]) / ppt - r)
					for q: Vector2 in [w0, w1]:
						var pole: PackedVector2Array = _seg_px(cam, Vector3(q.x, 0.0, q.y), Vector3(q.x, ForestLayer.WIRE_HEIGHT, q.y))
						if not pole.is_empty():
							best = minf(best, _seg(a2, b2, pole[0], pole[1]) / ppt - r - ForestLayer.POLE_PAD)
	return best


## Нижня межа тіла рослини, як у правилі просіки: крона листяного починається з CROWN_FOOT висоти, хвоя сягає землі.
static func _foot(node: String, top: float) -> float:
	return ForestLayer.CROWN_FOOT * top if node.get_slice("_", 0) in ForestLayer.BROADLEAF and top > ForestLayer.LOW_KEEP else 0.0


## Просіка не пропускає жодної крони, що на якомусь зумі гри лягає на дріт: де ForestLayer.screen_gap каже «чисто», камера
## теж бачить зазор (з допуском на крок вибірки кадру). Дерева за дротом і перед ним, високі й нижчі.
func test_screen_gap_is_clear_on_every_zoom() -> void:
	var missed: Array[String] = []
	var checked: int = 0
	# Проліт уздовж осі карти (на екрані — навскіс) і поперек погляду.
	for dir: Vector2 in [Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.7071, -0.7071)]:
		var span: Array = [[Vector2.ZERO, dir * 8.0]]
		for top: float in [0.6, 0.9, 1.2, 1.6]:
			for node: String in ["Spruce_A", "Birch_A"]:
				for along: float in [2.0, 4.0]:
					for off: float in [-4.0, -3.0, -2.0, -1.5, -1.0, -0.7, -0.5, 0.5, 0.7, 1.0, 1.5, 2.0, 3.0]:
						var p: Vector2 = dir * along + Vector2(-dir.y, dir.x) * off
						var r: float = 0.5
						if ForestLayer.screen_gap(p, top, r, span, node) < ForestLayer.CROWN_MARGIN:
							continue
						checked += 1
						var g: float = camera_gap(p, _foot(node, top), top, r, span)
						if g < ForestLayer.CROWN_MARGIN - 0.03:
							missed.append("%s %s h %.1f %s: %.2f impl %.2f" % [dir, node, top, p, g, ForestLayer.screen_gap(p, top, r, span, node)])
	gut.p("\n".join(missed))
	assert_gt(checked, 10, "передумова: є крони, які просіка лишає")
	assert_eq(missed, [] as Array[String], "крона на дроті на якомусь зумі")


## Ялина 1,2 тайла, знижена до половини за дротом: на зумі 20 у центрі кадру дріт лягав їй на крону (~0,46 тайла над
## землею при верху 0,6). Після просіки — або чиста на кожному зумі, або нижча за LOW_KEEP (підлісок лишається).
func test_lowered_spruce_behind_the_wire_is_clear_on_far_zoom() -> void:
	var f := ForestLayer.new()
	f.spans = [[Vector2(0.0, 0.0), Vector2(8.0, -8.0)]]
	f._lib = {"Spruce_A": {"h": 1.2, "half": 0.5}, "Shrub_Hazel": {"h": 0.35, "half": 0.3}}
	var bad: Array[String] = []
	for off: float in [-1.5, -1.2, -1.0, -0.8, -0.7, -0.6, -0.5]:
		var p := Vector2(4.0, -4.0) + Vector2(0.7071, 0.7071) * off
		var e: Dictionary = {"node": "Spruce_A", "pos": p, "r": 0.5, "ground": false, "rgb": Color.WHITE,
				"xf": Transform3D(Basis(), Vector3(p.x, 0.0, p.y))}
		var c: Dictionary = f._cleared(e)
		if c.is_empty():
			continue
		var top: float = float(f._lib[c["node"]]["h"]) * (c["xf"] as Transform3D).basis.get_scale().y
		if top <= ForestLayer.LOW_KEEP:
			continue
		var g: float = camera_gap(p, 0.0, top, float(c["r"]), f.spans)
		if g < ForestLayer.CROWN_MARGIN - 0.03:
			bad.append("%s top %.2f: %.2f" % [p, top, g])
	f.free()
	assert_eq(bad, [] as Array[String], "знижена ялина за дротом лягає на дріт")


## Проліт, що тягнеться за камеру (кільце Ridge: дріт іде далеко за край дошки), не перекидається на екрані: точка за
## камерою не має проєкції, і без відсікання площиною камери проліт за 6 тайлів убік перетинав кадр через кущ 0,27.
## Найближче до куща на екрані — далекий кінець прольоту (убік 6 / глибина спадає з глибиною), тож довгий проліт дає
## рівно той зазор, що й його частина перед камерою.
func test_span_behind_the_camera_does_not_wrap_onto_the_plant() -> void:
	var fwd: Vector2 = ForestLayer._view_fwd()
	var side := Vector2(-fwd.y, fwd.x)
	var p := Vector2(30.0, 12.0)
	var far_end: Vector2 = p + side * 6.0 + fwd * 40.0
	var long_gap: float = ForestLayer.screen_gap(p, 0.27, 0.3, [[p + side * 6.0 - fwd * 40.0, far_end]], "Shrub_Thorn")
	var front_gap: float = ForestLayer.screen_gap(p, 0.27, 0.3, [[p + side * 6.0 - fwd * 2.0, far_end]], "Shrub_Thorn")
	assert_gt(front_gap, 0.5, "передумова: кущ за 6 тайлів від дроту вільний")
	assert_almost_eq(long_gap, front_gap, 1e-4, "частина прольоту за камерою лягла на кущ")


## На справжніх картах (сезон — як у бою) жодна крона дошки вища за LOW_KEEP не лягає на дріт на жодному зумі гри.
func test_no_board_crown_on_a_wire_on_any_zoom(p = use_parameters(["river", "ridge", "crossroads"])) -> void:
	var m: MapData = load("res://maps/%s.tres" % p) as MapData
	var view: BoardView = (load("res://game/battle/board_view.tscn") as PackedScene).instantiate()
	add_child(view)
	view.ring_map = m
	view.surface = m.surface
	view.relief_seed = m.name_key.hash()
	view.season = BattleLook.for_map_path(m.resource_path).season
	view.build(m.to_board())
	var f: ForestLayer = view.forest()
	var bad: Array[String] = []
	var near: int = 0
	for e: Dictionary in f.board_plan:
		if e["ground"] or not f._lib.has(e["node"]):
			continue
		var top: float = float(f._lib[e["node"]]["h"]) * (e["xf"] as Transform3D).basis.get_scale().y
		if top <= ForestLayer.LOW_KEEP or f._ground_gap(e["pos"]) > 5.0:
			continue
		near += 1
		var g: float = camera_gap(e["pos"], _foot(e["node"], top), top, float(e["r"]), f.spans)
		if g < ForestLayer.CROWN_MARGIN - 0.03:
			bad.append("%s %s h %.2f: %.2f impl %.2f" % [e["node"], e["pos"], top, g, ForestLayer.screen_gap(e["pos"], top, float(e["r"]), f.spans, e["node"])])
	view.free()
	gut.p("%s: крон за 5 тайлів від прольоту %d\n%s" % [p, near, "\n".join(bad)])
	assert_gt(near, 0, "%s: передумова — біля прольотів є крони" % p)
	assert_eq(bad, [] as Array[String], "%s: крона на дроті" % p)
