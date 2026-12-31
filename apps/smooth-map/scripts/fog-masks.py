"""The fog of war's burn (Fog.lua, #373): SmoothMap/Fog/hole<k>.blp, scorch<k>.blp and ember<k>.blp, masks of one ragged hole
burning through paper, at STEPS sizes. Ours, of noise: nothing from the game.

  python scripts/fog-masks.py

  hole     white but for the hole in the middle: laid on a piece of the paper, its square over all of it, and grown from
           where the character stands until the piece is gone
  scorch   a band on the paper just past the hole's edge, where a dark copy of the piece browns it
  ember    the fire at the edge: a hot narrow core and a fainter glow outside it, brighter and dimmer along the edge, where a
           copy of the piece is added to itself in the colour of embers

The hole is drawn at STEPS sizes (RADII, of the square's side), its bands the same width in pixels in each: Fog.lua grows the
hole by scaling the mask and goes on to the next size as it gets large, so the fire stays a thin line at any size and the
edge as sharp as the picture is (one picture scaled up twenty times was a thick orange stroke on a blurred edge, as Jordan
saw in the game). The edge is the same at every size, only larger."""
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "smooth-map-assets" / "scripts"))
import blp                                      # noqa: E402

SIDE = 512
RADII = (.062, .11, .2, .36)    # the hole's edge at each size, of the side (Fog.lua has the same list)
SCORCH = 9.                     # pixels of browned paper past the edge
CORE, GLOW = 1.4, 5.            # pixels of the fire's hot core, and of its glow, past the edge
OUT = HERE.parent / "SmoothMap" / "Fog"


def wander():
    """The edge's own shape, by angle: broad tongues of fire and fine tatters (the same at every size), and the fire's
    brightness along it."""
    rng = np.random.RandomState(373)
    a = np.linspace(-math.pi, math.pi, 4096, endpoint=False)
    w, lit = np.zeros_like(a), np.zeros_like(a)
    for k, amp in ((3, .10), (5, .07), (9, .05), (17, .03), (31, .02), (57, .012), (97, .007)):
        for _ in range(2):
            w += amp * np.sin(k * a + rng.uniform(0, 2 * math.pi)) * rng.uniform(.6, 1)
    for k in (4, 7, 13, 23, 41):
        lit += np.sin(k * a + rng.uniform(0, 2 * math.pi)) * rng.uniform(.5, 1)
    lit = .55 + .45 * np.clip(lit / np.abs(lit).max() * 1.4, -1, 1)
    return w, lit


def masks(radius, w, lit):
    """The three masks for a hole of that radius (of the side): how far past the edge each pixel is, in pixels."""
    y, x = np.mgrid[0:SIDE, 0:SIDE].astype(np.float32) + .5 - SIDE / 2
    d, a = np.hypot(x, y), np.arctan2(y, x)
    i = ((a + math.pi) / (2 * math.pi) * len(w)).astype(int) % len(w)
    e = d - radius * SIDE * (1 + w[i])
    soft = lambda v, k: np.clip(v / k * .5 + .5, 0, 1)
    hole = soft(e, 1.2)
    scorch = hole * np.clip(1 - e / SCORCH, 0, 1) ** 1.6
    fire = np.exp(-((e - CORE * .4) / CORE) ** 2) + .45 * np.exp(-np.clip(e, 0, None) / GLOW) * hole
    ember = np.clip(fire, 0, 1) * lit[i]
    return hole, scorch, ember


def save(name, alpha):
    rgba = np.zeros((SIDE, SIDE, 4), np.uint8)
    rgba[..., :3] = 255
    rgba[..., 3] = np.rint(np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    OUT.mkdir(exist_ok=True)
    (OUT / f"{name}.blp").write_bytes(blp.encode_cover(rgba))


def main():
    w, lit = wander()
    for old in OUT.glob("*.blp"):
        old.unlink()
    for k, radius in enumerate(RADII, 1):
        for name, alpha in zip(("hole", "scorch", "ember"), masks(radius, w, lit)):
            save(f"{name}{k}", alpha)
    print("wrote", OUT, len(RADII), "sizes")


if __name__ == "__main__":
    main()
