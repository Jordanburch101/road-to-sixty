-- seconds: 3
-- The client's answers (RoadToSixty_Checks), with a mob targeted, in the world and in a dungeon.
return function(Drive, World)
    A_Admin.SetTarget("Defias Trapper", 12, 1, true)
    Testbed.Checks()
    World.inside = true
    Testbed.Say("check", "in a dungeon: target name = " .. (issecretvalue((UnitName("target"))) and "secret" or type((UnitName("target")))))
    World.inside = nil
    C_Timer.After(0.1, function() pcall(ReloadUI) end)
    Drive.Wait(0.3)
end
