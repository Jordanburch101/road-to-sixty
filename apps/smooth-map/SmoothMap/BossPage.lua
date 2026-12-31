local _, ns = ...

-- A boss's page in another addon (#378): the addon Dungeon Journal (ExehnTV's
-- ForeverDungeonJournal) first, else AtlasLoot's window at its loot. Neither
-- has an API for it, so what is used of their inside is little, looked for
-- at the click, never at load, and called in pcall: whatever has changed is
-- nothing opened, never an error. Their saved variables are never written to.
--
-- Dungeon Journal: FDJ = ForeverDungeonJournal_NS; FDJ.DB[its name for the
-- dungeon].bosses[i].name, and FDJ.OpenBossPage(that name, i), which exists
-- once its window is made (at login) and only selects: the window
-- (ForeverDungeonJournalFrame) is shown first, never toggled. Its names for
-- dungeons are its own ("The Deadmines", the Scarlet Monastery's wings), so
-- the dungeon is found by its boss, whose name is matched whole: it has
-- "Sneed's Shredder" and "Sneed" both. A boss it hasn't is the dungeon's page.
--
-- AtlasLoot: AtlasLoot.GUI.frame, its module, instance and boss menus
-- (moduleSelect, subCatSelect, boss: SetSelected); the instance by its
-- InstanceID, our map; the boss by its place in the instance's items, found
-- by name (AtlasLoot's names are in the client's language, so elsewhere the
-- instance alone). The window is shown before choosing, or its own choice of
-- where the player is comes after ours.
--
-- The finding is plain functions (tests/bosspage_test.lua), the loot's too.

local BossPage = {}
ns.BossPage = BossPage

local MODULE = "AtlasLootClassic_DungeonsAndRaids"

local function Same(a, b) return type(a) == "string" and type(b) == "string" and a:lower() == b:lower() end

-- In Dungeon Journal's table: the dungeon with a boss of this name and its place there; else one of names' and no boss, else nothing.
-- (Among dungeons with the boss, one of names' first: none share one now, but a namesake may come.)
function BossPage.InJournal(db, boss, names)
    if type(db) ~= "table" then return end
    local found, at
    for dungeon, d in pairs(db) do
        for i, b in ipairs(type(d) == "table" and type(d.bosses) == "table" and d.bosses or {}) do
            if type(b) == "table" and Same(b.name, boss) then
                for _, n in ipairs(names or {}) do if Same(dungeon, n) then return dungeon, i end end
                found, at = found or dungeon, at or i
            end
        end
    end
    if found then return found, at end
    for _, n in ipairs(names or {}) do
        for _, try in ipairs({ n, "The " .. n, (n:gsub("^The ", "")) }) do
            if type(db[try]) == "table" then return try end
        end
    end
end

-- In AtlasLoot's module: the instance whose InstanceID is map, and the boss's place in its items where its name is boss.
function BossPage.InAtlas(data, map, boss)
    if type(data) ~= "table" then return end
    for key, d in pairs(data) do
        if type(d) == "table" and d.InstanceID == map then
            for i, item in ipairs(type(d.items) == "table" and d.items or {}) do
                if type(item) == "table" and Same(item.name, boss) then return key, i end
            end
            return key
        end
    end
end

-- A boss's loot, as item IDs, from whichever of the two is there (#378): Dungeon Journal's bosses[i].loot ({ item ID, name,
-- kind, quality } each), or AtlasLoot's boss table, whose rows by difficulty are { slot, item ID } (a header has a texture in
-- place of the ID). Bosses are found by their NPC IDs (Progress.NPCS: Sneed's Shredder's loot is Sneed's), else by name.

-- The NPC IDs of an encounter, as a set.
function BossPage.Npcs(npcs, eid)
    local set = {}
    for npc, e in pairs(npcs or {}) do if e == eid then set[npc] = true end end
    return set
end

local function Is(entry, npcs, boss)
    return type(entry) == "table" and (npcs[entry.npcID] or Same(entry.name, boss))
end
local function Add(out, seen, id)
    if type(id) == "number" and id > 0 and not seen[id] then seen[id], out[#out + 1] = true, id end
end

-- In Dungeon Journal's table: the loot of every boss of the dungeon that is this encounter's, and what it calls each item
-- ({ name, quality } by item ID: shown until the game has loaded its own).
function BossPage.JournalLoot(db, npcs, boss, names)
    local dungeon = BossPage.InJournal(db, boss, names)
    local d = dungeon and db[dungeon]
    local out, seen, called = {}, {}, {}
    if not d then return out, called end
    for _, b in ipairs(type(d.bosses) == "table" and d.bosses or {}) do
        if Is(b, npcs, boss) then
            for _, item in ipairs(type(b.loot) == "table" and b.loot or {}) do
                if type(item) == "table" then
                    Add(out, seen, item[1])
                    if type(item[1]) == "number" and type(item[2]) == "string" then called[item[1]] = { item[2], tonumber(item[4]) } end
                end
            end
        end
    end
    return out, called
end

-- In AtlasLoot's module: the instance whose InstanceID is map, the boss rows of this encounter, their first difficulty.
function BossPage.AtlasLoot(data, map, npcs, boss)
    local out, seen = {}, {}
    if type(data) ~= "table" then return out end
    for _, d in pairs(data) do
        if type(d) == "table" and d.InstanceID == map then
            for _, b in ipairs(type(d.items) == "table" and d.items or {}) do
                if Is(b, npcs, boss) then
                    local first
                    for k, rows in pairs(b) do
                        if type(k) == "number" and type(rows) == "table" and (not first or k < first) then first = k end
                    end
                    for _, row in ipairs(first and b[first] or {}) do Add(out, seen, type(row) == "table" and row[2]) end
                end
            end
            return out
        end
    end
    return out
end

-- Their windows sit lower than the map and our dungeon map (AtlasLoot's at MEDIUM, under the world map): one we open is lifted
-- over both while it shows, under its own popups, and put back as it was when it closes, so that opened by itself it is as ever.
local LIFT = "FULLSCREEN"
local function Lift(f)
    if not f.smoothMapWas then
        f.smoothMapWas = { f:GetFrameStrata(), f:GetFrameLevel() }
        f:HookScript("OnHide", function(self)
            local was = self.smoothMapWas
            if was and self.smoothMapLifted then
                self.smoothMapLifted = nil
                self:SetFrameStrata(was[1])
                self:SetFrameLevel(was[2])
            end
        end)
    end
    f.smoothMapLifted = true
    f:SetFrameStrata(LIFT)
    f:Raise()
end

local function Journal()
    local fdj = rawget(_G, "ForeverDungeonJournal_NS")
    if type(fdj) == "table" and type(fdj.DB) == "table" and type(fdj.OpenBossPage) == "function" then return fdj end
end
local function Atlas()
    local al = rawget(_G, "AtlasLoot")
    local f = type(al) == "table" and type(al.GUI) == "table" and al.GUI.frame
    if type(f) == "table" and f.moduleSelect and f.subCatSelect and f.boss and type(al.ItemDB) == "table" then return al, f end
end

-- The loot of encounter eid (named boss) of the dungeon on map, known also by names: item IDs and what the other addon calls them
-- (may be empty), or nothing. Where AtlasLoot has to load its tables first (in a fight it waits), nothing now, and later is called
-- with them.
function BossPage:Loot(map, eid, boss, names, later)
    local npcs = self.Npcs(ns.Progress.NPCS[map], eid)
    local fdj = Journal()
    if fdj then
        local ok, items, called = pcall(self.JournalLoot, fdj.DB, npcs, boss, names)
        if ok and #items > 0 then return items, called end
    end
    local al = rawget(_G, "AtlasLoot")
    if type(al) ~= "table" or type(al.ItemDB) ~= "table" or type(al.Loader) ~= "table" then return end
    local function From()
        local ok, data = pcall(al.ItemDB.Get, al.ItemDB, MODULE)
        local fine, items = pcall(self.AtlasLoot, ok and data, map, npcs, boss)
        return fine and #items > 0 and items or nil
    end
    local items = From()
    if items or self.loading then return items, items and {} end
    -- (once: loading it is AtlasLoot's own way, which waits for the end of a fight)
    self.loading = true
    pcall(al.Loader.LoadModule, al.Loader, MODULE, function()
        local got = From()
        if got and later then ns.Part("boss loot", later, got, {}) end
    end)
end

-- Which there is to open: "Dungeon Journal", "AtlasLoot" or nil.
function BossPage:Which()
    if Journal() then return "Dungeon Journal" end
    if Atlas() then return "AtlasLoot" end
end

-- All there are to open, Dungeon Journal first: a button for each on the loot panel.
function BossPage:All()
    local all = {}
    if Journal() then all[#all + 1] = "Dungeon Journal" end
    if Atlas() then all[#all + 1] = "AtlasLoot" end
    return all
end

-- Opens the page of boss (a name from DUNGEON_FACTS, or nil for the first) of the dungeon on map, known also by names, in which
-- (one of All's), or the first there is. Gives what opened.
function BossPage:Open(map, boss, names, which)
    local facts = ns.DUNGEON_FACTS[map]
    boss = boss or facts and facts[3][1]
    local fdj = which ~= "AtlasLoot" and Journal()
    if fdj then
        local dungeon, i = self.InJournal(fdj.DB, boss, names)
        if dungeon and pcall(function()
            local frame = rawget(_G, "ForeverDungeonJournalFrame") or fdj.frame
            if frame and not frame:IsShown() then frame:Show() end
            if frame then Lift(frame) end
            fdj.OpenBossPage(dungeon, i)
        end) then return "Dungeon Journal" end
    end
    local al, f = Atlas()
    if not (al and pcall(function() if not f:IsShown() then f:Show() end Lift(f) end)) then return end
    -- (each step by itself: where one fails in AtlasLoot, the next may still do)
    pcall(f.moduleSelect.SetSelected, f.moduleSelect, MODULE)
    -- (nil until the module has loaded: in a fight it waits, and the window shows what it can)
    local ok, data = pcall(al.ItemDB.Get, al.ItemDB, MODULE)
    local key, i = self.InAtlas(ok and data, map, boss)
    if key and pcall(f.subCatSelect.SetSelected, f.subCatSelect, key) and i then pcall(f.boss.SetSelected, f.boss, i) end
    return "AtlasLoot"
end
