"""Bake top-down height fields of the River board for the phone build: the bare landscape, and the
landscape with every static prop on it (houses, sheds, fences, poles, bridges, wreck, hay, rubble,
trees, bushes, reeds). phone_ground_ao.py turns them into the contact occlusion of the ground and
the depth/shore map of the river.

Why: the phone has no Lumen, and its sky light is a uniform grey cubemap, so nothing darkens the
ground under a house, a tree group or in a ditch, and the normal map has nothing to shade against.
On the desktop that grounding comes from Lumen sky occlusion. A height field gives it back offline.

How: run in the editor that has /Game/Maps/River open (run_in_editor.py phone_height_bake.py).
Same tile rig as phone_ground_bake.py (orthographic SceneCapture2D straight down, 4 x 4 tiles of
100 m, image right = world +Y, image down = world -X), capture source SCS_SCENE_DEPTH into an RGBA16F
target exported as EXR, so height = CAM_Z - depth. The level is left as it was: the temporary
PhoneHeightBakeCapture actor is removed and the two LOD cvars are restored to their previous values.

Mode "col" (s57): the props alone (no landscape), SCS_BASE_COLOR, h_col_x<i>_y<j>.exr: the colour
phone_ground_ao.py projects into the river's baked mirror (T_PhoneRiverReflection).

Env: RIVER_HBAKE_TILE_PX (1024), RIVER_HBAKE_MODES (land,all; col), RIVER_HBAKE_ONLY=i_j.
"""
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

OUT = os.path.join(os.path.dirname(_HERE), "out", "phone_ground", "height_tiles")
X0, Y0, SIZE = -10000.0, -10000.0, 40000.0     # landscape bounds (cm), as phone_ground_bake.py
TILES = 4
TILE_CM = SIZE / TILES
TILE_PX = int(os.environ.get("RIVER_HBAKE_TILE_PX", "1024"))
MODES = os.environ.get("RIVER_HBAKE_MODES", "land,all").split(",")
# Close above the board: the target is half float (R32F export crashes the Vulkan editor in
# RHIReadSurfaceData), so depths stay under ~4000 cm for ~2 cm precision.
CAM_Z = 3000.0
# Static things that stand on the ground. Not River/Props (power-line wires: a 1 px line of height
# would print a dark line of occlusion), River/Haze, water, fog, decals.
PROP_FOLDERS = ("River/Bridge", "River/Fence", "River/Foliage", "River/Hay", "River/House", "River/Pole",
                "River/Roads", "River/Rubble", "River/Shed", "River/Wreck")


def say(msg):
    unreal.log("[phone_height_bake] " + msg)


def main():
    os.makedirs(OUT, exist_ok=True)
    world = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    pkg = world.get_outermost().get_name()
    if pkg != "/Game/Maps/River":
        raise RuntimeError("open /Game/Maps/River first (open map: %s)" % pkg)
    sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    actors = sub.get_all_level_actors()
    land = [a for a in actors if a.get_class().get_name() == "Landscape"]
    if len(land) != 1:
        raise RuntimeError("expected one Landscape, got %d" % len(land))
    props = [a for a in actors if a.get_class().get_name() == "StaticMeshActor"
             and str(a.get_folder_path()).startswith(PROP_FOLDERS)]
    say("%d prop actors" % len(props))
    for a in actors:
        if a.get_actor_label() == "PhoneHeightBakeCapture":
            sub.destroy_actor(a)
    rt = unreal.RenderingLibrary.create_render_target2d(world, TILE_PX, TILE_PX,
                                                        unreal.TextureRenderTargetFormat.RTF_RGBA16F,
                                                        unreal.LinearColor(0, 0, 0, 1), False)
    cap = sub.spawn_actor_from_class(unreal.SceneCapture2D, unreal.Vector(0, 0, CAM_Z),
                                     unreal.Rotator(pitch=-90.0, yaw=0.0, roll=0.0))
    cap.set_actor_label("PhoneHeightBakeCapture")
    ses = unreal.SystemLibrary
    only = os.environ.get("RIVER_HBAKE_ONLY")
    try:
        cc = cap.get_editor_property("capture_component2d")
        cc.set_editor_property("projection_type", unreal.CameraProjectionMode.ORTHOGRAPHIC)
        cc.set_editor_property("ortho_width", TILE_CM)
        cc.set_editor_property("texture_target", rt)
        cc.set_editor_property("capture_source", unreal.SceneCaptureSource.SCS_SCENE_DEPTH)
        cc.set_editor_property("primitive_render_mode", unreal.SceneCapturePrimitiveRenderMode.PRM_USE_SHOW_ONLY_LIST)
        cc.set_editor_property("capture_every_frame", False)
        cc.set_editor_property("capture_on_movement", False)
        prev = {c: ses.get_console_variable_int_value(c) for c in ("r.ForceLOD", "foliage.ForceLOD")}
        ses.execute_console_command(world, "r.ForceLOD 0")
        ses.execute_console_command(world, "foliage.ForceLOD 0")
        for mode in MODES:
            cc.clear_show_only_components()
            cc.set_editor_property("capture_source", unreal.SceneCaptureSource.SCS_BASE_COLOR if mode == "col"
                                   else unreal.SceneCaptureSource.SCS_SCENE_DEPTH)
            if mode != "col":
                cc.show_only_actor_components(land[0], True)
            if mode in ("all", "col"):
                for a in props:
                    cc.show_only_actor_components(a, True)
            for i in range(TILES):
                for j in range(TILES):
                    if only and only != "%d_%d" % (i, j):
                        continue
                    cx = X0 + (i + 0.5) * TILE_CM
                    cy = Y0 + (j + 0.5) * TILE_CM
                    cap.set_actor_location(unreal.Vector(cx, cy, CAM_Z), False, False)
                    for _ in range(2):
                        cc.capture_scene()
                    fn = "h_%s_x%d_y%d.exr" % (mode, i, j)
                    unreal.RenderingLibrary.export_render_target(world, rt, OUT, fn)
                    say("wrote %s" % fn)
    finally:
        for c, v in locals().get("prev", {}).items():
            ses.execute_console_command(world, "%s %d" % (c, v))
        sub.destroy_actor(cap)
    say("DONE")


main()
