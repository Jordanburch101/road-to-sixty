"""Which continent the relief works on: RELIEF_CONTINENT, map-tiles.py's CONTINENTS key (0 Eastern Kingdoms, the
default, 1 Kalimdor, 2991 Zephras Isle). MAP is its folder in the game and in wow.export's maps/; the grid's tile is the
game's tile plus (DX, DY), as map-tiles.py places it, so the continents share one grid and never overlap. Zephras Isle
is on no world map: map-tiles.py's isle() gives it the spot the addon draws it at (Islands.lua)."""
import os
import adt

ISLE = 2991
if adt.tiles.CONTINENTS[ISLE][2:] == (0, 0):
    adt.tiles.isle()
ID = int(os.environ.get("RELIEF_CONTINENT", "0"))
MAP, _, DX, DY = adt.tiles.CONTINENTS[ID]
