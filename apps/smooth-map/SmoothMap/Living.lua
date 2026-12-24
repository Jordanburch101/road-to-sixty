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
local WAVE_SECONDS = 5.5        -- the waves' way round their pictures
local FINE_WATER = 5            -- picture units a screen pixel: past this the coarser map of the water does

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

function water:Update(x1, y1, x2, y2, perPixel)
    local maps = SmoothMapAssets.living and SmoothMapAssets.living.water
    if not maps or ns.db.water == 0 then return KeepWater() end
    local R, level = ns.Relief, perPixel > FINE_WATER and 4 or 6
    local side = (R.size - 2 * R.gutter) * R:Scale(level)
    local wanted = {}
    for row = math.floor(y1 / side), math.floor(y2 / side) do
        local have = maps[level].rows[row]
        for col = math.floor(x1 / side), math.floor(x2 / side) do
            -- (past the picture's edge there is only sea)
            local what = have and col >= 0 and col < #have and have:sub(col + 1, col + 1) or "~"
            if what ~= "." then
                local key = level .. ":" .. col .. ":" .. row
                wanted[key] = true
                if not self.active[key] then
                    PlaceWater(key, level, col, row, what == "~", col * side, row * side, (col + 1) * side, (row + 1) * side)
                end
            end
        end
    end
    KeepWater(wanted)
    self.perPixel = perPixel
    self.dirty = true
end

function water:Draw(now, r, g, b)
    if not (self.perPixel and next(self.active)) then return end
    local living = SmoothMapAssets.living
    local small, large, share = ns.Sky.Octaves(self.perPixel)
    -- From far off the sea is only a little alive; close by it is water.
    local strength = ns.db.water * (0.35 + 0.65 * math.min(1, 2.5 / self.perPixel))
    local at = now / WAVE_SECONDS * living.frames
    for i, size in ipairs({ small, large }) do
        local on = strength * (i == 1 and 1 - share or share)
        -- (the two sizes out of step, or both would repeat together)
        local file = ("%swaves\\%d"):format(MEDIA, math.floor(at + (i - 1) * 17) % living.frames)
        local dx, dy = now * 0.006 % 1, now * 0.004 % 1
        for _, w in pairs(self.active) do
            local tex = w[i]
            tex:SetShown(on > 0.01)
            if on > 0.01 then
                tex:SetTexture(file, "REPEAT", "REPEAT", "TRILINEAR")
                local u, v = w.left / size - dx, w.top / size - dy
                local fu, fv = math.floor(u), math.floor(v)
                tex:SetTexCoord(u - fu, w.right / size - dx - fu, v - fv, w.bottom / size - dy - fv)
                tex:SetVertexColor(r, g, b)
                tex:SetAlpha(on)
            end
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
    { cloud = "cloud2", colour = { 1, 1, 1 }, much = 0.30, size = 1300, x = 0.009, y = 0.003, of = "clouds" },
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

local function Between(a, b, v)
    local t = math.max(0, math.min(1, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)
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
            much = much * (1 - Between(80, 300, tile)) * Between(3, 15, tile)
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
    water.parent = waterFrame
    CreateAir(airFrame)
    self.light = nil
    self:Cycle()
end

-- As the view moves.
function Living:Update(...)
    water:Update(...)
    air:Update(...)
end

-- Every frame the map is shown. True when the view has to be drawn again.
function Living:Step(elapsed)
    local hour, db = self:Hour(), ns.db
    self.hour = hour
    local r, g, b, dark = ns.Sky.At(hour)
    local deep = db.night
    local to = { 1 + (r - 1) * deep, 1 + (g - 1) * deep, 1 + (b - 1) * deep, dark, ns.Sky.Dawn(hour) }
    local light = self.light
    if not light then
        light = to
        self.light = light
    else
        -- After a change of the hour by hand the light goes there little by little, not at once.
        local k = 1 - math.exp(-EASE * elapsed * (db.time == "cycle" and 4 or 1))
        for i = 1, 5 do
            light[i] = light[i] + (to[i] - light[i]) * k
            if math.abs(to[i] - light[i]) < 0.002 then light[i] = to[i] end
        end
    end
    local now = GetTime()
    -- Flames are never quite still.
    local flicker = 0.94 + 0.04 * math.sin(now * 7.1) + 0.02 * math.sin(now * 16.7 + 1)
    local again = ns.Ground:Light(light[1], light[2], light[3], light[4] * db.lights * deep * (light[4] > 0 and flicker or 1))
    water:Draw(now, light[1], light[2], light[3])
    air:Draw(now, light[1], light[2], light[3], light[5])
    return again
end
