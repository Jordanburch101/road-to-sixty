local _, ns = ...

-- The gryphons, wyverns, hippogryphs and bats on the game's own flight
-- paths, Onyxia round and round over her lair, Nefarian about Blackrock
-- Mountain, which hides him on its far side, and Un'Goro's devilsaws on
-- foot: the website's (packages/map's flyers.ts), at the same places at the
-- same time. When each really flies nobody can know: they keep a timetable
-- of ours by the server's clock, as the boats do. A place is worked out as
-- there; the creatures are pictures (Smooth Map Assets' flyers.py).
--
-- SmoothMapAssets.flyers:
--   sheets[coat] = { cell (a picture's share of a sheet's side), across,
--     each (pictures to a sheet), turns (headings, from east round to the
--     north), flap, glide (pictures in each heading, one kind after the
--     other), seconds = { of the one, of the other }, wide (yards from wing
--     to wing), span (yards a picture is wide), stride (yards one on foot
--     goes in a round of its steps) }
--   rotas[n] = all the flights of a continent in the order they are flown,
--     each { id, kind, seconds, text }; rounds = those that end where they
--     began { ..., coat, large, walks, veil = { name, at, left, top, wide,
--     high } }: what stands before it where it is further north than at
--     (yards on the ground plan), a mask on that box of the picture. The
--     text has a path's points evenly apart: x and y on the ground plan, the
--     height and the ground's, in half yards, each less the one before; sees
--     has how much of it can be seen, at more places, evenly apart too

local Flyers = {}
ns.Flyers = Flyers

local FOLDER = "Interface\\AddOns\\SmoothMapAssets\\Living\\flyers\\"
local YARD = 1600 / 3 / 512     -- yards a picture unit
local COS, SIN = math.cos(math.rad(35)), math.sin(math.rad(35))
local SPEED = 32                -- yards a second
local ALOFT = 10                -- how many are on the flight paths of each continent
local RESTS, HASTE, COMES = 8, 3, 0.7   -- seconds out of sight between two flights, to get up to speed, and to come and go
local MOUTH, FITS = 200, 2.1    -- yards from a gate over which one comes down to so many times its true size
local SHOW, NONE = 4.5, 7       -- picture units a screen pixel covers: all there from the first, none from the second
local HIDES = 14                -- yards in which one goes behind a roof or into a hill
local ROAMS = 3.2               -- how many times its own size what walks is, one size on the land however close the map
local PITS = { "ironhill", "underpit" }         -- the cities whose mountain is taken off as they open: one flying in them shows then
local UNSEEN = 0.004

local floor, max, min, abs, sin, cos, exp = math.floor, math.max, math.min, math.abs, math.sin, math.cos, math.exp

local function Smooth(a, b, v)
    local t = max(0, min(1, (v - a) / (b - a)))
    return t * t * (3 - 2 * t)
end

-- Paths -----------------------------------------------------------------------------

local DIGIT = {}
do
    local n = 0
    for c = 32, 126 do
        if c ~= 34 and c ~= 92 then
            DIGIT[c] = n
            n = n + 1
        end
    end
end

local function Digits(text, at, long)
    local v = 0
    for i = at, at + long - 1 do v = v * 93 + DIGIT[text:byte(i)] end
    return v - floor(93 ^ long / 2)
end

-- Where a path starts, without reading all of it.
function Flyers.Start(p)
    if p.n then return p.x[1], p.y[1] end
    return Digits(p[1], 1, 3) / 2, Digits(p[1], 4, 3) / 2
end

-- A path's points out of its text, the first time one is on it.
local function Read(p)
    if p.n then return p end
    local text, at, row, n = p[1], 1, { 0, 0, 0, 0 }, 0
    p.x, p.y, p.up, p.ground, p.clear = {}, {}, {}, {}, {}
    local m = #p.sees
    for i = 1, m do p.clear[i] = DIGIT[p.sees:byte(i)] / 90 end
    local lists = { p.x, p.y, p.up, p.ground }
    while at <= #text do
        n = n + 1
        local long = n == 1 and 3 or 2
        for k = 1, 4 do
            row[k], at = row[k] + Digits(text, at, long), at + long
            lists[k][n] = row[k] / 2
        end
    end
    p.n, p.m = n, m
    p.coat = p.coat or p.kind
    p.long = p.seconds * SPEED
    if p.round then
        p.long = 0
        for i = 2, n do p.long = p.long + math.sqrt((p.x[i] - p.x[i - 1]) ^ 2 + (p.y[i] - p.y[i - 1]) ^ 2 + (p.up[i] - p.up[i - 1]) ^ 2) end
    end
    -- Where it comes out into the open and goes in at its end: Stormwind's arches, Ironforge's gate.
    p.mouths = {}
    if not p.round then
        for _, way in ipairs({ { 1, 1 }, { m, -1 } }) do
            local i = way[1]
            while p.clear[i] == 0 do i = i + way[2] end
            if i ~= way[1] and p.clear[i] then p.mouths[#p.mouths + 1] = (i - 1 - way[2] / 2) / (m - 1) * p.long end
        end
    end
    p.left, p.top, p.right, p.bottom = math.huge, math.huge, -math.huge, -math.huge
    for i = 1, n do
        local x, y = p.x[i] / YARD, (p.y[i] * COS - p.up[i] * SIN) / YARD
        p.left, p.top, p.right, p.bottom = min(p.left, x), min(p.top, y), max(p.right, x), max(p.bottom, y)
    end
    p[1], p.sees = nil, nil
    return p
end
Flyers.Read = Read

local function Curve(list, i, t, n, round)
    local before, after = i - 1, i + 2
    if round then
        before, after = (i - 2) % (n - 1) + 1, (i + 1) % (n - 1) + 1
    elseif i == 1 then
        before = 1
    end
    local a, b, c, d = list[before], list[i], list[i + 1], list[not round and after > n and n or after]
    return 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
end

-- How much of one can be seen that far along.
local function Seen(p, far)
    if p.round then far = far % p.long end
    local at = max(0, min(1, far / p.long)) * (p.m - 1)
    local i = min(floor(at), p.m - 2)
    return p.clear[i + 1] + (p.clear[i + 2] - p.clear[i + 1]) * (at - i)
end

-- A path's place that far along, on a curve through its points: x and y on the ground plan, its height; and with all the
-- ground's height too.
local function Spot(p, far, all)
    if p.round then far = far % p.long end
    local at = max(0, min(1, far / p.long)) * (p.n - 1)
    local i = min(floor(at), p.n - 2)
    local t = at - i
    i = i + 1
    local x, y, up = Curve(p.x, i, t, p.n, p.round), Curve(p.y, i, t, p.n, p.round), Curve(p.up, i, t, p.n, p.round)
    if not all then return x, y, up end
    return x, y, up, p.ground[i] + (p.ground[i + 1] - p.ground[i]) * t
end

-- How far along a flight one is, so many seconds after it left, and how much of it is there.
local function Flown(p, seconds)
    if p.round then return seconds % p.seconds / p.seconds * p.long, 1 end
    local left = p.seconds + HASTE - seconds
    local far = seconds < HASTE and seconds * seconds / (2 * HASTE) * SPEED
        or left < HASTE and p.long - left * left / (2 * HASTE) * SPEED or (seconds - HASTE / 2) * SPEED
    return far, max(0, min(1, seconds / COMES, left / COMES))
end

-- How much of one can be seen there: behind a roof or into a hill it goes little by little, but in at a gate at once, or it
-- would be seen on the wall over it.
local function Clear(p, far)
    for _, mouth in ipairs(p.mouths) do
        if abs(far - mouth) < HIDES * 2 then return Smooth(-3, 5, mouth < p.long / 2 and far - mouth or mouth - far) end
    end
    return (Seen(p, far - HIDES) + Seen(p, far) + Seen(p, far + HIDES)) / 3
end

-- Which way it faces, in radians from east round to the north, and how steeply it climbs.
local function Poise(p, far)
    local near = p.round and far or min(max(far, 22), p.long - 22)
    local x1, y1, u1 = Spot(p, near - 22)
    local x2, y2, u2 = Spot(p, near + 22)
    local e, n = x2 - x1, y1 - y2
    return math.atan2(n, e), (u2 - u1) / max(math.sqrt(e * e + n * n), 1)
end

-- The screen pixels its wings are wide: more than their true size, which close by would be a few dozen and from any further
-- off a speck. Through a gate it goes near that, though, or it would cover the wall round it.
local function Wide(per, wide, p, far)
    if p.walks then return wide * ROAMS / YARD / per end
    local own = wide / YARD / per
    local large = max(own, (wide > 20 and 105 or 58) * per ^ -0.4)
    local near = MOUTH
    for _, mouth in ipairs(p.mouths) do near = min(near, abs(far - mouth)) end
    return large * min(1, own * FITS / large) ^ (1 - Smooth(0, 1, near / MOUTH))
end

-- Pictures --------------------------------------------------------------------------

local parent, view
local all = {}                  -- one for each that can be there: { p, art, shadow, ... }

local function Texture(layer)
    local tex = parent:CreateTexture(nil, layer)
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    tex:Hide()
    return tex
end

-- A picture of a sheet, turned by what its heading is off, as the leaning ground is turned (Fleet.lua's Turn).
local function Take(tex, coat, sheet, n, by)
    local file = FOLDER .. coat .. "_" .. floor(n / sheet.each)
    if tex.file ~= file then
        tex.file = file
        tex:SetTexture(file, "CLAMP", "CLAMP", "TRILINEAR")
    end
    n = n % sheet.each
    local cell = sheet.cell
    local u, v = (n % sheet.across + 0.5) * cell, (floor(n / sheet.across) + 0.5) * cell
    local c, s = cos(by) / 2 * cell, sin(by) / 2 * cell
    local a, b = s / COS, s * COS
    tex:SetTexCoord(u - c + a, v - b - c, u - c - a, v - b + c, u + c + a, v + b - c, u + c - a, v + b + c)
end

Flyers.Take = Take

-- Which picture shows a creature that way round, and what its heading is off.
local function Heading(sheet, yaw, frame)
    local turn = yaw / (2 * math.pi) * sheet.turns
    local heading = floor(turn + 0.5)
    return heading % sheet.turns * (sheet.flap + sheet.glide) + frame, (turn - heading) / sheet.turns * 2 * math.pi
end
Flyers.Heading = Heading

-- The picture of its wings: it beats them to climb, and by turns on the level; going down it glides. own sets it apart from
-- the others, eager is less than 1 for one that has just left.
local function Beat(one, sheet, time, own, climb, eager)
    local beat, calm = time + own * 0.37, sin(time * 0.45 + own * 1.7) * 0.5 + 0.5
    local glides = Smooth(0.35, 0.65, calm * 0.75 - climb * 2.2) * eager
    local frame = floor(beat / sheet.seconds[1] % 1 * sheet.flap)
    -- (it stops with its wings out, not in the middle of a beat)
    if one.gliding ~= (glides > 0.5) and (frame == 0 or one.gliding == nil) then one.gliding = glides > 0.5 end
    if one.gliding then frame = sheet.flap + floor(beat / sheet.seconds[2] % 1 * sheet.glide) end
    return frame
end
Flyers.Beat = Beat

function Flyers:Create(under)
    local data = SmoothMapAssets.flyers
    if not data then return end
    parent = CreateFrame("Frame", nil, under)
    parent:SetAllPoints()
    parent:SetFrameLevel(under:GetFrameLevel() + 1)
    self.data = data
    for _, flights in ipairs(data.rotas) do
        if not flights.whole then
            flights.whole, flights.starts = 0, {}
            for i, p in ipairs(flights) do
                flights.starts[i] = flights.whole
                flights.whole = flights.whole + p.seconds + HASTE + RESTS
            end
        end
        for nth = 0, ALOFT - 1 do all[#all + 1] = { flights = flights, nth = nth } end
    end
    for _, p in ipairs(data.rounds) do
        p.round = true
        all[#all + 1] = { p = p, nth = 0 }
    end
    for _, one in ipairs(all) do one.shadow, one.art = Texture("BACKGROUND"), Texture("ARTWORK") end
    self.all = all              -- (for the test)
end

function Flyers:Update(x1, y1, x2, y2, perPixel)
    view = view or {}
    view[1], view[2], view[3], view[4], view.per = x1, y1, x2, y2, perPixel
    self.shown = self.data and ns.db.flyers and max(0, min(1, (NONE - perPixel) / (NONE - SHOW))) or 0
    for _, one in ipairs(all) do one.sleeps = 0 end
end

local function Show(one, on)
    if one.on == on then return end
    one.on = on
    one.art:SetShown(on)
    one.shadow:SetShown(on)
    --@debug@
    if not on then ns.Models:Hide(one) end
    if not on and one.under then
        one.under[1]:Hide()
        one.under[2]:Hide()
    end
    --@end-debug@
end

-- Which path one is on just now, how far along it, and how much of it is there.
local function Where(one, seconds)
    if one.p and one.p.round then return Read(one.p), Flown(one.p, seconds) end
    local flights = one.flights
    local at = (seconds + one.nth * flights.whole / ALOFT) % flights.whole
    local low, high = 1, #flights
    while low < high do
        local middle = math.ceil((low + high) / 2)
        if flights.starts[middle] <= at then low = middle else high = middle - 1 end
    end
    return Read(flights[low]), Flown(flights[low], at - flights.starts[low])
end
Flyers.Where = Where

-- Behind something or before it: with that thing's mask, or without. (Nothing hides it once what stands there is open.)
local function Veil(one, veil, south)
    local behind = south < veil.at and ns.Places:Share(veil.name) < 0.5
    if one.behind == behind then return end
    one.behind = behind
    if not one.veil then
        local mask = ns.Soft(parent:CreateMaskTexture())
        -- (past its box nothing is hidden: it is clear all along its edge)
        mask:SetTexture(FOLDER .. "veil_" .. veil.name, "CLAMP", "CLAMP", "TRILINEAR")
        mask:SetPoint("TOPLEFT", parent, "TOPLEFT", veil[1], -veil[2])
        mask:SetSize(veil[3], veil[4])
        one.veil = mask
    end
    for _, tex in ipairs({ one.art, one.shadow }) do
        if behind then tex:AddMaskTexture(one.veil) else tex:RemoveMaskTexture(one.veil) end
    end
end

--@debug@
-- The shadow of one of the game's models (Models.lua), up above the ground: ours, black. Its pictures are few and the model moves
-- without a step, so each passes into the next, as the water's do: one texture has the even ones and the other the odd, and each
-- gets its next while nothing of it shows.
local function Under(one, coat, sheet, yaw, step, size, x, y, up, dark)
    one.under = one.under or { Texture("BACKGROUND"), Texture("BACKGROUND") }
    local at = step * sheet.flap
    local n, part = floor(at), at % 1
    for k = 0, 1 do
        local tex = one.under[k + 1]
        local this = n % 2 == k
        Take(tex, coat, sheet, Heading(sheet, yaw, (this and n or n + 1) % sheet.flap))
        tex:SetPoint("CENTER", parent, "TOPLEFT", x + 0.442 * up, -(y + up * (SIN + 0.442 * COS)))
        tex:SetSize(size * 0.92, size * 0.8)
        tex:SetVertexColor(0, 0, 0)
        -- (where the two lie on each other they are as dark as one alone, all the way: by their halves it would pulse)
        tex:SetAlpha(this and 1 - (1 - dark) / (1 - dark * part) or dark * part)
        tex:Show()
    end
end
--@end-debug@

local function Draw(one, now, time, r, g, b)
    local p, far, there = Where(one, time)
    local per, sheet = view.per, Flyers.data.sheets[p.coat]
    local room = 200 * per
    if there <= 0 or p.left > view[3] + room or p.right < view[1] - room or p.top > view[4] + room or p.bottom < view[2] - room then
        -- (its whole path is out of sight, so it needs no looking for a while)
        one.sleeps = now + 1
        return Show(one, false)
    end
    local x, south, up, ground = Spot(p, far, true)
    local y = (south * COS - up * SIN) / YARD
    x = x / YARD
    if x < view[1] - room or x > view[3] + room or y < view[2] - room or y > view[4] + room then
        one.sleeps = now + 0.25
        return Show(one, false)
    end
    local free = Clear(p, far)
    if free < 1 then
        for _, name in ipairs(PITS) do
            local pit = ns.Places:Find(name)
            if pit and x > pit.x and x < pit.x + pit.w and y > pit.y and y < pit.y + pit.h then free = max(free, ns.Places:Share(name)) end
        end
    end
    there = there * Flyers.shown * free
    if p.veil then Veil(one, p.veil, south) end
    -- (one that is hidden just now stays loaded)
    if there < 0.01 then there = UNSEEN end
    Show(one, true)
    local own = p.id + one.nth * 7.3
    local yaw, climb = Poise(p, far)
    local wide = Wide(per, sheet.wide, p, far) * (p.large or 1) * per               -- picture units from wing to wing
    local frame
    if sheet.stride then
        -- (by the ground it covers, however large it is drawn, or its feet would slide)
        one.steps = ((one.steps or 0) + min(max(now - (one.when or now), 0), 1) * p.long / p.seconds * sheet.wide / (sheet.stride * wide * YARD)) % 1
        one.when = now
        frame = floor(one.steps * sheet.flap)
    else
        frame = Beat(one, sheet, time, own, climb, p.round and 1 or min(1, far / 120))
    end
    local n, by = Heading(sheet, yaw, frame)
    local size = sheet.span * wide / sheet.wide
    local art, shadow, high = one.art, one.shadow, max(0, up - ground)
    Take(art, p.coat, sheet, n, by)
    Take(shadow, p.coat, sheet, n, by)
    if one.size ~= size then
        one.size = size
        art:SetSize(size, size)
        shadow:SetSize(size * 0.92, size * 0.8)
    end
    art:SetPoint("CENTER", parent, "TOPLEFT", x, -y)
    -- (its shadow lies where it falls on the land, away from the sun in the north-west; the higher, the fainter)
    shadow:SetPoint("CENTER", parent, "TOPLEFT", x + 0.442 * high / YARD, -(y + (high * SIN + 0.442 * high * COS) / YARD))
    if one.r ~= r or one.g ~= g or one.b ~= b then
        one.r, one.g, one.b = r, g, b
        art:SetVertexColor(r, g, b)
        shadow:SetVertexColor(0, 0, 0)
    end
    art:SetAlpha(there)
    local dim = exp(-high / (150 + sheet.wide * 2.5))
    shadow:SetAlpha(there * 0.34 * dim)
    --@debug@
    local step = sheet.stride and one.steps or (time + own * 0.37) / sheet.seconds[1] % 1
    if ns.Models:Place(one, p.coat, x, y, wide, yaw, climb, there, r, g, b, step) then
        art:SetAlpha(UNSEEN)
        shadow:SetAlpha(UNSEEN)
        Under(one, p.coat, sheet, yaw, step, size, x, y, high / YARD + (sheet.stride and wide * 0.07 or 0),
            min(1, there * (sheet.stride and 0.45 or 0.34) * dim * ns.Models.dark))
    elseif one.under then
        one.under[1]:Hide()
        one.under[2]:Hide()
    end
    --@end-debug@
end

--@debug@
-- The one that flies a round, and where it is just now (Models.lua).
function Flyers:Of(p)
    for _, one in ipairs(all) do if one.p == p then return one end end
end
function Flyers:At(one)
    if not self.ahead then return end
    local p, far = Where(one, GetTime() + self.ahead)
    local x, south, up = Spot(p, far)
    return x / YARD, (south * COS - up * SIN) / YARD
end
--@end-debug@

function Flyers:Draw(now, r, g, b)
    if not view or not self.data then return end
    if self.shown == 0 then
        if self.seen then
            self.seen = nil
            for _, one in ipairs(all) do Show(one, false) end
        end
        return
    end
    self.seen = true
    self.ahead = self.ahead or GetServerTime() % 1000000 - now
    for _, one in ipairs(all) do
        if now >= (one.sleeps or 0) then Draw(one, now, now + self.ahead, r, g, b) end
    end
end
