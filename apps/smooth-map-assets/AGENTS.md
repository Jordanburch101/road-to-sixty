# Smooth Map Assets (apps/smooth-map-assets)

The painted relief map's pictures as an addon of their own, for other addons
to draw on (#283): Road to Sixty from 2.0, and Smooth Map. On
CurseForge (project 1905081) since 2026-12-26, private for now. Forever loads its BLP textures (seen in game 2026-12-23).

## Layout

- `SmoothMapAssets/` is the addon folder WoW loads, on demand. It holds no
  code: `Data.lua`, `Living.lua`, `Places.lua`, `Flyers.lua`, `Doors.lua`, `Names.lua`, `Lifts.lua`, `Lies.lua`, `Birds.lua` and `Fog.lua` (the tables), `Tiles/`, `Fog/` and `Test/` are built and never
  committed, as the pictures are made from the game's art. The code that
  reads them is in the addon that draws them (Road to Sixty's `Relief.lua`,
  whose header has the form of the table), so a fix there never makes
  players fetch the pictures again.
- `scripts/build.py` builds those from the renderer's tile pyramid and the
  game's terrain files (usage in its header); `scripts/blp.py` is the BLP
  writer.
- `scripts/living.py` makes what moves on Smooth Map (`Living/` and
  `Living.lua`): waves, where water, lava and mist lie, the Maelstrom, and
  the land as its lamps light it by night, from the website's own data.
  Run `night` again after any run of `build.py` that changed pictures. Its
  `cells` step (5 seconds) lists which parts of each square hold any water,
  lava or mist, so that Smooth Map draws those only: run it again after a
  change of the water, lava or mist.
- `scripts/places.py` makes the places that open (`Places/`, `Places.lua`):
  the caves from the website's renders (`cavelay.py`'s folder), packed on
  sheets, the steps of the light that runs through each place, and where
  their floors lie. Run it after any cave is rendered anew, and after
  `build.py open` for the cities.
- `scripts/flyers.py` draws what flies (`Living/flyers/`, `Flyers.lua`) from
  the website's own creatures and paths. Run it when those change.
  The four that are ridden are drawn a second time, sharper, for the
  character and their group (`near` makes those only). A coat's name draws
  that one only (`nefarian`); the tables and masks are always made.
- `scripts/birds.py` (half a minute) draws the gulls over Stormwind (`Living/birds/`, `Birds.lua`), new in 1.1.0, from the website's
  `relief-live/birds/`: every moment of the round the game's model flies, in 8 headings, at three sizes.
- `scripts/doors.py` lists the dungeons' and raids' entrances (`Doors.lua`)
  from three of the client's tables. Forever's new dungeons aren't placed in
  those: their entrances are in the script, noted by going in. Add new ones
  there.
- `scripts/fog.py` (a minute) cuts the website's sepia print into Smooth Map's fog of war (`Fog/`, `Fog.lua`, #373): a piece
  for each part of the map the game uncovers by itself, its edge smoothed and torn by a noise fixed to the land (the same for
  both sides), packed on 2048 px DXT5 sheets with mipmaps whose edges keep their cover, and which parts border each other.
  Its input is the website's `apps/web/scripts/relief/fog.py` run with `FOG_PIECES=1` (which part each spot is, with the land
  round it, no scrap under half a tile) and its `parchfx.py --print` pictures. Run both again when the land or the zones' maps
  change.
- `scripts/lifts.py` makes the lifts' cars, their masks and how they move,
  for the website too (its `relief-live/lifts/`). Run it again with `masks`
  if the land or the models by a tower are ever drawn otherwise.
- `scripts/lies.py` (a minute) reads from the finished pictures where the
  water, the lava, the lamps' light, the slopes' shade and the mist aren't
  empty (`Lies.lua`), so that Smooth Map paints only there. Run it last,
  after any of `build.py`, `living.py` or a city's `open` has run: a box
  missing is a piece of river or light missing on the map.
- `scripts/names.py` letters every name on the map as the website's
  `names.ts` does (`Living/names.blp`, the same at half the size, and
  `Names.lua`), from the website's `relief.json` and the game's font, which
  is beside its map art. Run it when the names or their look change. The
  test bed's simulator holds few large pictures and blurs these.
- The boats and zeppelins (`living.py`'s `fleet` step) are made in four
  steps before it, each with its usage in its header: `fleet_models.py` (the
  game's models, Zephras Isle's skyships too), `fleet_render.py` (Blender, 32 headings of each,
  and again with `night` for their lamps and windows),
  `fleet_icons.py` (turned to our headings, and a plain wake for the website) and
  `fleet.py` (run `apps/smooth-map/scripts/crossings.py` after it; the courses: the game's `TaxiPathNode` near land, and a way
  found over open sea between the continents). `fleet_wake.mjs` draws the
  waves they make with the website's own sea shader: again when that changes.
- To see it without the game, run the test bed's `relief` scenario with both
  addons (`apps/testbed`).

## Commands (from apps/smooth-map-assets)

```
python scripts/build.py <sharp folder> <relief scripts> <download cache>     # after any render: only what changed
python scripts/build.py <the same three> heights tests                       # once, in a new copy
python scripts/build.py <the same three> open                                # the cities' open views; also floors and flights, see its header
python scripts/living.py <the website's relief-live folder>                 # after build.py and its open step
python scripts/places.py <sharp folder> <relief-live folder> <pits> <wow.export folder> <WMOAreaTable.csv>
python scripts/flyers.py <the website's relief-live folder>
python scripts/birds.py <the website's relief-live folder>
RELIEF_CACHE=<download cache> python scripts/lifts.py <relief-live folder> <wow.export folder> <TransportAnimation.csv> <Blender>
python scripts/lies.py                                      # last of all, whenever any of the above has run
python scripts/names.py <relief.json> <frizqt.ttf> <AreaTable.csv>
python scripts/doors.py <folder with Map.csv, LFGDungeons.csv, ContentTuning.csv>
python scripts/fog.py <folder of the website's fog.py run with FOG_PIECES=1> <folder of its print-west.webp and print-east.webp>
python scripts/blp.py SmoothMapAssets/Test/*.blp      # header and blocks checked
luajit tests/relief_test.lua                             # from apps/addon, where the tests run
```

## Release

The pictures are only on the PC that built them, so it is made there, and
Jordan uploads it on CurseForge's website by hand. Its upload API can't take
it: Cloudflare, in front of it, turns a zip of this size away (767 MB, "413
Payload Too Large", 2026-12-28), and the API has no way to send a file in
parts.

1. Add the version's section to `CHANGELOG.md` here, and merge it.
2. `python scripts/package.py <version>` makes `dist/SmoothMapAssets-<version>.zip`
   (770 MB, two minutes). Make it anew after any of the scripts above has run.
3. Jordan uploads it as a new file of project 1905081: type Release, the
   newest game version of Forever, the version's section as the changelog.

Upload it before the Smooth Map that needs it, and wait for its approval. Its
page's text is `branding/curseforge-smooth-map-assets.md`, pasted by hand.

## Sizes (DXT1 without mipmaps, but for `Fog/`: DXT5 with them)

Level 9 (1024 px a game tile, as sharp as the website's closest) covers the
whole world and is by far the largest: 540 MB. The open cities take 41 MB,
`Places/` 260 (the caves 115, the light through them 146), and `Living/` about 715: the Maelstrom 170,
the night's lights 160, the ships 133, the sea 67, the flyers 113 and the
surf 36. `Fog/` takes 59: 11 sheets.

The Maelstrom is filmed from the website's own first (`scripts/film.mjs`, a
quarter of an hour), and only again when that changes; the sea is worked out
by `scripts/sea.py`, after the website's `seaflow.js`.

## Rules that bite

- Once released, the folder's name, the global `SmoothMapAssets` and the
  table's `format` are what other addons rely on, and players update the two
  apart. A change to the table's form raises FORMAT here and in `Relief.lua`,
  which refuses any other and draws the usual map.
- A DXT1 block with colour0 not above colour1 has a see-through colour, so
  `blp.py` never writes one that uses it, and `check` fails on it.
- DXT1 can't hold the open sea's colour (17, 43, 60) exactly. The sea behind
  the textures is a texture of ours too (`Tiles/sea.blp`), so the card gives
  it the same shade, or every texture's edge would show.
- The game may be running with this addon linked, so the build puts finished
  files in place one by one and the table last. Keep it so.
- Heights are the terrain's (or the water's), but for the cities in `CITIES`,
  which have their floors'. The client tells addons no height of the
  player's, so over the Undercity the city's floor wins over the ruins.
- An open city (`Tiles/open/`) is laid on the map as it was when built: after
  a render of the map or of a close-up, run `open` again.
