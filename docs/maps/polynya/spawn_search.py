#!/usr/bin/env python3
"""Перебір спавнів Polynya за числами валідатора й audit.py.

Кожен тип юніта міряється лише від своїх спавнів, тож тип за типом:
1. машина (від неї залежить центроїд — «центр» валідатора);
2. танк, піхота, штурмове, гармата, інженер.

Жорсткі умови — ті, що дають WARN у map_check.py (повний прогін і --drop-owner 2),
плюс однаковий раунд прибуття до баржі для всіх трьох гравців (audit.py).
Друкує найкращі кандидати; у gen.py їх переносять руками.

Використання: python3 spawn_search.py [layout.txt]
"""

import itertools
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
sys.path.insert(0, HERE)
import map_check as mc  # noqa: E402
import audit as au  # noqa: E402

CS_MAX = float(os.environ.get("CS_MAX", "0.05"))
BOXES = {
    0: (1, 21, 8, 27),
    1: (32, 20, 39, 27),
    2: (16, 3, 24, 8),
}


def ticks(rs):
    """Порядок ходів 0 -> 1 -> 2: момент дії гравця o в раунді r — 3 * r + o."""
    return [3 * r + o for o, r in enumerate(rs)]


def tick_spread(rs):
    """Розкид у тиках. 2 — неминучий: хтось завжди ходить першим; більше — фора."""
    tk = ticks(rs)
    return max(tk) - min(tk)


def first_seat(rs):
    tk = ticks(rs)
    return tk.index(min(tk))


def main(path, types):
    m, w, h = au.load(path)
    B = [(19, 19), (20, 19), (21, 19)]
    adj8 = sorted({(x + dx, y + dy) for x, y in B for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
                  - set(B))
    fixed_cars = None
    if os.environ.get("CARS"):
        fixed_cars = {o: tuple(int(v) for v in c.split(",")) for o, c in
                      enumerate(os.environ["CARS"].split(";"))}
    for t in types:
        g = au.grid(m, t)
        ap = au.AP[t]
        cand = {}
        for o, (x0, y0, x1, y1) in BOXES.items():
            cand[o] = [(x, y) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)
                       if g[y][x] != mc.IMP and au.tile(m, x, y) in ("FIELD", "ROAD")]
        dist, best = {}, {}
        for o in cand:
            for c in cand[o]:
                dist[c] = mc.dijkstra(g, w, h, c)
                best[c] = au.rounds(g, w, h, c, ap)
        if t in (0, 1):
            tgt = B
        else:
            tgt = [c for c in adj8 if g[c[1]][c[0]] != mc.IMP]
        fire_cells = [(x, y) for y in range(h) for x in range(w)
                      if g[y][x] != mc.IMP and (x, y) not in B
                      and any((x - a) ** 2 + (y - b) ** 2 <= au.RANGE[t] ** 2 for a, b in B)]
        arr = {c: au.first(best[c], tgt, ap) for c in dist}
        fire = {c: au.first(best[c], fire_cells, ap, au.FIRE[t]) for c in dist}
        hulk = {c: mc.pace_to(dist[c], w, h, (20, 19), g) / ap for c in dist}
        ends = {c: [mc.pace_to(dist[c], w, h, e, g) / ap for e in ((19, 19), (21, 19))] for c in dist}
        results = []
        why = {}
        for p0, p1, p2 in itertools.product(cand[0], cand[1], cand[2]):
            ps = {0: p0, 1: p1, 2: p2}
            # від бази до бази: пари й середні
            mat = {a: {b: mc.pace_to(dist[ps[a]], w, h, ps[b], g) / ap
                       for b in ps if b != a} for a in ps}
            bad = False
            for a, b in ((0, 1), (0, 2), (1, 2)):
                x, y = mat[a][b], mat[b][a]
                if (max(x, y) - min(x, y)) / max(x, y) > 0.05:
                    bad = True
            means = [sum(mat[a].values()) / 2 for a in ps]
            if (max(means) - min(means)) / max(means) > 0.05:
                bad = True
            if bad:
                why['b2b'] = why.get('b2b', 0) + 1
                continue
            # дуель seat 0 / seat 1 без seat 2: ті самі пари вже перевірено
            # раунд прибуття до баржі: однаковий для всіх
            ra = [arr[ps[o]][0] for o in ps]
            rf = [fire[ps[o]][0] for o in ps]
            if tick_spread(ra) > 2:
                why['round'] = why.get('round', 0) + 1
                continue
            if t not in (0, 1) and tick_spread(rf) > 2:
                why['fire'] = why.get('fire', 0) + 1
                continue
            hk = [hulk[ps[o]] for o in ps]
            if os.environ.get("ENDS") and any((max(v) - min(v)) / max(v) > 0.10 for v in zip(*[ends[ps[o]] for o in ps])):
                why['ends'] = why.get('ends', 0) + 1
                continue
            if (max(hk) - min(hk)) / max(hk) > 0.10:
                why['hulk'] = why.get('hulk', 0) + 1
                continue
            # центр (лише для машини й танка)
            cs = None
            if t in (2, 5):
                cars = fixed_cars if t == 5 else ps
                cx = round(sum(cars[o][0] for o in cars) / 3)
                cy = round(sum(cars[o][1] for o in cars) / 3)
                cells = [(x, y) for y in range(h) for x in range(w)
                         if abs(x - cx) + abs(y - cy) <= 1]
                cp = [min(dist[ps[o]][y][x] for x, y in cells) / ap for o in ps]
                cs = (max(cp) - min(cp)) / max(cp)
                if cs > CS_MAX:
                    why['centre'] = why.get('centre', 0) + 1
                    continue
                # дуель: центр — середні стовпці (як у валідаторі для двох)
                col = [(x, y) for x in (19, 20) for y in range(h)]
                dp = [min(dist[ps[o]][y][x] for x, y in col) / ap for o in (0, 1)]
                if (max(dp) - min(dp)) / max(dp) > 0.05:
                    why['duel'] = why.get('duel', 0) + 1
                    continue
            # бажане: seat 0 має найменший залишок AP у раунді прибуття
            left = [ap - arr[ps[o]][1] for o in ps]
            score = 0
            # хто перший у «тиках» (3 * раунд + місце в черзі): перевага seat 0 небажана
            score += 2 * (first_seat(ra) == 0) + (t not in (0, 1)) * 2 * (first_seat(rf) == 0)
            score += 0 if left[0] <= min(left[1], left[2]) else 1
            score += abs(hk[0] - max(hk[1], hk[2]) - 10 / ap) * 3   # +1 клітинка
            score += max(0, hk[2] - min(hk[0], hk[1])) * 5          # seat 2 не далі
            score += (cs or 0) * float(os.environ.get("CS_W", "10"))
            score += sum(means) / 3 * 0.0
            # компактність: недалеко від центру своєї коробки
            for o in ps:
                x0, y0, x1, y1 = BOXES[o]
                score += 0.02 * (abs(ps[o][0] - (x0 + x1) / 2) + abs(ps[o][1] - (y0 + y1) / 2))
            results.append((score, ps, ra, rf, left, hk, means, cs))
        results.sort(key=lambda r: r[0])
        print("type %d: %d feasible, rejected %s" % (t, len(results), why))
        for r in results[:int(os.environ.get("TOP", "6"))]:
            sc, ps, ra, rf, left, hk, means, cs = r
            print("  %.3f %s arr=%s fire=%s left=%s hulk=%s means=%s centre=%s" % (
                sc, [ps[o] for o in (0, 1, 2)], ra, rf, left,
                ["%.2f" % v for v in hk], ["%.2f" % v for v in means],
                None if cs is None else "%.1f%%" % (cs * 100)))
        if t == 2 and results and not os.environ.get("CARS"):
            fixed_cars = results[0][1]


if __name__ == "__main__":
    args = sys.argv[1:]
    path = os.path.join(HERE, "layout.txt")
    if args and args[0].endswith(".txt"):
        path = args.pop(0)
    types = [int(a) for a in args] or [2, 5, 0, 1, 9, 11]
    main(path, types)
