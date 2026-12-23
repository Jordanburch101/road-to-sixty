"""Works through the notes painted on a continent render (viewer.html with notes_server.py): lists them, finds the blocks
each one touches (to render again with continent.py), crops its before and after pictures from the tile pyramid, and
answers it (a reply and a status: open, doing, check, done), all in notes.json.
Usage: python notes.py out_folder notes_folder list [all]
       python notes.py out_folder notes_folder blocks ID            the blocks to render again, as continent.py's gx,gy
       python notes.py out_folder notes_folder shot ID before|after  crops the note's area into shots/, links it
       python notes.py out_folder notes_folder reply ID STATUS TEXT
       python notes.py out_folder notes_folder forest work_folder     the open tree notes' areas, for scatter.py"""
import json, math, os, re, sys, tempfile
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

Image.MAX_IMAGE_PIXELS = None
BLOCK = 4                       # continent.py's block size, in tiles
RISE = 0.6                      # tiles: tall ground shows higher in the tilted picture than its place; look this far south
out, notes_dir, cmd = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
NOTES = notes_dir / "notes.json"
M = json.loads(re.search(r"\{.*\}", (out / "manifest.js").read_text())[0])
cos_t = math.cos(math.radians(M["tilt"]))


def load():
    return json.loads(NOTES.read_text(encoding="utf-8")) if NOTES.exists() else {"notes": []}


def save(data):
    fd, tmp = tempfile.mkstemp(dir=notes_dir, suffix=".tmp")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
    os.replace(tmp, NOTES)


def note(data, i):
    for n in data["notes"]:
        if n["id"] == int(i):
            return n
    sys.exit(f"no note #{i}")


def blocks(n):
    """The blocks (grid gx, gy of their first tile) whose own tiles the note's area covers, tall ground included."""
    gx0, gy0 = M["grid"]
    x0, y0, x1, y1 = n["bbox"]
    ga, gb = gx0 + x0 / M["px"], gx0 + x1 / M["px"]
    ha, hb = gy0 + y0 / (M["px"] * cos_t), gy0 + y1 / (M["px"] * cos_t) + RISE
    out_ = []
    for by in range(gy0 + BLOCK * math.floor((ha - gy0) / BLOCK), math.floor(hb) + 1, BLOCK):
        for bx in range(gx0 + BLOCK * math.floor((ga - gx0) / BLOCK), math.floor(gb) + 1, BLOCK):
            out_.append((bx, by))
    return out_


def crop(n, margin=160, longest=1400):
    """The note's area from the finest level, with its painted outline, at most longest pixels a side."""
    lv, T = M["levels"], M["tile"]
    x0, y0, x1, y1 = n["bbox"]
    x0, y0 = max(0, x0 - margin), max(0, y0 - margin)
    x1, y1 = min(M["width"], x1 + margin), min(M["height"], y1 + margin)
    im = Image.new("RGB", (x1 - x0, y1 - y0), (30, 62, 82))
    for ty in range(y0 // T, (y1 - 1) // T + 1):
        for tx in range(x0 // T, (x1 - 1) // T + 1):
            p = out / str(lv) / f"{tx}_{ty}.jpg"
            if p.exists():
                im.paste(Image.open(p), (tx * T - x0, ty * T - y0))
    # the painted area's outline: the paint drawn on a mask, its edge traced in yellow
    mask = Image.new("L", im.size, 0)
    d = ImageDraw.Draw(mask)
    for s in n["strokes"]:
        w = max(2, int(s["r"] * 2))
        fill = 0 if s.get("erase") else 255
        pts = [(x - x0, y - y0) for x, y in s["pts"]]
        if len(pts) > 1:
            d.line(pts, fill=fill, width=w, joint="curve")
        for x, y in pts:
            d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=fill)
    inside = np.asarray(mask) > 0
    grown = np.asarray(mask.filter(ImageFilter.MaxFilter(5))) > 0
    edge = Image.fromarray(((grown & ~inside) * 255).astype(np.uint8))
    im.paste((255, 211, 77), mask=edge)
    k = min(1.0, longest / max(im.size))
    return im.resize((max(1, int(im.width * k)), max(1, int(im.height * k))), Image.LANCZOS) if k < 1 else im


def ground(x, y, work):
    """The world spot a picture pixel shows, as grid tiles (x east, y south), from the where image of the block whose
    own tiles hold it (continent.py's zone_where.png: east, north and height across the block's six tiles); None
    where no block was rendered."""
    gx0, gy0 = M["grid"]
    bx = gx0 + BLOCK * math.floor(x / M["px"] / BLOCK)
    by = gy0 + BLOCK * math.floor(y / (M["px"] * cos_t) / BLOCK)
    key = (bx, by)
    if key not in _where:
        # a copy kept in the notes folder stands in while the block is being rendered again (its own is gone then)
        p = Path(work) / f"{bx}_{by}" / "zone_where.png"
        kept = notes_dir / "where" / f"{bx}_{by}.png"
        try:
            _where[key] = Image.open(p).convert("RGB") if p.exists() else None
            if _where[key] is not None:
                kept.parent.mkdir(exist_ok=True)
                _where[key].save(kept)
        except OSError:
            _where[key] = None                       # being written by a render this moment
        if _where[key] is None and kept.exists():
            _where[key] = Image.open(kept).convert("RGB")
    im = _where[key]
    if im is None:
        # no where image (its block is being rendered again): the spot at sea level, as the picture's own grid has
        # it, rather than dropping the paint there (a forest once lost half its paint this way)
        _flat[0] += 1
        return (gx0 + x / M["px"], gy0 + y / (M["px"] * cos_t))
    lx = int(x - (bx - OVER - gx0) * M["px"])
    ly = int(y - (by - OVER - gy0) * M["px"] * cos_t)
    k = im.width / ((BLOCK + 2 * OVER) * M["px"])      # a block rendered sharper than the map the note was painted on
    lx, ly = int(lx * k), int(ly * k)
    if not (0 <= lx < im.width and 0 <= ly < im.height):
        return None
    r, g, b = im.getpixel((lx, ly))
    if r == g == b == 0:
        return None
    return (bx - 1 + r / 255 * (BLOCK + 2), by - 1 + (BLOCK + 2) * (1 - g / 255))


_where = {}
_flat = [0]                     # spots ground() placed at sea level, for want of a where image
OVER = 0.125                   # continent.py's extra strip, in tiles

if cmd == "forest":
    # the open tree notes' painted areas as circles on the ground (grid tiles), for scatter.py's RELIEF_FOREST
    # Notes marked "reshape" (a zone's hard edge to soften) go into reshape.json too, for blend_prep.py's
    # RELIEF_RESHAPE, and take a forest over them as well.
    work = sys.argv[4]
    circles, reshape = [], []
    # A note's circles stay where they were first found while its paint is the same (as many circles). Once its trees
    # stand (or are cleared), the block's where image shows their crowns (or what they hid), whose places under the
    # same paint lie tens of yards off, and the forest would move each time its block is rendered.
    before = {}
    for name in ("reshape.json", "forest.json"):
        if (notes_dir / name).exists():
            old = {}
            for c in json.loads((notes_dir / name).read_text()):
                old.setdefault(c["note"], []).append(c)
            before.update(old)
    for n in load()["notes"]:
        # ("smooth": spots given by hand, x, y and radius in grid tiles, whose ground alone is evened out: a short step the
        # game left, for which a painted band would take the rocks off with it; a fourth number is how
        # broadly, in cells of four yards, for a pit to be filled)
        reshape += [{"note": n["id"], "x": x, "y": y, "r": r, "erase": False, "heights": True, "soft": soft[0] if soft else 8}
                    for x, y, r, *soft in n.get("smooth", []) if n["status"] != "done"]
        # ("even": the same for the colour alone, where the game paints two tiles apart up to their shared edge)
        reshape += [{"note": n["id"], "x": x, "y": y, "r": r, "erase": False, "heights": False} for x, y, r in n.get("even", []) if n["status"] != "done"]
        # ("blend" notes: the colour evened out only, the heights kept; "forest" notes take a forest whatever their words)
        if n["status"] == "done" or n.get("no_forest") or not (n["kind"].startswith("trees") or "tree" in n["comment"].lower()
                                                               or n.get("reshape") or n.get("blend") or n.get("forest")
                                                               or n.get("clear")):
            continue
        # a blend note asking for colour only (no trees in its words, no forest flag) is no forest: its circles go to
        # reshape.json alone
        colour_only = n.get("blend") and not (n["kind"].startswith("trees") or "tree" in n["comment"].lower()
                                              or n.get("forest") or n.get("reshape"))
        colour_only = colour_only or n.get("bare")           # ("bare": the ground smoothed, with no forest over it)
        dest_list = reshape if (n.get("reshape") or n.get("blend")) else None
        found = []
        for s in n["strokes"]:
            pts = s["pts"]
            # along the stroke, a circle every half brush width
            dense = []
            for (ax, ay), (bx_, by_) in zip(pts, pts[1:] or pts):
                k = max(1, int(math.hypot(bx_ - ax, by_ - ay) / max(4, s["r"] / 2)))
                dense += [(ax + (bx_ - ax) * t / k, ay + (by_ - ay) * t / k) for t in range(k)]
            dense.append(tuple(pts[-1]))
            for x, y in dense:
                flat = _flat[0]
                g = ground(x, y, work)
                if g:
                    c = {"note": n["id"], "x": round(g[0], 4), "y": round(g[1], 4),
                         "r": round(s["r"] / M["px"], 4), "erase": bool(s.get("erase")), "heights": bool(n.get("reshape")),
                         "dense": n.get("dense", 1), "big": n.get("big", 1), "clear": bool(n.get("clear")),
                         "steep": n.get("steep", 2.5)}
                    if n.get("only"):                    # the trees to plant, by pieces of their models' names
                        c["only"] = n["only"]
                    if n.get("from"):                    # or trees from anywhere in the game: patterns in the export
                        c["from"] = n["from"]
                    if _flat[0] > flat:                  # placed for want of a where image: to be found again
                        c["flat"] = True
                    found.append(c)
        old = before.get(n["id"], [])
        if len(old) == len(found) and not any(c.get("flat") for c in old):
            for c, o in zip(found, old):
                c["x"], c["y"] = o["x"], o["y"]
                c.pop("flat", None)
        # ("plant": more forest at spots given by hand, x, y and radius in grid tiles, where paint would land on what stands in front)
        if found:
            found += [dict(found[0], x=x, y=y, r=r, erase=False) for x, y, r in n.get("plant", [])]
        if not colour_only:
            circles += found
        if dest_list is not None:
            dest_list += found
    dest = notes_dir / "forest.json"
    # written whole and then swapped in: a render's scatter may be reading the old one this moment
    for path, data in ((dest, circles), (notes_dir / "reshape.json", reshape)):
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(data))
        os.replace(tmp, path)
    print(len(circles), "circles from", len({c["note"] for c in circles}), "notes ->", dest)
    print(len(reshape), "of them reshape, from", len({c["note"] for c in reshape}), "notes")
    if _flat[0]:
        print(_flat[0], "spots placed at sea level: a block's where image was missing (being rendered?)")
    sys.exit()
if cmd == "list":
    data = load()
    every = len(sys.argv) > 4 and sys.argv[4] == "all"
    for n in data["notes"]:
        if every or n["status"] != "done":
            bl = " ".join(f"{x},{y}" for x, y in blocks(n))
            print(f"#{n['id']} [{n['status']}] {n['kind']}: {n['comment']}\n    area {n['bbox']}  blocks {bl}" +
                  (f"\n    reply: {n['reply']}" if n.get("reply") else ""))
elif cmd == "blocks":
    print(" ".join(f"{x},{y}" for x, y in blocks(note(load(), sys.argv[4]))))
elif cmd == "shot":
    data = load()
    n, which = note(data, sys.argv[4]), sys.argv[5]
    (notes_dir / "shots").mkdir(exist_ok=True)
    rel = f"shots/{n['id']}_{which}.jpg"
    crop(n).save(notes_dir / rel, quality=88)
    n.setdefault("shots", {})[which] = rel
    save(data)
    print(notes_dir / rel)
elif cmd == "reply":
    data = load()
    n = note(data, sys.argv[4])
    assert sys.argv[5] in ("open", "doing", "check", "done"), "status: open, doing, check or done"
    n["status"], n["reply"] = sys.argv[5], " ".join(sys.argv[6:])
    save(data)
    print(f"#{n['id']} {n['status']}: {n['reply']}")
else:
    sys.exit(__doc__)
