-- seconds: 40
-- unstopped
-- A boss's page from Smooth Map without Dungeon Journal (#378; with --addon for it, Smooth Map Assets and the game's own
-- AtlasLootClassic, AtlasLootClassic_Data and AtlasLootClassic_DungeonsAndRaids): AtlasLoot's window opens on the Deadmines, at
-- the boss asked for, found by the instance's map and the boss's name. AtlasLoot itself doesn't load whole in the simulator: two
-- errors of its own as it loads (source.lua's "Sources" missing, and one in a chunk of the loader's) make the run read FAILED,
-- with none of this scenario's checks failed. Look for a "failed:" line, which would be ours.

-- (the simulator gives no area's name, which AtlasLoot's tables take as they load, after the test bed's own files: names stand in)
if C_Map and C_Map.GetAreaInfo and not C_Map.GetAreaInfo(1581) then
    C_Map.GetAreaInfo = function(id) return id == 1581 and "The Deadmines" or ("Area " .. tostring(id)) end
end

return function(Drive, World)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    assert(not rawget(_G, "ForeverDungeonJournal_NS"), "Dungeon Journal is loaded")
    local gui = assert(AtlasLoot and AtlasLoot.GUI and AtlasLoot.GUI.frame, "AtlasLoot has no window")
    assert(frame.bosspage:Which() == "AtlasLoot", "not AtlasLoot: " .. tostring(frame.bosspage:Which()))
    assert(frame.bosspage:Open(36, "Sneed", { "Deadmines" }) == "AtlasLoot", "Sneed didn't open")
    Drive.Wait(1)
    assert(gui:IsShown(), "its window isn't shown")
    -- (over the map and our dungeon map while it shows, put back once it closes)
    assert(gui:GetFrameStrata() == "FULLSCREEN", "not lifted over the map: " .. gui:GetFrameStrata())
    local db = AtlasLoot.db.GUI.selected
    local data = AtlasLoot.ItemDB:Get("AtlasLootClassic_DungeonsAndRaids")
    assert(db[1] == "AtlasLootClassic_DungeonsAndRaids" and db[2] == "TheDeadmines", ("on %s, %s"):format(tostring(db[1]), tostring(db[2])))
    assert(data.TheDeadmines.items[db[3]].name == "Sneed", "not on Sneed: " .. tostring(db[3]))
    gui:Hide()
    assert(gui:GetFrameStrata() ~= "FULLSCREEN", "still lifted once closed")
    Drive.Wait(1)
end
