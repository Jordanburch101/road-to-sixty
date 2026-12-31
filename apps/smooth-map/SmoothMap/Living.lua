local _, ns = ...

-- What moves on the map: the light through the day, the water, the mist and
-- the clouds. An addon has no shaders, so each is a picture that repeats,
-- slid along under a mask of where it lies (Smooth Map Assets' living.py):
--   water   the website's sea as pictures of one square of it, gone round,
--           over every stretch of water in view
--   surf    small squares along the shores, each with a wave's way in as
--           moments side by side, one passing into the next
--   mist    the website's, whose banks have their own size on the land, under
--           the picture's own map of where mist, ash and the plague's haze
--           lie; clouds, larger, have none
-- The sea's pattern keeps its size on the screen (Sky.Octaves), so it costs
-- the same at any zoom: two sizes are drawn, one passing into the other.

local Living = {}
ns.Living = Living

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\"
local PAST = 0.12               -- how far past the view it is laid out, in views, so that no edge of it is seen to come late
local CYCLE = 90                -- seconds a day takes on "cycle"
local EASE = 1.4                -- how fast the light goes after what it should be: most of the way in a second or two
local WAVE_SECONDS = 8          -- the waves' way round their pictures, where the pattern is WAVE_YARDS wide
local WAVE_SIZE = 1000          -- screen pixels their pattern is at most wide
local WAVE_YARDS = 1024
local YARD = 1600 / 3 / 512     -- yards a picture unit
local LEAN = math.cos(math.rad(35))     -- how much the picture is squashed from north to south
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

-- How fast things of a size go: big seas take their time, so from far off nearly nothing moves. (The website's.)
local function Pace(yards)
    return math.min(1.5, (256 / yards) ^ 0.85)
end

-- Water --------------------------------------------------------------------------

-- (the pictures' files by their number: a name made anew for each step of each would be rubbish)
local WAVES = setmetatable({}, { __index = function(all, picture)
    all[picture] = ("%swaves\\%d"):format(MEDIA, picture)
    return all[picture]
end })

-- Two sizes of waves, and two pictures of each, as one passes into the next: a frame for each of the four, so that fading one
-- is one call however many pieces it lies in. On each, the pieces are the boxes that hold any water (Lies.lua).
local water = { active = {}, free = {}, wanted = {}, sheets = {}, pieces = {}, asked = {} }

function water:Create(parent)
    self.parent = parent
    for i = 1, 4 do
        self.sheets[i] = ns.Ground.Over(parent, i - 1)
        self.sheets[i]:Hide()
        self.pieces[i] = {}         -- (those not in use)
    end
end

local function PlaceWater(level, col, row, left, top, right, bottom)
    local w = table.remove(water.free) or {}
    local boxes = ns.Lies.In("water", col and level .. "_" .. col .. "_" .. row)
    -- (its own picture without the gutter: the mask is as large as the texture's whole file)
    local pad = ns.Relief.gutter * ns.Relief:Scale(level)
    -- (one for all four sheets: a mask may be another frame's, as the player frame's health bar has its container's)
    local mask = col and (w.mask or ns.Soft(water.parent:CreateMaskTexture()))
    if col then
        w.mask = mask
        mask:ClearAllPoints()
        mask:SetPoint("TOPLEFT", water.parent, "TOPLEFT", left - pad, pad - top)
        mask:SetPoint("BOTTOMRIGHT", water.parent, "TOPLEFT", right + pad, -(bottom + pad))
        mask:SetTexture(("%swater\\%d\\%d_%d"):format(MEDIA, level, col, row), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    end
    for i, sheet in ipairs(water.sheets) do
        w[i] = {}
        for n, box in ipairs(boxes) do
            local tex = table.remove(water.pieces[i])
            if not tex then
                tex = ns.Soft(sheet:CreateTexture(nil, "ARTWORK"))
            end
            if tex.mask ~= (mask or nil) then
                if tex.mask then tex:RemoveMaskTexture(tex.mask) end
                if mask then tex:AddMaskTexture(mask) end
                tex.mask = mask or nil
            end
            local x, y = right - left, bottom - top
            tex.left, tex.top, tex.right, tex.bottom = left + box[1] * x, top + box[2] * y, left + box[3] * x, top + box[4] * y
            tex.size = nil          -- (its part of the waves is still to be set)
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", sheet, "TOPLEFT", tex.left, -tex.top)
            tex:SetPoint("BOTTOMRIGHT", sheet, "TOPLEFT", tex.right, -tex.bottom)
            tex:Hide()              -- (until it is in view, and has its picture)
            tex.on = false
            w[i][n] = tex
        end
    end
    return w
end

local function KeepWater(wanted)
    for key, w in pairs(water.active) do
        if not (wanted and wanted[key]) then
            for i, pieces in ipairs(water.pieces) do
                for _, tex in ipairs(w[i]) do
                    tex:Hide()
                    pieces[#pieces + 1] = tex
                end
                w[i] = nil
            end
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
    self.more = nil
    local maps = SmoothMapAssets.living and SmoothMapAssets.living.water
    if not maps or ns.db.water == 0 then
        self.dirty = true
        return KeepWater()
    end
    local R, level = ns.Relief, nil
    for _, w in ipairs(WATER) do
        level = w[1]
        if perPixel <= w[2] then break end
    end
    local wanted, room = wipe(self.wanted), 2
    local w, h = (x2 - x1) * PAST / (1 + 2 * PAST), (y2 - y1) * PAST / (1 + 2 * PAST)
    local in1, in2, in3, in4 = x1 + w, y1 + h, x2 - w, y2 - h          -- (the view itself)
    for _, q in ipairs(self:Stretches(level)) do
        if q[1] < x2 and q[3] > x1 and q[2] < y2 and q[4] > y1 then
            wanted[q] = true
            if not self.active[q] then
                -- (past the view two with a shore a frame; what is in it never waits)
                local far = q[5] and not (q[1] < in3 and q[3] > in1 and q[2] < in4 and q[4] > in2)
                if far then room = room - 1 end
                if far and room < 0 then
                    self.more = true
                else
                    self.active[q] = PlaceWater(level, q[5], q[6], q[1], q[2], q[3], q[4])
                    self.dirty = true
                end
            end
        end
    end
    KeepWater(wanted)
    -- (pieces out of view aren't kept up with the waves; in whole squares, so that none comes in before the next time)
    local near, floor = 128, math.floor
    if not ns.Ground.Same(self.asked, level, near, x1, y1, x2, y2) then
        self[1], self[2], self[3], self[4] = floor(x1 / near) * near, floor(y1 / near) * near, floor(x2 / near + 1) * near, floor(y2 / near + 1) * near
        self.dirty = true
    end
    -- (a pan alone moves the frame they are on: nothing of theirs is to be set again)
    if self.perPixel ~= perPixel or self.much ~= ns.db.water then self.dirty = true end
    self.perPixel, self.much = perPixel, ns.db.water
end

-- One sheet's pieces in view: which picture, which part of it, and the light. As the waves go on a sheet gets its next picture
-- while nothing of it shows (much), so where there are many pieces the rest can wait for the next frame; but never where it shows.
local AT_ONCE, UNSEEN = 16, 0.06
function water:Keep(slot, file, size, high, r, g, b, much)
    local x1, y1, x2, y2 = self[1], self[2], self[3], self[4]
    for _, w in pairs(self.active) do
        for _, tex in ipairs(w[slot]) do
            local on = tex.left < x2 and tex.right > x1 and tex.top < y2 and tex.bottom > y1
            if on then
                if tex.size ~= size then
                    tex.size = size
                    local u, v = tex.left / size, tex.top / high
                    local fu, fv = math.floor(u), math.floor(v)
                    tex:SetTexCoord(u - fu, tex.right / size - fu, v - fv, tex.bottom / high - fv)
                end
                if tex.file ~= file then
                    if self.room > 0 or much > UNSEEN then
                        self.room = self.room - 1
                        tex.file = file
                        tex:SetTexture(file, "REPEAT", "REPEAT", "TRILINEAR")
                    else
                        self.dirty = true
                    end
                end
                if tex.r ~= r or tex.g ~= g or tex.b ~= b then
                    tex.r, tex.g, tex.b = r, g, b
                    tex:SetVertexColor(r, g, b)
                end
            end
            -- (one that comes into view waits for its own picture, not to show another's)
            on = on and (tex.on or tex.file == file)
            if tex.on ~= on then
                tex.on = on
                tex:SetShown(on)
            end
        end
    end
end

-- The two sizes of waves for the zoom, each laid out again only when the view
-- has moved. The pictures are few, so each passes into the next: one of a
-- size's two textures has the even ones and the other the odd, and each gets
-- its next while nothing of it shows. That also hides one still loading.
function water:Draw(now, r, g, b, lit)
    if not (self.perPixel and next(self.active)) then return end
    local frames, moved = SmoothMapAssets.living.frames, self.dirty
    -- (thirty times a second is as smooth as it needs to be)
    if not (moved or lit) and now - (self.drawn or 0) < 0.03 then return end
    self.dirty, self.drawn, self.room = nil, now, AT_ONCE
    local small, large, share = ns.Sky.Octaves(self.perPixel, WAVE_SIZE)
    -- From far off the sea is only a little alive; close by it is water.
    local strength = ns.db.water * (0.35 + 0.65 * Between(0.05, 0.5, 1 / self.perPixel))
    for i = 1, 2 do
        local size = i == 1 and small or large
        -- (halfway from one to the other both are weaker than their halves: they don't move together)
        local on = strength * (i == 1 and 1 - share or share) ^ 0.7
        local high = size * LEAN
        -- (each size its own way round, or the two would repeat together)
        local at = now / WAVE_SECONDS * Pace(size * YARD * 256 / WAVE_YARDS) * frames + math.log(size) * 13
        local n, part = math.floor(at), at % 1
        local shows = on > 0.02
        for k = 0, 1 do
            local slot = i * 2 - 1 + k
            local sheet = self.sheets[slot]
            local this = n % 2 == k             -- (this one has picture n, the other the next)
            if sheet.shows ~= shows then
                sheet.shows = shows
                sheet:SetShown(shows)
            end
            if shows then
                local file = WAVES[(this and n or n + 1) % frames]
                local much = on * (this and 1 - part or part)
                sheet:SetAlpha(much)
                if moved or lit or sheet.file ~= file then
                    sheet.file = file
                    self:Keep(slot, file, size, high, r, g, b, much)
                end
            end
        end
    end
end

-- Surf ----------------------------------------------------------------------------
-- The assets have it for three nearnesses, with the fronts further apart from
-- further off, so that they stay lines and not a haze.

local surf = { active = {}, free = {}, asked = {} }
local NEARNESS = { 6, 5, 4 }

function surf:Update(x1, y1, x2, y2, perPixel)
    local living, wanted = SmoothMapAssets.living, {}
    local data = living and living.surf
    local much = ns.db.water * Between(0.09, 0.30, 1 / perPixel)
    -- (the same squares at the same zoom: nothing to do)
    local least = data and (data.cell - 2 * data.rim) * ns.Relief:Scale(6)
    if data and ns.Ground.Same(self.asked, 6, least, x1, y1, x2, y2) and self.perPixel == perPixel and self.much == much then return end
    self.perPixel, self.much = perPixel, much
    if data and much > 0 then
        local before = 0
        for i, level in ipairs(NEARNESS) do
            local kind, following = data[level], NEARNESS[i + 1]
            -- (one passes into the next a little before it ends)
            local on = much * (before > 0 and Between(before * 0.75, before, perPixel) or 1)
                * (following and 1 - Between(kind.upto * 0.75, kind.upto, perPixel) or 1)
            before = kind.upto
            if on > 0.01 then
                local grid, scale = kind.levels[level], ns.Relief:Scale(level)
                local side = (data.cell - 2 * data.rim) * scale
                for row = math.floor(y1 / side), math.floor(y2 / side) do
                    local have = grid.rows[row]
                    if have then
                        for col = math.max(grid.col, math.floor(x1 / side)), math.floor(x2 / side) do
                            if have:byte(col - grid.col + 1) == 35 then
                                local key = level .. ":" .. col .. ":" .. row
                                wanted[key] = true
                                local s = self.active[key] or self:Place(level, col, row, side)
                                self.active[key] = s
                                s.on, s.kind = on, kind
                            end
                        end
                    end
                end
            end
        end
    end
    for key, s in pairs(self.active) do
        if not wanted[key] then
            s[1]:Hide()
            s[2]:Hide()
            self.free[#self.free + 1] = s
            self.active[key] = nil
        end
    end
    self.dirty = true
end

function surf:Place(level, col, row, side)
    local s = table.remove(self.free)
    if not s then
        s = {}
        for i = 1, 2 do
            s[i] = self.parent:CreateTexture(nil, "ARTWORK", nil, 5)
            s[i]:SetBlendMode("ADD")
            s[i]:SetSnapToPixelGrid(false)
            s[i]:SetTexelSnappingBias(0)
        end
    end
    for i = 1, 2 do
        s[i]:SetTexture(("%ssurf\\%d\\%d_%d"):format(MEDIA, level, col, row))
        s[i]:ClearAllPoints()
        s[i]:SetPoint("TOPLEFT", self.parent, "TOPLEFT", col * side, -row * side)
        s[i]:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", (col + 1) * side, -(row + 1) * side)
        s[i]:Show()
    end
    return s
end

function surf:Draw(now, r, g, b, lit)
    if not next(self.active) then return end
    local data = SmoothMapAssets.living.surf
    local wide, high = data.cell * 4, data.cell * data.phases / 4
    local moved = self.dirty
    self.dirty = nil
    self.at = self.at or {}
    for _, level in ipairs(NEARNESS) do
        -- where its fronts are, in moments, by sixteenths: less than that can't be seen
        local at = math.floor(now * 0.10 * Pace(data[level].spacing * 28) * data.phases * 16) / 16
        if moved or lit or at ~= self.at[level] then
            self.at[level] = at
            local n, part = math.floor(at), at % 1
            for _, s in pairs(self.active) do
                if s.kind == data[level] then
                    for i = 1, 2 do
                        local phase = (n + i - 1) % data.phases
                        local left, up = phase % 4 * data.cell + data.rim, math.floor(phase / 4) * data.cell + data.rim
                        local across = data.cell - 2 * data.rim
                        local tex = s[i]
                        if tex.phase ~= phase then
                            tex.phase = phase
                            tex:SetTexCoord(left / wide, (left + across) / wide, up / high, (up + across) / high)
                        end
                        tex:SetAlpha(s.on * (i == 1 and 1 - part or part))
                        if tex.r ~= r or tex.g ~= g or tex.b ~= b then
                            tex.r, tex.g, tex.b = r, g, b
                            tex:SetVertexColor(r, g, b)
                        end
                    end
                end
            end
        end
    end
end

-- Lava and fel --------------------------------------------------------------------
-- The game's own, as the website has it: two sheets of each, the second added
-- to the first, that wander their small rounds and never go anywhere.

local MOLTEN = { "lava", "fel" }
local MOLTEN_SIZE = 1000        -- screen pixels a sheet is at most wide, and in picture units at least
local MOLTEN_LEAST = 288
local molten = { active = {}, free = {}, asked = {} }

function molten:Update(x1, y1, x2, y2, perPixel)
    local living, wanted = SmoothMapAssets.living, {}
    self.much = math.min(1, ns.db.water * 2)
    self.perPixel = perPixel
    if ns.Ground.Same(self.asked, self.much > 0 and 6 or 0, ns.Ground.Side(6), x1, y1, x2, y2) then return end
    self.dirty = true
    if living and living.lava and self.much > 0 then
        for k, name in ipairs(MOLTEN) do
            ns.Relief:ForTextures(6, x1, y1, x2, y2, function(col, row, left, top, right, bottom)
                local key = k .. ":" .. col .. ":" .. row
                wanted[key] = true
                if self.active[key] then return end
                local m = table.remove(self.free) or { mask = ns.Soft(self.parent:CreateMaskTexture()), {}, {} }
                m.mask:SetTexture(("%s%s\\6\\%d_%d"):format(MEDIA, name, col, row), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                local pad = ns.Relief.gutter * ns.Relief:Scale(6)
                m.mask:ClearAllPoints()
                m.mask:SetPoint("TOPLEFT", self.parent, "TOPLEFT", left - pad, pad - top)
                m.mask:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", right + pad, -(bottom + pad))
                -- (in the boxes that hold any: a pool of it had the whole window painted twice)
                local boxes, w, h = ns.Lies.In(name, "6_" .. col .. "_" .. row), right - left, bottom - top
                for i = 1, 2 do
                    for n, box in ipairs(boxes) do
                        local tex = m[i][n]
                        if not tex then
                            tex = ns.Soft(self.parent:CreateTexture(nil, "ARTWORK", nil, 2 + i))
                            tex:SetBlendMode(i == 1 and "BLEND" or "ADD")
                            tex:AddMaskTexture(m.mask)
                            tex:SetVertexColor(0.86, 0.78, 0.78)
                            m[i][n] = tex
                        end
                        tex:SetTexture(MEDIA .. "molten\\" .. name .. i, "REPEAT", "REPEAT", "TRILINEAR")
                        tex.left, tex.top, tex.right, tex.bottom = left + box[1] * w, top + box[2] * h, left + box[3] * w, top + box[4] * h
                        tex:ClearAllPoints()
                        tex:SetPoint("TOPLEFT", self.parent, "TOPLEFT", tex.left, -tex.top)
                        tex:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", tex.right, -tex.bottom)
                        tex:Show()
                    end
                end
                m.count = #boxes
                self.active[key] = m
            end, { levels = living[name] })
        end
    end
    for key, m in pairs(self.active) do
        if not wanted[key] then
            for i = 1, 2 do
                for _, tex in ipairs(m[i]) do tex:Hide() end
            end
            self.free[#self.free + 1] = m
            self.active[key] = nil
        end
    end
end

function molten:Draw(now)
    if not next(self.active) or not self.dirty and now - (self.drawn or 0) < 0.03 then return end
    self.drawn, self.dirty = now, nil
    -- (from further off a sheet is larger, by whole doubles, so that it can be seen)
    local size = math.max(MOLTEN_LEAST, 2 ^ math.floor(math.log(self.perPixel * MOLTEN_SIZE) / math.log(2)) * 0.75)
    for i = 1, 2 do
        local x = 0.02 * math.sin(now * 0.11 + i * 9) + (i - 1) * 0.37
        local y = 0.02 * math.cos(now * 0.09 + i * 7) + (i - 1) * 0.21
        local much = self.much * (i == 1 and 1 or 0.62 + 0.1 * math.sin(now * 0.5))
        for _, m in pairs(self.active) do
            for n = 1, m.count do
                local tex = m[i][n]
                local u, v = tex.left / size + x, tex.top / (size * LEAN) + y
                u, v = u - math.floor(u), v - math.floor(v)
                tex:SetTexCoord(u, u + (tex.right - tex.left) / size, v, v + (tex.bottom - tex.top) / (size * LEAN))
                tex:SetAlpha(much)
            end
        end
    end
end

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
            mask = ns.Soft(parent:CreateMaskTexture())
            mask:SetTexture(MEDIA .. "mist\\" .. kind.mask, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
            mask:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
            mask:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", ns.Relief.width, -ns.Relief.height)
            masks[kind.mask] = mask
        end
        local function Sheet()
            local tex = ns.Soft(parent:CreateTexture(nil, "ARTWORK", nil, n - 4))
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
    if ns.Ground.Same(banks.asked, 0, TILE, x1, y1, x2, y2) then return true end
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
    water:Create(waterFrame)
    waterFrame = ns.Ground.Over(waterFrame, 4)          -- (the rest lies over the waves)
    molten.parent, surf.parent = waterFrame, waterFrame
    CreateAir(airFrame)
    ns.Whirl:Create(waterFrame)
    ns.Flames:Create(airFrame)
    self.light = nil
    self:Cycle()
end

-- As the view moves. All of it is laid out a little past the view, which costs nothing, so that no edge of it is seen to
-- come late; and the mist, which goes by the view itself, in every frame of a pan (late: new land took long, the rest waits). The
-- fog of war's paper never waits: land not found yet would lie bare for those frames, wherever the view leaps to.
function Living:Update(x1, y1, x2, y2, perPixel, late)
    local w, h = (x2 - x1) * PAST, (y2 - y1) * PAST
    air:Update(x1 - w, y1 - h, x2 + w, y2 + h, perPixel)
    ns.Part("the fog of war in view", ns.Fog.Update, ns.Fog, x1, y1, x2, y2)
    if late then return end
    water:Update(x1 - w, y1 - h, x2 + w, y2 + h, perPixel)
    surf:Update(x1 - w, y1 - h, x2 + w, y2 + h, perPixel)
    molten:Update(x1 - w, y1 - h, x2 + w, y2 + h, perPixel)
    ns.Whirl:Update(x1, y1, x2, y2, perPixel)
    ns.Flames:Update(x1, y1, x2, y2, perPixel)
    ns.Fleet:Update(x1, y1, x2, y2, perPixel)
    ns.Lifts:Update(x1, y1, x2, y2, perPixel)
    ns.Doors:Update(x1, y1, x2, y2, perPixel)
    ns.Flights:Update(x1, y1, x2, y2, perPixel)
    -- (after the dungeons, flight masters and stops, which it keeps out of the way of)
    ns.Part("townsfolk in view", ns.Townsfolk.Update, ns.Townsfolk, x1, y1, x2, y2, perPixel)
    ns.Flyers:Update(x1, y1, x2, y2, perPixel)
    ns.Birds:Update(x1, y1, x2, y2, perPixel)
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
    return ns.Flames:Again() or water.more or ns.Fog:Again() or again
end

-- Every frame, once the view is laid out: what moves. (Never before that: what lies in the view would show for a frame as it
-- was for the last, and mist and waves shook with every pan.)
function Living:Draw(elapsed)
    local light, lit, db, now = self.light, self.lit, ns.db, GetTime()
    local deep = db.night
    water:Draw(now, light[1], light[2], light[3], lit)
    surf:Draw(now, light[1], light[2], light[3], lit)
    molten:Draw(now)
    air:Draw(now, light[1], light[2], light[3], light[5], light[4], light[4] * deep, lit)
    ns.Whirl:Draw(now, elapsed, light[1], light[2], light[3])
    ns.Fleet:Draw(now, elapsed, light[1], light[2], light[3], light[4] * db.lights * deep)
    ns.Lifts:Draw(light[1], light[2], light[3])
    ns.Flyers:Draw(now, light[1], light[2], light[3])
    ns.Birds:Draw(now, light[1], light[2], light[3])
    ns.Flames:Draw(now, light[1], light[2], light[3], light[4] * db.lights * deep)
    ns.Part("the fog of war", ns.Fog.Draw, ns.Fog, elapsed, light[1], light[2], light[3])
end
