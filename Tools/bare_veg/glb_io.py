"""Read and write the Godot vegetation/forest library GLBs as plain arrays (no Blender round trip).

Positions are glTF (x, y up, z) in game units (1 = one tile = 8 m). TEXCOORD_1 is the card corner
offset of the camera-facing cards (0 on bark; (1e-4, 0) on fixed cards such as the reeds).
"""
import json
import struct

import numpy as np

_CT = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}
_NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def read_glb(path):
    b = open(path, "rb").read()
    magic, version, _ = struct.unpack("<III", b[:12])
    assert magic == 0x46546C67 and version == 2, path
    off, js, bin_ = 12, None, None
    while off < len(b):
        ln, typ = struct.unpack("<II", b[off:off + 8])
        chunk = b[off + 8:off + 8 + ln]
        if typ == 0x4E4F534A:
            js = json.loads(chunk)
        elif typ == 0x004E4942:
            bin_ = bytes(chunk)
        off += 8 + ln
    return js, bin_


def accessor(js, bin_, idx):
    a = js["accessors"][idx]
    bv = js["bufferViews"][a["bufferView"]]
    dt = np.dtype(_CT[a["componentType"]])
    nc = _NC[a["type"]]
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = bv.get("byteStride", dt.itemsize * nc)
    raw = np.frombuffer(bin_, dtype=np.uint8, count=stride * (a["count"] - 1) + dt.itemsize * nc, offset=base)
    out = np.lib.stride_tricks.as_strided(raw, shape=(a["count"], dt.itemsize * nc), strides=(stride, 1))
    arr = np.ascontiguousarray(out).view(dt).reshape(a["count"], nc)
    if a.get("normalized") and dt == np.uint16:
        arr = arr.astype(np.float32) / 65535.0
    return arr if nc > 1 else arr[:, 0]


def read_prim(js, bin_, prim):
    attrs = {k: accessor(js, bin_, v) for k, v in prim["attributes"].items()}
    attrs["indices"] = accessor(js, bin_, prim["indices"]).astype(np.uint32)
    return attrs


class Writer:
    """Re-pack a GLB: every primitive's arrays go into a fresh buffer (tightly packed)."""

    def __init__(self, js):
        self.js = js
        self.js["accessors"] = []
        self.js["bufferViews"] = []
        self.bin = bytearray()

    def _add(self, arr, ctype, atype, target, normalized=False, minmax=False):
        data = np.ascontiguousarray(arr).tobytes()
        while len(self.bin) % 4:
            self.bin.append(0)
        bv = {"buffer": 0, "byteOffset": len(self.bin), "byteLength": len(data)}
        if target:
            bv["target"] = target
        self.bin.extend(data)
        self.js["bufferViews"].append(bv)
        acc = {"bufferView": len(self.js["bufferViews"]) - 1, "componentType": ctype,
               "count": int(arr.shape[0]), "type": atype}
        if normalized:
            acc["normalized"] = True
        if minmax:
            acc["min"] = [float(v) for v in arr.min(axis=0)]
            acc["max"] = [float(v) for v in arr.max(axis=0)]
        self.js["accessors"].append(acc)
        return len(self.js["accessors"]) - 1

    def prim(self, prim, a):
        attrs = {}
        attrs["POSITION"] = self._add(a["POSITION"].astype(np.float32), 5126, "VEC3", 34962, minmax=True)
        attrs["NORMAL"] = self._add(a["NORMAL"].astype(np.float32), 5126, "VEC3", 34962)
        attrs["TEXCOORD_0"] = self._add(a["TEXCOORD_0"].astype(np.float32), 5126, "VEC2", 34962)
        attrs["TEXCOORD_1"] = self._add(a["TEXCOORD_1"].astype(np.float32), 5126, "VEC2", 34962)
        col = np.clip(np.round(a["COLOR_0"] * 65535.0), 0, 65535).astype(np.uint16)
        attrs["COLOR_0"] = self._add(col, 5123, "VEC4", 34962, normalized=True)
        prim["attributes"] = attrs
        prim["indices"] = self._add(a["indices"].astype(np.uint32), 5125, "SCALAR", 34963)

    def write(self, path):
        self.js["buffers"] = [{"byteLength": len(self.bin)}]
        jb = json.dumps(self.js, separators=(",", ":")).encode()
        jb += b" " * (-len(jb) % 4)
        bb = bytes(self.bin) + b"\0" * (-len(self.bin) % 4)
        total = 12 + 8 + len(jb) + 8 + len(bb)
        with open(path, "wb") as fh:
            fh.write(struct.pack("<III", 0x46546C67, 2, total))
            fh.write(struct.pack("<II", len(jb), 0x4E4F534A) + jb)
            fh.write(struct.pack("<II", len(bb), 0x004E4942) + bb)
