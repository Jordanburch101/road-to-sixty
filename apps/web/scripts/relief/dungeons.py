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
                 px=2048, continent=mid, model=d["model"], uid=d["uid"])]
