local _, ns = ...

-- The war record of a place where several battles were fought (Battles.lua's
-- places), shown while its marker is hovered: the ledger of Jordan's pick of
-- the mock-ups. The place's name and its battles' tally, who holds it (the
-- side that won more of its battles) with a mark for each battle's result in
-- order, the player's nemesis and mark there, the biggest battle and the
-- honor; then the battles, newest first, each with its score and plate.
-- Hovering a battle opens its own report beside the record
-- (BattleReport.lua); clicking one zooms in on it. The record stays while the
-- mouse is over the marker or the record, so its battles can be reached.
--
-- The pure part, tested offline (tests/battles_test.lua):
--   WarRecord.Facts(place) -> { won, lost, even, results, killer, victim,
--     biggest }: results each battle's "won", "lost" or "even" in order;
--     killer and victim { name, class, count } most often; biggest the
--     battle with the most kills and deaths.
--   WarRecord.Title(place, name) -> "The War for Tarren Mill"

local WarRecord = {}
ns.WarRecord = WarRecord

local W, PAD = 370, 14      -- (wide enough for most "The Battle of <place> XII" rows)
local ROW_H = 18
local TITLE_LEFT, SCORE_RIGHT = 46, 82     -- a row's title after its date; its score before its plate
local MAX_ROWS = 10         -- battles listed; older ones are counted under them
local MAX_MARKS = 24        -- results marked, two rows
local MARK = 12
local WAR_AT = 5            -- battles a place needs to be a war; fewer are "Battles at"
local LINGER = 0.3          -- seconds the record waits after the mouse left the marker and it
local GOLD = { 1, 0.82, 0.2 }
local TAN = { 0.85, 0.76, 0.58 }
local GREY = { 0.66, 0.59, 0.45 }
local RESULT_COLORS = { lost = { 1, 0.45, 0.38 }, even = { 0.79, 0.75, 0.68 } }
local PLATES = {
    won = { "VICTORIOUS", 1, 0.82, 0.3 },
    lost = { "DEFEATED", 1, 0.42, 0.33 },
    even = { "STALEMATE", 0.85, 0.85, 0.85 },
}

local function Result(b)
    return b.kills > b.deaths and "won" or b.deaths > b.kills and "lost" or "even"
end

-- The one counted most; ties go to the one met first.
local function Most(counts)
    local best
    for _, c in pairs(counts) do
        if not best or c.count > best.count or (c.count == best.count and c.first < best.first) then best = c end
    end
    return best
end

function WarRecord.Facts(place)
    local facts = { won = 0, lost = 0, even = 0, results = {} }
    local killers, victims = {}, {}
    for i, battle in ipairs(place.battles) do
        local result = Result(battle)
        facts[result] = facts[result] + 1
        facts.results[i] = result
        if not facts.biggest or #battle.entries > #facts.biggest.entries then facts.biggest = battle end
        for _, entry in ipairs(battle.entries) do
            if type(entry.name) == "string" then
                local list = entry.kill and victims or killers
                local who = list[entry.name] or { name = entry.name, count = 0, first = entry.t }
                who.count, who.class = who.count + 1, entry.class or who.class
                list[entry.name] = who
            end
        end
    end
    facts.killer, facts.victim = Most(killers), Most(victims)
    return facts
end

function WarRecord.Title(place, name)
    if type(name) ~= "string" or name == "" then return "Contested ground" end
    name = name:gsub("^The ", "the ")
    return (#place.battles >= WAR_AT and "The War for %s" or "Battles at %s"):format(name)
end

-- The window -------------------------------------------------------------------

local frame, ui, owner, lastOver
local shown                 -- Key of the battles the record shows

local function FactionName(faction)
    return _G["FACTION_" .. tostring(faction):upper()] or faction
end

local function Hex(r, g, b)
    return ("ff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end

local function Times(n)
    return n == 1 and "once" or n == 2 and "twice" or ("%d times"):format(n)
end

local function Day(t)
    return (tostring(date("%d %b", t)):gsub("^0", ""))
end

local function Text(parent, font, color)
    local s = parent:CreateFontString(nil, "OVERLAY", font)
    if color then s:SetTextColor(color[1], color[2], color[3]) end
    return s
end

-- Sets a row's title with its Roman numeral after it (number, or none),
-- shortening the title rather than the numeral when the two don't fit.
-- width: the room it has, worked out from the layout (a row made for this
-- record has no place yet to measure). Shortened a whole letter at a time,
-- so a name in another language is never cut inside one.
local function FitTitle(s, title, number, width)
    local suffix = number and (" " .. ns.BattleReport.Roman(number)) or ""
    local function Width()
        return s.GetUnboundedStringWidth and s:GetUnboundedStringWidth() or s:GetStringWidth()
    end
    s:SetText(title .. suffix)
    if Width() <= width then return end
    local cut = title
    while #cut > 4 do
        cut = cut:gsub("[%z\1-\127\194-\244][\128-\191]*$", ""):gsub("%s+$", "")
        s:SetText(cut .. "..." .. suffix)
        if Width() <= width then return end
    end
end

-- The key of the battles a record or marker holds: its first kill or death
-- and how many, the same for a place however often the map draws it anew.
local function Key(p)
    local first = p and p.entries and p.entries[1]
    return first and (tostring(first.e) .. ":" .. #p.entries) or nil
end

-- A battle's row: its date, title, score and plate; hovering opens its
-- report beside the record, a click zooms in on it.
local function Row(i)
    local row = ui.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, frame)
    row:SetSize(W - 2 * PAD, ROW_H)
    row.highlight = row:CreateTexture(nil, "BACKGROUND")
    row.highlight:SetAllPoints()
    row.highlight:SetColorTexture(1, 0.82, 0.3, 0.12)
    row.highlight:Hide()
    row.date = Text(row, "GameFontHighlightSmall", GREY)
    row.date:SetPoint("LEFT", 2, 0)
    row.plate = Text(row, "GameFontNormalSmall")
    row.plate:SetPoint("RIGHT", -2, 0)
    row.score = Text(row, "GameFontHighlightSmall")
    row.score:SetPoint("RIGHT", row, "RIGHT", -SCORE_RIGHT, 0)
    row.title = Text(row, "GameFontHighlightSmall")
    row.title:SetPoint("LEFT", TITLE_LEFT, 0)
    row.title:SetPoint("RIGHT", row.score, "LEFT", -6, 0)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)
    -- (not while the replay plays a battle through, whose report it is then)
    row:SetScript("OnEnter", function(r)
        if ns.Battles.playing then return end
        r.highlight:Show()
        ns.BattleReport:Show(r, r.battle, nil, frame)
    end)
    row:SetScript("OnLeave", function(r)
        r.highlight:Hide()
        if not ns.Battles.playing then ns.BattleReport:Hide() end
    end)
    row:SetScript("OnClick", function(r)
        local b = r.battle
        WarRecord:Hide()
        ns.BattleReport:Hide()
        local c, x, y = ns.Battles.Middle(b)
        ns.Map:JumpTo(b.last, c, x, y, ns.Battles.HIDE_ZOOM)
    end)
    ui.rows[i] = row
    return row
end

local function Mark(i)
    local m = ui.marks[i]
    if m then return m end
    m = frame:CreateTexture(nil, "ARTWORK")
    m:SetSize(MARK, MARK)
    m.letter = Text(frame, "GameFontNormalSmall", { 0.1, 0.07, 0.04 })
    m.letter:SetPoint("CENTER", m)
    ui.marks[i] = m
    return m
end

local function Fact(i)
    local f = ui.facts[i]
    if f then return f end
    f = { label = Text(frame, "GameFontHighlightSmall", GREY), value = Text(frame, "GameFontHighlightSmall") }
    f.value:SetJustifyH("LEFT")
    f.value:SetWidth(W - 2 * PAD - 96)
    ui.facts[i] = f
    return f
end

local function Build()
    frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    frame:SetFrameStrata("TOOLTIP")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetWidth(W)
    -- As the battle report's: the tooltip's art, a solid layer under it.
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
    -- Gone with its marker, or once the mouse has left the marker and it.
    frame:SetScript("OnUpdate", function()
        if not (owner and owner:IsVisible()) then
            WarRecord:Hide()
            return
        end
        -- The map draws its markers anew as the replay runs: one now holding
        -- other battles than the record shows takes the record with it.
        local now = owner.battle
        -- (only while the mouse is still on it: the frame may now draw a
        -- place the mouse never went to; a report opened from a row goes, as
        -- the row may now hold another battle)
        if Key(now) ~= shown then
            ns.BattleReport:Hide()
            if now and now.battles and #now.battles > 1 and (owner:IsMouseOver() or frame:IsMouseOver()) then
                WarRecord:Show(owner, now)
            else
                WarRecord:Hide()
            end
            return
        end
        if owner:IsMouseOver() or frame:IsMouseOver() then
            lastOver = GetTime()
        elseif GetTime() - (lastOver or 0) > LINGER then
            WarRecord:Hide()
        end
    end)
    ui = { rows = {}, marks = {}, facts = {} }
    ui.title = Text(frame, "GameFontNormalLarge")
    ui.title:SetWidth(W - 2 * PAD)
    ui.when = Text(frame, "GameFontHighlightSmall", { 0.75, 0.68, 0.55 })
    ui.mine = frame:CreateTexture(nil, "ARTWORK")
    ui.mine:SetSize(26, 26)
    ui.theirs = frame:CreateTexture(nil, "ARTWORK")
    ui.theirs:SetSize(26, 26)
    ui.score = Text(frame, "GameFontNormalHuge")
    ui.holds = Text(frame, "GameFontNormal", GOLD)
    ui.holds:SetWidth(W - 2 * PAD)
    ui.battles = Text(frame, "GameFontNormal", GOLD)
    ui.battles:SetText("Battles")
    ui.older = Text(frame, "GameFontHighlightSmall", GREY)
    ui.hint = Text(frame, "GameFontHighlightSmall", { 0.25, 1, 0.25 })
    ui.hint:SetText("Hover a battle for its report, click to zoom in")
end

-- Lays out the record of place p (Battles.Combine's, with its battles) next
-- to its marker f.
function WarRecord:Show(f, p)
    if not frame then Build() end
    owner, lastOver, shown = f, GetTime(), Key(p)
    local Battles = ns.Battles
    local faction = Battles.Faction() or "Alliance"
    local enemy = Battles.Enemy(faction)
    local facts = WarRecord.Facts(p)
    local name, zone = ns.BattleReport.PlaceName(p)
    local y = -PAD - 2

    ui.title:SetText(WarRecord.Title(p, name))
    ui.title:SetPoint("TOP", 0, y)
    y = y - ui.title:GetStringHeight() - 1
    local when = ns.BattleReport.When(p.first, p.last)
    local parts = { ("%d battles"):format(#p.battles), when }
    if zone and zone.name ~= name then table.insert(parts, 1, zone.name) end
    ui.when:SetText(table.concat(parts, ", "))
    ui.when:SetPoint("TOP", 0, y)
    y = y - ui.when:GetStringHeight() - 10

    -- The tally between the two crests.
    local mine, theirs = Battles.COLORS[faction] or TAN, Battles.COLORS[enemy] or TAN
    ui.score:SetText(("|c%s%d|r |cffb8a47e:|r |c%s%d|r"):format(Hex(mine[1], mine[2], mine[3]), p.kills,
        Hex(theirs[1], theirs[2], theirs[3]), p.deaths))
    ui.score:SetPoint("TOP", 0, y - 2)
    Battles.SetArt(ui.mine, Battles.CRESTS, faction)
    Battles.SetArt(ui.theirs, Battles.CRESTS, enemy)
    ui.mine:SetPoint("RIGHT", ui.score, "LEFT", -10, 0)
    ui.theirs:SetPoint("LEFT", ui.score, "RIGHT", 10, 0)
    y = y - 34

    -- Who holds it, and each battle's result in order.
    -- (a name "The ..." reads "the ..." mid-sentence, as in the titles)
    local place = name and (name:gsub("^The ", "the ")) or "this ground"
    local holds = facts.won > facts.lost and ("The %s holds %s"):format(FactionName(faction), place)
        or facts.lost > facts.won and ("The %s holds %s"):format(FactionName(enemy), place)
        or ("%s is contested"):format(place:gsub("^%l", string.upper))
    ui.holds:SetText(holds)
    ui.holds:SetPoint("TOP", 0, y)
    y = y - ui.holds:GetStringHeight() - 5
    for _, m in ipairs(ui.marks) do m:Hide() m.letter:Hide() end
    local shown = math.min(#facts.results, MAX_MARKS)
    local first = #facts.results - shown            -- the newest, when there are more
    local perRow = MAX_MARKS / 2
    for i = 1, shown do
        local result = facts.results[first + i]
        local row, col = math.floor((i - 1) / perRow), (i - 1) % perRow
        local inRow = math.min(perRow, shown - row * perRow)
        local m = Mark(i)
        local color = result == "won" and mine or RESULT_COLORS[result]
        m:SetColorTexture(color[1], color[2], color[3], 1)
        m:ClearAllPoints()
        m:SetPoint("TOP", frame, "TOP", (col - (inRow - 1) / 2) * (MARK + 3), y - row * (MARK + 3))
        m.letter:SetText(result == "won" and "W" or result == "lost" and "L" or "=")
        m:Show()
        m.letter:Show()
    end
    y = y - math.ceil(shown / perRow) * (MARK + 3) - 8

    -- The facts: the results, the nemesis and mark, the biggest, the honor.
    local lines = { { "Battles", ("%d won, %d lost, %d even"):format(facts.won, facts.lost, facts.even) } }
    local killer, victim = facts.killer, facts.victim
    if killer and killer.count > 1 then
        lines[#lines + 1] = { "Your nemesis", ("|c%s%s|r, killed you %s here"):format(Hex(ns.ClassColor(killer.class)),
            killer.name, Times(killer.count)) }
    end
    if victim and victim.count > 1 then
        lines[#lines + 1] = { "Your mark", ("|c%s%s|r, fell to you %s"):format(Hex(ns.ClassColor(victim.class)),
            victim.name, Times(victim.count)) }
    end
    local big = facts.biggest
    if big then
        -- (its own place's name, as the rows below have theirs)
        local own = big.place == p.battles[1].place and name or ns.BattleReport.PlaceName(big)
        lines[#lines + 1] = { "Biggest", ("%s, %s, %d : %d"):format(
            ns.BattleReport.Title(big.kills, big.deaths, own, ns.BattleReport.Number(big)),
            Day(big.first), big.kills, big.deaths) }
    end
    if p.honor > 0 then lines[#lines + 1] = { "Honor", ns.Commas and ns.Commas(p.honor) or tostring(p.honor) } end
    for _, fact in ipairs(ui.facts) do fact.label:Hide() fact.value:Hide() end
    for i, line in ipairs(lines) do
        local fact = Fact(i)
        fact.label:SetText(line[1])
        fact.value:SetText(line[2])
        fact.label:SetPoint("TOPLEFT", PAD + 2, y)
        fact.value:SetPoint("TOPLEFT", PAD + 98, y)
        fact.label:Show()
        fact.value:Show()
        y = y - math.max(fact.value:GetStringHeight(), 12) - 3
    end
    y = y - 8

    -- The battles, newest first.
    ui.battles:SetPoint("TOP", 0, y)
    y = y - ui.battles:GetStringHeight() - 4
    for _, row in ipairs(ui.rows) do row:Hide() end
    local count = #p.battles
    for i = 1, math.min(count, MAX_ROWS) do
        local b = p.battles[count - i + 1]
        local row = Row(i)
        row.battle = b
        row.date:SetText(Day(b.first))
        row.score:SetText(("|c%s%d|r : |c%s%d|r"):format(Hex(mine[1], mine[2], mine[3]), b.kills,
            Hex(theirs[1], theirs[2], theirs[3]), b.deaths))
        -- (after the score, whose width sets the title's room)
        -- (its own place's name: zoomed out, nearby places' records show as one)
        local own = b.place == p.battles[1].place and name or ns.BattleReport.PlaceName(b)
        local room = W - 2 * PAD - TITLE_LEFT - SCORE_RIGHT - row.score:GetStringWidth() - 6
        -- (no numeral without a place, as its report's "A Battle" has none)
        FitTitle(row.title, ns.BattleReport.Title(b.kills, b.deaths, own), own and ns.BattleReport.Number(b), room)
        local plate = PLATES[Result(b)]
        row.plate:SetText(plate[1])
        row.plate:SetTextColor(plate[2], plate[3], plate[4])
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", PAD, y)
        row:Show()
        y = y - ROW_H
    end
    ui.older:SetShown(count > MAX_ROWS)
    if count > MAX_ROWS then
        ui.older:SetText(("and %d older"):format(count - MAX_ROWS))
        ui.older:SetPoint("TOP", 0, y - 2)
        y = y - ui.older:GetStringHeight() - 4
    end
    ui.hint:SetPoint("TOP", 0, y - 6)
    y = y - 6 - ui.hint:GetStringHeight() - PAD

    frame:SetHeight(-y)
    frame:ClearAllPoints()
    frame:SetPoint("BOTTOMLEFT", f, "TOPRIGHT", 2, 0)
    frame:Show()
end

function WarRecord:Hide()
    owner, shown = nil, nil
    if frame then frame:Hide() end
end
