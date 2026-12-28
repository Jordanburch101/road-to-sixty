-- Offline test of what the relief map draws of its own over the picture:
-- the boats' and zeppelins' courses (ReliefTrips.lua), the names
-- (ReliefNames.lua) and which quarter of a city is pointed at (ReliefMap.lua).
-- Run with LuaJIT from the addon's folder: luajit tests/relieftrips_test.lua
-- With the generated assets there, every route of Routes.lua's docks is
-- tried on its true course as well.

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end
local function near(a, b, within) return math.abs(a - b) <= within end

local ns = {}
for _, file in ipairs({ "Routes", "Relief", "ReliefTrips" }) do
    assert(loadfile("RoadToSixty/" .. file .. ".lua"))("RoadToSixty", ns)
end
local Trips = ns.ReliefTrips

-- Boats ---------------------------------------------------------------------------
-- A made-up round: out from a pier at 1000, 1000 to one at 5000, 1000 along
-- the north, and back along the south; the map at half the picture's size, 10 down.
local round, stops = {}, { 3, 23 }
for i = 1, 40 do
    local a = (i - 3) / 40 * 2 * math.pi
    round[i] = ("%d,%d"):format(3000 - 2000 * math.cos(a), 1000 - 800 * math.sin(a))
end
Trips:Use({ [7] = { boat = true, stops = stops, points = table.concat(round, ";") } }, 0.5, 10)
local west, east = { 500, 510 }, { 2500, 510 }          -- the piers on the map
local a, b = { 600, 380 }, { 2380, 400 }                -- tracking stopped, and started again
local out = Trips.Boat(nil, nil, a, b, west, east)
check(out.curve ~= nil, "a trip between two of a course's piers has its curve")
if out.curve then
    local c = out.curve
    check(near(c[1][1], 600, 1e-6) and near(c[1][2], 380, 1e-6), "it starts where tracking stopped")
    check(near(c[#c][1], 2380, 1e-6) and near(c[#c][2], 400, 1e-6), "and ends where it started again")
    local top, longest = math.huge, 0
    for i, p in ipairs(c) do
        top = math.min(top, p[2])
        if i > 1 then
            longest = math.max(longest, p[3] - c[i - 1][3])
            check(near(p[3] - c[i - 1][3], math.sqrt((p[1] - c[i - 1][1]) ^ 2 + (p[2] - c[i - 1][2]) ^ 2), 1e-6), "distances along it")
        end
    end
    check(near(top, 110, 3), "out along the north: " .. top)
    check(longest < 250, "without a jump: " .. longest)
    check(out.box[2] == top and out.box[1] == 600 and out.box[3] == 2380, "its box holds it")
    check(near(out.anchor, c[#c][3] / 2, 60), "its dots are counted from the middle")
    check(not out.flip, "drawn the way it was sailed")
end
local back = Trips.Boat(nil, nil, { 2380, 620 }, { 600, 640 }, east, west)
check(back.curve and near(back.box[4], 910, 3), "and the way back along the south")
local again = Trips.Boat(nil, nil, { 640, 330 }, { 2300, 340 }, west, east)
local function Middle(trip)
    for i = 2, #trip.curve do
        local p, q = trip.curve[i - 1], trip.curve[i]
        if q[3] >= trip.anchor then
            local f = (trip.anchor - p[3]) / (q[3] - p[3])
            return p[1] + (q[1] - p[1]) * f, p[2] + (q[2] - p[2]) * f
        end
    end
end
local mx, my = Middle(out)
local nx, ny = Middle(again)
check(near(mx, nx, 0.5) and near(my, ny, 0.5), "two trips on one course count their dots from one spot")
check(Trips.Boat(nil, nil, a, b, west, { 2500, 5000 }).curve == nil, "no course to a pier none stops at: the usual arc")
check(Trips.Boat(nil, nil, { 600, 3000 }, b, west, east).curve == nil, "nor for a trip nowhere near it")
Trips:Use(nil, 0.5, 10)
local none = Trips.Boat(nil, nil, a, b, west, east)
check(none.curve == nil and none[1] == 600 and none[4] == 400, "nor with assets that hold none")

-- Every route the game has, on the true courses.
local ASSETS = "../smooth-map-assets/SmoothMapAssets/"
local data, living = loadfile(ASSETS .. "Data.lua"), loadfile(ASSETS .. "Living.lua")
if data and living then
    data()
    living()
    ns.Relief:Use(SmoothMapAssets)
    Trips:Use(SmoothMapAssets.living.fleet, 1, 0)
    local tried = 0
    local courses = {}
    for _, path in pairs(SmoothMapAssets.living.fleet) do
        local c = {}
        for x, y in path.points:gmatch("(-?%d+),(-?%d+)") do c[#c + 1] = { tonumber(x), tonumber(y) } end
        c[#c + 1] = c[1]
        courses[#courses + 1] = c
    end
    -- How far a place is from the nearest course; near a trip's ends it may be off, as that runs into its own.
    local function FromCourse(x, y, along, trip)
        if along < 700 or along > trip.curve[#trip.curve][3] - 700 then return 0 end
        local least = math.huge
        for _, c in ipairs(courses) do
            for i = 2, #c do
                local ax, ay, dx, dy = c[i - 1][1], c[i - 1][2], c[i][1] - c[i - 1][1], c[i][2] - c[i - 1][2]
                local long = dx * dx + dy * dy
                local f = long > 0 and math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / long)) or 0
                least = math.min(least, math.sqrt((ax + dx * f - x) ^ 2 + (ay + dy * f - y) ^ 2))
            end
        end
        return least
    end
    for _, r in ipairs({
        { 0, -8550, 1450, 1, 6547, 944 }, { 0, -3906, -584, 1, -4018, -4739 }, { 0, -1102, -556, 1, 6547, 944 },
        { 0, -14279, 581, 1, -1009, -3842 }, { 0, -8232, -5801, 1, -6933, -4952 }, { 0, 2063, 236, 1, 1318, -4659 },
        { 0, -12462, 230, 1, 1361, -4633 }, { 0, 544, 425, 2991, 1849, 571 }, { 1, -804, 368, 2991, 1953, 1022 },
        { 0, -3711, -576, 1, 6547, 944 },
    }) do
        for way = 1, 2 do
            local c1, x1, y1, c2, x2, y2 = unpack(r)
            if way == 2 then c1, x1, y1, c2, x2, y2 = c2, x2, y2, c1, x1, y1 end
            local from, to = { ns.Relief:ToPicture(c1, x1, y1) }, { ns.Relief:ToPicture(c2, x2, y2) }
            local trip = Trips.Boat(nil, nil, from, to, from, to)
            local name = ns.BoatRoute(c1, x1, y1, c2, x2, y2) or "?"
            check(trip.curve ~= nil, name .. " has its course")
            local points = trip.curve and #trip.curve or 0
            local off = 0
            for i = 2, points do
                local p, q = trip.curve[i - 1], trip.curve[i]
                for f = 0, 1, 0.25 do
                    off = math.max(off, FromCourse(p[1] + (q[1] - p[1]) * f, p[2] + (q[2] - p[2]) * f, p[3] + (q[3] - p[3]) * f, trip))
                end
            end
            check(off < 1, ("%s keeps to its course: %.1f units off"):format(name, off))
            tried = tried + 1
        end
    end
    print(("Relief trips: %d ways tried on their true courses."):format(tried))
else
    print("Relief trips: no Data.lua and Living.lua here, so the true courses were not tried.")
end

-- Names ---------------------------------------------------------------------------
local now, language = 0, "enUS"
GetTime = function() return now end
GetLocale = function() return language end
CreateVector2D = function(u, v) return { x = u, y = v } end
Enum = { UIMapType = {} }
-- Three zones in a row, the middle one's name in the way of both; and Zephras Isle.
local ZONES = { [1] = { "Wide", 0, 0, 4000 }, [2] = { "Beside", 0, -500, 3000 }, [3] = { "Far", 0, -9000, 3000 }, [2521] = { "Isle", 5000, 5000, 3000 } }
C_Map = {
    GetMapInfo = function(id) return ZONES[id] and { name = ZONES[id][1] } end,
    GetWorldPosFromMapPos = function(id, at)
        local z = ZONES[id]
        if z then return 0, { x = z[2], y = z[3] + (0.5 - at.x) * z[4] } end
    end,
    GetMapChildrenInfo = function(id) return id == 1414 and { { mapID = 1 }, { mapID = 2 }, { mapID = 3 } } or {} end,
}
local function Names(names)
    local made = {}
    local function Region(kind)
        local r = { kind = kind, shown = true }
        made[#made + 1] = r
        return setmetatable(r, { __index = function(_, key)
            if key == "Show" then return function(s) s.shown = true end end
            if key == "Hide" then return function(s) s.shown = false end end
            if key == "SetAlpha" then return function(s, v) s.alpha = v end end
            if key == "SetText" then return function(s, v) s.text = v end end
            if key == "SetTexture" then return function(s, v) s.file = v end end
            if key == "SetSize" then return function(s, w, h) s.w, s.h = w, h end end
            if key == "SetPoint" then return function(s, _, _, _, x, y) s.x, s.y = x, y end end
            if key == "GetStringWidth" then return function(s) return #s.text * 7 end end
            return key ~= "text" and key ~= "x" and function() end or nil
        end })
    end
    local parent = {
        CreateTexture = function() return Region("texture") end, CreateFontString = function() return Region("text") end,
        GetWidth = function() return 1000 end, GetHeight = function() return 700 end,
    }
    SmoothMapAssets = { names = names }
    local own = { Relief = { ToPicture = function(_, _, x, y) return -y, -x end } }
    assert(loadfile("RoadToSixty/ReliefNames.lua"))("RoadToSixty", own)
    local zoom = 1
    own.ReliefNames:Create(parent, function(x, y) return x, y end, function(x, y) return 500 + x * zoom / 10, -(350 + y * zoom / 10) end)
    return {
        made = made,
        At = function(z)
            zoom = z
            for _ = 1, 30 do        -- (long enough for one to come in and slide)
                now = now + 0.05
                own.ReliefNames:Update(z, z / 10, 1)
            end
            local shown = {}
            for _, r in ipairs(made) do if r.shown and (r.alpha or 0) > 0.01 then shown[#shown + 1] = r end end
            return shown
        end,
    }
end
local function pic(n) return { n / 10, n / 10 + 0.05, 0, 0.02, 6, 1.5, 5 } end
local lettered = Names({
    lands = { { 0, 0, 30, 1.1, pic(1), pic(2) } }, seas = { { 3000, 0, 20, 1.1, pic(3) } },
    zones = { [1] = pic(4), [2] = pic(5), [2521] = pic(7) },
})
local texts = 0
for _, r in ipairs(lettered.made) do if r.kind == "text" and r.text == "Far" then texts = texts + 1 end end
check(texts == 1, "a zone without a picture has its name as text")
check(#lettered.At(1) == 3, "from far off, the land's two lines and the sea's: " .. #lettered.At(1))
local zoomed = lettered.At(3)
check(#zoomed == 2, "nearer, the zones in view: " .. #zoomed)
if #zoomed == 2 then
    local p, q = zoomed[1], zoomed[2]
    check(math.abs(p.x - q.x) > (p.w + q.w) / 2 * 0.8 or math.abs(p.y - q.y) > 13, "and one moved aside for the other")
    check(p.kind == "texture" and p.file:find("Living\\names", 1, true), "as pictures")
end
check(#lettered.At(1) == 3, "and back")
language = "deDE"
local plain = Names({ lands = { { 0, 0, 30, 1.1, pic(1) } }, seas = {}, zones = { [1] = pic(4) } })
local text = plain.At(1)
check(#text >= 1 and text[1].kind == "text", "in another language, the client's own names from the start, as text")
language = "enUS"
check(Names(nil).At(3)[1].kind == "text", "and with assets that have no names")

-- Quarters -------------------------------------------------------------------------
-- Two whose boxes cover the same ground, and a city without an outline.
local cursor, sized = { 400, 50 }, {}
---@type any
local laid
local more, drawn = false, 0
GetCursorPosition = function() return cursor[1], -cursor[2] end
GetPhysicalScreenSize = function() return 1366, 768 end
local function Frame()
    return setmetatable({ GetEffectiveScale = function() return 1 end, GetLeft = function() return 0 end, GetTop = function() return 0 end,
        GetFrameLevel = function() return 1 end, GetScale = function() return 1 end, SetTexture = function(_, file) sized[#sized + 1] = file end,
        SetScript = function(_, _, fn) Tick = fn end }, { __index = function(t) return function() return t end end })
end
CreateFrame = Frame
local levels = { [7] = { col = 0, rows = { [0] = "#" } } }
SmoothMapAssets = {
    cities = { { name = "left", x = 0, y = 0, w = 100, h = 100, levels = levels }, { name = "right", x = 0, y = 0, w = 100, h = 100, levels = levels },
        { name = "town", x = 200, y = 0, w = 100, h = 100, levels = levels } },
    places = { { id = "left", line = { 0, 0, 50, 0, 50, 100, 0, 100 } }, { id = "right", line = { 50, 0, 100, 0, 100, 100, 50, 100 } }, { id = "cave" } },
}
local own = { db = { terrain = true }, Forever = true, SafeShow = function(fn, ...) fn(...) end }
own.Relief = { maps = {}, width = 1000, height = 700, size = 512, gutter = 2, cities = SmoothMapAssets.cities, levels = {},
    SeaFile = function() return "sea" end, LevelsFor = function() return 4 end, Scale = function() return 1 end,
    CityLevel = function() return 7 end, File = function(_, _, _, _, city) return city.name, 0, 1 end,
    ForTextures = function(_, _, _, _, _, _, fn, city) if city then fn(0, 0, 0, 0, 1, 1) end end }
own.Water = { PAST = 0.1, Create = function(_, frame) return frame end, Update = function(_, ...) laid = { ... } end, More = function() return more end,
    Draw = function() drawn = drawn + 1 end }
own.Whirl = { Create = function() end, Update = function() end, Draw = function() end }
own.ReliefTrips, own.ReliefNames = { Use = function() end }, { Create = function() end, Update = function() end, Step = function() end }
assert(loadfile("RoadToSixty/ReliefMap.lua"))("RoadToSixty", own)
own.ReliefMap.SHIPS = true
check(own.ReliefMap:Begin({ W = 1000, H = 700, toContent = {} }, Frame()), "the map begins")
own.ReliefMap:Update(0, 0, 500, 350)
local function Points(x, y)
    cursor = { x, y }
    sized = {}
    for _ = 1, 10 do Tick(nil, 0.1) end
    return table.concat(sized, " ")
end
-- The water: for the view with a little round it, in picture units; each frame it moves, and is laid out again only when some
-- of it is still to come.
local s = 1000 / own.Relief.width
check(near(laid[1], -50 / s, 1e-6) and near(laid[3], 550 / s, 1e-6) and near(laid[5], 1 / s, 0.8), "the water is laid out for the view: " .. table.concat(laid, " "))
laid, drawn = nil, 0
Tick(nil, 0.1)
check(drawn == 1 and laid == nil, "it moves each frame")
more = true
Tick(nil, 0.1)
check(laid ~= nil, "and what was put off is laid out in the next")
more = false
check(Points(25, 50) == "left", "a quarter opens inside its outline")
check(Points(75, 50) == "right", "and the next in its own, though their boxes are one")
check(Points(250, 50) == "town", "a city without an outline by its box")
check(Points(400, 50) == "", "and none beside them")

if failures > 0 then os.exit(1) end
print("Relief trips test passed.")
