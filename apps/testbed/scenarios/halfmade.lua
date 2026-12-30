-- seconds: 25
-- unstopped
-- Smooth Map can't be made (--addon for it and its assets), as where the game stops a script that takes too long in a fight: the
-- game's own map is there, now and the next time, and it is told once.
return function(Drive, World)
    local handler, told = geterrorhandler(), 0
    seterrorhandler(function(why)
        if not tostring(why):find("on purpose", 1, true) then return handler(why) end
        told = told + 1
    end)
    World.Stand(0, -9464, 62, 0.6)
    local levels = WorldMapFrame.GetPinFrameLevelsManager
    WorldMapFrame.GetPinFrameLevelsManager = function(...)
        if SmoothMapCanvas and debugstack():find("SmoothMap") then error("on purpose") end
        return levels(...)
    end
    for round = 1, 3 do
        Drive.Slash("/sm")
        Drive.Wait(1)
        assert(WorldMapFrame:IsVisible(), "no map at all, round " .. round)
        assert(not (SmoothMapCanvas and SmoothMapCanvas:IsVisible()), "half a map is up, round " .. round)
        WorldMapFrame:Hide()
        Drive.Wait(0.3)
    end
    Drive.Slash("/sm off") Drive.Slash("/sm on") Drive.Slash("/sm report")
    assert(told == 1, "told " .. told .. " times")
    Drive.Slash("/sm")
    Drive.Wait(0.5)
    seterrorhandler(handler)
end
