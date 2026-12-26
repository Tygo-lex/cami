#!/usr/bin/env python3
"""Rekent het testbeeld voor de simulator uit: een heuvellandschap in ochtendnevel. Vereist numpy en Pillow."""
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

W, H = 1200, 1600
rng = np.random.default_rng(11)
x = np.linspace(0, 1, W)


def line(octaves, rough, start):
    y = np.zeros(W)
    for o in range(octaves):
        f = start * 2 ** o
        knots = rng.normal(size=int(f) + 3)
        t = x * f
        i = t.astype(int)
        u = t - i
        u = u * u * (3 - 2 * u)
        y += (knots[i] * (1 - u) + knots[i + 1] * u) * rough ** o
    return y


yy, xx = np.mgrid[0:H, 0:W]
v = yy / H
top, low = np.array([0.20, 0.31, 0.46]), np.array([0.98, 0.76, 0.55])
t = np.clip(v / 0.52, 0, 1)[..., None] ** 1.25
img = top * (1 - t) + low * t
sun = np.exp(-(((xx - 800) / 330) ** 2 + ((yy - 700) / 230) ** 2))[..., None]
img = img + sun * np.array([0.42, 0.24, 0.06])
disc = np.clip((47 - np.hypot(xx - 800, yy - 668)) / 2.5, 0, 1)[..., None]
img = img * (1 - disc) + np.array([1.0, 0.95, 0.82]) * disc

haze = np.array([0.93, 0.70, 0.54])
LAYERS = 8
for k in range(LAYERS):
    d = k / (LAYERS - 1)
    base = 0.47 + 0.44 * d ** 1.25
    ridge = (base - line(9, 0.5, 2 + 1.5 * k) * (0.02 + 0.028 * d)) * H
    ground = ridge
    if k >= 5:
        # Boomtoppen op de voorste ruggen.
        size = 5 + 10 * (k - 4)
        for c in np.arange(0, W, size * 0.55):
            c += rng.normal() * size * 0.3
            h = size * rng.uniform(1.4, 3.6)
            w = h * 0.24
            ridge = np.minimum(ridge, np.interp(x * W, [c - w, c, c + w], [H, ridge[int(np.clip(c, 0, W - 1))] - h, H]))
    mask = np.clip((yy - ridge[None, :]) / 1.4 + 0.5, 0, 1)[..., None]
    near = np.array([0.035, 0.075, 0.08])
    color = haze * (1 - d) ** 1.3 + near * (1 - (1 - d) ** 1.3)
    depth = np.clip((yy - ground[None, :]) / (H * 0.11), 0, 1)[..., None]
    fog = depth * 0.42 * (1 - d) ** 0.6
    layer = color * (1 - fog) + haze * fog
    layer = layer * (1 + sun * 0.25)
    img = img * (1 - mask) + layer * mask

r2 = ((xx / W - 0.5) ** 2 + (yy / H - 0.5) ** 2)[..., None]
img = img * (1 - 0.35 * r2)
img = img + rng.normal(scale=0.008, size=(H, W, 1))
out = Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.6))
target = Path(__file__).resolve().parent.parent / "Cami" / "Demo" / "demo.jpg"
target.parent.mkdir(exist_ok=True)
out.save(target, quality=88)
