"""The game's buildings (WMO models) on a block of map tiles, for blend_render.py: where each stands (the tiles' obj0
files, MODF), and each building's geometry and textures (its root file's materials and group files). Our own reader,
from the formats as wowdev.wiki documents them. Writes, into a folder: models.json (the placements, in the block's
own yards, with the files they use) and, for each building, <file id>.npz (vertices, uvs, triangles, each triangle's
material) and its textures as PNGs. Usage: python wmo.py x y n folder  (the block blend_prep.py makes for x y n)"""
import sys
ARGS = sys.argv[1:]
import io, json, math, struct
from pathlib import Path
import numpy as np
from PIL import Image
import adt

TILE = 533.33333
T = adt.tiles
import cont
folder_name, DX, DY = cont.MAP, cont.DX, cont.DY


def placements(ids, x0, y0, tiles):
    """Every building placed on the block's tiles, once each (one placed across tiles is listed on each)."""
    seen, out = set(), []
    for j in range(tiles):
        for i in range(tiles):
            f = ids.get((x0 + i - DX, y0 + j - DY))
            if not f or not f[1]:
                continue
            data = T.casc(f[1])
            for tag, at, size in adt.chunks(data):
                if tag != "MODF":
                    continue
                for k in range(size // 64):
                    name, uid, px, py, pz, rx, ry, rz = struct.unpack_from("<2I6f", data, at + k * 64)
                    flags, doodad_set, name_set, scale = struct.unpack_from("<4H", data, at + k * 64 + 56)
                    if uid in seen or not flags & 0x8:          # 0x8: the name is a file id
                        continue
                    seen.add(uid)
                    out.append(dict(file=name, pos=(px, py, pz), rot=(rx, ry, rz), scale=(scale or 1024) / 1024))
    return out


def building(file_id, folder):
    """One building's geometry, with its textures as PNG files in folder; None if it can't be read."""
    root = T.casc(file_id)
    textures, groups = [], []
    for tag, at, size in adt.chunks(root):
        if tag == "MOMT":
            textures = [struct.unpack_from("<I", root, at + k * 64 + 12)[0] for k in range(size // 64)]
        elif tag == "GFID":
            groups = list(struct.unpack_from(f"<{size // 4}I", root, at))
    verts, uvs, tris, mats = [], [], [], []
    base = 0
    for g in groups:
        if not g:
            continue
        try:
            data = T.casc(g)
        except Exception:
            continue
        for tag, at, size in adt.chunks(data):
            if tag != "MOGP":
                continue
            sub = {t: (a, s) for t, a, s in adt.chunks(data, at + 0x44, at + size)}
            if "MOVT" not in sub or "MOVI" not in sub or "MOPY" not in sub:
                continue
            a, s = sub["MOVT"]; v = np.frombuffer(data, np.float32, s // 4, a).reshape(-1, 3)
            a, s = sub["MOVI"]; idx = np.frombuffer(data, np.uint16, s // 2, a).reshape(-1, 3).astype(np.int64)
            a, s = sub["MOPY"]; py = np.frombuffer(data, np.uint8, s, a).reshape(-1, 2)
            if "MOTV" in sub:
                a, s = sub["MOTV"]; uv = np.frombuffer(data, np.float32, len(v) * 2, a).reshape(-1, 2)
            else:
                uv = np.zeros((len(v), 2), np.float32)
            keep = py[:, 1] != 0xFF                              # material 255: collision only, never drawn
            verts.append(v); uvs.append(uv); tris.append(idx[keep] + base); mats.append(py[keep, 1])
            base += len(v)
    if not verts:
        return None
    for t in set(textures):
        png = folder / f"tex_{t}.png"
        if t and not png.exists():
            try:
                Image.open(io.BytesIO(T.casc(t))).convert("RGBA").save(png)
            except Exception:
                pass
    np.savez_compressed(folder / f"{file_id}.npz", verts=np.concatenate(verts), uvs=np.concatenate(uvs),
                        tris=np.concatenate(tris), mats=np.concatenate(mats), textures=np.array(textures, np.int64))
    return True


if __name__ == "__main__":
    x, y, n = (int(a) for a in ARGS[:3])
    out = Path(ARGS[3]); out.mkdir(parents=True, exist_ok=True)
    x0, y0, tiles = x - 1, y - 1, n + 2
    ids = adt.wdt_ids(folder_name)
    placed = placements(ids, x0, y0, tiles)
    # the placement's world spot in the block's own yards: east from its west edge, north up (the block's top at 0)
    for p in placed:
        px, py, pz = p["pos"]
        p["at"] = (px - (x0 - DX) * TILE, -(pz - (y0 - DY) * TILE), py)
    placed = [p for p in placed if -TILE < p["at"][0] < (tiles + 1) * TILE and -(tiles + 1) * TILE < p["at"][1] < TILE]
    made = {}
    for p in placed:
        if p["file"] not in made:
            made[p["file"]] = building(p["file"], out) is not None
    placed = [p for p in placed if made[p["file"]]]
    (out / "models.json").write_text(json.dumps(placed))
    print(len(placed), "buildings,", sum(made.values()), "models")
