local _, ns = ...

-- Smooth Map: the painted relief map of Azeroth in a window of its own, with
-- its water moving, mist over the low lands, and day and night by the
-- server's clock. The pictures are the addon Smooth Map Assets'.
--
-- SmoothMapDB (account):
--   time       "server", or "hour": the hour below, all the time, or
--              "cycle": a whole day every CYCLE seconds (Living.lua)
--   hour       0 to 24
--   water, mist, clouds, lights, whirl (the Maelstrom)    how strong each
--              is, 0 (off) to 1
--   night      how dark the night is, 0 to 1
--   names      zones' names shown
--   size       the window's { width, height }

local DEFAULTS = {
    time = "server", hour = 12, water = 0.7, mist = 0.7, clouds = 0.5, lights = 1, night = 0.85, whirl = 1, names = true,
}

ns.defaults, ns.db = DEFAULTS, {}

BINDING_HEADER_SMOOTHMAP = "Smooth Map"
BINDING_NAME_SMOOTHMAP_TOGGLE = "Open or close Smooth Map"

function ns.Print(text)
    print("|cffe8b866Smooth Map|r: " .. text)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, _, name)
    if name ~= "SmoothMap" then return end
    self:UnregisterAllEvents()
    SmoothMapDB = type(SmoothMapDB) == "table" and SmoothMapDB or {}
    ns.db = SmoothMapDB
    for key, value in pairs(DEFAULTS) do
        if type(ns.db[key]) ~= type(value) then ns.db[key] = value end
    end
end)

function SmoothMap_Toggle()
    ns.Map:Toggle()
end

SLASH_SMOOTHMAP1, SLASH_SMOOTHMAP2 = "/sm", "/smoothmap"
SlashCmdList.SMOOTHMAP = function(text)
    local command, rest = text:lower():match("^(%S*)%s*(.*)$")
    local hour = tonumber(rest)
    if command == "" then
        ns.Map:Toggle()
    elseif command == "time" and (rest == "server" or rest == "cycle") then
        ns.db.time = rest
        ns.Settings:Refresh()
    elseif command == "time" and hour and hour >= 0 and hour <= 24 then
        ns.db.time, ns.db.hour = "hour", hour
        ns.Settings:Refresh()
    else
        ns.Print("/sm opens the map. /sm time server, /sm time cycle, or an hour: /sm time 21.5")
    end
end
