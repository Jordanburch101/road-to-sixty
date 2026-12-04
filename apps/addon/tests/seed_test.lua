-- Offline test of the realistic seed in Seed.lua with a fake WoW API. Run
-- with LuaJIT from the repo root: luajit tests/seed_test.lua

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

math.randomseed(42)
local printed = {}
local commands = {}
local ns = {}
ns.Print = function(msg) printed[#printed + 1] = msg end
ns.Command = function(name, _, fn) commands[name] = fn end
ns.ResetCharacter = function()
    ns.char = { segments = {}, events = {}, levels = {},
        totals = { kills = 0, killXP = 0, questXP = 0, deaths = 0, quests = 0, instances = 0, distance = 0, flown = 0 } }
end
ns.Roster = { Rebuild = function() end }
ns.MinimapDirs = { [0] = "Azeroth", [1] = "Kalimdor" }

-- The Human route's zones (and Stormwind City, for the Stockade) as
-- 2000-yard squares around their rough real world positions, so flight
-- masters and docks in Seed.lua are a realistic distance away:
-- { continent, centre x, centre y }.
local ZONES = {
    [1429] = { 0, -9300, -300 },    -- Elwynn Forest
    [1436] = { 0, -10600, 1100 },   -- Westfall
    [1432] = { 0, -5400, -3000 },   -- Loch Modan
    [1433] = { 0, -9400, -2300 },   -- Redridge Mountains
    [1439] = { 1, 6200, 500 },      -- Darkshore
    [1437] = { 0, -3500, -1500 },   -- Wetlands
    [1431] = { 0, -10600, -800 },   -- Duskwood
    [1440] = { 1, 2500, -800 },     -- Ashenvale
    [1453] = { 0, -8800, 600 },     -- Stormwind City
    -- The Orc route's, and Orgrimmar for Ragefire Chasm.
    [1411] = { 1, -600, -4400 },    -- Durotar
    [1413] = { 1, -1500, -2500 },   -- The Barrens
    [1442] = { 1, 1000, 1000 },     -- Stonetalon Mountains
    [1424] = { 0, -400, -1000 },    -- Hillsbrad Foothills
    [1441] = { 1, -5000, -2000 },   -- Thousand Needles
    [1454] = { 1, 1700, -4400 },    -- Orgrimmar
}
function CreateVector2D(x, y) return { x = x, y = y } end
C_Map = {
    GetWorldPosFromMapPos = function(mapID, pos)
        local zone = ZONES[mapID]
        if not zone then return end
        return zone[1], { x = zone[2] - 1000 + pos.x * 2000, y = zone[3] - 1000 + pos.y * 2000 }
    end,
}
UnitRace = function() return "Human", "Human" end
UnitFactionGroup = function() return "Alliance" end
time = os.time
debugprofilestop = function() return os.clock() * 1000 end
C_Timer = { After = function(_, fn) fn() end }
local QUALITIES = { [15210] = 2, [15211] = 2, [1121] = 3, [2244] = 4, [7230] = 3, [6909] = 3 }
GetItemInfo = function(id)
    local quality = QUALITIES[id]
    if quality then return "Item " .. id, "|cff1eff00|Hitem:" .. id .. "|h[Item]|h|r", quality end
end

-- Equip locations for some of the realistic seed's gear.
local EQUIP_LOCS = {
    [38] = "INVTYPE_BODY", [39] = "INVTYPE_LEGS", [40] = "INVTYPE_FEET", [25] = "INVTYPE_WEAPONMAINHAND",
    [2362] = "INVTYPE_SHIELD", [15268] = "INVTYPE_2HWEAPON", [1893] = "INVTYPE_2HWEAPON",
    [6084] = "INVTYPE_LEGS", [7230] = "INVTYPE_2HWEAPON", [6087] = "INVTYPE_LEGS",
    [3228] = "INVTYPE_WRIST", [6909] = "INVTYPE_2HWEAPON", [6907] = "INVTYPE_CHEST",
}
GetItemInfoInstant = function(id)
    return id, nil, nil, EQUIP_LOCS[id]
end

ns.Now = function() return time() end
ns.pc = "seedpc"
CopyTable = function(t)
    local copy = {}
    for k, v in pairs(t) do copy[k] = v end
    return copy
end
assert(loadfile("RoadToSixty/SeedGear.lua"))("RoadToSixty", ns)
assert(loadfile("RoadToSixty/Seed.lua"))("RoadToSixty", ns)
local started = os.clock()
commands.seed("confirm")
local seconds = os.clock() - started

local char = ns.char
local counts = {}
for _, e in ipairs(char.events) do
    counts[e[2]] = (counts[e[2]] or 0) + 1
end
local points = 0
for _, seg in ipairs(char.segments) do
    points = points + 1 + (seg.d == "" and 0 or select(2, seg.d:gsub(";", "")) + 1)
end
local reasons = {}
for _, seg in ipairs(char.segments) do
    if seg.j then reasons[seg.j] = (reasons[seg.j] or 0) + 1 end
end

print(("realistic seed: %d points, %d segments, %.2f s"):format(points, #char.segments, seconds))
print(("levels %d, deaths %d, quests %d, kills %d, dungeons %d, loot %d"):format(
    counts.lvl or 0, char.totals.deaths, char.totals.quests, char.totals.kills, counts["in"] or 0, counts.loot or 0))
print(("jumps: hearth %d, teleport %d, boat %d, death %d, instance %d, login %d"):format(
    reasons.h or 0, reasons.p or 0, reasons.b or 0, reasons.d or 0, reasons.i or 0, reasons.l or 0))

check(char.seeded, "seed finished")
check(counts.lvl == 29, "levels 2-30 reached, got " .. tostring(counts.lvl))
check(char.levels[30] ~= nil, "level 30 snapshot")
check(points > 25000 and points < 40000, "about 28000 points, got " .. points)
check(char.totals.deaths >= 10 and char.totals.deaths <= 60, "about a death a level, got " .. char.totals.deaths)
check((reasons.b or 0) >= 2, "boats between continents on the Human route")
-- Hearthstones and teleports across the sea, for the map's sea lanes.
local across = {}
for i = 2, #char.segments do
    local seg = char.segments[i]
    if seg.j and seg.c ~= char.segments[i - 1].c then
        across[seg.j] = (across[seg.j] or 0) + 1
    end
end
check((across.h or 0) >= 2 and (across.p or 0) >= 2, ("hearthstones and teleports across the sea, got %d and %d")
    :format(across.h or 0, across.p or 0))
check((counts.loot or 0) > 5, "some loot")

-- Dungeons: the three Alliance ones in order, each entered at its real
-- entrance, then a hearthstone home.
local ENTRANCES = {
    { "The Deadmines", 1436, 0.426, 0.720 }, { "The Stockade", 1453, 0.405, 0.558 },
    { "Blackfathom Deeps", 1440, 0.143, 0.139 },
}
local runs = {}
for _, e in ipairs(char.events) do
    if e[2] == "in" then runs[#runs + 1] = e end
end
check(#runs == 3, "three Alliance dungeons, got " .. #runs)
for i, expected in ipairs(ENTRANCES) do
    local e = runs[i]
    local c, pos = C_Map.GetWorldPosFromMapPos(expected[2], CreateVector2D(expected[3], expected[4]))
    check(e and e[7] == expected[1], expected[1] .. " is run " .. i)
    check(e and pos and e[3] == c and math.abs(e[4] - pos.x) < 30 and math.abs(e[5] - pos.y) < 30,
        expected[1] .. " entered at its entrance")
end
check((reasons.h or 0) >= 3, "a hearthstone home after each dungeon, got " .. tostring(reasons.h))
local flights = 0
for _, seg in ipairs(char.segments) do
    if seg.m == "t" then flights = flights + 1 end
end
check(flights >= 3, "flights between flight masters, got " .. flights)

-- Gear: the starting kit at level 1, upgrades logged as "eq" events, each
-- level snapshot holding the gear worn then, and the dungeon loot worn.
local g1, g30 = char.levels[1].gear, char.levels[30].gear
check(g1 and g1[4] == 38 and g1[16] == 25 and g1[17] == 2362, "starting gear at level 1")
check(g30 and g30[16] == 6909 and g30[17] == nil, "Strike of the Hydra in both hands by 30")
check(g30 and g30[7] == 6087, "Chausses of Westfall from the Deadmines quest")
check(g30 and g30[9] == 3228, "Jimmied Handcuffs from the Stockade")
check(g30 and g30[5] == 6907, "Tortoise Armor from Blackfathom Deeps")
check((counts.eq or 0) >= 8, "gear changes logged, got " .. tostring(counts.eq))

-- Professions and recipes, in Crafts.lua's formats: professions learned and
-- trained, recipes with a profession, ranks in the level snapshots.
local tiers, learned, recipesOK = 0, {}, true
for _, e in ipairs(char.events) do
    if e[2] == "prof" then
        if e[7] <= 1 then learned[e[6]] = true else tiers = tiers + 1 end
    elseif e[2] == "rec" then
        recipesOK = recipesOK and type(e[6]) == "string" and type(e[8]) == "string"
    end
end
check(learned["First Aid"] and learned.Skinning and learned.Leatherworking and learned.Cooking,
    "four professions learned")
check(tiers >= 4, "professions trained to new tiers, got " .. tiers)
check((counts.rec or 0) >= 12, "recipes learned, got " .. tostring(counts.rec))
check(recipesOK, "every recipe has a name and profession")
check(char.recipes.Leatherworking and char.recipes.Leatherworking["Light Leather Quiver"],
    "known recipes listed by profession")
local s30 = char.levels[30].skills
check(s30 and s30.Leatherworking and s30.Leatherworking[2] == 225 and s30.Leatherworking[1] > 125,
    "level 30 snapshot has Leatherworking in the Expert tier")

-- Quest turn-ins carry a name, for the map's quest pops.
local unnamed = 0
for _, e in ipairs(char.events) do
    if e[2] == "qd" and type(e[9]) ~= "string" then unnamed = unnamed + 1 end
end
check(unnamed == 0, "every turn-in has a quest name, missing " .. unnamed)

-- Kills are packed one by one ("dt,xp,n;"), matching the total, with names
-- and times that move forward.
local kills, killT, killNamed, killOrdered = 0, 0, true, true
for dt, _, n in char.kills.d:gmatch("(-?%d+),(%d+),(%d+);") do
    kills = kills + 1
    killT = killT + tonumber(dt)
    killNamed = killNamed and char.kills.names[tonumber(n)] ~= nil
    killOrdered = killOrdered and (kills == 1 or tonumber(dt) >= 0)
end
check(kills == char.totals.kills, ("one packed kill per kill, %d of %d"):format(kills, char.totals.kills))
check(killNamed, "every kill has a mob name")
check(killOrdered and killT == char.kills.last, "kill times add up to the last kill")
print(("kills packed: %d in %d bytes (%.1f B/kill)"):format(kills, #char.kills.d, #char.kills.d / math.max(1, kills)))

-- Time only moves forward.
local last = 0
for _, e in ipairs(char.events) do
    check(e[1] >= last, "event times in order")
    last = e[1]
end

-- The stress seed's gear plan, on a made-up 1-60 journey: every slot
-- dressed with real items over time, quick swaps and enchants, raid weeks
-- at 60, and snapshots that match the events.
do
    local H = 3600
    local fake = { events = {}, levels = {} }
    for level = 1, 60 do
        fake.levels[level] = { t = 1000000 + (level - 1) * 3 * H }
        fake.events[#fake.events + 1] = { 1000000 + (level - 1) * 3 * H + 100, "qd", 0, -9000, 400, level * 7, 100, 0, "Quest" }
    end
    fake.levels[1].gear = { [4] = 38, [7] = 39, [8] = 40, [16] = 25, [17] = 2362 }
    ns.SeedPlanGear(fake, 12)
    local bySlot, raids, enchants, swaps, epics, sources = {}, 0, 0, 0, 0, {}
    local quality = {}
    for _, list in pairs(ns.SeedGear.slots) do
        for _, e in ipairs(list) do quality[e[1]] = e[3] end
    end
    local last = 0
    local ordered, placed = true, true
    for i, e in ipairs(fake.events) do
        ordered = ordered and e[1] >= last
        last = e[1]
        if e[2] == "eq" then
            bySlot[e[6]] = (bySlot[e[6]] or 0) + 1
            if quality[e[7]] == 4 then epics = epics + 1 end
            if type(e[10]) == "table" then sources[e[10].how] = true end
            local back = fake.events[i - 2]
            if back and back[2] == "eq" and back[6] == e[6] and back[7] == e[7] and e[1] - back[1] < 300 then swaps = swaps + 1 end
            placed = placed and e[3] == 0 and e[4] == -9000
        elseif e[2] == "in" and e[8] == "raid" then
            raids = raids + 1
        elseif e[2] == "ench" then
            enchants = enchants + 1
        end
    end
    local thin = {}
    for _, slot in ipairs({ 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15, 16, 17, 18 }) do
        if (bySlot[slot] or 0) < 3 then thin[#thin + 1] = slot .. "=" .. (bySlot[slot] or 0) end
    end
    check(#thin == 0, "every slot changes at least three times, not " .. table.concat(thin, ", "))
    check(epics >= 15, "epics worn, got " .. epics)
    check(raids >= 20, "raid nights over twelve weeks, got " .. raids)
    check(enchants >= 5 and swaps >= 1, ("enchants and quick swaps, got %d and %d"):format(enchants, swaps))
    check(sources.drop and sources.quest and sources.vendor and sources.ah, "gear from drops, quests, vendors and the auction house")
    check(ordered and placed, "events in time order, each where the path was")
    -- The level 30 snapshot holds what the events before it put on.
    local worn = {}
    for slot, id in pairs(fake.levels[1].gear) do worn[slot] = id end
    for _, e in ipairs(fake.events) do
        if e[1] > fake.levels[30].t then break end
        if e[2] == "eq" then worn[e[6]] = e[7] ~= 0 and e[7] or nil end
    end
    local same = true
    for slot = 1, 19 do same = same and fake.levels[30].gear[slot] == worn[slot] end
    check(same and fake.levels[30].links ~= nil, "snapshots rebuilt from the plan")
    print(("gear plan: %d epics, %d raid nights, %d enchants, %d quick swaps"):format(epics, raids, enchants, swaps))
end

-- Made-up friends: kept as Friends.lua keeps a synced journey, and this
-- character's journey left as it was.
do
    local own, changed = ns.char, 0
    local before = #own.events
    ns.db = ns.db or {}
    ns.db.friends = { bromm = { name = "Bromm", realm = "Era" } }
    ns.Friends = { OnChange = function() changed = changed + 1 end }
    GetRealmName = function() return "Era" end
    commands.seedfriends("2")
    local a, b = ns.db.friends.seedfriend, ns.db.friends.seedbuddy
    check(ns.char == own and #own.events == before, "seedfriends leaves this character's journey alone")
    check(ns.db.friends.bromm ~= nil and ns.db.friends.seedpal == nil, "seedfriends adds two, beside a real friend")
    for _, rec in ipairs({ a, b }) do
        local j = rec and rec.journey
        check(j and #j.segments > 0 and #j.events > 0 and j.levels[30] ~= nil and j.kills.d ~= "",
            "a made-up friend has a journey to 30")
        check(rec and rec.friend and rec.key == rec.guid and rec.guid:find("^Player%-%d+%-%x+$") ~= nil
            and rec.battleTag == "Seedtag#1111" and rec.c ~= nil, "a made-up friend is kept as a synced one")
    end
    check(a and b and a.journey.segments[1].t ~= b.journey.segments[1].t, "made-up friends start apart")
    commands.seedfriends("remove")
    check(ns.db.friends.seedfriend == nil and ns.db.friends.bromm ~= nil and changed == 2,
        "seedfriends remove takes out only the made-up ones")
end

-- The Orc route: Ragefire Chasm, Wailing Caverns and Blackfathom Deeps are
-- entered at their entrances and left by hearthstone from the door, so a
-- Horde seed has a portal under a dungeon's marker too (#22).
do
    UnitRace = function() return "Orc", "Orc" end
    UnitFactionGroup = function() return "Horde" end
    commands.seed("confirm")
    local horde = ns.char
    local HORDE_ENTRANCES = {
        { "Ragefire Chasm", 1454, 0.532, 0.487 }, { "Wailing Caverns", 1413, 0.477, 0.350 },
        { "Blackfathom Deeps", 1440, 0.143, 0.139 },
    }
    local at = {}
    for _, e in ipairs(horde.events) do
        if e[2] == "in" then at[e[7]] = e end
    end
    for _, expected in ipairs(HORDE_ENTRANCES) do
        local name, e = expected[1], at[expected[1]]
        local c, pos = C_Map.GetWorldPosFromMapPos(expected[2], CreateVector2D(expected[3], expected[4]))
        check(e and pos and e[3] == c and math.abs(e[4] - pos.x) < 30 and math.abs(e[5] - pos.y) < 30,
            name .. " entered at its entrance on the Orc route")
        -- Left from the door: an instance exit there, then a hearthstone.
        local hearthed = false
        for i = 2, #horde.segments do
            local seg, before = horde.segments[i], horde.segments[i - 1]
            if e and seg.j == "h" and before.j == "i" and before.t > e[1] and before.c == e[3]
                and math.abs(before.x - e[4]) < 30 and math.abs(before.y - e[5]) < 30 then
                hearthed = true
            end
        end
        check(hearthed, name .. " left by hearthstone from its door")
    end
    -- Back to the Alliance character the blocks above assume.
    UnitRace = function() return "Human", "Human" end
    UnitFactionGroup = function() return "Alliance" end
end

if failures == 0 then
    print("Seed tests passed.")
else
    print(failures .. " seed test(s) failed.")
    os.exit(1)
end
