local _, ns = ...

-- The flight masters of one's own side and everyone's: an icon at each, in
-- grey where the character has not learned it yet, with its name on hover.
--
-- Which are learned the game does not say reliably: C_TaxiMap's
-- GetTaxiNodesForMap has isUndiscovered for it, but on Forever that has been
-- seen false for all of them (other addons' authors report so). What does
-- know is a flight master's own window, which lists those of the whole
-- continent, so what it shows is kept for each character, and so is one just
-- found. On a continent where the character has not spoken to a flight
-- master since this was there, the game's word counts, where it tells any
-- apart; else they are grey, and the tooltip says what to do.
--
-- SmoothMapDB.learned = { [the character's GUID] = { [a flight master's
--   number] = true, seen = { [continent] = true: a window was read there } } }

local Flights = {}
ns.Flights = Flights

local FROM_FAR = 16             -- picture units a screen pixel covers, from which on none show: over the whole world there are too many
local ART = "Taxi_Frame_Yellow" -- the game's flight map has it for one that can be flown to; its outline keeps it clear over any land
local GREY, FAINT = 0.88, 0.9   -- how light one not learned is, and how solid
local NEAR = 150                -- yards within which the one just found is
-- What a flight master's window calls those one has. "DISTANT" is one that is only passed on a flight, not learned.
local LEARNED = { CURRENT = true, REACHABLE = true, UNREACHABLE = true }
local CONTINENTS = { [0] = 1415, [1] = 1414 }

local parent, ToCanvas
local points                    -- { id, name, side, c, wx, wy (in the world), x, y (on the picture), button }
local told                      -- [id] = the game says it is found; nil where it says so of all

local function Mine()
    local who = UnitGUID("player")
    if not who then return { seen = {} } end
    ns.db.learned = type(ns.db.learned) == "table" and ns.db.learned or {}
    local own = ns.db.learned[who]
    if not own then
        own = { seen = {} }
        ns.db.learned[who] = own
    end
    return own
end

-- True, false, or nil where nothing tells.
function Flights:Learned(p)
    local own = Mine()
    if own[p.id] then return true end
    if own.seen[p.c] then return false end
    if told then return told[p.id] or false end
end

-- The names in the client's language, and which are found, where the game tells them apart.
local function Ask()
    told = nil
    local found, not_ = {}, false
    if not C_TaxiMap then return end
    for _, map in pairs(CONTINENTS) do
        for _, node in ipairs(C_TaxiMap.GetTaxiNodesForMap(map) or {}) do
            local p = points[node.nodeID]
            if p then
                if node.name and node.name ~= "" then p.name = node.name end
                if node.isUndiscovered then not_ = true else found[node.nodeID] = true end
            end
        end
    end
    if not_ then told = found end
end

local function Colour(p)
    local known = Flights:Learned(p)
    if p.known == known and p.coloured then return end
    p.known, p.coloured = known, true
    p.art:SetDesaturated(not known)
    local light = known and 1 or GREY
    p.art:SetVertexColor(light, light, light)
    p.art:SetAlpha(known and 1 or FAINT)
end

local function Again()
    if not points then return end
    for _, p in pairs(points) do
        if p.button then Colour(p) end
    end
end

-- What is learned -------------------------------------------------------------------

-- At a flight master: all that the window lists as learned.
local function Read()
    local map = GetTaxiMapID and GetTaxiMapID() or C_Map.GetBestMapForUnit("player")
    if not (map and C_TaxiMap) then return end
    local own, here = Mine(), nil
    for _, node in ipairs(C_TaxiMap.GetAllTaxiNodes(map) or {}) do
        local p = ns.FLIGHT_POINTS[node.nodeID]
        local kind = TaxiNodeGetType and node.slotIndex and TaxiNodeGetType(node.slotIndex)
        local learned
        if kind then learned = LEARNED[kind] else learned = node.state ~= Enum.FlightPathState.Unreachable end
        if p and learned then
            own[node.nodeID] = true
            if kind == "CURRENT" or node.state == Enum.FlightPathState.Current then here = p[3] end
        end
    end
    if here then own.seen[here] = true end
    Again()
end

-- "New flight path discovered!": the one next to the character.
local function Found()
    local c, x, y = ns.Riders.At("player")
    if not c then return end
    local side, best, least = UnitFactionGroup("player"), nil, NEAR ^ 2
    for id, p in pairs(ns.FLIGHT_POINTS) do
        local far = p[3] == c and (p[2] == side or p[2] == "Neutral") and (p[4] - x) ^ 2 + (p[5] - y) ^ 2 or least
        if far < least then best, least = id, far end
    end
    if best then
        Mine()[best] = true
        Again()
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("TAXIMAP_OPENED")
events:RegisterEvent("UI_INFO_MESSAGE")
events:SetScript("OnEvent", function(_, event, _, text)
    if event == "TAXIMAP_OPENED" then
        Read()
    elseif text and text == ERR_NEWTAXIPATH then
        Found()
    end
end)

-- The icons -------------------------------------------------------------------------

local function Tip(self)
    local p = self.point
    ns.Tip():SetOwner(self, "ANCHOR_RIGHT")
    ns.Tip():SetText(p.name)
    if p.known then
        ns.Tip():AddLine("Flight master", 1, 1, 1)
    elseif p.known == false then
        ns.Tip():AddLine("Flight master, not learned yet", 1, 1, 1)
    else
        ns.Tip():AddLine("Flight master", 1, 1, 1)
        ns.Tip():AddLine("Speak to any flight master on this continent, and the map knows which you have learned", 0.6, 0.6, 0.6, true)
    end
    ns.Tip():AddLine("Click to look closer", 0.6, 0.6, 0.6)
    ns.Tip():Show()
end

local function Button(p)
    local button = CreateFrame("Button", nil, parent)
    button.point = p
    p.button, p.art = button, button:CreateTexture(nil, "ARTWORK")
    local over = button:CreateTexture(nil, "HIGHLIGHT")
    for _, art in ipairs({ p.art, over }) do
        art:SetAllPoints()
        art:SetAtlas(ART)
    end
    over:SetBlendMode("ADD")
    over:SetAlpha(0.35)
    button:SetScript("OnEnter", Tip)
    button:SetScript("OnLeave", function() ns.Tip():Hide() end)
    button:SetScript("OnClick", function()
        ns.Tip():Hide()
        ns.Map:GoTo(p.x, p.y, 1.2)
    end)
    button:Hide()
    Colour(p)
end

-- toCanvas gives where on parent a place of the picture is.
function Flights:Create(over, toCanvas)
    parent, ToCanvas, points = over, toCanvas, {}
    for id, p in pairs(ns.FLIGHT_POINTS) do
        -- (on the floor of a city under the ground, as the entrances are, or on a pier)
        local x, y = ns.Relief:ToPicture(p[3], p[4], p[5], ns.Places:Under(p[3], p[4], p[5]) or ns.Decks:At(p[3], p[4], p[5]))
        if x then points[id] = { id = id, name = p[1], side = p[2], c = p[3], wx = p[4], wy = p[5], x = x, y = y } end
    end
    Ask()
    self.points = points        -- (for the test)
end

-- The map is opened: the game may tell more by now.
function Flights:Open()
    if not points then return end
    Ask()
    Again()
end

-- Whether Leatrix Maps, where it is loaded, puts them on the map itself.
local function Others()
    local set = C_AddOns.IsAddOnLoaded("Leatrix_Maps") and LeaMapsDB
    return type(set) == "table" and set.ShowPointsOfInterest == "On" and set.ShowFlightPoints == "On"
end

-- What is on the map now, for the names to keep out of its way: tell(x, y, size) of each.
function Flights:Icons(tell)
    for _, p in pairs(points) do
        if p.seen then tell(p.x, p.y, p.size) end
    end
end

function Flights:Update(x1, y1, x2, y2, perPixel)
    local show = ns.db.flights and ns.Icons.Shown(FROM_FAR, perPixel) and not Others()
    -- (the sign fills nearly all of its square)
    local size = ns.Icons.Size(perPixel, "place", 0.985)
    local side = UnitFactionGroup("player")
    for _, p in pairs(points) do
        local seen = show and (p.side == side or p.side == "Neutral") and p.x > x1 and p.x < x2 and p.y > y1 and p.y < y2
            and not ns.Icons.Fogged(p.x, p.y) or false
        if seen and not p.button then Button(p) end
        if p.button then
            if p.seen ~= seen then
                p.seen = seen
                p.button:SetShown(seen)
            end
            if seen then
                if p.size ~= size then
                    p.size = size
                    p.button:SetSize(size, size)
                end
                p.button:SetPoint("CENTER", parent, "TOPLEFT", ToCanvas(p.x, p.y))
            end
        end
    end
end
