-- seconds: 40
-- unstopped
-- A boss's page from Smooth Map (#378; with --addon for it, Smooth Map Assets and the game's own ForeverDungeonJournal): the
-- Deadmines' door says a Shift-click opens it in Dungeon Journal, and does, on its first boss; a boss by name opens on its own page,
-- found by its name in Dungeon Journal's list, whose order isn't ours.
return function(Drive, World)
    World.Stand(0, -11000, 1550, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local fdj = assert(ForeverDungeonJournal_NS, "Dungeon Journal isn't loaded")
    local journal = assert(ForeverDungeonJournalFrame, "Dungeon Journal has no window")
    assert(not journal:IsShown(), "its window is open already")
    local map, doors = frame.map, frame.doors
    local door
    for _, d in ipairs(doors.doors) do if d.map == 36 then door = d end end
    map:Look(door.x, door.y, 1)
    Drive.Wait(1)
    local button
    for i = 1, doors.buttons.n do
        local b = doors.buttons[i]
        if b:IsShown() and #b.here == 1 and b.here[1] == door then button = b end
    end
    assert(button, "its icon isn't alone close by")
    button:GetScript("OnEnter")(button)
    local said = false
    for i = 1, GameTooltip:NumLines() do
        if (_G["GameTooltipTextLeft" .. i]:GetText() or "") == "Shift-click to open it in Dungeon Journal" then said = true end
    end
    assert(said, "the tooltip doesn't say so")
    local shift = IsShiftKeyDown
    IsShiftKeyDown = function() return true end
    button:GetScript("OnClick")(button, "LeftButton")
    Drive.Wait(0.3)             -- (unstopped, the test bed runs a click a frame late)
    IsShiftKeyDown = shift
    assert(journal:IsShown(), "Dungeon Journal didn't open")
    local dungeon, boss = fdj.GetSelectedDungeon()
    assert(dungeon == "The Deadmines" and boss == 1, ("on %s, %s"):format(tostring(dungeon), tostring(boss)))
    assert(frame.bosspage:Open(36, "Sneed", { "Deadmines" }) == "Dungeon Journal", "Sneed didn't open")
    dungeon, boss = fdj.GetSelectedDungeon()
    assert(dungeon == "The Deadmines" and fdj.DB[dungeon].bosses[boss].name == "Sneed", ("on %s, %s"):format(tostring(dungeon), tostring(boss)))
    assert(frame.bosspage:Open(36, "Edwin VanCleef", { "Deadmines" }) == "Dungeon Journal", "VanCleef didn't open")
    dungeon, boss = fdj.GetSelectedDungeon()
    assert(fdj.DB[dungeon].bosses[boss].name == "Edwin VanCleef", "not on VanCleef")
    assert(map:Zoom() < 1.1, "the click went closer too")
    Drive.Wait(1)
end
