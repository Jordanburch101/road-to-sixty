-- seconds: 45
-- unstopped
-- An account that had Smooth Map 1.1.3 (--addon for the built release, and its assets): what it had chosen is still so on the map, its
-- window where it was, the character shown; and a few seconds after login it is told what is new, once, but not in a fight.
SmoothMapDB = {
    look = 2, on = true, time = "hour", hour = 21, water = 0.5, mist = 1, clouds = 0, lights = 1, night = 0.3, whirl = 1, slopes = 1, names = false, towns = true, fleet = true, doors = true,
    flights = true, flyers = false, hero = true, inside = true, window = true, rects = { small = { 60, 90, 820, 620 } }, learned = { ["Player-1-000"] = { [1] = true } }, view = { x = 20000, y = 9000, zoom = 0.5, at = 1, wide = 700 },
}
local fights = false
local Fights = InCombatLockdown
InCombatLockdown = function() return fights or Fights() end
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local version = C_AddOns.GetAddOnMetadata("SmoothMap", "Version") or "?"
    local release = version:find("^%d+%.%d+%.%d+$") ~= nil
    fights = true
    Drive.Wait(7)
    assert(rawget(_G, "SmoothMapWhatsNew") == nil, "it is told in the middle of a fight")
    fights = false
    A_Admin.FireEvent("PLAYER_REGEN_ENABLED")
    Drive.Wait(0.5)
    local w = rawget(_G, "SmoothMapWhatsNew")
    Testbed.Say("note", version, release and "a release" or "no release", w and "told" or "not told", tostring(SmoothMapDB.whatsNewSeen))
    if release then
        assert(w and w:IsVisible(), "it isn't told what is new")
        assert(SmoothMapDB.whatsNewSeen == version, "it isn't noted")
        w.CloseButton:Click()
        Drive.Wait(0.2)
        assert(not w:IsShown(), "its cross doesn't close it")
        A_Admin.FireEvent("PLAYER_REGEN_ENABLED")
        Drive.Wait(0.5)
        assert(not w:IsShown(), "it is told again")
    end
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas, db, world = SmoothMapCanvas, SmoothMapDB, WorldMapFrame
    local map = canvas.map
    assert(math.abs(world:GetLeft() - 60) < 2 and math.abs(world:GetHeight() - 620) < 2, ("the window is at %.0f, %.0f high"):format(world:GetLeft(), world:GetHeight()))
    assert(canvas.bar.clock:GetText() == "21:00", "the hour is " .. canvas.bar.clock:GetText())
    local x, y = map:Look()
    local mx, my = canvas.relief:ToPicture(0, -9464, 62)
    assert(math.abs(x - mx) < 30 and math.abs(y - my) < 30, "it doesn't open on them")
    assert(db.hero and not db.flyers and not db.names and db.clouds == 0 and db.night == 0.3 and db.follow == "off" and db.glow, "a choice is lost")
    assert(next(canvas.names.shown) == nil or db.towns, "names show")
    Drive.Wait(1)
end
