local _, ns = ...

-- Close by: every lamp, torch and fire flickers by night, each to itself, and
-- chimneys smoke by day and night. Both only for those in view, and only near
-- enough to make them out; from further off the lights are in the night's own
-- pictures (Ground.lua), which these add their unrest to.

local Flames = { asked = {} }
ns.Flames = Flames

local GLOW = "Interface\\AddOns\\SmoothMapAssets\\Living\\whirl\\flash"     -- a soft round light
local PUFF = "Interface\\AddOns\\SmoothMapAssets\\Living\\mist\\puff"
local NEAR = 1.6                -- picture units a screen pixel covers: none from further off
local MOST, MOST_SMOKE = 140, 26        -- flames and chimneys at once
local AT_ONCE = 12              -- flames made in one frame, and a quarter as many chimneys
local PUFFS = 6                 -- to a chimney
local FLICKERS, SMOKES = 30, 20 -- how often a second each flame, and each chimney's smoke, is set anew: some of them in each frame
local MARGIN = 96               -- picture units past the view that are looked through too, so that a pan need not do it each frame
local YARD = 512 / (1600 / 3)

local parent
local flames, chimneys = { n = 0 }, { n = 0 }

local function Texture(file, blend)
    local tex = parent:CreateTexture(nil, "OVERLAY")
    tex:SetTexture(file)
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    tex:SetBlendMode(blend)
    return tex
end

function Flames:Create(frame)
    parent = frame
end

-- Calls fn(x, y, the rest) for what a table of squares holds in the view, a
-- square's text taken apart the first time it is seen.
local parsed = {}
local function InView(name, x1, y1, x2, y2, fn)
    local squares = SmoothMapAssets.living[name]
    parsed[name] = parsed[name] or {}
    for col = math.floor(x1 / 512), math.floor(x2 / 512) do
        for row = math.floor(y1 / 512), math.floor(y2 / 512) do
            local key = col .. "_" .. row
            local list = parsed[name][key]
            if not list and squares[key] then
                list = {}
                for one in squares[key]:gmatch("[^;]+") do
                    local v = {}
                    for number in one:gmatch("[^,]+") do v[#v + 1] = tonumber(number) end
                    v[1], v[2] = v[1] + col * 512, v[2] + row * 512
                    list[#list + 1] = v
                end
                parsed[name][key] = list
            end
            for _, v in ipairs(list or {}) do
                if v[1] >= x1 and v[1] <= x2 and v[2] >= y1 and v[2] <= y2 then fn(v) end
            end
        end
    end
end

function Flames:Update(x1, y1, x2, y2, perPixel)
    local living = SmoothMapAssets.living
    local near = living and living.flames and perPixel <= NEAR
    self.much = near and math.min(1, (NEAR - perPixel) / (NEAR * 0.4)) or 0
    local same = ns.Ground.Same(self.asked, near and (self.dark and 2 or 1) or 0, MARGIN, x1, y1, x2, y2)
    if same and not self.short then return end
    self.short = nil
    x1, y1, x2, y2 = x1 - MARGIN, y1 - MARGIN, x2 + MARGIN, y2 + MARGIN
    local n, made = 0, 0
    if near and self.dark then
        InView("flames", x1, y1, x2, y2, function(v)
            if n >= MOST then return end
            local f = flames[n + 1]
            if not f and made >= AT_ONCE then
                self.again, self.short = true, true         -- (the rest with the next frame)
                return
            end
            n = n + 1
            if not f then
                made = made + 1
                f = { Texture(GLOW, "ADD") }
                flames[n] = f
            end
            if f.of ~= v then
                f.of, f.strength = v, v[5]
                f.seed = (v[1] * 12.9898 + v[2] * 78.233) % 6.2832
                local c, size = living.colours[v[3]], v[4] * 2.6
                f[1]:SetVertexColor(c[1], c[2], c[3])
                f[1]:SetSize(size, size)
                f[1]:ClearAllPoints()
                f[1]:SetPoint("CENTER", parent, "TOPLEFT", v[1], -v[2])
                f[1]:SetAlpha(0)            -- (until its turn)
            end
            if n > flames.n then f[1]:Show() end
        end)
    end
    for i = n + 1, flames.n do flames[i][1]:Hide() end
    flames.n = n
    n = 0
    if near then
        InView("smoke", x1, y1, x2, y2 + 30, function(v)
            if n >= MOST_SMOKE then return end
            local c = chimneys[n + 1]
            if not c and made >= AT_ONCE then
                self.again, self.short = true, true
                return
            end
            n = n + 1
            if not c then
                made = made + 4
                c = {}
                for i = 1, PUFFS do c[i] = Texture(PUFF, "BLEND") end
                chimneys[n] = c
            end
            if c.x ~= v[1] or c.y ~= v[2] then
                for i = 1, PUFFS do c[i]:SetAlpha(0) end
            end
            c.x, c.y = v[1], v[2]
            c.seed = (v[1] * 0.137 + v[2] * 0.731) % 1
            if n > chimneys.n then
                for i = 1, PUFFS do c[i]:Show() end
            end
        end)
    end
    for i = n + 1, chimneys.n do
        for k = 1, PUFFS do chimneys[i][k]:Hide() end
    end
    chimneys.n = n
end

-- Which of n are next, when share of them is to be done in this frame: the first, and how many.
function Flames:Some(what, n, share)
    local due = math.min(n, (self[what .. "Due"] or 0) + n * share)
    local many = math.floor(due)
    local from = self[what] or 1
    self[what .. "Due"], self[what] = due - many, n > 0 and (from + many - 1) % n + 1 or 1
    return from, many
end

function Flames:Draw(now, r, g, b, dark)
    local was = self.dark
    self.dark = dark > 0.02
    if self.dark ~= was then self.again = true end
    -- (a part of them in each frame, one after another, so that no frame has them all)
    local elapsed = math.min(0.1, now - (self.now or now))
    self.now = now
    local from, many = self:Some("flame", flames.n, elapsed * FLICKERS)
    for k = from, from + many - 1 do
        local f = flames[(k - 1) % flames.n + 1]
        local q = now * 7 + f.seed * 9.7
        local unrest = 0.62 + 0.2 * math.sin(q) + 0.12 * math.sin(q * 2.31 + 1) + 0.06 * math.sin(q * 4.7)
        f[1]:SetAlpha(dark * self.much * f.strength * unrest)
    end
    from, many = self:Some("smoke", chimneys.n, elapsed * SMOKES)
    for i = from, from + many - 1 do
        local c = chimneys[(i - 1) % chimneys.n + 1]
        local tinted = c.r == r and c.g == g and c.b == b
        c.r, c.g, c.b = r, g, b
        for k = 1, PUFFS do
            local life = (now * 0.07 + k / PUFFS + c.seed) % 1
            local tex = c[k]
            local size = (3 + life * 11) * YARD
            tex:SetSize(size, size)
            tex:SetPoint("CENTER", parent, "TOPLEFT",
                c.x + (life * life * 13 + math.sin(life * 6 + c.seed * 30) * 1.2 * life) * YARD, -(c.y - life * 17 * YARD))
            if not tinted then tex:SetVertexColor(r * 0.86, g * 0.85, b * 0.85) end
            tex:SetAlpha(self.much * 0.55 * math.min(1, life * 8) * (1 - life) * (1 - life))
        end
    end
end

-- True once when night falls or ends: the flames in view are then to be found again.
function Flames:Again()
    local again = self.again
    self.again = nil
    return again
end
