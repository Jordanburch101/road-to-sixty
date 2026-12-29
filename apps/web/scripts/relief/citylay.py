"""A city's closed picture (city.py --closed) laid into the map's own tiles, so that the map shows the city as it is now without its blocks being
drawn again; and what the site loads of it brought up to date.

    python citylay.py WORK SHARP CITY             into the viewer's tiles (SHARP, relief_world/sharp); those it changes are kept beside it, in SHARP-before-CITY, the first time
    python citylay.py WORK SHARP CITY --site MAP [VIEWER]  and those tiles, the city's close-ups and nothing else into the site's (MAP is public/map; VIEWER has the close-ups and cities.js, SHARP's parent unless named)

Only inside the city's own line (EDGES) is it laid: past it the map has its own woods, which a city's picture leaves out. The open sea stays the
map's too, which was made deeper (deepsea.py); canals and lakes are the city's."""
import io, json, shutil, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from blocks import FIRST, SIDE

Image.MAX_IMAGE_PIXELS = None
# city: what of its picture is laid, and where the sea is, both in the map's picture pixels at 512 a tile; and how soft that line is
EDGES = {"stormwind": dict(line=[(37800, 16325), (38075, 16325), (38150, 16343), (38290, 16340), (38400, 16325), (38560, 16300), (38700, 16230), (39000, 16160), (39400, 16160), (39400, 17400), (37800, 17400)],
                           sea=[(37800, 16100), (38310, 16100), (38310, 16980), (38420, 17120), (38480, 17400), (37800, 17400)], soft=14)}
QUALITY = 82, 92            # the site's tiles and close-ups, as webpack.py has them


def lay(work, sharp, city):
    """The tiles changed, as (level, x, y)."""
    w = work / city; im = Image.open(w / "over_closed.png"); x, y, k = json.loads((w / "over_closed.json").read_text()); top = max(int(p.name) for p in sharp.iterdir() if p.name.isdigit()); two = 2 ** (top - 8)
    x, y = round(x * two), round(y * two); im = im.resize((round(im.width * k * two), round(im.height * k * two)), Image.BOX); e = EDGES[city]
    def area(line, soft):
        m = Image.new("L", im.size); ImageDraw.Draw(m).polygon([(a * two - x, b * two - y) for a, b in line], fill=255); return np.asarray(m.filter(ImageFilter.GaussianBlur(soft * two))).astype(np.float32) / 255
    wet = np.asarray(Image.open(w / "city_water.png").convert("L").resize(im.size)).astype(np.float32) / 255
    a = np.asarray(im.getchannel("A")).astype(np.float32) * np.clip(area(e["line"], e["soft"]) * 2 - 1, 0, 1) * (1 - wet * area(e["sea"], 2)); a = Image.fromarray(a.astype(np.uint8)); im = im.convert("RGB")
    box = a.getbbox(); done = {(i, j) for i in range((x + box[0]) // 256, (x + box[2] - 1) // 256 + 1) for j in range((y + box[1]) // 256, (y + box[3] - 1) // 256 + 1)}; kept = sharp.with_name(f"{sharp.name}-before-{city}"); changed = set()
    for f in kept.rglob("*.jpg"):                        # (what an earlier go laid and this one may not)
        shutil.copy2(f, sharp / f.relative_to(kept)); changed.add((int(f.parent.name), *map(int, f.stem.split("_"))))
    def was(l, i, j):
        """A tile as it was before this city was ever laid (it is laid over that again, not over itself)."""
        f, old = sharp / str(l) / f"{i}_{j}.jpg", kept / str(l) / f"{i}_{j}.jpg"
        if not old.exists() and f.exists(): old.parent.mkdir(parents=True, exist_ok=True); shutil.copy2(f, old)
        return old
    for i, j in sorted(done):
        cut = (i * 256 - x, j * 256 - y, i * 256 - x + 256, j * 256 - y + 256); m = a.crop(cut)
        if not m.getbbox() or not was(top, i, j).exists(): done.discard((i, j)); continue
        t = Image.open(was(top, i, j)).convert("RGB"); t.paste(im.crop(cut), (0, 0), m); t.save(sharp / str(top) / f"{i}_{j}.jpg", quality=93, subsampling=0); changed.add((top, i, j))
    for l in range(top - 1, -1, -1):
        under, done = done, {(i // 2, j // 2) for i, j in done}
        for i, j in sorted(done):
            t = Image.open(was(l, i, j)).convert("RGB")
            for p, q in {(p, q) for p, q in under if (p // 2, q // 2) == (i, j)}: t.paste(Image.open(sharp / str(l + 1) / f"{p}_{q}.jpg").convert("RGB").resize((128, 128), Image.BOX), (p % 2 * 128, q % 2 * 128))
            t.save(sharp / str(l) / f"{i}_{j}.jpg", quality=93, subsampling=0); changed.add((l, i, j))
    return sorted(changed)


def send(sharp, site, changed):
    """Those tiles in the site's small files (blocks.py), every other byte of which stays as it is."""
    files = {}
    for z, x, y in changed: files.setdefault("first" if z <= FIRST else f"{z}/{x // SIDE}_{y // SIDE}", {})[z, x, y] = sharp / str(z) / f"{x}_{y}.jpg"
    for f, new in files.items():
        path = site / "relief-tiles" / f"{f}.bin"; body = path.read_bytes(); n = struct.unpack_from("<I", body)[0]; rows = [struct.unpack_from("<5I", body, 4 + 20 * i) for i in range(n)]
        missing = set(new) - {r[:3] for r in rows}
        if missing: sys.exit(f"{path} has no {missing}")
        at, table, pictures, seen = 4 + 20 * n, [], [], {}
        for z, x, y, where, size in rows:
            if (z, x, y) in new:
                b = io.BytesIO(); Image.open(new[z, x, y]).convert("RGB").save(b, "WEBP", quality=QUALITY[0], method=5); picture = b.getvalue()
            else: picture = body[where:where + size]
            if picture not in seen: seen[picture] = at; pictures.append(picture); at += len(picture)
            table += [z, x, y, seen[picture], len(picture)]
        path.write_bytes(struct.pack(f"<{1 + len(table)}I", n, *table) + b"".join(pictures))
    return len(files)


def close_ups(viewer, site, city):
    """The city's close-ups for the site, in place of those it had: its closed picture and its quarters, or the one."""
    import webpack
    live = site / "relief-live"; rows = json.loads((live / "cities-2.json").read_text()); at = next(i for i, c in enumerate(rows) if c["name"] == city); mine = lambda c: c["name"] == city or c["name"].startswith(city + " ")
    for c in rows:
        if mine(c): shutil.rmtree(live / c["folder"], ignore_errors=True)
    new = []
    for c in webpack.listed(viewer / "cities.js"):
        if not mine(c): continue
        folder = f"cities/{c['name'].replace(' ', '-')}"; size, there, px = webpack.city((viewer / c.pop("file"), live / folder, QUALITY[1])); webpack.rooms(viewer, c["name"], live / folder); c.update(folder=folder, piece=webpack.PIECE, pixels=px, pieces=there); new.append(c); print(c["name"], round(size / 1e6, 2), "MB", px)
    (live / "cities-2.json").write_text(json.dumps([c for c in rows[:at] if not mine(c)] + new + [c for c in rows[at:] if not mine(c)]))


if __name__ == "__main__":
    work, sharp, city = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]; changed = lay(work, sharp, city); print(len(changed), "tiles laid")
    if "--site" in sys.argv: site = Path(sys.argv[sys.argv.index("--site") + 1]); print(send(sharp, site, changed), "of the site's files changed"); close_ups(sharp.parent if len(sys.argv) < 7 else Path(sys.argv[6]), site, city)
