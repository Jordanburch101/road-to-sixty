"""The towns and places the game names on its own maps, for the site's lettering on the relief (packages/map/src/names.ts).
listed() gives {text, kind, c, x, y}: kind town or place, x and y the world's yards north and west. From AreaPOI, the
marks of its world map, and TaxiNodes, whose flight masters stand in towns the first does not have (Forever's new ones)."""
import re
import adt

TOWN, PLACE, CITY = ("5", "1", "3"), ("4",), ("29",)              # AreaPOI's Flags
NOT_TOWNS = re.compile(r"^(transport|generic|quest path|zz|programmer|naxxramas|southshore ferry|fishing village|eastern plaguelands|moonglade)|tower,|^northshire abbey", re.I)
NOT_PLACES = ("Dun Mandarr", "Valgan's Field", "Ivar's Patch", "Beggar's Haunt")       # names for a spot nobody goes by
NAMED = {"Grom'gol": "Grom'gol Base Camp", "Crossroads": "The Crossroads", "Theramore": "Theramore Isle", "Feathermoon": "Feathermoon Stronghold"}


def listed(continents=("0", "1", "2991")):
    out, cities = [], []
    for p in adt.tiles.table("AreaPOI"):
        kind = "town" if p["Flags"] in TOWN else "place" if p["Flags"] in PLACE else ""
        if p["ContinentID"] not in continents:
            continue
        at = dict(c=int(p["ContinentID"]), x=round(float(p["Pos_0"])), y=round(float(p["Pos_1"])))
        if p["Flags"] in CITY:
            cities.append(at)
        elif kind and not p["Description_lang"] and p["Name_lang"] not in NOT_PLACES:
            out.append(dict(text=p["Name_lang"], kind=kind, **at))
    near = lambda a, b, yards: a["c"] == b["c"] and (a["x"] - b["x"]) ** 2 + (a["y"] - b["y"]) ** 2 < yards ** 2
    for t in adt.tiles.table("TaxiNodes"):
        name = t["Name_lang"].split(",")[0].strip(); name = NAMED.get(name, name)
        if t["ContinentID"] not in continents or NOT_TOWNS.search(t["Name_lang"]):
            continue
        at = dict(c=int(t["ContinentID"]), x=round(float(t["Pos_0"])), y=round(float(t["Pos_1"])))
        if any(near(at, c, 900) for c in cities):                  # (a city has its own name)
            continue
        same = next((p for p in out if p["text"] == name), None)
        if same:
            same["kind"] = "town"                                   # with a flight master it is one, whatever the marks say
        elif not any(near(at, p, 120) for p in out if p["kind"] == "town"):
            out.append(dict(text=name, kind="town", **at))
    seen, one = [], []
    for p in sorted(out, key=lambda p: p["kind"] != "town"):       # a name twice near by is one
        if not any(p["text"] == q["text"] and near(p, q, 1500) for q in one):
            one.append(p)
    return one


if __name__ == "__main__":
    for p in listed():
        print(p)
