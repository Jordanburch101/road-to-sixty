-- seconds: 85
-- unstopped
-- Every mine and cave of Smooth Map (--addon for it and its assets; a sixth of them each with --part 1 to 6): somebody indoors in the
-- middle of its floors is in it, their arrow within its picture and on its floor; it begins to open; and on the hill over it they aren't.
local P = {}
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    local indoors = false
    IsIndoors = function() return indoors end
    IsOutdoors = function() return not indoors end
    World.Stand(0, -9464, 62, 0.6)
    local db = SmoothMapDB
    db.fleet, db.flyers, db.birds, db.glow, db.names, db.towns, db.mist, db.clouds, db.water = false, false, false, false, false, false, 0, 0, 0
    Drive.Slash("/sm")
    Drive.Wait(1)
    Set("IsMouseOver", function() return false end)
    local canvas = SmoothMapCanvas
    local map, places, relief = canvas.map, canvas.places, canvas.relief
    local n, other, none, wrong = 0, 0, 0, {}
    local function Wrong(...) wrong[#wrong + 1] = (...):format(select(2, ...)) end
    local all = {}
    for _, p in ipairs(places.list) do if p.floors then all[#all + 1] = p end end
    for i, p in ipairs(all) do if i % 6 == Testbed.part % 6 then
        P.p, P.name = p, (p.name or "?") .. " (" .. p.id .. ")"
        local f = p.floors
        local cells = {}
        for cell in pairs(places:FloorsOf(p)) do cells[#cells + 1] = cell end
        table.sort(cells)
        local best = cells[math.max(1, math.floor(#cells / 2))]
        local col, row = f[1] + best % f[3] + 0.5, f[2] + math.floor(best / f[3]) + 0.5
        -- (which land's: that whose reckoning puts it on its own picture)
        P.c = nil
        for _, c in ipairs({ 0, 1, 2991 }) do
            local land = SmoothMapAssets.maps[c]
            if land then
                local x, y = (32 + land.dy + 6 - row / 128) * 1600 / 3, (32 + land.dx + 17 - col / 128) * 1600 / 3
                local id = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(x, y))
                if id and not (P.c == 0 and c == 1 and p.x > 29300) then P.c, P.x, P.y = c, x, y if (c == 0) == (p.x > 29300) then break end end
            end
        end
        if P.c then
            n = n + 1
            indoors = false
            World.Stand(P.c, P.x, P.y, 0.6)
            map:Look(p.x + p.w / 2, p.y + p.h / 2, 1)
            Drive.Wait(0.12)
            if places.inside == p and not p.air then Wrong("%s: in it on the hill over it", P.name) end
            indoors = true
            Drive.Wait(0.3)
            local at = places.inside
            if at ~= p then
                -- (two that run into each other: the other is as good where it holds the place too)
                if at then other = other + 1 else Wrong("%s: indoors there, and in no cave", P.name) end
            else
                local s = map.arrow:GetEffectiveScale()
                local ax, ay = map.arrow:GetCenter()
                local l, b = map:OnScreen(p.x, p.y + p.h)
                local r, t = map:OnScreen(p.x + p.w, p.y)
                if ax * s < l - 6 or ax * s > r + 6 or ay * s < b - 6 or ay * s > t + 6 then Wrong("%s: the arrow is beside it", P.name) end
                local floor = places:Under(P.c, P.x, P.y, places.height)
                if not places.height or math.abs(floor - places.height) > 1 then Wrong("%s: not on its floor", P.name) end
                if places:Share(p.id) <= 0 then
                    Drive.Wait(0.8)
                    if places:Share(p.id) <= 0 then Wrong("%s: it doesn't begin to open", P.name) end
                end
            end
        else
            none = none + 1         -- (where no zone's map reaches: nobody can be there)
        end
    end end
    Testbed.Say("note", n, "of", #all, "caves;", other, "in one that runs into it,", none, "where no map reaches")
    for _, w in ipairs(wrong) do Testbed.Say("off", w) end
    assert(none < 3 and #wrong == 0, #wrong .. " wrong")
end
