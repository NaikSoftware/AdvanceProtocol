// Динамічна частина фрагмента землі (тіло): усе, що йде за часом (TIME) чи за камерою, — брижа й бризки
// дощу, відбиття неба в калюжах і вікнах болота. Чекає: alb, nxy, puddle, pool, pool_ctr, wet, ps, mx, rv_all,
// p, dpx, dpy, world_pos. Лишає refl (відбите небо, ще без sky_reflection_gain).
		// Дощ на воді — ті самі кола, що й на річці, плюс повільна брижа від вітру: небо у воді
		// тоді не рівна пляма, а йде градієнтом і ворушиться.
		float rv = puddle > 0.0 && fx_rain_ripples > 0.0 ? rv_all : 0.0;
#ifdef GP_C3
		// Варіант заміру: вітер лише на калюжі, бризки лише там, де клітинка не дрібніша за ~4 px.
		vec2 wind = vec2(0.0);
		if (puddle > 0.0) {
			wind = vec2(vnoise(p * 6.0 + vec2(TIME * 0.35, 0.0)), vnoise(p * 6.0 + vec2(17.0, TIME * 0.3))) - 0.5;
		}
#else
		vec2 wind = vec2(vnoise(p * 6.0 + vec2(TIME * 0.35, 0.0)), vnoise(p * 6.0 + vec2(17.0, TIME * 0.3))) - 0.5;
#endif
		vec2 ripple = puddle > 0.0 ? (rv > 0.0 ? rain_ripples(p, TIME) * (1.2 + 1.5 * pool) * wet * rv : vec2(0.0)) + wind * 0.7 * pool : vec2(0.0);
		// Калюжа й вікно болота матові для світла: небо в них — лише EMISSION з обмеженою часткою
		// нижче. Глянець через звичайне освітлення додавав зонд і сонце — біле дзеркало, світлий
		// обвід по краю й білі цятки на колах дощу.
		nxy += ripple * puddle;
		// Бризки від крапель на землі й дорозі: у клітинці 0.5 м раз на 2.5 с на ~0.12 с світлішає
		// пляма ~10 см (у 40 % клітинок). Лише в дощ; здалеку, коли клітинка менша за ~4 px,
		// гаснуть — інакше мерехтіли б окремими пікселями.
#ifdef GP_C3
		float splash_vis = 1.0 - smoothstep(0.12, 0.25, length(16.0 * (abs(dpx) + abs(dpy))));
		if (wet > 0.0 && fx_rain_ripples > 0.0 && splash_vis > 0.0) {
#else
		if (wet > 0.0 && fx_rain_ripples > 0.0) {
#endif
			vec2 sq = p * 16.0;
			vec2 sc = floor(sq);
			float sh = hash12(sc + 3.0);
			float st = fract(TIME * 0.4 + sh);
			vec2 so = vec2(hash12(sc + 7.0), hash12(sc + 13.0)) * 0.6 + 0.2;
			float splash = step(0.6, hash12(sc + 19.0)) * (1.0 - smoothstep(0.0, 0.05, st))
					* (1.0 - smoothstep(0.1, 0.22, length(fract(sq) - so)))
					* (1.0 - smoothstep(0.12, 0.25, length(16.0 * (abs(dpx) + abs(dpy)))));
			// На воді — кола, не бризки: світла цятка на темному вікні читалась білою крапкою.
			alb = mix(alb, alb * 1.6 + 0.015, splash * wet * (1.0 - puddle));
		}
		// Мокрий асфальт відбиває ~3 % неба: шорсткість 0.5 під похмурим небом сама відблиску майже
		// не дає; небо видно в калюжах (puddle).
		float mirror = max(max(puddle * mix(2.5, 5.0, ps), pool * 6.0), mx);
		vec3 refl = vec3(0.0);
		if (mirror > 0.0 && sky_reflection_gain * fx_sky_reflection > 0.0) {
			// Як overcast_reflection (F0 0.1), але частку неба обмежено PUDDLE_SKY_MAX: на скісному
			// куті вага 2.5 інакше дає майже біле дзеркало.
			vec3 nw = slope_to_world(ripple);
			vec3 vw = normalize(CAMERA_POSITION_WORLD - world_pos);
			float fr = 0.1 + 0.9 * pow(1.0 - clamp(dot(nw, vw), 0.0, 1.0), 3.0);
			float sky_cap = mix(mix(PUDDLE_SKY_MAX, PAVED_PUDDLE_SKY, ps), mix(POOL_SKY_MAX, POOL_SKY_CENTRE, pool_ctr), pool);
#ifdef GP_C1
			refl = sky_v * min(fr * mirror, sky_cap);
#else
			refl = overcast_sky_at(reflect(-vw, nw), TIME, sky_clear) * min(fr * mirror, sky_cap);
#endif
			float murk_k = clamp(water_murk, 0.0, 1.0);
			refl = mix(refl, vec3(dot(refl, vec3(0.2126, 0.7152, 0.0722))) * vec3(0.92, 0.98, 1.02),
					murk_k) * (1.0 - 0.8 * murk_k) * (1.0 - 0.35 * pool);
			// Калюжа на дорозі відбиває нейтральне сіре небо, без синього відтінку.
			refl = mix(refl, vec3(dot(refl, vec3(0.2126, 0.7152, 0.0722))), 0.85 * ps);
		}
