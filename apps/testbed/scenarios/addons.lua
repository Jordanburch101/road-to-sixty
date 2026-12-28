-- seconds: 45
-- unstopped
-- Smooth Map with other map addons, the real ones from the game's folder (each --addon: HandyNotes, HandyNotes_ForeverBooks,
-- QuestieDB, Questie, and RXPGuides if it is given): whether what they put on the map lies where it should. Each marker's
-- place on the screen is compared with where the place its owner gave for it (Questie's own spawns, a note's coordinate) is
-- on the land's own pictures, as those lie on the screen: neither goes by what Smooth Map says of either.
return function(Drive, World)
    assert(SlashCmdList.SMOOTHMAP and HandyNotes and QuestieLoader, "give Smooth Map, HandyNotes, QuestieDB and Questie with --addon")
    World.Stand(0, -9464, 62, 0.6)
    Testbed.Land.Questie(Drive)
    local Pins = QuestieLoader:ImportModule("HBDPins")
    local flat = WorldMapFrame:GetCanvas()
    HandyNotes:GetModule("HandyNotes", true)
    HandyNotes:UpdateWorldMap()

    -- A zone's coordinates on the screen, over the flat map.
    local function Flat(map, x, y)
        local c, at = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
        local _, on = C_Map.GetMapPosFromWorldPos(c, at, WorldMapFrame:GetMapID())
        if not on then return end
        local s = flat:GetEffectiveScale()
        return (flat:GetLeft() + on.x * flat:GetWidth()) * s, (flat:GetTop() - on.y * flat:GetHeight()) * s
    end

    local function Compare(what, painted)
        local land, unit
        if painted then land, unit = Testbed.Land.Now(SmoothMapCanvas) end
        local seen = {}
        local function One(kind, frame, map, x, y)
            local wx, wy
            if painted then wx, wy = land(map, x, y) else wx, wy = Flat(map, x, y) end
            local cx, cy = frame:GetCenter()
            if not (wx and cx) then return end
            local s = frame:GetEffectiveScale()
            local off = math.sqrt((cx * s - wx) ^ 2 + (cy * s - wy) ^ 2)
            local k = seen[kind] or { n = 0, most = 0 }
            seen[kind], k.n = k, k.n + 1
            -- (in the right place and under the land is no use: a frame goes with its parent)
            local under = painted and (frame:GetFrameLevel() < 110 or frame:GetParent() ~= flat and frame:GetParent():GetFrameLevel() < SmoothMapCanvas:GetFrameLevel())
            if under then Testbed.Say("failed", what, kind .. " lie under the land") end
            if off > k.most then k.most, k.where = off, ("%d %.1f %.1f"):format(map, x * 100, y * 100) end
        end
        for icon in Pins.EnumerateWorldMapIcons() do One("Questie", icon, icon.UiMapID, icon.x / 100, icon.y / 100) end
        for _, c in ipairs({ flat:GetChildren() }) do
            if c.coord and c:IsShown() then One("HandyNotes", c, c.uiMapID, math.floor(c.coord / 10000) / 10000, c.coord % 10000 / 10000) end
        end
        for kind, k in pairs(seen) do
            Testbed.Say("note", what, kind, k.n .. " markers", ("furthest off %.1f px (%s)"):format(k.most, k.where), unit and ("a yard is %.2f px"):format(unit) or "")
            -- (a place given for one zone and shown on another's map goes through that addon's own sums)
            if k.most > math.max(2, (unit or 0) * 6) then Testbed.Say("failed", what, kind .. " are in the wrong place") end
        end
        return seen
    end
    local function Go(map) Testbed.Land.Go(Drive, map) end
    Go(1429)
    assert(SmoothMapCanvas:IsVisible(), "the painted map is not up")
    Drive.Wait(1)
    assert(Compare("Elwynn", true).Questie, "Questie has no markers")
    -- Closer, about the pointer, and dragged aside.
    Drive.Move(SmoothMapCanvas, 0.4, 0.6)
    Drive.Wheel(4)
    Drive.Wait(1)
    Compare("Elwynn, close", true)
    Drive.Drag(150, 80, 0.2)
    Drive.Wait(1)
    Compare("Elwynn, dragged", true)
    -- A note where the player clicks with Alt: HandyNotes writes down the place on the map.
    for i = 1, 40 do
        local u, v, free = 0.1 + i % 8 * 0.1, 0.15 + math.floor(i / 8) * 0.15, true
        Drive.Move(SmoothMapCanvas, u, v)
        local mx, my = GetCursorPosition()
        for icon in Pins.EnumerateWorldMapIcons() do
            local x, y = icon:GetCenter()
            local e = icon:GetEffectiveScale()
            if x and math.abs(x * e - mx) + math.abs(y * e - my) < 50 then free = false break end
        end
        if free then break end
    end
    Drive.Wait(1)
    local Alt, Any = IsAltKeyDown, IsModifierKeyDown
    IsAltKeyDown, IsModifierKeyDown = function() return true end, function() return true end
    Drive.Click(nil, "RightButton")
    IsAltKeyDown, IsModifierKeyDown = Alt, Any
    local edit = HNEditFrame or HandyNotes:GetModule("HandyNotes").HNEditFrame
    assert(edit and edit.coord, "HandyNotes did not get the click")
    local land = Testbed.Land.Now(SmoothMapCanvas)
    local wx, wy = land(edit.mapID, edit.x, edit.y)
    local cx, cy = GetCursorPosition()
    Testbed.Say("note", "a note by Alt and right click", edit.mapID, edit.coord, ("%.1f px from the pointer"):format(math.sqrt((wx - cx) ^ 2 + (wy - cy) ^ 2)))
    assert(math.abs(wx - cx) + math.abs(wy - cy) < 4, "the note is not where the click was")
    edit:Hide()
    Go(1426)
    Compare("Dun Morogh", true)
    Go(1432)
    Compare("Loch Modan", true)
    Go(1415)
    Compare("Eastern Kingdoms", true)
    Go(1411)
    Compare("Durotar", true)
    -- Off: all back on the flat map.
    Go(1429)
    Drive.Slash("/sm off")
    Drive.Wait(0.5)
    assert(not SmoothMapCanvas:IsVisible(), "still on")
    Compare("the game's own map", false)
    Drive.Slash("/sm on")
    Drive.Wait(1)
    Compare("on again", true)
end
