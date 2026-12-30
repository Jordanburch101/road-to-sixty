-- seconds: 40
-- unstopped
-- A boat's wake on Smooth Map (--addon for it and its assets): it bends as the boat's course did, stays where it was made while
-- the boat goes on, is no longer than the way come from the pier, and dies down there. The picture is of a boat that has turned.
return function(Drive, World)
    World.Stand(0, -14300, 500, 0.6)
    SmoothMapDB.birds, SmoothMapDB.glow, SmoothMapDB.names, SmoothMapDB.towns, SmoothMapDB.doors, SmoothMapDB.flights = false, false, false, false, false, false
    SmoothMapDB.mist, SmoothMapDB.clouds = 0, 0
    Drive.Slash("/sm time 13")
    Drive.Slash("/sm")
    WorldMapFrame:HandleUserActionMaximizeSelf()
    Drive.Wait(1.5)
    local fleet, map = SmoothMapCanvas.fleet, SmoothMapCanvas.map
    local function Apart(a, b) return (a - b + 16) % 32 - 16 end
    -- Each boat's sharpest turn in ten seconds, some way from its piers.
    local turns = {}
    for _, r in ipairs(fleet.routes) do
        if r.ship.foam then
            local best = { by = 0 }
            for t = 0, r.round, 1 do
                local _, _, at, turn = fleet:Where(r, t)
                local _, _, was, before = fleet:Where(r, t - 10)
                local _, _, long = fleet:Where(r, t - 20)
                local _, _, soon = fleet:Where(r, t + 3)
                if not at and not was and not long and not soon and math.abs(Apart(turn, before)) > best.by then best = { r = r, t = t, by = math.abs(Apart(turn, before)) } end
            end
            turns[#turns + 1] = best
        end
    end
    table.sort(turns, function(a, b) return a.by > b.by end)
    local pick = turns[WAKE_PICK or 1]
    local r = pick.r
    Testbed.Say("note", r.names[1], "turns", math.floor(pick.by * 11.25), "degrees in ten seconds")
    -- The clock so that it is there now, and stands still.
    local at = pick.t + (WAKE_LATER or 0)
    local draw = fleet.Draw
    local time = at - r.first
    local running = false
    fleet.Draw = function(self, now, ...)
        if not running then self.ahead = time - now end
        draw(self, now, ...)
    end
    local x, y = fleet:Where(r, at)
    map:Look(x, y, WAKE_ZOOM or 1.1)
    Drive.Wait(1)
    local wake = r.ship.wake
    assert(wake and wake.on, "no wake")
    local function Ends()
        local out = {}
        for i = 0, 1 do for n, tex in ipairs(wake[i]) do
            local _, _, _, a, b = tex:GetPoint()
            out[wake[i].step .. " " .. n] = { a, b }
        end end
        return out
    end
    local steps = math.max(wake[0].step, wake[1].step)
    local before = Ends()
    running = true
    Drive.Wait(1)
    local same = 0
    for key, p in pairs(Ends()) do
        local q = before[key]
        if q then same = same + 1 assert(math.abs(p[1] - q[1]) + math.abs(p[2] - q[2]) < 0.01, "what lies in the water moved") end
    end
    local on = math.max(wake[0].step, wake[1].step) - steps
    Testbed.Say("note", "in a second it is laid", on, "times further on")
    assert(on >= 4 and on <= 6, "it goes on by " .. on)
    running = false
    -- At the pier it dies down, and off it there is none from before.
    local t = 0
    while not select(3, fleet:Where(r, t)) do t = t + 1 end
    while select(3, fleet:Where(r, t)) do t = t + 1 end
    time = t + 2 - r.first
    map:Look(fleet:Where(r, t + 2))
    Drive.Wait(1)
    local shown = 0
    for _, tex in ipairs(wake[0]) do if tex:IsShown() then shown = shown + 1 end end
    assert(shown < 27, "as it leaves its wake is " .. shown .. " pieces long already")
    time = t - 5 - r.first
    Drive.Wait(12)
    assert(r.ship.foam < 0.1, "it stirs the water at the pier")
    time = at - r.first
    map:Look(x, y)
    Drive.Wait(4)
end
