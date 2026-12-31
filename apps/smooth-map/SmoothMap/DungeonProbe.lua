local _, ns = ...

-- Developers only, left out of releases: what the game says inside a dungeon, for the dungeon maps (#378), which only the game
-- can answer. `/sm dungeonprobe` turns it on or off; while on, it keeps into SmoothMapDB.dungeonProbe (written at a /reload or
-- logout) and says each line in the chat:
--   where:   GetInstanceInfo() (its instance map ID last), the map the game's map window shows, the player's best map
--   place:   UnitPosition and the place on the best map, to learn whether the game gives any position inside at all
--   ENCOUNTER_START, ENCOUNTER_END, BOSS_KILL: every argument (the payloads as the client's EncounterInfoDocumentation.lua on the
--            forever branch has them), and whether the encounter ID is one of DungeonFacts.lua's for this instance
--   XP:      the kill message's text (CHAT_MSG_COMBAT_XP_GAIN), inside an instance only
--   loot:    each slot's source GUIDs (GetLootSourceInfo), whose fifth part tells one copy of a dungeon from another
-- Anything secret is noted as such and never compared or joined: touching a secret value errors.

local Probe = {}
ns.DungeonProbe = Probe

local MOST = 300                -- lines kept

local function Secret(v) return issecretvalue and issecretvalue(v) end
local function Say(v)
    if Secret(v) then return "<secret>" end
    if type(v) == "table" then
        local n = 0
        for _ in pairs(v) do n = n + 1 end
        return ("<table of %d>"):format(n)
    end
    return tostring(v)
end

local function Keep(line)
    local db = ns.db.dungeonProbe
    if not db or not db.on then return end
    db.lines = db.lines or {}
    table.insert(db.lines, ("%d %s"):format(GetServerTime(), line))
    while #db.lines > MOST do table.remove(db.lines, 1) end
    ns.Print("probe: " .. line)
end

local function Where(why)
    local info = { GetInstanceInfo() }
    local parts = {}
    for i = 1, #info do parts[i] = Say(info[i]) end
    local shown = WorldMapFrame and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    Keep(("where (%s): instance {%s} in=%s map shown=%s best=%s"):format(why, table.concat(parts, ", "),
        Say(IsInInstance()), Say(shown), Say(C_Map.GetBestMapForUnit("player"))))
    -- (whether the game gives a place inside at all: if it does, the bosses' spots can be measured standing by them)
    local ok, x, y, z, map = pcall(UnitPosition, "player")
    local best = C_Map.GetBestMapForUnit("player")
    local okm, at = pcall(function() return best and not Secret(best) and C_Map.GetPlayerMapPosition(best, "player") end)
    Keep(("place: UnitPosition %s %s %s %s %s; on map %s"):format(Say(ok), Say(x), Say(y), Say(z), Say(map),
        okm and at and not Secret(at) and ("%s, %s"):format(Say(at.x), Say(at.y)) or Say(at)))
end

-- Whether an encounter ID is one this instance's bosses have (DungeonFacts.lua), by its number alone.
local function Known(id)
    if Secret(id) or type(id) ~= "number" then return "?" end
    local map = select(8, GetInstanceInfo())
    if Secret(map) then return "?" end
    local facts = ns.DUNGEON_FACTS and ns.DUNGEON_FACTS[map]
    for i, e in ipairs(facts and facts[4] or {}) do
        if e == id then return "yes, " .. facts[3][i] end
    end
    return "no"
end

local function Units(list)
    -- (the bosses engaged, each a table: its fields as they come, guarded)
    if Secret(list) or type(list) ~= "table" then return Say(list) end
    local out = {}
    for i, unit in ipairs(list) do
        local fields = {}
        if type(unit) == "table" and not Secret(unit) then
            for k, v in pairs(unit) do fields[#fields + 1] = Say(k) .. "=" .. Say(v) end
        else
            fields[1] = Say(unit)
        end
        out[i] = "{" .. table.concat(fields, " ") .. "}"
    end
    return table.concat(out, " ")
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
    local ok, err = pcall(function(...)
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            Where(event)
        elseif event == "ENCOUNTER_START" or event == "BOSS_KILL" or event == "ENCOUNTER_END" then
            local args, n = { ... }, select("#", ...)
            local parts = {}
            for i = 1, n do parts[i] = (event == "ENCOUNTER_END" and i == 6) and Units(args[i]) or Say(args[i]) end
            Keep(("%s: %s (in our list: %s)"):format(event, table.concat(parts, ", "), Known(args[1])))
        elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
            if IsInInstance() then Keep("XP: " .. Say((...))) end
        elseif event == "LOOT_OPENED" then
            if not IsInInstance() then return end
            for slot = 1, GetNumLootItems() do
                local source = { GetLootSourceInfo(slot) }
                local guids = {}
                for i = 1, #source, 2 do guids[#guids + 1] = Say(source[i]) end
                Keep(("loot slot %d: %s"):format(slot, table.concat(guids, " ")))
            end
        end
    end, ...)
    if not ok then Keep("error: " .. Say(err)) end
end)

local EVENTS = { "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_START", "ENCOUNTER_END", "BOSS_KILL",
    "CHAT_MSG_COMBAT_XP_GAIN", "LOOT_OPENED" }

function Probe:Apply()
    local on = ns.db.dungeonProbe and ns.db.dungeonProbe.on
    for _, e in ipairs(EVENTS) do
        if on then events:RegisterEvent(e) else events:UnregisterEvent(e) end
    end
end

function Probe:Toggle()
    ns.db.dungeonProbe = ns.db.dungeonProbe or {}
    local db = ns.db.dungeonProbe
    db.on = not db.on
    self:Apply()
    ns.Print(("dungeon probe %s; %d lines kept (/reload writes them)"):format(db.on and "on" or "off", db.lines and #db.lines or 0))
    if db.on then Where("asked") end
end
