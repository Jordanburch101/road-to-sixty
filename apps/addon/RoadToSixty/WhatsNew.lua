local addonName, ns = ...

-- The in-game changelog (#132): once per account for each X.Y, its own
-- window with the notes of every version the account hasn't seen, newest
-- first, a few seconds after login and never in combat. Only a version of
-- an X.Y newer than the one last seen opens it: 1.21.0, or 1.21.1 for an
-- account that never ran 1.21.0. A patch release of an X.Y already seen
-- opens nothing and leaves whatsNewSeen as it was, so its notes are in the
-- window the next X.Y opens (Jordan's call, 2026-11-25: only the bigger
-- updates are worth a window at login). /rts changes opens it at any time.
-- The notes are CHANGELOG.md's, in WhatsNewData.lua, which the release
-- build writes (scripts/whatsnew-data.lua); a dev install has none until
-- that script is run by hand.
--
--   RoadToSixtyDB.whatsNewSeen = the newest version the window has shown, or
--                                the version a new account started on
--
-- Only a full release (X.Y.Z) shows it at login, never a beta or a dev
-- build. A brand-new account shows nothing: its first version is noted
-- quietly. An account that already has characters but no whatsNewSeen
-- (updating into the first version with the window) sees that version's notes.

local WhatsNew = {}
ns.WhatsNew = WhatsNew

local DELAY = 6             -- seconds after login before it shows
local MOST = 8              -- versions shown at most; the rest are in the release notes
local WIDTH, HEIGHT = 440, 420
local PAD = 14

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

-- The versions of data (newest first) after seen, up to current, at most
-- MOST; list.cut when there were more.
function WhatsNew.Unseen(data, current, seen)
    local list = {}
    for _, v in ipairs(data) do
        if not WhatsNew.Newer(v.version, current) and WhatsNew.Newer(v.version, seen) then
            if #list >= MOST then
                list.cut = true
                break
            end
            list[#list + 1] = v
        end
    end
    return list
end

-- What a login shows, and the seen version to keep once it has: the list
-- may be nil or empty, when nothing shows. known: the account had
-- characters before this login.
function WhatsNew.AtLogin(data, current, seen, known)
    local major, minor = Parts(current)
    if not major then return nil, seen end
    if not seen then
        if not known then return nil, current end
        for _, v in ipairs(data) do
            if v.version == current then return { v }, current end
        end
        return nil, current
    end
    if not WhatsNew.Newer(current, seen) then return nil, seen end
    -- (a patch release of the X.Y already seen waits, noting nothing)
    local seenMajor, seenMinor = Parts(seen)
    if major == seenMajor and minor == seenMinor then return nil, seen end
    return WhatsNew.Unseen(data, current, seen), current
end

local function Version()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return get and get(addonName, "Version")
end

-- The window ---------------------------------------------------------------------

-- The website's and the CurseForge header's look (Jordan's pick from three,
-- #132): that header across the top, white on dark, its blue. banner.tga is
-- the last frame of branding/curseforge-header-classes.gif at 512 x 171, at
-- the top of a 512 x 256 image, made a TGA by branding/make-tga.ps1.
local BANNER = "Interface\\AddOns\\" .. addonName .. "\\banner"
local BANNER_W, BANNER_H, BANNER_FILE_H = 512, 171, 256     -- the art, in its 512 x 256 file
local ACCENT = { 0.23, 0.63, 1 }
local SECTION_COLOURS = { New = ACCENT, Fixed = { 0.45, 0.85, 0.6 } }

local frame

-- Font strings and lines from the window's pools, reused each fill.
local function Text(font, used)
    local pool = frame.pools[font] or {}
    frame.pools[font] = pool
    used[font] = (used[font] or 0) + 1
    local fs = pool[used[font]]
    if not fs then
        fs = frame.child:CreateFontString(nil, "OVERLAY", font)
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        pool[used[font]] = fs
    end
    fs:ClearAllPoints()
    fs:SetTextColor(1, 1, 1)
    fs:Show()
    return fs
end

local function Rule(used)
    used.rules = (used.rules or 0) + 1
    local line = frame.rules[used.rules]
    if not line then
        line = frame.child:CreateTexture(nil, "ARTWORK")
        line:SetHeight(1)
        frame.rules[used.rules] = line
    end
    line:ClearAllPoints()
    line:Show()
    return line
end

-- What the notes lie on, dark leather in a warm light, and the rod between
-- it and the banner: Forever's own art, Jordan's pick from four. The classic
-- clients may not have it: there the window's own ground shows, and a gold line.
local LEATHER, ROD = "legacy-rewards-tracker-background-c60", "bank-divider-c60"

local function HasAtlas(name)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function Dress(banner)
    local width = banner:GetWidth()
    local function Lay(level, bright)
        local art = frame:CreateTexture(nil, "BORDER", nil, level)
        art:SetAtlas(LEATHER)
        art:SetVertexColor(bright, bright, bright)
        art:SetPoint("TOPLEFT", banner, "BOTTOMLEFT")
        art:SetPoint("TOPRIGHT", banner, "BOTTOMRIGHT")
        art:SetPoint("BOTTOM", 0, 5)
        return art
    end
    if HasAtlas(LEATHER) then
        Lay(4, 1)
        Lay(5, 0.55):SetBlendMode("ADD")        -- a little lighter than it is
        local shade = frame:CreateTexture(nil, "BORDER", nil, 6)
        shade:SetColorTexture(1, 1, 1)
        shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.75))
        shade:SetSize(width, 16)
        shade:SetPoint("TOP", banner, "BOTTOM", 0, -2)
    end
    local rod = frame:CreateTexture(nil, "OVERLAY")
    rod:SetPoint("CENTER", banner, "BOTTOM")
    if HasAtlas(ROD) then
        rod:SetAtlas(ROD)
        rod:SetSize(width + 6, 20)
    else
        rod:SetColorTexture(0.72, 0.55, 0.2)
        rod:SetSize(width, 2)
    end
end

-- The game's slim scroll bar beside scroll, as Smooth Map's window has it.
-- Returns false where the client has none.
local function SlimBar(scroll)
    local bar
    local ok = pcall(function()
        bar = CreateFrame("EventFrame", nil, frame, "MinimalScrollBar")
        bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, -2)
        bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, 2)
        ScrollUtil.InitScrollFrameWithScrollBar(scroll, bar)
        scroll:EnableMouseWheel(true)       -- (that gives it what the wheel does, but doesn't turn it on)
        scroll:SetPanExtent(60)             -- (a turn is four lines: the notes may be long)
    end)
    if not ok and bar then bar:Hide() end
    return ok
end

local function Create()
    local w = WIDTH + 12
    local bannerH = w * BANNER_H / BANNER_W
    frame = CreateFrame("Frame", "RoadToSixtyWhatsNew", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(WIDTH + 20, HEIGHT + 120)
    frame:SetPoint("CENTER", 0, 40)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "RoadToSixtyWhatsNew")

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.title:SetPoint("TOP", 0, -5)
    frame.title:SetText("What's new")

    local banner = frame:CreateTexture(nil, "ARTWORK")
    banner:SetTexture(BANNER)
    banner:SetTexCoord(0, 1, 0, BANNER_H / BANNER_FILE_H)
    banner:SetSize(w, bannerH)
    banner:SetPoint("TOP", 0, -26)
    Dress(banner)
    frame.subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    frame.subtitle:SetPoint("TOP", banner, "BOTTOM", 0, -14)

    local scroll = CreateFrame("ScrollFrame", nil, frame)
    if not SlimBar(scroll) then scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate") end
    scroll:SetPoint("TOPLEFT", PAD + 4, -26 - bannerH - 40)
    scroll:SetPoint("BOTTOMRIGHT", -32, 70)
    frame.child = CreateFrame("Frame", nil, scroll)
    frame.child:SetSize(WIDTH + 20 - PAD - 4 - 32, 1)
    scroll:SetScrollChild(frame.child)
    frame.scroll = scroll
    frame.pools, frame.rules = {}, {}

    -- The credit, on a strip of its own above the buttons, in gold so it is
    -- seen: the window every player opens after an update.
    local creditRule = frame:CreateTexture(nil, "ARTWORK")
    creditRule:SetColorTexture(1, 0.82, 0, 0.25)
    creditRule:SetHeight(1)
    creditRule:SetPoint("BOTTOMLEFT", PAD + 4, 64)
    creditRule:SetPoint("BOTTOMRIGHT", -PAD - 4, 64)
    local credit = ns.CreditButton(frame, "GameFontNormal",
        "Made by Hotdoghands. Enjoying it? patreon.com/Hotdoghands")
    credit:SetPoint("BOTTOM", 0, 42)

    local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    close:SetSize(96, 22)
    close:SetPoint("BOTTOMRIGHT", -PAD, 12)
    close:SetText("Close")
    close:SetScript("OnClick", function() frame:Hide() end)

    local map = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    map:SetSize(120, 22)
    map:SetPoint("RIGHT", close, "LEFT", -8, 0)
    map:SetText("Open the map")
    map:SetScript("OnClick", function()
        frame:Hide()
        ns.Map:Open()
    end)
end

-- Fills the window with list's versions: each version's number over a blue
-- rule, its sections in their colours, each note a blue bullet with its
-- lines hanging after it.
local function Fill(list)
    for _, pool in pairs(frame.pools) do
        for _, fs in ipairs(pool) do fs:Hide() end
    end
    for _, line in ipairs(frame.rules) do line:Hide() end
    local used, y, width = {}, 0, frame.child:GetWidth()
    local function Place(fs, x, gap)
        y = y + gap
        fs:SetPoint("TOPLEFT", x, -y)
        fs:SetWidth(width - x)
        y = y + fs:GetStringHeight()
    end
    for i, v in ipairs(list) do
        local head = Text("GameFontHighlightLarge", used)
        head:SetText(v.version)
        Place(head, 0, i == 1 and 2 or 20)
        local rule = Rule(used)
        rule:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.45)
        rule:SetPoint("TOPLEFT", 0, -(y + 4))
        rule:SetPoint("TOPRIGHT", -4, -(y + 4))
        y = y + 6
        for _, section in ipairs(v.sections) do
            local title = Text("GameFontNormal", used)
            title:SetText(section[1]:upper())
            local c = SECTION_COLOURS[section[1]] or ACCENT
            title:SetTextColor(c[1], c[2], c[3])
            Place(title, 0, 8)
            for _, note in ipairs(section[2]) do
                local dot = Text("GameFontNormal", used)
                dot:SetText("\226\128\162")     -- a bullet
                dot:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
                dot:SetWidth(10)
                dot:SetPoint("TOPLEFT", 4, -(y + 5))
                local line = Text("GameFontHighlight", used)
                line:SetText(note)
                line:SetTextColor(0.92, 0.92, 0.9)
                Place(line, 16, 5)
            end
        end
    end
    if list.cut then
        local rest = Text("GameFontDisable", used)
        rest:SetText("Older versions' notes are in the release notes on CurseForge.")
        Place(rest, 0, 18)
    end
    frame.child:SetHeight(math.max(y + 4, 1))
    frame.scroll:SetVerticalScroll(0)
end

-- Shows list's versions (newest first), with a line for older ones when
-- list.cut. The subtitle names the newest.
function WhatsNew:Show(list)
    if not frame then Create() end
    frame.subtitle:SetText(("Version %s"):format(list[1].version))
    Fill(list)
    frame:Show()
end

-- At login -----------------------------------------------------------------------

local known                 -- the account had characters before this login
local waiting               -- { list, seen } until combat ends

local function ShowNow(list, seen)
    if InCombatLockdown and InCombatLockdown() then
        waiting = { list, seen }
        return
    end
    waiting = nil
    ns.db.whatsNewSeen = seen
    WhatsNew:Show(list)
end

ns.On("ADDON_LOADED", function(name)
    if name == addonName then known = next(ns.db.roster or {}) ~= nil end
end)

ns.On("PLAYER_LOGIN", function()
    local list, seen = WhatsNew.AtLogin(ns.WhatsNewData or {}, Version(), ns.db.whatsNewSeen, known)
    if not list or not list[1] then
        ns.db.whatsNewSeen = seen
        return
    end
    -- Noted as seen once it shows, so a /reload before then still shows it.
    C_Timer.After(DELAY, function() ns.SafeCall(ShowNow, list, seen) end)
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    if waiting then ShowNow(waiting[1], waiting[2]) end
end)

ns.Command("changes", "what's new in the latest versions", function(arg)
    local data = ns.WhatsNewData or {}
    --@debug@
    -- As a login would show it after updating from the third version listed.
    if arg == "test" and data[3] then
        WhatsNew:Show(WhatsNew.Unseen(data, data[1].version, data[3].version))
        return
    end
    --@end-debug@
    if not data[1] then
        ns.Print("This build has no changelog. Run scripts/whatsnew-data.lua to make one.")
        return
    end
    local list = { cut = #data > MOST }
    for i = 1, math.min(MOST, #data) do list[i] = data[i] end
    WhatsNew:Show(list)
end)
