-- seconds: 50
-- unstopped
-- A dungeon's own map on Smooth Map (#378; with --addon for it and for a copy of Smooth Map Assets that has the Deadmines'
-- picture, which no release has yet): its door opens it, with its bosses numbered; inside the dungeon, pretended here (the
-- instance is this scenario's, not a rule of the client's), it opens with the map, and those killed are ticked; Back closes it.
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
    Drive.Slash("/sm")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local view = frame.dungeon
    assert(view:Has(36), "the assets have no picture of the Deadmines")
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
    local text = {}
    for i = 1, GameTooltip:NumLines() do text[i] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
    assert(table.concat(text, "\n"):find("Click to see inside", 1, true), table.concat(text, "\n"))
    button:GetScript("OnClick")(button, "LeftButton")
    Drive.Wait(1)
    local dungeon = assert(SmoothMapDungeon, "no dungeon map")
    assert(dungeon:IsShown() and view:Shown() == 36, "the door didn't open it")
    local port = WorldMapFrame.ScrollContainer
    assert(math.abs(dungeon:GetWidth() * dungeon:GetEffectiveScale() - port:GetWidth() * port:GetEffectiveScale()) < 2, "not over the map")
    -- Its bosses: eight icons, each on the picture.
    local pins = {}
    for _, child in ipairs({ dungeon:GetChildren() }) do
        for _, c in ipairs({ child:GetChildren() }) do
            if c.eid and c:IsShown() then pins[#pins + 1] = c end
        end
    end
    assert(#pins == 8, #pins .. " bosses shown")
    local l, r, t, b = dungeon:GetLeft(), dungeon:GetRight(), dungeon:GetTop(), dungeon:GetBottom()
    for _, p in ipairs(pins) do
        local x, y = p:GetCenter()
        assert(x > l and x < r and y > b and y < t, p.name .. " is off the map")
    end
    -- The wheel goes closer; Back closes it.
    local before = pins[1]:GetLeft()
    dungeon:GetScript("OnMouseWheel")(dungeon, 1)
    Drive.Wait(0.3)
    assert(math.abs(pins[1]:GetLeft() - before) > 1, "the wheel didn't zoom")
    view:Close()
    assert(not dungeon:IsShown(), "it didn't close")

    -- Inside: three down, and it opens with the map, ticked.
    WorldMapFrame:Hide()
    Drive.Wait(0.5)
    Inside(true)
    for _, e in ipairs({ 2741, 2742, 2743 }) do A_Admin.FireEvent("BOSS_KILL", e, "") end
    Drive.Slash("/sm")
    Drive.Wait(1.5)
    assert(dungeon:IsShown() and view:Shown() == 36, "it didn't open inside")
    local ticked = 0
    for _, p in ipairs(pins) do if p.dead and p.cross:IsShown() then ticked = ticked + 1 end end
    assert(ticked == 3, ticked .. " ticked")
    pins[4]:GetScript("OnEnter")(pins[4])
    assert(GameTooltipTextLeft1:GetText() == "4. Gilnid" and GameTooltipTextLeft2:GetText() == "Killed in this run", tostring(GameTooltipTextLeft1:GetText()))
    -- Out again, the one opened inside closes; the picture is taken inside, with Gilnid's tooltip.
    Inside(false)
    assert(not dungeon:IsShown(), "it stayed open outside")
    Inside(true)
    WorldMapFrame:Hide()
    Drive.Wait(0.3)
    Drive.Slash("/sm")
    Drive.Wait(1.5)
    assert(dungeon:IsShown(), "it didn't open inside again")
    -- A right-click marks one by hand, and again takes it back.
    local van
    for _, p in ipairs(pins) do if p.eid == 2747 then van = p end end
    van:GetScript("OnClick")(van, "RightButton")
    Drive.Wait(0.3)             -- (unstopped, the test bed runs a click a frame late)
    assert(van.dead and van.cross:IsShown(), "a right-click didn't mark VanCleef")
    van:GetScript("OnClick")(van, "RightButton")
    Drive.Wait(0.3)
    assert(not van.dead and not van.cross:IsShown(), "a second right-click didn't take it back")
    local named
    for _, r in ipairs({ dungeon:GetRegions() }) do if r.GetText and r:GetText() == "The Deadmines" or r.GetText and r:GetText() == "Deadmines" then named = true end end
    assert(named, "not named the Deadmines")
    pins[4]:GetScript("OnEnter")(pins[4])
end
