"""The button on OpenMap's map that leads back to ours (SmoothMap/OpenMap.lua), drawn here: python scripts/open-button.py

The addon's own picture (the website's copy of it, apps/web/src/assets/smooth-map.png) in a gold ring lit from the upper left, 128 px,
as Bar/open.tga. Needs Pillow and numpy."""
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SIDE, FINE = 128, 1024

icon = Image.open(ROOT.parent / "web/src/assets/smooth-map.png").convert("RGB")
k = icon.width / 400
icon = icon.crop([round(v * k) for v in (40, 20, 360, 340)]).resize((int(FINE * 0.84),) * 2, Image.LANCZOS)

y, x = np.mgrid[0:FINE, 0:FINE] - (FINE - 1) / 2
r = np.hypot(x, y) / (FINE / 2)
art = np.zeros((FINE, FINE, 4))
edge = (FINE - icon.width) // 2
art[edge:edge + icon.width, edge:edge + icon.width, :3] = np.asarray(icon)
art[..., :3] *= np.clip(1 - (r - 0.62) * 1.6, 0.45, 1)[..., None]       # darker towards the rim

lit = -(x + y) / (FINE / 2) / np.maximum(r, 1e-6) / 1.414
round_ = np.sin(np.clip((r - 0.80) / 0.15, 0, 1) * np.pi)
gold = np.clip(0.38 + 0.42 * round_ + 0.112 * lit * np.sign(0.875 - r + 1e-9) + 0.2 * lit, 0, 1.1)[..., None] * [255, 205, 95]
art[..., :3] = np.where(((r > 0.80) & (r < 0.95))[..., None], gold, art[..., :3])
line = ((r > 0.775) & (r <= 0.80)) | (r >= 0.95)                        # a dark line each side of it
art[..., :3] = np.where(line[..., None], [28, 18, 8], art[..., :3])
art[..., 3] = np.where(r < 0.985, 255, 0)
Image.fromarray(art.clip(0, 255).astype("uint8")).resize((SIDE, SIDE), Image.LANCZOS).save(ROOT / "SmoothMap/Bar/open.tga")
