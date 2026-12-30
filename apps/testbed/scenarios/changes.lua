-- seconds: 30
-- unstopped
-- What is new in Smooth Map (WhatsNew.lua; --addon for it, its assets not needed): a new account isn't shown it at login but has its
-- version noted, where that is a release's (the built one); /sm changes and the settings open it, its notes scroll, and its buttons
-- do what they say. In a dev install WhatsNewData.lua is made by hand first (WhatsNew.lua's header).
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local version = C_AddOns.GetAddOnMetadata("SmoothMap", "Version") or "?"
    Drive.Wait(8)
    assert(rawget(_G, "SmoothMapWhatsNew") == nil, "a new account is shown it")
    if version:find("^%d+%.%d+%.%d+$") then assert(SmoothMapDB.whatsNewSeen == version, "its version isn't noted") end
    Drive.Slash("/sm changes")
    Drive.Wait(0.5)
    local w = assert(rawget(_G, "SmoothMapWhatsNew"), "/sm changes doesn't open it")
    Testbed.Say("note", version, "notes", ("%.0f high in %.0f"):format(w.child:GetHeight(), w.scroll:GetHeight()))
    assert(w:IsVisible() and w.child:GetHeight() > w.scroll:GetHeight() and w.scroll:GetVerticalScrollRange() > 100, "there is nothing to scroll")
    Drive.Move(w.scroll, 0.5, 0.5)
    Drive.Wheel(-3)
    Drive.Wait(0.5)
    Testbed.Say("note", ("three turns of the wheel: %.0f"):format(w.scroll:GetVerticalScroll()))
    assert(w.scroll:GetVerticalScroll() > 100, "the wheel doesn't scroll it")
    Drive.Find("Open the map"):Click()
    Drive.Wait(1)
    assert(not w:IsVisible() and SmoothMapCanvas and SmoothMapCanvas:IsVisible(), "the map didn't open in its place")
    SmoothMapCanvas.settings:Toggle()
    Drive.Wait(0.3)
    Drive.Find("What's new"):Click()
    Drive.Wait(0.5)
    assert(w:IsVisible(), "the settings don't open it")
    local ORDER = { MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
    local panel = SmoothMapCanvas.settings.panel
    local mine, its = ORDER[w:GetFrameStrata()], ORDER[panel:GetFrameStrata()]
    assert(mine > its or mine == its and w:GetFrameLevel() > panel.CloseButton:GetFrameLevel(), "it lies under the settings")
    Drive.Find("Close"):Click()
    Drive.Wait(0.3)
    assert(not w:IsVisible(), "it doesn't close")
    SmoothMapCanvas.settings:Toggle()
    WorldMapFrame:Hide()
    Drive.Slash("/sm changes")
    w:SetScale(1.6)
    Drive.Wait(1)
end
