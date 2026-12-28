local _, ns = ...

-- What shows by the pointer on a boat or zeppelin, or on a place they stop,
-- where their true times are known (Timetable.lua): how long until it leaves
-- or gets there, over a line from pier to pier with the ship on it as far
-- along as it is. A place has such a line for each that stops there, on
-- which the ship comes nearer until it lies at the end of it. A frame of our
-- own, as the game's tooltip holds lines of text. (Jordan's pick of several.)
--
-- The line goes by time, not by distance: half of it is half of the wait.

local FerryTip = {}
ns.FerryTip = FerryTip

local FLEET = "Interface\\AddOns\\SmoothMapAssets\\Living\\fleet\\"
local EDGE, IN = 14, 30         -- from the frame's sides: the text, and the line's ends
local LEAST = 320               -- how wide it is at least
local HEAD, NAMES, ROW = 56, 78, 54     -- down to a ship's line and the names under it; and for a place's, from each to the next
local WHITE, GREY, GOLD = { 1, 1, 1 }, { 0.65, 0.65, 0.65 }, { 1, 0.82, 0 }

local tip, owner, write
local lines, texts = {}, {}

local function Create()
    tip = CreateFrame("Frame", nil, UIParent, "TooltipBackdropTemplate")
    tip:SetFrameStrata("TOOLTIP")
    tip:SetClampedToScreen(true)
    tip:EnableMouse(false)
    tip:Hide()
    -- (darker than the game's: thin lines and small letters are to be read over bright land)
    local dark = tip:CreateTexture(nil, "BACKGROUND", nil, 7)
    dark:SetColorTexture(0.02, 0.03, 0.06, 0.6)
    dark:SetPoint("TOPLEFT", 4, -4)
    dark:SetPoint("BOTTOMRIGHT", -4, 4)
    tip:SetScript("OnUpdate", function()
        -- (its map can be closed under the pointer)
        if owner:IsVisible() then write() else FerryTip:Hide() end
    end)
end

-- The nth text, made when it is first needed. from: which of its own points lies there, where not the same.
local function Text(n, font, text, color, point, x, y, from)
    local t = texts[n]
    if not t then
        t = tip:CreateFontString(nil, "OVERLAY")
        texts[n] = t
    end
    if t.font ~= font then
        t.font = font
        t:SetFontObject(font)
    end
    if t.text ~= text then
        t.text = text
        t:SetText(text)
    end
    t:SetTextColor(color[1], color[2], color[3])
    t:ClearAllPoints()
    t:SetPoint(from or point, tip, point, x, y)
    t:Show()
    return t
end

local function Line(n)
    local l = lines[n]
    if l then return l end
    l = { dots = {} }
    lines[n] = l
    l.way = tip:CreateTexture(nil, "ARTWORK")
    l.way:SetColorTexture(1, 1, 1, 0.22)
    l.gone = tip:CreateTexture(nil, "ARTWORK", nil, 1)
    l.gone:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.95)
    l.gone:SetPoint("LEFT", l.way)
    for i = 1, 3 do
        l.dots[i] = tip:CreateTexture(nil, "ARTWORK", nil, 3)
        l.dots[i]:SetSize(18, 18)
    end
    l.ship = tip:CreateTexture(nil, "OVERLAY", nil, 5)
    l.ship:SetSize(54, 54)
    l.ship:SetSnapToPixelGrid(false)
    l.ship:SetTexelSnappingBias(0)
    return l
end

-- The nth line, that far down: the ship as far along it as part, and a pier at each of these parts of it.
local function Draw(n, r, down, wide, part, piers)
    local l = Line(n)
    l.way:SetSize(wide, 3)
    l.way:SetPoint("TOPLEFT", IN, 1.5 - down)
    l.gone:SetSize(math.max(1, wide * part), 3)
    for i, dot in ipairs(l.dots) do
        dot:SetShown(piers[i] ~= nil)
        if piers[i] then
            if l.side ~= r.side then dot:SetAtlas("TaxiNode_Continent_" .. r.side) end
            dot:SetPoint("CENTER", l.way, "LEFT", wide * piers[i], 0)
        end
    end
    l.side = r.side
    if l.kind ~= r.kind then
        l.kind = r.kind
        -- (the first of its headings: to the right)
        l.ship:SetTexture(FLEET .. r.kind .. "_128")
        l.ship:SetTexCoord(0, 1 / 8, 0, 1 / 4)
    end
    l.ship:SetPoint("CENTER", l.way, "LEFT", wide * part, 7)
    for _, tex in ipairs({ l.way, l.gone, l.ship }) do tex:Show() end
end

-- Those left from what it showed before.
local function Rest(text, line)
    for i = text + 1, #texts do texts[i]:Hide() end
    for i = line + 1, #lines do
        local l = lines[i]
        for _, tex in ipairs({ l.way, l.gone, l.ship, unpack(l.dots) }) do tex:Hide() end
    end
end

local function WriteShip(r)
    if not r.live then return FerryTip:Hide() end
    local now = ns.Fleet.now
    local leg, part, left = ns.Timetable:Trip(r, now)
    -- From its last pier to its next. One that goes round by three has them all, from the first; on the way back to that, from there.
    local first, piers = leg, 2
    if #r.legs > 2 then first, piers = leg == #r.legs and leg or 1, 3 end
    local names, wide = {}, 0
    for i = 1, piers do names[i] = r.names[r.legs[(first + i - 2) % #r.legs + 1].stop] end
    Text(1, "GameTooltipHeaderText", part > 0 and "Arrives in" or "Leaves in", WHITE, "TOPLEFT", EDGE, -13)
    Text(2, "GameFontNormalLarge", ns.Timetable:Say(r, left), GOLD, "TOPRIGHT", -EDGE, -12)
    local long = {}
    for i, name in ipairs(names) do
        local point = i == 1 and "TOPLEFT" or i == piers and "TOPRIGHT" or "TOP"
        long[i] = Text(2 + i, "GameTooltipText", name, GREY, point, i == 1 and EDGE or i == piers and -EDGE or 0, -NAMES):GetStringWidth()
    end
    -- (as wide as it takes for them not to meet)
    if piers == 2 then wide = long[1] + long[2] + 24 else wide = 2 * math.max(long[1], long[3]) + long[2] + 24 end
    wide = math.max(LEAST, math.ceil(wide) + 2 * EDGE)
    tip:SetSize(wide, 104)
    Draw(1, r, HEAD, wide - 2 * IN, (leg - first + part) / (piers - 1), piers == 2 and { 0, 1 } or { 0, 0.5, 1 })
    Rest(2 + piers, 1)
end

-- What a place has one line for each of: where one gets to, by which route, from which of its stops.
local function WritePlace(place, ways)
    local now, wide, n = ns.Fleet.now, 0, 1
    Text(1, "GameTooltipHeaderText", place.name, WHITE, "TOPLEFT", EDGE, -13)
    local rows = 0
    for _, way in ipairs(ways) do
        local r = way.route
        if r.live then
            local down = 40 + rows * ROW
            local leaves, part = ns.Timetable:Leaves(r, way.stop, now)
            local a = Text(n + 1, "GameTooltipText", way.to, WHITE, "TOPLEFT", EDGE, -down)
            local b = Text(n + 2, "GameTooltipText", "leaves in " .. ns.Timetable:Say(r, leaves), GOLD, "TOPRIGHT", -EDGE, -down)
            wide, n, rows = math.max(wide, a:GetStringWidth() + b:GetStringWidth() + 24), n + 2, rows + 1
            way.part = part
        end
    end
    if rows == 0 then return FerryTip:Hide() end
    wide = math.max(LEAST, math.ceil(wide) + 2 * EDGE)
    tip:SetSize(wide, 44 + rows * ROW)
    rows = 0
    for _, way in ipairs(ways) do
        if way.route.live then
            rows = rows + 1
            Draw(rows, way.route, 40 + (rows - 1) * ROW + 32, wide - 2 * IN, way.part, { 1 })
        end
    end
    Rest(n, rows)
end

local function Show(frame, how)
    if not tip then Create() end
    GameTooltip:Hide()
    owner, write = frame, how
    tip:SetScale(GameTooltip:GetScale())
    tip:ClearAllPoints()
    tip:SetPoint("BOTTOMLEFT", frame, "TOPRIGHT")
    tip:Show()
    write()
end

function FerryTip:Ship(frame, r)
    Show(frame, function() WriteShip(r) end)
end

function FerryTip:Place(frame, place, ways)
    Show(frame, function() WritePlace(place, ways) end)
end

function FerryTip:Hide()
    if tip then tip:Hide() end
end

-- For the test: all it says, and how far along each of its lines the ship is.
function FerryTip:Says()
    if not (tip and tip:IsVisible()) then return end
    local out, parts = {}, {}
    for _, t in ipairs(texts) do if t:IsShown() then out[#out + 1] = t.text end end
    for _, l in ipairs(lines) do if l.ship:IsShown() then parts[#parts + 1] = l.gone:GetWidth() / l.way:GetWidth() end end
    return table.concat(out, " | "), parts, tip
end
