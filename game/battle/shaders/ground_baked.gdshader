// Земля з запеченого (GroundBake): статичну частину ground.gdshader (покриття, дороги, рельєф, маски
// калюж) один раз пораховано в текстури, тож у кадрі лишається вибірка з них і те, що йде за часом,
// камерою чи глядачем, — тими самими тілами, що й у повному шейдері: брижа й бризки дощу, відбиття неба,
// шрами під маскою `seen` (§3.5), тінь хмар, імла кільця, а біля камери — деталь, якої запікання не тримає.
shader_type spatial;
render_mode blend_mix, cull_back;

varying vec3 world_pos_v;
varying vec2 height_q;

#include "res://game/battle/shaders/ground_lib.gdshaderinc"

// Запечене (GroundBake): albedo sRGB + шорсткість; нахил нормалі (±2), дзеркальність ×2, дзеркало
// берега й асфальту / 0.12; маски калюжі, вікна болота, середини вікна й калюжі на твердому покритті.
uniform sampler2D bake_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bake_normal : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D bake_mask : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool bake_has_mask = false;
// Шар деталі біля камери (код шару в R, його частка в G) — без мипмап і без змішування сусідів: код не
// можна усереднювати.
uniform sampler2D bake_detail : filter_nearest, repeat_disable;
uniform bool bake_has_detail = false;
// Текселів запеченого на клітинку.
uniform float bake_px = 48.0;
// Точка світу (клітинки) в куті запеченого і його розмір у клітинках.
uniform vec2 bake_origin;
uniform vec2 bake_size = vec2(1.0);

const int STONE_CODE = 16;
const int ROT_FLAG = 32;
const float BAKE_BLUR = 1.6;

// Шар `code` біля камери поверх запеченого. Запечене бере макро-фото шару з кроком свого текселя
// (1/bake_px клітинки) і без деталі (detail_fade = 0), а повний шейдер — з кроком пікселя екрана і з
// деталлю. Тут ті самі вибірки, що й у sample_layer, дають відношення яскравості й каверни (западини
// з висоти фото й деталі: борозни ріллі, грудки, щілини між камінням) до запеченого; колір лишається
// запеченим. `s` — частка шару в пікселі, `finer` — наскільки піксель дрібніший за тексель запеченого.
// Без POM: зсув паралакса тут не рахується. Камінь схилу (STONE_CODE) — уже в запеченому.
void near_layer(int code, float s, float finer, float dfade, vec2 p, vec2 dpx, vec2 dpy, inout vec3 alb, inout vec2 nxy) {
	if (code >= STONE_CODE && code < ROT_FLAG) {
		return;
	}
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
	// Слід текселя запеченого: вибірка не дрібніша за BAKE_BLUR текселя в жодному напрямку — тексель
	// запеченого сам точкова вибірка, а збільшений білінійно розмиває ~на два.
	float bt = BAKE_BLUR / (bake_px * mt);
	vec2 cdx = mdx * max(1.0, bt / max(length(mdx), 1e-6));
	vec2 cdy = mdy * max(1.0, bt / max(length(mdy), 1e-6));
	vec2 id[3];
	vec3 w;
	hex_grid(muv, id, w);
	float inv_n = inversesqrt(dot(w, w));
	vec4 mm = vec4(0.0);
	vec4 fine = vec4(0.0);
	vec4 coarse = vec4(0.0);
	for (int i = 0; i < 3; i++) {
		vec2 o;
		mat2 r;
		hex_rand(id[i], fl, layer_aligned[layer] == 2 ? 0.0 : -1.0, o, r);
		float var_f = min(floor(cell_hash(id[i], int(fl) * 4 + 3) * float(macro_variants)), float(macro_variants - 1));
		vec3 c = vec3(r * muv + o, fl * float(macro_variants) + var_f);
		vec4 mv = textureLod(macro_array, vec3(0.5, 0.5, c.z), 14.0);
		mm += w[i] * mv;
		coarse += w[i] * (textureGrad(macro_array, c, r * cdx, r * cdy) - mv);
		if (finer > 0.01) {
			fine += w[i] * (textureGrad(macro_array, c, r * mdx, r * mdy) - mv);
		}
	}
	vec4 mc = clamp(mm + coarse * inv_n, 0.0, 1.0);
	vec4 mf = mix(mc, clamp(mm + fine * inv_n, 0.0, 1.0), finer);
	float lc = max(dot(mc.rgb, lw), 0.01);
	float lf = dot(mf.rgb, lw);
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
		float dinv = inversesqrt(dot(dw, dw));
		vec4 dacc = vec4(0.0);
		vec2 nacc = vec2(0.0);
		for (int i = 0; i < 3; i++) {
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
	float f = mix(1.0, clamp(lf * cf / (lc * cc), 0.3, 2.0), s) * fd;
	// Статична частина з рельєфом стискає розкид яскравості (pow(l, -0.45)): множник доходить у степені 0.55.
	alb *= use_height ? pow(f, 0.55) : f;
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
			float shade_k = mix(1.0, 9.0, smoothstep(0.18, 0.4, slope_tan));
			float shade_fade = 1.0 - 0.4 * smoothstep(25.0, 45.0, cam_dist);
			if (shade_fade < 1.0 && shade_k * hill_shade != 0.0) {
				vec2 bsz = vec2(textureSize(bank_map, 0));
				vec2 bk = (p - map_origin + 0.5) / bsz;
				float near_w = texture(bank_map, bk).r;
				vec2 bo = 1.5 / bsz;
				if ((dry_season && hill_shade < 0.0) || shade_k * hill_shade < -0.2) {
					near_w = max(near_w, 0.8 * max(max(texture(bank_map, bk + vec2(bo.x, 0.0)).r, texture(bank_map, bk - vec2(bo.x, 0.0)).r),
							max(texture(bank_map, bk + vec2(0.0, bo.y)).r, texture(bank_map, bk - vec2(0.0, bo.y)).r)));
				}
				float s = clamp(shade_k * hill_shade, mix(-0.4, -0.2, near_w), 0.55);
				alb *= pow((1.0 + s * shade_fade) / (1.0 + s), 0.55);
			}
		}
		float detail_fade = 1.0 - smoothstep(detail_fade_start, detail_fade_end, cam_dist);
		// Наскільки піксель екрана дрібніший за тексель запеченого: на z12 це ще ~0.9 посередині кадру,
		// хоч деталь там уже згасла.
		float finer = smoothstep(1.0, 2.0, 1.0 / (bake_px * max(max(length(dpx), length(dpy)), 1e-6)));
		if (bake_has_detail && (detail_fade > 0.01 || finer > 0.01)) {
			vec2 dt = texture(bake_detail, buv).rg;
			near_layer(int(dt.r * 255.0 + 0.5), dt.g, finer, detail_fade, p, dpx, dpy, alb, nxy);
		}
#include "res://game/battle/shaders/ground_dynamic.gdshaderinc"
#include "res://game/battle/shaders/ground_tail.gdshaderinc"
		ALBEDO = alb;
		EMISSION = refl * sky_reflection_gain * fx_sky_reflection;
		ROUGHNESS = rough;
		SPECULAR = spec * (1.0 - 0.8 * scar_dark);
		NORMAL_MAP = vec3(nxy * 0.5 + 0.5, 1.0);
	}
}
