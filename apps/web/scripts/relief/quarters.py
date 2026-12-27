"""A city's opened picture in parts, one to each of its quarters, so that only the one under the pointer opens (Stormwind). Each quarter has an
outline in the city model's own yards; what was opened goes to the quarter of the room nearest to it. city.py writes the parts beside the city's
whole picture (cities/<city>-<quarter>.png) and into its entry in cities.js ("parts"), each with its outline on the map, which is where it opens."""
import json, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

# name: its outline, and how high it is drawn on the map (its streets' height, and a little of its houses')
QUARTERS = {"stormwind": dict(at=(16527.377, 101.957, 25998.301), turn=128.5, model="stormwindcity/21138_set0", of={
    "keep": ([(-490, 345), (-360, 345), (-360, 352), (-312, 352), (-312, 300), (-285, 296), (-232, 290), (-205, 300), (-180, 350), (-90, 350), (-90, 575), (-490, 575)], 32),
    "dwarven": ([(-550, 185), (-550, 345), (-360, 345), (-360, 352), (-312, 352), (-312, 300), (-285, 296), (-290, 185)], 6),
    "oldtown": ([(-205, 300), (-180, 350), (-60, 350), (60, 400), (110, 250), (70, 128), (-60, 135), (-60, 165), (-240, 165), (-235, 280)], 6),
    "trade": ([(-250, -75), (-250, 90), (-60, 120), (-10, 110), (-10, -90), (-60, -100), (-200, -95)], 6),
    "mage": ([(-258, -128), (-70, -120), (-30, -200), (-25, -410), (-200, -520), (-320, -520), (-325, -320), (-275, -230), (-270, -170)], 6),
    "stockade": ([(-362, -136), (-304, -78), (-258, -128), (-270, -170), (-304, -194)], 6),
    "park": ([(-560, -200), (-460, -165), (-372, -178), (-335, -225), (-326, -300), (-335, -400), (-400, -440), (-560, -430)], 2),
    "cathedral": ([(-600, -90), (-600, 110), (-480, 125), (-400, 150), (-300, 110), (-275, 0), (-300, -75), (-400, -125)], 10)},
    # (rooms cuts.json has no box for: the keep's, by their middles and halves)
    more=[(-455, 385, 23, 23), (-380, 385, 54, 41), (-368, 460, 24, 36), (-253, 398, 77, 53), (-256, 471, 34, 31), (-253, 531, 26, 31)])}
SOFT = 5                    # picture pixels over which one gives way to the next, at 2048 to a tile


def within(p, outline):
    x, y = p; inside = False
    for (ax, ay), (bx, by) in zip(outline, outline[1:] + outline[:1]):
        if (ay > y) != (by > y) and x < (bx - ax) * (y - ay) / (by - ay) + ax: inside = not inside
    return inside


def parts(name, pic, export, pits, to, px, only=None, but=()):
    """The opened picture's parts: (quarter, picture, its corner in the whole, its outline in the whole's pixels). to: from the game's yards, east,
    south and up, to those pixels. pits: name to box (taverns.py). only: the one the picture is of; but: those that have a picture of their own (opened.py's "apart")."""
    q = QUARTERS[name]; a = math.radians(q["turn"]); X, H, Z = q["at"]
    at = lambda x, y, z: to(X - (x * math.cos(a) - y * math.sin(a)), Z + x * math.sin(a) + y * math.cos(a), H + z)
    of = lambda x, y: next((n for n, (o, _) in q["of"].items() if within((x, y), o)), None); seeds, names = [], [n for n in q["of"] if n not in but and only in (None, n)]
    def seed(n, box, z):
        if n in names: seeds.extend((names.index(n), *at(*p, z)) for p in box)
    for c in json.loads((export / "world/wmo/autogen-names" / (q["model"] + ".cuts.json")).read_text()):
        x, y, ux, uy, w, d = c["box"]; P = [(x + ux * w * i / 6 - uy * d * j / 6, y + uy * w * i / 6 + ux * d * j / 6) for i in range(7) for j in range(7)]; seed(of(*P[24]), P, c["plane"])
    for x, y, w, d in q["more"]: seed(of(x, y), [(x + w * i / 3, y + d * j / 3) for i in range(-3, 4) for j in range(-3, 4)], 26)
    for x0, x1, y0, y1 in pits: seed(of((x0 + x1) / 2, (y0 + y1) / 2), [(x0 + (x1 - x0) * i / 5, y0 + (y1 - y0) * j / 5) for i in range(6) for j in range(6)], -10)
    S = np.array(seeds); k = 8; h, w = pic.height // k + 1, pic.width // k + 1; v, u = np.mgrid[0:h, 0:w] * k + k / 2; best, own = np.full((h, w), 1e18), np.zeros((h, w), int)
    for n, x, y in S: d = (u - x) ** 2 + (v - y) ** 2; near = d < best; best[near] = d[near]; own[near] = int(n)
    alpha = np.asarray(pic.getchannel("A")).astype(np.float32); out = []
    for i, n in enumerate(names):
        m = Image.fromarray(((own == i) * 255).astype(np.uint8)).resize((w * k, h * k), Image.BICUBIC).crop((0, 0, *pic.size)).filter(ImageFilter.GaussianBlur(SOFT * px / 2048))
        p = pic.copy(); p.putalpha(Image.fromarray((alpha * np.clip(np.asarray(m).astype(np.float32) / 255 * 2 - .5, 0, 1)).astype(np.uint8))); box = p.getchannel("A").point(lambda t: 255 if t > 3 else 0).getbbox()
        if box: o, z = q["of"][n]; out.append((n, p.crop(box), box[:2], [at(*c, z) for c in o]))
    return out
