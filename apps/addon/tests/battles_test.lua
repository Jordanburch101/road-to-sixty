-- Offline test of Battles.lua's pure part: which kills and deaths count
-- (players killed, deaths by players or their pets, none inside instances
-- or on continents the map lacks), grouping them by place on screen, and a
-- battle's summary. Run with LuaJIT from apps/addon: luajit tests/battles_test.lua

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

local ns = { Command = function() end }
date = os.date
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
-- (the drawing part calls the game only when the map uses it)
assert(loadfile("RoadToSixty/Battles.lua"))("RoadToSixty", ns)
assert(loadfile("RoadToSixty/BattleReport.lua"))("RoadToSixty", ns)
assert(loadfile("RoadToSixty/WarRecord.lua"))("RoadToSixty", ns)
local Battles, Report, War = ns.Battles, ns.BattleReport, ns.WarRecord

-- Content units are world yards / 10 on continent 0; continent 1 is not on the map.
local toContent = { [0] = function(x, y) return x / 10, y / 10 end }
local events = {
    { 100, "zone", 0, 0, 0, 1424 },
    { 110, "hk", 0, 1000, 1000, "Gorehowl", "Scout", 50, "WARRIOR", 24 },
    { 120, "die", 0, 1010, 1000, "Zuljin", "p", "Aimed Shot", "HUNTER", 30, "Troll" },
    { 130, "die", 0, 1020, 1000, "Defias Pillager" },              -- a creature: no
    { 140, "die", 0, 1000, 1010, "Falling", "e" },                 -- the world: no
    { 150, "die", 0, 1005, 1005, "Yshaarj", "pet" },               -- a player's pet: yes
                                                                   -- (a killer described, from 1.21)
    { 160, "hk", 0, 1000, 1000, "Gorehowl", nil, 40, "WARRIOR" },
    { 170, "in", 0, 1000, 1000, 489, "Warsong Gulch", "pvp" },
    { 180, "die", 0, 1000, 1000, "Thrall", "p" },                  -- inside: no
    { 190, "out", 0, 1000, 1000, 489 },
    { 200, "zone", 0, 0, 0, 1434 },
    { 210, "hk", 0, 5000, 5000, "Rexxar", nil, 12, "HUNTER" },
    { 220, "hk", 1, 1000, 1000, "Cairne", nil, 10 },               -- a continent the map lacks: no
    { 230, "die", 0, 1000, 1000, "Hollow Grimtusk", "p", "Dynamite Backfire" },  -- the player's own blow: no
    { 240, "die", 0, 1000, 1000, "Hollow Grimtusk", "self", "Dynamite Backfire" }, -- no
}
local entries = Battles.Collect(events, toContent, { ["Hollow Grimtusk"] = true })
check(#entries == 5, "kills and deaths by players outside instances: " .. #entries)
check(entries[1].kill and entries[1].x == 100 and entries[1].wx == 1000 and entries[1].honor == 50
    and entries[1].zone == 1424 and entries[1].class == "WARRIOR", "a kill, placed, with its zone")
check(entries[2].death and entries[2].name == "Zuljin" and entries[2].honor == 0 and entries[2].class == "HUNTER"
    and entries[2].level == 30 and entries[2].race == "Troll", "a death by a player, the killer described")
check(entries[3].death and entries[3].name == "Yshaarj", "a death by a player's pet")
check(entries[5].name == "Rexxar" and entries[5].zone == 1434, "the zone is the one last entered")

-- On screen, whole battles join when their markers would overlap, and part
-- again zoomed in, never splitting one (Jordan: a battle splitting into other
-- things as the map zoomed was confusing). Two battles 10 content units apart.
local function Fight(cx, t, kills, deaths)
    local list = {}
    for i = 1, kills + deaths do list[i] = { t = t + i, kill = i <= kills, death = i > kills } end
    return { cx = cx, cy = 0, kills = kills, deaths = deaths, honor = kills * 10, first = t + 1,
        last = t + kills + deaths, entries = list }
end
local a, b = Fight(100, 0, 3, 1), Fight(110, 1000, 1, 4)
local joined = Battles.Combine({ a, b }, function(f) return f.cx, f.cy end, 44)
check(#joined == 1 and joined[1].kills == 4 and joined[1].deaths == 5 and joined[1].honor == 40
    and joined[1].first == 1 and joined[1].last == 1005 and #joined[1].entries == 9,
    "overlapping on screen, two whole battles show as one")
check(math.abs(joined[1].x - (100 * 4 + 110 * 5) / 9) < 1e-9, "its middle weighted by their kills and deaths")
check(joined[1].entries[1].t < joined[1].entries[9].t, "their kills and deaths in time order")
local parted = Battles.Combine({ a, b }, function(f) return f.cx * 10, f.cy end, 44)
check(#parted == 2 and parted[1].kills == 3 and parted[1].deaths == 1 and parted[2].kills == 1 and parted[2].deaths == 4,
    "zoomed in, they part as the same two whole battles")
check(#Battles.Combine({ a, b }, function(f) if f == a then return 0, 0 end end, 44) == 1, "one placed nowhere left out")
check(#Battles.Combine({}, function() end, 44) == 0, "nothing to show")

-- Left a dungeon, its "out" not logged yet (Journal.lua waits for a run back
-- in): a fight at its door counts. Inside a battleground nothing does.
local door = Battles.Collect({
    { 100, "in", 0, 1000, 1000, 36, "The Deadmines", "party" },
    { 110, "die", 0, 1000, 1000, "Gorehowl", "p" },
    { 120, "in", 0, 1000, 1000, 489, "Warsong Gulch", "pvp" },
    { 130, "die", 0, 1000, 1000, "Thrall", "p" },
}, toContent)
check(#door == 1 and door[1].name == "Gorehowl", "a fight at a dungeon's door counts, one in a battleground not")

-- The replay's battles: by place and time, whatever the zoom. Four or more
-- kills and deaths within 400 yards and half an hour of each other make one.
local function At(t, wx, wy, kill, c)
    return { t = t, c = c or 0, wx = wx, wy = wy, kill = kill, death = not kill, honor = kill and 10 or 0 }
end
local scenes = Battles.Scenes({
    At(0, 0, 0, true), At(60, 50, 0, false), At(120, 0, 50, true), At(180, 30, 30, true),   -- one battle
    At(200, 5000, 0, true), At(260, 5000, 0, true),                                          -- too few, far off
    At(4000, 0, 0, true), At(4060, 0, 0, false), At(4120, 0, 0, true),                       -- an hour on: three, too few
    At(9000, 0, 0, true), At(9030, 0, 0, true), At(9060, 0, 0, true), At(9070, 0, 0, true, 1),  -- one on another continent
})
check(#scenes == 1 and scenes[1].kills == 3 and scenes[1].deaths == 1 and scenes[1].first == 0 and scenes[1].last == 180
    and scenes[1].honor == 30, "the replay's battles: by place and time, four or more: " .. #scenes)
-- A kill down the road mid-fight doesn't split the fight it left.
local chased = Battles.Scenes({
    At(0, 0, 0, true), At(60, 0, 0, true), At(120, 0, 0, true), At(150, 600, 0, true),
    At(200, 0, 0, true), At(260, 0, 0, false),
})
check(#chased == 1 and #chased[1].entries == 5 and chased[1].last == 260,
    "a chase away mid-fight leaves the fight whole: " .. #chased)

-- Places: battles fought within 600 yards of each other, whenever, are one
-- place (Jordan: repeated wars at Tarren Mill); another continent or far off
-- is another.
local function Scene(t, wx, c) return { t = t, first = t, c = c or 0, wx = wx, wy = 0, entries = { {}, {}, {}, {} } } end
local places = Battles.Places({ Scene(0, 0), Scene(86400, 300), Scene(9e5, 550), Scene(100, 5000), Scene(200, 0, 1) })
check(#places == 3 and #places[1].battles == 3, "three battles weeks apart at one place, one far off, one elsewhere: "
    .. #places)
local third = places[1].battles[3]
check(third.number == 3 and third.place == places[1] and places[2].battles[1].number == 1,
    "each battle numbered in the order fought at its place")
check(math.abs(places[1].wx - (0 + 300 + 550) / 3) < 1e-9, "a place's middle is its battles'")

-- The war record: results in order, the nemesis and mark, the biggest.
local function Fought(kills, deaths, killer, victim)
    local list = {}
    for i = 1, kills do list[#list + 1] = { t = i, kill = true, name = victim } end
    for i = 1, deaths do list[#list + 1] = { t = 50 + i, death = true, name = killer } end
    return { kills = kills, deaths = deaths, first = 0, entries = list }
end
local war = { battles = { Fought(3, 2, "Gorehowl", "Zuljin"), Fought(2, 3, "Gorehowl", "Ann"), Fought(9, 5, "Rexxar", "Zuljin"),
    Fought(3, 3, "Gorehowl", "Bob"), Fought(4, 1, "Cy", "Zuljin") } }
local wf = War.Facts(war)
check(wf.won == 3 and wf.lost == 1 and wf.even == 1 and table.concat(wf.results, ",") == "won,lost,won,even,won",
    "each battle's result, in order")
check(wf.killer.name == "Gorehowl" and wf.killer.count == 8 and wf.victim.name == "Zuljin" and wf.victim.count == 16,
    "the nemesis and the mark across the place's battles")
check(wf.biggest == war.battles[3], "the biggest battle")
check(War.Title(war, "Tarren Mill") == "The War for Tarren Mill" and War.Title({ battles = { 1, 2 } }, "The Crossroads")
    == "Battles at the Crossroads", "a war from five battles, fewer are battles at the place")

-- The summary: the zone most of it was in, who was killed most, who killed most.
local battles = Battles.Scenes(entries)
check(#battles == 1 and #battles[1].entries == 4, "the four close together a battle, the far kill none")
local s = Battles.Summary(battles[1])
check(s.zone == 1424, "the zone of the battle")
check(s.victim and s.victim.name == "Gorehowl" and s.victim.count == 2 and s.victim.class == "WARRIOR", "killed most")
check(s.killer and s.killer.count == 1 and s.killer.name == "Zuljin", "killed by most; ties go to the first")

-- The report: the verdict from the score, the line naming who stands out,
-- the foe on the right (who killed the player most, else who they killed
-- most), the enemy's dead by class, the player's killers, the order.
local function Battle(list)
    local b = { kills = 0, deaths = 0, entries = list }
    for _, e in ipairs(list) do
        b.kills, b.deaths = b.kills + (e.kill and 1 or 0), b.deaths + (e.death and 1 or 0)
    end
    return b
end
local function Kill(t, name, class) return { t = t, kill = true, name = name, class = class } end
local function Death(t, name, class) return { t = t, death = true, name = name, class = class } end
local lost = Battle({ Kill(1, "Ann", "WARRIOR"), Death(2, "Gorehowl"), Death(3, "Gorehowl"), Kill(4, "Bob", "WARRIOR"),
    Death(5, "Gorehowl"), Death(6, "Zuljin", "HUNTER"), Kill(7, "Cy") })
local facts = Report.Facts(lost, { Gorehowl = { class = "WARRIOR", level = 24, race = "Orc" } }, "Horde")
check(facts.outcome == "lost" and facts.verdict == "A bloody defeat" and facts.line == "Gorehowl struck you down three times.",
    "a lost battle: " .. tostring(facts.verdict) .. " / " .. tostring(facts.line))
check(facts.foe.name == "Gorehowl" and facts.foe.killer and facts.foe.count == 3 and facts.foe.class == "WARRIOR"
    and facts.foe.level == 24, "the foe: who killed the player most, described from the journey's other fights")
check(#facts.fallen == 2 and facts.fallen[1].class == "WARRIOR" and facts.fallen[1].count == 2
    and facts.fallen[2].class == nil and facts.fallen[2].count == 1, "the enemy's dead by class, unseen ones apart")
-- A kill unseen counts as the class seen of that player at another fight in
-- the battle, else in the journey; "?" only for one never seen.
local unseen = Report.Facts(Battle({ Kill(1, "Ann"), Kill(2, "Ann", "MAGE"), Kill(3, "Dee"), Kill(4, "Cy") }),
    { Dee = { class = "ROGUE" } }, "Horde")
local byClass = {}
for _, c in ipairs(unseen.fallen) do byClass[c.class or "?"] = c.count end
check(byClass.MAGE == 2 and byClass.ROGUE == 1 and byClass["?"] == 1 and #unseen.fallen == 3,
    "unseen kills take the class seen elsewhere")
check(#facts.killers == 2 and facts.killers[1].name == "Gorehowl" and facts.killers[2].class == "HUNTER", "the killers, most first")
check(table.concat((function() local s = {} for i, k in ipairs(facts.flow) do s[i] = k and "k" or "d" end return s end)(), "")
    == "kddkddk", "how it went, in order")
facts = Report.Facts(Battle({ Kill(1, "Ann"), Kill(2, "Ann"), Kill(3, "Bob") }), nil, "Horde")
check(facts.verdict == "A glorious victory!" and facts.line == "Ann fell to you twice." and facts.foe.name == "Ann"
    and not facts.foe.killer and facts.outcome == "won", "never died: the foe is who they killed most")
facts = Report.Facts(Battle({ Kill(1, "Ann"), Death(2, "Bob"), Kill(3, "Cy") }), nil, "Horde")
check(facts.verdict == "A hard-won victory" and facts.line == "2 of the Horde fell.", "a victory, no one twice: " .. facts.line)
check(Report.Facts(Battle({ Kill(1, "Ann"), Death(2, "Bob") }), nil, "Horde").verdict == "Neither side gave ground", "even")
check(Report.Facts(Battle({ Kill(1, "Ann") }), nil, "Horde").line == "Ann fell to you.", "a lone victory")
check(Report.Facts(Battle({ Death(1, "Bob") }), nil, "Horde").verdict == "Ambushed", "ambushed")
facts = Report.Facts(Battle({ Death(1, "Bob"), Death(2, "Cy") }), nil, "Alliance")
check(facts.verdict == "Routed" and facts.line == "2 of the Alliance took you down.", "routed: " .. facts.line)

-- The title: by the fight's size, and at the ends how one-sided it was.
check(Report.Title(1, 0, "Goldshire") == "Skirmish at Goldshire", "one kill")
check(Report.Title(0, 1, "Goldshire") == "Ambush at Goldshire", "one death")
check(Report.Title(2, 2, "Goldshire") == "Clash at Goldshire", "four")
check(Report.Title(4, 9, "Kharanos") == "The Battle of Kharanos", "thirteen")
check(Report.Title(18, 7, "Tarren Mill") == "The War for Tarren Mill", "twenty-five")
check(Report.Title(6, 0, "Goldshire") == "The Rout at Goldshire" and Report.Title(0, 5, "Goldshire") == "The Massacre at Goldshire",
    "one-sided")
check(Report.Title(4, 9, "The Crossroads") == "The Battle of the Crossroads", "a place named The ...")
check(Report.Title(3, 3, nil) == "A Battle", "no place")
-- Several at one place are numbered in Roman numerals at the end (Jordan's call).
check(Report.Title(4, 9, "Tarren Mill", 12) == "The Battle of Tarren Mill XII", "a numbered title")
check(Report.Roman(1) == "I" and Report.Roman(4) == "IV" and Report.Roman(9) == "IX" and Report.Roman(14) == "XIV"
    and Report.Roman(40) == "XL" and Report.Roman(1994) == "MCMXCIV", "Roman numerals")
local alone, many = { battles = { 1 } }, { battles = { 1, 2, 3 } }
check(Report.Number({ number = 1, place = alone }) == nil and Report.Number({ number = 3, place = many }) == 3,
    "numbered only where its place has seen more than one")

-- When: minutes of fighting on one day, dates across days.
local day = os.time({ year = 2026, month = 11, day = 6, hour = 20 })
check(Report.When(day, day + 14 * 60) == "6 Nov, 14 minutes of fighting", "minutes: " .. Report.When(day, day + 14 * 60))
check(Report.When(day, day + 20) == "6 Nov", "a moment")
check(Report.When(day, day + 3 * 86400) == "6 to 9 Nov", "days: " .. Report.When(day, day + 3 * 86400))
local later = os.time({ year = 2027, month = 11, day = 9, hour = 20 })
check(Report.When(day, later) == "6 Nov 2026 to 9 Nov 2027", "across years: " .. Report.When(day, later))

-- On the map: each battle is anchored where the map's ToCanvas puts its
-- middle, an offset from the canvas's top left with y already negative
-- (Map.lua). In 1.21.0's first build y was negated again, so battles sat
-- mirrored across the view's top edge and slid against the land when panned.
local made = {}
local function Region()
    local r = {}
    function r.SetAllPoints() end
    function r.SetFrameLevel() end
    function r.GetFrameLevel() return 1 end
    function r.EnableMouse() end
    function r.SetScript() end
    function r.SetTexture() end
    function r.SetTexCoord() end
    function r.SetAtlas() end
    function r.SetColorTexture() end
    function r.SetBlendMode() end
    function r.SetPoint(self, ...) self.point = { ... } end
    function r.ClearAllPoints(self) self.point = nil end
    function r.SetSize() end
    function r.SetVertexColor() end
    function r.SetText(self, text) self.text = text end
    function r.SetShown() end
    function r.Show(self) self.shown = true end
    function r.Hide(self) self.shown = false end
    function r.CreateTexture() return Region() end
    function r.CreateFontString() return Region() end
    return r
end
CreateFrame = function() local f = Region() made[#made + 1] = f return f end
local filteredOut = {}      -- History filter keys turned off
ns.FilterShown = function(key) return not filteredOut[key] end
ns.Range = { Has = function() return true end }
ns.Deaths = { OwnNames = function() return {} end }
ns.view = { events = {
    { 100, "hk", 0, 1000, 2000, "Gorehowl", nil, 50, "WARRIOR" },
    { 110, "hk", 0, 1000, 2000, "Gorehowl", nil, 50, "WARRIOR" },
    { 120, "die", 0, 1000, 2000, "Zuljin", "p" },
    -- far off on screen: a fight of one, too small to be a battle
    { 130, "hk", 0, 9000, 9000, "Rexxar", nil, 12, "HUNTER" },
} }
Battles:Attach(Region())
Battles:Rebuild(toContent)
local function ToCanvas(x, y) return (x - 50) * 2, -(y - 150) * 2 end   -- Map.lua's, the view at 50, 150, zoom 2
-- Three kills and deaths so far: no battle yet.
Battles:Place(125, 2, ToCanvas)
check(#made == 1, "three kills and deaths make no battle: " .. (#made - 1) .. " drawn")
table.insert(ns.view.events, 4, { 125, "die", 0, 1000, 2000, "Zuljin", "p" })
Battles:Rebuild(toContent)
Battles:Place(200, 2, ToCanvas)
check(#made == 2, "four make one, the lone kill far off none: " .. (#made - 1) .. " drawn")
-- The battle's kills and deaths stay under it; the lone kill's marker shows.
local events = ns.view.events
check(Battles.covered[events[1]] and Battles.covered[events[4]] and not Battles.covered[events[5]],
    "a shown battle covers its own kills and deaths only")
check(Battles.InBattle(100, 0, 1000, 2000) and not Battles.InBattle(130, 0, 9000, 9000),
    "a kill in a battle is known as one (History's jump goes fully in), the lone kill not")
-- While the replay plays a battle through, the map's own marker of it stays
-- hidden, known by its events: the entries are made again when new events
-- come in mid-play.
Battles.playing = { [events[2]] = true }
Battles:Rebuild(toContent)
Battles:Place(200, 2, ToCanvas)
check(not made[2].shown, "the battle playing is not drawn twice, after a rebuild too")
Battles.playing = nil
Battles:Place(200, 2, ToCanvas)
local shown = made[2]
local cx, cy = ToCanvas(100, 200)
check(shown and shown.shown and shown.point and shown.point[4] == cx and shown.point[5] == cy,
    ("a battle anchored where ToCanvas puts it: %s, %s for %s, %s"):format(
        tostring(shown and shown.point and shown.point[4]), tostring(shown and shown.point and shown.point[5]), cx, cy))
-- (the colour is |c and eight hex digits, which digits are too)
local SCORE = "^|c%x%x%x%x%x%x%x%x(%d+)|r .-|c%x%x%x%x%x%x%x%x(%d+)|r$"
local function Score(f) return tostring(f.score.text):match(SCORE) end
local scoreKills, scoreDeaths = Score(shown)
check(scoreKills == tostring(shown.battle.kills) and scoreDeaths == tostring(shown.battle.deaths)
    and shown.battle.kills > 0 and shown.battle.deaths > 0,
    "the score under the crests, kills then deaths: " .. tostring(shown.score.text))
local big = Battles.MakeMarker(Region())
Battles.DrawMarker(big, { kills = 12, deaths = 3, entries = {} }, "Horde")
scoreKills, scoreDeaths = Score(big)
check(scoreKills == "12" and scoreDeaths == "3", "a score of two digits in full: " .. tostring(big.score.text))
-- A battle is one fight: with deaths filtered out it still shows whole,
-- and goes only when kills are filtered out too.
filteredOut.pvpDeaths = true
Battles:Place(200, 2, ToCanvas)
check(shown.shown and shown.battle.kills == 2 and shown.battle.deaths == 2,
    "deaths filtered out, the battle whole: " .. tostring(shown.battle.kills) .. " : " .. tostring(shown.battle.deaths))
filteredOut.worldPvP = true
Battles:Place(200, 2, ToCanvas)
check(not shown.shown, "kills and deaths filtered out, no battle")
filteredOut.pvpDeaths, filteredOut.worldPvP = nil, nil
Battles:Place(200, Battles.HIDE_ZOOM, ToCanvas)
check(not shown.shown and next(Battles.covered) == nil, "fully zoomed in, the battles go, their markers with nothing covered")
Battles:Place(50, 2, ToCanvas)
check(not shown.shown, "before the replay reaches it, nothing")

-- /rts battletest's made-up fights join a copy of the events, in time order,
-- and the journey's own list is left alone.
local own = { { 10, "zone" }, { 30, "zone" } }
Battles.testEvents = { { 5, "hk" }, { 20, "die" }, { 40, "hk" } }
local with = Battles.WithTest(own)
check(#own == 2 and #with == 5 and with[1][1] == 5 and with[3][1] == 20 and with[5][1] == 40,
    "the test's events merged into a copy in time order")
Battles.testEvents = nil
check(Battles.WithTest(own) == own, "off, the journey's own list")

-- A marker's look counts the battles of its busiest place, not every battle
-- it combined: two places with one battle each show crests, not banners.
local placeA, placeB = {}, {}
check(Battles.Count({ battles = { { place = placeA }, { place = placeB } } }) == 1,
    "two places' single battles count one")
check(Battles.Count({ battles = { { place = placeA }, { place = placeA }, { place = placeB } } }) == 2,
    "the busiest place's battles count")
check(Battles.Count({ count = 7 }) == 7 and Battles.Count({}) == 1, "a set count, and a lone battle")

if failures > 0 then
    print(failures .. " battle test(s) failed.")
    os.exit(1)
end
print("Battles tests passed.")
