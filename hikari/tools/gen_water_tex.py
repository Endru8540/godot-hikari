# Generates the tileable water textures of the Hikari kit (hikari/toon/water/):
#  waves_a.png, waves_b.png  RG = surface slopes (x, z) * 0.5 + 0.5 from an FFT wave spectrum (periodic, so tileable),
#                            B = height. A: longer wind waves, B: short isotropic chop.
#  caustics.png              R = caustic light focused by a refracting wave surface (Jacobian of the refraction).
import numpy as np
from PIL import Image
import sys, os

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
N = 512

def spectrum_height(seed, wind_dir, peak, spread, small_cut):
    rng = np.random.default_rng(seed)
    k = np.fft.fftfreq(N) * N  # cycles per tile
    kx, ky = np.meshgrid(k, k)
    kl = np.sqrt(kx * kx + ky * ky)
    kl[0, 0] = 1.0
    w = np.array([np.cos(wind_dir), np.sin(wind_dir)])
    cosw = (kx * w[0] + ky * w[1]) / kl
    # Phillips-like spectrum around a peak wavenumber, directional spreading, small waves damped.
    P = np.exp(-(peak / kl) ** 2) / kl ** 4 * (np.abs(cosw) ** spread if spread > 0 else 1.0) * np.exp(-(kl / small_cut) ** 2)
    P[0, 0] = 0.0
    h0 = (rng.normal(size=(N, N)) + 1j * rng.normal(size=(N, N))) * np.sqrt(P)
    return h0, kx, ky

def to_png_slopes(h0, kx, ky, path):
    h = np.real(np.fft.ifft2(h0))
    sx = np.real(np.fft.ifft2(1j * 2 * np.pi * kx / N * h0))
    sy = np.real(np.fft.ifft2(1j * 2 * np.pi * ky / N * h0))
    scale = np.percentile(np.abs(np.concatenate([sx.ravel(), sy.ravel()])), 99.7)
    sx, sy = np.clip(sx / scale, -1, 1), np.clip(sy / scale, -1, 1)
    hn = (h - h.min()) / (h.max() - h.min())
    img = np.stack([sx * 0.5 + 0.5, sy * 0.5 + 0.5, hn], -1)
    Image.fromarray((img * 255 + 0.5).astype(np.uint8)).save(path)
    print(path, 'slope scale (per pixel)', scale)

h0, kx, ky = spectrum_height(11, np.radians(28), 5.0, 2.0, 38.0)
to_png_slopes(h0, kx, ky, os.path.join(out, 'waves_a.png'))
h0, kx, ky = spectrum_height(23, 0.0, 12.0, 0.0, 64.0)
to_png_slopes(h0, kx, ky, os.path.join(out, 'waves_b.png'))

# Caustics: light refracted by a wave surface lands displaced by -alpha * grad(h); its density is 1 / |det J|.
h0, kx, ky = spectrum_height(37, 0.0, 5.0, 0.0, 22.0)
gx = np.real(np.fft.ifft2(1j * 2 * np.pi * kx / N * h0))
gy = np.real(np.fft.ifft2(1j * 2 * np.pi * ky / N * h0))
gxx = np.real(np.fft.ifft2(-(2 * np.pi * kx / N) ** 2 * h0))
gyy = np.real(np.fft.ifft2(-(2 * np.pi * ky / N) ** 2 * h0))
gxy = np.real(np.fft.ifft2(-(2 * np.pi / N) ** 2 * kx * ky * h0))
curv = np.sqrt(np.mean(gxx ** 2))
alpha = 1.0 / curv  # close to the focus: sharp bright lines
# Splat each source pixel to its displaced position (periodic), accumulating light.
ys, xs = np.mgrid[0:N, 0:N].astype(np.float64)
dx = xs - alpha * gx
dy = ys - alpha * gy
acc = np.zeros((N, N))
x0 = np.floor(dx).astype(int); y0 = np.floor(dy).astype(int)
fx = dx - x0; fy = dy - y0
for ox, oy, wgt in ((0, 0, (1 - fx) * (1 - fy)), (1, 0, fx * (1 - fy)), (0, 1, (1 - fx) * fy), (1, 1, fx * fy)):
    np.add.at(acc, ((y0 + oy) % N, (x0 + ox) % N), wgt)
# Small blur (periodic) so lines are a few pixels wide.
f = np.fft.fftfreq(N)
fxg, fyg = np.meshgrid(f, f)
acc = np.real(np.fft.ifft2(np.fft.fft2(acc) * np.exp(-(fxg ** 2 + fyg ** 2) * (2 * np.pi * 1.1) ** 2 / 2)))
c = np.clip((acc - 0.7) / 2.2, 0, 1) ** 0.9
print('caustics mean', c.mean())
Image.fromarray((c * 255 + 0.5).astype(np.uint8)).save(os.path.join(out, 'caustics.png'))
