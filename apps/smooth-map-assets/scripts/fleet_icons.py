"""From fleet_render.py's pictures to what living.py's fleet step packs, in build/fleet/:

  python scripts/fleet_icons.py <pictures' folder>

<kind>_<heading>.png, turned so that heading 0 is east (the models' bows point west), and the piers' icons: the boat or the
zeppelin on a dark round with a bronze rim."""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build import BUILD

KINDS = {"ship": 116317, "elf": 116324, "zeppelin": 116342}


def dock(picture, water):
    big = 512
    icon, d = Image.new("RGBA", (big, big)), None
    shade = Image.new("L", (big, big))
    ImageDraw.Draw(shade).ellipse((26, 34, big - 26, big - 18), fill=190)
    icon.paste((0, 0, 0, 255), (0, 0), shade.filter(ImageFilter.GaussianBlur(12)))
    d = ImageDraw.Draw(icon)
    for inset, colour in ((30, (54, 36, 18)), (36, (196, 146, 72)), (46, (240, 200, 120)), (54, (150, 102, 46)), (64, (40, 26, 14)), (70, water)):
        d.ellipse((inset, inset, big - inset, big - inset), fill=(*colour, 255))
    art = picture.crop(picture.getbbox())
    k = 430 / max(art.size)
    art = art.resize((round(art.width * k), round(art.height * k)), Image.LANCZOS)
    at = (big - art.width) // 2, (big - art.height) // 2
    icon.paste((0, 0, 0, 255), (at[0] + 8, at[1] + 14), art.getchannel("A").filter(ImageFilter.GaussianBlur(8)).point(lambda v: v * 0.6))
    icon.alpha_composite(art, at)
    return icon.resize((128, 128), Image.LANCZOS)


if __name__ == "__main__":
    out = BUILD / "fleet"
    out.mkdir(parents=True, exist_ok=True)
    for kind, model in KINDS.items():
        for n in range(32):
            Image.open(Path(sys.argv[1]) / f"{model}_{(n + 16) % 32}.png").save(out / f"{kind}_{n}.png")
    dock(Image.open(out / "ship_18.png").convert("RGBA"), (74, 138, 166)).save(out / "dock_boat.png")
    dock(Image.open(out / "zeppelin_18.png").convert("RGBA"), (222, 206, 164)).save(out / "dock_zeppelin.png")
