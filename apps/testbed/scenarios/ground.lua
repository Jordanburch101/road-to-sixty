-- seconds: 60
-- unstopped
-- Terrain turned off and on while the journey map is open, then while it plays (with --addon for Road to Sixty and for Smooth Map
-- Assets): from the painted map to the world map's art and back, the view on the same land and the replay at its moment.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)       -- Goldshire
    Drive.Slash("/rts seed confirm")
    Drive.Wait(1)
    Drive.Slash("/rts map")
    Drive.Wait(1)
    Drive.Click(Drive.Find("Reached level 28"))
    Drive.Wait(1.5)
    for _, name in ipairs({ "Terrain: On", "Terrain: Off", "Terrain: On" }) do
        Drive.Click(Drive.Find(name))
        Drive.Wait(1.5)
    end
    Drive.Click(Drive.Find("Play"))
    Drive.Wait(1)
    Drive.Click(Drive.Find("Terrain: Off"))
    Drive.Wait(1)
    assert(Drive.Find("Pause"), "the replay stopped")
end
