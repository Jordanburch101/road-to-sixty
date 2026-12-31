local _, ns = ...

-- The painted map in the game's own world map window, over its flat art and
-- under its pins: drag to pan, wheel to zoom to the pointer, the arrows of
-- the character and the group, the zones' names, and where the pointer is.
--
-- Everything lies on one frame as large as the picture, in picture units
-- (Relief.lua); a pan or a zoom only moves and scales it.
--
-- Beneath, the game's map still shows one zone or continent, and the pins
-- are that map's (Markers.lua moves them). It follows the view: once that
-- has come to rest, the game is asked for the map of the place looked at.
-- The other way round, a map the game was told to show (its zone list, a
-- quest clicked) is flown to. The game's map stays as large as it was, so
-- its pins keep their size.
--
-- The game's map is asked for with C_Map.OpenWorldMap only, never by calling
-- its window, which would leave that unable to do its work in combat. In
-- combat the client refuses, so the pins stay the last zone's until after.

local Map = {}
ns.Map = Map

local MAX_ZOOM = 6              -- frame units a picture unit
local CLOSE, FILLS = 4, 0.45    -- how close it goes to a cave by itself, and how much of the view that then takes
local ZOOM_SPEED = 11
local FLY = 5                   -- how fast it goes to a map asked for
local ENTER, LEAVE = 0.33, 0.25 -- a zone's map is asked for from this part of the zoom that fits it, and left below that
local REST, HOVER = 0.45, 0.5   -- seconds the view, and the pointer over another zone, have been still by then
local AZEROTH = 947
local ZONE = 0.2                -- about what a zone is looked at from
local ARROW = "Interface\\WorldMap\\WorldMapArrow"
local ARROW_SIZE = 30

local world                     -- the game's window
local canvas, content, overlay, top, arrow
local layers = {}
local view = { x = 0, y = 0, zoom = 0.03 }      -- the picture's place at the middle, and frame units a picture unit
local zoomTo, anchor            -- the zoom on its way, and the pointer's place on the canvas, from its middle
local drag, glide, fly          -- fly = { x, y, zoom }: where the view is on its way to
local asked                     -- the map the game was asked for
local up = false                -- the painted map shows

local function Clamp(v, low, high) return math.max(low, math.min(high, v)) end

local function MinZoom()
    return canvas:GetWidth() / ns.Relief.width
end

-- The nearest to it that the view can be: it never shows what is past the picture's edge.
local function Reach(x, y, zoom)
    zoom = Clamp(zoom, MinZoom(), MAX_ZOOM)
    local halfW, halfH = canvas:GetWidth() / 2 / zoom, canvas:GetHeight() / 2 / zoom
    -- (taller than the picture: its middle stays in the middle)
    local low, high = halfH, ns.Relief.height - halfH
    return Clamp(x, halfW, ns.Relief.width - halfW), low < high and Clamp(y, low, high) or ns.Relief.height / 2, zoom
end

-- Picture units a screen pixel covers.
local function PerPixel()
    return 768 / select(2, GetPhysicalScreenSize()) / content:GetEffectiveScale()
end

local function Cursor()
    local x, y = ns.Cursor()
    local s = canvas:GetEffectiveScale()
    return x / s - (canvas:GetLeft() + canvas:GetWidth() / 2), canvas:GetTop() - canvas:GetHeight() / 2 - y / s
end

-- The place on the picture under the pointer, or nil when it is elsewhere.
local function Under()
    local x, y = Cursor()
    if math.abs(x) > canvas:GetWidth() / 2 or math.abs(y) > canvas:GetHeight() / 2 then return end
    return view.x + x / view.zoom, view.y + y / view.zoom
end

-- The zone at a place on the picture and the coordinates in it, as text. A
-- place is drawn further up the higher it lies, so its position is found by
-- trying the height of the ground there until the two agree.
-- Zephras Isle's comes first: it lies in the sea between, over which both continents' maps reach, and taken for one of those
-- the game's map changed beneath it and every pin went. Over open sea it is the nearer continent.
local CONTINENTS = { { 2991, 2521 }, { 1, 1414 }, { 0, 1415 } }
local HALFWAY = 29300           -- the middle of the sea between the two, on the picture
local YARDS, COS, SIN = 1600 / 3, math.cos(math.rad(35)), math.sin(math.rad(35))
-- The zone's map (or 2521, Zephras Isle's), the place on it, 0 to 1, and the continent's. The zone is the one whose land it looks to
-- be (Glow:At) where its map holds the place: the land's outer rims are another's to the game, or nobody's. Then: what it is to be
-- called, which may be that zone past its map's edge; the zone to light up; the one the game takes it for; and round a city the
-- shapes don't have, the zone it lies in.
local function ZoneAt(px, py)
    local sea
    for _, continent in ipairs(CONTINENTS) do
        local c, uiMap = continent[1], continent[2]
        local x, y, off = ns.Relief:ToPicture(c, 0, 0, 0)
        if x then
            local wy, wx = (x - px) * YARDS / 512, nil
            local high, low, top = 0, 0, 0
            local function North(h) return ((y - py) - h * SIN * 512 / YARDS) * YARDS / 512 / COS end
            for _ = 1, 6 do
                wx = North(high)
                high, off = ns.Relief:Height(c, wx, wy), high
                low, top = math.min(low, high), math.max(top, high)
                if math.abs(high - off) < 1 then break end
            end
            if math.abs(high - off) >= 1 then
                -- By a cliff it goes to and fro between its foot and its top: the ground that is seen is the first one met
                -- on the way down from above.
                -- (from over all of it: a crag may stand higher than any of the ground looked at so far)
                local from = top + 20
                while from < 5000 and ns.Relief:Height(c, North(from), wy) >= from do from = from + 20 end
                local step = (from - low) / 40
                for h = from, low, -step do
                    if ns.Relief:Height(c, North(h), wy) >= h then
                        local a, b = h, h + step
                        for _ = 1, 8 do
                            local m = (a + b) / 2
                            if ns.Relief:Height(c, North(m), wy) >= m then a = m else b = m end
                        end
                        wx = North(a)
                        break
                    end
                end
            end
            -- (a bridge stands before the land behind it)
            local deck = ns.Decks:Seen(c, North, wy, ns.Relief:Height(c, wx, wy))
            if deck then wx = North(deck) end
            local _, at = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(wx, wy), uiMap)
            if at and at.x > 0 and at.x < 1 and at.y > 0 and at.y < 1 then
                local looks = ns.Glow:At(c, wx, wy)
                if c == 2991 then return uiMap, at, uiMap, uiMap, looks, uiMap end
                local own = C_Map.GetMapInfoAtPosition(uiMap, at.x, at.y)
                own = own and own.mapID ~= uiMap and own.mapID or nil
                -- (a city the shapes don't have is that city, and nothing lights up: it opens there, under the land's light)
                local city = own and not ns.GlowShapes[own]
                if looks and not city then
                    local _, there = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(wx, wy), looks)
                    if there and there.x > 0 and there.x < 1 and there.y > 0 and there.y < 1 then return looks, there, uiMap, looks, looks, own end
                end
                if own then
                    _, at = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(wx, wy), own)
                    if at then return own, at, uiMap, not city and looks or own, not city and looks or nil, own, city and looks or nil end
                end
                if looks then return nil, nil, uiMap, looks, looks end
                if not sea or c == 0 and px > HALFWAY then sea = uiMap end
            end
        end
    end
    return nil, nil, sea
end

-- Where a unit stands on the picture, or nil.
local function Stands(unit)
    local mapID = C_Map.GetBestMapForUnit(unit)
    local spot = mapID and C_Map.GetPlayerMapPosition(mapID, unit)
    if spot then return ns.Markers:Spot(mapID, spot.x, spot.y) end
end
-- The character, the place they are in, if any, and where in the world they are: in a cave they stand on its floor, not on the
-- land over it, and on a flight they are as high as its path.
local function Character()
    local mapID = C_Map.GetBestMapForUnit("player")
    local spot = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    -- (the smallest map they are on may have no place for them, and a larger one has)
    local above = mapID
    while above and not spot do
        local info = C_Map.GetMapInfo(above)
        above = info and info.parentMapID and info.parentMapID > 0 and info.parentMapID or nil
        spot = above and C_Map.GetPlayerMapPosition(above, "player")
        if spot then mapID = above end
    end
    if not spot then return end
    local c, at
    if mapID ~= AZEROTH then c, at = C_Map.GetWorldPosFromMapPos(mapID, spot) end
    -- (out at sea the game may have the whole world's map only)
    if not (c and at) then return ns.Markers:Spot(mapID, spot.x, spot.y) end
    local place, height = ns.Places:Within(mapID, c, at.x, at.y)
    local flies = UnitOnTaxi("player")
    if flies then height = ns.Relief:FlightHeight(c, at.x, at.y) or height end
    if height or flies then ns.Decks:Forget() else height = ns.Decks:Stands(c, at.x, at.y) end
    local x, y = ns.Relief:ToPicture(c, at.x, at.y, height)
    return x, y, place, c, at.x, at.y
end

-- The view that shows a map whole.
local function Fit(mapID)
    local x1, y1, x2, y2 = ns.Markers:Box(mapID)
    if not x1 then return end
    return (x1 + x2) / 2, (y1 + y2) / 2,
        Clamp(math.min(canvas:GetWidth() / (x2 - x1), canvas:GetHeight() / (y2 - y1)), MinZoom(), MAX_ZOOM)
end

-- How close by a zone is looked at from. (Out at sea the game may know of no more than the continent, or the world: as any other.)
local function Close(mapID)
    if not mapID or mapID == AZEROTH or mapID == 1414 or mapID == 1415 then return ZONE end
    local _, _, fit = Fit(mapID)
    return fit or ZONE
end

-- The view that shows the cave the character is in from close by, when the map is opened there. (A city has a map of its own.)
local opened = 0
local caved                     -- that view, where the map opened on it, and the one kept before
local function Inside(mapID)
    if not ns.db.inside or GetTime() - opened > 0.2 or mapID ~= C_Map.GetBestMapForUnit("player") then return end
    local x, y, place = Character()
    if not place or place.town then return end
    local zoom = Clamp(math.min(canvas:GetWidth() / place.w, canvas:GetHeight() / place.h) * FILLS, MinZoom(), CLOSE)
    -- (all of it where it fits, and them in the middle where it doesn't)
    if place.w * zoom < canvas:GetWidth() * 0.6 then x, y = place.x + place.w / 2, place.y + place.h / 2 end
    caved = { x = x, y = y, zoom = zoom, was = ns.db.view }
    return x, y, zoom
end

local function FlyTo(mapID)
    local x, y, zoom = Inside(mapID)
    if not x then x, y, zoom = Fit(mapID) end
    if x then drag, glide, zoomTo, fly = nil, nil, nil, { x, y, zoom } end
end

local function Ask(mapID)
    if mapID == world:GetMapID() or InCombatLockdown() then return end
    asked = mapID
    C_Map.OpenWorldMap(mapID)
    ns.Pad:Stay()
end

-- While panning the picture goes by whole pixels of the screen: names, icons and the arrow only ever lie on whole ones, and
-- they would shiver against land that moved by parts of one. By how much that is off from the view itself, in picture units:
local offX, offY = 0, 0
local midX, midY                -- half the window, as last laid out: asked for each name and icon it was most calls of a drag

local function ToCanvas(x, y)
    if not midX then midX, midY = canvas:GetWidth() / 2, canvas:GetHeight() / 2 end
    return (x - view.x - offX) * view.zoom + midX, -((y - view.y - offY) * view.zoom + midY)
end

-- It lies on the game's canvas, but isn't to be scaled with that.
local function Unscale()
    local scale = 1 / world:GetCanvas():GetScale()
    if math.abs(canvas:GetScale() - scale) > 0.0001 then
        canvas:SetScale(scale)
        ns.Bar.frame:SetScale(scale)
    end
end

-- In a window of another shape than the flat map's the game scrolls that to the middle, and ours with it, as it lies on it:
-- while ours shows, that is taken back.
local scrolled
local function Unscroll()
    local container = world.ScrollContainer
    local x, y = container:GetHorizontalScroll(), container:GetVerticalScroll()
    if issecretvalue and (issecretvalue(x) or issecretvalue(y)) or x == 0 and y == 0 then return end
    scrolled = { x, y }
    container:SetHorizontalScroll(0)
    container:SetVerticalScroll(0)
end

local perPixel                  -- picture units a screen pixel covers, as last laid out
local late = 3                  -- for how many frames what lives on the land has waited to be put where the view is now
local placed = true             -- whether the character's arrow is to be moved: after any change of the view, whoever asked for it
local function Apply()
    Unscale()
    local w, h = canvas:GetSize()
    midX, midY = w / 2, h / 2
    view.x, view.y, view.zoom = Reach(view.x, view.y, view.zoom)
    local halfW, halfH = w / 2 / view.zoom, h / 2 / view.zoom
    local x1, y1 = view.x - halfW, view.y - halfH
    content:SetScale(view.zoom)
    perPixel = PerPixel()
    -- (the arrow as large as chosen)
    local arrowSize = ARROW_SIZE * (ns.db.arrowSize or 1)
    if arrow and math.abs(arrow:GetWidth() - arrowSize) > 0.01 then arrow:SetSize(arrowSize, arrowSize) end
    offX, offY = 0, 0
    if not (zoomTo or fly) and ns.Pad.tilt == 0 then
        offX, offY = math.floor(x1 / perPixel + 0.5) * perPixel - x1, math.floor(y1 / perPixel + 0.5) * perPixel - y1
        x1, y1 = x1 + offX, y1 + offY
    end
    content:SetPoint("TOPLEFT", canvas, "TOPLEFT", -x1, y1)
    local began = debugprofilestop()
    placed = true
    ns.Part("the land's pictures", ns.Ground.Update, ns.Ground, x1, y1, x1 + 2 * halfW, y1 + 2 * halfH, perPixel)
    ns.Part("cities and caves in view", ns.Places.Update, ns.Places)
    -- (where much new land took long, the water and the rest wait for the next frame, but never for more than three)
    late = late < 3 and debugprofilestop() - began > 8 and late + 1 or 0
    ns.Part("what lives in view", ns.Living.Update, ns.Living, x1, y1, x1 + 2 * halfW, y1 + 2 * halfH, perPixel, late > 0)
    ns.Part("names in view", ns.Names.Update, ns.Names, w, h, view.zoom, MinZoom(), 1 / (perPixel * view.zoom))
end

-- The map to have beneath for a place on the picture: its zone's when
-- close enough, or else its continent's.
local function Beneath(x, y)
    local zone, _, continent, land, _, own, round = ZoneAt(x, y)
    zone = land or zone
    -- (what is there now stays where the game has the place in it: the character's own city, or the zone they stand at the edge of,
    -- with all that other addons have on that map)
    if own and own == world:GetMapID() then zone = own end
    if zone then
        local _, _, fit = Fit(zone)
        if fit and view.zoom >= fit * (zone == world:GetMapID() and LEAVE or ENTER) then return zone end
    end
    -- (too far off for a city: the zone round it)
    if round and round ~= zone then
        local _, _, fit = Fit(round)
        if fit and view.zoom >= fit * (round == world:GetMapID() and LEAVE or ENTER) then return round end
    end
    return continent
end

local group, dots = {}, {}      -- the units grouped with, and a dot for each
local function Dots()
    local n = 0
    for i, unit in ipairs(group) do
        local x, y = Stands(unit)
        if x then
            n = n + 1
            local dot = dots[n]
            if not dot then
                dot = CreateFrame("Frame", nil, top)
                dot:SetSize(16, 16)
                dot.art = dot:CreateTexture(nil, "ARTWORK")
                dot.art:SetAllPoints()
                dot.art:SetAtlas("WhiteCircle-RaidBlips")
                dot:SetScript("OnEnter", function(self)
                    ns.Tip():SetOwner(self, "ANCHOR_RIGHT")
                    ns.Tip():SetText(GetUnitName(self.unit, true) or "")
                end)
                dot:SetScript("OnLeave", function() ns.Tip():Hide() end)
                dots[n] = dot
            end
            dot.unit = unit
            local _, class = UnitClass(unit)
            local color = class and RAID_CLASS_COLORS[class]
            dot.art:SetVertexColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
            -- (flying, what they ride is there instead, and takes the dot along for its tooltip)
            local flies = ns.Riders:Look(unit, dot, ns.Riders.At(unit))
            dot.art:SetShown(not flies)
            dot:SetSize(flies and 32 or 16, flies and 32 or 16)
            if not flies then dot:SetPoint("CENTER", overlay, "TOPLEFT", ToCanvas(x, y)) end
            dot:Show()
        end
    end
    for i = n + 1, #dots do dots[i]:Hide() end
end

local function Group()
    wipe(group)
    ns.Riders:Forget()
    local raid = IsInRaid()
    for i = 1, raid and GetNumGroupMembers() or math.max(0, GetNumGroupMembers() - 1) do
        local unit = (raid and "raid" or "party") .. i
        if not UnitIsUnit(unit, "player") then group[#group + 1] = unit end
    end
    -- (alone again: nothing else would put the last dots away)
    if #group == 0 then for _, dot in ipairs(dots) do dot:Hide() end end
end

local askedX, askedY           -- the place last looked up under the pointer
local resized
local me, located = { vx = 0, vy = 0, kind = "foot" }, 1       -- the character's place on the picture, how they go, and when it was last looked up
local cam = {}                 -- the camera's own (Camera.lua), and x, y: where it has the view, to a part of a pixel; vx, vy, vzoom: the view then
local now = {}                 -- what it is told
local OFF = 0.15               -- how much of the window they may be from the middle for the view to be over them
local STIR = 3                 -- by less than this the pointer hasn't been moved: a mouse at rest stirs
local LEAPS = 150              -- picture units a second: faster than anything goes, so they were taken there
local pointed, pointedX, pointedY      -- the zone's name there, and where in it
local within                    -- and the name of the place in that zone, if the character has found it
local lit                       -- the zone to light up there
local mine = 0                  -- and which the game takes it for, as a part of one: with hovered what the map beneath was asked for
local hovered, still, rested, looked, dotted = nil, 0, 0, nil, 0

-- The view over the character from as close by as asked. From so far off that the picture's edge keeps them out of the middle it is
-- as close as their zone is looked at from.
local function Over(px, py, zoom)
    local x, y
    x, y, zoom = Reach(px, py, zoom)
    if math.abs(px - x) * zoom > canvas:GetWidth() * OFF or math.abs(py - y) * zoom > canvas:GetHeight() * OFF then
        x, y, zoom = Reach(px, py, math.max(zoom, Close(C_Map.GetBestMapForUnit("player"))))
    end
    return x, y, zoom
end

-- The map after the character, by what is chosen (Camera.lua). Gives true where it has moved the view.
local function Follow(elapsed, px, py)
    local db = ns.db
    if fly ~= cam.fly then cam.fly = nil end
    local cx, cy = ns.Cursor()
    local pad = ns.Pad
    local pointer = math.abs(cx - (cam.cx or cx)) + math.abs(cy - (cam.cy or cy)) > STIR
    if pointer or not cam.cx then cam.cx, cam.cy = cx, cy end
    local always = db.follow == "always"
    -- (with them all the time the wheel only goes closer to them, and the pointer may look about)
    local used = drag and (drag.far or not always) or glide or fly and not cam.fly or (zoomTo or pad.tilt ~= 0) and not (always and cam.on)
        or pad.goX ~= 0 or pad.goY ~= 0 or not (always and cam.on) and pointer and ns.Over(canvas) or not always and ns.Settings:Open()
    if view.x ~= cam.vx or view.y ~= cam.vy or view.zoom ~= cam.vzoom then cam.x, cam.y = view.x, view.y end
    local w, h = canvas:GetSize()
    now.elapsed, now.px, now.py, now.vx, now.vy, now.kind = elapsed, px, py, me.vx, me.vy, me.kind
    now.x, now.y, now.zoom, now.w, now.h, now.used, now.busy = cam.x, cam.y, view.zoom, w, h, used, fly or zoomTo or drag or pad.tilt ~= 0
    local with = cam.on
    local what, x, y, zoom = ns.Camera.Step(cam, db, now)
    local moved
    if what == "go" then
        -- (with them already it only goes further out or closer: all of the world in view stays that)
        if with then
            x, y, zoom = Reach(x, y, zoom)
            ns.Camera.Went(cam, view.zoom, zoom)
        else
            x, y, zoom = Over(x, y, zoom)
        end
        if zoom ~= view.zoom or (math.abs(x - view.x) + math.abs(y - view.y)) * zoom > 4 then
            fly = { x, y, zoom }
            cam.fly = fly
        end
    elseif what then
        cam.x, cam.y = Reach(x, y, view.zoom)
        -- (laying the map out is dear: only once it is a pixel off)
        if math.abs(cam.x - view.x) >= perPixel or math.abs(cam.y - view.y) >= perPixel then view.x, view.y, moved = cam.x, cam.y, true end
    end
    cam.vx, cam.vy, cam.vzoom = view.x, view.y, view.zoom
    return moved
end

-- With them from now on, where that is chosen.
function Map:Follow() ns.Camera.Begin(cam, ns.db.follow == "always") end

-- Where the character is, looked up ten times a second: in one a runner gets less than a yard further.
local function Locate(since)
    local x, y, place, c, wx, wy = Character()
    local flies = ns.Riders:Look("player", nil, c, wx, wy)
    if flies ~= me.flies then me.flies, placed = flies, true end
    if place ~= me.place then
        me.place = place
        ns.Markers:Moved()
    end
    -- (how fast, for the camera)
    local vx, vy = 0, 0
    if x and me.x then vx, vy = (x - me.x) / since, (y - me.y) / since end
    if math.abs(vx) + math.abs(vy) > LEAPS then vx, vy = 0, 0 end
    me.vx, me.vy, me.kind = vx, vy, UnitOnTaxi("player") and "flight" or IsMounted() and "mount" or "foot"
    if x ~= me.x or y ~= me.y then me.x, me.y, placed = x, y, true end
end

-- The name of the place there (Goldshire, in Elwynn), as the game's own map has it under the pointer: it gives only those the
-- character has found (MapUtil.FindBestAreaNameAtMouse, which this is).
local function PlaceIn(zone, at)
    local api = C_MapExplorationInfo
    for _, area in ipairs(api and api.GetExploredAreaIDsAtPosition(zone, at) or {}) do
        local name = C_Map.GetAreaInfo(area)
        if name and name ~= "" then return name end
    end
end

local strayed                   -- how long ago it went along, first since the land in the middle was looked up
-- What the pointer is on, and what the game's own map should show for it, once all is at rest. moved: by hand, or on its way; along:
-- after the character, which goes on and on.
local function Point(elapsed, moved, along)
    local ux, uy = Under()
    if ux and (not ns.Over(canvas) or ns.Settings:Over() or ns.Pad:Covers()) then ux, uy = nil, nil end
    if ux ~= askedX or uy ~= askedY then
        askedX, askedY = ux, uy
        local zone, at, land, light, own, _
        if ux then zone, at, _, land, light, own = ZoneAt(ux, uy) end
        mine = (own or 0) / 10000
        if light ~= lit then lit, still = light, 0 end
        -- (the land may go on past its own map's edge: it is named, but no place on it is)
        if land and zone ~= land then zone, at = land, nil end
        pointed, pointedX, pointedY = zone and C_Map.GetMapInfo(zone).name, at and at.x, at and at.y
        local levels = zone and ns.Glow:Levels(zone)
        within = at and PlaceIn(zone, at)
        if within == pointed then within = nil end      -- (much of a zone goes by the zone's own name)
        if levels then pointed = ("%s (%s)"):format(pointed, levels) end
        if zone ~= hovered then hovered, still = zone, 0 end
    end
    rested, still = moved and 0 or rested + elapsed, still + elapsed
    if rested > 2 then asked = nil end      -- (it was refused)
    if along or strayed then strayed = (strayed or 0) + elapsed end
    if moved or drag then
        looked = nil
    elseif strayed and strayed > 1 then
        strayed, looked = nil, nil
    end
    if not (moved or drag) and rested >= REST and still >= HOVER and looked ~= (hovered or 0) + mine and not InCombatLockdown() and not (OpenMapDungeonView and OpenMapDungeonView:IsVisible()) then
        looked = (hovered or 0) + mine
        local x, y = ux or view.x, uy or view.y
        local want = Beneath(x, y)
        if want and world:GetMapID() ~= AZEROTH then Ask(want) end
    end
    return ux, uy
end

-- What a zoom goes in on, by what is chosen for the wheel: from the middle of the window.
local function Pivot()
    local to = ns.db.wheel
    -- (going along with them it doesn't leave them)
    if ns.db.follow == "always" and cam.on then to = "me" end
    if to == "pointer" then return Cursor() end
    if to == "me" and me.x then
        local x, y = (me.x - view.x) * view.zoom, (me.y - view.y) * view.zoom
        if math.abs(x) < canvas:GetWidth() / 2 and math.abs(y) < canvas:GetHeight() / 2 then return x, y end
    end
    return 0, 0
end

-- A controller's sticks (Pad.lua): the one zooms, and the other pushes the map on. Gives true where the view was moved, and once more
-- after a zoom, for it to come to rest on whole pixels.
local STICK = 1.8               -- how fast it zooms, pushed all the way
local tilted = false
local function Sticks(elapsed)
    local pad = ns.Pad
    pad:Step(elapsed)
    local moved = tilted
    tilted = pad.tilt ~= 0
    if tilted then
        glide, zoomTo, fly = nil, nil, nil
        local x, y = Pivot()
        local old = view.zoom
        view.zoom = Clamp(old * math.exp(STICK * pad.tilt * elapsed), MinZoom(), MAX_ZOOM)
        view.x, view.y = view.x + x / old - x / view.zoom, view.y + y / old - y / view.zoom
        moved = true
    end
    if pad.goX ~= 0 or pad.goY ~= 0 then
        glide, zoomTo, fly = nil, nil, nil
        local by = elapsed / canvas:GetEffectiveScale() / view.zoom
        view.x, view.y, moved = view.x + pad.goX * by, view.y + pad.goY * by, true
    end
    return moved
end

-- Each frame. (Each of its parts by itself, ns.Part: one that fails doesn't take the others along.)
local function Step(_, elapsed)
    local Part = ns.Part
    Unscroll()
    local moved = Part("the controller", Sticks, elapsed)
    if drag then
        local x, y = Cursor()
        local nx, ny = drag.vx - (x - drag.x) / view.zoom, drag.vy - (y - drag.y) / view.zoom
        if nx ~= view.x or ny ~= view.y then
            local k = math.min(1, elapsed * 20)
            glide = glide or { 0, 0 }
            glide[1] = glide[1] + ((nx - view.x) / math.max(elapsed, 0.001) - glide[1]) * k
            glide[2] = glide[2] + ((ny - view.y) / math.max(elapsed, 0.001) - glide[2]) * k
            view.x, view.y, moved, drag.far = nx, ny, true, true
        elseif glide then
            glide[1], glide[2] = glide[1] * 0.8, glide[2] * 0.8
        end
    elseif glide and ns.db.glide <= 0 then
        glide = nil
    elseif glide then
        view.x, view.y, moved = view.x + glide[1] * elapsed, view.y + glide[2] * elapsed, true
        local k = math.exp(-25 / math.max(ns.db.glide, 1) * elapsed)
        glide[1], glide[2] = glide[1] * k, glide[2] * k
        if math.abs(glide[1]) + math.abs(glide[2]) < 6 / view.zoom then glide = nil end
    end
    if zoomTo then
        local old = view.zoom
        local new = old * (zoomTo / old) ^ (1 - math.exp(-ZOOM_SPEED * elapsed))
        if math.abs(new / zoomTo - 1) < 0.002 then new = zoomTo end
        -- The place under the pointer stays there.
        view.x = view.x + anchor[1] / old - anchor[1] / new
        view.y = view.y + anchor[2] / old - anchor[2] / new
        view.zoom, moved = new, true
        if new == zoomTo then zoomTo = nil end
    end
    if fly then
        -- (to where it can be: on its way to a place past that it would never arrive, and be laid out anew for every frame)
        local x, y, zoom = Reach(fly[1], fly[2], fly[3])
        local k = 1 - math.exp(-(fly == cam.fly and ns.db.pace or FLY) * elapsed)
        view.x, view.y = view.x + (x - view.x) * k, view.y + (y - view.y) * k
        view.zoom, moved = view.zoom * (zoom / view.zoom) ^ k, true
        if math.abs(view.zoom / zoom - 1) < 0.002 and math.abs(view.x - x) + math.abs(view.y - y) < 1 / view.zoom then
            view.x, view.y, view.zoom, fly = x, y, zoom, nil
        end
    end
    local along = Part("keeping up with you", Follow, elapsed, me.x, me.y)
    if Part("the time of day", ns.Living.Step, ns.Living, elapsed) or moved or along or resized or late > 0 or ns.Ground.short then
        resized = nil
        Part("the land", Apply)
    else
        Part("the land at rest", ns.Ground.Rest, ns.Ground, elapsed)
    end
    Part("what lives on it", ns.Living.Draw, ns.Living, elapsed)
    Part("markers", ns.Markers.Step, ns.Markers, elapsed)

    located = located + elapsed
    if located > 0.1 then
        Part("where you are", Locate, located)
        located = 0
    end
    local px, py = me.x, me.y
    local facing = px and GetPlayerFacing() or 0
    local stands = Part("your character", ns.Hero.Step, ns.Hero, elapsed, not me.flies and px or nil, py, facing)
    if stands ~= me.stands then me.stands, placed = stands, true end
    local rides = me.flies and ns.Riders:Shown("player")
    if rides ~= me.rides then me.rides, placed = rides, true end
    if placed then
        placed = nil
        arrow:SetShown(px ~= nil and not rides and not stands)
        if px then arrow:SetPoint("CENTER", overlay, "TOPLEFT", ToCanvas(px, py)) end
    end
    if facing ~= me.facing then
        me.facing = facing
        arrow:SetRotation(facing)
    end
    dotted = dotted + elapsed
    if #group > 0 and (moved or along or dotted > 0.2) then
        dotted = 0
        Part("your group", Dots)
    end
    Part("flights", ns.Riders.Step, ns.Riders, elapsed)
    local ux, uy = Part("the pointer", Point, elapsed, moved, along)
    local on = ux and ns.Places:At(ux, uy)
    -- (only where the pointer stays a moment: on its way over the map it would leave a trail of half lit zones)
    Part("the zone's glow", ns.Glow.Step, ns.Glow, elapsed, still > 0.12 and lit or nil, ux, uy, view.zoom, canvas:GetWidth(), canvas:GetHeight(), moved)

    local w = canvas:GetWidth() / view.zoom
    local near = px and math.abs(px - view.x) < w and math.abs(py - view.y) < canvas:GetHeight() / view.zoom
    Part("cities and caves", ns.Places.Step, ns.Places, elapsed, on, near and me.place or nil, w, perPixel, ns.Ground.view)
    Part("the bar", ns.Bar.Step, ns.Bar, elapsed, pointed, pointedX, pointedY, ns.Living.hour, within)
    Part("names", ns.Names.Step, ns.Names)
    ns.Pad:Stepped()
    Map:Stepped()
end

-- (for the test: called once a frame's work is done)
function Map:Stepped() end

-- (for the test: as if nobody had touched it for so long)
function Map:LeftFor(seconds) cam.since = seconds end

-- Where the character is on the picture, if anywhere.
function Map:Me()
    local x, y = Character()
    return x, y
end

function Map:FindMe()
    local x, y = Character()
    if not x then return ns.Print("The map has no place for where you are.") end
    drag, glide, zoomTo, fly = nil, nil, nil, { x, y, math.max(view.zoom, ZONE * ns.Camera.Closer(ns.db.find)) }
    if ns.db.follow == "always" then
        cam.fly = fly
        self:Follow()
    end
end

-- To a place on the picture, no further off than a zone is looked at from.
function Map:GoTo(x, y, zoom)
    drag, glide, zoomTo, fly = nil, nil, nil, { x, y, zoom and math.max(view.zoom, zoom) or Clamp(view.zoom, 0.12, 0.6) }
end

-- The zone at a place on the picture (for the test).
function Map:Zone(x, y)
    local zone, _, _, land = ZoneAt(x, y)
    return land or zone
end

-- And the one that lights up there (for the test).
function Map:Lit(x, y) return (select(5, ZoneAt(x, y))) end

-- Frame units a picture unit.
function Map:Zoom() return view.zoom end
function Map:MinZoom() return MinZoom() end

-- The zone in the middle of the view, the place in it, and how close: for OpenMap.lua.
function Map:Middle()
    local zone, at = ZoneAt(view.x, view.y)
    return zone, at, view.zoom
end

--@debug@
-- What the game says of where the character is, to try in a cave, on the hill over it, and in a city.
function Map:Where()
    if not ns.Places.list then return ns.Print("Open the map once first.") end
    local mapID = C_Map.GetBestMapForUnit("player")
    local spot = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    local _, _, place = Character()
    ns.Print(("map %s, at %s, indoors %s, outdoors %s, zone %s, subzone %s: %s, floor %s"):format(tostring(mapID),
        spot and ("%.1f, %.1f"):format(spot.x * 100, spot.y * 100) or "nowhere", tostring(IsIndoors()), tostring(IsOutdoors()),
        GetZoneText(), GetSubZoneText(), place and ("in %s %s"):format(place.id, place.name or "") or "in no place", tostring(ns.Places.height)))
end
--@end-debug@

function Map:Refresh()
    if canvas then self:Switch() end
    if up then Apply() end
    ns.Window:Refresh()
end

-- For the test: where a place on the picture is on the screen, in pixels
-- of the interface from its left and bottom, and what is looked at.
function Map:OnScreen(x, y)
    local cx, cy = ToCanvas(x, y)
    local s = canvas:GetEffectiveScale()
    return (canvas:GetLeft() + cx) * s, (canvas:GetTop() + cy) * s
end
function Map:Look(x, y, zoom)
    if x then
        drag, glide, zoomTo, fly = nil, nil, nil, nil
        ns.Camera.Begin(cam, false)
        view.x, view.y, view.zoom = x, y, zoom or view.zoom
        rested, looked = 0, nil
        Apply()
    end
    return view.x, view.y, view.zoom, fly == nil and zoomTo == nil
end

-- With a key held a click is another addon's (HandyNotes writes a note),
-- given the place on the map beneath as if that had been clicked.
local function Others(button, x, y)
    if not IsModifierKeyDown() then return false end
    local zone, at = ZoneAt(x, y)
    local shown = world:GetMapID()
    if zone ~= shown then
        -- (a neighbour's land is on a zone's map too, as far as that goes)
        local c, place
        if zone then c, place = C_Map.GetWorldPosFromMapPos(zone, at) end
        if not c then return true end
        _, at = C_Map.GetMapPosFromWorldPos(c, place, shown)
    end
    if not at or at.x < 0 or at.x > 1 or at.y < 0 or at.y > 1 then return true end
    -- HandyNotes on this client waits for its clicks on a frame of its own, under ours, that reads them off the flat map: it
    -- is told of them by the same function that frame calls.
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    local notes = ace and ace:GetAddon("HandyNotes", true)
    notes = notes and notes:GetModule("HandyNotes", true)
    if not (notes and notes.OnCanvasClicked and notes.OnCanvasClicked(world, button, at.x, at.y)) then
        ns.Pointing:As(at.x, at.y, function() world:ProcessCanvasClickHandlers(button, at.x, at.y) end)
    end
    return true
end

-- To the zone at a place, where that isn't looked at from close by already.
local function Into(x, y)
    local zone, _, _, land = ZoneAt(x, y)
    zone = land or zone
    local _, _, fit = Fit(zone)
    if fit and view.zoom < fit * 0.8 then
        Ask(zone)
        FlyTo(zone)
        return true
    end
end
-- Out from it: to all of the continent, or of the world. shown: the map beneath.
local function Outward(continent, shown)
    local out = continent
    if shown == continent or shown == AZEROTH or not continent then out = AZEROTH end
    if out ~= AZEROTH then Ask(out) end
    FlyTo(out)
end

local function Click(button)
    local x, y = Under()
    if not x then return end
    if ns.Pointing:Wants(button) then return ns.Pointing:Pin() end
    if Others(button, x, y) then return end
    if button == "LeftButton" then
        Into(x, y)
    elseif button == "RightButton" then
        local _, _, continent = ZoneAt(x, y)
        Outward(continent, world:GetMapID())
    end
end

-- Whether to show, by the setting and by the map the game shows.
local failed                    -- it could not be made (Open)
local function Decide()
    local want = not failed and ns.On() and ns.Markers:Has(world:GetMapID())
    if want ~= up then
        up = want
        canvas:SetShown(up)
        if not up and scrolled then
            world.ScrollContainer:SetHorizontalScroll(scrolled[1])
            world.ScrollContainer:SetVerticalScroll(scrolled[2])
            scrolled = nil
        end
        ns.Markers:Set(up)
        if up then
            Unscale()
            fly, glide, zoomTo, drag = nil, nil, nil, nil
            local x, y, zoom = Inside(world:GetMapID())
            if not x then x, y, zoom = Fit(world:GetMapID()) end
            view.x, view.y, view.zoom = x, y, zoom
            Apply()
        end
        ns.Window:Refresh()
        return true
    end
end
function Map:Painted() return up end
function Map:Switch()
    if canvas then
        Decide()
    elseif ns.On() and world and world:IsShown() then
        self.Open()             -- (it was kept from being made until now: Pad.lua)
    end
end

local missed                    -- it changed for a controller's button, and what comes of that wasn't known yet (Pad.lua)
local function Changed()
    missed = ns.Pad:Busy()
    if missed then return end
    local id = world:GetMapID()
    local ours = id == asked
    asked, scrolled = nil, nil          -- (the game has scrolled this one anew)
    if Decide() or not up then return end
    ns.Markers:Changed()
    if not ours then FlyTo(id) end
end

-- For a controller's buttons, by which the game has changed its map already (Pad.lua). shown: the one it was on.
-- Back to that, and the view as it was. was: it has been told to go elsewhere.
function Map:Back(shown, was)
    if was then fly = nil end
    if world:GetMapID() == shown then return end
    Ask(shown)
end
-- The game's choice stands, as where ours was the same, or in a fight, where it isn't to be asked: with the markers for that map.
function Map:Settle()
    if not missed then return end
    local to = fly
    Changed()
    fly = up and to or nil
end
-- To the zone under the pointer. Gives true where the view goes anywhere.
function Map:Enter(shown)
    local x, y = Under()
    local went = x and Into(x, y)
    if not went then self:Back(shown) end
    return went
end
-- A step out.
function Map:Leave(shown)
    local x, y = Under()
    if not x then x, y = view.x, view.y end
    local _, _, continent = ZoneAt(x, y)
    self:Back(shown, true)
    Outward(continent, shown)
end
-- What the pointer is on, on the picture, and how close it is.
function Map:Under()
    local x, y = Under()
    return x, y, view.zoom
end

local function Create()
    local container = world.ScrollContainer
    -- (on the flat map's own frame, as the pins are, so that which of them is on top goes by their levels)
    canvas = CreateFrame("Frame", "SmoothMapCanvas", world:GetCanvas())
    canvas:Hide()
    canvas.map, canvas.fleet, canvas.places, canvas.flyers, canvas.window, canvas.riders, canvas.doors, canvas.flights, canvas.folk, canvas.names, canvas.bar, canvas.lifts, canvas.birds, canvas.decks, canvas.open = Map, ns.Fleet, ns.Places, ns.Flyers, ns.Window, ns.Riders, ns.Doors, ns.Flights, ns.Townsfolk, ns.Names, ns.Bar, ns.Lifts, ns.Birds, ns.Decks, ns.OpenMap
    canvas.glow, canvas.relief, canvas.wakes, canvas.settings, canvas.pad, canvas.news, canvas.markers = ns.Glow, ns.Relief, ns.Wakes, ns.Settings, ns.Pad, ns.WhatsNew, ns.Markers
    canvas.models, canvas.bosspage, canvas.dungeon = ns.Models, ns.BossPage, ns.DungeonView     -- (for the test bed, which looks at places, and opens boss pages and dungeons)
    canvas.fog = ns.Fog
    -- (OneMoreQuest tells what the pointer is on by the flat map, wherever the painted one lies, but not over one of its marks,
    -- which it knows by this: else its objectives' tooltips come up in the wrong places)
    canvas.mark = true
    canvas:SetPoint("TOPLEFT", container)
    canvas:SetPoint("BOTTOMRIGHT", container)       -- (the bar moves that up)
    -- (over the flat map's art, under its pins, which begin at 2000)
    canvas:SetFrameLevel(world:GetCanvas():GetFrameLevel() + 100)
    canvas:SetClipsChildren(true)
    canvas:EnableMouse(true)
    canvas:EnableMouseWheel(true)
    content = CreateFrame("Frame", nil, canvas)
    content:SetSize(ns.Relief.width, ns.Relief.height)
    content:SetPoint("TOPLEFT")
    -- (each with room over it for frames of its own: Ground.lua, Living.lua, Places.lua, Flyers.lua, Glow.lua)
    for name, level in pairs({ land = 1, water = 4, city = 9, boats = 11, air = 13, sky = 15, glow = 17, fog = 18, lit = 19 }) do
        local layer = CreateFrame("Frame", nil, content)
        layer:SetAllPoints()
        layer:SetFrameLevel(canvas:GetFrameLevel() + level)
        layers[name] = layer
    end
    overlay = CreateFrame("Frame", nil, canvas)
    overlay:SetAllPoints()
    -- (20 and 21 are a city's or a cave's that lies open over the fog of war's paper, 22 what flies: Places.lua, Flyers.lua)
    overlay:SetFrameLevel(canvas:GetFrameLevel() + 23)
    -- Over the pins: the arrows and the buttons.
    top = CreateFrame("Frame", nil, canvas)
    top:SetAllPoints()
    top:SetFrameLevel(8000)
    arrow = top:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(ARROW_SIZE, ARROW_SIZE)
    Map.arrow = arrow           -- (for the test)
    arrow:SetTexture(ARROW)
    arrow:SetSnapToPixelGrid(false)
    arrow:SetTexelSnappingBias(0)

    ns.Ground:Create(layers.land)
    ns.Glow:Create(layers.glow, layers.lit)
    ns.Fog:Create(layers.fog)
    ns.Places:Create(layers.city)
    ns.Living:Create(layers.water, layers.air)
    local stops = CreateFrame("Frame", nil, canvas)
    stops:SetAllPoints()
    stops:SetFrameLevel(canvas:GetFrameLevel() + 27)
    ns.Fleet:Create(layers.boats, layers.sky, stops, ToCanvas)
    ns.Lifts:Create(layers.boats)
    ns.Doors:Create(stops, ToCanvas)
    ns.Flights:Create(stops, ToCanvas)
    ns.Townsfolk:Create(stops, ToCanvas)
    ns.Places:Forget()
    ns.Birds:Create(layers.boats)
    ns.Flyers:Create(layers.boats, canvas)
    ns.Riders:Create(top, ToCanvas)
    ns.Hero:Create(top, ToCanvas)
    ns.Names:Create(overlay, ToCanvas)
    ns.Markers:Create(world, canvas, content)
    -- The zone under the pointer and the place in it; on: that map's place instead, or nil outside it.
    ns.Pointing:Create(world, canvas, function(on)
        local x, y = Under()
        if not x then return end
        local zone, at = ZoneAt(x, y)
        if not zone or not on or on == zone then return zone, at end
        local c, where = C_Map.GetWorldPosFromMapPos(zone, at)
        local _, spot = C_Map.GetMapPosFromWorldPos(c, where, on)
        if spot and spot.x >= 0 and spot.x <= 1 and spot.y >= 0 and spot.y <= 1 then return on, spot end
    end)

    canvas:SetScript("OnMouseWheel", function(_, delta)
        ns.Pad:Mouse()
        local step = 1 + 0.0875 * ns.db.step
        zoomTo = Clamp((zoomTo or fly and fly[3] or view.zoom) * (delta > 0 and step or 1 / step), MinZoom(), MAX_ZOOM)
        glide, fly = nil, nil
        anchor = { Pivot() }
    end)
    canvas:SetScript("OnMouseDown", function(_, button)
        ns.Pad:Mouse()
        local x, y = Cursor()
        if button == "LeftButton" then
            drag, glide, zoomTo, fly = { x = x, y = y, vx = view.x, vy = view.y }, nil, nil, nil
        end
        canvas.pressed = { x, y }
    end)
    canvas:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then drag = nil end
        local from, x, y = canvas.pressed, Cursor()
        canvas.pressed = nil
        if from and math.abs(x - from[1]) + math.abs(y - from[2]) < 5 then
            glide = nil
            Click(button)
        end
    end)
    -- (the window made larger shows as much of the picture, larger)
    local wide
    canvas:SetScript("OnSizeChanged", function(_, w)
        w = w * canvas:GetEffectiveScale()
        if up and wide and w > 0 then
            -- (dragged larger by hand it shows more of the map, at the same size)
            if not ns.Window.sizing then
                view.zoom = view.zoom * w / wide
                if fly then fly[3] = fly[3] * w / wide end
            end
            resized = true          -- (laid out in the next frame: it is told of each step of the way)
        end
        wide = w > 0 and w or wide
    end)
    canvas:SetScript("OnUpdate", Step)
    hooksecurefunc(world, "OnCanvasScaleChanged", function()
        if not up then return end
        -- (a controller's stick zooms the flat map too, frame by frame: ours is laid out once in each)
        if ns.Pad.tilt == 0 then return Apply() end
        Unscale()
        resized = true
    end)
    -- (that and the map pushed on by one scroll it as well, after ours has been drawn up for the frame)
    container:HookScript("OnUpdate", function() if up and ns.Pad:In() then Unscroll() end end)
    canvas:SetScript("OnHide", function()
        Map:Keep()
        ns.Glow:Stop()
        ns.Part("the fog of war as the map shuts", ns.Fog.Close, ns.Fog)
        ns.Settings:Close()         -- (or they would be there again as the map is next opened)
        drag, glide, zoomTo, fly = nil, nil, nil, nil
    end)
    canvas:SetScript("OnEvent", Group)
    canvas:RegisterEvent("GROUP_ROSTER_UPDATE")
    Group()

    ns.Bar:Create(world, canvas, top)
    ns.Settings:Create(top)
    ns.Pad:Create(world, canvas, { top, ns.Bar.frame }, { stops, layers.boats, layers.sky })

    hooksecurefunc(world, "OnMapChanged", Changed)
end

-- The view as the map is closed, to open on again. near: the character was in sight; place: the cave they were in; at: when.
function Map:Keep()
    local x, y, zoom = view.x, view.y, zoomTo or view.zoom
    if fly then x, y, zoom = unpack(fly) end
    -- (the map had gone close to a cave by itself, and nobody has looked elsewhere since: what they last chose stays)
    if caved and math.abs(zoom / caved.zoom - 1) < 0.01 and math.abs(x - caved.x) * zoom < canvas:GetWidth() / 2 and math.abs(y - caved.y) * zoom < canvas:GetHeight() / 2 then
        ns.db.view = caved.was
        if caved.was then caved.was.place = nil end
        return
    end
    local px, py, place = Character()
    ns.db.view = {
        at = GetServerTime(), x = x, y = y, zoom = zoom, wide = canvas:GetWidth(), place = place and place.id or nil,
        near = px and math.abs(px - x) < canvas:GetWidth() / 2 / zoom and math.abs(py - y) < canvas:GetHeight() / 2 / zoom or false,
    }
end

-- That view again, or the character, or their zone: by the way chosen (Opening.lua). With none kept, as after a login, it is over
-- them, from as close by as their zone is looked at from.
-- Not in a cave they have only just gone into, or in any where it is always to open on them: the map opens on that.
local function Kept()
    local v, mapID, way = ns.db.view, C_Map.GetBestMapForUnit("player"), ns.db.opens
    local px, py, place = Character()
    if not v then
        -- (shown for another map, or in a cave, it opens on that)
        if not px or world:GetMapID() ~= mapID or ns.db.inside and place and not place.town then return false end
        way = way == "zone" and Close(mapID) ~= ZONE and "zone" or "me"
        if way == "zone" then
            Map:Look(Fit(mapID))
        else
            Map:Look(Over(px, py, Close(mapID) * ns.Camera.Closer(ns.db.close)))
            Map:Follow()
        end
        return true
    end
    if ns.db.inside and place and not place.town and (place.id ~= v.place or way == "me" or way == "zone") then
        -- (there at once, not on its way from where it was; but a map opened to see another is that one)
        local x, y, zoom
        if world:GetMapID() == mapID then x, y, zoom = Inside(mapID) end
        if not x then return false end
        Map:Look(x, y, zoom)
        return true
    end
    local what, zoom = ns.Opening:Where(way, v, px, py, canvas:GetWidth(), canvas:GetHeight(), GetServerTime())
    local x, y = v.x, v.y
    if what == "zone" and Close(mapID) ~= ZONE then
        x, y, zoom = Fit(mapID)
    elseif what ~= "kept" then
        x, y, zoom = Over(px, py, zoom or Close(mapID) * ns.Camera.Closer(ns.db.close))
    end
    if not x then return false end
    Map:Look(x, y, zoom)
    -- (all of their zone, or what they had left, stays to be looked at)
    if what == "me" then Map:Follow() end
    return true
end

-- Opened to see a certain map (a quest's, from the tracker) it shows that one; if it is another than the character's, the game
-- changes to it and that alone does.
local toggled = 0
local function Told(_, mapID)
    if mapID and up and GetTime() - opened < 0.05 and GetTime() - toggled > 0.5 then FlyTo(mapID) end
end

local ready
local function Open()
    if failed then return end
    -- (nothing of ours is made, nor its pictures' table read, for who has the game's own map with a controller)
    if not ready and ns.Pad:In() and not ns.db.pad then return end
    if not ready then
        -- (loaded when the map is first opened: its table is no use before)
        C_AddOns.LoadAddOn("SmoothMapAssets")
        ready = ns.Relief:Use(SmoothMapAssets)
        if not ready then
            ready = false
            ns.OpenMap:GiveUp()
            return ns.Print("Smooth Map Assets is missing or of another version: update both.")
        end
        -- (once: made halfway, as where the game stops a script that takes too long in a fight, the map can't be used, and what
        -- there is of it stays away. The game's own map, or OpenMap's, is there then.)
        local made = ns.Part("the map itself", function()
            ns.Places:Use(SmoothMapAssets.places, SmoothMapAssets.cities)
            Create()
            ns.Window:Start(world)
            return true
        end)
        if not made then
            failed = true
            if canvas then pcall(canvas.Hide, canvas) end
            if ns.Bar.frame then pcall(ns.Bar.frame.Hide, ns.Bar.frame) end
            ns.OpenMap:GiveUp()
            return ns.Print("The painted map could not be made, so the game's own is here. /reload brings it back; /sm report says what failed.")
        end
    end
    opened, caved = GetTime(), nil
    ns.WhatsNew:Opened()
    ns.Camera.Begin(cam, false)
    me.x, me.y = nil, nil           -- (they have gone on since)
    located = 1
    ns.Flights:Open()
    ns.Part("the fog of war as the map opens", ns.Fog.Open, ns.Fog)
    ns.Townsfolk:Open()
    local turned = Decide()
    if not up then return end
    if not turned then ns.Markers:Changed() end
    if not Kept() and not turned then FlyTo(world:GetMapID()) end
end

Map.Open = Open

function Map:Start()
    world = WorldMapFrame
    ns.db.view = nil            -- (after a login or a reload of the interface it opens on the character)
    world:HookScript("OnShow", Open)
    hooksecurefunc(world, "HandleUserActionOpenSelf", Told)
    hooksecurefunc(world, "HandleUserActionOpenQuestLog", Told)
    ns.DungeonView:Create(world)        -- (after Open, which loads the pictures)
end

function Map:Toggle()
    if InCombatLockdown() then return ns.Print("In combat, open the map with its key.") end
    toggled = GetTime()
    C_Map.OpenWorldMap(C_Map.GetBestMapForUnit("player"))
end
