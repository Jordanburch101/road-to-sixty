-- Where the map opens, for each way to choose: run from apps/smooth-map with `luajit tests/opening_test.lua`.
local ns = {}
assert(loadfile("SmoothMap/Opening.lua"))("SmoothMap", ns)
local O, failed = ns.Opening, 0
local function Is(what, way, v, x, y, now, want, zoom)
    local got, z = O:Where(way, v, x, y, 700, 400, now)
    if got == want and (z == zoom or z and zoom and math.abs(z - zoom) < 1e-9) then return end
    failed = failed + 1
    print(("%s, %s: %s at %s, not %s at %s"):format(way, what, tostring(got), tostring(z), tostring(want), tostring(zoom)))
end
-- A view 1400 by 800 of the picture's units, closed at 100 with the character in it (near), or on another place.
local near = { x = 5000, y = 5000, zoom = 0.5, wide = 700, near = true, at = 100 }
local far = { x = 9000, y = 9000, zoom = 0.5, wide = 700, near = false, at = 100 }
for _, w in ipairs(O.WAYS) do
    local way = w[2]
    Is("nothing kept", way, nil, 5100, 5000, 105, way == "zone" and "zone" or "me")
    Is("nothing kept, nowhere", way, nil, nil, nil, 105, nil)
    Is("nowhere", way, near, nil, nil, 900, "kept", 0.5)
end
--    way       soon          soon, walked out  soon, elsewhere  long after     long after, elsewhere
for way, want in pairs({
    auto    = { "kept", 0.5, "me", 0.5, "kept", 0.5, "me", 0.5, "me", 0.5 },
    me      = { "me", nil, "me", nil, "me", nil, "me", nil, "me", nil },
    zoom    = { "me", 0.5, "me", 0.5, "me", 0.5, "me", 0.5, "me", 0.5 },
    zone    = { "zone", nil, "zone", nil, "zone", nil, "zone", nil, "zone", nil },
    always  = { "kept", 0.5, "kept", 0.5, "kept", 0.5, "kept", 0.5, "kept", 0.5 },
    visible = { "kept", 0.5, "me", 0.5, "me", 0.5, "kept", 0.5, "me", 0.5 },
}) do
    Is("soon", way, near, 5100, 5000, 110, want[1], want[2])
    Is("soon, walked out", way, near, 5800, 5000, 110, want[3], want[4])
    Is("soon, looking elsewhere", way, far, 5100, 5000, 110, want[5], want[6])
    Is("long after", way, near, 5100, 5000, 900, want[7], want[8])
    Is("long after, looking elsewhere", way, far, 5100, 5000, 900, want[9], want[10])
end
-- The same land in a window half as wide.
near.wide = 1400
Is("in a smaller window", "always", near, 5100, 5000, 900, "kept", 0.25)
if not O:Is("auto") or O:Is("nonsense") or O:Is(nil) then failed = failed + 1 print("Is is wrong") end
print(failed == 0 and "Opening test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
