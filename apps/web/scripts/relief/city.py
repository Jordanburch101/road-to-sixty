"""Each city's own picture, sharper than the map's, for the viewer to show over the map close up. The cities under the
ground (Ironforge, the Undercity) are cut away: only the city, its ceilings and near walls seen through, on a slab of
dark rock (blend_render.py's S["city"] with cut); the rest are rendered as the map renders them, at more pixels a tile,
their edges faded so they sit on the map.

A city is found by its WMO in the export's placement lists (its place and its size), or given as a rectangle of game
tiles (Thunder Bluff, built of many models). Its ground is prepared once in work/<name> (kept: a second render skips
it), the render graded as finish.py grades the map, and written to out/cities/<name>.png, with out/cities.js giving
each picture's place on the map picture (its corner and size in the map's pixels at sea level, as continent.py lays
its blocks).

Usage: python city.py work_folder out_folder [name ...] [--px N] [--again]
  RELIEF_EXPORT names the wow.export export; --px the city pictures' pixels a tile (default 1024, 2048 for one cut away); --try only
  looks: a picture in the work folder, the map untouched; --variant opens the buildings a city's variants name;
  --finish grades and lays the last render again; --again prepares
  the ground again."""
import contextlib
import csv, glob, json, math, os, shutil, subprocess, sys, time
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

Image.MAX_IMAGE_PIXELS = None
HERE = Path(__file__).resolve().parent
import adt
import gpu
import finish

T = 533.33333
# Stormwind's buildings that can be opened (blend_render.py's "open"), cut in its model's own yards, each about a storey
# over its own floors: the keep's lie 20 up its ramp, the Mage Quarter's terrace 2 to 14, the other districts' shops at the
# streets, 6 down. The cathedral, the walls and the mage tower stand. A piece is opened by the first zone that takes it.
KEEP = dict(groups=r"(^|_)(keep|smallhall|bighall|throneroom|outercloister|cloisterinner|mountains)", within=(-600, 300, -90, 620),
            plane=32.0, ground=True)
HOUSES = (r"(^|_)(shop|tavern|commonroom|bnkentrance|banklobby|flower|wine|auction|orphan|thief|cellar|room|garrison|warrior|holy|"
          r"dwarf|bazaar\d|magic|treefacades|nightelf|interior|jail|bigjail|bigprison|pvp|netavern|foyer|storage|wartavern|mne)")
MAGES = dict(groups=HOUSES, within=(-330, -410, -80, -150), plane=13.0)
SHOPS = dict(groups=HOUSES, plane=4.0)
# or every shop, tavern and bank by itself, a storey over its own floor (blend_render.py's by_rooms), out of the shells that
# hold a district's fronts and roofs together
STREETS = dict(rooms=r"^(shop[a-e]\d+|shopdhalf\d+|commonroom\d+|banklobby\d*|auctionhouse|flowershop\d+|orphanage|netavern\d+|interior01|room0[12]|pvp)$",
               shells=r"^(bazaar01|dwarf01|dwarfroof|holy01|nightelf0\d|magic\d+|garrisonyard|thief01|treefacades\d+|shopb(room|stairs|upstairs|half)\d+|bnkentrance\d+|taventrance\d+)$",
               # those that come away clean: the Trade District round its square, and the few that stand by themselves elsewhere
               # (a packed district's roofs are one piece, and houses cut out of it leave scraps of it round dark holes)
               only=r"^(auctionhouse|banklobby|banklobby01|commonroom0[356]|netavern01|pvp|shopa04|shopb18|shopb29|shopb32|shopc25|shopc27|shopc50|shopdhalf14|shopd18|shopd26|shopd27)$",
               up=6.5, grow=5, ground=True, power=90, cap=(0.52, 0.47, 0.40), wide=0.8)
# Dalaran's Violet Citadel: its hall, the round lobby with the stair, the rooms at its windows and its terrace all lie
# 20 up; cut over the lobby's gallery. The whole spire goes with the cut, so the view reaches north over all it covered.
CITADEL = dict(groups=r"(^|_)(violettowers|citadel|backrooms|lookout|archcon|leftwindow|rightwindow|connect\d|purple_parlor|vargoth)", plane=40.0,
               lit=r"(^|_)(citadel_lobby|backrooms|lookout|archcon|leftwindow|rightwindow)")
# Darnassus: the Temple of the Moon, over its inner gallery, and the terraces' shops and houses. The great outer houses are
# hollow in the game but for one room, on the ground in some and a floor up in others: each is cut over its room, and the
# rest given a floor of the city's own boards. The hall at the gate, the lodge, the bank and the great trees stand whole.
BOARDS = (Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/floor/mm_drnss_floor_01.png").as_posix()
def houses(plane, fill, *boxes):
    return [dict(groups=r"(^|_)(condowall|condoint|int)\d*$", within=(x0, -z1, x1, -z0), plane=plane, fill=fill, floor=BOARDS, lit=r"(^|_)(int|condoint)\d*$", ground=True,
                 power=120, cap=(0.36, 0.22, 0.16), wide=1.0) for x0, x1, z0, z1 in boxes]
MOON = [dict(groups=r"(^|_)temple", within=(-445, -600, -165, -335), plane=20.0, lit=r"(^|_)templeint", power=300),
        *houses(13.0, 4.0, (-62, 11, -103, -33), (15, 73, 28, 92), (5, 67, 338, 405), (-92, -19, 451, 521)),
        *houses(-1.0, -11.5, (-133, -72, -108, -69), (-9, 48, -41, 25), (25, 62, 257, 319), (-30, 30, 405, 469), (-157, -89, 503, 557)),
        dict(groups=r"(^|_)(house|int)\d*$", plane=-1.0, ground=True, lit=r"(^|_)int\d*$", power=120, cap=(0.36, 0.22, 0.16), wide=1.0)]
# Thunder Bluff is many models, each with its own floor at about 0: its longhouses are cut over their lofts, its shops and
# lodges head high. Their cut walls are hide and timber.
def tents(plane, groups, *models, power=110):
    return [dict(model=m + ("" if "_set" in m else "_set0") + ".obj", groups=rf"(^|_)({groups})\d*$", plane=plane, lit=r"(^|_)(longhouseint|bigint|miningint|alchemistint|intwarrior|shamantent|druid)",
                 power=power, cap=(0.42, 0.31, 0.20), wide=0.8) for m in models]
BLUFF = [*tents(10.5, "longhouse|longhouseint", "lowermesab", "midmesaa", "uppermesab", "uppermesaa"), *tents(12.5, "longhouse|longhouseint", "lowermesaf"),
         *tents(6.5, "longhouse|longhouseint", "midmesad"), *tents(9.0, "bigext|bigint", "midmesad", "uppermesaa"),
         *tents(8.0, "bankext|miningint", "lowermesac", "uppermesae", "warriormesaa"), *tents(8.0, "alchemistext|alchemistint", "midmesab"),
         *tents(9.0, "warriorext|intwarrior", "taurenhuntertent"), *tents(9.0, "shamantent", "shamanmesa"), *tents(9.0, "druid", "taurendruidtent_set1")]
# Hyjal's great tree, its crown over a thousand yards up and as wide as a small zone: cut across the trunk under its lowest
# leaves, so what stands at its foot shows (note 58)
CROWN = [dict(groups=r".", plane=225.0, cap=(0.34, 0.22, 0.12), wide=2.0, fill=225.4, rings=True)]
# The great tree on Elwynn's border, solid like Hyjal's: across the trunk where its boughs part (note 75)
BOUGHS = [dict(groups=r".", plane=72.0, cap=(0.34, 0.22, 0.12), wide=1.5, fill=72.4, rings=True)]
# Teldrassil's tree at the Oracle Glade is a building: a hall in the hollow trunk, a library before it, over the way in, and a
# wing to its east. Cut over the library's shelves (note 73, Jordan's pick over a lower cut that showed the hall and wing)
ORACLE = [dict(groups=r".", plane=36.0, cap=(0.34, 0.22, 0.12), wide=1.0, lit=r"(^|_)(interiortree|interior|eastwing)\d", power=160, tidy=14)]
# Blackrock Mountain (note 76): the cavern over the lava, the crypt in its hanging rock and the north gate, whose floors lie at
# 20 to 60. (The south gate and its road stand in the open and are left as they are.) Its other halls to the east, and the quarry, prison and workshop far below, are left out (Jordan's choice). The
# mountain is ground, sliced with the cavern, its cut in its own rock.
ROCK = [dict(groups=r"(^|_)(bigass01|crypt|firstroomcrypt|goinginstair|turndowstair|ramp|searinggate|elbow02)",
             without=r"^(?!.*(bigass|crypt|goinginstair|turndowstair|ramp|searinggate|burningstepp|elbow0[12]))", plane=72.0, ground=True, slice=30,
             rock=(Path(os.environ["RELIEF_EXPORT"]) / "tileset/burningstepps/burningsteppsrock01.png").as_posix(), cap=(0.20, 0.17, 0.15), wide=2.0,
             # (its lava's bed runs on west of its wall, under the mountain)
             shelves=[([(-165, -60), (-165, 20), (-134, 22), (-115, 28), (-88, 10), (-62, -4), (-35, -12), (0, -9), (22, -2), (38, 5), (38, -27), (0, -92), (-15, -100), (-49, -106), (-89, -88), (-101, -80), (-96, -68), (-106, -49), (-128, -60)], 20.0),       # (and no lava between the statue and the ring: Jordan's choice)
                      ([(-260, -220), (-260, -60), (-128, -60), (-106, -49), (-96, -68), (-101, -80), (-89, -88), (-49, -106), (-15, -100), (0, -92), (38, -27), (220, -27), (220, -220)], 53.0),
                      ([(38, -27), (25, -7), (31, 18), (58, 15), (220, 12), (220, -27)], 12.0)],
             whole=r"statue01|chain01", pours=r"lavaflow", lids=[(-24.9, 89.0, -12.2, 102.6, 59.5)],
             lid=(Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/floor/bm_brspire_stnfloor01.png").as_posix(),
             lit=r"(searinggate|crypt)", power=260)]
# Ironforge's mountain cut level round the city, whose own cut-away picture is set into it (set_in). The cut keeps the
# mountain's snow, up to the city's walls (Jordan's choice over bare rock)
HILL = [dict(groups=r".", plane=13.0, ground=True, slice=14, bare=True, cap=(0.2, 0.18, 0.16))]
# The Undercity under Lordaeron's ruins: a steep pit in its own rock down to it, its cut-away picture set in, the ruins and
# the lake gone where they lay over it and standing round the edge
PIT = [dict(groups=r".", without=r"ffroute|sewerent", way=True, below=-20.0, plane=-108.0, ground=True, slice=8, rise=5.0, bare=True, rock_all=True, rock_size=66.0, cap=(0.2, 0.18, 0.16),
            rock=(Path(os.environ["RELIEF_EXPORT"]) / "dungeons/textures/rock/jlo_udercity_rock.png").as_posix())]
CITIES = [
    # torchlit (Jordan's pick of three): its lanterns up and the even light down. It is not on the map by itself: ironhill, which
    # must be drawn after it, sets it into its mountain
    dict(name="ironforge", continent=0, model="20884_set0.obj", cut=True, part=True, look=dict(lamp=2200, ambient=0.08, key=0.6, bake=0.85)),
    dict(name="ironhill", continent=0, model="20884_set0.obj", rect=(32.75, 40.75, 2.5, 2.2), height=507, north=0.45, high=800, px=2048, open=HILL, set_in="ironforge",
         wet=False, look=dict(roof_shade=0), render=dict(holes=0)),
    dict(name="undercity", continent=0, model="20736_set0.obj", cut=True, part=True,     # (not on the map by itself: underpit sets it into the ground)
         halo=(0.45, 1.0, 0.12),
         look=dict(also=["ffroute"], climbs=["sewerent", "ffroute"], back=True, liquids=0, slime_lamp=3000, lamp=2200, ambient=0.08, key=0.6, bake=0.85)),     # (torchlit, as Ironforge is)
                  # its canals' slime is in the model itself, under plain water
    dict(name="underpit", continent=0, model="20736_set0.obj", rect=(30.2, 28.0, 2.2, 2.1), height=62, north=0.25, high=500, px=2048, open=PIT, set_in="undercity",
         clip="edge", halo=(0.22, 0.5, 0.06),         # (its glow at half: down in the pit it lit everything green)
         wet=False, look=dict(roof_shade=0), render=dict(holes=0)),
    dict(name="stormwind", continent=0, model="21138_set0.obj", rect=(29.2, 46.8, 2.55, 2.35), height=102,     # harbour to gate
         open=[KEEP, STREETS], px=2048, wet=False, look=dict(roof_shade=0),      # (so many roofs off: their shade would lie on every street)
         variants=dict(plain=[], keep=[KEEP], all=[KEEP, MAGES, SHOPS])),
    dict(name="dalaran", continent=0, model="18950_set0.obj", north=0.5, open=[CITADEL]),
    dict(name="darnassus", continent=1, model="darnassis_set0.obj", open=MOON, wet=False, look=dict(roof_shade=0)),
    dict(name="thunderbluff", continent=1, rect=(31.12, 33.75, 1.68, 1.05), height=180, open=BLUFF),   # game tiles: x, y, w, h
    dict(name="greattree", continent=1, model="20543_set0.obj", north=1.7, high=1400, open=CROWN, wet=False, look=dict(roof_shade=0)),
    dict(name="elwynntree", continent=0, model="21076_set0.obj", north=0.45, high=450, open=BOUGHS, shade_too=True, wet=False, look=dict(roof_shade=0)),
    dict(name="oracletree", continent=1, model="nightelfabbey_set1.obj", north=0.45, high=450, open=ORACLE, wet=False, look=dict(roof_shade=0)),
    dict(name="blackrock", continent=0, model="21070_set0.obj", north=0.5, high=600, px=2048, render=dict(holes=0), open=ROCK, wet=False, look=dict(roof_shade=0)),
]
FADE = 0.06              # of a side: the fade of an uncut city's picture into the map round it

args = [a for k, a in enumerate(sys.argv[1:]) if not a.startswith("--") and sys.argv[k] not in ("--px", "--variant")]
work, out = Path(args[0]), Path(args[1])
names = set(args[2:])
PX = int(sys.argv[sys.argv.index("--px") + 1]) if "--px" in sys.argv else 0
again = "--again" in sys.argv
variant = sys.argv[sys.argv.index("--variant") + 1] if "--variant" in sys.argv else ""
# --flat: the city seen straight down (no tilt), as the game's own city maps are, into its work folder only (city_flat.png),
# to compare with them; nothing is placed on the map
flat = "--flat" in sys.argv
export = Path(os.environ["RELIEF_EXPORT"])
preset = json.loads((HERE / "preset.json").read_text())
look = preset["continent"]
R = dict(preset["render"], **look["render"])
tan_t, cos_t = math.tan(math.radians(R["tilt"])), math.cos(math.radians(R["tilt"]))
blender = os.environ.get("BLENDER") or next(
    (str(p) for p in sorted(Path("C:/Program Files/Blender Foundation").glob("Blender */blender.exe"))[::-1]), "blender")
manifest = json.loads(open(out / "manifest.js").read().split("=", 1)[1].rstrip().rstrip(";"))
gx0, gy0 = manifest["grid"]
map_px = manifest["px"]


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def run(cmd, env):
    r = subprocess.run(cmd, cwd=HERE, env=env, capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(f"{Path(cmd[1]).name} failed:\n{r.stdout[-2000:]}\n{r.stderr[-2000:]}")
    return r.stdout


def locate(c):
    """The city's rectangle in game tiles (x, y, w, h) and the height its middle stands at."""
    if "rect" in c:
        return c["rect"], c.get("height", 0)
    folder = adt.tiles.CONTINENTS[c["continent"]][0]
    for f in glob.glob(str(export / "maps" / folder / "adt_*_ModelPlacementInformation.csv")):
        for r in csv.DictReader(open(f, encoding="utf-8"), delimiter=";"):
            if os.path.basename(r["ModelFile"]).lower() == c["model"].lower():
                p = os.path.normpath(os.path.join(os.path.dirname(f), r["ModelFile"]))
                meta = json.load(open(os.path.splitext(p)[0] + ".json", encoding="utf-8"))
                lo, hi = meta["boundingBox1"], meta["boundingBox2"]
                # its box, turned as wmowater.py turns a building, and a little round it
                a = math.radians(90 + float(r["RotationY"])); ca, sa = math.cos(a), math.sin(a)
                at = [(float(r["PositionX"]) - (x * ca - y * sa), float(r["PositionZ"]) + (x * sa + y * ca))
                      for x in (lo[0], hi[0]) for y in (lo[1], hi[1])]
                x0, x1 = min(x for x, _ in at) / T - 0.08, max(x for x, _ in at) / T + 0.08
                y0, y1 = min(y for _, y in at) / T - 0.08, max(y for _, y in at) / T + 0.08
                return (x0, y0, x1 - x0, y1 - y0), float(r["PositionY"])
    raise SystemExit(f"{c['name']}: its model {c['model']} is placed nowhere in the export")


def model_json(c):
    """wow.export's description of the city's model, beside its OBJ."""
    return next((export / "world" / "wmo").rglob(Path(c["model"]).with_suffix(".json").name))


def glowing(im, px, tint):
    """A soft light over what lies round the brightest slime (CITIES' halo, its colour): the render lights the walls
    beside it, and this is the haze over it, as an eye would see it glow."""
    from PIL import ImageFilter
    yd = px / T
    a = np.asarray(im.convert("RGBA")).astype(np.float32)
    r_, g_, b_ = a[..., 0], a[..., 1], a[..., 2]
    m = np.clip((g_ - 105) / 90, 0, 1) * np.clip((g_ / np.maximum(r_, 1) - 1.15) / 0.3, 0, 1) * np.clip((g_ / np.maximum(b_, 1) - 2.0) / 1.0, 0, 1) * a[..., 3] / 255
    m = Image.fromarray((m * 255).astype(np.uint8))
    halo = sum(w * np.asarray(m.filter(ImageFilter.GaussianBlur(s * yd))).astype(np.float32) / 255 for s, w in ((2.0, 0.5), (7.0, 0.9), (18.0, 0.9)))
    light = halo[..., None] * np.array(tint, np.float32) * 235
    a[..., :3] = 255 - (255 - a[..., :3]) * (1 - np.clip(light / 255, 0, 0.9))          # screened: it lightens, never clips
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA")


def backed(im, px):
    """A cut-away city on its dark rock: its own outline closed, its gaps filled, a rim wider and rounded, laid behind it,
    with a thin edge under it to the south. Flat and even, so the rock between the halls is plain shadow."""
    from PIL import ImageFilter
    yd = px / T
    a = np.asarray(im.getchannel("A")).astype(np.float32) / 255
    pad = int(round(36 * yd)); a = np.pad(a, pad)
    k = 4                                                    # worked out coarse, drawn smooth
    small = Image.fromarray((a * 255).astype(np.uint8)).resize((a.shape[1] // k, a.shape[0] // k), Image.BOX)
    def grow(m, yards):
        return m.filter(ImageFilter.GaussianBlur(yards * yd / k / 1.3)).point(lambda v: 255 if v > 26 else 0)
    def shrink(m, yards):
        return m.point(lambda v: 255 - v).filter(ImageFilter.GaussianBlur(yards * yd / k / 1.3)).point(lambda v: 0 if v > 26 else 255)
    m = shrink(grow(small.point(lambda v: 255 if v > 60 else 0), 14), 8)
    from PIL import ImageDraw
    hole = m.copy(); ImageDraw.floodfill(hole, (0, 0), 128)
    m = hole.point(lambda v: 0 if v == 128 else 255)          # what the outside cannot reach is inside
    size = (a.shape[1], a.shape[0])
    soft = m.filter(ImageFilter.GaussianBlur(3.0 * yd / k)).resize(size, Image.BICUBIC)
    shape = np.clip((np.asarray(soft).astype(np.float32) / 255 - 0.5) * 3.0 * yd + 0.5, 0, 1)
    drop = int(round(16 * yd))                                # the edge: the same outline, slid south, in a darker rock
    low, deep = shape.copy(), np.zeros(shape.shape, np.float32)          # deep: how far down the side, 0 at the rim
    for s in range(1, drop + 1):
        moved = np.zeros_like(shape); moved[s:] = shape[:-s]
        new = moved > low; deep[new & (shape < 0.5) & (low < 0.5)] = s / drop; low = np.maximum(low, moved)
    rng = np.random.default_rng(5)
    def noise(sx, sy):
        g = Image.fromarray((rng.random((size[1] // sy + 2, size[0] // sx + 2)) * 255).astype(np.uint8)).resize(size, Image.BICUBIC)
        return np.asarray(g).astype(np.float32)[..., None] / 255
    grain = 0.55 * noise(16, 16) + 0.45 * noise(6, 6)          # stone, not a hole
    rock = np.array([50, 44, 40], np.float32) * (0.7 + 0.6 * grain)
    # the slab's side, hewn: streaks down it, darker to its foot; and light along its rim
    side = np.array([44, 37, 32], np.float32) * (0.6 + 0.8 * noise(7, 40)) * (1.0 - 0.75 * deep[..., None])
    blurred = lambda m, r: np.asarray(Image.fromarray((m * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r))).astype(np.float32) / 255
    rim = np.clip(shape - blurred(shape, 1.4 * yd), 0, 1)[..., None] * 2.0
    rock = rock + rim * np.array([88, 76, 64], np.float32)
    # the city's shade on the rock, thrown south-east as its key light comes from the north-west, and close round it
    cast = np.zeros_like(a); s = int(round(5 * yd)); cast[s:, s:] = a[:-s, :-s]
    shade = 1 - 0.55 * np.maximum(blurred(cast, 2.5 * yd), blurred(a, 3 * yd))[..., None]
    base = side * (1 - shape[..., None]) + rock * shade * shape[..., None]
    rgb = np.pad(np.asarray(im.convert("RGB")).astype(np.float32), ((pad, pad), (pad, pad), (0, 0)))
    al = a[..., None]
    out_a = np.maximum(low, a)
    # (the city's colour is kept apart from the clear ground round it: laid over the rock by its own cover)
    pic = np.dstack([rgb * al + base * (1 - al), out_a * 255])
    return Image.fromarray(np.clip(pic, 0, 255).astype(np.uint8), "RGBA"), pad


def as_mapped(size, x, y, px):
    """The map as it is now under a close-up of that size, its corner at x, y in the map's pixels and px of its own to a tile."""
    top = out / "sharp" / "9"; on = Image.new("RGB", (round(size[0] * 1024 / px), round(size[1] * 1024 / px))); X, Y = round(x * 1024 / map_px), round(y * 1024 / map_px)
    for i in range(X // 256, (X + on.width) // 256 + 1):
        for j in range(Y // 256, (Y + on.height) // 256 + 1):
            if (top / f"{i}_{j}.jpg").exists(): on.paste(Image.open(top / f"{i}_{j}.jpg"), (i * 256 - X, j * 256 - Y))
    return on.resize(size, Image.LANCZOS) if on.size != size else on


def render(c):
    cid = c["continent"]
    folder_, _, DX, DY = adt.tiles.CONTINENTS[cid]
    (x, y, w, h), z = locate(c)
    px = PX or c.get("px") or (2048 if c.get("cut") else 640 if "--try" in sys.argv else 1024)      # one only to look at: quicker
    # tall cities stand north of their place in the tilted picture: the view reaches as far north as they rise
    rise = 0.0 if flat else max(0.0, z) * R["exag"] * tan_t / T
    # (and only a little of the way down to its foot: Darnassus' lies 1300 yards below it)
    north = c.get("north", 0)
    vx_, vy_, vw_, vh_ = x, y - rise - north - 0.1, w, h + north + min(rise, 0.3) + 0.1
    # the ground prepared: the whole grid tiles under the view, and one round them, as continent.py's blocks
    g0x, g0y = math.floor(vx_) + DX, math.floor(vy_) + DY
    n = max(math.ceil(vx_ + vw_) + DX - g0x, math.ceil(vy_ + vh_) + DY - g0y)
    d = work / c["name"]
    env = dict(os.environ, WILD=json.dumps(preset["wild"]), RELIEF_CONTINENT=str(cid))
    ex = export.as_posix()
    stamp = d / "prepared.json"
    want = dict(gx=g0x, gy=g0y, n=n, cut=bool(c.get("cut")), v=3)
    had = json.loads(stamp.read_text()) if stamp.exists() else {}
    if had and all(had.get(k) == want[k] for k in ("cut", "v")) and had["gx"] <= g0x and had["gy"] <= g0y \
            and had["gx"] + had["n"] >= g0x + n and had["gy"] + had["n"] >= g0y + n:
        g0x, g0y, n = had["gx"], had["gy"], had["n"]; want = had           # ground prepared wider than this view does too
    if again or had != want:
        if d.exists():
            shutil.rmtree(d)
        d.mkdir(parents=True)
        t = time.time()
        a = [str(g0x), str(g0y), str(n)]
        run([sys.executable, "blend_prep.py", *a, str(d)], env)
        run([sys.executable, "wmowater.py", str(d), *a], env)            # the city's own liquids: canals, lava
        if not c.get("cut"):          # a city cut away shows none of the ground
            run([sys.executable, "fine.py", str(d), *a], env)
            run([sys.executable, "hires.py", str(d), *a, ex, str(look["hires"])], env)
            run([sys.executable, "glow.py", str(d), *a], env)
            run([sys.executable, "unfinished.py", str(d), *a, ex, (export / look["paving"]).as_posix()], env)
            run([sys.executable, "scatter.py", str(d), *a, ex], env)
        if c.get("cut"):
            run([sys.executable, "citylight.py", str(d), str(model_json(c))], env)      # the light the game bakes into it
        stamp.write_text(json.dumps(want))
        log(c["name"], "prepared in", round(time.time() - t), "s")
    # the view in tiles from the folder's corner (one tile before the first grid tile, as blend_prep lays it out)
    fx, fy = g0x - 1 - DX, g0y - 1 - DY
    v = (vx_ - fx, vy_ - fy, vw_, vh_)
    r = dict(R)
    r.update(px=px, name="city", wowexport=ex, block=[fx, fy], map=folder_, min_size=4.0 if "--try" in sys.argv and not c.get("cut") else 2.0, building_props=1,
             city=dict(model=c.get("model", ""), models=sorted({z["model"] for z in BLUFF}) if c["name"] == "thunderbluff" else [], cut=bool(c.get("cut")), **c.get("look", {}), **json.loads(os.environ.get("RELIEF_LOOK", "{}"))))
    if c.get("cut"):
        r.update(colour="colour.png", lava_glow=c.get("lava_glow", 3.5))
    else:
        r.update(colour="colour_hi.png", where=1, water_mask=1, wooded=look["wooded"], clearing=[x, y, x + w, y + h], high=max(400.0, z + c.get("high", 200.0)), game_trees="bushes")
        if (d / "fill_ModelPlacementInformation.csv").exists():
            r["extra_csv"] = [(d / "fill_ModelPlacementInformation.csv").as_posix()]
        wall, pave = (export / look["wall"]).as_posix(), (export / look["paving"]).as_posix()
        r["restyle_groups"] = {"21138_set0.obj": {"prefix": ["mountains"], "wall": wall, "top": pave, "top_size": 5.0,
                                                  "stone_above": 300}}
        if (d / "stone_mask.png").exists():
            r.update(stone_mask=(d / "stone_mask.png").as_posix(), stone_wall=wall)
        if (d / "towers.json").exists() and json.loads((d / "towers.json").read_text()):       # its towers topped, as on the map
            r.update(towers=(d / "towers.json").as_posix(),
                     tower_top={"model": (export / look["tower_top"]).as_posix(), "groups": ["towerexterior15", "towerexterior7"],
                                "floor": "towerexterior7", "floor_tex": pave})
    r.update(c.get("render", {}))
    if flat:
        r.update(tilt=0)
    if c.get("open") or variant:                      # the buildings opened, as picked, or a variant to look at
        r["city"]["open"] = c["variants"][variant] if variant else c["open"]
    t = time.time()
    if "--finish" not in sys.argv:            # (--finish: the last render graded and laid again, without Blender)
        (d / "city.png").unlink(missing_ok=True); (d / "city_gone.png").unlink(missing_ok=True)
        with gpu.turn():                      # one Blender at a time
            log_ = run([blender, "-b", "-P", "blend_render.py", "--", d.as_posix(), *map(str, v), json.dumps(r)], env)
        (d / "blender.log").write_text(log_, encoding="utf-8")
    if not (d / "city.png").exists():
        raise RuntimeError("Blender wrote no picture: " + log_[-1500:])
    im = Image.open(d / "city.png")
    if c.get("cut"):
        if c.get("part"):
            log(c["name"], "drawn in", round(time.time() - t), "s, to be set into another")
            return None
        # on its dark rock, graded as the map is, then cut to what is there
        v = json.loads((d / "city_view.json").read_text())             # the view as blend_render.py drew it in
        pic, pad = backed(im.convert("RGBA"), px)
        a = pic.getchannel("A")
        if c.get("halo"):
            pic = glowing(pic, px, c["halo"])
        pic = finish.finish(pic.convert("RGB"), px).convert("RGBA"); pic.putalpha(a)
        box = a.getbbox() or (0, 0, *a.size)
        pic = pic.crop(box); box = (box[0] - pad, box[1] - pad)
        if flat:
            on = Image.new("RGB", pic.size, (30, 62, 82)); on.paste(pic, (0, 0), pic)
            on.save(d / "city_flat.png"); log(c["name"], "flat view in", round(time.time() - t), "s:", d / "city_flat.png")
            return None
    else:
        fin = dict(look["finish"], block=[g0x - 1, g0y - 1], water_mask=str(d / "city_water.png"),
                   span=float(n + 2))
        # a hole in the ground with nothing under it is shadow, not the pale sky below the world
        where_ = np.asarray(Image.open(d / "city_where.png").convert("RGB")); im_ = np.asarray(im.convert("RGB")).copy()
        if where_.shape == im_.shape:
            void = np.asarray(Image.fromarray(((where_.max(2) == 0) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0
            im_[void] = (16, 14, 12); im = Image.fromarray(im_)
        rgb = finish.fantasy(finish.finish(im.convert("RGB"), px), Image.open(d / "city_where.png"), px, **fin)
        # faded at its edges into the map round it
        W_, H_ = rgb.size
        fx_ = np.clip(np.minimum(np.arange(W_), W_ - 1 - np.arange(W_)) / (FADE * W_), 0, 1)
        fy_ = np.clip(np.minimum(np.arange(H_), H_ - 1 - np.arange(H_)) / (FADE * H_), 0, 1)
        alpha = (np.minimum(fy_[:, None], fx_[None, :]) ** 0.7 * 255).astype(np.uint8)
        # drawn only where something was taken off (blend_render's gone pass), so that nothing else changes as it comes in
        if (d / "city_gone.png").exists() and (c.get("open") or variant):
            off = np.asarray(Image.open(d / "city_gone.png").convert("RGB"))
            # a tree cleared for the view (blue) goes only where it hides an opened building: the rest stay as on the map
            built, tree = off[..., 0] > 40, (off[..., 2] > 40) & (off[..., 0] <= 40)
            near = built
            for _ in range(24 * px // 1024):
                grown = np.asarray(Image.fromarray((near * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5))) > 0
                near = built | grown & tree
            gone = Image.fromarray((near * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.2))
            alpha = np.asarray(gone).astype(np.uint8)
            if (d / "city_water.png").exists() and c.get("wet", True):      # and on the water round it, where its reflection lies
                wet = np.asarray(Image.open(d / "city_water.png").convert("L").resize(gone.size)).astype(np.float32) / 255
                k = px / 1024
                wide = gone.filter(ImageFilter.MaxFilter(2 * int(30 * k) + 1)).filter(ImageFilter.GaussianBlur(10 * k))
                alpha = np.maximum(alpha, np.asarray(wide) * wet).astype(np.uint8)
        if c.get("shade_too"):
            # a great crown's shadow goes with it, and lies far past what the crown itself hid: the picture covers all the ground that is
            # lighter for it, or the shadow ended at the cut-away's edge (Jordan's note on the Elwynn tree)
            was = as_mapped(rgb.size, (v[0] + fx + DX - gx0) * map_px, (v[1] + fy + DY - gy0) * map_px * cos_t, px)
            soft = lambda im_, r: np.asarray(im_.convert("L").filter(ImageFilter.GaussianBlur(r * px / 1024))).astype(np.float32)
            lit = Image.fromarray(((soft(rgb, 5) - soft(was, 5) > 5) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(6 * px / 1024)).point(lambda q: 255 if q > 110 else 0)
            k_ = 4; near = np.asarray(Image.fromarray(alpha).resize((W_ // k_, H_ // k_))) > 40; over_ = (np.asarray(lit.resize((W_ // k_, H_ // k_))) > 0) | near
            while True:
                grown = (np.asarray(Image.fromarray((near * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(9))) > 0) & over_
                if (grown == near).all(): break
                near = grown
            wide = Image.fromarray((near * 255).astype(np.uint8)).resize((W_, H_), Image.BILINEAR).filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(9 * px / 1024))
            alpha = np.maximum(alpha, np.asarray(wide))
        if c.get("set_in"):
            # a city cut away by itself, seen by the same camera, laid in its place in the mountain, with a little shade round it
            e = work / c["set_in"]; there, had_e = json.loads((e / "city_view.json").read_text()), json.loads((e / "prepared.json").read_text())
            ci = Image.open(e / "city.png").convert("RGBA"); ci = ci.resize((round(there[2] * px), round(ci.height * there[2] * px / ci.width)), Image.LANCZOS)
            on = Image.new("RGBA", ci.size, (44, 40, 37, 255)); on.alpha_composite(ci)
            halo = c.get("halo") or next(q for q in CITIES if q["name"] == c["set_in"]).get("halo")
            if halo: on = glowing(on, px, halo)
            at = (round((there[0] + had_e["gx"] - v[0] - g0x) * px), round((there[1] + had_e["gy"] - v[1] - g0y) * px * cos_t))
            ca = Image.new("L", rgb.size, 0); ca.paste(ci.getchannel("A"), at)
            if c.get("clip"):               # ("edge": only its edge)
                # what runs on past the pit's walls is under the ground there (the Undercity's sewer lay over the hill)
                if c["clip"] != "edge":
                    r_ = 2 * int(16 * px / 1024) + 1
                    pit = Image.fromarray(alpha).point(lambda q: 255 if q > 128 else 0).filter(ImageFilter.MaxFilter(r_)).filter(ImageFilter.MinFilter(r_)).filter(ImageFilter.GaussianBlur(px / 1024))
                    ca = Image.fromarray(np.minimum(np.asarray(ca), np.asarray(pit)))
                    ci.putalpha(ca.crop((*at, at[0] + ci.width, at[1] + ci.height)))
                # the pit's edge in one line: it went by the ground's cells, in steps, with scraps of what stood by it. Only the
                # largest piece, evened over a few yards, soft at the very edge
                k_ = 8; whole = np.asarray(Image.fromarray(np.maximum(alpha, np.asarray(ca))).resize((W_ // k_, H_ // k_), Image.BOX)) > 100
                here = np.zeros_like(whole); mid = np.argwhere(whole); mid = mid[np.abs(mid - mid.mean(0)).sum(1).argmin()]; here[tuple(mid)] = True
                while True:
                    grown = (np.asarray(Image.fromarray((here * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0) & whole
                    if (grown == here).all(): break
                    here = grown
                even = Image.fromarray((here * 255).astype(np.uint8)).resize((W_, H_), Image.BICUBIC).filter(ImageFilter.GaussianBlur(17 * px / 1024))
                even = np.clip((np.asarray(even).astype(np.float32) / 255 - 0.46) / 0.08, 0, 1)
                even = (np.asarray(Image.fromarray((even * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.5 * px / 1024)))).astype(np.uint8)
                # (north of the city stand the ruins, taken off tower by tower: there by their own outlines, or their tops were left behind)
                north = ca.getbbox()[1]; own = np.where(np.asarray(Image.fromarray((here * 255).astype(np.uint8)).resize((W_, H_), Image.NEAREST).filter(ImageFilter.MaxFilter(2 * k_ + 1))) > 0, alpha, 0)
                alpha = np.where(np.arange(H_)[:, None] < north, np.maximum(own, even), even).astype(np.uint8)
            shade = np.maximum(np.asarray(ca.filter(ImageFilter.GaussianBlur(5 * px / T))), np.asarray(ca.filter(ImageFilter.GaussianBlur(14 * px / T))) * 0.7).astype(np.float32) / 255
            warm = Image.new("RGB", rgb.size); warm.paste(ci.convert("RGB"), at, ci.getchannel("A"))          # and the halls' own light on the rock beside them
            warm = np.asarray(warm.filter(ImageFilter.GaussianBlur(9 * px / T))).astype(np.float32)
            rgb = Image.fromarray(np.clip(np.asarray(rgb).astype(np.float32) * (1 - 0.5 * shade)[..., None] + warm * 0.4, 0, 255).astype(np.uint8))
            rgb.paste(finish.finish(on.convert("RGB"), px), at, ci.getchannel("A")); alpha = np.maximum(alpha, np.asarray(ca))
        pic = rgb.convert("RGBA"); pic.putalpha(Image.fromarray(alpha))
        box = (0, 0, W_, H_)
    if "--try" in sys.argv:                 # only to look at: into the work folder, nothing on the map changes
        on = Image.new("RGB", pic.size, (30, 62, 82)); on.paste(pic, (0, 0), pic); on.save(d / f"try_{variant or 'plain'}.png"); pic.save(d / f"over_{variant or 'plain'}.png")
        (d / f"over_{variant or 'plain'}.json").write_text(json.dumps([(v[0] + fx + DX - gx0) * map_px + box[0] * map_px / px, (v[1] + fy + DY - gy0) * map_px * cos_t + box[1] * map_px / px]))
        log(c["name"], variant or "plain", "tried in", round(time.time() - t), "s,", pic.size, "px")
        return None
    (out / "cities").mkdir(exist_ok=True)
    # (whole before it takes the old one's place: one cut short was live for a while. Optimised, a big one took minutes for a tenth less)
    new = out / "cities" / f"{c['name']}.new.png"; pic.save(new, compress_level=6); new.replace(out / "cities" / f"{c['name']}.png")
    # its place on the map picture: the view's corner at sea level, in map pixels, plus the crop
    k = map_px / px
    gx_, gy_ = v[0] + fx + DX, v[1] + fy + DY          # the view's corner in grid tiles
    place = dict(name=c["name"], cut=bool(c.get("cut")), file=f"cities/{c['name']}.png",
                 x=round((gx_ - gx0) * map_px + box[0] * k, 1), y=round((gy_ - gy0) * map_px * cos_t + box[1] * k, 1),
                 w=round(pic.width * k, 1), h=round(pic.height * k, 1), px=px, updated=time.strftime("%Y-%m-%d %H:%M"))
    log(c["name"], "rendered in", round(time.time() - t), "s,", pic.size, "px")
    return place


def main():
    if os.name == "nt":
        import ctypes
        ctypes.windll.kernel32.SetThreadExecutionState(0x80000000 | 0x00000001)
    work.mkdir(parents=True, exist_ok=True)
    js = out / "cities.js"
    def placed(place=None):
        """The cities placed, with one more: read again each time, as another city may have been rendered meanwhile."""
        with gpu.turn(name="cities", poll=1) if place else contextlib.nullcontext():      # (not the join's: a join holds the map for half an hour)
            have = {p["name"]: p for p in json.loads(js.read_text().split("=", 1)[1].rstrip().rstrip(";"))} if js.exists() else {}
            if place:
                have[place["name"]] = place
                js.write_text("window.RELIEF_CITIES = " + json.dumps(list(have.values())) + ";\n")
        return have
    for c in CITIES:
        if names and c["name"] not in names:
            continue
        if c.get("trial") and "--try" not in sys.argv:          # (not chosen yet: never onto the map)
            log(c["name"], "is a trial: only with --try"); continue
        try:
            place = render(c)
            placed(place)
        except Exception as e:
            log(c["name"], "FAILED", e)
    log("cities:", ", ".join(placed()))


if __name__ == "__main__":
    main()
