-- seconds: 80
-- unstopped
-- Smooth Map's places all over the world (--addon for it and its assets; an eighth of the zones each with --part 1 to 8). In every zone, at places spread over it: the character's arrow
-- lies on the land where they are, worked out apart from the addon (Land.lua); and what the bar says of the middle of the view is
-- the place there, or the one that hides it, as a hill does what is behind it.
-- (by a function of its own: the simulator loses a local of whoever sets a field of a frame)
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.fleet, SmoothMapDB.flyers, SmoothMapDB.birds, SmoothMapDB.glow, SmoothMapDB.names, SmoothMapDB.towns = false, false, false, false, false, false
    SmoothMapDB.water, SmoothMapDB.mist, SmoothMapDB.clouds = 0, 0, 0
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, relief = canvas.map, canvas.relief
    Set("IsMouseOver", function() return false end)
    local ZONES = {}
    for id, m in pairs(Testbed.Maps) do if m.type == 3 then ZONES[#ZONES + 1] = id end end
    table.sort(ZONES)
    local wrong, tried, hidden, sea, caves, worst = {}, 0, 0, 0, 0, 0
    local function Wrong(...) if #wrong < 40 then wrong[#wrong + 1] = (...):format(select(2, ...)) end end
    local side = 4
    for n, id in ipairs(ZONES) do if n % 8 == Testbed.part % 8 then
        local r = Testbed.Maps[id][1]
        for i = 1, side do
            for j = 1, side do
                local u, v = (i - 0.5) / side, (j - 0.5) / side
                local x, y = r[4] - v * (r[4] - r[2]), r[5] - u * (r[5] - r[3])
                World.Stand(r[1], x, y, 1)
                World.map = id
                local px, py = relief:ToPicture(r[1], x, y)
                if px then
                    tried = tried + 1
                    map:Look(px, py, 0.5)
                    Drive.Wait(0.11) Drive.Wait(0) Drive.Wait(0)
                    local at, yard = Testbed.Land.Now(canvas)
                    local sx, sy = at(id, u, v)
                    local s = map.arrow:GetEffectiveScale()
                    local ax, ay = map.arrow:GetCenter()
                    -- (looked up ten times a second: on a busy computer that may not have been yet)
                    if math.abs(ax * s - sx) + math.abs(ay * s - sy) > 3 then
                        Drive.Wait(0.4)
                        ax, ay = map.arrow:GetCenter()
                    end
                    local place = canvas.places and canvas.places.height
                    if not map.arrow:IsShown() then
                        Wrong("%s %.0f, %.0f: no arrow", Testbed.Maps[id].name, u * 100, v * 100)
                    else
                        local off = math.max(math.abs(ax * s - sx), math.abs(ay * s - sy))
                        if place and off > 2.5 then caves = caves + 1
                        elseif off > 2.5 then Wrong("%s %.0f, %.0f: the arrow is %.1f pixels off (%.0f yards)", Testbed.Maps[id].name, u * 100, v * 100, off, off / yard) end
                        if not place then worst = math.max(worst, off) end
                    end
                    -- And back again.
                    local vx, vy = map:Look()
                    local zone, there = map:Middle()
                    if zone and there then
                        local c, w = C_Map.GetWorldPosFromMapPos(zone, there)
                        local far = math.sqrt((w.x - x) ^ 2 + (w.y - y) ^ 2)
                        local bx, by = relief:ToPicture(c, w.x, w.y, canvas.decks:At(c, w.x, w.y))
                        local off = math.max(math.abs(bx - vx), math.abs(by - vy))
                        if off > 6 then Wrong("%s %.0f, %.0f: read as %s %.1f, %.1f, which is %.0f units from there", Testbed.Maps[id].name, u * 100, v * 100, Testbed.Maps[zone].name, there.x * 100, there.y * 100, off) end
                        if far > 12 then hidden = hidden + 1 end
                    else
                        sea = sea + 1
                    end
                end
            end
        end
        coroutine.yield()
    end end
    Testbed.Say("note", ("%d places of %d zones, the arrow at most %.1f pixels off; %d behind something, %d in no zone, %d in a cave"):format(tried, #ZONES, worst, hidden, sea, caves))
    for _, w in ipairs(wrong) do Testbed.Say("off", w) end
    assert(#wrong == 0, #wrong .. " wrong")
end
