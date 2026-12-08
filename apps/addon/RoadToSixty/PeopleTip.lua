local _, ns = ...

-- A line on a player's tooltip for someone this character has grouped with
-- (ns.char.people, Groups.lua): how many parties together and the time in
-- them, the dungeons run together, and the same for raids. An experiment;
-- the option peopleTip turns it off. Saves nothing.
--
-- Forever fills tooltips from tooltip data, so the line goes in a post call
-- for unit tooltips (TooltipDataProcessor, as Blizzard's own
-- TooltipDataRules.lua adds its lines); the post calls run before the
-- tooltip's Show, which sizes it. The Anniversary client defines
-- TooltipDataProcessor too but its GameTooltip never runs the post calls
-- (it lacks TooltipDataHandlerMixin), so only a tooltip with that mixin's
-- GetPrimaryTooltipData takes the post call, and the rest the older
-- OnTooltipSetUnit hook.
--
-- Tooltip addons rewrite the unit tooltip in their own post call: TacoTip
-- reads back only the left text of every line, rewrites them in place and
-- hides the lines past its own. A line added before it would lose its right
-- half or vanish, so the hook goes in at PLAYER_LOGIN, after every addon has
-- added its own, and the line is one left text ("Grouped: 4 times"), as
-- TacoTip's own lines are.

local function Times(n)
    return n == 1 and "once" or (n .. " times")
end

-- "4 times, 2h 13m, 3 dungeons"; nil when there is nothing to say.
local function Describe(count, seconds, runs, runWord)
    if count <= 0 and runs <= 0 then return end
    local parts = {}
    if count > 0 then parts[#parts + 1] = Times(count) end
    if seconds >= 60 then parts[#parts + 1] = ns.FormatDuration(seconds) end
    if runs > 0 then parts[#parts + 1] = runs .. " " .. runWord .. (runs == 1 and "" or "s") end
    return table.concat(parts, ", ")
end

local function AddLines(tooltip, guid)
    if ns.db and ns.db.peopleTip == false then return end
    local people = ns.char and ns.char.people
    local p = guid and people and people[guid]
    if not p then return end
    local T = ns.Tally.Total
    local party = Describe(T(p.groups), T(p.seconds), T(p.dungeons), "dungeon")
    local raid = Describe(T(p.raids), T(p.raidSeconds), T(p.raidRuns), "raid run")
    if not party and not raid then return end
    local r, g, b = 1, 0.82, 0
    if NORMAL_FONT_COLOR then r, g, b = NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b end
    if party then tooltip:AddLine("Grouped: |cffffffff" .. party .. "|r", r, g, b) end
    if raid then tooltip:AddLine("Raided: |cffffffff" .. raid .. "|r", r, g, b) end
    return true
end

-- The GUID of a tooltip's unit when it is another player; nil otherwise, or
-- when the client hides it (secret values, wrapped in pcall).
local function PlayerGUID(tooltip, data)
    local ok, guid = pcall(function()
        local guid = data and data.guid
        if not guid then
            local _, unit = tooltip:GetUnit()
            if not unit or not UnitIsPlayer(unit) or UnitIsUnit(unit, "player") then return end
            guid = UnitGUID(unit)
        end
        if issecretvalue and issecretvalue(guid) then return end
        if type(guid) ~= "string" or not guid:find("^Player%-") or guid == UnitGUID("player") then return end
        return guid
    end)
    return ok and guid or nil
end

-- True when lines were added. The tooltip data path sizes the tooltip
-- after its post calls; the older hook has to show it again to fit them.
local function OnUnit(tooltip, data)
    if tooltip ~= GameTooltip then return end
    local guid = PlayerGUID(tooltip, data)
    return guid and AddLines(tooltip, guid)
end

ns.On("PLAYER_LOGIN", function()
    local tip = GameTooltip ---@type table
    if tip.GetPrimaryTooltipData and TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
        and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip, data)
            ns.SafeCall(OnUnit, tooltip, data)
        end)
    else
        GameTooltip:HookScript("OnTooltipSetUnit", function(tooltip)
            ns.SafeCall(function()
                if OnUnit(tooltip) then tooltip:Show() end
            end)
        end)
    end
end)
