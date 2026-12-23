-- Writes the browser map's journey (src/views/map.astro) from one
-- character's saved file:
--   luajit scripts/map-journey.lua <RoadToSixty.lua> <character's name> [out]
-- out is public/map/journey.json unless given, which is not committed.
--
-- Only what the map draws goes in, and no other player's name: the path's
-- segments as saved (Recorder.lua's format), the level ups, the deaths and
-- the dungeons entered. A player's killing blow says only "another player".

local ns = {}
assert(loadfile("../addon/RoadToSixty/Parse.lua"))("RoadToSixty", ns)

local source, name, out = arg[1], arg[2], arg[3] or "public/map/journey.json"
local f = assert(io.open(source, "rb"))
local char = ns.Parse.File(f:read("*a")).RoadToSixtyCharDB
f:close()

local function Text(s)
    return '"' .. s:gsub('[%c"\\]', function(ch) return ("\\u%04x"):format(ch:byte()) end) .. '"'
end
-- { key, value } pairs as an object, nil values left out.
local function Object(pairs_)
    local parts = {}
    for i = 1, #pairs_ do
        local key, value = pairs_[i][1], pairs_[i][2]
        if value ~= nil then
            parts[#parts + 1] = Text(key) .. ":" .. (type(value) == "string" and Text(value) or tostring(value))
        end
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local segments, events, level = {}, {}, 1
for i, s in ipairs(char.segments) do
    segments[i] = Object({ { "m", s.m }, { "c", s.c }, { "j", s.j }, { "t", s.t }, { "x", s.x }, { "y", s.y }, { "d", s.d or "" } })
end
for _, e in ipairs(char.events) do
    local kind, what = e[2], nil
    if kind == "lvl" then
        level = math.max(level, e[6])
    elseif kind == "die" then
        what = e[7] == "p" and "another player" or e[7] == "pet" and "another player's pet" or e[7] == "self" and "yourself"
            or type(e[6]) == "string" and e[6] or nil
    elseif kind == "in" then
        what = type(e[7]) == "string" and e[7] or nil
    end
    if kind == "lvl" or kind == "die" or (kind == "in" and (e[8] == "party" or e[8] == "raid")) then
        events[#events + 1] = Object({ { "t", e[1] }, { "k", kind }, { "c", e[3] }, { "x", e[4] }, { "y", e[5] },
            { "level", kind == "lvl" and e[6] or nil }, { "what", what }, { "by", kind == "die" and e[7] == "e" and "world" or nil } })
    end
end

local o = assert(io.open(out, "wb"))
o:write(('{"name":%s,"class":%s,"level":%d,"played":%d,"segments":[%s],"events":[%s]}'):format(
    Text(name), Text(char.class), level, char.played or 0, table.concat(segments, ",\n"), table.concat(events, ",\n")))
o:close()
print(("%s: level %d, %d segments, %d events -> %s"):format(name, level, #segments, #events, out))
