-- seconds: 20
-- unstopped
-- Smooth Map's boat stops in the towns with several piers (--addon for it and its assets): each pier has an icon that says where
-- its own boat goes, and from so far off that they would lie over each other there is one for the town. The picture is of
-- Menethil Harbor.
return function(Drive, World)
    World.Stand(0, -3800, -700, 0.6)
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(2)
    local fleet, map = SmoothMapCanvas.fleet, SmoothMapCanvas.map
    assert(#fleet.routes == 12, "not all twelve routes: " .. #fleet.routes)
    local function Says(button)
        button:GetScript("OnEnter")(button)
        local lines = {}
        for i = 2, GameTooltip:NumLines() - 1 do lines[#lines + 1] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
        button:GetScript("OnLeave")(button)
        return table.concat(lines, " | ")
    end
    local function Seen(name)
        local out = {}
        for _, p in ipairs(fleet.places) do
            if p.name == name and p.button:IsVisible() then out[#out + 1] = Says(p.button) end
        end
        table.sort(out)
        return out
    end
    for _, town in ipairs({
        { "Auberdine", 15580, 8720, { "Boat to Menethil Harbor, then Southshore", "Boat to Rut'theran Village", "Boat to Stormwind Harbor" } },
        { "Menethil Harbor", 39980, 13060, { "Boat to Southshore, then Auberdine", "Boat to Theramore" } },
    }) do
        local name, x, y, want = unpack(town)
        map:Look(x, y, 0.02)
        Drive.Wait(0.3)
        local far = Seen(name)
        assert(#far == 1, ("%d icons at %s from far off"):format(#far, name))
        for _, line in ipairs(want) do assert(far[1]:find(line, 1, true), ("from far off %s says only: %s"):format(name, far[1])) end
        map:Look(x, y, 0.8)
        Drive.Wait(0.3)
        local near = Seen(name)
        assert(table.concat(near, " / ") == table.concat(want, " / "), ("at %s from close by: %s"):format(name, table.concat(near, " / ")))
    end
    Drive.Wait(1)
end
