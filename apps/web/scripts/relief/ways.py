"""Where a light goes in as a place under the ground opens (packages/map/src/reveal.ts), and for the cities, which of their picture is rooms.

    python ways.py WORK MAP HILLS LIVE CITIES...    WORK and HILLS as cavelay.py has them, LIVE the art's live folder; CITIES: city.py's folders that hold the cities' own cuts

Writes LIVE/ways-2.json: {"<uid, or the city's name>": {"in": [[across, down], ...]}}, the ways in, as shares of its picture (one may lie a
little outside it), and "way" for a city, the file of its rooms alone (small: it is only asked where they are)."""
import json, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

work, out, hills, live, cities = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]), [Path(p) for p in sys.argv[5:]]
sys.argv = ["cavelay.py", str(work), str(out), str(hills)]
import cavelay
from caves import CAVES
MAP = 512
# each city dug out, its own cut, and its gates, by eye
CITY = {"ironhill": ("ironforge", [[.345, .42]]), "underpit": ("undercity", [[.02, .3], [.658, .5]]), "gnomepit": ("gnomeregan", [[.845, .82]])}
# and a mountain opened in one picture with its rooms marked in it (city.py's "rooms"): its gates to the gorge and to the steppes
ROOMS = {"blackrock": [[.575, .4], [.62, .975]]}


def pieces(m):
    """A shape's parts, each as a mask."""
    left = m.copy()
    while left.any():
        here = np.zeros_like(m); here[tuple(np.argwhere(left)[0])] = True
        while True:
            grown = (np.asarray(Image.fromarray((here * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))) > 0) & m
            if (grown == here).all(): break
            here = grown
        left &= ~here; yield here


def cave(row):
    file, _, x, y, w, h = row; uid = file.split("-")[0]; c = next(q for q in CAVES if q["name"] == "cave-" + uid); px = MAP; pad = 40
    size = (round(w) + 2 * pad, round(h) + 2 * pad); m = np.asarray(cavelay.mouth(dict(c, px=px), size, x - pad, y - pad, px)) > 100
    parts = [p for p in pieces(m) if p.sum() > 6]
    return uid, [[round(float((np.nonzero(p)[1].mean() - pad) / w), 3), round(float((np.nonzero(p)[0].mean() - pad) / h), 3)] for p in sorted(parts, key=lambda p: -p.sum())[:4]]


if __name__ == "__main__":
    with ThreadPoolExecutor(5) as pool: ways = {u: {"in": g} for u, g in pool.map(cave, json.loads((live / "caves.json").read_text(encoding="utf-8"))) if g}
    print(len(ways), "caves with a way in on the map")
    for c in json.loads((live / "cities-2.json").read_text()):
        if c["name"] in ROOMS:
            on = Image.open(live / c["folder"] / "rooms.png").convert("RGB").getchannel("R"); k = 256 / max(on.size); on = on.resize((round(on.width * k), round(on.height * k)), Image.BOX).point(lambda q: 255 if q > 90 else 0)
            way = Image.new("RGBA", on.size, (255, 255, 255, 0)); way.putalpha(on); file = f"cities/{c['name']}-way.webp"; way.save(live / file, "WEBP", lossless=True); ways[c["name"]] = {"in": ROOMS[c["name"]], "way": file}; print(c["name"], on.size)
        if c["name"] not in CITY: continue
        own, gates = CITY[c["name"]]; e = next(p / own for p in cities if (p / own / "city.png").exists()); v, had = json.loads((e / "city_view.json").read_text()), json.loads((e / "prepared.json").read_text())
        a = Image.open(e / "city.png").getchannel("A"); k = 256 / max(c["w"], c["h"]); x, y = (v[0] + had["gx"] - 1 - cavelay.gx0) * MAP, (v[1] + had["gy"] - 1 - cavelay.gy0) * MAP * cavelay.cos_t; wide = v[2] * MAP
        a = a.resize((max(1, round(wide * k)), max(1, round(a.height * wide / a.width * k))), Image.BOX).point(lambda q: 255 if q > 90 else 0); on = Image.new("L", (round(c["w"] * k), round(c["h"] * k)), 0); on.paste(a, (round((x - c["x"]) * k), round((y - c["y"]) * k)))
        way = Image.new("RGBA", on.size, (255, 255, 255, 0)); way.putalpha(on); file = f"cities/{c['name']}-way.webp"; way.save(live / file, "WEBP", lossless=True); ways[c["name"]] = {"in": gates, "way": file}; print(c["name"], on.size)
    (live / "ways-2.json").write_text(json.dumps(ways, separators=(",", ":")))
