local _, ns = ...

-- The part of the journey every mode of the map window shows (issues #66
-- and #70): a range (all time, or a stretch of sessions, levels or days)
-- and a phase (the whole journey, levelling up to the level cap, or the
-- endgame after it), the two together. Map.lua builds its path, replay
-- and replay bar from the paths inside it and shows only the markers in
-- it, History lists only what is in it, the gear screen opens on it and
-- the Stats screen counts only what is in it. It lasts the session;
-- nothing saved changes, and paths are copied when cut, never changed in
-- place.
--
-- A stretch runs from one entry of its list to another, both included:
-- sessions as JoinSessions gives them, the levels reached, or the days
-- played. Each end is an index in the list, or nil for the latest, which
-- moves on as the journey grows (a new session, a level up, midnight).
--
--   Range.JoinSessions(sessions, gap, finish, live)  sessions ({ from, to,
--                           ... } in order, as GearTimeline.Sessions gives
--                           them) with those that start within gap seconds
--                           of the last one's end joined into it: a /reload
--                           logs off and on. Nothing goes past finish, the
--                           journey's end, if given; live (the player's own)
--                           has a session running to finish
--   Range.MAX_ENTRIES       the most entries a list keeps, the newest
--   Range:SetJourney(id, sessions, levels, live, events)  the lists of the
--                           journey shown: sessions joined, levels =
--                           view.levels, live = the player's own, whose last
--                           session is still going on, events = view.events
--                           (its "lvl" events say when each level began). Another journey than the last
--                           puts both ends back on its latest entry
--   Range:Set(key, now)     one of the MODES keys; another mode than the
--                           last puts both ends on its latest entry. The
--                           bounds are worked out from now (ns.Now() if
--                           not given), cut to the phase
--   Range:SetEnd(which, i, now)  "from" or "to" to entry i (nil = latest);
--                           the other end moves along when they would cross
--   Range:LevelsChanged(levels)  true while showing levels when levels holds
--                           a level the lists don't: build them again
--   Range:Entries()         the mode's list: { from, to, label, short }
--   Range:EndIndex(which)   the index an end is on, latest worked out
--   Range:RawBounds(now)    from and to before the phase cut; nil for all time
--   Range:SetCap(t)         when the journey shown reached the level cap, or
--                           nil: where levelling ends and the endgame starts.
--                           Without it every phase is the whole journey
--   Range:LevelStart(level) when the Levels list starts that level, or nil:
--                           the cap's time, so "Level 60" and the Endgame
--                           start together (#211). After SetJourney
--   Range:SetPhase(key, now)  one of the PHASES keys
--   Range:Refresh(now)      the bounds again, as the latest entry moves on
--   Range:Has(t)            whether time t is inside
--   Range:IsAll()           true for all time and the whole journey; from and
--                           to are both nil then, else both numbers
--   Range:Label()           the range in words, for the Stats screen
--   Range:ModeLabel()       the mode's name, for the map's button
--   Range:PhaseLabel()      the phase's name, for its button
--   Range:Key()             the mode, its ends and the phase, for caches
--   Range:CacheKey()        those and the bounds, an end at now named so
--                           rather than the second, for a cache of what was
--                           built from the range
--   Range:TrimPaths(paths, from, to)  the paths cut to the range, or to
--                           from and to if given (Recorder.lua's format)
--   Range:OtherBounds(levels, events)  bounds for another character's path
--                           beside this one: its own levels in Levels mode,
--                           else nil, nil for the range's own
--
-- Days start at the player's own midnight (times are Unix seconds, ns.Now),
-- found again on days the clocks change. No game calls but date, so it is
-- tested offline (tests/range_test.lua).

local Range = { key = "all", phase = "all", ends = {}, lists = {} }
ns.Range = Range

Range.MODES = {
    { "all", "All time" }, { "session", "Sessions" }, { "level", "Levels" }, { "date", "Dates" },
}
Range.PHASES = { { "all", "Whole journey" }, { "lvl", "Levelling" }, { "end", "Endgame" } }

-- The last midnight at or before now, by the player's clock. Taking the
-- hours off is an hour out on a day the clocks change, so the hour it gives
-- is checked and put right.
local function Midnight(now)
    local d = date("*t", now)
    local midnight = now - (d.hour * 3600 + d.min * 60 + d.sec)
    local hour = date("*t", midnight).hour
    if hour ~= 0 then
        midnight = midnight - (hour < 12 and hour or hour - 24) * 3600
    end
    return midnight
end

-- The midnight after the one given. A day is 23 to 25 hours, so 26 hours
-- on is always inside the next one.
local function NextMidnight(midnight)
    return Midnight(midnight + 26 * 3600)
end

-- The most entries a list keeps, the newest: a friend's journey comes from
-- another player and could hold any number of sessions, and every entry
-- costs a label at each open. Years of heavy play stay well under it.
Range.MAX_ENTRIES = 3000

function Range.JoinSessions(sessions, gap, finish, live)
    local out = {}
    for _, s in ipairs(sessions) do
        -- Nothing after the journey's end: a friend's clock or data can
        -- put a time in the future.
        if not (finish and s[1] > finish) then
            local to = finish and math.min(s[2], finish) or s[2]
            local last = out[#out]
            if last and s[1] - last[2] <= gap then
                last[2] = math.max(last[2], to)
            else
                out[#out + 1] = { s[1], to }
            end
        end
    end
    -- A session must last a second for GearTimeline.Sessions to list it, so
    -- a map opened in the login's own second has none for the player's own
    -- session yet, and the one before would run on to now over the time
    -- logged out. It starts at finish instead, joined as any other.
    local last = out[#out]
    if live and finish and not (last and last[2] >= finish) then
        if last and finish - last[2] <= gap then
            last[2] = finish
        else
            out[#out + 1] = { finish, finish }
        end
    end
    return out
end

local function Clock(t) return date("%H:%M", t) end
local function Day(t) return date("%a %d %b", t) end

local function Duration(seconds)
    local minutes = math.floor(seconds / 60)
    if minutes < 60 then return minutes .. "m" end
    return ("%dh%02d"):format(math.floor(minutes / 60), minutes % 60)
end

-- Each list as { from, to, label, short }, both ends inclusive; an end at
-- math.huge is still going on, cut to now when the bounds are worked out.
-- Sessions past MAX_ENTRIES drop the oldest but keep their numbers, so #812
-- is #812 whatever the list holds.
local function SessionList(sessions)
    local list = {}
    for i = math.max(1, #sessions - Range.MAX_ENTRIES + 1), #sessions do
        local s = sessions[i]
        list[#list + 1] = { s[1], s[2], ("#%d  %s %s  %s"):format(i, Day(s[1]), Clock(s[1]), Duration(s[2] - s[1])),
            ("#%d %s"):format(i, date("%d %b", s[1])) }
    end
    return list
end

-- A level starts at its first "lvl" event: its snapshot is taken late when
-- a PC that missed the level up takes one at its next login (Journal.lua).
-- The snapshot's time is the fallback, for level 1 and levels from before
-- the journal had level ups. A level was reached before the one above it,
-- so a late start after the next level's moves to a second before it, and
-- no level ends before it starts (#211).
local function LevelList(levels, events)
    local first = {}
    for _, e in ipairs(events or {}) do
        local t, level = e[1], e[6]
        if e[2] == "lvl" and type(t) == "number" and type(level) == "number" and not first[level] then
            first[level] = t
        end
    end
    local reached = {}
    for level, snap in pairs(levels or {}) do
        if type(level) == "number" and type(snap) == "table" and type(snap.t) == "number" then
            reached[#reached + 1] = { level, first[level] or snap.t }
        end
    end
    table.sort(reached, function(a, b) return a[1] < b[1] end)
    for i = #reached - 1, 1, -1 do
        reached[i][2] = math.min(reached[i][2], reached[i + 1][2] - 1)
    end
    local list = {}
    for i, r in ipairs(reached) do
        local nextOne = reached[i + 1]
        list[i] = { r[2], nextOne and nextOne[2] - 1 or math.huge,
            ("Level %d  %s"):format(r[1], Day(r[2])), "Level " .. r[1], r[1] }
    end
    return list
end

-- Every day a session touched, a session over midnight counting for both;
-- the newest MAX_ENTRIES of them. The labels are made last, for those kept.
local function DayList(sessions)
    local days, last = {}, nil
    for _, s in ipairs(sessions) do
        local day = Midnight(s[1])
        while day <= s[2] do
            if day ~= last then
                days[#days + 1] = day
                last = day
            end
            day = NextMidnight(day)
        end
    end
    local list = {}
    for i = math.max(1, #days - Range.MAX_ENTRIES + 1), #days do
        local day = days[i]
        list[#list + 1] = { day, NextMidnight(day) - 1, Day(day), date("%d %b", day) }
    end
    return list
end

function Range:SetJourney(id, sessions, levels, live, events)
    if id ~= self.journey then
        self.journey = id
        self.ends = {}
    end
    self.lists = { session = SessionList(sessions), level = LevelList(levels, events), date = DayList(sessions) }
    -- The player's session in progress runs on to now, as the current level
    -- and today do, so a refresh keeps it live without new lists. Set after
    -- its label and the days are made from where it had got to.
    local list = self.lists.session
    if live and #list > 0 then list[#list][2] = math.huge end
end

-- Whether levels shows a different set of levels than levels holds now (a
-- level up while the map is open), so the lists must be made again.
function Range:LevelsChanged(levels)
    return self.key == "level" and #LevelList(levels) ~= #(self.lists.level or {})
end

function Range:Entries()
    return self.lists[self.key] or {}
end

-- The index an end is on: its own, kept inside the list, or the latest.
function Range:EndIndex(which)
    local n = #self:Entries()
    local i = self.ends[which]
    return i and math.min(i, n) or n
end

function Range:RawBounds(now)
    if self.key == "all" then return nil, nil end
    local list = self:Entries()
    if #list == 0 then return 1, 0 end   -- holds nothing
    local from = list[self:EndIndex("from")][1]
    local to = math.min(list[self:EndIndex("to")][2], now)
    return from, to
end

-- The phase in force: the one chosen, or the whole journey for a journey
-- that has not reached the cap.
local function Phase(self)
    return self.capAt and self.phase or "all"
end

function Range:Set(key, now)
    if key ~= self.key then self.ends = {} end
    self.key = key
    now = now or ns.Now()
    local from, to = self:RawBounds(now)
    local phase = Phase(self)
    -- The second the cap was reached (the kill that gave it, the level up)
    -- is the levelling's; the endgame starts the second after.
    if phase == "lvl" then
        to = to and math.min(to, self.capAt) or self.capAt
    elseif phase == "end" then
        from = from and math.max(from, self.capAt + 1) or self.capAt + 1
    end
    -- Code reading the bounds takes both or neither.
    if from or to then from, to = from or 0, to or math.huge end
    self.from, self.to = from, to
    self.toNow = to == now
end

-- The latest entry is kept as nil, so it moves on with the journey.
function Range:SetEnd(which, i, now)
    local n = #self:Entries()
    if i == n then i = nil end
    self.ends[which] = i
    local from, to = self:EndIndex("from"), self:EndIndex("to")
    if from > to then
        if which == "from" then self.ends.to = self.ends.from else self.ends.from = self.ends.to end
    end
    self:Set(self.key, now)
end

function Range:SetCap(t)
    self.capAt = t
end

function Range:LevelStart(level)
    for _, entry in ipairs(self.lists.level or {}) do
        if entry[5] == level then return entry[1] end
    end
end

function Range:SetPhase(key, now)
    self.phase = key
    self:Set(self.key, now)
end

function Range:PhaseLabel()
    local phase = Phase(self)
    for _, p in ipairs(Range.PHASES) do
        if p[1] == phase then return p[2] end
    end
    return "Whole journey"
end

-- The mode, its ends and the phase; the phase stays last, as the Stats
-- screen reads it off the end. An end on the latest is named so, not by its
-- index, so a new session or level leaves the key, and the map's view kept
-- under it, as they were.
function Range:Key()
    local key = self.key
    if key ~= "all" then
        key = ("%s:%s-%s"):format(key, self.ends.from or "latest", self.ends.to or "latest")
    end
    return key .. "|" .. Phase(self)
end

-- A range ending now (one whose last entry is still going on) ends a second later
-- each time it is worked out, though nothing in it changed: its end is
-- left out, so a cache holds until something is recorded or midnight
-- moves its start (#103).
function Range:CacheKey()
    return table.concat({ self:Key(), self.from or 0, self.toNow and "now" or self.to or 0 }, "|")
end

-- Works the bounds out again from now, as the latest entry moves on.
function Range:Refresh(now)
    self:Set(self.key, now)
end

function Range:IsAll()
    return self.from == nil
end

function Range:Has(t)
    return self.from == nil or (t ~= nil and t >= self.from and t <= self.to)
end

function Range:ModeLabel()
    for _, mode in ipairs(Range.MODES) do
        if mode[1] == self.key then return mode[2] end
    end
    return "All time"
end

-- "Sessions #3 to #7", "Level 20 to 30", "Dates 23 Nov to 29 Nov", or
-- one entry's name when both ends are on it.
function Range:Label()
    local list = self:Entries()
    if self.key == "all" or #list == 0 then return self:ModeLabel() end
    local from, to = list[self:EndIndex("from")][4], list[self:EndIndex("to")][4]
    if self.key == "session" then
        -- With its day, as the numbers alone shift with the session setting.
        local fromNumber, fromDay = from:match("^(#%d+) (.*)$")
        local toNumber, toDay = to:match("^(#%d+) (.*)$")
        if fromNumber == toNumber then return ("Session %s, %s"):format(fromNumber, fromDay) end
        return ("Sessions %s to %s, %s to %s"):format(fromNumber, toNumber, fromDay, toDay)
    end
    if from == to then return from end
    if self.key == "level" then return ("%s to %s"):format(from, to:match("%d+")) end
    return ("Dates %s to %s"):format(from, to)
end

-- The bounds for another character's path shown beside this journey, from
-- its own levels and events: in Levels mode the same level numbers, reached
-- at its own times, so two characters' levels 20 to 30 lie side by side
-- (the phase, this journey's cap, is left out there, as the levels already
-- say where they are). Sessions and Dates are hours on the clock, the same
-- for everyone: nil, nil then, for the range's own bounds.
function Range:OtherBounds(levels, events)
    if self.key ~= "level" or self:IsAll() then return nil, nil end
    local list = self:Entries()
    if #list == 0 then return 1, 0 end
    local low, high = list[self:EndIndex("from")][5], list[self:EndIndex("to")][5]
    local from, to
    for _, entry in ipairs(LevelList(levels, events)) do
        if entry[5] >= low and entry[5] <= high then
            from = from or entry[1]
            to = entry[2]
        end
    end
    if not from then return 1, 0 end
    return from, to
end

-- The paths with only their points inside the range, or from and to if
-- given (OtherBounds): copies, never the paths themselves. A path cut at
-- its start loses its jump, as what came before it is not shown. Pieces
-- without times (from before the journey copy) are left out of any range
-- but all time.
function Range:TrimPaths(paths, from, to)
    if self:IsAll() then return paths end
    from, to = from or self.from, to or self.to
    local out = {}
    for _, path in ipairs(paths) do
        local x, y, t = {}, {}, {}
        local first
        for i = 1, #path.x do
            local at = path.t[i]
            if at and at >= from and at <= to then
                first = first or i
                x[#x + 1], y[#y + 1], t[#t + 1] = path.x[i], path.y[i], path.t[i]
            end
        end
        if #x > 0 then
            local copy = {}
            for k, v in pairs(path) do copy[k] = v end
            copy.x, copy.y, copy.t = x, y, t
            if first > 1 then copy.j = nil end
            out[#out + 1] = copy
        end
    end
    return out
end
