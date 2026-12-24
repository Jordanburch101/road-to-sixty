"""The website's sea (apps/web/scripts/relief/seaflow.js), as pictures: an addon has no shaders, so what that works out for
each pixel of each frame is worked out here once, for one square that repeats and a time that goes round.

The square holds three of the four sizes of wave the site draws at a time, 256 yards, 512 and 1024 at the size it is named
by, each going its own pace (big seas take their time); the addon draws it at two sizes, one passing into the other as the
view zooms, which gives the fourth. North to south the picture is squashed, and the addon lays the square down so."""
import math

import numpy as np

TAU = 2 * math.pi
FRAMES, SIDE, LOOP = 64, 1024, 8        # pictures, pixels, and the seconds the smallest waves take to come round
TURN = -0.45                            # the way they go, from the site's plain north-west wind: more from the west
SEA = np.float32([17, 43, 60]) / 255


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def random(seed):
    while True:
        seed = seed * 16807 % 2147483647
        yield seed / 2147483647


def lace(n=256, seed=11):
    """Foam: the walls between bubbles of three sizes, and a soft cloud."""
    r = random(seed)
    y, x = np.mgrid[0:n, 0:n] / n
    walls, cloud = np.zeros((n, n)), np.zeros((n, n))
    for m, much in ((7, 0.52), (15, 0.34), (31, 0.14)):
        at = np.array([next(r) for _ in range(m * m * 2)]).reshape(m, m, 2)
        X, Y = x * m, y * m
        near, second = np.full((n, n), 9.0), np.full((n, n), 9.0)
        for j in (-1, 0, 1):
            for i in (-1, 0, 1):
                cx, cy = np.floor(X).astype(int) + i, np.floor(Y).astype(int) + j
                q = at[cy % m, cx % m]
                far = np.hypot(cx + q[..., 0] - X, cy + q[..., 1] - Y)
                near, second = np.minimum(near, far), np.where(far < near, near, np.minimum(second, far))
        walls += much * np.maximum(0, 1 - (second - near) * 1.7) ** 1.3
    for m, much in ((4, 0.55), (8, 0.3), (16, 0.15)):
        at = np.array([next(r) for _ in range(m * m)]).reshape(m, m)
        X, Y = x * m, y * m
        i, j = X.astype(int), Y.astype(int)
        u, v = X - i, Y - j
        u, v = u * u * (3 - 2 * u), v * v * (3 - 2 * v)
        cloud += much * ((at[j, i] * (1 - u) + at[j, (i + 1) % m] * u) * (1 - v) + (at[(j + 1) % m, i] * (1 - u) + at[(j + 1) % m, (i + 1) % m] * u) * v)
    return np.clip(walls * 290 / 255, 0, 1).astype(np.float32), np.clip((cloud - 0.5) * 380 / 255 + 0.5, 0, 1).astype(np.float32)


def trains(seed, turn, loop, waves=60):
    """The site's sixty wave trains before the wind, each made to come round a whole number of times in the loop."""
    r, out = random(seed), []
    for i in range(waves):
        far = 5 + 21 * ((i + next(r)) / waves) ** 1.25
        way = 0.75 + (next(r) + next(r) + next(r) - 1.5) * 1.25
        x, y = round(math.cos(way + turn) * far) or 1, round(math.sin(way + turn) * far)
        long = math.hypot(x, y)
        out.append([x, y, (12 / long) ** 1.15 * (0.45 + 0.55 * math.cos(way - 0.75) ** 2), next(r) * TAU, max(1, round(0.62 * math.sqrt(long) * loop / TAU))])
    whole = math.sqrt(sum(k[2] ** 2 / 2 for k in out))
    return [(x, y, a / whole, at, turns) for x, y, a, at, turns in out]


def square(waves, t, n):
    """One size of wave over its square of n pixels: slopes, height and how pinched the crests are."""
    y, x = (np.mgrid[0:n, 0:n].astype(np.float32) + 0.5) / n * TAU
    pull = np.zeros((2, n, n), np.float32)
    for kx, ky, a, at, turns in waves:              # drawn together towards the crests, as water is
        s, long = a * np.sin(kx * x + ky * y + np.float32(at - turns * TAU * t)), math.hypot(kx, ky)
        pull += np.stack([kx / long * s, ky / long * s])
    x, y = x + pull[0] * 0.085, y + pull[1] * 0.085
    out = np.zeros((4, n, n), np.float32)
    for kx, ky, a, at, turns in waves:
        q, long = kx * x + ky * y + np.float32(at - turns * TAU * t), math.hypot(kx, ky)
        s, c = a * long / 12 * np.sin(q), a * np.cos(q)
        out += np.stack([-kx / long * s, -ky / long * s, c, (long / 12) ** 2 * c])
    return np.clip(out, -3, 3)


# Each: its waves, and how often its own square goes into the whole one. The last is the ripples that sparkle.
SIZES = [(trains(7, TURN, LOOP), 4), (trains(23, TURN + 0.16, LOOP * 0.55), 2), (trains(41, TURN - 0.14, LOOP * 0.31), 1), (trains(5, TURN + 0.05, LOOP * 1.5), 8)]
FOAM = np.tile(lace()[0][::2, ::2], (8, 8))


def frame(n):
    """Picture n of the sea: what to blend over the map's water, colour and cover."""
    small, middle, large, ripples = [np.tile(square(waves, n / FRAMES, SIDE // often), (1, often, often)) for waves, often in SIZES]
    across, down, high = [(small[i] + middle[i] + large[i]) * 0.75 for i in range(3)]
    sun = math.cos(0.64 + TURN * 0.8), math.sin(0.64 + TURN * 0.8)
    lit = across * sun[0] + down * sun[1]
    up = np.maximum(lit, 0)
    # (thresholds set so that as many of the sea's pixels are as bright as on the site)
    spark = smooth(2.6, 3.75, ripples[0] * sun[0] + ripples[1] * sun[1] + lit) * smooth(0.3, 1.3, lit)
    cap = smooth(2.45, 3.6, (middle[2] + large[2]) * 0.7 + 0.25 * middle[3]) * FOAM
    add = sum(np.float32(c) * v[..., None] for c, v in (((0.50, 0.68, 0.80), up * up * 0.034), ((0.10, 0.34, 0.32), smooth(0.4, 2.4, high) * 0.10),
                                                        ((1, 0.95, 0.84), spark * 0.55), ((0.85, 0.92, 0.95), cap * 0.32)))
    dark = np.clip(np.maximum(-lit, 0) * 0.085 + add.max(-1) * 0.7, 0, 1)
    want = add + SEA * (1 - dark[..., None])            # as it comes out over open sea, in an ordinary blend
    a = np.clip(np.maximum(dark, add.max(-1) * 1.05), 1 / 255, 1)
    return np.rint(np.dstack([np.clip((want - SEA * (1 - a[..., None])) / a[..., None], 0, 1), a]) * 255).astype(np.uint8)


# Surf: fronts that run in to the shore, each a bright lip with lace torn open behind it. PHASES pictures of one front's
# way in, side by side in one texture for a small square of shore, so that only its corners change as it runs.

PHASES, CELL, RIM = 8, 128, 4
LACE, CLOUD = lace()


def foam(yards_x, yards_y, sd, land, held, spacing):
    """Light to add, for PHASES moments: sd yards from the shore, land and held (how shut in the water is) 0 to 1."""
    def at(sheet, k, by=(0, 0)):
        u, v = ((yards_x / (spacing * 5) * k + by[0]) % 1) * 256, ((yards_y / (spacing * 5) * k + by[1]) % 1) * 256
        i, j = u.astype(int) % 256, v.astype(int) % 256
        fu, fv = u - np.floor(u), v - np.floor(v)
        return (sheet[j, i] * (1 - fu) + sheet[j, (i + 1) % 256] * fu) * (1 - fv) + (sheet[(j + 1) % 256, i] * (1 - fu) + sheet[(j + 1) % 256, (i + 1) % 256] * fu) * fv
    coast = smooth(0.44, 0.66, land) * (1 - 0.7 * smooth(0.85, 1, land)) * (1 - 0.65 * held)
    torn_by = (at(LACE, 1) + at(LACE, 2.7, (0.4, 0.4))) / 2 + (at(CLOUD, 1) + at(CLOUD, 2.7, (0.4, 0.4))) / 2 * 0.35
    broad = at(CLOUD, 0.23, (0.3, 0.7))
    here, reach = smooth(0.40, 0.66, at(CLOUD, 0.31)) * coast, smooth(2.6, 0.3, sd / spacing)
    out = []
    for n in range(PHASES):
        run = n / PHASES
        f = (sd / spacing + run + (broad - 0.5) * 1.5) % 1
        body = smooth(0, 0.22, f) * (1 - f) ** 1.4 * here * reach
        lip = smooth(0, 0.13, f) * smooth(0.34, 0.13, f) * here * reach
        torn = smooth(0, 1, (torn_by - 0.98 + body * 0.72) / (0.54 + body * 0.06)) * smooth(0.02, 0.55, body)
        wash = smooth(0, 1, 1 - sd / ((spacing * 0.34 * coast + 0.01) * (1 + 0.35 * np.sin(run * TAU + broad * 14)))) * coast
        torn = np.maximum(torn, smooth(0, 1, (torn_by - 0.9 + wash * 0.8) / (0.5 + wash * 0.05)) * wash)
        torn = np.maximum(torn, wash * wash * 0.30)
        out.append(np.clip(torn * 0.75 + lip * (0.12 + 0.42 * at(LACE, 1)), 0, 1) * smooth(120, 60, sd) * 0.66)
    return np.stack(out)
