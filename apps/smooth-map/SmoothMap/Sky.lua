local _, ns = ...

-- The light by the hour, as the website's map has it (packages/map's
-- night.ts): the colour the land is multiplied by, and the share of night.
-- By day it is the picture's own light, untouched. No game calls, so the
-- tests run this same file.

local Sky = {}
ns.Sky = Sky

-- hour, red, green, blue, night, and how much of the light comes from one side (the low sun, the moon)
local HOURS = {
    { 0, 0.34, 0.43, 0.68, 1, 0.55 }, { 4.5, 0.34, 0.43, 0.68, 1, 0.55 }, { 6, 0.6, 0.5, 0.58, 0.6, 0.5 }, { 7.25, 1, 0.83, 0.7, 0.12, 0.4 },
    { 9.25, 1, 1, 1, 0, 0 }, { 16.25, 1, 1, 1, 0, 0 }, { 18.25, 1, 0.82, 0.64, 0.12, 0.4 }, { 19.5, 0.8, 0.55, 0.54, 0.5, 0.5 },
    { 20.75, 0.48, 0.47, 0.68, 0.88, 0.5 }, { 22.25, 0.34, 0.43, 0.68, 1, 0.55 }, { 24, 0.34, 0.43, 0.68, 1, 0.55 },
}

-- A curve through all of them, not lines: the light would change its pace at
-- each with a jerk. It never goes beyond them.
local bends = {}
for i, at in ipairs(HOURS) do
    bends[i] = { 0, 0, 0, 0, 0, 0 }
    local a, b = HOURS[i - 1], HOURS[i + 1]
    if a and b then
        for n = 2, 6 do
            local was, following = (at[n] - a[n]) / (at[1] - a[1]), (b[n] - at[n]) / (b[1] - at[1])
            if was * following > 0 then bends[i][n] = 2 * was * following / (was + following) end
        end
    end
end

-- Red, green, blue, the share of night and that of the light from a side, at an hour of the day.
function Sky.At(hour)
    local h, i = hour % 24, 2
    while h >= HOURS[i][1] do i = i + 1 end
    local a, b = HOURS[i - 1], HOURS[i]
    local long = b[1] - a[1]
    local p = (h - a[1]) / long
    local u, v = p * p * (3 - 2 * p), p * (1 - p)
    local out = {}
    for n = 2, 6 do
        out[n - 1] = math.max(0, a[n] + (b[n] - a[n]) * u + long * v * (bends[i - 1][n] * (1 - p) - bends[i][n] * p))
    end
    return out[1], out[2], out[3], out[4], out[5]
end

local function Ease(p)
    p = math.max(0, math.min(1, p))
    return p * p * (3 - 2 * p)
end

-- Where that light comes from: how much of it from the east (from the west
-- below 0) and from the north (always below 0) to what comes from above. The
-- sun low in the east or the west, or the moon on its way from the one to the
-- other, and by HANDS hours the one takes over from the other.
local HANDS = 2.5
function Sky.From(hour)
    local h = hour % 24
    local night = h < 12 and 1 - Ease((h - 6) / HANDS + 0.5) or h >= 12 and Ease((h - 19.5) / HANDS + 0.5)
    local since = (h + 6) % 24
    local moon = since <= 12 and since / 12 or since < 18 and 1 or 0
    local sunX = math.cos(math.pi * math.max(0, math.min(1, (h - 9) / 6))) * 0.85
    local x = sunX + (math.cos(math.pi * moon) * 0.75 - sunX) * night
    local y, z = -0.1 - 0.3 * night, 0.42 + 0.2 * night
    return x / z, y / z
end

-- How much of the morning's mist there is, 0 to 1.
function Sky.Dawn(hour)
    return math.max(0, 1 - math.abs(hour % 24 - 6.5) / 2.5)
end

-- The octaves of a pattern that repeats: which two sizes (powers of two, in
-- picture units) to draw when a screen pixel covers perPixel of them, for the
-- pattern to stay about SIZE pixels wide, and how much of the larger. Zooming,
-- one passes into the next, so it never jumps nor ever gets too fine to see.
local SIZE = 330
function Sky.Octaves(perPixel, size)
    local k = math.log(perPixel * (size or SIZE)) / math.log(2)
    local small = math.floor(k)
    local share = k - small
    return 2 ^ small, 2 ^ (small + 1), share * share * (3 - 2 * share)
end
