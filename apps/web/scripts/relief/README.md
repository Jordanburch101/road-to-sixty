# Relief

The world map's ground drawn from the game's own data, with our own code: the terrain files' heights and water
(`adt.py`, read from wago.tools through `../map-tiles.py`), the game's minimap art for colour, and our own fill for
land outside every zone (`playable.py`, from the addon's ZoneMasks), where the game left only placeholder paint.

| File | Role |
|---|---|
| adt.py | reads root ADTs: heights, water, liquid kinds |
| tilesrc.py | a tile's or block's heights, water, kinds and minimap |
| bounds.py | made-up land beyond the tiles; placeholder and seam detection; sea floor as sea |
| playable.py | where land is playable: the union of the zone masks |
| engine.py | unplayable land: the mask (`wild_mask`), the fill, and tiles drawn with it |
| synth.py | the terrain engine: noise, erosion, our grown land (`grow`), its colour (`paint_unified`) |
| look.py, look3.py, model2.json | the painted look in numpy (the older renderer) |
| quilt.py | the older placeholder mask |
| blend_prep.py, blend_render.py, blend_compare.py, blend_block.py, preset.json | the Blender renderer |
| wmowater.py | water the game keeps inside its buildings (a WMO group's MLIQ: Stormwind's canals) added to the block's own water |
| fine.py | the game's full terrain detail (all 145 heights a chunk) where the land is the game's |
| hires.py | colour at high resolution from wow.export's baked ground textures |
| glow.py | ground that gives out light (Dalaran's purple ring), found by colour in the places preset.json's `glow_places` lists, as a mask and a string of lights for blend_render.py |
| wmo.py | our own reader of buildings (WMO) and their placements; wow.export's models are used instead when given |
| finish.py | after Blender: a light soft focus and a warm grade |
| unfinished.py | ground the game left unfinished under a building: the flat pit behind Stormwind's wall, sixty yards under the keep's rooms, filled to their floors and made a lawn of the block's own grass, the hills round it kept off the rooms. And the pit south of the city, round the Mage Quarter and the Park, raised to the foot of the walls, over the crypt that stood open in it. scatter.py plants both (grove.png, filled.npy) |
| stormwind.py | Stormwind Keep's outside, which the game never finished: Mists' keep taken apart and stood over Forever's own rooms, piece by piece (`PIECES`), with roofs of our own in its tiles. And the city's roofs, open at the back in the game: Mists' districts laid over Forever's (`DISTRICTS`), and in the Park, which Mists burnt, the houses' own fronts stood behind them once more (`ARCS`, `HIPS`, `ROOMS`). It all goes into the city's own model in the export, as groups named `castle_...` and `roofs_...`, so everything that draws Stormwind draws them, and opened.py lifts them off the rooms. Run it once after an export: `blender -b -P stormwind.py -- <21138_set0.obj> <Mists' sw_keep_set0.obj>`. Export another game to a folder of its own: the two share file names |
| scatter.py | trees and rocks for our filled land: the game's own models, each from those the nearest game land uses; woods with glades on gentle ground, rocks on the steep; small trees on the ground unfinished.py filled (fill_ModelPlacementInformation.csv, blend_render's extra_csv) |
| filltex.py | our filled land painted with the neighbouring zone's own ground textures (each tile's tex0 layers): flat, a second flat, rock on the steep |
| continent.py, viewer.html | both continents, block by block, into one tile pyramid (each block rendered as its own continent, the sea between them made up; `--relay` lays finished blocks in again without rendering), `RELIEF_DETAIL=1` draws what stands in buildings and on ships too, as the close-ups do, `RELIEF_TREES=1` the game's own trees (`bushes`: only its bushes, ferns, cactus, crops and the like, no trees); `--share 1-0-2991` lets several runs take blocks from one list, and a map begun as a copy of a coarser one keeps it round the blocks done so far (the viewer's New map, `sharp/`); the viewer pans and zooms it and fills in as blocks finish |
| deepsea.py | the open sea made deeper as finished blocks are laid, without rendering: `RELIEF_SEA=r,g,b` with `continent.py ... --relay`, into `deep/` in the map's folder to try it (the viewer shows `sharp/` if there is one, else `deep/`, else the map's own). `--cities` with city.py's work folder gives the uncut close-ups the same sea, after the map is laid or a city rendered. Also turns the flat grey sea of older blocks into it |
| islesea.py, islemist.py | Zephras Isle, which the game hangs in empty space: a sea put under it, and the still fog on the sea all round it, laid over finished blocks |
| islefog.py, islefog.js, islefog.html | the mist moving over that fog in the browser, drawn by a WebGL shader: pouring off the cliffs and drifting out. islefog.py makes the two small pictures it needs (the isle's height and fog, and the way mist runs down each slope); run it again when the isle's blocks change. The page (`fog/`) has its controls; viewer.html shows it on the map |
| cont.py | which continent a step works on (`RELIEF_CONTINENT`: 0 Eastern Kingdoms, 1 Kalimdor, 2991 Zephras Isle), its export folder and grid offset; continent.py sets it for each block |
| notes_server.py, notes.py | notes on a continent render: the server (this machine only) serves the viewer and keeps notes.json, painted areas with what needs changing; notes.py lists them, finds their blocks, crops before and after pictures and answers them |
| notes_move.py | moves painted notes when the picture's corner moves (backing up notes.json first), as when Kalimdor joined the picture |
| city.py, citylight.py | each city's own sharper picture for the viewer to show close up. Ironforge and the Undercity are cut away: ceilings and near walls taken out, the rest cut level over the main floor, the walls given thickness, what lies deep drawn up under its opening, lit by the light the game bakes into the model (citylight.py reads it), on a slab of rock; the other cities as the map renders them, opened (a spire, roofs, the trees over them taken off) and drawn only where something was taken, what was taken still casting its shadow, so nothing else changes on the map. `cities.js` places them |
| water.py, seaflow.js | the viewer's moving water (Water button, W): water.py makes small tiles of how far each spot is from the shore, how deep and what liquid (`python water.py <relief_world>/water <finished blocks' folders, best first>`; a run after more blocks finish takes only what changed), seaflow.js draws waves, surf and glints from them over the map. Round Zephras Isle it runs in under islefog.js's mist, which drives it outwards (each has its own canvas; the water paints the plain sea the mist needs under it). Copy seaflow.js to `<relief_world>/water/` and viewer.html to `<relief_world>/index.html` after a change |
| whirl.js, whirl.py | the Maelstrom in the viewer's moving water (Maelstrom button, M): seaflow.js turns its waves in towards the eye and calls whirl.js to draw the funnel (`risen`, 0 to 1, is how far it has opened out of calm sea; the page moves it on) after its tiles, with the same live waves wound down the throat, foam, banks of mist made as Zephras Isle's is, and lightning (`WHIRL` is its place and size, `WHIRL_LOOK` its look). `python whirl.py <relief_world>/whirl` makes its two foam pictures from the game's; copy whirl.js there too after a change |
| redress.py | ground the game left as plain dirt because nobody walks there (the back of Teldrassil's rim, its cliffs), given patches of the finished ground beside it: bark where steep, grass and rock where gentle; the dirt, the grounds and the tiles are preset.json's `redress` |
| far.py | the high land beyond a block whose shadow reaches into it (Teldrassil's crosses five tiles of sea), stood in the scene unseen; `--list` names the blocks such shadows reach |
| flame_sim.py, flames/ | the fire at every campfire, brazier and torch: burning gas simulated in Blender once, drawn from the map's angle into four see-through pictures, which blend_render.py stands facing the camera with a warm light over each |
| leafless.py | the game's trees with their leaves off (`RELIEF_TREES=bare`), for the blighted zones: their own shapes and places, bare boughs on their cards; the forests we plant keep theirs |
| caves.json, caves.py | every mine, cave, crypt and hive of the map (300 or so) and what city.py needs to know to draw it. `cave-<uid>-in` is what is shown: its rooms cut nine yards over their own floors, with the rock round them. `cave-<uid>` is its hill dug down, needed once, for where its own mouth stands on the map (`city_gone.png`). `px` 4096 for the small dens, `whole` cuts a room into the mouth that stands before it, `closed` leaves one off the map (those under the sea) |
| cavepit.py | the rock a cave lies in, built round its rooms in the same scene, so that one light falls on both: crags, ledges, a kerb round the rooms and a broken edge. Not as deep as its hill: a hundred yards of wall is all one would see from the leaning view |
| cavelay.py | a cave as rendered, laid for the map: graded, dim floors lifted, its mouth left as the map has it, the turf bent over the hole's edge. `city.py WORK MAP cave-<uid>-in --try`, then `cavelay.py WORK MAP HILLS cave-<uid>`: half a minute a cave |
| cavepack.py | the caves as the website takes them: a picture each, its rooms alone for the night, and `caves.json` with where they lie |
| ways.py | where a light goes in as a cave or a dug-out city opens, and which of a city's picture is rooms (`ways.json`, `cities/<name>-way.webp`): after cavepack.py |
| gpu.py | one Blender at a time: a lock continent.py and city.py hold while they render |
| relief.py, relief_test.py | the one command for all of it: `relief.py status`, `add` (a block, a note's blocks, a cut-away, a join, the water, the pack), `start` a runner that outlives the terminal. Jobs run one at a time and are carried on after a crash; a block remembers what it was made from, so one whose look or notes have changed since is named by `status`. Where things are on this PC is in relief.local.json, which git ignores |
| webpack.py | the map for the web: every tile as WebP in one PMTiles file, which blocks.py cuts up for the site, and the close-ups in pieces. It reads the viewer's map and leaves it as it is |
| webworld.py | what the site's own map pages need to draw on the relief: the ground's heights, as the picture leans, relief.json (what there is and where), and a copy of the viewer's moving water and mist (their pictures as lossless WebP, a third smaller) and the packed close-ups. `relief.py add pack` runs both |
| blocks.py | the packed tiles, untouched, in the small files the site is sent: 4 by 4 tiles each, the first levels in one. Its header says why and has the format. webworld.py runs it |
| glows.py | the colour of each of the game's own lights: those a map sets down by hand (its _lgt.wdt) and those its models carry; lights.py gives them to the lamps and adds the ones no lamp of ours stands by |
| lights.py | for the map's night: every lamp, torch, campfire and wisp the game places, in the open and in its buildings, where each stands in the leaning picture (and those inside a city that opens, lit when it does); chimney smoke; and how the ground slopes, for the moon to fall on. Written as lamps-2.json (a new name when its form changes, as browsers keep it a month); webworld.py runs it |
| roofs.py | for lights.py: which lamps a building's roof or walls hide from the eye, told from the models, and where their light comes out by a door. Without it candles shone through the roof over them |
| opened.py | the cities city.py draws and how each is opened: which of its model's pieces, cut at what height. lights.py reads it too, for the rooms whose lamps show |
| floors.py | every floor that lies under the land, from the game's building models (mountain halls, cities, mines): the site tells by them whether a road went over a mountain or through it. webworld.py runs it |
| streets.py | how high the streets of Stormwind and Orgrimmar lie, which stand on floors of their own over the land: roads there are drawn by these, not by the land. webworld.py runs it |
| mists.py | where mist, ash and plague haze lie over the world, in the low ground by the land's own heights, and the pattern mist and clouds are made of: how much a zone has is set by hand in it, a line a zone, the shapes are the game's. webworld.py runs it |
| places.py | the towns and places the site names on the relief, from the game's world map marks (AreaPOI) and flight masters (TaxiNodes). webworld.py runs it |
| fleet.py | the boats and zeppelins of the site's map: their courses and their pictures in 32 headings, from what Smooth Map Assets' scripts make (#295). Run by hand, again after a webworld.py that emptied relief-live |
| flyers.py | the gryphons, wyverns, hippogryphs and bats on the site's map: the game's own flight paths, with where a roof or a hill hides them, and each creature as it flaps and glides, point by point, for the graphics card to draw; and those that go round one place by a path of ours (`ROUNDS`): Onyxia over her lair, and Un'Goro's devilsaws on foot. `python flyers.py TAXI relief-heights.webp relief.json relief-live/flyers`, with TaxiNodes, TaxiPath and TaxiPathNode.csv from wago.tools in TAXI and RELIEF_EXPORT set. Run by hand, as fleet.py is |

Render a piece of the map (Blender 4 or newer, Python with numpy and Pillow):

```
python blend_block.py 57 30 4 3 out/stormwind-north
```

`RELIEF_EXPORT` names a wow.export export (Maps, Export OBJ, with WMO and M2): its ground textures,
buildings and doodads are then used (trees and bushes are left out). `RELIEF_CACHE` names the download cache (default `apps/web/.map-cache`), `RELIEF_BUILD` the game build,
