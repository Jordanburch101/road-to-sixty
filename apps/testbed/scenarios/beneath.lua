-- seconds: 45
-- unstopped
-- Which of the game's maps lies beneath Smooth Map (--addon for it and its assets), as what other addons show goes by that: the
-- zone pointed at, also after a rim the game takes for another's; the zone round a city that is too small to go to. And a city's
-- light doesn't flash as one goes from one of its open quarters to the next, or off it.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.fleet, SmoothMapDB.flyers, SmoothMapDB.birds = false, false, false
    Drive.Slash("/sm") Drive.Slash("/sm time 23")
    Drive.Wait(1)
    SmoothMapCanvas.IsMouseOver = function() return true end
    local canvas = SmoothMapCanvas
    local map, glow, places, relief = canvas.map, canvas.glow, canvas.places, canvas.relief
    local function Point(x, y)
        local vx, vy, zoom = map:Look()
        Drive.Move(canvas, 0.5 + (x - vx) * zoom / canvas:GetWidth(), 0.5 + (y - vy) * zoom / canvas:GetHeight())
    end
    -- A spot of Westfall's by its look that the game has in Elwynn, and one that is Westfall's to both.
    local rim, deep
    for x = -9000, -11500, -25 do
        for y = 2500, -1500, -25 do
            local _, at = C_Map.GetMapPosFromWorldPos(0, CreateVector2D(x, y), 1415)
            local own = C_Map.GetMapInfoAtPosition(1415, at.x, at.y)
            if glow:At(0, x, y) == 1436 and own then
                if own.mapID == 1429 then rim = rim or { x, y } elseif own.mapID == 1436 then deep = deep or { x, y } end
            end
        end
    end
    local rx, ry = relief:ToPicture(0, rim[1], rim[2])
    local dx, dy = relief:ToPicture(0, deep[1], deep[2])
    C_Map.OpenWorldMap(1429)
    Drive.Wait(1)
    map:Look((rx + dx) / 2, (ry + dy) / 2, 0.25)
    Point(rx, ry)
    Drive.Wait(1.5)
    assert(WorldMapFrame:GetMapID() == 1429, "at the rim the map there is left, for " .. WorldMapFrame:GetMapID())
    Point(dx, dy)
    Drive.Wait(2.5)
    assert(WorldMapFrame:GetMapID() == 1436, "deep in Westfall it is still " .. WorldMapFrame:GetMapID())
    -- All of a zone in view, and the pointer on its city.
    for _, city in ipairs({ { 0, -4860, -1100, 1426, 1455 }, { 1, -1270, 80, 1412, 1456 } }) do
        C_Map.OpenWorldMap(city[4])
        Drive.Wait(2.5)
        local px, py = relief:ToPicture(city[1], city[2], city[3])
        Point(px, py)
        Drive.Wait(1.5)
        assert(map:Zone(px, py) == city[5], "the city isn't itself: " .. map:Zone(px, py))
        assert(WorldMapFrame:GetMapID() == city[4], "pointing at a city leaves its zone for " .. WorldMapFrame:GetMapID())
    end
    -- From one open quarter to the next, and off.
    local a, b = places:Find("stormwind-cathedral"), places:Find("stormwind-trade")
    map:Look((a.x + a.w / 2 + b.x + b.w / 2) / 2, (a.y + a.h / 2 + b.y + b.h / 2) / 2, 0.45)
    Drive.Wait(1)
    Point(a.x + a.w / 2, a.y + a.h / 2)
    Drive.Wait(5)
    assert(places:Share(a.id) == 1, "the quarter didn't open")
    local most = 0
    map.Stepped = function()
        for _, l in ipairs(glow.lights) do
            if l.map == 1453 and places:Opened(1453) > 0.8 then most = math.max(most, l.passes[1].shown or 0) end
        end
    end
    Point(b.x + b.w / 2, b.y + b.h / 2)
    Drive.Wait(1)
    assert(most < 0.1, ("the city lights up over its open halls: %.2f"):format(most))
    map.Stepped = function() end
end
