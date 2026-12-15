"""Make /Game/Maps/River_Phone: a copy of the saved River map with a fixed game camera at the z12
framing of the centre bridge, for the Android phone build (Tools/ue/android_build.sh).

Run headless in a SEPARATE process, never in the editor someone is working in:
    UnrealEditor-Cmd RiverProto.uproject -ExecutePythonScript=/abs/Tools/ue/phone_map.py \
        -nullrhi -unattended -nosplash -nosound

River itself is only read. The copy gets one CameraActor, auto-activated for player 0:
vertical FOV 42 deg like the Godot camera, set as a horizontal FOV for the phone's aspect
(PHONE_ASPECT, landscape width / height), so nothing depends on how UE maps FOV to axes.
"""
import json
import math
import os

import sys

import unreal

SRC = "/Game/Maps/River"
DST = "/Game/Maps/River_Phone"
VFOV_DEG = 42.0
PHONE_ASPECT = float(os.environ.get("PHONE_ASPECT", str(2992.0 / 1344.0)))   # Pixel 10 Pro XL
CAM_NAME = os.environ.get("PHONE_CAM", "centre_bridge_z12")
HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)


def log(msg):
    unreal.log("[phone_map] " + msg)


def phone_swaps(sub):
    """Phone-only replacements (phone_assets.py); PHONE_SWAPS=0 keeps the plain copy of River."""
    if os.environ.get("PHONE_SWAPS", "1") != "1":
        return
    import phone_assets as pa
    res = pa.build_all()
    actors = sub.get_all_level_actors()
    if res["ground"]:
        for a in actors:
            if a.get_class().get_name() == "Landscape":
                a.set_editor_property("landscape_material", res["ground"])
                log("landscape material -> %s" % res["ground"].get_name())
        # The bake captured the decals on the landscape too (board border, wreck scorch): drawn
        # again on top they doubled the scorch.
        for a in actors:
            if a.get_class().get_name() == "DecalActor":
                log("removed decal %s (baked into the ground)" % a.get_actor_label())
                sub.destroy_actor(a)
    # The real WaterBodyRiver, with mobile deferred shading and the single-layer water fallback off
    # (Config/Android/AndroidEngine.ini): s17 measured the same GPU time as the ribbon (11.3 ms
    # median) and the desktop's olive water, ripples and bank reflections. Under mobile forward
    # shading it drew nothing; PHONE_WATER=ribbon brings back the opaque ribbon mesh instead.
    if os.environ.get("PHONE_WATER", "native") == "native":
        log("water: native WaterBodyRiver kept")
        # The WaterZone's far-distance mesh (Water_FarMesh, 40 km) carried the river past the zone as a
        # dark, aliased slab that no fog reaches on the phone and that hid the far truss (critic
        # s20-s30). The riverbed under the ring's haze carries the river out there instead.
        for a in actors:
            if a.get_class().get_name() == "WaterZone":
                wm = a.get_component_by_class(unreal.WaterMeshComponent)
                wm.set_editor_property("far_distance_mesh_extent", 0.0)
                log("water: far-distance mesh off on %s" % a.get_actor_label())
    else:
        for a in actors:
            if a.get_class().get_name() in ("WaterBodyRiver", "WaterZone"):
                log("removed %s" % a.get_actor_label())
                sub.destroy_actor(a)
        river = sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
        river.set_actor_label("PhoneRiver")
        rc_ = river.get_editor_property("static_mesh_component")
        rc_.set_static_mesh(res["river"])
        rc_.set_material(0, res["water_mat"])
        rc_.set_editor_property("cast_shadow", False)
    sky = sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(10000, 10000, 0), unreal.Rotator(0, 0, 0))
    sky.set_actor_label("PhoneSkyDome")
    sc = sky.get_editor_property("static_mesh_component")
    sc.set_static_mesh(unreal.load_asset("/Engine/EngineSky/SM_SkySphere"))
    sc.set_material(0, res["sky"])
    sc.set_editor_property("cast_shadow", False)
    sky.set_actor_scale3d(unreal.Vector(400.0, 400.0, 400.0))
    # Below the horizon past the board edge nothing was drawn and the zoom-20 corner went black
    # (critic s12: L5 where desktop shows haze): a 10 km haze-grey floor under the board, which the
    # height fog turns to the fog colour like the desktop's distant ground.
    floor = sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(10000, 10000, -1500), unreal.Rotator(0, 0, 0))
    floor.set_actor_label("PhoneHazeFloor")
    fc = floor.get_editor_property("static_mesh_component")
    fc.set_static_mesh(unreal.load_asset("/Engine/BasicShapes/Plane"))
    fc.set_material(0, res["haze_floor"])
    fc.set_editor_property("cast_shadow", False)
    floor.set_actor_scale3d(unreal.Vector(10000.0, 10000.0, 1.0))
    # The haze skirt round the board is unlit HazeColor (~0.1) with no exposure compensation: the
    # desktop's fog and ring haze cover it, the phone's do not, and the zoom-20 corner went black
    # (critic s12-s19). It takes the exposure-compensated haze of the floor instead.
    for a in sub.get_all_level_actors():
        if a.get_actor_label().startswith("HazeSkirt"):
            for c in a.get_components_by_class(unreal.StaticMeshComponent):
                c.set_material(0, res["haze_floor"])
            log("haze material on %s" % a.get_actor_label())
    log("river ribbon, sky dome and haze floor placed")
    # The wreck's NiagaraComponent in the saved River map points at nothing: fx_niagara.py deletes
    # and re-creates NS_WreckFire and relinks the actor only in the open editor world, so the
    # copy cooked with an empty component (no flame, no smoke on the phone). Link it here.
    # Relinking the old actor's component saved fine but still loaded as Asset None on the phone
    # (fx.Niagara.DumpComponents), so the actor is replaced by a fresh one spawned from the system.
    # The phone copy (fx_niagara.py wreck_phone) has a flame half the size and a 1-tile light.
    # Versioned (NS_WreckFirePhone_v<N>, fx_niagara.py).
    # Pinned: the owner accepted the s50 fire (v5). Later versions stay on disk unused;
    # PHONE_FIRE_VERSION picks another one for an experiment.
    fire = (unreal.load_asset("/Game/FX/NS_WreckFirePhone_v%s" % os.environ.get("PHONE_FIRE_VERSION", "5"))
            or unreal.load_asset("/Game/FX/NS_WreckFire"))
    log("wreck fire system: %s" % fire.get_path_name())
    for a in actors:
        if a.get_class().get_name() == "NiagaraActor" and str(a.get_folder_path()).startswith("River/Wreck"):
            loc, rot, folder, label = a.get_actor_location(), a.get_actor_rotation(), a.get_folder_path(), a.get_actor_label()
            sub.destroy_actor(a)
            na = sub.spawn_actor_from_object(fire, loc, rot)
            na.set_actor_label(label)
            na.set_folder_path(folder)
            na.get_editor_property("niagara_component").set_editor_property("auto_activate", True)
            log("wreck fire: fresh NiagaraActor %s with %s" % (na.get_name(), na.get_editor_property("niagara_component").get_asset()))
    # Rain: the Niagara rain simulated on the phone but drew nothing, at any streak width or
    # brightness (NS_RainPhone, fx_niagara.py). The phone draws SM_PhoneRain instead, the Godot
    # River rain ported (phone_assets.build_rain_mesh); PHONE_RAIN=niagara keeps NS_RainPhone.
    actors = sub.get_all_level_actors()
    if os.environ.get("PHONE_RAIN", "mesh") == "niagara":
        rain_phone = unreal.load_asset("/Game/FX/NS_RainPhone")
        for a in actors:
            if a.get_class().get_name() == "NiagaraActor" and a.get_actor_label() in ("Rain", "River_Rain"):
                a.get_editor_property("niagara_component").set_asset(rain_phone)
                log("rain -> NS_RainPhone on %s" % a.get_actor_label())
    else:
        for a in actors:
            if a.get_class().get_name() == "NiagaraActor" and a.get_actor_label() in ("Rain", "River_Rain"):
                sub.destroy_actor(a)
        rain = sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
        rain.set_actor_label("PhoneRain")
        rm = rain.get_editor_property("static_mesh_component")
        rm.set_static_mesh(res["rain"])
        rm.set_editor_property("cast_shadow", False)
        # s21 real-speed video: the streaks stood still frame to frame (Static mobility). Movable,
        # so the mesh is never drawn from a cached static draw list.
        rm.set_editor_property("mobility", unreal.ComponentMobility.MOVABLE)
        log("rain -> SM_PhoneRain mesh, material %s" % rm.get_material(0).get_name())
        for i, lm in enumerate(res.get("rain_ladder", [])):
            ro = sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
            ro.set_actor_label("PhoneRainLadder_%d" % i)
            om = ro.get_editor_property("static_mesh_component")
            om.set_static_mesh(res["rain"])
            om.set_material(0, lm)
            om.set_editor_property("cast_shadow", False)
            om.set_editor_property("mobility", unreal.ComponentMobility.MOVABLE)
            log("rain ladder %d -> %s" % (i, om.get_material(0).get_name()))
        if res.get("rain_probe"):
            ro = sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
            ro.set_actor_label("PhoneRainProbe")
            om = ro.get_editor_property("static_mesh_component")
            om.set_static_mesh(res["rain"])
            om.set_material(0, res["rain_probe"])
            om.set_editor_property("cast_shadow", False)
            om.set_editor_property("mobility", unreal.ComponentMobility.MOVABLE)
            log("rain probe -> %s" % om.get_material(0).get_name())
    for i, m in enumerate(res.get("time_debug", [])):
        # Rain-motion probe beside the wreck, in the zoom-6 comparison view (red, green, blue).
        cube = sub.spawn_actor_from_class(unreal.StaticMeshActor, unreal.Vector(9600.0 + 300.0 * i, 11200.0, 200.0),
                                          unreal.Rotator(0, 0, 0))
        cube.set_actor_label("DbgTimeCube_%d" % i)
        cm = cube.get_editor_property("static_mesh_component")
        cm.set_static_mesh(unreal.load_asset("/Engine/BasicShapes/Cube"))
        cm.set_material(0, m)
        log("time debug cube %d: %s" % (i, m.get_name()))
    hide = [x for x in os.environ.get("PHONE_HIDE_LABELS", "").split(",") if x]
    if hide:
        # Probe: drop named actors, to tell which one draws a suspect shape.
        for a in sub.get_all_level_actors():
            if a.get_actor_label() in hide:
                log("probe: removed %s" % a.get_actor_label())
                sub.destroy_actor(a)
    shrub_mi = None
    for a in sub.get_all_level_actors():
        if any(k in a.get_actor_label() for k in pa.YARD_SHRUB_KEYS):
            for c in a.get_components_by_class(unreal.InstancedStaticMeshComponent):
                if shrub_mi is None:
                    shrub_mi = pa.yard_shrub_material(c.get_material(0))
                c.set_material(0, shrub_mi)
                log("yard shrub material on %s" % a.get_actor_label())
    import river_common as rc
    bx0, by0, bx1, by1 = rc.BOARD_EXTENT_CM
    for a in sub.get_all_level_actors():
        if str(a.get_folder_path()) != "River/Bridge":
            continue
        p = a.get_actor_location()
        if bx0 <= p.x <= bx1 and by0 <= p.y <= by1:
            for c in a.get_components_by_class(unreal.StaticMeshComponent):
                for i, m in enumerate(c.get_materials()):
                    if m is not None:
                        c.set_material(i, pa.bridge_material(m))
            log("bridge %s: albedo x%.2f" % (a.get_actor_label(), pa.BRIDGE_ALBEDO))
            continue
        for c in a.get_components_by_class(unreal.StaticMeshComponent):
            for i, m in enumerate(c.get_materials()):
                if m is not None:
                    c.set_material(i, pa.far_prop_material(m))
        log("far bridge %s: edge fog x%.2f" % (a.get_actor_label(), pa.FAR_PROP_EDGE_FOG))
    phone_no_nanite(sub)
    phone_lighting(sub)


# Phone light rig (River_Phone only). River is overcast and raining. The desktop leans on Lumen
# for that (a 250 lux sun at shadow amount 0.35, the sky doing the rest); the phone has no Lumen.
# Here the sky light is the key and the sun a weak diffuse term from the upper left; the soft sky
# occlusion and a faint, broad sun shadow are baked into the ground (phone_ground_ao.py).
PHONE_SUN = {
    "rotation": (float(os.environ.get("PHONE_SUN_PITCH", "-42")), float(os.environ.get("PHONE_SUN_YAW", "15")), 0.0),
    "intensity": float(os.environ.get("PHONE_SUN_LUX", "450")),
    "shadow_amount": float(os.environ.get("PHONE_SUN_SHADOW", "0.85")),
    # River is overcast and raining: the sky is the key light, the sun a weak diffuse term.
    "sky": float(os.environ.get("PHONE_SKY", "420")),
}
CASTER_FOLDERS = ("River/Bridge", "River/Fence", "River/Foliage/Tree", "River/Foliage/Orchard",
                  "River/Foliage/Garden", "River/Foliage/Bush", "River/Hay", "River/House", "River/Pole",
                  "River/Roads", "River/Rubble", "River/Shed", "River/Wreck")


def phone_no_nanite(sub):
    """The phone has no Nanite and draws each Nanite mesh's fallback, which UE builds at a relative
    error of 1.0 (Fallback Target Auto): the bridges lost their parapets, trusses and piers and read
    as flat grey slabs, the hay bales went lumpy. The phone map gets plain copies (Nanite off, full
    triangles; the heaviest is a few thousand) under /Game/Phone/NoNanite."""
    eal = unreal.EditorAssetLibrary
    copies, n = {}, 0
    for a in sub.get_all_level_actors():
        for c in a.get_components_by_class(unreal.StaticMeshComponent):
            m = c.get_editor_property("static_mesh")
            if not m or not m.get_editor_property("nanite_settings").get_editor_property("enabled"):
                continue
            path = m.get_path_name().split(".")[0]
            if path not in copies:
                dst = "/Game/Phone/NoNanite/" + m.get_name()
                if eal.does_asset_exist(dst):
                    eal.delete_asset(dst)
                cp = eal.duplicate_asset(path, dst)
                ns = cp.get_editor_property("nanite_settings")
                ns.set_editor_property("enabled", False)
                cp.set_editor_property("nanite_settings", ns)
                eal.save_asset(dst, only_if_is_dirty=False)
                copies[path] = cp
            c.set_static_mesh(copies[path])
            n += 1
    log("%d Nanite components -> plain copies of %d meshes" % (n, len(copies)))


def phone_lighting(sub):
    if os.environ.get("PHONE_LIGHT", "1") != "1":
        return
    n = 0
    for a in sub.get_all_level_actors():
        cls = a.get_class().get_name()
        if cls == "DirectionalLight":
            a.set_actor_rotation(unreal.Rotator(pitch=PHONE_SUN["rotation"][0], yaw=PHONE_SUN["rotation"][1], roll=0.0), False)
            lc = a.get_component_by_class(unreal.DirectionalLightComponent)
            # Shadows are baked (phone_ground_ao.py sun_shadow, in the ground's base colour) so
            # they reach the far edge of a zoom-20 frame; the CSM only reached ~100 m, rendered
            # the forest floor black and cost GPU. PHONE_CSM=1 brings the dynamic shadows back.
            csm = os.environ.get("PHONE_CSM", "0") == "1"
            lc.set_editor_property("cast_shadows", csm)
            for k, v in {
                "intensity": PHONE_SUN["intensity"],
                "shadow_amount": PHONE_SUN["shadow_amount"],
                # The fly-over reaches zoom 20: the far edge of that frame is ~300 m away.
                "dynamic_shadow_distance_movable_light": float(os.environ.get("PHONE_SHADOW_DIST", "30000")),
                "dynamic_shadow_cascades": int(os.environ.get("PHONE_CASCADES", "2")),
                "cascade_distribution_exponent": 1.6,
                "cast_cloud_shadows": False,
                # A little glint on puddles, wet asphalt and roofs; at 0.7 the asphalt blew out white.
                "specular_scale": float(os.environ.get("PHONE_SUN_SPEC", "0.3")),
            }.items():
                lc.set_editor_property(k, v)
            log("sun %s" % PHONE_SUN)
        elif cls == "PostProcessVolume":
            st = a.get_editor_property("settings")
            for k, v in {"override_ambient_occlusion_intensity": True,
                         "ambient_occlusion_intensity": float(os.environ.get("PHONE_SSAO", "0.7")),
                         "override_ambient_occlusion_radius": True,
                         "ambient_occlusion_radius": float(os.environ.get("PHONE_SSAO_RADIUS", "300")),
                         # The phone frames measured p50 ~90 (luma) against ~62 for the desktop
                         # and Godot River: about one exposure step down for everything, emissive
                         # water, sky and rain included (-0.9 measured p50 ~48: too dark). Relative to River's own bias, which
                         # carries the manual exposure (replacing it blacked the frame out).
                         "auto_exposure_bias": st.get_editor_property("auto_exposure_bias")
                                               + float(os.environ.get("PHONE_EXPOSURE_DELTA", "-0.26")),
                         # s15 against desktop: p50 2-3 lower, std 2-5 lower, saturation 0.02 lower
                         # in every view. A touch of grading, which the mobile tonemapper does free.
                         # (River's own saturation is 0.85: scaled, like the exposure.)
                         "override_color_saturation": True,
                         # Critic s48: every view a little more saturated than the desktop: x 0.92.
                         "color_saturation": unreal.Vector4(0.85 * 0.95, 0.85 * 0.95, 0.85 * 0.95, 1.0),
                         # s30 blacks 4-8 above the desktop's p5: a slightly deeper toe.
                         "override_film_toe": True,
                         "film_toe": st.get_editor_property("film_toe") + 0.02,
                         "override_color_contrast": True,
                         "color_contrast": unreal.Vector4(1.10, 1.10, 1.10, 1.0)}.items():
                st.set_editor_property(k, v)
            a.set_editor_property("settings", st)
        elif cls == "SkyLight":
            a.get_component_by_class(unreal.SkyLightComponent).set_editor_property("intensity", PHONE_SUN["sky"])
        elif cls == "VolumetricCloud":
            # Never seen from the board camera, and the phone has no volumetric clouds to spend on.
            sub.destroy_actor(a)
            log("removed VolumetricCloud")
        elif cls == "ExponentialHeightFog":
            # The zoom-20 corner past the board faded into black (critic s12: L5 against the
            # desktop's L82): far fog took its colour from the sky atmosphere, which is black below
            # the horizon on the phone. The haze colour alone, in every direction.
            fc = a.get_component_by_class(unreal.ExponentialHeightFogComponent)
            for k, v in {"sky_atmosphere_ambient_contribution_color_scale": unreal.LinearColor(0, 0, 0, 1),
                         "directional_inscattering_luminance": unreal.LinearColor(0, 0, 0, 1),
                         "inscattering_color_cubemap": None}.items():
                try:
                    fc.set_editor_property(k, v)
                except Exception as e:  # noqa: BLE001
                    log("fog %s: %s" % (k, e))
            log("fog: haze colour only")
        elif cls == "StaticMeshActor" and str(a.get_folder_path()).startswith(CASTER_FOLDERS):
            for c in a.get_components_by_class(unreal.StaticMeshComponent):
                c.set_editor_property("cast_shadow", True)
                n += 1
    log("%d prop components cast shadows (CSM %s)" % (n, os.environ.get("PHONE_CSM", "0")))


# s59 (owner: try live reflections): one PlanarReflection on the board's water plane. The board's
# river lies level at z -316 (the bake's water surface, X 2000..30000); M_RiverWaterBody's phone
# branch reads the reflection through the mobile base pass's uniforms (PhoneLiveMirror). Only the
# things standing along the river draw into it (no landscape, particles, fog, shadows), at a low
# screen percentage and coarser LODs.
LIVE_MIRROR_FOLDERS = ("River/Bridge", "River/Foliage", "River/House", "River/Shed")
# s59b drew 189 actors into it and the render thread paid ~2 ms a frame (hitch33 17 -> 51): only
# what stands within this reach of the river's bank (plus the actor's own radius) can mirror in it.
LIVE_MIRROR_REACH_CM = float(os.environ.get("PHONE_LIVE_MIRROR_REACH", "3500"))


def phone_live_mirror(sub):
    if os.environ.get("PHONE_LIVE_MIRROR", "1") != "1":
        return
    for a in sub.get_all_level_actors():
        if a.get_actor_label() == "PhoneLiveMirror":
            sub.destroy_actor(a)
    z = float(os.environ.get("PHONE_LIVE_MIRROR_Z", "-316"))
    pr = sub.spawn_actor_from_class(unreal.PlanarReflection, unreal.Vector(16000.0, 10000.0, z), unreal.Rotator(0, 0, 0))
    pr.set_actor_label("PhoneLiveMirror")
    # Far past the board both ways (the preview plane is 40 m; the fade is by its extent).
    pr.set_actor_scale3d(unreal.Vector(20.0, 20.0, 1.0))
    comp = pr.get_components_by_class(unreal.PlanarReflectionComponent)[0]
    import river_common as rc
    pts = rc.load_river_points()["points"]
    segs = [(a["x_cm"], a["y_cm"], b["x_cm"], b["y_cm"], 0.5 * max(a["width_cm"], b["width_cm"])) for a, b in zip(pts[:-1], pts[1:])]

    def bank_dist(x, y):
        best = 1e12
        for ax, ay, bx, by, hw in segs:
            dx, dy = bx - ax, by - ay
            t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / max(dx * dx + dy * dy, 1e-6)))
            best = min(best, math.hypot(x - ax - t * dx, y - ay - t * dy) - hw)
        return best
    show = []
    for a in sub.get_all_level_actors():
        if not str(a.get_folder_path()).startswith(LIVE_MIRROR_FOLDERS) or a.get_class().get_name() == "NiagaraActor":
            continue
        o, e = a.get_actor_bounds(False)
        if bank_dist(o.x, o.y) - math.hypot(e.x, e.y) <= LIVE_MIRROR_REACH_CM:
            show.append(a)
    flags = []
    for name in ("Particles", "Fog", "AtmosphericFog", "Atmosphere", "VolumetricFog", "Translucency", "Decals",
                 "DynamicShadows", "AmbientOcclusion", "Bloom", "PostProcessing", "Landscape"):
        f = unreal.EngineShowFlagsSetting()
        f.set_editor_property("show_flag_name", name)
        f.set_editor_property("enabled", False)
        flags.append(f)
    props = {
        "primitive_render_mode": unreal.SceneCapturePrimitiveRenderMode.PRM_USE_SHOW_ONLY_LIST,
        "show_flag_settings": flags,
        "screen_percentage": int(os.environ.get("PHONE_LIVE_MIRROR_SP", "40")),
        "lod_distance_factor": float(os.environ.get("PHONE_LIVE_MIRROR_LOD", "3")),
        # Ripple offset of the lookup, cm along the reflected ray (engine default 500 left the
        # mirrored trees free to smear into stripes up close).
        "normal_distortion_strength": float(os.environ.get("PHONE_LIVE_MIRROR_DISTORT", "150")),
        # The deferred pass would mirror into every pixel near the plane too: the banks stay out.
        "distance_from_plane_fadeout_start": 0.0,
        "distance_from_plane_fadeout_end": 1.0,
    }
    for k, v in props.items():
        try:
            comp.set_editor_property(k, v)
        except Exception as e:  # noqa: BLE001
            log("live mirror: %s not set: %r" % (k, e))
    # ShowOnlyActors cannot be set from Python on the component ("cannot be edited on templates"):
    # the components go in one by one.
    for a in show:
        comp.show_only_actor_components(a, False)
    log("live mirror: plane z %.0f, %d actors, screen %% %s" % (z, len(show), props["screen_percentage"]))


def main():
    with open(os.path.join(HERE, "state", "cameras.json")) as f:
        cams = json.load(f)
    cam = next(c for c in cams if c["name"] == CAM_NAME)

    if unreal.EditorAssetLibrary.does_asset_exist(DST):
        unreal.EditorAssetLibrary.delete_asset(DST)
    if not unreal.EditorAssetLibrary.duplicate_asset(SRC, DST):
        raise RuntimeError("duplicate %s -> %s failed" % (SRC, DST))
    if not unreal.EditorAssetLibrary.save_asset(DST, only_if_is_dirty=False):
        raise RuntimeError("save %s failed" % DST)
    world = unreal.EditorLoadingAndSavingUtils.load_map(DST)
    if not world:
        raise RuntimeError("load %s failed" % DST)

    sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    for a in sub.get_all_level_actors():
        if a.get_actor_label() == "PhoneCamera":
            sub.destroy_actor(a)

    pos = unreal.Vector(*cam["pos"])
    rot = unreal.Rotator(pitch=cam["rot"][0], yaw=cam["rot"][1], roll=cam["rot"][2])
    actor = sub.spawn_actor_from_class(unreal.CameraActor, pos, rot)
    actor.set_actor_label("PhoneCamera")
    actor.set_editor_property("auto_activate_for_player", unreal.AutoReceiveInput.PLAYER0)
    comp = actor.get_editor_property("camera_component")
    hfov = 2.0 * math.degrees(math.atan(math.tan(math.radians(VFOV_DEG * 0.5)) * PHONE_ASPECT))
    comp.set_editor_property("field_of_view", hfov)
    comp.set_editor_property("constrain_aspect_ratio", False)
    comp.set_editor_property("override_aspect_ratio_axis_constraint", True)
    comp.set_editor_property("aspect_ratio_axis_constraint", unreal.AspectRatioAxisConstraint.ASPECT_RATIO_MAINTAIN_XFOV)
    log("camera %s pos %s rot %s hfov %.2f (vfov %.1f at aspect %.3f)"
        % (CAM_NAME, cam["pos"], cam["rot"], hfov, VFOV_DEG, PHONE_ASPECT))

    phone_swaps(sub)
    phone_live_mirror(sub)
    if os.environ.get("PHONE_CAMS") == "1":
        import phone_flyover
        if os.environ.get("PHONE_CAMS_WRECK") == "1":
            # One hold on the burning wreck at zoom ~8 for the fire's real-speed clip: the rig at
            # zoom 8 (camera 52.9 m over the ground, pitch -40.4, yaw -135), aimed at the fire.
            fire_a = next(a for a in sub.get_all_level_actors() if a.get_actor_label() == "Wreck_Fire")
            t = fire_a.get_actor_location()
            h, pr = 5292.0, math.radians(40.4)
            d = h / math.tan(pr) * 0.7071
            cams = [{"name": "wreck_z8", "pos": [t.x + d, t.y + d, t.z + h], "rot": [-40.4, -135.0, 0.0]}]
            log("wreck hold at %s" % cams[0]["pos"])
        phone_flyover.build_cams(actor, sub, cams)
    elif os.environ.get("PHONE_FLY", "1") == "1":
        import phone_flyover
        phone_flyover.build(actor, sub)

    if not unreal.EditorLoadingAndSavingUtils.save_map(world, DST):
        raise RuntimeError("save %s failed" % DST)
    log("saved %s" % DST)


try:
    main()
    log("DONE")
except Exception as e:  # noqa: BLE001 - report and quit either way
    unreal.log_error("[phone_map] FAILED: %r" % e)
finally:
    unreal.SystemLibrary.quit_editor()
