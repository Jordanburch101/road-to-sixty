local _, ns = ...

-- The painted relief map (#283): where a game position lands on the picture,
-- how high the ground is there, and which textures a view needs. It has no
-- window, saves nothing and makes no game calls, so the offline tests run
-- this same file.
-- (packages/painted-map has the source, for Road to Sixty and Smooth Map
-- alike. Change it there; bun run sync copies it into both addons.)
--
-- The pictures are in an addon of their own, Smooth Map Assets
-- (apps/smooth-map-assets), which other addons can draw on too. It holds
-- them and a table, SmoothMapAssets, and no code, so a fix here never means
-- fetching them all again. The two are updated apart from each other:
-- FORMAT is the form of the table this file reads, and any other is refused.
--
-- The textures are BLP files, DXT1. Forever loads those from an addon's own
-- folder (seen in game 2026-12-23, /rts reliefprobe): with mipmaps and
-- without, and uncompressed ones too. A file that isn't there draws black.
--
-- The picture holds both continents and Zephras Isle, leaning back LEAN
-- degrees: north to south is squashed by cos(LEAN), and ground is drawn
-- further up the higher it lies. Places on it are in picture units: pixels
-- of its level 8, 512 to a game tile (533.33 yards) across, from the top
-- left. Level 7 has half as many pixels, level 6 a quarter, and so on.
--
-- The table, which that addon's scripts/build.py makes:
--   format            FORMAT
--   made              a code for its heights: another when places moved
--   width, height     the picture, in picture units
--   size, gutter      a texture is size pixels square, gutter of them on
--                     each side its neighbours' (so filtering shows no seam)
--   levels[level]     { part = true when only some places have it, rows = {
--                     [row] = "..#.": # where there is a texture } }.
--                     One missing from a whole level is open sea, which
--                     SeaFile's texture has the colour of.
--   cities            the cities with their roofs off, or the mountain or
--                     tree over them cut away, as textures to lay over the
--                     levels' own: { name, x, y, w, h (its box, in picture
--                     units), levels[level] = { col, rows } }, where a row's
--                     first character is column col's
--   samples           heights a game tile each way
--   step, lowest      a height is lowest + step * its number
--   maps[mapID]       { dx, dy: game tile to the picture's grid; sea: the
--                     sea's height; heights = { ["col_row"] = a game tile's
--                     (samples + 1) ^ 2 heights, north row first, west
--                     first, two characters each (Number below) } }. A tile
--                     missing there is all sea. Water counts at its surface,
--                     and in the cities that are one great building, their
--                     floors. flights = { "x,y,height;x,y,height", ... } are
--                     the flight paths, in yards } }.

local Relief = {}
ns.Relief = Relief

local FORMAT = 1

local YARDS = 1600 / 3          -- a game tile
local UNITS = 512               -- a game tile in picture units
local GRID_X, GRID_Y = 17, 6    -- game tiles from the grid's zero to the picture's left and top
local LEAN = math.rad(35)
local COS, SIN = math.cos(LEAN), math.sin(LEAN)
local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\"

local floor, byte = math.floor, string.byte

-- The characters are 32 to 126 without " and \, so a Lua string holds them
-- as they are: 93 values each.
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

-- Takes the assets' table. False when there is none, or it is of another
-- form than this file reads.
function Relief:Use(data)
    if type(data) ~= "table" or data.format ~= FORMAT then return false end
    for key, value in pairs(data) do self[key] = value end
    return true
end

-- The ground's (or the water's) height in yards at world position x, y of
-- a map, or nil for a map the picture doesn't hold.
function Relief:Height(mapID, x, y)
    local map = self.maps[mapID]
    if not map then return end
    local col, row = 32 - y / YARDS, 32 - x / YARDS
    local c, r = floor(col), floor(row)
    local packed = map.heights[c .. "_" .. r]
    if not packed then return map.sea end
    local n = self.samples
    local u, v = (col - c) * n, (row - r) * n
    local i, j = floor(u), floor(v)
    u, v = u - i, v - j
    local at = (j * (n + 1) + i) * 2 + 1
    local below = at + (n + 1) * 2
    local a1, a2, b1, b2 = byte(packed, at, at + 3)
    local c1, c2, d1, d2 = byte(packed, below, below + 3)
    local top = (DIGIT[a1] * 93 + DIGIT[a2]) * (1 - u) + (DIGIT[b1] * 93 + DIGIT[b2]) * u
    local bottom = (DIGIT[c1] * 93 + DIGIT[c2]) * (1 - u) + (DIGIT[d1] * 93 + DIGIT[d2]) * u
    return self.lowest + self.step * (top * (1 - v) + bottom * v)
end

-- The flight paths near a place: each stretch between two of their points,
-- listed under every square of CELL yards it comes near. Made for a map the
-- first time one is asked for.
local CELL, BESIDE = 400, 120
local function Stretches(map)
    local cells = {}
    for _, path in ipairs(map.flights or {}) do
        local ax, ay, ah
        for x, y, h in path:gmatch("(-?%d+),(-?%d+),(-?%d+)") do
            x, y, h = tonumber(x), tonumber(y), tonumber(h)
            if ax then
                local stretch = { ax, ay, ah, x, y, h }
                for i = floor((math.min(ax, x) - BESIDE) / CELL), floor((math.max(ax, x) + BESIDE) / CELL) do
                    for j = floor((math.min(ay, y) - BESIDE) / CELL), floor((math.max(ay, y) + BESIDE) / CELL) do
                        local key = i .. "_" .. j
                        cells[key] = cells[key] or {}
                        table.insert(cells[key], stretch)
                    end
                end
            end
            ax, ay, ah = x, y, h
        end
    end
    return cells
end

-- How high one flies at x, y of a map: the nearest flight path's height
-- there, or nil with none within BESIDE yards.
function Relief:FlightHeight(mapID, x, y)
    local map = self.maps[mapID]
    if not map then return end
    map.stretches = map.stretches or Stretches(map)
    local best, height = BESIDE * BESIDE, nil
    for _, s in ipairs(map.stretches[floor(x / CELL) .. "_" .. floor(y / CELL)] or {}) do
        local dx, dy = s[4] - s[1], s[5] - s[2]
        local long = dx * dx + dy * dy
        local t = long > 0 and math.max(0, math.min(1, ((x - s[1]) * dx + (y - s[2]) * dy) / long)) or 0
        local ex, ey = x - s[1] - t * dx, y - s[2] - t * dy
        local far = ex * ex + ey * ey
        if far < best then best, height = far, s[3] + t * (s[6] - s[3]) end
    end
    return height
end

-- Where world position x, y of a map lands on the picture, in picture
-- units, and the height used: the ground's unless height is given. Nil for
-- a map the picture doesn't hold.
function Relief:ToPicture(mapID, x, y, height)
    local map = self.maps[mapID]
    if not map then return end
    height = height or self:Height(mapID, x, y)
    return (32 - y / YARDS + map.dx + GRID_X) * UNITS,
        (32 - x / YARDS + map.dy + GRID_Y) * UNITS * COS - height * SIN * UNITS / YARDS, height
end

-- Picture units to a pixel of a level.
function Relief:Scale(level)
    return 2 ^ (8 - level)
end

-- The levels to draw when a screen pixel covers perPixel picture units: the
-- coarsest whose pixels are no bigger than SOFT screen pixels, or the
-- sharpest there is, of those that cover the world; and where that isn't
-- sharp enough, one some places have, to draw over it, or nil.
local SOFT = 1.2
function Relief:LevelsFor(perPixel)
    local whole, part
    for level = 0, 9 do
        local entry = self.levels[level]
        if entry then
            if entry.part then part = level else whole = level end
            if self:Scale(level) <= perPixel * SOFT then break end
        end
    end
    return whole, part
end

-- Calls fn(col, row, left, top, right, bottom) for each texture of a level
-- that reaches into x1, y1 - x2, y2; all in picture units. An open city's
-- textures when one is given.
function Relief:ForTextures(level, x1, y1, x2, y2, fn, city)
    local side = (self.size - 2 * self.gutter) * self:Scale(level)
    local entry = (city or self).levels[level]
    local rows, first = entry.rows, entry.col or 0
    for row = floor(y1 / side), floor(y2 / side) do
        local have = rows[row]
        if have then
            for col = math.max(first, floor(x1 / side)), floor(x2 / side) do
                if byte(have, col - first + 1) == 35 then     -- "#"
                    fn(col, row, col * side, row * side, (col + 1) * side, (row + 1) * side)
                end
            end
        end
    end
end

-- A texture's file, without its ending as the game takes it, and the part
-- of it (left and right, top and bottom alike) that is its own picture.
function Relief:File(level, col, row, city)
    local edge = self.gutter / self.size
    local folder = city and "open\\" .. city.name .. "\\" or ""
    return ("%sTiles\\%s%d\\%d_%d"):format(MEDIA, folder, level, col, row), edge, 1 - edge
end

-- The open city whose box holds a place, in picture units, or nil.
function Relief:CityAt(x, y)
    for _, city in ipairs(self.cities or {}) do
        if x >= city.x and x <= city.x + city.w and y >= city.y and y <= city.y + city.h then return city end
    end
end

-- The level of an open city to draw, as LevelsFor picks one.
function Relief:CityLevel(city, perPixel)
    local best
    for level = 0, 10 do
        if city.levels[level] then
            best = level
            if self:Scale(level) <= perPixel * SOFT then break end
        end
    end
    return best
end

-- The open sea's texture: one colour, the same shade as the sea in the
-- others comes out at (DXT1 can't hold it exactly).
function Relief:SeaFile()
    return MEDIA .. "Tiles\\sea"
end
