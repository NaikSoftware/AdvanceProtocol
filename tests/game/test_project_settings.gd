extends GutTest
## Налаштування проєкту, від яких залежить вигляд на телефоні.

## Фаза 5a: дощ, відбиття й текстурна земля — під Mobile (Vulkan), а не під
## gl_compatibility; той лишається запасним для старих пристроїв (§5).
func test_phones_use_the_mobile_renderer() -> void:
	assert_eq(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile"), "mobile")

## Заставка запуску — притемнений малюнок меню: cover, без штучної витримки.
func test_boot_splash_is_dimmed_menu_still() -> void:
	assert_eq(ProjectSettings.get_setting("application/boot_splash/image"), "res://assets/ui/splash.png")
	assert_eq(ProjectSettings.get_setting("application/boot_splash/bg_color"), Color(0.0118, 0.0157, 0.0235, 1))
	# 4 = Cover у списку «Disabled,Keep,Keep Width,Keep Height,Cover,Ignore».
	assert_eq(ProjectSettings.get_setting("application/boot_splash/stretch_mode"), 4)
	assert_eq(ProjectSettings.get_setting("application/boot_splash/minimum_display_time"), 0)
	# Рушій приймає лише PNG: перевіряємо сигнатуру, а не декодуємо (це не експортується).
	var f := FileAccess.open("res://assets/ui/splash.png", FileAccess.READ)
	assert_eq(f.get_buffer(4), PackedByteArray([0x89, 0x50, 0x4E, 0x47]))
