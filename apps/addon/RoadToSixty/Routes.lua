local _, ns = ...

-- Boat and zeppelin docks, so a trip between continents (a "b" jump in
-- Recorder.lua) can be named after where it left and landed, and drawn
-- from pier to pier, round the coast where the sea course is known.
--
-- DOCKS: { name, continentID, x, y } in world yards, as
-- C_Map.GetWorldPosFromMapPos gives them. Converted from each dock's zone
-- map position in the client's UiMapAssignment table (build 1.60.1.70245),
-- except Stormwind Harbor, which comes from a recorded trip. A place with
-- several piers or zeppelin platforms has one entry per pier. Docks on one
-- continent at both ends (Rut'theran, Feathermoon, Menethil to Southshore)
-- are here for completeness; those trips are recorded as a path, not a jump.
-- Zephras Isle is a map of its own (2991), not part of either continent.

local DOCKS = {
    { "Stormwind Harbor", 0, -8550, 1450 },
    { "Menethil Harbor", 0, -3906, -584 },      -- to Theramore
    { "Menethil Harbor", 0, -3711, -576 },      -- to Southshore
    { "Southshore", 0, -1102, -556 },           -- to Auberdine
    { "Booty Bay", 0, -14279, 581 },            -- to Ratchet
    { "Powderfuse Port", 0, -8232, -5801 },     -- to Gadgetzan
    { "Undercity", 0, 2063, 236 },              -- zeppelin to Grom'gol
    { "Grom'gol", 0, -12462, 230 },             -- zeppelin to Orgrimmar
    { "Dalaran", 0, 544, 425 },                 -- zeppelin to Valanaar Skydocks
    { "Auberdine", 1, 6547, 944 },              -- to Stormwind Harbor
    { "Auberdine", 1, 6595, 761 },              -- to Rut'theran Village
    { "Rut'theran Village", 1, 8533, 1024 },    -- to Auberdine
    { "Feathermoon Ferry", 1, -4197, 3287 },
    { "Theramore", 1, -4018, -4739 },           -- to Menethil Harbor
    { "Ratchet", 1, -1009, -3842 },             -- to Booty Bay
    { "Gadgetzan", 1, -6933, -4952 },           -- to Powderfuse Port
    { "Orgrimmar", 1, 1361, -4633 },            -- zeppelin to Grom'gol
    { "Orgrimmar", 1, 1318, -4659 },            -- zeppelin to Undercity
    { "Thunder Bluff", 1, -804, 368 },          -- zeppelin to Valanaar
    { "Valanaar", 2991, 1953, 1022 },           -- zeppelin to Thunder Bluff
    { "Valanaar Skydocks", 2991, 1849, 571 },   -- zeppelin to Dalaran
}
-- How far from a dock a trip may start or end and still be named after it.
-- The arrival point is wherever the first position after the loading screen
-- was recorded, which can be some way along the pier.
local DOCK_RANGE = 2500

-- The dock nearest a world position, { name, continentID, x, y }, or nil if
-- none is within DOCK_RANGE. The same pier always gives the same table, so
-- the map can tell two trips on one route apart from different routes.
function ns.Dock(c, x, y)
    local best, bestD = nil, DOCK_RANGE * DOCK_RANGE
    for _, dock in ipairs(DOCKS) do
        if dock[2] == c then
            local d = (dock[3] - x) ^ 2 + (dock[4] - y) ^ 2
            if d < bestD then
                best, bestD = dock, d
            end
        end
    end
    return best
end

-- The name of the dock nearest a world position, or nil.
function ns.DockName(c, x, y)
    local dock = ns.Dock(c, x, y)
    return dock and dock[1]
end

-- "Stormwind Harbor to Auberdine" for a boat trip between two world
-- positions, or nil unless both ends are near a dock.
function ns.BoatRoute(c1, x1, y1, c2, x2, y2)
    local from, to = ns.DockName(c1, x1, y1), ns.DockName(c2, x2, y2)
    return from and to and (from .. " to " .. to)
end

local HEADING_YARDS = 100   -- how far along the boat's line its heading is taken

-- Where a boat was heading at one end of a trip (#14): the recorded point
-- HEADING_YARDS along the path from xs[first], ys[first], walking by step
-- (-1 back from a departure's last point, 1 on from an arrival's first),
-- as x, y in world yards, or nil if the path has no other point. The walk
-- stops at the point nearest the pier (pierX, pierY): the boat closes on
-- the pier, and past it the player walks along or off it, which says
-- nothing about the boat's course.
function ns.BoatHeading(xs, ys, first, step, pierX, pierY)
    local x0, y0 = xs[first], ys[first]
    local i = first
    local near = (x0 - pierX) ^ 2 + (y0 - pierY) ^ 2
    while xs[i + step] do
        local x, y = xs[i + step], ys[i + step]
        local d = (x - pierX) ^ 2 + (y - pierY) ^ 2
        if d > near then break end
        i, near = i + step, d
        if (x - x0) ^ 2 + (y - y0) ^ 2 >= HEADING_YARDS * HEADING_YARDS then break end
    end
    if i ~= first then
        return xs[i], ys[i]
    end
end

-- Sea courses of the boats between the continents, so a trip goes round the
-- coast instead of over land: { from dock, to dock, { u1, v1, u2, v2, ... } },
-- waypoints between the two piers as 0-1 positions on the world map (uiMap
-- 947), in order from the first dock. Drafted on the world map art, keeping
-- off the coasts; zeppelins fly, so they keep the plain arc.
local COURSES = {
    -- South-west of Zephras Isle (Islands.lua puts its land at about 0.45 to
    -- 0.52 across, 0.24 to 0.36 down).
    { "Stormwind Harbor", "Auberdine", {
        0.66, 0.615, 0.55, 0.46, 0.43, 0.4, 0.38, 0.28, 0.35, 0.185, 0.27, 0.17, 0.195, 0.2,
        0.163, 0.24 } },
    -- Out of Southshore's bay to the south, under the headland, then north
    -- of Zephras Isle and round the north of Kalimdor, on the same last
    -- three waypoints as from Stormwind, so the two are one line there.
    { "Southshore", "Auberdine", {
        0.735, 0.39, 0.715, 0.42, 0.665, 0.43, 0.6, 0.36, 0.56, 0.25, 0.49, 0.19, 0.4, 0.165,
        0.27, 0.17, 0.195, 0.2, 0.163, 0.24 } },
    { "Menethil Harbor", "Theramore", { 0.715, 0.47, 0.56, 0.56, 0.4, 0.615, 0.33, 0.635 } },
    -- Not in Forever's list of boats, but recorded on the beta: south-west of
    -- Zephras Isle and round the north of Kalimdor, as from Stormwind.
    { "Menethil Harbor", "Auberdine", {
        0.715, 0.47, 0.6, 0.465, 0.43, 0.4, 0.38, 0.28, 0.35, 0.185, 0.27, 0.17, 0.195, 0.2,
        0.163, 0.24 } },
    -- North of the islands in the middle of the sea, south of Ratchet's.
    { "Booty Bay", "Ratchet", {
        0.69, 0.8, 0.62, 0.72, 0.56, 0.6, 0.42, 0.565, 0.33, 0.56, 0.3, 0.545 } },
    -- South of the islands and round the tip of the Eastern Kingdoms.
    { "Gadgetzan", "Powderfuse Port", {
        0.335, 0.745, 0.5, 0.785, 0.7, 0.865, 0.8, 0.8, 0.885, 0.7, 0.885, 0.625 } },
}

-- The waypoints of the course from one dock to another by name, as a list
-- of { u, v } in sailing order, or nil if the route has none.
function ns.SeaCourse(from, to)
    for _, course in ipairs(COURSES) do
        local forward = course[1] == from and course[2] == to
        if forward or (course[1] == to and course[2] == from) then
            local points, flat = {}, course[3]
            for i = 1, #flat, 2 do
                points[#points + 1] = { flat[i], flat[i + 1] }
            end
            if not forward then
                for i = 1, math.floor(#points / 2) do
                    points[i], points[#points + 1 - i] = points[#points + 1 - i], points[i]
                end
            end
            return points
        end
    end
end

local COURSE_STEPS = 12     -- curve points between two waypoints
-- Where a boat's recorded heading and a course's waypoints disagree (#14):
-- a waypoint within NEAR_END of the map's width of an end, more than TURN
-- off the heading, is left out, and the course turns from the heading as a
-- ship would, round a circle of TURN_RADIUS (of the map's width; 8 units of
-- the 1002 wide world map, about 360 yards), until it heads at the next
-- point. Chosen by replaying a real journey's twenty trips over ten routes
-- and drawing them: with TURN under 40 Ratchet's and Booty Bay's crossed, at
-- 60 the course from Theramore climbed to Menethil's harbour mouth 48 degrees
-- off its heading and back, at 75 it crossed the one from Auberdine. Without
-- the turn the curve looped past the end (Booty Bay) or, held to the way of
-- the next point, made a corner no boat could; a short lead along the
-- heading before turning was as sharp.
local NEAR_END = 0.03
local TURN_COS = math.cos(math.rad(45))
local TURN_RADIUS = 8 / 1002
local TURN_STEP = math.rad(5)      -- the turn as points this far apart round its circle
local BEND_MAX = math.rad(60)      -- see Limit
local JOIN_COS = math.cos(math.rad(20))   -- see Sooner

-- A smooth curve through points ({ x, y } in map content units), as
-- centripetal Catmull-Rom splines: { x, y, distance along the curve }. The
-- centripetal kind (knots spaced by the square root of each piece's length)
-- never loops or kinks where a short piece meets a long one, as a boat's
-- recorded end a little way from a course's first waypoint does: the uniform
-- kind tied a knot there (Gadgetzan, #14). From and to, when given, are unit
-- headings { x, y } the curve leaves its first point and reaches its last
-- along, as long as the end piece, rather than straight at the next point.
function ns.CourseCurve(points, from, to)
    local curve, along = {}, 0
    local function Add(x, y)
        local last = curve[#curve]
        if last then
            along = along + math.sqrt((x - last[1]) ^ 2 + (y - last[2]) ^ 2)
        end
        curve[#curve + 1] = { x, y, along }
    end
    local function Knot(p, q)
        return math.max(((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2) ^ 0.25, 1e-6)
    end
    -- Each piece p1 to p2 as a Hermite curve, with the tangents the
    -- centripetal spline gives it from its neighbours p0 and p3; with no
    -- neighbour, along the heading given, or half the piece as before.
    for i = 1, #points - 1 do
        local p0, p1, p2, p3 = points[i - 1], points[i], points[i + 1], points[i + 2]
        local t12 = Knot(p1, p2)
        local length = t12 * t12
        local m1, m2 = {}, {}
        for k = 1, 2 do
            local d = p2[k] - p1[k]
            if p0 then
                local t01 = Knot(p0, p1)
                m1[k] = d + t12 * ((p1[k] - p0[k]) / t01 - (p2[k] - p0[k]) / (t01 + t12))
            else
                m1[k] = from and from[k] * length or d / 2
            end
            if p3 then
                local t23 = Knot(p2, p3)
                m2[k] = d + t12 * ((p3[k] - p2[k]) / t23 - (p3[k] - p1[k]) / (t12 + t23))
            else
                m2[k] = to and to[k] * length or d / 2
            end
        end
        for s = 0, COURSE_STEPS - 1 do
            local t = s / COURSE_STEPS
            local t2, t3 = t * t, t * t * t
            local h00, h10, h01, h11 = 2 * t3 - 3 * t2 + 1, t3 - 2 * t2 + t, 3 * t2 - 2 * t3, t3 - t2
            Add(h00 * p1[1] + h10 * m1[1] + h01 * p2[1] + h11 * m2[1],
                h00 * p1[2] + h10 * m1[2] + h01 * p2[2] + h11 * m2[2])
        end
    end
    local last = points[#points]
    Add(last[1], last[2])
    return curve
end

-- How a boat trip is drawn: { x1, y1, x2, y2, flip, curve, anchor, box }.
--
-- The path is recorded on the boat until the loading screen and again after
-- it, and the boat leaves and arrives along different lines each way, so a
-- trip runs from its own ends: a (where tracking stopped, from dock from)
-- and b (where it started again, at dock to), as { x, y } on the map. With a
-- sea course it passes the course's waypoints that lie between the two, as
-- found on the course from pier to pier (pierA, pierB); waypoints are 0-1 on
-- the world map, W by H in map units.
--
-- A route is always drawn the same way round (flip: sailed from its second
-- end), and its dots are counted from anchor, the distance along curve of the
-- course's middle waypoint, so trips out and back put their dots on the same
-- spots out at sea. Without a course, curve and anchor are nil and the map
-- draws its usual arc. box is the area the curve covers.
--
-- aBefore and bAfter, when known, are points recorded on the boat before a
-- and after b (ns.BoatHeading), so the course carries on from the line the
-- boat sailed (#14): the curve leaves a along the heading out and reaches b
-- along the heading in, and waypoints by the piers the boat has already
-- passed are left out, as the course would turn back to reach them.
function ns.BoatTrip(from, to, a, b, pierA, pierB, W, H, aBefore, bAfter)
    local flip = from[1] .. from[3] .. from[4] > to[1] .. to[3] .. to[4]
    if flip then
        from, to, a, b, pierA, pierB = to, from, b, a, pierB, pierA
        -- Drawn the other way round, the point after b is the one behind a.
        aBefore, bAfter = bAfter, aBefore
    end
    local trip = { a[1], a[2], b[1], b[2], flip = flip }
    local course = ns.SeaCourse(from[1], to[1])
    if not course then return trip end

    -- The unit heading from p to q, or nil when they are one point.
    local function Heading(p, q)
        if not (p and q) then return end
        local dx, dy = q[1] - p[1], q[2] - p[2]
        local d = math.sqrt(dx * dx + dy * dy)
        if d > 1e-9 then return { dx / d, dy / d } end
    end
    local ha, hb = Heading(aBefore, a), Heading(b, bAfter)

    local waypoints, full = {}, { pierA }
    for i, p in ipairs(course) do
        waypoints[i] = { p[1] * W, p[2] * H }
        full[#full + 1] = waypoints[i]
    end
    full[#full + 1] = pierB
    full = ns.CourseCurve(full)
    local da, db = ns.CurveDistance(full, a[1], a[2]), ns.CurveDistance(full, b[1], b[2])
    local kept = {}
    for i, p in ipairs(waypoints) do
        local d = ns.CurveDistance(full, p[1], p[2])
        if d > da and d < db then
            kept[#kept + 1] = i
        end
    end
    -- Waypoints by the piers the boat has already passed: behind the end on
    -- its heading and nearer the pier than the end is. Only those next to
    -- the ends go, as a course may turn right round later (out of Auberdine
    -- west, then north round Kalimdor), and its waypoints there stay.
    local function Passed(p, e, h, pier, s)
        return h and ((p[1] - e[1]) * h[1] + (p[2] - e[2]) * h[2]) * s <= 0
            and (p[1] - pier[1]) ^ 2 + (p[2] - pier[2]) ^ 2 < (e[1] - pier[1]) ^ 2 + (e[2] - pier[2]) ^ 2
    end
    -- Which ends lost a waypoint to the rules below, for Sooner.
    local dropped = {}
    while kept[1] and Passed(waypoints[kept[1]], a, ha, pierA, 1) do
        table.remove(kept, 1)
        dropped.first = true
    end
    while kept[1] and Passed(waypoints[kept[#kept]], b, hb, pierB, -1) do
        kept[#kept] = nil
        dropped.last = true
    end
    -- A waypoint just off an end (within NEAR_END of the map's width) that
    -- the boat would have to turn more than TURN from its heading to reach:
    -- a harbour mouth the recorded line already took the boat past another
    -- way. Courses into one harbour share it, so reaching for it and back
    -- crossed one another (Menethil Harbor's from Auberdine and Theramore,
    -- #14). One at each end at most: further on, the course is the course.
    local function Off(h, e, p, s)
        if not (h and p) then return false end
        local dx, dy = (p[1] - e[1]) * s, (p[2] - e[2]) * s
        local d = math.sqrt(dx * dx + dy * dy)
        return d > 1e-9 and d < NEAR_END * W and (h[1] * dx + h[2] * dy) / d < TURN_COS
    end
    if kept[1] and Off(ha, a, waypoints[kept[1]], 1) then
        table.remove(kept, 1)
        dropped.first = true
    end
    if kept[1] and Off(hb, b, waypoints[kept[#kept]], -1) then
        kept[#kept] = nil
        dropped.last = true
    end
    local points, middle, anchor = { a }, math.ceil(#waypoints / 2), nil
    for _, i in ipairs(kept) do
        points[#points + 1] = waypoints[i]
        if i == middle then anchor = waypoints[i] end
    end
    points[#points + 1] = b

    -- The ship's turn from end e on heading h towards q: points round a
    -- circle of TURN_RADIUS on the side q lies, from e (left out) to where
    -- the heading points straight at q, and that heading; or nil when no
    -- turn is needed or q is inside the circle. The turn is drawn as it is,
    -- not through the spline: its short pieces next to the long one to q
    -- bent the spline harder than the turn where they met (Booty Bay).
    local radius = TURN_RADIUS * W
    local function Turn(e, h, q)
        local vx, vy = q[1] - e[1], q[2] - e[2]
        local side = (h[1] * vy - h[2] * vx) >= 0 and 1 or -1
        local cx, cy = e[1] - side * h[2] * radius, e[2] + side * h[1] * radius
        local d = math.sqrt((q[1] - cx) ^ 2 + (q[2] - cy) ^ 2)
        if d <= radius * 1.05 then return end
        local from = math.atan2(e[2] - cy, e[1] - cx)
        local to = math.atan2(q[2] - cy, q[1] - cx) - side * math.acos(radius / d)
        local sweep = ((to - from) * side) % (2 * math.pi)
        if sweep < math.rad(5) or sweep > 2 * math.pi - math.rad(5) then return end
        local turn, n = {}, math.ceil(sweep / TURN_STEP)
        for k = 1, n do
            local angle = from + side * sweep * k / n
            turn[k] = { cx + radius * math.cos(angle), cy + radius * math.sin(angle) }
        end
        local angle = from + side * sweep
        return turn, { -side * math.sin(angle), side * math.cos(angle) }
    end
    -- Without room for the turn, a heading more than BEND_MAX off the way to
    -- the next point is turned to BEND_MAX, so the curve can't swing out past
    -- the end and back in a loop.
    local function Limit(h, p, q)
        local way = math.atan2(q[2] - p[2], q[1] - p[1])
        local off = (math.atan2(h[2], h[1]) - way + math.pi) % (2 * math.pi) - math.pi
        if math.abs(off) <= BEND_MAX then return h end
        local turned = way + (off > 0 and BEND_MAX or -BEND_MAX)
        return { math.cos(turned), math.sin(turned) }
    end
    -- The spline runs between the turns' ends, along their last headings.
    local startTurn, endTurn
    if ha then
        local turn, out = Turn(points[1], ha, points[2])
        if turn and out then
            startTurn, ha = turn, out
            points[1] = turn[#turn]
        else
            ha = Limit(ha, points[1], points[2])
        end
    end
    if hb then
        -- Turned from b backwards, so its heading and order are reversed.
        local turn, out = Turn(points[#points], { -hb[1], -hb[2] }, points[#points - 1])
        if turn and out then
            endTurn, hb = turn, { -out[1], -out[2] }
            points[#points] = turn[#turn]
        else
            local back = Limit({ -hb[1], -hb[2] }, points[#points], points[#points - 1])
            hb = { -back[1], -back[2] }
        end
    end

    -- Between the first and last waypoints kept, the trip follows the
    -- course's own curve from pier to pier, so trips on one course, or on
    -- courses sharing waypoints, are one line there: spline through each
    -- trip's own points, each bent the waypoints a little differently from
    -- the others by its own ends, and side by side they showed as a band
    -- (out of Auberdine). Each end joins it at its waypoint along its way.
    local spline
    local first, last = kept[1], kept[#kept]
    if first and last - first + 1 == #kept then
        local i1, i2 = 1 + COURSE_STEPS * first, 1 + COURSE_STEPS * last
        local function Way(i)
            local p, q = full[math.max(1, i - 1)], full[math.min(#full, i + 1)]
            return Heading(p, q)
        end
        -- Joined sooner where a waypoint was left out before the first kept:
        -- at the first point of the course from it on that lies ahead of
        -- the end and that the end can run to within JOIN of the course's
        -- way there. Running straight on to the waypoint instead, it went
        -- side by side with trips that kept the one left out.
        local function Sooner(e, h, from, to, s)
            for k = from, to, s do
                local p, way = full[k], Way(k)
                local dir = Heading(e, p)
                if way and dir and (not h or (dir[1] * h[1] + dir[2] * h[2]) > 0)
                    and (dir[1] * way[1] + dir[2] * way[2]) * s >= JOIN_COS then
                    return k
                end
            end
            return to
        end
        if first > 1 and dropped.first then
            i1 = Sooner(points[1], ha, 1 + COURSE_STEPS * (first - 1), i1, 1)
        end
        if last < #waypoints and dropped.last then
            i2 = Sooner(points[#points], hb and { -hb[1], -hb[2] }, 1 + COURSE_STEPS * (last + 1), i2, -1)
        end
        local into = ns.CourseCurve({ points[1], full[i1] }, ha, Way(i1))
        local onto = ns.CourseCurve({ full[i2], points[#points] }, Way(i2), hb)
        spline = {}
        for k = 1, #into - 1 do spline[#spline + 1] = into[k] end
        for k = i1, i2 do spline[#spline + 1] = full[k] end
        for k = 2, #onto do spline[#spline + 1] = onto[k] end
    else
        spline = ns.CourseCurve(points, ha, hb)
    end
    local curve, along = {}, 0
    local function Add(x, y)
        local last = curve[#curve]
        if last then
            along = along + math.sqrt((x - last[1]) ^ 2 + (y - last[2]) ^ 2)
        end
        curve[#curve + 1] = { x, y, along }
    end
    Add(a[1], a[2])
    for k = 1, startTurn and #startTurn - 1 or 0 do
        Add(startTurn[k][1], startTurn[k][2])
    end
    for k = startTurn and 1 or 2, #spline - (endTurn and 0 or 1) do
        Add(spline[k][1], spline[k][2])
    end
    for k = endTurn and #endTurn - 1 or 0, 1, -1 do
        Add(endTurn[k][1], endTurn[k][2])
    end
    Add(b[1], b[2])
    local box = { math.huge, math.huge, -math.huge, -math.huge }
    for _, p in ipairs(curve) do
        box[1], box[2] = math.min(box[1], p[1]), math.min(box[2], p[2])
        box[3], box[4] = math.max(box[3], p[1]), math.max(box[4], p[2])
    end
    trip.curve, trip.box = curve, box
    trip.anchor = anchor and ns.CurveDistance(curve, anchor[1], anchor[2])
    return trip
end

-- Lanes for hearthstones and teleports between Kalimdor and the Eastern
-- Kingdoms, so the open sea shows two tidy lines rather than a tangle of
-- arcs: every such trip gathers into its kind's lane off its own coast,
-- follows it across, and fans out to where it landed. By jump reason
-- (seg.j): { west end, middle, east end } as 0-1 positions on the world
-- map, the ends out at sea so the fans spread over water. The two bow apart
-- round the Maelstrom, clear of Zephras Isle.
local LANES = {
    h = { { 0.4, 0.45 }, { 0.5, 0.42 }, { 0.6, 0.45 } },     -- hearthstones, north
    p = { { 0.4, 0.53 }, { 0.5, 0.56 }, { 0.6, 0.53 } },     -- teleports, south
}
local WEST, EAST = 1, 0     -- continent IDs: Kalimdor, the Eastern Kingdoms

local LANE_STEPS = 24      -- curve points per Bezier piece; even, so the trunk has its middle

-- How a hearthstone or teleport across the sea is drawn, as ns.BoatTrip: a
-- (on continent c1) to b (on c2), { x, y } on the map of W by H units. nil
-- unless the trip crosses between Kalimdor and the Eastern Kingdoms; trips
-- to Zephras Isle and elsewhere keep the map's arc.
--
-- Three Bezier pieces: the trunk, one bend from end to end through the
-- lane's middle, and a feather at each side from the trip's own end to the
-- lane's, arriving along the trunk's direction. Bezier curves keep inside
-- their control points, so feathers from anywhere fan in without loops, and
-- every trip runs on the very same trunk either way round. Dots are counted
-- from the lane's middle, so they fall on the same spots; trunk gives the
-- trunk's start and end as distances along the curve, so the map can draw
-- it once for every trip on the lane.
function ns.SeaLane(reason, c1, a, c2, b, W, H)
    local lane = LANES[reason]
    if not lane or c1 == c2 or not ((c1 == WEST or c1 == EAST) and (c2 == WEST or c2 == EAST)) then
        return
    end
    local from = { lane[1][1] * W, lane[1][2] * H }
    local middle = { lane[2][1] * W, lane[2][2] * H }
    local to = { lane[3][1] * W, lane[3][2] * H }
    if c1 == EAST then
        from, to = to, from
    end
    local function Lerp(p, q, f)
        return { p[1] + (q[1] - p[1]) * f, p[2] + (q[2] - p[2]) * f }
    end
    -- The trunk as a cubic with the control of the quadratic bend through
    -- middle; out of each lane end, the way the trunk leaves it, reaching
    -- half as far as the trip's end is from the lane's.
    local bend = { 2 * middle[1] - (from[1] + to[1]) / 2, 2 * middle[2] - (from[2] + to[2]) / 2 }
    local function Out(p, length)
        local dx, dy = p[1] - bend[1], p[2] - bend[2]
        local d = math.sqrt(dx * dx + dy * dy)
        return { p[1] + dx / d * length / 2, p[2] + dy / d * length / 2 }
    end
    local function Length(p, q)
        return math.sqrt((p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2)
    end

    local curve, along = {}, 0
    local function Piece(p0, p1, p2, p3)
        for s = #curve == 0 and 0 or 1, LANE_STEPS do
            local t = s / LANE_STEPS
            local u = 1 - t
            local x = u * u * u * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t * t * t * p3[1]
            local y = u * u * u * p0[2] + 3 * u * u * t * p1[2] + 3 * u * t * t * p2[2] + t * t * t * p3[2]
            local last = curve[#curve]
            if last then
                along = along + math.sqrt((x - last[1]) ^ 2 + (y - last[2]) ^ 2)
            end
            curve[#curve + 1] = { x, y, along }
        end
    end
    Piece(a, Lerp(a, from, 0.3), Out(from, Length(a, from)), from)
    local trunk = { along }
    Piece(from, Lerp(from, bend, 2 / 3), Lerp(to, bend, 2 / 3), to)
    trunk[2] = along
    local anchor = curve[#curve - LANE_STEPS / 2][3]
    Piece(to, Out(to, Length(b, to)), Lerp(b, to, 0.3), b)
    local box = { math.huge, math.huge, -math.huge, -math.huge }
    for _, p in ipairs(curve) do
        box[1], box[2] = math.min(box[1], p[1]), math.min(box[2], p[2])
        box[3], box[4] = math.max(box[3], p[1]), math.max(box[4], p[2])
    end
    return { a[1], a[2], b[1], b[2], curve = curve, box = box, anchor = anchor, trunk = trunk, lane = reason }
end

-- How far along a curve ({ x, y, distance along } points) the point nearest
-- to (x, y) is.
function ns.CurveDistance(curve, x, y)
    local best, bestD = 0, math.huge
    for i = 2, #curve do
        local a, b = curve[i - 1], curve[i]
        local dx, dy = b[1] - a[1], b[2] - a[2]
        local length2 = dx * dx + dy * dy
        local f = length2 > 0 and math.max(0, math.min(1, ((x - a[1]) * dx + (y - a[2]) * dy) / length2)) or 0
        local d = (a[1] + dx * f - x) ^ 2 + (a[2] + dy * f - y) ^ 2
        if d < bestD then
            best, bestD = a[3] + (b[3] - a[3]) * f, d
        end
    end
    return best
end
