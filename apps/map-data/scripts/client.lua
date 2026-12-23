-- A stand-in for the game's frames, for running our own window code without
-- the game (preview.lua, preview-map.lua). It keeps where each region was put
-- and prints what shows, for preview.py to draw. It shows what our code asks
-- the game for, not what the game does with it.
--
-- Client.Draw prints "clip", "tex", "line", "fill" and "text" rows in screen
-- pixels, in drawing order, tab separated.

local PHYSICAL, UI_HEIGHT = 1080, 768

-- Frames: only what our windows use. Its own fields start with an underscore,
-- as the addon keeps fields of its own on frames. A region's place is worked out from its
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
-- Any other of the game's calls does nothing. A call starts with a verb: any
-- other capitalised name is a template's part, which isn't there.
local VERBS = {}
for verb in ("Set Get Is Can Has Enable Disable Register Unregister Add Remove Start Stop Clear Create Play Pause Raise " ..
    "Lower Lock Unlock Click Insert Highlight Update Refresh Num Reset Try Undress Desaturate Hook Rotate"):gmatch("%a+") do
    VERBS[verb] = true
end
local function Nothing() end
Region.__index = function(_, key)
    return Region[key] or type(key) == "string" and VERBS[key:match("^%u%l+") or ""] and Nothing or nil
end
local function New(kind, parent, layer, sublevel)
    order = order + 1
    local r = setmetatable({ _kind = kind, _parent = parent, _scale = 1, _shown = true, _points = {}, _order = order,
        _level = parent and parent._level or 0, _layer = layer or "ARTWORK", _sublevel = sublevel or 0, _scripts = {} }, Region)
    if kind == "Frame" and parent then r._level = parent._level + 1 end
    regions[#regions + 1] = r
    return r
end
function Region:CreateTexture(_, layer, _, sublevel) return New("tex", self, layer or "ARTWORK", sublevel) end
function Region:CreateFontString(_, layer) return New("text", self, layer) end
function Region:CreateLine(_, layer) return New("line", self, layer) end
function Region:Scale() return self._scale * (self._parent and self._parent:Scale() or 1) end
Region.GetEffectiveScale = Region.Scale
function Region:SetScale(s) self._scale = s end
function Region:SetSize(w, h) self._w, self._h = w, h end
function Region:SetFrameLevel(n) self._level = n end
function Region:GetFrameLevel() return self._level end
function Region:GetHeight() return self._h end
function Region:SetAllPoints() self._points = {}; self._all = true end
function Region:ClearAllPoints() self._points = {} end
function Region:SetPoint(point, a, b, c, d)
    local rel, relPoint, x, y = self._parent, point, 0, 0
    if type(a) == "table" then
        if type(b) == "string" then
            rel, relPoint, x, y = a, b, c or 0, d or 0
        else
            rel, x, y = a, b or 0, c or 0
        end
    elseif a then
        x, y = a, b
    end
    self._points[point] = { rel, relPoint, x, y }
end
function Region:SetStartPoint(_, _, x, y) self._sx, self._sy = x, y end
function Region:SetEndPoint(_, _, x, y) self._ex, self._ey = x, y end
function Region:SetThickness(t) self._thickness = t end
function Region:SetTexture(file) self._file, self._color = file, nil; return true end
function Region:SetTexCoord(...) self._coords = { ... } end
function Region:SetColorTexture(...) self._color, self._file = { ... }, nil end
function Region:SetDrawLayer(layer, sublevel) self._layer, self._sublevel = layer, sublevel or 0 end
function Region:SetText(text) self._text = text end
function Region:SetRotation(a) self._rotation = a end
function Region:Show() self._shown = true end
function Region:Hide() self._shown = false end
function Region:SetShown(on) self._shown = on and true or false end
function Region:IsShown() return self._shown end
function Region:IsVisible() return self._shown and (not self._parent or self._parent:IsVisible()) end
function Region:Opacity()
    return (self._alpha or 1) * (self._parent and self._parent:Opacity() or 1)
end
function Region:SetClipsChildren() self._clips = true end
function Region:SetScript(name, fn) self._scripts[name] = fn end
-- Left, top, right, bottom in screen units, down from the top.
function Region:Rect()
    if self._all then return self._parent:Rect() end
    local s, xs, ys = self:Scale(), {}, {}
    for point, p in pairs(self._points) do
        local l, t, r, b = p[1]:Rect()
        local ru, rv = Anchor(p[2])
        local u, v = Anchor(point)
        xs[u], ys[v] = l + (r - l) * ru + p[3] * s, t + (b - t) * rv - p[4] * s
    end
    local w, h = (self._w or 0) * s, (self._h or 0) * s
    local pl, pt = 0, 0
    if not (next(xs) and next(ys)) and self._parent then pl, pt = self._parent:Rect() end   -- (never placed)
    local l = xs[0] or xs[0.5] and xs[0.5] - w / 2 or xs[1] and xs[1] - w or pl
    local t = ys[0] or ys[0.5] and ys[0.5] - h / 2 or ys[1] and ys[1] - h or pt
    return l, t, xs[1] or l + w, ys[1] or t + h
end

UIParent = New("Frame")
UIParent._w, UIParent._h = UI_HEIGHT * 16 / 9, UI_HEIGHT
function UIParent:Rect() return 0, 0, self._w, self._h end
UISpecialFrames, tinsert = {}, table.insert
function CreateFrame(_, _, parent) return New("Frame", parent) end
function GetPhysicalScreenSize() return PHYSICAL * 16 / 9, PHYSICAL end
function debugprofilestop() return os.clock() * 1000 end
function GetPlayerFacing() return 0.6 end
function GetCursorPosition() return 0, 0 end

local Client = { New = New, Region = Region, regions = regions, UI_HEIGHT = UI_HEIGHT }

-- Loads the relief's data addon, as C_AddOns.LoadAddOn would.
function Client.LoadRelief()
    for _, file in ipairs({ "ReliefData.lua", "Relief.lua" }) do
        assert(loadfile("RoadToSixty_Relief/" .. file))("RoadToSixty_Relief", {})
    end
    return true
end

-- canvas: the frame everything inside a clipping frame is cut to.
function Client.Draw(canvas)
    local l, t, r, b = canvas:Rect()
    local LAYERS = { BACKGROUND = 0, BORDER = 1, ARTWORK = 2, OVERLAY = 3, HIGHLIGHT = 3 }
    local drawn = {}
    for _, region in ipairs(regions) do
        if region._kind ~= "Frame" and region._kind ~= "mask" and region._layer ~= "HIGHLIGHT" and region:IsVisible()
            and region:Opacity() > 0.02 then drawn[#drawn + 1] = region end
    end
    table.sort(drawn, function(a, c)
        local function Key(q) return (q._parent._level * 4 + LAYERS[q._layer]) * 32 + q._sublevel end
        if Key(a) ~= Key(c) then return Key(a) < Key(c) end
        return a._order < c._order
    end)
    local px = PHYSICAL / UI_HEIGHT
    local function Row(...)
        local out = { ... }
        for i, v in ipairs(out) do out[i] = type(v) == "number" and ("%.4f"):format(v) or tostring(v) end
        print(table.concat(out, "\t"))
    end
    Row("clip", l * px, t * px, r * px, b * px)
    for _, q in ipairs(drawn) do
        local frame, inside = q._parent, 0
        while frame do
            if frame._clips then inside = 1 end
            frame = frame._parent
        end
        if q._kind == "line" then
            local fl, ft = q._parent:Rect()
            local s = q:Scale()
            Row("line", inside, (fl + q._sx * s) * px, (ft - q._sy * s) * px, (fl + q._ex * s) * px, (ft - q._ey * s) * px,
                q._thickness * s * px, q._color[1], q._color[2], q._color[3], (q._color[4] or 1) * q:Opacity())
        elseif next(q._points) then
            local ql, qt, qr, qb = q:Rect()
            if q._kind == "text" then
                Row("text", inside, ql * px, qt * px, (q._text or ""):gsub("\n", " | "), nil)
            elseif q._color then
                Row("fill", inside, ql * px, qt * px, qr * px, qb * px, q._color[1], q._color[2], q._color[3],
                    (q._color[4] or 1) * q:Opacity())
            elseif q._file then
                local c = q._coords or { 0, 1, 0, 1 }
                Row("tex", inside, ql * px, qt * px, qr * px, qb * px, c[1], c[2], c[3], c[4], q._file)
            end
        end
    end
end

return Client
