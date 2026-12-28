-- seconds: 30
-- unstopped
-- On Zephras Isle (with --addon for Smooth Map and for its assets): the game's map stays the isle's once the view has come to rest, as
-- every pin is that map's. The isle lies in a sea that both continents' maps reach over. And over open sea the nearer continent's shows.
return function(Drive, World)
    World.Stand(2991, 3700, 1500, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(3)
    local map = assert(SmoothMapCanvas, "the map did not open").map
    local function Shows(id, what)
        local now = WorldMapFrame:GetMapID()
        assert(now == id, ("%s: the game shows map %s, not %s"):format(what, tostring(now), id))
    end
    Shows(2521, "opened on the isle")
    local x, y, zoom = map:Look()
    for _, at in ipairs({ { 0, 0, 2 }, { -500, -300, 3 }, { 400, 500, 1 } }) do
        map:Look(x + at[1], y + at[2], zoom * at[3])
        Drive.Wait(1.5)
        Shows(2521, ("the isle at %d, %d"):format(at[1], at[2]))
    end
    map:Look(25500, 16500, 0.15)        -- the sea well east of the Barrens (zones are rectangles here)
    Drive.Wait(1.5)
    Shows(1414, "the sea off Kalimdor")
    map:Look(35000, 18500, 0.15)        -- and west of Westfall
    Drive.Wait(1.5)
    Shows(1415, "the sea off the Eastern Kingdoms")
    map:Look(x, y, zoom)
    Drive.Wait(1.5)
    Shows(2521, "back on the isle")
end
