-- seconds: 40
-- unstopped
-- Smooth Map's ways to open (Opening.lua; --addon for it and its assets): looked at elsewhere, closed, and opened again soon and
-- after a minute. A map opened for another zone shows that one whichever is chosen, and an open map left alone goes back to the
-- character only where that is on.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.fleet, SmoothMapDB.flyers, SmoothMapDB.birds, SmoothMapDB.glow = false, false, false, false
    Drive.Slash("/sm")
    Drive.Wait(1)
    local map, relief = SmoothMapCanvas.map, SmoothMapCanvas.relief
    local mx, my = relief:ToPicture(0, -9464, 62)
    local function Close() WorldMapFrame:Hide() Drive.Wait(0.2) end
    local function Shows()
        local x, y, zoom = map:Look()
        if math.abs(x - 28000) < 60 and math.abs(y - 9000) < 60 then return "left", zoom end
        if math.abs(x - mx) < 60 and math.abs(y - my) < 60 then return "me", zoom end
        return ("%d, %d"):format(x, y), zoom
    end
    local function Try(way, soon, late, near)
        for _, wait in ipairs({ 0, 60 }) do
            SmoothMapDB.opens = way
            map:Look(28000, 9000, 0.5)
            Drive.Wait(0.1)
            Close()
            SmoothMapDB.view.at = SmoothMapDB.view.at - wait
            Drive.Slash("/sm")
            Drive.Wait(0.4)
            local got, zoom = Shows()
            Testbed.Say("note", way, wait == 0 and "soon" or "a minute on", got, ("%.2f"):format(zoom))
            local want = wait == 0 and soon or late
            if want == "zone" then assert(got ~= "left" and math.abs(zoom - 0.5) > 0.05, way .. ": " .. got)
            else assert(got == want, way .. " after " .. wait .. ": " .. got) end
            assert((math.abs(zoom - 0.5) < 0.01) == near, way .. ": from as close by as " .. zoom)
        end
    end
    Try("auto", "left", "me", true)
    Try("me", "me", "me", false)
    Try("zoom", "me", "me", true)
    Try("zone", "zone", "zone", false)
    Try("always", "left", "left", true)
    Try("visible", "me", "me", true)
    -- Left alone.
    for _, back in ipairs({ false, true }) do
        SmoothMapDB.follow = back and "idle" or "off"
        map:Look(28000, 9000, 0.5)
        map:LeftFor(40)
        Drive.Wait(2)
        assert((Shows() == "me") == back, "left alone, with back " .. tostring(back) .. ": " .. Shows())
    end
end
