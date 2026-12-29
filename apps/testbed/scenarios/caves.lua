-- seconds: 60
-- unstopped
-- Smooth Map's places (with --addon for it and for Smooth Map Assets): a cave opens by itself while the character is in it,
-- with the arrow on its floor, and not while they stand on the hill over it; one pointed at opens beside it. The picture is of
-- a cave half open, the light on its way through.
return function(Drive, World)
    local indoors = false
    IsIndoors = function() return indoors end
    IsOutdoors = function() return not indoors end
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, places = frame.map, frame.places
    -- (the simulator's own mouse is elsewhere)
    local over = false
    frame.IsMouseOver = function() return over end
    assert(places.list and #places.list > 300, "no places")

    -- The largest cave with floors on the Eastern Kingdoms (they lie east on the picture), and the middle of one of its floors, in the world.
    local function Find(name)
        for _, p in ipairs(places.list) do if p.name == name and p.floors then return p end end
        error("no " .. name)
    end
    local function In(p)
        local f, best = p.floors, nil
        places:FloorsOf(p)
        local cells = {}
        for cell in pairs(p.known) do cells[#cells + 1] = cell end
        table.sort(cells)
        best = cells[math.floor(#cells / 2)]
        local col, row = f[1] + best % f[3] + 0.5, f[2] + math.floor(best / f[3]) + 0.5
        local land = SmoothMapAssets.maps[0]
        return (32 + land.dy + 6 - row / 128) * 1600 / 3, (32 + land.dx + 17 - col / 128) * 1600 / 3
    end
    local cave = Find("Fargodeep Mine")
    local x, y = In(cave)
    World.Stand(0, x, y, 0.6)
    map:Look(cave.x + cave.w / 2, cave.y + cave.h / 2, 3)
    Drive.Wait(2)
    assert(places:Share(cave.id) == 0, "it opened to one on the hill over it")
    local _, high = map.arrow:GetCenter()
    indoors = true
    Drive.Wait(4)
    assert(places:Share(cave.id) == 1, "it did not open to one inside: " .. places:Share(cave.id))
    local _, low = map.arrow:GetCenter()
    assert(low < high - 5, "the arrow is not on its floor")
    -- Opened in there, the map is close to it.
    -- (closed and opened, not asked for again: the simulator, whose zones are boxes, has the mine in Duskwood, and would go there)
    WorldMapFrame:Hide()
    Drive.Wait(0.5)
    Drive.Slash("/sm")
    Drive.Wait(3)
    local vx, vy, zoom = map:Look()
    assert(math.abs(vx - cave.x - cave.w / 2) < cave.w and zoom > 1.5, "the map did not open on the cave")
    indoors = false
    Drive.Wait(4)            -- (for a moment one is still taken to be in it)
    assert(places:Share(cave.id) == 0, "it stayed open")
    -- In a city, by the game's own map: outdoors too.
    for id, at in pairs({ ironhill = { 0, -4900, -1000 }, ["stormwind-trade"] = { 0, -8830, 620 } }) do
        local city = places:Find(id)
        World.Stand(at[1], at[2], at[3], 0.6)
        map:Look(city.x + city.w / 2, city.y + city.h / 2, 0.6)
        Drive.Wait(3.5)
        assert(places:Share(id) == 1, id .. " did not open to one in it")
    end
    -- Pointed at, by night, and left half open for the picture.
    Drive.Slash("/sm time 23")
    World.Stand(0, -8900, 100, 0.6)
    map:Look(cave.x + cave.w / 2, cave.y + cave.h / 2, 3)
    Drive.Wait(4)
    Drive.Move(frame, 0.5, 0.5)
    over = true
    for _ = 1, 200 do
        Drive.Wait(0.02)
        if places:Share(cave.id) > 0.5 then break end
    end
    assert(places:Share(cave.id) > 0.4, "it did not open under the pointer")
end
