local _, ns = ...

-- The map's window: dragged by its title, made larger or smaller by its
-- sides and lower corners, to any shape, and without the black the game
-- lays over the rest of the screen when it is maximised. Each of its two
-- sizes, the small and the maximised, keeps a place and a size of its own;
-- one never touched stays the game's.
--
-- SmoothMapDB.rects = { small = { x, y, w, h }, large = the same }: from the
-- screen's top left to the window's, right and down, in the interface's
-- units; w is without the quest log beside the map.
--
-- The game goes on setting both, each time it is opened, toggled or another
-- window comes up, so ours are put back after it, by hooks. Of the window
-- only its frame's own methods are called, never the map's code: that would
-- taint it. Where another addon does all this (Leatrix Maps), it is left to
-- that one, and nothing here touches the window.

local Window = {}
ns.Window = Window

local OTHERS = { Leatrix_Maps = "Leatrix Maps", ClassicUIForever = "Classic UI Forever", Mapster = "Mapster", BlizzMove = "BlizzMove" }
local SMALL_W, SMALL_H, LOG, HEAD = 702, 534, 333, 67   -- the game's: the small window, the quest log's width, and what is over the map
local LEAST_W, LEAST_H = 460, 340
local KEEPS = 80                -- how much of the title stays on the screen, whatever way it is dragged
local EDGE, CORNER = 7, 20      -- how wide the sides are to the mouse, and the lower corners
local GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"

local world
local handles = {}              -- what is dragged: the title, the sides, the corners
local drag                      -- { how, cursor's x, y, the rect it began with }
local busy = false              -- the window is being set by this file

-- The game keeps some places from addons in combat: a number that can be worked with, or nil.
local function Known(v)
    if issecretvalue and issecretvalue(v) then return end
    return v
end

local function Mode() return world:IsMaximized() and "large" or "small" end
local function Beside() return not world:IsMaximized() and world.QuestLog and world.QuestLog:IsShown() and LOG or 0 end
local function Free() return not (InCombatLockdown() and world:IsProtected()) end

-- A frame of ours that is to lie over the map with all its markers: a window by itself, only standing on the map. As a part of the
-- map it lay under other addons' icons in the game, in a layer over theirs and at a higher level too: the game draws its map window
-- as one picture. (Under what is new, a dialog as well, which is opened from the settings.)
-- on: the frame it stands on, whose units its own are times `scale`, which Window.Size sets.
function Window.Float(frame, on)
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(30)
    ns.Pad:Has(frame)
    frame:HookScript("OnShow", function() Window.Size(frame, on) end)
end
function Window.Size(frame, on, scale)
    frame:SetScale(on:GetEffectiveScale() / UIParent:GetEffectiveScale() * (scale or 1))
end

function Window:Active()
    return world ~= nil and not self.other and ns.On() and ns.db.window
end

-- A rect that fits the screen, with its title in reach.
local function Fitted(r)
    local wide, high = UIParent:GetSize()
    r[3], r[4] = math.max(LEAST_W, math.min(r[3], wide)), math.max(LEAST_H, math.min(r[4], high))
    r[1] = math.max(KEEPS - r[3], math.min(r[1], wide - KEEPS))
    r[2] = math.max(0, math.min(r[2], high - 24))
    return r
end

local function Put(r)
    if not Free() then return end
    busy = true
    local scale = Known(world:GetScale()) or 1
    world:SetSize(r[3] + Beside(), r[4])
    world:ClearAllPoints()
    world:SetPoint("TOPLEFT", UIParent, "TOPLEFT", r[1] / scale, -r[2] / scale)
    busy = false
end

-- As the game itself would have it.
local function Own()
    local wide, high = UIParent:GetSize()
    if world:IsMaximized() then
        local all = (high - HEAD) * SMALL_W / (SMALL_H - HEAD)
        local w = math.min(wide - 30, all)
        local h = (high - HEAD) * w / all + HEAD
        return { (wide - w) / 2, 0, math.floor(w), math.floor(h) }
    end
    return { 16, 116, SMALL_W, SMALL_H }
end

-- What it is now.
local function Now()
    local saved = ns.db.rects[Mode()]
    if saved then return { saved[1], saved[2], saved[3], saved[4] } end
    local left, top, w, h, high = Known(world:GetLeft()), Known(world:GetTop()), Known(world:GetWidth()), Known(world:GetHeight()), Known(UIParent:GetTop())
    local scale = Known(world:GetScale())
    if not (left and top and w and h and high and scale) then return Own() end
    return { left * scale, high - top * scale, w - Beside(), h }
end

-- After the game has set the window.
local function Again()
    if busy or not Window:Active() then return end
    local r = ns.db.rects[Mode()]
    if r then Put(Fitted({ r[1], r[2], r[3], r[4] })) end
end

-- The black round the maximised map: the frame stays, as the game shows and hides it, but unseen.
local function Dark()
    local black = world.BlackoutFrame
    if not black or Window.other then return end
    local off = Window:Active() and true or false
    if Window.lit == off or off == false and Window.lit == nil then return end
    Window.lit = off
    black:SetAlpha(off and 0 or 1)
    black:EnableMouse(not off)
end

-- Dragging ------------------------------------------------------------------------------

local function Cursor()
    local x, y = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    return x / s, y / s
end

local function Set()
    local x, y = Cursor()
    local right, down, from, how = x - drag.x, drag.y - y, drag.from, drag.how
    if right == drag.right and down == drag.down then return end
    drag.right, drag.down = right, down
    local r = { from[1], from[2], from[3], from[4] }
    if how == "move" then
        r[1], r[2] = from[1] + right, from[2] + down
    else
        local wide, high = UIParent:GetSize()
        if how:find("right") then r[3] = math.max(LEAST_W, math.min(from[3] + right, wide - math.max(0, from[1]) - Beside())) end
        if how:find("bottom") then r[4] = math.max(LEAST_H, math.min(from[4] + down, high - from[2])) end
        if how:find("left") then
            -- (its right side stays where it is)
            r[3] = math.max(LEAST_W, math.min(from[3] - right, from[3] + from[1]))
            r[1] = from[1] + from[3] - r[3]
        end
    end
    ns.db.rects[drag.mode] = Fitted(r)
    Put(r)
end

local function Drop(hidden)
    if not drag then return end
    if hidden ~= true and Window:Active() and Free() then Set() end     -- (as far as it was dragged since the last frame)
    drag = nil
    -- (the map is told of its last size after this, a frame or two on)
    C_Timer.After(0.15, function() Window.sizing = drag ~= nil and drag.how ~= "move" end)
    for _, h in ipairs(handles) do
        h:SetScript("OnUpdate", nil)
        if h.light then h.light:SetShown(h:IsMouseOver()) end
    end
end

local function Follow()
    if not IsMouseButtonDown("LeftButton") or not Window:Active() or not Free() then return Drop() end
    Set()
end

local function Grab(self, button)
    if button ~= "LeftButton" or drag or not Window:Active() or not Free() then return end
    local x, y = Cursor()
    drag = { how = self.how, x = x, y = y, right = 0, down = 0, from = Now(), mode = Mode() }
    Window.sizing = self.how ~= "move"
    self:SetScript("OnUpdate", Follow)
end

local function Handle(how, parent)
    local h = CreateFrame("Frame", nil, parent)
    h.how = how
    h:EnableMouse(true)
    h:SetScript("OnMouseDown", Grab)
    h:SetScript("OnMouseUp", Drop)
    h:SetScript("OnHide", function() Drop(true) end)
    handles[#handles + 1] = h
    handles[how] = h
    if how ~= "move" then
        h:SetScript("OnEnter", function() h.light:Show() end)
        h:SetScript("OnLeave", function() if not drag then h.light:Hide() end end)
    end
    return h
end

local function CreateHandles()
    local border = world.BorderFrame
    local level = 512           -- (over the border's own art and title, which are at 500 and 510)
    -- (over the title's text, short of the picture at its left and the buttons at its right)
    local move = Handle("move", border)
    move:SetPoint("TOPLEFT", border, "TOPLEFT", 62, 0)
    move:SetPoint("BOTTOMRIGHT", border, "TOPRIGHT", -56, -22)
    move:SetFrameLevel(level)
    for how, at in pairs({
        left = { "TOPLEFT", 0, -HEAD, "BOTTOMRIGHT", "BOTTOMLEFT", EDGE, CORNER },
        right = { "TOPRIGHT", 0, -HEAD, "BOTTOMLEFT", "BOTTOMRIGHT", -EDGE, CORNER },
        bottom = { "BOTTOMLEFT", CORNER, 0, "TOPRIGHT", "BOTTOMRIGHT", -CORNER, EDGE },
    }) do
        local h = Handle(how, border)
        h:SetPoint(at[1], border, at[1], at[2], at[3])
        h:SetPoint(at[4], border, at[5], at[6], at[7])
        h:SetFrameLevel(level)
        h.light = h:CreateTexture(nil, "OVERLAY")
        h.light:SetAllPoints()
        h.light:SetColorTexture(1, 0.82, 0.3, 0.35)
        h.light:Hide()
    end
    for how, at in pairs({ bottomleft = "BOTTOMLEFT", bottomright = "BOTTOMRIGHT" }) do
        local h = Handle(how, border)
        h:SetSize(CORNER, CORNER)
        h:SetPoint(at, border, at)
        h:SetFrameLevel(level + 1)
        local art = h:CreateTexture(nil, "ARTWORK")
        art:SetSize(16, 16)
        art:SetPoint(at, how == "bottomleft" and 3 or -3, 3)
        art:SetTexture(GRIP .. "Up")
        h.art = art
        h.light = h:CreateTexture(nil, "OVERLAY")
        h.light:SetAllPoints(art)
        h.light:SetTexture(GRIP .. "Highlight")
        h.light:SetBlendMode("ADD")
        h.light:Hide()
        if how == "bottomleft" then
            art:SetTexCoord(1, 0, 0, 1)
            h.light:SetTexCoord(1, 0, 0, 1)
        end
    end
end

-- All of it -----------------------------------------------------------------------------

-- As the settings have it now.
function Window:Refresh()
    if not world or self.other then return end
    local on = self:Active()
    -- (the flat map, as in a dungeon, is only fitted to the window as it is set: that can be moved, but not sized)
    for _, h in ipairs(handles) do h:SetShown(on and (h.how == "move" or ns.Map:Painted())) end
    -- (the game's own button for the quest log is in that corner while there is no log: it keeps it)
    local button = world.SidePanelToggle
    if button and button:IsShown() and Beside() == 0 then handles.bottomright:Hide() end
    Dark()
    if on then
        self.held = true
        Again()
    elseif self.held then
        self.held = nil
        Put(Own())
    end
end

-- The game's own places and sizes again.
function Window:Reset()
    ns.db.rects = {}
    if world and self:Active() then Put(Own()) end
end

function Window:Start(frame)
    for addon, name in pairs(OTHERS) do
        if C_AddOns.IsAddOnLoaded(addon) then self.other = name end
    end
    -- (that keeps its window in both maps, so that it stays where it is as one gives way to the other)
    if ns.OpenMap:Has() then self.other = "OpenMap" end
    if self.other then return end
    world = frame
    CreateHandles()
    local function After() self:Refresh() end
    -- (before the game works out the flat map's scale, and after)
    hooksecurefunc(world, "SetQuestLogPanelShown", Again)
    hooksecurefunc(world, "SynchronizeDisplayState", After)
    -- (another window that comes up beside it moves it)
    hooksecurefunc(world, "SetPoint", Again)
    world:HookScript("OnShow", After)
    -- (the quest log's paper is only as long as the game's own window needs)
    if QuestScrollFrame and QuestScrollFrame.ResizeBackground and QuestScrollFrame.Background then
        hooksecurefunc(QuestScrollFrame, "ResizeBackground", function(log)
            local high, paper = Known(log:GetHeight()), Known(log.Background:GetHeight())
            if high and paper and high > paper + 1 and self:Active() then log.Background:SetHeight(high) end
        end)
    end
    self:Refresh()
end
