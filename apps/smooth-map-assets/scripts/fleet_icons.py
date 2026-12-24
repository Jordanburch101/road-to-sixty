"""From fleet_render.py's pictures to what living.py's fleet step packs, in build/fleet/:

  python scripts/fleet_icons.py <pictures' folder> [folder of those by night]

<kind>_<heading>.png, turned so that heading 0 is east (the models' bows point west), and the boats'
wake; and <kind>_<heading>_night.png, what their lamps give (fleet_render.py's "night"), for the website only.
The website's map is given the same (apps/web/scripts/relief/fleet.py)."""
import math
import shutil
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build import BUILD

WAKE, MIDDLE = 300, 25          # yards the wake's picture is wide, and how high over the water the ships' middle is
KINDS = {"ship": 116317, "elf": 116324, "zeppelin": 116342, "skyblue": 7893611, "skywhite": 7893610}


def softened(picture):
    """The shadow on the water (all that is black) a good deal lighter."""
    a = np.asarray(picture.convert("RGBA")).astype(np.float32)
    dark = np.clip(1 - a[..., :3].max(-1) / 24, 0, 1)
    a[..., 3] *= 1 - 0.55 * dark
    return Image.fromarray(a.round().astype(np.uint8))


def wake(n, size=256, over=3):
    """The foam round and behind a boat with that heading, as cover: from above, then leant as the ships' pictures are,
    with the same middle but twice as wide a frame."""
    m = size * over
    v, u = np.mgrid[0:m, 0:m].astype(np.float32)
    u, v = ((u + 0.5) / m - 0.5) * WAKE, (0.5 - (v + 0.5) / m) * WAKE
    lean, angle = math.radians(35), 2 * math.pi * n / 32
    # (the pictures' middle is the ship's, some way above the water)
    v = (v + MIDDLE * math.sin(lean)) / math.cos(lean)
    x, y = u * math.cos(angle) + v * math.sin(angle), v * math.cos(angle) - u * math.sin(angle)
    behind = 46 - x                                         # yards from the bow
    y = y + 1.2 * np.sin(x / 7) * np.clip(behind / 120, 0, 1)
    side = np.abs(y)
    fade = np.clip(1 - behind / 185, 0, 1) ** 1.6 * np.clip(behind / 6, 0, 1)
    arms = np.exp(-((side - 3 - behind * 0.2) / (1.8 + behind * 0.035)) ** 2) * 0.75
    trail = np.exp(-(side / (7 + behind * 0.05)) ** 2) * np.clip((behind - 70) / 25, 0, 1) * 0.8
    rng, foam = np.random.default_rng(7), 0
    for cells, much in ((90, 0.5), (220, 0.5)):
        grain = Image.fromarray(rng.random((cells, cells), dtype=np.float32)).resize((1024, 1024), Image.BICUBIC)
        at = [np.clip((c / WAKE / 1.6 + 0.5) * 1023, 0, 1023).astype(int) for c in (y, x)]
        foam = foam + np.asarray(grain)[at[0], at[1]] * much
    c = np.clip((arms + trail) * fade * (0.35 + 1.3 * np.clip((foam - 0.4) / 0.25, 0, 1)), 0, 1)
    a = np.full((m, m, 4), 255, np.uint8)
    a[..., 3] = (c * 230).astype(np.uint8)
    return Image.fromarray(a).resize((size, size), Image.BOX)


if __name__ == "__main__":
    out = BUILD / "fleet"
    out.mkdir(parents=True, exist_ok=True)
    for kind, model in KINDS.items():
        for n in range(32):
            softened(Image.open(Path(sys.argv[1]) / f"{model}_{(n + 16) % 32}.png")).save(out / f"{kind}_{n}.png")
            if len(sys.argv) > 2:
                shutil.copy(Path(sys.argv[2]) / f"{model}_{(n + 16) % 32}.png", out / f"{kind}_{n}_night.png")
    for n in range(32):
        wake(n).save(out / f"wake_{n}.png")
