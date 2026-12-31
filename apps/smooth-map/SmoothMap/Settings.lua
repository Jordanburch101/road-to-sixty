local _, ns = ...

-- The settings: the cog on the bar under the map opens them, a window of the
-- game's own kind in the middle of the map, its pages by a list at the left.
-- What a row does is said as the pointer is on it. Every change shows at once.
--
-- PAGES is all there is on them, in order. A row is one of
--   { head = text }
--   { check = key of ns.db, text, says }
--   { slider = key of ns.db, text, says, low, high, step, describe }
--                                                  (0 to 1 where left out)
--   { pick = key of ns.db, list of { text, value, says } }
--   { time = true }                                the hour
--   { ticks = true, { key, text, says, off = }, ... }       ticks in two columns
--   { note = text }                                a line of plain words
-- and off, a function: true while it changes nothing, by what else is chosen

local Settings = {}
ns.Settings = Settings

local function Closer(v) return v == 0 and "my zone" or ("%.1fx"):format(ns.Camera.Closer(v)) end
local function Hundredths(v) return v == 0 and "off" or ("%d%%"):format(v) end
local function Stays() return ns.db.follow == "off" end
local function Times(v) return ("%d%%"):format(v * 100 + 0.5) end
local function From(v) return v == 0 and "own" or ("%gx"):format(v) end
local function NoFolk() return not ns.Townsfolk.Has() end

-- The townsfolk's ticks of one group, as Townsfolk.lua lists them.
local function Folk(group)
    local ticks = { ticks = true, off = NoFolk }
    for _, k in ipairs(ns.Townsfolk.KINDS) do
        if k.group == group then
            ticks[#ticks + 1] = { "folk_" .. k.key, k.name, k.says or ("%s on the map, with their names when you point at them."):format(k.name),
                off = k.mailbox and function() return not ns.Townsfolk.Mailboxes() end or nil }
        end
    end
    return ticks
end
local NEEDS = "Townsfolk come from Questie's list of NPCs: install Questie to see them."

local PAGES = {
    { "Opening the map", icon = 134269,
        { head = "Where it opens" },
        { pick = "opens", ns.Opening.WAYS },
        { slider = "close", "How close to me", "How much closer than your whole zone it opens, where it opens on you.", 0, 8, 1, Closer, off = function() return ns.db.opens ~= "me" end },
        { head = "Under the ground" },
        { check = "inside", "In a cave, close up on it", "Opened while you are in a cave, the map shows that cave from close by, whatever is chosen above." },
        { head = "With a controller" },
        { check = "pad", "The painted map with the Gamepad UI too", "The sticks and buttons work this map as they do the game's own. Untick it to have the game's own whenever its Gamepad UI is on." },
    },
    { "Following me", icon = 132328,
        { head = "While the map is open" },
        { pick = "follow", ns.Camera.FOLLOWS },
        { head = "How it follows" },
        { slider = "wait", "Comes back after", "How long after you last used the map it goes back to you.", 5, 120, 5, function(v) return ("%d s"):format(v) end, off = Stays },
        { slider = "leash", "Room to walk first", "How far you may go from the middle of the map before it comes along, as a part of the window. At 0 you are always in the middle.", 0, 45, 5, function(v) return v == 0 and "none" or ("%d%%"):format(v) end, off = Stays },
        { slider = "pace", "How quickly it moves", "Low is slow and soft, high is quick.", 1, 10, 1, nil, off = Stays },
        { slider = "ahead", "Look ahead of me", "How much more of the map it shows the way you are going, as a part of the window.", 0, 40, 5, Hundredths, off = Stays },
        { check = "gears", "Further out the faster I go", "It goes further out as you mount up, further still on a flight, and close again as you get off.", off = Stays },
    },
    { "Moving the map", icon = 134234,
        { head = "The mouse wheel goes in on" },
        { pick = "wheel", ns.Camera.WHEELS },
        { slider = "step", "How far each turn goes", "How much closer or further off one turn of the wheel is.", 1, 10, 1 },
        { head = "By hand" },
        { slider = "glide", "Glide when let go", "How long the map glides on after you drag it.", 0, 10, 1, function(v) return v == 0 and "off" or ("%d"):format(v) end },
        { slider = "find", "How close Find me goes", "How much closer than a whole zone Find me takes you. It never goes further out than you are.", 0, 10, 1, Closer },
        { head = "The window" },
        { check = "window", "Move and resize it", "Drag the map by its title, and make it larger or smaller by its corner." },
    },
    { "What it shows", icon = 134441,
        { head = "Names" },
        { check = "names", "Lands and zones", "The names of continents, seas and zones." },
        { check = "towns", "Towns and places", "The names of towns, villages and small places." },
        { head = "Getting about" },
        { check = "fleet", "Boats, zeppelins and lifts", "They go as they do in the game, with where they stop and when they leave." },
        { check = "flights", "Flight masters", "Those you haven't learned yet look different." },
        { check = "doors", "Dungeons and raids", "Their entrances." },
        { head = "On the land" },
        { check = "glow", "Light up the zone I point at", "The zone under the pointer glows, and its name shows which levels it is for." },
        { check = "fog", "Fog of war", "The land you haven't explored yet lies under an old map of itself, which burns away as you explore." },
        { check = "flyers", "Creatures and birds", "What flies over the land: gryphons, wind riders, birds, and the dragons." },
        { check = "hero", "My character, not an arrow", "Your character as they look, with their mount, where you are on the map." },
    },
    { "Icons", icon = 134442,
        { head = "Size" },
        { slider = "iconSize", "Icon size", "How large the icons of dungeons, flight masters, stops and townsfolk are. Other addons' marks keep their own size.", 0.6, 2, 0.05, Times },
        { slider = "arrowSize", "Arrow size", "How large the arrow is where you are.", 0.6, 2, 0.05, Times },
        { slider = "iconsFrom", "Icons from", "How far out the icons begin to show, as so many times closer than the whole world. At the left each kind shows from its own distance.", 0, 20, 0.5, From },
        { head = "Dungeons and raids" },
        { check = "doorLevels", "Level ranges", "The levels each is for, under its icon, in the colours quests have for you." },
        { check = "doorBosses", "Bosses", "Its bosses, in their order, when you point at its icon." },
        --@debug@
        -- (not for players until Smooth Map Assets has dungeons' pictures, which none of its releases has yet: #378)
        { check = "dungeonMaps", "The dungeon's map inside", "In a dungeon, the map shows that dungeon and its bosses, ticked once you have killed them. Dungeon Journal's own map comes first where you have that on." },
        --@end-debug@
        { head = "Overlapping icons" },
        { check = "declutter", "Townsfolk never cover another icon", "One that would lie on another icon is left out until you are closer." },
    },
    { "Townsfolk", icon = 133785,
        { head = "In towns" },
        Folk("services"),
        { head = "Out in the world" },
        Folk("world"),
        { note = NEEDS, off = function() return not NoFolk() end },
    },
    { "Trainers", icon = 133743,
        { head = "Trainers" },
        Folk("trainers"),
        { head = "Professions" },
        Folk("professions"),
        { check = "folkModern", "Each profession's own icon", "Trainers show the icon of what they teach, in place of the game's one trainer icon.", off = NoFolk },
        { note = NEEDS, off = function() return not NoFolk() end },
    },
    { "Light and weather", icon = 134376,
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

local GOLD, PALE = { 1, 0.82, 0 }, { 0.94, 0.9, 0.82 }
local WIDE, NAME, MUCH = 338, 146, 46           -- a page's rows, and of those what a slider is called and what it is at
local LIST, TALL = 158, 398                     -- the list, and the window
local panel
local parts = {}                -- each control's Refresh
local quiet                     -- they are being set, not used

local function Text(parent, font, text, colour)
    local s = parent:CreateFontString(nil, "ARTWORK", font)
    s:SetText(text)
    s:SetTextColor(unpack(colour))
    return s
end

-- What a row does, beside the panel while the pointer is on it.
local function Says(frame, title, says)
    frame:HookScript("OnEnter", function(self)
        ns.Tip():SetOwner(panel, "ANCHOR_NONE")
        -- (to its right where there is no room at its left)
        local size = GameTooltip:GetEffectiveScale()
        local down = math.min(0, (self:GetTop() * self:GetEffectiveScale() - panel:GetTop() * panel:GetEffectiveScale()) / size)
        if panel:GetLeft() * panel:GetEffectiveScale() / size > 260 then
            ns.Tip():SetPoint("TOPRIGHT", panel, "TOPLEFT", -4, down)
        else
            ns.Tip():SetPoint("TOPLEFT", panel, "TOPRIGHT", 4, down)
        end
        ns.Tip():SetText(title, 1, 1, 1)
        ns.Tip():AddLine(says, nil, nil, nil, true)
        ns.Tip():Show()
    end)
    frame:HookScript("OnLeave", function() ns.Tip():Hide() end)
end

-- Art of the game's own by its name, or a plain colour where a patch has taken it away.
local function Art(parent, layer, atlas, r, g, b, a)
    local tex = parent:CreateTexture(nil, layer)
    if C_Texture.GetAtlasInfo(atlas) then tex:SetAtlas(atlas) else tex:SetColorTexture(r, g, b, a) end
    return tex
end

-- A row that changes nothing for now is dim.
local function Dims(row, dim)
    if row.off then parts[#parts + 1] = function() dim(row.off() and 0.4 or 1) end end
end

-- A tick or a dot with its words, which count as it. wide: how far they go.
local function Tick(page, y, template, size, text, says, get, set, wide)
    local tick = CreateFrame("CheckButton", nil, page, template)
    tick:SetSize(size, size)
    tick:SetPoint("LEFT", page, "TOPLEFT", 11 - size / 2, y - 11)
    local words = Text(tick, "GameFontHighlight", text, PALE)
    words:SetPoint("LEFT", page, "TOPLEFT", 27, y - 11)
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

-- Dots, one of which is on.
local function Dots(page, y, list, get, set, wide)
    for i, one in ipairs(list) do
        Tick(page, y - (i - 1) * 20, "UIRadioButtonTemplate", 16, one[1], one[3], function() return get() == one[2] end, function() set(one[2]) end, wide)
    end
    return #list * 20
end

local function Slider(page, y, low, high, step, text, says, get, set, describe)
    local slider = CreateFrame("Frame", nil, page, "MinimalSliderWithSteppersTemplate")
    slider:SetPoint("LEFT", page, "TOPLEFT", NAME, y - 11)
    slider:SetSize(WIDE - NAME - MUCH, 19)
    slider:Init(get(), low, high, (high - low) / step)
    local words, much = Text(page, "GameFontHighlight", text, PALE), Text(page, "GameFontNormal", "", GOLD)
    words:SetPoint("LEFT", page, "TOPLEFT", 2, y - 11)
    much:SetPoint("RIGHT", page, "TOPLEFT", WIDE, y - 11)
    slider:RegisterCallback("OnValueChanged", function(_, value)
        if quiet then return end
        set(math.floor(value / step + 0.5) * step)
        Settings:Refresh()
    end, slider)
    Says(slider.Slider, text ~= "" and text or "Hour", says)
    -- (its name says it too, but isn't part of it: a click there would set it to nothing)
    local name
    if text ~= "" then
        name = CreateFrame("Frame", nil, page)
        name:SetPoint("TOPLEFT", 0, y)
        name:SetSize(NAME, 22)
        name:EnableMouse(true)
        Says(name, text, says)
    end
    parts[#parts + 1] = function()
        slider.Slider:SetValue(get())
        much:SetText(describe(get()))
    end
    return function(alpha)
        slider:SetAlpha(alpha)
        words:SetAlpha(alpha)
        much:SetAlpha(alpha)
    end
end

local function Percent(v) return v == 0 and "off" or ("%d%%"):format(v * 100 + 0.5) end
local function Plain(v) return ("%d"):format(v) end
local function Clock(v)
    local minutes = math.floor(v * 60 + 0.5)
    return ("%02d:%02d"):format(math.floor(minutes / 60), minutes % 60)
end

-- What else is to be done as one is chosen.
local THEN = { follow = function() ns.Map:Follow() end }

-- One row, or a few: gives how high they are.
local function Row(page, y, row)
    if row.head then
        local under = y < 0 and 10 or 0
        local head = Text(page, "GameFontNormal", row.head, GOLD)
        head:SetPoint("TOPLEFT", 2, y - under)
        local line = Art(page, "ARTWORK", "Options_HorizontalDivider", 0.72, 0.58, 0.3, 0.35)
        line:SetSize(WIDE, 1)
        line:SetPoint("TOPLEFT", 0, y - under - 16)
        return under + 20
    elseif row.check then
        local key = row.check
        local tick, words = Tick(page, y, "MinimalCheckboxTemplate", 21, row[1], row[2], function() return ns.db[key] end, function(on) ns.db[key] = on end)
        Dims(row, function(alpha) tick:SetAlpha(alpha) end)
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
        return 23
    elseif row.slider then
        local key, parted = row.slider, row[4] == nil
        Dims(row, Slider(page, y, row[3] or 0, row[4] or 1, row[5] or 0.05, row[1], row[2], function() return ns.db[key] end, function(v) ns.db[key] = v end, row[6] or parted and Percent or Plain))
        return 23
    elseif row.pick then
        local key = row.pick
        return Dots(page, y, row[1], function() return ns.db[key] end, function(value)
            ns.db[key] = value
            if THEN[key] then THEN[key]() end
        end) + 2
    elseif row.ticks then
        local half, high = math.ceil(#row / 2), 0
        for i, one in ipairs(row) do
            local key = one[1]
            local column, line = i <= half and 0 or 1, i <= half and i - 1 or i - half - 1
            local tick, words = Tick(page, y - line * 21, "MinimalCheckboxTemplate", 21, one[2], one[3], function() return ns.db[key] end, function(on) ns.db[key] = on end, WIDE / 2)
            -- (the second column's ticks and words as far in as the first's are)
            if column == 1 then
                tick:SetPoint("LEFT", page, "TOPLEFT", WIDE / 2 + 11 - 21 / 2, y - line * 21 - 11)
                words:SetPoint("LEFT", page, "TOPLEFT", WIDE / 2 + 27, y - line * 21 - 11)
            end
            Dims({ off = one.off or row.off }, function(alpha) tick:SetAlpha(alpha) words:SetAlpha(alpha) end)
            high = math.max(high, (line + 1) * 21)
        end
        return high + 2
    elseif row.note then
        local note = Text(page, "GameFontHighlightSmall", row.note, PALE)
        note:SetPoint("TOPLEFT", 2, y - 8)
        note:SetWidth(WIDE - 4)
        note:SetJustifyH("LEFT")
        if row.off then parts[#parts + 1] = function() note:SetShown(not row.off()) end end
        return 8 + note:GetStringHeight()
    elseif row.time then
        local high = Dots(page, y, TIMES, function() return ns.db.time end, function(value)
            if value == "cycle" then ns.Living:Cycle() end
            if value == "hour" and ns.db.time ~= "hour" then ns.db.hour = math.floor(ns.Living.hour * 4 + 0.5) / 4 end
            ns.db.time = value
        end, NAME - 8)
        Slider(page, y - 20, 0, 24, 0.25, "", "Drag to choose the hour.", function() return ns.db.hour end, function(v) ns.db.time, ns.db.hour = "hour", v end, Clock)
        return high
    end
end

local function Page(parent, from)
    local page, y = CreateFrame("Frame", nil, parent), 0
    for i = 2, #from do y = y - Row(page, y, from[i]) end
    page:SetSize(WIDE, -y)
    return page
end

function Settings:Refresh()
    if panel then
        quiet = true
        for _, refresh in ipairs(parts) do refresh() end
        quiet = nil
    end
    ns.Map:Refresh()
end

local function Defaults()
    for key, value in pairs(ns.defaults) do ns.db[key] = value end
    ns.Window:Reset()
    ns.Map:Follow()
    Settings:Refresh()
end

-- An icon in the bags' own item button, as Road to Sixty has its icons. The button's border keeps its size whatever the button's, so
-- it is made as large as the bags' and scaled.
local BUTTON = 37
local function Icon(parent, size, picture)
    local ok, button = pcall(CreateFrame, "ItemButton", nil, parent)
    if not ok then button = CreateFrame("Button", nil, parent, "ItemButtonTemplate") end
    button:SetSize(BUTTON, BUTTON)
    button:SetScale(size / BUTTON)
    button:EnableMouse(false)
    SetItemButtonTexture(button, picture)
    return button
end

-- One of the list at the left, as the game's own options have it.
local function Entry(parent, from, onClick)
    local entry = CreateFrame("Button", nil, parent)
    entry:SetSize(LIST - 8, 32)
    entry.on = Art(entry, "BACKGROUND", "Options_List_Active", 0.8, 0.6, 0.25, 0.3)
    entry.on:SetPoint("TOPLEFT", 0, -2)
    entry.on:SetPoint("BOTTOMRIGHT", 0, 2)
    local over = Art(entry, "HIGHLIGHT", "Options_List_Hover", 0.8, 0.6, 0.25, 0.15)
    over:SetAllPoints(entry.on)
    local icon = Icon(entry, 24, from.icon)
    icon:SetPoint("LEFT", entry, "LEFT", 5 / icon:GetScale(), 0)
    entry.text = Text(entry, "GameFontNormal", from[1], GOLD)
    entry.text:SetPoint("LEFT", 36, 0)
    entry:SetScript("OnClick", function()
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
        onClick()
    end)
    return entry
end

-- The frame's own parts have levels meant for a window that stands by itself, which lie under the map's: in their order, over it.
local PARTS = { "PortraitContainer", "NineSlice", "TitleContainer", "CloseButton" }

-- parent: what it stands on. (Made when it is first asked for, by itself: a fault in it, as where a patch changes one of
-- the game's templates, isn't to cost anybody the map.)
local parent
function Settings:Create(frame) parent, self.on = frame, frame end

local function Make()
    panel = CreateFrame("Frame", nil, UIParent, "PortraitFrameTemplate")
    panel:SetSize(LIST + WIDE + 48, TALL)
    panel:SetPoint("CENTER", parent)
    ns.Window.Float(panel, parent)
    local level = panel:GetFrameLevel()
    for i, name in ipairs(PARTS) do if panel[name] then panel[name]:SetFrameLevel(level + 20 + i * 2) end end
    panel:SetTitle("Smooth Map")
    panel:SetPortraitToAsset(236759)
    panel.close = panel.CloseButton
    panel.close:SetScript("OnClick", function() panel:Hide() end)
    panel:EnableMouse(true)

    local list = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
    list:SetPoint("TOPLEFT", 8, -62)
    list:SetPoint("BOTTOMRIGHT", panel, "BOTTOMLEFT", 8 + LIST, 60)
    local inset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", list, "TOPRIGHT", 4, 34)
    inset:SetPoint("BOTTOMRIGHT", -8, 8)
    -- (the leather every window of ours has inside, Look.lua)
    ns.Look.Leather(inset, "BORDER", 1, { "TOPLEFT", 3, -3 }, { "BOTTOMRIGHT", -3, 3 })

    local pages, entries = {}, {}
    local function Turn(n)
        for i, page in ipairs(pages) do
            page:SetShown(i == n)
            entries[i].on:SetShown(i == n)
            entries[i].text:SetTextColor(unpack(i == n and { 1, 1, 1 } or GOLD))
        end
    end
    for i, from in ipairs(PAGES) do
        pages[i] = Page(inset, from)
        pages[i]:SetPoint("TOPLEFT", 14, -14)
        entries[i] = Entry(list, from, function() Turn(i) end)
        entries[i]:SetPoint("TOPLEFT", 4, -5 - (i - 1) * 33)
    end
    local news = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    news:SetSize(LIST, 22)
    news:SetText("What's new")
    news:SetPoint("BOTTOMLEFT", 8, 34)
    news:SetScript("OnClick", function() ns.WhatsNew:Open() end)
    Says(news, "What's new", "What the latest versions of Smooth Map brought.")
    local reset = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reset:SetSize(LIST, 22)
    reset:SetText("Defaults")
    reset:SetPoint("BOTTOMLEFT", 8, 9)
    reset:SetScript("OnClick", Defaults)
    Says(reset, "Defaults", "All settings on all pages as they were at first, and the window back in its place and size.")
    panel.Turn, panel.pages = Turn, #PAGES
    Turn(1)

    -- (the wheel over it is not for the map)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function() end)
    -- (no larger than the map: the window may be made smaller than it)
    local function Fit()
        ns.Window.Size(panel, parent, math.max(0.5, math.min(1, (parent:GetHeight() - 12) / panel:GetHeight(), (parent:GetWidth() - 12) / panel:GetWidth())))
    end
    panel:HookScript("OnShow", Fit)
    parent:HookScript("OnSizeChanged", Fit)
    panel:Hide()
    Settings.panel = panel
    return true
end

local made
function Settings:Toggle()
    if made == nil then
        made = ns.Part("the settings", Make) or false
        -- (what there is of it half made stays away)
        if not made and panel then
            panel:Hide()
            panel, parts, quiet = nil, {}, nil
        end
    end
    if not made then return ns.Print("The settings can't be shown; /sm report says why.") end
    panel:SetShown(not panel:IsShown())
    self:Refresh()
end

function Settings:Open()
    return panel ~= nil and panel:IsShown()
end

function Settings:Over()
    return self:Open() and ns.Over(panel)
end

function Settings:Close()
    if panel then panel:Hide() end
end
