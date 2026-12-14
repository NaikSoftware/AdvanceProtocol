#!/usr/bin/env python3
"""Numeric balance checker for ASCII map layouts (tools/maps/*.txt).

Standard library only; Pillow is optional and only needed for --png.

Usage:
    python3 docs/maps/map_check.py [--json] [--png OUTDIR] file...

Exit code 1 if any hard failure (spawn safety, reachability, bridges), else 0.
"""

import argparse
import heapq
import json
import math
import os
import sys

IMP = 1000000  # impassable sentinel

TILE_KINDS = {
    "=": "ROAD", ".": "FIELD", "T": "FOREST", "^": "HILL", "~": "MARSH",
    "w": "WATER", "B": "BUILDING", "r": "RUBBLE", "H": "BRIDGE",
    "x": "BRIDGE_DESTROYED",
}
KIND_NAMES = list(TILE_KINDS.values())

BASE_PENALTY = {
    "ROAD": 0, "BRIDGE": 0, "RUBBLE": 5, "FIELD": 10, "HILL": 20,
    "FOREST": 20, "BUILDING": 100,
    "MARSH": IMP, "WATER": IMP, "BRIDGE_DESTROYED": IMP,
}

# unit id -> (class, max_ap, cross_country)
UNITS = {
    0: ("INFANTRY", 30, 110),
    1: ("INFANTRY", 30, 110),
    2: ("LIGHT", 68, 5),
    5: ("TANK", 48, 12),
    7: ("TANK", 56, 13),
    8: ("TANK", 40, 9),
    9: ("ARTILLERY", 24, 6),
    11: ("ENGINEER", 76, -5),
}

BASE_TYPES = [0, 2, 5, 9, 11]
CENTRE_TYPES = [2, 5]
OBJ_TYPES = [0, 2, 5]

DIRS = ((1, 0), (-1, 0), (0, 1), (0, -1))


# ---------------------------------------------------------------- parsing

class MapError(Exception):
    pass


def _strip_comment(line):
    return line.split("#", 1)[0].strip()


def parse_map(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    header = {}
    grids = {"tiles": [], "surface": [], "outer": [], "outer_surface": []}
    spawn_lines = []
    landmarks = []
    section = ""
    for raw in text.split("\n"):
        line = raw.rstrip("\r").rstrip()
        if section in grids:
            if not line or line.startswith("#"):
                continue
            if line.endswith(":") and line[:-1] in list(grids) + ["spawns", "landmarks"]:
                section = line[:-1]
                continue
            grids[section].append(line)
            continue
        line = _strip_comment(line)
        if not line:
            continue
        if line.endswith(":") and line[:-1] in list(grids) + ["spawns", "landmarks"]:
            section = line[:-1]
            continue
        if section == "":
            if "=" not in line:
                raise MapError("header line without '=': %r" % line)
            key, val = line.split("=", 1)
            key, val = key.strip(), val.strip()
            if key not in ("ground", "players", "name_key", "outer_margin"):
                raise MapError("unknown header key: %r" % key)
            header[key] = val
        elif section == "spawns":
            parts = line.split()
            if len(parts) not in (4, 5):
                raise MapError("spawn line must have 4 or 5 ints: %r" % line)
            try:
                nums = [int(p) for p in parts]
            except ValueError:
                raise MapError("spawn line not all ints: %r" % line)
            spawn_lines.append(nums)
        elif section == "landmarks":
            parts = line.split()
            if len(parts) != 3:
                raise MapError("landmark line must be 'name x y': %r" % line)
            try:
                x, y = int(parts[1]), int(parts[2])
            except ValueError:
                raise MapError("landmark coords not ints: %r" % line)
            landmarks.append((parts[0], x, y))

    rows = grids["tiles"]
    if not rows:
        raise MapError("empty tiles: grid")
    h = len(rows)
    w = len(rows[0])
    for i, r in enumerate(rows):
        if len(r) != w:
            raise MapError("ragged tiles row %d: %d instead of %d" % (i, len(r), w))
    tiles = []
    for r in rows:
        for c in r:
            if c not in TILE_KINDS:
                raise MapError("unknown tile char %r" % c)
            tiles.append(TILE_KINDS[c])

    # spawn style: one file uses one style (4-int mirrored or 5-int explicit)
    styles = {len(s) for s in spawn_lines}
    if not styles:
        raise MapError("no spawns")
    if len(styles) > 1:
        raise MapError("mixed spawn styles (4-int and 5-int in one file)")
    spawns = []
    if 4 in styles:
        for t, x, y, f in spawn_lines:
            if not (0 <= x < w and 0 <= y < h and 0 <= f < 8):
                raise MapError("spawn out of bounds or bad facing: %s" % (t, x, y, f))
            spawns.append((0, t, x, y, f))
            spawns.append((1, t, w - 1 - x, h - 1 - y, (f + 4) % 8))
    else:
        for o, t, x, y, f in spawn_lines:
            if not (0 <= x < w and 0 <= y < h and 0 <= f < 8):
                raise MapError("spawn out of bounds or bad facing: %s" % (o, t, x, y, f))
            spawns.append((o, t, x, y, f))

    ground = header.get("ground", "DRY")
    if ground not in ("DRY", "MUD", "FROZEN"):
        raise MapError("unknown ground: %r" % ground)
    players = int(header["players"]) if "players" in header else None
    return {
        "path": path,
        "name_key": header.get("name_key", ""),
        "ground": ground,
        "players": players,
        "w": w, "h": h,
        "tiles": tiles,
        "spawns": spawns,
        "landmarks": landmarks,
    }


# ---------------------------------------------------------------- cost model

def tile_penalty(kind, ground):
    base = BASE_PENALTY[kind]
    if kind == "MARSH" and ground == "FROZEN":
        return 20
    if base == IMP or kind in ("ROAD", "BRIDGE"):
        return base
    if ground == "MUD":
        return base + 10
    if ground == "FROZEN":
        return max(0, base - 5)
    return base


def cost_grid(m, unit_type):
    """Entry cost per tile for a unit type; IMP where impassable."""
    cls, max_ap, cc = UNITS[unit_type]
    w, h = m["w"], m["h"]
    grid = [[0] * w for _ in range(h)]
    for y in range(h):
        for x in range(w):
            kind = m["tiles"][y * w + x]
            if kind == "FOREST" and cls not in ("INFANTRY", "TANK"):
                grid[y][x] = IMP
                continue
            pen = tile_penalty(kind, m["ground"])
            if pen == IMP:
                grid[y][x] = IMP
                continue
            cost = max(10, 10 + pen - cc)
            grid[y][x] = IMP if cost > max_ap else cost
    return grid


def dijkstra(grid, w, h, start):
    """Shortest entry-cost distance from start (start itself costs 0)."""
    dist = [[math.inf] * w for _ in range(h)]
    sx, sy = start
    dist[sy][sx] = 0
    heap = [(0, sy, sx)]
    while heap:
        d, y, x = heapq.heappop(heap)
        if d > dist[y][x]:
            continue
        for dx, dy in DIRS:
            nx, ny = x + dx, y + dy
            if 0 <= nx < w and 0 <= ny < h:
                c = grid[ny][nx]
                if c == IMP:
                    continue
                nd = d + c
                if nd < dist[ny][nx]:
                    dist[ny][nx] = nd
                    heapq.heappush(heap, (nd, ny, nx))
    return dist


def pace_to(dist, w, h, target, grid):
    """Pace-relevant cost from a Dijkstra dist field to a target tile.

    If the target tile is impassable for the mover, use the min over its
    reachable 4-neighbours. Returns cost (int) or None if unreachable.
    """
    tx, ty = target
    if grid[ty][tx] != IMP and dist[ty][tx] < math.inf:
        return dist[ty][tx]
    best = None
    for dx, dy in DIRS:
        nx, ny = tx + dx, ty + dy
        if 0 <= nx < w and 0 <= ny < h and dist[ny][nx] < math.inf:
            if best is None or dist[ny][nx] < best:
                best = dist[ny][nx]
    return best


def spread_pct(values):
    vals = [v for v in values if v is not None and v > 0]
    if len(vals) < 2:
        return None
    mx, mn = max(vals), min(vals)
    return (mx - mn) / mx * 100.0


def fmt(v):
    return "-" if v is None else ("inf" if v == math.inf else "%.2f" % v)


# ---------------------------------------------------------------- checks

def spawn_pos(m, owner, unit_type):
    for o, t, x, y, f in m["spawns"]:
        if o == owner and t == unit_type:
            return (x, y)
    return None


def check_base_to_base(m, grids):
    """Matrix of paces per type between owners' same-type bases."""
    owners = sorted({o for o, *_ in m["spawns"]})
    out = {}
    for t in BASE_TYPES:
        row = {}
        for a in owners:
            pa = spawn_pos(m, a, t)
            if pa is None:
                row[a] = {}
                continue
            dist = dijkstra(grids[t], m["w"], m["h"], pa)
            max_ap = UNITS[t][1]
            row[a] = {}
            for b in owners:
                if a == b:
                    continue
                pb = spawn_pos(m, b, t)
                if pb is None:
                    continue
                cost = pace_to(dist, m["w"], m["h"], pb, grids[t])
                row[a][b] = None if cost is None else cost / max_ap
        out[t] = row
    return owners, out


def _centre_cells(m, owners, t):
    """Клітинки «середини» для типу t. Для двох власників — як tests/game/test_maps.gd::_middle:
    вісь вибирають за спавнами САМЕ цього типу (ряди, коли |dy| >= |dx|)."""
    w, h = m["w"], m["h"]
    ps = [spawn_pos(m, o, t) for o in owners]
    if any(p is None for p in ps):
        return None, None
    if len(owners) == 2:
        dx = abs(ps[0][0] - ps[1][0])
        dy = abs(ps[0][1] - ps[1][1])
        rows = dy >= dx
        n = h if rows else w
        lo, hi = (n - 1) // 2, n // 2
        if rows:
            return "rows", [(x, y) for y in range(lo, hi + 1) for x in range(w)]
        return "columns", [(x, y) for x in range(lo, hi + 1) for y in range(h)]
    p2 = [spawn_pos(m, o, 2) for o in owners]
    cx = round(sum(p[0] for p in p2) / len(p2))
    cy = round(sum(p[1] for p in p2) / len(p2))
    return "centroid", [(x, y) for y in range(h) for x in range(w)
                        if abs(x - cx) + abs(y - cy) <= 1]


def check_centre(m, grids):
    owners = sorted({o for o, *_ in m["spawns"]})
    w, h = m["w"], m["h"]
    result = {"axis": {}, "cells": 0, "pace": {}, "spread_percent": {}}
    for t in CENTRE_TYPES:
        axis, cells = _centre_cells(m, owners, t)
        if cells is None:
            return None
        result["axis"][t] = axis
        result["cells"] = len(cells)
        max_ap = UNITS[t][1]
        paces = {}
        for o in owners:
            po = spawn_pos(m, o, t)
            dist = dijkstra(grids[t], w, h, po)
            best = None
            for (cx_, cy_) in cells:
                d = dist[cy_][cx_]
                if d < math.inf and (best is None or d < best):
                    best = d
            paces[o] = None if best is None else best / max_ap
        result["pace"][t] = paces
        result["spread_percent"][t] = spread_pct(list(paces.values()))
    return result


def check_landmarks(m, grids):
    owners = sorted({o for o, *_ in m["spawns"]})
    out = []
    for name, x, y in m["landmarks"]:
        entry = {"name": name, "pos": [x, y], "pace": {}, "spread_percent": {}}
        for t in OBJ_TYPES:
            max_ap = UNITS[t][1]
            paces = {}
            for o in owners:
                po = spawn_pos(m, o, t)
                if po is None:
                    continue
                dist = dijkstra(grids[t], m["w"], m["h"], po)
                cost = pace_to(dist, m["w"], m["h"], (x, y), grids[t])
                paces[o] = None if cost is None else cost / max_ap
            entry["pace"][t] = paces
            entry["spread_percent"][t] = spread_pct(list(paces.values()))
        out.append(entry)
    return out


def check_spawn_safety(m):
    spawns = m["spawns"]
    violations = []
    for i in range(len(spawns)):
        for j in range(i + 1, len(spawns)):
            o1, t1, x1, y1, _ = spawns[i]
            o2, t2, x2, y2, _ = spawns[j]
            if o1 == o2:
                continue
            d2 = (x1 - x2) ** 2 + (y1 - y2) ** 2
            if d2 <= 25:
                violations.append({
                    "a": [o1, t1, x1, y1], "b": [o2, t2, x2, y2],
                    "dist_sq": d2})
    return violations


def check_reachability(m, grids):
    owners = sorted({o for o, *_ in m["spawns"]})
    failures = []
    for o in owners:
        p5 = spawn_pos(m, o, 5)
        if p5 is None:
            failures.append({"owner": o, "reason": "no type-5 spawn"})
            continue
        dist = dijkstra(grids[0], m["w"], m["h"], p5)  # type-0 costs
        for o2 in owners:
            if o2 == o:
                continue
            for (oo, t, x, y, f) in m["spawns"]:
                if oo != o2:
                    continue
                ok = any(0 <= x + dx < m["w"] and 0 <= y + dy < m["h"]
                         and dist[y + dy][x + dx] < math.inf
                         for dx, dy in DIRS)
                if not ok:
                    failures.append({"owner": o, "target_owner": o2,
                                     "target_type": t, "pos": [x, y]})
    return failures


def check_bridges(m):
    w, h = m["w"], m["h"]
    tiles = m["tiles"]

    def kind(x, y):
        return tiles[y * w + x]

    seen = [[False] * w for _ in range(h)]
    groups = []
    for y in range(h):
        for x in range(w):
            if seen[y][x] or kind(x, y) not in ("BRIDGE", "BRIDGE_DESTROYED"):
                continue
            stack = [(x, y)]
            seen[y][x] = True
            cells = []
            while stack:
                cx, cy = stack.pop()
                cells.append((cx, cy))
                for dx, dy in DIRS:
                    nx, ny = cx + dx, cy + dy
                    if (0 <= nx < w and 0 <= ny < h and not seen[ny][nx]
                            and kind(nx, ny) in ("BRIDGE", "BRIDGE_DESTROYED")):
                        seen[ny][nx] = True
                        stack.append((nx, ny))
            groups.append(cells)

    failures = []
    for cells in groups:
        xs = [c[0] for c in cells]
        ys = [c[1] for c in cells]
        minx, maxx, miny, maxy = min(xs), max(xs), min(ys), max(ys)
        ok_x = any(0 <= minx - 1 and maxx + 1 < w
                   and kind(minx - 1, y) == "ROAD" and kind(maxx + 1, y) == "ROAD"
                   for y in set(ys))
        ok_y = any(0 <= miny - 1 and maxy + 1 < h
                   and kind(x, miny - 1) == "ROAD" and kind(x, maxy + 1) == "ROAD"
                   for x in set(xs))
        if not (ok_x or ok_y):
            failures.append({"bbox": [minx, miny, maxx, maxy],
                             "cells": len(cells)})
    return len(groups), failures


def check_territory(m, grids):
    owners = sorted({o for o, *_ in m["spawns"]})
    w, h = m["w"], m["h"]
    sources5 = {o: spawn_pos(m, o, 5) for o in owners}
    if any(p is None for p in sources5.values()):
        return None
    d5 = {o: dijkstra(grids[5], w, h, p) for o, p in sources5.items()}
    d0 = {o: dijkstra(grids[0], w, h, p) for o, p in sources5.items()}
    per_owner = {o: {"tiles": 0, "forest_hill": 0, "water_marsh_building": 0,
                     "road": 0, "building": 0, "bridge": 0, "frozen_marsh": 0} for o in owners}
    # На FROZEN болото прохідне (штраф 20) — це повільна земля, а не стіна.
    closed = ("WATER", "BUILDING", "BRIDGE_DESTROYED") + (() if m["ground"] == "FROZEN" else ("MARSH",))
    contested = 0
    for y in range(h):
        for x in range(w):
            kind = m["tiles"][y * w + x]
            field = d5
            dmin = min(field[o][y][x] for o in owners)
            if dmin == math.inf:  # unreachable by tank: fall back to type-0
                field = d0
                dmin = min(field[o][y][x] for o in owners)
            if dmin == math.inf:
                continue
            winners = [o for o in owners if field[o][y][x] == dmin]
            if len(winners) > 1:
                contested += 1
                continue
            o = winners[0]
            r = per_owner[o]
            r["tiles"] += 1
            if kind in ("FOREST", "HILL"):
                r["forest_hill"] += 1
            if kind in closed:
                r["water_marsh_building"] += 1
            if kind == "MARSH" and m["ground"] == "FROZEN":
                r["frozen_marsh"] += 1
            if kind == "ROAD":
                r["road"] += 1
            if kind == "BUILDING":
                r["building"] += 1
            if kind == "BRIDGE":
                r["bridge"] += 1
    return {"per_owner": per_owner, "contested": contested}


def make_flags(m, base, centre, landmarks, safety, reach, n_groups, bridge_fail):
    warns = []
    owners = sorted({o for o, *_ in m["spawns"]})
    if centre:
        for t in CENTRE_TYPES:
            s = centre["spread_percent"][t]
            if s is not None and s > 5.0:
                warns.append("centre spread type %d: %.1f%% > 5%%" % (t, s))
    for obj in landmarks:
        for t in OBJ_TYPES:
            s = obj["spread_percent"][t]
            if s is not None and s > 10.0:
                warns.append("landmark %s spread type %d: %.1f%% > 10%%"
                             % (obj["name"], t, s))
    for t in BASE_TYPES:
        mat = base[t]
        for a in owners:
            for b in owners:
                if a == b or b not in mat.get(a, {}):
                    continue
                pa, pb = mat[a][b], mat[b].get(a)
                if pa is None or pb is None:
                    continue
                s = (max(pa, pb) - min(pa, pb)) / max(pa, pb) * 100.0
                if s > 5.0:
                    warns.append("base-to-base type %d: owner %d->%d %.2f vs %d->%d "
                                 "%.2f (asymmetry %.1f%% > 5%%)"
                                 % (t, a, b, pa, b, a, pb, s))
        if len(owners) >= 3:
            means = {}
            for a in owners:
                vals = [mat[a][b] for b in owners if b != a and mat.get(a, {}).get(b) is not None]
                if vals:
                    means[a] = sum(vals) / len(vals)
            s = spread_pct(list(means.values()))
            if s is not None and s > 5.0:
                warns.append("base-to-base type %d: owner mean pace spread %.1f%% > 5%%"
                             % (t, s))
    for v in safety:
        warns.append("spawn safety: (%d,%d) type %d owner %d vs (%d,%d) type %d "
                     "owner %d, dist^2=%d <= 25"
                     % (v["a"][2], v["a"][3], v["a"][1], v["a"][0],
                        v["b"][2], v["b"][3], v["b"][1], v["b"][0], v["dist_sq"]))
    for f in reach:
        warns.append("reachability: owner %d type-5 cannot reach a neighbour of "
                     "owner %d spawn" % (f["owner"], f.get("target_owner")))
    for f in bridge_fail:
        warns.append("bridge: group at bbox %s has no ROAD on both ends along x or y"
                     % (f["bbox"],))
    return warns


# ---------------------------------------------------------------- reporting

def analyse(path, drop_owner=None):
    m = parse_map(path)
    if drop_owner is not None:
        # Дуель на карті для трьох: populate() просто не ставить юнітів зайвого гравця.
        m["spawns"] = [s for s in m["spawns"] if s[0] != drop_owner]
    grids = {t: cost_grid(m, t) for t in UNITS}
    owners, base = check_base_to_base(m, grids)
    centre = check_centre(m, grids)
    landmarks = check_landmarks(m, grids)
    safety = check_spawn_safety(m)
    reach = check_reachability(m, grids)
    n_groups, bridge_fail = check_bridges(m)
    territory = check_territory(m, grids)
    warns = make_flags(m, base, centre, landmarks, safety, reach,
                       n_groups, bridge_fail)
    tile_counts = {k: 0 for k in KIND_NAMES}
    for k in m["tiles"]:
        tile_counts[k] += 1
    hard = len(safety) + len(reach) + len(bridge_fail)
    result = {
        "file": path,
        "name_key": m["name_key"],
        "ground": m["ground"],
        "players": len(owners),
        "size": {"w": m["w"], "h": m["h"]},
        "tile_counts": tile_counts,
        "base_to_base": base,
        "centre": centre,
        "landmarks": landmarks,
        "spawn_safety": {"violations": safety},
        "reachability": {"failures": reach},
        "bridges": {"groups": n_groups, "failures": bridge_fail},
        "territory": territory,
        "warnings": warns,
        "hard_failures": hard,
    }
    return m, result


def jsonify(r):
    def pace(d):
        return {str(k): (None if v is None else round(v, 4)) for k, v in d.items()}

    def spread(d):
        return {str(k): (None if v is None else round(v, 2)) for k, v in d.items()}

    out = dict(r)
    out["base_to_base"] = {str(t): {str(a): pace(row) for a, row in mat.items()}
                           for t, mat in r["base_to_base"].items()}
    if r["centre"] is not None:
        c = r["centre"]
        out["centre"] = {
            "axis": c["axis"], "cells": c["cells"],
            "pace": {str(t): pace(row) for t, row in c["pace"].items()},
            "spread_percent": spread(c["spread_percent"]),
        }
    out["landmarks"] = [
        {"name": o["name"], "pos": o["pos"],
         "pace": {str(t): pace(row) for t, row in o["pace"].items()},
         "spread_percent": spread(o["spread_percent"])}
        for o in r["landmarks"]]
    if r["territory"] is not None:
        out["territory"] = {
            "per_owner": {str(o): c for o, c in r["territory"]["per_owner"].items()},
            "contested": r["territory"]["contested"]}
    return out


def print_report(m, r):
    print("== %s ==" % r["file"])
    print("size %dx%d  ground=%s  players=%d  name_key=%s"
          % (r["size"]["w"], r["size"]["h"], r["ground"], r["players"],
             r["name_key"] or "-"))
    counts = "  ".join("%s=%d" % (k, v) for k, v in r["tile_counts"].items() if v)
    print("tiles: %s" % counts)
    for t in BASE_TYPES:
        cls, max_ap, cc = UNITS[t]
        print("base-to-base type %d (%s, ap %d):" % (t, cls, max_ap))
        mat = r["base_to_base"][t]
        owners = sorted(mat.keys())
        print("            " + "".join("%10s" % ("to %d" % b) for b in owners))
        for a in owners:
            cells = []
            for b in owners:
                v = mat[a].get(b)
                cells.append("%10s" % ("-" if v is None else fmt(v)))
            print("from %-8d" % a + "".join(cells))
    if r["centre"]:
        c = r["centre"]
        print("centre: axis=%s cells=%d" % (", ".join("%s:%s" % kv for kv in c["axis"].items()), c["cells"]))
        for t in CENTRE_TYPES:
            paces = c["pace"][t]
            s = c["spread_percent"][t]
            pv = "  ".join("owner %d: %s" % (o, fmt(v))
                           for o, v in sorted(paces.items()))
            print("  type %d: %s  spread=%s%%" % (t, pv, "-" if s is None else "%.1f" % s))
    for o in r["landmarks"]:
        for t in OBJ_TYPES:
            paces = o["pace"][t]
            s = o["spread_percent"][t]
            pv = "  ".join("owner %d: %s" % (k, fmt(v))
                           for k, v in sorted(paces.items()))
            print("landmark %s type %d: %s  spread=%s%%"
                  % (o["name"], t, pv, "-" if s is None else "%.1f" % s))
    if r["spawn_safety"]["violations"]:
        for v in r["spawn_safety"]["violations"]:
            print("FAIL spawn safety: owner %d type %d (%d,%d) vs owner %d type %d "
                  "(%d,%d) dist^2=%d" % (v["a"][0], v["a"][1], v["a"][2], v["a"][3],
                                         v["b"][0], v["b"][1], v["b"][2], v["b"][3],
                                         v["dist_sq"]))
    else:
        print("spawn safety: ok")
    if r["reachability"]["failures"]:
        for f in r["reachability"]["failures"]:
            print("FAIL reachability: owner %d type-5 cannot reach neighbour of "
                  "owner %s spawn" % (f["owner"], f.get("target_owner")))
    else:
        print("reachability: ok")
    if r["bridges"]["failures"]:
        for f in r["bridges"]["failures"]:
            print("FAIL bridge: group bbox %s (no ROAD on both ends along x or y)"
                  % (f["bbox"],))
    else:
        print("bridges: %d group(s), all ok" % r["bridges"]["groups"])
    if r["territory"]:
        t = r["territory"]
        for o in sorted(t["per_owner"]):
            c = t["per_owner"][o]
            print("territory owner %s: tiles=%d forest+hill=%d water+marsh+building=%d "
                  "road=%d building=%d bridge=%d"
                  % (o, c["tiles"], c["forest_hill"], c["water_marsh_building"],
                     c["road"], c["building"], c["bridge"]))
        print("territory contested: %d" % t["contested"])
    for wline in r["warnings"]:
        print("WARN %s" % wline)
    print("hard failures: %d" % r["hard_failures"])
    print()


# ---------------------------------------------------------------- png

TILE_COLORS = {
    "ROAD": "#55524c", "FIELD": "#7a9450", "FOREST": "#3f5c34",
    "HILL": "#c4ad74", "MARSH": "#56664a", "WATER": "#3a6b8a",
    "BUILDING": "#b0a596", "RUBBLE": "#6e6a63", "BRIDGE": "#a08a5a",
    "BRIDGE_DESTROYED": "#5a4a3a",
}
OWNER_COLORS = {0: "#d33", 1: "#36c", 2: "#e0b000", 3: "#3a3"}
CELL = 24


def draw_png(m, outdir):
    try:
        from PIL import Image, ImageDraw, ImageFont
    except ImportError:
        print("map_check: Pillow not available, skipping PNG", file=sys.stderr)
        return
    w, h = m["w"], m["h"]
    img = Image.new("RGB", (w * CELL, h * CELL))
    dr = ImageDraw.Draw(img)
    for y in range(h):
        for x in range(w):
            kind = m["tiles"][y * w + x]
            dr.rectangle([x * CELL, y * CELL, (x + 1) * CELL - 1, (y + 1) * CELL - 1],
                         fill=TILE_COLORS[kind])
    # grid lines: thin every cell, thicker every 5
    for x in range(w + 1):
        col = "#000000" if x % 5 == 0 else "#303030"
        dr.line([(x * CELL, 0), (x * CELL, h * CELL)], fill=col,
                width=2 if x % 5 == 0 else 1)
    for y in range(h + 1):
        col = "#000000" if y % 5 == 0 else "#303030"
        dr.line([(0, y * CELL), (w * CELL, y * CELL)], fill=col,
                width=2 if y % 5 == 0 else 1)
    try:
        font = ImageFont.load_default(size=11)
    except TypeError:  # older Pillow
        font = ImageFont.load_default()
    for (o, t, x, y, f) in m["spawns"]:
        cx, cy = x * CELL + CELL // 2, y * CELL + CELL // 2
        dr.ellipse([cx - 9, cy - 9, cx + 9, cy + 9], fill=OWNER_COLORS.get(o, "#fff"))
        dr.text((cx, cy), str(t), fill="#ffffff", font=font, anchor="mm")
    for (name, x, y) in m["landmarks"]:
        cx, cy = x * CELL + CELL // 2, y * CELL + CELL // 2
        dr.polygon([(cx, cy - 9), (cx + 9, cy), (cx, cy + 9), (cx - 9, cy)],
                   fill="#ffffff")
        dr.text((cx, cy + 14), name, fill="#ffffff", font=font, anchor="mm")
    os.makedirs(outdir, exist_ok=True)
    stem = os.path.splitext(os.path.basename(m["path"]))[0]
    out = os.path.join(outdir, stem + "_check.png")
    img.save(out)
    print("png: %s" % out)


# ---------------------------------------------------------------- main

def main(argv=None):
    ap = argparse.ArgumentParser(description="numeric balance checker for ASCII maps")
    ap.add_argument("--json", action="store_true",
                    help="print one JSON object per file")
    ap.add_argument("--png", metavar="OUTDIR",
                    help="render <stem>_check.png per file into OUTDIR (needs Pillow)")
    ap.add_argument("--drop-owner", type=int, metavar="N",
                    help="ignore owner N's spawns (a 3-seat map played by two)")
    ap.add_argument("files", nargs="+")
    args = ap.parse_args(argv)

    any_hard = False
    for path in args.files:
        try:
            m, r = analyse(path, args.drop_owner)
        except (MapError, OSError) as e:
            print("ERROR %s: %s" % (path, e), file=sys.stderr)
            any_hard = True
            continue
        if args.png:
            draw_png(m, args.png)
        if args.json:
            print(json.dumps(jsonify(r)))
        else:
            print_report(m, r)
        if r["hard_failures"]:
            any_hard = True
    return 1 if any_hard else 0


if __name__ == "__main__":
    sys.exit(main())
