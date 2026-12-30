# Test bed (apps/testbed)

Runs our addons out of the game: the real Lua, Blizzard's own interface
code and the addon, in a simulated Forever client, with input by script
and a picture of how it ended. `testbed.ts` has the commands in its header.

## Before any larger piece of work

Run `bun testbed.ts latest`. It says whether the simulator is the newest one
released, and ends in 1 when it isn't: then bring it up to date before
testing anything, as old faults of its own cost hours. (`checks`, `run` and
`open` look too, once a day, and say so in a line.)

### A new version of the simulator

1. Read what changed (its releases and commits), and put the new version,
   file and sum in `testbed.ts`. The release page has the sum.
2. `setup`, then `checks`, without `TESTBED_SIM`: all must be ok. A rule in
   `Rules.lua` the simulator now has by itself can go.
3. With a build of our own (`TESTBED_SIM`), put its fixes on the new version,
   leave out those it has now, and build it into a folder of its own, with
   the version in its `version.txt`. Never swap it while runs are going.
4. Run a few scenarios with the old and the new one and look at both
   pictures. Then go through the faults named below: some may be mended.

## What it is made of

- **The simulator** is wow-ui-sim (github.com/Osso/wow-ui-sim), a program
  of its own under GPL-3.0. `setup` fetches the version named in
  `testbed.ts` and checks its sum. Nothing of it, and nothing it takes from
  the game, ever goes into this repo, which is MIT and public.
- **`harness/`** is an addon of ours that loads before all others, so what
  it sets right is right for them. `Rules.lua` has what the real client
  does and the simulator doesn't; `World.lua` the client's true maps and
  where the character stands (the simulator's world yards are made up);
  `Drive.lua` the cursor, clicks, drags, wheel and slash commands;
  `Land.lua` where a place truly is on Smooth Map's picture. `Maps.lua`
  is generated (`scripts/maps.py`).
- **`RoadToSixty_Checks/`** asks a client what it does. The same file runs in
  the game and here. `client.json` has what the game was seen to answer.
- **`scenarios/`**: one file each, a function run as a coroutine. Its first
  line says how many seconds it may take.

## Rules that bite

- It never reads or writes the player's real saved data: `--no-saved-vars`
  stays, as those files name other players. A run starts from nothing, so a
  scenario seeds its own journey (`/rts seed confirm`).
- A rule goes into `Rules.lua` only when it was seen in game, and gets a
  row in `Checks.lua` and `client.json`. `checks` must pass before a
  scenario's result means anything.
- The simulator's faults, last gone through at 0.1.43. For those in its
  drawing we have a build of our own: set `TESTBED_SIM` to its folder.
- In its window (`open`) it draws all artwork too dark, though not
  lines or text: its shader (`modulate_texture` in `quad.wgsl`) leaves the
  art in linear light when the window doesn't encode it. Its pictures are right.
- It draws a texture turned by eight `SetTexCoord` corners wrongly
  where a mask or a clipping frame cuts it: it seems to grow as it turns
  (Smooth Map's Maelstrom).
- It is made for one build of the game. The installed game's own enums are
  added to it at each run (`Enums.lua`, never committed).
- After a game patch: `setup`, then `checks`, then `/rtschecks` in game and
  compare.
- The simulator stops a frame's handler after 200 ms, by its own guess at
  the client's limit and in a slower Lua. What `Drive` calls isn't stopped,
  but is said when it is slow. Setting a texture's file costs 2 ms here and
  next to nothing in the client, so a scenario for an addon that sets many
  has `-- unstopped` on a line: nothing of it is stopped, and what took over
  200 ms is said. Never make an addon show things late to please this limit.
- Its pictures blend in linear light, where the client and its own
  window blend the plain values: see-through white over dark comes out far too
  bright. (A picture's format in `headless.rs`; right in our own build.)
- `--lane <name>` gives a run a folder of its own, so two or three can go at
  once. (`last.log` is then in `lanes/<name>`.)
- `--part <n>` is for scenarios too long for one run (`everywhere` 1 to 8, `clicks` 1 to 3, `chosen` 1 and 2) and is the seed of
  `monkey`, which does everything at random: run it with a few before a release.
- The simulator loses a local declared shortly before a field of a frame is set, and now and then others: a value that is
  gone for no reason goes into a table or is set by a function of its own.
- With Questie loaded there is always one error of the simulator's own,
  "string at argument 2 is not valid UTF-8" (it takes no addon message with
  bytes that aren't text), with or without our addons, so
  such a run ends in FAILED: read what it said.
- It goes by the first three masks of a texture, where the game multiplies
  them all.
- The game's Gamepad UI: `SetCVar("GamePadEnable", "1")` and `A_Admin.SetUsingGamepad(true)` at the top of a scenario, or in the
  middle of it; the sticks are `WorldMapFrame:GamepadZoom(0, 1)` and its like, `SoftCursor:SetSpeed(x, y)`,
  and the buttons `GamepadMapClick()` (A), `GamepadMapUp()` (X) and `GamepadTryPlaceWaypoint()` (`gamepad`, `gamepad2`). No real
  controller is read, and what taint would block isn't.
- `IsMouseOver` goes by the simulator's own mouse, not by `Drive`'s: a
  scenario that points at something answers it itself (`caves`).
- `open` is for using the addon by hand: the scenario plays, then the mouse
  is yours. There (`Testbed.byHand`) the addon's own heavy handlers go
  through a timer, a frame late, so that 200 ms limit doesn't cut them;
  a scenario under `run` keeps it. Window messages sent to it do nothing:
  a test of it by script has to move the real mouse.
- `print` goes to the chat window. `Testbed.Say(kind, ...)` reaches the
  terminal. The last run's whole log is `last.log` in the test bed's folder.

## What it can't tell

How fast anything is in the game (another Lua, other drawing), hitches as
large textures load, memory on the card, what taint and combat do, what the
server does. (Other addons can be loaded beside ours and their frames
measured, scenarios `addons`, `routes`, `guide` and
`onemorequest`.) Zones are rectangles here, so a place by a
border may be named as its neighbour. Those still need the game.
