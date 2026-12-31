local _, ns = ...

-- The fog of war (#373, the website's, Jordan's pick "Sepia print"): the land
-- the character hasn't uncovered lies under an old sepia print of itself, on
-- aged paper, which burns away as they uncover it. What they have uncovered
-- is the game's own: the overlays of each zone's map that
-- C_MapExplorationInfo.GetExploredMapTextures lists (a city's land is its
-- zone's overlays'), Zephras Isle whole once any of its own are.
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
-- A part uncovered burns away as the website's does (packages/map's fog.ts):
-- the paper breaks open in many places at once, by a noise fixed to the
-- land, and the holes grow and run together, charred at their edge with a
-- line of embers along it, flickering. An addon has no shaders, so that is
-- baked in STEPS steps of four masks of ours (Fog/hole, paper, going, ember,
-- scripts/fog-masks.py), of a square of noise that repeats every TILE
-- picture units on a grid fixed to the land: a burning piece is laid as one
-- copy for each square of the grid it covers (each with its mask lying
-- exactly over its square, so pieces side by side burn as one), two steps
-- at once, the one passing evenly into the next. (One ragged hole grown from the character,
-- tried first, looked nothing like the website's in the game.) The map is
-- most often shut as land is found, so every reveal is banked until it is
-- seen: SmoothMapDB.fogLeft has, for each character, what is still paper or
-- uncovered but not yet seen burning. As the map opens, what of that is in
-- view burns; the rest stays paper until the view comes to it, then burns
-- (Jordan's ask: travel far without opening the map, and all that was found
-- burns away as it is first looked at).
--
-- Its frame lies over the water, the mist, the night, the boats and the
-- glow, so that what moves or is lit on the land is under the paper (the
-- website's rule: land not yet found is still). Names and icons are over it.
-- By night the paper keeps some of its own tone, as a map read by a candle.

local Fog = { wanted = {}, stamp = 0 }     -- stamp: another number each time other pieces show, for what lights them (Glow.lua)
ns.Fog = Fog

local MEDIA = "Interface\\AddOns\\SmoothMapAssets\\Fog\\"
local OWN = "Interface\\AddOns\\SmoothMap\\Fog\\"
local SQUARE = 4096             -- picture units a square of the pieces' index
local CANDLE = { 0.46, 0.40, 0.33 }     -- the least of its colour the paper keeps by night
local ISLE = { [2991] = 2521 }  -- an isle's map, by its continent
local SKIRT = 26                -- picture units the charred edge reaches past the paper
local CHAR = { 0.16, 0.085, 0.035, 0.9 }
local STEPS, TILE = 96, 1024    -- the masks' steps, and the picture units their square of noise repeats over (fog-masks.py)
local BURNS = 3.5               -- seconds a burn takes (fog-masks.py says, as the website's threshold rises)
local APART, ALL = 0.25, 2      -- seconds between the burns as the map opens, the nearest first, and the most they are spread over
local EMBER = { 1, 0.66, 0.26 }
local SCORCH = { 0.22, 0.10, 0.03 }

-- A burning square's copies of the piece, from the lowest: the char, at this step and the next; the paper over it at the next
-- step, and what of it goes until then; the embers, at both. (The char was laid over the paper once, and passed from step to
-- step by fading: it lost a third of its strength between each two, and the burn throbbed.) Each kind has a copy more than show,
-- where one would have to take another mask while it is seen: that one takes the step after ahead of its time, all but unseen,
-- so that a mask still on its way never shows as a flash. first: the step the first of them is at, from the one now.
local ROLES = {
    { file = "hole", first = 0, copies = 3, layer = "ARTWORK", sub = 1 },
    { file = "paper", first = 1, copies = 2, layer = "ARTWORK", sub = 2 },
    { file = "going", first = 0, copies = 2, layer = "ARTWORK", sub = 3 },
    { file = "ember", first = 0, copies = 3, layer = "OVERLAY", sub = 0 },
}
local UNSEEN = 0.004            -- how much of a copy shows that is only to be ready
local FILES = { "hole", "paper", "going", "ember" }

local min, max, floor, sqrt = math.min, math.max, math.floor, math.sqrt
local function Nothing() end

local data, parent
local keys, pieces, index, near = {}, {}, {}, {}
local known = {}                -- [uiMap] = { [an overlay's first file] = true, any = true when something of it is uncovered }
local shown = {}                -- [piece] = true for those with their texture shown
local burning = {}              -- [piece] = its burn: { t (negative while it waits), cells, again, plain }
local cells = {}                -- squares of the grid made for burns before, for the next: { textures, masks, step }
local banked = {}               -- [piece] = true: its part is uncovered, but it hasn't been seen burning yet (it stays paper, also while its burn waits)
local bankedKeys = {}           -- [part] = how many of its pieces are banked
-- The masks' files (384), each held by a small texture, so that none is first read from the disk in the middle of a burn. The
-- game reads a file only once it is drawn: held by textures that never were, each step's mask was a frame late the first time,
-- and the whole piece flashed dark (seen in Jordan's recording; the second burn had none). So each is drawn, all but unseen,
-- until the game says that it is there, and no burn goes on before all are, or WAITS seconds have passed.
local held, AT_ONCE, WAITS = 0, 16, 3
local reading, waited = {}, 0   -- those not there yet, and for how long
local seen = {}                 -- the view the pieces were last laid out for
local tint = { 1, 1, 1 }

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
        -- (a map with no overlays: whether anything of it is uncovered, at its middle. No piece needs it as the pieces are now: a
        -- city's land is its zone's overlays', and Zephras Isle has overlays)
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

-- Shows a piece's charred edge or not, only where that changes: the view is laid out in every frame of a pan.
local function Skirt(p, on)
    if p.charred == on then return end
    p.charred = on
    p.skirt:SetShown(on)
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

local function Bank(p, on)
    if (banked[p] or false) == on then return end
    banked[p] = on or nil
    local n = (bankedKeys[p.key] or 0) + (on and 1 or -1)
    bankedKeys[p.key] = n > 0 and n or nil
end

-- The pieces whose part was paper when last kept and is uncovered now are banked, to burn when first seen.
local function Collect()
    if Fog.all ~= nil then return end
    local all, guid = Left()
    local before = all and all[guid]
    if not before then return end
    for _, p in ipairs(pieces) do
        if not burning[p] and before[Name(p.key)] and not Hidden(p.key) then Bank(p, true) end
    end
end

local function Remember()
    local all, guid = Left()
    if not all or Fog.all ~= nil then return end
    -- (what was found since the view was last laid out is banked first, or it would be kept as seen, and never burn)
    if Fog.found then
        Fog.found, Fog.kindle = nil, true
        Collect()
    end
    local now = {}
    for _, key in ipairs(keys) do
        if Hidden(key) or bankedKeys[key] then now[Name(key)] = true end
    end
    all[guid] = now
end

-- A part whose burn has begun is seen, so it is no longer kept: with another part found while others still burn, Collect would
-- take it for one not seen yet, and it came back as paper and burned again.
local function Seen(key)
    local all, guid = Left()
    local before = all and all[guid]
    if before and not bankedKeys[key] then before[Name(key)] = nil end
end

-- layer: a frame in picture units over all that lives on the land, under the names.
function Fog:Create(layer)
    parent, data = layer, SmoothMapAssets and SmoothMapAssets.fog
    self.pieces, self.shown, self.burning, self.banked = pieces, shown, burning, banked     -- (for the test)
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
        -- (collected as the view is next laid out: the painted map may come back without being opened, after the flat one)
        seen.x1, Fog.again, Fog.found = nil, true, true
    end)
end

-- Whether any of a piece's box is in the view itself: those a little past it are laid out too, but nobody sees them burn.
local function InView(p)
    return p.r > seen.x1 and p.x < seen.x2 and p.b > seen.y1 and p.y < seen.y2
end

-- Burns away the banked pieces in view, the nearest first, and keeps what is still paper or banked. Each stays banked until its
-- burn begins, or those waiting their turn would be lost as the map is shut. With nothing kept for the character yet (a first
-- look), nothing is banked, so nothing burns.
function Fog:Burn()
    if not data or not ns.db.fog or Fog.all ~= nil then return end
    local x, y = ns.Map:Me()
    local list = {}
    for p in pairs(shown) do
        if banked[p] and not burning[p] and InView(p) then
            local cx = x and min(max(x, p.x), p.r) or 0
            local cy = y and min(max(y, p.y), p.b) or 0
            list[#list + 1] = { p = p, d = x and ((cx - x) ^ 2 + (cy - y) ^ 2) or 0 }
        end
    end
    table.sort(list, function(a, b) return a.d < b.d end)
    local gap = #list > 1 and min(APART, ALL / (#list - 1)) or 0
    for i, b in ipairs(list) do self:Begin(b.p, (i - 1) * gap) end
    Remember()
end

-- A square of the grid for a burn: its copies of the piece (ROLES), each cut to the square, each with its mask over the square.
local function Cell(p, x0, y0, x1, y1, cx, cy)
    local c = table.remove(cells)
    if not c then
        c = { textures = {}, masks = {}, step = {} }
        for _, role in ipairs(ROLES) do
            for n = 0, role.copies - 1 do
                local tex = ns.Soft(parent:CreateTexture(nil, role.layer, nil, role.sub))
                local m = ns.Soft(parent:CreateMaskTexture())
                tex:AddMaskTexture(m)
                if role.file == "ember" then tex:SetBlendMode("ADD") end
                tex.role, tex.n = role, n
                c.textures[#c.textures + 1], c.masks[#c.masks + 1] = tex, m
            end
        end
    end
    c.x1, c.y1, c.x2, c.y2 = x0, y0, x1, y1
    local s, px = data.size, data.px
    local u0, v0 = p.u + (x0 - p.x) / px, p.v + (y0 - p.y) / px
    local u1, v1 = p.u + (x1 - p.x) / px, p.v + (y1 - p.y) / px
    for i, tex in ipairs(c.textures) do
        tex:SetTexture(MEDIA .. p.sheet, "CLAMP", "CLAMP", "TRILINEAR")
        tex:SetTexCoord(u0 / s, u1 / s, v0 / s, v1 / s)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", parent, "TOPLEFT", x0, -y0)
        tex:SetSize(x1 - x0, y1 - y0)
        local kind = tex.role.file
        if kind == "hole" then tex:SetVertexColor(SCORCH[1], SCORCH[2], SCORCH[3])
        elseif kind ~= "ember" then tex:SetVertexColor(tint[1], tint[2], tint[3])
        else tex:SetVertexColor(EMBER[1], EMBER[2], EMBER[3]) end
        tex:Hide()
        local m = c.masks[i]
        m:ClearAllPoints()
        m:SetPoint("TOPLEFT", parent, "TOPLEFT", cx * TILE, -cy * TILE)
        m:SetSize(TILE, TILE)
        c.step[i] = nil
    end
    return c
end

-- One piece begins to burn, after wait seconds. again: it comes back once burned (developers).
function Fog:Begin(p, wait, again)
    local burn = { t = -(wait or 0), again = again, plain = self.plain }
    burning[p] = burn
    Fog.stamp = Fog.stamp + 1
    Skirt(p, false)             -- (its own charred edge goes with it: its neighbours' show, under it, as it burns)
end

-- Its squares, as it is about to begin.
local function Lay(p, burn)
    burn.cells = {}
    for cy = floor(p.y / TILE), floor((p.b - 0.01) / TILE) do
        for cx = floor(p.x / TILE), floor((p.r - 0.01) / TILE) do
            local x0, y0 = max(p.x, cx * TILE), max(p.y, cy * TILE)
            local x1, y1 = min(p.r, (cx + 1) * TILE), min(p.b, (cy + 1) * TILE)
            if x1 > x0 and y1 > y0 then burn.cells[#burn.cells + 1] = Cell(p, x0, y0, x1, y1, cx, cy) end
        end
    end
end

local function Done(p, b)
    p.tex:SetAlpha(1)
    for _, c in ipairs(b.cells or {}) do
        for _, tex in ipairs(c.textures) do tex:Hide() end
        cells[#cells + 1] = c
    end
    burning[p] = nil
    Fog.stamp = Fog.stamp + 1
    if not b.again then
        shown[p] = nil
        p.tex:Hide()
        Skirt(p, false)
    else
        p.tex:SetVertexColor(tint[1], tint[2], tint[3])
        p.tex:Show()
    end
    seen.x1, Fog.again = nil, true              -- (its neighbours' charred edges may show now)
end

-- The map is opened: what the game says is uncovered is asked again; what was uncovered since it was last kept is banked,
-- stays paper, and what of it is in view burns once the view is laid out.
function Fog:Open()
    wipe(known)
    for p, b in pairs(burning) do Done(p, b) end
    for p in pairs(banked) do Bank(p, false) end
    Collect()
    seen.x1, self.kindle, self.found = nil, true, nil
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
    if self.found then
        self.found = nil
        Collect()
        self.kindle = true
    end
    -- (switched off, what burns is gone with the rest: one still waiting for its masks would lie there until the map is shut)
    if not on then
        for p, b in pairs(burning) do Done(p, b) end
    elseif not seen.on then
        self.kindle = true      -- (switched on: what is paper now is kept, or the first part found after it would go without burning)
    end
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
                            if not wanted[p] and p.r > x1 and p.x < x2 and p.b > y1 and p.y < y2 and (Hidden(p.key) or banked[p]) then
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
            self.stamp = self.stamp + 1
            p.tex:Hide()
            Skirt(p, false)
        end
    end
    for p in pairs(wanted) do
        if not shown[p] then
            local tex = p.tex or Make(p)
            shown[p] = true
            self.stamp = self.stamp + 1
            -- (in the light of now: one out of view kept the light it had when it was last shown, and lay brighter or darker
            -- than the rest, as Jordan saw by the server's clock)
            tex:SetVertexColor(tint[1], tint[2], tint[3])
            tex:Show()
        end
    end
    for p in pairs(shown) do
        if not burning[p] then Skirt(p, Charred(p)) end
        if banked[p] and not burning[p] and InView(p) then self.kindle = true end     -- (a banked one come into view burns now)
    end
end

-- Has the game read the masks, a few a frame. True once all are there.
local function Read(elapsed)
    local all = STEPS * #FILES
    waited = waited + min(elapsed, 0.1)
    for tex in pairs(reading) do
        if not tex.IsObjectLoaded or tex:IsObjectLoaded() then
            reading[tex] = nil
            tex:Hide()
        end
    end
    for _ = 1, AT_ONCE do
        if held >= all then break end
        local tex = ns.Soft(parent:CreateTexture(nil, "BACKGROUND"))
        tex:SetTexture(OWN .. FILES[held % #FILES + 1] .. (floor(held / #FILES) + 1), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        -- (in view, or it isn't drawn: side by side, as so many on one spot would be seen)
        local w, h = (seen.x2 - seen.x1) / 26, (seen.y2 - seen.y1) / 18
        tex:SetSize(w / 8, w / 8)
        tex:SetPoint("TOPLEFT", parent, "TOPLEFT", seen.x1 + w * (held % 24 + 1), -(seen.y1 + h * (floor(held / 24) + 1)))
        tex:SetAlpha(UNSEEN)
        reading[tex] = true
        held = held + 1
    end
    if held < all or next(reading) and waited <= WAITS then return false end
    -- (nobody looks after those that never came from here on)
    for tex in pairs(reading) do
        reading[tex] = nil
        tex:Hide()
    end
    return true
end

-- One square of a burn at step k, f of the way to the next. Only what is in view.
local function Step(c, k, f, t)
    -- (seen has nothing while the view is about to be laid out again)
    local off = seen.x1 and (c.x2 < seen.x1 or c.x1 > seen.x2 or c.y2 < seen.y1 or c.y1 > seen.y2)
    -- (the embers breathe a little, slowly: more of it was a flashing)
    local glow = 0.95 + 0.05 * math.sin(t * 3.1)
    for i, tex in ipairs(c.textures) do
        local role = tex.role
        local step = k + role.first
        step = step + (tex.n - step) % role.copies
        local ahead, alpha = step - k, nil
        if off or step >= STEPS then
            alpha = nil
        elseif ahead == role.first + role.copies - 1 then
            alpha = f > 0.4 and UNSEEN or nil           -- (the one to be ready)
        elseif role.file == "ember" then
            alpha = (ahead == 0 and 1 - f or f) * glow  -- (added, so shared between the two)
        else
            alpha = ahead == 0 and 1 - f or 1           -- (the next whole, and over it the last, or what goes of it)
        end
        if alpha then
            if c.step[i] ~= step then
                c.step[i] = step
                c.masks[i]:SetTexture(OWN .. role.file .. (step + 1), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
            end
            tex:SetAlpha(alpha)
        end
        if tex:IsShown() ~= (alpha ~= nil) then tex:SetShown(alpha ~= nil) end
    end
end

-- Every frame, once the view is laid out: the burns as the map opens, the paper's colour by the light, the burns going on.
function Fog:Draw(elapsed, r, g, b)
    if not data then return end
    -- (not before any paper is in view: who has found all of it has nothing to burn, and needs none of the masks)
    if not self.ready and ns.db.fog and seen.x1 and (held > 0 or next(shown)) then self.ready = Read(elapsed) end
    if self.kindle and seen.x1 then
        self.kindle = nil
        self:Burn()
    end
    r, g, b = max(r, CANDLE[1]), max(g, CANDLE[2]), max(b, CANDLE[3])
    if r ~= tint[1] or g ~= tint[2] or b ~= tint[3] then
        tint[1], tint[2], tint[3] = r, g, b
        for p, burn in pairs(burning) do
            for _, c in ipairs(burn.cells or {}) do
                for _, tex in ipairs(c.textures) do
                    if tex.role.file == "paper" or tex.role.file == "going" then tex:SetVertexColor(r, g, b) end
                end
            end
        end
        for p in pairs(shown) do p.tex:SetVertexColor(r, g, b) end
    end
    -- (none goes on before the masks are read, and a frame that took long holds a burn up rather than skipping some of it)
    local on = self.ready and min(elapsed, 0.05) or 0
    local laid, ended, left = false, false, false
    for p, burn in pairs(burning) do
        burn.t = burn.t + on
        if burn.t > 0 and banked[p] then
            if not seen.x1 then
                burn.t = 0          -- (another has just ended, and the view is about to be laid out again: its turn is the next frame)
            elseif not InView(p) then
                -- (the view has gone on before its turn came: it stays banked, and burns when it is next seen)
                burning[p], burn.t, left = nil, 0, true
                Fog.stamp = Fog.stamp + 1
            end
        end
        if burn.t > 0 and not (burn.cells or burn.plain) then
            -- (one piece's squares a frame: all of them at once were a hitch as the map opened)
            if laid then burn.t = 0 else Lay(p, burn) end
            laid = true
        end
        if burn.t > 0 and banked[p] then
            -- (it is seen burning now: no longer paper for what is drawn over it)
            Bank(p, false)
            Seen(p.key)
            Fog.stamp = Fog.stamp + 1
        end
        local u = burn.t / BURNS
        if u >= 1 then
            Done(p, burn)
            ended = true
        elseif burn.plain then
            p.tex:SetAlpha(1 - max(0, u))
        elseif u > 0 then
            -- (the piece itself stays under its copies until they are there: nothing of it goes so early)
            if burn.t > 0.15 and p.tex:IsShown() then p.tex:Hide() end
            local at = u * (STEPS - 1)
            local k = floor(at)
            for _, c in ipairs(burn.cells) do Step(c, k, at - k, burn.t) end
        end
    end
    -- (one that gave up its turn is laid out as the rest again, or taken away)
    if left then seen.x1, Fog.again = nil, true end
    -- (kept once the last has burned, for a reload with the map open)
    if ended and next(burning) == nil then Remember() end
end

-- Whether a place on the picture lies under the paper just now, for what is drawn over it (the creatures, which are on a
-- scene over all the map): by the table's cells, a quarter of a game tile each, whose part each is.
local rows = {}                 -- [row] = { part, end, part, end, ... }, read from the table as they are asked for
local function PartAt(x, y)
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
    if col < 0 then return end
    for i = 1, #runs, 2 do
        if col < runs[i + 1] then return keys[runs[i]] end
    end
end

function Fog:Hidden(x, y)
    if not data or not ns.db.fog or not data.cells or Fog.all == false then return false end
    local key = PartAt(x, y)
    return key and (Hidden(key) or bankedKeys[key] ~= nil) or false
end

-- What of a box of the picture lies under the paper: whether any does, or comes near it, and whether any of its land is uncovered.
local NEAR = 64                 -- picture units the paper's torn and charred edge may reach past its part
function Fog:Over(x, y, w, h)
    if not data or not ns.db.fog or not data.cells or Fog.all == false then return false, true end
    local under, found = false, false
    local nx, ny = max(4, math.ceil(w / data.cell * 2)), max(4, math.ceil(h / data.cell * 2))
    for i = 0, nx do
        for k = 0, ny do
            local key = PartAt(x + w * i / nx, y + h * k / ny)
            if key and not self:Hidden(x + w * i / nx, y + h * k / ny) then found = true end
            under = under or self:Hidden(x - NEAR + (w + 2 * NEAR) * i / nx, y - NEAR + (h + 2 * NEAR) * k / ny)
        end
    end
    return under, found
end

-- The paper that lies in a box of the picture (x, y, width, height), for the glow of a zone: each piece that isn't burning (one
-- that waits its turn to is whole paper still) is laid in pool, which draws it as the paper itself is, and is noted in wanted.
function Fog:Light(pool, wanted, box)
    if not data then return end
    local s, px = data.size, data.px
    for p in pairs(shown) do
        if (not burning[p] or banked[p]) and p.r > box[1] and p.x < box[1] + box[3] and p.b > box[2] and p.y < box[2] + box[4] then
            wanted[p] = true
            if not pool.active[p] then
                -- (as the whole sheet would lie with the piece in its place, and of that the piece)
                p.part = p.part or { p.u / s, p.v / s, (p.u + p.w) / s, (p.v + p.h) / s }
                local left, top = p.x - p.u * px, p.y - p.v * px
                pool:Place(p, MEDIA .. p.sheet, 0, 1, 0, left, top, left + s * px, top + s * px, p.part)
            end
        end
    end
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
                return self:Begin(p, 0, true)
            end
        end
        return ns.Print("fog: no paper under the pointer")
    end
    if rest == "plain" then
        self.plain = not self.plain
        return ns.Print("fog: uncovered land " .. (self.plain and "fades" or "burns"))
    end
    if rest == "all" then self.all = true elseif rest == "none" then self.all = false else self.all = nil end
    for p in pairs(banked) do Bank(p, false) end
    wipe(known)
    seen.x1, self.again = nil, true
    ns.Print(("fog: %s, %d pieces"):format(self.all == nil and "as uncovered" or self.all and "all" or "none", #pieces))
end
--@end-debug@
