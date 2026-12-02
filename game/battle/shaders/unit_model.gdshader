// Модель юніта з GLB: одна сітка й один матеріал на тип, спільні для всіх власників, тож колір
// власника і пройдений шлях — instance uniform, а не окремий матеріал (один виклик малювання).
// COLOR: R — 0 (без кольору власника), G — траки, B — колеса, що крутяться; альфа коліс —
// половина швидкості обертання відносно опорних котків: менші ведуче й напрямне колеса крутяться
// швидше, інакше їхні зуби ковзали б відносно гусениці.
// UV2: на траках x — довжина по контуру гусениці в одиницях моделі, y — 0..1 поперек; на
// колесах — (y, z) осі цього колеса.
// CUSTOM0..2 (лише сітки бійців у ході, UnitSilhouettes._merge_arrays): чотири ключі одного циклу ходи
// (два кроки) — зсуви вершини в одиницях сітки, 4 × xyz поспіль: ключ 0 — CUSTOM0.xyz, 1 — CUSTOM0.w і
// CUSTOM1.xy, 2 — CUSTOM1.zw і CUSTOM2.x, 3 — CUSTOM2.yzw. CUSTOM3: x — зсув фази місця (частка циклу), y — його
// темп (множник циклу, щоб четверо не йшли стройовим кроком), zw — точка бійця на землі (x, z сітки), довкола якої
// `walk_turn` довертає його до справжнього кута вузла.
shader_type spatial;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.0;
// glTF кладе шорсткість і металевість в одну текстуру: канали задає імпортований матеріал.
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 roughness_channel = vec4(0.0, 1.0, 0.0, 0.0);
uniform vec4 metallic_channel = vec4(0.0, 0.0, 1.0, 0.0);
uniform float roughness = 1.0;
uniform float metallic = 0.0;
// Типові 0,5 власного шейдера світлішають модель проти імпортованого матеріалу: беремо його.
uniform float specular = 0.5;
uniform float wheel_radius = 0.06;
// Смуга траку в атласі: верхня 1/16 текстури на всю ширину, рівно один період малюнка — 0,25
// одиниці моделі (2 м гусениці). Трак бере текстуру звідти за UV2, а не за UV, тож малюнок
// біжить по контуру разом із пройденим шляхом.
const float TREAD_PERIOD = 0.25;
const float TREAD_STRIP = 0.0625;

instance uniform float travel = 0.0;
// Пройдені цикли ходи від початку руху: рахує UnitView (крок і прискорення повтору — там).
instance uniform float walk_cycle = 0.0;
// Амплітуда ходи: частка маршової швидкості. UnitView ставить її ненульовою лише на вузлі, чия сітка несе канали
// ходи; нуль (техніка, спокій) — гілка не виконується й CUSTOM не читається: сітка без цих каналів не мусить читати
// в них нулі на жодному рендері.
instance uniform float walk = 0.0;
// Решта кута вузла понад сходинку 45°, для якої зібрана сітка ходи (рад; UnitView._hold_slots). Нуль поза ходою.
instance uniform float walk_turn = 0.0;

void vertex() {
	if (COLOR.b > 0.5) {
		// Їдучи вперед (-Z), верх колеса йде вперед: поворот довкола X на -шлях/радіус.
		float a = -travel / wheel_radius * 2.0 * COLOR.a;
		mat2 r = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
		VERTEX.yz = UV2 + r * (VERTEX.yz - UV2);
		NORMAL.yz = r * NORMAL.yz;
		TANGENT.yz = r * TANGENT.yz;
		BINORMAL.yz = r * BINORMAL.yz;
	}
	if (walk > 0.0 || walk_turn != 0.0) {
		// Ключі по колу через Catmull-Rom: поза плавно перетікає й на стику циклу, без зламу швидкості ноги.
		vec3 k[4] = vec3[4](CUSTOM0.xyz, vec3(CUSTOM0.w, CUSTOM1.xy), vec3(CUSTOM1.zw, CUSTOM2.x), CUSTOM2.yzw);
		float u = fract(walk_cycle * CUSTOM3.y + CUSTOM3.x) * 4.0;
		int i = int(u) & 3;
		float t = fract(u);
		vec3 p0 = k[(i + 3) & 3];
		vec3 p1 = k[i];
		vec3 p2 = k[(i + 1) & 3];
		vec3 p3 = k[(i + 2) & 3];
		vec3 d = 0.5 * (2.0 * p1 + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t
				+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t * t * t);
		// shortcut: нормалі ніг лишаються з пози спокою; варто нести й ключі нормалей, якщо на зумі 6 ноги світитимуть не так.
		VERTEX += walk * d;
		// Поворот довкола Y, як Basis(Vector3.UP, кут): (x, z) → (x cos + z sin, −x sin + z cos). mat2 у GLSL
		// задається стовпцями: перший стовпець — (cos, −sin); транспонована матриця повернула б бійців у інший бік.
		float c = cos(walk_turn);
		float s = sin(walk_turn);
		mat2 turn = mat2(vec2(c, -s), vec2(s, c));
		VERTEX.xz = CUSTOM3.zw + turn * (VERTEX.xz - CUSTOM3.zw);
		NORMAL.xz = turn * NORMAL.xz;
		TANGENT.xz = turn * TANGENT.xz;
		BINORMAL.xz = turn * BINORMAL.xz;
	}
}

void fragment() {
	vec2 uv = UV;
	vec2 ddx = dFdx(UV);
	vec2 ddy = dFdy(UV);
	if (COLOR.g > 0.5) {
		// Похідні — від неперервної координати: fract() інакше дає шов mip-рівнів на стику періодів.
		vec2 t = vec2((UV2.x + travel) / TREAD_PERIOD, UV2.y * TREAD_STRIP);
		uv = vec2(fract(t.x), t.y);
		ddx = dFdx(t);
		ddy = dFdy(t);
	}
	vec3 col = (textureGrad(albedo_tex, uv, ddx, ddy) * albedo_color).rgb;
	ALBEDO = col;
	vec4 orm = textureGrad(orm_tex, uv, ddx, ddy);
	ROUGHNESS = roughness * dot(orm, roughness_channel);
	METALLIC = metallic * dot(orm, metallic_channel);
	// R атласу — запечене затінення: у швах і западинах небо не відбивається, тож шов лишається
	// темним, а не вкривається тим самим молочним полиском, що й панель довкола.
	SPECULAR = specular * orm.r;
	NORMAL_MAP = textureGrad(normal_tex, uv, ddx, ddy).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
}
