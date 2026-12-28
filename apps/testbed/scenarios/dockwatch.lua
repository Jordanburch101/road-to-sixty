-- seconds: 90
-- unstopped
-- Smooth Map's boats at DockWatch's times (--addon for Smooth Map, its assets and the game's own DockWatch): each lies at its
-- pier and leaves it when DockWatch says, goes as the real one does, and is gone where that leaps over the sea. The picture is
-- of a boat's tooltip at Menethil Harbor.
-- (Over a continent the simulator stops DockWatch's own handler, DockWatchMap.lua, so the run ends in FAILED with only that said.)
return function(Drive, World)
    World.Stand(0, -3850, -600, 0.6)
    Drive.Slash("/sm time 12")
    Testbed.Land.Go(Drive, 1437)
    WorldMapFrame:HandleUserActionMaximizeSelf()
    for _ = 1, 40 do
        if #SmoothMapCanvas.fleet.routes == 12 then break end
        Drive.Wait(0.5)
    end
    Drive.Wait(1.5)
    local api, fleet = DockWatchAPI, SmoothMapCanvas.fleet
    assert(api.IsReady() and #fleet.routes == 12)
    local by = {}
    for _, r in ipairs(fleet.routes) do
        assert(r.live, r.names[1] .. " has no times")
        by[r.names[1] .. ">" .. r.names[2]] = r
        assert(math.abs(r.lasts - r.live.period) < 4, ("%s: a round of %.1f s, DockWatch's is %.1f"):format(r.names[1], r.lasts, r.live.period))
    end

    -- A whole round of each: no leap but where it doesn't show, no more than the game's speed, and at each pier when it leaves.
    local YARD, LEAN = 1600 / 3 / 512, math.cos(math.rad(35))
    for _, r in ipairs(fleet.routes) do
        local name, lastX, lastY, lastShare, leaps, waited = r.names[1], nil, nil, 1, 0, 0
        for t = 0, r.live.period, 0.25 do
            local x, y, at, turn, share, left = fleet:Real(r, fleet.now + t)
            assert(x == x and turn == turn and share >= 0 and share <= 1 and left >= 0, name .. ": no place")
            if lastX then
                local far = math.sqrt((x - lastX) ^ 2 + ((y - lastY) / LEAN) ^ 2) * YARD
                if far > 40 then
                    leaps = leaps + 1
                    assert(math.max(share, lastShare) < 0.2, ("%s leaps %.0f yards in sight"):format(name, far))
                else
                    assert(far < 9, ("%s goes %.1f yards in a quarter of a second"):format(name, far))
                end
            end
            lastX, lastY, lastShare = x, y, share
            if at then waited = waited + 0.25 end
        end
        Testbed.Say("note", ("%s: %d leaps, %.0f s at its piers, a round of %.1f"):format(name, leaps, waited, r.live.period))
        assert(leaps == (r.names[1] == "Feathermoon Stronghold" and 0 or r.names[1] == "Rut'theran Village" and 1 or 2), name .. " leaps " .. leaps .. " times")
    end

    -- When each leaves is what DockWatch says.
    local function Same(r, stop, way)
        local mine, its = fleet:Leaves(r, stop), api.GetNextDeparture(way).departsIn
        local off = (mine - its + r.live.period / 2) % r.live.period - r.live.period / 2
        Testbed.Say("note", ("%s leaves in %.1f, DockWatch says %.1f"):format(r.names[stop], mine, its))
        assert(math.abs(off) < 5, way .. " is off by " .. off)
    end
    Same(by["Menethil Harbor>Theramore"], 1, "baradin-theramore:ab")
    Same(by["Menethil Harbor>Theramore"], 2, "baradin-theramore:ba")
    Same(by["Menethil Harbor>Southshore"], 2, "westernstrand-longwash:ab")
    Same(by["Feathermoon Stronghold>The Forgotten Coast"], 3, "forgottencoast-feathermoon:ba")
    Same(by["Thunder Bluff>Valanaar"], 2, "valanaar-skywatcher:ab")

    -- DockWatch's own pins and lines are out of sight, its list isn't; and back once the painted map is off.
    local layer
    for _, l in ipairs({ WorldMapFrame.ScrollContainer:GetChildren() }) do
        for _, c in ipairs({ l:GetChildren() }) do if c.isDockWatch then layer = l end end
    end
    local function Seen()
        local pins, list = 0, false
        for _, c in ipairs({ layer:GetChildren() }) do
            if c.title then list = c:IsVisible() and c:GetEffectiveAlpha() > 0 elseif c:IsVisible() and c:GetEffectiveAlpha() > 0 then pins = pins + 1 end
        end
        for _, line in ipairs({ layer:GetRegions() }) do
            if line:IsVisible() and line:GetAlpha() * layer:GetEffectiveAlpha() > 0 then pins = pins + 1 end
        end
        return pins, list
    end
    local pins, list = Seen()
    assert(pins == 0 and list, "DockWatch shows " .. pins .. " pins, its list " .. tostring(list))
    for _, c in ipairs({ layer:GetChildren() }) do
        assert(c.title or not c.isDockWatch or not (c:IsMouseMotionEnabled() or c:IsMouseClickEnabled()), "an unseen pin takes the mouse")
    end
    Drive.Slash("/sm off")
    Drive.Wait(0.5)
    assert(Seen() > 0, "DockWatch's pins don't come back")
    Drive.Slash("/sm on")
    Drive.Wait(0.5)
    assert(Seen() == 0, "DockWatch's pins stay")

    -- Nor with our own boats turned off, nor over a whole continent, where it moves its clocks apart.
    SmoothMapDB.fleet = false
    for _, id in ipairs({ 1439, 1415, 1437 }) do
        Testbed.Land.Go(Drive, id)
        Drive.Wait(0.5)
        local n = 0
        for _ in pairs({ layer:GetRegions() }) do n = n + 1 end
        Testbed.Say("note", ("map %d: DockWatch has %d frames and %d lines there"):format(id, layer:GetNumChildren(), n))
        assert(Seen() == 0, "DockWatch shows something on map " .. id)
    end
    SmoothMapDB.fleet = true
    Testbed.Land.Go(Drive, 1439)
    Testbed.Land.Go(Drive, 1437)
    Drive.Wait(1)

    -- The tooltips: each stop's has a line for each way on from there, each ship's its piers, nothing over anything else.
    local function Says(frame, r)
        if r then fleet.tip:Ship(frame, r) else frame:GetScript("OnEnter")(frame) end
        Drive.Wait(0.05)
        local text, parts, tip = fleet.tip:Says()
        assert(text and not GameTooltip:IsShown(), "no tooltip")
        for _, part in ipairs(parts) do assert(part >= 0 and part <= 1.001, text) end
        local shown = {}
        for _, t in ipairs({ tip:GetRegions() }) do
            if t:GetObjectType() == "FontString" and t:IsShown() then
                assert(t:GetLeft() >= tip:GetLeft() + 8 and t:GetRight() <= tip:GetRight() - 8, "it sticks out: " .. text)
                for _, o in ipairs(shown) do
                    assert(t:GetRight() < o:GetLeft() or t:GetLeft() > o:GetRight() or t:GetTop() < o:GetBottom() or t:GetBottom() > o:GetTop(),
                        ("%s lies over %s"):format(t:GetText(), o:GetText()))
                end
                shown[#shown + 1] = t
            end
        end
        frame:GetScript("OnLeave")(frame)
        assert(not fleet.tip:Says(), "its tooltip stays")
        return text, parts
    end
    local seen = {}
    for _, p in ipairs(fleet.places) do if p.button:IsVisible() then seen[#seen + 1] = p.button end end
    assert(seen[1], "no icon in sight")
    for _, p in ipairs(fleet.places) do
        -- (over a continent more are in sight, but a tooltip needs only its place)
        local place = seen[1].place
        seen[1].place = p
        Testbed.Say("note", (Says(seen[1])))
        seen[1].place = place
    end
    for _, o in ipairs(fleet.routes) do
        local began, asks = o.live.began, o.asks
        o.asks = math.huge                  -- (or it is told anew meanwhile)
        for _, leg in ipairs(o.legs) do
            for _, t in ipairs({ -10, leg.trip * 0.4 }) do
                o.live.slip, o.live.began = 0, fleet.now - (leg.leaves + t) * o.live.period / o.lasts
                local text, parts = Says(seen[1], o)
                assert(text:find(t < 0 and "Leaves in" or "Arrives in", 1, true) and #parts == 1, text)
                Testbed.Say("note", ("%s  %.2f"):format(text, parts[1]))
            end
        end
        o.live.began, o.asks = began, asks
    end
    local r = by["Menethil Harbor>Theramore"]
    r.live.began = r.live.began - fleet:Leaves(r, 1) + 40
    r.asks = math.huge                      -- (lying at Menethil Harbor, for the picture)
    Drive.Wait(1)
    assert(r.ship:IsVisible(), "no boat at Menethil Harbor")
    r.ship:GetScript("OnEnter")(r.ship)
    local first = fleet.tip:Says()
    Drive.Wait(2.2)
    local later = fleet.tip:Says()
    Testbed.Say("note", first .. " // " .. later)
    assert(first:find("Leaves in | about 0:", 1, true) and first:find("Menethil Harbor | Theramore", 1, true) and first ~= later, "the boat's tooltip")
    -- And with the map closed under the pointer.
    WorldMapFrame:Hide()
    Drive.Wait(0.5)
    assert(not fleet.tip:Says(), "its tooltip stays without its map")
    WorldMapFrame:Show()
    Drive.Wait(1)
    r.ship:GetScript("OnEnter")(r.ship)
    Drive.Wait(0.3)
end
