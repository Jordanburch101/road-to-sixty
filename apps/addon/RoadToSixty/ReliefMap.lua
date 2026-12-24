local _, ns = ...

-- The journey map on the painted relief map (#283), drawn from the pictures
-- of the addon Smooth Map Assets. That addon is loaded when the map is first
-- opened, never before, and recording never needs it. Without it, or with
-- terrain turned off, the map is what it always was (Map.lua's SetupWorld);
-- so it is on the clients the picture wasn't made for.
--
-- The map places everything through one function a continent
-- (state.toContent), so its path, markers and replay follow the picture's
-- lean by themselves once those functions do. The world map art, zone art,
-- islands and minimap tiles are left out, as they are drawn flat, and with
-- them the terrain button; the zones' names are written here instead.
--
-- on is true once the map stands on the relief: chosen as the map is first
-- set up, and the same until the interface is loaded again.

local ReliefMap = { on = false }
ns.ReliefMap = ReliefMap

local ASSETS = "SmoothMapAssets"
local BASE_LEVEL = 4            -- always drawn under the rest, so a texture still loading isn't a hole
local AHEAD = 0.2               -- textures are shown this far past the view, in views, so they are loaded as it gets there

-- Loads the pictures' addon the first time. False, with the reason, when
-- there is no relief to draw.
function ReliefMap:Load()
    if ns.Relief.maps then return true end
    if not ns.Forever then return false, "not on this client" end
    local loaded, reason = C_AddOns.LoadAddOn(ASSETS)
    if ns.Relief:Use(SmoothMapAssets) then return true end
    return false, not loaded and tostring(reason) or SmoothMapAssets and "it is of another version" or "it holds no map"
end

-- Screen pixels to one of a frame's own units (Blizzard's ConvertPixelsToUI
-- the other way round).
function ReliefMap.PixelsPerUnit(frame)
    return frame:GetEffectiveScale() * select(2, GetPhysicalScreenSize()) / 768
end

-- Ground ------------------------------------------------------------------------
-- The relief's textures on a frame laid out in units of its own: ToFrame is
-- how many of those a picture unit is, and x, y where its corner goes.

local Ground = {}
Ground.__index = Ground

function ReliefMap.CreateGround(parent, scale, x, y)
    local sea = parent:CreateTexture(nil, "BACKGROUND", nil, -8)
    sea:SetTexture(ns.Relief:SeaFile())
    return setmetatable({ parent = parent, scale = scale, x = x, y = y, sea = sea,
        active = {}, free = {}, count = 0, snap = false, sharp = true }, Ground)
end

function Ground:Place(key, level, col, row, left, top, right, bottom)
    local R = ns.Relief
    local tex = table.remove(self.free) or self.parent:CreateTexture(nil, "BACKGROUND")
    local file, near, far = R:File(level, col, row)
    tex:SetTexture(file, "CLAMP", "CLAMP", "TRILINEAR")
    -- Snapped to the screen's pixels, neighbours can part by one and art
    -- zoomed far in draws as blocks (Map.lua's AddArt).
    tex:SetSnapToPixelGrid(self.snap)
    tex:SetTexelSnappingBias(self.snap and 1 or 0)
    tex:SetTexCoord(near, far, near, far)
    tex:SetDrawLayer("BACKGROUND", level - 6)
    -- Both corners, not a size, so neighbours share their edges exactly.
    local s = self.scale
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x + left * s, -(self.y + top * s))
    tex:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", self.x + right * s, -(self.y + bottom * s))
    tex:Show()
    self.active[key] = tex
end

-- Shows the textures for x1, y1 - x2, y2 (the parent's units), with a
-- screen pixel covering perPixel of those units.
function Ground:Update(x1, y1, x2, y2, perPixel)
    local R, s = ns.Relief, self.scale
    self.sea:ClearAllPoints()
    self.sea:SetPoint("TOPLEFT", self.parent, "TOPLEFT", x1 - (x2 - x1), -(y1 - (y2 - y1)))
    self.sea:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", x2 + (x2 - x1), -(y2 + (y2 - y1)))
    local best, part = R:LevelsFor(perPixel / s)
    if not self.sharp then part = nil end
    local wanted, count = {}, 0
    local mx, my = (x2 - x1) * AHEAD, (y2 - y1) * AHEAD
    local function Want(level)
        R:ForTextures(level, (x1 - mx - self.x) / s, (y1 - my - self.y) / s, (x2 + mx - self.x) / s, (y2 + my - self.y) / s,
            function(col, row, ...)
                local key = level .. ":" .. col .. ":" .. row
                wanted[key], count = true, count + 1
                if not self.active[key] then self:Place(key, level, col, row, ...) end
            end)
    end
    if best > BASE_LEVEL then Want(BASE_LEVEL) end
    Want(best)
    local before = count
    if part then Want(part) end
    for key, tex in pairs(self.active) do
        if not wanted[key] then
            tex:Hide()
            self.free[#self.free + 1] = tex
            self.active[key] = nil
        end
    end
    self.count, self.level = count, count > before and best .. " and " .. part or best
end

-- Lets go of every texture, for a switch that changes them all.
function Ground:Clear()
    for key, tex in pairs(self.active) do
        tex:Hide()
        self.free[#self.free + 1] = tex
        self.active[key] = nil
    end
end

-- Journey map -------------------------------------------------------------------

local mapGround
local labels, labelFrame = {}, nil      -- zone names: { text, c, x, y (world), width (yards) }
local LABEL_ROOM = 1.1          -- a zone's name shows once the zone is this much wider on screen than it
local LABEL_ZOOM = 24           -- and until the map is this far in, where only one would be in view

-- The zones' names, which the usual map's art has painted into it: each at
-- the middle of its zone's map, on the ground there.
local function CreateLabels(canvas, content)
    labelFrame = CreateFrame("Frame", nil, canvas)
    labelFrame:SetAllPoints()
    -- Over the path, under the markers (Map.lua's overlay is at 12).
    labelFrame:SetFrameLevel(content:GetFrameLevel() + 11)
    local function Add(uiMap)
        local info = C_Map.GetMapInfo(uiMap)
        local c, middle = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(0.5, 0.5))
        local _, west = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(0, 0.5))
        if not (info and c and middle and west and ns.Relief.maps[c]) then return end
        local text = labelFrame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        text:SetText(info.name)
        labels[#labels + 1] = { text, c, middle.x, middle.y, math.abs(west.y - middle.y) * 2 }
    end
    for _, continent in ipairs({ 1414, 1415 }) do
        for _, zone in ipairs(C_Map.GetMapChildrenInfo(continent, Enum.UIMapType.Zone) or {}) do Add(zone.mapID) end
    end
    Add(2521)       -- Zephras Isle, on no continent
end

local function PlaceLabels(zoom)
    for _, l in ipairs(labels) do
        local show = zoom <= LABEL_ZOOM and l[5] * ReliefMap.perYard * zoom > l[1]:GetStringWidth() * LABEL_ROOM
        l[1]:SetShown(show)
        if show then l[1]:SetPoint("CENTER", labelFrame, "TOPLEFT", ns.Map:WorldToCanvas(l[2], l[3], l[4])) end
    end
end

-- Puts the map on the relief if there is one and terrain is on. A fault in
-- it is reported, and leaves the map as it always was.
function ReliefMap:Begin(state, layer)
    if not (ns.db.terrain and self:Load()) then return false end
    ns.SafeShow(self.Setup, self, state, layer)     -- (turns it on once all of it is there)
    if not self.on then
        wipe(state.toContent)
        if mapGround then mapGround:Clear() mapGround.sea:Hide() end
        if labelFrame then labelFrame:Hide() end
    end
    return self.on
end

-- In place of Map.lua's SetupWorld: every continent placed on the relief,
-- which spans the map's width, and nothing else drawn under the path.
function ReliefMap:Setup(state, layer)
    local R = ns.Relief
    local scale = state.W / R.width
    local top = (state.H - R.height * scale) / 2
    mapGround = ReliefMap.CreateGround(layer, scale, 0, top)
    self.perYard = 512 / (1600 / 3) * scale
    for mapID in pairs(R.maps) do
        state.toContent[mapID] = function(x, y)
            local px, py = R:ToPicture(mapID, x, y)
            return px * scale, top + py * scale
        end
    end
    local content = layer:GetParent()
    CreateLabels(content:GetParent(), content)
    self.on = true
end

-- As the journey map's view moves: x1, y1 to x2, y2 of its content shows.
function ReliefMap:Update(x1, y1, x2, y2)
    mapGround:Update(x1, y1, x2, y2, 1 / ReliefMap.PixelsPerUnit(mapGround.parent))
    PlaceLabels(mapGround.parent:GetParent():GetScale())
end
