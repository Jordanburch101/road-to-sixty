-- Finding a boss's page in Dungeon Journal's table and AtlasLoot's, as each is shaped (stand-ins, made up here): run from
-- apps/smooth-map with `luajit tests/bosspage_test.lua`.
local ns = {}
assert(loadfile("SmoothMap/BossPage.lua"))("SmoothMap", ns)
local B, failed = ns.BossPage, 0
local function Is(what, want1, want2, got1, got2)
    if got1 == want1 and got2 == want2 then return end
    failed = failed + 1
    print(("%s: %s %s, not %s %s"):format(what, tostring(got1), tostring(got2), tostring(want1), tostring(want2)))
end

local journal = {
    ["The Deadmines"] = { bosses = { { name = "Rhahk'Zor" }, { name = "Miner Johnson" }, { name = "Sneed's Shredder" }, { name = "Sneed" } } },
    ["Scarlet Monastery: Library"] = { bosses = { { name = "Houndmaster Loksey" }, { name = "Arcanist Doan" } } },
    ["Scarlet Monastery: Armory"] = { bosses = { { name = "Herod" } } },
    ["Shadowfang Keep"] = { bosses = { { name = "Fel Steed / Shadow Charger" } } },
    ["Broken"] = { bosses = "nonsense" },
    ["Odd"] = 7,
}
Is("by its boss, its own name for the dungeon", "The Deadmines", 1, B.InJournal(journal, "Rhahk'Zor", { "Deadmines" }))
Is("its order, not ours", "The Deadmines", 4, B.InJournal(journal, "Sneed", { "Deadmines" }))
Is("in any case", "The Deadmines", 3, B.InJournal(journal, "sneed's shredder", {}))
Is("a wing found by its boss", "Scarlet Monastery: Armory", 1, B.InJournal(journal, "Herod", { "Scarlet Monastery" }))
Is("a boss it hasn't: the dungeon", "Shadowfang Keep", nil, B.InJournal(journal, "Fel Steed", { "Shadowfang Keep" }))
Is("by our name with The", "The Deadmines", nil, B.InJournal(journal, "Nobody", { "Deadmines" }))
Is("by our name without The", "Shadowfang Keep", nil, B.InJournal(journal, nil, { "The Shadowfang Keep" }))
Is("nothing", nil, nil, B.InJournal(journal, "Nobody", { "Nowhere" }))
Is("no table", nil, nil, B.InJournal(nil, "Sneed", { "Deadmines" }))
-- A namesake in two: the one our names say.
journal["Elsewhere"] = { bosses = { { name = "Sneed" } } }
Is("a namesake", "The Deadmines", 4, B.InJournal(journal, "Sneed", { "The Deadmines" }))

local atlas = {
    TheDeadmines = { InstanceID = 36, items = { { name = "Rhahk'Zor" }, { name = "Miner Johnson" }, { name = "Sneed" }, { ExtraList = true } } },
    Ragefire = { InstanceID = 389, items = {} },
    Junk = "nonsense",
}
Is("by the instance and name", "TheDeadmines", 3, B.InAtlas(atlas, 36, "Sneed"))
Is("a name in another language: the instance", "TheDeadmines", nil, B.InAtlas(atlas, 36, "Sneed le Déchiqueteur"))
Is("no boss: the instance", "TheDeadmines", nil, B.InAtlas(atlas, 36, nil))
Is("another instance", nil, nil, B.InAtlas(atlas, 999, "Sneed"))
Is("not loaded", nil, nil, B.InAtlas(nil, 36, "Sneed"))

-- Loot, by the encounter's NPCs (Sneed and his Shredder), else by name; none twice; headers left out.
local function List(t) return table.concat(t, ",") end
local npcs = B.Npcs({ [644] = 2741, [643] = 2742, [642] = 2742 }, 2742)
Is("an encounter's NPCs", true, true, npcs[643], npcs[642])
Is("not another's", nil, nil, npcs[644])
local lootJournal = {
    ["The Deadmines"] = { bosses = {
        { name = "Rhahk'Zor", npcID = 644, loot = { { 872, "Rockslicer" }, { 5187, "Hammer" } } },
        { name = "Sneed's Shredder", npcID = 642, loot = { { 1937, "Buzz Saw" }, { 2169, "Buzzer Blade" } } },
        { name = "Sneed", npcID = 643, loot = { { 5195, "Gold-flecked Gloves" }, { 1937, "Buzz Saw again" } } },
    } },
}
Is("Sneed's and his Shredder's", "1937,2169,5195", nil, List(B.JournalLoot(lootJournal, npcs, "Sneed", { "Deadmines" })))
Is("by name, without NPCs", "872,5187", nil, List(B.JournalLoot(lootJournal, {}, "Rhahk'Zor", { "Deadmines" })))
Is("a boss and dungeon it hasn't", "", nil, List(B.JournalLoot(lootJournal, {}, "Hogger", { "Nowhere" })))
local lootAtlas = {
    TheDeadmines = { InstanceID = 36, items = {
        { name = "Rhahk'Zor", npcID = 644, [1] = { { 1, 872 }, { 3, 5187 }, { 16, "INV_Box_01", nil, "Forever" }, { 17, 273289 } }, [3] = { { 1, 99999 } } },
        { name = "Sneed's Shredder", npcID = 642, [1] = { { 1, 1937 } } },
    } },
}
Is("AtlasLoot's first difficulty, headers left out", "872,5187,273289", nil, List(B.AtlasLoot(lootAtlas, 36, B.Npcs({ [644] = 2741 }, 2741), "Rhahk'Zor")))
Is("the Shredder's for Sneed", "1937", nil, List(B.AtlasLoot(lootAtlas, 36, npcs, "Sneed")))
Is("another instance", "", nil, List(B.AtlasLoot(lootAtlas, 999, npcs, "Sneed")))
Is("not loaded", "", nil, List(B.AtlasLoot(nil, 36, npcs, "Sneed")))

print(failed == 0 and "Boss page test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
