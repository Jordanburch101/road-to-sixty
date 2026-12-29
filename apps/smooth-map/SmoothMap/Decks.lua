local _, ns = ...

-- The bridges, piers and floating islands that stand well over the land, or
-- over nothing. The assets' heights are the land's and the water's: by them
-- whoever is on Zephras Isle's docks stands four hundred yards under them.
--
-- ns.DECKS (DeckHeights.lua, made by scripts/decks.py)[continent] = {
--   [row] = "column:height,height,...;column:..." }: runs of cells, CELLS to
-- a game tile, counted from the continent's own corner; heights in yards.

local Decks = {}
ns.Decks = Decks

local YARDS, CELLS = 1600 / 3, 128
local ISLE = 2991               -- under its decks there is nothing to stand on
local FRESH, NEAR = 3, 60       -- seconds and yards from where one last was, for the height there to tell anything
local STEP_UP = 16              -- yards a bridge may lie over that and still be walked onto: the land's heights are 17 yards apart, and slope away before it

local floor, abs = math.floor, math.abs

-- A row's cells, read the first time one of them is asked for.
local function Row(rows, row)
    local cells = rows[row]
    if type(cells) ~= "string" then return cells end
    local known = {}
    for first, heights in cells:gmatch("(%d+):([%d,%-]+)") do
        local column = tonumber(first)
        for z in heights:gmatch("%-?%d+") do
            known[column] = tonumber(z)
            column = column + 1
        end
    end
    rows[row] = known
    return known
end

-- The height of the bridge or pier at a position in the world, or nil.
function Decks:At(continent, x, y)
    local rows = ns.DECKS[continent]
    local cells = rows and Row(rows, floor((32 - x / YARDS) * CELLS))
    return cells and cells[floor((32 - y / YARDS) * CELLS)]
end

-- The same for the character, or nil too where they are on the ground under it. The game doesn't say how high one is: it is told by
-- how high they were a moment ago. Where that isn't known they are on the bridge: far more of the time that anyone spends at such a
-- place is spent crossing it than passing beneath.
local last, when, lastX, lastY
function Decks:Stands(continent, x, y)
    local land, deck, now = ns.Relief:Height(continent, x, y), self:At(continent, x, y), GetTime()
    local height = deck
    if deck and land and continent ~= ISLE
        and (IsSwimming() or last and now - when < FRESH and abs(x - lastX) + abs(y - lastY) < NEAR and last < deck - STEP_UP
            and abs(last - land) < abs(last - deck)) then
        height = nil
    end
    last, when, lastX, lastY = height or land, now, x, y
    return height
end

-- Flying, or in a cave: how high they were tells nothing of where they come out.
function Decks:Forget()
    last = nil
end

-- What is seen at a spot of the picture, where the land seen there lies at height low: the height of a bridge before it, or nil.
-- North(h) is how far north a thing of height h must stand to be drawn at that spot.
local HIGHEST, STEP = 450, 3    -- yards a deck stands over the land at most, and from one look to the next
function Decks:Seen(continent, North, y, low)
    local rows = ns.DECKS[continent]
    if not rows then return end
    -- (down along the line of sight from above: the first deck it goes through from its upper side)
    local above
    for h = low + HIGHEST, low, -STEP do
        local deck = self:At(continent, North(h), y)
        if deck and deck >= h and (above or deck - h <= STEP) then return deck end
        above = deck and deck < h
    end
end
