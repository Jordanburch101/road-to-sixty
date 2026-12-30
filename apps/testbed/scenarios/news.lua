-- seconds: 25
-- unstopped
-- Road to Sixty's window with what is new (WhatsNew.lua, WhatsNewData.lua made by hand first): /rts changes opens it, its notes
-- scroll by the bar and the wheel, it is no larger than the screen, and its buttons close it. (Smooth Map's is `changes`.)
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Wait(1)
    Drive.Slash("/rts changes")
    Drive.Wait(0.5)
    local w
    for _, f in ipairs({ UIParent:GetChildren() }) do
        if f:IsVisible() and f.scroll and f.child then w = f end
    end
    assert(w, "/rts changes doesn't open it")
    Testbed.Say("note", ("notes %.0f high in %.0f, range %.0f"):format(w.child:GetHeight(), w.scroll:GetHeight(), w.scroll:GetVerticalScrollRange()))
    assert(w:GetTop() <= UIParent:GetTop() and w:GetBottom() >= 0, "it is larger than the screen")
    if w.scroll:GetVerticalScrollRange() > 20 then
        Drive.Move(w.scroll, 0.5, 0.5)
        Drive.Wheel(-3)
        Drive.Wait(0.5)
        assert(w.scroll:GetVerticalScroll() > 5, "the wheel doesn't scroll it")
    end
    Drive.Find("Close"):Click()
    Drive.Wait(0.3)
    assert(not w:IsVisible(), "it doesn't close")
    Drive.Slash("/rts changes")
    Drive.Wait(1)
    assert(w.scroll:GetVerticalScroll() < 1, "opened again it isn't at its top")
end
