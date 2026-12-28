-- What the real client was seen to do (the root CLAUDE.md's client facts)
-- and the simulator does not. Each is checked by checks.lua, which runs in
-- the game as well. Add one here only when it has been seen in game.
local Say = Testbed.Say

-- An addon that does what only Blizzard's code may: the client names it in this event, and shows a box.
local function Forbid(what)
    Say("blocked", what)
    A_Admin.FireEvent("ADDON_ACTION_FORBIDDEN", Testbed.addon or "?", "UNKNOWN()")
end

-- The combat log is closed to addons: even asking for it is forbidden.
Testbed.Method({ "Frame", "Button", "ScrollFrame", "StatusBar", "Slider", "EditBox", "CheckButton", "GameTooltip" }, "RegisterEvent", function(Register)
    return function(self, event, ...)
        if event == "COMBAT_LOG_EVENT_UNFILTERED" then return Forbid("RegisterEvent " .. event) end
        return Register(self, event, ...)
    end
end)

-- Since 1.60.1.71037 nothing in the client names the realm.
function GetRealmName() return "" end
function GetNormalizedRealmName() return "" end
function GetRealmID() return 0 end
function RegionalUniqueNamesEnabled() return true end

-- Characters have surnames: UnitName's second value, where other clients give a realm.
local FIRST, LAST = "Testa", "Bedford"
A_Admin.SetSurnameDisplayPolicy(true)
local Name = UnitName
function UnitName(unit)
    if unit == "player" then return FIRST, LAST end
    local name, second = Name(unit)
    -- Inside an instance a mob's name is a secret value; out in the world it can be read.
    if name and Testbed.World.inside and not UnitIsPlayer(unit) then return secretwrap(name), second end
    return name, second
end
UnitNameUnmodified = UnitName
function UnitFullName(unit) return UnitName(unit) end

-- A mob's health is secret everywhere.
for _, call in ipairs({ "UnitHealth", "UnitHealthMax" }) do
    local Real = _G[call]
    _G[call] = function(unit, ...)
        local value = Real(unit, ...)
        if value and UnitExists(unit) and not UnitIsPlayer(unit) and not issecretvalue(value) then return secretwrap(value) end
        return value
    end
end

-- The classic calls Forever's modern ones took the place of.
for _, gone in ipairs({ "GetSkillLineInfo", "GetNumSkillLines", "GetTradeSkillInfo", "GetNumTradeSkills", "GetFactionInfo", "GetNumFactions" }) do
    _G[gone] = nil
end
-- And standard Lua's that no client gives an addon.
io, os, require, package, module = nil

-- ReloadUI needs a click or a key: from a timer it is refused. (Drive.lua's clicks set hardware.)
local Reload = ReloadUI
function ReloadUI(...)
    if not Testbed.hardware then return Forbid("ReloadUI without a click or a key") end
    return Reload(...)
end

-- By hand only (testbed.ts open): the simulator stops a frame's handler after 200 ms, by its guess at the client's limit
-- and in a slower Lua, which left the map half drawn and stuck. What a timer calls isn't stopped, so the tested
-- addon's heavy handlers go through one, a frame late. A scenario's run keeps the limit, unless a line of it says "-- unstopped":
-- for an addon that sets many pictures at once, as one costs 2 ms here and next to nothing in the client. What took longer than
-- the limit is said then.
if Testbed.byHand or Testbed.unstopped then
    local LATER = { OnUpdate = true, OnClick = true, OnMouseDown = true, OnMouseUp = true, OnMouseWheel = true, OnDragStart = true, OnDragStop = true }
    local own = "AddOns/" .. Testbed.addon .. "/"
    local function Later(Set)
        return function(self, script, fn)
            if not (LATER[script] and type(fn) == "function") then return Set(self, script, fn) end
            return Set(self, script, function(frame, ...)
                local n, args = select("#", ...), { ... }
                C_Timer.After(0, function()
                    if not frame:IsVisible() then return end
                    local began = debugprofilestop()
                    fn(frame, unpack(args, 1, n))
                    local took = debugprofilestop() - began
                    if took > 200 and Testbed.unstopped then Say("slow", script, ("%.0f ms"):format(took)) end
                end)
            end)
        end
    end
    -- On the addon's own frames alone: Blizzard's code breaks when a method all frames share is another.
    local Create = CreateFrame
    function CreateFrame(...)
        local frame = Create(...)
        if debugstack(2, 1, 0):find(own, 1, true) then
            frame.SetScript, frame.HookScript = Later(frame.SetScript), Later(frame.HookScript)
        end
        return frame
    end
end

-- SetTexture says true for a file that isn't there; the client draws it black. Said here, as a picture may not show it.
do
    local texture = UIParent:CreateTexture()
    local methods = getmetatable(texture).__index
    local Set, seen = methods.SetTexture, {}
    methods.SetTexture = function(self, file, ...)
        local ok = Set(self, file, ...)
        if ok == false and type(file) == "string" and file ~= "" and not seen[file]
            and not debugstack(2, 1, 0):find("Blizzard_") then      -- (its own code asks for some that aren't there)
            seen[file] = true
            Say("missing", file)
        end
        return true
    end
    texture:Hide()
end

-- The client gives each addon 800 ms a second. The simulator takes all of them for one, the test's own frames too, and in a
-- slower Lua, so that Questie's start alone was over.
SetCVar("luaScriptBucketThrottleEnabled", "0")

-- The client's interface is 768 high at a scale of 1 whatever the screen; the simulator's is as many as the screen has
-- pixels. What works out a pixel's size from the two (as Blizzard's PixelUtil does) is told the same height as that.
do
    local Size = GetPhysicalScreenSize
    function GetPhysicalScreenSize()
        local w, h = Size()
        return w * 768 / h, 768
    end
end
