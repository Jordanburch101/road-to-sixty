"""Water the game keeps inside its buildings (a WMO group's MLIQ: Stormwind's canals, moats, fountains), added to a
block's own water (water.npy and liquid.npy, blend_prep.py's) so blend_render.py draws it as it draws lakes. The ground's
water cells and a liquid's tiles are the same size (a chunk's eighth, 4.17 yards), so each tile with liquid fills the
cell under its centre, at its height. Our own reader, from the format as wowdev.wiki documents it.
Usage: python wmowater.py folder x y n   (the block blend_prep.py made for x y n; run after it)"""
import sys
ARGS = sys.argv[1:]
import json, math, struct
from pathlib import Path
import numpy as np
import adt, wmo

TILE = 533.33333
UNIT = TILE / 128
T = adt.tiles


def liquids(file_id, bank):
    """A building's liquids: for each group with one, its tiles' centres (model x, y), heights and kinds (0 water,
    1 lava, 2 slime..., as blend_prep.py's liquid.npy)."""
    root = T.casc(file_id)
    groups, use_ids = [], False
    for tag, at, size in adt.chunks(root):
        if tag == "MOHD":
            use_ids = bool(struct.unpack_from("<H", root, at + 60)[0] & 0x4)   # liquid types are LiquidType ids
        elif tag == "GFID":
            groups = list(struct.unpack_from(f"<{size // 4}I", root, at))
    out = []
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
            group_liquid = struct.unpack_from("<I", data, at + 0x34)[0]
            sub = {t: (a, s) for t, a, s in adt.chunks(data, at + 0x44, at + size)}
            if "MLIQ" not in sub:
                continue
            a, s = sub["MLIQ"]
            xv, yv, xt, yt = struct.unpack_from("<4I", data, a)
            cx, cy, cz = struct.unpack_from("<3f", data, a + 16)
            heights = np.frombuffer(data, np.float32, xv * yv * 2, a + 30).reshape(yv, xv, 2)[..., 1]   # flow bytes, height
            flags = np.frombuffer(data, np.uint8, xt * yt, a + 30 + xv * yv * 8).reshape(yt, xt)
            # the group's kind: a LiquidType id (adt.liquid_kinds), or the old numbering
            if use_ids or group_liquid >= 20:
                kind = bank.get(group_liquid, 0)
            elif group_liquid == 15:           # (none of its own: its tiles say what it is, or the Pools of Vision were lava)
                own = flags[(flags & 0x0F) != 0x0F] & 3; kind = {2: 1, 3: 2}.get(int(np.bincount(own).argmax()), 0) if len(own) else 0
            else:
                kind = {2: 1, 3: 2}.get((group_liquid - 1) & 3, 0) if group_liquid else 0
            jj, ii = np.nonzero((flags & 0x0F) != 0x0F)                  # 0x0F: no liquid on this tile
            if not len(ii):
                continue
            h = (heights[jj, ii] + heights[jj, ii + 1] + heights[jj + 1, ii] + heights[jj + 1, ii + 1]) / 4
            out.append((cx + (ii + 0.5) * UNIT, cy + (jj + 0.5) * UNIT, h, kind))
    return out


def main():
    folder, x, y, n = Path(ARGS[0]), int(ARGS[1]), int(ARGS[2]), int(ARGS[3])
    x0, y0, tiles = x - 1, y - 1, n + 2
    W = np.load(folder / "water.npy")
    L = np.load(folder / "liquid.npy") if (folder / "liquid.npy").exists() else np.zeros(W.shape, np.uint8)
    bank = adt.liquid_kinds()
    ids = adt.wdt_ids(wmo.folder_name)
    c0, r0 = x0 - wmo.DX, y0 - wmo.DY
    added, cache = 0, {}
    pools = []                                                           # small round ones (a moonwell's, a fountain's)
    for p in wmo.placements(ids, x0, y0, tiles):
        if p["file"] not in cache:
            try:
                cache[p["file"]] = liquids(p["file"], bank)
            except Exception as e:
                print("cannot read the water of", p["file"], e)
                cache[p["file"]] = []
        if not cache[p["file"]]:
            continue
        px, py, pz = p["pos"]
        a = math.radians(90 + p["rot"][1])                               # as unfinished.py places a building
        ca, sa = math.cos(a), math.sin(a)
        # A moonwell's or fountain's pool is a square of a few tiles whose corners its round rim hides in the game. As
        # cells of the ground's water it was widened to meet banks it has none of, and hung out in the air past the rim
        # (note 53): kept apart as a round, which blend_render.py lays inside the rim.
        if sum(len(l[0]) for l in cache[p["file"]]) <= 16 and len(cache[p["file"]]) == 1:
            lx, ly, h, kind = cache[p["file"]][0]
            mx, my = (lx.min() + lx.max()) / 2 * p["scale"], (ly.min() + ly.max()) / 2 * p["scale"]
            wide = min(lx.max() - lx.min(), ly.max() - ly.min()) + UNIT
            if wide > UNIT * 1.5:
                pools.append(dict(east=float(px - (mx * ca - my * sa) - c0 * TILE), north=float(-(mx * sa + my * ca + pz - r0 * TILE)),
                                  z=float(h.max() * p["scale"] + py), r=float(wide / 2 * p["scale"]), kind=int(kind)))
                continue
        # (so is one in a city's own group: the moonwell in Stormwind's Park, a square of 25 tiles, hung out over its lawn)
        round_ = [l for l in cache[p["file"]] if len(cache[p["file"]]) > 1 and 4 <= len(l[0]) <= 36 and min(np.ptp(l[0]), np.ptp(l[1])) > .8 * max(np.ptp(l[0]), np.ptp(l[1]))
                  and len(l[0]) > .8 * (np.ptp(l[0]) / UNIT + 1) * (np.ptp(l[1]) / UNIT + 1)]
        for lx, ly, h, kind in round_:
            mx, my = (lx.min() + lx.max()) / 2 * p["scale"], (ly.min() + ly.max()) / 2 * p["scale"]
            pools.append(dict(east=float(px - (mx * ca - my * sa) - c0 * TILE), north=float(-(mx * sa + my * ca + pz - r0 * TILE)),
                              z=float(h.max() * p["scale"] + py), r=float((np.ptp(lx) + UNIT) / 2 * p["scale"]), kind=int(kind)))
        # each tile sampled at its centre and four points round it: the building's grid lies turned on the
        # ground's, and one sample a tile would leave every other cell dry
        spots = []
        for lx, ly, h, kind in cache[p["file"]]:
            if any(lx is l[0] for l in round_): continue
            for ox, oy in ((0, 0), (-0.3, -0.3), (0.3, -0.3), (-0.3, 0.3), (0.3, 0.3)):
                spots.append((lx + ox * UNIT, ly + oy * UNIT, h, kind))
        for lx, ly, h, kind in spots:
            lx, ly, h = lx * p["scale"], ly * p["scale"], h * p["scale"]
            rx, ry = lx * ca - ly * sa, lx * sa + ly * ca
            e = px - rx - c0 * TILE                                      # east of the block's west edge
            nn = -(ry + pz - r0 * TILE)                                  # north, the block's top at 0
            i, j = (e / UNIT).astype(int), (-nn / UNIT).astype(int)
            ok = (i >= 0) & (i < W.shape[1]) & (j >= 0) & (j < W.shape[0])
            i, j, z = i[ok], j[ok], (h + py)[ok]
            cur = W[j, i]
            take = ~np.isfinite(cur) | (z > cur)
            W[j[take], i[take]] = z[take]
            L[j[take], i[take]] = kind
            added += int(take.sum())
    np.save(folder / "water.npy", W.astype(np.float32))
    np.save(folder / "liquid.npy", L.astype(np.uint8))
    (folder / "pools.json").write_text(json.dumps(pools))
    print("wmowater:", added, "water cells from buildings,", len(pools), "round pools")


if __name__ == "__main__":
    main()
