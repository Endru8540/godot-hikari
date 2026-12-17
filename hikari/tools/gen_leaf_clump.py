# Leaf clump card for the anime foliage (foliage.gdshader leaf_texture), 256 x 256 RGBA: a rounded clump of a dozen
# broad leaves pointing outward, clean silhouette with leaf-tip notches (no small-leaf crumbs), nearly flat tone
# (R: per-leaf light, a little lighter toward the leaf tips), A: shape. Usage: python3 gen_leaf_clump.py out.png
import sys
import numpy as np
import cv2

N = 256
SS = 4
S = N * SS
rng = np.random.default_rng(5)
yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / S - 0.5
alpha = np.zeros((S, S), np.float32)
tone = np.zeros((S, S), np.float32)


def leaf(cx, cy, angle, length, width, shade):
    global alpha, tone
    c, s = np.cos(angle), np.sin(angle)
    u = (xx - cx) * c + (yy - cy) * s  # along the leaf (0 at the stem end)
    v = -(xx - cx) * s + (yy - cy) * c
    t = u / length
    # Almond: widest a third of the way along, pointed tip.
    half = width * np.clip(np.sin(np.clip(t, 0.0, 1.0) * np.pi) ** 0.8 * (1.0 - 0.3 * t), 0.0, None)
    inside = (t > 0.0) & (t < 1.0) & (np.abs(v) < half)
    edge = np.clip((half - np.abs(v)) * S / 1.5, 0.0, 1.0) * inside
    mask = edge > alpha
    tone = np.where(mask, shade * (0.85 + 0.15 * np.clip(t, 0.0, 1.0)) - 0.06 * (np.abs(v) / np.maximum(width, 1e-3)), tone)
    alpha = np.maximum(alpha, edge)


# Dense core, inner leaves, then the outer ring over them, pointing outward.
for i in range(12):
    a = rng.uniform(0, 2 * np.pi)
    r0 = rng.uniform(0.0, 0.06)
    leaf(np.cos(a) * r0, np.sin(a) * r0, a, rng.uniform(0.26, 0.32), rng.uniform(0.085, 0.105), rng.uniform(0.7, 0.8))
core = (np.sqrt(xx * xx + yy * yy) < 0.17) & (alpha < 0.5)
alpha = np.where(core, 1.0, alpha)
tone = np.where(core, 0.66, tone)
for i in range(17):
    a = i / 17.0 * 2 * np.pi + rng.uniform(-0.12, 0.12)
    r0 = rng.uniform(0.08, 0.14)
    leaf(np.cos(a) * r0, np.sin(a) * r0, a + rng.uniform(-0.35, 0.35), rng.uniform(0.22, 0.3), rng.uniform(0.075, 0.095), rng.uniform(0.8, 0.92))
alpha *= np.clip((0.5 - np.sqrt(xx * xx + yy * yy)) * 40.0, 0.0, 1.0)
rgba = np.dstack([tone, tone, tone, alpha])
rgba = cv2.resize(rgba, (N, N), interpolation=cv2.INTER_AREA)
# Bleed the colour outward so mipmaps do not darken the edges.
col = rgba[..., 0].copy()
a = rgba[..., 3]
blur_c = cv2.GaussianBlur(col * a, (0, 0), 6)
blur_a = cv2.GaussianBlur(a, (0, 0), 6)
fill = np.where(blur_a > 1e-3, blur_c / np.maximum(blur_a, 1e-3), 0.8)
col = np.where(a > 0.5, col / np.maximum(a, 1e-3), fill)
out = np.dstack([col, col, col, a])
cv2.imwrite(sys.argv[1], cv2.cvtColor((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8), cv2.COLOR_RGBA2BGRA))
