-- Whose land a spot looks to be (Glow:At, by GlowShapes.lua's rows): run from apps/smooth-map with `luajit tests/glow_test.lua`.
local ns = {}
assert(loadfile("SmoothMap/GlowShapes.lua"))("SmoothMap", ns)
assert(loadfile("SmoothMap/Glow.lua"))("SmoothMap", ns)

local failed = 0
local function Is(what, map, continent, x, y)
    local got = ns.Glow:At(continent, x, y)
    if got == map then return end
    failed = failed + 1
    print(("%s: %s, not %s"):format(what, tostring(got), tostring(map)))
end
Is("Goldshire", 1429, 0, -9464, 62)
Is("Kharanos", 1426, 0, -5600, -480)
Is("the Crossroads", 1413, 1, -440, -2650)
Is("Orgrimmar", 1454, 1, 1600, -4400)
Is("Everlook", 1452, 1, 6720, -4670)
Is("the open sea", nil, 0, -3000, 6000)
Is("off the west of the world", nil, 0, 0, 40000)
Is("off its north", nil, 0, 40000, 0)
Is("another continent", nil, 530, 0, 0)

-- Every zone lit has land the pointer finds, and every row's runs go on to the right.
for continent, own in pairs(ns.GlowLand) do
    local has = {}
    for row, runs in pairs(own.rows) do
        local last = 0
        for number, ends in runs:gmatch("(%d+):(%d+)") do
            number, ends = tonumber(number), tonumber(ends)
            if ends <= last then failed = failed + 1 print("continent " .. continent .. ", row " .. row .. ": a run goes back") end
            last = ends
            if number > 0 then has[number] = true end
        end
    end
    for number, map in ipairs(own.zones) do
        if not has[number] or not ns.GlowShapes[map] then failed = failed + 1 print("zone " .. map .. ": no land, or no shape") end
    end
end
-- The snow in Dun Morogh's west reaches the coast (the game has it as the Wetlands'): from the pass west, nothing else until the sea.
local y = -480
while ns.Glow:At(0, -4900, y) == 1426 do y = y + 20 end
if y < 2000 or ns.Glow:At(0, -4900, y) then failed = failed + 1 print("Dun Morogh ends at " .. y .. ", in " .. tostring(ns.Glow:At(0, -4900, y))) end
print(failed == 0 and "Glow test passed. (Dun Morogh's west ends at " .. y .. ")" or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
