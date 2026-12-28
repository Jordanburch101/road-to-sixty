-- seconds: 45
-- unstopped
-- The bar under Smooth Map (--addon for it and its assets, and once more with the game's own Leatrix_Maps): the map ends above it,
-- its buttons do what they say, the day is dragged to any hour, the pointer's place gives way in a narrow window, and the game's
-- own line of coordinates is back when the painted map is off. The picture is of the narrow window with the day open.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm") Drive.Slash("/sm time server")
    Drive.Wait(1)
    local frame, world = SmoothMapCanvas, WorldMapFrame
    local bar, map = frame.bar, frame.map
    local container = world.ScrollContainer
    local function Low(f) return f:GetBottom() * f:GetEffectiveScale() end
    local function High(f) return f:GetTop() * f:GetEffectiveScale() end
    local function Lies(when)
        assert(bar.frame:IsVisible(), "no bar " .. when)
        assert(math.abs(Low(frame) - High(bar.frame)) < 2 and math.abs(Low(bar.frame) - Low(container) - (frame.window.other and world:IsMaximized() and 24 * bar.frame:GetEffectiveScale() or 0)) < 2, "the map does not end above the bar " .. when)
        assert(math.abs(bar.frame:GetWidth() * bar.frame:GetEffectiveScale() - container:GetWidth() * container:GetEffectiveScale()) < 3, "it is not as wide as the map " .. when)
        assert(bar.cog:GetRight() <= bar.frame:GetRight() - 20, "the cog is in the corner " .. when)
    end
    Lies("at first")
    local own
    for _, f in ipairs({ world:GetChildren() }) do if f.PlayerCoords and f.CursorCoords then own = f end end
    assert(own and own:GetAlpha() == 0, "the game's own coordinates show too")
    assert(bar.you:GetText():find("Elwynn Forest", 1, true) and bar.you:GetText():find("42.5, 65.9", 1, true), "it says " .. bar.you:GetText())
    -- The pointer's place.
    local x, y
    local real = GetCursorPosition
    frame.IsMouseOver = function() return x ~= nil end
    GetCursorPosition = function() if x then return x, y end return real() end      -- (else the test's own hand)
    x, y = frame:GetCenter()
    x, y = x * frame:GetEffectiveScale(), y * frame:GetEffectiveScale()
    Drive.Wait(0.4)
    local wide = bar.pointer:GetText()
    assert(wide:find("%a+ ") and bar.pointer:GetRight() < bar.time:GetLeft(), "under the pointer: " .. wide)
    x = nil
    -- The day.
    Drive.Click(bar.time)
    Drive.Wait(0.2)
    local day = bar.day
    assert(day:IsVisible() and Low(day) > Low(frame), "the day did not open over the map")
    Drive.Move(day.strip, 0.25, 0.5)
    Drive.Drag(day.strip:GetWidth() * day.strip:GetEffectiveScale() * 0.5, 0, 0.4)
    Drive.Wait(0.3)
    assert(SmoothMapDB.time == "hour" and math.abs(SmoothMapDB.hour - 18) < 0.6, "dragged to " .. SmoothMapDB.hour)
    assert(bar.clock:GetText():find("^1[78]:"), "the clock says " .. bar.clock:GetText())
    Drive.Click(Drive.Find("Server time"))
    Drive.Wait(0.2)
    assert(SmoothMapDB.time == "server", "not back to the server's time")
    -- Settings take its place, and Find me finds.
    Drive.Click(bar.cog)
    Drive.Wait(0.2)
    assert(not day:IsVisible() and Drive.Find("Defaults"), "the settings did not open in its place")
    Drive.Click(bar.cog)
    map:Look(20000, 12000, 0.8)
    Drive.Click(bar.find)
    Drive.Wait(2.5)
    local at = map:Look()
    assert(at > 38000, "Find me did not")
    -- Off and on.
    Drive.Slash("/sm off")
    Drive.Wait(0.3)
    assert(not bar.frame:IsVisible() and own:GetAlpha() == 1, "the bar is still there with the game's own map")
    Drive.Slash("/sm on")
    Drive.Wait(0.5)
    Lies("on again")
    world:HandleUserActionMaximizeSelf()
    Drive.Wait(1)
    Lies("maximised")
    world:HandleUserActionMinimizeSelf()
    Drive.Wait(1)
    if frame.window.other then return end
    -- As narrow as the window gets.
    SmoothMapDB.rects.small = { 16, 116, 460, 400 }
    frame.window:Refresh()
    Drive.Wait(0.5)
    Lies("narrow")
    x, y = frame:GetCenter()
    x, y = x * frame:GetEffectiveScale(), y * frame:GetEffectiveScale()
    Drive.Wait(0.4)
    assert(bar.pointer:GetLeft() > bar.you:GetRight() and bar.pointer:GetRight() < bar.time:GetLeft(), "they run into each other")
    Drive.Click(bar.time)
    Drive.Wait(0.3)
end
