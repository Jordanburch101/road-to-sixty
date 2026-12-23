"""Makes the map pages' own few pictures out of the game's: the light of a level-up (packages/map/src/ding.ts) and the loading
bar (src/components/MapLoader.astro), downloaded from wago.tools:

  python scripts/map-game.py <build> <cache folder>

Writes public/map/game/*.webp, which is not committed: the pictures are Blizzard's. Needs Pillow and numpy.
"""
import importlib
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageMath

sys.path.insert(0, str(Path(__file__).parent))
tiles = importlib.import_module("map-tiles")       # (it reads the same two arguments)
OUT = tiles.OUT / "game"


def picture(file_id):
    tiles.casc(file_id)
    return tiles.blp(tiles.CACHE / f"{tiles.BUILD}-{file_id}").convert("RGBA")


def save(name, image):
    image.save(OUT / f"{name}.webp", "WEBP", quality=92, method=6)


def dings():
    """The pictures of the level-up's model (spells/levelup/levelup.m2). They are light on black, so how bright each
    pixel is becomes how solid it is."""
    for name, file_id, tint in (("glow", 8572603, (255, 255, 255)), ("star", 8572599, (255, 255, 255)), ("flames", 8572601, (255, 205, 92))):
        r, g, b, _ = picture(file_id).split()
        bright = ImageChops.lighter(ImageChops.lighter(r, g), b)
        full = [ImageMath.unsafe_eval("convert(min(c * t / max(m, 1), 255), 'L')", c=c, m=bright, t=t) for c, t in zip((r, g, b), tint)]
        save(f"ding-{name}", Image.merge("RGBA", (*full, bright)))


def loading():
    """The loading bar's back, its frame and the spark at its end."""
    for name, file_id in (("back", 1620538), ("frame", 1620539), ("spark", 131815)):
        image = picture(file_id)
        save(f"loading-{name}", image.crop(image.getbbox()) if name == "spark" else image)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    dings()
    loading()
    print(f"{len(list(OUT.glob('*.webp')))} pictures in {OUT.name}/")
