-- seconds: 40
-- unstopped
-- The birds on Smooth Map (with --addon for it and for Smooth Map Assets): gulls over Stormwind's harbour and the flock over the
-- city, never too many, none from far off, and each where its round takes it. The picture is of the harbour.
return function(Drive, World)
    World.Stand(0, -8900, 560, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, birds = frame.map, frame.birds
    if not birds.data then return Testbed.Say("note", "no birds: these assets are from before 1.0.2") end
    local function Shown()
        local n, gulls = 0, 0
        for _, one in ipairs(birds.all) do
            if one.on then n, gulls = n + 1, gulls + (one.kind == 1 and 1 or 0) end
        end
        return n, gulls
    end
    map:Look(38500, 16690, 0.1)
    Drive.Wait(1)
    assert(Shown() == 0, "birds from far off")
    map:Look(38500, 16690, 0.45)
    Drive.Wait(1)
    local n = Shown()
    assert(n > 20 and n <= 153, n .. " birds in a wide view")
    -- (a round ends where it began)
    local x1, y1 = birds.Middle(0.9999)
    local x2, y2 = birds.Middle(1)
    assert(math.abs(x1 - x2) + math.abs(y1 - y2) < 0.1, "a round has a jump in it")
    map:Look(38110, 16650, 1.6)
    Drive.Wait(1)
    local _, gulls = Shown()
    assert(gulls >= 12, "only " .. gulls .. " gulls over the harbour")
    local one = birds.all[1]
    local x, y = one.art:GetCenter()
    Drive.Wait(0.5)
    local x3, y3 = one.art:GetCenter()
    assert(x ~= x3 or y ~= y3, "a gull hangs still")
    Testbed.Say("note", n .. " birds in the wide view, " .. gulls .. " gulls over the harbour")
end
