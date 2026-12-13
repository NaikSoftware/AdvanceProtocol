#!/usr/bin/env python3
"""Додаткові перевірки для «Три перевали», яких map_check.py не робить.

Це НЕ заміна валідатора: темп (вартість / max_ap) береться лише з map_check.py. Тут —
покрокові числа, які дробовий темп ховає (AP не переноситься між ходами):
  * хід прибуття і чи лишилося AP на постріл (fire_cost) — для сідловини, хат, середин долин;
  * хід, коли інженер може діяти (30 AP) біля підніжжя перевалу й переправ сидіння 0;
  * обстріл сідловини: відкриті клітинки поза масивом у дальності гармати (r²=25) / танка (16);
  * розріз: найгірша одна заблокована клітинка перевалу (остов, відома міна) для авто;
  * покриття переправ сидіння 0 однією гарматою; дрон (r²=25) з хат на виходи перевалів.
Вартості — з map_check.cost_grid (та сама модель). Запуск:
  python3 docs/maps/three_passes/turns.py docs/maps/three_passes/layout.txt
"""
import heapq
import os
import sys

sys.dont_write_bytecode = True  # не лишати __pycache__ поруч із map_check.py
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import map_check as mc  # noqa: E402

FIRE = {0: 10, 1: 10, 2: 18, 5: 20, 9: 14, 11: 30}
RANGE2 = {0: 9, 1: 9, 2: 9, 5: 16, 9: 25}
SADDLE = (19, 13)
# Масив для перевірки обстрілу: усе, що всередині, — це перевали й сам масив.
MASSIF = (13, 7, 28, 19)


def grids_for(m):
    gs = {t: mc.cost_grid(m, t) for t in (0, 1, 2, 5, 9, 11)}
    return gs


def turn_dij(m, grid, ap, src, block=frozenset()):
    """Найкращий (хід, витрачено AP у цьому ході) для кожної клітинки; хід з 1."""
    w, h = m["w"], m["h"]
    best = {src: (1, 0)}
    pq = [((1, 0), src)]
    while pq:
        (k, s), (x, y) = heapq.heappop(pq)
        if best[(x, y)] < (k, s):
            continue
        for dx, dy in mc.DIRS:
            nx, ny = x + dx, y + dy
            if not (0 <= nx < w and 0 <= ny < h) or (nx, ny) in block:
                continue
            c = grid[ny][nx]
            if c >= mc.IMP:
                continue
            nk, ns = (k, s + c) if s + c <= ap else (k + 1, c)
            if (nx, ny) not in best or (nk, ns) < best[(nx, ny)]:
                best[(nx, ny)] = (nk, ns)
                heapq.heappush(pq, ((nk, ns), (nx, ny)))
    return best


def arrive(m, gs, t, src, dst, block=frozenset()):
    ap = mc.UNITS[t][1]
    b = turn_dij(m, gs[t], ap, src, block).get(dst)
    if b is None:
        return None
    k, s = b
    left = ap - s
    return k, left, (k if left >= FIRE[t] else k + 1)


def act_adjacent(m, gs, t, src, target):
    """Хід, у який інженер виконує дію на сусідній клітинці target (потрібно 30 AP)."""
    ap = mc.UNITS[t][1]
    b = turn_dij(m, gs[t], ap, src)
    best = None
    tx, ty = target
    for dx, dy in mc.DIRS:
        p = (tx + dx, ty + dy)
        if p in b:
            k, s = b[p]
            turn = k if ap - s >= FIRE[t] else k + 1
            if best is None or turn < best[0]:
                best = (turn, p)
    return best


def fmt_arr(r):
    if r is None:
        return "   -   "
    k, left, f = r
    return "T%d/%2d%s" % (k, left, "*" if f == k else " ")


def main(path):
    m = mc.parse_map(path)
    gs = grids_for(m)
    owners = sorted({o for o, *_ in m["spawns"]})
    sp = {(o, t): (x, y) for o, t, x, y, f in m["spawns"]}
    tiles = m["tiles"]
    w, h = m["w"], m["h"]

    def kind(x, y):
        return tiles[y * w + x]

    print("# turns.py — покрокові перевірки (НЕ вивід валідатора)")
    print("# формат: T<хід прибуття>/<AP, що лишилося>, '*' = у той самий хід може стріляти/діяти")
    houses = [(x, y) for y in range(h) for x in range(w)
              if kind(x, y) == "BUILDING" and 15 <= x <= 23 and 10 <= y <= 16]
    chapel = (19, 12)
    print("\n== сідловина %s ==" % (SADDLE,))
    for t in (0, 1, 2, 5, 9):
        row = []
        for o in owners:
            row.append("seat %d %s" % (o, fmt_arr(arrive(m, gs, t, sp[(o, t)], SADDLE))))
        print("type %d: %s" % (t, "  ".join(row)))

    print("\n== каплиця (19,12), піхота ==")
    for t in (0, 1):
        print("type %d: %s" % (t, "  ".join("seat %d %s" % (o, fmt_arr(arrive(m, gs, t, sp[(o, t)], chapel))) for o in owners)))

    print("\n== найближча хата сідловини (піхота), хати: %s ==" % houses)
    for t in (0, 1):
        row = []
        for o in owners:
            d0 = mc.dijkstra(gs[t], w, h, sp[(o, t)])
            best = min(houses, key=lambda b: d0[b[1]][b[0]])
            tiles_n = d0[best[1]][best[0]] // 10
            r = arrive(m, gs, t, sp[(o, t)], best)
            row.append("seat %d %2d тайлів до %s %s" % (o, tiles_n, best, fmt_arr(r)))
        print("type %d: %s" % (t, "  ".join(row)))

    print("\n== інженер: хід дії (30 AP) біля клітинки ==")
    eng_targets = [("s_bridge", (4, 14)), ("e_bridge", (11, 11)), ("dam", (11, 6)),
                   ("nw_foot", (13, 11)), ("ne_foot", (29, 11)), ("s_foot", (15, 19)),
                   ("saddle", SADDLE)]
    for name, p in eng_targets:
        row = []
        for o in owners:
            r = act_adjacent(m, gs, 11, sp[(o, 11)], p)
            row.append("seat %d %s" % (o, "-" if r is None else "T%d" % r[0]))
        print("%-9s %s: %s" % (name, p, "  ".join(row)))

    print("\n== середини долин (авто / танк) ==")
    for name, p in [("north_mid", (19, 6)), ("west_mid", (7, 21)), ("east_mid", (30, 21))]:
        row = []
        for o in owners:
            row.append("seat %d %s | %s" % (o, fmt_arr(arrive(m, gs, 2, sp[(o, 2)], p)),
                                             fmt_arr(arrive(m, gs, 5, sp[(o, 5)], p))))
        print("%-9s %s: %s" % (name, p, "   ".join(row)))

    print("\n== обстріл сідловини з-поза масиву ==")
    print("# предикат: клітинка, куди гармата (r²=25) чи танк (r²=16) заїжджає без лісу, і вона або поза")
    print("# масивом x 13..28, y 7..19, або в ньому — поле; дороги й руїни перевалів (разом із гирлами)")
    print("# не рахуються: з них стріляє той, хто вже штурмує перевал (див. наступний розділ)")
    x0, y0, x1, y1 = MASSIF
    targets = houses + [SADDLE]
    bad = []
    for y in range(h):
        for x in range(w):
            k = kind(x, y)
            # Усередині масиву рахуємо лише луки (FIELD): дороги перевалів і хутір — це
            # вже штурм, а не обстріл здалеку.
            if x0 <= x <= x1 and y0 <= y <= y1 and k != "FIELD":
                continue
            for t in (9, 5):
                if gs[t][y][x] >= mc.IMP or k == "FOREST":
                    continue
                for (tx, ty) in targets:
                    if (x - tx) ** 2 + (y - ty) ** 2 <= RANGE2[t]:
                        bad.append((t, (x, y), (tx, ty)))
    print("клітинок у дальності: %d %s" % (len(bad), bad[:8]))

    print("\n== перший хід, коли гармата / танк стріляє по хаті чи перехрестю (зі своїх перевалів) ==")
    for t, r2 in ((9, 25), (5, 16)):
        ap = mc.UNITS[t][1]
        row = []
        for o in owners:
            b = turn_dij(m, gs[t], ap, sp[(o, t)])
            best = None
            for (x, y), (k, s) in b.items():
                if kind(x, y) == "FOREST":
                    continue
                for tg in targets:
                    if (x - tg[0]) ** 2 + (y - tg[1]) ** 2 <= r2:
                        ft = k if ap - s >= FIRE[t] else k + 1
                        if best is None or ft < best[0]:
                            best = (ft, (x, y), tg)
            row.append("seat %d T%d з %s по %s" % (o, best[0], best[1], best[2]))
        print("type %d: %s" % (t, "  ".join(row)))

    print("\n== розріз: одна заблокована клітинка в масиві (остов, відома міна), авто до сідловини ==")
    print("# +N = на скільки ходів пізніше авто зможе стріляти з (19,13); показано клітинки з +2 і більше")
    for o in owners:
        src = sp[(o, 2)]
        base = arrive(m, gs, 2, src, SADDLE)
        chokes = []
        for y in range(y0, y1 + 3):
            for x in range(x0 - 1, x1 + 2):
                if (x, y) == SADDLE or gs[2][y][x] >= mc.IMP:
                    continue
                r = arrive(m, gs, 2, src, SADDLE, frozenset([(x, y)]))
                dt = 99 if r is None else r[2] - base[2]
                if dt >= 2:
                    chokes.append(((x, y), dt))
        worst = max([d for _, d in chokes], default=0)
        print("seat %d: без блоку %s; найгірше +%d; клітинки +2 і більше: %s"
              % (o, fmt_arr(base), worst, " ".join("%s+%d" % (p, d) for p, d in chokes) or "-"))

    print("\n== переправи сидіння 0: скільки накриває одна гармата (r²=25) ==")
    cross = {"s_bridge": [(4, 14), (4, 15)], "e_bridge": [(11, 11), (12, 11)],
             "dam": [(11, 6), (12, 6)]}
    best = (0, None)
    for y in range(h):
        for x in range(w):
            if gs[9][y][x] >= mc.IMP:
                continue
            n = sum(1 for cells in cross.values()
                    if any((x - a) ** 2 + (y - b) ** 2 <= 25 for a, b in cells))
            if n > best[0]:
                best = (n, (x, y))
    print("найбільше переправ з однієї клітинки: %d (напр. %s) з 3" % best)

    print("\n== кишеня 0: які її клітинки дістає чужа гармата (r²=25) з-за води ==")
    # Кишеня — усе, куди піхота сидіння 0 дійде, не ступивши на міст чи гребінь греблі.
    dam = {(11, 6), (12, 6)}
    start = sp[(0, 2)]
    pocket, stack = {start}, [start]
    while stack:
        cx, cy = stack.pop()
        for dx, dy in mc.DIRS:
            q = (cx + dx, cy + dy)
            if (0 <= q[0] < w and 0 <= q[1] < h and q not in pocket and q not in dam
                    and kind(*q) not in ("WATER", "BRIDGE", "MARSH")):
                pocket.add(q)
                stack.append(q)
    outside = [(x, y) for y in range(h) for x in range(w)
               if gs[9][y][x] < mc.IMP and (x, y) not in pocket
               and kind(x, y) != "BRIDGE" and (x, y) not in dam]
    cov = [p for p in pocket if any((p[0] - a) ** 2 + (p[1] - b) ** 2 <= 25 for a, b in outside)]
    sp0 = [(x, y) for o, t, x, y, f in m["spawns"] if o == 0]
    print("накрито %d з %d клітинок кишені; спавни сидіння 0 під обстрілом: %s"
          % (len(cov), len(pocket), [p for p in sp0 if p in cov] or "жоден"))

    print("\n== дрон (r²=25) з хат сідловини на виходи перевалів ==")
    exits = {"nw_inner": (16, 13), "ne_inner": (23, 13), "s_inner": (18, 15),
             "nw_mouth": (13, 11), "ne_mouth": (29, 11), "s_mouth": (15, 19)}
    for b in houses:
        cov = [n for n, (ex, ey) in exits.items() if (b[0] - ex) ** 2 + (b[1] - ey) ** 2 <= 25]
        print("%s: %s" % (b, ", ".join(cov) or "-"))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else
         os.path.join(os.path.dirname(os.path.abspath(__file__)), "layout.txt"))
