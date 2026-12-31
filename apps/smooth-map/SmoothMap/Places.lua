local _, ns = ...

-- The places that open: the cities with their roofs off, and every mine and
-- cave under the land. One opens while the pointer is on it, and for as long
-- as the character is in it, whatever else is pointed at. A light goes in at
-- its gates and runs through its rooms, and what it has come to stays open.
--
-- An addon has no shaders, so how far that light has come is baked: a sheet
-- of pictures for each place (Smooth Map Assets' places.py), laid as a mask
-- so that one of them covers the place's box, two at a time so that the one
-- passes into the next.
--
-- SmoothMapAssets.places:
--   steps, rooms, gutter    on each sheet, across by down pictures from 0: the
--                           steps of the light, then the rooms alone. The
--                           pixels round each. (across, down: 4 if not told)
--   [n] = { id, x, y, w, h (its box, in picture units), name,
--           cell     pixels a picture of its sheet has each way
--           city     true: its art is Relief's, by levels
--           sheet    { which of the caves' sheets, left, right, top, bottom }
--           town     the map the game shows in it
--           line     { x, y, x, y, ... }: the outline it opens in, of a city that
--                    opens a quarter at a time; its box reaches over others'
--           grid     rows of "#" where it lies in its box, for a building
--                    one goes into from the land
--           air      true: the game doesn't take one for indoors there
--           floors   { column, row, columns, rows, lowest height, text }:
--                    where its floors lie under the land, in cells of CELLS
--                    to a game tile. The text has three characters for each floor: how
--                    many cells on from the last, and its height in half
--                    yards (Relief.lua has how they are read) } }

local Places = {}
ns.Places = Places

local FOLDER = "Interface\\AddOns\\SmoothMapAssets\\Places\\"
local LIVING = "Interface\\AddOns\\SmoothMapAssets\\Living\\"
local OPENS, SHUTS = 1.5, 0.45  -- seconds, and the share of them in which it closes
local WIDTH = 0.05              -- of the view's width: from further off one stays shut under the pointer
local LEAST = 24                -- screen pixels: and one the character is in, when it is narrower
local WAITS = 1.5               -- seconds its pictures are waited for
local HOLDS = 2                 -- seconds one is still taken to be in a cave after the game has said otherwise
local BESIDE = 2                -- cells beside a floor that count as on it
local WITHIN = 0.85             -- how much of a cave's light is left by night
local UNSEEN = 0.004            -- so faint a picture is loaded, but not seen
local TILE, CELLS = 512, 128
local YARDS, GRID_X, GRID_Y = 1600 / 3, 17, 6           -- (Relief.lua's)

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

-- Which there are ----------------------------------------------------------------

local list, named = {}, {}
local tiles, grounds, towns = {}, {}, {}                -- by game tile of the picture, by that of the floors, and by the game's map

local function Put(index, x1, y1, x2, y2, place)
    for i = floor(x1), floor(x2) do
        for j = floor(y1), floor(y2) do
            local key = i * 1000 + j
            index[key] = index[key] or {}
            table.insert(index[key], place)
        end
    end
end

function Places:Use(data, cities)
    self.data = data
    local art = {}
    for _, city in ipairs(cities or {}) do art[city.name] = city end
    for _, place in ipairs(data or {}) do
        place.art = art[place.id]
        if place.sheet or place.art then
            list[#list + 1], named[place.id] = place, place
            Put(tiles, place.x / TILE, place.y / TILE, (place.x + place.w) / TILE, (place.y + place.h) / TILE, place)
            if place.town then
                towns[place.town] = towns[place.town] or {}
                table.insert(towns[place.town], place)
            end
            local f = place.floors
            if f then Put(grounds, (f[1] - 1) / CELLS, (f[2] - 1) / CELLS, (f[1] + f[3]) / CELLS, (f[2] + f[4]) / CELLS, place) end
        end
    end
    self.list = list
end

-- Whether a point lies in an outline.
local function InLine(line, x, y)
    local is, bx, by = false, line[#line - 1], line[#line]
    for i = 1, #line, 2 do
        local ax, ay = line[i], line[i + 1]
        if (ay > y) ~= (by > y) and x < (bx - ax) * (y - ay) / (by - ay) + ax then is = not is end
        bx, by = ax, ay
    end
    return is
end
Places.InLine = InLine          -- (for the test)

-- The place at a point of the picture, or nil: of several the one whose
-- middle is nearest for its size, as caves lie side by side, but a city's
-- quarter by its outline.
function Places:At(x, y)
    local best, nearest
    for _, p in ipairs(tiles[floor(x / TILE) * 1000 + floor(y / TILE)] or {}) do
        local off = max(abs((x - p.x) / p.w - 0.5), abs((y - p.y) / p.h - 0.5))
        if p.line then off = InLine(p.line, x, y) and 0 or 1 end
        if off <= 0.5 and (not best or off < nearest) then best, nearest = p, off end
    end
    return best
end

-- Where the character is ---------------------------------------------------------

local DIGIT = {}
do
    local n = 0
    for c = 32, 126 do
        if c ~= 34 and c ~= 92 then
            DIGIT[c] = n
            n = n + 1
        end
    end
end

-- A place's floors: [cell] = height, or { height, ... } of several over one another, read the first time it is asked about.
function Places:FloorsOf(place)
    if place.known then return place.known end
    local known, low, text = {}, place.floors[5], place.floors[6]
    local cell, at = 0, 1
    while at <= #text do
        local on = DIGIT[text:byte(at)]
        cell = cell + on
        if on == 92 then
            at = at + 1
        else
            local a, b = text:byte(at + 1, at + 2)
            local height, there = low + (DIGIT[a] * 93 + DIGIT[b]) / 2, known[cell]
            -- (nearly all have one: a table for each was most of the memory the whole addon took)
            if not there then known[cell] = height
            elseif type(there) == "table" then there[#there + 1] = height
            else known[cell] = { there, height } end
            at = at + 3
        end
    end
    place.known = known
    return known
end

-- The height of a place's floor at a cell or next to it, and how far off
-- that is: of floors over one another the one nearest to a height.
local function FloorAt(place, col, row, height)
    local f = place.floors
    -- (not over its box: its floors needn't be read to know that)
    if col < f[1] - BESIDE or col >= f[1] + f[3] + BESIDE or row < f[2] - BESIDE or row >= f[2] + f[4] + BESIDE then return end
    local known = Places:FloorsOf(place)
    local best, off, far
    for v = -BESIDE, BESIDE do
        for u = -BESIDE, BESIDE do
            local c, r = col + u - f[1], row + v - f[2]
            local here = c >= 0 and c < f[3] and r >= 0 and known[r * f[3] + c]
            for n = 1, here and (type(here) == "table" and #here or 1) or 0 do
                local z = type(here) == "table" and here[n] or here
                local aside, apart = abs(u) + abs(v), abs(z - height)
                if not best or aside < off or aside == off and apart < far then best, off, far = z, aside, apart end
            end
        end
    end
    return best, off
end

-- The cell of the floors' grid that a position in the world is in, and how far into it.
local function Cell(map, x, y)
    return (32 - y / YARDS + map.dx + GRID_X) * CELLS, (32 - x / YARDS + map.dy + GRID_Y) * CELLS
end

-- While the character is in a cave: the height of its floor at a position in the world, or nil where it has none. (Whoever
-- is there with them, and what is marked there, is taken to be in it too: the game doesn't say.)
function Places:Floor(continent, x, y)
    local p, map = self.inside, ns.Relief.maps[continent]
    if not (p and p.floors and self.height and map) then return end
    local col, row = Cell(map, x, y)
    return (FloorAt(p, floor(col), floor(row), self.height))
end

-- The height of a cave's floor at a position in the world, whether or not anyone is in it; nil where there is none under it. Of
-- several over one another, the one nearest to height, or else to the land.
function Places:Under(continent, x, y, height)
    local map = ns.Relief.maps[continent]
    local col, row = Cell(map, x, y)
    height = height or ns.Relief:Height(continent, x, y)
    local best, least = nil, BESIDE + 1
    for _, p in ipairs(grounds[floor(col / CELLS) * 1000 + floor(row / CELLS)] or {}) do
        local at, off = FloorAt(p, floor(col), floor(row), height)
        if at and off < least then best, least = at, off end
    end
    return best
end

-- Whether the game's map is that of a city that opens (Ironforge, Undercity): what is in it stands on its floors, not on the land
-- over it.
function Places:Town(uiMap)
    return towns[uiMap] ~= nil
end

-- Lets go of all floors read so far: every entrance has asked for its own by the time the map is made.
function Places:Forget()
    for _, p in ipairs(self.list) do p.known = nil end
end

-- The place the character is in, and the height of its floor there where
-- that lies under the land. uiMap: the map the game has for them; continent
-- and x, y: where they are in the world. The game doesn't say how high one
-- is, but whether one is indoors, which over a cave one is not.
function Places:Within(uiMap, continent, x, y)
    if towns[uiMap] then
        -- (in a city of quarters, the one one is in; between two of them, on a bridge, still the last)
        local here = towns[uiMap]
        local px, py = ns.Relief:ToPicture(continent, x, y)
        local best = not here[1].line and here[1] or self.inside and self.inside.town == uiMap and self.inside or nil
        for _, p in ipairs(here) do if p.line and px and InLine(p.line, px, py) then best = p end end
        self.inside, self.height = best, nil
        return best
    end
    local map = ns.Relief.maps[continent]
    if not map then return end
    local indoors = IsIndoors()
    local col, row = Cell(map, x, y)
    local best, height, nearest
    for _, p in ipairs(grounds[floor(col / CELLS) * 1000 + floor(row / CELLS)] or {}) do
        if indoors or p.air then
            -- (gone in at a gate, one is on the floor nearest to the land; from there on, on the one nearest to the last)
            local z, off = FloorAt(p, floor(col), floor(row), p == self.inside and self.height or ns.Relief:Height(continent, x, y))
            if z and (not best or off < nearest or off == nearest and p == self.inside) then best, height, nearest = p, z, off end
        end
    end
    if not best then
        local px, py = ns.Relief:ToPicture(continent, x, y)
        for _, p in ipairs(tiles[floor(px / TILE) * 1000 + floor(py / TILE)] or {}) do
            local line = p.grid and (indoors or p.air) and p.grid[floor((py - p.y) / p.h * #p.grid) + 1]
            if line and px >= p.x and line:sub(floor((px - p.x) / p.w * #line) + 1):sub(1, 1) == "#" then best = p end
        end
    end
    local now, was = GetTime(), self.inside
    -- (some corners of a cave count as outdoors: one is still in it for a moment, or it would shut and open again)
    if not best and was and was.floors and self.height and now - self.seen < HOLDS then
        local f = was.floors
        if col > f[1] and col < f[1] + f[3] and row > f[2] and row < f[2] + f[4] then return was, self.height end
    end
    self.inside, self.height = best, height
    if best then self.seen = now end
    return best, height
end

-- One that is open ----------------------------------------------------------------

local Open = {}
Open.__index = Open

local function Soft(tex)
    tex:SetSnapToPixelGrid(false)
    tex:SetTexelSnappingBias(0)
    return tex
end

-- The masks a frame needs: how far the light has come, at this step and at the next, and the place's own shape.
local function Masks(frame)
    return { Soft(frame:CreateMaskTexture()), Soft(frame:CreateMaskTexture()), cover = Soft(frame:CreateMaskTexture()) }
end

local function CreateOpen(parent)
    local art = CreateFrame("Frame", nil, parent)
    art:SetAllPoints()
    art:SetFrameLevel(parent:GetFrameLevel())
    local over = CreateFrame("Frame", nil, parent)
    over:SetAllPoints()
    over:SetFrameLevel(parent:GetFrameLevel() + 1)
    local o = setmetatable({ art = art, over = over, level0 = parent:GetFrameLevel(), raised = false, come = 0, masks = { Masks(art), Masks(over) }, pics = {}, lamps = {}, whole = {}, rooms = {}, glow = {} }, Open)
    o.room = Soft(art:CreateMaskTexture())
    for i = 1, 2 do
        -- A city's pictures, and its lights by night.
        o.pics[i] = ns.Ground.CreatePool(art, "BACKGROUND", "BLEND")
        o.lamps[i] = ns.Ground.CreatePool(over, "ARTWORK", "ADD")
        -- (the shape first: the simulator goes by the first mask only)
        o.pics[i].masks = { o.masks[1].cover, o.masks[1][i] }
        o.lamps[i].masks = { o.masks[2].cover, o.masks[2][i] }
        -- A cave's one picture, and that once more for its rooms, which the night leaves light.
        o.whole[i], o.rooms[i] = Soft(art:CreateTexture(nil, "BACKGROUND", nil, i)), Soft(art:CreateTexture(nil, "BACKGROUND", nil, i + 2))
        o.whole[i]:AddMaskTexture(o.masks[1][i])
        o.rooms[i]:AddMaskTexture(o.room)
        o.rooms[i]:AddMaskTexture(o.masks[1][i])
        -- The warm light that goes ahead.
        o.glow[i] = Soft(over:CreateTexture(nil, "OVERLAY"))
        o.glow[i]:SetBlendMode("ADD")
        o.glow[i]:AddMaskTexture(o.masks[2].cover)
        for _, tex in ipairs({ o.whole[i], o.rooms[i], o.glow[i] }) do tex:Hide() end
    end
    return o
end

local function OnBox(region, parent, p)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", parent, "TOPLEFT", p.x, -p.y)
    region:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", p.x + p.w, -(p.y + p.h))
end

-- Lays a sheet so that picture n of it (from 0) covers the place's box.
local function Lay(mask, parent, p, n)
    if mask.place == p and mask.n == n then return end
    mask.place, mask.n = p, n
    local gutter = Places.data.gutter
    local across, down = Places.data.across or 4, Places.data.down or 4
    local kx, ky = p.w / (p.cell - 2 * gutter), p.h / (p.cell - 2 * gutter)
    local x, y = p.x - (n % across * p.cell + gutter) * kx, p.y - (floor(n / across) * p.cell + gutter) * ky
    mask:ClearAllPoints()
    mask:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    mask:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", x + across * p.cell * kx, -(y + down * p.cell * ky))
end

local CLAMP = "CLAMPTOBLACKADDITIVE"
function Open:Take(place)
    self.place, self.come, self.waited, self.level = place, 0, 0, nil
    local light = FOLDER .. "light\\" .. place.id
    for k, frame in ipairs({ self.art, self.over }) do
        for i = 1, 2 do self.masks[k][i]:SetTexture(light, CLAMP, CLAMP) end
        local cover = self.masks[k].cover
        if place.city then
            cover:SetTexture(LIVING .. "cover\\" .. place.id, CLAMP, CLAMP)
            OnBox(cover, frame, place)
            cover.place = nil
        else
            cover:SetTexture(light, CLAMP, CLAMP)
            Lay(cover, frame, place, Places.data.steps - 1)
        end
    end
    for i = 1, 2 do
        self.glow[i]:SetTexture(light, "CLAMP", "CLAMP")
        OnBox(self.glow[i], self.over, place)
        self.glow[i].n = nil
        local s = place.sheet
        if s then
            self.room:SetTexture(light, CLAMP, CLAMP)
            Lay(self.room, self.art, place, Places.data.rooms)
            for _, tex in ipairs({ self.whole[i], self.rooms[i] }) do
                tex:SetTexture(FOLDER .. "caves_" .. s[1], "CLAMP", "CLAMP", "TRILINEAR")
                tex:SetTexCoord(s[2], s[3], s[4], s[5])
                OnBox(tex, self.art, place)
            end
        end
    end
end

local function Loaded(tex)
    return not tex.IsObjectLoaded or tex:IsObjectLoaded()
end
function Open:Ready()
    if not Loaded(self.masks[1][1]) then return false end
    if self.place.sheet then return Loaded(self.whole[1]) end
    for _, tex in pairs(self.pics[1].active) do
        if not Loaded(tex) then return false end
    end
    return true
end

-- A city's pictures at the level that goes with the zoom, only those in view: the largest are a hundred. Those of the next
-- step are there only while it opens.
function Open:Tiles(both, perPixel, v)
    local city, R, living = self.place.art, ns.Relief, SmoothMapAssets.living
    local level = R:CityLevel(city, perPixel)
    if level == self.level and both == self.both and not self.moved then return end
    self.level, self.both, self.moved = level, both, nil
    local x1, y1 = max(city.x, v[1]), max(city.y, v[2])
    local x2, y2 = min(city.x + city.w, v[3]), min(city.y + city.h, v[4])
    local lights = living and living.open[city.name]
    local lit = ns.Ground.NightLevel(lights, level)
    for i = 1, 2 do
        local pool, lamps, shown, shine = self.pics[i], self.lamps[i], {}, {}
        if i == 1 or both then
            R:ForTextures(level, x1, y1, x2, y2, function(col, row, ...)
                local key = level .. ":" .. col .. ":" .. row
                shown[key] = true
                if pool.active[key] then return end
                local file, near, far = R:File(level, col, row, city)
                pool:Place(key, file, near, far, i, ...)
            end, city)
            if lit then
                R:ForTextures(lit, x1, y1, x2, y2, function(col, row, ...)
                    local key = lit .. ":" .. col .. ":" .. row
                    local _, near, far = R:File(lit, col, row)
                    lamps:PlaceIn(shine, "night", "open_" .. city.name .. "_" .. lit .. "_" .. col .. "_" .. row, key, ("%snight\\open\\%s\\%d\\%d_%d"):format(LIVING, city.name, lit, col, row), near, far, 0, ...)
                end, { levels = lights })
            end
        end
        pool:Keep(shown)
        lamps:Keep(shine)
    end
end

local function Show(tex, alpha)
    local on = alpha > 0
    if tex.on ~= on then
        tex.on = on
        tex:SetShown(on)
    end
    if on and tex.much ~= alpha then
        tex.much = alpha
        tex:SetAlpha(alpha)
    end
end

function Open:Close()
    for i = 1, 2 do
        self.pics[i]:Keep()
        self.lamps[i]:Keep()
        Show(self.whole[i], 0)
        Show(self.rooms[i], 0)
        Show(self.glow[i], 0)
    end
    self.place, self.come, self.level = nil, 0, nil
end

-- wanted: whether it is to be open.
function Open:Step(elapsed, wanted, perPixel, view)
    local p, data = self.place, Places.data
    if self.come == 0 and not wanted then return self:Close() end
    if self.come == 0 then
        self.waited = self.waited + elapsed
        if self.asked and (self:Ready() or self.waited > WAITS) then self.come = 0.0001 end
    else
        self.come = max(0, min(1, self.come + min(elapsed, 0.05) / OPENS * (wanted and 1 or -1 / SHUTS)))
        if self.come == 0 then return self:Close() end
    end
    self.asked = true
    -- Between two steps: the last whole one shows, and the next comes in over it.
    local at = self.come * data.steps
    local n = min(floor(at), data.steps)
    local share = at - n
    local first, second = max(n, 1) - 1, min(n, data.steps - 1)
    local a, b = n == 0 and UNSEEN or 1, self.come == 1 and 0 or max(share, UNSEEN)
    Lay(self.masks[1][1], self.art, p, first)
    Lay(self.masks[1][2], self.art, p, second)
    Lay(self.masks[2][1], self.over, p, first)
    Lay(self.masks[2][2], self.over, p, second)
    local r, g, bl, lamps, dark = Places.r or 1, Places.g or 1, Places.b or 1, Places.lamps or 0, (Places.dark or 0) * WITHIN
    if p.art then
        self:Tiles(b > 0, perPixel, view)
        for i = 1, 2 do self.pics[i]:Tint(r, g, bl) end
        self.pics[1]:Fade(a)
        self.pics[2]:Fade(b)
        -- (light that is added: the two steps' shares have to be one together)
        self.lamps[1]:Fade(n == 0 and 0 or lamps * (1 - (b > 0 and share or 0)))
        self.lamps[2]:Fade(lamps * share)
    else
        for i = 1, 2 do
            local tex, alpha = self.whole[i], i == 1 and a or b
            if tex.r ~= r or tex.g ~= g or tex.b ~= bl then
                tex.r, tex.g, tex.b = r, g, bl
                tex:SetVertexColor(r, g, bl)
            end
            Show(tex, alpha)
            Show(self.rooms[i], alpha * dark)
        end
    end
    for i = 1, 2 do
        local picture = i == 1 and first or second
        local glow, strong = self.glow[i], self.come == 1 and 0 or i == 1 and (n == 0 and 0 or 1 - share) or share
        if glow.n ~= picture and strong > 0 then
            glow.n = picture
            local across, down = data.across or 4, data.down or 4
            local x, y, wide, tall = picture % across * p.cell, floor(picture / across) * p.cell, across * p.cell, down * p.cell
            glow:SetTexCoord((x + data.gutter) / wide, (x + p.cell - data.gutter) / wide, (y + data.gutter) / tall, (y + p.cell - data.gutter) / tall)
        end
        Show(glow, strong)
    end
end

-- All of it ------------------------------------------------------------------------

function Places:Create(frame)
    if not self.data then return end
    self.under, self.pointed = CreateOpen(frame), CreateOpen(frame)     -- the one the character is in, and the one pointed at
end

-- As the view moves.
function Places:Update()
    if not self.data then return end
    self.under.moved, self.pointed.moved = true, true
end

-- The sky's colour, how much of the lamps' light shows, and how dark it is.
function Places:Light(r, g, b, lamps, dark)
    self.r, self.g, self.b, self.lamps, self.dark = r, g, b, lamps, dark
end

-- Over the fog of war's paper, if any lies on the open place: a city's mountain, or a hill, may be of two parts of a zone, and the
-- one not found yet lay across the streets (Jordan saw it on Ironforge). Not where all of it is under the paper and only the
-- pointer is there, which would show what isn't found; and else where it always is, under the mist and the boats.
local RAISED = 11               -- levels up: Map.lua's Create keeps two free there
local function Raise(open, inside)
    local p, stamp = open.place, ns.Fog.stamp
    if open.raisedFor == p and open.stamp == stamp and open.inside == inside then return end
    open.raisedFor, open.stamp, open.inside = p, stamp, inside
    local up = false
    if p then
        local under, found = ns.Fog:Over(p.x, p.y, p.w, p.h)
        up = under and (found or inside)
    end
    if open.raised == up then return end
    open.raised = up
    local level = open.level0 + (up and RAISED or 0)
    open.art:SetFrameLevel(level)
    open.over:SetFrameLevel(level + 1)
end

local function Turn(open, wanted, elapsed, perPixel, view)
    -- One at a time: the one shown closes before another opens.
    if not open.place and wanted then
        open.asked = nil
        open:Take(wanted)
    end
    if open.place then open:Step(elapsed, open.place == wanted, perPixel, view) end
end

-- Every frame: over is the place pointed at, inside the one the character is in, or nil.
function Places:Step(elapsed, over, inside, viewWidth, perPixel, view)
    if not self.data then return end
    if inside and inside.w / perPixel < LEAST then inside = nil end
    if over and over.w < viewWidth * WIDTH then over = nil end
    if over == inside then over = nil end
    -- (gone into while it was pointed at, or the other way round: it stays open, and only its part changes)
    if inside and self.pointed.place == inside or over and self.under.place == over then
        self.under, self.pointed = self.pointed, self.under
    end
    Turn(self.under, inside, elapsed, perPixel, view)
    Turn(self.pointed, over, elapsed, perPixel, view)
    -- (left again, it stays where it is until it has closed, or it would be gone under the paper at once)
    local under = self.under
    Raise(under, under.place ~= nil and (under.place == inside or under.raisedFor == under.place and under.inside == true))
    Raise(self.pointed, false)
end

function Places:Find(id)
    return named[id]
end

-- Whether a place is open, and how far, 0 to 1.
-- How far a city is open, 0 to 1, whichever of its parts it is.
function Places:Opened(town)
    local most = 0
    for _, open in ipairs({ self.under, self.pointed }) do
        if open.place and open.place.town == town then most = math.max(most, open.come) end
    end
    return most
end

function Places:Share(id)
    for _, open in ipairs({ self.under, self.pointed }) do
        if open.place and open.place.id == id then return open.come end
    end
    return 0
end
