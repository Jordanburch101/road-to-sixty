"""The packed map (webpack.py's relief.pmtiles) as the site is sent it: the same tiles, untouched, in small files of 4 by 4.

    python blocks.py relief.pmtiles OUT          fills OUT/ and prints what is in it

One file read a piece at a time is never kept by the browser, nor near the player by Cloudflare, and a file a tile is a request
a tile. In blocks a screen of tiles is some six requests, all of them kept: measured, a screen came in 80 ms, not 190, and
in 7 when it had been seen before. The first levels, which a page opens on, are one file: first.bin.

A file is a count of tiles and, for each, five numbers (level, x, y, where its picture begins, its bytes), all of 32 bits, low
byte first; then the pictures, those of the widest level first, two alike kept once. packages/map/src/tiles.ts reads them, a
tile as soon as its own bytes are there."""
import base64, gzip, json, shutil, struct, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

FIRST, SIDE = 4, 4                 # the last level in first.bin; tiles a block's side


def packed(path):
    """What a packed map says of itself, and its tiles: (level, x, y) -> (where in the file, bytes)."""
    from webpack import tile_id
    def numbers(b):
        out, v, s = [], 0, 0
        for c in b:
            v |= (c & 127) << s; s += 7
            if c < 128:
                out.append(v); v = s = 0
        return out
    with open(path, "rb") as f:
        head = struct.unpack("<11Q", f.read(127)[8:96]); have = {}
        def read(at, length):
            f.seek(at); q = numbers(gzip.decompress(f.read(length))); n, i, end = q[0], 0, 0
            for k in range(n):
                i += q[1 + k]; run, size, where = q[1 + n + k], q[1 + 2 * n + k], q[1 + 3 * n + k] - 1
                if where < 0:                            # (it follows on from the one before)
                    where = end
                end = where + size
                yield i, run, where, size
        for i, run, where, size in list(read(head[0], head[1])):
            for j, many, at, bytes_ in [(i, run, where, size)] if run else list(read(head[4] + where, size)):
                for k in range(many):
                    have[j + k] = (head[6] + at, bytes_)
        f.seek(head[2]); top = json.loads(gzip.decompress(f.read(head[3])))["relief"]
    out = {}
    for z in range(top["levels"] + 1):
        side = 2 ** (top["levels"] - z) * top["tile"]
        for y in range(-(-top["height"] // side)):
            for x in range(-(-top["width"] // side)):
                if (at := have.get(tile_id(z, x, y))):
                    out[z, x, y] = at
    assert len(out) == len(have), "some tiles lie outside the map"
    return top, out


def block(body, tiles):
    """One file's bytes. tiles: ((level, x, y), (where in body, bytes)), as they are to be sent."""
    at, table, pictures, seen = 4 + 20 * len(tiles), [], [], {}
    for (z, x, y), where in tiles:
        if where not in seen:
            seen[where] = at; pictures.append(body[where[0]:where[0] + where[1]]); at += where[1]
        table += [z, x, y, seen[where], where[1]]
    return struct.pack(f"<{1 + len(table)}I", len(tiles), *table) + b"".join(pictures)


def blocks(path, out):
    """Fills out, and gives what the page must know: which tiles there are, a bit a tile, row by row, for each level."""
    top, tiles = packed(path); body = Path(path).read_bytes(); files = {}
    for t in sorted(tiles.items(), key=lambda t: (t[0][0], t[0][2], t[0][1])):
        z, x, y = t[0]; files.setdefault("first" if z <= FIRST else f"{z}/{x // SIDE}_{y // SIDE}", []).append(t)
    new = Path(out).with_name(Path(out).name + ".new"); shutil.rmtree(new, ignore_errors=True)
    for z in range(FIRST + 1, top["levels"] + 1):
        (new / str(z)).mkdir(parents=True)
    with ThreadPoolExecutor(8) as pool:
        sizes = list(pool.map(lambda f: (new / f"{f[0]}.bin").write_bytes(block(body, f[1])), files.items()))
    shutil.rmtree(out, ignore_errors=True); new.replace(out)          # (whole before it takes the old one's place)
    have = []
    for z in range(top["levels"] + 1):
        side = 2 ** (top["levels"] - z) * top["tile"]; w, h = -(-top["width"] // side), -(-top["height"] // side); bits = bytearray(-(-w * h // 8))
        for (l, x, y) in tiles:
            if l == z:
                bits[(y * w + x) >> 3] |= 1 << ((y * w + x) & 7)
        have.append([w, h, base64.b64encode(bytes(bits)).decode()])
    print(len(tiles), "tiles in", len(files), "files,", round(sum(sizes) / 1e6, 1), "MB; first.bin", round((Path(out) / "first.bin").stat().st_size / 1e3), "kB")
    return dict(tiles=Path(out).name, first=FIRST, side=SIDE, have=have)


if __name__ == "__main__":
    blocks(sys.argv[1], sys.argv[2])
