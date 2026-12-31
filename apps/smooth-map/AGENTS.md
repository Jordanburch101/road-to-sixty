# Smooth Map (apps/smooth-map)

A map addon of its own: the painted relief map in place of the art of the
game's world map (M), with moving water, mist, the Maelstrom, and day and
night by the server's clock. The window, the quest log and all pins stay the
game's and other addons' own; `/sm off` shows the flat map again.
Forever only; on CurseForge since 2026-12-26. Its pictures are Smooth Map Assets'
(`apps/smooth-map-assets`), loaded when the map is first opened.

## Layout (SmoothMap/, in toc order)

| File | Role |
|---|---|
| Core.lua | `SmoothMapDB` (its header has the form), `/sm`, the key binding, and `ns.Part`: each part of a frame's work runs by itself through it, so one that fails doesn't stop the rest (and `/sm report` names it). New work in `Step` or `Apply` goes through it too |
| Look.lua | the look all our windows and panels share, by Jordan's ask: the game's gold window frame (`Frame`, or `PortraitFrameTemplate` for a window), the What's New leather inside (`Leather`), the rod under a header (`Rod`), the game's close button (`Close`) and red buttons; small popups of words take the game's tooltip frame. A new window or panel takes these, never a look of its own |
| Relief.lua | where a world position lands on the picture, which textures a view needs. Road to Sixty's file, letter for letter: change both, the test holds them alike |
| Decks.lua, DeckHeights.lua | how high the bridges, piers and floating islands are, which the assets' heights (land and water) don't have: the character, the group, pins, flight masters and clicks there. Whether the character is on a bridge or under it goes by how high they were a moment ago; on Zephras Isle always on it. DeckHeights.lua is generated, `scripts/decks.py`: again when the game's land or the assets' heights change |
| OpenMap.lua | the other map addon most players have: one of the two shows at a time (`SmoothMapDB.on`), a button on each leads to the other at the same place. How OpenMap is made to step aside, and which of its inside that needs, is in the header; its settings are never written to, and its window is left to it |
| Sky.lua | the light by the hour (the website's `night.ts`), and the two sizes a repeating pattern is drawn at (no game calls) |
| Lies.lua | where there is anything on a see-through picture, from the assets' table, so that only that is painted |
| Ground.lua | the land's textures, the low sun and moon on its slopes, its lights by night |
| Places.lua | what opens: the cities and every mine and cave, under the pointer or because the character is in it; which place and floor that is, and the light that runs through one as it opens. Stormwind is a place a quarter ("stormwind-keep"), each with the outline it opens in (`line`). While one is open and the fog of war's paper lies on part of it, it is lifted over the paper (`Raise`, `Fog:Over`), as a city's mountain may be of two parts of a zone; one all under paper only if the character is in it, or pointing would show it (test bed `fogcity`) |
| Whirl.lua | the Maelstrom: a film of the website's, in two sizes |
| Flames.lua | close by: flickering flames, chimney smoke |
| Wisps.lua | the mist the skyships float on |
| Icons.lua | what all our own icons share (never other addons' marks): their size (`iconSize`), from how far out they show (`iconsFrom`, 0 for each kind's own distance), a level's colour as the quest log has it, a level range in words. Pictures of them and of their settings: test bed `iconshots` |
| DungeonFacts.lua | each dungeon's and raid's levels (the group finder's, `GroupFinderActivity`) and bosses (`DungeonEncounter`, English only) with their encounter IDs (as `ENCOUNTER_END` gives them), by its map: generated, `scripts/dungeons.py`, from the client's tables. Here, not in the assets' doors, so that a change needs no new Smooth Map Assets |
| Progress.lua | a dungeon's progress (#378): which copy of it a visit is (none has a lockout: the same dungeon again soon, with some of the same group, is the same), which of its bosses died, by encounter ID, by the name in the kill message or by a looted creature's NPC ID (`NPCS`, `FromGuid`), which copy loot says it is (`Copy`), bosses marked by hand (`Toggle`), and the client's format strings as patterns. No game calls (`tests/progress_test.lua`) |
| Runs.lua | the game's side of that: going in and out, `ENCOUNTER_END`, `BOSS_KILL`, the kill message, loot (`GetLootSourceInfo`, readable inside instances; not while stealthed) and resets, into `SmoothMapDB.runs` for each character; the game doesn't say where one is inside, and nothing asks. `Runs.told` are told of each change |
| BossPage.lua | a boss's page in another addon: Dungeon Journal (ExehnTV's ForeverDungeonJournal) first, else AtlasLoot's window; and a boss's loot from the same two (Dungeon Journal's `bosses[i].loot`, else AtlasLoot's boss table, its module loaded by its own `Loader:LoadModule`), bosses matched by their NPC IDs (`Progress.NPCS`), shown in the dungeon map's loot panel with the game's item names and colours. Neither has an API: what is used of their inside is in the header, looked for at the click, each call in `pcall`, their saved variables never written to. Dungeon Journal's dungeon is found by its boss's whole name (its names and order are its own), AtlasLoot's instance by `InstanceID`. The finding is plain functions (`tests/bosspage_test.lua`); the test bed's `bosspage` (with the game's ForeverDungeonJournal) and `bosspageatlas` (with AtlasLoot's three folders: AtlasLoot doesn't load whole in the simulator, so look for a "failed:" line) |
| DungeonView.lua | a dungeon's own map: the relief's cut-away picture from the assets' `dungeons` table (its form in the header; DXT1 tiles with a mask each) on the game's leather, over the map window's map, bosses numbered, grey and ticked when killed, their tooltips short, a click opening their loot in a panel on the side of the map away from them (rows as the bags have them, the wheel scrolls, a button for each of Dungeon Journal and AtlasLoot that is installed opens the boss there), a right-click marking one killed or not by hand. A door with a picture opens it; inside the dungeon it opens with the map (`dungeonMaps`), unless Dungeon Journal's own world map overlay is on. Each boss (`SPOTS`) has its spawn point as the game's coordinates, projected through the picture's frame (`Spot`, `tests/dungeonview_test.lua`), and its display ID, drawn as a round portrait (`SetPortraitTextureFromCreatureDisplayID`) in Forever's `voicechat-portrait-ring`, crossed (`Map-MarkedDefeated`) once killed; pins that would overlap are pushed apart (`Apart`). The data is a classic server database's (CMaNGOS classic-db: `creature` and `creature_template`). The game's own `EncounterJournalPinTemplate` isn't loaded on Forever, and the simulator draws a question mark for every portrait. No release of the assets has a picture yet: the test bed's `dungeonview` needs a copy with one |
| Doors.lua | an icon at the entrance of each dungeon and raid; from far off those close together are one. On hover its levels in the quest log's colours (only there, Jordan's word), and how many of its bosses were seen dying in the copy one is in or just left (no list of them: they are on its map, by Jordan's choice); a click on one with a picture opens its map (DungeonView.lua), else goes closer; Shift-click opens it in Dungeon Journal or AtlasLoot (BossPage.lua) |
| Lifts.lua | the lifts of Thunder Bluff and Thousand Needles, by the game's own timing; a still mask over each car's whole way hides it behind the pole, a mesa or a roof (packages/map's `lifts.ts` does the same: change both) |
| Bar.lua | the bar under the map, which ends above it: both places (the pointer's with the place in the zone, Goldshire in Elwynn, where the game says it is found: `PlaceIn` in Map.lua, test bed `subplaces`), the hour and the day's strip, Find me, Settings; its icons (`Bar/*.tga`) are ours, drawn by `scripts/bar-icons.py` (`Bar/open.tga`, the button on OpenMap's map, by `scripts/open-button.py`; `Bar/banner.blp`, across the top of what is new, by `scripts/banner.py` from the banner of its pages) |
| Fog.lua | the fog of war (#373, the website's "Sepia print"): the land not yet uncovered lies under an old print of itself, a piece for each overlay of a zone's map (and zone without, and Zephras Isle) that `C_MapExplorationInfo.GetExploredMapTextures` doesn't list, each one texture, with a dark copy under all the paper as its charred edge where a neighbour is uncovered (`near`). A part uncovered burns away as the website's does: the paper breaks open in many places by a noise fixed to the land, the holes grow and run together, charred, embers along their edge. That is baked in 96 steps of four masks of ours (`Fog/hole`, `paper`, `going`, `ember`, `scripts/fog-masks.py`, which matches the website's widths and clock: its preview against the website's own frames is how it was judged), of noise that repeats every 1024 picture units on a grid fixed to the land; a burning piece is laid as a copy for each square of that grid, each with its mask exactly over the square, the char under the paper and each step passing evenly into the next (two see-through layers faded into each other lose strength halfway, and the burn throbbed: `going` is what makes it even), the edge softened over how far it goes in a step; a piece's squares are made as it begins, one piece a frame, and none begins before the game says the masks are read (`IsObjectLoaded`; it reads a file only once it is drawn, so each is, all but unseen), and no copy takes another mask while it is seen (each kind has one to spare, made ready a step ahead; the test holds it so, as it flashed) (a ragged ring grown from the character, tried first, looked nothing like the website's). Every reveal is banked until it is seen (Jordan's ask): `SmoothMapDB.fogLeft` keeps, per character, what is paper or uncovered but not yet seen burning; as the map opens what of that is in view burns, nearest first, spread over two seconds, and the rest stays paper until the view comes to it; live too (`MAP_EXPLORATION_UPDATED`) while the map is open. Its frame lies over all that moves or is lit on the land, under the names and icons. The pieces are the assets' `Fog/` (their `scripts/fog.py`); none without them. `tests/fog_test.lua`, `run fog` (the simulator says all is uncovered, so the scenario stands in for the game's call; it draws no masked piece, so the burn is judged only in the game); `/sm fog all`, `none`, `burn` (the piece under the pointer), `plain` (a fade in place of the burn), developers only |
| Names.lua | the names of lands, seas, zones, towns and places, by the rules of packages/map's `names.ts` (change both): pictures from the assets' `names.py`, or plain text in the client's language where there are none for it |
| Glow.lua, GlowShapes.lua | the zone under the pointer lit up as by torchlight (Jordan's pick, #361; no border: he had one taken off after trying it in the game), and its levels under its name (`Names:Below`) and on the bar: a table of ours, as Forever's client has none for any zone. The light is the zone's land added to itself under masks: its shape, the disc it has reached, where fires burn; where the fog of war's paper lies it is the paper, on a layer over it (`Fog:Light`), as the land's own light there would show what isn't found. GlowShapes.lua and `Glow/` are generated, `scripts/glow.py`: again when the game's land or the assets' heights change |
| Flights.lua, FlightPoints.lua | the flight masters of one's own side, grey until learned (kept for each character from what a flight master's window lists: on Forever `isUndiscovered` is said to be false for all); FlightPoints.lua is generated, `scripts/flight-points.py` |
| Townsfolk.lua | vendors, trainers, innkeepers, mailboxes and the rest, spirit healers (#374, OpenMap's idea and kinds, our code), each kind a tick `folk_<key>`, off at first. From Questie's NPC database (Questie, or QuestieDB alone), read through its modules in `pcall`, never an API: whatever fails is nothing. A kind is made the first time it is on, 4 ms a frame; on the map of a city that opens (`Places:Town`) they stand on its floor, as the doors do. Kept in a grid, buttons only for what is in view (at most 300), and with `declutter` none lies on a dungeon's, flight master's or stop's icon or on another, the kinds with fewest first. NPCs' titles are in the client's language, so a class trainer is told by Questie's lists first and a pet trainer by what two known ones are called: by the class's name alone none was found in Russian. `Townsfolk.Sort` is a plain function (`tests/townsfolk_test.lua`); the test bed's `townsfolk` checks each icon against where Questie has it. Its icons are the game's, never its square icons: signs with a shape of their own, by file ID (by path they may not load); every trainer but the class trainers has the game's one trainer sign (Jordan's pick from the icon picker, 2026-12-31); the test holds it so |
| Wakes.lua | what a boat stirs up, laid along the way it came: pieces of `Fleet/wake.blp` bent by their corners (`SetVertexOffset`), two pictures passing into each other, laid anew every six yards and never moved, so the foam stays in the water. The pictures are the website's wake unrolled: `scripts/wake.mjs`, then `scripts/wake.py`; again when `seaflow.js`'s `stirred` changes. (The assets' `wake1` and `wake2` are of no use any more, but older versions read them) |
| Fleet.lua | the boats, zeppelins and skyships on their courses, lit by night, an icon at each pier they stop at (not the other side's; a town's piers share one while theirs would overlap), their tooltips (none of one flying unseen under the fog of war's paper); a click leads to the other end |
| Crossings.lua, Timetable.lua | where the boats truly are, for who has the addon DockWatch: its times through its public API (`DockWatchAPI`), and between them the game's own speed and leaps over the sea; Crossings.lua is generated, `scripts/crossings.py`, for the assets' courses: make it again whenever those change (on others the boats keep to our timetable) |
| FerryTip.lua | the tooltip of a boat or a dock whose times are known: a line from pier to pier with the ship on it (Jordan's pick), a frame of our own. Where they aren't, Fleet.lua's plain ones show |
| Models.lua | the creatures as the game's own models: a `ModelScene` laid over the map (one for what flies by, one over the pins for the character and their group), each an actor on it; no shadows, by Jordan's choice. Where the game shows none, Flyers.lua and Riders.lua draw the assets' pictures. `Seat` puts the character or a companion on the one they ride with the calls of the game's mount window (`AttachToMount`; seen in game on all four), and a companion only while the client has their look (`UnitIsVisible`). `/sm models` (developers) goes between the two. The game ignores a look's own scale here, and `GetCameraRight` points left |
| Flyers.lua | what flies the flight paths, Onyxia, Nefarian (a still mask, `veil`, hides him behind Blackrock Mountain): the website's, at the same places, but for its devilsaws (Jordan's choice); over land the fog of war hides they fade out (`Fog:Veil`, as the birds do; test bed `fogflyers`), as the scene of models lies over the paper |
| Birds.lua | gulls over Stormwind's harbour and a flock round the city, nowhere else: the website's (packages/map's `birds.ts`: change both), as pictures from the assets' `birds.py`; none with assets before 1.1.0 |
| Riders.lua | the character and their group on a flight, on the creature of the flight master they left, in place of the arrow or the dot |
| Hero.lua | the character on foot as their own model with gold light at their feet, in place of the arrow (setting `hero`); the arrow is there while the model loads, or where the game shows none (a player saw the light with nobody in it: one that is loaded but for which the game gives no box counts as none, but only once it has given a box for any model that session, and a loaded one is drawn whatever that says). `/sm report` tells a player what to pass on. Mounted they sit on their mount (`Stage:Stand` with its look), in a fight they swing by what is in the main hand and the light beats red. `/sm pace` (developers) has sliders for all of it |
| Living.lua | the clock, the water, the surf, lava and fel, mist and clouds, and each frame's work |
| Markers.lua | what the game and other addons put on the map (Questie, HandyNotes, guides), moved to its place on the picture |
| Trays.lua | what other addons have in layers over the map (OneMoreQuest, Polestar, EllesmereUI and most others): its header has every way that was found, from 53 addons for Forever read on 2026-12-29. Each thing is hung on the picture by its own place, looked through as often as the time that takes allows, as its owner may place it past any hook; points are set past the owner's own `SetPoint` too, or OneMoreQuest would put all of them back with each drawing. Marks keep their size; what hangs by a corner, or is an area (a frame with a picture, no mouse and the map's own scale), grows with its ground, as wide as that and so a fifth too tall, as a frame has one scale. A layer with nothing in it yet is left until it has. Marks and lines under the painted map's level are lifted over it, a layer with large pictures is another flat map and isn't, and one at the level of the flat map's explored land is put out of sight |
| Pointing.lua | what goes by where the pointer is, which the game and other addons ask the flat map: map pins (Ctrl and a click, or the pin button; a hook on `C_Map.SetUserWaypoint` puts right those set by a click on another pin), the tooltip of quest areas, and clicks handed on to other addons, for which the flat map is slid to where its answer is right (seen only with the test bed made to behave as the game; where it doesn't move nothing changes). `SmoothMapAPI`, for other addons, is here too: API.md, for their authors |
| Pad.lua | the map with a controller, as the game's Gamepad UI has it: its cursor and sticks read, its A, X and stick press hooked, our icons, bar and windows pointed at and pressed (its header says what does what, and why nothing is bound or written to). Whether the painted map is to show is `ns.On()`, never `ns.db.on` alone (`SmoothMapDB.pad`) |
| Map.lua | the picture in the map window: panning and zooming, names, the character and the group, clicks, and which zone the game's map shows beneath |
| Window.lua | the map's window: moved by its title, sized by its sides and lower corners, no black round it when maximised; left alone where another addon does that (Leatrix Maps) |
| Settings.lua | the settings, a window of the game's own kind in the middle of the map (Look.lua's leather inside), in pages: `PAGES` is the list of them, a new setting is a row there and a default in `Core.lua` (the townsfolk's ticks come from Townsfolk.lua's list, defaults and all). The game's frame parts have levels of their own that lie under the map's, so `PARTS` lifts them, and the window is in the layer `HIGH`, over every mark on the map and under dialogs; it is made when first asked for, by itself, so that a fault in it costs nobody the map; its art is asked for by atlas, with a plain colour where a patch takes one away |
| WhatsNew.lua | what is new, in a window once per account for each X.Y after an update, not for a fix (1.2.1 after 1.2.0), as Road to Sixty's; `/sm changes` and the settings open it. Its notes are `CHANGELOG.md`'s, in `WhatsNewData.lua`, which `package.py` writes and nobody commits: every release needs its section, and each note must read well on its own (`tests/whatsnew_test.lua`). In a dev install: `luajit ../addon/scripts/whatsnew-data.lua CHANGELOG.md SmoothMap/WhatsNewData.lua` |
| Opening.lua | where the map opens: the ways to choose from, as a plain function of the view kept and where the character is (`tests/opening_test.lua`) |
| Camera.lua | how the open map keeps after the character: when it goes back, how far they may go first, looking ahead, further out at speed. A plain function of what is chosen and how things are (`tests/camera_test.lua` walks somebody about); `Follow` in `Map.lua` moves the view by it, only once that is a pixel off, as laying the map out is dear |
| Bench.lua | developers only, left out of releases: `/sm bench` measures frame times in the game |
| DungeonProbe.lua | developers only, left out of releases: `/sm dungeonprobe` keeps what the game says inside a dungeon (the instance, the encounter events' arguments, kill messages, loot sources) in `SmoothMapDB.dungeonProbe`, every value guarded against being secret, for the dungeon maps (#378) |

## Rules that bite

- The game's map window is never called to change it, nor written to: that
  taints it, and it then fails in combat. The map is changed with
  `C_Map.OpenWorldMap` (refused in combat), placing is watched with
  `hooksecurefunc`. Handing on a click with a key held is the one exception.
- A window of ours over the map (the settings, the hours) is one by itself on
  `UIParent`, made with `ns.Window.Float`, never a child of the map's: as one
  it lay under Questie's and RestedXP's icons in the game, in a higher layer
  and at a higher level than theirs. The test bed drew it over them.
- The pointer is `ns.Cursor()` and `ns.Over(frame)`, never `GetCursorPosition`
  or `IsMouseOver`: with a controller it is the game's cursor. A tooltip of ours
  is `ns.Tip()`, never `GameTooltip`: that, used from an addon, makes the
  Gamepad UI's own code fail (OpenMap's author saw it, with B no longer closing
  the map). What takes a click by `OnMouseDown` alone needs a `PadPress`, and a
  window beside the map `ns.Pad:Has`.
- Our picture lies on the flat map's canvas, as the pins do. As a sibling of
  that canvas it covered them; so did it Questie's icons until their layer
  was raised over it.
- Only the zone (or continent) the game's map shows has pins, so that
  follows the view once it rests. Outside the picture (dungeons,
  battlegrounds) the flat map shows and every marker gets its old point back.
- A flat map's position doesn't fit the picture by stretching: always go
  through the world position and the ground's height (`Markers:Spot`).
- Known not to work: Questie's "Cursor" coordinates in the title are the flat
  map's (ours are at the bottom), and its routes don't light up when hovered.
- OneMoreQuest tells what the pointer is on by the flat map even under
  ours, so its tooltips came up in the wrong places. It leaves alone what
  has a field `mark`, so `SmoothMapCanvas` has one; its areas and spawn
  icons have no tooltip on the painted map for that, its buttons do.
- `GetNormalizedCursorPosition` can't be made to answer for our map: to
  replace it would write to the game's map. So what an addon shows as one
  points at the bare map (17 of the 53 read ask for that) is in the wrong
  place unless it uses `SmoothMapAPI`.
- The game doesn't say how high the character is, only whether they are
  indoors (`IsIndoors`). So one is in a cave when a floor of it lies under
  the land there and the game says indoors; `air` in the table marks those it
  takes for outdoors all through (from the models' own flags and
  `WMOAreaTable`). A cave's mouth counts as outdoors, so it
  shuts there, after a moment (`HOLDS`), for corners that count so too.
  Cities go by the game's own map. `/sm where` (developers) says all of it.
- In a cave the character stands on its floor, not on the land over it: always
  take their place from `Character()` in Map.lua. While they are in it, the
  group and what is marked over its floors go down there too (`Places:Floor`).
- What an opening place shows is baked in steps on one sheet, laid as a mask
  so that one step covers its box. Two steps show at once, the next fading in
  over the last whole one; what is added (its lamps, the warm glow) is shared
  between the two instead, or it would be twice as bright.
- The game goes on placing and sizing its window; ours is put back after it by
  hooks (`Window.lua`). Two addons doing that would fight, so with one in
  `OTHERS` loaded nothing there touches the window.
- Our picture hangs on the flat map's scroll child: in a window of another
  shape than the flat map the game scrolls that, which is taken back each
  frame while ours shows (`Unscroll`).
- An addon has no shaders. What moves is a baked picture slid, turned or
  swapped under a mask (`living.py` in the assets makes them). Not possible:
  waves that bend what is under them.
- Light, mist and clouds are the website's too (`packages/map`'s `night.ts`
  and `mists.ts`): the same table of hours, the same formulas, full strength
  on a slider being its look. A low light brightens slopes by adding the land
  to itself under a mask of where it faces, and darkens them with black under
  another.
- Set nothing every frame that hasn't changed, and work nothing out more
  often than it shows (`Ground.Same`, the caches in Living.lua, `sleeps` in
  Fleet.lua). Whatever is kept back must be let go when the view changes,
  whoever changed it: put that in `Apply`, not in `Step`.
- What goes by the view (mist, waves, lava) is drawn after the view is laid
  out (`Living:Draw` after `Apply`), or it lags a frame and shakes with every
  pan, as Jordan saw in game. `run pan` looks for it in every frame.
- A pan goes by whole pixels of the screen (`offX`), as names and icons do.
- Every picture and every mask gets `ns.Soft` (or the two calls in it), or
  the game snaps it to the screen's pixels and it shows as squares close by:
  the mist's and the slopes' masks did. The simulator doesn't show this;
  `tests/bench.lua` fails on one left out.
  Not our icons on the map (dungeons, flight masters, stops, townsfolk): they keep one size
  and go by whole pixels, and are sharper snapped to them; Jordan liked them so.
- A masked picture costs the graphics card its whole square, even where the
  mask lets nothing through. So water, lava, mist, the lamps' light and the
  slopes' shade are laid in boxes, only where they aren't empty (`Lies.lua`,
  the assets' `lies.py`; ash and haze by the `air` table), and at rest the
  coarse land and the sea under loaded sharp land are hidden (`Ground:Rest`,
  undone by `Uncover` as soon as the view moves). Boxes must never overlap,
  or what is under both is drawn twice.
- Changing a texture's file is the dearest call there is (2.5 ms in the
  simulator): only for what is in view. What is out of it, or on a sheet that
  doesn't show yet, may come a few a frame (`AT_ONCE`, `Later`, `water.more`),
  but what is wanted in view never waits: at each step of zoom the lamps and
  the water would be gone for a moment.
- What fades as one lies on a frame of its own, faded in one call: each of
  the four sheets of waves, each side of the slopes. The levels those take
  are kept free in Map.lua's `Create`.
- Everything lies on one frame in picture units; a pan or zoom moves and
  scales only that.
- The water is the website's (`apps/web/scripts/relief/seaflow.js`), worked
  out beforehand by the assets' `sea.py`: change the look there and compare
  both at the same place and zoom, by the numbers too. What it can't do as
  the site does: waves run one way everywhere, not along each river and
  coast.
- A moving picture passes into its next by fading (even ones on one texture,
  odd on another, each changed while it is unseen), so few are enough and
  one still loading never shows. Opaque ones lie whole with the next fading
  in over them, or what is under them would show through halfway.
- Patterns keep their size on the screen (`Sky.Octaves`), or they shimmer
  from far off and show as squares close by.
- Boats and zeppelins keep to the game's own courses and speed, but to a
  timetable of ours: the client doesn't tell where they are, and the tooltip
  says so. With DockWatch they are the real ones (`r.live`), and only its API
  is used, never its tables. The real rounds take 4 to 8 minutes where ours
  take up to 40, as the real ones never sail the open sea: they fade out
  before the leap and in after it. DockWatch's own pins go by the flat map,
  so `Markers.lua` hides them. Titanview, which gave the idea, allows no
  copying: its code, art and data stay out of here.
- A picture drawn much smaller or larger than it is looks poor, as textures
  have no mipmaps: the ships come in four sizes (`CELLS`). The simulator
  holds only four textures over 512 px and shrinks the rest, so judge no
  sharpness by those there: a cave's sheets are 2048 px.
- Ships have 32 headings' pictures and turn through all ways between: the
  picture is turned as the leaning ground is (`Turn`), and the next loads
  unseen, then fades in (`Show`). `fleet.ts` does the same: change both.
- A boat's waves are pictures of what the website's shader makes of one,
  bent along its course (`Wakes.lua`). Unlike there they don't end at a
  shore, and there are none round a boat at its pier.
- On a flight one rides what the flight master one left keeps, all the way.
  The assets' paths tell which, so no list of flight masters is needed; the
  place left from is noted when the flight is taken (`TakeTaxiNode`), as the
  map may be opened only in the air. Where it isn't known, the path underneath
  that goes the same way tells. The game gives a place ten times a second (a
  companion's far more seldom), so between two a rider goes on as it went.
- What the zone's glow is drawn with lies over the mist: under it by night the gold was blue.
- A zone's shape is what one takes it for by the look of the map, as Jordan
  asked, not what the game's terrain says: there the snow west of Dun Morogh
  is the Wetlands', and squares of open sea are a coastal zone's. `glow.py`
  shares the outer rims out anew and lets borders come to lie along ridges;
  what still looked wrong is put right by hand in its `GIVEN`. The pointer's
  zone (`ZoneAt`) goes by the same shapes (`Glow:At`), so what lights up is
  what is named and clicked, but a place's coordinates stay the game's: past
  the edge of the zone's own map there are none. Thunder Bluff is Mulgore's.
- Icons of ours shrink from far off (`Icons.Seen`), as Jordan asked: at one
  size they covered the land. A dungeon's lies on the floor inside its cave,
  also while that is shut, or it would move as the pointer opens the hill.
  With Leatrix Maps' own dungeon icons on, ours stay away.
- New land and the rest of the view's work don't go into one frame
  (`Apply`'s `late`), nor are the twelve courses made in one: either was a
  hitch the test bed's `smooth` and `fleet` caught.
- Jordan's taste (from the website's map): mist pale and thin, clouds very
  light, no rain or snow, changes of light always gradual.

## Release

Its CurseForge project is 1905371, Smooth Map Assets' is 1905081 (both also
in their tocs). Version 1.0.0 was uploaded by hand, so never tag that one.

For a later one: add its section to `CHANGELOG.md` here (players also read it in the game, `WhatsNew.lua`), merge, then push the
tag `smooth-map-v<version>`. The Smooth Map release workflow tests, builds,
makes the GitHub release and uploads to CurseForge, naming Smooth Map Assets
as required, and tells the Discord server (a full release in #releases,
pinging the Smooth Map role; an alpha or beta in #beta-testing). Smooth Map
Assets has no post of its own. If only the upload failed, run that workflow by hand with the
tag. New pictures need Smooth Map Assets uploaded first, by hand: they are
only on Jordan's PC.

`python scripts/package.py <version>` makes `dist/SmoothMap-<version>.zip`
here, without the developer parts, and the same unpacked in `build/`: try
that one in the test bed too. The page's text is
`branding/curseforge-smooth-map.md`.

## Trying it

```
luajit tests/sky_test.lua               # from here; and progress_test.lua, a dungeon's bosses killed, places_test.lua, which place and floor one is on, timetable_test.lua, DockWatch's times, and glow_test.lua, whose land a spot looks to be
bun testbed.ts run smooth --addon <SmoothMap folder> --addon <SmoothMapAssets folder>     # from apps/testbed; `run fleet` for the boats, `run caves`, `run quarters`, `run flyers`, `run nefarian`, `run riders`, `run doors`, `run piers`, `run flights`, `run glow`, `run wake`, `run view`, `run names`, `run bar`, `run lifts`, `run isle`, `run window`, `run pan`, `run alone` and `run alonefar`; `run dockwatch` with the game's own DockWatch and `run leatrix` with the game's own Leatrix_Maps as a further `--addon`
```

`luajit -joff tests/bench.lua [scene]` runs the addon on a stand-in that
counts: our code's time a frame, calls to the game, those that set what was
set already, and how many times over the window is painted (the stand-in for
the graphics card's work). With a scene's name it lists where they come
from. Run it before and after any change to what is drawn. Neither it nor
the simulator says what a frame costs in the game: `/sm bench` does (77
seconds, best with the frame limit and vertical sync off), and keeps its
result in `SmoothMapDB.bench`.

`run addons` and `run routes` (with the game's own HandyNotes, QuestieDB and
Questie as further `--addon`s), `run guide` (RXPGuides) and `run onemorequest`
(OneMoreQuest and QuestieDB) `run polestar` (Polestar's release, with its
Nav and Nav_EK), `run pins` (the game's own: every kind of pin, map pins, quest
areas), `run decks` (on bridges and piers), `run faults` and `run halfmade` (parts broken on purpose: the arrow stays, the flat map comes back), `run opening`, `run follow` (the map after the character, and the wheel), `run settings` (every control does something, and Defaults), `run changes` (what is new), `run beneath` (which of the game's maps lies beneath), `run openmap` and `run openmap2` (with the game's own OpenMap: changing over both ways; the others can be run with it too, but those that take the flat map for the truth, by `/sm off`, get OpenMap's then), `run adventure` (Adventure Guide Forever's release: its own pins; an error of its settings page is the simulator's), `run shortest` (Shortest Path Forever's: no flash as its way is drawn anew, and goals by a click; it cuts its way at the edge of the zone's map beneath, unless OpenMap is on), `run shapes` (a stand-in for every way
addons were found to draw) and `run dungeonprobe`, `run dungeonruns`, `run dungeonview` and `run dungeonloot` (a dungeon, pretended in the scenario: what the game tells, the bosses killed, its map, a boss's loot with Dungeon Journal or AtlasLoot), `run anyaddon` (any other: all it shows on the
flat map against the painted one, for a new report) and `run othermarks` (EllesmereUI and its
ForeverEssentials, copied, with that one's `_Camelot.toc` under the plain name
too) measure each marker against its true place on the land. Run `addons` by itself: on a busy PC its click comes while the map still
glides, and it fails.

The simulator before Jordan's own build blended see-through layers in linear
light in its pictures, which made faint ones far too bright: judge mist and
water only with `TESTBED_SIM` set to that build.

Seen only in the test bed so far. To check in game: `/sm where` in a cave, at
its mouth, on the hill over it, in Ironforge and in the Undercity; whether
three masks on one texture work, and mask textures moved each step; repeating textures under
a mask (DXT5), a picture faded into its next without a flicker (the sea,
the Maelstrom's 2048 px ones above all), speed with Questie's icons over a continent, opening the map and
clicking pins in combat, whether anything is reported blocked, with a
controller whether B still closes the map after zooming, A, X and a fight, how
fast the sticks feel, and whether the game's cross lines show, quest areas'
place (`QuestBlobPinTemplate`), the group's dots, and what the
speed work could break: a flash of sea or coarse land as a drag begins
(`Ground:Rest`), the street lamps by night (frames and a mask of their own),
straight edges where water, lava or mist stops, and ships far off moving in
small steps.
