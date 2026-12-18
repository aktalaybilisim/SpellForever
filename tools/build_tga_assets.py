"""Converts all 20 hand-painted Warcraft-style Spell Forever overlay master artworks
into WoW-ready power-of-two 32-bit uncompressed BGRA .tga textures with clean
black-screen alpha extraction, plus generates visual showcase galleries.

    python tools/build_tga_assets.py

Outputs (SpellForever/Media/Overlays/):
    13 Vertical Side Arcs (256x512, mirrored automatically for Right):
      Arc_Fire, Arc_Frost, Arc_Arcane, Arc_Blade, Arc_Blood, Arc_Dagger,
      Arc_Shadow, Arc_FelFire, Arc_Holy, Arc_Nature, Arc_Feral, Arc_SolarLunar, Arc_Lightning
    7 Horizontal Top/Bottom Crowns (512x256, flipped automatically for Bottom):
      Crown_Frostfire, Crown_Frost, Crown_Fire, Crown_Arcane, Crown_Execute, Crown_Holy, Crown_Nature
    Showcase PNGs (media/):
      asset_gallery.png      all 20 overlays + logo + action button glows
      spec_sets_gallery.png  spec-themed visual sets for Mage & all 8 other classes
      ingame_mockups.png     simulated combat HUD composites
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_DIR = os.path.join(ROOT, "media", "raw_overlays")
OUT_DIR = os.path.join(ROOT, "SpellForever", "Media", "Overlays")
MEDIA = os.path.join(ROOT, "media")
FONTS = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts")

SOURCES = [
    # 13 Vertical Side Arcs (256x512)
    ("Arc_Fire",       "wow_fire_crescent_overlay_1797075055260.jpg",       (256, 512), "Mage Fire / Hot Streak",       (255, 130, 50)),
    ("Arc_Frost",      "frost_crescent_proc_overlay_1797075057879.jpg",     (256, 512), "Mage Frost / FoF",             (90, 220, 255)),
    ("Arc_Arcane",     "arcane_proc_crescent_left_1797075056131.jpg",       (256, 512), "Mage Arcane / Missiles",       (180, 120, 255)),
    ("Arc_Blade",      "wow_overpower_left_crescent_1797075055643.jpg",     (256, 512), "Warrior Arms / Overpower",     (255, 195, 65)),
    ("Arc_Blood",      "wow_warrior_fury_crescent_proc_1797078667354.jpg",  (256, 512), "Warrior Fury / Sudden Death",  (255, 72, 62)),
    ("Arc_Dagger",     "wow_rogue_assassination_overlay_1797078688678.jpg", (256, 512), "Rogue Venom / Riposte",        (240, 225, 80)),
    ("Arc_Shadow",     "wow_shadow_crescent_overlay_1797075068655.jpg",     (256, 512), "Warlock Affli / Nightfall",    (190, 95, 255)),
    ("Arc_FelFire",    "warlock_fel_fire_crescent_1797078668309.jpg",       (256, 512), "Warlock Destro / Fel Fire",    (115, 245, 75)),
    ("Arc_Holy",       "holy_wing_proc_left_crescent_1797075070531.jpg",    (256, 512), "Priest / Paladin Wings",       (255, 228, 125)),
    ("Arc_Nature",     "wow_sao_nature_storm_crescent_1797075069083.jpg",   (256, 512), "Druid Resto / Hunter",         (95, 240, 150)),
    ("Arc_Feral",      "feral_claw_proc_overlay_1797078687343.jpg",         (256, 512), "Druid Feral / BM Hunter",      (255, 165, 62)),
    ("Arc_SolarLunar", "wow_eclipse_crescent_overlay_1797078686834.jpg",    (256, 512), "Druid Balance / Eclipse",      (155, 200, 255)),
    ("Arc_Lightning",  "wow_shaman_maelstrom_crescent_1797078665945.jpg",   (256, 512), "Shaman Maelstrom / Ele",       (80, 190, 255)),
    # 10 Creative Horizontal Top/Bottom VFX (512x256, flipped automatically for Bottom)
    ("Crown_Frost",     "glacial_shatter_crest_vfx_pure_1797082306894.jpg",         (512, 256), "Glacial Shatter Crest",        (95, 225, 255)),
    ("Crown_Fire",      "phoenix_solar_wings_top_vfx_1797082286727.jpg",            (512, 256), "Phoenix Solar Wings",          (255, 130, 48)),
    ("Crown_Arcane",    "dalaran_astral_astrolabe_vfx_final_1797082332039.jpg",     (512, 256), "Dalaran Astral Astrolabe",     (185, 125, 255)),
    ("Crown_Frostfire", "frostfire_elemental_vortex_overlay_v2_1797082303943.jpg",  (512, 256), "Frostfire Elemental Vortex",   (130, 230, 255)),
    ("Crown_Execute",   "crimson_reaper_blades_vfx_1797082288175.jpg",              (512, 256), "Crimson Reaper Blades",        (255, 72, 65)),
    ("Crown_Holy",      "seraphim_sunburst_halo_vfx_1797082298312.jpg",             (512, 256), "Seraphim Sunburst Halo",       (255, 226, 118)),
    ("Crown_Nature",    "emerald_spirit_wind_top_vfx_1797082293775.jpg",            (512, 256), "Emerald Spirit Wind",          (105, 238, 135)),
    ("Crown_Void",      "cosmic_void_rift_eye_vfx_1797082296826.jpg",               (512, 256), "Cosmic Void Rift Eye",         (190, 95, 255)),
    ("Crown_Storm",     "maelstrom_lightning_arc_vfx_1797082288200.jpg",            (512, 256), "Maelstrom Lightning Arc",      (85, 195, 255)),
    ("Crown_Dragon",    "spectral_dragon_horns_sao_1797082297728.jpg",              (512, 256), "Spectral Dragon Horns",        (255, 145, 55)),
]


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


def boost_vibrancy(rgb, alpha, sat_boost=1.32, contrast=1.12, tint=None, tint_strength=0.0):
    """Enhances color saturation and contrast so overlays stay vivid over bright terrain (e.g. Tanaris sand)."""
    lum = (0.299 * rgb[..., 0] + 0.587 * rgb[..., 1] + 0.114 * rgb[..., 2])[..., None]
    out = lum + (rgb - lum) * sat_boost
    if tint is not None and tint_strength > 0:
        t = np.array(tint, dtype=np.float32).reshape((1, 1, 3))
        out = out * (1.0 - tint_strength) + (out * 0.55 + lum * 0.65) * t * tint_strength
    out = np.clip((out - 0.5) * contrast + 0.5, 0.0, 1.0)
    # Stronger core alpha so bright sky/sand does not wash out midtones
    alpha_out = np.clip(np.power(alpha, 0.72), 0.0, 1.0)
    return np.where(alpha_out[..., None] > 0.002, out, 0.0), alpha_out


def write_drain_masks():
    """Generates clean 64x64 soft-edge Mask_V.tga (vertical drain) and Mask_H.tga (horizontal drain)
    for Blizzard's native AuraContainer StatusBar + MaskTexture real-time countdown animation."""
    sz = 64
    yy, xx = np.mgrid[0:sz, 0:sz].astype(np.float32) / (sz - 1)
    # Vertical mask: soft fade on top/bottom edges so shrinking StatusBar drains smoothly without hard line
    mv = np.clip(yy / 0.14, 0.0, 1.0) * np.clip((1.0 - yy) / 0.06, 0.0, 1.0)
    mv_rgba = np.zeros((sz, sz, 4), dtype=np.uint8)
    mv_rgba[..., :3] = 255
    mv_rgba[..., 3] = np.clip(mv * 255.0, 0, 255).astype(np.uint8)
    write_tga(os.path.join(OUT_DIR, "Mask_V.tga"), Image.fromarray(mv_rgba, "RGBA"))

    # Horizontal mask: soft fade on left & right edges for symmetric crown draining
    mh = np.clip(xx / 0.12, 0.0, 1.0) * np.clip((1.0 - xx) / 0.12, 0.0, 1.0)
    mh_rgba = np.zeros((sz, sz, 4), dtype=np.uint8)
    mh_rgba[..., :3] = 255
    mh_rgba[..., 3] = np.clip(mh * 255.0, 0, 255).astype(np.uint8)
    write_tga(os.path.join(OUT_DIR, "Mask_H.tga"), Image.fromarray(mh_rgba, "RGBA"))

    # Soft dark obsidian capsule behind floating countdown timers so bold "12s" numerals pop over any terrain
    pw, ph = 128, 64
    py, px = np.mgrid[0:ph, 0:pw].astype(np.float32)
    nx = (px / (pw - 1)) * 2.0 - 1.0
    ny = (py / (ph - 1)) * 2.0 - 1.0
    d = np.power(np.abs(nx) ** 2.6 + np.abs(ny) ** 2.6, 1.0 / 2.6)
    body = np.clip((0.96 - d) / 0.32, 0.0, 1.0)
    body = body * body * (3.0 - 2.0 * body)
    rim = np.exp(-(((d - 0.76) / 0.08) ** 2)) * 0.24
    pill = np.zeros((ph, pw, 4), dtype=np.uint8)
    pill[..., 0] = np.clip(10 + rim * 210, 0, 255).astype(np.uint8)
    pill[..., 1] = np.clip(12 + rim * 180, 0, 255).astype(np.uint8)
    pill[..., 2] = np.clip(20 + rim * 120, 0, 255).astype(np.uint8)
    pill[..., 3] = np.clip(body * 210, 0, 255).astype(np.uint8)
    write_tga(os.path.join(OUT_DIR, "Timer_Pill.tga"), Image.fromarray(pill, "RGBA"))


def extract_black_keyed_rgba(img_rgb, target_size, name=""):
    arr = np.asarray(img_rgb.convert("RGB"), dtype=np.float32) / 255.0
    mx = np.max(arr, axis=-1)

    mask = mx > 0.045
    ys, xs = np.where(mask)
    if len(xs) > 0 and len(ys) > 0:
        h0, w0 = arr.shape[:2]
        pad_x = max(8, int((xs.max() - xs.min()) * 0.06))
        pad_y = max(8, int((ys.max() - ys.min()) * 0.06))
        x0 = max(0, int(xs.min()) - pad_x)
        y0 = max(0, int(ys.min()) - pad_y)
        x1 = min(w0, int(xs.max()) + pad_x + 1)
        y1 = min(h0, int(ys.max()) + pad_y + 1)
        arr = arr[y0:y1, x0:x1]
        mx = mx[y0:y1, x0:x1]

    alpha_raw = np.clip((mx - 0.03) / 0.36, 0.0, 1.0)
    alpha = np.power(alpha_raw, 0.78)

    denom = np.maximum(mx, 0.14)
    boost = np.minimum(1.0 / denom, 1.90)
    lift_w = np.clip((0.45 - mx) / 0.40, 0.0, 1.0) * 0.55
    rgb = np.clip(arr * (1.0 + lift_w[..., None] * (boost[..., None] - 1.0)), 0.0, 1.0)
    if "Frost" in name and "Frostfire" not in name:
        rgb, alpha = boost_vibrancy(rgb, alpha, sat_boost=1.65, contrast=1.18, tint=(0.30, 0.86, 1.00), tint_strength=0.42)
    elif "Holy" in name:
        rgb, alpha = boost_vibrancy(rgb, alpha, sat_boost=1.42, contrast=1.16, tint=(1.00, 0.86, 0.38), tint_strength=0.22)
    else:
        rgb, alpha = boost_vibrancy(rgb, alpha, sat_boost=1.28, contrast=1.12)

    rgba = np.concatenate([rgb * 255.0, alpha[..., None] * 255.0], axis=-1)
    cropped = Image.fromarray(np.clip(rgba, 0, 255).astype(np.uint8), "RGBA")

    tw, th = target_size
    inner_w = int(tw * 0.90)
    inner_h = int(th * 0.92)
    cw, ch = cropped.size
    scale = min(inner_w / cw, inner_h / ch)
    nw = max(2, int(round(cw * scale)))
    nh = max(2, int(round(ch * scale)))
    resized = cropped.resize((nw, nh), Image.LANCZOS)

    canvas = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    canvas.paste(resized, ((tw - nw) // 2, (th - nh) // 2), resized)

    c_arr = np.asarray(canvas, dtype=np.float32)
    yy, xx = np.mgrid[0:th, 0:tw].astype(np.float32)
    fx = np.clip(xx / 4.0, 0.0, 1.0) * np.clip((tw - 1 - xx) / 4.0, 0.0, 1.0)
    fy = np.clip(yy / 4.0, 0.0, 1.0) * np.clip((th - 1 - yy) / 4.0, 0.0, 1.0)
    c_arr[..., 3] *= fx * fy
    return Image.fromarray(np.clip(c_arr, 0, 255).astype(np.uint8), "RGBA")


def build_all():
    os.makedirs(OUT_DIR, exist_ok=True)
    os.makedirs(MEDIA, exist_ok=True)

    built = {}
    for name, fname, size, subtitle, accent in SOURCES:
        src = os.path.join(RAW_DIR, fname)
        if not os.path.exists(src):
            raise FileNotFoundError(f"Missing source art: {src}")
        with Image.open(src) as im:
            tex = extract_black_keyed_rgba(im, size, name)
        write_tga(os.path.join(OUT_DIR, name + ".tga"), tex)
        built[name] = (tex, subtitle, accent)
    write_drain_masks()
    print(f"TGA ok: {len(built)} hand-painted overlay textures + Mask_V/Mask_H written")

    f_title = load_font("FELIXTI.TTF", 34)
    f_sub = load_font("segoeui.ttf", 17)
    f_card = load_font("segoeuib.ttf", 16)
    f_desc = load_font("segoeui.ttf", 12)

    # ---------------- Gallery 1: Complete 23-Asset Custom VFX Catalog ----------------
    gw, gh = 1660, 1500
    gal = Image.new("RGBA", (gw, gh), (10, 12, 20, 255))
    d = ImageDraw.Draw(gal)
    d.text((34, 24), "SPELL FOREVER  -  23 CUSTOM VFX + 30 NATIVE BLIZZARD OVERLAYS", font=f_title, fill=(252, 218, 120, 255))
    d.text((36, 66), "13 Custom Side Arcs (256x512) + 10 Creative Top/Bottom VFX (512x256) + 30 Organic In-Game Blizzard Overlays", font=f_sub, fill=(175, 192, 218, 255))

    # Row 1 & Row 2: 13 Side Arcs (7 on row 1, 6 on row 2 + Logo/Glows tile!)
    side_keys = [s[0] for s in SOURCES if s[0].startswith("Arc_")]
    cw, ch, gap = 218, 344, 12
    for idx, key in enumerate(side_keys):
        tex, desc, accent = built[key]
        row = 0 if idx < 7 else 1
        col = idx if idx < 7 else (idx - 7)
        x = 30 + col * (cw + gap)
        y = 104 + row * (ch + 14)
        d.rounded_rectangle((x, y, x + cw, y + ch), radius=10, fill=(17, 21, 33, 255), outline=(accent[0], accent[1], accent[2], 145), width=2)
        d.rounded_rectangle((x + 8, y + 8, x + cw - 8, y + 286), radius=7, fill=(7, 9, 15, 255))
        gal.alpha_composite(tex.resize((134, 268), Image.LANCZOS), (x + (cw - 134) // 2, y + 12))
        d.text((x + 12, y + 294), key, font=f_card, fill=(accent[0], accent[1], accent[2], 255))
        d.text((x + 12, y + 318), desc[:28], font=f_desc, fill=(205, 214, 230, 255))

    # Slot 14 on Row 2 (rightmost): Logo + Button Glows
    lx = 30 + 6 * (cw + gap)
    ly = 104 + (ch + 14)
    d.rounded_rectangle((lx, ly, lx + cw, ly + ch), radius=10, fill=(17, 21, 33, 255), outline=(240, 196, 92, 165), width=2)
    logo_path = os.path.join(MEDIA, "SpellForever_logo-400.png")
    if os.path.exists(logo_path):
        gal.alpha_composite(Image.open(logo_path).convert("RGBA").resize((176, 176), Image.LANCZOS), (lx + (cw - 176) // 2, ly + 14))
    glows = os.path.join(ROOT, "tools", "gallery", "src")
    ants = Image.open(os.path.join(glows, "Glow_Ants.tga")).convert("RGBA").resize((76, 76), Image.LANCZOS)
    spark = Image.open(os.path.join(glows, "Glow_Spark.tga")).convert("RGBA").resize((64, 64), Image.LANCZOS)
    gal.alpha_composite(ants, (lx + 24, ly + 204))
    gal.alpha_composite(spark, (lx + 122, ly + 210))
    d.text((lx + 14, ly + 294), "Logo & Glows", font=f_card, fill=(252, 218, 120, 255))
    d.text((lx + 14, ly + 318), "Logo / Ants / Spark .tga", font=f_desc, fill=(205, 214, 230, 255))

    # Rows 3..5: 10 Creative Horizontal Top/Bottom VFX (4 + 4 + 2 + info panel)
    crown_keys = [s[0] for s in SOURCES if s[0].startswith("Crown_")]
    kw, kh = 388, 206
    for idx, key in enumerate(crown_keys):
        tex, desc, accent = built[key]
        row = idx // 4
        col = idx % 4
        x = 30 + col * (kw + 16)
        y = 824 + row * (kh + 14)
        d.rounded_rectangle((x, y, x + kw, y + kh), radius=10, fill=(17, 21, 33, 255), outline=(accent[0], accent[1], accent[2], 150), width=2)
        d.rounded_rectangle((x + 8, y + 8, x + kw - 8, y + 150), radius=7, fill=(7, 9, 15, 255))
        gal.alpha_composite(tex.resize((276, 138), Image.LANCZOS), (x + (kw - 276) // 2, y + 10))
        d.text((x + 14, y + 158), key + " (Top / Bottom)", font=f_card, fill=(accent[0], accent[1], accent[2], 255))
        d.text((x + 14, y + 182), desc, font=f_desc, fill=(205, 214, 230, 255))

    # Info panel spanning last 2 slots of row 5
    ix = 30 + 2 * (kw + 16)
    iy = 824 + 2 * (kh + 14)
    iw = kw * 2 + 16
    d.rounded_rectangle((ix, iy, ix + iw, iy + kh), radius=10, fill=(16, 22, 36, 255), outline=(120, 195, 255, 150), width=2)
    d.text((ix + 18, iy + 18), "30 Organik Oyun Ici Blizzard Overlay + 23 Ozel VFX", font=f_card, fill=(252, 218, 120, 255))
    d.text((ix + 18, iy + 50), "- WoW Forever 1.60'ta Blizzard'in kendi organik oyun ici efektleri varsayilan!", font=f_desc, fill=(130, 235, 175, 255))
    d.text((ix + 18, iy + 74), "- Gorsel Overlay Secici'de 4 sekme: Oyun Ici Yan (16), Oyun Ici Ust (14), Ozel Yan (13), Ozel Ust (10)", font=f_desc, fill=(210, 222, 240, 255))
    d.text((ix + 18, iy + 98), "- Her sinif istedigi efekti tek tikla herhangi bir buyuye atayabilir!", font=f_desc, fill=(210, 222, 240, 255))
    d.text((ix + 18, iy + 122), "- Yerel AuraContainer: 2->1 yukte solgun siluet, gercek zamanli erime, hedef Frostbite taci", font=f_desc, fill=(130, 215, 255, 255))
    d.text((ix + 18, iy + 146), "- Blizzard Cooldown Manager ikonlari otomatik gizlenir, sifir taint!", font=f_desc, fill=(130, 215, 255, 255))

    gal_path = os.path.join(MEDIA, "asset_gallery.png")
    gal.convert("RGB").save(gal_path, optimize=True)

    # ---------------- Gallery 2: Class & Spec Sets Showcase (12 Signature Pairs!) ----------------
    sw, sh = 1660, 1140
    ss = Image.new("RGBA", (sw, sh), (10, 12, 20, 255))
    sd = ImageDraw.Draw(ss)
    sd.text((34, 24), "SPELL FOREVER  -  CLASS & SPEC VISUAL SETS (1-CLICK THEMES)", font=f_title, fill=(252, 218, 120, 255))
    sd.text((36, 66), "Complete Left+Right Side Arcs + Top/Bottom Crown pairings tailored to every class & talent specialization", font=f_sub, fill=(175, 192, 218, 255))

    spec_cards = [
        ("MAGE - Frost Set",        "Fingers of Frost + Brain Freeze",  "Arc_Frost",      "Crown_Frost",     (95, 225, 255)),
        ("MAGE - Fire Set",         "Hot Streak + Impact / Firestarter","Arc_Fire",       "Crown_Fire",      (255, 130, 48)),
        ("MAGE - Arcane Set",       "Missile Barrage + Clearcasting",   "Arc_Arcane",     "Crown_Arcane",    (185, 125, 255)),
        ("MAGE - Frostfire Set",    "WoW Forever Hybrid Frostfire",     "Arc_Frost",      "Crown_Frostfire", (130, 230, 255)),
        ("WARRIOR - Arms Set",      "Overpower + Execute (<20%)",       "Arc_Blade",      "Crown_Execute",   (255, 195, 65)),
        ("WARRIOR - Fury Set",      "Sudden Death + Bloodsurge",        "Arc_Blood",      "Crown_Execute",   (255, 75, 65)),
        ("ROGUE - Venom / Combat",  "Riposte + 5 CP Finisher",          "Arc_Dagger",     "Crown_Execute",   (240, 225, 80)),
        ("WARLOCK - Affli / Destro","Shadow Trance + Fel Molten Core",  "Arc_FelFire",    "Crown_Fire",      (115, 245, 75)),
        ("PRIEST / PALADIN - Holy", "Surge of Light + Art of War",      "Arc_Holy",       "Crown_Holy",      (255, 226, 118)),
        ("DRUID - Balance Eclipse", "Lunar & Solar Eclipse",            "Arc_SolarLunar", "Crown_Arcane",    (155, 200, 255)),
        ("DRUID - Feral / Hunter",  "Predatory Swiftness + Omen",       "Arc_Feral",      "Crown_Nature",    (255, 165, 62)),
        ("SHAMAN - Enh / Ele",      "Maelstrom Weapon + Ele Focus",     "Arc_Lightning",  "Crown_Frostfire", (80, 190, 255)),
    ]

    pw, ph = 388, 326
    for idx, (title_t, sub_t, arc_k, crown_k, accent) in enumerate(spec_cards):
        col = idx % 4
        row = idx // 4
        x = 30 + col * (pw + 16)
        y = 104 + row * (ph + 16)
        panel = Image.new("RGBA", (pw, ph), (15, 19, 30, 255))
        pd = ImageDraw.Draw(panel)
        cx, cy = pw // 2, ph // 2 + 22
        pd.ellipse((cx - 28, cy - 28, cx + 28, cy + 28), outline=(255, 255, 255, 24), width=2)

        arc_l = built[arc_k][0].resize((104, 208), Image.LANCZOS)
        arc_r = arc_l.transpose(Image.FLIP_LEFT_RIGHT)
        crown = built[crown_k][0].resize((210, 105), Image.LANCZOS)
        panel.alpha_composite(arc_l, (cx - 156, cy - 104))
        panel.alpha_composite(arc_r, (cx + 52, cy - 104))
        panel.alpha_composite(crown, (cx - 105, cy - 128))

        pd.rectangle((0, 0, pw, 44), fill=(9, 11, 18, 225))
        pd.text((14, 6), title_t, font=f_card, fill=(accent[0], accent[1], accent[2], 255))
        pd.text((14, 26), sub_t, font=f_desc, fill=(195, 208, 228, 255))
        pd.rounded_rectangle((0, 0, pw - 1, ph - 1), radius=10, outline=(accent[0], accent[1], accent[2], 155), width=2)
        ss.alpha_composite(panel, (x, y))

    spec_path = os.path.join(MEDIA, "spec_sets_gallery.png")
    ss.convert("RGB").save(spec_path, optimize=True)
    print("showcases ok:", gal_path, spec_path)


if __name__ == "__main__":
    build_all()
