# The map (packages/map)

The world map in the browser and all that is worked out for it: where a
place in the game lies on it, how journeys are decoded and drawn, the
ground, the moving sea, mist and light, and how the world timeline's files
are written and read. The website uses it, the server writes the nightly
files with it (`./timeline`), and any page that wants the map can. The
modules others may use are the `exports` in `package.json`.

It knows nothing of who shows it: no build settings, no page's elements by
name, nothing from the address bar. A page gives it a canvas, the address
of the art (`base`) and, for the timeline, of the nightly files. Text,
buttons and panels are the page's own (`apps/web/src/map/`).

## Layout

- Plain functions, tested, with no drawing: `journey.ts` (one saved
  journey, and `toGrid`, `toFlat` and `leant`: where a place lies),
  `crowd.ts`'s top (the timeline's trails decoded), `timeline.ts` (those
  files written; the server and the trial data's scripts use it),
  `patches.ts` (the detail, loaded for what is in view once zoomed in),
  `rides.ts`, `under.ts`, `sky.ts` (the servers' clock, US time for every
  realm) and `pace.ts`.
- `ground.ts` opens the world: our own relief, whose files
  `apps/web/scripts/relief/` makes (`webpack.py`, `webworld.py`). `tiles.ts`
  reads its tiles out of small files of 4 by 4 (`blocks.py`), `pictures.ts`
  keeps them. `openLand` gives the land before its heights are there.
- `stage.ts` is the world on screen (camera, ground, names, what moves) and
  draws a `Layer`: `view.ts` for one journey, `crowd.ts` for everyone (with
  `worn.ts` for the roads worn so far, a world picture and a sharp sheet
  close up, and `ding.ts` for the level-ups). `veil.ts` holds a layer back
  until it is all there, then fades it in. A picture the map can draw
  without a zoom belongs in `prepare()`, or it pops in.
- `living.ts` lays what moves over the ground: the relief viewer's own sea,
  Maelstrom and mist, loaded as they are, and the cities that open under
  the pointer. Stormwind opens a quarter at a time: each is a place of its own in
  `cities-2.json` ("stormwind keep") with an `outline` it opens in (`outline.ts`), and the row marked
  `closer` is the city closed, sharper than the map's tiles, drawn under them once the view is closer
  than those hold (`SHARPER`). The mines and caves open the same way (`caves.json`, made by
  `scripts/relief/cavepack.py`), fetched one by one as the pointer or a road comes to
  them; by night a cave's rooms lie over the night (`WITHIN`), as light as by day.
  Each opens by a light that goes in at its gate and runs through its rooms
  (`reveal.ts`, Jordan's choice of three; `ways-2.json` has the gates and the cities' rooms), and
  while it does nothing else is drawn over a map at rest: the roads are worked on for seconds after
  each move, and held it up. Time it in real Chrome: the headless shell draws the roads many times slower. `night.ts` is the light over all of it: the sky by the hour,
  the moon on the slopes, and the game's own lamps (each in its own colours, from the game), fires and
  chimney smoke. The light has no jump at any hour (tested), and `easing.ts`
  brings it in softly when it is chosen or the clock runs. `mists.ts` lays mist in the low ground of the lands that
  have it, and clouds as thin as it. There is no rain, snow or storm, and
  no waterfall drawn by a shader, by choice.
- `fog.ts` is the fog of war over the land a journey has not uncovered (#373, a prototype on the dev page):
  drawn in the mists' pass (`FOG_DECL`), from a mask worked out at its own size each frame (`MASK_F`, in
  `night.ts`) out of `scripts/relief/fog.py`'s files. Jordan's pick is look 12, the sepia print: the map's own
  picture filtered into an old print on aged paper (`scripts/relief/parchfx.py`), over the land only, the
  map's sea round it, burned away with an ember edge as the replay passes each discovery. The other looks
  are trials, kept for now; the inked map (11) by his word.
- `flyers.ts` draws the gryphons, wyverns, hippogryphs and bats on the
  game's flight paths: its creatures in WebGL 2, on a canvas over the
  boats', at every frame while the map rests (the sea is drawn half as
  often). They go by a timetable of ours, ten to a continent (`rotas`: all its
  flights end to end, each from where the last came down), and by
  `scripts/relief/flyers.py` go behind roofs and hills. They are drawn larger
  than life, but small where a path goes in at a gate or an arch (`mouths`). Onyxia flies round her lair the same way
  (`rounds.json`), as does Nefarian about Blackrock Mountain: where he is north of the peak a mask of the mountain (`veil`, made
  from the land's heights by the same script) hides him, but for what stands above it. Un'Goro's devilsaws walk: their steps go by the
  ground they cover, or their feet would slide, and they keep one size on the land at every zoom. The Ships and flights switch is theirs too
- `lifts.ts` moves the lifts of Thunder Bluff and Thousand Needles, on the game's own timing. The cars are not in
  the map's picture (the towers are); a mask over each one's whole way hides it behind the pole, a mesa or a roof.
  Files in `relief-live/lifts/`, from Smooth Map Assets' `lifts.py`; Smooth Map's `Lifts.lua` does the same: change
  both. The Ships and flights switch is theirs too.
- `birds.ts` has the gulls over Stormwind's harbour, each on the round the game's own gull flies, and a loose flock of them round the city,
  on a canvas under the mist and the night. Only there, by Jordan's choice: the game's other birds were on the map for an evening and
  taken off. The file (`relief-live/birds/gulls.json`, `scripts/relief/birds.py`) is only asked for once Stormwind is close enough. The
  Ships and flights switch is theirs too.
- `wells.ts` is the moonwells' glow, breathing slowly, on a canvas over the night. Its files
  (`relief-live/wells/`, `scripts/relief/wells.py`) hold only the water that is seen: make them again when what
  stands over a well changes.
- `fleet.ts` has the boats, zeppelins and Zephras Isle's skyships: each on the game's own course, by a
  timetable of ours, as the game tells nobody where one is, with
  what a page says of them (`stage.fleet.at`). The signs where they stop are
  for the addon's map only, by choice. The Smooth Map addon's `Fleet.lua` (#295)
  keeps the same timetable: change both. The sea has their waves in its own
  shader (`seaflow.js`'s `stirred`, told of each boat before it draws); the
  wake's picture is only for where no sea is drawn. By night their lamps and
  windows are a second picture (`<kind>_<heading>_lit.webp`) on a canvas over the
  night, and `lamps()` gives `night.ts` the light they throw round them. The
  skyships float on mist and leave a trail of it (`wisps.ts`): each wisp of the
  trail hangs where it was left. They don't show from far
  off, nor on the home page, and their courses are never drawn as lines, by
  choice.
- `names.ts` letters it (lands and seas, zones, towns, places), as the
  game's painted maps are: spaced capitals in dark ink with a glow. The
  font is the game's, Friz Quadrata (`font.ts`): its file is with the art
  and never in the repo.
- `files.ts` reads the timeline's nightly files, and `reader.ts` does it in
  a worker. `columns.ts` is how the roads in them are written: every
  step in three columns, much smaller zipped than as text.

## Rules that bite

- The ground leans, so a place's spot depends on its height: `toGrid` gives
  it, `toFlat` the spot seen from straight above. Place nothing on the map
  any other way.
- Stormwind and Orgrimmar stand on floors of their own, some 40 yards over the
  land: `streets.json` has their heights, laid over the land's when it loads,
  and no floor under a street counts as under the land.
- A journey has no heights, so `under.ts` works out where a road ran under
  the land (through Blackrock Mountain, in Ironforge, down a mine) from the
  floors the game's buildings have there. It is drawn at that depth,
  faintly, and in full where the city is open: under the pointer, at a tap,
  or by itself while a replay is inside it (`Layer.within`).
- `rides.ts` tells by the pace what was ridden on a boat or a zeppelin,
  which has no line on any map.
- `timeline.ts` holds what the public may see of a journey: a class,
  levels, times and places. Add nothing else to a trail. Raise `FORMAT`
  when what it makes changes, and every trail is made again.
- Everything the map loads must be of a kind Cloudflare keeps by itself
  (`.bin`, `.webp`, `.js`, not `.pmtiles`), and never parts of one large
  file: Chrome asks for those one after another, or keeps none of them.
- A file the page asks for early (a preload) is read with `arrayBuffer()` or
  its stream, never `blob()`: Chrome fails that while the file is still on
  its way. It never shows locally, where files are there at once.
- Draw pictures through `pictures.ts`. Drawn straight from an `<img>` or an
  ImageBitmap, Chrome took 8 ms a picture, against 0.05 ms from a canvas.
  The ground is on a canvas of its own so that the sea and sky can move
  without the roads being drawn again.
- `pace.ts` keeps it smooth: it times the frames and draws the moving
  layers coarser, then less often, then not at all, on a computer that
  can't keep up; between paintings they are slid along with the map.
  A step that was too much is tried again after a calm while, ever more
  seldom.
- A frame of a playing timeline draws the roads' canvas and nothing else: not
  the ground, and the sea at its own rate. No cost may grow with the date: a
  sheet of roads (`worn.ts`) takes over what the last one shows and draws only
  the strips that are new, and while the view rushes (someone followed at
  hours a second) none is begun, as none would be finished.
- What is drawn on a canvas nobody sees is only noted down, and all done when
  it is first laid on another: work meant to be spread over frames has to be
  settled in each (`settle` in `worn.ts`), or it comes as one stall.
- Opening a page must not hold it up: `warm.worker.ts` waits for the
  browser's graphics to start, every canvas is made before the first shader
  is built, shaders are built in the background and asked for each frame
  (one waited for holds the page up for seconds), and pictures go to the
  card only once the shaders that use them are ready.
- `timeline.ts` is checked twice, here and by the server, whose types are
  stricter about lists: keep its `!`s.

## Commands (from packages/map)

```
bun test
bun run typecheck
```
