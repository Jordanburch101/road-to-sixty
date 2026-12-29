"""The picture across the top of the window that tells what is new (SmoothMap/WhatsNew.lua): python scripts/banner.py <banner.png>

From Smooth Map's banner on its pages, 3 to 1, as Bar/banner.blp: 1024 by 341 px in the top of a picture 1024 by 512, as a texture's
sides are powers of two. Needs Pillow and numpy; the BLP writer is Smooth Map Assets'."""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT.parent / "smooth-map-assets/scripts"))
import blp

banner = Image.open(sys.argv[1]).convert("RGB").resize((1024, 342), Image.LANCZOS)
sheet = Image.new("RGB", (1024, 512))
sheet.paste(banner.crop((0, 341, 1024, 342)).resize((1024, 8)), (0, 342))               # (or its lower edge would fade into black)
sheet.paste(banner, (0, 0))
(ROOT / "SmoothMap/Bar/banner.blp").write_bytes(blp.encode(np.asarray(sheet), False))
