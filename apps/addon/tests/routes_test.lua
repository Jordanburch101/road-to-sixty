-- Offline test of Routes.lua: docks, route names and sea courses. Run with
-- LuaJIT from the repo root: luajit tests/routes_test.lua

local failures = 0
local function check(ok, message)
    if not ok then
        failures = failures + 1
        print("FAIL: " .. message)
    end
end

local ns = {}
ns.Now = function() return time() end
assert(loadfile("RoadToSixty/Routes.lua"))("RoadToSixty", ns)

-- Docks: the nearest pier by continent, nothing far from any.
check(ns.DockName(0, -8540, 1460) == "Stormwind Harbor", "Stormwind Harbor by its pier")
check(ns.DockName(1, -8540, 1460) == nil, "no dock across the sea on the other continent")
check(ns.DockName(0, -6000, -3000) == nil, "no dock far from every pier")
check(ns.Dock(1, 6550, 940) == ns.Dock(1, 6540, 950), "one pier gives one dock table")
check(ns.BoatRoute(0, -8550, 1450, 1, 6547, 944) == "Stormwind Harbor to Auberdine", "route name")

-- Sea courses: either way round, in sailing order.
local out, back = ns.SeaCourse("Stormwind Harbor", "Auberdine"), ns.SeaCourse("Auberdine", "Stormwind Harbor")
check(out and back and #out == #back, "course both ways")
if out and back then
    check(out[1][1] == back[#back][1] and out[1][2] == back[#back][2], "the way back is the way out reversed")
    check(out[1][1] > out[#out][1], "out from Stormwind starts in the east")
end
check(ns.SeaCourse("Orgrimmar", "Undercity") == nil, "zeppelins have no sea course")

-- The curve runs from the first point to the last, through every waypoint,
-- with the distance along it growing.
local points = { { 0, 0 }, { 10, 0 }, { 10, 10 }, { 20, 10 } }
local curve = ns.CourseCurve(points)
check(curve[1][1] == 0 and curve[1][2] == 0 and curve[1][3] == 0, "curve starts at the first point")
local last = curve[#curve]
check(last[1] == 20 and last[2] == 10, "curve ends at the last point")
local through, growing = 0, true
for i, p in ipairs(curve) do
    for _, w in ipairs(points) do
        if math.abs(p[1] - w[1]) < 1e-9 and math.abs(p[2] - w[2]) < 1e-9 then
            through = through + 1
        end
    end
    if i > 1 and p[3] <= curve[i - 1][3] then growing = false end
end
check(through == #points, "curve passes through every waypoint")
check(growing, "distance along the curve grows")

-- Boat trips: each from its own ends, the same way round for one route, the
-- dots' anchor on the same spot out at sea both ways.
local W, H = 1002, 668
local sw, aub = ns.Dock(0, -8550, 1450), ns.Dock(1, 6547, 944)
local swPier, aubPier = { 0.6971 * W, 0.6191 * H }, { 0.1734 * W, 0.2767 * H }
local outward = ns.BoatTrip(sw, aub, { 0.6936 * W, 0.6170 * H }, { 0.1725 * W, 0.2704 * H }, swPier, aubPier, W, H)
local homeward = ns.BoatTrip(aub, sw, { 0.1593 * W, 0.2804 * H }, { 0.6995 * W, 0.6235 * H }, aubPier, swPier, W, H)
check(outward.curve and homeward.curve, "Stormwind Harbor and Auberdine have a sea course")
check(outward.flip ~= homeward.flip, "the trip back is drawn the same way round")
if outward.curve and homeward.curve then
    local function Near(p, x, y) return math.abs(p[1] - x) < 1e-6 and math.abs(p[2] - y) < 1e-6 end
    check(Near(outward.curve[1], outward[1], outward[2]) and Near(outward.curve[#outward.curve], outward[3], outward[4]),
        "a trip's curve runs between its own ends")
    local function At(trip)
        for i = 2, #trip.curve do
            local a, b = trip.curve[i - 1], trip.curve[i]
            if trip.anchor <= b[3] then
                local f = (trip.anchor - a[3]) / (b[3] - a[3])
                return a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f
            end
        end
    end
    local ox, oy = At(outward)
    local hx, hy = At(homeward)
    check(ox and hx and math.abs(ox - hx) < 1e-6 and math.abs(oy - hy) < 1e-6, "both ways anchor their dots on one spot")
end
check(ns.BoatTrip(ns.Dock(1, 1361, -4633), ns.Dock(0, 2063, 236), { 1, 1 }, { 2, 2 }, { 0, 0 }, { 3, 3 }, W, H).curve == nil,
    "zeppelins keep the arc")

-- BoatHeading: about 100 yards along the boat's own line, never past the pier.
local xs, ys = {}, {}
for i = 1, 10 do xs[i], ys[i] = i * 20, 0 end          -- sailing away from a pier at 0,0
local hx, hy = ns.BoatHeading(xs, ys, 10, -1, 0, 0)
check(hx == 100 and hy == 0, "departure heading 100 yards back along the boat's line")
xs, ys = { 60, 40, 20, 0, 0, 0 }, { 0, 0, 0, 0, 20, 40 } -- arrives at the pier, then walks off it
hx, hy = ns.BoatHeading(xs, ys, 1, 1, 0, 0)
check(hx == 0 and hy == 0, "arrival heading stops at the point nearest the pier")
check(ns.BoatHeading({ 5 }, { 5 }, 1, 1, 0, 0) == nil, "no heading from a single point")

-- Headings: a course leaves its start along the departure line and reaches
-- its end along the arrival line, whichever way round it is drawn. Within
-- 10 degrees: the curve's first and last steps are chords of the bend, so
-- they lean into it a little (without headings these are off by 20 to 170).
local function Angle(p, q, u, v)   -- degrees between p->q and u->v
    local x1, y1, x2, y2 = q[1] - p[1], q[2] - p[2], v[1] - u[1], v[2] - u[2]
    local c = (x1 * x2 + y1 * y2) / math.sqrt((x1 * x1 + y1 * y1) * (x2 * x2 + y2 * y2))
    return math.deg(math.acos(math.max(-1, math.min(1, c))))
end
local swEnd, aubEnd = { 0.6936 * W, 0.6170 * H }, { 0.1725 * W, 0.2704 * H }
-- (made-up headings as real trips have them: out from the pier, in towards it)
local swBefore, aubAfter = { swEnd[1] + 10, swEnd[2] + 2 }, { aubEnd[1] - 1, aubEnd[2] + 9 }
local sailed = ns.BoatTrip(sw, aub, swEnd, aubEnd, swPier, aubPier, W, H, swBefore, aubAfter)
local c = sailed.curve
check(sailed.flip, "Stormwind to Auberdine is drawn from its second end")
-- Flipped, the curve runs from the arrival end back to the departure end.
check(Angle(aubAfter, aubEnd, c[1], c[2]) < 10, "flipped: leaves the arrival end back along its line")
check(Angle(swEnd, swBefore, c[#c - 1], c[#c]) < 10, "flipped: reaches the departure end back along its line")
local aubBefore, swAfter = { aubEnd[1] + 3, aubEnd[2] + 8 }, { swEnd[1] + 9, swEnd[2] + 1 }
local home = ns.BoatTrip(aub, sw, aubEnd, swEnd, aubPier, swPier, W, H, aubBefore, swAfter)
c = home.curve
check(not home.flip, "Auberdine to Stormwind is drawn the way it was sailed")
check(Angle(aubBefore, aubEnd, c[1], c[2]) < 10, "leaves along the departure line")
check(Angle(c[#c - 1], c[#c], swEnd, swAfter) < 10, "arrives along the arrival line")

-- Turn-back: out of Auberdine heading east, the course's first waypoint is
-- by the pier behind the end, already passed, so it is left out rather than
-- turned back to (as in #14's screenshots).
local east = { aubPier[1] + 30, aubPier[2] }
local first = ns.SeaCourse("Auberdine", "Stormwind Harbor")[1]
local function Through(trip, p)
    for _, q in ipairs(trip.curve) do
        if math.abs(q[1] - p[1] * W) < 1e-6 and math.abs(q[2] - p[2] * H) < 1e-6 then return true end
    end
    return false
end
check(Through(ns.BoatTrip(aub, sw, east, swEnd, aubPier, swPier, W, H), first),
    "without a heading the course runs through the waypoint behind the end")
check(not Through(ns.BoatTrip(aub, sw, east, swEnd, aubPier, swPier, W, H, { east[1] - 1, east[2] }, nil), first),
    "no turning back to a waypoint the boat has passed")
-- The same coming in: into Stormwind from the south-west, heading north-east,
-- the course's last waypoint is by the pier ahead of the end, so the course
-- comes straight in rather than reaching past the end for it and back.
local last = ns.SeaCourse("Auberdine", "Stormwind Harbor")
last = last[#last]
local inbound = { swPier[1] - 40 * math.sin(math.rad(60)), swPier[2] + 40 * math.cos(math.rad(60)) }
local onward = { inbound[1] + math.sin(math.rad(60)), inbound[2] - math.cos(math.rad(60)) }
check(Through(ns.BoatTrip(aub, sw, aubEnd, inbound, aubPier, swPier, W, H), last),
    "without a heading the course runs through the waypoint past the end")
check(not Through(ns.BoatTrip(aub, sw, aubEnd, inbound, aubPier, swPier, W, H, nil, onward), last),
    "no reaching past the end for a waypoint by the pier")

-- The ten routes of issue #14's journey, from the bearing and distance the
-- boat was recorded leaving its pier at (compass bearing, yards), arriving
-- along the course's last leg: a course that turns hard after the loading
-- screen keeps its waypoints round the coast (#14 review), so it keeps its
-- middle and stays where it was, instead of cutting across the land.
local YARDS = 43.4      -- world yards per map unit at W by H, about
local refs = { [0] = { -8550, 1450, swPier }, [1] = { 6547, 944, aubPier } }
local function OnMap(c, x, y)      -- world yards (x north, y west) to map units
    local r = refs[c]
    return { r[3][1] + (r[2] - y) / YARDS, r[3][2] - (x - r[1]) / YARDS }
end
local PIERS = {
    ["Stormwind Harbor"] = { 0, -8550, 1450 }, ["Menethil Harbor"] = { 0, -3906, -584 },
    ["Southshore"] = { 0, -1102, -556 }, ["Booty Bay"] = { 0, -14279, 581 },
    ["Powderfuse Port"] = { 0, -8232, -5801 }, ["Auberdine"] = { 1, 6547, 944 },
    ["Theramore"] = { 1, -4018, -4739 }, ["Ratchet"] = { 1, -1009, -3842 }, ["Gadgetzan"] = { 1, -6933, -4952 },
}
for _, r in ipairs({
    { "Menethil Harbor", "Theramore", 262, 970, 580 }, { "Theramore", "Menethil Harbor", 32, 960, 505 },
    { "Stormwind Harbor", "Auberdine", 300, 169, 228 }, { "Auberdine", "Menethil Harbor", 220, 586, 304 },
    { "Southshore", "Auberdine", 222, 600, 620 }, { "Ratchet", "Booty Bay", 117, 1425, 250 },
    { "Gadgetzan", "Powderfuse Port", 119, 807, 136 }, { "Booty Bay", "Ratchet", 202, 696, 1085 },
    { "Auberdine", "Stormwind Harbor", 264, 645, 208 }, { "Powderfuse Port", "Gadgetzan", 157, 628, 288 },
}) do
    local f, t = PIERS[r[1]], PIERS[r[2]]
    local pa, pb = OnMap(f[1], f[2], f[3]), OnMap(t[1], t[2], t[3])
    local dx, dy = math.sin(math.rad(r[3])), -math.cos(math.rad(r[3]))
    local a = { pa[1] + dx * r[4] / YARDS, pa[2] + dy * r[4] / YARDS }
    local course = ns.SeaCourse(r[1], r[2])
    local leg = course[#course]
    local ex, ey = pb[1] - leg[1] * W, pb[2] - leg[2] * H
    local el = math.sqrt(ex * ex + ey * ey)
    ex, ey = ex / el, ey / el
    local b = { pb[1] - ex * r[5] / YARDS, pb[2] - ey * r[5] / YARDS }
    local from, to = ns.Dock(f[1], f[2], f[3]), ns.Dock(t[1], t[2], t[3])
    local was = ns.BoatTrip(from, to, a, b, pa, pb, W, H)
    local trip = ns.BoatTrip(from, to, a, b, pa, pb, W, H,
        { a[1] - dx * 100 / YARDS, a[2] - dy * 100 / YARDS }, { b[1] + ex * 100 / YARDS, b[2] + ey * 100 / YARDS })
    local name = r[1] .. " to " .. r[2]
    check(trip.anchor, name .. " keeps its middle waypoint")
    local wide = 0
    for k = 1, 4 do wide = math.max(wide, math.abs(trip.box[k] - was.box[k]) / (k % 2 == 1 and W or H)) end
    check(wide < 0.03, name .. " stays where its course runs (" .. string.format("%.3f", wide) .. " off)")
end

-- A heading point on the end itself counts as no heading.
local same = ns.BoatTrip(sw, aub, swEnd, aubEnd, swPier, aubPier, W, H, { swEnd[1], swEnd[2] }, nil)
local plain = ns.BoatTrip(sw, aub, swEnd, aubEnd, swPier, aubPier, W, H)
check(#same.curve == #plain.curve, "a zero-length heading is ignored")

-- Hearthstone and teleport lanes: only between Kalimdor and the Eastern
-- Kingdoms, each trip from its own ends, the trunk shared both ways.
check(ns.SeaLane("h", 0, { 1, 1 }, 0, { 2, 2 }, W, H) == nil, "no lane on one continent")
check(ns.SeaLane("h", 1, { 1, 1 }, 2991, { 2, 2 }, W, H) == nil, "no lane to Zephras Isle")
check(ns.SeaLane("d", 1, { 1, 1 }, 0, { 2, 2 }, W, H) == nil, "no lane for deaths")
local west, east = { 0.19 * W, 0.52 * H }, { 0.74 * W, 0.53 * H }
local there = ns.SeaLane("h", 1, west, 0, east, W, H)
local back = ns.SeaLane("h", 0, { 0.70 * W, 0.62 * H }, 1, { 0.17 * W, 0.21 * H }, W, H)
check(there and back, "hearthstones across the sea take the lane")
if there and back then
    local first, last = there.curve[1], there.curve[#there.curve]
    check(first[1] == west[1] and first[2] == west[2] and last[1] == east[1] and last[2] == east[2],
        "a lane trip runs between its own ends")
    local function At(trip)
        for _, p in ipairs(trip.curve) do
            if math.abs(p[3] - trip.anchor) < 1e-9 then return p[1], p[2] end
        end
    end
    local tx, ty = At(there)
    local bx, by = At(back)
    check(tx and bx and math.abs(tx - bx) < 1e-6 and math.abs(ty - by) < 1e-6, "both ways anchor on the lane's middle")
    check(tx and math.abs(tx - 0.5 * W) < 1e-6 and math.abs(ty - 0.42 * H) < 1e-6, "the anchor is the lane's middle")
end
local teleport = ns.SeaLane("p", 1, west, 0, east, W, H)
check(teleport and there and teleport.box[4] > there.box[4], "teleports keep a lane of their own, south of the hearthstones")

-- Real trips (#14), as the map places them on a 1002 by 668 world map: the
-- ends where the path stopped and started again, the points 100 yards along
-- the boat's line (BoatHeading), and the piers.
local function Crossings(c1, c2, near, radius)
    local function Cross(p1, p2, q1, q2)
        local d = (p2[1] - p1[1]) * (q2[2] - q1[2]) - (p2[2] - p1[2]) * (q2[1] - q1[1])
        if math.abs(d) < 1e-12 then return end
        local t = ((q1[1] - p1[1]) * (q2[2] - q1[2]) - (q1[2] - p1[2]) * (q2[1] - q1[1])) / d
        local s = ((q1[1] - p1[1]) * (p2[2] - p1[2]) - (q1[2] - p1[2]) * (p2[1] - p1[1])) / d
        if t > 0 and t < 1 and s > 0 and s < 1 then
            return p1[1] + (p2[1] - p1[1]) * t, p1[2] + (p2[2] - p1[2]) * t
        end
    end
    local n = 0
    for k = 2, #c1 do
        for l = (c1 == c2) and k + 2 or 2, #c2 do
            local x, y = Cross(c1[k - 1], c1[k], c2[l - 1], c2[l])
            if x and (not near or (x - near[1]) ^ 2 + (y - near[2]) ^ 2 < radius * radius) then n = n + 1 end
        end
    end
    return n
end
local W2, H2 = 1002, 668
local menethil = ns.Dock(0, -3906, -584)
local fromAuberdine = ns.BoatTrip(aub, menethil, { 168.3, 196.9 }, { 732.3, 310.8 }, { 173.7, 184.8 },
    { 732.4, 317.3 }, W2, H2, { 168.4, 194.2 }, { 733.4, 313.0 })
local fromTheramore = ns.BoatTrip(ns.Dock(1, -4018, -4739), menethil, { 312.1, 402.7 }, { 722.1, 326.4 },
    { 300.6, 420.7 }, { 732.6, 321.5 }, W2, H2, { 311.5, 405.2 }, { 724.4, 327.1 })
check(fromAuberdine.curve and fromTheramore.curve, "Auberdine and Theramore to Menethil Harbor have courses")
if fromAuberdine.curve and fromTheramore.curve then
    check(Crossings(fromAuberdine.curve, fromTheramore.curve, { 732.4, 317.3 }, 40) == 0,
        "courses into Menethil Harbor from Auberdine and Theramore don't cross off the harbour")
    check(Crossings(fromAuberdine.curve, fromAuberdine.curve) == 0,
        "arriving south while the course comes from the west, the course doesn't loop")
    -- Drawn the other way round (flip), it leaves that end back along the line.
    local c = fromTheramore.curve
    check(fromTheramore.flip and Angle(c[1], c[2], { 724.4, 327.1 }, { 722.1, 326.4 }) < 10,
        "the course from Theramore still meets its end along the boat's line")
end
-- Gadgetzan's end is a short way from the course's first waypoint, with a
-- long way to the next: the uniform spline tied a knot there.
local gadgetzan = ns.BoatTrip(ns.Dock(1, -6933, -4952), ns.Dock(0, -8232, -5801), { 320.8, 495.1 }, { 861.2, 412.4 },
    { 305.3, 485.8 }, { 858.3, 414.1 }, W2, H2, { 318.3, 495.1 }, { 858.8, 413.6 })
check(gadgetzan.curve and Crossings(gadgetzan.curve, gadgetzan.curve) == 0, "Gadgetzan to Powderfuse Port doesn't loop")
-- Leaving Booty Bay the boat sails south, and its course is west: it turns
-- as a ship would, round a circle 8 units across the 1002 wide map, never
-- sharper (the radius through any three points of the turn), and doesn't
-- loop. Without the turn it made a corner at the end or looped past it.
local booty = ns.BoatTrip(ns.Dock(0, -14279, 581), ns.Dock(1, -1009, -3842), { 698.3, 557.5 }, { 300.4, 367.5 },
    { 704.6, 543.7 }, { 280.6, 353.5 }, W2, H2, { 698.1, 555.2 }, { 298.6, 365.7 })
check(booty.curve and Crossings(booty.curve, booty.curve) == 0, "Booty Bay to Ratchet doesn't loop")
if booty.curve then
    -- Drawn the other way round (flip), Booty Bay's end is the curve's last.
    local c, sharpest = booty.curve, math.huge
    for i = 2, math.min(#c - 1, 60) do
        local p, q, r = c[i - 1], c[i], c[i + 1]
        local ab = math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2)
        local bc = math.sqrt((r[1] - q[1]) ^ 2 + (r[2] - q[2]) ^ 2)
        local ca = math.sqrt((p[1] - r[1]) ^ 2 + (p[2] - r[2]) ^ 2)
        local area = math.abs((q[1] - p[1]) * (r[2] - p[2]) - (q[2] - p[2]) * (r[1] - p[1])) / 2
        if area > 1e-9 and ab > 1e-6 and bc > 1e-6 then
            sharpest = math.min(sharpest, ab * bc * ca / (4 * area))
        end
    end
    check(sharpest > 8 * 0.9, ("leaving Booty Bay the course turns no sharper than a ship: radius %.1f"):format(sharpest))
    check(not booty.flip and Angle({ 698.1, 555.2 }, { 698.3, 557.5 }, c[1], c[2]) < 5,
        "and leaves Booty Bay along the boat's line, with no corner at the end")
end
-- Out of Auberdine to Stormwind Harbor, and in from Southshore: the boats
-- leave and arrive different ways, but once on the waypoints the courses
-- share they are one line, not two side by side.
local toStormwind = ns.BoatTrip(aub, sw, { 159.5, 187.2 }, { 686.4, 424.7 }, { 173.7, 184.8 }, { 683.7, 421.0 },
    W2, H2, { 162.2, 187.7 }, { 686.0, 423.1 })
local fromSouthshore = ns.BoatTrip(ns.Dock(0, -1102, -556), aub, { 722.2, 270.1 }, { 173.9, 198.8 },
    { 732.0, 261.4 }, { 173.7, 184.8 }, W2, H2, { 723.7, 267.9 }, { 176.0, 197.3 })
if toStormwind.curve and fromSouthshore.curve then
    local on, shared = {}, 0
    for _, p in ipairs(toStormwind.curve) do on[("%.6f,%.6f"):format(p[1], p[2])] = true end
    for _, p in ipairs(fromSouthshore.curve) do
        if on[("%.6f,%.6f"):format(p[1], p[2])] and (p[1] - 173.7) ^ 2 + (p[2] - 184.8) ^ 2 < 120 * 120 then
            shared = shared + 1
        end
    end
    check(shared >= 12, "out of Auberdine to Stormwind and in from Southshore, one line where they meet: " .. shared)
end
-- Uneven pieces in general: a short one then a long one, either way round.
local uneven = ns.CourseCurve({ { 0, 0 }, { 15, 3 }, { 180, 30 }, { 380, 84 } }, { 0.88, 0.47 })
check(Crossings(uneven, uneven) == 0, "a short piece before a long one makes no knot")

if failures == 0 then
    print("Routes tests passed.")
else
    print(failures .. " routes test(s) failed.")
    os.exit(1)
end
