// Спільна бібліотека землі: uniform-и, сталі й функції шарів. Її беруть повний шейдер (ground.gdshader),
// запікання (ground_bake.gdshader) і легкий шейдер із запеченого (ground_baked.gdshader): один код — один вигляд.

global uniform float weather_wetness;
global uniform float cloud_shadow_strength;
// Сила власного відбиття неба в калюжах і на мокрому березі (див. water.gdshader).
global uniform float sky_reflection_gain;
// Перемикачі ефектів у налаштуваннях (SettingsService): 1 — увімкнено, 0 — вимкнено. Множать те, що поставив
// WeatherRig, а не підміняють, і вимкнений ефект не рахується зовсім.
global uniform float fx_sky_reflection;
global uniform float fx_rain_ripples;
global uniform float fx_cloud_shadows;
// Тон трави й листя за порою року (`BattleLook.foliage_tint`); дорогу не зачіпає.
global uniform vec3 foliage_tint;
// Суха протоптана стежка карти (`BattleLook.path_earth_dry`, `path_trod_dry`, `path_dry_k`).
global uniform vec3 path_earth_dry;
global uniform vec3 path_trod_dry;
global uniform vec3 path_dry_k;
// Каламутність стоячої води під ясним небом (як у water.gdshader): вікна болота не блакитні.
global uniform float water_murk;

// Карти класів покриття (GroundSurface._set_classes): піксель — клітинка (з відступом), канал —
// слот класу; class_layer — шар macro_array кожного слоту.
uniform sampler2D class_map0 : filter_linear, repeat_disable;
uniform sampler2D class_map1 : filter_linear, repeat_disable;
uniform int class_layer[8];
// Рілля — прямокутні поля (GroundSurface.plough_fields): у карті класів клітинки поля — лука,
// а рілля лягає поверх клітинок поля з прямим краєм. plough_map — номер поля + 1 у кожній
// клітинці (0 — не рілля), plough_axis — 1, коли довгий бік поля вздовж z (борозни
// повертаються на 90°).
uniform sampler2D plough_map : filter_nearest, repeat_disable;
uniform int plough_axis[64];
// Додатковий відступ кожного боку поля (клітинки: -x, -y, +x, +y) від дороги, що підходить до
// нього (GroundSurface: між краєм поля й дорогою — 1–2 м трави). Бік лишається прямим.
uniform vec4 plough_inset[64];
// Де стоячої води бути не може: r — смуга біля річки (GroundSurface.bank_mask: клітинка води
// й сусідні), g — клітинка пагорба (GroundSurface.hill_mask).
uniform sampler2D bank_map : filter_linear, repeat_disable;
uniform int plough_layer = -1;
// Суха пора (GroundSurface.season — `summer` чи `early`): без моху й пучків трави в лісі, тінь
// купок щебеню від сонця.
uniform bool dry_season = false;

// Номер поля ріллі в клітинці карти класів; поза картою й не рілля — -1.
int plough_id(ivec2 c) {
	ivec2 sz = textureSize(plough_map, 0);
	if (c.x < 0 || c.y < 0 || c.x >= sz.x || c.y >= sz.y) {
		return -1;
	}
	return int(round(texelFetch(plough_map, c, 0).r * 255.0)) - 1;
}
// Слот класу двору (`YARD`, клітинки будівель): поле з плямами втоптаного ґрунту 2–6 м;
// -1 — двору нема.
uniform int yard_slot = -1;
// Протоптані стежки (Footpaths.bake): R — знос стежки, G — витоптана пляма; 64 px на клітинку, мипмапи.
// Маска публічна, туман її не множить; координати дошки, як у scar_size.
uniform bool has_paths = false;
uniform sampler2D path_map : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec2 path_size = vec2(1.0);
// Клітинка, що відповідає пікселю (0, 0) карт класів (від'ємна при відступі).
uniform vec2 map_origin = vec2(0.0);
// Властивості шарів macro_array (до 16; перші 8 — шари деталі, далі — підтипи):
// базовий шар (дорога, поле, ліс), шар деталі, вирівнювання макро (2 — поворот лише 0/180°).
uniform int layer_base[16];
uniform int layer_detail[16];
uniform int layer_aligned[16];
// Метрів на повтор макро шару (CC0-скани мають власний фізичний розмір: 20 м, 25 м тощо).
uniform float macro_m[16];
// Дорога (RoadCourse.rasterise): R — знакова відстань до краю (м), G — бокове v (м),
// B — (u mod 64) / 16, A — floor(u / 64); типи: асфальт, ґрунтівка, гравійне узбіччя
// (вага B; бруківки нема), A — близькість розвилки.
uniform bool has_roads = false;
uniform sampler2D road_field : filter_nearest, repeat_disable;
uniform sampler2D road_type : filter_linear, repeat_disable;
uniform float road_px = 8.0;
// Справжні кінці асфальту (клітинки): кришіння, зубці й уламки — лише біля них, бічний край лишається рівним.
uniform vec4 asphalt_ends[16];
uniform int asphalt_end_count = 0;
// Шари macro_array для асфальту, ґрунтівки, бруківки.
uniform int road_layer[3];
uniform sampler2DArray albedo_array : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_array : filter_linear_mipmap_anisotropic, repeat_enable;
// Макро: вид зверху, один повтор — macro_m метрів свого шару, вміст намальовано в реальному
// розмірі (колії 0.3-0.5 м, калюжі 1-3 м). Альфа = висота. Деталь (albedo_array) —
// фото-текстури в реальному масштабі REPEAT_M: лише модуляція яскравості й нормаль
// біля камери поверх макро, колір не замінює.
uniform sampler2DArray macro_array : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Варіантів макро на шар: індекс шару в macro_array = layer * macro_variants + variant.
uniform int macro_variants = 1;
uniform float mud_amount = 0.0;
// Шрами бою (ScarMap): R — випалене під уламками, A — попіл; 32 текселі на тайл дошки. Маска — розвідане
// (`seen`) глядача, тексель на тайл: шрам на нерозвіданому був би доносом про бій (§3.5).
uniform bool has_scars = false;
uniform sampler2D scar_map : filter_linear, repeat_disable;
// Маска — найближчим текселем, без змішування: лінійна фільтрація розтягувала шрам на пів тайла в нерозвідане
// (третій гравець бачив би обідок там, де ніколи не був).
uniform sampler2D scar_seen : filter_nearest, repeat_disable;
uniform vec2 scar_size = vec2(1.0);

// Шари з GroundSurface.TEX_LAYERS.
const int ROAD = 0;
const int FIELD = 1;
const int HILL = 3;
const int FOREST = 2;
const int MARSH = 4;
const int MUD = 5;
// Шар берега (русла) — під WATER, BRIDGE і BRIDGE_DESTROYED (GroundSurface.TEX_LAYER_FOR_KIND).
const int BANK = 7;
// Колір піску коси.
const vec3 SAND_TINT = vec3(3.1, 2.6, 1.8);

// Підсилення альбедо шару: текстура лісової підстилки майже чорна (середнє 55
// проти 75 у поля), а під деревами вона мусить читатись як бура листва.
vec3 layer_gain(int layer) {
	return layer == FOREST ? vec3(1.45, 1.35, 1.2) : vec3(1.0);
}

// Реальний розмір, який покриває ОДИН повтор ДЕТАЛЬНОЇ текстури, у метрах (клітинка
// = 8 м) — за шарами GroundSurface.TEX_LAYERS: road, field, forest, hill, marsh, mud,
// rubble, bank. Міряно по самих текстурах (1024 px): камінь бану ~25 px -> 3 см => 1.5 м;
// цеглина щебню ~40-100 px -> 20-40 см => 3.5 м; колія багна ~80 px => 3.5 м;
// трава/підстилка 4-8 см => 1.5-2 м; асфальт 2.5 м. Значення — GroundSurface.REPEAT_M.
uniform float repeat_m[8];
// Глибина рельєфу шару, метри (альфа макро = висота 0..1): трава кілька см,
// колії й щебінь ~10 см. relief_scale > 1 — лише для огляду, у грі 1.
// Значення — GroundSurface.RELIEF_M.
uniform float relief_m[16];
uniform float relief_scale = 1.0;
// Лише для вимірів на скріншотах: 1 — клас-переможець пласким кольором, 2 — покриття дороги,
// 3 — камінь (rock_k). Колір — у EMISSION при чорному альбедо, тож світло його не міняє.
uniform int debug_view = 0;
// Паралакс лише біля камери (відстань у клітинках до фрагмента): на MIN zoom
// (камера далі ~26) гілка не виконується зовсім.
uniform float pom_fade_start = 12.0;
uniform float pom_fade_end = 20.0;
// Деталь (яскравість, нормаль) повна ближче 10 клітинок і зникає до 16.
uniform float detail_fade_start = 10.0;
uniform float detail_fade_end = 16.0;
// Сила модуляції яскравості деталлю навколо середнього (1 = на повну амплітуду текстури).
uniform float detail_gain = 0.8;
// Запікання (canvas_item без HDR 2D) не переводить текстури з `source_color` у лінійне світло, тож фото шарів
// там переводяться вручну; у просторовому шейдері Mobile це робить сама вибірка. gl_compatibility не переводить
// і в просторовому, тож повний шейдер там рахує з фото як є — і запікання теж (BAKE_RAW).
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
#define BAKE_RAW
#endif
#if defined(GROUND_BAKE) && !defined(BAKE_RAW)
vec4 srgb_in(vec4 c) {
	vec3 x = clamp(c.rgb, 0.0, 1.0);
	return vec4(mix(x / 12.92, pow((x + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), x)), c.a);
}
#define SRGB_IN(c) srgb_in(c)
#else
#define SRGB_IN(c) (c)
#endif
const int POM_STEPS = 8;
const float METRES_PER_TILE = 8.0;


#include "res://game/battle/shaders/surroundings.gdshaderinc"

#include "res://game/battle/shaders/terrain_noise.gdshaderinc"

// Зсув межі класів — три октави шуму, повернуті відносно осей сітки, у клітинках: велика
// (хвиля ~16 м, ±2–3 м), середня (у class_warp) і дрібна (хвиля 1–3 м). Довша велика хвиля
// лишає межу прямою на 2+ клітинки.
const mat2 ROT_A = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
const mat2 ROT_B = mat2(vec2(0.28, 0.96), vec2(-0.96, 0.28));
// fbm має std ~0.13: ×2.0 разом із середньою октавою дає std зсуву ~0.3 клітинки (~2.5 м,
// ціль 0.8–2.5 м); дрібна vnoise (std 0.21) ×0.32 — std ~0.54 м. Менші множники тримають
// межу біля лінії сітки (40 % довжини в ±0.1 клітинки) і прямою на 1.5–2 клітинки.
const float CLASS_LOBE = 2.0;
const float CLASS_BITE = 0.32;
// Смуга змішування класів в одиницях індикатора: схил згладженої білінійної на межі —
// 1.5 / клітинку, тож 0.05 дає перехід ~0.3 м.
const float CLASS_BAND = 0.05;
// Біля центру клітинки зсув межі слабшає до цієї частки: інакше одиночна клітинка (болото
// в 1 клітинку на River) показує свій вид лише на 22 % площі, а з 0.5 — ≥ 31 % на всіх картах
// (tests/game/test_ground_surface.gd). Вид міняє число руху, тож гравець мусить його бачити.
const float CLASS_CORE = 0.5;
// Межа двох покриттів класів (лука, болото, ліс, пагорб, берег, щебінь) — ~0.3 клітинки (~2.5 м),
// рвана висотною сумішшю: не обривається лінією, щебінь розсипається в траву. Ширша смуга дорожча
// (більше пікселів із двома шарами) майже без видимої різниці. Рілля — рукотворна — у класи не
// входить: її поле малюється окремо з прямим краєм (plough_map).
const float NATURAL_BAND = 0.45;
const int RUBBLE = 6;
// Рілля всередині поля відступає від краю клітинки на ~1.2 м — смуга трави (узбіччя
// поля), а прямий край лишається в межах 0.1–0.3 клітинки від межі клітинок.
const float PLOUGH_HEADLAND = 0.15;
// Калюжі в коліях: комірка вздовж колії, у ній щонайбільше одна калюжа 0.3–2.5 м, що не виходить
// за комірку. Імовірність 0.65 у дощ дає ~35 % довжини колії, проміжки з CV ~0.95; при MUD — ×0.7.
const float RUT_CELL_M = 2.6;
const float RUT_PUDDLE_P = 0.65;
// Стеля відбиття неба в калюжі — трохи нижче за воду річки (reflect_top 0.26 у water.gdshader):
// калюжа має ще й власне альбедо, тож не світліша за річку. Вікна болота — POOL_SKY_MAX нижче.
const float PUDDLE_SKY_MAX = 0.2;
// Множник яскравості асфальту й бруківки після стиснення рельєфу: сухий і мокрий.
const float PAVED_DRY_K = 0.75;
const float PAVED_WET_K = 0.45;
// Схил (tan), на якому калюжа вже не стоїть: 5° -> 7.5°. Схили пагорбів і берегів — сухі.
const float PUDDLE_SLOPE_LO = 0.087;
const float PUDDLE_SLOPE_HI = 0.13;
// Частка неба на краю вікна болота: вода оливково-бура, небо лише зверху; на 0.18–0.3 по всьому
// вікну воно ставало рівною сірою плитою.
const float POOL_SKY_MAX = 0.07;
// Середина вікна болота відбиває більше неба (~40 % сірого), край лишається оливковим.
const float POOL_SKY_CENTRE = 0.28;
// Калюжа на асфальті — у центрі до 0.5: на ~15–25 рівнів світліша за мокрий асфальт.
const float PAVED_PUDDLE_SKY = 0.5;
// Болото: оливково-бурий тон замість сірого скану (множник до яскравості, сума з вагами L ≈ 1).
const vec3 MARSH_TINT = vec3(1.26, 1.01, 0.6);
// Тон ґрунту ґрунтівки (множник до сірого). Кольорова корекція сцени знижує насиченість на
// ~2/3: на екрані тіло дороги має a* ~2, b* ~8 проти b* 3–5 у поля, тобто лишається бурим.
const vec3 SOIL_TINT = vec3(1.42, 1.0, 0.58);
// Множник тону каменю на схилах (шар HILL): медіана L* 36 -> ~31–32, як у поля поруч.
const float ROCK_GAIN = 0.62;
// Вага висоти фото каменя у виборі «камінь чи трава»: більша — різкіший поділ на окремі камені.
const float STONE_H = 3.0;

vec2 class_warp(vec2 p) {
	vec2 a = ROT_A * p * 0.5;
	vec2 lobe = vec2(fbm(a + 3.1), fbm(a + vec2(17.3, 5.9))) - 0.5;
	vec2 b = ROT_B * p * 4.0;
	vec2 bite = vec2(vnoise(b), vnoise(b + 9.7)) - 0.5;
	// Середня октава, хвиля ~6 м (std ~0.21 клітинки, 1.7 м): гне межу там, де велика октава
	// пласка; без неї межа на таких ділянках пряма на 1.5–2 клітинки.
	vec2 c = ROT_A * ROT_B * p * 1.4;
	vec2 mid = vec2(vnoise(c + 4.4), vnoise(c + 23.1)) - 0.5;
	return lobe * CLASS_LOBE + mid * 1.0 + bite * CLASS_BITE;
}

// Поле дороги в точці: білінійно вручну, бо u зберігається частинами (B, A) — так воно неперервне
// через перенос 64 м. x — d (м), y — v (м), z — u (м).
vec3 road_sample(vec2 p) {
	ivec2 sz = textureSize(road_field, 0);
	vec2 t = (p - map_origin + 0.5) * road_px - 0.5;
	vec2 i0 = floor(t);
	vec2 f = t - i0;
	ivec2 a = ivec2(i0);
	vec4 s00 = texelFetch(road_field, clamp(a, ivec2(0), sz - 1), 0);
	vec4 s10 = texelFetch(road_field, clamp(a + ivec2(1, 0), ivec2(0), sz - 1), 0);
	vec4 s01 = texelFetch(road_field, clamp(a + ivec2(0, 1), ivec2(0), sz - 1), 0);
	vec4 s11 = texelFetch(road_field, clamp(a + ivec2(1, 1), ivec2(0), sz - 1), 0);
	vec3 r00 = vec3(s00.xy, s00.w * 64.0 + s00.z * 16.0);
	vec3 r10 = vec3(s10.xy, s10.w * 64.0 + s10.z * 16.0);
	vec3 r01 = vec3(s01.xy, s01.w * 64.0 + s01.z * 16.0);
	vec3 r11 = vec3(s11.xy, s11.w * 64.0 + s11.z * 16.0);
	return mix(mix(r00, r10, f.x), mix(r01, r11, f.x), f.y);
}

// Відстань до нерівного краю дороги, м (мінус — на дорозі). Край у координатах дороги (u і бік): ґрунтівка
// ±0.3 м із виступами трави 0.3–0.8 м кожні 1–3 м, бруківка ±0.15 м, асфальт ±0.08 м. На розвилці (два u
// сходяться) — шум у світі. `rf` — road_sample(p), `rt` — тип дороги з гравієм, уже доданим до ґрунтівки.
float road_edge_distance(vec2 p, vec3 rf, vec4 rt) {
	float side = rf.y >= 0.0 ? 1.0 : 0.0;
#ifdef GP_B3
	// Варіант заміру: одна октава замість трьох (край зсувається — запечене з fbm з ним не збігається).
	float e_lo = (vnoise(vec2(rf.z * 0.35, side * 31.0 + 2.0)) - 0.5) * 2.0;
	float e_w = (vnoise(p * 2.2 + 5.0) - 0.5) * 2.0;
#else
	float e_lo = (fbm(vec2(rf.z * 0.35, side * 31.0 + 2.0)) - 0.5) * 2.0;
	float e_w = (fbm(p * 2.2 + 5.0) - 0.5) * 2.0;
#endif
	float e_bite = smoothstep(0.55, 0.85, vnoise(vec2(rf.z * 0.55, side * 53.0 + 7.0)));
	float amp = 0.08 * rt.r + 0.3 * rt.g + 0.15 * rt.b;
	return rf.x + mix(e_lo, e_w, rt.a) * amp + e_bite * (0.6 * rt.g + 0.12 * rt.b) * (1.0 - rt.a);
}

// Відстань до рваного краю асфальту в перепаді його ваги (м; мінус — на асфальті): вагу `rt.r` читаємо як
// метри до краю, `jag` — зубці, що є лише біля справжнього кінця асфальту (`end_k`).
float asphalt_edge(vec4 rt, float jag, float end_k) {
	return (0.5 - rt.r) * 1.8 + jag * 4.0 * rt.r * (1.0 - rt.r) * end_k;
}

// Вага асфальту після різання по краю `asph_se`, з уламками `bits`; решта ваг — пропорційно.
vec4 asphalt_cut(vec4 rt, float asph_se, float bits) {
	float apv = max(1.0 - smoothstep(-0.05, 0.05, asph_se), 0.85 * bits);
	rt.gb = rt.gb / max(1.0 - rt.r, 1e-4) * (1.0 - apv);
	rt.r = apv;
	return rt;
}

// Зовнішній край гравійного узбіччя асфальту, м від краю дороги (~0.1 м, хвилястий уздовж дороги).
float shoulder_edge(vec3 rf) {
	float side = rf.y >= 0.0 ? 1.0 : 0.0;
	return 0.105 - 0.04 * (vnoise(vec2(rf.z * 0.9, side * 11.0)) - 0.5);
}

// Зерно гравію узбіччя (множник яскравості) і його покриття (частка, з якою гравій лягає на ґрунт).
float shoulder_grain(vec2 p) {
#ifdef GP_B3
	return 0.7 + 0.6 * vnoise(p * 20.0);
#else
	return (0.7 + 0.6 * vnoise(p * 20.0)) * (0.85 + 0.3 * vnoise(p * 90.0));
#endif
}

float shoulder_cover(vec2 p) {
	return 0.85 + 0.15 * vnoise(p * 17.0);
}

// Колії ґрунтівки в координатах дороги — форма, від пікселя не залежна. `straight` — 1 поза розвилкою й
// глухим кінцем (колії йдуть крізь розвилку майже до її середини); `track` — відстань до середини колії, м
// (колія 1.5–1.8 м, |v| ≈ 0.83 м, хитання ±6 см); `rut_k` — темнота колії, ±30 % з періодом 3–8 м.
// Калюжі в коліях — у дощ і при ґрунті MUD, на кожній колії свої (хеш комірки й боку), тож не стають у ряд
// пунктиром; сухо без MUD — жодної. `pd` — відстань до краю калюжі (м), `pw` — її півширина 0.18–0.28 м
// (ширша за дно колії 0.3 м; кінці круглі, край нерівний), `present` — чи є калюжа в комірці. `low` —
// калюжа на всю ширину в низині, лише в дощ.
void rut_shape(vec3 rf, vec4 rt, out float straight, out float track, out float rut_k, out float pd, out float pw, out float present, out float low) {
	float av = abs(rf.y);
	float side = rf.y >= 0.0 ? 1.0 : 0.0;
	float u = rf.z;
	straight = 1.0 - smoothstep(0.6, 0.95, rt.a);
	float wob = 0.12 * (vnoise(vec2(u * 0.25, 3.0 + side)) - 0.5);
	track = abs(av - 0.83 - wob);
#ifdef GP_B3
	rut_k = mix(0.7, 1.3, smoothstep(0.25, 0.75, vnoise(vec2(u * 0.18, 1.0 + side))));
#else
	rut_k = mix(0.7, 1.3, smoothstep(0.25, 0.75, fbm(vec2(u * 0.18, 1.0 + side))));
#endif
	float wetr = clamp(weather_wetness, 0.0, 1.0);
	float rut_wet = max(wetr, mud_amount > 0.0 ? 0.7 : 0.0);
	float kc = floor(u / RUT_CELL_M);
	vec2 cid = vec2(kc, side * 7.0 + 3.0);
	float hl = mix(0.15, 1.25, hash12(cid + 23.0));
	float pc = (kc + 0.5) * RUT_CELL_M + (RUT_CELL_M * 0.5 - hl) * (hash12(cid + 11.0) * 2.0 - 1.0);
	pw = mix(0.18, 0.28, hash12(cid + 37.0));
	pd = length(vec2(max(abs(u - pc) - max(hl - pw, 0.0), 0.0), track)) - pw
			+ 0.08 * (vnoise(vec2(u * 6.0, side * 5.0 + 2.0)) - 0.5);
	present = step(hash12(cid), RUT_PUDDLE_P * rut_wet) * rt.g * straight;
	low = rt.g * wetr * smoothstep(0.7, 0.76, fbm(vec2(u * 0.12, rf.y * 0.15) + 21.0))
			* (1.0 - smoothstep(0.0, 0.3, rf.x + 0.3));
}

// Маски колії на кроці пікселя: `fwv` — його розмір поперек дороги, м (край розширюється на піксель, тож
// на далекому зумі колія не вироджується в однопіксельну чорну лінію), `px_mr` — розмір пікселя, м.
// Смуга колії 0.12–0.38 м між рівнями 90 % і 10 % (~0.4 м; 0.7 м читалось борозною). Калюжа вужча за ~3 px
// читається світлою рискою розмітки — гасне. Обідок ~0.3 м: мокрий темний ґрунт довкола води.
void rut_marks(float track, float straight, float pd, float pw, float present, float low, float fwv, float px_mr, out float rut, out float rut_pud, out float rut_rim) {
	rut = (1.0 - smoothstep(0.06 - fwv, 0.19 + fwv, track)) * straight;
	float wide_k = smoothstep(1.5, 3.0, 2.0 * pw / max(px_mr, 1e-4));
	rut_pud = present * wide_k * (1.0 - smoothstep(-0.05 - fwv, fwv, pd));
	rut_rim = present * (1.0 - smoothstep(0.0, 0.3 + fwv, pd)) * (1.0 - rut_pud);
	rut_pud = max(rut_pud, low);
}

// Півширина краю дороги, м. Край 10–90 %: асфальт ~0.18 м, ґрунтівка ~0.45 м (smoothstep: 0.61 повної
// ширини) — ґрунтівка плавно переходить у траву, без різкої межі.
float road_edge_soft(vec4 rt) {
	return mix(0.15, 0.37, rt.g);
}

// Гекс-тайлінг (Мікельсен / Хейц-Нейрі): три вершини трикутної сітки з барицентричними
// вагами; у кожної вершини свій випадковий зсув і поворот UV. Ґратку повтору ламає
// кожна комірка, а не лише повільний шум.
void hex_grid(vec2 uv, out vec2 id[3], out vec3 w) {
	vec2 sk = vec2(uv.x - 0.57735027 * uv.y, 1.15470054 * uv.y) * 3.4641016;
	vec2 base = floor(sk);
	vec3 t = vec3(fract(sk), 0.0);
	t.z = 1.0 - t.x - t.y;
	if (t.z > 0.0) {
		w = vec3(t.z, t.y, t.x);
		id[0] = base;
		id[1] = base + vec2(0.0, 1.0);
		id[2] = base + vec2(1.0, 0.0);
	} else {
		w = vec3(-t.z, 1.0 - t.y, 1.0 - t.x);
		id[0] = base + vec2(1.0, 1.0);
		id[1] = base + vec2(1.0, 0.0);
		id[2] = base + vec2(0.0, 1.0);
	}
}

// Цілочисельний хеш комірки (pcg2d) у [0, 1). Не hash12: на аргументах у сотні його float-проміжні
// сягають ~2·10⁴, і результат залежить від порядку й злиття операцій (FMA), тож різні варіанти
// конвеєра того самого шейдера дають різні зсуви гекса. Цілі операції точні на будь-якому GPU.
float cell_hash(vec2 cell, int salt) {
	uvec2 v = uvec2(ivec2(cell) + ivec2(salt * 7919, salt * 104729));
	v = v * 1664525u + 1013904223u;
	v.x += v.y * 1664525u;
	v.y += v.x * 1664525u;
	v ^= v >> 16u;
	v.x += v.y * 1664525u;
	v.y += v.x * 1664525u;
	v ^= v >> 16u;
	return float((v.x ^ v.y) >> 8u) * (1.0 / 16777216.0);
}

// forced >= 0 — поворот лише 0/180° від цього кута (борозни); інакше кут довільний: поворот,
// кратний 90°, клав би лінії текстури вздовж осей сітки.
void hex_rand(vec2 id, float salt, float forced, out vec2 off, out mat2 r) {
	int s = int(salt) * 4;
	off = vec2(cell_hash(id, s), cell_hash(id, s + 1)) * 8.0;
	float a = cell_hash(id, s + 2) * 6.2831853;
	if (forced >= 0.0) {
		a = forced + floor(a / 3.1415927) * 3.1415927;
	}
	r = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
}

// Камінці на схилі: фото пагорба з шару деталі (повтор repeat_m, ~2 м — камені 10–40 см на
// траві), гекс-тайлінг із поворотом. Колір, нахил нормалі (освітлений і тіньовий бік) і висота.
// Макро пагорба (скан узбережжя на 20 м) тут не годиться: його брили — 1–2.5 м плитами.
// full = false — лише висота (альфа альбедо): для другого відліку в бік сонця нормаль не потрібна, мінус 3 вибірки.
// Запечене світло-тінь схилу (множник альбедо 1 + результат): 10° схил міняє яскравість на ~15 рівнів.
// Світло-тінь — похідна висоти вздовж сонця, тобто спрямована: з повним підсиленням на дрібних пологих
// хвилях вона дає паралельні діагональні смуги через усю дошку (узгодженість орієнтації по вікнах 0.87).
// Тож повна сила — лише на схилах круче ~10–22° (пагорб, берег), на пологому полі — ×1.
// Біля води тінь схилу не темніша за 0.8: круті береги улоговини ставка мають лишатися в тоні трави довкола.
// bank_map.r — клітинка води й ~1 клітинка довкола; улоговина ширша, тож маску розширено ще на ~1.5
// клітинки чотирма відліками (0.8 від повної) — лише там, де розширена маска щось змінює: на схилі від
// сонця під сонцем (поправка освітлення, лише при hill_shade < 0) чи де тінь схилу глибша за -0.2.
// `bank_s` — сама маска води (bank_map.rg) у точці, `near_w` — розширена близькість води.
float hill_shade_term(vec2 p, float hill_shade, float slope_tan, out vec2 bank_s, out float near_w) {
	float shade_k = mix(1.0, 9.0, smoothstep(0.18, 0.4, slope_tan));
	vec2 bsz = vec2(textureSize(bank_map, 0));
	vec2 buv = (p - map_origin + 0.5) / bsz;
	bank_s = texture(bank_map, buv).rg;
	vec2 bo = 1.5 / bsz;
	near_w = bank_s.r;
	if ((dry_season && hill_shade < 0.0) || shade_k * hill_shade < -0.2) {
		near_w = max(near_w, 0.8 * max(max(texture(bank_map, buv + vec2(bo.x, 0.0)).r, texture(bank_map, buv - vec2(bo.x, 0.0)).r),
				max(texture(bank_map, buv + vec2(0.0, bo.y)).r, texture(bank_map, buv - vec2(0.0, bo.y)).r)));
	}
	return clamp(shade_k * hill_shade, mix(-0.4, -0.2, near_w), 0.55);
}

// Світло-тінь схилу здалеку слабшає на 40 %.
float shade_fade_at(float cam_dist) {
	return 1.0 - 0.4 * smoothstep(25.0, 45.0, cam_dist);
}

// Дзеркальність землі без шрамів. Колії й смуги коліс темніші й у відбитті: інакше постійний відблиск
// неба (F0 0.04 при альбедо ~0.06) вдвічі зменшує їхній ΔL* на екрані. Вікна болота під ясним небом
// віддзеркалювали б синє небо зонда; каламутна стояча вода — темна, тож її дзеркало слабшає з
// `water_murk` (на Річці 0, множник рівно 1). Мокрий асфальт поза калюжами — 0.4 дзеркала: зонд на
// шорсткості 0.5 освітлював його до сухого тону. `paved` — частка асфальту й бруківки (rt.r + rt.b).
float ground_specular(float bank_amt, float road_mul, float road_cov, float puddle, float wet, float paved, float pool, float rock) {
	return mix(0.5, 0.2, bank_amt) * mix(1.0, road_mul, road_cov) * (1.0 - puddle) * mix(1.0, 0.4, wet * road_cov * paved)
			* (1.0 - 0.8 * pool * clamp(water_murk, 0.0, 1.0)) * (1.0 - 0.8 * rock);
}

void stone_sample(vec2 p, vec2 dpx, vec2 dpy, bool full, out vec3 col, out vec2 nrm, out float hgt) {
	float dfl = float(HILL);
	// Фото в 1.6 раза більше за свій масштаб: камінці 15–60 см, на z6 — 5–15 px, щоб мали світлий і тіньовий бік.
	float tpr = 1.6 * repeat_m[HILL] / METRES_PER_TILE;
	vec2 uv = p / tpr;
	vec2 ddx = dpx / tpr;
	vec2 ddy = dpy / tpr;
	vec2 id[3];
	vec3 w;
	hex_grid(uv, id, w);
	float inv = inversesqrt(dot(w, w));
	vec4 dm = SRGB_IN(textureLod(albedo_array, vec3(0.5, 0.5, dfl), 14.0));
	vec4 acc = vec4(0.0);
	vec2 nacc = vec2(0.0);
	for (int i = 0; i < 3; i++) {
		vec2 o;
		mat2 r;
		hex_rand(id[i], dfl + 31.0, -1.0, o, r);
		vec3 c = vec3(r * uv + o, dfl);
		acc += w[i] * (SRGB_IN(textureGrad(albedo_array, c, r * ddx, r * ddy)) - dm);
		if (full) {
			nacc += w[i] * (r * (textureGrad(normal_array, c, r * ddx, r * ddy).rg * 2.0 - 1.0));
		}
	}
	vec4 s = dm + acc * inv;
	col = s.rgb;
	nrm = nacc * inv;
	hgt = s.a;
}

// Один шар: макро (гекс, 3 семпли, паралакс по висоті макро) + деталь біля камери.
// pom_w — зсув у світі на повну глибину (0 — паралаксу нема). Виходи: колір, нахил
// нормалі, висота (відносно середньої шару, 0.5 = середня) і каверна (1 = відкрито).
void sample_layer(int layer, vec2 p, vec2 dpx, vec2 dpy, vec2 pom_w, float dfade, out vec3 alb, out vec2 nxy, out float hgt, out float cav) {
	float fl = float(layer);
	float mt = macro_m[layer] / METRES_PER_TILE;
	vec2 muv = p / mt;
	vec2 mdx = dpx / mt;
	vec2 mdy = dpy / mt;
	vec2 id[3];
	vec3 w;
	hex_grid(muv, id, w);
	vec2 off[3];
	mat2 rot[3];
	float mlay[3];
	vec4 mmv[3];
	for (int i = 0; i < 3; i++) {
		hex_rand(id[i], fl, layer_aligned[layer] == 2 ? 0.0 : -1.0, off[i], rot[i]);
		// Варіант текстури шару — з хешу комірки; середнє кожного варіанта окреме,
		// бо контраст-зберігаюче змішування віднімає власне середнє семпла.
		float var_f = min(floor(cell_hash(id[i], int(fl) * 4 + 3) * float(macro_variants)), float(macro_variants - 1));
		mlay[i] = fl * float(macro_variants) + var_f;
		mmv[i] = SRGB_IN(textureLod(macro_array, vec3(0.5, 0.5, mlay[i]), 14.0));
	}
	vec4 mm = w.x * mmv[0] + w.y * mmv[1] + w.z * mmv[2];
	// Змішування зі збереженням контрасту: відхили від середнього, ділені на sqrt(sum w^2).
	float inv_n = inversesqrt(dot(w, w));
	float hit = 0.0;
	vec2 mshift = pom_w / mt;
	if (dot(pom_w, pom_w) > 0.0) {
		// Лінійний пошук променя вниз крізь висоту макро + одне лінійне уточнення.
		float prev_h = 1.0;
		float prev_t = 0.0;
		hit = 1.0;
		for (int s = 1; s <= POM_STEPS; s++) {
			float tt = float(s) / float(POM_STEPS);
			float dh = 0.0;
			for (int i = 0; i < 3; i++) {
				dh += w[i] * (textureGrad(macro_array, vec3(rot[i] * (muv + mshift * tt) + off[i], mlay[i]), rot[i] * mdx, rot[i] * mdy).a - mmv[i].a);
			}
			float hh = clamp(mm.a + dh * inv_n, 0.0, 1.0);
			if (hh >= 1.0 - tt) {
				// Обидві різниці <= 0 (промінь ще над поверхнею / вже під нею).
				float d0 = (1.0 - prev_t) - prev_h;
				float d1 = hh - (1.0 - tt);
				hit = mix(prev_t, tt, d0 / max(d0 + d1, 1e-4));
				break;
			}
			prev_h = hh;
			prev_t = tt;
		}
	}
	vec2 shift = pom_w * hit;
	vec2 sp = muv + shift / mt;
	vec4 acc = vec4(0.0);
	for (int i = 0; i < 3; i++) {
		acc += w[i] * (SRGB_IN(textureGrad(macro_array, vec3(rot[i] * sp + off[i], mlay[i]), rot[i] * mdx, rot[i] * mdy)) - mmv[i]);
	}
	vec4 m4 = clamp(mm + acc * inv_n, 0.0, 1.0);
	alb = m4.rgb * layer_gain(layer_base[layer]);
	float h = m4.a;
	nxy = vec2(0.0);

	// Деталь: тільки поки піксель досить великий для повтору й камера близько.
	int dl = layer_detail[layer];
	float dfl = float(dl);
	float tpr = repeat_m[dl] / METRES_PER_TILE;
	float px_m = max(length(dpx), length(dpy));
	float keep = smoothstep(6.0, 40.0, tpr / max(px_m, 1e-5)) * dfade;
	if (keep > 0.01) {
		vec4 dm = SRGB_IN(textureLod(albedo_array, vec3(0.5, 0.5, dfl), 14.0));
		vec2 duv = (p + shift) / tpr;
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
			dacc += dw[i] * (SRGB_IN(textureGrad(albedo_array, c, r * ddx, r * ddy)) - dm);
			// Нормаль повертаємо назад у простір меша (r, не transpose(r): бінормаль
			// PlaneMesh дивиться в −Z, а v росте в +Z).
			nacc += dw[i] * (r * (textureGrad(normal_array, c, r * ddx, r * ddy).rg * 2.0 - 1.0));
		}
		vec4 d4 = dm + dacc * dinv;
		float lm = max(dot(dm.rgb, vec3(0.299, 0.587, 0.114)), 0.05);
		float ld = dot(d4.rgb, vec3(0.299, 0.587, 0.114));
		alb *= clamp(1.0 + detail_gain * keep * (ld - lm) / lm, 0.3, 2.0);
		h += (d4.a - dm.a) * 0.35 * keep;
		nxy = nacc * dinv * keep;
	}
	if (layer_base[layer] == FOREST) {
		// Лісова підстилка: рівномірні темні цятки 15–25 см на пласкому бурому тоні дають
		// високочастотний шум. Темні відхили від середнього стиснуто на 65 %; плями моху й листя
		// 5–10 м; підстилка вкриває ~60 % площі (поріг fbm), між плямами трава, а пучки трави
		// 0.5–1 м проступають крізь неї.
		vec3 lw = vec3(0.299, 0.587, 0.114);
		float lm = max(dot(mm.rgb * layer_gain(FOREST), lw), 1e-3);
		float l = max(dot(alb, lw), 1e-4);
		// Темні проміжки між листям і хвоєю — і є фактура опаду, тож стиснення слабке (лишається
		// 70–75 % контрасту); сильніше розмазувало підстилку в рівну повсть.
		float keep_dark = dry_season ? 0.75 : 0.7;
		alb *= l < lm ? (lm - keep_dark * (lm - l)) / l : 1.0;
		if (dry_season) {
			// Сухий опад — бурий, не сажа: білі цятки (світлі відхили понад 1.5 середнього) стиснуто,
			// а вся підстилка світліша на ~30 % (~15 рівнів) і тепліша, як листя.
			float lh = max(dot(alb, lw), 1e-4);
			alb *= lh > 1.5 * lm ? (1.5 * lm + 0.25 * (lh - 1.5 * lm)) / lh : 1.0;
			alb *= 1.3 * vec3(1.08, 1.0, 0.84);
		}
		// Суха пора — сухий опад без зелених плям моху.
		float moss = dry_season ? 0.0 : smoothstep(0.5, 0.64, fbm(p * 1.1 + 61.0));
		float leaf = smoothstep(0.52, 0.66, fbm(p * 0.8 + 83.0)) * (1.0 - moss);
		alb = mix(alb, alb * vec3(0.82, 0.98, 0.7), moss * 0.7);
		// Суха пора: опад уже бурий у самій текстурі, рудий відтінок плям лише слабкий — інакше
		// підстилка розмазується іржею.
		alb = mix(alb, alb * vec3(1.18, 1.0, 0.78), leaf * (dry_season ? 0.15 : 0.6));
		// Трава між плямами підстилки — справжня текстура луки, а не її середній колір: рівна
		// пляма одного кольору 1–2.5 м на оливковому тлі читалась як камуфляж.
		float gmt = macro_m[FIELD] / METRES_PER_TILE;
		vec3 grass = SRGB_IN(textureGrad(macro_array, vec3(p / gmt, float(FIELD * macro_variants)), dpx / gmt, dpy / gmt)).rgb;
		grass *= clamp(dot(alb, lw) / lm, 0.6, 1.4);
		float floor_k = smoothstep(0.43, 0.5, fbm(p * 0.7 + 19.0));
		// Пучки трави крізь підстилку — лише в пізню осінь: у суху пору світло-зелені пучки на
		// бурому опаді читались як штамп круглих цяток.
		float clump = dry_season ? 0.0 : smoothstep(0.62, 0.76, vnoise(p * 12.0 + 3.0));
		alb = mix(alb, grass, max(1.0 - floor_k, clump * 0.8));
	}
	if (layer_base[layer] == MUD && dry_season) {
		// Сухий ґрунт двору світліший за щебінь і траву довкола, тож там, де його вага велика, лягав
		// блідими овалами: темніший і тепліший, у тон двору.
		alb *= 0.85 * vec3(1.02, 1.0, 0.94);
	}
	if (layer_base[layer] == MARSH) {
		// Купини 0.4–0.8 м: світліші солом'яні верхи й темні проміжки; плями очерету 2–4 м.
		vec3 lw = vec3(0.299, 0.587, 0.114);
		alb = vec3(dot(alb, lw)) * MARSH_TINT;
		float tus = smoothstep(0.35, 0.75, vnoise(p * 14.0 + 7.0));
		alb *= mix(0.78, 1.15, tus);
		alb = mix(alb, alb * vec3(1.12, 1.06, 0.78), tus * tus * 0.6);
		float reed = smoothstep(0.5, 0.65, fbm(p * 2.5 + 91.0));
		alb = mix(alb, alb * vec3(0.82, 0.95, 0.66), reed * 0.6);
	}
	// Висота відносно середньої шару: шари з різною середньою висотою змагаються чесно,
	// а каверна темнить лише те, що нижче середнього (інакше багно чорніє).
	float dev = h - mm.a;
	hgt = 0.5 + dev;
	// Повна каверна (cavity) темнить западини до ×0.55; у лісовій підстилці западини — цятки
	// 15–25 см, і така глибина дає дрібні контрастні темні плями, тож для лісу множник 0.1, а не
	// 0.45 (контраст цяток на екрані — ~вдвічі менший).
	cav = 1.0 - (layer_base[layer] == FOREST ? 0.1 : 0.45) * clamp(-dev * 2.5, 0.0, 1.0);
}

// Рельєф (TerrainHeight): R — висота землі у світі, G — маска води (для мокрого берега), B — кривизна.
// Висота вершини — відлік карти (вершини меша лежать у відліках, GroundLod); у пікселі висоту й маски
// (G, B, A) шейдер бере з карти білінійно, а нормаль — з карти похилу `gradient_map`.
uniform bool use_height = false;
// Меш землі (Surroundings.ground_mesh): вершина дрібної клітинки на ребрі з грубшою лягає на
// пряму грубого ребра — кінці в UV і UV2, позначка COLOR.a = 1. Без цього між клітинками різної
// густоти були б щілини.
uniform bool snap_edges = false;
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform float height_samples = 4.0;
// Рівень води (TerrainHeight.WATER_LEVEL) для мокрого берега.
uniform float water_level = -0.05;
// Карта похилу (TerrainHeight.gradient_image): R, G — (h(x - e) - h(x + e)) / 2e по X і по Z у відліках
// карти. Нормаль, похил і затінення схилу беруться з неї й з карти висот у кожному пікселі, а не
// з вершин: меш землі тримає лише висоту, густота його вершин вигляду рельєфу не міняє.
uniform sampler2D gradient_map : filter_linear, repeat_disable;
// Напрямок НА сонце (`WeatherRig.sun`): запечене світло-тінь рельєфу збігається з тінями юнітів.
global uniform vec3 sun_dir;

// Відлік карти висот у локальній точці вузла землі (центр вузла — центр карти).
vec2 height_uv(vec2 local) {
	vec2 hs = vec2(textureSize(height_map, 0));
	vec2 half_size = (hs - 1.0) / (2.0 * height_samples);
	return ((local + half_size) * height_samples + 0.5) / hs;
}

vec4 height_at(vec2 local) {
	return textureLod(height_map, height_uv(local), 0.0);
}

// Камінці схилу поверх альбедо `alb` і нормалі `nxy`; повертає частку каменю (rock_k). Вирішує висота фото
// на кроці пікселя, тож запікання їх не тримає (на кроці текселя висота усереднюється й поріг не
// перетинає): легкий шейдер кличе це в кадрі, а запікання — ні.
// `slope_amt` — частка крутого схилу (0–1).
float slope_stones(vec2 p, vec2 dpx, vec2 dpy, float slope_amt, inout vec3 alb, inout vec2 nxy) {
	float rock_k;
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
	return rock_k;
}
