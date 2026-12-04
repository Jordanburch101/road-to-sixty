-- Offline test of MarkerPiles.lua's spreading: markers that would cover a
-- portal step aside from it, and the portal stays on its spot (#22).
-- Run with LuaJIT from apps/addon: luajit tests/markerpiles_test.lua

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
GetCursorPosition = function() return 0, 0 end
-- Frames MarkerPiles makes (fan lines, its watcher, a pile's badge): calls
-- do nothing, and give the frame back, so a texture or text made on one works too.
CreateFrame = function()
    return setmetatable({}, { __index = function() return function(self) return self end end })
end

-- A fresh MarkerPiles each time: Place remembers the last markers it placed.
local function Load()
    local ns = { Gathering = { ShowCount = function() end }, Map = { RefreshMarkers = function() end } }
    assert(loadfile("RoadToSixty/MarkerPiles.lua"))("RoadToSixty", ns)
    return ns.MarkerPiles
end

-- A 16 px marker of category at x, y on the canvas; where Place puts it is
-- kept in px, py.
local function Marker(category, x, y)
    local m = { category = category, cx = x, cy = y, level = 1 }
    function m:GetSize() return 16, 16 end
    function m:GetWidth() return 16 end
    function m:GetHeight() return 16 end
    function m:SetPoint(_, _, _, px, py) self.px, self.py = px, py end
    function m:GetFrameLevel() return self.level end
    function m:SetFrameLevel(level) self.level = level end
    function m:ClearAllPoints() end
    function m:Show() end
    function m:Hide() end
    function m:SetAlpha() end
    return m
end

local W, H = 1000, 1000
local EPS = 1e-6

-- Whether marker m (half size 8) is clear of the spot's box, with the 2 px gap.
local function Clear(m, spot)
    local need = 8 + spot[3] + 2 - EPS
    return math.abs(m.px - spot[1]) >= need or math.abs(m.py - spot[2]) >= need
end

local function Moved(m)
    return math.sqrt((m.px - m.cx) ^ 2 + (m.py - m.cy) ^ 2)
end

do
    local spot = { 100, -100, 11 }
    local m = Marker("grp", 100, -100)
    Load():Place({ m }, {}, W, H, { spot })
    check(Clear(m, spot), ("a marker on a portal ends clear of it: at %s, %s"):format(m.px, m.py))
    check(Moved(m) <= 40 + EPS, "and no more than 40 px from its spot: " .. Moved(m))
end

do
    local m = Marker("grp", 300, -100)
    Load():Place({ m }, {}, W, H, { { 100, -100, 11 } })
    check(m.px == 300 and m.py == -100, "a marker far from a portal stays")
end

do
    local m = Marker("grp", 100, -100)
    Load():Place({ m }, {}, W, H, nil)
    check(m.px == 100 and m.py == -100, "no portals: unchanged")
end

do
    local spot = { 100, -100, 11 }
    local m = Marker("grp", 110, -100)
    Load():Place({ m }, {}, W, H, { spot })
    check(m.px > 110 and Clear(m, spot), "partly over: moves away, clear of it: " .. m.px)
end

do
    local spot = { 100, -100, 11 }
    local a, b = Marker("a", 100, -100), Marker("b", 100, -100)
    Load():Place({ a, b }, {}, W, H, { spot })
    check(Clear(a, spot) and Clear(b, spot), ("two markers on one portal both clear: %s,%s and %s,%s")
        :format(a.px, a.py, b.px, b.py))
    -- Not overlapping each other; their 2 px gap may come up a little short,
    -- as the push between markers stops after PUSH_STEPS rounds.
    check(math.abs(a.px - b.px) >= 16 - EPS or math.abs(a.py - b.py) >= 16 - EPS,
        ("and not on each other: %s,%s and %s,%s"):format(a.px, a.py, b.px, b.py))
end

-- Three markers of different kinds at a dungeon's door, where a hearthstone
-- leaves from: on the portal, or just off its middle.
for _, y in ipairs({ -100, -97 }) do
    local spot = { 100, -100, 11 }
    local list = { Marker("a", 100, y), Marker("b", 100, y), Marker("c", 100, y) }
    Load():Place(list, {}, W, H, { spot })
    local where = ""
    for _, m in ipairs(list) do where = where .. (" %.1f,%.1f"):format(m.px, m.py) end
    for i, a in ipairs(list) do
        check(Clear(a, spot), ("three at %s: each clear of the portal:%s"):format(y, where))
        for k = i + 1, #list do
            local b = list[k]
            check(math.abs(a.px - b.px) >= 16 - EPS or math.abs(a.py - b.py) >= 16 - EPS,
                ("three at %s: none on another:%s"):format(y, where))
        end
    end
end

-- Two markers on opposite corners of a portal: each steps off on its own
-- side, rather than crossing over and ending on it.
do
    local spot = { 100, -100, 11 }
    local a, b = Marker("a", 110, -110), Marker("b", 80, -81)
    Load():Place({ a, b }, {}, W, H, { spot })
    local where = ("%.1f,%.1f and %.1f,%.1f"):format(a.px, a.py, b.px, b.py)
    check(Clear(a, spot) and Clear(b, spot), "opposite corners: both clear of the portal: " .. where)
    check(math.abs(a.px - b.px) >= 16 - EPS or math.abs(a.py - b.py) >= 16 - EPS,
        "opposite corners: not on each other: " .. where)
end

-- A pile's count badge hangs 5 px off its corner: its face keeps the
-- badge clear of the portal too, 26 px (8 + 5 + 11 + 2) from its middle.
do
    local spot = { 100, -100, 11 }
    local older, face = Marker("q", 100, -100), Marker("q", 100, -100)
    Load():Place({ older, face }, {}, W, H, { spot })
    check(face.pile ~= nil, "two quests at one spot pile up")
    check(math.abs(face.px - 100) >= 26 - EPS or math.abs(face.py + 100) >= 26 - EPS,
        ("a pile's badge clear of the portal: at %.1f,%.1f"):format(face.px, face.py))
end

do
    local spot = { 100, -100, 11 }
    local m = Marker("grp", 100, -100)
    local piles = Load()
    piles:Place({ m }, {}, W, H, {})
    check(m.px == 100 and m.py == -100, "no portal yet: on its spot")
    piles:Place({ m }, {}, W, H, { spot })
    check(Clear(m, spot), "a portal appearing moves unchanged markers")
end

-- Markers of different kinds that overlap, with no portals, part as before:
-- each half the way.
do
    local a, b = Marker("a", 100, -100), Marker("b", 110, -100)
    Load():Place({ a, b }, {}, W, H, nil)
    check(a.px == 96 and b.px == 114 and a.py == -100 and b.py == -100,
        ("no portals: two markers part evenly: %s and %s"):format(a.px, b.px))
end

-- A marker between two portals a little apart ends clear of both, not
-- pushed from one on to the other.
for _, apart in ipairs({ 30, 36, 40 }) do
    for _, dx in ipairs({ 0, 1, 5 }) do
        local s1, s2 = { 100 - apart / 2, -100, 11 }, { 100 + apart / 2, -100, 11 }
        local m = Marker("grp", 100 + dx, -97)
        Load():Place({ m }, {}, W, H, { s1, s2 })
        check(Clear(m, s1) and Clear(m, s2) and Moved(m) <= 40 + EPS,
            ("between portals %s apart: clear of both: at %.1f,%.1f"):format(apart, m.px, m.py))
    end
end

-- Two markers of different kinds at one spot by a portal keep the same
-- places as the map pans (the same layout, moved with it), and both stay
-- on their side of the portal, clear of it.
do
    local layout
    local same, clear = true, true
    for f = 0, 200 do
        local ox = 0.013 * 3 * f
        local spot = { 500 + ox, -500, 11 }
        local a, b = Marker("a", 518 + ox, -482), Marker("b", 518 + ox, -482)
        Load():Place({ a, b }, {}, W, H, { spot })
        local here = ("%.3f,%.3f %.3f,%.3f"):format(a.px - ox, a.py, b.px - ox, b.py)
        layout = layout or here
        same = same and here == layout
        clear = clear and Clear(a, spot) and Clear(b, spot) and a.px > spot[1] - 8 and b.px > spot[1] - 8
    end
    check(same, "two markers at one spot by a portal keep their places as the map pans")
    check(clear, "and stay clear of the portal, on their side of it")
end

if failures > 0 then
    print(failures .. " marker pile test(s) failed.")
    os.exit(1)
end
print("MarkerPiles tests passed.")
