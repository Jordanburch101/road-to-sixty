local _, ns = ...

-- What the Social screen shows (issue #214): the people of a journey, as
-- what happened lately and records that can be broken. No game calls, so it
-- is tested offline (tests/social_test.lua).
--
--   Social.Build(journey, myName) -> model
--     One pass over the journey's events, kept while the journey does not
--     change (Social.Changed says when it has). myName leaves out deaths
--     by the player's own hand saved before 1.21 named them with kind "p".
--       groups  { t, c, x, y, kind, level (the player's when it formed), zone
--                 (the uiMapID it formed in),
--                 members = { { m = member as Groups.lua saves it, endLevel }
--                 }, finish, duration, kills, xp, deaths, quests = { { t, id,
--                 title }, ... } turned in while in it, rares = { { t, name,
--                 classification }, ... } first killed while in it, e = its
--                 "grp" event, run = the run it was there for, if any }
--       runs    dungeon and raid runs with others in them: { t (entered),
--                 finish, c, x, y, name, type, duration, kills, xp, deaths,
--                 blues = { { t, link, quality }, ... } (rare and better
--                 looted inside), dings = the player's level ups inside,
--                 group, e = its "out" event }; battlegrounds and arenas
--                 are left out
--       kills   deaths to other players: { t, c, x, y, killer, spell, class,
--                 level }
--       gifts   gear worn that came from a trade or the mail: { t, c, x, y,
--                 itemID, item (its item string), from, how }
--       again   a second group with someone, at least AGAIN_GAP after the
--                 first: { t, member, first = the first group }
--   Social.Changed(model, journey)  whether the journey grew since Build
--   Social.Window(model, from, to, seen) -> view
--     from and to are Unix seconds (nil for the journey's start or end),
--     seen when the screen was last opened (nil: nothing is new).
--       summary  { players (grouped with), fresh (met for the first time),
--                  seconds (in a group), runs }
--       before   the same for the stretch as long just before from, or nil
--                for a stretch open at either end
--       rows     newest first, each { kind, t, new, ... }:
--                  run     run = the run, records = the record keys it holds
--                  higher  group, member = the highest, HIGHER or more
--                          levels above the player
--                  group   group (SHORT_SECONDS or longer, SHORT_KILLS
--                          kills or more, or a quest or rare in it)
--                  short   count = the groups shorter than that on one day
--                  again   member, first = the group they were first met in
--                  killed  kill = the death to a player
--                  gift    gift
--       earlier  when rows is empty and from is set, the last EARLIER groups
--                and runs before from, as rows, so a solo stretch still
--                shows something
--       records  Social.Records(model), each with set = true when it was
--                set inside the window (never for a window open at both ends)
--   Social.Person(model, guid) -> person, or nil for someone never grouped with
--     Everything the journey holds about one player, all time:
--       member   as last seen in a group (name, race, sex, class, level, guild)
--       first    the first group with them; firstLevel and myFirstLevel, their
--                level and the player's then
--       together { { group, run, from, to (their level joining it and at its
--                end, to nil when not known) }, ... } in time order
--       groups, seconds, runs, kills, deaths (in groups with them), dings
--                (their level ups while grouped), myDings (the player's own
--                level ups while grouped with them)
--       quests, rares  turned in and first killed while grouped with them
--       gifts    the gifts they gave; killedMe, the deaths to them
--     Names are matched without case, spaces or hyphens, as gifts and
--     deaths name players "First Last" or "First-Last".
--   Social.Records(model) -> records
--     The all-time best of each kind, in RECORDS order, each { key, value,
--     t, c, x, y, what (a run, a group, a day or a killer), prev = the
--     record it beat ({ value, what, t }), nil for the first }. Kinds with
--     nothing behind them yet are left out.

local Social = {}
ns.Social = Social

Social.SHORT_SECONDS = 5 * 60   -- a group this long or longer has a row of its own,
Social.SHORT_KILLS = 5          -- as has one with this many kills
Social.HIGHER = 4               -- levels above the player that make "a higher player"
Social.AGAIN_GAP = 3600         -- seconds between two groups with someone for "seen again"
Social.EARLIER = 4              -- rows shown from before a stretch without any

-- The records, in the order the screen lists them.
Social.RECORDS = { "longest", "kills", "xp", "blues", "dings", "players", "repeats", "killer" }

local function Num(v)
    if type(v) == "number" then return v end
    if type(v) == "table" then        -- a tally by PC (Tally.lua)
        local sum = 0
        for _, n in pairs(v) do if type(n) == "number" then sum = sum + n end end
        return sum
    end
    return 0
end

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

local function AddMember(g, m)
    if type(m) ~= "table" or not m[1] then return end
    local entry = g.byGuid[m[1]]
    if entry then return entry end
    entry = { m = m }
    g.byGuid[m[1]] = entry
    g.members[#g.members + 1] = entry
    return entry
end

function Social.Build(journey, myName)
    local events = journey.events or {}
    local model = { groups = {}, runs = {}, kills = {}, gifts = {}, again = {}, count = #events, journey = journey }
    local groups, runs = model.groups, model.runs
    local level, zone, group = nil, nil, nil
    local entered = {}          -- instanceID -> its "in" event
    local blues, dings = {}, {}

    for _, e in ipairs(events) do
        local t, kind = e[1], e[2]
        if kind == "on" and e[6] then
            level = e[6]
        elseif kind == "zone" then
            zone = e[6]
        elseif kind == "lvl" then
            level = e[6]
            dings[#dings + 1] = { t = t, level = e[6] }
        elseif kind == "grp" then
            if group and not group.finish then group.finish = t end
            group = { t = t, c = e[3], x = e[4], y = e[5], kind = e[6], level = level, zone = zone, quests = {}, rares = {}, members = {}, byGuid = {}, e = e }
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
                if group.byGuid[guid] then group.byGuid[guid].endLevel = l end
            end
        elseif kind == "qd" and group and not group.finish then
            group.quests[#group.quests + 1] = { t = t, id = e[6], title = e[9] }
        elseif kind == "rare" and group and not group.finish then
            group.rares[#group.rares + 1] = { t = t, name = e[6], classification = e[7] }
        elseif kind == "in" then
            entered[e[6]] = e
        elseif kind == "out" then
            local s = type(e[7]) == "table" and e[7] or {}
            local into = entered[e[6]]
            if s.type ~= "pvp" and s.type ~= "arena" then
                local duration = Num(s.duration)
                local start = into and into[1] <= t and into[1] or t - duration
                runs[#runs + 1] = {
                    t = start, finish = t, id = e[6], name = s.name or (into and into[7]) or "?", type = s.type,
                    c = into and into[3] or e[3], x = into and into[4] or e[4], y = into and into[5] or e[5],
                    duration = duration > 0 and duration or t - start, kills = Num(s.kills), xp = Num(s.xp),
                    deaths = Num(s.deaths), party = s.party, blues = {}, dings = {}, e = e,
                }
            end
        elseif kind == "loot" then
            if type(e[7]) == "number" and e[7] >= 3 then
                blues[#blues + 1] = { t = t, link = e[6], quality = e[7], id = e[8] }
            end
        elseif kind == "die" then
            if e[7] == "p" and e[6] and e[6] ~= myName then
                model.kills[#model.kills + 1] = { t = t, c = e[3], x = e[4], y = e[5], killer = e[6], spell = e[8],
                    class = e[9], level = e[10] }
            end
        elseif kind == "eq" then
            local source = e[10]
            if type(source) == "table" and (source.how == "trade" or source.how == "mail") and source.name and e[7] ~= 0 then
                model.gifts[#model.gifts + 1] = { t = t, c = e[3], x = e[4], y = e[5], itemID = e[7], item = e[8],
                    from = source.name, how = source.how }
            end
        end
    end
    -- A group still going on the journey's end runs to its last event.
    local last = events[#events]
    for _, g in ipairs(groups) do
        g.finish = g.finish or (last and last[1]) or g.t
        g.duration = g.duration or g.finish - g.t
        g.kills, g.xp, g.deaths = g.kills or 0, g.xp or 0, g.deaths or 0
    end

    -- Each run's loot and level ups, and the group it was run with: the one
    -- it overlaps most. A run alone is not a social one and is left out.
    local kept = {}
    for _, run in ipairs(runs) do
        for _, b in ipairs(blues) do
            if b.t >= run.t and b.t <= run.finish and (b.id == nil or b.id == run.id) then run.blues[#run.blues + 1] = b end
        end
        for _, d in ipairs(dings) do
            if d.t >= run.t and d.t <= run.finish then run.dings[#run.dings + 1] = d end
        end
        local best, most = nil, 0
        for _, g in ipairs(groups) do
            local overlap = math.min(g.finish, run.finish) - math.max(g.t, run.t)
            if overlap > most and #g.members > 0 then best, most = g, overlap end
        end
        if best then
            run.group, best.run = best, run
            kept[#kept + 1] = run
        end
    end
    model.runs = kept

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
    return model.journey ~= journey or model.count ~= #(journey.events or {})
end

-- The party's level ups in a run: the player's own and the members' who
-- ended the group higher than they joined it.
local function RunDings(run)
    local n = #run.dings
    for _, entry in ipairs(run.group and run.group.members or {}) do
        local from = entry.m[6]
        if entry.endLevel and from and entry.endLevel > from then n = n + 1 end
    end
    return n
end
Social.RunDings = RunDings

-- The highest member of group, when HIGHER or more levels above the player.
local function Higher(g)
    if not g.level then return nil end
    local best
    for _, entry in ipairs(g.members) do
        local l = entry.m[6]
        if l and l >= g.level + Social.HIGHER and (not best or l > best[6]) then best = entry.m end
    end
    return best
end
Social.Higher = Higher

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

-- Records ------------------------------------------------------------------------

-- Goes through items in time order and keeps the best by value, and the
-- one it beat. A tie keeps the first.
local function Best(key, items, value)
    table.sort(items, function(a, b) return a.t < b.t end)
    local best, prev
    for _, item in ipairs(items) do
        local v = value(item)
        if v and v > 0 and (not best or v > best.value) then
            prev = best
            best = { key = key, value = v, t = item.t, c = item.c, x = item.x, y = item.y, what = item }
        end
    end
    if best and prev then best.prev = { value = prev.value, what = prev.what, t = prev.t } end
    return best
end

function Social.Records(model)
    if model.records then return model.records end
    local runs = {}
    for _, run in ipairs(model.runs) do runs[#runs + 1] = run end
    -- Players grouped with on each day, and runs of one dungeon on each day.
    local days, repeats = {}, {}
    for _, g in ipairs(model.groups) do
        local day = Midnight(g.t)
        local d = days[day]
        if not d then
            d = { t = g.t, c = g.c, x = g.x, y = g.y, day = day, seen = {}, n = 0 }
            days[day] = d
        end
        for _, entry in ipairs(g.members) do
            if not d.seen[entry.m[1]] then d.seen[entry.m[1]], d.n = true, d.n + 1 end
        end
    end
    for _, run in ipairs(model.runs) do
        local key = run.name .. "|" .. Midnight(run.t)
        local r = repeats[key]
        if not r then
            r = { t = run.t, c = run.c, x = run.x, y = run.y, name = run.name, day = Midnight(run.t), n = 0 }
            repeats[key] = r
        end
        r.n = r.n + 1
    end
    -- Deaths to each player, the record dated by the last of them.
    local killers = {}
    for _, k in ipairs(model.kills) do
        local r = killers[k.killer]
        if not r then
            r = { killer = k.killer, class = k.class, n = 0 }
            killers[k.killer] = r
        end
        r.n, r.t, r.c, r.x, r.y = r.n + 1, k.t, k.c, k.x, k.y
    end
    local function List(map)
        local list = {}
        for _, v in pairs(map) do list[#list + 1] = v end
        return list
    end
    local byKey = {
        longest = Best("longest", { unpack(runs) }, function(r) return r.duration end),
        kills = Best("kills", { unpack(runs) }, function(r) return r.kills end),
        xp = Best("xp", { unpack(runs) }, function(r) return r.xp end),
        blues = Best("blues", { unpack(runs) }, function(r) return #r.blues end),
        dings = Best("dings", { unpack(runs) }, RunDings),
        players = Best("players", List(days), function(d) return d.n end),
        -- One run a day is not a repeat.
        repeats = Best("repeats", List(repeats), function(r) return r.n > 1 and r.n or nil end),
        killer = Best("killer", List(killers), function(r) return r.n end),
    }
    local records = {}
    for _, key in ipairs(Social.RECORDS) do
        if byKey[key] then records[#records + 1] = byKey[key] end
    end
    model.records = records
    return records
end

-- One player ---------------------------------------------------------------------

local function Plain(name)
    return (tostring(name or ""):lower():gsub("[%s%-]", ""))
end

function Social.Person(model, guid)
    local person = { together = {}, groups = 0, seconds = 0, runs = 0, kills = 0, deaths = 0, dings = 0, myDings = 0,
        quests = {}, rares = {}, gifts = {}, killedMe = {} }
    local runsSeen = {}
    for _, g in ipairs(model.groups) do
        local entry = g.byGuid[guid]
        if entry then
            local from = entry.m[6]
            local to = entry.endLevel
            person.member = entry.m
            if not person.first then
                person.first, person.firstLevel, person.myFirstLevel = g, from, g.level
            end
            person.together[#person.together + 1] = { group = g, run = g.run, from = from, to = to }
            person.groups = person.groups + 1
            person.seconds = person.seconds + g.duration
            person.kills = person.kills + g.kills
            person.deaths = person.deaths + g.deaths
            if from and to and to > from then person.dings = person.dings + (to - from) end
            for _, q in ipairs(g.quests) do person.quests[#person.quests + 1] = q end
            for _, r in ipairs(g.rares) do person.rares[#person.rares + 1] = r end
            if g.run and not runsSeen[g.run] then
                runsSeen[g.run] = true
                person.runs = person.runs + 1
            end
            for _, d in ipairs(model.dings) do
                if d.t >= g.t and d.t <= g.finish then person.myDings = person.myDings + 1 end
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

local function RunRow(run, records, seen)
    local holds = {}
    for _, r in ipairs(records) do
        if r.what == run then holds[#holds + 1] = r.key end
    end
    return { kind = "run", t = run.t, run = run, records = holds, new = seen ~= nil and run.t > seen }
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
    local a, b = from or -math.huge, to or math.huge
    local records = Social.Records(model)
    local view = { summary = Summary(model, a, b), rows = {}, records = {} }
    if from and to and to > from then view.before = Summary(model, from - (to - from), from - 1) end

    local rows = view.rows
    local function Add(row) if row then rows[#rows + 1] = row end end
    for _, run in ipairs(model.runs) do
        if run.t >= a and run.t <= b then Add(RunRow(run, records, seen)) end
    end
    -- Short groups are counted by day, so a quiet day reads "and 3 short groups".
    local shorts = {}
    for _, g in ipairs(model.groups) do
        if g.t >= a and g.t <= b and #g.members > 0 and not g.run then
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

    if #rows == 0 and from then
        local earlier = {}
        for i = #model.groups, 1, -1 do
            local g = model.groups[i]
            if g.t < from and #g.members > 0 then
                if g.run then
                    if not earlier[g.run] then
                        earlier[g.run] = true
                        earlier[#earlier + 1] = RunRow(g.run, records, nil)
                    end
                else
                    earlier[#earlier + 1] = GroupRow(g, nil) or { kind = "group", t = g.t, group = g }
                end
                if #earlier >= Social.EARLIER then break end
            end
        end
        view.earlier = earlier
    end

    for _, r in ipairs(records) do
        view.records[#view.records + 1] = { record = r, set = from ~= nil and r.t >= a and r.t <= b }
    end
    return view
end
