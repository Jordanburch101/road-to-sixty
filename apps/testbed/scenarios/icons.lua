-- seconds: 80
-- unstopped
-- Every icon of Smooth Map's own (--addon for it and its assets; --part 1 the dungeons and raids, 2 and 4 the Alliance's
-- flight masters and the Horde's, 3 the docks): it has a tooltip with its name, and a click goes to it, or from a dock to the way's other end.
local P = {}
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local side = "Alliance"
    UnitFactionGroup = function() return side, side end
    SmoothMapDB.birds, SmoothMapDB.flyers, SmoothMapDB.glow, SmoothMapDB.mist, SmoothMapDB.clouds, SmoothMapDB.water = false, false, false, 0, 0, 0
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, doors, flights, fleet = canvas.map, canvas.doors, canvas.flights, canvas.fleet
    local n, wrong = 0, {}
    local function Wrong(...) wrong[#wrong + 1] = (...):format(select(2, ...)) end
    local function Settle() local from = GetTime() repeat Drive.Wait(0) until select(4, map:Look()) or GetTime() - from > 4 end
    local function Try(name, x, y, zoom, find, there)
        map:Look(x, y, zoom)
        for _ = 1, 5 do Drive.Wait(0) end           -- (what lives on the map may come a few frames after the land)
        P.b, P.from = find(), GetTime()
        while not (P.b and P.b:IsVisible()) and GetTime() - P.from < 1.5 do
            Drive.Wait(0)
            P.b = find()
        end
        P.longest = math.max(P.longest or 0, GetTime() - P.from)
        if not P.b or not P.b:IsVisible() then return Wrong("%s: no icon", name) end
        n = n + 1
        P.b:GetScript("OnEnter")(P.b)
        if GameTooltip:IsVisible() and GameTooltip:NumLines() < 2 or not GameTooltip:IsVisible() and not (fleet.tip and fleet.tip.live) then Wrong("%s: no tooltip", name) end
        P.b:GetScript("OnLeave")(P.b)
        if GameTooltip:IsVisible() then Wrong("%s: its tooltip stays", name) end
        P.b:Click()
        Drive.Wait(0) Drive.Wait(0)
        Settle()
        local vx, vy, vz = map:Look()
        if there then
            local tx, ty = there()
            if math.abs(vx - tx) * vz > 40 or math.abs(vy - ty) * vz > 40 then Wrong("%s: a click goes to %.0f, %.0f, not %.0f, %.0f", name, vx, vy, tx, ty) end
        elseif math.abs(vx - x) + math.abs(vy - y) < 20 then
            Wrong("%s: a click goes nowhere", name)
        end
        return true
    end
    if Testbed.part == 1 then
        for _, d in ipairs(doors.doors) do
            Try(d.name, d.x, d.y, 0.5, function()
                for i = 1, doors.buttons.n do for _, here in ipairs(doors.buttons[i].here) do if here == d then return doors.buttons[i] end end end
            end, function() return P.b.x, P.b.y end)
        end
    elseif Testbed.part % 2 == 0 then
        for _, own in ipairs({ Testbed.part == 2 and "Alliance" or "Horde" }) do
            side = own
            for _, p in pairs(flights.points) do
                if p.side == own or own == "Alliance" and p.side == "Neutral" then Try(p.name, p.x, p.y, 0.5, function() return p.button end, function() return p.x, p.y end) end
            end
        end
    else
        for _, own in ipairs({ "Alliance", "Horde" }) do
            side = own
            for _, p in ipairs(fleet.places) do
                map:Look(p.x, p.y, 0.8)
                for _ = 1, 5 do Drive.Wait(0) end
                if p.button and p.button:IsVisible() then Try(p.name, p.x, p.y, 0.8, function() return p.button end) end
            end
        end
    end
    Testbed.Say("note", n, "icons; the longest wait for one was", ("%.2f s"):format(P.longest or 0))
    for _, w in ipairs(wrong) do Testbed.Say("off", w) end
    assert(n > 15 and #wrong == 0, #wrong .. " wrong")
end
