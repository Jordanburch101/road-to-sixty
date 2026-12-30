-- The game's models on the map (Models.lua), out of the game: with a camera worked out as the game's is, each creature's own middle
-- must come out at the place on the window it was put, as wide as it was asked to be, the way it faces; and where the game won't
-- show one, the pictures must be asked for.
--   luajit tests/models_test.lua
local now, loads, refuses, empty, wide, vectors, places = 100, true, false, true, 1600, false, true
local known, seats, near, made = true, true, true, 0
UnitGUID = function(unit) return unit .. "-guid" end
UnitIsVisible = function() return near end
GetTime = function() return now end
Enum = {}
local SCALE = 0.64              -- the interface's: the game tells projected places in the screen's units

local Scene = {}
Scene.__index = Scene
local function Nothing() end
for _, name in ipairs({ "SetAllPoints", "SetFrameLevel", "EnableMouse", "SetCameraNearClip", "SetCameraFarClip", "ClearFog", "SetLightVisible", "SetLightType", "SetLightDirection", "SetLightAmbientColor", "SetLightDiffuseColor", "Hide" }) do Scene[name] = Nothing end
function Scene:SetCameraFieldOfView(v) self.sees = v end
function Scene:SetCameraOrientationByYawPitchRoll(yaw, pitch)
    self.forward = { math.cos(pitch) * math.cos(yaw), math.cos(pitch) * math.sin(yaw), -math.sin(pitch) }
    self.up = { math.sin(pitch) * math.cos(yaw), math.sin(pitch) * math.sin(yaw), math.cos(pitch) }
end
function Scene:GetCameraForward() return unpack(self.forward) end
function Scene:GetCameraUp() return unpack(self.up) end
function Scene:SetCameraPosition(...) self.at = { ... } end
function Scene:IsVisible() return true end
function Scene:GetSize() return wide, 1000 end
function Scene:Project3DPointTo2D(...)
    if not places then return end
    local d, p = {}, { ... }
    for i = 1, 3 do d[i] = p[i] - self.at[i] end
    local f, u = self.forward, self.up
    local r = { f[2] * u[3] - f[3] * u[2], f[3] * u[1] - f[1] * u[3], f[1] * u[2] - f[2] * u[1] }
    local function Dot(a) return a[1] * d[1] + a[2] * d[2] + a[3] * d[3] end
    local k = 500 / math.tan(self.sees / 2) / Dot(f)
    return (800 + Dot(r) * k) * SCALE, (500 + Dot(u) * k) * SCALE
end
local last
function Scene:CreateActor()
    made = made + 1
    last = { SetUseCenterForOrigin = Nothing, SetPitch = Nothing, SetAnimation = function(a, id, _, _, from) a.animation, a.from = id, from end }
    function last:SetModelByCreatureDisplayID(id) assert(not self.carries and not self.carried, "the client crashes") if refuses then error("refused") end self.look = id return true end
    function last:IsLoaded() return loads end
    -- (no box of one that is seen through, to be on the safe side: the game may well be so)
    function last:GetActiveBoundingBox()
        if empty or (self.alpha or 1) == 0 then return end
        if vectors then return { x = -0.5, y = -0.5, z = 0 }, { x = 0.5, y = 0.5, z = 2 } end
        return -0.5, -0.5, 0, 0.5, 0.5, 2
    end
    function last:GetAlpha() return self.alpha end
    function last:GetScale() return self.size end
    function last:IsShown() return self.shown end
    function last:Show() self.shown = true end
    function last:Hide() self.shown = false end
    function last:SetAlpha(a) self.alpha = a end
    function last:SetScale(s) self.size = s end
    function last:SetYaw(a) self.yaw = a end
    function last:SetPosition(...) self.place = { ... } end
    function last:SetModelByUnit(unit) assert(not self.carries and not self.carried, "the client crashes") self.look = unit return known end
    function last:ClearModel() assert(not self.shown) self.look = nil if self.carries then self.carries.carried = nil end if self.carried then self.carried.carries = nil end self.carries, self.carried = nil, nil end
    function last:CalculateMountScale() return 2 end
    function last:AttachToMount(rider, animation) assert(self.look and rider.look and not self.carries and not rider.carried, "the client crashes") if seats then self.carries, rider.carried = rider, self end rider.pose = animation return seats end
    function last:SetSheathed(away) self.away = away end
    function last:DetachFromMount() error("the client crashes") end
    return last
end
CreateFrame = function() return setmetatable({}, Scene) end

local ns = { Print = Nothing }
assert(loadfile("SmoothMap/Models.lua"))("SmoothMap", ns)
local Models = ns.Models
local stage = Models.Stage({}, 5)

-- Where a point of the model lies in the window, off its middle.
local function Seen(actor, x, y, z)
    local c, s, k, at = math.cos(actor.yaw), math.sin(actor.yaw), actor.size, actor.place
    local px, py = stage.scene:Project3DPointTo2D((at[1] + x * c - y * s) * k, (at[2] + x * s + y * c) * k, (at[3] + z) * k)
    return px / SCALE - 800, py / SCALE - 500
end
local function Near(a, b, by, what) assert(math.abs(a - b) < by, ("%s: %.2f, not %.2f"):format(what, a, b)) end

for coat, look in pairs(Models.LOOKS) do
    for _, spot in ipairs({ { 0, 0, 0 }, { 430, -210, 1.1 }, { -700, 380, -2.4 } }) do
        assert(stage:Place(coat, coat, spot[1], spot[2], 90, spot[3], 0, 1, 1, 1, 1, 0.5))
        local actor, mid = stage.actors[coat], look[4]
        assert(actor.look == look[1] and actor.animation == look[2] and actor.from == 0.5 and actor.shown, coat .. " isn't shown as it should be")
        local x, y = Seen(actor, unpack(mid))
        Near(x, spot[1], 1.5, coat .. " to the right")
        Near(y, spot[2], 1.5, coat .. " up")
        -- (a wingspan before it, along the ground: east is to the right, north up and leaned; at the edge of the window what is nearer lies a little further out)
        local x2, y2 = Seen(actor, mid[1] + look[3], mid[2], mid[3])
        Near(x2 - x, 90 * math.cos(spot[3]), 4, coat .. " faces")
        Near(y2 - y, 90 * math.sin(spot[3]) * math.cos(math.rad(35)), 4, coat .. " faces north")
    end
end

-- It comes in softly, once; out of the view and back it is simply there.
now = 200
stage:Place("a", "gryphon", 0, 0, 50, 0, 0, 1, 1, 1, 1)
assert(last.alpha == 0)
now = 201
stage:Place("a", "gryphon", 0, 0, 50, 0, 0, 0.8, 1, 1, 1)
assert(last.alpha == 0.8)
stage:Hide("a")
assert(not last.shown)
now = 300
stage:Place("a", "gryphon", 0, 0, 50, 0, 0, 1, 1, 1, 1)
assert(last.shown and last.alpha == 1)
-- The next flight's creature is another; while it loads nothing shows, and after a while the pictures are asked for, until it comes.
loads = false
assert(stage:Place("a", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1) and last.look == Models.LOOKS.bat[1] and last.alpha == 0)
now = 305
assert(stage:Place("a", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1) == false and last.alpha == 0, "the pictures aren't asked for")
loads = true
assert(stage:Place("a", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1), "it isn't taken once it has come")
assert(stage:Place("b", "murloc", 0, 0, 50, 0, 0, 1, 1, 1, 1) == false, "one we have no look for")
-- The character in the saddle: once the creature is there, as large as it needs to be on one of our size, as faint as the creature.
now = 400
local function Fly(unit) stage:Place("r", "gryphon", 0, 0, 50, 0, 0, 0.7, 1, 1, 1) stage:Seat("r", unit) return stage.actors.r end
Fly("player")
now = 401
local mount = Fly("player")
local rider = mount.rider
assert(rider and mount.carries == rider and rider.pose == 91 and rider.size == 0.5 and rider.look == "player" and rider.alpha == 0.7 and rider.shown)
-- They land, and fly again, in other clothes or on another creature, or are somebody else: two new ones, and never one touched that
-- carries or is carried, as that crashes the client (which the stand-in's asserts are for).
local function Settled(unit, coat)
    for _ = 1, 4 do
        stage:Place("r", coat or "gryphon", 0, 0, 50, 0, 0, 0.7, 1, 1, 1)
        stage:Seat("r", unit)
        now = now + 1
    end
    return stage.actors.r
end
stage:Hide("r")
assert(not rider.shown and not mount.shown and not stage.actors.r)
for n = 1, 30 do
    local coat, unit = n % 3 == 0 and "bat" or "gryphon", n % 5 == 0 and "party2" or "player"
    local one = Settled(unit, coat)
    assert(one.look == Models.LOOKS[coat][1] and one.carries == one.rider and one.rider.look == unit and one.rider.alpha == 0.7 and one.rider.shown)
    if n % 4 == 0 then stage:Hide("r") end
end
assert(made < 12, made .. " actors made: those let go aren't used again")
-- A companion too far off for the client to know: the creature without a rider, until they are near.
stage:Hide("r")
near = false
local far = Settled("party1")
assert(far.on and not far.carries and far.rider.alpha == 0)
near = true
assert(Settled("party1").carries.look == "party1")
-- No saddle: never seen standing about.
stage:Hide("r")
seats = false
for _ = 1, 8 do far = Settled("player") end
assert(far.rider.alpha == 0 and far.alpha > 0)
-- Loaded, the game says, and nothing to be seen of it, before it has shown any (two players had neither themselves nor the arrow):
-- the arrow, though they are drawn; on a mount too.
known, seats, empty, now = true, true, true, 700
local none = Models.Stage({}, 5)
for _ = 1, 40 do
    now = now + 0.1
    assert(none:Stand("player", 0, 0, 30, 0, 0, 1) == nil and not none.unsure, "nobody there, and no arrow")
    assert(none:Stand("party1", 0, 0, 30, 0, 0, 1, false, 77) == true and none.unsure, "a mount nobody sees, and no arrow")
end
assert(none.actors.player.alpha == 1)
-- A creature that is there and never seen, where others were: its picture; and the next one is looked at anew.
empty = false
none:Place("a", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1)
now = now + 1
assert(none:Place("a", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1) and none:There("a"))
empty = true
none:Place("b", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1)
assert(not none:There("b") and not none:There("c"), "the arrow gives way to what nobody has seen")
-- (closed and opened again: the time in between doesn't count)
now = now + 100
assert(none:Place("b", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1))
for _ = 1, 40 do now = now + 0.05 none:Place("b", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1) end
-- (and a mount, now that others are known to have a box: they are shown on foot, not beside it)
none:Stand("party1", 0, 0, 30, 0, 0, 1, false, 77)
now = now + 2
assert(none:Stand("party1", 0, 0, 30, 0, 0, 1, false, 77) == nil and not none.unsure)
assert(none:Place("b", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1) == false and not none:There("b") and none.actors.b.alpha == 0, "a flyer nobody sees")
empty = false
assert(none:Place("b", "gryphon", 0, 0, 50, 0, 0, 1, 1, 1, 1))
now = now + 1
assert(none:Place("b", "gryphon", 0, 0, 50, 0, 0, 1, 1, 1, 1) and none:There("b"))
empty = true
-- On their own feet: these at the place, looking the way they look; they run once they do, and are looked at anew in other clothes.
known, now = true, 900
local own = Models.Stage({}, 5)
loads, empty = false, false
assert(own:Stand("player", 0, 0, 30, 0, 0, 1) == nil, "the arrow gives way too soon")
loads = true
assert(own:Stand("player", 300, -150, 30, math.pi / 2, 0, 1))
local me, sets = own.actors.player, 0
do
    local px, py = own.scene:Project3DPointTo2D(me.place[1] * me.size, me.place[2] * me.size, me.place[3] * me.size)
    Near(px / SCALE - 800, 300, 1.5, "feet to the right")
    Near(py / SCALE - 500, -150, 1.5, "feet up")
end
assert(me.look == "player" and me.animation == 0 and me.alpha == 1 and me.shown and me.yaw == math.pi / 2)
own:Stand("player", 300, -150, 30, 0, 5, 1.4)
assert(me.animation == 5 and not me.away)
own:Stand("player", 300, -150, 30, 0, 17, 1, true)
assert(me.animation == 17 and me.away == false, "their weapon stays away")
own:Stand("player", 300, -150, 30, 0, 5, 1.4)
assert(me.away == true)
-- In other clothes they are gone for a moment, which isn't worth the arrow; longer than that is, however often they change.
loads = false
own:Redress("player")
now = 900.5
assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4) == true)
for n = 1, 4 do
    now = 901 + n * 2.5
    own:Redress("player")
    assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4) == nil, "gone, and no arrow")
end
loads = true
assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4))
-- It gives them, in either of two ways, and then none, though it says the model is loaded: the arrow, after a moment. The model is
-- put in its place all the same, should it be there.
for _, way in ipairs({ true, false }) do
    empty, vectors, now = false, way, now + 5
    assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4), "a box, and the arrow")
    assert(own:Report():find("given") and not own:Report():find("never given"))
    empty = true
    assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4) == true)
    now = now + 1.5
    local was = me.place[1]
    assert(own:Stand("player", 100, -150, 30, 0, 5, 1.4) == nil and me.place[1] ~= was, "nothing to be seen, and no arrow")
    empty = false
    assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4))
end
-- The map closed for long, and in other clothes since: gone for a moment only.
now = now + 60
loads = false
own:Redress("player")
assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4) == true, "the arrow for a moment")
loads = true
-- A frame for which the game gives no places: as it was.
now, places = now + 1, false
assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4) == true and stage:Place("a", "bat", 0, 0, 50, 0, 0, 1, 1, 1, 1) and stage.actors.a.alpha > 0)
places, now = true, now + 1
assert(own:Stand("player", 300, -150, 30, 0, 5, 1.4))
-- First measured as the window had no size yet: right with the next frame.
do
    local right = own.unit
    wide, now = 0, 1113
    own:Stand("player", 300, -150, 30, 0, 5, 1.4)
    wide, now = 1, 1114
    own:Stand("player", 300, -150, 30, 0, 5, 1.4)
    wide, now = 1600, 1115
    own:Stand("player", 300, -150, 30, 0, 5, 1.4)
    Near(own.unit, right, 1e-6, "the measure")
end
now = 1120
me.SetModelByUnit = function() sets = sets + 1 return true end
own:Redress("player")
own:Stand("player", 300, -150, 30, 0, 5, 1.4)
now = 1121
own:Redress("player")
for _ = 1, 5 do own:Stand("player", 300, -150, 30, 0, 5, 1.4) end
assert(sets == 1, "dressed " .. sets .. " times")
own.actors.player.SetModelByUnit = function() error("refused") end
own:Redress("player")
now = 1130
assert(own:Stand("player", 0, 0, 30, 0, 0, 1) == false and own.footless and not Models.off, "the arrow isn't asked for")

-- Mounted: the mount has the place and moves, as large as they need it, with them in its saddle; another mount is two new ones.
known, seats, near, now, made = true, true, true, 1200, 0
local field = Models.Stage({}, 5)
local function Ride(look)
    for _ = 1, 3 do field:Stand("player", 10, 20, 30, 0, 5, 0.4, false, look) now = now + 1 end
    return field.actors.mount
end
for n = 1, 20 do
    local horse = Ride(2404 + n % 3)
    assert(horse.look == 2404 + n % 3 and horse.animation == 5 and horse.carries == horse.rider and horse.rider.look == "player" and horse.rider.alpha == 1)
    Near(horse.size, 2 * 30 / field.unit, 0.001, "the mount's size")
    if n % 4 == 0 then
        field:Hide("mount")
        assert(not horse.shown and not field.actors.mount)
        field:Stand("player", 10, 20, 30, 0, 5, 0.4)
        field:Hide("player")
    end
end
assert(made < 8, made .. " actors made for the mounts")

-- The game refuses the rider: the creatures stay.
stage:Hide("r")
now, rider.SetModelByUnit = 1800, function() error("refused") end
Fly("player")
assert(stage.seatless and not Models.off and mount.on and not rider.shown)

-- The game refuses: pictures from then on.
refuses = true
assert(stage:Place("c", "gryphon", 0, 0, 50, 0, 0, 1, 1, 1, 1) == false and Models.off)
assert(stage:Place("a", "gryphon", 0, 0, 50, 0, 0, 1, 1, 1, 1) == false)
print("Models test passed.")
