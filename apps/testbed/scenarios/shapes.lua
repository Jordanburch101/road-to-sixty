-- seconds: 50
-- unstopped
-- Every way in which addons for Forever were found to put something on the world map (53 of them read, 2026-12-29), each by a
-- stand-in here, with Smooth Map (--addon for it and its assets): each has to lie on the land where the flat map has it, over the
-- land and not under it, near and far, and go back when the painted map is off. What isn't a mark must stay out of the way.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", function(_, text) if text:find("Smooth Map") then Testbed.Say("note", text) end end)
    Testbed.Land.Go(Drive, 1429)
    local flat = WorldMapFrame:GetCanvas()
    local W, H = flat:GetSize()
    local checks, draws = {}, {}
    -- One thing at a place of the flat map; how: a function that gives where it is on the screen (else its middle); level: the frame it shows with.
    local function Check(name, x, y, thing, how, frame) checks[#checks + 1] = { name = name, x = x, y = y, thing = thing, how = how, frame = frame or thing } end
    local function Tex(owner, size)
        local t = owner:CreateTexture(nil, "ARTWORK")
        t:SetColorTexture(1, 0.2, 0.2, 1)
        t:SetSize(size or 12, size or 12)
        return t
    end
    local function Layer(level, parent)
        local f = CreateFrame("Frame", nil, parent or flat)
        f:SetAllPoints(parent or flat)
        f:SetFrameLevel(level)
        return f
    end
    local function End(line, get)
        return function()
            local point, to, x, y = line[get](line)
            to = to or line:GetParent()
            local l, b, w, h = to:GetRect()
            local s, t = to:GetEffectiveScale(), line:GetEffectiveScale()
            local cx = point:find("LEFT") and l or point:find("RIGHT") and l + w or l + w / 2
            local cy = point:find("TOP") and b + h or point:find("BOTTOM") and b or b + h / 2
            return cx * s + x * t, cy * s + y * t
        end
    end
    local function Line(name, owner, to, rel, x1, y1, x2, y2)
        local line = owner:CreateLine(nil, "ARTWORK")
        line:SetColorTexture(1, 1, 1, 1)
        line:SetThickness(3)
        local ox, oy = rel == "CENTER" and 0.5 or 0, rel == "CENTER" and 0.5 or rel == "BOTTOMLEFT" and 1 or 0
        draws[#draws + 1] = function()
            line:SetStartPoint(rel, to, (x1 - ox) * W, -(y1 - oy) * H)
            line:SetEndPoint(rel, to, (x2 - ox) * W, -(y2 - oy) * H)
        end
        Check(name .. ", start", x1, y1, line, End(line, "GetStartPoint"), owner)
        Check(name .. ", end", x2, y2, line, End(line, "GetEndPoint"), owner)
    end

    local base = flat:GetFrameLevel()
    -- FarmerRoutes, GaarGps: lines in a layer, tied to the map itself.
    Line("a line in a layer, tied to the map", Layer(2100), flat, "TOPLEFT", 0.30, 0.30, 0.50, 0.40)
    -- FarmRoute, Signpost, ForeverGather: a layer just over the flat map's art, under the painted one; and from its middle.
    local low = Layer(base + 2)
    Line("a line in a low layer", low, low, "TOPLEFT", 0.30, 0.50, 0.50, 0.55)
    Line("a line from the middle of a layer", Layer(2100), nil, "CENTER", 0.55, 0.30, 0.70, 0.45)
    local spot = Tex(low)
    spot:SetPoint("CENTER", low, "TOPLEFT", 0.62 * W, -0.62 * H)
    Check("a dot in a low layer", 0.62, 0.62, spot, nil, low)
    -- Routes, GatherLite: strokes held by two corners, from the lower left, in a pin as large as the map.
    local pin = CreateFrame("Frame", nil, flat)
    pin.pinTemplate = "RoutesPinTemplate"
    pin:SetFrameLevel(2050)
    pin:SetSize(W, H)
    pin:SetPoint("CENTER", flat, "TOPLEFT", W / 2, -H / 2)
    for i = 1, 40 do
        local x1, y1 = 0.2 + i * 0.01, 0.7 + i % 2 * 0.02
        local t = Tex(pin)
        t:SetPoint("BOTTOMLEFT", pin, "BOTTOMLEFT", x1 * W, (1 - y1 - 0.02) * H)
        t:SetPoint("TOPRIGHT", pin, "BOTTOMLEFT", (x1 + 0.02) * W, (1 - y1) * H)
        if i == 7 then
            Check("a stroke held by two corners, one", x1, y1 + 0.02, t, function() local s = t:GetEffectiveScale() return t:GetLeft() * s, t:GetBottom() * s end, pin)
            Check("a stroke held by two corners, other", x1 + 0.02, y1, t, function() local s = t:GetEffectiveScale() return t:GetRight() * s, t:GetTop() * s end, pin)
        end
    end
    Line("a line in a pin as large as the map", pin, pin, "BOTTOMLEFT", 0.25, 0.80, 0.45, 0.85)
    -- Marks tied to another point of the map than its upper left.
    local function Button(name, x, y, point, rel, level, parent)
        local b = CreateFrame("Button", nil, parent or flat)
        b:SetSize(16, 16)
        b:SetFrameLevel(level or 2200)
        Tex(b, 16):SetAllPoints()
        local rx, ry = rel == "CENTER" and 0.5 or rel:find("RIGHT") and 1 or 0, rel == "CENTER" and 0.5 or rel:find("BOTTOM") and 1 or 0
        draws[#draws + 1] = function()
            b:ClearAllPoints()
            b:SetPoint(point, flat, rel, (x - rx) * W, -(y - ry) * H + (point == "BOTTOM" and -8 or 0))
        end
        Check(name, x, y, b)
        return b
    end
    Button("a button from the middle of the map", 0.40, 0.60, "CENTER", "CENTER")
    Button("a button from the lower right", 0.60, 0.70, "CENTER", "BOTTOMRIGHT")
    Button("a button by its foot", 0.70, 0.60, "BOTTOM", "TOPLEFT")
    Button("a button under the painted map's level", 0.45, 0.35, "CENTER", "TOPLEFT", base + 5)
    Button("a button in a layer, from the middle", 0.35, 0.45, "CENTER", "CENTER", 2200, Layer(2150))
    -- A small mark with its name beside it stays one thing.
    local named = Button("a mark with its name", 0.52, 0.62, "CENTER", "TOPLEFT")
    local name = named:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetText("Its name")
    name:SetPoint("LEFT", named, "RIGHT", 40, 0)
    -- Two layers deep, at a scale of its own, and one that moves all the time.
    local outer = Layer(2100)
    local small = CreateFrame("Frame", nil, outer)
    small:SetSize(1, 1)
    small:SetScale(0.5)
    small:SetPoint("TOPLEFT", outer, "TOPLEFT", 0, 0)
    local deep = Tex(small)
    deep:SetPoint("CENTER", small, "TOPLEFT", 0.33 * W * 2, -0.58 * H * 2)
    Check("a dot two layers deep", 0.33, 0.58, deep, nil, small)
    local runner = Tex(outer)
    local ran = { name = "a dot that runs", thing = runner, frame = outer }
    checks[#checks + 1] = ran
    outer:SetScript("OnUpdate", function()
        ran.x, ran.y = 0.4 + 0.1 * math.sin(GetTime()), 0.52
        runner:ClearAllPoints()
        runner:SetPoint("CENTER", outer, "TOPLEFT", ran.x * W, -ran.y * H)
    end)
    -- Drawn on the map itself, with no frame of its own.
    local bare = Tex(flat)
    bare:SetPoint("CENTER", flat, "TOPLEFT", 0.66 * W, -0.36 * H)
    Check("a dot on the map itself", 0.66, 0.36, bare)
    Line("a line on the map itself", flat, flat, "TOPLEFT", 0.62, 0.52, 0.72, 0.56)
    -- A flat map of another addon's, in tiles: never over the land.
    local art = Layer(base + 12)
    for i = 0, 7 do
        local t = Tex(art, 256)
        t:SetPoint("TOPLEFT", art, "TOPLEFT", i % 4 * 256, -math.floor(i / 4) * 256)
    end
    for _, draw in ipairs(draws) do draw() end

    local function Look(what, map)
        local land, unit = Testbed.Land.Now(SmoothMapCanvas)
        local good = 0
        for _, c in ipairs(checks) do
            local x, y
            if c.how then
                x, y = c.how()
            else
                x, y = c.thing:GetCenter()
                local s = c.thing:GetEffectiveScale()
                x, y = x and x * s, y and y * s
            end
            local wx, wy = land(map, c.x, c.y)
            local d = x and math.sqrt((x - wx) ^ 2 + (y - wy) ^ 2) or -1
            local frame = c.thing:IsObjectType("Frame") and c.thing or c.thing:GetParent()
            local under = frame:GetFrameLevel() <= SmoothMapCanvas:GetFrameLevel() + 15
            if d < 0 or d > 2 or under or not c.thing:IsVisible() then
                Testbed.Say("failed", what, c.name .. ":", d < 0 and "nowhere" or ("%.0f px off"):format(d), under and "and under the land" or "")
            else
                good = good + 1
            end
        end
        if art:GetFrameLevel() > SmoothMapCanvas:GetFrameLevel() then Testbed.Say("failed", what, "another addon's flat map lies over the land") end
        local nx, sx = name:GetLeft(), named:GetRight()
        if math.abs(nx - sx - 40) > 1 then Testbed.Say("failed", what, "the mark and its name came apart") end
        Testbed.Say("note", what, good, "of", #checks, "right")
    end
    Drive.Wait(1)
    Look("Elwynn", 1429)
    Drive.Move(SmoothMapCanvas, 0.5, 0.5)
    Drive.Wheel(3)
    Drive.Wait(1)
    Look("closer", 1429)
    Testbed.Land.Go(Drive, 2521)
    for _, draw in ipairs(draws) do draw() end
    Drive.Wait(0.5)
    Look("Zephras Isle", 2521)
    Drive.Slash("/sm report")
    -- And back.
    Drive.Slash("/sm off")
    Drive.Wait(0.5)
    local s, bad = flat:GetEffectiveScale(), 0
    for _, c in ipairs(checks) do
        local x, y
        if c.how then x, y = c.how() else x, y = c.thing:GetCenter() local t = c.thing:GetEffectiveScale() x, y = x * t, y * t end
        local d = math.abs(x - (flat:GetLeft() + c.x * W) * s) + math.abs(y - (flat:GetTop() - c.y * H) * s)
        if d > 2 and c ~= ran then bad = bad + 1 Testbed.Say("failed", "not back on the flat map:", c.name, ("%.0f px"):format(d)) end
    end
    if bad == 0 then Testbed.Say("note", "all back on the flat map") end
end
