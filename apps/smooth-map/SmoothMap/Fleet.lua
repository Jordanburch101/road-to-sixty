local _, ns = ...

-- The boats and zeppelins between the lands: each on its way along its own
-- course, and an icon at every place they stop, which says where one can go
-- from there; a click on it goes to where it leads. Their courses are never
-- drawn as lines, by choice.
--
-- The courses are the game's own near land; out at sea, where a boat jumps
-- from one continent to the other, one was found for them (Smooth Map
-- Assets' fleet.py). They go at the game's speed and wait as long, but where
-- each is just now the game doesn't tell: they keep a timetable of ours, by
-- the server's clock, so that all players see the same. With the addon
-- DockWatch they are where they really are (Timetable.lua), and what their
-- and their stops' tooltips say has the times.

local Fleet = {}
ns.Fleet = Fleet

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Living\\fleet\\"
local YARD = 1600 / 3 / 512     -- yards a picture unit
local LEAN = math.cos(math.rad(35))
local SPEED, STOP = 30, 60      -- yards a second, and seconds at a pier
local TURNS = 32
local CELLS = { 64, 128, 256, 512 }     -- pixels each heading has on the sheets; the largest have a file each
-- From the game's models (the assets' fleet_render.py says them): the yards each picture is wide, and where its middle is
-- from the model's own, which is what goes along the course: forward of it by -x, to its right by y, and up.
local WIDE = { ship = 150.56, elf = 135.57, zeppelin = 93.41, skyblue = 105.24, skywhite = 105.24 }
local MIDDLE = { ship = { -7.07, 0.62, 26.01 }, elf = { -1.11, -3.94, 24.03 }, zeppelin = { -7.65, -7.78, 1.24 }, skyblue = { -4.1, 0, 14.82 }, skywhite = { -4.1, 0, 14.82 } }
local SAYS = { ship = "Boat", elf = "Boat", zeppelin = "Zeppelin", skyblue = "Skyship", skywhite = "Skyship" }
local FLIES = { zeppelin = true, skyblue = true, skywhite = true }
-- The light its lamps throw round it by night: colour, how far in yards, how strong, and how far under its picture's middle (in
-- parts of that).
local WARM, COLD = { 1, 0.74, 0.42 }, { 0.66, 0.8, 1 }
local LAMPS = { ship = { WARM, 62, 0.3, 0.08 }, elf = { COLD, 58, 0.25, 0.08 }, zeppelin = { WARM, 42, 0.2, 0.16 }, skyblue = { COLD, 44, 0.21, 0.05 }, skywhite = { COLD, 44, 0.21, 0.05 } }
local GLOW = "Interface\\AddOns\\SmoothMapAssets\\Living\\whirl\\flash"
local LEAST = 0.4               -- screen pixels a yard of them is at least: from far off they are over their true size
local STEP, SWING = 15, 3       -- yards between the places its heading is worked out at, and over how many of them to each side it is evened out, twice
local ROUNDS = 24               -- yards to each side by which a corner of its course is rounded off
local UNSEEN, LOAD, FADES = 0.004, 0.2, 0.25    -- so faint a picture is loaded but not seen; the seconds it gets for that, and those it then takes to pass into the next
local WAKE = 400                -- yards the wakes' pictures are wide, the boat's own middle at theirs (fleet_wake.mjs)
local STIRS = 2.6               -- seconds one of a wake's two pictures takes to pass into the other and back
local FROM_FAR = 45             -- picture units a screen pixel covers, from which on none show
local SAME, TOWN = 110, 400     -- picture units within which stops are one pier (or zeppelin tower), and within which piers are one town's

-- By the game's number for each path: what goes there, for whom, and its stops in order.
local ROUTES = {
    [241] = { "ship", "Neutral", "Ratchet", "Booty Bay" },
    [292] = { "ship", "Alliance", "Menethil Harbor", "Theramore" },
    [293] = { "elf", "Alliance", "Rut'theran Village", "Auberdine" },
    [303] = { "elf", "Alliance", "Feathermoon Stronghold", "The Forgotten Coast", "Feathermoon Stronghold" },
    [11167] = { "ship", "Alliance", "Menethil Harbor", "Southshore", "Auberdine" },
    [11391] = { "ship", "Neutral", "Gadgetzan", "Powderfuse Port" },
    [11616] = { "ship", "Alliance", "Auberdine", "Stormwind Harbor" },
    [285] = { "zeppelin", "Horde", "Grom'gol", "Orgrimmar" },
    [301] = { "zeppelin", "Horde", "Grom'gol", "Undercity" },
    [302] = { "zeppelin", "Horde", "Orgrimmar", "Undercity" },
    [11398] = { "skyblue", "Alliance", "Dalaran", "Valanaar Skydocks" },
    [11457] = { "skywhite", "Horde", "Thunder Bluff", "Valanaar" },
}

-- places: one for each pier, and for a town with several (Menethil Harbor, Auberdine) one more, the whole of it: { piers = those },
-- each of which has it as its town. That one's icon shows in place of theirs while they would lie over each other.
local routes, places = {}, {}
local waiting = {}             -- the paths still to be made, one a frame: all at once would hold up the map's opening
local boats, sky, docks   -- the frames
local view, ToCanvas

-- Courses --------------------------------------------------------------------------

-- How far one heading is from another, to the left or (below 0) the right.
local function Apart(to, from)
    return (to - from + TURNS / 2) % TURNS - TURNS / 2
end

-- The point of its course that far along.
local function Point(r, far)
    far = far % r.long
    local low, high = 1, #r.far - 1
    while low < high do
        local middle = math.floor((low + high + 1) / 2)
        if r.far[middle] <= far then low = middle else high = middle - 1 end
    end
    local part = (far - r.far[low]) / math.max(r.far[low + 1] - r.far[low], 0.001)
    return r.x[low] + (r.x[low + 1] - r.x[low]) * part, r.y[low] + (r.y[low + 1] - r.y[low]) * part
end

-- Which way one faces along its course, in headings and parts of one (0 is east, and they go round to the north), going on
-- past a whole round where it turns so far: from each step to the next, evened out over the steps about it. So it swings
-- even where it goes back the way it came. (The website's map does the same: packages/map's fleet.ts.)
local function Headings(r)
    local n = math.max(1, math.floor(r.long / STEP + 0.5))
    local turns, last = {}, 0
    local x0, y0 = Point(r, 0)
    for i = 1, n do
        local x1, y1 = Point(r, i * r.long / n)
        if (x1 - x0) ^ 2 + (y1 - y0) ^ 2 >= 1 then
            last = last + Apart(math.atan2(-(y1 - y0) / LEAN, x1 - x0) / (2 * math.pi) * TURNS, last)
        end
        turns[i], x0, y0 = last, x1, y1
    end
    local whole = turns[n] + Apart(turns[1], turns[n]) - turns[1]      -- (all it has turned by the time it is back)
    for _ = 1, 2 do
        local from, sum = turns, 0
        local function At(i) return from[(i - 1) % n + 1] + math.floor((i - 1) / n) * whole end
        turns = {}
        for i = 1 - SWING, 1 + SWING do sum = sum + At(i) end
        for i = 1, n do
            turns[i] = sum / (SWING * 2 + 1)
            sum = sum + At(i + SWING + 1) - At(i - SWING)
        end
    end
    turns[n + 1] = turns[1] + whole
    return turns
end

local function Read(path, kind)
    local data = SmoothMapAssets.living.fleet[path]
    local r = { kind = kind[1], side = kind[2], x = {}, y = {}, far = { 0 }, stops = data.stops, names = {} }
    for x, y in data.points:gmatch("(-?%d+),(-?%d+)") do
        r.x[#r.x + 1], r.y[#r.y + 1] = tonumber(x), tonumber(y)
    end
    local n = #r.x
    r.x[n + 1], r.y[n + 1] = r.x[1], r.y[1]
    for i = 1, n do
        r.far[i + 1] = r.far[i] + math.sqrt((r.x[i + 1] - r.x[i]) ^ 2 + ((r.y[i + 1] - r.y[i]) / LEAN) ^ 2) * YARD
    end
    r.long = r.far[n + 1]
    for i = 1, #r.stops do r.names[i] = kind[i + 2] end
    r.round = r.long / SPEED + STOP * #r.stops
    r.first = (path * 37) % r.round         -- (not all from their piers at once)
    r.turns = Headings(r)
    r.left, r.top, r.right, r.bottom = math.min(unpack(r.x)), math.min(unpack(r.y)), math.max(unpack(r.x)), math.max(unpack(r.y))
    return r
end

-- Where on its course something is: how far along it, the stop it is at or else the one it goes to, and where the real one is
-- known, what else Timetable:Where says.
local function Whereabouts(r, now)
    if r.live then return ns.Timetable:Where(r, now) end
    local t, from = (now + r.first) % r.round, r.far[r.stops[1]]
    for i = 1, #r.stops do
        if t < STOP then return r.far[r.stops[i]], i, i % #r.stops + 1 end
        t = t - STOP
        local to = r.far[r.stops[i % #r.stops + 1]]
        local leg = (to - r.far[r.stops[i]]) % r.long
        if leg == 0 then leg = r.long end
        if t < leg / SPEED then return (r.far[r.stops[i]] + t * SPEED) % r.long, nil, i % #r.stops + 1 end
        t = t - leg / SPEED
    end
    return from, 1, #r.stops > 1 and 2 or 1
end

-- Where one is that far along, and which way it faces. A course is straight lines with corners: it swings round them, a
-- little inside each, but keeps to its piers.
local function Along(r, far)
    local by = ROUNDS
    for _, stop in ipairs(r.stops) do
        by = math.min(by, math.abs((far - r.far[stop] + r.long / 2) % r.long - r.long / 2))
    end
    local x, y = Point(r, far)
    if by > 0 then
        local xa, ya = Point(r, far - by)
        local xb, yb = Point(r, far + by)
        x, y = (xa + 2 * x + xb) / 4, (ya + 2 * y + yb) / 4
    end
    -- (each heading is that of the middle of its step)
    local n = #r.turns - 1
    local at = (far / r.long * n - 0.5) % n
    local i = math.floor(at)
    return x, y, (r.turns[i + 1] + (r.turns[i + 2] - r.turns[i + 1]) * (at - i)) % TURNS
end

-- How far from its place the middle of its picture is, for a picture that wide, right and down.
local function Middle(kind, turn, size)
    local m, k, round = MIDDLE[kind], size / WIDE[kind], 2 * math.pi * turn / TURNS + math.pi     -- (their bows are at -x)
    local east = m[1] * math.cos(round) - m[2] * math.sin(round)
    local north = m[1] * math.sin(round) + m[2] * math.cos(round)
    return east * k, -(north * LEAN + m[3] * math.sin(math.rad(35))) * k
end

-- Tooltips -------------------------------------------------------------------------

-- Where one gets to from a stop of a route: "Southshore, then Auberdine".
local function Onward(r, stop)
    local out = {}
    for i = 1, #r.stops - 1 do
        local name = r.names[(stop + i - 1) % #r.stops + 1]
        if name ~= r.names[stop] and name ~= out[#out] then out[#out + 1] = name end
    end
    return table.concat(out, ", then ")
end

-- Whose times they are.
local function Source(about)
    GameTooltip:AddLine(about and "~ An estimate by DockWatch, until someone sees it leave" or "Times from DockWatch", 0.6, 0.6, 0.6)
end

-- What the pointer is on, for its tooltip to be kept up to date: its frame, and what writes that.
local tipped, writes, wrote

local function StopTip(self)
    tipped, writes, wrote = self, self.tip, GetTime()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.place.name)
    local lead, live, about = {}, false, false
    for _, s in ipairs(self.place.stops) do
        local line = ("%s to %s"):format(SAYS[s.route.kind], Onward(s.route, s.stop))
        if not lead[line] then
            lead[line] = true
            local leaves = ns.Timetable:Leaves(s.route, s.stop, Fleet.now)
            if leaves then
                live, about = true, about or s.route.live.about
                GameTooltip:AddDoubleLine(line, "leaves in " .. ns.Timetable:Say(s.route, leaves), 1, 1, 1, 1, 0.82, 0)
            else
                GameTooltip:AddLine(line, 1, 1, 1)
            end
        end
    end
    if live then Source(about) end
    GameTooltip:AddLine("Click to go to the other end", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function ShipTip(self)
    tipped, writes, wrote = self, self.tip, GetTime()
    local r = self.route
    local _, at, to, _, left = Whereabouts(r, Fleet.now)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(SAYS[r.kind])
    if r.live then
        local when = ns.Timetable:Say(r, left)
        if at then
            GameTooltip:AddLine("At " .. r.names[at], 1, 1, 1)
            GameTooltip:AddDoubleLine("Leaves for " .. r.names[to], when, 1, 1, 1, 1, 0.82, 0)
        else
            GameTooltip:AddLine("On its way to " .. r.names[to], 1, 1, 1)
            GameTooltip:AddDoubleLine("Arrives in", when, 1, 1, 1, 1, 0.82, 0)
        end
        Source(r.live.about)
        return GameTooltip:Show()
    end
    if at then
        GameTooltip:AddLine(("At %s, next to %s"):format(r.names[at], r.names[to]), 1, 1, 1)
    else
        GameTooltip:AddLine(("On its way to %s"):format(r.names[to]), 1, 1, 1)
    end
    GameTooltip:AddLine("Its real course, but not its real place just now", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function NoTip()
    tipped = nil
    GameTooltip:Hide()
end

-- The boats and zeppelins ----------------------------------------------------------

local function Picture(parent, layer)
    local tex = parent:CreateTexture(nil, layer)
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    return tex
end

local function CreateShip(r)
    local flies = FLIES[r.kind]
    local ship = CreateFrame("Frame", nil, flies and sky or boats)
    ship.route = r
    if flies then
        ship.shadow = Picture(ship, "BACKGROUND")
        ship.shadow:SetVertexColor(0, 0, 0)
        ship.shadow:SetAlpha(0.25)
    else
        ship.wakes = { Picture(ship, "BACKGROUND"), Picture(ship, "BACKGROUND") }
        ship.foam = 0
    end
    ship.art = Picture(ship, "ARTWORK")
    ship.art:SetPoint("CENTER")
    -- (over that: the two take turns to show, each with another heading)
    ship.next = Picture(ship, "ARTWORK")
    ship.next:SetDrawLayer("ARTWORK", 1)
    ship.next:SetPoint("CENTER")
    ship.next:SetAlpha(UNSEEN)
    ship.over = ship.next
    -- Its lamps and windows by night, over each of the two, and what they throw round it.
    for i, tex in ipairs({ ship.art, ship.next }) do
        tex.lit = Picture(ship, "OVERLAY")
        tex.lit:SetDrawLayer("OVERLAY", i)
        tex.lit:SetPoint("CENTER")
        tex.lit:Hide()
    end
    ship.pool = Picture(ship, "BACKGROUND")
    ship.pool:SetDrawLayer("BACKGROUND", 3)
    ship.pool:SetTexture(GLOW)
    ship.pool:SetBlendMode("ADD")
    ship.pool:Hide()
    if r.kind:find("^sky") then ns.Wisps:Give(ship) end
    ship:SetMouseMotionEnabled(true)
    ship:SetMouseClickEnabled(false)
    ship.tip = ShipTip
    ship:SetScript("OnEnter", ShipTip)
    ship:SetScript("OnLeave", NoTip)
    ship:Hide()
    r.ship = ship
end

-- One heading's picture, from the sheet of that size.
local function Take(tex, kind, cell, turn)
    local file = MEDIA .. kind .. "_" .. cell
    if cell == 512 then file = file .. "_" .. turn end
    tex.cell, tex.turn, tex.way = cell, turn, nil
    if tex.file ~= file then
        tex.file = file
        tex:SetTexture(file, "CLAMP", "CLAMP", "TRILINEAR")
    end
end

-- Shows that as if it had the heading it has now: turned as the ground is, which leans. (What of the sheet is at each corner
-- is turned the other way. That is off the picture's own part, but nothing is drawn so far out in any of them.)
local function Turn(tex, way)
    if tex.way and math.abs(tex.way - way) < 0.01 then return end
    tex.way = way
    local across, down, turn = 8, 4, tex.turn
    if tex.cell == 512 then across, down, turn = 1, 1, 0 end
    local u, v = (turn % across + 0.5) / across, (math.floor(turn / across) + 0.5) / down
    local by = Apart(way, tex.turn) / TURNS * 2 * math.pi
    local c, s = math.cos(by) / 2, math.sin(by) / 2
    local a, b = s / LEAN, s * LEAN
    -- (from the picture's middle, right and down: x * cos - y * sin / LEAN, x * sin * LEAN + y * cos)
    tex:SetTexCoord(
        u + (-c + a) / across, v + (-b - c) / down, u + (-c - a) / across, v + (-b + c) / down,
        u + (c + a) / across, v + (b - c) / down, u + (c - a) / across, v + (b + c) / down)
end

-- The waves a boat makes, as the website's sea works them out: they keep their shape as it goes on. Two pictures of them
-- with other foam pass into each other, and each takes the heading and the size there are now while it is unseen.
local function Wake(ship, now, turn, yard, right, down, r, g, b)
    local wide = WAKE * yard
    local cell = wide / view.perPixel
    cell = cell > 280 and 512 or cell > 90 and 256 or 64
    for n, tex in ipairs(ship.wakes) do
        local share = 0.5 + 0.5 * math.cos((now / STIRS + n / 2) * 2 * math.pi)
        if share < 0.02 or not tex.file then Take(tex, "wake" .. n, cell, math.floor(turn + 0.5) % TURNS) end
        Turn(tex, turn)
        if tex.wide ~= wide or tex.right ~= right or tex.down ~= down then
            tex.wide, tex.right, tex.down = wide, right, down
            tex:SetSize(wide, wide)
            tex:SetPoint("CENTER", -right, down)
        end
        tex:SetVertexColor(r, g, b, ship.foam * math.max(share, 0.004))
    end
end

-- The ship itself: turned through all the ways between two headings, and from one's picture into the next's. That is taken a
-- little early and loads unseen first, or the ship would blink.
local function Show(ship, route, far, turn, now)
    local art, next = ship.art, ship.next
    if ship.ready then
        local come = math.min(1, (now - ship.ready) / FADES)
        if come == 1 then
            ship.art, ship.next, ship.ready, ship.come = next, art, nil, nil
            next:SetAlpha(1)
            art:SetAlpha(UNSEEN)
            art, next = next, art
        elseif come > 0 then
            -- (the one that lies under is there whole, or the sea would show through both)
            if next == ship.over then next:SetAlpha(come) else next:SetAlpha(1) art:SetAlpha(1 - come) end
            ship.come = come
        end
    else
        local _, _, soon = Along(route, far + SPEED * 0.4)
        -- (at first, and where it has turned while out of sight, there is nothing to pass from)
        if not art.file or math.abs(Apart(soon, art.turn)) > 4 then
            Take(art, route.kind, route.cell, math.floor(turn + 0.5) % TURNS)
        elseif math.abs(Apart(soon, art.turn)) > 0.6 or route.cell ~= art.cell then
            Take(next, route.kind, route.cell, math.floor(soon + 0.5) % TURNS)
            ship.ready = now + LOAD
        end
    end
    Turn(art, turn)
    if ship.ready then Turn(next, turn) end
    if ship.shadow then
        if ship.shadow.file ~= art.file or ship.shadow.turn ~= art.turn then Take(ship.shadow, route.kind, art.cell, art.turn) end
        Turn(ship.shadow, turn)
    end
end

-- By night: over the picture there is, and over the one that comes in.
local function Lights(ship, route, turn)
    local dark, come = Fleet.dark or 0, ship.come or 0
    for i, tex in ipairs({ ship.art, ship.next }) do
        local lit, much = tex.lit, dark * (i == 1 and 1 - come or come)
        -- (the next one's is loaded with it, before it is seen)
        local on = dark > 0 and tex.file ~= nil and (i == 1 or ship.ready ~= nil)
        if lit.on ~= on then
            lit.on = on
            lit:SetShown(on)
        end
        if on then
            if lit.of ~= tex.file or lit.turn ~= tex.turn then
                lit.of = tex.file
                Take(lit, route.kind .. "_lit", tex.cell, tex.turn)
            end
            if lit.size ~= ship.size then
                lit.size = ship.size
                lit:SetSize(ship.size, ship.size)
            end
            Turn(lit, turn)
            lit:SetAlpha(math.max(much, UNSEEN))
        end
    end
    local lamp, pool = LAMPS[route.kind], ship.pool
    local much = dark * lamp[3]
    if pool.much ~= much then
        pool.much = much
        pool:SetShown(much > 0)
        pool:SetVertexColor(lamp[1][1], lamp[1][2], lamp[1][3], much)
    end
    if pool.size ~= ship.size then
        pool.size = ship.size
        local wide = lamp[2] * 2.8 * ship.size / WIDE[route.kind]
        pool:SetSize(wide, wide * 0.84)
        pool:SetPoint("CENTER", 0, -ship.size * lamp[4])
    end
end

-- The places they stop -------------------------------------------------------------

local function Place(r, stop)
    local at = r.stops[stop]
    local x, y, name = r.x[at], r.y[at], r.names[stop]
    local here, pier, near = { route = r, stop = stop }, nil, nil
    for _, p in ipairs(places) do
        local far = p.name == name and not p.piers and math.abs(p.x - x) + math.abs(p.y - y) or TOWN
        if far < SAME then pier = p elseif far < TOWN then near = p end
    end
    if pier then
        pier.stops[#pier.stops + 1] = here
        if pier.town then table.insert(pier.town.stops, here) end
        return
    end
    pier = { name = name, x = x, y = y, side = r.side, stops = { here } }
    places[#places + 1] = pier
    if not near then return end
    local town = near.town
    if not town then
        town = { name = name, side = near.side, piers = { near }, stops = { unpack(near.stops) } }
        near.town, places[#places + 1] = town, town
    end
    pier.town = town
    table.insert(town.piers, pier)
    table.insert(town.stops, here)
    town.x, town.y = 0, 0
    for _, p in ipairs(town.piers) do town.x, town.y = town.x + p.x / #town.piers, town.y + p.y / #town.piers end
end

-- Whether a town's piers are far enough from each other, as the map is now, for an icon each of that size.
local function Roomy(town, size)
    for i, p in ipairs(town.piers) do
        local x, y = ToCanvas(p.x, p.y)
        for j = i + 1, #town.piers do
            local x2, y2 = ToCanvas(town.piers[j].x, town.piers[j].y)
            if math.max(math.abs(x2 - x), math.abs(y2 - y)) < size then return false end
        end
    end
    return true
end

local function CreateStop(p)
    local button = CreateFrame("Button", nil, docks)
    button.place = p
    button:Hide()
    local art = button:CreateTexture(nil, "ARTWORK")
    art:SetAllPoints()
    -- (the game's own sign for a way to another land, in the colour of whose it is)
    art:SetAtlas("TaxiNode_Continent_" .. p.side)
    local over = button:CreateTexture(nil, "HIGHLIGHT")
    over:SetAllPoints()
    over:SetAtlas("TaxiNode_Continent_" .. p.side)
    over:SetBlendMode("ADD")
    over:SetAlpha(0.35)
    button.tip = StopTip
    button:SetScript("OnEnter", StopTip)
    button:SetScript("OnLeave", NoTip)
    button:SetScript("OnClick", function()
        -- (from a place with several, to each in turn)
        p.went = (p.went or 0) % #p.stops + 1
        local s = p.stops[p.went]
        for i = 1, #s.route.stops - 1 do
            local other = (s.stop + i - 1) % #s.route.stops + 1
            if s.route.names[other] ~= p.name then
                NoTip()
                return ns.Map:GoTo(s.route.x[s.route.stops[other]], s.route.y[s.route.stops[other]])
            end
        end
    end)
    p.button = button
end

-- boatFrame, skyFrame: on the picture, under the mist and over it; stopFrame: over the picture, not scaled with it, and
-- toCanvas gives where on that a place of the picture is.
function Fleet:Create(boatFrame, skyFrame, stopFrame, toCanvas)
    boats, sky, docks, ToCanvas = boatFrame, skyFrame, stopFrame, toCanvas
    if not (SmoothMapAssets.living and SmoothMapAssets.living.fleet) then return end
    for path in pairs(ROUTES) do
        if SmoothMapAssets.living.fleet[path] then waiting[#waiting + 1] = path end
    end
    table.sort(waiting)
    self.routes, self.places = routes, places       -- (for the test)
end

-- One more of them; its icons show with the next Update. It joins the others last: the game stops a script that takes too
-- long wherever it is, and one half made would then raise an error each frame.
local function Make()
    local path = table.remove(waiting)
    local r = Read(path, ROUTES[path])
    ns.Timetable:Give(r, path)
    CreateShip(r)
    for stop = 1, #r.stops do Place(r, stop) end
    for _, p in ipairs(places) do
        if not p.button then CreateStop(p) end
    end
    routes[#routes + 1] = r
    if view then Fleet:Update(view[1], view[2], view[3], view[4], view.perPixel) end
end

Fleet.Along, Fleet.Whereabouts, Fleet.wide = Along, Whereabouts, WIDE          -- (for Wisps.lua)

-- For the test: where one is that many seconds into its round, and the stop it is at, if any.
function Fleet:Where(r, t)
    local far, at = Whereabouts(r, t - r.first)
    local x, y, turn = Along(r, far)
    return x, y, at, turn
end

-- For the test too: where the real one is then, the stop it is at, how much of it shows and the seconds it says; and when it leaves.
function Fleet:Real(r, now)
    local far, at, _, share, left = Whereabouts(r, now)
    local x, y, turn = Along(r, far)
    return x, y, at, turn, share, left
end

function Fleet:Leaves(r, stop)
    return ns.Timetable:Leaves(r, stop, self.now)
end

-- The stops on the map now, for the names to keep out of their way: tell(x, y, size) of each.
function Fleet:Icons(tell)
    for _, p in ipairs(places) do
        if p.seen then tell(p.x, p.y, p.size) end
    end
end

function Fleet:Update(x1, y1, x2, y2, perPixel)
    view = { x1, y1, x2, y2, perPixel = perPixel }
    local show = ns.db.fleet and perPixel < FROM_FAR
    self.shown = show
    for _, r in ipairs(routes) do
        r.size = WIDE[r.kind] * math.max(LEAST * perPixel, 1 / YARD)
        -- (the smallest that is not drawn larger than it is, or hardly)
        r.cell = CELLS[#CELLS]
        for i = #CELLS, 1, -1 do
            if CELLS[i] >= r.size / perPixel * 0.9 then r.cell = CELLS[i] end
        end
        -- (one whose whole course is out of sight needs no looking for)
        local room = r.size
        r.near = show and r.right > x1 - room and r.left < x2 + room and r.bottom > y1 - room and r.top < y2 + room
        r.sleeps = 0
        if not r.near and r.ship.seen then
            r.ship.seen = false
            r.ship:Hide()
            if r.ship.wisps then ns.Wisps:Show(r.ship, false) end
        end
        -- (from so far off its mist can't be made out)
        if r.ship.wisps and r.size / perPixel <= 36 then ns.Wisps:Clear(r.ship) end
    end
    local size = ns.Doors.Size(perPixel, 32)
    -- (where only the other side can board is of no use: those have no icon, though their ships are seen on their way)
    local other = ({ Alliance = "Horde", Horde = "Alliance" })[UnitFactionGroup("player")]
    for _, p in ipairs(places) do
        if p.piers then p.roomy = Roomy(p, size) end
    end
    for _, p in ipairs(places) do
        local mine = not p.piers and not p.town or p.piers and not p.roomy or p.town and p.town.roomy
        local seen = show and p.button and mine and p.side ~= other and p.x > x1 and p.x < x2 and p.y > y1 and p.y < y2
        if p.button and p.seen ~= seen then
            p.seen = seen
            p.button:SetShown(seen)
        end
        if seen and p.size ~= size then
            p.size = size
            p.button:SetSize(size, size)
        end
        if seen then p.button:SetPoint("CENTER", docks, "TOPLEFT", ToCanvas(p.x, p.y)) end
    end
end

-- dark: how far into the night it is, 0 to 1.
function Fleet:Draw(now, elapsed, r, g, b, dark)
    self.dark = dark
    -- (the server's clock counts whole seconds: ours goes on from where that was when the map opened)
    self.ahead = self.ahead or GetServerTime() % 1000000 - now
    self.now = now + self.ahead
    if waiting[1] then Make() end
    if not (self.shown and view) then return end
    ns.Timetable:Step(routes, self.now)
    -- (its seconds count down while one looks at it)
    if tipped and now - wrote >= 0.5 then
        if tipped:IsVisible() and GameTooltip:IsOwned(tipped) then writes(tipped) else tipped = nil end
    end
    for i, route in ipairs(routes) do
        if route.near and now >= route.sleeps then self:Sail(i, route, now, elapsed, r, g, b) end
    end
end

-- One of them, whose course comes through the view.
function Fleet:Sail(i, route, now, elapsed, r, g, b)
    local far, at, _, share, _, gone = Whereabouts(route, self.now)
    local x, y, turn = Along(route, far)
    local ship, room = route.ship, route.size
    local right, down = Middle(route.kind, turn, room)
    x, y = x + right, y + down
    local seen = x > view[1] - room and x < view[3] + room and y > view[2] - room and y < view[4] + room
    if ship.seen ~= seen then
        ship.seen = seen
        ship:SetShown(seen)
        if ship.wisps then ns.Wisps:Show(ship, seen) end
    end
    -- (one out of sight is looked for again before it can have come into it; from far off one in sight needs a while to get
    -- a quarter of a pixel further. Not while one picture passes into the next.)
    route.sleeps = now + (not seen and 0.5 or ship.ready and 0 or math.min(0.1, view.perPixel * 0.25 * YARD / SPEED))
    elapsed = now - (route.sailed or now)
    route.sailed = now
    if seen then
        -- (a real one is gone from one side of the sea, and there on the other)
        share = share or 1
        if ship.share ~= share then
            ship.share = share
            ship:SetAlpha(share)
        end
        -- (a zeppelin hangs in the wind, a boat rides the swell a little)
        y = y + room * (ship.shadow and 0.02 or 0.004) * math.sin(now * 1.1 + i)
        ship:SetPoint("CENTER", ship:GetParent(), "TOPLEFT", x, -y)
        if ship.size ~= room then
            ship.size = room
            ship:SetSize(room * 0.6, room * 0.4)
            ship.art:SetSize(room, room)
            ship.next:SetSize(room, room)
            if ship.shadow then
                ship.shadow:SetSize(room * 0.8, room * 0.8)
                ship.shadow:SetPoint("CENTER", room * 0.22, -room * 0.42)
            end
        end
        Show(ship, route, far, turn, now)
        Lights(ship, route, turn)
        if ship.wisps and room / view.perPixel > 36 then ns.Wisps:Draw(ship, route, i, self.now, far, at, r, g, b, share, gone) end
        if ship.r ~= r or ship.g ~= g or ship.b ~= b then
            ship.r, ship.g, ship.b = r, g, b
            ship.art:SetVertexColor(r, g, b)
            ship.next:SetVertexColor(r, g, b)
        end
        if ship.wakes then
            -- (it comes as the boat gets under way, and dies down at the pier)
            ship.foam = ship.foam + ((at and 0 or 1) - ship.foam) * (1 - math.exp(-0.7 * math.min(elapsed, 1)))
            Wake(ship, now + i, turn, room / WIDE[route.kind], right, down, r, g, b)
        end
    end
end
