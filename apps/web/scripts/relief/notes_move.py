"""Moves the notes painted on a continent render when its picture's corner moves (continent.py's lattice grew, as when
Kalimdor joined the Eastern Kingdoms): every stroke point and box shifts by the grid's change, in the picture's pixels
(a tile is px wide and px * cos(tilt) tall). A copy of notes.json is kept beside it first.
Usage: python notes_move.py notes_folder old_gx old_gy new_gx new_gy px tilt"""
import json, math, shutil, sys, time
from pathlib import Path

notes_dir = Path(sys.argv[1])
ogx, ogy, ngx, ngy = (int(v) for v in sys.argv[2:6])
px, tilt = int(sys.argv[6]), float(sys.argv[7])
dx, dy = (ogx - ngx) * px, (ogy - ngy) * px * math.cos(math.radians(tilt))
f = notes_dir / "notes.json"
shutil.copy(f, notes_dir / f"notes.before-move-{time.strftime('%Y%m%d-%H%M%S')}.json")
data = json.loads(f.read_text())
for n in data["notes"]:
    for s in n.get("strokes", []):
        s["pts"] = [[round(x + dx, 1), round(y + dy, 1)] for x, y in s["pts"]]
    if n.get("bbox"):
        x0, y0, x1, y1 = n["bbox"]
        n["bbox"] = [round(x0 + dx), round(y0 + dy), round(x1 + dx), round(y1 + dy)]
tmp = f.with_suffix(".tmp")
tmp.write_text(json.dumps(data))
tmp.replace(f)
print(len(data["notes"]), "notes moved by", round(dx, 1), round(dy, 1), "px")
