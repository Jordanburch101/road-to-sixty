"""Dungeons drawn as the caves are (city.py's cut and cavepit.py's pit), for Smooth Map's dungeon maps: each on its own
map (RELIEF_INSTANCE=<map id>:<folder>, map-tiles.py), so known to city.py only while that is set. An entry is its
rooms and pit (<name>-in), as a cave's is; there is no hill to set it into, so its picture is the map.
rect is the rooms' own extent in that map's tiles (x, y, w, h), not the model's box: the Deadmines' cove has a
ceiling shell twice the size of everything under it."""
import os

DUNGEONS = {
    36: dict(name="dungeon-deadmines", folder="deadminesinstance", model="az_deadmines_b_set0.obj", uid=170633,
             rect=[32.58, 30.9, 1.45, 0.76], height=60,
             look=dict(pool_light=0.35, pool_deep=40.0)),          # (the cove: a sea cave, its water darker than a pool's and measured deeper)
    # The Stockade: one building, the map's only one, placed in its WDT at nought (no terrain tiles at all), which is the middle
    # of the map in the tiles' placement: world X is minus the model's x, world Y minus its y. The export's placement list for it
    # is written by hand, as the WDT's (adt_32_32_ModelPlacementInformation.csv, uid 34034 ours).
    # It has no ground for its pit's rock to come from: that is Elwynn's under Stormwind, where it lies (ground).
    34: dict(name="dungeon-stockade", folder="stormwindjail", model="stormwindjail.obj", uid=34034,
             rect=[31.68, 31.60, 0.64, 0.45], height=-30, ground=dict(continent=0, rect=[30.6, 48.0, 1.4, 1.4]),
             look=dict(liquids=0)),        # (no water in it; with no terrain the map's "sea" at nought would flood its entrance)
}


def entries():
    from caves import LOOK
    if not os.environ.get("RELIEF_INSTANCE"):
        return []
    mid = int(os.environ["RELIEF_INSTANCE"].split(":")[0])
    d = DUNGEONS.get(mid)
    if not d:
        return []
    return [dict(name=d["name"] + "-in", cut=True, part=True, pit=d["rect"], rect=d["rect"], height=d["height"], look=dict(LOOK, **d.get("look", {})),
                 px=2048, continent=mid, model=d["model"], uid=d["uid"], **({"ground": d["ground"]} if d.get("ground") else {}))]
