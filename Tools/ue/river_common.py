"""Pure-Python helpers shared by the River UE scripts.

No `import unreal` here on purpose: everything in this module can be run and
checked with plain `python3 river_common.py` outside the editor (see the
self-test at the bottom). The editor scripts import it from the same folder.

Coordinate contract (from Tools/out/*.json `_doc` and spec/river_spec.md):
  * Unreal cm, +X east, +Y south, Z up. Board tile (x, y) centre = (800x, 800y).
  * Godot world (x, y, z), y up, 1 unit = 1 tile -> UE (x*800, z*800, y*800).
    Swapping Godot y/z also flips handedness (Godot RH -> UE LH).
"""

import hashlib
import json
import math
import os
import time

# --------------------------------------------------------------------------- paths

UE_TOOLS_DIR = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
PROTO_DIR = os.environ.get("RIVER_PROTO_DIR", "/home/naik/Dev/UE/RiverProto")
GEN_OUT_DIR = os.environ.get("RIVER_GEN_OUT", os.path.join(PROTO_DIR, "Tools", "out"))
SOURCE_ASSETS_DIR = os.path.join(PROTO_DIR, "SourceAssets")
GODOT_REPO = os.environ.get("RIVER_GODOT_REPO", "/home/naik/Dev/AdvanceProtocol")  # read-only
COMPARE_DIR = os.environ.get("RIVER_COMPARE_DIR", "/home/naik/Dev/UE/compare")
GODOT_FRAMES_JSON = os.path.join(COMPARE_DIR, "godot", "frames.json")
UNREAL_SHOTS_DIR = os.environ.get("RIVER_SHOTS_DIR") or os.path.join(COMPARE_DIR, "unreal")
STATE_DIR = os.path.join(UE_TOOLS_DIR, "state")       # asset_map.json etc. (ours, not gen_river's)
LOG_DIR = os.path.join(UE_TOOLS_DIR, "logs")

TILE_CM = 800.0
GLTF_UNIT_CM = 800.0          # 1 glTF unit = 1 tile = 8 m
GODOT_VFOV_DEG = 42.0

# Content paths
CONTENT_IMPORTED = "/Game/Imported"
CONTENT_TEXTURES = "/Game/Textures"
CONTENT_MATERIALS = "/Game/Materials"
CONTENT_LANDSCAPE = "/Game/Landscape"
MAP_PATH = "/Game/Maps/River"
ACTOR_TAG = "RiverProto"      # every actor build_level.py spawns carries this tag

# --------------------------------------------------------------------------- logging


class Log:
    """Writes to a per-script log file and to a sink (unreal.log or print)."""

    def __init__(self, name, sink=None, warn_sink=None, err_sink=None):
        os.makedirs(LOG_DIR, exist_ok=True)
        self.name = name
        self.path = os.path.join(LOG_DIR, name + ".log")
        self._fh = open(self.path, "a", encoding="utf-8")
        self._sink = sink or print
        self._warn = warn_sink or self._sink
        self._err = err_sink or self._sink
        self.warnings = 0
        self.errors = 0
        self.info("==== %s start %s ====" % (name, time.strftime("%Y-%m-%d %H:%M:%S")))

    def _write(self, level, msg):
        line = "[river:%s] %s %s" % (self.name, level, msg)
        self._fh.write(line + "\n")
        self._fh.flush()
        return line

    def info(self, msg):
        self._sink(self._write("INFO ", msg))

    def warn(self, msg):
        self.warnings += 1
        self._warn(self._write("WARN ", msg))

    def error(self, msg):
        self.errors += 1
        self._err(self._write("ERROR", msg))

    def close(self):
        self.info("==== %s end: %d warnings, %d errors ====" % (self.name, self.warnings, self.errors))
        self._fh.close()


# --------------------------------------------------------------------------- inputs


def load_json(path):
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def gen_path(*parts):
    return os.path.join(GEN_OUT_DIR, *parts)


def check_generator_outputs():
    """Abort early if gen_river.py reported errors. Returns checks dict."""
    checks = load_json(gen_path("checks.json"))
    errs = checks.get("errors") or []
    if errs:
        raise RuntimeError("Tools/out/checks.json reports generator errors: %r" % (errs,))
    return checks


def load_landscape_spec():
    spec = load_json(gen_path("landscape.json"))
    res = spec["resolution"]
    qps = int(spec["quads_per_section"])
    spc = int(spec["sections_per_component"])
    comps = spec["components"]
    for axis in (0, 1):
        expect = comps[axis] * spc * qps + 1
        if res[axis] != expect:
            raise RuntimeError("landscape.json: resolution %d != components*sections*quads+1 = %d"
                               % (res[axis], expect))
    for name in spec["layer_order"]:
        if name not in spec["layers"]:
            raise RuntimeError("landscape.json: layer_order has %s with no mask" % name)
    return spec


def landscape_centre_cm(spec):
    """CreateLandscape wants the world-space CENTRE; landscape.json stores the min corner."""
    sx, sy, _ = spec["scale_cm"]
    lx, ly, lz = spec["location_cm"]
    quads_x = spec["resolution"][0] - 1
    quads_y = spec["resolution"][1] - 1
    return (lx + quads_x * sx * 0.5, ly + quads_y * sy * 0.5, lz)


def landscape_extent_cm(spec):
    sx, sy, _ = spec["scale_cm"]
    lx, ly, _ = spec["location_cm"]
    return (lx, ly, lx + (spec["resolution"][0] - 1) * sx, ly + (spec["resolution"][1] - 1) * sy)


def load_river_points():
    """Dense points only: checks.json validates nothing about points_sparse."""
    river = load_json(gen_path("river_spline.json"))
    pts = river["points"]
    if len(pts) < 4:
        raise RuntimeError("river_spline.json: too few dense points (%d)" % len(pts))
    for p in pts:
        for k in ("x_cm", "y_cm", "z_cm", "width_cm", "depth_cm"):
            if k not in p:
                raise RuntimeError("river_spline.json point missing %s" % k)
    return river


def load_roads():
    return load_json(gen_path("roads.json"))


def load_placements():
    return load_json(gen_path("placements.json"))


def load_manifest():
    return load_json(os.path.join(SOURCE_ASSETS_DIR, "manifest.json"))


# --------------------------------------------------------------------------- assets


def asset_category(key):
    """Folder under /Game/Imported for a placements asset key."""
    if key.startswith("units_"):
        return "Units"
    if key.startswith("bridge_"):
        return "Bridges"
    if key.startswith("forest_"):
        return "Trees"
    if key.startswith("vegetation_"):
        return "Vegetation"
    if key.startswith(("house_", "ruin_", "f8_shed")):
        return "Buildings"
    return "Props"


def is_library_asset(key):
    """GLBs whose root nodes are variants (seasonal libraries, forest kits)."""
    return key.startswith(("vegetation_", "forest_"))


def wants_nanite(key):
    """Nanite for solid geometry; off for alpha-card vegetation and thin soldier figures."""
    if is_library_asset(key):
        return False
    if key.startswith("units_") and "soldier" in key:
        return False
    if key.startswith("infra_fence") or key.startswith("infra_pole"):
        return False   # thin geometry, tiny tri count; Nanite buys nothing
    return True


def long_axis_is_gltf_x(asset_entry):
    """placements.json notes the fence's raw long axis is glTF +X (not front -Z)."""
    note = (asset_entry or {}).get("note", "")
    return "long axis +X" in note


EXCLUDED_VARIANT_TOKENS = ("_fallen", "_shadow", "litter_", "log_")


def usable_variant(name):
    low = name.lower()
    return not any(tok in low for tok in EXCLUDED_VARIANT_TOKENS)


def variant_candidates(asset_key, kind, extra, mesh_names):
    """Filter the variant meshes of a library GLB for one placement.

    mesh_names: list of imported static mesh names (any prefix like SM_ is fine).
    """
    names = sorted(n for n in mesh_names if usable_variant(n))
    low = [(n, n.lower()) for n in names]
    variant = (extra or {}).get("variant")
    picked = []
    if variant:
        picked = [n for n, l in low if ("_" + variant.lower() + "_") in (l + "_")]
    elif asset_key == "forest_forest_broadleaf_late":
        if kind == "orchard":
            picked = [n for n, l in low if ("oak_" in l or "lime" in l or "birch" in l) and "shrub" not in l]
        else:
            picked = [n for n, l in low if any(t in l for t in ("birch", "oak", "lime", "poplar"))
                      and "hedge" not in l and "shrub" not in l]
    elif asset_key == "forest_forest_conifer":
        picked = [n for n, l in low if "pine" in l or ("spruce" in l and "hedge" not in l)]
    return picked or names


def stable_pick(candidates, *seed_parts):
    if not candidates:
        return None
    h = hashlib.md5("|".join(str(s) for s in seed_parts).encode("utf-8")).hexdigest()
    return candidates[int(h[:8], 16) % len(candidates)]


def classify_texture_file(fname):
    """Return the role of a CC0 texture file, or None to skip it."""
    low = fname.lower()
    if not low.endswith((".jpg", ".jpeg", ".png", ".exr")):
        return None
    base = os.path.basename(low)
    if "/" not in fname and base.endswith(".png") and "_" not in base:
        return None  # ambientCG preview swatch (e.g. Ground050.png)
    if "_diffuse_" in low or "_diff_" in low or low.endswith("_color.jpg"):
        return "albedo"
    if "_nor_gl_" in low:
        return "normal_gl"
    if "normaldx" in low:
        return "normal_dx"
    if "normalgl" in low:
        return None  # ambientCG ships DX too; prefer it
    if "_arm_" in low:
        return "arm"
    if "_rough" in low or low.endswith("_roughness.jpg"):
        return "rough"
    if "displacement" in low:
        return "height"
    if "ambientocclusion" in low:
        return "ao"
    return None


DEFAULT_TEX_SIZE_M = 2.0  # ambientCG entries with real_world_size_m == None


def texture_tile_m(entry):
    v = entry.get("real_world_size_m")
    try:
        v = float(v)
    except (TypeError, ValueError):
        v = 0.0
    return v if v > 0.01 else DEFAULT_TEX_SIZE_M


def texture_asset_name(entry_name, role):
    return "T_%s_%s" % (entry_name, role)


# Landscape layer -> CC0 texture set (manifest name) and tiling override.
# Repo macros (AdvanceProtocol/assets/terrain/macro) are not used here; the brief's
# "like-for-like" option can swap them in later.
# tint: albedo multiplier, matched by eye against the Godot frames (the CC0 sets differ a lot in
# brightness: withered_grass 172, Ground050 158, asphalt_04 134 mean sRGB vs sparse_grass 79).
LAYER_TEXTURES = {
    "Meadow":      {"tex": "withered_grass",    "porosity": 0.6, "puddle": 0.0, "tint": (0.27, 0.28, 0.18), "tile_m": 5.3},  # olive-ochre (Godot meadow b* ~+12, a* ~0)  # sparse_grass read orange next to Godot's muted olive,
    "Ploughed":    {"tex": "farm_soil",         "porosity": 0.9, "puddle": 0.0,  "tint": (0.74, 0.8, 0.78), "tile_m": 4.0},  # farm_soil is red-brown: desaturated
    "ForestFloor": {"tex": "forest_ground_04",  "porosity": 0.7, "puddle": 0.0,  "tint": 0.6},
    "Hill":        {"tex": "withered_grass",    "porosity": 0.5, "puddle": 0.0,  "tint": (0.29, 0.30, 0.2), "tile_m": 6.1},
    "Marsh":       {"tex": "brown_mud_02",      "porosity": 0.35, "puddle": 0.5,  "tint": 0.8, "tile_m": 3.7},   # Ground050 (2 m default tile) read as a pale checkerboard
    "RoadAsphalt": {"tex": "asphalt_04",        "porosity": 0.6, "puddle": 0.0,  "tint": 0.4},
    "RoadDirt":    {"tex": "brown_mud_02",      "porosity": 0.6, "puddle": 0.0,  "tint": 1.0, "tile_m": 3.3},
    # Grass to the waterline like Godot (gate F8): coast_sand_05 (sRGB ~65) wet-darkened made a
    # dark halo several metres wide along both banks.
    "RiverBank":   {"tex": "withered_grass",    "porosity": 0.75, "puddle": 0.0, "tint": (0.22, 0.22, 0.145), "tile_m": 5.3},
    # Dark wet mud rim where the 0.8 ribbon leaves the bed's edge dry (was a pale grey strip).
    # Olive-brown mud, not charcoal (gate): warmer tint, less rain darkening.
    "RiverBed":    {"tex": "river_small_rocks", "porosity": 0.75, "puddle": 0.0,  "tint": (0.44, 0.38, 0.25)},
    "Rubble":      {"tex": "Gravel035",         "porosity": 0.4, "puddle": 0.0,  "tint": 0.45, "tile_m": 3.0},
    "Yard":        {"tex": "dirt_aerial_03",    "porosity": 0.8, "puddle": 0.0,  "tint": 0.6},
}
MACRO_TEXTURE = "dirt_aerial_03"
MACRO_TILE_M = 60.0

# --------------------------------------------------------------------------- cameras


def godot_to_ue(p):
    """Godot (x, y_up, z) in tiles -> UE cm (X, Y, Z)."""
    return (p[0] * TILE_CM, p[2] * TILE_CM, p[1] * TILE_CM)


def look_at_rotation(pos, target):
    """UE rotator (pitch, yaw, roll) in degrees for a camera at pos looking at target."""
    dx, dy, dz = (target[0] - pos[0], target[1] - pos[1], target[2] - pos[2])
    yaw = math.degrees(math.atan2(dy, dx))
    pitch = math.degrees(math.atan2(dz, math.hypot(dx, dy)))
    return (pitch, yaw, 0.0)


def godot_euler_to_ue(rot_deg):
    """Cross-check: Godot camera euler (x=pitch, y=yaw) -> UE (pitch, yaw, roll).

    Godot camera looks along local -Z; yaw 0 looks north (-Z = UE -Y, i.e. UE yaw -90);
    a positive Godot yaw turns it toward -X (west) = UE yaw decreasing. Hence
    ue_yaw = -godot_yaw - 90.
    """
    return (rot_deg[0], -rot_deg[1] - 90.0, 0.0)


def cine_lens_for_vfov(vfov_deg, aspect, sensor_h_mm=20.25):
    sensor_w_mm = sensor_h_mm * aspect
    focal = (sensor_h_mm * 0.5) / math.tan(math.radians(vfov_deg) * 0.5)
    hfov = math.degrees(2.0 * math.atan((sensor_w_mm * 0.5) / focal))
    return {"sensor_w_mm": sensor_w_mm, "sensor_h_mm": sensor_h_mm, "focal_mm": focal, "hfov_deg": hfov}


def comparison_cameras():
    """One dict per Godot comparison frame with the UE transform and lens."""
    frames = load_json(GODOT_FRAMES_JSON)["frames"]
    cams = []
    for f in frames:
        pos = godot_to_ue(f["cam_world_pos"])
        focus = godot_to_ue(f["focus_world_xyz"])
        rot = look_at_rotation(pos, focus)
        xcheck = godot_euler_to_ue(f["cam_rot_deg"])
        resx, resy = f.get("resolution", [1600, 900])
        lens = cine_lens_for_vfov(f.get("fov_v_deg", GODOT_VFOV_DEG), float(resx) / float(resy))
        name = os.path.splitext(f["file"])[0]
        cams.append({
            "name": name, "file": f["file"], "pos": pos, "focus": focus, "rot": rot,
            "rot_from_euler": xcheck, "lens": lens, "res": (int(resx), int(resy)),
            "zoom": f.get("zoom"), "pitch_deg": f.get("pitch_deg"),
            "yaw_err": abs(_wrap(rot[1] - xcheck[1])), "pitch_err": abs(rot[0] - xcheck[0]),
        })
    return cams


def _wrap(a):
    return (a + 180.0) % 360.0 - 180.0


# --------------------------------------------------------------------------- light

# river.tres: light pitch 50 / yaw 225 -> UE travel dir (0.4545, 0.4545, -0.766):
# DirectionalLight rotation pitch -50, yaw 45 (spec/river_spec.md section 8).
SUN_ROTATION = (-50.0, 45.0, 0.0)
HAZE_COLOR_LINEAR = (0.10, 0.135, 0.155)
BORDER_COLOR_LINEAR = (0.38, 0.015, 0.012)
BOARD_EXTENT_CM = (-400.0, -400.0, 20400.0, 17200.0)   # X min, Y min, X max, Y max
RING_TILES = 12


def board_extent_cm():
    """From river_spec.md: board 26 x 22 tiles, tile centres at 800*index."""
    return BOARD_EXTENT_CM


# --------------------------------------------------------------------------- placements


def yaw_for_item(item, asset_entry, yaw_offsets):
    """placements yaw (0 east, 90 south) + per-asset import correction from asset_map."""
    off = yaw_offsets.get(item["asset"])
    if off is None:
        off = yaw_offsets.get("_default", 90.0)
    return item.get("yaw_deg", 0.0) + off


def group_items(placements):
    groups = {}
    for idx, it in enumerate(placements["items"]):
        groups.setdefault(it["kind"], []).append((idx, it))
    return groups


INSTANCED_KINDS = ("tree", "orchard", "meadow", "reed", "bush", "garden")


# Godot models at the board's house cells (tile x, y) -> asset, read off the Godot frames
# (compare/godot/*_z12.png with the placements projected on them). gen_river.py picks h5-h8 at
# random; Godot's PropLayer._house_model walks HOUSE_FORMS [h5, h7, h8, h6] with a cell hash and
# keeps equal forms HOUSE_APART cells apart, which is stateful, so the visible result is copied.
HOUSE_MODEL_OVERRIDE = {
    (5, 7): "house_h5", (8, 4): "house_h7", (12, 4): "house_h6", (12, 6): "house_h5",
    (15, 6): "house_h8", (10, 15): "house_h7", (12, 17): "house_h8", (15, 15): "house_h5",
}

# Godot vegetation_layer.gd meadow groups: one group per 4x4-tile patch with probability 30 %,
# 35 % of groups a tree (one, or rarely two), the rest 1-3 bushes 0.35-0.7 tile from the anchor.
MEADOW_PATCH, MEADOW_ON, MEADOW_TREE = 4, 0.30, 0.35
MEADOW_BUSH_NAMES = ("meadow_dogrose", "meadow_hawthorn")
MEADOW_TREE_NAMES = ("meadow_oak", "meadow_pear", "meadow_willow")
# Godot yards: plants in 68 % of homesteads, 1-2 each, mostly small (lilac, elder, berry, thuja).
GARDEN_KEEP = 0.34
GARDEN_SMALL = ("yard_lilac", "yard_elder", "yard_berry_row", "yard_thuja")
REED_MAX_DEPTH_CM = 35.0      # reeds deeper than this stood in open water off the 1.0 ribbon

# Godot's late-autumn forest (forest_scatter.gd LATE_CANOPY): Spruce 0.2, Pine 0.1, Birch 0.4,
# Oak 0.3. The generator's own species map left whole stands conifer (a blue-teal block where
# Godot shows orange, ochre and green crowns), so the comparison build re-draws each forest tree.
# Broadleaf crowns are WIDE (1.45x) as in Godot, spruce LATE_SPRUCE_W (0.85x); the "_R" forms
# (brown leaves) and the hero trees carry full crowns, the A/B forms read as thin bare sticks.
LATE_CANOPY = (("conifer", ("spruce_a", "spruce_b"), (), 0.2), ("conifer", ("pine_a", "pine_b", "pine_c"), (), 0.1),
               ("broadleaf", ("birch_r", "hero_birch"), ("birch_a", "birch_b"), 0.4),
               ("broadleaf", ("oak_r", "hero_oak", "hero_lime"), ("oak_a", "oak_b"), 0.3))
LEAFY_SHARE = 0.75            # of broadleaf picks: leafy forms vs the bare A/B forms
CROWN_WIDE = {"broadleaf": 1.45, "pine": 1.45, "spruce": 0.85}
ORCHARD_MIN_SCALE = 0.75      # scattered orchard trees at 0.35-0.45 read as pale stick saplings
# Ruins as Godot draws them (prop_layer.gd: ruin_half_* weight 6 vs ruin_h1/h3 weight 1): standing
# dark timber house shells, read off compare/godot/*.png at these cells.
# ruin_half_house2 (yellow plaster, green roof) read as an intact house from these cameras.
RUIN_MODEL_OVERRIDE = {(14, 7): "ruin_half_house1_b", (11, 14): "ruin_half_house1_c",
                       (15, 17): "ruin_half_house1"}
EXTRA_ASSETS = {k: {"path": "assets/props/%s.glb" % k, "note": ""} for k in RUIN_MODEL_OVERRIDE.values()}
# Hay as Godot wets it (prop_layer.gd HAY_WET, HAY_ROUGH), each bale its own shade (gate F7).
HAY_WET = (0.62, 0.6, 0.5)
HAY_ROUGH = 0.8
HAY_SHADES = (0.78, 0.92, 1.0)


def _rng(*parts):
    import random
    return random.Random(hashlib.md5("|".join(str(p) for p in parts).encode()).hexdigest())


def comparison_items(placements, river_points=None, units=False):
    """Placements as the comparison build places them (see the constants above).

    Returns a new list of items; each keeps its original fields, plus "variant_names" where the
    meadow/garden thinning fixed the plant family.
    """
    items = placements["items"]
    out = []
    meadow = [it for it in items if it["kind"] == "meadow"]
    for it in items:
        k = it["kind"]
        if k == "unit" and not units:
            continue
        if k in ("meadow",):
            continue
        if k == "garden":
            r = _rng("garden", round(it["x_cm"]), round(it["y_cm"]))
            if r.random() > GARDEN_KEEP:
                continue
            it = dict(it, variant_names=GARDEN_SMALL if r.random() < 0.8 else ("yard_apple", "yard_cherry"))
        if k == "reed" and river_points:
            q = min(river_points, key=lambda p: (p["x_cm"] - it["x_cm"]) ** 2 + (p["y_cm"] - it["y_cm"]) ** 2)
            if it["z_cm"] < q["z_cm"] - REED_MAX_DEPTH_CM:
                continue
        if k == "house":
            key = (int(round(it["x_cm"] / TILE_CM)), int(round(it["y_cm"] / TILE_CM)))
            if key in HOUSE_MODEL_OVERRIDE:
                it = dict(it, asset=HOUSE_MODEL_OVERRIDE[key])
        if k == "rubble":
            key = (int(round(it["x_cm"] / TILE_CM)), int(round(it["y_cm"] / TILE_CM)))
            if key in RUIN_MODEL_OVERRIDE:
                it = dict(it, asset=RUIN_MODEL_OVERRIDE[key])
        if k == "tree":
            it = late_canopy_tree(it)
        if k == "orchard":
            it = dict(it, scale=max(it.get("scale", 1.0), ORCHARD_MIN_SCALE), crown_wide=CROWN_WIDE["broadleaf"])
        out.append(it)
    houses = [(it["x_cm"], it["y_cm"]) for it in out if it["kind"] == "house"]
    # Meadow groups, one draw per 4x4 patch over the whole world (board and ring alike).
    patches = {}
    for it in meadow:
        key = (math.floor(it["x_cm"] / TILE_CM / MEADOW_PATCH), math.floor(it["y_cm"] / TILE_CM / MEADOW_PATCH))
        patches.setdefault(key, []).append(it)
    for key in sorted(patches):
        r = _rng("meadow", *key)
        if r.random() >= MEADOW_ON:
            continue
        anchor = r.choice(patches[key])
        tree = r.random() < MEADOW_TREE
        n = 1 if tree and r.random() < 0.67 else r.randint(1, 3 if not tree else 2)
        for j in range(n):
            if j == 0:
                dx = dy = 0.0
            else:
                t, d = r.uniform(0, 2 * math.pi), r.uniform(0.35, 0.7) * TILE_CM
                dx, dy = d * math.cos(t), d * math.sin(t)
            if in_front_of_house(anchor["x_cm"] + dx, anchor["y_cm"] + dy, houses):
                continue
            out.append(dict(anchor, x_cm=anchor["x_cm"] + dx, y_cm=anchor["y_cm"] + dy,
                            z_cm=anchor["z_cm"] - 5.0, yaw_deg=r.uniform(-180, 180),
                            scale=r.uniform(0.9, 1.1),
                            variant_names=MEADOW_TREE_NAMES if tree else MEADOW_BUSH_NAMES))
    return out


def late_canopy_tree(it):
    """Forest tree re-drawn to Godot's late-autumn species mix (LATE_CANOPY), crown widened."""
    r = _rng("canopy", round(it["x_cm"]), round(it["y_cm"]))
    u, acc = r.random(), 0.0
    for kind, leafy, bare, w in LATE_CANOPY:
        acc += w
        if u < acc:
            break
    names = leafy
    if kind == "broadleaf":
        names = leafy if r.random() < LEAFY_SHARE else bare
        wide = CROWN_WIDE["broadleaf"]
        asset = "forest_forest_broadleaf_late"
    else:
        wide = CROWN_WIDE["spruce" if "spruce_a" in names else "pine"]
        asset = "forest_forest_conifer"
    return dict(it, asset=asset, variant_names=names, crown_wide=wide)


def in_front_of_house(x, y, houses, radius_cm=1.05 * TILE_CM):
    """Camera side (+x, +y: the comparison cameras look along -x, -y) of a house, close enough that
    a crown would cover its front wall (gate F3: the yellow house at (12, 4))."""
    for hx, hy in houses:
        dx, dy = x - hx, y - hy
        if dx + dy > -0.2 * TILE_CM and dx * dx + dy * dy < radius_cm * radius_cm:
            return True
    return False


# --------------------------------------------------------------------------- roads

ROAD_Z_OFFSET_CM = 4.0


def rut_decals(road, step_cm=1000.0):
    """Decal boxes (x, y, z, yaw_deg, length_cm) every step_cm along a road, skipping bridge decks;
    each box overlaps the next by 15 % so the ruts run on through every corner (brief 5)."""
    pts = road["points"]
    spans = road.get("on_bridge_spans") or []
    arc = [0.0]
    for i in range(1, len(pts)):
        arc.append(arc[-1] + math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]))
    out = []
    s = step_cm / 2
    j = 0
    while s < arc[-1]:
        while j < len(pts) - 2 and arc[j + 1] < s:
            j += 1
        if not any(a - step_cm / 2 <= s <= b + step_cm / 2 for a, b in spans):
            t = (s - arc[j]) / max(1e-6, arc[j + 1] - arc[j])
            a, b = pts[j], pts[j + 1]
            x, y, z = (a[k] + t * (b[k] - a[k]) for k in range(3))
            out.append((x, y, z, math.degrees(math.atan2(b[1] - a[1], b[0] - a[0])), step_cm * 1.15))
        s += step_cm
    return out


# One burning wreck for the atmosphere frames (brief 7 shot 2: zoom 12 on the centre bridge).
# Site: meadow south-west of the centre bridge, 3.9 m off the asphalt (fire pools on the wet road),
# 14.8 m from the water so the 14 m scorch never reaches the river or the deck; z from
# out/height_cm.npy at that point. Its ruts leave the north-south asphalt (x ~104 m) where the
# tank swerved off it, clear of the yard at (10,15) and the ruin at (11,14).
WRECK = {"x_cm": 10000.0, "y_cm": 10400.0, "z_cm": -107.0, "yaw_deg": 28.0,
         "asset": "units_set2_medium_tank", "scorch_d_cm": 900.0,
         "ruts": [(10290.0, 11400.0), (10200.0, 10900.0), (10000.0, 10400.0)]}


def road_segments(road, stride=2, bridges=False):
    """Spline-mesh segments (p0, t0, p1, t1) for one road, skipping bridge decks.

    roads.json: points are XYZ cm at finished grade; on_bridge_spans are horizontal arc-length
    intervals (cm from the road start). Tangents are Catmull-Rom, scaled to segment length.
    """
    pts = road["points"]
    idx = list(range(0, len(pts), max(1, stride)))
    if idx[-1] != len(pts) - 1:
        idx.append(len(pts) - 1)
    arc = [0.0]
    for i in range(1, len(pts)):
        arc.append(arc[-1] + math.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]))
    spans = road.get("on_bridge_spans") or []

    def on_bridge(s):
        return any(a <= s <= b for a, b in spans)

    def p(i):
        x, y, z = pts[i]
        return (x, y, z + ROAD_Z_OFFSET_CM)

    segs = []
    for k in range(len(idx) - 1):
        i0, i1 = idx[k], idx[k + 1]
        # bridges=True: only the deck spans (an asphalt deck laid over the bridge mesh).
        if on_bridge(0.5 * (arc[i0] + arc[i1])) != bridges:
            continue
        ip = idx[k - 1] if k > 0 else i0
        inx = idx[k + 2] if k + 2 < len(idx) else i1
        p0, p1 = p(i0), p(i1)
        t0 = tuple(0.5 * (p(i1)[j] - p(ip)[j]) if ip != i0 else (p1[j] - p0[j]) for j in range(3))
        t1 = tuple(0.5 * (p(inx)[j] - p(i0)[j]) if inx != i1 else (p1[j] - p0[j]) for j in range(3))
        segs.append((p0, t0, p1, t1))
    return segs


# --------------------------------------------------------------------------- ring haze


def ring_fog_volumes(offset_tiles=10.0, spacing_tiles=5.0, radius_tiles=5.5):
    """Local fog volume centres on a rectangle around the board (haze ring, river_spec.md 6).

    Board edge haze model: none to 2 tiles, puffs from 2.5, solid by 11.5. Spheres of
    radius ~5.5 tiles centred 10 tiles out cover roughly 4.5..15.5 tiles from the edge (at 7 tiles
    out the ring hid the houses Godot shows just past the border);
    density falls off radially, which approximates smoothstep(2.5, 11, d). [design choice]
    """
    x0, y0, x1, y1 = BOARD_EXTENT_CM
    o = offset_tiles * TILE_CM
    rx0, ry0, rx1, ry1 = x0 - o, y0 - o, x1 + o, y1 + o
    step = spacing_tiles * TILE_CM
    out = []

    def run(a, b, fixed, horizontal):
        n = max(1, int(round(abs(b - a) / step)))
        for i in range(n):
            t = a + (b - a) * i / n
            out.append((t, fixed) if horizontal else (fixed, t))

    run(rx0, rx1, ry0, True)
    run(ry0, ry1, rx1, False)
    run(rx1, rx0, ry1, True)
    run(ry1, ry0, rx0, False)
    return [(x, y, radius_tiles * TILE_CM) for x, y in out]


def skirt_rects(inner_tiles=12.0, outer_tiles=48.0):
    """Four rectangles (cx, cy, sx, sy) in cm covering inner..outer tiles around the board."""
    x0, y0, x1, y1 = BOARD_EXTENT_CM
    i, o = inner_tiles * TILE_CM, outer_tiles * TILE_CM
    return [
        ((x0 + x1) / 2, y0 - (i + o) / 2, (x1 - x0) + 2 * o, o - i),   # north
        ((x0 + x1) / 2, y1 + (i + o) / 2, (x1 - x0) + 2 * o, o - i),   # south
        (x0 - (i + o) / 2, (y0 + y1) / 2, o - i, (y1 - y0) + 2 * i),   # west
        (x1 + (i + o) / 2, (y0 + y1) / 2, o - i, (y1 - y0) + 2 * i),   # east
    ]


# --------------------------------------------------------------------------- self-test


def _selftest():
    out = []
    checks = check_generator_outputs()
    spec = load_landscape_spec()
    c = landscape_centre_cm(spec)
    out.append("landscape centre cm = (%.1f, %.1f, %.1f); extent = %s" % (c + (landscape_extent_cm(spec),)))
    out.append("layers = %s" % spec["layer_order"])
    river = load_river_points()
    pts = river["points"]
    w = [p["width_cm"] for p in pts]
    out.append("river dense points = %d, width cm min/max = %.0f/%.0f, flow=%s" %
               (len(pts), min(w), max(w), river.get("flow")))
    for cam in comparison_cameras():
        out.append("cam %-20s pos=(%.0f,%.0f,%.0f) rot=(p%.2f,y%.2f) euler-xcheck err y%.3f p%.3f "
                   "focal=%.2fmm hfov=%.2f" % (cam["name"], cam["pos"][0], cam["pos"][1], cam["pos"][2],
                                                cam["rot"][0], cam["rot"][1], cam["yaw_err"],
                                                cam["pitch_err"], cam["lens"]["focal_mm"],
                                                cam["lens"]["hfov_deg"]))
        assert abs(_wrap(cam["rot"][1] + 135.0)) < 0.5, "yaw must be ~-135"
        assert abs(cam["rot"][0] + cam["pitch_deg"]) < 0.5, "pitch must be ~-pitch_deg"
    pl = load_placements()
    g = group_items(pl)
    out.append("placement kinds = %s" % {k: len(v) for k, v in g.items()})
    man = load_manifest()
    roles = {}
    for e in man:
        if e.get("kind") != "texture":
            continue
        for f in e["files"]:
            r = classify_texture_file(f)
            if r:
                roles.setdefault(e["name"], []).append(r)
    missing = [k for k, v in LAYER_TEXTURES.items() if v["tex"] not in roles]
    out.append("texture roles = %d sets; layer textures missing: %s" % (len(roles), missing))
    for k, v in LAYER_TEXTURES.items():
        r = roles.get(v["tex"], [])
        if "albedo" not in r or not ({"normal_gl", "normal_dx"} & set(r)):
            out.append("  WARN layer %s texture %s roles %s" % (k, v["tex"], r))
    names = ["bank_reed_01", "bank_reed_01_fallen", "bank_cattail_02", "bank_bush_willow_01", "bank_bush_alder_03"]
    out.append("variant(reed) -> %s" % variant_candidates("vegetation_bank_veg_late", "reed", {"variant": "reed"}, names))
    out.append("variant(willow) -> %s" % variant_candidates("vegetation_bank_veg_late", "bush", {"variant": "willow"}, names))
    out.append("checks.json min_clearance_cm = %s" % checks.get("min_clearance_cm"))
    roads = load_roads()["roads"]
    nseg = sum(len(road_segments(r)) for r in roads)
    nraw = sum(len(r["points"]) - 1 for r in roads)
    out.append("roads = %d, raw segments = %d, spline-mesh segments (stride 2, decks skipped) = %d"
               % (len(roads), nraw, nseg))
    out.append("ring fog volumes = %d; skirt rects = %s" % (len(ring_fog_volumes()), skirt_rects()))
    return out


if __name__ == "__main__":
    for line in _selftest():
        print(line)
