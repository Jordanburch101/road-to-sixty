-- seconds: 18
-- unstopped
-- Trips by every boat and zeppelin on the relief journey map (with --addon for Road to Sixty and for Smooth Map Assets), one replayed: each keeps to its own course, round the coasts and the storm.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)       -- Goldshire
    Drive.Slash("/rts seed confirm")
    Drive.Wait(1)
    Drive.Slash("/rts tripseed")
    Drive.Slash("/rts map")
    Drive.Wait(1)
    assert(RoadToSixtyJourneyFrame, "the map did not open")
    Drive.Click(Drive.Find("Orgrimmar to Undercity"))
    Drive.Wait(1)
    Drive.Click(Drive.Find("Play"))
    Drive.Wait(1.2)
end
