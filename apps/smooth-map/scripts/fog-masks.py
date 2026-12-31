"""The fog of war's burn (Fog.lua, #373): SmoothMap/Fog/hole<k>.blp, scorch<k>.blp and ember<k>.blp, the steps of the
paper burning away, as the website's does it (packages/map's fog.ts, MASK_F's burn and parchment()). Ours, of noise:
nothing from the game.

  python scripts/fog-masks.py [preview.png]

On the website each spot of land just found has its own moment, by a broad noise fixed to the land, and goes when a
threshold rising over REVEAL seconds passes it: the paper breaks open in many places at once, the holes grow and run
together. Its edge is charred into the paper (toasted, brown, nearly black right at it), with a flickering line of embers
along it. An addon has no shaders, so the threshold's steps are baked: STEPS masks of each kind, of one square of noise
that repeats (TILE picture units, laid on a grid fixed to the land, so pieces side by side share it), and Fog.lua shows
two steps at once, the next fading in.

  hole     the paper left at that step: white where it is
  scorch   how charred the paper is there (a dark copy of the piece is laid over it)
  ember    the embers along the edge and their glow (a copy of the piece added to itself, in the colour of embers)

The widths are the website's in its pixels, taken as SCALE of ours (it measures them on the screen, ours lie on the land)."""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "smooth-map-assets" / "scripts"))
import blp                                      # noqa: E402

SIDE = 256                      # pixels of a mask: a square of TILE picture units
TILE = 1024                     # picture units the noise repeats over (two game tiles; Fog.lua has the same)
STEPS = 64                      # steps of the threshold (Fog.lua has the same)
REVEAL = 4.6                    # the website's seconds for its threshold to rise by 1.45
SCALE = 1.                      # our pixels to its (ours are its at 128 screen pixels a game tile)
OUT = HERE.parent / "SmoothMap" / "Fog"


def band(rng, lo, hi):
    """Noise that repeats over the square, of wavelengths between SIDE/hi and SIDE/lo, of spread 1."""
    f = np.fft.fft2(rng.standard_normal((SIDE, SIDE)))
    k = np.fft.fftfreq(SIDE) * SIDE
    r = np.hypot(*np.meshgrid(k, k))
    f *= np.exp(-0.5 * ((np.log(np.maximum(r, .5)) - math.log(math.sqrt(lo * hi))) / (math.log(hi / lo) / 2)) ** 2)
    f[0, 0] = 0
    n = np.real(np.fft.ifft2(f))
    return n / n.std()


def field():
    """Each spot's moment: the website's broad and fine noise (its drift picture at 1.8 game tiles and a quarter of that,
    2 to 4 waves across), spread as its is; the finer wander of its paper's edge (its noise at 9 and 40 a game tile),
    which tears the edge and leaves specks; and a noise that makes the embers patchy along it, as its flicker does."""
    rng = np.random.RandomState(373)
    n = .75 * band(rng, 1.6, 3.2) + .25 * band(rng, 7, 14)
    n = .5 + .13 * n / n.std()
    tear = 3.5 * band(rng, 8, 14) + 1.2 * band(rng, 20, 40)      # (in pixels)
    patch = np.clip(.45 + .55 * band(rng, 20, 40), 0, 1)
    return n, tear, patch


def masks(n, tear, patch):
    """For each step: hole, scorch, ember, 0 to 1, and the threshold of the first and last step."""
    # how fast the moment changes, in pixels: the distance to the edge is the moment's distance over that (as the
    # website's px = (e - .5) / fwidth(e)); the tear is added after, so that it is as rough in pixels everywhere
    gy, gx = (np.roll(n, -1, a) - np.roll(n, 1, a) for a in (0, 1))
    slope = np.maximum(np.hypot(gx, gy) / 2, 2e-3)
    lo, hi = n.min() - .22, n.max() + .08
    # how far the edge goes in one step, in pixels: it is softened over that, so that between two steps, the one fading into the
    # other, it seems to move rather than jump (where the moment changes slowly a whole patch would go in one step)
    travel = (hi - lo) / (STEPS - 1) / slope / SCALE
    soft = np.maximum(1, travel)
    out = []
    for k in range(STEPS):
        at = lo + (hi - lo) * k / (STEPS - 1)
        px = ((n - at) / slope + tear) / SCALE   # its pixels into the paper; less than 0 is burned
        paper = np.clip(px / soft + .5, 0, 1)
        if k == 0:
            paper = np.ones_like(paper)
        # (toasted where it is about to go, brown, then nearly black just in from the edge)
        toast = 1 - np.clip((n - at) / .1, 0, 1)
        brown = 1 - np.clip(px / 8.8, 0, 1)
        black = np.exp(-((px - 3.2) / 1.6) ** 2) + (1 - np.clip(px / 3, 0, 1)) * .5
        scorch = paper * np.clip(.12 * toast + .40 * brown + .45 * black, 0, .95)
        # (the embers: a thin bright line right at the edge, patchy along it, where it is about to go, and a faint glow)
        front = np.clip((at - (n - .22)) / .2, 0, 1) * (k > 0)
        side = np.clip(px + 1.5, 0, 1)
        ember = np.clip((np.exp(-(px - 1) ** 2 / 4) * (.35 + .65 * patch) + .10 * np.exp(-px * px / 60)) * side * front, 0, 1)
        if k == STEPS - 1:          # (the last is none of it: the piece is taken away after it)
            paper, scorch, ember = (np.zeros_like(paper),) * 3
        out.append((paper, scorch, ember))
    return out, lo, hi


def save(name, alpha):
    rgba = np.zeros((SIDE, SIDE, 4), np.uint8)
    rgba[..., :3] = 255
    rgba[..., 3] = np.rint(np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    (OUT / f"{name}.blp").write_bytes(blp.encode_cover(rgba))


def main():
    steps, lo, hi = masks(*field())
    OUT.mkdir(exist_ok=True)
    for old in OUT.glob("*.blp"):
        old.unlink()
    for k, three in enumerate(steps, 1):
        for name, alpha in zip(("hole", "scorch", "ember"), three):
            save(f"{name}{k}", alpha)
    print("wrote", OUT, STEPS, "steps; seconds:", round((hi - lo) / 1.45 * REVEAL, 2))


if __name__ == "__main__":
    main()
