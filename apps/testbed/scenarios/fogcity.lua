-- seconds: 30
-- unstopped
-- A city open on Smooth Map lies over the fog of war's paper (--addon for it and assets with the fog): Ironforge, whose mountain is
-- of two parts of Dun Morogh, with the character in it and the smaller part not found yet, as Jordan saw it cut off. With all land
-- found it is where it always is; and pointed at with none of it found it stays under the paper. The picture is the first.
return function(Drive, World)
    local T = { found = { 8061347 } }
    C_MapExplorationInfo.GetExploredMapTextures = function(map)
        local list = {}
        for _, file in ipairs(map == 1426 and T.found or {}) do list[#list + 1] = { fileDataIDs = { file } } end
        return list
    end
    World.Stand(0, -4860, -1100, 0.6)
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local canvas = assert(SmoothMapCanvas, "the map did not open")
    local places, map, fog = canvas.places, canvas.map, canvas.fog
    T.over = false
    canvas.IsMouseOver = function() return T.over end
    local city
    for _, p in ipairs(places.list) do if p.id == "ironhill" then city = p end end
    assert(city, "no Ironforge among the places")
    local function Look() map:Look(city.x + city.w / 2, city.y + city.h / 2, 0.55) end
    local function Paper() return next(fog.shown).tex:GetParent():GetFrameLevel() end
    local function Set(found)
        T.found = found
        WorldMapFrame:Hide()
        Drive.Wait(0.2)
        Drive.Slash("/sm")
        Drive.Wait(0.5)
        Look()
        Drive.Wait(4.5)
    end
    -- None of it found, and only pointed at from elsewhere: under the paper.
    World.Stand(0, -9464, 62, 0.6)
    Set({})
    T.over = true
    Drive.Move(canvas, 0.5, 0.5)
    Drive.Wait(3)
    assert(places.pointed.place == city and not places.pointed.raised, "not found yet, it shows over the paper")
    T.over = false
    -- In it, one part found and the other not: over the paper.
    World.Stand(0, -4860, -1100, 0.6)
    Set({ 8061347 })
    Drive.Slash("/sm fog none")
    Drive.Wait(0.5)
    Testbed.Say("note", "with all of it found: level " .. places.under.art:GetFrameLevel())
    assert(places.under.place == city and not places.under.raised, "with no paper near it, it is lifted")
    Drive.Slash("/sm fog")
    Drive.Wait(0.5)
    Look()
    Drive.Wait(1)
    local under = places.under
    Testbed.Say("note", ("with a part of it paper: the city at %d, the paper at %d, the names at %d"):format(under.art:GetFrameLevel(), Paper(), canvas.names.below and canvas.names.below:GetParent():GetFrameLevel() or 0))
    assert(under.place == city and under.raised and under.art:GetFrameLevel() > Paper(), "the paper lies over the city")
end
