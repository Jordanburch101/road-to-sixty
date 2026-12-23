-- seconds: 16
-- The journey map on the relief: a made-up 1-30, opened, a level clicked in History, then the wheel and a drag there.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)       -- Goldshire
    Drive.Slash("/rts seed confirm")
    Drive.Wait(1)
    Drive.Slash("/rts reliefmap")
    Drive.Wait(1)
    local frame = assert(RoadToSixtyJourneyFrame, "the map did not open")
    assert(frame:IsShown(), "the map is not shown")
    Drive.Click(Drive.Find("Reached level 28"))
    Drive.Wait(1.5)
    Drive.Move(frame, 0.38, 0.5)
    Drive.Wheel(2)
    Drive.Wait(0.5)
    Drive.Drag(-120, 60)
    Drive.Wait(1)
end
