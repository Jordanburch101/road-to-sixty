# Sessions, levels and dates in the range: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The journey map's range button picks All time, Sessions, Levels or Dates, and From and To buttons pick the stretch. This replaces the Today, Yesterday, 7-day and 30-day presets (#70).

**Architecture:**
- `Range.lua` (pure, no game calls but `date`) turns a journey's sessions and level snapshots into three lists of `{ from, to, label, short }` entries, and works the bounds out from a mode and two ends.
- The new `RangeBar.lua` draws the mode button and the From and To buttons on the bottom bar.
- `Map.lua` feeds `Range` the journey's sessions, from `GearTimeline.Sessions` joined across reloads, whenever it opens.
- The account-wide `sessionGap` setting sets how far apart two sessions can be and still join.

**Tech Stack:** Lua 5.1 / LuaJIT (WoW Forever client 1.60, interface 16001), the client's `MenuUtil` context menus, offline tests run by `bun scripts/test.ts` or directly with `luajit`.

**Spec:** `docs/superpowers/specs/2026-11-30-range-sessions-levels-dates-design.md`

**Starting state:** branch `range/sessions-levels-dates` (from `upstream/main` at `2210589`) already holds an uncommitted first build of most of this plan:
- `Range.lua`, `RangeBar.lua`, `Map.lua`, `StatsScreen.lua`, `Core.lua`, `Options.lua`, `RoadToSixty.toc`
- `tests/range_test.lua` (sections 1–10 and Phases)
- `CLAUDE.md`, `CHANGELOG.md`

Each task treats that code as its first draft:
1. Add the task's missing tests.
2. Run them.
3. Change code only where a test fails or the task names a change.
4. Commit that task's files.

`apps/addon/RoadToSixty/WhatsNewData.lua` is generated and git-ignored: never commit it.

All commands run from `apps/addon` unless stated.

## Global Constraints

- **Nothing in the character file changes.** `DATA_VERSION` stays 4. The setting lives in the account-wide `RoadToSixtyDB` as `sessionGap = 5`, in minutes.
- **Modes:** `Range.MODES = { { "all", "All time" }, { "session", "Sessions" }, { "level", "Levels" }, { "date", "Dates" } }`.
- **Gap choices** in Options: 2, 5, 15, 30 minutes.
- **Bounds:** inclusive, in `ns.Now()` seconds, then cut by the phase as now.
- **`Range:Key()` keeps the phase last** (`…|all`, `…|lvl`, `…|end`), because the Stats screen reads it off the end.
- **`Range.lua` makes no game calls but `date`.** Saved times use `ns.Now()`, never `time()` (`tests/clock_test.lua`).
- **`Map.lua` gains no top-level locals.** It is near Lua's limit of 200.
- **Comments are plain sentences explaining why**, in British spelling. Commit subjects are `Area: what changed (#70)`.
- **Test data is made up.** Never real SavedVariables.
- Each commit ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **A gap exactly the setting** (300 s for 5 minutes) joins the two sessions. Only a longer gap keeps them apart.
2. **A level-up while Levels is on the latest level** moves both ends to the new level, and the old level ends one second before it.
3. **Midnight while Dates is on today** moves to the new day. Yesterday becomes a whole fixed day.
4. **A friend's journey with junk level keys or times** (`levels.x = {}`, `levels[5] = { t = "soon" }`) lists only the numeric levels with numeric times, with no error.
5. **A long session list** on a client without menu scroll mode lists only the newest 30 entries, never one menu taller than the screen.

---

### Task 1: The range model (Range.lua)

**Files:**
- Modify: `apps/addon/RoadToSixty/Range.lua` (already drafted)
- Test: `apps/addon/tests/range_test.lua`
- Docs: `CLAUDE.md` file table row for `Range.lua` (already drafted)

**Interfaces:**
- Produces (used by Tasks 2 and 3):
  - `Range.MODES`, `Range.PHASES`
  - `Range.JoinSessions(sessions, gapSeconds) -> { {from, to}, ... }`. The input is `GearTimeline.Sessions` rows `{ from, to, played }` in order. The input is never changed.
  - `Range:SetJourney(id, sessions, levels)`. `sessions` come from `JoinSessions`, `levels` is `view.levels`. A different `id` from the last call resets both ends to latest.
  - `Range:Set(key, now)`. A different key from the last call resets both ends.
  - `Range:SetEnd(which, i, now)`. `which` is `"from"` or `"to"`. Picking the latest stores `nil`. When the ends would cross, the other end moves to the same entry.
  - `Range:Entries() -> { {from, to, label, short}, ... }`, oldest first.
  - `Range:EndIndex(which) -> number`.
  - `Range:RawBounds(now) -> from, to`: `nil, nil` for all time, `1, 0` for an empty list. `to` is never later than `now`.
  - `Range:Label()`, which returns one of:
    - `"Session #2"`
    - `"Sessions #1 to #2"`
    - `"Level 3"`
    - `"Level 1 to 2"`
    - `"Dates <short> to <short>"`
    - the mode name when the list is empty
  - `Range:ModeLabel()`
  - `Range:Key()`: `"all|<phase>"` or `"<mode>:<fromIndex>-<toIndex>|<phase>"`
  - Kept unchanged: `Range:CacheKey()`, `Range:Refresh(now)`, `Range:SetCap(t)`, `Range:SetPhase(key, now)`, `Range:PhaseLabel()`, `Range:Has(t)`, `Range:IsAll()`, `Range:TrimPaths(paths)`.

- [ ] **Step 1: Add the missing tests to `tests/range_test.lua`**, before the Phases block, as a section `-- 11. Edges` that uses the file's `joined`, `levels`, `raw`, `midnight`, `clock`, `H` and `DAY`:

```lua
-- 11. Edges.
check(#Range.JoinSessions(raw, 60) == 2, "a gap exactly the setting joins")           -- raw[2] to raw[3] is 60 s
check(#Range.JoinSessions({ { 0, 100, 0 }, { 400, 500, 0 } }, 300) == 1, "300 s apart joins at 300")
check(#Range.JoinSessions({ { 0, 100, 0 }, { 401, 500, 0 } }, 300) == 2, "301 s apart stays apart")
-- A level up while on the latest level moves both ends on.
Range:SetJourney("me", joined, levels)
Range:Set("level", clock)
local more = { [1] = levels[1], [2] = levels[2], [3] = levels[3], [4] = { t = clock + 60 } }
Range:SetJourney("me", joined, more)
Range:Refresh(clock + 120)
check(Range.from == clock + 60 and Range:Label() == "Level 4", "the latest level follows a level up")
Range:SetEnd("from", 3, clock + 120)
check(Range.from == midnight + 600 and Range.to == clock + 120, "level 3 to the current level")
Range:SetEnd("to", 3, clock + 120)
check(Range.to == clock + 59, "level 3 ends a second before 4")
-- Midnight while on today moves to the new day.
local later = Range.JoinSessions({ raw[1], raw[2], { midnight + 120, midnight + DAY + 600, 0 } }, 300)
Range:SetJourney("me", later, levels)
Range:Set("date", midnight + DAY + 600)
check(Range.from == midnight + DAY and Range.to == midnight + DAY + 600, "today after midnight is the new day")
Range:SetEnd("from", #Range:Entries() - 1, midnight + DAY + 600)
Range:SetEnd("to", #Range:Entries() - 1, midnight + DAY + 600)
check(Range.from == midnight and Range.to == midnight + DAY - 1, "yesterday is one whole fixed day")
-- A friend's junk level keys and times are left out.
Range:SetJourney("friend2", joined, { [1] = { t = 10 }, x = {}, [5] = { t = "soon" }, [6] = 7 })
Range:Set("all", clock)
Range:Set("level", clock)
check(#Range:Entries() == 1, "only numeric levels with numeric times, got " .. #Range:Entries())
Range:SetJourney("me", joined, levels)
```

- [ ] **Step 2: Run the tests**

Run: `luajit tests/range_test.lua && lua5.1 tests/range_test.lua`
Expected: `Range tests passed.` twice. If a check prints `FAIL:`, fix `Range.lua`, not the test. The spec's tables above are the source of truth.

- [ ] **Step 3: Run the whole suite**

Run: `for t in tests/*_test.lua; do luajit $t >/dev/null && lua5.1 $t >/dev/null || echo "FAILED $t"; done`
Expected: no `FAILED` lines. `pure_test.lua` and `clock_test.lua` are included.

- [ ] **Step 4: Commit**

```bash
git add RoadToSixty/Range.lua tests/range_test.lua ../../CLAUDE.md
git commit -m "Range: sessions, levels and dates with From and To ends (#70)"
```

### Task 2: The range buttons and the map (RangeBar.lua, Map.lua, StatsScreen.lua)

**Files:**
- Create: `apps/addon/RoadToSixty/RangeBar.lua` (already drafted)
- Modify:
  - `apps/addon/RoadToSixty/RoadToSixty.toc`: `RangeBar.lua` after `Range.lua`
  - `apps/addon/RoadToSixty/Map.lua`: the range block in `CreateWindow`, and `Map:OpenNow` next to `ns.Range:SetCap`
  - `apps/addon/RoadToSixty/StatsScreen.lua`, around line 1810 and the label at around 1786
  - `CLAUDE.md`: `RangeBar.lua` row
  - `CHANGELOG.md`: a bullet under `## 1.21.0` → `### New`
- Test: `tests/release_load.lua` (load in toc order). This task's behaviour is checked in game in Task 4.

**Interfaces:**
- Consumes: everything Task 1 produces. `GearTimeline.Sessions(events, finish)`. Map's local `CreateButton(width, text, onClick)`.
- Produces:
  - `ns.RangeBar:Create(parent, CreateButton, onChange) -> frame`. The frame's width is the visible buttons' width. Map anchors `infoText` to it.
  - `ns.RangeBar:Update()`
  - `RangeBar.MENU_CAP = 30`
  - `RangeBar.Window(first, last, canScroll) -> first, last`: the indices a From or To menu lists.

- [ ] **Step 1: Write the failing test** `tests/rangebar_test.lua`, for the menu window. Load `RoadToSixty/RangeBar.lua` with a stub `ns`, as `range_test.lua` loads `Range.lua`. `CreateFrame` is only called in `Create`.

```lua
assert(loadfile("RoadToSixty/RangeBar.lua"))("RoadToSixty", ns)
local W = ns.RangeBar.Window
local a, b = W(1, 37, true);   check(a == 1 and b == 37, "a scrolling menu lists them all")
a, b = W(1, 37, false);        check(a == 8 and b == 37, "without scrolling, the newest 30")
a, b = W(5, 20, false);        check(a == 5 and b == 20, "a short list is left whole")
a, b = W(1, 1, false);         check(a == 1 and b == 1, "one entry")
```

End the file with the same pass/fail footer as `range_test.lua`.

- [ ] **Step 2: Run it to make sure it fails**

Run: `luajit tests/rangebar_test.lua`
Expected: an error, `attempt to call a nil value (field 'Window')`.

- [ ] **Step 3: Implement `RangeBar.Window(first, last, canScroll)` in `RangeBar.lua`** and use it in `EndClick`, passing `root.SetScrollMode ~= nil`. The window keeps the `MENU_CAP` newest entries, which are the highest indices. Give `MENU_CAP` a `shortcut:` comment: the older entries can't be reached without scroll mode, so this is upgraded to paging if a client lacks it.

- [ ] **Step 4: Run it to make sure it passes**

Run: `luajit tests/rangebar_test.lua && lua5.1 tests/rangebar_test.lua`
Expected: `RangeBar tests passed.` twice.

- [ ] **Step 5: Check `Map.lua` against the interfaces.**
  - The range block is one `ns.RangeBar:Create(frame, CreateButton, function() Map:Open() end)`, anchored `LEFT` to `speedButton`, with `infoText` anchored to the bar.
  - `OpenNow` works out `finish` as `ns.Now()` for `ns.view == ns.char`, and otherwise as the last event's time (0 when there are no events).
  - It calls `ns.Range:SetJourney(ns.view.journeyId or ns.view, ns.Range.JoinSessions(ns.GearTimeline.Sessions(events, finish), ns.db.sessionGap * 60), ns.view.levels)` before `ns.Range:Refresh()`, then `ns.RangeBar:Update()`.
  - Check no top-level `local` was added: `git diff -U0 RoadToSixty/Map.lua | grep -c '^+local '` prints `0`.

- [ ] **Step 6: Check `StatsScreen.lua`.**
  - It calls `ns.Range:RawBounds(ns.Now())` where it called `ns.Range.Bounds(ns.Range.key, ns.Now())`.
  - The phase label lowers only the first letter: `label:sub(1, 1):lower() .. label:sub(2)`.
  - `grep -n 'Range.Bounds\|PRESETS' RoadToSixty/*.lua` prints nothing.

- [ ] **Step 7: Load test**

Run: `luajit scripts/whatsnew-data.lua ../../CHANGELOG.md RoadToSixty/WhatsNewData.lua && luajit tests/release_load.lua RoadToSixty`
Expected: `Release load test passed: 83 files loaded from RoadToSixty.`

- [ ] **Step 8: Commit**

```bash
git add RoadToSixty/RangeBar.lua RoadToSixty/RoadToSixty.toc RoadToSixty/Map.lua RoadToSixty/StatsScreen.lua tests/rangebar_test.lua ../../CLAUDE.md ../../CHANGELOG.md
git commit -m "Map: the range button picks sessions, levels or dates, with From and To (#70)"
```

### Task 3: The session gap setting (Core.lua, Options.lua)

**Files:**
- Modify:
  - `apps/addon/RoadToSixty/Core.lua`: `defaults`, `sessionGap = 5`
  - `apps/addon/RoadToSixty/Options.lua`: a "Sessions" section before "Gear screen"
  - `apps/addon/RoadToSixty/Map.lua`: `Map:Reopen()` beside `Map:Toggle()`
- Test: `tests/core_test.lua`

**Interfaces:**
- Consumes: Task 2's map open path, which reads `ns.db.sessionGap`.
- Produces:
  - `ns.db.sessionGap`: minutes, default 5.
  - `Map:Reopen()`: opens the map again only if it is showing.

- [ ] **Step 1: Write the failing test** in `tests/core_test.lua`, right after section 1's checks (`local ns = Load(nil)` … `ns.Now() == 2000`). Then add a load of an existing account file that has no `sessionGap` yet:

```lua
check(ns.db.sessionGap == 5, "sessions join within 5 minutes by default")
ns = Load(nil, { greet = false })
check(ns.db.sessionGap == 5 and ns.db.greet == false, "an older account file gains the default and keeps its own")
```

- [ ] **Step 2: Run it**

Run: `luajit tests/core_test.lua`
Expected: PASS, because the draft already has the default. If it prints `FAIL`, add `sessionGap = 5` to `defaults` with its comment.

- [ ] **Step 3: Check `Options.lua`.**
  - The row uses the existing `choices` pattern with `{ 2, "2 minutes", … }`, `{ 5, … }`, `{ 15, … }`, `{ 30, … }`.
  - `get` returns `ns.db.sessionGap`.
  - `set` stores the minutes and calls `ns.Map:Reopen()`.

- [ ] **Step 4: Run the whole suite and the load test** (the commands from Task 1 Step 3 and Task 2 Step 7).
Expected: no `FAILED`, and the load test passes.

- [ ] **Step 5: Commit**

```bash
git add RoadToSixty/Core.lua RoadToSixty/Options.lua RoadToSixty/Map.lua tests/core_test.lua
git commit -m "Options: how far apart two sessions may be and still count as one (#70)"
```

### Task 4: In game

Done by your human partner, with the game closed for steps 1 and 2.

**Files:** none changed unless a check fails. A fix goes back to the task that owns the file, with a test where one can be written.

- [ ] **Step 1: Back up and link.**
  - Move the game's `Interface/AddOns/RoadToSixty` to `~/Documents/projects/backups/RoadToSixty-1.20.13`.
  - Copy every `RoadToSixty.lua` SavedVariables file beside it.
  - Run `ln -s ~/Documents/projects/road-to-sixty/apps/addon/RoadToSixty "<game>/Interface/AddOns/RoadToSixty"`.
  - Start the game, then check the AddOns folder entry is still a link.
- [ ] **Step 2: Sessions.** `/rts map`, then pick Sessions. The map, History, replay bar, Gear screen and Stats screen show only this session. `/reload` and reopen: the session hasn't changed.
- [ ] **Step 3: From and To.**
  - Move From back.
  - Check the To menu lists nothing before From.
  - Check the menus list newest first.
  - Check a long session list scrolls, or shows 30.
- [ ] **Step 4: Levels and Dates.**
  - Levels shows the current level.
  - Dates shows today.
  - The Stats screen header reads, e.g., "Levelling, dates 28 Nov to 30 Nov" for a capped character.
- [ ] **Step 5: Gap setting.** Change the gap in Options (AddOns → Road to Sixty) with the map open. The Sessions list changes at once.
- [ ] **Step 6: Another journey.** Open an alt's or a friend's journey from Characters. From and To reset to that journey's latest.
- [ ] **Step 7: Screenshots** of the bar in each mode, for the pull request.
