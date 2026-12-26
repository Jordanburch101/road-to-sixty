"""The names on the map, lettered as the website's (packages/map/src/names.ts), for Smooth Map's Names.lua:

  python scripts/names.py <the website's relief.json> <frizqt.ttf> <AreaTable.csv>

The font is the game's own, beside the website's map art (fonts/); AreaTable is the client's, from
https://wago.tools/db2/AreaTable/csv?build=<build>, for each town's number, by which the game says its name in other languages.
Writes Living/names.blp, a sheet with every name on it once (the game can neither space letters nor give them a glow), the same at
half the size, names_half.blp, and Names.lua. A name's picture is { left, right, top, bottom on the sheet, how wide it is and how high, in letters' sizes }, its middle
the name's; and how wide the letters alone are. Its colours are the day's: Smooth Map darkens them by night. Some seconds. The
looks and the seas' places are copied from names.ts: change both."""
import csv
import json
import math
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
import blp
from build import ADDON, BUILD, replace, write

FINE = 4                            # drawn so many times as large, then made smaller
HIGH, SIDE, BASE = 1.56, 0.6, 0.33  # a picture's height, what is left beside the letters, and their foot under its middle: letters' sizes
SHEET, TALL = 2048, 2048
INK = dict(fill="#3a2208", edge=(255, 222, 140, 0.55), wide=0.14, glow=(255, 214, 120, 0.95), small=0.8)
LOOKS = {           # and how many pixels its letters are high on the sheet
    "land": dict(INK, spaced=0.24, size=64), "sea": dict(INK, spaced=0.24, size=38),
    "zone": dict(INK, edge=(255, 222, 140, 0.75), wide=0.18, spaced=0.16, size=40),
    "town": dict(fill="#ffd84a", edge=(58, 31, 6, 1), wide=0.24, spaced=0.1, small=1, glow=None, size=28),
    "place": dict(INK, fill="#2a1604", edge=(255, 228, 158, 0.9), wide=0.3, spaced=0.07, size=25),
}
# { what, across and down in game tiles on the picture, size }: the lands' over the middle of their zones
SEAS = [("The Great Sea", 57.2, 10.2, 26), ("The Maelstrom", 57.2, 37.6, 19), ("The Veiled\nSea", 25.2, 19.4, 16), ("Zephras Isle", 56.9, 22.6, 16)]
LANDS = {0: "Eastern\nKingdoms", 1: "Kalimdor"}
ISLE = 2521


def runs(text, small):
    """A text in runs of one size: each word's first letter, and the smaller capitals after it; a little word is all small."""
    for word in re.split(r"(?<=[ \-])", text):
        if word[:1].islower():
            yield word.upper(), small
        elif word:
            yield word[0].upper(), 1
            yield word[1:].upper(), small


def letters(text, look, font):
    """Each letter, its size and where it stands, in pixels; and where the last one ends."""
    x, size, out = 0.0, look["size"] * FINE, []
    for run, tall in runs(text, look["small"]):
        f = font(size * tall)
        for i, a in enumerate(run):
            out.append((a, f, x))
            b = run[i + 1:i + 2]
            x += f.getlength(a + b) - (f.getlength(b) if b else 0) + size * look["spaced"]
    return out, x - size * look["spaced"]


def over(under, colour, cover):
    """Paint of a colour (0 to 255, and how solid) laid on a picture held as (its colours by its cover, cover)."""
    a = (cover * (colour[3] if len(colour) > 3 else 1))[..., None]
    rgb, was = under
    return rgb * (1 - a) + np.float32(colour[:3]) * a, was * (1 - a) + a


def picture(text, look, font):
    """The name's picture, RGBA with its colours carried on where nothing is, and how wide its letters are in their sizes."""
    all_, long = letters(text, look, font)
    size = look["size"] * FINE
    w, h = math.ceil((long / size + 2 * SIDE) * look["size"] / 4) * 4 * FINE, math.ceil(HIGH * look["size"] / 4) * 4 * FINE
    left, foot = (w - long) / 2, h / 2 + BASE * size
    masks = []
    for stroke in (round(look["wide"] * size / 2), 0):
        mask = Image.new("L", (w, h))
        pen = ImageDraw.Draw(mask)
        for a, f, x in all_:
            pen.text((left + x, foot), a, font=f, fill=255, anchor="ls", stroke_width=stroke)
        masks.append(mask)
    cover = lambda m: np.asarray(m, np.float32) / 255
    edge, fill = cover(masks[0]), cover(masks[1])
    out = np.zeros((h, w, 3), np.float32), np.zeros((h, w, 1), np.float32)
    if look["glow"]:
        soft = cover(masks[0].filter(ImageFilter.GaussianBlur(0.16 * size))) * look["edge"][3]
        for _ in range(2):          # (names.ts strokes twice, each with its shadow)
            out = over(over(out, look["glow"], soft), look["edge"], edge)
    else:
        out = over(out, look["edge"], edge)
    out = over(out, tuple(int(look["fill"][i:i + 2], 16) for i in (1, 3, 5)), fill)
    small = lambda v: v.reshape(h // FINE, FINE, w // FINE, FINE, -1).mean((1, 3))
    rgb, a = small(out[0]), small(out[1])
    plain = np.float32(look["glow"][:3] if look["glow"] else look["edge"][:3])
    rgb = np.where(a > 0.004, rgb / np.maximum(a, 0.004), plain)
    return np.dstack([rgb, a * 255]).clip(0, 255).round().astype(np.uint8), long / size


def dot(look):
    """The spot a town's or a place's name stands for, 64 px and as wide as the letters are high."""
    n = 64 * FINE
    y, x = (np.mgrid[0:n, 0:n] + 0.5) / n - 0.5
    r = np.hypot(x, y)
    disc = lambda radius: ((radius - r) * n).clip(0, 1)
    out = np.zeros((n, n, 3), np.float32), np.zeros((n, n, 1), np.float32)
    out = over(out, look["edge"], disc(0.25) - disc(0.09))
    out = over(out, tuple(int(look["fill"][i:i + 2], 16) for i in (1, 3, 5)), disc(0.17))
    small = lambda v: v.reshape(64, FINE, 64, FINE, -1).mean((1, 3))
    rgb, a = small(out[0]), small(out[1])
    return np.dstack([np.where(a > 0.004, rgb / np.maximum(a, 0.004), np.float32(look["edge"][:3])), a * 255]).clip(0, 255).round().astype(np.uint8)


def main():
    world = json.loads(Path(sys.argv[1]).read_text("utf-8"))
    fonts = {}
    font = lambda size: fonts.setdefault(round(size, 2), None) or fonts.__setitem__(round(size, 2), ImageFont.truetype(sys.argv[2], size)) or fonts[round(size, 2)]
    areas = {}
    for r in csv.DictReader(open(sys.argv[3], encoding="utf-8-sig")):
        areas.setdefault((r["AreaName_lang"], int(r["ContinentID"])), int(r["ID"]))
    wanted = {}                     # (kind, text) = its picture
    def want(kind, text):
        if (kind, text) not in wanted:
            wanted[kind, text] = picture(text, LOOKS[kind], font)
        return kind, text
    lines = lambda kind, text: [want(kind, line) for line in text.split("\n")]
    flat = lambda z: ((32 - z["y"] / (1600 / 3)) + world["continents"][str(z["c"])]["dx"], (32 - z["x"] / (1600 / 3)) + world["continents"][str(z["c"])]["dy"])
    lands = []
    for c, text in LANDS.items():
        own = [flat(z) for z in world["zones"] if z["c"] == c]
        mid = lambda n: (min(p[n] for p in own) + max(p[n] for p in own)) / 2
        lands.append((lines("land", text), mid(0), mid(1) * world["lean"]["cos"], 38, 1.12))
    seas = [(lines("sea", text), x, y, size, 1.2) for text, x, y, size in SEAS]
    zones = [(z["id"], want("zone", z["name"])) for z in world["zones"]] + [(ISLE, want("zone", "Zephras Isle"))]
    spots = {kind: [(want(kind, p["text"]), p, areas.get((p["text"], p["c"]), 0)) for p in world["places"] if p["kind"] == kind] for kind in ("town", "place")}
    dots = {kind: dot(LOOKS[kind]) for kind in ("town", "place")}
    # On rows of one height, the high ones first.
    pieces = [(k, p) for k, (p, _) in wanted.items()] + [(("dot", k), p) for k, p in dots.items()]
    pieces.sort(key=lambda p: (-p[1].shape[0], -p[1].shape[1]))
    sheet = np.zeros((TALL, SHEET, 4), np.uint8)
    at, rows = {}, []               # rows: [top, height, how far filled]
    foot = 0
    for key, p in pieces:
        h, w = p.shape[:2]
        row = next((r for r in rows if r[1] == h and r[2] + w <= SHEET), None)
        if not row:
            row = [foot, h, 0]
            rows.append(row)
            foot += h
            if foot > TALL:
                sys.exit("ERROR: the sheet is full")
        sheet[row[0]:row[0] + h, row[2]:row[2] + w] = p
        at[key] = (row[2], row[2] + w, row[0], row[0] + h)
        row[2] += w
    # Two files, as a picture drawn much smaller than it is flickers: Smooth Map takes the nearer one. (Colours by how solid they
    # are, or what is under the clear parts would come through.)
    whole = Image.fromarray(sheet, "RGBA").convert("RGBa").resize((SHEET // 2, TALL // 2), Image.BOX)
    solid, small = np.asarray(whole)[..., 3], np.asarray(Image.fromarray(sheet[..., :3]).resize((SHEET // 2, TALL // 2), Image.BOX)).copy()
    small = np.dstack([np.where(solid[..., None] > 0, np.asarray(whole.convert("RGBA"))[..., :3], small), solid])
    size = write(ADDON / "Living" / "names.blp", blp.encode_cover(sheet)) + write(ADDON / "Living" / "names_half.blp", blp.encode_cover(small))
    Image.fromarray(sheet).save(BUILD / "names.png")
    num = lambda v: f"{v:.5f}".rstrip("0").rstrip(".")
    def entry(key):
        box = at[key]
        one = [num(v / (SHEET if i < 2 else TALL)) for i, v in enumerate(box)]
        if key[0] != "dot":
            em = LOOKS[key[0]]["size"]
            one += [f"{(box[1] - box[0]) / em:.3f}", f"{(box[3] - box[2]) / em:.3f}", f"{wanted[key][1]:.3f}"]
        return "{ " + ", ".join(one) + " }"
    out = ["-- Generated by scripts/names.py: do not edit, and do not commit. Smooth Map's Names.lua has the form.", "SmoothMapAssets.names = {"]
    for kind, list_ in (("lands", lands), ("seas", seas)):
        out.append(f"    {kind} = {{")
        out += [f"        {{ {x * 512:.0f}, {y * 512:.0f}, {size_}, {apart}, {', '.join(entry(k) for k in keys)} }}," for keys, x, y, size_, apart in list_]
        out.append("    },")
    out += ["    zones = {", *(f"        [{i}] = {entry(k)}," for i, k in zones), "    },"]
    for kind, name in (("town", "towns"), ("place", "places")):
        out.append(f"    {name} = {{ dot = {entry(('dot', kind))},")
        out += [f"        {{ {json.dumps(p['text'])}, {area}, {p['c']}, {p['x']}, {p['y']}, {entry(k)} }}," for k, p, area in spots[kind]]
        out.append("    },")
    write(BUILD / "Names.new", "\n".join([*out, "}", ""]).encode("utf-8"))
    replace(BUILD / "Names.new", ADDON / "Names.lua")
    nameless = [k[1] for list_ in spots.values() for k, _, area in list_ if not area]
    print(f"names: {len(wanted)}, {foot} of {TALL} px, {size / 1e6:.1f} MB; without a number: {', '.join(nameless)}")


if __name__ == "__main__":
    main()
