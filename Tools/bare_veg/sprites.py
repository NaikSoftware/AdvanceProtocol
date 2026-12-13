"""Twig-fan sprites for bare late-autumn bushes and tree crowns (numpy + Pillow, no Blender).

Why not the Godot sprites: those are top-down renders of one procedural branch with twigs, berries
and fruit, at chaotic angles on camera-facing cards; from the game camera every twig and berry is a
1-2 px speck. Why not a soft "mass" sprite either: the first rebuild drew each card as one big blob
of twig density, and in the engine every card read as one cut-out outline (cabbage leaves, palm
fronds, mushrooms).

These follow the reeds the owner approved: one sprite is one stem group seen from the side, a
1:2 fan of fine strokes from a narrow base, painted at 4x and box downsampled. Many strokes
pack into a dense, darker core and thin out to light, sparse tips at the ragged rim. The ALPHA is
the strokes themselves, filled solid only where they pack: up close it reads as twigs; at the game
zooms the mips average it to a soft mass with a ragged rim, so the far look comes from stroke
density, not from any 1-2 px detail. The lower 40 % sits in the bush's own shade.

    fan(kind, seed, w=128, h=256, gain=1.0, crown=False) -> RGBA uint8 (h x w), base at the
        bottom-centre; gain < 1 for the inner, shaded cards; crown=True for the ovoid tree-limb shape
"""
import math
import random

import numpy as np
from PIL import Image, ImageDraw

SS = 4                 # supersampling factor
CLIP = 0.33            # M_FoliageCard opacity_mask_clip_value

# Twig colour per species, sRGB 0-1: (inner/base, outer tips). Late autumn, leafless.
_RAW = {
    "willow": ((0.36, 0.30, 0.19), (0.56, 0.45, 0.25)),    # olive-ochre withies
    "alder": ((0.25, 0.22, 0.20), (0.42, 0.35, 0.31)),     # dark grey-brown, purplish tips
    "hawthorn": ((0.27, 0.22, 0.19), (0.45, 0.36, 0.30)),
    "dogrose": ((0.31, 0.19, 0.15), (0.52, 0.32, 0.23)),   # red-brown canes
    "lilac": ((0.30, 0.28, 0.25), (0.47, 0.43, 0.37)),     # grey
    "elder": ((0.32, 0.29, 0.24), (0.50, 0.45, 0.36)),     # pale grey-brown
    "berry": ((0.29, 0.24, 0.19), (0.46, 0.38, 0.29)),
    "oak": ((0.28, 0.25, 0.22), (0.46, 0.41, 0.35)),
    "pear": ((0.27, 0.24, 0.22), (0.44, 0.39, 0.34)),
    "wwillow": ((0.34, 0.29, 0.19), (0.54, 0.44, 0.26)),
    "apple": ((0.28, 0.25, 0.22), (0.45, 0.40, 0.34)),
    "cherry": ((0.29, 0.21, 0.19), (0.47, 0.33, 0.29)),
    "walnut": ((0.32, 0.30, 0.27), (0.50, 0.47, 0.41)),
    "birch": ((0.27, 0.20, 0.19), (0.45, 0.33, 0.30)),     # purple-brown birch twig haze
    "foak": ((0.28, 0.25, 0.22), (0.45, 0.40, 0.34)),
}

# Overall gain on the palette: at 1.35 the bushes read pale grey next to the reeds at zoom 6,
# at 1.0 near-black.
BRIGHT = 1.15


def _scale(c, k):
    return tuple(min(1.0, v * k) for v in c)


def _desat(c, k=0.45):
    g = sum(c) / 3.0
    return tuple(g + (v - g) * (1 - k) for v in c)


# Bare twigs are a grey haze with a hint of the species' hue: the raw hues above read as orange,
# yellow or red blobs, so they lose 45 % of their saturation.
PALETTE = {k: (_scale(_desat(a), BRIGHT), _scale(_desat(b), BRIGHT)) for k, (a, b) in _RAW.items()}


def _blur(a, sigma):
    """Gaussian approximated by three box blurs (separable, edge-clamped)."""
    if sigma <= 0.3:
        return a
    r = max(1, int(round(math.sqrt(12.0 * sigma * sigma / 3.0 + 1.0) / 2.0)))
    out = a.astype(np.float32)
    for axis in (0, 1):
        for _ in range(3):
            pad = [(0, 0)] * out.ndim
            pad[axis] = (r + 1, r)
            p = np.pad(out, pad, mode="edge")
            c = np.cumsum(p, axis=axis)
            hi = np.take(c, np.arange(2 * r + 1, c.shape[axis]), axis=axis)
            lo = np.take(c, np.arange(0, c.shape[axis] - 2 * r - 1), axis=axis)
            out = (hi - lo) / (2 * r + 1)
    return out


def _smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def _value_noise(rng, h, w, res):
    """Smooth 2D value noise (h x w), about res features across the width."""
    rh = max(2, int(round(res * h / w)))
    g = np.array([[rng.random() for _ in range(res + 1)] for _ in range(rh + 1)], np.float32)
    im = Image.fromarray((g * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    return np.asarray(im, np.float32) / 255.0


class _Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.cov = Image.new("L", (w, h), 0)
        self.col = Image.new("RGB", (w, h), (0, 0, 0))
        self.dc = ImageDraw.Draw(self.cov)
        self.dr = ImageDraw.Draw(self.col)

    def stroke(self, a, b, w, rgb):
        w = max(1, int(round(w)))
        c = tuple(int(255 * min(max(v, 0.0), 1.0)) for v in rgb)
        self.dc.line([a, b], fill=255, width=w)
        self.dr.line([a, b], fill=c, width=w)
        if w > 2:
            r = w / 2.0
            for p in (a, b):
                self.dc.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=255)
                self.dr.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=c)


# The finest twig: 1.4 output texels. Thinner strokes fall under the alpha clip after the
# downsample and flicker in and out as the card sways.
MIN_W = SS * 1.4


def _grow(cv, rng, inside, p, ang, length, width, level, max_level, colour):
    """One branch as a gently bent 3-step polyline, then 2-3 children; stops outside the envelope."""
    pts = [p]
    a = ang
    for _ in range(3):
        a += rng.gauss(0, 0.1)
        pts.append((pts[-1][0] + math.sin(a) * length / 3, pts[-1][1] - math.cos(a) * length / 3))
    tone = colour(pts[-1], level)
    for s, e in zip(pts, pts[1:]):
        cv.stroke(s, e, max(width, MIN_W), tone)
    end = pts[-1]
    if level >= max_level or not inside(end, rng):
        return
    kids = 2 if rng.random() < 0.7 else 3
    for k in range(kids):
        spread = rng.uniform(0.18, 0.5) * (1 if k % 2 == 0 else -1)
        if kids == 3 and k == 2:
            spread = rng.gauss(0, 0.1)
        # Light pulls the twigs up: children bend a little back toward vertical.
        na = a + spread
        na -= 0.18 * math.sin(na)
        _grow(cv, rng, inside, end, na, length * rng.uniform(0.68, 0.82), width * 0.7, level + 1,
              max_level, colour)


def _lobes(rng, k, lo, hi):
    bumps = [rng.uniform(lo, hi) for _ in range(k)]

    def env(t):            # t in [0, 1] across the sprite
        x = t * (k - 1)
        i = min(int(x), k - 2)
        f = x - i
        f = f * f * (3 - 2 * f)
        return bumps[i] * (1 - f) + bumps[i + 1] * f
    return env


def fan(kind, seed, w=128, h=256, gain=1.0, crown=False):
    """Stems from the side: 3-4 groups of 2-3 stems from a narrow base, branching up into a vase
    with a ragged top, each group in its own lane with a gap to the next."""
    rng = random.Random("fan|%s|%d" % (kind, seed))
    W, H = w * SS, h * SS
    cv = _Canvas(W, H)
    base_rgb, tip_rgb = (_scale(c, gain) for c in PALETTE[kind])
    cx, by = W * 0.5, H * 0.995
    # Many narrow lobes and twigs stopping at uneven heights: a smooth arc at the top of each card
    # read as a mushroom cap from the game camera.
    top = _lobes(rng, 13, 0.72, 0.98)

    def half_w(yf):
        """Envelope half-width (fraction of the half sprite) at height yf."""
        if crown:
            # Tree limb: full width from a fifth of the height, rounded at the top as well, so
            # fans rooted on a trunk build an ovoid crown, not an umbrella.
            return (0.3 + 0.7 * min(1.0, yf / 0.22) ** 0.6) * (1.0 - 0.35 * max(0.0, yf - 0.65) / 0.35)
        # Vase: narrow at the base, full width from about half-height.
        return 0.3 + 0.7 * min(1.0, yf / 0.45) ** 0.7

    def inside(p, r):
        xn = (p[0] - cx) / (W * 0.48)           # -1..1
        yf = (by - p[1]) / H                    # 0 at the base, 1 at the top edge
        if abs(xn) > 0.98:
            return False
        ceil = top((xn + 1) / 2) * (1.0 - 0.3 * xn * xn)
        return abs(xn) < half_w(yf) * r.uniform(0.8, 1.0) and yf < ceil * r.uniform(0.66, 1.0)

    def colour(p, level):
        # Base colour low and on thick stems, tip colour on the fine outer twigs.
        yf = (by - p[1]) / H
        t = min(1.0, 0.11 * level + 0.35 * yf)
        j = rng.uniform(0.82, 1.15)
        return [(b + (u - b) * t) * j for b, u in zip(base_rgb, tip_rgb)]

    n_stems = rng.randint(5, 8)
    for i in range(n_stems):
        x = cx + rng.gauss(0, W * 0.035)
        ang = (i / max(n_stems - 1, 1) - 0.5) * (1.3 if crown else 0.7) + rng.gauss(0, 0.12)
        _grow(cv, rng, inside, (x, by), ang, H * rng.uniform(0.17, 0.23), SS * 2.6, 0, 6, colour)

    cov = np.asarray(cv.cov, np.float32) / 255.0
    col = np.asarray(cv.col, np.float32) / 255.0
    # Gaps between twig groups, fanning up from the root to the rim, with ragged edges: without
    # them the mipped card is one solid lollipop and each card reads as a plate at zoom 6; with
    # them it breaks into tufts like the reed streaks.
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    yf = (by - yy) / H
    hw = np.vectorize(half_w)(np.linspace(1.0, 0.0, H, dtype=np.float32))[:, None]
    u = (xx - cx) / (W * 0.48) / np.maximum(hw, 1e-3)
    k = rng.choice((3, 3, 4))
    wob = (_value_noise(rng, H, W, max(6, w // 10)) - 0.5) * 0.16
    keep = np.ones((H, W), np.float32)
    for g in range(1, k):
        gc = -1.0 + 2.0 * g / k + rng.gauss(0, 0.06)
        gw = rng.uniform(0.09, 0.13)
        keep *= _smooth(gw * 0.6, gw, np.abs(u + wob - gc))
    keep = 1.0 - (1.0 - keep) * _smooth(0.25, 0.5, yf)
    cov = cov * keep
    # Local stroke density at ~3 output texels: where strokes pack, the gaps between them fill
    # (a mass), where they are sparse the twigs stay single (a ragged, see-through rim).
    dens = _blur(cov, SS * 3.0)
    alpha = np.maximum(cov, _smooth(0.68, 0.92, dens))
    # Tone: sparse rim light (tip colour), packed core darker, strokes keep their own colour.
    t = _smooth(0.15, 0.6, _blur(cov, SS * 6.0))[..., None]
    tone = np.array(tip_rgb, np.float32) * (1 - t) + np.array(base_rgb, np.float32) * t
    tone *= (1.0 - 0.2 * _smooth(0.5, 0.8, dens))[..., None]
    scol = _blur(col * cov[..., None], SS * 0.6) / np.maximum(_blur(cov, SS * 0.6)[..., None], 1e-3)
    rgb = np.where(cov[..., None] > 0.01, tone * 0.55 + scol * 0.45, tone)
    rgb *= (0.9 + 0.2 * _value_noise(rng, H, W, max(8, w // 4)))[..., None]
    # The lower 40 % in the bush's own shade, like the reeds.
    yf = np.linspace(1.0, 0.0, H, dtype=np.float32)[:, None] * np.ones((1, W), np.float32)
    rgb *= (0.62 + 0.38 * _smooth(0.05, 0.42, yf))[..., None]
    return _pack(rgb, alpha, w, h)


def _pack(rgb, alpha, w, h):
    """Premultiplied box downsample, colour bled into transparent texels, clear 1-texel border."""
    out = np.dstack([np.clip(rgb, 0, 1), np.clip(alpha, 0, 1)])
    pm = out.copy()
    pm[..., :3] *= pm[..., 3:4]
    small = pm.reshape(h, SS, w, SS, 4).mean(axis=(1, 3))
    a = small[..., 3]
    rgb = small[..., :3] / np.maximum(a[..., None], 1e-4)
    # Bleed colour into transparent texels: mips and bilinear never pull in black.
    wgt = (a > 0.05).astype(np.float32)
    acc, wacc = rgb * wgt[..., None], wgt
    filled = rgb.copy()
    for s in (1, 2, 4, 8, 16):
        b = _blur(wacc, s)
        c = _blur(acc, s) / np.maximum(b[..., None], 1e-4)
        hole = (wgt < 0.5) & (b > 1e-3)
        filled[hole] = c[hole]
        wgt = np.maximum(wgt, (b > 1e-3).astype(np.float32))
        acc, wacc = filled * wgt[..., None], wgt
    res = np.dstack([filled, a])
    # One clear texel at the slot edge: neighbours in the atlas never bleed in.
    res[0, :, 3] = res[-1, :, 3] = res[:, 0, 3] = res[:, -1, 3] = 0.0
    return (np.clip(res, 0, 1) * 255 + 0.5).astype(np.uint8)


def coverage_report(rgba):
    """Opaque fraction at the clip, at mip 0 and box mips 2x/4x/8x (the far zooms)."""
    a = rgba[..., 3].astype(np.float32) / 255.0
    out = []
    for f in (1, 2, 4, 8):
        h, w = a.shape[0] // f, a.shape[1] // f
        m = a[:h * f, :w * f].reshape(h, f, w, f).mean(axis=(1, 3))
        out.append(round(float((m >= CLIP).mean()), 3))
    return out
