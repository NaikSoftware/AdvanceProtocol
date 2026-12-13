#!/usr/bin/env python3
"""Ground occlusion and river depth for the phone build, from the height fields of
phone_height_bake.py (offline, no editor).

Writes Tools/out/phone_ground/:
  T_PhoneGround_C.png    base colour (phone_ground_stitch.py) with the sky occlusion in alpha and a
                         wet, darker band along the waterline
  T_PhoneRiverDepth.png  water depth below the river surface, 0..DEPTH_RANGE_CM -> 0..255,
                         2048 px over the board (M_PhoneWater: deep-water colour, bank murk, foam)
  ao_preview.png         the occlusion alone, for checking

Why: the phone has no Lumen and its sky light is a uniform cubemap, so nothing grounds a house, a
tree group, a fence or a ditch. The desktop gets that from Lumen sky occlusion. Here a horizon-based
occlusion over the prop height field (houses, trees, bushes, fences, bridges, wreck) is evaluated
at the bare ground, plus a canopy term where something covers the ground from straight above.
The material puts it into the Ambient Occlusion pin, which on mobile scales only the sky light,
so the sun and its CSM shadows stay as they are.

Pixel layout: row = (X1 - X) / SIZE * N, column = (Y - Y0) / SIZE * N (phone_ground_stitch.py).
"""
import math
import os
import sys

os.environ.setdefault("OPENCV_IO_ENABLE_OPENEXR", "1")
import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

Image.MAX_IMAGE_PIXELS = None
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
D = os.path.join(os.path.dirname(HERE), "out", "phone_ground")
T = os.path.join(D, "height_tiles")
TILES = 4
X0, Y0, SIZE = -10000.0, -10000.0, 40000.0
CAM_Z = 3000.0                     # phone_height_bake.CAM_Z
WATER_DROP_CM = 40.0               # build_level.WATER_DROP_CM
DEPTH_RANGE_CM = 200.0
DIRS = 16
STEPS_CM = (12, 25, 45, 70, 100, 150, 210, 300, 420, 600, 850)
AO_STRENGTH = float(os.environ.get("PHONE_AO_STRENGTH", "1.0"))
AO_MIN = float(os.environ.get("PHONE_AO_MIN", "0.3"))
AO_GAMMA = float(os.environ.get("PHONE_AO_GAMMA", "0.8"))
WET_BAND_CM = 45.0                 # ground this far above the water reads wet
WET_DARK = 0.62                    # base colour multiplier at the waterline


def tile(mode, i, j):
    a = cv2.imread(os.path.join(T, "h_%s_x%d_y%d.exr" % (mode, i, j)), cv2.IMREAD_UNCHANGED)
    return CAM_Z - a[..., 2].astype(np.float32)          # BGR(A): depth is in R


def stitch(mode):
    rows = []
    for i in reversed(range(TILES)):
        rows.append(np.concatenate([tile(mode, i, j) for j in range(TILES)], axis=1))
    return np.concatenate(rows, axis=0)


def shift(a, dy, dx):
    """a sampled at (row + dy, col + dx), edge clamped."""
    n, m = a.shape
    ys = np.clip(np.arange(n) + dy, 0, n - 1)
    xs = np.clip(np.arange(m) + dx, 0, m - 1)
    return a[ys][:, xs]


def occlusion(h_ground, h_occ, px_cm):
    """Cosine-weighted sky visibility of the ground under a uniform sky, from the horizon in DIRS
    directions: a slice whose horizon stands at elevation e passes cos^2(e) of its light."""
    vis = np.zeros_like(h_ground)
    for k in range(DIRS):
        a = 2.0 * math.pi * (k + 0.5) / DIRS
        dy, dx = math.sin(a), math.cos(a)
        tan_max = np.zeros_like(h_ground)
        for s in STEPS_CM:
            r = s / px_cm
            if r < 0.7:
                continue
            o = shift(h_occ, int(round(dy * r)), int(round(dx * r)))
            np.maximum(tan_max, (o - h_ground - 8.0) / s, out=tan_max)
        vis += 1.0 / (1.0 + tan_max * tan_max)          # cos^2(atan t)
    vis /= DIRS
    # Something straight above (a crown, a bridge deck): the zenith, the brightest part of an
    # overcast sky, is gone. Tree cards let some through.
    cover = np.clip((h_occ - h_ground - 40.0) / 150.0, 0.0, 1.0)
    cover = cv2.GaussianBlur(cover, (0, 0), 1.5)
    vis *= 1.0 - 0.55 * cover
    return vis


def water_surface(n):
    """Water surface height per pixel near the river (NaN elsewhere): the river spline drawn as
    wide segments carrying its height."""
    import river_common as rc
    pts = rc.load_river_points()["points"]
    zs = np.full((n, n), np.nan, np.float32)
    s = n / SIZE

    def px(p):
        return (int(round((p["y_cm"] - Y0) * s)), int(round((X0 + SIZE - p["x_cm"]) * s)))
    for a, b in zip(pts[:-1], pts[1:]):
        z = 0.5 * (a["z_cm"] + b["z_cm"]) - WATER_DROP_CM
        w = int(round((max(a["width_cm"], b["width_cm"]) + 1600.0) * s))
        cv2.line(zs, px(a), px(b), float(z), thickness=max(w, 1))
    return zs


def main():
    h_land = stitch("land")
    h_all = np.maximum(stitch("all"), h_land)
    n = h_land.shape[0]
    px_cm = SIZE / n
    print("height fields", h_land.shape, "land z %.0f..%.0f" % (h_land.min(), h_land.max()), flush=True)
    cache = os.path.join(D, "vis_cache.npy")
    if os.path.exists(cache) and os.environ.get("PHONE_AO_RECOMPUTE") != "1":
        vis = np.load(cache)
    else:
        vis = occlusion(h_land, h_all, px_cm)
        vis = cv2.GaussianBlur(vis, (0, 0), 1.0)
        np.save(cache, vis)
    # A height field sees a crown as a solid column down to the ground, so under trees the
    # horizon closes completely; real crowns let the side light in underneath. Floor and ease.
    ao = AO_MIN + (1.0 - AO_MIN) * np.power(np.clip(vis, 0.0, 1.0), AO_GAMMA)
    ao = np.clip(1.0 - AO_STRENGTH * (1.0 - ao), 0.0, 1.0)
    Image.fromarray((ao * 255 + 0.5).astype(np.uint8)).save(os.path.join(D, "ao_preview.png"))
    print("ao mean %.3f p5 %.3f" % (ao.mean(), np.percentile(ao, 5)), flush=True)

    wz = water_surface(n)
    depth = np.where(np.isnan(wz), 0.0, wz - h_land).astype(np.float32)
    dimg = np.clip(depth / DEPTH_RANGE_CM, 0, 1)
    d2 = cv2.resize(dimg, (2048, 2048), interpolation=cv2.INTER_AREA)
    Image.fromarray((d2 * 255 + 0.5).astype(np.uint8)).save(os.path.join(D, "T_PhoneRiverDepth.png"))

    # Wet band: ground just above the waterline darkens (soaked soil), most at the water.
    above = np.where(np.isnan(wz), 1e4, h_land - wz)
    wet = np.clip(1.0 - above / WET_BAND_CM, 0.0, 1.0) * (above > -30.0)
    wet = cv2.GaussianBlur(wet.astype(np.float32), (0, 0), 2.0)

    c = np.asarray(Image.open(os.path.join(D, "T_PhoneGround_C.png")).convert("RGB"))
    big = c.shape[0]
    up = lambda a: cv2.resize(a, (big, big), interpolation=cv2.INTER_LINEAR)  # noqa: E731
    wet_b = up(wet)
    cf = c.astype(np.float32) * (1.0 - (1.0 - WET_DARK) * wet_b)[..., None]
    a8 = (np.clip(up(ao), 0, 1) * 255 + 0.5).astype(np.uint8)
    rgba = np.dstack([np.clip(cf + 0.5, 0, 255).astype(np.uint8), a8])
    Image.fromarray(rgba, "RGBA").save(os.path.join(D, "T_PhoneGround_CA.png"))
    print("wrote", D, flush=True)


if __name__ == "__main__":
    main()
