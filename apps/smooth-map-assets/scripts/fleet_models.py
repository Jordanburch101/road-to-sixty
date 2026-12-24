"""The game's ships and zeppelin for fleet_render.py, with what hangs on them (sails, ropes, the zeppelin's balloon):

  RELIEF_CACHE=<download cache> python scripts/fleet_models.py <folder>

Writes <id>.npz, <id>_parts.npz and the textures there. The hulls are read by the relief's own reader (apps/web/scripts/
relief/wmo.py); the parts are models (M2) of their own, placed on the hull by its list of them."""
import io
import struct
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "web" / "scripts" / "relief"))
sys.argv = sys.argv[:1]         # (the reader looks at them when it loads)
import adt
import wmo

casc = wmo.T.casc
ELF_SAILS = 200046
# Which of its models each hull keeps: the rest is barrels and lamps, too small to see. The elves' ship keeps all above its deck.
PARTS = {116317: (200049,), 116342: (200053,), 116324: None}
DECK = 14


def model(file):
    """A model's points, their places on its textures, its triangles, each one's texture, and the textures' files."""
    d, chunks, at = casc(file), {}, 0
    while at + 8 <= len(d):
        size = struct.unpack_from("<I", d, at + 4)[0]
        chunks[d[at:at + 4].decode("latin1")] = (at + 8, size)
        at += 8 + size
    base = chunks["MD21"][0]
    n, o = struct.unpack_from("<2I", d, base + 0x3C)
    points = np.frombuffer(d, np.uint8, n * 48, base + o).reshape(n, 48)
    n, o = struct.unpack_from("<2I", d, base + 0x80)
    lookup = struct.unpack_from(f"<{n}H", d, base + o)
    textures = struct.unpack_from(f"<{chunks['TXID'][1] // 4}I", d, chunks["TXID"][0]) if "TXID" in chunks else ()
    skin = casc(struct.unpack_from("<I", d, chunks["SFID"][0])[0])
    (nv, ov), (ni, oi), _, (_, parts), (batches, batch) = (struct.unpack_from("<2I", skin, 4 + k * 8) for k in range(5))
    corners = np.frombuffer(skin, np.uint16, nv, ov)[np.frombuffer(skin, np.uint16, ni, oi)]
    tris, mats, seen = [], [], set()
    for k in range(batches):
        b = struct.unpack_from("<2B11H", skin, batch + k * 24)
        part, texture = b[3], b[8]
        if part in seen:
            continue
        seen.add(part)
        p = struct.unpack_from("<6H", skin, parts + part * 48)
        start = p[4] + (p[1] << 16)
        tris.append(corners[start:start + p[5]].reshape(-1, 3))
        mats.append(np.full(len(tris[-1]), lookup[texture] if texture < len(lookup) else 0))
    return (points[:, :12].copy().view(np.float32), points[:, 32:40].copy().view(np.float32),
            np.concatenate(tris).astype(int), np.concatenate(mats), textures)


def turned(q):
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


for hull, wanted in PARTS.items():
    wmo.building(hull, out)
    root = casc(hull)
    chunks = {name: (at, size) for name, at, size in adt.chunks(root)}
    at, size = chunks["MODI"]
    files = struct.unpack_from(f"<{size // 4}I", root, at)
    verts, uvs, tris, mats, textures, count, read = [], [], [], [], [], 0, {}

    def add(file, place, scale, q):
        global count
        if file not in read:
            read[file] = model(file)
        p, uv, t, m, files_of = read[file]
        verts.append((p @ turned(q).T) * scale + place)
        uvs.append(uv)
        tris.append(t + count)
        mats.append(m + len(textures))
        textures.extend(files_of)
        count += len(p)

    at, size = chunks["MODD"]
    for k in range(size // 40):
        n, x, y, z, *q, scale, _ = struct.unpack_from("<I3f4ffI", root, at + k * 40)
        file = files[n & 0xFFFFFF]
        if (file in wanted) if wanted else (z >= DECK or file == ELF_SAILS):
            add(file, [x, y, z], scale, q)
    if not wanted and ELF_SAILS not in read:
        add(ELF_SAILS, [0, 0, 0], 1, (0, 0, 0, 1))
    for t in set(textures):
        if t and not (out / f"tex_{t}.png").exists():
            Image.open(io.BytesIO(casc(t))).convert("RGBA").save(out / f"tex_{t}.png")
    np.savez_compressed(out / f"{hull}_parts.npz", verts=np.concatenate(verts), uvs=np.concatenate(uvs),
                        tris=np.concatenate(tris), mats=np.concatenate(mats), textures=np.array(textures))
    print(hull, len(read), "kinds of part,", sum(map(len, tris)), "triangles")
