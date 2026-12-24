local _, ns = ...

-- What moves on the map: the light through the day, the water, the mist and
-- the clouds. An addon has no shaders, so each is a picture that repeats,
-- slid along under a mask of where it lies (Smooth Map Assets' living.py):
--   water   FRAMES pictures of one square of sea, gone round, over every
--           stretch of water in view
--   mist    two sizes of one cloud over the view, under the picture's own map
--           of where mist, ash and the plague's haze lie; clouds have none
-- Each pattern keeps its size on the screen (Sky.Octaves), so it costs the
-- same at any zoom: two sizes are drawn, one passing into the other.

local Living = {}
ns.Living = Living

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\"
local CYCLE = 90                -- seconds a day takes on "cycle"
local EASE = 1.4                -- how fast the light goes after what it should be: most of the way in a second or two
local WAVE_SECONDS = 6          -- the waves' way round their pictures
local WAVE_SIZE = 420           -- screen pixels their pattern is about as wide as
-- The water's maps, and how many picture units a screen pixel may cover for each.
local WATER = { { 6, 5 }, { 4, 22 }, { 2, math.huge } }

-- Time ---------------------------------------------------------------------------

local minute, minuteAt          -- the server's clock when it last ticked, so the seconds between count too
local function ServerHour()
    local h, m = GetGameTime()
    local now, at = GetTime(), h * 60 + m
    if at ~= minute then
        -- (the first minute seen may be half gone: it is not known, so it counts from its start)
        minute, minuteAt = at, now
    end
    return (at + math.min(1, (now - minuteAt) / 60)) / 60
end

-- The hour the map shows.
function Living:Hour()
    local db = ns.db
    if db.time == "hour" then return db.hour % 24 end
    if db.time == "cycle" then return ((self.cycleFrom or 0) + (GetTime() - (self.cycleAt or 0)) * 24 / CYCLE) % 24 end
    return ServerHour()
end

-- Chosen anew: a day that goes round starts from the hour shown.
function Living:Cycle()
    self.cycleFrom, self.cycleAt = self.hour or 12, GetTime()
end

local function Between(a, b, v)
    local t = math.max(0, math.min(1, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)
end

-- Water --------------------------------------------------------------------------

local water = { active = {}, free = {} }

local function CreateWater(parent)
    local w = { parent = parent, mask = parent:CreateMaskTexture() }
    for i = 1, 2 do             -- the two sizes of waves
        local tex = parent:CreateTexture(nil, "ARTWORK", nil, i)
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
        w[i] = tex
    end
    return w
end

local function PlaceWater(key, level, col, row, all, left, top, right, bottom)
    local w = table.remove(water.free) or CreateWater(water.parent)
    -- (its own picture without the gutter: the mask is as large as the texture's whole file)
    local pad = ns.Relief.gutter * ns.Relief:Scale(level)
    w.mask:ClearAllPoints()
    w.mask:SetPoint("TOPLEFT", water.parent, "TOPLEFT", left - pad, pad - top)
    w.mask:SetPoint("BOTTOMRIGHT", water.parent, "TOPLEFT", right + pad, -(bottom + pad))
    if not all then
        w.mask:SetTexture(("%swater\\%d\\%d_%d"):format(MEDIA, level, col, row), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    end
    for i = 1, 2 do
        w[i]:ClearAllPoints()
        w[i]:SetPoint("TOPLEFT", water.parent, "TOPLEFT", left, -top)
        w[i]:SetPoint("BOTTOMRIGHT", water.parent, "TOPLEFT", right, -bottom)
        if w.masked and all then w[i]:RemoveMaskTexture(w.mask) end
        if not (w.masked or all) then w[i]:AddMaskTexture(w.mask) end
    end
    w.masked = not all
    w.left, w.top, w.right, w.bottom = left, top, right, bottom
    water.active[key] = w
end

local function KeepWater(wanted)
    for key, w in pairs(water.active) do
        if not (wanted and wanted[key]) then
            w[1]:Hide()
            w[2]:Hide()
            water.free[#water.free + 1] = w
            water.active[key] = nil
        end
    end
end

-- A level's water as rectangles { left, top, right, bottom, col, row }: a
-- square with a shore in it for each mask, and the open sea between them, and
-- all round the picture, in as few as it takes (no col: no mask).
function water:Stretches(level)
    self.known = self.known or {}
    if self.known[level] then return self.known[level] end
    local R, rows = ns.Relief, SmoothMapAssets.living.water[level].rows
    local side = (R.size - 2 * R.gutter) * R:Scale(level)
    local out, open, last = {}, {}, 0
    local wide = #rows[0]
    for row = 0, #rows do
        local runs = {}
        for from, to in rows[row]:gmatch("()~+()") do
            local key = from .. ":" .. to
            -- (as wide as one that ended just above: the same one, going on)
            local q = open[key]
            if q then
                q[4] = (row + 1) * side
            else
                q = { (from - 1) * side, row * side, (to - 1) * side, (row + 1) * side }
                out[#out + 1] = q
            end
            runs[key] = q
        end
        open, last = runs, (row + 1) * side
        for at in rows[row]:gmatch("()#") do
            out[#out + 1] = { (at - 1) * side, row * side, at * side, (row + 1) * side, at - 1, row }
        end
    end
    local right, far = wide * side, 40000
    out[#out + 1] = { -far, -far, right + far, 0 }
    out[#out + 1] = { -far, last, right + far, last + far }
    out[#out + 1] = { -far, 0, 0, last }
    out[#out + 1] = { right, 0, right + far, last }
    self.known[level] = out
    return out
end

function water:Update(x1, y1, x2, y2, perPixel)
    local maps = SmoothMapAssets.living and SmoothMapAssets.living.water
    if not maps or ns.db.water == 0 then return KeepWater() end
    local R, level = ns.Relief, nil
    for _, w in ipairs(WATER) do
        level = w[1]
        if perPixel <= w[2] then break end
    end
    local wanted = {}
    for i, q in ipairs(self:Stretches(level)) do
        if q[1] < x2 and q[3] > x1 and q[2] < y2 and q[4] > y1 then
            local key = level .. ":" .. i
            wanted[key] = true
            if not self.active[key] then PlaceWater(key, level, q[5], q[6], not q[5], q[1], q[2], q[3], q[4]) end
        end
    end
    KeepWater(wanted)
    self.perPixel = perPixel
    self.dirty = true
end

-- The two sizes of waves for the zoom, each laid out again only when the view
-- has moved. Which picture of the sea shows changes some 16 times a second,
-- and the colour only as the light does: nothing is set every frame.
function water:Draw(now, r, g, b, lit)
    if not (self.perPixel and next(self.active)) then return end
    local frames = SmoothMapAssets.living.frames
    local at = math.floor(now / WAVE_SECONDS * frames)
    local moved, turned = self.dirty, at ~= self.at
    if not (moved or turned or lit) then return end
    self.dirty, self.at = nil, at
    local small, large, share = ns.Sky.Octaves(self.perPixel, WAVE_SIZE)
    -- From far off the sea is only a little alive; close by it is water.
    local strength = ns.db.water * (0.22 + 0.78 * math.min(1, 1.6 / self.perPixel)) * (1 - 0.7 * Between(10, 40, self.perPixel))
    for i, size in ipairs({ small, large }) do
        local on = strength * (i == 1 and 1 - share or share)
        -- (the two sizes out of step, or both would repeat together)
        local file = ("%swaves\\%d"):format(MEDIA, (at + (i - 1) * 41) % frames)
        for _, w in pairs(self.active) do
            local tex = w[i]
            if moved then
                tex:SetShown(on > 0.02)
                local u, v = w.left / size, w.top / size
                local fu, fv = math.floor(u), math.floor(v)
                tex:SetTexCoord(u - fu, w.right / size - fu, v - fv, w.bottom / size - fv)
                tex:SetAlpha(on)
            end
            if on > 0.02 then
                if moved or turned then tex:SetTexture(file, "REPEAT", "REPEAT", "TRILINEAR") end
                if moved or lit then tex:SetVertexColor(r, g, b) end
            end
        end
    end
end

-- Lava and fel --------------------------------------------------------------------
-- A slow glow that wanders over them: the mist's cloud in their colour, laid
-- twice, each going its own way.

local MOLTEN = {
    { name = "lava", colour = { 1, 0.42, 0.10 }, size = 210, x = 0.010, y = 0.006 },
    { name = "fel", colour = { 0.42, 1, 0.16 }, size = 190, x = 0.008, y = 0.009 },
}
local molten = { active = {}, free = {} }

function molten:Update(x1, y1, x2, y2, perPixel)
    local living, wanted = SmoothMapAssets.living, {}
    -- (from far off it would only be a flicker)
    self.much = ns.db.water * (1 - Between(7, 14, perPixel))
    if living and living.lava and self.much > 0 then
        for k, kind in ipairs(MOLTEN) do
            ns.Relief:ForTextures(6, x1, y1, x2, y2, function(col, row, left, top, right, bottom)
                local key = k .. ":" .. col .. ":" .. row
                wanted[key] = true
                if self.active[key] then return end
                local m = table.remove(self.free)
                if not m then
                    m = { mask = self.parent:CreateMaskTexture() }
                    for i = 1, 2 do
                        m[i] = self.parent:CreateTexture(nil, "ARTWORK", nil, 2 + i)
                        m[i]:SetTexture(MEDIA .. "mist\\cloud1", "REPEAT", "REPEAT", "TRILINEAR")
                        m[i]:SetBlendMode("ADD")
                        m[i]:AddMaskTexture(m.mask)
                    end
                end
                m.mask:SetTexture(("%s%s\\6\\%d_%d"):format(MEDIA, kind.name, col, row), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                local pad = ns.Relief.gutter * ns.Relief:Scale(6)
                m.mask:ClearAllPoints()
                m.mask:SetPoint("TOPLEFT", self.parent, "TOPLEFT", left - pad, pad - top)
                m.mask:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", right + pad, -(bottom + pad))
                for i = 1, 2 do
                    m[i]:ClearAllPoints()
                    m[i]:SetPoint("TOPLEFT", self.parent, "TOPLEFT", left, -top)
                    m[i]:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", right, -bottom)
                    m[i]:SetVertexColor(unpack(kind.colour))
                    m[i]:Show()
                end
                m.kind, m.left, m.top, m.side = kind, left, top, right - left
                self.active[key] = m
            end, { levels = living[kind.name] })
        end
    end
    for key, m in pairs(self.active) do
        if not wanted[key] then
            m[1]:Hide()
            m[2]:Hide()
            self.free[#self.free + 1] = m
            self.active[key] = nil
        end
    end
end

function molten:Draw(now)
    for _, m in pairs(self.active) do
        for i = 1, 2 do
            local size = m.kind.size * (i == 1 and 1 or 1.7)
            local way = i == 1 and 1 or -0.8
            local u, v = m.left / size + now * m.kind.x * way, m.top / size - now * m.kind.y * way
            u, v = u - math.floor(u), v - math.floor(v)
            m[i]:SetTexCoord(u, u + m.side / size, v, v + m.side / size)
            m[i]:SetAlpha(self.much * (0.42 + 0.10 * math.sin(now * 0.6 + i * 2)))
        end
    end
end

-- Mist ---------------------------------------------------------------------------

-- Each kind: where it lies, its pattern and colour, its strength, how wide
-- its pattern is on the screen, and how fast it goes (patterns a second).
local AIR = {
    { mask = "mist", cloud = "cloud1", colour = { 1, 1, 1 }, much = 0.85, size = 900, x = 0.0045, y = 0.0016, of = "mist" },
    { mask = "ash", cloud = "cloud1", colour = { 0.40, 0.35, 0.33 }, much = 0.55, size = 800, x = 0.006, y = 0.002, of = "mist" },
    { mask = "haze", cloud = "cloud1", colour = { 0.82, 0.68, 0.46 }, much = 0.45, size = 800, x = 0.004, y = 0.0015, of = "mist" },
    { cloud = "cloud2", colour = { 0.84, 0.92, 1 }, much = 0.17, size = 1300, x = 0.009, y = 0.003, of = "clouds" },
}
local air = {}

local function CreateAir(parent)
    air.parent = parent
    for n, kind in ipairs(AIR) do
        local mask
        if kind.mask then
            mask = parent:CreateMaskTexture()
            mask:SetTexture(MEDIA .. "mist\\" .. kind.mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
            mask:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", ns.Relief.width, -ns.Relief.height)
        end
        air[n] = {}
        for i = 1, 2 do
            local tex = parent:CreateTexture(nil, "ARTWORK", nil, n)
            tex:SetTexture(MEDIA .. "mist\\" .. kind.cloud, "REPEAT", "REPEAT", "TRILINEAR")
            tex:SetSnapToPixelGrid(false)
            tex:SetTexelSnappingBias(0)
            if mask then tex:AddMaskTexture(mask) end
            air[n][i] = tex
        end
    end
end

function air:Update(x1, y1, x2, y2, perPixel)
    self.view = { x1, y1, x2, y2 }
    self.perPixel = perPixel
    for n = 1, #AIR do
        for i = 1, 2 do
            local tex = self[n][i]
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", self.parent, "TOPLEFT", x1, -y1)
            tex:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", x2, -y2)
        end
    end
end

function air:Draw(now, r, g, b, dawn)
    if not self.view then return end
    local x1, y1, x2, y2 = unpack(self.view)
    local tile = 512 / self.perPixel            -- screen pixels a game tile
    for n, kind in ipairs(AIR) do
        local much = kind.much * ns.db[kind.of]
        if kind.mask then
            -- Thicker of a morning, and thinner close by, where one looks at the ground.
            much = much * (0.76 + 0.24 * dawn) * (1 - 0.4 * Between(120, 420, tile))
        else
            -- Clouds are high up: gone close by, and from so far off that they would only be a pattern.
            much = much * (1 - Between(80, 300, tile)) * Between(9, 45, tile)
        end
        local small, large, share = ns.Sky.Octaves(self.perPixel, kind.size)
        for i, size in ipairs({ small, large }) do
            local tex, on = self[n][i], much * (i == 1 and 1 - share or share)
            tex:SetShown(on > 0.005)
            if on > 0.005 then
                -- (the larger goes its own way a little, so the two never move as one sheet)
                local u = x1 / size - now * kind.x * (i == 1 and 1 or 0.7) + n * 0.37
                local v = y1 / size - now * kind.y * (i == 1 and 1 or 1.3) + n * 0.61
                u, v = u - math.floor(u), v - math.floor(v)
                tex:SetTexCoord(u, u + (x2 - x1) / size, v, v + (y2 - y1) / size)
                tex:SetVertexColor(kind.colour[1] * r, kind.colour[2] * g, kind.colour[3] * b)
                tex:SetAlpha(on)
            end
        end
    end
end

-- All of it ------------------------------------------------------------------------

function Living:Create(waterFrame, airFrame)
    water.parent, molten.parent = waterFrame, waterFrame
    CreateAir(airFrame)
    ns.Whirl:Create(waterFrame)
    ns.Flames:Create(airFrame)
    self.light = nil
    self:Cycle()
end

-- As the view moves.
function Living:Update(...)
    water:Update(...)
    molten:Update(...)
    air:Update(...)
    ns.Whirl:Update(...)
    ns.Flames:Update(...)
end

-- Every frame the map is shown. True when the view has to be drawn again.
function Living:Step(elapsed)
    local hour, db = self:Hour(), ns.db
    self.hour = hour
    local r, g, b, dark = ns.Sky.At(hour)
    local deep = db.night
    local to = { 1 + (r - 1) * deep, 1 + (g - 1) * deep, 1 + (b - 1) * deep, dark, ns.Sky.Dawn(hour) }
    local light, lit = self.light, false
    if not light then
        light, lit = to, true
        self.light = light
    else
        -- After a change of the hour by hand the light goes there little by little, not at once.
        local k = 1 - math.exp(-EASE * elapsed * (db.time == "cycle" and 4 or 1))
        for i = 1, 5 do
            if light[i] ~= to[i] then
                lit = true
                light[i] = light[i] + (to[i] - light[i]) * k
                if math.abs(to[i] - light[i]) < 0.002 then light[i] = to[i] end
            end
        end
    end
    local now = GetTime()
    -- Flames are never quite still.
    local flicker = 0.94 + 0.04 * math.sin(now * 7.1) + 0.02 * math.sin(now * 16.7 + 1)
    local again = ns.Ground:Light(light[1], light[2], light[3], light[4] * db.lights * deep * (light[4] > 0 and flicker or 1))
    water:Draw(now, light[1], light[2], light[3], lit)
    molten:Draw(now)
    air:Draw(now, light[1], light[2], light[3], light[5])
    ns.Whirl:Draw(now, elapsed, light[1], light[2], light[3])
    ns.Flames:Draw(now, light[1], light[2], light[3], light[4] * db.lights * deep)
    return ns.Flames:Again() or again
end
