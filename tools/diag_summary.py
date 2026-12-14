#!/usr/bin/env python3
"""Зведення рядків DIAG <масштаб> <варіант> off .. base a/b delta d: медіана й діапазон по стабільних раундах."""
import re, sys, statistics as st, collections

rows = collections.defaultdict(list)
bases = collections.defaultdict(list)
unstable = collections.Counter()
for path in sys.argv[1:]:
    for line in open(path):
        m = re.search(r"DIAG ([\d.]+) (\S+) off ([\d.]+) base ([\d.]+)/([\d.]+) delta (-?[\d.]+)( UNSTABLE)?", line)
        if not m:
            continue
        s, name, off, a, b, d, bad = m.groups()
        if bad:
            unstable[(s, name)] += 1
            continue
        rows[(s, name)].append(float(d))
        bases[s] += [float(a), float(b)]
scales = sorted({k[0] for k in rows}, key=float)
names = []
for k in rows:
    if k[1] not in names:
        names.append(k[1])
print("%-18s" % "variant" + "".join("  s=%-5s median [min..max] n/bad" % s for s in scales) + "  fixed  per-px*s^2")
for s in scales:
    print("base s=%s median %.2f [%.2f..%.2f]" % (s, st.median(bases[s]), min(bases[s]), max(bases[s])))
for n in names:
    cells = []
    med = {}
    for s in scales:
        v = rows.get((s, n), [])
        if v:
            med[s] = st.median(v)
            cells.append("  %7.2f [%6.2f..%6.2f] %d/%d" % (med[s], min(v), max(v), len(v), unstable[(s, n)]))
        else:
            cells.append("  %-27s" % ("- /%d" % unstable[(s, n)]))
    fit = ""
    if len(scales) == 2 and all(s in med for s in scales):
        x1, x2 = float(scales[0]) ** 2, float(scales[1]) ** 2
        y1, y2 = -med[scales[0]], -med[scales[1]]
        k = (y2 - y1) / (x2 - x1)
        fit = "  %6.2f  %6.2f" % (y1 - k * x1, k)
    print("%-18s" % n + "".join(cells) + fit)
