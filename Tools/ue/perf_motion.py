#!/usr/bin/env python3
"""GPU frame times, the mobile-like frame and the motion sequence for the River comparison.
Run OUTSIDE the editor, with the editor up on the MCP port (one client at a time):

    python3 Tools/ue/perf_motion.py gpu      # desktop vs mobile-like GPU ms at centre_bridge_z12
    python3 Tools/ue/perf_motion.py mobile   # compare/unreal/centre_bridge_z12_mobile_like.png
    python3 Tools/ue/perf_motion.py motion   # compare/unreal/motion/frame_NNN.png + .webp

Mobile-like = the desktop build with Lumen GI/reflections, virtual shadow maps and Nanite off and
the volumetric cloud hidden; every CVar is restored and read back afterwards (results printed as
JSON, for build_report.json). GPU ms come from PerfToolset.GpuProfilerToolset.TriggerGPUProfile
(sum of the top-level queues) with the level viewport piloting Cam_centre_bridge_z12.
"""
import glob
import json
import os
import shutil
import statistics
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from mcp_tools import tool  # noqa: E402

SHOTS = "/home/naik/Dev/UE/compare/unreal"
CAM = "centre_bridge_z12"
MOBILE_CVARS = {"r.DynamicGlobalIlluminationMethod": 0, "r.ReflectionMethod": 2,
                "r.Shadow.Virtual.Enable": 0, "r.Nanite": 0}


def py(code):
    out = subprocess.run([sys.executable, os.path.join(os.path.dirname(HERE), "mcp_call.py"), "py", "-c", code],
                         capture_output=True, text=True, timeout=600)
    return out.stdout.strip()


def set_cvars(values, hide_cloud):
    code = ("import unreal, json\n"
            "w = unreal.EditorLevelLibrary.get_editor_world()\n"
            "vals = %r\n"
            "for k, v in vals.items():\n"
            "    unreal.SystemLibrary.execute_console_command(w, '%%s %%d' %% (k, v))\n"
            "for a in unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors():\n"
            "    if isinstance(a, unreal.VolumetricCloud):\n"
            "        a.set_actor_hidden_in_game(%r); a.set_is_temporarily_hidden_in_editor(%r)\n"
            "json.dumps([unreal.SystemLibrary.get_console_variable_int_value(k) for k in vals])\n"
            % (values, hide_cloud, hide_cloud))
    return json.loads(py(code))


def pilot(label, on=True):
    if on:
        py("import unreal\nls = unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)\n"
           "a = [x for x in unreal.get_editor_subsystem(unreal.EditorActorSubsystem).get_all_level_actors()"
           " if x.get_actor_label() == %r][0]\nls.pilot_level_actor(a)\nls.editor_set_game_view(True)\n'ok'" % label)
    else:
        py("import unreal\nls = unreal.get_editor_subsystem(unreal.LevelEditorSubsystem)\n"
           "ls.eject_pilot_level_actor()\nls.editor_set_game_view(False)\n'ok'")


def gpu_sample(n=9):
    totals, passes = [], {}
    for _ in range(n):
        tree = tool("PerfToolset.GpuProfilerToolset.TriggerGPUProfile", {"minInclusiveMs": 0.05})
        if not tree:
            continue
        totals.append(sum(q["InclusiveMs"] for q in tree))
        for q in tree:
            stack = list(q.get("Children", []))
            while stack:
                p = stack.pop()
                if p["Name"] in ("RenderDeferredLighting", "ShadowDepths", "PostProcessing", "Translucency",
                                 "Nanite::VisBuffer", "LumenSceneUpdate", "LumenSceneLighting", "BasePass",
                                 "VolumetricCloudShadow", "RenderVolumetricCloud", "PrePass", "Lights",
                                 "RenderTranslucency"):
                    passes.setdefault(p["Name"], []).append(p["InclusiveMs"])
                stack.extend(p.get("Children", []))
        time.sleep(0.4)
    return {"median_ms": round(statistics.median(totals), 2) if totals else None, "samples": len(totals),
            "top_passes_ms": {k: round(statistics.median(v), 2) for k, v in
                              sorted(passes.items(), key=lambda kv: -statistics.median(kv[1]))[:8]}}


def run_capture(out_dir, cams_json=None, only=None, warm=90, advance_s=0.0):
    os.makedirs(out_dir, exist_ok=True)
    rep = os.path.join(out_dir, "capture_report.json")
    if os.path.exists(rep):
        os.remove(rep)
    args = [sys.executable, os.path.join(HERE, "run_in_editor.py"), "capture.py",
            "RIVER_CAPTURE_DIR=" + out_dir, "RIVER_CAPTURE_WARMUP=%d" % warm,
            "RIVER_CAPTURE_ADVANCE_S=%g" % advance_s]
    if cams_json:
        args.append("RIVER_CAPTURE_CAMS=" + cams_json)
    if only:
        args.append("RIVER_CAPTURE_ONLY=" + only)
    subprocess.run(args, check=True)
    for _ in range(600):
        if os.path.exists(rep):
            return json.load(open(rep))
        time.sleep(2)
    raise RuntimeError("capture did not finish: " + out_dir)


def cmd_gpu():
    pilot("Cam_" + CAM)
    time.sleep(4)
    desktop = gpu_sample()
    applied = set_cvars(MOBILE_CVARS, True)
    time.sleep(4)
    mobile = gpu_sample()
    restored = set_cvars({k: 1 for k in MOBILE_CVARS}, False)
    pilot(None, on=False)
    print(json.dumps({"camera": CAM, "desktop": desktop, "mobile_like": mobile, "mobile_cvars": MOBILE_CVARS,
                      "applied_read_back": applied, "restored_read_back": restored}, indent=1))


def cmd_mobile():
    tmp = os.path.join(SHOTS, "_mobile_tmp")
    applied = set_cvars(MOBILE_CVARS, True)
    try:
        run_capture(tmp, only=CAM)
    finally:
        restored = set_cvars({k: 1 for k in MOBILE_CVARS}, False)
    shutil.move(os.path.join(tmp, CAM + ".png"), os.path.join(SHOTS, CAM + "_mobile_like.png"))
    shutil.rmtree(tmp, ignore_errors=True)
    print(json.dumps({"frame": os.path.join(SHOTS, CAM + "_mobile_like.png"), "cvars": MOBILE_CVARS,
                      "applied_read_back": applied, "volumetric_cloud": "hidden",
                      "restored_and_read_back": restored}, indent=1))


FRAME_S = 0.25     # 4 fps of simulated time


# This strip is NOT a real-speed view of the foliage: crowns change ~2.2 grey levels between its
# frames (warm 4 or warm 32 alike) against ~0.7 in a real-time recording sampled at the same
# 0.25 s (record_mp4.py). Material time (the card sway) keeps running in real time between the
# shots, several seconds apart, so the sway is sampled at random phases and reads as shimmer.
# Judge foliage motion from record_mp4.py, not from this.
def cmd_motion(n=40, warm=4):
    out = os.path.join(SHOTS, "motion")
    shutil.rmtree(out, ignore_errors=True)
    cams = json.load(open(os.path.join(HERE, "state", "cameras.json")))
    cam = [c for c in cams if c["name"] == CAM][0]
    seq = [dict(cam, name="frame_%03d" % i) for i in range(n)]
    seq_path = os.path.join(HERE, "state", "_motion_cams.json")
    json.dump(seq, open(seq_path, "w"))
    # The editor does not tick Niagara between high-res shots (realtime viewport or not): each shot
    # advances the smoke, fire and rain by FRAME_S of simulated time instead.
    run_capture(out, cams_json=seq_path, warm=warm, advance_s=FRAME_S)
    os.remove(seq_path)
    from PIL import Image
    paths = sorted(glob.glob(os.path.join(out, "frame_*.png")))
    frames = [Image.open(p).convert("RGB").resize((1024, 576)) for p in paths]
    ms = int(1000 * FRAME_S)
    frames[0].save(os.path.join(out, CAM + "_motion.webp"), save_all=True, append_images=frames[1:],
                   duration=ms, loop=0, quality=80)
    print(json.dumps({"dir": out, "frames": len(frames), "sim_s_per_frame": FRAME_S, "ms_per_frame": ms}))


if __name__ == "__main__":
    {"gpu": cmd_gpu, "mobile": cmd_mobile, "motion": cmd_motion}[sys.argv[1]]()
