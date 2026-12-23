"""The Maelstrom's foam for whirl.js: the game's own textures, streaked (foam.jpg) and churned (churn.jpg).
    python whirl.py <out: relief_world/whirl>        (RELIEF_CACHE names the download cache)"""
import sys
from pathlib import Path
from PIL import Image
import adt
T = adt.tiles
ART = {"foam": (403520, 1024), "churn": (403518, 512)}          # world/expansion03/doodads/generic/maelstrom/maelstromwater04 and 05

if __name__ == "__main__":
    out = Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
    for name, (f, n) in ART.items():
        tmp = out / "art.blp"; tmp.write_bytes(T.casc(f)); im = T.blp(tmp).convert("RGB"); tmp.unlink()
        im.resize((n, n), Image.LANCZOS).save(out / f"{name}.jpg", quality=90)
