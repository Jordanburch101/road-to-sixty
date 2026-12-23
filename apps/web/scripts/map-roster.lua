-- Writes this account's own characters, without names, for map-crowd.ts:
--   luajit scripts/map-roster.lua <the account's RoadToSixty.lua> <out.json>
-- Friends' journeys in the same file belong to others and are never read,
-- nor is a fake journey made by /rts seed.

local ns = {}
assert(loadfile("../addon/RoadToSixty/Parse.lua"))("RoadToSixty", ns)
local f = assert(io.open(arg[1], "rb"))
local db = ns.Parse.File(f:read("*a")).RoadToSixtyDB
f:close()

local out = {}
for _, e in pairs(db.roster or {}) do
    local j = e.journey
    if j and not j.seeded and type(e.class) == "string" then
        local segments, levels, sessions, open = {}, {}, {}, nil
        for _, s in ipairs(j.segments or {}) do
            segments[#segments + 1] = ('{"m":"%s","c":%d,"t":%d,"x":%d,"y":%d,"d":"%s"}'):format(s.m, s.c, s.t, s.x, s.y, s.d or "")
        end
        local last
        for _, ev in ipairs(j.events or {}) do
            local t, kind = ev[1], ev[2]
            if kind == "lvl" or (kind == "on" and #levels == 0) then
                levels[#levels + 1] = ("[%d,%d]"):format(t, ev[6])
            end
            if kind == "on" then
                if open then sessions[#sessions + 1] = ("[%d,%d]"):format(open, last or open) end
                open = t
            elseif kind == "off" and open then
                sessions[#sessions + 1] = ("[%d,%d]"):format(open, t)
                open = nil
            end
            last = t
        end
        if open then sessions[#sessions + 1] = ("[%d,%d]"):format(open, last) end
        if #segments > 0 and #levels > 0 then
            out[#out + 1] = ('{"class":"%s","levels":[%s],"sessions":[%s],"segments":[%s]}'):format(
                e.class, table.concat(levels, ","), table.concat(sessions, ","), table.concat(segments, ","))
        end
    end
end
local o = assert(io.open(arg[2], "wb"))
o:write("[" .. table.concat(out, ",\n") .. "]")
o:close()
print(#out .. " characters")
