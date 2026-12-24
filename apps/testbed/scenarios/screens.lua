-- seconds: 24
-- Every screen of the journey window in turn, then the replay for a while, ending on it.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/rts seed confirm")
    Drive.Wait(1)
    Drive.Slash("/rts map")
    Drive.Wait(1)
    for _, screen in ipairs({ "Gear", "Stats", "Social", "Map" }) do
        Drive.Click(Drive.Find(screen))
        Drive.Wait(1)
        Testbed.Say("note", screen, "shown")
    end
    for _, tab in ipairs({ "Characters", "Friends", "History" }) do
        Drive.Click(Drive.Find(tab))
        Drive.Wait(0.5)
    end
    Drive.Click(Drive.Find("Play"))
    Drive.Wait(4)
    Drive.Find("Pause")
end
