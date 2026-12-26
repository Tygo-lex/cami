#!/usr/bin/env python3
"""Maakt de ingebouwde stijlen van Cami als 3D-LUT (.cube, sRGB in en uit).

Gebruik: python3 Tools/make_luts.py
"""
import math
from pathlib import Path

SIZE = 25
OUT = Path(__file__).resolve().parent.parent / "Cami" / "Luts"


def luma(c):
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def mix(a, b, t):
    return a + (b - a) * t


def s_curve(x, amount):
    """Contrast rond het midden, met behoud van zwart en wit."""
    return mix(x, x * x * (3 - 2 * x), amount)


def saturate(c, amount):
    y = luma(c)
    return [mix(y, v, amount) for v in c]


def split_tone(c, shadow, highlight):
    y = min(max(luma(c), 0), 1)
    low, high = (1 - y) ** 2, y ** 2
    # Zuiver zwart en wit kleuren het minst.
    body = math.sin(math.pi * y) * 0.6 + 0.4
    return [v + (s * low + h * high) * body for v, s, h in zip(c, shadow, highlight)]


def levels(c, black, white):
    return [black + v * (white - black) for v in c]


def hue_weight(c, axis):
    """Hoe sterk een kleur naar rood, groen of blauw neigt (0...1)."""
    others = [v for i, v in enumerate(c) if i != axis]
    return max(0.0, c[axis] - max(others))


def klei(c):
    blue = hue_weight(c, 2)
    c = saturate(c, 0.88 - 0.35 * blue)
    c = [s_curve(v, 0.35) for v in c]
    c = split_tone(c, (0.035, 0.008, -0.01), (0.03, 0.008, -0.05))
    return levels(c, 0.045, 0.975)


def polder(c):
    green = hue_weight(c, 1)
    c = [c[0] + 0.22 * green, c[1] - 0.05 * green, c[2] - 0.02 * green]
    c = saturate(c, 0.92)
    c = [s_curve(v, 0.3) for v in c]
    c = split_tone(c, (-0.03, 0.018, 0.022), (0.022, 0.015, -0.03))
    return levels(c, 0.025, 0.985)


def mist(c):
    c = saturate(c, 0.58)
    c = [v ** 0.9 for v in c]
    c = split_tone(c, (-0.005, 0.012, 0.04), (-0.012, 0.004, 0.016))
    return levels(c, 0.1, 0.95)


def kermis(c):
    red = hue_weight(c, 0)
    c = saturate(c, 1.3 - 0.2 * red)
    c = [s_curve(min(max(v, 0), 1), 0.6) for v in c]
    return split_tone(c, (0.0, -0.008, 0.04), (0.03, 0.006, -0.012))


def grafiet(c):
    # Als een geeloranje filter voor zwart-wit: huid licht, lucht donker.
    y = 0.42 * c[0] + 0.48 * c[1] + 0.1 * c[2]
    y = 0.02 + s_curve(y, 0.7) * 0.97
    return [y, y, y]


for look in (klei, polder, mist, kermis, grafiet):
    lines = [f'TITLE "{look.__name__.capitalize()}"', f"LUT_3D_SIZE {SIZE}"]
    top = SIZE - 1
    for b in range(SIZE):
        for g in range(SIZE):
            for r in range(SIZE):
                out = look([r / top, g / top, b / top])
                lines.append(" ".join(f"{min(max(v, 0), 1):.5f}" for v in out))
    (OUT / f"{look.__name__}.cube").write_text("\n".join(lines) + "\n")
