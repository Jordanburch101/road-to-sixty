-- Runs the relief probe's own code (ReliefProbe.lua, Relief.lua, the real
-- table) against a stand-in for the game's frames, and prints what it put on
-- screen, for preview.py to draw. It shows what our code asks the game for,
-- not what the game does with it.
--
--   luajit scripts/preview.lua <map> <world x> <world y> <zoom> [flat]
--
-- from apps/map-data. The view is centred on that place, with a made-up path
-- (WALK below) on the ground. flat leaves out the height correction, to see
-- what it is for. Prints "tex", "line", "fill" and "text" rows in screen
-- pixels, in drawing order, tab separated.

local ADDON = "../addon/RoadToSixty/"
local PHYSICAL, UI_HEIGHT = 1080, 768

-- Frames: only what the probe uses. A region's place is worked out from its
-- points, each in the region's own scale, as the game's are.
local regions, order = {}, 0
local SIDE = { LEFT = { 0 }, RIGHT = { 1 }, TOP = { nil, 0 }, BOTTOM = { nil, 1 } }
local function Anchor(point)
    local u, v = 0.5, 0.5
    for name, side in pairs(SIDE) do
        if point:find(name) then u, v = side[1] or u, side[2] or v end
    end
    return u, v
end

local Region = {}
Region.__index = function(_, key)
    -- Any other of the game's calls (capitalised, unlike our fields) does nothing.
    return Region[key] or key:find("^%u") and function() end or nil
end
local function New(kind, parent, layer, sublevel)
    order = order + 1
    local r = setmetatable({ kind = kind, parent = parent, scale = 1, shown = true, points = {}, order = order,
        level = parent and parent.level or 0, layer = layer, sublevel = sublevel or 0, scripts = {} }, Region)
    if kind == "Frame" and parent then r.level = parent.level + 1 end
    regions[#regions + 1] = r
    return r
end
function Region:CreateTexture(_, layer, _, sublevel) return New("tex", self, layer or "ARTWORK", sublevel) end
function Region:CreateFontString(_, layer) return New("text", self, layer) end
function Region:CreateLine(_, layer) return New("line", self, layer) end
function Region:Scale() return self.scale * (self.parent and self.parent:Scale() or 1) end
Region.GetEffectiveScale = Region.Scale
function Region:SetScale(s) self.scale = s end
function Region:SetSize(w, h) self.w, self.h = w, h end
function Region:SetFrameLevel(n) self.level = n end
function Region:GetFrameLevel() return self.level end
function Region:GetHeight() return self.h end
function Region:SetAllPoints() self.points = {}; self.all = true end
function Region:ClearAllPoints() self.points = {} end
function Region:SetPoint(point, a, b, c, d)
    local rel, relPoint, x, y = self.parent, point, 0, 0
    if type(a) == "table" then
        rel, relPoint, x, y = a, b, c or 0, d or 0
    elseif a then
        x, y = a, b
    end
    self.points[point] = { rel, relPoint, x, y }
end
function Region:SetStartPoint(_, _, x, y) self.sx, self.sy = x, y end
function Region:SetEndPoint(_, _, x, y) self.ex, self.ey = x, y end
function Region:SetThickness(t) self.thickness = t end
function Region:SetTexture(file) self.file, self.color = file, nil; return true end
function Region:SetTexCoord(...) self.coords = { ... } end
function Region:SetColorTexture(...) self.color, self.file = { ... }, nil end
function Region:SetDrawLayer(layer, sublevel) self.layer, self.sublevel = layer, sublevel or 0 end
function Region:SetText(text) self.text = text end
function Region:SetRotation(a) self.rotation = a end
function Region:Show() self.shown = true end
function Region:Hide() self.shown = false end
function Region:SetShown(on) self.shown = on and true or false end
function Region:IsShown() return self.shown end
function Region:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function Region:SetClipsChildren() self.clips = true end
function Region:SetScript(name, fn) self.scripts[name] = fn end
-- Left, top, right, bottom in screen units, down from the top.
function Region:Rect()
    if self.all then return self.parent:Rect() end
    local s, xs, ys = self:Scale(), {}, {}
    for point, p in pairs(self.points) do
        local l, t, r, b = p[1]:Rect()
        local ru, rv = Anchor(p[2])
        local u, v = Anchor(point)
        xs[u], ys[v] = l + (r - l) * ru + p[3] * s, t + (b - t) * rv - p[4] * s
    end
    local w, h = (self.w or 0) * s, (self.h or 0) * s
    local l = xs[0] or xs[0.5] and xs[0.5] - w / 2 or xs[1] - w
    local t = ys[0] or ys[0.5] and ys[0.5] - h / 2 or ys[1] - h
    return l, t, xs[1] or l + w, ys[1] or t + h
end

UIParent = New("Frame")
UIParent.w, UIParent.h = UI_HEIGHT * 16 / 9, UI_HEIGHT
function UIParent:Rect() return 0, 0, self.w, self.h end
UISpecialFrames, tinsert = {}, table.insert
function CreateFrame(_, _, parent) return New("Frame", parent) end
function GetPhysicalScreenSize() return PHYSICAL * 16 / 9, PHYSICAL end
function debugprofilestop() return os.clock() * 1000 end
function GetPlayerFacing() return 0.6 end
function GetCursorPosition() return 0, 0 end
C_AddOns = { LoadAddOn = function(name)
    for _, file in ipairs({ "ReliefData.lua", "Relief.lua" }) do assert(loadfile(name .. "/" .. file))(name, {}) end
    return true
end }

-- What the probe takes from the rest of the addon.
local commands, WALK = {}, nil
local ns = {
    Print = function(text) io.stderr:write(text, "\n") end,
    Command = function(name, _, fn) commands[name] = fn end,
    Map = { Timelines = function() return {} end },
    char = { events = {} },
}
assert(loadfile(ADDON .. "Style.lua"))("RoadToSixty", ns)

-- A made-up walk by places on the ground, a point every 20 yards: from
-- Northshire Abbey by Goldshire, Stormwind's gate and the city to Westfall,
-- then a flight over the Burning Steppes; one up to Everlook, one through
-- Mulgore up on to Thunder Bluff, one over Zephras Isle.
WALK = {
    { m = "w", c = 0, { -8914, -133 }, { -9050, -45 }, { -9170, -80 }, { -9300, 35 }, { -9464, 62 }, { -9390, 180 },
        { -9250, 330 }, { -9110, 395 }, { -8990, 485 }, { -8850, 640 }, { -8960, 520 }, { -9110, 395 }, { -9464, 62 },
        { -9640, 330 }, { -9760, 690 }, { -9850, 910 }, { -10110, 1010 }, { -10400, 1060 }, { -10629, 1037 } },
    { m = "t", c = 0, { -10629, 1037 }, { -9500, 700 }, { -8833, 479 }, { -8300, -400 }, { -7500, -2180 } },
    { m = "w", c = 1, { -2360, -370 }, { -2000, -300 }, { -1500, -150 }, { -1300, 60 }, { -1197, 30 }, { -1250, 130 } },
    { m = "w", c = 1, { 6400, -4400 }, { 6600, -4600 }, { 6799, -4742 }, { 6720, -4640 } },
    { m = "w", c = 2991, { 2000, 1200 }, { 2300, 1100 }, { 2650, 1000 } },
}
local at = { tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3]) }
ns.Recorder = {
    Position = function() return at[1], at[2], at[3] end,
    GetPaths = function()
        local out = {}
        for _, leg in ipairs(WALK) do
            local p = { m = leg.m, c = leg.c, x = {}, y = {}, t = {} }
            for i = 2, #leg do
                local a, b = leg[i - 1], leg[i]
                local n = math.ceil(math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) / 20)
                for k = i == 2 and 0 or 1, n do
                    local j = #p.x + 1
                    p.x[j], p.y[j], p.t[j] = a[1] + (b[1] - a[1]) * k / n, a[2] + (b[2] - a[2]) * k / n, j
                end
            end
            out[#out + 1] = p
        end
        return out
    end,
}
assert(loadfile(ADDON .. "ReliefProbe.lua"))("RoadToSixty", ns)

if arg[5] == "flat" then
    C_AddOns.LoadAddOn("RoadToSixty_Relief")
    local to = RoadToSixtyRelief.ToPicture
    function RoadToSixtyRelief:ToPicture(c, x, y) return to(self, c, x, y, 0) end
end
commands.reliefprobe("")
-- "Find me" has centred the view on the place: zoom by the wheel, whose
-- steps are a fifth in and a quarter out, to the nearest to the one asked.
local canvas, content
for _, r in ipairs(regions) do
    if r.scripts.OnMouseWheel then canvas = r end
end
for _, r in ipairs(regions) do
    if r.kind == "Frame" and r.parent == canvas and r.scale ~= 1 then content = r end
end
local l, t, r, b = canvas:Rect()
function canvas:GetLeft() return l / self:Scale() end
function canvas:GetTop() return (UI_HEIGHT - t) / self:Scale() end
function GetCursorPosition() return (l + r) / 2, UI_HEIGHT - (t + b) / 2 end
local want = tonumber(arg[4])
for _ = 1, 60 do
    local z = content.scale
    if math.abs(math.log(want / z)) < 0.12 then break end
    canvas.scripts.OnMouseWheel(canvas, want > z and 1 or -1)
end
canvas.parent.scripts.OnUpdate(canvas.parent, 0.6)

local LAYERS = { BACKGROUND = 0, BORDER = 1, ARTWORK = 2, OVERLAY = 3 }
local drawn = {}
for _, region in ipairs(regions) do
    if region.kind ~= "Frame" and region:IsVisible() then drawn[#drawn + 1] = region end
end
table.sort(drawn, function(a, c)
    local function Key(q) return (q.parent.level * 4 + LAYERS[q.layer]) * 32 + q.sublevel end
    if Key(a) ~= Key(c) then return Key(a) < Key(c) end
    return a.order < c.order
end)
local px = PHYSICAL / UI_HEIGHT
local function Row(...)
    local out = { ... }
    for i, v in ipairs(out) do out[i] = type(v) == "number" and ("%.4f"):format(v) or tostring(v) end
    print(table.concat(out, "\t"))
end
Row("clip", l * px, t * px, r * px, b * px)
for _, q in ipairs(drawn) do
    local frame, inside = q.parent, 0
    while frame do
        if frame.clips then inside = 1 end
        frame = frame.parent
    end
    if q.kind == "line" then
        local fl, ft = q.parent:Rect()
        local s = q:Scale()
        Row("line", inside, (fl + q.sx * s) * px, (ft - q.sy * s) * px, (fl + q.ex * s) * px, (ft - q.ey * s) * px,
            q.thickness * s * px, q.color[1], q.color[2], q.color[3], q.color[4] or 1)
    elseif next(q.points) then
        local ql, qt, qr, qb = q:Rect()
        if q.kind == "text" then
            Row("text", inside, ql * px, qt * px, (q.text or ""):gsub("\n", " | "), nil)
        elseif q.color then
            Row("fill", inside, ql * px, qt * px, qr * px, qb * px, q.color[1], q.color[2], q.color[3])
        elseif q.file then
            local c = q.coords or { 0, 1, 0, 1 }
            Row("tex", inside, ql * px, qt * px, qr * px, qb * px, c[1], c[2], c[3], c[4], q.file)
        end
    end
end
