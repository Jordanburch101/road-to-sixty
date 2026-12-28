local _, ns = ...

-- The character on foot, in place of the game's arrow: the player's own
-- model, in the gear they wear (Models.lua), standing where they stand and
-- looking the way they look, with gold light at their feet to find them by.
-- One size on the screen at every zoom, as the arrow is; it stands, runs and
-- swims as they do. In the air Riders.lua draws them. The arrow is there
-- when the setting is off, or the game shows no model.

local Hero = {}
ns.Hero = Hero

local GLOW = "Interface\\AddOns\\SmoothMapAssets\\Living\\whirl\\flash"
local COS = math.cos(math.rad(35))
local YARD = 30                 -- how large a yard of them is, in the window's units: from so far above, a human is some 40 high
local LIGHT, FAINT = 96, 0.55   -- how wide the light is, and how strong
local SOFT, JUMP = 12, 40       -- how quickly they follow their place (it is looked up ten times a second); picture units further than that at once is another place
local STAND, WALK, RUN, DEAD, FLOAT, SWIM = 0, 4, 5, 6, 41, 42          -- the game's animations
-- Yards a second the running one is made for. They are drawn many times larger than the land, so at its own pace they ran as on a
-- treadmill, and at the land's they would hardly move: it goes at a part of its own.
local PACE = 7
Hero.calm, Hero.goes = 0.45, RUN

local stage, glow, parent, ToCanvas
local x, y

function Hero:Create(top, toCanvas)
    parent, ToCanvas = top, toCanvas
    stage = ns.Models.Stage(top, top:GetFrameLevel() + 1)
    glow = ns.Soft(top:CreateTexture(nil, "BACKGROUND"))
    glow:SetTexture(GLOW, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
    glow:SetBlendMode("ADD")
    glow:SetVertexColor(1, 0.78, 0.3)
    glow:SetAlpha(FAINT)
    glow:SetSize(LIGHT, LIGHT * COS)
    glow:Hide()
    -- (other gear, or another shape)
    local changed = CreateFrame("Frame", nil, top)
    changed:RegisterUnitEvent("UNIT_MODEL_CHANGED", "player")
    changed:SetScript("OnEvent", function() stage:Redress("player") end)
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
        local does = UnitIsDead("player") and not UnitIsGhost("player") and DEAD or speed > 0 and (swims and SWIM or self.goes) or swims and FLOAT or STAND
        -- (the game's nought is north, ours east)
        local stands = stage:Stand("player", cx - parent:GetWidth() / 2, cy + parent:GetHeight() / 2, YARD, facing + math.pi / 2, does,
            speed > 0 and does ~= DEAD and self.calm * math.max(0.5, speed / PACE) or 1)
        drawn, coming = stands == true, stands == nil
        if drawn then glow:SetPoint("CENTER", parent, "TOPLEFT", cx, cy) end
    end
    if self.drawn ~= drawn then
        self.drawn = drawn
        glow:SetShown(drawn)
    end
    if not drawn and not coming and x then
        x, y = nil, nil
        stage:Hide("player")
    end
    return drawn
end

--@debug@
-- /sm pace 0.3        how fast their legs go, as a part of the running animation's own pace
-- /sm pace walk 0.6   the same with the walking one; /sm pace run 0.45 is back
function Hero:Command(rest)
    local how, pace = rest:match("^(%a*)%s*([%d.]*)$")
    if how == "walk" or how == "run" then self.goes = how == "walk" and WALK or RUN end
    self.calm = tonumber(pace) or self.calm
    ns.Print(("they %s at %.2f"):format(self.goes == WALK and "walk" or "run", self.calm))
end
--@end-debug@
