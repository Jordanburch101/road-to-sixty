"""The boats and zeppelins for the site's map (packages/map/src/fleet.ts):

    python fleet.py BUILD OUT

BUILD is the build folder of Smooth Map Assets (#295), whose scripts make the courses (fleet.json) and draw each ship in 32
headings (fleet/<kind>_<heading>.png) and its wake; OUT the map's folder (public/map). Writes OUT/relief-live/fleet: courses.json, <kind>.webp and
wake.webp (all headings, eight across, from east round to the north), <kind>_<heading>.webp for close by."""
import json, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from PIL import Image

SMALL, FOAM, LARGE = 128, 256, 512

build, out = Path(sys.argv[1]), Path(sys.argv[2]) / "relief-live" / "fleet"
out.mkdir(parents=True, exist_ok=True)
courses = json.loads((build / "fleet.json").read_text())
(out / "courses.json").write_text(json.dumps({k: dict(stops=c["stops"], points=c["points"]) for k, c in courses.items()}, separators=(",", ":")))


def pack(job):
    kind, side = job
    sheet = Image.new("RGBA", (8 * side, 4 * side))
    for n in range(32):
        one = Image.open(build / "fleet" / f"{kind}_{n}.png").convert("RGBA")
        # (shrunk with its cover counted in, or its edge would be dark)
        sheet.paste(one.convert("RGBa").resize((side, side), Image.LANCZOS).convert("RGBA"), (n % 8 * side, n // 8 * side))
        if kind != "wake":
            one.resize((LARGE, LARGE), Image.LANCZOS).save(out / f"{kind}_{n}.webp", quality=88, method=3)
    sheet.save(out / f"{kind}.webp", quality=88, method=3)


with ThreadPoolExecutor(4) as pool:
    list(pool.map(pack, (("ship", SMALL), ("elf", SMALL), ("zeppelin", SMALL), ("wake", FOAM))))
print(len(list(out.iterdir())), "files,", round(sum(f.stat().st_size for f in out.iterdir()) / 1e6, 1), "MB")
