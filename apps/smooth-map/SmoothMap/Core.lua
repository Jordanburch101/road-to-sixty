local _, ns = ...

-- Smooth Map: the painted relief map of Azeroth in place of the world map's
-- own, with its water moving, mist over the low lands, and day and night by
-- the server's clock. The pictures are the addon Smooth Map Assets'.
--
-- SmoothMapDB (account):
--   on         the painted map shows; off is the game's own (/sm off)
--   theirs     it is off for OpenMap's map (OpenMap.lua)
--   pad        it shows with the game's Gamepad UI on too, for a controller
--              (Pad.lua)
--   time       "server", or "hour": the hour below, all the time, or
--              "cycle": a whole day every CYCLE seconds (Living.lua)
--   hour       0 to 24
--   water, mist, clouds, lights, whirl (the Maelstrom)    how strong each
--              is, 0 (off) to 1
--   slopes     how much the low sun and the moon light the slopes that face
--              them, 0 to 1
--   night      how dark the night is, 0 to 1
--   names      the names of lands, seas and zones shown; towns: those of towns
--              and small places
--   fleet      the boats and zeppelins shown, where they stop, and the lifts
--   doors      the entrances of dungeons and raids
--   flights    the flight masters, and learned: which of them each character
--              has (Flights.lua)
--   hero       the character's own model where they are, not the game's arrow
--              (off until it is asked for: too much for a first look. It was
--              on before 1.2.0, and stays so for who had the addon then)
--   glow       the zone under the pointer lights up, and its levels show
--   fog        the land not yet uncovered lies under an old print of itself,
--              which burns away as it is uncovered (Fog.lua)
--   fogLeft    for each character (by GUID), the parts still under it when
--              the map was last open: { ["map:file"] = true, ... } (Fog.lua)
--   iconSize   how large our own icons are, 0.6 to 2, and arrowSize: the
--              arrow where the character is (Icons.lua, Map.lua)
--   iconsFrom  from how many times closer than the whole world those icons
--              show, to 20; 0 for each kind's own distance (Icons.lua)
--   declutter  no townsfolk's icon lies on another icon
--   folk_<kind>    each kind of townsfolk shown (Townsfolk.lua has the list)
--   flyers     what flies the flight paths, Onyxia, Nefarian, and the birds
--   inside     opened under the ground, the map shows the cave the
--              character is in from close by
--   window     the window can be moved and resized, with no black round it
--   opens      where the map opens: one of Opening.WAYS
--   close      how much closer than their zone is seen whole it opens on
--              them, 0 to 10 (Camera.Closer)
--   follow, wait, leash, pace, ahead, gears    how it keeps after them while
--              it is open (Camera.lua)
--   wheel      what the wheel goes in on: one of Camera.WHEELS
--   step       how far a turn of it goes, 1 to 10
--   glide      how long the map glides on once let go of, 0 (not) to 10
--   find       how close Find me goes, as close
--   rects      where it was put, and how large (Window.lua)
--   view       where the map was looked at when it was closed, until the
--              next login or reload (Map.lua)
--   taxi       where a flight was last taken (Riders.lua)
--   dungeonMaps    inside a dungeon with a picture, the map shows it (DungeonView.lua)
--   runs       for each character (by GUID), the dungeon they are in or were
--              last, and which of its bosses they saw die there (Progress.lua)
--   bench      developer only: what /sm bench last measured, as text
--   whatsNewSeen   the newest version whose notes were shown (WhatsNew.lua)
--   look       LOOK: which looks those strengths were chosen for

local LOOK = 2
local DEFAULTS = {
    on = true, pad = true,
    time = "server", hour = 12, water = 1, mist = 1, clouds = 1, lights = 1, night = 1, whirl = 1, slopes = 1, names = true, towns = true, fleet = true, doors = true, flights = true, flyers = true, glow = true, fog = true, hero = false, inside = true, window = true, opens = "me",
    close = 0, follow = "off", wait = 30, leash = 15, pace = 5, ahead = 0, gears = false, wheel = "pointer", step = 4, glide = 5, find = 4,
    iconSize = 1, arrowSize = 1, iconsFrom = 0, dungeonMaps = true, declutter = true,
    -- (and folk_<kind> = false for each kind of townsfolk: Townsfolk.lua adds them, from its list)
}

ns.defaults, ns.db = DEFAULTS, {}

function ns.Print(text)
    print("|cffe8b866Smooth Map|r: " .. text)
end

-- One part of the map's work, by itself: where it fails the others go on. All of it was one script once, and whatever failed first
-- left the map without the character. Its first error goes where errors go, and /sm report names it. Gives what it gave, or nothing.
ns.broken = {}
local working
local function Broke(why)
    if ns.broken[working] then return end
    ns.broken[working] = tostring(why)
    geterrorhandler()(why)
end
function ns.Part(name, work, ...)
    local before = working
    working = name
    local ok, a, b, c = xpcall(work, Broke, ...)
    working = before
    if ok then return a, b, c end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
    if name ~= "SmoothMap" then return end
    self:UnregisterAllEvents()
    SmoothMapDB = type(SmoothMapDB) == "table" and SmoothMapDB or {}
    ns.known = next(SmoothMapDB) ~= nil         -- (the account had the addon before)
    ns.db = SmoothMapDB
    -- (before LOOK 2 full strength wasn't the website's look, so what was chosen then means something else)
    if ns.db.look ~= LOOK then
        for _, key in ipairs({ "water", "mist", "clouds", "lights", "night", "whirl" }) do ns.db[key] = nil end
        ns.db.look = LOOK
    end
    for key, value in pairs(DEFAULTS) do
        if type(ns.db[key]) ~= type(value) then ns.db[key] = value end
    end
    if not ns.Opening:Is(ns.db.opens) then ns.db.opens = DEFAULTS.opens end
    if not ns.Camera.Is(ns.Camera.FOLLOWS, ns.db.follow) then ns.db.follow = DEFAULTS.follow end
    if not ns.Camera.Is(ns.Camera.WHEELS, ns.db.wheel) then ns.db.wheel = DEFAULTS.wheel end
    if type(ns.db.rects) ~= "table" then ns.db.rects = {} end
    ns.Map:Start()
    --@debug@
    if ns.DungeonProbe then ns.DungeonProbe:Apply() end          -- (it goes on recording after a /reload)
    --@end-debug@
end)

SLASH_SMOOTHMAP1, SLASH_SMOOTHMAP2 = "/sm", "/smoothmap"
SlashCmdList.SMOOTHMAP = function(text)
    local command, rest = text:lower():match("^(%S*)%s*(.*)$")
    local hour = tonumber(rest)
    if command == "" then
        ns.Map:Toggle()
    elseif command == "on" or command == "off" then
        if command == "on" then ns.db.pad = true end
        if ns.OpenMap:Has() then
            ns.OpenMap:Choose(command == "on")
            return ns.Map:Switch()
        end
        ns.db.on, ns.db.theirs = command == "on", nil
        ns.Map:Switch()
        ns.Window:Refresh()
    elseif command == "time" and (rest == "server" or rest == "cycle") then
        ns.db.time = rest
        ns.Settings:Refresh()
    elseif command == "time" and hour and hour >= 0 and hour <= 24 then
        ns.db.time, ns.db.hour = "hour", hour
        ns.Settings:Refresh()
    elseif command == "changes" then
        ns.WhatsNew:Open()
    elseif command == "report" then
        -- (for somebody whose character or whose other addons' marks don't show, to pass on)
        ns.Print(("version %s; %s"):format(C_AddOns.GetAddOnMetadata("SmoothMap", "Version") or "?", ns.Hero:Report()))
        for name, why in pairs(ns.broken) do ns.Print(("Broken: %s, %s"):format(name, why)) end
        -- (what never came to be has nothing to say)
        local ok, layers = pcall(ns.Trays.Report, ns.Trays)
        if ok then ns.Print(layers) end
        ns.Print("Left where the flat map has them: " .. ns.Markers:Report())
    --@debug@
    elseif command == "where" then
        ns.Map:Where()
    elseif command == "bench" then
        ns.Bench:Start()
    elseif command == "pace" then
        ns.Hero:Command(rest)
    elseif command == "models" then
        ns.Models:Command(rest)
    elseif command == "dungeonprobe" then
        ns.DungeonProbe:Toggle()
    elseif command == "fog" then
        ns.Fog:Command(rest)
    --@end-debug@
    else
        ns.Print("/sm opens the map. /sm off shows the game's own, /sm on the painted one. /sm time server, /sm time cycle, or an hour: /sm time 21.5. /sm changes tells what is new. /sm report prints what to send along when something doesn't show")
    end
end
