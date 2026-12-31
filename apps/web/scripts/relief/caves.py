"""The mines and caves under the map, each dug open as Ironforge is in its mountain (city.py): caves.json lists them. Each is two
pictures: the cave itself, cut a little over its own floor all along, and its hill cut down to that, which has the first set in."""
import json
from pathlib import Path



def rock(c, folder):
    """The rock of the land over a cave, as a picture for its hill's cut walls: of the ground's textures there the one
    named as rock that lies most on what is steep, or if none is, any that is no grass, road or leaves. As filltex.py picks it, which reads its place from the command line and so is not asked."""
    import io, json, re, struct
    import numpy as np
    from PIL import Image
    import adt
    # (a dungeon with no ground of its own, a building alone on its map, names the land over it instead: dungeons.py)
    if c.get("ground"): c = dict(c, **c["ground"])
    x, y, w, h = c["rect"]; ids = adt.wdt_ids(adt.tiles.CONTINENTS[c["continent"]][0]); use = {}
    for i in range(int(x), int(x + w) + 1):
        for j in range(int(y), int(y + h) + 1):
            f = ids.get((i, j))
            if not f or not f[3]: continue
            H, data, mdid, n = adt.read(f[0])[0], adt.tiles.casc(f[3]), [], 0
            for tag, at, size in adt.chunks(data):
                if tag == "MDID": mdid = list(struct.unpack_from(f"<{size // 4}I", data, at))
                elif tag == "MCNK":
                    r, q = divmod(n, 16); n += 1; steep = float(np.hypot(*np.gradient(H[r * 8:r * 8 + 9, q * 8:q * 8 + 9])).mean() / 4.17)
                    near = 1 / (1 + 16 * ((i + (q + .5) / 16 - x - w / 2) ** 2 + (j + (r + .5) / 16 - y - h / 2) ** 2))
                    for sub, sat, ssize in adt.chunks(data, at, at + size):
                        for k in range(ssize // 16 if sub == "MCLY" else 0):
                            t = mdid[struct.unpack_from("<I", data, sat + k * 16)[0]]; g = use.setdefault(t, [0.0, 0.0]); much = near * (1 if k == 0 else .5); g[0] += much * max(0, 1 - 2 * steep); g[1] += much * min(1, 2 * steep)
    names = json.loads(adt.tiles.fetch(f"https://wago.tools/api/files?search=tileset/&version={adt.tiles.BUILD}", f"{adt.tiles.BUILD}-tileset-names.json"))
    named = lambda t: str(names.get(str(t), "")).lower().rsplit("/", 1)[-1]
    of = [t for t in use if re.search(r"rock|cliff|boulder|mountain", named(t))] or [t for t in use if not re.search(r"grass|road|leaf|leaves|moss|flower|cobble|brick", named(t))] or list(use)
    use = {t: use[t] for t in of if t}
    whole = sum(a + b for a, b in use.values()); best = max((t for t in use if t and sum(use[t]) > .06 * whole), key=lambda t: use[t][1] - .5 * use[t][0])
    Image.open(io.BytesIO(adt.tiles.casc(best))).convert("RGB").save(folder / "rock.png"); return (folder / "rock.png").as_posix()


def hue(c, folder):
    """The colour of the zone's rock for the crags of a cave's pit: the hue of the ground's own, a little greyer, always as light."""
    import numpy as np
    from PIL import Image
    a = np.asarray(Image.open(rock(c, folder)).resize((64, 64), Image.BOX)).astype(np.float32) / 255; a = np.where(a <= .04045, a / 12.92, ((a + .055) / 1.055) ** 2.4).reshape(-1, 3).mean(0)
    g = float(a @ (.2126, .7152, .0722)); a = a / max(g, 1e-4); a = 1 + (np.clip(a, .3, 2.2) - 1) * .5; return [round(float(q * .125), 4) for q in a]


# the stone the pits are made of, tinted by the zone's: the Undercity's, painted in big crags
CRAGS = "dungeons/textures/rock/jlo_udercity_rock.png"
TALL = 9.0          # yards over its floor that a cave is cut at
LOOK = dict(cave=TALL, clip=9000.0, squeeze=1.0, lamp=1500, ambient=0.12, key=0.7, bake=1.0)
_list = Path(__file__).with_name("caves.json")
CAVES = []
for c in json.loads(_list.read_text(encoding="utf-8")) if _list.exists() else []:
    same = dict(continent=c["continent"], model=c["model"], uid=c["uid"])
    CAVES += [dict(name=c["id"] + "-in", cut=True, part=True, pit=c["rect"], look=dict(LOOK, **({"lid": "stu_pipe"} if c["model"] == "md_crypt_c_set0.obj" else {}), **({"liquids": 0} if c.get("dry") else {})), px=c.get("px", 2048), **same),
              dict(name=c["id"], rect=c["rect"], height=c["height"], low=c["low"], north=c.get("north", 0.12), high=600, px=c.get("px", 2048), set_in=c["id"] + "-in", cave=True, hug=c.get("hug", 0), whole=c.get("whole", False), gates=c.get("gates", False), clip="line", wet=False,
                   look=dict(roof_shade=0, cave=TALL, unroof="barrowdens" in c["model"]), render=dict(holes=0), **same)]
from taverns import entries          # (and the taverns' rooms under a city)
CAVES += entries()
from dungeons import entries as dungeon_entries          # (and the dungeons, each on its own map, while one is asked for)
CAVES += dungeon_entries()
