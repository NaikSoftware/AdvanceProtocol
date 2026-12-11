#!/usr/bin/env python3
"""Порівняння двох кадрів (напр. повний шейдер землі проти запеченого, tools/ground_shot.gd).

Виклик: tools/frame_diff.py <a.png> <b.png> [<out_prefix>] [--mask-bottom N]
Друкує: mean — середня абсолютна різниця на канал (0..255), p99 і max — по пікселю (найбільша
з трьох каналів), worst — блок 96x96 з найбільшою середньою різницею. З out_prefix пише
<out_prefix>_heat.png (різниця ×8) і <out_prefix>_worst.png (a | b | різниця×8, ×2 масштаб).
"""
import sys

import numpy as np
from PIL import Image

BLOCK = 96


def main() -> None:
	args = [a for a in sys.argv[1:] if not a.startswith("--")]
	a = np.asarray(Image.open(args[0]).convert("RGB"), dtype=np.int16)
	b = np.asarray(Image.open(args[1]).convert("RGB"), dtype=np.int16)
	d = np.abs(a - b)
	px = d.max(axis=2)
	h, w = px.shape
	best = (-1.0, 0, 0)
	for y in range(0, h - BLOCK + 1, BLOCK // 2):
		for x in range(0, w - BLOCK + 1, BLOCK // 2):
			m = float(d[y:y + BLOCK, x:x + BLOCK].mean())
			if m > best[0]:
				best = (m, x, y)
	print("mean=%.3f p99=%d max=%d over8=%.2f%% worst_block=%.2f@(%d,%d)" % (
		d.mean(), int(np.percentile(px, 99)), int(px.max()), 100.0 * float((px > 8).mean()), best[0], best[1], best[2]))
	if len(args) > 2:
		pre = args[2]
		Image.fromarray(np.clip(px * 8, 0, 255).astype(np.uint8)).save(pre + "_heat.png")
		_, x, y = best
		crop = [a[y:y + BLOCK, x:x + BLOCK], b[y:y + BLOCK, x:x + BLOCK], np.clip(d[y:y + BLOCK, x:x + BLOCK] * 8, 0, 255)]
		tile = np.concatenate(crop, axis=1).astype(np.uint8)
		Image.fromarray(tile).resize((tile.shape[1] * 2, tile.shape[0] * 2), Image.NEAREST).save(pre + "_worst.png")


if __name__ == "__main__":
	main()
