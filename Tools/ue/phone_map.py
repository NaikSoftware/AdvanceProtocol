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
    # The water body's single-layer-water material draws nothing on mobile: replace the body and
    # its zone by one opaque ribbon mesh.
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
    log("river ribbon and sky dome placed")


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
