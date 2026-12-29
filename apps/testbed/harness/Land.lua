-- Where places truly are on the painted map as it lies on the screen (Smooth Map, and Smooth Map Assets' own pictures and
-- heights), worked out here from the assets' form alone, so that it can say when the addon has something in the wrong place.
local Land = {}
Testbed.Land = Land

local COS, SIN, YARDS = math.cos(math.rad(35)), math.sin(math.rad(35)), 1600 / 3
local number, n = {}, 0
for c = 32, 126 do
    if c ~= 34 and c ~= 92 then number[string.char(c)], n = n, n + 1 end
end

local function Height(c, x, y)
    local A = SmoothMapAssets
    local m = A.maps[c]
    local col, row = 32 - y / YARDS, 32 - x / YARDS
    local packed = m.heights[math.floor(col) .. "_" .. math.floor(row)]
    if not packed then return m.sea end
    local u, v = col % 1 * A.samples, row % 1 * A.samples
    local function At(i, j)
        local at = (j * (A.samples + 1) + i) * 2 + 1
        return A.lowest + A.step * (number[packed:sub(at, at)] * 93 + number[packed:sub(at + 1, at + 1)])
    end
    local i, j = math.floor(u), math.floor(v)
    local a = At(i, j) + (At(i + 1, j) - At(i, j)) * (u - i)
    local b = At(i, j + 1) + (At(i + 1, j + 1) - At(i, j + 1)) * (u - i)
    return a + (b - a) * (v - j)
end

-- A function from a zone's map and place (0 to 1) to the screen's pixels, as the map lies now, and the pixels a yard
-- takes. high: how high it is there, else the addon's own bridges and piers (`decks` holds those to the models), or the land. It goes by one of the land's textures on the screen, and by which part of the picture that is.
function Land.Now(canvas)
    local A = SmoothMapAssets
    local found
    local function Look(f)
        for _, r in ipairs({ f:GetRegions() }) do
            if r:IsObjectType("Texture") and r:IsVisible() then
                local level, col, row = tostring(r:GetTexture()):match("Tiles\\(%d+)\\(%d+)_(%d+)")
                if level then found = { r, tonumber(level), tonumber(col), tonumber(row) } end
            end
        end
        for _, c in ipairs({ f:GetChildren() }) do
            if found then return end
            if c:IsVisible() then Look(c) end
        end
    end
    Look(canvas)
    assert(found, "no land on the screen")
    local r, side = found[1], (A.size - 2 * A.gutter) * 2 ^ (8 - found[2])
    local s = r:GetEffectiveScale()
    local unit, left, top = r:GetWidth() * s / side, r:GetLeft() * s, r:GetTop() * s
    return function(map, x, y, high)
        local c, at = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
        local m = A.maps[c]
        high = high or canvas.decks and canvas.decks:At(c, at.x, at.y) or Height(c, at.x, at.y)
        local px = (32 - at.y / YARDS + m.dx + 17) * 512
        local py = (32 - at.x / YARDS + m.dy + 6) * 512 * COS - high * SIN * 512 / YARDS
        return left + (px - found[3] * side) * unit, top - (py - found[4] * side) * unit
    end, unit * 512 / YARDS
end

-- Questie takes a while to start, and first asks a question in a window over the map.
function Land.Questie(Drive)
    local from = GetTime()
    while not Questie.started and GetTime() < from + 20 do Drive.Wait(0.3) end
    Drive.Wait(1)
    for _, f in ipairs({ UIParent:GetChildren() }) do
        for _, r in ipairs(f:IsVisible() and { f:GetRegions() } or {}) do
            if r:IsObjectType("FontString") and r:GetText() == "Welcome to Questie" then f:Hide() end
        end
    end
end

function Land.Go(Drive, map)
    C_Map.OpenWorldMap(map)
    Drive.Wait(1.6)
    assert(WorldMapFrame:GetMapID() == map, "the map did not change to " .. map)
end
