"""A cave in its pit (cavepit.py), as rendered by city.py's cut, laid for the map: graded, its rooms lit enough to be made out, its way in left as the map
has it, and the land's turf bent over the hole's edge.

    python cavelay.py WORK MAP HILLS <id>...     WORK/<id>-in/: city.png and city_parts.png; HILLS/<id>/: city_gone.png, where the cave's own mouth stands

Writes WORK/<id>/over_plain.png, over_plain.json and rooms.png, which cavepack.py takes."""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageChops, ImageFilter

work, out, hills, ids = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4:]
sys.argv = ["city.py", str(work), str(out)]
import cavepit, city, finish
from caves import CAVES
T, cos_t = city.T, city.cos_t
man = json.loads((out / "manifest.js").read_text().split("=", 1)[1].rstrip().rstrip(";")); gx0, gy0, MP = *man["grid"], man["px"]
G = lambda im, r: im.filter(ImageFilter.GaussianBlur(r))
F = lambda im: np.asarray(im).astype(np.float32)


def mouth(c, size, x, y, px):
    """Where the cave's own way in stands, in the picture of that size with its corner at x, y of the map."""
    p = hills / c["name"] / "city_gone.png"; on = Image.new("L", size, 0)
    if not p.exists(): return on
    g = F(Image.open(p).convert("RGB")); m = Image.fromarray((((g[..., 1] > 90) & (g[..., 0] < 90)) * 255).astype(np.uint8)); (rx, ry, rw, rh), z = city.locate(c)
    DX, DY = city.adt.tiles.CONTINENTS[c["continent"]][2:]; lean = city.R["exag"] * city.tan_t / T; top = ry - z * lean - c.get("north", 0); k = rw * px / m.width
    m = m.resize((max(1, round(m.width * k)), max(1, round(m.height * k))), Image.BILINEAR); on.paste(m, (round(((rx + DX - gx0) * MP - x) * px / MP), round(((top + DY - gy0) * MP * cos_t - y) * px / MP))); return on


def whole(a, least):
    """Where the pieces of a picture's shape are that hold at least that share of it: its scraps are nothing."""
    k = 4; h, w = a.shape; s = F(Image.fromarray((a * 255).astype(np.uint8)).resize((max(1, w // k), max(1, h // k)), Image.BOX)) > 110; left, best, all_ = s.copy(), np.zeros_like(s), s.sum()
    while left.any():
        here = np.zeros_like(s); here[tuple(np.argwhere(left)[0])] = True
        while True:
            grown = (F(Image.fromarray((here * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0) & s
            if (grown == here).all(): break
            here = grown
        left &= ~here
        if here.sum() > least * all_: best |= here
    return F(Image.fromarray((best * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3)).resize((w, h), Image.BILINEAR)) / 255 > .3


def lay(name):
    c = next(q for q in CAVES if q["name"] == name); e = work / (name + "-in"); px = c["px"]; yd = px / T
    v, had = json.loads((e / "city_view.json").read_text()), json.loads((e / "prepared.json").read_text()); im = Image.open(e / "city.png").convert("RGBA"); parts = Image.open(e / "city_parts.png").convert("RGBA").resize(im.size)
    x, y = (v[0] + had["gx"] - 1 - gx0) * MP, (v[1] + had["gy"] - 1 - gy0) * MP * cos_t; a = F(im); q = F(parts); solid = np.minimum(a[..., 3], q[..., 3]) / 255; room = np.clip(q[..., 0] / 255, 0, 1) * solid; rock = np.clip(q[..., 2] / 255, 0, 1) * solid; edge = q[..., 1] / 255 / .8 / np.maximum(rock, .02)
    # (the rock is rendered a little past the edge, and cut here, on a line finer than its grid)
    gy, gx = np.gradient(F(G(Image.fromarray(np.clip(edge * 180, 0, 255).astype(np.uint8)), .8)) / 180); cut = np.clip((1 - edge) / np.maximum(np.hypot(gx, gy), .004) + .5, 0, 1); solid = np.where(rock > room, solid * cut, solid); rock = rock * cut
    way = mouth(c, im.size, x, y, px); rgb = a[..., :3]; rgb = np.where((room > .5)[..., None], city.lifted(rgb, room > .9, 74, .42), rgb)
    rgb = F(finish.finish(Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)), px))
    # the rock ends at its mouth, and does not go round behind it: what is nearer the mouth than any room stays land (not a crypt's house, which stands over its rooms)
    if not c["model"].startswith("md_crypt") and c.get("whole") != "all":
        k = 4; small = lambda m: F(Image.fromarray((m * 255).astype(np.uint8)).resize((max(1, im.width // k), max(1, im.height // k)), Image.BOX)) > 100; gate, halls = small(F(way) / 255), small(room * whole(room, .3) if c.get("gates") else room)
        # (of a den's, only where that is over the hill behind it: one at its side goes into the wall, and cut off there it left a horn)
        top_, foot_ = np.nonzero(halls.any(1))[0][[0, -1]] if halls.any() else (0, 0); rest, gate_ = gate.copy(), np.zeros_like(gate)
        while rest.any():                                     # (each of its gates by itself: a tunnel has one at either end)
            here = np.zeros_like(gate); here[tuple(np.argwhere(rest)[0])] = True
            while True:
                grown = (F(Image.fromarray((here * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))) > 0) & gate
                if (grown == here).all(): break
                here = grown
            rest &= ~here
            if here.sum() > 12 and (px < 4096 or c.get("gates") or np.median(np.nonzero(here)[0]) < top_ + .1 * (foot_ - top_)): gate_ |= here
        gate = gate_
        if gate.sum() > 30 and halls.any():
            v_, u_ = np.mgrid[0:gate.shape[0], 0:gate.shape[1]]; far = lambda m: np.hypot(*(a_ - b_ for a_, b_ in zip(cavepit.nearest(m), (v_, u_)))) * k / yd
            rough = cavepit.fbm(np.random.default_rng(int(c["uid"])), gate.shape, k / yd, ((7, .6), (2.5, .4))); land = np.clip((far(halls) - far(gate) - 1.5 + (rough - .5) * 5) / .8 + .5, 0, 1)
            # (only past the cave: between a mouth on the near side and the rooms behind it the rock stays)
            wide = F(Image.fromarray((halls * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * max(1, round(6 * yd / k)) + 1))) > 0; land = np.where(np.maximum.accumulate(wide, 0), 0, land)
            # nor may what is left be a sliver
            left_ = (small(rock) & (land < .5)) | halls; thin = far(~left_) > 1.7; thin |= halls; land = np.where(left_ & ~halls & (far(thin) > 2.2), 1, land)
            solid = np.where(rock > room, solid * (1 - np.clip((F(Image.fromarray((land * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.6)).resize(im.size, Image.BICUBIC)) / 255 - .5) * 6 + .5, 0, 1)), solid); rock = np.minimum(rock, solid)
    solid = solid * whole(solid, .06)          # (a lamp's or a boulder's own scrap of hole goes)
    # the turf bends into the hole: towards the sun, in the north-west, its edge is lit, and away from it in shade; and under it the rock is darkest
    A = Image.fromarray((solid * 255).astype(np.uint8)); w = 1.5 * yd; near = F(G(A, w * .7)) / 255; gy, gx = np.gradient(F(G(A, w * .6)) / 255); n = np.hypot(gx, gy) + 1e-6; sun = (-gx - gy) / n / 1.414        # (into the hole is up its slope: turf that faces that way)
    ring = np.clip(near * 2.4, 0, 1) * (1 - solid); lit = np.clip(-sun, 0, 1); dim = np.clip(sun, 0, 1) * .55 + .28
    # (as black and white laid thinly over the map)
    over = np.zeros((*solid.shape, 4), np.float32); black, white = ring * dim * .62, ring ** 2 * lit * .1; both = black + white * (1 - black); over[..., :3] = (255 * white * (1 - black) / np.maximum(both, 1e-4))[..., None]; over[..., 3] = both
    under = np.clip((1 - F(G(A, .9 * yd)) / 255) * 1.8, 0, 1) * rock; rgb = rgb * (1 - .5 * under)[..., None]
    al = solid + over[..., 3] * (1 - solid); rgb = (rgb * solid[..., None] + over[..., :3] * (over[..., 3] * (1 - solid))[..., None]) / np.maximum(al, 1e-4)[..., None]
    a_ = room > .5; share = float((F(way) > 128)[a_].mean()) if a_.any() else 0
    if c.get("whole") == "all": way = Image.new("L", im.size, 0)           # (its mouth is under trees on the map)
    elif share > .45 or c.get("whole"): way = ImageChops.darker(way, Image.fromarray(255 - np.clip(F(G(Image.fromarray((room * 255).astype(np.uint8)), 1.6 * yd)) * 5, 0, 255).astype(np.uint8)))
    keep = 1 - F(G(way.filter(ImageFilter.MaxFilter(3)), 1)) / 255; seen = solid * keep; kept = whole(seen, .025); near_ = F(G(Image.fromarray((kept * 255).astype(np.uint8)), 1.5 * yd)) / 255; keep = keep * np.where(kept, 1, np.where(seen > .5, 0, np.clip(near_ * 3, 0, 1)))      # (nor what shows of the hole past its mouth)
    al *= keep; d = work / name; d.mkdir(exist_ok=True)
    Image.fromarray(np.dstack([np.clip(rgb, 0, 255), al * 255]).astype(np.uint8), "RGBA").save(d / "over_plain.png", compress_level=3); Image.fromarray((room * keep * solid * 255).astype(np.uint8)).save(d / "rooms.png"); (d / "over_plain.json").write_text(json.dumps([x, y]))
    print(name, "laid,", im.size, "; its mouth before", round(share * 100), "% of it")


if __name__ == "__main__":
    for i in ids: lay(i)
