"""Spell Forever's picture cards (CurseForge page and gallery). See gallery.py.

The game pictures are crops of the user's own screenshots; src/ keeps the crops. No player's name may be in one: names
and other windows are covered with a piece of the same scene (cover). What a screenshot cannot show (a picture that
empties, the ring while casting, the glow styles) is drawn with the addon's own textures from SpellForever/Media, and
the card says so. The game's own pictures are read out of the installed game (game_art.py).
"""
import math
import os
import sys

sys.dont_write_bytecode = True
from PIL import Image, ImageChops, ImageFilter

from gallery import ALL, DARK, LEFT, NOTE, ROOT, SHOTS, SRC, TOP, crop, page, render, scene

MEDIA = os.path.join(ROOT, "SpellForever", "Media")
LEFT = "linear-gradient(0deg,#0d0805b0,#0d080500 18%)," + LEFT  # a darker foot: the corner note stays readable


# ---- crops -------------------------------------------------------------------------------------------------------
def cover(stamp, box, name, patches=(), lines=(), blur=(), size=None, ext="png"):
    """Like crop/scene. patches: (box, dx, dy) is covered with the piece of the scene dx, dy away, with soft edges.
    lines: boxes of small text, filled from the pixels above and below. blur: boxes that are made unreadable.
    All in the screenshot's own pixels."""
    to = os.path.join(SRC, "%s.%s" % (name, ext))
    path = SHOTS % stamp
    if not os.path.exists(path):
        if os.path.exists(to):
            return
        sys.exit("no screenshot for %s: %s" % (name, path))
    im = Image.open(path).convert("RGB")
    for b, dx, dy in patches:
        piece = im.crop((b[0] + dx, b[1] + dy, b[2] + dx, b[3] + dy))
        mask = Image.new("L", piece.size, 0)
        mask.paste(255, (5, 5, piece.width - 5, piece.height - 5))
        im.paste(piece, b[:2], mask.filter(ImageFilter.GaussianBlur(3)))
    for x0, y0, x1, y1 in lines:
        rows = Image.new("RGB", (x1 - x0, 2))
        rows.paste(im.crop((x0, y0 - 1, x1, y0)), (0, 0))
        rows.paste(im.crop((x0, y1, x1, y1 + 1)), (0, 1))
        im.paste(rows.resize((x1 - x0, (y1 - y0) * 2), Image.BILINEAR).resize((x1 - x0, y1 - y0)), (x0, y0))
    for b in blur:
        mask = Image.new("L", im.size, 0)
        mask.paste(255, b)
        im.paste(im.filter(ImageFilter.GaussianBlur(4)), (0, 0), mask.filter(ImageFilter.GaussianBlur(2)))
    im = im.crop(box)
    if size:
        im = im.resize(size, Image.LANCZOS).filter(ImageFilter.UnsharpMask(2, 60, 2))
    os.makedirs(SRC, exist_ok=True)
    im.save(to, **({"quality": 92, "optimize": True} if ext == "jpg" else {}))


def solid(stamp, box, name, to=None):
    """A window of ours without what shines through it (the quest list, names): the darkest tones become one plain
    colour, everything brighter stays as it is. to: a second copy, for the READMEs."""
    out = os.path.join(SRC, name + ".png")
    path = SHOTS % stamp
    if not os.path.exists(path):
        if os.path.exists(out):
            return
        sys.exit("no screenshot for %s: %s" % (name, path))
    im = Image.open(path).convert("RGB").crop(box)
    r, g, b = im.split()
    light = ImageChops.lighter(ImageChops.lighter(r, g), b)
    mask = light.point(lambda v: max(0, min(255, int((v - 56) * 255 / 40))))
    im = Image.composite(im, Image.new("RGB", im.size, (13, 12, 15)), mask)
    im.save(out)
    if to:
        im.save(os.path.join(ROOT, "media", to), optimize=True)


def own(tga, name, rgb=None):
    """One of the addon's own textures -> src/<name>.png; the white ones (rings, trails, glows) in a colour."""
    part = "Cursor" if tga.startswith(("Cursor_", "Particle_")) else "Overlays"
    folder = SRC if tga.startswith("Glow_") else os.path.join(MEDIA, part)  # (those two are only on the cards)
    im = Image.open(os.path.join(folder, tga + ".tga")).convert("RGBA")
    if rgb:
        r, g, b, a = im.split()
        im = Image.merge("RGBA", [c.point(lambda v, k=k: int(v * k)) for c, k in zip((r, g, b), rgb)] + [a])
    os.makedirs(SRC, exist_ok=True)
    im.save(os.path.join(SRC, name + ".png"))


CASC, ICONS = None, {}


def art(name, file, spell=None):
    """One of the game's own pictures (a file number of Data.lua) -> src/<name>.png. spell: its icon stands in the hole of
    the frame, where ns.placeBuffIcon puts it."""
    global CASC
    to = os.path.join(SRC, name + ".png")
    if os.path.exists(to):
        return
    import game_art
    CASC = CASC or game_art.Casc("wowf")
    im = game_art.picture(CASC.get(file))
    if spell:
        if not ICONS:
            for r in game_art.table(CASC.get(1003144)).values():  # SpellMisc: the icon is field 10, the spell the relation
                ICONS.setdefault(r[-1], r[10])
        icon = game_art.picture(CASC.get(ICONS[spell])).convert("RGB").crop((5, 5, 59, 59)).resize((49, 49), Image.LANCZOS)
        under = Image.new("RGBA", im.size)
        under.paste(icon, (105, 41))
        under.alpha_composite(im)
        im = under
    im.save(to)


SIDES = [450914, 449489, 1030393, 450925, 449490, 458740, 450932, 1029139, 774420, 6160021, 623952, 450915]
FRAMES = [(629198, 10060), (629203, 29166)]
for n, f in enumerate(SIDES):
    art("side%d" % n, f)
for n, (f, spell) in enumerate(FRAMES):
    art("frame%d" % n, f, spell)

solid("121626_084445", (1079, 245, 1766, 845), "win_picker", "shot_ui_picker_icon.png")  # the Buff Icon tab

FIGHT = "121526_012152"  # Fingers of Frost with one charge spent, a frozen target, the mouse ring: a real fight
PATCHES = [  # other windows and names around it, covered with sand
    ((20, 150, 175, 225), 0, 75), ((170, 315, 580, 355), 0, 50), ((10, 540, 295, 600), 0, -110), ((10, 640, 330, 700), 0, -230),
    ((565, 658, 645, 700), 0, -50), ((636, 666, 735, 700), 0, -40), ((782, 666, 812, 700), 0, -40),
    ((928, 658, 992, 700), 120, 0), ((1110, 664, 1215, 700), -90, -6)]
BEAST = [(860, 271, 907, 282)]  # its small red name
cover(FIGHT, (109, 69, 1195, 680), "bg_fight", PATCHES, BEAST, ext="jpg")
cover(FIGHT, (700, 405, 1195, 680), "charges", PATCHES, BEAST, size=(1485, 825))
cover(FIGHT, (812, 250, 1106, 410), "crown", PATCHES, BEAST, size=(1176, 640))
crop(FIGHT, (674, 981, 1247, 1078), "bars", (1146, 194), True)
for n, x in enumerate((676, 724, 772, 916)):
    crop(FIGHT, (x + 3, 1036, x + 40, 1073), "key%d" % n, (185, 185))

scene("121326_003508", (75, 40, 915, 512), "bg_uc")  # Undercity
scene("121526_134310", (480, 60, 1262, 500), "bg_forest")
scene("121526_145011", (420, 40, 1156, 454), "bg_coast")
scene("121326_112359", (240, 35, 1048, 490), "bg_desert")
scene("121326_080056", (80, 30, 1020, 559), "bg_feralas")
scene("120626_121953", (440, 40, 1250, 496), "bg_camp")
crop("121326_003508", (790, 430, 1126, 676), "me", (1008, 738), True)  # the character alone, for the drawn overlays
crop("121326_003508", (630, 480, 1107, 670), "me_wide", (1431, 570), True)

SET = (616, 268, 1304, 655)  # between the old timers above and below
SETS = [("121326_003009", "Frost mage", False), ("121326_003030", "Fire mage", True),
        ("121326_003051", "Arcane mage", False), ("121326_003123", "Frostfire mage", False),
        ("121326_003225", "Arms warrior", False), ("121326_003337", "Protection paladin", False)]
for n, (stamp, _, names) in enumerate(SETS):
    cover(stamp, SET, "set%d" % n, (), [(1110, 433, 1143, 453), (1168, 433, 1202, 453)] if names else [(898, 334, 946, 346)] if n == 3 else (),
          [(1140, 433, 1170, 453)] if names else ())
EDIT = "121626_073108"  # the game's Edit Mode with the group's box chosen
cover(EDIT, (672, 232, 1248, 842), "edit_box", (), [(664, 785, 703, 807), (1222, 788, 1256, 810)], size=(1152, 1220))  # (names)


def dialog(stamp, box, name, keep):
    """A window the scene shows through (quest texts): the inside (box) is filled, and only its own parts stay."""
    to, path = os.path.join(SRC, name + ".png"), SHOTS % stamp
    if not os.path.exists(path):
        if os.path.exists(to):
            return
        sys.exit("no screenshot for %s: %s" % (name, path))
    im = Image.open(path).convert("RGB")
    out, dark = im.copy(), (15, 12, 10)
    out.paste(dark, box)
    for b, text in keep:  # text: only what is bright; else all but the green and blue of what is behind it
        part = im.crop(b)
        px = part.load()
        for y in range(part.height):
            for x in range(part.width):
                r, g, c = px[x, y]
                if text:
                    k = max(0, min(1, (max(r, g, c) - 95) / 90))
                    px[x, y] = tuple(int(d + (v - d) * k) for v, d in zip((r, g, c), dark))
                elif g > r * 1.15 or c > r * 1.3:
                    px[x, y] = dark
        out.paste(part, b[:2])
    out = out.crop(box)
    out.resize((out.width * 3, out.height * 3), Image.LANCZOS).filter(ImageFilter.UnsharpMask(2, 60, 2)).save(to)


dialog(EDIT, (1270, 552, 1677, 804), "win_edit", [
    ((1408, 555, 1530, 577), True), ((1276, 597, 1314, 615), True), ((1400, 595, 1616, 616), False), ((1620, 592, 1673, 618), False),
    ((1276, 630, 1303, 656), False), ((1312, 633, 1487, 655), True), ((1278, 666, 1479, 695), False),
    ((1286, 731, 1654, 760), False), ((1286, 765, 1654, 795), False)])
crop("121326_003508", (1133, 284, 1443, 404), "win_overlay", (930, 360), True)
crop("121326_003457", (1133, 534, 1384, 590), "win_lang")

CYAN, FIRE, VIOLET, GOLD = (.45, .85, 1), (1, .55, .2), (.75, .45, 1), (1, .82, .3)
BLUE, GREEN, RED, PINK, PALE = (.4, .62, 1), (.3, .95, .5), (1, .28, .24), (1, .5, .85), (1, .95, .72)
for tga, name, rgb in [
        ("Arc_Fire", "arc_fire", None), ("Arc_Holy", "arc_holy", None),
        ("Glow_Ants", "ants_gold", GOLD), ("Glow_Ants", "ants_cyan", CYAN), ("Glow_Spark", "spark", (1, .96, .85)),
        ("Glow_Spark", "spark_violet", (.9, .75, 1)),
        ("Cursor_CometStar", "ring", CYAN), ("Cursor_CometStar", "ring_fire", FIRE), ("Cursor_Halo", "halo_fire", FIRE),
        ("Cursor_Sweep", "sweep", CYAN)]:
    own(tga, name, rgb)
RINGS = [("CometStar", CYAN), ("NovaFlare", GOLD), ("RuneRing", VIOLET), ("Reticle", RED), ("Crescent", BLUE), ("Halo", FIRE),
         ("Minimal", PALE), ("FrostFlake", CYAN), ("PhoenixSun", FIRE), ("VoidVortex", VIOLET), ("HexSigil", BLUE), ("DragonOrb", GREEN)]
TRAILS = [("Star", CYAN), ("Dust", GOLD), ("Star", None), ("Ember", FIRE), ("Crystal", CYAN), ("Orb", VIOLET),
          ("Bolt", BLUE), ("Wisp", VIOLET), ("Gleam", PALE), ("Petal", GREEN), ("Slash", RED)]
RAINBOW = [(1, .35, .35), (1, .7, .25), (.95, .95, .35), (.4, 1, .5), (.35, .8, 1), (.55, .5, 1), (1, .45, .9)]
for n, (tga, rgb) in enumerate(RINGS):
    own("Cursor_" + tga, "ring%d" % n, rgb)
for n, (tga, rgb) in enumerate(TRAILS):
    for m, c in enumerate([rgb] if rgb else RAINBOW):
        own("Particle_" + tga, "trail%d_%d" % (n, m), c)

# ---- the addon's own things, drawn -------------------------------------------------------------------------------
CSS = """<style>
.tm{position:absolute;font-size:50px;line-height:1;color:#fff5c7;-webkit-text-stroke:9px #000;paint-order:stroke fill;text-shadow:0 0 12px #000,0 0 24px #000}
.add{mix-blend-mode:screen}
.g,.g *{font-family:'Arial Narrow',sans-serif;letter-spacing:0}
.fill{position:absolute;inset:0;background-size:cover;background-position:center}
.but{display:inline-grid;place-items:center;background:linear-gradient(#a3140d,#5c0906);border:2px solid #7d6a45;border-radius:5px;color:#ffd100;text-shadow:2px 2px 0 #000;white-space:nowrap}
.tile{position:relative;overflow:hidden;border:3px solid #2a1c0d;outline:2px solid #a07c3a;box-shadow:0 14px 40px #000a}
</style>"""


def img(name, x, y, w, h, style=""):
    return '<img class=abs src=%s.png style="left:%.0fpx;top:%.0fpx;width:%.0fpx;height:%.0fpx;%s">' % (name, x, y, w, h, style)


def arc(name, cx, cy, spread, h, left, right=False):
    """A side picture as the game shows it: pale in full, bright for the part of the time that is left (from below)."""
    w, flip = h / 2, "transform:scaleX(-1);" if right else ""
    x = cx + spread - w / 2 if right else cx - spread - w / 2
    m = "linear-gradient(0deg,#000 %d%%,#0000 %d%%)" % (left * 100 - 4, left * 100 + 4) if left < 1 else "none"
    return (img(name, x, cy - h / 2, w, h, flip + "opacity:.22")
            + img(name, x, cy - h / 2, w, h, flip + "mask-image:%s;filter:brightness(1.15) drop-shadow(0 0 10px #ff8a2a66)" % m))


def timer(t, cx, y, size=50):
    return '<div class=tm style="left:%dpx;top:%dpx;width:240px;text-align:center;font-size:%dpx">%s</div>' % (cx - 120, y, size, t)


C = {}

# ---- cards -------------------------------------------------------------------------------------------------------
HERO = "linear-gradient(90deg,#0a090df8 0%,#0a090df2 34%,#0a090d80 50%,#0a090d00 62%)"  # the bright side starts early
C["01_hero"] = page("bg_fight", HERO, CSS + '''
<img class="abs logo" src=../../../media/SpellForever_logo.png style="left:56px;top:24px;width:620px">
<div class=abs style="left:96px;top:676px;width:960px"><h1>See every proc the moment it lights up</h1>
<p class=s style="width:860px">Around your character, on your action bar and at your mouse. Your eyes stay on the fight.</p></div>''')


def drain(left, secs, t, s):
    return ('<div style="width:544px"><div class=tile style="height:440px"><div class=fill style="background-image:url(me.png)"></div><div class=fill style="background:#0a060833"></div>%s%s%s</div>'
            '<div class=h2 style="margin-top:28px">%s</div><div class=lab style="margin-top:8px">%s</div></div>'
            % (arc("arc_fire", 272, 206, 150, 360, left), arc("arc_fire", 272, 206, 150, 360, left, True), timer(secs, 122, 368), t, s))


C["02_timer"] = page("bg_uc", ALL, CSS + '''<div class=in><h1>It empties as the time runs out</h1>
<p class=s style="width:1640px">No hunting for a small buff icon. The picture beside you drains while the proc runs, and the number under it counts down the seconds.</p></div>
<div class=abs style="left:96px;top:374px;width:1728px;display:flex;justify-content:space-between">'''
    + drain(1, "12s", "It lights up", "The proc is there: full and bright.") + drain(.5, "6s", "Half the time is gone", "You see it without reading a number.")
    + drain(.33, "4s", "Use it now", "Almost empty: the last seconds.") + '</div>' + NOTE)

C["03_charges"] = page("bg_uc", LEFT, CSS + '''<div class=in><div style="width:680px"><h1>One charge spent, one side fades</h1>
<p class=s>Fingers of Frost gives you two charges. Spend the first, and the right side turns pale.</p>
<p class=s>The left side stays bright, with its seconds, until the second one is gone too.</p></div></div>
<img class="shot abs" src=charges.png style="left:850px;top:190px;width:980px;height:544px">
<div class="abs row" style="left:850px;top:768px;width:980px;justify-content:space-between;align-items:flex-start">
<div style="width:440px"><div class=h2>Still yours</div><div class=lab>One charge left, 14 seconds.</div></div>
<div style="width:440px;text-align:right"><div class=h2>Spent</div><div class=lab>The first charge is used.</div></div></div>''')

C["04_frozen"] = page("bg_desert", LEFT, CSS + '''<div class=in><div style="width:740px"><h1 style="white-space:nowrap;font-size:84px">Target frozen?<br>You see it at once</h1>
<p class=s>Frost Nova, Frostbite or Freeze: a crown lights up above your character and counts how long the ice holds.</p>
<p class=s>The spells to use now glow on your bars: here Ice Lance and Cone of Cold.</p></div></div>
<img class="shot abs" src=crown.png style="left:880px;top:100px;width:950px;height:517px">
<img class="shot abs" src=bars.png style="left:880px;top:700px;width:950px;height:161px">
<div class="lab abs" style="left:880px;top:886px;width:950px">The glow stays until the target is free again.</div>''')


def spark(x, y, z, name="spark"):
    return img(name, x - z / 2, y - z / 2, z, z, "filter:brightness(1.2)")


def button(n, style, z=210):
    """A button of the bar with one of the four glows, in the measures of Glow.lua (its button: 37 pixels)."""
    k, e = z / 37.0, {"c": "#73d9ff", "v": "#bf73ff"}
    out = '<div style="position:relative;width:%dpx;height:%dpx"><div class=fill style="background-image:url(key%d.png);border-radius:10px;box-shadow:0 0 0 5px #0a0705"></div>' % (z, z, n)
    g = 6 * k
    if style in ("ants", "pulse"):
        name = "ants_gold" if style == "ants" else "ants_cyan"
        out += img(name, -g, -g, z + 2 * g, z + 2 * g) + img(name, -g + 4 * k, -g + 4 * k, z + 2 * g - 8 * k, z + 2 * g - 8 * k, "opacity:.4")
    if style in ("pixel", "sparkle"):
        col, op = (e["c"], (1, .45, .75, .3)) if style == "pixel" else (e["v"], (.55,) * 4)
        t = 2.2 * k
        for (x, y, w, h), o in zip(((-t, -t, z + 2 * t, t), (z, -t, t, z + 2 * t), (-t, z, z + 2 * t, t), (-t, -t, t, z + 2 * t)), op):
            out += '<div class=abs style="left:%.0fpx;top:%.0fpx;width:%.0fpx;height:%.0fpx;background:%s;opacity:%s;box-shadow:0 0 14px %s"></div>' % (x, y, w, h, col, o, col)
    if style in ("ants", "sparkle"):
        s, name = (12 * k, "spark") if style == "ants" else (14 * k, "spark_violet")
        for x, y in ((.3, -.03), (1.03, .3), (.7, 1.03), (-.03, .7)):
            out += spark(x * z, y * z, s, name)
    return out + '</div>'


BARS = ["Blizzard", "ElvUI", "Bartender4", "Dominos", "Tukui", "NDui", "GW2 UI", "AzeriteUI"]
C["05_buttons"] = page("bg_camp", ALL, CSS + '''<div class=in><h1>The right button glows</h1>
<p class=s style="width:1640px">The spell to use now lights up on your action bar, even inside a macro. Four glows to pick from.</p></div>
<div class="abs row" style="left:96px;top:400px;width:1728px;justify-content:space-between;align-items:flex-start">'''
    + "".join('<div style="width:400px;display:grid;justify-items:center">%s<div class=h2 style="margin-top:52px">%s</div></div>' % (button(n, s), t)
              for n, (s, t) in enumerate((("ants", "Blizzard Glow"), ("pixel", "Pixel Chase"), ("sparkle", "Autocast Sparkle"), ("pulse", "Soft Pulse"))))
    + '''</div><div class=abs style="left:96px;top:800px;width:1728px"><div class=h2 style="font-size:38px;margin-bottom:22px;text-align:center">Works with your bars</div>
<div class=row style="gap:20px;justify-content:center">''' + "".join('<span class="plate lab" style="padding:12px 24px;font-size:33px;white-space:nowrap">%s</span>' % b for b in BARS) + '</div></div>' + NOTE)

MOUSE = '<svg class=abs style="left:%dpx;top:%dpx" width=62 height=84 viewBox="0 0 31 42"><path d="M2 2v31l8-7 6 14 6-3-6-13h11z" fill=#e9d8ab stroke=#1c1206 stroke-width=2.4 stroke-linejoin=round /></svg>'


def ring(kind, t, s, z=232):
    x, y, r = 227 - z / 2, 134 - z / 2, ""
    if kind == "proc":
        r += img("halo_fire", x - 26, y - 26, z + 52, z + 52, "opacity:.42") + img("ring_fire", x, y, z, z)
    else:
        r += img("ring", x, y, z, z)
    if kind in ("cast", "gcd"):
        m = "conic-gradient(#000 0 235deg,#0000 236deg)" if kind == "cast" else "conic-gradient(#0000 0 215deg,#000 216deg)"
        r += img("sweep", x, y, z, z, "filter:brightness(1.3);mask-image:%s" % m) * 2
    return ('<div style="width:454px"><div class=tile style="height:268px;background:radial-gradient(circle at 50%% 45%%,#232a3a,#0c0e14)">%s%s</div>'
            '<div class=h2 style="margin-top:20px;font-size:38px">%s</div><div class=lab>%s</div></div>' % (r, MOUSE % (227, 134), t, s))


C["06_mouse"] = page("bg_feralas", LEFT, CSS + '''<div class=in><div style="width:690px"><h1>Fight, cast and cooldown at your mouse</h1>
<p class=s>A ring around your mouse shows that you are in combat, how far your cast is and when the next button works.</p>
<p class=s>The fight is over? The ring goes too. While you turn the camera or look at the map, it stays out of your way.</p></div></div>
<div class=abs style="left:872px;top:120px;width:952px;display:grid;grid-template-columns:454px 454px;gap:44px">'''
    + ring("fight", "A fight starts", "The ring appears.") + ring("cast", "You cast", "It fills until the spell is out.")
    + ring("gcd", "Global cooldown", "It empties: then press again.") + ring("proc", "A proc lights up", "It takes the proc's colour.") + '</div>' + NOTE)


def trail(n, w=240, h=150):
    """A comet's tail: the newest spark is the biggest, the old ones shrink and fade."""
    out, many = "", 1 if TRAILS[n][1] else len(RAINBOW)
    for i in range(13, -1, -1):
        u = i / 13.0
        x, y = w * (.86 - .72 * u), h * (.3 + .42 * math.sin(u * 2.5)) + (9 if i % 2 else -7) * (.3 + u)
        z = 74 * (1 - .72 * u) if i else 92
        out += img("trail%d_%d" % (n, i % many), x - z / 2, y - z / 2, z, z, "opacity:%.2f" % (1 - .7 * u))
    return '<div style="position:relative;width:%dpx;height:%dpx">%s</div>' % (w, h, out)


C["07_looks"] = page("bg_desert", DARK, CSS + '''<div class=in><h1>Rings and comet trails to choose from</h1>
<p class=s style="width:1640px">In the colour of your class or one of eight others, in four sizes. The tail can be short or long.</p></div>
<div class="abs plate" style="left:96px;top:340px;width:832px;height:574px;padding:20px 24px;background:#07080ce8"><div class=h2 style="font-size:36px;text-align:center">12 rings, or the one of your class, or none</div>
<div style="display:grid;grid-template-columns:repeat(4,1fr);justify-items:center;margin-top:8px">'''
    + "".join('<img src=ring%d.png style="width:156px;height:156px">' % n for n in range(len(RINGS))) + '''</div></div>
<div class="abs plate" style="left:968px;top:340px;width:856px;height:574px;padding:20px 24px;background:#07080ce8"><div class=h2 style="font-size:36px;text-align:center">11 trails, or none</div>
<div style="display:flex;flex-wrap:wrap;justify-content:center;gap:6px 20px;margin-top:8px">''' + "".join(trail(n, 182, 152) for n in range(len(TRAILS))) + '</div></div>' + NOTE)

C["08_pictures"] = page("bg_forest", DARK, CSS + '''<div class=in><h1>107 pictures, each shown live</h1>
<p class=s style="width:1700px">Click one and it lights up around your character at once. Every proc can have its own.</p></div>
<div class="h2 abs" style="left:96px;top:292px;width:800px;font-size:38px">59 of the game's own proc pictures</div>'''
    + "".join(img("side%d" % n, 96 + 136 * (n % 6), 350 + 236 * (n // 6), 118, 236) for n in range(len(SIDES)))
    + '''<div class="h2 abs" style="left:96px;top:850px;width:800px;font-size:38px">25 frames with the buff's own icon in them</div>
<div class="lab abs" style="left:96px;top:908px;width:800px">And 23 pictures of the addon's own. Classic Era has those and 18 of the frames.</div>
<img class="shot abs" src=win_picker.png style="left:956px;top:284px;width:868px;height:758px">''')

C["09_sets"] = page("bg_coast", ALL, CSS + '''<div class=in><h1>The look of your spec, in one click</h1>
<p class=s style="width:1700px">One button changes all pictures and colours together. Four sets for mages, three for every other class.</p></div>
<div class=abs style="left:96px;top:300px;width:1728px;display:grid;grid-template-columns:repeat(3,552px);justify-content:space-between;row-gap:22px">'''
    + "".join('<div><img class=shot src=set%d.png style="width:552px;height:310px"><div class=lab style="margin-top:8px;text-align:center;font-size:33px">%s</div></div>' % (n, s[1]) for n, s in enumerate(SETS))
    + '</div>')

CLASSES = [
    ("Mage", "#69ccf0", 8, "Hot Streak, Fingers of Frost, frozen target, Missile Barrage, Clearcasting, Wake of Fire"),
    ("Warrior", "#c79c6e", 6, "Overpower, Revenge, Execute, Victory Rush, Raging Blow, Bloodthrill"),
    ("Rogue", "#fff569", 5, "Riposte, Ghostly Strike, Remorseless Attacks, Shank, 5 combo points"),
    ("Warlock", "#9482c9", 3, "Shadow Trance (Nightfall), Decimation, Drain Soul and Shadowburn"),
    ("Priest", "#ffffff", 4, "Searing Light, Inner Focus, Blackout, Focused Casting"),
    ("Druid", "#ff7d0a", 4, "Eclipse, Omen of Clarity, Nature's Grace, 5 combo points"),
    ("Shaman", "#3f8cff", 6, "Maelstrom Weapon, Stormstrike, Elemental Focus, Elemental Mastery, Eye of the Storm"),
    ("Paladin", "#f58cba", 5, "Hammer of Wrath, Infusion of Light, Unsealed Wrath, Divine Favor, Exorcism"),
    ("Hunter", "#abd473", 3, "Counterattack, Mongoose Bite, Rapid Killing and Quick Shots")]
C["10_classes"] = page("bg_forest", DARK, CSS + '''<div class=in><h1>49 procs for all nine classes</h1>
<p class=s style="width:1700px">44 for the classes, five for everyone: procs, dodge and parry windows, finishers. Type /sf to see yours.</p></div>
<div class=abs style="left:96px;top:314px;width:1728px">''' + "".join(
    '<div class=row style="height:71px;border-top:1px solid #a07c3a66;text-shadow:0 2px 5px #000"><span style="width:230px;font-size:40px;color:%s">%s</span>'
    '<span style="width:90px;font-size:40px;color:#ffd24a">%d</span><span style="font-size:35px">%s</span></div>' % (c, n, k, t) for n, c, k, t in CLASSES) + '</div>')

BUFFS = [("Power Infusion", True), ("Berserking", False), ("Ephemeral Power", False), ("Innervate", False)]
C["11_custom"] = page("bg_uc", LEFT, CSS + '''<div class=in><div style="width:690px"><h1>Any buff can light up like a proc</h1>
<p class=s>A trinket, a friend's spell, your own cooldown: the addon lists the buffs it has just seen on you. One click adds it.</p>
<p class=s>Change its picture whenever you like. Or show its own icon in one of the game's frames, and put that anywhere in Edit Mode:</p></div></div>
''' + "".join(img("frame%d" % n, x, 752, 300, 150) for n, x in ((0, 80), (1, 400))) + '''
<div class="plate g abs" style="left:880px;top:120px;width:944px;padding:26px 34px 30px;background:#0b0d11f2;border-color:#a58a4c">
<div style="font-size:38px;color:#ffd100;margin-bottom:14px;text-shadow:2px 2px 0 #000">Recent buffs seen on you</div>''' + "".join(
    '<div class=row style="height:78px;justify-content:space-between;border-top:1px solid #ffffff22;font-size:36px;color:#fff;text-shadow:2px 2px 0 #000"><span>%s</span>'
    '<span class=but style="width:150px;height:54px;font-size:32px;%s">+ Add</span></div>' % (n, "background:linear-gradient(#ff2a1c,#a3140d);color:#fff" if hot else "") for n, hot in BUFFS) + '''</div>
<div class="tile abs" style="left:880px;top:578px;width:944px;height:376px"><div class=fill style="background-image:url(me_wide.png)"></div>
<div class=fill style="background:linear-gradient(90deg,#0a0608d0 20%,#0a060822 55%)"></div>
<div class=abs style="left:34px;top:96px;width:330px"><div class=h2 style="font-size:38px">Added</div><div class=lab style="margin-top:10px">From now on it lights up around you too.</div></div>'''
    + arc("arc_holy", 663, 190, 178, 420, 1) + arc("arc_holy", 663, 190, 178, 420, 1, True) + timer("15s", 485, 318, 40) + '</div>' + NOTE)


def point(t, s):
    return '<div style="padding:16px 0;border-top:1px solid #a07c3a88"><div class=h2 style="font-size:38px">%s</div><div class=lab>%s</div></div>' % (t, s)


C["12_settings"] = page("bg_coast", ALL, CSS + '''<div class=in><h1>Make it yours in the game's Edit Mode</h1>
<p class=s style="width:1700px">Drag the box, and all of it moves as one. Everything else is in its window: type /sf.</p></div>
<img class="shot abs" src=edit_box.png style="left:96px;top:326px;width:616px;height:652px">
<div class=abs style="left:752px;top:326px;width:470px"><img class=shot src=win_edit.png style="width:470px;height:291px">
<img class=shot src=win_overlay.png style="width:470px;height:182px;margin-top:37px"><img class=shot src=win_lang.png style="width:470px;height:105px;margin-top:37px"></div>
<div class=abs style="left:1276px;top:318px;width:560px">'''
    + point("Where you want it", "One box for all the pictures. A buff's own frame has its own.") + point("As big as you want it", "Pictures, gaps and seconds grow together.")
    + point("See it without a fight", "Edit Mode shows examples, and so does /sf test.") + point("Each proc by itself", "Left, right, above, below, or only a glow.") + '''</div>''')

render(C)
