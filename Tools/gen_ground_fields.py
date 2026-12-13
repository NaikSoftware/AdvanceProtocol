#!/usr/bin/env python3
"""Bake the world-space fields the landscape material draws roads and ploughed fields from.

Godot draws roads and ploughed fields in its ground shader from a road distance field
(road_course.gd) and a per-field plough map (ground_surface.gd plough_fields). Spline ribbons
cannot do that: two constant-width ribbons overlap at every junction with a straight seam, and
the rut decals of the dirt track ran on across the asphalt. So the same data is baked here and
the landscape material (materials.py, ground_hlsl.py) draws roads, junction fillets, ruts,
puddles and the ploughed fields per pixel.

Outputs (Tools/out):
  road_field.png   RGBA 16-bit, FIELD_PX_CM per pixel, origin FIELD_ORIGIN_CM (north-west corner):
                   R = distance to the nearest asphalt centre line / FIELD_RANGE_M
                   G = distance to the nearest dirt-track centre line / FIELD_RANGE_M
                   B = 0.5 + jn / 2 - (1 - endk) / 2, where jn = junction proximity (1 within
                       NODE_INNER tiles of a road node, 0 at NODE_REACH) and endk = dead-end fade
                       (1 up to a track's end, 0 DEAD_END_EXT_CM past it); the two never overlap
                   A = signed distance to the straight edge of a ploughed field, (d + 4 m) / 8 m,
                       positive inside (headland and the road gap already taken off)
  plough_cells.png RGBA 8-bit, one pixel per board cell from cell -12.5: R = 255 when the field's
                   furrows run along Y (its long side is north-south), G = per-field hash.
Bridge decks are left out: under a deck is river, and the deck is its own ribbon.
"""
import json
import math
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parent / "out"
TILE_CM = 800.0
FIELD_PX_CM = 20.0
FIELD_ORIGIN_CM = (-12000.0, -12000.0)
FIELD_SIZE_CM = (44000.0, 41000.0)
FIELD_RANGE_M = 16.0
SUPER = 2                       # rasterise at 10 cm, then average down to 20 cm
NODE_INNER, NODE_REACH = 0.7, 1.6   # tiles (Godot NODE_INNER / NODE_REACH)
PLOUGH_HEADLAND_M = 1.2             # 0.15 cell (Godot PLOUGH_HEADLAND)
PLOUGH_ROAD_GAP_M = 1.5             # Godot PLOUGH_ROAD_GAP_M
ASPHALT_HALF_M = 2.3
DIRT_HALF_M = 1.35
CELL0 = -12.5                       # first cell edge (tiles)
CELLS = 50


BEND_TRIM_CM = 1000.0


def _cut(pts, from_start, length):
    """Drop `length` cm of polyline from one end; returns (shortened, point at the cut)."""
    p = pts if from_start else pts[::-1]
    acc = 0.0
    for i in range(len(p) - 1):
        seg = np.hypot(*(p[i + 1] - p[i]))
        if acc + seg >= length:
            q = p[i] + (p[i + 1] - p[i]) * (length - acc) / max(seg, 1e-6)
            out = np.vstack([q, p[i + 1:]])
            return (out if from_start else out[::-1]), q
        acc += seg
    return p[-1:], p[-1]


def round_bends(roads, surface):
    """Godot draws a road course as one smooth curve; roads.json splits it at every node, and two
    polylines meeting at a node make a sharp outer corner. Where exactly two roads of one surface
    meet, both are cut back BEND_TRIM_CM and joined with a quadratic Bezier through the node."""
    lines = [np.array(r["points"], float)[:, :2] for r in roads if r["surface"] == surface]
    spans = [r.get("on_bridge_spans") or [] for r in roads if r["surface"] == surface]
    ends = {}
    for k, p in enumerate(lines):
        for side, q in ((0, p[0]), (1, p[-1])):
            ends.setdefault((round(q[0]), round(q[1])), []).append((k, side))
    arcs = []
    for node, users in ends.items():
        if len(users) != 2:
            continue
        if any(len(lines[k]) < 3 or spans[k] for k, _ in users):
            continue                       # bridge spans are measured from the road start
        cut = []
        for k, side in users:
            lines[k], q = _cut(lines[k], side == 0, BEND_TRIM_CM)
            cut.append(q)
        n = np.array(node, float)
        t = np.linspace(0, 1, 24)[:, None]
        arcs.append((1 - t) ** 2 * cut[0] + 2 * (1 - t) * t * n + t ** 2 * cut[1])
    return lines, spans, arcs


DEAD_END_EXT_CM = 500.0     # a dead-end track runs on this far and fades out over it


def dead_ends(roads, junctions):
    """(end point, outward unit tangent) of every dirt-track end that is not a road node."""
    out = []
    nodes = np.array([j[:2] for j in junctions], float)
    for r in roads:
        if r["surface"] != "dirt":
            continue
        p = np.array(r["points"], float)[:, :2]
        for e, prev in ((p[0], p[1]), (p[-1], p[-2])):
            if len(nodes) and np.min(np.hypot(*(nodes - e).T)) < 50.0:
                continue
            t = (e - prev) / max(np.hypot(*(e - prev)), 1e-6)
            out.append((e, t))
    return out


SNAP_REACH_CM = 1500.0


def _asphalt_segments(roads):
    al, _, aa = round_bends(roads, "asphalt")
    segs = []
    for p in al + aa:
        segs += [(p[i], p[i + 1]) for i in range(len(p) - 1)]
    a = np.array([s[0] for s in segs])
    b = np.array([s[1] for s in segs])
    return a, b


def _dist_to(q, a, b):
    ab = b - a
    t = np.clip(((q - a) * ab).sum(1) / np.maximum((ab * ab).sum(1), 1e-9), 0, 1)
    return float(np.min(np.hypot(*(a + ab * t[:, None] - q).T)))


def snap_to_asphalt(pts, roads):
    """A track that ends at a road node ends where the asphalt is. round_bends pulls an asphalt
    bend inside its node, so a track ending at the old node stopped on the grass outside the
    curve, and its ruts went round the end in a loop beside the road. Each end near the asphalt
    is moved along the track (cut back or run on straight) to the point nearest the asphalt
    centre line: the end cap lies in the middle of the asphalt (ending 1 m past it put the
    cap's rut ring inside the far edge, where the junction mud smear carries the ruts)."""
    a, b = _asphalt_segments(roads)
    p = pts.copy()
    for end in (0, 1):
        q = p if end == 1 else p[::-1]
        e, prev = q[-1], q[-2]
        if _dist_to(e, a, b) > SNAP_REACH_CM:
            continue
        t = (e - prev) / max(np.hypot(*(e - prev)), 1e-6)
        # Candidates: back along the line (arc length) and on past the end (straight).
        arc = np.r_[0, np.cumsum(np.hypot(*np.diff(q[::-1], axis=0).T))]
        best = (1e18, 0.0)
        for sv in np.arange(-SNAP_REACH_CM, SNAP_REACH_CM, 20.0):
            if sv >= 0:
                c = e + t * sv
            else:
                c = np.array([np.interp(-sv, arc, q[::-1][:, k]) for k in (0, 1)])
            best = min(best, (_dist_to(c, a, b), sv))
        sv = best[1]
        if sv >= 0:
            q = np.vstack([q, e + t * sv])
        else:
            q, _ = _cut(q, False, -sv)
        p = q if end == 1 else q[::-1]
    return p


def centre_distance(roads, surface, shape, px_cm, cut_spans=True, extend=()):
    """Euclidean distance (m) from every pixel to the nearest centre line of the given surface.

    The distance to a polyline turns into circles around each open end, and every band drawn
    from it (wheel ruts, the crown, rut puddles) wrapped round the end in a rounded cap. So
    dirt tracks are not cut at bridge spans (the line runs on under the deck, where the river
    bank masks the road), and dead ends are extended along their last segment (`extend`) and
    faded out over that extension by the material."""
    img = np.full(shape, 255, np.uint8)
    lines, spans_all, arcs = round_bends(roads, surface)
    if not cut_spans:
        spans_all = [[] for _ in spans_all]
    if surface == "dirt":
        lines = [snap_to_asphalt(p, roads) for p in lines]
    extra = [(np.array([e, e + t * DEAD_END_EXT_CM]), []) for e, t in extend]
    for pts, spans in list(zip(lines, spans_all)) + [(a, []) for a in arcs] + extra:
        arc = np.r_[0, np.cumsum(np.hypot(*np.diff(pts, axis=0).T))]
        keep = ~np.array([any(a <= s <= b for a, b in spans) for s in 0.5 * (arc[1:] + arc[:-1])], bool)
        pix = (pts - FIELD_ORIGIN_CM) / px_cm
        for i in np.nonzero(keep)[0]:
            a = tuple(int(round(v * 16)) for v in pix[i])
            b = tuple(int(round(v * 16)) for v in pix[i + 1])
            cv2.line(img, a, b, 0, 1, cv2.LINE_8, shift=4)
    d = cv2.distanceTransform(img, cv2.DIST_L2, cv2.DIST_MASK_PRECISE)
    return d * px_cm / 100.0


def plough_cells():
    m = np.asarray(Image.open(OUT / "masks" / "Ploughed.png")).astype(float) / 255.0
    n = m.shape[0] - 1
    on = np.zeros((CELLS, CELLS), bool)
    for j in range(CELLS):
        for i in range(CELLS):
            px, py = int(round((i + 0.5) * n / CELLS)), int(round((j + 0.5) * n / CELLS))
            on[j, i] = m[min(py, n), min(px, n)] > 0.5
    ids = np.zeros_like(on, int)
    rects = []
    for j in range(CELLS):
        for i in range(CELLS):
            if not on[j, i] or ids[j, i]:
                continue
            k = len(rects) + 1
            stack, lo, hi = [(j, i)], [j, i], [j, i]
            ids[j, i] = k
            while stack:
                y, x = stack.pop()
                lo = [min(lo[0], y), min(lo[1], x)]
                hi = [max(hi[0], y), max(hi[1], x)]
                for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    q = (y + dy, x + dx)
                    if 0 <= q[0] < CELLS and 0 <= q[1] < CELLS and on[q] and not ids[q]:
                        ids[q] = k
                        stack.append(q)
            rects.append((lo, hi))
    return on, ids, rects


def main():
    w = int(FIELD_SIZE_CM[0] / FIELD_PX_CM) * SUPER
    h = int(FIELD_SIZE_CM[1] / FIELD_PX_CM) * SUPER
    px = FIELD_PX_CM / SUPER
    data = json.loads((OUT / "roads.json").read_text())
    roads = data["roads"]
    da = centre_distance(roads, "asphalt", (h, w), px)
    ends = dead_ends(roads, data["junctions"])
    dd = centre_distance(roads, "dirt", (h, w), px, cut_spans=False, extend=ends)

    xs = FIELD_ORIGIN_CM[0] + (np.arange(w) + 0.5) * px
    ys = FIELD_ORIGIN_CM[1] + (np.arange(h) + 0.5) * px
    X, Y = np.meshgrid(xs, ys)

    # Junction proximity: every node where two roads meet (Godot closes every node).
    jn = np.zeros((h, w), np.float32)
    for x, y, _z in data["junctions"]:
        d = np.hypot(X - x, Y - y) / TILE_CM
        jn = np.maximum(jn, 1.0 - np.clip((d - NODE_INNER) / (NODE_REACH - NODE_INNER), 0, 1))

    # Dead-end fade: 1 up to the track's real end, 0 at the end of its extension.
    endk = np.ones((h, w), np.float32)
    for e, t in ends:
        rx, ry = X - e[0], Y - e[1]
        along = rx * t[0] + ry * t[1]
        side = np.abs(-rx * t[1] + ry * t[0])
        f = 1.0 - np.clip(along / DEAD_END_EXT_CM, 0, 1)
        near = (side < 600.0) & (along > -200.0) & (along < DEAD_END_EXT_CM + 300.0)
        endk = np.where(near, np.minimum(endk, f), endk)

    # Ploughed fields: union of the field's cells, minus the headland, minus the road gap.
    on, ids, rects = plough_cells()
    tx, ty = X / TILE_CM - CELL0, Y / TILE_CM - CELL0          # cell-space, 0 at the first edge
    ci, cj = np.floor(tx).astype(int), np.floor(ty).astype(int)
    inb = (ci >= 0) & (ci < CELLS) & (cj >= 0) & (cj < CELLS)
    cic, cjc = np.clip(ci, 0, CELLS - 1), np.clip(cj, 0, CELLS - 1)
    mine = np.where(inb, ids[cjc, cic], 0)
    fx, fy = tx - ci, ty - cj                                   # 0..1 inside the cell
    # Distance (m) to the nearest neighbouring cell that is not the same field (8-neighbourhood).
    dist = np.full((h, w), 4.0, np.float32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dx == 0 and dy == 0:
                continue
            ni, nj = np.clip(ci + dx, 0, CELLS - 1), np.clip(cj + dy, 0, CELLS - 1)
            other = ids[nj, ni] != mine
            ex = np.where(dx < 0, fx, np.where(dx > 0, 1 - fx, 0.0))
            ey = np.where(dy < 0, fy, np.where(dy > 0, 1 - fy, 0.0))
            d = np.hypot(ex if dx else 0 * ex, ey if dy else 0 * ey) * TILE_CM / 100.0
            dist = np.where(other & (mine > 0), np.minimum(dist, d), dist)
    sd = np.where(mine > 0, dist - PLOUGH_HEADLAND_M, -4.0)
    road_edge = np.minimum(da - ASPHALT_HALF_M, dd - DIRT_HALF_M)
    sd = np.minimum(sd, road_edge - PLOUGH_ROAD_GAP_M)

    def down(a):
        return cv2.resize(a.astype(np.float32), (w // SUPER, h // SUPER), interpolation=cv2.INTER_AREA)

    r = np.clip(down(da) / FIELD_RANGE_M, 0, 1)
    g = np.clip(down(dd) / FIELD_RANGE_M, 0, 1)
    # B packs two fields that never overlap: 0.5 + jn / 2 near a road node, 0.5 - (1 - endk) / 2
    # past a dead end (ground_hlsl.GROUND_HLSL unpacks both).
    b = np.clip(0.5 + 0.5 * down(jn) - 0.5 * (1.0 - down(endk)), 0, 1)
    a = np.clip((down(sd) + 4.0) / 8.0, 0, 1)
    rgba = np.stack([r, g, b, a], -1)
    out16 = np.rint(rgba * 65535).astype(np.uint16)
    cv2.imwrite(str(OUT / "road_field.png"), cv2.cvtColor(out16, cv2.COLOR_RGBA2BGRA))

    cells = np.zeros((CELLS, CELLS, 4), np.uint8)
    cells[..., 3] = 255
    for k, (lo, hi) in enumerate(rects, 1):
        along_y = (hi[0] - lo[0]) > (hi[1] - lo[1])         # long side north-south
        sel = ids == k
        cells[sel, 0] = 255 if along_y else 0
        cells[sel, 1] = (k * 97) % 251
    Image.fromarray(cells, "RGBA").save(OUT / "plough_cells.png")

    prev = np.stack([np.clip(1 - (down(da) - ASPHALT_HALF_M), 0, 1),
                     np.clip(1 - (down(dd) - DIRT_HALF_M), 0, 1),
                     (down(sd) > 0).astype(float)], -1)
    Image.fromarray((prev[::4, ::4] * 255).astype(np.uint8)).save(OUT / "road_field_preview.png")
    meta = {"px_cm": FIELD_PX_CM, "origin_cm": FIELD_ORIGIN_CM, "size_cm": FIELD_SIZE_CM,
            "range_m": FIELD_RANGE_M, "cell0_tiles": CELL0, "cells": CELLS, "fields": len(rects),
            "resolution": [w // SUPER, h // SUPER]}
    (OUT / "road_field.json").write_text(json.dumps(meta, indent=1))
    print(meta)


if __name__ == "__main__":
    main()
