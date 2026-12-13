"""Close-up cameras on road joins for the visual gate: junction mouths, a bridge end, dead ends.

Run in the editor (run_in_editor.py closeup_cams.py). Spawns (or moves) one CineCameraActor per
spot, labelled Close_<name>, in River/Closeups, looking down at the game pitch (38 deg, yaw -135,
the z6 lens) from 30 m, and writes state/closeup_cams.json for capture.py:

    python3 Tools/ue/run_in_editor.py capture.py RIVER_CAPTURE_CAMS=$PWD/Tools/ue/state/closeup_cams.json \
        RIVER_CAPTURE_DIR=/home/naik/Dev/UE/compare/unreal/junctions RIVER_CAPTURE_WARMUP=60

Spots come from roads.json: every junction where a dirt track meets asphalt, the first bridge
end of an asphalt road, and every dirt-track end that is not a junction (dead ends).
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

DIST_CM = 3000.0
PITCH, YAW = -38.0, -135.0
FOCAL_MM = 26.376526780024744      # the comparison cameras' lens (vFOV 42 at 16:9)


def _point_at(pts, arc):
    acc = 0.0
    for a, b in zip(pts, pts[1:]):
        seg = math.hypot(b[0] - a[0], b[1] - a[1])
        if acc + seg >= arc:
            t = (arc - acc) / max(seg, 1e-6)
            return [a[i] + (b[i] - a[i]) * t for i in range(3)]
        acc += seg
    return list(pts[-1])


def spots():
    roads = rc.load_roads()
    js = [j for j in roads["junctions"]]
    out = []
    for i, j in enumerate(js):
        surf = set()
        for r in roads["roads"]:
            for e in (r["points"][0], r["points"][-1]):
                if math.hypot(e[0] - j[0], e[1] - j[1]) < 50:
                    surf.add(r["surface"])
        if surf == {"asphalt", "dirt"}:
            out.append(("jn%d" % i, j))
    bridge = [r for r in roads["roads"] if r["surface"] == "asphalt" and r.get("on_bridge_spans")]
    if bridge:
        r = bridge[0]
        out.append(("bridge_end_r%d" % r["id"], _point_at(r["points"], r["on_bridge_spans"][0][0] - 400.0)))
    for r in roads["roads"]:
        if r["surface"] != "dirt":
            continue
        for e in (r["points"][0], r["points"][-1]):
            x0, y0, x1, y1 = rc.board_extent_cm()
            # Every dead end lies off the board; the nearest ones are still in the rendered ring.
            m = 7000.0
            if min(math.hypot(e[0] - j[0], e[1] - j[1]) for j in js) > 50 and \
                    x0 - m < e[0] < x1 + m and y0 - m < e[1] < y1 + m:
                out.append(("dead_end_r%d" % r["id"], e))
    return out


def main():
    yaw, pitch = math.radians(YAW), math.radians(PITCH)
    fwd = (math.cos(pitch) * math.cos(yaw), math.cos(pitch) * math.sin(yaw), math.sin(pitch))
    existing = {a.get_actor_label(): a for a in uu.actor_sub().get_all_level_actors()
                if a.get_actor_label().startswith("Close_")}
    cams = []
    for name, p in spots():
        pos = [p[0] - fwd[0] * DIST_CM, p[1] - fwd[1] * DIST_CM, p[2] - fwd[2] * DIST_CM]
        label = "Close_" + name
        cam = existing.pop(label, None)
        if cam is None:
            cam = uu.spawn(unreal.CineCameraActor, pos, (PITCH, YAW, 0.0), label=label, folder="River/Closeups")
        else:
            cam.set_actor_location_and_rotation(uu.vec(*pos), uu.rot(PITCH, YAW, 0.0), False, False)
        cc = cam.get_cine_camera_component()
        fb = cc.get_editor_property("filmback")
        fb.set_editor_property("sensor_width", 20.25 * 16.0 / 9.0)
        fb.set_editor_property("sensor_height", 20.25)
        cc.set_editor_property("filmback", fb)
        cc.set_editor_property("current_focal_length", FOCAL_MM)
        cc.set_editor_property("current_aperture", 8.0)      # the PPV's f/8 (see build_level cameras)
        focus = cc.get_editor_property("focus_settings")
        focus.set_editor_property("focus_method", unreal.CameraFocusMethod.DISABLE)
        cc.set_editor_property("focus_settings", focus)
        cams.append({"name": "junction_" + name, "label": label, "res": [1600, 900], "pos": pos,
                     "rot": [PITCH, YAW, 0.0], "hfov_deg": 68.62, "focal_mm": FOCAL_MM})
    for a in existing.values():
        uu.actor_sub().destroy_actor(a)
    path = os.path.join(rc.STATE_DIR, "closeup_cams.json")
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(cams, fh, indent=1)
    return [c["name"] for c in cams]


_closeups = main()
