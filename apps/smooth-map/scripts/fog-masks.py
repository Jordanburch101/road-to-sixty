"""The fog of war's burn (Fog.lua, #373): SmoothMap/Fog/hole.blp, scorch.blp and ember.blp, masks of one ragged hole burning
through paper, all three of the one edge. Ours, of noise: nothing from the game.

  python scripts/fog-masks.py

  hole     white but for the hole in the middle: laid on a piece of the paper, its square over all of it, and grown from
           where the character stands until the piece is gone
  scorch   a band on the paper just past the hole's edge, where a dark copy of the piece browns it
  ember    a narrow band right at the edge, where a copy of the piece is added to itself in the colour of embers

The hole's edge lies at RADIUS of the square's side from its middle, wandering by a noise of its own (broad tongues of fire
and fine tatters), the bands outside it by WIDE and NARROW of the side."""
import math
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "smooth-map-assets" / "scripts"))
import blp                                      # noqa: E402

SIDE = 1024
RADIUS = .06                    # the hole's edge, of the side: small, so that the square always covers the whole piece (Fog.lua),
                                # and nothing hangs on how the game wraps a mask past its square (the test bed clips it there)
SCORCH, EMBER = .012, .003      # the bands' width outside the edge, of the side
OUT = HERE.parent / "SmoothMap" / "Fog"


def edge():
    """How far each pixel is past the hole's ragged edge, in pixels (negative inside the hole)."""
    rng = np.random.RandomState(373)
    y, x = (np.mgrid[0:SIDE, 0:SIDE].astype(np.float32) + .5 - SIDE / 2)
    d, a = np.hypot(x, y), np.arctan2(y, x)
    wander = np.zeros_like(d)
    for k, amp in ((3, .10), (5, .07), (9, .05), (17, .03), (31, .02), (57, .012)):         # tongues, then tatters
        for _ in range(2):
            wander += amp * np.sin(k * a + rng.uniform(0, 2 * math.pi)) * rng.uniform(.6, 1)
    # (and a little that goes by place, not angle, so no edge is a pure star)
    n = rng.standard_normal((SIDE // 6, SIDE // 6)).astype(np.float32)
    from PIL import Image
    n = np.asarray(Image.fromarray(n).resize((SIDE, SIDE), Image.BICUBIC))
    wander += .03 * n
    return d - RADIUS * SIDE * (1 + wander)


def save(name, alpha):
    rgba = np.zeros((SIDE, SIDE, 4), np.uint8)
    rgba[..., :3] = 255
    rgba[..., 3] = np.rint(np.clip(alpha, 0, 1) * 255).astype(np.uint8)
    OUT.mkdir(exist_ok=True)
    (OUT / f"{name}.blp").write_bytes(blp.encode_cover(rgba))


def main():
    e = edge()
    soft = lambda v, w: np.clip(v / w * .5 + .5, 0, 1)
    save("hole", soft(e, 2.))
    scorch, ember = SCORCH * SIDE, EMBER * SIDE
    save("scorch", soft(e, 2.) * (1 - np.clip(e / scorch, 0, 1)) ** 1.5)
    save("ember", np.exp(-((e - ember * .3) / ember) ** 2))
    print("wrote", OUT)


if __name__ == "__main__":
    main()
