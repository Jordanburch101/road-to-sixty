-- seconds: 40
-- unstopped
-- A dungeon's progress on Smooth Map (#378; with --addon for it and for Smooth Map Assets): inside the Deadmines, pretended here (the
-- instance is this scenario's, not a rule of the client's), the bosses that die are kept, told two or three ways but counted once;
-- outside again the door's tooltip has them grey and ticked, and a reset forgets them: the next time in is a new copy.
return function(Drive, World)
    local was = { GetInstanceInfo = GetInstanceInfo, IsInInstance = IsInInstance }
    local function Inside(yes)
        if yes then
            GetInstanceInfo = function() return "The Deadmines", "party", 1, "Normal", 5, 0, false, 36, 5, nil end
            IsInInstance = function() return true, "party" end
        else
            GetInstanceInfo, IsInInstance = was.GetInstanceInfo, was.IsInInstance
        end
        A_Admin.FireEvent("ZONE_CHANGED_NEW_AREA")
    end
    World.Stand(0, -11000, 1550, 0.6)
    Inside(true)
    local me = UnitGUID("player")
    local run = SmoothMapDB.runs and SmoothMapDB.runs[me]
    assert(run and run.map == 36 and not run.left, "no run kept inside")
    A_Admin.FireEvent("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 0, {})
    assert(not run.killed[2741], "a wipe counted as a kill")
    A_Admin.FireEvent("ENCOUNTER_END", 2741, "Rhahk'Zor", 1, 5, 1, {})
    A_Admin.FireEvent("BOSS_KILL", 2741, "Rhahk'Zor")
    Drive.Chat("CHAT_MSG_COMBAT_XP_GAIN", "Sneed dies, you gain 120 experience. (+60 exp Rested bonus)")
    Drive.Chat("CHAT_MSG_COMBAT_XP_GAIN", "Defias Overseer dies, you gain 80 experience.")
    local down = 0
    for _ in pairs(run.killed) do down = down + 1 end
    assert(down == 2 and run.killed[2741] and run.killed[2742], "kept " .. down)
    -- Loot (pretended, as the instance is): Cookie's corpse tells he is down and which copy this is; a pickpocket's doesn't count;
    -- loot from another copy starts a new run.
    local loot = { GetNumLootItems = GetNumLootItems, GetLootSourceInfo = GetLootSourceInfo, IsStealthed = IsStealthed }
    local from = "Creature-0-5250-36-1234-645-0000ABCDEF"
    GetNumLootItems = function() return 1 end
    GetLootSourceInfo = function() return from, 1 end
    IsStealthed = function() return true end
    A_Admin.FireEvent("LOOT_OPENED", false)
    assert(not run.killed[2746], "a pickpocket's loot counted")
    IsStealthed = function() return false end
    A_Admin.FireEvent("LOOT_OPENED", false)
    assert(run.killed[2746] and run.copy == "1234", "Cookie's loot didn't count")
    from = "Creature-0-5250-36-9999-1763-0000ABCDEF"
    A_Admin.FireEvent("LOOT_OPENED", false)
    local fresh = SmoothMapDB.runs[me]
    assert(fresh ~= run and fresh.copy == "9999" and fresh.killed[2743], "another copy's loot kept the run")
    SmoothMapDB.runs[me] = run          -- (back to the run the rest goes on with)
    GetNumLootItems, GetLootSourceInfo, IsStealthed = loot.GetNumLootItems, loot.GetLootSourceInfo, loot.IsStealthed
    run.killed[2746] = nil

    Inside(false)
    assert(SmoothMapDB.runs[me] == run and run.left, "not left")
    Drive.Slash("/sm")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, doors = frame.map, frame.doors
    local door
    for _, d in ipairs(doors.doors) do if d.map == 36 then door = d end end
    assert(door, "no door for the Deadmines")
    map:Look(door.x, door.y, 1)
    Drive.Wait(1)
    local button
    for i = 1, doors.buttons.n do
        local b = doors.buttons[i]
        if b:IsShown() and #b.here == 1 and b.here[1] == door then button = b end
    end
    assert(button, "its icon isn't alone close by")
    button:GetScript("OnEnter")(button)
    local lines = {}
    for i = 1, GameTooltip:NumLines() do lines[i] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
    local text = table.concat(lines, "\n")
    assert(text:find("Bosses (2 of 8 down)", 1, true), text)
    assert(text:find("|a Rhahk'Zor", 1, true) and text:find("|a Sneed", 1, true), text)
    assert(text:find("3. Miner Johnson", 1, true) and text:find("8. Edwin VanCleef", 1, true), text)
    button:GetScript("OnLeave")(button)

    Drive.Chat("CHAT_MSG_SYSTEM", "The Deadmines has been reset.")
    assert(SmoothMapDB.runs[me] == nil, "a reset kept the run")
    button:GetScript("OnEnter")(button)
    assert(_G["GameTooltipTextLeft4"]:GetText() == "Bosses", "still counted after a reset: " .. tostring(_G["GameTooltipTextLeft4"]:GetText()))
    button:GetScript("OnLeave")(button)

    -- In again, a new copy: three down, and the picture shows them.
    Inside(true)
    assert(SmoothMapDB.runs[me] and SmoothMapDB.runs[me] ~= run, "no new run after the reset")
    for _, e in ipairs({ 2741, 2742, 2743 }) do A_Admin.FireEvent("BOSS_KILL", e, "") end
    Inside(false)
    button:GetScript("OnEnter")(button)
    assert(_G["GameTooltipTextLeft4"]:GetText() == "Bosses (3 of 8 down)", tostring(_G["GameTooltipTextLeft4"]:GetText()))
end
