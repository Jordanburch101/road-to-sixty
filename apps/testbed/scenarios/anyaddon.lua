-- seconds: 75
-- unstopped
-- Any addon that draws on the world map, with Smooth Map (each --addon: Smooth Map, its assets, and the addon with what it needs).
-- All that it shows on the flat map in three zones and on a continent is looked at there first; on the painted map each picture, word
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
            if c ~= SmoothMapCanvas and c:IsVisible() and not c.layerIndex and not SKIP[c.pinTemplate] then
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
    local MAPS = { 1429, 1436, 1426, 1415 }
    Testbed.Land.Go(Drive, 1429)
    Drive.Slash("/sm off")
    local where = {}
    for _, map in ipairs(MAPS) do
        Testbed.Land.Go(Drive, map)
        Drive.Wait(1.5)
        local seen = Seen()
        local s = flat:GetEffectiveScale()
        for _, p in ipairs(seen) do
            p.x, p.y = (p.x / s - flat:GetLeft()) / flat:GetWidth(), (flat:GetTop() - p.y / s) / flat:GetHeight()
        end
        where[map] = seen
    end
    Drive.Slash("/sm on")
    local function Compare(map, what)
        local land, unit = Testbed.Land.Now(SmoothMapCanvas)
        local kinds, n, bad, under, had = {}, 0, 0, 0, {}
        for _, p in ipairs(Seen()) do
            had[p.kind] = (had[p.kind] or 0) + 1
            if p.under then under = under + 1 end
            local least, any = math.huge, false
            for _, q in ipairs(where[map]) do
                if q.kind == p.kind then
                    any = true
                    -- (a part of a mark lies beside its place, as far on either map)
                    local x, y = land(map, q.x, q.y)
                    least = math.min(least, math.sqrt((x - p.x) ^ 2 + (y - p.y) ^ 2))
                end
            end
            if any then
                n = n + 1
                if least > math.max(14, unit * 12) then
                    bad = bad + 1
                    kinds[p.kind] = math.max(kinds[p.kind] or 0, least)
                end
            end
        end
        Testbed.Say("note", map, what, n, "of", #where[map], "seen,", bad, "out of place,", under, "under the land")
        if under > 0 then Testbed.Say("failed", map, what, under, "lie under the land") end
        local was = {}
        for _, q in ipairs(where[map]) do was[q.kind] = (was[q.kind] or 0) + 1 end
        for kind, many in pairs(was) do
            if (had[kind] or 0) < many then Testbed.Say("failed", map, what, kind, (had[kind] or 0) .. " of " .. many .. " are left") end
        end
        for kind, d in pairs(kinds) do Testbed.Say("failed", map, what, kind, ("%.0f px off"):format(d)) end
    end
    for _, map in ipairs(MAPS) do
        Testbed.Land.Go(Drive, map)
        Drive.Wait(1)
        Compare(map, "whole:")
        Drive.Move(SmoothMapCanvas, 0.5, 0.5)
        Drive.Wheel(3)
        Drive.Wait(1)
        if WorldMapFrame:GetMapID() == map then Compare(map, "closer:") end
    end
    Drive.Slash("/sm report")
end
