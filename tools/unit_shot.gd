extends Node
## Знімає модель юніта на справжньому екрані бою: дві моделі й коробка-заступник поруч для
## масштабу, на зумі 6 (найближчий), 8 і 20 (найдальший), і чотири кадри руху на зумі 8, поки один танк
## їде на тайл уперед (гусениці й колеса мають крутитися). Кадри тримаються в пам'яті й пишуться
## в кінці (save_png блокує ~1 с). Не входить у гру.
## Запуск (вікно, не --headless):
##   $GODOT --path . res://tools/unit_shot.tscn -- <out_dir> <map> <type_id> [tag]
## Шостий аргумент pair=<type_b>:<facing> ставить type_id і type_b на сусідні тайли носом до носа
## (facing 0 — уздовж осі, 1 — по діагоналі) і знімає лише два зуми: чи не залазить ствол у сусіда.
## Шостий аргумент lineup ставить чотири танки справжніми юнітами трьох гравців (смуги HP у кольорі
## власника) і знімає один кадр на найближчому зумі; type_id тоді ігнорується.
## Сьомий аргумент set=N у звичайному режимі бере моделі набору N.
## Шостий аргумент gate [set=N] (його запускає tools/unit_contrast_gate.py) знімає модель типу type_id на найдальшому зумі на різних ґрунтах і біля
## лісу, кожне місце двома кадрами — з моделлю (_m), без (_e) і з моделлю суцільним пурпуром (_k, маска контуру) для ΔE.
## Шостий аргумент real [set=N] ставить як справжні юніти зі смугами HP польову гармату, гаубицю,
## інженерну машину й важкий танк на найближчому й найдальшому зумі. З set=N усі чотири
## належать гравцеві з набором N (без нього — власники 0, 1, 2), а відділення гравця 0 розвідує
## для них ґрунт. Група стоїть на полі, дорозі чи узвишші, не на краю карти й не ближче за
## клітинку до води. Змінні середовища:
##   SHOT_GROUND=meadow|plough — луг чи рілля під першими двома юнітами групи (помилка, якщо
##     такого місця нема), а поруч, на клітинку навколо, немає будівель і руїн. Без неї група
##     стоїть на будь-якому полі, далі за клітинку від лісу й за дві від будівель.
##   SHOT_GROUND_CELLS=1|2 — скільки перших юнітів групи вимагають цієї поверхні (типово 2).
##     Лише разом із SHOT_GROUND; на River двох клітинок ріллі поруч нема, тож там 1.
##   SHOT_ENGINEERS=1 — замість гармат і танка інженерні машини наборів 0, 1, 2 поруч із
##     середнім танком; несумісна з set=N і SHOT_PAIR.
##   SHOT_PAIR=1 — лише інженерна машина й середній танк набору N (потрібен set=N), клітинки через
##     дві.
##   SHOT_ZOOMS=8,20 — зуми кадрів між найближчим і найдальшим (типово обидва крайні).
##   SHOT_NO_HP=1 — без смуг і чисел HP, щоб судити про силует.
## Шостий аргумент spin [set=N] ставить одну модель типу type_id нерухомо на найближчому зумі й знімає три кадри (_s0, _s1, _s2): перші два
## з однаковим `travel` (контроль), третій — на пів радіуса колеса далі; між ними мають змінитися лише колеса.
## Шостий аргумент rear [set=N] ставить чотири танки набору N (важкий, середній, винищувач, легкий) у ряд через тайл,
## самими моделями без смуг HP (смуга ховає ствол сусіда), і знімає на зумі 6 два кадри: тилом до камери (_f0) і носом до неї (_f4).
## Шостий аргумент sets ставить ті самі чотири танки для кожного з трьох гравців: рядки — набори
## (власники 0, 1, 2), стовпці — ролі (важкий, середній, винищувач, легкий); кадри на найближчому й найдальшому зумі, type_id ігнорується.
## Шостий аргумент lod [set=N] знімає грубі рівні моделей набору N на зумах 8–20: кадр як у грі, лише повні сітки,
## лише половина й лише найгрубші рівні, плюс вирізки кожного юніта в рідних пікселях (див. `_lod_sweep`);
## SHOT_LOD_FLEET=1 чи 2 — перша чи друга п'ятірка техніки набору на зумах 12, 16 і 20; SHOT_LOD_TRAVEL=<тип> —
## одна гармата набору в похідному положенні на тих самих зумах.

const WINDOW: Vector2i = Vector2i(1600, 900)
const SETTLE_FRAMES: int = 60
## Скільки триває проїзд на один тайл і коли знімати кадри руху (чотири, у справжній швидкості).
const MOVE_SEC: float = 1.2
const MOVE_SHOTS: Array[float] = [0.2, 0.5, 0.8, 1.1]


func _ready() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 3:
		push_error("unit_shot: <out_dir> <map> <type_id> [tag]")
		get_tree().quit(1)
		return
	var out: String = a[0]
	var tag: String = a[3] if a.size() > 3 else a[1]
	var type_id: int = int(a[2])
	DirAccess.make_dir_recursive_absolute(out)
	get_window().size = WINDOW
	var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	var map := load("res://maps/%s.tres" % a[1]) as MapData
	if a.size() > 5 and a[5] == "lineup":
		await _lineup(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "real":
		await _real(screen, map, out, tag, int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else -1)
		return
	if a.size() > 5 and a[5] == "lod":
		await _lod_sweep(screen, map, out, tag, int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else 0)
		return
	if a.size() > 5 and a[5] == "sets":
		await _sets(screen, map, out, tag, a.size() > 6 and a[6] == "forest", a.size() > 6 and a[6] == "sel")
		return
	if a.size() > 5 and a[5] == "squads":
		await _squads(screen, map, out, tag, int(a[6].substr(6)) if a.size() > 6 and a[6].begins_with("owner=") else 0)
		return
	if a.size() > 5 and a[5] == "facings":
		await _facings(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "walk":
		await _walk(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "walkseq":
		await _walk_seq(screen, map, out, tag, type_id, int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else 0)
		return
	if a.size() > 5 and a[5] == "squads_forest":
		await _squads_forest(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "forest_n2":
		await _forest_n2(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "forest_deep":
		await _forest_deep(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "fall":
		await _fall(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "guns_bridge":
		await _guns_bridge(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "guns_dead":
		await _guns_dead(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "squad_bridge":
		await _squad_bridge(screen, map, out, tag, int(a[6].substr(9)) if a.size() > 6 and a[6].begins_with("standing=") else 0)
		return
	if a.size() > 5 and a[5] == "bridge_seq":
		await _bridge_seq(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "shore":
		await _shore(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "spots":
		await _spots(screen, map, out, tag)
		return
	if a.size() > 5 and a[5] == "fleet":
		await _fleet(screen, map, out, tag, int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else 0)
		return
	if a.size() > 5 and a[5] == "rear":
		var rset: int = int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else 0
		await _rear(screen, map, out, tag, rset)
		return
	if a.size() > 5 and a[5] == "spin":
		await _spin(screen, map, out, tag, type_id, int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else 0)
		return
	if a.size() > 5 and a[5] == "gate":
		var gset: int = int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else 0
		# zoom=<z>: відділення міряються на найближчому, бо на найдальшому боєць — 2 × 6 пікселів
		var gzoom: float = float(a[7].substr(5)) if a.size() > 7 and a[7].begins_with("zoom=") else IsoCameraRig.MAX_ZOOM
		await _gate(screen, map, out, tag, type_id, gset, gzoom)
		return
	screen.setup(map, 2, 1)
	var cell := _field_near_centre(map)
	if a.size() > 5 and a[5].begins_with("pair="):
		var pv: PackedStringArray = a[5].substr(5).split(":")
		var f: int = int(pv[1])
		var ahead: Vector2i = Vector2i(0, -1) if f == 0 else Vector2i(1, -1)
		_place(UnitSilhouettes.build_merged(type_id), cell, f)
		_place(UnitSilhouettes.build_merged(int(pv[0])), cell + ahead, f + 4)
		var prig: IsoCameraRig = screen.get_node("%CameraRig")
		for fr in SETTLE_FRAMES:
			await get_tree().process_frame
		prig.center_on(cell)
		var pshots: Array = []
		for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
			prig.zoom_by(z / prig.zoom_level)
			for fr in SETTLE_FRAMES:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			pshots.append(["%s/%s_z%d.png" % [out, tag, int(z)], get_viewport().get_texture().get_image()])
		for ps: Array in pshots:
			(ps[1] as Image).save_png(ps[0])
		print("UNIT pair %s at %s: %d frames" % [a[5], cell, pshots.size()])
		get_tree().quit()
		return
	var set_id: int = int(a[6].substr(4)) if a.size() > 6 and a[6].begins_with("set=") else 0
	# Перша модель дивиться на північ, друга — на південний схід, коробка-заступник — ліворуч.
	# SHOT_FACING (0..7) повертає першу модель, друга лишається на три сектори далі: так знімають і «носом до камери»
	var f0: int = int(OS.get_environment("SHOT_FACING"))
	_place(UnitSilhouettes.build_merged(type_id, -1, set_id), cell, f0)
	_place(UnitSilhouettes.build_merged(type_id, -1, set_id), cell + Vector2i(1, 0), (f0 + 3) % 8)
	_place(UnitSilhouettes.build(type_id), cell + Vector2i(-1, 0), 0)
	var mover: Node3D = UnitSilhouettes.build_merged(type_id, -1, set_id)
	_place(mover, cell + Vector2i(0, 2), 0)
	print("UNIT placed at %s" % cell)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(cell + Vector2i(0, 1))
	var shots: Array = []
	for z: float in [IsoCameraRig.MIN_ZOOM, 8.0, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots.append(["%s/%s_z%d.png" % [out, tag, int(z)], get_viewport().get_texture().get_image()])
	rig.zoom_by(8.0 / rig.zoom_level)
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	# Проїзд: вузол рухається на тайл до -Z, `travel` — пройдений шлях, як у UnitView.
	var hull := mover.get_node("Hull") as GeometryInstance3D
	var start: Vector3 = mover.position
	var t0: int = Time.get_ticks_usec()
	var next: int = 0
	while true:
		await get_tree().process_frame
		var el: float = float(Time.get_ticks_usec() - t0) / 1e6
		var k: float = clampf(el / MOVE_SEC, 0.0, 1.0)
		mover.position = start + Vector3(0.0, 0.0, -k)
		mover.position.y = _ground(mover.position)
		hull.set_instance_shader_parameter("travel", k)
		if next < MOVE_SHOTS.size() and el >= MOVE_SHOTS[next]:
			await RenderingServer.frame_post_draw
			shots.append(["%s/%s_move%d.png" % [out, tag, next], get_viewport().get_texture().get_image()])
			print("UNIT move shot %d at %.2f s, travel %.3f" % [next, el, k])
			next += 1
		if k >= 1.0:
			break
	for s: Array in shots:
		(s[1] as Image).save_png(s[0])
	print("UNIT %s type %d cell %s: %d frames" % [a[1], type_id, cell, shots.size()])
	get_tree().quit()


func _place(n: Node3D, cell: Vector2i, facing: int) -> void:
	add_child(n)
	n.position = IsoCameraRig.cell_to_world(cell)
	n.rotation.y = -float(facing) * PI / 4.0
	n.position.y = _ground(n.position)


## Найвища точка рельєфу під кутами тайла навколо центру: модель не тоне в схилі.
func _ground(p: Vector3) -> float:
	var th: TerrainHeight = TerrainHeight.active
	if th == null:
		return 0.0
	var y: float = th.at(p.x, p.z)
	for d: Vector2 in [Vector2(-0.25, -0.45), Vector2(0.25, -0.45), Vector2(-0.25, 0.45), Vector2(0.25, 0.45)]:
		y = maxf(y, th.at(p.x + d.x, p.z + d.y))
	return y


## Найближча до центру клітинка поля, у якої поле й три сусіди праворуч, ліворуч і нижче.
## `field_only`: без щабля з дорогою; не знайшовши, повертає (−1, −1).
func _field_near_centre(map: MapData, near_forest: bool = false, need: Array[Vector2i] = [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 1)], clear: Array[Vector2i] = [], field_only: bool = false) -> Vector2i:
	var c := Vector2i(map.width / 2, map.height / 2)
	var no_water: Array[int] = [Terrain.Kind.WATER, Terrain.Kind.BRIDGE, Terrain.Kind.BRIDGE_DESTROYED]
	# Щаблі від суворого до м'якого: юніти — на полі, довкола (`clear`) ні лісу, ні забудови, ні води (крони й стіни
	# налазять на сусідню клітинку, а вода біля відділення — це вже не поле, і кадр міряв би тон на річці); далі
	# дозволено ліс і забудову довкола; далі юніти й на дорозі. Вода довкола не дозволена ніколи.
	var stages: Array = [[[Terrain.Kind.FIELD], no_water + [Terrain.Kind.FOREST, Terrain.Kind.BUILDING]],
		[[Terrain.Kind.FIELD], no_water], [[Terrain.Kind.FIELD, Terrain.Kind.ROAD], no_water]]
	if field_only:
		stages.pop_back()
	for stage: Array in stages:
		var best := Vector2i(-1, -1)
		var best_d: int = 1 << 30
		for y in map.height:
			for x in map.width:
				var ok: bool = true
				for d: Vector2i in need:
					var q := Vector2i(x, y) + d
					if q.x < 0 or q.y < 0 or q.x >= map.width or q.y >= map.height or not (map.tiles[q.y * map.width + q.x] in stage[0]):
						ok = false
				for d: Vector2i in clear:
					var q := Vector2i(x, y) + d
					if q.x >= 0 and q.y >= 0 and q.x < map.width and q.y < map.height and map.tiles[q.y * map.width + q.x] in stage[1]:
						ok = false
				if ok and near_forest:
					# Поле з лісом за 3-4 клітинки: край лісу в кадрі разом із юнітами.
					ok = false
					for fy in range(maxi(0, y - 4), mini(map.height, y + 5)):
						for fx in range(maxi(0, x - 4), mini(map.width, x + 5)):
							if map.tiles[fy * map.width + fx] == Terrain.Kind.FOREST and maxi(absi(fx - x), absi(fy - y)) >= 3:
								ok = true
				var dd: int = (x - c.x) * (x - c.x) + (y - c.y) * (y - c.y)
				if ok and dd < best_d:
					best_d = dd
					best = Vector2i(x, y)
		if best.x >= 0:
			return best
	if field_only:
		return Vector2i(-1, -1)
	push_error("unit_shot: на карті нема поля під потрібні клітинки, беру середину")
	return c


## Найближча до центру клітинка поля, праворуч і ліворуч від якої є ще по `half` клітинок поля (рядок завширшки 2*half + 1).
func _field_row_near_centre(map: MapData, width: int) -> Vector2i:
	var half: int = width / 2
	var c := Vector2i(map.width / 2, map.height / 2)
	var best := c
	var best_d: int = 1 << 30
	for y in range(1, map.height - 1):
		for x in range(half, map.width - half):
			var ok: bool = true
			for dx in range(-half, half + 1):
				if map.tiles[y * map.width + x + dx] != Terrain.Kind.FIELD:
					ok = false
			var dd: int = (x - c.x) * (x - c.x) + (y - c.y) * (y - c.y)
			if ok and dd < best_d:
				best_d = dd
				best = Vector2i(x, y)
	if best_d == 1 << 30:
		push_error("unit_shot: на мапі немає рядка з %d клітинок поля, танки стануть у центрі на будь-якій місцевості" % width)
	return best


## Важкий і легкий — гравець 1, середній — 2, винищувач — 3; гравець 1 активний і бачить усіх поруч.
func _lineup(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	# копія без шляху взяла б типовий вигляд бою, а не погоду й сезон цієї карти
	m.take_over_path(map.resource_path)
	var c := _field_near_centre(m)
	m.spawns = [
		{"type_id": 8, "owner": 0, "pos": c + Vector2i(-1, 0), "facing": 0},
		{"type_id": 5, "owner": 1, "pos": c, "facing": 0},
		{"type_id": 6, "owner": 2, "pos": c + Vector2i(1, 0), "facing": 0},
		{"type_id": 7, "owner": 0, "pos": c + Vector2i(1, 1), "facing": 0},
	]
	screen.setup(m, 3, 1)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(c + Vector2i(0, 0))
	rig.zoom_by(IsoCameraRig.MIN_ZOOM / rig.zoom_level)
	for f in SETTLE_FRAMES * 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s_z%d.png" % [out, tag, int(IsoCameraRig.MIN_ZOOM)])
	print("UNIT lineup at %s" % c)
	get_tree().quit()


## Шостий аргумент guns_bridge: польова гармата й гаубиця на двох клітинках мосту, напрям —
## SHOT_FACING. На мосту гармати стоять у похідному положенні: станини зведені, розрахунок — перед
## лафетом. SHOT_SET=N — гармати гравця з набором N (без неї набори 0 і 1).
func _guns_bridge(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var c := Vector2i(m.width / 2, m.height / 2)
	var bridge: Array[Vector2i] = []
	for y in m.height:
		for x in m.width:
			if m.tiles[y * m.width + x] == Terrain.Kind.BRIDGE:
				bridge.append(Vector2i(x, y))
	bridge.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return (p - c).length_squared() < (q - c).length_squared())
	var f0: int = int(OS.get_environment("SHOT_FACING"))
	# SHOT_SET=N — обидві гармати гравця з набором N (гравець 0 бачить їх, бо ґрунт під ними
	# розвіданий)
	var set_id: int = int(OS.get_environment("SHOT_SET")) if OS.get_environment("SHOT_SET") != "" else -1
	m.spawns = [
		{"type_id": 9, "owner": maxi(set_id, 0), "pos": bridge[0], "facing": f0},
		{"type_id": 10, "owner": maxi(set_id, 0) if set_id >= 0 else 1, "pos": bridge[1], "facing": f0},
	]
	screen.setup(m, 3 if set_id >= 0 else 2, 1)
	if set_id > 0:
		MatchService.state.vision[0].reveal(bridge[0])
		MatchService.state.vision[0].reveal(bridge[1])
		screen._rebuild_units_for_active_player(true)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(bridge[0])
	# SHOT_NOCREW — без розрахунку (близнюк кадру: за різницею видно, скільки бійців видно)
	if OS.get_environment("SHOT_NOCREW") != "":
		for n: Node in screen.find_children("Crew", "MeshInstance3D", true, false):
			(n as MeshInstance3D).visible = false
	for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_z%d.png" % [out, tag, int(z)])
	print("UNIT guns_bridge at %s %s" % [bridge[0], bridge[1]])
	get_tree().quit()


## Шостий аргумент guns_dead: польова гармата й гаубиця гравця з набором SHOT_SET (1 чи 2) на полі,
## напрям — SHOT_FACING. По одному танку гравця 0 добиває кожну справжнім пострілом (у гармат
## лишається 1 HP): уламок і тіла розрахунку лягають, як у грі. Кадри `<tag>_z<зум>.png` з тілами й
## `<tag>_nobodies_z<зум>.png` без них.
func _guns_dead(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var set_id: int = int(OS.get_environment("SHOT_SET"))
	var facing: int = int(OS.get_environment("SHOT_FACING"))
	var rel: Array[Vector2i] = [Vector2i(-2, 0), Vector2i(0, 0), Vector2i(2, 0), Vector2i(-2, 2), Vector2i(2, 2)]
	var c: Vector2i = _group_origin(m, rel, -1)
	if set_id < 1 or c.x < 0:
		push_error("unit_shot: guns_dead — SHOT_SET 1 чи 2 і місце на полі")
		get_tree().quit(1)
		return
	m.spawns = [
		{"type_id": 9, "owner": set_id, "pos": c + Vector2i(-1, 0), "facing": facing},
		{"type_id": 10, "owner": set_id, "pos": c + Vector2i(1, 0), "facing": facing},
		{"type_id": 5, "owner": 0, "pos": c + Vector2i(-2, 2), "facing": 0},
		{"type_id": 5, "owner": 0, "pos": c + Vector2i(2, 2), "facing": 0},
	]
	screen.setup(m, 3, 1)
	var state: BattleState = MatchService.state
	for cell: Vector2i in [c + Vector2i(-1, 0), c + Vector2i(1, 0)]:
		state.vision[0].reveal(cell)
	screen._rebuild_units_for_active_player(true)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(c)
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	var guns: Array[Unit] = [state.unit_at(c + Vector2i(-1, 0)), state.unit_at(c + Vector2i(1, 0))]
	var tanks: Array[Unit] = [state.unit_at(c + Vector2i(-2, 2)), state.unit_at(c + Vector2i(2, 2))]
	for i in 2:
		guns[i].hp = 1
		print("UNIT guns_dead fire %d: '%s'" % [i, MatchService.submit(FireCommand.create(tanks[i].id, guns[i].id))])
		# другий постріл — після того, як вигляд дограв події першого: інакше його уламок не
		# з'являється
		var t1: int = Time.get_ticks_msec()
		while Time.get_ticks_msec() - t1 < 3000:
			await get_tree().process_frame
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4000:
		await get_tree().process_frame
	var wreck_layer: WreckLayer = screen._wreck_layer
	var shots: Dictionary = {}
	for z: float in [IsoCameraRig.MIN_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
		for mi: MultiMeshInstance3D in wreck_layer.fallen_meshes():
			mi.visible = false
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_nobodies_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	print("UNIT guns_dead at %s: bodies %d, wrecks %d" % [c, state.bodies.size(), state.wrecks.size()])
	get_tree().quit()


## Найближче до центру карти місце `p`, де кожна клітинка групи (`p + rel`) — поле, дорога чи
## узвишшя, не на краю карти, а в радіусі клітинки довкола неї немає води. Без `surface` ще й
## немає лісу в радіусі клітинки та будівель і руїн у радіусі двох. З `surface >= 0` немає
## будівель і руїн у радіусі клітинки (дах не накриває юніта), а перші `ground_cells` клітинок
## групи ще й цієї поверхні, з полем на чотири боки. `Vector2i(-1, -1)` — місця нема.
func _group_origin(m: MapData, rel: Array[Vector2i], surface: int, ground_cells: int = 2) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d: int = 1 << 30
	for y in range(4, m.height - 4):
		for x in range(4, m.width - 4):
			var p := Vector2i(x, y)
			var ok: bool = true
			for off: Vector2i in rel:
				var q: Vector2i = p + off
				if q.x < 1 or q.y < 1 or q.x >= m.width - 1 or q.y >= m.height - 1:
					ok = false
					break
				if not m.tiles[q.y * m.width + q.x] in [Terrain.Kind.FIELD, Terrain.Kind.ROAD, Terrain.Kind.HILL]:
					ok = false
					break
				for dy in range(-2, 3):
					for dx in range(-2, 3):
						var nb: Vector2i = q + Vector2i(dx, dy)
						if nb.x < 0 or nb.y < 0 or nb.x >= m.width or nb.y >= m.height:
							ok = false
							continue
						var kind: int = m.tiles[nb.y * m.width + nb.x]
						var near: bool = absi(dx) <= 1 and absi(dy) <= 1
						if near and kind == Terrain.Kind.WATER:
							ok = false
						elif surface < 0 and near and kind == Terrain.Kind.FOREST:
							ok = false
						elif kind in [Terrain.Kind.BUILDING, Terrain.Kind.RUBBLE] and (near or surface < 0):
							ok = false
			if ok and surface >= 0:
				# перші клітинки групи стоять на цій поверхні
				for gi in ground_cells:
					var g: Vector2i = p + rel[gi]
					if m.surface_at(g) != surface:
						ok = false
					for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var s: Vector2i = g + dir
						if m.tiles[s.y * m.width + s.x] != Terrain.Kind.FIELD:
							ok = false
			var d: int = (p - Vector2i(m.width / 2, m.height / 2)).length_squared()
			if ok and d < best_d:
				best_d = d
				best = p
	return best


## Справжні юніти (смуги HP, крони, ґрунт карти) на найближчому й найдальшому зумі: остаточна
## перевірка впізнаваності гармат і інженерних машин — разом із розрахунком, не окрема модель.
## Режими й змінні середовища описані в заголовку файлу.
func _real(screen: BattleScreen, map: MapData, out: String, tag: String, set_id: int = -1) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var engineers: bool = OS.get_environment("SHOT_ENGINEERS") != ""
	var pair: bool = OS.get_environment("SHOT_PAIR") != ""
	if (engineers and set_id >= 0) or (engineers and pair) or (pair and set_id < 0):
		push_error("unit_shot: SHOT_ENGINEERS не сполучається з set=N і SHOT_PAIR; SHOT_PAIR потребує set=N")
		get_tree().quit(1)
		return
	var ground: String = OS.get_environment("SHOT_GROUND")
	if not ground in ["", "meadow", "plough"]:
		push_error("unit_shot: SHOT_GROUND — meadow або plough, а не %s" % ground)
		get_tree().quit(1)
		return
	var surface: int = -1
	if ground != "":
		surface = MapData.FieldSurface.PLOUGHED if ground == "plough" else MapData.FieldSurface.MEADOW
	# type_id, власник, зсув від `p`: сусіди через клітинку,
	# щоб смуги HP не лягали на відвал чи плуг
	var plan: Array = []
	var cam := Vector2i(2, 1)
	if pair:
		plan = [[11, set_id, Vector2i(0, 0)], [5, set_id, Vector2i(3, 0)]]
		cam = Vector2i(1, 1)
	elif engineers:
		plan = [[11, 0, Vector2i(0, 0)], [11, 1, Vector2i(2, 0)], [11, 2, Vector2i(4, 0)], [5, 0, Vector2i(2, 2)]]
	else:
		# set=N: усі чотири юніти гравця з набором N, тож гармати й
		# інженерна машина — з цього набору
		var o: Array[int] = [0, 1, 2, 0]
		if set_id >= 0:
			o = [set_id, set_id, set_id, set_id]
		plan = [[9, o[0], Vector2i(0, 0)], [10, o[1], Vector2i(2, 0)], [11, o[2], Vector2i(4, 0)], [8, o[3], Vector2i(2, 2)]]
	# відділення гравця 0 розвідує ґрунт під чужими юнітами: активний гравець 0, а їх ховає туман
	var spotter: bool = set_id > 0 or engineers
	var rel: Array[Vector2i] = []
	for e: Array in plan:
		rel.append(e[2])
	if spotter:
		rel.append(Vector2i(2, 3) if not pair else Vector2i(1, 2))
	var cells_text: String = OS.get_environment("SHOT_GROUND_CELLS")
	var cells: int = 2
	if cells_text != "":
		if ground == "" or not cells_text.is_valid_int() or int(cells_text) < 1 or int(cells_text) > 2:
			push_error("unit_shot: SHOT_GROUND_CELLS — 1 або 2 і лише разом із SHOT_GROUND, а не %s" % cells_text)
			get_tree().quit(1)
			return
		cells = int(cells_text)
	var p: Vector2i = _group_origin(m, rel, surface, cells)
	if p.x < 0:
		push_error("unit_shot: нема місця під групу юнітів: поле, дорога чи узвишшя не на краю карти й без води, лісу чи будівель поруч (SHOT_GROUND=%s, SHOT_GROUND_CELLS=%d)" % [ground, cells])
		get_tree().quit(1)
		return
	m.spawns = []
	for e: Array in plan:
		m.spawns.append({"type_id": e[0], "owner": e[1], "pos": p + (e[2] as Vector2i), "facing": 0})
	if spotter:
		m.spawns.append({"type_id": 0, "owner": 0, "pos": p + rel[rel.size() - 1], "facing": 0})
	var zooms: Array[float] = [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]
	if OS.get_environment("SHOT_ZOOMS") != "":
		zooms = []
		for s: String in OS.get_environment("SHOT_ZOOMS").split(","):
			var z: float = float(s)
			if z < IsoCameraRig.MIN_ZOOM or z > IsoCameraRig.MAX_ZOOM:
				push_error("unit_shot: SHOT_ZOOMS поза %s..%s: %s" % [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM, s])
				get_tree().quit(1)
				return
			zooms.append(z)
	screen.setup(m, 3, 1)
	var no_hp: bool = OS.get_environment("SHOT_NO_HP") != ""
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(p + cam)
	for z: float in zooms:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		if no_hp:
			# смугу й число малює 2D-шар екрана; Label3D — вузол стану кожного вигляду,
			# вигляди перестворюються, тож ховаємо щоразу
			screen._hp_overlay.visible = false
			for view: Node in screen.find_children("*", "UnitView", true, false):
				(view as UnitView)._hp_label.visible = false
		# SHOT_NOCREW — без розрахунку гармат: близнюк кадру, за різницею видно, скільки бійців стоїть
		if OS.get_environment("SHOT_NOCREW") != "":
			for n: Node in screen.find_children("Crew", "MeshInstance3D", true, false):
				(n as MeshInstance3D).visible = false
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_z%d.png" % [out, tag, int(z)])
	print("UNIT real at %s" % p)
	get_tree().quit()


## Грубі рівні моделей (LOD) на зумах 8, 10, 12, 16 і 20: важкий танк, польова гармата з розрахунком, стрілецьке
## відділення й бронеавто набору N, справжніми юнітами без смуг HP. На кожному зумі три кадри: як у грі (`_lod`),
## лише повні сітки (`_full`, поріг LOD вікна 0) і лише найгрубші рівні (`_coarse`), а з кожного ще вирізки
## юнітів у рідних пікселях (`<tag>_<тип>_z<зум>_<вид>.png`), без збільшення. Поріг міняє лише вікно знімка,
## не налаштування проєкту. `_lod_turn` і `_full_turn` — ті самі кадри з проїханим шляхом: різниця з `_lod` —
## лише колеса й траки.
func _lod_sweep(screen: BattleScreen, map: MapData, out: String, tag: String, set_id: int) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var plan: Array = [[8, Vector2i(0, 0)], [9, Vector2i(2, 0)], [0, Vector2i(0, 2)], [2, Vector2i(2, 2)]]
	# Чужі юніти ховає туман: відділення гравця 0 розвідує ґрунт, коли набір — не його.
	var spotters: Array[Vector2i] = [Vector2i(4, 1)]
	var centre := Vector2i(1, 1)
	var views: Array = [[8.0, Vector2i.ZERO, "z8"], [10.0, Vector2i.ZERO, "z10"], [12.0, Vector2i.ZERO, "z12"], [16.0, Vector2i.ZERO, "z16"], [20.0, Vector2i.ZERO, "z20"], [8.0, Vector2i(4, 4), "z8top"]]
	# SHOT_LOD_FLEET=1 чи 2: перша чи друга п'ятірка техніки набору (`FLEET_TYPES`) через клітинку, лише зуми
	# 12, 16 і 20 (десять одразу не вміщує жодна карта)
	var fleet: int = int(OS.get_environment("SHOT_LOD_FLEET")) if OS.get_environment("SHOT_LOD_FLEET") != "" else 0
	if fleet > 0:
		plan = []
		var cells: Array[Vector2i] = [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(0, 2), Vector2i(2, 2)]
		for i in cells.size():
			plan.append([FLEET_TYPES[(fleet - 1) * 5 + i], cells[i]])
		spotters = [Vector2i(1, 1), Vector2i(3, 1)]
		centre = Vector2i(2, 1)
		views = [[12.0, Vector2i.ZERO, "z12"], [16.0, Vector2i.ZERO, "z16"], [20.0, Vector2i.ZERO, "z20"]]
	# SHOT_LOD_TRAVEL=<тип>: одна гармата набору в похідному положенні (як на мосту), зуми 12, 16 і 20
	var travel_type: int = int(OS.get_environment("SHOT_LOD_TRAVEL")) if OS.get_environment("SHOT_LOD_TRAVEL") != "" else -1
	if travel_type >= 0:
		plan = [[travel_type, Vector2i.ZERO]]
		spotters = [Vector2i(1, 1)]
		centre = Vector2i.ZERO
		views = [[12.0, Vector2i.ZERO, "z12"], [16.0, Vector2i.ZERO, "z16"], [20.0, Vector2i.ZERO, "z20"]]
	var rel: Array[Vector2i] = []
	for e: Array in plan:
		rel.append(e[1])
	if set_id != 0:
		rel.append_array(spotters)
	var p: Vector2i = _group_origin(m, rel, -1)
	if p.x < 0:
		push_error("unit_shot: нема місця під групу юнітів на цій карті")
		get_tree().quit(1)
		return
	m.spawns = []
	for e: Array in plan:
		# у кожного набору свій напрям: світло на гранях і шви атласу лягають інакше
		m.spawns.append({"type_id": e[0], "owner": set_id, "pos": p + (e[1] as Vector2i), "facing": 1 + 2 * set_id})
	if set_id != 0:
		for sp: Vector2i in spotters:
			m.spawns.append({"type_id": 0, "owner": 0, "pos": p + sp, "facing": 0})
	screen.setup(m, 3, 1)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	if travel_type >= 0:
		# Похідне положення ставить лише настил мосту: тут ті самі сітки підставлено в готовий вигляд.
		for node: Node in screen.find_children("*", "UnitView", true, false):
			var view := node as UnitView
			if view._type_id != travel_type or view._owner != set_id:
				continue
			var hull := view.find_child("Hull", true, false) as MeshInstance3D
			hull.mesh = UnitSilhouettes.travel_mesh(travel_type, set_id)
			hull.material_override = UnitSilhouettes.model_material(travel_type, set_id, true)
			var crew := view.find_child("Crew", true, false) as MeshInstance3D
			if crew != null:
				crew.mesh = UnitSilhouettes.crew_mesh(travel_type, set_id, true)
		for f in 3:
			await get_tree().process_frame
	var shots: Array = []  ## [шлях, Image]
	# `z8top`: група біля верхнього краю кадру на зумі 8 — там вона далі від камери, ніж у центрі, і менша
	for view_at: Array in views:
		var z: float = view_at[0]
		rig.center_on(p + centre + (view_at[1] as Vector2i))
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		screen._hp_overlay.visible = false
		for view: Node in screen.find_children("*", "UnitView", true, false):
			(view as UnitView)._hp_label.visible = false
		# `_turn`: ті самі кадри на пів радіуса колеса далі — колеса й траки мусять зрушити й на грубих рівнях
		# `_half`: поріг вікна між ключами двох рівнів — лише половина. Зум — висота кадру в площині фокуса,
		# тож пікселів на одиницю світу там — висота кадру / зум.
		var ppu: float = get_viewport().get_texture().get_height() / z
		var half_t: float = 0.5 * (UnitSilhouettes.LOD_LEVELS[0].y + UnitSilhouettes.LOD_LEVELS[1].y) * ppu
		for kind: Array in [["lod", 1.0, 0.0], ["full", 0.0, 0.0], ["coarse", 1.0e6, 0.0], ["half", half_t, 0.0], ["lod_turn", 1.0, 0.03], ["full_turn", 0.0, 0.03]]:
			get_viewport().mesh_lod_threshold = kind[1]
			for hull: Node in screen.find_children("Hull", "MeshInstance3D", true, false):
				(hull as MeshInstance3D).set_instance_shader_parameter("travel", kind[2])
			for f in 3:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			shots.append(["%s/%s_%s_%s.png" % [out, tag, view_at[2], kind[0]], img])
			var cam: Camera3D = get_viewport().get_camera_3d()
			for node: Node in screen.find_children("*", "UnitView", true, false):
				var view := node as UnitView
				if view._owner != set_id:
					continue
				var at: Vector3 = view.global_position + Vector3(0.0, 0.12, 0.0)
				# unproject_position — у координатах розтягнутого вікна, а кадр — у пікселях екрана
				var scale: float = float(img.get_height()) / get_viewport().get_visible_rect().size.y
				var px: Vector2 = cam.unproject_position(at) * scale
				var half: int = int(0.75 * img.get_height() / (2.0 * tan(deg_to_rad(cam.fov) * 0.5) * cam.global_position.distance_to(at)))
				var r := Rect2i(Vector2i(px) - Vector2i(half, half), Vector2i(half * 2, half * 2)).intersection(Rect2i(Vector2i.ZERO, img.get_size()))
				shots.append(["%s/%s_%s_%s_%s.png" % [out, tag, UnitSilhouettes.MODEL_SLUGS[view._type_id], view_at[2], kind[0]], img.get_region(r)])
		get_viewport().mesh_lod_threshold = 1.0
	for s: Array in shots:
		(s[1] as Image).save_png(s[0])
	print("UNIT lod at %s" % p)
	get_tree().quit()


## Уся техніка для `SHOT_LOD_FLEET`: танки (легкий, середній, важкий, винищувач), колісні, інженерна машина, гармати.
const FLEET_TYPES: Array[int] = [7, 5, 8, 6, 3, 4, 2, 11, 9, 10]


## Рядок на набір, стовпець на роль: так видно, що ролі читаються однаково в кожному наборі.
func _sets(screen: BattleScreen, map: MapData, out: String, tag: String, near_forest: bool = false, select: bool = false) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	# Кожен із дванадцяти танків стоїть на полі, і довкола них немає лісу чи забудови: на дворі
	# модель залазить у будівлю, а крони з сусідньої клітинки накривають танк.
	var cells: Array[Vector2i] = []
	var around: Array[Vector2i] = []
	for col in 4:
		for row in 3:
			cells.append(Vector2i(col - 1, row * 2 - 2))
	for dx in range(-2, 4):
		for dy in range(-3, 4):
			around.append(Vector2i(dx, dy))
	var c := _field_near_centre(m, near_forest, cells, around)
	var roles: Array[int] = [8, 5, 6, 7]
	m.spawns = []
	for owner in 3:
		for col in roles.size():
			m.spawns.append({"type_id": roles[col], "owner": owner, "pos": c + Vector2i(col - 1, owner * 2 - 2), "facing": (col * 3 + owner * 2) % 8})
	screen.setup(m, 3, 1)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(c)
	if select:
		# Виділений юніт гравця 1: контури зон лягають поверх плям-контактів.
		screen._controller.tap_cell(c + Vector2i(1, -2))
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
	# Найближчий, середній (8) і найдальший зум: тінь юніта на сонячних картах міняється з відстанню.
	for z: float in [IsoCameraRig.MIN_ZOOM, 8.0, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_z%d.png" % [out, tag, int(z)])
	print("UNIT sets at %s" % c)
	get_tree().quit()


## Танк на асфальті, на настилі мосту й на березі біля води: так видно, як пляма-контакт лягає на мокре
## покриття і воду. Кадри `<tag>_<road|bridge|shore>_z<зум>.png`.
func _spots(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var mid := Vector2i(m.width / 2, m.height / 2)
	var best: Dictionary = {}
	for y in range(1, m.height - 1):
		for x in range(1, m.width - 1):
			var p := Vector2i(x, y)
			var k: int = m.outer_kind_at(p)
			var want: String = ""
			if k == Terrain.Kind.ROAD:
				want = "road"
			elif k == Terrain.Kind.BRIDGE:
				want = "bridge"
			elif k == Terrain.Kind.FIELD:
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if m.outer_kind_at(p + d) == Terrain.Kind.WATER:
						want = "shore"
			if want != "" and (not best.has(want) or (p - mid).length_squared() < (best[want] - mid).length_squared()):
				best[want] = p
	var names: Array = ["road", "bridge", "shore"]
	m.spawns = []
	for i in names.size():
		if best.has(names[i]):
			m.spawns.append({"type_id": 5, "owner": i, "pos": best[names[i]], "facing": 2})
	screen.setup(m, 3, 1)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	var shots: Array = []
	for n: String in best:
		rig.center_on(best[n])
		for z: float in [IsoCameraRig.MIN_ZOOM, 8.0]:
			rig.zoom_by(z / rig.zoom_level)
			for f in SETTLE_FRAMES * 2:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			shots.append(["%s/%s_%s_z%d.png" % [out, tag, n, int(z)], get_viewport().get_texture().get_image()])
	for sh: Array in shots:
		(sh[1] as Image).save_png(sh[0])
	print("UNIT spots %s" % str(best))
	get_tree().quit()


## Місця для виміру контрасту (їх читає tools/unit_contrast_gate.py): до чотирьох клітинок на вид поверхні поля
## (дев'ять сусідів того самого виду; назви field0a.. — луг, field1a.. — рілля) і клітинки поля за два-три кроки від лісу
## з кожного боку (forestE2, forestN3 ...). Модель дивиться на північ; камера однакова в обох кадрах, хмарні тіні вимкнені.
func _gate(screen: BattleScreen, map: MapData, out: String, tag: String, type_id: int, set_id: int, zoom: float = IsoCameraRig.MAX_ZOOM) -> void:
	screen.setup(map, 2, 1)
	var c := Vector2i(map.width / 2, map.height / 2)
	var picks: Dictionary = {}
	var relaxed: Dictionary = {}
	var side_cands: Dictionary = {}
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for y in range(4, map.height - 4):
		for x in range(4, map.width - 4):
			var p := Vector2i(x, y)
			if map.tiles[y * map.width + x] != Terrain.Kind.FIELD:
				continue
			var sv: int = map.surface_at(p)
			# 3x3 of one field surface; the visible ground is drawn in natural shapes, so up to three
			# well separated cells per surface are shot and the report keeps the ones that really are plough
			var same: bool = true
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var q := Vector2i(x + dx, y + dy)
					if map.tiles[q.y * map.width + q.x] != Terrain.Kind.FIELD or map.surface_at(q) != sv:
						same = false
			if same:
				if not picks.has(sv):
					picks[sv] = []
				picks[sv].append(p)
			# fallback when a surface has no uniform 3x3 anywhere: the cell's own surface, four orthogonal neighbours field
			var all_field: bool = true
			for d in dirs:
				if map.tiles[(y + d.y) * map.width + x + d.x] != Terrain.Kind.FIELD:
					all_field = false
			if all_field:
				if not relaxed.has(sv):
					relaxed[sv] = []
				relaxed[sv].append(p)
			# a field cell k = 2..3 cells from a forest in direction d (field in between and behind): k = 1 would sit under
			# the crown; the report decides which of these places really have darker ground
			for d in dirs:
				for kk in range(2, 4):
					var fk: Vector2i = p + d * kk
					if fk.x < 0 or fk.y < 0 or fk.x >= map.width or fk.y >= map.height:
						continue
					var clear: bool = true
					for j in range(0, kk):
						var q2: Vector2i = p + d * j
						if map.tiles[q2.y * map.width + q2.x] != Terrain.Kind.FIELD:
							clear = false
					var b0: Vector2i = p - d
					if clear and map.tiles[fk.y * map.width + fk.x] == Terrain.Kind.FOREST and map.tiles[b0.y * map.width + b0.x] == Terrain.Kind.FIELD:
						var key := Vector3i(d.x, d.y, kk)
						if not side_cands.has(key):
							side_cands[key] = []
						side_cands[key].append(p)
	var cells: Array = []
	var by_dist := func(a: Vector2i, b: Vector2i) -> bool: return (a - c).length_squared() < (b - c).length_squared()
	for sv in [0, 1]:
		var list: Array = picks.get(sv, [])
		list.sort_custom(by_dist)
		var chosen: Array[Vector2i] = []
		for cand: Vector2i in list:
			var far: bool = true
			for o in chosen:
				if (o - cand).length_squared() < 25:
					far = false
			if far and chosen.size() < 4:
				chosen.append(cand)
		# a surface with fewer than three uniform 3x3 cells (Crossroads meadow) is topped up, after the uniform ones,
		# with cells of that surface whose four neighbours are field
		if chosen.size() < 3 and relaxed.has(sv):
			var rl: Array = relaxed[sv]
			rl.sort_custom(by_dist)
			for cand: Vector2i in rl:
				var far: bool = true
				for o in chosen:
					if (o - cand).length_squared() < 25:
						far = false
				if far and chosen.size() < 3:
					chosen.append(cand)
		# Резерв: місце, де відділення сховане за опорою ЛЕП чи крислатою кроною, знімається ще раз
		# на наступній клітинці
		# того самого роду, не ближче 5 клітинок до вже взятих.
		var spare: Array[Vector2i] = []
		for cand: Vector2i in list + (relaxed.get(sv, []) as Array):
			var apart: bool = true
			for o: Vector2i in chosen + spare:
				if (o - cand).length_squared() < 25:
					apart = false
			if apart and spare.size() < 4:
				spare.append(cand)
		# Один резерв на всі місця поверхні: перше сховане бере його першу клітинку, наступне — вже
		# наступну.
		for i in chosen.size():
			cells.append(["field%d%s" % [sv, "abcd"[i]], chosen[i], spare])
	var names: Dictionary = {Vector2i(1, 0): "forestE", Vector2i(-1, 0): "forestW", Vector2i(0, 1): "forestS", Vector2i(0, -1): "forestN"}
	# Клітинка одна на місце: поля вже зайняли свої (і запасні), а місця біля лісу не ділять між
	# собою ні основну, ні запасні.
	var taken: Dictionary = {}
	for fc: Array in cells:
		taken[fc[1]] = true
		for sc: Vector2i in fc[2]:
			taken[sc] = true
	for key: Vector3i in side_cands:
		var near: Array = (side_cands[key] as Array).filter(func(q: Vector2i) -> bool: return not taken.has(q))
		if near.is_empty():
			push_warning("unit_shot: місце біля лісу %s%d відкинуто: усі його клітинки вже зайняті" % [names[Vector2i(key.x, key.y)], key.z])
			print("UNIT gate WARNING forest place %s%d dropped: every candidate cell is taken" % [names[Vector2i(key.x, key.y)], key.z])
			continue
		near.sort_custom(by_dist)
		taken[near[0]] = true
		var spare_sides: Array[Vector2i] = []
		for cand: Vector2i in near.slice(1):
			var apart: bool = (cand - near[0]).length_squared() >= 9
			for o: Vector2i in spare_sides:
				if (o - cand).length_squared() < 9:
					apart = false
			if apart and spare_sides.size() < 4 and not taken.has(cand):
				spare_sides.append(cand)
				taken[cand] = true
		cells.append(["%s%d" % [names[Vector2i(key.x, key.y)], key.z], near[0], spare_sides])
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	# Хмарні тіні рухаються з часом: без заморозки кадри пари «з моделлю / без» різняться, а числа не повторюються.
	RenderingServer.global_shader_parameter_set(&"cloud_shadow_strength", 0.0)
	rig.zoom_by(zoom / rig.zoom_level)
	for f in SETTLE_FRAMES * 3:
		await get_tree().process_frame
	print("UNIT gate zoom %.2f" % rig.zoom_level)
	var queue: Array = cells.duplicate()
	var printed: bool = false
	while not queue.is_empty():
		var cl: Array = queue.pop_front()
		var cell: Vector2i = cl[1]
		# Відділення таким, яким воно стоїть на початку матчу: штурмове — зі своїми трубами дрона.
		var drones: int = int(UnitTypes.get_type(type_id).get("drones", 0))
		var m: Node3D = UnitSilhouettes.build_merged(type_id, -1, set_id, drones)
		_place(m, cell, 0)
		# Крона над ним гасне так само, як над юнітом у грі: гейт міряє те, що бачить гравець.
		# _shown_cells теж: екран сам пересилає їх дошці після перебудови юнітів, і перезаписав би наше.
		screen._shown_cells.assign([cell])
		screen._board_view.set_reveal_cells([cell] as Array[Vector2i], true)
		if (UnitSilhouettes.spec(type_id, set_id).extras as Array).has(&"figures"):
			# Відділення стоїть ступнями на основі 0,05 над своїм початком, а гра опускає його на `SQUAD_SINK`.
			m.position.y -= UnitView.SQUAD_SINK
		rig.center_on(cell)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var with_m: Image = get_viewport().get_texture().get_image()
		# Третій кадр: та сама модель суцільним пурпуром без освітлення. Це маска контуру, яка не залежить від кольору
		# моделі (контраст зображення зі «з моделлю / без» губить пікселі в низькоконтрастної моделі).
		var flat := StandardMaterial3D.new()
		flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		flat.albedo_color = Color(1.0, 0.0, 1.0)
		for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = flat
		# Крізь розчинену крону (35 %) пурпур уже не чистий: на масці її не малюємо — маска позначає все,
		# що гравець бачить крізь неї, а виміри однаково на кадрах із кроною.
		var soft: Array[Node] = screen._board_view._forest._soft_nodes
		for nd: Node in soft:
			(nd as Node3D).visible = false
		for f in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var mask: Image = get_viewport().get_texture().get_image()
		for nd: Node in soft:
			(nd as Node3D).visible = true
		# Опора ЛЕП, крона чи шматок будівлі між відділенням і камерою лишають під межею гейту:
		# місце міняється на наступну
		# клітинку того самого роду, а не лишається «моделі нема».
		if _mask_px(mask) < GATE_MIN_PX and not (cl[2] as Array).is_empty():
			print("UNIT gate %s cell %s hidden (%d px), next place" % [cl[0], cell, _mask_px(mask)])
			m.queue_free()
			var rest: Array = cl[2]
			queue.push_front([cl[0], rest.pop_front(), rest])
			for f in 10:
				await get_tree().process_frame
			continue
		if not printed:
			printed = true
			var tris: int = 0
			for mi: MeshInstance3D in m.find_children("*", "MeshInstance3D", true, false):
				for si in mi.mesh.get_surface_count():
					tris += (mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			print("UNIT gate model type %d set %d drones %d: %d tris" % [type_id, set_id, drones, tris])
		m.queue_free()
		for f in 10:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var empty: Image = get_viewport().get_texture().get_image()
		with_m.save_png("%s/%s_%s_m.png" % [out, tag, cl[0]])
		empty.save_png("%s/%s_%s_e.png" % [out, tag, cl[0]])
		mask.save_png("%s/%s_%s_k.png" % [out, tag, cl[0]])
		print("UNIT gate %s cell %s" % [cl[0], cell])
	get_tree().quit()



## Пікселі пурпурової маски відділення у вікні виміру гейту: те саме вікно, що в
## tools/unit_contrast_gate.py. Поріг — 30, як у техніки там; відділення (типи 0 і 1) гейт міряє від
## 20, тож місце тут міняється, лише коли воно нижче за 30.
const GATE_MIN_PX: int = 30


func _mask_px(img: Image) -> int:
	var cx: int = img.get_width() / 2
	var cy: int = img.get_height() / 2
	var n: int = 0
	for y in range(cy - 49, cy + 50):
		for x in range(cx - 59, cx + 60):
			var px: Color = img.get_pixel(x, y)
			if absf(px.r - 1.0) + px.g + absf(px.b - 1.0) < 90.0 / 255.0:
				n += 1
	return n


func _spin(screen: BattleScreen, map: MapData, out: String, tag: String, type_id: int, set_id: int = 0) -> void:
	screen.setup(map, 2, 1)
	var cell := _field_near_centre(map)
	var m: Node3D = UnitSilhouettes.build_merged(type_id, -1, set_id)
	_place(m, cell, 0)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(cell)
	rig.zoom_by(IsoCameraRig.MIN_ZOOM / rig.zoom_level)
	var hull := m.get_node("Hull") as GeometryInstance3D
	var shots: Array = []
	# s0 і s1 — той самий travel (контроль: кадри мають збігтися), s2 — пів радіуса колеса (пів радіана)
	var r: float = float(UnitSilhouettes.spec(type_id, set_id).get("wheel", 0.06))
	for i in 3:
		hull.set_instance_shader_parameter("travel", 0.5 * r if i == 2 else 0.0)
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots.append(["%s/%s_s%d.png" % [out, tag, i], get_viewport().get_texture().get_image()])
	for s: Array in shots:
		(s[1] as Image).save_png(s[0])
	print("UNIT spin %s type %d at %s: %d frames" % [tag, type_id, cell, shots.size()])
	get_tree().quit()


## Шостий аргумент squads: справжні відділення. Верхній ряд — стрілецьке, штурмове з двома дронами, стрілецьке й штурмове
## з одним (чи розрізняються формою на найдальшому зумі); середній — стрілецьке з 3, 2 і 1 стоячою фігурою та знищене;
## нижній — відділення, у яке влучили тричі, поки воно двічі йшло на тайл праворуч: тіла на трьох тайлах. Кадри _z6, _z8, _z20.
## Сьомий аргумент owner=N ставить усі відділення й танк гравцю N: набір фігур — його.
func _squads(screen: BattleScreen, map: MapData, out: String, tag: String, own: int = 0) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	# Ряди через один; карта без такої ділянки поля (River) — ряди впритул, але теж на полі, не на дорозі.
	var c := Vector2i(-1, -1)
	var step: int = 2
	for st: int in [2, 1]:
		var cells: Array[Vector2i] = []
		var around: Array[Vector2i] = []
		for col in 4:
			for row in 3:
				cells.append(Vector2i(col - 1, row * st))
		cells.append(Vector2i(-2, 0))
		for dx in range(-3, 4):
			for dy in range(-2, 2 * st + 2):
				around.append(Vector2i(dx, dy))
		c = _field_near_centre(m, false, cells, around, true)
		step = st
		if c.x >= 0:
			break
	if c.x < 0:
		push_error("unit_shot: на карті нема поля під відділення, беру середину")
		c = Vector2i(m.width / 2, m.height / 2)
	m.spawns = []
	for col in 4:
		m.spawns.append({"type_id": col % 2, "owner": own, "pos": c + Vector2i(col - 1, 0), "facing": [0, 0, 6, 6][col]})
	for col in 4:
		m.spawns.append({"type_id": 0, "owner": own, "pos": c + Vector2i(col - 1, step), "facing": 1})
	m.spawns.append({"type_id": 1, "owner": own, "pos": c + Vector2i(-1, 2 * step), "facing": 2})
	# середній танк набору 0 поруч зі стрілецьким: нація читається тоном, тож тон бійця й техніки порівнюють поруч
	m.spawns.append({"type_id": 5, "owner": own, "pos": c + Vector2i(-2, 0), "facing": 0})
	for sp: Dictionary in m.spawns:
		var q: Vector2i = sp["pos"]
		print("UNIT spawn type %d at %s on %s" % [sp["type_id"], q, Terrain.Kind.keys()[m.tiles[q.y * m.width + q.x]]])
	screen.setup(m, maxi(2, own + 1), 1)
	var state: BattleState = MatchService.state
	state.active_player = own
	for u: Unit in state.alive_units():
		var col: int = u.pos.x - c.x + 1
		if u.pos.y == c.y and col == 3:
			u.drones_left = 1
		elif u.pos.y == c.y + step:
			# 3, 2, 1 стоячі й знищене: HP на межі чверті, як рахує правило фігур
			u.hp = [u.max_hp() * 3 / 4, u.max_hp() / 2, u.max_hp() / 4, 0][col]
			Casualties.record(state, u, u.max_hp())
		elif u.pos.y == c.y + 2 * step:
			# той самий шлях, що й у грі: влучання записує тіла на тайлі, де відділення стоїть у цю мить
			for hit in 3:
				var before: int = u.hp
				u.hp = u.max_hp() * (3 - hit) / 4
				Casualties.record(state, u, before)
				if hit < 2:
					u.pos += Vector2i(1, 0)
	state.refresh_vision_all()
	screen._rebuild_units_for_active_player(true)
	screen._rebuild_wrecks()
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(c + Vector2i(0, step / 2))
	var shots: Dictionary = {}
	for z: float in [IsoCameraRig.MIN_ZOOM, 8.0, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
		# Екранні точки для вимірювання тонів (tools поза грою): тип, HP-ряд, тайл і проєкція його середини.
		var cam: Camera3D = get_viewport().get_camera_3d()
		for u: Unit in state.units.values():
			var sp: Vector2 = cam.unproject_position(Vector3(u.pos.x, 0.08, u.pos.y))
			print("MEAS z%d type %d hp %d pos %s px %d %d" % [int(z), u.type_id, u.hp, u.pos, sp.x, sp.y])
		for b: Casualties.Body in state.bodies:
			var bp: Vector2 = cam.unproject_position(Vector3(b.pos.x, 0.03, b.pos.y))
			print("MEAS z%d body %d pos %s px %d %d" % [int(z), b.count, b.pos, bp.x, bp.y])
		# Пари для маски вимірювання: той самий кадр без юнітів і без тіл — різниця є рівно фігури й тіла.
		if z != 8.0:
			for v: UnitView in screen._unit_views.values():
				for n: Node3D in [v._hp_bar, v._hp_label, v._drone_icon]:
					n.visible = false
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			shots["%s/%s_z%d_noui.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
			for v: Node3D in screen._unit_views.values():
				v.visible = false
			screen._contacts.visible = false
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			shots["%s/%s_z%d_nounits.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
			for v: UnitView in screen._unit_views.values():
				v.visible = true
				v._hp_bar.visible = true
				v._hp_label.visible = true
				v._drone_icon.visible = v._drones_left > 0
			screen._contacts.visible = true
			for mi: MultiMeshInstance3D in screen._wreck_layer.fallen_meshes():
				mi.visible = false
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			shots["%s/%s_z%d_nobodies.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
			# Силует тіл суцільним пурпуром без світла: вимірюється лише тканина, а не тінь і пляма під тілом.
			var flat := StandardMaterial3D.new()
			flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			flat.albedo_color = Color(1.0, 0.0, 1.0)
			var mats: Array[Material] = []
			for mi: MultiMeshInstance3D in screen._wreck_layer.fallen_meshes():
				mats.append(mi.material_override)
				mi.material_override = flat
				mi.visible = true
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			shots["%s/%s_z%d_bodymask.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
			var k: int = 0
			for mi: MultiMeshInstance3D in screen._wreck_layer.fallen_meshes():
				mi.material_override = mats[k]
				k += 1
			await RenderingServer.frame_post_draw
		if z == IsoCameraRig.MIN_ZOOM:
			# Той самий кадр без тіні-контакту: різниця пари — рівно те, на скільки пляма темнить ґрунт.
			var strength: float = WeatherRig.unit_contact
			RenderingServer.global_shader_parameter_set(&"unit_contact_shadow", 0.0)
			for f in 6:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			shots["%s/%s_z%d_nocontact.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
			RenderingServer.global_shader_parameter_set(&"unit_contact_shadow", strength)
	# Слід відділення окремо: тіла на трьох тайлах нижнього ряду.
	rig.center_on(c + Vector2i(0, 2 * step))
	for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_trail_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	print("UNIT squads at %s" % c)
	get_tree().quit()


## Шостий аргумент squads_forest: стрілецьке відділення на тайлі лісу (крона над ним гасне) і штурмове на полі поруч,
## з того боку лісу, куди падає тінь від сонця (у тіні крон). Кадри _forest_z6 і _forest_z20.
## Шостий аргумент walk: стрілецьке відділення йде на схід два тайли, тоді на південь три (вигляд, move_along
## як у грі), на зумі 8. Кадри _walk_start (стоїть на схід) і _walk_mid (посеред південної ділянки: бійці
## мусять дивитись на південь, а не тримати схід до кінця шляху).
func _walk(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var need: Array[Vector2i] = [Vector2i.ZERO, Vector2i(1, 0), Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3)]
	var c: Vector2i = _field_near_centre(m, false, need)
	m.spawns = [{"type_id": 0, "owner": 0, "pos": c, "facing": 2}]
	screen.setup(m, 2, 1)
	var view: UnitView = screen._unit_views[MatchService.state.unit_at(c).id]
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(c + Vector2i(1, 1))
	rig.zoom_by(8.0 / rig.zoom_level)
	for f in SETTLE_FRAMES * 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var start: Image = get_viewport().get_texture().get_image()
	var path: Array[Vector2i] = [c + Vector2i(1, 0), c + Vector2i(2, 0), c + Vector2i(2, 1), c + Vector2i(2, 2), c + Vector2i(2, 3)]
	view.move_along(path, 0.6)
	var mid: Image = null
	var t0: int = Time.get_ticks_msec()
	while mid == null and Time.get_ticks_msec() - t0 < 8000:
		await RenderingServer.frame_post_draw
		if IsoCameraRig.world_to_cell(view.position) == c + Vector2i(2, 2):
			mid = get_viewport().get_texture().get_image()
			print("UNIT walk mid: rotation %.1f°, figures built for bucket %d" % [view.rotation_degrees.y, view._built_face])
	start.save_png("%s/%s_walk_start.png" % [out, tag])
	if mid != null:
		mid.save_png("%s/%s_walk_mid.png" % [out, tag])
	print("UNIT walk at %s" % c)
	get_tree().quit()


## Шостий аргумент walkseq [set=N]: юніт type_id набору N (власник N) іде маршрутом SHOT_PATH темпом гри
## (move_pace, з розгоном і гальмуванням), по проходу на кожен зум SHOT_ZOOMS (типово 8 і 20; наступний прохід —
## назад тим самим маршрутом). Запускати з --fixed-fps 60: кожен кадр — рівно 1/60 с гри, хай скільки триває знімок.
## Кадри (вирізка довкола юніта) — у пам'ять, з 12 кадрами спокою до руху й 12 після, і пишуться в кінці:
## `<tag>_z<зум>_<номер>.png`; `<tag>_feet.csv` — для кожного кадру цикл, амплітуда, висота над основою й екранні
## пікселі обох ступень бійця першого місця (ліва й права за найнижчою вершиною моделі), щоб міряти ковзання.
## SHOT_PATH: east (3 тайли на схід, типово), west (3 на захід), corner (2 на північ і 2 на схід), road (3 тайли
## вздовж дороги). SHOT_STRIDE підміняє крок ходи (UnitView.walk_stride); SHOT_FACING — напрям юніта на старті (0–7,
## типово в бік першого кроку: інший дає розворот на місці перед рухом); SHOT_TIME_SCALE — Engine.time_scale на час
## руху (повтор 2.5, перемотка тапом 20). У CSV ще й кут бійця першого місця на екрані: `yaw_step` — лише сходинка
## 45° сітки (сітка спокою повертається лише так), `yaw` — зі шейдерною рештою кута. Чужий набір розвідує
## відділення гравця 0.
func _walk_seq(screen: BattleScreen, map: MapData, out: String, tag: String, type_id: int, set_id: int) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var kind: String = OS.get_environment("SHOT_PATH") if OS.get_environment("SHOT_PATH") != "" else "east"
	var legs: Array[Vector2i] = []
	match kind:
		"west":
			legs = [Vector2i(-1, 0), Vector2i(-1, 0), Vector2i(-1, 0)]
		"corner":
			legs = [Vector2i(0, -1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(1, 0)]
		_:
			legs = [Vector2i(1, 0), Vector2i(1, 0), Vector2i(1, 0)]
	var c := Vector2i(-1, -1)
	if kind == "road":
		c = _road_run(m, legs)
	if c.x < 0:
		var need: Array[Vector2i] = [Vector2i.ZERO]
		var at := Vector2i.ZERO
		for d: Vector2i in legs:
			at += d
			need.append(at)
		need.append(Vector2i(0, 2))
		c = _field_near_centre(m, false, need)
	var path: Array[Vector2i] = []
	var at_cell: Vector2i = c
	for d: Vector2i in legs:
		at_cell += d
		path.append(at_cell)
	var start_facing: int = int(OS.get_environment("SHOT_FACING")) if OS.get_environment("SHOT_FACING") != "" else Board.facing_towards(c, path[0])
	m.spawns = [{"type_id": type_id, "owner": set_id, "pos": c, "facing": start_facing}]
	if set_id != 0:
		m.spawns.append({"type_id": 0, "owner": 0, "pos": c + Vector2i(0, 2), "facing": 0})
	if OS.get_environment("SHOT_STRIDE") != "":
		UnitView.walk_stride = float(OS.get_environment("SHOT_STRIDE"))
	screen.setup(m, 3, 1)
	var view: UnitView = screen._unit_views[MatchService.state.unit_at(c).id]
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(path[path.size() / 2])
	var zooms: Array[float] = [8.0, 20.0]
	if OS.get_environment("SHOT_ZOOMS") != "":
		zooms = []
		for s: String in OS.get_environment("SHOT_ZOOMS").split(","):
			zooms.append(float(s))
	var shots: Array = []  ## [зум, Image]
	var csv: PackedStringArray = ["frame,zoom,cycle,amp,yaw_step,yaw,left_y,left_px_x,left_px_y,right_y,right_px_x,right_px_y"]
	var speed: float = float(OS.get_environment("SHOT_TIME_SCALE")) if OS.get_environment("SHOT_TIME_SCALE") != "" else 1.0
	var pace: Vector3 = view.move_pace()
	var back: Array[Vector2i] = []
	for i in range(path.size() - 2, -1, -1):
		back.append(path[i])
	back.append(c)
	var feet: Array = _first_slot_feet(view)
	for k in zooms.size():
		rig.zoom_by(zooms[k] / rig.zoom_level)
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
		var cam: Camera3D = get_viewport().get_camera_3d()
		# unproject_position — у координатах розтягнутого вікна, а кадр — у пікселях екрана (розмір текстури тут не той)
		var scale: float = float(get_viewport().get_texture().get_image().get_height()) / get_viewport().get_visible_rect().size.y
		var size: Vector2i = Vector2i(320, 220) if zooms[k] < 12.0 else Vector2i(160, 110)
		var tw: Tween = null
		var after: int = 0
		var frame: int = 0
		while after < 12 and frame < 1200:
			if frame == 12:
				Engine.time_scale = speed
				tw = view.move_along(path if k % 2 == 0 else back, pace.x, -1, Callable(), Callable(), pace.y, pace.z).get_object()
			await RenderingServer.frame_post_draw
			if tw != null and not tw.is_running():
				Engine.time_scale = 1.0
				after += 1
			var at: Vector2i = Vector2i(cam.unproject_position(view.global_position + Vector3(0.0, 0.1, 0.0)) * scale)
			var img: Image = get_viewport().get_texture().get_image()
			shots.append([int(zooms[k]), img.get_region(Rect2i(at - size / 2, size).intersection(Rect2i(Vector2i.ZERO, img.get_size())))])
			var yaws: Vector2 = _figure_yaw(view)
			var row: PackedStringArray = [str(shots.size() - 1), str(int(zooms[k])), "%.5f" % view._walk_cycle, "%.4f" % view._walk_amp,
					"%.3f" % rad_to_deg(yaws.x), "%.3f" % rad_to_deg(yaws.y)]
			for foot: Array in feet:
				var p: Vector3 = _foot_at(view, foot)
				var px: Vector2 = cam.unproject_position(_foot_world(view, foot)) * scale
				row.append_array(["%.5f" % p.y, "%.2f" % px.x, "%.2f" % px.y])
			csv.append(",".join(row))
			frame += 1
	for i in shots.size():
		var s: Array = shots[i]
		(s[1] as Image).save_png("%s/%s_z%d_%04d.png" % [out, tag, s[0], i])
	var f := FileAccess.open("%s/%s_feet.csv" % [out, tag], FileAccess.WRITE)
	f.store_string("\n".join(csv) + "\n")
	f.close()
	print("UNIT walkseq %s at %s, %d frames, pace %s, stride %s" % [kind, c, shots.size(), pace, UnitView.walk_stride])
	get_tree().quit()


## Початок прямого відрізка дороги, вздовж якого лежать усі кроки `legs` (на схід), або (-1, -1).
func _road_run(m: MapData, legs: Array[Vector2i]) -> Vector2i:
	var mid := Vector2i(m.width / 2, m.height / 2)
	var best := Vector2i(-1, -1)
	var best_d: int = 1 << 30
	for y in m.height:
		for x in m.width - legs.size():
			var ok: bool = true
			for i in legs.size() + 1:
				if m.tiles[y * m.width + x + i] != Terrain.Kind.ROAD:
					ok = false
			var d: int = (x - mid.x) * (x - mid.x) + (y - mid.y) * (y - mid.y)
			if ok and d < best_d:
				best_d = d
				best = Vector2i(x, y)
	return best


## Ступні бійця першого місця: [вершина ліва, вершина права] — індекс у моделі (і в сітці ходи: перша копія — місце 0),
## по найнижчій вершині з кожного боку від осі фігури.
func _first_slot_feet(view: UnitView) -> Array:
	var set_id: int = UnitSilhouettes.set_of(view._owner)
	var squad: bool = view._has_figures()
	var model: ArrayMesh = UnitSilhouettes.model_mesh(view._type_id if squad and view._drones_left > 0 else UnitSilhouettes.PLAIN_FIGURE, set_id)
	var v: PackedVector3Array = model.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var keys: PackedVector3Array = model.get_meta(UnitSilhouettes.WALK_META, PackedVector3Array())
	var out: Array = []
	for side: float in [-1.0, 1.0]:
		var best: int = -1
		for j in v.size():
			if v[j].x * side > 0.005 and (best < 0 or v[j].y < v[best].y or (is_equal_approx(v[j].y, v[best].y) and v[j].z > v[best].z)):
				best = j
		out.append([best, v[best], keys.slice(best * 4, best * 4 + 4)])
	return out


## Зсув ключів у фазі `u` (частка циклу) — та сама Catmull-Rom по колу, що й у шейдері.
static func _walk_blend(k: PackedVector3Array, u: float) -> Vector3:
	var x: float = fposmod(u, 1.0) * 4.0
	var i: int = int(x) & 3
	var t: float = x - floorf(x)
	var p0: Vector3 = k[(i + 3) & 3]
	var p1: Vector3 = k[i]
	var p2: Vector3 = k[(i + 1) & 3]
	var p3: Vector3 = k[(i + 2) & 3]
	return 0.5 * (2.0 * p1 + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t)


## Ступня в системі фігури зараз (y — висота над основою).
func _foot_at(view: UnitView, foot: Array) -> Vector3:
	var slot: Vector2 = UnitSilhouettes.walk_slot(0)
	return (foot[1] as Vector3) + view._walk_amp * _walk_blend(foot[2], view._walk_cycle * slot.y + slot.x)


## Кут бійця першого місця на екрані, рад: (лише сходинка сітки, зі шейдерною рештою `walk_turn`).
func _figure_yaw(view: UnitView) -> Vector2:
	if not view._has_figures():
		return Vector2(view.global_rotation.y, view.global_rotation.y)
	var hull := view._silhouette.get_node("Hull") as MeshInstance3D
	var step: float = hull.global_rotation.y + _model_yaw(view)
	var turn: Variant = hull.get_instance_shader_parameter("walk_turn")
	return Vector2(wrapf(step, -PI, PI), wrapf(step + (0.0 if turn == null else float(turn)), -PI, PI))


## Кут бійця першого місця в сітці (сходинка напряму й, у спокої, сталий поворот місця).
func _model_yaw(view: UnitView) -> float:
	var xf: Transform3D = UnitSilhouettes.model_figure_transform(0, view.layout(), deg_to_rad(UnitView._degrees_for_facing(view._face_index_of(view._built_face))), not view._walking)
	return xf.basis.get_euler().y


## Ступня у світі: фігура першого місця в сітці ходи (відділення — місце розкладки обличчям у бік руху, доведене
## шейдером на решту кута `walk_turn` довкола свого місця; розрахунок — перший рядок `crew`).
func _foot_world(view: UnitView, foot: Array) -> Vector3:
	var local: Vector3 = _foot_at(view, foot)
	if view._has_figures():
		var hull := view._silhouette.get_node("Hull") as MeshInstance3D
		var xf: Transform3D = UnitSilhouettes.model_figure_transform(0, view.layout(), deg_to_rad(UnitView._degrees_for_facing(view._face_index_of(view._built_face))), not view._walking)
		var p: Vector3 = xf * local
		var turn: Variant = hull.get_instance_shader_parameter("walk_turn")
		if turn != null and float(turn) != 0.0:
			p = xf.origin + Basis(Vector3.UP, float(turn)) * (p - xf.origin)
		return hull.global_transform * p
	var crew := view._silhouette.get_node("Crew") as Node3D
	var row: Vector3 = UnitSilhouettes.crew_rows(view._type_id, UnitSilhouettes.set_of(view._owner), view._travel_pose)[0]
	var cxf := Transform3D(Basis(Vector3.UP, 0.0 if view._walking else deg_to_rad(row.z)), Vector3(row.x, 0.0, row.y))
	return crew.global_transform * (cxf * local)


## Вісім відділень на полі, кожне на своєму з 8 напрямів (стрілецьке й штурмове з двома дронами через одне):
## жодні двоє бійців не стоять один за одним уздовж погляду на жодному напрямі. Наближення й віддалення.
func _facings(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var cells: Array[Vector2i] = []
	var around: Array[Vector2i] = []
	for col in 4:
		for row in 2:
			cells.append(Vector2i(col - 1, row))
	for dx in range(-2, 4):
		for dy in range(-1, 3):
			around.append(Vector2i(dx, dy))
	var c: Vector2i = _field_near_centre(m, false, cells, around, true)
	if c.x < 0:
		c = _field_near_centre(m, false, cells)
	m.spawns = []
	for f in 8:
		m.spawns.append({"type_id": f % 2, "owner": 0, "pos": c + Vector2i(f % 4 - 1, f / 4), "facing": f})
	screen.setup(m, 2, 1)
	for u: Unit in MatchService.state.alive_units():
		if u.type_id == 1:
			u.drones_left = 2
	MatchService.state.refresh_vision_all()
	screen._rebuild_units_for_active_player(true)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(c + Vector2i(0, 0))
	var shots: Dictionary = {}
	for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_facings_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
		var cam: Camera3D = get_viewport().get_camera_3d()
		for u: Unit in MatchService.state.units.values():
			var sp: Vector2 = cam.unproject_position(Vector3(u.pos.x, 0.08, u.pos.y))
			print("UNIT z%d facing %d type %d at %s px %d,%d" % [int(z), u.facing, u.type_id, u.pos, int(sp.x), int(sp.y)])
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	get_tree().quit(0)


func _squads_forest(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var c := Vector2i(m.width / 2, m.height / 2)
	# Напрям сонця відомий лише після setup(): відділення ставляться спершу будь-де, потім переставляються.
	var spots: Array[Vector2i] = []
	for y in range(2, m.height - 2):
		for x in range(2, m.width - 2):
			if m.tiles[y * m.width + x] == Terrain.Kind.FIELD and spots.size() < 2:
				spots.append(Vector2i(x, y))
	m.spawns = [
		{"type_id": 0, "owner": 0, "pos": spots[0], "facing": 0},
		{"type_id": 1, "owner": 0, "pos": spots[1], "facing": 2},
	]
	screen.setup(m, 2, 1)
	var shade := Vector2i(1, 0)
	var best_dot: float = -INF
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if Vector2(d).dot(WeatherRig.sun_ground) > best_dot:
			best_dot = Vector2(d).dot(WeatherRig.sun_ground)
			shade = d
	var forest := Vector2i(-1, -1)
	for y in range(2, m.height - 2):
		for x in range(2, m.width - 2):
			var f := Vector2i(x, y)
			var n: Vector2i = f + shade
			if m.tiles[y * m.width + x] == Terrain.Kind.FOREST and m.tiles[n.y * m.width + n.x] == Terrain.Kind.FIELD:
				if forest.x < 0 or (f - c).length_squared() < (forest - c).length_squared():
					forest = f
	var state: BattleState = MatchService.state
	state.unit_at(spots[0]).pos = forest
	state.unit_at(spots[1]).pos = forest + shade
	state.refresh_vision_all()
	screen._rebuild_units_for_active_player(true)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(forest)
	var shots: Dictionary = {}
	for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_forest_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	print("UNIT squads_forest at %s, shade side %s" % [forest, shade])
	get_tree().quit()


## Шостий аргумент squad_bridge [standing=N]: стрілецьке відділення на мосту, у якого лишилось N стоячих (типово
## знищене), і живе поруч на березі. Кадри _bridge_z6 і _bridge_z20 (з N > 0 — _bridge_sN_z6 і _bridge_sN_z20).
func _squad_bridge(screen: BattleScreen, map: MapData, out: String, tag: String, standing: int = 0) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var bridge := Vector2i(-1, -1)
	var c := Vector2i(m.width / 2, m.height / 2)
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			if m.tiles[y * m.width + x] == Terrain.Kind.BRIDGE and (bridge.x < 0 or (p - c).length_squared() < (bridge - c).length_squared()):
				bridge = p
	# живе відділення — на найближчому до мосту полі, не на ньому самому
	var bank := Vector2i(-1, -1)
	for y in m.height:
		for x in m.width:
			var q := Vector2i(x, y)
			if m.tiles[y * m.width + x] == Terrain.Kind.FIELD and (bank.x < 0 or (q - bridge).length_squared() < (bank - bridge).length_squared()):
				bank = q
	m.spawns = [
		{"type_id": 0, "owner": 0, "pos": bridge, "facing": 0},
		{"type_id": 1, "owner": 0, "pos": bank, "facing": 2},
	]
	screen.setup(m, 2, 1)
	var state: BattleState = MatchService.state
	var dead: Unit = state.unit_at(bridge)
	var before: int = dead.hp
	dead.hp = dead.max_hp() * standing / 4
	Casualties.record(state, dead, before)
	state.refresh_vision_all()
	screen._rebuild_units_for_active_player(true)
	screen._rebuild_wrecks()
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(bridge)
	var shots: Dictionary = {}
	for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var name: String = "bridge" if standing == 0 else "bridge_s%d" % standing
		shots["%s/%s_%s_z%d.png" % [out, tag, name, int(z)]] = get_viewport().get_texture().get_image()
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	_print_deck(screen, m.to_board(), bridge)
	print("UNIT squad_bridge at %s" % bridge)
	get_tree().quit()


## Видимі середини тіл на мосту `bridge`: убік — частка чистої ширини настилу (0 — один поручень, 1 — другий),
## уздовж — тайли від середини клітинки.
func _print_deck(screen: BattleScreen, board: Board, bridge: Vector2i) -> void:
	var along_z: bool = WreckLayer._is_water(board, bridge + Vector2i(1, 0)) or WreckLayer._is_water(board, bridge + Vector2i(-1, 0))
	var along := Vector3(0.0, 0.0, 1.0) if along_z else Vector3(1.0, 0.0, 0.0)
	var across := Vector3(along.z, 0.0, along.x)
	var half: float = WreckLayer.BODY_DECK_HALF_ROAD
	var rows: Array = []
	for xf: Transform3D in screen._wreck_layer.body_transforms():
		var rel: Vector3 = WreckLayer.body_centre(xf) - Vector3(bridge.x, 0.0, bridge.y)
		if absf(rel.dot(along)) > 0.5 or absf(rel.dot(across)) > 0.5:
			continue
		rows.append([rel.dot(along), (rel.dot(across) + half) / (half * 2.0)])
	rows.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0])
	for r: Array in rows:
		print("UNIT deck body along %.3f across %.2f of clear width" % [r[0], r[1]])


## Шостий аргумент bridge_seq: стрілецьке відділення на мосту падає 100 → 75 → 50 → 25 трьома влучаннями; кадр на
## зумі 6 після кожного (_seq_75, _seq_50, _seq_25) — раніші тіла мусять лишатися на місці.
func _bridge_seq(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var bridge := Vector2i(-1, -1)
	var c := Vector2i(m.width / 2, m.height / 2)
	for y in m.height:
		for x in m.width:
			var p := Vector2i(x, y)
			if m.tiles[y * m.width + x] == Terrain.Kind.BRIDGE and (bridge.x < 0 or (p - c).length_squared() < (bridge - c).length_squared()):
				bridge = p
	m.spawns = [{"type_id": 0, "owner": 0, "pos": bridge, "facing": 0}]
	screen.setup(m, 2, 1)
	var state: BattleState = MatchService.state
	var u: Unit = state.unit_at(bridge)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(bridge)
	rig.zoom_by(IsoCameraRig.MIN_ZOOM / rig.zoom_level)
	var shots: Dictionary = {}
	for left in [3, 2, 1]:
		var before: int = u.hp
		u.hp = u.max_hp() * left / 4
		Casualties.record(state, u, before)
		state.refresh_vision_all()
		screen._rebuild_units_for_active_player(true)
		screen._rebuild_wrecks()
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_seq_%d.png" % [out, tag, left * 25]] = get_viewport().get_texture().get_image()
		print("UNIT seq hp %d" % u.hp)
		_print_deck(screen, m.to_board(), bridge)
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	print("UNIT bridge_seq at %s" % bridge)
	get_tree().quit()


## Шостий аргумент shore: два стрілецькі відділення на полі над водою (сусід по ребру — вода), одне
## з трьома стоячими, друге з одним; тіла тих, хто впав, — поруч. Кадри _shore_z6 і _shore_z20:
## жодне тіло не заходить у воду й не лягає під ноги стоячому.
func _shore(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var c := Vector2i(m.width / 2, m.height / 2)
	var shores: Array[Vector2i] = []
	for y in range(1, m.height - 1):
		for x in range(1, m.width - 1):
			var p := Vector2i(x, y)
			if m.tiles[y * m.width + x] != Terrain.Kind.FIELD:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if m.tiles[(p + d).y * m.width + (p + d).x] == Terrain.Kind.WATER:
					shores.append(p)
					break
	shores.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return (p - c).length_squared() < (q - c).length_squared())
	var first: Vector2i = shores[0]
	var second := Vector2i(-1, -1)
	for q: Vector2i in shores:
		var d: Vector2i = q - first
		if maxi(absi(d.x), absi(d.y)) == 2:
			second = q
			break
	m.spawns = [{"type_id": 0, "owner": 0, "pos": first, "facing": 2}]
	if second.x >= 0:
		m.spawns.append({"type_id": 0, "owner": 0, "pos": second, "facing": 6})
	screen.setup(m, 2, 1)
	var state: BattleState = MatchService.state
	var left: Array[int] = [3, 1]
	var k: int = 0
	for u: Unit in state.alive_units():
		var before: int = u.hp
		u.hp = u.max_hp() * left[k % 2] / 4
		Casualties.record(state, u, before)
		k += 1
	state.refresh_vision_all()
	screen._rebuild_units_for_active_player(true)
	screen._rebuild_wrecks()
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(first)
	var shots: Dictionary = {}
	for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_shore_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	print("UNIT shore at %s and %s" % [first, second])
	get_tree().quit()


## Шостий аргумент fleet [set=N] ставить в один ряд чотири танки (важкий, середній, винищувач, легкий) і три колісні машини набору 0
## (бронеавто, транспортер, розвідувальна) і знімає кадри _z6 і _z20: чи ділять вони одну фарбу.
func _fleet(screen: BattleScreen, map: MapData, out: String, tag: String, set_id: int = 0) -> void:
	screen.setup(map, 2, 1)
	var c := _field_row_near_centre(map, 7)
	# усі дванадцять типів у двох рядах: гармати довші за тайл, тож ряди розставлені через клітинку і сусіди не налягають
	var roles: Array[int] = [8, 5, 6, 7, 2, 3, 4, 9, 10, 11, 0, 1]
	for i in roles.size():
		_place(UnitSilhouettes.build_merged(roles[i], -1, set_id), c + Vector2i(i % 6 - 3, floori(i / 6.0) * 2 - 1), 0)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(c)
	for z: float in [IsoCameraRig.MIN_ZOOM, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_z%d.png" % [out, tag, int(z)])
	print("UNIT fleet at %s" % c)
	get_tree().quit()


## Ряд із чотирьох танків набору: кадр _f0 — тилом до камери, видно корму й моторну палубу; _f4 — носом до камери.
func _rear(screen: BattleScreen, map: MapData, out: String, tag: String, set_id: int) -> void:
	screen.setup(map, 2, 1)
	var c := _field_row_near_centre(map, 7)
	var roles: Array[int] = [8, 5, 6, 7]
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(c)
	rig.zoom_by(IsoCameraRig.MIN_ZOOM / rig.zoom_level)
	for facing: int in [4, 0]:
		var nodes: Array[Node3D] = []
		for i in roles.size():
			var m: Node3D = UnitSilhouettes.build_merged(roles[i], -1, set_id)
			_place(m, c + Vector2i(i * 2 - 3, 0), facing)
			nodes.append(m)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_f%d_z6.png" % [out, tag, facing])
		for n in nodes:
			n.queue_free()
		for f in 6:
			await get_tree().process_frame
	print("UNIT rear set %d at %s" % [set_id, c])
	get_tree().quit()


## Шостий аргумент forest_n2: справжнє стрілецьке відділення на клітинці гейту forestN2 (поле, ліс за два кроки
## на північ; на Ridge між ним і камерою — ліс на сусідній клітинці, і його крони гаснуть, як у грі) і виділене штурмове з двома
## дронами (значок біля золотого контуру зони). Кадри _n2_z6, _n2_z20. Далі — ворожий бік: живе відділення
## в лісі й тіла знищеного на полі поруч, обидва поза розвіданим глядача: крона над ворогом не гасне, тіл нема.
## Кадри _hidden_z6, _hidden_z20.
func _forest_n2(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var c := Vector2i(m.width / 2, m.height / 2)
	var kind := func(q: Vector2i) -> int:
		return m.tiles[q.y * m.width + q.x] if q.x >= 0 and q.y >= 0 and q.x < m.width and q.y < m.height else -1
	var n2 := Vector2i(-1, -1)
	for y in range(4, m.height - 4):
		for x in range(4, m.width - 4):
			var p := Vector2i(x, y)
			if kind.call(p) == Terrain.Kind.FIELD and kind.call(p + Vector2i(0, -1)) == Terrain.Kind.FIELD \
					and kind.call(p + Vector2i(0, -2)) == Terrain.Kind.FOREST and kind.call(p + Vector2i(0, 1)) == Terrain.Kind.FIELD:
				if n2.x < 0 or (p - c).length_squared() < (n2 - c).length_squared():
					n2 = p
	# ворог: лісова клітинка з полем поруч, щонайменше за 12 клітинок від відділень глядача (поза їхнім оглядом)
	var hide := Vector2i(-1, -1)
	var field := Vector2i(-1, -1)
	for y in range(3, m.height - 3):
		for x in range(3, m.width - 3):
			var p := Vector2i(x, y)
			if kind.call(p) != Terrain.Kind.FOREST or absi(p.x - n2.x) + absi(p.y - n2.y) < 12:
				continue
			for d: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
				if kind.call(p + d) == Terrain.Kind.FIELD and hide.x < 0:
					hide = p
					field = p + d
	var side := Vector2i(0, 1)
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0)]:
		if kind.call(n2 + d) == Terrain.Kind.FIELD:
			side = d
			break
	m.spawns = [
		{"type_id": 0, "owner": 0, "pos": n2, "facing": 0},
		{"type_id": 1, "owner": 0, "pos": n2 + side, "facing": 2},
		{"type_id": 0, "owner": 1, "pos": hide, "facing": 4},
		{"type_id": 0, "owner": 1, "pos": field, "facing": 4},
	]
	screen.setup(m, 2, 1)
	var state: BattleState = MatchService.state
	var dead: Unit = state.unit_at(field)
	var before: int = dead.hp
	dead.hp = 0
	Casualties.record(state, dead, before)
	state.refresh_vision_all()
	screen._rebuild_units_for_active_player(true)
	screen._rebuild_wrecks()
	var assault: Unit = state.unit_at(n2 + side)
	(screen.get("_controller") as InputController).select_unit(assault)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	var shots: Dictionary = {}
	for place: Array in [["n2", n2], ["hidden", hide]]:
		rig.center_on(place[1])
		for z: float in [IsoCameraRig.MIN_ZOOM, 8.0, IsoCameraRig.MAX_ZOOM]:
			rig.zoom_by(z / rig.zoom_level)
			for f in SETTLE_FRAMES * 2:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			shots["%s/%s_%s_z%d.png" % [out, tag, place[0], int(z)]] = get_viewport().get_texture().get_image()
			if place[0] == "n2" and z == IsoCameraRig.MIN_ZOOM:
				# пара для виміру прозорості: крон нема, запечена тінь лісу на ґрунті лишається
				var fl: ForestLayer = screen._board_view._forest
				var hidden: Array[Node3D] = []
				for ch: Node in fl.get_children():
					if ch is Node3D and (ch as Node3D).visible and ch.name != &"Forest_Shadow":
						(ch as Node3D).visible = false
						hidden.append(ch)
				await RenderingServer.frame_post_draw
				await RenderingServer.frame_post_draw
				shots["%s/%s_n2_z6_nocrowns.png" % [out, tag]] = get_viewport().get_texture().get_image()
				for ch: Node3D in hidden:
					ch.visible = true
				await RenderingServer.frame_post_draw
			if place[0] == "n2" and z < 9.0:
				await _ab_pair(screen, shots, "%s/%s_n2_z%d" % [out, tag, int(z)])
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	print("UNIT forest_n2 at %s, enemy hidden at %s (seen %s), bodies at %s (seen %s, shown %s)" % [n2, hide,
			state.vision[0].is_seen(hide), field, state.vision[0].is_seen(field), state.bodies[0].shown_to(0)])
	get_tree().quit()


## Шостий аргумент fall: танк стріляє в сусіднє стрілецьке відділення справжньою командою (програвач подій як у грі),
## кадри кожні 0,1 с упродовж 2 с на зумі 8 — бійці падають з реальною швидкістю. Кадри _fall_00.._fall_19.
func _fall(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var need: Array[Vector2i] = [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0)]
	var c := _field_near_centre(m, false, need, [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1), Vector2i(-1, -2), Vector2i(0, -2)])
	m.spawns = [
		{"type_id": 5, "owner": 0, "pos": c + Vector2i(-1, 0), "facing": 2},
		{"type_id": 0, "owner": 1, "pos": c, "facing": 6},
	]
	screen.setup(m, 2, 1)
	var state: BattleState = MatchService.state
	var tank: Unit = state.unit_at(c + Vector2i(-1, 0))
	var squad: Unit = state.unit_at(c)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	rig.center_on(c)
	rig.zoom_by(8.0 / rig.zoom_level)
	for f in SETTLE_FRAMES * 2:
		await get_tree().process_frame
	# дві фігури стоять (30 HP), тож постріл танка валить щонайменше одну
	squad.hp = 30
	screen._rebuild_units_for_active_player(true)
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	var hp0: int = squad.hp
	print("UNIT fall submit '%s'" % MatchService.submit(FireCommand.create(tank.id, squad.id)))
	var t0: int = Time.get_ticks_msec()
	# кожен кадр першої секунди: перекидання триває 0,2 с, і лише так воно видне на справжній швидкості
	var frames: Array[Image] = []
	var stamps: Array[int] = []
	while Time.get_ticks_msec() - t0 < 1000:
		await RenderingServer.frame_post_draw
		frames.append(get_viewport().get_texture().get_image())
		stamps.append(Time.get_ticks_msec() - t0)
	# між перекиданням і тим, як пил улігся: тіло має лишатися там, де скінчилось перекидання
	var later: Dictionary = {}
	for ms: int in [1500, 2000, 2500, 3000]:
		while Time.get_ticks_msec() - t0 < ms:
			await RenderingServer.frame_post_draw
		later[ms] = get_viewport().get_texture().get_image()
	# пил улігся: кадр через 3,5 с після пострілу
	while Time.get_ticks_msec() - t0 < 3500:
		await RenderingServer.frame_post_draw
	var settled: Image = get_viewport().get_texture().get_image()
	for ms: int in later:
		(later[ms] as Image).save_png("%s/%s_fall_t%02d.png" % [out, tag, ms / 100])
	for i in frames.size():
		frames[i].save_png("%s/%s_fall_%03d.png" % [out, tag, i])
	print("UNIT fall frame times ms %s" % [stamps])
	settled.save_png("%s/%s_fall_35.png" % [out, tag])
	print("UNIT fall at %s: hp %d -> %d, figures %d -> %d" % [c, hp0, squad.hp, Casualties.figures(hp0, squad.max_hp()), Casualties.figures(squad.hp, squad.max_hp())])
	get_tree().quit()


## Пара для порівняння на поточному зумі: `<base>_nofade` (крони не гаснуть) і `<base>_noforest`
## (лісу нема); потім усе як було.
func _ab_pair(screen: BattleScreen, shots: Dictionary, base: String) -> void:
	var bv: BoardView = screen._board_view
	var keep: Array[Vector2i] = bv._forest._reveal.duplicate()
	bv.set_reveal_cells([] as Array[Vector2i], true)
	for f in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	shots[base + "_nofade.png"] = get_viewport().get_texture().get_image()
	bv._forest.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	shots[base + "_noforest.png"] = get_viewport().get_texture().get_image()
	bv._forest.visible = true
	bv.set_reveal_cells(keep, true)
	for f in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


## Шостий аргумент forest_deep: штурмове відділення (значок дронів) на клітинці лісу, довкола якої на дві
## клітинки ліс (якщо такої нема — на одну). Кадри _deep_z6, _deep_z8, _deep_z20 і на зумах 6 і 8 пари для порівняння:
## _nofade (крона не гасне) і _noforest (лісу нема).
func _forest_deep(screen: BattleScreen, map: MapData, out: String, tag: String) -> void:
	var m: MapData = map.duplicate(true)
	m.take_over_path(map.resource_path)
	var c := Vector2i(m.width / 2, m.height / 2)
	var deep := Vector2i(-1, -1)
	# ліс на дві клітинки довкола, а якщо такого нема — хоч на одну
	for ring in [2, 1]:
		for y in range(ring, m.height - ring):
			for x in range(ring, m.width - ring):
				var ok: bool = true
				for dy in range(-ring, ring + 1):
					for dx in range(-ring, ring + 1):
						if m.tiles[(y + dy) * m.width + x + dx] != Terrain.Kind.FOREST:
							ok = false
				var p := Vector2i(x, y)
				if ok and (deep.x < 0 or (p - c).length_squared() < (deep - c).length_squared()):
					deep = p
		if deep.x >= 0:
			break
	if deep.x < 0:
		push_error("unit_shot: на карті нема клітинки глибоко в лісі")
		get_tree().quit()
		return
	m.spawns = [{"type_id": 1, "owner": 0, "pos": deep, "facing": 2}]
	screen.setup(m, 2, 1)
	var rig: IsoCameraRig = screen.get_node("%CameraRig")
	for f in SETTLE_FRAMES:
		await get_tree().process_frame
	rig.center_on(deep)
	var shots: Dictionary = {}
	for z: float in [IsoCameraRig.MIN_ZOOM, 8.0, IsoCameraRig.MAX_ZOOM]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		shots["%s/%s_deep_z%d.png" % [out, tag, int(z)]] = get_viewport().get_texture().get_image()
	for z: float in [IsoCameraRig.MIN_ZOOM, 8.0]:
		rig.zoom_by(z / rig.zoom_level)
		for f in SETTLE_FRAMES * 2:
			await get_tree().process_frame
		await _ab_pair(screen, shots, "%s/%s_deep_z%d" % [out, tag, int(z)])
	for path: String in shots:
		(shots[path] as Image).save_png(path)
	print("UNIT forest_deep at %s" % deep)
	get_tree().quit()
