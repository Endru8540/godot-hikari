#!/usr/bin/env python3
"""Sprites for the ambient particles (own work): a single leaf, a blossom petal, a soft mote. 64x64 RGBA, white-ish
(tinted by the particle colour). usage: gen_ambient_sprites.py <out_dir>"""
import math
import sys

import cairocffi as cairo
import cv2
import numpy as np

S = 64


def save(surf, path):
    surf.flush()
    b = np.frombuffer(surf.get_data(), np.uint8).reshape(S, S, 4).astype(np.float32)
    a = b[..., 3:4] / 255.0
    rgb = b[..., :3] / np.maximum(a, 1e-4)
    rgb[a[..., 0] < 0.01] = 255.0
    cv2.imwrite(path, np.concatenate([rgb, a * 255], -1).clip(0, 255).astype(np.uint8))


out = sys.argv[1]
# leaf: ovate, a midrib, lighter half
s = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
c = cairo.Context(s)
c.translate(8, 56)
c.rotate(-math.pi / 4)
L, W = 62, 30
c.move_to(0, 0)
c.curve_to(L * 0.22, W * 0.62, L * 0.62, W * 0.58, L, 0)
c.curve_to(L * 0.62, -W * 0.58, L * 0.22, -W * 0.62, 0, 0)
g = cairo.LinearGradient(0, 0, L, 0)
g.add_color_stop_rgb(0, 0.78, 0.78, 0.78)
g.add_color_stop_rgb(1, 1.0, 1.0, 1.0)
c.set_source(g)
c.fill_preserve()
c.set_source_rgb(0.72, 0.72, 0.72)
c.set_line_width(1.2)
c.stroke()
c.move_to(3, 0)
c.line_to(L * 0.85, 0)
c.set_source_rgb(0.7, 0.7, 0.7)
c.stroke()
save(s, f"{out}/amb_leaf.png")
# petal: rounded with a notch
s = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
c = cairo.Context(s)
c.translate(32, 58)
c.rotate(-math.pi / 2)
L, W = 52, 34
c.move_to(0, 0)
c.curve_to(L * 0.3, W * 0.75, L * 0.95, W * 0.7, L, W * 0.16)
c.line_to(L * 0.86, 0)
c.line_to(L, -W * 0.16)
c.curve_to(L * 0.95, -W * 0.7, L * 0.3, -W * 0.75, 0, 0)
g = cairo.LinearGradient(0, 0, L, 0)
g.add_color_stop_rgb(0, 0.82, 0.82, 0.82)
g.add_color_stop_rgb(1, 1, 1, 1)
c.set_source(g)
c.fill()
save(s, f"{out}/amb_petal.png")
# mote: soft round glow
s = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
c = cairo.Context(s)
g = cairo.RadialGradient(32, 32, 0, 32, 32, 30)
g.add_color_stop_rgba(0, 1, 1, 1, 1)
g.add_color_stop_rgba(0.25, 1, 1, 1, 0.8)
g.add_color_stop_rgba(1, 1, 1, 1, 0)
c.set_source(g)
c.paint()
save(s, f"{out}/amb_mote.png")
print("ok")
