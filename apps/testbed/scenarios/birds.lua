-- seconds: 40
-- unstopped
-- The gulls on Smooth Map (with --addon for it and for Smooth Map Assets): over Stormwind's harbour and in a flock over the city, none
-- from far off nor anywhere else, and each where its round takes it. The picture is of the harbour.
return function(Drive, World)
    World.Stand(0, -8900, 560, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, birds = frame.map, frame.birds
    if not birds.data then return Testbed.Say("note", "no birds: these assets are from before 1.0.2") end
    local function Shown()
        local n = 0
        for _, one in ipairs(birds.all) do if one.art:IsShown() then n = n + 1 end end
        return n
    end
    local function At(x, y, zoom, many, what)
        map:Look(x, y, zoom)
        Drive.Wait(1)
        assert(Shown() == many, Shown() .. " birds " .. what)
    end
    At(38500, 16690, 0.1, 0, "from far off")
    At(38500, 16690, 0.45, 29, "over the city")
    At(38112, 18646, 1, 0, "over Westfall")
    -- (a round ends where it began)
    local x1, y1 = birds.Middle(0.9999)
    local x2, y2 = birds.Middle(1)
    assert(math.abs(x1 - x2) + math.abs(y1 - y2) < 0.1, "a round has a jump in it")
    At(38110, 16650, 1.6, 29, "over the harbour")
    local one = birds.all[1]
    local x, y = one.art:GetCenter()
    Drive.Wait(0.5)
    local x3, y3 = one.art:GetCenter()
    assert(x ~= x3 or y ~= y3, "a gull hangs still")
end
