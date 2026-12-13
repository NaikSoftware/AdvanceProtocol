// Хвіст фрагмента землі (тіло): шрами бою під маскою `seen` глядача (§3.5), тінь хмар і імла кільця.
// Ні шрамів, ні хмар у запіканні нема: шрами — свої в кожного глядача, хмари пливуть.
// Чекає: alb, rough, refl, p, haze, line_a. Лишає scar_dark.
		float scar_dark = 0.0;
		if (has_scars) {
			vec2 suv = (p + 0.5) / scar_size;
			// За дошкою — нуль: інакше край текстури тягнеться смугою через усе кільце.
			float inside = step(0.0, suv.x) * step(0.0, suv.y) * step(suv.x, 1.0) * step(suv.y, 1.0);
			vec4 sc = texture(scar_map, suv) * texture(scar_seen, suv).r * inside;
			// Ядро плями L* 10–15 на екрані: альбедо майже чорне, бо імла й відблиск неба
			// поверх нього самі піднімають його на 6–8 L*. Попіл — сірі цятки L* 45–55.
			scar_dark = sc.r;
			alb = mix(alb, vec3(0.004, 0.0037, 0.0034), sc.r * 0.95);
			alb = mix(alb, vec3(0.16, 0.155, 0.15), sc.a * 0.6);
			rough = mix(rough, 1.0, sc.r);
			refl *= 1.0 - sc.r;
		}
		// Тінь хмари: плями ~10 клітинок, пливуть ~0.5 клітинки/с (4 м/с), тож пляма минає точку
		// за 15–20 с. Край вузький (0.52–0.64), щоб тінь читалась плямою, а не загальною рябизною.
		if (cloud_shadow_strength * fx_cloud_shadows > 0.0) {
#ifdef GP_C2
			float cloud = smoothstep(0.52, 0.64, cloud_v);
#else
			float cloud = smoothstep(0.52, 0.64, fbm(p * 0.04 + TIME * vec2(0.02, 0.008)));
#endif
			alb *= 1.0 - cloud_shadow_strength * fx_cloud_shadows * cloud;
		}

		FOG = vec4(0.0);
		if (surround) {
			alb = surround_grade(alb, haze.a);
			refl = surround_grade(refl, haze.a);
			FOG = surround_fog(haze, line_a);
		}
