"""The moonwells' glow for the site's map (packages/map/src/wells.ts): where the world's moonwells are, and for each the light of its own water,
taken from the map's picture, with two sets of soft ripples in it.

    python wells.py WORK VIEWER OUT           (RELIEF_EXPORT and RELIEF_CACHE as for the renders; WORK/stormwind prepared, as city.py leaves it)

VIEWER is the viewer's folder (sharp/ and Stormwind's closed picture), OUT the site's relief-live/wells. Each gets <n>.webp, <n>a.webp and <n>b.webp;
wells.json has [n, x, y, how far its light reaches, its water's rim, whether it is a spoilt one, whose light is green], in the map's picture pixels at 512 a tile.
Run it again when what stands over a well has changed: only the water that is seen glows."""
import csv, glob, json, math, os, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

Image.MAX_IMAGE_PIXELS = None
TILE, MAP_PX, LEAN = 1600 / 3, 512, math.radians(35)
COS, SIN = math.cos(LEAN), math.sin(LEAN)
# not seen on the map: one in a cave, one under trees, and one that is another of Stormwind's pools
HIDDEN = (0, 8, 24)
K = 4                       # the pictures' pixels a picture pixel of the map


def found(work, gx, gy):
    """Every moonwell of the two continents, and Stormwind's pool."""
    import adt, wmowater
    export = Path(os.environ["RELIEF_EXPORT"]).as_posix(); bank = adt.liquid_kinds(); out = []
    for c, folder in ((0, "azeroth"), (1, "kalimdor")):
        dx, dy = adt.tiles.CONTINENTS[c][2:]; seen = set()
        for f in glob.glob(f"{export}/maps/{folder}/adt_*_ModelPlacementInformation.csv"):
            for r in csv.DictReader(open(f, encoding="utf-8", errors="replace"), delimiter=";"):
                m = os.path.basename(r["ModelFile"].replace("\\", "/")).lower()
                if "moonwell" not in m or r["ModelId"] in seen: continue
                seen.add(r["ModelId"]); j = json.load(open(glob.glob(f"{export}/world/wmo/kalimdor/**/{m[:-4]}.json", recursive=True)[0]))
                pools = wmowater.liquids(j["fileDataID"], bank) or [(np.array([-4., 4]), np.array([-4., 4]), np.array([0.]), 0)]
                lx, ly, h, _ = max(pools, key=lambda p: len(p[0])); s = float(r["ScaleFactor"] or 1); a = math.radians(90 + float(r["RotationY"])); mx, my = (lx.min() + lx.max()) / 2 * s, (ly.min() + ly.max()) / 2 * s
                x, y, z = (float(r[q]) for q in ("PositionX", "PositionY", "PositionZ")); x -= mx * math.cos(a) - my * math.sin(a); z += mx * math.sin(a) + my * math.cos(a)
                wide = min(np.ptp(lx), np.ptp(ly)) + TILE / 128; up = float(h.max()) * s + y
                out.append(dict(name=m[:-9], x=round(float(x / TILE + dx - gx) * MAP_PX, 2), y=round(float((z / TILE + dy - gy) * COS - up * SIN / TILE) * MAP_PX, 2), r=round(float(wide) / 2 * s * MAP_PX / TILE, 2)))
    at = json.loads((work / "stormwind/prepared.json").read_text())
    for i, p in enumerate(json.loads((work / "stormwind/pools.json").read_text())):
        x, z = p["east"] / TILE + at["gx"] - 1, -p["north"] / TILE + at["gy"] - 1
        out.append(dict(name=f"stormwind{i}", x=round((x - gx) * MAP_PX, 2), y=round(((z - gy) * COS - p["z"] * SIN / TILE) * MAP_PX, 2), r=round(p["r"] * MAP_PX / TILE, 2)))
    return out


def crop(sharp, x, y, w):
    x0, y0 = int(round((x - w) * 2)), int(round((y - w) * 2)); n = int(round(w * 4)); im = Image.new("RGB", (n, n))
    for i in range(x0 // 256, (x0 + n) // 256 + 1):
        for j in range(y0 // 256, (y0 + n) // 256 + 1):
            f = sharp / "9" / f"{i}_{j}.jpg"
            if f.exists(): im.paste(Image.open(f), (i * 256 - x0, j * 256 - y0))
    return im.resize((n * 2, n * 2), 3)


def soft(a, r):
    return np.asarray(Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(float(r)))).astype(np.float32) / 255


def glow(i, p, im, w, out):
    giant, foul, city = p["r"] > 20, "defiled" in p["name"], p["name"].startswith("stormwind")
    a = np.asarray(im).astype(np.float32); n = len(a); v, u = (np.mgrid[0:n, 0:n] + .5 - n / 2) / K; r = p["r"] * (1.06 if giant or city else 1.0); d = np.hypot(u, v / COS) / r
    red, green, blue = a[..., 0], a[..., 1], a[..., 2]; disc = np.clip((1.02 - d) * 9, 0, 1)
    # its water, and not what stands in it or over its rim
    if giant: water = np.clip((1.12 - d) * 9, 0, 1) * np.clip(1 - soft(((a.mean(2) > 118) | (red > blue * 1.45)).astype(np.float32), 2) * 2.2, 0, 1)
    elif foul: water = disc * np.clip(soft((green > red * 1.12).astype(np.float32), 2) * 2 - .4, 0, 1)
    elif city: water = np.clip((soft(((d < 1.05) & (blue > red * 1.22) & (blue > green * .97)).astype(np.float32), 1.6) - .3) * 2.2, 0, 1)
    else: water = disc * np.clip(1 - soft((red > blue * 1.12).astype(np.float32), 3) * 1.6, 0, 1)
    near, wide = soft(water, p["r"] * K * .45), soft(water, p["r"] * K * 1.15); near /= max(near.max(), .01); wide /= max(wide.max(), .01); fade = np.clip((w - np.hypot(u, v)) / (w * .45), 0, 1) ** 1.3
    core = water * np.clip(.5 + .5 * np.sqrt(np.clip(1 - d * .8, 0, 1)), 0, 1); hot, col = (np.array(c) for c in (((165, 235, 95.), (95, 225, 60.)) if foul else ((150, 205, 255.), (95, 165, 255.))))
    light = np.clip(core[..., None] * hot * (.55 if giant else .46 if city else .34) + ((near * .34 + wide * .3) * fade)[..., None] * col * (.75 if giant else 1), 0, 255); al = light.max(2); rgb = light / np.maximum(al, 1)[..., None] * 255
    Image.fromarray(np.dstack([rgb, al]).clip(0, 255).astype(np.uint8), "RGBA").save(out / f"{i}.webp", quality=88)
    # what shimmers: two sets of soft ripples in the water
    g = np.random.default_rng(i)
    for name in "ab":
        m = max(6, int(n / (22 if giant else 9))); q = [np.asarray(Image.fromarray(g.random((m, m)).astype(np.float32)).resize((n, n), Image.BICUBIC)) for _ in (0, 1)]; z = np.clip(1 - np.abs(q[0] - q[1]) * 7, 0, 1) ** 2 * water
        Image.fromarray(np.dstack([*(np.full((n, n), c) for c in hot), z * 200]).astype(np.uint8), "RGBA").save(out / f"{i}{name}.webp", quality=85)
    return [i, p["x"], p["y"], round(w, 2), p["r"], int(foul)]


if __name__ == "__main__":
    work, viewer, out = map(Path, sys.argv[1:4]); out.mkdir(parents=True, exist_ok=True); sys.argv = sys.argv[:1]
    gx, gy = json.loads((viewer / "sharp/manifest.js").read_text().split("=", 1)[1].strip().rstrip(";"))["grid"]; rows = []
    city = next(c for c in json.loads((viewer / "cities.js").read_text().split("=", 1)[1].strip().rstrip(";")) if c["name"] == "stormwind")
    for i, p in enumerate(found(work, gx, gy)):
        if i in HIDDEN: continue
        w = p["r"] * (2.4 if p["r"] > 20 else 4)
        if p["name"].startswith("stormwind"): x, y = (p["x"] - city["x"]) * K, (p["y"] - city["y"]) * K; im = Image.open(viewer / city["closed"]["file"]).convert("RGB").crop([int(round(q)) for q in (x - w * K, y - w * K, x + w * K, y + w * K)])
        else: im = crop(viewer / "sharp", p["x"], p["y"], w)
        rows.append(glow(i, p, im, w, out))
    (out / "wells.json").write_text(json.dumps(rows)); print(len(rows), "moonwells,", sum(f.stat().st_size for f in out.iterdir()) // 1024, "kB")
