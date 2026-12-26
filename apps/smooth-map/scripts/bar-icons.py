"""The icons on the map's bottom bar (SmoothMap/Bar.lua), drawn here: python scripts/bar-icons.py

White on clear, 32 px, as Bar/<name>.tga; the addon gives them their colour. Needs Pillow."""
import math
from pathlib import Path

from PIL import Image, ImageDraw

SIDE, FINE = 32, 16                 # pixels, and how many times as large they are drawn first; the shapes below are on 64 by 64
K = SIDE * FINE / 64


def new():
    m = Image.new("L", (SIDE * FINE,) * 2, 0)
    return m, ImageDraw.Draw(m)


def disc_(d, x, y, r, fill=255):
    d.ellipse([(x - r) * K, (y - r) * K, (x + r) * K, (y + r) * K], fill=fill)


def shape(d, points):
    d.polygon([(x * K, y * K) for x, y in points], fill=255)


def turned(angle):
    c, s = math.cos(angle), math.sin(angle)
    return lambda out, aside: (32 + c * out - s * aside, 32 + s * out + c * aside)


def sun():
    m, d = new()
    disc_(d, 32, 32, 12.5)
    for i in range(8):
        p = turned(i * math.pi / 4)
        shape(d, [p(17, -3.6), p(28, 0), p(17, 3.6)])
    return m


def moon():
    m, d = new()
    disc_(d, 30, 32, 21)
    disc_(d, 40, 26, 18, 0)
    return m


def find():
    m, d = new()
    disc_(d, 32, 32, 20)
    disc_(d, 32, 32, 14.5, 0)
    for i in range(4):
        p = turned(i * math.pi / 2)
        shape(d, [p(13, -2.8), p(28, -2.8), p(28, 2.8), p(13, 2.8)])
    disc_(d, 32, 32, 5.5)
    return m


def cog():
    m, d = new()
    disc_(d, 32, 32, 19)
    for i in range(8):
        p = turned(i * math.pi / 4 + math.pi / 8)
        shape(d, [p(15, -6.5), p(27, -4.4), p(27, 4.4), p(15, 6.5)])
    disc_(d, 32, 32, 8.5, 0)
    return m


def you():
    m, d = new()
    shape(d, [(32, 7), (51, 54), (32, 43), (13, 54)])
    return m


def pointer():
    m, d = new()
    shape(d, [(16, 8), (16, 50), (26.5, 40.5), (33.5, 56), (41, 52.6), (34, 37.5), (48, 37)])
    return m


def disc():
    m, d = new()
    disc_(d, 32, 32, 30)
    return m


if __name__ == "__main__":
    folder = Path(__file__).resolve().parent.parent / "SmoothMap" / "Bar"
    folder.mkdir(exist_ok=True)
    white = Image.new("L", (SIDE, SIDE), 255)
    for draw in (sun, moon, find, cog, you, pointer, disc):
        Image.merge("RGBA", [white] * 3 + [draw().resize((SIDE, SIDE), Image.LANCZOS)]).save(folder / f"{draw.__name__}.tga")
