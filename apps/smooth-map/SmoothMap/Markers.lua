local _, ns = ...

-- Everything the game and other addons put on the world map, moved to where
-- it belongs on the painted map: quest pins, Questie's icons and walking
-- routes, HandyNotes' notes, a levelling guide's arrows.
--
-- They place things by the flat map of one zone: so far from the left, so
-- far down. On the picture the same place lies elsewhere, as it leans and
-- hills stand up in it. So each marker is hung on an anchor, a frame of ours
-- with no size that lies on the picture where the marker's place is; a pan
-- or zoom moves the picture and every marker with it, with no work for each.
-- A marker keeps its size, its look and its mouse: only its point changes.
--
-- How they come here:
--   pins (Blizzard's, HandyNotes', all that use HereBeDragons): the map
--     places each through ApplyPinPosition, which is hooked
--   icons on a pin as large as the map (Questie), and frames put on the map
--     itself: found among its children, and their own SetPoint hooked
--   lines: drawn between two places, so both ends get an anchor. Routes
--     that are pieces of artwork (Questie) are drawn anew as lines
--   layers that hold many of them (OneMoreQuest): Trays.lua
--
-- Nothing of the map's own is called or written but by hooks and by frames'
-- own methods, so that the map stays the game's (a map an addon has written
-- to may refuse in combat). Where the picture has no place for the shown map
-- (a dungeon), everything goes back to the points it had.

local Markers = {}
ns.Markers = Markers

local AWAY = -100000            -- a point nothing at which is seen

-- Pins as large as the map that hold the flat map's art: out of sight. The
-- group's arrows are flat too, so Map.lua draws them itself.
local FLAT = {
    MapExplorationPinTemplate = true, MapHighlightPinTemplate = true, FogOfWarPinTemplate = true, GroupMembersPinTemplate = true,
    WorldMapInvasionOverlayPinTemplate = true, WorldMapThreatOverlayPinTemplate = true,
}
-- Those the client draws areas in: stretched over the map's place on the
-- picture. (Right but for hills, which it can't follow.)
local AREAS = { QuestBlobPinTemplate = true, ScenarioBlobPinTemplate = true }

local map, canvas, content, area, lines
local on = false                -- the painted map is up, and has a place for the shown map
local shown, fits, across       -- the map the game shows, whether the picture has a place for it, and how many of its units one of the map's is
local layers = {}               -- the canvas, and pins as large as it that hold icons: [frame] = its own level, or true
local known = {}                -- [frame] = true: its SetPoint is hooked, or it needs nothing
local placed = {}               -- [frame] = { anchor, point = what it had, map, x, y }
local routes = {}               -- [frame] = a route drawn anew: { runs, map, thickness, color, anchors, used }
Markers.placed, Markers.routes = placed, routes         -- (for the test)

local AZEROTH, CONTINENTS = 947, { 1414, 1415 }

-- Each map's land: its continent and where its two corners are in the world, between which all is even. (To ask the game for each of
-- a thousand marks takes long enough to be felt.)
local lands = {}
local function Land(mapID)
    local land = lands[mapID]
    if not land then
        local c, a = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
        local _, b = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 1))
        land = c and a and b and { c, a.x, a.y, b.x - a.x, b.y - a.y } or nil
        lands[mapID] = land
    end
    return land
end

-- Where a place on a flat map lies on the picture, or nil.
function Markers:Spot(mapID, x, y)
    if mapID == AZEROTH then
        for _, continent in ipairs(CONTINENTS) do
            local left, right, top, bottom = C_Map.GetMapRectOnMap(continent, AZEROTH)
            if left and right > left and x >= left and x <= right and y >= top and y <= bottom then
                local px, py = self:Spot(continent, (x - left) / (right - left), (y - top) / (bottom - top))
                if px then return px, py end
            end
        end
        return
    end
    local land = Land(mapID)
    if not land then return end
    -- (north is up on a map, west to the left: the world's x goes with a map's y)
    local wx, wy = land[2] + land[4] * y, land[3] + land[5] * x
    return ns.Relief:ToPicture(land[1], wx, wy, ns.Places:Floor(land[1], wx, wy) or ns.Decks:At(land[1], wx, wy))
end

-- A map's box on the picture: left, top, right, bottom, or nil. Its ground
-- is taken as flat, as high as its middle.
function Markers:Box(mapID)
    if not mapID then return end
    if mapID == AZEROTH then return 0, 0, ns.Relief.width, ns.Relief.height end
    local c, a = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(0, 0))
    local _, b = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(1, 1))
    if not (c and a and b) then return end
    local high = ns.Relief:Height(c, (a.x + b.x) / 2, (a.y + b.y) / 2)
    if not high then return end
    local x1, y1 = ns.Relief:ToPicture(c, a.x, a.y, high)
    local x2, y2 = ns.Relief:ToPicture(c, b.x, b.y, high)
    return x1, y1, x2, y2
end

local function Lay(anchor, mapID, x, y)
    local px, py = Markers:Spot(mapID, x, y)
    anchor:ClearAllPoints()
    if px then
        anchor:SetPoint("CENTER", content, "TOPLEFT", px, -py)
    else
        anchor:SetPoint("CENTER", canvas, "TOPLEFT", AWAY, 0)
    end
end

local function Anchor()
    local anchor = CreateFrame("Frame", nil, content)
    anchor:SetSize(1, 1)
    return anchor
end

-- What is kept of a frame, with the point it had, which its owner gave it.
local function Keep(frame, point)
    local own = placed[frame]
    if not own then
        own = {}
        placed[frame] = own
    end
    own.point, own.map = point, shown
    return own
end

local function Away(frame, point)
    Keep(frame, point).away = true
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", canvas, "TOPLEFT", AWAY, 0)
end

-- x, y: its place on the shown map, 0 to 1. dx, dy: how far beside that it
-- stands, in its own units.
local function Place(frame, point, x, y, dx, dy)
    local own = Keep(frame, point)
    own.away, own.x, own.y = nil, x, y
    own.anchor = own.anchor or Anchor()
    Lay(own.anchor, shown, x, y)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", own.anchor, "CENTER", dx or 0, dy or 0)
end

-- Pins as they are on the map, not those as large as it.
function Markers:Small(pin) return placed[pin] ~= nil and placed[pin].anchor ~= nil and not placed[pin].away end

-- Pins under something of ours a controller's cursor is on are out of its reach meanwhile: the game would click them too (Pad.lua).
local dodged = {}
function Markers:Dodge(pins)
    if not pins then
        if next(dodged) then
            for own in pairs(dodged) do if own.x then Lay(own.anchor, own.map, own.x, own.y) end end
            wipe(dodged)
        end
        return
    end
    for _, pin in ipairs(pins) do
        -- (one put away already is among these again where the game has placed it anew)
        if self:Small(pin) then
            local own = placed[pin]
            dodged[own] = true
            own.anchor:ClearAllPoints()
            own.anchor:SetPoint("CENTER", canvas, "TOPLEFT", AWAY, 0)
        end
    end
end

-- The point of a frame that ties it to the flat map, if it has one.
local function FlatPoint(frame)
    for i = 1, frame:GetNumPoints() do
        local point, to, toPoint, x, y = frame:GetPoint(i)
        if layers[to] and x ~= AWAY then return { point, to, toPoint, x, y } end
    end
end

local function Large(frame)
    return (frame:GetWidth() or 0) * frame:GetScale() >= canvas:GetWidth() * 0.9
end

-- A pin the map has just placed.
local function TakePin(pin, x, y)
    local template = pin.pinTemplate
    if FLAT[template] then
        Away(pin, { "CENTER", canvas, "TOPLEFT", canvas:GetWidth() / 2, -canvas:GetHeight() / 2 })
    elseif AREAS[template] then
        Keep(pin, { "CENTER", canvas, "TOPLEFT", canvas:GetWidth() / 2, -canvas:GetHeight() / 2 })
        pin:ClearAllPoints()
        pin:SetAllPoints(area)
        ns.Pointing:Found(pin)
    elseif x and y and not Large(pin) then
        -- Pins on top of each other are nudged apart; that stays, as it is on the screen.
        local point = FlatPoint(pin)
        if not point then return end
        local scale = pin:GetScale()
        Place(pin, point, x, y, point[4] - x * canvas:GetWidth() / scale, point[5] + y * canvas:GetHeight() / scale)
    end
end

-- Lines whose ends are given from their frame's own corner: a guide's arrows.
local function TakeLines(frame, point, found)
    local w, h, scale = canvas:GetWidth(), canvas:GetHeight(), frame:GetScale()
    local own = Keep(frame, point)
    own.lines = own.lines or {}
    local x1, y1, x2, y2
    for i, line in ipairs(found) do
        local _, from, ax, ay = line:GetStartPoint()
        local _, to, bx, by = line:GetEndPoint()
        if (from or frame) == frame and (to or frame) == frame then
            local kept = own.lines[i] or { a = Anchor(), b = Anchor() }
            own.lines[i] = kept
            kept.line, kept.ends = line, { ax, ay, bx, by }
            ax, bx = (point[4] + ax) * scale / w, (point[4] + bx) * scale / w
            ay, by = -(point[5] + ay) * scale / h, -(point[5] + by) * scale / h
            Lay(kept.a, shown, ax, ay)
            Lay(kept.b, shown, bx, by)
            line:SetStartPoint("CENTER", kept.a, 0, 0)
            line:SetEndPoint("CENTER", kept.b, 0, 0)
            x1, y1, x2, y2 = math.min(ax, bx), math.min(ay, by), math.max(ax, bx), math.max(ay, by)
        end
    end
    if not x1 then return end
    -- The frame itself, which takes the mouse, lies between them.
    own.x, own.y = (x1 + x2) / 2, (y1 + y2) / 2
    own.anchor = own.anchor or Anchor()
    Lay(own.anchor, shown, own.x, own.y)
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", own.anchor, "CENTER")
end

local function LinesOf(frame)
    local found
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:IsObjectType("Line") then
            found = found or {}
            found[#found + 1] = region
        end
    end
    return found
end

-- A frame its owner has just put on the flat map.
local function Take(frame)
    local point = FlatPoint(frame)
    if not point then return end
    local found = LinesOf(frame)
    if found then return TakeLines(frame, point, found) end
    -- (where its middle is, whichever of its points was given)
    local x, y, at = point[4], point[5], point[1]
    local w, h, scale = frame:GetWidth(), frame:GetHeight(), frame:GetScale()
    if at:find("LEFT") then x = x + w / 2 elseif at:find("RIGHT") then x = x - w / 2 end
    if at:find("TOP") then y = y - h / 2 elseif at:find("BOTTOM") then y = y + h / 2 end
    if Large(frame) then return end
    -- (from whichever point of the map, or of the layer it is in, its owner measured)
    local to, from = point[2], ns.Trays.FROM[point[3]]
    local bx, by = from[1] * to:GetWidth(), from[2] * to:GetHeight()
    if to ~= canvas then bx, by = bx * to:GetScale(), by * to:GetScale() end
    Place(frame, point, (bx + x * scale) / canvas:GetWidth(), -(by + y * scale) / canvas:GetHeight())
    -- A small one whose level is under the painted map would never be seen.
    local own, level = placed[frame], frame:GetFrameLevel()
    if own and level < lines:GetFrameLevel() and w * scale <= ns.Trays.SMALL then
        own.level = level
        frame:SetFrameLevel(lines:GetFrameLevel())
    end
end

-- A route: polylines in the canvas's units, y down. Each stretch is a dark
-- line with one of the route's colour on it, tied to an anchor at each end.
local pool = {}                 -- pairs of lines not in use
local function Unroute(route)
    for _, pair in ipairs(route.used) do
        pair[1]:Hide()
        pair[2]:Hide()
        pool[#pool + 1] = pair
    end
    wipe(route.used)
end

local function Route(view)
    local route = routes[view]
    local runs = view.waypointRuns
    if not (on and runs and view:IsShown()) then return Unroute(route) end
    local thick, color, alpha = view.waypointThickness or 3, view.waypointColor or { 1, 1, 1, 1 }, view:GetAlpha()
    if route.runs ~= runs or route.map ~= shown or #route.used == 0 then
        Unroute(route)
        route.runs, route.map = runs, shown
        lines:SetScale(canvas:GetScale())       -- (a route's width is in the canvas's units)
        local w, h, n = canvas:GetWidth(), canvas:GetHeight(), 0
        for _, run in ipairs(runs) do
            for i, p in ipairs(run) do
                n = n + 1
                route.anchors[n] = route.anchors[n] or Anchor()
                Lay(route.anchors[n], shown, p.x / w, p.y / h)
                if i > 1 then
                    local pair = table.remove(pool)
                    if not pair then
                        pair = { lines:CreateLine(nil, "BACKGROUND"), lines:CreateLine(nil, "ARTWORK") }
                    end
                    for _, line in ipairs(pair) do
                        line:SetStartPoint("CENTER", route.anchors[n - 1], 0, 0)
                        line:SetEndPoint("CENTER", route.anchors[n], 0, 0)
                        line:Show()
                    end
                    route.used[#route.used + 1] = pair
                end
            end
        end
    end
    for _, pair in ipairs(route.used) do
        pair[1]:SetColorTexture(0, 0, 0, 0.8 * alpha)
        pair[1]:SetThickness(thick)
        pair[2]:SetColorTexture(color[1], color[2], color[3], (color[4] or 1) * alpha)
        pair[2]:SetThickness(thick / 2)
    end
end

local function TakeRoute(view)
    if not routes[view] then
        routes[view] = { anchors = {}, used = {} }
        -- (its owner sets this last each time it draws)
        hooksecurefunc(view, "SetAlpha", Route)
        view:HookScript("OnShow", Route)
        view:HookScript("OnHide", Route)
    end
    local point = FlatPoint(view)
    if point then Away(view, point) end
    Route(view)
end

-- One frame that can't be handled (the game keeps some to itself, or their places) is left alone from then on, and the rest go on.
-- Not where the game stops us for taking too long: that would be told of every frame then.
local lost = {}
local function Try(what, frame, ...)
    if lost[frame] then return end
    local ok, got = pcall(what, frame, ...)
    if ok then return got end
    if tostring(got):find("ran too long", 1, true) then error(got, 0) end
    lost[frame] = true
end

local function Watch(frame)
    if not known[frame] then
        known[frame] = true
        hooksecurefunc(frame, "SetPoint", function(self)
            if on and fits then Try(Take, self) end
        end)
    end
    Take(frame)
end

-- Looks for frames not met yet, or takes all there are again.
local counts = {}
local empty = {}                -- [frame] = true: with no place and nothing in it yet; it may turn out to be a layer (Trays.lua)
local Scan
-- One child of the map, or of a layer over it. True where it is a layer itself, not met before: all is looked through anew then.
local function See(child, layer, all)
    if child.pinTemplate then
        if FLAT[child.pinTemplate] or AREAS[child.pinTemplate] then
            if all or not placed[child] then TakePin(child) end
        elseif Large(child) then
            if layer == canvas and child:GetNumRegions() > 0 then ns.Trays:Add(child, true) end
            if not layers[child] and child:GetNumChildren() > 0 then
                layers[child] = true
                return true
            end
        elseif all and child.normalizedX then
            TakePin(child, child.normalizedX, child.normalizedY)
        end
    elseif child.waypointRuns then
        if all or not routes[child] then TakeRoute(child) end
    elseif layer == canvas and not known[child] and not child.layerIndex and ns.Trays:Is(child, canvas) then
        ns.Trays:Add(child)
    elseif (all or not known[child]) and not child.layerIndex and not routes[child] and FlatPoint(child) then     -- (layerIndex: the map's own art)
        Watch(child)
    elseif layer == canvas and not known[child] and child:GetNumPoints() == 0 and child:GetNumChildren() == 0 and child:GetNumRegions() == 0 then
        if child ~= ns.Trays.bare then empty[child] = true end
    end
end
function Scan(all)
    for frame in pairs(empty) do
        if frame:GetNumChildren() > 0 or frame:GetNumPoints() > 0 or frame:GetNumRegions() > 0 then
            empty[frame], counts[canvas] = nil, nil
        end
    end
    for layer, level in pairs(layers) do
        -- (over the picture, as its icons are to be)
        if layer ~= canvas and layer:GetFrameLevel() < lines:GetFrameLevel() then
            layers[layer] = level == true and layer:GetFrameLevel() or level
            layer:SetFrameLevel(lines:GetFrameLevel())
        end
        local n = layer:GetNumChildren()
        if all or counts[layer] ~= n then
            counts[layer] = n
            for _, child in ipairs({ layer:GetChildren() }) do
                if Try(See, child, layer, all) then return Scan(all) end
            end
        end
    end
end

-- DockWatch lays its own boats, their ways and its clocks over the map, by the flat map's places. Here the boats are the map's
-- own, at DockWatch's times (Timetable.lua), and none of its are ever to show on the painted one, ours turned off or not
-- (Jordan's choice). Its list of times stays.
local watch
local function DockWatchPins(hidden)
    if not (watch or DockWatchAPI) then return end
    if not watch then
        for _, layer in ipairs({ canvas:GetParent():GetChildren() }) do
            for _, child in ipairs({ layer:GetChildren() }) do
                if child.isDockWatch then watch = layer end
            end
        end
        if not watch then return end
    end
    -- (the layer as a whole, so that what it makes next never shows either; its list, which has a title, doesn't go with it)
    watch:SetAlpha(hidden and 0 or 1)
    for _, child in ipairs({ watch:GetChildren() }) do
        if child.title then
            child:SetIgnoreParentAlpha(hidden)
        elseif child.isDockWatch then
            child:SetMouseMotionEnabled(not hidden)
            -- (as it has them: a click on a dock's clock follows that way)
            child:SetMouseClickEnabled(not hidden and child.kind == "dock")
        end
    end
end

-- What lies on the flat map under ours and is seen though nothing here has a place for it, by whose pictures it has: for /sm report.
local function Whose(frame, depth)
    for _, region in ipairs({ frame:GetRegions() }) do
        if region:IsVisible() and region:IsObjectType("Texture") then
            local addon = tostring(region:GetTexture()):match("[Aa]dd[Oo]ns[\\/]([^\\/]+)")
            return addon or tostring(region:GetTexture() or region:GetAtlas() or "a colour")
        elseif region:IsVisible() and region:IsObjectType("FontString") and region:GetText() then
            return "text"
        end
    end
    for _, child in ipairs(depth > 0 and { frame:GetChildren() } or {}) do
        local whose = child:IsVisible() and Whose(child, depth - 1)
        if whose then return whose end
    end
end
function Markers:Report()
    if not on then return "nothing: the painted map is not up" end
    local all, list = {}, {}
    for _, child in ipairs({ canvas:GetChildren() }) do
        if child:GetFrameLevel() >= lines:GetFrameLevel() and child:IsVisible() and not (placed[child] or routes[child] or layers[child] or child.layerIndex or ns.Trays.trays[child]) and FlatPoint(child) then
            local whose = Whose(child, 2)
            if whose then
                whose = (child.pinTemplate or child:GetName() or "?") .. " (" .. whose .. ")"
                all[whose] = (all[whose] or 0) + 1
            end
        end
    end
    for whose, n in pairs(all) do list[#list + 1] = n .. " " .. whose end
    table.sort(list)
    return #list == 0 and "none" or table.concat(list, ", "):sub(1, 600)
end

-- Back to the flat map: what still hangs on an anchor of ours gets the point it had.
local function PutBack(frame, own)
    local _, to = frame:GetPoint(1)
    if not (to and (to == own.anchor or to == area or own.away)) then return end
    frame:ClearAllPoints()
    frame:SetPoint(unpack(own.point))
    if own.level and frame:GetFrameLevel() == lines:GetFrameLevel() then frame:SetFrameLevel(own.level) end
    own.level = nil
    for _, kept in ipairs(own.lines or {}) do
        local e = kept.ends
        kept.line:SetStartPoint("TOPLEFT", frame, e[1], e[2])
        kept.line:SetEndPoint("TOPLEFT", frame, e[3], e[4])
    end
end
local function Restore()
    -- (each by itself: one that can't be put back would else leave the flat map without its own arrow)
    for frame, own in pairs(placed) do pcall(PutBack, frame, own) end
    ns.Trays:Restore()
    for _, route in pairs(routes) do Unroute(route) end
    for layer, level in pairs(layers) do
        if level ~= true then
            layer:SetFrameLevel(level)
            layers[layer] = true
        end
    end
end

-- The map the game shows, looked at before anything is placed on it: the
-- pins of a new map are placed before the map says that it changed.
local function Look()
    local id = map:GetMapID()
    if id ~= shown then
        shown = id
        local x1, y1, x2, y2 = Markers:Box(id)
        fits = x1 ~= nil
        if fits then
            across = (x2 - x1) / canvas:GetWidth()
            area:ClearAllPoints()
            area:SetPoint("TOPLEFT", content, "TOPLEFT", x1, -y1)
            area:SetPoint("BOTTOMRIGHT", content, "TOPLEFT", x2, -y2)
        end
    end
end

local function Layers(anew)
    if fits then ns.Trays:Step(shown, across, anew) end
end

-- Whether the picture has a place for a map.
function Markers:Has(mapID)
    return mapID ~= nil and self:Box(mapID) ~= nil
end

function Markers:Set(state)
    if state == on then return end
    if state then
        on, shown = true, nil
        Look()
        Scan(true)
        Layers(true)
        DockWatchPins(true)
    else
        on = false
        Restore()
        wipe(lost)              -- (pins are used again: what couldn't be read once may be another by now)
        DockWatchPins(false)
    end
end

-- Each time the map changed, once its owners have placed what they have on
-- it; and once more a little later, for those that take their time.
local again
function Markers:Changed()
    if not on then return end
    again = 0.5
    Look()
    Scan(true)
    Layers()
end

-- The character went into a cave or came out: what lies in it goes to its floor, or back onto the land.
function Markers:Moved()
    if not on then return end
    for _, own in pairs(placed) do
        if own.anchor and own.x and not own.away then Lay(own.anchor, own.map, own.x, own.y) end
    end
    for _, route in pairs(routes) do route.map = nil end
    Layers(true)
    again = 0                   -- (and those are drawn anew with the next frame)
end

local since, walked = 0, 0
function Markers:Step(elapsed)
    if not on then return end
    since, walked = since + elapsed, walked + elapsed
    if again then
        again = again - elapsed
        if again < 0 then
            again = nil
            Scan(true)
        end
    end
    ns.Pointing:Step(elapsed)
    local busy = ns.Trays:Frame()
    -- (the more there is to look through in others' layers, the more seldom: a hundredth of the time at rest, and a fifth while
    -- new things come)
    if walked > (busy and ns.Trays.took * 0.005 or math.max(0.1, math.min(0.6, ns.Trays.took * 0.1))) then
        walked = 0
        Layers()
    end
    if since > 0.1 then
        since = 0
        Scan()
        DockWatchPins(true)
    end
end

-- viewport: what the picture is seen through; picture: the frame it lies on.
function Markers:Create(worldMap, viewport, picture)
    map, content, canvas = worldMap, picture, worldMap:GetCanvas()
    layers[canvas] = true
    area = CreateFrame("Frame", nil, content)
    lines = CreateFrame("Frame", nil, viewport)
    lines:SetAllPoints()
    lines:SetFrameLevel(viewport:GetFrameLevel() + 22)
    ns.Trays:Create(canvas, content, lines, map)
    hooksecurefunc(map, "ApplyPinPosition", function(_, pin, x, y, inset)
        if not on or inset then return end
        Look()
        if fits then Try(TakePin, pin, x, y) end
    end)
end
