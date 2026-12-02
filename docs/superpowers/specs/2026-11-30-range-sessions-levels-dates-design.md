# Journey map: sessions, levels and dates in the range

Issue #70, left over from the date range (#66): a custom range, and "this session". The range button on the journey map's bottom bar picks one of four modes: All time, Sessions, Levels or Dates. For the last three, From and To buttons beside it pick where the stretch starts and ends. This replaces the presets #66 shipped: Today, Yesterday, Last 7 days and Last 30 days.

## What it is for

A player wants to look back at one stretch of their journey: tonight's play, last weekend, or levels 20 to 30. They want to see it on the map, in History, in the replay, on the Gear screen and in the Stats screen. The presets only count back from today. Nothing picks a session, a run of levels or a set of days in the past.

**Success:**
- Picking Sessions shows the session being played in one click.
- Any stretch of sessions, levels or days played can be picked in two more clicks.
- Every screen follows it, as it follows the date range now.

**Failure, even if it works:**
- A /reload splits "this session" into pieces.
- A range that runs backwards.
- Lists full of days the character never played.
- A range control that can only be reached from the map screen.
- Anything that changes what is saved, and with it the sync.

## Decisions (chazragg, 2026-11-30)

- **Four modes on the existing range button:** All time, Sessions, Levels, Dates.
  - Today, Yesterday, Last 7 days and Last 30 days go: Dates covers them.
  - "This session" is Sessions with both ends on the latest.
- **From and To buttons** appear beside the range button for Sessions, Levels and Dates, and hide for All time. They stay on the bottom bar because it shows on every screen, and the side panel doesn't show on the Gear and Stats screens.
- **Both ends start on the latest entry:** this session, the current level, today. The player widens the stretch by moving From back.
- **A stretch is one continuous span**, never a set with gaps.
- **One session across reloads.** A session that starts within a set number of minutes of the last one's end is the same session. The default is 5 minutes, and Options offers 2, 5, 15 or 30.
- **One pull request.**

## Approaches considered

- **A Range tab on the side panel**, with the presets, the phase and a picker. It has room for detail, but it can't be reached on the Gear and Stats screens, where the panel is hidden. Dropped.
- **A popup window** from a "Custom…" menu entry, with Days, Sessions and Levels tabs and From and To dropdowns. It's clear, but it's a window of its own for a choice the bottom bar can hold. Dropped.
- **Submenus** (Custom → Sessions → From → …). No new frames, but four clicks deep for every change. Dropped.
- **Extend the bottom-bar button**, with From and To buttons that appear when needed. It works the same on every screen and keeps the menu short. **Picked.**

## How it behaves

The bounds are inclusive, in `ns.Now()` seconds. The phase (Whole journey, Levelling, Endgame) still cuts them afterwards, as it does now.

| Mode | An entry | From | To |
|---|---|---|---|
| Sessions | a play session, reloads joined | its start | its end, or now while it's still going |
| Levels | a level the journey has a snapshot for | when it was reached | one second before the next level was reached, or now for the current level |
| Dates | a day with any play, a session over midnight counting for both days | its midnight (Range.lua's `Midnight`, right on clock-change days) | one second before the next midnight, or now for today |

- **Lists hold only what the journey has.** Menus list entries newest first. From lists only entries up to To, and To only entries from From, so the range can't run backwards.
- **The latest moves on.** An end on the latest entry follows the journey as it grows: a new session, a level-up, midnight.
- **Another journey** (an alt, a friend) keeps the mode and puts both ends back on that journey's latest entry, because index numbers mean nothing across journeys.
- **An empty list** (a mode with nothing recorded) shows nothing, with the map's existing "Nothing recorded in this range."
- **A journey that isn't the player's own** has its sessions end at its last event, not at now.

## Constraints

- **Nothing in the character file changes**, so there's no `DATA_VERSION` bump and the sync is untouched. The gap setting is account-wide, in `RoadToSixtyDB`.
- **`Range.lua` keeps to `date` only**, no game calls, so it stays tested offline in `tests/range_test.lua` under LuaJIT and Lua 5.1.
- **`Map.lua` is near Lua's limit of 200 locals.** The buttons go in a file of their own, and `Map.lua` gains no top-level locals.
- **Other code reads `Range:Key()`.** The Stats screen reads the phase off the end of it (`|lvl`, `|end`), so the phase stays last.
- **Sessions come from the existing `GearTimeline.Sessions`**, which is already pure. The player's own journey runs to now, and another journey to its last event.
- **A friend's journey is untrusted data.** The level list keeps only number keys with a number time.

## Left to the builder

- Wording of menu entries and button text, within the bottom bar's width.
- Scrolling long menus: use the menu's scroll mode where the client has it. Nothing in the add-on uses it yet, so check it in game. If it's missing, cap the list.
- The click-to-cycle fallback for clients without `MenuUtil`, kept as the current button has it.
- The player-facing changelog line under the next version.
