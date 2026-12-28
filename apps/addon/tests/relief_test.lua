-- Offline test of the journey map on the relief: that it takes the usual map's place where it should, and nowhere else
-- (ReliefMap.lua, and Map.lua's SetupWorld and merge cache). What it shares with Smooth Map is tested in
-- packages/painted-map. Run with LuaJIT from apps/addon: luajit tests/relief_test.lua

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
local frames                    -- those made for a map, in order; the painted map's own is the first
CreateFrame = function()
    local frame = setmetatable({ GetFrameLevel = function() return 1 end }, getmetatable(still))
    frame.Hide = function() frame.hidden = true end
    frame.SetShown = function(_, on) frame.hidden = not on end
    frames[#frames + 1] = frame
    return frame
end
CreateVector2D = function(u, v) return { x = u, y = v } end
GetLocale = function() return "enUS" end
Enum = { UIMapType = {} }

-- Sets the map up with the assets' table given (nil: not installed).
local function Map(assets, terrain, forever, broken, cosmic)
    local T = { state = { toContent = {}, artLayers = { setmetatable({ GetFrameLevel = still.GetFrameLevel, SetShown = function(self, on) self.shown = on end }, getmetatable(still)) } }, ns = { Command = function() end, errors = 0 } }
    local ns = T.ns
    ns.view, ns.Forever, ns.db = { journeyId = "Player-1:1" }, forever, { terrain = terrain }
    ns.Cosmic = { Available = function() return cosmic end, Add = function(_, _, _, _, m)
        m.state.area, m.state.minZoom = { -1, -2, 300, 200 }, 0.34
    end }
    ns.Gaps = { Mask = function() end }
    ns.Islands = { Add = function() end }
    ns.Range = { IsAll = function() return true end }
    ns.Now = function() return 1 end
    ns.SafeShow = function(fn, ...) if not pcall(fn, ...) then ns.errors = ns.errors + 1 end end
    SmoothMapAssets, T.loads, frames = nil, 0, {}
    T.frames = frames
    C_AddOns = { LoadAddOn = function()
        T.loads = T.loads + 1
        SmoothMapAssets = assets
        return assets ~= nil, assets == nil and "MISSING" or nil
    end }
    for _, file in ipairs({ "PaintedMap/Relief", "PaintedMap/Layers", "PaintedMap/Lies", "PaintedMap/Water", "PaintedMap/Sky", "PaintedMap/Ground", "ReliefTrips", "ReliefMap" }) do assert(loadfile("RoadToSixty/" .. file .. ".lua"))("RoadToSixty", ns) end
    if broken then ns.Water.Create = function() error("a fault") end end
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

-- Terrain off and on again while the map is open.
check(not T.state.artLayers[1].shown and not T.frames[1].hidden, "the usual art is hidden under the relief")
local painted, made = T.state.toContent, #T.frames
T.ns.db.terrain = false
T.Setup(still)
check(T.art and not T.ns.ReliefMap.on and T.state.toContent ~= painted and T.state.artLayers[1].shown and T.frames[1].hidden,
    "with terrain off, the world map's art takes its place")
check(T.Cache()[1] == nil, "its merged lines are its own")
T.Cache()[1] = "flat"
local flat = T.state.toContent
T.art, T.ns.db.terrain = nil, true
T.Setup(still)
check(T.ns.ReliefMap.on and T.state.toContent == painted and #T.frames == made and T.loads == 1, "and back, with nothing set up again")
check(T.Cache()[1] == "relief", "the relief's merged lines are still there")
T.ns.db.terrain = false
T.Setup(still)
check(T.state.toContent == flat and not T.art and T.Cache()[1] == "flat", "and so the other way")

for name, plain in pairs({
    ["without the assets"] = Map(nil, true, true),
    ["with assets of another form"] = Map({ format = 2, maps = {} }, true, true),
    ["with terrain off"] = Map(small, false, true),
    ["on another client"] = Map(small, true, false),
    ["after a fault in the relief"] = Map(small, true, true, true),
}) do
    check(plain.art and not plain.ns.ReliefMap.on and next(plain.state.toContent) == nil, name .. ", the map is the usual one")
    check(not plain.frames[1] or plain.frames[1].hidden, name .. ", nothing of the relief shows")
    check(plain.Cache()[1] ~= "relief", name .. ", its merged lines are not the relief's")
end
-- A change in the settings goes through all of this again: the Anniversary realms' view, which the Cosmic map has made
-- larger, stays as it is.
local cosmic = Map(nil, true, false, nil, true)
check(cosmic.state.minZoom == 0.34 and cosmic.state.area[1] == -1, "the Cosmic map's view, as the map is first set up")
cosmic.Setup(still)
check(cosmic.state.minZoom == 0.34 and cosmic.state.area[1] == -1, "and after a change in the settings")

local off = Map(small, false, true)
check(off.loads == 0, "with terrain off, the assets are not loaded")
RoadToSixtyCache.merged["Player-1:1|1|1rabc"] = { levels = { "relief" }, at = 1 }
RoadToSixtyCache.merged["Player-1:1|1|0"] = { levels = { "old" }, at = 1 }
off.Cache()
check(RoadToSixtyCache.merged["Player-1:1|1|1rabc"] and not RoadToSixtyCache.merged["Player-1:1|1|0"],
    "lines merged on the relief outlive a session without it, those of an older version don't")

if failures > 0 then os.exit(1) end
print("Relief test passed.")
