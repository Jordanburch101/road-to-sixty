local _, ns = ...

-- The game's own gulls and crows where the game has them, each on the round
-- its own model flies; gulls of ours over Stormwind's harbour, and a loose
-- flock of them that goes round the city. The website's (packages/map's
-- birds.ts): change both. They are pictures here (Smooth Map Assets'
-- birds.py), one for each moment of the round in each heading, and larger
-- than life, or nobody would see them.
--
-- SmoothMapAssets.birds, from 1.0.2 on:
--   seconds, frames = how long the round is and its moments, turns = the
--   headings, from east round to the north; across = pictures in a row of a
--   sheet, cell = a picture's share of the sheet's side, fills = how much of
--   it a bird is wide at most, sizes = the pictures' pixels, a sheet each;
--   wide = yards from wing to wing; mid = { where a bird is at each moment,
--   x, y, up, ... } yards off its place, the model's own way
--   game = { kind (1 a gull, 2 a crow), x, y (picture units), turned
--   (radians), ... }, ours = the same and how wide the round is, how many
--   yards over it and how fast. The first are to be kept where too many
--   would show at once.

local Birds = {}
ns.Birds = Birds

local FOLDER = "Interface\\AddOns\\SmoothMapAssets\\Living\\birds\\"
local NAMES = { "gull_", "crow_" }
local YARD = 512 / (1600 / 3)   -- picture units a yard
local COS, SIN = math.cos(math.rad(35)), math.sin(math.rad(35))
local COMES, FULL = 0.22, 0.42  -- pixels a picture unit, from which on they show, and are all there
local MOST = 140                -- there at once, the flock not counted
local RISES = 1.8               -- how many times as far up and down its round takes one
local ROUND = 60                -- yards one gets from where it is placed, at the most
local PAST = 0.1                -- how far past the view they are looked for, in parts of it, so that a pan needn't look in every frame
local DARK = 0.24               -- their shadows, and how wide a bird is, in pixels, from which on they show, and are all there: a smaller one's can't be seen
local CASTS, WHOLE = 8.5, 10
local FLOCK = { birds = 13, x = 38650, y = 16690, wide = 330, high = 190, seconds = 95, up = 34 }       -- its round over Stormwind, and yards over the ground
local BEATS, LONG = 0.06, 1.2   -- the stretch of the gull's round in which it beats its wings: from where, and how many seconds

local floor, max, min, sin, cos, atan2, sqrt, pi = math.floor, math.max, math.min, math.sin, math.cos, math.atan2, math.sqrt, math.pi

local parent, data
local all = {}                  -- a pair of textures and what bird it is just now: { art, shadow, kind, x, y, ... }
local many, flock = 0, 0        -- how many of them are the game's and ours, and how many of the flock
local view = {}
local box                       -- where they were looked for, and at which scale: { left, top, right, bottom, per }
local span, alpha, dark, pixel = 0, 0, 0, 1
local size                      -- the sheets in use

local function Hash(i)
    local v = sin(i * 127.1 + 11.7) * 43758.5453
    return v - floor(v)
end

-- Where on its round one is, at so many rounds: yards off its place, the model's own way.
local function Middle(at)
    local f = (at - floor(at)) * data.frames
    local a = floor(f) % data.frames
    local b, t, mid = (a + 1) % data.frames, f - floor(f), data.mid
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

-- The n-th pair, shown.
local function Pair(n)
    local one = all[n]
    if not one then
        one = { shadow = Texture("BACKGROUND"), art = Texture("ARTWORK") }
        one.shadow:SetVertexColor(0, 0, 0)
        all[n] = one
    end
    if not one.on then
        one.on = true
        one.art:Show()
    end
    return one
end
local function Rest(from)
    for n = from, #all do
        local one = all[n]
        if one.on then
            one.on, one.dark = false, nil
            one.art:Hide()
            one.shadow:Hide()
        end
    end
end

-- Which of them are in the view, or just past it.
local function Look()
    local w, h = (view[3] - view[1]) * PAST, (view[4] - view[2]) * PAST
    box = { view[1] - w, view[2] - h, view[3] + w, view[4] + h }
    local n = 0
    for _, list in ipairs({ data.ours, data.game }) do
        local long = list == data.ours and 7 or 4
        for i = 1, #list, long do
            if n == MOST then break end
            local x, y = list[i + 1], list[i + 2]
            local wide = long == 7 and list[i + 4] or 1
            local room = ROUND * YARD * wide + span
            if x > box[1] - room and x < box[3] + room and y > box[2] - room and y < box[4] + room then
                n = n + 1
                local one = Pair(n)
                local pace = long == 7 and list[i + 6] or 1
                one.kind, one.x, one.y, one.turn = list[i], x, y, list[i + 3]
                one.wide, one.up, one.rounds, one.phase = wide * YARD, long == 7 and list[i + 5] or 0, pace / wide / data.seconds, Hash(x + y) * 13 / data.seconds
                one.c, one.s = cos(one.turn), sin(one.turn)
            end
        end
    end
    many = n
    local room = FLOCK.wide + 200
    flock = FLOCK.x + room > box[1] and FLOCK.x - room < box[3] and FLOCK.y + room > box[2] and FLOCK.y - room < box[4] and FLOCK.birds or 0
    for i = 1, flock do Pair(many + i).kind = 1 end
    Rest(many + flock + 1)
end

-- Lays one down: its middle there on the picture, yards up, at a moment of its round, turned (radians).
local function Lay(one, x, y, up, at, turn, r, g, b)
    local art, shadow = one.art, one.shadow
    local file = NAMES[one.kind] .. size
    if one.file ~= file then
        one.file = file
        art:SetTexture(FOLDER .. file, "CLAMP", "CLAMP", "TRILINEAR")
        shadow:SetTexture(FOLDER .. file, "CLAMP", "CLAMP", "TRILINEAR")
    end
    -- (a model turned by nothing looks to the west)
    local yaw = turn / (2 * pi) * data.turns + data.turns / 2
    local heading = floor(yaw + 0.5)
    local n = heading % data.turns * data.frames + floor((at - floor(at)) * data.frames) % data.frames
    local by = (yaw - heading) / data.turns * 2 * pi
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
    if not data then return end         -- (Smooth Map Assets before 1.0.2)
    parent = CreateFrame("Frame", nil, under)
    parent:SetAllPoints()
    parent:SetFrameLevel(under:GetFrameLevel() + 1)
    self.all, self.data = all, data     -- (for the test)
end

function Birds:Update(x1, y1, x2, y2, perPixel)
    if not data then return end
    -- (what a pixel was on the screen they were sized for: 1080 high)
    local _, high = GetPhysicalScreenSize()
    pixel = max(1, (high or 1080) / 1080)
    local k = 1 / (perPixel * pixel)
    alpha = ns.db.flyers and max(0, min(1, (k - COMES) / (FULL - COMES))) or 0
    if alpha == 0 then return end
    local wide = (5 + 6 * min(k, 2.6)) * pixel          -- pixels from wing to wing
    dark = alpha * DARK * max(0, min(1, (wide / pixel - CASTS) / (WHOLE - CASTS)))
    span, size = wide * perPixel, data.sizes[#data.sizes]
    for i = #data.sizes, 1, -1 do
        if data.sizes[i] * data.fills >= wide * 0.8 then size = data.sizes[i] end
    end
    view[1], view[2], view[3], view[4] = x1, y1, x2, y2
    if not box or x1 < box[1] or y1 < box[2] or x2 > box[3] or y2 > box[4] or (box[3] - box[1]) > (x2 - x1) * 1.5 then Look() end
end

function Birds:Draw(now, r, g, b)
    if not data then return end
    if alpha == 0 then
        if box then
            box, many, flock = nil, 0, 0
            Rest(1)
        end
        return
    end
    for n = 1, many do
        local one = all[n]
        local at = now * one.rounds + one.phase
        local x, y, up = Middle(at)
        Lay(one, one.x - (x * one.c - y * one.s) * one.wide, one.y + (x * one.s + y * one.c) * COS * one.wide, up * RISES + one.up, at, one.turn, r, g, b)
    end
    for i = 0, flock - 1 do
        local x, y, to = Flocking(now, i)
        -- (turned from the way its model flies just then to the way the flock does)
        local at = BEATS + (now * 0.9 + Hash(i + 40) * 3) % LONG / data.seconds
        local ax, ay = Middle(at)
        local bx, by = Middle(at + 0.02)
        Lay(all[many + 1 + i], x, y, FLOCK.up, at, pi - atan2(by - ay, bx - ax) - to, r, g, b)
    end
end
