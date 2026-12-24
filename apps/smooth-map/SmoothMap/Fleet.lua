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
-- the server's clock, so that all players see the same.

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
local WIDE = { ship = 150.56, elf = 135.57, zeppelin = 93.41 }
local MIDDLE = { ship = { -7.07, 0.62, 26.01 }, elf = { -1.11, -3.94, 24.03 }, zeppelin = { -7.65, -7.78, 1.24 } }
local LEAST = 0.4               -- screen pixels a yard of them is at least: from far off they are over their true size
local UNSEEN, LOAD = 0.004, 0.3   -- so faint a picture is loaded but not seen; and the seconds it gets for that
local WAKE = 400                -- yards the wakes' pictures are wide, the boat's own middle at theirs (fleet_wake.mjs)
local STIRS = 2.6               -- seconds one of a wake's two pictures takes to pass into the other and back
local FROM_FAR = 45             -- picture units a screen pixel covers, from which on none show
local SAME = 260                -- picture units within which stops are one place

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
    [11398] = { "zeppelin", "Alliance", "Dalaran", "Valanaar Skydocks" },
    [11457] = { "zeppelin", "Horde", "Thunder Bluff", "Valanaar" },
}

local routes, places = {}, {}
local waiting = {}             -- the paths still to be made, one a frame: all at once would hold up the map's opening
local boats, sky, docks   -- the frames
local view, ToCanvas

-- Courses --------------------------------------------------------------------------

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
    return r
end

-- Where on its course something is: how far along it, and the stop it is at or else the one it goes to.
local function Whereabouts(r, now)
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

-- The place that far along, and the way one faces there.
local function Along(r, far)
    local low, high = 1, #r.far - 1
    while low < high do
        local middle = math.floor((low + high + 1) / 2)
        if r.far[middle] <= far then low = middle else high = middle - 1 end
    end
    local part = (far - r.far[low]) / math.max(r.far[low + 1] - r.far[low], 0.001)
    local dx, dy = r.x[low + 1] - r.x[low], (r.y[low + 1] - r.y[low]) / LEAN
    return r.x[low] + dx * part, r.y[low] + dy * LEAN * part, math.floor(math.atan2(-dy, dx) / (2 * math.pi) * TURNS + 0.5) % TURNS
end

-- How far from its place the middle of its picture is, for a picture that wide, right and down.
local function Middle(kind, turn, size)
    local m, k, round = MIDDLE[kind], size / WIDE[kind], 2 * math.pi * turn / TURNS + math.pi     -- (their bows are at -x)
    local east = m[1] * math.cos(round) - m[2] * math.sin(round)
    local north = m[1] * math.sin(round) + m[2] * math.cos(round)
    return east * k, -(north * LEAN + m[3] * math.sin(math.rad(35))) * k
end

-- Tooltips -------------------------------------------------------------------------

local GOES = { ship = "boat", elf = "boat", zeppelin = "zeppelin" }

-- Where one gets to from a stop of a route: "Southshore, then Auberdine".
local function Onward(r, stop)
    local out = {}
    for i = 1, #r.stops - 1 do
        local name = r.names[(stop + i - 1) % #r.stops + 1]
        if name ~= r.names[stop] and name ~= out[#out] then out[#out + 1] = name end
    end
    return table.concat(out, ", then ")
end

local function StopTip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.place.name)
    local lead = {}
    for _, s in ipairs(self.place.stops) do
        local line = ("%s to %s"):format(GOES[s.route.kind] == "boat" and "Boat" or "Zeppelin", Onward(s.route, s.stop))
        if not lead[line] then
            lead[line] = true
            GameTooltip:AddLine(line, 1, 1, 1)
        end
    end
    GameTooltip:AddLine("Click to go to the other end", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function ShipTip(self)
    local r = self.route
    local _, at, to = Whereabouts(r, Fleet.now)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(r.kind == "zeppelin" and "Zeppelin" or "Boat")
    if at then
        GameTooltip:AddLine(("At %s, next to %s"):format(r.names[at], r.names[to]), 1, 1, 1)
    else
        GameTooltip:AddLine(("On its way to %s"):format(r.names[to]), 1, 1, 1)
    end
    GameTooltip:AddLine("Its real course, but not its real place just now", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function NoTip()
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
    local flies = r.kind == "zeppelin"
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
    ship.next = Picture(ship, "ARTWORK")
    ship.next:SetPoint("CENTER")
    ship.next:SetAlpha(UNSEEN)
    ship:SetMouseMotionEnabled(true)
    ship:SetMouseClickEnabled(false)
    ship:SetScript("OnEnter", ShipTip)
    ship:SetScript("OnLeave", NoTip)
    ship:Hide()
    r.ship = ship
end

-- The heading's picture, from the sheet of that size.
local function Turn(tex, kind, cell, turn)
    local across, down, file = 8, 4, MEDIA .. kind .. "_" .. cell
    if cell == 512 then
        across, down, file, turn = 1, 1, file .. "_" .. turn, 0
    end
    if tex.file ~= file then
        tex.file = file
        tex:SetTexture(file, "CLAMP", "CLAMP", "TRILINEAR")
    end
    local u, v = turn % across / across, math.floor(turn / across) / down
    tex:SetTexCoord(u, u + 1 / across, v, v + 1 / down)
end

-- The waves a boat makes, as the website's sea works them out: they keep their shape as it goes on. Two pictures of them
-- with other foam pass into each other, and each takes the heading and the size there are now while it is unseen.
local function Wake(ship, now, turn, yard, right, down, r, g, b)
    local wide = WAKE * yard
    local cell = wide / view.perPixel
    cell = cell > 280 and 512 or cell > 90 and 256 or 64
    for n, tex in ipairs(ship.wakes) do
        local share = 0.5 + 0.5 * math.cos((now / STIRS + n / 2) * 2 * math.pi)
        if share < 0.02 or not tex.file then Turn(tex, "wake" .. n, cell, turn) end
        if tex.wide ~= wide or tex.right ~= right or tex.down ~= down then
            tex.wide, tex.right, tex.down = wide, right, down
            tex:SetSize(wide, wide)
            tex:SetPoint("CENTER", -right, down)
        end
        tex:SetVertexColor(r, g, b, ship.foam * math.max(share, 0.004))
    end
end

-- The places they stop -------------------------------------------------------------

local function Place(r, stop)
    local at = r.stops[stop]
    local x, y, name = r.x[at], r.y[at], r.names[stop]
    for _, p in ipairs(places) do
        if p.name == name and math.abs(p.x - x) + math.abs(p.y - y) < SAME then
            p.stops[#p.stops + 1] = { route = r, stop = stop }
            return
        end
    end
    places[#places + 1] = { name = name, x = x, y = y, side = r.side, stops = { { route = r, stop = stop } } }
end

local function CreateStop(p)
    local button = CreateFrame("Button", nil, docks)
    button.place = p
    button:SetSize(32, 32)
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

-- One more of them; its icons show with the next Update.
local function Make()
    local path = table.remove(waiting)
    local r = Read(path, ROUTES[path])
    routes[#routes + 1] = r
    CreateShip(r)
    for stop = 1, #r.stops do Place(r, stop) end
    for _, p in ipairs(places) do
        if not p.button then CreateStop(p) end
    end
    if view then Fleet:Update(view[1], view[2], view[3], view[4], view.perPixel) end
end

-- For the test: where one is that many seconds into its round, and the stop it is at, if any.
function Fleet:Where(r, t)
    local far, at = Whereabouts(r, t - r.first)
    local x, y = Along(r, far)
    return x, y, at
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
        if not show then r.ship:Hide() end
    end
    for _, p in ipairs(places) do
        local seen = show and p.x > x1 and p.x < x2 and p.y > y1 and p.y < y2
        p.button:SetShown(seen)
        if seen then p.button:SetPoint("CENTER", docks, "TOPLEFT", ToCanvas(p.x, p.y)) end
    end
end

function Fleet:Draw(now, elapsed, r, g, b)
    -- (the server's clock counts whole seconds: ours goes on from where that was when the map opened)
    self.ahead = self.ahead or GetServerTime() % 1000000 - now
    self.now = now + self.ahead
    if waiting[1] then Make() end
    if not (self.shown and view) then return end
    for i, route in ipairs(routes) do
        local far, at = Whereabouts(route, self.now)
        local x, y, turn = Along(route, far)
        local ship, room = route.ship, route.size
        local right, down = Middle(route.kind, turn, room)
        x, y = x + right, y + down
        local seen = x > view[1] - room and x < view[3] + room and y > view[2] - room and y < view[4] + room
        ship:SetShown(seen)
        if seen then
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
            if ship.ready and now >= ship.ready then
                ship.art, ship.next, ship.ready = ship.next, ship.art, nil
                ship.art:SetAlpha(1)
                ship.next:SetAlpha(UNSEEN)
            end
            if not ship.ready and (turn ~= ship.turn or route.cell ~= ship.cell) then
                -- (its next picture loads unseen before it takes the place of the last, or the ship would blink)
                if ship.turn then ship.ready = now + LOAD end
                ship.turn, ship.cell = turn, route.cell
                Turn(ship.turned and ship.next or ship.art, route.kind, route.cell, turn)
                ship.turned = true
                if ship.shadow then Turn(ship.shadow, route.kind, route.cell, turn) end
            end
            ship.art:SetVertexColor(r, g, b)
            ship.next:SetVertexColor(r, g, b)
            if ship.wakes then
                -- (it comes as the boat gets under way, and dies down at the pier)
                ship.foam = ship.foam + ((at and 0 or 1) - ship.foam) * (1 - math.exp(-0.7 * math.min(elapsed, 1)))
                Wake(ship, now + i, turn, room / WIDE[route.kind], right, down, r, g, b)
            end
        end
    end
end
