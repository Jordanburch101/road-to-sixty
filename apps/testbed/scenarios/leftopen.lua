-- seconds: 290
-- unstopped
-- Smooth Map left open for some minutes, by a harbour and then over all of the world (--addon for it and its assets): what moves goes
-- on moving, and neither frames nor memory pile up.
return function(Drive, World)
    World.Stand(0, -8850, 640, 1.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map = canvas.map
    local function Count()
        local frames, regions = 0, 0
        local function Look(f)
            frames, regions = frames + 1, regions + f:GetNumRegions()
            for _, c in ipairs({ f:GetChildren() }) do Look(c) end
        end
        Look(canvas)
        collectgarbage() collectgarbage()
        return frames, regions, collectgarbage("count")
    end
    for _, v in ipairs({ { 0.3, "by the harbour" }, { 0.02, "all of the world" } }) do
        local x, y = map:Look()
        map:Look(x, y, v[1])
        Drive.Wait(15)
        local f1, r1, m1 = Count()
        local seen = {}
        for i = 1, 5 do
            Drive.Wait(20)
            local f, r, m = Count()
            seen[i] = ("%d/%d/%.0f"):format(f, r, m)
        end
        local f2, r2, m2 = Count()
        Testbed.Say("note", v[2] .. ": frames, pictures, kB", ("%d/%d/%.0f"):format(f1, r1, m1), "then every 20 s", table.concat(seen, " "))
        assert(f2 - f1 < 15 and r2 - r1 < 300 and m2 - m1 < 700, v[2] .. ": it piles up")
        local x2, y2 = map:Look()
        assert(x2 == x or v[1] < 0.1, "it moved by itself")
    end
end
