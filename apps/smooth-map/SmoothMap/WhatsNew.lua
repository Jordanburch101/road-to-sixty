local addonName, ns = ...

-- What is new, in a window after an update, as Road to Sixty has it: once
-- per account for each X.Y, a few seconds after login and never in combat,
-- with the notes of every version not seen yet, newest first. A patch
-- release of an X.Y already seen (1.2.1 after 1.2.0) opens nothing and is
-- noted nowhere, so its notes are in the window the next X.Y opens. /sm
-- changes and a button in the settings open it at any time.
--
-- The notes are CHANGELOG.md's, in WhatsNewData.lua, which package.py writes
-- with Road to Sixty's script (apps/addon/scripts/whatsnew-data.lua); it is
-- not committed, and a dev install has none until that is run by hand.
--
--   SmoothMapDB.whatsNewSeen   the newest version the window has shown, or
--                              the version a new account started on
--
-- Only a full release (X.Y.Z) shows it, never a beta or a dev build. A new
-- account shows nothing: its first version is noted. One that had the addon
-- before there was this window sees the notes of the version it runs now.

local WhatsNew = {}
ns.WhatsNew = WhatsNew

local DELAY = 6                 -- seconds after login before it shows
local MOST = 8                  -- versions shown at most; the rest are on CurseForge
local WIDE, TALL, PAD = 520, 560, 22
local BANNER = "Interface\\AddOns\\SmoothMap\\Bar\\banner"      -- (scripts/banner.py) 3 to 1, in the top two thirds of a picture half as high as wide
local GOLD, PALE = { 1, 0.82, 0 }, { 0.92, 0.9, 0.86 }
local COLOURS = { New = { 0.45, 0.78, 1 }, Changed = { 1, 0.7, 0.35 }, Fixed = { 0.5, 0.86, 0.6 } }
local PATREON = "https://www.patreon.com/Hotdoghands"

-- A version's three numbers, or nil for anything but X.Y.Z.
local function Parts(version)
    local a, b, c = tostring(version or ""):match("^(%d+)%.(%d+)%.(%d+)$")
    if a then return tonumber(a), tonumber(b), tonumber(c) end
end

-- Whether version a is newer than b; false when either isn't X.Y.Z.
function WhatsNew.Newer(a, b)
    local a1, a2, a3 = Parts(a)
    local b1, b2, b3 = Parts(b)
    if not a1 or not b1 then return false end
    if a1 ~= b1 then return a1 > b1 end
    if a2 ~= b2 then return a2 > b2 end
    return a3 > b3
end

-- What a login shows, or nil, and the version to note as seen once it has. data: the versions, newest first; current: the one that
-- runs; known: the account had the addon before.
function WhatsNew.AtLogin(data, current, seen, known)
    local major, minor = Parts(current)
    if not major then return nil, seen end
    if not Parts(seen) then
        for _, v in ipairs(known and data or {}) do
            if v.version == current then return { v }, current end
        end
        return nil, current
    end
    local seenMajor, seenMinor = Parts(seen)
    if not WhatsNew.Newer(current, seen) or major == seenMajor and minor == seenMinor then return nil, seen end
    local list = {}
    for _, v in ipairs(data) do
        if not WhatsNew.Newer(v.version, current) and WhatsNew.Newer(v.version, seen) then
            if #list == MOST then
                list.cut = true
                break
            end
            list[#list + 1] = v
        end
    end
    return list[1] and list or nil, current
end

-- The window ---------------------------------------------------------------------------

local frame

-- The credit, as my other addons have it: a click gives the link to copy.
local function Credit(parent)
    local button = CreateFrame("Button", nil, parent)
    local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("CENTER")
    label:SetText("Made by Hotdoghands. Enjoying it? patreon.com/Hotdoghands")
    button:SetSize(label:GetStringWidth() + 4, label:GetStringHeight() + 4)
    button:SetScript("OnEnter", function(self)
        label:SetTextColor(1, 1, 1)
        ns.Tip():SetOwner(self, "ANCHOR_TOP")
        ns.Tip():SetText("Support Smooth Map")
        ns.Tip():AddLine("Click to copy the Patreon link.", 1, 1, 1, true)
        ns.Tip():Show()
    end)
    button:SetScript("OnLeave", function()
        label:SetTextColor(unpack(GOLD))
        ns.Tip():Hide()
    end)
    button:SetScript("OnClick", function()
        StaticPopupDialogs.SMOOTHMAP_LINK = StaticPopupDialogs.SMOOTHMAP_LINK or {
            text = "Press Ctrl+C to copy the link:", button1 = CLOSE, hasEditBox = true, editBoxWidth = 280,
            OnShow = function(dialog)
                local box = dialog.GetEditBox and dialog:GetEditBox() or dialog.editBox
                box:SetText(PATREON)
                box:HighlightText()
                box:SetFocus()
            end,
            EditBoxOnEnterPressed = function(box) box:GetParent():Hide() end,
            EditBoxOnEscapePressed = function(box) box:GetParent():Hide() end,
            OnHide = function(dialog) dialog:SetFrameStrata("DIALOG") end,      -- (the frame is shared)
            timeout = 0, whileDead = true, hideOnEscape = true,
        }
        local dialog = StaticPopup_Show("SMOOTHMAP_LINK")
        if dialog then dialog:SetFrameStrata("FULLSCREEN_DIALOG") end           -- (this window is a dialog too)
    end)
    return button
end

local function Button(text, wide, onClick)
    local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    button:SetSize(wide, 24)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

-- What the notes lie on, dark leather in a warm light, and the rod between it and the banner: the game's own art, picked by Jordan.
-- Without it, as after a patch that takes it away, the window's own ground shows, and a gold line.
local LEATHER, ROD = "legacy-rewards-tracker-background-c60", "bank-divider-c60"
local function Dress(banner)
    local wide = banner:GetWidth()
    local function Lay(level, bright)
        local art = frame:CreateTexture(nil, "BORDER", nil, level)
        art:SetAtlas(LEATHER)
        art:SetVertexColor(bright, bright, bright)
        art:SetPoint("TOPLEFT", banner, "BOTTOMLEFT")
        art:SetPoint("BOTTOMRIGHT", -5, 5)
        return art
    end
    if C_Texture.GetAtlasInfo(LEATHER) then
        Lay(4, 1)
        Lay(5, 0.55):SetBlendMode("ADD")        -- (a little lighter than it is)
        local shade = frame:CreateTexture(nil, "BORDER", nil, 6)
        shade:SetColorTexture(1, 1, 1)
        shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.75))
        shade:SetSize(wide, 16)
        shade:SetPoint("TOP", banner, "BOTTOM", 0, -2)
    end
    local rod = frame:CreateTexture(nil, "OVERLAY")
    rod:SetPoint("CENTER", banner, "BOTTOM")
    if C_Texture.GetAtlasInfo(ROD) then
        rod:SetAtlas(ROD)
        rod:SetSize(wide + 6, 20)
    else
        rod:SetColorTexture(0.72, 0.55, 0.2)
        rod:SetSize(wide, 2)
    end
end

local function Create()
    frame = CreateFrame("Frame", "SmoothMapWhatsNew", UIParent, "PortraitFrameTemplate")
    frame:SetSize(WIDE, TALL)
    frame:SetPoint("CENTER", 0, 40)
    frame:SetFrameStrata("DIALOG")
    frame:SetFrameLevel(200)            -- (over the settings, from which it may be opened)
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    -- (with a controller the game goes through that list itself to close things: Pad.lua)
    if not ns.Pad:In() then table.insert(UISpecialFrames, "SmoothMapWhatsNew") end
    ns.Pad:Has(frame)
    frame:SetTitle("What's new")
    frame:SetPortraitToAsset(236759)
    frame.CloseButton:SetScript("OnClick", function() frame:Hide() end)

    -- (between the frame's sides, under its title)
    local wide = WIDE - 10
    local banner = frame:CreateTexture(nil, "ARTWORK")
    banner:SetTexture(BANNER)
    banner:SetTexCoord(0, 1, 0, 2 / 3)
    banner:SetSize(wide, wide / 3)
    banner:SetPoint("TOP", 0, -22)
    Dress(banner)

    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", PAD, -22 - wide / 3 - 16)
    scroll:SetPoint("BOTTOMRIGHT", -PAD - 14, 76)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(WIDE - 2 * PAD - 14, 1)
    scroll:SetScrollChild(child)
    local bar = CreateFrame("EventFrame", nil, frame, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, -2)
    bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, 2)
    ScrollUtil.InitScrollFrameWithScrollBar(scroll, bar)
    scroll:EnableMouseWheel(true)           -- (that gives it what the wheel does, but doesn't turn it on)
    scroll:SetPanExtent(60)                 -- (a turn is four lines: the notes may be long)
    frame.scroll, frame.child, frame.texts, frame.rules = scroll, child, {}, {}

    local rule = frame:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.25)
    rule:SetHeight(1)
    rule:SetPoint("BOTTOMLEFT", PAD, 70)
    rule:SetPoint("BOTTOMRIGHT", -PAD, 70)
    frame.credit = Credit(frame)
    frame.credit:SetPoint("BOTTOM", 0, 46)
    local close = Button("Close", 100, function() frame:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -PAD + 6, 14)
    local map = Button("Open the map", 130, function()
        frame:Hide()
        ns.Map:Toggle()
    end)
    map:SetPoint("RIGHT", close, "LEFT", -8, 0)
end

-- The notes: each version's number over a line, its sections in their colours, and each note behind a gold point.
local function Fill(list)
    for _, pool in pairs(frame.texts) do
        for _, text in ipairs(pool) do text:Hide() end
        pool.used = 0
    end
    for _, line in ipairs(frame.rules) do line:Hide() end
    local y, wide = 0, frame.child:GetWidth()
    local function Text(font, text, colour, x, gap)
        local pool = frame.texts[font] or { used = 0 }
        frame.texts[font], pool.used = pool, pool.used + 1
        local s = pool[pool.used]
        if not s then
            s = frame.child:CreateFontString(nil, "OVERLAY", font)
            s:SetJustifyH("LEFT")
            s:SetJustifyV("TOP")
            pool[pool.used] = s
        end
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", x, -(y + gap))
        s:SetWidth(wide - x)
        s:SetText(text)
        s:SetTextColor(unpack(colour))
        s:Show()
        return gap + s:GetStringHeight()
    end
    for i, v in ipairs(list) do
        y = y + Text("GameFontHighlightLarge", "Version " .. v.version, { 1, 1, 1 }, 0, i == 1 and 2 or 22) + 5
        local line = frame.rules[i] or frame.child:CreateTexture(nil, "ARTWORK")
        frame.rules[i] = line
        line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.35)
        line:SetSize(wide - 4, 1)
        line:SetPoint("TOPLEFT", 0, -y)
        line:Show()
        for _, section in ipairs(v.sections) do
            y = y + Text("GameFontNormal", section[1]:upper(), COLOURS[section[1]] or GOLD, 0, 10)
            for _, note in ipairs(section[2]) do
                Text("GameFontNormal", "\226\128\162", GOLD, 4, 7)
                y = y + Text("GameFontHighlight", note, PALE, 17, 7)
            end
        end
    end
    if list.cut then y = y + Text("GameFontDisable", "Older versions' notes are on CurseForge.", { 0.6, 0.6, 0.6 }, 0, 18) end
    frame.child:SetHeight(y + 6)
    frame.scroll:SetVerticalScroll(0)
end

function WhatsNew:Show(list)
    if not frame then Create() end
    Fill(list)
    frame:Show()
    -- (a controller's cursor doesn't leave the map: all of it lies on that)
    local map = ns.Pad:In() and ns.Pad:Room()
    frame:SetScale(1)
    if map then
        local size = map:GetEffectiveScale() / frame:GetEffectiveScale()
        frame:SetScale(math.min(1, (map:GetHeight() - 8) * size / TALL, (map:GetWidth() - 8) * size / WIDE))
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", map)
    end
end

-- The newest versions, whatever was seen: /sm changes, and the settings.
function WhatsNew:Open()
    local data = ns.WhatsNewData or {}
    if not data[1] then return ns.Print("This build has no notes: apps/addon/scripts/whatsnew-data.lua makes them.") end
    local list = { cut = #data > MOST }
    for i = 1, math.min(MOST, #data) do list[i] = data[i] end
    self:Show(list)
end

-- For a controller (Pad.lua): whether it was there to be closed, and whether it was the notes that were to be read on in.
function WhatsNew:Close()
    local was = frame ~= nil and frame:IsVisible()
    if was then frame:Hide() end
    return was
end
local READS = 900               -- how fast, with the stick all the way
function WhatsNew:Scroll(by)
    if not (frame and frame:IsVisible() and ns.Over(frame)) then return false end
    frame.scroll:SetVerticalScroll(math.max(0, math.min(frame.scroll:GetVerticalScrollRange(), frame.scroll:GetVerticalScroll() - by * READS)))
    return true
end

-- At login -----------------------------------------------------------------------------

local waiting                   -- { list, seen } until combat ends

local function Show(list, seen)
    if InCombatLockdown() then
        waiting = { list, seen }
        return
    end
    -- (a controller has nothing to close it with but the cursor on the map: Opened)
    if ns.Pad:In() and ns.On() and not (WorldMapFrame and WorldMapFrame:IsShown()) then
        waiting = { list, seen, map = true }
        return
    end
    waiting = nil
    ns.db.whatsNewSeen = seen   -- (now, so that a /reload before it has shown still shows it)
    WhatsNew:Show(list)
end

-- The map has just opened.
function WhatsNew:Opened() if waiting and waiting.map then Show(waiting[1], waiting[2]) end end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if waiting and not waiting.map then Show(waiting[1], waiting[2]) end
        return
    end
    local list, seen = WhatsNew.AtLogin(ns.WhatsNewData or {}, C_AddOns.GetAddOnMetadata(addonName, "Version"), ns.db.whatsNewSeen, ns.known)
    if list then
        C_Timer.After(DELAY, function() Show(list, seen) end)
    else
        ns.db.whatsNewSeen = seen
    end
end)
