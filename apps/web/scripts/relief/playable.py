"""Where the land is playable: the union of the game's zone shapes (the addon's ZoneMasks, made from the game's own
zone highlight art), placed on the map's grid by where each zone's map sits in the world (UiMapAssignment). Land
outside every zone is beyond the invisible walls: ours to draw."""
import numpy as np
from pathlib import Path
from PIL import Image
import adt
T = adt.tiles
MASKS = Path(__file__).resolve().parents[4] / "apps/addon/RoadToSixty/ZoneMasks"
SIZE, INNER, PAD = 64, 48, 8            # as scripts/zone-overlays.py saves them
# Land the game finished that no zone of the classic maps takes in (no ZoneMask): the game's own, not ours to fill.
# Continent, then grid tiles x0, y0, x1, y1.
EXTRA = [(0, 53.5, 18.5, 58.5, 23.8),    # Gilneas, behind the Greymane Wall
         (0, 67.0, 34.4, 70.2, 36.4),    # the walled keep on the isle off the Redridge coast, and its shore
         (0, 54.8, 13.7, 61.6, 16.1),    # southern Tirisfal: meadows, roads, Lordaeron's yards and the lake isles
         (2991, 30.0, 5.0, 50.0, 25.0)]  # Zephras Isle, Forever's own island, finished all over (its mask is island_2521)

def field(c, x0, y0, x1, y1, px, only=None):
    """0 to 1 over the grid tiles x0..x1, y0..y1, px pixels a tile: how much each spot lies in a zone of continent c (or in
    one of them, only, its map's ID)."""
    _, _, dx, dy = T.CONTINENTS[c]
    out = np.zeros(((y1 - y0) * px, (x1 - x0) * px), np.float32)
    rows = [a for a in T.table("UiMapAssignment") if a["MapID"] == str(c) and a["OrderIndex"] == "0"]
    gy, gx = np.mgrid[0:out.shape[0], 0:out.shape[1]]
    gx = x0 + (gx + 0.5) / px; gy = y0 + (gy + 0.5) / px
    for f in MASKS.glob("*.tga"):
        if not f.stem.isdigit() or (only and f.stem != str(only)): continue
        a = next((r for r in rows if r["UiMapID"] == f.stem), None)
        if a is None: continue
        u0, v0, u1, v1 = (float(a[k]) for k in ("UiMin_0", "UiMin_1", "UiMax_0", "UiMax_1"))
        south, east, north, west = (float(a[f"Region_{i}"]) for i in (0, 1, 3, 4))
        # grid place -> world yards -> the zone map's 0 to 1 -> the mask's pixel
        wy_ = (32 - (gx - dx)) * T.YARDS                  # west, yards
        nx_ = (32 - (gy - dy)) * T.YARDS                  # north, yards
        u = u0 + (west - wy_) / (west - east) * (u1 - u0)
        v = v0 + (north - nx_) / (north - south) * (v1 - v0)
        inside = (u >= 0) & (u <= 1) & (v >= 0) & (v <= 1)
        if not inside.any(): continue
        alpha = np.asarray(Image.open(f).convert("RGBA").getchannel("A")).astype(np.float32) / 255
        mx = np.clip((PAD + u * INNER).astype(int), 0, SIZE - 1); my = np.clip((PAD + v * INNER).astype(int), 0, SIZE - 1)
        out = np.maximum(out, np.where(inside, alpha[my, mx], 0))
    for cc, ax0, ay0, ax1, ay1 in EXTRA:
        if cc == c:
            if only: continue
            out = np.maximum(out, ((gx >= ax0) & (gx <= ax1) & (gy >= ay0) & (gy <= ay1)).astype(np.float32))
    return out
