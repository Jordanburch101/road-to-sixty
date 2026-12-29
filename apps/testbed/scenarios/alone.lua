-- seconds: 90
-- unstopped
-- Smooth Map left alone (with --addon for it and for Smooth Map Assets): after 30 seconds it goes back to the character, at the zoom it
-- had, and after them as they walk on; not while it is used.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.follow = "idle"
    Drive.Slash("/sm")
    Drive.Wait(1)
    local map = assert(SmoothMapCanvas, "the map did not open").map
    IsMouseOver = nil
    map:FindMe()
    Drive.Wait(3)
    local hx, hy = map:Look()
    map:Look(hx + 900, hy - 500, 0.8)
    Drive.Wait(20)
    local x, y, zoom = map:Look()
    assert(math.abs(x - hx - 900) < 1, "it went back too soon")
    -- Used again: it waits from then on.
    map:Look(hx + 700, hy - 500, 0.8)
    Drive.Wait(20)
    x = map:Look()
    assert(math.abs(x - hx - 700) < 1, "it did not wait anew")
    Drive.Wait(14)
    x, y, zoom = map:Look()
    assert(math.abs(x - hx) < 3 and math.abs(y - hy) < 3 and math.abs(zoom - 0.8) < 0.01, ("it is at %.0f %.0f, %.2f, not over the character at %.0f %.0f"):format(x, y, zoom, hx, hy))
    -- They walk on, further than a little: it goes after them.
    World.Stand(0, -9464, -600, 0.6)
    Drive.Wait(4)
    local x2 = map:Look()
    assert(math.abs(x2 - x) > 300, "it stays behind")
end
