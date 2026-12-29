-- seconds: 60
-- unstopped
-- Smooth Map with Polestar (each --addon: Smooth Map, its assets, Polestar, Polestar_Nav and Polestar_Nav_EK, the real ones). All it has
-- on the map is in one frame of its own that has no place, and tied to the map itself: the way to its target, pins, areas, the
-- pieces of the map not explored yet. Each has to lie on the land where the flat map has it, near and far, as the way goes on too.
return function(Drive, World)
    assert(SlashCmdList.SMOOTHMAP and Polestar, "give Smooth Map, its assets and Polestar with --addon")
    hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", function(_, text)
        if text:find("Smooth Map") then
            Testbed.Say("note", text)
            if (tonumber(text:match("(%d+) left alone")) or 0) > 0 then Testbed.Say("failed", text) end
        end
    end)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Wait(1)
    local flat = WorldMapFrame:GetCanvas()
    Polestar.Set("nav.lineStyle", "line")           -- (or "dots", which run, or "sparkle")
    Polestar.Set("nav.routeChevrons", true)
    -- (the way itself is given here: the simulator stops the addon's own search for one)
    local pts = {}
    for i, p in ipairs({ { 42, 66 }, { 45, 64 }, { 50, 68 }, { 58, 66 }, { 64, 69 }, { 72, 66 }, { 79.4, 68.8 } }) do
        local c, at = C_Map.GetWorldPosFromMapPos(1429, CreateVector2D(p[1] / 100, p[2] / 100))
        pts[i] = { c, at.x, at.y }
    end
    Polestar.Nav.GetRouteGeometry = function() return { legs = { { kind = "walk", pts = pts, current = true } } } end
    Polestar.Fire("NAV_ROUTE_GEOMETRY")
    Polestar.Pins.SetLayer("testbed", {
        { map = 1429, x = 31, y = 65, icon = "icon-talk", label = "One" },
        { map = 1429, x = 62, y = 48, icon = "icon-talk", label = "Two", area = 200 },
        { map = 1426, x = 47, y = 52, icon = "icon-talk", label = "Three", area = 300 },
        { map = 1429, x = 80, y = 80, icon = "icon-talk", label = "Four" },
    }, { world = true })

    local view
    local function View()
        for _, c in ipairs({ flat:GetChildren() }) do
            if c ~= SmoothMapCanvas and not c.pinTemplate and not c.layerIndex and c:GetNumRegions() == 0 and c:GetNumChildren() > 0 then
                for _, d in ipairs({ c:GetChildren() }) do
                    if d.view and d.strokes or d.data then return c end
                end
            end
        end
    end
    -- All that shows of it: { [thing] = { kind, x, y, wide } }, in the screen's pixels; wide in the flat map's units or the screen's.
    local function Seen()
        view = view or View()
        local seen, count = {}, {}
        local function Add(kind, key, x, y, wide)
            seen[key], count[kind] = { kind = kind, x = x, y = y, wide = wide }, (count[kind] or 0) + 1
        end
        local function End(line, point, to, x, y)
            local s, t = to:GetEffectiveScale(), line:GetEffectiveScale()
            local left, top = to:GetLeft(), to:GetTop()
            if point == "CENTER" then left, top = to:GetCenter() end
            return left * s + x * t, top * s + y * t
        end
        local function Middle(kind, f)
            local x, y = f:GetCenter()
            local s = f:GetEffectiveScale()
            if x then Add(kind, f, x * s, y * s, f:GetWidth() * s) end
        end
        for _, f in ipairs(view and { view:GetChildren() } or {}) do
            if f:IsVisible() then
                if f.strokes then
                    for _, r in ipairs({ f:GetRegions() }) do
                        if r:IsVisible() and r:IsObjectType("Line") then
                            Add("line", { r }, End(r, r:GetStartPoint()))
                            Add("line", { r }, End(r, r:GetEndPoint()))
                        elseif r:IsVisible() and r:IsObjectType("Texture") and r:GetNumPoints() == 1 then
                            Middle("sign", r)
                        end
                    end
                elseif f.data then
                    Middle(f:IsMouseEnabled() and "pin" or "area", f)
                elseif f:GetFrameLevel() == WorldMapFrame:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_MAP_EXPLORATION") then
                    for _, r in ipairs({ f:GetRegions() }) do
                        local x = r:IsVisible() and r:GetLeft()
                        if x and x * r:GetEffectiveScale() > -10000 then Middle("fog", r) end
                    end
                end
            end
        end
        return seen, count
    end
    local function Told(what, count)
        local all = {}
        for kind, n in pairs(count) do all[#all + 1] = n .. " " .. kind end
        table.sort(all)
        Testbed.Say("note", what, table.concat(all, ", "))
    end
    local shots = {}
    local function Shot(what, map, quiet)
        local land, unit = Testbed.Land.Now(SmoothMapCanvas)
        local seen, n = Seen()
        shots[#shots + 1] = { what = what, map = map, land = land, unit = unit, seen = seen, n = n, quiet = quiet }
        if not quiet then Told(what .. ", painted:", n) end
        if n.fog then Testbed.Say("failed", what, "the flat map's own land lies over the painted one") end
    end
    local function Flat(map)
        Testbed.Land.Go(Drive, map)
        Drive.Wait(1)
        local places, count = Seen()
        Told(map .. ", flat:", count)
        local s = flat:GetEffectiveScale()
        local left, top, w, h = flat:GetLeft() * s, flat:GetTop() * s, flat:GetWidth() * s, flat:GetHeight() * s
        for _, p in pairs(places) do p.x, p.y = (p.x - left) / w, (top - p.y) / h end
        for _, shot in ipairs(shots) do
            if shot.map == map then
                local off, wide = {}, 1
                for _, p in pairs(shot.seen) do
                    local least, was = math.huge, nil
                    for _, q in pairs(places) do
                        if q.kind == p.kind then
                            local x, y = shot.land(map, q.x, q.y)
                            local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
                            if d < least then least, was = d, q end
                        end
                    end
                    off[p.kind] = math.max(off[p.kind] or 0, least)
                    if p.kind == "area" and was then
                        -- (as wide as its ground)
                        local x1 = shot.land(map, was.x - was.wide / w / 2, was.y)
                        local x2 = shot.land(map, was.x + was.wide / w / 2, was.y)
                        wide = p.wide / math.abs(x2 - x1)
                    end
                end
                for kind in pairs(count) do
                    local d = off[kind]
                    if kind ~= "fog" and kind ~= "sign" then
                        if not shot.quiet then Testbed.Say("note", shot.what, kind, ("furthest off %.1f px (a yard is %.2f)"):format(d or -1, shot.unit)) end
                        if not d or d > math.max(2, shot.unit * 6) then Testbed.Say("failed", shot.what, kind .. (d and " in the wrong place" or " missing")) end
                    end
                end
                if math.abs(wide - 1) > 0.1 then Testbed.Say("failed", shot.what, ("an area %.2f times as wide as its ground"):format(wide)) end
            end
        end
    end

    Testbed.Land.Go(Drive, 1429)
    Drive.Wait(3)
    Shot("Elwynn", 1429)
    Drive.Move(SmoothMapCanvas, 0.5, 0.5)
    Drive.Wheel(4)
    Drive.Wait(1)
    Shot("Elwynn, close", 1429)
    for i = 1, 10 do
        Drive.Wait(0.03)
        Shot("Elwynn, a frame later " .. i, 1429, true)
    end
    Testbed.Land.Go(Drive, 1426)
    Drive.Wait(1)
    Shot("Dun Morogh", 1426)
    Drive.Slash("/sm report")
    Drive.Slash("/sm off")
    Flat(1429)
    Flat(1426)
    Drive.Slash("/sm on")
    Testbed.Land.Go(Drive, 1429)
end
