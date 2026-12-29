-- seconds: 45
-- unstopped
-- Parts of Smooth Map that fail (--addon for it and its assets): the character's arrow is there and in its place all the same, a
-- frame of another addon's that can't be read leaves the rest of them as they should be, lines on the map itself come back to it,
-- and the flat map has its own arrow again. Each part's error is told once.
return function(Drive, World)
    local told = {}
    local handler = geterrorhandler()
    seterrorhandler(function(why)
        if not tostring(why):find("on purpose", 1, true) then return handler(why) end
        told[#told + 1] = tostring(why)
    end)
    World.Stand(0, -9464, 62, 0.6)
    local flat = WorldMapFrame:GetCanvas()
    local line = flat:CreateLine(nil, "OVERLAY")
    line:SetColorTexture(1, 0, 0, 1)
    line:SetThickness(3)
    local function Draw(x) line:SetStartPoint("TOPLEFT", flat, 300, -300) line:SetEndPoint("TOPLEFT", flat, x, -340) end
    Draw(400)
    Drive.Slash("/sm")
    Drive.Wait(1.5)
    local frame = SmoothMapCanvas
    local map, arrow = frame.map, frame.map.arrow
    local function Lies(when)
        Drive.Wait(0.6)
        assert(arrow:IsShown(), "no arrow " .. when)
        local x, y = map:OnScreen(frame.relief:ToPicture(0, -9464, 62))
        local cx, cy = arrow:GetCenter()
        local s = arrow:GetEffectiveScale()
        assert(math.abs(cx * s - x) + math.abs(cy * s - y) < 30, "the arrow is elsewhere " .. when)
    end
    Lies("to begin with")
    local x, y, zoom = map:Look()
    for what, part in pairs({ boats = { frame.fleet, "Draw" }, glow = { frame.glow, "Step" }, places = { frame.places, "Step" }, names = { frame.names, "Update" }, riders = { frame.riders, "Step" }, bar = { frame.bar, "Step" } }) do
        local works = part[1][part[2]]
        part[1][part[2]] = function() error(what .. ", on purpose") end
        x = x + 60
        map:Look(x, y, zoom)
        Lies("with no " .. what)
        part[1][part[2]] = works
    end
    assert(#told == 6, #told .. " errors told, not one for each part")
    -- Their map has no place for them, but the one above has.
    local spot = C_Map.GetPlayerMapPosition
    C_Map.GetPlayerMapPosition = function(id, unit) if unit == "player" and id ~= 1415 then return nil end return spot(id, unit) end
    Lies("on the continent's map only")
    C_Map.GetPlayerMapPosition = spot
    -- One frame that can't be read, and one after it that can.
    local function Frame()
        local f = CreateFrame("Frame", nil, flat)
        f:SetSize(10, 10)
        f:SetPoint("CENTER", flat, "TOPLEFT", 100, -100)
        return f
    end
    local bad = Frame()
    bad.GetPoint = function() error("on purpose") end
    local good = Frame()
    Drive.Wait(1)
    assert(select(2, good:GetPoint(1)) ~= flat, "one frame that can't be read keeps the next from its place")
    -- Off and on: the line on the map's own frame is where its owner put it, each time.
    for round = 1, 3 do
        Drive.Slash("/sm off")
        Drive.Wait(0.4)
        local _, a, ax = line:GetStartPoint()
        local _, b, bx = line:GetEndPoint()
        assert(a == flat and b == flat and ax == 300 and bx == 390 + round * 10, "the line isn't back, round " .. round)
        assert(select(2, good:GetPoint(1)) == flat, "nor is the frame")
        Drive.Slash("/sm on")
        Drive.Wait(1)
        Draw(400 + round * 10)
        Drive.Wait(0.4)
        assert(select(2, line:GetEndPoint()) ~= flat, "the line isn't on the picture, round " .. round)
    end
    Lies("after it all")
    -- The settings can't be made (a template of the game's gone): the map stays, and the hour can still be chosen.
    local create = CreateFrame
    CreateFrame = function(kind, name, parent, template, ...)
        if template == "MinimalSliderWithSteppersTemplate" then error("on purpose") end
        return create(kind, name, parent, template, ...)
    end
    for _ = 1, 2 do frame.settings:Toggle() end
    CreateFrame = create
    assert(not frame.settings.panel and not frame.settings:Open() and frame:IsVisible(), "without the settings the map is gone")
    frame.settings:Close()
    Drive.Slash("/sm time 23")
    Drive.Wait(0.5)
    assert(SmoothMapDB.hour == 23, "nor can the hour be set")
    Lies("without settings")
    seterrorhandler(handler)
end
