"""The gulls and crows over the site's map (packages/map/src/birds.ts): the game's own two models, each on the round its own animation flies, where the
game has them; and gulls of ours over Stormwind's harbour.

    python birds.py VIEWER OUT                (RELIEF_EXPORT as for the renders)

VIEWER is the viewer's folder (for the map's grid), OUT the site's relief-live/birds. birds.json has
  kinds    the gull and the crow: seconds a round, frames in it, points, tri (three points each), col (a colour a triangle), mid (where its middle is
           in each frame, 50 to the yard), at (each point off that middle: base64 of int16, 4000 to the yard), wide (yards from wing to wing)
  birds    [kind, x, y, turned (radians), and for ours how wide its round is, how high it is and how fast], in the map's picture pixels at 512 a tile
The game has 2,130: only MANY of them are kept, or it is a crowd (Jordan's choice). They lie in the order they are to be kept in where too many
would show at once."""
import base64, csv, glob, json, math, os, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image
from flyers import at_time, spun, tracks

EXPORT = Path(os.environ.get("RELIEF_EXPORT", "."))
TILE, MAP_PX, LEAN = 1600 / 3, 512, math.radians(35)
KINDS = {"bird01": "seagull01", "bird02": "crow03"}         # and their skins
FPS, MANY = 15, .6
HARBOUR = [(38070, 16585), (38036, 16799), (38111, 16675), (38049, 16476), (38084, 16839), (38205, 16460), (38066, 16696), (38147, 16614), (38077, 16539),
           (38016, 16758), (38084, 16751), (38197, 16620), (38011, 16579), (38156, 16790), (38140, 16529), (38027, 16641)]


def luck(i):
    v = math.sin(i * 127.1 + 11.7) * 43758.5453
    return v - math.floor(v)


def model(file, casc):
    """A model's points, triangles and first animation, with a function for how it lies at a moment of that."""
    d = casc(file); chunks, at = {}, 0
    while at + 8 <= len(d):
        size = struct.unpack_from("<I", d, at + 4)[0]; chunks[d[at:at + 4]] = (at + 8, size); at += 8 + size
    base = chunks[b"MD21"][0]; array = lambda o: struct.unpack_from("<2I", d, base + o)
    n, o = array(0x3C); raw = np.frombuffer(d, np.uint8, n * 48, base + o).reshape(n, 48)
    place, share, bone, uv = raw[:, :12].copy().view(np.float32), raw[:, 12:16] / 255, raw[:, 16:20], raw[:, 32:40].copy().view(np.float32)
    share = share / np.maximum(share.sum(1, keepdims=True), 1e-6)
    skin = casc(struct.unpack_from("<I", d, chunks[b"SFID"][0])[0]); (nv, ov), (ni, oi) = (struct.unpack_from("<2I", skin, 4 + k * 8) for k in range(2))
    tri = np.frombuffer(skin, np.uint16, nv, ov)[np.frombuffer(skin, np.uint16, ni, oi)].reshape(-1, 3).astype(int)
    nb, ob = array(0x2C); _, anims = array(0x1C); long = struct.unpack_from("<HHI", d, base + anims)[2]
    ng, og = array(0x14); loops = [struct.unpack_from("<I", d, base + og + 4 * i)[0] for i in range(ng)]
    def track(a, kind):
        loop = struct.unpack_from("<h", d, a + 2)[0]
        return tracks(d, base, a, 0, kind), loops[loop] if loop >= 0 else 0
    bones = [(struct.unpack_from("<h", d, a + 8)[0], np.array(struct.unpack_from("<3f", d, a + 76)), [track(a + 16 + j * 20, "turn" if j == 1 else "") for j in range(3)])
             for a in (base + ob + k * 88 for k in range(nb))]
    def posed(t):
        M = []
        for parent, pivot, all_ in bones:
            go, turn, grow = (at_time(tr, t % loop if loop else t, rest) for (tr, loop), rest in zip(all_, (np.zeros(3), np.array([0, 0, 0, 1.]), np.ones(3))))
            R = spun(turn) * grow; m = np.eye(4); m[:3, :3] = R; m[:3, 3] = pivot + go - R @ pivot; M.append(M[parent] @ m if parent >= 0 else m)
        W = (np.array(M)[bone] * share[..., None, None]).sum(1)
        return (W[:, :3, :3] @ place[..., None])[..., 0] + W[:, :3, 3]
    return tri, uv, long, posed


def kind(name, skin, casc):
    folder = EXPORT / "world/critter/birds"; tri, uv, long, posed = model(json.loads((folder / f"{name}.json").read_text())["fileDataID"], casc)
    n = round(long / 1000 * FPS); P = np.array([posed(long * i / n) for i in range(n)]); C = P.mean(1)
    # a colour for each triangle: the mean of its skin where that isn't clear
    im = np.asarray(Image.open(folder / f"{skin}.png").convert("RGBA")).astype(float); h, w = im.shape[:2]; kept, col = [], []
    for t in tri:
        q = np.random.default_rng(1).dirichlet((1, 1, 1), 80) @ uv[t]; px = im[(np.clip(q[:, 1] % 1, 0, .999) * h).astype(int), (np.clip(q[:, 0] % 1, 0, .999) * w).astype(int)]; a = px[:, 3:] / 255
        if a.sum() > 8: kept.append(t); col.append([round(float(v)) for v in (px[:, :3] * a).sum(0) / a.sum()])
    return dict(seconds=long / 1000, frames=n, points=P.shape[1], tri=np.array(kept).reshape(-1).tolist(), col=col, mid=np.round(C * 50).astype(int).reshape(-1).tolist(),
                at=base64.b64encode(np.round((P - C[:, None]) * 4000).astype("<i2").tobytes()).decode(), wide=round(float(np.linalg.norm(P - C[:, None], axis=2).max() * 2), 2))


def placed(grid, continents):
    """Every one the game has: its kind, its place on the picture, how it is turned."""
    out = set()
    for c, folder in ((0, "azeroth"), (1, "kalimdor")):
        dx, dy = continents[c][2:]
        for f in glob.glob(f"{EXPORT.as_posix()}/maps/{folder}/adt_*_ModelPlacementInformation.csv"):
            for r in csv.DictReader(open(f, encoding="utf-8", errors="replace"), delimiter=";"):
                m = os.path.basename(r["ModelFile"].replace("\\", "/")).lower()[:-4]
                if m not in KINDS: continue
                x, up, z = (float(r[q]) for q in ("PositionX", "PositionY", "PositionZ"))
                out.add((m, round((x / TILE + dx - grid[0]) * MAP_PX, 1), round(((z / TILE + dy - grid[1]) * math.cos(LEAN) - up * math.sin(LEAN) / TILE) * MAP_PX, 1), round(90 + float(r["RotationY"]))))
    return sorted(out)


if __name__ == "__main__":
    import adt
    viewer, out = map(Path, sys.argv[1:3]); out.mkdir(parents=True, exist_ok=True)
    grid = json.loads((viewer / "sharp/manifest.js").read_text().split("=", 1)[1].strip().rstrip(";"))["grid"]; names = list(KINDS); rows = []
    for i, (m, x, y, turn) in enumerate(all_ := placed(grid, adt.tiles.CONTINENTS)):
        if luck(i + 5000) <= MANY: rows.append((luck(i + 5000), [names.index(m), x, y, round(math.radians(turn), 3)]))
    for i, (x, y) in enumerate(HARBOUR): rows.append((luck(i + 20) * MANY, [0, x, y, round(luck(i + 90) * 6.28, 3), round(.8 + luck(i + 70) * .9, 2), round(8 + luck(i + 50) * 26, 1), round(.75 + luck(i + 10) * .35, 2)]))
    (out / "birds.json").write_text(json.dumps(dict(kinds=[kind(*k, adt.tiles.casc) for k in KINDS.items()], birds=[r for _, r in sorted(rows, key=lambda r: r[0])]), separators=(",", ":")))
    print(len(rows), "of", len(all_), "birds,", (out / "birds.json").stat().st_size // 1024, "kB")
