"""Ground that gives out light: magic painted into the game's ground texture (Dalaran's purple ring), found by its colour
in the places the preset lists ("glow_places"), never by colour alone, as plenty of plain ground is purple too. Writes
glow.png (where the ground glows, over colour_hi.png) and glow.json (a light for each patch of it, on a grid fixed to
the world, so neighbouring blocks place the same lights), for blend_render.py. Run after hires.py.
Usage: python glow.py folder x y n   (the block blend_prep.py made for x y n)"""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter
Image.MAX_IMAGE_PIXELS = None
TILE = 1600 / 3
STEP = 12.0                 # yards between the lights along it


def purple(a):
    """Violet: blue well over green, red over it too, and bright enough to be light rather than shade."""
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    return (b > g * 1.35) & (r > g * 1.15) & (b > 60)


HUES = {"purple": purple}


def main():
    folder, x, y, n = Path(sys.argv[1]), *(int(v) for v in sys.argv[2:5])
    x0, y0, tiles = x - 1, y - 1, n + 2
    places = json.loads((Path(__file__).parent / "preset.json").read_text()).get("glow_places", [])
    near = [p for p in places if x0 - p["r"] < p["x"] < x0 + tiles + p["r"] and y0 - p["r"] < p["y"] < y0 + tiles + p["r"]]
    for f in ("glow.png", "glow.json"):
        (folder / f).unlink(missing_ok=True)
    if not near:
        return
    im = Image.open(folder / "colour_hi.png").convert("RGB")
    k = im.width / tiles                                       # pixels a tile
    mask, lights = np.zeros((im.height, im.width), bool), []
    for p in near:
        box = [int(np.clip(v * k, 0, im.width)) for v in (p["x"] - p["r"] - x0, p["y"] - p["r"] - y0, p["x"] + p["r"] - x0, p["y"] + p["r"] - y0)]
        if box[2] <= box[0] or box[3] <= box[1]:
            continue
        hit = HUES[p["hue"]](np.asarray(im.crop(box)).astype(np.float32))
        # lone specks are not the ring: a pixel needs company
        hit &= np.asarray(Image.fromarray((hit * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(4))) > 60
        mask[box[1]:box[3], box[0]:box[2]] |= hit
        jj, ii = np.nonzero(hit)
        if not len(jj):
            continue
        # one light at the middle of the glow in each world-fixed cell, as strong as there is glow in it
        e, s = (ii + box[0]) / k * TILE, (jj + box[1]) / k * TILE
        ci, cj = ((e + x0 * TILE) // STEP).astype(int), ((s + y0 * TILE) // STEP).astype(int)
        cells, idx, count = np.unique(np.stack([ci, cj], 1), axis=0, return_inverse=True, return_counts=True)
        idx = idx.reshape(-1)
        area = count * (TILE / k) ** 2                          # square yards of glow
        for c in np.nonzero(area > 4)[0]:
            m = idx == c
            lights.append(dict(east=round(float(e[m].mean()), 2), north=round(float(-s[m].mean()), 2),
                               area=round(float(area[c]), 1), colour=p["colour"], power=p.get("power", 1.0)))
    if not mask.any():
        return
    Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2)).save(folder / "glow.png")
    (folder / "glow.json").write_text(json.dumps(lights))
    print("glow:", ", ".join(p["name"] for p in near), "-", len(lights), "lights")


if __name__ == "__main__":
    main()
