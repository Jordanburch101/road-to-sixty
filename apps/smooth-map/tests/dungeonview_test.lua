-- A dungeon's map: where a place lands on its picture, how it is fitted and kept in view: run from apps/smooth-map with
-- `luajit tests/dungeonview_test.lua`.
local ns = {}
assert(loadfile("SmoothMap/DungeonView.lua"))("SmoothMap", ns)
assert(loadfile("SmoothMap/DungeonFacts.lua"))("SmoothMap", ns)
local V, failed = ns.DungeonView, 0
local function Near(what, got, want)
    if math.abs(got - want) < 0.01 then return end
    failed = failed + 1
    print(("%s: %s, not %s"):format(what, tostring(got), tostring(want)))
end

-- The Deadmines' picture as the relief drew it (east 316 to 1075 yards across, leaning back 35 degrees).
local d = { w = 4096, h = 1914, view = { x0 = 316.17, x1 = 1075.37, y0 = -242.99, y1 = 111.65, tilt = 35 } }
-- Its way in (the game's AreaTrigger 3746): X north -29.55, Y west -374.5, Z 59.36.
local x, y = V.Spot(d, -29.55, -374.5, 59.36)
local t = math.rad(35)
Near("across", x, (374.5 - 316.17) / (1075.37 - 316.17) * 4096)
Near("down", y, (111.65 - (-29.55 * math.cos(t) + 59.36 * math.sin(t))) / (111.65 + 242.99) * 1914)
-- Higher is further up the picture, east further right.
local _, hy = V.Spot(d, -29.55, -374.5, 80)
if not (hy < y) then failed = failed + 1 print("higher isn't further up") end
local ex = V.Spot(d, -29.55, -400, 59.36)
if not (ex > x) then failed = failed + 1 print("east isn't further right") end
-- Every boss with a spot is one of the dungeon's, on its picture (where its picture's frame is known here), and so is every other
-- place it may stand.
local FRAMES = { [36] = d, [34] = { w = 2641, h = 1456, view = { x0 = -174.33, x1 = 169.64, y0 = -12.37, y1 = 177.17, tilt = 35 } } }
for map, spots in pairs(V.SPOTS) do
    local facts, pic = ns.DUNGEON_FACTS[map], FRAMES[map]
    for eid, at in pairs(spots) do
        local known = false
        for _, e in ipairs(facts[4]) do if e == eid then known = true end end
        local all = { at }
        for _, o in ipairs(at.more or {}) do all[#all + 1] = o end
        local off = false
        for _, p in ipairs(pic and all or {}) do
            local px, py = V.Spot(pic, p[1], p[2], p[3])
            if px < 0 or px > pic.w or py < 0 or py > pic.h then off = true end
        end
        local px, py = pic and V.Spot(pic, at[1], at[2], at[3]) or 0, 0
        if not known or off then
            failed = failed + 1
            print(("%d: %d %s at %.0f, %.0f"):format(map, eid, known and "known" or "unknown", px, py))
        end
    end
end

-- Fitted: all of it, in the middle.
local s, ox, oy = V.Fit(4096, 1914, 700, 400)
Near("scale", s, math.min(700 / 4096, 400 / 1914))
Near("left", ox, 0)
Near("top", oy, (400 - 1914 * s) / 2)
-- Kept over the port when larger, in the middle when smaller.
Near("smaller", V.Clamp(-50, 300, 700), 200)
Near("too far right", V.Clamp(100, 1400, 700), 0)
Near("too far left", V.Clamp(-900, 1400, 700), -700)
Near("in between", V.Clamp(-300, 1400, 700), -300)

-- Pushed apart: none closer than asked, those far off left alone, two on one spot parted.
local pts = { { 100, 100 }, { 110, 105 }, { 104, 98 }, { 400, 400 }, { 50, 50 }, { 50, 50 } }
V.Apart(pts, 30)
for i = 1, #pts do
    for k = i + 1, #pts do
        local far = math.sqrt((pts[i][1] - pts[k][1]) ^ 2 + (pts[i][2] - pts[k][2]) ^ 2)
        if far < 29.9 then failed = failed + 1 print(("%d and %d %.1f apart"):format(i, k, far)) end
    end
end
Near("far one left", pts[4][1], 400)

print(failed == 0 and "Dungeon view test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
