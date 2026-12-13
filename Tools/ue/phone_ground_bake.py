"""Bake the River landscape's shading into board-sized textures for the phone build, so the
phone's landscape material is two texture samples instead of M_RiverLandscape's ~8.7k-instruction
11-layer blend.

Why: on the Pixel the frame is GPU-bound and the landscape alone cost ~23 ms of a 35 ms GPU frame
(knockout: showflag.landscape 0 took GPUTime 35.1 -> 11.9 ms). Everything in that material is static
(layers, macro, road field, plough, puddles, the border and scorch decals on it) except the rain
rings, which fade out beyond 100-160 m from the camera; the phone's z12 camera is past that.

How: run in the editor that has /Game/Maps/River open (run_in_editor.py phone_ground_bake.py).
A SceneCapture2D looks straight down (orthographic) at one 100 m tile at a time, renders only the
landscape (decals on it included) and writes SCS_BASE_COLOR (mode 0) or SCS_NORMAL (mode 1, world
normal) into an RGBA16F target, exported as EXR to Tools/out/phone_ground/tiles/. Nothing in the
level is changed (the capture actor is destroyed at the end). Then phone_ground_stitch.py stitches
the tiles; phone_assets.py imports them and builds M_PhoneLandscape.

Found while building it (5.9, Linux editor): a post-process material on a SceneCapture2D was never
applied (FinalColor captures came out white whatever the blendable), and an RGBA8 target clamps the
negative normal components, hence capture sources + float target + EXR. Roughness/specular have no
capture source and are not baked.

Image orientation of a capture at pitch -90, yaw 0: image right = world +Y, image down = world -X
(checked against the board border decal in the stitched image).

Env: RIVER_BAKE_TILE_PX (2048), RIVER_BAKE_MODES (0,1), RIVER_BAKE_ONLY=i_j (one tile).
"""
import os
import sys

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__))
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)
import ue_util as uu  # noqa: E402

MEL = unreal.MaterialEditingLibrary
OUT = os.path.join(os.path.dirname(_HERE), "out", "phone_ground", "tiles")
X0, Y0, SIZE = -10000.0, -10000.0, 40000.0     # landscape bounds (cm), build_report / actor bounds
TILES = 4
TILE_CM = SIZE / TILES
TILE_PX = int(os.environ.get("RIVER_BAKE_TILE_PX", "2048"))
MODES = [int(m) for m in os.environ.get("RIVER_BAKE_MODES", "0,1").split(",")]
CAM_Z = 50000.0    # far above the board: the rain rings (fade 100-160 m from the camera) bake out

def say(msg):
    unreal.log("[phone_ground_bake] " + msg)


def main():
    os.makedirs(OUT, exist_ok=True)
    world = unreal.get_editor_subsystem(unreal.UnrealEditorSubsystem).get_editor_world()
    sub = unreal.get_editor_subsystem(unreal.EditorActorSubsystem)
    land = [a for a in sub.get_all_level_actors() if a.get_class().get_name() == "Landscape"]
    if len(land) != 1:
        raise RuntimeError("expected one Landscape, got %d" % len(land))
    land = land[0]
    for a in sub.get_all_level_actors():
        if a.get_actor_label() == "PhoneGroundBakeCapture":
            sub.destroy_actor(a)
    # Float target, exported as EXR: base colour stays linear at full precision and the world
    # normal keeps its sign (an RGBA8 target clamps negative components).
    rt = unreal.RenderingLibrary.create_render_target2d(world, TILE_PX, TILE_PX,
                                                        unreal.TextureRenderTargetFormat.RTF_RGBA16F,
                                                        unreal.LinearColor(0, 0, 0, 1), False)
    cap = sub.spawn_actor_from_class(unreal.SceneCapture2D, unreal.Vector(0, 0, CAM_Z),
                                     unreal.Rotator(pitch=-90.0, yaw=0.0, roll=0.0))
    cap.set_actor_label("PhoneGroundBakeCapture")
    ses = unreal.SystemLibrary
    only = os.environ.get("RIVER_BAKE_ONLY")
    try:
        cc = cap.get_editor_property("capture_component2d")
        cc.set_editor_property("projection_type", unreal.CameraProjectionMode.ORTHOGRAPHIC)
        cc.set_editor_property("ortho_width", TILE_CM)
        cc.set_editor_property("texture_target", rt)
        cc.set_editor_property("primitive_render_mode", unreal.SceneCapturePrimitiveRenderMode.PRM_USE_SHOW_ONLY_LIST)
        cc.show_only_actor_components(land, True)
        cc.set_editor_property("capture_every_frame", False)
        cc.set_editor_property("capture_on_movement", False)
        ses.execute_console_command(world, "r.ForceLOD 0")
        ses.execute_console_command(world, "r.Streaming.FullyLoadUsedTextures 1")
        for mode in MODES:
            src = unreal.SceneCaptureSource.SCS_NORMAL if mode == 1 else unreal.SceneCaptureSource.SCS_BASE_COLOR
            cc.set_editor_property("capture_source", src)
            for i in range(TILES):          # i: X index
                for j in range(TILES):      # j: Y index
                    if only and only != "%d_%d" % (i, j):
                        continue
                    cx = X0 + (i + 0.5) * TILE_CM
                    cy = Y0 + (j + 0.5) * TILE_CM
                    cap.set_actor_location(unreal.Vector(cx, cy, CAM_Z), False, False)
                    for _ in range(3):      # first captures stream textures
                        cc.capture_scene()
                    fn = "m%d_x%d_y%d.exr" % (mode, i, j)
                    unreal.RenderingLibrary.export_render_target(world, rt, OUT, fn)
                    say("wrote %s centre (%.0f, %.0f)" % (fn, cx, cy))
    finally:
        ses.execute_console_command(world, "r.ForceLOD -1")
        ses.execute_console_command(world, "r.Streaming.FullyLoadUsedTextures 0")
        sub.destroy_actor(cap)
    say("DONE")


main()
