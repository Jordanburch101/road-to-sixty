-- seconds: 80
-- unstopped
-- Smooth Map left alone while it shows the whole world (with --addon for it and for Smooth Map Assets): the character can't be in the
-- middle of that, so after 30 seconds it goes to their zone, and arrives. And one sent past the picture's edge arrives there.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.follow = "idle"
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = assert(SmoothMapCanvas, "the map did not open")
    local map = canvas.map
    map:FindMe()
    Drive.Wait(3)
    local hx, hy = map:Look()
    map:GoTo(0, 0)
    Drive.Wait(4)
    assert(select(4, map:Look()), "sent to the picture's corner it never arrives")
    Drive.Move(canvas)
    Drive.Wheel(-24)
    Drive.Wait(20)
    local _, _, far = map:Look()
    assert(far < 0.03, "it went back too soon")
    -- (a mouse at rest stirs)
    Drive.Move(canvas, 0.5 + 1 / canvas:GetWidth())
    Drive.Wait(16)
    local x, y, zoom, there = map:Look()
    assert(math.abs(x - hx) < 3 and math.abs(y - hy) < 3 and zoom > 0.1 and zoom < 0.6 and there,
        ("it is at %.0f %.0f, %.3f, not over the character at %.0f %.0f"):format(x, y, zoom, hx, hy))
end
