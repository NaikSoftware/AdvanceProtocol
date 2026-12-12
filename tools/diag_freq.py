#!/usr/bin/env python3
"""Частота GPU під час замірів DIAG: для кожного рядка — середнє й частка часу на 1094 МГц за попередні 7 с.
Виклик: diag_freq.py <logcat_з_часом> <freq.log>. Час logcat — локальний, freq.log — epoch."""
import re, sys, datetime, bisect
fl = [tuple(map(float, l.split())) for l in open(sys.argv[2]) if len(l.split()) == 2 and l[0] != 'T']
ts = [t for t, _ in fl]
year = datetime.datetime.now().year
for line in open(sys.argv[1]):
    m = re.match(r"(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d\.\d+).*DIAG (.*)", line)
    if not m:
        continue
    mo, d, h, mi, s, rest = m.groups()
    t = datetime.datetime(year, int(mo), int(d), int(h), int(mi), int(float(s))).timestamp() + float(s) % 1
    lo, hi = bisect.bisect_left(ts, t - 7.0), bisect.bisect_right(ts, t)
    f = [x for _, x in fl[lo:hi]]
    if not f or "delta" not in rest:
        continue
    print("%5.0f MHz mean, %3.0f%% at max | %s" % (sum(f) / len(f) / 1e6, 100.0 * sum(1 for x in f if x >= 1.09e9) / len(f), rest.strip()))
