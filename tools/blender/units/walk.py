"""Walk cycle of a soldier figure as four glTF morph targets (docs/art-direction.md, Unit models, Walk cycle).

    python3 -I walk.py <unit> [...]          add walk0..walk3 to the shipped GLBs of the units.json figure entry
    python3 -I walk.py --check <unit> [ref]  rest mesh identical to git <ref> (default main), keys present and sane

The keys are spliced into the GLB that figure.py wrote, never re-exported: the base primitive (positions, normals,
tangents, UVs, COLOR_0, indices), the material and the embedded atlas keep their bytes, and only accessors, buffer
views and BIN bytes are appended. A re-run of figure.py rebakes the atlas, which then differs, so walking files are
not rebuilt to add the keys. figure.py calls add() after its own export, so a rebuilt figure carries them too.

Frame: glTF model space of the figure, Y up, front -Z, X to the figure's right; 1 tile = 1.0, 1.8 m = 0.225. Each
key holds POSITION deltas only (the game blends positions; normals stay the rest normals).

Config: the units.json `figure.walk` block {hip_m, knee_m, crotch_m, split_x_m}, metres of the 1.8 m figure:
  hip_m, knee_m  heights of the joints the thigh and the shin turn about
  crotch_m       the thigh turn is full below this and fades out up to hip_m; only mesh pieces below the hip that
                 reach the ground turn (a hand or a rifle hanging beside the thigh does not)
  split_x_m      x of the gap between the legs (left leg on the smaller x)
"""
import json, os, struct, subprocess, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
M = 0.225 / 1.8  # model units per metre
NAMES = ["walk0", "walk1", "walk2", "walk3"]
# Textbook gait, per leg (hip flexion from vertical, knee flexion, foot pitch from its rest pitch, toe up positive)
# in degrees: key 0 left heel strike (0 %, toe up), key 1 left mid-stance, foot flat, with the right leg swinging
# through, knee bent and foot lifted (25 %), key 2 right heel strike (50 %, the left heel off, toe down), key 3
# the mirror of key 1 (75 %).
GAIT = [  # (left, right)
    ((25, 5, 15), (-10, 35, -30)),
    ((5, 10, 0), (20, 60, 0)),
    ((-10, 35, -30), (25, 5, 15)),
    ((20, 60, 0), (5, 10, 0)),
]
ANKLE_M = 0.1  # the foot turns about this height
BOB_M = 0.02  # the most a key lowers the whole figure (heel strike)
KIT_U = 15.0 / 16.0  # atlas u from here on: kit colours (the drone tube), never a leg
JSON_T, BIN_T = 0x4E4F534A, 0x004E4942


def read(path):
    data = open(path, "rb").read()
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

    The angles turn the rest legs, as the crouch and kneel variants do: the thigh about the hip by the gait's hip
    angle less its cycle mean, the shin back about the knee by the knee flexion beyond the heel-strike one (the rest
    stance's soft knees stay), the foot about the ankle to its gait pitch. The rest legs stand apart and unlike, so
    each leg gets two offsets found on the posed mesh: one on the thigh that swings its foot about the middle of the
    rest feet (else one leg strides ahead of the other all cycle long, a limp), and added knee flexion that keeps the
    bob small and even. Every key then stands on its lowest point: the pelvis follows the legs."""
    hip, knee, crotch = w["hip_m"] * M, w["knee_m"] * M, w["crotch_m"] * M
    ankle, lim = ANKLE_M * M, BOB_M * M
    leg = leg_weight(pos, uv, idx, hip + 0.05 * M)
    core = leg * smoothstep(hip, crotch, pos[:, 1])                       # thigh turn: full below the crotch
    shin_w = smoothstep(knee + 0.06 * M, knee - 0.06 * M, pos[:, 1])
    foot_w = smoothstep(ankle + 0.03 * M, ankle - 0.03 * M, pos[:, 1])
    right = smoothstep(-0.02 * M, 0.02 * M, pos[:, 0] - w["split_x_m"] * M)  # 0 left leg, 1 right, soft across the gap
    sides = (right < 0.5, right >= 0.5)
    feet = (leg > 0) & (pos[:, 1] < 0.12 * M)
    rest_z = np.median(pos[feet, 2])
    # pivots: each leg's own axis at the ankle, the knee and the crotch (the thigh bone's top is hidden in the pelvis)
    piv = [[np.median(pos[s & (leg > 0) & (np.abs(pos[:, 1] - h) < 0.04 * M), 2]) for h in (ankle, knee, crotch)]
           for s in sides]
    mean_hip = np.mean([[l[0], r[0]] for l, r in GAIT])
    heel_knee = GAIT[0][0][1]

    def pose(c, k):
        """The keys with c[leg] added to that leg's thigh angle and k[leg] to its knee flexion (radians)."""
        deltas, bobs, drops, fz = [], [], [], []
        for key in GAIT:
            res = []
            for i, (th, kn, ft) in enumerate(key):
                a_t = np.radians(th - mean_hip) + c[i]
                a_k = -(np.radians(kn - heel_knee) + k[i])
                p = pos[:, 1:].copy()
                # the foot back to its own pitch: a foot rigid on the shin digs its toe in during the swing
                p = p + (turn(p, ankle, piv[i][0], (np.radians(ft) - a_t - a_k) * core * foot_w) - p)
                p = p + (turn(p, knee, piv[i][1], a_k * core * shin_w) - p)
                res.append(turn(p, hip, piv[i][2], a_t * core))
            d = np.zeros_like(pos)
            d[:, 1:] = res[0] * (1 - right)[:, None] + res[1] * right[:, None] - pos[:, 1:]
            # the lowest point stands on the ground, but the figure drops at most `lim`: a heel a few centimetres up
            # at heel strike is lost in the shadow, the whole figure dipping is not
            drop = -(pos[:, 1] + d[:, 1]).min()
            d[:, 1] += max(drop, -lim)
            deltas.append(d)
            bobs.append(max(drop, -lim))
            drops.append(drop)
            fz.append([np.median((pos + d)[feet & s, 2]) for s in sides])
        return deltas, np.array(bobs), np.array(drops), np.array(fz)

    def centred(k):
        c = np.zeros(2)
        for _ in range(6):
            c += (pose(c, k)[3].mean(0) - rest_z) / (0.9 * M)  # a thigh turned forward by dc moves its foot by -leg dc
        return c

    def cost(k):
        """A rise past `lim` cannot be clipped (a foot would sink) and weighs most, a drop past it leaves a heel in
        the air, then an even bob and the least added flexion."""
        b = pose(centred(k), k)[2]
        return (10 * np.maximum(b - lim, 0).sum() + np.maximum(-b - lim, 0).sum() + 0.2 * (b.max() - b.min())
                + 0.02 * M * np.abs(k).sum())

    # added knee flexion per leg: a 5 deg grid, then 1.25 deg steps around the best of each leg
    grids = [np.arange(0.0, 45.1, 5.0)] * 2
    for refine in (False, True):
        if refine:
            grids = [np.arange(max(b - 5.0, 0.0), b + 5.1, 1.25) for b in np.degrees(k)]
        k = np.radians(min(([a, b] for a in grids[0] for b in grids[1]), key=lambda k: cost(np.radians(k))))
    c = centred(k)
    deltas, bobs, drops, fz = pose(c, k)
    info = dict(thigh_offset_deg=np.degrees(c).round(1).tolist(), knee_add_deg=np.degrees(k).round(1).tolist(),
                bob_m=(bobs / M).round(4).tolist(), heel_up_m=((bobs - drops) / M).round(4).tolist(),
                feet_z_m=(fz / M).round(3).tolist(), rest_feet_z_m=round(float(rest_z / M), 3),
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


def check(rel, ref):
    """Rest mesh of REPO/rel byte-identical to git `ref`, four keys aligned to it, no foot below the ground, and
    nothing but the legs moving (apart from one vertical shift of the whole figure per key)."""
    fails = []

    def ok(c, msg):
        print(("ok   " if c else "FAIL ") + rel + ": " + msg)
        if not c:
            fails.append(msg)

    g, b = read(os.path.join(REPO, rel))
    raw = subprocess.run(["git", "-C", REPO, "show", "%s:%s" % (ref, rel)], capture_output=True, check=True).stdout
    tmp = os.path.join(os.environ.get("AP_UNIT_SCRATCH", os.path.expanduser("~/.cache/ap-scratch")), "walk_ref.glb")
    os.makedirs(os.path.dirname(tmp), exist_ok=True)
    open(tmp, "wb").write(raw)
    g0, b0 = strip(*read(tmp))
    os.remove(tmp)
    p, p0 = g["meshes"][0]["primitives"][0], g0["meshes"][0]["primitives"][0]
    ok(sorted(p["attributes"]) == sorted(p0["attributes"]), "same attributes %s" % sorted(p["attributes"]))
    for k in p0["attributes"]:
        a, a0 = g["accessors"][p["attributes"][k]], g0["accessors"][p0["attributes"][k]]
        ok(view(g, b, a["bufferView"]) == view(g0, b0, a0["bufferView"]) and a["count"] == a0["count"], "%s identical" % k)
    ok(view(g, b, g["accessors"][p["indices"]]["bufferView"]) == view(g0, b0, g0["accessors"][p0["indices"]]["bufferView"]), "indices identical")
    ok(g["materials"] == g0["materials"] and g.get("textures") == g0.get("textures") and g.get("samplers") == g0.get("samplers"), "material identical")
    ok(len(g["images"]) == len(g0["images"]) and all(view(g, b, i["bufferView"]) == view(g0, b0, i0["bufferView"])
                                                    for i, i0 in zip(g["images"], g0["images"])), "embedded images identical")
    tg = p.get("targets", [])
    ok(g["meshes"][0].get("extras", {}).get("targetNames") == NAMES and len(tg) == 4, "targets %s" % g["meshes"][0].get("extras", {}).get("targetNames"))
    pos = acc(g, b, p["attributes"]["POSITION"]).astype(np.float64)
    uv = acc(g, b, p["attributes"]["TEXCOORD_0"])
    for k, t in enumerate(tg):
        d = acc(g, b, t["POSITION"]).astype(np.float64)
        ok(len(d) == len(pos), "%s has %d deltas for %d vertices" % (NAMES[k], len(d), len(pos)))
        ok((pos + d)[:, 1].min() > -1e-6, "%s lowest point %.5f >= 0" % (NAMES[k], (pos + d)[:, 1].min()))
        rigid = (pos[:, 1] > 1.0 * M) | (uv[:, 0] >= KIT_U)               # above the hip, and the drone tube
        bob = np.median(d[rigid, 1])
        moved = np.abs(d - [0.0, bob, 0.0]).max(1)
        ok(np.abs(bob) <= 0.035 * M and moved[rigid].max() < 1e-6, "%s: upper body and tube rigid (bob %.4f m, worst %.2e)" % (NAMES[k], bob / M, moved[rigid].max()))
        ok(moved.max() > 0.05 * M, "%s: legs move (%.3f m)" % (NAMES[k], moved.max() / M))
    return fails


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[0] == "--check":
        fig, paths = units(a[1])
        sys.exit(1 if [f for rel in paths for f in check(rel, a[2] if len(a) > 2 else "main")] else 0)
    for name in a:
        fig, paths = units(name)
        for rel in paths:
            print(rel, json.dumps(add(os.path.join(REPO, rel), fig["walk"])))
