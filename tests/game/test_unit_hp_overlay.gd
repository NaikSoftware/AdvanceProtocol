extends GutTest
## Смуги й числа HP над юнітами малює 2D-шар (`UnitHpOverlay`) на повній роздільності екрана, а не
## 3D-вид у масштабі рендера: на 50 % 3D «100/100» читалось би «100/1C0». Label3D і Sprite3D лишаються
## вузлами стану (текст, видимість, місце), з яких шар бере прямокутники тими самими формулами, що й
## `UnitScreenBox` — тег обходить рівно те, що намальовано.

const UnitViewScene := preload("res://game/battle/unit_view.tscn")
const RigScene := preload("res://game/camera/iso_camera_rig.tscn")

var overlay: UnitHpOverlay
var rig: IsoCameraRig


func before_each() -> void:
	rig = RigScene.instantiate()
	add_child_autofree(rig)
	rig.set_bounds(Vector2i(12, 12))
	rig.center_on(Vector2i(6, 6))
	overlay = UnitHpOverlay.new()
	overlay.rig = rig
	add_child_autofree(overlay)


func _view(type_id: int = 5, pos: Vector2i = Vector2i(6, 6), owner: int = 0, id: int = 1) -> UnitView:
	var view: UnitView = UnitViewScene.instantiate()
	view.hp_overlay = overlay
	add_child_autofree(view)
	view.bind(Unit.create(id, type_id, owner, pos, 0))
	return view


func test_the_3d_label_and_bar_carry_state_but_do_not_render() -> void:
	var view := _view()
	assert_eq(overlay.count(), 1)
	assert_eq(view._hp_label.layers, 0, "число HP малює 2D-шар, а не Label3D")
	assert_eq(view._hp_bar.layers, 0, "смугу HP малює 2D-шар, а не Sprite3D")


func test_without_an_overlay_the_3d_parts_still_draw() -> void:
	var view: UnitView = UnitViewScene.instantiate()
	add_child_autofree(view)
	view.bind(Unit.create(1, 5, 0, Vector2i(2, 3), 0))
	assert_ne(view._hp_label.layers, 0)
	assert_ne(view._hp_bar.layers, 0)


## Прямокутники — ті самі, що бачить тег (UnitScreenBox): той самий розмір на кожному зумі, що й у Label3D.
func test_rects_are_exactly_the_screen_boxes_of_the_3d_parts() -> void:
	var view := _view()
	for zoom: float in [6.0, 12.0, 20.0]:
		rig.set_zoom(zoom)
		var e: Dictionary = overlay.entries()[0]
		assert_eq(e["label_rect"], UnitScreenBox.label_rect(view, rig), "число, зум %s" % zoom)
		assert_eq(e["bar_rect"], UnitScreenBox.part_rect(view._hp_bar, rig), "смуга, зум %s" % zoom)


## Кегль на екрані: ширина рядка в шрифті Label3D × масштаб = ширина прямокутника числа.
func test_text_scale_maps_the_label_font_onto_its_screen_rect() -> void:
	var view := _view()
	view.set_hp(88, 400)
	rig.set_zoom(12.0)
	var e: Dictionary = overlay.entries()[0]
	assert_eq(e["text"], "88/400")
	var font: Font = ThemeDB.fallback_font
	var w: float = font.get_string_size("88/400", HORIZONTAL_ALIGNMENT_LEFT, -1.0, view._hp_label.font_size).x
	assert_almost_eq(float(e["scale"]) * w, (e["label_rect"] as Rect2).size.x, 0.001)
	assert_eq(e["origin"], rig.unproject(view._hp_label.global_position), "рядок центрований на точці Label3D")


func test_bar_row_is_the_owner_and_fill_width() -> void:
	var view := _view(5, Vector2i(6, 6), 1)
	view.set_hp(200, 400)
	var e: Dictionary = overlay.entries()[0]
	assert_eq(e["row"], view.hp_bar_layer())
	assert_eq(e["row"], UnitHpOverlay.fills_per_owner() + 23, "власник 1, заливка 23 з 46")


## Атлас смуг — рядки по 6 px, той самий малюнок, що й у спрайта: заливка й рамка не змінились.
func test_bar_atlas_rows_are_the_sprite_images() -> void:
	var atlas: Image = UnitHpOverlay.bar_atlas().get_image()
	var h: int = UnitView._HP_BAR_SIZE.y
	assert_eq(atlas.get_size(), Vector2i(UnitView._HP_BAR_SIZE.x, h * UnitHpOverlay.layer_count()))
	for row: int in [0, 23, 46, 93, UnitHpOverlay.layer_count() - 1]:
		var want: Image = UnitView.hp_bar_image(row % UnitHpOverlay.fills_per_owner(), row / UnitHpOverlay.fills_per_owner())
		assert_eq(atlas.get_region(Rect2i(0, row * h, want.get_width(), h)).get_data(), want.get_data(), "рядок %d" % row)


## §3.5: чого нема на дошці, того нема й над нею — ні загиблого, ні схованого, ні звільненого вузла.
func test_a_dead_or_hidden_unit_draws_nothing() -> void:
	var a := _view(5, Vector2i(5, 6), 0, 1)
	var b := _view(0, Vector2i(7, 6), 0, 2)
	assert_eq(overlay.entries().size(), 2)
	a.play_destroyed()
	assert_eq(_ids(), [2], "загиблий — без смуги й числа")
	b.visible = false
	assert_eq(_ids(), [], "схований вузол — нічого")


func test_a_freed_or_queued_view_is_gone_at_once() -> void:
	var a := _view(5, Vector2i(5, 6), 0, 1)
	var b := _view(0, Vector2i(7, 6), 0, 2)
	a.queue_free()
	assert_eq(_ids(), [2], "вузол у черзі на звільнення вже не малюється: кадр до звільнення не показує старий хід")
	b.free()
	assert_eq(overlay.count(), 1)
	assert_eq(_ids(), [])


## Дальні спершу: ближчий підпис лягає поверх дальнього, як у 3D-проході прозорих.
func test_entries_go_far_to_near() -> void:
	_view(5, Vector2i(6, 9), 0, 1)
	_view(5, Vector2i(6, 3), 0, 2)
	_view(5, Vector2i(6, 6), 0, 3)
	var d: Array[float] = []
	for e: Dictionary in overlay.entries():
		d.append(float(e["depth"]))
	var sorted := d.duplicate()
	sorted.sort()
	sorted.reverse()
	assert_eq(d, sorted)


## Нерухомий екран кадру не будить: перемальовка — лише на зміну камери, юніта чи HP.
func test_redraw_is_requested_only_by_changes() -> void:
	var view := _view()
	var n: int = overlay.redraw_requests
	view.set_hp(50, 400)
	assert_gt(overlay.redraw_requests, n, "HP")
	n = overlay.redraw_requests
	view.position += Vector3(1.0, 0.0, 0.0)
	# Сповіщення про зміну перетворення рушій доставляє в кінці кроку дерева.
	await get_tree().process_frame
	assert_gt(overlay.redraw_requests, n, "юніт зрушив")
	n = overlay.redraw_requests
	view._hp_label.visible = false
	assert_gt(overlay.redraw_requests, n, "схований підпис")
	n = overlay.redraw_requests
	rig.view_changed.emit()
	assert_gt(overlay.redraw_requests, n, "камера")
	n = overlay.redraw_requests
	view.free()
	assert_gt(overlay.redraw_requests, n, "юніт пішов")
	n = overlay.redraw_requests
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(overlay.redraw_requests, n, "без змін — без перемальовки")


func _ids() -> Array:
	var out: Array = []
	for e: Dictionary in overlay.entries():
		out.append((e["view"] as UnitView)._unit_id)
	return out
