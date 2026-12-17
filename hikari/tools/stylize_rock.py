#!/usr/bin/env python3
"""Stylized rock texture from a CC0 photo-scanned rock (ambientCG, CC0 1.0): its real height, AO and normal give the
forms; the tone is repainted the way hand-painted rocks are (big flat planes, light ridges, dark crevices, fine noise
smoothed away), so it reads as anime stone but with true rock structure.

usage: stylize_rock.py <ambientcg_dir> <prefix> <out_dir>   (writes stone_albedo.png / stone_normal.png, 1024)
"""
import glob
import sys

import cv2
import numpy as np

src, prefix, out = sys.argv[1], sys.argv[2], sys.argv[3]


def load(kind, flags=cv2.IMREAD_GRAYSCALE):
    return cv2.imread(glob.glob(f"{src}/*_{kind}.jpg")[0], flags)


disp = load("Displacement").astype(np.float32) / 255.0
ao = load("AmbientOcclusion").astype(np.float32) / 255.0
col = load("Color", cv2.IMREAD_COLOR)
nrm = load("NormalGL", cv2.IMREAD_COLOR).astype(np.float32) / 255.0   # BGR: B=z, G=y, R=x


def wrap(img, fn, pad=48):
    p = cv2.copyMakeBorder(img, pad, pad, pad, pad, cv2.BORDER_WRAP)
    return fn(p)[pad:-pad, pad:-pad]


# luminance of the photo, flattened: edge-preserving smoothing keeps the planes and their edges, drops the grain
lum = cv2.cvtColor(col, cv2.COLOR_BGR2GRAY)
flat = wrap(cv2.cvtColor(lum, cv2.COLOR_GRAY2BGR), lambda p: cv2.edgePreservingFilter(p, flags=cv2.RECURS_FILTER, sigma_s=40, sigma_r=0.25))
flat = cv2.cvtColor(flat, cv2.COLOR_BGR2GRAY).astype(np.float32) / 255.0
# ridges light, crevices dark (from the height: local height above / below its neighbourhood)
d_blur = wrap(disp, lambda p: cv2.GaussianBlur(p, (0, 0), 10))
ridge = np.clip((disp - d_blur) * 6.0, -1, 1)
# light from above-ish baked in lightly from the real normal (painted top light), real cavities from AO
ny = nrm[..., 1] * 2 - 1
tone = 0.5 + (flat - flat.mean()) * 0.55 + ridge * 0.22 + ny * 0.12 - (1 - ao) * 0.45
tone = wrap(tone.astype(np.float32), lambda p: cv2.bilateralFilter(p, 9, 0.08, 6))
# rank remap: planes spread over the whole value range (median 0.5), not a bright sheet with dark veins
flat_r = tone.ravel()
order = flat_r.argsort(kind="stable")
rank = np.empty_like(order)
rank[order] = np.arange(order.size)
tone = (rank / (order.size - 1)).reshape(tone.shape).astype(np.float32)
tone = np.clip(tone * 0.76 + 0.12, 0, 1)
q = tone * 6.0   # soft value groups (hand-painted planes)
tone = (np.floor(q) + np.clip((q - np.floor(q) - 0.5) * 2.5 + 0.5, 0, 1)) / 6.0
a = (tone * 255).astype(np.uint8)
cv2.imwrite(f"{out}/stone_albedo.png", cv2.merge([a, a, a]))
# normal: the real one, softened a little (big forms stay, sand-grain bumps go)
n2 = wrap(nrm, lambda p: cv2.GaussianBlur(p, (0, 0), 1.6))
cv2.imwrite(f"{out}/stone_normal.png", (np.clip(n2, 0, 1) * 255).astype(np.uint8))
print("ok", prefix)
