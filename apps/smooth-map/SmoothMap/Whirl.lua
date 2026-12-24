local _, ns = ...

-- The Maelstrom, in the sea between the continents. What stays still are its
-- body, its hole, and where its arms and its storm lie. What moves is foam and
-- cloud wound into a spiral that is the same again at half the size
-- (living.py's whirl): shrunk to half and turned by WIND for each e-fold of
-- it, each speck runs in along its arm, and at half the picture is back where
-- it began, so it goes on for ever without a seam.

local Whirl = {}
ns.Whirl = Whirl

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\whirl\\"
local X, Y, ACROSS = 29300, 15700, 2650         -- its eye, and half its width, in picture units
local LEAN = math.cos(math.rad(35))
local WIND = 2.1177                             -- as living.py winds it (WHIRL_WIND)

-- What runs in, from the bottom up: its picture, what cuts it to shape, how
-- strong, the seconds it takes to halve, and how far along it starts.
local RUNS = {
    { "lace", "arms", 0.80, 9, 0 },
    { "lace", "arms", 0.35, 5.5, 0.4 },
    { "storm", "banks", 0.85, 21, 0 },
}
local parts, runs, flash

local function Texture(parent, sublevel, file, blend)
    local tex = parent:CreateTexture(nil, "OVERLAY", nil, sublevel)
    tex:SetTexture(MEDIA .. file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    tex:SetBlendMode(blend or "BLEND")
    return tex
end

local function Lay(region, parent)
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", X - ACROSS, ACROSS * LEAN - Y)
    region:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", X + ACROSS, -(Y + ACROSS * LEAN))
end

function Whirl:Create(parent)
    runs = {}
    local body, hole = Texture(parent, 0, "body"), Texture(parent, 3, "hole")
    Lay(body, parent)
    Lay(hole, parent)
    parts = { body, hole }
    for i, run in ipairs(RUNS) do
        local tex, mask = Texture(parent, i == 3 and 4 or i, run[1]), parent:CreateMaskTexture()
        mask:SetTexture(MEDIA .. run[2], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        Lay(mask, parent)
        Lay(tex, parent)
        tex:AddMaskTexture(mask)
        runs[i] = tex
        parts[#parts + 1] = tex
    end
    flash = Texture(parent, 5, "flash", "ADD")
    flash:SetVertexColor(0.75, 0.82, 1)
    flash:Hide()
    self.parent, self.shown = parent, nil
end

function Whirl:Update(x1, y1, x2, y2, perPixel)
    self.shown = ns.db.whirl > 0 and x2 > X - ACROSS and x1 < X + ACROSS and y2 > Y - ACROSS and y1 < Y + ACROSS
    for _, tex in ipairs(parts) do tex:SetShown(self.shown) end
    if not self.shown then flash:Hide() end
    -- (from far off the foam would only glitter)
    self.fine = math.max(0.45, math.min(1, 14 / perPixel))
end

-- Lightning: now and then, a flicker or two somewhere in the storm.
local strike, nextStrike = nil, 0
local function Lightning(parent, now, much)
    if not strike then
        if now < nextStrike then return end
        local way, far = math.random() * 2 * math.pi, 0.45 + 0.35 * math.random()
        local size = ACROSS * (0.16 + 0.14 * math.random())
        flash:ClearAllPoints()
        flash:SetPoint("CENTER", parent, "TOPLEFT", X + math.cos(way) * far * ACROSS, -(Y + math.sin(way) * far * ACROSS * LEAN))
        flash:SetSize(size * 2, size * 2 * LEAN)
        strike = now
    end
    local t = now - strike
    if t > 0.6 then
        strike, nextStrike = nil, now + 2.5 + 7 * math.random()
        flash:Hide()
        return
    end
    flash:Show()
    flash:SetAlpha(much * 0.8 * math.exp(-t * 7) * (0.65 + 0.35 * math.sin(t * 62)))
end

function Whirl:Draw(now, _, r, g, b)
    if not self.shown then return end
    local much = ns.db.whirl
    for i, run in ipairs(RUNS) do
        local at = (now / run[4] + run[5]) % 1
        local half, turn = 0.25 / math.sqrt(2) * 2 ^ at, -WIND * math.log(2) * at
        local c, s = half * math.cos(turn), half * math.sin(turn)
        -- The corners, turned about the middle: upper left, lower left, upper right, lower right.
        runs[i]:SetTexCoord(0.5 - c + s, 0.5 - s - c, 0.5 - c - s, 0.5 - s + c, 0.5 + c + s, 0.5 + s - c, 0.5 + c - s, 0.5 + s + c)
        runs[i]:SetAlpha(run[3] * much * (i < 3 and self.fine or 1))
    end
    parts[1]:SetAlpha(much)
    parts[2]:SetAlpha(much)
    if r ~= self.r or g ~= self.g or b ~= self.b then
        self.r, self.g, self.b = r, g, b
        for _, tex in ipairs(parts) do tex:SetVertexColor(r, g, b) end
    end
    Lightning(self.parent, now, much)
end
