-- seconds: 40
-- unstopped
-- Smooth Map beside Leatrix Maps (with --addon for it, for Smooth Map Assets and for Leatrix Maps): that one has the window, and
-- ours stays out of its way, with the painted map in it at both sizes, moved, and switched off and on.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1.5)
    local frame, world = assert(SmoothMapCanvas, "the map did not open"), WorldMapFrame
    assert(frame.window.other == "Leatrix Maps", "it was not seen")
    for _, child in ipairs({ world.BorderFrame:GetChildren() }) do assert(not child.how, "handles beside Leatrix Maps' own") end
    local function Fits(when)
        local c = world.ScrollContainer
        local a, b = frame:GetEffectiveScale(), c:GetEffectiveScale()
        assert(frame:IsVisible(), "no painted map " .. when)
        assert(math.abs(frame:GetLeft() * a - c:GetLeft() * b) < 3 and math.abs(frame:GetWidth() * a - c:GetWidth() * b) < 3, "it does not fill the window " .. when)
    end
    Fits("at first")
    world:HandleUserActionMaximizeSelf()
    Drive.Wait(1)
    Fits("maximised")
    local x = world:GetLeft()
    Drive.Move(world, 0.5, 0.012)
    Drive.Drag(-90, 40, 0.4)
    Drive.Wait(0.5)
    Testbed.Say("note", "Leatrix Maps moved it by", ("%.0f"):format(world:GetLeft() - x))
    Fits("moved")
    frame.map:Look(39000, 14500, 0.35)
    Drive.Wait(1)
    Drive.Slash("/sm off")
    Drive.Wait(0.5)
    assert(not frame:IsVisible(), "still painted")
    Drive.Slash("/sm on")
    Drive.Wait(1)
    Fits("on again")
    Drive.Click(SmoothMapCanvas.bar.cog)
    Drive.Wait(0.5)
    frame.settings.panel.Turn(3)
    Drive.Wait(0.2)
    assert(Drive.Find("Leatrix Maps moves the window"), "the settings don't say so")
end
