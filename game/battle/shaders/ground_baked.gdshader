// Земля з запеченого (GroundBake): статичну частину ground.gdshader (покриття, дороги, рельєф, маски
// калюж) один раз пораховано в текстури, тож у кадрі лишається вибірка з них і те, що йде за часом,
// камерою чи глядачем, — тими самими тілами, що й у повному шейдері: брижа й бризки дощу, відбиття неба,
// шрами під маскою `seen` (§3.5), тінь хмар, імла кільця, а також дрібне, чого запікання не тримає на
// кроці свого текселя: деталь домінантного шару, каміння крутого схилу й край дороги.
shader_type spatial;
render_mode blend_mix, cull_back;

varying vec3 world_pos_v;
varying vec2 height_q;
#ifdef GP_C1
// Небо, відбите рівною землею, — у вершинах; калюжа з брижею бере його без власного відліку неба.
varying vec3 sky_v;
#endif
#ifdef GP_C2
// Шум тіні хмар (fbm, плями ~10 клітинок) — у вершинах; поріг плями — у пікселі.
varying float cloud_v;
#endif

#include "res://game/battle/shaders/ground_lib.gdshaderinc"

// Запечене (GroundBake): albedo sRGB + шорсткість; нахил нормалі (±2), дзеркальність ×2, дзеркало
// берега й асфальту / 0.12; маски калюжі, вікна болота, середини вікна й калюжі на твердому покритті.
uniform sampler2D bake_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bake_normal : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bake_mask : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool bake_has_mask = false;
// Шар деталі біля камери (код шару в R, його частка в G) — без мипмап і без змішування сусідів: код не
// можна усереднювати. B, A — частки крутого схилу й берега: їх та сама текстура дає з лінійним фільтром.
uniform sampler2D bake_detail : filter_nearest, repeat_disable;
uniform sampler2D bake_detail_lin : filter_linear, repeat_disable;
uniform bool bake_has_detail = false;
// Текселів запеченого на клітинку.
uniform float bake_px = 48.0;
// Точка світу (клітинки) в куті запеченого і його розмір у клітинках.
uniform vec2 bake_origin;
uniform vec2 bake_size = vec2(1.0);

const int ROT_FLAG = 32;
// Варіанти легшої землі для заміру на телефоні (GroundBake.VARIANTS, `#define GP_<X>`); без них — шейдер гри.
// A1 — одна вибірка макро на вершину гекса (розмите — середнє четвірки пікселів 2×2), A2 — гостріші ваги гекса (слабка
// вершина не вибирається), A3 — відновлення макро лише біля камери; B1 — край і колії дороги на кроці пікселя
// лише біля камери, B2 — дорога лише з запеченого, B3 — дешевший шум краю й колій; C1 — небо в калюжах з
// вершин, C2 — тінь хмар з вершин, C3 — бризки й вітер лише там, де їх видно.
// A1 бере бік пікселя в четвірці з FRAGCOORD, якого функція поза fragment() не бачить.
#ifdef GP_A1
#define NL_FC , vec2 frag_xy
#define NL_FC_ARG , FRAGCOORD.xy
#else
#define NL_FC
#define NL_FC_ARG
#endif
#ifdef GP_B3
#define RF_GRAD , vec2 rf_grad
#define RF_GRAD_ARG , rf_grad
#else
#define RF_GRAD
#define RF_GRAD_ARG
#endif
#ifdef GP_A2
// Поріг ваги вершини гекса: ваги мінус поріг (і знову до суми 1), тож слабка вершина згасає неперервно й не вибирається.
const float HEX_SHARP = 0.15;
#endif
// Розмиття запеченого, у текселях, для осей екрана: 0.6 там, де піксель більший за два текселі (мип
// запеченого розмиває мало понад сам піксель), 1.1 — піксель на тексель, 1.6 — від 2,5 пікселя на тексель
// (білінійне збільшення).
vec2 bake_blur(vec2 dpx, vec2 dpy) {
	vec2 ppt = 1.0 / (bake_px * max(vec2(length(dpx), length(dpy)), vec2(1e-6)));
	return 0.6 + 0.5 * smoothstep(vec2(0.4), vec2(1.0), ppt) + 0.5 * smoothstep(vec2(1.0), vec2(2.5), ppt);
}

// Шар `code` біля камери поверх запеченого. Запечене бере макро-фото шару з кроком свого текселя
// (1/bake_px клітинки) і без деталі (detail_fade = 0), а повний шейдер — з кроком пікселя екрана і з
// деталлю. Тут ті самі вибірки, що й у sample_layer, дають відношення яскравості й каверни (западини
// з висоти фото й деталі: борозни ріллі, грудки, щілини між камінням) до запеченого; колір лишається
// запеченим. `s` — частка шару в пікселі, `dfade` — згасання деталі з відстанню.
// Без POM: зсув паралакса тут не рахується.
void near_layer(int code, float s, float dfade, vec2 p, vec2 dpx, vec2 dpy, inout vec3 alb, inout vec2 nxy NL_FC) {
	bool rot = code >= ROT_FLAG;
	int layer = code % ROT_FLAG;
	if (rot) {
		p = vec2(p.y, -p.x);
		dpx = vec2(dpx.y, -dpx.x);
		dpy = vec2(dpy.y, -dpy.x);
	}
	vec3 lw = vec3(0.299, 0.587, 0.114);
	float fl = float(layer);
	float mt = macro_m[layer] / METRES_PER_TILE;
	vec2 muv = p / mt;
	vec2 mdx = dpx / mt;
	vec2 mdy = dpy / mt;
	// Слід вибірки запеченого: тексель сам фільтрована вибірка фото, а екран бере його ще раз (з мипа чи
	// білінійно), тож розмиття складається з обох — у квадратурі. Збільшений тексель (кілька пікселів на
	// тексель) білінійне розмиває сильніше, ніж мип зменшеного, тож частка від запікання росте з кількістю
	// пікселів на тексель уздовж кожної осі.
	vec2 bt = bake_blur(dpx, dpy) / (bake_px * mt);
	vec2 cdx = mdx * sqrt(1.0 + bt.x * bt.x / max(dot(mdx, mdx), 1e-12));
	vec2 cdy = mdy * sqrt(1.0 + bt.y * bt.y / max(dot(mdy, mdy), 1e-12));
	vec2 id[3];
	vec3 w;
	hex_grid(muv, id, w);
#ifdef GP_A2
	w = max(w - HEX_SHARP, vec3(0.0));
	w /= w.x + w.y + w.z;
#endif
	float inv_n = inversesqrt(dot(w, w));
	vec4 mm = vec4(0.0);
	vec4 fine = vec4(0.0);
	vec4 coarse = vec4(0.0);
	for (int i = 0; i < 3; i++) {
#ifdef GP_A2
		if (w[i] <= 0.0) {
			continue;
		}
#endif
		vec2 o;
		mat2 r;
		hex_rand(id[i], fl, layer_aligned[layer] == 2 ? 0.0 : -1.0, o, r);
		float var_f = min(floor(cell_hash(id[i], int(fl) * 4 + 3) * float(macro_variants)), float(macro_variants - 1));
		vec3 c = vec3(r * muv + o, fl * float(macro_variants) + var_f);
		vec4 mv = textureLod(macro_array, vec3(0.5, 0.5, c.z), 14.0);
		mm += w[i] * mv;
#ifndef GP_A1
		coarse += w[i] * (textureGrad(macro_array, c, r * cdx, r * cdy) - mv);
#endif
		fine += w[i] * (textureGrad(macro_array, c, r * mdx, r * mdy) - mv);
	}
#ifdef GP_A1
	vec4 mf = clamp(mm + fine * inv_n, 0.0, 1.0);
	float lf = dot(mf.rgb, lw);
	// Розмите — середнє четвірки пікселів 2×2 (похідні екрана), а не друга вибірка: розмиття ~1 тексель запеченого
	// на z12, слабше на близькому зумі. Знак — бік пікселя в четвірці.
	vec2 qs = 1.0 - 2.0 * mod(floor(frag_xy), 2.0);
	vec2 la = vec2(lf, mf.a);
	vec2 lq = la + 0.5 * qs.x * dFdx(la) + 0.5 * qs.y * dFdy(la);
	vec4 mc = vec4(0.0, 0.0, 0.0, clamp(lq.y, 0.0, 1.0));
	float lc = max(lq.x, 0.01);
#else
	vec4 mc = clamp(mm + coarse * inv_n, 0.0, 1.0);
	vec4 mf = clamp(mm + fine * inv_n, 0.0, 1.0);
	float lc = max(dot(mc.rgb, lw), 0.01);
	float lf = dot(mf.rgb, lw);
#endif
	float hf = mf.a;

	// Деталь: тільки поки піксель досить великий для повтору й камера близько.
	float fd = 1.0;
	int dl = layer_detail[layer];
	float dfl = float(dl);
	float tpr = repeat_m[dl] / METRES_PER_TILE;
	float px_m = max(length(dpx), length(dpy));
	float keep = smoothstep(6.0, 40.0, tpr / max(px_m, 1e-5)) * dfade * s;
	if (keep > 0.01) {
		vec4 dm = textureLod(albedo_array, vec3(0.5, 0.5, dfl), 14.0);
		vec2 duv = p / tpr;
		vec2 ddx = dpx / tpr;
		vec2 ddy = dpy / tpr;
		vec2 did[3];
		vec3 dw;
		hex_grid(duv, did, dw);
#ifdef GP_A2
		dw = max(dw - HEX_SHARP, vec3(0.0));
		dw /= dw.x + dw.y + dw.z;
#endif
		float dinv = inversesqrt(dot(dw, dw));
		vec4 dacc = vec4(0.0);
		vec2 nacc = vec2(0.0);
		for (int i = 0; i < 3; i++) {
#ifdef GP_A2
			if (dw[i] <= 0.0) {
				continue;
			}
#endif
			vec2 o;
			mat2 r;
			hex_rand(did[i], dfl + 17.0, -1.0, o, r);
			vec3 c = vec3(r * duv + o, dfl);
			dacc += dw[i] * (textureGrad(albedo_array, c, r * ddx, r * ddy) - dm);
			nacc += dw[i] * (r * (textureGrad(normal_array, c, r * ddx, r * ddy).rg * 2.0 - 1.0));
		}
		vec4 d4 = dm + dacc * dinv;
		float lm = max(dot(dm.rgb, lw), 0.05);
		float ld = dot(d4.rgb, lw);
		fd = clamp(1.0 + detail_gain * keep * (ld - lm) / lm, 0.3, 2.0);
		hf += (d4.a - dm.a) * 0.35 * keep;
		vec2 dn = nacc * dinv * keep;
		nxy += rot ? vec2(-dn.y, dn.x) : dn;
	}
	float ck = layer_base[layer] == FOREST ? 0.1 : 0.45;
	float cf = 1.0 - ck * clamp((mm.a - hf) * 2.5, 0.0, 1.0);
	float cc = 1.0 - ck * clamp((mm.a - mc.a) * 2.5, 0.0, 1.0);
	// Нижня межа 0.03, а не 0.3: найтемніші щілини між купинами й каменями — у 3–5 разів темніші за
	// розмите запечене, і з межею 0.3 вони лягали сірими.
	// Здалеку (піксель більший за тексель запеченого) відновлена деталь сильніша, ніж у повного шейдера:
	// мип запеченого вже тримає частину її, а оцінка розмиття не знає вмісту. Сила відношення там — 0.7.
	float gain = mix(0.7, 1.0, smoothstep(0.5, 1.0, 1.0 / (bake_px * max(length(dpx), length(dpy)))));
	float f = mix(1.0, clamp(lf * cf / (lc * cc), 0.03, 2.0), s * gain) * fd;
	// Статична частина з рельєфом стискає розкид яскравості (pow(l, -0.45)): множник доходить у степені 0.55.
	alb *= use_height ? pow(f, 0.55) : f;
}

// Край дороги на кроці пікселя: у запеченому він розмитий на ~1–2 текселі (17 см), а в повному асфальт
// переходить у траву за ~0.2 м, і за ним іде гравійне узбіччя ~0.1 м з чітким зовнішнім краєм. Тут та сама
// модель краю (road_edge_distance, узбіччя як у ground_static) рахується двічі — на кроці екрана й розмита,
// як у запеченому, — і до пікселя додається різниця. Кольори дороги й трави беруться із запеченого за краєм
// по обидва боки, тож власна фактура пікселя лишається. Кінці асфальту (зубці, уламки) — у запеченому як є.
// `rf`, `rt` — поле й тип дороги в пікселі (гравій уже доданий до ґрунтівки, асфальт обрізаний по краю),
// `de` — відстань до краю, `blur` — розмиття запеченого, м; `c_s`, `c_b` — покриття дороги різке й розмите.
vec3 road_edge_fix(vec2 p, vec3 rf, vec4 rt, float de, float blur, float c_s, float c_b, vec2 bdx, vec2 bdy RF_GRAD) {
	float soft = road_edge_soft(rt);
	float sb = sqrt(soft * soft + blur * blur);
	// Узбіччя асфальту: смуга 0–0.1 м за краєм.
	float sh_edge = shoulder_edge(rf);
	float w_s = rt.r * step(0.0, de) * (1.0 - smoothstep(-0.015, 0.015, de - sh_edge)) * (1.0 - c_s) * shoulder_cover(p);
	float sw = sqrt(0.015 * 0.015 + blur * blur);
	float w_b = rt.r * (smoothstep(-sw, sw, de) - smoothstep(sh_edge - sw, sh_edge + sw, de)) * (1.0 - c_b) * 0.925;
	if (abs(c_s - c_b) < 0.004 && abs(w_s - w_b) < 0.004) {
		return vec3(0.0);
	}
	// Напрям від дороги — похідна відстані до краю.
#ifdef GP_B3
	// Напрям від дороги з похідних екрана (поле в fragment(), до розгалуження), без двох відліків поля.
	vec2 g = rf_grad;
#else
	float e = 0.02;
	vec2 g = vec2(road_sample(p + vec2(e, 0.0)).x - rf.x, road_sample(p + vec2(0.0, e)).x - rf.x);
#endif
	vec2 n = g / max(length(g), 1e-5);
	vec2 pr = p + n * ((-sb - 0.25 - de) / METRES_PER_TILE);
	vec2 pg = p + n * ((sh_edge * rt.r + sb + 0.25 - de) / METRES_PER_TILE);
	vec3 road_c = textureGrad(bake_albedo, (pr - bake_origin) / bake_size, bdx, bdy).rgb;
	vec3 side_c = textureGrad(bake_albedo, (pg - bake_origin) / bake_size, bdx, bdy).rgb;
	// Гравій узбіччя — тон асфальту до його затемнення (road_mul), з дрібним зерном, після стиснення
	// яскравості (степінь 0.55).
	float wet = clamp(weather_wetness, 0.0, 1.0);
	vec3 sh_c = road_c / mix(PAVED_DRY_K, PAVED_WET_K, wet);
	float grain = pow(shoulder_grain(p), 0.55);
	vec3 m_s = mix(mix(side_c, road_c, c_s), sh_c * grain, w_s);
	vec3 m_b = mix(mix(side_c, road_c, c_b), sh_c, w_b);
	return m_s - m_b;
}

// Площа профілю колії 1 - smoothstep(0.06 - f, 0.19 + f, t) на t >= 0, м.
float rut_area(float f) {
	float a = 0.06 - f;
	float w = 0.13 + 2.0 * f;
	float x0 = max(-a, 0.0) / w;
	return max(a, 0.0) + w * (0.5 - (x0 - x0 * x0 * x0 + 0.5 * x0 * x0 * x0 * x0));
}

// Колії ґрунтівки на кроці пікселя: дно колії (~0.4 м), калюжі в ній (0.36–0.56 м) і обідок (~0.3 м) — лише
// 2–3 текселі запеченого, тож у ньому колія лягала блідим слідом. Тут ті самі маски (rut_shape, rut_marks)
// рахуються двічі — на кроці екрана й так, як їх бачить запечене (крок текселя запікання й розмиття
// вибірки), — і альбедо множиться на відношення їхніх множників, а маска калюжі для динамічної частини
// (брижа, небо) отримує різницю. Сухе знебарвлення дна колії не відновлюється — лише темнота й калюжі.
void rut_fix(vec4 rt, vec3 rf, vec2 drf, vec2 dpx, vec2 dpy, float blur, float c_s, float c_b, inout vec3 alb, inout float puddle) {
	float straight; float track; float rut_k; float pd; float pw; float present; float low;
	rut_shape(rf, rt, straight, track, rut_k, pd, pw, present, low);
	if (straight < 0.001) {
		return;
	}
	// Крок поля поперек дороги на текселі запікання (fwidth у проході запікання): градієнт v у світі зі
	// зміни на екрані.
	float det = dpx.x * dpy.y - dpx.y * dpy.x;
	vec2 gv = abs(det) > 1e-12 ? vec2(drf.x * dpy.y - drf.y * dpx.y, drf.y * dpx.x - drf.x * dpy.x) / det : vec2(0.0);
	float fwv_s = abs(drf.x) + abs(drf.y);
	float fwv_bake = (abs(gv.x) + abs(gv.y)) / bake_px;
	float fwv_b = max(fwv_s, sqrt(fwv_bake * fwv_bake + blur * blur));
	float px_s = max(length(dpx), length(dpy)) * METRES_PER_TILE;
	// Калюжу, вужчу за ~3 px, запікання гасило за своїм текселем, а не за пікселем екрана.
	float px_b = METRES_PER_TILE / bake_px;
	float rut_s; float pud_s; float rim_s;
	float rut_b; float pud_b; float rim_b;
	rut_marks(track, straight, pd, pw, present, low, fwv_s, px_s, rut_s, pud_s, rim_s);
	rut_marks(track, straight, pd, pw, present, low, fwv_b, px_b, rut_b, pud_b, rim_b);
	// Запечене лише усереднює (білінійно чи мипом): площа колії лишається тією, що на текселі запікання. А
	// розширення краю на піксель у rut_marks площу збільшує, тож розмита маска множиться на відношення площ.
	rut_b *= rut_area(fwv_bake) / rut_area(fwv_b);
	rim_b *= (0.3 + fwv_bake) / (0.3 + fwv_b);
	if (abs(rut_s - rut_b) + abs(pud_s - pud_b) + abs(rim_s - rim_b) < 0.004) {
		return;
	}
	// Множники повного шейдера (ground_static): дно колії темніше й мокре буріше (до стиснення яскравості,
	// тож у степені 0.55), калюжа ×0.55, обідок ×0.6. Калюжа гаситься схилом і берегом так само, як у
	// запеченому: та сама частка, що лишилась від запеченої маски.
	float wf = mud_amount > 0.0 ? 1.0 : clamp(weather_wetness, 0.0, 1.0);
	float dark = dry_season ? 0.22 : 0.5;
	float gate = pud_b * c_b > 0.02 ? clamp(puddle / (pud_b * c_b), 0.0, 1.0) : 0.0;
	vec3 lw = vec3(0.299, 0.587, 0.114);
	vec3 f[2];
	for (int i = 0; i < 2; i++) {
		float rut = i == 0 ? rut_s : rut_b;
		float cov = i == 0 ? c_s : c_b;
		vec3 tint = mix(vec3(1.0), vec3(1.0, 0.9, 0.78), rut * 0.7 * wf * cov);
		if (use_height) {
			tint *= pow(max(dot(tint, lw), 1e-3), -0.45);
		}
		float pud = (i == 0 ? pud_s : pud_b) * cov * gate;
		float rim = (i == 0 ? rim_s : rim_b) * cov;
		f[i] = tint * (1.0 - rut * rut_k * dark * rt.g * cov) * mix(1.0, 0.55, pud) * mix(1.0, 0.6, rim);
	}
	alb *= f[0] / max(f[1], vec3(1e-3));
	puddle = clamp(puddle + (pud_s * c_s - pud_b * c_b) * gate, 0.0, 1.0);
}

void vertex() {
	height_q = VERTEX.xz;
	if (use_height) {
		vec2 q = VERTEX.xz;
		VERTEX.y = height_at(q).r;
		if (snap_edges && COLOR.a > 0.5) {
			vec2 ab = UV2 - UV;
			VERTEX.y = mix(height_at(UV).r, height_at(UV2).r, clamp(dot(q - UV, ab) / dot(ab, ab), 0.0, 1.0));
		}
	}
	world_pos_v = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
#ifdef GP_C1
	sky_v = overcast_sky_at(reflect(-normalize(CAMERA_POSITION_WORLD - world_pos_v), vec3(0.0, 1.0, 0.0)), TIME, sky_clear);
#endif
#ifdef GP_C2
	cloud_v = fbm(world_pos_v.xz * 0.04 + TIME * vec2(0.02, 0.008));
#endif
}

void fragment() {
	vec3 world_pos = world_pos_v;
	float hill_shade = 0.0;
	float slope_tan = 0.0;
	if (use_height) {
		vec4 hm = height_at(height_q);
		vec2 gr = textureLod(gradient_map, height_uv(height_q), 0.0).rg;
		world_pos.y = hm.r;
		vec3 n = normalize(vec3(gr.x, 1.0, gr.y));
		vec3 t = normalize(vec3(1.0, -gr.x, 0.0));
		NORMAL = normalize(mat3(VIEW_MATRIX) * n);
		TANGENT = normalize(mat3(VIEW_MATRIX) * t);
		BINORMAL = normalize(mat3(VIEW_MATRIX) * cross(n, t));
		hill_shade = dot(n, normalize(sun_dir)) - normalize(sun_dir).y;
		slope_tan = length(gr);
	}
	vec2 p = world_pos.xz;
	vec2 dpx = dFdx(p);
	vec2 dpy = dFdy(p);
	float rv_all = ripple_visibility(p);
	vec2 buv = (p - bake_origin) / bake_size;
	vec2 bdx = dpx / bake_size;
	vec2 bdy = dpy / bake_size;
	vec4 haze = vec4(0.0);
	float line_a = 0.0;
	if (surround) {
		haze = fog_bank(world_pos, CAMERA_POSITION_WORLD, normalize(-INV_VIEW_MATRIX[2].xz));
		line_a = surround_line(world_pos, CAMERA_POSITION_WORLD, 0.0, VIEWPORT_SIZE);
	}
	if (haze.a >= 0.999) {
		ALBEDO = vec3(0.0);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		FOG = vec4(haze.rgb, 1.0);
	} else {
		float cam_dist = length(CAMERA_POSITION_WORLD - world_pos);
		vec4 t0 = textureGrad(bake_albedo, buv, bdx, bdy);
		vec4 t1 = textureGrad(bake_normal, buv, bdx, bdy);
		vec4 t2 = bake_has_mask ? textureGrad(bake_mask, buv, bdx, bdy) : vec4(0.0);
		vec3 alb = t0.rgb;
		float rough = t0.a;
		vec2 nxy = (t1.rg - 0.5) * 4.0;
		float spec = t1.b * 0.5;
		float mx = t1.a * 0.12;
		float puddle = t2.r;
		float pool = t2.g;
		float pool_ctr = t2.b;
		float ps = t2.a;
		float wet = clamp(weather_wetness, 0.0, 1.0);
		if (use_height) {
			// Запечене світло-тінь схилу — на повну силу; здалеку повний шейдер послаблює його (shade_fade).
			// Після стиснення яскравості (pow -0.45 у статичній частині) множник доходить у степені 0.55.
			float shade_fade = shade_fade_at(cam_dist);
			if (shade_fade < 1.0 && hill_shade != 0.0) {
				vec2 bank_s;
				float near_w;
				float s = hill_shade_term(p, hill_shade, slope_tan, bank_s, near_w);
				alb *= pow((1.0 + s * shade_fade) / (1.0 + s), 0.55);
			}
		}
		float detail_fade = 1.0 - smoothstep(detail_fade_start, detail_fade_end, cam_dist);
		// Наскільки піксель екрана дрібніший за тексель запеченого: на z12 це ще ~0.9 посередині кадру,
		// хоч деталь там уже згасла.
		float rock_k = 0.0;
		if (bake_has_detail) {
			vec2 dt = texture(bake_detail, buv).rg;
			// Схил і берег у запеченому мають сплощену нормаль; деталь і камінці кладуться на несплощену,
			// а тоді сплощуються разом, як у повному шейдері.
			vec2 sb = texture(bake_detail_lin, buv).ba;
			float flat_k = 1.0 - 0.8 * max(sb.x, sb.y);
			nxy /= max(flat_k, 0.2);
			// Частка шару 0 (немає чого відновлювати): відношення в near_layer множиться на неї, а деталь — на keep ∝ їй, тож виклик нічого б не змінив.
#ifdef GP_A3
			// Лише біля камери: відновлення макро згасає, поки піксель екрана не дрібніший за тексель запеченого
			// (1–1.5 пікселя на тексель), і далі вибірок нема.
			float near_k = smoothstep(1.0, 1.5, 1.0 / (bake_px * max(length(dpx), length(dpy))));
			if (dt.g * near_k > 0.0) {
				near_layer(int(dt.r * 255.0 + 0.5), dt.g * near_k, detail_fade, p, dpx, dpy, alb, nxy NL_FC_ARG);
			}
#else
			if (dt.g > 0.0) {
				near_layer(int(dt.r * 255.0 + 0.5), dt.g, detail_fade, p, dpx, dpy, alb, nxy NL_FC_ARG);
			}
#endif
			if (sb.x > 0.01) {
				rock_k = slope_stones(p, dpx, dpy, sb.x, alb, nxy);
			}
			nxy *= 1.0 - 0.8 * max(sb.x * (1.0 - rock_k), sb.y);
		}
#ifdef GP_B2
		// Край дороги й колії — лише із запеченого (розмиті на його тексель).
		if (false) {
#elif defined(GP_B1)
		// Край і колії на кроці пікселя — лише біля камери, де піксель дрібніший за тексель запеченого.
		float road_k = smoothstep(1.0, 1.5, 1.0 / (bake_px * max(length(dpx), length(dpy))));
		if (has_roads && road_k > 0.0) {
#else
		if (has_roads) {
#endif
			vec3 rf = road_sample(p);
			// Похідні — до розгалуження: поза ним вони не визначені.
			vec2 drf = vec2(dFdx(rf.y), dFdy(rf.y));
#ifdef GP_B3
			// Градієнт відстані до дороги у світі зі зміни на екрані (як gv у rut_fix).
			vec2 drx = vec2(dFdx(rf.x), dFdy(rf.x));
			float jdet = dpx.x * dpy.y - dpx.y * dpy.x;
			vec2 rf_grad = abs(jdet) > 1e-12 ? vec2(drx.x * dpy.y - drx.y * dpx.y, drx.y * dpx.x - drx.x * dpy.x) / jdet : vec2(1.0, 0.0);
#endif
			if (abs(rf.x) < 1.2) {
				vec2 tsz = vec2(textureSize(road_type, 0));
				vec4 rt = textureLod(road_type, ((p - map_origin + 0.5) * road_px) / tsz, 0.0);
				rt.g += rt.b;
				rt.b = 0.0;
				// Біля справжнього кінця асфальту (зубці, уламки) край лишається запеченим.
				bool near_end = false;
				if (rt.r > 0.001 && rt.r < 0.999) {
					for (int ei = 0; ei < asphalt_end_count && ei < 16; ei++) {
						near_end = near_end || distance(p, asphalt_ends[ei].xy) < 2.0;
					}
					rt = asphalt_cut(rt, asphalt_edge(rt, 0.0, 0.0), 0.0);
				}
				float soft = road_edge_soft(rt);
				float blur = 0.5 * length(bake_blur(dpx, dpy) * (METRES_PER_TILE / bake_px));
				float sb = sqrt(soft * soft + blur * blur);
				// Межі, у яких лежить de = rf.x + шум·amp + виступ (road_edge_distance: обидва шуми в [-1, 1], виступ в [0, 1]).
				// Глибоко на дорозі (de ≤ -sb) покриття рівно 1 і край нічого не додає, далеко за краєм (de ≥ ext) — рівно 0 і так само:
				// шум країв (сім vnoise) і весь край-фікс там дають нуль, тож їх не рахуємо.
				float amp = 0.08 * rt.r + 0.3 * rt.g + 0.15 * rt.b;
				float bite = 0.6 * rt.g + 0.12 * rt.b;
				float sw = sqrt(0.015 * 0.015 + blur * blur);
				bool deep = rf.x + amp + bite + 0.002 <= -sb;
				bool far_out = rf.x - amp - 0.002 >= max(max(sb, 0.14), 0.125 + sw);
				if (!far_out) {
					float de = -1000.0;
					float c_s = 1.0;
					float c_b = 1.0;
					if (!deep) {
						de = road_edge_distance(p, rf, rt);
						c_s = 1.0 - smoothstep(-soft, soft, de);
						c_b = 1.0 - smoothstep(-sb, sb, de);
					}
					// Під водою (міст, брід) дороги не видно — як у повному шейдері.
					float dry = use_height ? smoothstep(-0.05, 0.25, (world_pos.y - water_level) / 0.125) : 1.0;
#ifdef GP_B1
					vec3 alb0 = alb;
					float puddle0 = puddle;
#endif
					if (!near_end) {
						vec3 edge = vec3(0.0);
						if (!deep) {
							edge = road_edge_fix(p, rf, rt, de, blur, c_s, c_b, bdx, bdy RF_GRAD_ARG);
						}
						alb = max(alb + dry * edge, vec3(0.0));
					}
					if (rt.g > 0.01 && dry > 0.0) {
						rut_fix(rt, rf, drf, dpx, dpy, blur, c_s * dry, c_b * dry, alb, puddle);
					}
#ifdef GP_B1
					alb = mix(alb0, alb, road_k);
					puddle = mix(puddle0, puddle, road_k);
#endif
				}
			}
		}
#include "res://game/battle/shaders/ground_dynamic.gdshaderinc"
#include "res://game/battle/shaders/ground_tail.gdshaderinc"
		ALBEDO = alb;
		EMISSION = refl * sky_reflection_gain * fx_sky_reflection;
		// Камінь матовий і без дзеркала, як у повному шейдері.
		ROUGHNESS = mix(rough, 1.0, rock_k);
		SPECULAR = spec * (1.0 - 0.8 * scar_dark) * (1.0 - 0.8 * rock_k);
		NORMAL_MAP = vec3(nxy * 0.5 + 0.5, 1.0);
	}
}
