local _, ns = ...

-- What moves on the map: the light through the day, the mist and the clouds
-- (and the water, Water.lua). An addon has no shaders, so each is a picture
-- that repeats, slid along under a mask of where it lies (Smooth Map Assets'
-- living.py): the website's mist, whose banks have their own size on the
-- land, under the picture's own map of where mist, ash and the plague's haze
-- lie; clouds, larger, have none.

local Living = {}
ns.Living = Living

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\"
local PAST = ns.Water.PAST      -- how far past the view it is laid out, in views
local CYCLE = 90                -- seconds a day takes on "cycle"
local EASE = 1.4                -- how fast the light goes after what it should be: most of the way in a second or two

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

local Between = ns.Water.Between

-- Mist ---------------------------------------------------------------------------

-- Each kind: where it lies, what it is made of, its colour, how strong it is,
-- how many game tiles its pattern is wide, and how many it goes in a second.
-- (Mist is two sheets, as it is where it lies thick and where thin, and both
-- again without their wisps for far off: living.py's mist.)
local TILE = 512
local AIR = {
    { mask = "thick", sheet = "thick_far", kind = "far" },
    { mask = "thin", sheet = "thin_far", kind = "far" },
    { mask = "thick", sheet = "thick_fine", kind = "fine" },
    { mask = "thin", sheet = "thin_fine", kind = "fine" },
    { mask = "ash", sheet = "low", kind = "ash", colour = { 0.36, 0.31, 0.29 }, much = 0.42 },
    { mask = "haze", sheet = "low", kind = "haze", colour = { 0.72, 0.60, 0.42 }, much = 0.34 },
    { sheet = "clouds", kind = "clouds", much = 0.20, wide = 200 / 3, x = 0.050, y = 0.016 },
}
local WIDE, GO_X, GO_Y = 80 / 3, 0.0135, 0.0045
local air = {}

local function CreateAir(parent)
    air.parent = parent
    local masks = {}
    for n, kind in ipairs(AIR) do
        local mask = kind.mask and masks[kind.mask]
        if kind.mask and not mask then
            mask = ns.Layers.Soft(parent:CreateMaskTexture())
            mask:SetTexture(MEDIA .. "mist\\" .. kind.mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
            mask:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
            mask:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", ns.Relief.width, -ns.Relief.height)
            masks[kind.mask] = mask
        end
        local function Sheet()
            local tex = ns.Layers.Soft(parent:CreateTexture(nil, "ARTWORK", nil, n - 4))
            tex:SetTexture(MEDIA .. "mist\\" .. kind.sheet, "REPEAT", "REPEAT", "TRILINEAR")
            if mask then tex:AddMaskTexture(mask) end
            return tex
        end
        air[n] = Sheet()
        -- (mist lies in few places, and in boxes there it needs no moving with the view: Lies.lua)
        if kind.kind == "fine" then
            air[n]:Hide()
            air[n].banks = { Sheet = Sheet, active = {}, free = {}, asked = {}, wanted = {} }
        end
    end
    -- A thin blue veil over the night: by the moon there is little colour to see, and darkening alone keeps it all.
    air.veil = parent:CreateTexture(nil, "ARTWORK", nil, 4)
    air.veil:SetColorTexture(0.14, 0.225, 0.425)
    air.veil:Hide()
end

-- The least box within the view that holds all the squares a kind of mist lies on there, or nil: each paints as much of
-- the window as it is large, seen or not.
local function LiesIn(grid, x1, y1, x2, y2)
    local from, to = math.floor(x1 / TILE) - grid.col + 1, math.floor(x2 / TILE) - grid.col + 1
    local left, top, right, bottom
    for row = math.floor(y1 / TILE), math.floor(y2 / TILE) do
        local have = grid.rows[row]
        local first = have and to >= 1 and from <= #have and have:find("#", math.max(1, from), true)
        if first and first <= to then
            local last = first
            for n = math.min(to, #have), first, -1 do
                if have:byte(n) == 35 then
                    last = n
                    break
                end
            end
            left, right = math.min(left or first, first), math.max(right or last, last)
            top, bottom = top or row, row
        end
    end
    if not left then return end
    return math.max(x1, (left + grid.col - 1) * TILE), math.max(y1, top * TILE), math.min(x2, (right + grid.col) * TILE), math.min(y2, (bottom + 1) * TILE)
end

-- True when a kind of mist is laid in boxes.
local function Banks(tex, kind, x1, y1, x2, y2)
    local banks = tex.banks
    if not banks then return false end
    if ns.Layers.Same(banks.asked, 0, TILE, x1, y1, x2, y2) then return true end
    local wanted, floor = wipe(banks.wanted), math.floor
    -- (in whole tiles, so that nothing is missing before the next time)
    local there = ns.Lies.Over("mist", kind.mask, floor(x1 / TILE) * TILE, floor(y1 / TILE) * TILE, floor(x2 / TILE + 1) * TILE, floor(y2 / TILE + 1) * TILE, function(box)
        wanted[box] = true
        if banks.active[box] then return end
        local part = table.remove(banks.free) or banks.Sheet()
        part.left, part.top, part.right, part.bottom = unpack(box)
        part:ClearAllPoints()
        part:SetPoint("TOPLEFT", air.parent, "TOPLEFT", part.left, -part.top)
        part:SetPoint("BOTTOMRIGHT", air.parent, "TOPLEFT", part.right, -part.bottom)
        part.on = tex.on or false
        part:SetShown(part.on)
        banks.active[box] = part
    end)
    if not there then
        tex.banks, tex.on = nil, false          -- (hidden so far)
        return false
    end
    for key, part in pairs(banks.active) do
        if not wanted[key] then
            part:Hide()
            banks.free[#banks.free + 1] = part
            banks.active[key] = nil
        end
    end
    return true
end

function air:Update(x1, y1, x2, y2, perPixel)
    self.perPixel, self.moved = perPixel, true
    self.boxes = self.boxes or {}
    local lies = SmoothMapAssets.living and SmoothMapAssets.living.air
    for n = 1, #AIR + 1 do
        local tex, kind, box = self[n] or self.veil, AIR[n], self.boxes[n] or {}
        self.boxes[n] = box
        local grid = lies and kind and lies[kind.mask]
        if kind and Banks(tex, kind, x1, y1, x2, y2) then box[1] = nil
        elseif grid then box[1], box[2], box[3], box[4] = LiesIn(grid, x1, y1, x2, y2) else box[1], box[2], box[3], box[4] = x1, y1, x2, y2 end
        if box[1] then
            tex:SetPoint("TOPLEFT", self.parent, "TOPLEFT", box[1], -box[2])
            tex:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", box[3], -box[4])
        end
    end
end

local function Shown(tex, on)
    if tex.on ~= on then
        tex.on = on
        tex:SetShown(on)
    end
end

-- Slides a sheet's pattern along under its place; its colour too, where one is given.
local function Drift(tex, x1, y1, x2, y2, size, goX, goY, red, green, blue, much)
    local u, v = x1 / size - goX, y1 / size - goY
    u, v = u - math.floor(u), v - math.floor(v)
    tex:SetTexCoord(u, u + (x2 - x1) / size, v, v + (y2 - y1) / size)
    if red and (tex.r ~= red or tex.g ~= green or tex.b ~= blue) then
        tex.r, tex.g, tex.b = red, green, blue
        tex:SetVertexColor(red, green, blue)
    end
    much = math.min(1, much)
    if tex.much ~= much then
        tex.much = much
        tex:SetAlpha(much)
    end
end

-- night: the share of it, for the colour; dark: how much of it is wanted.
function air:Draw(now, r, g, b, dawn, night, dark, lit)
    if not self.boxes then return end
    local moved = self.moved
    -- (it goes slowly: thirty times a second is as smooth)
    if not (moved or lit) and now - self.drawn < 0.03 then return end
    self.moved, self.drawn = nil, now
    if moved or lit then
        Shown(self.veil, dark > 0.004)
        self.veil:SetAlpha(0.2 * dark)
    end
    local tile = TILE / self.perPixel           -- screen pixels a game tile
    local fine = Between(18, 90, tile)
    -- Thicker of a morning and by night, and thinner close by, where one looks at the ground.
    local mist = ns.db.mist * (0.76 + 0.20 * (dawn + 0.5 * night)) * (1 - 0.4 * Between(120, 420, tile))
    for n, kind in ipairs(AIR) do
        local much = kind.kind == "fine" and mist * fine or kind.kind == "far" and mist * (1 - fine) or kind.much * ns.db.mist
        if kind.kind == "clouds" then
            -- Clouds are high up: gone close by, and from so far off that they would only be a pattern.
            much = kind.much * ns.db.clouds * (1 - Between(80, 300, tile)) * Between(3, 15, tile)
        end
        local tex, box = self[n], self.boxes[n]
        local size = (kind.wide or WIDE) * TILE
        local goX, goY = now * (kind.x or GO_X) * TILE / size, now * (kind.y or GO_Y) * TILE / size
        local red, green, blue
        if moved or lit then
            local c = kind.colour
            local white = kind.kind == "ash" and 0.2 or 0           -- (ash takes less of the sky's colour)
            red = math.min(1, (c and c[1] or 1) * (r * 1.02 * (1 - white) + white))
            green = math.min(1, (c and c[2] or 1) * (g * 1.02 * (1 - white) + white))
            blue = math.min(1, (c and c[3] or 1) * (b * 1.02 * (1 - white) + white))
        end
        if tex.banks then
            tex.on = much > 0.004
            for _, part in pairs(tex.banks.active) do
                Shown(part, tex.on)
                if tex.on then Drift(part, part.left, part.top, part.right, part.bottom, size, goX, goY, red, green, blue, much) end
            end
        else
            local on = much > 0.004 and box[1] ~= nil
            Shown(tex, on)
            if on then Drift(tex, box[1], box[2], box[3], box[4], size, goX, goY, red, green, blue, much) end
        end
    end
end

-- All of it ------------------------------------------------------------------------

function Living:Create(waterFrame, airFrame)
    waterFrame = ns.Water:Create(waterFrame, 1)
    CreateAir(airFrame)
    ns.Whirl:Create(waterFrame)
    ns.Flames:Create(airFrame)
    self.light = nil
    self:Cycle()
end

-- As the view moves. All of it is laid out a little past the view, which costs nothing, so that no edge of it is seen to
-- come late; and the mist, which goes by the view itself, in every frame of a pan (late: new land took long, the rest waits).
function Living:Update(x1, y1, x2, y2, perPixel, late)
    local w, h = (x2 - x1) * PAST, (y2 - y1) * PAST
    air:Update(x1 - w, y1 - h, x2 + w, y2 + h, perPixel)
    if late then return end
    ns.Water:Update(x1 - w, y1 - h, x2 + w, y2 + h, perPixel)
    ns.Whirl:Update(x1, y1, x2, y2, perPixel)
    ns.Flames:Update(x1, y1, x2, y2, perPixel)
    ns.Fleet:Update(x1, y1, x2, y2, perPixel)
    ns.Lifts:Update(x1, y1, x2, y2, perPixel)
    ns.Doors:Update(x1, y1, x2, y2, perPixel)
    ns.Flights:Update(x1, y1, x2, y2, perPixel)
    ns.Flyers:Update(x1, y1, x2, y2, perPixel)
end

-- Every frame the map is shown, before the view is laid out: the light. True when the view has to be laid out again.
function Living:Step(elapsed)
    local hour, db = self:Hour(), ns.db
    self.hour = hour
    local deep, to = db.night, self.to or {}
    -- (worked out anew only once the hour has gone on by a second or two: less can't be seen, and through a whole evening
    -- everything was given another colour in each frame)
    if not self.to or math.abs(hour - to.hour) > 0.0005 or to.deep ~= deep or to.slopes ~= db.slopes then
        local r, g, b, dark, side = ns.Sky.At(hour)
        local east, north = ns.Sky.From(hour)
        side = side * db.slopes
        to[1], to[2], to[3], to[4], to[5] = 1 + (r - 1) * deep, 1 + (g - 1) * deep, 1 + (b - 1) * deep, dark, ns.Sky.Dawn(hour)
        to[6], to[7], to[8] = side, side * east, side * north
        to.hour, to.deep, to.slopes, self.to = hour, deep, db.slopes, to
    end
    local light, lit = self.light, false
    if not light then
        light, lit = {}, true
        for i = 1, 8 do light[i] = to[i] end
        self.light = light
    else
        -- After a change of the hour by hand the light goes there little by little, not at once.
        local k = 1 - math.exp(-EASE * elapsed * (db.time == "cycle" and 4 or 1))
        for i = 1, 8 do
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
    ns.Places:Light(light[1], light[2], light[3], light[4] * db.lights * deep * (light[4] > 0 and flicker or 1), light[4] * deep)
    again = ns.Ground:Slant(light[6], light[7], light[8]) or again
    self.lit = lit
    return ns.Flames:Again() or ns.Water:More() or again
end

-- Every frame, once the view is laid out: what moves. (Never before that: what lies in the view would show for a frame as it
-- was for the last, and mist and waves shook with every pan.)
function Living:Draw(elapsed)
    local light, lit, db, now = self.light, self.lit, ns.db, GetTime()
    local deep = db.night
    ns.Water:Draw(now, light[1], light[2], light[3], lit)
    air:Draw(now, light[1], light[2], light[3], light[5], light[4], light[4] * deep, lit)
    ns.Whirl:Draw(now, elapsed, light[1], light[2], light[3])
    ns.Fleet:Draw(now, elapsed, light[1], light[2], light[3], light[4] * db.lights * deep)
    ns.Lifts:Draw(light[1], light[2], light[3])
    ns.Flyers:Draw(now, light[1], light[2], light[3])
    ns.Flames:Draw(now, light[1], light[2], light[3], light[4] * db.lights * deep)
end
