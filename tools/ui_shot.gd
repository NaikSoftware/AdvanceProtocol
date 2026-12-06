extends Node
## Допоміжний інструмент для скріншотів екранів UI на заданому розмірі вікна.
## НЕ входить у гру — лише для візуальної перевірки респонсивності.
## Запуск:
##   $GODOT --path . res://tools/ui_shot.tscn -- <scene> <out.png|out.jpg> <w> <h> [locale] [key=value ...] [call=method[:arg]]
## Після локалі: `key=value` задає рядкову властивість екрана до входу в дерево (шлях збереження,
## каталог карт), `call=метод[:аргумент]` викликає метод після того, як екран устоявся
## (аргумент-число передається числом, інакше рядком). Аргументи на `--` ігноруються, тож
## `--ui-dpi` досягає UiScale. Автолоади присутні (звичайний main loop), тож _ready екранів не
## падає на SceneRouter.

func _ready() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 4:
		push_error("ui_shot: очікую <scene> <out> <w> <h> [locale] [key=value] [call=method[:arg]]")
		get_tree().quit(1)
		return
	var scene_path: String = a[0]
	var out_path: String = a[1]
	var w: int = int(a[2])
	var h: int = int(a[3])
	var locale: String = "uk"
	var props: Dictionary = {}
	var calls: Array[String] = []
	for i in range(4, a.size()):
		var arg: String = a[i]
		if arg.begins_with("--"):
			continue
		if arg.begins_with("call="):
			calls.append(arg.trim_prefix("call="))
		elif "=" in arg:
			props[arg.get_slice("=", 0)] = arg.substr(arg.find("=") + 1)
		else:
			locale = arg

	TranslationServer.set_locale(locale)
	var win: Window = get_window()
	win.size = Vector2i(w, h)

	var inst: Node = (load(scene_path) as PackedScene).instantiate()
	for key in props:
		inst.set(key, props[key])
	get_tree().root.add_child.call_deferred(inst)

	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	for spec in calls:
		var method: String = spec.get_slice(":", 0)
		var call_args: Array = []
		if ":" in spec:
			var raw: String = spec.substr(spec.find(":") + 1)
			call_args.append(int(raw) if raw.is_valid_int() else raw)
		inst.callv(method, call_args)
		await get_tree().process_frame
		await get_tree().process_frame
	if not calls.is_empty():
		await get_tree().create_timer(0.3).timeout

	var img: Image = get_viewport().get_texture().get_image()
	var err: int = img.save_jpg(out_path, 0.92) if out_path.ends_with(".jpg") else img.save_png(out_path)
	if err != OK:
		push_error("ui_shot: не зберігся кадр (%d)" % err)
	get_tree().quit()
