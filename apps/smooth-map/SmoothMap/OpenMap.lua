local _, ns = ...

-- With OpenMap: one of the two maps at a time, and a button on each that
-- leads to the other, at the same place and as close.
--
-- Both live in the game's own map window. OpenMap's lies over ours, so while
-- the painted map is on (ns.db.on) OpenMap is told to step aside, as it does
-- for maps it can't draw: its map module's `enabled` is false, and it looks
-- at that whenever the game lays a map out. It then gives the game's map its
-- art and scale back, which is what ours lies on. Its settings are never
-- written to: `enabled` is what it set at login, not what it saves.
--
-- That, its buttons and its measure of a view are its inside, not its API
-- (OpenMapAPI, which has the rest). Where a later OpenMap hasn't got them,
-- Has says no, there is no button, and the two are as without this file.
--
-- The window's size and place are left to OpenMap in both (Window.lua).

local Open = {}
ns.OpenMap = Open

local WORLD = 947
local YARDS = 1600 / 3 / 512    -- a picture unit
local ICON = "Interface\\AddOns\\OpenMap\\Media\\Textures\\OpenMapIconRound"
local OURS = 236759             -- (the addon's own icon, as in its toc)

local world, module, back
local away = CreateFrame("Frame")       -- what isn't to be seen is this one's for the time
away:Hide()
local put = {}                  -- [a frame of OpenMap's] = { its parent, strata, level }

-- OpenMap's map module, if it runs and has all that is needed.
local function Module()
    local addon, api = _G.OpenMap, _G.OpenMapAPI
    if type(addon) ~= "table" or type(addon.GetModule) ~= "function" or type(api) ~= "table" or api.major ~= 1 then return end
    local ok, found = pcall(addon.GetModule, addon, "worldmap")
    if not ok or type(found) ~= "table" or type(found.db) ~= "table" or type(found.enabled) ~= "boolean" then return end
    for _, name in ipairs({ "IsStitched", "WorldFromMap", "MapFromWorld", "MapAt", "GetView" }) do
        if type(api[name]) ~= "function" then return end
    end
    for _, name in ipairs({ "ViewHalfExtents", "ShowNow", "RefreshPanel" }) do
        if type(found[name]) ~= "function" then return end
    end
    -- (with the game's controller interface it leaves the map alone, or draws one of its own in another way)
    if found.padWaits or not found.db.enabled then return end
    return found, api
end

function Open:Has() return module ~= nil end

-- The game's map laid out anew, by its own call: it is what OpenMap waits for. Out of combat only.
local function Anew()
    local id = world:GetMapID()
    local info = C_Map.GetMapInfo(id)
    local other = info and info.parentMapID and info.parentMapID > 0 and info.parentMapID or WORLD
    if other == id then other = C_Map.GetFallbackWorldMapID() end
    C_Map.OpenWorldMap(other)
    C_Map.OpenWorldMap(id)
end

-- Its column of buttons and its coordinates, which stay when its map goes. The buttons have no names: they are what goes when it is
-- asked to draw its panel without them, which it reads from its settings, given back at once.
-- Nothing of the game's own is ever touched: a frame says which addon made it.
local function Its(frame)
    local ok, from = pcall(frame.GetSourceLocation, frame)
    return ok and type(from) == "string" and from:find("OpenMap", 1, true) ~= nil and not from:find("SmoothMap", 1, true)
end
local function Leave(frame)
    if put[frame] or not frame:GetParent() or not Its(frame) then return end
    put[frame] = { frame:GetParent(), frame:GetFrameStrata(), frame:GetFrameLevel() }
    frame:SetParent(away)
end
local function PutAway()
    local shown = {}
    for _, frame in ipairs({ world:GetChildren() }) do shown[frame] = frame:IsShown() or nil end
    local was = module.db.mapButtons
    if was then
        module.db.mapButtons = false
        pcall(module.RefreshPanel, module)
        module.db.mapButtons = was
        for frame in pairs(shown) do if not frame:IsShown() then Leave(frame) end end
    end
    for _, frame in ipairs({ world.ScrollContainer:GetChildren() }) do
        if type(frame.player) == "table" and type(frame.cursor) == "table" and frame:IsShown() then Leave(frame) end
    end
    -- (hidden, its menu notes that it is to stay shut, among its settings: that isn't for us to say)
    if OpenMapMenu then
        local open = module.db.menuOpen
        OpenMapMenu:Hide()
        module.db.menuOpen = open
    end
    if OpenMapPins then OpenMapPins:Hide() end
end
local function PutBack()
    for frame, was in pairs(put) do
        frame:SetParent(was[1])
        frame:SetFrameStrata(was[2])
        frame:SetFrameLevel(was[3])
        put[frame] = nil
    end
    pcall(module.RefreshPanel, module)
end

-- There is no painted map to show (its pictures are missing, or of another version): the map is OpenMap's, as without us.
function Open:GiveUp()
    if not module then return end
    module.enabled = true
    PutBack()
    back:Hide()
    module = nil
    if world:IsShown() and not InCombatLockdown() then Anew() end
end

-- How many yards all of OpenMap's world is wide at a zone, or nil.
local function Yards(api, zone)
    local _, a = C_Map.GetWorldPosFromMapPos(zone, CreateVector2D(0, 0.5))
    local _, b = C_Map.GetWorldPosFromMapPos(zone, CreateVector2D(1, 0.5))
    local u1, u2 = api.WorldFromMap(zone, 0, 0.5), api.WorldFromMap(zone, 1, 0.5)
    if a and b and u1 and u2 and u1 ~= u2 then return math.abs(a.y - b.y) / math.abs(u2 - u1) end
end

-- Our view as OpenMap's: u, v and its zoom.
local function Theirs(api)
    local zone, at, zoom = ns.Map:Middle()
    if not zone then return end
    local u, v = api.WorldFromMap(zone, at.x, at.y)
    local yards, half = Yards(api, zone), module.ViewHalfExtents(1)
    if not (u and v and yards and half and half > 0) then return end
    return u, v, half * yards / (world.ScrollContainer:GetWidth() / 2 / zoom * YARDS)
end

-- OpenMap's view as ours: a place on the picture, and frame units a picture unit.
local function Ours(api)
    local u, v, zoom = api.GetView()
    local zone = u and api.MapAt(u, v)
    if not zone then return end
    local x, y = api.MapFromWorld(zone, u, v)
    local yards, half = Yards(api, zone), module.ViewHalfExtents(zoom)
    if not (x and y and yards and half and half > 0) then return end
    local px, py = ns.Markers:Spot(zone, x, y)
    if px then return px, py, world.ScrollContainer:GetWidth() / 2 / (half * yards / YARDS) end
end

-- on: the painted map, else OpenMap's. False when it can't be now.
function Open:Choose(on)
    if on == ns.db.on then return true end
    if InCombatLockdown() then
        ns.Print("The other map can't be brought up in a fight.")
        return false
    end
    local api, up = OpenMapAPI, world:IsShown()
    if on then
        local ok, x, y, zoom = pcall(Ours, api)
        module.enabled, ns.db.on, ns.db.theirs = false, true, nil
        PutAway()
        if up then Anew() end
        ns.Map:Switch()
        if up and ok and x and ns.Map:Painted() then ns.Map:Look(x, y, zoom) end
    else
        local ok, u, v, zoom = pcall(Theirs, api)
        module.enabled, ns.db.on, ns.db.theirs = true, false, true
        ns.Map:Switch()
        PutBack()
        if up then
            Anew()
            -- (it has its own view of the map to put back first)
            if ok and u then C_Timer.After(0, function() if api.IsStitched() then pcall(module.ShowNow, u, v, zoom) end end) end
        end
    end
    ns.Window:Refresh()
    self:Refresh()
    return true
end

function Open:Refresh()
    if back then back:SetShown(not ns.db.on) end
    if OpenMapAPI and OpenMapAPI.RefreshMenuToggles and module and not ns.db.on then pcall(OpenMapAPI.RefreshMenuToggles) end
end

-- A round button with a picture.
local function Round(parent, size, picture, title, says, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button.art = button:CreateTexture(nil, "ARTWORK")
    button.art:SetPoint("TOPLEFT")
    button.art:SetPoint("BOTTOMRIGHT")
    button.art:SetTexture(picture)
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetTexture(picture)
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0.35)
    -- (it goes in a little as it is pressed)
    local function Dip(by)
        button.art:SetPoint("TOPLEFT", by, -by)
        button.art:SetPoint("BOTTOMRIGHT", -by, by)
    end
    button:SetScript("OnMouseDown", function() Dip(size / 18) end)
    button:SetScript("OnMouseUp", function() Dip(0) end)
    button:SetScript("OnHide", function() Dip(0) end)
    button:SetScript("OnClick", function()
        GameTooltip:Hide()
        onClick()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP", 0, 4)
        GameTooltip:SetText(title)
        GameTooltip:AddLine(says, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return button
end

-- For our bar: the button that leads to OpenMap, or nil without it.
function Open:Button(parent)
    if not module then return end
    return Round(parent, 20, ICON, "OpenMap", "Shows this place on OpenMap's map", function() self:Choose(false) end)
end

-- After the login, when OpenMap has started.
local function Start()
    world = WorldMapFrame
    module = Module()
    -- (OpenMap was chosen last, and is gone, or off for now: that was no choice for the game's own map. Once it is back it is
    -- chosen still.)
    if ns.db.theirs then
        ns.db.on = not module
        ns.Map:Switch()
    end
    if not world then return end
    if not module then
        -- (its map may be turned on later, as one leaves the game's controller interface: too late for a button)
        if not _G.OpenMap then return end
        local told
        return world:HookScript("OnShow", function()
            if told or not Module() then return end
            told = true
            ns.Print("OpenMap's map is on now. After a /reload each of the two has a button to the other.")
        end)
    end
    module.enabled = not ns.db.on
    -- (OpenMap's buttons begin at the lower left or on a side: the upper right corner is free)
    back = Round(world.ScrollContainer, 36, "Interface\\AddOns\\SmoothMap\\Bar\\open.tga", "Smooth Map", "Shows this place on the painted map", function() Open:Choose(true) end)
    back:SetPoint("TOPRIGHT", -8, -8)
    back:SetFrameLevel(math.min(world.ScrollContainer:GetFrameLevel() + 8700, 9700))
    -- (its maps of dungeons are closed in that corner: under one of those there is no button)
    local wait, under = 0, false
    back:SetScript("OnUpdate", function(self, elapsed)
        wait = wait - elapsed
        if wait > 0 then return end
        wait = 0.1
        local now = OpenMapDungeonView ~= nil and OpenMapDungeonView:IsVisible()
        if now == under then return end
        under = now
        self:SetAlpha(now and 0 or 1)
        self:EnableMouse(not now)
    end)
    Open.back = back                    -- (for the test)
    if type(OpenMapAPI.RegisterMenuToggle) == "function" then
        pcall(OpenMapAPI.RegisterMenuToggle, "SmoothMap", { id = "painted", label = "Smooth Map", icon = OURS, tab = "look", section = "Smooth Map",
            get = function() return module ~= nil and ns.db.on end, set = function(on) if module then Open:Choose(on and true or false) end end })
    end
    -- (what it set up as its map was made, and whatever turned it on again meanwhile)
    world:HookScript("OnShow", function()
        if not (module and ns.db.on) then return end
        if module.enabled then
            module.enabled = false
            if not InCombatLockdown() then Anew() end
        end
        -- (in a fight too: its buttons are frames of its own, and come up with the map)
        PutAway()
    end)
    if ns.db.on then PutAway() end
    Open:Refresh()
end

local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function() C_Timer.After(0, Start) end)
