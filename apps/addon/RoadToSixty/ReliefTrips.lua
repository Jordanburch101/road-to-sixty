local _, ns = ...

-- Trips across the sea on the relief map (ReliefMap.lua): what Routes.lua's
-- ns.BoatTrip and ns.SeaLane are for the usual map, whose courses are drawn
-- for that map's art.
--
-- A boat or zeppelin follows its own course, which Smooth Map Assets holds
-- for every one of them: SmoothMapAssets.living.fleet = { [the game's number
-- for the path] = { boat = true or false, stops = { the points it stops at },
-- points = "x,y;x,y;..." } }, a closed round in places of the picture, a
-- zeppelin's as high up as it flies.
--
-- No game calls, so tests/relieftrips_test.lua can run it.

local Trips = {}
ns.ReliefTrips = Trips

local NEAR_STOP = 700           -- picture units (about yards) a course may stop from the dock and still be the dock's
local OFF_COURSE = 900          -- and a trip's end lie from its course
local JOINS = 500               -- over which a trip's own end runs into its course

local courses                   -- { { x = {}, y = {}, stops = {} }, ... } on the map
local scale

-- fleet: the assets' table, or nil for assets without one; a picture place
-- lies at x * by, top + y * by on the map.
function Trips:Use(fleet, by, top)
    courses, scale = {}, by
    for id, path in pairs(fleet or {}) do
        local course = { id = id, x = {}, y = {}, stops = path.stops }
        for x, y in path.points:gmatch("(-?%d+),(-?%d+)") do
            course.x[#course.x + 1], course.y[#course.y + 1] = x * by, top + y * by
        end
        courses[#courses + 1] = course
    end
    -- (pairs keeps no order, and two courses may serve a trip as well)
    table.sort(courses, function(a, b) return a.id < b.id end)
end

local function Apart(x1, y1, x2, y2) return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2) end

-- The points of the course that goes from one pier to the other, in its
-- order, or nil. Of those that do, the one that stops nearest to both, and
-- the shorter way round of one that stops at a town twice.
local function Leg(from, to)
    local best, least
    for _, course in ipairs(courses) do
        local n = #course.x
        for _, i in ipairs(course.stops) do
            local d1 = Apart(course.x[i], course.y[i], from[1], from[2]) / scale
            for _, j in ipairs(course.stops) do
                local d2 = Apart(course.x[j], course.y[j], to[1], to[2]) / scale
                if i ~= j and d1 < NEAR_STOP and d2 < NEAR_STOP then
                    local cost = d1 + d2 + (j - i) % n / 10
                    if not least or cost < least then best, least = { course, i, (j - i) % n }, cost end
                end
            end
        end
    end
    if not best then return end
    local course, first, steps = unpack(best)
    local n, leg = #course.x, {}
    for k = 0, steps do
        local p = (first - 1 + k) % n + 1
        leg[k + 1] = { course.x[p], course.y[p] }
    end
    return leg
end

-- Where a leg passes nearest to a place, among its points first to last: how
-- far along in points and parts of one, and how far off it is.
local function Nearest(leg, place, first, last)
    local best, least = first, math.huge
    for i = first, last - 1 do
        local a, b = leg[i], leg[i + 1]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local long = dx * dx + dy * dy
        local f = long > 0 and math.max(0, math.min(1, ((place[1] - a[1]) * dx + (place[2] - a[2]) * dy) / long)) or 0
        local d = Apart(a[1] + dx * f, a[2] + dy * f, place[1], place[2])
        if d < least then best, least = i + f, d end
    end
    return best, least
end

local function At(leg, k)
    local i = math.min(math.floor(k), #leg - 1)
    local a, b, f = leg[i], leg[i + 1], k - i
    return a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f
end

local function Box(curve)
    local box = { math.huge, math.huge, -math.huge, -math.huge }
    for _, p in ipairs(curve) do
        box[1], box[2] = math.min(box[1], p[1]), math.min(box[2], p[2])
        box[3], box[4] = math.max(box[3], p[1]), math.max(box[4], p[2])
    end
    return box
end

-- As ns.BoatTrip, whose parameters and answer it has: a trip from a to b,
-- drawn along the boat's course from where tracking stopped to where it
-- started again. The recorded ends lie a little off it (a zeppelin's on the
-- ground under it), so near each the line leans over to it. Without a course
-- there is no curve, and the map draws its usual arc.
function Trips.Boat(_, _, a, b, pierA, pierB)
    local trip = { a[1], a[2], b[1], b[2] }
    local leg = courses and Leg(pierA, pierB)
    if not leg or #leg < 3 then return trip end
    local middle = math.floor(#leg / 2) + 1
    local from, offA = Nearest(leg, a, 1, middle)
    local to, offB = Nearest(leg, b, middle, #leg)
    if math.max(offA, offB) / scale > OFF_COURSE or to <= from then return trip end

    local points = { from }
    for k = math.floor(from) + 1, math.ceil(to) - 1 do points[#points + 1] = k end
    points[#points + 1] = to
    local curve, along = {}, 0
    for i, k in ipairs(points) do
        local x, y = At(leg, k)
        local last = curve[i - 1]
        if last then along = along + Apart(x, y, last[1], last[2]) end
        curve[i] = { x, y, along }
    end
    -- What each end is off by, fading out along the course.
    local ax, ay, bx, by = a[1] - curve[1][1], a[2] - curve[1][2], b[1] - curve[#curve][1], b[2] - curve[#curve][2]
    local joins = math.min(JOINS * scale, along / 2)
    local function Share(d)
        local f = math.max(0, 1 - d / joins)
        return f * f * (3 - 2 * f)
    end
    local whole = along
    along = 0
    for i, p in ipairs(curve) do
        local s1, s2 = Share(p[3]), Share(whole - p[3])
        p[1], p[2] = p[1] + ax * s1 + bx * s2, p[2] + ay * s1 + by * s2
        local last = curve[i - 1]
        if last then along = along + Apart(p[1], p[2], last[1], last[2]) end
        p[3] = along
    end
    trip.curve, trip.box = curve, Box(curve)
    -- Dots are counted from the course's middle, so they lie on the same spots for each trip along it.
    trip.anchor = ns.CurveDistance(curve, leg[middle][1], leg[middle][2])
    return trip
end
