local _, ns = ...

-- Small things all that draws on the painted map needs: Water.lua, Ground.lua
-- and each addon's own files.
-- (packages/painted-map has the source, for Road to Sixty and Smooth Map
-- alike. Change it there; bun run sync copies it into both addons.)

local Layers = {}
ns.Layers = Layers

-- Snapped to the screen's pixels, as the game does unless told not to, neighbours can part by one, and what is drawn larger
-- than it is shows as squares. A mask needs telling as much as a picture does: it is the mask's own squares that show then.
function Layers.Soft(region)
    region:SetSnapToPixelGrid(false)
    region:SetTexelSnappingBias(0)
    return region
end

-- Whether a view needs the same squares of a level as the last one asked about with this cache (a table of the caller's),
-- so that a pan's every frame isn't spent on finding out that nothing is to be done.
function Layers.Same(cache, level, side, x1, y1, x2, y2)
    local floor = math.floor
    local a, b, c, d = floor(x1 / side), floor(y1 / side), floor(x2 / side), floor(y2 / side)
    if cache.level == level and cache[1] == a and cache[2] == b and cache[3] == c and cache[4] == d then return true end
    cache.level, cache[1], cache[2], cache[3], cache[4] = level, a, b, c, d
    return false
end

-- How many picture units a texture of a level is wide.
function Layers.Side(level)
    return (ns.Relief.size - 2 * ns.Relief.gutter) * ns.Relief:Scale(level)
end

-- A frame on another, for textures that are faded all together: that is one call, not one for each.
function Layers.Over(parent, by)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    frame:SetFrameLevel(parent:GetFrameLevel() + by)
    return frame
end

-- Whether a place lies in an outline: { x, y, x, y, ... }.
function Layers.InLine(line, x, y)
    local is, bx, by = false, line[#line - 1], line[#line]
    for i = 1, #line, 2 do
        local ax, ay = line[i], line[i + 1]
        if (ay > y) ~= (by > y) and x < (bx - ax) * (y - ay) / (by - ay) + ax then is = not is end
        bx, by = ax, ay
    end
    return is
end
