#!/usr/bin/env python3
"""Додаткові заміри для Polynya поверх docs/maps/map_check.py.

Валідатор міряє дробовий темп до однієї клітинки й лише типи 0/2/5. Тут:
- раунд прибуття з урахуванням того, що AP не переходить між ходами, і залишок AP;
- баржа: кожна клітинка B, сусідство (знаходить сховане відділення), постріл у радіусі;
- тип 1 (штурмове відділення з дронами);
- обхід ополонок, перекриті вузькі місця, виїзд на лід, гармата на льоду.

Використання: python3 audit.py [layout.txt]
"""

import heapq
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import map_check as mc  # noqa: E402

RANGE = {0: 3, 1: 3, 2: 3, 5: 4, 9: 5, 11: 1}
FIRE = {0: 10, 1: 10, 2: 18, 5: 20, 9: 14, 11: 30}
AP = {t: v[1] for t, v in mc.UNITS.items()}
DIRS = mc.DIRS
# Виїзди на лід (суходільна клітинка, з якої гравець ступає на кригу).
LANDINGS = {0: (10, 20), 1: (29, 22), 2: (20, 12)}
# Кожен міряє до свого боку баржі: південні гравці — поле (20, 20), північний — (20, 18).
FACE = {0: (20, 20), 1: (20, 20), 2: (20, 18)}


def load(path):
    m = mc.parse_map(path)
    return m, m["w"], m["h"]


def tile(m, x, y):
    return m["tiles"][y * m["w"] + x]


def grid(m, t, block=(), patch=None):
    g = mc.cost_grid(m, t)
    if patch:
        for (x, y), c in patch.items():
            g[y][x] = c
    for x, y in block:
        g[y][x] = mc.IMP
    return g


def rounds(g, w, h, start, ap):
    """Найраніший (раунд, витрачено AP у ньому) для кожної клітинки.

    Лексикографічний Дейкстра: AP не переходить між ходами, тож крок, якого
    не вистачає в цьому ході, починає наступний. Старт — (1, 0)."""
    INF = (math.inf, math.inf)
    best = [[INF] * w for _ in range(h)]
    sx, sy = start
    best[sy][sx] = (1, 0)
    heap = [(1, 0, sx, sy)]
    while heap:
        r, u, x, y = heapq.heappop(heap)
        if (r, u) > best[y][x]:
            continue
        for dx, dy in DIRS:
            nx, ny = x + dx, y + dy
            if not (0 <= nx < w and 0 <= ny < h):
                continue
            c = g[ny][nx]
            if c == mc.IMP:
                continue
            lab = (r, u + c) if u + c <= ap else (r + 1, c)
            if lab < best[ny][nx]:
                best[ny][nx] = lab
                heapq.heappush(heap, (lab[0], lab[1], nx, ny))
    return best


def first(best, cells, ap, need=0):
    """Найраніше прибуття на будь-яку з клітинок із залишком >= need AP."""
    out = None
    for x, y in cells:
        r, u = best[y][x]
        if r == math.inf:
            continue
        if ap - u < need:
            r, u = r + 1, None  # прийти й стріляти лише наступного ходу
            lab = (r, 0, (x, y))
        else:
            lab = (r, u, (x, y))
        if out is None or lab[:2] < out[:2]:
            out = lab
    return out


def fmt_lab(lab, ap):
    if lab is None:
        return "-"
    r, u, c = lab
    return "R%d/%dAP@%d,%d" % (r, ap - u, c[0], c[1])


def owners(m):
    return sorted({o for o, *_ in m["spawns"]})


def main(path):
    m, w, h = load(path)
    os_ = owners(m)
    B = [(x, y) for y in range(h) for x in range(w)
         if tile(m, x, y) == "BUILDING" and 15 <= x <= 25 and 15 <= y <= 23]
    islet = B + [(x, y + 1) for x, y in B]
    holes = [(x, y) for y in range(h) for x in range(w) if tile(m, x, y) == "WATER"]
    ice = [(x, y) for y in range(h) for x in range(w)
           if tile(m, x, y) == "MARSH" and 10 <= x <= 30 and 12 <= y <= 26]
    print("== audit %s ==" % path)
    print("barge B cells:", B, " lake ice:", len(ice), " holes:", len(holes))

    # ---------------- баржа: заняти клітинку B (піхота), стати поруч (усі), постріл
    print("-- barge race: R<round>/<AP left>@cell; seat order 0,1,2 within a round")
    adj8 = sorted({(x + dx, y + dy) for x, y in B for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
                  - set(B))
    north = [(x, y - 1) for x, y in B]
    south = [(x, y + 1) for x, y in B]
    for t in (0, 1, 2, 5, 9):
        g = grid(m, t)
        for o in os_:
            s = mc.spawn_pos(m, o, t)
            be = rounds(g, w, h, s, AP[t])
            row = []
            if t in (0, 1):
                for c in B:
                    row.append("%s" % fmt_lab(first(be, [c], AP[t]), AP[t]))
            adj = first(be, [c for c in adj8 if g[c[1]][c[0]] != mc.IMP], AP[t])
            nf = first(be, [c for c in north if g[c[1]][c[0]] != mc.IMP], AP[t])
            sf = first(be, [c for c in south if g[c[1]][c[0]] != mc.IMP], AP[t])
            fire_cells = [(x, y) for y in range(h) for x in range(w)
                          if g[y][x] != mc.IMP and (x, y) not in B
                          and any((x - a) ** 2 + (y - b) ** 2 <= RANGE[t] ** 2 for a, b in B)]
            armed = first(be, fire_cells, AP[t], FIRE[t])
            print("type %d seat %d: %s adj=%s north=%s south=%s fire=%s" % (
                t, o, " ".join("B%s" % r for r in row), fmt_lab(adj, AP[t]),
                fmt_lab(nf, AP[t]), fmt_lab(sf, AP[t]), fmt_lab(armed, AP[t])))

    # ---------------- обхід ополонок
    print("-- hole detour to barge (cost with holes - cost with holes as ice), AP")
    for t in (0, 1, 2, 5):
        g = grid(m, t)
        ice_c = g[ice[0][1]][ice[0][0]]
        g2 = grid(m, t, patch={c: ice_c for c in holes})
        tgt = B if t in (0, 1) else [c for c in adj8 if g[c[1]][c[0]] != mc.IMP]
        parts = []
        for o in os_:
            s = mc.spawn_pos(m, o, t)
            d1 = mc.dijkstra(g, w, h, s)
            d2 = mc.dijkstra(g2, w, h, s)
            a = min(d1[y][x] for x, y in tgt)
            b = min(d2[y][x] for x, y in tgt)
            parts.append("seat %d %d-%d=+%d" % (o, a, b, a - b))
        print("type %d: %s" % (t, "  ".join(parts)))

    # ---------------- обхід ополонок за брифом: від виїзду гравця на лід до поля баржі
    print("-- hole detour, brief metric: landing -> own face of the barge (FACE), AP")
    for t in (0, 2, 5):
        g = grid(m, t)
        ice_c = g[ice[0][1]][ice[0][0]]
        g2 = grid(m, t, patch={c: ice_c for c in holes})
        parts = []
        for o, lp in sorted(LANDINGS.items()):
            if o not in os_:
                continue
            fx, fy = FACE[o]
            a = mc.dijkstra(g, w, h, lp)[fy][fx]
            b = mc.dijkstra(g2, w, h, lp)[fy][fx]
            parts.append("seat %d %s %d-%d=+%d" % (o, lp, a, b, a - b))
        print("type %d: %s" % (t, "  ".join(parts)))

    # ---------------- свій виїзд на лід
    print("-- own ice edge, turns (cost/max_ap) and round")
    for t in (0, 1, 2, 5, 9, 11):
        g = grid(m, t)
        parts = []
        for o in os_:
            s = mc.spawn_pos(m, o, t)
            d = mc.dijkstra(g, w, h, s)
            c = min(d[y][x] for x, y in ice)
            parts.append("seat %d %.2f" % (o, c / AP[t]))
        print("type %d: %s" % (t, "  ".join(parts)))


def blocked_b2b(path, block, pairs, types=(2, 5, 9, 11)):
    m, w, h = load(path)
    for t in types:
        g0, g1 = grid(m, t), grid(m, t, block)
        parts = []
        for a, b in pairs:
            sa, sb = mc.spawn_pos(m, a, t), mc.spawn_pos(m, b, t)
            c0 = mc.pace_to(mc.dijkstra(g0, w, h, sa), w, h, sb, g0)
            c1 = mc.pace_to(mc.dijkstra(g1, w, h, sa), w, h, sb, g1)
            pct = "inf" if c1 is None else "+%.0f%%" % ((c1 - c0) / c0 * 100)
            parts.append("%d->%d %s->%s (%s)" % (a, b, c0, c1, pct))
        print("  type %d: %s" % (t, "  ".join(parts)))


def blocked_reach(path, owner, block, targets, types=(2, 5, 9)):
    m, w, h = load(path)
    for t in types:
        g0, g1 = grid(m, t), grid(m, t, block)
        s = mc.spawn_pos(m, owner, t)
        d0, d1 = mc.dijkstra(g0, w, h, s), mc.dijkstra(g1, w, h, s)
        a = min(d0[y][x] for x, y in targets)
        b = min(d1[y][x] for x, y in targets)
        print("  type %d seat %d: %s -> %s" % (t, owner, a, b))


if __name__ == "__main__":
    p = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "layout.txt")
    main(p)
