"""The relief map as the website would send it, made from the viewer's own (which stays as it is: the join and the close-ups
read it): every tile as WebP in one PMTiles file, which a browser reads piece by piece straight from a file store, and the
cities' close-ups as WebP.

    python webpack.py MAP OUT [--quality 82] [--cities]

MAP is the viewer's folder (with sharp/ and cities.js), OUT a folder of its own: relief.pmtiles, relief.json (what the
picture is: its size, levels, tilt and place on the grid) and cities/. --cities makes the close-ups alone again.

The tiles are 256 px and level 0 is the whole map, so a level's tiles always fit PMTiles' square of 2^level a side; it is
not a globe, and its bounds in the header mean nothing. A tile of open sea is not in the file, as it is not in sharp/:
the reader leaves the sea's colour there. The format is PMTiles 3 (github.com/protomaps/PMTiles, spec/v3)."""
import argparse, gzip, io, json, os, shutil, struct, sys, time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from PIL import Image

ROOT = 16384 - 127                 # the header and the first directory are read in one go of 16 kB
LEAF = 4096                        # entries in a directory of the second kind


def tile_id(z, x, y):
    """A tile's number along PMTiles' Hilbert curve, so that neighbours lie near each other in the file."""
    n, d = 1 << z, 0
    s = n >> 1
    while s:
        rx, ry = int(bool(x & s)), int(bool(y & s))
        d += s * s * ((3 * rx) ^ ry)
        if not ry:
            if rx:
                x, y = n - 1 - x, n - 1 - y
            x, y = y, x
        s >>= 1
    return ((1 << (2 * z)) - 1) // 3 + d


def varint(v, out):
    while v > 127:
        out.append(v & 127 | 128); v >>= 7
    out.append(v)


def directory(entries):
    """Entries (id, run, length, offset) as PMTiles writes them: column by column, ids as differences, gzipped."""
    out, last = bytearray(), 0
    varint(len(entries), out)
    for i, *_ in entries:
        varint(i - last, out); last = i
    for _, run, _, _ in entries:
        varint(run, out)
    for _, _, length, _ in entries:
        varint(length, out)
    for k, (_, _, _, at) in enumerate(entries):
        follows = k and at == entries[k - 1][3] + entries[k - 1][2]
        varint(0 if follows else at + 1, out)
    return gzip.compress(bytes(out), mtime=0)


def small(job):
    path, quality = job
    b = io.BytesIO()
    Image.open(path).convert("RGB").save(b, "WEBP", quality=quality, method=5)
    return b.getvalue()


def pack(src, dest, quality, workers):
    m = json.loads((src / "manifest.js").read_text().split("=", 1)[1].strip().rstrip(";"))
    jobs = []
    for z in range(m["levels"] + 1):
        for p in (src / str(z)).glob("*.jpg"):
            x, y = map(int, p.stem.split("_"))
            jobs.append((tile_id(z, x, y), p))
    jobs.sort()
    entries, seen, at, body = [], {}, 0, dest.with_suffix(".body")
    with ProcessPoolExecutor(workers) as pool, open(body, "wb") as f:
        for (i, _), data in zip(jobs, pool.map(small, [(p, quality) for _, p in jobs], chunksize=64)):
            if data not in seen:                   # (two tiles alike are kept once)
                seen[data] = at; f.write(data); at += len(data)
            entries.append((i, 1, len(data), seen[data]))
    root, leaves = directory(entries), b""
    if len(root) > ROOT:
        tops = []
        for k in range(0, len(entries), LEAF):
            leaf = directory(entries[k:k + LEAF]); tops.append((entries[k][0], 0, len(leaf), len(leaves))); leaves += leaf
        root = directory(tops)
        assert len(root) <= ROOT, "the first directory is too long: raise LEAF"
    meta = gzip.compress(json.dumps({"name": "Relief", "relief": m}).encode(), mtime=0)
    a = 127 + len(root); b = a + len(meta); c = b + len(leaves)
    head = b"PMTiles" + struct.pack("<B11Q6B4iB2i", 3, 127, len(root), a, len(meta), b, len(leaves), c, at, len(entries), len(entries), len(seen),
                                    1, 2, 1, 4, 0, m["levels"], -1800000000, -850511287, 1800000000, 850511287, 0, 0, 0)
    assert len(head) == 127
    new = dest.with_suffix(".new")
    with open(new, "wb") as f, open(body, "rb") as g:
        f.write(head + root + meta + leaves)
        while part := g.read(1 << 24):
            f.write(part)
    body.unlink(); new.replace(dest)               # (whole before it takes the old one's place)
    (dest.parent / "relief.json").write_text(json.dumps({k: m[k] for k in ("width", "height", "tile", "levels", "px", "tilt", "sea", "grid", "updated")}))
    return len(entries), len(seen)


def listed(path):
    """The tiles a packed map has, by level, as "x_y": a page asks for no tile of open sea."""
    def numbers(b):
        out, v, s = [], 0, 0
        for c in b:
            v |= (c & 127) << s; s += 7
            if c < 128:
                out.append(v); v = s = 0
        return out
    with open(path, "rb") as f:
        head = struct.unpack("<11Q", f.read(127)[8:96])
        def ids(at, length):
            f.seek(at); q = numbers(gzip.decompress(f.read(length))); n = q[0]; i = 0
            for k in range(n):
                i += q[1 + k]; run, size, where = q[1 + n + k], q[1 + 2 * n + k], q[1 + 3 * n + k] - 1
                if run:
                    yield from range(i, i + run)
                else:                                    # (a leaf's place: never follows on in what pack() writes but by the format's rule)
                    leaves.append([where, size])
        leaves = []; have = set(ids(head[0], head[1]))
        for k, (where, size) in enumerate(leaves):
            if where < 0:
                leaves[k][0] = leaves[k - 1][0] + leaves[k - 1][1]
        for where, size in list(leaves):
            have |= set(ids(head[4] + where, size))
        top = json.loads(gzip.decompress((f.seek(head[2]), f.read(head[3]))[1]))["relief"]
    out = {}
    for z in range(top["levels"] + 1):
        f_ = 2 ** (top["levels"] - z) * top["tile"]
        out[str(z)] = [f"{x}_{y}" for y in range(-(-top["height"] // f_)) for x in range(-(-top["width"] // f_)) if tile_id(z, x, y) in have]
    return out


PIECE = 1024


def city(job):
    """One close-up cut into pieces, those with anything to show: a picture this large in one WebP passes a limit in the
    format's first part, and the encoder then lowers the quality without a word."""
    src, folder, quality = job
    im = Image.open(src).convert("RGBA"); folder.mkdir(parents=True, exist_ok=True); size, there = 0, []
    for y in range(0, im.height, PIECE):
        for x in range(0, im.width, PIECE):
            part = im.crop((x, y, min(x + PIECE, im.width), min(y + PIECE, im.height)))
            if not part.getchannel("A").getbbox():
                continue
            to = folder / f"{x // PIECE}_{y // PIECE}.webp"
            part.save(to, "WEBP", quality=quality, method=5, alpha_quality=95); size += to.stat().st_size
            there.append([x // PIECE, y // PIECE])
    return size, there, im.size


def cities(src, dest, quality):
    """The close-ups, those with the deeper sea first (the ones the viewer shows), and where they lie."""
    shutil.rmtree(dest / "cities", ignore_errors=True)
    there = json.loads((src / "cities.js").read_text().split("=", 1)[1].strip().rstrip(";"))
    jobs = []
    for c in there:
        deep = src / "deep" / c["file"]
        jobs.append((deep if deep.exists() else src / c["file"], dest / "cities" / c["name"], quality))
    with ProcessPoolExecutor(4) as pool:
        done = list(pool.map(city, jobs))
    for c, (_, pieces, size) in zip(there, done):
        c.pop("file"); c.update(folder=f"cities/{c['name']}", piece=PIECE, pixels=size, pieces=pieces)
    (dest / "cities.json").write_text(json.dumps(there))
    return sum(j[0].stat().st_size for j in jobs), sum(d[0] for d in done)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("map", type=Path); ap.add_argument("out", type=Path)
    ap.add_argument("--quality", type=int, default=82); ap.add_argument("--cities", action="store_true")
    a = ap.parse_args(); src, dest = a.map.resolve(), a.out.resolve()
    if dest == src or src in dest.parents:
        sys.exit("OUT must be a folder of its own, not in the viewer's")
    dest.mkdir(parents=True, exist_ok=True)
    if not a.cities:
        t = time.time(); n, own = pack(src / "sharp", dest / "relief.pmtiles", a.quality, max(2, os.cpu_count() // 3))
        print(n, "tiles,", own, "of them different,", round((dest / "relief.pmtiles").stat().st_size / 1e6, 1), "MB in", round(time.time() - t), "s", flush=True)
    t = time.time(); was, now = cities(src, dest, a.quality + 10)          # (looked at closest, and small)
    print("close-ups", round(was / 1e6, 1), "->", round(now / 1e6, 1), "MB in", round(time.time() - t), "s")
