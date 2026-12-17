#!/usr/bin/env python3
"""Stylized path earth from a CC0 photo-scanned ground (ambientCG, CC0 1.0): the real height/normal/AO give the
structure, the colour is repainted (edge-preserving smoothing, a few warm value groups mapped to an anime path
palette), so it reads painted but not procedural. Writes dirt_albedo.png (512) and the earth normal into the RG of
ground_normal.png (BA, the sand normal, kept).

usage: stylize_ground.py <ambientcg_dir> <nature_dir>
"""
import glob
import sys

import cv2
import numpy as np

src, out = sys.argv[1], sys.argv[2]
ld = lambda k, f=cv2.IMREAD_GRAYSCALE: cv2.imread(glob.glob(f"{src}/*_{k}.jpg")[0], f)


def wrap(img, fn, pad=48):
    p = cv2.copyMakeBorder(img, pad, pad, pad, pad, cv2.BORDER_WRAP)
    return fn(p)[pad:-pad, pad:-pad]


col = ld("Color", cv2.IMREAD_COLOR)
ao = ld("AmbientOcclusion").astype(np.float32) / 255
disp = ld("Displacement").astype(np.float32) / 255
nrm = ld("NormalGL", cv2.IMREAD_COLOR).astype(np.float32) / 255
flat = wrap(col, lambda p: cv2.edgePreservingFilter(p, flags=cv2.RECURS_FILTER, sigma_s=80, sigma_r=0.45))
lum = cv2.cvtColor(flat, cv2.COLOR_BGR2GRAY).astype(np.float32) / 255
d_blur = wrap(disp, lambda p: cv2.GaussianBlur(p, (0, 0), 8))
big = wrap(lum, lambda p: cv2.GaussianBlur(p, (0, 0), 14))
t = 0.5 + (big - big.mean()) * 1.6 + (lum - big) * 0.35 + (disp - d_blur) * 0.5 - (1 - ao) * 0.25
t = wrap(t.astype(np.float32), lambda p: cv2.bilateralFilter(p, 15, 0.12, 9))
q = t * 4.0
t = (np.floor(q) + np.clip((q - np.floor(q) - 0.5) * 1.6 + 0.5, 0, 1)) / 4.0
t = np.clip((t - np.percentile(t, 2)) / (np.percentile(t, 98) - np.percentile(t, 2)), 0, 1)
# palette (sRGB): shaded earth -> packed earth -> light dust, warm like the hand-painted paths
dark = np.array([112, 88, 66], np.float32)
mid = np.array([170, 140, 104], np.float32)
light = np.array([214, 190, 150], np.float32)
t3 = t[..., None]
rgb = np.where(t3 < 0.5, dark + (mid - dark) * (t3 * 2), mid + (light - mid) * (t3 * 2 - 1))
img = cv2.resize(rgb[..., ::-1].astype(np.uint8), (512, 512), interpolation=cv2.INTER_AREA)
cv2.imwrite(f"{out}/dirt_albedo.png", img)
gn = cv2.imread(f"{out}/ground_normal.png", cv2.IMREAD_UNCHANGED)   # BGRA: R,G earth / B,A sand
n2 = wrap(nrm, lambda p: cv2.GaussianBlur(p, (0, 0), 2.5))
n2 = cv2.resize(n2, (gn.shape[1], gn.shape[0]), interpolation=cv2.INTER_AREA)
gn[..., 2] = (n2[..., 2] * 255).astype(np.uint8)   # R = x
gn[..., 1] = (n2[..., 1] * 255).astype(np.uint8)   # G = y
cv2.imwrite(f"{out}/ground_normal.png", gn)
print("ok")
