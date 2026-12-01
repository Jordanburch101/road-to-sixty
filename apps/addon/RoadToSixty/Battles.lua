local _, ns = ...

-- Where the player fought other players in the open world, on the journey
-- map zoomed out: players killed ("hk", WorldPvP.lua) and deaths by players
-- (Deaths.ByPlayer) close together in place and time make a battle, once
-- there are MIN_FIGHTS of them (Battles.Scenes). What is in a battle is the
-- same at every zoom: it never splits as the map zooms in (it did when
-- grouped on screen, and Jordan didn't like the battle turning into other
-- things). Zoomed out, whole battles that would sit on top of each other
-- show as one (Battles.Combine). At HIDE_ZOOM (fully zoomed in) the battles
-- go and each kill and death shows as its own marker. Nothing is saved:
-- they are worked out from the events.
--
-- The marker is faction against faction (Jordan's pick of the mock-ups):
-- the journey's crest and the enemy's, crossed swords between, the side
-- that came out ahead a little larger, and the score under them, kills in
-- the journey's colour, deaths in the enemy's. No glow under it: it began
-- with one, amber or red by the result and growing with the fighting, but
-- the crests and score say the same, and Jordan had it dropped. Hovering one
-- opens its battle report (BattleReport.lua).
--
-- Events inside battlegrounds and arenas are left out: their place is where
-- the player queued from (Collect says why dungeons are not). They follow the replay, the
-- date range and the History filters: shown whole, score and all, while
-- "worldPvP" (kills) or "pvpDeaths" (deaths) shows, gone when neither does
-- (a battle is one fight; half of it would read as a rout). Hovering one lists what happened there; a click zooms in on
-- it.
--
-- The pure part, tested offline (tests/battles_test.lua):
--   Battles.Collect(events, toContent, me) -> entries (me: the journey's own
--     names as a set, Deaths.OwnNames, so a death by the player's own blow is left out), each { t, c, wx, wy, x, y,
--     kill, death, honor, name, class, level, race, zone }: wx, wy the world
--     yards, x, y the map's content units (toContent[c]), name the player
--     killed or the killer, class, level and race theirs when seen (deaths
--     have them from 1.21), zone the uiMapID last entered.
--   Battles.Combine(battles, place, radius) -> the battles as shown, each
--     { x, y (screen), kills, deaths, honor, first, last, entries }: whole
--     battles place(battle) puts on screen (nil leaves one out) join the
--     one whose middle is nearest within radius pixels.
--   Battles.Summary(battle) -> { zone, victim, killer } (most often, each
--     { name, class, count }).
--   Battles.Middle(battle) -> c, wx, wy: its continent and middle in yards.
--   Battles.Scenes(entries) -> the battles, by place and time: the map's,
--     the report's and the replay's.

local Battles = {}
ns.Battles = Battles

-- From this zoom on the battles go and their kills and deaths show one by
-- one: the map's full zoom, which Attach takes from Map.lua (Jordan: the
-- battle stays until fully zoomed in, as the single markers piled up worse).
-- Short of it, a shown battle's kills and deaths stay under it
-- (Battles.covered); ones in no battle show from their own zoom (Map.lua's
-- MARKER_ZOOM).
Battles.HIDE_ZOOM = 64
Battles.covered = {}        -- the events of the kills and deaths a shown battle holds, as keys
-- Kills and deaths together a battle needs to show: a smaller fight is no
-- battle (Jordan: "more than 3 actions"), its kills and deaths show only
-- one by one, zoomed in, as any death does.
Battles.MIN_FIGHTS = 4
local RADIUS = 44           -- screen pixels: whole battles this near each other show as one
local CREST, CREST_AHEAD = 16, 20                               -- the crests' size, and the side ahead's
local SWORDS = 14

-- The art, each a list of candidates, the first the client has used: the
-- faction crests (%s "Alliance" or "Horde") and the crossed swords. Forever
-- has the modern atlases (its Inspect PvP tab's badge, its unit frames'
-- PvP circle); Era and Anniversary the classic target frame's badge, which
-- sits in the top left of its file. Battles.SetArt(texture, list, faction)
-- sets one, Swatch.lua shows them all to choose from.
Battles.CRESTS = {
    { atlas = "UI-Character-Info-Honor-Icon-%s" },
    { atlas = "UI-HUD-UnitFrame-SmallCircle-%s" },
    { atlas = "UI-HUD-UnitFrame-Player-PVP-%sIcon" },
    { file = "Interface\\TargetingFrame\\UI-PVP-%s", coords = { 0, 0.62, 0, 0.62 } },
}
-- (No spell or item icon as a fallback: a marker drawn from icon art goes
-- in the item frame, apps/addon/AGENTS.md; the classic badge file instead.)
Battles.SWORDS = {
    { atlas = "questlog-questtypeicon-pvp" },
    { file = "Interface\\TargetingFrame\\UI-PVP-FFA", coords = { 0, 0.62, 0, 0.62 } },
}
-- The war banners a place with BANNER_AT battles or more shows in the
-- crests' place (Jordan's pick of the mock-ups: the marker grows with the
-- fighting there), gilded from GILDED_AT: the modern map's assault banners,
-- else the classic battleground flags (an art's names, when given: the
-- faction's part of the name, where it is not the faction's own).
Battles.BANNERS = {
    { atlas = "%sAssaultsMapBanner" },
    { file = "Interface\\WorldStateFrame\\%sFlag" },
}
Battles.BANNER_AT, Battles.GILDED_AT = 3, 10
local BANNER, BANNER_AHEAD = 22, 28
local GILT = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"     -- the guild pop's glow

local function HasAtlas(name)
    local ok, info = pcall(function() return C_Texture.GetAtlasInfo(name) end)
    return ok and info ~= nil
end

function Battles.SetArt(texture, list, faction)
    for _, art in ipairs(list) do
        local part = art.names and art.names[faction] or faction or ""
        if art.atlas then
            local name = art.atlas:format(part)
            if HasAtlas(name) then
                texture:SetTexCoord(0, 1, 0, 1)
                texture:SetAtlas(name)
                return
            end
        else
            texture:SetTexture(art.file:format(part))
            texture:SetTexCoord(unpack(art.coords or { 0, 1, 0, 1 }))
            return
        end
    end
end

-- The two sides' colours, for the score and the report: the faction's.
Battles.COLORS = { Alliance = { 0.45, 0.68, 1 }, Horde = { 1, 0.45, 0.38 } }
function Battles.Enemy(faction)
    return faction == "Horde" and "Alliance" or "Horde"
end

-- Each race's faction, by its token (UnitRace's second value).
local RACE_FACTION = {
    Human = "Alliance", Dwarf = "Alliance", NightElf = "Alliance", Gnome = "Alliance", Draenei = "Alliance",
    Orc = "Horde", Scourge = "Horde", Tauren = "Horde", Troll = "Horde", BloodElf = "Horde",
}

-- The shown journey's faction: this character's own; another's from its
-- roster entry's faction or race (saved from 1.21 at each login); else the
-- opposite of the race of a player it killed or that killed it (all a
-- friend's journey can go by); else this character's.
-- Worked out once for each journey shown (the map places its markers every
-- frame of a replay or zoom, and the last guess reads every event), again
-- when its events grow: a journey that had no fight yet to go by may have one.
local factionOf = setmetatable({}, { __mode = "k" })    -- journey -> { faction, events counted }
function Battles.Faction()
    local own = UnitFactionGroup and UnitFactionGroup("player")
    local view = ns.view
    if view == ns.char or not view then return own end
    local count = #(view.events or {})
    local cached = factionOf[view]
    if cached and cached[2] == count then return cached[1] end
    local entry, faction = ns.viewEntry, nil
    if entry and (entry.faction == "Alliance" or entry.faction == "Horde") then
        faction = entry.faction
    elseif entry and RACE_FACTION[entry.race] then
        faction = RACE_FACTION[entry.race]
    else
        -- The enemy's race, from a player killed or a player killer (a
        -- death keeps its killer's from 1.21): a friend's record carries no
        -- faction or race of its own.
        for _, e in ipairs(view.events or {}) do
            if (e[2] == "hk" or e[2] == "die" and e[7] == "p") and RACE_FACTION[e[11]] then
                faction = Battles.Enemy(RACE_FACTION[e[11]])
                break
            end
        end
    end
    factionOf[view] = { faction or own, count }
    return faction or own
end

-- Collecting and grouping ------------------------------------------------------

-- As Deaths.ByPlayer: a player's or a pet's killing blow, not the player's
-- own (an explosive backfiring; me, the journey's own names as a set, for
-- deaths saved before "self").
local function ByPlayer(e, me)
    if e[7] == "pet" then return true end
    return e[7] == "p" and not (type(me) == "table" and me[e[6]] == true)
end

-- Only battlegrounds and arenas are left out: no enemy player can reach the
-- player inside a dungeon or raid, and a dungeon's "out" can come long after
-- it was left (Journal.lua waits RUN_GAP for a run back in, and logs none
-- when there is one), which would leave out the fighting at its door.
local PVP = { pvp = true, arena = true }

function Battles.Collect(events, toContent, me)
    local entries, inside, zone = {}, false, nil
    for _, e in ipairs(events or {}) do
        local kind = e[2]
        if kind == "in" then
            inside = PVP[e[8]] == true
        elseif kind == "out" then
            inside = false
        elseif kind == "zone" then
            zone = e[6]
        elseif not inside and (kind == "hk" or kind == "die" and ByPlayer(e, me)) then
            local to = toContent[e[3]]
            if to then
                local x, y = to(e[4], e[5])
                local kill = kind == "hk"
                entries[#entries + 1] = {
                    e = e, t = e[1], c = e[3], wx = e[4], wy = e[5], x = x, y = y, kill = kill, death = not kill,
                    honor = kill and tonumber(e[8]) or 0, name = e[6], class = e[9], level = e[10], race = e[11],
                    zone = zone,
                }
            end
        end
    end
    return entries
end

-- Whole battles whose markers would sit on top of each other on screen
-- join, their middle weighted by their kills and deaths; a battle is never
-- split, so zooming in only ever parts whole battles again. Every combined
-- one is looked at for each battle: there are few, and a middle moves as
-- battles join.
function Battles.Combine(battles, place, radius)
    local shown = {}
    for _, b in ipairs(battles) do
        local x, y = place(b)
        if x then
            local best, bestD = nil, radius * radius
            for _, s in ipairs(shown) do
                local d = (s.x - x) ^ 2 + (s.y - y) ^ 2
                if d <= bestD then best, bestD = s, d end
            end
            if not best then
                best = { x = x, y = y, n = 0, sx = 0, sy = 0, kills = 0, deaths = 0, honor = 0,
                    first = b.first, last = b.last, entries = {} }
                shown[#shown + 1] = best
            end
            local n = #b.entries
            best.joined = (best.joined or 0) + 1
            for _, entry in ipairs(b.entries) do best.entries[#best.entries + 1] = entry end
            -- The battles inside, for a place's war record.
            best.battles = best.battles or {}
            for _, battle in ipairs(b.battles or { b }) do best.battles[#best.battles + 1] = battle end
            best.n, best.sx, best.sy = best.n + n, best.sx + x * n, best.sy + y * n
            best.x, best.y = best.sx / best.n, best.sy / best.n
            best.kills, best.deaths, best.honor = best.kills + b.kills, best.deaths + b.deaths, best.honor + b.honor
            best.first, best.last = math.min(best.first, b.first), math.max(best.last, b.last)
        end
    end
    -- In time order, for the report's "how it went" and the war record's
    -- rows; one joined alone already is (Place runs this every frame).
    for _, s in ipairs(shown) do
        if s.joined > 1 then
            table.sort(s.entries, function(a, c) return a.t < c.t end)
            table.sort(s.battles, function(a, c) return a.first < c.first end)
        end
    end
    return shown
end

-- The battles the replay plays (BattleScene.lua), the same whatever the
-- zoom: in time order, each kill or death joins the nearest battle still
-- going (its last within SCENE_GAP seconds) on its continent within
-- SCENE_YARDS of its middle, so a chase down the road mid-fight doesn't
-- split the fight; MIN_FIGHTS or more make one. Each is { c, wx, wy, kills,
-- deaths, honor, first, last, entries }, in world yards (wx, wy its middle).
local SCENE_YARDS, SCENE_GAP = 400, 30 * 60

function Battles.Scenes(list)
    local scenes, open = {}, {}
    for _, entry in ipairs(list) do
        -- (those past SCENE_GAP are over: the entries come in time order)
        local s, bestD, still = nil, SCENE_YARDS * SCENE_YARDS, {}
        for _, o in ipairs(open) do
            if entry.t - o.last <= SCENE_GAP then
                still[#still + 1] = o
                local d = (entry.wx - o.wx) ^ 2 + (entry.wy - o.wy) ^ 2
                if o.c == entry.c and d <= bestD then s, bestD = o, d end
            end
        end
        open = still
        if not s then
            s = { c = entry.c, wx = entry.wx, wy = entry.wy, sx = 0, sy = 0, kills = 0, deaths = 0, honor = 0,
                first = entry.t, entries = {} }
            open[#open + 1] = s
            scenes[#scenes + 1] = s
        end
        local n = #s.entries + 1
        s.entries[n] = entry
        s.sx, s.sy = s.sx + entry.wx, s.sy + entry.wy
        s.wx, s.wy = s.sx / n, s.sy / n
        s.kills = s.kills + (entry.kill and 1 or 0)
        s.deaths = s.deaths + (entry.death and 1 or 0)
        s.honor = s.honor + (entry.honor or 0)
        s.last = entry.t
    end
    local kept = {}
    for _, s in ipairs(scenes) do
        if #s.entries >= Battles.MIN_FIGHTS then kept[#kept + 1] = s end
    end
    return kept
end

-- Where battles keep happening (Jordan: repeated wars at Tarren Mill would
-- bury it in markers): each battle joins the place whose middle is nearest
-- within PLACE_YARDS on its continent, whenever it was fought, the place's
-- middle weighted by its battles' kills and deaths. Each place { c, wx, wy,
-- battles } shows as one marker whose look grows with its battles
-- (DrawMarker), its hover the war record (WarRecord.lua). Each battle
-- takes its number there (number, place), titled "... III" (BattleReport).
local PLACE_YARDS = 600

function Battles.Places(list)
    local result = {}
    for _, s in ipairs(list) do
        local best, bestD = nil, PLACE_YARDS * PLACE_YARDS
        for _, p in ipairs(result) do
            if p.c == s.c then
                local d = (p.wx - s.wx) ^ 2 + (p.wy - s.wy) ^ 2
                if d <= bestD then best, bestD = p, d end
            end
        end
        if not best then
            best = { c = s.c, wx = s.wx, wy = s.wy, n = 0, sx = 0, sy = 0, battles = {} }
            result[#result + 1] = best
        end
        best.battles[#best.battles + 1] = s
        -- Its number there, in the order fought, for its title (BattleReport.Number).
        s.number, s.place = #best.battles, best
        local n = #s.entries
        best.n, best.sx, best.sy = best.n + n, best.sx + s.wx * n, best.sy + s.wy * n
        best.wx, best.wy = best.sx / best.n, best.sy / best.n
    end
    return result
end

-- The one counted most; ties go to the one reached first.
local function Most(counts)
    local best
    for _, c in pairs(counts) do
        if not best or c.count > best.count or (c.count == best.count and c.first < best.first) then best = c end
    end
    return best
end

-- Where a battle was fought: the continent of its first kill or death and
-- the middle, in world yards, of those on that continent.
function Battles.Middle(battle)
    local c, sx, sy, n = battle.entries[1].c, 0, 0, 0
    for _, entry in ipairs(battle.entries) do
        if entry.c == c then sx, sy, n = sx + entry.wx, sy + entry.wy, n + 1 end
    end
    return c, sx / n, sy / n
end

function Battles.Summary(battle)
    local zones, victims, killers = {}, {}, {}
    for _, entry in ipairs(battle.entries) do
        if entry.zone then
            local z = zones[entry.zone] or { name = entry.zone, count = 0, first = entry.t }
            z.count = z.count + 1
            zones[entry.zone] = z
        end
        if type(entry.name) == "string" then
            local list = entry.kill and victims or killers
            local who = list[entry.name] or { name = entry.name, count = 0, first = entry.t }
            who.count, who.class = who.count + 1, entry.class or who.class
            list[entry.name] = who
        end
    end
    local zone = Most(zones)
    return { zone = zone and zone.name, victim = Most(victims), killer = Most(killers) }
end

-- On the map -------------------------------------------------------------------

local layer
local entries = {}
local known                 -- Battles.Known's, made when first asked after a Rebuild
local scenes                -- Battles.ReplayScenes', likewise
local places                -- Battles.ReplayPlaces', likewise
local frames = {}

-- parent: the map's marker overlay. The battles sit at its markers' level.
function Battles:Attach(parent, maxZoom)
    Battles.HIDE_ZOOM = maxZoom or Battles.HIDE_ZOOM
    layer = CreateFrame("Frame", nil, parent)
    layer:SetAllPoints()
    layer:SetFrameLevel(parent:GetFrameLevel())
end

-- Every kill and death by a player that can show, after the map has built
-- its markers (toContent: the map's, by continent).
function Battles:Rebuild(toContent)
    local events = ns.view and ns.view.events
    --@debug@
    events = Battles.WithTest(events)       -- /rts battletest's made-up fights (below)
    --@end-debug@
    entries = Battles.Collect(events, toContent or {}, ns.Deaths.OwnNames())
    known, scenes, places = nil, nil, nil
end

-- The journey's battles for the replay (Battles.Scenes), made when first asked.
-- With its places (Battles.Places) at once, as they number the battles,
-- which the replay's play-through titles with even fully zoomed in.
function Battles.ReplayScenes()
    if not scenes then
        scenes = Battles.Scenes(entries)
        places = Battles.Places(scenes)
    end
    return scenes
end

-- The journey's places (Battles.Places), made when first asked.
function Battles.ReplayPlaces()
    Battles.ReplayScenes()
    return places
end

-- Whether the kill or death at time t on continent c, at world x, y, is in
-- a battle: its marker shows only fully zoomed in (Map:JumpTo goes there).
function Battles.InBattle(t, c, x, y)
    for _, s in ipairs(Battles.ReplayScenes()) do
        if s.c == c and t >= s.first and t <= s.last then
            for _, entry in ipairs(s.entries) do
                if entry.t == t and entry.wx == x and entry.wy == y then return true end
            end
        end
    end
    return false
end

-- What the journey saw of each player it fought, by name, the latest: a
-- killer whose death saved no class may have been seen at a kill.
function Battles.Known()
    if known then return known end
    known = {}
    for _, entry in ipairs(entries) do
        if type(entry.name) == "string" and entry.class then
            known[entry.name] = { class = entry.class, level = entry.level, race = entry.race }
        end
    end
    return known
end

-- Hovering a battle opens its report (BattleReport.lua); not while the
-- replay plays one through, which has the report then.
-- A place with several battles opens its war record instead (WarRecord.lua),
-- which stays while the mouse is over it, to hover its battles.
local function ShowReport(f)
    if Battles.playing then return end
    local b = f.battle
    if b.battles and #b.battles > 1 then
        ns.WarRecord:Show(f, b)
    else
        ns.BattleReport:Show(f, b.battles and b.battles[1] or b)
    end
end

local function HideReport()
    if not Battles.playing then ns.BattleReport:Hide() end
end

-- Zooms in on the battle, to its last kill or death, so all of it shows: on
-- a left click only, not at the end of a drag that began on it.
local CLICK_MOVE = 4        -- pixels the cursor may move between press and release
local function Pressed(f, button)
    f.pressed = button == "LeftButton" and { GetCursorPosition() } or nil
end

local function ZoomIn(f, button)
    local at = f.pressed
    f.pressed = nil
    if button ~= "LeftButton" or not at then return end
    local x, y = GetCursorPosition()
    local scale = f:GetEffectiveScale()
    if ((x - at[1]) ^ 2 + (y - at[2]) ^ 2) / (scale * scale) > CLICK_MOVE * CLICK_MOVE then return end
    local b = f.battle
    HideReport()
    -- A marker of several places (Combine, zoomed out) goes to its latest
    -- battle's: their middle can be empty ground between them.
    local list = b.battles or {}
    for _, battle in ipairs(list) do
        if battle.place ~= list[1].place then
            b = list[#list]
            break
        end
    end
    local c, wx, wy = Battles.Middle(b)
    ns.Map:JumpTo(b.last, c, wx, wy, Battles.HIDE_ZOOM)
end

-- A battle's marker on parent, without a place or a battle yet: the crests
-- on either side of the swords, the frame's middle, and the score under
-- them. BattleScene.lua makes its own for the replay.
function Battles.MakeMarker(parent)
    local f = CreateFrame("Frame", nil, parent)
    -- A gilded place's warm light behind its banners.
    f.gilt = f:CreateTexture(nil, "BACKGROUND")
    f.gilt:SetTexture(GILT)
    f.gilt:SetBlendMode("ADD")
    f.gilt:SetVertexColor(1, 0.8, 0.3, 0.9)
    f.gilt:SetSize(64, 64)
    f.gilt:SetPoint("CENTER")
    f.swords = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f.swords:SetSize(SWORDS, SWORDS)
    f.swords:SetPoint("CENTER")
    f.mine = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.mine:SetPoint("RIGHT", f.swords, "CENTER", -2, 0)
    f.theirs = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.theirs:SetPoint("LEFT", f.swords, "CENTER", 2, 0)
    f.scoreBack = f:CreateTexture(nil, "ARTWORK")
    f.scoreBack:SetColorTexture(0, 0, 0, 0.7)
    f.score = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.score:SetPoint("TOP", f.swords, "BOTTOM", 0, -4)
    f.scoreBack:SetPoint("TOPLEFT", f.score, -3, 2)
    f.scoreBack:SetPoint("BOTTOMRIGHT", f.score, 3, -2)
    f:SetSize(CREST_AHEAD * 2, CREST_AHEAD)
    return f
end

local function GetFrame(i)
    local f = frames[i]
    if f then return f end
    f = Battles.MakeMarker(layer)
    f:EnableMouse(true)
    f:SetScript("OnEnter", ShowReport)
    f:SetScript("OnLeave", HideReport)
    f:SetScript("OnMouseDown", Pressed)
    f:SetScript("OnMouseUp", ZoomIn)
    frames[i] = f
    return f
end

local function Hex(color)
    return ("ff%02x%02x%02x"):format(color[1] * 255, color[2] * 255, color[3] * 255)
end

-- The most battles of one place among b's (a marker combined from several
-- places would otherwise grow banners none of them earned); b.count when
-- set (the replay's play-through: the battle's number at its place).
function Battles.Count(b)
    if b.count then return b.count end
    if not b.battles then return 1 end
    local per, most = {}, 1
    for _, battle in ipairs(b.battles) do
        local key = battle.place or battle
        per[key] = (per[key] or 0) + 1
        if per[key] > most then most = per[key] end
    end
    return most
end

-- What marker f's battles are, to tell when the map has redrawn it for
-- others: its first kill or death's event and how many it has.
function Battles.Key(b)
    if not (b and b.entries and b.entries[1]) then return nil end
    return tostring(b.entries[1].e) .. ":" .. #b.entries
end

-- Draws one battle (faction: the journey's, "Alliance" or "Horde"): the
-- crests, the side ahead larger (neither when even); the score.
-- A place's battles (b.battles; one when it has none) set its look: the
-- crests, then the war banners from BANNER_AT, gilded from GILDED_AT.
function Battles.DrawMarker(f, b, faction)
    local enemy = Battles.Enemy(faction)
    local count = Battles.Count(b)
    local banners = count >= Battles.BANNER_AT
    local art = banners and Battles.BANNERS or Battles.CRESTS
    Battles.SetArt(f.mine, art, faction)
    Battles.SetArt(f.theirs, art, enemy)
    Battles.SetArt(f.swords, Battles.SWORDS)
    f.gilt:SetShown(count >= Battles.GILDED_AT)
    local small, ahead = CREST, CREST_AHEAD
    if banners then small, ahead = BANNER, BANNER_AHEAD end
    local mine = b.kills > b.deaths and ahead or small
    local theirs = b.deaths > b.kills and ahead or small
    f.mine:SetSize(mine, mine)
    f.theirs:SetSize(theirs, theirs)
    local colors = Battles.COLORS
    f.score:SetText(("|c%s%d|r |cffbbbbbb:|r |c%s%d|r"):format(Hex(colors[faction] or colors.Alliance), b.kills,
        Hex(colors[enemy]), b.deaths))
    f.battle = b
end

-- Whether battle b holds a kill or death of the one the replay is playing
-- (BattleScene.lua), whose marker plays it instead.
-- (by event: the entries are made again when the live map takes in new
-- events mid-play, the events are the same)
local function Playing(b)
    local scene = Battles.playing
    if not scene then return false end
    for _, entry in ipairs(b.entries) do
        if scene[entry.e] then return true end
    end
    return false
end

-- Places the battles for the replay's time now and the zoom; toCanvas puts
-- content units on the map's canvas as offsets from its top left, y negative
-- (Map.lua's ToCanvas; its UpdateMarkers calls this).
function Battles:Place(now, zoom, toCanvas)
    local covered = wipe(Battles.covered)
    if not layer then return end
    local count = 0
    if zoom < Battles.HIDE_ZOOM then
        -- A battle is one fight: the History filters show it whole while
        -- either its kills or its deaths show, and hide it when neither
        -- does (Jordan: with deaths off, kills alone made every battle a
        -- rout and the place "held").
        local shown = ns.FilterShown("worldPvP") or ns.FilterShown("pvpDeaths")
        local faction = Battles.Faction() or "Alliance"
        -- Each place (Battles.Places), with each of its battles (the same
        -- at any zoom) as far as it shows: what the replay has reached, in
        -- the date range, with the filters. Their kills and deaths stay
        -- under it all the same.
        local showing = {}
        for _, place in ipairs(Battles.ReplayPlaces()) do
            local here = { battles = {}, entries = {}, kills = 0, deaths = 0, honor = 0, cx = 0, cy = 0 }
            for _, s in ipairs(place.battles) do
                local part = { entries = {}, kills = 0, deaths = 0, honor = 0, number = s.number, place = s.place }
                for _, entry in ipairs(s.entries) do
                    covered[entry.e] = true
                    if shown and entry.t <= now and ns.Range:Has(entry.t) then
                        part.entries[#part.entries + 1] = entry
                        part.kills = part.kills + (entry.kill and 1 or 0)
                        part.deaths = part.deaths + (entry.death and 1 or 0)
                        part.honor = part.honor + (entry.honor or 0)
                        part.first, part.last = part.first or entry.t, entry.t
                    end
                end
                if #part.entries > 0 and not Playing(s) then
                    for _, entry in ipairs(part.entries) do
                        here.entries[#here.entries + 1] = entry
                        here.cx, here.cy = here.cx + entry.x, here.cy + entry.y
                    end
                    here.battles[#here.battles + 1] = part
                    here.kills, here.deaths = here.kills + part.kills, here.deaths + part.deaths
                    here.honor = here.honor + part.honor
                    here.first, here.last = math.min(here.first or part.first, part.first), part.last
                end
            end
            local n = #here.entries
            if #here.battles > 0 then
                here.cx, here.cy = here.cx / n, here.cy / n
                showing[#showing + 1] = here
            end
        end
        local battles = Battles.Combine(showing, function(b) return toCanvas(b.cx, b.cy) end, RADIUS)
        for _, b in ipairs(battles) do
            count = count + 1
            local f = GetFrame(count)
            Battles.DrawMarker(f, b, faction)
            f:ClearAllPoints()
            -- (toCanvas's y is already the offset down from the top, negative)
            f:SetPoint("CENTER", layer, "TOPLEFT", b.x, b.y)
            f:Show()
        end
    end
    for i = count + 1, #frames do
        frames[i]:Hide()
    end
end

--@debug@
-- /rts battletest: made-up battles at places this journey went, to see the
-- zoomed-out look, and the kills and deaths one by one zoomed in, without
-- fighting anyone. They are "hk" and "die" events kept in memory only:
-- Battles.WithTest gives the map and the battles a copy of the journey's
-- events with them in, the journey's own list is never touched, so nothing
-- of them is saved or synced (History and Stats don't show them), and
-- /rts battletest again or a /reload takes them away. Up to six
-- zones the journey walked through get one each, at a point of its path
-- there: a big fight won with a smaller one a few hundred yards along the
-- path an hour later (two battles, one marker zoomed out, parting as the
-- map zooms in), one lost, and smaller ones down to
-- a single kill or death (below MIN_FIGHTS: no battle, only their markers
-- zoomed in). The places come from the path, not from where a
-- zone was entered: that position can be from before a hearthstone or boat.
-- (repeats: more battles at the place, a day apart: the first place's twelve
-- in all are gilded, the second's four show banners)
local TEST_PLANS = {
    { kills = 18, deaths = 7, near = { kills = 5, deaths = 2 }, repeats = 10 },
    { kills = 4, deaths = 9, repeats = 3 },
    { kills = 6, deaths = 1 },
    { kills = 2, deaths = 3 },
    { kills = 1, deaths = 0 },
    { kills = 0, deaths = 1 },
}
local TEST_FOES = {
    { "Gorehowl", "WARRIOR", "Orc" }, { "Zuljin", "HUNTER", "Troll" }, { "Shadra", "ROGUE", "Scourge" },
    { "Drekthar", "SHAMAN", "Orc" }, { "Nazgrel", "WARLOCK", "Orc" }, { "Bloodhoof", "DRUID", "Tauren" },
    { "Rexxar", "HUNTER", "Orc" }, { "Saurfang", "WARRIOR", "Orc" },
}

-- The zone entered last at time t (zones: the "zone" events in time order).
local function ZoneAt(zones, t)
    local lo, hi = 1, #zones
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        if zones[mid][1] <= t then lo = mid + 1 else hi = mid - 1 end
    end
    return zones[hi]
end

-- Points the journey walked on the map's continents (onMap(c)), by zone, and
-- up to six zones a few apart, each { t, c, x, y, zone, near }: a point in
-- the middle of its walking there, near one 250 to 600 yards from it if any.
local function TestPlaces(journey, onMap)
    local zones = {}
    for _, e in ipairs(journey and journey.events or {}) do
        if e[2] == "zone" then zones[#zones + 1] = e end
    end
    local byZone, order = {}, {}
    for i, seg in ipairs(journey and journey.segments or {}) do
        local path = journey == ns.char and ns.Recorder:GetPath(i) or ns.Recorder:Decode(seg)
        if path.m == "w" and onMap(path.c) then
            for k = 1, #path.t do
                local z = ZoneAt(zones, path.t[k])
                if z and z[3] == path.c then
                    local list = byZone[z[6]]
                    if not list then
                        list = {}
                        byZone[z[6]] = list
                        order[#order + 1] = z[6]
                    end
                    list[#list + 1] = { t = path.t[k], c = path.c, x = path.x[k], y = path.y[k], zone = z[6] }
                end
            end
        end
    end
    -- Zones walked through for a while, or any when there are too few.
    local long = {}
    for _, zone in ipairs(order) do
        if #byZone[zone] >= 20 then long[#long + 1] = zone end
    end
    if #long < #TEST_PLANS then long = order end
    local picked, n = {}, math.min(#TEST_PLANS, #long)
    for i = 1, n do
        local list = byZone[long[math.floor((i - 1) * #long / n) + 1]]
        local place = list[math.ceil(#list / 2)]
        for _, p in ipairs(list) do
            local d = (p.x - place.x) ^ 2 + (p.y - place.y) ^ 2
            if d >= 250 * 250 and d <= 600 * 600 then
                place.near = p
                break
            end
        end
        picked[i] = place
    end
    return picked
end

local TEST_SPELLS = { "Mortal Strike", "Aimed Shot", "Backstab", "Lightning Bolt", "Shadow Bolt" }

-- One fight's kills and deaths, as events, a minute or so apart from t.
local function TestFight(made, place, dx, dy, t, kills, deaths)
    local function Add(kill, n)
        -- The first foe comes up most, so "Killed most" and "Killed you most" show.
        local foe = TEST_FOES[(n % 3 == 0) and 1 or (math.random(#TEST_FOES))]
        local angle, r = math.random() * 2 * math.pi, math.random() * 40
        local x, y = place.x + dx + math.cos(angle) * r, place.y + dy + math.sin(angle) * r
        t = t + math.random(20, 90)
        -- Both as they are saved: the player killed or the killer described
        -- (a death's from 1.21), one in four not seen.
        local seen = math.random(4) > 1
        local class, level, race = seen and foe[2] or nil, seen and math.random(20, 40) or nil, seen and foe[3] or nil
        if kill then
            made[#made + 1] = { t, "hk", place.c, x, y, foe[1], nil, math.random(8, 50), class, level, race }
        else
            made[#made + 1] = { t, "die", place.c, x, y, foe[1], "p", TEST_SPELLS[math.random(#TEST_SPELLS)],
                class, level, race }
        end
    end
    for n = 1, kills do Add(true, n) end
    for n = 1, deaths do Add(false, n) end
end

-- events with the made-up ones in, in time order (a new list), or events
-- itself when the test is off.
function Battles.WithTest(events)
    local made = Battles.testEvents
    if not made or not events then return events end
    local merged, j = {}, 1
    for _, e in ipairs(events) do
        while made[j] and made[j][1] < e[1] do
            merged[#merged + 1] = made[j]
            j = j + 1
        end
        merged[#merged + 1] = e
    end
    for k = j, #made do merged[#merged + 1] = made[k] end
    return merged
end

ns.Command("battletest", "show made-up world PvP battles on the zoomed-out map, nothing saved; again to clear; 'play' plays the biggest through (developer)", function(arg)
    -- The biggest battle, played through now as the replay would (BattleScene.lua).
    if arg == "play" then
        local biggest
        for _, b in ipairs(Battles.ReplayScenes()) do
            if not biggest or #b.entries > #biggest.entries then biggest = b end
        end
        if not biggest then
            ns.Print("Battle test: no battle to play; /rts battletest first, with the map open.")
        else
            ns.Print(("Playing a battle of %d kills and %d deaths."):format(biggest.kills, biggest.deaths))
            ns.Map:JumpTo(biggest.last, Battles.Middle(biggest))
            ns.BattleScene:Play(biggest)
        end
        return
    end
    if Battles.testEvents then
        Battles.testEvents = nil
        ns.Print("Battle test off: only real kills and deaths show.")
    else
        -- The continents the map draws, once it has been opened; Eastern
        -- Kingdoms and Kalimdor before.
        local inner = ns.Map and ns.Map.inner
        local drawn = inner and inner.state and inner.state.toContent
        local function onMap(c)
            if drawn and next(drawn) then return drawn[c] ~= nil end
            return c == 0 or c == 1
        end
        local places, made = TestPlaces(ns.view, onMap), {}
        if #places == 0 then
            ns.Print("Battle test: this journey has walked nowhere outdoors yet.")
            return
        end
        local names = {}
        for i, place in ipairs(places) do
            local plan = TEST_PLANS[i]
            TestFight(made, place, 0, 0, place.t, plan.kills, plan.deaths)
            if plan.near then
                local near = place.near
                local dx, dy = near and near.x - place.x or 300, near and near.y - place.y or 0
                TestFight(made, place, dx, dy, place.t + 3600, plan.near.kills, plan.near.deaths)
            end
            -- The place fought over again on later days (its war record, the
            -- banners and the gilding).
            for day = 1, plan.repeats or 0 do
                TestFight(made, place, math.random(-150, 150), math.random(-150, 150), place.t + day * 86400,
                    math.random(1, 9), math.random(0, 7))
            end
            local info = C_Map and C_Map.GetMapInfo(place.zone)
            names[#names + 1] = ("%s (%d-%d)"):format(info and info.name or tostring(place.zone),
                plan.kills + (plan.near and plan.near.kills or 0), plan.deaths + (plan.near and plan.near.deaths or 0))
        end
        table.sort(made, function(a, b) return a[1] < b[1] end)
        Battles.testEvents = made
        ns.Print(("Battle test on, nothing saved: %d made-up kills and deaths in %s (kills-deaths). The battles show until fully zoomed in, then each kill and death; /rts battletest again clears them.")
            :format(#made, table.concat(names, ", ")))
    end
    -- The open map builds its markers again now; a closed one when it opens
    -- (its build is skipped while the journey hasn't changed, so that is
    -- forgotten).
    local inner = ns.Map and ns.Map.inner
    if inner and inner.state then
        inner.state.journey = nil
        local frame = _G["RoadToSixtyJourneyFrame"]     -- Map.lua's window
        if frame and frame:IsShown() then inner.MarkersChanged() end
    end
end)
--@end-debug@
