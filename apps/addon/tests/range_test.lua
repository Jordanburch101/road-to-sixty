-- Offline test of Range.lua. Run with LuaJIT from apps/addon:
-- luajit tests/range_test.lua

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

date = os.date
local ns = {}
local clock = os.time({ year = 2026, month = 10, day = 22, hour = 15, min = 30, sec = 10 })
ns.Now = function() return clock end
assert(loadfile("RoadToSixty/Range.lua"))("RoadToSixty", ns)
local Range = ns.Range
local DAY = 86400
local midnight = os.time({ year = 2026, month = 10, day = 22, hour = 0, min = 0, sec = 0 })

-- 1. All time by default: everything is in, paths are not copied.
check(Range:IsAll() and Range:Has(0) and Range:Has(clock), "all time holds everything")
local paths = {
    { c = 0, m = "w", x = { 1, 2, 3 }, y = { 1, 2, 3 }, t = { midnight - 2 * DAY, midnight - 3600, midnight + 60 } },
    { c = 0, m = "t", j = "h", x = { 4, 5 }, y = { 4, 5 }, t = { midnight + 120, midnight + 180 } },
    { c = 1, m = "w", x = { 6 }, y = { 6 }, t = {} },     -- from before the journey copy: no times
}
check(Range:TrimPaths(paths) == paths, "all time returns the paths themselves")

-- A deep copy of the paths, to prove trimming changes none of them.
local function Snapshot(list)
    local copy = {}
    for k, v in pairs(list) do copy[k] = type(v) == "table" and Snapshot(v) or v end
    return copy
end
local function Same(a, b)
    for k, v in pairs(a) do
        if type(v) == "table" then
            if type(b[k]) ~= "table" or not Same(v, b[k]) then return false end
        elseif b[k] ~= v then
            return false
        end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end
local before = Snapshot(paths)

-- A made-up journey: three play sessions, the last two a /reload apart,
-- and the levels reached.
local H = 3600
local events = {
    { midnight - 2 * DAY + 10 * H, "on" }, { midnight - 2 * DAY + 12 * H, "off" },  -- two days ago
    { midnight - 3600, "on" }, { midnight + 60, "off" },                            -- over last midnight
    { midnight + 120, "on" }, { clock, "lvl" },                                     -- a /reload, still on
}
local raw = {   -- as GearTimeline.Sessions gives them for these events, finish = clock
    { midnight - 2 * DAY + 10 * H, midnight - 2 * DAY + 12 * H, 0 },
    { midnight - 3600, midnight + 60, 0 },
    { midnight + 120, clock, 0 },
}
local levels = {
    [1] = { t = midnight - 2 * DAY + 10 * H },
    [2] = { t = midnight - 2 * DAY + 11 * H },
    [3] = { t = midnight + 600 },
    bad = { t = 5 },             -- not a level: left out
}

-- 2. Sessions a /reload apart join into one; a longer gap does not.
local joined = Range.JoinSessions(raw, 5 * 60)
check(#joined == 2 and joined[2][1] == midnight - 3600 and joined[2][2] == clock, "a /reload joins two sessions")
check(#Range.JoinSessions(raw, 59) == 3, "a gap longer than the setting keeps them apart")
check(#Range.JoinSessions({}, 300) == 0, "no sessions")
check(raw[2][2] == midnight + 60, "joining changes none of the sessions given")
Range:SetJourney("me", joined, levels)

-- 3. Sessions: both ends start on the latest, which runs to now.
Range:Set("session", clock)
check(Range.from == midnight - 3600 and Range.to == clock and Range.toNow, "this session, to now")
local function DayOf(t) return os.date("%d %b", t) end
check(Range:Label() == "Session #2, " .. DayOf(midnight - 3600) and Range:ModeLabel() == "Sessions",
    "the session's label, with its day, got " .. Range:Label())
local trimmed = Range:TrimPaths(paths)
check(#trimmed == 2 and #trimmed[1].x == 2 and trimmed[1].x[1] == 2, "a path cut to its points in the session")
check(Same(paths, before), "trimming changes none of the paths")
check(trimmed[2].j == "h" and #trimmed[2].x == 2, "a path wholly inside keeps its jump")
Range:SetEnd("from", 1, clock)
check(Range.from == midnight - 2 * DAY + 10 * H and Range.to == clock, "from the first session")
check(Range:Label() == ("Sessions #1 to #2, %s to %s"):format(DayOf(midnight - 2 * DAY), DayOf(midnight - 3600))
    and Range:Key() == "session:1-latest|all", "the label and the key, got " .. Range:Label() .. " " .. Range:Key())
Range:SetEnd("to", 1, clock)
check(Range.to == midnight - 2 * DAY + 12 * H and not Range.toNow, "to the first session's end")
check(not Range:Has(midnight), "nothing after the end")
-- A From after To brings To along, and To before From brings From.
Range:SetEnd("from", 2, clock)
check(Range:EndIndex("to") == 2, "To moves up to From")
Range:SetEnd("to", 1, clock)
check(Range:EndIndex("from") == 1, "From moves down to To")

-- 4. Latest moves on: a new session after this one.
Range:Set("all", clock)
Range:Set("session", clock)
local grown = Range.JoinSessions({ raw[1], raw[2], raw[3], { clock + 2 * H, clock + 3 * H, 0 } }, 300)
Range:SetJourney("me", grown, levels)
Range:Refresh(clock + 3 * H)
check(Range.from == clock + 2 * H and Range:Label():find("^Session #3, ") ~= nil, "this session follows a new login")

-- 5. Levels: from reaching one to just before reaching the next; the
-- current one runs to now.
Range:SetJourney("me", joined, levels)
Range:Set("level", clock)
check(Range.from == midnight + 600 and Range.to == clock and Range:Label() == "Level 3", "the current level")
Range:SetEnd("from", 1, clock)
Range:SetEnd("to", 2, clock)
check(Range.from == midnight - 2 * DAY + 10 * H and Range.to == midnight + 599, "levels 1 to 2 end as 3 is reached")
check(Range:Label() == "Level 1 to 2", "the levels' label, got " .. Range:Label())

-- 6. Dates: the days played, a session over midnight counting for both.
Range:Set("date", clock)
check(#Range:Entries() == 3, "three days played, got " .. #Range:Entries())
check(Range.from == midnight and Range.to == clock, "today, to now")
Range:SetEnd("from", 1, clock)
Range:SetEnd("to", 2, clock)
check(Range.from == midnight - 2 * DAY and Range.to == midnight - 1, "from two days ago to yesterday's end")
check(Range:Label():find("^Dates ") ~= nil, "the dates' label")
-- The start stays put through the day, and today moves on after midnight.
Range:Set("all", clock)
Range:Set("date", clock)
local first = Range:CacheKey()
Range:Refresh(clock + 600)
check(Range:CacheKey() == first, "today keeps its cache key ten minutes on")

-- 7. Another journey puts both ends back on its latest.
Range:Set("session", clock)
Range:SetEnd("from", 1, clock)
Range:SetJourney("friend", joined, levels)
Range:Refresh(clock)
check(Range:EndIndex("from") == 2, "another journey starts on its latest session")

-- 8. A mode with nothing in it holds nothing; a missing time is outside
-- any range but all time.
Range:SetJourney("empty", {}, {})
Range:Set("session", clock)
check(#Range:TrimPaths(paths) == 0 and not Range:Has(nil) and not Range:Has(clock), "nothing in the range")
check(Range:Label() == "Sessions", "an empty mode's label")
check(Same(paths, before), "still unchanged")
Range:SetJourney("me", joined, levels)

-- 9. Back to all time.
Range:Set("all", clock)
check(Range:IsAll() and Range:TrimPaths(paths) == paths and Range:Has(nil), "all time again")

-- 10. A day the clocks go forward an hour at 02:00 (a 23 hour day): the
-- day played still starts at that day's midnight and is a whole day.
local dayStart = math.floor(1790000000 / DAY) * DAY     -- a midnight, in the made-up zone's time
local switch = dayStart + 2 * 3600
local realDate = date
date = function(format, t)
    if format ~= "*t" then return realDate(format, t) end
    return os.date("!*t", t + (t >= switch and 3600 or 0))
end
local afternoon = dayStart + 15 * 3600                   -- 16:00 there
Range:SetJourney("dst", { { dayStart - DAY + 15 * 3600, afternoon } }, {})
Range:Set("date", afternoon)
check(Range.from == dayStart, "today from that day's midnight, got " .. (Range.from - dayStart))
Range:SetEnd("to", 1, afternoon)
check(Range.from == dayStart - DAY and Range.to == dayStart - 1, "the day before is a whole day")
date = realDate
Range:SetJourney("me", joined, levels)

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

-- 12. The player's own session in progress runs on to now, with no new
-- lists: LiveMap only refreshes the range, every quarter second.
Range:SetJourney("live", joined, levels, true)
Range:Set("all", clock)
Range:Set("session", clock)
local liveKey = Range:CacheKey()
Range:Refresh(clock + 1)
check(Range.toNow and Range:Has(clock + 1) and Range:CacheKey() == liveKey, "this session runs on to now")
check(not Range:Entries()[2][3]:find("inf"), "its label keeps the length it had, got " .. Range:Entries()[2][3])
check(#Range.lists.date == 3, "the days played are counted as before")
Range:SetJourney("me", joined, levels)

-- 13. A level up while the map is open: the levels shown need new lists,
-- which LiveMap asks for by building the map again, once.
Range:SetJourney("me", joined, levels)
Range:Set("level", clock)
check(not Range:LevelsChanged(levels), "no level up, nothing to build")
local up = { [1] = levels[1], [2] = levels[2], [3] = levels[3], [4] = { t = clock + 60 } }
check(Range:LevelsChanged(up), "a level up while showing levels")
Range:SetJourney("me", joined, up)
check(not Range:LevelsChanged(up), "built again once, then settled")
Range:Set("session", clock)
check(not Range:LevelsChanged({ [9] = { t = 1 } }), "other modes don't follow levels")
Range:SetJourney("me", joined, levels)

-- 14. A level's snapshot can be taken late (at the next login on a PC
-- that missed the level up), so a level starts at its "lvl" event when
-- there is one, as the replay bar's level bands do.
local lateLevels = { [1] = { t = 100 }, [2] = { t = 5000 }, [3] = { t = 9000 } }
local lvlEvents = { { 100, "on" }, { 1000, "lvl", 0, 0, 0, 2 }, { 3000, "lvl", 0, 0, 0, 3 }, { 4000, "lvl", 0, 0, 0, 3 } }
Range:SetJourney("late", joined, lateLevels, false, lvlEvents)
Range:Set("all", 9999)
Range:Set("level", 9999)
check(Range.from == 3000, "level 3 starts at its first level up, not its late snapshot, got " .. tostring(Range.from))
Range:SetEnd("from", 1, 9999)
Range:SetEnd("to", 1, 9999)
check(Range.from == 100 and Range.to == 999, "level 1 ends a second before the level up to 2, got " .. tostring(Range.to))
Range:SetEnd("to", 2, 9999)
check(Range.to == 2999, "level 2 ends a second before the level up to 3")
Range:SetJourney("late2", joined, lateLevels, false, { { 50, "lvl", 0, 0, 0, "x" }, { "soon", "lvl", 0, 0, 0, 2 } })
Range:Set("all", 9999)
Range:Set("level", 9999)
check(#Range:Entries() == 3 and Range:Entries()[2][1] == 5000, "a junk level up is left out, the snapshot used")
-- A late snapshot can also come after the next level's start, with or
-- without a level up for that next level (#211): no level may end before
-- it starts, and no level may start before the one under it.
local function InOrder(name, levels, events)
    Range:SetJourney(name, joined, levels, false, events)
    Range:Set("all", 9999)
    Range:Set("level", 9999)
    local list = Range:Entries()
    for i, entry in ipairs(list) do
        check(entry[2] >= entry[1], name .. ": level " .. entry[5] .. " ends at " .. entry[2] .. ", before its start " .. entry[1])
        if list[i + 1] then
            check(list[i + 1][1] >= entry[1], name .. ": level " .. list[i + 1][5] .. " starts before level " .. entry[5])
        end
    end
    check(#list == 3, name .. ": every level listed, got " .. #list)
end
InOrder("late3", { [1] = { t = 100 }, [2] = { t = 5000 }, [3] = { t = 4000 } })
InOrder("late4", lateLevels, { { 3000, "lvl", 0, 0, 0, 3 } })
Range:SetJourney("me", joined, levels)

-- 15. Nothing past the journey's end: a friend's session in the future is
-- left out, one running past the end is cut there.
local future = Range.JoinSessions({ { 100, 200, 0 }, { 500, 900, 0 }, { 5000, 6000, 0 } }, 60, 600)
check(#future == 2 and future[2][2] == 600, "sessions cut at the journey's end")
-- The player's own journey always has a session to now: one opened this
-- very second (too short for GearTimeline.Sessions) starts at now, or
-- joins the last within the gap; nothing is added for another journey.
local fresh = Range.JoinSessions({ { 100, 200, 0 } }, 60, 1000, true)
check(#fresh == 2 and fresh[2][1] == 1000 and fresh[2][2] == 1000, "a login this second starts a session at now")
local reloaded = Range.JoinSessions({ { 100, 200, 0 } }, 60, 230, true)
check(#reloaded == 1 and reloaded[1][2] == 230, "a /reload this second joins the session before")
check(#Range.JoinSessions({}, 60, 1000, true) == 1, "a journey with no sessions has this one")
check(#Range.JoinSessions({ { 100, 200, 0 } }, 60, 1000) == 1, "another journey gains none")
check(#Range.JoinSessions({ { 100, 1000, 0 } }, 60, 1000, true) == 1, "a session already to now is left alone")

-- 16. Lists keep the newest MAX_ENTRIES, sessions with their own numbers,
-- so a friend's journey with endless sessions stays cheap.
local saved = Range.MAX_ENTRIES
Range.MAX_ENTRIES = 3
local many = {}
for i = 1, 5 do
    local start = os.time({ year = 2026, month = 10, day = 22 + i, hour = 0, min = 0, sec = 0 })
    many[i] = { start, start + 600 }
end
Range:SetJourney("many", many, levels)
Range:Set("all", clock)
Range:Set("session", clock)
local list = Range:Entries()
check(#list == 3 and list[1][4]:find("^#3 ") ~= nil and list[3][4]:find("^#5 ") ~= nil,
    "the newest three sessions, numbered #3 to #5")
Range:Set("date", clock)
check(#Range:Entries() == 3 and Range:Entries()[1][1] == many[3][1], "the newest three days")
Range.MAX_ENTRIES = saved

-- 17. Ends on the latest are named so in the key, so a new session leaves
-- the key (and the map's view kept under it) as it was.
Range:SetJourney("me", joined, levels)
Range:Set("all", clock)
Range:Set("session", clock)
local keyBefore = Range:Key()
Range:SetJourney("me", grown, levels)
Range:Refresh(clock + 3 * H)
check(Range:Key() == keyBefore and Range:Key() == "session:latest-latest|all", "a new session keeps the key")
Range:Set("all", clock)
Range:SetJourney("me", joined, levels)

-- 18. Another character's path beside this one: in Levels mode its own
-- levels with the same numbers; Sessions and Dates by the clock (nil).
local altLevels = { [1] = { t = 50000 }, [2] = { t = 60000 }, [3] = { t = 70000 }, [4] = { t = 80000 } }
Range:SetJourney("me", joined, levels)
Range:Set("all", clock)
Range:Set("level", clock)
Range:SetEnd("from", 2, clock)
Range:SetEnd("to", 3, clock)
local f, t = Range:OtherBounds(altLevels)
check(f == 60000 and t == 79999, "an alt's own levels 2 to 3, got " .. tostring(f) .. " " .. tostring(t))
local altPaths = { { c = 0, m = "w", x = { 1, 2, 3 }, y = { 1, 2, 3 }, t = { 55000, 65000, 85000 } } }
local altTrimmed = Range:TrimPaths(altPaths, f, t)
check(#altTrimmed == 1 and #altTrimmed[1].x == 1 and altTrimmed[1].t[1] == 65000, "its path cut at its own levels")
f, t = Range:OtherBounds({ [1] = { t = 50000 } })
check(f == 1 and t == 0, "an alt that never reached those levels shows nothing")
Range:Set("session", clock)
check(Range:OtherBounds(altLevels) == nil, "sessions go by the clock")
Range:Set("all", clock)
check(Range:OtherBounds(altLevels) == nil, "all time cuts nothing")

-- Phases: levelling up to the cap, the endgame after it, and with a range both.
Range:SetCap(midnight - DAY)
Range:SetPhase("end", clock)
Range:Set("all", clock)
check(not Range:IsAll() and Range.from == midnight - DAY + 1 and Range.to == math.huge, "the endgame runs from the cap")
check(Range:Has(clock) and not Range:Has(midnight - DAY), "the endgame holds only what came after the cap's second")
Range:SetPhase("lvl", clock)
check(Range.from == 0 and Range.to == midnight - DAY and Range:Has(0) and Range:Has(midnight - DAY) and not Range:Has(clock),
    "levelling runs to the cap, its second included")
Range:Set("date", clock)
check(Range.from == midnight and Range.to == midnight - DAY and not Range:Has(clock), "levelling today, after the cap, holds nothing")
Range:SetPhase("end", clock)
check(Range.from == midnight and Range.to == clock, "the endgame today is today")
check(Range:Key() == "date:latest-latest|end" and Range:PhaseLabel() == "Endgame", "the key and the label")
-- The cap is cut where the Levels list starts the cap level, at its level
-- up, not at a snapshot taken later (#211): "Level 60" and "Endgame" agree.
Range:SetJourney("cap", joined, { [59] = { t = 1000 }, [60] = { t = 5030 } }, false,
    { { 1000, "lvl", 0, 0, 0, 59 }, { 5000, "lvl", 0, 0, 0, 60 } })
check(Range:LevelStart(61) == nil, "a level not reached has no start")
Range:SetCap(Range:LevelStart(60))
Range:Set("all", 9000)
check(Range.capAt == 5000, "the cap is reached at the level up to 60, got " .. tostring(Range.capAt))
Range:SetPhase("end", 9000)
check(Range.from == 5001, "the endgame starts the second after the level up, got " .. tostring(Range.from))
Range:Set("level", 9000)
Range:SetPhase("lvl", 9000)
check(Range.from == 5000 and Range.to == 5000, "level 60 in levelling is the level up's second, got "
    .. tostring(Range.from) .. " to " .. tostring(Range.to))
Range:SetJourney("me", joined, levels)
-- The map's open cache: a range ending now keeps its key as the clock
-- runs; one with a fixed end does not share it.
Range:SetPhase("all", clock)
Range:Set("session", clock)
local nowKey = Range:CacheKey()
-- The map works the sessions out again at each open, the open one to now.
Range:SetJourney("me", Range.JoinSessions({ raw[1], raw[2], { midnight + 120, clock + 600, 0 } }, 300), levels)
Range:Refresh(clock + 600)
check(Range:CacheKey() == nowKey, "this session keeps its cache key ten minutes on")
Range:SetEnd("to", 1, clock)
check(Range:CacheKey() ~= nowKey and Range:CacheKey():find("|" .. (midnight - 2 * DAY + 12 * H), 1, true) ~= nil,
    "a fixed end is in its key")
Range:Set("all", clock)
Range:SetCap(midnight - DAY)
Range:SetPhase("lvl", clock)
check(Range:CacheKey():find("|" .. (midnight - DAY), 1, true) ~= nil, "levelling ends at the cap, not now")
Range:SetPhase("all", clock)
Range:Set("all", clock)
check(Range:CacheKey() == "all|all|0|0", "all time")
Range:SetCap(nil)
Range:Set("all", clock)
check(Range:IsAll() and Range:Key() == "all|all" and Range:PhaseLabel() == "Whole journey",
    "without the cap, every phase is the whole journey")
Range:SetPhase("all", clock)

if failures == 0 then
    print("Range tests passed.")
else
    print(failures .. " range test(s) failed.")
    os.exit(1)
end
