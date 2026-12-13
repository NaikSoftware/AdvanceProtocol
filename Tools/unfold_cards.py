#!/usr/bin/env python3
"""Give the camera-facing foliage cards of the Godot forest/vegetation GLBs a real area.

In the Godot libraries (forest_crown.gdshader, veg_body.gdshaderinc) all four vertices of a card
sit at the tuft centre and TEXCOORD_1 carries the corner offset in glTF units; the vertex shader
spreads them in view space. Unreal's glTF import drops those zero-area triangles, so every crown
and bush came in as bare trunks. This writes copies whose card corners are moved to
centre + (u, v, 0) in glTF space; M_FoliageCard subtracts that offset again in world position
offset and adds the camera-facing one. The Godot repo is read only: copies (and the sibling atlas
PNG the GLB references by uri) go to Tools/out/glb_cards/.

usage: unfold_cards.py <src.glb> [...]   -> prints the written paths
"""
import json
import os
import shutil
import struct
import sys

OUT_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out", "glb_cards")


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
            bin_ = bytearray(chunk)
        off += 8 + ln
    return js, bin_


def write_glb(path, js, bin_):
    jb = json.dumps(js, separators=(",", ":")).encode()
    jb += b" " * (-len(jb) % 4)
    bb = bytes(bin_) + b"\0" * (-len(bin_) % 4)
    total = 12 + 8 + len(jb) + 8 + len(bb)
    with open(path, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, total))
        fh.write(struct.pack("<II", len(jb), 0x4E4F534A) + jb)
        fh.write(struct.pack("<II", len(bb), 0x004E4942) + bb)


def view(js, acc_idx, ncomp):
    acc = js["accessors"][acc_idx]
    assert acc["componentType"] == 5126, "float accessor expected"
    bv = js["bufferViews"][acc["bufferView"]]
    base = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
    stride = bv.get("byteStride", 4 * ncomp)
    return acc, base, stride


def unfold(src):
    js, bin_ = read_glb(src)
    moved = 0
    for mesh in js["meshes"]:
        for prim in mesh["primitives"]:
            attrs = prim["attributes"]
            if "TEXCOORD_1" not in attrs:
                continue
            pacc, pbase, pstride = view(js, attrs["POSITION"], 3)
            uacc, ubase, ustride = view(js, attrs["TEXCOORD_1"], 2)
            lo, hi = [1e30] * 3, [-1e30] * 3
            for i in range(pacc["count"]):
                u, v = struct.unpack_from("<ff", bin_, ubase + i * ustride)
                x, y, z = struct.unpack_from("<fff", bin_, pbase + i * pstride)
                if u * u + v * v > 0.0:
                    x, y = x + u, y + v
                    struct.pack_into("<fff", bin_, pbase + i * pstride, x, y, z)
                    moved += 1
                for k, c in enumerate((x, y, z)):
                    lo[k], hi[k] = min(lo[k], c), max(hi[k], c)
            pacc["min"], pacc["max"] = lo, hi
    os.makedirs(OUT_DIR, exist_ok=True)
    dst = os.path.join(OUT_DIR, os.path.basename(src))
    write_glb(dst, js, bin_)
    for img in js.get("images", []):
        uri = img.get("uri")
        if uri and not uri.startswith("data:"):
            shutil.copy2(os.path.join(os.path.dirname(src), uri), os.path.join(OUT_DIR, uri))
    return dst, moved


if __name__ == "__main__":
    for s in sys.argv[1:]:
        d, n = unfold(s)
        print("%s (%d card vertices moved)" % (d, n))
