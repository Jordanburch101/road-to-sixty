"""The fog of war's burn (Fog.lua, #373): SmoothMap/Fog/hole<k>.blp, paper<k>.blp, going<k>.blp and ember<k>.blp, the steps of the
paper burning away, as the website's does it (packages/map's fog.ts, MASK_F's burn and parchment()). Ours, of noise:
nothing from the game.

  python scripts/fog-masks.py [preview.png]

On the website each spot of land just found has its own moment, by a broad noise fixed to the land, and goes when a
threshold rising over REVEAL seconds passes it: the paper breaks open in many places at once, the holes grow and run
together. Its edge is charred into the paper (toasted, brown, nearly black right at it), with a flickering line of embers
along it. An addon has no shaders, so the threshold's steps are baked: STEPS masks of each kind, of one square of noise
that repeats (TILE picture units, laid on a grid fixed to the land, so pieces side by side share it), and Fog.lua shows
two steps at once, the next fading in.

  hole     where there is any paper left at that step: a charred copy of the piece is laid under it
  paper    the paper over that, less towards the edge, so that the char shows: brown, then nearly black
  going    what of "paper" goes between that step and the next, over the next one's
  ember    the embers along the edge and their glow (a copy of the piece added to itself, in the colour of embers)

Between two steps all of it has to change evenly, or the burn throbs at every step (the char, laid over the paper and passed
from step to step by fading, lost a third of its strength between each two: Jordan saw it as not smooth). The next step's paper
lies whole and "going" fades over it: 1 - (1 - next)(1 - going (1 - f)) is then exactly the way from this one to the next.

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
STEPS = 96                      # steps of the threshold (Fog.lua has the same)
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
    """For each step: hole, paper, going, ember, 0 to 1, and the threshold of the first and last step."""
    # how fast the moment changes, in pixels: the distance to the edge is the moment's distance over that (as the
    # website's px = (e - .5) / fwidth(e)); the tear is added after, so that it is as rough in pixels everywhere
    gy, gx = (np.roll(n, -1, a) - np.roll(n, 1, a) for a in (0, 1))
    slope = np.maximum(np.hypot(gx, gy) / 2, 2e-3)
    lo, hi = n.min() - .22, n.max() + .08
    # how far the edge goes in one step, in pixels: it is softened over that, so that between two steps, the one fading into the
    # other, it seems to move rather than jump (where the moment changes slowly a whole patch would go in one step)
    travel = (hi - lo) / (STEPS - 1) / slope / SCALE
    soft = np.maximum(1, travel)
    ease = lambda v: np.clip(v, 0, 1) ** 2 * (3 - 2 * np.clip(v, 0, 1))
    holes, papers, embers = [], [], []
    for k in range(STEPS):
        at = lo + (hi - lo) * k / (STEPS - 1)
        px = ((n - at) / slope + tear) / SCALE   # its pixels into the paper; less than 0 is burned
        hole = np.clip(px / soft + .5, 0, 1)
        # (toasted where it is about to go, brown, then nearly black right at the edge)
        toast = 1 - np.clip((n - at) / .1, 0, 1)
        brown = 1 - np.clip(px / 9, 0, 1)
        black = 1 - ease((px - 1.5) / np.maximum(4, travel))
        paper = hole * (1 - np.clip(.10 * toast + .36 * brown + .50 * black, 0, .96))
        # (the embers: a thin bright line right at the edge, patchy along it, where it is about to go, and a faint glow; as wide
        # as it goes in a step, or it would be two lines between two of them)
        front = np.clip((at - (n - .22)) / .2, 0, 1) * (k > 0)
        side = np.clip(px + 1.5, 0, 1)
        line = np.exp(-(px - 1) ** 2 / (4 + travel ** 2))
        ember = np.clip((line * (.35 + .65 * patch) + .10 * np.exp(-px * px / 60)) * side * front, 0, 1)
        if k == 0:
            hole, paper, ember = np.ones_like(hole), np.ones_like(hole), np.zeros_like(hole)
        if k == STEPS - 1:          # (the last is none of it: the piece is taken away after it)
            hole, paper, ember = (np.zeros_like(hole),) * 3
        holes.append(hole)
        papers.append(np.minimum(paper, papers[-1]) if papers else paper)      # (it only ever goes)
        embers.append(ember)
    out = []
    for k in range(STEPS):
        after = papers[min(k + 1, STEPS - 1)]
        out.append((holes[k], papers[k], np.clip((papers[k] - after) / np.maximum(1 - after, 1e-6), 0, 1), embers[k]))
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
    for k, each in enumerate(steps, 1):
        for name, alpha in zip(("hole", "paper", "going", "ember"), each):
            save(f"{name}{k}", alpha)
    print("wrote", OUT, STEPS, "steps; seconds:", round((hi - lo) / 1.45 * REVEAL, 2))


if __name__ == "__main__":
    main()
