-- seconds: 40
-- unstopped
-- What flies keeps off the fog of war's paper (#373; --addon for Smooth Map and assets with the fog): over Onyxia's lair with
-- all of it uncovered she shows; with all of it under paper (/sm fog all) every creature in view fades out.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, flyers = frame.map, frame.flyers
    local function Count()
        local on, veiled = 0, 0
        for _, one in ipairs(flyers.all) do
            if one.on then
                on = on + 1
                if (one.veiled or 1) < 0.05 then veiled = veiled + 1 end
            end
        end
        return on, veiled
    end
    for _, one in ipairs(flyers.all) do
        local p = flyers.Where(one, flyers.ahead + GetTime())
        if p.coat == "onyxia" then
            local look = map.Look
            look(map, (p.left + p.right) / 2, (p.top + p.bottom) / 2, 0.6)
            break
        end
    end
    Drive.Wait(1.5)
    Drive.Slash("/sm fog none")
    Drive.Wait(1)
    local on, veiled = Count()
    Testbed.Say("note", ("all uncovered: %d in view, %d faded"):format(on, veiled))
    assert(on > 0 and veiled == 0, "with nothing hidden a creature faded")
    Drive.Slash("/sm fog all")
    Drive.Wait(1.5)
    on, veiled = Count()
    Testbed.Say("note", ("all under paper: %d in view, %d faded"):format(on, veiled))
    assert(on > 0 and veiled == on, "a creature shows over the paper")
end
