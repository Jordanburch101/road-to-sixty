-- Which kinds of townsfolk an NPC is taken for, and the levels' colours and words: run from apps/smooth-map with
-- `luajit tests/townsfolk_test.lua`.
local failed = 0
local function Check(ok, what) if not ok then failed = failed + 1 print(what) end end

function wipe(t) for k in pairs(t) do t[k] = nil end return t end     -- (the game's own)
local ns = { defaults = {}, db = {} }
assert(loadfile("SmoothMap/Icons.lua"))("SmoothMap", ns)
assert(loadfile("SmoothMap/Townsfolk.lua"))("SmoothMap", ns)
local Sort, Icons = ns.Townsfolk.Sort, ns.Icons

-- Questie's flags, as its database names them.
local FLAGS = { VENDOR = 128, TRAINER = 16, REPAIR = 4096, INNKEEPER = 65536, BANKER = 131072, AUCTIONEER = 2097152, STABLEMASTER = 4194304 }
local function How(want, more)
    local how = { want = {}, flags = FLAGS, faction = "A", class = "WARRIOR", trains = { [1103] = "cooking" }, sells = { ammo = { [5] = true } },
        classes = { { "warrior", "WARRIOR" }, { "hunter", "HUNTER" }, { "mage", "MAGE" } }, words = { { "schneider", "tailoring" } } }
    for _, key in ipairs(want) do how.want[key] = true end
    for k, v in pairs(more or {}) do how[k] = v end
    return how
end
local function Is(npc, want, expect, more)
    local got = Sort(npc, How(want, more))
    local text = got and table.concat(got, " ") or "none"
    Check(text == expect, ("%s: %s, not %s"):format(npc.sub or npc.id, text, expect))
end
local ALL = {}
for _, k in ipairs(ns.Townsfolk.KINDS) do ALL[#ALL + 1] = k.key end

-- Services, by their flags, of one's own side only.
Is({ id = 1, flags = 128 + 4096, friendly = "AH" }, ALL, "vendor repair")
Is({ id = 2, flags = 65536, friendly = "H" }, ALL, "none")
Is({ id = 2, flags = 65536, friendly = "H" }, ALL, "innkeeper", { faction = "H" })
Is({ id = 3, flags = 128, friendly = "A" }, { "repair" }, "none")
Is({ id = 5, flags = 128, friendly = "A" }, ALL, "vendor ammo")
-- Trainers: one's own class only, pets, each profession by Questie's lists, its English words, or the client's.
Is({ id = 10, flags = 16, friendly = "A", sub = "warrior trainer" }, ALL, "classTrainer")
Is({ id = 11, flags = 16, friendly = "A", sub = "mage trainer" }, ALL, "none")
Is({ id = 11, flags = 16, friendly = "A", sub = "mage trainer" }, ALL, "classTrainer", { class = "MAGE" })
Is({ id = 12, flags = 16, friendly = "A", sub = "pet trainer" }, ALL, "petTrainer")
Is({ id = 13, flags = 16, friendly = "A", sub = "journeyman blacksmith" }, ALL, "blacksmithing")
Is({ id = 14, flags = 16, friendly = "A", sub = "weaponsmith trainer" }, ALL, "blacksmithing")
Is({ id = 1103, flags = 16, friendly = "A", sub = "cuisinier" }, ALL, "cooking")
Is({ id = 15, flags = 16, friendly = "A", sub = "schneidermeister" }, ALL, "tailoring")
Is({ id = 16, flags = 16, friendly = "A", sub = "riding instructor" }, ALL, "otherTrainer")
Is({ id = 17, flags = 16 + 128, friendly = "A", sub = "expert alchemist" }, { "alchemy", "vendor" }, "vendor alchemy")
-- In a language whose titles don't have the class's name: by Questie's lists, and a pet trainer by what the known ones are called
-- (also where the lists have them among the hunters').
local LISTS = { teaches = { [30] = "WARRIOR", [31] = "MAGE", [32] = "HUNTER" }, pets = { ["tierausbilder"] = true } }
Is({ id = 30, flags = 16, friendly = "A", sub = "наставник воинов" }, ALL, "classTrainer", LISTS)
Is({ id = 31, flags = 16, friendly = "A", sub = "magielehrer" }, ALL, "none", LISTS)
Is({ id = 32, flags = 16, friendly = "A", sub = "tierausbilder" }, ALL, "petTrainer", LISTS)
-- Spirit healers are anyone's; rare mobs are no kind.
Is({ id = 6491, flags = 0, friendly = "" }, ALL, "spirit")
Is({ id = 20, flags = 0, rank = 4, friendly = "" }, ALL, "none")
-- What isn't wanted is never found.
Is({ id = 1, flags = 128 + 4096, friendly = "AH" }, {}, "none")

-- Every kind has a look, a tick of its own off at first, and somewhere in the settings.
for _, k in ipairs(ns.Townsfolk.KINDS) do
    Check(k.look and k.look[1] and k.far and k.far > 0 and k.group, k.key .. " isn't whole")
    Check(ns.defaults["folk_" .. k.key] == false, k.key .. " has no default, or it is on")
    -- (no square icon of the game's on the map: what has a shape of its own is asked for by atlas, the rest are the minimap's and the
    -- gossip window's signs and the resurrection sign, by file)
    local SHAPED = { [136451] = 1, [136452] = 1, [136453] = 1, [136455] = 1, [136458] = 1, [136459] = 1, [136463] = 1, [136465] = 1, [136466] = 1,
        [132060] = 1, [525917] = 1 }
    for _, look in ipairs({ k.look }) do
        Check(type(look[1]) == "string" or SHAPED[look[1]], ("%s uses %s, which may be a square icon"):format(k.key, tostring(look[1])))
    end
end

-- One size by what is seen (#374, B): every look says how much of its square it fills; places a step larger than townsfolk, and
-- both shrink from far off by the same rule.
for _, k in ipairs(ns.Townsfolk.KINDS) do
    for _, look in ipairs({ k.look }) do Check(look[2] > 0.5 and look[2] <= 1, k.key .. "'s look has no fill, or one that can't be") end
end
ns.db.iconSize = 1
Check(Icons.Seen(1, "place") == 26 and Icons.Seen(1, "folk") == 20, "close by, places aren't 26 and townsfolk 20")
Check(math.abs(Icons.Size(1, "place", 0.68) - 26 / 0.68) < 1e-9, "a picture with air round it isn't drawn larger")
Check(Icons.Seen(100, "place") / 26 == Icons.Seen(100, "folk") / 20, "from far off they shrink by different rules")
ns.db.iconSize = 2
Check(Icons.Seen(1, "folk") == 40, "the icon size setting does nothing")
ns.db.iconSize = nil

-- Levels: their words and colours, as the quest log has them.
Check(Icons.Range(24, 32) == "24-32" and Icons.Range(60, 60) == "60" and Icons.Range(0, 0) == nil and Icons.Range(nil) == nil, "level ranges read wrong")
local function Colour(level, mine)
    local r, g, b = Icons.Colour(level, mine)
    return r == 1 and g < 0.2 and "red" or r == 1 and g < 0.6 and "orange" or r == 1 and "yellow" or g > r and "green" or "grey"
end
Check(Colour(30, 20) == "red" and Colour(23, 20) == "orange" and Colour(21, 20) == "yellow" and Colour(18, 20) == "yellow", "harder levels wrongly coloured")
Check(Colour(15, 20) == "green" and Colour(13, 20) == "grey" and Colour(52, 60) == "green" and Colour(51, 60) == "grey", "easier levels wrongly coloured")
Check(Colour(1, 5) == "green", "nothing is grey at level 5")

-- The grid's squares in view: each once, in both orders, and from the middle outwards where that is asked for.
for _, v in ipairs({ { 3, 9, 2, 5 }, { 0, 0, 7, 7 }, { 4, 5, 0, 11 } }) do
    for _, middle in ipairs({ false, true }) do
        local list, seen, far, twice = ns.Townsfolk.Cells(v[1], v[2], v[3], v[4], middle), {}, 0, false
        local cm, rm = math.floor((v[1] + v[2]) / 2), math.floor((v[3] + v[4]) / 2)
        for _, key in ipairs(list) do
            local c, r = math.floor(key / 1000), key % 1000
            local d = math.max(math.abs(c - cm), math.abs(r - rm))
            twice = twice or seen[key] or c < v[1] or c > v[2] or r < v[3] or r > v[4]
            if middle and d < far then twice = true end
            seen[key], far = true, d
        end
        Check(#list == (v[2] - v[1] + 1) * (v[4] - v[3] + 1) and not twice, "the grid's squares in view, " .. (middle and "middle first" or "in order") .. ": " .. #list)
    end
end

-- Our own list: every line whole, its kinds ones there are, its places on a map, and each kind for both sides.
assert(loadfile("SmoothMap/TownsfolkPlaces.lua"))("SmoothMap", ns)
local KEYS, have = {}, {}
for _, k in ipairs(ns.Townsfolk.KINDS) do KEYS[k.key] = true end
for line in ns.TownsfolkPlaces:gmatch("[^\r\n]+") do
    local who, name, kinds, where = line:match("^%d*([AH]+);([^;]+);[^;]*;[%d-]*;([^;]+);([^;]+)$")
    Check(who, "a line of our own list isn't whole: " .. line)
    for key, class in (kinds or ""):gmatch("(%a+):?(%u*)") do
        Check(KEYS[key] and (key == "classTrainer") == (class ~= ""), name .. " is of a kind there isn't: " .. key)
        for side in who:gmatch(".") do have[key .. side] = true end
    end
    local maps, n = 0, 0
    for uiMap, places in (where or ""):gmatch("(%d+):([^/]+)") do
        maps = maps + 1
        for x, y in places:gmatch("([%d.]+),([%d.]+)") do
            n = n + 1
            Check(tonumber(x) <= 100 and tonumber(y) <= 100, name .. " is off the map " .. uiMap)
        end
    end
    Check(maps > 0 and n >= maps, (name or line) .. " is nowhere")
end
for key in pairs(KEYS) do Check(have[key .. "A"] and have[key .. "H"], "our own list has no " .. key .. " for one side") end

print(failed == 0 and "Townsfolk test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
