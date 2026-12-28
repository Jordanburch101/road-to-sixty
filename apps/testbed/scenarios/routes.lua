-- seconds: 28
-- unstopped
-- Smooth Map with Questie (--addon for it, QuestieDB, Smooth Map and its assets): lines that other addons draw on the map,
-- a walking route by Questie's own code and a guide's arrow as RXPGuides makes one, lie where they should. See addons.lua.
return function(Drive, World)
    assert(SlashCmdList.SMOOTHMAP and QuestieLoader, "give Smooth Map, QuestieDB and Questie with --addon")
    World.Stand(0, -9464, 62, 0.6)
    Testbed.Land.Questie(Drive)
    Testbed.Land.Go(Drive, 1429)
    local flat = WorldMapFrame:GetCanvas()
    -- A walking route of Questie's, and a guide's line as RXPGuides draws them: both ends where they should be.
    local w, h = flat:GetSize()
    local route = QuestieLoader:ImportModule("WaypointRenderer").New(flat)
    local ways = { { 0.42, 0.65 }, { 0.44, 0.60 }, { 0.48, 0.62 }, { 0.50, 0.70 } }
    local run = {}
    for i, p in ipairs(ways) do run[i] = { x = p[1] * w, y = p[2] * h } end
    route:Draw(nil, { run }, { thickness = 4, color = { 1, 0.8, 0.1, 1 }, frameLevel = 2005 }):Show()
    local f = CreateFrame("Button", nil, flat)
    f.line = f:CreateLine()
    f.line:SetColorTexture(0.2, 0.9, 1)
    f.line:SetThickness(3)
    local ax, ay, bx, by = 0.55 * w, -0.5 * h, 0.7 * w, -0.75 * h
    f:SetSize(math.abs(ax - bx), math.abs(ay - by))
    f:SetFrameLevel(2010)
    f.line:SetStartPoint("TOPLEFT", 0, 0)
    f.line:SetEndPoint("TOPLEFT", bx - ax, by - ay)
    f:SetPoint("TOPLEFT", flat, "TOPLEFT", ax, ay)
    Drive.Wait(1)
    local land = Testbed.Land.Now(SmoothMapCanvas)
    local function End(what, x, y, _, to, dx, dy)
        local s = to:GetEffectiveScale()
        local px, py = to:GetCenter()
        px, py = (px + dx) * s, (py + dy) * s
        local ex, ey = land(1429, x, y)
        local off = math.sqrt((px - ex) ^ 2 + (py - ey) ^ 2)
        Testbed.Say("note", what, ("%.1f px off"):format(off))
        assert(off < 2, what .. " is in the wrong place")
    end
    End("the guide's line starts", 0.55, 0.5, f.line:GetStartPoint())
    End("and ends", 0.7, 0.75, f.line:GetEndPoint())
    local ends = {}
    for _, c in ipairs({ SmoothMapCanvas:GetChildren() }) do
        for _, r in ipairs({ c:GetRegions() }) do
            if r:IsObjectType("Line") and r:IsVisible() and r:GetDrawLayer() == "ARTWORK" then ends[#ends + 1] = r end
        end
    end
    assert(#ends == 3, "Questie's route is " .. #ends .. " lines, not 3")
    for i, line in ipairs(ends) do
        End("the route's stretch " .. i, ways[i][1], ways[i][2], line:GetStartPoint())
        End("to", ways[i + 1][1], ways[i + 1][2], line:GetEndPoint())
    end
end
