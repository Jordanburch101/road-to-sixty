local _, ns = ...

-- The settings: a button in the map's corner opens a panel over its right
-- side. The hour comes from the server's clock, or is set by hand.

local Settings = {}
ns.Settings = Settings

local panel
local parts = {}                -- each control's Refresh

local TIMES = { { "Server", "server" }, { "By hand", "hour" }, { "A day", "cycle" } }
local HOURS = { { "Dawn", 6.5 }, { "Noon", 12 }, { "Dusk", 19.2 }, { "Night", 23 } }
local SLIDERS = {
    { "Water", "water" }, { "Mist", "mist" }, { "Clouds", "clouds" }, { "The Maelstrom", "whirl" }, { "Lights by night", "lights" }, { "Sun and moon on slopes", "slopes" }, { "How dark nights are", "night" },
}

local CHECKS = { { "Names of lands and zones", "names" }, { "Names of towns and places", "towns" }, { "Boats and zeppelins", "fleet" }, { "Dungeon and raid entrances", "doors" }, { "Flight masters", "flights" }, { "Gryphons, dragons and devilsaws", "flyers" }, { "Close up when in a cave", "inside" }, { "Move and resize the window", "window" } }

local function Button(text, width, onClick)
    local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

local function Slider(y, high, step, get, set, describe)
    local text = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 16, y)
    local slider = CreateFrame("Slider", nil, panel, "MinimalSliderTemplate")
    slider:SetPoint("TOPLEFT", 16, y - 14)
    slider:SetPoint("RIGHT", -16, 0)
    slider:SetHeight(18)
    slider:SetMinMaxValues(0, high)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    slider:SetScript("OnValueChanged", function(_, value, byHand)
        if byHand then
            set(value)
            Settings:Refresh()
        end
        text:SetText(describe(value))
    end)
    parts[#parts + 1] = function()
        slider:SetValue(get())
        text:SetText(describe(get()))
    end
end

function Settings:Refresh()
    if not panel then return end
    for _, refresh in ipairs(parts) do refresh() end
    ns.Map:Refresh()
end

local function CreatePanel(parent, canvas)
    panel = CreateFrame("Frame", nil, parent, "TooltipBackdropTemplate")
    panel:SetSize(250, 718)
    panel:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", -8, C_AddOns.IsAddOnLoaded("Leatrix_Maps") and 56 or 32)
    panel:SetFrameLevel(canvas:GetFrameLevel() + 30)
    panel:EnableMouse(true)
    -- (no taller than the map: the small window is lower than all of it)
    local function Fit() panel:SetScale(math.min(1, math.max(0.5, (canvas:GetHeight() - 64) / panel:GetHeight()))) end
    panel:SetScript("OnShow", Fit)
    canvas:HookScript("OnSizeChanged", Fit)
    panel:Hide()
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("Time of day")
    for i, t in ipairs(TIMES) do
        local button = Button(t[1], 74, function()
            ns.db.time = t[2]
            if t[2] == "cycle" then ns.Living:Cycle() end
            if t[2] == "hour" then ns.db.hour = math.floor(ns.Living.hour * 4 + 0.5) / 4 end
            Settings:Refresh()
        end)
        button:SetPoint("TOPLEFT", 12 + (i - 1) * 76, -34)
        parts[#parts + 1] = function() button:SetEnabled(ns.db.time ~= t[2]) end
    end
    for i, h in ipairs(HOURS) do
        Button(h[1], 55, function()
            ns.db.time, ns.db.hour = "hour", h[2]
            Settings:Refresh()
        end):SetPoint("TOPLEFT", 12 + (i - 1) * 57, -62)
    end
    Slider(-96, 24, 0.25, function() return ns.db.hour end, function(v) ns.db.time, ns.db.hour = "hour", v end,
        function(v) return ("Hour: %02d:%02d"):format(math.floor(v), math.floor(v % 1 * 60 + 0.5)) end)
    local look = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    look:SetPoint("TOPLEFT", 16, -146)
    look:SetText("On the map")
    for i, s in ipairs(SLIDERS) do
        Slider(-168 - (i - 1) * 42, 1, 0.05, function() return ns.db[s[2]] end, function(v) ns.db[s[2]] = v end,
            function(v) return ("%s: %s"):format(s[1], v == 0 and "off" or ("%d%%"):format(v * 100 + 0.5)) end)
    end
    for i, c in ipairs(CHECKS) do
        local check = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check:SetPoint("TOPLEFT", 12, -466 - (i - 1) * 26)
        local label = check:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        label:SetPoint("LEFT", check, "RIGHT", 4, 0)
        label:SetText(c[1])
        check:SetHitRectInsets(0, -4 - label:GetStringWidth(), 0, 0)      -- (a click on the words counts too)
        check:SetScript("OnClick", function(self)
            ns.db[c[2]] = self:GetChecked() and true or false
            ns.Map:Refresh()
        end)
        parts[#parts + 1] = function()
            local other = c[2] == "window" and ns.Window.other
            check:SetChecked(ns.db[c[2]] and not other)
            check:SetEnabled(not other)
            if other then label:SetText(("%s moves the window"):format(other)) end
        end
    end
    Button("Defaults", 90, function()
        for key, value in pairs(ns.defaults) do ns.db[key] = value end
        ns.Window:Reset()
        Settings:Refresh()
    end):SetPoint("BOTTOMLEFT", 12, 12)
end

-- The panel over parent, and the button for it, on a bar.
function Settings:Create(parent, bar)
    CreatePanel(parent, parent)
    local button = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    button:SetSize(76, 22)
    button:SetText("Settings")
    button:SetScript("OnClick", function()
        panel:SetShown(not panel:IsShown())
        self:Refresh()
    end)
    self:Refresh()
    return button
end
