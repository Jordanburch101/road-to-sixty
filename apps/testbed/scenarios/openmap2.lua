-- seconds: 45
-- unstopped
-- More of Smooth Map with OpenMap (--addon for Smooth Map, its assets and the game's own OpenMap): opened for the first time in a
-- fight with OpenMap's menu left open, nothing of OpenMap's shows over the painted map, and its settings stay as they were; and
-- our button isn't over the corner in which its map of a dungeon is closed.
-- (what Smooth Map puts into OpenMap's menu, kept as it does)
local toggle
local early = CreateFrame("Frame")
early:RegisterEvent("PLAYER_LOGIN")
early:SetScript("OnEvent", function()
    local Real = OpenMapAPI.RegisterMenuToggle
    OpenMapAPI.RegisterMenuToggle = function(addon, what, ...) if addon == "SmoothMap" then toggle = what end return Real(addon, what, ...) end
end)
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local wm = OpenMap:GetModule("worldmap")
    wm.db.presetAsked, wm.db.shareAsked = true, true
    wm.db.menuOpen = true
    local fights = InCombatLockdown
    Drive.Wait(4)
    InCombatLockdown = function() return true end
    WorldMapFrame:HandleUserActionToggleSelf()
    Drive.Wait(1.5)
    assert(SmoothMapCanvas:IsVisible() and not OpenMapAPI.IsStitched(), "the painted map isn't up")
    assert(not (OpenMapMenu and OpenMapMenu:IsVisible()) and not (OpenMapPins and OpenMapPins:IsVisible()), "OpenMap's menu is over it")
    for _, f in ipairs({ WorldMapFrame:GetChildren() }) do
        assert(not (f.main and f.arrow and f:IsVisible()), "OpenMap's tabs are over it")
    end
    assert(wm.db.menuOpen == true and wm.db.mapButtons == true, "OpenMap's settings were written to")
    InCombatLockdown = fights
    WorldMapFrame:Hide()
    Drive.Wait(0.3)
    wm.db.menuOpen = false
    Testbed.Land.Go(Drive, 1429)
    Drive.Wait(1)
    SmoothMapCanvas.bar.other:Click()
    Drive.Wait(1)
    local back = SmoothMapCanvas.open.back
    assert(back:IsVisible() and back:GetAlpha() == 1 and back:IsMouseEnabled() and SmoothMapDB.theirs, "no button back")
    local view = OpenMapDungeonView or CreateFrame("Frame", "OpenMapDungeonView", WorldMapFrame.ScrollContainer)
    view:Show()
    Drive.Wait(0.4)
    assert(back:GetAlpha() == 0 and not back:IsMouseEnabled(), "our button is over the dungeon's map")
    view:Hide()
    Drive.Wait(0.4)
    assert(back:GetAlpha() == 1 and back:IsMouseEnabled(), "and it doesn't come back")
    back:Click()
    Drive.Wait(0.5)
    assert(SmoothMapDB.on and not SmoothMapDB.theirs, "the painted map wasn't chosen")
    -- By OpenMap's menu, there and back; and the two buttons pointed at.
    if not WorldMapFrame:IsShown() then WorldMapFrame:Show() Drive.Wait(0.5) end
    assert(toggle, "nothing of ours in OpenMap's menu")
    for _, on in ipairs({ false, true, false, true }) do
        toggle.set(on)
        Drive.Wait(1)
        assert(toggle.get() == on and SmoothMapDB.on == on and SmoothMapCanvas.map:Painted() == on, "its menu doesn't bring up the other map")
        local button = on and SmoothMapCanvas.bar.other or SmoothMapCanvas.open.back
        assert(button:IsVisible(), "no button to the other map")
        button:GetScript("OnEnter")(button)
        assert(GameTooltip:IsVisible(), "it says nothing")
        button:GetScript("OnMouseDown")(button, "LeftButton")
        button:GetScript("OnMouseUp")(button, "LeftButton")
        button:GetScript("OnLeave")(button)
        assert(not GameTooltip:IsVisible(), "its tip stays")
    end
end
