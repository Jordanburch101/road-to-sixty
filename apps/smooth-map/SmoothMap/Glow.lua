local _, ns = ...

-- The zone under the pointer glows as by torchlight, with a line of golden
-- light round it (#361; Jordan's picks, T1 and M1). It catches at the border
-- where the pointer came in and runs out over the land, while two sparks
-- draw the border both ways round, meet on its far side with a flash, and
-- leave three lights going round it and embers rising off it.
--
-- The light is the zone's own land drawn once more and added to itself, in
-- a torch's colour, so that hills and trees light up rather than lie under a
-- haze. It is under three masks: the zone's shape, the disc it has reached,
-- and where fires burn. The last there is twice, on a frame each, and the two
-- flicker each in their own time.
--
-- ns.GlowShapes (GlowShapes.lua, scripts/glow.py) has each zone's box and its
-- outline; Glow/<map>.blp is its mask. Two lights are enough: one goes out
-- while the next comes.

local Glow = {}
ns.Glow = Glow

local ART = "Interface\\AddOns\\SmoothMap\\Glow\\"
local MOVES = 0.95              -- seconds until the sparks meet
local SPREADS = 0.85            -- and until all the land is lit
local FADES = 0.45              -- and in which it goes out
local LEAN = 0.82               -- the disc lies on the leaning ground
local TORCH, GOLD = { 1, 0.60, 0.22 }, { 1, 0.62, 0.20 }
local DAY, NIGHT = 0.46, 0.78   -- how strong the light is
local EVERY = 1 / 30            -- once it has settled it moves only so often: it flickers slowly
local AT_ONCE = 8               -- pieces of land lit up in a frame
local EMBERS, BITS, LIGHTS = 24, 10, 3
local ROUND = 0.085             -- how much of the border the lights go in a second
local TAIL, RACE = 0.08, 0.12   -- how much of it their tails take, and the first sparks'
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

local abs, exp, floor, max, min, sin, sqrt = math.abs, math.exp, math.floor, math.max, math.min, math.sin, math.sqrt
local TURN = 2 * math.pi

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

-- A zone's outline as points, read from its text the first time: { x, y, x, y, ... } of each piece.
local read = {}
local function Shape(map)
    if read[map] then return read[map] end
    local own = ns.GlowShapes[map]
    if not own then return end
    local shape = { left = own[1], top = own[2], wide = own[3], high = own[4], lines = {} }
    for i = 5, #own do
        local points = {}
        for x, y in own[i]:gmatch("(-?%d+),(-?%d+)") do
            points[#points + 1] = tonumber(x)
            points[#points + 1] = tonumber(y)
        end
        shape.lines[#shape.lines + 1] = points
    end
    read[map] = shape
    return shape
end

local over                      -- the frame both lights are on: over the mist, which else took their colour
local lights = {}

local function Mask(frame, file)
    local mask = ns.Soft(frame:CreateMaskTexture())
    if file then mask:SetTexture(ART .. file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR") end
    return mask
end

local function Box(region, shape)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", over, "TOPLEFT", shape.left, -shape.top)
    region:SetPoint("BOTTOMRIGHT", over, "TOPLEFT", shape.left + shape.wide, -(shape.top + shape.high))
end

local function New()
    local light = { lines = {}, sparks = {}, passes = {}, here = 0, seen = {}, wanted = {} }
    light.shape, light.disc = Mask(over), Mask(over, "disc")
    for i = 1, 2 do
        local frame = ns.Ground.Over(over, 0)
        local fires = Mask(over, "fires" .. i)
        local pool = ns.Ground.CreatePool(frame, "ARTWORK", "ADD")
        pool.whole, pool.fires, pool.masks = frame, fires, { light.shape, light.disc, fires }
        pool:Tint(unpack(TORCH))
        light.passes[i] = pool
    end
    light.ring = ns.Soft(light.passes[1].parent:CreateTexture(nil, "OVERLAY"))
    light.ring:SetTexture(ART .. "ring", "CLAMP", "CLAMP", "TRILINEAR")
    light.ring:SetBlendMode("ADD")
    light.ring:AddMaskTexture(light.shape)
    -- (the soft light along the border, on its inside)
    light.edge = ns.Soft(light.passes[1].parent:CreateTexture(nil, "OVERLAY"))
    light.edge:SetBlendMode("ADD")
    light.edge:SetVertexColor(unpack(GOLD))
    light.edge:AddMaskTexture(light.disc)
    light.frame = ns.Ground.Over(over, 1)
    light.frame:Hide()
    -- (where each ember rises, how long it lives, how it drifts: the same each time)
    light.embers = {}
    for i = 1, EMBERS do
        light.embers[i] = { (i * 0.618034) % 1, 1.1 + (i * 0.377) % 1.3, ((i * 0.271) % 1) * 2 - 1, (i * 0.733) % 1 }
    end
    return light
end

-- A round spark of the light's, by its number: at a place of the picture, so many frame units across.
local function Spark(light, n, x, y, size, alpha, zoom)
    local tex = light.sparks[n]
    if alpha < 0.01 then
        if tex and tex.on then
            tex.on = false
            tex:Hide()
        end
        return
    end
    if not tex then
        tex = ns.Soft(light.frame:CreateTexture(nil, "OVERLAY"))
        tex:SetTexture(ART .. "spark", "CLAMP", "CLAMP", "TRILINEAR")
        tex:SetBlendMode("ADD")
        light.sparks[n] = tex
    end
    if not tex.on then
        tex.on = true
        tex:Show()
    end
    size = size / zoom
    if tex.size ~= size then
        tex.size = size
        tex:SetSize(size, size)
    end
    tex:SetPoint("CENTER", light.frame, "TOPLEFT", x, -y)
    tex:SetAlpha(min(1, alpha))
end

-- A place so far round the border, 0 to 1 and round again.
local function Along(light, at)
    local p, n = light.points, light.many
    at = at % 1 * n
    local i = floor(at)
    local part, j = at - i, (i + 1) % n
    i = i % n
    return p[i * 2 + 1] * (1 - part) + p[j * 2 + 1] * part, p[i * 2 + 2] * (1 - part) + p[j * 2 + 2] * part
end

-- Lights a zone up from where the pointer, at x, y, is nearest to its border.
local function Begin(light, map, shape, x, y)
    light.map, light.box, light.t, light.here, light.going, light.wait = map, shape, 0, 1, nil, 0
    light.points = shape.lines[1]
    light.many = #light.points / 2
    local p, best, least = light.points, 0, math.huge
    for i = 0, light.many - 1 do
        local dx, dy = p[i * 2 + 1] - x, p[i * 2 + 2] - y
        local far = dx * dx + dy * dy
        if far < least then best, least = i, far end
    end
    light.start = best / light.many
    light.x, light.y = p[best * 2 + 1], p[best * 2 + 2]
    local far = 0
    for _, points in ipairs(shape.lines) do
        for i = 1, #points, 2 do
            local dx, dy = points[i] - light.x, (points[i + 1] - light.y) / LEAN
            far = max(far, dx * dx + dy * dy)
        end
    end
    light.far = sqrt(far) * 1.05
    light.shape:SetTexture(ART .. map, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
    Box(light.shape, shape)
    light.edge:SetTexture(ART .. map, "CLAMP", "CLAMP", "TRILINEAR")
    Box(light.edge, shape)
    for _, pool in ipairs(light.passes) do Box(pool.fires, shape) end
    for _, region in ipairs({ light.disc, light.ring }) do
        region:ClearAllPoints()
        region:SetPoint("CENTER", over, "TOPLEFT", light.x, -light.y)
    end
    light.disc.much = nil
    -- (its lines, one after another, those of the islands last)
    local n = 0
    for piece, points in ipairs(shape.lines) do
        local many = #points / 2
        for i = 0, many - 1 do
            n = n + 1
            local line = light.lines[n] or { alpha = 0 }
            light.lines[n] = line
            local j = (i + 1) % many
            line.x1, line.y1, line.x2, line.y2 = points[i * 2 + 1], points[i * 2 + 2], points[j * 2 + 1], points[j * 2 + 2]
            line.at, line.first, line.laid = i / many, piece == 1, false
        end
    end
    light.lit, light.zoom = n, nil
    light.frame:SetAlpha(1)
    light.frame:Show()
    light.level = nil
end

local function End(light)
    light.map, light.going, light.here = nil, nil, 0
    light.frame:Hide()
    light.ring:Hide()
    for _, pool in ipairs(light.passes) do
        pool:Keep()
        pool:Fade(0)
    end
    for _, line in ipairs(light.lines) do
        if line.art and line.alpha > 0 then line.art:SetAlpha(0) end
        line.alpha = 0
    end
    for n in pairs(light.sparks) do Spark(light, n, 0, 0, 1, 0, 1) end
end

-- The land to light up: what the view shows of the zone, those pieces first that the light comes to first.
local function Land(light)
    local view, box, level = ns.Ground.seen, light.box, ns.Ground.level
    if not (view and level) then return end
    local side = ns.Ground.Side(level)
    local x1, y1 = max(view[1], box.left), max(view[2], box.top)
    local x2, y2 = min(view[3], box.left + box.wide), min(view[4], box.top + box.high)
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

local function Border(light, t, run, zoom, strength)
    local lit, start = t - MOVES, light.start
    local grow = Smooth(lit / 0.5)
    local race = t < MOVES + 0.1
    local w1, w2 = t * 5.9, t * 3.9
    local thick = 13 / zoom
    local anew = light.zoom ~= zoom
    light.zoom = zoom
    for n = 1, light.lit do
        local line = light.lines[n]
        local e
        if line.first then
            local round = (line.at - start) % 1
            local away = min(round, 1 - round) * 2
            local up = min(1, max(0, (run * 1.08 - away) * 14))         -- (past the end, or where they meet stays dark)
            e = 0
            if up > 0 then
                local a = line.at * TURN
                e = 0.72 * up * (0.62 + 0.38 * (0.5 + 0.5 * sin(a * 9 - w1)) * (0.5 + 0.5 * sin(a * 4 + w2)))
                if race then
                    local behind = (run - away) / 2
                    if behind >= 0 and behind < RACE then e = e + 0.6 * (1 - behind / RACE) ^ 2 end
                end
                if grow > 0 then
                    for z = 0, LIGHTS - 1 do
                        local behind = (start + 0.5 + z / LIGHTS + lit * ROUND - line.at) % 1
                        if behind < TAIL then e = e + 0.5 * (1 - behind / TAIL) ^ 2 * grow end
                    end
                end
            end
        else
            e = 0.42 * Smooth((t - 0.5) / 0.6)
        end
        e = min(1, e) * strength
        local art = line.art
        if e > 0 and not art then
            art = ns.Soft(light.frame:CreateLine(nil, "ARTWORK"))
            art:SetTexture(ART .. "line", "CLAMP", "CLAMP", "TRILINEAR")
            art:SetBlendMode("ADD")
            line.art = art
        end
        if art then
            if e > 0 and not line.laid then
                line.laid = true
                art:SetStartPoint("TOPLEFT", light.frame, line.x1, -line.y1)
                art:SetEndPoint("TOPLEFT", light.frame, line.x2, -line.y2)
                line.thick = nil
            end
            if (anew or not line.thick) and e > 0 and line.thick ~= thick then
                line.thick = thick
                art:SetThickness(thick)
            end
            if abs(e - line.alpha) > 0.012 or e == 0 and line.alpha > 0 then
                line.alpha = e
                art:SetAlpha(e)
            end
        end
    end
end

local function Sparks(light, t, run, zoom, strength)
    -- The two that draw the border, and where they meet.
    local race = t < MOVES + 0.1 and strength or 0
    for i, way in ipairs({ 1, -1 }) do
        local x, y = Along(light, light.start + way * run / 2)
        Spark(light, i, x, y, 66, 0.95 * race, zoom)
    end
    local v = (t - MOVES + 0.02) / 0.67
    local flash = v > 0 and v < 1 and strength or 0
    local x, y = Along(light, light.start + 0.5)
    Spark(light, 3, x, y, 110 + 140 * v, 0.9 * (1 - v) ^ 2 * flash, zoom)
    for i = 1, BITS do
        local a = i / BITS * TURN + 0.2
        local out = (14 + 34 * (i % 3 + 1) / 3) * Ease(v) / zoom
        Spark(light, 3 + i, x + math.cos(a) * out, y + sin(a) * out * LEAN - 6 * v / zoom, 20, 0.8 * (1 - min(1, max(0, v))) ^ 1.5 * flash, zoom)
    end
    -- What goes round it for as long as it is lit.
    local lit = t - MOVES
    local grow = Smooth(lit / 0.5) * strength
    for z = 1, LIGHTS do
        local lx, ly = Along(light, light.start + 0.5 + (z - 1) / LIGHTS + lit * ROUND)
        Spark(light, 3 + BITS + z, lx, ly, 42, 0.8 * grow, zoom)
    end
    for i, ember in ipairs(light.embers) do
        local age = (t / ember[2] / 1.6 + ember[4]) % 1
        local round = (ember[1] - light.start) % 1
        local up = min(1, max(0, (run - min(round, 1 - round) * 2) * 14))
        local ex, ey = Along(light, ember[1])
        local e = up * sin(math.pi * age) ^ 1.2 * (0.65 + 0.35 * sin(ember[4] * 6 + t * (6 + 5 * ember[4])))
        Spark(light, 3 + BITS + LIGHTS + i, ex + ember[3] * 7 * sin(age * 3 + ember[4] * 6) / zoom, ey - age * 26 / zoom, 12 + 7 * ember[4], 0.8 * e * strength, zoom)
    end
end

local function Frame(light, elapsed, zoom, much)
    light.t = light.t + elapsed
    light.here = min(1, max(0, light.here + (light.going and -elapsed or elapsed) / FADES))
    if light.going and light.here == 0 then return End(light) end
    local t = light.t
    Land(light)
    -- (once it has settled, not in every frame: but at once when the view has changed)
    light.wait = light.wait + elapsed
    if t > MOVES + 0.8 and light.here == 1 and light.wait < EVERY and light.zoom == zoom and light.much == much then return end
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
    if t > MOVES then base = base * (1 + 0.55 * exp(-(t - MOVES) * 4.5)) end       -- (a beat of light as the sparks meet)
    light.edge:SetAlpha(min(1, base * 0.75))
    light.passes[1]:Fade(min(1, base * (0.5 + 0.055 * sin(t * 2.3) + 0.03 * sin(t * 5.1 + 1))))
    light.passes[2]:Fade(min(1, base * (0.5 + 0.055 * sin(t * 1.7 + 2) + 0.03 * sin(t * 6.3))))
    local run = Smooth(t / MOVES)
    Border(light, t, run, zoom, strength)
    Sparks(light, t, run, zoom, strength)
    if light.going then return end
    ns.Names:Below(light.map, light.text, Smooth((t - 0.25) / 0.35) * strength)
end

-- Each frame. zone: the one to light up, if any; x, y: the pointer's place on the picture; zoom: frame units a picture unit;
-- wide, high: the window; moved: the view is on its way, so nothing new begins.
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
        local shape = not now and not moved and x and Shape(zone)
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
            local much = (1 - Ramp(max(box.wide * zoom / wide, box.high * zoom / high), FILLS)) * Ramp(max(box.wide, box.high) * zoom, SMALL)
            Frame(light, elapsed, zoom, much)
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

-- layer: a frame in picture units over all that lives on the land.
function Glow:Create(layer)
    over = layer
    self.lights, self.Shape = lights, Shape        -- (for the test)
end
