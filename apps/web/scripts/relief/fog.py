"""Fog of war for the map (packages/map/src/fog.ts): which parts of each zone's map one journey uncovered, and when.

    python fog.py HEIGHTS_PNG RELIEF_JSON JOURNEY_JSON FOLDER        (RELIEF_CACHE as for the renders)

The game's zone maps are drawn bare where the character has not been, and each explored area's picture (an overlay,
WorldMapOverlay) is laid over it once they enter one of its areas (AreaID_0..3). So here: the overlays' own shapes (their
pictures' alpha), placed where each zone's map lies in the world (UiMapAssignment), and for each the level at which the
journey first stood in one of its areas, read from the game's own area under each step (the ADT chunk's area ID). Flights
uncover nothing, as in the game. Land no overlay covers, and zones without any, the game shows as they are: so do we.

Each spot belongs to a discovery: the overlay (or the stretch of road walked) that uncovers it, and its zone, entered
before it is uncovered. fog-events.json has each discovery's time (Unix seconds, -1 for never): the page notes the
moment the replay passes each one, and the fog lifts there with an animation (packages/map/src/fog.ts).

fog.webp on the leaning page, lossless, read sample by sample (never filtered):
  R  the low 8 bits of the spot's discovery (an index into fog-events.json's "found"; 1023: never)
  G  how much an overlay covers it, 0 to 63, times 4, plus the discovery's top 2 bits
  B  its zone's discovery (an index into "zones"; 255: none)
  A  the zone's own shape (255 within one): a zone never entered is hidden whole, overlays or not
The land about each step on foot counts as uncovered too (FOG_GAME_ONLY=1 keeps to the game's rule alone).
fog-flat.png: the same seen from above, for checking the places by eye.
The page reads them from public/map/relief-live/explore/ under shorter names: copy fog.webp there as it is, fog-events.json as
events.json and fog-land.webp as land.webp, always all three, as fog.webp's numbers are only right with their own events."""
import json, os, struct, sys
from pathlib import Path
import numpy as np
from PIL import Image
from lights import heights
import adt
T = adt.tiles

INF = float("inf")
NEVER_FOUND = 1023
PIECES = bool(os.environ.get("FOG_PIECES"))    # no journey: each spot's overlay (or zone, or isle), for Smooth Map's fog
TIDY = 8                                       # samples: the fog's strays narrower than twice this are tidied away
WALK_BUCKET = 2400                             # seconds of a walk's road uncovered as one discovery
STEPS = 32                                     # samples a game tile (16.7 yards), the heights' own
NEVER = 255
MASKS = Path(__file__).resolve().parents[4] / "apps/addon/RoadToSixty/ZoneMasks"
SIZE, INNER, PAD = 64, 48, 8                   # the zone masks, as scripts/zone-overlays.py saves them
CACHES = [Path(T.CACHE), Path(__file__).resolve().parents[2] / ".map-cache"]


def piece(file_id):
    """An overlay's 256 x 256 piece from whichever cache has it (or fetched)."""
    for c in CACHES:
        f = c / f"{T.BUILD}-{file_id}"
        if f.exists():
            return Image.open(f).convert("RGBA")
    if os.environ.get("FOG_FETCH"):
        import io
        return Image.open(io.BytesIO(T.casc(file_id))).convert("RGBA")
    raise FileNotFoundError(file_id)


_areas = {}
def area_at(c, north, west):
    """The game's area ID where a world spot is: its map chunk's (MCNK header, 0x34)."""
    fx, fy = 32 - west / T.YARDS, 32 - north / T.YARDS
    col, row = int(fx), int(fy)
    key = (c, col, row)
    if key not in _areas:
        folder = T.CONTINENTS[c][0]
        ids = _wdt(folder).get((col, row))
        grid = None
        if ids:
            data = T.casc(ids[0]); grid = np.zeros((16, 16), np.int64)
            for tag, at, size in adt.chunks(data):
                if tag == "MCNK":
                    ix, iy = struct.unpack_from("<2I", data, at + 4)
                    grid[iy, ix] = struct.unpack_from("<I", data, at + 0x34)[0]
        _areas[key] = grid
    grid = _areas[key]
    if grid is None:
        return 0
    return int(grid[min(15, int((fy - row) * 16)), min(15, int((fx - col) * 16))])


_wdts = {}
def _wdt(folder):
    if folder not in _wdts:
        _wdts[folder] = adt.wdt_ids(folder)
    return _wdts[folder]


def shifted(a, dy, dx):
    """a moved dy rows and dx columns, what comes in from the edge left as zero."""
    out = np.zeros_like(a); h, w = a.shape
    out[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = a[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
    return out


def open_sea(up, level=.5):
    """The samples of the open sea: ground under level joined to the picture's edge through more of it."""
    low = Image.fromarray(np.where(up <= level, 255, 0).astype(np.uint8)).convert("L")
    h, w = up.shape
    for x, y in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
        if low.getpixel((x, y)) == 255:
            from PIL import ImageDraw
            ImageDraw.floodfill(low, (x, y), 128)
    return np.asarray(low) == 128


def tidy(T, I, among, r):
    """T (times) closed then opened over a disc of radius r among the spots of among, the others left out of it; I (which
    discovery each time is) goes with its time."""
    offsets = [(dy, dx) for dy in range(-r, r + 1) for dx in range(-r, r + 1) if dx * dx + dy * dy <= r * r]
    h, w = T.shape

    def step(T, I, most):
        fill = -INF if most else INF
        T0 = np.where(among, T, fill); Tb, Ib = T0.copy(), I.copy()
        for dy, dx in offsets:
            s_ = np.full((h, w), fill); i_ = np.zeros((h, w), I.dtype)
            s_[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = T0[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
            i_[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = I[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
            better = s_ > Tb if most else s_ < Tb
            Tb = np.where(better, s_, Tb); Ib = np.where(better, i_, Ib)
        return np.where(among, Tb, T), np.where(among, Ib, I)

    T, I = step(*step(T, I, True), False)        # closed: pockets uncovered too soon wait for what is round them
    T, I = step(*step(T, I, False), True)        # opened: scraps hidden too long go with what is round them
    return T, I


def grow(values, owned, allowed, steps):
    """Each spot allowed but not owned takes the values of the nearest owned one (by steps of a sample), so far."""
    owned = owned.copy(); values = [v.copy() for v in values]
    for _ in range(steps):
        new = False
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            take = allowed & ~owned & shifted(owned, dy, dx)
            if take.any():
                for v in values:
                    v[take] = shifted(v, dy, dx)[take]
                owned |= take; new = True
        if not new:
            break
    return values, owned


def journey_points(saved):
    """(continent, north, west, level, time) for each step on foot (or as a ghost, or on a boat): flights uncover nothing."""
    ups = [e for e in saved["events"] if e["k"] == "lvl" and e.get("level")]
    up, level = 0, max(1, ups[0]["level"] - 1) if ups else saved["level"]
    for s in saved["segments"]:
        t, n, w = s["t"], s["x"], s["y"]
        steps = [(0, 0, 0)] + [tuple(map(float, x.split(","))) for x in (s["d"].split(";") if s["d"] else []) if x.count(",") == 2]
        for dt, dx, dy in steps:
            t += dt; n += dx; w += dy
            while up < len(ups) and ups[up]["t"] <= t:
                level = ups[up]["level"]; up += 1
            if s["m"] != "t":
                yield s["c"], n, w, level, t


def explored(saved):
    """Each area's first time (and its parents': a subzone's zone is entered with it)."""
    parent = {int(r["ID"]): int(r["ParentAreaID"] or 0) for r in T.table("AreaTable")}
    first, last = {}, None
    for c, n, w, level, when in journey_points(saved):
        if c not in T.CONTINENTS:
            continue
        a = area_at(c, n, w)
        if a == last:
            continue
        last = a
        while a and first.get(a, INF) > when:
            first[a] = when; a = parent.get(a, 0)
    return first


if __name__ == "__main__":
    w = json.loads(Path(sys.argv[2]).read_text()); lean = w["lean"]; up = heights(sys.argv[1], lean)
    k = lean["steps"] // STEPS; up = up[:up.shape[0] // k * k, :up.shape[1] // k * k].reshape(up.shape[0] // k, k, -1, k).mean((1, 3)); h, wide = up.shape
    saved = json.loads(Path(sys.argv[3]).read_text()); first = {} if PIECES else explored(saved)
    # (FOG_PIECES: a discovery's "time" is its own number, only to keep them apart, and the zones' come before all; each one's
    # key, what Smooth Map asks the game about, goes to fog-pieces.json)
    piece_keys, zone_keys = [], []
    print("areas found:", len(first))
    Lt = np.full((h, wide), INF); Lid = np.full((h, wide), NEVER_FOUND, np.int32)      # each spot's discovery: when, and which
    Bt = np.full((h, wide), INF); Bid = np.full((h, wide), NEVER, np.int32)            # its zone's
    G = np.zeros((h, wide), np.float32); Z = np.zeros((h, wide), np.uint8)
    found_t, zone_t = [], []
    art = {r["UiMapID"]: r["UiMapArtID"] for r in T.table("UiMapXMapArt") if r["PhaseID"] == "0"}
    layer = {r["UiMapArtStyleID"]: r for r in T.table("UiMapArtStyleLayer")}
    style = {r["ID"]: r["UiMapArtStyleID"] for r in T.table("UiMapArt")}
    overlays = T.table("WorldMapOverlay"); pieces = T.table("WorldMapOverlayTile")
    assign = {(a["UiMapID"], a["MapID"]): a for a in T.table("UiMapAssignment") if a["OrderIndex"] == "0"}
    gy, gx = np.mgrid[0:h, 0:wide]; gx = (gx + .5) / STEPS; gy = (gy + .5) / STEPS
    missing = 0; report = []
    for z in w["zones"]:
        zid, c = str(z["id"]), z["c"]; a = assign.get((zid, str(c)))
        if a is None or art.get(zid) is None:
            continue
        dx, dy = w["continents"][str(c)]["dx"], w["continents"][str(c)]["dy"]
        u0, v0, u1, v1 = (float(a[x]) for x in ("UiMin_0", "UiMin_1", "UiMax_0", "UiMax_1"))
        south, east, north, west = (float(a[f"Region_{i}"]) for i in (0, 1, 3, 4))
        # the zone's rectangle on the grid, and its map's 0 to 1 over it
        x0, x1 = int(((32 - west / T.YARDS) + dx) * STEPS) - 1, int(((32 - east / T.YARDS) + dx) * STEPS) + 2
        y0, y1 = int(((32 - north / T.YARDS) + dy) * STEPS) - 1, int(((32 - south / T.YARDS) + dy) * STEPS) + 2
        x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, wide), min(y1, h)
        if x1 <= x0 or y1 <= y0:
            continue
        sx, sy = gx[y0:y1, x0:x1], gy[y0:y1, x0:x1]
        wy_ = (32 - (sx - dx)) * T.YARDS; nx_ = (32 - (sy - dy)) * T.YARDS
        u = u0 + (west - wy_) / (west - east) * (u1 - u0); v = v0 + (north - nx_) / (north - south) * (v1 - v0)
        lay = layer.get(style.get(art[zid]), {"LayerWidth": "1002", "LayerHeight": "668"})
        W, H = float(lay["LayerWidth"]), float(lay["LayerHeight"])
        px, py = u * W, v * H
        inside = (u >= 0) & (u <= 1) & (v >= 0) & (v <= 1)
        # the zone's own shape, for when it was first entered
        mask = MASKS / f"{zid}.tga"; zone_area = int(a["AreaID"] or 0); shape = np.zeros((y1 - y0, x1 - x0), bool)
        zl = min([first.get(zone_area, INF)] + [first.get(int(o[f"AreaID_{i}"]), INF) for o in overlays if o["UiMapArtID"] == art[zid] for i in range(4) if o[f"AreaID_{i}"] not in ("", "0")])
        if PIECES: zl = -1.
        zn = len(zone_t); zone_t.append(zl); zone_keys.append({"map": int(zid)})
        if mask.exists():
            m = np.asarray(Image.open(mask).convert("RGBA").getchannel("A")).astype(np.float32) / 255
            shape = np.where(inside, m[np.clip((PAD + v * INNER).astype(int), 0, SIZE - 1), np.clip((PAD + u * INNER).astype(int), 0, SIZE - 1)], 0) > .5
            Z[y0:y1, x0:x1] = np.where(shape, 255, Z[y0:y1, x0:x1])
            sooner = shape & (zl <= Bt[y0:y1, x0:x1]) & ((Bid[y0:y1, x0:x1] == NEVER) | (zl < Bt[y0:y1, x0:x1]))
            Bt[y0:y1, x0:x1] = np.where(sooner, zl, Bt[y0:y1, x0:x1]); Bid[y0:y1, x0:x1] = np.where(sooner, zn, Bid[y0:y1, x0:x1])
        found = 0; total = 0; Gz = np.zeros((y1 - y0, x1 - x0), np.float32)
        Ltz = np.full((y1 - y0, x1 - x0), INF); Lidz = np.full((y1 - y0, x1 - x0), NEVER_FOUND, np.int32)
        for o in overlays:
            if o["UiMapArtID"] != art[zid] or o["TextureWidth"] in ("", "0"):
                continue
            ow, oh, ox, oy = (int(o[x]) for x in ("TextureWidth", "TextureHeight", "OffsetX", "OffsetY"))
            mine = [p for p in pieces if p["WorldMapOverlayID"] == o["ID"] and p["LayerIndex"] == "0"]
            if not mine:
                continue
            pic = Image.new("RGBA", ((max(int(p["ColIndex"]) for p in mine) + 1) * 256, (max(int(p["RowIndex"]) for p in mine) + 1) * 256))
            try:
                for p in mine:
                    pic.paste(piece(p["FileDataID"]), (int(p["ColIndex"]) * 256, int(p["RowIndex"]) * 256))
            except Exception as e:
                missing += 1; continue
            alpha = np.asarray(pic.getchannel("A")).astype(np.float32)[:oh, :ow] / 255
            # each grid sample takes the overlay's alpha averaged over the art pixels it covers (some 3 by 3)
            from PIL import ImageFilter
            alpha = np.asarray(Image.fromarray((alpha * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(1))).astype(np.float32) / 255
            lx, ly = (px - ox).astype(int), (py - oy).astype(int)
            on = inside & (lx >= 0) & (ly >= 0) & (lx < alpha.shape[1]) & (ly < alpha.shape[0])
            if not on.any():
                continue
            al = np.where(on, alpha[np.clip(ly, 0, alpha.shape[0] - 1), np.clip(lx, 0, alpha.shape[1] - 1)], 0)
            ot = min([first.get(int(o[f"AreaID_{i}"]), INF) for i in range(4) if o[f"AreaID_{i}"] not in ("", "0")] or [INF])
            if PIECES: ot = float(len(found_t))
            on_ = len(found_t); found_t.append(ot)
            piece_keys.append({"map": int(zid), "file": int(min(mine, key=lambda p: (int(p["RowIndex"]), int(p["ColIndex"])))["FileDataID"])})
            total += 1; found += ot < INF
            Gz = np.maximum(Gz, al)
            take = (al > .5) & ((ot < Ltz) | ((Lidz == NEVER_FOUND)))
            Ltz = np.where(take, ot, Ltz); Lidz = np.where(take, on_, Lidz)
        # The game leaves land no overlay covers drawn as it is, seen or not: here it is tied to the zone's nearest
        # overlay, and uncovered with it, so nothing of a zone shows before it is found
        if total:
            owned = Gz > .5
            (Ltz, Lidz), got = grow([Ltz, Lidz], owned, shape & ~owned, 400)
            Gz = np.where(got & ~owned, 1., Gz)
        G[y0:y1, x0:x1] = np.maximum(G[y0:y1, x0:x1], Gz)
        take = (Gz > .5) & ((Ltz < Lt[y0:y1, x0:x1]) | (Lid[y0:y1, x0:x1] == NEVER_FOUND))
        Lt[y0:y1, x0:x1] = np.where(take, Ltz, Lt[y0:y1, x0:x1]); Lid[y0:y1, x0:x1] = np.where(take, Lidz, Lid[y0:y1, x0:x1])
        report.append((z["name"], found, total, zl < INF))
    for r in report:
        print(f"  {r[0]}: {r[1]} of {r[2]} areas uncovered{'' if r[3] else ', never entered'}")
    # Land outside every zone's shape (the coarse masks miss cliffs on the coast, and the unplayable land between zones
    # is no zone's at all) goes with the nearest zone's nearest overlay: so the fog has no holes
    # (the sea is the low ground joined to the open ocean: low land walled in, Thousand Needles, Un'Goro's floor, the
    # Barrens' sinks, is land, and was holes in the fog while it counted as water)
    dry = ~open_sea(up)
    (Lt, Lid, Bt, Bid), got = grow([Lt, Lid, Bt, Bid], G > .5, dry & (Z == 0) & (G <= .5), 80 * STEPS)
    new = got & (G <= .5); G = np.where(new, 1., G); Z = np.where(new, 255, Z).astype(np.uint8)
    print("land tied to the nearest zone:", int(new.sum()), "samples")
    # (however far: the unplayable land south of Silithus and west of Silverpine too; and islets go with the nearest
    # zone across the water, up to four tiles off: farther out, see below)
    (Li, Lidi, Bi, Bidi), got = grow([Lt, Lid, Bt, Bid], G > .5, np.ones_like(dry), 4 * STEPS)
    new = got & (G <= .5) & dry
    Lt, Lid, Bt, Bid = (np.where(new, a_, b_) for a_, b_ in ((Li, Lt), (Lidi, Lid), (Bi, Bt), (Bidi, Bid)))
    G = np.where(new, 1., G); Z = np.where(new, 255, Z).astype(np.uint8)
    print("islets tied to the nearest zone:", int(new.sum()), "samples")
    # an isle no zone's map covers, Zephras Isle (continent 2991, drawn in the sea), is hidden whole until the first
    # step on it
    rest = dry & (G <= .5) & (Z == 0)
    zt = float(len(found_t)) if PIECES else min((t for c, n, w_, lv, t in journey_points(saved) if c == 2991), default=INF)
    piece_keys.append({"isle": 2991})
    Lt = np.where(rest, zt, Lt); Lid = np.where(rest, len(found_t), Lid); found_t.append(zt); G = np.where(rest, 1., G)
    print("isles of their own:", int(rest.sum()), "samples", "never set foot on" if zt == INF else "")
    # and the sea a tile out from a hidden coast is hidden with it, so the fog's ragged edge never eats into the shore
    # (the looks that draw only on land keep the sea clear by their own picture)
    held = (G > .5) | (Z > 0)
    (Lt, Lid, Bt, Bid, Gs, Zs), got = grow([Lt, Lid, Bt, Bid, G, Z], held & dry, ~dry & ~held, STEPS)
    new = got & ~held & ~dry; G = np.where(new, Gs, G); Z = np.where(new, Zs, Z).astype(np.uint8)
    print("sea held by its coast:", int(new.sum()), "samples")
    # a spot an overlay covers in part is hidden whole until found (by half, the fog's ragged edge broke into specks
    # there, on Teldrassil's cliffs most): the fog's softness is the shader's own
    G = np.where(G > .1, 1., G)
    if missing:
        print("overlays still to download:", missing)
    # Beyond the game's own rule: the land about each step on foot is uncovered as it is walked, some 60 yards round it,
    # or a road walked lies under the fog where the step was in an area other than the overlay's picture's own
    if not (os.environ.get("FOG_GAME_ONLY") or PIECES):
        # (each stretch of WALK_BUCKET seconds is one discovery, uncovered at its first step)
        cs = {int(k): v for k, v in w["continents"].items()}; xs, ys, ts = [], [], []
        for c, n, wst, level, when in journey_points(saved):
            if c in cs:
                xs.append(((32 - wst / T.YARDS) + cs[c]["dx"]) * STEPS); ys.append(((32 - n / T.YARDS) + cs[c]["dy"]) * STEPS); ts.append(when)
        xs, ys, ts = np.array(xs).astype(int), np.array(ys).astype(int), np.array(ts, np.float64)
        bucket = ((ts - ts.min()) // WALK_BUCKET).astype(np.int64); keys, first_of = np.unique(bucket, return_index=True)
        if len(found_t) + len(keys) >= NEVER_FOUND:
            sys.exit(f"too many discoveries ({len(found_t)} + {len(keys)}): raise WALK_BUCKET")
        ids = len(found_t) + np.searchsorted(keys, bucket); found_t += [float(ts[i]) for i in first_of]
        bt = ts[first_of][np.searchsorted(keys, bucket)]
        order = np.argsort(-bt)                       # the latest first, so the earliest stamped last wins
        xs, ys, ids, bt = xs[order], ys[order], ids[order], bt[order]
        r = 4
        for oy in range(-r, r + 1):
            for ox in range(-r, r + 1):
                if ox * ox + oy * oy <= r * r:
                    qx, qy = np.clip(xs + ox, 0, wide - 1), np.clip(ys + oy, 0, h - 1)
                    sooner = bt < Lt[qy, qx]
                    Lt[qy[sooner], qx[sooner]] = bt[sooner]; Lid[qy[sooner], qx[sooner]] = ids[sooner]
    # Tidied, so the fog leaves no stragglers at any moment: each spot's time of uncovering (its overlay's or its road's,
    # or its zone's entry if that is later) is closed, then opened, over a disc half a tile across, among the land the
    # fog hides. A strip or pocket uncovered sooner than all round it waits for them; a scrap left hidden after them goes
    # with them. Done on the times, the mask is as tidy at every moment of the replay, and each spot takes the discovery
    # whose time it took: the zones' entries are discoveries too, so the zone's own shape no longer hides by itself.
    if len(found_t) + len(zone_t) >= NEVER_FOUND:
        sys.exit(f"too many discoveries ({len(found_t)} + {len(zone_t)} zones): raise WALK_BUCKET")
    hideable = (G > .5) | (Z >= 128)
    coverT = np.where(G > .5, Lt, -INF); zoneT = np.where((Z >= 128) & (Bid < NEVER), Bt, -INF)      # (land tied to a zone has its shape but not always its number: it goes by its overlay alone)
    At = np.maximum(coverT, zoneT); Ai = np.where(coverT >= zoneT, Lid, len(found_t) + np.minimum(Bid, len(zone_t) - 1))
    found_t += zone_t; piece_keys += zone_keys
    At, Ai = tidy(At, Ai, hideable, TIDY)
    Lt = np.where(hideable, At, Lt); Lid = np.where(hideable, Ai, Lid)
    G = np.where(hideable, 1., G); Z = np.where(hideable, 0, Z).astype(np.uint8); Bid = np.where(hideable, NEVER, Bid)
    folder = Path(sys.argv[4]); folder.mkdir(parents=True, exist_ok=True)
    Lid = np.where(np.isinf(Lt), NEVER_FOUND, Lid); Bid = np.where(np.isinf(Bt), NEVER, Bid)
    cover = (np.clip(G, 0, 1) * 63 + .5).astype(np.int32)
    flat = np.stack([Lid & 255, (cover << 2) | (Lid >> 8), Bid, Z], -1).astype(np.uint8)
    events = {"found": [t if t < INF else -1 for t in found_t], "zones": [t if t < INF else -1 for t in zone_t]}
    (Path(sys.argv[4]) / "fog-events.json").parent.mkdir(parents=True, exist_ok=True)
    (Path(sys.argv[4]) / "fog-events.json").write_text(json.dumps(events, separators=(",", ":")))
    if PIECES:
        (Path(sys.argv[4]) / "fog-pieces.json").write_text(json.dumps({"keys": piece_keys}, separators=(",", ":")))
    print("discoveries:", len(found_t), "found,", len(zone_t), "zones")
    Image.fromarray(flat).save(folder / "fog-flat.png")
    # laid onto the leaning page from the north, as mists.py lays its own: the nearest sample, so levels are never mixed
    tall = int(h * lean["cos"]) + 1; out = np.zeros((tall, wide, 4), np.uint8); out[..., 0] = NEVER_FOUND & 255; out[..., 1] = NEVER_FOUND >> 8; out[..., 2] = NEVER
    cols = np.arange(wide); there = np.zeros((tall, wide), bool); fine = 4; zed = np.zeros((tall, wide), np.float32)
    for r in range((h - 1) * fine):
        j, f = divmod(r, fine); f /= fine; zz = up[j] * (1 - f) + up[j + 1] * f
        vv = np.clip((j + f - zz * lean["rise"] * STEPS) * lean["cos"], 0, tall - 1.001).astype(int); src = j if f < .5 else j + 1
        out[vv, cols] = flat[src, cols]; zed[vv, cols] = zz; there[vv, cols] = True
    for r in range(1, tall):                          # a cliff's face is of what stands on top of it
        out[r] = np.where(there[r][:, None], out[r], out[r - 1]); zed[r] = np.where(there[r], zed[r], zed[r - 1])
    Image.fromarray(out).save(folder / "fog.webp", lossless=True, exact=True, method=6)      # (exact: what lies under alpha 0 is kept)
    # the land under the fog, for its shapes: R the slopes lit from the north-west, G how far a spot stands over the land
    # about it (128 level with it; ridges over, hollows under), B its height, A land (255) or water (0)
    import look
    sea = zed <= 0; z = np.maximum(zed, 0)
    gyz, gxz = np.gradient(look.blur(z, 1.2)); yards = T.YARDS / STEPS
    nx, ny = -gxz / yards * 2.2, -gyz / yards * 2.2 / lean["cos"]; lit = (nx * -.6 + ny * -.6 + 1) / np.sqrt(nx * nx + ny * ny + 1)
    shade = np.clip(.5 + (lit - .85) * 1.6, 0, 1); shade[sea] = .55
    # (softened: on the leaning page a cliff's face copies what stands on top of it, a step the fog's edge showed)
    stand = np.clip(128 + look.blur(z - np.maximum(look.blur(z, 10), look.blur(z, 30)), 1.8) * .9, 0, 255)
    dry = np.clip(look.blur((~sea).astype(np.float32), 1.0), 0, 1)
    land = np.stack([shade * 255, stand, np.clip(z / 4, 0, 255), dry * 255], -1).astype(np.uint8)
    Image.fromarray(land).save(folder / "fog-land.webp", lossless=True, exact=True, method=6)      # (lossless: the fog's edge round the peaks followed the blocks of a lossy one)
    print("fog:", (wide, tall), "px,", round((folder / "fog.webp").stat().st_size / 1e3), "kB;",
          "land", round((folder / "fog-land.webp").stat().st_size / 1e3), "kB")
