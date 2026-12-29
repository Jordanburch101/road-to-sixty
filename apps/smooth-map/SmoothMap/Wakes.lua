local _, ns = ...

-- The water a boat stirs up: foam off its bow to both sides and a pale track
-- from its stern. It lies along the way the boat has come, so it bends where
-- that did, and the foam stays where it was made while the boat goes on.
--
-- Fleet/wake.blp (scripts/wake.mjs and wake.py) has the website's, unrolled:
-- FRAMES pictures of a boat going to the right, each STEP yards further on
-- than the one before, in water that lies still. The two either side of where
-- the boat is lie on its course, each where the boat was then, or will be;
-- one fades into the other as it goes. So nothing drawn ever moves: every
-- STEP yards one of the two is laid anew, further on.
--
-- A picture is cut across into pieces, and those along into three: the two
-- waves off the bow and the track. Each piece is drawn to the course's bend
-- by its corners (SetVertexOffset), and fades with SetGradient: at the far
-- end, and where the boat turned so sharply that the water on the inside is
-- squeezed together.

local Wakes = {}
ns.Wakes = Wakes

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

local FILE = "Interface\\AddOns\\SmoothMap\\Fleet\\wake"
local YARD = 1600 / 3 / 512     -- yards a picture unit
local LEAN = math.cos(math.rad(35))
local FRAMES, ACROSS, DOWN, STEP = 32, 4, 8, 6
local LONG, WIDE, BOW = 400, 160, 42    -- yards: a picture's length, its width, and how far the bow is before the boat's middle
local CUTS = { 0, 42, 60, 76, 92, 108, 124, 140, 158, 176, 196, 218, 242, 270, 300, 332, 366, 400 }      -- yards behind the bow
local EVERY, SWING = 12, 4      -- its course is looked up every so many yards, and evened out over so many of those to each side, twice
local TURNED = { math.rad(95), math.rad(165) }      -- turned round by so much since, a boat has left that wake behind: it fades out
local SQUEEZED = { 0.4, 0.8 }          -- and so does what lies closer together than it did, by these parts of what it was
-- Each cut's edges from its middle to the left, in yards: outside the wave off the bow, between that and the track, and the same
-- to the right.
local EDGES = { {}, {}, {}, {} }
for i, b in ipairs(CUTS) do
    local out, split = min(WIDE / 2, 22 + 0.33 * b), 3 + 0.15 * b
    EDGES[1][i], EDGES[2][i], EDGES[3][i], EDGES[4][i] = out, split, -split, -out
end
Wakes.REACH = LONG - BOW
Wakes.spare = 0                 -- whether one may be made, or laid in another size, in this frame: not all boats' at once (Fleet:Draw)

local parent, Along
local older, newer              -- the colours of a piece's two ends
local px, py, lx, ly = {}, {}, {}, {}   -- of each cut: its place on the picture, and a yard to the left from there
local seen = { {}, {}, {} }     -- how much of each of the three shows there
local wx, wy, vx, vy = {}, {}, {}, {}   -- the way come, every EVERY yards back from the boat's middle, from 0

function Wakes:Create(frame, along)
    parent, Along = frame, along
    older, newer = CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0)
end

local function Smooth(from, to, v)
    v = max(0, min(1, (v - from) / (to - from)))
    return v * v * (3 - 2 * v)
end

local function Layer()
    local layer = CreateFrame("Frame", nil, parent)
    layer:SetAllPoints()
    layer:SetFrameLevel(parent:GetFrameLevel())
    layer:SetAlpha(0)
    for i = 1, (#CUTS - 1) * 3 do
        local tex = layer:CreateTexture(nil, "BACKGROUND")
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
        tex:SetTexture(FILE, "CLAMP", "CLAMP", "TRILINEAR")
        tex:SetBlendMode("ADD")
        layer[i] = tex
    end
    return layer
end

-- The way come, evened out: a course has corners, and water spreads. What lies past its beginning is it turned about there, which
-- keeps that where the boat is.
local LAST = math.ceil((LONG - BOW) / EVERY)
local function Even()
    for _ = 1, 2 do
        for i = 0, LAST do
            local x, y, n = 0, 0, 0
            for j = max(i - SWING, i - LAST), min(i + SWING, LAST) do
                if j < 0 then x, y = x + 2 * wx[0] - wx[-j], y + 2 * wy[0] - wy[-j] else x, y = x + wx[j], y + wy[j] end
                n = n + 1
            end
            vx[i], vy[i] = x / n, y / n
        end
        vx[0], vy[0] = wx[0], wy[0]
        wx, wy, vx, vy = vx, vy, wx, wy
    end
end

-- The picture that is step STEPs along the course, laid there. times: how many times its true size the boat is drawn. come: how far
-- it has come from its last stop: there is no wake from before that.
local function Lay(layer, route, step, times, come, r, g, b)
    layer.step, layer.times = step, times
    local reach = min(LONG, 20 + come / times)
    local n, unit = #CUTS, times / YARD
    for i = 0, LAST do wx[i], wy[i] = Along(route, (step * STEP - min(i * EVERY, come / times)) * times) end
    local _, _, turn = Along(route, step * STEP * times)
    Even()
    local way = turn / 32 * 2 * math.pi
    local ex, ey = math.cos(way), -math.sin(way)
    for i = 1, n do
        -- (by the boat itself it is straight, as that is)
        local behind = CUTS[i] - BOW
        local x, y = wx[0] - ex * behind * unit, wy[0] - ey * LEAN * behind * unit
        local bends = Smooth(8, 85, behind)
        if bends > 0 then
            local at = min(behind / EVERY, LAST - 0.001)
            local k = floor(at)
            local ax, ay = wx[k] + (wx[k + 1] - wx[k]) * (at - k), wy[k] + (wy[k + 1] - wy[k]) * (at - k)
            x, y = x + (ax - x) * bends, y + (ay - y) * bends
        end
        px[i], py[i] = x, y
    end
    local turned, last = 0, 0
    for i = 1, n do
        local a, z = max(1, i - 1), min(n, i + 1)
        local dx, dy = px[a] - px[z], (py[a] - py[z]) / LEAN
        local far = sqrt(dx * dx + dy * dy)
        if i <= 2 or far < 0.01 then dx, dy, far = ex, ey, 1 end
        dx, dy = dx / far, dy / far
        lx[i], ly[i] = dy * unit, -dx * unit * LEAN
        local off = math.atan2(dy * ex - dx * ey, dx * ex + dy * ey)        -- (from the way it goes now)
        turned = turned + (off - last + math.pi) % (2 * math.pi) - math.pi
        last = off
        local all = (1 - Smooth(reach * 0.35, reach, CUTS[i])) * (1 - Smooth(TURNED[1], TURNED[2], math.abs(turned)))
        for part = 1, 3 do
            local shows = all
            if i > 1 then
                -- (how far apart the two cuts are at the middle of the part, along the way it went)
                local c, o = (EDGES[part][i] + EDGES[part + 1][i]) / 2, i - 1
                local gx, gy = px[o] + lx[o] * c - px[i] - lx[i] * c, (py[o] + ly[o] * c - py[i] - ly[i] * c) / LEAN
                local lies = Smooth(SQUEEZED[1], SQUEEZED[2], (gx * dx + gy * dy) / unit / (CUTS[i] - CUTS[o]))
                shows = min(seen[part][o], all * lies)
                if lies == 0 then seen[part][o] = 0 end         -- (nothing at all of a piece that lies folded)
            end
            seen[part][i] = shows
        end
    end
    -- (it never ends at once: over five cuts at least)
    for part = 1, 3 do
        local shows = seen[part]
        for i = n - 1, 2, -1 do shows[i] = min(shows[i], shows[i + 1] + 0.2) end
    end
    local frame = step % FRAMES
    local left, top = frame % ACROSS / ACROSS, floor(frame / ACROSS) / DOWN
    for piece = 0, (n - 1) * 3 - 1 do
        local tex, i, part = layer[piece + 1], floor(piece / 3) + 1, piece % 3 + 1
        local o = i + 1
        local new, old, upper, lower = seen[part][i], seen[part][o], EDGES[part], EDGES[part + 1]
        local shows = new > 0.004
        if tex.shows ~= shows then
            tex.shows = shows
            tex:SetShown(shows)
        end
        if shows then
            -- (its corners, from the upper left as the picture has them: the older end is at its left)
            local a, e, c, d = upper[o], lower[o], upper[i], lower[i]
            local x1, y1, x2, y2 = px[o] + lx[o] * a, py[o] + ly[o] * a, px[o] + lx[o] * e, py[o] + ly[o] * e
            local x3, y3, x4, y4 = px[i] + lx[i] * c, py[i] + ly[i] * c, px[i] + lx[i] * d, py[i] + ly[i] * d
            local xa, xb, ya, yb = min(x1, x2, x3, x4), max(x1, x2, x3, x4), min(y1, y2, y3, y4), max(y1, y2, y3, y4)
            tex:SetPoint("TOPLEFT", parent, "TOPLEFT", xa, -ya)
            tex:SetSize(xb - xa, yb - ya)
            tex:SetVertexOffset(1, x1 - xa, ya - y1)
            tex:SetVertexOffset(2, x2 - xa, yb - y2)
            tex:SetVertexOffset(3, x3 - xb, ya - y3)
            tex:SetVertexOffset(4, x4 - xb, yb - y4)
            local u1, u2 = left + (1 - CUTS[o] / LONG) / ACROSS, left + (1 - CUTS[i] / LONG) / ACROSS
            tex:SetTexCoord(u1, top + (0.5 - a / WIDE) / DOWN, u1, top + (0.5 - e / WIDE) / DOWN, u2, top + (0.5 - c / WIDE) / DOWN, u2, top + (0.5 - d / WIDE) / DOWN)
            older:SetRGBA(r, g, b, old)
            newer:SetRGBA(r, g, b, new)
            tex:SetGradient("HORIZONTAL", older, newer)
        end
    end
end

-- Each frame: the boat is far yards along its course and has come so many from its last stop. strong: how much of it shows, 0 to 1.
function Wakes:Show(ship, route, far, come, times, strong, r, g, b)
    local wake = ship.wake
    if strong < 0.01 then
        if wake and wake.on then
            wake.on = false
            wake[0]:Hide()
            wake[1]:Hide()
            -- (the next to show is another one, though the boat may not have moved since: it is off from its pier)
            wake[0].step, wake[1].step = nil, nil
        end
        return
    end
    if not wake then
        if self.spare < 1 then return end
        self.spare = 0
        wake = { [0] = Layer(), [1] = Layer(), on = true }
        ship.wake = wake
    end
    if not wake.on then
        wake.on = true
        wake[0]:Show()
        wake[1]:Show()
    end
    -- (from far off its size changes with every frame of a zoom: it isn't laid anew for each)
    local off = wake.times and math.abs(wake.times / times - 1)
    if not off or off > 0.4 or self.spare > 0 and (off > 0.12 or off > 0 and times < 1.001) then wake.times, self.spare = times, 0 end
    times = wake.times
    local at = far / times / STEP
    local step = floor(at)
    for i = 0, 1 do
        local layer = wake[(step + i) % 2]
        if layer.step ~= step + i or layer.times ~= times then Lay(layer, route, step + i, times, come, r, g, b) end
        layer:SetAlpha(strong * (i == 0 and 1 - (at - step) or at - step))
    end
end
