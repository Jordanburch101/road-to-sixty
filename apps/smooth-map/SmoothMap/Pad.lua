local _, ns = ...

-- The map with a controller, as the game's Gamepad UI has it (which a
-- handheld has from the start):
--
--   left stick     moves the game's cursor; pushed on at an edge, the map
--   right stick    zooms, on what the wheel is set to go in on
--   A              presses what is under the cursor, ours or the game's, or
--                  goes to the zone there
--   X              closes what of ours is open, or goes out a step
--   left stick in  puts the map pin there, or takes it away
--   B, the D-pad and the rest are the game's, as on its own map
--
-- All of it is read, or hooked, never bound or taken over: the game makes
-- its bindings anew with each change of the map, and closing that hands its
-- cursor back, which it lets only its own code do. Whatever of its map's an
-- addon had written to would be in that. So:
--   its cursor (SoftCursor) is only looked at, and put back in its place
--     where the map beneath changed by our asking: the game takes it to the
--     middle each time. Ours is drawn over it, as that lies under our map
--   its A and X change the flat map before our hooks are told. So that A
--     finds the zone that is really under the cursor, the flat map is slid
--     there for as long (Pointing.lua); X's change is put right after
--   the game's tooltip is left to the game: ours have one of their own here
--     (ns.Tip), and no window of ours goes on Escape's list
--
-- The mouse goes on working meanwhile: whichever of the two was moved last
-- is the pointer (ns.Cursor, ns.Over).

local Pad = { tilt = 0, goX = 0, goY = 0 }
ns.Pad = Pad

local EVERY = 0.05              -- seconds between looks at what is under the cursor
local EDGE = 20                 -- from an edge, where the game doesn't say
local REACH = 6                 -- so far beside a small icon it still counts
local STIR = 3                  -- by less than this the mouse hasn't been moved
local AWAY = -1e6               -- a pointer that is nowhere

local world, container, canvas
local over, under = {}, {}      -- frames with what can be pointed at in them: over the game's pins, and under those
local windows = {}              -- and windows of ours beside the map's
local at = {}                   -- x, y: its cursor, as GetCursorPosition gives the mouse's
local mouse = {}                -- where the mouse was last, and moved: it is the pointer
local on, back, wait, hovered, covered = false, false, 0, nil, false
local pointer, tip
local press                     -- { frame, stays, undo }: A is pressed, between the game's two halves of it (Before, After)

local abs, max, min = math.abs, math.max, math.min

-- Whether the game's Gamepad UI is on.
function Pad:In()
    return InputUtil ~= nil and InputUtil.IsGamepadUIEnabled ~= nil and InputUtil.IsGamepadUIEnabled() == true
end

-- Whether the painted map is to show, wherever there is a place for it.
function ns.On() return ns.db.on and (ns.db.pad or not Pad:In()) end

-- Its cursor is the pointer on our map now.
function Pad:Holds() return on and at.x ~= nil and not mouse.moved end

-- The pointer, whichever that is, as GetCursorPosition gives it.
function ns.Cursor()
    if Pad:Holds() then return at.x, at.y end
    -- (it is in the quest log or a menu, and the mouse lies wherever it was left)
    if on and not mouse.moved then return AWAY, AWAY end
    return GetCursorPosition()
end

local function Inside(frame, x, y, more)
    local left, bottom, w, h = frame:GetRect()
    if not left then return false end
    local s = frame:GetEffectiveScale()
    local l, r, t, b = frame:GetHitRectInsets()
    x, y, more = x / s, y / s, (more or 0) / s
    return x >= left + l - more and x <= left + w - r + more and y >= bottom + b - more and y <= bottom + h - t + more
end

function ns.Over(frame)
    if Pad:Holds() then return frame:IsVisible() and Inside(frame, at.x, at.y) end
    return not (on and not mouse.moved) and frame:IsMouseOver()
end

-- The tooltip for what is ours.
function ns.Tip()
    if not Pad:In() then return GameTooltip end
    if not tip then tip = CreateFrame("GameTooltip", "SmoothMapTooltip", UIParent, "GameTooltipTemplate") end
    return tip
end

-- The mouse was used, without having been moved.
function Pad:Mouse() if on then mouse.moved = true end end

-- What is under it ------------------------------------------------------------------

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

local found, height
local function Search(frame, x, y, more, least)
    if not frame:IsVisible() then return end
    -- (what is in a window is never under it)
    local layer = max(least or 1, STRATA[frame:GetFrameStrata()] or 3)
    if frame:IsMouseMotionEnabled() and Inside(frame, x, y, more) then
        local high = layer * 100000 + frame:GetFrameLevel()
        if not found or high >= height then found, height = frame, high end
    end
    for _, child in ipairs({ frame:GetChildren() }) do Search(child, x, y, more, layer) end
end
local function Topmost(list, more, others)
    found = nil
    for _, frame in ipairs(list) do Search(frame, at.x, at.y, more) end
    for _, frame in ipairs(others or {}) do Search(frame, at.x, at.y, more) end
    return found
end

local function Is(frame, kind) return frame:IsObjectType(kind) end
local function Pressed(frame) return frame.PadPress ~= nil or Is(frame, "Button") or Is(frame, "Slider") end

-- The markers of the game's map its cursor is on: not those as large as the map, whose middle that may be.
local function OnPin()
    for _, pin in ipairs(world.currentPoIPins or {}) do
        if ns.Markers:Small(pin) then return true end
    end
    return false
end

local function Enter(frame)
    if frame == hovered then return end
    local was = hovered
    hovered = frame
    if was then
        if was.UnlockHighlight then was:UnlockHighlight() end
        local leave = was:GetScript("OnLeave")
        if leave then ns.Part("a tooltip", leave, was, false) end
    end
    if frame then
        if frame.LockHighlight then frame:LockHighlight() end
        local enter = frame:GetScript("OnEnter")
        if enter then ns.Part("a tooltip", enter, frame, false) end
    end
end

local function Look()
    local ours = Topmost(over, 0, windows)
    covered = ours ~= nil and ours:IsMouseClickEnabled()
    -- (a click there would be for the marker under it too)
    ns.Markers:Dodge(covered and world.currentPoIPins or nil)
    if not ours and not OnPin() then ours = Topmost(under, REACH) end
    Enter(ours)
end

-- It is on something of ours that lies over the map: the bar, the settings.
function Pad:Covers() return self:Holds() and covered end

-- It is on the map itself, with nothing on it there.
function Pad:Free() return self:Holds() and not covered and not hovered and not OnPin() and ns.Over(canvas) end

local function Press(frame)
    if frame.PadPress then
        frame:PadPress()
    elseif Is(frame, "Slider") then
        local low, high = frame:GetMinMaxValues()
        local left, _, w = frame:GetRect()
        if left and w > 0 then frame:SetValue(low + (high - low) * max(0, min(1, (at.x / frame:GetEffectiveScale() - left) / w))) end
    elseif frame:IsEnabled() then
        frame:Click("LeftButton")
    end
end

-- Its cursor ------------------------------------------------------------------------

local function Put(x, y)
    if not (x and SoftCursor and SoftCursor:IsShown()) then return end
    local s = SoftCursor:GetEffectiveScale()
    SoftCursor:ClearAllPoints()
    SoftCursor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / s, y / s)
    at.x, at.y = x, y
end

-- The map beneath has changed by our asking: it is in the middle now, and goes back.
function Pad:Stay()
    if on and at.x then
        back = true
        Put(at.x, at.y)
    end
end

-- The view goes to another place, and it to the middle, as on the game's own.
local function Middle()
    local left, bottom, w, h = canvas:GetRect()
    local s = canvas:GetEffectiveScale()
    if left then Put((left + w / 2) * s, (bottom + h / 2) * s) end
end

local function Leave()
    on, back, covered, at.x, at.y, mouse.moved = false, false, false, nil, nil, nil
    Pad.tilt, Pad.goX, Pad.goY = 0, 0, 0
    Enter(nil)
    ns.Markers:Dodge(nil)
    pointer:Hide()
    if tip then tip:Hide() end
end

-- Once a frame, before the view is moved. tilt: how far the right stick is pushed, -1 to 1; goX, goY: how far the map is pushed on,
-- in the screen's units a second, right and down.
function Pad:Step(elapsed)
    self.tilt, self.goX, self.goY, self.asked = 0, 0, 0, false
    -- (the game never got to the second half)
    if press then
        local undo = press.undo
        press = nil
        if undo then undo() end
        ns.Map:Settle()
    end
    if not self:In() then
        if on then Leave() end
        return
    end
    on = true
    local mx, my = GetCursorPosition()
    if not mouse.x then mouse.x, mouse.y = mx, my end
    local soft = SoftCursor
    if not (soft and soft:IsShown() and world:IsMapFocused() and soft:GetCenter()) then
        if at.x then
            Leave()
            on = true
        end
        if abs(mx - mouse.x) + abs(my - mouse.y) > STIR then mouse.x, mouse.y, mouse.moved = mx, my, true end
        return
    end
    local s = soft:GetEffectiveScale()
    if back and at.x then
        Put(at.x, at.y)
    else
        local x, y = soft:GetCenter()
        at.x, at.y = x * s, y * s
    end
    back = false
    local vx, vy, zoom = soft.speedX or 0, soft.speedY or 0, container.gamepadZoom or 0
    if vx ~= 0 or vy ~= 0 or zoom ~= 0 then
        mouse.x, mouse.y, mouse.moved = mx, my, false
    elseif abs(mx - mouse.x) + abs(my - mouse.y) > STIR then
        mouse.x, mouse.y, mouse.moved = mx, my, true
    end
    pointer:SetShown(not mouse.moved)
    if mouse.moved then
        if hovered then Enter(nil) end
        return
    end
    pointer:ClearAllPoints()
    local own = pointer:GetEffectiveScale()
    pointer:SetPoint("CENTER", UIParent, "BOTTOMLEFT", at.x / own, at.y / own)

    wait = wait - elapsed
    if wait <= 0 then
        wait = EVERY
        self.pin = C_Map.GetUserWaypoint()
        Look()
    end
    if zoom ~= 0 then
        local full = container.gamepadZoomSpeed
        self.tilt = max(-1, min(1, zoom / (full and full > 0 and full or abs(zoom))))
        -- (over our notes it reads on in them, and over the settings it does nothing)
        if ns.WhatsNew:Scroll(self.tilt * elapsed) or covered and not ns.Over(ns.Bar.frame) then self.tilt = 0 end
    end
    local left, bottom, w, h = container:GetRect()
    if not left or covered and not ns.Over(ns.Bar.frame) then return end
    local c = container:GetEffectiveScale()
    local edge = (container.edgePanDistance or EDGE) * c
    left, bottom, w, h = left * c, bottom * c, w * c, h * c
    if at.x <= left + edge and vx < 0 or at.x >= left + w - edge and vx > 0 then self.goX = vx * s end
    -- (our bar is along its lower edge, and is to be got at: there only its very end)
    if at.y >= bottom + h - edge and vy > 0 or at.y <= bottom + min(edge, 4 * c) and vy < 0 then self.goY = -vy * s end
end

-- What its buttons do ---------------------------------------------------------------

local shown                     -- the map beneath, before a press

-- True while the game changes the flat map for a press: what is to come of that is said after.
function Pad:Busy() return press ~= nil end

-- After the game has taken its A: the pins under it have been clicked, and the zone is still to be looked up.
local function Before()
    if not (ns.Map:Painted() and Pad:Holds()) then return end
    Look()
    local pin = not covered and OnPin()
    shown = world:GetMapID()
    press = { frame = hovered and Pressed(hovered) and hovered or nil, stays = covered or pin }
    press.undo = ns.Pointing:Aim(at.x, at.y, press.frame ~= nil or press.stays)
end
local function After()
    if not Pad:Busy() then return end
    local p = press
    press = nil
    if p.undo then p.undo() end
    if p.frame or p.stays then
        ns.Map:Back(shown)
        if p.frame then Press(p.frame) end
        ns.Map:Settle()
        Pad:Stay()
    else
        local went = ns.Map:Enter(shown)
        ns.Map:Settle()
        if went then Middle() else Pad:Stay() end
    end
end

-- After its X: the flat map has gone to the one that holds it.
local function Out()
    if not (ns.Map:Painted() and Pad:Holds() and shown) then return end
    if ns.WhatsNew:Close() or ns.Settings:Open() or ns.Bar.day:IsShown() then
        ns.Settings:Close()
        ns.Bar.day:Hide()
        ns.Map:Back(shown, true)
        Pad:Stay()
    else
        ns.Map:Leave(shown)
        Middle()
    end
end

-- For the X: which map it was on, as of the last frame.
function Pad:Stepped() if on and not self:Busy() then shown = world:GetMapID() end end

-- map: the game's window; above: frames over its pins; below: frames under them.
function Pad:Create(map, painted, above, below)
    world, container, canvas, over, under = map, map.ScrollContainer, painted, above, below
    pointer = CreateFrame("Frame", nil, ns.Bar.frame)
    pointer:SetSize(35, 35)
    pointer:SetFrameStrata("FULLSCREEN_DIALOG")
    pointer:SetFixedFrameStrata(true)
    pointer:EnableMouse(false)
    pointer:Hide()
    -- (the game's own sign for it, where a patch leaves it that)
    for i, size in ipairs({ 35, 30 }) do
        local art = pointer:CreateTexture(nil, "OVERLAY", nil, i)
        art:SetSize(size, size)
        art:SetPoint("CENTER")
        if C_Texture.GetAtlasInfo("gamepad-reticletargeting-indicator-x1") then
            art:SetAtlas("gamepad-reticletargeting-indicator-x1")
        else
            art:SetTexture("Interface\\CURSOR\\Crosshairs")
        end
        if i == 1 then art:SetVertexColor(0, 0, 0) end
    end
    self.pointer = pointer
    if type(map.ClickHoveredPins) ~= "function" or type(map.NavigateToGamepadCursor) ~= "function" then return end
    hooksecurefunc(map, "ClickHoveredPins", Before)
    hooksecurefunc(map, "NavigateToGamepadCursor", After)
    hooksecurefunc(map, "NavigateToParentMap", Out)
    -- (how a press of the stick is told from any other pin set or taken away: Pointing.lua)
    hooksecurefunc(map, "GetNormalizedGamepadCursorPosition", function() self.asked = true end)
    canvas:HookScript("OnHide", function()
        if not on then return end
        Leave()
        for _, frame in ipairs(windows) do frame:Hide() end
    end)
end

-- One more window of ours it is to work.
function Pad:Has(frame)
    windows[#windows + 1] = frame
end

-- What the cursor keeps to, while the map is open.
function Pad:Room() return container and container:IsVisible() and container or nil end

-- For the test.
function Pad:At() return at.x, at.y, hovered, covered end

local events = CreateFrame("Frame")
-- (a client without it has no such interface)
pcall(events.RegisterEvent, events, "INPUT_DEVICE_INTERFACE_TRANSITION")
-- (and what the game keeps us from doing is for /sm report: with a controller it may come up later than what led to it)
events:RegisterEvent("ADDON_ACTION_BLOCKED")
events:RegisterEvent("ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", function(_, event, addon, what)
    if event == "INPUT_DEVICE_INTERFACE_TRANSITION" then
        -- (once the game is through with the change: it tells of it in the middle)
        C_Timer.After(0, function() ns.Map:Switch() end)
    elseif addon == "SmoothMap" then
        ns.broken["blocked by the game"] = ns.broken["blocked by the game"] or tostring(what) .. (Pad:In() and ", with a controller" or "")
    end
end)
