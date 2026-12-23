"""What the website's map pages need to draw (packages/map): relief.json, which says what there is and where, and
relief-heights.webp, beside the packed picture.

    python webworld.py PACK VIEWER OUT        (RELIEF_EXPORT and RELIEF_CACHE as for the renders)

PACK is webpack.py's folder,
VIEWER the viewer's folder, whose moving water and mist go into OUT/relief-live with the close-ups. The picture leans: a place
stands further up in it the higher its ground is, so the page must know every place's height. The table is a picture of
STEPS samples a game tile, each the ground's height or the water's over it, as (red * 256 + green) / 16 - 500 yards."""
import json, math, os, re, shutil, subprocess, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
import numpy as np
from PIL import Image

STEPS, LOW, FINE = 32, 500, 16
YARDS = 1600 / 3


def heights(job):
    """A continent's tiles: {grid tile: STEPS x STEPS heights}. A process each, as tilesrc is of one continent."""
    cid, share, of = job
    os.environ["RELIEF_CONTINENT"] = str(cid)
    import adt, cont
    ids, out = adt.wdt_ids(cont.MAP), {}
    for k, ((x, y), f) in enumerate(sorted(ids.items())):
        if k % of != share or not f:
            continue
        try:
            h, w, _ = adt.read(f[0])
        except Exception as e:                          # (a tile the game names and does not have)
            print("no tile", x, y, e); continue
        up = np.maximum(np.fmax(h[:128, :128], np.nan_to_num(w[:128, :128], nan=-1e4)), -60)          # (as deep as the renders go)
        if cid == cont.ISLE:                            # (under its painted sea: posts of the game's own stand there, which the moon lit)
            import islesea
            up = np.where(np.nan_to_num(up) < islesea.LEVEL, 0, up)
        out[x + cont.DX, y + cont.DY] = np.nan_to_num(up).reshape(STEPS, 128 // STEPS, STEPS, 128 // STEPS).mean((1, 3))
    return out


def lossless(p):
    im = Image.open(p); im.save(p.with_suffix(".webp"), lossless=True, quality=80, method=4, exact=True)
    if not np.array_equal(np.asarray(Image.open(p.with_suffix(".webp")).convert(im.mode)), np.asarray(im)):
        raise ValueError(f"{p} did not come through as it was")
    p.unlink()


def repack(live):
    """The water's and mist's pictures of numbers as lossless WebP, a third smaller, and their lists told so. The viewer
    keeps its PNGs, which the renders' own scripts read."""
    with ProcessPoolExecutor(6) as pool:
        list(pool.map(lossless, [*(live / "water").rglob("*.png"), *(live / "fog").glob("*.png")], chunksize=16))
    water, isle = live / "water" / "water.js", live / "fog" / "isle.js"
    text = water.read_text()
    if '"kind"' not in text:
        water.write_text(text.replace("{", '{"kind": "webp", ', 1))
    isle.write_text(re.sub(r"(fog/\w+)\.png", r"\1.webp", isle.read_text()))


if __name__ == "__main__":
    pack, viewer, out = map(Path, sys.argv[1:4])
    m = json.loads((pack / "relief.json").read_text())
    import adt, cont
    gx0, gy0 = m["grid"]; cos = math.cos(math.radians(m["tilt"]))
    wide, high = m["width"] // m["px"], round(m["height"] / m["px"] / cos)
    table = np.zeros((high * STEPS, wide * STEPS), np.float32)
    jobs = [(cid, k, n) for cid, n in ((0, 3), (1, 3), (cont.ISLE, 1)) for k in range(n)]
    with ProcessPoolExecutor(len(jobs)) as pool:
        for part in pool.map(heights, jobs):
            for (x, y), up in part.items():
                i, j = (x - gx0) * STEPS, (y - gy0) * STEPS
                if 0 <= i < wide * STEPS and 0 <= j < high * STEPS:
                    table[j:j + STEPS, i:i + STEPS] = np.where(up == 0, table[j:j + STEPS, i:i + STEPS], up)      # (Zephras lies in the others' sea)
    v = np.clip(np.round((table + LOW) * FINE), 0, 65535).astype(np.uint16)
    Image.fromarray(np.dstack([v >> 8, v & 255, np.zeros_like(v)]).astype(np.uint8)).save(out / "relief-heights.webp", lossless=True, quality=100, method=6)
    (out / "relief-heights.png").unlink(missing_ok=True)
    from webpack import listed
    world = dict(build=adt.tiles.BUILD, zones=adt.tiles.zones(), size=m["tile"], depth=m["levels"], unit=m["tile"] / m["px"],
                 continents={str(c): dict(dx=adt.tiles.CONTINENTS[c][2] - gx0, dy=adt.tiles.CONTINENTS[c][3] - gy0) for c in (0, 1, cont.ISLE)},
                 lean=dict(cos=round(cos, 6), rise=round(math.tan(math.radians(m["tilt"])) / YARDS, 9), heights="relief-heights.webp", steps=STEPS, low=LOW, fine=FINE),
                 ground=dict(sea="rgb({},{},{})".format(*m["sea"]), pack="relief.pmtiles", living="relief-live", tiles=listed(pack / "relief.pmtiles")))
    # the whole world is where the zones are: a speck of land far out in the game's own sea moved it off the middle
    at = [((32 - z["y"] / YARDS + world["continents"][str(z["c"])]["dx"]), (32 - z["x"] / YARDS + world["continents"][str(z["c"])]["dy"]) * cos, z["w"] / YARDS) for z in world["zones"] if str(z["c"]) in world["continents"]]
    world["view"] = [round(v, 2) for v in (min(x - w / 2 for x, _, w in at), min(y - w / 2 for _, y, w in at), max(x + w / 2 for x, _, w in at), max(y + w / 3 for _, y, w in at))]
    import places
    world["places"] = places.listed()
    (out / "relief.json").write_text(json.dumps(world, separators=(",", ":")))
    live = out / "relief-live"
    for name in ("water", "whirl", "fog"):
        shutil.copytree(viewer / name, live / name, dirs_exist_ok=True, ignore=shutil.ignore_patterns("*.html", "ground.jpg"))
    repack(live)
    shutil.copytree(pack / "cities", live / "cities", dirs_exist_ok=True); shutil.copy2(pack / "cities.json", live / "cities.json")
    subprocess.run([sys.executable, str(Path(__file__).with_name("lights.py")), str(out / "relief-heights.webp"), str(out / "relief.json"), str(live / "lights.json")], check=True)
    subprocess.run([sys.executable, str(Path(__file__).with_name("floors.py")), str(out / "relief-heights.webp"), str(out / "relief.json"), str(live / "floors.bin")], check=True)
    subprocess.run([sys.executable, str(Path(__file__).with_name("mists.py")), str(out / "relief-heights.webp"), str(out / "relief.json"), str(live)], check=True)
    # the game's own lettering (Friz Quadrata), for the names
    (out / "fonts").mkdir(exist_ok=True); (out / "fonts" / "frizqt.ttf").write_bytes(adt.tiles.casc(615960))
    was, now = out / "relief.pmtiles", pack / "relief.pmtiles"
    if not was.exists() or (was.stat().st_size, int(was.stat().st_mtime)) != (now.stat().st_size, int(now.stat().st_mtime)):
        try:
            shutil.copy2(now, out / "relief.pmtiles.new"); (out / "relief.pmtiles.new").replace(was)
        except PermissionError:
            sys.exit("relief.pmtiles is in use (is the site running?): stop it and run this again")
    print("heights", table.shape, round(float(table.min())), "to", round(float(table.max())), "yd,", round((out / "relief-heights.webp").stat().st_size / 1e6, 1), "MB; relief.json", round((out / "relief.json").stat().st_size / 1e3), "kB")
