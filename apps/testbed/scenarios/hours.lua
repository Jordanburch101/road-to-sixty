-- seconds: 45
-- unstopped
-- A whole day on Smooth Map, by the quarter of an hour (--addon for it and its assets): the clock on the bar and in the settings says the
-- hour, the light changes little from one to the next, and midnight joins on to the next day. Then a day of its own that goes by.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas, db = SmoothMapCanvas, SmoothMapDB
    local map, bar = canvas.map, canvas.bar
    db.fleet, db.flyers, db.birds = false, false, false
    canvas.settings:Toggle()
    Drive.Find("Light and weather"):Click()
    -- The land's own colour, as the first of its pictures has it.
    local land
    local function Find(f)
        for _, r in ipairs({ f:GetRegions() }) do
            if r:IsObjectType("Texture") and r:IsVisible() and tostring(r:GetTexture()):find("Tiles\\", 1, true) then land = land or r end
        end
        for _, c in ipairs({ f:GetChildren() }) do if not land and c:IsVisible() then Find(c) end end
    end
    Find(canvas)
    local function Clock(hour) local m = math.floor(hour * 60 + 0.5) % 1440 return ("%02d:%02d"):format(math.floor(m / 60), m % 60) end
    local function InSettings(text)
        local found = false
        local function Look(f)
            for _, r in ipairs({ f:GetRegions() }) do if r:IsObjectType("FontString") and r:IsVisible() and r:GetText() == text then found = true end end
            for _, c in ipairs({ f:GetChildren() }) do if c:IsVisible() then Look(c) end end
        end
        Look(canvas.settings.panel)
        return found
    end
    db.time, db.hour = "hour", 0
    canvas.settings:Refresh()
    Drive.Wait(3)
    local last, most, darkest, lightest = nil, 0, 9, 0
    for quarter = 0, 96 do
        local hour = quarter / 4
        db.hour = hour
        canvas.settings:Refresh()
        Drive.Wait(0.2)
        assert(bar.clock:GetText() == Clock(hour), ("at %.2f the bar says %s"):format(hour, bar.clock:GetText()))
        assert(InSettings(hour == 24 and "24:00" or Clock(hour)), ("at %.2f the settings don't say so"):format(hour))
        local r, g, b = land:GetVertexColor()
        local light = r + g + b
        if last then most = math.max(most, math.abs(light - last)) end
        last, darkest, lightest = light, math.min(darkest, light), math.max(lightest, light)
    end
    for _, odd in ipairs({ 21.995, 9.9999, 23.9999 }) do
        db.hour = odd
        canvas.settings:Refresh()
        Drive.Wait(0.1)
        assert(not InSettings(("%02d:60"):format(math.floor(odd))), "it says sixty minutes")
    end
    Testbed.Say("note", ("the land's light from %.2f to %.2f, at most %.3f in a quarter"):format(darkest, lightest, most))
    assert(most < 0.5, "the light leaps")
    Drive.Slash("/sm time cycle")
    Drive.Wait(1)
    local from = bar.clock:GetText()
    Drive.Wait(3)
    assert(bar.clock:GetText() ~= from, "the day doesn't go by")
    Drive.Slash("/sm time 25")
    assert(db.time == "cycle", "an hour there isn't is taken")
    Drive.Slash("/sm time server")
    Drive.Wait(0.3)
    assert(db.time == "server", "not the server's time")
end
