"""The parchment the fog of war is drawn as (packages/map/src/fog.ts, the parchment look): an old map of the land under it,
on the leaning page, burned away where the journey has been.

    python parchment.py HEIGHTS_PNG RELIEF_JSON FOLDER

parchment.webp: the paper, aged (mottled, foxed, stained), with the land's relief washed on it in sepia, lit from the
north-west as the map is, and the sea in a pale cool wash. Soft things only: the shader draws the ink lines itself, from
ink.webp, so they stay sharp at every zoom.
ink.webp, lossless: R and G the land's height (smoothed, 16 bits, -500 to 1500 yards), B the distance to the coast
(128 at it, more out to sea, less inland, 4 a sample), A how steep the land is."""
import json, sys
from pathlib import Path
import numpy as np
from PIL import Image
from lights import heights
import look

LOW, HIGH = -500., 1500.


def noise(shape, scale, seed, octaves=4):
    """Soft unevenness in 0..1: random values blurred at falling sizes."""
    rng = np.random.RandomState(seed); out = np.zeros(shape, np.float32); a = 1.; tot = 0.
    for k in range(octaves):
        out += look.blur(rng.rand(*shape).astype(np.float32), scale / 2 ** k) * a; tot += a; a *= .5
    out /= tot
    return np.clip((out - out.mean()) / (out.std() + 1e-6) * .17 + .5, 0, 1)


def shifted(a, dy, dx, fill):
    out = np.full_like(a, fill); h, w = a.shape
    out[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = a[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
    return out


def distance(inside, steps):
    """Roughly how many samples each spot lies from the nearest spot of inside, up to steps (chamfer, 8 ways)."""
    d = np.where(inside, 0., float(steps)).astype(np.float32)
    for _ in range(steps):
        for dy, dx, c in ((0, 1, 1), (0, -1, 1), (1, 0, 1), (-1, 0, 1), (1, 1, 1.414), (1, -1, 1.414), (-1, 1, 1.414), (-1, -1, 1.414)):
            d = np.minimum(d, shifted(d, dy, dx, steps) + c)
    return d


if __name__ == "__main__":
    w = json.loads(Path(sys.argv[2]).read_text()); lean = w["lean"]; up = heights(sys.argv[1], lean); h, wide = up.shape
    STEPS = lean["steps"]
    # laid onto the leaning page from the north, as fog.py lays its own
    tall = int(h * lean["cos"]) + 1; zed = np.zeros((tall, wide), np.float32); there = np.zeros((tall, wide), bool); cols = np.arange(wide)
    for r in range((h - 1) * 4):
        j, f = divmod(r, 4); f /= 4; zz = up[j] * (1 - f) + up[j + 1] * f
        vv = np.clip((j + f - zz * lean["rise"] * STEPS) * lean["cos"], 0, tall - 1.001).astype(int)
        zed[vv, cols] = zz; there[vv, cols] = True
    for r in range(1, tall):
        zed[r] = np.where(there[r], zed[r], zed[r - 1])
    # the sea: low ground opened up, so land just under the sea's level in a dip (the Blasted Lands' coast) is not a
    # scatter of little seas, each with its coast drawn
    low = zed <= 0
    sea = distance(distance(~low, 6) > 3, 6) <= 3
    z = np.maximum(zed, 0)
    zs = look.blur(z, 2.6)      # (soft: on the leaning page a cliff's face is a step, and the wash showed it as blocks)
    # the relief lit from the north-west, as the map's is
    gy, gx = np.gradient(zs); yards = (1600 / 3) / STEPS
    nx, ny = -gx / yards * 1.8, -gy / yards * 1.8 / lean["cos"]
    lit = (nx * -.6 + ny * -.6 + 1) / np.sqrt(nx * nx + ny * ny + 1)
    shade = look.blur(np.clip((lit - .82) * 1.5, -1, 1), 1.5); shade[sea] = 0
    steep = np.clip(np.hypot(nx, ny) / 1.8, 0, 1)
    # the paper: warm, mottled at three sizes, darker towards foxed spots and a few broad stains
    paper = np.array([.87, .79, .62], np.float32)
    m1, m2, m3 = noise((tall, wide), 90, 1, 3), noise((tall, wide), 18, 2, 3), noise((tall, wide), 4, 3, 2)
    tone = 1 + (m1 - .5) * .16 + (m2 - .5) * .10 + (m3 - .5) * .06
    rng = np.random.RandomState(9); fox = np.zeros((tall, wide), np.float32)
    for _ in range(900):
        y, x, r = rng.randint(tall), rng.randint(wide), rng.uniform(1.5, 6)
        y0, y1, x0, x1 = max(0, int(y - 3 * r)), min(tall, int(y + 3 * r)), max(0, int(x - 3 * r)), min(wide, int(x + 3 * r))
        yy, xx = np.mgrid[y0:y1, x0:x1]; fox[y0:y1, x0:x1] += np.exp(-((yy - y) ** 2 + (xx - x) ** 2) / (2 * r * r)) * rng.uniform(.2, .6)
    stain = np.clip(look.blur((noise((tall, wide), 160, 5, 2) > .72).astype(np.float32), 25) * 1.4, 0, 1)
    col = paper[:, None, None] * tone * (1 - .10 * np.clip(fox, 0, 1)) * (1 - .10 * stain)
    col = col - np.array([.0, .03, .07])[:, None, None] * np.clip(fox, 0, 1) * .5
    # the relief in a sepia wash: shadowed slopes darker, lit ones a touch lighter; the sea in a pale cool wash, deeper
    # off the coast
    sepia = np.array([.42, .29, .17], np.float32)[:, None, None]
    dark = np.clip(-shade, 0, 1) * .24 + steep * .05
    col = col * (1 - dark) + sepia * dark * .45 + col * np.clip(shade, 0, 1) * .08
    coast = distance(~sea, 32); inland = distance(sea, 32)
    seaWash = np.array([.80, .80, .70], np.float32)[:, None, None]
    deep = np.clip(coast / 32, 0, 1)
    wash = sea * (.30 + .22 * deep)
    col = col * (1 - wash) + seaWash * col * wash * 1.02
    col = np.clip(col, 0, 1).transpose(1, 2, 0)
    folder = Path(sys.argv[3]); folder.mkdir(parents=True, exist_ok=True)
    Image.fromarray((col * 255 + .5).astype(np.uint8)).save(folder / "parchment.webp", quality=88, method=6)
    # what the ink is drawn from
    hz = np.clip((look.blur(zed, .9) - LOW) / (HIGH - LOW), 0, 1) * 65535
    hz = hz.astype(np.uint32); signed = look.blur(np.where(sea, coast, -inland), 1.4)      # (smoothed: the steps of the distance showed as speckled coasts)
    ink = np.stack([hz >> 8, hz & 255, np.clip(128 + signed * 4, 0, 255), steep * 255], -1).astype(np.uint8)
    Image.fromarray(ink).save(folder / "ink.webp", lossless=True, exact=True, method=6)
    print("parchment:", (wide, tall), round((folder / "parchment.webp").stat().st_size / 1e6, 1), "MB; ink",
          round((folder / "ink.webp").stat().st_size / 1e6, 1), "MB")
