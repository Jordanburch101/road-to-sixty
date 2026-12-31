-- seconds: 100
-- unstopped
-- Smooth Map opened and closed ninety times, on and off, large and small, its settings turned through, zones pointed at
-- all over (--addon for it and its assets): nothing it makes may pile up. Frames, pictures and memory are counted after a first
-- round and after the last.
-- (by a function of its own: the simulator loses a local of whoever sets a field of a frame)
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, world = canvas.map, WorldMapFrame
    Set("IsMouseOver", function() return true end)
    local function Count()
        local frames, regions, kinds = 0, 0, {}
        local function Look(f)
            frames, regions = frames + 1, regions + f:GetNumRegions()
            for _, r in ipairs({ f:GetRegions() }) do
                local file = r:IsObjectType("Texture") and tostring(r:GetTexture() or r:GetAtlas() or "a colour") or r:GetObjectType()
                file = file:gsub("[%d_]+$", ""):gsub("%d+\\?$", ""):sub(-34)
                kinds[file] = (kinds[file] or 0) + 1
            end
            for _, c in ipairs({ f:GetChildren() }) do Look(c) end
        end
        Look(world)
        collectgarbage() collectgarbage()
        return frames, regions, collectgarbage("count"), kinds
    end
    local PLACES = { { 38900, 14700, 0.3 }, { 38000, 11500, 0.1 }, { 18000, 14000, 0.2 }, { 20000, 9000, 0.6 }, { 26000, 14500, 0.05 }, { 39500, 8000, 1.5 }, { 21000, 17000, 0.4 }, { 31500, 17500, 0.15 } }
    local function Round(quick)
        for i, p in ipairs(PLACES) do
            map:Look(p[1], p[2], p[3])
            Drive.Move(canvas, 0.2 + 0.075 * i, 0.5)
            Drive.Wait(quick and 0.1 or 0.5)
        end
    end
    local function Open() world:Hide() Drive.Wait(0.03) Drive.Slash("/sm") Drive.Wait(0.05) end
    local function Settings()
        canvas.settings:Toggle()
        for i = 1, canvas.settings.panel.pages do canvas.settings.panel.Turn(i) Drive.Wait(0.02) end
        canvas.settings:Toggle()
    end
    local function Sizes()
        world:HandleUserActionMaximizeSelf() Drive.Wait(0.1)
        Round(true)
        world:HandleUserActionMinimizeSelf() Drive.Wait(0.1)
    end
    local function Switch() Drive.Slash("/sm off") Drive.Wait(0.05) Drive.Slash("/sm on") Drive.Wait(0.05) end
    Round() Open() Settings() Sizes() Switch() Round() Open()
    Drive.Slash("/sm changes") Drive.Wait(0.2)
    map:Look(38900, 14700, 0.3)
    Drive.Wait(1)
    local f1, r1, m1 = Count()
    for i = 1, 40 do
        Open()
        if i % 10 == 0 then Settings() Switch() end
        if i % 20 == 0 then Sizes() Round(true) end
    end
    map:Look(38900, 14700, 0.3)
    Drive.Wait(1)
    local f2, r2, m2, k2 = Count()
    for i = 1, 40 do
        Open()
        if i % 10 == 0 then Settings() Switch() end
        if i % 20 == 0 then Sizes() Round(true) end
    end
    map:Look(38900, 14700, 0.3)
    Drive.Wait(1)
    local f3, r3, m3, k3 = Count()
    Testbed.Say("note", ("frames %d, %d, %d; pictures %d, %d, %d; memory %.0f, %.0f, %.0f kB"):format(f1, f2, f3, r1, r2, r3, m1, m2, m3))
    for kind, n in pairs(k3) do if n ~= (k2[kind] or 0) then Testbed.Say("note", "more or fewer of", kind, k2[kind] or 0, n) end end
    assert(f3 - f2 < 5, "frames pile up")
    -- (more are made where more boats are about, or more water is laid out ahead, than ever before: a wake alone has 102)
    assert(r3 - r2 < 800, "pictures pile up")
    assert(m3 - m2 < 600, "memory piles up")
end
