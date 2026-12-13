#!/usr/bin/env python3
"""Real-speed motion check of the wreck fire and smoke (run OUTSIDE the editor, editor up on MCP).

    python3 Tools/ue/fx_motion.py record [seconds] [out_dir]   # pilot Cam_wreck_z6, record MP4, analyse
    python3 Tools/ue/fx_motion.py analyse <file.mp4> [out_dir]

Why a viewport recording: high-res shots do not tick Niagara (capture.py has to advance it by
hand), so a 4 fps shot sequence aliases a 30 fps flipbook and a 3 Hz spawn cadence. The level
viewport does tick Niagara in real time, and SceneCaptureToolset.RecordViewport writes what it
shows at 30 fps.

The analysis answers "does anything pulse": the mean luminance of a fire box and of five bands up
the plume, frame by frame, detrended (a 3 s moving average removed), then the power spectrum.
A periodic look (a puff launched every 0.3 s, a 2 s flipbook loop, a lockstep flicker) is a peak
far above the band's noise floor at its frequency; chaotic motion is a flat-ish red spectrum.
Reports the strongest peak per region (frequency, peak / median power) and the power at the
suspect frequencies. Writes motion_metrics.json, a luminance plot and strips of crops.
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
OUT = "/home/naik/Dev/UE/compare/unreal/motion_wreck"
CAM = "Cam_wreck_z6"
# Regions in the recorded frame (1640 x 1256 viewport, the 16:9 camera letterboxed to 1640 x 922
# from y 167), in pixels; set from a still of Cam_wreck_z6 with the wreck at about (815, 760).
SUSPECT_HZ = {"smoke_spawn_old_3.33": 30.0 / 9.0, "flame_loop_0.47": 30.0 / 64.0, "flame_fps_15": 15.0}


def py(code):
    out = subprocess.run([sys.executable, os.path.join(os.path.dirname(HERE), "mcp_call.py"), "py", "-c", code],
                         capture_output=True, text=True, timeout=600)
    return out.stdout.strip()


def record(seconds, out_dir):
    from mcp_tools import tool
    py("import unreal as u\nls = u.get_editor_subsystem(u.LevelEditorSubsystem)\n"
       "a = [x for x in u.get_editor_subsystem(u.EditorActorSubsystem).get_all_level_actors()"
       " if x.get_actor_label() == %r][0]\nls.pilot_level_actor(a)\nls.editor_set_game_view(True)\n'ok'" % CAM)
    r = tool("SceneCaptureToolset.SceneCaptureToolset.RecordViewport",
             {"options": {"source": "EditorViewport", "maxResolution": 1640, "frameRate": 30},
              "durationSeconds": seconds})
    print(json.dumps({k: r[k] for k in ("filesystemPath", "frameCount", "droppedFrameCount", "achievedFrameRate")}))
    return r["filesystemPath"], r.get("achievedFrameRate", 30.0)


def find_regions(frames):
    """Fire box: the brightest warm blob; plume bands stacked above it, following the lean."""
    import numpy as np
    f = np.mean(frames[:30], axis=0)
    r, g, b = f[..., 2], f[..., 1], f[..., 0]
    warm = (r > 200) & (g > 110) & (b < 160)
    warm[:180, :] = False                      # letterbox and the red recording border
    warm[1080:, :] = False
    warm[:, :12] = False
    warm[:, -12:] = False
    ys, xs = np.nonzero(warm)
    y, x = int(np.median(ys)), int(np.median(xs))
    fire = (int(x) - 40, int(y) - 50, int(x) + 40, int(y) + 30)
    bands = []
    for i in range(5):
        cy = y - 90 - i * 70
        cx = x + 10 + i * 18                     # the plume leans right on screen
        bands.append((int(cx) - 60, int(cy) - 35, int(cx) + 60, int(cy) + 35))
    return fire, bands


def analyse(path, out_dir, fps=30.0):
    import cv2
    import numpy as np
    os.makedirs(out_dir, exist_ok=True)
    # Two streaming passes (a 25 s 1640 x 1256 clip does not fit in memory as float frames).
    cap = cv2.VideoCapture(path)
    head = []
    while len(head) < 30:
        ok, f = cap.read()
        if not ok:
            break
        head.append(f.astype(np.float32))
    cap.release()
    fire, bands = find_regions(head)
    del head
    regions = {"fire": fire}
    regions.update({"plume_%d" % i: b for i, b in enumerate(bands)})
    regions["control_ground"] = (fire[0] - 420, fire[1] + 120, fire[0] - 300, fire[1] + 190)
    lum = {k: [] for k in regions}
    x0 = min(b[0] for b in bands + [fire]) - 40
    x1 = max(b[2] for b in bands + [fire]) + 40
    y0 = max(0, min(b[1] for b in bands) - 40)
    y1 = fire[3] + 30
    fx0, fy0, fx1, fy1 = fire
    plume_crops, fire_crops, mid = [], [], None
    cap = cv2.VideoCapture(path)
    i = 0
    while True:
        ok, f = cap.read()
        if not ok:
            break
        g = f.astype(np.float32)
        y = 0.299 * g[..., 2] + 0.587 * g[..., 1] + 0.114 * g[..., 0]
        for name, (a, b, c, d) in regions.items():
            lum[name].append(float(y[b:d, a:c].mean()))
        if i % int(fps / 2) == 0 and i < 6 * fps:
            plume_crops.append(f[y0:y1, x0:x1].copy())
        if i < 24:
            fire_crops.append(cv2.resize(f[fy0 - 20:fy1 + 10, fx0 - 20:fx1 + 20], None, fx=3, fy=3,
                                         interpolation=cv2.INTER_NEAREST))
        if i == 150:
            mid = f.copy()
        i += 1
    cap.release()
    lum = {k: np.array(v) for k, v in lum.items()}
    n = len(lum["fire"])
    win = int(3 * fps)
    freqs = np.fft.rfftfreq(n, 1.0 / fps)
    res = {"file": path, "frames": n, "fps": fps, "seconds": round(n / fps, 2), "regions": {}}
    for name, s in lum.items():
        trend = np.convolve(s, np.ones(win) / win, mode="same")
        d = (s - trend)[win:-win]
        d = d * np.hanning(len(d))
        p = np.abs(np.fft.rfft(d, n)) ** 2
        band = (freqs > 0.2) & (freqs < 12.0)
        med = float(np.median(p[band]))
        # A periodic pulse is a line standing above its own neighbourhood of the spectrum (the
        # turbulence spectrum is red, so a raw peak / median favours the lowest bins). Prominence =
        # power at f over the median of the bins between 0.6 f and 1.6 f, the line itself excluded.
        def prom(j):
            lo, hi = int(j * 0.6), int(j * 1.6) + 1
            nb = np.r_[p[max(1, lo):max(1, j - 2)], p[j + 3:hi]]
            return float(p[max(0, j - 1):j + 2].max() / max(np.median(nb), 1e-12)) if len(nb) else 0.0
        js = [j for j in range(len(freqs)) if 0.3 < freqs[j] < 12.0]
        proms = [prom(j) for j in js]
        jb = js[int(np.argmax(proms))]
        k = int(np.argmax(np.where(band, p, 0)))
        sus = {}
        for lab, hz in SUSPECT_HZ.items():
            sus[lab] = round(prom(int(np.argmin(np.abs(freqs - hz)))), 2)
        ac = np.correlate(d, d, "full")[len(d) - 1:]
        ac = ac / ac[0]
        lag = int(np.argmax(ac[int(0.25 * fps):int(4 * fps)])) + int(0.25 * fps)
        res["regions"][name] = {
            "box": regions[name], "mean_lum": round(float(s.mean()), 2), "std_lum": round(float(s.std()), 2),
            "detrended_std": round(float((s - trend)[win:-win].std()), 3),
            "most_prominent_hz": round(float(freqs[jb]), 3), "most_prominent": round(max(proms), 2),
            "suspect_prominence": sus,
            "autocorr_best_lag_s": round(lag / fps, 2), "autocorr_best": round(float(ac[lag]), 3)}
    json.dump(res, open(os.path.join(out_dir, "motion_metrics.json"), "w"), indent=1)
    np.savez(os.path.join(out_dir, "luminance.npz"), **lum)
    cv2.imwrite(os.path.join(out_dir, "strip_plume.png"), np.hstack(plume_crops))
    cv2.imwrite(os.path.join(out_dir, "strip_fire_24f.png"), np.vstack([np.hstack(fire_crops[:12]), np.hstack(fire_crops[12:24])]))
    for name, (a, b, c, d) in regions.items():
        cv2.rectangle(mid, (a, b), (c, d), (0, 255, 255) if name == "fire" else (255, 255, 0), 2)
    cv2.imwrite(os.path.join(out_dir, "regions.png"), mid)
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, ax = plt.subplots(2, 1, figsize=(12, 7))
        t = np.arange(n) / fps
        for name, s in lum.items():
            ax[0].plot(t, s, label=name, lw=0.8)
            trend = np.convolve(s, np.ones(win) / win, mode="same")
            d = (s - trend)[win:-win] * np.hanning(n - 2 * win)
            ax[1].semilogy(freqs, np.abs(np.fft.rfft(d, n)) ** 2 + 1e-6, lw=0.7, label=name)
        ax[0].set_xlabel("s"); ax[0].set_ylabel("mean luminance"); ax[0].legend(fontsize=7)
        ax[1].set_xlim(0.2, 12); ax[1].set_xlabel("Hz"); ax[1].set_ylabel("power (detrended)")
        fig.tight_layout(); fig.savefig(os.path.join(out_dir, "luminance.png"), dpi=90)
    except ImportError:
        pass
    print(json.dumps(res, indent=1))
    return res


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "record"
    if cmd == "record":
        secs = float(sys.argv[2]) if len(sys.argv) > 2 else 25.0
        out = sys.argv[3] if len(sys.argv) > 3 else OUT
        path, fps = record(secs, out)
        analyse(path, out, fps)
    else:
        analyse(sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else OUT)
