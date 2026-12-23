"""The high land beyond a block that throws its shadow into it (Teldrassil's crosses five tiles of sea): a block has one
tile of margin, so a longer shadow stopped or stepped at each block's edge. Written as far.npz for blend_render.py, which
stands it there unseen, only to cast shadows.
    RELIEF_CONTINENT=1 python far.py <block folder> gx gy tiles
    RELIEF_CONTINENT=1 python far.py --list           the blocks such shadows reach, and how much of each"""
import math, os, struct, sys
import numpy as np
import adt, cont, tilesrc
from pathlib import Path
AZIMUTH, ALTITUDE, PER = 300, 28, 32               # the sun, as preset.json has it; heights a tile
STEP = 533.3333 / PER
WX, WY = math.sin(math.radians(AZIMUTH)), -math.cos(math.radians(AZIMUTH))      # towards the sun, east and south
RISE = math.tan(math.radians(ALTITUDE))

def land():
    """The whole continent's heights, PER a tile, and the grid tile it starts at; kept, as it takes a minute to read."""
    keep = Path(os.environ.get("RELIEF_CACHE", ".")) / f"far_{cont.ID}.npz"
    if keep.exists():
        z = np.load(keep); return z["h"], int(z["x"]), int(z["y"])
    ks = list(tilesrc.ids); x0, y0 = min(k[0] for k in ks), min(k[1] for k in ks)
    h = np.full(((max(k[1] for k in ks) - y0 + 1) * PER, (max(k[0] for k in ks) - x0 + 1) * PER), -500, np.float32)
    for (tx, ty), f in tilesrc.ids.items():
        try: d = adt.tiles.casc(f[0])
        except Exception: continue
        t = np.full((128, 128), -500, np.float32)
        for tag, at, size in adt.chunks(d):
            if tag != "MCNK": continue
            ix, iy = struct.unpack_from("<2I", d, at + 4); base = struct.unpack_from("<f", d, at + 0x70)[0]
            for sub, sa, ss in adt.chunks(d, at + 128, at + size):
                if sub == "MCVT":
                    v = np.frombuffer(d, np.float32, 145, sa)
                    t[iy * 8:iy * 8 + 8, ix * 8:ix * 8 + 8] = np.array([v[r * 17:r * 17 + 8] for r in range(8)]) + base
        q = 128 // PER
        h[(ty - y0) * PER:(ty - y0 + 1) * PER, (tx - x0) * PER:(tx - x0 + 1) * PER] = t[::q, ::q]
    x, y = x0 + tilesrc.DX, y0 + tilesrc.DY
    tmp = keep.with_name(f"far_{cont.ID}_{os.getpid()}.npz"); np.savez_compressed(tmp, h=h, x=x, y=y); os.replace(tmp, keep)
    return h, x, y

def cut(h, x, y, gx, gy, w):
    """The w tiles square of land from grid (gx, gy), -500 where there is none."""
    out = np.full((w * PER, w * PER), -500, np.float32); a, b = (gy - y) * PER, (gx - x) * PER
    r0, r1, c0, c1 = max(a, 0), min(a + w * PER, h.shape[0]), max(b, 0), min(b + w * PER, h.shape[1])
    if r1 > r0 and c1 > c0: out[r0 - a:r1 - a, c0 - b:c1 - b] = h[r0:r1, c0:c1]
    return out

BEYOND = 8                                          # tiles looked at past the block: 1970 yards of height throw 7

def main():
    h, x, y = land()
    if sys.argv[1] == "--list":
        for gy in range(y // 4 * 4 - 6, y + h.shape[0] // PER + 8, 4):
            for gx in range(x // 4 * 4 - 21, x + h.shape[1] // PER + 8, 4):
                gx, gy = (gx + 17) // 4 * 4 - 17, (gy + 6) // 4 * 4 - 6
                a = cut(h, x, y, gx - 1 - BEYOND, gy - 1 - BEYOND, 6 + 2 * BEYOND)
                o = (BEYOND + 1) * PER; jj, ii = np.mgrid[o:o + 4 * PER, o:o + 4 * PER]
                z = np.maximum(a[jj, ii], 0); near, far = np.zeros(z.shape, bool), np.zeros(z.shape, bool)
                lo, hi = BEYOND * PER, (BEYOND + 6) * PER
                for k in range(1, int(BEYOND * PER)):
                    jn, in_ = np.round(jj + WY * k).astype(int), np.round(ii + WX * k).astype(int)
                    ok = (jn >= 0) & (in_ >= 0) & (jn < a.shape[0]) & (in_ < a.shape[1])
                    hit = ok & (a[np.clip(jn, 0, a.shape[0] - 1), np.clip(in_, 0, a.shape[1] - 1)] > z + k * STEP * RISE + 5)
                    own = (jn >= lo) & (jn < hi) & (in_ >= lo) & (in_ < hi)
                    near |= hit & own; far |= hit & ~own
                n = float((far & ~near).mean())
                if n > 0.002: print(f"{gx}_{gy}", round(n, 3), flush=True)
        return
    folder, gx, gy, n = Path(sys.argv[1]), int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
    w = n + 2; at, tiles = [], []
    for j in range(-BEYOND, w):
        for i in range(-BEYOND, w):
            if 0 <= i < w and 0 <= j < w: continue
            t = cut(h, x, y, gx - 1 + i, gy - 1 + j, 2)[:PER + 1, :PER + 1]
            away = math.hypot(max(0, -i - 1, i - w), max(0, -j - 1, j - w))
            if t.max() > 60 + away * 533 * RISE: at.append((i, j)); tiles.append(t)
    if at: np.savez_compressed(folder / "far.npz", at=np.array(at), h=np.array(tiles))
    print("far land:", len(at), "tiles", round(max((float(t.max()) for t in tiles), default=0)), "yards high")

if __name__ == "__main__":
    main()
