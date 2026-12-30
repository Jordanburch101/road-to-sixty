-- Which notes a login shows, and that CHANGELOG.md gives some: run from apps/smooth-map with `luajit tests/whatsnew_test.lua`.
local failed = 0
local function Check(ok, what) if not ok then failed = failed + 1 print(what) end end
local handler, timers, printed = nil, {}, nil
local version, combat = "1.2.0", false
C_AddOns = { GetAddOnMetadata = function() return version end }
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
InCombatLockdown = function() return combat end
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function(_, _, fn) handler = fn end } end
local gamepad = false
local ns = { db = {}, Print = function(text) printed = text end, On = function() return true end, Pad = { In = function() return gamepad end } }
assert(loadfile("SmoothMap/WhatsNew.lua"))("SmoothMap", ns)
local W, shown = ns.WhatsNew, nil
function W:Show(list) shown = list end

local data = {}
for _, v in ipairs({ "1.3.0", "1.2.1", "1.2.0", "1.1.3", "1.1.2", "1.1.1", "1.1.0", "1.0.2", "1.0.1", "1.0.0" }) do data[#data + 1] = { version = v, sections = {} } end
local function Is(current, seen, known, want, noted)
    local list, after = W.AtLogin(data, current, seen, known)
    local got = {}
    for _, v in ipairs(list or {}) do got[#got + 1] = v.version end
    got = table.concat(got, " ") .. (list and list.cut and " ..." or "")
    Check(got == want and after == noted, ("%s after %s, known %s: '%s', noted %s"):format(current, tostring(seen), tostring(known), got, tostring(after)))
end
Is("1.2.0", nil, true, "1.2.0", "1.2.0")                        -- (from before there was the window)
Is("1.2.0", nil, false, "", "1.2.0")                            -- (new)
Is("1.2.1", "1.2.0", true, "", "1.2.0")                         -- (a fix)
Is("1.3.0", "1.2.0", true, "1.3.0 1.2.1", "1.3.0")              -- (and what that fix was, with the next)
Is("1.2.1", "1.1.3", true, "1.2.1 1.2.0", "1.2.1")              -- (never ran 1.2.0)
Is("1.2.0", "1.2.0", true, "", "1.2.0")
Is("1.1.3", "1.2.0", true, "", "1.2.0")                         -- (gone back a version)
Is("1.3.0", "0.9.0", true, "1.3.0 1.2.1 1.2.0 1.1.3 1.1.2 1.1.1 1.1.0 1.0.2 ...", "1.3.0")
Is("1.3.0-beta1", "1.2.0", true, "", "1.2.0")
Is("@project-version@", nil, true, "", nil)
Is("1.2.0", "nonsense", true, "1.2.0", "1.2.0")

-- At login: noted as it shows, and not in a fight.
ns.WhatsNewData, ns.known, ns.db.whatsNewSeen = data, true, "1.1.3"
handler(nil, "PLAYER_LOGIN")
Check(#timers == 1 and not shown and ns.db.whatsNewSeen == "1.1.3", "noted before it has shown")
combat = true
timers[1]()
Check(not shown, "shown in a fight")
combat = false
handler(nil, "PLAYER_REGEN_ENABLED")
Check(shown and #shown == 1 and ns.db.whatsNewSeen == "1.2.0", "not shown after it")
shown, timers = nil, {}
handler(nil, "PLAYER_LOGIN")
handler(nil, "PLAYER_REGEN_ENABLED")
Check(#timers == 0 and not shown, "shown twice")
-- With a controller: as the map is next opened, whose cursor can close it, and once.
gamepad, timers, ns.db.whatsNewSeen = true, {}, "1.1.3"
handler(nil, "PLAYER_LOGIN")
timers[1]()
handler(nil, "PLAYER_REGEN_ENABLED")
Check(not shown and ns.db.whatsNewSeen == "1.1.3", "with a controller it shows where nothing can close it")
WorldMapFrame = { IsShown = function() return true end }
W:Opened()
Check(shown and ns.db.whatsNewSeen == "1.2.0", "nor as the map opens")
shown = nil
W:Opened()
Check(not shown, "shown each time the map opens")
gamepad, WorldMapFrame = false, nil
W:Open()
Check(shown and #shown == 8 and shown.cut, "/sm changes doesn't show the newest")
ns.WhatsNewData, shown = nil, nil
W:Open()
Check(not shown and printed, "without notes it says nothing")

-- The real ones: every version has notes, in plain words.
local file = assert(io.open("CHANGELOG.md", "rb"))
local real = dofile("../addon/scripts/whatsnew-data.lua").Parse(file:read("*a"))
file:close()
Check(#real >= 5, "CHANGELOG.md's versions weren't read")
for _, v in ipairs(real) do
    local n = 0
    for _, section in ipairs(v.sections) do for _, note in ipairs(section[2]) do n = n + 1 Check(not note:find("[`%*]"), v.version .. ": " .. note) end end
    Check(n > 0 or v.version == "1.0.0", v.version .. " has no notes")
end
print(failed == 0 and "What's new test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
