-- A dungeon's progress: which copy a visit is, which bosses died, the kill message read: run from apps/smooth-map with
-- `luajit tests/progress_test.lua`.
local ns = {}
assert(loadfile("SmoothMap/Progress.lua"))("SmoothMap", ns)
assert(loadfile("SmoothMap/DungeonFacts.lua"))("SmoothMap", ns)
local P, failed = ns.Progress, 0
local function Is(what, got, want)
    if got == want then return end
    failed = failed + 1
    print(("%s: %s, not %s"):format(what, tostring(got), tostring(want)))
end
local DM = ns.DUNGEON_FACTS[36]
Is("the Deadmines' first boss", DM[3][1], "Rhahk'Zor")
Is("and its encounter", DM[4][1], 2741)
for map, f in pairs(ns.DUNGEON_FACTS) do
    if #f[3] ~= #f[4] then failed = failed + 1 print(map .. ": names and encounters don't pair") end
end

-- Which boss: by encounter ID, by name in any case, never a namesake's pet.
Is("by ID", select(2, P.Which(DM, 2747)), 2747)
Is("by name", select(2, P.Which(DM, nil, "edwin vancleef")), 2747)
Is("the ID first", select(2, P.Which(DM, 2741, "Edwin VanCleef")), 2741)
Is("not his shredder", P.Which(DM, nil, "Sneed's Shredder"), nil)
Is("another dungeon's", P.Which(DM, 9999, "Hogger"), nil)
Is("no facts", P.Which(nil, 2741), nil)

-- A run: kills are news once.
local run = P:Enter(nil, 36, 1000, { "A", "B" })
Is("new run", run.since, 1000)
Is("a kill", P:Kill(run, DM, 2741, "Rhahk'Zor", 1100), 2741)
Is("the same kill told again (BOSS_KILL after ENCOUNTER_END)", P:Kill(run, DM, 2741, nil, 1101), nil)
Is("by the kill message", P:Kill(run, DM, nil, "Sneed", 1200), 2742)
Is("a trash mob", P:Kill(run, DM, nil, "Defias Overseer", 1250), nil)
Is("down", (P:Count(run, DM)), 2)
Is("of", select(2, P:Count(run, DM)), 8)

-- Out for a repair and back with part of the group: the same copy.
P:Leave(run, 1300)
Is("left", run.left, 1300)
Is("shown outside", P:Of(run, 36, 1400), run)
Is("not for another dungeon", P:Of(run, 34, 1400), nil)
local back = P:Enter(run, 36, 1500, { "B", "C" })
Is("back soon", back, run)
Is("in again", back.left, nil)
Is("kills kept", (P:Count(back, DM)), 2)
Is("group noted", back.who[2], "C")

-- Solo after a group: nobody to say otherwise, so the same.
P:Leave(back, 1600)
Is("solo back", P:Enter(back, 36, 1700, {}), back)

-- Long away, a stranger's group, another dungeon: another copy.
P:Leave(back, 2000)
Is("not shown long after", P:Of(back, 36, 2000 + P.KEEP + 1), nil)
local later = P:Enter(back, 36, 2000 + P.KEEP + 1, { "B" })
Is("long after", later == back, false)
Is("fresh", (P:Count(later, DM)), 0)
P:Kill(later, DM, 2741, nil, 4000)
P:Leave(later, 4100)
Is("strangers", P:Enter(later, 36, 4200, { "X", "Y" }) == later, false)
Is("another dungeon", P:Enter(later, 34, 4200, { "B" }).map, 34)
Is("a broken save", P:Enter({ map = 36 }, 36, 10, {}).killed ~= nil, true)
Is("a broken save shown", P:Of({ map = 36 }, 36, 10), nil)

-- A looted creature's GUID: who, where, which copy.
local npc, map, copy = P.FromGuid("Creature-0-5250-36-1234-644-0000ABCDEF")
Is("loot's NPC", npc, 644)
Is("loot's map", map, 36)
Is("loot's copy", copy, "1234")
Is("a player's GUID", P.FromGuid("Player-5250-0ABC1234"), nil)
Is("a chest's GUID", P.FromGuid("GameObject-0-5250-36-1234-12345-0000ABCDEF"), nil)
Is("nothing", P.FromGuid(nil), nil)
Is("Sneed's Shredder is Sneed's fight", P.NPCS[36][642], 2742)
for map, npcs in pairs(P.NPCS) do
    for n, e in pairs(npcs) do
        if not P.Which(ns.DUNGEON_FACTS[map], e) then failed = failed + 1 print(("%d: NPC %d's encounter %d isn't one of its bosses"):format(map, n, e)) end
    end
end

-- Loot tells the copy: the first sets it, the same keeps the run, another starts a new one.
local looted = P:Enter(nil, 36, 5000, {})
P:Kill(looted, DM, 2741, nil, 5100)
Is("copy set", P:Copy(looted, 36, "1234", 5100, {}), looted)
Is("its copy", looted.copy, "1234")
Is("same copy", P:Copy(looted, 36, "1234", 5200, {}), looted)
local other = P:Copy(looted, 36, "9999", 5300, {})
Is("another copy", other == looted, false)
Is("starts afresh", (P:Count(other, DM)), 0)
Is("with its copy", other.copy, "9999")
Is("another dungeon's loot", P:Copy(looted, 34, "9999", 5300, {}), looted)

-- By hand: down, and up again.
Is("marked down", P:Toggle(other, 2747, 5400), true)
Is("counted", (P:Count(other, DM)), 1)
Is("marked up", P:Toggle(other, 2747, 5500), false)
Is("not counted", (P:Count(other, DM)), 0)

-- The kill message, in the client's own form.
local xp = P.Pattern("%s dies, you gain %d experience.")
Is("plain", ("Rhahk'Zor dies, you gain 300 experience."):match(xp), "Rhahk'Zor")
Is("rested", ("Mr. Smite dies, you gain 412 experience. (+206 exp Rested bonus)"):match(xp), "Mr. Smite")
Is("not another message", ("You gain 300 experience."):match(xp), nil)
Is("numbered", ("Sneed meurt, vous gagnez 120 points d'expérience."):match(P.Pattern("%1$s meurt, vous gagnez %2$d points d'expérience.")), "Sneed")
Is("magic letters", ("50% of Cookie (x) done"):match(P.Pattern("50%% of %s (x) done")), "Cookie")
Is("reset", ("The Deadmines has been reset."):match(P.Pattern("%s has been reset.")), "The Deadmines")
Is("no format", P.Pattern(nil), nil)
Is("an unknown argument", P.Pattern("%f dies"), nil)

print(failed == 0 and "Progress test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
