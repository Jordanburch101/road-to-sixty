-- seconds: 40
-- unstopped
-- Smooth Map opens where it was left, where that is chosen (--addon for it and its assets): the same place from as close by, also in a window of another
-- size; over the character where they have gone out of that view since or it was closed for half a minute; and on the zone it is opened to see.
-- (The simulator's own errors as a window closes, "rawget" and "SecureHelper", are those window.lua tells of.)
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.opens = "auto"
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local world, map = WorldMapFrame, SmoothMapCanvas.map
    local function Again() world:Hide() Drive.Wait(0.2) world:Show() Drive.Wait(0.5) end
    local function At(x, y, zoom, what)
        local vx, vy, vz = map:Look()
        assert(math.abs(vx - x) < 3 and math.abs(vy - y) < 3 and math.abs(vz / zoom - 1) < 0.01,
            ("%s: at %.0f %.0f, %.3f, not %.0f %.0f, %.3f"):format(what, vx, vy, vz, x, y, zoom))
    end
    -- Far from the character: exactly there again, wherever they go meanwhile.
    map:Look(20000, 12000, 0.4)
    Drive.Wait(0.3)
    Again()
    At(20000, 12000, 0.4, "far from the character")
    World.Stand(0, -10628, 1036, 0.6)
    Drive.Wait(0.3)
    Again()
    At(20000, 12000, 0.4, "after they went on")
    -- With them in sight: the same while they stay in it, else over them.
    map:FindMe()
    Drive.Wait(2.5)
    local x, y, zoom = map:Look()
    map:Look(x + 60, y + 40, 1.1)
    Drive.Wait(0.3)
    Again()
    At(x + 60, y + 40, 1.1, "beside the character")
    world:Hide()
    World.Stand(0, -9430, -2240, 0.6)
    Drive.Wait(0.2)
    world:Show()
    Drive.Wait(0.5)
    local vx, vy, vz = map:Look()
    assert(math.abs(vz - 1.1) < 0.01, "from another distance: " .. vz)
    map:FindMe()
    Drive.Wait(2.5)
    At(vx, vy, 1.1, "gone to Redridge")
    -- In a larger window as much of the map.
    local wide = SmoothMapCanvas:GetWidth() / vz
    world:Hide()
    Drive.Wait(0.2)
    world:HandleUserActionMaximizeSelf()
    Drive.Wait(0.5)
    local _, _, large = map:Look()
    assert(world:IsMaximized() and math.abs(SmoothMapCanvas:GetWidth() / large / wide - 1) < 0.02, "not as much of the map when maximised: " .. SmoothMapCanvas:GetWidth() / large .. " of " .. wide)
    world:HandleUserActionMinimizeSelf()
    Drive.Wait(0.5)
    -- Opened to see a zone it shows that one, the character's own too.
    for _, id in ipairs({ 1436, C_Map.GetBestMapForUnit("player") }) do
        map:Look(20000, 12000, 0.4)
        world:Hide()
        Drive.Wait(0.2)
        world:HandleUserActionOpenSelf(id)
        Drive.Wait(2.5)
        local at = map:Look()
        assert(at > 36000, "it did not go to " .. id .. " but is at " .. at)
    end
    -- Closed for half a minute it is over the character, from as close by.
    local hx, hy
    map:FindMe()
    Drive.Wait(2.5)
    hx, hy = map:Look()
    map:Look(20000, 12000, 0.4)
    world:Hide()
    SmoothMapDB.view.at = SmoothMapDB.view.at - 31
    Drive.Wait(0.2)
    world:Show()
    Drive.Wait(0.5)
    At(hx, hy, 0.4, "closed for half a minute")
    -- With none kept, as after a login, it is over them, from as close by as their zone is looked at.
    map:Look(20000, 12000, 0.4)
    world:Hide()
    SmoothMapDB.view = nil
    Drive.Wait(0.2)
    world:Show()
    Drive.Wait(2.5)
    local x1, y1, z1 = map:Look()
    assert(math.abs(x1 - hx) < 3 and math.abs(y1 - hy) < 3 and z1 > 0.1 and z1 < 0.4, ("after a login: at %.0f %.0f, %.3f"):format(x1, y1, z1))
end
