-- seconds: 85
-- unstopped
-- Every zone clicked from far off on Smooth Map (--addon for it and its assets; a third of them each with --part 1, 2 and 3): the
-- pointer on the middle of its land names and lights that zone, a click goes to it with the game's map beneath it, and the right
-- button back out to its continent.
local P = {}                    -- (a local of the loop was lost now and then: see Set in monkey.lua)
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, relief, world, glow = canvas.map, canvas.relief, WorldMapFrame, canvas.glow
    Set("IsMouseOver", function() return true end)
    local ZONES, wrong = {}, {}
    for id, m in pairs(Testbed.Maps) do if m.type == 3 and id ~= 2665 then ZONES[#ZONES + 1] = id end end      -- (2665 is the isle once more)
    table.sort(ZONES)
    local CITY = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
    local function Wrong(...) wrong[#wrong + 1] = (...):format(select(2, ...)) end
    -- The land of it nearest its middle, on the picture.
    local function Middle(id)
        local r = Testbed.Maps[id][1]
        for ring = 0, 8 do
            for i = -ring, ring do
                for j = -ring, ring do
                    if math.max(math.abs(i), math.abs(j)) == ring then
                        local x, y = (r[2] + r[4]) / 2 + i * (r[4] - r[2]) / 20, (r[3] + r[5]) / 2 + j * (r[5] - r[3]) / 20
                        local px, py = relief:ToPicture(r[1], x, y)
                        local got = px and map:Zone(px, py)
                        if got == id then return px, py end
                    end
                end
            end
        end
    end
    local n, longest = 0, 0
    for i, id in ipairs(ZONES) do if i % 3 == Testbed.part % 3 then
        local name = Testbed.Maps[id].name
        P[1], P[2] = Middle(id)
        local px, py = P[1], P[2]
        if not P[1] then
            local r = Testbed.Maps[id][1]
            local x, y = relief:ToPicture(r[1], (r[2] + r[4]) / 2, (r[3] + r[5]) / 2)
            Wrong("%s: nowhere is it; its middle is at %s, %s, and that is %s", name, tostring(x), tostring(y), tostring(x and map:Zone(x, y)))
        else
            n = n + 1
            local zoom = CITY[id] and 0.25 or 0.05
            map:Look(px, py, zoom)
            Drive.Wait(0.2)
            local sx, sy = map:OnScreen(px, py)
            local s = canvas:GetEffectiveScale()
            Drive.Move(canvas, (sx / s - canvas:GetLeft()) / canvas:GetWidth(), (canvas:GetTop() - sy / s) / canvas:GetHeight())
            Drive.Wait(0.35)
            local said = canvas.bar.pointer:GetText() or ""
            if not said:find(C_Map.GetMapInfo(id).name, 1, true) then Wrong("%s: the bar says %s", name, said) end
            if canvas.glow.now and canvas.glow.now.map ~= id then Wrong("%s: %s lights up", name, tostring(canvas.glow.now.map)) end
            if not canvas.glow.now and not CITY[id] then Wrong("%s: nothing lights up", name) end
            local before = select(3, map:Look())
            Drive.Press("LeftButton")
            local held = Drive.held
            local on = held == canvas and "the map" or held and tostring(held.pinTemplate or held.place and held.place.name or held.here and held.here[1].name or held:GetDebugName()) or "nothing"
            Drive.Release("LeftButton")
            local from = GetTime()
            repeat Drive.Wait(0.1) until select(4, map:Look()) or GetTime() - from > 4
            longest = math.max(longest, GetTime() - from)
            Drive.Wait(0.2)
            local x, y, after = map:Look()
            -- (an icon in the way is clicked instead: a dock's, a dungeon's, a flight master's)
            if on == "the map" and world:GetMapID() ~= id then Wrong("%s: a click leads to %s, %.3f from %.3f; it was on %s", name, tostring(world:GetMapID()), after, before, on) end
            if after <= before then Wrong("%s: a click doesn't go closer: %.3f, %.3f; it was on %s", name, before, after, on) end
            if math.abs(px - x) * after > canvas:GetWidth() / 2 or math.abs(py - y) * after > canvas:GetHeight() / 2 then Wrong("%s: it goes past it", name) end
            Drive.Press("RightButton")
            held = Drive.held
            Drive.Release("RightButton")
            Drive.Wait(0.5)
            local want = id == 2521 and 947 or Testbed.Maps[id].parent
            if held == canvas and world:GetMapID() ~= want and select(3, map:Look()) >= after then Wrong("%s: the right button leads to %s", name, tostring(world:GetMapID())) end
        end
    end end
    Testbed.Say("note", n, "zones clicked, the longest way took", ("%.1f s"):format(longest))
    for _, w in ipairs(wrong) do Testbed.Say("off", w) end
    assert(#wrong == 0, #wrong .. " wrong")
end
