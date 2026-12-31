local _, ns = ...

-- The names on the map, as the website letters them (packages/map's
-- names.ts, whose rules and numbers these are: change both): lands and seas
-- from far off, then the zones, then towns, and close up the small places.
-- Each comes and goes softly, keeps clear of the icons and of other names by
-- moving up or down a little, and is left out where there is no room.
--
-- SmoothMapAssets.names (the assets' names.py) = {
--   lands, seas = { { x, y on the picture, size, how far its lines are
--     apart, a picture for each line }, ... },
--   zones = { [map] = picture },
--   towns, places = { dot = where the spot's picture is on the sheet,
--     { name, area (0: none), continent, x, y in the world, picture }, ... } }
-- picture = { left, right, top, bottom on the sheet, how wide, how high, how
--   wide its letters are }, the last three in letters' sizes.
--
-- Those are pictures, as the game can neither space letters nor give them a
-- glow, and in English. In a client in another language, and with assets
-- from before there were any, names are plain text, in the client's language.

local Names = {}
ns.Names = Names

local SHEET = "Interface\\AddOns\\SmoothMapAssets\\Living\\names"
local HIGH = 2048                -- its pixels; "_half" is the same at half the size, for names drawn small
local TILE = 512                -- picture units a game tile
-- The zoom each kind comes in over, and goes out over: of lands and zones in times the whole world's; of towns and places in
-- frame units a game tile.
local LAND_OUT, ZONE_IN, TOWN_IN, PLACE_IN = { 1.25, 1.75 }, { 1.25, 1.8 }, { 58, 90 }, { 230, 330 }
local COMES = 0.18              -- seconds in which one comes in where there was no room before
local SLIDES = 0.09             -- and about how many it takes to move
-- By night there is less light behind the ink: as bright as by day, the names stood out like signs.
local NIGHT, NIGHT_TOWN = { 0.5, 0.52, 0.58 }, { 0.8, 0.77, 0.81 }
local MOVES = { zone = { 0, -1, 1, -2, 2, -3, 3 }, town = { 0, 2.1, -1.2, 3.2 } }       -- the places tried: in steps, in letters' sizes

local abs, exp, max, min = math.abs, math.exp, math.max, math.min

local parent, ToCanvas
local lands, zones, towns, places = {}, {}, {}, {}
local shown = {}                -- [name] = true
local turn, gliding, at = 0, false, {}
local dark = 0
local below                     -- the line under a zone's name (Below)
local fine = 1                  -- screen pixels a frame unit

local function Ramp(v, r) return min(1, max(0, (v - r[1]) / (r[2] - r[1]))) end

-- One name's art: a picture, or text where there is none for it. size: how high its letters are, for text always the same.
local function Art(pic, text, font, size)
    if not pic then
        local art = parent:CreateFontString(nil, "ARTWORK", font)
        art:SetText(text)
        art:Hide()
        return { art = art, size = size, long = art:GetStringWidth() / size, plain = true }
    end
    return { pic = pic, long = pic[7] }
end

local function Texture(pic, layer)
    local tex = parent:CreateTexture(nil, layer)
    ns.Soft(tex)
    tex:SetTexCoord(pic[1], pic[2], pic[3], pic[4])
    tex:Hide()
    return tex
end

local function Colour(n, tex)
    if n.plain then return end
    local to = n.town and NIGHT_TOWN or NIGHT
    tex:SetVertexColor(1 + (to[1] - 1) * dark, 1 + (to[2] - 1) * dark, 1 + (to[3] - 1) * dark)
end

-- x and y: right of and down from the map's top left. back: the spot itself too.
local function Draw(n, x, y, size, alpha, spotX, spotY)
    if not n.art then n.art = Texture(n.pic, "ARTWORK") end
    if n.dot and not n.spot then
        n.spot = Texture(n.dot, "BORDER")
        n.spot:SetTexture(SHEET .. "_half", "CLAMP", "CLAMP", "LINEAR")
    end
    if not shown[n] then
        shown[n] = true
        Colour(n, n.art)
        n.art:Show()
        if n.spot then
            Colour(n, n.spot)
            n.spot:Show()
        end
    end
    n.turn = turn
    if not n.plain and n.size ~= size then
        n.size = size
        n.art:SetSize(n.pic[5] * size, n.pic[6] * size)
    end
    if n.spot and n.round ~= size then
        n.round = size
        n.spot:SetSize(size, size)
    end
    if not n.plain and (n.drawn ~= size or n.fine ~= fine) then
        n.drawn, n.fine = size, fine
        local file = size * fine * n.pic[6] < (n.pic[4] - n.pic[3]) * HIGH * 0.52 and SHEET .. "_half" or SHEET
        if n.file ~= file then
            n.file = file
            n.art:SetTexture(file, "CLAMP", "CLAMP", "LINEAR")
        end
    end
    if n.alpha ~= alpha then
        n.alpha = alpha
        n.art:SetAlpha(alpha)
        if n.spot then n.spot:SetAlpha(alpha) end
    end
    n.art:SetPoint("CENTER", parent, "TOPLEFT", x, -y)
    if n.spot then n.spot:SetPoint("CENTER", parent, "TOPLEFT", spotX, -spotY) end
end

-- What is lettered already in this turn, the lands' first: a name that would run into one is left out until there is room.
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

-- The icons, and for zones' names the towns' spots too: { x, y, half as wide }.
local spots, icons, dots = {}, 0, 0
local function Spot(n, x, y, r)
    local s = spots[n] or {}
    spots[n], s[1], s[2], s[3] = s, x, y, r
end
local function Icon(x, y, size)
    icons = icons + 1
    local cx, cy = ToCanvas(x, y)
    Spot(icons, cx, -cy, size * 0.42)
end

-- Where a name goes: at its own place, or moved a little where an icon would lie on it, or another name is. Where it went last is
-- tried first, or it would hop to and fro as the map is zoomed. nil: there is no room. It slides there rather than jump.
local function Settle(n, x, y, w, h, moves, step, upTo, now)
    local last = n.went or 1
    local best, least = nil, math.huge
    for i = 0, #moves do
        local k = i == 0 and last or i
        local to = y + moves[k] * step
        if not Crosses(x, to, w, h) then
            local under = 0
            for s = 1, upTo do
                local spot = spots[s]
                if abs(spot[1] - x) < w + spot[3] - 3 and abs(spot[2] - to) < h + spot[3] - 4 then under = under + 1 end
            end
            if under < least then best, least = k, under end
            if under == 0 then break end
        end
    end
    if not best then
        n.off = nil
        return
    end
    n.went = best
    local to = moves[best] * step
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

local function Wide(list, w, zoom, strength)
    local room = min(1.35, max(0.42, w / 1300)) * min(1.4, zoom) ^ 0.5
    for _, land in ipairs(list) do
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
                Draw(n, x, n.y, size, strength)
            end
        end
    end
end

local function Near(list, w, h, scale, size, range, now)
    local strength = Ramp(scale, range)
    if strength <= 0 then return end
    for _, n in ipairs(list) do
        local x, y = ToCanvas(n.x, n.y)
        y = -y
        if x > -120 and y > -30 and x < w + 120 and y < h + 30 then
            local tall = n.plain and n.size or size
            local to, come = Settle(n, x, y - tall * 1.05, n.long * tall / 2 + 4, tall * 0.62, MOVES.town, tall, icons, now)
            if to then Draw(n, x, to, tall, strength * 0.95 * come, x, y) end
        end
    end
end

-- zoom: frame units a picture unit; whole: that of the whole world in the window; pixels: screen pixels a frame unit.
function Names:Update(w, h, zoom, whole, pixels)
    if not parent then return end
    local db, now = ns.db, GetTime()
    at[1], at[2], at[3], at[4], at[5], fine = w, h, zoom, whole, pixels, pixels
    turn, gliding, many, icons, dots = turn + 1, false, 0, 0, 0
    local times, scale = zoom / whole, zoom * TILE
    if db.names then
        local strength = 1 - Ramp(times, LAND_OUT)
        if strength > 0 then
            Wide(lands, w, times, strength * 0.95)
            Wide(lands.seas, w, times, strength * 0.8)
        end
    end
    ns.Fleet:Icons(Icon)
    ns.Doors:Icons(Icon)
    ns.Flights:Icons(Icon)
    ns.Townsfolk:Icons(Icon)
    if db.names and (times > ZONE_IN[1] or lands.none) then
        -- (a zone's name keeps clear of the towns' spots too)
        dots = icons
        if db.towns and scale > TOWN_IN[1] then
            for _, n in ipairs(towns) do
                local x, y = ToCanvas(n.x, n.y)
                if x > -120 and y < 30 and x < w + 120 and y > -h - 30 then
                    dots = dots + 1
                    Spot(dots, x, -y, 8)
                end
            end
        end
        local comes = lands.none and 1 or Ramp(times, ZONE_IN)
        for _, n in ipairs(zones) do
            local wide = n.wide * scale
            local strength = comes * min(1, max(0, (wide - 90) / 50)) * (1 - min(1, max(0, (wide - 2200) / 1200)))
            if strength > 0 then
                local x, y = ToCanvas(n.x, n.y)
                y = -y
                if x > -120 and y > -30 and x < w + 120 and y < h + 30 then
                    local size = n.plain and n.size or min(27, max(13, wide / 15))
                    local to, come = Settle(n, x, y, n.long * size / 2 + 7, size * 0.62, MOVES.zone, min(size * 1.2, wide * 0.08), dots, now)
                    if to then
                        Draw(n, x, to, size, strength * come)
                        -- (the line under it has room of its own, from the towns)
                        if below and below.map == n.map then Take(x, to + size * 0.62 + 9, below:GetStringWidth() / 2 + 6, 9) end
                    end
                end
            end
        end
    end
    if db.towns then
        Near(towns, w, h, scale, 15.5, TOWN_IN, now)
        Near(places, w, h, scale, 14, PLACE_IN, now)
    end
    for n in pairs(shown) do
        if n.turn ~= turn then
            shown[n] = nil
            n.art:Hide()
            if n.spot then n.spot:Hide() end
        end
    end
end

-- Each frame: one still on its way goes on, and all grow darker with the evening.
function Names:Step()
    if gliding then self:Update(unpack(at)) end
    local light = ns.Living.light
    local now = light and light[4] * ns.db.night or 0
    if abs(now - dark) > 0.01 or now ~= dark and (now == 0 or now == 1) then
        dark = now
        for n in pairs(shown) do
            Colour(n, n.art)
            if n.spot then Colour(n, n.spot) end
        end
    end
end

-- A line of text under the name of a zone, by its map, so strong; without one it goes. It hangs on the name, and moves with it.
function Names:Below(map, text, strength)
    if not below then
        if not (map and text and parent) then return end
        below = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        local font, size = below:GetFont()
        if font then below:SetFont(font, size + 2, "OUTLINE") end
        below:Hide()
        self.below = below              -- (for the test)
    end
    local over
    if below.map ~= map then
        below.map, gliding = map, true          -- (the names about it make room, or come back)
    end
    if map and text and strength > 0.01 then
        for _, n in ipairs(zones) do
            if n.map == map then over = shown[n] and n.art and n or nil end
        end
    end
    below:SetShown(over ~= nil)
    if not over then return end
    if below.text ~= text then
        below.text = text
        below:SetText(text)
    end
    -- (a name's picture is half as high again as its letters)
    local lift = over.plain and 0 or (over.size or 16) * 0.32
    if below.over ~= over or below.lift ~= lift then
        below.over, below.lift = over, lift
        below:ClearAllPoints()
        below:SetPoint("TOP", over.art, "BOTTOM", 0, lift)
    end
    below:SetAlpha(strength * (over.alpha or 1))
end

-- over: the frame they lie on; toCanvas gives where on that a place of the picture is.
function Names:Create(over, toCanvas)
    parent, ToCanvas = over, toCanvas
    local data = SmoothMapAssets.names
    local language = GetLocale()
    local pictures = data and (language == "enUS" or language == "enGB")
    lands.seas, lands.none = {}, not pictures
    if pictures then
        for list, from in pairs({ [lands] = data.lands, [lands.seas] = data.seas }) do
            for _, d in ipairs(from) do
                local lines = {}
                for i = 5, #d do lines[#lines + 1] = Art(d[i]) end
                list[#list + 1] = { x = d[1], y = d[2], size = d[3], apart = d[4], lines = lines }
            end
        end
    end
    local function Zone(map)
        local info = C_Map.GetMapInfo(map)
        local c, middle = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0.5, 0.5))
        local _, west = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0, 0.5))
        if not (info and c and middle and west) then return end
        local x, y = ns.Relief:ToPicture(c, middle.x, middle.y)
        if not x then return end
        local n = Art(pictures and data.zones[map], info.name, "GameFontNormalLarge", 16)
        n.map = map
        n.x, n.y, n.wide = x, y, abs(west.y - middle.y) * 2 / (1600 / 3)
        zones[#zones + 1] = n
    end
    for _, continent in ipairs({ 1414, 1415 }) do
        for _, zone in ipairs(C_Map.GetMapChildrenInfo(continent, Enum.UIMapType.Zone) or {}) do Zone(zone.mapID) end
    end
    Zone(2521)                  -- (Zephras Isle, on no continent)
    table.sort(zones, function(a, b) return a.wide > b.wide end)
    for list, from in pairs({ [towns] = data and data.towns or {}, [places] = data and data.places or {} }) do
        for _, d in ipairs(from) do
            local name = pictures and d[1] or d[2] > 0 and C_Map.GetAreaInfo(d[2])
            local x, y = ns.Relief:ToPicture(d[3], d[4], d[5])
            if name and x then
                local n = Art(pictures and d[6], name, "GameFontNormalSmall", 11)
                n.x, n.y, n.town, n.dot, n.name = x, y, list == towns, from.dot, name
                list[#list + 1] = n
            end
        end
    end
    self.lands, self.zones, self.towns, self.places, self.shown = lands, zones, towns, places, shown       -- (for the test)
end
