-- seconds: 45
-- unstopped
-- The group on Smooth Map (--addon for it and its assets): a dot for each at their place, in their class's colour, near and far and
-- while the map is dragged; moved as they move; gone as they leave, or are where the map has no place for them; and no dot for
-- oneself in a raid.
local P = {}
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    local where = {}            -- [unit] = { map, x, y }
    local size, raid = 0, false
    local best, spot = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    C_Map.GetBestMapForUnit = function(unit) if unit == "player" then return best(unit) end return where[unit] and where[unit][1] end
    C_Map.GetPlayerMapPosition = function(id, unit)
        if unit == "player" then return spot(id, unit) end
        local w = where[unit]
        return w and w[1] == id and w[2] and CreateVector2D(w[2], w[3]) or nil
    end
    GetNumGroupMembers = function() return size end
    IsInRaid = function() return raid end
    UnitIsUnit = function(a, b) return a == b or raid and (a == "raid3" and b == "player" or b == "raid3" and a == "player") end
    UnitClass = function(unit) return "Mage", unit:find("2") and "MAGE" or "WARRIOR", 8 end
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map = canvas.map
    -- The dots, by their unit.
    local function Dots()
        local found, n = {}, 0
        local function Look(f)
            for _, c in ipairs({ f:GetChildren() }) do
                if c.unit and c.art and c:IsVisible() then found[c.unit], n = c, n + 1 end
                Look(c)
            end
        end
        Look(canvas)
        return found, n
    end
    local function Join(n, isRaid)
        size, raid = n, isRaid
        canvas:GetScript("OnEvent")(canvas)
        Drive.Wait(0.5)
    end
    local function Lie(when)
        local dots = Dots()
        local at = Testbed.Land.Now(canvas)
        for unit, w in pairs(where) do
            if w[2] and unit ~= "raid3" then
                local dot = dots[unit]
                assert(dot, unit .. " has no dot " .. when)
                local x, y = dot:GetCenter()
                local s = dot:GetEffectiveScale()
                local sx, sy = at(w[1], w[2], w[3])
                assert(math.abs(x * s - sx) < 2.5 and math.abs(y * s - sy) < 2.5, ("%s is %.1f, %.1f off %s"):format(unit, x * s - sx, y * s - sy, when))
            end
        end
    end
    where = { party1 = { 1429, 0.45, 0.60 }, party2 = { 1429, 0.65, 0.70 }, party3 = { 1436, 0.55, 0.50 }, party4 = { 1429 } }
    Join(5, false)
    for _, zoom in ipairs({ 0.03, 0.12, 0.3 }) do
        map:Look(39000, 16000, zoom)
        Drive.Wait(0.5)
        Lie("at " .. zoom)
    end
    P.dots, P.n = Dots()
    assert(P.n == 3, P.n .. " dots for three who can be placed")
    local r, g = P.dots.party2.art:GetVertexColor()
    local colour = RAID_CLASS_COLORS.MAGE
    assert(math.abs(r - colour.r) < 0.01 and math.abs(g - colour.g) < 0.01, "not in their class's colour")
    P.dots.party1:GetScript("OnEnter")(P.dots.party1)
    assert(GameTooltip:IsShown(), "no name")
    P.dots.party1:GetScript("OnLeave")(P.dots.party1)
    -- As they walk, and in the middle of a drag.
    for i = 1, 10 do where.party1[2] = 0.45 + i * 0.004 Drive.Wait(0.1) end
    Drive.Wait(0.3)
    Lie("walked on")
    Drive.Move(canvas, 0.5, 0.5)
    Drive.Drag(-160, 40, 0.4)
    Drive.Wait(1.5)
    Lie("after a drag")
    -- One leaves; one goes where there is no map; then a raid; then alone.
    where.party3 = nil
    Join(4, false)
    where.party2 = { 1429 }
    Drive.Wait(0.5)
    P.dots, P.n = Dots()
    assert(P.n == 1, P.n .. " dots after two are gone")
    where = {}
    for i = 1, 12 do where["raid" .. i] = { 1429, 0.3 + i * 0.03, 0.6 } end
    Join(12, true)
    P.dots, P.n = Dots()
    assert(P.n == 11 and not P.dots.raid3, P.n .. " dots for a raid of twelve")
    map:Look(38700, 14800, 0.25)
    Drive.Wait(0.5)
    Lie("in a raid")
    where = {}
    Join(0, false)
    P.dots, P.n = Dots()
    assert(P.n == 0, "alone, and there are dots")
    -- The settings, and the map closed under them.
    canvas.settings:Toggle()
    Drive.Wait(0.2)
    WorldMapFrame:Hide()
    Drive.Wait(0.2)
    Drive.Slash("/sm")
    Drive.Wait(0.5)
    assert(canvas:IsVisible() and not canvas.settings:Open(), "the settings are still open after the map was closed")
    canvas.settings:Toggle()
    Drive.Wait(0.2)
    assert(canvas.settings.panel:IsVisible(), "they don't open again")
    -- (made larger and small again the map isn't closed: they stay)
    WorldMapFrame:HandleUserActionMaximizeSelf()
    Drive.Wait(0.5)
    WorldMapFrame:HandleUserActionMinimizeSelf()
    Drive.Wait(0.5)
    assert(canvas.settings.panel:IsVisible(), "they went as the map was made larger")
    canvas.settings:Toggle()
end
