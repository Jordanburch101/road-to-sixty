-- seconds: 40
-- unstopped
-- Smooth Map (with --addon for it and for Smooth Map Assets): the hour set by hand, the lights by night only, the water, an
-- open city, the settings, and a day passing. The picture is of the Burning Steppes by night.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    assert(WorldMapFrame:IsShown() and frame:IsVisible(), "the map is not shown")

    -- How many textures show whose file has this in its name.
    local function Shown(what)
        local n = 0
        local function Count(f)
            for _, region in ipairs({ f:GetRegions() }) do
                if region:IsObjectType("Texture") and region:IsVisible() and region:GetAlpha() > 0.01
                    and tostring(region:GetTexture()):find(what, 1, true) then n = n + 1 end
            end
            for _, child in ipairs({ f:GetChildren() }) do if child:IsVisible() then Count(child) end end
        end
        Count(frame)
        return n
    end
    Drive.Slash("/sm time 12")
    Drive.Wait(4)
    assert(SmoothMapDB.time == "hour" and SmoothMapDB.hour == 12, "the hour was not kept")
    assert(Shown("Tiles\\") > 0, "no land")
    assert(Shown("Living\\waves") > 0, "no waves on Elwynn's rivers")
    assert(Shown("Living\\mist") > 0, "no mist by Duskwood")
    assert(Shown("Living\\night") == 0, "lights by day")
    Drive.Click(SmoothMapCanvas.bar.cog)
    Drive.Click(Drive.Find("Light and weather"))
    Drive.Slash("/sm time 23")
    Drive.Wait(4)
    assert(SmoothMapDB.hour == 23 and Shown("Living\\night") > 0, "no lights by night")
    Drive.Click(Drive.Find("A day goes by"))
    assert(SmoothMapDB.time == "cycle", "the day does not pass")
    Drive.Wait(1)
    Drive.Click(SmoothMapCanvas.bar.cog)
    World.Stand(0, -7900, -1600, 0.6)
    Drive.Slash("/sm time 23")
    Drive.Click(SmoothMapCanvas.bar.find)
    Drive.Wait(3)               -- (the wheel would hold it up on its way)
    -- The arrow goes along when the view is set at once, not by a drag or the wheel.
    local map = frame.map
    local x, y, zoom = map:Look()
    map:Look(x + 400, y + 200, zoom * 0.7)
    Drive.Wait(1)
    local left, bottom = map:OnScreen(x, y)
    local cx, cy = map.arrow:GetCenter()
    local s = map.arrow:GetEffectiveScale()
    assert(math.abs(cx * s - left) + math.abs(cy * s - bottom) < 2, "the arrow stayed behind")
    map:Look(x, y, zoom)
    Drive.Move(frame, 0.5, 0.5)
    Drive.Wheel(-1)
    Drive.Wait(4)
    assert(Shown("Living\\molten") > 0, "no lava in the Burning Steppes")
end
