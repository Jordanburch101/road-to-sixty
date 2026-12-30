-- seconds: 24
-- unstopped
-- Smooth Map's boats and zeppelins (--addon for it and its assets): each keeps to its course and its stops, the icons where
-- they stop say where one can go, and a click goes to the other end. The picture is of Booty Bay's.
return function(Drive, World)
    World.Stand(0, -14300, 500, 0.6)
    Drive.Slash("/sm time 12")
    Testbed.Land.Go(Drive, 1434)
    WorldMapFrame:HandleUserActionMaximizeSelf()
    Drive.Wait(1)
    local fleet = SmoothMapCanvas.fleet
    assert(#fleet.routes == 12, "not all twelve routes: " .. #fleet.routes)

    -- A whole round of each in steps of some seconds: never a leap, and at each stop as long as it should be.
    for _, r in ipairs(fleet.routes) do
        local lastX, lastY, waited, seen = nil, nil, 0, {}
        for t = 0, r.round, 5 do
            local x, y, at = fleet:Where(r, t)
            if lastX then
                local far = math.sqrt((x - lastX) ^ 2 + ((y - lastY) / math.cos(math.rad(35))) ^ 2) * 1600 / 3 / 512
                assert(far < 5 * 30 + 1, ("%s leaps %.0f yards"):format(r.names[1], far))
            end
            lastX, lastY = x, y
            if at then waited, seen[at] = waited + 5, true end
        end
        for i = 1, #r.stops do assert(seen[i], r.names[i] .. " is never stopped at") end
        assert(math.abs(waited - 60 * #r.stops) <= 10 * #r.stops, "it waits " .. waited .. " seconds in all")
    end

    -- It swings round, and never jumps from one heading to another.
    for _, r in ipairs(fleet.routes) do
        local last
        for t = 0, r.round, 0.5 do
            local _, _, _, turn = fleet:Where(r, t)
            local by = last and math.abs((turn - last + 16) % 32 - 16) or 0
            assert(by < 3, ("%s turns %.0f degrees in half a second"):format(r.names[1], by * 11.25))
            last = turn
        end
    end

    local function Stop(name)
        for _, p in ipairs(fleet.places) do if p.name == name then return p end end
        error("no stop at " .. name)
    end
    local function Says(button)
        button:GetScript("OnEnter")(button)
        local lines = {}
        for i = 1, GameTooltip:NumLines() do lines[i] = _G["GameTooltipTextLeft" .. i]:GetText() or "" end
        button:GetScript("OnLeave")(button)
        return table.concat(lines, " | ")
    end
    for _, p in ipairs(fleet.places) do Testbed.Say("note", Says(p.button)) end
    assert(Says(Stop("Menethil Harbor").button):find("Boat to Southshore, then Auberdine", 1, true), "Menethil Harbor's tooltip")
    -- Only one's own side's and everyone's have an icon.
    local real, map = UnitFactionGroup, SmoothMapCanvas.map
    local was = { map:Look() }
    for _, side in ipairs({ "Horde", "Alliance" }) do
        UnitFactionGroup = function() return side, side end
        map:Look(23000, 12000, 0.01)
        Drive.Wait(0.3)
        local sides = { Alliance = 0, Horde = 0, Neutral = 0 }
        for _, p in ipairs(fleet.places) do
            if p.button:IsShown() then sides[p.side] = sides[p.side] + 1 end
        end
        local other = side == "Horde" and "Alliance" or "Horde"
        assert(sides[side] > 3 and sides.Neutral == 4 and sides[other] == 0,
            ("%s sees %d of the Alliance's, %d of the Horde's, %d of both"):format(side, sides.Alliance, sides.Horde, sides.Neutral))
    end
    UnitFactionGroup = real
    map:Look(was[1], was[2], was[3])
    Drive.Wait(0.3)
    local booty = Stop("Booty Bay")
    assert(booty.button:IsVisible(), "no icon at Booty Bay")
    Drive.Click(booty.button)
    -- (until it is there: on a busy PC a frame may take a second)
    for _ = 1, 20 do
        Drive.Wait(0.3)
        if select(4, SmoothMapCanvas.map:Look()) then break end
    end
    -- (what stands on the land may come up to three frames after it)
    for _ = 1, 5 do Drive.Wait(0) end
    local ratchet = Stop("Ratchet").button
    local x, y = ratchet:GetCenter()
    local mx, my = SmoothMapCanvas:GetCenter()
    local s, ms = ratchet:GetEffectiveScale(), SmoothMapCanvas:GetEffectiveScale()
    Testbed.Say("note", ("Ratchet is %.1f, %.1f off the middle"):format(x * s - mx * ms, y * s - my * ms))
    assert(math.abs(x * s - mx * ms) + math.abs(y * s - my * ms) < 6, "the click did not lead to Ratchet")
    Drive.Click(ratchet)
    Drive.Wait(2)
    Drive.Click(SmoothMapCanvas.bar.cog)
    SmoothMapCanvas.settings.panel.Turn(4)
    Drive.Click(Drive.Find("Boats, zeppelins and lifts"))
    assert(not SmoothMapDB.fleet and not booty.button:IsVisible(), "still there once turned off")
    Drive.Click(Drive.Find("Boats, zeppelins and lifts"))
    assert(SmoothMapDB.fleet and booty.button:IsVisible(), "not back once turned on")
    Drive.Click(SmoothMapCanvas.bar.cog)
    booty.button:GetScript("OnEnter")(booty.button)
    Drive.Wait(0.5)
end
