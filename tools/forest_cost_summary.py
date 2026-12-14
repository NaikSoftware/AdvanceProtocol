#!/usr/bin/env python3
"""Підсумок замірів device_forest_cost: за кожним станом — медіана різниці лише з раундів, де в усіх трьох вікнах заміру
частота GPU стояла на максимумі (1094 МГц). Виклик: forest_cost_summary.py <fc_тег.log> <freq_тег.log> [мін. частка на максимумі]."""
import bisect, statistics, sys
fl = [tuple(map(float, l.split())) for l in open(sys.argv[2]) if len(l.split()) == 2]
ts = [t for t, _ in fl]
need = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0
def at_max(a, b):
    lo, hi = bisect.bisect_left(ts, a), bisect.bisect_right(ts, b)
    x = [v for _, v in fl[lo:hi]]
    return bool(x) and sum(1 for v in x if v >= 1.09e9) / len(x) >= need
rows = {}
for l in open(sys.argv[1]):
    if " FCR " not in l:
        continue
    p = l.split("FCR")[1].split()
    sc, name = p[0], p[1]
    v = list(map(float, p[2:]))
    ok = all(at_max(v[2 * i], v[2 * i + 1]) for i in range(3))
    a, off, b = v[6:9]
    wa, woff, wb = v[9:12]
    rows.setdefault((sc, name), []).append((ok, off - (a + b) / 2, (a + b) / 2, off, woff - (wa + wb) / 2, (wa + wb) / 2))
for (sc, name), r in rows.items():
    good = [x for x in r if x[0]]
    def med(i, xs):
        return statistics.median(x[i] for x in xs) if xs else float("nan")
    print("%s %-12s all n=%d delta %6.2f (base %.2f) | max-clock n=%d delta %6.2f base %.2f off %.2f | wall delta %5.1f base %.1f" % (
        sc, name, len(r), med(1, r), med(2, r), len(good), med(1, good), med(2, good), med(3, good), med(4, r), med(5, r)))
