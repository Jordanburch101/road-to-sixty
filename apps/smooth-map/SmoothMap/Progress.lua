local _, ns = ...

-- A dungeon's progress (#378): which of its bosses the character has seen die
-- in this copy of it. No game calls, so tests/progress_test.lua tries it all;
-- Runs.lua feeds it from the game's events.
--
-- A run (SmoothMapDB.runs[the character's GUID], one at a time):
--   map     the dungeon's instance map (GetInstanceInfo's 8th value, the key
--           of DUNGEON_FACTS)
--   since   when it was entered (server time)
--   left    when it was last left, or nil while the character is in it
--   who     the GUIDs of the group the last time it was entered
--   killed  { [encounter ID] = when }
--   copy    the copy of the dungeon, from a looted creature's GUID (its
--           fifth part), once one is seen
--
-- Five-player dungeons have no lockout to say which copy one is in, so a run
-- goes on when the same dungeon is entered again soon after, with the same
-- group or some of it; after longer away, or with nobody of the group it was
-- entered with, it is another copy and starts afresh (a reset says so too,
-- Runs.lua). Once loot has shown which copy a run is (Copy), loot from
-- another copy starts a new one.

local Progress = {}
ns.Progress = Progress

Progress.KEEP = 30 * 60         -- seconds away after which the same dungeon is taken for another copy

-- Not one of who is in was: both groups named and none shared.
local function Strangers(was, who)
    if not (was and who and #was > 0 and #who > 0) then return false end
    local seen = {}
    for _, g in ipairs(was) do seen[g] = true end
    for _, g in ipairs(who) do if seen[g] then return false end end
    return true
end

-- The character goes into map at now with the group who (GUIDs, possibly none). Gives the run to keep: run itself, or a new one.
function Progress:Enter(run, map, now, who, keep)
    keep = keep or self.KEEP
    local same = type(run) == "table" and run.map == map and type(run.killed) == "table"
        and not (run.left and now - run.left > keep) and not Strangers(run.who, who)
    if not same then run = { map = map, since = now, killed = {} } end
    run.left = nil
    if who and #who > 0 then run.who = who end
    return run
end

function Progress:Leave(run, now)
    if run and not run.left then run.left = now end
end

-- Which of a dungeon's bosses this is: by encounter ID, else by name (the kill message's; English only, as the list is). facts is the
-- dungeon's DUNGEON_FACTS entry: { lo, hi, { names }, { encounter IDs } }. Gives its place in the list and its encounter ID.
function Progress.Which(facts, eid, name)
    local names, eids = facts and facts[3], facts and facts[4]
    if not (names and eids) then return end
    if eid then
        for i, e in ipairs(eids) do if e == eid then return i, e end end
    end
    if type(name) == "string" and name ~= "" then
        name = name:lower()
        for i, n in ipairs(names) do if n:lower() == name then return i, eids[i] end end
    end
end

-- A boss died. Gives its encounter ID when that is news, nothing when it was known already or isn't one of this dungeon's.
function Progress:Kill(run, facts, eid, name, now)
    if not run then return end
    local _, e = self.Which(facts, eid, name)
    if not e or run.killed[e] then return end
    run.killed[e] = now
    return e
end

-- The creatures whose loot (or death) tells a boss is down, by the instance's map: NPC ID to encounter ID. Sneed's Shredder is
-- Sneed's fight. From a classic server's database (CMaNGOS classic-db), as DungeonView.lua's spots.
Progress.NPCS = {
    [36] = { [644] = 2741, [643] = 2742, [642] = 2742, [3586] = 3676, [1763] = 2743, [647] = 2744, [646] = 2745, [645] = 2746, [639] = 2747 },
    [34] = { [1696] = 2756, [1666] = 2757, [1717] = 2758, [1663] = 2759, [1716] = 2760 },
}

-- A creature's GUID ("Creature-0-server-map-copy-NPC-spawn"): its NPC ID, instance map and copy; nothing for anything else.
function Progress.FromGuid(guid)
    if type(guid) ~= "string" then return end
    local kind, map, copy, npc = guid:match("^(%a+)%-%d+%-%d+%-(%d+)%-(%d+)%-(%d+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" then return end
    return tonumber(npc), tonumber(map), copy
end

-- Loot showed which copy of the dungeon this is. Gives the run to keep: run, or a new one where it was another copy.
function Progress:Copy(run, map, copy, now, who)
    if not (run and copy and run.map == map) then return run end
    if run.copy and run.copy ~= copy then
        run = self:Enter(nil, map, now, who)
    end
    run.copy = copy
    return run
end

-- Marked by hand (where every sign was missed, or one was wrong): down if it wasn't, not if it was. Gives whether it is down now.
function Progress:Toggle(run, eid, now)
    if not (run and eid) then return end
    run.killed[eid] = not run.killed[eid] and now or nil
    return run.killed[eid] ~= nil
end

-- How many of the dungeon's bosses are down, and how many it has.
function Progress:Count(run, facts)
    local eids = facts and facts[4] or {}
    local down = 0
    for _, e in ipairs(eids) do if run and run.killed[e] then down = down + 1 end end
    return down, #eids
end

-- The run to show for map at now: the one kept, if it is that dungeon's and not long left.
function Progress:Of(run, map, now, keep)
    if type(run) ~= "table" or run.map ~= map or type(run.killed) ~= "table" then return end
    if run.left and now - run.left > (keep or self.KEEP) then return end
    return run
end

-- One of the client's format strings ("%s dies, you gain %d experience.") as a pattern from its start, each %s caught, so that
-- what follows it in longer forms (rested and group bonus) still matches. Numbered arguments (%1$s) are taken in the order written.
function Progress.Pattern(format)
    if type(format) ~= "string" or format == "" then return end
    local out, i = { "^" }, 1
    while i <= #format do
        local c = format:sub(i, i)
        if c == "%" then
            local spec, rest = format:match("^%%(%d*%$?)([sd%%])", i)
            if rest == "s" then out[#out + 1] = "(.-)"
            elseif rest == "d" then out[#out + 1] = "%-?%d+"
            elseif rest == "%" then out[#out + 1] = "%%"
            else return end
            i = i + 1 + #spec + 1
        else
            out[#out + 1] = c:find("[%^%$%(%)%.%[%]%*%+%-%?]") and "%" .. c or c
            i = i + 1
        end
    end
    return table.concat(out)
end
