#!/usr/bin/env python3
"""Підсумок device_ground_parts: заміри `GP m` лише на сталій максимальній частоті GPU (журнал gpfreq_<тег>.log).
Виклик: tools/gp_summary.py <тег> [мінімальна_частота_Гц]. Для кожного імені: різниця варіанта й середнього двох баз
(a, b), якщо обидві бази згодні (≤ 3 %) і всі вибірки частоти в трьох вікнах — максимум."""
import re, sys, collections
tag = sys.argv[1]
fmin = int(sys.argv[2]) if len(sys.argv) > 2 else 0
fr = []
for l in open(f"build/gpfreq_{tag}.log"):
	p = l.split()
	if len(p) == 2:
		fr.append((float(p[0]), int(p[1])))
def at_max(t0, t1):
	if fmin == 0:
		return True
	v = [f for t, f in fr if t0 - 0.25 <= t <= t1 + 0.05]
	return bool(v) and min(v) >= fmin
rows = collections.defaultdict(dict)
for l in open(f"build/gp_{tag}.log"):
	m = re.search(r"GP m (\S+) (\d+) (\S+) (\S+) ([\d.]+) ([\d.]+) ([\d.]+)", l)
	if m:
		tg, r, name, role, t0, t1, ms = m.groups()
		rows[(tg, name, int(r))][role] = (float(t0), float(t1), float(ms))
res = collections.defaultdict(list)
tot = ok = 0
for (tg, name, r), d in rows.items():
	tot += 1
	if len(d) < 3 or not all(at_max(d[k][0], d[k][1]) for k in d):
		continue
	a, b, v = d["a"][2], d["b"][2], d["v"][2]
	if abs(a - b) / max(a, b) > 0.02:
		continue
	ok += 1
	res[(tg, name)].append((v - (a + b) / 2, (a + b) / 2))
print(f"kept {ok} of {tot} triples at >= {fmin/1e6:.0f} MHz")
for (tg, name), L in res.items():
	ds = [x[0] for x in L]
	print(f"{tg} {name:10s} delta {sum(ds)/len(ds):6.2f} ms  n={len(ds)}  base {sum(x[1] for x in L)/len(L):5.2f}  [{', '.join('%.2f' % x for x in ds)}]")
