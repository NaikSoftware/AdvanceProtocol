extends Node
## Важелі продуктивності на пристрої й на ПК: час GPU кадру бою та кадри «до/після» для кожного варіанта.
## Варіант — вмикач `func(on: bool)`, що міняє один параметр рушія без перезбірки. Заміри: River, запечена
## земля, масштаб 3D 0.6, без MSAA, зум 12; кожен варіант стоїть між двома замірами бази (частота GPU
## плаває), рядки `LV <варіант> <мс> base <a>/<b> delta <різниця>` з позначкою UNSTABLE, коли бази розійшлись.
## Кадри: `LVFRAME <мапа_зум> <варіант> max/mean/rms проти бази`; час стоїть (time_scale 0), дощ схований; на
## Android PNG у SAVE_DIR (adb pull), на ПК — у каталог з `-- <out_dir>`.
## Параметри (ПК): `-- <out_dir> [--frames-only] [--no-frames] [--variants a,b,c] [--shots river:12,ridge:6]`.

const ROUNDS: int = 7
## Раунд годиться, коли дві бази навколо варіанта розійшлись менш ніж на цю частку.
const BASE_TOLERANCE: float = 0.08
const SAVE_DIR: String = "/sdcard/Android/data/org.advanceprotocol.probe/files"
const SCALE: float = 0.6
## Варіанти за замовчуванням: на пристрої немає аргументів, тож перелік редагується тут.
const DEFAULT_VARIANTS: PackedStringArray = [
	"splits2", "splits1", "dist_fit", "noblend", "atlas1024", "aniso1", "aniso0", "far_fit", "rain_hide",
]
const DEFAULT_SHOTS: PackedStringArray = [
	"river:12", "river:6", "river:20", "crossroads:12", "ridge:12",
]

var _vp: RID
var _screen: BattleScreen
var _bv: BoardView
var _sun: DirectionalLight3D
var _cam: Camera3D
var _out: String = ""
var _variants: Dictionary = {}
var _state: Dictionary = {}


func _ready() -> void:
	OS.low_processor_usage_mode = false
	Engine.max_fps = 0
	_vp = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp, true)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	# На пристрої аргументів нема: їх кладуть файлом (adb push) — один рядок, ті самі ключі, що й на ПК.
	var cfg: String = SAVE_DIR + "/levers.cfg"
	if OS.get_name() == "Android" and FileAccess.file_exists(cfg):
		args = FileAccess.get_file_as_string(cfg).strip_edges().split(" ", false)
	var frames_only: bool = args.has("--frames-only")
	var names: PackedStringArray = DEFAULT_VARIANTS
	var shots: PackedStringArray = DEFAULT_SHOTS
	if args.size() > 0 and not args[0].begins_with("--"):
		_out = args[0]
		DirAccess.make_dir_recursive_absolute(_out)
	var i: int = args.find("--variants")
	if i >= 0:
		names = args[i + 1].split(",")
	i = args.find("--shots")
	if i >= 0:
		shots = args[i + 1].split(",")
	await _open("river", 12.0)
	_build_variants()
	print("LV info far %.0f near %.2f dist %.2f shadow_max %.1f mode %d tex_mem %.1f MiB vid_mem %.1f MiB" % [
		_cam.far, _cam.near, _cam.global_position.distance_to(_screen.get_node("%CameraRig").global_position),
		_sun.directional_shadow_max_distance, _sun.directional_shadow_mode,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0])
	if not frames_only:
		await get_tree().create_timer(8.0).timeout
		await _measure(names)
	if not args.has("--no-frames"):
		await _frames(names, shots)
	print("LV DONE")
	get_tree().quit()


func _open(map: String, zoom: float) -> void:
	if _screen != null:
		_screen.free()
		await get_tree().process_frame
	get_tree().root.scaling_3d_scale = SCALE
	get_tree().root.msaa_3d = Viewport.MSAA_DISABLED
	_screen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
	add_child(_screen)
	_screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
	_bv = _screen.get_node("%BoardView")
	var ground: GroundSurface = _bv.get_node("Ground")
	ground.visible = false
	await ground.bake((_screen.get_node("WeatherRig") as WeatherRig).applied_globals)
	ground.visible = true
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	rig.center_on(MatchService.state.units_of(0)[0].pos)
	rig.zoom_by(zoom / rig.zoom_level)
	_sun = _screen.get_node("WeatherRig/Sun")
	_cam = get_viewport().get_camera_3d()
	_state = {
		"mode": _sun.directional_shadow_mode, "max": _sun.directional_shadow_max_distance,
		"blend": _sun.directional_shadow_blend_splits, "far": _cam.far,
	}


func _build_variants() -> void:
	var rain: Node3D = _screen.get_node("WeatherRig/Rain")
	_variants = {
		"splits2": func(on: bool) -> void: _sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if on else _state["mode"],
		"splits1": func(on: bool) -> void: _sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if on else _state["mode"],
		"nb_splits2": func(on: bool) -> void:
			_sun.directional_shadow_blend_splits = not on and _state["blend"]
			_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if on else _state["mode"],
		"nb_dist60": func(on: bool) -> void:
			_sun.directional_shadow_blend_splits = not on and _state["blend"]
			_sun.directional_shadow_max_distance = 60.0 if on else _state["max"],
		"nb_dist60_s2": func(on: bool) -> void:
			_sun.directional_shadow_blend_splits = not on and _state["blend"]
			_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if on else _state["mode"]
			_sun.directional_shadow_max_distance = 60.0 if on else _state["max"],
		"dist_fit": func(on: bool) -> void: _sun.directional_shadow_max_distance = _shadow_fit() if on else _state["max"],
		"dist60": func(on: bool) -> void: _sun.directional_shadow_max_distance = 60.0 if on else _state["max"],
		"dist40": func(on: bool) -> void: _sun.directional_shadow_max_distance = 40.0 if on else _state["max"],
		"noblend": func(on: bool) -> void: _sun.directional_shadow_blend_splits = not on and _state["blend"],
		"atlas1024": func(on: bool) -> void: RenderingServer.directional_shadow_atlas_set_size(1024 if on else _atlas_base(), true),
		"atlas4096": func(on: bool) -> void: RenderingServer.directional_shadow_atlas_set_size(4096 if on else _atlas_base(), true),
		"aniso1": func(on: bool) -> void: get_viewport().anisotropic_filtering_level = Viewport.ANISOTROPY_2X if on else Viewport.ANISOTROPY_4X,
		"aniso0": func(on: bool) -> void: get_viewport().anisotropic_filtering_level = Viewport.ANISOTROPY_DISABLED if on else Viewport.ANISOTROPY_4X,
		"far_fit": func(on: bool) -> void: _cam.far = 200.0 if on else _state["far"],
		"sq1": func(on: bool) -> void: RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW if on else RenderingServer.SHADOW_QUALITY_SOFT_LOW),
		"sq3": func(on: bool) -> void: RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH if on else RenderingServer.SHADOW_QUALITY_SOFT_LOW),
		"mipbias1": func(on: bool) -> void: get_viewport().texture_mipmap_bias = 1.0 if on else 0.0,
		"cull_back": func(on: bool) -> void: _cull_back(on),
		"rain_hide": func(on: bool) -> void: rain.visible = not on,
	}


func _atlas_base() -> int:
	return int(ProjectSettings.get_setting_with_override("rendering/lights_and_shadows/directional_shadow/size"))


## Найдальша точка дошки в кадрі за дальністю вздовж погляду камери — крайній кут дошки на найбільшому зумі.
func _shadow_fit() -> float:
	var b: Board = MatchService.state.board
	var rig: IsoCameraRig = _screen.get_node("%CameraRig")
	var far: float = 0.0
	var fwd: Vector3 = -_cam.global_transform.basis.z
	for c: Vector2i in [Vector2i(0, 0), Vector2i(b.width - 1, 0), Vector2i(0, b.height - 1), Vector2i(b.width - 1, b.height - 1)]:
		far = maxf(far, (rig.cell_to_world(c) - _cam.global_position).dot(fwd))
	return far


func _measure(names: PackedStringArray) -> void:
	var deltas: Dictionary = {}
	var bases: Array[float] = []
	for r in ROUNDS:
		for name: String in names:
			if not _variants.has(name):
				print("LV UNKNOWN ", name)
				continue
			var t: Callable = _variants[name]
			var a: Array = await _gpu()
			t.call(true)
			var off: Array = await _gpu()
			t.call(false)
			var b: Array = await _gpu()
			var ok: bool = absf(a[0] - b[0]) <= BASE_TOLERANCE * (a[0] + b[0]) * 0.5
			var flag: String = "" if ok else " DISCARD"
			if ok:
				if not deltas.has(name):
					deltas[name] = []
				(deltas[name] as Array).append(off[0] - (a[0] + b[0]) * 0.5)
				bases.append((a[0] + b[0]) * 0.5)
			print("LV %s %.2f base %.2f/%.2f delta %.2f%s" % [name, off[0], a[0], b[0], off[0] - (a[0] + b[0]) * 0.5, flag])
	bases.sort()
	if not bases.is_empty():
		print("LV SUMMARY base median %.2f range %.2f..%.2f rounds %d" % [bases[bases.size() / 2], bases[0], bases[-1], bases.size()])
	for name: String in deltas:
		var d: Array = deltas[name]
		d.sort()
		print("LV SUMMARY %s delta median %.2f range %.2f..%.2f valid %d/%d" % [name, d[d.size() / 2], d[0], d[-1], d.size(), ROUNDS])


func _frames(names: PackedStringArray, shots: PackedStringArray) -> void:
	for s: String in shots:
		var map: String = s.get_slice(":", 0)
		var zoom: float = float(s.get_slice(":", 1))
		Engine.time_scale = 1.0
		await _open(map, zoom)
		_build_variants()
		await get_tree().create_timer(8.0).timeout
		Engine.time_scale = 0.0
		for r: Node in get_tree().root.find_children("Rain", "Node3D", true, false):
			(r as Node3D).visible = false
		var tag: String = "%s_z%d" % [map, int(zoom)]
		await _shot(4.0)
		var base: Image = await _shot()
		var base2: Image = await _shot()
		_save(base, "%s_base" % tag)
		print("LVFRAME %s base_vs_base %s" % [tag, _metrics(base, base2)])
		for name: String in names:
			if name == "rain_hide" or not _variants.has(name):
				continue
			(_variants[name] as Callable).call(true)
			await _shot()
			var img: Image = await _shot()
			(_variants[name] as Callable).call(false)
			_save(img, "%s_%s" % [tag, name])
			print("LVFRAME %s %s %s" % [tag, name, _metrics(img, base)])
	Engine.time_scale = 1.0


func _metrics(a: Image, b: Image) -> String:
	var m: Dictionary = a.compute_image_metrics(b, false)
	return "max %d mean %.4f rms %.3f" % [int(m["max"]), m["mean"], m["root_mean_squared"]]


func _save(img: Image, name: String) -> void:
	if OS.get_name() == "Android":
		DirAccess.make_dir_recursive_absolute(SAVE_DIR)
		print("LVFRAME save %s %s" % [name, error_string(img.save_png("%s/%s.png" % [SAVE_DIR, name]))])
	elif _out != "":
		img.save_png("%s/%s.png" % [_out, name])


func _shot(wait: float = 1.5) -> Image:
	await get_tree().create_timer(wait, true, false, true).timeout
	for f in 10:
		await RenderingServer.frame_post_draw
	return get_viewport().get_texture().get_image()


## Медіана GPU 30 кадрів; дві медіани поспіль мусять збігтися в межах 3 %. [мс, чи збіглися].
func _gpu() -> Array:
	# Перекомпіляція конвеєрів після зміни — поза заміром.
	await get_tree().create_timer(1.5).timeout
	var prev: float = -1.0
	for attempt in 4:
		for f in 20:
			await RenderingServer.frame_post_draw
		var t: Array[float] = []
		for f in 30:
			await RenderingServer.frame_post_draw
			t.append(RenderingServer.viewport_get_measured_render_time_gpu(_vp))
		t.sort()
		if prev > 0.0 and absf(t[15] - prev) <= 0.03 * prev:
			return [t[15], true]
		prev = t[15]
	return [prev, false]


## Двобічні матеріали пропсів: на ввімкнення — зворотні грані відсікаються, на вимкнення повертається, як було.
func _cull_back(on: bool) -> void:
	var changed: int = 0
	var kinds: Dictionary = {}
	for n: Node in _bv.get_node("Props").find_children("*", "GeometryInstance3D", true, false):
		var mats: Array[Material] = [(n as GeometryInstance3D).material_override]
		var m: Mesh = null
		if n is MeshInstance3D:
			m = (n as MeshInstance3D).mesh
		elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null:
			m = (n as MultiMeshInstance3D).multimesh.mesh
		if m != null:
			for i in m.get_surface_count():
				mats.append(m.surface_get_material(i))
		for mat: Material in mats:
			if mat == null:
				continue
			var key: String = "%s cull=%d" % [mat.get_class(), (mat as BaseMaterial3D).cull_mode if mat is BaseMaterial3D else -1]
			if on:
				kinds[key] = int(kinds.get(key, 0)) + 1
			var bm := mat as BaseMaterial3D
			if bm == null:
				continue
			if on and bm.cull_mode == BaseMaterial3D.CULL_DISABLED:
				bm.cull_mode = BaseMaterial3D.CULL_BACK
				bm.set_meta(&"lv_was_double", true)
				changed += 1
			elif not on and bm.has_meta(&"lv_was_double"):
				bm.cull_mode = BaseMaterial3D.CULL_DISABLED
				bm.remove_meta(&"lv_was_double")
	if on:
		print("LV cull_back materials %d kinds %s" % [changed, kinds])
