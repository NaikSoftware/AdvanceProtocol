// Суцільна земля. Вигляд не знає про сітку: покриття — класи з карт класів (згладжена
// білінійна інтерполяція + повернутий шум зсуву у двох масштабах), дорога — власна
// геометрія з поля RoadCourse (відстань, вісь, уздовж), колії й край — у координатах дороги.
// Повтор текстури ламає гекс-тайлінг: у кожної комірки свій зсув і поворот.
shader_type spatial;
render_mode blend_mix, cull_back;

varying vec3 world_pos_v;
// Точка у системі вузла землі: за нею фрагмент читає карти рельєфу (меш грубший за карту).
varying vec2 height_q;

#include "res://game/battle/shaders/ground_lib.gdshaderinc"

void vertex() {
	height_q = VERTEX.xz;
	if (use_height) {
		vec2 q = VERTEX.xz;
		VERTEX.y = height_at(q).r;
		if (snap_edges && COLOR.a > 0.5) {
			// Частка — з позиції, а не з `COLOR`: колір вершини 8-бітний, і частка 1/255 зсунула б
			// точку з ребра.
			vec2 ab = UV2 - UV;
			VERTEX.y = mix(height_at(UV).r, height_at(UV2).r, clamp(dot(q - UV, ab) / dot(ab, ab), 0.0, 1.0));
		}
	}
	world_pos_v = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 world_pos = world_pos_v;
	float shore_mask = 0.0;
	float curvature = 0.0;
	float bar_mask = 0.0;
	float hill_shade = 0.0;
	float slope_tan = 0.0;
	if (use_height) {
		// Висота й маски — з карти в самому пікселі, не з інтерпольованих вершин. Вузол землі лише
		// зсунутий, тож нормаль вузла = світова, а у видовий простір її переводить VIEW_MATRIX.
		vec4 hm = height_at(height_q);
		vec2 gr = textureLod(gradient_map, height_uv(height_q), 0.0).rg;
		world_pos.y = hm.r;
		shore_mask = hm.g;
		curvature = hm.b;
		bar_mask = hm.a;
		vec3 n = normalize(vec3(gr.x, 1.0, gr.y));
		vec3 t = normalize(vec3(1.0, -gr.x, 0.0));
		NORMAL = normalize(mat3(VIEW_MATRIX) * n);
		TANGENT = normalize(mat3(VIEW_MATRIX) * t);
		BINORMAL = normalize(mat3(VIEW_MATRIX) * cross(n, t));
		hill_shade = dot(n, normalize(sun_dir)) - normalize(sun_dir).y;
		slope_tan = length(gr);
	}
	vec2 p = world_pos.xz;
	// Похідні — до гілки суцільної імли: у сусідніх пікселях, що пішли іншою гілкою, вони не
	// визначені. Текстури в гілці беруть їх звідси (textureGrad) або явний міп. У гілці лишається
	// одна похідна — `dFdx(rs)` для тіні каменю на схилі: маска схилу залежить від покриття дороги
	// всередині гілки, а на межі суцільної імли камінь однаково не видно.
	vec2 dpx = dFdx(p);
	vec2 dpy = dFdy(p);
	vec3 rf = has_roads ? road_sample(p) : vec3(1e3, 0.0, 0.0);
	float fwv = fwidth(rf.y);
	float rv_all = ripple_visibility(p);
	vec2 dxy_x = dFdx(world_pos.xy);
	vec2 dxy_y = dFdy(world_pos.xy);
	vec2 dzy_x = dFdx(world_pos.zy);
	vec2 dzy_y = dFdy(world_pos.zy);
	vec4 haze = vec4(0.0);
	float line_a = 0.0;
	if (surround) {
		haze = fog_bank(world_pos, CAMERA_POSITION_WORLD, normalize(-INV_VIEW_MATRIX[2].xz));
		line_a = surround_line(world_pos, CAMERA_POSITION_WORLD, 0.0, VIEWPORT_SIZE);
	}
	// Під суцільною імлою видно лише її колір: решту матеріалу не рахуємо.
	if (haze.a >= 0.999) {
		ALBEDO = vec3(0.0);
		ROUGHNESS = 1.0;
		SPECULAR = 0.0;
		FOG = vec4(haze.rgb, 1.0);
	} else {
		vec3 g_wn = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
		// Паралакс: промінь від камери; глибина згасає з відстанню до нуля.
		vec3 view = CAMERA_POSITION_WORLD - world_pos;
		float cam_dist = length(view);
		float pom_fade = 1.0 - smoothstep(pom_fade_start, pom_fade_end, cam_dist);
		vec2 pom_dir = -view.xz / max(view.y, 0.2);
		float detail_fade = 1.0 - smoothstep(detail_fade_start, detail_fade_end, cam_dist);
		float forest_fade = 1.0 - smoothstep(9.0, 14.0, cam_dist);
		float shade_fade = 1.0 - 0.4 * smoothstep(25.0, 45.0, cam_dist);
#include "res://game/battle/shaders/ground_static.gdshaderinc"
#include "res://game/battle/shaders/ground_dynamic.gdshaderinc"
#include "res://game/battle/shaders/ground_static_b.gdshaderinc"
#include "res://game/battle/shaders/ground_tail.gdshaderinc"
		ALBEDO = alb;
		EMISSION = refl * sky_reflection_gain * fx_sky_reflection;
		if (debug_view > 0) {
			int c = top[0] + 1;
			vec3 dc = vec3(float(c & 1), float((c >> 1) & 1), float((c >> 2) & 1));
			ALBEDO = vec3(0.0);
			EMISSION = debug_view == 1 ? dc : vec3(debug_view == 2 ? road_cov : rock_dbg);
			rough = 1.0;
		}
		// Камінь матовий: мокрий відблиск сірого неба на крутих нормалях фарбував його в синій, а на
		// низькій шорсткості давав білі іскри в 1 px.
		ROUGHNESS = mix(rough, 1.0, rock_dbg);
		// Колії й смуги коліс темніші й у відбитті: інакше постійний відблиск неба (F0 0.04 при
		// альбедо ~0.06) вдвічі зменшує їхній ΔL* на екрані.
		// Вікна болота під ясним небом віддзеркалювали б синє небо зонда; каламутна стояча вода —
		// темна, тож її дзеркало слабшає з `water_murk` (на Річці 0, множник рівно 1).
		// Мокрий асфальт поза калюжами — 0.4 дзеркала: зонд на шорсткості 0.5 освітлював його до сухого тону.
		SPECULAR = mix(0.5, 0.2, bank_amt) * mix(1.0, road_mul, road_cov) * (1.0 - puddle) * mix(1.0, 0.4, wet * road_cov * (rt.r + rt.b))
				* (1.0 - 0.8 * pool * clamp(water_murk, 0.0, 1.0)) * (1.0 - 0.8 * rock_dbg) * (1.0 - 0.8 * scar_dark);
		NORMAL_MAP = vec3(nxy * 0.5 + 0.5, 1.0);
	}
}

