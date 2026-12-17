# Clean leaf-clump atlas in the stylized_trees pack layout (2 x 2 cells, 1024 x 1024 RGBA): R tone, G per-leaf
# variation, B depth (1 at the clump centre), A shape. Big broad leaves, clean silhouette, no twigs or small-leaf
# crumbs, so crowns read as painted masses (anime open-world trees). Usage: python3 gen_leaf_atlas.py out.png [seed]
import sys
import numpy as np
import cv2

CELL = 512
SS = 2
S = CELL * SS
seed = int(sys.argv[2]) if len(sys.argv) > 2 else 3
yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / S - 0.5


def clump(rng):
    alpha = np.zeros((S, S), np.float32)
    tone = np.zeros((S, S), np.float32)
    var = np.zeros((S, S), np.float32)

    def leaf(cx, cy, angle, length, width, shade):
        nonlocal alpha, tone, var
        c, s = np.cos(angle), np.sin(angle)
        u = (xx - cx) * c + (yy - cy) * s
        v = -(xx - cx) * s + (yy - cy) * c
        t = u / length
        half = width * np.clip(np.sin(np.clip(t, 0.0, 1.0) * np.pi) ** 0.8 * (1.0 - 0.3 * t), 0.0, None)
        inside = (t > 0.0) & (t < 1.0) & (np.abs(v) < half)
        edge = np.clip((half - np.abs(v)) * S / 1.5, 0.0, 1.0) * inside
        m = edge > alpha
        tone = np.where(m, shade * (0.85 + 0.15 * np.clip(t, 0.0, 1.0)) - 0.06 * np.abs(v) / max(width, 1e-3), tone)
        var = np.where(m, rng.uniform(0.0, 1.0), var)
        alpha = np.maximum(alpha, edge)

    for i in range(12):
        a = rng.uniform(0, 2 * np.pi)
        r0 = rng.uniform(0.0, 0.06)
        leaf(np.cos(a) * r0, np.sin(a) * r0, a, rng.uniform(0.25, 0.31), rng.uniform(0.085, 0.105), rng.uniform(0.7, 0.8))
    core = (np.sqrt(xx * xx + yy * yy) < 0.16) & (alpha < 0.5)
    alpha = np.where(core, 1.0, alpha)
    tone = np.where(core, 0.66, tone)
    n = 17
    for i in range(n):
        a = i / n * 2 * np.pi + rng.uniform(-0.12, 0.12)
        r0 = rng.uniform(0.08, 0.14)
        leaf(np.cos(a) * r0, np.sin(a) * r0, a + rng.uniform(-0.35, 0.35), rng.uniform(0.22, 0.3), rng.uniform(0.075, 0.095), rng.uniform(0.8, 0.92))
    alpha *= np.clip((0.49 - np.sqrt(xx * xx + yy * yy)) * 60.0, 0.0, 1.0)
    depth = np.clip(1.0 - np.sqrt(xx * xx + yy * yy) / 0.45, 0.0, 1.0) ** 1.5
    rgba = np.dstack([tone, var, depth, alpha])
    return cv2.resize(rgba, (CELL, CELL), interpolation=cv2.INTER_AREA)


rng = np.random.default_rng(seed)
atlas = np.zeros((CELL * 2, CELL * 2, 4), np.float32)
for i in range(4):
    cx, cy = i % 2, i // 2
    atlas[cy * CELL:(cy + 1) * CELL, cx * CELL:(cx + 1) * CELL] = clump(rng)
# Bleed colour channels outward under transparent pixels (clean mipmaps).
a = atlas[..., 3]
for ch in range(3):
    c = atlas[..., ch]
    bc = cv2.GaussianBlur(c * a, (0, 0), 8)
    ba = cv2.GaussianBlur(a, (0, 0), 8)
    atlas[..., ch] = np.where(a > 0.5, c, np.where(ba > 1e-3, bc / np.maximum(ba, 1e-3), c))
cv2.imwrite(sys.argv[1], cv2.cvtColor((np.clip(atlas, 0, 1) * 255 + 0.5).astype(np.uint8), cv2.COLOR_RGBA2BGRA))
