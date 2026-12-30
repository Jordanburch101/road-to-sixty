-- seconds: 85
-- unstopped
-- "Further out the faster I go" on the map itself (--addon for Smooth Map and its assets; `tests/camera_test.lua` has the camera's own
-- side): on a mount, off it, in the air and back, from all of the world in view to the closest there is, and by a coast. Each time off
-- again it is as close as it was, the character stays in sight, and the map comes to rest.
-- (by a function of its own: the simulator loses a local of whoever sets a field of a frame)
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -9750, 700, 1.6)
    local db = SmoothMapDB
    db.fleet, db.flyers, db.birds, db.glow, db.hero = false, false, false, false, false
    db.follow, db.gears = "always", true
    local mounted = false
    local Real = IsMounted
    function IsMounted() return mounted end
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, relief = canvas.map, canvas.relief
    Set("IsMouseOver", function() return false end)
    local function Rests()
        local from = GetTime()
        repeat
            Drive.Wait(0.2)
            local _, _, _, still = map:Look()
            if still then return GetTime() - from end
        until GetTime() - from > 5
        error("it never comes to rest", 2)
    end
    local function Off()
        local x, y, zoom = map:Look()
        local mx, my = relief:ToPicture(World.c, World.x, World.y)
        return math.max(math.abs(mx - x) * zoom / canvas:GetWidth(), math.abs(my - y) * zoom / canvas:GetHeight())
    end
    local least = canvas:GetWidth() / relief.width
    local function Round(place, zoom)
        World.Stand(place[1], place[2], place[3], 1)
        World.flying, mounted = false, false
        Drive.Wait(0.3)
        local x, y = relief:ToPicture(place[1], place[2], place[3])
        map:Look(x, y, zoom)
        map:Follow()
        Drive.Wait(0.5)
        Rests()
        local seen = {}
        local function Now(what) Rests() seen[#seen + 1] = ("%s %.3f"):format(what, (select(3, map:Look()))) return (select(3, map:Look())) end
        local foot = Now("foot")
        mounted = true Drive.Wait(1.2)
        local rides = Now("mount")
        World.flying = true Drive.Wait(1.2)
        local flies = Now("flight")
        World.flying = false Drive.Wait(1.2)
        Now("mount")
        mounted = false Drive.Wait(1.2)
        local after = Now("foot")
        mounted = true Drive.Wait(0.3) mounted = false Drive.Wait(1.5)
        local quick = Now("on and off")
        Testbed.Say("note", place[4], table.concat(seen, ", "), ("%.3f off"):format(Off()))
        assert(math.abs(after / foot - 1) < 0.02, place[4] .. ": it doesn't come back in: " .. foot .. ", " .. after)
        assert(math.abs(quick / foot - 1) < 0.02, place[4] .. ": on and off at once: " .. foot .. ", " .. quick)
        assert(rides <= foot + 0.001 and flies <= rides + 0.001 and flies >= least - 0.001, place[4] .. ": not further out")
        if foot > least * 3 then assert(rides < foot * 0.75 and flies < foot * 0.5, place[4] .. ": hardly further out") end
        local x, y = map:Look()
        local mx, my = relief:ToPicture(World.c, World.x, World.y)
        assert(Off() < 0.5, place[4] .. ": out of sight, " .. Off())
        if foot > least * 3 then assert(Off() < 0.16, place[4] .. ": " .. Off() .. " off") end
        assert(x == x and y == y and mx and my, "no place")
    end
    local elwynn, winter = { 0, -9750, 700, "Elwynn" }, { 1, 8000, -4000, "Winterspring" }
    Round(elwynn, 0.3)
    Round(elwynn, least)
    Round(elwynn, least * 1.2)
    Round(elwynn, 6)
    Round(winter, 0.6)
    -- In the air at once, and across the map as one goes.
    World.flying = true
    Drive.Wait(1)
    World.Walk({ { 7000, -3000 }, { 5000, -2500 } }, 500)
    Drive.Wait(2)
    assert(Off() < 0.1, "in flight it loses them: " .. Off())
    -- Taken to the other land, as by a portal: it goes along.
    World.flying = false
    World.Stand(0, -9750, 700, 1)
    Drive.Wait(4)
    assert(Off() < 0.1, "taken elsewhere, and the map stays: " .. Off())
    IsMounted = Real
end
