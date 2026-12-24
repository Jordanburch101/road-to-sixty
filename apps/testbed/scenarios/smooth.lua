-- seconds: 14
-- Smooth Map (with --addon for it and for Smooth Map Assets): opened over Elwynn, by day, the night set by hand and zoomed.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(2)
    local frame = assert(SmoothMapFrame, "the map did not open")
    assert(frame:IsShown(), "the map is not shown")
    Drive.Slash("/sm time 23")
    Drive.Move(frame, 0.4, 0.5)
    Drive.Wheel(-3)
    Drive.Wait(5)
end
