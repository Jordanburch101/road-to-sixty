-- Offline test of Smooth Map's light by the hour (Sky.lua), and that the files it shares with Road to Sixty (where places
-- lie, the water) are the same in both, letter for letter: the two addons read the same assets. Run with LuaJIT from apps/smooth-map: luajit tests/sky_test.lua
local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end
local ns = {}
for _, file in ipairs({ "Sky", "Water" }) do assert(loadfile("SmoothMap/" .. file .. ".lua"))("SmoothMap", ns) end
local Sky, Octaves = ns.Sky, ns.Water.Octaves

local r, g, b, dark = Sky.At(12)
check(r == 1 and g == 1 and b == 1 and dark == 0, "noon is the picture's own light")
check(select(4, Sky.At(0)) == 1 and select(4, Sky.At(24)) == 1 and select(4, Sky.At(23)) == 1, "midnight is all night")
check(select(4, Sky.At(19)) > 0, "the evening has begun at seven")
-- As the website's night.ts gives them, from its own code (bun).
for _, at in ipairs({ { 5.3, 0.4382, 0.4527, 0.6250, 0.8427 }, { 6.6, 0.8245, 0.6487, 0.6189, 0.3389 },
    { 18.7, 0.9613, 0.7270, 0.5900, 0.2192 }, { 20, 0.6683, 0.5086, 0.5893, 0.6733 } }) do
    local got = { Sky.At(at[1]) }
    for n = 1, 4 do check(math.abs(got[n] - at[n + 1]) < 0.0002, ("%.1f o'clock, %d: %.4f, the website has %.4f"):format(at[1], n, got[n], at[n + 1])) end
end
-- Little by little: a day passing in 90 seconds is 0.0045 of an hour a frame at 60 a second.
for i = 0, 2399 do
    local a, c = { Sky.At(i / 100) }, { Sky.At(i / 100 + 0.01) }
    for n = 1, 4 do
        check(a[n] >= 0 and a[n] <= 1.0001, "never beyond its ends")
        check(math.abs(a[n] - c[n]) < 0.02, "no jump at " .. i / 100)
    end
end
check(Sky.Dawn(6.5) == 1 and Sky.Dawn(12) == 0, "mist of a morning")

-- The light from a side, as the website's night.ts has it: how much, and how far from the east and the north.
for _, row in ipairs({ { 2, 0.55, -0.6048, -0.6452 }, { 6.5, 0.47, 1.0889, -0.3558 }, { 8, 0.24, 2.0238, -0.2381 },
    { 18.25, 0.4, -2.0238, -0.2381 }, { 20, 0.5, 0.5645, -0.5811 }, { 23, 0.55, 0.3131, -0.6452 } }) do
    local side = select(5, Sky.At(row[1]))
    local east, north = Sky.From(row[1])
    check(math.abs(side - row[2]) < 0.0002 and math.abs(east - row[3]) < 0.0002 and math.abs(north - row[4]) < 0.0002, "the light's side at " .. row[1])
end

-- The patterns' two sizes: always near the one asked for, one passing into the next.
for i = 0, 60 do
    local perPixel = 0.3 * 1.09 ^ i
    local small, large, share = Octaves(perPixel, 400)
    check(large == small * 2 and share >= 0 and share <= 1, "one twice the other")
    check(small / perPixel <= 400.001 and large / perPixel >= 399.999, "about as wide on the screen")
end

local function Read(path)
    local f = assert(io.open(path, "rb"), path)
    local text = f:read("*a"):gsub("\r\n", "\n")
    f:close()
    return text
end
for _, file in ipairs({ "Relief", "Lies", "Water", "Whirl" }) do
    check(Read("SmoothMap/" .. file .. ".lua") == Read("../addon/RoadToSixty/" .. file .. ".lua"), file .. ".lua differs from Road to Sixty's: change both alike")
end

if failures > 0 then os.exit(1) end
print("Sky test passed.")
