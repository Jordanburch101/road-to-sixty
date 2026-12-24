-- What a client does, as a list of answers. The same file runs in the game
-- and in the test bed, so the two can be laid side by side: in game link
-- this folder into Interface/AddOns, type /rtschecks, then /reload, and the
-- answers are in RoadToSixtyChecksDB. "/rtschecks all" also asks for what is
-- forbidden, which opens the game's "blocked from an action" box.
-- Nothing here names the character, the realm or anyone met.
local rows, order = {}, {}
local function Ask(name, fn, risky) order[#order + 1] = { name, fn, risky } end
local function Kind(v) if issecretvalue and issecretvalue(v) then return "secret" end return type(v) end

Ask("interface", function() return (select(4, GetBuildInfo())) end)
Ask("GetRealmName is empty", function() return GetRealmName() == "" end)
Ask("GetNormalizedRealmName is empty", function() return GetNormalizedRealmName() == "" end)
Ask("GetRealmID", function() return GetRealmID() end)
Ask("UnitName gives a surname", function() local _, second = UnitName("player") return second ~= nil and second ~= "" end)
Ask("RegionalUniqueNamesEnabled", function() return RegionalUniqueNamesEnabled() end)
for _, name in ipairs({ "GetSkillLineInfo", "GetTradeSkillInfo", "GetFactionInfo", "GetNumFactions", "GetProfessions", "GetProfessionInfo",
    "GetServerTime", "issecretvalue", "canaccesstable", "io", "os", "require", "package", "dofile", "loadfile", "loadstring", "setfenv", "newproxy" }) do
    Ask("type of " .. name, function() return type(_G[name]) end)
end
Ask("SetTexture of a missing file", function() return UIParent:CreateTexture():SetTexture("Interface\\AddOns\\NoSuchAddon\\gone") end)
Ask("DressUpModel:SetCustomRace", function() return type(CreateFrame("DressUpModel").SetCustomRace) end)
Ask("mount 6", function() return (C_MountJournal.GetMountInfoByID(6)) end)
local function World(id, u, v)
    local c, p = C_Map.GetWorldPosFromMapPos(id, CreateVector2D(u, v))
    return c and ("%d: %d, %d"):format(c, math.floor(p.x + 0.5), math.floor(p.y + 0.5)) or "nothing"
end
for _, id in ipairs({ 1414, 1415, 1436, 1453, 2521 }) do Ask("middle of map " .. id, function() return World(id, 0.5, 0.5) end) end
Ask("200 locals", function()
    local s = {}
    for i = 1, 201 do s[i] = "local a" .. i .. "=1" end
    return loadstring(table.concat(s, "\n", 1, 200)) ~= nil and loadstring(table.concat(s, "\n")) == nil
end)
Ask("60 upvalues", function()
    local s, u = {}, {}
    for i = 1, 61 do s[i], u[i] = "local a" .. i .. "=1", "a" .. i end
    return loadstring(table.concat(s, "\n") .. "\nreturn function() return " .. table.concat(u, "+") .. " end") == nil
end)
Ask("a clipped child is cut", function() local f = CreateFrame("Frame") f:SetClipsChildren(true) return f:DoesClipChildren() end)
Ask("target: name, health", function() return UnitExists("target") and not UnitIsPlayer("target") and Kind((UnitName("target"))) .. ", " .. Kind(UnitHealth("target")) or "no mob targeted" end)

-- Forbidden: each should raise ADDON_ACTION_FORBIDDEN, or be stopped.
local blocked = 0
local watch = CreateFrame("Frame")
watch:RegisterEvent("ADDON_ACTION_FORBIDDEN")
watch:SetScript("OnEvent", function() blocked = blocked + 1 end)
local function Blocks(fn) local was = blocked pcall(fn) return blocked > was end
Ask("combat log is forbidden", function() return Blocks(function() CreateFrame("Frame"):RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED") end) end, true)

local function Run(all)
    wipe(rows)
    for _, q in ipairs(order) do
        if all or not q[3] then
            local ok, answer = pcall(q[2])
            rows[q[1]] = ok and tostring(answer) or "error: " .. tostring(answer):gsub("^.-:%d+: ", "")
        end
    end
    RoadToSixtyChecksDB = { build = select(2, GetBuildInfo()), rows = rows }
    return rows
end
SLASH_RTSCHECKS1 = "/rtschecks"
function SlashCmdList.RTSCHECKS(text)
    Run(text == "all")
    print("Road to Sixty checks: done. Type /reload to save them.")
end
if Testbed then
    function Testbed.Checks()
        for name, answer in pairs(Run(true)) do Testbed.Say("check", name .. " = " .. answer) end
    end
end
