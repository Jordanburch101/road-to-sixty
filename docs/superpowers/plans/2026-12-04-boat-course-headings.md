# Boat Courses Follow the Recorded Heading Implementation Plan (#14)

> **Superseded in places:** see the spec's Design section for what shipped. The guide points became phantom spline points set from the headings, and the "behind the end" waypoint rule was narrowed to waypoints by the pier the boat has passed (the review found the plain rule dropped whole courses), with tests to match.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A boat trip's dotted sea course leaves where the recorded path stopped, along the boat's heading, and arrives where recording started again, along the arrival line, without turning back.

**Architecture:** A new pure helper, `ns.BoatHeading` in `Routes.lua`, picks a point about 100 yards along the recorded path from each end of the trip (never past the point nearest the pier). `Map.lua` passes those two points to `ns.BoatTrip`. `BoatTrip` then adds a guide point just ahead of each end, so the Catmull-Rom curve leaves and arrives along the heading, and it drops waypoints that lie behind either guide.

**Tech Stack:** Lua 5.1 / LuaJIT (WoW addon); offline tests run with `bun run test` from `apps/addon`.

**Spec:** `docs/superpowers/specs/2026-12-04-boat-course-headings-design.md` (the short design approved in conversation; Task 1 Step 0 saves it).

## Context

Issue #14 (Jordan, seen in 1.23.0): the dotted course from the X to the ring doesn't carry on from the boat's recorded line. It starts at a sharp angle, and sometimes turns back. There are two causes:
- `ns.CourseCurve` doubles the end points, so the curve leaves `a` pointed at the next waypoint.
- `BoatTrip` keeps waypoints by `CurveDistance` on the pier-to-pier curve, which can keep a waypoint that lies behind the recorded end.

Option 1 (use each trip's own headings) was picked over redrawing `COURSES`.

## Global Constraints

- `Map.lua` is near Lua's 200-local limit: add only block-local variables inside the existing boat branch. No new top-level locals.
- Nothing saved changes: no `DATA_VERSION` bump.
- No headings (nil arguments) → `BoatTrip` behaves exactly as today. All existing `tests/routes_test.lua` checks keep passing unchanged.
- Zeppelins (no course) and `ns.SeaLane` are untouched.
- Comments: plain sentences explaining why, British spelling. Commit subject `Area: what changed (#14)`, ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Values: `HEADING_YARDS = 100`. Guide distance = 10% of the straight distance from `a` to `b`, in map units.

## Review Focus

1. **An arrival where the player walks off the boat** (the path goes past the pier and away). The heading must come from the boat part only. This is pinned by a `BoatHeading` test: the walk is stopped at the point nearest the pier.
2. **A segment with a single point** (recording stopped right after it started). `BoatHeading` returns nil, and the trip is drawn as today. Pinned by a test.
3. **A route drawn flipped** (`flip` true). The headings must swap with the ends, or the course would leave the wrong end along the wrong line. Pinned by a test on the flipped trip.
4. **A heading point equal to the end** (zero length). Treat it as no heading; never divide by zero. Pinned by a test passing `aBefore == a`.
5. **The first waypoint lying behind `a`** (shots 1 and 4). It must be dropped. Pinned by the turn-back test.

---

### Task 1: `ns.BoatHeading` and heading-aware `ns.BoatTrip`

**Files:**
- Create: `docs/superpowers/specs/2026-12-04-boat-course-headings-design.md` (the approved design text from the conversation), and `docs/superpowers/plans/2026-12-04-boat-course-headings.md` (a copy of this plan)
- Modify: `apps/addon/RoadToSixty/Routes.lua` (new `BoatHeading` after `BoatRoute`; `BoatTrip` at lines 160-211 and its header comment)
- Test: `apps/addon/tests/routes_test.lua` (new checks before the SeaLane section)

**Interfaces:**
- Produces: `ns.BoatHeading(xs, ys, first, step, pierX, pierY) -> x, y | nil`. Works in world yards. `xs`/`ys` are a segment's point arrays, `first` is the trip's end index, `step` is -1 (walk back from a departure's last point) or 1 (walk forward from an arrival's first point), and `pierX, pierY` is the dock.
- Produces: `ns.BoatTrip(from, to, a, b, pierA, pierB, W, H, aBefore, bAfter)`. The two new arguments are optional `{ x, y }` in map units: a point recorded before `a`, and one recorded after `b`.

- [ ] **Step 0: Save the spec and this plan** to the two docs paths above.

- [ ] **Step 1: Write the failing tests** in `tests/routes_test.lua`:

```lua
-- BoatHeading: about HEADING_YARDS along the boat's own line, never past the pier.
local xs, ys = {}, {}
for i = 1, 10 do xs[i], ys[i] = i * 20, 0 end          -- sailing away from a pier at 0,0
local hx, hy = ns.BoatHeading(xs, ys, 10, -1, 0, 0)
check(hx == 100 and hy == 0, "departure heading 100 yards back along the boat's line")
xs, ys = { 60, 40, 20, 0, 0, 0 }, { 0, 0, 0, 0, 20, 40 } -- arrives at the pier, then walks off it
hx, hy = ns.BoatHeading(xs, ys, 1, 1, 0, 0)
check(hx == 0 and hy == 0, "arrival heading stops at the point nearest the pier")
check(ns.BoatHeading({ 5 }, { 5 }, 1, 1, 0, 0) == nil, "no heading from a single point")

-- Headings: a course leaves its start along the departure line and reaches
-- its end along the arrival line, whichever way round it is drawn.
local function Angle(p, q, u, v)   -- degrees between p->q and u->v
    local x1, y1, x2, y2 = q[1] - p[1], q[2] - p[2], v[1] - u[1], v[2] - u[2]
    local c = (x1 * x2 + y1 * y2) / math.sqrt((x1 * x1 + y1 * y1) * (x2 * x2 + y2 * y2))
    return math.deg(math.acos(math.max(-1, math.min(1, c))))
end
local swEnd, aubEnd = { 0.6936 * W, 0.6170 * H }, { 0.1725 * W, 0.2704 * H }
local swBefore, aubAfter = { swEnd[1] + 10, swEnd[2] + 2 }, { aubEnd[1] - 4, aubEnd[2] - 9 }
local sailed = ns.BoatTrip(sw, aub, swEnd, aubEnd, swPier, aubPier, W, H, swBefore, aubAfter)
local c = sailed.curve
check(sailed.flip, "Stormwind to Auberdine is drawn from its second end")
-- Flipped, the curve runs from the arrival end back to the departure end.
check(Angle(aubAfter, aubEnd, c[1], c[2]) < 5, "flipped: leaves the arrival end back along its line")
check(Angle(swEnd, swBefore, c[#c - 1], c[#c]) < 5, "flipped: reaches the departure end back along its line")
local aubBefore, swAfter = { aubEnd[1] + 3, aubEnd[2] + 8 }, { swEnd[1] + 9, swEnd[2] + 1 }
local home = ns.BoatTrip(aub, sw, aubEnd, swEnd, aubPier, swPier, W, H, aubBefore, swAfter)
c = home.curve
check(not home.flip, "Auberdine to Stormwind is drawn the way it was sailed")
check(Angle(aubBefore, aubEnd, c[1], c[2]) < 5, "leaves along the departure line")
check(Angle(c[#c - 1], c[#c], swEnd, swAfter) < 5, "arrives along the arrival line")

-- Turn-back: leaving Auberdine heading south, the course's first waypoints
-- (north of the end) lie behind it and must be dropped, so the start of
-- the curve never runs north of the end.
local south = ns.BoatTrip(aub, sw, aubEnd, swEnd, aubPier, swPier, W, H, { aubEnd[1], aubEnd[2] - 10 }, nil)
c = south.curve
for _, p in ipairs(c) do
    if p[3] <= c[#c][3] * 0.1 then
        check(p[2] >= aubEnd[2] - 1e-6, "no turning back towards a waypoint behind the end")
    end
end
-- A heading point on the end itself counts as no heading.
local same = ns.BoatTrip(sw, aub, swEnd, aubEnd, swPier, aubPier, W, H, { swEnd[1], swEnd[2] }, nil)
local plain = ns.BoatTrip(sw, aub, swEnd, aubEnd, swPier, aubPier, W, H)
check(#same.curve == #plain.curve, "a zero-length heading is ignored")
```

Before Step 3, check that the turn-back test fails against today's waypoint filter (headings ignored). If it passes, it proves nothing: move the heading until it does fail.

- [ ] **Step 2: Run the tests and see them fail**

Run (from `apps/addon`): `luajit tests/routes_test.lua`
Expected: an error, "attempt to call field 'BoatHeading' (a nil value)".

- [ ] **Step 3: Implement `ns.BoatHeading` in `Routes.lua`**, with `local HEADING_YARDS = 100`.
  - Walk from `first` by `step`.
  - Stop before any point that is farther from the pier than the point before it: the boat closes on the pier, and the walk off it moves away again.
  - Return the first point at least `HEADING_YARDS` from `xs[first], ys[first]`. If none is reached, return the last point reached, unless that is `first` itself (then return nil).
  - Header comment: why it stops at the pier (the walk off the boat, #14).

- [ ] **Step 4: Extend `ns.BoatTrip`.**
  - Take `aBefore, bAfter` as new last parameters. Add them to the flip swap as `aBefore, bAfter = bAfter, aBefore`: drawn the other way round, the point after `b` is the one behind the new `a`.
  - Treat a heading point within 1e-9 of its end as nil.
  - Unit headings: `ha = (a - aBefore)/|...|` and `hb = (bAfter - b)/|...|`. With `L = 0.1 * |b - a|`, the guides are `lead = a + ha * L` and `tail = b - hb * L`.
  - Points are `{ a, lead?, kept waypoints..., tail?, b }`.
  - A waypoint is kept when it passes the existing `da < d < db` test, and also `(w - lead)·ha > 0` (if there is a lead) and `(tail - w)·hb > 0` (if there is a tail).
  - The anchor rule is unchanged (the middle waypoint, if kept).
  - Update the header comment to describe the two arguments and the guides.

- [ ] **Step 5: Run the tests and see them pass**

Run: `luajit tests/routes_test.lua` → `Routes tests passed.`
Then `bun run test` → everything passes.

- [ ] **Step 6: Commit**

```bash
git add docs/superpowers apps/addon/RoadToSixty/Routes.lua apps/addon/tests/routes_test.lua
git commit -m "Routes: boat courses leave and arrive along the recorded heading (#14)"
```

### Task 2: Wire the headings in `Map.lua`, changelog

**Files:**
- Modify: `apps/addon/RoadToSixty/Map.lua:580-587` (the `seaTrips[n] = ns.BoatTrip(...)` call)
- Modify: `CHANGELOG.md` (add `## 1.23.1` / `### Fixed` above `## 1.23.0`)

**Interfaces:**
- Consumes: `ns.BoatHeading` and the 10-argument `ns.BoatTrip` from Task 1.

- [ ] **Step 1: In the `if fromContent and to then` block**, before the `BoatTrip` call:
  - Departure: `ns.BoatHeading(previous.x, previous.y, last, -1, from[3], from[4])`.
  - Arrival: `ns.BoatHeading(path.x, path.y, 1, 1, to[3], to[4])`.
  - Pass `ox and { fromContent(ox, oy) }` and `ix and { toContent(ix, iy) }` as the last two arguments.
  - Use names that don't shadow `bx, by` (Map.lua:571). Suggested: `ox, oy` and `ix, iy`.
  - Extend the comment at Map.lua:549-554 by one clause: each trip passes its own recorded headings.

- [ ] **Step 2: Add to CHANGELOG.md:**

```markdown
## 1.23.1

### Fixed
- Boat trips on the map now leave and arrive along the line the boat
  actually sailed, instead of setting off at an angle or turning back.
```

- [ ] **Step 3: Verify.** Run from `apps/addon`:
  - `bun run test`: all pass.
  - `./check.ps1` (if `pwsh` is installed): no new LuaLS warnings beyond the list in the root CLAUDE.md. In particular, no "too many local variables" in Map.lua.
  - Otherwise, run `luajit -bl RoadToSixty/Map.lua > /dev/null` as the syntax and locals check.

- [ ] **Step 4: Commit**

```bash
git add apps/addon/RoadToSixty/Map.lua CHANGELOG.md
git commit -m "Map: boat trips pass their recorded headings to the sea course (#14)"
```

- [ ] **Step 5: Comment on #14** (`gh issue comment 14`): what changed, the 100-yard heading rule with its stop at the pier, the 10% guide distance, and that it needs Jordan's in-game screenshots of the routes in the issue's table. Leave the issue open until the release.

## Execution

I recommend **Native** (I build it in this session, then one fresh reviewer checks the whole branch). There are only two tasks, Task 2 is a few lines that depend directly on Task 1's interface, and a mistake costs only a redraw. Subagent-driven also works if you'd rather have a review after each task.

## Verification end to end

- Offline: `bun run test` from `apps/addon`. The routes tests cover the headings, the flip, the turn-back, the zero-length heading and the arrival walk-off.
- In game (Jordan): `/reload` on the dev junction, open the map on the journey from the issue, and compare the 10 routes with the screenshots. Each course should carry straight on from the X's line and come into the ring along the arrival line. If the guides look too long or too short, tune the 10% and `HEADING_YARDS`.
- Open a pull request to `main` (an outside contribution: Jordan reviews and merges).
