"""Writes pictures as BLP2 files, the game's own texture format: DXT1 (four bits a pixel, no alpha), or uncompressed.
Our own encoder in numpy, as Pillow's fits each block to its corners' colours only (about 31 dB on the relief, against
about 33 here). Imported by build.py; the format is as wowdev.wiki documents it, and the header is byte for byte
what the game's own DXT1 files have (`python scripts/blp.py <file.blp>...` prints a file's header and checks its blocks).

A BLP2 is a 1172 byte header (type, encoding, alpha depth, alpha kind, whether it has mipmaps, size, sixteen offsets,
sixteen sizes, a palette DXT leaves empty), then each mipmap, largest first, down to 1 x 1. A DXT mipmap holds whole
4 x 4 blocks, so the ones under 4 pixels still take 8 bytes."""
import struct
import sys
from pathlib import Path

import numpy as np

HEADER = 1172
DXT, RAW = 2, 3


def expand(c):
    """565 colours as the graphics card widens them: 0 to 255, (..., 3)."""
    r, g, b = c >> 11 & 31, c >> 5 & 63, c & 31
    return np.stack([r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2], -1).astype(np.float32)


def pack(rgb):
    q = np.clip(np.rint(rgb * np.float32([31, 63, 31]) / 255), 0, [31, 63, 31]).astype(np.int32)
    return q[..., 0] << 11 | q[..., 1] << 5 | q[..., 2]


def nearest_mix():
    """For each value 0 to 255 of a channel, the pair of 5 (or 6) bit ends whose 2:1 mix is nearest: what a block of one
    colour is best stored as, since 565 alone is up to four steps off (the open sea showed it)."""
    tables = []
    for bits in (5, 6, 5):
        v = np.arange(1 << bits)
        wide = (v << (8 - bits) | v >> (2 * bits - 8)).astype(np.float32)
        mix = (2 * wide[:, None] + wide[None, :]) / 3
        spread = np.abs(wide[:, None] - wide[None, :]) * 0.03     # near ends: cards differ in how they round a mix
        tables.append(np.array([np.argmin(np.abs(mix - x) + spread) for x in range(256)]))
    return tables


MIX = nearest_mix()


def palette(c0, c1):
    a, b = expand(c0), expand(c1)
    return np.stack([a, b, (2 * a + b) / 3, (a + 2 * b) / 3], 1)


def choose(blocks, c0, c1):
    """Each pixel's nearest of the block's four colours, and the block's error."""
    d = ((blocks[:, :, None] - palette(c0, c1)[:, None]) ** 2).sum(-1)
    pick = d.argmin(-1)
    return pick, np.take_along_axis(d, pick[..., None], -1)[..., 0].sum(-1)


def steady(blocks, c0, c1):
    """Better ends for smooth dark blocks, such as deep sea and its slow gradients. Their colours lie closer together
    than 565's steps, so rounding each block's ends on their own left whole blocks up to three shades off, which showed
    as squares. Each channel of each end is moved a step either way and kept where that is better, a block's mean
    colour counting for as much as all its pixels do."""
    def cost(a, b):
        pick, error = choose(blocks, a, b)
        mean = np.take_along_axis(palette(a, b), pick[..., None], 1).mean(1) - blocks.mean(1)
        return error + 16 * (mean * mean).sum(-1)
    best = cost(c0, c1)
    # the pair whose mix is the block's mean colour is often the better start
    q = np.rint(blocks.mean(1)).astype(int)
    ends = [divmod(MIX[i][q[:, i]], 1 << (5, 6, 5)[i]) for i in range(3)]
    n0, n1 = (ends[0][k] << 11 | ends[1][k] << 5 | ends[2][k] for k in (0, 1))
    n = cost(n0, n1)
    c0, c1, best = np.where(n < best, n0, c0), np.where(n < best, n1, c1), np.minimum(n, best)
    for _ in range(2):
        for end in (0, 1):
            for shift, most in ((11, 31), (5, 63), (0, 31)):
                for step in (-1, 1):
                    tried = [c0, c1]
                    v = (tried[end] >> shift & most) + step
                    tried[end] = tried[end] + np.where((v >= 0) & (v <= most), step, 0) * (1 << shift)
                    n = cost(*tried)
                    c0, c1, best = np.where(n < best, tried[0], c0), np.where(n < best, tried[1], c1), np.minimum(n, best)
    return c0, c1


def dxt1(image):
    """An H x W x 3 picture (each side a power of two) as DXT1 blocks."""
    h, w = image.shape[:2]
    if h < 4 or w < 4:
        image = np.tile(image, (-(-4 // h), -(-4 // w), 1))[:max(h, 4), :max(w, 4)]
        h, w = image.shape[:2]
    blocks = image.reshape(h // 4, 4, w // 4, 4, 3).swapaxes(1, 2).reshape(-1, 16, 3).astype(np.float32)
    mean = blocks.mean(1, keepdims=True)
    off = blocks - mean
    # the line through the block's colours that they lie closest to, by power iteration on their covariance
    cov = np.einsum("nki,nkj->nij", off, off)
    axis = np.float32([0.5, 0.7, 0.5]) + cov[np.arange(len(cov)), cov.diagonal(0, 1, 2).argmax(1)]
    for _ in range(6):
        axis = np.einsum("nij,nj->ni", cov, axis)
        axis /= np.linalg.norm(axis, axis=1, keepdims=True) + 1e-6
    t = np.einsum("nki,ni->nk", off, axis)
    lo, hi = t.min(1, keepdims=True), t.max(1, keepdims=True)
    inset = (hi - lo) / 24
    c0 = pack(np.clip(mean[:, 0] + axis * (hi - inset), 0, 255))
    c1 = pack(np.clip(mean[:, 0] + axis * (lo + inset), 0, 255))
    pick, error = choose(blocks, c0, c1)
    # the ends moved to the best place for the pixels that chose them, twice, kept where that is better
    share = np.float32([1, 0, 2 / 3, 1 / 3])
    for _ in range(2):
        a = share[pick]
        b = 1 - a
        aa, bb, ab = (a * a).sum(1), (b * b).sum(1), (a * b).sum(1)
        det = aa * bb - ab * ab
        ok = det > 1e-3
        safe = np.where(ok, det, 1)[:, None]
        ax, bx = np.einsum("nk,nki->ni", a, blocks), np.einsum("nk,nki->ni", b, blocks)
        n0 = pack(np.clip((ax * bb[:, None] - bx * ab[:, None]) / safe, 0, 255))
        n1 = pack(np.clip((bx * aa[:, None] - ax * ab[:, None]) / safe, 0, 255))
        npick, nerror = choose(blocks, n0, n1)
        better = ok & (nerror < error)
        c0, c1 = np.where(better, n0, c0), np.where(better, n1, c1)
        pick, error = np.where(better[:, None], npick, pick), np.where(better, nerror, error)
    spread = (blocks.max(1) - blocks.min(1)).max(1)
    dark = (spread > 0) & (spread <= 16) & (mean[:, 0].max(1) < 90)
    if dark.any():
        c0[dark], c1[dark] = steady(blocks[dark], c0[dark], c1[dark])
        pick[dark] = choose(blocks[dark], c0[dark], c1[dark])[0]
    # blocks of one colour, such as open sea
    flat = spread == 0
    if flat.any():
        q = np.rint(mean[flat, 0]).astype(int)
        ends = [divmod(MIX[i][q[:, i]], 1 << (5, 6, 5)[i]) for i in range(3)]
        c0[flat] = ends[0][0] << 11 | ends[1][0] << 5 | ends[2][0]
        c1[flat] = ends[0][1] << 11 | ends[1][1] << 5 | ends[2][1]
        pick[flat] = 2
    # colour0 must be the larger, or the card reads the block as three colours and black
    swap = c0 < c1
    c0, c1 = np.where(swap, c1, c0), np.where(swap, c0, c1)
    pick = np.where(swap[:, None], np.array([1, 0, 3, 2])[pick], pick)
    pick = np.where((c0 == c1)[:, None], 0, pick)
    bits = (pick.astype(np.uint64) << (2 * np.arange(16, dtype=np.uint64))).sum(1).astype(np.uint32)
    out = np.zeros(len(blocks), dtype=[("c0", "<u2"), ("c1", "<u2"), ("bits", "<u4")])
    out["c0"], out["c1"], out["bits"] = c0, c1, bits
    return out.tobytes()


def dxt5(image):
    """An H x W x 4 picture as DXT5 blocks: DXT1's colours, and a cover of eight steps between each block's ends."""
    h, w = image.shape[:2]
    a = image[..., 3].reshape(h // 4, 4, w // 4, 4).swapaxes(1, 2).reshape(-1, 16).astype(np.float32)
    hi, lo = np.rint(a.max(1)).astype(np.uint8), np.rint(a.min(1)).astype(np.uint8)
    step = np.where(hi > lo, (hi - a.T) / np.maximum(hi.astype(np.float32) - lo, 1) * 7, 0).T
    step = np.clip(np.rint(step), 0, 7).astype(np.uint64)               # 0 at the higher end, 7 at the lower
    code = np.where(step == 0, 0, np.where(step == 7, 1, step + 1)).astype(np.uint64)
    bits = (code << (3 * np.arange(16, dtype=np.uint64))).sum(1).astype(np.uint64)
    out = np.zeros((len(a), 16), np.uint8)
    out[:, 0], out[:, 1] = hi, lo
    for i in range(6):
        out[:, 2 + i] = (bits >> np.uint64(8 * i) & np.uint64(255)).astype(np.uint8)
    out[:, 8:] = np.frombuffer(dxt1(image[..., :3]), np.uint8).reshape(-1, 8)
    return out.tobytes()


def encode_cover(image):
    """An H x W x 4 picture of bytes as a BLP2 file: DXT5, without mipmaps."""
    h, w = image.shape[:2]
    assert w & (w - 1) == 0 and h & (h - 1) == 0, "a texture's sides must be powers of two"
    data = dxt5(image)
    head = b"BLP2" + struct.pack("<I4B2I16I16I", 1, DXT, 8, 7, 0, w, h, HEADER, *[0] * 15, len(data), *[0] * 15)
    return head + bytes(HEADER - len(head)) + data


def halve(image):
    """The picture at half size, each pixel the mean of four (of two once a side is down to 1)."""
    h, w = image.shape[:2]
    f = image.astype(np.float32)
    if h > 1:
        f = (f[0::2] + f[1::2]) / 2
    if w > 1:
        f = (f[:, 0::2] + f[:, 1::2]) / 2
    return f


def encode(image, mips=True, raw=False):
    """An H x W x 3 picture of bytes as a BLP2 file: DXT1, or with raw uncompressed (BGRA)."""
    h, w = image.shape[:2]
    assert w & (w - 1) == 0 and h & (h - 1) == 0, "a texture's sides must be powers of two"
    levels = []
    while True:
        if raw:
            b = np.full(image.shape[:2] + (4,), 255, np.uint8)
            b[..., :3] = np.rint(image).astype(np.uint8)[..., ::-1]
            levels.append(b.tobytes())
        else:
            levels.append(dxt1(image))
        if not mips or image.shape[:2] == (1, 1):
            break
        image = halve(image)
    offsets, sizes, at = [0] * 16, [0] * 16, HEADER
    for i, level in enumerate(levels):
        offsets[i], sizes[i] = at, len(level)
        at += len(level)
    head = b"BLP2" + struct.pack("<I4B2I16I16I", 1, RAW if raw else DXT, 8 if raw else 0, 8 if raw else 0,
                                 int(mips), w, h, *offsets, *sizes)
    return head + bytes(HEADER - len(head)) + b"".join(levels)


def check(data):
    """A BLP2's header as text, after checking every mipmap is the size it should be, in its place, and that no DXT1
    block uses the see-through colour. Raises AssertionError if one is wrong."""
    assert data[:4] == b"BLP2"
    version, kind, depth, alpha, mips, w, h = struct.unpack_from("<I4B2I", data, 4)
    offsets, sizes = struct.unpack_from("<16I", data, 20), struct.unpack_from("<16I", data, 84)
    count = sum(1 for s in sizes if s)
    at = offsets[0]
    for i in range(count):
        mw, mh = max(1, w >> i), max(1, h >> i)
        if kind == DXT and depth == 0:
            assert sizes[i] == ((mw + 3) // 4) * ((mh + 3) // 4) * 8, f"mipmap {i} is {sizes[i]} bytes"
            b = np.frombuffer(data, [("c0", "<u2"), ("c1", "<u2"), ("bits", "<u4")], sizes[i] // 8, offsets[i])
            three = b["c0"] <= b["c1"]
            uses = (b["bits"] & b["bits"] >> 1 & 0x55555555) != 0
            assert not (three & uses).any(), f"mipmap {i} has see-through pixels"
        assert offsets[i] == at, f"mipmap {i} is out of place"
        at += sizes[i]
    assert at == len(data), "the file is longer or shorter than its mipmaps"
    if mips and count > 1:
        assert count == max(w, h).bit_length(), "mipmaps stop before 1 x 1"
    return (f"version {version}, encoding {kind}, alpha depth {depth}, alpha kind {alpha}, mipmaps {mips} ({count}), "
            f"{w} x {h}, first at {offsets[0]}")


if __name__ == "__main__":
    for name in sys.argv[1:]:
        print(name, check(Path(name).read_bytes()))
