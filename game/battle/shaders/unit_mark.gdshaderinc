// Мітки цілей під юнітом (BoardView.draw_marks) як чиста функція точки ґрунту. Три форми: кільце з чотирма
// рисками по осях сітки всередину (приціл і загроза гармати), квадрат зі сторонами вздовж осей (загроза дрона;
// на екрані — ромб) і хрест крізь центр уздовж осей (заборонена ціль дрона; на екрані — косий). Ту саму функцію
// рахує крона лісу над міткою, тож під кроною мітка та сама.
//
// p      — точка ґрунту відносно центру клітинки юніта, у тайлах (1 тайл = 1.0 світу);
// jx, jy — зсув точки ґрунту на один піксель екрана по x і по y (dFdx / dFdy, рахує викликач);
// shape  — UM_SQUARE, UM_RING чи UM_CROSS.
// Повертає покриття: x — кольорової лінії, y — темної підкладки під нею.
//
// Ширина задана на екрані, а не на ґрунті: тайл поперек екрана не скорочується ракурсом, тож лінія
// має ширину UM_LINE_W тайла, виміряну поперек, і на ближній і дальній дузі вона та сама, а не
// вужча на синус нахилу камери, як була б фарба на землі.

// Номер форми — BoardView.MARK_SQUARE, MARK_RING, MARK_CROSS (тест звіряє); він же порядок малювання.
const int UM_SQUARE = 0;
const int UM_RING = 1;
const int UM_CROSS = 2;

// Ті самі BoardView.MARK_RADIUS, MARK_LINE_W і MARK_HALO_W (тест звіряє).
const float UM_RADIUS = 0.44;
const float UM_LINE_W = 0.055;
// Підкладка ширша за лінію: на світлому ґрунті й на темному асфальті лінію тримає її темний край.
const float UM_HALO_W = 0.105;
const float UM_HALO_A = 0.55;
// Риски — від кільця до цієї частки радіуса: до корпусу в центрі вони не доходять.
const float UM_TICK_IN = 0.66;
// Квадрат описаний довкола кільця: усередині кільця його сховав би корпус, а більший виліз би на контур зони
// на краю клітинки. Сторона торкається кільця в корені риски, кут — далеко за кільцем.
const float UM_SQUARE_HALF = 0.44;
const float UM_CROSS_HALF = 0.30;
// Далі за цю відстань від центру по осі підкладка не йде: її ширина задана в пікселях, і углиб екрана на ґрунті
// вона довша, ніж збоку, — без межі на ближньому зумі вона лягала б на контур зони на краю клітинки.
const float UM_CELL_IN = 0.4925;

// Покриття пікселя для відстані до краю в пікселях (додатна — всередині).
float um_cov(float inside) {
	return clamp(inside + 0.5, 0.0, 1.0);
}

// Скільки тайлів ґрунту в одному пікселі екрана вздовж напряму n на ґрунті.
float um_px(vec2 n, vec2 jx, vec2 jy) {
	return max(length(vec2(dot(jx, n), dot(jy, n))), 1e-6);
}

// Відрізок уздовж осі: along — відстань від центру вздовж неї (від lo до hi), across — від осі. Кінці квадратні,
// на півширини лінії за межу.
float um_seg(float w, float along, float across, float lo, float hi, vec2 n_along, vec2 n_across, vec2 jx, vec2 jy) {
	return um_cov(w - across / um_px(n_across, jx, jy))
		* um_cov(w + (along - lo) / um_px(n_along, jx, jy))
		* um_cov(w + (hi - along) / um_px(n_along, jx, jy));
}

// Покриття форми лінією півширини w пікселів.
float um_shape(float w, vec2 p, int shape, vec2 jx, vec2 jy) {
	const vec2 X = vec2(1.0, 0.0);
	const vec2 Z = vec2(0.0, 1.0);
	vec2 a = abs(p);
	if (shape == UM_SQUARE) {
		return max(um_seg(w, a.y, abs(a.x - UM_SQUARE_HALF), -UM_SQUARE_HALF, UM_SQUARE_HALF, Z, X, jx, jy),
			um_seg(w, a.x, abs(a.y - UM_SQUARE_HALF), -UM_SQUARE_HALF, UM_SQUARE_HALF, X, Z, jx, jy));
	}
	if (shape == UM_CROSS) {
		return max(um_seg(w, a.x, a.y, -UM_CROSS_HALF, UM_CROSS_HALF, X, Z, jx, jy),
			um_seg(w, a.y, a.x, -UM_CROSS_HALF, UM_CROSS_HALF, Z, X, jx, jy));
	}
	float r = length(p);
	float ring = abs(r - UM_RADIUS) / um_px(p / max(r, 1e-6), jx, jy);
	return max(um_cov(w - ring), max(um_seg(w, a.x, a.y, UM_TICK_IN * UM_RADIUS, UM_RADIUS, X, Z, jx, jy),
		um_seg(w, a.y, a.x, UM_TICK_IN * UM_RADIUS, UM_RADIUS, Z, X, jx, jy)));
}

// Межа підкладки — квадрат клітинки на UM_CELL_IN від центру; згладжування — всередину, за межу ні пікселя.
float um_box(vec2 p, vec2 jx, vec2 jy) {
	const vec2 X = vec2(1.0, 0.0);
	const vec2 Z = vec2(0.0, 1.0);
	vec2 a = abs(p);
	return um_cov((UM_CELL_IN - a.x) / um_px(X, jx, jy) - 0.5) * um_cov((UM_CELL_IN - a.y) / um_px(Z, jx, jy) - 0.5);
}

// Півширини лінії й підкладки в пікселях.
vec2 um_widths(vec2 jx) {
	float tpp = max(length(jx), 1e-6);
	// Не тонша за півтора пікселя: на найдальшому зумі тонша лінія розсипається.
	float lw = max(UM_LINE_W * 0.5 / tpp, 0.75);
	float hw = lw + (UM_HALO_W - UM_LINE_W) * 0.5 / tpp;
	return vec2(lw, hw);
}

vec2 unit_mark(vec2 p, vec2 jx, vec2 jy, int shape) {
	vec2 w = um_widths(jx);
	float lw = w.x;
	float hw = w.y;
	return vec2(um_shape(lw, p, shape, jx, jy), um_shape(hw, p, shape, jx, jy) * um_box(p, jx, jy));
}

// Форма, залита до краю підкладки: кільце й квадрат — цілі з нутром, хрест — лише лінії. Тут кільце дальності
// поступається мітці: його лінія не перетинає мітку й не йде хордою під корпусом.
float unit_mark_fill(vec2 p, vec2 jx, vec2 jy, int shape) {
	const vec2 X = vec2(1.0, 0.0);
	const vec2 Z = vec2(0.0, 1.0);
	float hw = um_widths(jx).y;
	vec2 a = abs(p);
	float f;
	if (shape == UM_SQUARE) {
		f = min(um_cov(hw - (a.x - UM_SQUARE_HALF) / um_px(X, jx, jy)), um_cov(hw - (a.y - UM_SQUARE_HALF) / um_px(Z, jx, jy)));
	} else if (shape == UM_CROSS) {
		f = um_shape(hw, p, UM_CROSS, jx, jy);
	} else {
		float r = length(p);
		f = um_cov(hw - (r - UM_RADIUS) / um_px(p / max(r, 1e-6), jx, jy));
	}
	return f * um_box(p, jx, jy);
}

// Наскільки точку ґрунту w (у світі) займають мітки її клітинки: картка BoardView.mark_cells, три текселі на
// клітинку (x · 3 + форма), альфа > 0 — мітка цієї форми є. fill — форма, залита до краю підкладки
// (unit_mark_fill), інакше — сама лінія з підкладкою.
float um_cells(vec2 w, vec2 jx, vec2 jy, sampler2D cells, bool fill) {
	vec2 c = floor(w + 0.5);
	ivec2 t = ivec2(c);
	ivec2 s = textureSize(cells, 0);
	float cut = 0.0;
	if (t.x >= 0 && t.y >= 0 && t.x * 3 < s.x && t.y < s.y) {
		for (int k = 0; k < 3; k++) {
			if (texelFetch(cells, ivec2(t.x * 3 + k, t.y), 0).a > 0.0) {
				cut = max(cut, fill ? unit_mark_fill(w - c, jx, jy, k) : unit_mark(w - c, jx, jy, k).y);
			}
		}
	}
	return cut;
}

// Кільце дальності поступається мітці на всій її площі.
float unit_mark_cut(vec2 w, vec2 jx, vec2 jy, sampler2D cells) {
	return um_cells(w, jx, jy, cells, true);
}

// Розчинена рослина над міткою прозора лише на самій мітці, з підкладкою.
float unit_mark_cover(vec2 w, vec2 jx, vec2 jy, sampler2D cells) {
	return um_cells(w, jx, jy, cells, false);
}

// Лінія поверх підкладки: колір із домноженою альфою (rgb уже помножено на альфу).
vec4 unit_mark_over(vec2 m, vec3 color) {
	float a = m.x + UM_HALO_A * m.y * (1.0 - m.x);
	return vec4(color * m.x, a);
}
