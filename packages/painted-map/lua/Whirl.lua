local _, ns = ...

-- The Maelstrom, in the sea between the continents: a film of the website's,
-- whose water is worked out for each pixel as no addon can (living.py's
-- whirl). There are two of it, all of it with its storm, and from near the
-- funnel alone, sharper, laid over the first. Their pictures are few, so each
-- passes into the next: the one that shows, whole, and over it the next,
-- coming in.
-- It needs of each addon ns.db.whirl, how strong it is, 0 to 1.
-- (packages/painted-map has the source, for Road to Sixty and Smooth Map
-- alike. Change it there; bun run sync copies it into both addons.)

local Whirl = {}
ns.Whirl = Whirl

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\whirl\\"
local X, Y, RADIUS = 29300, 15700, 1950         -- its eye and its funnel's radius, in picture units
local LEAN = math.cos(math.rad(35))
local SECONDS = 8               -- the film's length
local SHOTS = { "far", "near" }
local NEAR, FAR = 4, 7          -- picture units a screen pixel covers: up to NEAR the funnel's own film shows whole, from FAR not at all

local films = {}
---@type any
local flash

---@return any
local function Texture(parent, sublevel)
    local tex = parent:CreateTexture(nil, "OVERLAY", nil, sublevel)
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    return tex
end

local function Lay(region, parent, half)
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", X - half[1], half[2] - Y)
    region:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", X + half[1], -(Y + half[2]))
end

function Whirl:Create(parent)
    self.parent, self.shown = parent, nil
    local size = SmoothMapAssets.living and SmoothMapAssets.living.whirl
    if not size then return end
    for i, shot in ipairs(SHOTS) do
        ---@type any
        local mask = ns.Layers.Soft(parent:CreateMaskTexture())
        mask:SetTexture(MEDIA .. "round", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        Lay(mask, parent, size[shot])
        ---@type any
        local film = { shot = shot, Texture(parent, i * 2 - 2), Texture(parent, i * 2 - 1) }
        for n = 1, 2 do
            local tex = film[n]
            Lay(tex, parent, size[shot])
            tex:AddMaskTexture(mask)
        end
        films[i] = film
    end
    self.reach = size.far
    flash = Texture(parent, 5)
    flash:SetTexture(MEDIA .. "flash", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
    flash:SetBlendMode("ADD")
    flash:SetVertexColor(0.75, 0.82, 1)
    flash:Hide()
end

function Whirl:Update(x1, y1, x2, y2, perPixel)
    local reach = self.reach
    self.shown = reach and ns.db.whirl > 0 and x2 > X - reach[1] and x1 < X + reach[1] and y2 > Y - reach[2] and y1 < Y + reach[2]
    local near = math.max(0, math.min(1, (FAR - perPixel) / (FAR - NEAR)))
    for i, film in ipairs(films) do
        film.much = self.shown and ns.db.whirl * (i == 1 and 1 or near) or 0
        for _, tex in ipairs(film) do tex:SetShown(film.much > 0) end
        film.at = nil           -- (all set again)
    end
    if flash and not self.shown then flash:Hide() end
end

-- Lightning: now and then, a flicker or two somewhere in the storm.
local strike, nextStrike = nil, 0
local function Lightning(parent, now, much)
    if not strike then
        if now < nextStrike then return end
        local way, far = math.random() * 2 * math.pi, 1.0 + 0.6 * math.random()
        local size = RADIUS * (0.35 + 0.3 * math.random())
        flash:ClearAllPoints()
        flash:SetPoint("CENTER", parent, "TOPLEFT", X + math.cos(way) * far * RADIUS, -(Y + math.sin(way) * far * RADIUS * LEAN))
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
    local frames = SmoothMapAssets.living.frames
    local at = now / SECONDS * frames
    local n, part = math.floor(at) % frames, at % 1
    for _, film in ipairs(films) do
        if film.much > 0 then
            if film.at ~= n then
                film.at = n
                film[1]:SetTexture(MEDIA .. film.shot .. "\\" .. n, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                film[2]:SetTexture(MEDIA .. film.shot .. "\\" .. (n + 1) % frames, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                film[1]:SetAlpha(film.much)
            end
            film[2]:SetAlpha(film.much * part)
            if film.r ~= r or film.g ~= g or film.b ~= b then
                film.r, film.g, film.b = r, g, b
                film[1]:SetVertexColor(r, g, b)
                film[2]:SetVertexColor(r, g, b)
            end
        end
    end
    Lightning(self.parent, now, ns.db.whirl)
end
