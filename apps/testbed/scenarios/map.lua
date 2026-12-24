-- seconds: 10
-- The journey map as players have it today: a made-up 1-30, opened.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/rts seed confirm")
    Drive.Wait(1)
    Drive.Slash("/rts map")
    Drive.Wait(2)
    assert(RoadToSixtyJourneyFrame and RoadToSixtyJourneyFrame:IsShown(), "the map did not open")
end
