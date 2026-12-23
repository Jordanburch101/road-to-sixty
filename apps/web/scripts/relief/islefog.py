"""What the browser needs to draw Zephras Isle's fog moving (islefog.js): a small picture of the isle, red how thick the
fog lies (islemist.py's; its root, so that the thinnest fades out smoothly), green how much of it the ground there lets show (all over the sea, none high on the isle),
blue how high the ground stands, and where the picture lies on the map. With it flow.png: red and green the way mist
runs there (down the cliff faces and their gullies as the tilted picture shows them, then straight out from the shore),
blue how near the shore is (a half there, less out to sea, more inland), alpha what stands in the sea. The same measures as the still fog, so a
stopped frame looks as that does.
Usage: python islefog.py work_folder out_folder   (writes out_folder/fog, with islefog.js and its page)"""
import json, math, shutil, sys
from pathlib import Path
import numpy as np
from PIL import Image
import islemist as im, islesea, look

FINE = 80                 # pixels a tile


def flow(up, cos_t):
    """The way mist runs at each pixel, a unit vector on the picture (x right, y down), and how near the shore is."""
    yard = FINE / (1600 / 3)                                   # pixels a yard
    sin_t = math.sqrt(1 - cos_t * cos_t); tan_t = sin_t / cos_t
    # down the slope: the picture's height made level ground's again (v = y cos - h sin), its gradient followed downhill
    h = look.blur(up.astype(np.float64), 2.0)
    hv, hu = np.gradient(h); hu, hv = hu * yard, hv * yard
    sy = hv / np.maximum(1 / cos_t + tan_t * hv, 0.12); sx = hu * (1 - tan_t * sy)
    fx, fy = -sx, -sy * cos_t + (sx * sx + sy * sy) * sin_t
    n = np.hypot(fx, fy); steep = np.clip(np.hypot(sx, sy) / 0.6, 0, 1)
    fx, fy = fx / (n + 0.05) * steep, fy / (n + 0.05) * steep
    # chains and small stones are no shore
    land = look.blur((up > 6).astype(np.float64), FINE * 0.05) > 0.5
    # out from the shore: closely by its shape near it, by the isle's whole shape further out
    ox = oy = 0
    for wide, w in ((0.10, 1.0), (0.30, 0.8), (0.9, 0.5), (2.0, 0.25)):
        gy, gx = np.gradient(look.blur(land.astype(np.float64), FINE * wide))
        k = w * FINE * wide * 2.5
        ox, oy = ox - gx * k, oy - gy * k
    n = np.hypot(ox, oy) + 1e-4; ox, oy = ox / n, oy / n
    sea = look.blur((~land).astype(np.float64), FINE * 0.04)
    fx, fy = fx * (1 - sea) + ox * sea, fy * (1 - sea) + oy * sea
    # flat ground has no slope of its own: it takes its neighbours'
    for wide in (2.0, 5.0):
        n = np.clip(np.hypot(fx, fy), 0, 1)
        fx, fy = fx * n + look.blur(fx, wide) * (1 - n), fy * n + look.blur(fy, wide) * (1 - n)
    fx, fy = look.blur(fx, 1.5), look.blur(fy, 1.5)
    n = np.hypot(fx, fy) + 1e-3
    near = np.clip(look.blur(land.astype(np.float64), FINE * 0.16) * 2, 0, 1)
    # past the shore, how far inland: the mist keeps to the isle's edge, off its meadows and lakes
    inland = np.clip((look.blur(land.astype(np.float64), FINE * 0.6) - 0.72) / 0.22, 0, 1) * (1 - sea)
    return fx / n, fy / n, (near + inland) / 2


def main():
    work, out = Path(sys.argv[1]), Path(sys.argv[2])
    M = json.loads((out / "manifest.js").read_text().split("=", 1)[1].strip().rstrip(";"))
    cos_t = math.cos(math.radians(M["tilt"]))
    blocks = [(x, y) for x in (35, 39, 43) for y in (10, 14, 18) if (work / f"{x}_{y}" / "zone_where.png").exists()]
    x0, y0, mask = im.outline(work, blocks, islesea.LEVEL, cos_t)
    near, far = look.blur(mask.astype(np.float64), im.NEAR * im.STEP), look.blur(mask.astype(np.float64), im.FAR * im.STEP)
    D = np.clip(near * 2.2, 0, 1) + 0.75 * np.clip(far * 2.4, 0, 1)
    w, h = mask.shape[1] * FINE // im.STEP, int(round(mask.shape[0] * FINE / im.STEP))
    thick = np.asarray(Image.fromarray((D / 1.75).astype(np.float32)).resize((w, h), Image.BICUBIC))
    high = np.zeros((h, w), np.float32)
    for gx, gy in blocks:
        p = Image.open(work / f"{gx}_{gy}" / "zone_where.png").convert("RGB").getchannel("B")
        size = (round((im.BLOCK + 2 * im.OVER) * FINE), round((im.BLOCK + 2 * im.OVER) * FINE * cos_t))
        a = np.asarray(p.resize(size, Image.BOX)).astype(np.float32) / 255 * (im.WHERE[1] - im.WHERE[0]) + im.WHERE[0]
        i, j = round((gx - im.OVER - x0) * FINE), round((gy - im.OVER - y0) * FINE * cos_t)
        high[j:j + a.shape[0], i:i + a.shape[1]] = np.maximum(high[j:j + a.shape[0], i:i + a.shape[1]], a - islesea.LEVEL)
    up = np.clip(high, 0, None)
    shows = np.exp(-up / im.UP * 1.6) * (up < im.UP * 3)
    pic = np.dstack([np.sqrt(np.clip(thick, 0, 1)), shows, np.clip(up / 600, 0, 1)])
    (out / "fog").mkdir(exist_ok=True)
    Image.fromarray((pic * 255 + 0.5).astype(np.uint8)).save(out / "fog" / "isle.png")
    fx, fy, near = flow(up, cos_t)
    # the statues, stones and chains standing in the sea, with some room round them: the browser leaves the render's own
    # fog there. Kept in the picture's alpha, never below a half, as a browser may lose the colour of what is clear
    standing = np.clip(look.blur((up > 6).astype(np.float64), FINE * 0.10) * 6, 0, 1)
    Image.fromarray((np.dstack([fx * 0.5 + 0.5, fy * 0.5 + 0.5, near, 1 - standing / 2]) * 255 + 0.5).clip(0, 255).astype(np.uint8)).save(out / "fog" / "flow.png")
    px = M["px"]
    meta = dict(file="fog/isle.png", flow="fog/flow.png", x=(x0 - M["grid"][0]) * px, y=(y0 - M["grid"][1]) * px * cos_t, w=w / FINE * px, h=h / FINE * px,
                tile=px, cos=cos_t, corner=[x0, y0], size=[w, h])
    (out / "fog" / "isle.js").write_text("window.RELIEF_FOG = " + json.dumps(meta) + ";\n")
    here = Path(__file__).parent
    shutil.copy(here / "islefog.js", out / "fog" / "islefog.js"); shutil.copy(here / "islefog.html", out / "fog" / "index.html")
    print("islefog:", w, "x", h, meta)


if __name__ == "__main__":
    main()
