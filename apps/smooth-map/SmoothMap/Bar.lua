local _, ns = ...

-- The bar under the map, as part of the window's frame: where the character
-- is, what is under the pointer, the hour, Find me and the settings. A click
-- on the hour opens the day, a strip of the sky from midnight to midnight,
-- to be dragged to any hour. The map ends above the bar, so it covers none.
--
-- Its icons (Bar/*.tga) are drawn by scripts/bar-icons.py. The game has a
-- line of its own with the character's coordinates in the same corner: that
-- is unseen while the painted map shows, by its own frame's SetAlpha.

local Bar = {}
ns.Bar = Bar

local ART = "Interface\\AddOns\\SmoothMap\\Bar\\"
local GOLD, PALE, LIT, DIM = { 1, 0.82, 0.3 }, { 0.93, 0.9, 0.82 }, { 1, 0.95, 0.75 }, { 0.72, 0.66, 0.52 }
local TALL = 30
local LEFT = 24                 -- clear of the window's corner, by which it is resized
local STRIP = 288               -- how wide the day is
local HOURS = { { "Night", 0 }, { "Dawn", 6.5 }, { "Noon", 12 }, { "Dusk", 19.2 } }
-- The sky, hour by hour.
local SKY = {
    { 0, 0.07, 0.09, 0.22 }, { 5, 0.10, 0.12, 0.28 }, { 6.5, 0.85, 0.52, 0.36 }, { 8.5, 0.45, 0.66, 0.86 }, { 12, 0.52, 0.76, 0.95 },
    { 17, 0.50, 0.68, 0.86 }, { 19.2, 0.86, 0.42, 0.26 }, { 21, 0.16, 0.14, 0.32 }, { 24, 0.07, 0.09, 0.22 },
}

local more = 0                  -- how wide the button to OpenMap is, where there is one
local world, bar, day, you, youIcon, pointer, pointerIcon, clock
local ground                    -- what is under it, with Leatrix Maps' bar lower still
local own                       -- the game's line of coordinates; false: not found

local function Icon(parent, name, size, colour, layer)
    local tex = parent:CreateTexture(nil, layer or "ARTWORK")
    tex:SetTexture(ART .. name)
    tex:SetSize(size, size)
    tex:SetVertexColor(unpack(colour))
    ns.Soft(tex)
    return tex
end

local function Text(parent, font, colour)
    local text = parent:CreateFontString(nil, "ARTWORK", font)
    text:SetTextColor(unpack(colour))
    text:SetWordWrap(false)
    return text
end

local function Fill(parent, layer, r, g, b, a)
    local tex = parent:CreateTexture(nil, layer)
    tex:SetColorTexture(r, g, b, a)
    return tex
end

local function Button(name, size, title, says, onClick)
    local button = CreateFrame("Button", nil, bar)
    button:SetSize(size + 10, TALL - 6)
    button.icon = Icon(button, name, size, GOLD)
    button.icon:SetPoint("CENTER")
    local glow = Fill(button, "HIGHLIGHT", 1, 0.82, 0.3, 0.13)
    glow:SetAllPoints()
    button:SetScript("OnClick", function()
        ns.Tip():Hide()
        onClick()
    end)
    button:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(unpack(LIT))
        ns.Tip():SetOwner(self, "ANCHOR_TOP", 0, 6)
        ns.Tip():SetText(title)
        ns.Tip():AddLine(says, 1, 1, 1, true)
        ns.Tip():Show()
    end)
    button:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(unpack(GOLD))
        ns.Tip():Hide()
    end)
    return button
end

-- The day ---------------------------------------------------------------------------

local function Choose(hour)
    ns.db.time, ns.db.hour = "hour", hour
    ns.Settings:Refresh()
end

-- To where the pointer is on the strip, by five minutes.
local function Point(strip)
    local across = ns.Cursor() / strip:GetEffectiveScale() - strip:GetLeft()
    local hour = math.floor(math.max(0, math.min(1, across / STRIP)) * 24 * 12 + 0.5) / 12
    if hour ~= ns.db.hour or ns.db.time ~= "hour" then Choose(math.min(hour, 23.9)) end
end
local function Drag(strip)
    if not IsMouseButtonDown("LeftButton") then return strip:SetScript("OnUpdate", nil) end
    Point(strip)
end

local function Word(parent, text, colour, onClick)
    local button = CreateFrame("Button", nil, parent)
    local words = Text(button, "GameFontHighlightSmall", colour)
    words:SetText(text)
    words:SetPoint("CENTER")
    button:SetSize(words:GetStringWidth() + 8, 16)
    button:SetScript("OnEnter", function() words:SetTextColor(1, 1, 1) end)
    button:SetScript("OnLeave", function() words:SetTextColor(unpack(colour)) end)
    button:SetScript("OnClick", onClick)
    return button
end

local function CreateDay(parent)
    day = CreateFrame("Frame", nil, UIParent, "TooltipBackdropTemplate")
    day:SetSize(STRIP + 28, 74)
    day:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -8, 8)
    ns.Window.Float(day, parent)
    day:EnableMouse(true)
    day:Hide()
    day.title = Text(day, "GameFontNormalSmall", GOLD)
    day.title:SetPoint("TOPLEFT", 14, -9)
    day.server = Word(day, "Server time", PALE, function()
        ns.db.time = "server"
        ns.Settings:Refresh()
    end)
    day.server:SetPoint("TOPRIGHT", -10, -7)
    local strip = CreateFrame("Frame", nil, day)
    strip:SetSize(STRIP, 16)
    strip:SetPoint("TOP", 0, -27)
    strip:EnableMouse(true)
    strip.PadPress = Point              -- (Pad.lua)
    -- (as it is pressed and let go too: a click may be over within a frame, and a drag goes on after the last one)
    strip:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        Point(self)
        self:SetScript("OnUpdate", Drag)
    end)
    strip:SetScript("OnMouseUp", function(self, button)
        if button ~= "LeftButton" then return end
        Point(self)
        self:SetScript("OnUpdate", nil)
    end)
    strip:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    for i = 1, #SKY - 1 do
        local from, to = SKY[i], SKY[i + 1]
        local tex = Fill(strip, "BACKGROUND", 1, 1, 1, 1)
        tex:SetPoint("TOPLEFT", from[1] / 24 * STRIP, 0)
        tex:SetPoint("BOTTOMRIGHT", strip, "BOTTOMLEFT", to[1] / 24 * STRIP, 0)
        tex:SetGradient("HORIZONTAL", CreateColor(from[2], from[3], from[4], 1), CreateColor(to[2], to[3], to[4], 1))
    end
    day.knob = Icon(strip, "disc", 13, { 1, 0.93, 0.75 }, "OVERLAY")
    local rim = Icon(strip, "disc", 17, { 0.1, 0.07, 0.03 })
    rim:SetPoint("CENTER", day.knob)
    for _, h in ipairs(HOURS) do
        Word(day, h[1], DIM, function() Choose(h[2]) end):SetPoint("TOP", strip, "BOTTOMLEFT", math.max(14, h[2] / 24 * STRIP), -4)
    end
    day.strip = strip
    Bar.day = day
end

-- All of it -------------------------------------------------------------------------

-- Has the map end above it, and it above the bar that Leatrix Maps lays over a maximised map's lower edge.
local canvas, leatrix, room
local function Fit()
    local now = TALL + (leatrix and world:IsMaximized() and 24 or 0)
    if now == room then return end
    room = now
    canvas:SetPoint("BOTTOMRIGHT", world.ScrollContainer, 0, room)
end

-- map: the map's frame, which ends above it; over: one on that, over the pins.
function Bar:Create(worldMap, map, over)
    world, canvas, leatrix = worldMap, map, C_AddOns.IsAddOnLoaded("Leatrix_Maps")
    Fit()
    -- (beside the canvas, not on it, which shows nothing past its edges)
    bar = CreateFrame("Frame", nil, canvas:GetParent())
    bar:SetFrameLevel(over:GetFrameLevel())
    bar:SetHeight(TALL)
    bar:SetPoint("TOPLEFT", canvas, "BOTTOMLEFT")
    bar:SetPoint("TOPRIGHT", canvas, "BOTTOMRIGHT")
    -- (what lies under it is the flat map: neither a click nor the wheel is for that)
    bar:EnableMouse(true)
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", function() end)
    bar:Hide()
    ground = CreateFrame("Frame", nil, canvas:GetParent())
    ground:SetFrameLevel(canvas:GetFrameLevel())
    ground:SetPoint("TOPLEFT", canvas, "BOTTOMLEFT")
    ground:SetPoint("BOTTOMRIGHT", world.ScrollContainer)
    Fill(ground, "BACKGROUND", 0.07, 0.06, 0.05, 1):SetAllPoints()
    ground:Hide()
    local rock = bar:CreateTexture(nil, "BACKGROUND")
    rock:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
    rock:SetHorizTile(true)
    rock:SetVertTile(true)
    rock:SetAllPoints()
    local shade = Fill(bar, "BORDER", 0, 0, 0, 0.35)
    shade:SetAllPoints()
    -- (its upper edge, as the window's own: dark, bronze, dark)
    for i, c in ipairs({ { 0.05, 0.03, 0.02 }, { 0.62, 0.42, 0.20 }, { 0.30, 0.19, 0.09 }, { 0.05, 0.03, 0.02 } }) do
        local line = Fill(bar, "ARTWORK", c[1], c[2], c[3], 1)
        line:SetHeight(1)
        line:SetPoint("TOPLEFT", 0, 2 - i)
        line:SetPoint("TOPRIGHT", 0, 2 - i)
    end

    youIcon, you = Icon(bar, "you", 13, GOLD), Text(bar, "GameFontHighlightSmall", PALE)
    youIcon:SetPoint("LEFT", LEFT, 0)
    you:SetPoint("LEFT", youIcon, "RIGHT", 5, 0)
    pointerIcon, pointer = Icon(bar, "pointer", 13, GOLD), Text(bar, "GameFontHighlightSmall", PALE)
    pointer:SetPoint("LEFT", pointerIcon, "RIGHT", 4, 0)
    local cog = Button("cog", 16, "Settings", "What the map shows, and how strongly", function()
        day:Hide()
        ns.Settings:Toggle()
    end)
    local find = Button("find", 16, "Find me", "Takes the map to your character", function() ns.Map:FindMe() end)
    local time = Button("sun", 15, "Time of day", "Click to choose the hour yourself", function()
        ns.Settings:Close()
        day:SetShown(not day:IsShown())
    end)
    find:SetPoint("RIGHT", cog, "LEFT")
    local other = ns.OpenMap:Button(bar)
    if other then other:SetPoint("RIGHT", find, "LEFT", -4, 0) end
    more = other and 26 or 0
    local line = Fill(bar, "ARTWORK", 0.72, 0.58, 0.3, 0.45)
    line:SetSize(1, 14)
    line:SetPoint("RIGHT", other or find, "LEFT", -4, 0)
    time:SetPoint("RIGHT", line, "LEFT", -2, 0)
    time:SetWidth(64)
    time.icon:ClearAllPoints()
    time.icon:SetPoint("LEFT", 5, 0)
    clock = Text(time, "GameFontHighlightSmall", PALE)
    clock:SetPoint("LEFT", time.icon, "RIGHT", 5, 0)
    CreateDay(over)
    self.frame, self.cog, self.find, self.time, self.you, self.pointer, self.clock, self.other = bar, cog, find, time, you, pointer, clock, other

    canvas:HookScript("OnShow", function() self:Show(true) end)
    canvas:HookScript("OnHide", function() self:Show(false) end)
end

function Bar:Show(on)
    if on then Fit() end
    bar:SetShown(on)
    ground:SetShown(on)
    if not on then day:Hide() end
    if own == nil then
        own = false
        for _, frame in ipairs({ world:GetChildren() }) do
            if frame.PlayerCoords and frame.CursorCoords then own = frame end
        end
    end
    if own then own:SetAlpha(on and 0 or 1) end
end

-- The button for the quest log in the window's corner: the game's, or, where the window is maximised, one of OpenMap's own, made
-- from the same template (it stands there on the painted map too; by the game's alone the cog lay under it).
local logs, children = {}, 0
local function LogButton()
    if world:GetNumChildren() ~= children then
        children = world:GetNumChildren()
        wipe(logs)
        for _, frame in ipairs({ world:GetChildren() }) do
            if frame ~= world.SidePanelToggle and frame.OpenButton and frame.CloseButton and frame.Refresh then logs[#logs + 1] = frame end
        end
    end
    local toggle = world.SidePanelToggle
    if toggle and toggle:IsShown() then return toggle end
    for _, frame in ipairs(logs) do
        if frame:IsVisible() then return frame end
    end
end

-- What stands in its right corner: that button, and beside it sometimes one of RestedXP's.
local beside
local function Corner()
    local toggle = LogButton()
    if not toggle then return LEFT end
    if not beside and QuestMapFrame and C_AddOns.IsAddOnLoaded("RXPGuides") then
        for _, frame in ipairs({ QuestMapFrame:GetChildren() }) do
            if frame:IsObjectType("Button") and select(2, frame:GetPoint(1)) == toggle then beside = frame end
        end
    end
    -- (how far it reaches in goes by its own scale and place, not by ours)
    local reaches = 40
    local edge, left, scale = bar:GetRight(), toggle:GetLeft(), bar:GetEffectiveScale()
    if edge and left and not (issecretvalue and (issecretvalue(edge) or issecretvalue(left))) then
        reaches = math.min(80, math.max(reaches, edge - left * toggle:GetEffectiveScale() / scale + 6))
    end
    return reaches + (beside and beside:IsVisible() and beside:GetWidth() + 4 or 0)
end

-- A place's name and coordinates, or only those.
local function Say(name, x, y, short)
    if not x then return name end
    return ("%s|cffffffff%.1f, %.1f|r"):format(short and "" or name .. "  ", x * 100, y * 100)
end

local wait, corner, told, how = 0, nil, nil, nil
local was = {}                  -- what the pointer's was worked out from
-- Each frame. name, x, y: the zone under the pointer and where in it, 0 to 1, if any (no x on land past its map's edge); place: the
-- place in that zone, where the character has found it.
function Bar:Step(elapsed, name, x, y, hour, place)
    Fit()
    wait = wait - elapsed
    local wide = bar:GetWidth()
    if wait <= 0 or wide ~= was.wide then
        wait = 0.1
        local now = Corner()
        if now ~= corner then
            corner = now
            self.cog:SetPoint("RIGHT", -now, 0)
        end
        local map = C_Map.GetBestMapForUnit("player")
        local at = map and C_Map.GetPlayerMapPosition(map, "player")
        -- (in a narrow window only the numbers, so that the pointer's have room too)
        local text = at and Say(C_Map.GetMapInfo(map).name, at.x, at.y, wide < 520) or ""
        if text ~= self.said then
            self.said = text
            you:SetText(text)
            youIcon:SetShown(text ~= "")
            was.wide = nil
        end
    end
    if name ~= was.name or place ~= was.place or x ~= was.x or y ~= was.y or wide ~= was.wide or corner ~= was.corner then
        was.name, was.place, was.x, was.y, was.wide, was.corner = name, place, x, y, wide, corner
        if name then
            -- (its middle is the bar's, or it stands beside the character's where that is long)
            local from = math.max(wide / 2 - 100, LEFT + 40 + you:GetStringWidth())
            local room = wide - corner - 142 - more - from - 17
            pointerIcon:SetPoint("LEFT", from, 0)
            pointer:SetText(Say(place and place .. ", " .. name or name, x, y))
            -- (where there is no room for both, the place says more)
            if place and pointer:GetStringWidth() > room then pointer:SetText(Say(place, x, y)) end
            if pointer:GetStringWidth() > room then pointer:SetText(Say(name, x, y, true)) end
        else
            pointer:SetText("")
        end
        pointerIcon:SetShown(name ~= nil)
    end
    local minutes = math.floor(hour * 60 + 0.001)
    if minutes ~= told or ns.db.time ~= how then
        told, how = minutes, ns.db.time
        clock:SetFormattedText("%02d:%02d", math.floor(minutes / 60) % 24, minutes % 60)
        -- (gold where it isn't the server's)
        clock:SetTextColor(unpack(how == "server" and PALE or GOLD))
        local icon = ART .. (hour >= 6 and hour < 19.5 and "sun" or "moon")
        if icon ~= self.icon then
            self.icon = icon
            self.time.icon:SetTexture(icon)
        end
        day.title:SetText(how == "server" and "The server's time" or how == "cycle" and "A day goes by" or "Your own time")
        day.server:SetShown(how ~= "server")
        day.knob:SetPoint("CENTER", day.strip, "LEFT", hour / 24 * STRIP, 0)
    end
end
