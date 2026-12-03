# History jump to an event with no place (#22, item 4)

## Intent
Clicking a level up or death that happened inside a dungeon should take the
map there. Most already do: `Journal:Log` saves the door's place, because
`Recorder:Position` returns the last outdoor point while inside. The ones
that don't were saved with no place (`c == -1`): logging in inside a dungeon
before any path was stored, older saves, and `/rts seed`. For those,
`Map:JumpTo` moved the replay but neither zoomed nor centred, because
`state.toContent[-1]` is nil.

## Approaches
- **Fallback in `Map:JumpTo` (picked).** When a place was given but can't be
  put on the map, zoom as usual and centre on the replay's point at that
  moment, `state.px/py[state.cur]`. The path stops at the door, so that is
  the door. It fixes every caller at once: History (Panel.lua), the chat's
  level-up link (LevelChat.lua) and the Stats screen's rows.
- Put the last door's place into History's list, as `BuildMarkers` and
  `LevelPop:Rebuild` do. This lands exactly on the marker, but it is a third
  copy of that loop, and LevelChat and Stats stay broken.
- A shared helper for an event's place, used by all five. Exact and with no
  copies, but five files change for a narrow case.

## Non-goals
The rest of #22 (portals under markers, tether lines, the milestone level
pop, the portal layout's cost, the unused sea lanes) stays open. Nothing
saved changes, so there is no `DATA_VERSION` bump.

## Behaviour
- `JumpTo(t)` with no position (Gear, some Stats rows) still leaves the map
  where it is.
- A placeable position works as before.
- With no path at all (`state.n == 0`), nothing is centred.
