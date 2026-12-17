# Painted cumulus atlas for hikari_sky.gdshader (sprite clouds), 2 x 4 cells of 512 x 256, 1024 x 1024 RGBA:
#   R: painted light (billow tops lit, bellies in shade), G: rim (thin edge that glows against the sun),
#   B: depth into the cloud (0 at the edge; the alpha edge softness and dissolving read it), A: shape.
# Rows 0-2: towering and medium cumulus, row 3: long flat clouds near the horizon.
# Each cloud is a union of spheres ("billows"): the height field of the spheres gives the shading normals.
# Usage: python3 gen_cloud_atlas.py out.png
import sys
import numpy as np
import cv2

CW, CH = 512, 256
SS = 2  # supersampling for clean edges
rng = np.random.default_rng(11)


def billows(kind, seed):
    r = np.random.default_rng(seed)
    w, h = CW * SS, CH * SS
    base = h * (0.86 if kind != "flat" else 0.8)
    circles = []
    if kind == "flat":
        n = 60
        xs = r.uniform(0.04, 0.96, n) * w
        for x in xs:
            rad = r.uniform(0.06, 0.15) * h * (1.0 - 0.7 * abs(x / w - 0.5))
            circles.append((x, base - rad * r.uniform(0.3, 0.9), rad))
    else:
        tall = 1.0 if kind == "tall" else 0.62
        cx = w * r.uniform(0.44, 0.56)
        width = w * r.uniform(0.3, 0.38)
        # Irregular crown: a few towers of different heights over a low base.
        towers = [(r.uniform(-0.55, 0.55), r.uniform(0.25, 0.5), r.uniform(0.55, 1.0)) for _ in range(r.integers(2, 5))]
        towers.append((r.uniform(-0.15, 0.15), 0.45, 1.0))
        def top_at(t):
            t = np.asarray(t, dtype=np.float32)
            lift = np.zeros_like(t)
            for (c, sx, hh) in towers:
                lift = np.maximum(lift, hh * np.exp(-((t - c) / sx) ** 2))
            edge = np.clip(1.0 - np.abs(t) ** 3, 0.0, 1.0)
            return base - h * tall * 0.66 * (0.25 + 0.75 * lift) * edge
        # Billows along the upper edge of the body (bigger near the crown), smaller ones riding on them.
        for i in range(46):
            t = r.uniform(-1.0, 1.0)
            rad = h * r.uniform(0.09, 0.19) * (1.0 - 0.5 * abs(t)) * (0.8 + 0.4 * tall)
            circles.append((cx + t * width, top_at(t) + rad * 0.55, rad))
        for i in range(40):
            t = r.uniform(-1.05, 1.05)
            rad = h * r.uniform(0.03, 0.06)
            circles.append((cx + t * width + r.uniform(-1, 1) * rad, top_at(t) + r.uniform(0.0, 0.4) * rad, rad))
        for i in range(12):
            x = cx + r.uniform(-1.2, 1.2) * width
            rad = h * r.uniform(0.04, 0.08)
            circles.append((x, base - rad * 0.5, rad))
        body = (cx, width, top_at)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    height = np.zeros((h, w), np.float32)
    for (x, y, rad) in circles:
        d2 = (xx - x) ** 2 + (yy - y) ** 2
        bump = np.sqrt(np.clip(rad * rad - d2, 0.0, None))
        height = np.maximum(height, bump)
    if kind != "flat":
        # Solid body under the billows: a smooth dome of its own height, so the cloud has no holes.
        cx, width, top_at = body
        t = np.clip((xx - cx) / width, -1.0, 1.0)
        top = top_at(t)
        inside_body = (yy > top + h * 0.02) & (np.abs((xx - cx) / width) < 0.98)
        dome = np.sqrt(np.clip(1.0 - ((yy - (top + base) * 0.5) / np.maximum((base - top) * 0.5, 1.0)) ** 2, 0.0, None))
        height = np.maximum(height, np.where(inside_body, dome * h * 0.12, 0.0))
    # Flat-ish base with a slight wave.
    wave = base + np.sin(xx / w * 9.0 + seed) * h * 0.012
    height[yy > wave] = 0.0
    return height, base


def cell(kind, seed):
    height, base = billows(kind, seed)
    h, w = height.shape
    mask = (height > 0.0).astype(np.float32)
    # Shading normal from the billow heights (x right, y up on screen, z toward the viewer).
    gy, gx = np.gradient(cv2.GaussianBlur(height, (0, 0), 3.0 * SS))
    n = np.dstack([-gx, gy, np.ones_like(gx) * 1.6])
    n /= np.linalg.norm(n, axis=2, keepdims=True)
    light = np.array([0.25, 0.85, 0.45], np.float32)
    light /= np.linalg.norm(light)
    lambert = np.clip((n * light).sum(axis=2), 0.0, 1.0)
    # Higher in the cloud = more light (the belly sits in its own shade).
    rows = np.arange(h, dtype=np.float32)[:, None]
    up = np.clip((base - rows) / (h * 0.7), 0.0, 1.0)
    # Painted: mostly the height in the cloud (lit crown, shaded belly), modelled by the billows' light.
    painted = np.clip(0.18 + 0.45 * lambert + 0.5 * up ** 0.7 - 0.1, 0.0, 1.0)
    # Creases between billows read darker (where a billow meets the one below it).
    crease = cv2.GaussianBlur(height, (0, 0), 6.0 * SS) - height
    painted = np.clip(painted - np.clip(crease / (h * 0.03), 0.0, 1.0) * 0.18, 0.0, 1.0)
    # Painterly: soften the bands a little, keep billow tops crisp.
    painted = cv2.GaussianBlur(painted, (0, 0), 1.2 * SS)
    inside = cv2.distanceTransform((mask * 255).astype(np.uint8), cv2.DIST_L2, 5).astype(np.float32)
    rim = np.exp(-inside / (3.0 * SS)) * mask
    rim *= 0.35 + 0.65 * np.clip(-n[..., 1] * 0.0 + (1.0 - (rows / h)), 0.0, 1.0)
    depth = np.clip(inside / (45.0 * SS), 0.0, 1.0)
    depth = cv2.GaussianBlur(depth, (0, 0), 6.0 * SS) * mask
    alpha = cv2.GaussianBlur(mask, (0, 0), 0.8 * SS)
    alpha *= np.clip((base - rows) / (10.0 * SS), 0.0, 1.0) ** 0.7  # Soft base: clouds have no outline below.
    rgba = np.dstack([painted * mask, rim, depth, alpha])
    return cv2.resize(rgba, (CW, CH), interpolation=cv2.INTER_AREA)


kinds = ["tall", "tall", "medium", "medium", "tall", "medium", "flat", "flat"]
atlas = np.zeros((CH * 4, CW * 2, 4), np.float32)
for i, kind in enumerate(kinds):
    cx, cy = i % 2, i // 2
    atlas[cy * CH:(cy + 1) * CH, cx * CW:(cx + 1) * CW] = cell(kind, 100 + i * 17)
out = (np.clip(atlas, 0, 1) * 255 + 0.5).astype(np.uint8)
cv2.imwrite(sys.argv[1], cv2.cvtColor(out, cv2.COLOR_RGBA2BGRA))
