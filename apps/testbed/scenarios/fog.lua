-- seconds: 90
-- unstopped
-- Smooth Map's fog of war (#373; --addon for it and its assets): what the game says is uncovered stays clear, the rest lies
-- under the print, and a part uncovered while the map is open burns away. The simulator's uncovered parts are stood in for
-- here: none at first, then Elwynn's. FOG_STOP, set here by hand, ends it sooner for its picture: "none" with nothing uncovered,
-- "burning" with Elwynn's burning.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local map, fog = SmoothMapCanvas.map, SmoothMapCanvas.fog
    local api = C_MapExplorationInfo
    Testbed.Say("note", ("fog: table %s, %d pieces; the game's call %s"):format(tostring(SmoothMapAssets.fog ~= nil), #fog.pieces, tostring(api and api.GetExploredMapTextures ~= nil)))
    local real = api and api.GetExploredMapTextures and api.GetExploredMapTextures(1429)
    Testbed.Say("note", "the simulator's own for Elwynn: " .. (real and #real or "nil"))
    local uncovered = {}
    C_MapExplorationInfo = C_MapExplorationInfo or {}
    C_MapExplorationInfo.GetExploredMapTextures = function(map) return uncovered[map] or {} end
    C_MapExplorationInfo.GetExploredAreaIDsAtPosition = function() return nil end
    local function Count()
        local n = 0
        for _ in pairs(fog.shown) do n = n + 1 end
        return n
    end
    local function Again() WorldMapFrame:Hide() Drive.Wait(0.2) WorldMapFrame:Show() Drive.Wait(0.8) end
    Again()
    local lookX, lookY, lookZoom = FOG_X or 39834, FOG_Y or 17357, FOG_ZOOM or 0.06
    local look = map.Look
    look(map, lookX, lookY, lookZoom)
    Drive.Wait(1)
    local covered = Count()
    Testbed.Say("note", "nothing uncovered, pieces shown: " .. covered)
    assert(covered > 0, "nothing uncovered, and no paper shows")
    if FOG_STOP == "none" then return end
    -- Elwynn's overlays: from the pieces' own keys
    local list = {}
    for _, p in ipairs(fog.pieces) do
        if p.key.map == 1429 and p.key.file then list[#list + 1] = { fileDataIDs = { p.key.file } } end
    end
    uncovered[1429] = list
    -- (as the game does when something is uncovered)
    for _, f in ipairs({ GetFramesRegisteredForEvent("MAP_EXPLORATION_UPDATED") }) do
        local script = f:GetScript("OnEvent")
        if script then script(f, "MAP_EXPLORATION_UPDATED") end
    end
    Drive.Wait(FOG_MID or 1.0)
    local burning = 0
    for _ in pairs(fog.burning) do burning = burning + 1 end
    Testbed.Say("note", "Elwynn's " .. #list .. " uncovered, burning: " .. burning .. " of " .. Count())
    assert(#list > 0 and burning > 0, "uncovered with the map open, nothing burns")
    if FOG_STOP == "burning" then return end
    -- (a burn never skips ahead in a slow frame, and all of the simulator's are: until the last has ended)
    for _ = 1, 160 do
        if next(fog.burning) == nil then break end
        Drive.Wait(0.5)
    end
    Drive.Wait(0.5)
    Testbed.Say("note", "and after: " .. Count())
    assert(next(fog.burning) == nil and Count() < covered, "what was uncovered is still paper")
end
