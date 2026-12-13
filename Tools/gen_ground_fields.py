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
                   B = junction proximity: 1 within NODE_INNER tiles of a road node, 0 at NODE_REACH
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


def centre_distance(roads, surface, shape, px_cm):
    """Euclidean distance (m) from every pixel to the nearest centre line of the given surface."""
    img = np.full(shape, 255, np.uint8)
    lines, spans_all, arcs = round_bends(roads, surface)
    for pts, spans in list(zip(lines, spans_all)) + [(a, []) for a in arcs]:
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
    dd = centre_distance(roads, "dirt", (h, w), px)

    xs = FIELD_ORIGIN_CM[0] + (np.arange(w) + 0.5) * px
    ys = FIELD_ORIGIN_CM[1] + (np.arange(h) + 0.5) * px
    X, Y = np.meshgrid(xs, ys)

    # Junction proximity: every node where two roads meet (Godot closes every node).
    jn = np.zeros((h, w), np.float32)
    for x, y, _z in data["junctions"]:
        d = np.hypot(X - x, Y - y) / TILE_CM
        jn = np.maximum(jn, 1.0 - np.clip((d - NODE_INNER) / (NODE_REACH - NODE_INNER), 0, 1))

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
    b = np.clip(down(jn), 0, 1)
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
