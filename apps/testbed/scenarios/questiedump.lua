-- seconds: 240
-- unstopped
-- No test: Questie's townsfolk as lines for Smooth Map's scripts/townsfolk.py (--addon for Smooth Map, its assets, QuestieDB and
-- Questie). A line for each NPC with a service: Q|id|name|title|lowest level|highest|whom it deals with|flags|profession|class|
-- sells ammunition|the game's maps with its places.
local SERVICES = { "VENDOR", "TRAINER", "REPAIR", "INNKEEPER", "BANKER", "AUCTIONEER", "STABLEMASTER" }
local AMMO = { 2512, 2515, 3030, 11285, 19316, 2516, 2519, 3033, 11284, 19317 }
return function(Drive)
    Testbed.Land.Questie(Drive)
    local db, zones, folk = QuestieLoader:ImportModule("QuestieDB"), QuestieLoader:ImportModule("ZoneDB"), QuestieLoader:ImportModule("Townsfolk")
    local from = GetTime()
    while not next(folk.classSpecificTownsfolk or {}) and GetTime() - from < 60 do Drive.Wait(0.5) end
    local mask, flags = 0, {}
    for _, name in ipairs(SERVICES) do mask = bit.bor(mask, db.npcFlags[name]) flags[#flags + 1] = name .. "=" .. db.npcFlags[name] end
    Testbed.Say("note", "F|" .. table.concat(flags, "|"))
    local trains, teaches, ammo = {}, {}, {}
    for skill, list in pairs(folk.professionTrainers) do for _, id in ipairs(list) do trains[id] = skill end end
    for class, kinds in pairs(folk.classSpecificTownsfolk) do for _, id in ipairs(kinds["Class Trainer"] or {}) do teaches[id] = class end end
    for _, item in ipairs(AMMO) do for _, id in ipairs(db.QueryItemSingle(item, "vendors") or {}) do ammo[id] = true end end
    local n, looked, lines = 0, 0, {}
    for id in pairs(db.NPCPointers) do
        looked = looked + 1
        if looked % 150 == 0 then Drive.Wait(0.02) end
        local has = db.QueryNPCSingle(id, "npcFlags") or 0
        if bit.band(has, mask) ~= 0 or ammo[id] or id == 6491 then
            local where = {}
            for area, places in pairs(db.QueryNPCSingle(id, "spawns") or {}) do
                local uiMap, spots = zones:GetUiMapIdByAreaId(area), {}
                for _, p in ipairs(places) do if p[1] and p[1] >= 0 then spots[#spots + 1] = ("%.2f,%.2f"):format(p[1], p[2]) end end
                if uiMap and #spots > 0 then where[#where + 1] = uiMap .. ":" .. table.concat(spots, " ") end
            end
            local Q = function(field) return tostring(db.QueryNPCSingle(id, field) or "") end
            if #where > 0 then
                n = n + 1
                Testbed.Say("note", table.concat({ "Q", id, Q("name"), Q("subName"), Q("minLevel"), Q("maxLevel"), Q("friendlyToFaction"), has, trains[id] or "", teaches[id] or "", ammo[id] and 1 or "", table.concat(where, "/") }, "|"))
            end
        end
    end
    Testbed.Say("note", n .. " of Questie's")
end
