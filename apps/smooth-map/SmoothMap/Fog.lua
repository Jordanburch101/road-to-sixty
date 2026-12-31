local _, ns = ...

-- The fog of war (#373, the website's, Jordan's pick "Sepia print"): the land
-- the character hasn't uncovered lies under an old sepia print of itself, on
-- aged paper, which burns away as they uncover it. What they have uncovered
-- is the game's own: the overlays of each zone's map that
-- C_MapExplorationInfo.GetExploredMapTextures lists, a zone without any
-- (the cities) once any of it is, Zephras Isle once any of it is.
--
-- Smooth Map Assets' Fog/ is the print cut into one piece for each overlay
-- (and zone without, and the isle), with the land round it that no overlay
-- covers, the sea a little way out from its coast, and no scrap smaller than
-- half a game tile (apps/web/scripts/relief/fog.py with FOG_PIECES, then the
-- assets' scripts/fog.py). Two pieces side by side overlap a pixel or two:
-- the same print under both, there is no seam. Each piece is one texture; a
-- piece not in view, or of a part uncovered, has none shown. The table's
-- form is in that script's header.
--
-- Its frame lies over the water, the mist, the night, the boats and the
-- glow, so that what moves or is lit on the land is under the paper (the
-- website's rule: land not yet found is still). Names and icons are over it.
-- By night the paper keeps some of its own tone, as a map read by a candle.

local Fog = { wanted = {} }
ns.Fog = Fog

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Fog\\"
local FADES = 1.6               -- seconds a piece takes to go once its part is uncovered while the map is open
local SQUARE = 4096             -- picture units a square of the pieces' index
local CANDLE = { 0.46, 0.40, 0.33 }     -- the least of its colour the paper keeps by night
local ISLE = { [2991] = 2521 }  -- an isle's map, by its continent

local min, max, floor = math.min, math.max, math.floor
local function Nothing() end

local data, parent
local keys, pieces, index = {}, {}, {}
local known = {}                -- [uiMap] = { [an overlay's first file] = true, any = true when something of it is uncovered }
local shown = {}                -- [piece] = true for those with their texture shown
local seen = {}                 -- the view the pieces were last laid out for
local tint = { 1, 1, 1 }
local changed                   -- what is uncovered has changed while the map was open: the pieces fade

local function Squares(x1, y1, x2, y2, fn)
    for row = max(0, floor(y1 / SQUARE)), floor(y2 / SQUARE) do
        local line = index[row]
        if line then
            for col = max(0, floor(x1 / SQUARE)), floor(x2 / SQUARE) do
                local list = line[col]
                if list then
                    for i = 1, #list do fn(list[i]) end
                end
            end
        end
    end
end

-- What the game says is uncovered of a map, kept until it says something has changed.
local function Known(map)
    local k = known[map]
    if k then return k end
    k = {}
    local api = C_MapExplorationInfo
    local ok, list = pcall(api and api.GetExploredMapTextures or Nothing, map)
    if ok and type(list) == "table" then
        for _, info in ipairs(list) do
            local file = info.fileDataIDs and info.fileDataIDs[1]
            if file then k[file], k.any = true, true end
        end
    end
    if not k.any and api and api.GetExploredAreaIDsAtPosition then
        -- (a map with no overlays, a city: whether anything of it is uncovered, at its middle)
        local ok2, ids = pcall(api.GetExploredAreaIDsAtPosition, map, CreateVector2D(0.5, 0.5))
        if ok2 and type(ids) == "table" and #ids > 0 then k.any = true end
    end
    known[map] = k
    return k
end

-- Whether a piece's part is still to be uncovered.
local function Hidden(key)
    if Fog.all ~= nil then return Fog.all end           -- (developers: /sm fog all, /sm fog none)
    if key.file then return not Known(key.map)[key.file] end
    local map = key.map or ISLE[key.isle]
    return map and not Known(map).any or false
end

local function Make(p)
    local tex = ns.Soft(parent:CreateTexture(nil, "ARTWORK"))
    tex:SetTexture(MEDIA .. p.sheet, "CLAMP", "CLAMP", "TRILINEAR")
    local s = data.size
    tex:SetTexCoord(p.u / s, (p.u + p.w) / s, p.v / s, (p.v + p.h) / s)
    tex:SetPoint("TOPLEFT", parent, "TOPLEFT", p.x, -p.y)
    tex:SetSize(p.w * data.px, p.h * data.px)
    tex:SetVertexColor(tint[1], tint[2], tint[3])
    tex:Hide()
    p.tex = tex
    return tex
end

-- layer: a frame in picture units over all that lives on the land, under the names.
function Fog:Create(layer)
    parent, data = layer, SmoothMapAssets and SmoothMapAssets.fog
    self.pieces, self.shown = pieces, shown             -- (for the test)
    if not data then return end
    for n, key in ipairs(data.keys) do keys[n] = key end
    for n, text in ipairs(data.pieces) do
        local k, sheet, u, v, w, h, x, y = text:match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),([%d.]+),([%d.]+)$")
        if k then
            local p = { key = keys[tonumber(k)], sheet = tonumber(sheet), u = tonumber(u), v = tonumber(v), w = tonumber(w), h = tonumber(h),
                x = tonumber(x), y = tonumber(y), a = 0, to = 0 }
            p.r, p.b = p.x + p.w * data.px, p.y + p.h * data.px
            if p.key then
                pieces[#pieces + 1] = p
                for row = floor(p.y / SQUARE), floor(p.b / SQUARE) do
                    index[row] = index[row] or {}
                    for col = floor(p.x / SQUARE), floor(p.r / SQUARE) do
                        index[row][col] = index[row][col] or {}
                        table.insert(index[row][col], p)
                    end
                end
            end
        end
    end
    local events = CreateFrame("Frame")
    events:RegisterEvent("MAP_EXPLORATION_UPDATED")
    events:SetScript("OnEvent", function()
        wipe(known)
        changed, seen.x1, Fog.again = true, nil, true
    end)
end

-- Whether the view is to be laid out again, for what is uncovered has changed (once).
function Fog:Again()
    local again = self.again
    self.again = nil
    return again
end

-- The map is opened: what the game says is uncovered is asked again, and shown as it is, with nothing fading.
function Fog:Open()
    wipe(known)
    changed, seen.x1 = nil, nil
    for p in pairs(shown) do p.a = p.to end
end

-- As the view moves: the pieces in it (and a little past it) whose part is still to be uncovered.
function Fog:Update(x1, y1, x2, y2)
    if not data then return end
    local on = ns.db.fog
    if seen.x1 == x1 and seen.y1 == y1 and seen.x2 == x2 and seen.y2 == y2 and seen.on == on then return end
    seen.x1, seen.y1, seen.x2, seen.y2, seen.on = x1, y1, x2, y2, on
    local w, h = (x2 - x1) * 0.25, (y2 - y1) * 0.25
    x1, y1, x2, y2 = x1 - w, y1 - h, x2 + w, y2 + h
    -- (into the one table each time, and with no function made for it: a zoom lays the view out in every frame)
    local wanted = wipe(Fog.wanted)
    if on then
        for row = max(0, floor(y1 / SQUARE)), floor(y2 / SQUARE) do
            local line = index[row]
            if line then
                for col = max(0, floor(x1 / SQUARE)), floor(x2 / SQUARE) do
                    local list = line[col]
                    if list then
                        for i = 1, #list do
                            local p = list[i]
                            if not wanted[p] and p.r > x1 and p.x < x2 and p.b > y1 and p.y < y2 and Hidden(p.key) then wanted[p] = true end
                        end
                    end
                end
            end
        end
    end
    for p in pairs(shown) do
        if not wanted[p] then
            local inView = on and p.r > x1 and p.x < x2 and p.b > y1 and p.y < y2
            if inView and changed then
                p.to = 0                                    -- (uncovered just now: it burns away)
            else
                p.to, p.a, shown[p] = 0, 0, nil
                p.tex:Hide()
            end
        end
    end
    for p in pairs(wanted) do
        if not shown[p] then
            local tex = p.tex or Make(p)
            shown[p], p.to, p.a = true, 1, 1
            tex:SetAlpha(1)
            tex:Show()
        else
            p.to = 1
        end
    end
end

-- Every frame, once the view is laid out: the paper's colour by the light, and the pieces that are going.
function Fog:Draw(elapsed, r, g, b)
    if not data then return end
    r, g, b = max(r, CANDLE[1]), max(g, CANDLE[2]), max(b, CANDLE[3])
    local recolour = r ~= tint[1] or g ~= tint[2] or b ~= tint[3]
    tint[1], tint[2], tint[3] = r, g, b
    for p in pairs(shown) do
        if recolour then p.tex:SetVertexColor(r, g, b) end
        if p.a ~= p.to then
            p.a = p.to > p.a and min(p.to, p.a + elapsed / FADES) or max(p.to, p.a - elapsed / FADES)
            if p.a <= 0 then
                shown[p] = nil
                p.tex:Hide()
            else
                -- (eased: slow to start, as paper catching)
                p.tex:SetAlpha(p.a * p.a * (3 - 2 * p.a))
            end
        end
    end
end

-- Whether a place on the picture lies under the paper just now (for what is drawn over it).
function Fog:Hidden(x, y)
    if not data or not ns.db.fog then return false end
    local found = false
    Squares(x, y, x, y, function(p)
        if not found and shown[p] and p.to > 0 and x >= p.x and x < p.r and y >= p.y and y < p.b then found = true end
    end)
    return found
end

--@debug@
-- /sm fog all, /sm fog none: every piece shown, or none, whatever is uncovered; /sm fog: as the game says.
function Fog:Command(rest)
    if rest == "all" then self.all = true elseif rest == "none" then self.all = false else self.all = nil end
    wipe(known)
    seen.x1, self.again = nil, true
    ns.Print(("fog: %s, %d pieces"):format(self.all == nil and "as uncovered" or self.all and "all" or "none", #pieces))
end
--@end-debug@
