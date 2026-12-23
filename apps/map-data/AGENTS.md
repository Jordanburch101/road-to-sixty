# Relief map data (apps/map-data)

The painted relief map as an addon of its own, for the other addons to draw
on (#283). A proof of concept: not released, and nothing shipped uses it.
Forever loads its BLP textures (seen in game 2026-12-23).
Road to Sixty's `/rts reliefprobe` and `/rts reliefmap` (ReliefProbe.lua,
developer only) are its only users.

## Layout

- `RoadToSixty_Relief/` is the addon folder WoW loads, on demand.
  `Relief.lua` is the shared code (where a game position lands on the
  leaning picture, the ground's height, which textures a view needs); its
  header has the form of the table. `ReliefData.lua` (the table), `Tiles/`
  and `Test/` are built and never committed: the pictures are made from the
  game's art.
- `scripts/build-relief.py` builds those from the renderer's tile pyramid
  and the game's terrain files (usage in its header); `scripts/blp.py` is
  the BLP writer.
- `scripts/preview.py` draws what the probe or the whole journey map would
  show, without the game, by running their own code (`preview.lua`,
  `preview-map.lua`) on stand-in frames (`client.lua`).

## Commands (from apps/map-data)

```
python scripts/build-relief.py <sharp folder> <relief scripts> <download cache>     # after any render: only what changed
python scripts/build-relief.py <the same three> heights tests                       # once, in a new copy
python scripts/blp.py RoadToSixty_Relief/Test/*.blp      # header and blocks checked
python scripts/preview.py out.png 0 -9250 330 0.35       # map, world x, y, zoom
python scripts/preview.py out.png map <download cache> 0 -9464 62 8 battles   # the journey map on the relief
luajit tests/relief_test.lua                             # from apps/addon, where the tests run
```

## Sizes (measured 2026-12-23, DXT1 without mipmaps)

Levels 3 to 7 take 64 MB, level 8 (512 px a game tile) 151 MB for the whole
world. Level 9 (1024 px, as sharp as the website's closest) would be 558 MB
for the world, 103 MB for 250 yards round every town and flight master and
the six cities, 16 MB for the cities alone; `SHARP` in build-relief.py lists
where it is made, now only Stormwind (4 MB).

## Rules that bite

- `Relief.lua` makes no game calls, so the tests and the preview run the
  file the game does.
- A DXT1 block with colour0 not above colour1 has a see-through colour, so
  `blp.py` never writes one that uses it, and `check` fails on it.
- DXT1 can't hold the open sea's colour (17, 43, 60) exactly. The sea behind
  the textures is a texture of ours too (`Tiles/sea.blp`), so the card gives
  it the same shade, or every texture's edge would show.
- The game may be running with this addon linked, so the build puts finished
  files in place one by one and the table last. Keep it so.
- Heights are the terrain's (or the water's). Inside a building or under
  the ground (Orgrimmar's floors, Ironforge, the Undercity) the true height
  isn't known, and the client tells addons no height of the player's.
