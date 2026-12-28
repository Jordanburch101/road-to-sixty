local _, ns = ...

-- The map's own textures on a frame laid out in picture units (Relief.lua):
-- the land, the low sun and moon on its slopes, and its lights by night over
-- it. (What opens on it is in Places.lua, on a frame over the water.)

local Ground = {}
ns.Ground = Ground

local BASE_LEVEL = 4            -- always drawn under the rest, so a texture still loading isn't a hole
local AHEAD = 0.2               -- textures are shown this far past the view, in views, so they are loaded as it gets there
local SOON = 3                  -- of those past it, how many are placed in one frame: a whole row at once is a hitch
local LIVING = "Interface\\AddOns\\SmoothMapAssets\\Living\\"
local NIGHT = LIVING .. "night\\"

-- Whether a view needs the same squares of a level as the last one asked about with this cache (a table of the caller's),
-- so that a pan's every frame isn't spent on finding out that nothing is to be done.
function Ground.Same(cache, level, side, x1, y1, x2, y2)
    local floor = math.floor
    local a, b, c, d = floor(x1 / side), floor(y1 / side), floor(x2 / side), floor(y2 / side)
    if cache.level == level and cache[1] == a and cache[2] == b and cache[3] == c and cache[4] == d then return true end
    cache.level, cache[1], cache[2], cache[3], cache[4] = level, a, b, c, d
    return false
end

local function Side(level)
    return (ns.Relief.size - 2 * ns.Relief.gutter) * ns.Relief:Scale(level)
end
Ground.Side = Side

-- A frame on another, for textures that are faded all together: that is one call, not one for each.
function Ground.Over(parent, by)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame:SetFrameLevel(parent:GetFrameLevel() + by)
    return frame
end
local Over = Ground.Over

local Pool = {}
Pool.__index = Pool

-- Snapped to the screen's pixels, as the game does unless told not to, neighbours can part by one, and what is drawn larger
-- than it is shows as squares. A mask needs telling as much as a picture does: it is the mask's own squares that show then.
function ns.Soft(region)
    region:SetSnapToPixelGrid(false)
    region:SetTexelSnappingBias(0)
    return region
end

-- Textures of one kind on one frame, kept by a key, used again when let go.
function Ground.CreatePool(parent, layer, blend)
    return setmetatable({ parent = parent, layer = layer, blend = blend, active = {}, free = {} }, Pool)
end

-- near, far: the part of the file that is its own picture; box: the part of that to show, if not all of it (Lies.lua).
function Pool:Place(key, file, near, far, sublevel, left, top, right, bottom, box)
    local tex = table.remove(self.free)
    if not tex then
        tex = self.parent:CreateTexture(nil, self.layer)
        tex:SetBlendMode(self.blend or "DISABLE")
    end
    tex:SetTexture(file, "CLAMP", "CLAMP", "TRILINEAR")
    ns.Soft(tex)
    local u1, v1, u2, v2 = near, near, far, far
    if box then
        local much, w, h = far - near, right - left, bottom - top
        u1, v1, u2, v2 = near + box[1] * much, near + box[2] * much, near + box[3] * much, near + box[4] * much
        left, top, right, bottom = left + box[1] * w, top + box[2] * h, left + box[3] * w, top + box[4] * h
    end
    tex:SetTexCoord(u1, u2, v1, v2)
    if tex.sublevel ~= sublevel then
        tex.sublevel = sublevel
        tex:SetDrawLayer(self.layer, sublevel)
    end
    -- Both corners, not a size, so neighbours share their edges exactly.
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", self.parent, "TOPLEFT", left, -top)
    tex:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", right, -bottom)
    tex:SetVertexColor(self.r or 1, self.g or 1, self.b or 1)
    tex:SetAlpha(self.alpha or 1)
    if self.masks and not tex.masked then
        for _, mask in ipairs(self.masks) do tex:AddMaskTexture(mask) end
        tex.masked = true
    end
    tex:Show()
    self.active[key] = tex
end

-- The same for a picture that is mostly empty: only where it isn't, each part a texture, under keys of its own in wanted.
function Pool:PlaceIn(wanted, kind, name, key, file, near, far, sublevel, left, top, right, bottom)
    -- (the keys are kept: made anew each time they were most of what a zoom left behind)
    self.parts = self.parts or {}
    local parts = self.parts[key] or {}
    self.parts[key] = parts
    for n, box in ipairs(ns.Lies.In(kind, name)) do
        local part = parts[n] or key .. "/" .. n
        parts[n] = part
        wanted[part] = true
        if not self.active[part] then self:Place(part, file, near, far, sublevel, left, top, right, bottom, box) end
    end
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
    if alpha == (self.whole and self.shown or self.alpha) then return end
    if self.whole then
        self.whole:SetAlpha(alpha)
        self.whole:SetShown(alpha > 0.002)
        self.shown = alpha
        return
    end
    self.alpha = alpha
    for _, tex in pairs(self.active) do tex:SetAlpha(alpha) end
end

function Ground:Create(land)
    self.land = Ground.CreatePool(land, "BACKGROUND")
    local lights = Over(land, 2)
    self.lights = Ground.CreatePool(lights, "ARTWORK", "ADD")
    self.lights.whole = lights
    self:CreateSlopes(land)
    self.sea = ns.Soft(land:CreateTexture(nil, "BACKGROUND", nil, -8))
    self.sea:SetTexture(ns.Relief:SeaFile())
    self.sea:SetPoint("TOPLEFT", land, "TOPLEFT", -40000, 40000)
    self.sea:SetPoint("BOTTOMRIGHT", land, "TOPLEFT", ns.Relief.width + 40000, -(ns.Relief.height + 40000))
    self.wants, self.lamps, self.shines, self.leans, self.under, self.quiet = {}, {}, {}, {}, {}, 0
    self.there, self.dark = {}, 0
end

-- Slopes ------------------------------------------------------------------------
-- A low sun and the moon light the slopes that face them, and leave the
-- others darker. Those are masks over the whole picture (living.py's slopes):
-- on the dark side they are laid on it as black, and on the bright side the
-- land is added to itself under them, so it keeps its own colour.

local FACING = 0.4
local SHADED = 512            -- picture units: the squares by which what the view needs of the dark side is looked up
local AT_ONCE = 6             -- textures of the bright side placed in a frame
local SLOPES = LIVING .. "slopes\\"
local function OverAll(region, parent)
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    region:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", ns.Relief.width, -ns.Relief.height)
end

function Ground:CreateSlopes(land)
    self.shine, self.shade = {}, {}
    for i, way in ipairs({ "east", "west", "south" }) do
        local mask = ns.Soft(land:CreateMaskTexture())
        mask:SetTexture(SLOPES .. way, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        OverAll(mask, land)
        local pool = Ground.CreatePool(land, "BORDER", "ADD")
        pool.masks, pool.alpha = { mask }, 0
        self.shine[i] = pool
    end
    -- (each on a frame of its own, to be faded in one: all four are black, so it is the same whichever lies on top)
    for i, way in ipairs({ "west", "east", "north", "steep" }) do
        local frame = Over(land, 1)
        frame:Hide()
        frame.way, frame.active, frame.free, frame.wanted = way, {}, {}, {}
        self.shade[i] = frame
    end
    self.slant = { 0, 0, 0 }
end

-- The dark side's pictures where the land leans at all: the sea is flat, and is most of the world.
local ALL = {}
local function Shade(frame, x1, y1, x2, y2)
    local wanted = wipe(frame.wanted)
    frame.lay = frame.lay or function(box)
        wanted[box] = true
        if frame.active[box] then return end
        local left, top, right, bottom = unpack(box)
        local tex = table.remove(frame.free)
        if not tex then
            tex = ns.Soft(frame:CreateTexture(nil, "BORDER"))
            tex:SetTexture(SLOPES .. frame.way, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        end
        local w, h = ns.Relief.width, ns.Relief.height
        -- (the last blocks reach past the picture)
        right, bottom = math.min(right, w), math.min(bottom, h)
        tex:SetTexCoord(left / w, right / w, top / h, bottom / h)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -top)
        tex:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", right, -bottom)
        tex:Show()
        frame.active[box] = tex
    end
    if not ns.Lies.Over("slopes", frame.way, x1, y1, x2, y2, frame.lay) then
        ALL[1], ALL[2], ALL[3], ALL[4] = 0, 0, ns.Relief.width, ns.Relief.height
        frame.lay(ALL)
    end
    for key, tex in pairs(frame.active) do
        if not wanted[key] then
            tex:Hide()
            frame.free[#frame.free + 1] = tex
            frame.active[key] = nil
        end
    end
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
        if (much > 0) ~= (pool.alpha > 0) then again, self.anew = true, true end
        pool:Fade(much)
    end
    for i, much in ipairs({ math.max(0, east), math.max(0, -east), math.max(0, -north), side }) do
        self.shade[i]:SetShown(much > 0.004)
        self.shade[i]:SetAlpha(math.min(1, much))
    end
    return again
end

-- The night level that goes with a level of the land: the nearest there is.
function Ground.NightLevel(levels, level)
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
    local best = R:LevelsFor(perPixel)
    local seen = self.seen or {}
    self.seen = seen
    seen[1], seen[2], seen[3], seen[4] = x1, y1, x2, y2
    x1, y1, x2, y2 = x1 - w * AHEAD, y1 - h * AHEAD, x2 + w * AHEAD, y2 + h * AHEAD
    local view = self.view or {}
    self.view = view
    view[1], view[2], view[3], view[4] = x1, y1, x2, y2
    self:Uncover()
    self.later = SOON
    local same, more = Ground.Same(self.wants, best, Side(best), x1, y1, x2, y2), self.short
    self.short = nil
    if not same or more then self:Land(best, x1, y1, x2, y2) end
    -- (by the level too: from far off the coarse land isn't there)
    if not self.bare and self.level and not Ground.Same(self.under, best, Side(BASE_LEVEL), seen[1], seen[2], seen[3], seen[4]) or self.wet then
        self.sea:SetShown(not self:Covers(BASE_LEVEL, seen))
    end
    -- (these only for the view itself, not past it)
    same = Ground.Same(self.shines, best, Side(best), seen[1], seen[2], seen[3], seen[4])
    if not same or self.more or self.anew then self:Shine(best, seen[1], seen[2], seen[3], seen[4]) end

    if not Ground.Same(self.leans, 0, SHADED, x1, y1, x2, y2) then
        -- (in whole squares of SHADED, so that nothing is missing before the next time)
        local floor = math.floor
        for _, frame in ipairs(self.shade) do
            Shade(frame, floor(x1 / SHADED) * SHADED, floor(y1 / SHADED) * SHADED, floor(x2 / SHADED + 1) * SHADED, floor(y2 / SHADED + 1) * SHADED)
        end
    end

    -- The lights are drawn only by night, one level at a time as they add up.
    local level = self.dark > 0 and living and Ground.NightLevel(living.night, best)
    if not level then
        self.lights:Keep()
        if self.lamps.level then wipe(self.there) end
        self.lamps.level = nil
    elseif not Ground.Same(self.lamps, level, Side(level), x1, y1, x2, y2) or self.dim then
        -- (a few squares a frame: each is several pieces)
        local lit, lamps = {}, 8
        self.dim = nil
        R:ForTextures(level, x1, y1, x2, y2, function(col, row, ...)
            local key = level .. ":" .. col .. ":" .. row
            lit[key] = true
            -- (there: a square has all of its parts or none)
            if self.there[key] or lamps > 0 and not self:Later(...) then
                if not self.there[key] then lamps = lamps - 1 end
                local _, near, far = R:File(level, col, row)
                self.there[key] = true
                self.lights:PlaceIn(lit, "night", level .. "_" .. col .. "_" .. row, key, NIGHT .. level .. "\\" .. col .. "_" .. row, near, far, 0, ...)
            elseif lamps <= 0 then
                self.dim, self.short = true, true
            end
        end, { levels = living.night })
        self.lights:Keep(lit)
        for key in pairs(self.there) do
            if not lit[key] then self.there[key] = nil end
        end
        if self.later < 0 then self.dim, self.short = true, true end
    end
end

-- Whether a texture there can wait for a later frame: it is past the view, and enough of those were placed in this one.
function Ground:Later(left, top, right, bottom)
    local v = self.seen
    if right > v[1] and left < v[3] and bottom > v[2] and top < v[4] then return false end
    self.later = self.later - 1
    return self.later < 0
end

-- The land's own textures: those of the level that goes with the zoom, and a coarse one under them.
function Ground:Land(best, x1, y1, x2, y2)
    local R, wanted, count = ns.Relief, {}, 0
    self.wanted = wanted
    local function Want(level)
        R:ForTextures(level, x1, y1, x2, y2, function(col, row, ...)
            local key = level .. ":" .. col .. ":" .. row
            wanted[key], count = true, count + 1
            if not self.land.active[key] and not (level > BASE_LEVEL and self:Later(...)) then
                local file, near, far = R:File(level, col, row)
                self.land:Place(key, file, near, far, level - 6, ...)
            end
        end)
    end
    if best > BASE_LEVEL then Want(BASE_LEVEL) end
    Want(best)
    self.land:Keep(wanted)
    if self.later < 0 then self.short = true end
    self.count, self.level = count, best
end

-- What lies under the sharp land can't be seen, and costs the graphics card two paintings of the window: once the view has
-- rested, and all of it is there, it goes. It is back with the first move, before anything new can still be loading.
local RESTS = 1.5
local function Loaded(tex)
    return not tex.IsObjectLoaded or tex:IsObjectLoaded()
end
-- Whether a level's land hides all that is under it in a view: it leaves the open sea out, and may still be loading.
function Ground:Covers(level, v)
    self.wet = nil
    if v[1] < 0 or v[2] < 0 or v[3] > ns.Relief.width or v[4] > ns.Relief.height then return false end
    local side, floor = Side(level), math.floor
    for row = floor(v[2] / side), floor(v[4] / side) do
        for col = floor(v[1] / side), floor(v[3] / side) do
            local tex = self.land.active[level .. ":" .. col .. ":" .. row]
            if not tex then return false end
            if not Loaded(tex) then
                self.wet = true         -- (to be asked again)
                return false
            end
        end
    end
    return true
end

function Ground:Uncover()
    self.quiet = 0
    if not self.bare then return end
    self.bare = nil
    -- (the coarse land is there at once, and hides the sea where it has no gap)
    self.sea:SetShown(not self:Covers(BASE_LEVEL, self.seen))
    for key, tex in pairs(self.land.active) do
        if key:find("^" .. BASE_LEVEL .. ":") then tex:Show() end
    end
end
function Ground:Rest(elapsed)
    if self.bare or not self.level or self.level <= BASE_LEVEL then return end
    self.quiet = self.quiet + elapsed
    if self.quiet < RESTS then return end
    self.quiet = 0
    if not self:Covers(self.level, self.seen) then return end
    self.bare = true
    self.sea:Hide()
    for key, tex in pairs(self.land.active) do
        if key:find("^" .. BASE_LEVEL .. ":") then tex:Hide() end
    end
end

-- The land once more on the slopes that face the light.
function Ground:Shine(best, x1, y1, x2, y2)
    local R = ns.Relief
    -- (some at a time: they are as many again as the land's own, and all at once would hold a frame up)
    local room = AT_ONCE
    self.more, self.anew = false, nil
    for _, pool in ipairs(self.shine) do
        if pool.alpha > 0 then
            R:ForTextures(best, x1, y1, x2, y2, function(col, row, ...)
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
            pool:Keep(self.wanted)
        else
            pool:Keep()
        end
    end
end

-- The sky's colour, and how much of the lights shows.
function Ground:Light(r, g, b, dark)
    if self.land.r ~= r or self.land.g ~= g or self.land.b ~= b then self.sea:SetVertexColor(r, g, b) end
    self.land:Tint(r, g, b)
    -- (the light of a side never makes a colour brighter than by day: at dawn there is no more red to give, so those slopes
    -- turn cooler. FACING is how much a slope that faces the light does so, more or less.)
    for _, pool in ipairs(self.shine) do
        local room = math.max(0.05, pool.alpha) * FACING
        pool:Tint(math.min(r, (1 - r) / room), math.min(g, (1 - g) / room), math.min(b, (1 - b) / room))
    end
    local began = (self.dark > 0) ~= (dark > 0)
    self.dark = dark
    self.lights:Fade(dark)
    return began                -- (the view has to be drawn again: lights to show, or none any more)
end
