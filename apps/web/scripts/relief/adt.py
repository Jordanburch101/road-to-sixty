"""Reads the game's terrain files (root ADTs) for the map's relief: each map tile's ground heights and its water.
Our own reader, from the file format as wowdev.wiki documents it."""
import json, struct, sys
from pathlib import Path
import os
# map-tiles.py, beside this folder, downloads and caches the game's files; it reads its build and cache folder from
# the command line, so they are set here (RELIEF_BUILD, RELIEF_CACHE override them).
HERE = Path(__file__).resolve().parent
_argv = sys.argv
sys.argv = [sys.argv[0], os.environ.get("RELIEF_BUILD", "1.60.1.71427"),
            os.environ.get("RELIEF_CACHE", str(HERE.parents[1] / ".map-cache")), "relief"]
sys.path.insert(0, str(HERE.parent))
import importlib
tiles = importlib.import_module("map-tiles")
sys.argv = _argv            # given back: a script importing this before reading its own arguments still has them
import numpy as np

def chunks(data, start=0, end=None):
    i, end = start, len(data) if end is None else end
    while i + 8 <= end:
        tag, size = data[i:i + 4][::-1].decode("latin1"), struct.unpack_from("<I", data, i + 4)[0]
        yield tag, i + 8, size
        i += 8 + size

def wdt_ids(folder):
    """(col, row) -> the eight file IDs of each map tile (MAID): root ADT first, the minimap's last."""
    found = json.loads(tiles.fetch(f"https://wago.tools/api/files?search=world/maps/{folder}/{folder}.wdt&version={tiles.BUILD}", f"{tiles.BUILD}-{folder}-wdt.json"))
    data = tiles.casc(next(iter(found)))
    for tag, at, size in chunks(data):
        if tag == "MAID":
            return {(i % 64, i // 64): struct.unpack_from("<8I", data, at + i * 32) for i in range(4096) if struct.unpack_from("<8I", data, at + i * 32)[0]}

def liquid_kinds():
    """What each of the game's liquids is drawn as, by its LiquidType id: 0 water (left out), 1 lava, 2 slime, 3 fel (glowing
    green), 4 fel tainted water, 5 tar. Its sound tells lava and slime from water, but Forever's fel pools (Felwood) and
    tar pits (Un'Goro) sound like lava too, so those go by their names."""
    out = {}
    for r in tiles.table("LiquidType"):
        name, bank = r["Name"].lower(), int(r["SoundBank"] or 0)
        kind = (4 if "fel tainted" in name else 5 if "tar pit" in name else 3 if "- fel -" in name or name == "green lava"
                else {2: 1, 3: 2}.get(bank, 0))
        if kind: out[int(r["ID"])] = kind
    return out

def read(file_id):
    """A map tile's heights, 129 x 129 (yards, a sample every 4.17 yards, north row first), and its water: a 128 x 128
    mask of where liquid is, and the liquid's height there (nan elsewhere)."""
    data = tiles.casc(file_id)
    height = np.full((129, 129), np.nan, np.float32)
    water = np.full((128, 128), np.nan, np.float32)
    kinds = np.zeros((128, 128), np.uint16)
    mh2o = None
    for tag, at, size in chunks(data):
        if tag == "MCNK":
            ix, iy = struct.unpack_from("<2I", data, at + 4)
            base = struct.unpack_from("<3f", data, at + 0x68)[2]
            for sub, sat, ssize in chunks(data, at + 128, at + size):
                if sub == "MCVT":
                    v = np.frombuffer(data, np.float32, 145, sat)
                    outer = np.array([v[r * 17:r * 17 + 9] for r in range(9)])
                    height[iy * 8:iy * 8 + 9, ix * 8:ix * 8 + 9] = outer + base
        elif tag == "MH2O":
            mh2o = (at, size)
    if mh2o:
        at, _ = mh2o
        for c in range(256):
            ofs, layers, _ = struct.unpack_from("<3I", data, at + c * 12)
            if not layers:
                continue
            cy, cx = divmod(c, 16)
            for l in range(layers):
                inst = at + ofs + l * 24
                kind, lvf, lo, hi, x0, y0, w, h, ofs_bits, ofs_verts = struct.unpack_from("<2H2f4B2I", data, inst)
                bits = None
                if ofs_bits:
                    n = (w * h + 7) // 8
                    bits = int.from_bytes(data[at + ofs_bits:at + ofs_bits + n], "little")
                # the water's height at each of its points where the game stores them (a waterfall or a slope runs
                # through the chunk), each cell the mean of its four corners; else its one level. (The chunk's highest
                # level for all of it lifts a lake to the top of the fall that feeds it.)
                level = None
                if ofs_verts and lvf in (0, 1, 3):
                    level = np.frombuffer(data, np.float32, (w + 1) * (h + 1), at + ofs_verts).reshape(h + 1, w + 1)
                    if not np.all(np.isfinite(level)) or np.abs(level).max() > 1e5:
                        level = None
                for k in range(w * h):
                    if bits is not None and not (bits >> k) & 1:
                        continue
                    yy, xx = divmod(k, w)
                    r, q = cy * 8 + y0 + yy, cx * 8 + x0 + xx
                    if lvf == 2:
                        water[r, q] = 0
                    elif level is not None:
                        water[r, q] = float(level[yy:yy + 2, xx:xx + 2].mean())
                    else:
                        water[r, q] = lo
                    kinds[r, q] = kind
    return height, water, kinds


def read_fine(file_id):
    """A map tile's heights at the game's full detail, 257 x 257 (a sample every 2.08 yards): each chunk's 9 x 9 outer
    heights and the 8 x 8 between them as the game stores them (MCVT's 145), and the points neither gives the mean of
    the four round them, as the game's own triangles meet there."""
    data = tiles.casc(file_id)
    fine = np.full((257, 257), np.nan, np.float32)
    for tag, at, size in chunks(data):
        if tag != "MCNK":
            continue
        ix, iy = struct.unpack_from("<2I", data, at + 4)
        base = struct.unpack_from("<3f", data, at + 0x68)[2]
        for sub, sat, ssize in chunks(data, at + 128, at + size):
            if sub == "MCVT":
                v = np.frombuffer(data, np.float32, 145, sat) + base
                r0, c0 = iy * 16, ix * 16
                for r in range(9):
                    fine[r0 + 2 * r, c0:c0 + 17:2] = v[r * 17:r * 17 + 9]
                for r in range(8):
                    fine[r0 + 2 * r + 1, c0 + 1:c0 + 16:2] = v[r * 17 + 9:r * 17 + 17]
    j, i = np.mgrid[0:257, 0:257]
    gap = (j % 2) != (i % 2)
    p = np.pad(fine, 1, constant_values=np.nan)
    around = np.stack([p[:-2, 1:-1], p[2:, 1:-1], p[1:-1, :-2], p[1:-1, 2:]])
    with np.errstate(all="ignore"):
        fine[gap] = np.nanmean(around, 0)[gap]
    return fine


def holes(file_id):
    """A map tile's holes, 128 x 128 (True where the game cuts the ground away, as under a building that reaches below
    it): each chunk's high-resolution holes (8 x 8, MCNK flag 0x10000) or else its low-resolution ones (4 x 4)."""
    data = tiles.casc(file_id)
    out = np.zeros((128, 128), bool)
    for tag, at, size in chunks(data):
        if tag != "MCNK":
            continue
        flags = struct.unpack_from("<I", data, at)[0]
        ix, iy = struct.unpack_from("<2I", data, at + 4)
        r0, c0 = iy * 8, ix * 8
        if flags & 0x10000:
            rows = data[at + 0x14:at + 0x1C]
            for y in range(8):
                for x in range(8):
                    if rows[y] >> x & 1:
                        out[r0 + y, c0 + x] = True
        else:
            low = struct.unpack_from("<H", data, at + 0x3C)[0]
            for y in range(4):
                for x in range(4):
                    if low >> (y * 4 + x) & 1:
                        out[r0 + y * 2:r0 + y * 2 + 2, c0 + x * 2:c0 + x * 2 + 2] = True
    return out
