"""A block's heights at the game's full detail, for blend_render.py ("fine": 1): the game's own terrain at two samples
a height cell (adt.read_fine) where the land is the game's, blend_prep.py's heights (our grown land) where it is
ours, joined by its weight.png; tiles with no terrain keep blend_prep's, enlarged. Writes heights_fine.npy.
Usage: python fine.py folder x y n   (the block blend_prep.py made for x y n)"""
import sys
ARGS = sys.argv[1:]
from pathlib import Path
import numpy as np
from PIL import Image
import adt, tilesrc

folder, x, y, n = Path(ARGS[0]), int(ARGS[1]), int(ARGS[2]), int(ARGS[3])
tiles = n + 2
H = np.load(folder / "heights.npy").astype(np.float64)               # (tiles*128+1) square
up = np.empty((tiles * 256 + 1,) * 2)
up[::2, ::2] = H
up[1::2, ::2] = (H[:-1] + H[1:]) / 2
up[:, 1::2] = (up[:, :-1:2] + up[:, 2::2]) / 2
fine = up.copy()
w = np.asarray(Image.open(folder / "weight.png").convert("L").resize((tiles * 256 + 1,) * 2, Image.BILINEAR)).astype(np.float64) / 255
ids = tilesrc.ids
found = 0
for j in range(tiles):
    for i in range(tiles):
        f = ids.get((x - 1 + i - tilesrc.DX, y - 1 + j - tilesrc.DY))
        if not f:
            continue
        t = adt.read_fine(f[0])
        r, q = j * 256, i * 256
        part = fine[r:r + 257, q:q + 257]
        # (placeholder ground at the sea's own level, which tilesrc.sunk made sea floor, stays sunk: put back, it drew a
        # line across the sea north-east of Azshara, note 67)
        fine[r:r + 257, q:q + 257] = np.where(np.isnan(t) | ((np.abs(t) < 0.01) & (part < -50)), part, t)
        found += 1
fine = fine * (1 - w) + up * w
np.save(folder / "heights_fine.npy", fine.astype(np.float32))
print("heights_fine.npy:", found, "tiles at full detail,", fine.shape)
