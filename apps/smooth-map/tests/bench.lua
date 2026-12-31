-- What Smooth Map costs, out of the game: the addon's own files and the assets' own tables, on a stand-in for the game's
-- frames that does nothing but count. From apps/smooth-map, with Smooth Map Assets built beside it:
--
--   luajit -joff tests/bench.lua [name]        all the scenes, or those with name in theirs
--
-- For each: the Lua's own time a frame (at rest and at worst), the rubbish it leaves, how often it calls the game and how
-- many of those calls set what was set already, and how many times over the window is painted ("layers": what the graphics
-- card has to do). Compare two runs on one computer: the game's Lua and its calls are slower than these.
-- (the assets' tables aren't in the repo: SMOOTH_MAP_ASSETS names the folder of an installed Smooth Map Assets instead)
local ASSETS, OWN = (os.getenv("SMOOTH_MAP_ASSETS") or "../smooth-map-assets/SmoothMapAssets"):gsub("[/\\]*$", "") .. "/", "SmoothMap/"
local WIDE, HIGH, SCALE, SCREEN = 1300, 860, 0.64, 1440      -- the map in its window, the interface's scale, the screen's height
local FPS, only = 60, arg and arg[1]

-- (os.clock goes by whole milliseconds on Windows)
local Clock = os.clock
local found, ffi = pcall(require, "ffi")
if found and ffi.os == "Windows" then
    ffi.cdef("int QueryPerformanceCounter(int64_t *); int QueryPerformanceFrequency(int64_t *);")
    local at = ffi.new("int64_t[1]")
    ffi.C.QueryPerformanceFrequency(at)
    local every = tonumber(at[0])
    Clock = function() ffi.C.QueryPerformanceCounter(at) return tonumber(at[0]) / every end
end

-- The game -----------------------------------------------------------------------------------------------------------
local now, cursor = 1000, { 0, 0 }
local counting, calls, same, by = false, 0, 0, {}
local textures, pictures = {}, {}
local Object = {}
local function New(kind, parent)
    local o = setmetatable({ kind = kind, parent = parent, shown = true, scale = 1, level = 1, w = 0, h = 0, points = {}, set = {}, children = {}, regions = {}, scripts = {} }, Object)
    if kind == "Texture" then textures[#textures + 1] = o end
    if kind == "Texture" or kind == "Mask" then pictures[#pictures + 1] = o end
    return o
end
local real = {}
local QUIET = { "RegisterEvent", "UnregisterAllEvents", "SetScript", "HookScript", "EnableMouse" }
for _, name in ipairs(QUIET) do real[name] = function() end end
function real:SetScript(name, fn) self.scripts[name] = fn end
function real:HookScript(name, fn)          -- (after what was there, as the game's)
    local was = self.scripts[name]
    self.scripts[name] = was and function(...) was(...) fn(...) end or fn
end
function real:GetWidth() return self.w end
function real:GetHeight() return self.h end
function real:GetSize() return self.w, self.h end
function real:SetSize(w, h) self.w, self.h = w, h end
function real:GetScale() return self.scale end
function real:IsObjectLoaded() return true end
function real:SetScale(s) self.scale = s end
function real:GetEffectiveScale()
    local s, o = 1, self
    while o do s, o = s * o.scale, o.parent end
    return s
end
function real:GetLeft() return 0 end
function real:GetTop() return self.h end
function real:Show() self.shown = true end
function real:Hide() self.shown = false end
function real:SetShown(on) self.shown = on and true or false end
function real:IsShown() return self.shown end
function real:IsVisible() local o = self while o do if not o.shown then return false end o = o.parent end return true end
function real:IsMouseOver() return true end
function real:SetAlpha(a) self.alpha = a end
function real:GetAlpha() return self.alpha or 1 end
function real:GetFrameLevel() return self.level end
function real:SetFrameLevel(n) self.level = n end
function real:SetPoint(point, to, toPoint, x, y)
    if type(to) == "number" then to, toPoint, x, y = nil, nil, to, toPoint end
    local p = self.points[point] or {}
    self.points[point], p[1], p[2], p[3], p[4] = p, to, toPoint, x or 0, y or 0
end
function real:ClearAllPoints() for _, p in pairs(self.points) do p[2] = nil end end
function real:GetNumPoints() return 0 end
function real:SetAllPoints() end
-- (a scene of the game's models: as much of one as Models.lua asks for)
function real:GetCameraForward() return 0, 0.5736, -0.8192 end
function real:GetCameraUp() return 0, 0.8192, 0.5736 end
function real:Project3DPointTo2D(x, y) return WIDE / 2, HIGH / 2 + y * 4 end
function real:CreateActor() return New("Actor", self) end
function real:IsLoaded() return true end
function real:GetNumChildren() return #self.children end
function real:GetChildren() return unpack(self.children) end
function real:GetRegions() return unpack(self.regions) end
function real:GetParent() return self.parent end
function real:GetStringWidth() return 90 end
function real:CreateTexture() local t = New("Texture", self) self.regions[#self.regions + 1] = t return t end
function real:CreateMaskTexture() return New("Mask", self) end
-- Every picture of the assets has to be told not to snap to the screen's pixels, masks too, or it shows as squares close by.
local hard = {}
function real:SetSnapToPixelGrid(on) self.soft = on == false hard[self] = nil end
function real:SetTexture(file) self.file = file if not self.soft and type(file) == "string" and file:find("SmoothMapAssets") then hard[self] = file end end
function real:CreateFontString() return New("FontString", self) end
function real:CreateLine() return New("Line", self) end
function real:AddMaskTexture(m) self.mask = m end
function real:GetNumRegions() return 0 end
function real:GetNumChildren() return 0 end
function real:GetHorizontalScroll() return 0 end
function real:GetVerticalScroll() return 0 end
function real:IsMaximized() return false end
function real:IsMouseWheelEnabled() return true end
function real:RemoveMaskTexture() self.mask = nil end
local method = {}
Object.__index = function(_, name)
    if not name:match("^[A-Z]") then return end
    local fn = method[name]
    if not fn then
        local does = real[name]
        fn = function(self, ...)
            if counting then
                calls = calls + 1
                local s = by[name] or { 0, 0 }
                by[name], s[1] = s, s[1] + 1
                if name:find("^Set") and name ~= "SetPoint" or name == "Show" or name == "Hide" then
                    local a, b, c, d = ...
                    local key = tostring(a) .. "|" .. tostring(b) .. "|" .. tostring(c) .. "|" .. tostring(d)
                    local what = (name == "Show" or name == "Hide") and "SetShown" or name
                    if what == "SetShown" then key = tostring(name == "Show" or name ~= "Hide" and a and true or false) end
                    if self.set[what] == key then same, s[2] = same + 1, s[2] + 1 end
                    self.set[what] = key
                end
            end
            if does then return does(self, ...) end
        end
        method[name] = fn
    end
    return fn
end
local function Counted(name, fn)
    return function(...)
        if counting then
            calls = calls + 1
            by[name] = by[name] or { 0, 0 }
            by[name][1] = by[name][1] + 1
        end
        return fn(...)
    end
end

C_Texture = { GetAtlasInfo = function() return {} end }
function SetItemButtonTexture() end
local walked = 0                -- how far the character has gone west, in yards
local screen = New("Frame")
screen.scale, screen.w, screen.h = SCALE, 2000, 1200
-- (what the game's templates bring along, as far as the settings ask for it)
local PARTS = { PortraitFrameTemplate = { "NineSlice", "PortraitContainer", "TitleContainer", "CloseButton" }, MinimalSliderWithSteppersTemplate = { "Slider" } }
function CreateFrame(_, _, parent, template)
    local f = New("Frame", parent or screen)
    for _, part in ipairs(PARTS[template] or {}) do f[part] = New("Frame", f) end
    if parent then parent.children[#parent.children + 1] = f end
    f.w, f.h = WIDE, HIGH
    return f
end
GetTime = function() return now end
CreateColor = function(...) return { SetRGBA = function() end, ... } end
GetLocale, UnitGUID = function() return "enUS" end, function() return "Player-1-1" end
GetServerTime = function() return math.floor(1766620800 + now) end
local clock = 12 * 60
GetGameTime = Counted("GetGameTime", function() local m = clock + math.floor((now - 1000) / 60) return math.floor(m / 60) % 24, m % 60 end)
GetPhysicalScreenSize = function() return SCREEN * 16 / 9, SCREEN end
GetCursorPosition = Counted("GetCursorPosition", function() return cursor[1], cursor[2] end)
-- (the character model asks for the weapon in hand)
GetInventoryItemID = function() end
GetPlayerFacing = function() return 1 end
GetRealZoneText = function() return "" end
UnitFactionGroup = function() return "Alliance" end
UnitLevel = function() return 30 end
UnitOnTaxi = function() return false end
IsMounted = function() return false end
InCombatLockdown = function() return false end
debugprofilestop = function() return Clock() * 1000 end
IsInRaid = function() return false end
IsIndoors = function() return false end
IsInInstance = function() return false, "none" end
GetInstanceInfo = function() return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0, 0, nil end
GetNumGroupMembers = function() return 0 end
IsModifierKeyDown = function() return false end
hooksecurefunc = function() end
GameTooltip, SlashCmdList, Enum = New("Frame"), {}, { UIMapType = { Zone = 3 } }
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
CreateVector2D = Counted("CreateVector2D", function(x, y) return { x = x, y = y } end)
-- The continents where they are, each with a net of made-up zones: [map] = { continent, left, top, right, bottom } in yards.
local maps = { [1414] = { 1, 17066, 12799, -19733, -11733 }, [1415] = { 0, 18171, 11176, -22569, -15973 }, [2521] = { 2991, 2000, 2000, -2000, -2000 } }
local zones = { [1414] = {}, [1415] = {} }
for continent, list in pairs(zones) do
    local m = maps[continent]
    for i = 0, 24 do
        local col, row, id = i % 5, math.floor(i / 5), continent * 100 + i
        local wide, high = (m[4] - m[2]) * 0.12, (m[5] - m[3]) * 0.19
        local left, top = m[2] + (m[4] - m[2]) * 0.2 + col * wide, m[3] + (m[5] - m[3]) * 0.02 + row * high
        maps[id] = { m[1], left, top, left + wide, top + high }
        list[#list + 1] = { mapID = id, name = "Zone " .. i }
    end
end
local shownMap = 1415
C_AddOns = { LoadAddOn = function() end, IsAddOnLoaded = function() return false end }
UIParent = screen
C_Map = {
    GetWorldPosFromMapPos = Counted("C_Map", function(id, at)
        local m = maps[id]
        if m then return m[1], { x = m[3] + (m[5] - m[3]) * at.y, y = m[2] + (m[4] - m[2]) * at.x } end
    end),
    GetMapPosFromWorldPos = Counted("C_Map", function(c, at, id)
        local m = maps[id]
        if m and m[1] == c then return id, { x = (at.y - m[2]) / (m[4] - m[2]), y = (at.x - m[3]) / (m[5] - m[3]) } end
    end),
    GetMapInfo = Counted("C_Map", function(id) return { mapID = id, name = "Map " .. id } end),
    GetMapChildrenInfo = function(id) return zones[id] end,
    GetMapInfoAtPosition = Counted("C_Map", function(id, x, y)
        local m = maps[id]
        local wx, wy = m[3] + (m[5] - m[3]) * y, m[2] + (m[4] - m[2]) * x
        for _, z in ipairs(zones[id] or {}) do
            local q = maps[z.mapID]
            if wy <= q[2] and wy >= q[4] and wx <= q[3] and wx >= q[5] then return z end
        end
        return { mapID = id }
    end),
    GetBestMapForUnit = Counted("C_Map", function() return 1415 end),
    GetPlayerMapPosition = Counted("C_Map", function() return { x = (62 + walked - 18171) / (-22569 - 18171), y = (-9464 - 11176) / (-15973 - 11176) } end),
    GetMapRectOnMap = function() end,
    OpenWorldMap = function(id) shownMap = id end,
}
local canvas = New("Frame", screen)
canvas.w, canvas.h = WIDE, HIGH
WorldMapFrame = New("Frame", screen)
WorldMapFrame.ScrollContainer = canvas
WorldMapFrame.BorderFrame, WorldMapFrame.QuestLog, WorldMapFrame.SidePanelToggle, WorldMapFrame.BlackoutFrame = New("Frame", WorldMapFrame), false, false, false
rawset(WorldMapFrame, "GetCanvas", function() return canvas end)
rawset(WorldMapFrame, "GetMapID", function() return shownMap end)
rawset(WorldMapFrame, "GetPinFrameLevelsManager", function() return { GetValidFrameLevel = function() return 2000 end } end)
SmoothMapDB = nil

-- The addon ------------------------------------------------------------------------------------------------------------
local function Load(file, ...) assert(loadfile(file), file)(...) end
local before = collectgarbage("count")
Load(ASSETS .. "Data.lua", "SmoothMapAssets", {})
for _, file in ipairs({ "Living", "Places", "Flyers", "Doors", "Names", "Lifts", "Lies", "Birds", "Fog" }) do
    -- (not in 1.0.0, nor the birds; the fog only in assets made for it. With no C_MapExplorationInfo here, all of it shows)
    if file ~= "Lies" and file ~= "Birds" and file ~= "Fog" or io.open(ASSETS .. file .. ".lua") then Load(ASSETS .. file .. ".lua", "SmoothMapAssets", {}) end
end
-- (the defaults first, as Core.lua has them: a file may add its own as it loads, as Townsfolk.lua does)
local ns = { defaults = {}, Print = print }
for line in io.lines(OWN .. "SmoothMap.toc") do
    local file = line:match("^(%w+%.lua)%s*$")
    if file and file ~= "Core.lua" and file ~= "Bench.lua" and not file:find("^WhatsNew") then Load(OWN .. file, "SmoothMap", ns) end
end
-- (what is new is left out: it costs nothing while the map is used, and its notes are made by the release build)
ns.WhatsNew = { Opened = function() end, Open = function() end, Close = function() end }
ns.db = { on = true, time = "server", hour = 12, water = 1, mist = 1, clouds = 1, lights = 1, night = 1, whirl = 1, slopes = 1, names = true, towns = true, fleet = true, doors = true, flights = true, flyers = true, glow = true, fog = true, inside = true, window = true, opens = "me", close = 0, follow = "off", wait = 30, leash = 15, pace = 5, ahead = 0, gears = false, wheel = "pointer", step = 4, glide = 5, find = 4, rects = {} }
-- (as Core.lua has it, but here an error is one)
ns.broken = {}
local function Broke(why) return debug.traceback(why, 2) end
function ns.Part(_, work, ...)
    local ok, a, b, c = xpcall(work, Broke, ...)
    if not ok then error(a, 0) end
    return a, b, c
end
ns.Map:Start()
local from = Clock()
WorldMapFrame.scripts.OnShow()
print(("opened in %.0f ms, %.1f MB of Lua"):format((Clock() - from) * 1000, (collectgarbage("count") - before) / 1024))
local ours = canvas.children[1]
local Step = ours.scripts.OnUpdate
do
    local worst, sum, at = 0, 0, 0
    for i = 1, 40 do
        now = now + 1 / FPS
        local t = Clock()
        Step(ours, 1 / FPS)
        t = (Clock() - t) * 1000
        sum = sum + t
        if t > worst then worst, at = t, i end
    end
    print(("its first 40 frames: %.1f ms in all, the longest %.1f ms (the %dth)"):format(sum, worst, at))
end

local function Frame()
    now = now + 1 / FPS
    Step(ours, 1 / FPS)
end

-- How many times over the window is painted by what shows of ours.
local function Layers()
    local vx, vy, zoom = ns.Map:Look()
    local x1, y1 = vx - WIDE / 2 / zoom, vy - HIGH / 2 / zoom
    local x2, y2 = vx + WIDE / 2 / zoom, vy + HIGH / 2 / zoom
    local sum, n, masked, kinds = 0, 0, 0, {}
    for _, t in ipairs(textures) do
        local a, o = t.alpha or 1, t.parent
        while o do a, o = a * (o.alpha or 1), o.parent end
        if t:IsVisible() and a > 0.004 then
            local p, q, c = t.points.TOPLEFT, t.points.BOTTOMRIGHT, t.points.CENTER
            local l, u, r, b
            if p and q and p[2] and q[2] then l, u, r, b = p[3], -p[4], q[3], -q[4]
            elseif c and t.w > 0 and c[2] == "TOPLEFT" then l, u, r, b = c[3] - t.w / 2, -c[4] - t.h / 2, c[3] + t.w / 2, -c[4] + t.h / 2 end
            if l then
                l, u, r, b = math.max(l, x1), math.max(u, y1), math.min(r, x2), math.min(b, y2)
                if r > l and b > u then
                    local part = (r - l) * (b - u) / ((x2 - x1) * (y2 - y1))
                    sum, n = sum + part, n + 1
                    if t.mask then masked = masked + part end
                    local kind = tostring(t.file or "colour"):gsub(".*SmoothMapAssets\\", ""):gsub("%d.*", "")
                    kinds[kind] = (kinds[kind] or 0) + part
                end
            end
        end
    end
    return sum, n, masked, kinds
end

-- How much the pictures take that ours hold: each file once, shown or not, as the game keeps what a texture was last given.
local sizes = {}
local function Held()
    local seen, sum, kinds = {}, 0, {}
    for _, t in ipairs(pictures) do
        local file = t.file
        if type(file) == "string" and file:find("SmoothMapAssets") and not seen[file] then
            seen[file] = true
            if not sizes[file] then
                local path = ASSETS .. file:gsub(".*SmoothMapAssets\\", ""):gsub("\\", "/")
                local f = io.open(path .. ".blp", "rb") or io.open(path, "rb")
                sizes[file] = f and f:seek("end") / 2 ^ 20 or 0
                if f then f:close() end
            end
            local kind = file:gsub(".*SmoothMapAssets\\", ""):gsub("[^\\]*$", "")
            sum, kinds[kind] = sum + sizes[file], (kinds[kind] or 0) + sizes[file]
        end
    end
    return sum, kinds
end

-- x, y: a place on the picture; act(i, of): what is done in each frame of it.
local function Scene(name, hour, x, y, zoom, act)
    if only and not name:find(only, 1, true) then return end
    clock = hour * 60 - math.floor((now - 1000) / 60)
    ns.Living.light = nil
    cursor[1], cursor[2] = (WIDE / 2) * SCALE, (HIGH / 2) * SCALE
    ns.Map:Look(x, y, zoom)
    for _ = 1, 240 do Frame() end
    local frames = 300
    local function Run(each)
        if act then ns.Map:Look(x, y, zoom) for _ = 1, 20 do Frame() end end
        for i = 1, frames do
            if act then act(i, frames) end
            each()
        end
        if act then act(0, frames) end
    end
    counting, calls, same, by = true, 0, 0, {}
    Run(Frame)
    counting = false
    local counted, again, names = calls, same, by
    collectgarbage() collectgarbage("stop")
    local kept = collectgarbage("count")
    Run(Frame)
    local rubbish = (collectgarbage("count") - kept) / frames
    collectgarbage("restart") collectgarbage()
    local best, worst = math.huge, 0
    for _ = 1, 3 do
        local most, sum = {}, 0
        Run(function()
            local t = Clock()
            Frame()
            t = Clock() - t
            most[#most + 1], sum = t, sum + t
        end)
        table.sort(most)
        best, worst = math.min(best, sum / frames), math.max(worst, most[math.floor(frames * 0.99)])
    end
    local layers, n, masked, kinds = Layers()
    print(("%-22s %7.3f ms  1%% %6.2f ms  %6.1f kB  %6.0f calls  %5.0f same  %5.1f layers (%4.1f masked) of %4d  %5.0f MB held"):format(name, best * 1000, worst * 1000, rubbish,
        counted / frames, again / frames, layers, masked, n, (Held())))
    if only then
        local list = {}
        for kind, part in pairs(kinds) do list[#list + 1] = ("%s %.1f"):format(kind, part) end
        table.sort(list)
        print("    layers: " .. table.concat(list, ", "))
        list = {}
        for kind, much in pairs(select(2, Held())) do list[#list + 1] = ("%s %.0f"):format(kind, much) end
        table.sort(list)
        print("    MB held: " .. table.concat(list, ", "))
        list = {}
        for key, v in pairs(names) do list[#list + 1] = { key, v[1] / frames, v[2] / frames } end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for i = 1, math.min(16, #list) do print(("    %-26s %8.1f a frame, %7.1f of them for nothing"):format(unpack(list[i]))) end
    end
end

local function Spot(c, x, y) return ns.Relief:ToPicture(c, x, y) end
local stormwind = { Spot(0, -8830, 620) }
local elwynn = { Spot(0, -9464, 62) }
local steppes = { Spot(0, -7900, -1600) }
local booty = { Spot(0, -14300, 480) }
local function Drag(i, of)
    if i == 0 then return ours.scripts.OnMouseUp(ours, "None") end
    if i == 1 then ours.scripts.OnMouseDown(ours, "LeftButton") end
    cursor[1], cursor[2] = cursor[1] + (i <= of / 2 and 5 or -5), cursor[2] + 2 * math.sin(i / 20)
    if i == of then ours.scripts.OnMouseUp(ours, "LeftButton") cursor[1], cursor[2] = WIDE / 2 * SCALE, HIGH / 2 * SCALE end
end
local function Wheel(i, of)
    if i > 0 and i % 12 == 0 then ours.scripts.OnMouseWheel(ours, i <= of / 2 and -1 or 1) end
end
-- The map goes along with the character, who runs, or flies.
local function Along(speed)
    return function(i)
        walked = walked + speed / 60
        if i == 1 then
            ns.db.follow, ns.db.leash, walked = "always", 0, 0
            ns.Map:Follow()
        elseif i == 0 then
            ns.db.follow, ns.db.leash, walked = "off", 15, 0
        end
    end
end
Scene("rest, noon", 12, elwynn[1], elwynn[2], 0.6)
Scene("rest, night", 23, elwynn[1], elwynn[2], 0.6)
Scene("rest, evening", 19, elwynn[1], elwynn[2], 0.6)
-- (a made-up zone given a real one's shape: it lights up, settles, goes out and comes again; and then as it stays)
local function Lit(i)
    if i == 0 then ns.GlowShapes[ns.Map:Zone(elwynn[1], elwynn[2])] = nil return end
    ns.GlowShapes[ns.Map:Zone(elwynn[1], elwynn[2])] = ns.GlowShapes[1429]
    if i % 150 == 1 then cursor[1] = cursor[1] + 4000 elseif i % 150 == 20 then cursor[1] = WIDE / 2 * SCALE end
end
Scene("zone lights up, night", 23, elwynn[1], elwynn[2], 0.3, Lit)
Scene("birds, noon", 12, 38500, 16690, 0.45)                    -- (all of them)
Scene("close, noon", 12, stormwind[1], stormwind[2], 1.8)
Scene("close, night", 23, stormwind[1], stormwind[2], 1.8)
local mine
for _, p in ipairs(ns.Places.list) do if p.name == "Fargodeep Mine" then mine = p end end
Scene("cave, night", 23, mine.x + mine.w / 2, mine.y + mine.h / 2, 3)
Scene("cave opening, night", 23, mine.x + mine.w / 2, mine.y + mine.h / 2, 3, function(i)
    if i % 100 == 0 then cursor[1] = cursor[1] + 4000 elseif i % 100 == 50 then cursor[1] = WIDE / 2 * SCALE end
end)
Scene("lifts, noon", 12, 18785, 18070, 2)
Scene("isle, night", 23, 28900, 9400, 0.8)
Scene("coast, noon", 12, booty[1], booty[2], 0.8)
Scene("lava, night", 23, steppes[1], steppes[2], 0.5)
Scene("maelstrom, noon", 12, 29300, 15700, 0.25)
Scene("whole, noon", 12, 23296, 11953, 0.03)
Scene("whole, night", 23, 23296, 11953, 0.03)
Scene("drag, noon", 12, elwynn[1], elwynn[2], 0.6, Drag)
Scene("drag, night", 23, elwynn[1], elwynn[2], 0.6, Drag)
Scene("drag far, noon", 12, 36000, 15000, 0.08, Drag)
Scene("along on foot, noon", 12, elwynn[1], elwynn[2], 0.4, Along(7))
Scene("along on a flight, noon", 12, elwynn[1], elwynn[2], 0.4, Along(30))
Scene("wheel, noon", 12, elwynn[1], elwynn[2], 0.6, Wheel)
Scene("wheel, night", 23, elwynn[1], elwynn[2], 0.6, Wheel)
for region, file in pairs(hard) do
    print(("%s of %s snaps to the screen's pixels: ns.Soft it"):format(region.kind or "one", file))
    os.exit(1)
end
