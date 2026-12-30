-- seconds: 70
-- unstopped
-- Smooth Map with a controller, what `gamepad` leaves out (--addon for it and its assets): the game's own pins under the cursor and under
-- our bar, a fight, going along with the character, the news after an update, B, and what it costs a frame.
SetCVar("GamePadEnable", "1")
A_Admin.SetUsingGamepad(true)
local P = { clicks = 0, enters = 0, blocked = {} }
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, addon, what) P.blocked[#P.blocked + 1] = ("%s %s %s"):format(event, tostring(addon), tostring(what)) end)
return function(Drive, World)
    local wait = Drive.Wait
    local Drive = setmetatable({ Wait = function(seconds) for _ = 1, 5 do wait(0) end wait(seconds) end }, { __index = Drive })
    for _, t in ipairs(P.blocked) do Testbed.Say("note", "before the map: " .. t) end
    P.blocked = {}
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local world, canvas = WorldMapFrame, SmoothMapCanvas
    local map, relief, pad = canvas.map, canvas.relief, canvas.pad
    local function Near(a, b, by) return math.abs(a - b) <= by end
    local function Put(x, y)
        local s = SoftCursor:GetEffectiveScale()
        SoftCursor:ClearAllPoints()
        SoftCursor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
        Drive.Wait(0.2)
    end
    local function On(frame)
        local x, y = frame:GetCenter()
        Put(x * frame:GetEffectiveScale(), y * frame:GetEffectiveScale())
    end
    world:FocusMap()
    Drive.Wait(0.3)
    local gx, gy = relief:ToPicture(0, -9464, 62)

    -- A pin of the game's: it takes the button, and neither the map beneath nor the view moves.
    map:Look(gx, gy, 0.1)
    Drive.Wait(1.5)
    assert(world:GetMapID() == 1429, "Elwynn isn't beneath")
    -- (of a kind that can be made without what the game would give it; as large as a quest's: of one drawn at another size the game
    -- takes the place for another, on its own map too)
    local function Pin(u, v)
        local pin = world:AcquirePin("CorpsePinTemplate")
        pin.OnClick = function() P.clicks = P.clicks + 1 end
        pin.OnMouseEnter = function() P.enters = P.enters + 1 end
        pin.OnMouseLeave, pin.OnEnter = function() end, function() end
        pin:SetScalingLimits(1, 1, 1)
        pin:SetSize(20, 20)
        pin:SetPosition(u, v)
        pin:ApplyCurrentScale()
        return pin
    end
    local pin = Pin(0.3, 0.6)
    Drive.Wait(0.3)
    On(pin)
    assert(P.enters > 0, "the game doesn't find its pin under the cursor")
    local x, y, z = map:Look()
    world:GamepadMapClick()
    Drive.Wait(1)
    local x2, y2, z2 = map:Look()
    assert(P.clicks == 1, "it wasn't clicked, or " .. P.clicks .. " times")
    assert(world:GetMapID() == 1429 and Near(x, x2, 1) and Near(y, y2, 1) and z == z2, "and the map went to " .. tostring(world:GetMapID()))
    -- One that lies under the bar isn't clicked with it.
    local fx, fy = canvas.bar.find:GetCenter()
    local s = canvas:GetEffectiveScale()
    local left, bottom, w, h = canvas:GetRect()
    map:Look(gx, gy, 0.6)
    -- (the place on the zone's map that lies there)
    local wantX, wantY, u, v = gx + (fx - left - w / 2) / 0.6, gy + (bottom + h / 2 - fy) / 0.6, 0.42, 0.65
    for _ = 1, 12 do
        local x0, y0 = canvas.markers:Spot(1429, u, v)
        local x1, y1 = canvas.markers:Spot(1429, u + 0.05, v)
        local _, y3 = canvas.markers:Spot(1429, u, v + 0.05)
        u, v = u + (wantX - x0) / (x1 - x0) * 0.04, v + (wantY - y0) / (y3 - y0) * 0.04
    end
    -- (made anew: the simulator's flat map can't be slid, so it was changed for the press and back)
    pin = Pin(u, v)
    local px, py = canvas.markers:Spot(1429, u, v)
    Drive.Wait(0.5)
    Testbed.Say("note", ("the pin under the bar is %.0f, %.0f off Find me"):format(px - wantX, py - wantY))
    On(canvas.bar.find)
    Drive.Wait(0.5)
    -- (out of its reach while it is on the bar, and there again after)
    local function Off()
        local ax, ay = pin:GetCenter()
        local ox, oy = map:OnScreen(px, py)
        return math.abs(ax * pin:GetEffectiveScale() - ox) + math.abs(ay * pin:GetEffectiveScale() - oy)
    end
    assert(Off() > 1000, "a pin under the bar is still in reach")
    Put((left + w / 2) * s, (bottom + h / 2) * s)
    Drive.Wait(0.3)
    assert(Off() < 6, "the pin doesn't come back")
    On(canvas.bar.find)
    Drive.Wait(0.3)
    P.clicks = 0
    world:GamepadMapClick()
    Drive.Wait(0.3)
    assert(P.clicks == 0, "a pin under the bar is clicked with it")

    -- In a fight the game's map can't be asked for: A and X still move ours, and nothing breaks.
    map:Look(gx, gy, 0.05)
    Drive.Wait(1.5)
    local fights = InCombatLockdown
    InCombatLockdown = function() return true end
    local wx, wy = relief:ToPicture(0, -10080, 1450)
    Put(map:OnScreen(wx, wy))
    world:GamepadMapClick()
    Drive.Wait(1.5)
    x, y, z = map:Look()
    assert(canvas:IsVisible() and z > 0.09, "in a fight A does nothing")
    Testbed.Say("note", ("in a fight A has %s beneath, over %s"):format(tostring(world:GetMapID()), tostring(map:Zone(x, y))))
    world:GamepadMapUp()
    Drive.Wait(1.5)
    assert(canvas:IsVisible() and select(3, map:Look()) < z * 0.8, "in a fight X does nothing")
    InCombatLockdown = fights
    Drive.Wait(1.5)

    -- Going along all the time, the stick zooms on the character wherever the cursor is, and stays with them.
    SmoothMapDB.follow = "always"
    map:Follow()
    map:FindMe()
    Drive.Wait(2)
    Put((left + 60) * s, (bottom + h - 60) * s)
    world:GamepadZoom(0, 1)
    Drive.Wait(0.5)
    world:GamepadZoom(0, 0)
    Drive.Wait(0.6)
    x, y = map:Look()
    assert(Near(x, gx, 10) and Near(y, gy, 10), "going along, the zoom leaves them")
    SmoothMapDB.follow = "off"
    map:Follow()

    -- What a frame of it costs, with the cursor on its way over the land, by the controller and by the mouse.
    local step = canvas:GetScript("OnUpdate")
    local function Costs(move)
        local all, n = 0, 0
        for i = 1, 60 do
            move(i)
            wait(0)
            local from = debugprofilestop()
            step(canvas, 0.016)
            all, n = all + debugprofilestop() - from, n + 1
        end
        return all / n
    end
    map:Look(gx, gy, 0.3)
    Drive.Wait(1)
    local by = SoftCursor:GetEffectiveScale()
    local pads = Costs(function(i)
        SoftCursor:ClearAllPoints()
        SoftCursor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", (left + 100 + i * 5) * s / by, (bottom + h / 2) * s / by)
    end)
    Drive.Move(canvas, 0.2, 0.5)
    Drive.Wait(0.3)
    local mice = Costs(function(i) Drive.Move(canvas, (100 + i * 5) / w, 0.5) end)
    Testbed.Say("note", ("a frame takes %.2f ms with the controller, %.2f with the mouse"):format(pads, mice))

    -- B closes the map, and what is open on it with that; the next time the cursor is there again.
    SoftCursor:SetSpeed(20, 0)
    Drive.Wait(0.1)
    SoftCursor:SetSpeed(0, 0)
    canvas.settings:Toggle()
    canvas.news:Open()
    Drive.Wait(0.3)
    local ok, why = pcall(world.GamepadBack, world)
    if not ok then Testbed.Say("note", "B: " .. tostring(why)) end
    Drive.Wait(0.3)
    if world:IsShown() then world:Hide() Drive.Wait(0.2) end
    assert(not canvas.settings:Open() and not SmoothMapWhatsNew:IsShown() and not pad.pointer:IsVisible(), "something stays")
    Drive.Slash("/sm")
    Drive.Wait(0.5)
    world:FocusMap()
    Drive.Wait(0.3)
    assert(canvas:IsVisible() and pad.pointer:IsVisible() and not SmoothMapWhatsNew:IsShown(), "opened again it has no cursor")
    for _, t in ipairs(P.blocked) do Testbed.Say("note", "blocked: " .. t) end
    assert(#P.blocked == 0, "something was blocked")
end
