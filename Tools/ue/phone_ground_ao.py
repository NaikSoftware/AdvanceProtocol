#!/usr/bin/env python3
"""Ground occlusion and river depth for the phone build, from the height fields of
phone_height_bake.py (offline, no editor).

Writes Tools/out/phone_ground/:
  T_PhoneGround_C.png    base colour (phone_ground_stitch.py) with the sky occlusion in alpha and a
                         wet, darker band along the waterline
  T_PhoneRiverDepth.png  water depth below the river surface, 0..DEPTH_RANGE_CM -> 0..255,
                         2048 px over the board (M_PhoneWater: deep-water colour, bank murk, foam)
  ao_preview.png         the occlusion alone, for checking
  sun_preview.png        the baked sun shadow alone (white lit), multiplied into the base colour:
                         the phone draws no dynamic shadows, so every distance of the fly-over
                         shows the same shadows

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
AO_MIN = float(os.environ.get("PHONE_AO_MIN", "0.40"))   # 0.55 read flat (owner s56): desktop canopy p5 12-16, s56b 22-28
CONTACT_AO = float(os.environ.get("PHONE_CONTACT_AO", "0.28"))
CONTACT_SIGMA_PX = 6.0             # 0.6 m at 10 cm per pixel (1.5 m spread a haze onto the fields)
AO_GAMMA = float(os.environ.get("PHONE_AO_GAMMA", "1.0"))
WET_BAND_CM = 45.0                 # ground this far above the water reads wet
WET_DARK = 0.62                    # base colour multiplier at the waterline
# Baked sun shadow: the weak overcast sun of phone_map.PHONE_SUN (same env overrides), its light
# travelling toward yaw 15 deg, 42 deg down. SUN_SHADE is the base-colour multiplier in full shade:
# soft but clearly there (owner: overcast is not low contrast), with the sky occlusion.
SUN_PITCH = float(os.environ.get("PHONE_SUN_PITCH", "-42"))
SUN_YAW = float(os.environ.get("PHONE_SUN_YAW", "15"))
SUN_SHADE = float(os.environ.get("PHONE_SUN_SHADE", "0.55"))   # 0.75 read flat (owner s56)
# Owner (s54): "extra cast shadows on mobile although there is no sun, it is raining", and the shade
# under the trees read as black hard spots. The directional sun shadow is no longer baked (PHONE_SUN_CAST=1
# brings it back): the sun's share is taken away only straight under what covers the ground (crowns,
# decks, roofs), blurred over CANOPY_SIGMA_PX at 20 cm, so the shade sits under the trees, soft, with
# no direction.
SUN_CAST = os.environ.get("PHONE_SUN_CAST", "0") == "1"
CANOPY_SIGMA_PX = 8.0              # 1.6 m at 20 cm per pixel
CANOPY_MIN_CM = 250.0
AO_BLUR_PX = 10.0                  # 1 m at ~10 cm (was 3: the crown outlines stayed sharp)
WATER_SUN_SHADE = 0.6               # river surface multiplier in full shade (no own texture to keep)
SUN_SPREAD_DEG = 3.0               # overcast: a soft penumbra (5 rays)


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


def sun_shadow(h_ground, h_occ, px_cm):
    """Fraction of the sun each ground texel receives (1 lit, 0 shaded): a ray toward the sun is
    marched through the prop height field (houses, fences, poles, bridges, wreck, trees) and blocked
    where anything stands above it. Five slightly spread rays give a soft penumbra."""
    lit = np.zeros_like(h_ground)
    rays = [(0.0, 0.0), (SUN_SPREAD_DEG, 0.0), (-SUN_SPREAD_DEG, 0.0), (0.0, SUN_SPREAD_DEG), (0.0, -SUN_SPREAD_DEG)]
    steps = list(range(1, 26)) + list(range(26, 60, 2)) + list(range(60, 140, 4))   # px
    for dyaw, dpitch in rays:
        yaw = math.radians(SUN_YAW + dyaw)
        tan_e = math.tan(math.radians(-(SUN_PITCH + dpitch)))
        # Toward the sun is against the light: world (-cos yaw, -sin yaw). Rows run toward -X,
        # columns toward +Y.
        drow, dcol = math.cos(yaw), -math.sin(yaw)
        blocked = np.zeros(h_ground.shape, bool)
        for st in steps:
            o = shift(h_occ, int(round(drow * st)), int(round(dcol * st)))
            blocked |= o > h_ground + 15.0 + st * px_cm * tan_e
        lit += ~blocked
    return lit / len(rays)


# Bank reflection (T_PhoneRiverDepth B): mobile single-layer water has no screen-space reflection,
# so the dark mirror of the banks, bushes and trees that lines the desktop river (critic round 5)
# is baked. Seen from the fixed rig (yaw -135, pitch ~40-55 deg) the mirror image of anything on
# the bank lies on the water toward the camera (+X +Y), as far out as the object stands tall over
# the water times cot(pitch); a water pixel takes the tallest such occluder behind it. At the true
# cot(45 deg) = 1 the low banks gave a hairline (s41 bake: 0.6 % of the water); the desktop's
# rippled mirror smears it, so the reach is stretched.
# Owner (s54): "a light rim along the bank edge" and no reflections. The phone material now
# samples B at the ripple-distorted position as the mirror of the banks (river_water.py
# PhoneRiverSky), so B carries object shapes, not a band: the 2 m band along every bank is gone
# (it faded out right at the waterline, under the blur, and the bright shallows showed through),
# the reach follows the true cot(45 deg) more closely and the blur keeps the silhouettes.
REFL_STRETCH = 1.25
REFL_MAX_CM = 1400.0
BANK_BAND = 0.0
REFL_BLUR_PX = 0.7


def bank_reflection(hl2, ho2, wz_full, n):
    m = hl2.shape[0]
    px = SIZE / m
    wz = cv2.resize(np.nan_to_num(wz_full, nan=-1e4).astype(np.float32), (m, m), interpolation=cv2.INTER_NEAREST)
    # The spline is drawn as wide segments over the banks too: water is where it stands over the land.
    water = (wz > -1e3) & (wz > hl2 + 1.0)
    # Height over the nearest water level: the land pixels have no surface of their own; the
    # river's level is close to constant over a few metres, so dilate it out from the water.
    lvl = np.where(water, wz, -1e4).astype(np.float32)
    lvl = cv2.dilate(lvl, np.ones((3, 3), np.uint8), iterations=int(REFL_MAX_CM / px) + 2)
    rel = np.where(water, 0.0, np.clip(np.maximum(ho2, hl2) - lvl, 0.0, 1e4))
    out = np.zeros((m, m), np.float32)
    step = px * np.sqrt(2.0)          # one image diagonal: -X is row +, -Y is column -
    for k in range(1, int(REFL_MAX_CM / step) + 1):
        src = np.roll(np.roll(rel, -k, axis=0), k, axis=1)
        t = k * step
        out = np.maximum(out, np.clip((src * REFL_STRETCH - t) / 150.0, 0.0, 1.0) * (1.0 - t / REFL_MAX_CM) ** 0.5)
    # Plus a darker band along every bank, 2 m wide, the shore's own mirror at any angle: the
    # stretched occluder term alone did not show at z6 (critic s45: L70 against 72 off the bank).
    dist = cv2.distanceTransform(water.astype(np.uint8), cv2.DIST_L2, 5) * px
    out = np.maximum(out, BANK_BAND * np.clip(1.0 - dist / 250.0, 0.0, 1.0) ** 0.7)
    out = cv2.GaussianBlur(out * water, (0, 0), REFL_BLUR_PX)
    # Spread the mirror a few texels onto the land, so the rendered water's own outline, not the
    # mask's fade, ends it (a fade at the waterline let the light shallows through).
    out = np.maximum(out, cv2.dilate(out, np.ones((5, 5), np.uint8)) * (1.0 - water))
    print("bank reflection: water share %.3f, mean on water %.3f" % (water.mean(), out[water].mean()), flush=True)
    return np.clip(out, 0.0, 1.0)


# The river's mirror in colour (s57, T_PhoneRiverReflection, river plan step 4): the owner found no
# reflections on the phone river, where the desktop's Lumen mirrors the reeds, crowns, banks and
# bridges. Same projection as bank_reflection (seen from the rig, the mirror image of something of
# height h over the water lies ~h * cot(elevation) toward the camera), but front to back with
# colour: a water texel shows the first thing its mirrored ray meets, in the colour of that thing
# seen from above (the props' base colour, h_col tiles; the bank's from the ground bake). RGB sRGB,
# A coverage. A top view keeps crowns and banks; truss openings close up.
# s58 (owner go-ahead): the 14 m reach left the mirror a bank strip (4% of the water). The length
# of a reflection is h * cot(view elevation) per pixel, not per camera: the near rows of the z6-z12
# frames look down at ~40-55 degrees (cot ~0.8-1.2), the far rows graze at ~25 (cot ~2) and there
# the desktop mirrors the bank's reeds and bushes some metres out. So three marches, at cot 0.75,
# 1.2 and 2.0, and the water material blends them by its own view elevation. (s58 first try, two
# layers at cot 1.15 and 2.8 to 70 m: dark curtains half across the z6 upstream reach, 77 against
# the desktop's 92, and the owner found the close-up silhouettes the wrong size.)
MIRROR_LAYERS = ((0.75, 2500.0), (1.2, 3600.0), (2.0, 5000.0))   # (stretch = cot elevation, reach cm)
MIRROR_EDGE_CM = 60.0              # soft top edge of a reflected silhouette
MIRROR_PROP_MAX = 0.35
# A smooth dark lobe reads as a stain (Godot water, critic): the coverage is broken into streaks
# along the projection (the view direction), ~40 cm across, kept down to MIRROR_STREAK_FLOOR.
# The grazing layer only: up close the owner read them as strange stripes (s58); there the
# ripple-shifted sampling breaks the reflection instead.
MIRROR_STREAK_PX = 2.0
MIRROR_STREAK_FLOOR = 0.7


def stitch_col():
    rows = []
    for i in reversed(range(TILES)):
        rows.append(np.concatenate([cv2.imread(os.path.join(T, "h_col_x%d_y%d.exr" % (i, j)), cv2.IMREAD_UNCHANGED)[..., 2::-1]
                                    for j in range(TILES)], axis=1))
    return np.concatenate(rows, axis=0).astype(np.float32)


def mirror_streaks(m):
    """Streaks along the projection (texel (r, c) looks to (r + k, c - k), so r + c is constant
    along a streak): noise across it, slower noise along it."""
    rng = np.random.default_rng(58)
    across = cv2.GaussianBlur(rng.random((1, 2 * m)).astype(np.float32), (0, 0), MIRROR_STREAK_PX)[0]
    across = (across - across.min()) / (across.max() - across.min())
    r, c = np.mgrid[0:m, 0:m]
    st = across[r + c]
    along = cv2.resize(rng.random((m // 32, m // 32)).astype(np.float32), (m, m), interpolation=cv2.INTER_CUBIC)
    st = np.clip((st + 0.35 * (along - 0.5) - 0.22) / (0.6 - 0.22), 0.0, 1.0)
    st = st * st * (3.0 - 2.0 * st)
    return (MIRROR_STREAK_FLOOR + (1.0 - MIRROR_STREAK_FLOOR) * st).astype(np.float32)


def mirror_colour(hl2, ho2, wz_full, ground_srgb):
    """RGBA, all linear: R, G, B the coverage of the three layers, A 1 - sqrt(linear luma), one luma
    for all three (the alpha-weighted mean of what they hit)."""
    m = hl2.shape[0]
    px = SIZE / m
    col = stitch_col()
    col = cv2.resize(col, (m, m), interpolation=cv2.INTER_AREA)
    col = np.where(col <= 0.0031308, col * 12.92, 1.055 * np.power(np.clip(col, 0.0, 1.0), 1.0 / 2.4) - 0.055)
    # Seen from above the crowns and roofs are lit; in the mirror one sees their shaded sides and
    # undersides: capped at the withered bank's value (sRGB max 0.35), hue kept.
    prop = ((ho2 - hl2) > 30.0)[..., None]
    vraw = col.max(axis=2, keepdims=True)
    col = col * np.minimum(1.0, MIRROR_PROP_MAX / np.maximum(vraw, 1e-4))
    # Thin reeds and twigs average out against the capture's black background at 20 cm: where a
    # prop's colour came out near black, the bank's own colour, darkened.
    seen = (col.max(axis=2, keepdims=True) > 0.08)
    src_c = np.where(prop, np.where(seen, col, ground_srgb * 0.6), ground_srgb).astype(np.float32)
    # A truss is mostly air, but the top view fills it: light (steel) props block only a third of
    # the ray, so the s58 truss no longer mirrors as a solid dark block (the desktop's is light).
    vmax = vraw[..., 0]
    opac = np.where(prop[..., 0], 1.0 - 0.65 * np.clip((vmax - 0.30) / 0.25, 0.0, 1.0), 1.0).astype(np.float32)
    # One luma: the reflected things are all olive-brown, the material tints it (PhoneMirrorTint).
    src_l = (np.power(src_c, 2.2) @ np.array([0.2126, 0.7152, 0.0722], np.float32)).astype(np.float32)
    del col, src_c, vraw
    wz = cv2.resize(np.nan_to_num(wz_full, nan=-1e4).astype(np.float32), (m, m), interpolation=cv2.INTER_NEAREST)
    water = (wz > -1e3) & (wz > hl2 + 1.0)
    reach = max(r for _, r in MIRROR_LAYERS)
    lvl = np.where(water, wz, -1e4).astype(np.float32)
    lvl = cv2.dilate(lvl, np.ones((3, 3), np.uint8), iterations=int(reach / px) + 2)
    # Over the water too: a bridge deck stands over it (the riverbed under it gives 0).
    rel = np.clip(np.maximum(ho2, hl2) - lvl, 0.0, 1e4).astype(np.float32)
    streak = mirror_streaks(m)
    out = []
    sum_l = np.zeros((m, m), np.float32)
    sum_a = np.zeros((m, m), np.float32)
    step = px * np.sqrt(2.0)
    for li, (stretch, rmax) in enumerate(MIRROR_LAYERS):
        acc_a = np.zeros((m, m), np.float32)
        acc_l = np.zeros((m, m), np.float32)
        for k in range(1, int(rmax / step) + 1):
            sr = np.roll(np.roll(rel, -k, axis=0), k, axis=1)
            t = k * step
            cov = np.clip((sr * stretch - t) / MIRROR_EDGE_CM, 0.0, 1.0) * (1.0 - t / rmax) ** 0.5
            cov *= np.roll(np.roll(opac, -k, axis=0), k, axis=1)
            new = cov * (1.0 - acc_a)
            if not new.any():
                continue
            acc_l += new * np.roll(np.roll(src_l, -k, axis=0), k, axis=1)
            acc_a += new
        sum_l += acc_l
        sum_a += acc_a
        a = acc_a * water * (streak if li == len(MIRROR_LAYERS) - 1 else 1.0)
        a = cv2.GaussianBlur(a, (0, 0), REFL_BLUR_PX)
        # Onto the land a few texels, so the water outline ends the mirror (as bank_reflection).
        a = np.maximum(a, cv2.dilate(a, np.ones((5, 5), np.uint8)) * (1.0 - water))
        print("mirror x%.2f to %.0f m: coverage on water mean %.3f, >0.5 share %.3f" % (
            stretch, rmax / 100, a[water].mean(), (a[water] > 0.5).mean()), flush=True)
        out.append(np.clip(a, 0, 1))
    lum = cv2.GaussianBlur(sum_l, (0, 0), REFL_BLUR_PX) / np.maximum(cv2.GaussianBlur(sum_a, (0, 0), REFL_BLUR_PX), 1e-4)
    # UE's PNG import refills the colour of zero-alpha texels from their neighbours, which would
    # spill coverage into clean water: A holds 1 - sqrt luma, never 0.
    out.append(1.0 - np.sqrt(np.clip(lum, 0, 1)))
    return np.dstack(out)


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


WRECK_R_CM = 650.0          # the scorch decal's reach on the road
WRECK_DARK = 0.5            # wet burnt asphalt against the bake's pale capture of the decal
WRECK_GLOW = (34.0, 13.0, 2.0)   # fire light on the ground, sRGB 0..255 added at the hull


def wreck_ground(cf):
    """The scorch decal under the wreck baked as pale grey asphalt in stair-stepped blocks (critic
    s12-s20: the decal's own mask is coarser than the 5 cm bake), where the desktop shows dark,
    wet asphalt lit orange by the fire. Around the wreck: the bake blurred over the block size,
    darkened, and warmed toward the hull."""
    import river_common as rc
    w = rc.WRECK
    n = cf.shape[0]
    px = SIZE / n
    r0 = (X0 + SIZE - w["x_cm"]) / px
    c0 = (w["y_cm"] - Y0) / px
    rad = WRECK_R_CM / px
    pad = int(rad * 1.3)
    ra, rb = int(r0 - pad), int(r0 + pad)
    ca, cb = int(c0 - pad), int(c0 + pad)
    win = cf[ra:rb, ca:cb]
    yy, xx = np.mgrid[ra:rb, ca:cb]
    d = np.hypot(yy - r0, xx - c0) / rad
    k = np.clip((1.2 - d) / 0.5, 0.0, 1.0)
    k = k * k * (3.0 - 2.0 * k)
    blur = cv2.GaussianBlur(win, (0, 0), 30.0 / px)          # ~30 cm: over the decal's blocks
    # Asphalt only (grey); the meadow beside the road keeps its colour.
    mx, mn = blur.max(axis=2), blur.min(axis=2)
    grey = np.clip((0.22 - (mx - mn) / np.maximum(mx, 1.0)) / 0.08, 0.0, 1.0)
    k = k * cv2.GaussianBlur(grey.astype(np.float32), (0, 0), 20.0 / px)
    dark = blur * WRECK_DARK
    glow = np.clip(1.0 - d / 0.6, 0.0, 1.0) ** 2
    out = win * (1.0 - k[..., None]) + dark * k[..., None] + glow[..., None] * np.array(WRECK_GLOW, np.float32)
    cf = cf.copy()
    cf[ra:rb, ca:cb] = out
    return cf


def main():
    h_land = stitch("land")
    h_all = np.maximum(stitch("all"), h_land)
    n = h_land.shape[0]
    px_cm = SIZE / n
    print("height fields", h_land.shape, "land z %.0f..%.0f" % (h_land.min(), h_land.max()), flush=True)
    # The occlusion pass takes minutes: cached, keyed on everything it reads (both height fields,
    # their size and the ray parameters), so a new height bake or a new parameter recomputes it.
    import hashlib
    hk = hashlib.sha1()
    for a in (h_land, h_all):
        hk.update(np.ascontiguousarray(a, dtype=np.float32).tobytes())
    hk.update(repr((n, px_cm, DIRS, STEPS_CM, 1.0)).encode())
    key = hk.hexdigest()
    cache = os.path.join(D, "vis_cache.npy")
    key_file = cache + ".key"
    fresh = (os.path.exists(cache) and os.path.exists(key_file) and open(key_file).read().strip() == key
             and os.environ.get("PHONE_AO_RECOMPUTE") != "1")
    if fresh:
        vis = np.load(cache)
    else:
        vis = occlusion(h_land, h_all, px_cm)
        vis = cv2.GaussianBlur(vis, (0, 0), 1.0)
        np.save(cache, vis)
        open(key_file, "w").write(key)
    # A height field sees a crown as a solid column down to the ground, so under trees the
    # horizon closes completely; real crowns let the side light in underneath. Floor and ease.
    ao = AO_MIN + (1.0 - AO_MIN) * np.power(np.clip(vis, 0.0, 1.0), AO_GAMMA)
    ao = np.clip(1.0 - AO_STRENGTH * (1.0 - ao), 0.0, 1.0)
    # Soft edges: the height field cuts the crowns off sharp at their outline, and the overcast
    # sky's shade under a tree fades over a metre or more (critic, s10: forest floor read as holes).
    ao = cv2.GaussianBlur(ao.astype(np.float32), (0, 0), AO_BLUR_PX)
    # Contact darkening around every standing thing (house, fence, crown, bridge, wreck): the
    # horizon search above darkens mostly the footprint itself, which a roof or crown hides, and
    # left the yards round the houses bare (critic, s7/s10). A blurred footprint, ~1.5 m reach.
    occ = ((h_all - h_land) > 60.0).astype(np.float32)
    ring = cv2.GaussianBlur(occ, (0, 0), CONTACT_SIGMA_PX)
    # Outside the footprints only: under a crown the floor already has its AO_MIN.
    outside = 1.0 - cv2.GaussianBlur(occ, (0, 0), 4.0)
    ao = ao * (1.0 - CONTACT_AO * np.clip(ring * 1.6, 0.0, 1.0) * outside)
    Image.fromarray((ao * 255 + 0.5).astype(np.uint8)).save(os.path.join(D, "ao_preview.png"))
    print("ao mean %.3f p5 %.3f" % (ao.mean(), np.percentile(ao, 5)), flush=True)

    wz = water_surface(n)
    depth = np.where(np.isnan(wz), 0.0, wz - h_land).astype(np.float32)
    dimg = np.clip(depth / DEPTH_RANGE_CM, 0, 1)
    d2 = cv2.resize(dimg, (2048, 2048), interpolation=cv2.INTER_AREA)

    # Wet band: ground just above the waterline darkens (soaked soil), most at the water.
    above = np.where(np.isnan(wz), 1e4, h_land - wz)
    wet = np.clip(1.0 - above / WET_BAND_CM, 0.0, 1.0) * (above > -30.0)
    wet = cv2.GaussianBlur(wet.astype(np.float32), (0, 0), 2.0)

    # Sun shadow at 2048 (20 cm): the occluders max-pooled so a 5 cm fence or a pole survives.
    hl2 = cv2.resize(h_land, (2048, 2048), interpolation=cv2.INTER_AREA)
    ho2 = h_all.reshape(2048, n // 2048, 2048, n // 2048).max(axis=(1, 3))
    if SUN_CAST:
        lit = sun_shadow(hl2, ho2, SIZE / 2048)
        lit = cv2.GaussianBlur(lit.astype(np.float32), (0, 0), 2.5)
    else:
        # Tall cover only (crowns, decks, roofs): at 60 cm the reed and bush rows along the banks
        # drew a dark brown band on the shore (s56b: bank edge 10 L under the desktop's).
        cov = ((ho2 - hl2) > CANOPY_MIN_CM).astype(np.float32)
        lit = 1.0 - np.clip(cv2.GaussianBlur(cov, (0, 0), CANOPY_SIGMA_PX) * 1.3, 0.0, 1.0)
    Image.fromarray((lit * 255 + 0.5).astype(np.uint8)).save(os.path.join(D, "sun_preview.png"))
    print("sun lit mean %.3f, shaded share %.3f" % (lit.mean(), (lit < 0.5).mean()), flush=True)
    # River depth map: R depth, G the shade the water itself takes (the river is its own surface
    # over the bake, so the bridges, banks and crowns shade it only through this channel): the
    # weak sun's shadow and the sky occlusion, the contact ring round piers and abutments included.
    ao2 = cv2.resize(ao.astype(np.float32), (2048, 2048), interpolation=cv2.INTER_AREA)
    wshade = (1.0 - (1.0 - WATER_SUN_SHADE) * (1.0 - lit)) * ao2
    rgb = np.dstack([d2, np.clip(wshade, 0, 1), bank_reflection(hl2, ho2, wz, n)])
    Image.fromarray((rgb * 255 + 0.5).astype(np.uint8), "RGB").save(os.path.join(D, "T_PhoneRiverDepth.png"))

    c = np.asarray(Image.open(os.path.join(D, "T_PhoneGround_C.png")).convert("RGB"))
    big = c.shape[0]
    if os.path.exists(os.path.join(T, "h_col_x0_y0.exr")):
        g2 = cv2.resize(c, (2048, 2048), interpolation=cv2.INTER_AREA).astype(np.float32) / 255.0
        mir = mirror_colour(hl2, ho2, wz, g2)
        Image.fromarray((mir * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(D, "T_PhoneRiverReflection.png"))
        del g2, mir
    up = lambda a: cv2.resize(a, (big, big), interpolation=cv2.INTER_LINEAR)  # noqa: E731
    wet_b = up(wet)
    shade = 1.0 - (1.0 - SUN_SHADE) * (1.0 - np.clip(up(lit), 0.0, 1.0))
    cf = c.astype(np.float32) * ((1.0 - (1.0 - WET_DARK) * wet_b) * shade)[..., None]
    cf = wreck_ground(cf)
    a8 = (np.clip(up(ao), 0, 1) * 255 + 0.5).astype(np.uint8)
    rgba = np.dstack([np.clip(cf + 0.5, 0, 255).astype(np.uint8), a8])
    Image.fromarray(rgba, "RGBA").save(os.path.join(D, "T_PhoneGround_CA.png"))
    print("wrote", D, flush=True)


if __name__ == "__main__":
    main()
