local _, ns = ...

-- Where there is anything on a see-through picture: the assets' Lies.lua (lies.py has its form), read from the pictures
-- themselves. A picture costs the graphics card its whole square, also where nothing of it shows, and most of what lies over
-- the land is mostly empty. So each is laid in boxes, only where it isn't: the map looks the same and costs less.
-- Without that table (Smooth Map Assets before 1.0.1) everything is laid whole, as it was.
-- (packages/painted-map has the source, for Road to Sixty and Smooth Map
-- alike. Change it there; bun run sync copies it into both addons.)

local Lies = {}
ns.Lies = Lies

local WHOLE = { { 0, 0, 1, 1 } }

local read = {}                 -- the table's own strings, as boxes: { left, top, right, bottom } in parts of the square
local function Read(text, parts)
    local boxes = read[text]
    if not boxes then
        boxes = {}
        for n = 1, #text, 4 do
            local a, b, c, d = text:byte(n, n + 3)
            boxes[#boxes + 1] = { (a - 48) / parts, (b - 48) / parts, (c - 48) / parts, (d - 48) / parts }
        end
        read[text] = boxes
    end
    return boxes
end

-- The boxes of a square of the water or of the night's lights.
function Lies.In(kind, key)
    local lies = SmoothMapAssets.lies
    local text = lies and lies[kind] and lies[kind][key]
    return text and Read(text, lies.parts) or WHOLE
end

-- The same for a picture that lies over all of the map, in a view: calls fn with each box, { left, top, right, bottom } in
-- picture units, always the same table for the same one. False without the table.
local over = {}
function Lies.Over(kind, name, x1, y1, x2, y2, fn)
    local lies = SmoothMapAssets.lies
    local blocks = lies and lies[kind] and lies[kind][name]
    if not blocks then return false end
    local side, floor = lies.block, math.floor
    local known = over[blocks] or {}
    over[blocks] = known
    for row = floor(y1 / side), floor(y2 / side) do
        for col = floor(x1 / side), floor(x2 / side) do
            local at = row * 1000 + col
            local boxes = known[at]
            if not boxes then
                boxes = {}
                local text = blocks[col .. "_" .. row]
                for n, b in ipairs(text and Read(text, lies.parts) or {}) do
                    boxes[n] = { (col + b[1]) * side, (row + b[2]) * side, (col + b[3]) * side, (row + b[4]) * side }
                end
                known[at] = boxes
            end
            for _, b in ipairs(boxes) do
                if b[1] < x2 and b[3] > x1 and b[2] < y2 and b[4] > y1 then fn(b) end
            end
        end
    end
    return true
end
