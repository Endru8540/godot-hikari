#!/usr/bin/env python3
"""Grass clump map (own work), after the clumping in published breakdowns of open-world grass: the ground is split
into Voronoi cells, the blades of one cell share a height, a lean and a tint and lean toward the cell's middle.
Tileable 256x256: R random A of the cell, G random B, BA vector from the pixel to the cell centre (cell units,
*0.5 + 0.5). usage: gen_grass_clumps.py <out.png> [cells]"""
import sys

import cv2
import numpy as np

S = 256
cells = int(sys.argv[2]) if len(sys.argv) > 2 else 12
rng = np.random.default_rng(5)
cs = S / cells
cent = (np.stack(np.meshgrid(np.arange(cells), np.arange(cells), indexing="xy"), -1) + rng.uniform(0.15, 0.85, (cells, cells, 2))) * cs
ra = rng.uniform(0, 1, (cells, cells))
rb = rng.uniform(0, 1, (cells, cells))
yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) + 0.5
best = np.full((S, S), 1e9, np.float32)
out = np.zeros((S, S, 4), np.float32)
gx, gy = (xx // cs).astype(int), (yy // cs).astype(int)
for dy in (-1, 0, 1):
    for dx in (-1, 0, 1):
        cx, cy = gx + dx, gy + dy
        wx, wy = cx % cells, cy % cells
        c = cent[wy, wx] + np.stack([(cx - wx) * cs, (cy - wy) * cs], -1)
        vx, vy = c[..., 0] - xx, c[..., 1] - yy
        d = vx * vx + vy * vy
        m = d < best
        best[m] = d[m]
        out[m, 0] = ra[wy, wx][m]
        out[m, 1] = rb[wy, wx][m]
        out[m, 2] = (vx / cs)[m]
        out[m, 3] = (vy / cs)[m]
img = np.stack([out[..., 0], out[..., 1], np.clip(out[..., 2] * 0.5 + 0.5, 0, 1), np.clip(out[..., 3] * 0.5 + 0.5, 0, 1)], -1)
cv2.imwrite(sys.argv[1], (img[..., [2, 1, 0, 3]] * 255).astype(np.uint8))
print("ok", sys.argv[1])
