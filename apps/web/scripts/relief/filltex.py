"""Colour for our filled land from the game's own ground textures, so it looks like more of the zone beside it. Each
map tile's tex0 file names its ground textures (MDID) and each chunk's layers (MCLY); on the game's own land of the
tiles round about, the texture used most on gentle ground becomes the filled land's flat texture, and the one used
most on steep ground its rock. Each tile's pair is chosen from the five by five tiles round it, nearer ones counting
more, and neighbouring tiles' choices are blended from tile centre to tile centre, so no seam shows. Textures repeat
eight times a chunk, as the game draws them (about every 4 yards).
Used by hires.py; python filltex.py folder x y n prints each tile's choice."""
import io, struct, sys
ARGS = sys.argv[1:]
import numpy as np
from PIL import Image
import adt, tilesrc

_textures = {}


def texture(file_id, size):
    """A ground texture, as RGB, size pixels square."""
    key = (file_id, size)
    if key not in _textures:
        im = Image.open(io.BytesIO(adt.tiles.casc(file_id))).convert("RGB")
        _textures[key] = np.asarray(im.resize((size, size), Image.LANCZOS)).astype(np.float32)
    return _textures[key]


def layers(file_id):
    """Each of a tile's 256 chunks' ground textures (file ids), base layer first."""
    data = adt.tiles.casc(file_id)
    mdid, out = [], []
    for tag, at, size in adt.chunks(data):
        if tag == "MDID":
            mdid = list(struct.unpack_from(f"<{size // 4}I", data, at))
        elif tag == "MCNK":
            found = []
            for sub, sat, ssize in adt.chunks(data, at, at + size):
                if sub == "MCLY":
                    found = [struct.unpack_from("<I", data, sat + k * 16)[0] for k in range(ssize // 16)]
            out.append([mdid[k] for k in found if k < len(mdid) and mdid[k]])
    return out


def choices(H, weight, x, y, tiles):
    """For each tile of the block, its (flat, rock) texture file ids, or None where no game land is near."""
    use = {}                                             # (tile) -> {texture: [gentle use, steep use]}
    for j in range(tiles):
        for i in range(tiles):
            f = tilesrc.ids.get((x - 1 + i - tilesrc.DX, y - 1 + j - tilesrc.DY))
            if not f or not f[3]:
                continue
            per = layers(f[3])
            got = {}
            for k, ls in enumerate(per):
                cy, cx = divmod(k, 16)
                r, q = j * 128 + cy * 8, i * 128 + cx * 8
                if weight[r:r + 8, q:q + 8].mean() > 0.3:
                    continue                             # our land, not the game's
                h = H[r:r + 9, q:q + 9]
                steep = float(np.hypot(*np.gradient(h)).mean() / 4.17)
                for n, t in enumerate(ls):
                    share = 1.0 if n == 0 else 0.5
                    g = got.setdefault(t, [0.0, 0.0])
                    g[0] += share * max(0.0, 1 - steep * 2)
                    g[1] += share * min(1.0, steep * 2)
            use[(i, j)] = got
    out = {}
    for j in range(tiles):
        for i in range(tiles):
            total = {}
            for (a, b), got in use.items():
                d = max(abs(a - i), abs(b - j))
                if d > 2:
                    continue
                wd = 1.0 / (1 + d * d)
                for t, (g, s) in got.items():
                    e = total.setdefault(t, [0.0, 0.0]); e[0] += g * wd; e[1] += s * wd
            if total:
                # only textures that cover a real share of the ground round about: a moss or a neighbour's patch at
                # the edge is not this place's rock
                whole = sum(g + s for g, s in total.values())
                common = {t: v for t, v in total.items() if (v[0] + v[1]) > 0.08 * whole} or total
                order = sorted(common, key=lambda t: -common[t][0])
                flat = order[0]
                second = order[1] if len(order) > 1 else flat
                rock = max(common, key=lambda t: common[t][1] - 0.3 * common[t][0])
                out[(i, j)] = (flat, rock, second)
    return out


def tile_colour(pick, slope, px, origin):
    """One tile's filled colour, px square, from its (flat, rock, second flat) textures and its slope (0 flat to 1
    steep): the two flat textures mixed by a soft large-scale pattern fixed to the world, so the ground is not one
    even colour, then rock on the steep."""
    import bounds
    rep = max(4, px // 128)                              # 8 repeats a chunk, 16 chunks a tile
    flat, rock, second = (np.tile(texture(t, rep), (px // rep + 1, px // rep + 1, 1))[:px, :px] for t in pick)
    yy, xx = np.mgrid[0:px:8, 0:px:8] / px
    patch = bounds.fbm((origin[0] + xx) * 3.0, (origin[1] + yy) * 3.0, 3, 77)
    patch = np.asarray(Image.fromarray(np.clip(patch * 0.5 + 0.5, 0, 1).astype(np.float32), "F").resize((px, px), Image.BILINEAR))
    mix = np.clip((patch - 0.45) / 0.2, 0, 1)[..., None] * 0.7
    ground = flat * (1 - mix) + second * mix
    return ground * (1 - slope[..., None]) + rock * slope[..., None]


def tile_fill(picks, H, i, j, px, at=(0, 0)):
    """Tile (i, j)'s filled colour, px square (RGB float), with the choices of the tile centres round each pixel blended
    (tent weights), so tiles meet without a seam; None if no choice is near. at: the block's first tile on the grid,
    so the ground's pattern is the world's, the same in every block."""
    h = H[j * 128:(j + 1) * 128 + 1, i * 128:(i + 1) * 128 + 1].astype(np.float32)
    hf = np.asarray(Image.fromarray(h, "F").resize((px + 1, px + 1), Image.BILINEAR))
    gy, gx = np.gradient(hf, 533.333 / px)
    slope = np.clip((np.hypot(gx, gy)[:px, :px] - 0.35) / 0.6, 0, 1)
    yy, xx = np.mgrid[0:px, 0:px] / px
    yy, xx = yy + j, xx + i
    acc = np.zeros((px, px, 3), np.float32); wsum = np.zeros((px, px), np.float32)
    for b in (j - 1, j, j + 1):
        for a in (i - 1, i, i + 1):
            if (a, b) not in picks:
                continue
            wt = np.clip(1 - np.abs(xx - (a + 0.5)), 0, 1) * np.clip(1 - np.abs(yy - (b + 0.5)), 0, 1)
            if wt.max() <= 0:
                continue
            acc += tile_colour(picks[(a, b)], slope, px, (at[0] + i, at[1] + j)) * wt[..., None]; wsum += wt
    if wsum.max() <= 0:
        return None
    ok = wsum > 1e-6
    acc[ok] /= wsum[ok][:, None]
    return acc


if __name__ == "__main__":
    from pathlib import Path
    folder, x, y, n = Path(ARGS[0]), int(ARGS[1]), int(ARGS[2]), int(ARGS[3])
    H = np.load(folder / "heights.npy")
    w = np.asarray(Image.open(folder / "weight.png").convert("L").resize(((n + 2) * 128,) * 2, Image.BILINEAR)) / 255
    for k, v in sorted(choices(H, w, x, y, n + 2).items()):
        print(k, v)
