"""The caves' cut-aways (caves.py, drawn by city.py) as the website takes them: a picture each, one of its rooms alone, and where they lie.

    python cavepack.py WORK OUT [ids...]

WORK is city.py's folder, with a folder for every cave (over_plain.png and rooms.png, from --try). OUT is the art's live
folder: caves/<uid>.webp, the rooms alone as caves/<uid>-lit.webp, which the map lays over the night, and caves.json:
[[uid, name, x, y, width, height], ...], in the picture's pixels at 512 a grid tile, as cities-2.json. Left out are those under the
sea ("closed" in caves.json: Jordan's wish, the sea stays as it is). A picture's file is named after what is in it as well (a mark after
the uid), as browsers keep them for a month."""
import hashlib, json, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from PIL import Image

MAP = 512


def pack(job):
    c, work, out = job
    d = Path(work) / c["id"]
    if not (d / "rooms.png").exists(): return c["id"], None, 0
    im = Image.open(d / "over_plain.png").convert("RGBA"); x, y = json.loads((d / "over_plain.json").read_text()); rooms = Image.open(d / "rooms.png").convert("L")
    k = MAP / c.get("px", 2048); x0, y0, x1, y1 = im.getchannel("A").point(lambda q: 255 if q > 6 else 0).getbbox()
    im, rooms = im.crop((x0, y0, x1, y1)), rooms.crop((x0, y0, x1, y1)); lit = im.convert("RGB").convert("RGBA"); lit.putalpha(rooms)
    mark = hashlib.md5(im.tobytes() + rooms.tobytes()).hexdigest()[:4]; name = f'{c["uid"]}-{mark}'; size = 0
    for what, to in ((im, f"{name}.webp"), (lit, f"{name}-lit.webp")):
        to = Path(out) / "caves" / to; what.save(to, "WEBP", quality=84, method=5, alpha_quality=90); size += to.stat().st_size
    return c["id"], [name, c["name"], round(x + x0 * k, 1), round(y + y0 * k, 1), round(im.width * k, 1), round(im.height * k, 1)], size


if __name__ == "__main__":
    work, out, only = sys.argv[1], Path(sys.argv[2]), sys.argv[3:]; (out / "caves").mkdir(parents=True, exist_ok=True)
    caves = [c for c in json.loads(Path(__file__).with_name("caves.json").read_text(encoding="utf-8")) if not c.get("closed") and (not only or c["id"] in only)]
    with ProcessPoolExecutor(5) as pool: done = list(pool.map(pack, [(c, work, str(out)) for c in caves]))
    rows = [r for _, r, _ in done if r]; kept = {f"{r[0]}{e}.webp" for r in rows for e in ("", "-lit")}
    for f in (out / "caves").glob("*.webp"):
        if f.name not in kept: f.unlink()
    (out / "caves.json").write_text(json.dumps(rows, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(len(rows), "caves,", round(sum(s for *_, s in done) / 1e6, 1), "MB; without a picture:", [i for i, r, _ in done if not r])
