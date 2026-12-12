"""Generates 6 supersampled power-of-two 32-bit BGRA .tga Mouse Cursor HUD textures
for Spell Forever + a visual preview sheet showing all 5 styles and all 9 class themes.

    python tools/make_cursor_hud.py

Outputs:
    SpellForever/Media/Cursor/Cursor_RuneRing.tga    128x128
    SpellForever/Media/Cursor/Cursor_Reticle.tga     128x128
    SpellForever/Media/Cursor/Cursor_Halo.tga        128x128
    SpellForever/Media/Cursor/Cursor_Crescent.tga    128x128
    SpellForever/Media/Cursor/Cursor_Minimal.tga     128x128
    SpellForever/Media/Cursor/Cursor_Sweep.tga       128x128 (circular GCD/Cast swipe mask)
    media/cursor_hud_preview.png                     styles + 9-class preview sheet
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "SpellForever", "Media", "Cursor")
MEDIA = os.path.join(ROOT, "media")
FONTS = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts")


def load_font(name, size):
    for candidate in (name, "segoeuib.ttf", "arialbd.ttf", "arial.ttf"):
        p = os.path.join(FONTS, candidate)
        if os.path.exists(p):
            return ImageFont.truetype(p, size)
    return ImageFont.load_default()


def write_tga(path, image):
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


def polar_grid(sz=512):
    yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32)
    nx = (xx / (sz - 1)) * 2.0 - 1.0
    ny = (yy / (sz - 1)) * 2.0 - 1.0
    r = np.hypot(nx, ny)
    th = np.arctan2(ny, nx)
    edge = np.clip((0.97 - r) / 0.08, 0.0, 1.0)
    return nx, ny, r, th, edge


def to_white_rgba(core, body, halo, dark_rim=None):
    """Neutral white-luminance RGBA so SetVertexColor tints cleanly to any class/proc color.
    Optional dark_rim adds crisp shadow contrast behind thin rings over bright terrain."""
    if dark_rim is not None:
        a_glow = np.clip(halo * 0.55 + body * 0.92 + core, 0.0, 1.0)
        a_total = np.clip(np.maximum(a_glow, dark_rim * 0.78), 0.0, 1.0)
        lum = np.where(a_total > 0.001, np.clip((halo * 0.55 + body * 0.95 + core * 1.15) / np.maximum(a_total, 0.05), 0.0, 1.0), 0.0)
        # Keep pure bright core wherever light dominates
        lum = np.where(a_glow > 0.35, np.clip(0.75 + 0.25 * core, 0.0, 1.0), lum * 0.7)
        rgba = np.stack([lum * 255, lum * 255, lum * 255, a_total * 255], axis=-1)
    else:
        alpha = np.clip(halo * 0.55 + body * 0.92 + core, 0.0, 1.0)
        lum = np.clip(0.65 + 0.35 * body + 0.45 * core, 0.0, 1.0)
        rgba = np.stack([lum * 255, lum * 255, lum * 255, alpha * 255], axis=-1)
    return Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8), "RGBA").resize((128, 128), Image.LANCZOS)


def make_rune_ring():
    """Ornate double arcane spell circle with 8 diamond rune nodes & cardinal ticks."""
    nx, ny, r, th, edge = polar_grid()
    outer = np.exp(-(((r - 0.76) / 0.030) ** 2))
    inner = np.exp(-(((r - 0.58) / 0.020) ** 2)) * 0.78
    # Delicate segmented arcane rune dashes between outer & inner rings
    band = np.exp(-(((r - 0.67) / 0.042) ** 2))
    dashes = (0.5 + 0.5 * np.cos(th * 16.0)) ** 3 * band * 0.80

    # 4 cardinal diamond crests + 4 diagonal small gems
    nodes = np.zeros_like(r)
    for i in range(8):
        a = i * math.pi / 4.0
        px, py = 0.76 * math.cos(a), 0.76 * math.sin(a)
        sz = 0.095 if i % 2 == 0 else 0.058
        # Rotate local coords radially so diamond points outward
        dx, dy = nx - px, ny - py
        ca, sa = math.cos(a), math.sin(a)
        rx = dx * ca + dy * sa
        ry = -dx * sa + dy * ca
        manh = np.abs(rx) / sz + np.abs(ry) / (sz * 0.72)
        nodes = np.maximum(nodes, np.clip(1.0 - manh, 0.0, 1.0) ** 1.4)

    core = np.clip(np.exp(-(((r - 0.76) / 0.012) ** 2)) + nodes * 0.95, 0.0, 1.0) * edge
    body = np.clip(outer + inner + dashes + nodes, 0.0, 1.0) * edge
    halo = np.exp(-(((r - 0.72) / 0.12) ** 2)) * 0.65 * edge
    return to_white_rgba(core, body, halo)


def make_reticle():
    """Tactical 4-quadrant Overpower / Marksman blade crosshair around cursor."""
    nx, ny, r, th, edge = polar_grid()
    # 4 curved diagonal brackets (gaps at N/S/E/W so crosshair spikes sit cleanly there)
    quad = np.abs(np.sin(2.0 * th))
    arc_mask = np.clip((quad - 0.28) / 0.14, 0.0, 1.0)
    ring = np.exp(-(((r - 0.74) / 0.038) ** 2)) * arc_mask
    ring_core = np.exp(-(((r - 0.74) / 0.014) ** 2)) * arc_mask

    # 4 razor cardinal spikes pointing inward toward cursor
    spikes = np.zeros_like(r)
    for a in (0.0, math.pi * 0.5, math.pi, -math.pi * 0.5):
        ca, sa = math.cos(a), math.sin(a)
        rx = nx * ca + ny * sa
        ry = -nx * sa + ny * ca
        # Tapered chevron from r=0.46 to r=0.88
        in_len = (rx >= 0.44) & (rx <= 0.88)
        u = np.clip((rx - 0.44) / 0.44, 0.0, 1.0)
        half_w = 0.012 + 0.045 * np.sin(u * math.pi)
        sp = np.exp(-((ry / np.maximum(half_w, 0.008)) ** 2)) * np.sin(u * math.pi) * in_len
        spikes = np.maximum(spikes, sp)

    # Subtle inner targeting circle
    inner = np.exp(-(((r - 0.34) / 0.016) ** 2)) * 0.55

    core = np.clip(ring_core + spikes * 0.9, 0.0, 1.0) * edge
    body = np.clip(ring + spikes + inner, 0.0, 1.0) * edge
    halo = (np.exp(-(((r - 0.74) / 0.11) ** 2)) * arc_mask + spikes * 0.5) * 0.65 * edge
    return to_white_rgba(core, body, halo)


def make_halo():
    """Smooth, luminous Blizzard-style spell halo ring with soft aura bloom."""
    nx, ny, r, th, edge = polar_grid()
    core = np.exp(-(((r - 0.72) / 0.022) ** 2)) * edge
    body = np.exp(-(((r - 0.72) / 0.058) ** 2)) * edge
    halo = np.exp(-(((r - 0.72) / 0.165) ** 2)) * 0.85 * edge
    return to_white_rgba(core, body, halo)


def make_crescent():
    """Twin opposing spell-activation energy crescents orbiting the mouse cursor!"""
    nx, ny, r, th, edge = polar_grid()
    # Two symmetrical crescents centered at angle 0 and pi
    d1 = np.abs(np.arctan2(np.sin(th), np.cos(th)))
    d2 = np.abs(np.arctan2(np.sin(th - math.pi), np.cos(th - math.pi)))
    ang = np.minimum(d1, d2)
    u = np.clip(1.0 - ang / 1.18, 0.0, 1.0)
    taper = (u ** 0.7) * np.sin(u * math.pi * 0.5)
    # Slight spiral flare toward trailing tips
    r_target = 0.70 + 0.08 * (1.0 - u) ** 2
    thick = np.maximum(0.085 * taper, 0.008)
    dist = np.abs(r - r_target)

    body = np.exp(-((dist / thick) ** 2)) * (u > 0.01) * (0.4 + 0.6 * taper)
    # Inner hot ridge + wispy secondary trail
    core = np.exp(-(((dist) / np.maximum(thick * 0.34, 0.005)) ** 2)) * taper
    trail = np.exp(-(((r - (r_target - 0.085)) / np.maximum(0.032 * taper, 0.006)) ** 2)) * (taper ** 1.3) * 0.75
    halo = np.exp(-((dist / np.maximum(thick * 2.3, 0.04)) ** 2)) * (u ** 0.5) * 0.72

    return to_white_rgba(core * edge, np.clip(body + trail, 0.0, 1.0) * edge, halo * edge)


def make_minimal():
    """Ultra-crisp high-visibility thin precision ring with subtle dark contrast rim."""
    nx, ny, r, th, edge = polar_grid()
    core = np.exp(-(((r - 0.74) / 0.024) ** 2)) * edge
    body = np.exp(-(((r - 0.74) / 0.038) ** 2)) * edge
    halo = np.exp(-(((r - 0.74) / 0.080) ** 2)) * 0.35 * edge
    dark = np.exp(-(((r - 0.74) / 0.072) ** 2)) * edge
    return to_white_rgba(core, body, halo, dark_rim=dark)


def make_sweep():
    """Solid crisp ring mask for WoW CooldownFrame SetSwipeTexture (GCD / Cast sweep)."""
    nx, ny, r, th, edge = polar_grid()
    ring = np.clip(1.0 - np.abs(r - 0.54) / 0.085, 0.0, 1.0)
    ring = np.power(ring, 0.6) * edge
    rgba = np.stack([np.full_like(ring, 255), np.full_like(ring, 255), np.full_like(ring, 255), ring * 255], axis=-1)
    return Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8), "RGBA").resize((128, 128), Image.LANCZOS)


def tint(im, rgb):
    arr = np.asarray(im, dtype=np.float32)
    arr[..., 0] = np.clip(arr[..., 0] * rgb[0], 0, 255)
    arr[..., 1] = np.clip(arr[..., 1] * rgb[1], 0, 255)
    arr[..., 2] = np.clip(arr[..., 2] * rgb[2], 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def build_all():
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(MEDIA, exist_ok=True)

    textures = {
        "rune_ring": ("Cursor_RuneRing.tga", make_rune_ring()),
        "reticle":   ("Cursor_Reticle.tga",  make_reticle()),
        "halo":      ("Cursor_Halo.tga",     make_halo()),
        "crescent":  ("Cursor_Crescent.tga", make_crescent()),
        "minimal":   ("Cursor_Minimal.tga",  make_minimal()),
        "sweep":     ("Cursor_Sweep.tga",    make_sweep()),
    }
    for key, (fname, im) in textures.items():
        write_tga(os.path.join(OUT_DIR, fname), im)
        print(f"Cursor TGA ok: {fname}")

    # ---------------- Preview Sheet: 5 Styles + 9 Class Presets ----------------
    pw, ph = 1480, 820
    sheet = Image.new("RGBA", (pw, ph), (11, 13, 21, 255))
    d = ImageDraw.Draw(sheet)
    f_title = load_font("FELIXTI.TTF", 32)
    f_sub = load_font("segoeui.ttf", 16)
    f_card = load_font("segoeuib.ttf", 17)
    f_desc = load_font("segoeui.ttf", 13)

    d.text((36, 24), "SPELL FOREVER  -  MOUSE CURSOR HUD STYLES & CLASS PRESETS", font=f_title, fill=(252, 218, 120, 255))
    d.text((38, 66), "5 selectable mouse HUD geometries + automatic per-class themes + dynamic proc flare & GCD/Cast sweep ring", font=f_sub, fill=(175, 190, 215, 255))

    # Row 1: The 5 selectable geometries
    styles = [
        ("rune_ring", "1. Rune Ring",      "Arcane / Caster circle",    (0.45, 0.82, 1.00)),
        ("reticle",   "2. Combat Reticle", "Overpower / Melee focus",   (1.00, 0.74, 0.22)),
        ("crescent",  "3. Twin Crescent",  "Spinning proc blades",      (1.00, 0.46, 0.14)),
        ("halo",      "4. Luminous Halo",  "Clean glowing spell aura",  (1.00, 0.90, 0.50)),
        ("minimal",   "5. Minimal Ring",   "Zero-clutter raid clarity", (0.35, 0.96, 0.54)),
    ]
    cw, ch = 268, 258
    for i, (key, title_t, desc_t, rgb) in enumerate(styles):
        x = 34 + i * (cw + 18)
        y = 110
        col = tuple(int(c * 255) for c in rgb)
        d.rounded_rectangle((x, y, x + cw, y + ch), radius=12, fill=(18, 22, 34, 255), outline=(col[0], col[1], col[2], 150), width=2)
        d.rounded_rectangle((x + 12, y + 12, x + cw - 12, y + 184), radius=8, fill=(8, 10, 16, 255))
        ring_im = tint(textures[key][1], rgb).resize((148, 148), Image.LANCZOS)
        sheet.alpha_composite(ring_im, (x + (cw - 148) // 2, y + 24))
        # Tiny cursor pointer in center
        cx, cy = x + cw // 2, y + 98
        d.polygon([(cx, cy), (cx + 15, cy + 12), (cx + 7, cy + 13), (cx + 10, cy + 21), (cx + 5, cy + 22), (cx + 2, cy + 14), (cx, cy + 19)], fill=(235, 240, 250, 230), outline=(20, 24, 34, 255))
        d.text((x + 16, y + 194), title_t, font=f_card, fill=(col[0], col[1], col[2], 255))
        d.text((x + 16, y + 220), desc_t, font=f_desc, fill=(205, 214, 230, 255))

    # Row 2: All 9 Class Auto Presets + Active Proc Flare Demo!
    d.text((38, 396), "Sinifa Gore Otomatik Temalar (Class Auto Presets — Oyuncu Istedigi Stili & Rengi Secebilir)", font=f_card, fill=(140, 218, 255, 255))
    classes = [
        ("MAGE",    "rune_ring", (0.41, 0.80, 0.94), "Arcane Rune"),
        ("WARRIOR", "reticle",   (0.88, 0.68, 0.36), "Blade Reticle"),
        ("ROGUE",   "crescent",  (1.00, 0.92, 0.35), "Twin Crescent"),
        ("WARLOCK", "rune_ring", (0.72, 0.38, 1.00), "Fel Sigil"),
        ("PRIEST",  "halo",      (1.00, 0.96, 0.78), "Holy Halo"),
        ("DRUID",   "crescent",  (1.00, 0.56, 0.14), "Wild Crescent"),
        ("SHAMAN",  "rune_ring", (0.20, 0.68, 1.00), "Storm Ring"),
        ("PALADIN", "halo",      (1.00, 0.78, 0.45), "Divine Halo"),
        ("HUNTER",  "reticle",   (0.58, 0.88, 0.38), "Hunter Reticle"),
    ]
    bw, bh = 148, 168
    for i, (cls_name, skey, rgb, sub_l) in enumerate(classes):
        x = 34 + i * (bw + 10)
        y = 432
        col = tuple(int(c * 255) for c in rgb)
        d.rounded_rectangle((x, y, x + bw, y + bh), radius=10, fill=(18, 22, 34, 255), outline=(col[0], col[1], col[2], 145), width=2)
        d.rounded_rectangle((x + 8, y + 8, x + bw - 8, y + 114), radius=7, fill=(8, 10, 16, 255))
        ring_im = tint(textures[skey][1], rgb).resize((94, 94), Image.LANCZOS)
        sheet.alpha_composite(ring_im, (x + (bw - 94) // 2, y + 14))
        d.text((x + 12, y + 122), cls_name, font=f_card, fill=(col[0], col[1], col[2], 255))
        d.text((x + 12, y + 144), sub_l, font=f_desc, fill=(195, 206, 224, 255))

    # Row 3: Dynamic Proc Reaction Demo Banner
    by = 626
    d.rounded_rectangle((34, by, pw - 34, 792), radius=12, fill=(16, 20, 32, 255), outline=(252, 204, 88, 160), width=2)
    d.text((56, by + 16), "Dinamik Proc Tepkisi (Mouse HUD + Aktif Proc + GCD Halkasi)", font=f_card, fill=(252, 218, 120, 255))
    d.text((56, by + 48), "- Normal durumda sectiginiz sinif rengi ve stille yumusakca doner (veya yalnizca savasta gorunur).", font=f_sub, fill=(210, 218, 232, 255))
    d.text((56, by + 76), "- Hot Streak, Fingers of Frost, Overpower veya Execute tetiklendiginde imlec halkasi aninda proc rengine parlar!", font=f_sub, fill=(210, 218, 232, 255))
    d.text((56, by + 104), "- Istege bagli olarak imlecin hemen yaninda aktif proc ikonu + geri sayim (4.2s) ve ic GCD/Cast halkasi gorunur.", font=f_sub, fill=(210, 218, 232, 255))

    # Right side mini live proc cursor demo inside banner
    dx0, dy0 = 1110, by + 22
    d.rounded_rectangle((dx0, dy0, dx0 + 310, dy0 + 122), radius=10, fill=(8, 10, 16, 255), outline=(255, 130, 45, 200), width=2)
    demo_ring = tint(textures["crescent"][1], (1.0, 0.45, 0.12)).resize((104, 104), Image.LANCZOS)
    demo_sweep = tint(textures["sweep"][1], (0.50, 0.90, 1.0)).resize((88, 88), Image.LANCZOS)
    sheet.alpha_composite(demo_ring, (dx0 + 22, dy0 + 9))
    sheet.alpha_composite(demo_sweep, (dx0 + 30, dy0 + 17))
    # Mini proc badge beside cursor
    d.rounded_rectangle((dx0 + 132, dy0 + 28, dx0 + 292, dy0 + 92), radius=8, fill=(26, 20, 18, 240), outline=(255, 130, 45, 240), width=2)
    d.text((dx0 + 144, dy0 + 36), "HOT STREAK", font=f_card, fill=(255, 150, 65, 255))
    d.text((dx0 + 144, dy0 + 62), "4.2s   [Q]", font=f_sub, fill=(255, 242, 200, 255))

    out_png = os.path.join(MEDIA, "cursor_hud_preview.png")
    sheet.convert("RGB").save(out_png, optimize=True)
    print("cursor preview ok:", out_png)


if __name__ == "__main__":
    build_all()
