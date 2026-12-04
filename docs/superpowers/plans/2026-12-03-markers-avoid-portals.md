# Markers Step Aside From Portals Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** No map marker (group, dungeon, level, death, ...) covers a hearthstone or teleport portal; the marker moves aside, the portal stays on its spot.

**Architecture:** Portals.lua lists where its visible portals are drawn; Map.lua's `UpdateMarkers` turns them into canvas spots and hands them to `MarkerPiles:Place`; `MarkerPiles`' `Spread` treats each spot as a fixed box that pushes markers off it but never moves.

**Tech Stack:** WoW addon Lua 5.1 / LuaJIT; offline tests under `apps/addon/tests/*_test.lua` (run by `bun scripts/test.ts`).

**Spec:** `docs/superpowers/specs/2026-12-03-markers-avoid-portals-design.md` (approved in chat on 2026-12-03; Task 0 writes it out).

## Context

Issue #22 (Jordanburch101/road-to-sixty) lists map follow-ups. Its first bullet: group markers are pushed apart from other markers but not from portals, so they can cover one. Since commit 79ac815 a group is one party/raid icon, so bullet 2 (a pile of groups' portrait row changing width) is obsolete. Bullet 1 still holds, and for every marker kind: `MarkerPiles:Place` (MarkerPiles.lua:322) spreads only markers; portals live on their own layer (Portals.lua) and take no part.

**Recreate it (in game):** on a throwaway character, `/rts seed` (replaces that character's journey), open the map, zoom to ≥ 2.5 on a dungeon entrance on the route. The seed's `RunDungeon` (Seed.lua:1238) logs the instance at the entrance and then `Hearth()`s from there, so the dungeon marker sits on top of the hearthstone's dark "from" portal.

## Global Constraints

- Portal box: `Portals.RADIUS` (11 px) half-size, i.e. `SIZE` 22 px on screen at every zoom.
- Portals count as obstacles only when shown: the replay reached their jump (`p.jump.visible`) and zoom ≥ `Portals.ZOOM` (2.5).
- Markers still move at most `MAX_PUSH` (40 px) from home, keep `GAP` (2 px) from what they avoid.
- Map.lua: no new top-level locals (near Lua's 200-local limit).
- Comments: plain sentences explaining why, British spelling. Commits: `Area: what changed (#22)`.
- Not in scope: lines from a pushed marker back to its spot (#22 bullet 3), the other #22 bullets.

## Review Focus

- Two markers of different categories on one portal: both end clear of the portal (test in Task 1).
- A portal opening mid-replay with the same markers shown: `Place`'s same-markers shortcut must not skip it (test in Task 1).
- A marker only partly over a portal moves away from it, not through it (test in Task 1).
- Zoomed out below 2.5, no portal pushes anything (Task 2, `Spots` filter; checked in game).
- Spot coordinates in the same canvas units as `m.cx, m.cy` (Task 2; checked in game by eye: marker beside the portal, not offset).

---

### Task 0: Branch and design doc

- [ ] **Step 1:** `git switch -c map/markers-avoid-portals` from an up-to-date `main` (`git pull upstream main`).
- [ ] **Step 2:** Write `docs/superpowers/specs/2026-12-03-markers-avoid-portals-design.md` from the approved design (goal, non-goals, the three approaches with "markers step aside" chosen because a portal marks exactly where a jump began, the design bullets, test, in-game check), and copy this plan to `docs/superpowers/plans/2026-12-03-markers-avoid-portals.md`.
- [ ] **Step 3:** Commit: `Docs: design and plan for markers stepping aside from portals (#22)`.

### Task 1: MarkerPiles avoids fixed spots

**Files:**
- Create: `apps/addon/tests/markerpiles_test.lua`
- Modify: `apps/addon/RoadToSixty/MarkerPiles.lua` (header comment point 2, `Spread` ~267-313, `Place` ~322-417)

**Interfaces:**
- Produces: `MarkerPiles:Place(list, parent, w, h, spots)`; `spots` optional, a list of `{ x, y, half }` in canvas units (same as `m.cx, m.cy`: x right, y negative downward), `half` the box's half-size in pixels. nil or empty = today's behaviour.

- [ ] **Step 1: Write the failing test** `tests/markerpiles_test.lua`, in the style of `tests/battles_test.lua` (local `check`, `failures`, exit non-zero on failure). Load with `assert(loadfile("RoadToSixty/MarkerPiles.lua"))("RoadToSixty", ns)` after stubbing globals: `wipe`, `unpack` (5.1 has it), `CreateFrame` (a stand-in frame with no-op `Hide/Show/SetScript/SetParent/SetAllPoints/SetFrameLevel/CreateLine`), `GetCursorPosition`; `ns.Gathering = { ShowCount = no-op }`, `ns.Map = { RefreshMarkers = no-op }`. A marker stand-in: `{ category, cx, cy }` plus `GetSize/GetWidth/GetHeight` (16), `ClearAllPoints`, `SetPoint(_, _, _, x, y)` recording `m.px, m.py`, `Show/Hide/SetAlpha/SetFrameLevel/GetFrameLevel`. Use a fresh `ns` + load per case (Place caches the last list). Cases:
  - `"a marker on a portal ends clear of it"`: marker at (100,-100), spots `{ {100,-100,11} }` → `math.abs(px-100) >= 21 - 1e-6 or math.abs(py+100) >= 21 - 1e-6`, and distance from (100,-100) ≤ 40.
  - `"a marker far from a portal stays"`: marker at (300,-100), same spot → `px == 300 and py == -100`.
  - `"no portals: unchanged"`: marker at (100,-100), spots nil → exactly home.
  - `"partly over: moves away"`: marker at (110,-100), spot (100,-100) → `px > 110`.
  - `"two markers on one portal both clear"`: categories `"a"` and `"b"` at (100,-100), spot there → each clear of the spot by the 21 px rule (and of each other: `|dx| >= 18 or |dy| >= 18`, with a 1e-6 slack).
  - `"a portal appearing moves unchanged markers"`: Place with `{}`, then the same list with the spot → moved.
- [ ] **Step 2: Run** `luajit tests/markerpiles_test.lua` from `apps/addon`. Expected: FAIL lines for the portal cases (spots ignored), the "stays"/"unchanged" cases pass.
- [ ] **Step 3: Implement.** In `Place`, after the faces are collected, append each spot to `items` as a fixed item (`fixed = true`, `hw = hh = half`, home = its place, `m = nil`) after the `count` markers; spread `count + #spots` items; the final placing loop stays over `1..count`. In `Spread(total)`: an overlapping pair where both are fixed is skipped; where one is fixed the other moves by the whole overlap away from it; the `MAX_PUSH` clamp skips fixed items. Extend the same-markers shortcut with the spot count (`seen.spots`), so a portal opening re-places markers. Reuse item tables as today (clear `fixed` on marker items). Update the header's point 2 to say markers are also pushed off portals, which stay put.
- [ ] **Step 4: Run** `luajit tests/markerpiles_test.lua` and `lua5.1 tests/markerpiles_test.lua`. Expected: no FAIL lines, exit 0.
- [ ] **Step 5: Commit** `MarkerPiles: push markers off fixed spots, for portals (#22)`.

### Task 2: Portals hand their spots to the markers

**Files:**
- Modify: `apps/addon/RoadToSixty/Portals.lua` (new function near `Portals:Ends`, ~393)
- Modify: `apps/addon/RoadToSixty/Map.lua` `UpdateMarkers` (~2564-2583)
- Modify: `CHANGELOG.md`

**Interfaces:**
- Consumes: `MarkerPiles:Place(list, parent, w, h, spots)` from Task 1.
- Produces: `Portals:Spots(list)` → `list`, wiped then filled with `{ x, y }` in content units (`p.x, p.y`, where the portal is drawn, after `Settle`) for each used portal in both pools whose `p.jump.visible` is true, only when the zoom ≥ `Portals.ZOOM`; empty otherwise.

- [ ] **Step 1: Implement `Portals:Spots(list)`** in Portals.lua, reusing the entry tables in `list` across calls (the map calls it every replay frame).
- [ ] **Step 2: Wire it in `UpdateMarkers`:** fill a table kept on `state` (e.g. `state.portalSpots`, not a new top-level local) via `ns.Portals:Spots`, convert each entry in place to canvas with `ToCanvas(x, y)` and set `half = ns.Portals.RADIUS`, pass it as `Place`'s fifth argument.
- [ ] **Step 3: Changelog.** 1.22.0 is tagged, so add a `## 1.22.1` section at the top with `### Fixed`: "- Markers on the map no longer cover a hearthstone or teleport portal: they step aside so both can be seen and hovered." (Jordan may renumber it.) It went under 1.23.0's `### Fixed` when main was merged in, as 1.23.0 was not yet released.
- [ ] **Step 4: Run** from `apps/addon`: `bun run test` → every test file passes under luajit and lua5.1. `pwsh` isn't installed here, so `check.ps1` is left to CI; run `luajit -bl RoadToSixty/Portals.lua >/dev/null && luajit -bl RoadToSixty/Map.lua >/dev/null` as the syntax check.
- [ ] **Step 5: Commit** `Map, Portals: markers step aside from portals (#22)`.

### Task 3: In game, PR, issue

- [ ] **Step 1 (Jordan or the user, in game):** the recreate steps above; expected: the dungeon marker sits beside the departure portal, both hoverable; zoomed below 2.5 nothing moves; during a replay a marker moves aside as its portal opens.
- [ ] **Step 2:** Push to `origin` (the fork) and open a PR to `Jordanburch101/road-to-sixty` `main` referencing #22, noting the in-game check still waits for Jordan, and that bullet 2 of #22 is obsolete since 79ac815.
- [ ] **Step 3:** Comment on #22: the decision (markers move, portals stay, why) and the PR link. Leave the issue open (closed at release).

## Execution

Recommended: **Native** (I implement in this session, one fresh reviewer on the whole branch at the end), since it is three small tasks that hand each other one signature each. Say "subagent-driven" instead if you want a reviewer per task.

## Verification

- `luajit tests/markerpiles_test.lua` fails before Task 1's code and passes after.
- `bun run test` in `apps/addon` green under both runtimes; CI `build` check green on the PR.
- In game per Task 3 Step 1.
