-- seconds: 45
-- unstopped
-- Smooth Map where the land isn't what one stands on (--addon for it and its assets): on Zephras Isle's docks, a rope bridge of
-- Thousand Needles, Thandol Span and a bridge in Azshara the character is on the planks, and a map pin put there by a click comes
-- where the click was, at that place in the world; who came along the canyon's floor is under the bridge. The heights are read
-- from the game's models by hand, not from the addon's table. The picture is of the docks.
return function(Drive, World)
    World.Stand(2991, 1952, 906.3, 0.6)
    local way
    C_Map.CanSetUserWaypointOnMap = function() return true end
    C_Map.SetUserWaypoint = function(point) way = point A_Admin.FireEvent("USER_WAYPOINT_UPDATED") return true end
    C_Map.GetUserWaypoint = function() return way end
    C_Map.ClearUserWaypoint = function() way = nil end
    C_Map.GetUserWaypointPositionForMap = function() end
    C_SuperTrack.SetSuperTrackedUserWaypoint = function() end
    C_SuperTrack.IsSuperTrackingUserWaypoint = function() return false end
    local held = false
    IsControlKeyDown = function() return held end
    IsModifierKeyDown = function() return held end

    local map
    local function Look(name, zone, c, x, y, high, from)
        World.Stand(c, x, y, 0.6)
        Testbed.Land.Go(Drive, zone)
        map = SmoothMapCanvas.map
        SmoothMapCanvas.IsMouseOver = function() return true end
        if from then
            World.Stand(c, from[1], from[2], 0.6)
            Drive.Wait(0.5)
            World.Stand(c, x, y, 0.6)
        end
        Drive.Wait(0.5)
        local _, at = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(x, y), zone)
        -- (close to it, so that a yard is a pixel or more)
        local A, YARDS, COS, SIN = SmoothMapAssets.maps[c], 1600 / 3, math.cos(math.rad(35)), math.sin(math.rad(35))
        map:GoTo((32 - y / YARDS + A.dx + 17) * 512, (32 - x / YARDS + A.dy + 6) * 512 * COS - high * SIN * 512 / YARDS, 1.5)
        Drive.Wait(1.5)
        local px, py = Testbed.Land.Now(SmoothMapCanvas)(zone, at.x, at.y, high)
        local s = map.arrow:GetEffectiveScale()
        local ax, ay = map.arrow:GetCenter()
        local off = math.sqrt((ax * s - px) ^ 2 + (ay * s - py) ^ 2)
        Testbed.Say("note", name, ("the character %.1f px off"):format(off))
        if off > 4 then Testbed.Say("failed", name, "the character isn't where they stand") end
        if from then return end
        way = nil
        local e, left, top = SmoothMapCanvas:GetEffectiveScale(), SmoothMapCanvas:GetLeft(), SmoothMapCanvas:GetTop()
        Drive.Move(SmoothMapCanvas, (px / e - left) / SmoothMapCanvas:GetWidth(), (top - py / e) / SmoothMapCanvas:GetHeight())
        Drive.Wait(0.2)
        held = true
        Drive.Click(nil, "LeftButton")
        Drive.Wait(0.2)
        held = false
        if not way then return Testbed.Say("failed", name, "no pin was put") end
        local _, there = C_Map.GetWorldPosFromMapPos(way.uiMapID, way.position)
        local yards = math.sqrt((there.x - x) ^ 2 + (there.y - y) ^ 2)
        Testbed.Say("note", name, ("a pin put there is %.1f yards off, on map %d"):format(yards, way.uiMapID))
        if yards > 6 then Testbed.Say("failed", name, "a pin put there isn't there") end
    end
    Look("a rope bridge", 1441, 1, -5136, -2064, 82)
    Look("the canyon's floor under it", 1441, 1, -5136, -2064, -43, { -5176, -2064 })
    Look("Thandol Span", 1437, 0, -2362, -2502, 88)
    Look("a bridge in Azshara", 1447, 1, 2373, -6600, 115)
    Look("the left pier", 2521, 2991, 1990, 1003, 660)
    Look("an island under the docks", 2521, 2991, 1777, 815, 632)
    Look("the docks", 2521, 2991, 1972.9, 847.9, 675)
    Drive.Move(SmoothMapCanvas, 0.95, 0.95)          -- (off the character, for the picture)
    Drive.Wait(0.3)
    Testbed.Say("note", "done")
end
