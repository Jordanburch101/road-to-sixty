local _, ns = ...

-- The lifts of Thunder Bluff and Thousand Needles: two cars at each tower,
-- one up while the other is down, moving as the game has them. The towers
-- are in the map's own picture. Each car has a mask that lies still over its
-- whole way and hides it where the pole, a mesa or a roof stands before it.
-- (The website's map does the same: packages/map's lifts.ts.)
--
-- SmoothMapAssets.lifts (the assets' lifts.py) = { wide = how wide a car's
--   picture is, over = how far its middle is over the car's floor, round =
--   seconds up and down again, and for each car: { x, y = its floor at the
--   bottom, up = how far up the picture it goes, shade = how light it is at
--   the bottom, casts = whether its shadow is seen there, box = { left, top, wide, high } of its mask, steps = { a
--   second, how far up it is then (0 to 1), ... } } }, in picture units.
-- When each is where the game doesn't tell: they go by the server's clock, so
-- that all players see the same, as the boats do.

local Lifts = {}
ns.Lifts = Lifts

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\lifts\\"
local CELLS = { 32, 64, 128, 256 }              -- pixels each car has on the sheets: four across, two down
local LEAST, FULL = 5, 8                        -- screen pixels a car is wide, from which on it shows, and is all there
local FALL, DARK = 9, 0.3                       -- its shadow: picture units over the ground in which that fades, and how dark it is

local data, parent
local cars, shown = {}, false

-- How far up one is at a second of its round, 0 to 1.
local function At(steps, second)
    for i = 3, #steps, 2 do
        if second <= steps[i] then
            local from = steps[i - 2]
            return steps[i - 1] + (steps[i + 1] - steps[i - 1]) * (second - from) / math.max(steps[i] - from, 0.001)
        end
    end
    return steps[#steps]
end
Lifts.At = At                   -- (for the test)

local function Make(n)
    local d = data[n]
    local car = { d = d, n = n }
    car.shadow = ns.Layers.Soft(parent:CreateTexture(nil, "BACKGROUND"))
    car.shadow:SetVertexColor(0, 0, 0)
    car.shadow:SetSize(data.wide, data.wide * 0.8)
    car.art = ns.Layers.Soft(parent:CreateTexture(nil, "BORDER"))
    car.art:SetSize(data.wide, data.wide)
    local mask = ns.Layers.Soft(parent:CreateMaskTexture())
    mask:SetTexture(MEDIA .. "mask_" .. n, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
    mask:SetPoint("TOPLEFT", parent, "TOPLEFT", d.box[1], -d.box[2])
    mask:SetSize(d.box[3], d.box[4])
    car.art:AddMaskTexture(mask)
    local left, top = ((n - 1) % 4) / 4, math.floor((n - 1) / 4) / 2
    for _, tex in ipairs({ car.art, car.shadow }) do
        tex:SetTexCoord(left, left + 0.25, top, top + 0.5)
        tex:Hide()
    end
    return car
end

function Lifts:Create(boats)
    parent, data = boats, SmoothMapAssets.lifts
    self.cars = cars            -- (for the test)
end

function Lifts:Update(x1, y1, x2, y2, perPixel)
    if not data then return end
    local pixels = data.wide / perPixel
    local on = ns.db.fleet and pixels > LEAST
    local cell = CELLS[#CELLS]
    for i = #CELLS, 1, -1 do
        if CELLS[i] >= pixels * 0.9 then cell = CELLS[i] end
    end
    shown = false
    for n, d in ipairs(data) do
        local box = d.box
        local seen = on and box[1] + box[3] > x1 and box[1] < x2 and box[2] + box[4] > y1 and box[2] < y2 or false
        local car = cars[n]
        if seen and not car then
            car = Make(n)
            cars[n] = car
        end
        if car then
            if car.seen ~= seen then
                car.seen = seen
                car.art:SetShown(seen)
                car.shadow:SetShown(seen)
            end
            if seen then
                shown = true
                if car.cell ~= cell then
                    car.cell = cell
                    car.art:SetTexture(MEDIA .. "cars_" .. cell, "CLAMP", "CLAMP", "TRILINEAR")
                    car.shadow:SetTexture(MEDIA .. "cars_" .. cell, "CLAMP", "CLAMP", "TRILINEAR")
                end
                car.alpha = math.min(1, (pixels - LEAST) / (FULL - LEAST))
                car.art:SetAlpha(car.alpha)
            end
        end
    end
end

-- r, g, b: the light there is.
function Lifts:Draw(r, g, b)
    if not shown then return end
    local second = ns.Fleet.now % data.round
    for _, car in pairs(cars) do
        if car.seen then
            local d = car.d
            local up = At(d.steps, second)
            if up ~= car.up then
                car.up = up
                local high = up * d.up
                car.art:SetPoint("CENTER", parent, "TOPLEFT", d.x, -(d.y - high - data.over))
                -- (the sun is in the north-west: the higher it hangs, the further off its shadow falls, and the fainter)
                local dark = not d.casts and 0 or DARK * car.alpha * math.exp(-high / FALL)
                car.shadow:SetAlpha(dark)
                if dark > 0.01 then car.shadow:SetPoint("CENTER", parent, "TOPLEFT", d.x + 2 + high * 0.77, -(d.y - data.over + 2.5 + high * 0.63)) end
            end
            local light = d.shade + (1 - d.shade) * math.min(1, up * 1.6)
            if light ~= car.light or r ~= car.r or g ~= car.g or b ~= car.b then
                car.light, car.r, car.g, car.b = light, r, g, b
                car.art:SetVertexColor(r * light, g * light, b * light)
            end
        end
    end
end
