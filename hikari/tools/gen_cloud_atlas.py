# Painted cumulus atlas for hikari_sky.gdshader (sprite clouds), 2 x 4 cells of 512 x 256, 1024 x 1024 RGBA:
#   R: painted light (lit crown, shaded belly), G: rim (thin edge that glows against the sun),
#   B: depth into the cloud (0 at the edge; the alpha edge softness and dissolving read it), A: shape.
# Rows 0-2: towering and medium cumulus, row 3: long flat clouds near the horizon.
#
# Anime look (Genshin / Shinkai skies), not cartoon balls:
#   - cauliflower silhouette: billows in three sizes, the small ones riding on the edge of the bigger ones;
#   - the outline is broken by a noise warp, so no billow reads as a clean circle;
#   - shading in three painted tones (lit crown, mid, shaded belly) with soft band edges, the band border following
#     the billows; creases between billows; a flat, frayed base that dissolves into wisps.
# Usage: python3 gen_cloud_atlas.py out.png
import sys
import numpy as np
import cv2

CW, CH = 512, 256
SS = 2  # supersampling for clean edges


def fbm(shape, rng, scales, amps):
    h, w = shape
    out = np.zeros(shape, np.float32)
    for sc, am in zip(scales, amps):
        n = rng.standard_normal((max(2, h // sc), max(2, w // sc))).astype(np.float32)
        out += cv2.resize(n, (w, h), interpolation=cv2.INTER_CUBIC) * am
    return out


def billow_height(circles, shape):
    h, w = shape
    height = np.zeros(shape, np.float32)
    for (x, y, rad) in circles:
        x0, x1 = int(max(0, x - rad - 1)), int(min(w, x + rad + 2))
        y0, y1 = int(max(0, y - rad - 1)), int(min(h, y + rad + 2))
        if x1 <= x0 or y1 <= y0:
            continue
        yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        bump = np.sqrt(np.clip(rad * rad - (xx - x) ** 2 - (yy - y) ** 2, 0.0, None))
        height[y0:y1, x0:x1] = np.maximum(height[y0:y1, x0:x1], bump)
    return height


def edge_points(mask, rng, n):
    cs, _ = cv2.findContours((mask > 0).astype(np.uint8), cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    pts = np.concatenate([c[:, 0, :] for c in cs], 0) if cs else np.zeros((0, 2), np.int32)
    if len(pts) == 0:
        return pts
    return pts[rng.integers(0, len(pts), n)]


def cloud(kind, seed):
    r = np.random.default_rng(seed)
    w, h = CW * SS, CH * SS
    base = h * (0.84 if kind != "flat" else 0.8)
    big = []
    if kind == "flat":
        for x in np.linspace(0.16, 0.84, 9) * w:
            rad = h * r.uniform(0.08, 0.15) * (1.0 - 1.1 * abs(x / w - 0.5))
            big.append((x + r.uniform(-1, 1) * 0.03 * w, base - rad * r.uniform(0.2, 0.6), rad))
    else:
        tall = 1.0 if kind == "tall" else 0.6
        cx = w * r.uniform(0.45, 0.55)
        width = w * r.uniform(0.28, 0.36)
        towers = [(r.uniform(-0.6, 0.6), r.uniform(0.2, 0.45), r.uniform(0.45, 1.0)) for _ in range(r.integers(2, 5))]
        towers.append((r.uniform(-0.15, 0.15), 0.4, 1.0))

        def top_at(t):
            lift = max(hh * np.exp(-((t - c) / sx) ** 2) for (c, sx, hh) in towers)
            return base - h * tall * 0.68 * (0.2 + 0.8 * lift) * max(0.0, 1.0 - abs(t) ** 2.5)

        # Large masses filling the body (no holes), then medium billows along its top.
        for t in np.linspace(-1.0, 1.0, 14):
            top = top_at(t)
            rad = max((base - top) * 0.55, h * 0.06)
            big.append((cx + t * width, base - rad * 0.9, rad))
        for _ in range(22):
            t = r.uniform(-0.95, 0.95)
            rad = h * r.uniform(0.08, 0.16) * (1.0 - 0.4 * abs(t)) * (0.75 + 0.35 * tall)
            big.append((cx + t * width, top_at(t) + rad * 0.7, rad))
    height = billow_height(big, (h, w))
    # Medium billows on the outline, then small ones on that: the cauliflower edge.
    for level, (n, lo, hi, out) in enumerate([(70, 0.035, 0.07, 0.35), (200, 0.012, 0.03, 0.5)]):
        pts = edge_points(height > 0, r, n)
        extra = []
        for (x, y) in pts:
            if y > base - h * 0.04:
                continue  # Keep the base flat.
            rad = h * r.uniform(lo, hi)
            extra.append((float(x), float(y) + rad * (1.0 - out) * 0.3, rad))
        height = np.maximum(height, billow_height(extra, (h, w)) * (0.9 if level == 0 else 0.8))
    # Billows inside the body too (their creases draw the inner shapes of the crown, as in painted skies).
    ys, xs = np.nonzero(height > h * 0.04)
    if len(xs):
        pick = r.integers(0, len(xs), 45 if kind != "flat" else 15)
        inner = []
        for k in pick:
            y = float(ys[k])
            if y > base - h * 0.12:
                continue
            rad = h * r.uniform(0.05, 0.1)
            inner.append((float(xs[k]), y, rad))
        bump = billow_height(inner, (h, w))
        height = np.where(height > 0, np.maximum(height, np.minimum(bump + height * 0.75, height * 1.25)), 0.0)
    # Break the outline with a noise warp (no billow is a clean circle).
    warp = fbm((h, w), r, [48, 18], [1.6 * SS, 0.5 * SS])
    warp2 = fbm((h, w), r, [48, 18], [1.6 * SS, 0.5 * SS])
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    height = cv2.remap(height, xx + warp, yy + warp2, cv2.INTER_LINEAR)
    # Flat base: the cloud stops on a slightly wavy line and frays into wisps below it.
    wave = base + np.sin(xx / w * 7.0 + seed) * h * 0.01
    fray = fbm((h, w), r, [64, 16, 6], [1.0, 0.5, 0.3])
    fray = np.clip(0.5 + 0.35 * fray, 0.0, 1.0)
    below = np.clip((yy - wave) / (h * 0.06), 0.0, 1.0)
    keep = 1.0 - below * (1.0 - fray * (1.0 - below))
    height = height * np.where(yy > wave + h * 0.06, 0.0, keep)
    edge = np.clip(np.minimum(xx, w - 1 - xx) / (0.04 * w), 0.0, 1.0)
    height *= edge
    return height, base


def cell(kind, seed):
    height, base = cloud(kind, seed)
    h, w = height.shape
    mask = np.clip(height / (2.0 * SS), 0.0, 1.0)
    hard = (height > 0.5).astype(np.float32)
    # Shading normal from the billow heights (x right, y up on screen, z toward the viewer).
    gy, gx = np.gradient(cv2.GaussianBlur(height, (0, 0), 2.0 * SS))
    n = np.dstack([-gx, gy, np.ones_like(gx) * 1.3])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    light = np.array([0.35, 0.8, 0.5], np.float32)
    light /= np.linalg.norm(light)
    lambert = np.clip((n * light).sum(axis=2), 0.0, 1.0)
    rows = np.arange(h, dtype=np.float32)[:, None]
    up = np.clip((base - rows) / (h * 0.65), 0.0, 1.0)
    # Big form light (crown lit, belly in shade) plus the billows' own light.
    value = 0.15 + 0.55 * up ** 0.8 + 0.45 * lambert - 0.2
    # Creases between billows.
    crease = cv2.GaussianBlur(height, (0, 0), 5.0 * SS) - height
    value -= np.clip(crease / (h * 0.025), 0.0, 1.0) * 0.2
    # Three painted tones with soft borders (anime cel shading of clouds).
    tone = 0.3 + 0.36 * (1.0 / (1.0 + np.exp(-(value - 0.4) / 0.035))) + 0.32 * (1.0 / (1.0 + np.exp(-(value - 0.66) / 0.03)))
    painted = cv2.GaussianBlur(tone.astype(np.float32), (0, 0), 0.8 * SS)
    inside = cv2.distanceTransform((hard * 255).astype(np.uint8), cv2.DIST_L2, 5).astype(np.float32)
    rim = np.exp(-inside / (2.5 * SS)) * mask
    rim *= np.clip(1.15 - rows / h, 0.0, 1.0)
    depth = np.clip(inside / (40.0 * SS), 0.0, 1.0)
    depth = cv2.GaussianBlur(depth, (0, 0), 5.0 * SS) * mask
    alpha = cv2.GaussianBlur(mask, (0, 0), 0.7 * SS)
    rgba = np.dstack([painted * mask, rim, depth, alpha])
    return cv2.resize(rgba, (CW, CH), interpolation=cv2.INTER_AREA)


kinds = ["tall", "tall", "medium", "medium", "tall", "medium", "flat", "flat"]
atlas = np.zeros((CH * 4, CW * 2, 4), np.float32)
for i, kind in enumerate(kinds):
    cx, cy = i % 2, i // 2
    atlas[cy * CH:(cy + 1) * CH, cx * CW:(cx + 1) * CW] = cell(kind, 100 + i * 17)
out = (np.clip(atlas, 0, 1) * 255 + 0.5).astype(np.uint8)
cv2.imwrite(sys.argv[1], cv2.cvtColor(out, cv2.COLOR_RGBA2BGRA))
