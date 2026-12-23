"""Draws the nine class sets as they stand around the character, from the game's own pictures and Data.lua:
    python tools/gallery/class_sets.py      (media/class_sets.jpg)
"""
import io
import os
import re

from PIL import Image, ImageDraw, ImageFilter, ImageFont

import game_art

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
W, H, GAP = 600, 452, 14


def font(name, size):
    return ImageFont.truetype(name, size)


def read_sets():
    text = io.open(os.path.join(ROOT, "SpellForever", "Data.lua"), encoding="utf-8").read()
    files = {m[0]: int(m[1]) for m in re.findall(r'\{ id = "(blizz_\w+)".*?fileId = (\d+)', text)}
    colors = {m[0]: tuple(int(float(x) * 255) for x in m[1].split(",")) for m in re.findall(r'\{ id = "([A-Z]+)",\s+name = .*?color = \{ ([\d., ]+) \}', text)}
    sets, cls = [], None
    for line in text[text.index("ns.SPEC_SETS = {"):].split("\n"):
        head = re.match(r"\t([A-Z]+) = \{$", line)
        cls = head.group(1) if head else cls
        if "both = true" in line:
            get = dict(re.findall(r'(\w+) = "([^"]*)"', line))
            sets.append((cls, colors[cls], get["name"], [files[get[k]] for k in ("side", "sideAlt", "crown", "crownAlt")]))
    return sets


def panel(cls, color, name, art):
    """The main pictures at their places, below them the two for what comes beside the main proc"""
    out = Image.new("RGBA", (W, H), (24, 25, 22, 255))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse((W // 2 - 210, 60, W // 2 + 210, 400), fill=(62, 60, 46, 255))
    out.alpha_composite(glow.filter(ImageFilter.GaussianBlur(70)))
    side, side2, crown, crown2 = art
    cx, big = W // 2, side.resize((142, 284), Image.LANCZOS)
    out.alpha_composite(big, (cx - 252, 96))
    out.alpha_composite(big.transpose(Image.FLIP_LEFT_RIGHT), (cx + 110, 96))
    out.alpha_composite(crown.resize((292, 146), Image.LANCZOS), (cx - 146, 56))
    out.alpha_composite(side2.resize((66, 132), Image.LANCZOS), (cx - 98, 252))
    out.alpha_composite(crown2.resize((136, 68), Image.LANCZOS), (cx - 34, 284))
    d = ImageDraw.Draw(out)
    d.rectangle((0, 0, W, 42), fill=(12, 12, 15, 255))
    d.text((16, 9), cls, font=font("segoeuib.ttf", 19), fill=color)
    d.text((W - 16, 10), name, font=font("segoeuib.ttf", 17), fill=(240, 222, 170), anchor="ra")
    d.text((cx, 212), "main proc", font=font("segoeui.ttf", 14), fill=(176, 176, 168), anchor="mm")
    d.text((cx, 400), "for what comes beside it", font=font("segoeui.ttf", 14), fill=(176, 176, 168), anchor="mm")
    d.rectangle((0, 0, W - 1, H - 1), outline=tuple(c // 2 for c in color), width=2)
    return out


if __name__ == "__main__":
    game, sets = game_art.Casc("wowf"), read_sets()
    sheet = Image.new("RGB", (W * 3 + GAP * 4, H * 3 + GAP * 4), (8, 8, 11))
    for i, (cls, color, name, ids) in enumerate(sets):
        art = [game_art.picture(game.get(k)).convert("RGBA") for k in ids]
        sheet.paste(panel(cls, color, name, art).convert("RGB"), (GAP + i % 3 * (W + GAP), GAP + i // 3 * (H + GAP)))
    sheet.save(os.path.join(ROOT, "media", "class_sets.jpg"), quality=92)
    print(len(sets), "sets")
