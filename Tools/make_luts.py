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


def skin_weight(c):
    """Hoe sterk een kleur op een huidtint lijkt: rood boven groen boven blauw."""
    r, g, b = c
    if not r > g > b:
        return 0.0
    balance = (g - b) / (r - b)
    return max(0.0, 1 - abs(balance - 0.5) / 0.4) * min(1.0, (r - b) * 3)


def klei(c):
    """Aards en mat: blauw wordt leisteen, groen wordt olijf, zwart wordt bruin."""
    blue, green = hue_weight(c, 2), hue_weight(c, 1)
    y = luma(c)
    c = [c[0] + 0.45 * green + 0.10 * blue, c[1] - 0.04 * green, c[2] - 0.10 * green]
    c = [mix(v, y, min(0.75, 1.1 * blue)) for v in c]
    c = saturate(c, 0.78 + 0.12 * skin_weight(c))
    c = [s_curve(min(max(v, 0), 1), 0.3) for v in c]
    c = split_tone(c, (0.075, 0.022, -0.02), (0.045, 0.008, -0.085))
    return levels(c, 0.075, 0.955)


def polder(c):
    """Koel en fris: groen schuift naar blauwgroen, schaduwen naar petrol, licht blijft romig."""
    green, red = hue_weight(c, 1), hue_weight(c, 0)
    skin = skin_weight(c)
    c = [c[0] - 0.18 * green, c[1] - 0.06 * green, c[2] + 0.34 * green]
    c = saturate(c, 0.9 - 0.25 * red * (1 - skin))
    c = [s_curve(min(max(v, 0), 1), 0.4) for v in c]
    c = split_tone(c, (-0.075, 0.03, 0.062), (0.015, 0.018, -0.04))
    return levels(c, 0.035, 0.98)


def mist(c):
    """Licht en stil: weinig kleur, zacht contrast, koel zwart."""
    c = saturate(c, 0.55 + 0.15 * skin_weight(c))
    c = [v ** 0.82 for v in c]
    c = split_tone(c, (-0.01, 0.014, 0.05), (-0.006, 0.004, 0.012))
    return levels(c, 0.12, 0.965)


def kermis(c):
    """Vol en helder, maar huidtinten blijven natuurlijk."""
    red, skin = hue_weight(c, 0), skin_weight(c)
    c = saturate(c, 1.32 - 0.15 * red - 0.24 * skin)
    c = [s_curve(min(max(v, 0), 1), 0.5) for v in c]
    return split_tone(c, (0.004, -0.008, 0.045), (0.022, 0.004, -0.004))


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
