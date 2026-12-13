#!/usr/bin/env python3
"""Rebuild the bare late-autumn bushes and bare tree crowns of the River prototype.

The Godot libraries (read only) draw every bush and bare crown with dozens to hundreds of
camera-facing cards, each a top-down render of one branch with twigs, berries and fruit. From the
game camera that is a noisy pile of 1-2 px specks, and up close the cards swing with the view. This
keeps each library GLB as it is except for the target meshes, whose crowns become a few FIXED cards
with twig-fan sprites (sprites.py), laid out like the reed sheaves the owner approved:

  bush  -> 16-32 fan cards over the old crown's dome, neighbours crossed, each leaning out along
           the line from the root (twigs radiate from the base), inner and lower cards on darker
           sprites; no bark tubes (they were the pile of sticks);
  tree  -> the old card centres clustered (k-means); per cluster a crossing pair of fans rooted on
           the trunk below it and reaching out over the cluster; trunk and limbs kept as they are.

Fixed cards carry TEXCOORD_1 = (1e-4, 0) like the reeds, so M_FoliageCard treats them as foliage
(mask, sway, tone) without turning them to the camera. The new sprites go into atlas cells that no
kept geometry uses (128 x 256 slots); the "_fallen" variants (not placed in the prototype) are remapped onto them.

usage: build.py [--out DIR]   -> DIR/<library>.glb + .png (default Tools/out/glb_bare), report.json
"""
import argparse
import json
import math
import os
import random
import re
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glb_io  # noqa: E402
import sprites  # noqa: E402

GODOT = "/home/naik/Dev/AdvanceProtocol/assets/props"
TILE_M = 8.0
FIXED_UV2 = (1e-4, 0.0)

LIBS = {
    "bank_veg_late": dict(src=GODOT + "/vegetation/bank_veg_late.glb", cell=128),
    "meadow_veg_late": dict(src=GODOT + "/vegetation/meadow_veg_late.glb", cell=128),
    "yard_veg_late": dict(src=GODOT + "/vegetation/yard_veg_late.glb", cell=128),
    "forest_broadleaf_late": dict(src=GODOT + "/forest/forest_broadleaf_late.glb", cell=256),
}
BUSH = {"willow", "alder", "hawthorn", "dogrose", "lilac", "elder", "berry"}
TREE = {"oak", "pear", "wwillow", "apple", "cherry", "walnut", "birch", "foak"}
PAT = re.compile(r"^(?:bank_bush_(willow|alder)|meadow_(dogrose|hawthorn|oak|pear|willow)|"
                 r"yard_(lilac|elder|berry_row|apple|cherry|walnut))_\d\d(_fallen)?$|^(Birch|Oak)_[AB]$")


def kind_of(name):
    m = PAT.match(name)
    if not m:
        return None, False
    if m.group(5):
        return ("birch" if m.group(5) == "Birch" else "foak"), False
    k = m.group(1) or m.group(2) or m.group(3)
    if name.startswith("meadow_willow"):
        k = "wwillow"
    return {"berry_row": "berry"}.get(k, k), bool(m.group(4))


# --------------------------------------------------------------------------- geometry helpers

def components(tris, nverts):
    """Union-find over triangles sharing a vertex -> component id per triangle."""
    parent = list(range(nverts))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for t in tris:
        a = find(int(t[0]))
        for v in t[1:]:
            b = find(int(v))
            if a != b:
                parent[b] = a
    return np.array([find(int(t[0])) for t in tris]) if len(tris) else np.zeros(0, int)


def old_cards(a, tris, card_tri):
    """Card centres (tiles) and half sizes (tiles) of the camera-facing cards."""
    ct = tris[card_tri]
    comp = components(ct, len(a["POSITION"]))
    out = []
    for c in np.unique(comp):
        vs = np.unique(ct[comp == c])
        out.append((a["POSITION"][vs].mean(0), float(np.abs(a["TEXCOORD_1"][vs]).max())))
    return out


def proj_area(corners_list, pitch_deg, facing=False):
    """Mean on-screen area (m^2) of quads over all view yaws at one pitch (overdraw proxy)."""
    tot = 0.0
    p = math.radians(pitch_deg)
    for q in corners_list:
        q = np.asarray(q) * TILE_M
        n = np.cross(q[1] - q[0], q[3] - q[0])
        area = float(np.linalg.norm(n))
        if facing:
            tot += area
            continue
        n = n / max(area, 1e-9)
        acc = 0.0
        for k in range(24):
            y = 2 * math.pi * k / 24
            v = np.array([math.cos(p) * math.cos(y), math.sin(p), math.cos(p) * math.sin(y)])
            acc += abs(float(n @ v))
        tot += area * acc / 24
    return tot


def kmeans(pts, k, rng):
    k = max(1, min(k, len(pts)))
    cen = pts[rng.sample(range(len(pts)), k)].copy()
    for _ in range(30):
        d = ((pts[:, None, :] - cen[None]) ** 2).sum(-1)
        lab = d.argmin(1)
        for j in range(k):
            if (lab == j).any():
                cen[j] = pts[lab == j].mean(0)
    return cen, lab


# --------------------------------------------------------------------------- card emitters

class Cards:
    def __init__(self, id_lo):
        self.pos, self.nrm, self.uv, self.col, self.idx = [], [], [], [], []
        self.quads = []
        self.id_lo = id_lo

    def quad(self, corners, rect, tones, rng):
        """corners: 4 glTF points (tiles) for sprite (0,0),(1,0),(1,1),(0,1); rect: atlas uv rect."""
        corners = [np.asarray(c, np.float32) for c in corners]
        n = np.cross(corners[1] - corners[0], corners[3] - corners[0])
        n = n / max(np.linalg.norm(n), 1e-9)
        base = len(self.pos)
        pid = self.id_lo + 0.46 * rng.random()
        u0, v0, u1, v1 = rect
        for c, (s, t), tone in zip(corners, ((0, 0), (1, 0), (1, 1), (0, 1)), tones):
            self.pos.append(c)
            self.nrm.append(n)
            # glTF UV origin is the top-left of the image; sprite t = 0 is its bottom row.
            self.uv.append((u0 + s * (u1 - u0), v1 - t * (v1 - v0)))
            # Alpha 0 marks the bare twig cards for M_FoliageCard (no autumn hue): every other
            # foliage mesh has vertex alpha 1, while B already varies on the leafy crowns.
            self.col.append((tone, pid, 0.0, 0.0))
        self.idx += [base, base + 1, base + 2, base, base + 2, base + 3]
        self.quads.append(corners)


def fan_quad(base, side, up, w):
    """Card from its base midpoint: `side` a unit vector across the card, `up` the full sprite axis
    (base to top). Corners in sprite order (0,0),(1,0),(1,1),(0,1)."""
    side = np.asarray(side, np.float64) * w / 2
    return [base - side, base + side, base + side + up, base - side + up]


def axis_frame(axis):
    axis = axis / np.linalg.norm(axis)
    ref = np.array([0.0, 1.0, 0.0]) if abs(axis[1]) < 0.95 else np.array([1.0, 0.0, 0.0])
    s0 = np.cross(axis, ref)
    s0 /= np.linalg.norm(s0)
    return axis, s0, np.cross(axis, s0)


def fan_card(out, root, axis, length, width, turn, rects, tones, rng):
    """One fan card, base at root, turned `turn` rad about its own axis."""
    axis, s0, s1 = axis_frame(axis)
    side = s0 * math.cos(turn) + s1 * math.sin(turn)
    out.quad(fan_quad(root, side, axis * length, width), rects[rng.randrange(len(rects))], tones, rng)


def crossing_pair(out, root, axis, length, width, rects, tones, rng, spread):
    """Two fans turned ~90 deg apart about the axis, their roots `spread` apart: crossed at one
    point they read as an X from above (the "starfish" of an earlier pass)."""
    axis, s0, s1 = axis_frame(axis)
    th = rng.uniform(0, math.pi)
    for k in range(2):
        a = th + k * (math.pi / 2 + rng.gauss(0, 0.25))
        jit = rng.uniform(0, 2 * math.pi)
        r = root + (s0 * math.cos(jit) + s1 * math.sin(jit)) * spread * (0.5 + 0.5 * k)
        fan_card(out, r, axis, length * rng.uniform(0.9, 1.05), width, a, rects, tones, rng)


def split_fans(fans):
    """Sprites 0-1 are lit outer fans, 2-3 the darker inner ones (gain < 1, see run())."""
    return fans[:2], (fans[2:] or fans[:2])


def build_bush(name, cards_old, rects, out, rng):
    """Twig fans radiating from the root: 16-32 fan cards spread over the old crown's dome, each
    leaning out along the line from the root, neighbours crossed; the tips form a ragged dome, the
    inner and lower cards (darker sprites) fill the core, and the outer ones tilt toward the
    camera enough to read from above. Smaller than the crown, so no card outline spans the bush."""
    P = np.array([c for c, _ in cards_old])
    half = np.array([h for _, h in cards_old])
    cx, cz = float(np.median(P[:, 0])), float(np.median(P[:, 2]))
    mh = float(half.mean())
    rx = float(np.percentile(np.abs(P[:, 0] - cx), 90)) + 0.55 * mh
    rz = float(np.percentile(np.abs(P[:, 2] - cz), 90)) + 0.55 * mh
    top = float(np.percentile(P[:, 1] + 0.55 * half, 95))
    # Lean: where the upper crown sits relative to the root (willow_03, lilac_03 lean).
    upper = P[P[:, 1] > np.median(P[:, 1])]
    lean = np.array([(upper[:, 0].mean() - cx) / max(top, 1e-6), 0.0, (upper[:, 2].mean() - cz) / max(top, 1e-6)])
    lit, dark = split_fans(rects["fan"])
    rx_m, rz_m = rx * TILE_M, rz * TILE_M
    n = int(min(32, max(16, round(14 + 10 * rx_m * rz_m))))
    up = np.array([0.0, 1.0, 0.0])
    origin = np.array([cx, -0.15 / TILE_M, cz])
    ry = top * 0.5
    centre = np.array([cx, ry, cz]) + lean * ry
    az0 = rng.uniform(0, 2 * math.pi)
    turn0 = rng.uniform(0, math.pi)
    for i in range(n):
        # Golden-angle azimuths: even cover without a visible pattern.
        az = az0 + i * 2.39996 + rng.gauss(0, 0.25)
        el = math.radians(rng.uniform(5, 80))
        rf = rng.uniform(0.45, 0.9)
        p = centre + np.array([math.cos(el) * math.cos(az) * rx, math.sin(el) * ry, math.cos(el) * math.sin(az) * rz]) * rf
        hfrac = p[1] / max(top, 1e-6)
        # Mostly upright: leaning further out, the outer fans showed their faces from above like
        # petals around the centre.
        axis = (p - origin) / np.linalg.norm(p - origin) * 0.45 + up * 0.55
        axis /= np.linalg.norm(axis)
        L = top * rng.uniform(0.5, 0.68)
        root = p - axis * L * 0.5
        if root[1] < -0.2 / TILE_M:
            root = root + axis * ((-0.2 / TILE_M - root[1]) / max(axis[1], 0.2))
        inner = rf < 0.65 or hfrac < 0.35
        t_top = min(1.0, 0.6 + 0.4 * (0.5 * rf + 0.5 * hfrac) + 0.1)
        # Neighbours crossed (alternate 90 deg turns), as in the reed sheaf.
        fan_card(out, root, axis, L, L * rng.uniform(0.55, 0.7), turn0 + (i % 2) * math.pi / 2 + rng.gauss(0, 0.35),
                 dark if inner else lit, (0.55, 0.55, t_top, t_top), rng)
    return dict(cards=n, rx_m=rx_m, rz_m=rz_m, top_m=top * TILE_M)


def build_tree(name, cards_old, rects, out, rng, bark_top=0.0):
    """The old card centres clustered (k-means); each cluster becomes a crossing pair of fans rooted
    on the trunk below it and reaching to just above the cluster, so the fan's stems are the limbs,
    twigs radiate from them the way a bare crown grows, and the side clusters tilt toward the
    camera."""
    P = np.array([c for c, _ in cards_old], np.float64)
    half = np.array([h for _, h in cards_old])
    n = len(P)
    k = int(min(16, max(7, round(n / 34)))) if n > 60 else int(min(9, max(6, round(n / 3))))
    cen, lab = kmeans(P, k, rng)
    width = float(max(np.ptp(P[:, 0]), np.ptp(P[:, 2])) + 2 * half.mean())
    axis_xz = np.array([float(np.median(P[:, 0])), 0.0, float(np.median(P[:, 2]))])
    lit, dark = split_fans(rects["fan"])
    ylo, yhi = float(P[:, 1].min()), float(P[:, 1].max())
    up = np.array([0.0, 1.0, 0.0])
    pairs = 0
    for j in range(len(cen)):
        m = lab == j
        if not m.any():
            continue
        spread = math.sqrt(float(((P[m] - cen[j]) ** 2).sum(1).mean()))
        R = min(spread * 1.15 + 0.75 * float(half[m].mean()), 0.3 * width)
        R = max(R, 0.45 / TILE_M)
        hfrac = (cen[j][1] - ylo) / max(yhi - ylo, 1e-6)
        # Root the fan on the trunk (lower for the lower clusters), its stems are the limbs: a
        # crown of fans floating at the cluster centres read as an umbrella on a bare pole.
        root = axis_xz + up * max(ylo - 0.6 * R, cen[j][1] - 1.3 * R)
        tip = cen[j] + up * 0.6 * R
        if hfrac > 0.6 and float(np.linalg.norm((cen[j] - axis_xz)[[0, 2]])) < 0.25 * width:
            # The top clusters reach over the trunk's tip, or it pokes out of the crown as a spike.
            tip[1] = max(tip[1], bark_top + 0.5 / TILE_M)
        d = tip - root
        L = float(np.linalg.norm(d)) * rng.uniform(0.97, 1.05)
        axis = d / np.linalg.norm(d)
        root = root + (cen[j] - axis_xz) * np.array([1.0, 0.0, 1.0]) * 0.12
        out_r = float(np.linalg.norm((cen[j] - axis_xz)[[0, 2]])) / max(width / 2, 1e-6)
        inner = hfrac < 0.35 or (out_r < 0.35 and hfrac < 0.7)
        t_top = min(1.0, 0.75 + 0.25 * hfrac)
        crossing_pair(out, root, axis, L, min(L * rng.uniform(0.6, 0.72), 2.3 * R), dark if inner else lit,
                      (0.7, 0.7, t_top, t_top), rng, 0.35 * R)
        pairs += 1
    return dict(pairs=pairs, clusters=len(cen), crown_w_m=width * TILE_M)


# --------------------------------------------------------------------------- atlas

def used_cells(js, bin_, keep_tris_by_prim, W, cell):
    """Cells (row, col) touched by any kept triangle's UV box."""
    g = W // cell
    used = np.zeros((g, g), bool)
    for (mi, pi), tris in keep_tris_by_prim.items():
        prim = js["meshes"][mi]["primitives"][pi]
        uv = glb_io.accessor(js, bin_, prim["attributes"]["TEXCOORD_0"])
        for t in tris:
            q = uv[t]
            lo = np.clip(np.floor(q.min(0) * g + 1e-4).astype(int), 0, g - 1)
            hi = np.clip(np.floor(q.max(0) * g - 1e-4).astype(int), 0, g - 1)
            used[lo[1]:hi[1] + 1, lo[0]:hi[0] + 1] = True
    return used


SLOT_W, SLOT_H = 128, 256


def fan_slots(free, cell):
    """Top-left pixels of 128 x 256 sprite slots in the free cells: two vertically adjacent
    128 px cells, or half of a 256 px cell."""
    out = []
    if cell >= SLOT_H:
        for r, c in free:
            for k in range(cell // SLOT_W):
                out.append((c * cell + k * SLOT_W, r * cell))
        return out
    left = set(free)
    for r, c in sorted(free, key=lambda rc: (rc[1], rc[0])):
        if (r, c) in left and (r + 1, c) in left:
            left -= {(r, c), (r + 1, c)}
            out.append((c * cell, r * cell))
    return out


def run(out_dir):
    os.makedirs(out_dir, exist_ok=True)
    report = {}
    for lib, cfg in LIBS.items():
        js, bin_ = glb_io.read_glb(cfg["src"])
        img_name = js["images"][0]["uri"]
        atlas = np.array(Image.open(os.path.join(os.path.dirname(cfg["src"]), img_name)).convert("RGBA"))
        W = atlas.shape[0]
        cell = cfg["cell"]
        prims = {}
        keep = {}
        kinds = {}
        for mi, mesh in enumerate(js["meshes"]):
            kind, fallen = kind_of(mesh["name"])
            for pi, prim in enumerate(mesh["primitives"]):
                a = glb_io.read_prim(js, bin_, prim)
                prims[(mi, pi)] = a
                tris = a["indices"].reshape(-1, 3)
                if kind is None or prim.get("material", 0) != 0:
                    keep[(mi, pi)] = tris
                    continue
                kinds.setdefault(kind, set()).add(mesh["name"])
                card = np.abs(a["TEXCOORD_1"]).sum(1) > 0
                keep[(mi, pi)] = tris[~card[tris].all(1)]      # bark (fallen: twig heaps go)
        used = used_cells(js, bin_, keep, W, cell)
        free = [(r, c) for r in range(W // cell) for c in range(W // cell) if not used[r, c]]
        rects = {}
        new_atlas = atlas.copy()
        fill = atlas[..., :3][atlas[..., 3] > 128].mean(0) if (atlas[..., 3] > 128).any() else (90, 80, 70)
        for r, c in free:
            new_atlas[r * cell:(r + 1) * cell, c * cell:(c + 1) * cell] = (*[int(v) for v in fill], 0)
        slots = fan_slots(free, cell)
        # Up to four 128 x 256 fan sprites per species (the reed cell size), as many as fit.
        sprite_list = [(kind, s) for s in range(4) for kind in sorted(kinds)][:len(slots)]
        assert len(sprite_list) <= len(slots), "%s: %d sprites, %d slots" % (lib, len(sprite_list), len(slots))
        for (kind, seed), (x, y) in zip(sprite_list, slots):
            # Seeds 2-3 are the inner, shaded fans of a crown (split_fans).
            spr = sprites.fan(kind, seed, SLOT_W, SLOT_H, gain=1.0 if seed < 2 else 0.8, crown=kind in TREE)
            new_atlas[y:y + SLOT_H, x:x + SLOT_W] = spr
            inset = 0.5 / W
            rect = (x / W + inset, y / W + inset, (x + SLOT_W) / W - inset, (y + SLOT_H) / W - inset)
            rects.setdefault(kind, {}).setdefault("fan", []).append(rect)
        Image.fromarray(new_atlas, "RGBA").save(os.path.join(out_dir, img_name))
        # Meshes.
        w = glb_io.Writer(js)
        lib_rep = {}
        for mi, mesh in enumerate(js["meshes"]):
            kind, fallen = kind_of(mesh["name"])
            for pi, prim in enumerate(mesh["primitives"]):
                a = prims[(mi, pi)]
                if kind is None or prim.get("material", 0) != 0:
                    w.prim(prim, a)
                    continue
                rng = random.Random("bare|" + mesh["name"])
                tris = a["indices"].reshape(-1, 3)
                card = np.abs(a["TEXCOORD_1"]).sum(1) > 0
                card_tri = card[tris].all(1)
                if fallen:
                    # Unplaced crushed variant: keep its heap quads, show twig fans on them.
                    a2 = {k: v.copy() for k, v in a.items()}
                    ct = tris[card_tri]
                    comp = components(ct, len(a["POSITION"]))
                    cl = rects[kind]["fan"]
                    for n_, cid in enumerate(np.unique(comp)):
                        vs = np.unique(ct[comp == cid])
                        uv = a["TEXCOORD_0"][vs]
                        lo, hi = uv.min(0), uv.max(0)
                        rel = (uv - lo) / np.maximum(hi - lo, 1e-6)
                        u0, v0, u1, v1 = cl[n_ % len(cl)]
                        a2["TEXCOORD_0"][vs] = np.stack([u0 + rel[:, 0] * (u1 - u0), v0 + rel[:, 1] * (v1 - v0)], 1)
                    w.prim(prim, a2)
                    continue
                olds = old_cards(a, tris, card_tri)
                bark = tris[~card_tri]
                if kind in BUSH:
                    # No bark tubes on bushes: the fan sprites carry their own stems, and the
                    # tubes (thorny frame branches, stems poking out of the mass at angles) were
                    # most of the "pile of sticks" look.
                    bark = bark[:0]
                old_col = a["COLOR_0"][card]
                id_lo = 0.02 if (len(old_col) and old_col[:, 1].mean() < 0.5 and kind not in ("birch", "foak")) else 0.52
                cards = Cards(id_lo)
                if kind in BUSH:
                    info = build_bush(mesh["name"], olds, rects[kind], cards, rng)
                else:
                    bark_top = float(a["POSITION"][np.unique(bark), 1].max()) if len(bark) else 0.0
                    info = build_tree(mesh["name"], olds, rects[kind], cards, rng, bark_top)
                # Assemble: kept bark vertices (re-indexed) + new card vertices.
                vs = np.unique(bark) if len(bark) else np.zeros(0, int)
                remap = -np.ones(len(a["POSITION"]), int)
                remap[vs] = np.arange(len(vs))
                nb = len(vs)
                out = {
                    "POSITION": np.concatenate([a["POSITION"][vs], np.array(cards.pos, np.float32).reshape(-1, 3)]),
                    "NORMAL": np.concatenate([a["NORMAL"][vs], np.array(cards.nrm, np.float32).reshape(-1, 3)]),
                    "TEXCOORD_0": np.concatenate([a["TEXCOORD_0"][vs], np.array(cards.uv, np.float32).reshape(-1, 2)]),
                    "TEXCOORD_1": np.concatenate([a["TEXCOORD_1"][vs], np.tile(np.array(FIXED_UV2, np.float32), (len(cards.pos), 1))]),
                    "COLOR_0": np.concatenate([a["COLOR_0"][vs], np.array(cards.col, np.float32).reshape(-1, 4)]),
                    "indices": np.concatenate([remap[bark].reshape(-1), np.array(cards.idx, int) + nb]).astype(np.uint32),
                }
                w.prim(prim, out)
                old_quads = []
                for c, hs in olds:
                    old_quads.append([c + np.array([-hs, -hs, 0]), c + np.array([hs, -hs, 0]),
                                      c + np.array([hs, hs, 0]), c + np.array([-hs, hs, 0])])
                lib_rep[mesh["name"]] = dict(
                    kind=kind, tris_before=int(len(tris)), tris_after=int(len(out["indices"]) // 3),
                    cards_before=len(olds), cards_after=len(cards.quads),
                    bark_tris_before=int((~card_tri).sum()), bark_tris_after=int(len(bark)),
                    overdraw_m2_before={p: round(proj_area(old_quads, p, facing=True), 1) for p in (38, 55)},
                    overdraw_m2_after={p: round(proj_area(cards.quads, p), 1) for p in (38, 55)}, **info)
        w.write(os.path.join(out_dir, lib + ".glb"))
        report[lib] = dict(free_cells=len(free), sprites=len(sprite_list), cell=cell, meshes=lib_rep)
        print("%s: %d sprites in %d free cells" % (lib, len(sprite_list), len(free)))
        for n_, r in sorted(lib_rep.items()):
            print("  %-22s tris %5d -> %4d  cards %4d -> %3d  overdraw38 %7.1f -> %6.1f m2" % (
                n_, r["tris_before"], r["tris_after"], r["cards_before"], r["cards_after"],
                r["overdraw_m2_before"][38], r["overdraw_m2_after"][38]))
    with open(os.path.join(out_dir, "report.json"), "w") as fh:
        json.dump(report, fh, indent=1)
    return report


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(os.path.dirname(HERE), "out", "glb_bare"))
    run(ap.parse_args().out)
