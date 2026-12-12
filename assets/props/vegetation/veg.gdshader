shader_type spatial;
// Рослинність, звичайний вигляд: непрозора, край пучка — alpha-to-coverage. Режим
// alpha_to_coverage обов'язковий: сам ALPHA_ANTIALIASING_EDGE лише змінює альфу, і без режиму
// MSAA на край не впливає (перевірено знімком: однакові пікселі з MSAA і без).
// Розсіяне світло й тіні рушія вимкнено, як у кроні лісу: розсіяне світло рослина додає сама сталим
// кольором (foliage_ambient, VEG_CHEAP_LIGHT у тілі). Тінь на рослину не падає — будинки й юніти її не
// затінюють. З MSAA і в Compatibility VegetationLayer.set_cheap_light повертає світло рушія.
render_mode cull_disabled, depth_draw_opaque, skip_vertex_transform, alpha_to_coverage, ambient_light_disabled, shadows_disabled;
#define VEG_CHEAP_LIGHT
#include "res://assets/props/vegetation/veg_body.gdshaderinc"
