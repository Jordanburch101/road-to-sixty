-- Timetable.lua against a made-up DockWatch: what it knows, only guesses, doesn't know, and an answer it can't be read by.
-- luajit tests/timetable_test.lua, from apps/smooth-map
local ns = {}
for _, name in ipairs({ "Crossings", "Timetable" }) do assert(loadfile("SmoothMap/" .. name .. ".lua"))("SmoothMap", ns) end
local T = ns.Timetable

-- Menethil Harbor and Theramore, its course made even: ten yards from each point to the next.
local function Route()
    local c = ns.Crossings[292]
    local r = { x = {}, far = {}, stops = { unpack(c.stops) }, names = { "Menethil Harbor", "Theramore" } }
    for i = 1, c.points + 1 do r.x[i], r.far[i] = 0, (i - 1) * 10 end
    r.long = c.points * 10
    T:Give(r, 292)
    return r
end
local function Near(a, b, what) assert(math.abs(a - b) < 0.05, ("%s: %s, not %s"):format(what, tostring(a), tostring(b))) end

local clock, ways = 1000, {}
DockWatchAPI = {
    IsReady = function() return true end,
    GetNextDeparture = function(way) return ways[way] end,
    GetDirection = function() return { period = 329.3 } end,
}
local AB, BA = "baradin-theramore:ab", "baradin-theramore:ba"
local function Says(way, departsIn, seen) ways[way] = { state = "scheduled", departsIn = departsIn, approximate = not seen, confirmedAt = seen } end

-- Known, by the leg seen last: the other's estimate, far off, counts for nothing.
local r = Route()
Says(AB, 200)
Says(BA, 50, 900)
T:Step({ r }, clock)
assert(r.live and not r.live.about, "a time that was seen is taken for an estimate")
Near(T:Leaves(r, 2, clock), 50, "leaves Theramore")
assert(T:Say(r, 83) == "1:23", T:Say(r, 83))
local far, at, to, share, left = T:Where(r, clock)
assert(at == 2 and to == 1 and share == 1 and far == r.far[r.stops[2]])
Near(left, 50, "seconds left at the pier")

-- How far along: at the pier, half way there, and as seen from the pier it goes to.
local leg, part = T:Trip(r, clock)
assert(leg == 2 and part == 0)
leg, part, left = T:Trip(r, clock + 50 + r.legs[2].trip / 2)
assert(leg == 2)
Near(part, 0.5, "half way")
Near(left, r.legs[2].trip / 2, "seconds left at sea")
local _, near = T:Leaves(r, 2, clock)
assert(near == 1, "it lies at the pier")
_, near = T:Leaves(r, 2, clock + 51)
assert(near < 0.01, "it has just left")
_, near = T:Leaves(r, 1, clock + 50 + r.legs[2].trip - 1)
assert(near > 0.98 and near < 1, "it is about to get there")
_, near = T:Leaves(r, 1, clock + 50 + r.legs[2].trip + 1)
assert(near == 1, "it has got there")

-- Once more, moved by a little: no leap, and right after a while. By much: at once.
clock = clock + 11
Says(BA, 44, 1000)
T:Step({ r }, clock)
Near(T:Leaves(r, 2, clock), 39, "just after a small change")
Near(T:Leaves(r, 2, clock + 30), 14, "long after a small change")
clock = clock + 11
Says(BA, 200, 1100)
T:Step({ r }, clock)
Near(T:Leaves(r, 2, clock), 200, "after a great change")

-- Not asked again before it is time.
Says(BA, 7, 1200)
T:Step({ r }, clock + 5)
Near(T:Leaves(r, 2, clock + 5), 195, "asked too early")

-- Only estimates.
r = Route()
Says(AB, 30)
Says(BA, 200)
T:Step({ r }, clock)
assert(r.live.about and T:Say(r, 5) == "about 0:05")

-- Not known (after a restart): by ours, also one that was known before.
ways = { [AB] = { state = "learning" }, [BA] = { state = "learning" } }
T:Step({ r }, clock + 20)
assert(r.live == nil and T:Leaves(r, 1, clock) == nil)
r = Route()
T:Step({ r }, clock)
assert(r.live == nil)
DockWatchAPI.IsReady = function() return false end
Says(AB, 30, 5)
r = Route()
T:Step({ r }, clock)
assert(r.live == nil, "asked before it was ready")
DockWatchAPI.IsReady = function() return true end

-- Another course than it was made for, or other stops: by ours.
local other = { x = {}, far = { 0 }, stops = { 1, 2 }, names = { "a", "b" }, long = 10 }
T:Give(other, 292)
assert(other.legs == nil)
T:Step({ other }, clock)
assert(other.live == nil)

-- One that answers in another way: by ours, for good, and no error.
r = Route()
T:Step({ r }, clock)
assert(r.live)
DockWatchAPI.GetDirection = function() error("gone") end
T:Step({ r }, clock + 50)
assert(T.broken and r.live == nil)
T:Step({ r }, clock + 100)
assert(r.live == nil)
print("Timetable test passed.")
