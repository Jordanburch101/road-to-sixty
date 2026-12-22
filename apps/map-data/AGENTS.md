# Relief map data (apps/map-data)

The painted relief map as an addon of its own, for the other addons to draw
on (#283). A proof of concept: not released, and nothing shipped uses it.
Road to Sixty's `/rts reliefprobe` and `/rts reliefmap` (ReliefProbe.lua,
developer only) are its only users.

## Layout

- `RoadToSixty_Relief/` is the addon folder WoW loads, on demand.
  `Relief.lua` is the shared code (where a game position lands on the
  leaning picture, the ground's height, which textures a view needs); its
  header has the form of the table. `ReliefData.lua` (the table), `Tiles/`,
  `Tga/` and `Test/` are built and never committed: the pictures are made
  from the game's art.
- `scripts/build-relief.py` builds those from the renderer's tile pyramid
  and the game's terrain files (usage in its header); `scripts/blp.py` is
  the BLP writer.
- `scripts/preview.py` draws what the probe would show, without the game,
  by running the probe's own code (`scripts/preview.lua`).

## Commands (from apps/map-data)

```
python scripts/build-relief.py <sharp folder> <relief scripts> <download cache>
python scripts/blp.py RoadToSixty_Relief/Test/*.blp      # header and blocks checked
python scripts/preview.py out.png 0 -9250 330 0.35       # map, world x, y, zoom
luajit tests/relief_test.lua                             # from apps/addon, where the tests run
```

## Rules that bite

- `Relief.lua` makes no game calls, so the tests and the preview run the
  file the game does.
- A DXT1 block with colour0 not above colour1 has a see-through colour, so
  `blp.py` never writes one that uses it, and `check` fails on it.
- DXT1 can't hold the open sea's colour (17, 43, 60) exactly. The ground
  behind the textures takes the colour theirs decode to (ReliefProbe.lua's
  `SEA`), or every texture's edge would show.
- Heights are the terrain's (or the water's). Inside a building or under
  the ground (Orgrimmar's floors, Ironforge, the Undercity) the true height
  isn't known, and the client tells addons no height of the player's.
