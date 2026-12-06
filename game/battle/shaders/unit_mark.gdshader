shader_type spatial;
// Мітки цілей на ґрунті (BoardView.draw_marks): узор цілком з unit_mark.gdshaderinc, той самий, що
// малює крона лісу над міткою. Прозорі й без запису глибини, як лінії зон: корпус юніта, будинки й
// огорожі закривають мітку, як закрили б фарбу на землі.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

#include "res://game/battle/shaders/unit_mark.gdshaderinc"

// UV — точка ґрунту відносно центру клітинки мітки, UV2.x — номер форми.
varying vec2 ground;
varying flat int shape;

void vertex() {
	ground = UV;
	shape = int(UV2.x + 0.5);
}

void fragment() {
	vec4 m = unit_mark_over(unit_mark(ground, dFdx(ground), dFdy(ground), shape), vec3(1.0));
	// Колір вершини — sRGB, як записані сталі кольорів: Mobile світить у лінійному просторі й переводить, Compatibility
	// змішує в sRGB і бере як є.
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 c = COLOR.rgb;
#else
	vec3 c = mix(COLOR.rgb / 12.92, pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), COLOR.rgb));
#endif
	ALBEDO = c * m.r / max(m.a, 1e-4);
	ALPHA = m.a;
}
