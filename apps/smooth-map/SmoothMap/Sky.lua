local _, ns = ...

-- The light by the hour, as the website's map has it (packages/map's
-- night.ts): the colour the land is multiplied by, and the share of night.
-- By day it is the picture's own light, untouched. No game calls, so the
-- tests run this same file.

local Sky = {}
ns.Sky = Sky

-- hour, red, green, blue, night
local HOURS = {
    { 0, 0.34, 0.43, 0.68, 1 }, { 4.5, 0.34, 0.43, 0.68, 1 }, { 6, 0.6, 0.5, 0.58, 0.6 }, { 7.25, 1, 0.83, 0.7, 0.12 },
    { 9.25, 1, 1, 1, 0 }, { 16.25, 1, 1, 1, 0 }, { 18.25, 1, 0.82, 0.64, 0.12 }, { 19.5, 0.8, 0.55, 0.54, 0.5 },
    { 20.75, 0.48, 0.47, 0.68, 0.88 }, { 22.25, 0.34, 0.43, 0.68, 1 }, { 24, 0.34, 0.43, 0.68, 1 },
}

-- A curve through all of them, not lines: the light would change its pace at
-- each with a jerk. It never goes beyond them.
local bends = {}
for i, at in ipairs(HOURS) do
    bends[i] = { 0, 0, 0, 0, 0 }
    local a, b = HOURS[i - 1], HOURS[i + 1]
    if a and b then
        for n = 2, 5 do
            local was, following = (at[n] - a[n]) / (at[1] - a[1]), (b[n] - at[n]) / (b[1] - at[1])
            if was * following > 0 then bends[i][n] = 2 * was * following / (was + following) end
        end
    end
end

-- Red, green, blue and the share of night at an hour of the day.
function Sky.At(hour)
    local h, i = hour % 24, 2
    while h >= HOURS[i][1] do i = i + 1 end
    local a, b = HOURS[i - 1], HOURS[i]
    local long = b[1] - a[1]
    local p = (h - a[1]) / long
    local u, v = p * p * (3 - 2 * p), p * (1 - p)
    local out = {}
    for n = 2, 5 do
        out[n - 1] = math.max(0, a[n] + (b[n] - a[n]) * u + long * v * (bends[i - 1][n] * (1 - p) - bends[i][n] * p))
    end
    return out[1], out[2], out[3], out[4]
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
