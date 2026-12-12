"""Generates supersampled power-of-two 32-bit BGRA .tga Mouse Cursor HUD textures
(12 center/ring styles + 1 sweep mask + 10 comet/sparkle trail particles = 23 TGAs)
plus a rich visual preview sheet for Spell Forever.

    python tools/make_cursor_hud.py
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


def to_white_rgba(core, body, halo, out_sz=128, dark_rim=None):
    """Neutral white-luminance RGBA so SetVertexColor tints cleanly to any class/proc/rainbow color."""
    if dark_rim is not None:
        a_glow = np.clip(halo * 0.55 + body * 0.92 + core, 0.0, 1.0)
        a_total = np.clip(np.maximum(a_glow, dark_rim * 0.78), 0.0, 1.0)
        lum = np.where(a_total > 0.001, np.clip((halo * 0.55 + body * 0.95 + core * 1.15) / np.maximum(a_total, 0.05), 0.0, 1.0), 0.0)
        lum = np.where(a_glow > 0.35, np.clip(0.75 + 0.25 * core, 0.0, 1.0), lum * 0.7)
        rgba = np.stack([lum * 255, lum * 255, lum * 255, a_total * 255], axis=-1)
    else:
        alpha = np.clip(halo * 0.58 + body * 0.94 + core, 0.0, 1.0)
        lum = np.clip(0.68 + 0.32 * body + 0.48 * core, 0.0, 1.0)
        rgba = np.stack([lum * 255, lum * 255, lum * 255, alpha * 255], axis=-1)
    return Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8), "RGBA").resize((out_sz, out_sz), Image.LANCZOS)


# =============================================================================================
# 12 CENTER / RING CURSOR HUD GEOMETRIES (128x128)

def make_rune_ring():
    nx, ny, r, th, edge = polar_grid()
    outer = np.exp(-(((r - 0.76) / 0.030) ** 2))
    inner = np.exp(-(((r - 0.58) / 0.020) ** 2)) * 0.78
    band = np.exp(-(((r - 0.67) / 0.042) ** 2))
    dashes = (0.5 + 0.5 * np.cos(th * 16.0)) ** 3 * band * 0.80
    nodes = np.zeros_like(r)
    for i in range(8):
        a = i * math.pi / 4.0
        px, py = 0.76 * math.cos(a), 0.76 * math.sin(a)
        sz = 0.095 if i % 2 == 0 else 0.058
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
    nx, ny, r, th, edge = polar_grid()
    quad = np.abs(np.sin(2.0 * th))
    arc_mask = np.clip((quad - 0.28) / 0.14, 0.0, 1.0)
    ring = np.exp(-(((r - 0.74) / 0.038) ** 2)) * arc_mask
    ring_core = np.exp(-(((r - 0.74) / 0.014) ** 2)) * arc_mask
    spikes = np.zeros_like(r)
    for a in (0.0, math.pi * 0.5, math.pi, -math.pi * 0.5):
        ca, sa = math.cos(a), math.sin(a)
        rx = nx * ca + ny * sa
        ry = -nx * sa + ny * ca
        in_len = (rx >= 0.44) & (rx <= 0.88)
        u = np.clip((rx - 0.44) / 0.44, 0.0, 1.0)
        half_w = 0.012 + 0.045 * np.sin(u * math.pi)
        sp = np.exp(-((ry / np.maximum(half_w, 0.008)) ** 2)) * np.sin(u * math.pi) * in_len
        spikes = np.maximum(spikes, sp)
    inner = np.exp(-(((r - 0.34) / 0.016) ** 2)) * 0.55
    core = np.clip(ring_core + spikes * 0.9, 0.0, 1.0) * edge
    body = np.clip(ring + spikes + inner, 0.0, 1.0) * edge
    halo = (np.exp(-(((r - 0.74) / 0.11) ** 2)) * arc_mask + spikes * 0.5) * 0.65 * edge
    return to_white_rgba(core, body, halo)


def make_halo():
    nx, ny, r, th, edge = polar_grid()
    core = np.exp(-(((r - 0.72) / 0.022) ** 2)) * edge
    body = np.exp(-(((r - 0.72) / 0.058) ** 2)) * edge
    halo = np.exp(-(((r - 0.72) / 0.165) ** 2)) * 0.85 * edge
    return to_white_rgba(core, body, halo)


def make_crescent():
    nx, ny, r, th, edge = polar_grid()
    d1 = np.abs(np.arctan2(np.sin(th), np.cos(th)))
    d2 = np.abs(np.arctan2(np.sin(th - math.pi), np.cos(th - math.pi)))
    ang = np.minimum(d1, d2)
    u = np.clip(1.0 - ang / 1.18, 0.0, 1.0)
    taper = (u ** 0.7) * np.sin(u * math.pi * 0.5)
    r_target = 0.70 + 0.08 * (1.0 - u) ** 2
    thick = np.maximum(0.085 * taper, 0.008)
    dist = np.abs(r - r_target)
    body = np.exp(-((dist / thick) ** 2)) * (u > 0.01) * (0.4 + 0.6 * taper)
    core = np.exp(-((dist / np.maximum(thick * 0.34, 0.005)) ** 2)) * taper
    trail = np.exp(-(((r - (r_target - 0.085)) / np.maximum(0.032 * taper, 0.006)) ** 2)) * (taper ** 1.3) * 0.75
    halo = np.exp(-((dist / np.maximum(thick * 2.3, 0.04)) ** 2)) * (u ** 0.5) * 0.72
    return to_white_rgba(core * edge, np.clip(body + trail, 0.0, 1.0) * edge, halo * edge)


def make_minimal():
    nx, ny, r, th, edge = polar_grid()
    core = np.exp(-(((r - 0.74) / 0.024) ** 2)) * edge
    body = np.exp(-(((r - 0.74) / 0.038) ** 2)) * edge
    halo = np.exp(-(((r - 0.74) / 0.080) ** 2)) * 0.35 * edge
    dark = np.exp(-(((r - 0.74) / 0.072) ** 2)) * edge
    return to_white_rgba(core, body, halo, dark_rim=dark)


def make_comet_star():
    """Radiant 4-point shooting-star starburst with twinkling diagonal glints & celestial halo!"""
    nx, ny, r, th, edge = polar_grid()
    # Long crisp 4-point primary rays
    rx = np.exp(-((ny / np.maximum(0.024 * np.clip(1.0 - np.abs(nx) * 0.95, 0.08, 1.0), 0.004)) ** 2)) * np.exp(-((nx / 0.48) ** 2))
    ry = np.exp(-((nx / np.maximum(0.024 * np.clip(1.0 - np.abs(ny) * 0.95, 0.08, 1.0), 0.004)) ** 2)) * np.exp(-((ny / 0.48) ** 2))
    # Secondary 45-deg diagonal sparkles
    d1 = (nx + ny) * 0.7071
    d2 = (nx - ny) * 0.7071
    da = np.exp(-((d2 / 0.022) ** 2)) * np.exp(-((d1 / 0.25) ** 2)) * 0.75
    db = np.exp(-((d1 / 0.022) ** 2)) * np.exp(-((d2 / 0.25) ** 2)) * 0.75
    # Hot incandescent star center + subtle outer stardust halo
    orb = np.exp(-((r / 0.16) ** 2))
    outer_ring = np.exp(-(((r - 0.76) / 0.025) ** 2)) * (0.45 + 0.55 * (np.cos(th * 4.0) ** 2)) * 0.55
    core = np.clip(orb + (rx + ry) * 0.9, 0.0, 1.0) * edge
    body = np.clip(orb + rx + ry + da + db + outer_ring, 0.0, 1.0) * edge
    halo = (np.exp(-((r / 0.42) ** 2)) * 0.92 + np.exp(-(((r - 0.74) / 0.12) ** 2)) * 0.35) * edge
    return to_white_rgba(core, body, halo)


def make_nova_flare():
    """Brilliant 8-ray supernova starburst with orbiting celestial corona."""
    nx, ny, r, th, edge = polar_grid()
    rays8 = (np.abs(np.cos(th * 4.0)) ** 10) * np.exp(-((r / 0.62) ** 2))
    rays4 = (np.abs(np.cos(th * 2.0)) ** 18) * np.exp(-((r / 0.85) ** 2))
    orb = np.exp(-((r / 0.18) ** 2))
    corona = np.exp(-(((r - 0.56) / 0.045) ** 2)) * (0.55 + 0.45 * np.cos(th * 8.0)) * 0.72
    core = np.clip(orb + rays4 * 0.95, 0.0, 1.0) * edge
    body = np.clip(orb + rays4 + rays8 * 0.8 + corona, 0.0, 1.0) * edge
    halo = np.exp(-((r / 0.48) ** 2)) * 0.88 * edge
    return to_white_rgba(core, body, halo)


def make_frost_flake():
    """Intricate 6-point crystalline glacial snowflake & frost hexagram."""
    nx, ny, r, th, edge = polar_grid()
    arms = np.zeros_like(r)
    for i in range(6):
        a = i * math.pi / 3.0
        ca, sa = math.cos(a), math.sin(a)
        rx = nx * ca + ny * sa
        ry = -nx * sa + ny * ca
        main = np.exp(-((ry / 0.026) ** 2)) * ((rx >= 0.0) & (rx <= 0.86)) * np.clip((0.90 - rx) / 0.25, 0.0, 1.0)
        # Twin frost chevron branches along each arm
        b1 = np.exp(-(((np.abs(ry) - (rx - 0.38) * 0.65) / 0.022) ** 2)) * ((rx >= 0.36) & (rx <= 0.66))
        b2 = np.exp(-(((np.abs(ry) - (rx - 0.58) * 0.65) / 0.018) ** 2)) * ((rx >= 0.56) & (rx <= 0.78))
        arms = np.maximum(arms, np.clip(main + b1 * 0.85 + b2 * 0.75, 0.0, 1.0))
    hex_r = 0.26 / np.maximum(np.cos(((th + math.pi / 6.0) % (math.pi / 3.0)) - math.pi / 6.0), 0.2)
    hex_ring = np.exp(-(((r - hex_r) / 0.025) ** 2)) * 0.85
    center = np.exp(-((r / 0.10) ** 2))
    core = np.clip(center + arms * 0.85, 0.0, 1.0) * edge
    body = np.clip(center + arms + hex_ring, 0.0, 1.0) * edge
    halo = np.exp(-((r / 0.56) ** 2)) * 0.60 * edge
    return to_white_rgba(core, body, halo)


def make_phoenix_sun():
    """Swirling 6-flame solar phoenix corona vortex."""
    nx, ny, r, th, edge = polar_grid()
    swirl = th + 1.45 * (r ** 1.15)
    flames = (0.5 + 0.5 * np.cos(swirl * 6.0)) ** 3.2
    ring = np.exp(-(((r - 0.60) / 0.16) ** 2)) * flames
    inner = np.exp(-(((r - 0.38) / 0.032) ** 2)) * 0.92
    ember_ring = np.exp(-(((r - 0.78) / 0.055) ** 2)) * ((0.5 + 0.5 * np.cos(swirl * 6.0 - 0.5)) ** 5) * 0.85
    core = np.clip(inner + ring * 0.85, 0.0, 1.0) * edge
    body = np.clip(inner + ring + ember_ring, 0.0, 1.0) * edge
    halo = np.exp(-(((r - 0.56) / 0.22) ** 2)) * 0.72 * edge
    return to_white_rgba(core, body, halo)


def make_void_vortex():
    """Hypnotic 3-arm cosmic void galaxy spiral with glowing singularity rim."""
    nx, ny, r, th, edge = polar_grid()
    spiral = th + 3.2 * (r ** 0.85)
    arms = (0.5 + 0.5 * np.cos(spiral * 3.0)) ** 4.0
    env = np.exp(-(((r - 0.48) / 0.28) ** 2)) * np.clip((r - 0.12) / 0.14, 0.0, 1.0)
    horizon = np.exp(-(((r - 0.24) / 0.035) ** 2)) * 0.95
    core = np.clip(horizon + arms * env * 0.9, 0.0, 1.0) * edge
    body = np.clip(horizon + arms * env * 1.15, 0.0, 1.0) * edge
    halo = (np.exp(-(((r - 0.46) / 0.24) ** 2)) * (0.45 + 0.55 * arms) * 0.72) * edge
    return to_white_rgba(core, body, halo)


def make_hex_sigil():
    """Dalaran sacred 6-pointed arcane hexagram inside double runic ring."""
    nx, ny, r, th, edge = polar_grid()
    outer = np.exp(-(((r - 0.80) / 0.026) ** 2))
    inner = np.exp(-(((r - 0.68) / 0.018) ** 2)) * 0.72
    # Two overlapping equilateral triangles
    tri = np.zeros_like(r)
    for phase in (0.0, math.pi / 3.0):
        for k in range(3):
            a = phase + k * (2.0 * math.pi / 3.0)
            ca, sa = math.cos(a), math.sin(a)
            d = nx * ca + ny * sa
            t = -nx * sa + ny * ca
            line = np.exp(-(((d - 0.34) / 0.022) ** 2)) * (np.abs(t) <= 0.60)
            tri = np.maximum(tri, line)
    core = np.clip(np.exp(-(((r - 0.80) / 0.012) ** 2)) + tri * 0.9, 0.0, 1.0) * edge
    body = np.clip(outer + inner + tri, 0.0, 1.0) * edge
    halo = (np.exp(-(((r - 0.74) / 0.12) ** 2)) + tri * 0.45) * 0.60 * edge
    return to_white_rgba(core, body, halo)


def make_dragon_orb():
    """Glowing spectral orb with twin tilted orbital energy ribbons."""
    nx, ny, r, th, edge = polar_grid()
    orb = np.exp(-((r / 0.20) ** 2))
    # Two crossed elliptical orbital rings
    rib = np.zeros_like(r)
    for ang in (0.48, -0.48):
        ca, sa = math.cos(ang), math.sin(ang)
        rx = nx * ca + ny * sa
        ry = -nx * sa + ny * ca
        er = np.hypot(rx / 0.82, ry / 0.34)
        rib = np.maximum(rib, np.exp(-(((er - 1.0) / 0.075) ** 2)))
    core = np.clip(orb + rib * 0.85, 0.0, 1.0) * edge
    body = np.clip(orb + rib, 0.0, 1.0) * edge
    halo = (np.exp(-((r / 0.36) ** 2)) * 0.82 + rib * 0.55) * edge
    return to_white_rgba(core, body, halo)


def make_sweep():
    """Solid crisp ring mask for WoW CooldownFrame SetSwipeTexture (GCD / Cast sweep)."""
    nx, ny, r, th, edge = polar_grid()
    ring = np.clip(1.0 - np.abs(r - 0.54) / 0.085, 0.0, 1.0)
    ring = np.power(ring, 0.6) * edge
    rgba = np.stack([np.full_like(ring, 255), np.full_like(ring, 255), np.full_like(ring, 255), ring * 255], axis=-1)
    return Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8), "RGBA").resize((128, 128), Image.LANCZOS)


# =============================================================================================
# 10 COMET / SPARKLE TRAIL PARTICLE TEXTURES (64x64)

def make_p_star():
    """Crisp 4-point twinkling comet star sparkle."""
    nx, ny, r, th, edge = polar_grid(256)
    rx = np.exp(-((ny / 0.055) ** 2)) * np.exp(-((nx / 0.56) ** 2))
    ry = np.exp(-((nx / 0.055) ** 2)) * np.exp(-((ny / 0.56) ** 2))
    c = np.exp(-((r / 0.22) ** 2))
    return to_white_rgba(np.clip(c + (rx + ry) * 0.85, 0, 1) * edge, np.clip(c + rx + ry, 0, 1) * edge, np.exp(-((r / 0.52) ** 2)) * 0.85 * edge, out_sz=64)


def make_p_dust():
    """Scattered cluster of tiny magical fairy sparkles."""
    nx, ny, r, th, edge = polar_grid(256)
    pts = [(0.0, 0.0, 0.24), (-0.42, 0.34, 0.14), (0.45, -0.26, 0.15), (0.24, 0.48, 0.12), (-0.36, -0.44, 0.13)]
    body = np.zeros_like(r)
    for px, py, sz in pts:
        dx, dy = nx - px, ny - py
        dr = np.hypot(dx, dy)
        sp = np.exp(-((dr / sz) ** 2)) + np.exp(-((dy / (sz * 0.28)) ** 2)) * np.exp(-((dx / (sz * 1.9)) ** 2)) * 0.8 + np.exp(-((dx / (sz * 0.28)) ** 2)) * np.exp(-((dy / (sz * 1.9)) ** 2)) * 0.8
        body = np.maximum(body, np.clip(sp, 0, 1))
    return to_white_rgba(body * 0.9 * edge, body * edge, np.exp(-((r / 0.62) ** 2)) * 0.55 * edge, out_sz=64)


def make_p_ember():
    """Teardrop fire flame wisp / phoenix ember."""
    nx, ny, r, th, edge = polar_grid(256)
    # Tapered teardrop pointing upward
    y_shift = ny + 0.14
    w = np.clip(0.38 * (1.0 - np.clip((y_shift + 0.45) / 1.25, 0, 1)) ** 0.7 + 0.06, 0.05, 0.45)
    flame = np.exp(-(((nx / w) ** 2) + ((y_shift / 0.52) ** 2)))
    core = np.exp(-(((nx / (w * 0.5)) ** 2) + (((ny + 0.22) / 0.28) ** 2)))
    return to_white_rgba(core * edge, flame * edge, np.exp(-((r / 0.58) ** 2)) * 0.72 * edge, out_sz=64)


def make_p_crystal():
    """Sharp 6-point diamond ice shard / frost crystal."""
    nx, ny, r, th, edge = polar_grid(256)
    shard = np.clip(1.0 - (np.abs(nx) / 0.44 + np.abs(ny) / 0.78), 0, 1) ** 0.75
    rays = (np.abs(np.cos(th * 3.0)) ** 8) * np.exp(-((r / 0.65) ** 2)) * 0.75
    core = np.clip(1.0 - (np.abs(nx) / 0.22 + np.abs(ny) / 0.42), 0, 1)
    return to_white_rgba(core * edge, np.clip(shard + rays, 0, 1) * edge, np.exp(-((r / 0.55) ** 2)) * 0.68 * edge, out_sz=64)


def make_p_orb():
    """Luminous soft arcane mana orb with crisp energy rim."""
    nx, ny, r, th, edge = polar_grid(256)
    core = np.exp(-((r / 0.26) ** 2))
    ring = np.exp(-(((r - 0.54) / 0.08) ** 2)) * 0.85
    body = np.clip(core + ring, 0, 1)
    halo = np.exp(-((r / 0.62) ** 2)) * 0.78
    return to_white_rgba(core * edge, body * edge, halo * edge, out_sz=64)


def make_p_bolt():
    """Jagged storm lightning spark arc."""
    nx, ny, r, th, edge = polar_grid(256)
    # Zigzag bolt center curve x = 0.22 * sin(ny * 7)
    x_curve = 0.24 * np.sin(ny * 6.5) * np.clip(1.0 - np.abs(ny), 0, 1)
    dist = np.abs(nx - x_curve)
    bolt = np.exp(-((dist / 0.075) ** 2)) * np.exp(-((ny / 0.65) ** 2))
    spark2 = np.exp(-(((np.abs(ny - 0.15) + np.abs(nx - 0.25) * 0.5) / 0.14) ** 2)) * 0.6
    core = np.exp(-((dist / 0.032) ** 2)) * np.exp(-((ny / 0.60) ** 2))
    return to_white_rgba(core * edge, np.clip(bolt + spark2, 0, 1) * edge, np.exp(-((r / 0.56) ** 2)) * 0.72 * edge, out_sz=64)


def make_p_wisp():
    """Swirling void / cosmic smoke vortex mote."""
    nx, ny, r, th, edge = polar_grid(256)
    sw = (0.5 + 0.5 * np.cos((th + 2.6 * r) * 2.0)) ** 2.2
    wisp = np.exp(-(((r - 0.34) / 0.24) ** 2)) * sw + np.exp(-((r / 0.20) ** 2))
    return to_white_rgba(np.exp(-((r / 0.18) ** 2)) * edge, np.clip(wisp, 0, 1) * edge, np.exp(-((r / 0.64) ** 2)) * 0.76 * edge, out_sz=64)


def make_p_gleam():
    """Radiant holy golden cross gleam + halo ring."""
    nx, ny, r, th, edge = polar_grid(256)
    v = np.exp(-((nx / 0.06) ** 2)) * np.exp(-((ny / 0.78) ** 2))
    h = np.exp(-((ny / 0.06) ** 2)) * np.exp(-((nx / 0.54) ** 2))
    ring = np.exp(-(((r - 0.42) / 0.055) ** 2)) * 0.65
    core = np.exp(-((r / 0.20) ** 2))
    return to_white_rgba(np.clip(core + (v + h) * 0.85, 0, 1) * edge, np.clip(core + v + h + ring, 0, 1) * edge, np.exp(-((r / 0.56) ** 2)) * 0.80 * edge, out_sz=64)


def make_p_petal():
    """Graceful glowing nature leaf / spirit petal."""
    nx, ny, r, th, edge = polar_grid(256)
    # Tilted leaf shape
    ca, sa = math.cos(0.55), math.sin(0.55)
    rx = nx * ca + ny * sa
    ry = -nx * sa + ny * ca
    leaf_w = np.clip(0.36 * np.cos(np.clip(rx / 0.72, -1, 1) * math.pi * 0.5), 0.01, 0.36)
    leaf = np.exp(-((ry / leaf_w) ** 2)) * (np.abs(rx) < 0.72)
    vein = np.exp(-((ry / 0.032) ** 2)) * (np.abs(rx) < 0.66)
    return to_white_rgba(vein * edge, leaf * edge, np.exp(-((r / 0.58) ** 2)) * 0.62 * edge, out_sz=64)


def make_p_slash():
    """Razor crimson crescent spark / blood fury comet slash."""
    nx, ny, r, th, edge = polar_grid(256)
    ang = np.abs(np.arctan2(np.sin(th - 0.6), np.cos(th - 0.6)))
    u = np.clip(1.0 - ang / 1.35, 0, 1)
    arc = np.exp(-(((r - 0.48) / np.maximum(0.14 * u, 0.015)) ** 2)) * (u ** 0.8)
    core = np.exp(-(((r - 0.48) / np.maximum(0.05 * u, 0.01)) ** 2)) * u
    return to_white_rgba(core * edge, arc * edge, np.exp(-((r / 0.60) ** 2)) * 0.65 * edge, out_sz=64)


def tint(im, rgb):
    arr = np.asarray(im, dtype=np.float32)
    arr[..., 0] = np.clip(arr[..., 0] * rgb[0], 0, 255)
    arr[..., 1] = np.clip(arr[..., 1] * rgb[1], 0, 255)
    arr[..., 2] = np.clip(arr[..., 2] * rgb[2], 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def build_all():
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(MEDIA, exist_ok=True)

    center_textures = {
        "rune_ring":   ("Cursor_RuneRing.tga",   make_rune_ring()),
        "reticle":     ("Cursor_Reticle.tga",    make_reticle()),
        "halo":        ("Cursor_Halo.tga",       make_halo()),
        "crescent":    ("Cursor_Crescent.tga",   make_crescent()),
        "minimal":     ("Cursor_Minimal.tga",    make_minimal()),
        "comet_star":  ("Cursor_CometStar.tga",  make_comet_star()),
        "nova_flare":  ("Cursor_NovaFlare.tga",  make_nova_flare()),
        "frost_flake": ("Cursor_FrostFlake.tga", make_frost_flake()),
        "phoenix_sun": ("Cursor_PhoenixSun.tga", make_phoenix_sun()),
        "void_vortex": ("Cursor_VoidVortex.tga", make_void_vortex()),
        "hex_sigil":   ("Cursor_HexSigil.tga",   make_hex_sigil()),
        "dragon_orb":  ("Cursor_DragonOrb.tga",  make_dragon_orb()),
        "sweep":       ("Cursor_Sweep.tga",      make_sweep()),
    }
    particle_textures = {
        "star":    ("Particle_Star.tga",    make_p_star()),
        "dust":    ("Particle_Dust.tga",    make_p_dust()),
        "ember":   ("Particle_Ember.tga",   make_p_ember()),
        "crystal": ("Particle_Crystal.tga", make_p_crystal()),
        "orb":     ("Particle_Orb.tga",     make_p_orb()),
        "bolt":    ("Particle_Bolt.tga",    make_p_bolt()),
        "wisp":    ("Particle_Wisp.tga",    make_p_wisp()),
        "gleam":   ("Particle_Gleam.tga",   make_p_gleam()),
        "petal":   ("Particle_Petal.tga",   make_p_petal()),
        "slash":   ("Particle_Slash.tga",   make_p_slash()),
    }

    for fname, im in list(center_textures.values()) + list(particle_textures.values()):
        write_tga(os.path.join(OUT_DIR, fname), im)
        print(f"Cursor TGA ok: {fname}")

    # ---------------- Expanded Preview Sheet: 12 Center Styles + 10 Comet Sparkle Trails ----------------
    pw, ph = 1520, 960
    sheet = Image.new("RGBA", (pw, ph), (10, 12, 20, 255))
    d = ImageDraw.Draw(sheet)
    f_title = load_font("FELIXTI.TTF", 30)
    f_sub = load_font("segoeui.ttf", 15)
    f_card = load_font("segoeuib.ttf", 15)
    f_desc = load_font("segoeui.ttf", 12)

    d.text((34, 20), "SPELL FOREVER  -  MOUSE HUD & COMET SPARKLE STUDIO (12 CORES + 11 TRAILS)", font=f_title, fill=(252, 218, 120, 255))
    d.text((36, 58), "12 selectable cursor ring/sparkle cores + 11 Comet / Shooting Star particle trails + Rainbow Prism + Proc Flare + GCD Sweep", font=f_sub, fill=(175, 192, 218, 255))

    center_cards = [
        ("comet_star",  "Comet Starburst",   (0.55, 0.92, 1.00)),
        ("nova_flare",  "Supernova Flare",   (1.00, 0.86, 0.36)),
        ("rune_ring",   "Arcane Rune Ring",  (0.88, 0.46, 1.00)),
        ("reticle",     "Combat Reticle",    (1.00, 0.72, 0.22)),
        ("crescent",    "Twin Crescent",     (1.00, 0.44, 0.14)),
        ("halo",        "Luminous Halo",     (1.00, 0.94, 0.62)),
        ("minimal",     "Minimal Ring",      (0.32, 0.96, 0.50)),
        ("frost_flake", "Glacial Snowflake", (0.28, 0.90, 1.00)),
        ("phoenix_sun", "Solar Phoenix",     (1.00, 0.42, 0.12)),
        ("void_vortex", "Cosmic Void Spiral",(0.68, 0.32, 1.00)),
        ("hex_sigil",   "Dalaran Hex Sigil", (0.86, 0.56, 1.00)),
        ("dragon_orb",  "Spectral Orb",      (0.34, 0.84, 1.00)),
    ]
    d.text((36, 94), "12 Center Core & Ring Geometries (+ Auto by Class & Trail-Only Mode)", font=f_card, fill=(140, 218, 255, 255))
    cw, ch = 232, 196
    for i, (key, name_t, rgb) in enumerate(center_cards):
        col_i = i % 6
        row_i = i // 6
        x = 34 + col_i * (cw + 12)
        y = 122 + row_i * (ch + 12)
        col = tuple(int(c * 255) for c in rgb)
        d.rounded_rectangle((x, y, x + cw, y + ch), radius=10, fill=(18, 22, 34, 255), outline=(col[0], col[1], col[2], 145), width=2)
        d.rounded_rectangle((x + 10, y + 10, x + cw - 10, y + 152), radius=8, fill=(8, 10, 16, 255))
        im_r = tint(center_textures[key][1], rgb).resize((124, 124), Image.LANCZOS)
        sheet.alpha_composite(im_r, (x + (cw - 124) // 2, y + 18))
        d.text((x + 14, y + 162), name_t, font=f_card, fill=(col[0], col[1], col[2], 255))

    # Comet / Sparkle Trail showcase row!
    d.text((36, 550), "11 Comet & Shooting Star Sparkle Trails (Follows Mouse Movement Like a Glowing Comet!)", font=f_card, fill=(252, 218, 120, 255))
    trails = [
        ("star",    "Starlight Comet",  [(0.55, 0.92, 1.0), (0.85, 0.95, 1.0)]),
        ("dust",    "Fairy Stardust",   [(0.95, 0.72, 1.0), (0.60, 0.90, 1.0)]),
        ("star",    "Rainbow Prism",    [(1.0, 0.30, 0.35), (1.0, 0.85, 0.20), (0.25, 0.95, 0.55), (0.35, 0.65, 1.0), (0.88, 0.35, 1.0)]),
        ("ember",   "Phoenix Flame",    [(1.0, 0.42, 0.10), (1.0, 0.82, 0.22)]),
        ("crystal", "Frost Crystals",   [(0.28, 0.90, 1.0), (0.72, 0.96, 1.0)]),
        ("orb",     "Arcane Orbs",      [(0.88, 0.46, 1.0), (0.58, 0.78, 1.0)]),
        ("bolt",    "Storm Lightning",  [(0.32, 0.82, 1.0), (0.82, 0.95, 1.0)]),
        ("wisp",    "Void Rift Wisps",  [(0.58, 0.24, 0.96), (0.86, 0.44, 1.0)]),
        ("gleam",   "Seraphim Gleam",   [(1.0, 0.94, 0.58), (1.0, 0.80, 0.32)]),
        ("petal",   "Emerald Spirit",   [(0.28, 0.96, 0.48), (0.65, 1.0, 0.42)]),
    ]
    tw, th = 280, 170
    for i, (pkey, tname, palette) in enumerate(trails):
        col_i = i % 5
        row_i = i // 5
        x = 34 + col_i * (tw + 13)
        y = 582 + row_i * (th + 14)
        c0 = tuple(int(c * 255) for c in palette[0])
        d.rounded_rectangle((x, y, x + tw, y + th), radius=10, fill=(18, 22, 34, 255), outline=(c0[0], c0[1], c0[2], 145), width=2)
        d.rounded_rectangle((x + 10, y + 10, x + tw - 10, y + 128), radius=8, fill=(8, 10, 16, 255))
        # Draw simulated curved comet tail from bottom-left to top-right!
        p_im = particle_textures[pkey][1]
        for step in range(14):
            u = step / 13.0
            px = int(x + 34 + u * (tw - 88))
            py = int(y + 102 - (u ** 1.15) * 62 + math.sin(u * 4.5) * 6)
            psz = max(12, int(14 + u * 34))
            rgb = palette[step % len(palette)]
            pi = tint(p_im, rgb).resize((psz, psz), Image.LANCZOS)
            # Fade older particles
            arr = np.asarray(pi, dtype=np.float32)
            arr[..., 3] = arr[..., 3] * (0.22 + 0.78 * (u ** 1.2))
            pi = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
            sheet.alpha_composite(pi, (px - psz // 2, py - psz // 2))
        d.text((x + 14, y + 138), tname, font=f_card, fill=(c0[0], c0[1], c0[2], 255))

    out_png = os.path.join(MEDIA, "cursor_hud_preview.png")
    sheet.convert("RGB").save(out_png, optimize=True)
    print("cursor preview ok:", out_png)


if __name__ == "__main__":
    build_all()
