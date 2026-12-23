"""The Blender render beside the game's own minimap of the same ground, for comparing by eye. Also writes the graded render as folder/final.png. Usage: python blend_compare.py folder x0 y0 w h out.jpg"""
import sys
import tilesrc
from PIL import Image
f, x0, y0, w, h, out = sys.argv[1], *map(int, sys.argv[2:6]), sys.argv[6]
game = Image.new("RGB", (w * 512, h * 512))
for j in range(h):
    for i in range(w):
        t = tilesrc.tile((x0 + i, y0 + j))
        if t: game.paste(Image.fromarray(t[3]), (i * 512, j * 512))
ours0 = Image.open(f"{f}/" + (sys.argv[7] if len(sys.argv) > 7 else "render") + ".png").convert("RGB").resize((w * 512, h * 512), Image.LANCZOS)
from finish import finish
ours = finish(ours0)
ours.save(f"{f}/final.png")
sheet = Image.new("RGB", (w * 1024 + 16, h * 512), (255, 255, 255))
sheet.paste(game, (0, 0)); sheet.paste(ours, (w * 512 + 16, 0))
sheet.resize((sheet.width // 2, sheet.height // 2), Image.LANCZOS).save(out, quality=90)
