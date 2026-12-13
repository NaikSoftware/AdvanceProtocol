"""Build /Game/Maps/River from Tools/out and the imported assets.

Run in a FULL, rendering editor (landscape merges and merged reads need it; a -run=pythonscript
commandlet is not enough):
    UnrealEditor RiverProto.uproject -ExecutePythonScript=/abs/Tools/ue/build_level.py
Prerequisites: import_assets.py (writes Tools/ue/state/asset_map.json, texture_map.json).
materials.py is called automatically when a material is missing.

Idempotent: if the map exists it is loaded, every actor tagged "RiverProto" and every
landscape is deleted, and everything is rebuilt. Env:
    RIVER_SKIP=landscape,water,roads,props,lights,cameras,haze,rain   skip parts (debugging)
    RIVER_QUIT=1                                                      quit when done
Writes Tools/ue/state/cameras.json (for capture.py) and state/build_report.json.
"""

import json
import math
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import river_common as rc  # noqa: E402
import ue_util as uu       # noqa: E402
import materials           # noqa: E402

SKIP = set(filter(None, os.environ.get("RIVER_SKIP", "").split(",")))
EDIT_LAYER = "Layer"      # CreateLandscape makes one edit layer named "Layer" (LandscapeEditorSubsystem.h)
PLANE_MESH = "/Engine/BasicShapes/Plane"
RIVER_PLANE_MESH = "/Engine/EditorMeshes/Dataflow/SM_Dataflow_Plane"     # 100 x 100 uu, 10 x 10 quads
RAIN_SYSTEM = "/Game/FX/NS_Rain"
CLOUD_MATERIAL = "/Engine/EngineSky/VolumetricClouds/m_SimpleVolumetricCloud_Inst"
SKY_CUBEMAP = "/Engine/EngineResources/GrayLightTextureCube"

log = uu.make_log("build_level")
report = {}


# --------------------------------------------------------------------------- level

def water_brushes():
    """Water landscape brush managers the Water editor module spawns on its own (untagged).

    WaterEditorModule spawns one per landscape when a landscape-affecting water body is placed;
    AWaterLandscapeBrush lives in a Private header, so it is matched by class name.
    """
    out = []
    for a in uu.actor_sub().get_all_level_actors():
        n = a.get_class().get_name()
        if "WaterBrushManager" in n or "WaterLandscapeBrush" in n:
            out.append(a)
    return out


def open_or_create_level():
    ls = uu.level_sub()
    if uu.eal().does_asset_exist(rc.MAP_PATH):
        if not ls.load_level(rc.MAP_PATH):
            raise RuntimeError("load_level(%s) failed" % rc.MAP_PATH)
        old = uu.tagged_actors() + water_brushes()
        if old:
            uu.actor_sub().destroy_actors(old)
        for land in uu.landscape_sub().get_landscapes():
            uu.landscape_sub().delete_landscape(land)
        log.info("loaded %s, removed %d tagged actors and old landscapes" % (rc.MAP_PATH, len(old)))
    else:
        uu.ensure_dir(rc.MAP_PATH.rsplit("/", 1)[0])
        # Non-World-Partition level: keeps the 16x16-component landscape in one actor.
        if not ls.new_level(rc.MAP_PATH, False):
            raise RuntimeError("new_level(%s) failed" % rc.MAP_PATH)
        log.info("created %s" % rc.MAP_PATH)


# --------------------------------------------------------------------------- landscape

def load_or_create_layer_info(name):
    path = "%s/%s_LayerInfo" % (rc.CONTENT_LANDSCAPE, name)
    info = uu.load(path)
    if info is None:
        uu.ensure_dir(rc.CONTENT_LANDSCAPE)
        info = uu.landscape_sub().create_target_layer_info(name, rc.CONTENT_LANDSCAPE)
        uu.save(info)
        log.info("created layer info %s" % path)
    return info


def build_landscape():
    spec = rc.load_landscape_spec()
    sub = uu.landscape_sub()
    mat = uu.load(rc.CONTENT_MATERIALS + "/MI_RiverLandscape") or unreal.load_asset(rc.CONTENT_MATERIALS + "/M_RiverLandscape")
    centre = rc.landscape_centre_cm(spec)
    sx, sy, sz = spec["scale_cm"]
    comps = spec["components"]
    land = sub.create_landscape(uu.vec(*centre), uu.rot(0, 0, 0), uu.vec(sx, sy, sz),
                                unreal.IntPoint(comps[0], comps[1]), int(spec["sections_per_component"]),
                                int(spec["quads_per_section"]), mat, 2)
    uu.tag_actor(land, "River_Landscape", "River")
    loc = land.get_actor_location()
    want = spec["location_cm"]
    if abs(loc.x - want[0]) > 1 or abs(loc.y - want[1]) > 1:
        raise RuntimeError("landscape min corner %s != landscape.json location_cm %s" % (loc, want))
    res = sub.get_landscape_resolution(land)
    if (res.x, res.y) != tuple(spec["resolution"]):
        raise RuntimeError("landscape resolution %s != %s" % (res, spec["resolution"]))
    log.info("landscape created: corner %s, resolution %dx%d, scale %s" % (loc, res.x, res.y, spec["scale_cm"]))

    sub.import_heightmap_from_file(land, EDIT_LAYER, rc.gen_path(spec["heightmap"]), False, False)
    log.info("heightmap imported from %s" % spec["heightmap"])

    existing = [str(n) for n in land.get_target_layer_names(False)]
    for layer in spec["layer_order"]:
        info = load_or_create_layer_info(layer)
        if layer in existing:
            land.set_target_layer_info(layer, info)
        else:
            land.add_target_layer(layer, info)
    for layer in spec["layer_order"]:
        sub.import_weightmap_from_file(land, EDIT_LAYER, layer, rc.gen_path(spec["layers"][layer]), False, False)
    log.info("weightmaps imported: %s" % spec["layer_order"])

    # Sanity: merged heights within landscape.json height_range_m (needs a rendering editor).
    try:
        h = sub.get_heightmap_data(land, "")
        lo, hi = min(h), max(h)
        r = spec.get("height_range_m", [lo / 100, hi / 100])
        log.info("merged heights cm: %.1f .. %.1f (spec %.1f .. %.1f)" % (lo, hi, r[0] * 100, r[1] * 100))
        if abs(lo - r[0] * 100) > 20 or abs(hi - r[1] * 100) > 20:
            log.warn("height range differs from landscape.json by more than 20 cm")
    except Exception as exc:  # noqa: BLE001
        log.warn("merged height readback skipped: %s" % exc)

    # Wetness stays at the material default (0.55); the proxy setter only reaches a landscape
    # using dynamic material instances, so it is not used here.
    report["landscape"] = {"resolution": [res.x, res.y], "layers": spec["layer_order"]}
    return land


# --------------------------------------------------------------------------- water

# What draws the river: "body" = the WaterBodyRiver with M_RiverWaterBody (river_water.py),
# "ribbon" = the opaque spline-mesh ribbon River_Surface (the fallback while the body drew
# nothing; see rebuild_water_render_data). Only the chosen one is built.
WATER_SURFACE = os.environ.get("RIVER_WATER_SURFACE", "body")
# The water level sits this far below the spline's z_cm (the bank toe). Godot's river is a flat
# plane whose shoreline is where it cuts the terrain; at z_cm the UE channel showed ~1.35x
# Godot's width (z6, 280 px vs 205 px). The bed falls ~113 cm over ~4 m from the toe
# (gen_river.river_fields), so 40 cm lower pulls each shore ~1.6 m in.
WATER_DROP_CM = float(os.environ.get("RIVER_WATER_DROP_CM", "40"))

def build_water():
    river = rc.load_river_points()
    pts = river["points"]
    x0, y0, x1, y1 = rc.landscape_extent_cm(rc.load_landscape_spec())
    zone = uu.spawn(unreal.WaterZone, ((x0 + x1) / 2, (y0 + y1) / 2, 0), label="River_WaterZone",
                    folder="River/Water")
    uu.set_props(zone, {"zone_extent": unreal.Vector2D(x1 - x0, y1 - y0)}, log, "WaterZone")

    # EditorActorSubsystem spawns through TryPlacingActorFromObject, i.e. the Water actor factory,
    # so the body gets its default materials (incl. the water info material). The zone above
    # exists first, so the Water editor module does not add a second one.
    body = uu.spawn(unreal.WaterBodyRiver, (0, 0, 0), label="River_Water", folder="River/Water")
    comp = body.get_water_body_component()
    # The bed is already carved into the heightmap; never let the water brush touch it.
    uu.set_props(comp, {"affects_landscape": False}, log, "WaterBodyComponent")
    # Rivers default to affecting the landscape, so the editor module may already have added a
    # brush manager to the landscape on placement: remove it before it carves anything.
    brushes = water_brushes()
    if brushes:
        uu.actor_sub().destroy_actors(brushes)
        log.info("removed %d auto-spawned water brush manager(s)" % len(brushes))
    zones = [a for a in uu.actor_sub().get_all_level_actors() if isinstance(a, unreal.WaterZone)]
    if len(zones) > 1:
        log.warn("%d water zones in level (expected 1)" % len(zones))
    if WATER_SURFACE == "body":
        import river_water
        river_water.log = log
        comp.set_water_material(river_water.ensure(materials.Graph, materials, log,
                                                   force=os.environ.get("RIVER_FORCE_WATER_MATERIAL") == "1"))
    else:
        mi = uu.load(rc.CONTENT_MATERIALS + "/MI_RiverWater")
        if mi:
            comp.set_water_material(mi)

    spline = body.get_water_spline()
    spline.clear_spline_points(False)
    drop = WATER_DROP_CM if WATER_SURFACE == "body" else 0.0
    for p in pts:
        spline.add_spline_point(uu.vec(p["x_cm"], p["y_cm"], p["z_cm"] - drop), unreal.SplineCoordinateSpace.WORLD, False)
    spline.update_spline()
    sync_water_spline(spline)

    # SetRiverWidth/DepthAtSplineInputKey index the metadata points without a bounds check,
    # so only call them once the metadata has one point per spline point (synced above).
    n = spline.get_number_of_spline_points()
    if n != len(pts):
        raise RuntimeError("water spline has %d points, expected %d" % (n, len(pts)))
    for i, p in enumerate(pts):
        comp.set_river_width_at_spline_input_key(float(i), float(p["width_cm"]))   # full width
        comp.set_river_depth_at_spline_input_key(float(i), float(p["depth_cm"]))
    sync_water_spline(spline)
    bad = [i for i, p in enumerate(pts)
           if abs(comp.get_river_width_at_spline_input_key(float(i)) - p["width_cm"]) > 1.0]
    if bad:
        log.warn("river width readback mismatch at %d keys (first %s)" % (len(bad), bad[:5]))
    else:
        log.info("river spline: %d points, widths %.0f..%.0f cm, depths set" %
                 (n, min(p["width_cm"] for p in pts), max(p["width_cm"] for p in pts)))
    rebuild_water_render_data(comp)
    info = water_info_bounds(body)
    span = info.get("WaterInfoMeshComponent", {}).get("span_x_cm", 0.0)
    want = max(p["x_cm"] for p in pts) - min(p["x_cm"] for p in pts)
    if span < 0.9 * want:
        log.warn("water info mesh spans %.0f cm in X, river spline %.0f cm: stale render data" % (span, want))
    report["water"] = {"points": n, "width_mismatch": len(bad), "info_mesh": info,
                       "render_data_rebuilt": WATER_REBUILD, "surface": WATER_SURFACE, "drop_cm": drop}
    return body


# The WaterBodyRiver draws nothing unless its render data (the WaterInfo meshes that the
# water zone renders into its WaterInfo texture, which the water mesh reads) is rebuilt after
# the spline is set. K2_SynchronizeAndBroadcastDataChange broadcasts an *Interactive* change,
# and the Water editor setting bUpdateWaterMeshDuringInteractiveChanges defaults to false, so
# UWaterBodyComponent::OnWaterBodyChanged skips UpdateWaterBodyRenderData(): the info meshes
# keep the 3-point factory river at Z=0 (X 0..107 m) while the real river spans 420 m at
# Z -2.8..-1.9 m. SetWaterBodyStaticMeshEnabled calls UpdateWaterBodyRenderData()
# unconditionally, so toggling it twice is a full rebuild. Must stay after the last sync.
WATER_REBUILD = os.environ.get("RIVER_WATER_REBUILD", "1") == "1"


def rebuild_water_render_data(comp):
    if not WATER_REBUILD:
        log.warn("RIVER_WATER_REBUILD=0: water render data left as the factory built it")
        return
    old = comp.get_editor_property("static_mesh_settings").get_editor_property("enable_water_body_static_mesh")
    comp.set_water_body_static_mesh_enabled(not old)
    comp.set_water_body_static_mesh_enabled(old)


def water_info_bounds(body):
    out = {}
    for c in body.get_components_by_class(unreal.WaterBodyInfoMeshComponent):
        mesh = c.get_editor_property("static_mesh")
        if mesh:
            b = mesh.get_bounding_box()
            out[c.get_name()] = {"min_cm": [round(b.min.x), round(b.min.y), round(b.min.z)],
                                 "max_cm": [round(b.max.x), round(b.max.y), round(b.max.z)],
                                 "span_x_cm": round(b.max.x - b.min.x)}
    return out


def sync_water_spline(spline):
    # UFUNCTION K2_SynchronizeAndBroadcastDataChange (DisplayName only, no ScriptName meta), so
    # PyGenUtil keeps the K2_ prefix in the Python name.
    for name in ("k2_synchronize_and_broadcast_data_change", "synchronize_and_broadcast_data_change"):
        fn = getattr(spline, name, None)
        if fn:
            fn()
            return
    log.warn("WaterSplineComponent sync function not found")


RIVER_SURFACE_WIDEN = 0.8     # 1.3 read ~1.6x Godot's width; 1.0 still ~1.25x at z12 (gate F8: 104-126 px vs 81-90)


def build_river_surface():
    """Visible river surface: plane spline meshes at the water level along the dense spline.

    See materials.build_river_surface: the WaterBodyRiver water mesh draws no pixels here, so this
    ribbon is what the frames show. It is widened so the terrain, not the ribbon edge, makes the
    shoreline.
    """
    if WATER_SURFACE != "ribbon":
        log.info("river surface ribbon skipped (RIVER_WATER_SURFACE=%s)" % WATER_SURFACE)
        report["river_surface_segments"] = 0
        return
    pts = rc.load_river_points()["points"]
    # A 10 x 10 grid plane, not BasicShapes/Plane (2 triangles): with the ribbon edge now the
    # shoreline (RIVER_SURFACE_WIDEN 0.8), 2.7 m straight chords showed as corners on every bend.
    plane = unreal.load_asset(RIVER_PLANE_MESH) or unreal.load_asset(PLANE_MESH)
    mat = uu.load(rc.CONTENT_MATERIALS + "/M_RiverSurface")
    actor = uu.spawn(unreal.StaticMeshActor, (0, 0, 0), label="River_Surface", folder="River/Water")
    P = [(p["x_cm"], p["y_cm"], p["z_cm"]) for p in pts]
    n = len(P)
    for i in range(n - 1):
        a, b = P[i], P[i + 1]
        pa, pb = P[max(i - 1, 0)], P[min(i + 2, n - 1)]
        ta = tuple(0.5 * (b[k] - pa[k]) for k in range(3))
        tb = tuple(0.5 * (pb[k] - a[k]) for k in range(3))
        sm = uu.add_component(actor, unreal.SplineMeshComponent, log)
        sm.set_static_mesh(plane)
        if mat:
            sm.set_material(0, mat)
        sm.set_start_and_end(uu.vec(*a), uu.vec(*ta), uu.vec(*b), uu.vec(*tb), False)
        sm.set_start_scale(unreal.Vector2D(pts[i]["width_cm"] * RIVER_SURFACE_WIDEN / 100.0, 1.0), False)
        sm.set_end_scale(unreal.Vector2D(pts[i + 1]["width_cm"] * RIVER_SURFACE_WIDEN / 100.0, 1.0), True)
        sm.set_collision_enabled(unreal.CollisionEnabled.NO_COLLISION)
        sm.set_editor_property("receives_decals", False)
        sm.set_editor_property("cast_shadow", False)
    log.info("river surface ribbon: %d segments" % (n - 1))
    report["river_surface_segments"] = n - 1


# --------------------------------------------------------------------------- roads

# Asphalt as wide as Godot draws it (gate F2): roads.json's 4.6 m read ~0.35x of the Godot road
# at z6; Godot's asphalt is ~0.75 tile, the width of the centre bridge deck it joins.
ASPHALT_WIDTH_CM = 600.0
# Every bridge gets a dark wet asphalt deck (gate F4): the bare concrete deck was the brightest
# surface on the board (L* 44); narrower than the road so it stays inside the parapets.
DECK_WIDTH_CM = 540.0
DECK_LIFT_CM = 3.0
DECK_LIFT_FLOATING_CM = 16.0   # the pontoon deck stands above deck_top_z_cm; at 3 cm the overlay hid under it


def build_roads():
    plane = unreal.load_asset(PLANE_MESH)
    mats = {"asphalt": uu.load(rc.CONTENT_MATERIALS + "/MI_Road_Asphalt"),
            "dirt": uu.load(rc.CONTENT_MATERIALS + "/MI_Road_Dirt")}
    total = decks = 0
    bridges = [it for it in rc.load_placements()["items"] if it["kind"] == "bridge"]
    for road in rc.load_roads()["roads"]:
        deck = rc.road_segments(road, stride=2, bridges=True)
        if deck:
            mx, my = deck[len(deck) // 2][0][:2]
            near = min(bridges, key=lambda b: (b["x_cm"] - mx) ** 2 + (b["y_cm"] - my) ** 2)
            lift = DECK_LIFT_FLOATING_CM if (near.get("extra") or {}).get("floats") else DECK_LIFT_CM
            deck = [(tuple(p0[:2]) + (p0[2] + lift,), t0, tuple(p1[:2]) + (p1[2] + lift,), t1)
                    for (p0, t0, p1, t1) in deck]
        if deck:
            actor = uu.spawn(unreal.StaticMeshActor, (0, 0, 0), label="BridgeDeck_%02d" % road["id"],
                             folder="River/Roads")
            for k, (p0, t0, p1, t1) in enumerate(deck):
                sm = uu.add_component(actor, unreal.SplineMeshComponent, log)
                # Expansion joint (M_RoadRibbon, custom primitive data 0) at the deck ends and
                # every third 4 m segment.
                sm.set_default_custom_primitive_data_float(0, 1.0 if (k % 3 == 0 or k == len(deck) - 1) else 0.0)
                sm.set_static_mesh(plane)
                sm.set_material(0, mats["asphalt"])
                sm.set_start_and_end(uu.vec(*p0), uu.vec(*t0), uu.vec(*p1), uu.vec(*t1), False)
                sm.set_start_scale(unreal.Vector2D(DECK_WIDTH_CM / 100.0, 1.0), False)
                sm.set_end_scale(unreal.Vector2D(DECK_WIDTH_CM / 100.0, 1.0), True)
                sm.set_collision_enabled(unreal.CollisionEnabled.NO_COLLISION)
                sm.set_editor_property("cast_shadow", False)
                decks += 1
        # Roads off the decks are drawn by the landscape material from the baked road field
        # (Tools/gen_ground_fields.py): ribbons overlapped at junctions with a straight seam.
        segs = rc.road_segments(road, stride=2) if os.environ.get("RIVER_ROAD_RIBBONS") == "1" else []
        if not segs:
            continue
        actor = uu.spawn(unreal.StaticMeshActor, (0, 0, 0), label="Road_%02d_%s" % (road["id"], road["surface"]),
                         folder="River/Roads")
        width = ASPHALT_WIDTH_CM if road["surface"] == "asphalt" else float(road["width_cm"])
        width_scale = width / 100.0     # Plane is 100 uu wide
        for (p0, t0, p1, t1) in segs:
            sm = uu.add_component(actor, unreal.SplineMeshComponent, log)
            sm.set_static_mesh(plane)
            sm.set_material(0, mats.get(road["surface"]) or mats["dirt"])
            sm.set_start_and_end(uu.vec(*p0), uu.vec(*t0), uu.vec(*p1), uu.vec(*t1), False)
            sm.set_start_scale(unreal.Vector2D(width_scale, 1.0), False)
            sm.set_end_scale(unreal.Vector2D(width_scale, 1.0), True)
            sm.set_collision_enabled(unreal.CollisionEnabled.NO_COLLISION)
            total += 1
    log.info("roads: %d spline-mesh segments, %d bridge-deck segments" % (total, decks))
    report["road_segments"] = total
    report["deck_segments"] = decks


# --------------------------------------------------------------------------- props

def load_asset_map():
    path = os.path.join(rc.STATE_DIR, "asset_map.json")
    if not os.path.isfile(path):
        raise RuntimeError("%s missing: run import_assets.py first" % path)
    return rc.load_json(path)


def pick_mesh(amap, item, idx):
    rec = amap["assets"].get(item["asset"])
    if rec is None:
        return None
    names = list(rec["meshes"].keys())
    fixed = item.get("variant_names")
    if fixed:
        cands = sorted(n for n in names if rc.usable_variant(n) and any(f in n.lower() for f in fixed))
        if cands:
            return rec["meshes"][rc.stable_pick(cands, item["asset"], idx, round(item["x_cm"]), round(item["y_cm"]))]
    if rec.get("library"):
        cands = rc.variant_candidates(item["asset"], item["kind"], item.get("extra"), names)
        name = rc.stable_pick(cands, item["asset"], idx)
    else:
        name = sorted(names)[0]
    return rec["meshes"][name]


def item_transform(item, amap):
    """(location, rotator, scale, transform) for one placement."""
    yaw = rc.yaw_for_item(item, None, amap.get("yaw_offsets", {}))
    s = float(item.get("scale", 1.0)) * float(amap.get("extra_scale", 1.0))
    w = s * float(item.get("crown_wide", 1.0))       # Godot's WIDE crowns: wider than tall
    loc, r, sc = uu.vec(item["x_cm"], item["y_cm"], item["z_cm"]), uu.rot(0, yaw, 0), uu.vec(w, w, s)
    return loc, r, sc, unreal.Transform(loc, r, sc)


SHADOW_KINDS = ("unit", "bridge", "wreck")
WET_KINDS = ("house", "shed", "fence", "bridge", "rubble", "hay", "pole")
WET_DIR = "/Game/Materials/Wet"
WET_ALBEDO = 0.75         # walls x0.75 when wet (brief 4 #17)
WET_ROUGH = (0.5, 0.25)   # roughness x0.5, not below 0.25: roofs 0.25-0.35, sheen on decks
_wet_cache = {}


def wet_overrides(comp, albedo=(WET_ALBEDO,) * 3, rough=None, tag=""):
    """Rain-wet copy of every glTF material slot (child instance: BaseColorFactor and RoughnessFactor),
    set on the component only, so the imported assets stay untouched. rough: a fixed roughness
    floor instead of the WET_ROUGH rule (hay stays matte)."""
    mel = unreal.MaterialEditingLibrary
    for i, src in enumerate(comp.get_materials()):
        if src is None or not isinstance(src, unreal.MaterialInstance):
            continue
        path = src.get_path_name()
        mi = _wet_cache.get(path + tag)
        if mi is None:
            name = "MIW_" + path.split("/")[-3] + "_" + src.get_name() + tag
            mi, _ = uu.create_asset(name, WET_DIR, unreal.MaterialInstanceConstant,
                                    unreal.MaterialInstanceConstantFactoryNew())
            mel.set_material_instance_parent(mi, src)
            try:
                r = mel.get_material_instance_scalar_parameter_value(src, "RoughnessFactor")
            except Exception:  # noqa: BLE001
                r = 1.0
            try:
                c = mel.get_material_instance_vector_parameter_value(src, "BaseColorFactor")
            except Exception:  # noqa: BLE001
                c = unreal.LinearColor(1, 1, 1, 1)
            mel.set_material_instance_vector_parameter_value(
                mi, "BaseColorFactor", unreal.LinearColor(c.r * albedo[0], c.g * albedo[1], c.b * albedo[2], c.a))
            mel.set_material_instance_scalar_parameter_value(
                mi, "RoughnessFactor", max(rough, r) if rough is not None else max(WET_ROUGH[1], r * WET_ROUGH[0]))
            mel.update_material_instance(mi)
            uu.save(mi)
            _wet_cache[path + tag] = mi
        comp.set_material(i, mi)


def build_props():
    amap = load_asset_map()
    pl = rc.load_placements()
    # Comparison build: Godot's meadow/yard density, Godot's house models, no live units (the Godot
    # frames are taken with units hidden; RIVER_UNITS=1 puts them back), reeds off the deep water.
    items = rc.comparison_items(pl, rc.load_river_points()["points"], units=os.environ.get("RIVER_UNITS") == "1")
    groups = rc.group_items({"items": items})
    counts, missing = {}, {}
    instanced = {}
    for kind, items in groups.items():
        for idx, item in items:
            mesh_path = pick_mesh(amap, item, idx)
            if mesh_path is None:
                missing[item["asset"]] = missing.get(item["asset"], 0) + 1
                continue
            loc, r, sc, xf = item_transform(item, amap)
            if kind in rc.INSTANCED_KINDS:
                instanced.setdefault((kind, mesh_path), []).append(xf)
                continue
            mesh = unreal.load_asset(mesh_path)
            a = uu.actor_sub().spawn_actor_from_object(mesh, loc, r)
            a.set_actor_scale3d(sc)
            # Overcast River: only units and bridge decks keep a (faint) sun shadow; Godot draws no
            # building, fence or pole shadows on this map, and Lumen sky occlusion grounds them.
            if kind not in SHADOW_KINDS:
                a.static_mesh_component.set_editor_property("cast_shadow", False)
            if kind == "hay":
                hay_variation(a, item)
                # Wet straw, not three identical saturated yellow bales (gate F7).
                k = rc.stable_pick(range(len(rc.HAY_SHADES)), "hay", round(item["x_cm"]), round(item["y_cm"]))
                f = rc.HAY_SHADES[k]
                wet_overrides(a.static_mesh_component, tuple(c * f for c in rc.HAY_WET), rc.HAY_ROUGH, "_hay%d" % k)
            elif kind in WET_KINDS:
                wet_overrides(a.static_mesh_component)
            uu.tag_actor(a, "%s_%04d_%s" % (kind, idx, item["asset"]), "River/" + kind.capitalize(),
                         extra_tags=("kind:" + kind,))
            counts[kind] = counts.get(kind, 0) + 1
    for (kind, mesh_path), xfs in sorted(instanced.items()):
        mesh = unreal.load_asset(mesh_path)
        actor = uu.spawn(unreal.StaticMeshActor, (0, 0, 0), label="HISM_%s_%s" % (kind, mesh_path.rsplit("/", 1)[-1]),
                         folder="River/Foliage/" + kind.capitalize(), extra_tags=("kind:" + kind,))
        hism = uu.add_component(actor, unreal.HierarchicalInstancedStaticMeshComponent, log)
        hism.set_static_mesh(mesh)
        hism.set_collision_enabled(unreal.CollisionEnabled.NO_COLLISION)
        # Trees never cast through the light (brief 3c); the border and rut decals must not
        # print onto crowns.
        hism.set_editor_property("cast_shadow", False)
        hism.set_editor_property("receives_decals", False)
        hism.add_instances(xfs, False, True)          # world-space transforms
        counts[kind] = counts.get(kind, 0) + len(xfs)
    if missing:
        log.warn("placements skipped, asset not imported: %s" % missing)
    gates = sum(1 for _, it in groups.get("fence", []) if (it.get("extra") or {}).get("visible_intervals_cm"))
    if gates:
        log.warn("%d fences carry gate intervals; meshes are placed whole (gate clipping not implemented)" % gates)
    if pl.get("wires"):
        log.info("%d power-line wires: drawn by build_wires.py (run it after this build)" % len(pl["wires"]))
    log.info("props placed: %s" % counts)
    report["props"] = counts
    report["props_missing"] = missing


# --------------------------------------------------------------------------- lights & post

def build_lights():
    """Overcast late-autumn rig per visual_brief.md / river.tres. All values are [starting value]."""
    sun = uu.spawn(unreal.DirectionalLight, (0, 0, 5000), rc.SUN_ROTATION, label="Sun", folder="River/Light")
    lc = sun.get_component_by_class(unreal.DirectionalLightComponent)
    # ADirectionalLight defaults to Stationary; nothing is baked here, so make it Movable.
    lc.set_mobility(unreal.ComponentMobility.MOVABLE)
    uu.set_props(lc, {
        # Overcast: the sky light below is the key light. A 1500 lux warm sun gave hard tree shadows
        # (dL* -20) and a sunny-afternoon read; at 250 lux a unit shadow is a faint smudge.
        "intensity": 250.0,
        "specular_scale": 0.0,                     # no sun glint on the glossy river (overcast)
        "light_color": unreal.Color(r=225, g=233, b=245, a=255),   # river.tres light (0.86, 0.89, 0.93)
        "light_source_angle": 40.0,                # wide penumbra (brief 3c: > 1 m)
        "shadow_amount": 0.35,                     # river.tres shadow_opacity
        "atmosphere_sun_light": True,
        "cast_cloud_shadows": True,
        "cloud_shadow_strength": 0.35,             # river.tres cloud_shadow_strength
        "cloud_shadow_on_surface_strength": 0.35,
    }, log, "Sun")

    uu.spawn(unreal.SkyAtmosphere, (0, 0, 0), label="SkyAtmosphere", folder="River/Light")

    sky = uu.spawn(unreal.SkyLight, (0, 0, 2000), label="SkyLight", folder="River/Light")
    sc = sky.get_component_by_class(unreal.SkyLightComponent)
    sc.set_mobility(unreal.ComponentMobility.MOVABLE)   # USkyLightComponent defaults to Stationary
    # A uniform grey cubemap, not the real-time capture: the captured SkyAtmosphere is lit only by
    # the sun (sun 0 -> black frame), so an overcast key light has to come from a fixed sky.
    # Intensity is in cubemap units against the manual EV7 exposure (f/8, 1/32 s, ISO 100, +4).
    uu.set_props(sc, {
        "real_time_capture": False,
        "source_type": unreal.SkyLightSourceType.SLS_SPECIFIED_CUBEMAP,
        "cubemap": unreal.load_asset(SKY_CUBEMAP),
        "intensity": 420.0,
        "light_color": unreal.Color(r=235, g=240, b=250, a=255),   # neutral-cool overcast sky
        "lower_hemisphere_is_black": False,
        "lower_hemisphere_color": uu.lin(0.10, 0.11, 0.12),
    }, log, "SkyLight")
    sc.recapture_sky()

    cloud = uu.spawn(unreal.VolumetricCloud, (0, 0, 0), label="VolumetricCloud", folder="River/Light")
    cc = cloud.get_component_by_class(unreal.VolumetricCloudComponent)
    uu.set_props(cc, {"layer_bottom_altitude": 0.8, "layer_height": 4.0}, log, "VolumetricCloud")
    overcast_cloud_material(cc)

    fog = uu.spawn(unreal.ExponentialHeightFog, (0, 0, -500), label="HeightFog", folder="River/Light")
    fc = fog.get_component_by_class(unreal.ExponentialHeightFogComponent)
    uu.set_props(fc, {
        "fog_density": 0.003,                      # faint airlight only; board must stay clear (<= 2 L*)
        "fog_height_falloff": 0.2,
        "fog_inscattering_luminance": uu.lin(*rc.HAZE_COLOR_LINEAR),
        "enable_volumetric_fog": False,
    }, log, "HeightFog")

    build_post_process()


def overcast_cloud_material(cc):
    parent = uu.load(CLOUD_MATERIAL)
    if parent is None:
        log.warn("engine cloud material %s not found; default cloud material kept" % CLOUD_MATERIAL)
        return
    mi, _ = uu.create_asset("MI_OvercastCloud", rc.CONTENT_MATERIALS, unreal.MaterialInstanceConstant,
                            unreal.MaterialInstanceConstantFactoryNew())
    unreal.MaterialEditingLibrary.set_material_instance_parent(mi, parent)
    names = [str(n) for n in unreal.MaterialEditingLibrary.get_scalar_parameter_names(parent)]
    log.info("cloud material scalar params: %s" % names)
    # Parameter names live in the engine content asset, not C++; matched by keyword.  # UNVERIFIED
    for n in names:
        low = n.lower()
        if "coverage" in low:
            unreal.MaterialEditingLibrary.set_material_instance_scalar_parameter_value(mi, n, 1.0)
        elif "density" in low:
            unreal.MaterialEditingLibrary.set_material_instance_scalar_parameter_value(mi, n, 0.6)
    unreal.MaterialEditingLibrary.update_material_instance(mi)
    uu.save(mi)
    uu.set_props(cc, {"material": mi}, log, "VolumetricCloud.material")  # UNVERIFIED (TSoftObjectPtr assign)


def build_post_process():
    ppv = uu.spawn(unreal.PostProcessVolume, (0, 0, 0), label="PostProcess", folder="River/Light")
    uu.set_props(ppv, {"unbound": True}, log, "PostProcessVolume")
    s = ppv.get_editor_property("settings")
    # bOverride_X -> "override_x" Python spelling is derived from PyGenUtil rules.  # UNVERIFIED
    # Manual exposure (no pumping while panning). EV100 = log2(N^2 / t) at ISO 100:
    # f/8, 1/32 s -> 11.0 (brief: EV100 ~10-11) [starting value].
    vals = {
        "override_auto_exposure_method": True, "auto_exposure_method": unreal.AutoExposureMethod.AEM_MANUAL,  # UNVERIFIED (enum spelling)
        "override_auto_exposure_apply_physical_camera_exposure": True,
        "auto_exposure_apply_physical_camera_exposure": True,
        "override_camera_iso": True, "camera_iso": 100.0,
        "override_camera_shutter_speed": True, "camera_shutter_speed": 32.0,
        "override_depth_of_field_fstop": True, "depth_of_field_fstop": 8.0,
        # Exposure compensation brings frame luminance near the Godot frames (z12 meadow, water, road).
        "override_auto_exposure_bias": True, "auto_exposure_bias": 3.5,   # z12 median L* 34 at +4 vs Godot 28 (sky-led light)
        "override_color_saturation": True, "color_saturation": unreal.Vector4(0.85, 0.85, 0.85, 1.0),
        "override_bloom_intensity": True, "bloom_intensity": 0.15,
        "override_bloom_threshold": True, "bloom_threshold": 1.0,   # only fire should bloom
        "override_vignette_intensity": True, "vignette_intensity": 0.25,
        "override_film_grain_intensity": True, "film_grain_intensity": 0.03,
        "override_motion_blur_amount": True, "motion_blur_amount": 0.0,
        "override_lens_flare_intensity": True, "lens_flare_intensity": 0.0,
        "override_scene_fringe_intensity": True, "scene_fringe_intensity": 0.0,
    }
    for k, v in vals.items():
        try:
            s.set_editor_property(k, v)
        except Exception as exc:  # noqa: BLE001
            log.warn("post-process setting %s failed: %s" % (k, exc))
    ppv.set_editor_property("settings", s)


# --------------------------------------------------------------------------- haze ring & border

def build_haze():
    for i, (x, y, radius) in enumerate(rc.ring_fog_volumes()):
        fv = uu.spawn(unreal.LocalFogVolume, (x, y, 0), label="RingHaze_%02d" % i, folder="River/Haze")
        s = radius / 500.0                              # ULocalFogVolumeComponent::GetBaseVolumeSize() = 500
        fv.set_actor_scale3d(uu.vec(s, s, s))
        comp = fv.get_component_by_class(unreal.LocalFogVolumeComponent)
        uu.set_props(comp, {
            "radial_fog_extinction": 0.5, "height_fog_extinction": 0.4, "height_fog_falloff": 600.0,
            "fog_albedo": uu.lin(*rc.HAZE_COLOR_LINEAR), "fog_emissive": uu.lin(0.02, 0.027, 0.031),
        }, log, "LocalFogVolume")
    skirt_mat = uu.load(rc.CONTENT_MATERIALS + "/M_HazeSkirt")
    plane = unreal.load_asset(PLANE_MESH)
    for i, (cx, cy, sx, sy) in enumerate(rc.skirt_rects()):
        a = uu.actor_sub().spawn_actor_from_object(plane, uu.vec(cx, cy, -200.0), uu.rot(0, 0, 0))
        a.set_actor_scale3d(uu.vec(sx / 100.0, sy / 100.0, 1.0))
        a.static_mesh_component.set_material(0, skirt_mat)
        a.static_mesh_component.set_editor_property("cast_shadow", False)
        uu.tag_actor(a, "HazeSkirt_%d" % i, "River/Haze")
    border = uu.load(rc.CONTENT_MATERIALS + "/M_BoardBorder")
    x0, y0, x1, y1 = rc.board_extent_cm()
    gap, width = 30.0, 40.0                           # ~4 px gap, ~3 px line at zoom 12 [design choice]
    edges = [((x0 + x1) / 2, y0 - gap - width / 2, x1 - x0 + 2 * gap, width),
             ((x0 + x1) / 2, y1 + gap + width / 2, x1 - x0 + 2 * gap, width),
             (x0 - gap - width / 2, (y0 + y1) / 2, width, y1 - y0 + 2 * gap),
             (x1 + gap + width / 2, (y0 + y1) / 2, width, y1 - y0 + 2 * gap)]
    for i, (cx, cy, lx, ly) in enumerate(edges):
        d = uu.spawn(unreal.DecalActor, (cx, cy, 0), (-90, 0, 0), label="BoardBorder_%d" % i, folder="River/Haze")
        comp = d.get_editor_property("decal")
        comp.set_decal_material(border)
        # Decal box extents (X = projection depth). Pitch -90 maps local Z onto world X.
        comp.set_editor_property("decal_size", uu.vec(1500.0, ly / 2.0, lx / 2.0))
    report["haze_volumes"] = len(rc.ring_fog_volumes())


# --------------------------------------------------------------------------- cameras

def build_cameras():
    cams = rc.comparison_cameras()
    out = []
    for c in cams:
        if c["yaw_err"] > 0.5 or c["pitch_err"] > 0.5:
            log.warn("camera %s: look-at vs Godot euler differ (yaw %.2f, pitch %.2f deg)"
                     % (c["name"], c["yaw_err"], c["pitch_err"]))
        cam = uu.spawn(unreal.CineCameraActor, c["pos"], c["rot"], label="Cam_" + c["name"], folder="River/Cameras",
                       extra_tags=("CompareCam",))
        cc = cam.get_cine_camera_component()
        fb = cc.get_editor_property("filmback")
        fb.set_editor_property("sensor_width", c["lens"]["sensor_w_mm"])
        fb.set_editor_property("sensor_height", c["lens"]["sensor_h_mm"])
        cc.set_editor_property("filmback", fb)
        lens = cc.get_editor_property("lens_settings")
        uu.set_props(lens, {"min_focal_length": 4.0, "max_focal_length": 1000.0}, log, "lens_settings")
        cc.set_editor_property("lens_settings", lens)
        cc.set_editor_property("current_focal_length", c["lens"]["focal_mm"])
        # With FocusMethod Disable the cine camera still writes DepthOfFieldFstop = CurrentAperture
        # into the view (UCineCameraComponent::UpdateCameraLens), which the physical-camera exposure
        # reads: match the PPV's f/8 or every shot comes out ~3 stops off.
        cc.set_editor_property("current_aperture", 8.0)
        focus = cc.get_editor_property("focus_settings")
        focus.set_editor_property("focus_method", unreal.CameraFocusMethod.DISABLE)  # UNVERIFIED (enum spelling)   # no DOF (brief: must not)
        cc.set_editor_property("focus_settings", focus)
        out.append({"name": c["name"], "label": "Cam_" + c["name"], "res": c["res"], "pos": c["pos"],
                    "rot": c["rot"], "hfov_deg": c["lens"]["hfov_deg"], "focal_mm": c["lens"]["focal_mm"]})
        log.info("camera %s at %s rot %s focal %.2f mm (vFOV 42)" %
                 (c["name"], [round(v) for v in c["pos"]], [round(v, 2) for v in c["rot"]], c["lens"]["focal_mm"]))
    os.makedirs(rc.STATE_DIR, exist_ok=True)
    with open(os.path.join(rc.STATE_DIR, "cameras.json"), "w", encoding="utf-8") as fh:
        json.dump(out, fh, indent=1)
    report["cameras"] = [c["name"] for c in out]


# --------------------------------------------------------------------------- rain hook

def build_rain_hook():
    """Placeholder: a Niagara rain system is not authored here (needs an emitter graph)."""
    x0, y0, x1, y1 = rc.board_extent_cm()
    loc = ((x0 + x1) / 2, (y0 + y1) / 2, 0)          # NS_Rain spawns 3-30 m above its actor
    system = uu.load(RAIN_SYSTEM)
    if system is None:
        hook = uu.spawn(unreal.Actor, loc, label="RainHook", folder="River/FX", extra_tags=("RainHook",))
        log.warn("no %s yet: spawned empty RainHook actor; author NS_Rain (GPU sprites, 15-25 deg "
                 "downwind slant, ~1000-2000 streaks at zoom 12) and re-run" % RAIN_SYSTEM)
        return hook
    na = uu.spawn(unreal.NiagaraActor, loc, label="Rain", folder="River/FX", extra_tags=("RainHook",))
    nc = na.get_editor_property('niagara_component')
    nc.set_asset(system)
    nc.activate(True)
    log.info("rain system %s attached (fx_niagara.py authors it)" % RAIN_SYSTEM)
    return na


# --------------------------------------------------------------------------- wreck & ruts

WRECK_FX = "/Game/FX/NS_WreckFire"


def _ground_decal(material, x, y, z, yaw, length, width, label, folder, depth=300.0):
    # Pitch -90 projects down; local Z then runs along yaw (length), local Y across (width).
    d = uu.spawn(unreal.DecalActor, (x, y, z), (-90.0, yaw, 0.0), label=label, folder=folder)
    comp = d.get_editor_property("decal")
    comp.set_decal_material(material)
    comp.set_editor_property("decal_size", uu.vec(depth, width / 2.0, length / 2.0))
    return d


def build_wreck():
    """Burning tank wreck (damage-fx research; brief 3a, 4 #15, 5): charred hull, Flame02 fire and a
    leaning smoke column (NS_WreckFire), one warm light, scorch decal, tank ruts leading in."""
    w = rc.WRECK
    amap = load_asset_map()
    rec = amap["assets"][w["asset"]]
    mesh = unreal.load_asset(sorted(rec["meshes"].values())[0])
    yaw = w["yaw_deg"] + amap.get("yaw_offsets", {}).get(w["asset"], amap.get("yaw_offsets", {}).get("_default", 90.0))
    a = uu.actor_sub().spawn_actor_from_object(mesh, uu.vec(w["x_cm"], w["y_cm"], w["z_cm"] - 12.0), uu.rot(1.5, yaw, -2.0))
    a.set_actor_scale3d(uu.vec(amap.get("extra_scale", 1.0), amap.get("extra_scale", 1.0), amap.get("extra_scale", 1.0)))
    uu.tag_actor(a, "Wreck_Tank", "River/Wreck", extra_tags=("kind:wreck",))
    parent = a.static_mesh_component.get_material(0)
    mi, _ = uu.create_asset("MI_WreckCharred", rc.CONTENT_MATERIALS, unreal.MaterialInstanceConstant,
                            unreal.MaterialInstanceConstantFactoryNew())
    mel = unreal.MaterialEditingLibrary
    mel.set_material_instance_parent(mi, parent)          # the mesh's own M_Unit instance
    # 0.11 still read as an intact tan tank under the fire light (gate F9): soot black.
    mel.set_material_instance_vector_parameter_value(mi, "Tint", uu.lin(0.03, 0.027, 0.025))
    mel.set_material_instance_scalar_parameter_value(mi, "RoughnessScale", 1.0)
    mel.update_material_instance(mi)
    uu.save(mi)
    for i in range(a.static_mesh_component.get_num_materials()):
        a.static_mesh_component.set_material(i, mi)

    fx = uu.load(WRECK_FX)
    if fx is None:
        log.warn("%s missing: run Tools/ue/fx_niagara.py" % WRECK_FX)
    else:
        na = uu.spawn(unreal.NiagaraActor, (w["x_cm"], w["y_cm"], w["z_cm"]), label="Wreck_Fire", folder="River/Wreck")
        nc = na.get_editor_property("niagara_component")
        nc.set_asset(fx)
        nc.activate(True)
    # One warm light per fire (at most 4 on the board): pools ~6-10 m on the wet asphalt.
    pl = uu.spawn(unreal.PointLight, (w["x_cm"], w["y_cm"], w["z_cm"] + 320.0), label="Wreck_FireLight",
                  folder="River/Wreck")
    lc = pl.get_component_by_class(unreal.PointLightComponent)
    lc.set_mobility(unreal.ComponentMobility.MOVABLE)
    uu.set_props(lc, {"intensity": 6.0e4, "intensity_units": unreal.LightUnits.LUMENS,
                      "light_color": unreal.Color(r=255, g=150, b=70, a=255),
                      "attenuation_radius": 1400.0, "source_radius": 60.0, "cast_shadows": False}, log, "FireLight")
    scorch = uu.load("/Game/FX/M_Scorch")
    _ground_decal(scorch, w["x_cm"], w["y_cm"], w["z_cm"], 0.0, w["scorch_d_cm"], w["scorch_d_cm"],
                  "Wreck_Scorch", "River/Wreck", depth=400.0)
    # No track ruts leading in: the wreck stands on the asphalt, and tracks on asphalt read as the
    # two dark rut bands the owner rejected (asphalt never ruts; Godot ruts only dirt, rt.g).
    report["wreck"] = {"at": [w["x_cm"], w["y_cm"]], "fx": fx is not None}


def hay_variation(a, item):
    """Every hay prop is the same three-bale GLB: per actor, a size (0.82-1.18), a stretch along
    the row, a mirror (the row's odd bale swaps sides) and a small lean, so no two triplets on
    the board read identical (gate)."""
    h = [rc.stable_pick(range(1000), "hayvar%d" % i, round(item["x_cm"]), round(item["y_cm"])) / 999.0 for i in range(4)]
    sc = a.get_actor_scale3d()
    s = 0.82 + 0.36 * h[0]
    a.set_actor_scale3d(uu.vec(sc.x * s * (0.85 + 0.3 * h[1]) * (-1.0 if h[2] < 0.5 else 1.0), sc.y * s, sc.z * s * (0.9 + 0.2 * h[3])))
    r = a.get_actor_rotation()
    a.set_actor_rotation(uu.rot(r.pitch + 4.0 * (h[3] - 0.5), r.yaw + 50.0 * (h[1] - 0.5), r.roll), False)


def build_ruts():
    """Wheel ruts on every dirt track (brief 5: gauge 1.5-1.8 m, 0.3-0.6 m wide, wet, puddled,
    running on through corners): the M_TankRuts decal at 2.4 m width puts its two tracks at
    0.66-1.05 m from the centre line."""
    mat = uu.load("/Game/FX/M_TankRuts")
    n = 0
    for road in rc.load_roads()["roads"]:
        if road["surface"] != "dirt":
            continue
        for (x, y, z, yaw, L) in rc.rut_decals(road):
            _ground_decal(mat, x, y, z, yaw, L, 240.0, "Ruts_%02d_%03d" % (road["id"], n), "River/Roads/Ruts")
            n += 1
    log.info("dirt-track rut decals: %d" % n)
    report["rut_decals"] = n


# --------------------------------------------------------------------------- main

STEPS = [("landscape", build_landscape), ("water", build_water), ("river_surface", build_river_surface),
         ("roads", build_roads),
         ("props", build_props), ("lights", build_lights), ("haze", build_haze),
         ("cameras", build_cameras), ("rain", build_rain_hook), ("wreck", build_wreck)]
# build_ruts is retired: dirt-track ruts and their puddles are in the landscape material, and the
# decals ran on across the asphalt at every junction.


def main():
    rc.check_generator_outputs()
    materials.ensure_all(log_=log, force=os.environ.get("RIVER_FORCE_MATERIALS") == "1")
    open_or_create_level()
    for name, fn in STEPS:
        if name in SKIP:
            log.info("skip %s (RIVER_SKIP)" % name)
            continue
        log.info("--- %s ---" % name)
        with unreal.ScopedSlowTask(1, "River: " + name) as task:
            task.make_dialog(False)
            fn()
            task.enter_progress_frame(1)
    if not uu.level_sub().save_current_level():
        raise RuntimeError("save_current_level failed")
    report["warnings"] = log.warnings
    report["errors"] = log.errors
    with open(os.path.join(rc.STATE_DIR, "build_report.json"), "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=1)
    log.info("saved %s; report %s" % (rc.MAP_PATH, report))


try:
    main()
except Exception as exc:  # noqa: BLE001
    log.error("build_level failed: %r" % (exc,))
    raise
finally:
    log.close()
    if os.environ.get("RIVER_QUIT") == "1":
        unreal.SystemLibrary.quit_editor()
