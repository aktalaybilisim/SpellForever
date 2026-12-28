"""Spell Forever's picture cards (CurseForge page and gallery): 1120x560, four of them moving. See gallery.py.

The game pictures are crops of the user's own screenshots; src/ keeps the crops. No player's name may be in one: names
and other windows are covered with a piece of the same scene (cover). What a screenshot cannot show (a picture that
empties, the ring while casting) is drawn in a real scene with the addon's own textures from SpellForever/Media and the
game's own pictures (game_art.py), and the card says so.
"""
import io
import math
import os
import re
import sys

sys.dont_write_bytecode = True
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

import class_sets
from gallery import NOTE, ROOT, SHOTS, SRC, Film, card, crop, icon, mouse, part, path, red, render, scene

MEDIA = os.path.join(ROOT, "SpellForever", "Media")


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


DATA = io.open(os.path.join(ROOT, "SpellForever", "Data.lua"), encoding="utf-8").read()


def file_of(picture):
    """The game's file number of one of the addon's pictures, from Data.lua"""
    return int(re.search(r'\{ id = "%s".*?fileId = (\d+)' % picture, DATA).group(1))


solid("121626_084445", (1079, 245, 1766, 845), "win_picker", "shot_ui_picker_icon.png")  # the Buff Icon tab


def count(name, box, text, *also):
    """A number on a red button of a window's picture that has grown since the screenshot, in the game's own font."""
    global CASC
    import game_art
    CASC = CASC or game_art.Casc("wowf")
    to = os.path.join(SRC, name + ".png")
    im = Image.open(to).convert("RGB")
    face = im.crop((box[2] + 1, box[1], box[2] + 2, box[3])).resize((box[2] - box[0], box[3] - box[1]))
    im.paste(face, box[:2])
    ImageDraw.Draw(im).text(((box[0] + box[2]) / 2, (box[1] + box[3]) / 2), text, font=ImageFont.truetype(io.BytesIO(CASC.get("Fonts\\ARIALN.TTF")), 13), fill=(255, 209, 0), anchor="mm")
    im.save(to)
    for other in also:
        im.save(os.path.join(ROOT, "media", other), optimize=True)


count("win_picker", (36, 61, 113, 75), "WoW Side (37)", "shot_ui_picker_icon.png")


FIGHT = "121526_012152"  # Fingers of Frost with one charge spent, a frozen target, the mouse ring: a real fight
PATCHES = [  # other windows and names around it, covered with sand
    ((20, 150, 175, 225), 0, 75), ((170, 315, 580, 355), 0, 50), ((10, 540, 295, 600), 0, -110), ((10, 640, 330, 700), 0, -230),
    ((565, 658, 645, 700), 0, -50), ((636, 666, 735, 700), 0, -40), ((782, 666, 812, 700), 0, -40),
    ((928, 658, 992, 700), 120, 0), ((1110, 664, 1215, 700), -90, -6)]
BEAST = [(860, 271, 907, 282)]  # its small red name
cover(FIGHT, (668, 236, 1190, 618), "fight", PATCHES, BEAST, size=(1566, 1146), ext="jpg")
crop(FIGHT, (674, 981, 1247, 1078), "bars", (1146, 194), True)
for n, x in enumerate((676, 724, 772, 916)):
    crop(FIGHT, (x + 3, 1036, x + 40, 1073), "key%d" % n, (185, 185))

# Scenes with nothing but the character: it stands at CX in the card
CX = 770
for stamp, y, name in (("122226_232126", 330, "prison"), ("122026_163322", 345, "felwood"), ("122326_222812", 345, "barrens"),
                       ("122426_020515", 345, "camp")):
    cover(stamp, (688, y, 1193, y + 370), name, size=(1515, 1110), ext="jpg")
scene("121526_134310", (480, 60, 1262, 500), "bg_forest")


def box_art(name, kind):
    """The game's own Edit Mode box, blue ("highlight") or yellow ("selected"), as one picture for border-image"""
    global CASC, ATLAS
    to = os.path.join(SRC, name + ".png")
    if os.path.exists(to):
        return
    import game_art
    CASC = CASC or game_art.Casc("wowf")
    ATLAS = ATLAS or game_art.atlases(CASC)

    def piece(n):
        f, *box = ATLAS[n % ("editmode-actionbar-%s-nineslice" % kind)]
        return game_art.picture(CASC.get(f)).crop(box)

    out, corner = Image.new("RGBA", (48, 48)), piece("%s-corner")
    for x, y, im in ((0, 0, corner), (32, 0, corner.transpose(Image.FLIP_LEFT_RIGHT)), (0, 32, corner.transpose(Image.FLIP_TOP_BOTTOM)),
                     (32, 32, corner.transpose(Image.ROTATE_180)), (16, 0, piece("_%s-edgetop")), (16, 32, piece("_%s-edgebottom")),
                     (0, 16, piece("!%s-edgeleft")), (32, 16, piece("!%s-edgeright")), (16, 16, piece("%s-center"))):
        out.paste(im, (x, y))
    out.save(to)


# ---- the glows of Glow.lua, in the game's own pictures ---------------------------------------------------------------
def glow(name, atlas, rgb):
    """An atlas (or a file) of the game, made grey and coloured as the addon does it -> src/<name>.png"""
    global CASC, ATLAS
    to = os.path.join(SRC, name + ".png")
    if os.path.exists(to):
        return
    import game_art
    CASC = CASC or game_art.Casc("wowf")
    if "\\" in atlas:
        im = game_art.picture(CASC.get(atlas))
    else:
        ATLAS = ATLAS or game_art.atlases(CASC)
        f, *box = ATLAS[atlas.lower()]
        im = game_art.picture(CASC.get(f)).crop(box)
    if rgb:
        r, g, b, a = im.split()
        grey = ImageChops.lighter(ImageChops.lighter(r, g), b)
        im = Image.merge("RGBA", [grey.point(lambda v, k=k: int(v * k)) for k in rgb] + [a])
    im.save(to)


ATLAS = None
box_art("edit_blue", "highlight")
box_art("edit_yellow", "selected")
CYAN, FIRE, VIOLET, GOLD = (.45, .85, 1), (1, .55, .2), (.75, .45, 1), (1, .82, .3)
BLUE, GREEN, RED, PALE = (.4, .62, 1), (.3, .95, .5), (1, .28, .24), (1, .95, .72)
for tga, name, rgb in [("Arc_Fire", "arc_fire", None), ("Arc_Holy", "arc_holy", None), ("Arc_Frost", "arc_frost", None),
                       ("Cursor_CometStar", "ring", CYAN), ("Cursor_CometStar", "ring_fire", FIRE), ("Cursor_Halo", "halo_fire", FIRE),
                       ("Cursor_Sweep", "sweep", CYAN)]:
    own(tga, name, rgb)
BAR = "UI-HUD-ActionBar-"
# name, picture, colour, frames (across, down, how many, how much of the picture one takes), how much bigger than the button
GLOWS = [("Proc Glow", BAR + "Proc-Loop-Flipbook-2x", GOLD, (5, 6, 30, 1 / 5, 1 / 6), 1.24), ("Soft Aura", "bags-glow-white", CYAN, None, 1.04),
         ("Autocast", BAR + "PetAutoCast-Ants-2x", VIOLET, None, 1.04), ("Alt Proc", BAR + "PetAutoCast-Corners-2x", FIRE, None, 1.04),
         ("Classic Ants", "Interface\\SpellActivationOverlay\\IconAlertAnts.blp", GOLD, (5, 5, 22, 48 / 256, 48 / 256), 1.14),
         ("Button Flash", BAR + "IconFrame-Mouseover", CYAN, None, 1.02)]
for n, (_, atlas, rgb, _, _) in enumerate(GLOWS):
    glow("film%d" % n, atlas, rgb)
glow("star4", "Interface\\Cooldown\\star4.blp", (.88, .75, 1))
glow("star_gold", "Interface\\Cooldown\\star4.blp", GOLD)
RINGS = [("CometStar", CYAN), ("NovaFlare", GOLD), ("RuneRing", VIOLET), ("Reticle", RED), ("Crescent", BLUE), ("Halo", FIRE),
         ("Minimal", PALE), ("FrostFlake", CYAN), ("PhoenixSun", FIRE), ("VoidVortex", VIOLET), ("HexSigil", BLUE), ("DragonOrb", GREEN)]
TRAILS = [("Star", CYAN), ("Dust", GOLD), ("Orb", VIOLET), ("Petal", GREEN)]
for n, (tga, rgb) in enumerate(RINGS):
    own("Cursor_" + tga, "ring%d" % n, rgb)
for n, (tga, rgb) in enumerate(TRAILS):
    own("Particle_" + tga, "spark%d" % n, rgb)
art("ward_fire", file_of("blizz_phoenix"))
art("ward_mana", file_of("blizz_violet"))
art("seal_fire", file_of("icon_fire"), 20375)
if not os.path.exists(os.path.join(SRC, "seal.png")):
    import game_art
    game_art.save({"seal": 20375}, {}, {})
glow("mana", "Interface\\TargetingFrame\\UI-StatusBar.blp", (.16, .42, 1))


# ---- parts ---------------------------------------------------------------------------------------------------------
def img(name, x, y, w, h, style=""):
    return '<img class=abs src=%s.png style="left:%.1fpx;top:%.1fpx;width:%.1fpx;height:%.1fpx;%s">' % (name, x, y, w, h, style)


def arc(name, cx, cy, spread, h, left=1, right=False, alpha=1, grow=1):
    """A side picture as the game shows it: pale in full, bright for the part of the time that is left (from below)."""
    if alpha <= 0:
        return ""
    h = h * grow
    w, flip = h / 2, "transform:scaleX(-1);" if right else ""
    x = cx + spread - w / 2 if right else cx - spread - w / 2
    m = "mask-image:linear-gradient(0deg,#000 %.1f%%,#0000 %.1f%%);" % (left * 108 - 8, left * 108) if left < 1 else ""
    return ('<div class=abs style="inset:0;opacity:%.2f">' % alpha + img(name, x, cy - h / 2, w, h, flip + "opacity:.22")
            + (img(name, x, cy - h / 2, w, h, flip + m + "filter:brightness(1.12)") if left > 0 else "") + '</div>')


def num(text, x, y, size=30, style=""):
    return '<div class=num style="left:%.1fpx;top:%.1fpx;width:300px;font-size:%dpx;%s">%s</div>' % (x - 150, y, size, style, text)


def tile(w, h, scene, zoom, cy, light, inner):
    """A small framed scene with the character in its middle (at height cy), zoom times as wide as the tile"""
    iw = (w - 32) * zoom
    ih = iw * 1110 / 1515
    return ('<div class=shot style="position:relative;overflow:hidden;width:%dpx;height:%dpx"><div class=cover style="background:url(%s) %.0fpx %.0fpx/%.0fpx auto;filter:brightness(%.2f)"></div>%s</div>'
            % (w, h, scene, (w - 32) / 2 - .539 * iw, cy - .70 * ih, iw, light, inner))


def fades(t, a, b, end):
    """Comes at a, is gone at end, and starts to go at b"""
    return part(t, a, a + .25) * (1 - part(t, b, end))


C = {}

# ---- cards -------------------------------------------------------------------------------------------------------
LOGO = '<img src=../../../media/SpellForever_logo.png style="display:block;width:330px;height:330px;margin:-54px 0 -8px 4px;mix-blend-mode:screen;mask-image:linear-gradient(90deg,#0000 2%,#000 14%,#000 86%,#0000 98%),linear-gradient(#0000 6%,#000 16%,#000 95%,#0000);mask-composite:intersect">'
C["01_hero"] = card("See every proc", "Around your character, on your action bar and at your mouse.", "For all nine classes.",
    scene="prison.jpg", light=1.5, art=arc("arc_frost", CX, 340, 165, 320) + arc("arc_frost", CX, 340, 165, 320, right=True) + num("14", CX - 165, 470, 36), note=NOTE).replace("<h1>", LOGO + '<h1 style="font-size:48px">')


def timer(t):
    left = max(0, 1 - max(0, t - .5) / 5.0)
    a, grow = fades(t, .3, 5.5, 5.95), 1 + .25 * (1 - part(t, .3, .65))
    x = arc("arc_fire", CX, 352, 142, 320, left, False, a, grow) + arc("arc_fire", CX, 352, 142, 320, left, True, a, grow)
    return card("Never miss a proc", "It lights up beside you and empties as the time runs out.", "The number counts the seconds.",
                scene="felwood.jpg", light=1.5, art=x + (num("%d" % math.ceil(left * 10), CX - 142, 480, 36, "opacity:%.2f" % a) if left > 0 else ""), note=NOTE)


C["02_timer"] = Film(timer, 6.5, 2.6)


def charges(t):
    a, second = fades(t, .3, 5.3, 5.7), part(t, 2.2, 2.6)
    say = "Two charges" if t < 2.2 else "One left" if t < 5.3 else "Both used"
    x = arc("arc_frost", CX, 352, 142, 320, 1, False, a) + arc("arc_frost", CX, 352, 142, 320, 1, True, a * (1 - .78 * second))
    if t < 5.3:
        x += num("%d" % (15 - int(t)), CX - 142, 480, 36, "opacity:%.2f" % a)
    return card("One charge spent", "Cast once, and one side turns pale.", "Fingers of Frost has two charges. You always know if there is one more.",
                scene="felwood.jpg", light=1.5, art=x + num(say, CX, 70, 32), note=NOTE)


C["03_charges"] = charges(3.4)

C["04_frozen"] = card("Target frozen", "A crown lights up above you and counts how long the ice holds.", "The spells to use now glow on your bars.",
                      scene="fight.jpg", art='<img class="shot abs" src=bars.png style="left:640px;top:446px;width:430px;height:84px;border-width:9px">')


def sheet(n, t, x, y, s):
    """One of the six glows at t, as the game plays it"""
    _, _, _, cells, _ = GLOWS[n]
    if not cells:
        beat = .72 + .28 * math.sin(t * math.tau / 1.0) if n in (1, 5) else 1
        return img("film%d" % n, x, y, s, s, "opacity:%.2f" % beat)
    across, _, many, w, h = cells
    f = int(t * 24) % many
    return ('<div class=abs style="left:%.1fpx;top:%.1fpx;width:%.1fpx;height:%.1fpx;background:url(film%d.png) %.2fpx %.2fpx/%.1fpx %.1fpx no-repeat"></div>'
            % (x, y, s, s, n, -(f % across) * s, -(f // across) * s, s / w, s / h))


def button(n, t, z=112):
    """A button of the bar with one of the six glows, in the measures of Glow.lua (its button: 37 pixels)."""
    s = z * GLOWS[n][4]
    out = '<div style="position:relative;width:%dpx;height:%dpx"><div class=cover style="background-image:url(key%d.png);border-radius:7px;box-shadow:0 0 0 3px #0a0705"></div>' % (z, z, n % 4)
    out += sheet(n, t, (z - s) / 2, (z - s) / 2, s)
    if n == 2:
        for k, (x, y) in enumerate(((.04, .04), (.96, .04), (.96, .96), (.04, .96))):
            b = 34 * (.55 + .45 * math.sin(t * math.tau / 1.0 + k * math.pi / 2))
            out += img("star4", x * z - b / 2, y * z - b / 2, b, b, "mix-blend-mode:screen")
    return out + '</div>'


def buttons(t):
    x = '<div class=abs style="left:70px;top:248px;width:980px;display:flex;justify-content:space-between">' + "".join(
        '<div style="width:150px;display:grid;justify-items:center">%s<div class="lab gold" style="margin-top:26px;white-space:nowrap">%s</div></div>'
        % (button(n, t), g[0]) for n, g in enumerate(GLOWS)) + '</div>'
    return card("The right button glows", "The spell to use now lights up on your bar, even inside a macro.", "", kind="top", note=NOTE,
                art=x + '<div class="abs small" style="left:0;width:1120px;top:462px;text-align:center;margin:0">Blizzard bars, ElvUI, Bartender4, Dominos, Tukui, NDui, GW2 UI, AzeriteUI</div>')


C["05_buttons"] = buttons(.4)


def ring(k, title, says):
    """One of the four things the ring at the mouse tells"""
    z, c = 190, 115
    x = img("ring_fire" if k == 3 else "ring", c - z / 2, 0, z, z)
    if k == 3:
        x = img("halo_fire", c - z / 2 - 20, -20, z + 40, z + 40, "opacity:.45") + x
    if k in (1, 2):
        m = "conic-gradient(#000 235deg,#0000 236deg)" if k == 1 else "conic-gradient(#0000 215deg,#000 216deg)"
        x += img("sweep", c - z / 2, 0, z, z, "filter:brightness(1.3);mask-image:" + m) * 2
    return ('<div style="position:relative;width:230px;padding-top:214px;text-align:center">%s%s<div class="lab gold" style="font-size:29px">%s</div><div class=lab style="font-size:24px">%s</div></div>'
            % (x, mouse(c, z / 2, 56), title, says))


C["06_mouse"] = card("All at your mouse", "Fight, cast and cooldown in one ring.", kind="top", scene="barrens.jpg", light=1.6, note=NOTE,
    art='<div class=abs style="left:70px;top:200px;width:980px;display:flex;justify-content:space-between">' + ring(0, "A fight starts", "The ring appears")
    + ring(1, "You cast", "It fills up") + ring(2, "Global cooldown", "It empties") + ring(3, "A proc", "It takes its colour") + '</div>')



def trail(n, x, y):
    """A comet's tail: the newest spark is the biggest, the old ones shrink and fade"""
    out = ""
    for i in range(11, -1, -1):
        u = i / 11.0
        z = 44 * (1 - .72 * u)
        out += img("spark%d" % n, x + 104 - 100 * u - z / 2, y + 18 + 26 * math.sin(u * 2.6) - z / 2, z, z, "opacity:%.2f" % (1 - .75 * u))
    return out


C["07_looks"] = card("Rings and trails", "12 rings and 11 comet trails for your mouse.", "In your class colour or one of eight others, in four sizes.", note=NOTE,
    art="".join(img("ring%d" % n, 474 + 150 * (n % 4), 48 + 122 * (n // 4), 112, 112) for n in range(len(RINGS)))
    + "".join(trail(n, 474 + 150 * n, 430) for n in range(len(TRAILS))))

C["08_pictures"] = card("110 pictures", "Click one and it lights up around you at once.", "62 of the game's own proc pictures, 25 frames with the buff's icon, 23 of ours.",
                        art='<img class="shot abs" src=win_picker.png style="left:478px;top:40px;width:566px;height:480px">')

SETS = []  # the set of a whole class, in the game's pictures
for cls, rgb, name, ids in class_sets.read_sets():
    if cls in ("MAGE", "WARRIOR", "WARLOCK", "DRUID", "PRIEST", "HUNTER"):
        art("set%d_side" % len(SETS), ids[0])
        art("set%d_top" % len(SETS), ids[2])
        SETS.append((name, cls.capitalize(), "#%02x%02x%02x" % rgb))


def set_tile(n):
    name, cls, rgb = SETS[n]
    x = arc("set%d_side" % n, 143, 156, 72, 160) + arc("set%d_side" % n, 143, 156, 72, 160, right=True) + img("set%d_top" % n, 68, 2, 150, 75)
    return ('<div>%s<div class=lab style="margin-top:6px;text-align:center"><span style="color:%s">%s</span> &middot; %s</div></div>'
            % (tile(318, 272, "felwood.jpg", 1.3, 160, 1.5, x), rgb, cls, name))


C["09_sets"] = card("One click, one look", "Pictures and colours change together. A set for every spec, and one more for each class.", kind="top", note=NOTE,
    art='<div class=abs style="left:62px;top:180px;width:996px;display:flex;justify-content:space-between">' + "".join(set_tile(n) for n in (0, 1, 4)) + '</div>')

CLASSES = [
    ("Mage", "#69ccf0", 8, "Hot Streak, Fingers of Frost, frozen target, Missile Barrage, Clearcasting"),
    ("Warrior", "#c79c6e", 6, "Overpower, Revenge, Execute, Victory Rush, Raging Blow, Bloodthrill"),
    ("Rogue", "#fff569", 5, "Riposte, Ghostly Strike, Remorseless Attacks, Shank, 5 combo points"),
    ("Warlock", "#9482c9", 3, "Shadow Trance (Nightfall), Decimation, Drain Soul and Shadowburn"),
    ("Priest", "#ffffff", 4, "Searing Light, Inner Focus, Blackout, Focused Casting"),
    ("Druid", "#ff7d0a", 4, "Eclipse, Omen of Clarity, Nature's Grace, 5 combo points"),
    ("Shaman", "#3f8cff", 6, "Maelstrom Weapon, Stormstrike, Elemental Focus, Elemental Mastery"),
    ("Paladin", "#f58cba", 7, "Hammer of Wrath, Infusion of Light, Vengeance, Reckoning, Exorcism"),
    ("Hunter", "#abd473", 3, "Counterattack, Mongoose Bite, Rapid Killing and Quick Shots")]
C["10_classes"] = card("51 procs, nine classes", "46 for the classes, five for everyone.", "", kind="top", scene="bg_forest.jpg",
    art='<div class=abs style="left:90px;top:170px;width:940px">' + "".join(
        '<div class=row style="height:37px;border-top:1px solid #a07c3a55;font-size:25px;white-space:nowrap;text-shadow:0 2px 4px #000"><span style="width:130px;color:%s">%s</span>'
        '<span class=gold style="width:52px">%d</span><span>%s</span></div>' % (c, n, k, t) for n, c, k, t in CLASSES) + '</div>')

BUFFS = ["Power Infusion", "Berserking", "Ephemeral Power"]


def custom(t):
    mx, my = path(t, [(0, 1010, 470), (.4, 1010, 470), (1.4, 985, 137), (2.2, 985, 137), (3.0, 1010, 470)])
    down, a = 1.6 < t < 1.85, fades(t, 1.85, 6.2, 6.6)
    rows = "".join('<div class=row style="height:58px;justify-content:space-between;font-size:27px;text-shadow:1px 2px 0 #000"><span>%s</span>%s</div>'
                   % (n, red("+ Add", 46, down and not i)) for i, n in enumerate(BUFFS))
    x = '<div class="plate abs" style="left:560px;top:62px;width:490px;padding:14px 26px 12px"><div style="font-size:26px;color:#ffd100;text-shadow:1px 2px 0 #000">Recent buffs seen on you</div>%s</div>' % rows
    x += arc("arc_holy", CX + 35, 408, 122, 236, 1, False, a) + arc("arc_holy", CX + 35, 408, 122, 236, 1, True, a)
    if a:
        x += num("%d" % (15 - int(t - 1.85)), CX + 35 - 122, 488, 32, "opacity:%.2f" % a)
    return card("Any buff can glow", "A trinket, a friend's spell, your own cooldown: one click adds it.", "From then on it lights up like a proc.",
                scene="custom.jpg", light=1.5, art=x + mouse(mx, my, 54), note=NOTE)


cover("122026_163322", (664, 317, 1169, 687), "custom", size=(1515, 1110), ext="jpg")
C["11_custom"] = Film(custom, 7, 3.6)

MENU = ["Options", "AddOns", "Edit Mode", "Support", "Macros"]


def settings(t):
    """Esc, Edit Mode, drag the box, Save: the arcs stay where they were put"""
    menu, edit = fades(t, .3, 1.75, 1.95), fades(t, 1.9, 5.75, 6.0)
    k = part(t, 3.0, 4.2)
    bx, by = CX - 100 * (1 - k), 350 + 22 * (1 - k)
    mx, my = path(t, [(0, 1010, 480), (.5, 1010, 480), (1.4, CX + 40, 271), (2.0, CX + 40, 271), (2.8, CX - 70, 420), (3.0, CX - 70, 420), (4.2, CX + 30, 398),
                      (4.5, CX + 30, 398), (5.3, 985, 103), (5.8, 985, 103), (6.8, 1010, 480)])
    x = ""
    if edit > 0:
        x += '<div class=abs style="left:380px;top:9px;width:731px;height:542px;opacity:%.2f;mask-image:linear-gradient(90deg,#0000,#000 25%%);background:repeating-linear-gradient(90deg,#fff5 0 1px,#0000 1px 52px) 26px 0,repeating-linear-gradient(#fff5 0 1px,#0000 1px 52px) 0 29px"></div>' % edit
    a = edit if t < 5 else fades(t, 1.9, 7.6, 8.0)
    x += arc("arc_fire", bx, by, 130, 260, 1, False, a) + arc("arc_fire", bx, by, 130, 260, 1, True, a)
    if edit > 0:
        x += ('<div class="abs name" style="left:%.1fpx;top:%.1fpx;width:370px;height:300px;border:16px solid #0000;border-image:url(edit_%s.png) 16 fill stretch;display:grid;place-items:center;font-size:23px;text-shadow:1px 2px 0 #000;opacity:%.2f">Spell Forever</div>'
              % (bx - 185, by - 150, "yellow" if t > 2.85 else "blue", edit))
        x += ('<div class="plate abs" style="left:800px;top:34px;width:260px;height:102px;text-align:center;padding-top:12px;opacity:%.2f"><div class=name style="font-size:21px;margin-bottom:7px">HUD Edit Mode</div>%s</div>'
              % (edit, red("Save", 42, 5.45 < t < 5.7, "width:190px")))
    if menu > 0:
        x += ('<div class="plate abs" style="left:%dpx;top:118px;width:270px;padding:16px 0 14px;text-align:center;opacity:%.2f"><div class="name gold" style="font-size:22px;margin-bottom:8px">Game Menu</div>%s</div>'
              % (CX - 135, menu, "".join('<div style="height:49px">%s</div>' % red(m, 45, m == "Edit Mode" and 1.5 < t < 1.75, "width:220px") for m in MENU)))
    say = "1. Esc, then Edit Mode" if t < 1.95 else "2. Drag the box" if t < 4.5 else "3. Save" if t < 5.9 else "There it lights up"
    x += '<div class="abs lab" style="left:%dpx;top:%dpx;width:460px;text-align:center;font-size:28px">%s</div>' % ((CX - 230, 56, say) if t < 1.95 or t >= 5.95 else (400, 62, say))
    return card("Make it yours", "Put it where you want it, in the game's own Edit Mode.", "All of it as one box, or each picture and bar by itself.",
                scene="felwood.jpg", light=1.5, art=x + mouse(mx, my, 56), note=NOTE)


C["12_settings"] = Film(settings, 8.4, 3.7, fps=10)

HITS = [(1.0, 214), (1.9, 168), (2.7, 236), (3.6, 121), (4.4, 111)]


def shield(t):
    amount, x = 850.0, ""
    for at, hit in HITS:
        amount -= hit * part(t, at, at + .25)
        if at <= t < at + .8:
            x += num("-%d" % hit, CX + 130, 250 - 70 * (t - at), 34, "color:#ff5a46;opacity:%.2f" % (1 - part(t, at + .45, at + .8)))
    a = fades(t, .2, 4.7, 5.1)
    x += arc("arc_frost", CX, 340, 165, 320, amount / 850, False, a)
    return card("Your shield,<br>live", "The bar empties with every hit.", "The number is the damage it still takes. For Ice Barrier and Power Word: Shield. WoW Forever only.",
                scene="prison.jpg", light=1.5, art=x + (num("%d" % amount, CX - 165, 470, 38, "opacity:%.2f" % a) if amount >= 1 else ""), note=NOTE)


C["13_shield"] = shield(2.4)


def bars(t):
    """Ice Barrier next to the character, Mana Shield behind it: when the barrier is gone, the other one moves in"""
    fire = 1 - .3 * part(t, .8, 1.05) - .4 * part(t, 1.6, 1.85) - .3 * part(t, 2.4, 2.65)
    ice = 1 - .45 * part(t, 3.0, 3.25) - .55 * part(t, 3.8, 4.05)
    ia, fa = (1 - part(t, 4.05, 4.4)) + part(t, 6.6, 6.9), (1 - part(t, 2.65, 3.0)) + part(t, 6.6, 6.9)
    if t >= 6.5:
        fire = ice = 1
    near = part(t, 4.3, 4.65) * (1 - part(t, 6.4, 6.7))
    mx = CX - 215 + 85 * near
    x = arc("arc_frost", CX, 360, 130, 270, ice, False, ia) + arc("ward_fire", CX, 360, 130, 270, fire, True, fa) + arc("ward_mana", mx + 130, 360, 130, 270)
    if ice > .01:
        x += num("%d" % (850 * ice), CX - 125, 480, 30, "opacity:%.2f" % ia)
    if fire > .01:
        x += num("%d" % (799 * fire), CX + 130, 480, 30, "opacity:%.2f" % fa)
    x += num("%ds" % (48 - int(t)), mx - 8, 480, 30)
    say = "Fire damage goes off the Fire Ward" if t < 2.8 else "The rest goes off the Ice Barrier" if t < 4.2 else "One ends, the next moves in" if t < 6.4 else ""
    return card("Wards have bars too", "Damage, charges or time: each shows what is left.", "Fire Ward, Mana Shield, Holy Shield, Lightning Shield, Evasion, Barkskin and more.",
                scene="felwood.jpg", light=1.5, art=x + '<div class="abs lab" style="left:%dpx;top:56px;width:460px;text-align:center;font-size:28px">%s</div>' % (CX - 230, say), note=NOTE)


C["14_bars"] = Film(bars, 7, 1.2)


def seal(t):
    a, grow = part(t, .2, .45) * (1 - part(t, 4.2, 4.5)), 1 + .3 * (1 - part(t, .2, .5))
    w, y = 330 * grow, 462
    x = img("seal_fire", CX - w / 2, y - w / 4, w, w / 2, "opacity:%.2f" % a)
    left = 4 - int(t - .2)
    if .3 < t < 4.2:
        x += num("%d" % left, CX + 2, y - 15, 34)
    if 4.1 < t < 4.9:
        z = 230 * math.sin(math.pi * (t - 4.1) / .8)
        x += img("star_gold", CX - z / 2, y - z / 2, z, z, "mix-blend-mode:screen")
    return card("Your Seal,<br>in sight", "One frame for all Seals, with its seconds.", "When it ends it goes with a star, a burst, a drop or softly. You choose.",
                scene="camp.jpg", light=1.25, art=x, note=NOTE)


C["15_seal"] = seal(1.4)


def mana(t):
    """The Seal is cast, its button counts down while the key does nothing, then it lights up: press again (and from the start)"""
    cast, ready, tries = .7, 5.6, (2.0, 2.8, 3.6)
    z, y = 176, 222
    runs = cast <= t < ready
    down = any(p <= t < p + .22 for p in tries + (cast - .1,))
    x, s = "", z * 1.42  # (the frame of this big button is wider than the one on a bar)
    k = .94 if down else 1
    left = 1 - (t - cast) / (ready - cast) if runs else 0
    # the game's shadow of a cooldown: what is left of the time, clockwise
    shade = '<b class=abs style="inset:4%%;background:conic-gradient(#0000 %.1f%%,#000000a3 0)"></b>' % (100 - left * 100) if runs else ""
    face = icon("seal", z, shade + "<i>E</i>")
    x += '<div class=abs style="left:%.1fpx;top:%.1fpx;width:%dpx;height:%dpx;transform:scale(%.2f);filter:brightness(%.2f)">%s</div>' % (CX - z / 2, y - z / 2, z, z, k, .8 if down else 1, face)
    x += num("%d" % math.ceil(left * 25), CX, y - 34, 68) if runs else sheet(0, t, CX - s / 2, y - s / 2, s)
    # the mana: spent by the cast, untouched by the presses that cast nothing
    full = 1 - .2 * part(t, cast, cast + .25) + .2 * part(t, 1.2, 5.4)
    x += ('<div class=abs style="left:%dpx;top:430px;width:300px;height:24px;border:2px solid #000;border-radius:3px;background:#0a1024"><div style="width:%.1f%%;height:100%%;background:url(mana.png) 0/296px 100%%"></div></div>'
          % (CX - 150, full * 100))
    say = "Cast once" if t < 1.7 and t >= cast else "Pressed again: no mana lost" if runs and t < 4.6 else "" if runs else "Now it lights up: press"
    return card("Paladins: save your mana", "Your Seal's button counts down. Until the last seconds its key casts nothing.",
                "WoW Forever. Tick the lock and give the Seal a key: a mouse click always casts.",
                scene="bg_forest.jpg", light=.8, art=x + '<div class="abs lab" style="left:%dpx;top:366px;width:520px;text-align:center;font-size:31px">%s</div>' % (CX - 260, say), note=NOTE)


C["17_mana"] = Film(mana, 7.0, 2.1, fps=10)


# every Seal, and its three rows on the Spells tab
crop("seal_settings", (34, 264, 768, 397), "seal_rows", (1996, 362), True)
SEALS = [("Righteousness", 20154), ("Crusader", 21082), ("Command", 20375), ("Fury", 20163), ("Justice", 20164), ("Light", 20165), ("Wisdom", 20166)]
if not all(os.path.exists(os.path.join(SRC, "seal_%s.png" % n.lower())) for n, _ in SEALS):
    import game_art
    game_art.save({"seal_" + n.lower(): i for n, i in SEALS}, {}, {})
C["18_seals"] = card("Works with every Seal", "A picture, a countdown and, on WoW Forever, a lock for its key. Mouse clicks still cast.", "", kind="top", scene="bg_forest.jpg",
    art='<img class="shot abs" src=seal_rows.png style="left:61px;top:168px;width:998px;height:181px">'
        '<div class=abs style="left:61px;top:366px;width:998px;display:flex;justify-content:space-between">'
        + "".join('<div style="width:138px;text-align:center">%s<div class=lab style="font-size:21px;margin-top:8px">%s</div></div>' % (icon("seal_" + n.lower(), 80), n) for n, _ in SEALS) + '</div>'
        '<div class="abs lab" style="left:61px;top:496px;width:998px;text-align:center;font-size:24px;color:#ffe08a">Pressed the wrong one? Switch at once: only the Seal that is on is locked.</div>')


# from one Seal to another (cut out of two of the player's screenshots)
def switch_panel(x, n, say):
    return ('<img class="shot abs" src=switch%d_frame.png style="left:%dpx;top:172px;width:236px;height:110px">'
            '<div class="abs lab" style="left:%dpx;top:293px;width:470px;text-align:center">%s</div>'
            '<img class="shot abs" src=switch%d_bar.png style="left:%dpx;top:334px;width:470px;height:%dpx">' % (n, x + 117, x, say, n, x, 188 if n == 1 else 182))


C["19_switch"] = card("Switch Seals at once", "Only the Seal that is on is locked. Any other one casts right away.", "", kind="top", scene="bg_forest.jpg",
    art=switch_panel(70, 1, "Command is on: E and 2 count") + switch_panel(580, 2, "Press F: Righteousness is on"))


# what the other classes keep up: name, spell, class, its colour, key, the number it starts with, when it lights up
KEEP = [("shout", 11551, "Battle Shout", "Warrior", "#d9b48a", "R", 170, 3.3), ("slice", 6774, "Slice and Dice", "Rogue", "#fff468", "3", 18, 4.2),
        ("totem", 10438, "Totems", "Shaman", "#5aa2ff", "F", 50, 5.1)]
if not all(os.path.exists(os.path.join(SRC, "keep_%s.png" % k[0])) for k in KEEP):
    import game_art
    game_art.save({"keep_" + k[0]: k[1] for k in KEEP}, {}, {})


def keep(t):
    """Three buttons count down, light up one after the other, and are pressed again (and from the start)"""
    z, y, x = 150, 262, ""
    s = z * 1.42
    for i, (name, _, spell, who, rgb, key, most, ready) in enumerate(KEEP):
        cx = 230 + 330 * i
        left = 1 - t / ready
        down = 6.55 <= t < 6.85
        shade = '<b class=abs style="inset:4%%;background:conic-gradient(#0000 %.1f%%,#000000a3 0)"></b>' % (100 - left * 100) if left > 0 else ""
        x += '<div class=abs style="left:%.1fpx;top:%.1fpx;width:%dpx;height:%dpx;transform:scale(%.2f);filter:brightness(%.2f)">%s</div>' % (
            cx - z / 2, y - z / 2, z, z, .94 if down else 1, .8 if down else 1, icon("keep_" + name, z, shade + "<i>%s</i>" % key))
        x += num("%d" % math.ceil(left * most), cx, y - 30, 60) if left > 0 else sheet(0, t, cx - s / 2, y - s / 2, s)
        x += ('<div class="abs lab" style="left:%dpx;top:374px;width:320px;text-align:center;font-size:32px">%s</div>'
              '<div class="abs lab" style="left:%dpx;top:414px;width:320px;text-align:center;font-size:24px;color:%s">%s</div>' % (cx - 160, spell, cx - 160, rgb, who))
    say = "Still on: wait" if t < KEEP[0][7] else "Lit: press it again"
    return card("Know when to press again", "The button counts down while it is on, and lights up for its last seconds.", "", kind="top", scene="bg_forest.jpg",
                art=x + '<div class="abs lab" style="left:61px;top:476px;width:998px;text-align:center;font-size:27px;color:#ffe08a">%s</div>' % say, note=NOTE)


C["20_keep"] = Film(keep, 7.0, 3.8, fps=10)


def camera(zoom, k, cy, title):
    x = arc("arc_fire", 224, cy, 70 * k, 146 * k) + arc("arc_fire", 224, cy, 70 * k, 146 * k, right=True)
    return '<div>%s<div class=lab style="margin-top:6px;text-align:center">%s</div></div>' % (tile(480, 290, "felwood.jpg", zoom, cy, 1.5, x), title)


C["16_camera"] = card("It follows the camera", "Come closer, and the pictures grow and make room. On a mount they stand higher.", kind="top", note=NOTE,
    art='<div class=abs style="left:64px;top:178px;width:992px;display:flex;justify-content:space-between">' + camera(1.14, 1.1, 150, "From afar") + camera(1.75, 1.75, 135, "Up close") + '</div>')

render(C)
