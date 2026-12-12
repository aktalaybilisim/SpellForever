"""Spell Forever logo in the Forever addon family style (PortalForever / TranslateForever):
SPELL above, glowing blue-and-gold medallion emblem in the middle featuring a radiant
twin-crescent spell activation burst and arcane-gold star rune, FOREVER below.
Drawn completely in code (PIL + numpy).

    python tools/make_logo.py

Outputs:
    media/SpellForever_logo.png        800x800 full logo
    media/SpellForever_logo-400.png    400x400 logo
    SpellForever/Media/Logo.tga        128x128 in-game icon (emblem only)
    media/icon_preview.png             256x256 icon preview
"""
import math
import os

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "media")
S = 4
W = 400 * S
FONTS = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts")
CX, CY, R = 200, 206, 104


def P(v):
    return v * S


def font(name, size):
    path = os.path.join(FONTS, name)
    if not os.path.exists(path):
        path = os.path.join(FONTS, "timesbd.ttf")
    return ImageFont.truetype(path, P(size))


def solid(color):
    return Image.new("RGB", (W, W), color)


def vgrad(stops, top, bottom):
    img = Image.new("RGB", (1, W))
    for y in range(W):
        t = 0.0 if y <= top else 1.0 if y >= bottom else (y - top) / (bottom - top)
        for i in range(len(stops) - 1):
            p0, c0 = stops[i]
            p1, c1 = stops[i + 1]
            if p0 <= t <= p1:
                k = (t - p0) / (p1 - p0) if p1 > p0 else 0
                img.putpixel((0, y), tuple(round(a + (b - a) * k) for a, b in zip(c0, c1)))
                break
    return img.resize((W, W), Image.NEAREST)


def radial(center, radius, inner, outer, power=1.0):
    small = 256
    img = Image.new("RGB", (small, small))
    px = img.load()
    cx, cy, rr = center[0] / 400 * small, center[1] / 400 * small, radius / 400 * small
    for y in range(small):
        for x in range(small):
            t = min(1.0, math.hypot(x - cx, y - cy) / rr) ** power
            px[x, y] = tuple(round(a + (b - a) * t) for a, b in zip(inner, outer))
    return img.resize((W, W), Image.BICUBIC)


def circle(r, cx=CX, cy=CY):
    m = Image.new("L", (W, W), 0)
    ImageDraw.Draw(m).ellipse((P(cx - r), P(cy - r), P(cx + r), P(cy + r)), fill=255)
    return m


def ring(r_out, r_in, cx=CX, cy=CY):
    return ImageChops.subtract(circle(r_out, cx, cy), circle(r_in, cx, cy))


def grow(mask, px):
    return (
        mask.filter(ImageFilter.GaussianBlur(P(px) / 2))
        .point(lambda v: 255 if v > 24 else 0)
        .filter(ImageFilter.GaussianBlur(S / 2))
    )


def blur(mask, px):
    return mask.filter(ImageFilter.GaussianBlur(P(px)))


def put(base, mask, fill, opacity=255):
    if opacity < 255:
        mask = mask.point(lambda v: v * opacity // 255)
    base.paste(fill if isinstance(fill, Image.Image) else solid(fill), (0, 0), mask)


def glow(base, mask, color, strength=1.0):
    layer = Image.new("RGB", (W, W), (0, 0, 0))
    layer.paste(solid(color), (0, 0), mask.point(lambda v: min(255, int(v * strength))))
    return ImageChops.screen(base, layer)


def drop_shadow(base, mask, dy=4, size=5, opacity=190):
    sh = ImageChops.offset(blur(mask, size), 0, round(P(dy)))
    put(base, sh, (0, 0, 0), opacity)


# ---------------- background ----------------
img = radial((200, 196), 310, (36, 30, 56), (6, 6, 10), power=1.2)
img = glow(img, blur(circle(R + 34), 28), (52, 110, 220), 0.52)
img = glow(img, blur(circle(R - 10), 22), (255, 130, 30), 0.25)

# ---------------- Forever family medallion ----------------
drop_shadow(img, circle(R + 2), dy=6, size=8, opacity=200)
img = glow(img, blur(ring(R + 7, R - 8), 7), (95, 195, 255), 1.0)
put(img, circle(R + 1), (10, 18, 34))
put(img, ring(R + 1, R - 2), vgrad([(0, (255, 238, 176)), (1, (140, 92, 26))], P(CY - R), P(CY + R)))
put(
    img,
    ring(R - 2, R - 15),
    vgrad([(0, (200, 236, 255)), (0.4, (92, 160, 236)), (1, (22, 52, 118))], P(CY - R), P(CY + R)),
)
img = glow(img, blur(ring(R - 4, R - 13), 2), (90, 190, 255), 0.6)

# Gold diamond studs around rim
dots = Image.new("L", (W, W), 0)
dd = ImageDraw.Draw(dots)
for i in range(16):
    a = math.radians(i * 22.5)
    x, y = CX + (R - 8.5) * math.cos(a), CY + (R - 8.5) * math.sin(a)
    big = 3.5 if i % 4 == 0 else 2.2
    dd.polygon(
        [
            (P(x + big * math.cos(a)), P(y + big * math.sin(a))),
            (P(x - big * 0.6 * math.sin(a)), P(y + big * 0.6 * math.cos(a))),
            (P(x - big * math.cos(a)), P(y - big * math.sin(a))),
            (P(x + big * 0.6 * math.sin(a)), P(y - big * 0.6 * math.cos(a))),
        ],
        fill=255,
    )
put(img, grow(dots, 1), (40, 24, 6))
put(img, dots, vgrad([(0, (255, 240, 180)), (1, (196, 140, 50))], P(CY - R), P(CY + R)))
put(img, ring(R - 15, R - 19), vgrad([(0, (255, 236, 170)), (1, (150, 100, 30))], P(CY - R), P(CY + R)))

# Deep mystical inner field
put(img, circle(R - 19), radial((CX, CY - 14), R - 10, (54, 92, 195), (10, 12, 42), power=0.88))
img = glow(img, blur(ring(R - 19, R - 27), 3), (110, 200, 255), 0.7)


# ---------------- spell activation energy core (numpy) ----------------
def spell_field():
    yy, xx = np.mgrid[0:W, 0:W].astype(np.float32) / S
    dx = xx - CX
    dy = yy - CY
    r = np.hypot(dx, dy)
    th = np.arctan2(dy, dx)

    # Twin sweeping spell-proc crescents (left: frost/arcane, right: fire/gold)
    # Left crescent centered near -180 deg, right near 0 deg
    arc_r = 56.0
    ang_left = np.abs(np.arctan2(np.sin(th - math.pi), np.cos(th - math.pi)))
    ang_right = np.abs(np.arctan2(np.sin(th), np.cos(th)))

    def crescent_mask(ang_dist, r_target, half_span, max_thick):
        u = np.clip(1.0 - ang_dist / half_span, 0.0, 1.0)
        taper = (u ** 0.75) * np.sin(u * math.pi * 0.5)
        w = max_thick * taper
        # Slight curve flare outward at ends
        r_curve = r_target + 6.0 * (1.0 - u) ** 2
        dist = np.abs(r - r_curve)
        core = np.exp(-((dist / np.maximum(w, 0.8)) ** 2)) * (u > 0.01)
        halo = np.exp(-((dist / np.maximum(w * 2.4, 3.0)) ** 2)) * (u ** 0.5)
        return core, halo

    l_core, l_halo = crescent_mask(ang_left, 56.0, 1.25, 11.5)
    r_core, r_halo = crescent_mask(ang_right, 56.0, 1.25, 11.5)

    # Subtle pulsing energy rings
    ring_energy = np.exp(-((r - 36.0) / 3.5) ** 2) * (0.55 + 0.45 * np.cos(8 * th))

    # Central 8-point radiant spell star
    ray4 = (np.abs(np.cos(2 * th)) ** 18) * np.exp(-r / 48.0)
    ray4_diag = (np.abs(np.sin(2 * th)) ** 22) * np.exp(-r / 30.0) * 0.75
    core_orb = np.exp(-((r / 20.0) ** 2))
    hot_white = np.exp(-((r / 9.5) ** 2))

    # Compose additive RGB layer
    out = np.zeros((W, W, 3), dtype=np.float32)

    # Left crescent: electric frost-cyan + arcane violet glow
    out[..., 0] += l_halo * 55 + l_core * 145
    out[..., 1] += l_halo * 165 + l_core * 235
    out[..., 2] += l_halo * 255 + l_core * 255

    # Right crescent: blazing hot-streak fire gold + crimson edge
    out[..., 0] += r_halo * 255 + r_core * 255
    out[..., 1] += r_halo * 115 + r_core * 215
    out[..., 2] += r_halo * 25 + r_core * 120

    # Inner ring: arcane lilac
    out[..., 0] += ring_energy * 160
    out[..., 1] += ring_energy * 120
    out[..., 2] += ring_energy * 255

    # Center star: radiant gold-white overpower burst
    star_i = np.clip(ray4 * 1.45 + ray4_diag + core_orb * 1.15, 0.0, 1.8)
    out[..., 0] += star_i * 255
    out[..., 1] += star_i * 228
    out[..., 2] += star_i * 155

    out[..., 0] += hot_white * 255
    out[..., 1] += hot_white * 255
    out[..., 2] += hot_white * 255

    # Confine gently inside medallion with a touch of bloom over the rim
    clip_mask = np.clip(1.0 - np.maximum(0.0, (r - (R - 6)) / 20.0), 0.0, 1.0)
    out *= clip_mask[..., None]
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGB")


img = ImageChops.screen(img, spell_field())

# Crisp golden diamond rune frame in the center (tactile WoW emblem anchor)
diamond = Image.new("L", (W, W), 0)
dd2 = ImageDraw.Draw(diamond)
d_out = 26
d_in = 19
dd2.polygon(
    [(P(CX), P(CY - d_out)), (P(CX + d_out), P(CY)), (P(CX), P(CY + d_out)), (P(CX - d_out), P(CY))],
    fill=255,
)
diamond_hole = Image.new("L", (W, W), 0)
ImageDraw.Draw(diamond_hole).polygon(
    [(P(CX), P(CY - d_in)), (P(CX + d_in), P(CY)), (P(CX), P(CY + d_in)), (P(CX - d_in), P(CY))],
    fill=255,
)
diamond_ring = ImageChops.subtract(diamond, diamond_hole)
drop_shadow(img, diamond_ring, dy=2, size=3, opacity=210)
put(img, grow(diamond_ring, 1.8), (38, 22, 6))
put(
    img,
    diamond_ring,
    vgrad([(0, (255, 248, 200)), (0.5, (250, 206, 92)), (1, (158, 98, 26))], P(CY - d_out), P(CY + d_out)),
)

# Bright sparks around both spell crescents
spark = Image.new("L", (W, W), 0)
sd = ImageDraw.Draw(spark)
for (x, y, rad) in [
    (138, 162, 2.0), (132, 242, 1.8), (156, 134, 1.5),
    (262, 162, 2.0), (268, 242, 1.8), (244, 134, 1.5),
    (200, 132, 2.2), (200, 278, 2.0),
]:
    sd.ellipse((P(x - rad), P(y - rad), P(x + rad), P(y + rad)), fill=255)
img = glow(img, blur(spark, 2.0), (220, 235, 255), 1.5)
img = glow(img, spark, (255, 255, 255), 1.0)

emblem = img.copy()

# ---------------- title text ----------------
TITLE_FONT = "FELIXTI.TTF"
WEIGHT = 1.2
SPACING = 3


def title(base, word, baseline, big, small, max_width=372):
    stroke = round(P(WEIGHT))
    while True:
        fb, fs = font(TITLE_FONT, big), font(TITLE_FONT, small)
        width = fb.getlength(word[0]) + fs.getlength(word[1:]) + P(SPACING) * (len(word) - 1) + 2 * stroke
        if width <= P(max_width):
            break
        big, small = big * 0.97, small * 0.97
    m = Image.new("L", (W, W), 0)
    d = ImageDraw.Draw(m)
    x = (W - width) / 2 + stroke
    for i, ch in enumerate(word):
        f = fb if i == 0 else fs
        d.text((x, P(baseline)), ch, font=f, fill=255, anchor="ls", stroke_width=stroke, stroke_fill=255)
        x += f.getlength(ch) + P(SPACING)
    cap_top = P(baseline) + fb.getbbox(word[0], anchor="ls")[1]
    outer = grow(m, 5)
    drop_shadow(base, outer, dy=4, size=4, opacity=230)
    put(base, outer, (26, 14, 4))
    put(base, grow(m, 2.2), vgrad([(0, (255, 226, 140)), (1, (120, 74, 18))], cap_top, P(baseline)))
    fill = vgrad(
        [(0, (255, 252, 226)), (0.42, (250, 214, 110)), (0.55, (214, 156, 52)), (1, (150, 90, 22))],
        cap_top,
        P(baseline),
    )
    put(base, m, fill)
    shine = ImageChops.subtract(m, ImageChops.offset(m, 0, round(P(1.6))))
    put(base, shine, (255, 255, 240), 150)


title(img, "SPELL", 112, 60, 52)
title(img, "FOREVER", 362, 62, 54)

os.makedirs(MEDIA, exist_ok=True)
img.resize((800, 800), Image.LANCZOS).save(os.path.join(MEDIA, "SpellForever_logo.png"), optimize=True)
img.resize((400, 400), Image.LANCZOS).save(os.path.join(MEDIA, "SpellForever_logo-400.png"), optimize=True)


def write_tga(path, image):
    """32-bit uncompressed top-left origin BGRA TGA format required by WoW."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    rgba = image.convert("RGBA")
    w, h = rgba.size
    header = bytearray(18)
    header[2] = 2
    header[12:14] = w.to_bytes(2, "little")
    header[14:16] = h.to_bytes(2, "little")
    header[16] = 32
    header[17] = 0x28
    r, g, b, a = rgba.split()
    with open(path, "wb") as f:
        f.write(bytes(header) + Image.merge("RGBA", (b, g, r, a)).tobytes())


half = R + 16
box = tuple(round(P(v)) for v in (CX - half, CY - half - 4, CX + half, CY + half - 4))
icon = emblem.crop(box).resize((128, 128), Image.LANCZOS)
write_tga(os.path.join(ROOT, "SpellForever", "Media", "Logo.tga"), icon)
icon.resize((256, 256), Image.NEAREST).save(os.path.join(MEDIA, "icon_preview.png"))
print("logo ok")
