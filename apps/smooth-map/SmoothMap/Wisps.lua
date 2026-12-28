local _, ns = ...

-- The mist the skyships of Zephras Isle float on: wisps that come and go
-- round the hull, as in the game, and a trail of them left in the air behind
-- one under way, which thins out where it hangs. The website's is the same
-- (packages/map's wisps.ts), with twice as many: here each is a texture to
-- set, so only some are set in a frame, one after another.

local Wisps = {}
ns.Wisps = Wisps

local FILE = "Interface\\AddOns\\SmoothMapAssets\\Living\\fleet\\wisp_"
local ROUND, LASTS = 14, 6      -- wisps about the hull, and seconds each is there
local TRAIL, STEP = 14, 12      -- wisps behind it, and the ship's yards from each to the next
local THICK = 1.35              -- how much thicker each is, for there are fewer
local SHAPES, TURNS, SPEED = 4, 32, 30
local OFTEN = 24                -- how often a second each is set
local UNDER = 3                 -- yards down from the ship's middle that they lie: about its keel
local LEAN = math.cos(math.rad(35))
local YARD = 1600 / 3 / 512

-- The same number for the same two, from 0 to 1.
local function Chance(a, b)
    return (math.sin(a * 127.1 + b * 311.7) * 43758.5453) % 1
end

-- Those about the hull go with the ship's frame: half of them under it, half over it. The trail hangs in the air.
function Wisps:Give(ship)
    ship.wisps = { due = 0, next = 1 }
    for i = 1, ROUND + TRAIL do
        local trails = i > ROUND
        local tex = (trails and ship:GetParent() or ship):CreateTexture(nil, trails and "BACKGROUND" or i % 2 == 0 and "OVERLAY" or "BACKGROUND")
        if not trails then tex:SetDrawLayer(i % 2 == 0 and "OVERLAY" or "BACKGROUND", i % 2 == 0 and 5 or 4) end
        tex:SetSnapToPixelGrid(false)
        tex:SetTexelSnappingBias(0)
        tex:SetAlpha(0)
        ship.wisps[i] = tex
    end
end

function Wisps:Show(ship, on)
    for i = ROUND + 1, ROUND + TRAIL do ship.wisps[i]:SetShown(on) end
end

function Wisps:Clear(ship)
    if not ship.wisps.now then return end
    for _, tex in ipairs(ship.wisps) do tex:SetAlpha(0) end
    ship.wisps.now = nil
end

local function Lay(tex, shape, x, y, wide, turn, strong, r, g, b)
    if tex.shape ~= shape then
        tex.shape = shape
        tex:SetTexture(FILE .. shape)
    end
    tex:SetSize(wide, wide * LEAN)
    tex:SetRotation(turn)
    tex:SetPoint("CENTER", tex:GetParent(), tex.trails and "TOPLEFT" or "CENTER", x, -y)
    tex:SetVertexColor(r, g, b)
    tex:SetAlpha(math.min(1, strong * THICK))
end

-- The nth of the hull's: where it is in its life says all of it.
local function About(tex, i, seed, now, yard, angle, r, g, b)
    local at = now / LASTS + i / ROUND
    local turn = math.floor(at)
    local u, a, p = at - turn, Chance(i + seed * 40, turn), Chance(i + 70, turn + seed * 40)
    -- (fuller amidships than at bow and stern, as the hull is; those over it lie on its near side)
    local back = -44 + 84 * a
    local full = math.sqrt(math.max(0, 1 - (back / 50) ^ 2))
    local aside = 3 + 11 * full * (0.5 + 0.5 * p) + u * 4
    local over = i % 2 == 0
    if (math.cos(angle) * aside > 0) ~= over then aside = -aside end
    back = back + u * 12
    local east, south = -math.cos(angle) * back + math.sin(angle) * aside, math.sin(angle) * back + math.cos(angle) * aside
    Lay(tex, math.floor(p * SHAPES) + 1, east * yard, (south * LEAN + UNDER) * yard, (30 + 16 * p + 8 * u) * yard, angle + (a - 0.5) * 0.9,
        0.64 * math.sin(math.pi * u) * (over and 0.42 or 1), r, g, b)
end

-- The nth behind it: each stays where it was left, for as long as the ship has not gone too far.
local function Behind(tex, i, seed, ship, route, far, yard, come, going, r, g, b)
    local real = yard * YARD                                    -- the land's yards to one of the ship's
    local n = math.floor(far / real / STEP) - i
    local behind = far / real - n * STEP
    local u = behind / (TRAIL * STEP)
    if behind > come or u >= 1 or going < 0.01 then return tex:SetAlpha(0) end
    local back = 24 + behind
    local x, y, turn = ns.Fleet.Along(route, (far - back * real) % route.long)
    local angle = 2 * math.pi * turn / TURNS
    local aside = (Chance(n, seed) - 0.5) * (14 + 16 * u)
    tex.trails = true
    Lay(tex, math.floor(Chance(seed, n) * SHAPES) + 1, x + math.sin(angle) * aside * yard, y + (math.cos(angle) * aside * LEAN + UNDER) * yard,
        (28 + 38 * u) * yard, angle + (Chance(n, seed + 5) - 0.5) * 1.2, 0.48 * going * math.min(1, u * 9) * (1 - u) ^ 1.4, r, g, b)
end

-- far: how far along its course the ship is; at: the stop it lies at, if any. Where it is the real one's place, share is how
-- much of it shows, and gone the yards since it left.
function Wisps:Draw(ship, route, seed, now, far, at, r, g, b, share, gone)
    local w = ship.wisps
    local all = ROUND + TRAIL
    local elapsed = math.min(0.1, now - (w.now or now - 1))
    -- (all of them at first, or it would come into sight without)
    w.due = w.now and math.min(all, w.due + all * OFTEN * elapsed) or all
    w.now = now
    local yard = route.size / ns.Fleet.wide[route.kind]         -- picture units a yard of the ship
    local _, _, turn = ns.Fleet.Along(route, far)
    -- How long it has lain there or been under way, for the trail: from the frames, as the timetable doesn't say.
    if not w.since then w.at, w.since = at, -1000 end
    if w.at ~= at then w.at, w.since = at, now end
    local since = now - w.since
    local come, going = at and math.huge or (gone or since * SPEED) / (yard * YARD), (at and math.exp(-since / 4) or 1) * share
    for _ = 1, math.floor(w.due) do
        local i = w.next
        if i <= ROUND then
            About(w[i], i, seed, now, yard, 2 * math.pi * turn / TURNS, r, g, b)
        else
            Behind(w[i], i - ROUND - 1, seed, ship, route, far, yard, come, going, r, g, b)
        end
        w.next = i % all + 1
    end
    w.due = w.due % 1
end
