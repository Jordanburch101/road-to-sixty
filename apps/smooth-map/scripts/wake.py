"""The boats' wake as a sheet for the addon: SmoothMap/Fleet/wake.blp, from wake.mjs's pictures.

  python scripts/wake.py <wake.mjs's folder>

Four across and eight down, each 400 yards long by 160 wide, the bow at the right. It is drawn as added light, which is what lets one
picture pass into the next with nothing between them brighter or darker, so of each it is what it gives over the open sea."""
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "smooth-map-assets" / "scripts"))
import blp                                      # noqa: E402

FRAMES, ACROSS, W, H = 32, 4, 800, 262
SEA = np.array([20, 45, 70], np.float32)        # the deep sea's colour on the map

sheet = np.zeros((2048, 2048, 3), np.uint8)
for n in range(FRAMES):
    a = np.fromfile(Path(sys.argv[1]) / f"{n}.raw", np.uint8).reshape(H, W, 4)[::-1].astype(np.float32)
    light = (a[..., :3] - a[..., 3:] / 255 * SEA).clip(0, 255)
    small = np.asarray(Image.fromarray(light.round().astype(np.uint8)).resize((512, 256), Image.LANCZOS)).copy()
    small[:2] = small[-2:] = small[:, :2] = 0    # (nothing of the next one's comes in at the edge)
    small[:, -1:] = 0
    x, y = n % ACROSS * 512, n // ACROSS * 256
    sheet[y:y + 256, x:x + 512] = small
out = HERE.parent / "SmoothMap" / "Fleet"
out.mkdir(exist_ok=True)
data = blp.encode(sheet)
blp.check(data)
(out / "wake.blp").write_bytes(data)
print(f"{len(data) / 1e6:.1f} MB")
