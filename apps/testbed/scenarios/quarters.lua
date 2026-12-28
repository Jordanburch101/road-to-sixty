-- seconds: 40
-- unstopped
-- Stormwind on Smooth Map (with --addon for it and for Smooth Map Assets) opens a quarter at a time: the one the character
-- stands in, and beside it the one pointed at, each in its own outline. The picture is of the keep, stood in, and the
-- Cathedral, pointed at.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, places = frame.map, frame.places
    local over = false
    frame.IsMouseOver = function() return over end
    local function Open()
        local open = {}
        for _, p in ipairs(places.list) do if places:Share(p.id) > 0.99 then open[#open + 1] = p.id end end
        table.sort(open)
        return table.concat(open, " ")
    end
    local count = 0
    for _, p in ipairs(places.list) do if p.town == 1453 then count = count + 1 end end
    assert(count == 8, "Stormwind has " .. count .. " quarters")
    for _, step in ipairs({ { -8830, 620, "trade" }, { -8512, 862, "cathedral" }, { -8443, 331, "keep" } }) do
        World.Stand(0, step[1], step[2], 0.6)
        local place = places:Find("stormwind-" .. step[3])
        map:Look(place.x + place.w / 2, place.y + place.h / 2, 0.9)
        Drive.Wait(3.5)
        assert(Open() == "stormwind-" .. step[3], "in the " .. step[3] .. " there is open: " .. Open())
    end
    local near = places:Find("stormwind-cathedral")
    map:Look(near.x + near.w * 0.45, near.y + near.h * 0.5, 0.9)
    Drive.Wait(0.5)
    Drive.Move(frame, 0.5, 0.5)
    over = true
    Drive.Wait(3)
    assert(Open() == "stormwind-cathedral stormwind-keep", "pointed at the Cathedral, there is open: " .. Open())
end
