-- seconds: 32
-- unstopped
-- Smooth Map with the real RXPGuides (--addon for it, Smooth Map and its assets): a guide's pins and lines lie where the
-- guide's own coordinates are. See addons.lua.
return function(Drive, World)
    assert(SlashCmdList.SMOOTHMAP and RXP, "give Smooth Map and RXPGuides with --addon")
    World.Stand(0, -10650, 1050, 0.6)
    Drive.Wait(3)
    -- (a guide of our own, in its form: three places, and a line about one)
    local guide, why = RXP.ParseGuide([[
#group Test
#name 1-60 Test
#version 1
step
.goto Westfall,56.3,47.5
>>Go there
step
.goto Westfall,42.9,69.8
>>And there
step
.goto Westfall,30.0,86.0
.line Westfall,40.1,30.2,52.7,34.6
>>And there
]])
    assert(guide and RXP.AddGuide(guide), why or "the guide was not taken")
    RXP:LoadGuide(guide)
    RXP.settings.profile.numMapPins = 20
    Drive.Wait(3)
    Testbed.Land.Go(Drive, 1436)
    if RXP.UpdateMap then RXP.UpdateMap(true) end
    Drive.Wait(1.5)
    local land = Testbed.Land.Now(SmoothMapCanvas)
    local flat = WorldMapFrame:GetCanvas()
    local function Off(what, frame, dx, dy, map, x, y)
        local s, cx, cy = frame:GetEffectiveScale(), frame:GetCenter()
        local ex, ey = land(map, x, y)
        local off = math.sqrt(((cx + dx) * s - ex) ^ 2 + ((cy + dy) * s - ey) ^ 2)
        if off > 2 then Testbed.Say("failed", what, ("%.1f px off at %d %.1f %.1f"):format(off, map, x * 100, y * 100)) end
        return off
    end
    local HBD, HBDPins = LibStub("HereBeDragons-2.0"), LibStub("HereBeDragons-Pins-2.0")
    local pins, lines, most = 0, 0, 0
    for icon, data in pairs(HBDPins.worldmapPins) do
        local x, y = HBD:GetZoneCoordinatesFromWorld(data.x, data.y, 1436, true)
        if icon:IsVisible() and x and x > 0 and x < 1 and y > 0 and y < 1 then
            pins, most = pins + 1, math.max(most, Off("a pin", icon, 0, 0, 1436, x, y))
        end
    end
    for _, f in ipairs({ flat:GetChildren() }) do
        local d = f.lineData
        if d and f:IsVisible() and d.zone == 1436 then
            local _, a, ax, ay = f.line:GetStartPoint()
            local _, b, bx, by = f.line:GetEndPoint()
            lines = lines + 1
            most = math.max(most, Off("a line's start", a, ax, ay, 1436, d.sX / 100, d.sY / 100), Off("a line's end", b, bx, by, 1436, d.fX / 100, d.fY / 100))
        end
    end
    Testbed.Say("note", pins .. " pins", lines .. " lines", ("furthest off %.1f px"):format(most))
    assert(pins > 0 and lines > 0, "the guide has no pins or no line on the map")
end
