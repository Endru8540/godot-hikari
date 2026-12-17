#!/usr/bin/env python3
"""Hand-painted anime ground textures for the Hikari bench world (all seamless, 512x512):

  dirt_albedo.png   warm earth of paths and forest floors: soft painted tone patches, brush dabs, a scatter of
                    small stones drawn the anime way (flat body, light top, dark lower rim, soft cast shadow)
  ground_normal.png RG: earth normal (stones, patches); BA: flat (sand slot)
  stone_albedo.png  grey value of cliff rock: big flat facets with soft gradients, thin dark cracks along their
                    borders and a light bevel on their upper edges (the shader tints it)
  stone_normal.png  facet tilts and bevels
  grass_strokes.png grey brush strokes laid over the grass colour (mean about 0.45)

Usage: gen_anime_ground.py <output dir> [preview.png]
"""
import math
import sys

import cairocffi as cairo
import cv2
import numpy as np

N = 512
rng = np.random.default_rng(7)


def periodic_noise(scale_px, seed, octaves=1):
    """Smooth tileable noise in 0..1: white noise filtered in frequency space (periodic by construction)."""
    r = np.random.default_rng(seed)
    total = np.zeros((N, N))
    amp = 1.0
    norm = 0.0
    fy = np.fft.fftfreq(N)[:, None]
    fx = np.fft.fftfreq(N)[None, :]
    f = np.sqrt(fx * fx + fy * fy)
    for o in range(octaves):
        s = scale_px / (2 ** o)
        spec = np.fft.fft2(r.standard_normal((N, N))) * np.exp(-(f * s) ** 2 * 2.0)
        n = np.real(np.fft.ifft2(spec))
        n = (n - n.mean()) / (n.std() + 1e-9)
        total += n * amp
        norm += amp
        amp *= 0.5
    total /= norm
    return np.clip(total * 0.22 + 0.5, 0.0, 1.0)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def surface_rgba():
    return cairo.ImageSurface(cairo.FORMAT_ARGB32, N, N)


def surface_to_rgba(surface):
    buf = np.frombuffer(surface.get_data(), dtype=np.uint8).reshape(N, N, 4).astype(np.float32) / 255.0
    bgra = buf.copy()
    a = bgra[..., 3:4]
    rgb = np.where(a > 1e-4, bgra[..., [2, 1, 0]] / np.maximum(a, 1e-4), 0.0)  # Un-premultiply.
    return rgb, a[..., 0]


def wrapped(draw, x, y, margin):
    """Calls draw(x, y) for every tile copy that can reach the image, so shapes wrap around the edges."""
    for dx in (-N, 0, N):
        for dy in (-N, 0, N):
            if -margin < x + dx < N + margin and -margin < y + dy < N + margin:
                draw(x + dx, y + dy)


def over(base, rgb, a):
    return base * (1 - a[..., None]) + rgb * a[..., None]


def normal_map(height, strength):
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * 0.5 * strength
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * 0.5 * strength
    nz = np.ones_like(gx)
    l = np.sqrt(gx * gx + gy * gy + nz * nz)
    return np.stack([-gx / l, -gy / l, nz / l], -1)


def srgb(c):
    return np.array(c, dtype=np.float32) / 255.0


# --- Earth -----------------------------------------------------------------------------------------------------

def make_dirt():
    light, mid, dark = srgb((196, 172, 136)), srgb((180, 154, 118)), srgb((160, 132, 100))
    big = periodic_noise(110, 11, 2)
    small = periodic_noise(14, 12, 2)
    # Painted tones: soft-edged bands rather than a smooth photographic gradient.
    t = big + (small - 0.5) * 0.25
    a1 = smoothstep(0.40, 0.46, t)
    a2 = smoothstep(0.58, 0.63, t)
    col = dark[None, None] * (1 - a1[..., None]) + mid[None, None] * a1[..., None]
    col = col * (1 - a2[..., None]) + light[None, None] * a2[..., None]
    height = a1 * 0.25 + a2 * 0.2

    # Brush dabs: short soft strokes slightly lighter or darker, mostly along one direction.
    s = surface_rgba()
    ctx = cairo.Context(s)
    for i in range(900):
        x, y = rng.uniform(0, N, 2)
        ang = rng.normal(0.25, 0.35)
        ln = rng.uniform(6, 18)
        w = rng.uniform(1.5, 3.5)
        tone = rng.choice([0.88, 0.94, 1.07, 1.12])
        c = np.clip(mid * tone, 0, 1)

        def dab(px, py, ang=ang, ln=ln, w=w, c=c):
            ctx.save()
            ctx.translate(px, py)
            ctx.rotate(ang)
            ctx.scale(ln, w)
            ctx.arc(0, 0, 1, 0, 2 * math.pi)
            ctx.restore()
            ctx.set_source_rgba(c[0], c[1], c[2], 0.22)
            ctx.fill()
        wrapped(dab, x, y, 24)
    rgb, a = surface_to_rgba(s)
    col = over(col, rgb, a)

    # Stones: shadow, body, lower rim, top light.
    stones = []
    for i in range(30):   # few, small and flat: big shiny pebbles read as bubbles
        r = rng.uniform(2.5, 6.0) if i < 18 else rng.uniform(1.2, 2.4)
        stones.append((rng.uniform(0, N), rng.uniform(0, N), r, rng.uniform(0, math.pi), rng.uniform(0.6, 0.95), rng.uniform(0.85, 1.1)))
    layers = []
    for layer in range(4):
        s = surface_rgba()
        ctx = cairo.Context(s)
        for (x, y, r, ang, squash, tone) in stones:
            def stone(px, py, r=r, ang=ang, squash=squash, tone=tone):
                ctx.save()
                if layer == 0:  # Soft cast shadow, down-right.
                    ctx.translate(px + r * 0.35, py + r * 0.45)
                    ctx.rotate(ang)
                    ctx.scale(r * 1.15, r * squash * 1.15)
                    ctx.arc(0, 0, 1, 0, 2 * math.pi)
                    ctx.restore()
                    ctx.set_source_rgba(0.35, 0.25, 0.18, 0.18)
                    ctx.fill()
                    return
                ctx.translate(px, py)
                ctx.rotate(ang)
                ctx.scale(r, r * squash)
                if layer == 1:  # Lower rim (whole body in the dark tone).
                    ctx.arc(0, 0, 1, 0, 2 * math.pi)
                    ctx.restore()
                    ctx.set_source_rgba(0.5 * tone, 0.44 * tone, 0.37 * tone, 1.0)
                elif layer == 2:  # Body, shifted up: the dark shows as a rim below.
                    ctx.arc(0, -0.16, 0.86, 0, 2 * math.pi)
                    ctx.restore()
                    ctx.set_source_rgba(0.6 * tone, 0.53 * tone, 0.44 * tone, 1.0)
                else:  # Top light.
                    ctx.arc(-0.18, -0.38, 0.45, 0, 2 * math.pi)
                    ctx.restore()
                    ctx.set_source_rgba(0.72 * tone, 0.66 * tone, 0.56 * tone, 0.3)
                ctx.fill()
            wrapped(stone, x, y, 30)
        layers.append(surface_to_rgba(s))
    hs = surface_rgba()
    ctx = cairo.Context(hs)
    for (x, y, r, ang, squash, tone) in stones:
        def bump(px, py, r=r, ang=ang, squash=squash):
            g = cairo.RadialGradient(px, py, 0, px, py, r)
            g.add_color_stop_rgba(0, 1, 1, 1, 1)
            g.add_color_stop_rgba(1, 1, 1, 1, 0)
            ctx.save()
            ctx.translate(px, py)
            ctx.rotate(ang)
            ctx.scale(1.0, squash)
            ctx.translate(-px, -py)
            ctx.set_source(g)
            ctx.arc(px, py, r, 0, 2 * math.pi)
            ctx.restore()
            ctx.fill()
        wrapped(bump, x, y, 30)
    for rgb, a in layers:
        col = over(col, rgb, a)
    _, bump_a = surface_to_rgba(hs)
    height = height + bump_a * 3.0
    return col, height


# --- Rock ------------------------------------------------------------------------------------------------------

def make_stone():
    pts = rng.uniform(0, N, (10, 2))
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    d1 = np.full((N, N), 1e9, np.float32)
    d2 = np.full((N, N), 1e9, np.float32)
    idx = np.zeros((N, N), np.int32)
    for i, (px, py) in enumerate(pts):
        dx = np.abs(xx - px)
        dx = np.minimum(dx, N - dx)
        dy = np.abs(yy - py)
        dy = np.minimum(dy, N - dy)
        # Stretched horizontally: rock reads as layered strata.
        d = np.sqrt((dx * 0.5) ** 2 + (dy * 1.45) ** 2)
        closer = d < d1
        d2 = np.where(closer, d1, np.minimum(d2, d))
        idx = np.where(closer, i, idx)
        d1 = np.where(closer, d, d1)
    edge = d2 - d1
    base = rng.uniform(0.5, 0.78, len(pts))[idx]
    # Each facet is a tilted plane: a gradient across it (lighter towards the top), and a matching normal.
    tilt = rng.normal(0, 1, (len(pts), 2)) * 0.35
    tilt[:, 1] -= 0.55
    gx = tilt[idx, 0]
    gy = tilt[idx, 1]
    cx = pts[idx, 0]
    cy = pts[idx, 1]
    rx = (xx - cx + N / 2) % N - N / 2
    ry = (yy - cy + N / 2) % N - N / 2
    value = base - (rx * gx + ry * gy) / N * 0.55
    soft = periodic_noise(40, 21, 3)
    value += (soft - 0.5) * 0.12
    # Bevel: a light band just inside the upper border of each facet, a dark crack on the border itself.
    upper = np.clip(-gy, 0, 1)
    value += smoothstep(9.0, 2.0, edge) * smoothstep(0.0, 2.0, edge) * 0.10 * (0.4 + upper)
    crack = 1.0 - smoothstep(0.4, 1.8, edge)
    value = value * (1 - crack * 0.45)
    # A few finer painted cracks inside facets.
    s = surface_rgba()
    ctx = cairo.Context(s)
    for i in range(14):
        x, y = rng.uniform(0, N, 2)
        ang = rng.normal(0.0, 0.6)
        segs = rng.integers(3, 7)
        path = [(x, y)]
        for k in range(segs):
            ang += rng.normal(0, 0.5)
            ln = rng.uniform(6, 16)
            x, y = x + math.cos(ang) * ln, y + math.sin(ang) * ln
            path.append((x, y))

        def crack_line(px, py, path=path):
            ox, oy = px - path[0][0], py - path[0][1]
            ctx.move_to(path[0][0] + ox, path[0][1] + oy)
            for (qx, qy) in path[1:]:
                ctx.line_to(qx + ox, qy + oy)
            ctx.set_line_width(1.3)
            ctx.set_line_cap(cairo.LINE_CAP_ROUND)
            ctx.set_source_rgba(0, 0, 0, 0.55)
            ctx.stroke()
        wrapped(crack_line, path[0][0], path[0][1], 90)
    _, ca = surface_to_rgba(s)
    value = value * (1 - ca * 0.4)
    value = np.clip(value, 0.0, 1.0)
    height = -(rx * gx + ry * gy) / N * 40.0 - crack * 2.0 - ca * 1.0
    return value, height


# --- Grass strokes ---------------------------------------------------------------------------------------------

def make_strokes():
    """Trodden grass, as the painted ground under the grass blades: blades lying in tufts that each lean their own
    way, dark gaps between them, light tips, and a few clover leaves."""
    g = np.full((N, N), 0.44, np.float32)
    g += (periodic_noise(70, 31, 2) - 0.5) * 0.26
    s = surface_rgba()
    ctx = cairo.Context(s)

    def blade(px, py, ln, w, ang, v, a):
        ctx.save()
        ctx.translate(px, py)
        ctx.rotate(ang)
        ctx.move_to(0, -w * 0.5)
        ctx.curve_to(ln * 0.35, -w * 0.65, ln * 0.8, -w * 0.25, ln, 0)
        ctx.curve_to(ln * 0.8, w * 0.25, ln * 0.35, w * 0.65, 0, w * 0.5)
        ctx.close_path()
        ctx.restore()
        ctx.set_source_rgba(v, v, v, a)
        ctx.fill()

    clumps = [(rng.uniform(0, N), rng.uniform(0, N), rng.normal(-math.pi / 2, 0.9)) for _ in range(300)]
    # Three layers: dark undergrowth, the blades, their light tips.
    for layer, (count, lmin, lmax, values, alpha) in enumerate([
            (1300, 22, 40, [0.2, 0.26], 0.55),
            (2200, 18, 34, [0.36, 0.44, 0.52, 0.6], 0.62),
            (1100, 9, 16, [0.68, 0.74, 0.8], 0.5)]):
        for i in range(count):
            cx, cy, cang = clumps[rng.integers(0, len(clumps))]
            x, y = cx + rng.normal(0, 14), cy + rng.normal(0, 10)
            ln = rng.uniform(lmin, lmax)
            w = ln * rng.uniform(0.22, 0.32)
            ang = cang + rng.normal(0, 0.28)
            if layer == 2:
                # Tips: at the far end of a blade of the tuft.
                x += math.cos(ang) * lmax * 0.9
                y += math.sin(ang) * lmax * 0.9
            v = rng.choice(values)
            wrapped(lambda px, py, ln=ln, w=w, ang=ang, v=v: blade(px, py, ln, w, ang, v, alpha), x, y, 60)
    # Clover: three small round leaves, here and there.
    for i in range(35):
        x, y = rng.uniform(0, N, 2)
        r = rng.uniform(2.5, 4.0)
        rot = rng.uniform(0, math.tau)

        def clover(px, py, r=r, rot=rot):
            for k in range(3):
                a = rot + k * math.tau / 3
                ctx.arc(px + math.cos(a) * r, py + math.sin(a) * r, r, 0, math.tau)
                ctx.set_source_rgba(0.66, 0.66, 0.66, 0.7)
                ctx.fill()
        wrapped(clover, x, y, 12)
    rgb, a = surface_to_rgba(s)
    g = g * (1 - a) + rgb[..., 0] * a
    pad = 8  # Seamless blur: blur a wrapped copy, keep the middle.
    g = cv2.GaussianBlur(np.pad(g, pad, mode="wrap"), (0, 0), 0.7)[pad:-pad, pad:-pad]
    g += 0.45 - g.mean()
    return np.clip(g, 0, 1)


# --- Sand ------------------------------------------------------------------------------------------------------

def make_sand():
    """Clean beach sand: light and warm, soft wind ripples, a fine grain. The sparkle is in the shader."""
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    warp = periodic_noise(120, 41, 1)
    # Ripples: periodic along y (8 across the tile), bent by the warp noise; their crests a touch lighter.
    phase = (yy / N * 10.0 + (warp - 0.5) * 1.2 + (xx / N) * 1.0) * 2.0 * math.pi
    ripple = np.sin(phase)
    height = ripple * 0.5 + (periodic_noise(30, 42, 2) - 0.5) * 0.6
    base, light, shade = srgb((236, 222, 192)), srgb((246, 236, 212)), srgb((222, 204, 170))
    t = smoothstep(-0.4, 0.8, ripple) * 0.7 + (periodic_noise(90, 43, 2) - 0.5) * 0.6
    col = shade[None, None] * (1 - np.clip(t + 0.5, 0, 1)[..., None]) + base[None, None] * np.clip(t + 0.5, 0, 1)[..., None]
    col = col * (1 - smoothstep(0.7, 1.0, ripple)[..., None] * 0.5) + light[None, None] * smoothstep(0.7, 1.0, ripple)[..., None] * 0.5
    grain = (rng.random((N, N)) - 0.5) * 0.035
    col = np.clip(col + grain[..., None], 0, 1)
    return col, height


def save(path, arr):
    arr = np.clip(arr * 255.0 + 0.5, 0, 255).astype(np.uint8)
    if arr.ndim == 2:
        cv2.imwrite(path, arr)
    elif arr.shape[2] == 3:
        cv2.imwrite(path, arr[..., ::-1])
    else:
        cv2.imwrite(path, arr[..., [2, 1, 0, 3]])


def main():
    out = sys.argv[1]
    dirt, dirt_h = make_dirt()
    stone, stone_h = make_stone()
    strokes = make_strokes()
    sand, sand_h = make_sand()
    save(f"{out}/dirt_albedo.png", np.concatenate([dirt, np.ones((N, N, 1))], -1))
    save(f"{out}/sand_albedo.png", np.concatenate([sand, np.ones((N, N, 1))], -1))
    dn = normal_map(dirt_h, 1.0)
    sn2 = normal_map(sand_h, 4.0)
    save(f"{out}/ground_normal.png", np.stack([dn[..., 0] * 0.5 + 0.5, dn[..., 1] * 0.5 + 0.5, sn2[..., 0] * 0.5 + 0.5, sn2[..., 1] * 0.5 + 0.5], -1))
    save(f"{out}/stone_albedo.png", np.stack([stone] * 3 + [np.ones((N, N))], -1))
    sn = normal_map(stone_h, 1.0)
    save(f"{out}/stone_normal.png", np.concatenate([sn * 0.5 + 0.5, np.ones((N, N, 1))], -1))
    save(f"{out}/grass_strokes.png", np.stack([strokes] * 3 + [np.ones((N, N))], -1))
    if len(sys.argv) > 2:
        tiles = [np.tile(dirt, (2, 2, 1)), np.tile(np.stack([stone] * 3, -1), (2, 2, 1)), np.tile(np.stack([strokes] * 3, -1), (2, 2, 1)), np.tile(sand, (2, 2, 1))]
        prev = np.concatenate([cv2.resize(t, (512, 512)) for t in tiles], 1)
        save(sys.argv[2], prev)


if __name__ == "__main__":
    main()
