local _, ns = ...

-- The water on the painted map: the website's sea, the surf along the shores,
-- and the lava and fel (the Maelstrom is Smooth Map's own). An addon has no shaders,
-- so each is a picture that repeats, slid along under a mask of where it lies
-- (Smooth Map Assets' living.py):
--   water   the website's sea as pictures of one square of it, gone round,
--           over every stretch of water in view
--   surf    small squares along the shores, each with a wave's way in as
--           moments side by side, one passing into the next
-- The sea's pattern keeps its size on the screen (Octaves), so it costs the
-- same at any zoom: two sizes are drawn, one passing into the other.
--
-- It is laid on a frame in picture units (Relief.lua), and needs of each
-- addon ns.db.water, how strong it is, 0 to 1.
-- (packages/painted-map has the source, for Road to Sixty and Smooth Map
-- alike. Change it there; bun run sync copies it into both addons.)

local Water = {}
ns.Water = Water

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\"
local PAST = 0.12               -- how far past the view it is to be laid out, in views, so that no edge of it is seen to come late
Water.PAST = PAST
local WAVE_SECONDS = 8          -- the waves' way round their pictures, where the pattern is WAVE_YARDS wide
local WAVE_SIZE = 1000          -- screen pixels their pattern is at most wide
local WAVE_YARDS = 1024
local YARD = 1600 / 3 / 512     -- yards a picture unit
local LEAN = math.cos(math.rad(35))     -- how much the picture is squashed from north to south
-- The water's maps, and how many picture units a screen pixel may cover for each.
local WATER = { { 6, 5 }, { 4, 22 }, { 2, math.huge } }

local function Between(a, b, v)
    local t = math.max(0, math.min(1, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)
end

Water.Between = Between

-- How fast things of a size go: big seas take their time, so from far off nearly nothing moves. (The website's.)
local function Pace(yards)
    return math.min(1.5, (256 / yards) ^ 0.85)
end

-- The octaves of a pattern that repeats: which two sizes (powers of two, in
-- picture units) to draw when a screen pixel covers perPixel of them, for the
-- pattern to stay about size pixels wide, and how much of the larger. Zooming,
-- one passes into the next, so it never jumps nor ever gets too fine to see.
local function Octaves(perPixel, size)
    local k = math.log(perPixel * size) / math.log(2)
    local small = math.floor(k)
    local share = k - small
    return 2 ^ small, 2 ^ (small + 1), share * share * (3 - 2 * share)
end
Water.Octaves = Octaves         -- (for the test)

-- Waves --------------------------------------------------------------------------

-- (the pictures' files by their number: a name made anew for each step of each would be rubbish)
local WAVES = setmetatable({}, { __index = function(all, picture)
    all[picture] = ("%swaves\\%d"):format(MEDIA, picture)
    return all[picture]
end })

-- Two sizes of waves, and two pictures of each, as one passes into the next: a frame for each of the four, so that fading one
-- is one call however many pieces it lies in. On each, the pieces are the boxes that hold any water (Lies.lua).
local water = { active = {}, free = {}, wanted = {}, sheets = {}, pieces = {}, asked = {} }

function water:Create(parent, apart)
    self.parent = parent
    for i = 1, 4 do
        self.sheets[i] = ns.Layers.Over(parent, (i - 1) * apart)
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
    local mask = col and (w.mask or ns.Layers.Soft(water.parent:CreateMaskTexture()))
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
                tex = ns.Layers.Soft(sheet:CreateTexture(nil, "ARTWORK", nil, i))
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
    if not ns.Layers.Same(self.asked, level, near, x1, y1, x2, y2) then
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
    local small, large, share = Octaves(self.perPixel, WAVE_SIZE)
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
    if data and ns.Layers.Same(self.asked, 6, least, x1, y1, x2, y2) and self.perPixel == perPixel and self.much == much then return end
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
    if ns.Layers.Same(self.asked, self.much > 0 and 6 or 0, ns.Layers.Side(6), x1, y1, x2, y2) then return end
    self.dirty = true
    if living and living.lava and self.much > 0 then
        for k, name in ipairs(MOLTEN) do
            ns.Relief:ForTextures(6, x1, y1, x2, y2, function(col, row, left, top, right, bottom)
                local key = k .. ":" .. col .. ":" .. row
                wanted[key] = true
                if self.active[key] then return end
                local m = table.remove(self.free) or { mask = ns.Layers.Soft(self.parent:CreateMaskTexture()), {}, {} }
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
                            tex = ns.Layers.Soft(self.parent:CreateTexture(nil, "ARTWORK", nil, 2 + i))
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

-- All of it ------------------------------------------------------------------------

-- apart: how many frame levels lie between the four sheets of waves, one, or 0 where there is no room for them. Gives the
-- frame over the waves, for what else is on the water.
function Water:Create(parent, apart)
    water:Create(parent, apart)
    local over = ns.Layers.Over(parent, 3 * apart + 1)
    molten.parent, surf.parent = over, over
    return over
end

-- As the view moves: what is in x1, y1 - x2, y2, with a screen pixel covering perPixel picture units.
function Water:Update(x1, y1, x2, y2, perPixel)
    water:Update(x1, y1, x2, y2, perPixel)
    surf:Update(x1, y1, x2, y2, perPixel)
    molten:Update(x1, y1, x2, y2, perPixel)
end

-- Whether some of it is still to be laid out: the view has to be laid out again.
function Water:More()
    return water.more
end

-- Every frame, once the view is laid out. r, g, b: the light on it; lit: it has changed.
function Water:Draw(now, r, g, b, lit)
    water:Draw(now, r, g, b, lit)
    surf:Draw(now, r, g, b, lit)
    molten:Draw(now)
end
