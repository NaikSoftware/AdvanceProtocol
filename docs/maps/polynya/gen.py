#!/usr/bin/env python3
"""Генератор макета «Polynya / Ополонка» (3 гравці, FROZEN).

Пише layout.txt поруч із собою. Перевірка — docs/maps/map_check.py.
Координати: x — схід, y — південь, рядок 0 — північ.
"""

import os

W, H = 40, 32
g = [["." for _ in range(W)] for _ in range(H)]
s = [["." for _ in range(W)] for _ in range(H)]  # surface


def put(x, y, ch):
    if 0 <= x < W and 0 <= y < H:
        g[y][x] = ch


def rect(x0, y0, x1, y1, ch):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            put(x, y, ch)


def hline(x0, x1, y, ch="="):
    for x in range(min(x0, x1), max(x0, x1) + 1):
        put(x, y, ch)


def vline(x, y0, y1, ch="="):
    for y in range(min(y0, y1), max(y0, y1) + 1):
        put(x, y, ch)


def path(points, ch="="):
    """Ламана з ортогональних відрізків через точки."""
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        if y0 == y1:
            hline(x0, x1, y0, ch)
        else:
            assert x0 == x1, "path segment must be orthogonal"
            vline(x0, y0, y1, ch)


def srect(x0, y0, x1, y1, ch):
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            s[y][x] = ch


# ------------------------------------------------------------ озеро (лід = MARSH)
# Рядок -> (x_min, x_max) криги. Неправильний овал, ширший за висоту,
# звужується на півдні до x 15–25.
LAKE = {
    14: (13, 27),
    15: (12, 28),
    16: (11, 29),
    17: (11, 29),
    18: (11, 29),
    19: (11, 29),
    20: (11, 29),
    21: (11, 29),
    22: (11, 28),
    23: (12, 27),
    24: (14, 26),
    25: (16, 24),
}
for y, (a, b) in LAKE.items():
    hline(a, b, y, "~")

# ------------------------------------------------------------ морена (seat 2)
rect(11, 9, 29, 12, "^")
# озеро підрізає південну підошву морени
for y, (a, b) in LAKE.items():
    if y <= 12:
        hline(a, b, y, "~")

# Промоїну x 18 прибрано (рецензія A2, B1): прямий жолуб над баржею давав
# машині seat 2 цілий раунд переваги біля баржі.
# затока під промоїною: лід підходить до підошви морени, тож від північного
# берега до північної ополонки два ряди криги (рецензія A1, A7)
hline(17, 23, 13, "~")

# ------------------------------------------------------------ острів із баржею
HULK_B = [(19, 19), (20, 19), (21, 19)]
HULK_R = [(19, 20), (21, 20)]
HULK_F = [(20, 20)]
for x, y in HULK_B:
    put(x, y, "B")
for x, y in HULK_R:
    put(x, y, "r")
for x, y in HULK_F:
    put(x, y, ".")

# ------------------------------------------------------------ ополонки (WATER, по 6)
HOLES = [
    (13, 19, 15, 20),   # захід, на лінії seat 0
    (25, 20, 26, 22),   # схід, на лінії seat 1
    (18, 15, 20, 16),   # північ, на лінії seat 2: перекриває жолоб x 18
]
for x0, y0, x1, y1 in HOLES:
    rect(x0, y0, x1, y1, "w")

# ------------------------------------------------------------ сосновий бір (seat 1)
rect(31, 11, 39, 19, "T")
# просіка x 36 завширшки 2 (дорога + поле x 37): одна міна її вже не закриває (рецензія A5)
vline(37, 11, 19, ".")
# пояс уздовж східного краю криги: колеса не виїдуть з льоду в тил бору
for y in range(13, 22):
    a, b = LAKE.get(y, (None, None))
    if b is None:
        continue
    rect(b + 1, y, 30, y, "T")
rect(28, 13, 30, 13, "T")

# ------------------------------------------------------------ торф'яне болото (graft Tripoint)
rect(31, 3, 34, 5, "~")

# ------------------------------------------------------------ лісосмуги західного коридору
vline(1, 10, 15, "T")
vline(8, 9, 14, "T")

# ------------------------------------------------------------ дороги
# південна берегова дорога 0–1 (асфальт)
hline(0, 39, 28)       # наскрізна: далі в зовнішнє кільце з обох боків
vline(4, 24, 28)
vline(35, 23, 28)
# західна берегова дорога: від seat 0 на північ, далі на схід до seat 2
vline(4, 7, 24)
hline(4, 20, 7)
vline(20, 4, 7)
# східна дорога: від seat 2 на схід і крізь просіку бору до seat 1
hline(20, 36, 7)
vline(36, 7, 23)
hline(35, 36, 23)
# друга просіка бору: від східної дороги на південь до галявини
vline(31, 7, 21)
hline(31, 35, 21)
# серпантини через морену (по одній розминці 2 завширшки посередині)
# Підніжжя зсунуто всередину (14, 13) і (25, 13), щоб гармата seat 0 з (8, 16) і seat 1
# з (31, 16) не накривала їх (рецензія A6: обидва були рівно на d² = 25).
path([(13, 7), (13, 9), (12, 9), (12, 11), (13, 11), (13, 12), (14, 12), (14, 13)])
put(13, 10, "=")              # розминка
path([(27, 7), (27, 9), (28, 9), (28, 11), (27, 11), (27, 12), (26, 12), (25, 12), (25, 13)])
put(27, 10, "=")              # розминка
# Соснова грива на гребені морени над баржею: колеса seat 2 не з'їдуть прямо на
# баржу по схилу, а мусять іти серпантинами (рецензія A2, B1). Танк гриву валить.
rect(18, 9, 22, 10, "T")
# вулиці рибальського села
hline(4, 10, 20)
vline(8, 18, 22)

# ------------------------------------------------------------ рибальське село (seat 0)
VILLAGE_B = [(9, 18), (10, 18), (9, 19), (10, 19),
             (6, 21), (7, 21), (6, 22),
             (9, 22), (10, 22)]
VILLAGE_R = [(7, 22), (10, 21), (9, 21)]
for x, y in VILLAGE_B:
    put(x, y, "B")
for x, y in VILLAGE_R:
    put(x, y, "r")

# ------------------------------------------------------------ спавни
SPAWNS = [
    # owner type x y facing. Підібрано spawn_search.py: числа map_check.py без WARN і
    # однаковий (з точністю до черги ходів) раунд прибуття до баржі за audit.py.
    (0, 0, 3, 22, 1), (0, 1, 5, 21, 1), (0, 2, 1, 25, 1),
    (0, 5, 5, 23, 1), (0, 9, 2, 26, 1), (0, 11, 4, 25, 1),
    (1, 0, 36, 22, 7), (1, 1, 35, 20, 7), (1, 2, 39, 26, 7),
    (1, 5, 34, 23, 7), (1, 9, 37, 25, 7), (1, 11, 35, 25, 7),
    (2, 0, 19, 3, 4), (2, 1, 20, 5, 4), (2, 2, 19, 7, 4),
    (2, 5, 18, 4, 4), (2, 9, 20, 8, 4), (2, 11, 19, 8, 4),
]

LANDMARKS = [
    # Середня клітинка баржі (B). Для техніки валідатор бере найближчу прохідну
    # сусідню — північний (20, 18) або південний (20, 20) бік, тож кожен міряє до
    # свого боку баржі (рецензія A2: поле (20, 20) ховало перевагу з півночі).
    ("barge", 20, 19),
]
# Точки окремих смуг (пара гравців). Пишуться лише в lanes.txt і міряються з
# --drop-owner третього гравця: для нього вони не спільні, і в основному макеті
# дали б хибний WARN.
LANE_MARKS = [
    ("south_mid", 20, 28),   # середина південної наскрізної дороги 0–1
    ("west_lane", 4, 10),    # середина західного коридору 0–2 (машини рівні)
    ("east_lane", 36, 9),    # верх просіки x 36–37 на смузі 1–2
    ("land0", 10, 20),       # виїзд seat 0 на лід: кінець сільської вулиці
    ("land1", 29, 22),       # виїзд seat 1 на лід: південний край бору
    ("land2", 20, 12),       # виїзд seat 2 на лід: підошва морени над затокою
    ("serp_w", 14, 13),      # підніжжя західного серпантину
    ("serp_e", 25, 13),      # підніжжя східного серпантину
]

# ------------------------------------------------------------ перевірки макета


def cells(ch):
    return [(x, y) for y in range(H) for x in range(W) if g[y][x] == ch]


def water_bodies():
    seen = set()
    out = []
    for c in cells("w"):
        if c in seen:
            continue
        stack, body = [c], []
        seen.add(c)
        while stack:
            x, y = stack.pop()
            body.append((x, y))
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                n = (x + dx, y + dy)
                if n not in seen and 0 <= n[0] < W and 0 <= n[1] < H and g[n[1]][n[0]] == "w":
                    seen.add(n)
                    stack.append(n)
        out.append(body)
    return out


for body in water_bodies():
    edge = any(x in (0, W - 1) or y in (0, H - 1) for x, y in body)
    assert len(body) <= 8 or edge, "enclosed water body > 8 cells: %s" % body[:3]
    for x, y in body:  # ополонка оточена кригою
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            n = g[y + dy][x + dx]
            assert n in "~w", "hole at %s touches %r" % ((x, y), n)

# острів недосяжний для гармати з берега: жодна суходільна клітинка поза островом
# не ближча за радіус 5 до клітинок острова
ISLET = set(HULK_B + HULK_R + HULK_F)
for y in range(H):
    for x in range(W):
        if g[y][x] in "~w" or (x, y) in ISLET:
            continue
        for ix, iy in ISLET:
            assert (x - ix) ** 2 + (y - iy) ** 2 > 25, "shore %s within gun range of islet" % ((x, y),)

assert len(cells("B")) < 70
for o, t, x, y, f in SPAWNS:
    assert g[y][x] in ".=", "spawn on %r at %s" % (g[y][x], (x, y))

# ------------------------------------------------------------ surface (косметика)
# ліс — сосновий; рілля — прямокутники >= 2x2 з лукою до криги/села й дорогою поруч
for y in range(H):
    for x in range(W):
        if g[y][x] == "T":
            s[y][x] = "1"
        elif g[y][x] == "=":
            s[y][x] = "1"  # ґрунтовка
for x in range(0, 40):
    s[28][x] = "0"       # асфальт: південна наскрізна дорога
for y in range(24, 29):
    s[y][4] = "0"
    s[y][35] = "0"
# рілля (FIELD -> 1) лише на рівному полі
PLOUGH = [
    (5, 29, 17, 30),     # за південною дорогою, захід; ряд 31 — лука
    (22, 29, 33, 30),    # за південною дорогою, схід
    (5, 1, 13, 4),       # північно-західні поля seat 2
    (24, 1, 29, 4),      # північно-східні поля seat 2
    (5, 9, 7, 15),       # між дорогою x 4 і лісосмугою x 8
    (2, 10, 3, 15),      # між лісосмугою x 1 і дорогою x 4
]
for x0, y0, x1, y1 in PLOUGH:
    for y in range(y0, y1 + 1):
        for x in range(x0, x1 + 1):
            assert g[y][x] == ".", "plough over %r at %s" % (g[y][x], (x, y))
            s[y][x] = "1"
for y in range(H):
    for x in range(W):
        if g[y][x] not in ".=T":
            s[y][x] = "."

# ------------------------------------------------------------ запис
here = os.path.dirname(os.path.abspath(__file__))
out = []
out.append("# Polynya / Ополонка: 3 гравці, FROZEN. Згенеровано gen.py — не правити вручну.")
out.append("name_key=map_polynya")
out.append("ground=FROZEN")
out.append("players=3")
out.append("tiles:")
out += ["".join(r) for r in g]
out.append("surface:")
out += ["".join(r) for r in s]
out.append("spawns:")
out.append("# owner type_id x y facing")
out += ["%d %d %d %d %d" % sp for sp in SPAWNS]
out.append("landmarks:")
out += ["%s %d %d" % lm for lm in LANDMARKS]
with open(os.path.join(here, "layout.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(out) + "\n")
lanes = out[:out.index("landmarks:") + 1] + ["%s %d %d" % lm for lm in LANE_MARKS]
lanes[0] = "# Polynya: копія layout.txt з точками смуг замість спільних орієнтирів (лише для map_check)."
with open(os.path.join(here, "lanes.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(lanes) + "\n")
# ------------------------------------------------------------ заміри поверх макета
# Обхід ополонок за брифом: від виїзду на лід до свого боку баржі кожна ополонка
# додає піхоті рівно 2 клітинки (20 AP), машині й танку — 20–45 AP.
import sys  # noqa: E402
sys.path.insert(0, here)
import audit  # noqa: E402

lm, lw, lh = audit.load(os.path.join(here, "layout.txt"))
for t, lo, hi in ((0, 20, 20), (1, 20, 20), (2, 20, 45), (5, 20, 35)):
    gg = audit.grid(lm, t)
    ice_c = gg[17][15]
    g2 = audit.grid(lm, t, patch={c: ice_c for c in cells("w")})
    for o, lp in audit.LANDINGS.items():
        fx, fy = audit.FACE[o]
        a = audit.mc.dijkstra(gg, lw, lh, lp)[fy][fx]
        b = audit.mc.dijkstra(g2, lw, lh, lp)[fy][fx]
        assert lo <= a - b <= hi, "hole detour type %d seat %d: %d" % (t, o, a - b)
# Одна міна в просіці x 31 не замикає seat 1 від коліс seat 2 (рецензія A5).
for t in (2, 9, 11):
    gg = audit.grid(lm, t)
    g2 = audit.grid(lm, t, block=[(31, 15)])
    s2, s1 = audit.mc.spawn_pos(lm, 2, t), audit.mc.spawn_pos(lm, 1, t)
    a = audit.mc.pace_to(audit.mc.dijkstra(gg, lw, lh, s2), lw, lh, s1, gg)
    b = audit.mc.pace_to(audit.mc.dijkstra(g2, lw, lh, s2), lw, lh, s1, g2)
    assert b <= a * 1.15, "one mine at x31 costs type %d %d -> %d" % (t, a, b)

print("buildings=%d marsh=%d water=%d forest=%d hill=%d" % (
    len(cells("B")), len(cells("~")), len(cells("w")), len(cells("T")), len(cells("^"))))
