-- Offline test of the relief map's shared code (Relief.lua): where a game position lands on the
-- picture, the height lookup, and which textures a view needs. Run with
-- LuaJIT from apps/addon: luajit tests/relief_test.lua
--
-- The real table is not in the repo, so the first part uses a small one made
-- here. Where build.py has made the real one, known places are held
-- against the same places worked out in Python from the game's full heights.

local DATA = "../smooth-map-assets/SmoothMapAssets/Data.lua"

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end
local function near(a, b, slack)
    return a and math.abs(a - b) <= slack
end

local YARDS = 1600 / 3

-- A height as build.py packs it.
local chars = {}
for c = 32, 126 do
    if c ~= 34 and c ~= 92 then chars[#chars + 1] = string.char(c) end
end
local function pack(v)
    return chars[math.floor(v / 93) + 1] .. chars[v % 93 + 1]
end

-- One game tile, col 32 row 32 (world x and y from 0 to -533), rising from
-- 0 in its north-west corner by 100 yards to the east and 200 to the south;
-- and the tile east of it, level with its edge in the north.
local function ramp(fn)
    local out = {}
    for j = 0, 4 do
        for i = 0, 4 do out[#out + 1] = pack(fn(i / 4, j / 4) + 400) end
    end
    return table.concat(out)
end
SmoothMapAssets = {
    format = 1, width = 46592, height = 23906, size = 512, gutter = 2, samples = 4, step = 1, lowest = -400,
    levels = {
        [6] = { rows = { [0] = "#.#" } },
        [7] = { rows = { [0] = "##.##", [1] = "...#." } },
        [8] = { part = true, rows = { [2] = ".....#" } },
    },
    maps = {
        [0] = { dx = 28, dy = -14, sea = 0, heights = {
            ["32_32"] = ramp(function(u, v) return 100 * u + 200 * v end),
            ["33_32"] = ramp(function(_, v) return 100 + 200 * v end) } },
        [2991] = { dx = 10, dy = -10, sea = 250, heights = {} },
    },
}
local function Load()
    local ns = {}
    assert(loadfile("RoadToSixty/Relief.lua"))("RoadToSixty", ns)
    return ns.Relief
end
local R = Load()
check(not R:Use(nil) and not R:Use({ format = 2, maps = {} }) and R.maps == nil, "no table, or one of another form, is refused")
check(R:Use(SmoothMapAssets), "the assets' table is taken")

check(near(R:Height(0, 0, 0), 0, 1e-6), "a tile's north-west corner")
check(near(R:Height(0, -YARDS / 2, -YARDS / 2), 150, 1e-6), "a tile's middle")
check(near(R:Height(0, -YARDS * 0.3, -YARDS * 0.9), 150, 1e-6), "between samples")
check(near(R:Height(0, -YARDS / 4, -YARDS + 0.001), R:Height(0, -YARDS / 4, -YARDS - 0.001), 0.01), "no step where tiles meet")
check(R:Height(0, 5000, 5000) == 0 and R:Height(2991, 0, 0) == 250, "sea where there is no tile")
check(R:Height(530, 0, 0) == nil and R:ToPicture(530, 0, 0) == nil, "no place for a map it doesn't hold")

local x, y, h = R:ToPicture(0, 0, 0)
check(x == (32 + 28 + 17) * 512 and near(y, (32 - 14 + 6) * 512 * math.cos(math.rad(35)), 1e-6) and near(h, 0, 1e-6),
    "a place at sea level")
local _, low = R:ToPicture(0, 0, 0, 0)
local _, high = R:ToPicture(0, 0, 0, 100)
check(near(low - high, 100 * math.sin(math.rad(35)) * 512 / YARDS, 1e-6), "high ground is drawn further up")

-- A flight north to south, then a lower one beside it.
R.maps[0].flights = { "1000,0,300;0,0,500", "1000,150,100;0,150,100" }
check(near(R:FlightHeight(0, 500, 10), 400, 1e-6), "a flight's height between two of its points")
check(near(R:FlightHeight(0, 500, 140), 100, 1e-6), "the nearer flight's")
check(R:FlightHeight(0, 500, 600) == nil and R:FlightHeight(2991, 0, 0) == nil, "none far from any flight")

-- An open city, two textures wide at level 7, one missing below.
local city = { name = "town", x = 3100, y = 0, w = 1500, h = 1500, levels = {
    [7] = { col = 3, rows = { [0] = "##", [1] = ".#" } }, [9] = { col = 12, rows = {} } } }
R.cities = { city }
check(R:CityAt(3200, 100) == city and R:CityAt(3000, 100) == nil, "the city a place is in")
check(R:CityLevel(city, 4) == 7 and R:CityLevel(city, 0.1) == 9, "its level for a zoom")
local parts = {}
R:ForTextures(7, city.x, city.y, city.x + city.w, city.y + city.h, function(col, row) parts[#parts + 1] = col .. "_" .. row end, city)
check(table.concat(parts, " ") == "3_0 4_0 4_1", "its textures: " .. table.concat(parts, " "))
check(R:File(7, 3, 0, city) == "Interface\\AddOns\\SmoothMapAssets\\Tiles\\open\\town\\7\\3_0", "a city texture's file")

local function Levels(perPixel)
    local whole, part = R:LevelsFor(perPixel)
    return tostring(whole) .. "/" .. tostring(part)
end
check(Levels(16) == "6/nil", "far out, the coarsest level: " .. Levels(16))
check(Levels(4) == "6/nil", "its pixels as big as the screen's: " .. Levels(4))
check(Levels(2) == "7/nil", "closer, the next: " .. Levels(2))
check(Levels(1) == "7/8" and Levels(0.1) == "7/8", "closest, the sharp places over the world's: " .. Levels(0.1))

local got = {}
R:ForTextures(7, 1000, 0, 4000, 1500, function(col, row, left, top, right, bottom)
    got[#got + 1] = ("%d_%d %d %d %d %d"):format(col, row, left, top, right, bottom)
end)
check(table.concat(got, ", ") == "0_0 0 0 1016 1016, 1_0 1016 0 2032 1016, 3_0 3048 0 4064 1016, 3_1 3048 1016 4064 2032",
    "textures in a view: " .. table.concat(got, ", "))
local count = 0
R:ForTextures(7, -5000, -5000, -10, 90000, function() count = count + 1 end)
check(count == 0, "none beyond the picture")
local file, from, to = R:File(7, 3, 1)
check(file == "Interface\\AddOns\\SmoothMapAssets\\Tiles\\7\\3_1" and from == 2 / 512 and to == 510 / 512, "a texture's file")

-- name, map, world x, y, then from Python: height, picture x, y
-- (build.py ... places). In a city that is one great building, the height
-- is its flight master's (TaxiNodes), but for Orgrimmar's, who stands on a
-- tower: the street under it.
local PLACES = {
    { "Goldshire", 0, -9464, 62, 55.9, 39364.5, 17477.3 },
    { "Stormwind", 0, -8833, 479, 109.6, 38964.2, 16951.5 },
    { "Sentinel Hill", 0, -10629, 1037, 34.0, 38428.5, 18405.5 },
    { "Booty Bay", 0, -14272, 300, 31.0, 39136.0, 21272.0 },
    { "Light's Hope Chapel", 0, 2271, -5341, 87.1, 44551.4, 8231.9 },
    { "Ironforge", 0, -4822, -1155, 502.2, 40532.8, 13581.2 },
    { "Undercity", 0, 1569, 268, -43.1, 39166.7, 8855.8 },
    { "Crossroads", 1, -442, -2596, 96.1, 18876.2, 14135.1 },
    { "Thunder Bluff", 1, -1197, 30, 128.0, 16355.2, 14711.2 },
    { "Orgrimmar", 1, 1678, -4316, 23.7, 20527.4, 12507.8 },
    { "Rut'theran Village", 1, 8644, 841, 15.3, 15576.6, 7034.5 },
    { "Darnassus", 1, 9947, 2557, 1316.3, 13929.3, 5293.4 },
    { "Everlook", 1, 6799, -4742, 701.5, 20936.3, 8107.5 },
    { "Gadgetzan", 1, -7224, -3735, 8.4, 19969.6, 19516.6 },
    { "Zephras Isle, middle", 2991, 2650, 1000, 734.6, 29248.0, 9255.0 },
    { "Zephras Isle, south", 2991, 2000, 1200, 619.0, 29056.0, 9829.8 },
    { "the open sea", 0, -9000, 6000, 0.0, 33664.0, 17143.2 },
}
local data = loadfile(DATA)
if data then
    data()
    R = Load()
    check(R:Use(SmoothMapAssets), "the built table is of the form Relief.lua reads")
    local worst = 0
    for _, p in ipairs(PLACES) do
        local px, py, height = R:ToPicture(p[2], p[3], p[4])
        worst = math.max(worst, math.abs(height - p[5]))
        check(near(px, p[6], 0.1) and near(height, p[5], 6) and near(py, p[7], 6),
            ("%s lands at %.1f, %.1f (%.1f yards up), Python has %.1f, %.1f (%.1f)"):format(
                p[1], px, py, height, p[6], p[7], p[5]))
    end
    print(("Relief: %d places within %.1f yards of the full heights."):format(#PLACES, worst))
else
    print("Relief: no Data.lua here, so the known places were not checked.")
end

-- The journey map: the real Map.lua's SetupWorld and merge cache. With the
-- assets there and terrain on, every map is placed on the relief at the
-- world map's width and nothing else is set up; in every other case, a
-- fault in the relief included, the map is set up as it always was.
local mapFile = assert(io.open("RoadToSixty/Map.lua", "rb"))
local source = mapFile:read("*a"):gsub("\r\n", "\n")
mapFile:close()
local function Slice(first, last)
    local from = assert(source:find(first, 1, true), first)
    return source:sub(from, assert(source:find(last, from, true), last) - 1)
end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
C_Map = { GetMapArtLayers = function() return { { layerWidth = 100, layerHeight = 80 } } end, GetMapRectOnMap = function() end,
    GetMapChildrenInfo = function() end, GetMapInfo = function() end, GetWorldPosFromMapPos = function() end }
local still = setmetatable({ GetFrameLevel = function() return 1 end }, { __index = function(t) return function() return t end end })
CreateFrame = function() return still end
CreateVector2D = function(u, v) return { x = u, y = v } end
GetLocale = function() return "enUS" end
Enum = { UIMapType = {} }

-- Sets the map up with the assets' table given (nil: not installed).
local function Map(assets, terrain, forever, broken)
    local T = { state = { toContent = {} }, ns = { Command = function() end, errors = 0 } }
    local ns = T.ns
    ns.view, ns.Forever, ns.db = { journeyId = "Player-1:1" }, forever, { terrain = terrain }
    ns.Cosmic = { Available = function() end }
    ns.Islands = { Add = function() end }
    ns.Range = { IsAll = function() return true end }
    ns.Now = function() return 1 end
    ns.SafeShow = function(fn, ...) if not pcall(fn, ...) then ns.errors = ns.errors + 1 end end
    SmoothMapAssets, T.loads = nil, 0
    C_AddOns = { LoadAddOn = function()
        T.loads = T.loads + 1
        SmoothMapAssets = assets
        return assets ~= nil, assets == nil and "MISSING" or nil
    end }
    C_Map.GetMapInfo = function() if broken then error("a fault") end end
    C_Map.GetMapChildrenInfo = function() return broken and { { mapID = 1 } } or {} end
    for _, file in ipairs({ "Relief", "ReliefTrips", "ReliefNames", "Lies", "Water", "Whirl", "ReliefMap" }) do assert(loadfile("RoadToSixty/" .. file .. ".lua"))("RoadToSixty", ns) end
    if assets then ns.Relief.ToPicture = function(_, mapID, px, py) return px + mapID, py end end
    T.Setup, T.Cache = assert(loadstring([[
local T = ...
local state, ns, DETAIL = T.state, T.ns, { MERGE = 1, MERGE_VERSION = 1 }
local function FindWorldMap() return 947 end
local function AddArt() T.art = true end
local function MapTransform() end
]] .. Slice("local function SetupWorld(worldLayer)", "-- Journey data ---") ..
        Slice("DETAIL.Cache = function()", "DETAIL.Merge = function()") .. "\nreturn SetupWorld, DETAIL.Cache"))(T)
    T.ok = T.Setup(still)
    return T
end
local small = { format = 1, made = "abc", width = 1000, height = 500, maps = { [0] = {}, [1] = {} } }

local T = Map(small, true, true)
check(T.ok == true and T.ns.ReliefMap.on and not T.art, "the relief takes the place of the world map's art")
local cx, cy = T.state.toContent[1](499, 250)
check(near(cx, 50, 1e-9) and near(cy, 40, 1e-9), "the picture's middle is the map's: " .. cx .. ", " .. cy)
RoadToSixtyCache = nil
T.Cache()[1] = "relief"
check(T.Cache()[1] == "relief", "lines merged on the relief are kept")

for name, plain in pairs({
    ["without the assets"] = Map(nil, true, true),
    ["with assets of another form"] = Map({ format = 2, maps = {} }, true, true),
    ["with terrain off"] = Map(small, false, true),
    ["on another client"] = Map(small, true, false),
    ["after a fault in the relief"] = Map(small, true, true, true),
}) do
    check(plain.art and not plain.ns.ReliefMap.on and next(plain.state.toContent) == nil, name .. ", the map is the usual one")
    check(plain.Cache()[1] == nil, name .. ", its merged lines are not the relief's")
end
check(Map(small, false, true).loads == 0, "with terrain off, the assets are not loaded")

if failures > 0 then os.exit(1) end
print("Relief test passed.")
