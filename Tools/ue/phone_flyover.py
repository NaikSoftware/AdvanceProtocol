"""Looping fly-over for the phone build: a Level Sequence that drives River_Phone's PhoneCamera over
the whole board with the game's camera rig, so the phone is judged (and measured) moving, as it
is played, not from one fixed frame. Called from phone_map.py (PHONE_FLY=1, the default).

The rig is the Godot game camera as cameras.json records it: yaw 45 deg (UE -135), and per zoom
the distance to the look-at point and the pitch, eased between zooms 6, 12 and 20:
    zoom  6:  58.5 m, pitch -38.0
    zoom 12: 121.6 m, pitch -45.3
    zoom 20: 205.4 m, pitch -55.0
The look-at path is a closed Catmull-Rom curve through WAYPOINTS (time s, x m, y m, zoom): the
centre bridge, the burning wreck close up, the village, the south-west forest, the west bridge,
the north fields at zoom 20, the east bridge and the east forest edge, back to the start.
Keys every KEY_STEP s on location and rotation; the sequence loops forever.
"""
import math

import unreal

ZOOMS = ((6.0, 5854.0, -38.0), (12.0, 12160.0, -45.29), (20.0, 20542.0, -55.0))
YAW = -135.0
FPS = 30
KEY_STEP = 0.25
WAYPOINTS = [   # t s, look-at x m, y m, zoom
    (0.0, 105.0, 82.0, 12.0),     # centre bridge
    (9.0, 101.0, 104.0, 6.0),     # the wreck, close
    (15.0, 99.0, 96.0, 6.5),
    (24.0, 96.0, 40.0, 12.0),     # village
    (33.0, 40.0, 28.0, 12.0),     # south-west forest
    (42.0, 33.0, 81.0, 10.0),     # west bridge
    (53.0, 35.0, 150.0, 20.0),    # north-west fields, zoomed out
    (63.0, 120.0, 162.0, 20.0),
    (73.0, 168.0, 86.0, 12.0),    # east bridge
    (82.0, 176.0, 28.0, 12.0),    # east forest edge
    (90.0, 140.0, 52.0, 8.0),
    (98.0, 105.0, 82.0, 12.0),    # back to the centre bridge
]
GROUND_Z_CM = 0.0


def log(msg):
    unreal.log("[phone_flyover] " + msg)


def rig(zoom):
    z = max(ZOOMS[0][0], min(ZOOMS[-1][0], zoom))
    for (z0, d0, p0), (z1, d1, p1) in zip(ZOOMS[:-1], ZOOMS[1:]):
        if z <= z1:
            f = (z - z0) / (z1 - z0)
            f = f * f * (3.0 - 2.0 * f)          # pitch eases with zoom
            return d0 + (d1 - d0) * f, p0 + (p1 - p0) * f
    return ZOOMS[-1][1], ZOOMS[-1][2]


def _cr(p0, p1, p2, p3, t):
    t2, t3 = t * t, t * t * t
    return 0.5 * (2 * p1 + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)


def sample(t):
    """Look-at (x cm, y cm) and zoom at time t on the closed loop."""
    w = WAYPOINTS
    period = w[-1][0]
    t = t % period
    pts = w[:-1]                       # the last waypoint is the first one again
    n = len(pts)
    for i in range(n):
        t0 = pts[i][0]
        t1 = pts[i + 1][0] if i + 1 < n else period
        if t0 <= t <= t1:
            f = (t - t0) / (t1 - t0)
            q = [pts[(i + k) % n] for k in (-1, 0, 1, 2)]
            x, y, z = (_cr(q[0][k], q[1][k], q[2][k], q[3][k], f) for k in (1, 2, 3))
            return x * 100.0, y * 100.0, z
    raise RuntimeError("t out of range")


def camera_at(t):
    x, y, zoom = sample(t)
    d, pitch = rig(zoom)
    h = d * math.cos(math.radians(-pitch))
    yaw = math.radians(YAW)
    pos = (x - h * math.cos(yaw), y - h * math.sin(yaw), GROUND_Z_CM + d * math.sin(math.radians(-pitch)))
    return pos, (pitch, YAW, 0.0)


def build(world_cam_actor, sub):
    """Create /Game/Phone/LS_PhoneFly driving world_cam_actor and a looping, auto-playing
    LevelSequenceActor in the open map."""
    period = WAYPOINTS[-1][0]
    steps = int(round(period / KEY_STEP))
    keys = [(k * KEY_STEP,) + camera_at(k * KEY_STEP) for k in range(steps + 1)]
    return _sequence(world_cam_actor, sub, period, keys, "%.0f s fly-over loop" % period)


CAM_HOLD = 10.0


def build_cams(world_cam_actor, sub, cams):
    """PHONE_CAMS=1: instead of the fly-over, hold each comparison camera of cameras.json for
    CAM_HOLD s, in order, looping (phone frames from the same poses as the Godot and desktop ones)."""
    keys = []
    for i, c in enumerate(cams):
        pose = (tuple(c["pos"]), (c["rot"][0], c["rot"][1], c["rot"][2]))
        keys.append((i * CAM_HOLD,) + pose)
        keys.append(((i + 1) * CAM_HOLD - 1.0 / FPS,) + pose)
    period = len(cams) * CAM_HOLD
    log("comparison cameras: " + ", ".join("%d s %s" % (i * CAM_HOLD, c["name"]) for i, c in enumerate(cams)))
    return _sequence(world_cam_actor, sub, period, keys, "%d cameras x %.0f s" % (len(cams), CAM_HOLD))


def _sequence(world_cam_actor, sub, period, keys, what):
    """keys: (t s, (x, y, z) cm, (pitch, yaw, roll) deg)."""
    path, name = "/Game/Phone", "LS_PhoneFly"
    if unreal.EditorAssetLibrary.does_asset_exist(path + "/" + name):
        unreal.EditorAssetLibrary.delete_asset(path + "/" + name)
    seq = unreal.AssetToolsHelpers.get_asset_tools().create_asset(name, path, unreal.LevelSequence,
                                                                   unreal.LevelSequenceFactoryNew())
    nfr = int(round(period * FPS))
    seq.set_display_rate(unreal.FrameRate(FPS, 1))
    seq.set_tick_resolution(unreal.FrameRate(FPS, 1))
    seq.set_playback_start(0)
    seq.set_playback_end(nfr)
    binding = seq.add_possessable(world_cam_actor)
    track = binding.add_track(unreal.MovieScene3DTransformTrack)
    sec = track.add_section()
    sec.set_range(0, nfr)
    ch = sec.get_all_channels()        # loc x y z, rot x(roll) y(pitch) z(yaw), scale x y z
    for t, (px, py, pz), (pitch, yaw, roll) in keys:
        fr = unreal.FrameNumber(int(round(t * FPS)))
        for c, v in zip(ch[:6], (px, py, pz, roll, pitch, yaw)):
            c.add_key(fr, v)
    for c in ch[6:9]:
        c.add_key(unreal.FrameNumber(0), 1.0)
    cut_track = seq.add_track(unreal.MovieSceneCameraCutTrack)
    cut = cut_track.add_section()
    cut.set_range(0, nfr)
    cut.set_camera_binding_id(seq.get_portable_binding_id(seq, binding) if hasattr(seq, "get_portable_binding_id")
                              else seq.get_binding_id(binding))
    unreal.EditorAssetLibrary.save_loaded_asset(seq, False)

    act = sub.spawn_actor_from_class(unreal.LevelSequenceActor, unreal.Vector(0, 0, 0), unreal.Rotator(0, 0, 0))
    act.set_actor_label("PhoneFlyover")
    act.set_sequence(seq)
    ps = act.get_editor_property("playback_settings")
    ps.set_editor_property("auto_play", True)
    lc = ps.get_editor_property("loop_count")
    lc.set_editor_property("value", -1)
    ps.set_editor_property("loop_count", lc)
    act.set_editor_property("playback_settings", ps)
    log("LS_PhoneFly: %s, %d keys, auto-play, looping" % (what, len(keys)))
    return seq
