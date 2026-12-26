-- Where the character stands, and the client's maps: the simulator gives
-- every map made-up world yards, which put a journey in Westfall down by
-- Dalaran. The numbers here are the client's own (Maps.lua).
local Maps = Testbed.Maps
local World = {}
Testbed.World = World

-- The map, and the row of it, that shows a world position of a continent.
local function Row(id, c, x, y)
    for _, r in ipairs(Maps[id] or {}) do
        if r[1] == c and (not x or x >= r[2] and x <= r[4] and y >= r[3] and y <= r[5]) then return r end
    end
end
local function OnMap(r, x, y)
    return r[6] + (r[5] - y) / (r[5] - r[3]) * (r[8] - r[6]), r[7] + (r[4] - x) / (r[4] - r[2]) * (r[9] - r[7])
end
-- The smallest zone about a place. The client knows a zone's true outline; a place near a border may come out as its neighbour.
local function ZoneAt(c, x, y)
    local best, least
    for id, m in pairs(Maps) do
        local r = m.type == 3 and Row(id, c, x, y)
        local size = r and (r[4] - r[2]) * (r[5] - r[3])
        if size and (not least or size < least or size == least and id < best) then best, least = id, size end
    end
    return best
end

-- c the continent, x north and y west in world yards, as the addon records them. facing in radians, north 0.
function World.Stand(c, x, y, facing)
    World.c, World.x, World.y, World.facing = c, x, y, facing or World.facing or 0
    local id = ZoneAt(c, x, y)
    local new = id ~= World.map
    World.map = id
    if new and id and World.live then
        A_Admin.SetZone(Maps[id].name, id)
    end
end

-- Along a road of { x, y } places, at so many yards a second (a runner does 7). In a scenario only: it takes its time.
function World.Walk(road, speed)
    local from = GetTime()
    for i = 1, #road do
        local ax, ay, bx, by = World.x, World.y, road[i][1], road[i][2]
        local long = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
        local facing, k = math.atan2(by - ay, bx - ax), 0
        while k < 1 do
            coroutine.yield()
            k = long > 0 and math.min(1, (GetTime() - from) * speed / long) or 1
            World.Stand(World.c, ax + (bx - ax) * k, ay + (by - ay) * k, facing)
        end
        from = GetTime()
    end
end

function C_Map.GetBestMapForUnit(unit) if unit == "player" then return World.map end end
function C_Map.GetPlayerMapPosition(id, unit)
    if unit ~= "player" or not World.c or World.inside then return end
    local r = Row(id, World.c, World.x, World.y)
    if r then return CreateVector2D(OnMap(r, World.x, World.y)) end
end
function C_Map.GetWorldPosFromMapPos(id, p)
    local u, v = p.x, p.y
    local rows = Maps[id]
    if not rows then return end
    local r = rows[1]
    for _, other in ipairs(rows) do
        if u >= other[6] and u <= other[8] and v >= other[7] and v <= other[9] then r = other break end
    end
    if not r then return end
    return r[1], CreateVector2D(r[4] - (v - r[7]) / (r[9] - r[7]) * (r[4] - r[2]), r[5] - (u - r[6]) / (r[8] - r[6]) * (r[5] - r[3]))
end
function C_Map.GetMapPosFromWorldPos(c, p, id)
    id = id or ZoneAt(c, p.x, p.y)
    local r = id and Row(id, c, p.x, p.y)
    if r then return id, CreateVector2D(OnMap(r, p.x, p.y)) end
end
function C_Map.GetMapRectOnMap(id, top)
    local own = Maps[id] and Maps[id][1]
    local r = own and Row(top, own[1])
    if not r then return 0, 0, 0, 0 end
    local left, up = OnMap(r, own[4], own[5])
    local right, down = OnMap(r, own[2], own[3])
    return left, right, up, down
end
function C_Map.GetMapInfoAtPosition(id, u, v)
    local c, p = C_Map.GetWorldPosFromMapPos(id, CreateVector2D(u, v))
    local at = c and ZoneAt(c, p.x, p.y)
    return C_Map.GetMapInfo(at or id)
end
function UnitPosition(unit)
    if unit == "player" and World.c and not World.inside then return World.x, World.y, 0, World.c end
end
function GetPlayerFacing() return not World.inside and World.facing or nil end
-- (a scenario says so: World.flying)
function UnitOnTaxi(unit) return unit == "player" and World.flying or false end
-- The client tells its own map window to open, or to show another map; not in combat. (Seen in Blizzard's handler for the event, and
-- in how Questie and Leatrix Maps change the map.)
function C_Map.OpenWorldMap(id)
    if not InCombatLockdown() then A_Admin.FireEvent("WORLD_MAP_OPEN", id) end
end
