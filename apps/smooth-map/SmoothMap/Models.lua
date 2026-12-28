local _, ns = ...

-- Developer only, a trial: Onyxia, Nefarian and Un'Goro's devilsaws as the game's own models in place of our pictures of them
-- (Flyers.lua), which have only some five wingbeats' pictures a second and are blurred from close by. One scene lies over the
-- map, its camera leaning as the picture does and so far off that nothing in it looks nearer than the rest; each creature is an
-- actor in it, put where its picture would be. The game casts no shadow in a scene, so our picture's stays under it (a second
-- model in black fog was tried, and came out in full colour).
--
-- /sm models          theirs or ours, in turn; /sm models both shows the two at once, to compare size and place
-- /sm models 1.2      so many times as large; /sm models anim 135 tries another animation
-- /sm models go       looks at the next of them from close by
-- /sm models dark 1.5 their shadows so many times as dark; 0 for none
-- /sm models black    ways to turn one all black, for a shadow of its own, side by side: to see which of them the game does
-- What the game says of each goes to SmoothMapDB.models; in each one's "seen", when it came and went, and why.

local Models = {}
ns.Models = Models

local LEAN = math.rad(35)
local FAR, SEES = 3000, 0.1                     -- how far off the camera is, and how wide it sees (radians)
local FLY, WALK = 135, 4                        -- the game's animations
local YARD = 1600 / 3 / 512                     -- yards a picture unit
-- the creature's look in the game, its animation, how much our picture's yards are the model's own (the site's flyers.py, GROWN),
-- and which place of the model's is our picture's middle (its mid)
local SAUR = { -2.419, -0.017, -0.058 }
local LOOKS = {
    nefarian = { 11380, FLY, 2, { -6.431, -0.124, 14.768 } }, onyxia = { 8570, 234, 1.8, { -5.793, -0.175, 1.113 } },
    devilsaw = { 5238, WALK, 2.5, SAUR }, devilsaw_iron = { 5239, WALK, 2.5, SAUR }, devilsaw_mosh = { 5305, WALK, 2.5, SAUR },
}
Models.dark = 1

local scene, unit, right, up                    -- the frame, canvas units one of the model's covers, and the camera's own axes
local actors, factor, spin = {}, 1, 0
Models.mode = "on"

local function Note(coat, key, value)
    ns.db.models = ns.db.models or {}
    ns.db.models[coat] = ns.db.models[coat] or {}
    ns.db.models[coat][key] = value
end

-- Each time one comes, goes or changes how much of it shows: what was asked, and what the game then says of it.
local function Saw(one, coat, what)
    if one.told == what then return end
    one.told = what
    ns.db.models = ns.db.models or {}
    local of = ns.db.models[coat] or {}
    ns.db.models[coat], of.seen = of, of.seen or {}
    local actor = actors[one]
    if #of.seen < 60 then
        of.seen[#of.seen + 1] = ("%.1f %s%s"):format(GetTime() % 1000, what, actor and (", the game: visible %s, alpha %.2f, animation %s"):format(
            tostring(actor:IsVisible()), actor:GetAlpha(), tostring(actor:GetAnimation())) or "")
    end
end

local function Scene()
    if scene then return scene end
    ns.db.models = {}           -- (what was kept of an earlier try)
    local canvas = SmoothMapCanvas
    scene = CreateFrame("ModelScene", nil, canvas)
    scene:SetAllPoints()
    scene:SetFrameLevel(canvas:GetFrameLevel() + 19)
    scene:EnableMouse(false)
    scene:SetCameraNearClip(10)
    scene:SetCameraFarClip(FAR * 2)
    scene:SetCameraFieldOfView(SEES)
    -- north is away from the camera, and it looks down as the picture does
    scene:SetCameraOrientationByYawPitchRoll(math.pi / 2, math.pi / 2 - LEAN, 0)
    local fx, fy, fz = scene:GetCameraForward()
    scene:SetCameraPosition(-fx * FAR, -fy * FAR, -fz * FAR)
    up = { scene:GetCameraUp() }
    -- (worked out, not asked for: the game's GetCameraRight points to the left, and all went the wrong way along the map)
    right = { fy * up[3] - fz * up[2], fz * up[1] - fx * up[3], fx * up[2] - fy * up[1] }
    Note("scene", "axes", ("forward %.2f %.2f %.2f, right %.2f %.2f %.2f, up %.2f %.2f %.2f"):format(fx, fy, fz, right[1], right[2], right[3], up[1], up[2], up[3]))
    -- (black until its fog is cleared; the light is the land's, from the north-west)
    scene:ClearFog()
    scene:SetLightVisible(true)
    scene:SetLightType(Enum.ModelLightType and Enum.ModelLightType.Directional or 0)
    scene:SetLightDirection(0.375, -0.375, -0.848)
    return scene
end

-- How many of the canvas's units one of the model's is: the game projects two places for us. It tells them in units of the
-- whole screen, not the canvas's own: the middle, where the first lies, says how many of the one the other is.
local function Measure()
    local w, h = scene:GetSize()
    if unit and scene.w == w and scene.h == h then return unit end
    local x1, y1 = scene:Project3DPointTo2D(0, 0, 0)
    local x2, y2 = scene:Project3DPointTo2D(up[1] * 10, up[2] * 10, up[3] * 10)
    local x3 = scene:Project3DPointTo2D(right[1] * 10, right[2] * 10, right[3] * 10)
    if not (x1 and x2 and x3 and x1 > 0) then return end
    scene.w, scene.h, unit = w, h, math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / 10 * (w / 2) / x1
    Note("scene", "unit", ("%.3f, canvas %.0f by %.0f, middle at %.0f %.0f, ten to the right at %.0f"):format(unit, w, h, x1, y1, x3))
    return unit > 0 and unit or nil
end

local function Actor(one, coat)
    local actor = actors[one]
    if actor then return actor end
    local look = LOOKS[coat]
    actor = Scene():CreateActor()
    actors[one] = actor
    local ok = actor:SetModelByCreatureDisplayID(look[1])
    actor:SetUseCenterForOrigin(false, false, false)
    actor:SetAnimation(look[2])
    actor.coat = coat
    Note(coat, "taken", tostring(ok))
    return actor
end

-- How fast one goes through its steps: one on foot by the ground it covers, or its feet would slide.
local function Pace(one, coat, wide)
    local sheet, p = ns.Flyers.data.sheets[coat], one.p
    if not (sheet.stride and p and p.long) then return 1 end
    return p.long / p.seconds * sheet.wide / (sheet.stride * wide * YARD) * sheet.seconds[1]
end

-- Puts one of Flyers' where its picture would be. x, y: on the picture; wide: picture units from wing to wing. True if the picture
-- isn't to show. step: how far it is through its steps or a beat of its wings, 0 to 1, as its shadow is.
local function Place(self, one, coat, x, y, wide, yaw, climb, there, r, g, b, step)
    -- (behind the mountain our picture has a mask, which a model can't have)
    if one.behind or there < 0.01 then
        Saw(one, coat, one.behind and "hidden: behind the mountain" or "hidden: none of it is to show")
        return self:Hide(one)
    end
    local actor = Actor(one, coat)
    local k = Measure()
    if not k then return end
    local loaded = actor:IsLoaded()
    if loaded and not actor.told then
        actor.told = true
        Note(coat, "box", table.concat({ tostringall(actor:GetMaxBoundingBox()) }, " "))
    end
    if loaded and not actor.paced then
        actor.paced = Pace(one, coat, wide)
        actor:SetAnimation(LOOKS[coat][2], 0, actor.paced, step * ns.Flyers.data.sheets[coat].seconds[1])
        Note(coat, "pace", actor.paced)
    end
    local cx, cy, zoom = ns.Map:Look()
    local dx, dy = (x - cx) * zoom / k, (cy - y) * zoom / k
    local natural = ns.Flyers.data.sheets[coat].wide / LOOKS[coat][3]
    local scale = wide * zoom / k / natural * factor
    actor:SetScale(scale)
    -- (a place is told in the actor's own size, and is where the model's own middle goes: ours is off that, the way it faces)
    local mid, c, s = LOOKS[coat][4], math.cos(yaw + spin), math.sin(yaw + spin)
    actor:SetPosition((right[1] * dx + up[1] * dy) / scale - mid[1] * c + mid[2] * s,
        (right[2] * dx + up[2] * dy) / scale - mid[1] * s - mid[2] * c, (right[3] * dx + up[3] * dy) / scale - mid[3])
    actor:SetYaw(yaw + spin)
    actor:SetPitch(-math.atan(climb) * 0.6)
    actor:SetAlpha(there)
    actor:Show()
    Saw(one, coat, loaded and ("shown, %.1f of it"):format(there) or "not loaded yet")
    if scene.r ~= r or scene.g ~= g or scene.b ~= b then
        scene.r, scene.g, scene.b = r, g, b
        scene:SetLightAmbientColor(0.66 * r, 0.69 * g, 0.76 * b)
        scene:SetLightDiffuseColor(0.8 * r, 0.73 * g, 0.6 * b)
    end
    return self.mode == "on"
end

function Models:Hide(one)
    local actor = actors[one]
    if not actor or not actor:IsShown() then return end
    actor:Hide()
    actor.paced = nil           -- (in step with its shadow again as it comes back)
    if not one.behind then Saw(one, actor.coat, "hidden: out of the view") end
end

function Models:Place(one, coat, ...)
    if self.mode == "off" or not LOOKS[coat] then return end
    local ok, instead = pcall(Place, self, one, coat, ...)
    if ok then return instead end
    -- (the game refuses something: our pictures again, and what it said is kept)
    self.mode = "off"
    Note("scene", "error", tostring(instead))
    ns.Print("The models can't be shown, so ours are back: " .. tostring(instead))
    for _, actor in pairs(actors) do pcall(actor.Hide, actor) end
end

-- Each way, on a frame of its own: whole above, and below as faint as a shadow is.
local WAYS = {
    { "nothing set", function() end },
    { "nothing, lamp", function(f) f:SetLightVisible(true) f:SetLightType(1) end },
    { "fog 1 to 2", function(f) f:SetFogColor(0, 0, 0) f:SetFogNear(1) f:SetFogFar(2) end },
    { "fog 10 to 1500", function(f) f:SetFogColor(0, 0, 0) f:SetFogNear(10) f:SetFogFar(FAR / 2) end },
    { "no lamp", function(f) f:ClearFog() f:SetLightAmbientColor(0, 0, 0) f:SetLightDiffuseColor(0, 0, 0) f:SetLightVisible(false) end },
    { "black lamp", function(f)
        f:ClearFog()
        f:SetLightVisible(true)
        f:SetLightType(0)
        f:SetLightAmbientColor(0, 0, 0)
        f:SetLightDiffuseColor(0, 0, 0)
    end },
    { "as it is", function(f)
        f:ClearFog()
        f:SetLightVisible(true)
        f:SetLightType(0)
        f:SetLightDirection(0.375, -0.375, -0.848)
        f:SetLightAmbientColor(0.66, 0.69, 0.76)
        f:SetLightDiffuseColor(0.8, 0.73, 0.6)
    end },
}
local panel
function Models:Black()
    if panel then return panel:SetShown(not panel:IsShown()) end
    local WIDE, HIGH = 170, 150
    panel = CreateFrame("Frame", nil, UIParent)
    panel:SetSize(WIDE * #WAYS, HIGH * 2 + 24)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("FULLSCREEN_DIALOG")
    local land = panel:CreateTexture(nil, "BACKGROUND")
    land:SetAllPoints()
    land:SetColorTexture(0.62, 0.68, 0.42)
    for n, way in ipairs(WAYS) do
        local name = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        name:SetPoint("TOP", panel, "TOPLEFT", (n - 0.5) * WIDE, -5)
        name:SetText(n .. "  " .. way[1])
        for row = 1, 2 do
            local frame = CreateFrame("ModelScene", nil, panel)
            frame:SetSize(WIDE, HIGH)
            frame:SetPoint("TOPLEFT", (n - 1) * WIDE, -24 - (row - 1) * HIGH)
            frame:SetCameraNearClip(10)
            frame:SetCameraFarClip(FAR * 2)
            frame:SetCameraFieldOfView(SEES)
            frame:SetCameraOrientationByYawPitchRoll(math.pi / 2, math.pi / 2 - LEAN, 0)
            local fx, fy, fz = frame:GetCameraForward()
            frame:SetCameraPosition(-fx * FAR, -fy * FAR, -fz * FAR)
            local ok, why = pcall(way[2], frame)
            if not ok then Note("black", way[1], tostring(why)) end
            local actor = frame:CreateActor()
            actor:SetModelByCreatureDisplayID(LOOKS.devilsaw_mosh[1])
            actor:SetUseCenterForOrigin(true, true, true)
            actor:SetAnimation(WALK)
            actor:SetScale(10)
            actor:SetYaw(0.4)
            actor:SetAlpha(row == 1 and 1 or 0.4)
            actor:Show()
        end
    end
end

local seen = 0
function Models:Command(rest)
    local word, value = rest:match("^(%S*)%s*(.*)$")
    if tonumber(word) then
        factor = tonumber(word)
    elseif word == "anim" and tonumber(value) then
        for _, actor in pairs(actors) do actor:SetAnimation(tonumber(value)) end
    elseif word == "black" then
        return self:Black()
    elseif word == "dark" and tonumber(value) then
        self.dark = tonumber(value)
    elseif word == "turn" and tonumber(value) then
        spin = math.rad(tonumber(value))
    elseif word == "go" then
        local rounds = ns.Flyers.data and ns.Flyers.data.rounds or {}
        seen = seen % #rounds + 1
        local one = ns.Flyers:Of(rounds[seen])
        local x, y = ns.Flyers:At(one)
        if x then ns.Map:Look(x, y, 2) end
        ns.Print("models: looking at " .. tostring(rounds[seen] and rounds[seen].coat))
    else
        self.mode = word == "both" and "both" or self.mode == "on" and "off" or "on"
        for _, actor in pairs(actors) do actor:Hide() end
    end
    ns.Print(("models: %s, %.2f times"):format(self.mode, factor))
end
