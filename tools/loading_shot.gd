extends Node
## Знімки екрана завантаження в реальному часі: ранній і середній етап, повна смуга, середина
## вицвітання, гейт після переходу. НЕ входить у гру.
## Запуск (вікно за розміром кадру й --ui-dpi, як у tools/start_shots.sh):
##   tools/godot_run.sh --path . res://tools/loading_shot.tscn -- <карта> <каталог> <w> <h> <локаль> <префікс> [continue] --ui-dpi=N
## Кадри копимо в пам'ять і пишемо на диск у кінці: save_png блокує на ~1 с і зсунув би часові знімки.

func _ready() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() < 6:
		push_error("loading_shot: очікую <карта> <каталог> <w> <h> <локаль> <префікс> [continue]")
		get_tree().quit(1)
		return
	var map_path: String = a[0]
	var out_dir: String = a[1]
	var prefix: String = a[5]
	TranslationServer.set_locale(a[4])
	get_window().size = Vector2i(int(a[2]), int(a[3]))
	DirAccess.make_dir_recursive_absolute(out_dir)
	# Корінь ще збирає дітей: add_child у _ready падає.
	await get_tree().process_frame

	var service: Node = MatchService
	var save: String = "user://loading_shot_save.json"
	if a.size() > 6 and a[6] == "continue":
		service.configure(map_path, 2, 7)
		var seeder: BattleScreen = (load("res://game/battle/battle_screen.tscn") as PackedScene).instantiate()
		get_tree().root.add_child(seeder)
		seeder.save_path = save
		seeder.launch(service)
		service.save_current(save)
		seeder.free()
		service.load_saved(save)
	else:
		service.configure(map_path, 2, 7)

	var loader: LoadingScreen = (load("res://game/ui/loading_screen.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(loader)
	var shots: Dictionary = {}
	var handed: Array[BattleScreen] = []
	loader.handed_over.connect(func(b: BattleScreen) -> void: handed.append(b))
	var t0: int = Time.get_ticks_msec()
	var last_stage: int = -1
	var last_us: int = Time.get_ticks_usec()
	var worst_ms: float = 0.0
	while handed.is_empty() and Time.get_ticks_msec() - t0 < 150000:
		await get_tree().process_frame
		if not is_instance_valid(loader):
			break
		if loader.stage != last_stage:
			last_stage = loader.stage
			print("loading_shot: етап %d, %d мс" % [last_stage, Time.get_ticks_msec() - t0])
		# Кадр читаємо після малювання, інакше знімок відстає на кадр від того, що показує стан.
		var key: String = ""
		if not shots.has("early") and loader.stage == 0 and Engine.get_process_frames() > 4:
			key = "early"
		elif not shots.has("mid") and loader.stage >= 3:
			key = "mid"
		elif not shots.has("full") and loader.value >= 0.999 and loader.fade_tween == null:
			key = "full"
		elif not shots.has("fade") and loader.fade_tween != null and loader.fade_tween.is_valid() \
				and (loader.get_node("%Fade") as CanvasGroup).modulate.a <= 0.36:
			key = "fade"
		if loader.fade_tween != null:
			worst_ms = maxf(worst_ms, float(Time.get_ticks_usec() - last_us) / 1000.0)
		last_us = Time.get_ticks_usec()
		if key != "":
			await RenderingServer.frame_post_draw
			shots[key] = get_viewport().get_texture().get_image()
			if key == "fade":
				print("loading_shot: вицвітання, альфа завантажувача %.3f" % (loader.get_node("%Fade") as CanvasGroup).modulate.a)
	print("loading_shot: найдовший кадр під час вицвітання, мс: %.1f" % worst_ms)
	if not handed.is_empty():
		await get_tree().create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		shots["gate"] = get_viewport().get_texture().get_image()
	for k: String in shots:
		(shots[k] as Image).save_jpg("%s/%s_%s.jpg" % [out_dir, prefix, k], 0.92)
	print("loading_shot: ", shots.keys())
	for p in [save, save + ".map", save + ".replay"]:
		DirAccess.remove_absolute(p)
	get_tree().quit()
