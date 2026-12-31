local _, ns = ...

-- The zone under the pointer glows as by torchlight (#361; Jordan's pick T1,
-- without a border: he tried one in the game and had it taken off). The light
-- begins at the pointer and runs out over the land to the zone's edges.
--
-- It is the zone's own land drawn once more and added to itself, in a torch's
-- colour, so that hills and trees light up rather than lie under a haze. It
-- is under three masks: the zone's shape, the disc it has reached, and where
-- fires burn. The last there is twice, on a frame each, and the two flicker
-- each in their own time.
--
-- Where the fog of war's paper lies (Fog.lua) it is the paper that lights up,
-- the same way, on frames over it: the land's own light is under the paper,
-- and drawn over it would show what isn't found yet.
--
-- ns.GlowShapes (GlowShapes.lua, scripts/glow.py) has each zone's box, and
-- Glow/<map>.blp is its mask. Two lights are enough: one goes out while the
-- next comes.
--
-- The shapes are what one takes a zone for by the look of the map, not quite
-- what the game does: by that the snow west of Dun Morogh is the Wetlands'
-- (its "Great Sea"). ns.GlowLand has whose each spot is by them:
--   [continent] = { zones = { map, ... }, rows = { [row] = "2:311;0:540;..." } }
-- by 33 yards from the continent's north west corner, a row being runs of a
-- zone's number (0: none) and the column each goes up to.

local Glow = {}
ns.Glow = Glow

local ART = "Interface\\AddOns\\SmoothMap\\Glow\\"
local SPREADS = 0.85            -- seconds until all the land is lit
local FADES = 0.45              -- and in which it goes out
local LEAN = 0.82               -- the disc lies on the leaning ground
local TORCH = { 1, 0.60, 0.22 }
local PAPER = 0.4               -- how much of the light the fog of war's paper gives back: it is pale, and all of it was glaring
local DAY, NIGHT = 0.46, 0.78   -- how strong the light is
local HAZE = 0.13               -- and how much of it shows on what is black
local EVERY = 1 / 30            -- once it has settled it moves only so often: it flickers slowly
local AT_ONCE = 8               -- pieces of land lit up in a frame
-- How much of the window the zone may fill before its light goes (the land is all one sees then), and from how small it comes, in
-- frame units.
local FILLS, SMALL = { 1.5, 2.4 }, { 45, 75 }

-- What levels a zone is for. Forever's client has none (C_Map.GetMapLevels gives 0 for all), so these are the ones known of
-- the old world, and of its new zones where players agree. One left out shows none: Shen'dralas (2652) is still disputed.
local LEVELS = {
    [1411] = { 1, 10 }, [1412] = { 1, 10 }, [1420] = { 1, 10 }, [1426] = { 1, 10 }, [1429] = { 1, 10 }, [1438] = { 1, 10 }, [2521] = { 1, 12 },
    [1421] = { 10, 20 }, [1432] = { 10, 20 }, [1436] = { 10, 20 }, [1439] = { 10, 20 }, [1413] = { 10, 25 },
    [1433] = { 15, 25 }, [1442] = { 15, 27 }, [1431] = { 18, 30 }, [1440] = { 18, 30 }, [1424] = { 20, 30 }, [1437] = { 20, 30 },
    [1441] = { 25, 35 }, [1416] = { 30, 40 }, [1417] = { 30, 40 }, [1443] = { 30, 40 }, [1434] = { 30, 45 },
    [1418] = { 35, 45 }, [1435] = { 35, 45 }, [1445] = { 35, 45 }, [2548] = { 35, 45 }, [1425] = { 40, 50 }, [1444] = { 40, 50 }, [1446] = { 40, 50 },
    [1427] = { 45, 50 }, [1419] = { 45, 55 }, [1447] = { 45, 55 }, [1448] = { 48, 55 }, [1449] = { 48, 55 }, [1428] = { 50, 58 },
    [1422] = { 51, 58 }, [1423] = { 53, 60 }, [1452] = { 53, 60 }, [1430] = { 55, 60 }, [1451] = { 55, 60 }, [2482] = { 60, 60 },
}

local max, min, sin, sqrt = math.max, math.min, math.sin, math.sqrt

local function Ease(t) return 1 - (1 - min(1, max(0, t))) ^ 3 end
local function Smooth(t)
    t = min(1, max(0, t))
    return t * t * (3 - 2 * t)
end
local function Ramp(v, r) return min(1, max(0, (v - r[1]) / (r[2] - r[1]))) end

-- "1-10" of a zone, or nil where none is known. What the game says goes first, should it ever.
function Glow:Levels(map)
    local low, high
    if C_Map.GetMapLevels then low, high = C_Map.GetMapLevels(map) end
    if not (low and high and low > 0 and high > 0) then
        local own = LEVELS[map]
        if not own then return end
        low, high = own[1], own[2]
    end
    return low == high and tostring(low) or low .. "\226\128\147" .. high
end

-- The zone a place in the world is in, by the shapes, or nil.
local CELL = 1600 / 3 / 16
local laid = {}                 -- [continent] = { [row] = { number, end, number, end, ... } }
function Glow:At(continent, x, y)
    local own = ns.GlowLand[continent]
    if not own then return end
    local rows = laid[continent] or {}
    laid[continent] = rows
    local row, col = math.floor(512 - x / CELL), math.floor(512 - y / CELL)
    local runs = rows[row]
    if not runs then
        runs = {}
        for number, ends in (own.rows[row] or ""):gmatch("(%d+):(%d+)") do
            runs[#runs + 1] = tonumber(number)
            runs[#runs + 1] = tonumber(ends)
        end
        rows[row] = runs
    end
    if col < 0 then return end
    for i = 1, #runs, 2 do
        if col < runs[i + 1] then return own.zones[runs[i]] end
    end
end

local over                      -- the frame both lights are on: over the mist, which else took their colour
local above                     -- and the one for the light on the paper, over that
local lights = {}

local function Mask(frame, file)
    local mask = ns.Soft(frame:CreateMaskTexture())
    if file then mask:SetTexture(ART .. file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR") end
    return mask
end

local function Box(region, box)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", over, "TOPLEFT", box[1], -box[2])
    region:SetPoint("BOTTOMRIGHT", over, "TOPLEFT", box[1] + box[3], -(box[2] + box[4]))
end

local function New()
    local light = { passes = {}, papers = {}, here = 0, seen = {}, wanted = {}, lit = {} }
    light.shape, light.disc = Mask(over), Mask(over, "disc")
    for i = 1, 2 do
        local frame = ns.Ground.Over(over, 0)
        local fires = Mask(over, "fires" .. i)
        local pool = ns.Ground.CreatePool(frame, "ARTWORK", "ADD")
        pool.whole, pool.fires, pool.masks = frame, fires, { light.shape, light.disc, fires }
        pool:Tint(unpack(TORCH))
        light.passes[i] = pool
        local paper = ns.Ground.CreatePool(ns.Ground.Over(above, 0), "ARTWORK", "ADD")
        paper.whole, paper.masks = paper.parent, pool.masks
        paper:Tint(TORCH[1] * PAPER, TORCH[2] * PAPER, TORCH[3] * PAPER)
        light.papers[i] = paper
    end
    -- (these two have nothing of the land in them, so they lie over the paper too)
    light.ring = ns.Soft(light.papers[1].parent:CreateTexture(nil, "OVERLAY"))
    light.ring:SetTexture(ART .. "ring", "CLAMP", "CLAMP", "TRILINEAR")
    light.ring:SetBlendMode("ADD")
    light.ring:AddMaskTexture(light.shape)
    -- (a little of the light's own, for dark woods: they have next to none to give back)
    light.haze = ns.Soft(light.papers[2].parent:CreateTexture(nil, "OVERLAY"))
    light.haze:SetColorTexture(unpack(TORCH))
    light.haze:SetBlendMode("ADD")
    for _, mask in ipairs(light.passes[2].masks) do light.haze:AddMaskTexture(mask) end
    light.haze:SetAlpha(HAZE)
    return light
end

-- Lights a zone up from the pointer, at x, y.
local function Begin(light, map, box, x, y)
    light.map, light.box, light.t, light.here, light.going, light.wait = map, box, 0, 1, nil, 0
    light.x, light.y = x, y
    -- (as far as the furthest corner of its box)
    local dx, dy = max(x - box[1], box[1] + box[3] - x), max(y - box[2], box[2] + box[4] - y) / LEAN
    light.far = sqrt(dx * dx + dy * dy)
    light.shape:SetTexture(ART .. map, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
    Box(light.shape, box)
    Box(light.haze, box)
    for _, pool in ipairs(light.passes) do Box(pool.fires, box) end
    for _, region in ipairs({ light.disc, light.ring }) do
        region:ClearAllPoints()
        region:SetPoint("CENTER", over, "TOPLEFT", x, -y)
    end
    light.disc.much, light.level, light.stamp = nil, nil, nil
end

local function End(light)
    light.map, light.going, light.here = nil, nil, 0
    light.ring:Hide()
    for i, pool in ipairs(light.passes) do
        for _, each in ipairs({ pool, light.papers[i] }) do
            each:Keep()
            each:Fade(0)
        end
    end
end

-- The paper to light up, whenever other pieces of it show.
local function Paper(light)
    if light.stamp == ns.Fog.stamp then return end
    light.stamp = ns.Fog.stamp
    local lit = wipe(light.lit)
    for _, pool in ipairs(light.papers) do
        ns.Fog:Light(pool, lit, light.box)
        pool:Keep(lit)
    end
end

-- The land to light up: what the view shows of the zone, those pieces first that the light comes to first.
local function Land(light)
    local view, box, level = ns.Ground.seen, light.box, ns.Ground.level
    if not (view and level) then return end
    local side = ns.Ground.Side(level)
    local x1, y1 = max(view[1], box[1]), max(view[2], box[2])
    local x2, y2 = min(view[3], box[1] + box[3]), min(view[4], box[2] + box[4])
    if ns.Ground.Same(light.seen, level, side, x1, y1, x2, y2) and light.level == level and not light.more then return end
    light.level, light.more = level, nil
    local wanted, new = wipe(light.wanted), {}
    if x1 < x2 and y1 < y2 then
        ns.Relief:ForTextures(level, x1, y1, x2, y2, function(col, row, left, top, right, bottom)
            local key = level .. ":" .. col .. ":" .. row
            wanted[key] = true
            if not light.passes[1].active[key] then
                local dx = max(left - light.x, light.x - right, 0)
                local dy = max(top - light.y, light.y - bottom, 0)
                new[#new + 1] = { dx * dx + dy * dy, key, col, row, left, top, right, bottom }
            end
        end)
    end
    if #new > 1 then table.sort(new, function(a, b) return a[1] < b[1] end) end
    for i, q in ipairs(new) do
        if i > AT_ONCE then
            light.more = true
            break
        end
        local file, near, far = ns.Relief:File(level, q[3], q[4])
        for _, pool in ipairs(light.passes) do pool:Place(q[2], file, near, far, 0, q[5], q[6], q[7], q[8]) end
    end
    for _, pool in ipairs(light.passes) do pool:Keep(wanted) end
end

local function Frame(light, elapsed, much)
    light.t = light.t + elapsed
    light.here = min(1, max(0, light.here + (light.going and -elapsed or elapsed) / FADES))
    if light.going and light.here == 0 then return End(light) end
    local t = light.t
    if much > 0 then
        Land(light)
        Paper(light)
    end
    -- (once it has settled, not in every frame: but at once when the view has changed)
    light.wait = light.wait + elapsed
    if t > SPREADS and light.here == 1 and light.wait < EVERY and light.much == much then return end
    light.wait, light.much = 0, much
    local strength = Smooth(light.here) * much
    local reach = Ease(t / SPREADS) * light.far
    if light.disc.much ~= reach then
        light.disc.much = reach
        -- (the disc is whole out to four fifths of its picture)
        local wide = max(1, reach * 2 / 0.82)
        light.disc:SetSize(wide, wide * LEAN)
        light.ring:SetSize(max(1, reach * 2 / 0.88), max(1, reach * 2 / 0.88) * LEAN)
    end
    local front = 0.3 * strength * (1 - Smooth((t - 0.5) / 0.35))
    light.ring:SetShown(front > 0.01)
    light.ring:SetAlpha(front)
    local dark = ns.Living.light and ns.Living.light[4] * ns.db.night or 0
    local base = (DAY + (NIGHT - DAY) * dark) * strength
    local one = min(1, base * (0.5 + 0.055 * sin(t * 2.3) + 0.03 * sin(t * 5.1 + 1)))
    local two = min(1, base * (0.5 + 0.055 * sin(t * 1.7 + 2) + 0.03 * sin(t * 6.3)))
    light.passes[1]:Fade(one)
    light.passes[2]:Fade(two)
    light.papers[1]:Fade(one)
    light.papers[2]:Fade(two)
    if light.going then return end
    ns.Names:Below(light.map, light.text, Smooth((t - 0.25) / 0.35) * strength)
end

-- Each frame. zone: the one to light up, if any; x, y: the pointer's place on the picture; zoom: frame units a picture unit;
-- wide, high: the window; moved: the view is on its way, so nothing new begins.
-- (A city's own light goes as any of it opens: it is the roofs that are lit, and they are gone.)
local CITIES = { [1453] = true, [1454] = true, [1457] = true }
function Glow:Step(elapsed, zone, x, y, zoom, wide, high, moved)
    if not over then return end
    if not ns.db.glow then zone = nil end
    local now = self.now
    if now and now.map ~= zone then
        now.going, self.now = true, nil
        ns.Names:Below()
        now = nil
    end
    if zone and not now then
        for _, light in ipairs(lights) do
            -- (back before it had gone out: it comes up again as it was)
            if light.map == zone then light.going, now = nil, light end
        end
        local shape = not now and not moved and x and ns.GlowShapes[zone]
        if shape then
            now = lights[1] and (not lights[1].map and lights[1] or lights[2] and (not lights[2].map or lights[2].here < lights[1].here) and lights[2])
            if not now then
                if #lights < 2 then
                    now = New()
                    lights[#lights + 1] = now
                else
                    now = lights[1]
                end
            end
            if now.map then End(now) end
            Begin(now, zone, shape, x, y)
            local levels = self:Levels(zone)
            now.text = levels and ("%s %s"):format(LEVEL, levels) or nil
        end
        self.now = now
    end
    for _, light in ipairs(lights) do
        if light.map then
            local box = light.box
            local much = (1 - Ramp(max(box[3] * zoom / wide, box[4] * zoom / high), FILLS)) * Ramp(max(box[3], box[4]) * zoom, SMALL)
            -- (one under the fog of war's paper opens unseen: there it is the paper that is lit, and it stays)
            if CITIES[light.map] and not ns.Fog:Hidden(light.x, light.y) then much = much * (1 - ns.Places:Opened(light.map)) end
            Frame(light, elapsed, much)
        end
    end
end

-- The map is closed, or another is shown in its place.
function Glow:Stop()
    self.now = nil
    for _, light in ipairs(lights) do
        if light.map then End(light) end
    end
    if over then ns.Names:Below() end
end

-- layer: a frame in picture units over all that lives on the land; paper: one over the fog of war's.
function Glow:Create(layer, paper)
    over, above = layer, paper
    self.lights = lights        -- (for the test)
end
