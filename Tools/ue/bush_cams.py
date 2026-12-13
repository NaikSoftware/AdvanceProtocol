"""Close cameras on bare bushes and bare trees for before/after checks of Tools/bare_veg.

Run in the editor (run_in_editor.py bush_cams.py). Spawns (or moves) CineCameraActors labelled
BushCam_<name> in River/BushCams and writes state/bush_cams.json for capture.py:

    python3 Tools/ue/run_in_editor.py capture.py RIVER_CAPTURE_CAMS=$PWD/Tools/ue/state/bush_cams.json \
        RIVER_CAPTURE_DIR=/home/naik/Dev/UE/compare/phone60/bush/after RIVER_CAPTURE_WARMUP=60

Low cameras stand next to a plant at eye level (a player never sees this, the owner did); the
"game" ones look down at the game pitch (38 deg) from closer than zoom 6.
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

FOCAL_MM = 26.376526780024744
YAW = -135.0
# name: (target x, y, ground z cm, look-at height above ground cm, horizontal distance cm, eye height cm)
SPOTS = {
    "bank_low": (13800, 8250, -175, 150, 900, 170),
    "meadow_low": (12290, 10750, -134, 150, 900, 170),
    "orchard_low": (12780, 5550, -30, 450, 2000, 250),
    "garden_low": (8088, 10230, -143, 140, 700, 170),
    "meadow_game": (12290, 10750, -134, 100, 1500 * math.cos(math.radians(38)), 1500 * math.sin(math.radians(38))),
    "orchard_game": (12780, 5550, -30, 300, 2500 * math.cos(math.radians(38)), 2500 * math.sin(math.radians(38))),
}


def main():
    existing = {a.get_actor_label(): a for a in uu.actor_sub().get_all_level_actors()
                if a.get_actor_label().startswith("BushCam_")}
    yaw = math.radians(YAW)
    cams = []
    for name, (x, y, z, look, dist, eye) in SPOTS.items():
        pos = [x - math.cos(yaw) * dist, y - math.sin(yaw) * dist, z + eye]
        pitch = -math.degrees(math.atan2(eye - look, dist))
        label = "BushCam_" + name
        cam = existing.pop(label, None)
        if cam is None:
            cam = uu.spawn(unreal.CineCameraActor, pos, (pitch, YAW, 0.0), label=label, folder="River/BushCams")
        else:
            cam.set_actor_location_and_rotation(uu.vec(*pos), uu.rot(pitch, YAW, 0.0), False, False)
        cc = cam.get_cine_camera_component()
        fb = cc.get_editor_property("filmback")
        fb.set_editor_property("sensor_width", 20.25 * 16.0 / 9.0)
        fb.set_editor_property("sensor_height", 20.25)
        cc.set_editor_property("filmback", fb)
        cc.set_editor_property("current_focal_length", FOCAL_MM)
        cc.set_editor_property("current_aperture", 8.0)
        focus = cc.get_editor_property("focus_settings")
        focus.set_editor_property("focus_method", unreal.CameraFocusMethod.DISABLE)
        cc.set_editor_property("focus_settings", focus)
        cams.append({"name": "bush_" + name, "label": label, "res": [1600, 900], "pos": pos,
                     "rot": [pitch, YAW, 0.0], "hfov_deg": 68.62, "focal_mm": FOCAL_MM})
    for a in existing.values():
        uu.actor_sub().destroy_actor(a)
    with open(os.path.join(rc.STATE_DIR, "bush_cams.json"), "w", encoding="utf-8") as fh:
        json.dump(cams, fh, indent=1)
    return [c["name"] for c in cams]


_cams = main()
