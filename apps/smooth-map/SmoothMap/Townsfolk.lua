local _, ns = ...

-- The townsfolk: vendors, trainers, innkeepers, bankers, mailboxes and the
-- rest, and spirit healers, an icon at each of their places.
-- Each kind has a tick of its own (folk_<kind>, all off at first). The game
-- keeps no list of them: they come from Questie's database of NPCs (Questie
-- itself, or QuestieDB without it), as OpenMap shows them. The idea and the
-- kinds are OpenMap's (MIT), the code is ours. First each comes from
-- TownsfolkPlaces.lua, which is with us: the same people as Questie had them
-- when it was made (under Questie's licence, GPL 3), named in English only.
-- Where there is Questie, its own, newer and in the client's language, take
-- their place once it has loaded. The mailboxes stay ours, as we have more.
--
-- A kind is made the first time it is on: every NPC of the database looked
-- at, a few milliseconds' worth a frame, so that nothing stalls. What is made is kept in
-- a grid of the picture, and only what lies in view has a button, from a
-- pool. One whose place is on the map of a city that opens stands on its
-- floor, as the doors do; the rest on the land, or a bridge.
-- With declutter on, none lies on another icon: what would is left out, the
-- dungeons', flight masters' and stops' icons first, then the kinds of which
-- there are fewest (an innkeeper before the vendors round them).
--
-- Townsfolk.Sort, which kinds an NPC is of, is a plain function
-- (tests/townsfolk_test.lua).

local Townsfolk = {}
ns.Townsfolk = Townsfolk

local CELL = 512                -- picture units a side of the grid's cells
local MOST = 300                -- icons at once, however many lie in view
local WANDER = 6                -- one with more places in a zone than this walks about: one icon, in the middle of where it goes
local BUDGET = 4                -- milliseconds a frame for looking through the NPCs, so that nothing stalls
local TRIES = 30                -- times the database is waited for, two seconds apart, while it loads
local SPIRIT = 6491             -- the spirit healer
local AMMO = { 2512, 2515, 3030, 11285, 19316, 2516, 2519, 3033, 11284, 19317 }       -- arrows and bullets of every level

local floor, abs = math.floor, math.abs

-- The game's own pictures, by file (by path they may not load on Forever): the minimap's tracking icons. The rest are given
-- where they are used: the gossip window's vendor, and icons of spells and things.
local TRACK = {
    ammo = 136451, auction = 136452, bank = 136453, class = 136455, inn = 136458, mail = 136459, trainer = 136463, repair = 136465,
    stable = 136466,
}

-- far: picture units a screen pixel covers, from which on that kind isn't shown. look: { picture, fill }.
-- picture: a file, or an atlas by name. Never one of the game's square icons: a sign with its own shape, as the map's own are.
-- fill: how much of its square what is seen of it fills (Icons.lua), so that all are drawn as large as one another.
local function Look(picture, fill) return { picture, fill or 1 } end
local function Trainer() return Look(TRACK.trainer, 0.84) end
local KINDS = {
    { key = "vendor", name = "Vendors", flag = "VENDOR", far = 2.5, look = Look(132060, 0.94), group = "services" },
    { key = "ammo", name = "Ammunition", items = AMMO, far = 3.5, look = Look(TRACK.ammo, 0.905), group = "services" },
    { key = "repair", name = "Repair", flag = "REPAIR", far = 3.5, look = Look(TRACK.repair, 0.905), group = "services" },
    { key = "innkeeper", name = "Innkeepers", flag = "INNKEEPER", far = 5, look = Look(TRACK.inn, 0.81), group = "services" },
    { key = "banker", name = "Bankers", flag = "BANKER", far = 3.5, look = Look(TRACK.bank, 0.905), group = "services" },
    { key = "mailbox", name = "Mailboxes", mailbox = true, far = 3.5, look = Look(TRACK.mail, 1), group = "services" },
    { key = "auctioneer", name = "Auctioneers", flag = "AUCTIONEER", far = 3.5, look = Look(TRACK.auction, 0.875), group = "services" },
    { key = "stable", name = "Stable masters", flag = "STABLEMASTER", far = 3.5, look = Look(TRACK.stable, 0.875), group = "services" },
    { key = "classTrainer", name = "Class trainers", flag = "TRAINER", trainer = "class", far = 3.5, look = Look(TRACK.class, 0.94), group = "trainers" },
    { key = "petTrainer", name = "Pet trainers", flag = "TRAINER", trainer = "pet", far = 3.5, look = Trainer(), group = "trainers" },
    -- (every profession's trainers with the game's one trainer sign, as pet trainers and the rest: Jordan's pick, 2026-12-31)
    { key = "alchemy", name = "Alchemy", prof = "alchemy" },
    { key = "blacksmithing", name = "Blacksmithing", prof = "blacksmithing" },
    { key = "enchanting", name = "Enchanting", prof = "enchanting" },
    { key = "engineering", name = "Engineering", prof = "engineering" },
    { key = "herbalism", name = "Herbalism", prof = "herbalism" },
    { key = "leatherworking", name = "Leatherworking", prof = "leatherworking" },
    { key = "mining", name = "Mining", prof = "mining" },
    { key = "skinning", name = "Skinning", prof = "skinning" },
    { key = "tailoring", name = "Tailoring", prof = "tailoring" },
    { key = "cooking", name = "Cooking", prof = "cooking" },
    { key = "fishing", name = "Fishing", prof = "fishing" },
    { key = "firstaid", name = "First Aid", prof = "firstaid" },
    { key = "otherTrainer", name = "Other trainers", flag = "TRAINER", trainer = "other", far = 2.5, look = Trainer(), group = "trainers" },
    -- (the game's own resurrection sign, as Questie marks them)
    { key = "spirit", name = "Spirit healers", id = SPIRIT, anyone = true, far = 7, look = Look(525917, 0.906), group = "world" },
}
-- (each profession's trainers are a kind of their own)
for _, k in ipairs(KINDS) do
    if k.prof then k.flag, k.trainer, k.far, k.look, k.group = "TRAINER", "prof", 3.5, Trainer(), "professions" end
end
Townsfolk.KINDS = KINDS
-- Which keep their place where two would lie on one another: the fewer there are of a kind, the sooner it is looked for.
local FIRST = { innkeeper = 1, banker = 2, auctioneer = 3, mailbox = 4, stable = 5, classTrainer = 6, petTrainer = 7, repair = 9, ammo = 10,
    spirit = 11, otherTrainer = 13, vendor = 14 }
local ORDER = {}
for i, k in ipairs(KINDS) do ORDER[i] = k end
table.sort(ORDER, function(a, b)
    local x, y = FIRST[a.key] or 8, FIRST[b.key] or 8
    if x ~= y then return x < y end
    return a.key < b.key
end)
for _, k in ipairs(KINDS) do
    k.setting = "folk_" .. k.key
    ns.defaults[k.setting] = false
end

-- A profession from words of a trainer's subname, in English as Questie has them: "Expert Alchemist", "Journeyman Blacksmith".
local WORDS = {
    { "alchem", "alchemy" }, { "blacksmith", "blacksmithing" }, { "armorsmith", "blacksmithing" }, { "weaponsmith", "blacksmithing" },
    { "enchant", "enchanting" }, { "engineer", "engineering" }, { "herbal", "herbalism" }, { "leatherwork", "leatherworking" },
    { "mining", "mining" }, { "miner", "mining" }, { "skinn", "skinning" }, { "tailor", "tailoring" }, { "cook", "cooking" },
    { "chef", "cooking" }, { "fishing", "fishing" }, { "fisherman", "fishing" }, { "first aid", "firstaid" }, { "physician", "firstaid" },
}
-- The professions by the game's skill lines, as Questie's lists of their trainers have them.
local SKILLS = {
    [129] = "firstaid", [164] = "blacksmithing", [165] = "leatherworking", [171] = "alchemy", [182] = "herbalism", [185] = "cooking",
    [186] = "mining", [197] = "tailoring", [202] = "engineering", [333] = "enchanting", [356] = "fishing", [393] = "skinning",
}
local CLASSES = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage",
    WARLOCK = "Warlock", DRUID = "Druid",
}
-- Two pet trainers, a woman and a man: what they are called in the client's language is what all of them are (Knowing).
local PETS = { 2878, 3545 }

-- What a trainer teaches: "class" and the class, "pet", "prof" and the profession, or "other". By Questie's lists first: a title
-- needn't have the class's own name in it (in Russian none has, and a mage's is "Magielehrer" in German).
local function Teaches(npc, how)
    local prof = how.trains and how.trains[npc.id]
    if prof then return "prof", prof end
    local sub = npc.sub or ""
    -- (before the classes: Questie has them among the hunters')
    if sub:find("pet trainer", 1, true) or how.pets and how.pets[sub] then return "pet" end
    local class = how.teaches and how.teaches[npc.id]
    if class then return "class", class end
    for _, c in ipairs(how.classes or {}) do
        if sub:find(c[1], 1, true) then return "class", c[2] end
    end
    for _, w in ipairs(WORDS) do
        if sub:find(w[1], 1, true) then return "prof", w[2] end
    end
    for _, w in ipairs(how.words or {}) do
        if sub:find(w[1], 1, true) then return "prof", w[2] end
    end
    return "other"
end

-- Which kinds an NPC is of, of those wanted: a list of their keys, or nil.
--   npc = { id, flags (its npcFlags), sub (its subname, in lower case), friendly ("A", "H" or "AH") }
--   how = { want = { [key] = true }, flags = { [the database's name of a flag] = its bit }, faction = "A" or "H", class = the
--     character's class, classes = { { a class's name in lower case, its token }, ... longest first }, trains = { [npc id] = its
--     profession }, teaches = { [npc id] = its class }, pets = { [a pet trainer's title in lower case] = true },
--     sells = { [key] = { [npc id] = true } }, words = { { a profession's name in lower case, it }, ... } }
function Townsfolk.Sort(npc, how)
    local found, teaches, what
    for _, k in ipairs(KINDS) do
        if how.want[k.key] and not k.mailbox then
            local hit
            if k.items then
                hit = how.sells and how.sells[k.key] and how.sells[k.key][npc.id]
            elseif k.id then
                hit = npc.id == k.id
            else
                local flag = how.flags[k.flag]
                hit = flag and npc.flags and bit.band(npc.flags, flag) ~= 0
                if hit and k.trainer then
                    if not teaches then teaches, what = Teaches(npc, how) end
                    hit = teaches == k.trainer and (k.trainer ~= "class" or what == how.class) and (k.trainer ~= "prof" or what == k.prof)
                end
            end
            -- (only one's own side's, but for spirit healers: those are anyone's business)
            if hit and (k.anyone or (npc.friendly or ""):find(how.faction, 1, true)) then
                found = found or {}
                found[#found + 1] = k.key
            end
        end
    end
    return found
end

-- The database ----------------------------------------------------------------

-- Whether there is a database to read, or will be once it has loaded.
function Townsfolk.Has()
    return _G.QuestieLoader ~= nil or _G.LibQuestieDB ~= nil or C_AddOns.IsAddOnLoaded("Questie") or C_AddOns.IsAddOnLoaded("QuestieDB")
end

-- (a table QuestieDB keeps as the text of one)
local function Table(v)
    if type(v) == "table" then return v end
    if type(v) ~= "string" then return end
    local make = loadstring(v)
    local ok, t = pcall(make or error)
    return ok and type(t) == "table" and t or nil
end

-- The database, once it has loaded: { npcs = { [id] = ... }, Npc (id, field), Object, Item, flags, Map (an area) -> the game's map,
-- folk = Questie's own module of townsfolk }, or nil. All of it is Questie's inside, not an API: whatever fails in reading it is nil.
local function Source()
    local loader = _G.QuestieLoader
    if type(loader) == "table" and loader.ImportModule then
        local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
        local ok2, zones = pcall(loader.ImportModule, loader, "ZoneDB")
        if not (ok and ok2 and type(db) == "table" and type(zones) == "table" and db.QueryNPCSingle and type(db.NPCPointers) == "table"
            and next(db.NPCPointers)) then return end
        local _, folk = pcall(loader.ImportModule, loader, "Townsfolk")
        -- (its lists of trainers are filled a moment after the database is there: without them trainers would be told by their titles alone)
        if type(folk) == "table" and type(folk.classSpecificTownsfolk) == "table" and not next(folk.classSpecificTownsfolk) then return end
        return {
            npcs = db.NPCPointers, Npc = db.QueryNPCSingle, Object = db.QueryObjectSingle, Item = db.QueryItemSingle, flags = db.npcFlags or {},
            Map = function(area) return zones:GetUiMapIdByAreaId(area) end, folk = type(folk) == "table" and folk or nil,
        }
    end
    local qdb = _G.LibQuestieDB
    if type(qdb) == "table" and qdb.Npc and qdb.Npc.GetAllIds and qdb.Npc.Get and qdb.Enum then
        local zone = qdb.Support and qdb.Support.Get and qdb.Support.Get("ZoneDB")
        local inside = zone and zone.private
        local areas = Table(inside and inside.areaIdToUiMapId)
        if not areas then return end
        local over = Table(inside.areaIdToUiMapIdOverride) or {}
        local ids = qdb.Npc.GetAllIds(true)
        if type(ids) ~= "table" or not next(ids) then return end
        return {
            npcs = ids, Npc = qdb.Npc.Get, Object = qdb.Object and qdb.Object.Get, Item = qdb.Item and qdb.Item.Get, flags = qdb.Enum.npcFlags or {},
            Map = function(area) return over[area] or areas[area] end,
        }
    end
end

-- Making the kinds ----------------------------------------------------------------

local entries = {}              -- [key] = { [cell] = { { x, y, info, kind }, ... } }, once made
local made = {}                 -- [key] = true once made, "making" while it is
local theirs = {}               -- [key] = true once it is Questie's, not ours; false where ours are to stay
local anew = {}                 -- what is being made, as entries, until it is whole
local making                    -- a kind is being made
local tries = 0
local waiting                   -- the database is being waited for: tried again by a timer, not each frame

local lands = {}                -- each game map's continent and the world at its corners, as Markers.lua keeps them
local function Land(uiMap)
    local land = lands[uiMap]
    if land == nil then
        local c, a = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(0, 0))
        local _, b = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(1, 1))
        land = c and a and b and { c, a.x, a.y, b.x - a.x, b.y - a.y } or false
        lands[uiMap] = land
    end
    return land or nil
end

-- Where a place on one of the game's maps lies on the picture: x and y from 0 to 1.
local function Spot(uiMap, x, y)
    local land = Land(uiMap)
    if not land then return end
    -- (north is up on a map, west to the left: the world's x goes with a map's y)
    local wx, wy = land[2] + land[4] * y, land[3] + land[5] * x
    local high = ns.Places:Town(uiMap) and ns.Places:Under(land[1], wx, wy) or ns.Decks:At(land[1], wx, wy)
    return ns.Relief:ToPicture(land[1], wx, wy, high)
end

-- (with the game's map and the place on it, for the test)
local function Add(kind, x, y, info, uiMap, mx, my)
    local cell = floor(x / CELL) * 1000 + floor(y / CELL)
    local all = anew[kind.key]
    all[cell] = all[cell] or {}
    table.insert(all[cell], { x = x, y = y, info = info, kind = kind, map = uiMap, mx = mx, my = my })
end

-- Of a path walked, the place nearest to its middle.
local function Middle(places)
    local sx, sy, n = 0, 0, 0
    for _, p in ipairs(places) do
        if type(p) == "table" and p[1] and p[1] >= 0 then sx, sy, n = sx + p[1], sy + p[2], n + 1 end
    end
    if n == 0 then return places end
    sx, sy = sx / n, sy / n
    local best, least
    for _, p in ipairs(places) do
        if type(p) == "table" and p[1] and p[1] >= 0 then
            local d = (p[1] - sx) ^ 2 + (p[2] - sy) ^ 2
            if not least or d < least then best, least = p, d end
        end
    end
    return { best }
end

-- An icon of each kind at each of the places: { [area] = { { x, y } in hundredths, ... } }, as Questie keeps them. Whether there
-- were any: one indoors, in a dungeon or a hall of its own, has places at -1.
local function Place(source, kinds, spawns, info, walks)
    local any = false
    for area, places in pairs(spawns) do
        local uiMap = type(places) == "table" and source.Map(area)
        if uiMap then
            if walks and #places > WANDER then places = Middle(places) end
            for _, p in ipairs(places) do
                if type(p) == "table" and p[1] and p[1] >= 0 then
                    local mx, my = p[1] / 100, p[2] / 100
                    local x, y = Spot(uiMap, mx, my)
                    if x then
                        any = true
                        for _, kind in ipairs(kinds) do Add(kind, x, y, info, uiMap, mx, my) end
                    end
                end
            end
        end
    end
    return any
end

local BY_KEY = {}
for _, k in ipairs(KINDS) do BY_KEY[k.key] = k end

local function Side() return UnitFactionGroup("player") == "Horde" and "H" or "A" end

-- The list that comes with us (TownsfolkPlaces.lua): a function that goes through it for the kinds wanted, a few milliseconds at a
-- time, and says whether it has come to its end. lacks: only those Questie lacks (they have their id), but for those given there.
local OURS = { Map = function(uiMap) return uiMap end }
local function Ours(want, lacks)
    local side, class = Side(), select(2, UnitClass("player"))
    local Line, n = ns.TownsfolkPlaces:gmatch("[^\r\n]+"), 0
    return function()
        local stop = debugprofilestop() + BUDGET
        while n % 20 ~= 0 or debugprofilestop() < stop do
            n = n + 1
            local line = Line()
            if not line then return true end
            local id, who, name, sub, low, high, list, where = line:match("^(%d*)(%u+);([^;]*);([^;]*);(%d*)%-?(%d*);([^;]*);(.*)$")
            local kinds
            if who and who:find(side, 1, true) and (not lacks or id ~= "" and not lacks[tonumber(id)]) then
                for key, of in list:gmatch("(%a+):?(%u*)") do
                    if want[key] and (of == "" or of == class) then
                        kinds = kinds or {}
                        kinds[#kinds + 1] = BY_KEY[key]
                    end
                end
            end
            if kinds then
                local spawns = {}
                for uiMap, places in where:gmatch("(%d+):([^/]+)") do
                    local all = {}
                    for x, y in places:gmatch("([%d.]+),([%d.]+)") do all[#all + 1] = { tonumber(x), tonumber(y) } end
                    spawns[tonumber(uiMap)] = all
                end
                Place(OURS, kinds, spawns, { name = name, sub = sub, low = tonumber(low), high = tonumber(high) })
            end
        end
        return false
    end
end

-- How Sort is to know a class and a profession, in the client's language as well as in English.
local function Knowing(source, want)
    local how = { want = want, flags = source.flags, faction = Side(),
        class = select(2, UnitClass("player")), classes = {}, sells = {}, words = {}, trains = {}, teaches = {}, pets = {} }
    local function Names(t)
        for token, name in pairs(t or {}) do
            if type(name) == "string" and name ~= "" then how.classes[#how.classes + 1] = { name:lower(), token } end
        end
    end
    Names(CLASSES)
    Names(LOCALIZED_CLASS_NAMES_MALE)
    Names(LOCALIZED_CLASS_NAMES_FEMALE)
    table.sort(how.classes, function(a, b) return #a[1] > #b[1] end)
    local Name = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName
    for skill, prof in pairs(Name and SKILLS or {}) do
        local ok, name = pcall(Name, skill)
        if ok and type(name) == "string" and name ~= "" then how.words[#how.words + 1] = { name:lower(), prof } end
    end
    local lists = source.folk and source.folk.professionTrainers
    for skill, list in pairs(type(lists) == "table" and lists or {}) do
        for _, id in ipairs(SKILLS[skill] and type(list) == "table" and list or {}) do how.trains[id] = SKILLS[skill] end
    end
    local classes = source.folk and source.folk.classSpecificTownsfolk
    for class, kinds in pairs(type(classes) == "table" and classes or {}) do
        local list = type(kinds) == "table" and kinds["Class Trainer"]
        for _, id in ipairs(type(list) == "table" and list or {}) do how.teaches[id] = class end
    end
    for _, id in ipairs(PETS) do
        local ok, title = pcall(source.Npc, id, "subName")
        if ok and type(title) == "string" and title ~= "" then how.pets[title:lower()] = true end
    end
    for _, k in ipairs(KINDS) do
        if k.items and want[k.key] and source.Item then
            local set = {}
            for _, item in ipairs(k.items) do
                local ok, vendors = pcall(source.Item, item, "vendors")
                for _, v in ipairs(ok and type(vendors) == "table" and vendors or {}) do set[v] = true end
            end
            how.sells[k.key] = set
        end
    end
    return how
end

-- Goes on with the kinds wanted, a few milliseconds a frame, until Chunk says it is done; then has the map laid out again. Until they
-- are whole what was there before stays. questies: they are, and this fills with the kinds it has anybody of.
local function Run(want, Chunk, questies)
    making = true
    for key in pairs(want) do anew[key], made[key] = {}, made[key] or "making" end
    Townsfolk.cost = { chunks = 0, most = 0, all = 0 }       -- (how long the frames' work took, in milliseconds: for the test)
    local function Step()
        local began = debugprofilestop()
        local finished = ns.Part("townsfolk", Chunk)
        local took, cost = debugprofilestop() - began, Townsfolk.cost
        cost.chunks, cost.most, cost.all = cost.chunks + 1, math.max(cost.most, took), cost.all + took
        if finished == false then return C_Timer.After(0, Step) end
        -- (made; or it failed: of ours what came so far is better than none and isn't made again, of Questie's it isn't, and
        -- those aren't tried again until the map is next opened; where Questie's has none ours stay)
        for key in pairs(want) do
            if not questies then
                entries[key], made[key] = anew[key], true
            elseif finished then
                theirs[key] = questies[key] or false
                if theirs[key] then entries[key] = anew[key] end
            end
            anew[key] = nil
        end
        making = nil
        if questies then tries = finished and 0 or TRIES + 1 end
        ns.Places:Forget()
        ns.Map:Refresh()
    end
    -- (never at once: done or failed in its first few milliseconds, it would lay the map out in the middle of its being laid out)
    C_Timer.After(0, Step)
end

-- Questie's database isn't there yet: looked for again in two seconds, a number of times.
local function Again()
    tries = tries + 1
    if tries > TRIES or waiting then return end
    waiting = true
    C_Timer.After(2, function()
        waiting = nil
        ns.Map:Refresh()
    end)
end

-- Makes the kinds wanted from Questie's database, if it has loaded.
local function Make(want)
    -- (another addon's inside: a fault in it must not take the rest of the view's work along, ns.Part)
    local source = ns.Part("townsfolk's database", Source)
    if not source then return Again() end
    local how = ns.Part("townsfolk's kinds", Knowing, source, want)
    if not how then tries = TRIES + 1 return end
    -- (QuestieDB alone has no lists of trainers: told by their titles many would be wrong, or in some languages none found)
    for _, k in ipairs(KINDS) do
        if want[k.key] and k.trainer and not source.folk then want[k.key], theirs[k.key] = nil, false end
    end
    if not next(want) then return end
    -- (only an NPC with a flag that one of them has is looked at further)
    local mask = 0
    for _, k in ipairs(KINDS) do
        if want[k.key] and k.flag and source.flags[k.flag] then mask = bit.bor(mask, source.flags[k.flag]) end
    end
    local ids, i = {}, 0
    for id in pairs(source.npcs) do ids[#ids + 1] = id end
    local Npc, placed, found, looked = source.Npc, {}, {}, false
    local Lacking = Ours(want, placed)
    local function Chunk()
        local stop = debugprofilestop() + BUDGET
        while i % 20 ~= 0 or debugprofilestop() < stop do
            i = i + 1
            local id = ids[i]
            if not id then return true end
            local flags = Npc(id, "npcFlags") or 0
            local sold = how.sells.ammo and how.sells.ammo[id]
            if bit.band(flags, mask) ~= 0 or sold or (want.spirit and id == SPIRIT) then
                local npc = { id = id, flags = flags, friendly = Npc(id, "friendlyToFaction"),
                    sub = (Npc(id, "subName") or ""):lower() }
                local keys = Townsfolk.Sort(npc, how)
                local spawns = keys and Npc(id, "spawns")
                if type(spawns) == "table" then
                    local info = { name = Npc(id, "name") or "?", sub = Npc(id, "subName"), low = Npc(id, "minLevel"), high = Npc(id, "maxLevel") }
                    -- (one walking about is one icon, but spirit healers: one of them at many places, each its own)
                    local walks, still = {}, {}
                    for _, key in ipairs(keys) do
                        local kind = BY_KEY[key]
                        if kind.id then still[#still + 1] = kind else walks[#walks + 1] = kind end
                    end
                    local any = #walks > 0 and Place(source, walks, spawns, info, true)
                    any = #still > 0 and Place(source, still, spawns, info, false) or any
                    if any then
                        placed[id] = true
                        for _, key in ipairs(keys) do found[key] = true end
                    end
                end
            end
        end
        return false
    end
    Run(want, function()
        if looked then return Lacking() end
        looked = Chunk()
        return false
    end, found)
end

-- On the map ----------------------------------------------------------------

local parent, ToCanvas, holder
local pool, free = {}, {}       -- every button, and those with nothing to show
local shown, now = {}, {}       -- what had a button the last time, and what has this time
local stamp = 0

-- The map is opened: a database that hadn't loaded for as long as it was waited for before may have by now.
function Townsfolk:Open() tries = 0 end

function Townsfolk:Create(over, toCanvas)
    parent, ToCanvas = over, toCanvas
    -- (under the dungeons' and flight masters' icons, which are a level over what they lie on)
    holder = CreateFrame("Frame", nil, parent)
    holder:SetAllPoints()
    holder:SetFrameLevel(parent:GetFrameLevel())
    self.entries, self.made, self.theirs = entries, made, theirs      -- (for the test)
end

local function LookOf(kind)
    return kind.look
end

local function Tip(self)
    local e = self.entry
    if not e then return end
    local info = e.info
    ns.Tip():SetOwner(self, "ANCHOR_RIGHT")
    ns.Tip():SetText(info.name, 1, 0.82, 0)
    if info.sub and info.sub ~= "" then ns.Tip():AddLine(info.sub, 1, 1, 1) end
    local range = ns.Icons.Range(info.low, info.high)
    if range then ns.Tip():AddLine("Level " .. range, 0.8, 0.8, 0.8) end
    ns.Tip():AddLine(e.kind.name, 0.6, 0.6, 0.6)
    ns.Tip():Show()
end

local function Button()
    local button = table.remove(free)
    if button then return button end
    -- (the pointer, but no clicks: a press on one is the map's, to drag it, go to a zone or set a pin, with a mouse or a controller)
    button = CreateFrame("Frame", nil, holder)
    button:SetFrameLevel(holder:GetFrameLevel())
    button.art = button:CreateTexture(nil, "ARTWORK")
    button.art:SetPoint("CENTER")
    button:SetScript("OnEnter", Tip)
    button:SetScript("OnLeave", function() ns.Tip():Hide() end)
    -- (after the scripts: setting OnEnter turns clicks on too)
    button:SetMouseMotionEnabled(true)
    button:SetMouseClickEnabled(false)
    pool[#pool + 1] = button
    return button
end

local function Dress(button, look, size)
    if button.look ~= look then
        button.look = look
        -- (an atlas a patch has taken away: the game's trainer sign)
        if type(look[1]) == "string" then
            if not (C_Texture.GetAtlasInfo(look[1]) and button.art:SetAtlas(look[1]) ~= false) then button.art:SetTexture(TRACK.trainer) end
        else
            button.art:SetTexture(look[1])
            button.art:SetTexCoord(0, 1, 0, 1)
        end
        button.size = nil
    end
    if button.size ~= size then
        button.size = size
        button:SetSize(size, size)
        -- (the button as large as what is seen, its picture larger by the air round it)
        button.art:SetSize(size / look[2], size / look[2])
    end
end

-- Room on the screen, so that none lies on another: what is taken, in cells of gap frame units, three numbers to each. A cell is
-- as wide as two icons may need to be apart, so that only those beside it need looking at.
local gap = 48
local taken, spare = {}, {}
local function Clear()
    for key, list in pairs(taken) do
        wipe(list)
        spare[#spare + 1] = list
        taken[key] = nil
    end
end
local function Take(cx, cy, size)
    local key = floor(cx / gap) * 100000 + floor(cy / gap)
    local list = taken[key]
    if not list then
        list = table.remove(spare) or {}
        taken[key] = list
    end
    list[#list + 1], list[#list + 2], list[#list + 3] = cx, cy, size
end
-- (the game's signs have air round them: a little of each may lie under the other)
local function Free(cx, cy, size)
    local i, j = floor(cx / gap), floor(cy / gap)
    for u = i - 1, i + 1 do
        for v = j - 1, j + 1 do
            local list = taken[u * 100000 + v]
            if list then
                for n = 1, #list, 3 do
                    local need = (size + list[n + 2]) * 0.38
                    if abs(list[n] - cx) < need and abs(list[n + 1] - cy) < need then return false end
                end
            end
        end
    end
    return true
end

-- The squares of the grid in view, by the numbers they have in it; middle: those about the middle first.
local order = {}
local function Cells(c1, c2, r1, r2, middle)
    wipe(order)
    if not middle then
        for c = c1, c2 do
            for r = r1, r2 do order[#order + 1] = c * 1000 + r end
        end
        return order
    end
    -- (ring by ring: all of its first and last column, and of those between only the ends)
    local cm, rm = floor((c1 + c2) / 2), floor((r1 + r2) / 2)
    for ring = 0, math.max(c2 - cm, cm - c1, r2 - rm, rm - r1) do
        for c = math.max(c1, cm - ring), math.min(c2, cm + ring) do
            local step = (abs(c - cm) == ring or ring == 0) and 1 or 2 * ring
            for r = rm - ring, rm + ring, step do
                if r >= r1 and r <= r2 then order[#order + 1] = c * 1000 + r end
            end
        end
    end
    return order
end
Townsfolk.Cells = Cells         -- (for the test)

-- What is on the map now, for the names to keep out of its way: tell(x, y, size) of each.
function Townsfolk:Icons(tell)
    for _, e in ipairs(shown) do
        if e.button then tell(e.x, e.y, e.button.size) end      -- (none where a fault stopped the last laying out halfway)
    end
end

function Townsfolk:Update(x1, y1, x2, y2, perPixel)
    if not parent then return end
    stamp = stamp + 1
    wipe(now)
    -- (what is on but not yet made is made, once at a time)
    local want, better, any
    for _, k in ipairs(KINDS) do
        if ns.db[k.setting] then
            any = true
            if not made[k.key] then
                want = want or {}
                want[k.key] = true
            elseif theirs[k.key] == nil and not k.mailbox then
                better = better or {}
                better[k.key] = true
            end
        end
    end
    -- (none on, and none shown: nothing to do, not even keeping clear of the other icons)
    if not any and #shown == 0 then return end
    -- (ours at once; then Questie's in their place, where there is one and it has loaded)
    if want and not making then
        Run(want, Ours(want))
    elseif better and not making and not waiting and tries <= TRIES and Townsfolk.Has() then
        Make(better)
    end
    local size = ns.Icons.Seen(perPixel, "folk")
    local apart = ns.db.declutter
    if apart then
        Clear()
        gap = 48 * (ns.db.iconSize or 1)
        local function Tell(x, y, wide)
            local cx, cy = ToCanvas(x, y)
            Take(cx, cy, wide)
        end
        ns.Doors:Icons(Tell)
        ns.Flights:Icons(Tell)
        ns.Fleet:Icons(Tell)
    end
    local many = 0
    local c1, c2, r1, r2 = floor(x1 / CELL), floor(x2 / CELL), floor(y1 / CELL), floor(y2 / CELL)
    -- (no more than MOST: from far off with every kind on there would be thousands. Where they may lie on each other, which is when
    -- there are so many, those about the middle of the view come first, or its right side had none; where they are kept apart the
    -- order stays, or which of two shows would change as the view moves)
    local cells
    local function Look(all)
        cells = cells or Cells(c1, c2, r1, r2, not apart)
        for i = 1, #cells do
            for _, e in ipairs(all[cells[i]] or {}) do
                if e.x > x1 and e.x < x2 and e.y > y1 and e.y < y2 then
                    local cx, cy = ToCanvas(e.x, e.y)
                    if not apart or Free(cx, cy, size) then
                        if apart then Take(cx, cy, size) end
                        many = many + 1
                        now[many], e.stamp, e.cx, e.cy = e, stamp, cx, cy
                        if many >= MOST then return true end
                    end
                end
            end
        end
    end
    for _, k in ipairs(ORDER) do
        local all = made[k.key] == true and ns.db[k.setting] and ns.Icons.Shown(k.far, perPixel, true) and entries[k.key]
        if all and Look(all) then break end
    end
    -- (a button stays with what it shows for as long as that shows: nothing is set on it again)
    for _, e in ipairs(shown) do
        -- (one has no button where a fault stopped the last laying out halfway)
        if e.stamp ~= stamp and e.button then
            e.button:Hide()
            e.button.entry = nil
            free[#free + 1] = e.button
            e.button = nil
        end
    end
    -- (changed over before the buttons are given out: a fault in that leaves none that nobody knows of)
    shown, now = now, shown
    for n = 1, many do
        local e = shown[n]
        local button = e.button
        if not button then
            button = Button()
            e.button, button.entry = button, e
            button:Show()
        end
        Dress(button, LookOf(e.kind), size)
        button:SetPoint("CENTER", parent, "TOPLEFT", e.cx, e.cy)
    end
    self.many = many            -- (for the test)
end
