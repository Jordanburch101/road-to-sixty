local _, ns = ...

-- What flies the flight paths, the dragons and the devilsaws as the game's
-- own models, moving in every frame as they do in the game; Flyers.lua and
-- Riders.lua say where each is. A stage is a scene laid over the map whose
-- camera leans as the picture does, so far off that nothing in it looks
-- nearer than the rest; each creature is an actor on it. The game casts no
-- shadow in a scene, and they have none (Jordan's choice: our pictures' own,
-- moving a few times a second under a model that moves smoothly, looked
-- worse than nothing).
--
-- Where the game won't show them (an error, or a model that doesn't come),
-- Place says so, and the caller draws the assets' pictures as before.

local Models = {}
ns.Models = Models

local LEAN = math.rad(35)
local FAR, SEES = 3000, 0.1                     -- how far off the camera is, and how wide it sees (radians)
local FLY, SOAR, WALK = 135, 234, 4             -- the game's animations
local PATIENCE = 4                              -- seconds one may take to load before the pictures stand in
local COMES = 0.3                               -- seconds one takes to come in, once it is there
-- The creature's look in the game, its animation, how wide its model is from wing to wing (a devilsaw: with its tail's swing), and
-- which place of the model's is the middle of where it is put: its own middle, for a devilsaw between its feet.
local SAUR = { -2.419, -0.017, -0.058 }
local LOOKS = {
    gryphon = { 1149, FLY, 10.02, { -0.093, -0.07, 0.595 } }, wyvern = { 295, FLY, 12.16, { -0.39, -0.026, 0.468 } },
    hippogryph = { 479, FLY, 8.85, { -0.029, 0.003, 2.531 } }, bat = { 1566, FLY, 10.46, { 1.03, -0.026, 0.611 } },
    onyxia = { 8570, SOAR, 67.37, { -5.793, -0.175, 1.113 } }, nefarian = { 11380, FLY, 63.35, { -6.431, -0.124, 14.768 } },
    devilsaw = { 5238, WALK, 13.81, SAUR }, devilsaw_iron = { 5239, WALK, 13.81, SAUR }, devilsaw_mosh = { 5305, WALK, 13.81, SAUR },
}
Models.LOOKS = LOOKS            -- (for the test)

local atan, cos, sin, sqrt, min = math.atan, math.cos, math.sin, math.sqrt, math.min

local stages = {}
local Stage = {}
Stage.__index = Stage

local function Scene(parent, level)
    local scene = CreateFrame("ModelScene", nil, parent)
    scene:SetAllPoints()
    scene:SetFrameLevel(level)
    scene:EnableMouse(false)
    scene:SetCameraNearClip(10)
    scene:SetCameraFarClip(FAR * 2)
    scene:SetCameraFieldOfView(SEES)
    -- north is away from the camera, and it looks down as the picture does
    scene:SetCameraOrientationByYawPitchRoll(math.pi / 2, math.pi / 2 - LEAN, 0)
    local fx, fy, fz = scene:GetCameraForward()
    scene:SetCameraPosition(-fx * FAR, -fy * FAR, -fz * FAR)
    -- (black until its fog is cleared; the light is the land's, from the north-west)
    scene:ClearFog()
    scene:SetLightVisible(true)
    scene:SetLightType(Enum.ModelLightType and Enum.ModelLightType.Directional or 0)
    scene:SetLightDirection(0.375, -0.375, -0.848)
    local up = { scene:GetCameraUp() }
    -- (worked out, not asked for: the game's GetCameraRight points to the left)
    return scene, { fy * up[3] - fz * up[2], fz * up[1] - fx * up[3], fx * up[2] - fy * up[1] }, up
end

-- A stage over parent, all of it. It is made as the first creature comes.
function Models.Stage(parent, level)
    local stage = setmetatable({ parent = parent, level = level, actors = {} }, Stage)
    stages[#stages + 1] = stage
    return stage
end

-- How many of the parent's units one of the models' is: the game projects two places for us. It tells them in units of the whole
-- screen, not the frame's own: the middle, where the first lies, says how many of the one the other is.
function Stage:Measure()
    local scene, up = self.scene, self.up
    local w, h = scene:GetSize()
    if self.unit and self.w == w and self.h == h then return self.unit end
    local x1, y1 = scene:Project3DPointTo2D(0, 0, 0)
    local x2, y2 = scene:Project3DPointTo2D(up[1] * 10, up[2] * 10, up[3] * 10)
    if not (x1 and x2 and x1 > 0) then return end
    local unit = sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / 10 * (w / 2) / x1
    if unit <= 0 then return end
    self.w, self.h, self.unit = w, h, unit
    return unit
end

local function Place(self, key, coat, dx, dy, wide, yaw, climb, there, r, g, b, pace, from)
    local look, now = LOOKS[coat], GetTime()
    if not self.scene then self.scene, self.right, self.up = Scene(self.parent, self.level) end
    local actor = self.actors[key]
    if not actor then
        actor = self.scene:CreateActor()
        actor:SetUseCenterForOrigin(false, false, false)
        self.actors[key] = actor
    end
    -- (one that lands flies on as the creature of its next flight)
    if actor.coat ~= coat then
        actor.coat, actor.asked, actor.came = coat, now, nil
        actor:SetModelByCreatureDisplayID(look[1])
    end
    if not actor.on then
        actor.on, actor.asked = true, now
        actor:Show()
    end
    local unit = self:Measure()
    if not unit or not actor:IsLoaded() then
        actor:SetAlpha(0)
        return now - actor.asked < PATIENCE
    end
    if not actor.came then
        actor.came = now
        actor:SetAnimation(look[2], nil, pace or 1, from or 0)
    end
    local scale = wide / unit / look[3]
    if actor.scale ~= scale then
        actor.scale = scale
        actor:SetScale(scale)
    end
    -- (a place is told in the actor's own size, and is where the model's own middle goes: ours is off that, the way it faces)
    local right, up, mid, c, s = self.right, self.up, look[4], cos(yaw), sin(yaw)
    dx, dy = dx / unit, dy / unit
    actor:SetPosition((right[1] * dx + up[1] * dy) / scale - mid[1] * c + mid[2] * s,
        (right[2] * dx + up[2] * dy) / scale - mid[1] * s - mid[2] * c, (right[3] * dx + up[3] * dy) / scale - mid[3])
    actor:SetYaw(yaw)
    actor:SetPitch(-atan(climb) * 0.6)
    actor:SetAlpha(there * min(1, (now - actor.came) / COMES))
    if self.r ~= r or self.g ~= g or self.b ~= b then
        self.r, self.g, self.b = r, g, b
        self.scene:SetLightAmbientColor(0.66 * r, 0.69 * g, 0.76 * b)
        self.scene:SetLightDiffuseColor(0.8 * r, 0.73 * g, 0.6 * b)
    end
    return true
end

-- Puts one there: key names it, dx and dy are off the parent's middle, to the right and up, wide is from wing to wing, all in the
-- parent's units; yaw from east round to the north, climb how steeply; r, g, b the light there is. pace: how fast it goes through its
-- animation, and from which second of it, as it first comes. False when the pictures are to be drawn instead.
function Stage:Place(key, coat, ...)
    if Models.off or not LOOKS[coat] then return false end
    local ok, took = pcall(Place, self, key, coat, ...)
    if ok then return took end
    -- (the game refuses something: the pictures, from now on)
    Models.off = true
    --@debug@
    ns.Print("The models can't be shown, so the pictures are: " .. tostring(took))
    --@end-debug@
    for _, stage in ipairs(stages) do
        if stage.scene then pcall(stage.scene.Hide, stage.scene) end
    end
    return false
end

function Stage:Hide(key)
    local actor = self.actors[key]
    if not actor or not actor.on then return end
    actor.on = false
    actor:Hide()
end

--@debug@
-- /sm models       the models or our pictures, in turn, to compare them
-- /sm models go    looks at the next of those that go round one place, from close by
local seen = 0
function Models:Command(rest)
    if rest == "go" then
        local rounds = ns.Flyers.data and ns.Flyers.data.rounds or {}
        seen = seen % #rounds + 1
        local x, y = ns.Flyers:At(rounds[seen])
        if x then ns.Map:Look(x, y, 2) end
        return
    end
    self.off = not self.off
    for _, stage in ipairs(stages) do
        for key in pairs(stage.actors) do stage:Hide(key) end
        if stage.scene then stage.scene:SetShown(not self.off) end
    end
    ns.Print(self.off and "our pictures" or "the game's models")
end
--@end-debug@
