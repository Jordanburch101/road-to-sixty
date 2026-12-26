"""The boats and zeppelins for the site's map (packages/map/src/fleet.ts):

    python fleet.py BUILD OUT

BUILD is the build folder of Smooth Map Assets (#295), whose scripts make the courses (fleet.json) and draw each ship in 32
headings (fleet/<kind>_<heading>.png) and its wake; OUT the map's folder (public/map). Writes OUT/relief-live/fleet: courses.json, <kind>.webp and
wake.webp (all headings, eight across, from east round to the north), <kind>_<heading>.webp for close by. With fleet_render.py's pictures by
night there too (fleet/<kind>_<heading>_night.png), the same again as <kind>_lit.webp and <kind>_<heading>_lit.webp: the light
of the lamps and windows alone, laid over the night."""
import json, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

SMALL, FOAM, LARGE = 128, 256, 512

build, out = Path(sys.argv[1]), Path(sys.argv[2]) / "relief-live" / "fleet"
out.mkdir(parents=True, exist_ok=True)
courses = json.loads((build / "fleet.json").read_text())
(out / "courses.json").write_text(json.dumps({k: dict(stops=c["stops"], points=c["points"]) for k, c in courses.items()}, separators=(",", ":")))


def lit(picture, much):
    """What the lamps and windows give (so much of it: the skyships' white decks throw back far more than the others'), with a haze round them, as a picture to lay over the dark: as much there as it is bright."""
    a = np.asarray(picture.convert("RGBA")).astype(np.float32)
    a = a[..., :3] * a[..., 3:] / 255 * much
    soft = lambda by: np.asarray(Image.fromarray(a.clip(0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(by * picture.width / 512))).astype(np.float32)
    a = (a + 0.55 * soft(3) + 0.6 * soft(11) + 0.6 * soft(36)).clip(0, 255)
    most = a.max(-1, keepdims=True)
    return Image.fromarray(np.concatenate([a / np.maximum(most, 1) * 255, most], -1).astype(np.uint8), "RGBA")


def pack(job):
    kind, side, of = job
    sheet = Image.new("RGBA", (8 * side, 4 * side))
    for n in range(32):
        one = lit(Image.open(build / "fleet" / f"{kind}_{n}_night.png"), 0.42 if kind.startswith("sky") else 1.0) if of else Image.open(build / "fleet" / f"{kind}_{n}.png").convert("RGBA")
        # (shrunk with its cover counted in, or its edge would be dark)
        sheet.paste(one.convert("RGBa").resize((side, side), Image.LANCZOS).convert("RGBA"), (n % 8 * side, n // 8 * side))
        if kind != "wake":
            one.resize((LARGE, LARGE), Image.LANCZOS).save(out / f"{kind}_{n}{of}.webp", quality=88, method=3)
    sheet.save(out / f"{kind}{of}.webp", quality=88, method=3)


jobs = [("ship", SMALL, ""), ("elf", SMALL, ""), ("zeppelin", SMALL, ""), ("skyblue", SMALL, ""), ("skywhite", SMALL, ""), ("wake", FOAM, "")]
jobs += [(k, side, "_lit") for k, side, _ in jobs if (build / "fleet" / f"{k}_0_night.png").exists()]
with ThreadPoolExecutor(4) as pool:
    list(pool.map(pack, jobs))
print(len(list(out.iterdir())), "files,", round(sum(f.stat().st_size for f in out.iterdir()) / 1e6, 1), "MB")
