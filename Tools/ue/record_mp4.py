#!/usr/bin/env python3
"""Real-speed MP4 of a camera (run OUTSIDE the editor, editor up on MCP).

    python3 Tools/ue/record_mp4.py <CamActorLabel> <seconds> <out.mp4>

Pilots the camera in the level viewport (game view), records it with
SceneCaptureToolset.RecordViewport at 30 fps (the editor ticks Niagara, rain and wind in real
time there, unlike high-res shots), then crops the 16:9 letterbox and re-encodes H.264 yuv420p.
"""
import json
import os
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from mcp_tools import tool  # noqa: E402


def py(code):
    return subprocess.run([sys.executable, os.path.join(os.path.dirname(HERE), "mcp_call.py"), "py", "-c", code],
                          capture_output=True, text=True, timeout=600).stdout.strip()


def main(cam, seconds, out, src=None):
    if src:
        return encode(src, out, {})
    py("import unreal as u\nls = u.get_editor_subsystem(u.LevelEditorSubsystem)\n"
       "a = [x for x in u.get_editor_subsystem(u.EditorActorSubsystem).get_all_level_actors()"
       " if x.get_actor_label() == %r][0]\nls.pilot_level_actor(a)\nls.editor_set_game_view(True)\n'ok'" % cam)
    r = tool("SceneCaptureToolset.SceneCaptureToolset.RecordViewport",
             {"options": {"source": "EditorViewport", "maxResolution": 1920, "frameRate": 30},
              "durationSeconds": seconds})
    py("import unreal as u\nu.get_editor_subsystem(u.LevelEditorSubsystem).eject_pilot_level_actor()\n'ok'")
    return encode(r["filesystemPath"], out, r)


def encode(src, out, r):
    pr = json.loads(subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                                    "stream=width,height,codec_name", "-of", "json", src],
                                   capture_output=True, text=True).stdout)["streams"][0]
    w, h = pr["width"], pr["height"]
    # Letterbox: rows of a mid-recording frame that are (near) uniform black.
    raw = subprocess.run(["ffmpeg", "-v", "error", "-ss", "2", "-i", src, "-frames:v", "1", "-f", "rawvideo",
                          "-pix_fmt", "gray", "-"], capture_output=True).stdout
    f = np.frombuffer(raw, np.uint8).reshape(h, w).astype(float)
    # Central columns only: the viewport's red border and its warning badge sit at the edges.
    # The picture is the longest run of lit rows (the border rows above and below are short runs).
    lit = f[:, w // 10: -w // 10].mean(axis=1) > 6.0
    best, start = (0, 0), None
    for y, v in enumerate(list(lit) + [False]):
        if v and start is None:
            start = y
        elif not v and start is not None:
            best = max(best, (y - start, start))
            start = None
    y0, y1 = best[1] + 2, best[1] + best[0] - 2
    ch = (y1 - y0) // 2 * 2
    cw = (w - 8) // 2 * 2
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", src, "-vf", "crop=%d:%d:4:%d" % (cw, ch, y0),
                    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-preset", "slow", "-r", "30",
                    "-movflags", "+faststart", out], check=True)
    print(json.dumps({"out": out, "src": src, "src_codec": pr["codec_name"], "crop": [cw, ch, 4, y0],
                      "frames": r.get("frameCount"), "dropped": r.get("droppedFrameCount"),
                      "fps": r.get("achievedFrameRate")}))


if __name__ == "__main__":
    main(sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None)
