local _, ns = ...

-- The names on the relief map (ReliefMap.lua): the lands and the seas from
-- far off, and the zones from nearer. The same rules and numbers as Smooth
-- Map's Names.lua, which has the towns and the small places too; they are
-- left out here, where the journey's own markers stand on them.
--
-- Smooth Map Assets holds them lettered, as pictures, for the game can
-- neither space letters nor give them a glow: SmoothMapAssets.names = {
--   lands, seas = { { x, y on the picture, size, how far its lines are
--     apart, a picture for each line }, ... },
--   zones = { [uiMap] = picture } }
-- picture = { left, right, top, bottom on the sheet, how wide, how high, how
--   wide its letters are }, the last three in letters' sizes.
-- They are in English. In a client in another language, and with assets from
-- before there were any, the zones' names are plain text, in the client's.

local Names = {}
ns.ReliefNames = Names

local SHEET = "Interface\\AddOns\\SmoothMapAssets\\Living\\names"
local HIGH = 2048               -- its pixels; "_half" is the same at half the size, for names drawn small
local LAND_OUT, ZONE_IN = { 1.25, 1.75 }, { 1.25, 1.8 }     -- the zooms the lands go out over, and the zones come in over
local COMES, SLIDES = 0.18, 0.09    -- seconds one takes to come in where there was no room before, and about how many to move
local MOVES = { 0, -1, 1, -2, 2, -3, 3 }    -- the places tried for a zone's name, in steps up and down

local abs, exp, max, min = math.abs, math.exp, math.max, math.min

local parent, ToCanvas
local wide, zones = {}, {}      -- the lands and then the seas; { x, y, wide (yards), ... } a zone, the widest first
local plain                     -- true when the names are text
local shown = {}                -- [name] = true
local turn, gliding, at = 0, false, nil

local function Ramp(v, r) return min(1, max(0, (v - r[1]) / (r[2] - r[1]))) end

local function Hide(n)
    shown[n] = nil
    n.art:Hide()
end

-- x and y: right of and down from the canvas's top left; pixels: the screen's to one of its units.
local function Draw(n, x, y, size, alpha, pixels)
    if not n.art then
        n.art = parent:CreateTexture(nil, "ARTWORK")
        n.art:SetSnapToPixelGrid(false)
        n.art:SetTexelSnappingBias(0)
        n.art:SetTexCoord(n.pic[1], n.pic[2], n.pic[3], n.pic[4])
    end
    if not shown[n] then
        shown[n] = true
        n.art:Show()
    end
    n.turn = turn
    if n.pic and (n.size ~= size or n.pixels ~= pixels) then
        n.size, n.pixels = size, pixels
        n.art:SetSize(n.pic[5] * size, n.pic[6] * size)
        local file = size * pixels * n.pic[6] < (n.pic[4] - n.pic[3]) * HIGH * 0.52 and SHEET .. "_half" or SHEET
        if n.file ~= file then
            n.file = file
            n.art:SetTexture(file, "CLAMP", "CLAMP", "LINEAR")
        end
    end
    n.art:SetAlpha(alpha)
    n.art:SetPoint("CENTER", parent, "TOPLEFT", x, -y)
end

-- What is lettered already in this turn: a name that would run into one is left out until there is room.
local taken, many = {}, 0
local function Crosses(x, y, w, h)
    for i = 1, many do
        local t = taken[i]
        if x - w < t[3] and x + w > t[1] and y - h < t[4] and y + h > t[2] then return true end
    end
    return false
end
local function Take(x, y, w, h)
    many = many + 1
    local t = taken[many] or {}
    taken[many], t[1], t[2], t[3], t[4] = t, x - w, y - h, x + w, y + h
end

-- Where a zone's name goes: at its own place, or moved a little where another is. Where it went last is tried first, or it would
-- hop to and fro as the map is zoomed; and it slides there rather than jump. nil: there is no room.
local function Settle(n, x, y, w, h, step, now)
    local to
    for i = 0, #MOVES do
        local k = i == 0 and (n.went or 1) or i
        if not Crosses(x, y + MOVES[k] * step, w, h) then
            n.went, to = k, MOVES[k] * step
            break
        end
    end
    if not to then
        n.off = nil
        return
    end
    local was = n.off and n.last == turn - 1
    local passed = was and now - n.when or 0
    local off = was and n.off + (to - n.off) * (1 - exp(-passed / SLIDES)) or to
    local come = was and min(1, n.come + passed / COMES) or 0
    -- (on its way it may not cross another: it is there at once if it would)
    if abs(to - off) < 0.4 or Crosses(x, y + off, w, h) then off = to end
    Take(x, y + off, w, h)
    n.off, n.when, n.come, n.last = off, now, come, turn
    if off ~= to or come < 1 then gliding = true end
    return y + off, come
end

local function Lands(w, zoom, strength, pixels)
    local room = min(1.35, max(0.42, w / 1300)) * min(1.4, zoom) ^ 0.5
    for _, land in ipairs(wide) do
        local x, y = ToCanvas(land.x, land.y)
        local size, lines = land.size * room, land.lines
        local free = true
        for i, n in ipairs(lines) do
            n.y = -y + (i - (#lines + 1) / 2) * size * land.apart
            free = free and not Crosses(x, n.y, n.long * size / 2 + size * 0.35, size * 0.55)
        end
        if free then
            for _, n in ipairs(lines) do
                Take(x, n.y, n.long * size / 2 + size * 0.35, size * 0.55)
                Draw(n, x, n.y, size, strength * land.strength, pixels)
            end
        end
    end
end

-- The names for a view: perYard is the canvas's units to a yard, pixels the screen's to one of those.
function Names:Update(zoom, perYard, pixels)
    if not parent then return end
    local w, h, now = parent:GetWidth(), parent:GetHeight(), GetTime()
    at = at or {}
    at[1], at[2], at[3] = zoom, perYard, pixels
    turn, gliding, many = turn + 1, false, 0
    local strength = 1 - Ramp(zoom, LAND_OUT)
    if strength > 0 then Lands(w, zoom, strength, pixels) end
    local comes = wide[1] and Ramp(zoom, ZONE_IN) or 1
    for _, n in ipairs(comes > 0 and zones or {}) do
        local across = n.wide * perYard
        local s = comes * min(1, max(0, (across - 90) / 50)) * (1 - min(1, max(0, (across - 2200) / 1200)))
        local x, y = ToCanvas(n.x, n.y)
        y = -y
        if s > 0 and x > -120 and y > -30 and x < w + 120 and y < h + 30 then
            local size = plain and n.size or min(27, max(13, across / 15))
            local to, come = Settle(n, x, y, n.long * size / 2 + 7, size * 0.62, min(size * 1.2, across * 0.08), now)
            if to then Draw(n, x, to, size, s * come, pixels) end
        end
    end
    for n in pairs(shown) do
        if n.turn ~= turn then Hide(n) end
    end
end

-- Each frame the map is shown: one still on its way goes on.
function Names:Step()
    if gliding and at then self:Update(at[1], at[2], at[3]) end
end

-- frame: what they lie on, as large as the canvas. toMap: a place of the picture on the map; toCanvas: that on the frame.
function Names:Create(frame, toMap, toCanvas)
    parent, ToCanvas = frame, toCanvas
    local language = GetLocale()
    local data = (language == "enUS" or language == "enGB") and SmoothMapAssets.names or nil
    plain = data == nil
    for _, list in ipairs({ "lands", "seas" }) do
        for _, d in ipairs(data and data[list] or {}) do
            local x, y = toMap(d[1], d[2])
            local lines = {}
            for i = 5, #d do lines[#lines + 1] = { pic = d[i], long = d[i][7] } end
            wide[#wide + 1] = { x = x, y = y, size = d[3], apart = d[4], lines = lines, strength = list == "lands" and 0.95 or 0.8 }
        end
    end
    local function Zone(uiMap)
        local info = C_Map.GetMapInfo(uiMap)
        local c, middle = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(0.5, 0.5))
        local _, west = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(0, 0.5))
        if not (info and c and middle and west) then return end
        local px, py = ns.Relief:ToPicture(c, middle.x, middle.y)
        if not px then return end
        local pic = data and data.zones[uiMap]
        if data and not pic then return end
        local n = { pic = pic, wide = abs(west.y - middle.y) * 2 }
        n.x, n.y = toMap(px, py)
        if pic then
            n.long = pic[7]
        else
            n.art, n.size = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal"), 12
            n.art:SetText(info.name)
            n.art:Hide()
            n.long = n.art:GetStringWidth() / n.size
        end
        zones[#zones + 1] = n
    end
    for _, continent in ipairs({ 1414, 1415 }) do
        for _, zone in ipairs(C_Map.GetMapChildrenInfo(continent, Enum.UIMapType.Zone) or {}) do Zone(zone.mapID) end
    end
    Zone(2521)      -- Zephras Isle, on no continent
    table.sort(zones, function(a, b) return a.wide > b.wide end)
end
