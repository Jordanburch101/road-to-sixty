"""The light the game bakes into a building's walls and floors (a WMO group's MOCV, a colour a vertex), for a city cut
away (blend_render.py's S["city"]): Ironforge's orange halls, violet Mystic Ward, blue gates and red canal are in it, and
nowhere else in the files (its list of lights is empty). Writes folder/baked.npz: the vertices in the model's own space
(z up, as its props are placed) and their colours, 0 to 1. Our own reader, from the format as wowdev.wiki documents it.
Usage: python citylight.py folder model.json   (wow.export's, beside the model: it holds the file's ID)"""
import sys
ARGS = sys.argv[1:]
import json, struct
import numpy as np
import adt


def baked(file_id):
    root = adt.tiles.casc(file_id)
    count, ids = 0, []
    for tag, at, size in adt.chunks(root):
        if tag == "MOHD":
            count = struct.unpack_from("<I", root, at + 4)[0]
        elif tag == "GFID":
            ids = struct.unpack_from(f"<{size // 4}I", root, at)
    P, C = [], []
    for g in ids[:count]:                                   # the groups themselves: their coarser copies follow
        data = adt.tiles.casc(g)
        for tag, at, size in adt.chunks(data):
            if tag != "MOGP":
                continue
            sub = {}
            for t, a, s in adt.chunks(data, at + 0x44, at + size):
                sub.setdefault(t, (a, s))
            if "MOCV" not in sub or "MOVT" not in sub:
                continue
            a, s = sub["MOVT"]
            n = s // 12
            P.append(np.frombuffer(data, np.float32, n * 3, a).reshape(-1, 3))
            C.append(np.frombuffer(data, np.uint8, n * 4, sub["MOCV"][0]).reshape(-1, 4)[:, [2, 1, 0]] / 255.0)
    return (np.concatenate(P), np.concatenate(C).astype(np.float32)) if P else (None, None)


if __name__ == "__main__":
    P, C = baked(json.load(open(ARGS[1], encoding="utf-8"))["fileDataID"])
    if P is None: print("citylight: none baked into it"); sys.exit()       # (the Caverns of Time's way down: its lamps alone)
    np.savez(f"{ARGS[0]}/baked.npz", at=P, colour=C)
    print("citylight:", len(P), "vertices")
