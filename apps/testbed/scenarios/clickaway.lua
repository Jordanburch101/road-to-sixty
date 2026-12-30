-- seconds: 60
-- unstopped
-- A click on a zone of Smooth Map at the wrong moments (--addon for it and its assets; `clicks` has every zone): with the map after the
-- character it goes there and comes back in its time; in a fight it goes there though the game's map can't; with a drag it is none;
-- close by it does nothing; with the settings open it isn't for the map under them; and with a key held it is another addon's.
local P = {}
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local db = SmoothMapDB
    db.fleet, db.flyers, db.birds, db.hero, db.flights, db.doors = false, false, false, false, false, false
    Drive.Slash("/sm")
    Drive.Wait(1)
    Set("IsMouseOver", function() return true end)
    local canvas = SmoothMapCanvas
    local map, relief, world = canvas.map, canvas.relief, WorldMapFrame
    local px, py = relief:ToPicture(0, -6700, -3300)         -- (the Badlands)
    local function At(x, y)
        local sx, sy = map:OnScreen(x, y)
        local s = canvas:GetEffectiveScale()
        Drive.Move(canvas, (sx / s - canvas:GetLeft()) / canvas:GetWidth(), (canvas:GetTop() - sy / s) / canvas:GetHeight())
    end
    local function Click(x, y) At(x, y) Drive.Press("LeftButton") Drive.Release("LeftButton") Drive.Wait(1.6) end
    local function Zoom() return (select(3, map:Look())) end
    local function Near(x, y) local vx, vy, z = map:Look() return math.abs(vx - x) * z < canvas:GetWidth() / 2 and math.abs(vy - y) * z < canvas:GetHeight() / 2 end
    -- With the map after them.
    db.follow, db.wait = "always", 30
    map:Look(39000, 14000, 0.05)
    map:Follow()
    Drive.Wait(1)
    Click(px, py)
    assert(world:GetMapID() == 1418 and Zoom() > 0.1 and Near(px, py), "following, a click doesn't go there")
    Drive.Wait(1.5)
    assert(Near(px, py), "it goes back at once")
    Set("IsMouseOver", function() return false end)
    map:LeftFor(40)
    Drive.Wait(2.5)
    local mx, my = relief:ToPicture(0, -9464, 62)
    local vx, vy, vz = map:Look()
    assert(math.abs(vx - mx) * vz < 20 and math.abs(vy - my) * vz < 20, "it doesn't come back")
    Set("IsMouseOver", function() return true end)
    db.follow = "off"
    map:Follow()
    -- In a fight.
    map:Look(39000, 14000, 0.05)
    Drive.Wait(1)
    P.map = world:GetMapID()
    local Fights = InCombatLockdown
    InCombatLockdown = function() return true end
    Click(px, py)
    assert(Zoom() > 0.1 and Near(px, py), "in a fight a click doesn't go there")
    assert(world:GetMapID() == P.map, "the game's map was changed in a fight")
    InCombatLockdown = Fights
    Drive.Wait(1.5)
    assert(world:GetMapID() == 1418, "after it the game's map stays another's: " .. tostring(world:GetMapID()))
    -- A drag is no click, and close by there is nowhere to go.
    map:Look(39000, 14000, 0.05)
    Drive.Wait(0.3)
    db.glide = 0
    At(px, py)
    Drive.Drag(40, 10, 0.2)
    Drive.Wait(1)
    assert(math.abs(Zoom() - 0.05) < 0.001, "a drag goes to a zone")
    map:Look(px, py, 0.6)
    Drive.Wait(0.3)
    Click(px + 60, py + 40)
    vx, vy, vz = map:Look()
    assert(math.abs(vx - px) < 2 and math.abs(vz - 0.6) < 0.001, "close by a click moves the map")
    -- Over the settings.
    map:Look(39000, 14000, 0.05)
    canvas.settings:Toggle()
    Drive.Wait(0.3)
    Drive.Move(canvas.settings.panel, 0.5, 0.9)
    Drive.Press("LeftButton") Drive.Release("LeftButton")
    Drive.Wait(1)
    assert(math.abs(Zoom() - 0.05) < 0.001, "a click on the settings is taken for one on the map")
    canvas.settings:Toggle()
    -- With a key held.
    local Shift = IsModifierKeyDown
    IsModifierKeyDown = function() return true end
    Click(px, py)
    IsModifierKeyDown = Shift
    assert(math.abs(Zoom() - 0.05) < 0.001, "with a key held it goes there")
end
