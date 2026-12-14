extends GutTest
## Лічильник кадрів: показує частоту й середній кадр за вікно, і сам не будить спокійний екран.

const FpsCounter := preload("res://game/ui/fps_counter.gd")


var _orig_locale: String


func before_each() -> void:
	_orig_locale = TranslationServer.get_locale()


func after_each() -> void:
	TranslationServer.set_locale(_orig_locale)


func test_text_shows_rate_and_mean_frame_time() -> void:
	# 30 кадрів за 0,5 с — 60 кадрів/с, кадр 16,7 мс.
	TranslationServer.set_locale("en")
	assert_eq(FpsCounter.text_for(30, 500_000), "60 FPS · 16.7 ms")
	assert_eq(FpsCounter.text_for(9, 500_000), "18 FPS · 55.6 ms")


func test_text_is_localised() -> void:
	TranslationServer.set_locale("uk")
	assert_eq(FpsCounter.text_for(30, 500_000), "60 к/с · 16.7 мс")
	var c: CanvasLayer = FpsCounter.new()
	add_child_autofree(c)
	assert_eq(c.label().text, "— к/с")


## Зміна напису сама малює один кадр: якщо за вікно намальовано лише його, екран спокійний і напис
## лишається старим, інакше лічильник будив би екран двічі на секунду.
func test_idle_screen_keeps_stale_value() -> void:
	assert_false(FpsCounter.should_update(0))
	assert_false(FpsCounter.should_update(1))
	assert_false(FpsCounter.should_update(2))
	assert_true(FpsCounter.should_update(3))


func test_counter_is_small_and_below_the_player_chip() -> void:
	var c: CanvasLayer = FpsCounter.new()
	add_child_autofree(c)
	var label: Label = c.label()
	assert_eq(label.position.y, FpsCounter.TOP)
	assert_true(label.position.x >= FpsCounter.LEFT)
	assert_eq(label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "напис не ловить дотики")
