local _, ns = ...

-- A world PvP battle's report (Battles.lua), shown while its marker on the
-- zoomed-out map is hovered, after the battle screen of Heroes of Might and
-- Magic III (Jordan's pick of the mock-ups): the journey's character against
-- the player who killed them most there (where they never died, the one
-- they killed most), each with a plate saying who won, the score between, a
-- verdict, the casualties (the enemy's by class, the journey's by who killed
-- them), each kill and death in order, the honor and when it was fought.
-- Nothing is saved: it is read from the battle's entries.
--
-- The pure part, tested offline (tests/battles_test.lua):
--   BattleReport.Facts(battle, known) -> { verdict, outcome, line, foe,
--     fallen, killers, flow }: known, name -> { class, level, race } from
--     the whole journey (Battles.Known), for a player this battle saw only
--     by name; outcome "won", "lost" or "even" for the journey's side; foe
--     { name, class, level, race, count, killer } the right-hand side;
--     fallen the enemy's dead by class { class, count } (class nil when the
--     player was never seen, in the battle or the journey), most first; killers { name, class, count }, most first; flow
--     true for each kill, false for each death, in order.
--   BattleReport.When(first, last) -> "6 Nov, 14 minutes of fighting"
--   BattleReport.Title(kills, deaths, place, number) -> "The Battle of
--     Goldshire", "The Battle of Goldshire III": worded by how big the
--     fight was and, at the ends, how one-sided; numbered in Roman
--     numerals where its place has seen several. Roman(n) -> "III".
--
-- The place is the area (subzone) at the battle's middle, as the world map
-- names it under the cursor (Blizzard's MapUtil.FindBestAreaNameAtMouse:
-- C_MapExplorationInfo.GetExploredAreaIDsAtPosition, then
-- C_Map.GetAreaInfo), so only areas the logged-in character has explored
-- have a name; else the zone. Nothing of it is saved.

local BattleReport = {}
ns.BattleReport = BattleReport

local function Times(n)
    return n == 1 and "once" or n == 2 and "twice" or n == 3 and "three times" or ("%d times"):format(n)
end

local function FactionName(faction)
    return _G["FACTION_" .. tostring(faction):upper()] or faction
end

-- Values of counts, most first, ties to the one met first.
local function Ranked(counts)
    local list = {}
    for _, c in pairs(counts) do list[#list + 1] = c end
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.first < b.first
    end)
    return list
end

function BattleReport.Facts(b, known, enemy)
    known = known or {}
    local byClass, killers, victims, flow = {}, {}, {}, {}
    -- A player killed unseen (not targeted or hovered first) whose class
    -- this battle or the journey saw at another kill or death counts as it:
    -- "?" is left for players never seen at all.
    local classOf = {}
    for _, e in ipairs(b.entries) do
        if type(e.name) == "string" and type(e.class) == "string" then classOf[e.name] = e.class end
    end
    for _, e in ipairs(b.entries) do
        flow[#flow + 1] = e.kill == true
        if type(e.name) == "string" then
            local list = e.kill and victims or killers
            local who = list[e.name]
            if not who then
                local seen = known[e.name] or {}
                who = { name = e.name, count = 0, first = e.t, class = seen.class, level = seen.level, race = seen.race }
                list[e.name] = who
            end
            who.count = who.count + 1
            who.class, who.level, who.race = e.class or who.class, e.level or who.level, e.race or who.race
        end
        if e.kill then
            local seen = type(e.name) == "string" and known[e.name]
            local class = type(e.class) == "string" and e.class or classOf[e.name]
                or (seen and type(seen.class) == "string" and seen.class) or nil
            local key = class or "?"
            local c = byClass[key] or { class = class, count = 0, first = e.t }
            c.count = c.count + 1
            byClass[key] = c
        end
    end
    local k, d = b.kills, b.deaths
    local ranked = Ranked(killers)
    local slain = Ranked(victims)
    local killer, victim = ranked[1], slain[1]
    local facts = {
        outcome = k > d and "won" or d > k and "lost" or "even",
        fallen = Ranked(byClass), killers = ranked, flow = flow,
    }
    if killer then
        facts.foe = { name = killer.name, class = killer.class, level = killer.level, race = killer.race,
            count = killer.count, killer = true }
    elseif victim then
        facts.foe = { name = victim.name, class = victim.class, level = victim.level, race = victim.race,
            count = victim.count }
    end
    local side = FactionName(enemy or "Horde")
    -- The heading from the score; the line names whoever stands out.
    if d == 0 and k == 1 then
        facts.verdict, facts.line = "A lone victory", victim and ("%s fell to you."):format(victim.name)
    elseif k == 0 and d == 1 then
        facts.verdict, facts.line = "Ambushed", killer and ("Killed by %s."):format(killer.name)
    elseif k == d then
        facts.verdict, facts.line = "Neither side gave ground", ("%d fell on each side."):format(k)
    elseif k > d then
        facts.verdict = d == 0 and "A glorious victory!" or "A hard-won victory"
        facts.line = victim and victim.count > 1 and ("%s fell to you %s."):format(victim.name, Times(victim.count))
            or ("%d of the %s fell."):format(k, side)
    else
        facts.verdict = k == 0 and "Routed" or "A bloody defeat"
        facts.line = killer and killer.count > 1 and ("%s struck you down %s."):format(killer.name, Times(killer.count))
            -- (a friend's deaths may name no killer: then counted as deaths)
            or ("%d of the %s took you down."):format(#ranked > 0 and #ranked or d, side)
    end
    return facts
end

-- The title's wording, from the fewest fights up: the first whose size the
-- battle reaches. A place named "The ..." reads "the ..." inside a title.
-- Each kind of fight: its short name (the war record's rows) and its title.
local KINDS = {
    skirmish = { "Skirmish", "Skirmish at %s" },
    clash = { "Clash", "Clash at %s" },
    battle = { "Battle", "The Battle of %s" },
    war = { "War", "The War for %s" },
    ambush = { "Ambush", "Ambush at %s" },
    rout = { "Rout", "The Rout at %s" },
    massacre = { "Massacre", "The Massacre at %s" },
}
local SIZES = { { 1, "skirmish" }, { 3, "clash" }, { 6, "battle" }, { 15, "war" } }
local ONE_SIDED = 5         -- this many kills without a death, or deaths without a kill, is a rout or a massacre

local function KindOf(kills, deaths)
    if kills == 0 and deaths == 1 then return KINDS.ambush end
    if deaths == 0 and kills >= ONE_SIDED then return KINDS.rout end
    if kills == 0 and deaths >= ONE_SIDED then return KINDS.massacre end
    local kind = KINDS.skirmish
    for _, size in ipairs(SIZES) do
        if kills + deaths >= size[1] then kind = KINDS[size[2]] end
    end
    return kind
end

-- n in Roman numerals (1 to 3999; plain digits past that).
local NUMERALS = { { 1000, "M" }, { 900, "CM" }, { 500, "D" }, { 400, "CD" }, { 100, "C" }, { 90, "XC" },
    { 50, "L" }, { 40, "XL" }, { 10, "X" }, { 9, "IX" }, { 5, "V" }, { 4, "IV" }, { 1, "I" } }
function BattleReport.Roman(n)
    if type(n) ~= "number" or n < 1 or n > 3999 then return tostring(n) end
    local parts = {}
    for _, step in ipairs(NUMERALS) do
        while n >= step[1] do
            parts[#parts + 1] = step[2]
            n = n - step[1]
        end
    end
    return table.concat(parts)
end

-- number: the battle's place in order among those fought at its place
-- (Battles.Places), when there was more than one: "The Battle of Tarren
-- Mill III" (Jordan's call).
function BattleReport.Title(kills, deaths, place, number)
    if type(place) ~= "string" or place == "" then return "A Battle" end
    place = place:gsub("^The ", "the ")
    local title = KindOf(kills, deaths)[2]:format(place)
    return number and (title .. " " .. BattleReport.Roman(number)) or title
end

-- A battle's number at its place, when its place has seen more than one.
function BattleReport.Number(b)
    return b.place and #b.place.battles > 1 and b.number or nil
end

local function Day(t)
    return (tostring(date("%d %b", t)):gsub("^0", ""))
end

function BattleReport.When(first, last)
    local a, b = Day(first), Day(last)
    -- Across years both dates take theirs: "6 Nov 2026 to 9 Nov 2027".
    if date("%Y", first) ~= date("%Y", last) then
        return ("%s %s to %s %s"):format(a, date("%Y", first), b, date("%Y", last))
    end
    if a ~= b then
        -- "6 to 9 Nov"; across months "30 Oct to 2 Nov".
        if date("%b", first) == date("%b", last) then a = (a:gsub("%s.*$", "")) end
        return ("%s to %s"):format(a, b)
    end
    local minutes = math.floor((last - first) / 60 + 0.5)
    if last - first < 60 then return a end
    if minutes > 180 then return a end
    return ("%s, %d minute%s of fighting"):format(a, minutes, minutes == 1 and "" or "s")
end

-- The window -------------------------------------------------------------------

local W, PAD = 330, 14
local SIDE = 136            -- each side of the face-off: wide enough for a "First Last" name
local PORTRAIT, FALLEN, DOT = 46, 24, 9
local GOLD = { 1, 0.82, 0.2 }
local TAN = { 0.85, 0.76, 0.58 }
local PLATES = {
    won = { "VICTORIOUS", 1, 0.82, 0.3 },
    lost = { "DEFEATED", 1, 0.42, 0.33 },
    even = { "STALEMATE", 0.85, 0.85, 0.85 },
}
local OTHER = { won = "lost", lost = "won", even = "even" }
local RACE_NAMES = { Scourge = "Undead", NightElf = "Night Elf", BloodElf = "Blood Elf" }
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local frame, ui
local owner
local hoverKey  -- the hovered marker's battles when shown (Battles.Key)

local function Hex(r, g, b)
    return ("ff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

local function Plate(parent)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 10,
        insets = { left = 2, right = 2, top = 2, bottom = 2 } })
    p:SetBackdropColor(0.07, 0.045, 0.02, 0.95)
    p:SetBackdropBorderColor(0.6, 0.44, 0.2)
    p:SetSize(100, 20)
    p.text = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    p.text:SetPoint("CENTER", 0, 0)
    return p
end

-- One side of the face-off: the portrait in the item button, the faction's
-- crest on its corner, the name, what is known of them, the plate.
local function Side(parent)
    local s = CreateFrame("Frame", nil, parent)
    s:SetSize(SIDE, 112)
    -- Made at the bags' size and scaled, as the button's border art keeps
    -- its size: an item button made at PORTRAIT had the portrait spill out
    -- of the frame. Its crest's size and place are in the button's scale.
    s.button = ns.Screens.IconButton(s, PORTRAIT)
    s.button:SetPoint("TOP")
    s.icon = s.button.icon or s.button.Icon
    local scale = s.button:GetScale()
    -- The crest on a frame of its own above the button, so the left side's
    -- model (a frame, drawn over its parent's textures) can't cover it.
    s.top = CreateFrame("Frame", nil, s.button)
    s.top:SetAllPoints()
    s.top:SetFrameLevel(s.button:GetFrameLevel() + 5)
    s.crest = s.top:CreateTexture(nil, "OVERLAY", nil, 7)
    s.crest:SetSize(22 / scale, 22 / scale)
    s.crest:SetPoint("CENTER", s.button, "BOTTOMRIGHT", -2 / scale, 2 / scale)
    s.name = s:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    s.name:SetPoint("TOP", s.button, "BOTTOM", 0, -5)
    s.name:SetWidth(SIDE)
    s.name:SetWordWrap(false)
    s.what = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.what:SetPoint("TOP", s.name, "BOTTOM", 0, -1)
    s.what:SetWidth(SIDE)
    s.what:SetWordWrap(false)
    s.plate = Plate(s)
    s.plate:SetPoint("TOP", s.what, "BOTTOM", 0, -4)
    return s
end

local function Heading(text)
    local h = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h:SetText(text)
    h:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    return h
end

local function SubHeading()
    local h = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h:SetTextColor(TAN[1], TAN[2], TAN[3])
    return h
end

local function Build()
    frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    frame:SetFrameStrata("TOOLTIP")
    frame:SetClampedToScreen(true)
    frame:SetWidth(W)
    -- The tooltip's art, which the plates and the verdict use and Forever
    -- draws; the dialog box's, tried first, drew nothing there, and the map's
    -- History showed through. A solid layer under it, so nothing can.
    frame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    frame:SetBackdropColor(0.14, 0.09, 0.05, 1)
    frame:SetBackdropBorderColor(0.85, 0.66, 0.3)
    local solid = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    solid:SetColorTexture(0.1, 0.065, 0.035, 1)
    solid:SetPoint("TOPLEFT", 4, -4)
    solid:SetPoint("BOTTOMRIGHT", -4, 4)
    frame:Hide()
    -- Gone with the marker under it: the map zoomed in, closed, or redrawn.
    frame:SetScript("OnUpdate", function()
        if not (owner and owner:IsVisible()) then
            BattleReport:Hide()
        elseif hoverKey and ns.Battles.Key(owner.battle) ~= hoverKey then
            BattleReport:Hide()
        end
    end)
    ui = {}
    ui.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    ui.title:SetWidth(W - 2 * PAD)
    ui.when = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.when:SetTextColor(0.75, 0.68, 0.55)
    ui.left, ui.right = Side(frame), Side(frame)
    -- The journey's own character as it looked in the fight: a head shot of
    -- the logged-in character in the gear worn then (DressAt). The client
    -- can draw no other character (CLAUDE.md), so other journeys keep their
    -- class icon. Inside the button's frame art.
    -- Jordan's pick of six drawn side by side ("loaded, filled"): the model
    -- fills the button, its head-shot zoom set again once it has loaded, as
    -- dressing or loading reset the camera and left the head off to one
    -- side. The button's border art is drawn again above it, on the layer
    -- the crest sits on, so the whole frame shows round the model.
    local left = ui.left
    local model = CreateFrame("DressUpModel", nil, left.button)
    model:SetPoint("TOPLEFT", left.icon, 1, -1)
    model:SetPoint("BOTTOMRIGHT", left.icon, -1, 1)
    pcall(model.SetScript, model, "OnModelLoaded", function(m) pcall(m.SetPortraitZoom, m, 1) end)
    -- A hidden model forgets its unit; set it again on the next dress.
    model:SetScript("OnShow", function(m) m.ready, m.dressed = nil, nil end)
    ui.model = model
    local normal = left.button.GetNormalTexture and left.button:GetNormalTexture()
    if normal then
        local border = left.top:CreateTexture(nil, "ARTWORK")
        local atlas = normal.GetAtlas and normal:GetAtlas()
        if atlas then border:SetAtlas(atlas) else border:SetTexture(normal:GetTexture()) end
        border:SetTexCoord(normal:GetTexCoord())
        border:SetAllPoints(normal)
        border:SetVertexColor(normal:GetVertexColor())
        ui.modelBorder = border
    end
    ui.swords = frame:CreateTexture(nil, "ARTWORK")
    ui.swords:SetSize(30, 30)
    ui.score = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    ui.verdict = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    ui.verdict:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    ui.verdict:SetBackdropColor(0.06, 0.04, 0.02, 0.9)
    ui.verdict:SetBackdropBorderColor(0.6, 0.44, 0.2)
    ui.verdict:SetWidth(W - 2 * PAD)
    ui.heading = ui.verdict:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ui.heading:SetPoint("TOP", 0, -9)
    ui.heading:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    ui.line = ui.verdict:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.line:SetPoint("TOP", ui.heading, "BOTTOM", 0, -3)
    ui.line:SetWidth(W - 2 * PAD - 16)
    ui.casualties = Heading("Battlefield casualties")
    ui.lostHead, ui.fellHead, ui.flowHead = SubHeading(), SubHeading(), SubHeading()
    ui.fallen = {}
    ui.killers = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.killers:SetWidth(W - 2 * PAD - 10)
    ui.dots = {}
    ui.honor = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.hint:SetText("Click to zoom in")
    ui.hint:SetTextColor(0.25, 1, 0.25)
end

-- A fallen class: the class icon in the small item button, the count under it.
local function Fallen(i)
    local f = ui.fallen[i]
    if f then return f end
    f = CreateFrame("Frame", nil, frame)
    f:SetSize(FALLEN, FALLEN)
    f.button = ns.Screens.IconButton(f, FALLEN)
    f.button:SetPoint("CENTER")
    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.count:SetPoint("TOP", f, "BOTTOM", 0, -2)
    ui.fallen[i] = f
    return f
end

local function Dot(i)
    local d = ui.dots[i]
    if d then return d end
    d = frame:CreateTexture(nil, "ARTWORK")
    d:SetTexture("Interface\\AddOns\\RoadToSixty\\killmark")
    d:SetSize(DOT + 3, DOT + 3)
    ui.dots[i] = d
    return d
end

local function SetClassPortrait(texture, class, faction)
    local coords = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if coords then
        ns.SetClassIcon(texture, class)
    else
        ns.Battles.SetArt(texture, ns.Battles.CRESTS, faction)
    end
end

-- The explored area at the battle's middle on zone's map, by name, or nil:
-- none explored there, the zone itself, or a client without the functions.
local function AreaName(b, zone)
    local c, x, y = ns.Battles.Middle(b)
    local ok, name = pcall(function()
        local _, pos = C_Map.GetMapPosFromWorldPos(c, CreateVector2D(x, y), zone.mapID)
        if not pos then return end
        for _, id in ipairs(C_MapExplorationInfo.GetExploredAreaIDsAtPosition(zone.mapID, pos) or {}) do
            local area = C_Map.GetAreaInfo(id)
            if type(area) == "string" and area ~= "" then return area end
        end
    end)
    if ok and name ~= zone.name then return name end
end

-- The shown journey's gear timeline (GearTimeline.lua), for the gear worn
-- and the level at a fight, made again when the journey or its events
-- change. nil if it can't be made.
local cached = {}
local function Timeline()
    local view = ns.view
    local n = view and view.events and #view.events or 0
    if cached.view ~= view or cached.n ~= n then
        local ok, cap = pcall(GetMaxPlayerLevel)
        ns.GearTimeline.CAP = ok and type(cap) == "number" and cap >= 60 and cap or 60
        local now = ns.Roster:IsMe(ns.Roster:ViewEntry()) and ns.Now() or nil
        local built, timeline = pcall(ns.GearTimeline.Build, view, now)
        cached = { view = view, n = n, timeline = built and timeline or nil }
    end
    return cached.timeline
end

-- Dresses the left side's model in the gear worn at time t (once per
-- battle b; the play-through lays the report out again at each step). The
-- first dress after showing sets the unit and is done again a moment
-- later, as the model may still be loading (as the gear card does).
local function DressAt(b, t)
    local model = ui.model
    if model.dressed == b then return end
    local first = not model.ready
    if first then
        model:SetUnit("player")
        model.ready = true
    end
    local gear = {}
    local timeline = Timeline()
    if timeline then
        for slot, span in pairs(ns.GearTimeline.WornAt(timeline, t, false)) do
            gear[slot] = span.item or ("item:" .. span.id)
        end
    end
    -- Nothing known worn then: as the character looks now.
    if next(gear) then ns.DressModel(model, gear) end
    pcall(model.SetPortraitZoom, model, 1)
    model.dressed = b
    if first then
        C_Timer.After(0.1, function()
            if model:IsVisible() and model.dressed == b then
                model.dressed = nil
                DressAt(b, t)
            end
        end)
    end
end

-- Where battle b was fought: the area's name (or the zone's), and the
-- zone's map info (or nil). The war record names its place by it too.
function BattleReport.PlaceName(b)
    local summary = ns.Battles.Summary(b)
    local zone = summary.zone and C_Map and C_Map.GetMapInfo(summary.zone)
    local area = zone and AreaName(b, zone)
    return area or zone and zone.name, zone, area
end

local function Describe(who, faction)
    if not who.class then return FactionName(faction) end
    local race = who.race and (RACE_NAMES[who.race] or who.race)
    local class = ns.ClassName and ns.ClassName(who.class) or who.class
    local text = race and (race .. " " .. class) or class
    return who.level and ("Level %d %s"):format(who.level, text) or text
end

-- A side's name, the first name only (Jordan's call: "Hollywood", not
-- "Hollywood Hootsman"), in the normal font, or the small one when it would
-- not fit; its colour after, as a font object brings its own.
local function SetName(s, text, r, g, b)
    s.name:SetFontObject("GameFontHighlight")
    s.name:SetText(type(text) == "string" and text:match("^(%S+)") or text)
    local name = s.name
    local width = name.GetUnboundedStringWidth and name:GetUnboundedStringWidth() or name:GetStringWidth()
    if width > SIDE then name:SetFontObject("GameFontHighlightSmall") end
    s.name:SetTextColor(r or 1, g or 1, b or 1)
end

local function FillSide(s, faction, outcome)
    local color = ns.Battles.COLORS[faction] or TAN
    ns.Battles.SetArt(s.crest, ns.Battles.CRESTS, faction)
    local plate = PLATES[outcome]
    s.plate.text:SetText(plate[1])
    s.plate.text:SetTextColor(plate[2], plate[3], plate[4])
    s.what:SetTextColor(color[1], color[2], color[3])
end

-- The first upTo kills and deaths of battle b, as a battle of their own.
local function Prefix(b, upTo)
    local part = { kills = 0, deaths = 0, honor = 0, entries = {}, first = b.first }
    for i = 1, math.min(upTo, #b.entries) do
        local entry = b.entries[i]
        part.entries[i] = entry
        part.kills = part.kills + (entry.kill and 1 or 0)
        part.deaths = part.deaths + (entry.death and 1 or 0)
        part.honor = part.honor + (entry.honor or 0)
        part.last = entry.t
    end
    return part
end

-- Lays out the report for battle b (Battles.Combine's or Battles.Scenes')
-- next to marker f. upTo, for the replay's play-through (BattleScene.lua):
-- laid out for the whole battle, so nothing moves as it plays, with only
-- its first upTo kills and deaths counted, the verdict and plates left for
-- BattleReport:Reveal, and no click to zoom.
-- beside: the war record (WarRecord.lua), when f is one of its rows: the
-- report opens to its right, above it, rather than above f.
function BattleReport:Show(f, b, upTo, beside)
    if not frame then Build() end
    owner = f
    -- Shown before its model is dressed: showing a hidden model resets it
    -- (its OnShow), which left a hovered report's portrait undressed.
    frame:Show()
    -- A marker's hover (not a play-through, nor a war record's row) closes
    -- when the map redraws that marker for other battles.
    hoverKey = not upTo and not beside and ns.Battles.Key(f.battle) or nil
    local Battles = ns.Battles
    local faction = Battles.Faction() or "Alliance"
    local enemy = Battles.Enemy(faction)
    local facts = BattleReport.Facts(b, Battles.Known(), enemy)
    local part = upTo and Prefix(b, upTo) or b
    local now = upTo and BattleReport.Facts(part, Battles.Known(), enemy) or facts
    local y = -PAD - 2

    -- Named after the area it was fought in, the zone under it; or the zone.
    local place, zone, area = BattleReport.PlaceName(b)
    ui.title:SetText(BattleReport.Title(b.kills, b.deaths, place, BattleReport.Number(b)))
    ui.title:SetPoint("TOP", 0, y)
    y = y - ui.title:GetStringHeight() - 1
    local when = BattleReport.When(b.first, b.last)
    ui.when:SetText(area and ("%s, %s"):format(zone.name, when) or when)
    ui.when:SetPoint("TOP", 0, y)
    y = y - ui.when:GetStringHeight() - 10

    -- The face-off: the journey's character on the left, its foe on the right.
    local left, right = ui.left, ui.right
    local entry = ns.Roster:ViewEntry()
    SetName(left, entry and entry.name or UnitName("player"))
    local me = ns.view == ns.char
    local class = ns.view and ns.view.class or entry and entry.class
    SetClassPortrait(left.icon, class, faction)
    ui.model:SetShown(me)
    if ui.modelBorder then ui.modelBorder:SetShown(me) end
    if me then
        left.icon:SetColorTexture(0, 0, 0, 1)   -- (under the model, so no class icon at its edges)
        DressAt(b, b.last)
    end
    -- The level then, the race and class, as the foe's line has them.
    local timeline = Timeline()
    local level = timeline and math.floor(ns.GearTimeline.LevelAt(timeline, b.last)) or nil
    local race = me and select(2, UnitRace("player")) or entry and entry.race
    left.what:SetText(Describe({ class = class, level = level, race = race }, faction))
    FillSide(left, faction, facts.outcome)
    local foe = facts.foe or {}
    local r, g, bl = ns.ClassColor(foe.class)
    SetName(right, foe.name or FactionName(enemy), r, g, bl)
    SetClassPortrait(right.icon, foe.class, enemy)
    right.what:SetText(Describe(foe, enemy))
    FillSide(right, enemy, OTHER[facts.outcome])
    left:SetPoint("TOPLEFT", PAD - 4, y)
    right:SetPoint("TOPRIGHT", -PAD + 4, y)
    Battles.SetArt(ui.swords, Battles.SWORDS)
    ui.swords:SetPoint("TOP", 0, y - 4)
    local mine, theirs = Battles.COLORS[faction] or TAN, Battles.COLORS[enemy] or TAN
    ui.score:SetText(("|c%s%d|r |cffb8a47e:|r |c%s%d|r"):format(Hex(mine[1], mine[2], mine[3]), part.kills,
        Hex(theirs[1], theirs[2], theirs[3]), part.deaths))
    ui.score:SetPoint("TOP", ui.swords, "BOTTOM", 0, -4)
    y = y - 112 - 6

    -- The verdict.
    ui.heading:SetText(facts.verdict)
    ui.line:SetText(facts.line or "")
    ui.verdict:SetHeight(9 + ui.heading:GetStringHeight() + 3 + ui.line:GetStringHeight() + 9)
    ui.verdict:SetPoint("TOP", 0, y)
    y = y - ui.verdict:GetHeight() - 12

    -- The casualties: the enemy's by class, the journey's by who killed them.
    ui.casualties:SetPoint("TOP", 0, y)
    y = y - ui.casualties:GetStringHeight() - 6
    for _, f2 in ipairs(ui.fallen) do f2:Hide() end
    ui.lostHead:SetShown(b.kills > 0)
    if b.kills > 0 then
        ui.lostHead:SetText(("The %s lost"):format(FactionName(enemy)))
        ui.lostHead:SetPoint("TOP", 0, y)
        y = y - ui.lostHead:GetStringHeight() - 6
        local n = math.min(#facts.fallen, 9)
        local step = FALLEN + 8
        local x0 = -(n * step - 8) / 2 + FALLEN / 2
        -- Playing: each class as many times as it has fallen so far, faint
        -- until the first.
        local sofar = {}
        for _, c in ipairs(now.fallen) do sofar[c.class or "?"] = c.count end
        for i = 1, n do
            local c = facts.fallen[i]
            local count = sofar[c.class or "?"] or 0
            local f2 = Fallen(i)
            local icon = f2.button.icon or f2.button.Icon
            if c.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[c.class] then
                ns.Screens.SetIcon(f2.button, "Interface\\TargetingFrame\\UI-Classes-Circles")
                icon:SetTexCoord(unpack(CLASS_ICON_TCOORDS[c.class]))
            else
                ns.Screens.SetIcon(f2.button, QUESTION)
                icon:SetTexCoord(0, 1, 0, 1)
            end
            f2.count:SetText(count > 0 and tostring(count) or "")
            f2:SetAlpha(count > 0 and 1 or 0.3)
            f2:ClearAllPoints()
            f2:SetPoint("TOP", frame, "TOP", x0 + (i - 1) * step, y)
            f2:Show()
        end
        y = y - FALLEN - 18
    end
    ui.fellHead:SetShown(b.deaths > 0)
    ui.killers:SetShown(b.deaths > 0)
    if b.deaths > 0 then
        ui.fellHead:SetText("You fell to")
        ui.fellHead:SetPoint("TOP", 0, y)
        y = y - ui.fellHead:GetStringHeight() - 4
        local function Killers(list)
            local parts = {}
            for i, who in ipairs(list) do
                if i > 6 then
                    parts[#parts + 1] = ("and %d more"):format(#list - 6)
                    break
                end
                parts[#parts + 1] = ("|c%s%s|r |cffff8b7c%d|r"):format(Hex(ns.ClassColor(who.class)), who.name, who.count)
            end
            return table.concat(parts, "    ")
        end
        -- Its room from the whole battle's list, then the list so far.
        ui.killers:SetText(Killers(facts.killers))
        ui.killers:SetPoint("TOP", 0, y)
        y = y - ui.killers:GetStringHeight() - 10
        ui.killers:SetText(Killers(now.killers))
    end

    -- How it went: a dot for each kill and death in order, two rows at most.
    for _, d in ipairs(ui.dots) do d:Hide() end
    local perRow = math.floor((W - 2 * PAD) / (DOT + 3))
    local shown = math.min(#facts.flow, perRow * 2)
    ui.flowHead:SetShown(shown > 1)
    if shown > 1 then
        ui.flowHead:SetText(shown < #facts.flow and ("How it went (the first %d)"):format(shown) or "How it went")
        ui.flowHead:SetPoint("TOP", 0, y)
        y = y - ui.flowHead:GetStringHeight() - 5
        local rows = math.ceil(shown / perRow)
        for i = 1, shown do
            local row, col = math.floor((i - 1) / perRow), (i - 1) % perRow
            local inRow = math.min(perRow, shown - row * perRow)
            local d = Dot(i)
            local color = facts.flow[i] and mine or theirs
            d:SetVertexColor(color[1], color[2], color[3])
            d:ClearAllPoints()
            d:SetPoint("TOP", frame, "TOP", (col - (inRow - 1) / 2) * (DOT + 3), y - row * (DOT + 3))
            d:SetSize(DOT + 3, DOT + 3)
            d:SetShown(i <= #part.entries)
        end
        y = y - rows * (DOT + 3) - 8
    end

    -- The honor, and the click.
    ui.honor:SetShown(b.honor > 0)
    ui.honor:SetText(("%s honor"):format(ns.Commas and ns.Commas(part.honor) or part.honor))
    ui.honor:SetPoint("TOPLEFT", PAD + 2, y)
    ui.hint:SetPoint("TOPRIGHT", -PAD - 2, y)
    ui.hint:SetShown(not upTo)
    y = y - ui.hint:GetStringHeight() - PAD

    ui.newest = upTo and ui.dots[#part.entries] or nil
    self:Reveal(upTo and 0 or 1)
    frame:SetAlpha(1)
    frame:SetHeight(-y)
    frame:ClearAllPoints()
    if beside then
        frame:SetPoint("TOPLEFT", beside, "TOPRIGHT", 4, 0)
        frame:SetFrameLevel(beside:GetFrameLevel() + 20)
    else
        frame:SetPoint("BOTTOMLEFT", f, "TOPRIGHT", 6, 0)
    end
    frame:Show()
end

-- The play-through's touches (BattleScene.lua): the verdict and the plates
-- fading in (0 to 1), the newest dot settling from large (p 0 to 1), the
-- whole report fading.
function BattleReport:Reveal(alpha)
    if not frame then return end
    ui.heading:SetAlpha(alpha)
    ui.line:SetAlpha(alpha)
    ui.left.plate:SetAlpha(alpha)
    ui.right.plate:SetAlpha(alpha)
end

function BattleReport:Settle(p)
    local d = ui and ui.newest
    if d then
        local size = (DOT + 3) * (1 + 1.2 * (1 - math.min(1, p)))
        d:SetSize(size, size)
    end
end

function BattleReport:SetAlpha(alpha)
    if frame then frame:SetAlpha(alpha) end
end

function BattleReport:Hide()
    owner = nil
    if frame then frame:Hide() end
end
