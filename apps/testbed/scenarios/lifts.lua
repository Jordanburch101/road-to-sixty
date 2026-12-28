-- seconds: 45
-- unstopped
-- The lifts on Smooth Map (--addon for it and its assets): eight cars, each up and down once in its round without a leap, one of a
-- tower's two up while the other is down, drawn only where they can be made out. The picture is of Freewind Post's half way.
return function(Drive, World)
    World.Stand(1, -5420, -2440, 0.6)
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local lifts, map, fleet = SmoothMapCanvas.lifts, SmoothMapCanvas.map, SmoothMapCanvas.fleet
    local data = SmoothMapAssets.lifts
    assert(#data == 8, "not eight cars")
    for n, d in ipairs(data) do
        local last, low, high = lifts.At(d.steps, 0), 1, 0
        for t = 0, data.round, 0.1 do
            local up = lifts.At(d.steps, t)
            assert(math.abs(up - last) < 0.03, ("car %d leaps at %.1f"):format(n, t))
            last, low, high = up, math.min(low, up), math.max(high, up)
        end
        assert(low == 0 and high == 1 and math.abs(last - lifts.At(d.steps, 0)) < 0.02, "car " .. n .. " does not get all the way")
    end
    for n = 1, 7, 2 do
        assert(lifts.At(data[n].steps, 2) + lifts.At(data[n + 1].steps, 2) == 1, "both cars of a tower are at one end")
    end
    map:Look(17000, 16500, 0.1)
    Drive.Wait(0.5)
    assert(not next(lifts.cars), "drawn from far off, where they can't be seen")
    for n = 1, 8, 2 do
        map:Look(data[n].x, data[n].y - data[n].up / 2, 2)
        Drive.Wait(0.6)
        assert(lifts.cars[n].art:IsVisible() and lifts.cars[n + 1].art:IsVisible(), "no cars at tower " .. n)
        local a = lifts.cars[n].up
        Drive.Wait(1)
        Testbed.Say("note", ("tower %d: %.2f, then %.2f"):format((n + 1) / 2, a, lifts.cars[n].up))
    end
    SmoothMapDB.fleet = false
    map:Refresh() Drive.Wait(0.3)
    assert(not lifts.cars[8].art:IsShown(), "still there when switched off")
    SmoothMapDB.fleet = true
    map:Look(18785, 18070, 3)
    -- (held half way for the picture)
    local draw = lifts.Draw
    lifts.Draw = function(self, ...) fleet.now = 9.5 return draw(self, ...) end
    Drive.Wait(1)
end
