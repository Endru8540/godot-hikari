# Generates the water textures of the Hikari kit (hikari/toon/water/).
#
# waves_anim.png: a looping animation of a wind-free pond surface, FRAMES frames of N x N in a GRID x GRID atlas,
#   imported as a Texture2DArray. Waves come from an FFT spectrum evolved in time with the real dispersion of water
#   waves (gravity + capillary), in all directions equally: the water moves but goes nowhere, and every wavelength
#   moves at its own speed, so the pattern never just slides. Frequencies are rounded to the loop so it loops cleanly.
#   R, G = surface slopes (x, z) * 0.5 + 0.5; B = caustic light on a bottom under these waves; A = height.
# waves_detail.png: a static tileable slope map (RG) and height (B) for very large scale variation.
import numpy as np
from PIL import Image
import sys, os

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
N = 256
FRAMES = 64
GRID = 8
TILE = 4.0  # meters
LOOP = 6.4  # seconds
G = 9.81
SURFACE_TENSION = 7.3e-5  # sigma / rho, m^3/s^2

rng = np.random.default_rng(1234)
n = np.fft.fftfreq(N) * N
nx, nz = np.meshgrid(n, n)
kx = 2 * np.pi * nx / TILE
kz = 2 * np.pi * nz / TILE
k = np.sqrt(kx * kx + kz * kz)
k[0, 0] = 1.0
# Isotropic spectrum around 1.1 m waves, ripples down to a few centimeters.
peak = 2 * np.pi / 1.1
P = np.exp(-(peak / k) ** 2) / k ** 4 * np.exp(-(k / (2 * np.pi / 0.07)) ** 2)
P[0, 0] = 0.0
h0 = (rng.normal(size=(N, N)) + 1j * rng.normal(size=(N, N))) * np.sqrt(P / 2)
# h0(-k) for the real-field construction.
h0_neg = np.conj(np.roll(np.flip(h0), 1, axis=(0, 1)))
omega0 = 2 * np.pi / LOOP
omega = np.sqrt(G * k + SURFACE_TENSION * k ** 3)
omega = np.round(omega / omega0) * omega0

def frame(t):
    h = h0 * np.exp(1j * omega * t) + h0_neg * np.exp(-1j * omega * t)
    height = np.real(np.fft.ifft2(h))
    sx = np.real(np.fft.ifft2(1j * kx * h))
    sz = np.real(np.fft.ifft2(1j * kz * h))
    hxx = np.real(np.fft.ifft2(-kx * kx * h))
    # Caustics come from the waves longer than ~25 cm (ripples only blur them at these depths).
    hl = h * np.exp(-(k / (2 * np.pi / 0.25)) ** 2)
    lsx = np.real(np.fft.ifft2(1j * kx * hl))
    lsz = np.real(np.fft.ifft2(1j * kz * hl))
    lxx = np.real(np.fft.ifft2(-kx * kx * hl))
    return height, sx, sz, lxx, (lsx, lsz)

frames = [frame(i * LOOP / FRAMES) for i in range(FRAMES)]
slope_scale = np.percentile(np.abs(np.concatenate([f[1].ravel() for f in frames] + [f[2].ravel() for f in frames])), 99.8)
h_lo = min(f[0].min() for f in frames)
h_hi = max(f[0].max() for f in frames)
curv = np.sqrt(np.mean(frames[0][3] ** 2))
print('slope scale', slope_scale, 'height range', h_lo, h_hi)

# Caustics: light through the surface lands displaced by -alpha * grad(h) (alpha ~ depth * (1 - 1/1.33)); its
# density is accumulated by splatting, then blurred a little.
f = np.fft.fftfreq(N)
fxg, fyg = np.meshgrid(f, f)
blur = np.exp(-(fxg ** 2 + fyg ** 2) * (2 * np.pi * 0.9) ** 2 / 2)
ys, xs = np.mgrid[0:N, 0:N].astype(np.float64)

def caustic(sx, sz):
    # Displacement in pixels, scaled so the strongest curvatures sit near the focus (sharp bright lines).
    px = TILE / N
    curv_px = np.sqrt(np.mean(frames[0][3] ** 2)) * px * px
    a = 0.95 / curv_px
    dx = xs - a * sx * px
    dz = ys - a * sz * px
    acc = np.zeros((N, N))
    x0 = np.floor(dx).astype(int); z0 = np.floor(dz).astype(int)
    fx = dx - x0; fz = dz - z0
    for ox, oz, w in ((0, 0, (1 - fx) * (1 - fz)), (1, 0, fx * (1 - fz)), (0, 1, (1 - fx) * fz), (1, 1, fx * fz)):
        np.add.at(acc, ((z0 + oz) % N, (x0 + ox) % N), w)
    acc = np.real(np.fft.ifft2(np.fft.fft2(acc) * blur))
    return np.clip((acc - 0.65) / 2.4, 0, 1) ** 0.85

atlas = np.zeros((N * GRID, N * GRID, 4), np.uint8)
cmean = []
for i, (height, sx, sz, hxx, low) in enumerate(frames):
    c = caustic(low[0], low[1])
    cmean.append(c.mean())
    img = np.stack([np.clip(sx / slope_scale, -1, 1) * 0.5 + 0.5, np.clip(sz / slope_scale, -1, 1) * 0.5 + 0.5, c, (height - h_lo) / (h_hi - h_lo)], -1)
    r, col = divmod(i, GRID)
    atlas[r * N:(r + 1) * N, col * N:(col + 1) * N] = (img * 255 + 0.5).astype(np.uint8)
print('caustic mean', np.mean(cmean))
Image.fromarray(atlas, 'RGBA').save(os.path.join(out, 'waves_anim.png'))
with open(os.path.join(out, 'waves_anim.txt'), 'w') as fh:
    fh.write('tile_m %g\nloop_s %g\nframes %d\nslope_scale %g\n' % (TILE, LOOP, FRAMES, slope_scale))

# Large-scale variation: a static, smooth tileable field (RG slopes for very long swells, B = value for patches).
rng2 = np.random.default_rng(77)
M = 256
m = np.fft.fftfreq(M) * M
mx, mz = np.meshgrid(m, m)
mk = np.sqrt(mx * mx + mz * mz); mk[0, 0] = 1
Pm = np.exp(-(mk / 6.0) ** 2) / mk ** 2
Pm[0, 0] = 0
hm = (rng2.normal(size=(M, M)) + 1j * rng2.normal(size=(M, M))) * np.sqrt(Pm)
v = np.real(np.fft.ifft2(hm))
gx = np.real(np.fft.ifft2(1j * mx * hm)); gz = np.real(np.fft.ifft2(1j * mz * hm))
s = np.percentile(np.abs(np.concatenate([gx.ravel(), gz.ravel()])), 99.5)
img = np.stack([np.clip(gx / s, -1, 1) * 0.5 + 0.5, np.clip(gz / s, -1, 1) * 0.5 + 0.5, (v - v.min()) / (v.max() - v.min())], -1)
Image.fromarray((img * 255 + 0.5).astype(np.uint8)).save(os.path.join(out, 'waves_detail.png'))
