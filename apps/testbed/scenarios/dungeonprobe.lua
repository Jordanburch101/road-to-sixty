-- seconds: 30
-- Smooth Map's dungeon probe (developers, #378; with --addon for Smooth Map): inside the Deadmines, pretended here (the instance
-- is this scenario's, not a rule of the client's), it keeps where the character is and each encounter event's arguments, and
-- knows Rhahk'Zor's encounter ID from DungeonFacts.lua; turned off, it keeps nothing more.
return function(Drive, World)
    local was = { GetInstanceInfo = GetInstanceInfo, IsInInstance = IsInInstance }
    GetInstanceInfo = function() return "The Deadmines", "party", 1, "Normal", 5, 0, false, 36, 5, nil end
    IsInInstance = function() return true, "party" end
    local ok, err = pcall(function()
        Drive.Slash("/sm dungeonprobe")
        local db = assert(SmoothMapDB.dungeonProbe, "the probe kept nothing")
        assert(db.on, "the probe isn't on")
        local function Last() return db.lines[#db.lines] or "" end
        assert(Last():find("instance {The Deadmines, party, 1, Normal, 5, 0, false, 36", 1, true), "where: " .. Last())
        A_Admin.FireEvent("ENCOUNTER_START", 2741, "Rhahk'Zor", 1, 5)
        assert(Last():find("ENCOUNTER_START: 2741, Rhahk'Zor, 1, 5 (in our list: yes, Rhahk'Zor)", 1, true), Last())
        A_Admin.FireEvent("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1, { { unitToken = "boss1", creatureID = 644 } })
        assert(Last():find("ENCOUNTER_END: 2741, Rhahk'Zor, 1, 5, 1, {", 1, true) and Last():find("creatureID=644", 1, true), Last())
        A_Admin.FireEvent("BOSS_KILL", 9999, "Somebody Else")
        assert(Last():find("(in our list: no)", 1, true), Last())
        Drive.Chat("CHAT_MSG_COMBAT_XP_GAIN", "Rhahk'Zor dies, you gain 300 experience.")
        assert(Last():find("XP: Rhahk'Zor dies", 1, true), Last())
        local n = #db.lines
        Drive.Slash("/sm dungeonprobe")
        assert(not db.on, "it didn't turn off")
        A_Admin.FireEvent("BOSS_KILL", 2741, "Rhahk'Zor")
        assert(#db.lines == n, "it kept a line while off")
        print("probe lines:", n)
    end)
    GetInstanceInfo, IsInInstance = was.GetInstanceInfo, was.IsInInstance
    assert(ok, err)
end
