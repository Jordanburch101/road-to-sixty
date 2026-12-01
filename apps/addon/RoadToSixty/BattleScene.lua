local _, ns = ...

-- A world PvP battle played through on the journey map as the replay passes
-- its last kill or death (Jordan's ask): the battle's marker springs up
-- where it was fought, its report opens beside it (BattleReport.lua), and
-- the fight plays out kill by kill: the score counts up on the marker and
-- the report, each class falls, the killers' list grows and the dots line
-- up; then the verdict and the plates show, it holds a while to be read,
-- and fades. It runs on real seconds, the same whatever the replay's speed,
-- and the replay holds while it plays (Map.lua asks Holding), then carries
-- on. A long fight plays faster a step, so none takes much over PLAY.
--
-- The battles are Battles.ReplayScenes(): grouped by place and time, the
-- same at any zoom. A battle the replay passes while another plays waits;
-- only MAX_WAITING do. While one plays, the zoomed-out map's own marker of
-- that battle stays hidden (Battles.playing), as the scene's stands in for it.
-- The "battlePops" setting turns it off.

local BattleScene = {}
ns.BattleScene = BattleScene

local APPEAR = 0.45         -- seconds for the marker to spring up
local OPEN = 0.6            -- when the report opens
local FADE_IN = 0.25
local START = 1.1           -- when the first kill or death plays
local PLAY = 6              -- seconds the kills and deaths take at most, at the step's quickest
local STEP_MAX = 0.6        -- a small fight's step; a big one's is shorter, so none counts for long past PLAY
local SETTLE = 0.25         -- a new dot settling to its size
local REVEAL = 0.45         -- the verdict and plates fading in, after the last step
local HOLD = 3.5            -- held to be read
local OUT = 0.5             -- fading out
local MAX_WAITING = 2

local parent                -- the map's overlay
local waiting = {}
local scene                 -- the one playing: { b, marker, age, step, shown, length, reveal }

local function Clamp(p) return math.max(0, math.min(1, p)) end

local function EaseOutBack(p)
    local c = 1.7
    p = p - 1
    return 1 + (c + 1) * p * p * p + c * p * p
end

-- The marker's battle so far: the first k kills and deaths, for the score
-- and the crests (the side ahead larger).
local function SoFar(b, k)
    -- (count: its number at its place, so the marker keeps the place's
    -- banners while it plays)
    local part = { kills = 0, deaths = 0, count = b.number or 1 }
    for i = 1, k do
        local entry = b.entries[i]
        part.kills = part.kills + (entry.kill and 1 or 0)
        part.deaths = part.deaths + (entry.death and 1 or 0)
    end
    return part
end

-- Whether battle b's middle is on the map's view (parent is the canvas's
-- overlay, which the view fills; its offsets are from its top left, y down
-- negative).
-- (not while the Gear or Stats screen covers the map: the replay runs on
-- under them, and a battle held there would freeze it unseen)
local function InView(b)
    if not parent:IsVisible() then return false end
    local c, wx, wy = ns.Battles.Middle(b)
    local x, y = ns.Map:WorldToCanvas(c, wx, wy)
    return x ~= nil and x >= 0 and x <= parent:GetWidth() and y <= 0 and -y <= parent:GetHeight()
end

-- Battle b as the History filters show it, as the map's marker of it is
-- (Battles:Place): only its kills, or its deaths, when the other is
-- filtered out, and only those in the date range (Range.lua); nil when
-- none shows.
local function Filtered(b)
    local kills, deaths = ns.FilterShown("worldPvP"), ns.FilterShown("pvpDeaths")
    local part = { entries = {}, kills = 0, deaths = 0, honor = 0, number = b.number, place = b.place }
    for _, entry in ipairs(b.entries) do
        if (entry.kill and kills or entry.death and deaths) and ns.Range:Has(entry.t) then
            part.entries[#part.entries + 1] = entry
            part.kills = part.kills + (entry.kill and 1 or 0)
            part.deaths = part.deaths + (entry.death and 1 or 0)
            part.honor = part.honor + (entry.honor or 0)
            part.first, part.last = part.first or entry.t, entry.t
        end
    end
    if #part.entries == #b.entries then return b end
    return #part.entries > 0 and part or nil
end

local function Release()
    ns.BattleReport:Hide()
    if scene then scene.marker:Hide() end
    scene = nil
    ns.Battles.playing = nil
    ns.Map:RefreshMarkers()
end

local function Launch(b)
    local marker = BattleScene.marker
    if not marker then
        marker = ns.Battles.MakeMarker(parent)
        marker:SetFrameLevel(parent:GetFrameLevel() + 32)
        BattleScene.marker = marker
    end
    local n = #b.entries
    local step = math.min(STEP_MAX, PLAY / n)
    local reveal = START + n * step
    scene = {
        b = b, marker = marker, age = 0, step = step, shown = -1, faction = ns.Battles.Faction() or "Alliance",
        reveal = reveal, length = reveal + REVEAL + HOLD + OUT,
    }
    -- Its kills and deaths, for the zoomed-out map to leave out while it plays.
    local set = {}
    -- (by event, as the live map's new events make the entries again mid-play)
    for _, entry in ipairs(b.entries) do set[entry.e] = true end
    ns.Battles.playing = set
    -- A war record left open would hand its battles' reports over this one's.
    ns.WarRecord:Hide()
    ns.Map:RefreshMarkers()
end

local function Draw()
    local s, a = scene, scene.age
    local b, marker = s.b, s.marker
    local c, wx, wy = ns.Battles.Middle(b)
    local x, y = ns.Map:WorldToCanvas(c, wx, wy)
    if not x then
        Release()
        return
    end
    local out = 1 - Clamp((a - (s.length - OUT)) / OUT)

    -- The marker springs up, then keeps the score as the fight plays. (A
    -- frame's offsets are in its own scale, so they are divided by it.)
    local scale = math.max(0.05, EaseOutBack(Clamp(a / APPEAR)))
    marker:SetScale(scale)
    marker:ClearAllPoints()
    marker:SetPoint("CENTER", parent, "TOPLEFT", x / scale, y / scale)
    local k = math.max(0, math.min(#b.entries, math.floor((a - START) / s.step) + 1))
    if a < START then k = 0 end
    marker:SetAlpha(Clamp(a / 0.15) * out)
    if k ~= s.shown then
        ns.Battles.DrawMarker(marker, SoFar(b, k), s.faction)
    end
    marker:Show()

    -- The report opens beside it, then counts each kill and death in.
    if a >= OPEN then
        if k ~= s.shown or not s.open then
            ns.BattleReport:Show(marker, b, k)
            s.open = true
        end
        ns.BattleReport:SetAlpha(Clamp((a - OPEN) / FADE_IN) * out)
        ns.BattleReport:Settle(k > 0 and (a - START - (k - 1) * s.step) / SETTLE or 1)
        ns.BattleReport:Reveal(Clamp((a - s.reveal) / REVEAL))
    end
    s.shown = k
end

-- The replay moved forward from time from to time to: queue the battles
-- whose last kill or death it passed.
function BattleScene:Passed(from, to)
    if not parent or to <= from or not ns.db.battlePops then return end
    for _, b in ipairs(ns.Battles.ReplayScenes()) do
        if b.last > from and b.last <= to then
            waiting[#waiting + 1] = Filtered(b)
        end
    end
    while #waiting > MAX_WAITING do
        table.remove(waiting, 1)
    end
end

-- Whether the replay should hold: a battle is playing.
function BattleScene:Holding()
    return scene ~= nil
end

-- Moves the play-through on; call every frame while the map is open.
function BattleScene:Update(elapsed)
    if not parent then return end
    if scene then
        scene.age = scene.age + elapsed
        -- Over, the Gear or Stats screen came over the map, or the map was
        -- panned away from it: the replay goes on, never held for a battle
        -- no one sees.
        if scene.age >= scene.length or not InView(scene.b) then
            Release()
        else
            Draw()
            return
        end
    end
    -- The next waiting battle in view; one off the map's view (panned away,
    -- or not following) is passed over, not played where no one sees it.
    while #waiting > 0 do
        local b = table.remove(waiting, 1)
        if InView(b) then
            Launch(b)
            Draw()
            return
        end
    end
end

-- Takes it off the map at once, such as when the map closes or the journey changes.
function BattleScene:Clear()
    wipe(waiting)
    if scene then Release() end
end

-- Plays battle b now, the replay held as for one it passed (/rts battletest play).
function BattleScene:Play(b)
    self:Clear()
    waiting[1] = b
end

-- Draws on frame (the map's overlay).
function BattleScene:Attach(frame)
    parent = frame
end
