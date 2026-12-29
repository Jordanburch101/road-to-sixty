-- seconds: 60
-- unstopped
-- Smooth Map after the character (Camera.lua; --addon for it and its assets): with them all the time it goes along from Elwynn into
-- Westfall, a few times a second, and the game's map beneath with it; the wheel goes in on them; a drag stops it, Find me and time
-- bring it back. And the other ways of the wheel, and a map that doesn't glide.
return function(Drive, World)
    local db = SmoothMapDB
    World.Stand(0, -9750, 700, 1.6)
    db.fleet, db.flyers, db.birds, db.glow, db.hero = false, false, false, false, false
    assert(db.opens == "me" and db.follow == "idle", "not the defaults: " .. tostring(db.opens) .. ", " .. tostring(db.follow))
    db.follow = "always"
    Drive.Slash("/sm")
    Drive.Wait(1)
    SmoothMapCanvas.IsMouseOver = function() return false end
    local canvas = SmoothMapCanvas
    local map, relief = canvas.map, canvas.relief
    local function Off()
        local x, y, zoom = map:Look()
        local mx, my = relief:ToPicture(World.c, World.x, World.y)
        return math.max(math.abs(mx - x) * zoom / canvas:GetWidth(), math.abs(my - y) * zoom / canvas:GetHeight()), zoom
    end
    assert(Off() < 0.1, "it doesn't open on them")
    local from = WorldMapFrame:GetMapID()
    local last, moves, frames, most = 0, 0, 0, 0
    map.Stepped = function()
        local x = map:Look()
        frames, moves, last, most = frames + 1, moves + (x ~= last and 1 or 0), x, math.max(most, (Off()))
    end
    -- (a rider's pace three times over, to be across in time)
    World.Walk({ { -9900, 1300 } }, 45)
    Drive.Wait(2.5)
    Testbed.Say("note", "went along", frames .. " frames", moves .. " of them moved it", ("%.2f of the window off at most, %.3f in the end"):format(most, (Off())), from .. " to " .. WorldMapFrame:GetMapID())
    assert(moves > 5 and most < 0.3 and Off() < 0.02, "it doesn't stay with them")
    assert(from ~= 1436 and WorldMapFrame:GetMapID() == 1436, "the map beneath stays another's")
    map.Stepped = function() end
    SmoothMapCanvas.IsMouseOver = nil
    -- The wheel, at the window's corner: closer, and still on them.
    local _, before = Off()
    Drive.Move(canvas, 0.8, 0.8)
    Drive.Wheel(1) Drive.Wheel(1)
    Drive.Wait(1)
    local off, after = Off()
    assert(after > before * 1.5 and off < 0.05, ("the wheel: %.2f to %.2f, %.2f off"):format(before, after, off))
    -- Dragged away it stays, and comes back in its time, or by Find me.
    Drive.Move(canvas, 0.5, 0.5)
    Drive.Drag(-220, 0, 0.3)
    Drive.Wait(3)
    assert(Off() > 0.15, "dragged, and it goes back at once: " .. Off())
    map:LeftFor(40)
    Drive.Wait(2)
    assert(Off() < 0.02, "it doesn't come back: " .. Off())
    Drive.Drag(-220, 0, 0.3)
    Drive.Wait(1)
    map:FindMe()
    Drive.Wait(2)
    World.Walk({ { -9900, 1500 } }, 100)
    Drive.Wait(2)
    assert(Off() < 0.02, "after Find me it doesn't go along: " .. Off())
    -- Off: it stays wherever it is. And the wheel straight in.
    db.follow, db.wheel, db.glide, db.step = "off", "middle", 0, 10
    World.Walk({ { -9900, 1000 } }, 200)
    map:LeftFor(100)
    Drive.Wait(1)
    assert(Off() > 0.1, "off, and it follows")
    local x, y, zoom = map:Look()
    Drive.Move(canvas, 0.8, 0.8)
    Drive.Wheel(1)
    Drive.Wait(1)
    local x2, y2, zoom2 = map:Look()
    assert(math.abs(x2 - x) + math.abs(y2 - y) < 1 and math.abs(zoom2 / zoom - 1.875) < 0.01, ("in the middle: %.1f, %.1f, %.2f times"):format(x2 - x, y2 - y, zoom2 / zoom))
    db.wheel = "me"
    map:FindMe()
    Drive.Wait(1.5)
    Drive.Move(canvas, 0.8, 0.8)
    Drive.Wheel(1)
    Drive.Wait(1)
    assert(Off() < 0.03, "on me: " .. Off())
end
