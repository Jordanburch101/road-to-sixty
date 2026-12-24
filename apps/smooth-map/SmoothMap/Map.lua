local _, ns = ...

-- The window and its view: drag to pan, wheel to zoom to the pointer, the
-- character's arrow, the zones' names, and where the pointer is.
--
-- Everything lies on one frame as large as the picture, in picture units
-- (Relief.lua); a pan or a zoom only moves and scales it.

local Map = {}
ns.Map = Map

local MIN_W, MIN_H, WIDTH, HEIGHT = 640, 420, 1100, 720
local MAX_ZOOM = 3.2            -- frame units a picture unit
local ZOOM_STEP, ZOOM_SPEED = 1.35, 11
local GLIDE = 5                 -- how fast a map let go of comes to rest
local ARROW = "Interface\\WorldMap\\WorldMapArrow"

local frame, canvas, content, overlay, arrow, where, clock
local layers, names = {}, {}
local view = { x = 0, y = 0, zoom = 0.03 }      -- the picture's place at the middle, and frame units a picture unit
local zoomTo, anchor            -- the zoom on its way, and the pointer's place on the canvas, from its middle
local drag, glide

local function Clamp(v, low, high) return math.max(low, math.min(high, v)) end

local function MinZoom()
    return canvas:GetWidth() / ns.Relief.width
end

-- Picture units a screen pixel covers.
local function PerPixel()
    return 768 / select(2, GetPhysicalScreenSize()) / content:GetEffectiveScale()
end

local function Cursor()
    local x, y = GetCursorPosition()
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
local CONTINENTS = { [0] = 1415, [1] = 1414, [2991] = 2521 }
local YARDS, COS, SIN = 1600 / 3, math.cos(math.rad(35)), math.sin(math.rad(35))
local function ZoneAt(px, py)
    for c, uiMap in pairs(CONTINENTS) do
        local x, y, off = ns.Relief:ToPicture(c, 0, 0, 0)
        if x then
            local wy, wx = (x - px) * YARDS / 512, nil
            local high = 0
            for _ = 1, 6 do
                wx = ((y - py) - high * SIN * 512 / YARDS) * YARDS / 512 / COS
                high, off = ns.Relief:Height(c, wx, wy), high
                if math.abs(high - off) < 1 then break end
            end
            local _, at = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(wx, wy), uiMap)
            if at and at.x > 0 and at.x < 1 and at.y > 0 and at.y < 1 then
                local zone = C_Map.GetMapInfoAtPosition(uiMap, at.x, at.y)
                if zone and zone.mapID ~= uiMap then
                    _, at = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(wx, wy), zone.mapID)
                elseif c ~= 2991 then
                    zone, at = nil, nil
                else
                    zone = C_Map.GetMapInfo(uiMap)
                end
                if zone and at then return ("%s  %.0f, %.0f"):format(zone.name, at.x * 100, at.y * 100) end
            end
        end
    end
end

local function Character()
    local mapID = C_Map.GetBestMapForUnit("player")
    local spot = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
    if not spot then return end
    local c, at = C_Map.GetWorldPosFromMapPos(mapID, spot)
    if c and at then return ns.Relief:ToPicture(c, at.x, at.y) end
end

local function ToCanvas(x, y)
    return (x - view.x) * view.zoom + canvas:GetWidth() / 2, -((y - view.y) * view.zoom + canvas:GetHeight() / 2)
end

local function Apply()
    local w, h = canvas:GetSize()
    view.zoom = Clamp(view.zoom, MinZoom(), MAX_ZOOM)
    local halfW, halfH = w / 2 / view.zoom, h / 2 / view.zoom
    view.x = Clamp(view.x, halfW, ns.Relief.width - halfW)
    -- (taller than the picture: its middle stays in the middle)
    local low, high = halfH, ns.Relief.height - halfH
    view.y = low < high and Clamp(view.y, low, high) or ns.Relief.height / 2
    local x1, y1 = view.x - halfW, view.y - halfH
    content:SetScale(view.zoom)
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", canvas, "TOPLEFT", -x1, y1)
    local perPixel = PerPixel()
    ns.Ground:Update(x1, y1, x1 + 2 * halfW, y1 + 2 * halfH, perPixel)
    ns.Living:Update(x1, y1, x1 + 2 * halfW, y1 + 2 * halfH, perPixel)
    -- The largest zones first, and none over another's name.
    local taken = {}
    for _, n in ipairs(names) do
        local wide, x, y = n.width * view.zoom, ToCanvas(n.x, n.y)
        local half = n.long / 2
        local show = ns.db.names and wide > n.long * 1.1 and wide < w * 2.5
            and x > -half and x < w + half and y < 20 and y > -h - 20
        for _, t in ipairs(taken) do
            if not show then break end
            if math.abs(x - t[1]) < half + t[3] + 6 and math.abs(y - t[2]) < 20 then show = false end
        end
        if show then
            taken[#taken + 1] = { x, y, half }
            n.text:SetPoint("CENTER", overlay, "TOPLEFT", x, y)
        end
        n.text:SetShown(show)
    end
end

-- Zones' names, each at the middle of its zone's map, on the ground there.
local function CreateNames()
    local function Add(uiMap)
        local info = C_Map.GetMapInfo(uiMap)
        local c, middle = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(0.5, 0.5))
        local _, west = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(0, 0.5))
        if not (info and c and middle and west) then return end
        local x, y = ns.Relief:ToPicture(c, middle.x, middle.y)
        if not x then return end
        local text = overlay:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        text:SetText(info.name)
        names[#names + 1] = { text = text, long = text:GetStringWidth(), x = x, y = y, width = math.abs(west.y - middle.y) * 2 * 512 / (1600 / 3) }
    end
    for _, continent in ipairs({ 1414, 1415 }) do
        for _, zone in ipairs(C_Map.GetMapChildrenInfo(continent, Enum.UIMapType.Zone) or {}) do Add(zone.mapID) end
    end
    Add(2521)       -- Zephras Isle, on no continent
    table.sort(names, function(a, b) return a.width > b.width end)
end

local askedX, askedY           -- the place last looked up under the pointer
local function Step(_, elapsed)
    local moved
    if drag then
        local x, y = Cursor()
        local nx, ny = drag.vx - (x - drag.x) / view.zoom, drag.vy - (y - drag.y) / view.zoom
        if nx ~= view.x or ny ~= view.y then
            local k = math.min(1, elapsed * 20)
            glide = glide or { 0, 0 }
            glide[1] = glide[1] + ((nx - view.x) / math.max(elapsed, 0.001) - glide[1]) * k
            glide[2] = glide[2] + ((ny - view.y) / math.max(elapsed, 0.001) - glide[2]) * k
            view.x, view.y, moved = nx, ny, true
        elseif glide then
            glide[1], glide[2] = glide[1] * 0.8, glide[2] * 0.8
        end
    elseif glide then
        view.x, view.y, moved = view.x + glide[1] * elapsed, view.y + glide[2] * elapsed, true
        local k = math.exp(-GLIDE * elapsed)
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
    if ns.Living:Step(elapsed) or moved then Apply() end

    local px, py = Character()
    arrow:SetShown(px ~= nil)
    if px then
        arrow:SetPoint("CENTER", overlay, "TOPLEFT", ToCanvas(px, py))
        arrow:SetRotation(GetPlayerFacing() or 0)
    end
    local ux, uy = Under()
    if ux ~= askedX or uy ~= askedY then
        askedX, askedY = ux, uy
        where:SetText(ux and ZoneAt(ux, uy) or "")
    end
    local w = canvas:GetWidth() / view.zoom
    local city = ux and ns.Relief:CityAt(ux, uy)
    if not city and px and math.abs(px - view.x) < w / 2 and math.abs(py - view.y) < canvas:GetHeight() / 2 / view.zoom then
        city = ns.Relief:CityAt(px, py)
    end
    ns.Ground:Open(elapsed, city, w, PerPixel())
    local hour = ns.Living.hour
    clock:SetFormattedText("%s%02d:%02d", ns.db.time == "server" and "Server time " or ns.db.time == "cycle" and "A day passing " or "Set to ",
        math.floor(hour), math.floor(hour % 1 * 60 + 0.001))
end

function Map:FindMe()
    local x, y = Character()
    if not x then return ns.Print("The map has no place for where you are.") end
    drag, glide, zoomTo = nil, nil, nil
    view.x, view.y, view.zoom = x, y, math.max(view.zoom, 0.6)
    Apply()
end

function Map:Refresh()
    if frame then Apply() end
end

local function Create()
    frame = CreateFrame("Frame", "SmoothMapFrame", UIParent, "ButtonFrameTemplate")
    frame:Hide()
    local size = type(ns.db.size) == "table" and ns.db.size or {}
    frame:SetSize(Clamp(size[1] or WIDTH, MIN_W, UIParent:GetWidth()), Clamp(size[2] or HEIGHT, MIN_H, UIParent:GetHeight()))
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetResizeBounds(MIN_W, MIN_H)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "SmoothMapFrame")
    ButtonFrameTemplate_HidePortrait(frame)
    ButtonFrameTemplate_HideButtonBar(frame)
    if frame.Inset then frame.Inset:Hide() end
    frame:SetTitle("Smooth Map")

    canvas = CreateFrame("Frame", nil, frame)
    canvas:SetPoint("TOPLEFT", 10, -26)
    canvas:SetPoint("BOTTOMRIGHT", -8, 34)
    canvas:SetClipsChildren(true)
    canvas:EnableMouse(true)
    canvas:EnableMouseWheel(true)
    content = CreateFrame("Frame", nil, canvas)
    content:SetSize(ns.Relief.width, ns.Relief.height)
    content:SetPoint("TOPLEFT")
    for i, name in ipairs({ "land", "water", "city", "air" }) do
        local layer = CreateFrame("Frame", nil, content)
        layer:SetAllPoints()
        layer:SetFrameLevel(canvas:GetFrameLevel() + 1 + i)
        layers[name] = layer
    end
    overlay = CreateFrame("Frame", nil, canvas)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(canvas:GetFrameLevel() + 10)
    arrow = overlay:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(30, 30)
    arrow:SetTexture(ARROW)
    arrow:SetSnapToPixelGrid(false)
    arrow:SetTexelSnappingBias(0)

    ns.Ground:Create(layers.land, layers.city)
    ns.Living:Create(layers.water, layers.air)
    CreateNames()

    canvas:SetScript("OnMouseWheel", function(_, delta)
        zoomTo = Clamp((zoomTo or view.zoom) * (delta > 0 and ZOOM_STEP or 1 / ZOOM_STEP), MinZoom(), MAX_ZOOM)
        anchor, glide = { Cursor() }, nil
    end)
    canvas:SetScript("OnMouseDown", function()
        local x, y = Cursor()
        drag, glide, zoomTo = { x = x, y = y, vx = view.x, vy = view.y }, nil, nil
    end)
    canvas:SetScript("OnMouseUp", function() drag = nil end)
    canvas:SetScript("OnSizeChanged", function() if frame:IsShown() then Apply() end end)
    frame:SetScript("OnUpdate", Step)
    frame:SetScript("OnHide", function() drag, glide, zoomTo = nil, nil, nil end)

    clock = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    clock:SetPoint("BOTTOM", 0, 13)
    local find = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    find:SetSize(90, 22)
    find:SetText("Find me")
    find:SetPoint("BOTTOMLEFT", 10, 8)
    find:SetScript("OnClick", function() Map:FindMe() end)
    where = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    where:SetPoint("LEFT", find, "RIGHT", 12, 0)
    where:SetJustifyH("LEFT")

    -- As large as the screen, and back.
    local large = CreateFrame("Frame", nil, frame, "MaximizeMinimizeButtonFrameTemplate")
    large:SetPoint("RIGHT", frame.CloseButton, "LEFT", 0, 0)
    local small
    large:SetOnMaximizedCallback(function()
        small = { frame:GetSize() }
        frame:ClearAllPoints()
        frame:SetPoint("CENTER")
        frame:SetSize(UIParent:GetWidth(), UIParent:GetHeight())
    end)
    large:SetOnMinimizedCallback(function()
        if small then frame:SetSize(small[1], small[2]) end
        frame:ClearAllPoints()
        frame:SetPoint("CENTER")
    end)
    large:Minimize(true, true)      -- (its look alone)

    local grip = CreateFrame("Button", nil, frame, "PanelResizeButtonTemplate")
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        ns.db.size = { frame:GetSize() }
    end)
    ns.Settings:Create(frame, canvas)

    local x, y = Character()
    view.x, view.y, view.zoom = x or ns.Relief.width / 2, y or ns.Relief.height / 2, x and 0.35 or 0
end

function Map:Toggle()
    if frame then
        frame:SetShown(not frame:IsShown())
        if frame:IsShown() then Apply() end
        return
    end
    -- (loaded when the map is first opened: its table is no use before)
    C_AddOns.LoadAddOn("SmoothMapAssets")
    if not ns.Relief:Use(SmoothMapAssets) then
        return ns.Print("Smooth Map Assets is missing or of another version: update both.")
    end
    Create()
    frame:Show()
    Apply()
end
