local _, ns = ...

-- Gulls over Stormwind's harbour, each on the round the game's own gull
-- flies, and a loose flock of them that goes round the city; nowhere else.
-- The website's (packages/map's birds.ts): change both. They are pictures
-- here (Smooth Map Assets' birds.py), one for each moment of the round in
-- each heading, and larger than life, or nobody would see them.
--
-- SmoothMapAssets.birds, from 1.1.0 on:
--   seconds, frames = how long the round is and how many pictures it has;
--   turns = the headings, from east round to the north, each = how many of
--   them a sheet holds; across = pictures in a row of a sheet, cell = a
--   picture's share of the sheet's side, fills = how much of it a bird is
--   wide at most, sizes = the pictures' pixels, with sheets for each;
--   mid = { where a bird is at moments evenly apart, x, y, up, ... } yards
--   off its place, the model's own way
--   gulls = { { x, y (picture units), turned (radians), how wide the round
--   is, how many yards over it, how fast }, ... }

local Birds = {}
ns.Birds = Birds

local FOLDER = "Interface\\AddOns\\SmoothMapAssets\\Living\\birds\\"
local YARD = 512 / (1600 / 3)   -- picture units a yard
local COS, SIN = math.cos(math.rad(35)), math.sin(math.rad(35))
local COMES, FULL = 0.22, 0.42  -- pixels a picture unit, from which on they show, and are all there
local RISES = 1.8               -- how many times as far up and down its round takes one
local LEFT, TOP, RIGHT, BOTTOM = 37880, 16330, 39140, 17030             -- the part of the picture they are in
local DARK = 0.24               -- their shadows, and how wide a bird is, in pixels, from which on they show, and are all there: a smaller one's can't be seen
local CASTS, WHOLE = 8.5, 10
local FLOCK = { birds = 13, x = 38650, y = 16690, wide = 330, high = 190, seconds = 95, up = 34 }       -- its round over Stormwind, and yards over the ground
local BEATS, LONG = 0.06, 1.2   -- the stretch of the gull's round in which it beats its wings: from where, and how many seconds

local floor, max, min, sin, cos, atan2, sqrt, pi = math.floor, math.max, math.min, math.sin, math.cos, math.atan2, math.sqrt, math.pi

local parent, data
local all = {}                  -- a pair of textures and which gull it is: { art, shadow, x, y, ... }; the flock's come last
local many = 0                  -- how many of them are over the harbour
local shown = false
local span, alpha, dark, pixel = 0, 0, 0, 1
local size                      -- the sheets in use

local function Hash(i)
    local v = sin(i * 127.1 + 11.7) * 43758.5453
    return v - floor(v)
end

-- Where on its round one is, at so many rounds: yards off its place, the model's own way.
local function Middle(at)
    local mid = data.mid
    local n = #mid / 3
    local f = (at - floor(at)) * n
    local a = floor(f) % n
    local b, t = (a + 1) % n, f - floor(f)
    a, b = a * 3, b * 3
    return mid[a + 1] + (mid[b + 1] - mid[a + 1]) * t, mid[a + 2] + (mid[b + 2] - mid[a + 2]) * t, mid[a + 3] + (mid[b + 3] - mid[a + 3]) * t
end
Birds.Middle = Middle           -- (for the test)

-- One of the flock: where it is, and which way it flies (from east round to the south). Each is a little behind the one before.
local function Lead(t)
    local w = t / FLOCK.seconds * 2 * pi
    return FLOCK.x + cos(w) * FLOCK.wide + sin(w * 3) * 40, FLOCK.y + sin(w) * FLOCK.high + cos(w * 2) * 30
end
local function Flocking(now, i)
    local row, side = math.ceil(i / 2), i % 2 == 1 and 1 or -1
    local t = now - row * 0.55 - Hash(i + 3) * 0.5
    local x, y = Lead(t)
    local x2, y2 = Lead(t + 0.4)
    local dx, dy = x2 - x, (y2 - y) / COS
    local long = sqrt(dx * dx + dy * dy)
    local off = side * (row * 9 + Hash(i) * 7) + sin(now * 0.7 + i * 2) * 3
    return x - dy / long * off, y + dx / long * off * COS, atan2(dy, dx)
end

local function Texture(layer)
    local tex = ns.Soft(parent:CreateTexture(nil, layer))
    tex:Hide()
    return tex
end

local function Show(on)
    if shown == on then return end
    shown = on
    for _, one in ipairs(all) do
        one.art:SetShown(on)
        one.shadow:SetShown(on and dark > 0)
        one.dark = nil
    end
end

-- Lays one down: its middle there on the picture, yards up, at a moment of its round, turned (radians).
local function Lay(one, x, y, up, at, turn, r, g, b, now)
    local art, shadow = one.art, one.shadow
    -- (none over the fog of war's paper, nor on the water beside a coast it hides)
    local veil = ns.Fog:Veil(one, x, y, now)
    local alpha, dark = alpha * veil, dark * veil
    -- (a model turned by nothing looks to the west)
    local yaw = turn / (2 * pi) * data.turns + data.turns / 2
    local whole = floor(yaw + 0.5)
    local heading = whole % data.turns
    local file = "gull_" .. size .. "_" .. floor(heading / data.each)
    if one.file ~= file then
        one.file = file
        art:SetTexture(FOLDER .. file, "CLAMP", "CLAMP", "TRILINEAR")
        shadow:SetTexture(FOLDER .. file, "CLAMP", "CLAMP", "TRILINEAR")
    end
    local n = heading % data.each * data.frames + floor((at - floor(at)) * data.frames) % data.frames
    local by = (yaw - whole) / data.turns * 2 * pi
    if one.n ~= n or one.by ~= by then
        one.n, one.by = n, by
        -- (turned as the leaning ground is, by what is left between two headings; no more of the cell than the bird needs, or the next one's wings came into it)
        local cell, half = data.cell, data.cell * data.fills / 2
        local u, v = (n % data.across + 0.5) * cell, (floor(n / data.across) + 0.5) * cell
        local c, s = cos(by) * half, sin(by) * half
        local p, q = s / COS, s * COS
        art:SetTexCoord(u - c + p, v - q - c, u - c - p, v - q + c, u + c + p, v + q - c, u + c - p, v + q + c)
        shadow:SetTexCoord(u - c + p, v - q - c, u - c - p, v - q + c, u + c + p, v + q - c, u + c - p, v + q + c)
    end
    if one.span ~= span then
        one.span = span
        art:SetSize(span, span)
        shadow:SetSize(span * 0.92, span * 0.8)
    end
    if one.r ~= r or one.g ~= g or one.b ~= b then
        one.r, one.g, one.b = r, g, b
        art:SetVertexColor(r, g, b)
    end
    if one.alpha ~= alpha then
        one.alpha = alpha
        art:SetAlpha(alpha)
    end
    if one.dark ~= dark then
        one.dark = dark
        shadow:SetAlpha(dark)
        shadow:SetShown(dark > 0)
    end
    art:SetPoint("CENTER", parent, "TOPLEFT", x, -(y - up * SIN * YARD))
    if dark == 0 then return end
    -- (where the light throws it, and no further off than it can still be told whose it is)
    local off = min(max(up, 0), 40) * 0.16 * YARD
    shadow:SetPoint("CENTER", parent, "TOPLEFT", x + off, -(y + off / 3))
end

function Birds:Create(under)
    data = SmoothMapAssets.birds
    if not data then return end         -- (Smooth Map Assets before 1.1.0)
    parent = CreateFrame("Frame", nil, under)
    parent:SetAllPoints()
    parent:SetFrameLevel(under:GetFrameLevel() + 1)
    for i, d in ipairs(data.gulls) do
        local wide = d[4]
        all[i] = { x = d[1], y = d[2], turn = d[3], c = cos(d[3]), s = sin(d[3]), wide = wide * YARD, up = d[5], rounds = d[6] / wide / data.seconds, phase = Hash(d[1] + d[2]) * 13 / data.seconds }
    end
    many = #all
    for _ = 1, FLOCK.birds do all[#all + 1] = {} end
    for _, one in ipairs(all) do
        one.shadow, one.art = Texture("BACKGROUND"), Texture("ARTWORK")
        one.shadow:SetVertexColor(0, 0, 0)
    end
    self.all, self.data = all, data     -- (for the test)
end

function Birds:Update(x1, y1, x2, y2, perPixel)
    if not data then return end
    -- (what a pixel was on the screen they were sized for: 1080 high)
    local _, high = GetPhysicalScreenSize()
    pixel = max(1, (high or 1080) / 1080)
    local k = 1 / (perPixel * pixel)
    alpha = ns.db.flyers and x1 < RIGHT and x2 > LEFT and y1 < BOTTOM and y2 > TOP and max(0, min(1, (k - COMES) / (FULL - COMES))) or 0
    if alpha == 0 then return Show(false) end
    local wide = (5 + 6 * min(k, 2.6)) * pixel          -- pixels from wing to wing
    dark = alpha * DARK * max(0, min(1, (wide / pixel - CASTS) / (WHOLE - CASTS)))
    span, size = wide * perPixel, data.sizes[#data.sizes]
    for i = #data.sizes, 1, -1 do
        if data.sizes[i] * data.fills >= wide * 0.8 then size = data.sizes[i] end
    end
    Show(true)
end

function Birds:Draw(now, r, g, b)
    if not data or alpha == 0 then return end
    for n = 1, many do
        local one = all[n]
        local at = now * one.rounds + one.phase
        local x, y, up = Middle(at)
        Lay(one, one.x - (x * one.c - y * one.s) * one.wide, one.y + (x * one.s + y * one.c) * COS * one.wide, up * RISES + one.up, at, one.turn, r, g, b, now)
    end
    for i = 0, FLOCK.birds - 1 do
        local x, y, to = Flocking(now, i)
        -- (turned from the way its model flies just then to the way the flock does)
        local at = BEATS + (now * 0.9 + Hash(i + 40) * 3) % LONG / data.seconds
        local ax, ay = Middle(at)
        local bx, by = Middle(at + 0.02)
        Lay(all[many + 1 + i], x, y, FLOCK.up, at, pi - atan2(by - ay, bx - ax) - to, r, g, b, now)
    end
end
