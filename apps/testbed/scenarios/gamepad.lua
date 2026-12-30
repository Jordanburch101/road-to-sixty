-- seconds: 95
-- unstopped
-- Smooth Map with a controller, the game's Gamepad UI on from the login (Pad.lua; --addon for it and its assets, and once more with OpenMap):
-- the sticks zoom on the cursor and push the map on at its edges, A goes to a zone, presses our icons, the bar and the settings, and
-- leaves the game's own pins to it, X closes and goes out, the left stick puts a map pin where the cursor is and takes it away, and the
-- cursor stays where it was as the map beneath changes. Then the mouse, the interface turned off and on, and the game's own map.
-- (The simulator lacks some of what the game's gamepad code asks for, "rawget" and "SecureHelper", so a run ends in FAILED: see `window`.)
SetCVar("GamePadEnable", "1")
A_Admin.SetUsingGamepad(true)
local P = { tips = 0 }
return function(Drive, World)
    -- (at least five frames: on a busy PC one may take half a second)
    local wait = Drive.Wait
    local Drive = setmetatable({ Wait = function(seconds) for _ = 1, 5 do wait(0) end wait(seconds) end }, { __index = Drive })
    World.Stand(0, -9464, 62, 0.6)
    assert(InputUtil.IsGamepadUIEnabled(), "the Gamepad UI isn't on")
    Drive.Slash("/sm")
    Drive.Wait(1)
    local world, canvas = WorldMapFrame, SmoothMapCanvas
    local map, relief, pad, box = canvas.map, canvas.relief, canvas.pad, world.ScrollContainer
    assert(world:IsShown() and canvas:IsVisible(), "the painted map isn't there")
    hooksecurefunc(GameTooltip, "SetOwner", function(_, owner)
        local f = owner
        while f do if f == canvas or f == canvas.bar.frame then P.tips = P.tips + 1 end f = f:GetParent() end
    end)
    local function Near(a, b, by) return math.abs(a - b) <= by end
    -- The cursor put on a place of the screen, on one of the picture, and on the middle of a frame.
    local function Put(x, y)
        local s = SoftCursor:GetEffectiveScale()
        SoftCursor:ClearAllPoints()
        SoftCursor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
        Drive.Wait(0.2)
    end
    local function To(px, py) Put(map:OnScreen(px, py)) end
    local function On(frame)
        local x, y = frame:GetCenter()
        Put(x * frame:GetEffectiveScale(), y * frame:GetEffectiveScale())
    end
    local function At() local x, y = pad:At() return x, y end
    local function Rest(seconds) Drive.Wait(seconds or 1.5) end
    world:FocusMap()
    Drive.Wait(0.3)
    assert(world:IsMapFocused() and SoftCursor:IsShown(), "the game has no cursor on it")
    assert(pad.pointer:IsVisible(), "nor have we")
    Testbed.Say("note", ("zoom speed %s, scroll speed %s, edge %s; map %s"):format(tostring(box.gamepadZoomSpeed), tostring(box.maxGamepadScrollSpeed), tostring(box.edgePanDistance), tostring(world:GetMapID())))

    -- Zooming, on what is under the cursor.
    local gx, gy = relief:ToPicture(0, -9464, 62)
    map:Look(gx, gy, 0.3)
    Drive.Wait(0.3)
    To(gx + 400, gy + 200)
    local ux, uy, z0 = map:Under()
    assert(Near(ux, gx + 400, 8) and Near(uy, gy + 200, 8), "the cursor isn't where it was put")
    world:GamepadZoom(0, 1)
    Drive.Wait(0.8)
    world:GamepadZoom(0, 0)
    Drive.Wait(0.2)
    local vx, vy, z1 = map:Under()
    assert(z1 > z0 * 2, "the stick doesn't zoom in: " .. z0 .. " to " .. z1)
    assert(Near(ux, vx, 6) and Near(uy, vy, 6), "it zoomed in on something else")
    assert(box:GetHorizontalScroll() == 0 and box:GetVerticalScroll() == 0, "the flat map's scroll moves ours")
    world:GamepadZoom(0, -0.5)
    Drive.Wait(0.5)
    world:GamepadZoom(0, 0)
    Drive.Wait(0.2)
    local z2 = select(3, map:Under())
    assert(z2 < z1 * 0.95 and z2 > z1 * 0.5, "half pushed it doesn't go out gently")

    -- Pushed on at each edge; not in the middle, nor away from the edge.
    local l, b, w, h = canvas:GetRect()
    local s = canvas:GetEffectiveScale()
    local bl, bb = box:GetRect()
    for _, e in ipairs({ { l + 3, b + h / 2, -300, 0, -1, 0 }, { l + w - 3, b + h / 2, 300, 0, 1, 0 }, { l + w / 2, b + h - 3, 0, 300, 0, -1 }, { l + w / 2, bb + 1, 0, -300, 0, 1 } }) do
        map:Look(gx, gy, 0.6)
        Put(e[1] * s, e[2] * s)
        SoftCursor:SetSpeed(e[3], e[4])
        Drive.Wait(0.5)
        SoftCursor:SetSpeed(0, 0)
        local x, y = map:Look()
        local dx, dy = (x - gx) * e[5], (y - gy) * e[6]
        assert(dx > 0 or dy > 0, ("pushed %d, %d it goes %.0f, %.0f"):format(e[3], e[4], x - gx, y - gy))
        assert(Near(e[5] == 0 and x or gx, gx, 2) and Near(e[6] == 0 and y or gy, gy, 2), "it goes aside too")
        map:Look(gx, gy, 0.6)
        SoftCursor:SetSpeed(-e[3] / 6, -e[4] / 6)
        Drive.Wait(0.2)
        SoftCursor:SetSpeed(0, 0)
        x, y = map:Look()
        assert(Near(x, gx, 1) and Near(y, gy, 1), "coming away from the edge it moves the map")
    end
    Put((l + w / 2) * s, (b + 3) * s)
    SoftCursor:SetSpeed(0, -60)
    Drive.Wait(0.1)
    SoftCursor:SetSpeed(0, 0)
    local _, held = map:Look()
    assert(Near(held, gy, 2), "on its way to the bar it pushes the map")

    -- A on a zone from far off, and what lies beneath; the cursor is then in the middle.
    local dx, dy = relief:ToPicture(0, -10080, 1450)       -- (Westfall)
    map:Look(gx, gy, 0.05)
    Drive.Wait(0.2)
    To(dx, dy)
    local want = map:Zone(dx, dy)
    Testbed.Say("note", ("before A: %s under it, %s beneath, want %s"):format(tostring(map:Zone(map:Under())), tostring(world:GetMapID()), tostring(want)))
    world:GamepadMapClick()
    Testbed.Say("note", ("after A: %s beneath, %s under it"):format(tostring(world:GetMapID()), tostring(map:Zone(map:Under()))))
    Drive.Wait(0.1)
    assert(world:GetMapID() == want, ("A leads to %s, not to %s"):format(tostring(world:GetMapID()), tostring(want)))
    Rest()
    local x, y, z = map:Look()
    assert(z > 0.09 and map:Zone(x, y) ~= nil, "it doesn't go there")
    local ax, ay = At()
    assert(Near(ax, (l + w / 2) * s, 3) and Near(ay, (b + h / 2) * s, 3), "the cursor isn't in the middle")
    -- Again, on the same zone from as close: nothing.
    world:GamepadMapClick()
    Rest(0.5)
    local x2, y2, zz = map:Look()
    assert(world:GetMapID() == want and Near(x, x2, 2) and Near(y, y2, 2) and Near(z, zz, 0.001), "A in the zone moves it")

    -- The map beneath follows the cursor, and leaves that where it is.
    map:Look(gx, gy, 0.25)
    To(gx + 60, gy + 40)
    local bx, by = At()
    Rest(1.6)
    assert(world:GetMapID() == map:Zone(gx + 60, gy + 40), "the map beneath isn't the zone's")
    ax, ay = At()
    assert(Near(ax, bx, 2) and Near(ay, by, 2), ("the cursor sprang %.0f, %.0f"):format(ax - bx, ay - by))
    local sx, sy = SoftCursor:GetCenter()
    assert(Near(sx * SoftCursor:GetEffectiveScale(), ax, 2), "the game's own is elsewhere")

    -- X: out to the continent, then to the world, and there it ends.
    for i = 1, 4 do
        world:GamepadMapUp()
        Rest(1.2)
        assert(canvas:IsVisible(), "X takes the painted map away, at " .. tostring(world:GetMapID()))
        P[i] = select(3, map:Look())
    end
    assert(P[1] < 0.2 and P[2] < P[1] and Near(P[3], P[2], 0.001) and Near(P[4], P[2], 0.001), ("X goes to %.3f, %.3f, %.3f, %.3f"):format(P[1], P[2], P[3], P[4]))

    -- The map pin: where the cursor is; taken away close by; and moved, by where they are on ours.
    map:Look(gx, gy, 0.5)
    To(gx + 100, gy - 60)
    Rest(1.2)
    world:GamepadTryPlaceWaypoint()
    local function Pin()
        local p = C_Map.GetUserWaypoint()
        if not p then return end
        return canvas.markers:Spot(p.uiMapID, p.position.x, p.position.y)
    end
    local px, py = Pin()
    assert(px and Near(px, gx + 100, 8) and Near(py, gy - 60, 8), ("the pin is at %s, %s"):format(tostring(px), tostring(py)))
    Drive.Wait(0.2)
    To(gx + 300, gy + 100)
    world:GamepadTryPlaceWaypoint()
    px, py = Pin()
    assert(px and Near(px, gx + 300, 8) and Near(py, gy + 100, 8), "it can't be moved")
    Drive.Wait(0.2)
    To(gx + 308, gy + 104)
    world:GamepadTryPlaceWaypoint()
    assert(not C_Map.GetUserWaypoint(), "it can't be taken away")

    -- An icon of ours: its tooltip is our own, and A goes there with the map beneath as it was.
    -- (of some that stand by themselves: a marker of the game's would come first)
    local door
    for i = 1, #canvas.doors.doors, 3 do
        local d = canvas.doors.doors[i]
        map:Look(d.x, d.y, 0.3)
        Drive.Wait(1)
        To(d.x, d.y)
        local on = select(3, pad:At())
        if on and on.here and on.here[1] then door = on break end
    end
    assert(door, "no entrance is pointed at")
    assert(SmoothMapTooltip:IsShown() and SmoothMapTooltip:GetOwner() == door, "its tooltip isn't there")
    local beneath = world:GetMapID()
    world:GamepadMapClick()
    assert(world:GetMapID() == beneath, "pressing it changes the map beneath")
    Rest()
    assert(select(3, map:Look()) > 0.35, "A on it goes nowhere")

    -- The bar and the settings.
    On(canvas.bar.cog)
    assert(SmoothMapTooltip:IsShown() and SmoothMapTooltip:GetOwner() == canvas.bar.cog, "the cog says nothing")
    world:GamepadMapClick()
    Drive.Wait(0.3)
    assert(canvas.settings:Open(), "A on the cog doesn't open the settings")
    local tick = Drive.Find("In a cave, close up on it")
    local x3, y3 = tick:GetCenter()
    On(tick)
    local before = SmoothMapDB.inside
    world:GamepadMapClick()
    Drive.Wait(0.2)
    assert(SmoothMapDB.inside == not before, "A doesn't tick")
    world:GamepadMapClick()
    Drive.Wait(0.2)
    assert(SmoothMapDB.inside == before, "or not again")
    local z4 = select(3, map:Look())
    world:GamepadZoom(0, 1)
    Drive.Wait(0.3)
    world:GamepadZoom(0, 0)
    assert(select(3, map:Look()) == z4, "the stick zooms the map under the settings")
    Drive.Find("Following me"):Click()
    Drive.Wait(0.2)
    world:GamepadMapUp()
    Drive.Wait(0.4)
    assert(not canvas.settings:Open() and select(3, map:Look()) == z4, "X doesn't just close the settings")
    -- The hour.
    On(canvas.bar.time)
    world:GamepadMapClick()
    Drive.Wait(0.2)
    assert(canvas.bar.day:IsShown(), "A on the clock")
    On(canvas.bar.day.strip)
    world:GamepadMapClick()
    Drive.Wait(0.2)
    assert(SmoothMapDB.time == "hour" and Near(SmoothMapDB.hour, 12, 0.3), "A on the strip chooses " .. tostring(SmoothMapDB.hour))
    world:GamepadMapUp()
    Drive.Wait(0.2)
    assert(not canvas.bar.day:IsShown(), "X doesn't close the day")
    SmoothMapDB.time = "server"
    -- What's new: read on in with the stick, and closed.
    canvas.news:Open()
    Drive.Wait(0.3)
    if SmoothMapWhatsNew then
        On(SmoothMapWhatsNew.scroll)
        world:GamepadZoom(0, -1)
        Drive.Wait(0.4)
        world:GamepadZoom(0, 0)
        Testbed.Say("note", ("notes: %s of %s, over %s, holds %s, tilt %s"):format(tostring(SmoothMapWhatsNew.scroll:GetVerticalScroll()), tostring(SmoothMapWhatsNew.scroll:GetVerticalScrollRange()), tostring(select(3, pad:At())), tostring(pad:Holds()), tostring(pad.tilt)))
        assert(SmoothMapWhatsNew.scroll:GetVerticalScroll() > 50 or SmoothMapWhatsNew.scroll:GetVerticalScrollRange() < 50, "the notes don't move on")
        assert(select(3, map:Look()) == z4, "but the map does")
        for _, name in ipairs(UISpecialFrames) do assert(name ~= "SmoothMapWhatsNew", "it is on Escape's list") end
        On(SmoothMapWhatsNew.CloseButton)
        P.on = select(3, pad:At())
        Testbed.Say("note", ("on the notes' close button: %s %s level %s, that is %s at %s; closes %s"):format(tostring(P.on), P.on and P.on:GetObjectType() or "", tostring(P.on and P.on:GetFrameLevel()), tostring(SmoothMapWhatsNew.CloseButton), tostring(SmoothMapWhatsNew.CloseButton:GetFrameLevel()), tostring(SmoothMapWhatsNew.CloseButton:IsEnabled())))
        world:GamepadMapClick()
        Drive.Wait(0.2)
        assert(not SmoothMapWhatsNew:IsShown(), "A doesn't close it")
    end

    -- Find me, and going along.
    On(canvas.bar.find)
    P.on = select(3, pad:At())
    world:GamepadMapClick()
    Rest(2.5)
    x, y = map:Look()
    assert(Near(x, gx, 5) and Near(y, gy, 5), ("Find me: %.0f, %.0f off, on it %s"):format(x - gx, y - gy, tostring(P.on == canvas.bar.find)))

    -- The quest log has the sticks: nothing is pointed at.
    world:FocusQuestLog()
    Drive.Wait(0.3)
    assert(not world:IsMapFocused() and not pad.pointer:IsVisible() and map:Under() == nil, "in the quest log it still points")
    world:FocusMap()
    Drive.Wait(0.3)
    assert(pad.pointer:IsVisible(), "back on the map it doesn't")

    -- Full screen and back.
    for _ = 1, 2 do
        world:ToggleFullMap()
        Drive.Wait(0.5)
        On(canvas.bar.find)
        assert(select(3, pad:At()) == canvas.bar.find, "after a change of its size the bar isn't pointed at")
    end

    -- The mouse, moved, is the pointer, and the stick takes over again.
    Drive.Move(canvas, 0.3, 0.3)
    Drive.Wait(0.3)
    assert(not pad.pointer:IsVisible(), "the mouse doesn't take over")
    local mx, my = map:Under()
    local mz
    mx, my, mz = map:Look()
    Drive.Wheel(2)
    Drive.Wait(0.8)
    assert(select(3, map:Look()) > mz * 1.1, "the wheel doesn't work")
    SoftCursor:SetSpeed(30, 0)
    Drive.Wait(0.2)
    SoftCursor:SetSpeed(0, 0)
    assert(pad.pointer:IsVisible(), "the stick doesn't take over again")

    assert(P.tips == 0, "the game's tooltip was used " .. P.tips .. " times")

    -- The interface turned off and on with the map open, and the game's own map for it.
    for _ = 1, 2 do
        A_Admin.SetUsingGamepad(false)
        Drive.Wait(0.8)
        assert(canvas:IsVisible() and not pad.pointer:IsVisible(), "back to the mouse")
        A_Admin.SetUsingGamepad(true)
        Drive.Wait(0.8)
        assert(canvas:IsVisible(), "to the controller it goes")
    end
    SmoothMapDB.pad = false
    map:Switch()
    Drive.Wait(0.3)
    assert(world:IsShown() and not canvas:IsVisible(), "without the tick the painted map stays")
    Drive.Slash("/sm on")
    Drive.Wait(0.5)
    assert(canvas:IsVisible() and SmoothMapDB.pad, "/sm on doesn't bring it back")
    world:FocusMap()
    map:Look(gx, gy, 0.3)
    To(gx + 150, gy + 60)
    Drive.Wait(1)
end
