// Запікання землі (GroundBake): ті самі статичні тіла, що й у ground.gdshader, у вигляді згори, по текселю
// запеченої текстури на піксель. Прохід `bake_pass` пише свою четвірку каналів (MRT у Godot нема):
// 0 — альбедо (sRGB) і шорсткість; 1 — нахил нормалі, дзеркальність, дзеркало мокрого берега й асфальту;
// 2 — маски калюж і вікон болота для динамічної частини; 3 — шар близької деталі та його частка, частки
// схилу й берега. Камінців схилу тут нема: їх малює кадр (slope_stones). Шрамів, хмар, імли, брижі й бризок тут нема:
// шрами — свої в кожного глядача (§3.5), решта йде за часом чи камерою.
// canvas_item, а не ортографічна 3D-камера: між шейдером і даними не стає ні світло, ні тонмапінг, а
// blend_disabled пише альфу як дані.
shader_type canvas_item;
render_mode blend_disabled, unshaded;

#define GROUND_BAKE
#include "res://game/battle/shaders/ground_lib.gdshaderinc"
// Затінення неба (GroundOcclusion): видимість неба над світом, 8 текселів на клітинку, тексель (0, 0) — кут
// клітинки map_origin. Сила — з вигляду карти (`BattleLook.occlusion`), зсув від сонця — WeatherRig. Лише тут і
// в ground_bake: запечений шейдер бере його вже в альбедо й семплера не отримує (їх там і так 19).
uniform bool has_occlusion = false;
uniform sampler2D occlusion_map : filter_linear, repeat_disable;
uniform vec2 occlusion_size = vec2(1.0);
global uniform float ground_occlusion;
global uniform vec2 ground_occlusion_shift;

// Точка світу (клітинки) у куті текстури, текселів на клітинку, зсув шматка в текселях і його розмір.
uniform vec2 bake_origin;
uniform float bake_px = 32.0;
uniform vec2 bake_offset;
uniform vec2 bake_chunk;
// Позиція вузла землі (xz): карти рельєфу читаються в його системі.
uniform vec2 bake_node;
uniform int bake_pass = 0;
const int ROT_FLAG = 32;

vec3 linear_to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void fragment() {
	vec2 p0 = bake_origin + (bake_offset + UV * bake_chunk) / bake_px;
	vec2 height_q = p0 - bake_node;
	vec3 world_pos = vec3(p0.x, 0.0, p0.y);
	float shore_mask = 0.0;
	float curvature = 0.0;
	float bar_mask = 0.0;
	float hill_shade = 0.0;
	float slope_tan = 0.0;
	vec3 g_wn = vec3(0.0, 1.0, 0.0);
	if (use_height) {
		vec4 hm = height_at(height_q);
		vec2 gr = textureLod(gradient_map, height_uv(height_q), 0.0).rg;
		world_pos.y = hm.r;
		shore_mask = hm.g;
		curvature = hm.b;
		bar_mask = hm.a;
		vec3 n = normalize(vec3(gr.x, 1.0, gr.y));
		g_wn = n;
		hill_shade = dot(n, normalize(sun_dir)) - normalize(sun_dir).y;
		slope_tan = length(gr);
	}
	vec2 p = world_pos.xz;
	vec2 dpx = dFdx(p);
	vec2 dpy = dFdy(p);
	vec3 rf = has_roads ? road_sample(p) : vec3(1e3, 0.0, 0.0);
	float fwv = fwidth(rf.y);
	vec2 dxy_x = dFdx(world_pos.xy);
	vec2 dxy_y = dFdy(world_pos.xy);
	vec2 dzy_x = dFdx(world_pos.zy);
	vec2 dzy_y = dFdy(world_pos.zy);
	// Вигляд згори без камери: паралаксу й близької деталі нема (їх додає легкий шейдер біля камери),
	// запечене світло-тінь схилу — на повну силу (легкий шейдер послаблює його здалеку).
	float pom_fade = 0.0;
	vec2 pom_dir = vec2(0.0);
	float detail_fade = 0.0;
	float forest_fade = 0.0;
	float shade_fade = 1.0;
	{
#include "res://game/battle/shaders/ground_static.gdshaderinc"
#include "res://game/battle/shaders/ground_static_b.gdshaderinc"
		if (bake_pass == 0) {
#ifdef BAKE_RAW
			// gl_compatibility не переводить `source_color` і при читанні запеченого: альбедо пишеться як є.
			COLOR = vec4(alb, mix(rough, 1.0, rock_dbg));
#else
			COLOR = vec4(linear_to_srgb(alb), mix(rough, 1.0, rock_dbg));
#endif
		} else if (bake_pass == 1) {
			float spec = ground_specular(bank_amt, road_mul, road_cov, puddle, wet, rt.r + rt.b, pool, rock_dbg) * sky_vis;
			COLOR = vec4(clamp(nxy * 0.25 + 0.5, 0.0, 1.0), spec * 2.0, mx / 0.12);
		} else if (bake_pass == 2) {
			COLOR = vec4(puddle, pool, pool_ctr, ps);
		} else {
			// Шар деталі біля камери: код (шар macro_array; +ROT_FLAG — рілля, повернута на 90°) і частка, з
			// якою його текстура доходить до альбедо; частки крутого схилу (камінці в кадрі) і берега.
			int code = max(dom_layer, 0);
			float s = wsum > 0.0 ? dom_w / wsum : 0.0;
			if (plough_a > 0.5) {
				code = plough_layer + (plough_axis[pf] == 1 ? ROT_FLAG : 0);
				s = plough_a;
			} else {
				s *= 1.0 - plough_a;
			}
			// Під ґрунтівкою з рідким тілом (трава між коліями) видно більше покриття, ніж текстури дороги:
			// тоді деталь бере покриття з тим, що від нього лишилось.
			float road_s = road_cov * road_tex_k;
			float ground_s = s * (1.0 - road_s);
			if (road_cov > 0.5 && road_s >= ground_s) {
				code = road_layer[road_t1];
				s = road_s;
			} else {
				s = ground_s;
			}
			s *= 1.0 - pool;
			COLOR = vec4(float(code) / 255.0, s, stone_amt, bank_amt);
		}
	}
}
