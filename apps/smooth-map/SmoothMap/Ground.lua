local _, ns = ...

-- The map's own textures on a frame laid out in picture units (Relief.lua):
-- the land, its lights by night over it, and the city that is open. Each has
-- its frame, one over the other, with the water between the land and the city.

local Ground = {}
ns.Ground = Ground

local BASE_LEVEL = 4            -- always drawn under the rest, so a texture still loading isn't a hole
local AHEAD = 0.2               -- textures are shown this far past the view, in views, so they are loaded as it gets there
local LIVING = "Interface\\AddOns\\SmoothMapAssets\\Living\\"
local NIGHT = LIVING .. "night\\"

local Pool = {}
Pool.__index = Pool

-- Textures of one kind on one frame, kept by a key, used again when let go.
function Ground.CreatePool(parent, layer, blend)
    return setmetatable({ parent = parent, layer = layer, blend = blend, active = {}, free = {} }, Pool)
end

function Pool:Place(key, file, near, far, sublevel, left, top, right, bottom)
    local tex = table.remove(self.free) or self.parent:CreateTexture(nil, self.layer)
    tex:SetTexture(file, "CLAMP", "CLAMP", "TRILINEAR")
    -- Snapped to the screen's pixels, neighbours can part by one and art
    -- zoomed far in draws as blocks.
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    tex:SetTexCoord(near, far, near, far)
    tex:SetDrawLayer(self.layer, sublevel)
    tex:SetBlendMode(self.blend or "DISABLE")
    -- Both corners, not a size, so neighbours share their edges exactly.
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", self.parent, "TOPLEFT", left, -top)
    tex:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", right, -bottom)
    tex:SetVertexColor(self.r or 1, self.g or 1, self.b or 1)
    tex:SetAlpha(self.alpha or 1)
    if self.mask and not tex.masked then
        tex:AddMaskTexture(self.mask)
        tex.masked = true
    end
    tex:Show()
    self.active[key] = tex
end

-- Lets go of every texture not wanted; of all of them without a list.
function Pool:Keep(wanted)
    for key, tex in pairs(self.active) do
        if not (wanted and wanted[key]) then
            tex:Hide()
            self.free[#self.free + 1] = tex
            self.active[key] = nil
        end
    end
end

function Pool:Tint(r, g, b)
    if r == self.r and g == self.g and b == self.b then return end
    self.r, self.g, self.b = r, g, b
    for _, tex in pairs(self.active) do tex:SetVertexColor(r, g, b) end
end

function Pool:Fade(alpha)
    if alpha == self.alpha then return end
    self.alpha = alpha
    for _, tex in pairs(self.active) do tex:SetAlpha(alpha) end
end

-- land, city: the frames.
function Ground:Create(land, city)
    self.land = Ground.CreatePool(land, "BACKGROUND")
    self.lights = Ground.CreatePool(land, "ARTWORK", "ADD")
    self.city = Ground.CreatePool(city, "BACKGROUND", "BLEND")
    self.cityLights = Ground.CreatePool(city, "ARTWORK", "ADD")
    -- An open city's pictures have the land and the water round it in them,
    -- which would lie still over the moving water: cut to the city's own shape.
    if SmoothMapAssets.living then
        self.cover = city:CreateMaskTexture()
        self.city.mask, self.cityLights.mask = self.cover, self.cover
    end
    self:CreateSlopes(land)
    self.sea = land:CreateTexture(nil, "BACKGROUND", nil, -8)
    self.sea:SetTexture(ns.Relief:SeaFile())
    self.dark = 0
end

-- Slopes ------------------------------------------------------------------------
-- A low sun and the moon light the slopes that face them, and leave the
-- others darker. Those are masks over the whole picture (living.py's slopes):
-- on the dark side they are laid on it as black, and on the bright side the
-- land is added to itself under them, so it keeps its own colour.

local FACING = 0.4
local AT_ONCE = 6             -- textures of the bright side placed in a frame
local SLOPES = LIVING .. "slopes\\"
local function OverAll(region, parent)
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    region:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", ns.Relief.width, -ns.Relief.height)
end

function Ground:CreateSlopes(land)
    self.shine, self.shade = {}, {}
    for i, way in ipairs({ "east", "west", "south" }) do
        local mask = land:CreateMaskTexture()
        mask:SetTexture(SLOPES .. way, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        OverAll(mask, land)
        local pool = Ground.CreatePool(land, "BORDER", "ADD")
        pool.mask, pool.alpha = mask, 0
        self.shine[i] = pool
    end
    for i, way in ipairs({ "west", "east", "north", "steep" }) do
        local tex = land:CreateTexture(nil, "BORDER", nil, 5)
        tex:SetTexture(SLOPES .. way, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        OverAll(tex, land)
        tex:Hide()
        self.shade[i] = tex
    end
    self.slant = { 0, 0, 0 }
end

-- How much each picture shows: side is the share of the light that comes from
-- one side, east and north how much of that is from there. True when the view
-- has to be drawn again.
function Ground:Slant(side, east, north)
    local slant = self.slant
    if slant[1] == side and slant[2] == east and slant[3] == north then return self.more end
    slant[1], slant[2], slant[3] = side, east, north
    local again = self.more
    for i, much in ipairs({ math.max(0, east), math.max(0, -east), math.max(0, -north) }) do
        local pool = self.shine[i]
        much = much > 0.03 and math.min(1, much) or 0
        again = again or (much > 0) ~= (pool.alpha > 0)
        pool:Fade(much)
    end
    for i, much in ipairs({ math.max(0, east), math.max(0, -east), math.max(0, -north), side }) do
        self.shade[i]:SetShown(much > 0.004)
        self.shade[i]:SetAlpha(math.min(1, much))
    end
    return again
end

-- The night level that goes with a level of the land: the nearest there is.
local function NightLevel(levels, level)
    if not levels then return end
    for n = level, 0, -1 do
        if levels[n] then return n end
    end
    for n = level, 10 do
        if levels[n] then return n end
    end
end

-- Shows what x1, y1 - x2, y2 needs, a screen pixel covering perPixel units.
function Ground:Update(x1, y1, x2, y2, perPixel)
    local R, living = ns.Relief, SmoothMapAssets.living
    local w, h = x2 - x1, y2 - y1
    self.sea:ClearAllPoints()
    self.sea:SetPoint("TOPLEFT", self.land.parent, "TOPLEFT", x1 - w, h - y1)
    self.sea:SetPoint("BOTTOMRIGHT", self.land.parent, "TOPLEFT", x2 + w, -(y2 + h))
    local best = R:LevelsFor(perPixel)
    x1, y1, x2, y2 = x1 - w * AHEAD, y1 - h * AHEAD, x2 + w * AHEAD, y2 + h * AHEAD
    self.view, self.moved = { x1, y1, x2, y2 }, true
    local wanted, count = {}, 0
    local function Want(level)
        R:ForTextures(level, x1, y1, x2, y2, function(col, row, ...)
            local key = level .. ":" .. col .. ":" .. row
            wanted[key], count = true, count + 1
            if not self.land.active[key] then
                local file, near, far = R:File(level, col, row)
                self.land:Place(key, file, near, far, level - 6, ...)
            end
        end)
    end
    if best > BASE_LEVEL then Want(BASE_LEVEL) end
    Want(best)
    self.land:Keep(wanted)
    self.count, self.level = count, best
    -- (some at a time: they are as many again as the land's own, and all at once would hold a frame up)
    local room = AT_ONCE
    self.more = false
    for _, pool in ipairs(self.shine) do
        if pool.alpha > 0 then
            R:ForTextures(best, x1 + w * AHEAD, y1 + h * AHEAD, x2 - w * AHEAD, y2 - h * AHEAD, function(col, row, ...)
                local key = best .. ":" .. col .. ":" .. row
                if pool.active[key] then return end
                room = room - 1
                if room < 0 then
                    self.more = true
                else
                    local file, near, far = R:File(best, col, row)
                    pool:Place(key, file, near, far, 0, ...)
                end
            end)
            pool:Keep(wanted)
        else
            pool:Keep()
        end
    end

    -- The lights are drawn only by night, one level at a time as they add up.
    local lit, level = {}, self.dark > 0 and living and NightLevel(living.night, best)
    if level then
        R:ForTextures(level, x1, y1, x2, y2, function(col, row, ...)
            local key = level .. ":" .. col .. ":" .. row
            lit[key] = true
            if not self.lights.active[key] then
                local _, near, far = R:File(level, col, row)
                self.lights:Place(key, NIGHT .. level .. "\\" .. col .. "_" .. row, near, far, 0, ...)
            end
        end, { levels = living.night })
    end
    self.lights:Keep(lit)
end

-- The sky's colour, and how much of the lights shows.
function Ground:Light(r, g, b, dark)
    self.land:Tint(r, g, b)
    self.city:Tint(r, g, b)
    -- (the light of a side never makes a colour brighter than by day: at dawn there is no more red to give, so those slopes
    -- turn cooler. FACING is how much a slope that faces the light does so, more or less.)
    for _, pool in ipairs(self.shine) do
        local room = math.max(0.05, pool.alpha) * FACING
        pool:Tint(math.min(r, (1 - r) / room), math.min(g, (1 - g) / room), math.min(b, (1 - b) / room))
    end
    self.sea:SetVertexColor(r, g, b)
    local began = (self.dark > 0) ~= (dark > 0)
    self.dark = dark
    self.lights:Fade(dark)
    self.cityLights:Fade(dark * (self.share or 0))
    return began                -- (the view has to be drawn again: lights to show, or none any more)
end

-- Open cities --------------------------------------------------------------------
-- A city, or a great tree or mountain with rooms in it, opens while the
-- pointer is on it and while the character is in it, once it is wide enough
-- on screen. All of it shows at once, faded in and out together.

local OPEN_WIDTH = 0.2          -- of the view's width: from further off it stays shut
local OPEN_SECONDS = 0.25

-- wanted: the city to have open, or nil.
function Ground:Open(elapsed, wanted, viewWidth, perPixel)
    local R, living = ns.Relief, SmoothMapAssets.living
    if wanted and wanted.w < viewWidth * OPEN_WIDTH then wanted = nil end
    -- One at a time: the one shown closes before another opens.
    if not self.opened and wanted then
        self.opened, self.share = wanted, 0
        if self.cover then
            self.cover:SetTexture(LIVING .. "cover\\" .. wanted.name, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            self.cover:ClearAllPoints()
            self.cover:SetPoint("TOPLEFT", self.city.parent, "TOPLEFT", wanted.x, -wanted.y)
            self.cover:SetPoint("BOTTOMRIGHT", self.city.parent, "TOPLEFT", wanted.x + wanted.w, -(wanted.y + wanted.h))
        end
    end
    local city = self.opened
    if not city then return end
    local share = math.max(0, math.min(1, self.share + (city == wanted and elapsed or -elapsed) / OPEN_SECONDS))
    if share == 0 and city ~= wanted then
        self.city:Keep()
        self.cityLights:Keep()
        self.opened, self.cityLevel, self.share = nil, nil, 0
        return
    end
    local level = R:CityLevel(city, perPixel)
    if level ~= self.cityLevel or self.moved then
        self.cityLevel, self.moved = level, nil
        -- Only what of it is in view: the largest are a hundred textures.
        local v = self.view
        local x1, y1 = math.max(city.x, v[1]), math.max(city.y, v[2])
        local x2, y2 = math.min(city.x + city.w, v[3]), math.min(city.y + city.h, v[4])
        local shown, lamps = {}, {}
        R:ForTextures(level, x1, y1, x2, y2, function(col, row, ...)
            local key = level .. ":" .. col .. ":" .. row
            shown[key] = true
            if not self.city.active[key] then
                local file, near, far = R:File(level, col, row, city)
                self.city:Place(key, file, near, far, 0, ...)
            end
        end, city)
        self.city:Keep(shown)
        local lights = living and living.open[city.name]
        local lit = NightLevel(lights, level)
        if lit then
            R:ForTextures(lit, x1, y1, x2, y2, function(col, row, ...)
                local key = lit .. ":" .. col .. ":" .. row
                lamps[key] = true
                if self.cityLights.active[key] then return end
                local _, near, far = R:File(lit, col, row)
                self.cityLights:Place(key, ("%sopen\\%s\\%d\\%d_%d"):format(NIGHT, city.name, lit, col, row), near, far, 0, ...)
            end, { levels = lights })
        end
        self.cityLights:Keep(lamps)
    end
    self.share = share
    self.city:Fade(share)
    self.cityLights:Fade(self.dark * share)
end
