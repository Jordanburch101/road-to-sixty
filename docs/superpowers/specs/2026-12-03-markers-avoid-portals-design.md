# Markers step aside from portals (#22)

Approved 2026-12-03.

## Why

Issue #22's first follow-up: markers that would overlap are pushed apart
(MarkerPiles.lua), but hearthstone and teleport portals (Portals.lua) are
drawn on their own layer and take no part, so a marker can sit on a portal
and hide it. Groups were named in the issue, but every marker kind can do
it: a dungeon's marker at its door covers the hearthstone home that leaves
from the same spot. (The issue's second bullet, a pile of groups' portrait
row changing width, is obsolete: since 79ac815 a group is one icon.)

## Goal

No marker covers a portal that is shown. Markers among themselves behave
as before.

Not in scope: a line from a pushed marker back to its spot (#22's third
bullet) and the issue's other bullets.

## Approaches

- **Markers step aside, portals stay (chosen).** A portal marks exactly
  where a jump began or ended, so moving it would put it in the wrong
  place; markers already move up to 40 px for each other.
- Portals step aside from markers: portals are laid out only at a build or
  a large zoom change, while markers change every replay frame, so they
  would lag behind or need laying out every frame.
- Draw markers under portals: only swaps which one is hidden.

## Design

- `Portals:Spots(list)` lists where each shown portal is drawn (its jump
  reached by the replay, zoom at least `Portals.ZOOM`, 2.5), in content
  units.
- Map.lua's `UpdateMarkers` converts them to canvas with `ToCanvas` and
  passes them to `MarkerPiles:Place` as `{ x, y, half }` boxes
  (`half` = `Portals.RADIUS`, 11 px), with no new top-level local.
- `MarkerPiles`' `Spread` treats each as a fixed box: a marker overlapping
  one moves the whole overlap away from it; the portal never moves; the
  40 px limit (`MAX_PUSH`) and the 2 px gap still apply. Markers whose
  place a portal covers start round it first, just clear of it: pushed
  straight off, three at one door stacked in a column and the third landed
  on the second (found in review). Each keeps the way it already lies from
  the portal, neighbours parted just enough to clear each other; only when
  they cannot all fit round it are they spaced evenly. Spaced evenly
  always, two on one side had one thrown across the portal and pulled back
  on to it by the 40 px limit, and markers sharing one spot turned with
  rounding noise, swapping as the map panned. A place round one portal
  that lands on another is passed over for the nearest clear way round:
  pushed straight off, a marker between two portals bounced from one on to
  the other. Zoomed out, the pair of portals the replay is going through
  counts too, as it is drawn. `Place`'s
  shortcut for an unchanged list of markers also checks the number of
  portals, so a portal opening in a replay pushes markers aside.

## Checks

- `tests/markerpiles_test.lua`, written first: a marker on a portal ends
  clear of it within 40 px; a marker far away, or with no portals, stays
  put; a marker partly over moves away; two markers on one portal both
  clear it; a portal appearing under unchanged markers moves them.
- In game: `/rts seed` on a throwaway character of either faction, zoom to
  2.5 or more on a dungeon entrance (Alliance: the Deadmines, the Stockade,
  Blackfathom Deeps; Horde: Ragefire Chasm, Wailing Caverns, Blackfathom
  Deeps): its marker sits beside the hearthstone's departure
  portal, and both can be hovered.
