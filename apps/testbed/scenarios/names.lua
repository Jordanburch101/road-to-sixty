-- seconds: 30
-- The names on Smooth Map (--addon for it and its assets): lands and seas from far off, then zones, towns and small places, none
-- over another, each kind switched off by its setting. (The simulator holds few large pictures at once and makes the rest
-- coarser: with the ships and the weather on, the letters are blurred here, not in the game.)
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.fleet, SmoothMapDB.flyers, SmoothMapDB.whirl, SmoothMapDB.clouds, SmoothMapDB.mist, SmoothMapDB.water = false, false, 0, 0, 0, 0
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local map, names = SmoothMapCanvas.map, SmoothMapCanvas.names
    assert(#names.lands == 2 and #names.lands.seas == 4 and #names.zones > 45 and #names.towns == 74 and #names.places == 126, "not all of them")
    local kinds = {}
    for kind, list in pairs({ land = names.lands, sea = names.lands.seas }) do
        for _, d in ipairs(list) do for _, n in ipairs(d.lines) do kinds[n] = kind end end
    end
    for kind, list in pairs({ zone = names.zones, town = names.towns, place = names.places }) do for _, n in ipairs(list) do kinds[n] = kind end end
    local function At(x, y, zoom)
        map:Look(x, y, zoom)
        Drive.Wait(0.8)
        local many, all = { land = 0, sea = 0, zone = 0, town = 0, place = 0 }, {}
        for n in pairs(names.shown) do
            many[kinds[n]] = many[kinds[n]] + 1
            local cx, cy = n.art:GetCenter()
            all[#all + 1] = { cx, cy, n.long * n.size / 2, n.size * 0.45 }
            for i = 1, #all - 1 do
                local o, t = all[i], all[#all]
                assert(math.abs(o[1] - t[1]) >= o[3] + t[3] - 1 or math.abs(o[2] - t[2]) >= o[4] + t[4] - 1, "two lie on each other at " .. zoom)
            end
        end
        return many
    end
    local far = At(23000, 12000, 0.001)
    assert(far.land == 3 and far.sea >= 4 and far.zone + far.town + far.place == 0, "from far off")
    local mid = At(38800, 17000, 0.09)
    assert(mid.land == 0 and mid.zone >= 5 and mid.place == 0, "zones: " .. mid.zone)
    local town = At(38800, 17000, 0.3)
    assert(town.town >= 2 and town.place == 0, "towns: " .. town.town)
    local near = At(39700, 16700, 0.7)
    assert(near.place >= 1, "no small places from close by")
    SmoothMapDB.towns = false
    map:Refresh()
    local without = At(38800, 17000, 0.31)
    assert(without.town == 0 and without.zone > 0, "towns are still there when switched off")
    SmoothMapDB.towns, SmoothMapDB.names = true, false
    map:Refresh()
    without = At(38800, 17000, 0.3)
    assert(without.zone == 0 and without.town > 0, "zones are still there when switched off")
    SmoothMapDB.names = true
    At(38800, 17000, 0.22)
end
