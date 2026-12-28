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
-- islands and minimap tiles are left out, as they are drawn flat. No names are written on it, by choice (Jordan):
-- the road is what one looks at. ReliefTrips.lua has the boats' courses. The
-- land is Ground.lua's, by the light of one hour (Sky.lua); the waves, the
-- surf and the lava are Water.lua's. Those and what places all of it
-- (PaintedMap/) are Smooth Map's too: packages/painted-map. Smooth Map's
-- Maelstrom is left out, by choice (Jordan).
--
-- on is true while the map stands on the relief. Turning terrain off puts it
-- on the usual map's art, and on again back here (Map.lua's SwapGround): each
-- is set up the first time it shows, and kept.

-- SHIPS says whether players get it: not before 2.0, so a release build
-- strips the lines that set it. For 2.0, set it true and drop them.

local ReliefMap = { on = false, SHIPS = false }
--@debug@
ReliefMap.SHIPS = true
--@end-debug@
ns.ReliefMap = ReliefMap

local ASSETS = "SmoothMapAssets"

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

-- Light ---------------------------------------------------------------------------
-- The map keeps one hour of Smooth Map's day (Sky.lua), whatever the server's
-- clock says, by choice (Jordan): a journey looks the same whenever it is
-- opened. From 9:25 to 16:25 that is the picture's own light, and nothing more
-- is drawn; before and after the sun is low, and lights one side of the hills.

local HOUR = 12
local COLOUR = 1                -- how much of the hour's colour the map takes, 0 to 1
local SLOPES = 1                -- and how much of its light from one side

local light = { lit = true }    -- r, g, b: what all of the picture is multiplied by; lit: not everything has it yet

-- Open cities --------------------------------------------------------------------
-- A city, or a great tree or mountain with rooms in it, opens while the
-- pointer is on it and while the character shown is in it, once it is wide
-- enough on screen. Its textures lie on a ground of their own over the map's,
-- all of it shown at once and faded in and out together.
--
-- Stormwind opens a quarter at a time (Smooth Map Assets 1.0.1): their boxes
-- reach over one another, so each has an outline to be found by,
-- SmoothMapAssets.places[n].line = { x, y, x, y, ... }, by its id.

local OPEN_WIDTH = 0.2          -- of the view's width: from further off it stays shut
local QUARTER_WIDTH = 0.05      -- the same for a city's quarter, so a whole city's worth of them opens from about as far
local OPEN_SECONDS = 0.25

local Cities = { lines = {} }   -- lines: [a quarter's name] = its outline

-- The city at a place of the picture, or its quarter there, or nil.
function Cities:At(x, y)
    for _, city in ipairs(ns.Relief.cities or {}) do
        if x >= city.x and y >= city.y and x < city.x + city.w and y < city.y + city.h
            and (not self.lines[city.name] or ns.Layers.InLine(self.lines[city.name], x, y)) then
            return city
        end
    end
end

-- x1 to y2: the view, in picture units, or nil to leave it as it was.
function Cities:Update(elapsed, x1, y1, x2, y2)
    local R, pool, view = ns.Relief, self.pool, self.view
    if x1 then
        view = view or {}
        view[1], view[2], view[3], view[4] = x1, y1, x2, y2
        self.view = view
    end
    if not view then return end
    x1, y1, x2, y2 = unpack(view)
    local function In(x, y)         -- the city at a place in the view
        if x and x >= x1 and x <= x2 and y >= y1 and y <= y2 then return self:At(x, y) end
    end
    local cx, cy = GetCursorPosition()
    local parent, state = pool.parent, self.state
    local k = parent:GetEffectiveScale()
    local wanted = In(cx / k - parent:GetLeft(), parent:GetTop() - cy / k)
        or state.headX and In(state.headX / self.scale, (state.headY - self.top) / self.scale)
    if wanted and wanted.w < (x2 - x1) * (self.lines[wanted.name] and QUARTER_WIDTH or OPEN_WIDTH) then wanted = nil end

    -- One at a time: the one shown closes before another opens.
    if not self.city and wanted then self.city, self.share = wanted, 0 end
    local city = self.city
    if not city then return end
    local share = math.max(0, math.min(1, self.share + (city == wanted and elapsed or -elapsed) / OPEN_SECONDS))
    if share == 0 and city ~= wanted then
        pool:Keep()
        self.city, self.level = nil, nil
        return
    end
    self.share = share
    pool:Fade(share)
    local level = R:CityLevel(city, 1 / ReliefMap.PixelsPerUnit(parent))
    if level ~= self.level then
        pool:Keep()
        self.level = level
        R:ForTextures(level, city.x, city.y, city.x + city.w, city.y + city.h, function(col, row, ...)
            local file, near, far = R:File(level, col, row, city)
            pool:Place(col .. ":" .. row, file, near, far, 0, ...)
        end, city)
    end
end

-- Journey map -------------------------------------------------------------------

local land                      -- the frame all of it is on, in picture units
local places                    -- state.toContent as it is here, once all of it is set up; false after a fault
local seen = {}                 -- the view it was laid out for, in those

local function Lay()
    local x1, y1, x2, y2 = unpack(seen)
    local perPixel = 1 / ReliefMap.PixelsPerUnit(land)
    local w, h = (x2 - x1) * ns.Water.PAST, (y2 - y1) * ns.Water.PAST
    ns.Ground:Update(x1, y1, x2, y2, perPixel)
    ns.Water:Update(x1 - w, y1 - h, x2 + w, y2 + h, perPixel)
end

-- Every frame the map is shown.
local function Step(_, elapsed)
    if not seen[1] then return end
    Cities:Update(elapsed)
    -- (some at a time: what was left over comes now)
    if ns.Ground.short or ns.Ground.more or ns.Water:More() then Lay() else ns.Ground:Rest(elapsed) end
    ns.Water:Draw(GetTime(), light.r, light.g, light.b, light.lit)
    light.lit = false
end

-- Gives all of the picture an hour's light: how much of its colour, and how
-- much of its light from one side, 0 to 1.
function ReliefMap:Light(hour, colour, slopes)
    local r, g, b, dark, side = ns.Sky.At(hour)
    local east, north = ns.Sky.From(hour)
    side = side * slopes
    light.r, light.g, light.b, light.lit = 1 + (r - 1) * colour, 1 + (g - 1) * colour, 1 + (b - 1) * colour, true
    -- (the slopes first: how bright they are goes by how much of them shows)
    ns.Ground:Slant(side, side * east, side * north)
    ns.Ground:Light(light.r, light.g, light.b, dark * colour)
    Cities.pool:Tint(light.r, light.g, light.b)
    if seen[1] then Lay() end
end

-- A line in the map's bottom right corner about Smooth Map, for who doesn't
-- have it: the painted map in place of the game's own.
function ReliefMap:Invite(overlay)
    local line = ns.CreditButton(overlay, "GameFontNormalSmall", "Like this map? Try my Smooth Map addon", {
        "Smooth Map", "The painted map in place of the game's own (M), with day and night, boats and caves to look into. Click to copy its link.",
        ns.SMOOTH_MAP,
    })
    line:SetFrameLevel(overlay:GetFrameLevel() + 30)
    line:SetPoint("BOTTOMRIGHT", -8, 9)
    -- (over bright land the letters alone can't be read)
    line:SetSize(line:GetWidth() + 14, 20)
    local plate = line:CreateTexture(nil, "BACKGROUND")
    plate:SetAllPoints()
    plate:SetColorTexture(0, 0, 0, 0.6)
    line:Hide()
    local has = C_AddOns.DoesAddOnExist("SmoothMap")
    --@debug@
    has = false         -- (a dev install shows it either way)
    --@end-debug@
    if not has then self.invite = line end
end

-- Puts the map on the relief if there is one and terrain is on, else takes it
-- off it, and says which. A fault in setting it up is reported, and leaves
-- the map as it always was. layers: those of the usual map's art.
function ReliefMap:Begin(state, layers)
    local on = self.SHIPS and ns.db.terrain and places ~= false and self:Load() or false
    if on and not places then
        places = false
        ns.SafeShow(self.Setup, self, state, layers[1])     -- (gives places once all of it is there)
        on = places and true or false
    end
    self.on = on
    if on then state.toContent = places end
    if land then land:SetShown(on) end
    if self.invite then self.invite:SetShown(on) end
    for _, layer in ipairs(layers) do layer:SetShown(not on) end
    if ns.Islands.layer then ns.Islands.layer:SetShown(not on) end
    return on
end

-- In place of Map.lua's SetupWorld: every continent placed on the relief,
-- which spans the map's width, and nothing else drawn under the path.
function ReliefMap:Setup(state, layer)
    local R = ns.Relief
    local scale = state.W / R.width
    local top = (state.H - R.height * scale) / 2
    self.scale, self.top, self.perYard = scale, top, 512 / (1600 / 3) * scale
    local toContent = {}
    for mapID in pairs(R.maps) do
        -- (mode: a path point's, as those of a flight are up in the air)
        toContent[mapID] = function(x, y, mode)
            local px, py = R:ToPicture(mapID, x, y, mode == "t" and R:FlightHeight(mapID, x, y) or nil)
            return px * scale, top + py * scale
        end
    end
    ns.ReliefTrips:Use(SmoothMapAssets.living and SmoothMapAssets.living.fleet, scale, top)
    for _, place in ipairs(SmoothMapAssets.places or {}) do
        if place.line then Cities.lines[place.id] = place.line end
    end
    -- All in the frame levels of the usual map's art, which is hidden: the land
    -- one under its lowest layer, its slopes and lights over it (Ground.lua),
    -- the water, the surf over that, and the open cities, which have water
    -- of their own in the picture.
    land = ns.Layers.Over(layer:GetParent(), 1)
    land:ClearAllPoints()
    land:SetScale(scale)
    land:SetSize(R.width, R.height)
    land:SetPoint("TOPLEFT", 0, -top / scale)
    ns.Ground:Create(land)
    ns.Water:Create(ns.Layers.Over(land, 3), 0)
    Cities.pool = ns.Ground.CreatePool(ns.Layers.Over(land, 5), "BACKGROUND", "BLEND")
    Cities.state, Cities.scale, Cities.top = state, scale, top
    self:Light(HOUR, COLOUR, SLOPES)
    -- (runs only while the map is shown, as the pointer moves without the view moving)
    land:SetScript("OnUpdate", Step)
    places = toContent
end

-- As the journey map's view moves: x1, y1 to x2, y2 of its content shows.
function ReliefMap:Update(x1, y1, x2, y2)
    local scale, top = self.scale, self.top
    seen[1], seen[2], seen[3], seen[4] = x1 / scale, (y1 - top) / scale, x2 / scale, (y2 - top) / scale
    Lay()
    Cities:Update(0, unpack(seen))
end
