-- seconds: 70
-- unstopped
-- What a frame of Smooth Map asks of the game (--addon for it and its assets): how many pictures are set, moved, coloured and so on,
-- as calls, at rest and in use, close by and far off. Not times, which only the game can tell, but the same count there. To hold two
-- versions to each other; only a map at rest has a limit here.
-- (by a function of its own: the simulator loses a local of whoever sets a field of a frame)
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -9750, 700, 1.6)
    local CALLS = { "SetTexture", "SetAtlas", "SetPoint", "ClearAllPoints", "SetSize", "SetWidth", "SetHeight", "SetScale", "SetAlpha", "SetVertexColor", "SetTexCoord", "SetRotation", "SetShown", "Show", "Hide", "SetText",
        "SetVertexOffset", "AddMaskTexture", "RemoveMaskTexture", "SetBlendMode", "GetWidth", "GetHeight", "GetSize", "GetEffectiveScale", "GetLeft", "GetTop", "GetPoint", "IsShown", "IsVisible" }
    local count, on = {}, false
    local kinds = { UIParent:CreateTexture(), UIParent:CreateMaskTexture(), UIParent:CreateFontString(), CreateFrame("Frame"), CreateFrame("Button") }
    local done = {}
    for _, thing in ipairs(kinds) do
        local methods = getmetatable(thing).__index
        if not done[methods] then
            done[methods] = true
            for _, name in ipairs(CALLS) do
                local Real = methods[name]
                if Real then methods[name] = function(...) if on then count[name] = (count[name] or 0) + 1 end return Real(...) end end
            end
        end
    end
    SmoothMapDB.opens = "me"
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas, db = SmoothMapCanvas, SmoothMapDB
    local map = canvas.map
    local over = false
    Set("IsMouseOver", function() return over end)
    local frames = 0
    map.Stepped = function() if on then frames = frames + 1 end end
    local Mounted, rides = IsMounted, false
    IsMounted = function() return rides end
    -- (only what the map's own frame of work calls, but for the simulator's: near enough)
    local function Count(name, seconds, act)
        Drive.Wait(1)
        wipe(count)
        frames, on = 0, true
        if act then act(seconds) else Drive.Wait(seconds) end
        on = false
        local sets, asks, most = 0, 0, {}
        for k, v in pairs(count) do
            if k:find("^Get") or k:find("^Is") then asks = asks + v else sets = sets + v end
            most[#most + 1] = { k, v }
        end
        table.sort(most, function(a, b) return a[2] > b[2] end)
        local out = {}
        for i = 1, math.min(6, #most) do out[i] = ("%s %.1f"):format(most[i][1], most[i][2] / frames) end
        Testbed.Say("cost", ("%-22s %4d frames, sets %.0f, asks %.0f a frame, new files %.2f; %s"):format(name, frames, sets / frames, asks / frames, (count.SetTexture or 0) / frames, table.concat(out, ", ")))
        return sets / frames, frames
    end
    -- (by hand: versions before 1.2.0 don't hand out their reckoning)
    local land, side = SmoothMapAssets.maps[0], 1600 / 3
    local mx, my = (32 - 700 / side + land.dx + 17) * 512, (32 + 9750 / side + land.dy + 6) * 512 * math.cos(math.rad(35)) - 40
    local rest = {}
    for _, z in ipairs({ { 0.03, "the world" }, { 0.2, "a zone" }, { 1, "close" }, { 4, "very close" } }) do
        map:Look(mx, my, z[1])
        rest[#rest + 1] = Count("rest, " .. z[2], 2)
    end
    over = true
    map:Look(mx, my, 0.2)
    Drive.Move(canvas, 0.6, 0.6)
    Count("a zone pointed at", 2)
    Count("pointer about", 2, function(s) local from = GetTime() while GetTime() - from < s do local k = (GetTime() - from) / s Drive.Move(canvas, 0.1 + 0.8 * k, 0.4) end end)
    over = false
    Count("drag", 2, function() Drive.Move(canvas, 0.7, 0.5) Drive.Drag(-400, 60, 2) end)
    map:Look(mx, my, 0.2)
    Count("wheel in and out", 2, function() Drive.Move(canvas, 0.5, 0.5) Drive.Wheel(5) Drive.Wait(0.5) Drive.Wheel(-5) Drive.Wait(0.5) end)
    -- With them, on foot (seven yards a second), riding (fourteen) and in the air (thirty-two).
    local follows = map.Follow ~= nil
    for _, how in ipairs({ { "foot", 7 }, { "mount", 14 }, { "flight", 32 } }) do
        for _, z in ipairs({ 0.2, 1, 4 }) do
            World.Stand(0, -9750, 700, 1.6)
            rides, World.flying = how[1] == "mount", how[1] == "flight"
            if follows then db.follow = "always" end
            map:Look(mx, my, z)
            if follows then map:Follow() end
            Count(("%s at %.1f%s"):format(how[1], z, follows and ", followed" or ""), 2, function(s) World.Walk({ { -9750, 700 + how[2] * s } }, how[2]) end)
        end
    end
    rides, World.flying, IsMounted = false, false, Mounted
    if follows then db.follow = "off" end
    assert(rest[1] < 400 and rest[2] < 400 and rest[3] < 400 and rest[4] < 400, "a map at rest is never still")
end
