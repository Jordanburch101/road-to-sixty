local _, ns = ...

-- Developer only, a trial: Onyxia, Nefarian and Un'Goro's devilsaws as the game's own models in place of our pictures of them
-- (Flyers.lua), which have only some five wingbeats' pictures a second and are blurred from close by. One scene lies over the
-- map, its camera leaning as the picture does and so far off that nothing in it looks nearer than the rest; each creature is an
-- actor in it, put where its picture would be. The game casts no shadow there: each has a second actor, in a scene under the
-- first that is all black fog, away from the sun by its height.
--
-- /sm models          theirs or ours, in turn; /sm models both shows the two at once, to compare size and place
-- /sm models 1.2      so many times as large; /sm models anim 135 tries another animation
-- /sm models go       looks at the next of them from close by
-- /sm models dark 0.5 how dark their shadows are; 0 for none
-- What the game says of each goes to SmoothMapDB.models; in each one's "seen", when it came and went, and why.

local Models = {}
ns.Models = Models

local LEAN = math.rad(35)
local FAR, SEES = 3000, 0.1                     -- how far off the camera is, and how wide it sees (radians)
local FLY, WALK = 135, 4                        -- the game's animations
local YARD = 1600 / 3 / 512                     -- yards a picture unit
-- the creature's look in the game, its animation, and how much our picture's yards are the model's own (the site's flyers.py, GROWN)
local LOOKS = {
    nefarian = { 11380, FLY, 2 }, onyxia = { 8570, 234, 1.8 },
    devilsaw = { 5238, WALK, 2.5 }, devilsaw_iron = { 5239, WALK, 2.5 }, devilsaw_mosh = { 5305, WALK, 2.5 },
}

local scene, under, unit, right, up             -- the frames, of them and their shadows, canvas units one of the model's covers, and the camera's own axes
local actors, shadows, factor, spin = {}, {}, 1, 0
local dark = 0.34                               -- how dark a shadow is on the ground, as our pictures' are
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
    local fx, fy, fz
    local function New(level)
        local frame = CreateFrame("ModelScene", nil, canvas)
        frame:SetAllPoints()
        frame:SetFrameLevel(canvas:GetFrameLevel() + level)
        frame:EnableMouse(false)
        frame:SetCameraNearClip(10)
        frame:SetCameraFarClip(FAR * 2)
        frame:SetCameraFieldOfView(SEES)
        -- north is away from the camera, and it looks down as the picture does
        frame:SetCameraOrientationByYawPitchRoll(math.pi / 2, math.pi / 2 - LEAN, 0)
        fx, fy, fz = frame:GetCameraForward()
        frame:SetCameraPosition(-fx * FAR, -fy * FAR, -fz * FAR)
        return frame
    end
    under = New(18)
    under:SetFogColor(0, 0, 0)
    under:SetFogNear(0)
    under:SetFogFar(1)
    scene = New(19)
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
    local function New(frame)
        local new = frame:CreateActor()
        local ok = new:SetModelByCreatureDisplayID(look[1])
        -- (what walks stands on its place, what flies is about it)
        new:SetUseCenterForOrigin(true, true, look[2] ~= WALK)
        new:SetAnimation(look[2])
        return new, ok
    end
    local ok
    actor, ok = New(Scene())
    actors[one], shadows[one] = actor, New(under)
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
-- isn't to show. sx, sy: where its shadow falls, and dim how much of that there is.
local function Place(self, one, coat, x, y, wide, yaw, climb, there, r, g, b, sx, sy, dim)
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
    local shadow = shadows[one]
    if loaded and not actor.paced and shadow:IsLoaded() then
        -- (both from their first moment on, so that a shadow beats its wings with its creature)
        actor.paced = Pace(one, coat, wide)
        actor:SetAnimation(LOOKS[coat][2], 0, actor.paced, 0)
        shadow:SetAnimation(LOOKS[coat][2], 0, actor.paced, 0)
        Note(coat, "pace", actor.paced)
    end
    local cx, cy, zoom = ns.Map:Look()
    local natural = ns.Flyers.data.sheets[coat].wide / LOOKS[coat][3]
    local scale = wide * zoom / k / natural * factor
    local function Put(which, px, py, alpha)
        local dx, dy = (px - cx) * zoom / k, (cy - py) * zoom / k
        which:SetScale(scale)
        -- (a place is told in the actor's own size)
        which:SetPosition((right[1] * dx + up[1] * dy) / scale, (right[2] * dx + up[2] * dy) / scale, (right[3] * dx + up[3] * dy) / scale)
        which:SetYaw(yaw + spin)
        which:SetPitch(-math.atan(climb) * 0.6)
        which:SetAlpha(alpha)
        which:Show()
    end
    Put(actor, x, y, there)
    -- (what walks has its body over the ground, though it is on it)
    local body = LOOKS[coat][2] == WALK and wide * 0.12 or 0
    if actor.paced and dark > 0 then
        Put(shadow, sx + 0.442 * body, sy + body * (math.sin(LEAN) + 0.442 * math.cos(LEAN)), there * dark * dim)
    else
        shadow:Hide()
    end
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
    shadows[one]:Hide()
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
    for _, list in ipairs({ actors, shadows }) do
        for _, actor in pairs(list) do pcall(actor.Hide, actor) end
    end
end

local seen = 0
function Models:Command(rest)
    local word, value = rest:match("^(%S*)%s*(.*)$")
    if tonumber(word) then
        factor = tonumber(word)
    elseif word == "anim" and tonumber(value) then
        for _, list in ipairs({ actors, shadows }) do
            for _, actor in pairs(list) do actor:SetAnimation(tonumber(value), 0, 1, 0) end
        end
    elseif word == "dark" and tonumber(value) then
        dark = tonumber(value)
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
        for _, list in ipairs({ actors, shadows }) do
            for _, actor in pairs(list) do actor:Hide() end
        end
    end
    ns.Print(("models: %s, %.2f times"):format(self.mode, factor))
end
