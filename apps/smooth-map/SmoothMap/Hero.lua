local _, ns = ...

-- The character on foot, in place of the game's arrow: the player's own
-- model, in the gear they wear (Models.lua), standing where they stand and
-- looking the way they look, with gold light at their feet to find them by.
-- Mounted, they sit on their mount, and it runs. In a fight they swing what they hold, and the light beats red.
-- One size on the screen at every zoom, as the arrow is; it stands, runs and
-- swims as they do. In the air Riders.lua draws them. The arrow is there
-- when the setting is off, or the game shows no model.

local Hero = {}
ns.Hero = Hero

local GLOW = "Interface\\AddOns\\SmoothMapAssets\\Living\\whirl\\flash"
local COS = math.cos(math.rad(35))
-- size: how large a yard of them is, in the window's units (from so far above, a human is some 35 high at 25); light, shine: how wide
-- the light is, and how strong; pace: how fast their legs go, as a part of the animation's own; walks: with the walking one;
-- ride: how large they are on a mount, as a part of that; gallop: how fast the mount's legs go, as pace is for theirs.
-- They are drawn many times larger than the land, so at its own pace they ran as on a treadmill, and at the land's they would hardly move.
local LOOK = { size = 25, light = 95, shine = 0.45, pace = 0.4, walks = false, ride = 0.6, gallop = 0.75 }
local SOFT, JUMP = 12, 40       -- how quickly they follow their place (it is looked up ten times a second); picture units further than that at once is another place
local STAND, WALK, RUN, DEAD, FLOAT, SWIM = 0, 4, 5, 6, 41, 42          -- the game's animations
local PACE, GALLOP = 7, 11      -- yards a second a run is, and a mount's
-- A swing and the stance between two, by what is in the main hand: nothing, one hand, two hands, or a staff or polearm.
local FISTS, ONE, TWO, LONG = { 16, 25 }, { 17, 26 }, { 18, 27 }, { 19, 28 }
local SWING, ROUND = 1, 2.2     -- seconds a swing takes, and from one to the next
local GOLD, RED = { 1, 0.78, 0.3 }, { 1, 0.12, 0.06 }
local BEAT, TURNS = 5.5, 6      -- how fast the light beats in a fight, and how quickly it turns red, and gold again

local stage, glow, parent, ToCanvas
local x, y
local swings = FISTS
local red, began = 0, nil       -- how red the light is, and when the fight began

local function Weapon()
    local item = GetInventoryItemID("player", 16)
    local slot, icon, class, kind
    if item then slot, icon, class, kind = select(4, C_Item.GetItemInfoInstant(item)) end
    -- (weapons are 2: of those 6 is a polearm, 10 a staff)
    swings = not item and FISTS or slot ~= "INVTYPE_2HWEAPON" and ONE or class == 2 and (kind == 6 or kind == 10) and LONG or TWO
end

-- The look of the mount they sit on just now, or nil.
local rides, mount, askedAt = false, nil, 0
local function Mount()
    local on = IsMounted() and not UnitOnTaxi("player")
    -- (asked again now and then: one mount may be changed for another, and the list of them may come late)
    if on == rides and (not on or GetTime() - askedAt < 2) then return mount end
    rides, mount, askedAt = on, nil, GetTime()
    if not on then return end
    for _, id in ipairs(C_MountJournal.GetMountIDs()) do
        if select(4, C_MountJournal.GetMountInfoByID(id)) then
            local look, _, _, own = C_MountJournal.GetMountInfoExtraByID(id)
            if not look then
                local all = C_MountJournal.GetMountAllCreatureDisplayInfoByID(id)
                look = all and all[1] and all[1].creatureDisplayID
            end
            -- (one that is the character themselves, in another shape, has no rider)
            mount = not own and look or nil
        end
    end
    return mount
end

-- The light: gold, or beating red in a fight.
local function Light(elapsed, fights)
    local to = fights and 1 or 0
    if red == to and to == 0 then return end
    red = red + (to - red) * (1 - math.exp(-TURNS * elapsed))
    if math.abs(red - to) < 0.01 then red = to end
    glow:SetVertexColor(GOLD[1] + (RED[1] - GOLD[1]) * red, GOLD[2] + (RED[2] - GOLD[2]) * red, GOLD[3] + (RED[3] - GOLD[3]) * red)
    glow:SetAlpha(math.min(1, LOOK.shine * (1 + red * (0.35 + 0.45 * math.sin(GetTime() * BEAT)))))
end

function Hero:Shine()
    glow:SetAlpha(LOOK.shine)
    glow:SetSize(LOOK.light, LOOK.light * COS)
end

function Hero:Create(top, toCanvas)
    parent, ToCanvas = top, toCanvas
    stage = ns.Models.Stage(top, top:GetFrameLevel() + 1)
    glow = ns.Soft(top:CreateTexture(nil, "BACKGROUND"))
    glow:SetTexture(GLOW, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(unpack(GOLD))
    glow:Hide()
    --@debug@
    for key, value in pairs(ns.db.heroLook or {}) do LOOK[key] = value end
    --@end-debug@
    self:Shine()
    -- (other gear, or another shape)
    local changed = CreateFrame("Frame", nil, top)
    changed:RegisterUnitEvent("UNIT_MODEL_CHANGED", "player")
    changed:SetScript("OnEvent", function()
        Weapon()
        self.stale = true
    end)
    Weapon()
end

function Hero:Report()
    return (ns.db.hero and "character" or "arrow") .. (self.drawn and ", drawn; " or ", not drawn; ") .. (stage and stage:Report() or "map not opened yet")
end

-- Every frame: their place on the picture (nil when there is none to be shown), and which way they look, as the game says it. True
-- when they are drawn, and the arrow isn't to be.
function Hero:Step(elapsed, px, py, facing)
    local drawn, coming = false, false
    if px and ns.db.hero then
        if not x or math.abs(px - x) + math.abs(py - y) > JUMP then x, y = px, py end
        local k = 1 - math.exp(-SOFT * elapsed)
        x, y = x + (px - x) * k, y + (py - y) * k
        local cx, cy = ToCanvas(x, y)
        local speed, swims = GetUnitSpeed("player"), IsSwimming()
        if issecretvalue and issecretvalue(speed) then speed = 0 end
        local fights = InCombatLockdown()
        --@debug@
        fights = fights or self.fights
        --@end-debug@
        -- (not in the middle of a fight: as a model is made anew it is gone for a moment)
        if self.stale and not fights then
            self.stale = nil
            stage:Redress("player")
        end
        began = fights and (began or GetTime()) or nil
        local still = swims and FLOAT or began and swings[(GetTime() - began) % ROUND < SWING and 1 or 2] or STAND
        local does = UnitIsDead("player") and not UnitIsGhost("player") and DEAD or speed > 0 and (swims and SWIM or LOOK.walks and WALK or RUN) or still
        -- (the game's nought is north, ours east)
        local dx, dy, yaw = cx - parent:GetWidth() / 2, cy + parent:GetHeight() / 2, facing + math.pi / 2
        local under, stands = Mount(), nil
        if under then
            stands = stage:Stand("player", dx, dy, LOOK.size * LOOK.ride, yaw, speed > 0 and RUN or STAND, speed > 0 and LOOK.gallop * math.max(0.5, speed / GALLOP) or 1, false, under)
        end
        -- (on foot until the mount is there)
        if stands then stage:Hide("player") elseif not under then stage:Hide("mount") end
        if not stands then
            stands = stage:Stand("player", dx, dy, LOOK.size, yaw, does, speed > 0 and does ~= DEAD and LOOK.pace * math.max(0.5, speed / PACE) or 1, began ~= nil and not swims)
        end
        drawn, coming = stands == true, stands == nil
        if drawn then
            glow:SetPoint("CENTER", parent, "TOPLEFT", cx, cy)
            Light(elapsed, began ~= nil)
        end
    end
    if self.drawn ~= drawn then
        self.drawn = drawn
        glow:SetShown(drawn)
    end
    if not drawn and not coming and x then
        x, y = nil, nil
        stage:Hide("player")
        stage:Hide("mount")
    end
    return drawn and not stage.unsure
end

--@debug@
-- /sm pace   sliders for how they look, over the map; what is set stays, in SmoothMapDB.heroLook
local SLIDERS = {
    { "pace", "Leg speed", 0.1, 1.5, 0.05 }, { "size", "Size", 16, 70, 1 }, { "gallop", "Leg speed when mounted", 0.1, 1.5, 0.05 }, { "ride", "Size when mounted", 0.4, 1.2, 0.05 }, { "shine", "Glow strength", 0, 1, 0.05 }, { "light", "Glow width", 30, 220, 5 },
}
local WAS = {}
for key, value in pairs(LOOK) do WAS[key] = value end
local panel
local function Build(self)
    local refresh = {}
    local function Set(key, value)
        LOOK[key] = value
        ns.db.heroLook = ns.db.heroLook or {}
        ns.db.heroLook[key] = value
        self:Shine()
    end
    panel = CreateFrame("Frame", nil, parent, "TooltipBackdropTemplate")
    panel:SetSize(230, 56 + #SLIDERS * 40 + 56)
    panel:SetPoint("TOPLEFT", 50, -10)
    panel:SetFrameLevel(parent:GetFrameLevel() + 50)
    panel:EnableMouse(true)
    panel:Hide()
    for i, d in ipairs(SLIDERS) do
        local key, name, low, high, step = unpack(d)
        local y = -10 - (i - 1) * 40
        local text = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        text:SetPoint("TOPLEFT", 14, y)
        local slider = CreateFrame("Slider", nil, panel, "MinimalSliderTemplate")
        slider:SetPoint("TOPLEFT", 14, y - 14)
        slider:SetPoint("RIGHT", -14, 0)
        slider:SetHeight(18)
        slider:SetMinMaxValues(low, high)
        slider:SetValueStep(step)
        slider:SetObeyStepOnDrag(true)
        slider:SetScript("OnValueChanged", function(_, value, byHand)
            if byHand then Set(key, value) end
            text:SetText((("%s: %.2f"):format(name, value):gsub("%.00$", "")))
        end)
        refresh[i] = function() slider:SetValue(LOOK[key]) end
    end
    local function Check(y, name, get, set)
        local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check:SetPoint("BOTTOMLEFT", 10, y)
        local label = check:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        label:SetPoint("LEFT", check, "RIGHT", 4, 0)
        label:SetText(name)
        check:SetScript("OnClick", function(box) set(box:GetChecked() and true or false) end)
        refresh[#refresh + 1] = function() check:SetChecked(get()) end
    end
    Check(60, "Walking animation", function() return LOOK.walks end, function(on) Set("walks", on) end)
    Check(34, "As if in combat", function() return self.fights end, function(on) self.fights = on end)
    local back = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    back:SetSize(90, 22)
    back:SetPoint("BOTTOMLEFT", 12, 10)
    back:SetText("Defaults")
    local function Refresh() for _, one in ipairs(refresh) do one() end end
    back:SetScript("OnClick", function()
        for key, value in pairs(WAS) do LOOK[key] = value end
        ns.db.heroLook, self.fights = nil, nil
        self:Shine()
        Refresh()
    end)
    Refresh()
end
function Hero:Command()
    if not panel then
        local ok, why = pcall(Build, self)
        if not ok then
            ns.Print("the sliders: " .. tostring(why))
            if panel then panel:Hide() end
            panel = nil
            return
        end
    end
    panel:SetShown(not panel:IsShown())
end
--@end-debug@
