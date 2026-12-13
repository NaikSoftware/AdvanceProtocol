#!/usr/bin/env python3
"""Stitch the phone ground bake tiles (phone_ground_bake.py) into board textures.

Tiles m<mode>_x<i>_y<j>.png: capture at pitch -90 / yaw 0, so image right = world +Y and image
down = world -X. The stitched image has column = +Y and row = -X over the whole board, so the
phone material samples it at U = (Y - Y0) / SIZE, V = (X1 - X) / SIZE.

Writes Tools/out/phone_ground/T_PhoneGround_{C,N}.png:
  C    base colour, sRGB, full resolution
  N    world normal XY (0.5 + 0.5 n), Z reconstructed in the material, half resolution
"""
import os
import sys

os.environ.setdefault("OPENCV_IO_ENABLE_OPENEXR", "1")
import cv2  # noqa: E402
import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402

Image.MAX_IMAGE_PIXELS = None
HERE = os.path.dirname(os.path.abspath(__file__))
D = os.path.join(os.path.dirname(HERE), "out", "phone_ground")
T = os.path.join(D, "tiles")
TILES = 4


def tile(mode, i, j):
    a = cv2.imread(os.path.join(T, "m%d_x%d_y%d.exr" % (mode, i, j)), cv2.IMREAD_UNCHANGED)
    return a[..., :3][..., ::-1].astype(np.float32)        # BGR -> RGB, linear


def stitch(mode):
    rows = []
    for i in reversed(range(TILES)):          # top row = largest X
        rows.append(np.concatenate([tile(mode, i, j) for j in range(TILES)], axis=1))
    return np.concatenate(rows, axis=0)


def srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1.0 / 2.4) - 0.055)


def u8(a):
    return np.clip(a * 255.0 + 0.5, 0, 255).astype(np.uint8)


def half(a):
    return a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2, a.shape[2]).mean(axis=(1, 3))


def main():
    c = stitch(0)
    Image.fromarray(u8(srgb(c))).save(os.path.join(D, "T_PhoneGround_C.png"))
    n = half(stitch(1))
    n /= np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-4)
    Image.fromarray(u8(n * 0.5 + 0.5)).save(os.path.join(D, "T_PhoneGround_N.png"))
    print("wrote", D, c.shape, "n.z min", n[..., 2].min())


if __name__ == "__main__":
    main()
