local _, ns = ...

-- Other addons' layers over the map: a frame with no picture of its own, laid
-- on the whole map or at its corner, that holds many marks, areas and lines
-- (OneMoreQuest's; those may hold further ones, each at a scale of its own).
-- Moved as one marker, all in it would lie wrong. So the layer stays, and
-- each thing in it is hung on the painted map by its own place:
--
--   marks, hung by their middle: on an anchor, as large as they are
--   shapes, hung by a corner: drawn on the ground, so they grow with it.
--     Their layer is given the picture's scale, and they lie on the picture
--     itself, with no anchors
--   lines: both ends on an anchor
--   pieces held by two points or more (strokes made of a picture): each on
--     an anchor of its own
--
-- A thing may be tied to the map itself, or to a layer round its own
-- (EllesmereUI's, RareScanner's): it is the same but for where that begins. A
-- mark whose own level is under the painted map is lifted over it. The
-- layer round them all may have no place at all (Polestar's), only frames in
-- it that are tied to the map: marks, areas as wide as their ground, which
-- are given the picture's scale each, and layers with the way's lines.
--
-- What an addon draws on the map itself, with no frame of its own, and any
-- layer of small marks and lines that is lower than the painted map, is
-- lifted over it. A layer with large pictures is another flat map: it stays
-- where it is, under ours.
--
-- A layer at the level of the flat map's explored land holds more of that
-- (Polestar's, EllesmereUI's), and is out of sight while ours shows.
--
-- An owner may place its things past their SetPoint, so there is nothing to
-- hook: they are looked through ten times a second, and every frame while new
-- ones come. One that hangs on the layer again was placed anew. We place them
-- past their SetPoint too: an owner may keep there what it last gave them, and
-- would put them all back with its next drawing.

local Trays = {}
ns.Trays = Trays

local MIDDLE = {                -- from each point of a thing to its middle, in its width and height
    TOPLEFT = { 0.5, -0.5 }, TOP = { 0, -0.5 }, TOPRIGHT = { -0.5, -0.5 }, LEFT = { 0.5, 0 }, CENTER = { 0, 0 },
    RIGHT = { -0.5, 0 }, BOTTOMLEFT = { 0.5, 0.5 }, BOTTOM = { 0, 0.5 }, BOTTOMRIGHT = { -0.5, 0.5 },
}
local FROM = {                  -- where each point of a layer lies from its upper left, in its width and height
    TOPLEFT = { 0, 0 }, TOP = { 0.5, 0 }, TOPRIGHT = { 1, 0 }, LEFT = { 0, -0.5 }, CENTER = { 0.5, -0.5 }, RIGHT = { 1, -0.5 },
    BOTTOMLEFT = { 0, -1 }, BOTTOM = { 0.5, -1 }, BOTTOMRIGHT = { 1, -1 },
}
Trays.FROM = FROM
local AWAY = -100000            -- a point nothing at which is seen
local MAP = { x = 0, y = 0 }     -- where the map itself begins, as a layer does
local SMALL, ART = 64, 100      -- in the flat map's units: how large a mark may be, and from what size on a picture is a piece of a map
Trays.SMALL = SMALL

local canvas, content, over, bare       -- (over: a frame at the level that icons are to be at least)
local fog                       -- the level of the flat map's explored land
local grown = {}                -- [thing] = true: a frame as large as its ground, which has a scale of ours
local shown, across             -- the map the game shows, and how many of the picture's units one of the canvas's is there
local trays = {}                -- [frame] = { things, children, regions, stamp, x, y, scale, own, given }
local tops = {}                 -- those on the canvas itself, in order
local scaled = {}               -- the layers whose scale is ours, those that hold others first
local restless = {}             -- [thing] = until when it is looked at every frame: its owner goes on placing it (a patch under somebody who walks)
local busy = 0                  -- until when all are, as new ones come
local free, made = {}, 0        -- anchors not in use, and how many there are in all
Trays.trays, Trays.tops = trays, tops       -- (for the test)
Trays.took = 0                  -- milliseconds the last look through all took

-- How far a frame's corner lies from the corner it is tied to, by whichever of its points that is.
local function Corner(frame)
    local point, _, _, x, y = frame:GetPoint(1)
    if x == AWAY then return 0, 0 end
    if point == "TOPLEFT" then return x, y end
    local w, h = frame:GetSize()
    return x + (MIDDLE[point][1] - 0.5) * w, y + (MIDDLE[point][2] + 0.5) * h
end

-- Whether a frame is such a layer, on the canvas or in another one.
function Trays:Is(frame, parent)
    if trays[frame] then return true end
    if frame:IsMouseEnabled() or frame:IsObjectType("Button") then return false end
    local w, h = frame:GetSize()
    if not (w and h) then return false end
    local n = frame:GetNumPoints()
    if n == 0 then
        if parent ~= canvas then return w <= 2 and h <= 2 end
        -- (no place, no picture, and frames in it)
        return frame:GetObjectType() == "Frame" and frame:GetNumRegions() == 0 and frame:GetNumChildren() > 0
    end
    local point, to, toPoint, x, y = frame:GetPoint(1)
    if toPoint ~= "TOPLEFT" then return false end
    if point ~= "TOPLEFT" then
        -- (as large as the map and hung by its middle: Shortest Path Forever's way)
        local dx, dy = Corner(frame)
        return n == 1 and parent ~= canvas and (to == canvas or to == parent) and w * frame:GetScale() >= canvas:GetWidth() * 0.9
            and math.abs(dx) < 1 and math.abs(dy) < 1
    end
    if n == 1 and to ~= parent then
        -- (on all of the map, though it is in another layer)
        return to == canvas and x == 0 and y == 0 and (w <= 2 and h <= 2 or w * frame:GetScale() >= canvas:GetWidth() * 0.9)
    end
    if n == 2 and (to == parent or to == canvas) then           -- (laid on all of it)
        local point2, to2, toPoint2 = frame:GetPoint(2)
        return point == "TOPLEFT" and point2 == "BOTTOMRIGHT" and to2 == to and toPoint2 == "BOTTOMRIGHT" and x == 0 and y == 0
    end
    if n > 1 then return false end
    if w <= 2 and h <= 2 then return x == 0 and y == 0 end
    -- (one zone's part of a larger map: only frames in it)
    return parent ~= canvas and frame:GetNumChildren() > 0 and frame:GetNumRegions() == 0
end

local function Drop(anchor)
    anchor.uses = anchor.uses - 1
    if anchor.uses > 0 then return end
    if anchor.tray.anchors[anchor.key] == anchor then anchor.tray.anchors[anchor.key] = nil end
    anchor:ClearAllPoints()
    free[#free + 1] = anchor
end

local function Lay(anchor)
    local px, py = ns.Markers:Spot(shown, anchor.x / canvas:GetWidth(), -anchor.y / canvas:GetHeight())
    anchor:ClearAllPoints()
    if px then
        anchor:SetPoint("CENTER", content, "TOPLEFT", px, -py)
    else
        anchor:SetPoint("CENTER", canvas, "TOPLEFT", AWAY, 0)
    end
    anchor.stamp = anchor.tray.stamp
end

-- An anchor at a place of the canvas, y up. What lies on one place (a mark and its glow) shares it.
local function Anchor(tray, x, y)
    local key = math.floor(x * 16 + 0.5) * 65536 - math.floor(y * 16 + 0.5)
    local anchor = tray.anchors[key]
    if not anchor then
        anchor = table.remove(free)
        if not anchor then
            anchor = CreateFrame("Frame", nil, content)
            anchor:SetSize(1, 1)
            made = made + 1
        end
        anchor.uses, anchor.tray, anchor.key = 0, tray, key
        tray.anchors[key] = anchor
    end
    anchor.x, anchor.y, anchor.uses = x, y, anchor.uses + 1
    if anchor.uses == 1 or anchor.stamp ~= tray.stamp then Lay(anchor) end
    return anchor
end

-- One of the game's own methods, past what an owner put in its place.
local function Raw(region, name)
    local methods = getmetatable(region)
    methods = methods and methods.__index
    return type(methods) == "table" and methods[name] or region[name]
end

local function Forget(thing)
    for _, name in ipairs({ "a", "b" }) do
        if thing[name] then
            Drop(thing[name])
            thing[name] = nil
        end
    end
    for _, anchor in ipairs(thing.more or {}) do Drop(anchor) end
    thing.more = nil
end

-- Where a point of the map, or of a layer, lies on the canvas; nil for anything else, such as another mark.
local function Base(tray, to, point)
    if to == canvas then return FROM[point][1] * canvas:GetWidth(), FROM[point][2] * canvas:GetHeight() end
    local on = to == nil and tray or trays[to]
    if not (on and on.x) then return end
    local w, h = on.frame:GetSize()
    return on.x + FROM[point][1] * w * on.scale, on.y + FROM[point][2] * h * on.scale
end

-- What its owner goes on placing, many times a second (dots that run along a way, a patch under somebody who walks), is hung again
-- as it does, and looked at every frame for those who do it past their own methods.
local HangLine, Hang
local ENDS = { a = "StartPoint", b = "EndPoint" }
local function Often(tray, region, thing)
    thing.often = (thing.often or 0) + 1
    if thing.often <= 2 then return end
    thing.region, thing.tray = region, tray
    restless[thing] = GetTime() + 2
    if not thing.hooked then
        thing.hooked = true
        hooksecurefunc(region, "SetPoint", function()
            if thing.tray.hung and restless[thing] then Hang(thing.tray, region, thing) end
        end)
    end
end

function HangLine(tray, line, thing)
    local anew, moved = thing.stamp ~= tray.stamp, false
    for key, name in pairs(ENDS) do
        local point, to, x, y = line["Get" .. name](line)
        if point and (to == nil or to ~= thing[key]) then
            -- (one end may hang on a mark, which has its place already)
            thing[name] = Base(tray, to, point) and { point, to or tray.frame, x, y } or nil
            moved = moved or thing[name] ~= nil
        end
    end
    if not (moved or anew) then return end
    -- A way is drawn anew all at once, with the lines there are (Shortest Path Forever's, as one walks): each is hung again as it is
    -- placed, or the whole way would flash where the flat map has it.
    if not thing.hooked then
        thing.hooked, thing.tray = true, tray
        hooksecurefunc(line, "SetEndPoint", function()
            if thing.tray.hung and not thing.tray.lost and trays[line:GetParent()] == thing.tray and thing.tray.things[line] == thing then pcall(HangLine, thing.tray, line, thing) end
        end)
    end
    Forget(thing)
    thing.stamp = tray.stamp
    for key, name in pairs(ENDS) do
        local own = thing[name]
        if own then
            local x, y = Base(tray, own[2], own[1])
            thing[key] = Anchor(tray, x + own[3] * tray.scale, y + own[4] * tray.scale)
            Raw(line, "Set" .. name)(line, "CENTER", thing[key], 0, 0)
        end
    end
end

-- The scale at which a frame is as large as its ground.
local function Grow(thing)
    local region = thing.region
    local want = thing.own * thing.tray.scale * across * content:GetEffectiveScale() / region:GetParent():GetEffectiveScale()
    if not thing.given or math.abs(want / thing.given - 1) > 0.0001 then
        region:SetScale(want)
        thing.given = region:GetScale()
    end
end

-- A picture held by several points, each on its own place of the ground. (It leans with the land then; a stroke made that way is a
-- little thinner than on the flat map.)
local function HangAll(tray, region, thing, n)
    local _, first = region:GetPoint(1)
    if first ~= thing.on then
        local points = {}
        for i = 1, n do
            local point, to, toPoint, x, y = region:GetPoint(i)
            if not Base(tray, to, toPoint) then return end
            points[i] = { point, to or tray.frame, toPoint, x, y }
        end
        if region:GetWidth() * region:GetScale() * tray.scale > canvas:GetWidth() * 0.9 then return end          -- (a map's own art)
        if thing.on then Often(tray, region, thing) end
        thing.points = points
    elseif not thing.on or thing.stamp == tray.stamp then
        return
    end
    Forget(thing)
    local s, more = tray.scale * region:GetScale(), {}
    Raw(region, "ClearAllPoints")(region)
    for i, own in ipairs(thing.points) do
        local x, y = Base(tray, own[2], own[3])
        more[i] = Anchor(tray, x + own[4] * s, y + own[5] * s)
        Raw(region, "SetPoint")(region, own[1], more[i], "CENTER", 0, 0)
    end
    thing.more, thing.on, thing.stamp = more, more[1], tray.stamp
end

function Hang(tray, region, thing)
    local n = region:GetNumPoints()
    if n > 1 then
        if region:IsObjectType("Texture") then HangAll(tray, region, thing, n) end
        return
    end
    local point, to, toPoint, x, y = region:GetPoint(1)
    if thing.on == nil or to ~= thing.on then
        if not Base(tray, to, toPoint) then return end
        if thing.on then Often(tray, region, thing) end
        thing.points = nil
        thing.point, thing.x, thing.y, thing.to, thing.rel = point, x, y, to or tray.frame, toPoint
    elseif thing.points or thing.stamp == tray.stamp then
        if thing.points then HangAll(tray, region, thing, n) end
        return
    end
    point, x, y = thing.point, thing.x, thing.y
    local w, h = region:GetSize()
    local mx, my, own = MIDDLE[point][1] * w, MIDDLE[point][2] * h, region:GetScale()
    if own == thing.given then own = thing.own end
    local frame, text = region:IsObjectType("Frame"), region:IsObjectType("FontString")
    if text then mx, my = 0, 0 end          -- (words keep their size: the point they were given is their place)
    local s, fx, fy = tray.scale * own, Base(tray, thing.to, thing.rel)
    if not fx then return end
    Forget(thing)
    thing.stamp = tray.stamp
    if point == "CENTER" or frame or text then
        thing.a = Anchor(tray, fx + (x + mx) * s, fy + (y + my) * s)
        thing.on = thing.a
        Raw(region, "SetPoint")(region, point, thing.a, "CENTER", -mx, -my)
        -- A picture nobody can point at, in the map's own units where marks are scaled against its zoom, is an area.
        if frame and point == "CENTER" and own == 1 and w > 4 and region:GetNumRegions() > 0 and math.abs(canvas:GetScale() - 1) > 0.01
            and not (region:IsMouseEnabled() or region:IsMouseMotionEnabled()) then
            thing.region, thing.tray, thing.own = region, tray, own
            grown[thing] = true
            Grow(thing)
        end
    else
        -- (by the point its owner gave it, so that the next one takes this one's place)
        local px, py = ns.Markers:Spot(shown, (fx + (x + mx) * s) / canvas:GetWidth(), -(fy + (y + my) * s) / canvas:GetHeight())
        thing.on = content
        local k = across * s
        Raw(region, "SetPoint")(region, point, content, "TOPLEFT", (px or AWAY) / k - mx, -(py or 0) / k - my)
    end
end

-- The scale at which a layer's shapes are as large as their ground; and at which marks in a layer inside such a one stay as they are.
local function Fit(tray)
    local frame, parent = tray.frame, trays[tray.frame:GetParent()]
    local now = frame:GetScale()
    if now ~= tray.given then tray.own, tray.given = now, nil end
    if not (tray.ground or parent and parent.given) then
        if tray.given then frame:SetScale(tray.own) end
        tray.given = nil
        return
    end
    scaled[#scaled + 1] = tray
    local want = tray.scale * (tray.ground and across * content:GetEffectiveScale() or canvas:GetEffectiveScale()) / frame:GetParent():GetEffectiveScale()
    if not tray.given or math.abs(want / tray.given - 1) > 0.0001 then
        frame:SetScale(want)
        tray.given = frame:GetScale()
    end
end

local function Known(frame)
    local tray = trays[frame]
    if not tray then
        tray = { frame = frame, things = {}, anchors = {}, regions = {}, children = {}, stamp = 0 }
        trays[frame] = tray
    end
    return tray
end

-- The scale its owner gave a layer.
local function Own(frame)
    local tray, now = trays[frame], frame:GetScale()
    return tray and now == tray.given and tray.own or now
end

-- x, y: where its corner lies on the canvas, y up; scale: how many of the canvas's units one of its own is.
local epoch = 0
local Release
-- Lifts a layer that is lower than the painted map, if it holds marks and no map; and puts it back once it does.
local function Lift(tray, small, large)
    local frame, level = tray.frame, tray.frame:GetFrameLevel()
    if tray.level and level ~= over:GetFrameLevel() then tray.level = nil end
    if small and not large and level < over:GetFrameLevel() then
        tray.level = level
        frame:SetFrameLevel(over:GetFrameLevel())
    elseif large and tray.level then
        frame:SetFrameLevel(tray.level)
        tray.level = nil
    end
end
-- Out of sight, with all that isn't hung on the picture.
local function Aside(frame, tray)
    local _, _, _, x = frame:GetPoint(1)
    if x == AWAY then return end
    tray.points = {}
    for i = 1, frame:GetNumPoints() do tray.points[i] = { frame:GetPoint(i) } end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", canvas, "TOPLEFT", AWAY, 0)
end
local function Walk(frame, x, y, scale)
    if not frame:IsShown() then return Release(frame) end
    local tray = Known(frame)
    tray.hung = true
    if frame:GetNumPoints() > 0 and frame:GetFrameLevel() == fog then return Aside(frame, tray) end
    if tray.x ~= x or tray.y ~= y or tray.scale ~= scale or tray.epoch ~= epoch then
        tray.x, tray.y, tray.scale, tray.epoch, tray.stamp = x, y, scale, epoch, tray.stamp + 1
    end
    if frame:GetNumRegions() ~= #tray.regions then tray.regions = { frame:GetRegions() } end
    tray.children = { frame:GetChildren() }     -- (always: an owner may give one to another layer and take one from there)
    local things, ground, small, large = tray.things, false, false, false
    for _, region in ipairs(tray.regions) do
        if region:IsShown() then
            local thing = things[region]
            if not thing then
                thing = { line = region:IsObjectType("Line") }
                things[region] = thing
                busy = GetTime() + 0.3
            end
            if thing.line then
                small = true
                HangLine(tray, region, thing)
            elseif region:GetNumPoints() > 0 then
                if not thing.on then thing.wide = region:GetWidth() * scale end
                small, large = small or thing.wide <= SMALL, large or thing.wide > ART
                -- (pieces of a flat map under ours aren't worth the work)
                if thing.on or thing.wide <= ART or frame:GetFrameLevel() >= over:GetFrameLevel() then
                    Hang(tray, region, thing)
                    ground = ground or thing.on == content
                end
            end
        end
    end
    tray.ground = ground
    Fit(tray)
    Lift(tray, small, large)
    if tray.pin then return end                 -- (icons on such a one are found by Markers.lua)
    for _, child in ipairs(tray.children) do
        -- (one that is let go by one layer may be taken by the next)
        if child:IsShown() and child:GetNumPoints() > 0 then
            if Trays:Is(child, frame) then
                local own = Own(child)
                local _, to = child:GetPoint(1)
                local dx, dy = Corner(child)
                local from = to == frame and tray or to and trays[to] or MAP
                Walk(child, from.x + dx * own * scale, from.y + dy * own * scale, own * scale)
            elseif child:GetNumRegions() > 0 or child:GetNumChildren() > 0 then
                -- (one with nothing in it yet may turn out to be a layer)
                local thing = things[child]
                if not thing then
                    thing = {}
                    things[child] = thing
                end
                Hang(tray, child, thing)
                if thing.on and child:GetFrameLevel() < over:GetFrameLevel() and child:GetWidth() * Own(child) * scale <= SMALL then
                    thing.level = child:GetFrameLevel()
                    child:SetFrameLevel(over:GetFrameLevel())
                end
            end
        elseif trays[child] then
            Release(child)
        end
    end
end

-- Lets go of a layer that is hidden, and of all in it: what still hangs where it was put gets its owner's point again. The game
-- lays out with every pan whatever hangs on the picture, shown or not.
function Release(frame)
    local tray = trays[frame]
    if not (tray and tray.hung) then return end
    tray.hung = nil
    for region, thing in pairs(tray.things) do
        if thing.line then
            for key, name in pairs(ENDS) do
                local _, to = region["Get" .. name](region)
                if thing[key] and to == thing[key] then Raw(region, "Set" .. name)(region, unpack(thing[name])) end
            end
        elseif thing.on then
            local _, to = region:GetPoint(1)
            if to == thing.on and thing.points then
                Raw(region, "ClearAllPoints")(region)
                for _, own in ipairs(thing.points) do Raw(region, "SetPoint")(region, unpack(own)) end
            elseif to == thing.on then
                Raw(region, "SetPoint")(region, thing.point, thing.to, thing.rel, thing.x, thing.y)
            end
            if thing.level and region:GetFrameLevel() == over:GetFrameLevel() then region:SetFrameLevel(thing.level) end
            if thing.given and region:GetScale() == thing.given then region:SetScale(thing.own) end
            thing.on, thing.often, thing.level, thing.given = nil, nil, nil, nil
            grown[thing] = nil
        end
        restless[thing] = nil
        Forget(thing)
        if tray.bare and region:GetParent() == frame then region:SetParent(canvas) end
    end
    -- (what is known of each stays: its line would else be hooked again each time, and be held by the old place)
    if tray.bare then tray.regions = {} end
    if tray.level and frame:GetFrameLevel() == over:GetFrameLevel() then frame:SetFrameLevel(tray.level) end
    tray.level = nil
    if tray.given and frame:GetScale() == tray.given then frame:SetScale(tray.own) end
    tray.given, tray.own, tray.ground = nil, nil, nil
    if tray.points then
        local _, _, _, x = frame:GetPoint(1)
        if x == AWAY then
            frame:ClearAllPoints()
            for _, point in ipairs(tray.points) do frame:SetPoint(unpack(point)) end
        end
        tray.points = nil
    end
    for _, child in ipairs(tray.children) do
        if child:GetParent() == frame then Release(child) end
    end
end

-- One whose frames can't be handled (the game may keep some to itself) is left alone from then on.
local function Try(what, frame, ...)
    if trays[frame].lost then return end
    local ok, why = pcall(what, frame, ...)
    if ok then return end
    trays[frame].lost = true
    pcall(Release, frame)
    --@debug@
    ns.Print("A layer over the map is left alone: " .. tostring(why))
    --@end-debug@
end

-- pin: one as large as the map, of which only what is drawn on it is taken.
function Trays:Add(frame, pin)
    if trays[frame] and trays[frame].top then return end
    Known(frame).top, trays[frame].pin = true, pin
    tops[#tops + 1] = frame
end

-- anew: another map, or another floor; everything is laid again.
function Trays:Step(mapID, wide, anew)
    if anew or mapID ~= shown or wide ~= across then
        epoch, busy = epoch + 1, GetTime() + 0.5
    end
    shown, across = mapID, wide
    wipe(scaled)
    local from = debugprofilestop()
    -- What is drawn on the map itself goes on a frame of ours.
    if canvas:GetNumRegions() > 0 then
        for _, region in ipairs({ canvas:GetRegions() }) do
            if region:IsShown() and (region:IsObjectType("Line") or region:GetNumPoints() > 0 and region:GetWidth() <= SMALL) then region:SetParent(bare) end
        end
    end
    for _, frame in ipairs(tops) do
        Try(Walk, frame, 0, 0, Own(frame))
    end
    local took = debugprofilestop() - from
    self.took, self.most = took, math.max(self.most or 0, took)
end

function Trays:Report()
    local layers, things, up, lost = 0, 0, 0, 0
    for _, tray in pairs(trays) do
        layers, up, lost = layers + 1, up + (tray.hung and 1 or 0), lost + (tray.lost and 1 or 0)
        for _, thing in pairs(tray.things) do
            if thing.a or thing.on then things = things + 1 end
        end
    end
    return ("%d things of other addons in %d of %d layers (%d left alone), on %d anchors; %.2f ms to look through, %.2f at most"):format(things, up, layers, lost, made - #free, self.took, self.most or 0)
end

-- Every frame: the shapes keep up with a zoom, and what is placed again and again is hung again at once. True when all are to be
-- looked through with this frame.
local size
function Trays:Frame()
    local now = GetTime()
    for thing, till in pairs(restless) do
        if till < now then
            restless[thing], thing.often = nil, nil
        elseif thing.region:IsShown() and thing.region:GetNumPoints() > 0 then
            if not pcall(Hang, thing.tray, thing.region, thing) then restless[thing] = nil end
        end
    end
    local is = content:GetEffectiveScale()
    if is ~= size then
        size = is
        local all = scaled
        scaled = {}
        for _, tray in ipairs(all) do if not pcall(Fit, tray) then tray.lost = true pcall(Release, tray.frame) end end
        for thing in pairs(grown) do if not pcall(Grow, thing) then grown[thing] = nil end end
    end
    if now < busy then return true end
    -- (one that has got something new)
    for frame, tray in pairs(trays) do
        if tray.hung and not tray.lost and (frame:GetNumRegions() ~= #tray.regions or frame:GetNumChildren() ~= #tray.children) then return true end
    end
    return false
end

-- Back to the flat map.
function Trays:Restore()
    for _, frame in ipairs(tops) do Try(Release, frame) end
    wipe(scaled)
    size = nil
end

function Trays:Create(flat, picture, above, map)
    canvas, content, over = flat, picture, above
    bare = CreateFrame("Frame", nil, canvas)
    bare:SetAllPoints(canvas)
    bare:SetFrameLevel(over:GetFrameLevel())
    self:Add(bare)
    trays[bare].bare = true
    self.bare = bare
    fog = map:GetPinFrameLevelsManager():GetValidFrameLevel("PIN_FRAME_LEVEL_MAP_EXPLORATION")
end
