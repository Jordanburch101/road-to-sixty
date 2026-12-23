"""The game's trees without their leaves (blend_render.py's game_trees "bare"). A tree's leaves and its boughs are painted
together on flat cards, so the cards stay and their pictures change: boughs painted bare already stay as they are, a
pine's needles go, and a card with leaves gets the Plaguelands' own bare bough (plaguebranch_11), which is laid
out as most leaf cards are, its root at the left. Plain numpy, for Blender's Python and for a look outside it."""
import re
import numpy as np

TWIG = "world/lordaeron/plagueland/passivedoodads/trees/plaguebranch_11.png"
WOOD = r"trunk|bark|bottom|stump|post|infested|tree0?\d+$|log"                       # the tree's own wood
BOUGHS = r"plaguelandbranch|plaguebranch_11|stick|trunkbranch|ashed|burnt|dead"       # cards bare already
HALF = r"canopytree0[56]_branch|plaguebranch_12|plaguedtree6"                         # a strip along the top, its root at the right
SKIRTS = r"^silverpine\d+$"                                                           # a pine's skirts of needles


def bare(name, a, twig):
    """A card's picture (rows from the top, RGBA 0 to 1) without its leaves, or None where it needs no change."""
    name = re.sub(r"\.\w+$", "", name.lower())
    if re.search(BOUGHS, name) or (a[..., 3] > 0.5).mean() > 0.97:
        return None
    h, w = a.shape[:2]
    def bough(h_, w_):
        t = twig[(np.arange(h_) * twig.shape[0] // h_)][:, (np.arange(w_) * twig.shape[1] // w_)].copy()
        t[..., :3] = np.clip(t[..., :3] * np.array([1.0, 0.88, 0.76]), 0, 1)
        return t
    if re.search(HALF, name):
        out = np.zeros_like(a); k = int(h * 0.44)
        out[:k] = bough(k, w)[:, ::-1]
        return out
    if re.search(SKIRTS, name):
        return np.zeros_like(a)
    if re.search(WOOD, name) and "branch" not in name and "canopy" not in name:
        return None
    return bough(h, w)
