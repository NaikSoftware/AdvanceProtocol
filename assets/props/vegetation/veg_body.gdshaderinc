// Тіло шейдера рослинності (очерет, кущі, дерева біля води, у садибах і на луках).
// Те саме, що крона лісу (forest_crown.gdshader): пучки-картки розгортаються до камери, UV2
// несе зсув кута; UV2 = 0 — кора; alpha-to-coverage на краю пучка (потрібне MSAA).
// Додано нерухомі картки (UV2 = (1e-4, 0)): вертикальні снопи очерету й рогозу та картки, що
// лежать на землі в поваленому варіанті.
// Альфа кольору екземпляра — розчинення над юнітом: у veg.gdshader цілими пучками (як у
// лісі), у veg_fade.gdshader — справжньою прозорістю (VEG_FADE), без растру.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
#if defined(VEG_CHEAP_LIGHT)
// Розсіяне світло карти, сталий колір (WeatherRig), — як у кроні лісу.
global uniform vec3 foliage_ambient;
#endif
uniform float alpha_cutoff : hint_range(0.0, 1.0) = 0.5;
// Тон листя під світло карти (BattleLook.foliage_tint, ставить WeatherRig): похмуре
// синювате розсіяне світло робить буре фіолетовим, і цей множник його повертає.
global uniform vec3 foliage_tint;
// М'яке огортання світлом і просвічування: тіньовий бік пучка не чорніє, як у листя.
uniform float wrap = 0.65;
uniform float translucency = 0.1;
// Затінення множить колір (AO рендерер тут не застосовує). Два рівні:
// - пучок: світлий верх → темний низ у межах картки (~±8 L*), тож кожна грудка кругла;
// - крона: низ і край крони темніші на crown_depth, де крони перекриваються.
// Різниця між пучками навмисне мала: світлі грудки поверх темних читались камуфляжем.
uniform float lobe_depth = 0.35;
uniform float crown_depth = 0.25;
// Ширина краю alpha-to-coverage (у частках альфи).
uniform float a2c_edge = 0.3;
// Яскравість кори — R кольору вершини (0,45: стовбур у тіні крони, а розсіяне світло неба на
// нього падає повне — без цього кора світилася світліше за ґрунт).
// Темний обідок пучка: м'який край замість різкої вирізаної лінії наліпки.
uniform float rim = 0.15;
uniform float card_round = 0.7;
// Рампа зміщення mip дерев — ті самі числа, що в кроні лісу (forest_crown.gdshader).
uniform float near_bias = -0.5;
uniform float far_bias = 0.5;
uniform float bias_lo = 2.0;
uniform float bias_hi = 3.0;
// Частка кольору з ширшого mip зблизька в дерева (кущі й очерет — 0,15): дрібний малюнок листя дерева лугу рябів
// крапом поруч зі спокійнішим лісом.
uniform float coarse_near = 0.35;
uniform float card_up = 1.2;
// Нижня межа альфи над юнітом для дерев (ставить розстановка для пізньої пори, напр. 0,6): гола
// крона юніта не ховає, а без межі дерево зникало б зовсім. Кущі й очерет (G ≥ 0,5) — без межі.
uniform float fade_floor = 0.0;
#if defined(VEG_FADE)
// Розчинена крона прозора лише довкола показаних юнітів: точки — їхні клітинки на висоті середини
// фігури (світ). Відстань — у площині екрана, перерахована в одиниці світу на глибині юніта: від
// FADE_NEAR 35 % до FADE_FAR повна непрозорість, тож крона не зникає цілою, лишаючи голу галявину.
uniform vec4 fade_points[32];
uniform int fade_count = 0;
const float FADE_NEAR = 0.25;
const float FADE_FAR = 0.6;
// Мітки цілей (BoardView.mark_cells через VegetationLayer.set_mark_cells): мітка лежить на ґрунті й малюється
// раніше, тож розчинена рослина над нею прозора — інакше її майже непрозорий край сірить мітку. Що за
// рослиною, видно з глибини непрозорого кадру: земля чи дно — шукаємо мітку там, на висоті, на яку її
// кладе BoardView (max(ґрунт, вода) + mark_lift); корпус чи стіна — мітки за ними не видно, рослина лишається.
// Настил мосту теж «не земля»: рослина над міткою на ньому лишається непрозорою. Береги, ставки й луки тримають
// 2 клітинки від мосту (VegetationLayer.NO_BRIDGE), а рослини дворів такої перевірки не мають.
uniform bool marks_on = false;
uniform sampler2D mark_cells : source_color, filter_nearest, repeat_disable;
uniform sampler2D mark_depth : hint_depth_texture, filter_nearest;
// Висота лінії над ґрунтом — BoardView._CONTOUR_Y.
uniform float mark_lift = 0.04;
// Висоти ґрунту (TerrainHeight, як у крони: ForestLayer.wire_height); без них ґрунт — площина y = 0.
uniform bool use_height = false;
uniform sampler2D height_map : filter_linear, repeat_disable;
uniform float height_samples = 4.0;
uniform float height_origin = -0.5;
uniform float water_level = -0.15625;
// Поверхня за пікселем вища за ґрунт більше ніж на стільки — це вже не земля.
const float MARK_ON_GROUND = 0.05;
#if defined(VEG_OPAQUE_CUT)
// Клітинки з маски ForestLayer.unit_cells_texture (G — юніти без мін, будівлі, уламки): без MSAA глибина кадру містить і
// звичайне листя, тож корпус чи стіну від нього відрізняє лише те, що стоїть над такою клітинкою (як hull_at в кроні).
uniform bool units_on = false;
uniform sampler2D unit_cells : filter_nearest, repeat_disable;
const float HULL_REACH = 0.6;
bool hull_at(vec2 p) {
	ivec2 c = ivec2(floor(p + 0.5));
	ivec2 ts = textureSize(unit_cells, 0);
	ivec2 n = c + ivec2(p.x < float(c.x) ? -1 : 1, p.y < float(c.y) ? -1 : 1);
	for (int i = 0; i < 4; i++) {
		ivec2 q = ivec2((i & 1) == 0 ? c.x : n.x, (i & 2) == 0 ? c.y : n.y);
		if (q.x >= 0 && q.y >= 0 && q.x < ts.x && q.y < ts.y && texelFetch(unit_cells, q, 0).g > 0.5 && length(p - vec2(q)) < HULL_REACH) {
			return true;
		}
	}
	return false;
}
#endif
#include "res://game/battle/shaders/unit_mark.gdshaderinc"

float mark_ground(vec2 g) {
	if (!use_height) {
		return 0.0;
	}
	vec2 hs = vec2(textureSize(height_map, 0));
	return max(textureLod(height_map, ((g - height_origin) * height_samples + 0.5) / hs, 0.0).r, water_level);
}
#endif

varying float is_card;
// 1 — нерухома вертикальна картка (очерет, рогіз) або картка, що лежить (повалений кущ):
// UV2 = (1e-4, 0), як у ярусів ялини. Решта карток розгортається до камери.
varying float is_fixed;
// Наскільки нерухома картка дивиться на камеру: 0 — ребром.
varying float facing;
varying flat float card_half;
varying vec3 inst_tone;
varying flat float piece_hash;
varying flat float no_floor;

void vertex() {
	// Ідентифікатор пучка (картки чи гілки) записано в G кольору вершини під час збирання:
	// хеш позиції різнився б у кожного трикутника нерухомої картки й гілки (розчинення цілими пучками). Нижня половина G —
	// дерева (їх тримає fade_floor), верхня — решта. Правильно, поки RGB кольору екземпляра MultiMesh = 1
	// (тон екземпляра йде в custom data, альфа — розчинення): Godot множить колір екземпляра на
	// колір вершини ще до коду шейдера.
	piece_hash = fract(COLOR.g * 2.0);
	no_floor = step(0.5, COLOR.g);
	// Без custom data (поодинокий MeshInstance3D) INSTANCE_CUSTOM — нулі: тон 1.
	inst_tone = dot(INSTANCE_CUSTOM.rgb, INSTANCE_CUSTOM.rgb) > 0.0 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	vec3 v = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	is_card = dot(UV2, UV2) > 0.0 ? 1.0 : 0.0;
	is_fixed = (is_card > 0.5 && length(UV2) < 1e-3) ? 1.0 : 0.0;
	facing = abs(normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz).z);
	// Півдіагональ картки (усі 4 кути однаково далекі від центру) — для градієнта пучка.
	card_half = length(UV2);
	if (is_card > 0.5 && is_fixed < 0.5) {
		// Масштаб екземпляра по горизонталі: картка росте разом із кроною.
		float s = length(MODEL_MATRIX[0].xyz);
		v.xy += UV2 * s;
	}
	VERTEX = v;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 up_v = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	if (is_card > 0.5 && is_fixed < 0.5) {
		// Як у кроні лісу: нормалі карток у бібліотеці — лише ±Y з випадковим знаком, і картка з −Y лягала
		// темною поруч зі світлою сусідкою. Розгорнута картка бере нормаль угору, кути нахилені назовні.
		NORMAL = normalize((1.0 + card_up) * up_v + card_round * vec3(normalize(UV2), 0.0));
	} else if (is_card > 0.5) {
		// Нерухома картка (сніп очерету) — справжня площина: її нормаль лишається, лише нахилена вгору.
		NORMAL = normalize(NORMAL + card_round * vec3(normalize(UV2), 0.0));
		NORMAL = normalize(NORMAL + card_up * up_v);
	}
}

void fragment() {
	// Тінь напрямленого світла рендериться ортографічно, а камера гри — у перспективі.
	bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
	// На далеких mip-рівнях тонкі гілки усереднюються з прозорим тлом і тануть під порогом:
	// голе дерево здаля лишилось би самим стовбуром. Тож поріг знижується з рівнем mip, але лише
	// здаля (від mip 2,5): на ближньому зумі знижений поріг на розмитому mip роздував обрис
	// пучка в кілька гладких лопатей. І не в тіні: там гола крона зливалась у пляму.
	// Рівень mip із похідних UV: textureQueryLod немає в gl_compatibility (GLES3).
	// Анізотропний фільтр бере mip за меншою віссю сліду пікселя, а не за більшою, тож рівень тут —
	// так само, інакше пороги нижче спрацьовували б раніше. Межа анізотропії /16 (4:1 за осями) —
	// типове значення рушія (rendering/textures/default_filters/anisotropic_filtering_level = 2,
	// у project.godot не змінюється); зміниться налаштування — змінити й /16.
	vec2 texel = UV * vec2(textureSize(albedo_tex, 0));
	float ax = dot(dFdx(texel), dFdx(texel));
	float ay = dot(dFdy(texel), dFdy(texel));
	float lod = max(0.5 * log2(max(min(ax, ay), max(ax, ay) / 16.0)), 0.0);
	// Зміщення mip: зблизька −0,5 (ближні крони інакше розмиті), а в дерева (нижня половина G) — та сама рампа,
	// що в кроні лісу (near_bias → far_bias від bias_lo до bias_hi): дерево лугу чи двору здаля інакше
	// рябіло різкішим листям, ніж ліс поруч. Сніп очерету — без зміщення: його стебла на піксель-два, і різкіший
	// mip робить із них мерехтливі сходинки.
	float bias = mix(near_bias, far_bias, smoothstep(bias_lo, bias_hi, lod) * (1.0 - no_floor) * is_card);
	vec4 t = texture(albedo_tex, UV, mix(bias, 0.0, is_fixed));
	// Сніп — від mip 1,5: волоть і вістря стебел тонші за тексель уже на найближчому зумі, і з
	// повним порогом верх снопа зрізається рівною лінією.
	float cut = shadow_pass ? alpha_cutoff : alpha_cutoff * mix(1.0, 0.3, clamp((lod - mix(2.5, 1.5, is_fixed)) / 2.0, 0.0, 1.0));
	// Нерухома картка ребром до камери — смуга з розмитого стебла: вона тоншає й гасне.
	cut = mix(cut, min(cut + 0.45, 0.97), is_fixed * (1.0 - smoothstep(0.12, 0.4, facing)) * float(!shadow_pass));
	// Силует — з різкого рівня: обрис пучка — дрібне листя. Розмитіший mip для порогу
	// робив із пучка кілька великих лопатей — «листки» по метру на ближньому зумі.
#if defined(VEG_FADE) || defined(VEG_FADE_DEPTH)
	// Напівпрозора крона над юнітом: альфа екземпляра — справжня прозорість, без растру.
	// Тінь не залежить від альфи: рослина прозоріє над юнітом, але стоїть на місці, тож її тінь та
	// сама. Зникає тінь лише при розчиненні цілими пучками (veg.gdshader), коли рослину прибрано.
	float inst_a = max(COLOR.a, fade_floor * (1.0 - no_floor));
	if (t.a < cut || (!shadow_pass && inst_a < 0.001)) {
		discard;
	}
#else
	if ((shadow_pass && t.a < cut) || COLOR.a < (shadow_pass ? 0.5 : 0.001) || (!shadow_pass && piece_hash > COLOR.a)) {
		discard;
	}
#endif
	vec3 tint = mix(vec3(1.0), foliage_tint, is_card);
	// Здаля дрібний малюнок пучка (листки, світлі й темні гілочки) — це шум на кілька
	// пікселів: колір плавно йде до середнього з ширшої ділянки, і крона читається масою.
	vec3 coarse = textureLod(albedo_tex, UV, lod + 2.0).rgb;
	// Зблизька — трохи ширшого mip: світлі й темні листки всередині пучка спокійніші, але
	// дрібне листя лишається; більше — і пучок стає пласкою лопатевою плямою.
	vec3 rgb = mix(t.rgb, coarse, is_card * mix(mix(coarse_near, 0.15, no_floor), 0.85, smoothstep(2.0, 3.5, lod)));
	float crown = clamp((COLOR.r - 0.55) / 0.45, 0.0, 1.0);
	float lobe = clamp(0.5 + 0.5 * UV2.y / max(card_half * 0.7071, 1e-4), 0.0, 1.0);
	float occ = mix(1.0, mix(1.0 - lobe_depth, 1.0, lobe) * mix(1.0 - crown_depth, 1.0, crown), is_card);
	// Альфа сусіднього mip падає біля краю силуету пучка — там він і темніє. Здаля mip уже
	// усереднений скрізь, і обідок затемнив би всю крону, тож там він гасне.
	float edge = textureLod(albedo_tex, UV, lod + 1.0).a;
	float r = mix(1.0, mix(1.0 - rim, 1.0, smoothstep(0.35, 0.85, edge)), is_card * (1.0 - smoothstep(2.0, 3.0, lod)));
	// Затінення крони — у колір: AO рендерер тут не застосовує (розсіяне світло неба
	// від нього не змінюється), і без цього крона лишалась пласкою.
	ALBEDO = rgb * mix(vec3(COLOR.r), vec3(1.0), is_card) * inst_tone * tint * r * occ;
	ROUGHNESS = 1.0;
	SPECULAR = 0.15;
#if defined(VEG_CHEAP_LIGHT)
	EMISSION += ALBEDO * foliage_ambient;
#endif
	// Край пучка — alpha-to-coverage (MSAA): м'який перехід на 1–2 пікселі без растру й без
	// окремого прозорого проходу. Без MSAA це звичайний alpha-cut за тим самим порогом.
#if defined(VEG_FADE_DEPTH)
	// Перший прохід: лише глибина найближчого шару (колір прозорий); у тіньовому — повна тінь.
	ALPHA = shadow_pass ? 1.0 : 0.0;
#elif defined(VEG_FADE)
	// Кора гасне швидше за листя: гілля над юнітом інакше стирчить темними рисками.
	float near_a = max(COLOR.a, fade_floor * (1.0 - no_floor)) * mix(0.6, 1.0, is_card);
	vec2 frag = VERTEX.xy / max(-VERTEX.z, 0.001);
	float d = 1e6;
	for (int i = 0; i < fade_count; i++) {
		vec3 q = (VIEW_MATRIX * vec4(fade_points[i].xyz, 1.0)).xyz;
		d = min(d, length(frag - q.xy / max(-q.z, 0.001)) * -q.z);
	}
	// fade_count < 0: юнітів під кронами більше, ніж точок, — рослина гасне цілою (ForestLayer.set_fade_points)
	ALPHA = fade_count < 0 ? near_a : mix(near_a, 1.0, smoothstep(FADE_NEAR, FADE_FAR, d));
	if (marks_on) {
		float z = texture(mark_depth, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		z = z * 2.0 - 1.0;
#endif
		vec4 o = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
		vec3 behind = (INV_VIEW_MATRIX * vec4(o.xyz / o.w, 1.0)).xyz;
		float h = mark_ground(behind.xz);
		// Точка мітки — промінь камери до площини висотою h + mark_lift біля поверхні за пікселем. Похідні — поза
		// розгалуженням: усередині нерівномірної гілки вони не визначені.
		vec3 eye = CAMERA_POSITION_WORLD;
		vec2 g = mix(eye.xz, behind.xz, (eye.y - h - mark_lift) / max(eye.y - behind.y, 1e-4));
#if defined(VEG_OPAQUE_CUT)
		// Прозора рослина над міткою лишається лише там, де перед міткою стоїть корпус, стіна чи уламок; листя в глибині — не перешкода.
		ALPHA *= 1.0 - unit_mark_cover(g, dFdx(g), dFdy(g), mark_cells) * ((units_on && hull_at(behind.xz)) ? step(behind.y, h + MARK_ON_GROUND) : 1.0);
#else
		ALPHA *= 1.0 - unit_mark_cover(g, dFdx(g), dFdy(g), mark_cells) * step(behind.y, h + MARK_ON_GROUND);
#endif
	}
#elif defined(VEG_OPAQUE_CUT)
	// Без MSAA (VegetationLayer.set_cheap_light): край — відсікання за порогом, без alpha-to-coverage. Наприкінці
	// fragment(): ранній discard на Pixel ламає блок ліній, який бере похідні.
	if (t.a < cut) { discard; }
#else
	ALPHA = t.a; ALPHA_SCISSOR_THRESHOLD = cut; ALPHA_ANTIALIASING_EDGE = a2c_edge; ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));
#endif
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
