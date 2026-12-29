-- seconds: 60
-- unstopped
-- Smooth Map and OpenMap together (--addon for Smooth Map, its assets and the game's own OpenMap): only one of the two maps shows,
-- the button on each leads to the other at the same place and about as close, also after the map was closed; OpenMap's
-- buttons and coordinates go and come back with it, its settings stay as they were, and the window doesn't move. The picture is
-- of the painted map after it all.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local wm = OpenMap:GetModule("worldmap")
    wm.db.presetAsked, wm.db.shareAsked = true, true
    if OPENMAP_ROW then wm.db.tabRail = false end           -- (its buttons in a row at the lower left)
    Drive.Wait(4)
    local buttons, coords = wm.db.mapButtons, wm.db.coords
    Testbed.Land.Go(Drive, 1429)
    Drive.Wait(1.5)
    local ours, api = SmoothMapCanvas, OpenMapAPI
    local left, top, wide, high
    local function Pills()
        for _, f in ipairs({ WorldMapFrame.ScrollContainer:GetChildren() }) do if type(f.player) == "table" and type(f.cursor) == "table" and f:IsVisible() then return true end end
        return false
    end
    -- (the buttons over the map's right side or lower left)
    local function Tiles()
        local n = 0
        for _, f in ipairs({ WorldMapFrame:GetChildren() }) do
            if f:IsVisible() and f:GetFrameLevel() > 9200 and f:GetFrameStrata() == WorldMapFrame:GetFrameStrata() and f ~= ours.open.back then n = n + 1 end
        end
        return n
    end
    -- The land in the middle, and how many yards the map is wide.
    local function View(painted)
        if painted then
            local zone, at, zoom = ours.map:Middle()
            local c, p = C_Map.GetWorldPosFromMapPos(zone, at)
            return p.x, p.y, ours:GetWidth() / zoom * 1600 / 3 / 512
        end
        local u, v, zoom = api.GetView()
        local zone = api.MapAt(u, v)
        local _, p = C_Map.GetWorldPosFromMapPos(zone, CreateVector2D(api.MapFromWorld(zone, u, v)))
        local _, a = C_Map.GetWorldPosFromMapPos(1429, CreateVector2D(0, 0.5))
        local _, b = C_Map.GetWorldPosFromMapPos(1429, CreateVector2D(1, 0.5))
        local yards = math.abs(a.y - b.y) / math.abs(api.WorldFromMap(1429, 1, 0.5) - api.WorldFromMap(1429, 0, 0.5))
        return p.x, p.y, wm.ViewHalfExtents(zoom) * 2 * yards
    end
    local x, y, across
    local function Is(what, painted, same)
        local up, theirs = ours:IsVisible(), api.IsStitched()
        local nx, ny, nw = View(painted)
        local moved = x and math.sqrt((nx - x) ^ 2 + (ny - y) ^ 2) or 0
        local l, t, w, h = WorldMapFrame:GetLeft(), WorldMapFrame:GetTop(), WorldMapFrame:GetSize()
        Testbed.Say("note", what, "| painted", tostring(up), "OpenMap", tostring(theirs), "its buttons", Tiles(), "its coordinates", tostring(Pills()), ("| %.0f yards across, moved %.0f"):format(nw, moved),
            ("| window %.0f %.0f %.0f %.0f"):format(l, t, w, h))
        if up ~= painted or theirs == painted then Testbed.Say("failed", what, "the wrong map, or both") end
        if painted and (Tiles() > 0 or Pills()) or not painted and Tiles() == 0 and buttons then Testbed.Say("failed", what, "OpenMap's buttons") end
        if same and (moved > across * 0.02 or math.abs(nw / across - 1) > 0.05) then Testbed.Say("failed", what, "another place") end
        if left and math.abs(l - left) + math.abs(t - top) + math.abs(w - wide) + math.abs(h - high) > 1 then Testbed.Say("failed", what, "the window moved") end
        if wm.db.mapButtons ~= buttons or wm.db.coords ~= coords then Testbed.Say("failed", what, "OpenMap's settings") end
        left, top, wide, high, x, y, across = l, t, w, h, nx, ny, nw
    end
    Is("opened", true)
    ours.map:Look(ours.map:Look() + 500, select(2, ours.map:Look()) + 150, 0.55)
    Drive.Wait(1.5)
    Is("looked elsewhere", true)
    ours.bar.other:Click()
    Drive.Wait(1.5)
    Is("OpenMap by the bar's button", false, true)
    ours.open.back:Click()
    Drive.Wait(1.5)
    Is("back by the button on OpenMap's", true, true)
    ours.bar.other:Click()
    Drive.Wait(1)
    HideUIPanel(WorldMapFrame)
    Drive.Wait(0.5)
    ShowUIPanel(WorldMapFrame)
    Drive.Wait(1.5)
    Is("OpenMap, closed and opened", false)
    HideUIPanel(WorldMapFrame)
    Drive.Slash("/sm on")
    Drive.Wait(0.5)
    ShowUIPanel(WorldMapFrame)
    Drive.Wait(1.5)
    Is("chosen while closed", true)
    -- (the bar's cog keeps clear of the button for the quest log, which in a maximised window is OpenMap's own)
    local function Clear(what)
        local cog, seen = ours.bar.cog, 0
        for _, f in ipairs({ WorldMapFrame:GetChildren() }) do
            if f.OpenButton and f.CloseButton and f:IsVisible() then
                seen = seen + 1
                local over = cog:GetRight() * cog:GetEffectiveScale() - f:GetLeft() * f:GetEffectiveScale()
                if over > 0 then Testbed.Say("failed", what, ("the cog lies %.0f under the quest log's button"):format(over)) end
            end
        end
        Testbed.Say("note", what, "buttons for the quest log", seen)
    end
    Clear("in a window")
    WorldMapFrame:HandleUserActionMaximizeSelf()
    Drive.Wait(1.5)
    Clear("maximised")
    WorldMapFrame:HandleUserActionMinimizeSelf()
    Drive.Wait(1.5)
    left = nil
    -- (not in a fight)
    local fights = InCombatLockdown
    InCombatLockdown = function() return true end
    ours.bar.other:Click()
    Drive.Wait(0.5)
    InCombatLockdown = fights
    Is("asked for in a fight", true, true)
    ours.bar.other:Click()
    Drive.Wait(1)
    Is("and after it", false, true)
end
