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
-- the same print under both, there is no seam; their edge is torn, the same
-- for both. Each piece is one texture; a piece not in view, or of a part
-- uncovered, has none shown. The table's form is in that script's header.
--
-- Its edge is charred where it meets uncovered land: each piece is drawn a
-- second time under all of the paper, dark and a little larger (SKIRT), so
-- that where its neighbour is still paper that covers it. Only for pieces
-- with a neighbour uncovered (the table's `near`). Still, as all on land not
-- yet found is.
--
-- A part uncovered burns away: a ragged hole (Fog/hole.blp, ours, scripts/
-- fog-masks.py) grows from where the character stands across its piece, an
-- ember line along its edge and the paper browned just past it. The map is
-- most often shut as land is found, so what was uncovered since it was last
-- open burns as it opens, the nearest first: SmoothMapDB.fogLeft has, for
-- each character, what was still paper then.
--
-- Its frame lies over the water, the mist, the night, the boats and the
-- glow, so that what moves or is lit on the land is under the paper (the
-- website's rule: land not yet found is still). Names and icons are over it.
-- By night the paper keeps some of its own tone, as a map read by a candle.

local Fog = { wanted = {} }
ns.Fog = Fog

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Fog\\"
local OWN = "Interface\\AddOns\\SmoothMap\\Fog\\"
local SQUARE = 4096             -- picture units a square of the pieces' index
local CANDLE = { 0.46, 0.40, 0.33 }     -- the least of its colour the paper keeps by night
local ISLE = { [2991] = 2521 }  -- an isle's map, by its continent
local SKIRT = 26                -- picture units the charred edge reaches past the paper
local CHAR = { 0.16, 0.085, 0.035, 0.9 }
local BURNS = 2.4               -- seconds a piece takes to burn away
local APART, ALL = 0.35, 1.4    -- seconds between the burns as the map opens, and the most they are spread over
local RADIUS = 0.06             -- the hole's edge, of its mask's side (fog-masks.py)
local COVERS = 2.2              -- the mask's side at the least, of the furthest corner's distance: it lies over all the piece
local EMBER = { 1, 0.42, 0.10 }
local SCORCH = { 0.22, 0.10, 0.03 }

local min, max, floor, sqrt = math.min, math.max, math.floor, math.sqrt
local function Nothing() end

local data, parent
local keys, pieces, index, near = {}, {}, {}, {}
local known = {}                -- [uiMap] = { [an overlay's first file] = true, any = true when something of it is uncovered }
local shown = {}                -- [piece] = true for those with their texture shown
local burning = {}              -- [piece] = the burn: { x, y (where it began), t, far, masks, again }
local seen = {}                 -- the view the pieces were last laid out for
local tint = { 1, 1, 1 }
local spare = {}                -- masks of burns done, for the next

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

-- Whether a part is still to be uncovered.
local function Hidden(key)
    if Fog.all ~= nil then return Fog.all end           -- (developers: /sm fog all, /sm fog none)
    if key.file then return not Known(key.map)[key.file] end
    local map = key.map or ISLE[key.isle]
    return map and not Known(map).any or false
end

-- A part's name in what is kept between sessions: the game's own numbers, not the table's, which change with each build.
local function Name(key)
    return key.file and (key.map .. ":" .. key.file) or key.map and ("m" .. key.map) or ("i" .. tostring(key.isle))
end

local function Copy(p, layer, sub)
    local tex = ns.Soft(parent:CreateTexture(nil, layer, nil, sub))
    tex:SetTexture(MEDIA .. p.sheet, "CLAMP", "CLAMP", "TRILINEAR")
    local s = data.size
    tex:SetTexCoord(p.u / s, (p.u + p.w) / s, p.v / s, (p.v + p.h) / s)
    tex:Hide()
    return tex
end

local function Make(p)
    p.tex = Copy(p, "ARTWORK", 0)
    p.tex:SetPoint("TOPLEFT", parent, "TOPLEFT", p.x, -p.y)
    p.tex:SetSize(p.w * data.px, p.h * data.px)
    p.tex:SetVertexColor(tint[1], tint[2], tint[3])
    -- (the charred edge: under all the paper, a little larger every way)
    p.skirt = Copy(p, "BORDER", 0)
    p.skirt:SetPoint("TOPLEFT", parent, "TOPLEFT", p.x - SKIRT, -(p.y - SKIRT))
    p.skirt:SetSize(p.w * data.px + 2 * SKIRT, p.h * data.px + 2 * SKIRT)
    p.skirt:SetVertexColor(CHAR[1], CHAR[2], CHAR[3])
    p.skirt:SetAlpha(CHAR[4])
    return p.tex
end

-- Whether a piece's edge is to be charred: it has a neighbour uncovered.
local function Charred(p)
    for _, k in ipairs(p.near) do
        if not Hidden(k) then return true end
    end
    return false
end

-- What each character had still under paper when the map was last open, kept between sessions.
local function Left()
    local db = ns.db
    db.fogLeft = db.fogLeft or {}
    local guid = UnitGUID and UnitGUID("player")
    if not guid then return end
    return db.fogLeft, guid
end

local function Remember()
    local all, guid = Left()
    if not all or Fog.all ~= nil then return end
    local now = {}
    for _, key in ipairs(keys) do
        if Hidden(key) then now[Name(key)] = true end
    end
    all[guid] = now
end

-- layer: a frame in picture units over all that lives on the land, under the names.
function Fog:Create(layer)
    parent, data = layer, SmoothMapAssets and SmoothMapAssets.fog
    self.pieces, self.shown, self.burning = pieces, shown, burning     -- (for the test)
    if not data then return end
    for n, key in ipairs(data.keys) do keys[n] = key end
    for k, list in pairs(data.near or {}) do
        local mine = {}
        for n in list:gmatch("%d+") do mine[#mine + 1] = keys[tonumber(n)] end
        if keys[k] then near[keys[k]] = mine end
    end
    for _, text in ipairs(data.pieces) do
        local k, sheet, u, v, w, h, x, y = text:match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),([%d.]+),([%d.]+)$")
        if k then
            local p = { key = keys[tonumber(k)], sheet = tonumber(sheet), u = tonumber(u), v = tonumber(v), w = tonumber(w), h = tonumber(h),
                x = tonumber(x), y = tonumber(y) }
            p.r, p.b = p.x + p.w * data.px, p.y + p.h * data.px
            if p.key then
                p.near = near[p.key] or {}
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
        if parent:IsVisible() then Fog:Burn() end
        seen.x1, Fog.again = nil, true
    end)
end

-- Burns away the pieces in view whose part has been uncovered since the character last saw it (or, live, just now), the
-- nearest first, and keeps what is paper now. With nothing kept for them yet (a first look), nothing burns.
function Fog:Burn()
    if not data or not ns.db.fog or Fog.all ~= nil then return end
    local all, guid = Left()
    local before = all and all[guid]
    if before then
        local x, y = ns.Map:Me()
        local list = {}
        for p in pairs(shown) do
            if not burning[p] and before[Name(p.key)] and not Hidden(p.key) then
                local cx = x and min(max(x, p.x), p.r) or (p.x + p.r) / 2
                local cy = y and min(max(y, p.y), p.b) or (p.y + p.b) / 2
                list[#list + 1] = { p = p, x = cx, y = cy, d = x and ((cx - x) ^ 2 + (cy - y) ^ 2) or 0 }
            end
        end
        table.sort(list, function(a, b) return a.d < b.d end)
        local gap = #list > 1 and min(APART, ALL / (#list - 1)) or 0
        for i, b in ipairs(list) do self:Begin(b.p, b.x, b.y, (i - 1) * gap) end
    end
    Remember()
end

-- One piece begins to burn from x, y, after wait seconds. again: it comes back once burned (developers).
function Fog:Begin(p, x, y, wait, again)
    if self.plain then                          -- (developers, /sm fog plain: a fade, to tell a fault of the masks from the rest)
        p.skirt:Hide()
        burning[p] = { t = -(wait or 0), plain = true, again = again }
        return
    end
    local far = 0
    for _, cx in ipairs({ p.x, p.r }) do
        for _, cy in ipairs({ p.y, p.b }) do far = max(far, sqrt((cx - x) ^ 2 + (cy - y) ^ 2)) end
    end
    local masks = table.remove(spare) or {}
    for i, name in ipairs({ "hole", "scorch", "ember" }) do
        local m = masks[i] or ns.Soft(parent:CreateMaskTexture())
        -- (as the glow's masks are: its square lies over all the piece, so what is past it doesn't matter)
        m:SetTexture(OWN .. name, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        m:ClearAllPoints()
        m:SetPoint("CENTER", parent, "TOPLEFT", x, -y)
        m:SetSize(far * COVERS + 1, far * COVERS + 1)
        masks[i] = m
    end
    if not p.scorch then
        p.scorch = Copy(p, "ARTWORK", 3)
        p.scorch:SetAllPoints(p.tex)
        p.ember = Copy(p, "OVERLAY", 0)
        p.ember:SetAllPoints(p.tex)
        p.ember:SetBlendMode("ADD")
    end
    p.tex:AddMaskTexture(masks[1])
    p.scorch:AddMaskTexture(masks[2])
    p.ember:AddMaskTexture(masks[3])
    p.scorch:SetVertexColor(SCORCH[1], SCORCH[2], SCORCH[3])
    p.ember:SetVertexColor(EMBER[1], EMBER[2], EMBER[3])
    -- (its own charred edge goes with it: its neighbours' show, under it, as the hole reaches them)
    p.skirt:Hide()
    burning[p] = { x = x, y = y, t = -(wait or 0), far = far * 1.5 + 1, covers = far * COVERS + 1, masks = masks, again = again }
end

local function Done(p, b)
    if b.plain then
        p.tex:SetAlpha(1)
    else
        p.tex:RemoveMaskTexture(b.masks[1])
        p.scorch:RemoveMaskTexture(b.masks[2])
        p.ember:RemoveMaskTexture(b.masks[3])
        p.scorch:Hide()
        p.ember:Hide()
        spare[#spare + 1] = b.masks
    end
    burning[p] = nil
    if not b.again then
        shown[p] = nil
        p.tex:Hide()
        p.skirt:Hide()
    end
    seen.x1, Fog.again = nil, true              -- (its neighbours' charred edges may show now)
end

-- The map is opened: what the game says is uncovered is asked again; what was uncovered since it was last open stays
-- shown, and burns once the view is laid out.
function Fog:Open()
    wipe(known)
    for p, b in pairs(burning) do Done(p, b) end
    local all, guid = Left()
    self.before = all and all[guid]
    seen.x1, self.opened = nil, true
end

-- The map is shut: what is still paper is kept, for the burn when it next opens.
function Fog:Close()
    for p, b in pairs(burning) do Done(p, b) end
    if data and ns.db.fog then Remember() end
end

-- As the view moves: the pieces in it (and a little past it) whose part is still to be uncovered.
function Fog:Update(x1, y1, x2, y2)
    if not data then return end
    local on = ns.db.fog
    if seen.x1 == x1 and seen.y1 == y1 and seen.x2 == x2 and seen.y2 == y2 and seen.on == on then return end
    seen.x1, seen.y1, seen.x2, seen.y2, seen.on = x1, y1, x2, y2, on
    local w, h = (x2 - x1) * 0.25, (y2 - y1) * 0.25
    x1, y1, x2, y2 = x1 - w, y1 - h, x2 + w, y2 + h
    -- (as the map opens, what was paper when it was last open stays, for its burn)
    local before = self.opened and Fog.all == nil and self.before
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
                            if not wanted[p] and p.r > x1 and p.x < x2 and p.b > y1 and p.y < y2 and (Hidden(p.key) or before and before[Name(p.key)]) then
                                wanted[p] = true
                            end
                        end
                    end
                end
            end
        end
    end
    for p in pairs(shown) do
        if not wanted[p] and not burning[p] then
            shown[p] = nil
            p.tex:Hide()
            p.skirt:Hide()
        end
    end
    for p in pairs(wanted) do
        if not shown[p] then
            local tex = p.tex or Make(p)
            shown[p] = true
            tex:Show()
        end
    end
    for p in pairs(shown) do
        if not burning[p] then p.skirt:SetShown(Charred(p)) end
    end
end

-- Every frame, once the view is laid out: the burns as the map opens, the paper's colour by the light, the burns going on.
function Fog:Draw(elapsed, r, g, b)
    if not data then return end
    if self.opened and seen.x1 then
        self.opened = nil
        self:Burn()
        self.before = nil
    end
    r, g, b = max(r, CANDLE[1]), max(g, CANDLE[2]), max(b, CANDLE[3])
    if r ~= tint[1] or g ~= tint[2] or b ~= tint[3] then
        tint[1], tint[2], tint[3] = r, g, b
        for p in pairs(shown) do p.tex:SetVertexColor(r, g, b) end
    end
    for p, burn in pairs(burning) do
        burn.t = burn.t + elapsed
        local t = burn.t / BURNS
        if t >= 1 then
            Done(p, burn)
        elseif burn.plain then
            p.tex:SetAlpha(1 - max(0, t))
        elseif t > 0 then
            -- (slow to catch, then quicker, as paper does)
            local side = max(burn.covers, burn.far * t ^ 1.4 / RADIUS)
            for _, m in ipairs(burn.masks) do m:SetSize(side, side) end
            if not p.ember:IsShown() then
                p.scorch:Show()
                p.ember:Show()
            end
            p.ember:SetAlpha(min(1, 4 * (1 - t)))       -- (the embers die down at the end)
        end
    end
end

-- Whether a place on the picture lies under the paper just now, for what is drawn over it (the creatures, which are on a
-- scene over all the map): by the table's cells, a quarter of a game tile each, whose part each is.
local rows = {}                 -- [row] = { part, end, part, end, ... }, read from the table as they are asked for
function Fog:Hidden(x, y)
    if not data or not ns.db.fog or not data.cells or Fog.all == false then return false end
    local row, col = floor(y / data.cell), floor(x / data.cell)
    local runs = rows[row]
    if not runs then
        runs = {}
        for part, ends in (data.cells[row] or ""):gmatch("(%d+):(%d+)") do
            runs[#runs + 1] = tonumber(part)
            runs[#runs + 1] = tonumber(ends)
        end
        rows[row] = runs
    end
    if col < 0 then return false end
    for i = 1, #runs, 2 do
        if col < runs[i + 1] then
            local key = keys[runs[i]]
            return key and Hidden(key) or false
        end
    end
    return false
end

-- How much of what flies there still shows, 1 to 0, eased: one going over land not yet found fades out (one.veiled is its
-- own, kept on it, now the time).
local VEILS = 0.5               -- seconds it takes
function Fog:Veil(one, x, y, now)
    local to = self:Hidden(x, y) and 0 or 1
    local was, at = one.veiled or to, one.veiledAt or now
    local step = (now - at) / VEILS
    local v = to > was and min(to, was + step) or max(to, was - step)
    one.veiled, one.veiledAt = v, now
    return v * v * (3 - 2 * v)
end

-- Whether the view is to be laid out again (once): what is uncovered has changed, or a burn has ended.
function Fog:Again()
    local again = self.again
    self.again = nil
    return again
end

--@debug@
-- /sm fog all, /sm fog none: every piece shown, or none, whatever is uncovered; /sm fog: as the game says. /sm fog burn:
-- the piece under the pointer burns away from there, and comes back. /sm fog plain: a fade in place of the burn, or back.
function Fog:Command(rest)
    if rest == "burn" then
        local x, y = ns.Map:Under()
        if not x then x, y = ns.Map:Look() end
        for p in pairs(shown) do
            if x and not burning[p] and x >= p.x and x < p.r and y >= p.y and y < p.b then
                return self:Begin(p, x, y, 0, true)
            end
        end
        return ns.Print("fog: no paper under the pointer")
    end
    if rest == "plain" then
        self.plain = not self.plain
        return ns.Print("fog: uncovered land " .. (self.plain and "fades" or "burns"))
    end
    if rest == "all" then self.all = true elseif rest == "none" then self.all = false else self.all = nil end
    wipe(known)
    seen.x1, self.again = nil, true
    ns.Print(("fog: %s, %d pieces"):format(self.all == nil and "as uncovered" or self.all and "all" or "none", #pieces))
end
--@end-debug@
