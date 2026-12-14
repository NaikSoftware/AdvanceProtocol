extends Node
## Які текстури бою лежать у відеопам'яті без стиснення: збирає текстури матеріалів усіх 3D-вузлів сцени бою
## (матеріали поверхонь, перекриття, параметри шейдерів) і друкує кожну нестиснуту з розміром і чи є міпи.
## Запуск (потрібне вікно): tools/godot_run.sh --path . res://tools/texture_audit.tscn -- river,crossroads,ridge
## Рядки TA: `TA raw <шлях> <ширина>x<висота> міпи <так/ні> <МіБ>`, підсумок `TA total ...`.

var _seen: Dictionary = {}


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var maps: PackedStringArray = args[0].split(",") if args.size() > 0 else PackedStringArray(["river"])
	for map: String in maps:
		var screen: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
		add_child(screen)
		screen.setup(load("res://maps/%s.tres" % map) as MapData, 2, 1)
		var ground: GroundSurface = (screen.get_node("%BoardView") as Node).get_node("Ground")
		ground.visible = false
		await ground.bake((screen.get_node("WeatherRig") as WeatherRig).applied_globals)
		for f in 30:
			await get_tree().process_frame
		_walk(screen)
		screen.free()
		await get_tree().process_frame
	var raw: float = 0.0
	var packed: float = 0.0
	for t: Texture2D in _seen:
		var img: Image = t.get_image()
		if img == null:
			continue
		var mib: float = img.get_data().size() / 1048576.0
		if img.is_compressed():
			packed += mib
		else:
			raw += mib
			print("TA raw %s %dx%d mips %s %.2f MiB" % [t.resource_path, img.get_width(), img.get_height(), "yes" if img.has_mipmaps() else "no", mib])
	print("TA total raw %.1f MiB, compressed %.1f MiB, textures %d" % [raw, packed, _seen.size()])
	get_tree().quit()


func _walk(n: Node) -> void:
	if n is MeshInstance3D or n is MultiMeshInstance3D or n is GeometryInstance3D:
		var gi := n as GeometryInstance3D
		_material(gi.material_override)
		_material(gi.material_overlay)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var m: Mesh = (n as MeshInstance3D).mesh
			for s in m.get_surface_count():
				_material((n as MeshInstance3D).get_surface_override_material(s) if (n as MeshInstance3D).get_surface_override_material(s) != null else m.surface_get_material(s))
		elif n is MultiMeshInstance3D and (n as MultiMeshInstance3D).multimesh != null and (n as MultiMeshInstance3D).multimesh.mesh != null:
			var mm: Mesh = (n as MultiMeshInstance3D).multimesh.mesh
			for s in mm.get_surface_count():
				_material(mm.surface_get_material(s))
	for c in n.get_children():
		_walk(c)


func _material(m: Material) -> void:
	if m == null:
		return
	if m is BaseMaterial3D:
		var b := m as BaseMaterial3D
		for p: int in BaseMaterial3D.TEXTURE_MAX:
			_tex(b.get_texture(p as BaseMaterial3D.TextureParam))
	elif m is ShaderMaterial:
		var sm := m as ShaderMaterial
		if sm.shader != null:
			for u: Dictionary in sm.shader.get_shader_uniform_list():
				if u["type"] == TYPE_OBJECT:
					_tex(sm.get_shader_parameter(u["name"]) as Texture)


func _tex(t: Texture) -> void:
	if t is Texture2D and not _seen.has(t) and (t as Texture2D).resource_path != "":
		_seen[t] = true
