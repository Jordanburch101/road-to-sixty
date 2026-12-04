local _, ns = ...

-- What the Social screen shows (issue #214): the people of a journey, as
-- what happened lately and the history of instances. No game calls, so it
-- is tested offline (tests/social_test.lua).
--
--   Social.Build(journey, myNames) -> model
--     One pass over the journey's events, kept while the journey does not
--     change (Social.Changed says when it has). myNames, the character's
--     own names ("First Last" and "First"), leaves out deaths by its own
--     hand saved before 1.21 named them with kind "p". The journey can be a
--     friend's, from another player, so every field is checked for its type
--     before it is used, and a value of the wrong type is left out.
--       groups  { t, c, x, y, kind, level (the player's when it formed), zone
--                 (the uiMapID it formed in), members = { { m = member as
--                 Groups.lua saves it, endLevel }, ... }, finish, duration,
--                 kills, xp, deaths, quests = { { t, id, title }, ... } turned
--                 in while in it, rares = { { t, name, classification }, ...
--                 } first killed while in it, runs = the dungeon and raid
--                 runs it was there for, in time order, e = its "grp" event }
--       instances  every dungeon, raid, battleground and arena run, alone
--                 or not, in time order: { t (entered), finish, id (the
--                 instance), c, x, y, name, type, duration, kills, xp, deaths,
--                 party (the GUIDs its summary names), pvp (a battleground's
--                 result and score, Battlegrounds.lua), blues = { { t, link,
--                 quality }, ... } (rare and better looted inside), dings =
--                 the player's level ups inside, group (the group it was run
--                 with, nil alone and for every battleground), e = its "out"
--                 event when it has a summary, else nil }
--       runs    the instances with a group: the social ones
--       kills   deaths to other players: { t, c, x, y, killer, spell, class,
--                 level }
--       gifts   gear worn that came from a trade or the mail: { t, c, x, y,
--                 itemID, item (its item string, nil when not one), from, how }
--       again   a second group with someone, at least AGAIN_GAP after the
--                 first: { t, member, first = the first group, group }
--   Social.Changed(model, journey)  whether the journey grew since Build
--   Social.Window(model, from, to, seen) -> view
--     from and to are Unix seconds (nil, 0 or math.huge for a stretch open
--     at that end, as Range.lua gives them), seen when the screen was last
--     opened (nil: nothing is new).
--       summary  { players (grouped with), fresh (met for the first time),
--                  seconds (in a group), runs (dungeon and raid runs with
--                  others) }
--       before   the same for the stretch as long just before from, or nil
--                for a stretch open at either end
--       rows     newest first, each { kind, t, new, ... }:
--                  run     run = the run
--                  higher  group, member = the highest, HIGHER or more
--                          levels above the player
--                  group   group (SHORT_SECONDS or longer, SHORT_KILLS
--                          kills or more, or a quest or rare in it), unless
--                          its runs took all but SHORT_SECONDS of it
--                  short   count = the groups shorter than that on one day
--                  again   member, first = the group they were first met
--                          in, group
--                  killed  kill = the death to a player
--                  gift    gift
--       earlier  when rows is empty: the last EARLIER groups and runs
--                before from, as rows (none for a stretch open at its
--                start), so a solo stretch still shows something
--   Social.Person(model, guid) -> person, or nil for someone never grouped with
--     Everything the journey holds about one player, all time:
--       member   as last seen in a group (name, race, sex, class, level, guild)
--       first    the first group with them; firstLevel and myFirstLevel, their
--                level and the player's then
--       together { { group, runs (the group's), from, to (their level
--                joining it and at its end, to nil when not known) }, ... }
--                in time order
--       groups, seconds, runs, kills, deaths (in groups with them), dings
--                (their level ups while grouped), myDings (the player's own
--                level ups while grouped with them)
--       quests, rares  turned in and first killed while grouped with them
--       gifts    the gifts they gave; killedMe, the deaths to them
--     Names are matched without case, spaces or hyphens, as gifts and
--     deaths name players "First Last" or "First-Last".
--   Social.Instances(model, upTo) -> sections
--     The instance history, newest first, up to upTo (nil for the
--     journey's end: a run still going on at upTo is left out until it
--     ends), as { { kind = "dungeon" | "raid" | "pvp", runs }, ... } in
--     that order, leaving out a kind with no runs. Arenas are with the
--     battlegrounds; a run of an unknown type is a dungeon.

local Social = {}
ns.Social = Social

Social.SHORT_SECONDS = 5 * 60   -- a group this long or longer has a row of its own,
Social.SHORT_KILLS = 5          -- as has one with this many kills
Social.HIGHER = 4               -- levels above the player that make "a higher player"
Social.AGAIN_GAP = 3600         -- seconds between two groups with someone for "seen again"
Social.EARLIER = 4              -- rows shown from before a stretch without any

local function Num(v)
    if type(v) == "number" and v == v and v > -math.huge and v < math.huge then return v end
    if type(v) == "table" then        -- a tally by PC (Tally.lua)
        local sum = 0
        for _, n in pairs(v) do if type(n) == "number" and n == n then sum = sum + n end end
        return sum
    end
    return 0
end

local function Str(v) return type(v) == "string" and v or nil end

-- The last midnight at or before t, by the player's clock, as Range.lua
-- finds it (an hour out on the days the clocks change, put right).
local function Midnight(t)
    local d = date("*t", t)
    local midnight = t - (d.hour * 3600 + d.min * 60 + d.sec)
    local hour = date("*t", midnight).hour
    if hour ~= 0 then midnight = midnight - (hour < 12 and hour or hour - 24) * 3600 end
    return midnight
end
Social.Midnight = Midnight

local function Plain(name)
    return (tostring(name or ""):lower():gsub("[%s%-]", ""))
end

local function AddMember(g, m)
    if type(m) ~= "table" or type(m[1]) ~= "string" then return end
    local entry = g.byGuid[m[1]]
    if entry then return entry end
    entry = { m = m }
    g.byGuid[m[1]] = entry
    g.members[#g.members + 1] = entry
    return entry
end

-- The first index in list (sorted by .t) whose t is at least t.
local function From(list, t)
    local lo, hi = 1, #list + 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if list[mid].t < t then lo = mid + 1 else hi = mid end
    end
    return lo
end

local function ByTime(a, b) return a.t < b.t end

function Social.Build(journey, myNames)
    local events = type(journey.events) == "table" and journey.events or {}
    local model = { groups = {}, instances = {}, runs = {}, kills = {}, gifts = {}, again = {}, count = #events,
        journey = journey }
    local groups, instances = model.groups, model.instances
    local mine = {}
    for _, name in ipairs(type(myNames) == "table" and myNames or { myNames }) do mine[Plain(name)] = true end
    local level, zone, group = nil, nil, nil
    local entered = {}          -- instanceID -> its "in" event
    local blues, dings = {}, {}

    for _, e in ipairs(events) do
        local t, kind = e[1], e[2]
        if type(t) ~= "number" then
            kind = nil
        elseif kind == "on" and type(e[6]) == "number" then
            level = e[6]
        elseif kind == "zone" then
            zone = e[6]
        elseif kind == "lvl" and type(e[6]) == "number" then
            level = e[6]
            dings[#dings + 1] = { t = t, level = e[6] }
        elseif kind == "grp" then
            if group and not group.finish then group.finish = t end
            group = { t = t, c = e[3], x = e[4], y = e[5], kind = e[6], level = level, zone = zone, quests = {},
                rares = {}, runs = {}, members = {}, byGuid = {}, e = e }
            for _, m in ipairs(type(e[7]) == "table" and e[7] or {}) do AddMember(group, m) end
            groups[#groups + 1] = group
        elseif kind == "grpa" and group and not group.finish then
            AddMember(group, e[6])
        elseif kind == "grpk" and group and not group.finish then
            group.kind = e[6]
        elseif kind == "grpx" and group and not group.finish then
            local s = type(e[6]) == "table" and e[6] or {}
            group.finish = t
            group.duration = Num(s.duration) > 0 and Num(s.duration) or t - group.t
            group.kills, group.xp, group.deaths = Num(s.kills), Num(s.xp), Num(s.deaths)
            for guid, l in pairs(type(s.levels) == "table" and s.levels or {}) do
                if group.byGuid[guid] and type(l) == "number" then group.byGuid[guid].endLevel = l end
            end
        elseif kind == "qd" and group and not group.finish then
            group.quests[#group.quests + 1] = { t = t, id = e[6], title = Str(e[9]) }
        elseif kind == "rare" and group and not group.finish then
            group.rares[#group.rares + 1] = { t = t, name = Str(e[6]), classification = e[7] }
        elseif kind == "in" then
            if e[6] ~= nil then entered[e[6]] = e end
        elseif kind == "out" then
            -- A run left with no summary (logged when none was open) still
            -- counts, but has no card to show.
            local summary = type(e[7]) == "table" and e[7] or nil
            local s = summary or {}
            local into = entered[e[6]]
            local duration = Num(s.duration)
            local start = into and type(into[1]) == "number" and into[1] <= t and into[1] or t - duration
            instances[#instances + 1] = {
                t = start, finish = t, id = e[6], name = Str(s.name) or (into and Str(into[7])) or "?",
                type = Str(s.type) or (into and Str(into[8])),
                c = into and into[3] or e[3], x = into and into[4] or e[4], y = into and into[5] or e[5],
                duration = duration > 0 and duration or t - start, kills = Num(s.kills), xp = Num(s.xp),
                deaths = Num(s.deaths), party = type(s.party) == "table" and s.party or nil, blues = {}, dings = {},
                e = summary and e or nil, pvp = type(s.pvp) == "table" and s.pvp or nil,
            }
        elseif kind == "loot" then
            if type(e[7]) == "number" and e[7] >= 3 and type(e[6]) == "string" then
                blues[#blues + 1] = { t = t, link = e[6], quality = e[7], id = e[8] }
            end
        elseif kind == "die" then
            if e[7] == "p" and type(e[6]) == "string" and not mine[Plain(e[6])] then
                model.kills[#model.kills + 1] = { t = t, c = e[3], x = e[4], y = e[5], killer = e[6], spell = Str(e[8]),
                    class = Str(e[9]), level = type(e[10]) == "number" and e[10] or nil }
            end
        elseif kind == "eq" then
            local source = e[10]
            if type(source) == "table" and (source.how == "trade" or source.how == "mail") and type(source.name) == "string"
                and type(e[7]) == "number" and e[7] > 0 then
                local item = type(e[8]) == "string" and e[8]:match("^item:%d+") and e[8] or nil
                model.gifts[#model.gifts + 1] = { t = t, c = e[3], x = e[4], y = e[5], itemID = e[7], item = item,
                    from = source.name, how = source.how }
            end
        end
    end
    -- A group still going on the journey's end runs to its last event.
    local last = events[#events]
    local lastT = last and type(last[1]) == "number" and last[1] or nil
    for _, g in ipairs(groups) do
        g.finish = g.finish or lastT or g.t
        g.duration = g.duration or g.finish - g.t
        g.kills, g.xp, g.deaths = g.kills or 0, g.xp or 0, g.deaths or 0
    end

    -- Each run's loot and level ups, and the group it was run with: the one
    -- it overlaps most. Every list is in time order, so each run finds its
    -- part of them by a binary search, not by going through all of them: a
    -- long journey has thousands of each (and events can step back a
    -- second, so they are sorted first). A battleground's group is the
    -- match's raid, not a party, so it has none.
    table.sort(blues, ByTime)
    table.sort(dings, ByTime)
    for _, run in ipairs(instances) do
        for i = From(blues, run.t), #blues do
            local b = blues[i]
            if b.t > run.finish then break end
            if b.id == nil or b.id == run.id then run.blues[#run.blues + 1] = b end
        end
        for i = From(dings, run.t), #dings do
            local d = dings[i]
            if d.t > run.finish then break end
            run.dings[#run.dings + 1] = d
        end
        if run.type ~= "pvp" and run.type ~= "arena" then
            -- Groups follow one another, each ending before the next forms,
            -- so the ones a run overlaps sit just before its end.
            local best, most = nil, 0
            for i = From(groups, run.finish + 1) - 1, 1, -1 do
                local g = groups[i]
                if g.finish < run.t then break end
                local overlap = math.min(g.finish, run.finish) - math.max(g.t, run.t)
                if overlap > most and #g.members > 0 then best, most = g, overlap end
            end
            if best then
                run.group = best
                best.runs[#best.runs + 1] = run
                model.runs[#model.runs + 1] = run
            end
        end
    end

    -- Second groups with someone met before.
    local firstGroup, again = {}, {}
    for _, g in ipairs(groups) do
        for _, entry in ipairs(g.members) do
            local guid = entry.m[1]
            local first = firstGroup[guid]
            if not first then
                firstGroup[guid] = g
            elseif not again[guid] and g.t - first.finish >= Social.AGAIN_GAP then
                again[guid] = true
                model.again[#model.again + 1] = { t = g.t, member = entry.m, first = first, group = g }
            end
        end
    end
    model.firstGroup = firstGroup
    model.dings = dings
    return model
end

function Social.Changed(model, journey)
    return model.journey ~= journey or model.count ~= #(type(journey.events) == "table" and journey.events or {})
end

-- The party's level ups in a run: the player's own and the members' who
-- ended the group higher than they joined it.
local function RunDings(run)
    local n = #run.dings
    for _, entry in ipairs(run.group and run.group.members or {}) do
        local from = entry.m[6]
        if entry.endLevel and type(from) == "number" and entry.endLevel > from then n = n + 1 end
    end
    return n
end
Social.RunDings = RunDings

-- The highest member of group, when HIGHER or more levels above the player.
local function Higher(g)
    if type(g.level) ~= "number" then return nil end
    local best
    for _, entry in ipairs(g.members) do
        local l = entry.m[6]
        if type(l) == "number" and l >= g.level + Social.HIGHER and l <= 100 and (not best or l > best[6]) then
            best = entry.m
        end
    end
    return best
end
Social.Higher = Higher

-- Whether a group's runs took nearly all of it, so the runs' rows tell it.
local function Covered(g)
    if #g.runs == 0 then return false end
    local inside = 0
    for _, run in ipairs(g.runs) do inside = inside + run.duration end
    return g.duration - inside < Social.SHORT_SECONDS
end

local function Summary(model, from, to)
    local players, fresh, seconds, runs = {}, 0, 0, 0
    local nPlayers = 0
    for _, g in ipairs(model.groups) do
        if g.t >= from and g.t <= to then
            seconds = seconds + g.duration
            for _, entry in ipairs(g.members) do
                local guid = entry.m[1]
                if not players[guid] then
                    players[guid] = true
                    nPlayers = nPlayers + 1
                    if model.firstGroup[guid] == g then fresh = fresh + 1 end
                end
            end
        end
    end
    for _, run in ipairs(model.runs) do
        if run.t >= from and run.t <= to then runs = runs + 1 end
    end
    return { players = nPlayers, fresh = fresh, seconds = seconds, runs = runs }
end

-- Instances ----------------------------------------------------------------------

local SECTION = { party = "dungeon", raid = "raid", pvp = "pvp", arena = "pvp" }
local SECTIONS = { "dungeon", "raid", "pvp" }

function Social.Instances(model, upTo)
    local byKind = {}
    for i = #model.instances, 1, -1 do
        local run = model.instances[i]
        if not upTo or run.finish <= upTo then
            local kind = SECTION[run.type] or "dungeon"
            byKind[kind] = byKind[kind] or {}
            byKind[kind][#byKind[kind] + 1] = run
        end
    end
    local sections = {}
    for _, kind in ipairs(SECTIONS) do
        if byKind[kind] then sections[#sections + 1] = { kind = kind, runs = byKind[kind] } end
    end
    return sections
end

-- One player ---------------------------------------------------------------------

function Social.Person(model, guid)
    local person = { together = {}, groups = 0, seconds = 0, runs = 0, kills = 0, deaths = 0, dings = 0, myDings = 0,
        quests = {}, rares = {}, gifts = {}, killedMe = {} }
    local dings = model.dings
    for _, g in ipairs(model.groups) do
        local entry = g.byGuid[guid]
        if entry then
            local from = type(entry.m[6]) == "number" and entry.m[6] or nil
            local to = entry.endLevel
            person.member = entry.m
            if not person.first then
                person.first, person.firstLevel, person.myFirstLevel = g, from, g.level
            end
            person.together[#person.together + 1] = { group = g, runs = g.runs, from = from, to = to }
            person.groups = person.groups + 1
            person.seconds = person.seconds + g.duration
            person.kills = person.kills + g.kills
            person.deaths = person.deaths + g.deaths
            person.runs = person.runs + #g.runs
            if from and to and to > from and to - from < 60 then person.dings = person.dings + (to - from) end
            for _, q in ipairs(g.quests) do person.quests[#person.quests + 1] = q end
            for _, r in ipairs(g.rares) do person.rares[#person.rares + 1] = r end
            for i = From(dings, g.t), #dings do
                if dings[i].t > g.finish then break end
                person.myDings = person.myDings + 1
            end
        end
    end
    if not person.member then return nil end
    local name = Plain(person.member[2])
    for _, gift in ipairs(model.gifts) do
        if Plain(gift.from) == name then person.gifts[#person.gifts + 1] = gift end
    end
    for _, k in ipairs(model.kills) do
        if Plain(k.killer) == name then person.killedMe[#person.killedMe + 1] = k end
    end
    return person
end

-- The window ---------------------------------------------------------------------

local function RunRow(run, seen)
    return { kind = "run", t = run.t, run = run, new = seen ~= nil and run.t > seen }
end

local function GroupRow(g, seen)
    local higher = Higher(g)
    if higher then return { kind = "higher", t = g.t, group = g, member = higher, new = seen ~= nil and g.t > seen } end
    if g.duration >= Social.SHORT_SECONDS or g.kills >= Social.SHORT_KILLS or #g.quests > 0 or #g.rares > 0 then
        return { kind = "group", t = g.t, group = g, new = seen ~= nil and g.t > seen }
    end
    return nil
end

function Social.Window(model, from, to, seen)
    -- Range.lua gives an end it leaves open as 0 or math.huge.
    if from and from <= 0 then from = nil end
    if to and to >= math.huge then to = nil end
    local a, b = from or -math.huge, to or math.huge
    local view = { summary = Summary(model, a, b), rows = {} }
    if from and to and to > from then view.before = Summary(model, from - (to - from), from - 1) end

    local rows = view.rows
    local function Add(row) if row then rows[#rows + 1] = row end end
    for _, run in ipairs(model.runs) do
        if run.t >= a and run.t <= b then Add(RunRow(run, seen)) end
    end
    -- Short groups are counted by day, so a quiet day reads "and 3 short groups".
    local shorts = {}
    for _, g in ipairs(model.groups) do
        if g.t >= a and g.t <= b and #g.members > 0 and not Covered(g) then
            local row = GroupRow(g, seen)
            if row then
                Add(row)
            else
                local day = Midnight(g.t)
                local s = shorts[day]
                if not s then
                    s = { kind = "short", t = g.t, count = 0 }
                    shorts[day] = s
                    Add(s)
                end
                s.count = s.count + 1
                s.t = math.min(s.t, g.t)
            end
        end
    end
    for _, x in ipairs(model.again) do
        if x.t >= a and x.t <= b then
            Add({ kind = "again", t = x.t, member = x.member, first = x.first, group = x.group, new = seen ~= nil and x.t > seen })
        end
    end
    for _, k in ipairs(model.kills) do
        if k.t >= a and k.t <= b then Add({ kind = "killed", t = k.t, kill = k, new = seen ~= nil and k.t > seen }) end
    end
    for _, gift in ipairs(model.gifts) do
        if gift.t >= a and gift.t <= b then Add({ kind = "gift", t = gift.t, gift = gift, new = seen ~= nil and gift.t > seen }) end
    end
    -- Newest first; on one moment, a group's own row before its short count
    -- and a seen-again after the group it came in.
    local ORDER = { run = 1, higher = 2, group = 2, again = 3, gift = 4, killed = 5, short = 6 }
    table.sort(rows, function(x, y)
        if x.t ~= y.t then return x.t > y.t end
        return ORDER[x.kind] < ORDER[y.kind]
    end)

    if #rows == 0 then
        local earlier = {}
        for i = from and #model.groups or 0, 1, -1 do
            local g = model.groups[i]
            if g.t < from and #g.members > 0 then
                for k = #g.runs, 1, -1 do
                    if #earlier < Social.EARLIER then earlier[#earlier + 1] = RunRow(g.runs[k], nil) end
                end
                if not Covered(g) and #earlier < Social.EARLIER then
                    earlier[#earlier + 1] = GroupRow(g, nil) or { kind = "group", t = g.t, group = g }
                end
                if #earlier >= Social.EARLIER then break end
            end
        end
        view.earlier = earlier
    end

    return view
end
