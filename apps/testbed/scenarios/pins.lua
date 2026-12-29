-- seconds: 60
-- unstopped
-- Smooth Map with the game's own markers (--addon for it and its assets): each kind of pin lies on the land where it was put; a map
-- pin comes where the click was, with Ctrl, after the pin button, and on top of another pin; and the tooltip of a quest area
-- is that of the land under the pointer, not of the flat map underneath.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    -- The simulator has no waypoint of its own.
    local way
    C_Map.CanSetUserWaypointOnMap = function(map) return map ~= 947 and map ~= 1414 and map ~= 1415 end
    C_Map.SetUserWaypoint = function(point) way = point A_Admin.FireEvent("USER_WAYPOINT_UPDATED") return true end
    C_Map.GetUserWaypoint = function() return way end
    C_Map.ClearUserWaypoint = function() way = nil A_Admin.FireEvent("USER_WAYPOINT_UPDATED") end
    C_Map.GetUserWaypointPositionForMap = function(map)
        if not way then return end
        if way.uiMapID == map then return CreateVector2D(way.position.x, way.position.y) end
        local c, at = C_Map.GetWorldPosFromMapPos(way.uiMapID, way.position)
        local _, on = C_Map.GetMapPosFromWorldPos(c, at, map)
        return on and on.x >= 0 and on.x <= 1 and on.y >= 0 and on.y <= 1 and on or nil
    end
    C_SuperTrack.SetSuperTrackedUserWaypoint = function() end
    C_SuperTrack.IsSuperTrackingUserWaypoint = function() return false end
    local Ctrl, Any, held = IsControlKeyDown, IsModifierKeyDown, false
    IsControlKeyDown = function() return held end
    IsModifierKeyDown = function() return held end

    Testbed.Land.Go(Drive, 1429)
    Drive.Wait(1)
    SmoothMapCanvas.IsMouseOver = function() return true end
    local function Off(map, x, y, px, py)
        local wx, wy = Testbed.Land.Now(SmoothMapCanvas)(map, x, y)
        return math.sqrt((wx - px) ^ 2 + (wy - py) ^ 2)
    end
    local function Middle(frame)
        local x, y = frame:GetCenter()
        local s = frame:GetEffectiveScale()
        return x * s, y * s
    end

    -- Every kind of pin that can be had without what the game gives it.
    local KINDS = { "AreaPOIPinTemplate", "AreaPOIEventPinTemplate", "BannerPinTemplate", "BattlefieldFlagPinTemplate", "BonusObjectivePinTemplate", "BonusObjectiveSuperTrackPinTemplate",
        "ContentTrackingPinTemplate", "CorpsePinTemplate", "DeathReleasePinTemplate", "DelveEntrancePinTemplate", "DungeonEntrancePinTemplate", "EncounterJournalPinTemplate", "FlightPointPinTemplate", "GossipPinTemplate",
        "MapLinkPinTemplate", "PetTamerPinTemplate", "QuestPinTemplate", "QuestOfferPinTemplate", "QuestHubPinTemplate", "SelectableGraveyardPinTemplate", "SuperTrackWaypointPinTemplate", "VehiclePinTemplate",
        "VignettePinTemplate", "WaypointLocationPinTemplate", "WorldMap_WorldQuestPinTemplate", "ThreatObjectivePinTemplate", "DragonridingRacePinTemplate", "ScenarioPinTemplate", "InvasionPinTemplate" }
    for _, map in ipairs({ 1429, 1415, 2521 }) do
        Testbed.Land.Go(Drive, map)
        local had, most, worst = 0, 0, "none"
        for i, kind in ipairs(KINDS) do
            local ok, pin = pcall(WorldMapFrame.AcquirePin, WorldMapFrame, kind)
            if not ok then
                -- (it was made, and stopped at what the game would have given it)
                for made in WorldMapFrame:EnumeratePinsByTemplate(kind) do pin, ok = made, true end
            end
            if ok and type(pin) == "table" then
                local x, y = 0.35 + i % 6 * 0.05, 0.35 + math.floor(i / 6) * 0.05
                if pcall(pin.SetPosition, pin, x, y) then
                    local px, py = Middle(pin)
                    local d = Off(map, x, y, px, py)
                    had = had + 1
                    if d > most then most, worst = d, kind end
                end
                pcall(WorldMapFrame.RemoveAllPinsByTemplate, WorldMapFrame, kind)
            end
        end
        Testbed.Say("note", "map", map, had, "kinds of the game's pins,", ("furthest off %.1f px"):format(most), worst)
        if most > 2 or had < 8 then Testbed.Say("failed", "map", map, worst, "in the wrong place, or too few") end
    end

    -- Map pins, by each way there is.
    local toggle = WorldMapFrame.WorldMapTrackingPinButton
    local function Put(what, u, v, by)
        way = nil
        A_Admin.FireEvent("USER_WAYPOINT_UPDATED")
        Drive.Move(SmoothMapCanvas, u, v)
        Drive.Wait(0.2)
        local mx, my = GetCursorPosition()
        by()
        Drive.Wait(0.2)
        held = false
        if not way then return Testbed.Say("failed", what, "no pin was put") end
        local d = Off(way.uiMapID, way.position.x, way.position.y, mx, my)
        local shown = -1
        for pin in WorldMapFrame:EnumeratePinsByTemplate("WaypointLocationPinTemplate") do
            local px, py = Middle(pin)
            shown = math.sqrt((px - mx) ^ 2 + (py - my) ^ 2)
        end
        Testbed.Say("note", what, ("on %d at %.1f %.1f, %.1f px from the click, shown %.1f px from it"):format(way.uiMapID, way.position.x * 100, way.position.y * 100, d, shown))
        if d > 3 or shown < 0 or shown > 3 then Testbed.Say("failed", what, "is not where the click was") end
        if toggle and toggle.isActive then Testbed.Say("failed", what, "the button is still pressed") end
    end
    local function WithCtrl() held = true Drive.Click(nil, "LeftButton") end
    local function OnAPin()
        -- (what the game's own handler does for a click on another pin)
        held = true
        WorldMapFrame:ProcessGlobalPinMouseActionHandlers(MapCanvasMixin.MouseAction.Click, "LeftButton")
    end
    for _, map in ipairs({ 1429, 2521, 1415 }) do
        Testbed.Land.Go(Drive, map)
        local u, v = 0.42, 0.55
        if map == 1415 then
            -- (in the middle of Elwynn, on the continent's map)
            local px, py = Testbed.Land.Now(SmoothMapCanvas)(1429, 0.5, 0.6)
            local s = SmoothMapCanvas:GetEffectiveScale()
            u, v = (px / s - SmoothMapCanvas:GetLeft()) / SmoothMapCanvas:GetWidth(), (SmoothMapCanvas:GetTop() - py / s) / SmoothMapCanvas:GetHeight()
        end
        Put("map " .. map .. ", Ctrl and a click:", u, v, WithCtrl)
        if map == 1415 then break end
        Drive.Wheel(3)
        Drive.Wait(1)
        Put("map " .. map .. ", closer:", 0.58, 0.45, WithCtrl)
        Put("map " .. map .. ", on another pin:", 0.52, 0.5, OnAPin)
        if toggle then
            Put("map " .. map .. ", after the button:", 0.45, 0.5, function() toggle:OnClick() Drive.Click(nil, "LeftButton") end)
        end
    end

    -- Another addon's click handler, one that goes by what it is told and by what it asks the map itself.
    Testbed.Land.Go(Drive, 1429)
    Drive.Move(SmoothMapCanvas, 0.5, 0.5)
    Drive.Wheel(3)
    Drive.Wait(1)
    -- (In the game a scrolled map lies elsewhere, as Blizzard's own NormalizeUIPosition goes by; the simulator leaves it where it is.)
    local under, scroll = WorldMapFrame:GetCanvas(), WorldMapFrame.ScrollContainer
    local Left, Top = under.GetLeft, under.GetTop
    under.GetLeft = function(self) return Left(self) - scroll:GetHorizontalScroll() end
    under.GetTop = function(self) return Top(self) + scroll:GetVerticalScroll() end
    local told
    WorldMapFrame:AddCanvasClickHandler(function(map, button, x, y)
        local ax, ay = map:GetNormalizedCursorPosition()
        told = { x, y, ax, ay }
        return true
    end, 1000)
    for _, at in ipairs({ { 0.4, 0.45 }, { 0.62, 0.58 } }) do
        told = nil
        Drive.Move(SmoothMapCanvas, at[1], at[2])
        local mx, my = GetCursorPosition()
        held = true
        Drive.Click(nil, "RightButton")
        held = false
        local api, ax, ay = SmoothMapAPI and SmoothMapAPI.PlaceAtPointer(1429)
        if SmoothMapAPI then api, ax, ay = SmoothMapAPI.PlaceAtPointer(1429) end
        if told then
            local a, b, c = Off(1429, told[1], told[2], mx, my), Off(1429, told[3], told[4], mx, my), api and Off(api, ax, ay, mx, my) or -1
            Testbed.Say("note", ("another addon's click: told %.1f px off, asks %.1f px off, by the API %.1f"):format(a, b, c))
            if a > 3 or b > 3 or c < 0 or c > 3 then Testbed.Say("failed", "another addon's click is in the wrong place") end
        else
            Testbed.Say("failed", "another addon's click never came")
        end
        local s, t = WorldMapFrame.ScrollContainer:GetHorizontalScroll(), WorldMapFrame.ScrollContainer:GetVerticalScroll()
        if math.abs(s) + math.abs(t) > 0.01 then Testbed.Say("failed", "the flat map wasn't put back", s, t) end
    end

    under.GetLeft, under.GetTop = nil, nil

    -- A quest's area, as the frame that draws them would say: a round one about 40, 60 of Elwynn.
    Testbed.Land.Go(Drive, 1429)
    local blob
    for pin in WorldMapFrame:EnumeratePinsByTemplate("QuestBlobPinTemplate") do blob = pin end
    if not (blob and SmoothMapCanvas.IsMouseMotionFocus) then return Testbed.Say("note", "no frame for quest areas here") end
    blob.UpdateMouseOverTooltip = function(_, x, y) if (x - 0.4) ^ 2 + (y - 0.6) ^ 2 < 0.05 ^ 2 then return 60, 0 end end
    C_QuestLog.GetLogIndexForQuestID = function(id) return id == 60 and 1 or nil end
    C_QuestLog.GetTitleForQuestID = function() return "An area" end
    GetNumQuestLeaderBoards = function() return 0 end
    SmoothMapCanvas.IsMouseMotionFocus = function() return true end
    local function Tip() return GameTooltip:IsShown() and (GameTooltip:GetOwner() == SmoothMapCanvas or GameTooltip:GetOwner() == blob) end
    local function Point(px, py)
        local s = SmoothMapCanvas:GetEffectiveScale()
        Drive.Move(SmoothMapCanvas, (px / s - SmoothMapCanvas:GetLeft()) / SmoothMapCanvas:GetWidth(), (SmoothMapCanvas:GetTop() - py / s) / SmoothMapCanvas:GetHeight())
        Drive.Wait(0.4)
    end
    Point(Testbed.Land.Now(SmoothMapCanvas)(1429, 0.4, 0.6))
    if not Tip() then Testbed.Say("failed", "a quest's area says nothing under the pointer") end
    Point(Testbed.Land.Now(SmoothMapCanvas)(1429, 0.6, 0.4))
    if Tip() then Testbed.Say("failed", "a quest's area tells of itself elsewhere") end
    local flat = WorldMapFrame:GetCanvas()
    local s = flat:GetEffectiveScale()
    Point((flat:GetLeft() + 0.4 * flat:GetWidth()) * s, (flat:GetTop() - 0.6 * flat:GetHeight()) * s)
    if Tip() then Testbed.Say("failed", "a quest's area tells of itself where the flat map has it") end
    Drive.Slash("/sm report")
end
