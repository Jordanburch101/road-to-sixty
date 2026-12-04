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
check(run.group == model.groups[1] and model.groups[1].runs[1] == run, "the run is joined to its group")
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
end

-- 3. Instances: every run, alone or not, by kind, newest first.
local runs = Social.Build({ events = {
    { D, "in", 0, 1, 1, 36, "Deadmines", "party" },
    { D + 600, "out", 0, 0, 0, 36, { name = "Deadmines", duration = 600, kills = 40, xp = 2000, type = "party" } },
    { D + 1000, "grp", 0, 0, 0, "raid", { ANNA, BEN } },
    { D + 1100, "in", 0, 2, 2, 409, "Molten Core", "raid" },
    { D + 5000, "out", 0, 0, 0, 409, { name = "Molten Core", duration = 3900, kills = 90, type = "raid" } },
    { D + 5100, "grpx", 0, 0, 0, { duration = 4100 } },
    { D + 6000, "in", 0, 3, 3, 489, "Warsong Gulch", "pvp" },
    { D + 7500, "out", 0, 0, 0, 489, { name = "Warsong Gulch", duration = 1500, type = "pvp",
        pvp = { won = true, hk = 12, honor = 840 } } },
    { D + 8000, "in", 0, 4, 4, 36, "Deadmines", "party" },
    -- An old run's summary without its type: the type comes from its "in".
    { D + 8600, "out", 0, 0, 0, 36, { name = "Deadmines", duration = 600 } },
    { D + 9000, "in", 0, 5, 5, 529, "Arathi Basin", "pvp" },
    { D + 9500, "out", 0, 0, 0, 529, { name = "Arathi Basin", duration = 500, type = "pvp" } },
} }, "Me")
check(#runs.instances == 5, "every run is in the history, got " .. #runs.instances)
check(#runs.runs == 1 and runs.runs[1].name == "Molten Core", "only the raid with a group is a social run")
local sections = Social.Instances(runs)
local kinds2 = {}
for _, sec in ipairs(sections) do kinds2[#kinds2 + 1] = sec.kind .. "=" .. #sec.runs end
check(table.concat(kinds2, ",") == "dungeon=2,raid=1,pvp=2", "dungeons, raids, battlegrounds, got " .. table.concat(kinds2, ","))
check(sections[1].runs[1].t == D + 8000 and sections[1].runs[1].type == "party", "newest first, the old run typed from its in")
check(sections[2].runs[1].group and #sections[2].runs[1].group.members == 2, "the raid with its group")
local wsg = sections[3].runs[2]
check(wsg.name == "Warsong Gulch" and wsg.pvp.won == true and wsg.pvp.honor == 840, "the match's score")
check(wsg.group == nil, "a battleground has no group")
check(sections[3].runs[1].pvp == nil, "a match saved without a score has none")
local early = Social.Instances(runs, D + 2000)
check(#early == 1 and early[1].kind == "dungeon", "up to a moment: the runs ended by then, not the raid still going, got " .. #early)
check(#Social.Instances(runs, D + 5000) == 2, "the raid once it ended")
check(#Social.Instances(Social.Build({ events = {} }, "Me")) == 0, "no runs, no sections")

-- 4. Day two, against day one.
local day2 = Social.Window(model, D + 80000, D + 90000, nil)
check(day2.summary.players == 1 and day2.summary.fresh == 0, "Anna again, not new")
check(day2.before and day2.before.players == 0, "the stretch before day two is the night")
check(day2.rows[1].new == nil or day2.rows[1].new == false, "nothing is new without seen")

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
check(anna.together[1].runs[1] == run and anna.together[1].to == 20, "the run with Anna, her level at its end")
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

-- 7. What the review found (#214).
-- A run left with no summary counts, but has no card to show.
local bare = Social.Build({ events = {
    { D, "grp", 0, 0, 0, "party", { ANNA } },
    { D + 10, "in", 0, 0, 0, 36, "Deadmines", "party" },
    { D + 500, "out", 0, 0, 0, 36 },
    { D + 600, "grpx", 0, 0, 0, { duration = 600 } },
} }, "Me")
check(#bare.runs == 1 and bare.runs[1].e == nil and bare.runs[1].name == "Deadmines", "a bare out: a run without a card")
-- One group, two runs, and an hour of questing after them.
local two = Social.Build({ events = {
    { D, "on", 0, 0, 0, 20 },
    { D, "grp", 0, 0, 0, "party", { ANNA, BEN } },
    { D + 100, "in", 0, 0, 0, 36, "Deadmines", "party" },
    { D + 1900, "out", 0, 0, 0, 36, { name = "Deadmines", duration = 1800, type = "party" } },
    { D + 2000, "in", 0, 0, 0, 36, "Deadmines", "party" },
    { D + 3800, "out", 0, 0, 0, 36, { name = "Deadmines", duration = 1800, type = "party" } },
    { D + 5000, "qd", 0, 0, 0, 7, 100, 0, "The Defias Brotherhood" },
    { D + 7400, "grpx", 0, 0, 0, { duration = 7400, kills = 300 } },
} }, "Me")
check(#two.groups[1].runs == 2 and #two.runs == 2, "both runs kept on their group")
check(Social.Person(two, "P-1").runs == 2, "two runs with Anna, got " .. Social.Person(two, "P-1").runs)
local twoKinds = {}
for _, row in ipairs(Social.Window(two, nil, nil, nil).rows) do twoKinds[#twoKinds + 1] = row.kind end
check(table.concat(twoKinds, ",") == "run,run,group", "both runs and the group's hour outside them, got " .. table.concat(twoKinds, ","))
-- Only the run rows when the runs took the group.
local covered = 0
for _, row in ipairs(Social.Window(model, nil, nil, nil).rows) do if row.group == model.groups[1] then covered = covered + 1 end end
check(covered == 0, "the Deadmines group is told by its run")
-- A friend's journey with gifts that aren't gear, an item string that isn't one, and junk.
local junk = Social.Build({ events = {
    { D, "eq", 0, 0, 0, 3, nil, "item:1", nil, { how = "trade", name = "Anna" } },
    { D + 1, "eq", 0, 0, 0, 3, 2000, "|Hjunk|h", nil, { how = "mail", name = "Ben" } },
    { "soon", "grp", 0, 0, 0, "party", { ANNA } },
    { D + 2, "grp", 0, 0, 0, "party", "not a list" },
    { D + 3, "grpa", 0, 0, 0, { 42, "Odd" } },
    { D + 4, "grpx", 0, 0, 0, { duration = "long", kills = 0 / 0, levels = { ["P-1"] = "ten" } } },
    { D + 5, "loot", 0, 0, 0, "|Hitem:1|h", "epic", 36 },
    { D + 6, "out", 0, 0, 0, 36, "summary" },
    { D + 7, "die", 0, 0, 0, 12, "p" },
} }, "Me")
check(#junk.gifts == 1 and junk.gifts[1].itemID == 2000 and junk.gifts[1].item == nil, "a gift needs an item ID; a junk item string is dropped")
check(#junk.groups == 1 and #junk.groups[1].members == 0 and junk.groups[1].kills == 0, "junk members and numbers are left out")
check(#junk.instances == 1 and junk.instances[1].e == nil, "a summary that isn't one")
check(#junk.kills == 0, "a killer that isn't a name")
check(Social.Window(junk, nil, nil, nil) ~= nil, "a window over junk")
-- Range.lua's open ends: 0 and math.huge are no stretch to compare with.
check(Social.Window(model, 0, D + 90000, nil).before == nil, "levelling from the start: nothing before it")
check(Social.Window(model, D + 80000, math.huge, nil).before == nil, "the endgame to now: nothing after it")
-- All time without any groups says so.
local alone = Social.Window(Social.Build({ events = { { D, "on", 0, 0, 0, 1 } } }, "Me"), nil, nil, nil)
check(#alone.rows == 0 and alone.earlier and #alone.earlier == 0, "a solo journey: no rows, nothing earlier")
-- The player's own names, as the old deaths by their own hand saved them.
local own = Social.Build({ events = {
    { D, "die", 0, 0, 0, "Hollywood Hootsman", "p", "Ez-Thro Dynamite Backfire" },
    { D + 1, "die", 0, 0, 0, "Hollywood", "p", "Dynamite" },
    { D + 2, "die", 0, 0, 0, "Chanimal Hunterr", "p", "Auto Shot" },
} }, { "Hollywood Hootsman", "Hollywood" })
check(#own.kills == 1 and own.kills[1].killer == "Chanimal Hunterr", "the player's own deaths by either name are left out")

-- 8. A long journey builds quickly: thousands of groups, runs and blues.
local long = { events = {} }
local ev = long.events
local t = D
for i = 1, 10000 do
    ev[#ev + 1] = { t, "grp", 0, 0, 0, "party", { M("G-" .. (i % 700), "P" .. i, "MAGE", 30) } }
    if i % 3 == 0 then
        ev[#ev + 1] = { t + 10, "in", 0, 0, 0, 36, "Deadmines", "party" }
        ev[#ev + 1] = { t + 100, "loot", 0, 0, 0, "|Hitem:1|h", 3, 36 }
        ev[#ev + 1] = { t + 200, "loot", 0, 0, 0, "|Hitem:2|h", 3, 36 }
        ev[#ev + 1] = { t + 500, "out", 0, 0, 0, 36, { name = "Deadmines", duration = 490, type = "party" } }
    end
    ev[#ev + 1] = { t + 600, "grpx", 0, 0, 0, { duration = 600, kills = 10 } }
    t = t + 1000
end
local clock = os.clock()
local big = Social.Build(long, "Me")
Social.Window(big, nil, nil, nil)
Social.Person(big, "G-1")
local took = os.clock() - clock
check(#big.runs == 3333 and #big.runs[1].blues == 2, "every run of the long journey with its blues")
check(took < 1, ("a long journey in under a second, took %.2f s"):format(took))
print(("Social on 10,000 groups and 3,333 runs: %d ms"):format(took * 1000))

-- 9. Changed.
check(not Social.Changed(model, journey), "unchanged")
journey.events[#journey.events + 1] = { D + 90000, "on", 0, 0, 0, 21 }
check(Social.Changed(model, journey), "a new event changes it")

if failures > 0 then
    print(("social_test: %d failure(s)"):format(failures))
    os.exit(1)
end
print("social_test: ok")
