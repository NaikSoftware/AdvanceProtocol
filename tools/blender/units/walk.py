"""Walk cycle of a soldier figure as four glTF morph targets (docs/art-direction.md, Unit models, Walk cycle).

    python3 -I walk.py <unit> [...]           add walk0..walk3 to the shipped GLBs of the units.json figure entry
    python3 -I walk.py --check <unit> [ref]   rest mesh identical to the GLB at commit <ref> (default: the commit
                                              before walk.py came in, whose GLBs have no keys), and the walk rules
    python3 -I walk.py --selftest <unit>      every walk rule fails on keys broken the way it guards against

The keys are spliced into the GLB that figure.py wrote, never re-exported: the base primitive (positions, normals,
tangents, UVs, COLOR_0, indices), the material and the embedded atlas keep their bytes, and only accessors, buffer
views and BIN bytes are appended. A re-run of figure.py rebakes the atlas, which then differs, so walking files are
not rebuilt to add the keys. figure.py calls add() after its own export, so a rebuilt figure carries them too.

Frame: glTF model space of the figure, Y up, front -Z, X to the figure's right; 1 tile = 1.0, 1.8 m = 0.225. Each
key holds POSITION deltas only (the game blends positions; normals stay the rest normals).

Config: the units.json `figure.walk` block, metres of the 1.8 m figure in the glTF frame:
  hip_m, knee_m  heights of the joints the thigh and the shin turn about
  crotch_m       the thigh turn is full below this and fades out up to waist_m, above which nothing turns; only
  waist_m        mesh pieces below the waist that reach the ground turn (a hand hanging free beside the thigh does not)
  split_x_m      x of the gap between the legs (left leg on the smaller x)
  keep_m         [[x, y, z, r]]: spheres around a hand or a pouch fused to the thigh, which stay with the body
  gait_scale     multiplies the hip angles: a shorter stride for legs whose heel strike would drop the figure more
                 than BOB_M
"""
import json, os, struct, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
M = 0.225 / 1.8  # model units per metre
NAMES = ["walk0", "walk1", "walk2", "walk3"]
# Textbook gait, per leg (hip flexion from vertical, knee flexion, foot pitch from its rest pitch, toe up positive)
# in degrees: key 0 left heel strike (0 %, toe up) with the right heel off (toe down 30, its knee None: bent until
# the toe is down), key 1 left mid-stance, foot flat, with the right leg swinging through, knee bent and foot lifted
# (25 %), key 2 right heel strike (50 %), key 3 the mirror of key 1 (75 %).
GAIT = [  # (left, right)
    ((25, 5, 15), (-10, None, -30)),
    ((5, 10, 0), (20, 60, 0)),
    ((-10, None, -30), (25, 5, 15)),
    ((20, 60, 0), (5, 10, 0)),
]
ANKLE_M = 0.1  # the foot turns about this height
BOB_M = 0.05  # the most a key may shift the whole figure up or down (--check)
KIT_U = 15.0 / 16.0  # atlas u from here on: kit colours (the drone tube), never a leg
JSON_T, BIN_T = 0x4E4F534A, 0x004E4942


def read(path):
    return parse(open(path, "rb").read())


def parse(data):
    off, g, b = 12, None, b""
    while off < len(data):
        clen, ctype = struct.unpack_from("<II", data, off)
        if ctype == JSON_T:
            g = json.loads(data[off + 8:off + 8 + clen])
        elif ctype == BIN_T:
            b = data[off + 8:off + 8 + clen]
        off += 8 + clen
    return g, b


def write(path, g, b):
    js = json.dumps(g, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    b += b"\0" * (-len(b) % 4)
    out = struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(b))
    out += struct.pack("<II", len(js), JSON_T) + js + struct.pack("<II", len(b), BIN_T) + b
    open(path, "wb").write(out)


def view(g, b, i):
    bv = g["bufferViews"][i]
    return b[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]]


def acc(g, b, i):
    a = g["accessors"][i]
    dt = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[a["componentType"]]
    n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    bv = g["bufferViews"][a["bufferView"]]
    assert bv.get("byteStride", 0) in (0, np.dtype(dt).itemsize * n), "interleaved buffer views are not read"
    return np.frombuffer(b, dt, a["count"] * n, bv.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, n)


def strip(g, b):
    """Drop morph targets this script appended (trailing accessors and views), so add() can run again."""
    prim = g["meshes"][0]["primitives"][0]
    tg = prim.pop("targets", None)
    g["meshes"][0].pop("weights", None)
    g["meshes"][0].get("extras", {}).pop("targetNames", None)
    if not g["meshes"][0].get("extras", 1):
        g["meshes"][0].pop("extras")
    if not tg:
        return g, b
    accs = sorted(t["POSITION"] for t in tg)
    views = sorted(g["accessors"][i]["bufferView"] for i in accs)
    assert accs == list(range(len(g["accessors"]) - len(accs), len(g["accessors"]))), "targets are not the last accessors"
    assert views == list(range(len(g["bufferViews"]) - len(views), len(g["bufferViews"]))), "targets are not the last views"
    del g["accessors"][accs[0]:]
    del g["bufferViews"][views[0]:]
    end = max(bv.get("byteOffset", 0) + bv["byteLength"] for bv in g["bufferViews"])
    b = b[:end + (-end % 4)]
    g["buffers"][0]["byteLength"] = len(b)
    return g, b


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def leg_weight(pos, uv, idx, below):
    """1 on the vertices of mesh pieces below `below` (model y) that reach the ground, else 0. Pieces are welded by
    position (the GLB splits vertices at UV seams), so a hand or a rifle hanging beside the thigh but not fused to it,
    and the drone tube (kit atlas strip), stay rigid."""
    key = np.round(pos / 1e-6).astype(np.int64)
    _, weld = np.unique(key, axis=0, return_inverse=True)
    weld = weld.ravel()
    parent = np.arange(weld.max() + 1)

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    keep = (pos[:, 1] < below) & (uv[:, 0] < KIT_U)
    for t in idx.reshape(-1, 3):
        if keep[t].all():
            r = [root(weld[i]) for i in t]
            for q in r[1:]:
                parent[root(q)] = root(r[0])
    roots = np.array([root(i) for i in weld])
    grounded = set(roots[keep & (pos[:, 1] < 0.03 * M)].tolist())
    return (keep & np.isin(roots, list(grounded))).astype(np.float64)


def turn(p, py, pz, a):
    """Rotate (y, z) about (py, pz) by `a` radians in the sagittal plane, positive = forward (towards -Z)."""
    y, z = p[:, 0] - py, p[:, 1] - pz
    return np.stack([py + y * np.cos(a) - z * np.sin(a), pz + z * np.cos(a) + y * np.sin(a)], 1)


def poses(pos, uv, idx, w):
    """Four (N, 3) delta arrays and a report.

    Each leg is turned from its rest pose to the gait's angles, as the crouch and kneel variants turn theirs: the
    thigh about the hip, the shin about the knee, the foot about the ankle. The rest angles are those of the lines
    through the pivots, each the axis of the leg's own slices at the joint's height, and both legs turn about one
    hip pivot (a stance turned to one side puts one hip behind the other, and two pivots would make the two steps
    unequal). At heel strike the trailing knee bends until the trailing toe is as low as the striking heel, so both
    feet are down; every key then stands on its lowest point, the pelvis following the legs, and that vertical shift
    of the whole figure is the bob (BOB_M at most; a set whose stride is too wide for its legs takes gait_scale)."""
    hip, knee, crotch, waist = (w[k] * M for k in ("hip_m", "knee_m", "crotch_m", "waist_m"))
    ankle, shank, scale = ANKLE_M * M, 0.2 * M, w.get("gait_scale", 1.0)
    leg = leg_weight(pos, uv, idx, waist)
    for x, y, z, r in w.get("keep_m", []):  # a hand or a pouch fused to the thigh stays with the body, softly cut off
        leg *= smoothstep(r * M, (r + 0.04) * M, np.linalg.norm(pos - np.array([x, y, z]) * M, axis=1))
    core = leg * smoothstep(waist, crotch, pos[:, 1])                     # thigh turn: full below the crotch
    shin_w = smoothstep(knee + 0.06 * M, knee - 0.06 * M, pos[:, 1])
    foot_w = smoothstep(ankle + 0.03 * M, ankle - 0.03 * M, pos[:, 1])
    right = smoothstep(-0.02 * M, 0.02 * M, pos[:, 0] - w["split_x_m"] * M)  # 0 left leg, 1 right, soft across the gap
    sides = (right < 0.5, right >= 0.5)
    sole = [(leg > 0) & (pos[:, 1] < 0.15 * M) & s for s in sides]

    def axis_z(s, h):
        """z of leg s's axis about height h: the median middle of the z extents of thin slices around h, which a
        few vertices of a bulge or a pouch do not drag along."""
        mids = []
        for y in h + np.arange(-0.06, 0.061, 0.02) * M:
            q = pos[s & (leg > 0) & (np.abs(pos[:, 1] - y) < 0.015 * M), 2]
            if len(q) >= 2:
                mids.append((q.min() + q.max()) / 2)
        return np.median(mids)

    # each leg's axis just above the ankle, at the knee, under the crotch (the thigh bone's top is hidden in the
    # pelvis) and up the shank; the thigh axes carried up to hip height meet on average at the common hip pivot
    thigh_top = crotch - 0.06 * M
    piv = [[axis_z(s, h) for h in (ankle + 0.04 * M, knee, thigh_top, shank)] for s in sides]
    top = np.mean([p[1] + (p[2] - p[1]) * (hip - knee) / (thigh_top - knee) for p in piv])
    for p in piv:
        p[2] = top
    # rest angles from vertical, forward positive: hip to knee, knee to shank
    rest = [(np.arctan2(p[2] - p[1], hip - knee), np.arctan2(p[1] - p[3], knee - shank)) for p in piv]

    def leg_pose(i, th, kn, ft):
        """(y, z) of every vertex with leg i at hip flexion th (times gait_scale), knee flexion kn and foot pitch ft
        (toe up, from the rest pitch), degrees."""
        thigh = np.radians(th) * scale
        a_t = thigh - rest[i][0]
        a_k = (thigh - np.radians(kn) - rest[i][1]) - a_t
        p = pos[:, 1:].copy()
        # the foot to its own pitch: a foot rigid on the shin digs its toe in during the swing
        p = p + (turn(p, ankle, piv[i][0], (np.radians(ft) - a_t - a_k) * core * foot_w) - p)
        p = p + (turn(p, knee, piv[i][1], a_k * core * shin_w) - p)
        return turn(p, hip, piv[i][2], a_t * core)

    deltas, bobs, knees = [], [], []
    for key in GAIT:
        res = [leg_pose(i, th, kn or 0.0, ft) for i, (th, kn, ft) in enumerate(key)]
        for i, (th, kn, ft) in enumerate(key):
            if kn is None:  # the trailing leg at heel strike: its knee bends until its toe is as low as the heel
                heel = res[1 - i][sole[1 - i], 0].min()
                lo, hi = 0.0, 70.0
                for _ in range(14):
                    mid = (lo + hi) / 2
                    lo, hi = (mid, hi) if leg_pose(i, th, mid, ft)[sole[i], 0].min() < heel else (lo, mid)
                knees.append((lo + hi) / 2)
                res[i] = leg_pose(i, th, knees[-1], ft)
        d = np.zeros_like(pos)
        d[:, 1:] = res[0] * (1 - right)[:, None] + res[1] * right[:, None] - pos[:, 1:]
        bobs.append(-(pos[:, 1] + d[:, 1]).min())
        d[:, 1] += bobs[-1]
        deltas.append(d)
    fz = np.array([[np.median((pos + d)[s, 2]) for s in sole] for d in deltas])
    lows = np.array([[(pos + d)[s, 1].min() for s in sole] for d in deltas])
    info = dict(bob_m=(np.array(bobs) / M).round(4).tolist(), feet_low_m=(lows / M).round(4).tolist(),
                trailing_knee_deg=np.round(knees, 1).tolist(), feet_z_m=(fz / M).round(3).tolist(),
                # per gait cycle: the feet's fore-aft gap at both heel strikes (two steps), model units
                stride=round(float(fz[0][1] - fz[0][0] + fz[2][0] - fz[2][1]), 4), leg_verts=int((leg > 0).sum()))
    return [d.astype(np.float32) for d in deltas], info


def add(path, w):
    """Splice walk0..walk3 into the GLB at `path` (replacing earlier ones). Returns the report of poses()."""
    g, b = strip(*read(path))
    prim = g["meshes"][0]["primitives"][0]
    at = prim["attributes"]
    pos, uv, idx = acc(g, b, at["POSITION"]), acc(g, b, at["TEXCOORD_0"]), acc(g, b, prim["indices"]).ravel()
    deltas, info = poses(pos.astype(np.float64), uv, idx, w)
    prim["targets"] = []
    for d in deltas:
        b += b"\0" * (-len(b) % 4)
        g["bufferViews"].append({"buffer": 0, "byteOffset": len(b), "byteLength": d.nbytes, "target": 34962})
        b += d.tobytes()
        g["accessors"].append({"bufferView": len(g["bufferViews"]) - 1, "componentType": 5126, "count": len(d),
                               "type": "VEC3", "min": d.min(0).tolist(), "max": d.max(0).tolist()})
        prim["targets"].append({"POSITION": len(g["accessors"]) - 1})
    g["meshes"][0]["weights"] = [0.0] * len(deltas)
    g["meshes"][0].setdefault("extras", {})["targetNames"] = NAMES
    b += b"\0" * (-len(b) % 4)
    g["buffers"][0]["byteLength"] = len(b)
    write(path, g, b)
    return info


def units(name):
    """(units.json figure block, [GLB paths that walk]) of a figure entry: the plain figure and its tube variants."""
    fig = json.load(open(os.path.join(HERE, "units.json")))[name]["figure"]
    pre = fig.get("prefix", "")
    out = os.path.join("assets", "units", fig.get("out_dir", ""))
    walking = [name] + [u for u, v in fig.get("variants", {}).items() if "tube" in v]
    return fig, [os.path.join(out, (u[len(pre):] if u.startswith(pre) else u) + ".glb") for u in walking]


def pre_walk_ref():
    """The commit before walk.py came in: its GLBs are the rest meshes the walking files must keep."""
    out = subprocess.run(["git", "-C", REPO, "log", "--format=%H", "--diff-filter=A", "--", "tools/blender/units/walk.py"],
                         capture_output=True, check=True, text=True).stdout.split()
    return out[-1] + "^"


def dark_texels(g, b, uv):
    """Per vertex: its atlas texel is the dark, grey tone of the rifle, gloves and pads."""
    import io
    from PIL import Image  # the check only; add() runs in Blender's Python too
    img = np.asarray(Image.open(io.BytesIO(view(g, b, g["images"][0]["bufferView"]))).convert("RGB"), np.float64) / 255
    h, w = img.shape[:2]
    c = img[np.clip((uv[:, 1] * h).astype(int), 0, h - 1), np.clip((uv[:, 0] * w).astype(int), 0, w - 1)]
    return (c.max(1) < 0.3) & ((c.max(1) - c.min(1)) / np.maximum(c.max(1), 1e-4) < 0.35)


def rigid_mask(pos, uv, dark):
    """(vertices that may move only with the bob, (left foot, right foot)), found from the rest mesh alone: above
    the thigh tops, the drone tube (the atlas kit strip), and dark kit (rifle, gloves) above the knee pads that stands
    outside both legs' width at the knee. The feet stand apart across x: they split at the widest gap there."""
    y = pos[:, 1]
    feet = y < 0.15 * M
    xs = np.sort(pos[feet, 0])
    gap = np.argmax(np.diff(xs))
    split = (xs[gap] + xs[gap + 1]) / 2
    knees = np.abs(y - 0.5 * M) < 0.05 * M
    lo_x = pos[knees & (pos[:, 0] < split), 0].min() - 0.02 * M
    hi_x = pos[knees & (pos[:, 0] >= split), 0].max() + 0.02 * M
    rigid = (y > 0.9 * M) | (uv[:, 0] >= KIT_U) | (dark & (y > 0.65 * M) & ((pos[:, 0] < lo_x) | (pos[:, 0] > hi_x)))
    return rigid, (feet & (pos[:, 0] < split), feet & (pos[:, 0] >= split))


def check_keys(pos, uv, dark, deltas):
    """Names of the failed walk rules for four (N, 3) keys over the rest `pos`. Nothing here reads the generator's
    masks or the units.json walk block: the feet, the sides and the parts that must stay rigid are found afresh."""
    fails = []

    def ok(c, name, msg):
        print(("ok   " if c else "FAIL ") + "%s: %s" % (name, msg))
        if not c:
            fails.append(name)

    y = pos[:, 1]
    rigid, sides = rigid_mask(pos, uv, dark)
    ok(len(deltas) == 4 and all(d.shape == pos.shape for d in deltas), "keys", "four keys, one delta per vertex")
    if fails:
        return fails
    for n, d in enumerate(deltas):
        q = pos + d
        low = q[:, 1].min()
        ok(abs(low) <= 0.005 * M, "ground", "%s lowest point %+.4f m" % (NAMES[n], low / M))
        bob = np.median(d[rigid, 1])
        worst = np.abs(d[rigid] - [0.0, bob, 0.0]).max()
        ok(worst < 0.002 * M and abs(bob) <= BOB_M * M, "rigid",
           "%s upper body, hands, rifle, tube: one shift of %+.4f m (BOB_M %.2f), worst off it %.4f m"
           % (NAMES[n], bob / M, BOB_M, worst / M))
        nxt = deltas[(n + 1) % 4]
        step = np.abs(d - nxt).max()
        ok(step > 0.05 * M, "differ", "%s differs from the next key by %.3f m" % (NAMES[n], step / M))
    feet_z = [[np.median((pos + d)[s, 2]) for s in sides] for d in deltas]
    feet_low = [[(pos + d)[s, 1].min() for s in sides] for d in deltas]
    for n, front in ((0, 0), (2, 1)):  # walk0: the left foot ahead (front is -Z), walk2: the right one
        ahead = feet_z[n][1 - front] - feet_z[n][front]
        ok(ahead > 0.25 * M, "alternate", "%s %s foot ahead by %.3f m" % (NAMES[n], "LR"[front], ahead / M))
        up = max(feet_low[n])
        ok(up <= 0.015 * M, "contact", "%s striking heel and trailing toe within %.4f m of the ground" % (NAMES[n], up / M))
    for n, swing in ((1, 1), (3, 0)):  # walk1: the right foot swings through, walk3: the left one
        lift = feet_low[n][swing]
        ok(lift >= 0.03 * M, "swing", "%s %s foot lifted %.3f m" % (NAMES[n], "LR"[swing], lift / M))
    return fails


def check(rel, ref):
    """Rest mesh of REPO/rel byte-identical to git `ref`, four keys aligned to it, and the walk rules."""
    fails = []

    def ok(c, msg):
        print(("ok   " if c else "FAIL ") + rel + ": " + msg)
        if not c:
            fails.append(msg)

    g, b = read(os.path.join(REPO, rel))
    g0, b0 = strip(*parse(subprocess.run(["git", "-C", REPO, "show", "%s:%s" % (ref, rel)],
                                         capture_output=True, check=True).stdout))
    p, p0 = g["meshes"][0]["primitives"][0], g0["meshes"][0]["primitives"][0]
    ok(sorted(p["attributes"]) == sorted(p0["attributes"]), "same attributes %s" % sorted(p["attributes"]))
    for k in p0["attributes"]:
        a, a0 = g["accessors"][p["attributes"][k]], g0["accessors"][p0["attributes"][k]]
        ok(view(g, b, a["bufferView"]) == view(g0, b0, a0["bufferView"]) and a["count"] == a0["count"], "%s identical" % k)
    ok(view(g, b, g["accessors"][p["indices"]]["bufferView"]) == view(g0, b0, g0["accessors"][p0["indices"]]["bufferView"]),
       "indices identical")
    ok(g["materials"] == g0["materials"] and g.get("textures") == g0.get("textures") and g.get("samplers") == g0.get("samplers"),
       "material identical")
    ok(len(g["images"]) == len(g0["images"]) and all(view(g, b, i["bufferView"]) == view(g0, b0, i0["bufferView"])
                                                    for i, i0 in zip(g["images"], g0["images"])), "embedded images identical")
    tg = p.get("targets", [])
    ok(g["meshes"][0].get("extras", {}).get("targetNames") == NAMES and len(tg) == 4,
       "targets %s" % g["meshes"][0].get("extras", {}).get("targetNames"))
    pos = acc(g, b, p["attributes"]["POSITION"]).astype(np.float64)
    uv = acc(g, b, p["attributes"]["TEXCOORD_0"])
    print(rel)
    return fails + check_keys(pos, uv, dark_texels(g, b, uv), [acc(g, b, t["POSITION"]).astype(np.float64) for t in tg])


def selftest(rel):
    """Every walk rule of check_keys() fails on a key set broken the way it guards against."""
    g, b = read(os.path.join(REPO, rel))
    p = g["meshes"][0]["primitives"][0]
    pos = acc(g, b, p["attributes"]["POSITION"]).astype(np.float64)
    uv = acc(g, b, p["attributes"]["TEXCOORD_0"])
    dark = dark_texels(g, b, uv)
    good = [acc(g, b, t["POSITION"]).astype(np.float64) for t in p["targets"]]
    y = pos[:, 1]

    def shifted(mask, v):
        return [d + np.where(mask[:, None], v, 0.0) for d in good]

    rigid, (left_foot, _) = rigid_mask(pos, uv, dark)
    kit = rigid & dark & (y < 0.9 * M)  # hands, rifle: below the band the rigid test already covers by height
    cases = [
        ("the real keys", good, set()),
        ("walk0 four times", [good[0]] * 4, {"differ", "alternate", "swing"}),
        ("keys in reverse order", good[::-1], {"alternate"}),
        ("legs swapped (keys turned by two)", good[2:] + good[:2], {"alternate"}),
        ("pelvis and hand band 0.85-0.95 m pushed 10 cm",
         shifted((y > 0.85 * M) & (y < 0.95 * M), [0.0, 0.0, 0.1 * M]), {"rigid"}),
        ("hands and rifle beside the thighs pushed 5 cm",
         shifted(kit, [0.0, 0.0, 0.05 * M]), {"rigid"} if kit.any() else set()),
        ("whole figure 3 cm up", shifted(np.ones(len(y), bool), [0.0, 0.03 * M, 0.0]), {"ground"}),
        ("whole figure 2 cm down", shifted(np.ones(len(y), bool), [0.0, -0.02 * M, 0.0]), {"ground"}),
        ("left foot 4 cm up at heel strike", [good[0] + np.where(left_foot[:, None], [0.0, 0.04 * M, 0.0], 0.0)] + good[1:],
         {"contact"}),
        ("swing foot on the ground", [good[0], np.zeros_like(pos), good[2], good[3]], {"swing"}),
    ]
    bad = []
    for name, keys, want in cases:
        print("-- %s" % name)
        got = set(check_keys(pos, uv, dark, keys))
        if not (want <= got and (want or not got)):
            bad.append("%s: expected %s, got %s" % (name, sorted(want) or "pass", sorted(got) or "pass"))
    print("\n".join(["SELFTEST FAIL " + m for m in bad] or ["SELFTEST ok: every rule caught its broken input"]))
    return bad


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a:
        sys.exit(__doc__)
    if a[0] in ("--check", "--selftest") and len(a) < 2:
        sys.exit(__doc__)
    if a[0] == "--check":
        ref = a[2] if len(a) > 2 else pre_walk_ref()
        print("rest meshes from", ref)
        sys.exit(1 if [f for rel in units(a[1])[1] for f in check(rel, ref)] else 0)
    if a[0] == "--selftest":
        sys.exit(1 if [f for rel in units(a[1])[1] for f in selftest(rel)] else 0)
    for name in a:
        fig, paths = units(name)
        for rel in paths:
            print(rel, json.dumps(add(os.path.join(REPO, rel), fig["walk"])))
