"""The mines and caves under the map, each cut away as the cities under the ground are (city.py): caves.json lists them."""
import json
from pathlib import Path

# No level cut and nothing drawn up, as in a city of one level: a cave's floor climbs and winds, so its ceilings and near walls go only
# for being turned from the camera
LOOK = dict(level=-4000.0, clip=9000.0, lamp=1500, ambient=0.16, key=0.8, bake=1.1)
_list = Path(__file__).with_name("caves.json")
CAVES = [dict(name=c["id"], continent=c["continent"], model=c["model"], uid=c["uid"], cut=True, part=True, look=LOOK) for c in (json.loads(_list.read_text(encoding="utf-8")) if _list.exists() else [])]
