"""Surface classes for the prop detail materials (prop_detail.py). Pure Python, no unreal import,
so the mapping can be checked outside the editor:

    python3 Tools/ue/prop_detail_table.py            # self-test against asset_map.json and the GLBs

Why per asset and not per slot: every house, shed and ruin GLB from the Godot Blender pipeline is ONE
material slot on ONE baked atlas (walls, roof, windows, plinth together), so a slot name says nothing
about the surface. Those assets get a (wall class, roof class) pair; the master material splits wall
from roof per pixel by the vertex normal (up-facing above RoofMinCm = roof set, the rest = wall set).
Only the bridges, the pole, the fence and the hay carry one surface per slot, and those are matched by
slot / glTF material name.

Every number below was measured, not guessed:
  * detail sets: albedo linear-luminance mean, roughness (ARM green) mean/std over the whole map
    (numpy over the SourceAssets JPGs); tile sizes are Poly Haven's real-world dimensions except
    large_red_bricks (12 courses per tile by FFT -> 0.9 m gives 7.5 cm courses) and
    clay_roof_tiles_02 (23 columns per tile by FFT -> 4.0 m gives 17 cm columns; its row count was
    not resolved, so the row length is a judgement, chosen near the atlases' 0.3-0.35 m rows);
  * eave heights: 5th percentile of the lowest vertex of up-facing pitched faces above 1.5 m, in cm,
    from the GLB geometry (assets/props/*.glb x 800 cm per tile); ruins use the wall-top height.
"""

import json
import os
import sys

# --------------------------------------------------------------------------- detail texture sets

# tex: key in texture_map.json (or DETAIL_IMPORTS below); tile_m: metres per texture repeat.
# alb_mean: mean linear luminance of the albedo; rough_mean / rough_std: ARM green statistics.
DETAIL_SETS = {
    "plaster":  dict(tex="worn_plaster_wall",  tile_m=1.8,  alb_mean=0.160, rough_mean=0.971, rough_std=0.012),
    "brick":    dict(tex="large_red_bricks",   tile_m=0.9,  alb_mean=0.235, rough_mean=0.984, rough_std=0.023),
    "concrete": dict(tex="concrete",           tile_m=4.0,  alb_mean=0.152, rough_mean=0.509, rough_std=0.021),
    "corrugated": dict(tex="corrugated_iron_02", tile_m=2.7, alb_mean=0.096, rough_mean=0.521, rough_std=0.025),
    "planks":   dict(tex="weathered_planks",   tile_m=2.0,  alb_mean=0.059, rough_mean=0.737, rough_std=0.006),
    "rooftile": dict(tex="clay_roof_tiles_02", tile_m=4.0,  alb_mean=0.129, rough_mean=0.915, rough_std=0.021),
    "asphalt":  dict(tex="asphalt_04",         tile_m=4.04, alb_mean=0.229, rough_mean=0.932, rough_std=0.008),
    "straw":    dict(tex="withered_grass",     tile_m=1.0,  alb_mean=0.324, rough_mean=0.808, rough_std=0.035),
}
MACRO_SET = dict(tex="dirt_aerial_03", alb_mean=0.138)   # >= 3 m breakup noise (25 m scan)

# CC0 sets not in SourceAssets/manifest.json: prop_detail.py imports them itself.
DETAIL_IMPORTS = {
    "weathered_planks": dict(dir="detail/weathered_planks", url="https://polyhaven.com/a/weathered_planks",
                             licence="CC0", real_world_size_m=2.0),
    "clay_roof_tiles_02": dict(dir="detail/clay_roof_tiles_02", url="https://polyhaven.com/a/clay_roof_tiles_02",
                               licence="CC0", real_world_size_m=2.5),
}

# --------------------------------------------------------------------------- surface classes

# set: detail set; normal: detail normal strength; grain: how much the detail albedo luminance
# modulates the baked albedo (kept small: 2-4 m blotches were rejected before); swap: rotate the
# set 90 deg; porosity: how much rain darkens it; specular: F0 scale (mineral 0.35, metal 0.5);
# micro_rough / macro_rough: roughness breakup amplitude at texture and >= 3 m scale;
# wet_rough_up / wet_rough_wall: roughness multiplier when wet (default 0.6 / 0.85).
SURFACE_CLASSES = {
    "plaster":     dict(set="plaster",    normal=0.6, grain=0.16, porosity=0.65, specular=0.35, micro_rough=0.05, macro_rough=0.08),
    "brick":       dict(set="brick",      normal=0.55, grain=0.10, porosity=0.70, specular=0.35, micro_rough=0.06, macro_rough=0.07),
    "wood":        dict(set="planks",     normal=0.65, grain=0.2, porosity=0.70, specular=0.35, micro_rough=0.06, macro_rough=0.08),
    "concrete":    dict(set="concrete",   normal=0.6, grain=0.16, porosity=0.55, specular=0.35, micro_rough=0.05, macro_rough=0.08),
    "tile_roof":   dict(set="rooftile",   normal=0.8, grain=0.2, porosity=0.60, specular=0.35, micro_rough=0.06, macro_rough=0.07),
    "metal_roof":  dict(set="corrugated", normal=0.7, grain=0.14, porosity=0.05, specular=0.50, micro_rough=0.05, macro_rough=0.10),
    # asbestos-cement / fibre-cement waves: corrugated profile at ~15 cm pitch, mineral response
    "fibrecement": dict(set="corrugated", tile_m=5.4, normal=0.55, grain=0.12, porosity=0.55, specular=0.35, micro_rough=0.05, macro_rough=0.08),
    "felt":        dict(set="concrete",   tile_m=2.0, normal=0.30, grain=0.05, porosity=0.20, specular=0.35, micro_rough=0.04, macro_rough=0.06),
    "steel":       dict(set="concrete",   normal=0.12, grain=0.03, porosity=0.05, specular=0.50, micro_rough=0.03, macro_rough=0.08),
    "asphalt":     dict(set="asphalt",    normal=0.45, grain=0.08, porosity=0.40, specular=0.35, micro_rough=0.04, macro_rough=0.06),
    "rubble":      dict(set="concrete",   tile_m=2.0, normal=0.45, grain=0.08, porosity=0.70, specular=0.35, micro_rough=0.06, macro_rough=0.08),
    # hay stays matte (Godot HAY_ROUGH 0.8, gate F7): rain does not gloss it
    "straw":       dict(set="straw",      normal=0.8, grain=0.28, porosity=0.0,  specular=0.30, micro_rough=0.05, macro_rough=0.04,
                        wet_rough_up=1.0, wet_rough_wall=1.0),
    # burnt hull: paint gone, dielectric soot and rust, ash on the deck
    "char":        dict(set="concrete",   tile_m=2.0, normal=0.40, grain=0.08, porosity=0.20, specular=0.30, micro_rough=0.06, macro_rough=0.10),
}

# Per-asset weathering knobs. eave_cm: where rain streaks start; roof_min_cm: up-facing pixels
# below this get the wall set (steps, plinth tops, rubble heaps); grime_cm: splash band height.
# deposit: dust / ash on up-facing pixels (ruins, wreck); stain: rust where the macro noise is high.
_BUILDING = dict(grime_cm=80.0, streak=0.22, deposit=0.0, stain=0.0, moss=0.20)
# tone_flatten: the ruin atlases are mosaics of differently toned islands (light plaster, brick,
# soot), and neighbouring wall faces landing on different islands read as a light/dark
# rectangle checker (gate); 0.75 evens out the island tones (prop_detail.FLATTEN_HLSL).
_RUIN = dict(grime_cm=60.0, streak=0.10, deposit=0.25, stain=0.0, moss=0.10, tone_flatten=0.75)

ASSET_CLASSES = {
    # house_h5: plaster (0.73, 0.64, 0.57), cherry tile roof, eave 3.0 m (build_ruins.py house1)
    "house_h5":           dict(_BUILDING, wall="plaster", roof="tile_roof",   eave_cm=300.0, roof_min_cm=200.0),
    # house_h6: plaster (0.76, 0.72, 0.60), green profiled-sheet roof, eave 6.0 m (house2)
    "house_h6":           dict(_BUILDING, wall="plaster", roof="metal_roof",  eave_cm=600.0, roof_min_cm=400.0),
    # house_h7: plaster (0.63, 0.67, 0.68), dark fibre-cement sheets, eave 2.9 m
    "house_h7":           dict(_BUILDING, wall="plaster", roof="fibrecement", eave_cm=290.0, roof_min_cm=200.0),
    # house_h8: grey-blue painted boards, oxide profiled sheet, eave 2.9 m
    "house_h8":           dict(_BUILDING, wall="wood",    roof="metal_roof",  eave_cm=290.0, roof_min_cm=200.0),
    # sheds: dark grey boards / dark brick / dark boards; slate-tile / felt / green sheet roofs
    "f8_shed":            dict(_BUILDING, wall="wood",    roof="tile_roof",   eave_cm=280.0, roof_min_cm=180.0),
    "f8_shed_brick":      dict(_BUILDING, wall="brick",   roof="felt",        eave_cm=240.0, roof_min_cm=180.0),
    "f8_shed_lean":       dict(_BUILDING, wall="wood",    roof="metal_roof",  eave_cm=208.0, roof_min_cm=180.0),
    # ruins: broken brick shells, no roof left; up-facing = rubble with plaster/brick dust
    "ruin_h1":            dict(_RUIN, wall="brick",   roof="rubble",     eave_cm=218.0, roof_min_cm=0.0),
    "ruin_h3":            dict(_RUIN, wall="brick",   roof="rubble",     eave_cm=232.0, roof_min_cm=0.0),
    # half ruins: the intact houses' plaster and roofs, sooted and broken on top
    "ruin_half_house1":   dict(_RUIN, wall="plaster", roof="tile_roof",  eave_cm=300.0, roof_min_cm=200.0),
    "ruin_half_house1_b": dict(_RUIN, wall="plaster", roof="tile_roof",  eave_cm=300.0, roof_min_cm=200.0),
    "ruin_half_house1_c": dict(_RUIN, wall="plaster", roof="tile_roof",  eave_cm=300.0, roof_min_cm=200.0),
    "ruin_half_house2":   dict(_RUIN, wall="plaster", roof="metal_roof", eave_cm=600.0, roof_min_cm=400.0),
}

# Multi-material props: (asset key prefix, substring of slot or glTF material name) -> class.
# Order matters: the first match wins.
SLOT_CLASSES = [
    ("bridge_", "asphalt", "asphalt"),
    ("bridge_", "deckplate", "steel"),
    ("bridge_", "steel", "steel"),
    ("bridge_", "abutment", "concrete"),
    ("bridge_", "wet", "concrete"),
    ("bridge_", "concrete", "concrete"),
    ("infra_pole", "steel", "steel"),
    ("infra_pole", "concrete", "concrete"),
    ("infra_fence", "fence", "wood"),
    ("infra_hay", "hay", "straw"),
    ("infra_hay", "straw", "straw"),
]
_PROP = dict(grime_cm=50.0, streak=0.0, deposit=0.0, stain=0.0, moss=0.10, eave_cm=0.0, roof_min_cm=0.0)
# Bridges stand in the river: a high waterline band instead of a 0.5 m splash band.
_BRIDGE = dict(_PROP, grime_cm=150.0, moss=0.15)
SLOT_FALLBACK = {"bridge": "concrete", "pole": "concrete", "fence": "wood", "hay": "straw"}

WRECK = dict(wall="char", roof="char", grime_cm=60.0, streak=0.0, deposit=0.15, stain=0.25, moss=0.0,   # 0.45 ash read as an intact tan hull under the fire light
             eave_cm=0.0, roof_min_cm=0.0)

# Actor kinds build_level.py tags ("kind:<kind>") that get the detail material.
TARGET_KINDS = ("house", "shed", "fence", "bridge", "rubble", "hay", "pole", "wreck")


def _kind_of_key(key):
    for pre, kind in (("bridge_", "bridge"), ("infra_pole", "pole"), ("infra_fence", "fence"), ("infra_hay", "hay")):
        if key.startswith(pre):
            return kind
    return None


def classify(asset_key, slot_names=(), kind=None):
    """-> (profile dict with wall/roof classes and weathering knobs, matched: bool, note).

    asset_key: asset_map.json key; slot_names: names to match for multi-material props (slot name,
    source material name). Never raises: an unmatched slot gets a fallback class and matched=False."""
    if kind == "wreck" or (asset_key or "").startswith("units_"):
        return dict(WRECK), True, "wreck"
    if asset_key in ASSET_CLASSES:
        return dict(ASSET_CLASSES[asset_key]), True, "asset"
    names = [str(n).lower() for n in slot_names if n]
    for pre, sub, cls in SLOT_CLASSES:
        if asset_key and asset_key.startswith(pre) and any(sub in n for n in names):
            base = _BRIDGE if pre == "bridge_" else _PROP
            return dict(base, wall=cls, roof=cls), True, "slot:" + sub
    k = _kind_of_key(asset_key or "") or kind
    cls = SLOT_FALLBACK.get(k, "concrete")
    base = _BRIDGE if k == "bridge" else _PROP
    return dict(base, wall=cls, roof=cls), False, "fallback:%s" % k


def class_params(cls):
    """Merged detail-set + class numbers for one surface class."""
    c = dict(SURFACE_CLASSES[cls])
    s = DETAIL_SETS[c["set"]]
    out = dict(s)
    out.update(c)
    out.setdefault("swap", 0.0)
    out.setdefault("wet_rough_up", 0.6)
    out.setdefault("wet_rough_wall", 0.85)
    return out


# --------------------------------------------------------------------------- self-test

def _glb_material_names(path):
    import struct
    with open(path, "rb") as f:
        b = f.read()
    n = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + n])
    return [m.get("name", "") for m in j.get("materials", [])]


def selftest(state_dir=None):
    here = os.path.dirname(os.path.abspath(__file__))
    state_dir = state_dir or os.path.join(here, "state")
    amap = json.load(open(os.path.join(state_dir, "asset_map.json")))["assets"]
    for cls in SURFACE_CLASSES:
        p = class_params(cls)
        assert p["tex"] == DETAIL_SETS[SURFACE_CLASSES[cls]["set"]]["tex"], cls
        assert 0.0 <= p["porosity"] <= 1.0 and 0.0 < p["tile_m"] < 10.0, cls
    for prof in list(ASSET_CLASSES.values()) + [WRECK]:
        assert prof["wall"] in SURFACE_CLASSES and prof["roof"] in SURFACE_CLASSES, prof
    checked, rows = 0, []
    for key, rec in sorted(amap.items()):
        if key.startswith(("forest_", "vegetation_")):
            continue
        if key.startswith("units_"):
            prof, ok, note = classify(key, kind="wreck")
            rows.append((key, "-", prof["wall"], prof["roof"], note))
            continue
        src = rec.get("source", "")
        names = _glb_material_names(src) if os.path.isfile(src) else []
        if key in ASSET_CLASSES:
            prof, ok, note = classify(key, names)
            assert ok, key
            rows.append((key, ",".join(names), prof["wall"], prof["roof"], note))
            checked += 1
            continue
        assert names, "%s: GLB %s not readable" % (key, src)
        for nm in names:
            prof, ok, note = classify(key, [nm])
            assert ok, "%s slot %s fell back (%s)" % (key, nm, note)
            rows.append((key, nm, prof["wall"], prof["roof"], note))
        checked += 1
    for r in rows:
        print("%-26s %-22s wall=%-11s roof=%-11s %s" % r)
    print("selftest OK: %d prop assets, %d rows, every slot matched" % (checked, len(rows)))


if __name__ == "__main__":
    selftest(sys.argv[1] if len(sys.argv) > 1 else None)
