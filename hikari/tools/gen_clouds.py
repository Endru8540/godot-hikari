# Tileable cloud noise for hikari_clouds.gdshaderinc (512x512 RGBA8).
# R: billowy cumulus (inverted Worley FBM + gradient noise), G: fine billow detail, B: cirrus streaks, A: weather.
import numpy as np, sys
from PIL import Image
N = 512
rng = np.random.default_rng(7)
yy, xx = np.mgrid[0:N, 0:N].astype(np.float32) / N

def worley(cells, seed):
    r = np.random.default_rng(seed)
    pts = r.random((cells, cells, 2)).astype(np.float32)
    gx = xx * cells; gy = yy * cells
    ix = np.floor(gx).astype(int); iy = np.floor(gy).astype(int)
    best = np.full((N, N), 9.0, np.float32)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            cx = ix + dx; cy = iy + dy
            p = pts[cy % cells, cx % cells]
            d = (cx + p[..., 0] - gx) ** 2 + (cy + p[..., 1] - gy) ** 2
            best = np.minimum(best, d)
    return np.sqrt(best)

def value(cx, cy, seed):
    r = np.random.default_rng(seed)
    g = r.random((cy, cx)).astype(np.float32)
    fx = xx * cx; fy = yy * cy
    ix = np.floor(fx).astype(int); iy = np.floor(fy).astype(int)
    tx = fx - ix; ty = fy - iy
    tx = tx * tx * (3 - 2 * tx); ty = ty * ty * (3 - 2 * ty)
    a = g[iy % cy, ix % cx]; b = g[iy % cy, (ix + 1) % cx]
    c = g[(iy + 1) % cy, ix % cx]; d = g[(iy + 1) % cy, (ix + 1) % cx]
    return (a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty

def fbm_value(c, octaves, seed, sx=1, sy=1):
    s = 0; w = 0.5; t = 0
    for o in range(octaves):
        s += value(c * sx * 2 ** o, c * sy * 2 ** o, seed + o) * w; t += w; w *= 0.5
    return s / t

def norm(a):
    a = a - a.min(); return a / a.max()

billow = 0
for cells, w, s in ((4, 0.45, 1), (8, 0.27, 2), (16, 0.17, 3), (32, 0.11, 4)):
    billow = billow + (1 - np.clip(worley(cells, s) * 1.15, 0, 1)) * w
shape = norm(billow * 0.75 + fbm_value(4, 4, 50) * 0.25)
detail = norm((1 - np.clip(worley(24, 9) * 1.2, 0, 1)) * 0.6 + (1 - np.clip(worley(48, 10) * 1.2, 0, 1)) * 0.4)
cirrus = norm(fbm_value(3, 6, 70, sx=1, sy=2) * 0.6 + (1 - np.clip(worley(6, 33) * 1.1, 0, 1)) * 0.4)
weather = norm(fbm_value(2, 3, 120))
img = np.stack([shape, detail, cirrus, weather], -1)
Image.fromarray((img * 255 + 0.5).astype(np.uint8), 'RGBA').save(sys.argv[1])
