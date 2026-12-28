-- seconds: 60
-- unstopped
-- The character and a companion on flight paths, on Smooth Map (with --addon for it and for Smooth Map Assets): the creature of the
-- flight master they left, also past another's, where the flight path is, the way it goes; the arrow again once they have landed.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, flyers, riders = frame.map, frame.flyers, frame.riders
    frame.models.off = true                     -- (our pictures: the simulator draws none of the game's models)
    local T, COS = 1600 / 3, math.cos(math.rad(35))
    local own, side = {}, "Alliance"
    UnitFactionGroup = function() return side, side end
    -- A companion, whom the simulator can't place: where own says.
    local best, spot = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    C_Map.GetBestMapForUnit = function(unit) return unit == "party1" and own.map or best(unit) end
    C_Map.GetPlayerMapPosition = function(id, unit) if unit == "party1" then return own.at end return spot(id, unit) end
    UnitOnTaxi = function(unit) return unit == "player" and World.flying or unit == "party1" and own.map ~= nil end
    local function Place(continent, p, far)
        local at = far / p.long * (p.n - 1) + 1
        local i = math.min(math.floor(at), p.n - 1)
        local x, y = p.x[i] + (p.x[i + 1] - p.x[i]) * (at - i), p.y[i] + (p.y[i + 1] - p.y[i]) * (at - i)
        local land = SmoothMapAssets.maps[continent]
        return (32 + land.dy + 6) * T - y, (32 + land.dx + 17) * T - x, x, y, math.atan2(p.y[i] - p.y[i + 1], p.x[i + 1] - p.x[i])
    end
    local function Path(n, kind, long)
        for _, p in ipairs(flyers.data.rotas[n]) do
            if p.kind == kind and p.seconds > long then return flyers.Read(p) end
        end
    end
    local function Off(a, b) return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi) end
    -- Flown for a few seconds, from so many yards along it.
    local function Fly(n, kind, from, look, on)
        local p = assert(Path(n, kind, 60), "no path for a " .. kind)
        local continent = p.x[1] < 55 * T and 1 or 0
        side = (kind == "wyvern" or kind == "bat") and "Horde" or "Alliance"
        World.flying = true
        local began, wx, wy, x, y, yaw = GetTime(), nil, nil, nil, nil, nil
        while GetTime() - began < 4 do
            wx, wy, x, y, yaw = Place(continent, p, from + (GetTime() - began) * 32)
            World.Stand(continent, wx, wy, yaw - math.pi / 2)
            if look then map:Look(x / (T / 512), y * COS / (T / 512), look) look = nil end
            Drive.Wait(0.02)
        end
        local r = riders.all.player
        assert(r and r.on and r.art:IsShown() and not map.arrow:IsShown(), "the arrow still shows, for a " .. kind .. (r and tostring(r.on) or " none"))
        local off = math.sqrt((r.x - x) ^ 2 + (r.y - y) ^ 2)
        assert(r.kind == (on or kind) and r.sure, "on a " .. tostring(r.kind) .. ", not a " .. (on or kind))
        assert(off < 12, kind .. " is " .. off .. " yards off")
        assert(Off(r.yaw, yaw) < 0.35, ("%s looks %.2f away from its way, from %d yards on"):format(kind, Off(r.yaw, yaw), from))
        World.flying = false
        Drive.Wait(0.5)
        assert(not r.on and map.arrow:IsShown(), "still in the air")
    end
    for _, kind in ipairs({ "gryphon", "bat", "hippogryph", "wyvern" }) do
        local n = 1
        if not Path(1, kind, 60) then n = 2 end
        Fly(n, kind, 0, 1)            -- as it leaves
        Fly(n, kind, 900, 1)          -- seen first in the air
    end
    -- Taken with the map closed, and gone on past another flight master, whose creature is another.
    Drive.Slash("/sm")
    local p = Path(2, "bat", 60)
    local wx, wy = Place(0, p, 0)
    World.Stand(0, wx, wy)
    TakeTaxiNode(1)
    assert(SmoothMapDB.taxi, "the flight wasn't noted")
    Drive.Slash("/sm")
    Fly(1, "wyvern", 900, 1, "bat")
end
