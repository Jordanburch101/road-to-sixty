-- Which place a character is in, and on which of its floors, from made-up places: luajit tests/places_test.lua
local ns = { Relief = { maps = { [0] = { dx = 28, dy = -14 } }, cities = {} } }
local LAND = 100
function ns.Relief:Height() return LAND end
function ns.Relief:ToPicture(_, x, y, height)
    return (32 - y / (1600 / 3) + 28 + 17) * 512, (32 - x / (1600 / 3) - 14 + 6) * 512 * 0.8192 - (height or LAND) * 0.5507
end
local indoors
local clock = 0
GetTime = function() return clock end
IsIndoors = function() return indoors end
for _, file in ipairs({ "PaintedMap/Layers", "Places" }) do assert(loadfile("SmoothMap/" .. file .. ".lua"))("SmoothMap", ns) end
local Places = ns.Places

-- As places.py writes floors: how many cells on from the last, and the height in half yards over the lowest.
local CHARS = {}
for c = 32, 126 do if c ~= 34 and c ~= 92 then CHARS[#CHARS + 1] = string.char(c) end end
local function Text(floors)
    local out, last = {}, 0
    for _, f in ipairs(floors) do
        local on = f[1] - last
        while on >= 92 do
            out[#out + 1], on = CHARS[93], on - 92
        end
        out[#out + 1] = CHARS[on + 1] .. CHARS[math.floor(f[2] * 2 / 93) + 1] .. CHARS[f[2] * 2 % 93 + 1]
        last = f[1]
    end
    return table.concat(out)
end
-- A tunnel along a row of 200 cells, at 20 yards over the lowest (10), with another floor 40 yards over that from cell 100 on.
local COL, ROW = 9600, 3000
local floors = {}
for i = 0, 199 do
    floors[#floors + 1] = { i, 20 }
    if i >= 100 then floors[#floors + 1] = { i, 60 } end
end
local tunnel = { id = "1", x = 0, y = 0, w = 1, h = 1, cell = 64, sheet = { 0, 0, 1, 0, 1 }, floors = { COL, ROW, 200, 1, 10, Text(floors) } }
local far = { id = "2", x = 10, y = 0, w = 40, h = 40, cell = 64, sheet = { 0, 0, 1, 0, 1 } }
local beside = { id = "3", x = 40, y = 0, w = 40, h = 40, cell = 64, sheet = { 0, 0, 1, 0, 1 } }
local town = { id = "town", x = 0, y = 0, w = 1, h = 1, cell = 128, sheet = { 0, 0, 1, 0, 1 }, town = 1453 }
Places:Use({ steps = 14, rooms = 14, gutter = 2, tunnel, far, beside, town }, {})

local function check(ok, what) if not ok then error(what, 2) end end
-- (the middle of a cell, in the world)
local function In(cell, down)
    local yards = 1600 / 3
    return (32 - (ROW + (down or 0) + 0.5) / 128 - 14 + 6) * yards, (32 - (COL + cell + 0.5) / 128 + 28 + 17) * yards
end
local function At(cell, down)
    local x, y = In(cell, down)
    return Places:Within(1429, 0, x, y)
end
indoors = false
check(At(50) == nil, "on the hill over it one is not in it")
indoors = true
local place, height = At(50)
check(place == tunnel and height == 30, "in it, on its floor")
check(select(2, At(120)) == 30, "further in it stays on the floor it was on")
check(At(50, 5) == nil, "beside it, in some house")
check(select(2, At(120)) == 70, "gone in where two floors are, the one nearest to the land")
check(select(2, At(50)) == 30 and select(2, At(51, 1)) == 30, "a cell beside its floor counts as on it")
At(50)
local x, y = In(60)
check(Places:Floor(0, x, y) == 30, "what is marked in the cave one is in lies on its floor")
check(Places:Floor(0, In(60, 9)) == nil, "and what is beside it on the land")
indoors = false
check(At(50) == tunnel, "a corner of it that counts as outdoors: for a moment one is still in it")
clock = 5
At(50)
check(Places:Floor(0, x, y) == nil, "from outside all of it lies on the land")
indoors = true
At(50)
check(Places:Within(1453, 0, 0, 0) == town, "in a city by the game's own map")
check(Places:Floor(0, x, y) == nil, "and out of the cave one was in before")
check(Places:At(20, 20) == far and Places:At(47, 20) == beside and Places:At(48, 20) == beside and Places:At(41, 20) == far, "of two places the one whose middle is nearer")
check(Places:At(300, 300) == nil, "no place there")
print("places: all right")
