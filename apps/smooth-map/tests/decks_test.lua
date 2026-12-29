-- Who stands on a bridge and who under it, and which of the two a click means: luajit tests/decks_test.lua
local ns = { Relief = {} }
local clock, swims = 0, false
GetTime = function() return clock end
IsSwimming = function() return swims end
assert(loadfile("SmoothMap/Decks.lua"))("SmoothMap", ns)
local Decks = ns.Decks

local failed
local function check(ok, what)
    print((ok and "ok    " or "FAILED") .. "  " .. what)
    failed = failed or not ok
end

-- A canyon a hundred yards deep, north of row 4096 (x = 0) and south of row 4103 at the brim, with a bridge over it ten cells wide.
local CELL = 1600 / 3 / 128
local function X(row) return -(row - 4096 + 0.5) * CELL end
local y = X(4100)
function ns.Relief:Height(_, x)
    local row = 4096 - x / CELL
    return (row < 4096 or row >= 4104) and 100 or 0
end
local rows = {}
for row = 4096, 4103 do rows[row] = "10:7;4096:100,100,100,100,100,100,100,100,100,-3" end
ns.DECKS = { [1] = rows, [2991] = rows }

check(Decks:At(1, X(4100), y) == 100, "the bridge's height")
check(Decks:At(1, X(4090), y) == nil and Decks:At(1, X(4100), 900) == nil and Decks:At(0, X(4100), y) == nil, "none beside it, nor on another continent")
check(Decks:At(1, X(4100), -(4105 - 4096 + 0.5) * CELL) == -3, "a height under nought")

check(Decks:Stands(1, X(4100), y) == 100, "the map opened on the bridge")
Decks:Forget()
local function Walk(c, from, to, at)
    local on, off = 0, 0
    for row = from, to do
        clock = clock + 0.4
        if Decks:Stands(c, X(row), at) then on = on + 1 else off = off + 1 end
    end
    return on, off
end
local on, off = Walk(1, 4090, 4110, y)
check(on == 8 and off == 13, "walked over from the brim: on it all the way")
Decks:Forget()
-- along the canyon's floor, from beside the bridge to under it
clock = clock + 0.4
Decks:Stands(1, X(4100), X(4090))
clock = clock + 0.4
check(Decks:Stands(1, X(4100), y) == nil, "walked under it from the canyon's floor")
clock = clock + 60
check(Decks:Stands(1, X(4100), y) == 100, "a minute later nothing is known of that")
clock = clock + 0.4
Decks:Stands(1, X(4300), y - 500)
clock = clock + 0.4
check(Decks:Stands(1, X(4100), y) == 100, "nor when one was elsewhere a moment ago")
swims = true
check(Decks:Stands(1, X(4100), y) == nil, "swimming under it")
check(Decks:Stands(2991, X(4100), y) == 100, "on Zephras Isle always on it")
swims = false

-- Looked at from the south and above: a thing of height h drawn at a spot stands h * 0.7 further south than one of none.
local function Spot(row) return function(h) return X(row) - h * 0.7 end end
local function At(row, height) return Spot(row - height * 0.7 / CELL) end
check(Decks:Seen(1, At(4100, 100), y, 0) == 100, "a click on the bridge")
check(Decks:Seen(1, At(4100, 0), y, 0) == nil, "a click on the canyon's floor, seen past it")
check(Decks:Seen(0, At(4100, 100), y, 0) == nil, "a click where there are none")

if failed then os.exit(1) end
