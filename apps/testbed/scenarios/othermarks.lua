-- seconds: 45
-- unstopped
-- Smooth Map with EllesmereUI's map markers (each --addon: Smooth Map, its assets, EllesmereUI and EllesmereUIForeverEssentials, the
-- real ones), and with a stand-in for RareScanner's: both keep their icons in a layer of their own over the map. EllesmereUI ties each
-- to the map itself, not to the layer it is in; the stand-in's layer is under the painted map, where nothing would be seen of it.
-- And with one for Shortest Path Forever's, whose way is drawn in a frame as large as the map, hung by its middle, two layers deep.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local flat = WorldMapFrame:GetCanvas()
    local low = CreateFrame("Frame", nil, flat)
    low:SetAllPoints()
    low:SetFrameLevel(flat:GetFrameLevel() + 10)
    local rares = {}
    for i, at in ipairs({ { 0.31, 0.65 }, { 0.62, 0.48 }, { 0.8, 0.8 } }) do
        local icon = CreateFrame("Button", nil, low)
        icon:SetSize(16, 16)
        icon:SetFrameLevel(flat:GetFrameLevel() + 11)
        icon.tex = icon:CreateTexture(nil, "ARTWORK")
        icon.tex:SetAllPoints()
        icon.tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        icon.x, icon.y, rares[i] = at[1], at[2], icon
    end
    local host = CreateFrame("Frame", nil, flat)
    host:SetAllPoints(flat)
    host:SetFrameLevel(2100)
    local inner = CreateFrame("Frame", nil, host)
    inner:SetAllPoints(host)
    local way = CreateFrame("Frame", nil, inner)
    local line = way:CreateLine(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 1)
    line:SetThickness(3)
    local ENDS = { { 0.3, 0.4 }, { 0.7, 0.6 } }
    local function Rares()
        local w, h = flat:GetSize()
        way:SetSize(w, h)
        way:ClearAllPoints()
        way:SetPoint("CENTER", flat, "TOPLEFT", w / 2, -h / 2)
        line:SetStartPoint("TOPLEFT", way, ENDS[1][1] * w, -ENDS[1][2] * h)
        line:SetEndPoint("TOPLEFT", way, ENDS[2][1] * w, -ENDS[2][2] * h)
        for i, icon in ipairs(rares) do
            icon:ClearAllPoints()
            icon:SetPoint("CENTER", i == 3 and flat or low, "TOPLEFT", icon.x * flat:GetWidth(), -icon.y * flat:GetHeight())
        end
    end
    local E = EllesmereUI and EllesmereUI._MapTravel
    if E then
        E.Cfg().enabled = true
        E.Apply()
    end

    local function Look(what, map)
        local land, unit = Testbed.Land.Now(SmoothMapCanvas)
        local seen = {}
        local function One(kind, frame, x, y)
            local wx, wy = land(map, x, y)
            local cx, cy = frame:GetCenter()
            local s = frame:GetEffectiveScale()
            local k = seen[kind] or { n = 0, most = 0, under = 0, least = 1e9, large = 0 }
            seen[kind], k.n = k, k.n + 1
            k.most = math.max(k.most, math.sqrt((cx * s - wx) ^ 2 + (cy * s - wy) ^ 2))
            k.least, k.large = math.min(k.least, frame:GetWidth() * s), math.max(k.large, frame:GetWidth() * s)
            if frame:GetFrameLevel() <= SmoothMapCanvas:GetFrameLevel() + 20 then k.under = k.under + 1 end
        end
        for _, icon in ipairs(rares) do One("a rare", icon, icon.x, icon.y) end
        for i, get in ipairs({ "GetStartPoint", "GetEndPoint" }) do
            local point, to, x, y = line[get](line)
            local left, top = to:GetLeft(), to:GetTop()
            if point == "CENTER" then left, top = to:GetCenter() end
            local wx, wy = land(map, ENDS[i][1], ENDS[i][2])
            local s, t = to:GetEffectiveScale(), line:GetEffectiveScale()
            local d = math.sqrt((left * s + x * t - wx) ^ 2 + (top * s + y * t - wy) ^ 2)
            Testbed.Say("note", what, "a way's end", i, ("%.1f px off"):format(d))
            if d > 2 then Testbed.Say("failed", what, "a way's end is in the wrong place") end
        end
        for _, layer in ipairs({ flat:GetChildren() }) do
            for _, pin in ipairs(layer ~= SmoothMapCanvas and layer ~= low and { layer:GetChildren() } or {}) do
                if pin:IsVisible() and pin.linkMap and pin.tex and pin.x and pin.x > 0 and pin.x < 1 then One("EllesmereUI's", pin, pin.x, pin.y) end
            end
        end
        for kind, k in pairs(seen) do
            Testbed.Say("note", what, kind, k.n, ("furthest off %.1f px, %d under the land, %.0f to %.0f px wide (a yard is %.2f)"):format(k.most, k.under, k.least, k.large, unit))
            if k.most > math.max(2, unit * 6) or k.under > 0 then Testbed.Say("failed", what, kind, k.under > 0 and "under the land" or "in the wrong place") end
        end
        if E and not seen["EllesmereUI's"] then Testbed.Say("failed", what, "EllesmereUI has no markers") end
    end
    for _, map in ipairs({ 1436, 1415 }) do
        Testbed.Land.Go(Drive, map)
        Rares()
        Drive.Wait(1)
        Look("map " .. map, map)
        Drive.Move(SmoothMapCanvas, 0.5, 0.5)
        Drive.Wheel(2)
        Drive.Wait(1)
        if WorldMapFrame:GetMapID() == map then Look("map " .. map .. ", closer", map) end
    end
    Drive.Slash("/sm off")
    Drive.Wait(0.5)
    for i, icon in ipairs(rares) do
        local x, y = icon:GetCenter()
        local s, t = icon:GetEffectiveScale(), flat:GetEffectiveScale()
        local d = math.abs(x * s - (flat:GetLeft() + icon.x * flat:GetWidth()) * t) + math.abs(y * s - (flat:GetTop() - icon.y * flat:GetHeight()) * t)
        if d > 2 or icon:GetFrameLevel() ~= flat:GetFrameLevel() + 11 then Testbed.Say("failed", "not back on the flat map", i, d, icon:GetFrameLevel()) end
    end
end
