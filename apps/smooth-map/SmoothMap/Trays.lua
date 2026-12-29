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
--
-- A thing may be tied to the map itself, or to a layer round its own
-- (EllesmereUI's, RareScanner's): it is the same but for where that begins. A
-- mark whose own level is under the painted map is lifted over it.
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
local AWAY = -100000            -- a point nothing at which is seen

local canvas, content, over     -- (over: a frame at the level that icons are to be at least)
local shown, across             -- the map the game shows, and how many of the picture's units one of the canvas's is there
local trays = {}                -- [frame] = { things, children, regions, stamp, x, y, scale, own, given }
local tops = {}                 -- those on the canvas itself, in order
local scaled = {}               -- the layers whose scale is ours, those that hold others first
local restless = {}             -- [thing] = until when it is looked at every frame: its owner goes on placing it (a patch under somebody who walks)
local busy = 0                  -- until when all are, as new ones come
local free, made = {}, 0        -- anchors not in use, and how many there are in all
Trays.trays, Trays.tops = trays, tops       -- (for the test)

-- Whether a frame is such a layer, on the canvas or in another one.
function Trays:Is(frame, parent)
    if trays[frame] then return true end
    if frame:IsMouseEnabled() or frame:IsObjectType("Button") then return false end
    local w, h = frame:GetSize()
    if not (w and h) then return false end
    local n = frame:GetNumPoints()
    if n == 0 then return parent ~= canvas and w <= 2 and h <= 2 end
    local point, to, toPoint, x, y = frame:GetPoint(1)
    if to ~= parent or point ~= "TOPLEFT" or toPoint ~= "TOPLEFT" then return false end
    if n == 2 then              -- (laid on all of it)
        local point2, to2, toPoint2 = frame:GetPoint(2)
        return point2 == "BOTTOMRIGHT" and to2 == parent and toPoint2 == "BOTTOMRIGHT" and x == 0 and y == 0
    end
    if n > 2 then return false end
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
end

local function HangLine(tray, line, thing)
    local pa, from, ax, ay = line:GetStartPoint()
    local pb, to, bx, by = line:GetEndPoint()
    if from == tray.frame and to == tray.frame and pa == "TOPLEFT" and pb == "TOPLEFT" then
        thing.ax, thing.ay, thing.bx, thing.by = ax, ay, bx, by
    elseif not thing.a or from ~= thing.a or to ~= thing.b or thing.stamp == tray.stamp then
        return
    end
    Forget(thing)
    local s = tray.scale
    thing.a = Anchor(tray, tray.x + thing.ax * s, tray.y + thing.ay * s)
    thing.b = Anchor(tray, tray.x + thing.bx * s, tray.y + thing.by * s)
    thing.stamp = tray.stamp
    Raw(line, "SetStartPoint")(line, "CENTER", thing.a, 0, 0)
    Raw(line, "SetEndPoint")(line, "CENTER", thing.b, 0, 0)
end

local MAP = { x = 0, y = 0 }     -- where the map itself begins, as a layer does
local function Hang(tray, region, thing)
    local point, to, toPoint, x, y = region:GetPoint(1)
    if to and (to == tray.frame or to == canvas or trays[to]) then
        if toPoint ~= "TOPLEFT" or region:GetNumPoints() ~= 1 then return end
        if thing.on then
            thing.often = (thing.often or 0) + 1
            if thing.often > 2 then
                thing.region, thing.tray = region, tray
                restless[thing] = GetTime() + 2
            end
        end
        thing.point, thing.x, thing.y, thing.to = point, x, y, to
    elseif not thing.on or to ~= thing.on or thing.stamp == tray.stamp then
        return
    end
    point, x, y = thing.point, thing.x, thing.y
    local w, h = region:GetSize()
    local mx, my, own = MIDDLE[point][1] * w, MIDDLE[point][2] * h, region:GetScale()
    local s, from = tray.scale * own, thing.to == canvas and MAP or trays[thing.to]
    if not from.x then return end           -- (tied to a layer not looked at yet)
    Forget(thing)
    thing.stamp = tray.stamp
    if point == "CENTER" or region:IsObjectType("Frame") then
        thing.a = Anchor(tray, from.x + (x + mx) * s, from.y + (y + my) * s)
        thing.on = thing.a
        Raw(region, "SetPoint")(region, point, thing.a, "CENTER", -mx, -my)
    else
        -- (by the point its owner gave it, so that the next one takes this one's place)
        local px, py = ns.Markers:Spot(shown, (from.x + (x + mx) * s) / canvas:GetWidth(), -(from.y + (y + my) * s) / canvas:GetHeight())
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
local function Walk(frame, x, y, scale)
    if not frame:IsShown() then return Release(frame) end
    local tray = Known(frame)
    tray.hung = true
    if tray.x ~= x or tray.y ~= y or tray.scale ~= scale or tray.epoch ~= epoch then
        tray.x, tray.y, tray.scale, tray.epoch, tray.stamp = x, y, scale, epoch, tray.stamp + 1
    end
    if frame:GetNumRegions() ~= #tray.regions then tray.regions = { frame:GetRegions() } end
    tray.children = { frame:GetChildren() }     -- (always: an owner may give one to another layer and take one from there)
    local things, ground = tray.things, false
    for _, region in ipairs(tray.regions) do
        if region:IsShown() then
            local thing = things[region]
            if not thing then
                thing = { line = region:IsObjectType("Line") }
                things[region] = thing
                busy = GetTime() + 0.3
            end
            if thing.line then
                HangLine(tray, region, thing)
            elseif region:GetNumPoints() > 0 then
                Hang(tray, region, thing)
                ground = ground or thing.on == content
            end
        end
    end
    tray.ground = ground
    Fit(tray)
    for _, child in ipairs(tray.children) do
        -- (one that is let go by one layer may be taken by the next)
        if child:IsShown() and child:GetNumPoints() > 0 then
            if Trays:Is(child, frame) then
                local own = Own(child)
                local _, _, _, dx, dy = child:GetPoint(1)
                Walk(child, x + dx * own * scale, y + dy * own * scale, own * scale)
            elseif child:GetNumRegions() > 0 or child:GetNumChildren() > 0 then
                -- (one with nothing in it yet may turn out to be a layer)
                local thing = things[child]
                if not thing then
                    thing = {}
                    things[child] = thing
                end
                Hang(tray, child, thing)
                if thing.on and child:GetFrameLevel() < over:GetFrameLevel() and child:IsMouseMotionEnabled() then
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
            local _, from = region:GetStartPoint()
            if thing.a and from == thing.a then
                Raw(region, "SetStartPoint")(region, "TOPLEFT", frame, thing.ax, thing.ay)
                Raw(region, "SetEndPoint")(region, "TOPLEFT", frame, thing.bx, thing.by)
            end
        elseif thing.on then
            local _, to = region:GetPoint(1)
            if to == thing.on then Raw(region, "SetPoint")(region, thing.point, thing.to, "TOPLEFT", thing.x, thing.y) end
            if thing.level and region:GetFrameLevel() == over:GetFrameLevel() then region:SetFrameLevel(thing.level) end
            thing.on, thing.often, thing.level = nil, nil, nil
        end
        restless[thing] = nil
        Forget(thing)
    end
    if tray.given and frame:GetScale() == tray.given then frame:SetScale(tray.own) end
    tray.given, tray.own, tray.ground = nil, nil, nil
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

function Trays:Add(frame)
    if trays[frame] and trays[frame].top then return end
    Known(frame).top = true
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
    return ("%d things of other addons in %d of %d layers (%d left alone), on %d anchors; %.2f ms to look through, %.2f at most"):format(things, up, layers, lost, made - #free, self.took or 0, self.most or 0)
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
        for _, tray in ipairs(all) do Fit(tray) end
    end
    return now < busy
end

-- Back to the flat map.
function Trays:Restore()
    for _, frame in ipairs(tops) do Try(Release, frame) end
    wipe(scaled)
    size = nil
end

function Trays:Create(flat, picture, above)
    canvas, content, over = flat, picture, above
end
