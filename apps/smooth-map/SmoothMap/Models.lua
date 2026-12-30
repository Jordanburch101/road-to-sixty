local _, ns = ...

-- What flies the flight paths, and the dragons, as the game's own models,
-- moving in every frame as they do in the game; Flyers.lua and Riders.lua
-- say where each is. A stage is a scene laid over the map whose
-- camera leans as the picture does, so far off that nothing in it looks
-- nearer than the rest; each creature is an actor on it. The game casts no
-- shadow in a scene, and they have none (Jordan's choice: our pictures' own,
-- moving a few times a second under a model that moves smoothly, looked
-- worse than nothing).
--
-- Where the game won't show them (an error, or a model that doesn't come),
-- Place says so, and the caller draws the assets' pictures as before.
--
-- Seat puts the character, or a companion, on the one they ride, as the
-- game's own mount window does. Where that can't be, the creature flies
-- without a rider.

local Models = {}
ns.Models = Models

local LEAN = math.rad(35)
local FAR, SEES = 3000, 0.1                     -- how far off the camera is, and how wide it sees (radians)
local FLY, SOAR, MOUNTED = 135, 234, 91         -- the game's animations
local PATIENCE = 4                              -- seconds one may take to load before the pictures stand in
local GONE = 1                                  -- seconds the character may be gone, as they change clothes, before the arrow is back
local COMES = 0.3                               -- seconds one takes to come in, once it is there
local EMPTY = 1.5                               -- and how long it may be there with nothing to be seen of it
local MOUNT = "mount"                           -- the key of the one the character rides on the ground
local ASKS, TRIES = 2, 20                       -- seconds between two looks for a rider the client doesn't know yet, and how often one is tried in the saddle
-- The creature's look in the game, its animation, how wide its model is from wing to wing, and
-- which place of the model's is its middle.
local LOOKS = {
    gryphon = { 1149, FLY, 10.02, { -0.093, -0.07, 0.595 } }, wyvern = { 295, FLY, 12.16, { -0.39, -0.026, 0.468 } },
    hippogryph = { 479, FLY, 8.85, { -0.029, 0.003, 2.531 } }, bat = { 1566, FLY, 10.46, { 1.03, -0.026, 0.611 } },
    onyxia = { 8570, SOAR, 67.37, { -5.793, -0.175, 1.113 } }, nefarian = { 11380, FLY, 63.35, { -6.431, -0.124, 14.768 } },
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

-- An actor for key, new or one that was let go.
--
-- Two that are attached are never touched again but to be placed, and let go together, both cleared, as the game's own mount window does:
-- to give a mount another look with its rider on it, and then ask the rider off, crashes the whole client (seen 2026-12-28).
-- Nothing catches that, so DetachFromMount is never called.
function Stage:Take(key)
    local actor = table.remove(self.free) or self.scene:CreateActor()
    actor:SetUseCenterForOrigin(false, false, false)
    actor:SetAlpha(0)
    if key then self.actors[key] = actor end
    return actor
end
local STATE = { "coat", "asked", "came", "on", "scale", "alpha", "rider", "seated", "who", "again", "tries", "needs", "dressed", "does", "pace", "armed", "seen", "gone", "blank", "boxed", "looked" }
function Stage:Release(key)
    local actor = self.actors[key]
    if not actor then return end
    self.actors[key] = nil
    for _, one in ipairs({ actor.rider or actor, actor.rider and actor or nil }) do
        one:Hide()
        one:ClearModel()
        self.free[#self.free + 1] = one
    end
    local rider = actor.rider
    for _, name in ipairs(STATE) do
        actor[name] = nil
        if rider then rider[name] = nil end
    end
end

-- A stage over parent, all of it. It is made as the first creature comes.
function Models.Stage(parent, level)
    local stage = setmetatable({ parent = parent, level = level, actors = {}, free = {} }, Stage)
    stages[#stages + 1] = stage
    return stage
end

-- How many of the parent's units one of the models' is: the game projects two places for us. It tells them in units of the whole
-- screen, not the frame's own: the middle, where the first lies, says how many of the one the other is. Asked anew each frame: what
-- was kept from a moment when the window wasn't laid out yet would put them all out of sight for good.
function Stage:Measure()
    local scene, up, now = self.scene, self.up, GetTime()
    if self.unit and self.measured == now then return self.unit end
    local w = scene:GetSize()
    local x1, y1 = scene:Project3DPointTo2D(0, 0, 0)
    local x2, y2 = scene:Project3DPointTo2D(up[1] * 10, up[2] * 10, up[3] * 10)
    -- (the game may give no place for a frame: the last measure stands)
    if not (x1 and x2 and x1 > 0 and w > 0) then return self.unit end
    local unit = sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / 10 * (w / 2) / x1
    if unit <= 0 then return self.unit end
    self.measured, self.unit = now, unit
    return unit
end

-- Puts one so far off the parent's middle, one of the model's yards as large as scale. (A place is told in the actor's own size, and is
-- where the model's own middle goes: ours, mid, is off that, the way it faces.)
local ORIGIN = { 0, 0, 0 }
local function Put(self, actor, dx, dy, scale, mid, yaw)
    if actor.scale ~= scale then
        actor.scale = scale
        actor:SetScale(scale)
    end
    local right, up, unit, c, s = self.right, self.up, self.unit, cos(yaw), sin(yaw)
    dx, dy = dx / unit, dy / unit
    actor:SetPosition((right[1] * dx + up[1] * dy) / scale - mid[1] * c + mid[2] * s,
        (right[2] * dx + up[2] * dy) / scale - mid[1] * s - mid[2] * c, (right[3] * dx + up[3] * dy) / scale - mid[3])
    actor:SetYaw(yaw)
end

-- Whether there is anything to be seen of one that is loaded: the game may say so of a model and show nothing, and has no box for it
-- then (its own ModelSceneActorMixin says so). boxes: it has given one for any of them.
local boxes = false
local function Boxed(actor)
    local ok, there = pcall(function()
        local a, b, _, d = actor:GetActiveBoundingBox()
        if type(a) == "table" then a, d = a.x, b.x end          -- (its documentation has two places, its own code takes six numbers)
        return a ~= nil and d ~= nil and a ~= d
    end)
    if not ok then return true end
    boxes = boxes or there
    return there
end

local function Lit(self, r, g, b)
    if self.r == r and self.g == g and self.b == b then return end
    self.r, self.g, self.b = r, g, b
    self.scene:SetLightAmbientColor(0.66 * r, 0.69 * g, 0.76 * b)
    self.scene:SetLightDiffuseColor(0.8 * r, 0.73 * g, 0.6 * b)
end

local function Place(self, key, coat, dx, dy, wide, yaw, climb, there, r, g, b, from)
    local look, now = LOOKS[coat], GetTime()
    if not self.scene then self.scene, self.right, self.up = Scene(self.parent, self.level) end
    local actor = self.actors[key]
    if actor and actor.rider and actor.coat ~= coat then
        self:Release(key)
        actor = nil
    end
    actor = actor or self:Take(key)
    -- (one that lands flies on as the creature of its next flight)
    if actor.coat ~= coat then
        actor.coat, actor.asked, actor.came, actor.blank, actor.boxed, actor.looked = coat, now, nil, nil, nil, nil
        actor:SetModelByCreatureDisplayID(look[1])
    end
    if not actor.on then
        actor.on, actor.asked = true, now
        actor:Show()
    end
    if actor.blank then return false end
    local unit = self:Measure()
    if not unit or not actor:IsLoaded() then
        actor:SetAlpha(0)
        actor.came, actor.boxed = nil, nil
        return now - actor.asked < PATIENCE
    end
    if not actor.came then
        actor.came = now
        actor:SetAnimation(look[2], nil, 1, from or 0)
    end
    Put(self, actor, dx, dy, wide / unit / look[3], look[4], yaw)
    actor:SetPitch(-atan(climb) * 0.6)
    actor.alpha = there * min(1, (now - actor.came) / COMES)
    actor:SetAlpha(actor.alpha)
    if actor.alpha > 0 and not actor.boxed then
        actor.boxed = Boxed(actor)
        actor.looked = (actor.looked or 0) + 1
        -- (there for a while now, and still nothing to be seen of it, unlike of others: its picture)
        if not actor.boxed and boxes and now - actor.came > EMPTY and actor.looked > 20 then
            actor.blank = true
            actor:SetAlpha(0)
            return false
        end
    end
    Lit(self, r, g, b)
    return true
end

-- Puts one there: key names it, dx and dy are off the parent's middle, to the right and up, wide is from wing to wing, all in the
-- parent's units; yaw from east round to the north, climb how steeply; r, g, b the light there is. from: which second of
-- its animation it begins with, as it first comes. False when the pictures are to be drawn instead.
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
    -- (by the next flight they may wear something else)
    if actor.rider then return self:Release(key) end
    actor.on = false
    actor:Hide()
end

local function Seat(self, key, actor, unit)
    local rider, now, who = actor.rider, GetTime(), UnitGUID(unit)
    if not rider then
        rider = self:Take()
        actor.rider = rider
    end
    if rider.who ~= who then
        -- (somebody else: both anew, from the next frame on)
        if rider.seated then return self:Release(key) end
        if now < (rider.again or 0) then return end
        rider.again = now + ASKS
        rider:Show()
        -- (the client knows the looks only of those near by; their weapons are left out, as in the mount window)
        if not UnitIsVisible(unit) or not rider:SetModelByUnit(unit, true, true, true) then return end
        rider.who, rider.tries = who, 0
    end
    if not rider.seated then
        if rider.tries >= TRIES or not rider:IsLoaded() then return end
        rider.tries = rider.tries + 1
        -- (a mount is as large as its rider needs it: the other way round here, as the creature's size is ours)
        local size = actor:CalculateMountScale(rider)
        actor.needs = size and size > 0 and size or 1
        rider:SetScale(1 / actor.needs)
        rider.seated = actor:AttachToMount(rider, MOUNTED)
        if not rider.seated then return end
    end
    rider:SetAlpha(actor.alpha)
end

-- Whether there is a creature to be seen for that name.
function Stage:There(key)
    local actor = self.actors[key]
    return actor ~= nil and actor.on == true and actor.came ~= nil and actor.boxed == true
end

-- Puts a unit on the creature it rides, once that is there: after each Place.
function Stage:Seat(key, unit)
    local actor = self.actors[key]
    if self.seatless or not actor or not actor.on or not actor.came then return end
    local ok, why = pcall(Seat, self, key, actor, unit)
    if ok then return end
    self.seatless = true
    if actor.rider then pcall(actor.rider.Hide, actor.rider) end
    --@debug@
    ns.Print("No riders on the models: " .. tostring(why))
    --@end-debug@
end

-- A unit on its own feet, which are at that place; yard: how many of the parent's units one of its yards is; does: its animation, and at
-- what pace; armed: their weapon is in their hand, not put away;
-- mount: they sit on that creature (its look), which is what moves then, and whose place it is. True once it is there, nil while it is on its way, false when it can't be shown.
local function Stand(self, unit, dx, dy, yard, yaw, does, pace, armed, mount)
    local now, key = GetTime(), mount and MOUNT or unit
    if not self.scene then self.scene, self.right, self.up = Scene(self.parent, self.level) end
    local actor = self.actors[key]
    if actor and actor.coat ~= mount then
        self:Release(key)
        actor = nil
    end
    actor = actor or self:Take(key)
    actor.coat = mount
    if not actor.dressed and now >= (actor.again or 0) then
        actor.again = now + ASKS
        if mount then
            actor.dressed = actor:SetModelByCreatureDisplayID(mount)
        else
            actor.dressed = actor:SetModelByUnit(unit, true, true, false)
        end
        actor.came, actor.does, actor.armed, actor.asked = nil, nil, false, now
    end
    if not actor.came and not actor.dressed then return false end
    if not actor.on then
        actor.on, actor.asked, actor.gone = true, now, nil
        actor:Show()
    end
    local size = self:Measure()
    local there = size and actor:IsLoaded()
    if there then
        actor.came = actor.came or now
        armed = armed or false
        if actor.armed ~= armed and not mount then
            actor.armed = armed
            actor:SetSheathed(not armed)
        end
        if actor.does ~= does or math.abs(actor.pace - pace) > 0.04 then
            actor.does, actor.pace = does, pace
            actor:SetAnimation(does, nil, pace)
        end
        -- (a mount is as large as its rider needs it, once they sit on it)
        Put(self, actor, dx, dy, yard / size * (mount and actor.needs or 1), ORIGIN, yaw)
        actor.alpha = 1
        actor:SetAlpha(1)
        Lit(self, 1, 1, 1)
        -- (only now: there may be no box of one that is still seen through. It is drawn whatever that says, and the arrow with it
        -- where there is none: better both than neither, as two players had it)
        there = Boxed(actor)
        -- (of a mount: where no model has ever had a box, it is taken to be there, with the arrow over it; where others have, it
        -- isn't, and they are shown on foot)
        self.unsure = mount ~= nil and not there and not boxes
        if mount and not there then
            if boxes then
                actor.alpha = 0
                actor:SetAlpha(0)
            else
                there = true
            end
        end
    end
    if there then
        actor.seen, actor.gone = now, nil
        return true
    end
    -- In other clothes it is gone for a moment: that isn't worth the arrow. Counted from when it went, not from when it was asked
    -- for: they may change again and again.
    actor.gone = actor.gone or now
    if actor.seen and now - actor.gone < GONE then return true end
    return nil
end
function Stage:Stand(...)
    if self.footless or Models.off then return false end
    local ok, stands = pcall(Stand, self, ...)
    if ok then
        local unit, mount = ..., select(9, ...)
        if stands and mount then self:Seat(MOUNT, unit) end
        return stands
    end
    self.footless, self.why = true, tostring(stands)
    --@debug@
    ns.Print("The character's model can't be shown: " .. tostring(stands))
    --@end-debug@
    return false
end
-- What it wears is another: looked at anew, but not more than now and then.
function Stage:Redress(unit)
    if self.actors[unit] then self.actors[unit].dressed = nil end
end

-- What is to be known of the character's model where it doesn't show, for a player to pass on (/sm report).
function Stage:Report()
    if Models.off then return "models off" end
    if self.footless then return "refused: " .. self.why end
    local all = {}
    for key, actor in pairs(self.actors) do
        local ok, said = pcall(function()
            local box = { actor:GetActiveBoundingBox() }
            for i = 1, #box do box[i] = type(box[i]) == "number" and ("%.1f"):format(box[i]) or type(box[i]) end
            return ("%s, %s, box %s, scale %.3f, alpha %s, %s"):format(actor.dressed and "asked for" or "not to be had", actor:IsLoaded() and "loaded" or "not loaded",
                #box > 0 and table.concat(box, " ") or "none", actor:GetScale() or 0, tostring(actor:GetAlpha()), actor:IsShown() and "shown" or "not shown")
        end)
        all[#all + 1] = ("%s: %s, seen %s"):format(key == MOUNT and "mount" or "character", tostring(said), actor.seen and ("%.1f s ago"):format(GetTime() - actor.seen) or "never")
    end
    local w, h = 0, 0
    if self.scene then w, h = self.scene:GetSize() end
    return ("%s; boxes %s; unit %.4f, window %d by %d, %s"):format(#all > 0 and table.concat(all, "; ") or "no model", boxes and "given" or "never given", self.unit or 0, w, h,
        self.scene and self.scene:IsVisible() and "up" or "hidden")
end

--@debug@
-- Who sits on one tilted as it is for that climb: to be tried in the game.
function Stage:Tip(key, climb)
    local rider = self.actors[key] and self.actors[key].rider
    if rider and rider.seated then rider:SetPitch(-atan(climb) * 0.6) end
end
-- /sm models 1, 2, 3   how flights are, by the rows of `ride`: 3 is what a release has
Models.way = 3
-- /sm models       the models or our pictures, in turn, to compare them
-- /sm models go    looks at the next of those that go round one place, from close by
-- /sm models ride  the character on each of the four, turning and tipping up and down, over the map, in three rows: only the creature
--                  tilts; both do; neither does. Again to put them away
local seen = 0
local show
local ROWS = { "1: only the creature tilts, as it was", "2: both tilt", "3: both stay level" }
local function Ride()
    if show then return show:SetShown(not show:IsShown()) end
    local canvas, kinds = SmoothMapCanvas, { "gryphon", "wyvern", "hippogryph", "bat" }
    show = CreateFrame("Frame", nil, canvas)
    show:SetAllPoints()
    show:SetFrameLevel(8100)
    local stage, told = Models.Stage(show, 8101), GetTime() + 4
    for row, text in ipairs(ROWS) do
        local s = show:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        s:SetPoint("LEFT", show, "TOPLEFT", 16, -canvas:GetHeight() * (row - 0.88) / 3)
        s:SetText(text)
    end
    show:SetScript("OnUpdate", function()
        local w = canvas:GetWidth()
        local h, climb = canvas:GetHeight(), 1.6 * sin(GetTime() * 1.2)
        for row = 1, 3 do
            for i, kind in ipairs(kinds) do
                local key = kind .. row
                stage:Place(key, kind, (i - 2.5) * w / 4, h * (2 - row) / 3, math.min(w * 0.2, h * 0.3), GetTime() * 0.4 + i, row < 3 and climb or 0, 1, 1, 1, 1, i * 0.3)
                stage:Seat(key, "player")
                if row == 2 then stage:Tip(key, climb) end
            end
        end
        if told and GetTime() > told then
            told = nil
            for _, kind in ipairs(kinds) do
                local actor = stage.actors[kind .. 1]
                local rider = actor and actor.rider
                ns.Print(("%s: %s"):format(kind, rider and (rider.seated and "in the saddle" or rider.who and "there, but not in the saddle" or "no look to be had") or "no rider"))
            end
        end
    end)
end
function Models:Command(rest)
    if rest == "go" then
        local rounds = ns.Flyers.data and ns.Flyers.data.rounds or {}
        seen = seen % #rounds + 1
        local x, y = ns.Flyers:At(rounds[seen])
        if x then ns.Map:Look(x, y, 2) end
        return
    end
    if rest == "ride" then return SmoothMapCanvas and Ride() end
    if ROWS[tonumber(rest)] then
        self.way = tonumber(rest)
        return ns.Print("On flights, " .. ROWS[self.way])
    end
    self.off = not self.off
    for _, stage in ipairs(stages) do
        for key in pairs(stage.actors) do stage:Hide(key) end
        if stage.scene then stage.scene:SetShown(not self.off) end
    end
    ns.Print(self.off and "our pictures" or "the game's models")
end
--@end-debug@
