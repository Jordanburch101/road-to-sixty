local _, ns = ...

-- /rts reliefprobe: the painted relief map (#283) tried out in game, from
-- the data addon RoadToSixty_Relief (apps/map-data), which this loads.
-- Developer only, and it changes nothing that is saved: every switch here
-- lasts until /reload.
--
-- The window's top row asked whether this client loads compressed textures
-- from an addon's folder: one picture saved four ways, each with its format's
-- name painted into its pixels, and a file that doesn't exist, as SetTexture
-- returns true for one of those too and only what shows counts. Forever does
-- (seen in game 2026-12-23): BLP as DXT1, with mipmaps and without, and
-- uncompressed, all draw as TGA does, and the missing file draws black.
--
-- Under it, the relief with this character's path and position on it. Drag
-- to pan, wheel to zoom. The line below reads out the frame time, the
-- textures shown and the place under the character. /rts reliefprobe sweep
-- pans and zooms by itself for SWEEP_SECONDS and prints the frame times.
--
-- /rts reliefmap opens the journey map with the relief as its ground, for
-- this session. The map places everything through one function a continent
-- (state.toContent), so its path, markers and replay follow the picture's
-- lean by themselves once those functions do. The world map art, zone art,
-- islands and minimap tiles are left out, as they are drawn flat, and with
-- them the terrain button; the zones' names are written here instead.
-- apps/map-data's scripts/preview-map.lua runs all of it without the game.

local ReliefProbe = { on = false }
ns.ReliefProbe = ReliefProbe

local DATA = "RoadToSixty_Relief"
local BASE_LEVEL = 4            -- always drawn under the rest, so a texture still loading isn't a hole

-- The data addon's table, loading it the first time. Nil, with the reason
-- printed, when it can't be.
local function Relief()
    if RoadToSixtyRelief then return RoadToSixtyRelief end
    local loaded, reason = C_AddOns.LoadAddOn(DATA)
    if RoadToSixtyRelief then return RoadToSixtyRelief end
    ns.Print(("The relief map's data addon (%s) did not load: %s."):format(DATA,
        loaded and "its data has not been built" or tostring(reason)))
end

-- Screen pixels to one of a frame's own units (Blizzard's ConvertPixelsToUI
-- the other way round).
local function PixelsPerUnit(frame)
    return frame:GetEffectiveScale() * select(2, GetPhysicalScreenSize()) / 768
end

-- Ground ------------------------------------------------------------------------
-- The relief's textures on a frame laid out in units of its own: ToFrame is
-- how many of those a picture unit is, and x, y where its corner goes.

local Ground = {}
Ground.__index = Ground

local function CreateGround(parent, scale, x, y)
    local sea = parent:CreateTexture(nil, "BACKGROUND", nil, -8)
    sea:SetTexture(RoadToSixtyRelief:SeaFile())
    return setmetatable({ parent = parent, scale = scale, x = x, y = y, sea = sea,
        active = {}, free = {}, count = 0, snap = false, sharp = true }, Ground)
end

function Ground:Place(key, level, col, row, left, top, right, bottom)
    local R = RoadToSixtyRelief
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
    local R, s = RoadToSixtyRelief, self.scale
    self.sea:ClearAllPoints()
    self.sea:SetPoint("TOPLEFT", self.parent, "TOPLEFT", x1 - (x2 - x1), -(y1 - (y2 - y1)))
    self.sea:SetPoint("BOTTOMRIGHT", self.parent, "TOPLEFT", x2 + (x2 - x1), -(y2 + (y2 - y1)))
    local best, part = R:LevelsFor(perPixel / s)
    if not self.sharp then part = nil end
    local wanted, count = {}, 0
    local function Want(level)
        R:ForTextures(level, (x1 - self.x) / s, (y1 - self.y) / s, (x2 - self.x) / s, (y2 - self.y) / s,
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

-- Probe window ------------------------------------------------------------------

local W, H = 900, 520           -- the view
local TEST = 128                -- a test picture
local MAX_ZOOM = 4              -- frame units a picture unit
local LINE_WIDTH = 3
local LINE_GAP = 3              -- points nearer than this on screen share a line
local MAX_LINES = 4000
local MARGIN = 0.5              -- lines are built this far past the view, in views
local SWEEP_SECONDS = 12
local ARROW = "Interface\\WorldMap\\WorldMapArrow"

local TESTS = {
    { "test_tga", "TGA (known to load)" },
    { "test_dxt_mips", "BLP, DXT1, mipmaps" },
    { "test_dxt", "BLP, DXT1" },
    { "test_raw", "BLP, uncompressed" },
    { "no_such_file", "A missing file" },
}

-- Flight masters (TaxiNodes, build 1.60.1.71427; Goldshire has none, so its
-- crossroads), to check the picture's lean by eye: each mark should stand by
-- its own, not in the middle of its town (Gadgetzan's is outside the wall).
-- The last two stand inside, under the ground the map shows.
local PLACES = {
    { "Goldshire", 0, -9464, 62 },
    { "Stormwind", 0, -8833, 479 },
    { "Sentinel Hill", 0, -10629, 1037 },
    { "Booty Bay", 0, -14272, 300 },
    { "Light's Hope Chapel", 0, 2271, -5341 },
    { "Crossroads", 1, -442, -2596 },
    { "Thunder Bluff", 1, -1197, 30 },
    { "Orgrimmar", 1, 1678, -4316 },
    { "Rut'theran Village", 1, 8644, 841 },
    { "Everlook", 1, 6799, -4742 },
    { "Gadgetzan", 1, -7224, -3735 },
    { "Ironforge", 0, -4822, -1155 },
    { "Undercity", 0, 1569, 268 },
}

local frame, canvas, content, overlay, ground, arrow, readout
local lines, marks = {}, {}
local path                      -- the character's points on the picture (ProjectPath)
local view = { x = 0, y = 0, zoom = 0.05 }     -- the picture's place at the middle, and frame units a picture unit
local built                     -- the area and zoom the lines were built for
local drag, sweep, place
local shownLines = 0
local times = { n = 0, total = 0, worst = 0, lua = 0, at = 0 }

-- This character's path on the picture, from the recorder's own decoded
-- copies, which this only reads.
local function ProjectPath()
    local R, started = RoadToSixtyRelief, debugprofilestop()
    local p = { x = {}, y = {}, mode = {}, band = {}, starts = {}, n = 0 }
    local changes, nextChange = ns.Map.Timelines(ns.char.events), 1
    local band = ns.Style.LevelBand(changes[1] and changes[1][6] or 1)
    for _, seg in ipairs(ns.Recorder:GetPaths()) do
        for i = 1, #seg.x do
            while changes[nextChange] and changes[nextChange][1] <= seg.t[i] do
                band = ns.Style.LevelBand(changes[nextChange][6])
                nextChange = nextChange + 1
            end
            local x, y = R:ToPicture(seg.c, seg.x[i], seg.y[i])
            if x then
                p.n = p.n + 1
                p.x[p.n], p.y[p.n], p.mode[p.n], p.band[p.n], p.starts[p.n] = x, y, seg.m, band, i == 1
            end
        end
    end
    p.ms = debugprofilestop() - started
    return p
end

-- Lines for the points in and near the view, nearer ones than gap picture
-- units run together. False when there are more than MAX_LINES.
local function BuildLines(x1, y1, x2, y2, gap)
    local n, gapSq, width = 0, gap * gap, LINE_WIDTH / view.zoom
    local px, py = path.x, path.y
    local ax, ay
    for i = 1, path.n do
        local x, y = px[i], py[i]
        if path.starts[i] or not ax then
            ax, ay = x, y
        else
            local dx, dy = x - ax, y - ay
            local last = i == path.n or path.starts[i + 1] or path.mode[i + 1] ~= path.mode[i]
            if dx * dx + dy * dy >= gapSq or last then
                if math.max(ax, x) >= x1 and math.min(ax, x) <= x2 and math.max(ay, y) >= y1 and math.min(ay, y) <= y2 then
                    n = n + 1
                    if n > MAX_LINES then return false end
                    local line = lines[n] or content:CreateLine(nil, "ARTWORK")
                    lines[n] = line
                    line:SetStartPoint("TOPLEFT", content, ax, -ay)
                    line:SetEndPoint("TOPLEFT", content, x, -y)
                    line:SetColorTexture(ns.Style.LineColor(path.mode[i], path.band[i]))
                    line:SetThickness(width)
                    line:Show()
                end
                ax, ay = x, y
            end
        end
    end
    for i = n + 1, shownLines do lines[i]:Hide() end
    shownLines = n
    return true
end

local function UpdateLines(x1, y1, x2, y2)
    local z = view.zoom
    if built and x1 >= built[1] and y1 >= built[2] and x2 <= built[3] and y2 <= built[4]
        and z < built.zoom * 1.5 and z > built.zoom / 1.5 then
        if z ~= built.sized then
            for i = 1, shownLines do lines[i]:SetThickness(LINE_WIDTH / z) end
            built.sized = z
        end
        return
    end
    local mx, my = (x2 - x1) * MARGIN, (y2 - y1) * MARGIN
    x1, y1, x2, y2 = x1 - mx, y1 - my, x2 + mx, y2 + my
    local gap = LINE_GAP / z
    -- (a build given up leaves lines it had not come to: count them, so the next hides them)
    while not BuildLines(x1, y1, x2, y2, gap) do
        shownLines = math.max(shownLines, MAX_LINES)
        gap = gap * 2
    end
    built = { x1, y1, x2, y2, zoom = z, sized = z }
end

local function ToOverlay(x, y)
    return (x - view.x) * view.zoom + W / 2, -((y - view.y) * view.zoom + H / 2)
end

local function ApplyView()
    local R = RoadToSixtyRelief
    view.zoom = math.max(W / R.width, math.min(MAX_ZOOM, view.zoom))
    view.x = math.max(0, math.min(R.width, view.x))
    view.y = math.max(0, math.min(R.height, view.y))
    local z = view.zoom
    local x1, y1 = view.x - W / (2 * z), view.y - H / (2 * z)
    local x2, y2 = x1 + W / z, y1 + H / z
    content:SetScale(z)
    content:SetPoint("TOPLEFT", canvas, "TOPLEFT", -x1, y1)
    ground:Update(x1, y1, x2, y2, 1 / PixelsPerUnit(content))
    UpdateLines(x1, y1, x2, y2)
    for _, m in ipairs(marks) do m:SetPoint("CENTER", overlay, "TOPLEFT", ToOverlay(m.x, m.y)) end
end

-- Where the character is, as the recorder places them (inside an instance,
-- where they went in): the map, world x, y, and the picture's x, y, height.
local function Character()
    local c, x, y = ns.Recorder:Position()
    if not c then return end
    local px, py, height = RoadToSixtyRelief:ToPicture(c, x, y)
    if px then return c, x, y, px, py, height end
end

local function Go(x, y, zoom)
    view.x, view.y, view.zoom = x, y, zoom
    ApplyView()
end

local function FindMe()
    local c, _, _, x, y = Character()
    if c then
        Go(x, y, 0.8)
    else
        ns.Print("The relief map has no place for where this character is.")
    end
end

local function OnUpdate(_, elapsed)
    local started = debugprofilestop()
    if sweep then
        sweep.t = sweep.t + elapsed
        -- The first moments, while the first textures load, are left out.
        if sweep.t > 1 then
            sweep.n, sweep.total = sweep.n + 1, sweep.total + elapsed * 1000
            sweep.worst = math.max(sweep.worst, elapsed * 1000)
            if elapsed > 1 / 30 then sweep.slow = sweep.slow + 1 end
        end
        local a = sweep.t / SWEEP_SECONDS
        if a >= 1 then
            ns.Print(("Relief sweep: mean %.2f ms a frame (%.0f fps), worst %.1f ms, %d of %d frames over 33 ms; %d textures made, %d lines at most %d."):format(
                sweep.total / sweep.n, 1000 * sweep.n / sweep.total, sweep.worst,
                sweep.slow, sweep.n, ground.count + #ground.free, shownLines, MAX_LINES))
            sweep = nil
        else
            -- Out and in twice while circling the place it began at.
            local z = 0.08 * 25 ^ (0.5 - 0.5 * math.cos(a * 4 * math.pi))
            Go(sweep.x + 3000 * math.sin(a * 6 * math.pi), sweep.y + 1500 * math.sin(a * 10 * math.pi), z)
        end
    elseif drag then
        local cx, cy = GetCursorPosition()
        local s = canvas:GetEffectiveScale() * view.zoom
        Go(drag.x - (cx - drag.cx) / s, drag.y + (cy - drag.cy) / s, view.zoom)
    end

    local c, wx, wy, px, py, height = Character()
    arrow:SetShown(c ~= nil)
    if c then
        arrow:SetPoint("CENTER", overlay, "TOPLEFT", ToOverlay(px, py))
        local facing = GetPlayerFacing()
        if facing then arrow:SetRotation(facing) end
    end

    local t = times
    t.n, t.total, t.worst = t.n + 1, t.total + elapsed * 1000, math.max(t.worst, elapsed * 1000)
    t.lua, t.at = t.lua + debugprofilestop() - started, t.at + elapsed
    if t.at >= 0.5 then
        local at = c and ("map %d, world %d, %d, %.0f yards up, picture %.0f, %.0f"):format(c, wx, wy, height, px, py)
            or "no place on this map"
        readout:SetText(("Frame %.1f ms (worst %.1f), Lua %.2f ms  \194\183  %d textures, level %s  \194\183  %d lines of %d points (projected in %.0f ms)  \194\183  zoom %.2f\nCharacter: %s"):format(
            t.total / t.n, t.worst, t.lua / t.n, ground.count, ground.level or 0,
            shownLines, path.n, path.ms, view.zoom, at))
        t.n, t.total, t.worst, t.lua, t.at = 0, 0, 0, 0, 0
    end
end

local function CreateTests()
    for i, test in ipairs(TESTS) do
        local x = 12 + (i - 1) * (TEST + 52)
        local back = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
        back:SetSize(TEST + 4, TEST + 4)
        back:SetPoint("TOPLEFT", x - 2, -28)
        back:SetColorTexture(0.4, 0.4, 0.4)
        local black = frame:CreateTexture(nil, "BORDER")
        black:SetSize(TEST, TEST)
        black:SetPoint("TOPLEFT", x, -30)
        black:SetColorTexture(0, 0, 0)
        local tex = frame:CreateTexture(nil, "ARTWORK")
        tex:SetSize(TEST, TEST)
        tex:SetPoint("TOPLEFT", x, -30)
        tex:SetTexture("Interface\\AddOns\\" .. DATA .. "\\Test\\" .. test[1], "CLAMP", "CLAMP", "TRILINEAR")
        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOP", tex, "BOTTOM", 0, -4)
        label:SetText(test[2])
    end
end

local function CreateMarks()
    for i, p in ipairs(PLACES) do
        local m = CreateFrame("Frame", nil, overlay)
        m:SetSize(12, 12)
        m.x, m.y = RoadToSixtyRelief:ToPicture(p[2], p[3], p[4])
        for _, size in ipairs({ { 12, 2 }, { 2, 12 } }) do
            local bar = m:CreateTexture(nil, "ARTWORK")
            bar:SetSize(size[1], size[2])
            bar:SetPoint("CENTER")
            bar:SetColorTexture(1, 0.1, 0.1)
        end
        local label = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", m, "RIGHT", 2, 0)
        label:SetText(p[1])
        marks[i] = m
    end
end

-- The window with its test pictures, which need nothing but the files.
local function CreateWindow()
    frame = CreateFrame("Frame", "RoadToSixtyReliefProbe", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(W + 24, H + TEST + 124)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetScale(math.min(1, UIParent:GetHeight() * 0.95 / (H + TEST + 124)))
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "RoadToSixtyReliefProbe")
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Relief probe: which formats load, and the relief map")
    CreateTests()

    canvas = CreateFrame("Frame", nil, frame)
    canvas:SetSize(W, H)
    canvas:SetPoint("TOPLEFT", 12, -(TEST + 50))
    readout = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    readout:SetPoint("TOPLEFT", canvas, "BOTTOMLEFT", 0, -6)
    readout:SetJustifyH("LEFT")
end

local function CreateMap()
    canvas:SetClipsChildren(true)
    canvas:EnableMouse(true)
    canvas:EnableMouseWheel(true)
    content = CreateFrame("Frame", nil, canvas)
    content:SetSize(RoadToSixtyRelief.width, RoadToSixtyRelief.height)
    ground = CreateGround(content, 1, 0, 0)
    overlay = CreateFrame("Frame", nil, canvas)
    overlay:SetAllPoints()
    overlay:SetFrameLevel(content:GetFrameLevel() + 5)
    arrow = overlay:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(28, 28)
    arrow:SetTexture(ARROW)
    arrow:SetSnapToPixelGrid(false)
    arrow:SetTexelSnappingBias(0)
    CreateMarks()

    canvas:SetScript("OnMouseDown", function()
        local cx, cy = GetCursorPosition()
        drag, sweep = { cx = cx, cy = cy, x = view.x, y = view.y }, nil
    end)
    canvas:SetScript("OnMouseUp", function() drag = nil end)
    canvas:SetScript("OnMouseWheel", function(_, delta)
        -- The place under the cursor stays there.
        local cx, cy = GetCursorPosition()
        local s = canvas:GetEffectiveScale()
        local dx, dy = cx / s - canvas:GetLeft() - W / 2, canvas:GetTop() - cy / s - H / 2
        local old = view.zoom
        view.zoom = math.max(W / RoadToSixtyRelief.width, math.min(MAX_ZOOM, old * (delta > 0 and 1.25 or 0.8)))
        view.x, view.y = view.x + dx / old - dx / view.zoom, view.y + dy / old - dy / view.zoom
        drag = nil
        ApplyView()
    end)

    local last
    local function Button(text, width, onClick)
        local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        button:SetSize(width, 22)
        button:SetText(text)
        if last then
            button:SetPoint("LEFT", last, "RIGHT", 4, 0)
        else
            button:SetPoint("TOPLEFT", canvas, "BOTTOMLEFT", 0, -36)
        end
        button:SetScript("OnClick", onClick)
        last = button
    end
    Button("Find me", 80, FindMe)
    Button("Whole world", 100, function() Go(RoadToSixtyRelief.width / 2, RoadToSixtyRelief.height / 2, 0) end)
    Button("Next place", 100, function()
        place = (place or 0) % #PLACES + 1
        Go(marks[place].x, marks[place].y, 1)
    end)
    Button("Marks: on", 100, function(self)
        local show = not marks[1]:IsShown()
        for _, m in ipairs(marks) do m:SetShown(show) end
        self:SetText(show and "Marks: on" or "Marks: off")
    end)
    Button("Level 9: on", 100, function(self)
        ground.sharp = not ground.sharp
        self:SetText(ground.sharp and "Level 9: on" or "Level 9: off")
        ApplyView()
    end)
    Button("Snapping: off", 110, function(self)
        ground:Clear()
        ground.snap = not ground.snap
        self:SetText(ground.snap and "Snapping: on" or "Snapping: off")
        ApplyView()
    end)

    frame:SetScript("OnHide", function() drag, sweep = nil, nil end)
end

local mapState                  -- nil until the map is first shown, then "ready" or "broken"

local function ShowMap(arg)
    local first = not mapState
    if first then
        mapState = "broken"     -- until all of it is there
        CreateMap()
    end
    path, built = ProjectPath(), nil
    if first and Character() then
        FindMe()
    elseif first then
        Go(RoadToSixtyRelief.width / 2, RoadToSixtyRelief.height / 2, 0)
    else
        ApplyView()
    end
    mapState = "ready"
    frame:SetScript("OnUpdate", OnUpdate)
    if arg == "sweep" then
        sweep = { t = 0, n = 0, total = 0, worst = 0, slow = 0, x = view.x, y = view.y }
    end
end

ns.Command("reliefprobe", "the relief map tried out: which texture formats load, and the path on it; 'sweep' times it (developer)", function(arg)
    if not frame then CreateWindow() end
    frame:Show()
    -- The pictures above answer the first question by themselves, so nothing
    -- that goes wrong with the map may take them away.
    if mapState == "broken" then
        ns.Print("The map part failed before: type /reload to try it again.")
    elseif Relief() then
        local ok, err = pcall(ShowMap, arg)
        if not ok then
            mapState = "broken"
            frame:SetScript("OnUpdate", nil)
            readout:SetText("The map part failed: " .. tostring(err))
            ns.Print("Relief probe, map part: " .. tostring(err))
        end
    else
        readout:SetText("The map needs the data addon, which did not load (see chat). The pictures above don't.")
    end
end)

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
        if not (info and c and middle and west and RoadToSixtyRelief.maps[c]) then return end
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
        local show = zoom <= LABEL_ZOOM and l[5] * ReliefProbe.perYard * zoom > l[1]:GetStringWidth() * LABEL_ROOM
        l[1]:SetShown(show)
        if show then l[1]:SetPoint("CENTER", labelFrame, "TOPLEFT", ns.Map:WorldToCanvas(l[2], l[3], l[4])) end
    end
end

-- In place of Map.lua's SetupWorld: every continent placed on the relief,
-- which spans the map's width, and nothing else drawn under the path.
function ReliefProbe:Setup(state, layer)
    local R = RoadToSixtyRelief
    local scale = state.W / R.width
    local top = (state.H - R.height * scale) / 2
    mapGround = CreateGround(layer, scale, 0, top)
    self.perYard = 512 / (1600 / 3) * scale
    for mapID in pairs(R.maps) do
        state.toContent[mapID] = function(x, y)
            local px, py = R:ToPicture(mapID, x, y)
            return px * scale, top + py * scale
        end
    end
    local content = layer:GetParent()
    CreateLabels(content:GetParent(), content)
    return true
end

-- As the journey map's view moves: x1, y1 to x2, y2 of its content shows.
function ReliefProbe:Update(x1, y1, x2, y2)
    mapGround:Update(x1, y1, x2, y2, 1 / PixelsPerUnit(mapGround.parent))
    PlaceLabels(mapGround.parent:GetParent():GetScale())
end

ns.Command("reliefmap", "open the journey map with the relief map as its ground, until /reload (developer)", function()
    if not ReliefProbe.on and _G["RoadToSixtyJourneyFrame"] then
        ns.Print("The journey map is already set up: type /reload, then /rts reliefmap before opening it.")
        return
    end
    if not Relief() then return end
    ReliefProbe.on = true
    ns.Map:Open()
end)
