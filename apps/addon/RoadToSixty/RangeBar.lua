local _, ns = ...

-- The range buttons on the journey map's bottom bar (Range.lua, #66 and
-- #70): the mode (All time, Sessions, Levels or Dates) and, for any but all
-- time, From and To, each a menu of the journey's entries, newest first.
-- Any change opens the map again on it. In a file of its own, as Map.lua is
-- near Lua's limit of locals.
--
--   RangeBar:Create(parent, CreateButton, onChange)  the bar: a frame as
--                       wide as the buttons shown, for what follows to anchor to
--   RangeBar:Update()   the buttons' text, and From and To shown or not
--   RangeBar.Window(first, last, canScroll)  the indices a From or To menu
--                       lists: the newest SCROLL_CAP where it scrolls, else
--                       the newest MENU_CAP

local RangeBar = {}
ns.RangeBar = RangeBar

local GAP = 4
local MODE_WIDTH, END_WIDTH = 104, 130
local MENU_HEIGHT = 400     -- a longer menu scrolls, on clients that can
-- Without scroll mode a menu lists only the newest entries, so older ones
-- can't be picked there; a client like that would need the menu paged.
RangeBar.MENU_CAP = 30
-- A scrolling menu still makes every entry it lists, so it stops at the
-- newest 1000: years of daily play, and no hitch from a friend's journey
-- with thousands of sessions.
RangeBar.SCROLL_CAP = 1000

local bar, modeButton
local ends = {}             -- "from" / "to" -> its button
local changed               -- the map's callback after a change

local function Change(fn)
    fn()
    RangeBar:Update()
    changed()
end

local function HasMenu()
    return MenuUtil and MenuUtil.CreateContextMenu
end

local function ModeClick(self)
    local modes = ns.Range.MODES
    if HasMenu() then
        MenuUtil.CreateContextMenu(self, function(_, root)
            for _, mode in ipairs(modes) do
                root:CreateRadio(mode[2], function() return ns.Range.key == mode[1] end,
                    function() Change(function() ns.Range:Set(mode[1]) end) end)
            end
        end)
        return
    end
    -- Without the menu, each click the next mode.
    for k, mode in ipairs(modes) do
        if mode[1] == ns.Range.key then
            Change(function() ns.Range:Set(modes[k % #modes + 1][1]) end)
            return
        end
    end
end

function RangeBar.Window(first, last, canScroll)
    local cap = canScroll and RangeBar.SCROLL_CAP or RangeBar.MENU_CAP
    return math.max(first, last - cap + 1), last
end

-- From lists only entries up to To, and To only those from From, so the
-- range never runs backwards.
local function EndClick(self, which)
    local list = ns.Range:Entries()
    if #list == 0 then return end
    local first, last = 1, #list
    if which == "from" then last = ns.Range:EndIndex("to") else first = ns.Range:EndIndex("from") end
    if HasMenu() then
        MenuUtil.CreateContextMenu(self, function(_, root)
            if root.SetScrollMode then root:SetScrollMode(MENU_HEIGHT) end
            local from, to = RangeBar.Window(first, last, root.SetScrollMode ~= nil)
            for i = to, from, -1 do
                root:CreateRadio(list[i][3], function() return ns.Range:EndIndex(which) == i end,
                    function() Change(function() ns.Range:SetEnd(which, i) end) end)
            end
        end)
        return
    end
    -- Without the menu, each click steps one entry back, wrapping round to
    -- the newest. Every client the toc lists has the menu, so this is only
    -- a fallback.
    local i = ns.Range:EndIndex(which) - 1
    Change(function() ns.Range:SetEnd(which, i >= first and i or last) end)
end

function RangeBar:Create(parent, CreateButton, onChange)
    changed = onChange
    bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(MODE_WIDTH, 1)
    modeButton = CreateButton(MODE_WIDTH, "", ModeClick)
    modeButton:SetPoint("LEFT", bar, "LEFT")
    ends.from = CreateButton(END_WIDTH, "", function(self) EndClick(self, "from") end)
    ends.from:SetPoint("LEFT", modeButton, "RIGHT", GAP, 0)
    ends.to = CreateButton(END_WIDTH, "", function(self) EndClick(self, "to") end)
    ends.to:SetPoint("LEFT", ends.from, "RIGHT", GAP, 0)
    self:Update()
    return bar
end

function RangeBar:Update()
    if not bar then return end
    modeButton:SetText(ns.Range:ModeLabel())
    local list, stretch = ns.Range:Entries(), ns.Range.key ~= "all"
    for which, button in pairs(ends) do
        button:SetShown(stretch)
        -- Greyed out with nothing to pick, rather than a click that does nothing.
        button:SetEnabled(#list > 0)
        local entry = list[ns.Range:EndIndex(which)]
        button:SetText((which == "from" and "From: " or "To: ") .. (entry and entry[4] or "none"))
    end
    bar:SetWidth(stretch and MODE_WIDTH + 2 * (GAP + END_WIDTH) or MODE_WIDTH)
end
