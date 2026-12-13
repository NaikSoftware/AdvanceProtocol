#!/usr/bin/env python3
"""Measure tree-crown shimmer at the z12 game camera (run OUTSIDE the editor, editor up on MCP).

    python3 Tools/ue/foliage_motion.py measure <tag> [seconds]      # record + metrics
    python3 Tools/ue/foliage_motion.py mask                          # crown mask (foliage hidden)

Method: the level viewport pilots Cam_centre_bridge_z12 with the camera static, the rain and the
wreck fire hidden (rain streaks and drifting smoke over the crowns would swamp the numbers), and
SceneCaptureToolset.RecordViewport records it at 30 fps in real time. The crown mask is the set of
pixels that change when every HISM_* actor (trees, bushes, reeds) is hidden. Per pixel, over the
recording: temporal std of luminance, and the mean absolute frame-to-frame difference (the
high-pass part: shimmer and crawl, not the slow 23 s wind sway). Reported over the crowns and over
the rest of the frame as a control.
"""
import json
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
OUT = "/home/naik/Dev/UE/compare/unreal/motion_foliage"
CAM = "Cam_centre_bridge_z12"


def py(code):
    out = subprocess.run([sys.executable, os.path.join(os.path.dirname(HERE), "mcp_call.py"), "py", "-c", code],
                         capture_output=True, text=True, timeout=600)
    return out.stdout.strip()


def setup(hide_foliage=False):
    return py(
        "import unreal as u\n"
        "acts = u.get_editor_subsystem(u.EditorActorSubsystem).get_all_level_actors()\n"
        "ls = u.get_editor_subsystem(u.LevelEditorSubsystem)\n"
        "cam = [x for x in acts if x.get_actor_label() == %r][0]\n"
        "ls.pilot_level_actor(cam)\nls.editor_set_game_view(True)\n"
        "for a in acts:\n"
        "    l = a.get_actor_label()\n"
        "    if l in ('Rain', 'Wreck_Fire'):\n"
        "        a.set_is_temporarily_hidden_in_editor(True)\n"
        "    if l.startswith('HISM_'):\n"
        "        a.set_is_temporarily_hidden_in_editor(%r)\n"
        "'ok'" % (CAM, bool(hide_foliage)))


def restore():
    return py(
        "import unreal as u\n"
        "for a in u.get_editor_subsystem(u.EditorActorSubsystem).get_all_level_actors():\n"
        "    l = a.get_actor_label()\n"
        "    if l in ('Rain', 'Wreck_Fire') or l.startswith('HISM_'):\n"
        "        a.set_is_temporarily_hidden_in_editor(False)\n"
        "ls = u.get_editor_subsystem(u.LevelEditorSubsystem)\nls.eject_pilot_level_actor()\n'ok'")


def record(seconds):
    from mcp_tools import tool
    r = tool("SceneCaptureToolset.SceneCaptureToolset.RecordViewport",
             {"options": {"source": "EditorViewport", "maxResolution": 1640, "frameRate": 30},
              "durationSeconds": seconds})
    return r["filesystemPath"], r


def frames(path):
    """Yield luminance frames (float32) from an MP4 through ffmpeg."""
    probe = json.loads(subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                                       "stream=width,height", "-of", "json", path],
                                      capture_output=True, text=True).stdout)["streams"][0]
    w, h = probe["width"], probe["height"]
    p = subprocess.Popen(["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "gray", "-"],
                         stdout=subprocess.PIPE)
    n = w * h
    while True:
        buf = p.stdout.read(n)
        if len(buf) < n:
            break
        yield np.frombuffer(buf, np.uint8).reshape(h, w).astype(np.float32)


def stats(path, skip=30):
    mean = m2 = dsum = None
    prev = None
    k = 0
    for i, f in enumerate(frames(path)):
        if i < skip:                       # first second: TSR history and streaming settle
            prev = f
            continue
        k += 1
        if mean is None:
            mean = np.zeros_like(f); m2 = np.zeros_like(f); dsum = np.zeros_like(f)
        d = f - mean
        mean += d / k
        m2 += d * (f - mean)
        dsum += np.abs(f - prev)
        prev = f
    return mean, np.sqrt(m2 / max(k - 1, 1)), dsum / max(k, 1), k


def mask():
    os.makedirs(OUT, exist_ok=True)
    setup(hide_foliage=True)
    path, _ = record(3)
    bare, _, _, _ = stats(path, skip=20)
    setup(hide_foliage=False)
    path, _ = record(3)
    full, _, _, _ = stats(path, skip=20)
    m = np.abs(full - bare) > 10.0
    np.save(os.path.join(OUT, "crown_mask.npy"), m)
    from PIL import Image
    Image.fromarray((m * 255).astype(np.uint8)).save(os.path.join(OUT, "crown_mask.png"))
    restore()
    print(json.dumps({"crown_px": int(m.sum()), "shape": list(m.shape)}))


def measure(tag, seconds):
    os.makedirs(OUT, exist_ok=True)
    setup()
    path, info = record(seconds)
    restore()
    mean, std, mad, k = stats(path)
    m = np.load(os.path.join(OUT, "crown_mask.npy"))
    ctrl = ~m
    ctrl[:int(0.2 * m.shape[0])] = False      # leave out the top haze band
    res = {"tag": tag, "frames": k, "fps": info.get("achievedFrameRate"), "video": path,
           "crown_std": float(std[m].mean()), "crown_absdiff": float(mad[m].mean()),
           "crown_absdiff_p95": float(np.percentile(mad[m], 95)),
           "ground_std": float(std[ctrl].mean()), "ground_absdiff": float(mad[ctrl].mean())}
    from PIL import Image
    Image.fromarray(np.clip(mad * 40, 0, 255).astype(np.uint8)).save(os.path.join(OUT, "absdiff_%s.png" % tag))
    with open(os.path.join(OUT, "metrics_%s.json" % tag), "w") as fh:
        json.dump(res, fh, indent=1)
    print(json.dumps(res))


if __name__ == "__main__":
    if sys.argv[1] == "mask":
        mask()
    else:
        measure(sys.argv[2], float(sys.argv[3]) if len(sys.argv) > 3 else 20.0)
