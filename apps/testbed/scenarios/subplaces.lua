-- seconds: 20
-- unstopped
-- The place in a zone under the pointer (Goldshire, in Elwynn) is named in Smooth Map's bar, before the zone, where the game says
-- the character has found it, and the zone alone where not (--addon for it and its assets). What the game says is pretended here.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local T = { found = { 87 }, names = C_Map.GetAreaInfo }
    Testbed.Say("note", "the simulator's own name of area 87: " .. tostring(C_Map.GetAreaInfo(87)))
    C_Map.GetAreaInfo = function(area) if area == 87 then return "Goldshire" elseif area == 12 then return "Elwynn Forest" end return T.names(area) end
    C_MapExplorationInfo.GetExploredAreaIDsAtPosition = function(map) if map == 1429 then return T.found end end
    Drive.Slash("/sm")
    Drive.Wait(1)
    SmoothMapCanvas.IsMouseOver = function() return true end
    local function Bar(x, y)
        local vx, vy, zoom = SmoothMapCanvas.map:Look()
        Drive.Move(SmoothMapCanvas, 0.5 + (x - vx) * zoom / SmoothMapCanvas:GetWidth(), 0.5 + (y - vy) * zoom / SmoothMapCanvas:GetHeight())
        Drive.Wait(0.3)
        local text = SmoothMapCanvas.bar.pointer:GetText() or ""
        Testbed.Say("note", "the bar: " .. text)
        return text
    end
    SmoothMapCanvas.map:Look(39750, 17100, 0.17)
    Drive.Wait(0.5)
    assert(Bar(40000, 17450):find("^Goldshire, Elwynn Forest"), "the place isn't named")
    T.found = { 12 }
    assert(Bar(40040, 17480):find("^Elwynn Forest"), "the zone is named twice")
    T.found = nil
    assert(Bar(40000, 17450):find("^Elwynn Forest"), "a place not found yet is named")
end
