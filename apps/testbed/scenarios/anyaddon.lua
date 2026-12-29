-- seconds: 80
-- unstopped
-- Any addon that draws on the world map, with Smooth Map (each --addon: Smooth Map, its assets, and the addon with what it needs).
-- All that it shows on the flat map in a zone and on a continent is looked at there first, and once more at the end; on the painted map each picture, word
-- and line has to lie on the same place of the land, near and far. Nothing is known of the addon here, so what it only shows once
-- it has something to show (a target, a find) has to be set up first, in a scenario of its own.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", function(_, text) if text:find("Smooth Map") then Testbed.Say("note", text) end end)
    Drive.Wait(1)
    local flat = WorldMapFrame:GetCanvas()
    local SKIP = { MapExplorationPinTemplate = true, MapHighlightPinTemplate = true, FogOfWarPinTemplate = true, GroupMembersPinTemplate = true,
        QuestBlobPinTemplate = true, ScenarioBlobPinTemplate = true, WorldMapInvasionOverlayPinTemplate = true, WorldMapThreatOverlayPinTemplate = true }
    local function Seen()
        local seen = {}
        local function Add(kind, x, y, f) if x then seen[#seen + 1] = { kind = kind, x = x, y = y, under = SmoothMapCanvas and f:GetFrameLevel() <= SmoothMapCanvas:GetFrameLevel() + 15 } end end
        local function Look(f, depth)
            for _, r in ipairs({ f:GetRegions() }) do
                if r:IsVisible() and r:GetAlpha() > 0 then
                    local s = r:GetEffectiveScale()
                    if r:IsObjectType("Line") then
                        for _, get in ipairs({ "GetStartPoint", "GetEndPoint" }) do
                            local point, to, x, y = r[get](r)
                            local left, top = to:GetLeft(), to:GetTop()
                            if point == "CENTER" then left, top = to:GetCenter() end
                            if left then Add("line", left * to:GetEffectiveScale() + x * s, top * to:GetEffectiveScale() + y * s, f) end
                        end
                    elseif r:IsObjectType("Texture") or r:IsObjectType("FontString") then
                        local x, y = r:GetCenter()
                        local w = r:GetWidth() * s
                        -- (what is as large as the map is art, not a mark)
                        if x and w < flat:GetWidth() * flat:GetEffectiveScale() * 0.5 then
                            Add(tostring(r:IsObjectType("Texture") and (r:GetAtlas() or r:GetTexture()) or "words"), x * s, y * s, f)
                        end
                    end
                end
            end
            if depth > 0 then
                for _, c in ipairs({ f:GetChildren() }) do if c:IsVisible() then Look(c, depth - 1) end end
            end
        end
        for _, c in ipairs({ flat:GetChildren() }) do
            if c ~= SmoothMapCanvas and select(2, c:GetPoint(1)) ~= (SmoothMapCanvas or 0) and c:IsVisible() and not c.layerIndex and not SKIP[c.pinTemplate] then
                Look(c, 4)
            end
        end
        -- (what is drawn on the map itself; Smooth Map lifts that onto a frame of its own)
        for _, r in ipairs({ flat:GetRegions() }) do
            if r:IsVisible() and r:IsObjectType("Texture") and r:GetNumPoints() == 1 and r:GetWidth() < 100 then
                local x, y = r:GetCenter()
                local s = r:GetEffectiveScale()
                Add(tostring(r:GetAtlas() or r:GetTexture()), x * s, y * s, flat)
            end
        end
        return seen
    end
    -- (some draw a little with each frame: until there is no more)
    local function Settled()
        local n, still = -1, 0
        for _ = 1, 16 do
            Drive.Wait(0.4)
            local now = #Seen()
            still, n = now == n and still + 1 or 0, now
            if still >= 2 then break end
        end
    end
    local MAPS = { 1436, 1415 }
    Testbed.Land.Go(Drive, 1429)
    -- Once before and once after: some go on finding what to draw.
    local where, least = {}, {}
    local function Flat()
        Drive.Slash("/sm off")
        for _, map in ipairs(MAPS) do
            Testbed.Land.Go(Drive, map)
            Settled()
            local seen, many = Seen(), {}
            local s = flat:GetEffectiveScale()
            where[map] = where[map] or {}
            for _, p in ipairs(seen) do
                p.x, p.y = (p.x / s - flat:GetLeft()) / flat:GetWidth(), (flat:GetTop() - p.y / s) / flat:GetHeight()
                table.insert(where[map], p)
                many[p.kind] = (many[p.kind] or 0) + 1
            end
            least[map] = least[map] or many
        end
        Drive.Slash("/sm on")
    end
    Flat()
    local shots = {}
    local function Shot(map, what)
        local land, unit = Testbed.Land.Now(SmoothMapCanvas)
        shots[#shots + 1] = { map = map, what = what, land = land, unit = unit, seen = Seen() }
    end
    for _, map in ipairs(MAPS) do
        Testbed.Land.Go(Drive, map)
        Settled()
        Shot(map, "whole:")
        Drive.Move(SmoothMapCanvas, 0.5, 0.5)
        Drive.Wheel(3)
        Drive.Wait(1)
        if WorldMapFrame:GetMapID() == map then Shot(map, "closer:") end
    end
    Drive.Slash("/sm report")
    Flat()
    for _, shot in ipairs(shots) do
        local kinds, had, bad, under = {}, {}, 0, 0
        for _, p in ipairs(shot.seen) do
            had[p.kind] = (had[p.kind] or 0) + 1
            if p.under then under = under + 1 end
            local near = math.huge
            for _, q in ipairs(where[shot.map]) do
                if q.kind == p.kind then
                    local x, y = shot.land(shot.map, q.x, q.y)
                    near = math.min(near, math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2))
                end
            end
            -- (a part of a mark lies beside its place, as far on either map)
            if near > math.max(14, shot.unit * 12) then
                bad = bad + 1
                kinds[p.kind] = math.max(kinds[p.kind] or 0, near)
            end
        end
        Testbed.Say("note", shot.map, shot.what, #shot.seen, "seen,", bad, "out of place,", under, "under the land")
        if under > 0 then Testbed.Say("failed", shot.map, shot.what, under, "lie under the land") end
        for kind, d in pairs(kinds) do Testbed.Say("failed", shot.map, shot.what, kind, ("%.0f px off"):format(d)) end
        for kind, many in pairs(least[shot.map]) do
            if (had[kind] or 0) < many then Testbed.Say("failed", shot.map, shot.what, kind, (had[kind] or 0) .. " of " .. many .. " are left") end
        end
    end
end
