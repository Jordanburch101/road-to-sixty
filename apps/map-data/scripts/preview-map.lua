-- Runs the real journey map (every addon file, in toc order) on client.lua's
-- stand-in frames, with the relief as its ground, the made-up 1-30 of
-- /rts seed and a made-up friend, for preview.py to draw. It opens the map,
-- zooms in a step at a time as the wheel does, moves about, replays, turns
-- things on and off, and stops with an error if any of it raised one.
--
--   luajit scripts/preview-map.lua <maps.lua> <map> <world x> <world y> <zoom> [flags]
--
-- from apps/map-data; preview.py writes maps.lua (the client's maps) from the
-- game's tables. The character stands at that place. flags, comma separated:
-- plain (the map without the relief), nodata (the data addon missing),
-- battles (/rts battletest), replay (paused half way).

local Client = assert(loadfile("scripts/client.lua"))()
local Region, New = Client.Region, Client.New
local ADDON = "../addon/RoadToSixty/"
local MAPS = dofile(arg[1])
local at = { tonumber(arg[2]), tonumber(arg[3]), tonumber(arg[4]) }
local want = tonumber(arg[5])
local flags = {}
for flag in (arg[6] or ""):gmatch("[^,]+") do flags[flag] = true end
math.randomseed(7)

-- The rest of the game, as little of it as the addon needs to load and draw.
local NOW, clock = 1766450000, 1000
local errors = {}
time = function() return NOW + math.floor(clock) end
date = function(f, t) return os.date(f or "%c", t or time()) end
GetServerTime, GetTime = time, function() return clock end
function geterrorhandler() return function(err) errors[#errors + 1] = debug.traceback(tostring(err), 2) end end
function CreateVector2D(x, y) return { x = x, y = y, GetXY = function() return x, y end } end
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function CopyTable(t)
    local out = {}
    for k, v in pairs(t) do out[k] = type(v) == "table" and CopyTable(v) or v end
    return out
end
strsplit = function(sep, s)
    local out = {}
    for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
    return unpack(out)
end
format, strmatch, strfind, strsub, strlower, gsub = string.format, string.match, string.find, string.sub, string.lower, string.gsub
tinsert, tremove, floor, max, min, abs = table.insert, table.remove, math.floor, math.max, math.min, math.abs
function hooksecurefunc() end
Mixin = function(t, ...)
    for _, m in ipairs({ ... }) do for k, v in pairs(m) do t[k] = v end end
    return t
end
UnitName = function() return "Preview" end
UnitNameUnmodified = UnitName
UnitClass = function() return "Warrior", "WARRIOR", 1 end
UnitRace = function() return "Human", "Human" end
UnitFactionGroup = function() return "Alliance", "Alliance" end
UnitLevel = function() return 30 end
UnitGUID = function() return "Player-1-00000001" end
UnitExists = function(unit) return unit == "player" end
GetMaxPlayerLevel = function() return 60 end
GetBuildInfo = function() return "1.60.1", "71427", "", 16001 end
GetRealmName = function() return "Preview" end
IsInInstance = function() return false end
GetItemInfo = function(id) return "Item " .. id, "|cff1eff00|Hitem:" .. id .. "|h[Item]|h|r", id % 3 + 2 end
GetItemInfoInstant = function(id) return id end
GetMoney, GetInventorySlotInfo = function() return 0 end, function() return 1 end
GetPlayerFacing = function() return 0.6 end
WOW_PROJECT_ID, WOW_PROJECT_CLASSIC, NUM_CHAT_WINDOWS = 1, 2, 1
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
SlashCmdList, StaticPopupDialogs = {}, {}
Enum = setmetatable({ UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4 } }, { __index = function(t, k)
    t[k] = setmetatable({}, { __index = function() return 0 end })
    return t[k]
end })
local timers = {}
C_Timer = {
    After = function(s, fn) timers[#timers + 1] = { clock + s, fn } end,
    NewTicker = function() return { Cancel = function() end, IsCancelled = function() return false end } end,
    NewTimer = function(s, fn) timers[#timers + 1] = { clock + s, fn }; return { Cancel = function() end } end,
}
local loaded = {}
C_AddOns = {
    GetAddOnMetadata = function() return "preview" end,
    IsAddOnLoaded = function(name) return loaded[name] or false end,
    LoadAddOn = function(name)
        if name ~= "RoadToSixty_Relief" or flags.nodata then return false, "MISSING" end
        loaded[name] = true
        return Client.LoadRelief()
    end,
}

-- Maps: rectangles of world yards, as the game's tables have them.
local function Inside(m, x, y) return x >= m.south and x <= m.north and y >= m.east and y <= m.west end
C_Map = {
    GetMapInfo = function(id)
        local m = MAPS[id]
        return m and { mapID = id, name = m.name, mapType = m.type, parentMapID = m.parent }
    end,
    GetBestMapForUnit = function()
        for id, m in pairs(MAPS) do
            if m.type == 3 and m.c == at[1] and Inside(m, at[2], at[3]) then return id end
        end
    end,
    GetPlayerMapPosition = function(id)
        local m = MAPS[id]
        return CreateVector2D((m.west - at[3]) / (m.west - m.east), (m.north - at[2]) / (m.north - m.south))
    end,
    GetWorldPosFromMapPos = function(id, p)
        local m = MAPS[id]
        if m and m.c then return m.c, CreateVector2D(m.north - p.y * (m.north - m.south), m.west - p.x * (m.west - m.east)) end
    end,
    GetMapChildrenInfo = function(id, kind)
        local out = {}
        for child, m in pairs(MAPS) do
            if m.parent == id and (not kind or m.type == kind) then out[#out + 1] = C_Map.GetMapInfo(child) end
        end
        table.sort(out, function(a, b) return a.mapID < b.mapID end)
        return out
    end,
    GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end,
    GetMapArtLayerTextures = function() return {} end,
    GetMapInfoAtPosition = function(id, u, v)
        local m = MAPS[id]
        if not (m and m.c) then return end
        local x, y = m.north - v * (m.north - m.south), m.west - u * (m.west - m.east)
        for child, k in pairs(MAPS) do
            if k.parent == id and k.type == 3 and k.c == m.c and Inside(k, x, y) then return C_Map.GetMapInfo(child) end
        end
    end,
    GetMapRectOnMap = function(id)
        if id == 1414 then return 0.05, 0.5, 0.1, 0.95 end
        if id == 1415 then return 0.5, 0.95, 0.1, 0.95 end
        return 0, 1, 0, 1
    end,
}
-- Any other of the game's calls gives nothing back, in or out of a C_ table;
-- any other of its texts is its name.
local NOTHING = setmetatable({}, { __call = function() end })
getmetatable(NOTHING).__index = function() return NOTHING end
local ABSENT = { RoadToSixtyDB = true, RoadToSixtyCharDB = true, RoadToSixtyCache = true, RoadToSixtySync = true,
    RoadToSixtyRelief = true, MenuUtil = true, RoadToSixtyJourneyFrame = true,
    -- not on Forever (the root CLAUDE.md's client facts)
    GetNumSkillLines = true, GetSkillLineInfo = true, GetNumTradeSkills = true, GetTradeSkillInfo = true,
    GetNumFactions = true, GetFactionInfo = true, GetNumSpellTabs = true, GetSpellTabInfo = true }
C_Container = setmetatable({ GetContainerNumSlots = function() return 0 end }, { __index = function() return NOTHING end })
setmetatable(_G, { __index = function(_, name)
    if ABSENT[name] or type(name) ~= "string" then return nil end
    if name:find("^C_") then return setmetatable({}, { __index = function() return NOTHING end }) end
    if name:find("^[A-Z0-9_]+$") then return name end
    if name:find("^%u%l") or name:find("^Is%u") then return NOTHING end
end })

-- Frames the templates make, and calls whose answers the map uses.
function CreateFrame(kind, name, parent, template)
    local f = New("Frame", getmetatable(parent) == Region and parent or UIParent)
    f._widget = kind
    if name then rawset(_G, name, f) end
    if template == "ButtonFrameTemplate" then
        f.Bg, f.CloseButton = f:CreateTexture(nil, "BACKGROUND"), CreateFrame("Button", nil, f)
        f.CloseButton:SetPoint("TOPRIGHT", 0, 0)
        f.CloseButton:SetSize(24, 24)
        f.Bg:SetPoint("TOPLEFT", 2, -21)
    elseif kind == "ScrollFrame" then
        f.ScrollBar = CreateFrame("Slider", nil, f)
    end
    if template == "UIPanelButtonTemplate" then
        local label = f:CreateFontString(nil, "OVERLAY")
        label:SetPoint("LEFT", 6, 0)
        f._label = label
    end
    return f
end
UIParent._widget = "Frame"
GameTooltip = CreateFrame("GameTooltip", nil, UIParent)
GameTooltip:Hide()
Minimap, PlayerFrame = CreateFrame("Minimap", nil, UIParent), CreateFrame("Button", nil, UIParent)
local Show, Hide, SetShown = Region.Show, Region.Hide, Region.SetShown
local function Fire(r, name) if r._scripts[name] then r._scripts[name](r) end end
function Region:Show() if not self._shown then Show(self); Fire(self, "OnShow") end end
function Region:Hide() if self._shown then Hide(self); Fire(self, "OnHide") end end
function Region:SetShown(on) if on then self:Show() else self:Hide() end end
function Region:SetText(text) text = text and tostring(text); self._text = text; if self._label then self._label._text = text end end
function Region:GetText() return self._text end
function Region:SetFormattedText(f, ...) self:SetText(f:format(...)) end
function Region:SetAlpha(a) self._alpha = a end
function Region:GetAlpha() return self._alpha or 1 end
function Region:SetWidth(w) self._w = w end
function Region:SetHeight(h) self._h = h end
function Region:GetWidth() return self._w or 100 end
function Region:GetHeight() return self._h or 20 end
function Region:GetSize() return self:GetWidth(), self:GetHeight() end
function Region:GetScale() return self._scale end
function Region:GetParent() return self._parent end
function Region:SetParent(p) self._parent = p end
function Region:GetScript(name) return self._scripts[name] end
function Region:HookScript(name, fn)
    local before = self._scripts[name]
    self._scripts[name] = function(...) if before then before(...) end fn(...) end
end
function Region:GetStringWidth() return #(self._text or "") * 6 end
function Region:GetUnboundedStringWidth() return #(self._text or "") * 6 end
function Region:GetStringHeight() return 12 end
function Region:GetLeft() local l = self:Rect(); return l / self:Scale() end
function Region:GetTop() local _, t = self:Rect(); return (Client.UI_HEIGHT - t) / self:Scale() end
function Region:GetRight() local _, _, r = self:Rect(); return r / self:Scale() end
function Region:GetBottom() local _, _, _, b = self:Rect(); return (Client.UI_HEIGHT - b) / self:Scale() end
function Region:GetPoint() for point, p in pairs(self._points) do return point, unpack(p) end end
function Region:GetNumPoints() local n = 0; for _ in pairs(self._points) do n = n + 1 end return n end
function Region:GetFrameStrata() return "MEDIUM" end
function Region:SetAtlas(atlas) self._color, self._file = { 1, 0.85, 0.3 }, nil; self._atlas = atlas; return true end
function Region:SetVertexColor(r, g, b) if self._atlas then self._color = { r, g, b } end end
function Region:IsOwned() return false end
function Region:SetScrollChild(c) self._child = c end
function Region:GetValue() return 0 end
function Region:GetMinMaxValues() return 0, 1 end
function Region:GetVerticalScroll() return 0 end
function Region:GetVerticalScrollRange() return 0 end
function Region:GetChecked() return false end
function Region:NumLines() return 0 end
local function Child() return function(self, ...) return CreateFrame("Animation", nil, self) end end
Region.CreateAnimationGroup, Region.CreateAnimation, Region.CreateMaskTexture = Child(), Child(), function(self)
    local m = New("mask", self)
    m._shown = false
    return m
end
for _, name in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture", "GetFontString",
    "GetThumbTexture", "GetStatusBarTexture", "GetCheckedTexture" }) do
    Region[name] = function(self)
        self[name:lower()] = self[name:lower()] or self:CreateTexture(nil, "ARTWORK")
        return self[name:lower()]
    end
end
function GetCursorPosition() return -100, -100 end

-- The addon, as the game loads it.
local ns = {}
for line in io.lines(ADDON .. "RoadToSixty.toc") do
    line = line:gsub("%s+$", "")
    if line ~= "" and not line:find("^#") and line ~= "WhatsNewData.lua" then
        assert(loadfile(ADDON .. line))("RoadToSixty", ns)
    end
end
local function Fired(event, ...)
    for _, r in ipairs(Client.regions) do
        if r._scripts.OnEvent then r._scripts.OnEvent(r, event, ...) end
    end
end
local function Run(command) SlashCmdList.ROADTOSIXTY(command) end
local Print = print
print = function(...) io.stderr:write(table.concat({ ... }, " "), "\n") end
local function Frames(n, elapsed)
    for _ = 1, n do
        clock = clock + elapsed
        local due = timers
        timers = {}
        for _, t in ipairs(due) do
            if t[1] <= clock then t[2]() else timers[#timers + 1] = t end
        end
        for i = 1, #Client.regions do
            local r = Client.regions[i]
            if r._scripts.OnUpdate and r:IsVisible() then
                local ok, err = xpcall(function() r._scripts.OnUpdate(r, elapsed) end, debug.traceback)
                if not ok then errors[#errors + 1] = err end
            end
        end
    end
end
local function Check(step)
    if errors[1] then
        io.stderr:write("ERROR at ", step, ": ", errors[1], "\n")
        os.exit(1)
    end
end
Fired("ADDON_LOADED", "RoadToSixty")
Fired("PLAYER_LOGIN")
Fired("PLAYER_ENTERING_WORLD", true, false)
Check("login")
local saved = {}
Run("seed confirm")
Frames(80, 0.1)
Run("seedfriends 1")
Frames(80, 0.1)
Check("seed")
for key, v in pairs(ns.db) do saved[key] = type(v) == "table" and "table" or v end

if flags.plain then Run("tiles"); Run("tiles"); ns.Map:Open() else Run("reliefmap") end
local frame = rawget(_G, "RoadToSixtyJourneyFrame")
if flags.nodata then
    assert(not frame and not ns.ReliefProbe.on, "nothing opens without the data")
    ns.Map:Open()
    frame = rawget(_G, "RoadToSixtyJourneyFrame")
    Check("the usual map without the data")
end
Frames(30, 0.05)
Check("open")
if flags.battles then
    Run("battletest")
    Frames(5, 0.05)
    Check("battles")
end

local canvas
for _, r in ipairs(Client.regions) do
    if r._scripts.OnMouseWheel and r._clips and r._parent == frame then canvas = canvas or r end
end
local function Zoom()
    for _, r in ipairs(Client.regions) do
        if r._kind == "Frame" and r._parent == canvas and r._scale ~= 1 then return r._scale end
    end
    return 1
end
local function Click(text)
    for _, r in ipairs(Client.regions) do
        if r._widget == "Button" and r._text == text and r._scripts.OnClick then r._scripts.OnClick(r, "LeftButton") return true end
    end
    error("no button " .. text)
end
local function Report(step)
    Check(step)
    local n = {}
    for _, r in ipairs(Client.regions) do
        if r._kind == "tex" and r._file and tostring(r._file):find("Relief.Tiles") and r:IsVisible() then
            local level = r._file:match("Tiles\\(%d)")
            if level then n[level] = (n[level] or 0) + 1 end
        end
    end
    local out = {}
    for level, k in pairs(n) do out[#out + 1] = ("level %s x%d"):format(level, k) end
    table.sort(out)
    local x, y = ns.Map:WorldToCanvas(at[1], at[2], at[3])
    io.stderr:write(("%s: zoom %.1f, %s; the place at %.0f, %.0f of %.0f x %.0f\n"):format(
        step, Zoom(), table.concat(out, ", "), x, -y, canvas:GetWidth(), canvas:GetHeight()))
end
Report("opened")

-- In by the wheel to the zoom asked for, over the character's place.
local function ZoomTo(z)
    for _ = 1, 40 do
        local ratio = math.log(z / Zoom())
        if math.abs(ratio) < 0.17 then break end
        canvas._scripts.OnMouseWheel(canvas, ratio > 0 and 1 or -1)
        Frames(25, 0.05)
    end
end
local CursorWas = GetCursorPosition
function GetCursorPosition()
    local x, y = ns.Map:WorldToCanvas(at[1], at[2], at[3])
    if not x then return CursorWas() end
    local s = canvas:Scale()
    return (canvas:GetLeft() + x) * s, (canvas:GetTop() + y) * s
end
if not flags.plain then
    ZoomTo(64)
    Report("right in")
    ZoomTo(1)
    Report("out again")
end
ns.Map:JumpTo(ns.Now(), at[1], at[2], at[3], want)
Frames(40, 0.05)
ZoomTo(want)
Frames(40, 0.05)
Report("at the place")
if flags.replay then
    Click("Play")
    Frames(400, 0.05)
    Report("replaying")
    Click("Pause")
    Frames(5, 0.05)
end
for key, v in pairs(ns.db) do
    if type(v) ~= "table" and saved[key] ~= v then io.stderr:write("saved setting changed: ", key, "\n") end
end
io.stderr:write("saved cache: ", tostring(rawget(_G, "RoadToSixtyCache") ~= nil and next(RoadToSixtyCache.merged or {}) ~= nil), "\n")
print = Print
Client.Draw(canvas, flags.whole)
