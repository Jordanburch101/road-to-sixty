"""Draws what the relief probe would put on screen, without the game: preview.lua runs the probe's own code and says
which texture goes where, and this paints it from the BLP and TGA files build-relief.py wrote, filtered as a graphics
card does (the two nearest mipmaps mixed).

  python scripts/preview.py <out.png> <map> <world x> <world y> <zoom> [flat]
  python scripts/preview.py <out.png> map <download cache> <map> <world x> <world y> <zoom> [flags]

The second draws the whole journey map on the relief instead (preview-map.lua, which has the flags); the renderer's
download cache has the client's tables of maps. The game's own icons aren't here: they show as plain squares. Needs
luajit, Pillow and numpy.
"""
import csv
import math
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FILES = {}


def mips(name):
    """A texture's mipmaps as float pictures, or None for a file that isn't there. The game's folder is ours."""
    if name in FILES:
        return FILES[name]
    path = ROOT / "/".join(name.replace("\\", "/").split("/")[2:])
    out = None
    if path.with_suffix(".blp").exists():
        data, out = path.with_suffix(".blp").read_bytes(), []
        kind, (w, h) = data[8], struct.unpack_from("<2I", data, 12)
        offsets, sizes = struct.unpack_from("<16I", data, 20), struct.unpack_from("<16I", data, 84)
        for i in range(16):
            if sizes[i]:
                out.append(level(data[offsets[i]:offsets[i] + sizes[i]], max(1, w >> i), max(1, h >> i), kind))
    elif path.with_suffix(".tga").exists():
        out = [np.asarray(Image.open(path.with_suffix(".tga")).convert("RGB")).astype(np.float32)]
    FILES[name] = out
    return out


def level(data, w, h, kind):
    """One mipmap, read by the format's own rules rather than by Pillow, which wrote none of it either."""
    if kind == 3:
        return np.frombuffer(data, np.uint8).reshape(h, w, 4)[..., 2::-1].astype(np.float32)
    b = np.frombuffer(data, [("c", "<u2", 2), ("bits", "<u4")])
    c = b["c"].astype(int)
    ends = np.stack([(c >> 11) * 255 / 31, (c >> 5 & 63) * 255 / 63, (c & 31) * 255 / 31], -1)
    e0, e1 = ends[:, 0], ends[:, 1]
    four = (c[:, 0] > c[:, 1])[:, None]
    colours = np.stack([e0, e1, np.where(four, (2 * e0 + e1) / 3, (e0 + e1) / 2),
                        np.where(four, (e0 + 2 * e1) / 3, [255, 0, 255])], 1)     # see-through shows as pink
    pick = b["bits"][:, None] >> (2 * np.arange(16, dtype=np.uint32)) & 3
    bw, bh = (w + 3) // 4, (h + 3) // 4
    px = np.take_along_axis(colours, pick[..., None].astype(int), 1).reshape(bh, bw, 4, 4, 3)
    return px.swapaxes(1, 2).reshape(bh * 4, bw * 4, 3)[:h, :w].astype(np.float32)


def sample(image, u, v):
    h, w = image.shape[:2]
    x, y = np.clip(u * w - 0.5, 0, w - 1), np.clip(v * h - 0.5, 0, h - 1)
    i, j = np.minimum(x.astype(int), max(w - 2, 0)), np.minimum(y.astype(int), max(h - 2, 0))
    fx, fy = (x - i)[None, :, None], (y - j)[:, None, None]
    i1, j1 = np.minimum(i + 1, w - 1), np.minimum(j + 1, h - 1)
    top = image[j][:, i] * (1 - fx) + image[j][:, i1] * fx
    return top * (1 - fy) + (image[j1][:, i] * (1 - fx) + image[j1][:, i1] * fx) * fy


def paint(out, box, l, t, r, b, colour=None, coords=None, name=None, alpha=1):
    x0, x1 = max(math.ceil(l - 0.5), box[0]), min(math.ceil(r - 0.5), box[2])
    y0, y1 = max(math.ceil(t - 0.5), box[1]), min(math.ceil(b - 0.5), box[3])
    if x1 <= x0 or y1 <= y0:
        return
    if colour is not None:
        out[y0:y1, x0:x1] = out[y0:y1, x0:x1] * (1 - alpha) + np.float32(colour) * 255 * alpha
        return
    files = mips(name)
    if files is None:
        out[y0:y1, x0:x1] = (0, 255, 0) if "RoadToSixty_Relief" in name else (255, 230, 80)
        return
    u = coords[0] + (np.arange(x0, x1) + 0.5 - l) / (r - l) * (coords[1] - coords[0])
    v = coords[2] + (np.arange(y0, y1) + 0.5 - t) / (b - t) * (coords[3] - coords[2])
    texels = files[0].shape[1] * (coords[1] - coords[0]) / (r - l)      # a screen pixel covers
    lod = min(max(math.log2(texels), 0), len(files) - 1)
    a, f = int(lod), lod - int(lod)
    im = sample(files[a], u, v)
    if f:
        im = im * (1 - f) + sample(files[a + 1], u, v) * f
    out[y0:y1, x0:x1] = im


def maps(cache):
    """The client's maps (name, kind, parent, and the world yards they cover) as build/maps.lua."""
    def table(name):
        with open(next(Path(cache).glob(f"*-{name}.csv")), encoding="utf8") as f:
            return list(csv.DictReader(f))
    placed = {r["UiMapID"]: r for r in reversed(table("UiMapAssignment")) if r["OrderIndex"] == "0"}
    lines = ["return {"]
    for m in table("UiMap"):
        e, at = placed.get(m["ID"]), ""
        if e and m["Type"] != "1":
            at = (f', c = {e["MapID"]}, south = {e["Region_0"]}, east = {e["Region_1"]}, '
                  f'north = {e["Region_3"]}, west = {e["Region_4"]}')
        lines.append(f'    [{m["ID"]}] = {{ name = "{m["Name_lang"]}", type = {m["Type"]}, parent = {m["ParentUiMapID"]}{at} }},')
    out = ROOT / "build" / "maps.lua"
    out.parent.mkdir(exist_ok=True)
    out.write_text("\n".join(lines + ["}", ""]), encoding="utf8")
    return str(out)


def main():
    what = ["scripts/preview.lua", *sys.argv[2:]]
    if sys.argv[2] == "map":
        what = ["scripts/preview-map.lua", maps(sys.argv[3]), *sys.argv[4:]]
    run = subprocess.run(["luajit", *what], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf8")
    print("\n".join(l for l in run.stderr.splitlines() if "RoadToSixty|r" not in l))
    if run.returncode:
        sys.exit(1)
    rows = run.stdout.splitlines()
    out = np.full((1080, 1920, 3), 40, np.float32)
    clip = [round(float(v)) for v in rows[0].split("\t")[1:]]
    font = ImageFont.load_default(size=14)
    shown = {}
    pen = None          # lines and text in a row are drawn on one picture, put back before the next texture
    def lift():
        nonlocal pen
        if pen:
            whole, box = pen[0], pen[2]
            out[box[1]:box[3], box[0]:box[2]] = np.asarray(whole)
            pen = None
    for row in rows[1:]:
        kind, inside, *f = row.split("\t")
        box = tuple(clip) if inside.startswith("1") else (0, 0, 1920, 1080)
        shown[kind] = shown.get(kind, 0) + 1
        if kind in ("tex", "fill"):
            lift()
            n = [float(v) for v in f[:8]]
            if kind == "tex":
                paint(out, box, *n[:4], coords=n[4:], name=f[8])
            else:
                paint(out, box, *n[:4], colour=n[4:7], alpha=n[7])
            continue
        if not pen or pen[2] != box:
            lift()
            im = Image.fromarray(np.clip(np.rint(out), 0, 255).astype(np.uint8)).crop(box)
            pen = im, ImageDraw.Draw(im, "RGBA"), box
        d = pen[1]
        if kind == "line":
            x0, y0, x1, y1, width, r, g, b, alpha = (float(v) for v in f)
            d.line((x0 - box[0], y0 - box[1], x1 - box[0], y1 - box[1]),
                   tuple(int(max(0, min(1, c)) * 255) for c in (r, g, b, alpha)), max(1, round(width)))
        else:
            d.text((float(f[0]) - box[0], float(f[1]) - box[1]), f[2].replace("\\194\\183", "-"), (255, 255, 255), font,
                   stroke_width=1, stroke_fill=(0, 0, 0))
    lift()
    Image.fromarray(np.clip(np.rint(out), 0, 255).astype(np.uint8)).save(sys.argv[1])
    print(sys.argv[1], shown, "textures:", sorted({r.split("\t")[-1].split("Tiles\\")[1] for r in rows if "Tiles\\" in r})[:6])


if __name__ == "__main__":
    main()
