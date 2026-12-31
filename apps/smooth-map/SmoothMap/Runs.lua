local _, ns = ...

-- The game's side of a dungeon's progress (#378; the rules are Progress.lua's):
-- going in and out of a five-player dungeon (logging out is going out), and its bosses dying, kept for each
-- character in SmoothMapDB.runs. Where the character is inside isn't asked:
-- the game doesn't tell. A boss's death is known four ways, as one may not
-- come: ENCOUNTER_END with success, BOSS_KILL, the kill message (only while
-- it gives experience, in English names), and its loot: the source GUIDs of
-- a loot window (GetLootSourceInfo) stay readable inside instances, and give
-- the NPC and which copy of the dungeon this is (not while stealthed: a
-- pickpocket's loot is a living boss's). A boss can be marked by hand too
-- (Runs:Toggle, from the dungeon's map). A dungeon whose instance is
-- reset ("... has been reset.") starts afresh. Every value the game gives is
-- left alone where it is secret, as so much is inside instances.

local Runs = {}
ns.Runs = Runs

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Plain(v) if not Secret(v) then return v end end

local XP, RESET     -- (the client's kill and reset messages as patterns, made at first need)

local function All()
    if type(ns.db.runs) ~= "table" then ns.db.runs = {} end
    return ns.db.runs
end

local function Me() return Plain(UnitGUID("player")) end

-- The run kept for this character, or nil.
function Runs:Mine()
    local me = Me()
    return me and All()[me]
end

-- The run to show for a dungeon's map: in it, or left not long ago.
function Runs:Of(map)
    return ns.Progress:Of(self:Mine(), map, GetServerTime())
end

-- Who else Runs:Changed tells (the dungeon's map): each a function of the run.
Runs.told = {}
local function Changed(run)
    for _, tell in ipairs(Runs.told) do ns.Part("runs: told", tell, run) end
end

-- The dungeon the character is in, with bosses we know: its map and facts; nothing outside one.
local function Inside()
    local inside, kind = IsInInstance()
    -- (five-player dungeons only: a raid's copy goes by its lockout, and its group is more than party1 to 4)
    if not inside or Secret(inside) or kind ~= "party" then return end
    local map = Plain(select(8, GetInstanceInfo()))
    local facts = map and ns.DUNGEON_FACTS[map]
    if facts and #facts[4] > 0 then return map, facts end
end

-- The map of the five-player dungeon the character is in, if we know its bosses.
function Runs:Inside() return (Inside()) end

local function Group()
    local who = {}
    for i = 1, 4 do
        local g = Plain(UnitGUID("party" .. i))
        if g then who[#who + 1] = g end
    end
    return who
end

local function Where()
    local me = Me()
    if not me then return end
    local runs, now = All(), GetServerTime()
    local map = Inside()
    if map then
        local was = runs[me]
        runs[me] = ns.Progress:Enter(was, map, now, Group())
        if runs[me] ~= was then Changed(runs[me]) end
    else
        ns.Progress:Leave(runs[me], now)
    end
end

local function Died(eid, name)
    local map, facts = Inside()
    local run = map and Runs:Mine()
    if not (run and run.map == map) then return end
    if ns.Progress:Kill(run, facts, Plain(eid), Plain(name), GetServerTime()) then Changed(run) end
end

local function Looted()
    local map, facts = Inside()
    local me = Me()
    local run = map and me and Runs:Mine()
    if not (run and run.map == map) or Plain(IsStealthed()) then return end
    local npcs = ns.Progress.NPCS[map]
    for slot = 1, GetNumLootItems() do
        local sources = { GetLootSourceInfo(slot) }
        for i = 1, #sources, 2 do
            local npc, from, copy = ns.Progress.FromGuid(Plain(sources[i]))
            if npc and from == map then
                local was = run
                run = ns.Progress:Copy(run, map, copy, GetServerTime(), Group())
                All()[me] = run
                local eid = npcs and npcs[npc]
                if (eid and ns.Progress:Kill(run, facts, eid, nil, GetServerTime())) or run ~= was then Changed(run) end
            end
        end
    end
end

-- By hand, from the dungeon's map: a boss down, or not after all. Outside the dungeon it is the run kept for it, or a new one.
function Runs:Toggle(map, eid)
    local me = Me()
    if not me then return end
    local run = self:Of(map)
    if not run then
        run = ns.Progress:Enter(nil, map, GetServerTime(), {})
        if Inside() ~= map then ns.Progress:Leave(run, GetServerTime()) end
        All()[me] = run
    end
    local down = ns.Progress:Toggle(run, eid, GetServerTime())
    Changed(run)
    return down
end

local events = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_END", "BOSS_KILL", "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_SYSTEM", "PLAYER_LOGOUT", "LOOT_OPENED" }) do
    pcall(events.RegisterEvent, events, e)
end
events:SetScript("OnEvent", function(_, event, a, b, _, _, e)
    ns.Part("runs", function()
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            Where()
        elseif event == "PLAYER_LOGOUT" then
            -- (or a run left by logging out inside would go on as fresh the next day; a /reload is back in at once, the same run)
            ns.Progress:Leave(Runs:Mine(), GetServerTime())
        elseif event == "ENCOUNTER_END" then
            local won = Plain(e)
            if won == 1 or won == true then Died(a, b) end
        elseif event == "LOOT_OPENED" then
            Looted()
        elseif event == "BOSS_KILL" then
            Died(a, b)
        elseif Secret(a) or type(a) ~= "string" then
            return
        elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
            XP = XP or ns.Progress.Pattern(COMBATLOG_XPGAIN_FIRSTPERSON) or false
            local name = XP and a:match(XP)
            if name then Died(nil, name) end
        else
            RESET = RESET or ns.Progress.Pattern(INSTANCE_RESET_SUCCESS) or false
            local run = Runs:Mine()
            -- (only from outside, where a reset can be done, and all of them: the name in it is the dungeon's, which the facts lack)
            if RESET and run and run.left and a:match(RESET) then
                All()[Me()] = nil
                Changed(nil)
            end
        end
    end)
end)
