#!/usr/bin/env python3
"""Leaf-spray textures for the foliage inserts (own work, generated; anime open-world tree approach).

Each texture is one twig with a spray of separate leaves (or flowers / needles) and clear gaps between them,
stem at the bottom centre (UV v=1, u=0.5) growing up. The insert mesh folds the card along that stem.

Channels (like the "LSAB" layout described in public breakdowns of anime tree rendering):
  R  leaf detail: per-leaf tone, darker petiole -> lighter tip, one lighter half, midrib and edge lines
  G  per-leaf random value (colour variation between leaves)
  B  twig mask (1 on twigs, they take the bark colour)
  A  alpha

usage: gen_leaf_lsab.py <out_dir>
"""
import math
import random
import sys

import cairocffi as cairo
import cv2
import numpy as np

S = 512


def leaf_path(ctx, kind, L, W):
    """Leaf outline in local space: petiole at the origin, leaf along +x."""
    if kind == "ovate":
        ctx.move_to(0, 0)
        ctx.curve_to(L * 0.22, W * 0.62, L * 0.62, W * 0.58, L, 0)
        ctx.curve_to(L * 0.62, -W * 0.58, L * 0.22, -W * 0.62, 0, 0)
    elif kind == "round":
        ctx.move_to(0, 0)
        ctx.curve_to(L * 0.15, W * 0.72, L * 0.78, W * 0.7, L, 0.04 * W)
        ctx.curve_to(L * 0.78, -W * 0.7, L * 0.15, -W * 0.72, 0, 0)
    elif kind == "ginkgo":
        # short petiole, then a fan with a notch in the middle of the outer edge
        p = L * 0.28
        ctx.move_to(0, 0)
        ctx.line_to(p, W * 0.04)
        ctx.curve_to(p + L * 0.25, W * 0.25, L * 0.85, W * 0.62, L * 0.98, W * 0.42)
        ctx.curve_to(L * 1.04, W * 0.24, L * 1.0, W * 0.08, L * 0.93, 0)
        ctx.curve_to(L * 1.0, -W * 0.08, L * 1.04, -W * 0.24, L * 0.98, -W * 0.42)
        ctx.curve_to(L * 0.85, -W * 0.62, p + L * 0.25, -W * 0.25, p, -W * 0.04)
        ctx.close_path()
    elif kind == "needle":
        ctx.move_to(0, 0)
        ctx.curve_to(L * 0.3, W * 0.5, L * 0.8, W * 0.35, L, 0)
        ctx.curve_to(L * 0.8, -W * 0.35, L * 0.3, -W * 0.5, 0, 0)
    ctx.close_path()


def nrm_rgb(tx, ty, ang):
    """Local surface tilt (x along the leaf, y across) -> normal map colour in image space (green = up)."""
    ix = math.cos(ang) * tx - math.sin(ang) * ty
    iy = math.sin(ang) * tx + math.cos(ang) * ty  # image y runs down
    nz = math.sqrt(max(0.0, 1.0 - ix * ix - iy * iy))
    return (0.5 + 0.5 * ix, 0.5 - 0.5 * iy, 0.5 + 0.5 * nz)


NCTX = None  # normal map context, drawn alongside (same shapes, same order)


def set_rgb(ctx, r, g, b):
    ctx.set_source_rgb(min(max(r, 0), 1), min(max(g, 0), 1), min(max(b, 0), 1))


def draw_leaf(ctx, rng, kind, x, y, ang, L, W):
    base = rng.uniform(0.55, 0.82)
    gval = rng.random()
    ctx.save()
    ctx.translate(x, y)
    ctx.rotate(ang)
    leaf_path(ctx, kind, L, W)
    grad = cairo.LinearGradient(0, 0, L, 0)
    grad.add_color_stop_rgb(0.0, base - 0.2, gval, 0)
    grad.add_color_stop_rgb(1.0, min(base + 0.1, 1), gval, 0)
    ctx.set_source(grad)
    ctx.fill_preserve()
    # one half lighter (the leaf is folded a little along the midrib)
    ctx.save()
    ctx.clip()
    side = 1 if rng.random() < 0.5 else -1
    ctx.rectangle(0, 0 if side > 0 else -W, L * 1.1, W)
    grad2 = cairo.LinearGradient(0, 0, L, 0)
    grad2.add_color_stop_rgba(0.0, min(base - 0.08, 1), gval, 0, 1)
    grad2.add_color_stop_rgba(1.0, min(base + 0.2, 1), gval, 0, 1)
    ctx.set_source(grad2)
    ctx.fill()
    ctx.restore()
    ctx.new_path()
    if NCTX is not None:
        # The leaf folded a little along its midrib (each half tilts toward it), its tip curling down.
        fold = 0.42 if kind != "needle" else 0.3
        for half in (1, -1):
            NCTX.save()
            NCTX.translate(x, y)
            NCTX.rotate(ang)
            leaf_path(NCTX, kind, L, W)
            NCTX.clip()
            NCTX.rectangle(-2, 0 if half > 0 else -W - 2, L + 4, W + 2)
            g = cairo.LinearGradient(0, 0, L, 0)
            g.add_color_stop_rgb(0.0, *nrm_rgb(-0.12, -fold * half, ang))
            g.add_color_stop_rgb(1.0, *nrm_rgb(0.38, -fold * half * 0.7, ang))
            NCTX.set_source(g)
            NCTX.fill()
            NCTX.restore()
    if kind != "needle":
        # midrib
        set_rgb(ctx, base - 0.2, gval, 0)
        ctx.set_line_width(max(1.2, W * 0.05))
        ctx.set_line_cap(cairo.LINE_CAP_ROUND)
        ctx.move_to(L * (0.3 if kind == "ginkgo" else 0.06), 0)
        ctx.line_to(L * (0.8 if kind != "ginkgo" else 0.6), 0)
        ctx.stroke()
        # edge line: overlapping leaves stay separate
        leaf_path(ctx, kind, L, W)
        set_rgb(ctx, base - 0.24, gval, 0)
        ctx.set_line_width(1.6)
        ctx.stroke()
    ctx.restore()


def draw_flower(ctx, rng, x, y, r):
    base = rng.uniform(0.6, 0.85)
    gval = rng.random()
    rot = rng.uniform(0, math.tau)
    for k in range(5):
        a = rot + k * math.tau / 5 + rng.uniform(-0.12, 0.12)
        ctx.save()
        ctx.translate(x, y)
        ctx.rotate(a)
        # petal with a small notch at the end
        L, W = r, r * 0.62
        ctx.move_to(0, 0)
        ctx.curve_to(L * 0.3, W * 0.75, L * 0.95, W * 0.7, L, W * 0.16)
        ctx.line_to(L * 0.86, 0)
        ctx.line_to(L, -W * 0.16)
        ctx.curve_to(L * 0.95, -W * 0.7, L * 0.3, -W * 0.75, 0, 0)
        ctx.close_path()
        if NCTX is not None:
            # petals cupped: their outer parts face in toward the flower's middle
            NCTX.save()
            NCTX.translate(x, y)
            NCTX.rotate(a)
            NCTX.move_to(0, 0)
            NCTX.curve_to(L * 0.3, W * 0.75, L * 0.95, W * 0.7, L, W * 0.16)
            NCTX.line_to(L * 0.86, 0)
            NCTX.line_to(L, -W * 0.16)
            NCTX.curve_to(L * 0.95, -W * 0.7, L * 0.3, -W * 0.75, 0, 0)
            NCTX.close_path()
            gn = cairo.LinearGradient(0, 0, L, 0)
            gn.add_color_stop_rgb(0.0, *nrm_rgb(0.1, 0.0, a))
            gn.add_color_stop_rgb(1.0, *nrm_rgb(-0.5, 0.0, a))
            NCTX.set_source(gn)
            NCTX.fill()
            NCTX.restore()
        grad = cairo.LinearGradient(0, 0, L, 0)
        grad.add_color_stop_rgb(0.0, base - 0.25, gval, 0)
        grad.add_color_stop_rgb(0.6, base, gval, 0)
        grad.add_color_stop_rgb(1.0, min(base + 0.15, 1), gval, 0)
        ctx.set_source(grad)
        ctx.fill_preserve()
        set_rgb(ctx, base - 0.2, gval, 0)
        ctx.set_line_width(1.3)
        ctx.stroke()
        ctx.restore()
    # centre
    set_rgb(ctx, base - 0.35, gval, 0)
    ctx.arc(x, y, r * 0.16, 0, math.tau)
    ctx.fill()


def bezier(p0, p1, p2, t):
    a = (1 - t) ** 2
    b = 2 * (1 - t) * t
    c = t * t
    return (a * p0[0] + b * p1[0] + c * p2[0], a * p0[1] + b * p1[1] + c * p2[1])


def twig(ctx, pts, w0, w1):
    """Twig as a tapering polyline (B = 1 marks it)."""
    n = len(pts) - 1
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    for i in range(n):
        set_rgb(ctx, 0.35, 0.5, 1.0)
        ctx.set_line_width(w0 + (w1 - w0) * i / n)
        ctx.move_to(*pts[i])
        ctx.line_to(*pts[i + 1])
        ctx.stroke()


def spray(kind, seed):
    """Round rosette of leaves on a short twig (fir: an elongated needle spray along the branch)."""
    global NCTX
    rng = random.Random(seed)
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
    ctx = cairo.Context(surf)
    ctx.set_antialias(cairo.ANTIALIAS_BEST)
    nsurf = cairo.ImageSurface(cairo.FORMAT_RGB24, S, S)
    NCTX = cairo.Context(nsurf)
    NCTX.set_antialias(cairo.ANTIALIAS_BEST)
    NCTX.set_source_rgb(0.5, 0.5, 1.0)
    NCTX.paint()
    sizes = {"ovate": (92, 48), "round": (74, 58), "ginkgo": (84, 80), "needle": (84, 17), "blossom": (38, 0)}
    L0, W0 = sizes[kind]
    leaves = []  # (x, y, angle, L, W)
    flowers = []
    twigs = []
    base = (S * 0.5, S * 0.995)
    if kind == "needle":
        top = (S * 0.5 + rng.uniform(-20, 20), S * 0.06)
        mid = (S * 0.5 + rng.uniform(-30, 30), S * 0.5)
        main = [bezier(base, mid, top, i / 16) for i in range(17)]
        twigs.append((main, 7.0, 2.0))
        for i in range(8):
            t = 0.14 + 0.8 * i / 7
            j = int(t * 16)
            p, q = main[j], main[min(j + 1, 16)]
            stem_ang = math.atan2(q[1] - p[1], q[0] - p[0])
            for side in (-1, 1):
                a = stem_ang + side * rng.uniform(0.6, 0.9)
                length = S * (0.4 - 0.26 * t) * rng.uniform(0.85, 1.05)
                end = (p[0] + math.cos(a) * length, p[1] + math.sin(a) * length)
                pts = [bezier(p, ((p[0] + end[0]) / 2, (p[1] + end[1]) / 2 + 8), end, k / 6) for k in range(7)]
                twigs.append((pts, 3.0, 1.0))
                for k in range(1, 7):
                    pa = math.atan2(pts[k][1] - pts[k - 1][1], pts[k][0] - pts[k - 1][0])
                    for s2 in (-1, 1):
                        leaves.append((pts[k][0], pts[k][1], pa + s2 * rng.uniform(0.45, 0.85), L0 * rng.uniform(0.75, 1.0) * (1.15 - k / 10), W0))
        for k in range(2, 17):
            pa = math.atan2(main[k][1] - main[k - 1][1], main[k][0] - main[k - 1][0])
            for s2 in (-1, 1):
                leaves.append((main[k][0], main[k][1], pa + s2 * rng.uniform(0.4, 0.7), L0 * (1.1 - k / 22), W0))
    else:
        c = (S * 0.5 + rng.uniform(-12, 12), S * 0.5)
        R = S * 0.47
        main = [bezier(base, (S * 0.5, S * 0.75), c, i / 8) for i in range(9)]
        twigs.append((main, 7.0, 4.5))
        n = 9 if kind != "blossom" else 8
        for i in range(n):
            # fan over everything but straight down; up = -pi/2
            a = -math.pi / 2 + (-2.6 + 5.2 * (i + rng.uniform(-0.3, 0.3)) / (n - 1))
            reach = R - (L0 * 0.95 if kind != "blossom" else L0 * 1.1)
            length = reach * rng.uniform(0.8, 1.0)
            end = (c[0] + math.cos(a) * length, c[1] + math.sin(a) * length)
            side = 1 if rng.random() < 0.5 else -1
            bend = (c[0] + math.cos(a + side * 0.3) * length * 0.5, c[1] + math.sin(a + side * 0.3) * length * 0.5)
            pts = [bezier(c, bend, end, k / 6) for k in range(7)]
            if kind == "blossom":
                twigs.append((pts, 2.5, 1.0))   # thin dark twigs between the flowers
            if kind == "blossom":
                for k in (2, 4, 6):
                    flowers.append((pts[k][0] + rng.uniform(-9, 9), pts[k][1] + rng.uniform(-9, 9), L0 * rng.uniform(0.85, 1.15)))
                continue
            ea = math.atan2(pts[6][1] - pts[5][1], pts[6][0] - pts[5][0])
            sc = rng.uniform(0.9, 1.1)
            leaves.append((end[0], end[1], ea + rng.uniform(-0.2, 0.2), L0 * sc, W0 * sc))
            for k in (1, 3, 4):
                pa = math.atan2(pts[k + 1][1] - pts[k][1], pts[k + 1][0] - pts[k][0])
                for s2 in (-1, 1):
                    if rng.random() < (0.55 if k == 1 else 0.85):
                        s3 = sc * rng.uniform(0.7, 0.9)
                        leaves.append((pts[k][0], pts[k][1], pa + s2 * rng.uniform(0.55, 0.95), L0 * s3, W0 * s3))
        if kind == "blossom":
            for _ in range(4):
                a = rng.uniform(0, math.tau)
                r = rng.uniform(0, R * 0.35)
                flowers.append((c[0] + math.cos(a) * r, c[1] + math.sin(a) * r, L0 * rng.uniform(0.9, 1.1)))
    # the leaves must stay inside the card (no cut edges)
    def inside(x, y, a, L):
        tx, ty = x + math.cos(a) * L, y + math.sin(a) * L
        m = S * 0.02
        return m < tx < S - m and m < ty < S - m
    leaves = [lf for lf in leaves if inside(*lf[:4])]
    for pts, w0, w1 in twigs:
        twig(ctx, pts, w0, w1)
    rng.shuffle(leaves)
    for x, y, a, L, W in leaves:
        draw_leaf(ctx, rng, kind, x, y, a, L, W)
    rng.shuffle(flowers)
    for x, y, r in flowers:
        draw_flower(ctx, rng, x, y, r)
    surf.flush()
    buf = np.frombuffer(surf.get_data(), np.uint8).reshape(S, S, 4).astype(np.float32)
    a = buf[..., 3:4] / 255.0
    bgr = buf[..., :3] / np.maximum(a, 1e-4)  # unpremultiply
    rgb = bgr[..., ::-1]
    out = np.concatenate([rgb, a * 255.0], axis=-1)
    nsurf.flush()
    nb = np.frombuffer(nsurf.get_data(), np.uint8).reshape(S, S, 4)[..., :3].copy()  # BGR
    NCTX = None
    return np.clip(out, 0, 255).astype(np.uint8), nb


def dilate(img):
    """Fill the colour of transparent pixels from nearby leaves (no dark fringes in the mip chain)."""
    a = img[..., 3].astype(np.float32) / 255.0
    rgb = img[..., :3].astype(np.float32)
    out = rgb.copy()
    filled = a > 0.01
    for k in (5, 15, 45, 135):
        w = cv2.GaussianBlur(a, (0, 0), k / 3.0)
        c = cv2.GaussianBlur(rgb * a[..., None], (0, 0), k / 3.0)
        ok = (w > 1e-3) & ~filled
        out[ok] = c[ok] / w[ok][:, None]
        filled |= ok
    out[~filled] = rgb[a > 0.5].mean(axis=0)
    res = img.copy()
    res[..., :3] = np.clip(np.where((a > 0.01)[..., None], rgb, out), 0, 255).astype(np.uint8)
    return res


KINDS = {
    "leaf_spray_broad.png": ("ovate", 5),
    "leaf_spray_round.png": ("round", 8),
    "leaf_spray_ginkgo.png": ("ginkgo", 3),
    "leaf_spray_blossom.png": ("blossom", 4),
    "leaf_spray_fir.png": ("needle", 6),
}

if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    for name, (kind, seed) in KINDS.items():
        img, nb = spray(kind, seed)
        img = dilate(img)
        cv2.imwrite(f"{out}/{name}", cv2.cvtColor(img, cv2.COLOR_RGBA2BGRA))
        cv2.imwrite(f"{out}/{name[:-4]}_n.png", nb)
        print(name, "coverage", round(float((img[..., 3] > 127).mean()), 3))
