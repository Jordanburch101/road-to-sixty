local _, ns = ...

-- The character and their group while they fly from one flight master to
-- another: on the gryphon, wyvern, hippogryph or bat they ride, in place of
-- the arrow or the dot. It lies over the pins at one size on the screen, as
-- the arrow does, with light under it (gold, or a companion's class colour)
-- to tell it from the ones that only fly by. It is the game's own model
-- (Models.lua) with them on it, or one of Flyers.lua's pictures where that
-- can't be shown.
--
-- One rides the creature of the flight master one left, all the way, also
-- past others. Which that is, the assets' flight paths tell: each has a
-- kind, and starts at a flight master. The place left from is noted as the
-- flight is taken, for the map may only be opened in the air. Where it isn't
-- known (a companion's, a flight a quest gives) it is the kind of the path
-- they are on, by where they are and which way they go.
--
-- SmoothMapDB.taxi = { who (the character's GUID), c, x, y (where they last
--   took a flight, as world position), at (server time) }

local Riders = {}
ns.Riders = Riders

local YARDS = 1600 / 3          -- a game tile
local YARD = YARDS / 512        -- yards a picture unit
local COS, SIN = math.cos(math.rad(35)), math.sin(math.rad(35))
local GLOW = "Interface\\AddOns\\SmoothMapAssets\\Living\\whirl\\flash"
local OWN, OTHERS = 118, 84     -- from wing to wing, on the screen
local LIGHT, FAINT = 1.7, 0.4  -- how far the light under one reaches, in wings, and how strong it is
local NEAR = 60                 -- yards from a flight master one has only just left it
local LONGEST = 20 * 60         -- seconds a flight takes at most
local FASTEST, JUMP = 60, 400   -- yards a second one flies at most; further than that at once is another place
local SIDES = { Horde = { wyvern = true, bat = true }, Alliance = { gryphon = true, hippogryph = true } }

local max, min, exp, sqrt = math.max, math.min, math.exp, math.sqrt

local parent, ToCanvas, stage
local all = {}                  -- [unit] = its creature, once it has flown

-- Where a unit is in the world: the continent, x and y; or nil.
function Riders.At(unit)
    local mapID = C_Map.GetBestMapForUnit(unit)
    local spot = mapID and C_Map.GetPlayerMapPosition(mapID, unit)
    if not spot then return end
    local c, at = C_Map.GetWorldPosFromMapPos(mapID, spot)
    if c and at then return c, at.x, at.y end
end

-- A world position on the ground plan, in yards, as the flight paths are: x to the east, y to the south.
local function Plan(c, x, y)
    local px, py = ns.Relief:ToPicture(c, x, y, 0)
    if px then return px * YARD, py * YARD / COS end
end

-- Which creature -------------------------------------------------------------------

local function Each(visit)
    for _, flights in ipairs(ns.Flyers.data.rotas) do
        for _, p in ipairs(flights) do visit(p) end
    end
end

-- The creature of the flight master of one's own side next to a place, and how many yards off that is.
local function Leaving(x, y, side)
    local kind, best = nil, math.huge
    Each(function(p)
        if side and not side[p.kind] then return end
        local px, py = ns.Flyers.Start(p)
        local far = (px - x) ^ 2 + (py - y) ^ 2
        if far < best then kind, best = p.kind, far end
    end)
    return kind, sqrt(best)
end

-- The kind of the path one is on that goes the way they do: there and back often lie side by side, with another creature each.
local function Passing(x, y, ex, ey, side)
    local kind, best = nil, 200 ^ 2
    Each(function(p)
        if side and not side[p.kind] or x / YARD < p.left - 200 or x / YARD > p.right + 200 then return end
        local px, py = p.x, p.y
        for i = 1, p.n - 1 do
            local dx, dy = px[i + 1] - px[i], py[i + 1] - py[i]
            local long = max(dx * dx + dy * dy, 0.01)
            local t = max(0, min(1, ((x - px[i]) * dx + (y - py[i]) * dy) / long))
            local far = (x - px[i] - t * dx) ^ 2 + (y - py[i] - t * dy) ^ 2
            if far < best and dx * ex + dy * ey > 0.7 * sqrt(long) then kind, best = p.kind, far end
        end
    end)
    return kind
end

-- All the paths read out of their texts, a few each frame: only for the one above.
local reads, queue
local function ReadOn()
    if not queue then
        queue = {}
        Each(function(p) queue[#queue + 1] = p end)
    end
    local began = debugprofilestop()
    while #queue > 0 and debugprofilestop() - began < 1.5 do ns.Flyers.Read(table.remove(queue)) end
    reads = #queue > 0
end

local function Choose(r)
    if r.sure then return end
    local side = SIDES[UnitFactionGroup(r.unit) or ""]
    if not r.kind then
        local from, far = r.unit == "player" and ns.db.taxi, nil
        if from and from.who == UnitGUID("player") and GetServerTime() - from.at < LONGEST then
            local x, y = Plan(from.c, from.x, from.y)
            if x then
                r.kind, far = Leaving(x, y, side)
                r.sure = far < NEAR
                if r.sure then return end
            end
        end
        r.kind, far = Leaving(r.x, r.y, side)
        r.sure = far < NEAR
    end
    if not r.sure and r.vx and r.speed > 5 then
        if reads ~= false then reads = true return end
        r.kind, r.sure = Passing(r.tx, r.ty, r.vx / r.speed, r.vy / r.speed, side) or r.kind, true
    end
end

-- (noted where they stand: told to go, the client starts a moment later, and asks no addon)
if TakeTaxiNode then
    hooksecurefunc("TakeTaxiNode", function()
        local c, x, y = Riders.At("player")
        ns.db.taxi = c and { who = UnitGUID("player"), c = c, x = x, y = y, at = GetServerTime() } or nil
    end)
end

-- Where they are ---------------------------------------------------------------------

local function Texture(layer, level)
    local tex = parent:CreateTexture(nil, layer, nil, level)
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    tex:Hide()
    return tex
end

local function Show(r, on)
    r.on = on
    r.glow:SetShown(on)
    if on then return end
    r.art:Hide()
    r.shadow:Hide()
    r.pictured = false
    stage:Hide(r)
end

function Riders:Create(top, toCanvas)
    parent, ToCanvas = top, toCanvas
    stage = ns.Models.Stage(top, top:GetFrameLevel() + 1)
    self.all = all              -- (for the test)
end

-- Tells where a unit is now. True when it flies, and so is drawn here; mark is a frame to be kept over it.
function Riders:Look(unit, mark, c, wx, wy)
    local r = all[unit]
    local x, y
    if c and ns.Flyers.data and UnitOnTaxi(unit) then x, y = Plan(c, wx, wy) end
    if not x then
        if r and r.on then Show(r, false) end
        return false
    end
    if not r then
        r = { unit = unit, shadow = Texture("BACKGROUND"), glow = Texture("BORDER"), art = Texture("ARTWORK", unit == "player" and 1 or 0) }
        r.glow:SetTexture(GLOW, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        r.glow:SetBlendMode("ADD")
        r.glow:SetAlpha(FAINT)
        r.shadow:SetVertexColor(0, 0, 0)
        all[unit] = r
    end
    r.mark = mark
    local now = GetTime()
    if not r.on or (x - r.px) ^ 2 + (y - r.py) ^ 2 > JUMP ^ 2 then
        if not r.on then r.kind, r.sure = nil, nil end
        r.x, r.y, r.tx, r.ty, r.px, r.py, r.when, r.gap = x, y, x, y, x, y, now, 0
        r.vx, r.vy, r.yaw, r.speed, r.up, r.climb = nil, nil, nil, 0, nil, 0
        local color = unit ~= "player" and RAID_CLASS_COLORS[select(2, UnitClass(unit)) or ""]
        if color then r.glow:SetVertexColor(color.r, color.g, color.b) else r.glow:SetVertexColor(1, 0.78, 0.3) end
        Show(r, true)
    elseif x ~= r.px or y ~= r.py then
        -- (a companion far off is only heard of every few seconds)
        r.gap = max(now - r.when, 0.01)
        local vx, vy = (x - r.px) / r.gap, (y - r.py) / r.gap
        local slow = min(1, FASTEST / max(sqrt(vx * vx + vy * vy), 1))
        local k = r.vx and 1 - exp(-r.gap / 0.4) or 1
        r.vx, r.vy = (r.vx or 0) + (vx * slow - (r.vx or 0)) * k, (r.vy or 0) + (vy * slow - (r.vy or 0)) * k
        r.speed = sqrt(r.vx * r.vx + r.vy * r.vy)
        r.tx, r.ty, r.px, r.py, r.when = x, y, x, y, now
    end
    -- (off every known path, a little over the land)
    r.ground = ns.Relief:Height(c, wx, wy)
    r.high = max(ns.Relief:FlightHeight(c, wx, wy) or r.ground + 40, r.ground)
    r.up = r.up or r.high
    Choose(r)
    return true
end

-- The group is another: what was known of its members' flights is another's.
-- Whether what a unit rides is to be seen yet: it takes a moment to load.
function Riders:Shown(unit)
    local r = all[unit]
    return r ~= nil and r.on and (r.pictured or stage:There(r)) or false
end

function Riders:Forget()
    for unit, r in pairs(all) do
        if unit ~= "player" and r.on then Show(r, false) end
    end
end

local function Draw(r, elapsed, now)
    -- Between two looks it goes on as it went, and what that was off by is made up little by little.
    if r.vx then
        if now - r.when < max(0.6, r.gap * 2) then
            local dx, dy = r.vx * elapsed, r.vy * elapsed
            r.x, r.y, r.tx, r.ty = r.x + dx, r.y + dy, r.tx + dx, r.ty + dy
        end
        local k = 1 - exp(-elapsed * 5)
        r.x, r.y = r.x + (r.tx - r.x) * k, r.y + (r.ty - r.y) * k
    end
    local rise = (r.high - r.up) * (1 - exp(-elapsed * 2))
    r.up = r.up + rise
    r.climb = r.climb + (rise / max(elapsed * r.speed, 0.05) - r.climb) * (1 - exp(-elapsed * 2))
    local yaw
    if r.vx and r.speed > 2 then
        yaw = math.atan2(-r.vy, r.vx)
        r.yaw = yaw
    else
        yaw = r.yaw or (r.unit == "player" and GetPlayerFacing() or 0) + math.pi / 2
    end

    local x, y, high = r.x / YARD, (r.y * COS - r.up * SIN) / YARD, max(0, r.up - r.ground)
    local cx, cy = ToCanvas(x, y)
    local wide = r.unit == "player" and OWN or OTHERS
    r.glow:SetSize(wide * LIGHT, wide * LIGHT * COS)
    r.glow:SetPoint("CENTER", parent, "TOPLEFT", cx, cy)
    if r.mark then r.mark:SetPoint("CENTER", parent, "TOPLEFT", cx, cy) end
    -- (level, however it climbs: the game turns who sits on it with it, but doesn't tilt them, so over mountains it tipped up and down
    -- under a rider who stayed upright. Our pictures have the rider in them and tilt whole)
    local climb = 0
    --@debug@
    if ns.Models.way < 3 then climb = r.climb end       -- (/sm models 1 or 2)
    --@end-debug@
    local pictured = not stage:Place(r, r.kind, cx - parent:GetWidth() / 2, cy + parent:GetHeight() / 2, wide, yaw, climb, 1, 1, 1, 1)
    if r.pictured ~= pictured then
        r.pictured = pictured
        r.art:SetShown(pictured)
        r.shadow:SetShown(pictured)
    end
    if not pictured then
        stage:Seat(r, r.unit)
        --@debug@
        if ns.Models.way ~= 1 then stage:Tip(r, climb) end
        --@end-debug@
        return
    end

    local Flyers = ns.Flyers
    local sheets = Flyers.data.sheets
    if r.sized ~= r.kind then r.coat = sheets[r.kind .. "_near"] and r.kind .. "_near" or r.kind end
    local coat, sheet = r.coat, sheets[r.coat]
    local frame = Flyers.Beat(r, sheet, now, 0, r.climb, 1)
    local n, by = Flyers.Heading(sheet, yaw, frame)
    Flyers.Take(r.art, coat, sheet, n, by)
    Flyers.Take(r.shadow, coat, sheet, n, by)
    if r.sized ~= r.kind then
        r.sized = r.kind
        local size = sheet.span * wide / sheet.wide
        r.art:SetSize(size, size)
        r.shadow:SetSize(size * 0.92, size * 0.8)
    end
    r.art:SetPoint("CENTER", parent, "TOPLEFT", cx, cy)
    r.shadow:SetPoint("CENTER", parent, "TOPLEFT", ToCanvas(x + 0.442 * high / YARD, y + (high * SIN + 0.442 * high * COS) / YARD))
    r.shadow:SetAlpha(0.34 * exp(-high / 200))
end

function Riders:Step(elapsed)
    if reads then ReadOn() end
    local now = GetTime()
    for _, r in pairs(all) do
        if r.on then Draw(r, elapsed, now) end
    end
end
