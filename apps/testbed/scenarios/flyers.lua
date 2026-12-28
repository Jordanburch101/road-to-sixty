-- seconds: 40
-- unstopped
-- What flies on Smooth Map (with --addon for it and for Smooth Map Assets): as many as there should be, each on its path; Onyxia
-- over her lair and the devilsaws in Un'Goro; and a skyship on its mist by night, which the picture shows.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, flyers, fleet = frame.map, frame.flyers, frame.fleet
    assert(flyers.all and #flyers.all == 26, "not as many as there should be")
    local kinds, aloft = {}, 0
    for _, one in ipairs(flyers.all) do
        local p, far, there = flyers.Where(one, flyers.ahead + GetTime())
        kinds[p.coat] = (kinds[p.coat] or 0) + 1
        assert(far >= 0 and far <= p.long, "one is off its path")
        if there > 0 then aloft = aloft + 1 end
    end
    assert(aloft > 15 and kinds.onyxia == 1 and kinds.nefarian == 1 and kinds.devilsaw == 2, "too few in the air")
    local function Seen(coat)
        for _, one in ipairs(flyers.all) do
            local p = flyers.Where(one, flyers.ahead + GetTime())
            if p.coat == coat and one.on then return one end
        end
    end
    local function Over(coat)
        for _, one in ipairs(flyers.all) do
            local p = flyers.Where(one, flyers.ahead + GetTime())
            if p.coat == coat then map:Look((p.left + p.right) / 2, (p.top + p.bottom) / 2, 0.6) return Drive.Wait(1.5) end
        end
    end
    Over("onyxia")
    assert(Seen("onyxia"), "no Onyxia")
    Over("devilsaw")
    assert(Seen("devilsaw"), "no devilsaw")
    Testbed.Say("note", frame.models.off and "our pictures: the models can't be shown here" or "the game's models (which the simulator doesn't draw)")
    Drive.Slash("/sm time 23")
    for _, r in ipairs(fleet.routes) do
        if r.kind == "skyblue" then
            for _ = 1, 3 do
                local x, y = fleet:Where(r, (fleet.now + r.first) % r.round)
                map:Look(x, y, 2)
                Drive.Wait(1)
            end
            assert(r.ship:IsVisible() and r.ship.wisps, "no skyship")
        end
    end
end
