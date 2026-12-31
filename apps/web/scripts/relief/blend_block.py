"""Renders a piece of the map through Blender with preset.json's look: blend_prep.py (heights, water, colour, with
unplayable land filled), then blend_render.py in Blender on the GPU, then blend_compare.py beside the game's minimap.
Usage: python blend_block.py x0 y0 w h folder [px a tile]   (grid tiles x0..x0+w-1, y0..y0+h-1; BLENDER names Blender's
program; RELIEF_EXPORT names a wow.export export folder: with it, the game's ground textures (hires.py), its full
terrain detail (fine.py) and its buildings and doodads are used)"""
import json, os, shutil, subprocess, sys
import cont
from pathlib import Path

HERE = Path(__file__).resolve().parent
x0, y0, w, h = (int(a) for a in sys.argv[1:5])
folder = Path(sys.argv[5]).resolve()
preset = json.loads((HERE / "preset.json").read_text())
blender = os.environ.get("BLENDER") or shutil.which("blender") or next(
    (str(p) for p in sorted(Path("C:/Program Files/Blender Foundation").glob("Blender */blender.exe"))[::-1]), "blender")
n = max(w, h)
env = dict(os.environ, WILD=json.dumps(preset["wild"]))
px = int(sys.argv[6]) if len(sys.argv) > 6 else 512
render = {**preset["render"], "px": px, **json.loads(os.environ.get("RENDER_EXTRA", "{}"))}      # (RENDER_EXTRA: settings over the preset's, e.g. {"parchment": 1})
px = render["px"]
subprocess.run([sys.executable, str(HERE / "blend_prep.py"), str(x0), str(y0), str(n), str(folder)], check=True, env=env, cwd=HERE)
subprocess.run([sys.executable, str(HERE / "fine.py"), str(folder), str(x0), str(y0), str(n)], check=True, cwd=HERE)
export = os.environ.get("RELIEF_EXPORT")
if export:
    subprocess.run([sys.executable, str(HERE / "hires.py"), str(folder), str(x0), str(y0), str(n), export, str(min(4096, max(1024, px)))], check=True, cwd=HERE)
    render.update(colour="colour_hi.png", wowexport=Path(export).as_posix(), block=[x0 - 1 - cont.DX, y0 - 1 - cont.DY], buildings=0)
subprocess.run([blender, "-b", "-P", str(HERE / "blend_render.py"), "--", folder.as_posix(), "1", "1", str(w), str(h),
                json.dumps(render)], check=True)
name = "render_parchment" if render.get("parchment") else "render"      # (blend_render.py names that version apart)
subprocess.run([sys.executable, str(HERE / "blend_compare.py"), str(folder), str(x0), str(y0), str(w), str(h),
                str(folder / "compare.jpg"), name], check=True)
print("wrote", folder / f"{name}.png", "and", folder / "compare.jpg")
