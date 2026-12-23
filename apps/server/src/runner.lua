-- Merges a character's upload into its merged journey for the sync server
-- (#1), under standard Lua 5.1 with the addon's own files: the same
-- Prepare, tidy, Merge and Check the addon runs at login. src/lua.ts runs
-- it as a process of its own, given only the two files.
--
--   lua5.1 runner.lua <lua dir> merge <upload> <current or ""> <out> <pc> <windows or ""> <max MB> <max seconds>
--   lua5.1 runner.lua <lua dir> windows <old> <kept> <max MB> <max seconds>
--   lua5.1 runner.lua <lua dir> same <head> <upload> <max MB> <max seconds>
--   lua5.1 runner.lua <lua dir> trail <head> <out> <max MB> <max seconds>
--
-- merge: <upload> is the SavedVariables file a PC uploaded, <current> the
-- character's merged journey as Parse.Write text (none for a first
-- upload), <pc> the uploading device's ID, <windows> a file of "from to"
-- lines: stretches of time a restore took out, stripped from the upload
-- before it is merged (Merge.Strip). Writes the result to <out> and prints
-- one line, - for anything unknown:
--   ok <layout uploaded> <layout> <level> <played> <last seen> <class>
--   rejected <layout uploaded> <reason>
--   failed <why>        the server's fault; lua.ts throws and the job is tried again
-- windows: <old> and <kept> are stored journeys; prints the sessions a
-- restore from old to kept takes out (Merge.Windows):
--   windows <from> <to> <from> <to> ...
-- same: <head> is a stored journey from before stamps, <upload> a stamped
-- SavedVariables file; prints whether the upload continues it
-- (Merge.SameJourney), after both are prepared and tidied:
--   same yes|no
-- trail: <head> is a stored journey; writes to <out> the little the world
-- timeline shows of it (packages/map/src/timeline.ts), a line each, and prints
-- "trail". Never a name, a place's name or anyone else:
--   class <class>    level <time> <level>    from <time>    to <time>
--   run <continent> <time> <x> <y> <steps>

local args = { ... }
local dir, mode = args[1], args[2]
local uploadPath, currentPath, outPath, pc, windowsPath, maxMB, maxSeconds
local oldPath, keptPath
local headPath
if mode == "windows" then
    oldPath, keptPath, maxMB, maxSeconds = args[3], args[4], args[5], args[6]
elseif mode == "trail" then
    headPath, outPath, maxMB, maxSeconds = args[3], args[4], args[5], args[6]
elseif mode == "same" then
    headPath, uploadPath, maxMB, maxSeconds = args[3], args[4], args[5], args[6]
else
    uploadPath, currentPath, outPath, pc, windowsPath, maxMB, maxSeconds = args[3], args[4], args[5], args[6], args[7], args[8], args[9]
end

-- Data can't hold code, so only a fault in the merge could run away, but a
-- stuck merge must never hold up the worker: checked every 10,000
-- instructions, and lua.ts kills the process if even this fails.
-- ponytail: one huge string operation between checks can pass the memory
-- limit; the 32 MB upload limit bounds how far.
-- A fault is the server's problem, not the upload's: raised as a table so
-- it can't be mistaken for a refusal, which the merge raises as text with
-- error(why, 0). lua.ts retries faults and rejects only refusals.
local function Fault(why) error({ fault = why }) end

-- pcall that lets a fault through, so the limits still stop the run.
local function Try(fn, ...)
    local ok, result = pcall(fn, ...)
    if not ok and type(result) == "table" then error(result, 0) end
    return ok, result
end

local started, limitKB, limitSeconds = os.clock(), tonumber(maxMB) * 1024, tonumber(maxSeconds)
debug.sethook(function()
    if collectgarbage("count") > limitKB then Fault("over the memory limit") end
    if os.clock() - started > limitSeconds then Fault("over the time limit") end
end, "", 10000)

-- Maps that aren't places: Azeroth and the continents, the UiMap rows of
-- type 2 or less (wago.tools, build 1.60.1.70245). ns.IsPlaceMap finds
-- them in game from the map type; Tidy.Events drops "zone" events for them.
local NOT_PLACES = { [947] = true, [1414] = true, [1415] = true, [1463] = true, [1464] = true }
local function IsPlace(mapID) return mapID ~= nil and not NOT_PLACES[mapID] end

local function Read(path)
    local f = io.open(path, "rb")
    if not f then Fault("couldn't open " .. path) end
    local s = f:read("*a")
    f:close()
    return s
end

local from = "-"

-- Outside the pcall: a missing or broken addon file stops the runner with
-- no result line, which lua.ts takes as a fault.
local ns = {}
for _, name in ipairs({ "Packed.lua", "Tidy.lua", "Parse.lua", "Tally.lua", "Merge.lua" }) do
    assert(loadfile(dir .. "/" .. name))("RoadToSixty", ns)
end

local function TidyUp(char)
    if not char.seeded then ns.Tidy.Runs(char) end
    ns.Tidy.Events(char, IsPlace)
    if not char.seeded then ns.Tidy.Guilds(char) end
end

local function Run()
    local upload = ns.Parse.File(Read(uploadPath)).RoadToSixtyCharDB
    if type(upload) ~= "table" then error("the upload holds no journey", 0) end
    from = tostring(tonumber(upload.version) or "-")
    if upload.seeded then error("a seeded test journey", 0) end
    local why
    upload, why = ns.Merge.Prepare(upload, pc)
    if not upload then error(why, 0) end
    local current
    if currentPath ~= "" then
        -- Saved by an older server when the layout has moved on since. Its
        -- counts are every PC's, so none is named as theirs.
        local read, bad
        read, current = Try(ns.Parse.Read, Read(currentPath))
        if read then current, bad = ns.Merge.Prepare(current, "server") else current, bad = nil, current end
        if not current then Fault("the stored journey can't be merged: " .. tostring(bad)) end
    end
    if windowsPath ~= "" then
        local windows = {}
        for from, to in Read(windowsPath):gmatch("(%-?%d+) (%-?%d+)") do
            windows[#windows + 1] = { tonumber(from), tonumber(to) }
        end
        ns.Merge.Strip(upload, windows, current or {})
    end
    TidyUp(upload)
    local out = upload
    if current then
        TidyUp(current)
        out, why = ns.Merge.Merge(current, upload)
        if not out then error(why, 0) end
        local passed, failed = ns.Merge.Check(current, upload, out)
        -- Check fails only when the merge lost something: a bug in the
        -- merge, not in the upload, so a fixed server tries it again.
        if not passed then Fault(failed) end
    end
    local written, text = Try(ns.Parse.Write, out)
    if not written then Fault("couldn't write the result: " .. tostring(text)) end
    local file = io.open(outPath, "wb")
    if not file then Fault("couldn't write the result") end
    file:write(text)
    file:close()

    local level, last
    for l in pairs(out.levels or {}) do
        if type(l) == "number" and (not level or l > level) then level = l end
    end
    for _, e in ipairs(out.events) do
        if not last or e[1] > last then last = e[1] end
    end
    -- The class is a file name like WARRIOR; anything else is left out, so
    -- it can't break the line lua.ts reads.
    local class = type(out.class) == "string" and out.class:match("^%u+$")
    return ("ok %s %d %s %s %s %s"):format(from, out.version, tostring(level or "-"),
        tostring(tonumber(out.played) or "-"), tostring(last or "-"), class or "-")
end

local function Windows()
    local function Stored(path)
        local read, journey = Try(ns.Parse.Read, Read(path))
        if not read then Fault("a stored journey can't be read: " .. tostring(journey)) end
        local prepared, why = ns.Merge.Prepare(journey, "server")
        if not prepared then Fault("a stored journey can't be used: " .. tostring(why)) end
        return prepared
    end
    local parts = {}
    for _, w in ipairs(ns.Merge.Windows(Stored(oldPath), Stored(keptPath))) do
        parts[#parts + 1] = w[1] .. " " .. w[2]
    end
    return ("windows %s"):format(table.concat(parts, " "))
end

local function Same()
    local read, head = Try(ns.Parse.Read, Read(headPath))
    if not read then Fault("the stored journey can't be read: " .. tostring(head)) end
    local bad
    head, bad = ns.Merge.Prepare(head, "server")
    if not head then Fault("the stored journey can't be used: " .. tostring(bad)) end
    local upload = ns.Parse.File(Read(uploadPath)).RoadToSixtyCharDB
    if type(upload) ~= "table" then error("the upload holds no journey", 0) end
    upload, bad = ns.Merge.Prepare(upload, "server")
    if not upload then error(bad, 0) end
    TidyUp(head)
    TidyUp(upload)
    return "same " .. (ns.Merge.SameJourney(head, upload) and "yes" or "no")
end

local function Trail()
    local read, char = Try(ns.Parse.Read, Read(headPath))
    if not read then Fault("the stored journey can't be read: " .. tostring(char)) end
    local bad
    char, bad = ns.Merge.Prepare(char, "server")
    if not char then Fault("the stored journey can't be used: " .. tostring(bad)) end
    local function Whole(v) return type(v) == "number" and v == v and math.abs(v) < 1e11 and math.floor(v + 0.5) or nil end
    local lines, last = {}, nil
    local function Add(...) lines[#lines + 1] = string.format(...) end
    if not char.seeded then
        if type(char.class) == "string" and char.class:match("^%u+$") then Add("class %s", char.class) end
        for level, s in pairs(char.levels or {}) do
            if Whole(level) and type(s) == "table" and Whole(s.t) then Add("level %d %d", Whole(s.t), Whole(level)) end
        end
        for _, e in ipairs(char.events or {}) do
            local t = Whole(e[1])
            if t then
                if (e[2] == "lvl" or e[2] == "on") and Whole(e[6]) then Add("level %d %d", t, Whole(e[6])) end
                if e[2] == "on" then
                    -- A crash leaves no "off": that session ended at the last thing seen in it.
                    if last then Add("to %d", last) end
                    Add("from %d", t)
                elseif e[2] == "off" then
                    Add("to %d", t)
                end
                last = t
            end
        end
        if last then Add("to %d", last) end
        for _, s in ipairs(char.segments or {}) do
            if type(s) == "table" and Whole(s.c) and Whole(s.t) and Whole(s.x) and Whole(s.y) then
                local d = type(s.d) == "string" and not s.d:find("[^%d%-,;]") and s.d or ""
                lines[#lines + 1] = ("run %d %d %d %d "):format(Whole(s.c), Whole(s.t), Whole(s.x), Whole(s.y)) .. d
            end
        end
    end
    local file = io.open(outPath, "wb")
    if not file then Fault("couldn't write the trail") end
    file:write(table.concat(lines, "\n"))
    file:close()
    return "trail"
end

local ok, result = pcall(({ windows = Windows, same = Same, trail = Trail })[mode] or Run)
debug.sethook()
if ok then
    io.write(result, "\n")
elseif type(result) == "string" and not result:find("^[^\n]-%.lua:%d+: ") then
    -- Raised on purpose with error(why, 0): the merge refuses this upload.
    io.write("rejected ", from, " ", (result:gsub("\n", " ")), "\n")
else
    -- A fault, or a bug (an error with a file and line): try again later.
    local why = type(result) == "table" and tostring(result.fault) or tostring(result)
    io.write("failed ", (why:gsub("\n", " ")), "\n")
end
