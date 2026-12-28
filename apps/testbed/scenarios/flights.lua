-- seconds: 25
-- unstopped
-- The flight masters on Smooth Map (--addon for it and its assets): one's own side's and everyone's, grey until learned. What a
-- flight master's window lists is learned, and so is one just found; the game's own word counts only where it tells any apart, for
-- on Forever it has been seen to call them all found. The picture is of Elwynn and Westfall, some learned.
return function(Drive, World)
    World.Stand(0, -10628, 1036, 0.6)
    local all, said = nil, {}
    local function List()
        local out = {}
        for id in pairs(all or {}) do out[#out + 1] = { nodeID = id, name = "Name " .. id, isUndiscovered = said[id] or false } end
        return out
    end
    C_TaxiMap = C_TaxiMap or {}
    C_TaxiMap.GetTaxiNodesForMap = function() return List() end
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local flights, map = SmoothMapCanvas.flights, SmoothMapCanvas.map
    local points = flights.points
    local many = 0
    for id, p in pairs(points) do
        many = many + 1
        assert(p.x > 0 and p.x < 46592 and p.y > 0 and p.y < 23906, p.name .. " is off the picture")
    end
    assert(many == 68, many .. " of them")
    all = points
    local function Known(id) return flights:Learned(points[id]) end
    local function Open() flights:Open() end        -- (what opening the map does)
    -- The game says all are found: that tells nothing. Then it tells some apart.
    Open()
    assert(points[4].name == "Name 4", "not the client's own names")
    assert(Known(4) == nil and points[4].button and points[4].art:IsDesaturated(), "Sentinel Hill is not grey at first")
    said[4] = true
    Open()
    assert(Known(4) == false and Known(2) == true, "the game's word is not taken")
    said[4] = nil
    Open()
    -- A flight master's window: what it lists is learned, what it is only flown past is not.
    local kinds = { [2] = "REACHABLE", [4] = "CURRENT", [6] = "UNREACHABLE", [12] = "DISTANT" }
    GetTaxiMapID = function() return 1415 end
    C_TaxiMap.GetAllTaxiNodes = function()
        local out = {}
        for id, kind in pairs(kinds) do out[#out + 1] = { nodeID = id, name = "", slotIndex = id, state = kind == "CURRENT" and 0 or kind == "REACHABLE" and 1 or 2 } end
        return out
    end
    TaxiNodeGetType = function(slot) return kinds[slot] end
    A_Admin.FireEvent("TAXIMAP_OPENED", 1)
    Drive.Wait(0.3)
    assert(Known(2) and Known(4) and Known(6), "what the window lists is not learned")
    assert(Known(12) == false and Known(5) == false, "one it does not list is")
    assert(Known(26) == nil, "the other continent's were not in it")
    assert(not points[4].art:IsDesaturated(), "Sentinel Hill is still grey")
    World.Stand(0, -9430, -2240, 0.6)
    A_Admin.FireEvent("UI_INFO_MESSAGE", 1, "Something else")
    Drive.Wait(0.1)
    assert(not Known(5), "learned by another message")
    A_Admin.FireEvent("UI_INFO_MESSAGE", 1, ERR_NEWTAXIPATH)
    Drive.Wait(0.1)
    assert(Known(5), "the one just found is not learned")
    -- One's own side's, and everyone's. (The flight master's window closed the map.)
    if not SmoothMapCanvas:IsVisible() then Drive.Slash("/sm") Drive.Wait(1) end
    map:Look(38900, 14000, 0.06)
    Drive.Wait(0.3)
    local real = UnitFactionGroup
    for _, side in ipairs({ "Horde", "Alliance" }) do
        UnitFactionGroup = function() return side, side end
        map:Look(38900, 14000, side == "Horde" and 0.061 or 0.062)
        Drive.Wait(0.3)
        local some = 0
        for _, p in pairs(points) do
            if p.button and p.button:IsVisible() then some = some + 1 assert(p.side == side or p.side == "Neutral", side .. " sees " .. p.name) end
        end
        assert(some > 5, side .. " sees only " .. some)
    end
    UnitFactionGroup = real
    SmoothMapDB.flights = false
    map:Refresh() Drive.Wait(0.3)
    for _, p in pairs(points) do assert(not (p.button and p.button:IsShown()), "still there when switched off") end
    SmoothMapDB.flights = true
    map:Look(38900, 17200, 0.16)
    Drive.Wait(1)
    points[12].button:GetScript("OnEnter")(points[12].button)
    Drive.Wait(0.3)
end
