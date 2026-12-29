local _, ns = ...

-- The settings: the cog on the bar under the map opens them over its right
-- side, in pages, so that they are readable in the small window too. What a
-- row does is said as the pointer is on it. Every change shows at once.
--
-- PAGES is all there is on them, in order. A row is one of
--   { head = text }
--   { check = key of ns.db, text, says }
--   { slider = key of ns.db, text, says }          0 to 1
--   { ways = true }                                where the map opens (Opening.lua)
--   { time = true }                                the hour

local Settings = {}
ns.Settings = Settings

local PAGES = {
    { "Map",
        { head = "When the map opens" },
        { ways = true },
        { check = "inside", "In a cave, close up on it", "Opened while you are in a cave, the map shows that cave from close by, whatever is chosen above." },
        { head = "While it is open" },
        { check = "back", "Go back to me when left alone", "After half a minute without a touch the map goes back to you, and follows you." },
        { check = "window", "Move and resize the window", "Drag the map by its title, and make it larger or smaller by its corner." },
    },
    { "Shown",
        { head = "Names" },
        { check = "names", "Lands and zones", "The names of continents, seas and zones." },
        { check = "towns", "Towns and places", "The names of towns, villages and small places." },
        { head = "Getting about" },
        { check = "fleet", "Boats, zeppelins and lifts", "They go as they do in the game, with where they stop and when they leave." },
        { check = "flights", "Flight masters", "Those you haven't learned yet look different." },
        { check = "doors", "Dungeons and raids", "Their entrances." },
        { head = "On the land" },
        { check = "glow", "Light up the zone I point at", "The zone under the pointer glows, and its name shows which levels it is for." },
        { check = "flyers", "Creatures and birds", "What flies over the land: gryphons, wind riders, birds, and the dragons." },
        { check = "hero", "My character, not an arrow", "Your character as they look, with their mount, where you are on the map." },
    },
    { "Look",
        { head = "Time of day" },
        { time = true },
        { head = "How strong" },
        { slider = "water", "Water", "Waves, surf and glitter on the sea and the lakes." },
        { slider = "mist", "Mist", "Mist over the low lands." },
        { slider = "clouds", "Clouds", "Light clouds and their shadows." },
        { slider = "whirl", "The Maelstrom", "The great whirl between the continents." },
        { slider = "lights", "Lights by night", "Lamps, windows and fires after dark." },
        { slider = "slopes", "Sun and moon on slopes", "How much the low sun and the moon light the slopes that face them." },
        { slider = "night", "How dark nights are", "At 0 it stays as bright as by day." },
    },
}
local TIMES = { { "Server time", "server", "The time of day where you play." }, { "Always at", "hour", "One hour, all the time." }, { "A day goes by", "cycle", "Morning to night, again and again." } }

local GOLD, PALE = { 1, 0.82, 0 }, { 0.92, 0.88, 0.8 }
local WIDE = 262                -- a page's rows
local panel
local parts = {}                -- each control's Refresh

local function Text(parent, font, text, colour)
    local s = parent:CreateFontString(nil, "ARTWORK", font)
    s:SetText(text)
    s:SetTextColor(unpack(colour))
    return s
end

-- What a row does, beside the panel while the pointer is on it.
local function Says(frame, title, says)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(panel, "ANCHOR_NONE")
        -- (to its right where there is no room at its left)
        local size = GameTooltip:GetEffectiveScale()
        local down = math.min(0, (self:GetTop() * self:GetEffectiveScale() - panel:GetTop() * panel:GetEffectiveScale()) / size)
        if panel:GetLeft() * panel:GetEffectiveScale() / size > 260 then
            GameTooltip:SetPoint("TOPRIGHT", panel, "TOPLEFT", -4, down)
        else
            GameTooltip:SetPoint("TOPLEFT", panel, "TOPRIGHT", 4, down)
        end
        GameTooltip:SetText(title, 1, 1, 1)
        GameTooltip:AddLine(says, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- A tick or a dot with its words, which count as it. wide: how far they go.
local function Tick(page, y, template, size, text, says, get, set, wide)
    local tick = CreateFrame("CheckButton", nil, page, template)
    tick:SetSize(size, size)
    tick:SetPoint("LEFT", page, "TOPLEFT", 11 - size / 2, y - 11)
    local words = Text(tick, "GameFontHighlightSmall", text, PALE)
    words:SetPoint("LEFT", page, "TOPLEFT", 26, y - 11)
    tick:SetHitRectInsets(0, -((wide or WIDE) - 11 - size / 2), 0, 0)
    tick:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        PlaySound(self:GetChecked() and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
        Settings:Refresh()
    end)
    Says(tick, text, says)
    parts[#parts + 1] = function() tick:SetChecked(get()) end
    return tick, words
end

local function Slider(page, y, high, step, text, says, get, set, describe)
    local slider = CreateFrame("Slider", nil, page, "MinimalSliderTemplate")
    slider:SetPoint("LEFT", page, "TOPLEFT", 134, y - 11)
    slider:SetSize(WIDE - 134 - 40, 18)
    slider:SetMinMaxValues(0, high)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    local words, much = Text(page, "GameFontHighlightSmall", text, PALE), Text(page, "GameFontHighlightSmall", "", GOLD)
    words:SetPoint("LEFT", page, "TOPLEFT", 2, y - 11)
    much:SetPoint("RIGHT", page, "TOPLEFT", WIDE, y - 11)
    slider:SetScript("OnValueChanged", function(_, value, byHand)
        if byHand then
            set(value)
            Settings:Refresh()
        end
        much:SetText(describe(value))
    end)
    Says(slider, text ~= "" and text or "Hour", says)
    -- (its name says it too, but isn't part of it: a click there would set it to nothing)
    if text ~= "" then
        local name = CreateFrame("Frame", nil, page)
        name:SetPoint("TOPLEFT", 0, y)
        name:SetSize(130, 22)
        name:EnableMouse(true)
        Says(name, text, says)
    end
    parts[#parts + 1] = function()
        slider:SetValue(get())
        much:SetText(describe(get()))
    end
end

local function Percent(v) return v == 0 and "off" or ("%d%%"):format(v * 100 + 0.5) end
local function Clock(v) return ("%02d:%02d"):format(math.floor(v), math.floor(v % 1 * 60 + 0.5)) end

-- One row, or a few: gives how high they are.
local function Row(page, y, row)
    if row.head then
        local head = Text(page, "GameFontNormal", row.head, GOLD)
        head:SetPoint("TOPLEFT", 2, y - (y < 0 and 9 or 0))
        local line = page:CreateTexture(nil, "ARTWORK")
        line:SetColorTexture(0.72, 0.58, 0.3, 0.35)
        line:SetHeight(1)
        line:SetPoint("LEFT", head, "RIGHT", 8, 0)
        line:SetPoint("RIGHT", page, "TOPLEFT", WIDE, 0)
        return y < 0 and 28 or 19
    elseif row.check then
        local key = row.check
        local tick, words = Tick(page, y, "MinimalCheckboxTemplate", 20, row[1], row[2], function() return ns.db[key] end, function(on) ns.db[key] = on end)
        if key == "window" then
            parts[#parts + 1] = function()
                local other = ns.Window.other
                tick:SetEnabled(not other)
                if other then
                    tick:SetChecked(false)
                    words:SetText(("%s moves the window"):format(other))
                end
            end
        end
        return 22
    elseif row.slider then
        local key = row.slider
        Slider(page, y, 1, 0.05, row[1], row[2], function() return ns.db[key] end, function(v) ns.db[key] = v end, Percent)
        return 23
    elseif row.ways then
        for i, way in ipairs(ns.Opening.WAYS) do
            Tick(page, y - (i - 1) * 20, "UIRadioButtonTemplate", 15, way[1], way[3], function() return ns.db.opens == way[2] end, function() ns.db.opens = way[2] end)
        end
        return #ns.Opening.WAYS * 20
    elseif row.time then
        for i, t in ipairs(TIMES) do
            Tick(page, y - (i - 1) * 20, "UIRadioButtonTemplate", 15, t[1], t[3], function() return ns.db.time == t[2] end, function()
                if t[2] == "cycle" then ns.Living:Cycle() end
                if t[2] == "hour" and ns.db.time ~= "hour" then ns.db.hour = math.floor(ns.Living.hour * 4 + 0.5) / 4 end
                ns.db.time = t[2]
            end, 126)
        end
        Slider(page, y - 20, 24, 0.25, "", "Drag to choose the hour.", function() return ns.db.hour end, function(v) ns.db.time, ns.db.hour = "hour", v end, Clock)
        return #TIMES * 20
    end
end

local function Page(parent, from)
    local page, y = CreateFrame("Frame", nil, parent), 0
    for i = 2, #from do y = y - Row(page, y, from[i]) end
    page:SetSize(WIDE, -y)
    page.name = from[1]
    return page
end

function Settings:Refresh()
    if not panel then return end
    for _, refresh in ipairs(parts) do refresh() end
    ns.Map:Refresh()
end

local function Defaults()
    for key, value in pairs(ns.defaults) do ns.db[key] = value end
    ns.Window:Reset()
    Settings:Refresh()
end

-- (as the bar: near black, with a thin edge of bronze)
local function Board(parent)
    local board = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    board:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    board:SetBackdropColor(0.045, 0.036, 0.028, 0.96)
    board:SetBackdropBorderColor(0.66, 0.49, 0.28, 0.9)
    return board
end

local LAYOUT = {}
-- A: beside the map's right edge, its pages by tabs.
function LAYOUT.A(parent)
    panel = Board(parent)
    panel:SetSize(WIDE + 30, 352)
    panel:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -8, 8)
    local pages, tabs = {}, {}
    local function Turn(n)
        for i, page in ipairs(pages) do
            page:SetShown(i == n)
            tabs[i].text:SetTextColor(unpack(i == n and { 1, 1, 1 } or GOLD))
            tabs[i].line:SetShown(i == n)
        end
    end
    for i, from in ipairs(PAGES) do
        pages[i] = Page(panel, from)
        pages[i]:SetPoint("TOPLEFT", 15, -44)
        local tab = CreateFrame("Button", nil, panel)
        tab:SetSize(68, 26)
        tab:SetPoint("TOPLEFT", 10 + (i - 1) * 70, -8)
        tab.text = Text(tab, "GameFontNormal", from[1], GOLD)
        tab.text:SetPoint("CENTER")
        tab.line = tab:CreateTexture(nil, "ARTWORK")
        tab.line:SetColorTexture(1, 0.82, 0.3, 0.9)
        tab.line:SetPoint("BOTTOMLEFT", 8, 1)
        tab.line:SetPoint("BOTTOMRIGHT", -8, 1)
        tab.line:SetHeight(2)
        local hl = tab:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 0.8, 0.4, 0.08)
        tab:SetScript("OnClick", function() Turn(i) end)
        tabs[i] = tab
    end
    local under = panel:CreateTexture(nil, "ARTWORK")
    under:SetColorTexture(0.72, 0.58, 0.3, 0.4)
    under:SetPoint("TOPLEFT", 10, -34)
    under:SetPoint("TOPRIGHT", -10, -34)
    under:SetHeight(1)
    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.close = close
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -6, -8)
    close:SetScript("OnClick", function() panel:Hide() end)
    local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(80, 20)
    reset:SetText("Defaults")
    reset:SetPoint("BOTTOMRIGHT", -12, 10)
    reset:SetScript("OnClick", Defaults)
    Says(reset, "Defaults", "All settings on all pages as they were at first, and the window back in its place and size.")
    panel.Turn = Turn
    Turn(1)
end
-- B: a window in the middle, its pages by a list at the left.
function LAYOUT.B(parent)
    panel = Board(parent)
    panel:SetSize(WIDE + 170, 316)
    panel:SetPoint("CENTER", parent)
    local title = Text(panel, "GameFontNormalLarge", "Smooth Map", GOLD)
    title:SetPoint("TOPLEFT", 16, -14)
    local pages, tabs = {}, {}
    local function Turn(n)
        for i, page in ipairs(pages) do
            page:SetShown(i == n)
            tabs[i].on:SetShown(i == n)
            tabs[i].text:SetTextColor(unpack(i == n and { 1, 1, 1 } or GOLD))
        end
    end
    for i, from in ipairs(PAGES) do
        pages[i] = Page(panel, from)
        pages[i]:SetPoint("TOPLEFT", 146, -20)
        local tab = CreateFrame("Button", nil, panel)
        tab:SetSize(114, 28)
        tab:SetPoint("TOPLEFT", 10, -46 - (i - 1) * 30)
        tab.on = tab:CreateTexture(nil, "BACKGROUND")
        tab.on:SetAllPoints()
        tab.on:SetColorTexture(0.8, 0.6, 0.25, 0.25)
        tab.text = Text(tab, "GameFontNormal", from[1], GOLD)
        tab.text:SetPoint("LEFT", 10, 0)
        tab:SetScript("OnClick", function() Turn(i) end)
        tabs[i] = tab
    end
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.72, 0.58, 0.3, 0.4)
    line:SetPoint("TOPLEFT", 132, -12)
    line:SetPoint("BOTTOMLEFT", 132, 12)
    line:SetWidth(1)
    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.close = close
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -5, -5)
    close:SetScript("OnClick", function() panel:Hide() end)
    local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(100, 20)
    reset:SetText("Defaults")
    reset:SetPoint("BOTTOMLEFT", 16, 14)
    reset:SetScript("OnClick", Defaults)
    Says(reset, "Defaults", "All settings on all pages as they were at first, and the window back in its place and size.")
    panel.Turn = Turn
    Turn(1)
end
-- C: a drawer as high as the map, all in one, scrolled.
function LAYOUT.C(parent)
    panel = CreateFrame("Frame", nil, parent)
    panel:SetPoint("TOPRIGHT")
    panel:SetPoint("BOTTOMRIGHT")
    panel:SetWidth(WIDE + 44)
    local ground = panel:CreateTexture(nil, "BACKGROUND")
    ground:SetAllPoints()
    ground:SetColorTexture(0.045, 0.036, 0.028, 0.96)
    local line = panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.72, 0.58, 0.3, 0.6)
    line:SetPoint("TOPLEFT")
    line:SetPoint("BOTTOMLEFT")
    line:SetWidth(1)
    local title = Text(panel, "GameFontNormalLarge", "Settings", GOLD)
    title:SetPoint("TOPLEFT", 14, -10)
    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.close = close
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -4, -6)
    close:SetScript("OnClick", function() panel:Hide() end)
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -36)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local body, y = CreateFrame("Frame", nil, scroll), 0
    for _, from in ipairs(PAGES) do
        local page = Page(body, from)
        page:SetPoint("TOPLEFT", 0, y)
        y = y - page:GetHeight() - 12
    end
    local reset = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
    reset:SetSize(100, 20)
    reset:SetText("Defaults")
    reset:SetPoint("TOPLEFT", 0, y)
    reset:SetScript("OnClick", Defaults)
    Says(reset, "Defaults", "All settings on all pages as they were at first, and the window back in its place and size.")
    body:SetSize(WIDE, 24 - y)
    scroll:SetScrollChild(body)
    panel.scroll = scroll
    panel.Turn = function(n) scroll:SetVerticalScroll(math.min((n - 1) * 220, scroll:GetVerticalScrollRange())) end
end

function Settings:Create(parent)
    LAYOUT[SMOOTHMAP_LAYOUT or "A"](parent)
    panel:SetFrameLevel(parent:GetFrameLevel() + 30)
    panel:EnableMouse(true)
    -- (the template has a level of its own, which is under the panel)
    panel.close:SetFrameLevel(panel:GetFrameLevel() + 5)
    -- (the wheel over it is not for the map)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function() end)
    -- (no taller than the map: the window may be made lower than it)
    local function Fit() if panel:GetHeight() > 0 and panel:GetNumPoints() == 1 then panel:SetScale(math.min(1, math.max(0.5, (parent:GetHeight() - 16) / panel:GetHeight()))) end end
    panel:SetScript("OnShow", Fit)
    parent:HookScript("OnSizeChanged", Fit)
    panel:Hide()
    self.panel = panel
    self:Refresh()
end

function Settings:Toggle()
    panel:SetShown(not panel:IsShown())
    self:Refresh()
end

function Settings:Open()
    return panel ~= nil and panel:IsShown()
end

function Settings:Over()
    return self:Open() and panel:IsMouseOver()
end

function Settings:Close()
    panel:Hide()
end
