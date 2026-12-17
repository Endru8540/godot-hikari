#!/usr/bin/env python3
"""Stylized layered rock texture (own work), the way stylized materials are built from a height field:
primary shapes (rock strata broken into blocks with bevelled edges), secondary (chips, cracks), tertiary
(fine grain, brush strokes); light edges and dark cavities derived from the height, a painted top-light baked in.

Outputs (tileable, 1024 -> saved at 512):
  stone_albedo.png  grey tone in R (G, B the same), the shaders map it through their own colours
  stone_normal.png  tangent-space normal (x right, y up in the texture)

usage: gen_stylized_rock.py <out_dir> [seed]
"""
import sys

import cv2
import numpy as np

N = 1024


def periodic_noise(rng, n, octaves, base_freq, amp_falloff=0.5):
    """Tileable smooth noise: sum of random-phase sines/cosines with integer frequencies."""
    y, x = np.mgrid[0:n, 0:n].astype(np.float32) / n
    out = np.zeros((n, n), np.float32)
    amp = 1.0
    for o in range(octaves):
        f = base_freq * (2 ** o)
        for _ in range(6):
            kx, ky = rng.integers(-f, f + 1), rng.integers(-f, f + 1)
            if kx == 0 and ky == 0:
                continue
            out += amp * np.sin(2 * np.pi * (kx * x + ky * y) + rng.uniform(0, 2 * np.pi))
        amp *= amp_falloff
    out -= out.min()
    return out / max(out.max(), 1e-6)


def wrap_blur(img, sigma):
    pad = int(sigma * 3) + 1
    p = np.pad(img, pad, mode="wrap")
    return cv2.GaussianBlur(p, (0, 0), sigma)[pad:-pad, pad:-pad]


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    seed = int(sys.argv[2]) if len(sys.argv) > 2 else 7
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)

    # --- primary: strata (horizontal bands, wavy), each band split into blocks by slanted cracks ---------------
    warp = (periodic_noise(rng, N, 2, 1) - 0.5) * 90.0 + (periodic_noise(rng, N, 2, 6) - 0.5) * 22.0
    ys = (yy + warp) % N
    thick = []
    total = 0
    while total < N:
        t = int(rng.integers(50, 230))
        thick.append(t)
        total += t
    thick[-1] -= total - N
    edges = np.cumsum([0] + thick)
    band = np.searchsorted(edges, ys, side="right") - 1
    band = np.clip(band, 0, len(thick) - 1)
    band_top = edges[band].astype(np.float32)
    block_id = np.zeros((N, N), np.int32)
    for b in range(len(thick)):
        m = band == b
        n_cuts = int(rng.integers(1, 3))
        cuts = np.sort(rng.uniform(0, N, n_cuts))
        slope = rng.uniform(-0.3, 0.3, n_cuts)   # joints: near vertical, as in real bedded rock
        local = ys[m] - band_top[m]
        xs = xx[m]
        idx = np.zeros(xs.shape, np.int32)
        for k in range(n_cuts):
            cx = (cuts[k] + slope[k] * local) % N
            # wrap-aware "is right of the cut"
            d = (xs - cx + N / 2) % N - N / 2
            idx += (d > 0).astype(np.int32)
        block_id[m] = (b * 16 + idx % n_cuts)
    # boundaries and distance to them (on the torus: tile 3x3, transform, crop)
    tiled = np.tile(block_id, (3, 3))
    bnd = np.zeros_like(tiled, np.uint8)
    bnd[:-1, :] |= (tiled[:-1, :] != tiled[1:, :])
    bnd[:, :-1] |= (tiled[:, :-1] != tiled[:, 1:])
    dist = cv2.distanceTransform((1 - bnd).astype(np.uint8), cv2.DIST_L2, 5)[N:2 * N, N:2 * N]

    ids, inv = np.unique(block_id, return_inverse=True)
    inv = inv.reshape(N, N)
    r_block = rng.uniform(0, 1, len(ids)).astype(np.float32)[inv]
    tilt_x = rng.uniform(-1, 1, len(ids)).astype(np.float32)[inv]
    tilt_y = rng.uniform(-1, 1, len(ids)).astype(np.float32)[inv]

    # bevel: rounded chamfer near the block edges, a slab that bulges a little, tilted at random
    bw = (12.0 + 34.0 * rng.uniform(0, 1, len(ids)).astype(np.float32))[inv]
    bevel = np.clip(dist / bw, 0, 1) ** 0.55
    height = bevel * (0.75 + 0.25 * r_block)
    height += (tilt_x * 0.5 + tilt_y * 0.5) * 0.04 * bevel  # per-block offset (a ramp would seam)
    # --- secondary: chips at the block edges, a few hairline cracks ----------------------------------------
    chip_n = periodic_noise(rng, N, 3, 4)
    chips = np.clip((chip_n - 0.62) * 6, 0, 1) * (1 - np.clip(dist / 40.0, 0, 1))
    height -= chips * 0.35
    crack_n = periodic_noise(rng, N, 3, 3)
    cracks = np.exp(-((crack_n - 0.5) / 0.012) ** 2) * (periodic_noise(rng, N, 1, 2) > 0.55)
    height -= cracks * 0.0  # (hairline cracks read as worms at this scale: left out)
    # --- tertiary: grain ----------------------------------------------------------------------------------
    grain = periodic_noise(rng, N, 3, 16)
    height += (grain - 0.5) * 0.04
    height = wrap_blur(height.astype(np.float32), 2.2)

    # normals from the height (wrap)
    hx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5
    hy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5
    k = 75.0
    nx, ny, nz = -hx * k, hy * k, np.ones_like(height)  # texture y up
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    nx, ny, nz = nx / ln, ny / ln, nz / ln

    # --- tone: painted top light, light edges, dark cavities, gradient-mapped, posterized softly -------------
    L = np.array([0.25, 0.75, 0.62], np.float32)
    L /= np.linalg.norm(L)
    shade = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1)
    cavity = np.clip((wrap_blur(height, 6.0) - height) * 8.0, 0, 1)
    edge_hi = np.clip((height - wrap_blur(height, 3.0)) * 14.0, 0, 1) * (ny > 0.05)
    # The real light comes from the normal map: only a hint of it is painted in (no fight with the sun)
    tone = 0.52 + (shade - 0.75) * 0.25 + (r_block - 0.5) * 0.22 + edge_hi * 0.1 - cavity * 0.28
    # weathering: large soft stains and lichen speckles
    stains = periodic_noise(rng, N, 3, 2)
    tone += (stains - 0.5) * 0.18
    lichen = periodic_noise(rng, N, 2, 24)
    tone += np.clip((lichen - 0.72) * 4.0, 0, 1) * 0.1
    # vertical value shift inside each band: top of a stratum lighter (catches the sky)
    in_band = ((ys - band_top) / np.array(thick, np.float32)[band])
    tone += (0.5 - in_band) * 0.06
    # brush strokes: noise stretched along x (horizontal dabs following the strata)
    strokes = np.tile(periodic_noise(rng, N // 4, 3, 6), (4, 4))
    strokes = wrap_blur(cv2.resize(strokes, (N, N)), 1.0)
    strokes = cv2.GaussianBlur(np.pad(strokes, 32, mode="wrap"), (61, 1), 0)[32:-32, 32:-32]
    tone += (strokes - 0.5) * 0.08
    # soft posterization: 6 bands with smooth steps (hand-painted value groups)
    q = tone * 5.0
    tone = (np.floor(q) + np.clip((q - np.floor(q) - 0.5) * 2.0 + 0.5, 0, 1)) / 5.0
    tone = np.clip(tone, 0.05, 1.0)

    alb = (tone * 255).astype(np.uint8)
    alb = cv2.merge([alb, alb, alb, np.full_like(alb, 255)])
    nrm = np.stack([(nz * 0.5 + 0.5), (ny * 0.5 + 0.5), (nx * 0.5 + 0.5)], -1)  # BGR order for cv2
    nrm = (np.clip(nrm, 0, 1) * 255).astype(np.uint8)
    alb = cv2.resize(alb, (512, 512), interpolation=cv2.INTER_AREA)
    nrm = cv2.resize(nrm, (512, 512), interpolation=cv2.INTER_AREA)
    cv2.imwrite(f"{out_dir}/stone_albedo.png", alb)
    cv2.imwrite(f"{out_dir}/stone_normal.png", nrm)
    print("done", out_dir)


if __name__ == "__main__":
    main()
