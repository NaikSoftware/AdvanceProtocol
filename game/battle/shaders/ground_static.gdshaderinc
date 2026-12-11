// Статична частина фрагмента землі (тіло, не функція): усе, що не залежить ні від часу, ні від камери.
// Від камери — лише через змінні, які ставить шейдер, що це включає: cam_dist тут не читається.
// Чекає оголошених: world_pos, p, dpx, dpy, rf, fwv, dxy_x, dxy_y, dzy_x, dzy_y, shore_mask, curvature,
// bar_mask, hill_shade, slope_tan, g_wn (світова нормаль рельєфу), pom_fade, pom_dir, detail_fade,
// forest_fade, shade_fade. Лишає: alb, nxy, rough, puddle, pool, pool_ctr, wet, shore, bar_w, pm,
// rock_dbg, bank_amt, road_mul, road_cov, rt, top, ps (калюжа на твердому покритті) і mx (дзеркало
// мокрого берега й асфальту поза калюжами).
		float above_m = (world_pos.y - water_level) / 0.125;
#ifdef GROUND_BAKE
		// Для деталі біля камери (легкий шейдер): шар, чия текстура найбільше видна в пікселі, і з якою вагою.
		int dom_layer = -1;
		float dom_w = 0.0;
		int road_t1 = 0;
#endif

		// Класи покриття: згладжена білінійна (вага Ерміта — опуклий кут клітинки стає овалом, а не
		// ромбом) у точці, зсунутій повернутим шумом. Три найсильніші класи, смуга CLASS_BAND.
		float core_r = length(p - round(p));
		vec2 g = p + class_warp(p) * mix(CLASS_CORE, 1.0, smoothstep(0.0, 0.5, core_r))
				- map_origin;
		vec2 csz = vec2(textureSize(class_map0, 0));
		vec2 ci0 = floor(g);
		vec2 cf = g - ci0;
		cf = cf * cf * (3.0 - 2.0 * cf);
		vec2 cuv = (ci0 + cf + 0.5) / csz;
		vec4 c0 = textureLod(class_map0, cuv, 0.0);
		vec4 c1 = textureLod(class_map1, cuv, 0.0);
		float S[8] = float[8](c0.r, c0.g, c0.b, c0.a, c1.r, c1.g, c1.b, c1.a);
		int top[3] = int[3](0, 0, 0);
		float tops[3] = float[3](-1.0, -1.0, -1.0);
		for (int i = 0; i < 8; i++) {
			float v = S[i];
			if (v > tops[0]) {
				tops[2] = tops[1]; top[2] = top[1];
				tops[1] = tops[0]; top[1] = top[0];
				tops[0] = v; top[0] = i;
			} else if (v > tops[1]) {
				tops[2] = tops[1]; top[2] = top[1];
				tops[1] = v; top[1] = i;
			} else if (v > tops[2]) {
				tops[2] = v; top[2] = i;
			}
		}
		int L[4];
		float W[4];
		for (int i = 0; i < 3; i++) {
			L[i] = class_layer[top[i]];
		}
		// Слот другого класу є завжди, навіть з нульовим індикатором: природна межа — лише коли
		// він справді в смузі.
		bool soft = L[0] != L[1] && tops[1] > tops[0] - NATURAL_BAND;
		// Ваги нормовано на CLASS_BAND: від їхньої величини залежать багно й калюжі нижче.
		float band = soft ? NATURAL_BAND : CLASS_BAND;
		for (int i = 0; i < 3; i++) {
			W[i] = max(tops[i] - (tops[0] - band), 0.0) * (CLASS_BAND / band);
		}
		// Природна межа — два шари: третій у широкій смузі майже не видно, а семпл повний.
		if (soft) {
			W[2] = 0.0;
		}
		// Слоти з однаковим шаром (запасні) — один семпл.
		for (int i = 1; i < 3; i++) {
			for (int j = 0; j < i; j++) {
				if (L[i] == L[j] && W[j] > 0.0) {
					W[j] += W[i];
					W[i] = 0.0;
				}
			}
		}

		// Дорога: поле RoadCourse. de — відстань до нерівного краю (м, мінус на дорозі).
		float road_cov = 0.0;
		float verge = 0.0;
		float de = 1e3;
		vec4 rt = vec4(1.0, 0.0, 0.0, 0.0);
		// Відстань до рваного краю асфальту (м; мінус — на асфальті). Далеко всередині — -1e3.
		float asph_se = -1e3;
		// Частка гравійного узбіччя (вага B растра типів) серед неасфальтової частини.
		float gravel_k = 0.0;
		// 1 біля справжнього кінця асфальту (до ~1.2 клітинки), далі гасне до 0 на 2 клітинках.
		float end_k = 0.0;
		if (has_roads) {
			if (rf.x < 4.0) {
				vec2 tsz = vec2(textureSize(road_type, 0));
				rt = textureLod(road_type, ((p - map_origin + 0.5) * road_px) / tsz, 0.0);
				// Вага B — гравійне узбіччя вулиці: рахується як ґрунтівка, колір їй дає гравій нижче.
				gravel_k = rt.b / max(rt.g + rt.b, 1e-4);
				rt.g += rt.b;
				rt.b = 0.0;
				// Кінець асфальту (перехід у ґрунтівку): растр дає перепад завдовжки один крок
				// лінії (~1.6 м, з фільтром ~2.5 м). Вагу (0.5 - r) читаємо як метри до краю й ріжемо по
				// шуму: глибина зубців змінюється повільним шумом (0.2–0.7 м), на межах перепаду зубці
				// гаснуть (4r(1-r)), тож зони без перепаду лишаються рівно такими, як були.
				if (rt.r > 0.001 && rt.r < 0.999) {
					for (int ei = 0; ei < asphalt_end_count && ei < 16; ei++) {
						end_k = max(end_k, 1.0 - smoothstep(1.2, 2.0, distance(p, asphalt_ends[ei].xy)));
					}
					// Глибші зубці лише на справжньому кінці; на гравійному узбіччі лишається стара глибина.
					float tn = vnoise(p * 1.3 + 9.0);
					float tooth = mix(mix(0.2, 0.7, tn), mix(0.1, 0.45, tn), gravel_k);
					float jag = tooth * (2.0 * (vnoise(p * 7.0 + 71.0) - 0.5) + (vnoise(p * 17.0 + 5.0) - 0.5))
							+ 0.12 * (vnoise(p * 40.0 + 3.0) - 0.5);
					asph_se = (0.5 - rt.r) * 1.8 + jag * 4.0 * rt.r * (1.0 - rt.r) * end_k;
					float apv = 1.0 - smoothstep(-0.05, 0.05, asph_se);
					// Уламки: дрібні шматки асфальту за краєм, на 0.05–0.45 м у ґрунт. Лише в зоні перепаду,
					// тож бічні краї дороги їх не мають.
					float bits = step(0.68, vnoise(p * 26.0 + 19.0)) * step(0.0, asph_se) * (1.0 - smoothstep(0.05, 0.45, asph_se)) * (1.0 - gravel_k) * end_k;
					apv = max(apv, 0.85 * bits);
					rt.gb = rt.gb / max(1.0 - rt.r, 1e-4) * (1.0 - apv);
					rt.r = apv;
				}
				float side = rf.y >= 0.0 ? 1.0 : 0.0;
				// Край у координатах дороги (u і бік): ґрунтівка ±0.3 м із виступами трави 0.3–0.8
				// м кожні 1–3 м, бруківка ±0.15 м, асфальт ±0.08 м. На розвилці (два u сходяться) —
				// шум у світі.
				float e_lo = (fbm(vec2(rf.z * 0.35, side * 31.0 + 2.0)) - 0.5) * 2.0;
				float e_w = (fbm(p * 2.2 + 5.0) - 0.5) * 2.0;
				float e_bite = smoothstep(0.55, 0.85, vnoise(vec2(rf.z * 0.55, side * 53.0 + 7.0)));
				float amp = 0.08 * rt.r + 0.3 * rt.g + 0.15 * rt.b;
				de = rf.x + mix(e_lo, e_w, rt.a) * amp + e_bite * (0.6 * rt.g + 0.12 * rt.b) * (1.0 - rt.a);
				// Край 10–90 %: асфальт ~0.18 м, ґрунтівка ~0.45 м (smoothstep: 0.61 повної ширини)
				// — ґрунтівка плавно переходить у траву, без різкої межі.
				float soft = mix(0.15, 0.37, rt.g);
				road_cov = 1.0 - smoothstep(-soft, soft, de);
				// Узбіччя 0.6–1.4 м: витоптана рідка трава з розсипаним ґрунтом.
				float vw = mix(0.6, 1.4, vnoise(vec2(rf.z * 0.2, side * 17.0)));
				verge = (1.0 - smoothstep(0.0, vw, de)) * step(0.0, de);
				if (use_height) {
					// Під водою (міст, брід) дороги не видно.
					float dry = smoothstep(-0.05, 0.25, above_m);
					road_cov *= dry;
					verge *= dry;
				}
			}
		}

		// Багно: плями поля й пагорба під станом MUD; біля дороги (до 4 м від краю) — на 0.2
		// більше. Поріг — квантиль fbm (0.45 ≈ 30 %, 0.537 ≈ 55 %), виміряний на карті.
		float near = has_roads ? 1.0 - smoothstep(0.0, 4.0, rf.x) : 0.0;
		float cover = mud_amount + 0.2 * near;
		float thr = 0.45 + (cover - 0.3) * 0.35;
		float mud_soil = mud_amount > 0.0
				? 1.0 - smoothstep(thr - 0.02, thr + 0.02, fbm(p * 0.35 + 3.1))
				: 0.0;
		// Двір: ґрунт плямами 2–6 м, трава між ними. Межа широка й рвана (друга октава ~4 м), а
		// вага ґрунту — 0.25..0.75, не 0..1: трава й ґрунт перемішуються висотою, контраст плям
		// удвічі м'якший, без рівних країв.
		if (yard_slot >= 0) {
			float yard = smoothstep(0.35, 0.65, S[yard_slot]);
			float patch = 1.0 - smoothstep(0.4, 0.6, fbm(p * 1.4 + 57.0) + 0.25 * (fbm(p * 2.0 + 11.0) - 0.5));
			// Стеля 0.5, не 0.75: суцільний ґрунт двору лягав рівними блідими плямами.
			mud_soil = max(mud_soil, yard * mix(0.2, 0.5, patch));
		}
		float soil_w = 0.0;
		for (int i = 0; i < 3; i++) {
			if (layer_base[L[i]] == FIELD || layer_base[L[i]] == HILL) {
				soil_w += W[i];
				W[i] *= 1.0 - mud_soil;
			}
		}
		L[3] = MUD;
		W[3] = soil_w * mud_soil;
		// Щебінь — розсип купок 0.3–0.5 клітинки (~40 % площі) по ґрунту (сухому чи мокрому за
		// порою), а не суцільна плита. Край купки широкий: усередині смуги вага щебеню нижча за ґрунт,
		// тож висотна суміш лишає з нього лише верхи каменів — без світлого «блюдця» під купкою.
		// Край темніший (камінь лежить у землі), а на сонці — ще й тінь, зсунута від сонця.
		float rubble_contact = 0.0;
		vec2 sun_off = sun_dir.xz / max(sun_dir.y, 0.25) * 0.04 * (dry_season ? 1.0 : 0.0);
		float pile_f = fbm(p * 2.4 + 17.0) + 0.3 * (vnoise(p * 7.0) - 0.5);
		float pile = smoothstep(0.46, 0.62, pile_f);
		float pile_sh = smoothstep(0.46, 0.62, fbm((p + sun_off) * 2.4 + 17.0) + 0.3 * (vnoise((p + sun_off) * 7.0) - 0.5));
		for (int i = 0; i < 3; i++) {
			if (layer_base[L[i]] == RUBBLE && W[i] > 0.0) {
				float wr = W[i] / CLASS_BAND;
				rubble_contact = max(rubble_contact, wr * max(smoothstep(0.36, 0.5, pile_f) * (1.0 - pile), pile_sh * (1.0 - pile)));
				W[3] += W[i] * (1.0 - 0.6 * pile);
				W[i] *= 0.6 * pile;
			}
		}
		// Двір: на ґрунті між будинками теж купки каменю (рідші), інакше пляма ґрунту читається
		// рівною плитою. Третій слот у дворі порожній — беремо його під щебінь.
		if (yard_slot >= 0 && W[2] < 0.002) {
			float yard_k = smoothstep(0.35, 0.65, S[yard_slot]);
			float yr = yard_k * pile * 0.9;
			if (yr > 0.01) {
				L[2] = RUBBLE;
				W[2] = CLASS_BAND * yr;
				rubble_contact = max(rubble_contact, yard_k * max(smoothstep(0.36, 0.5, pile_f) * (1.0 - pile), pile_sh * (1.0 - pile)));
			}
		}

		vec3 A[4];
		vec2 N[4];
		float H[4];
		float Hgt[4];
		float Cav[4];
		float hmax = -1.0;
		// Під суцільним асфальтом чи бруківкою покриття класів не видно: його не семплуємо зовсім
		// (до 4 шарів × макро, паралакс і деталь). Ґрунтівку — семплуємо: вона просвічує траву.
		// Рілля: частка покриття з відстані до краю поля, згладжена на один піксель. Ширина
		// згладжування — з dpx/dpy поза розгалуженням (fwidth у неоднорідній гілці невизначений).
		float plough_a = 0.0;
		int pf = -1;
		float plough_aa = max(max(length(dpx), length(dpy)), 0.004);
		if (plough_layer >= 0) {
			ivec2 pc = ivec2(round(p - map_origin));
			pf = plough_id(pc);
			if (pf >= 0) {
				// Відстань до краю — від справжніх клітинок поля: сторони, де сусід не з цього поля,
				// і кути, де не з поля діагональний сусід. Тож і неправильна група має узбіччя на
				// кожному зовнішньому краї, а не сходинки по межах клітинок.
				vec2 f = p - map_origin - vec2(pc);
				vec4 ins = plough_inset[pf];
				float d = 1.0;
				for (int dy = -1; dy <= 1; dy++) {
					for (int dx = -1; dx <= 1; dx++) {
						if ((dx == 0 && dy == 0) || plough_id(pc + ivec2(dx, dy)) == pf) {
							continue;
						}
						float ix = dx > 0 ? ins.z : ins.x;
						float iy = dy > 0 ? ins.w : ins.y;
						vec2 e = vec2(dx == 0 ? 1.0 : 0.5 - f.x * float(dx) - ix, dy == 0 ? 1.0 : 0.5 - f.y * float(dy) - iy);
						d = min(d, dx != 0 && dy != 0 ? length(e) : min(e.x, e.y));
					}
				}
				// Край не по лінійці: ±0.025 клітинки (±0.2 м) із хвилею ~2–3 м — плуг іде нерівно.
				d -= PLOUGH_HEADLAND + 0.025 * (vnoise(p * 3.0 + 29.0) * 2.0 - 1.0);
				plough_a = smoothstep(-plough_aa, plough_aa, d);
			}
		}
		bool skip_cls = (road_cov > 0.995 && rt.g < 0.005) || plough_a > 0.999;
		for (int i = 0; i < 4; i++) {
			H[i] = -10.0;
			if (W[i] > 0.002 && !skip_cls) {
				// Глибина в одиницях світу (1 м = 0.125), потім у UV шару.
				// На природній межі паралакс і деталь — лише в головного шару: другий у смузі
				// змішується висотою, і його власний рельєф там не видно, а коштує він ~вдвічі.
				bool lean = soft && i > 0;
				vec2 pom = pom_fade > 0.01 && !lean
						? pom_dir * (relief_m[L[i]] * relief_scale * pom_fade / METRES_PER_TILE)
						: vec2(0.0);
				// Ліс бере деталь (фото підстилки, гекс-тайлінг) і там, де звичайна вже згасла, — до ~9–14
				// клітинок (кадр z6): без неї макро лісу на 2 м розмивається в повсть. Далі її не видно.
				float dfl = lean ? 0.0 : (layer_base[L[i]] == FOREST ? forest_fade : detail_fade);
				sample_layer(L[i], p, dpx, dpy, pom, dfl, A[i], N[i], Hgt[i], Cav[i]);
				// Висотне змішування: на межі першим проступає те, що вище в самій
				// карті висот (камінь, кому, пучок), тож перехід рваний, а не розмитий.
				float wn = W[i] / max(W[0] + W[1] + W[2] + W[3], 1e-4);
				// На природній межі вага класу слабша: висота перемішує покриття на всю ширину
				// смуги (~4 м), а не стягує перехід назад до ~1 м.
				H[i] = wn * (soft ? 0.35 : 1.0) + Hgt[i] * 0.45;
				hmax = max(hmax, H[i]);
			}
		}
		vec3 alb = vec3(0.0);
		vec2 nxy = vec2(0.0);
		float rough = 0.0;
		float cav = 0.0;
		float wsum = 0.0;
		float marsh_w = 0.0;
		float rub_h = -10.0;
		float rub_w = 0.0;
		for (int i = 0; i < 4; i++) {
			// H = -10 — шар не семплувався (вага 0 або skip_cls): його A/N не ініціалізовані.
			float w = H[i] < -5.0 ? 0.0 : max(H[i] - (hmax - 0.18), 0.0);
			if (H[i] > -5.0 && layer_base[L[i]] == RUBBLE) {
				rub_h = max(rub_h, H[i]);
				rub_w += w;
			}
			if (w > 0.0) {
				// Під хмарами мокрий щебінь і підстилка лісу — тепло-сіро-бурі, як ґрунт довкола: фото дають
				// нейтральний сірий, і ліс на Річці лягав холодною сірою плямою поруч із теплим лугом.
				vec3 late_k = dry_season ? vec3(1.0) : (layer_base[L[i]] == RUBBLE ? vec3(1.1, 0.96, 0.84) : (layer_base[L[i]] == FOREST ? vec3(1.08, 1.02, 0.9) : vec3(1.0)));
				alb += A[i] * late_k * w;
				nxy += N[i] * w;
				rough += 0.92 * w;
				// Каверна: низини карти висот темніші (щілини між каменями, дно колії).
				cav += Cav[i] * w;
				marsh_w += layer_base[L[i]] == MARSH ? w : 0.0;
				wsum += w;
#ifdef GROUND_BAKE
				if (w > dom_w) {
					dom_w = w;
					dom_layer = L[i];
				}
#endif
			}
		}
		if (wsum > 0.0) {
			marsh_w /= wsum;
			alb /= wsum;
			nxy /= wsum;
			rough /= wsum;
			cav /= wsum;
		} else {
			// Під дорогою (skip_cls): значення лише заглушка, дорога нижче перекриває її повністю.
			alb = vec3(0.05);
			rough = 0.9;
			cav = 1.0;
		}
		// Підніжжя каменів щебеню: там, де висота щебеню трохи не дотягла до переможця (камінь
		// поруч), ґрунт темніший на ~30 % — кільце ~0.2–0.4 м, а не пляма під усією купкою.
		float rub_ring = rub_h > -5.0 ? smoothstep(hmax - 0.42, hmax - 0.2, rub_h) * (1.0 - rub_w / max(wsum, 1e-4)) : 0.0;
		alb *= cav * foliage_tint * (1.0 - 0.3 * clamp(max(rubble_contact, rub_ring), 0.0, 1.0));
		if (plough_a > 0.001) {
			// Поле вздовж z: семплуємо в повернутих на -90° координатах, щоб борозни (вісь x
			// текстури) йшли вздовж довгого боку; нахил нормалі повертаємо назад.
			bool vert = plough_axis[pf] == 1;
			vec2 q = vert ? vec2(p.y, -p.x) : p;
			vec2 qdx = vert ? vec2(dpx.y, -dpx.x) : dpx;
			vec2 qdy = vert ? vec2(dpy.y, -dpy.x) : dpy;
			vec2 pd = vert ? vec2(pom_dir.y, -pom_dir.x) : pom_dir;
			vec2 ppom = pom_fade > 0.01
					? pd * (relief_m[plough_layer] * relief_scale * pom_fade / METRES_PER_TILE)
					: vec2(0.0);
			vec3 pa;
			vec2 pn;
			float ph;
			float pcav;
			sample_layer(plough_layer, q, qdx, qdy, ppom, detail_fade, pa, pn, ph, pcav);
			if (vert) {
				pn = vec2(-pn.y, pn.x);
			}
			alb = mix(alb, pa * pcav * foliage_tint, plough_a);
			nxy = mix(nxy, pn, plough_a);
			rough = mix(rough, 0.92, plough_a);
			marsh_w *= 1.0 - plough_a;
		}

		// Дорога поверх покриття. Ґрунт — ізотропна текстура типу у світі; усе спрямоване (колії,
		// центральна трава, калюжі) — у координатах дороги (u, v), тож іде крізь кути без розривів.
		float rut = 0.0;
		float rut_pud = 0.0;
		float rut_rim = 0.0;
		float paved_sheen = 0.0;
		float paved_rim = 0.0;
		float wheel = 0.0;
		float road_mul = 1.0;
		if (road_cov > 0.001 || verge > 0.001) {
			int t1 = rt.r >= rt.g && rt.r >= rt.b ? 0 : (rt.g >= rt.b ? 1 : 2);
#ifdef GROUND_BAKE
			road_t1 = t1;
#endif
			vec3 ra; vec2 rn; float rh; float rc;
			vec2 rpom = pom_fade > 0.01 ? pom_dir * (relief_m[road_layer[t1]] * relief_scale * pom_fade / METRES_PER_TILE) : vec2(0.0);
			sample_layer(road_layer[t1], p, dpx, dpy, rpom, detail_fade, ra, rn, rh, rc);
			ra *= rc;
			// Перехід типів (асфальт -> бруківка) — нерівний і розтягнутий на 1–2 м. Вага рахується
			// від типу з більшим номером, а не від переможця: на лінії зміни переможця шум мав би
			// протилежний знак і давав поперечний шов.
			float tw1 = rt[t1];
			if (tw1 < 0.95) {
				int t2 = t1 == 0 ? (rt.g >= rt.b ? 1 : 2) : (t1 == 1 ? (rt.r >= rt.b ? 0 : 2) : (rt.r >= rt.g ? 0 : 1));
				vec3 sa; vec2 sn; float sh; float sc;
				sample_layer(road_layer[t2], p, dpx, dpy, vec2(0.0), detail_fade, sa, sn, sh, sc);
				int hi = max(t1, t2);
				float h_hi = hi == t2 ? sh : rh;
				float h_lo = hi == t2 ? rh : sh;
				float khi = smoothstep(0.3, 0.7, rt[hi] + 0.35 * (fbm(p * 1.7 + 13.0) - 0.5) + 0.12 * (vnoise(p * 5.0 + 3.0) - 0.5) + 0.2 * (h_hi - h_lo));
				float k = hi == t2 ? khi : 1.0 - khi;
				ra = mix(ra, sa * sc, k);
				rn = mix(rn, sn, k);
			}
			float av = abs(rf.y);
			float side = rf.y >= 0.0 ? 1.0 : 0.0;
			float u = rf.z;
			// Колії йдуть крізь розвилку майже до її середини (гаснуть лише в глибині
			// заокруглення). Глухий кінець лінії RoadCourse позначає тією ж вагою.
			float straight = 1.0 - smoothstep(0.6, 0.95, rt.a);
			// Колії ґрунтівки: колія 1.5–1.8 м (|v| ≈ 0.83 м), хитання ±6 см; глибина змінюється
			// вздовж дороги.
			float wob = 0.12 * (vnoise(vec2(u * 0.25, 3.0 + side)) - 0.5);
			float track = abs(av - 0.83 - wob);
			// Смуга колії 0.12–0.38 м між рівнями 90 % і 10 % (~0.4 м завширшки; 0.7 м читалось
			// борозною); на далекому зумі край розширюється на піксель (fwidth), тож колія не
			// вироджується в однопіксельну чорну лінію.
			rut = (1.0 - smoothstep(0.06 - fwv, 0.19 + fwv, track)) * straight;
			// Темнота колії змінюється на ±30 % з періодом 3–8 м.
			float rut_k = mix(0.7, 1.3, smoothstep(0.25, 0.75, fbm(vec2(u * 0.18, 1.0 + side))));
			// Асфальт і бруківка: сухими — без смуг коліс, бо їх не відрізнити від колій ґрунтівки.
			// Мокрими лише смуги коліс трохи темніші й глянцевіші (×0.9, шорсткість 0.18).
			float hw = max(av - rf.x, 0.5);
			float lc = hw > 2.75 ? 0.5 * hw : 0.0;
			float wv = av - lc + 0.2 * (vnoise(vec2(u * 0.05, 7.0 + side)) - 0.5);
			float paved = (rt.r + 0.25 * rt.b) * straight;
			wheel = (1.0 - smoothstep(0.12 - fwv, 0.48 + fwv, abs(abs(wv) - 0.85))) * paved;
			float wet_now = clamp(weather_wetness, 0.0, 1.0);
			float wear_k = 1.0 - 0.1 * wheel * wet_now;
			// Колії й знос множаться після стиснення яскравості (нижче): до нього ΔL* вдвічі
			// менший. У центрі колії тіло дороги множиться на 0.78 (суха) або 0.5 (мокра, MUD): темніше, але не чорне.
			// Суха колія темнішає слабше: сильніше затемнення робило сухий ґрунт буряково-темним.
			road_mul = (1.0 - rut * rut_k * (dry_season ? 0.22 : 0.5) * rt.g) * wear_k;
			// Асфальт і бруківка темніші за траву: сухі ~0.8, мокрі ~0.7 її яскравості. Множиться тут, після
			// стиснення яскравості рельєфу (нижче), — темніше альбедо воно з'їдало майже повністю.
			road_mul *= mix(1.0, mix(PAVED_DRY_K, PAVED_WET_K, wet_now), rt.r + rt.b);
			// Мокра ґрунтівка темніша: поза коліями, особливо на розвилці, суха світла пляма ґрунту в дощ
			// читалась серпанком біля кінця асфальту.
			road_mul *= mix(1.0, 0.78, wet_now * rt.g);
			vec3 lw = vec3(0.299, 0.587, 0.114);
			// Ґрунтівка: бурий ґрунт ~70 % поверх трави (тіло 0.45–0.9 плямами), смуги коліс —
			// голий ґрунт, посередині — трав'яна смужка 0.4–0.6 м із розривами на ~25 % довжини.
			// Без колій (розвилка, straight → 0) ґрунт світліший за тіло дороги з коліями на ΔL* ~4: темніший, щоб
			// майданчик між дугами не світився плямою.
			vec3 soil = vec3(dot(ra, lw)) * SOIL_TINT * mix(0.85, 1.0, straight);
			float bare = 1.0 - smoothstep(0.25, 0.45, track);
			// На розвилці u, v перемикаються між лініями, і плями тіла в координатах дороги розмазувались
			// сірим серпанком: там шум у світових координатах.
			float body_n = mix(fbm(p * 2.4 + 5.0), fbm(vec2(u * 0.3, rf.y * 0.9) + 5.0), straight);
			float body = clamp(0.68 + 0.5 * (body_n - 0.5),
					0.45, 0.9);
			// На кінці лінії й розвилці (straight → 0) колій нема, і рівний ґрунт тіла лягав сірою плямою без
			// фактури: там ґрунту лише ~40 %, решта — трава.
			// Заокруглення розвилки заповнюють смугу ширшу за саму дорогу (hw > ~1.7 м) поза коліями: суцільний ґрунт там
			// читався блідим майданчиком, світлішим за траву, — розріджуємо його до трави.
			body *= 1.0 - 0.55 * smoothstep(1.7, 2.6, hw);
			body = max(body * mix(0.4, 1.0, straight), 0.95 * bare * straight);
			vec3 dirt_alb = mix(alb, soil, body);
			float cg = (1.0 - smoothstep(0.2, 0.3, av + 0.1 * (vnoise(vec2(u * 0.7, 5.0)) - 0.5)))
					* smoothstep(0.2, 0.45, vnoise(vec2(u * 0.3, 9.0))) * straight;
			dirt_alb = mix(dirt_alb, alb * vec3(1.05, 1.0, 0.85), cg * 0.85);
			// Дно колії — мокрий темно-бурий ґрунт, але лише в дощ чи в багно: на сухій карті
			// калюж і мокрого нема ніде.
			dirt_alb = mix(dirt_alb, dirt_alb * vec3(1.0, 0.9, 0.78),
					rut * 0.7 * (mud_amount > 0.0 ? 1.0 : clamp(weather_wetness, 0.0, 1.0)));
			// Суха колія — сіро-бура утоптана пилюка, не бурякова: насиченість дна наполовину.
			if (dry_season) {
				dirt_alb = mix(dirt_alb, vec3(dot(dirt_alb, lw)) * vec3(1.04, 1.0, 0.9), rut * 0.5);
			}
			// Асфальт: темний і рівний (тон текстури дає лише дрібну варіацію), латки ремонту 1–4 м
			// (свіжі темніші, старі світліші), тріщини низького контрасту; край переходить у гравій
			// до 0.4 м усередину.
			float la = dot(ra, lw);
			vec3 asph = vec3(la * 0.8) * vec3(0.97, 0.99, 1.02);
			asph *= mix(1.0, 0.8, smoothstep(0.6, 0.64, fbm(vec2(u * 0.3, rf.y * 0.3) + 31.0)));
			asph *= mix(1.0, 1.1, smoothstep(0.58, 0.62, fbm(vec2(u * 0.2, rf.y * 0.25) + 47.0)));
			float crack = 1.0 - smoothstep(0.0, 0.025 + (abs(dpx.x) + abs(dpy.x)) * 3.0, abs(vnoise(p * 3.0 + 5.0) - 0.5));
			asph *= 1.0 - 0.18 * crack;
			vec3 gravel = vec3(la * 1.3) * vec3(1.02, 1.0, 0.95) * (0.75 + 0.5 * vnoise(p * 45.0));
			// Мокрий гравій темніший і тепліший: сухо-світлий у дощ лягав сірим серпанком біля кінця асфальту.
			gravel *= mix(vec3(1.0), vec3(0.56, 0.54, 0.5), clamp(weather_wetness, 0.0, 1.0));
			float crumble = smoothstep(-0.45, -0.05, de + 0.35 * (vnoise(vec2(u * 1.4, side * 7.0 + 3.0)) - 0.5)) * end_k;
			// Кінець асфальту (не бічний край проїзної частини: там гравійне узбіччя, gravel_k): за ~0.9 м
			// до рваного краю — шматки зі своїм тоном асфальту, темні тріщини між ними й щілини, рідкі
			// крупинки гравію не світліші за ґрунт. Поза зоною переходу (asph_se далеко) нічого не рахується.
			asph = mix(asph, gravel, crumble);
			float edge_k = 0.0;
			float broken = 0.0;
			if (asph_se > -100.0) {
				edge_k = smoothstep(-0.9, 0.0, asph_se) * (1.0 - gravel_k) * end_k;
				float gap = smoothstep(0.0, 0.08, edge_k * 1.1 - vnoise(p * 9.0 + 3.0) - 0.1);
				float seam = 1.0 - smoothstep(0.0, 0.05 + (abs(dpx.x) + abs(dpy.x)) * 3.0, abs(vnoise(p * 6.0 + 19.0) - 0.5));
				// Крупинки з м'яким краєм завширшки в піксель: різкий поріг мерехтить на далекому зумі.
				float speck_w = clamp(17.0 * (abs(dpx.x) + abs(dpy.x)), 0.01, 0.15);
				asph *= 1.0 - 0.45 * seam * edge_k;
				asph *= 1.0 - 0.4 * gap;
				asph = mix(asph, gravel * 0.5, smoothstep(0.82 - speck_w, 0.82 + speck_w, vnoise(p * 34.0 + 11.0)) * edge_k * 0.8);
				broken = smoothstep(0.1, 0.4, edge_k);
			}
			// Бруківка: бордюр — трохи темніша смуга ~0.15 м по краю вулиці з розривами: суцільна темна
			// лінія 0.3 м (×0.68) читалась намальованою обвідкою кожної дороги.
			float kerb = smoothstep(-0.4, -0.33, de) * rt.b * smoothstep(0.3, 0.6, vnoise(vec2(u * 0.6, side * 13.0 + 1.0)));
			// Асфальт -> бруківка: той самий шум, що й у текстурі вище, тож тон і текстура
			// міняються разом.
			float kp = smoothstep(0.25, 0.75, rt.r / max(rt.r + rt.b, 1e-4) + 0.35 * (fbm(p * 1.7 + 13.0) - 0.5));
			vec3 paved_alb = mix(ra, asph, kp);
			// Межа типів нерівна, ~1 м за шумом: дрібна октава ламає пряму лінію зміни переможця
			// в растрі.
			float g_k = smoothstep(0.3, 0.7, rt.g + 0.3 * (vnoise(p * 2.0 + 29.0) - 0.5) + 0.15 * (vnoise(p * 7.0 + 41.0) - 0.5));
			// Бордюр множиться після стиснення яскравості (як колії), інакше воно вдвічі зменшує
			// ΔL*.
			road_mul *= mix(1.0, 0.84, kerb * (1.0 - g_k));
			// Вага B (гравійне узбіччя) — не ґрунтівка: інакше на м'якому краї вулиці лягав тон ґрунту тонкою теплою лінією.
			vec3 road_alb = mix(paved_alb, dirt_alb, g_k * (1.0 - gravel_k));
			// За краєм асфальту: темніша кромка 1–2 пікселі (рельєф), рідкі крупинки гравію, що гаснуть до
			// кінця перепаду (нуль там, де вага r = 0, — без прямої лінії), і кілька уламків асфальту 20–60 см.
			float isle = 0.0;
			if (asph_se > -100.0) {
				float past = step(0.0, asph_se) * (1.0 - gravel_k) * end_k;
				float lip = smoothstep(0.0, 0.04, asph_se) * (1.0 - smoothstep(0.08, 0.22, asph_se)) * past;
				float spill = smoothstep(0.62, 0.72, vnoise(p * 20.0 + 7.0) + 0.3 * (1.0 - smoothstep(0.0, 0.9, asph_se)))
						* past * (1.0 - smoothstep(0.4, 0.95, asph_se));
				isle = smoothstep(0.72, 0.78, vnoise(p * 6.0 + 31.0)) * smoothstep(0.1, 0.2, asph_se)
						* (1.0 - smoothstep(0.5, 0.85, asph_se)) * past;
				road_alb = mix(road_alb, gravel * 0.5, spill * 0.7);
				road_alb = mix(road_alb, asph, isle);
				road_alb *= 1.0 - 0.18 * lip;
			}
			// Узбіччя вулиці в заокругленнях розвилок: трава цього ж пікселя, трохи темніша (×0.72–0.92) і на 5 %
			// менш насичена: світлої обвідки край не має.
			// Вага 1: менша лишає тонку теплу смужку ґрунту дороги там, де вага B починається біля краю асфальту.
			vec3 wedge = mix(alb, vec3(dot(alb, lw)), 0.05) * (0.72 + 0.2 * vnoise(p * 45.0));
			road_alb = mix(road_alb, wedge, gravel_k * (1.0 - rt.r));
			// Шматки й уламки мають нерівну нормаль.
			if (broken > 0.0 || isle > 0.0) {
				rn += (vec2(vnoise(p * 11.0 + 13.0), vnoise(p * 11.0 + 27.0)) - 0.5) * 0.5 * max(broken, isle);
			}
			// Калюжі в коліях — у дощ і при ґрунті MUD, на кожній колії свої (хеш комірки й боку),
			// тож не стають у ряд пунктиром. Сухо без MUD — жодної. На всю ширину в низинах — лише
			// в дощ.
			float wetr = clamp(weather_wetness, 0.0, 1.0);
			float rut_wet = max(wetr, mud_amount > 0.0 ? 0.7 : 0.0);
			float kc = floor(u / RUT_CELL_M);
			vec2 cid = vec2(kc, side * 7.0 + 3.0);
			float hl = mix(0.15, 1.25, hash12(cid + 23.0));
			float pc = (kc + 0.5) * RUT_CELL_M + (RUT_CELL_M * 0.5 - hl) * (hash12(cid + 11.0) * 2.0 - 1.0);
			// Півширина 0.18–0.28 м: калюжа ширша за дно колії (0.3 м); кінці круглі, край
			// нерівний.
			float pw = mix(0.18, 0.28, hash12(cid + 37.0));
			float pd = length(vec2(max(abs(u - pc) - max(hl - pw, 0.0), 0.0), track)) - pw
					+ 0.08 * (vnoise(vec2(u * 6.0, side * 5.0 + 2.0)) - 0.5);
			float present = step(hash12(cid), RUT_PUDDLE_P * rut_wet) * rt.g * straight;
			// Калюжа вужча за ~3 px на екрані (далекий зум) читається світлою рискою розмітки: гасимо.
			float px_mr = max(length(dpx), length(dpy)) * METRES_PER_TILE;
			float wide_k = smoothstep(1.5, 3.0, 2.0 * pw / max(px_mr, 1e-4));
			rut_pud = present * wide_k * (1.0 - smoothstep(-0.05 - fwv, fwv, pd));
			// Каламутний обідок ~0.3 м: мокрий темний ґрунт довкола води, край калюжі тоне в багні.
			rut_rim = present * (1.0 - smoothstep(0.0, 0.3 + fwv, pd)) * (1.0 - rut_pud);
			rut_pud = max(rut_pud, rt.g * wetr * smoothstep(0.7, 0.76, fbm(vec2(u * 0.12, rf.y * 0.15) + 21.0))
					* (1.0 - smoothstep(0.0, 0.3, rf.x + 0.3)));
			// Калюжі на мокрому асфальті й бруківці — у западинах і смугах коліс, де вода тягнеться
			// вздовж колії; групами з довгими сухими відрізками між ними (шум ~27 м), ~8–10 % дороги.
			// Обрис рве друга октава, край — м'який перехід ~0.3 м, а не вирізана пляма: круглі плями з
			// рівною заливкою й чітким краєм читались наліпками. Світові координати: смуги в (u, v)
			// розтягувались уздовж дороги в довгі хвилясті світлі розводи.
			// Лише в дощ і на твердому покритті: суха карта шуму калюж не рахує.
			if (wetr > 0.0 && rt.r + rt.b > 0.0) {
				float pcl = smoothstep(0.45, 0.62, fbm(p * 0.3 + 17.0));
				float pf = fbm(p * 2.0 + 61.0) + 0.15 * (fbm(p * 6.0 + 3.0) - 0.5) + 0.05 * (vnoise(p * 14.0) - 0.5)
						+ 0.18 * wheel - 0.15 * (1.0 - pcl);
				// fwidth у розгалуженні не визначений: крок fbm ~3 на клітинку × розмір пікселя.
				float pfw = 3.0 * max(length(dpx), length(dpy)) + 0.004;
				paved_sheen = wetr * (rt.r + rt.b) * smoothstep(0.70, 0.79 + pfw, pf) * (1.0 - broken);
				// Мокрий обідок: асфальт довкола калюжі темніший, сходить нанівець за ~0.3 м.
				paved_rim = wetr * (rt.r + rt.b) * smoothstep(0.63, 0.70, pf) * (1.0 - paved_sheen);
			}
			// Узбіччя: трава світліша й сіріша, з дрібними плямами ґрунту дороги.
			// На кінці лінії (вага розвилки, straight → 0) узбіччя гасне: обвиваючи глухий кінець ґрунтівки,
			// воно лягало круглою світло-сірою плямою без фактури.
			float vg = verge * (0.45 + 0.55 * vnoise(p * 9.0)) * straight;
			float speck = smoothstep(0.55, 0.75, vnoise(p * 23.0 + 4.0));
			// Під дощем узбіччя сіріє ледь і не світлішає: на розвилці узбіччя обох доріг накладались сірим серпанком.
			vec3 trampled = mix(alb, vec3(dot(alb, lw)) * mix(1.1, 1.0, wetr), mix(0.35, 0.15, wetr));
			// Крупинки ґрунту узбіччя — яскравість текстури дороги, але колір трави: теплий колір текстури лягав тонкою
			// помаранчевою лінією вздовж краю асфальту (видно на gl_compatibility).
			vec3 ra_verge = alb * (dot(ra, lw) / max(dot(alb, lw), 1e-3));
			alb = mix(alb, mix(trampled, ra_verge, speck * 0.6), vg * 0.6);
			alb = mix(alb, road_alb, road_cov);
			// Узбіччя — вузький (~0.3 м) суцільний гравій із зерном ~0.4 м і чітким зовнішнім краєм: напівпрозора
			// смуга читалась асфальтом, крізь який видно траву, а широка гладка — бежевою стрічкою. Колір нейтрально-темний,
			// нижчий за траву: тепла світла смужка вздовж краю (на gl_compatibility вона світилась помаранчевим) — це обвідка.
			float shoulder = rt.r * step(0.0, de) * (1.0 - smoothstep(0.09, 0.12, de + 0.04 * (vnoise(vec2(u * 0.9, side * 11.0)) - 0.5)));
			alb = mix(alb, gravel * vec3(0.62, 0.6, 0.57) * (0.7 + 0.6 * vnoise(p * 20.0)) * (0.85 + 0.3 * vnoise(p * 90.0)), shoulder * (1.0 - road_cov) * (0.85 + 0.15 * vnoise(p * 17.0)));
			nxy = mix(nxy, rn, road_cov);
			rough = mix(rough, mix(0.9, 0.72, rt.r + rt.b), road_cov);
		}
		// Запечене затінення рельєфу (TerrainHeight, B): низини й русло темніші, горби світліші.
		// Кривизна ізотропна, тож пологі хвилі рельєфу на полі видно саме через неї.
		// Улоговина темніша слабше (0.11) і тепліша — вологий бурий ґрунт: на 0.35 і навіть 0.22
		// голова яру й складки схилу лягали темною димною смугою.
		float concave = clamp(-curvature, 0.0, 1.0);
		alb *= (1.0 + 0.35 * max(curvature, 0.0) - 0.11 * concave) * mix(vec3(1.0), vec3(1.06, 0.98, 0.84), min(concave * 2.0, 1.0) * 0.6);
		// Запечене світло-тінь: 10° схил міняє яскравість на ~15 рівнів, на далекій відстані
		// слабшає. Світло-тінь — похідна висоти вздовж сонця, тобто спрямована: з повним
		// підсиленням на дрібних пологих хвилях вона дає паралельні діагональні смуги через усю
		// дошку (узгодженість орієнтації по вікнах 0.87). Тож повна сила — лише на схилах круче
		// ~10–22° (пагорб, берег), на пологому полі — ×1.
		float shade_k = mix(1.0, 9.0, smoothstep(0.18, 0.4, slope_tan));
		// Біля води запечена тінь схилу не темніша за 0.8: круті береги улоговини ставка мають лишатися
		// в тоні трави довкола. bank_map.r — клітинка води й ~1 клітинка довкола; улоговина ширша, тож
		// маску розширено ще на ~1.5 клітинки чотирма відліками (0.8 від повної).
		vec2 bsz = vec2(textureSize(bank_map, 0));
		vec2 buv = (p - map_origin + 0.5) / bsz;
		vec2 bank_s = texture(bank_map, buv).rg;
		vec2 bo = 1.5 / bsz;
		// Чотири додаткові відліки — лише там, де розширена маска щось змінює: на схилі від сонця під
		// сонцем (поправка освітлення, лише при hill_shade < 0) чи де тінь схилу глибша за -0.2.
		float near_w = bank_s.r;
		if ((dry_season && hill_shade < 0.0) || shade_k * hill_shade < -0.2) {
			near_w = max(near_w, 0.8 * max(max(texture(bank_map, buv + vec2(bo.x, 0.0)).r, texture(bank_map, buv - vec2(bo.x, 0.0)).r),
					max(texture(bank_map, buv + vec2(0.0, bo.y)).r, texture(bank_map, buv - vec2(0.0, bo.y)).r)));
		}
		alb *= 1.0 + clamp(shade_k * hill_shade, mix(-0.4, -0.2, near_w), 0.55) * shade_fade;
		// Під сонцем біля води альбедо схилу, повернутого від сонця, множиться на відношення освітлення
		// рівного ґрунту до схилу (за Ламбертом, до ×2.2): берег улоговини ставка тримає яскравість
		// трави довкола. Після множення яскравість не вища за 0.6 зі збереженням відтінку, щоб світлий
		// пісок чи дорога біля води не вилітали в біле.
		if (dry_season && hill_shade < 0.0) {
			float lambert_fix = clamp(sun_dir.y / max(hill_shade + sun_dir.y, 0.05), 1.0, 2.2);
			alb *= mix(1.0, lambert_fix, near_w);
			float lw_fix = max(dot(alb, vec3(0.299, 0.587, 0.114)), 1e-4);
			alb *= mix(1.0, min(1.0, 0.6 / lw_fix), near_w);
		}
		// Макро-варіація 20-50 м (fbm ~ 1/0.2 клітинки = 40 м): ламає повтор тону,
		// не міняючи масштаб дрібниць.
		float macro = fbm(p * 0.2 + 41.0) - 0.5;
		alb *= vec3(1.0 + 0.16 * macro, 1.0 + 0.13 * macro, 1.0 + 0.06 * macro);
		// З рельєфом пляма альбедо не перекриває хвилі землі: розкид яскравості стиснуто на ~45 %.
		if (use_height) {
			float l0 = max(dot(alb, vec3(0.299, 0.587, 0.114)), 0.004);
			alb *= pow(l0 / 0.05, -0.45);
		}
		alb *= mix(1.0, road_mul, road_cov);

		// Рельєф: стрімкий схил — голий ґрунт і камінь (шар HILL), а не трава; берег між урізом і
		// верхом — мокрий мул і галька (шар BANK), темніший за траву над ним. Змішування за
		// схилом і висотою, а не за клітинкою.
		float rock_dbg = 0.0;
		float rock_k = 0.0;
		float bar_w = 0.0;
		float bank_amt = 0.0;
		if (use_height) {
			// Крутий схил (камінь пагорба й берег): трипланарна проєкція на нерухомі світові
			// площини — XZ з вагою |n.y|^4, XY для граней уздовж Z (|n.z|^4), ZY — уздовж X
			// (|n.x|^4). Без повороту: проєкція вздовж схилу дає на обривах концентричні смуги
			// розтягнення.
			vec3 wn = g_wn;
			// bar_mask = 0.5 + 0.5 * bend: -1 коса (внутрішній), +1 підмитий берег (зовнішній).
			float bend_s = bar_mask * 2.0 - 1.0;
			float tx = pow(abs(wn.x), 4.0);
			float tz = pow(abs(wn.z), 4.0);
			float ty = pow(abs(wn.y), 4.0);
			float tsum = max(tx + ty + tz, 1e-4);
			vec2 pxy = world_pos.xy;
			vec2 pzy = world_pos.zy;
			// Камінь лише на схилах круче ~25° (tan 0.47): пологі верхи пагорба — трава, як у полі.
			float slope_amt = smoothstep(0.47, 0.62, slope_tan + 0.08 * (fbm(p * 1.3) - 0.5)) * (1.0 - road_cov);
			// Річковий берег не тягне щебінь пагорба: його тип дає вигин русла (нижче).
			slope_amt *= 1.0 - smoothstep(0.02, 0.25, shore_mask);
			bank_amt = smoothstep(0.08, 0.55, shore_mask + 0.2 * (fbm(p * 2.1 + 7.0) - 0.5));
			// Береговий шар (пласка нормаль, стеля яскравості) — лише в ~0.3 клітинки від урізу по горизонталі:
			// далі трава й болото зберігають власну нормаль і деталь, хоч маска близькості води ширша.
			float run_b = max(world_pos.y - water_level, 0.0) / 0.125 / max(slope_tan, 0.05);
			bank_amt *= 1.0 - smoothstep(1.0, 2.4, run_b);
			if (slope_amt > 0.01) {
				// Камінці 10–40 см, а не плити: висота фото пагорба (stone_sample) вирішує, де камінь
				// визирає з трави, повільне поле rs лише густішає їх на крутішому схилі. Брили й
				// виходи скелі більші за ~0.4 м — 3D-пропи, не текстура.
				vec3 ra; vec2 rn; float rh;
				stone_sample(p, dpx, dpy, true, ra, rn, rh);
				float grass_bite = smoothstep(0.5, 0.8, vnoise(p * 14.0 + 5.3));
				float rs = slope_amt * 0.35 + 0.5 * (fbm(p * 1.6 + 71.0) - 0.5);
				float rx = rs + (rh - 0.5) * STONE_H - 0.3 * grass_bite;
				rock_k = smoothstep(0.45, 0.58, rx);
				// Камінь лежить у землі: кільце ~0.2–0.3 м на 30 % темніше там, де висота трохи нижча
				// за поріг (підніжжя), а на сонці ще й тінь — той самий камінь, зсунутий від сонця.
				float ring = smoothstep(0.3, 0.45, rx) * (1.0 - rock_k) * (1.0 - 0.6 * grass_bite);
				// Мокрий камінь: темна вузька кромка 1–2 px, де камінь входить у ґрунт.
				float rim_w = dry_season ? 0.0 : smoothstep(0.4, 0.45, rx) * (1.0 - rock_k);
				float shadow = 0.0;
				float h2;
				// Висота каменя ~0.1 м (2–3 px на z6) у бік сонця: дає світлий і тіньовий бік, а на сонці —
				// ще й тінь (точка в тіні, якщо камінь між нею й сонцем).
				vec2 so = normalize(sun_dir.xz + vec2(1e-4)) * (0.1 / METRES_PER_TILE);
				vec3 a2; vec2 n2;
				stone_sample(p + so, dpx, dpy, false, a2, n2, h2);
				if (dry_season) {
					shadow = 1.5 * smoothstep(0.45, 0.58, rs + (h2 - 0.5) * STONE_H) * (1.0 - rock_k);
				}
				// Тон каменю — відтінок ґрунту під ним (не синювато-сірий фото): камінь із того ж
				// схилу, лише трохи світліший. Усередині каменя яскравість гуляє ±20 % за власним
				// світлотінням фото, а нормаль фото проти сонця дає освітлений і тіньовий бік (±30 %);
				// на сонці освітлений бік тепліший, тіньовий — холодніший.
				vec3 lw3 = vec3(0.299, 0.587, 0.114);
				float pm = max(dot(SRGB_IN(textureLod(albedo_array, vec3(0.5, 0.5, float(HILL)), 14.0)).rgb, lw3), 1e-3);
				float gl = max(dot(alb, lw3), 1e-3);
				float shade_in = clamp(dot(ra, lw3) / pm, 0.8, 1.2);
				vec3 sn = slope_to_world(rn * 2.0);
				float ndl = clamp((dot(sn, sun_dir) - sun_dir.y) * 3.0, -1.0, 1.0);
				// Бік каменя — з висоти: нижче до сонця — бік до сонця. Нормаль фото на 2–3 px каменя вже
				// розмита мипами й світлотіні не дає.
				ndl = clamp(ndl + (rh - h2) * STONE_H * 8.0, -1.0, 1.0);
				// Відтінок ґрунту приглушений (на траві камінь інакше став би зеленим); під хмарами — менше:
				// холодне небо робить нейтральний сірий синюватим поряд із теплим ґрунтом. Мокрий камінь:
				// освітлений бік ~1.3 ґрунту, тіньовий ~0.65, буруватий — темні рівні цятки читались синіми.
				vec3 sc = mix(vec3(gl), alb, dry_season ? 0.45 : 0.6) * (dry_season ? 1.12 : 1.0) * shade_in
						* (1.0 + 0.4 * ndl);
				sc *= dry_season ? mix(vec3(0.93, 0.96, 1.05), vec3(1.06, 1.0, 0.9), 0.5 + 0.5 * ndl) : vec3(1.03, 1.0, 0.93);
				alb = mix(alb * (1.0 - 0.3 * max(ring, shadow)) * (1.0 - 0.5 * rim_w), sc, rock_k);
				// Нормаль каменю з фото (×2): освітлений і тіньовий бік кожного каменя.
				nxy = mix(nxy, rn * (dry_season ? 2.0 : 1.6), rock_k);
			}
			if (bank_amt > 0.01) {
				vec3 ba; vec2 bn; float bh; float bc;
				sample_layer(BANK, p, dpx, dpy, vec2(0.0), detail_fade, ba, bn, bh, bc);
				if ((tx + tz) / tsum > 0.05) {
					vec3 sa; vec2 sn; float sh; float sc;
					vec3 sb; float sd;
					sample_layer(BANK, pxy, dxy_x, dxy_y, vec2(0.0), detail_fade, sa, sn, sh, sc);
					sample_layer(BANK, pzy, dzy_x, dzy_y, vec2(0.0), detail_fade, sb, sn, sh, sd);
					ba = (ba * ty + sa * tz + sb * tx) / tsum;
					bc = (bc * ty + sc * tz + sd * tx) / tsum;
				}
				float above_b = (world_pos.y - water_level) / 0.125;
				float contact = 1.0 - smoothstep(0.0, 0.7, above_b);
				vec3 lw = vec3(0.299, 0.587, 0.114);
				float fl = max(dot(alb, lw), 0.004);
				// Тип берега — з вигину русла: ґрунт лише на зовнішній стороні повороту (підмив),
				// смугою, що гуляє 0-2 м із хвилею ~20 м; на плесах і косах — низька трава й солома
				// до води.
				float outer = max(bend_s, 0.0);
				float band = smoothstep(0.25, 0.75, fbm(p * 0.35 + 13.0));
				float cut_amt = smoothstep(0.2, 0.7, outer) * band;
				// Ґрунт грані: L* 22-32, тепло-бурий; текстура лише дає дрібну пістрявість.
				float bl = max(dot(ba * bc, lw), 0.004);
				// Темніше й зеленіше за пісок (у тон прибережної трави), з дрібною варіацією тону.
				vec3 soil = fl * 0.7 * vec3(1.3, 1.0, 0.7) * clamp(bl / 0.05, 0.75, 1.2) * bc * (0.8 + 0.4 * vnoise(p * 14.0));
				alb = mix(alb, soil * (1.0 - 0.3 * contact), bank_amt * cut_amt);
				// Смуга сухої трави вздовж урізу: 0.05–0.4 клітинки за шумом; ширшає на внутрішніх
				// вигинах і зникає на підмитих берегах.
				float thr = mix(0.1, 0.85, smoothstep(0.2, 0.8, fbm(p * 0.45 + 3.0))) - 0.3 * max(-bend_s, 0.0) + 0.4 * outer;
				// Маска 0.2–0.4 клітинки розриває смугу, щоб вона не мала сталої ширини.
				float collar_break = smoothstep(0.25, 0.6, fbm(p * 3.0 + 21.0));
				float straw = smoothstep(thr, thr + 0.35, shore_mask) * (1.0 - cut_amt)
						* collar_break;
				alb = mix(alb, alb * vec3(1.12, 1.05, 0.8), straw * 0.6);
				// Біле на мокрому березі читається як відблиск: стеля ~L* 55 (Y ~ 0.1). На сухій карті стелі нема,
				// бо трава біля ставка там піднята поправкою освітлення і стеля стиснула б її деталь.
				float lc = dot(alb, lw);
				alb *= mix(1.0, min(1.0, 0.1 / max(lc, 1e-4)), bank_amt * (dry_season ? 0.0 : 1.0));
				// Земля, мул і мокрий ґрунт шорсткі: сухим не нижче 0.75, мокра смуга — не глянець.
				rough = mix(rough, mix(0.9, 0.75, contact), bank_amt);
			}
			// Коса — півмісяць: верхній край гуляє шумом, до води — перехід від сухого до мокрого.
			bar_w = clamp(max(-bend_s, 0.0) * 3.0, 0.0, 1.0) * smoothstep(0.05 + 0.35 * fbm(p * 1.1 + 31.0), 0.5 + 0.2 * fbm(p * 1.1 + 31.0), shore_mask);
			// Дрібна нормаль не лягає на обриви: проєкція текстури плоска, а не вздовж схилу.
			nxy *= 1.0 - 0.8 * max(slope_amt * (1.0 - rock_k), bank_amt);
			rock_dbg = rock_k;
		}

		// Мокрість: темніше й глянцевіше. Калюжі — лише в коліях дороги й вікнах болота.
		float wet = clamp(weather_wetness, 0.0, 1.0);
		// Мокре темніше й насиченіше: земля ×0.66, ґрунтівка ×0.8, асфальт і бруківка ×0.75.
		alb *= mix(1.0, 0.66 + 0.14 * road_cov - 0.05 * road_cov * (rt.r + rt.b), wet);
		vec3 wl = vec3(dot(alb, vec3(0.299, 0.587, 0.114)));
		alb = max(mix(wl, alb, 1.0 + 0.25 * wet * (1.0 - road_cov)), vec3(0.0));
		// Мокра земля майже не глянцевіша (шорсткість 0.85): з нижчою зонд і небо додавали в
		// дифузне стільки ж, скільки забирало затемнення, і мокре виходило таким самим, як сухе.
		// Асфальт — до 0.5, не нижче: на 0.22 сонце проти камери робило з дороги хром.
		// Бруківка — до 0.75: її крупний рельєф на 0.45 ловив небо, і мокра бруківка світилась
		// синюватою смугою на ~25 рівнів яскравіше за траву поруч.
		float wet_paved_r = mix(0.75, 0.5, rt.r / max(rt.r + rt.b, 1e-4));
		rough = mix(rough, mix(0.85, wet_paved_r, road_cov * (rt.r + rt.b)), wet);
		// Мокрі смуги коліс — ледь глянцевіші (0.55): на 0.4 вони світились довгими світлими лініями.
		rough = mix(rough, 0.55, wet * wheel * road_cov);
		// Вода стоїть лише на рівному й у низинах: схил крутіший за ~5–7.5°, гребінь (кривизна > 0)
		// і клітинка пагорба (bank_map.g) — без калюж і вікон. Мокре затемнення там лишається.
		// Та сама формула — GroundSurface.puddle_gate (тест).
		vec2 water_mask = bank_s;
		// Маска стежки (Footpaths) — тут, бо нею гасяться й калюжі: на протоптаній стежці
		// і плямі біля воріт води не стоїть навіть у дощ чи на болоті.
		vec2 pm = vec2(0.0);
		if (has_paths) {
			vec2 puv = (p + 0.5) / path_size;
			float pin = step(0.0, puv.x) * step(0.0, puv.y) * step(puv.x, 1.0) * step(puv.y, 1.0);
			pm = texture(path_map, puv).rg * pin * (1.0 - road_cov);
		}
		float path_dry = 1.0 - smoothstep(0.05, 0.25, max(pm.r, pm.g));
		float pud_gate = (1.0 - smoothstep(PUDDLE_SLOPE_LO, PUDDLE_SLOPE_HI, slope_tan))
				* (1.0 - smoothstep(0.0, 0.08, curvature)) * (1.0 - smoothstep(0.2, 0.6, water_mask.g));
		// Калюжі ґрунтівки: у коліях і на всю ширину в низинах (координати дороги, див. вище).
		// У колії вода збігає вже з 2–4°: ґрунтівка вниз по схилу пагорба мала світлі смужки калюж.
		float puddle = rut_pud * road_cov * pud_gate * (1.0 - smoothstep(0.035, 0.07, slope_tan));
		// Калюжі в западинах асфальту й бруківки (paved_sheen — їхня маска).
		puddle = max(puddle, paved_sheen * road_cov * pud_gate) * path_dry;
		// Вікна стоячої води в болоті 0.5–2 м (~10 % площі): темні, з відблиском неба. Лише в
		// мокрому вигляді: на сухій карті на їхньому місці — висохлий торф (сезонне макро болота),
		// а стояча вода під сонцем читалась би як калюжа без дощу.
		// Друга октава (~1.5 м) рве обрис: одне велике вікно з fbm на 5 м мало гілки, як силует птаха.
		float pool_f = fbm(p * 1.6 + 43.0) + 0.16 * (fbm(p * 5.0 + 7.0) - 0.5) + 0.08 * (vnoise(p * 9.0) - 0.5);
		// Біля річки (bank_map.r: клітинка води й ~1 клітинка довкола) — жодної стоячої води:
		// вікна там читались калюжами на березі.
		float bank_k = water_mask.r;
		// Вода лише там, де болото переважає: у суміші з лісом чи кущами пів-вага вікна давала сіру
		// плівку поверх крон.
		float pool_wet = smoothstep(0.6, 0.9, marsh_w) * smoothstep(0.1, 0.35, weather_wetness) * (1.0 - smoothstep(0.2, 0.6, bank_k)) * pud_gate;
		float pool = pool_wet * path_dry * (1.0 - smoothstep(0.27, 0.33, pool_f));
		// Середина вікна відбиває більше неба (до ~40 % сірого), край — оливковий: рівна пляма читалась
		// плямою на ґрунті, а небо на всю ширину давало сірий обідок на переході.
		float pool_ctr = 1.0 - smoothstep(0.12, 0.27, pool_f);
		// Обідок ~0.3–0.5 м: темний мокрий мул (~0.35 від трави поруч), у який вода м'яко переходить.
		float pool_rim = pool_wet * path_dry * (1.0 - smoothstep(0.31, 0.45, pool_f)) * (1.0 - pool);
		alb *= mix(1.0, 0.35, pool_rim) * mix(vec3(1.0), vec3(0.95, 0.97, 0.85), pool_rim);
		puddle = max(puddle, pool);
		alb *= mix(1.0, 0.55, puddle) * mix(1.0, 0.6, max(rut_rim * road_cov, pool * 0.5)) * (1.0 - 0.25 * paved_rim * road_cov);
		// Вікно болота — непрозора оливково-бура торф'яна вода (~40 на екрані) під відблиском неба, а не
		// затемнена трава: крізь множник під водою проступали купини, і вікно читалось сірою плівкою.
		alb = mix(alb, vec3(0.075, 0.058, 0.028), pool);
		// Мокра смуга берега: вага води росте ~3.4 на клітинку біля урізу (0.5), тож
		// 0.1 -> 0.5 — це ~1 м суші перед водою; найтемніша й найглянцевіша при воді.
		// З рельєфом смуга йде за ґрунтом, а не за клітинкою: мокре там, де земля в межах 0.4 м
		// над рівнем води й поруч є вода (маска води з карти висот).
		float shore = 0.0;
		if (use_height) {
			float above_m = (world_pos.y - water_level) / 0.125;
			// Смуга — за горизонталлю (висота / тангенс схилу). Мокрий мул має чітку межу з сухим, що
			// гуляє 0.15–1.3 м від урізу (хвиля ~1–3 м на широкій ~15 м): рівна ширина читалась обведеним
			// контуром, плавне затемнення — розмитою тінню. fbm тримається біля 0.5, тож його розтягнуто smoothstep.
			// У каламутного ставка — вужча, 0.1–0.3 м.
			float run_m = above_m / max(slope_tan, 0.05);
			float murk_s = clamp(water_murk, 0.0, 1.0);
			float wet_w = mix(mix(0.15, 0.6, smoothstep(0.35, 0.65, fbm(p * 4.0 + 47.0))) + 0.7 * smoothstep(0.4, 0.6, fbm(p * 0.5 + 19.0)), mix(0.1, 0.3, fbm(p * 6.0 + 47.0)), murk_s);
			// Межа ~0.1 м, але не вужча за піксель: інакше на дальньому зумі рветься.
			float px_mw = max(length(dpx), length(dpy)) * METRES_PER_TILE;
			float edge_w = max(0.1, px_mw);
			shore = (1.0 - smoothstep(wet_w - edge_w, wet_w + edge_w, run_m)) * smoothstep(0.03, 0.12, shore_mask);
			// Мокрий ґрунт темніший і насиченіший, а не просто сіріший.
			vec3 wet_soil = alb * 0.55;
			wet_soil = max(mix(vec3(dot(wet_soil, vec3(0.299, 0.587, 0.114))), wet_soil, 1.2), vec3(0.0));
			alb = mix(alb, wet_soil, shore);
			// Тонка темна лінія просто в урізі — плівка води на мулі (~0.1 м), з розривами: суцільна
			// читалась олівцевим контуром.
			alb *= mix(1.0, mix(0.95, 0.75, smoothstep(0.4, 0.6, fbm(p * 5.0 + 83.0))), (1.0 - smoothstep(0.0, max(0.12, px_mw), run_m)) * smoothstep(0.03, 0.12, shore_mask));
		}
		// Мокрий берег не дзеркало: шорсткість лише до 0.5.
		// На сухій карті смуга урізу не блищить: відблиск сонця там читався мокрим.
		rough = mix(rough, dry_season ? 0.9 : 0.5, shore);
		// Калюжа й вікно болота матові для світла (небо в них — лише EMISSION нижче); їхня нормаль — брижа,
		// яку додає динамічна частина.
		rough = mix(rough, 1.0, puddle);
		nxy *= 1.0 - puddle;
		float ps = paved_sheen * road_cov;
		float mx = max(shore * 0.12, wet * road_cov * (rt.r + 0.5 * rt.b) * 0.03);
