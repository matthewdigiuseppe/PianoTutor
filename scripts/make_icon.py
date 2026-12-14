#!/usr/bin/env python3
"""Draws the app icon (1024x1024, no transparency). Run: python3 scripts/make_icon.py"""
import math
from PIL import Image, ImageDraw

S = 2048  # draw at 2x, then downsample for smooth edges
OUT = "App/PianoTutor/Sources/Assets.xcassets/AppIcon.appiconset/icon-1024.png"


def lerp(a, b, t):
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def main():
    top, bottom = (0xB9, 0x9C, 0xF5), (0xFF, 0xB8, 0xA3)   # lavender to peach
    image = Image.new("RGB", (S, S), top)
    draw = ImageDraw.Draw(image)
    for y in range(S):
        draw.line([(0, y), (S, y)], fill=lerp(top, bottom, y / (S - 1)))

    # Soft shadow under the keys, then five white keys and three black ones.
    left, right, key_top, key_bottom = 300, S - 300, 620, 1580
    gap = 22
    count = 5
    width = (right - left - gap * (count - 1)) / count
    draw.rounded_rectangle([left - 30, key_top + 10, right + 30, key_bottom + 70], radius=120, fill=(0x7A, 0x5B, 0xC9))
    draw.rounded_rectangle([left - 30, key_top - 30, right + 30, key_bottom + 30], radius=120, fill=(0x4A, 0x3A, 0x78))
    for i in range(count):
        x0 = left + i * (width + gap)
        draw.rounded_rectangle([x0, key_top, x0 + width, key_bottom], radius=58, fill=(255, 255, 255))
    for i in (0, 1, 3):
        cx = left + (i + 1) * (width + gap) - gap / 2
        draw.rounded_rectangle([cx - width * 0.3, key_top - 4, cx + width * 0.3, key_top + 560],
                               radius=46, fill=(0x4A, 0x3A, 0x78))

    # A gold star above the keys.
    cx, cy, outer, inner = S - 470, 390, 210, 92
    points = []
    for k in range(10):
        radius = outer if k % 2 == 0 else inner
        angle = -math.pi / 2 + k * math.pi / 5
        points.append((cx + radius * math.cos(angle), cy + radius * math.sin(angle)))
    draw.polygon(points, fill=(0xFF, 0xD3, 0x4D))
    draw.line(points + [points[0]], fill=(0xFF, 0xD3, 0x4D), width=40, joint="curve")

    image.resize((1024, 1024), Image.LANCZOS).save(OUT)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
