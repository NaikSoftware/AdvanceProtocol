shader_type spatial;
// Крона, кущ або стовбур із бібліотеки лісу (forest_conifer.glb, forest_broadleaf_*.glb).
//
// Картки пучків розгортаються до камери у вершинному шейдері: усі чотири вершини картки
// лежать у її центрі, а UV2 несе зсув кута в одиницях гри. Так картку ніколи не видно
// ребром — у нерухомій картці з довільним поворотом екземпляра частина пучків стояла б до
// камери боком і читалась смугою. У проході тіні «камера» — світло, тож тінь пучка теж повна.
// Стовбури й гілки (UV2 = 0) лишаються звичайною геометрією.
//
// Альфа кольору екземпляра `MultiMesh` — розчинення над юнітом: 1 — ціла крона, 0 — немає
// ні крони, ні її тіні. Проміжне значення гасить цілі пучки за порогом із хешу їхнього
// центру: крона в перехідному кільці рідшає пучками. Піксельний растр (матриця Баєра чи
// градієнтний шум) на 1:1 читався діагональною сіткою, а напівпрозора крона — привидом.
// Фрагменти відкидаються, а не змішуються: без сортування прозорих.
// Тінь не раструється: крона з альфою екземпляра < 0,5 тіні не кидає, решта кидає повну.
// RGB кольору вершини — місце пучка в кроні: 0,55 низ і глибина … 1 верх (1 на корі).
// Тон екземпляра (розкид, осіннє забарвлення цілої крони) — у custom data `MultiMesh`, а не
// в кольорі: Godot множить колір екземпляра на колір вершини ще до коду шейдера, і тон
// змішався б із місцем пучка.
// alpha_to_coverage вмикає покриття MSAA: без нього ALPHA_ANTIALIASING_EDGE нічого не дає.
// Розсіяне світло і тіні рушія вимкнено: на Pixel 10 Pro XL (1094 МГц, River z12, без MSAA) ліс — 11,6 мс кадру
// при масштабі 50 %, з них разом ≈7 мс: ≈5 мс — вибірка тіні сонця, ≈2,5 мс — розсіяне світло. Розсіяне світло крона
// додає сама, одним сталим кольором (foliage_ambient). Тінь на крону не падає: ліс сам тіні в реальному
// часі не кидає (запечена тінь на землі), тож втрачаються лише тіні юнітів і будинків на кронах.
render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform, alpha_to_coverage, ambient_light_disabled, shadows_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.5;
// Тон листя під світло карти (BattleLook.foliage_tint, ставить WeatherRig): похмуре
// синювате розсіяне світло робить буре фіолетовим, і цей множник його повертає.
global uniform vec3 foliage_tint;
// Розсіяне світло карти: колір × сила оточення (WeatherRig). Рушій дає його на піксель з оточення й зонда,
// а там воно завжди однакове (AMBIENT_SOURCE_COLOR, той самий колір у зонді), тож крона бере його сталим.
global uniform vec3 foliage_ambient;
// М'яке огортання світлом і просвічування: тіньовий бік пучка не чорніє, як у листя.
uniform float wrap = 0.3;
uniform float translucency = 0.1;
// Затінення множить колір (AO рендерер тут не застосовує) — запечене замість розсіяного світла й затінення неба,
// яких у нас нема (River: рівне розсіяне світло, і без цього вся крона однаково сіра й пласка):
// - пучок: світлий верх → темний низ у межах картки на lobe_depth;
// - крона: від верху (COLOR.r = 1) до низу й нутра крони тон падає до crown_floor; нижче crown_lo — уже
//   глибока тінь, а верхня шапка ще й світліша на cap_gain;
// - небо: від sky_floor унизу крони до sky_top угорі, за висотою кута картки (нижче).
// Нормаль картки тут не бере участі: нормалі карток у бібліотеці лише ±Y, і член неба з неї робив сусідні картки
// світлими й темними навмання — крона читалась наліпками, а не об'ємом.
uniform float lobe_depth = 0.1;
uniform float crown_floor = 0.12;
uniform float crown_lo = 0.15;
uniform float cap_gain = 0.0;
// Шапка — від cap_lo до cap_hi відносної висоти пучка (COLOR.g картки: місце в кроні, поділене на найвище в цій формі,
// ForestLayer.with_cap_height), тож верх кожної форми світлішає однаково, хоч пучки дуба й берези лежать на різній висоті.
uniform float cap_lo = 0.85;
uniform float cap_hi = 1.0;
// Небо — від низу крони (sky_floor) до верху (sky_top) за висотою кута картки в кроні (COLOR.b,
// ForestLayer.with_cap_height): тон іде з місця у світі, а не з картки, тож сусідні картки на одній висоті
// однакові, і крона читається об'ємом — світлий верх, темний спід.
uniform float sky_floor = 0.6;
uniform float sky_top = 1.4;
// Різниця між картками (пучок × глибина крони) стиснута степенем: 1 — як є, менше — спокійніше. Стрибки тону
// між сусідніми картками давали крап усередині крон; об'єм крони тепер несе небо, а не картка.
uniform float card_contrast = 0.55;
// Яскравість картки стискається до медіани листя атласу (leaf_mid, лінійна; ставить ForestLayer.ATLAS_LEAF_MID):
// leaf_contrast 1 — малюнок як в атласі, менше — темні й світлі листки ближчі до середнього. Листки атласу
// різняться в п'ять разів, і на різкому mip крона рябіла крапом; розмитий mip гасив разом із крапом і сам малюнок.
// Відтінок пікселя лишається (множник, а не змішування з кольором).
uniform float leaf_mid = 0.08;
uniform float leaf_contrast = 0.65;
// Зблизька (z6, mip ≈ 1,6) малюнок листя — деталь, а не крап: стискання росте від leaf_lo до повного на leaf_hi (z12).
uniform float leaf_lo = 1.6;
uniform float leaf_hi = 2.2;
// Найменше затінення пучка: глибока тінь крони (crown_floor) разом із низом пучка й неба давала цілі крони
// майже чорними (River z6, гай біля мосту), темнішими за референс. Вища межа (0,3) світлить і темну
// підлогу між кронами River z12, яку референс тримає майже чорною.
uniform float shade_min = 0.2;
// Поріг альфи здаля (частка alpha_cutoff від mip 4,5): тонкі гілки голих крон не тануть, а нижчий поріг
// роздував пучки листяних крон у пласкі плями. Вищий (0,55) лишав крапчасту альфу на цілих кронах River z6.
uniform float cut_far = 0.4;
// Зміщення mip вибірки атласу: зблизька near_bias (ближні крони на мінімальному зумі інакше розмиті), від рівня mip
// bias_lo до bias_hi воно росте до far_bias. Рампа лише здаля (z12 — mip ≈ 2,2–2,8): z6 (mip ≈ 1,6) бере різкий рівень
// і тримає малюнок листя. Крап здаля гасить не розмиття, а стиснута яскравість листя (leaf_contrast) і спокійніша
// різниця карток (card_contrast): сильніше зміщення (+1 від mip 1,5) розмивало саме листя, і крона ставала пласкою.
uniform float near_bias = -0.5;
uniform float far_bias = 0.5;
uniform float bias_lo = 2.0;
uniform float bias_hi = 3.0;
// Гола крона (прапорець екземпляра) іде в рампу на стільки рівнів mip пізніше: мереживо гілок на z6 у рампі
// розпливалось у бурі грудки, а здаля (z20, mip ≈ 3,7) зміщення гасить і її крап.
uniform float bare_lod_shift = 1.0;
// Ширина краю alpha-to-coverage (у частках альфи).
uniform float a2c_edge = 0.3;
// Кора й стовбури темніші: стовбур стоїть у тіні крони, а розсіяне світло неба на нього
// падає повне — без цього стовбури світилися світліше за ґрунт.
uniform float bark_dark = 0.45;
uniform float card_round = 0.7;
uniform float card_up = 1.2;
// Контури зон і кільця дальності (BoardView) лежать на землі, і крона їх закрила б: тож крона
// малює ту саму лінію сама (ForestLayer.set_contour_edges, set_contour_rings). Типово вимкнено:
// розчинена крона й стенди лісу лінії не малюють.
// Картка ребер: у (2k, j) — ребро x = k − 0,5 у ряді j, у (2i + 1, k) — ребро z = k − 0,5 у стовпці i.
// Колір у sRGB, як у вершин стрічки: source_color переводить його так само, як рендерер — стрічку.
uniform bool contour_on = false;
uniform sampler2D contour_edges : source_color, filter_nearest, repeat_disable;
uniform float contour_half = 0.01;
uniform float contour_lift = 0.04;
// Кільця: xy — центр, z — радіус (тайли), w — множник смуги (BoardView._grad_gain). Колір — sRGB, source_color,
// як ring_color кільця на землі: кожен рендерер переводить його так само, і кольори збігаються.
uniform int ring_count = 0;
uniform vec4 rings[4];
uniform vec4 ring_colors[4] : source_color;
// Мітки цілей під юнітами (BoardView.mark_cells): клітинка дошки — три текселі в ряд (x · 3 + форма), колір sRGB,
// альфа 1 — мітка цієї форми є.
// Мітка лежить у межах своєї клітинки, тож точка землі бере одну клітинку — без списку й без стелі.
uniform bool marks_on = false;
uniform sampler2D mark_cells : source_color, filter_nearest, repeat_disable;
// Рельєф (`TerrainHeight.texture()`, як у UnitContacts): точка землі під пікселем уточнюється за
// висотою в ній самій. Площина на висоті стовбура на схилі зсувала лінію на кроні від лінії на
// землі на кілька пікселів.
uniform bool use_height = false;
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform float height_samples = 4.0;
uniform float height_origin = -0.5;
// Стрічка контуру й сітка кільця над річкою лежать на воді, а не на дні: земля під кроною — так само.
// shortcut: на мосту стрічка лежить на настилі, а тут — на воді; ліс біля мостів на картах не росте.
uniform float water_level = -0.15625;
// Маска шару накладок (BoardView.OVERLAY_LAYER): лінія — лише для камери, що бачить накладки.
// Зонд відбиттів знімає крони (шар 1), але не накладки: у його знімку лінії активного гравця
// лишились би для наступного.
uniform int overlay_layers = 0;
// Рамка всіх ліній на землі (xy — мінімум, zw — максимум, XZ світу; BoardView.line_rect): крона, чий
// промінь до землі її не перетинає, лінії не несе й землі під собою не шукає. Типово порожня.
uniform vec4 line_rect = vec4(1e30, 1e30, -1e30, -1e30);
// Клітинки показаних юнітів (ForestLayer.set_reveal_cells): лінію за юнітом ховає сам юніт, тож крона,
// чий промінь до землі проходить крізь юніта, лінії не малює — інакше пучки перед ним несли б її уривки.
uniform bool units_on = false;
uniform sampler2D unit_cells : filter_nearest, repeat_disable;
// Висота юніта, крізь яку промінь не проходить, і радіус його сліду в клітинці, тайли.
// shortcut: тіло юніта — циліндр 0,3 × 0,45 тайла, перевірений у трьох точках променя; висока техніка
// чи ствол, що виступає далі за 0,45, лінію не ріжуть — уточнити силуетом юніта (глибина чи маска
// з UnitView), коли лінія на них стане видно.
const float UNIT_TOP = 0.3;
const float UNIT_REACH = 0.45;

#include "res://game/battle/shaders/surroundings.gdshaderinc"
#include "res://game/battle/shaders/fire_ring.gdshaderinc"
#include "res://game/battle/shaders/unit_mark.gdshaderinc"

// Точка у світі після розгортання картки: для імли кільця (fog_bank), як у пропсів.
varying vec3 world_pos;
varying float is_card;
varying flat float card_half;
varying vec3 inst_tone;
varying flat float piece_hash;
// Зсув рампи зміщення mip для голої крони (bare_lod_shift або 0).
varying flat float lace;
// Висота землі під деревом: на ній шукаються лінії під кроною.
varying flat float base_y;
// Затінення пучка (пучок × крона × небо) — у вершинах, а не на піксель: усе це гладке в межах картки.
varying float shade;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// Тексель картки ребер; за її межами ребра немає.
vec4 edge_texel(ivec2 p, ivec2 ts) {
	return (p.x < 0 || p.y < 0 || p.x >= ts.x || p.y >= ts.y) ? vec4(0.0) : texelFetch(contour_edges, p, 0);
}

// Висота землі під лініями в точці g: та сама, на яку BoardView кладе стрічку й кільце.
float line_ground(vec2 g) {
	vec2 hs = vec2(textureSize(height_map, 0));
	return max(textureLod(height_map, ((g - height_origin) * height_samples + 0.5) / hs, 0.0).r, water_level);
}

// Чи стоїть у точці землі p показаний юніт (у межах його сліду в клітинці).
bool unit_at(vec2 p) {
	ivec2 c = ivec2(floor(p + 0.5));
	ivec2 ts = textureSize(unit_cells, 0);
	if (c.x < 0 || c.y < 0 || c.x >= ts.x || c.y >= ts.y) {
		return false;
	}
	return texelFetch(unit_cells, c, 0).r > 0.5 && length(p - vec2(c)) < UNIT_REACH;
}

// Точка землі, яку закриває точка крони p: перший перетин променя камери за p з поверхнею ліній
// (земля + lift) — кроками вниз від p до рівня води, далі січна. Не проста ітерація g = F(g): вона не
// збігається на схилі, крутішому за нахил камери (дальній бік пагорба), і розмазує лінію плямою.
vec2 line_hit(vec3 eye, vec3 p, float lift) {
	float k = 1.0 / max(eye.y - p.y, 1e-4);
	float ya = p.y;
	float fa = ya - line_ground(p.xz) - lift;
	float y_lo = water_level + lift;
	for (int i = 1; i <= 6 && fa > 0.0; i++) {
		float yb = mix(p.y, y_lo, float(i) / 6.0);
		float fb = yb - line_ground(mix(eye.xz, p.xz, (eye.y - yb) * k)) - lift;
		if (fb <= 0.0) {
			for (int j = 0; j < 2; j++) {
				float yc = mix(ya, yb, fa / max(fa - fb, 1e-6));
				float fc = yc - line_ground(mix(eye.xz, p.xz, (eye.y - yc) * k)) - lift;
				if (fc > 0.0) {
					ya = yc;
					fa = fc;
				} else {
					yb = yc;
					fb = fc;
				}
			}
			// fa > 0 ≥ fb, але денормалізоване fa на GPU обнуляється: ділення без захисту дало б NaN.
			return mix(eye.xz, p.xz, (eye.y - mix(ya, yb, fa / max(fa - fb, 1e-6))) * k);
		}
		ya = yb;
		fa = fb;
	}
	return mix(eye.xz, p.xz, (eye.y - ya) * k);
}

// З двох текселів одного ребра — той, де лінія є.
vec4 edge_pick(ivec2 a, ivec2 b, ivec2 ts) {
	vec4 ea = edge_texel(a, ts);
	return ea.a > 0.0 ? ea : edge_texel(b, ts);
}

void vertex() {
	// Чотири вершини картки лежать в одній точці, тож хеш однаковий для всього пучка.
	piece_hash = hash13(VERTEX * 97.0 + 0.5);
	base_y = MODEL_MATRIX[3].y;
	// Без custom data (поодинокий MeshInstance3D) INSTANCE_CUSTOM — нулі: тон 1.
	inst_tone = dot(INSTANCE_CUSTOM.rgb, INSTANCE_CUSTOM.rgb) > 0.0 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	lace = INSTANCE_CUSTOM.a * bare_lod_shift;
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	is_card = dot(UV2, UV2) > 0.0 ? 1.0 : 0.0;
	// Півдіагональ картки (усі 4 кути однаково далекі від центру) — для градієнта пучка.
	card_half = length(UV2);
	if (is_card > 0.5) {
		// Масштаб екземпляра по горизонталі: картка росте разом із кроною.
		float s = length(MODEL_MATRIX[0].xyz);
		v.xy += UV2 * s;
	}
	VERTEX = v;
	world_pos = (INV_VIEW_MATRIX * vec4(v, 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 up_v = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	if (is_card > 0.5) {
		// Нормалі карток у бібліотеці — лише ±Y, і знак випадковий: картка з −Y лягала темною поруч зі світлою
		// сусідкою. Тож картка бере нормаль угору, а не свою: уся крона світиться як один купол згори, низ темнить
		// тінь крони. Кути нахилені назовні: світло котиться по пучку, як по кулі.
		NORMAL = normalize((1.0 + card_up) * up_v + card_round * vec3(normalize(UV2), 0.0));
	}
	// Затінення множить колір (AO рендерер тут не застосовує, розсіяне світло неба від нього не змінюється).
	// Крона й небо сталі в межах картки. Градієнт пучка лінійний по UV2.y лише на картці, повернутій
	// рівно: на повернутій картці лінійна інтерполяція між чотирма вершинами йде вздовж її діагоналі, і
	// світлий верх пучка лягає трохи навскіс. Це наближення, прийняте заради одного множення на фрагмент:
	// глибина пучка мала (lobe_depth), і перехід лишається плавним.
	float crown = clamp((COLOR.r - 0.55) / 0.45, 0.0, 1.0);
	float lobe = clamp(0.5 + 0.5 * UV2.y / max(card_half * 0.7071, 1e-4), 0.0, 1.0);
	float occ_c = mix(crown_floor, 1.0, smoothstep(crown_lo, 1.0, crown)) * (1.0 + cap_gain * smoothstep(cap_lo, cap_hi, COLOR.g));
	float card_k = pow(mix(1.0 - lobe_depth, 1.0, lobe) * occ_c, card_contrast);
	shade = is_card > 0.5 ? max(card_k * mix(sky_floor, sky_top, clamp(COLOR.b, 0.0, 1.0)), shade_min) : bark_dark;
}

void fragment() {
	// Рівень mip із похідних UV (textureQueryLod немає в gl_compatibility, GLES3) — до вибірки: від нього залежать і
	// зміщення mip, і поріг альфи.
	vec2 texel = UV * vec2(textureSize(albedo_tex, 0));
	float lod = max(0.5 * log2(max(dot(dFdx(texel), dFdx(texel)), dot(dFdy(texel), dFdy(texel)))), 0.0);
	vec4 t = texture(albedo_tex, UV, mix(near_bias, far_bias, smoothstep(bias_lo, bias_hi, lod - lace)));
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// Compatibility не переводить source_color-вибірку в лінійний простір (виміряно: стискання до лінійної медіани
	// темнило листя на ~25 % проти Mobile), тож і ціль — медіана в тому ж просторі: sRGB-кодування leaf_mid.
	float leaf_mid_tex = leaf_mid <= 0.0031308 ? 12.92 * leaf_mid : 1.055 * pow(leaf_mid, 1.0 / 2.4) - 0.055;
#else
	float leaf_mid_tex = leaf_mid;
#endif
	t.rgb *= mix(1.0, mix(1.0, leaf_mid_tex / max(dot(t.rgb, vec3(0.2126, 0.7152, 0.0722)), 1e-3), (1.0 - leaf_contrast) * smoothstep(leaf_lo, leaf_hi, lod)), is_card);
	// Тінь напрямленого світла рендериться ортографічно, а камера гри — у перспективі.
	bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
	// На далеких mip-рівнях тонкі гілки усереднюються з прозорим тлом і тануть під порогом:
	// голе дерево здаля лишилось би самим стовбуром. Тож поріг знижується з рівнем mip, але лише
	// здаля (від mip 2,5): на ближньому зумі знижений поріг на розмитому mip роздував обрис
	// пучка в кілька гладких лопатей. І не в тіні: там гола крона зливалась у пляму.
	float cut = shadow_pass ? alpha_cutoff : alpha_cutoff * mix(1.0, cut_far, clamp((lod - 2.5) / 2.0, 0.0, 1.0));
	// Силует — з тієї самої вибірки, що й колір: зблизька (near_bias) обрис пучка — дрібне листя, розмитіший mip
	// там робив із пучка кілька великих лопатей — «листки» по метру. Здаля far_bias згладжує й обрис.
	if ((shadow_pass && t.a < cut) || COLOR.a < (shadow_pass ? 0.5 : 0.001) || (!shadow_pass && piece_hash > COLOR.a)) {
		discard;
	}
	vec3 tint = mix(vec3(1.0), foliage_tint, is_card);
	// Одна вибірка текстури на фрагмент: ліс — найдорожчий за фрагментами шар кадру на телефоні. Колір із
	// ширшого mip (здаля) і темний обідок пучка з сусіднього mip коштували ще дві; з тінню крони у вершинах
	// кадр без них майже той самий, а дрібний малюнок пучка читається листям, а не шумом.
	ALBEDO = t.rgb * mix(COLOR.rgb, vec3(1.0), is_card) * inst_tone * tint * shade;
	ROUGHNESS = 1.0;
	SPECULAR = 0.15;
	// Імла кільця, як у землі й будинків: крона за краєм дошки тоне в ній, а не висить над нею.
	FOG = vec4(0.0);
	if (surround) {
		vec4 haze = fog_bank(world_pos, CAMERA_POSITION_WORLD, normalize(-INV_VIEW_MATRIX[2].xz));
		ALBEDO = surround_grade(ALBEDO, haze.a);
		FOG = surround_fog(haze, 0.0);
	}
	// Промінь камери крізь піксель до площини лінії (земля під деревом) — точка землі, яку піксель
	// закриває; лінія там — і тут той самий колір і ширина, неосвітлені, як стрічка на землі.
	// Крона, що рідшає над показаним юнітом (альфа екземпляра < 1), ліній не малює: промінь крізь її пучки до
	// землі йде через юніта, і лінія лягла б уривками перед ним. Розчинена (ForestLayer) малює тільки мітки.
	if (!shadow_pass && COLOR.a > 0.999 && (contour_on || ring_count > 0 || marks_on) && (CAMERA_VISIBLE_LAYERS & uint(overlay_layers)) != 0u) {
		vec3 eye = CAMERA_POSITION_WORLD;
		float k_ray = 1.0 / max(eye.y - world_pos.y, 1e-4);
		float gy = max(base_y, water_level);
		vec2 g = mix(eye.xz, world_pos.xz, (eye.y - gy - contour_lift) * k_ray);
		// Слід пікселя на землі — з перетину променя з площиною під деревом: він залежить лише від
		// променя, тож гладкий по всій картці. Похідні уточненої точки на кроні стрибають і розширили б
		// лінію на кілька її ширин.
		vec2 gw = max(fwidth(g), vec2(1e-5));
		float px = max(0.7071 * length(vec2(length(dFdx(g)), length(dFdy(g)))), 1e-4);
		vec2 jx = dFdx(g);
		vec2 jy = dFdy(g);
		// Відрізок променя від точки крони до рівня води: лише на ньому може лежати земля під пікселем.
		// Не зачепив рамки ліній — лінії тут немає, і крок променем не потрібен.
		vec2 g_lo = mix(eye.xz, world_pos.xz, (eye.y - water_level - contour_lift) * k_ray);
		vec2 seg_lo = min(world_pos.xz, g_lo);
		vec2 seg_hi = max(world_pos.xz, g_lo);
		if (all(lessThanEqual(seg_lo, line_rect.zw)) && all(greaterThanEqual(seg_hi, line_rect.xy))) {
			// Чи ця точка крони над стрічкою: тоді промінь до стрічки йде крізь неї, і лінію малює вона.
			// Колода нижче за стрічку лінію не малює — стрічка лягає поверх неї й так. Висота — під самою
			// точкою, а не в g: біля висоти стрічки g ще не збігся, і колода малювала б лінію вдруге.
			float here = base_y;
			if (use_height) {
				here = line_ground(world_pos.xz);
				g = line_hit(eye, world_pos, contour_lift);
			}
			float above = step(here + contour_lift, world_pos.y);
			// Мітка лежить під самим юнітом, у межах UNIT_REACH від його клітинки, тож точка землі g для неї
			// не доказ, що юніт її закриває: закриває лише відрізок променя вище за ґрунт (дальня дуга за корпусом).
			float above_mark = above;
			if (units_on && above > 0.0) {
				// Останній відрізок променя, нижчий за юніта: від висоти його верху (чи від самої точки крони,
				// коли вона нижча) до землі. Юніт на ньому — і лінії тут не видно.
				float gyh = use_height ? line_ground(g) : max(base_y, water_level);
				vec2 top = world_pos.y > gyh + UNIT_TOP ? mix(eye.xz, world_pos.xz, (eye.y - gyh - UNIT_TOP) * k_ray) : world_pos.xz;
				bool over = unit_at(mix(g, top, 0.5)) || unit_at(top);
				if (over || unit_at(g)) {
					above = 0.0;
				}
				if (over) {
					above_mark = 0.0;
				}
			}
			// Колір із домноженою альфою: кільце під лінією зон, як на землі.
			vec3 pre = vec3(0.0);
			float cov = 0.0;
			// У межах мітки кільця нема, як і на землі (fire_ring.gdshader).
			float mark_cut = marks_on && ring_count > 0 ? unit_mark_cut(g, jx, jy, mark_cells) : 0.0;
			// Кільце не обрізане краєм дошки: на землі воно йде й за край, і розрив на кронах кільця читався б помилкою.
			for (int i = 0; i < ring_count && i < 4; i++) {
				float a = ring_colors[i].a * fire_ring(g - rings[i].xy, rings[i].z, rings[i].w, px) * (1.0 - mark_cut);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
				// Compatibility: на кроні смуга домішується в шейдері (ALBEDO + EMISSION), і на екрані
				// виходить ≈ 1,15·(a − 0,08) — слабка смуга там зникала, на землі ж її змішує кадр. Виміряно
				// на Crossroads z12 (крона проти ґрунту на тій самій відстані від лінії); 0 і суцільна
				// лінія — без змін.
				// shortcut: коефіцієнти підібрано вимірами на одній мапі, біле кільце на кронах лишається
				// слабшим за ґрунт; переробити, якщо зміниться FR_GRAD_A чи змішування в Compatibility.
				a = a > 0.002 && a < 0.999 ? min(a * 0.87 + 0.08, 1.0) : a;
#endif
				pre = mix(pre, ring_colors[i].rgb, a);
				cov = a + cov * (1.0 - a);
			}
			if (contour_on) {
				ivec2 ts = textureSize(contour_edges, 0);
				// Ряд (стовпець) береться з обох боків на півширини: лінія заходить за кут, як і стрічка.
				int k = int(floor(g.x + 1.0));
				vec4 ev = edge_pick(ivec2(2 * k, int(floor(g.y + 0.5 - contour_half))), ivec2(2 * k, int(floor(g.y + 0.5 + contour_half))), ts);
				float av = ev.a * clamp((contour_half - abs(g.x - float(k) + 0.5)) / gw.x + 0.5, 0.0, 1.0);
				int m = int(floor(g.y + 1.0));
				vec4 eh = edge_pick(ivec2(2 * int(floor(g.x + 0.5 - contour_half)) + 1, m), ivec2(2 * int(floor(g.x + 0.5 + contour_half)) + 1, m), ts);
				float ah = eh.a * clamp((contour_half - abs(g.y - float(m) + 0.5)) / gw.y + 0.5, 0.0, 1.0);
				vec4 e = av >= ah ? vec4(ev.rgb, av) : vec4(eh.rgb, ah);
				pre = mix(pre, e.rgb, e.a);
				cov = e.a + cov * (1.0 - e.a);
			}
			pre *= above;
			cov *= above;
			// Мітка цілі — поверх контурів і кілець, як на землі (BoardView.MARK_SORT_OFFSET).
			if (marks_on) {
				vec2 mc = floor(g + 0.5);
				ivec2 mt = ivec2(mc);
				ivec2 ms = textureSize(mark_cells, 0);
				if (mt.x >= 0 && mt.y >= 0 && mt.x * 3 < ms.x && mt.y < ms.y) {
					// Форми в порядку малювання на ґрунті: квадрат, кільце над ним, хрест.
					for (int k = 0; k < 3; k++) {
						vec4 mk = texelFetch(mark_cells, ivec2(mt.x * 3 + k, mt.y), 0);
						if (mk.a > 0.0) {
							vec4 m = unit_mark_over(unit_mark(g - mc, jx, jy, k), mk.rgb) * mk.a * above_mark;
							pre = pre * (1.0 - m.a) + m.rgb;
							cov = m.a + cov * (1.0 - m.a);
						}
					}
				}
			}
			ALBEDO *= 1.0 - cov;
			SPECULAR *= 1.0 - cov;
			EMISSION = pre;
			// Лінія за краєм дошки не тоне в імлі кільця: на землі її теж ніщо не туманить.
			FOG.a *= 1.0 - cov;
		}
	}
	// Розсіяне світло — після ліній: вони гасять ALBEDO (там, де лінія, крона не світиться) і самі лягають у EMISSION.
	EMISSION += ALBEDO * foliage_ambient;
	// Край пучка — alpha-to-coverage (MSAA): м'який перехід на 1–2 пікселі без растру й без
	// окремого прозорого проходу. Без MSAA це звичайний alpha-cut за тим самим порогом.
	ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float w = wrap * is_card;
	float d = max((ndl + w) / (1.0 + w), 0.0) + is_card * translucency * max(-ndl, 0.0);
	// Тінь сусідніх пучків на картці — лише на чверть: у справжній кроні світло проходить
	// крізь листя, а повна тінь із різким краєм малює на кроні двоколірний камуфляж.
	float att = mix(ATTENUATION, mix(0.85, 1.0, ATTENUATION), is_card);
	DIFFUSE_LIGHT += d * att * LIGHT_COLOR / PI;
}
