"""The gulls over Stormwind on the site's map (packages/map/src/birds.ts): the game's own model, on the round its own animation flies.

    python birds.py OUT                (RELIEF_EXPORT as for the renders)

OUT is the site's relief-live/birds. gulls.json has
  gull     seconds a round, frames in it, points, tri (three points each), col (a colour a triangle), mid (where its middle is in each
           frame, 50 to the yard), at (each point off that middle: base64 of int16, 4000 to the yard), wide (yards from wing to wing)
  birds    those over the harbour: [x, y, turned (radians), how wide its round is, how high it is and how fast], in the map's picture
           pixels at 512 a tile. The flock over the city is birds.ts's own.
A browser keeps the file for a month: give a changed one another name."""
import base64, json, math, os, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image
from flyers import at_time, spun, tracks

EXPORT = Path(os.environ.get("RELIEF_EXPORT", "."))
FPS = 15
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


def model_of(name, skin, casc):
    folder = EXPORT / "world/critter/birds"; tri, uv, long, posed = model(json.loads((folder / f"{name}.json").read_text())["fileDataID"], casc)
    n = round(long / 1000 * FPS); P = np.array([posed(long * i / n) for i in range(n)]); C = P.mean(1)
    # a colour for each triangle: the mean of its skin where that isn't clear
    im = np.asarray(Image.open(folder / f"{skin}.png").convert("RGBA")).astype(float); h, w = im.shape[:2]; kept, col = [], []
    for t in tri:
        q = np.random.default_rng(1).dirichlet((1, 1, 1), 80) @ uv[t]; px = im[(np.clip(q[:, 1] % 1, 0, .999) * h).astype(int), (np.clip(q[:, 0] % 1, 0, .999) * w).astype(int)]; a = px[:, 3:] / 255
        if a.sum() > 8: kept.append(t); col.append([round(float(v)) for v in (px[:, :3] * a).sum(0) / a.sum()])
    return dict(seconds=long / 1000, frames=n, points=P.shape[1], tri=np.array(kept).reshape(-1).tolist(), col=col, mid=np.round(C * 50).astype(int).reshape(-1).tolist(),
                at=base64.b64encode(np.round((P - C[:, None]) * 4000).astype("<i2").tobytes()).decode(), wide=round(float(np.linalg.norm(P - C[:, None], axis=2).max() * 2), 2))


if __name__ == "__main__":
    import adt
    out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
    birds = [[x, y, round(luck(i + 90) * 6.28, 3), round(.8 + luck(i + 70) * .9, 2), round(8 + luck(i + 50) * 26, 1), round(.75 + luck(i + 10) * .35, 2)] for i, (x, y) in enumerate(HARBOUR)]
    (out / "gulls.json").write_text(json.dumps(dict(gull=model_of("bird01", "seagull01", adt.tiles.casc), birds=birds), separators=(",", ":")))
    print(len(birds), "gulls,", (out / "gulls.json").stat().st_size // 1024, "kB")
