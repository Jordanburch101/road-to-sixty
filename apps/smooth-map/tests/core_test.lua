-- What becomes of saved settings as the addon loads: run from apps/smooth-map with `luajit tests/core_test.lua`.
local failed = 0
local function Check(ok, what) if not ok then failed = failed + 1 print(what) end end
SlashCmdList = {}
local function Load(saved)
    local handler, started
    CreateFrame = function() return { RegisterEvent = function() end, UnregisterAllEvents = function() end, SetScript = function(_, _, fn) handler = fn end } end
    SmoothMapDB = saved
    local ns = { Map = { Start = function() started = true end } }
    for _, file in ipairs({ "Core", "Opening", "Camera" }) do assert(loadfile("SmoothMap/" .. file .. ".lua"))("SmoothMap", ns) end
    handler({ UnregisterAllEvents = function() end }, nil, "SmoothMap")
    Check(started and ns.db == SmoothMapDB, "it didn't start")
    return ns.db, ns
end

local db, ns = Load(nil)
Check(ns.known == false, "a new account is taken for an old one")
for key, value in pairs(ns.defaults) do Check(db[key] == value, "new, and " .. key .. " isn't as it should be") end
Check(db.hero == false and db.opens == "me" and db.follow == "off", "a new account's map isn't as Jordan wants it")

-- From 1.1.3: what they chose stays, and the character on the map, which was on then.
db, ns = Load({ look = 2, on = true, time = "hour", hour = 21, water = 0.5, mist = 1, clouds = 0, lights = 1, night = 0.3, whirl = 1, slopes = 1, names = false, towns = true, fleet = true, doors = true,
    flights = true, flyers = false, hero = true, inside = true, window = true, rects = { small = { 1, 2, 3, 4 } }, learned = { a = true }, view = { x = 1 } })
Check(ns.known == true, "an old account is taken for a new one")
Check(db.hero == true and db.hour == 21 and db.time == "hour" and db.water == 0.5 and db.clouds == 0 and db.night == 0.3 and not db.names and not db.flyers and db.rects.small[3] == 3 and db.learned.a, "what was chosen is lost")
Check(db.opens == "me" and db.follow == "off" and db.glow == true and db.wait == 30 and db.step == 4, "what is new isn't there")
Check(db.whatsNewSeen == nil, "it is taken to have seen what is new")

-- Nonsense, from a hand or from a version to come.
db = Load({ look = 2, opens = "nowhere", follow = 7, wheel = "up", rects = "none", hour = "late", on = "yes", glide = false })
Check(db.opens == "me" and db.follow == "off" and db.wheel == "pointer" and type(db.rects) == "table" and db.hour == 12 and db.on == true and db.glide == 5, "nonsense stays")
db = Load("broken")
Check(type(db) == "table" and db.on == true, "a broken file stops it")
-- What a test build had (1.2.0's own, before it was out).
db = Load({ look = 2, opens = "auto", follow = "idle", back = true })
Check(db.opens == "auto" and db.follow == "idle", "a choice is lost")
print(failed == 0 and "Core test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
