-- Offline test of Social.lua (#214): a small made-up journey with a dungeon
-- run, groups of every kind, a player met twice, deaths to players and a
-- gift, asked for windows of it. Run with LuaJIT from apps/addon:
-- luajit tests/social_test.lua

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

-- Days by UTC, so the test reads them the same in any time zone.
date = function(_, t) return os.date("!*t", t) end

local ns = {}
assert(loadfile("RoadToSixty/Social.lua"))("RoadToSixty", ns)
local Social = ns.Social

local function M(guid, name, class, level)
    return { guid, name, "Human", "Female", class, level }
end
local ANNA, BEN, CARA, DAN, EVE = M("P-1", "Anna", "MAGE", 20), M("P-2", "Ben", "PRIEST", 19),
    M("P-3", "Cara", "ROGUE", 21), M("P-4", "Dan", "WARRIOR", 30), M("P-5", "Eve", "DRUID", 20)

-- Day one from 36000, 10:00 on 1 January 1970 (UTC, see date above).
local D = 36000
local journey = {
    events = {
        { D, "on", 0, 0, 0, 20 },
        -- A dungeon run with Anna, Ben and Cara: the player and Ben level up,
        -- two blues and a green drop.
        { D + 100, "grp", 0, 10, 20, "party", { ANNA, BEN, CARA } },
        { D + 200, "in", 0, 11, 21, 36, "Deadmines", "party" },
        { D + 900, "loot", 0, 0, 0, "|cff0070dd|Hitem:5191::|h[Cruel Barb]|h|r", 3, 36 },
        { D + 950, "loot", 0, 0, 0, "|cff1eff00|Hitem:1::|h[Green]|h|r", 2, 36 },
        { D + 1000, "lvl", 0, 0, 0, 21 },
        { D + 1500, "loot", 0, 0, 0, "|cff0070dd|Hitem:5192::|h[Thief's Blade]|h|r", 3, 36 },
        { D + 3800, "out", 0, 0, 0, 36, { name = "Deadmines", duration = 3600, kills = 150, xp = 9000, deaths = 1, type = "party",
            party = { "P-1", "P-2", "P-3" } } },
        { D + 3900, "grpx", 0, 0, 0, { duration = 3800, kills = 150, xp = 9000, deaths = 1, levels = { ["P-2"] = 20, ["P-1"] = 20 } } },
        -- A short group with a quest and a rare in it: two minutes, two kills.
        { D + 5000, "grp", 0, 0, 0, "party", { EVE } },
        { D + 5060, "qd", 0, 0, 0, 33, 450, 0, "Wolves Across the Border" },
        { D + 5090, "rare", 0, 0, 0, "Mother Fang", "rare", 10 },
        { D + 5120, "grpx", 0, 0, 0, { duration = 120, kills = 2, xp = 100 } },
        -- A short group with nothing in it.
        { D + 5500, "grp", 0, 0, 0, "party", { EVE } },
        { D + 5560, "grpx", 0, 0, 0, { duration = 60, kills = 1, xp = 50 } },
        -- A higher player, ten levels up.
        { D + 6000, "grp", 0, 0, 0, "party", { DAN } },
        { D + 6200, "grpx", 0, 0, 0, { duration = 200, kills = 1, xp = 50 } },
        -- A death to a player, and one by the player's own hand saved the old way.
        { D + 7000, "die", 0, 1, 2, "Grim", "p", "Arcane Shot" },
        { D + 7100, "die", 0, 1, 2, "Me", "p", "Dynamite" },
        { D + 7200, "off", 0, 0, 0 },
        -- Day two: Anna again, a gift from her, a second death to Grim.
        { D + 86400, "on", 0, 0, 0, 21 },
        { D + 86500, "grp", 0, 0, 0, "party", { ANNA } },
        { D + 86600, "eq", 0, 0, 0, 3, 2000, "item:2000", nil, { how = "trade", name = "Anna" } },
        { D + 87100, "grpx", 0, 0, 0, { duration = 600, kills = 12, xp = 800 } },
        { D + 88000, "die", 0, 1, 2, "Grim", "p", "Aimed Shot" },
        { D + 89000, "off", 0, 0, 0 },
    },
}
local model = Social.Build(journey, "Me")

-- 1. The model.
check(#model.groups == 5, "five groups, got " .. #model.groups)
check(#model.groups[2].quests == 1 and model.groups[2].quests[1].title == "Wolves Across the Border", "the quest done in a group")
check(#model.groups[2].rares == 1 and model.groups[2].rares[1].name == "Mother Fang", "the rare killed in a group")
check(#model.runs == 1 and model.runs[1].name == "Deadmines", "one run, the Deadmines")
local run = model.runs[1]
check(run.t == D + 200 and run.finish == D + 3800, "the run runs from its in to its out")
check(#run.blues == 2, "the run's two blues, not the green, got " .. #run.blues)
check(#run.dings == 1 and run.dings[1].level == 21, "the player's level up in the run")
check(Social.RunDings(run) == 2, "the player's and Ben's level ups, got " .. Social.RunDings(run))
check(run.group == model.groups[1] and model.groups[1].run == run, "the run is joined to its group")
check(#model.kills == 2, "two deaths to Grim, not the player's own, got " .. #model.kills)
check(#model.gifts == 1 and model.gifts[1].from == "Anna", "Anna's gift")
check(#model.again == 1 and model.again[1].member[2] == "Anna", "Anna seen again")
check(Social.Higher(model.groups[4])[2] == "Dan", "Dan is a higher player")
check(Social.Higher(model.groups[1]) == nil, "nobody in the run is higher")

-- 2. All time.
local all = Social.Window(model, nil, nil, D + 80000)
check(all.summary.players == 5, "five players grouped with, got " .. all.summary.players)
check(all.summary.fresh == 5, "all five met for the first time")
check(all.summary.runs == 1, "one run")
check(all.before == nil, "no stretch before all time")
local kinds = {}
for _, row in ipairs(all.rows) do kinds[#kinds + 1] = row.kind end
local seq = table.concat(kinds, ",")
check(seq == "killed,gift,group,again,killed,higher,short,group,run", "the rows newest first, got " .. seq)
check(all.rows[1].new and not all.rows[#all.rows].new, "rows after seen are new, older ones are not")
for _, row in ipairs(all.rows) do
    if row.kind == "short" then check(row.count == 1, "one short group on day one") end
    if row.kind == "run" then
        local holds = table.concat(row.records, ",")
        check(holds == "longest,kills,xp,blues,dings", "the run holds its records, got " .. holds)
    end
end
for _, r in ipairs(all.records) do check(not r.set, "nothing is set inside all time") end

-- 3. Records.
local records = {}
for _, r in ipairs(Social.Records(model)) do records[r.key] = r end
check(records.longest.value == 3600, "the longest run")
check(records.players.value == 5 and records.players.prev == nil, "five players on day one, the first record")
check(records.repeats == nil, "no dungeon twice in a day, so no such record")
check(records.killer.value == 2 and records.killer.what.killer == "Grim", "Grim killed the player twice")
check(records.killer.prev == nil, "the killer record has nothing before it")

-- 4. Day two, against day one.
local day2 = Social.Window(model, D + 80000, D + 90000, nil)
check(day2.summary.players == 1 and day2.summary.fresh == 0, "Anna again, not new")
check(day2.before and day2.before.players == 0, "the stretch before day two is the night")
check(day2.rows[1].new == nil or day2.rows[1].new == false, "nothing is new without seen")
local set = {}
for _, r in ipairs(day2.records) do if r.set then set[#set + 1] = r.record.key end end
check(table.concat(set, ",") == "killer", "Grim's second kill set the killer record on day two")

-- 5. A stretch with no groups shows the ones before it.
local quiet = Social.Window(model, D + 7050, D + 7090, nil)
check(#quiet.rows == 0, "nothing in the quiet stretch")
check(quiet.earlier and #quiet.earlier == 4, "the four groups before it, got " .. (quiet.earlier and #quiet.earlier or 0))
check(quiet.earlier[1].kind == "higher" and quiet.earlier[4].kind == "run", "newest first, the run as a run")

-- 6. One player.
local anna = Social.Person(model, "P-1")
check(anna and anna.member[2] == "Anna", "Anna's card")
check(anna.groups == 2 and anna.runs == 1, "two groups with Anna, one of them the run")
check(anna.seconds == 3800 + 600 and anna.kills == 150 + 12, "time and kills with Anna")
check(anna.first == model.groups[1] and anna.firstLevel == 20 and anna.myFirstLevel == 20, "where Anna was first met")
check(anna.together[1].run == run and anna.together[1].to == 20, "the run with Anna, her level at its end")
check(anna.myDings == 1, "the player's level up while with Anna")
local eve = Social.Person(model, "P-5")
check(#eve.quests == 1 and #eve.rares == 1, "the quest and the rare done with Eve")
check(#anna.gifts == 1 and #anna.killedMe == 0, "Anna's gift")
local ben = Social.Person(model, "P-2")
check(ben.dings == 1 and ben.groups == 1, "Ben levelled once with the player")
check(Social.Person(model, "P-9") == nil, "nobody for a player never grouped with")
-- A killer matched by name, though written another way.
local grim = Social.Build({ events = {
    { D, "grp", 0, 0, 0, "party", { M("P-7", "Grim-Reaper", "HUNTER", 30) } },
    { D + 100, "grpx", 0, 0, 0, { duration = 100 } },
    { D + 200, "die", 0, 0, 0, "Grim Reaper", "p", "Arcane Shot" },
} }, "Me")
check(#Social.Person(grim, "P-7").killedMe == 1, "Grim Reaper killed the player after grouping with them")

-- 7. Changed.
check(not Social.Changed(model, journey), "unchanged")
journey.events[#journey.events + 1] = { D + 90000, "on", 0, 0, 0, 21 }
check(Social.Changed(model, journey), "a new event changes it")

if failures > 0 then
    print(("social_test: %d failure(s)"):format(failures))
    os.exit(1)
end
print("social_test: ok")
