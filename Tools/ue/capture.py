"""Render every comparison camera to /home/naik/Dev/UE/compare/unreal/<name>.png (1600x900).

Run in a full editor with a level viewport (HighResShot renders through it):
    UnrealEditor RiverProto.uproject /Game/Maps/River -ExecutePythonScript=/abs/Tools/ue/capture.py
    (add RIVER_QUIT=1 to quit when done)
or via remote execution into a running editor.

Why a tick callback: AutomationLibrary.take_high_res_screenshot only queues the shot (the
capture happens on a later editor frame through FTSTicker), so a plain loop would capture
nothing. The script registers a Slate post-tick callback that, per camera:
  pilot the CineCameraActor -> warm up N frames (Lumen GI/reflections converge, streaming)
  -> take_high_res_screenshot(camera=...) -> wait for UAutomationEditorTask.is_task_done()
  -> move the written file to <name>.png -> next camera.
take_high_res_screenshot also calls FinishLoadingBeforeScreenshot() (flushes shader compiles
and streaming) before it queues the shot (read in AutomationBlueprintFunctionLibrary.cpp).

Env:
    RIVER_CAPTURE_MODE=highres|scenecapture   (scenecapture: SceneCapture2D -> RT -> PNG,
                                               synchronous, lower fidelity: a fallback only)
    RIVER_CAPTURE_WARMUP=120                  frames before each shot
    RIVER_CAPTURE_ONLY=name1,name2            subset of cameras
    RIVER_CAPTURE_CAMS=/abs/cams.json         camera list other than state/cameras.json (test views)
    RIVER_CAPTURE_DIR=/abs/dir                output directory other than compare/unreal
    RIVER_CAPTURE_ADVANCE_S=0.25              advance every Niagara component this much sim time
                                              before each shot (motion sequences: the editor does
                                              not tick Niagara between high-res shots)
    RIVER_QUIT=1                              quit the editor when finished
Confirmed in 5.9 source: AutomationBlueprintFunctionLibrary::TakeHighResScreenshot (argument order
ResX, ResY, Filename, Camera, bMaskEnabled, bCaptureHDR, ComparisonTolerance, ComparisonNotes, Delay,
bForceGameView), UAutomationEditorTask::IsTaskDone/IsValidTask, USceneCaptureComponent2D::CaptureScene,
UKismetRenderingLibrary::CreateRenderTarget2D/ExportRenderTarget, LevelEditorSubsystem PilotLevelActor /
EjectPilotLevelActor / EditorSetGameView. Python spellings of enum values and of the Slate tick
registration are derived, marked "# UNVERIFIED" where used.
Writes compare/unreal/capture_report.json (per frame: file, camera, mean editor frame time).
"""

import glob
import json
import os
import shutil
import sys
import time

import unreal

_HERE = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else \
    os.environ.get("RIVER_UE_TOOLS", "/home/naik/Dev/UE/RiverProto/Tools/ue")
if _HERE not in sys.path:
    sys.path.insert(0, _HERE)

import river_common as rc  # noqa: E402
import ue_util as uu       # noqa: E402

MODE = os.environ.get("RIVER_CAPTURE_MODE", "highres")
WARMUP = int(os.environ.get("RIVER_CAPTURE_WARMUP", "120"))
ONLY = set(filter(None, os.environ.get("RIVER_CAPTURE_ONLY", "").split(",")))
ADVANCE_S = float(os.environ.get("RIVER_CAPTURE_ADVANCE_S", "0"))
STARTUP_TICKS = 60            # let the editor finish opening its viewports
TIMEOUT_TICKS = 3000

log = uu.make_log("capture")


def load_cameras():
    path = os.environ.get("RIVER_CAPTURE_CAMS") or os.path.join(rc.STATE_DIR, "cameras.json")
    if os.path.isfile(path):
        cams = rc.load_json(path)
    else:
        log.warn("%s missing; deriving cameras from frames.json" % path)
        cams = [{"name": c["name"], "label": "Cam_" + c["name"], "res": c["res"], "pos": c["pos"],
                 "rot": c["rot"], "hfov_deg": c["lens"]["hfov_deg"]} for c in rc.comparison_cameras()]
    if ONLY:
        cams = [c for c in cams if c["name"] in ONLY]
    return cams


def ensure_level():
    world = uu.editor_world()
    if world is None or not world.get_path_name().startswith(rc.MAP_PATH):
        if not uu.level_sub().load_level(rc.MAP_PATH):
            raise RuntimeError("cannot load %s" % rc.MAP_PATH)


def find_actor(label):
    for a in uu.actor_sub().get_all_level_actors():
        if a.get_actor_label() == label:
            return a
    return None


def collect_output(base_noext, final_path, since):
    """HighResShot may add an extension; pick the newest matching file written after `since`."""
    cands = [p for p in glob.glob(base_noext + "*") if os.path.getmtime(p) >= since - 1 and p.lower().endswith(".png")]
    if not cands:
        return False
    newest = max(cands, key=os.path.getmtime)
    if os.path.abspath(newest) != os.path.abspath(final_path):
        shutil.move(newest, final_path)
    return True


# --------------------------------------------------------------------------- scene capture fallback

def scenecapture_all(cams):
    world = uu.editor_world()
    results = []
    for c in cams:
        w, h = c["res"]
        rt = unreal.RenderingLibrary.create_render_target2d(world, w, h,
                                                            unreal.TextureRenderTargetFormat.RTF_RGBA8,  # UNVERIFIED (enum spelling)
                                                            unreal.LinearColor(0, 0, 0, 1), False, False)
        cap = uu.actor_sub().spawn_actor_from_class(unreal.SceneCapture2D, uu.vec(*c["pos"]), uu.rot(*c["rot"]),
                                                    True)
        comp = cap.get_component_by_class(unreal.SceneCaptureComponent2D)
        uu.set_props(comp, {
            "fov_angle": float(c["hfov_deg"]),
            "texture_target": rt,
            "capture_source": unreal.SceneCaptureSource.SCS_FINAL_COLOR_LDR,  # UNVERIFIED (enum spelling)
            "capture_every_frame": False,
            "capture_on_movement": False,
        }, log, "SceneCaptureComponent2D")
        comp.capture_scene()
        name = c["name"] + ".png"
        unreal.RenderingLibrary.export_render_target(world, rt, rc.UNREAL_SHOTS_DIR, name)
        uu.actor_sub().destroy_actor(cap)
        ok = os.path.isfile(os.path.join(rc.UNREAL_SHOTS_DIR, name))
        (log.info if ok else log.error)("scenecapture %s -> %s" % (c["name"], "ok" if ok else "MISSING"))
        results.append({"name": c["name"], "file": name, "mode": "scenecapture", "ok": ok})
    return results


# --------------------------------------------------------------------------- high-res state machine

class Shooter:
    def __init__(self, cams):
        self.cams = cams
        self.i = 0
        self.state = "startup"
        self.ticks = 0
        self.task = None
        self.t_shot = 0.0
        self.dts = []
        self.results = []
        self.handle = unreal.register_slate_post_tick_callback(self.tick)  # UNVERIFIED (PythonScriptPlugin helper, not read)

    def finish(self):
        unreal.unregister_slate_post_tick_callback(self.handle)
        try:
            uu.level_sub().eject_pilot_level_actor()
            uu.level_sub().editor_set_game_view(False)
        except Exception:  # noqa: BLE001
            pass
        write_report(self.results)
        log.close()
        unreal.EditorPythonScripting.set_keep_python_script_alive(False)
        if os.environ.get("RIVER_QUIT") == "1":
            unreal.SystemLibrary.quit_editor()

    def tick(self, dt):
        try:
            self._tick(dt)
        except Exception as exc:  # noqa: BLE001
            log.error("capture aborted: %r" % (exc,))
            self.finish()

    def _tick(self, dt):
        self.ticks += 1
        if self.state == "startup":
            if self.ticks >= STARTUP_TICKS:
                self.state, self.ticks = "pilot", 0
            return
        if self.i >= len(self.cams):
            log.info("all %d cameras done" % len(self.cams))
            self.finish()
            return
        c = self.cams[self.i]
        if self.state == "pilot":
            self.actor = find_actor(c["label"])
            if self.actor is None:
                log.error("camera actor %s not in level (run build_level.py)" % c["label"])
                self.results.append({"name": c["name"], "ok": False, "error": "camera missing"})
                self.i += 1
                return
            uu.level_sub().pilot_level_actor(self.actor)
            uu.level_sub().editor_set_game_view(True)
            if ADVANCE_S > 0:
                for a in uu.actor_sub().get_all_level_actors():
                    if isinstance(a, unreal.NiagaraActor):
                        a.get_editor_property("niagara_component").advance_simulation(
                            max(1, int(round(ADVANCE_S * 30))), 1.0 / 30.0)
            self.state, self.ticks, self.dts = "warmup", 0, []
            log.info("camera %s: warming up %d frames" % (c["name"], WARMUP))
        elif self.state == "warmup":
            self.dts.append(dt)
            if self.ticks >= WARMUP:
                w, h = c["res"]
                self.base = os.path.join(rc.UNREAL_SHOTS_DIR, c["name"])
                self.t_shot = time.time()
                self.task = unreal.AutomationLibrary.take_high_res_screenshot(
                    w, h, self.base + ".png", self.actor, False, False,
                    unreal.ComparisonTolerance.LOW, "", 0.0, True)  # UNVERIFIED (enum spelling)
                self.state, self.ticks = "wait", 0
        elif self.state == "wait":
            done = self.task is None or not self.task.is_valid_task() or self.task.is_task_done()
            final = self.base + ".png"
            if done and collect_output(self.base, final, self.t_shot):
                ms = 1000.0 * sum(self.dts) / max(1, len(self.dts))
                log.info("captured %s (editor frame %.1f ms avg over warm-up)" % (final, ms))
                self.results.append({"name": c["name"], "file": os.path.basename(final), "ok": True,
                                     "mode": "highres", "res": c["res"], "editor_frame_ms": round(ms, 2),
                                     "camera": {"pos": c["pos"], "rot": c["rot"]}})
                self.i, self.state, self.ticks = self.i + 1, "pilot", 0
            elif self.ticks > TIMEOUT_TICKS:
                log.error("timeout waiting for %s" % final)
                self.results.append({"name": c["name"], "ok": False, "error": "timeout"})
                self.i, self.state, self.ticks = self.i + 1, "pilot", 0


def write_report(results):
    path = os.path.join(rc.UNREAL_SHOTS_DIR, "capture_report.json")
    with open(path, "w", encoding="utf-8") as fh:
        json.dump({"mode": MODE, "warmup_frames": WARMUP, "label": "desktop ceiling (UE 5.9), not the phone game",
                   "frames": results}, fh, indent=1)
    log.info("wrote %s" % path)


def main():
    if os.environ.get("RIVER_CAPTURE_DIR"):
        rc.UNREAL_SHOTS_DIR = os.environ["RIVER_CAPTURE_DIR"]
    os.makedirs(rc.UNREAL_SHOTS_DIR, exist_ok=True)
    ensure_level()
    cams = load_cameras()
    log.info("capturing %d cameras in %s mode -> %s" % (len(cams), MODE, rc.UNREAL_SHOTS_DIR))
    if MODE == "scenecapture":
        write_report(scenecapture_all(cams))
        log.close()
        if os.environ.get("RIVER_QUIT") == "1":
            unreal.SystemLibrary.quit_editor()
        return None
    # -ExecutePythonScript quits the editor on the next tick unless the script asks to stay alive.
    unreal.EditorPythonScripting.set_keep_python_script_alive(True)
    return Shooter(cams)      # keep a reference alive in the interpreter


_river_shooter = main()
