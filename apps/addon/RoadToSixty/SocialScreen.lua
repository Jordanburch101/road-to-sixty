local _, ns = ...

-- The Social screen (issue #214): a mode of the journey map window, beside
-- Map, Gear and Stats (Screens.lua), about the people of the journey. It
-- follows the map's range (Range.lua) and the replay, so it changes with
-- play; the numbers and rows come from Social.lua.
--
--   The summary: the range, then players grouped with, players met for the
--   first time, time in a group and dungeon runs inside it, each against
--   the stretch as long just before it.
--   Lately: what happened with other people inside the range, newest
--   first under day headings: dungeon runs with their party and blues,
--   higher players grouped with, groups, players seen again, deaths to
--   players and gifts. Groups of a few minutes are counted, not listed.
--   Rows after the screen was last opened are marked new (the time is kept
--   in RoadToSixtyDB.socialSeen by journey, for the player's own only).
--   Hovering a run or a group shows its card (Parties.lua); clicking a row
--   opens the map at that moment. A stretch without any shows the last
--   groups before it.
--   Instances: every dungeon, raid and battleground run, all time (up to
--   the replay's moment while it plays), newest first under Dungeons, Raids
--   and Battlegrounds; clicking one opens the map at that moment.

local SocialScreen = {}
ns.SocialScreen = SocialScreen

local Social = ns.Social
local Pane = ns.Screens.Pane

local PAD = 12
local TOP = 40              -- below the mode switch
local SUMMARY_H = 66
local GAP = 8
local ROW_H = 40
local HEADER_H = 24
local SHORT_H = 18
local INSTANCE_H = 40
local SECTION_H = 28
local LATELY_SHARE = 0.6
local MAX_BLUES = 4
local REBUILD_SECONDS = 10  -- while the journey grows, the model is built again at most this often

local GOLD = "|cffffd100"
local GREY = "|cff9d9d9d"
local GREEN = "|cff40e060"
local RED = "|cffff7a6b"

local view, viewEdges
local ui = {}
local model, builtAt, builtFor
local dirty = true
local followT = math.huge
local FaceAt
local seen                  -- when the screen was opened before this time, for new marks

local Commas = function(n) return ns.Commas(n) end
local Duration = function(s) return ns.FormatDuration(s) end

local function Hex(r, g, b) return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255) end
local function ClassText(class, text) return Hex(ns.ClassColor(class)) .. text .. "|r" end
local function Plural(n, one, many) return ("%s %s"):format(Commas(n), n == 1 and one or (many or one .. "s")) end

local function Day(t) return (tostring(date("%A %d %B", t)):gsub(" 0", " ")) end
local function ShortDay(t) return (tostring(date("%d %b", t)):gsub("^0", "")) end

local function ZoneName(uiMapID)
    local info = uiMapID and C_Map.GetMapInfo(uiMapID)
    return info and info.name or "the wilds"
end

-- The player's name with its realm as players from other realms are saved.
local function Name(name) return (tostring(name or "?"):gsub("%-", " ")) end

-- The model for the journey shown: built when the journey changed, and
-- again while the character plays, at most every REBUILD_SECONDS.
local function Model()
    local journey = ns.view
    if model and builtFor == journey and not dirty then
        if not Social.Changed(model, journey) or GetTime() - builtAt < REBUILD_SECONDS then return model end
    end
    local myName = journey == ns.char and UnitName("player") or nil
    model = Social.Build(journey, myName)
    builtAt, builtFor, dirty = GetTime(), journey, false
    return model
end

-- Where the last visit is kept: the player's own journey only.
local function SeenKey()
    return ns.view == ns.char and ns.char.journeyId or nil
end

-- Summary -------------------------------------------------------------------------

local CELLS = {
    { "players", "players grouped with" },
    { "fresh", "met for the first time" },
    { "seconds", "in a group", true },
    { "runs", "dungeon runs" },
}

local function CreateSummary()
    local box = Pane(view)
    ui.summary = box
    ui.rangeName = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    ui.rangeName:SetPoint("TOPLEFT", 16, -14)
    ui.rangeDates = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.rangeDates:SetPoint("TOPLEFT", ui.rangeName, "BOTTOMLEFT", 0, -4)
    ui.cells = {}
    for k, spec in ipairs(CELLS) do
        local cell = CreateFrame("Frame", nil, box)
        cell.value = cell:CreateFontString(nil, "OVERLAY", "GameFontHighlightHuge")
        cell.value:SetPoint("TOPLEFT", 0, 0)
        cell.label = cell:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        cell.label:SetPoint("TOPLEFT", cell.value, "BOTTOMLEFT", 0, -2)
        cell.label:SetText(spec[2])
        cell.vs = cell:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        cell.vs:SetPoint("TOPLEFT", cell.label, "BOTTOMLEFT", 0, -2)
        cell.line = box:CreateTexture(nil, "ARTWORK")
        cell.line:SetColorTexture(0.4, 0.35, 0.25, 0.6)
        cell.line:SetWidth(1)
        ui.cells[k] = cell
    end
end

local function LayoutSummary()
    local width = ui.summary:GetWidth()
    local first = width * 0.24
    local each = (width - first) / #CELLS
    for k, cell in ipairs(ui.cells) do
        local x = first + (k - 1) * each
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", x + 16, -10)
        cell:SetSize(each - 24, SUMMARY_H - 16)
        cell.line:ClearAllPoints()
        cell.line:SetPoint("TOPLEFT", ui.summary, "TOPLEFT", x, -10)
        cell.line:SetPoint("BOTTOMLEFT", ui.summary, "BOTTOMLEFT", x, 10)
    end
end

local function FillSummary(w, from, to)
    local label = ns.Range:Label()
    if ns.Range:Key():find("|lvl", 1, true) or ns.Range:Key():find("|end", 1, true) then
        label = ns.Range:PhaseLabel() .. ", " .. label:sub(1, 1):lower() .. label:sub(2)
    end
    ui.rangeName:SetText(label)
    local first = model.groups[1]
    local a = from or (first and first.t) or ns.Now()
    local b = to and math.min(to, ns.Now()) or ns.Now()
    local dates = ShortDay(a) == ShortDay(b) and Day(a) or ("%s to %s"):format(ShortDay(a), ShortDay(b))
    if followT ~= math.huge then dates = dates .. ", up to the replay's moment" end
    ui.rangeDates:SetText(dates)
    for k, spec in ipairs(CELLS) do
        local cell, key, isTime = ui.cells[k], spec[1], spec[3]
        local v = w.summary[key]
        local function Show(n) return isTime and (n > 0 and Duration(n) or "none") or Commas(n) end
        cell.value:SetText(isTime and (v > 0 and Duration(v) or "0m") or Commas(v))
        local before = w.before and w.before[key]
        if not before then
            cell.vs:SetText("")
        elseif before == v then
            cell.vs:SetText(v == 0 and "none before it either" or "the same as before it")
        else
            cell.vs:SetText(("%s from %s before it"):format(v > before and GREEN .. "up|r" or RED .. "down|r", Show(before)))
        end
    end
end

-- Lately --------------------------------------------------------------------------

local function CreateList(parent, top)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -top)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    scroll:SetScript("OnSizeChanged", function(self, w) child:SetWidth(w) end)
    return scroll, child
end

local function CreateLately()
    local box = Pane(view)
    ui.lately = box
    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("Lately")
    ui.latelyCount = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.latelyCount:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 10, 1)
    ui.latelyNew = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.latelyNew:SetPoint("TOPRIGHT", -14, -16)
    ui.latelyHint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.latelyHint:SetPoint("BOTTOMLEFT", ui.latelyCount, "BOTTOMRIGHT", 14, 0)
    ui.latelyHint:SetText("Click a face to see that player")
    local line = box:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 12, -36)
    line:SetPoint("TOPRIGHT", -12, -36)
    ui.latelyScroll, ui.latelyChild = CreateList(box, 40)
    ui.headers, ui.rows, ui.shorts = {}, {}, {}
end

local function Header(n)
    local h = ui.headers[n]
    if h then return h end
    h = CreateFrame("Frame", nil, ui.latelyChild)
    h:SetHeight(HEADER_H)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("BOTTOMLEFT", 4, 5)
    h.right = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.right:SetPoint("BOTTOMRIGHT", -4, 6)
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetColorTexture(0.4, 0.35, 0.25, 0.6)
    h.line:SetHeight(1)
    h.line:SetPoint("BOTTOMLEFT", 0, 1)
    h.line:SetPoint("BOTTOMRIGHT", 0, 1)
    ui.headers[n] = h
    return h
end

local function Short(n)
    local s = ui.shorts[n]
    if s then return s end
    s = CreateFrame("Frame", nil, ui.latelyChild)
    s:SetHeight(SHORT_H)
    s.text = s:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    s.text:SetPoint("LEFT", 44, 0)
    ui.shorts[n] = s
    return s
end

-- The member whose portrait in stack is under the cursor, the one on top
-- where two overlap (Parties.lua draws the first on top).
FaceAt = function(stack)
    if not stack:IsShown() then return nil end
    for k = 1, stack.count or 0 do
        local f = stack.portraits[k]
        if f:IsShown() and f:IsMouseOver() then return f.member end
    end
end

-- A row of the list: an icon or a portrait on the left, two lines of text,
-- and on the right tags, the blues looted and the party.
local function Row(n)
    local row = ui.rows[n]
    if row then return row end
    row = CreateFrame("Button", nil, ui.latelyChild)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp")
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 0.82, 0, 0.08)
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("LEFT", 8, 0)
    row.item = ns.Screens.IconButton(row, 26)
    row.item:SetPoint("LEFT", 6, 0)
    row.face = ns.Parties:CreateStack(row, 28)
    row.face:SetPoint("LEFT", 5, 0)
    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.title:SetPoint("TOPLEFT", 44, -5)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row.sub:SetTextColor(0.7, 0.68, 0.64)
    row.party = ns.Parties:CreateStack(row, 22)
    row.party:SetPoint("RIGHT", -6, 0)
    row.blues = {}
    for k = 1, MAX_BLUES do
        local b = ns.Screens.IconButton(row, 20)
        row.blues[k] = b
    end
    row.tags = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row:SetScript("OnEnter", function(self)
        self.hl:Show()
        ns.Parties:Spread(self.party, true)
        local item = self.item
        if self.run then
            ns.Parties:ShowRunCard(self, self.run.e, self.run.t, "left")
        elseif self.group then
            ns.Parties:ShowCard(self, self.group.e, "left")
        elseif self.gift and item:IsShown() then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetHyperlink(self.gift.item or ("item:" .. self.gift.itemID))
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", function(self)
        self.hl:Hide()
        ns.Parties:Spread(self.party, false)
        ns.Parties:HideCard()
        GameTooltip_Hide()
    end)
    -- A click on a face opens that player's card; anywhere else on the
    -- row, the map at its moment.
    row:SetScript("OnClick", function(self)
        ns.Parties:HideCard()
        local member = FaceAt(self.face) or FaceAt(self.party)
        if member then return SocialScreen:ShowPerson(member[1]) end
        if not self.at then return end
        ns.Screens:SetMode("map")
        ns.Map:JumpTo(self.at.t, self.at.c, self.at.x, self.at.y)
    end)
    ui.rows[n] = row
    return row
end

local function ItemIcon(link)
    local info = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local ok, _, _, _, _, icon = pcall(info, link)
    return ok and icon or 134400
end

-- Names in a sentence: "A", "A and B", "A, B and 2 more".
local function List(names)
    if #names <= 2 then return table.concat(names, " and ") end
    return ("%s, %s and %d more"):format(names[1], names[2], #names - 2)
end

-- The quests turned in during a group, as "with you for ...", and the
-- rares first killed in it. Titles from before 1.1 are not saved.
local function QuestsDone(g)
    local titles = {}
    for _, q in ipairs(g.quests) do titles[#titles + 1] = GOLD .. (q.title or "a quest") .. "|r" end
    return #titles > 0 and ("with you for %s"):format(List(titles)) or nil
end

local function RaresKilled(g)
    local names = {}
    for _, r in ipairs(g.rares) do names[#names + 1] = "|cffc0c0c0" .. (r.name or "a rare") .. "|r" end
    return #names > 0 and ("killed %s together"):format(List(names)) or nil
end

local function Members(g)
    return { kind = g.kind, members = g.members }
end

local function FillRow(row, r)
    row.run, row.group, row.gift, row.at = nil, nil, nil, nil
    row.icon:Hide()
    row.item:Hide()
    row.face:Hide()
    row.party:Hide()
    for _, b in ipairs(row.blues) do b:Hide() end
    local tags = {}
    local right = row.party     -- what the tags and blues line up to the left of
    if r.kind == "run" then
        local run = r.run
        row.run, row.at = run, run
        row.icon:SetAtlas("Dungeon")
        row.icon:SetSize(24, 24)
        row.icon:Show()
        row.title:SetText(GOLD .. run.name .. "|r")
        local sub = ("%s, %s, %s xp"):format(Duration(run.duration), Plural(run.kills, "kill"), Commas(run.xp))
        if #run.dings > 0 then sub = sub .. (", you reached %d"):format(run.dings[#run.dings].level) end
        if run.deaths > 0 then sub = sub .. ", " .. Plural(run.deaths, "death") end
        if #run.group.quests > 0 then sub = sub .. ", " .. Plural(#run.group.quests, "quest") end
        local rares = RaresKilled(run.group)
        if rares then sub = sub .. ", " .. rares end
        row.sub:SetText(sub)
        ns.Parties:SetStack(row.party, Members(run.group))
        row.party:Show()
        local prev = row.party
        for k = 1, math.min(MAX_BLUES, #run.blues) do
            local b, blue = row.blues[k], run.blues[k]
            ns.Screens.SetIcon(b, ItemIcon(blue.link), blue.quality)
            b:ClearAllPoints()
            b:SetPoint("RIGHT", prev, "LEFT", k == 1 and -10 or -4, 0)
            b:Show()
            prev = b
        end
        right = prev
    elseif r.kind == "higher" then
        local g, m = r.group, r.member
        row.group, row.at = g, g
        ns.Parties:SetStack(row.face, { members = { { m = m } } })
        row.face:Show()
        row.title:SetText(("%s, level %d, grouped with you"):format(ClassText(m[5], Name(m[2])), m[6]))
        local sub = ("%s: %s in %s, when you were %d"):format(ZoneName(g.zone),
            Plural(g.kills, "kill"), Duration(g.duration), g.level)
        local quests, rares = QuestsDone(g), RaresKilled(g)
        if quests then sub = sub .. ", " .. quests end
        if rares then sub = sub .. ", " .. rares end
        row.sub:SetText(sub)
        if #g.members > 1 then
            ns.Parties:SetStack(row.party, Members(g))
            row.party:Show()
        end
    elseif r.kind == "group" then
        local g = r.group
        row.group, row.at = g, g
        local only = #g.members == 1 and g.members[1].m
        if only then
            ns.Parties:SetStack(row.face, { members = { { m = only } } })
            row.face:Show()
            local quests = QuestsDone(g)
            row.title:SetText(quests and ("%s, %s"):format(ClassText(only[5], Name(only[2])), quests)
                or ("%s in %s"):format(ClassText(only[5], Name(only[2])), ZoneName(g.zone)))
        else
            row.icon:SetAtlas("socialqueuing-icon-group")
            row.icon:SetSize(24, 24)
            row.icon:Show()
            local quests = QuestsDone(g)
            local party = ("%s of %d"):format(g.kind == "raid" and "Raid" or "Party", #g.members + 1)
            row.title:SetText(quests and ("%s, %s"):format(party, quests) or ("%s in %s"):format(party, ZoneName(g.zone)))
            ns.Parties:SetStack(row.party, Members(g))
            row.party:Show()
        end
        local sub = ("%s, %s"):format(Duration(g.duration), Plural(g.kills, "kill"))
        if g.deaths > 0 then sub = sub .. ", " .. Plural(g.deaths, "death") end
        -- The zone moves to the second line when a quest took the first.
        if QuestsDone(g) then sub = ZoneName(g.zone) .. ": " .. sub end
        local rares = RaresKilled(g)
        if rares then sub = sub .. ", " .. rares end
        row.sub:SetText(sub)
    elseif r.kind == "again" then
        local m, first = r.member, r.first
        row.group, row.at = r.group, r.group
        ns.Parties:SetStack(row.face, { members = { { m = m } } })
        row.face:Show()
        row.title:SetText("Seen again: " .. ClassText(m[5], Name(m[2])))
        row.sub:SetText(("first met %s, in %s"):format(Day(first.t),
            first.run and first.run.name or ZoneName(first.zone)))
    elseif r.kind == "killed" then
        local k = r.kill
        row.at = k
        row.icon:SetAtlas("DungeonSkull")
        row.icon:SetVertexColor(1, 0.3, 0.25)
        row.icon:SetSize(20, 20)
        row.icon:Show()
        row.title:SetText("Killed by " .. (k.class and ClassText(k.class, Name(k.killer)) or Name(k.killer)))
        local sub = k.spell or "a melee blow"
        if k.level then sub = sub .. (", level %d"):format(k.level) end
        row.sub:SetText(sub)
    elseif r.kind == "gift" then
        local gift = r.gift
        row.gift, row.at = gift, gift
        local itemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
        local name, _, quality = itemInfo(gift.item or gift.itemID)
        if not name then ui.waiting = true end
        ns.Screens.SetIcon(row.item, ItemIcon(gift.item or gift.itemID), quality)
        row.item:Show()
        local r2, g2, b2 = 1, 1, 1
        local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        if color then r2, g2, b2 = color.r, color.g, color.b end
        row.title:SetText(Hex(r2, g2, b2) .. "[" .. (name or "an item") .. "]|r")
        row.sub:SetText(("%s to you by %s"):format(gift.how == "mail" and "sent" or "traded", Name(gift.from)))
    end
    if row.icon:IsShown() and r.kind ~= "killed" then row.icon:SetVertexColor(1, 1, 1) end
    if r.new then tags[#tags + 1] = GREEN .. "new|r" end
    row.tags:ClearAllPoints()
    if right:IsShown() then
        row.tags:SetPoint("RIGHT", right, "LEFT", -10, 0)
    else
        row.tags:SetPoint("RIGHT", -10, 0)
    end
    row.tags:SetText(table.concat(tags, "   "))
    row.title:SetPoint("RIGHT", row.tags, "LEFT", -10, 0)
    row.sub:SetPoint("RIGHT", row.tags, "LEFT", -10, 0)
end

local function FillLately(w)
    local rows = w.rows
    local earlier = #rows == 0 and w.earlier
    local child = ui.latelyChild
    local width = ui.latelyScroll:GetWidth()
    local y, nh, nr, nshort = 0, 0, 0, 0
    local count, fresh = 0, 0
    local function Place(f, h)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -y)
        f:SetWidth(width)
        f:Show()
        y = y + h
    end
    if earlier then
        nh = nh + 1
        local h = Header(nh)
        h.text:SetText(#earlier > 0 and "Nothing with other people in this stretch. Before it:" or "Nothing with other people yet.")
        h.text:SetFontObject("GameFontHighlight")
        h.right:SetText("")
        Place(h, HEADER_H + 4)
        rows = earlier
    end
    local day
    for _, r in ipairs(rows) do
        local d = Day(r.t)
        if d ~= day then
            day = d
            nh = nh + 1
            local h = Header(nh)
            h.text:SetFontObject("GameFontNormal")
            h.text:SetText(d)
            h.right:SetText("")
            Place(h, HEADER_H)
        end
        if r.kind == "short" then
            nshort = nshort + 1
            local s = Short(nshort)
            s.text:SetText(("and %s of a few minutes"):format(Plural(r.count, "short group")))
            Place(s, SHORT_H)
        else
            nr = nr + 1
            local row = Row(nr)
            FillRow(row, r)
            Place(row, ROW_H)
            count = count + 1
            if r.new then fresh = fresh + 1 end
        end
    end
    for k = nh + 1, #ui.headers do ui.headers[k]:Hide() end
    for k = nr + 1, #ui.rows do ui.rows[k]:Hide() end
    for k = nshort + 1, #ui.shorts do ui.shorts[k]:Hide() end
    child:SetHeight(math.max(1, y))
    ui.latelyCount:SetText(not earlier and count > 0 and Plural(count, "moment") or "")
    ui.latelyNew:SetText(fresh > 0 and ("%s since you last looked, %s"):format(GREEN .. fresh .. " new|r", Day(seen)) or "")
end

-- Instances -----------------------------------------------------------------------

local SECTIONS = {
    dungeon = { "Dungeons", "run" },
    raid = { "Raids", "run" },
    pvp = { "Battlegrounds", "match", "matches" },
}

local function CreateInstances()
    local box = Pane(view)
    ui.instances = box
    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("Instances")
    local all = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    all:SetPoint("TOPRIGHT", -14, -16)
    all:SetText("all time")
    local line = box:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 12, -36)
    line:SetPoint("TOPRIGHT", -12, -36)
    ui.instancesScroll, ui.instancesChild = CreateList(box, 40)
    ui.instanceRows, ui.sectionHeaders = {}, {}
    ui.instancesEmpty = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    ui.instancesEmpty:SetPoint("TOPLEFT", 16, -50)
    ui.instancesEmpty:SetText("No dungeons, raids or battlegrounds yet.")
end

local function SectionHeader(n)
    local h = ui.sectionHeaders[n]
    if h then return h end
    h = CreateFrame("Frame", nil, ui.instancesChild)
    h:SetHeight(SECTION_H)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("BOTTOMLEFT", 4, 5)
    h.right = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.right:SetPoint("BOTTOMRIGHT", -4, 6)
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetColorTexture(0.4, 0.35, 0.25, 0.6)
    h.line:SetHeight(1)
    h.line:SetPoint("BOTTOMLEFT", 0, 1)
    h.line:SetPoint("BOTTOMRIGHT", 0, 1)
    ui.sectionHeaders[n] = h
    return h
end

-- A run's row, as Lately's: the kind's icon, the name in gold over a line
-- of numbers, and on the right the blues looted and the party. Hovering
-- shows the run's card, a click on a face that player's card, anywhere
-- else the map at the run.
local KIND_ICONS = {
    dungeon = { atlas = "Dungeon" },
    raid = { atlas = "Raid" },
    pvp = { file = "Interface\\Icons\\INV_BannerPVP_02" },
}

local function InstanceRow(n)
    local row = ui.instanceRows[n]
    if row then return row end
    row = CreateFrame("Button", nil, ui.instancesChild)
    row:SetHeight(INSTANCE_H)
    row.stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.03)
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 0.82, 0, 0.08)
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetSize(22, 22)
    row.party = ns.Parties:CreateStack(row, 20)
    row.party:SetPoint("RIGHT", -6, 0)
    row.blues = {}
    for k = 1, MAX_BLUES do row.blues[k] = ns.Screens.IconButton(row, 18) end
    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("TOPLEFT", 36, -5)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row.sub:SetTextColor(0.7, 0.68, 0.64)
    row:SetScript("OnEnter", function(self)
        self.hl:Show()
        ns.Parties:Spread(self.party, true)
        if self.run and self.run.e then ns.Parties:ShowRunCard(self, self.run.e, self.run.t, "left") end
    end)
    row:SetScript("OnLeave", function(self)
        self.hl:Hide()
        ns.Parties:Spread(self.party, false)
        ns.Parties:HideCard()
    end)
    row:SetScript("OnClick", function(self)
        ns.Parties:HideCard()
        local member = FaceAt(self.party)
        if member then return SocialScreen:ShowPerson(member[1]) end
        if not self.run then return end
        ns.Screens:SetMode("map")
        ns.Map:JumpTo(self.run.t, self.run.c, self.run.x, self.run.y)
    end)
    ui.instanceRows[n] = row
    return row
end

-- A battleground's result, from its score (Battlegrounds.lua): won and lost
-- once the match had a winner, left before that otherwise. A run saved
-- without a score has none.
local function Result(pvp)
    if not pvp then return "" end
    if pvp.won == true then return "  " .. GREEN .. "Won|r" end
    if pvp.won == false then return "  " .. RED .. "Lost|r" end
    return "  " .. GREY .. "Left early|r"
end

local function Count(n) return type(n) == "number" and n > 0 and n or nil end

-- What a run did, in a line: a dungeon's or raid's length, kills, xp, blues
-- and the party, a battleground's honor and score.
local function RunLine(run)
    local parts = { Duration(run.duration) }
    local function Add(n, one, many)
        if Count(n) then parts[#parts + 1] = Plural(n, one, many) end
    end
    local pvp = run.pvp
    if run.type == "pvp" or run.type == "arena" then
        Add(pvp and (pvp.honor or pvp.scoreHonor), "honor", "honor")
        Add(pvp and (pvp.hk or pvp.chatKills), "honorable kill")
        Add(pvp and pvp.kb, "killing blow")
        Add(pvp and pvp.deaths or run.deaths, "death")
        return table.concat(parts, "  ·  ")
    end
    Add(run.kills, "kill")
    if Count(run.xp) then parts[#parts + 1] = Commas(run.xp) .. " xp" end
    Add(run.deaths, "death")
    if #run.dings > 0 then parts[#parts + 1] = GOLD .. ("reached %d"):format(run.dings[#run.dings].level) .. "|r" end
    return table.concat(parts, "  ·  ")
end

local function FillInstances(sections)
    local width = ui.instancesScroll:GetWidth()
    local y, nh, nr = 0, 0, 0
    local function Place(f, h)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -y)
        f:SetWidth(width)
        f:Show()
        y = y + h
    end
    for _, section in ipairs(sections) do
        local spec = SECTIONS[section.kind]
        nh = nh + 1
        local h = SectionHeader(nh)
        h.text:SetText(spec[1])
        h.right:SetText(Plural(#section.runs, spec[2], spec[3]))
        Place(h, SECTION_H)
        local icon = KIND_ICONS[section.kind]
        for k, run in ipairs(section.runs) do
            nr = nr + 1
            local row = InstanceRow(nr)
            row.run = run
            if icon.atlas then row.icon:SetAtlas(icon.atlas) else row.icon:SetTexture(icon.file) end
            row.stripe:SetShown(k % 2 == 0)
            local title = run.name
            if section.kind == "pvp" then title = title .. Result(run.pvp) end
            row.title:SetText(title)
            -- The date leads the numbers, dimmer, so a day of runs reads down the list.
            row.sub:SetText(("|cff8a847a%s, %s|r    %s"):format(ShortDay(run.t), date("%H:%M", run.t), RunLine(run)))
            -- The party on the right, the blues before it.
            local right
            local members = run.group and run.group.members or {}
            if #members > 0 then
                ns.Parties:SetStack(row.party, { kind = run.group.kind, members = members })
                row.party:Show()
                right = row.party
            else
                row.party:Hide()
            end
            local blues = run.blues or {}
            for b = 1, MAX_BLUES do
                local button, blue = row.blues[b], blues[b]
                if blue then
                    ns.Screens.SetIcon(button, ItemIcon(blue.link), blue.quality)
                    button:ClearAllPoints()
                    if right then
                        button:SetPoint("RIGHT", right, "LEFT", b == 1 and -10 or -3, 0)
                    else
                        button:SetPoint("RIGHT", row, "RIGHT", -8, 0)
                    end
                    button:Show()
                    right = button
                else
                    button:Hide()
                end
            end
            if right then
                row.title:SetPoint("RIGHT", right, "LEFT", -10, 0)
                row.sub:SetPoint("RIGHT", right, "LEFT", -10, 0)
            else
                row.title:SetPoint("RIGHT", -8, 0)
                row.sub:SetPoint("RIGHT", -8, 0)
            end
            Place(row, INSTANCE_H)
        end
    end
    for k = nh + 1, #ui.sectionHeaders do ui.sectionHeaders[k]:Hide() end
    for k = nr + 1, #ui.instanceRows do ui.instanceRows[k]:Hide() end
    ui.instancesChild:SetHeight(math.max(1, y))
    ui.instancesEmpty:SetShown(#sections == 0)
end

-- One player's card ------------------------------------------------------------------

-- Over the screen, a shade that closes it when clicked, and the card: the
-- player as last seen, where they were first met, what was done together
-- in numbers, their gifts and kills, and every group with them, each
-- opening the map at its moment.

local CARD_W, CARD_H = 620, 540
local TOGETHER_H = 22
local PERSON_TILES = {
    { "groups", "Groups" }, { "seconds", "Together" }, { "runs", "Dungeon runs" },
    { "kills", "Kills" }, { "deaths", "Deaths" }, { "dings", "Level ups" },
}

local function ClosePerson()
    if ui.shade then ui.shade:Hide() end
end

local function CreatePerson()
    local shade = CreateFrame("Button", nil, view)
    shade:SetAllPoints()
    shade:SetFrameLevel(view:GetFrameLevel() + 80)
    local dim = shade:CreateTexture(nil, "BACKGROUND")
    dim:SetAllPoints()
    dim:SetColorTexture(0, 0, 0, 0.6)
    shade:SetScript("OnClick", ClosePerson)
    shade:Hide()
    ui.shade = shade

    local card = Pane(shade)
    card:SetSize(CARD_W, CARD_H)
    card:SetPoint("CENTER")
    card:SetBackdropColor(0.05, 0.04, 0.03, 0.97)
    card:EnableMouse(true)          -- a click on the card is not one on the shade
    -- Escape closes the card only, not the map window under it (in
    -- UISpecialFrames). Every other key goes on to the game; the keyboard
    -- is let go in combat, where the card cannot keep a key from it.
    card:EnableKeyboard(true)
    card:SetPropagateKeyboardInput(true)
    card:SetScript("OnKeyDown", function(self, key)
        if key ~= "ESCAPE" or InCombatLockdown() then return end
        self:SetPropagateKeyboardInput(false)
        ClosePerson()
        C_Timer.After(0, function()
            if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
        end)
    end)
    ui.card = card
    local close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", ClosePerson)

    ui.pFace = ns.Parties:CreateStack(card, 58)
    ui.pFace:SetPoint("TOPLEFT", 18, -18)
    ui.pName = card:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    ui.pName:SetPoint("TOPLEFT", 90, -20)
    ui.pWho = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    ui.pWho:SetPoint("TOPLEFT", ui.pName, "BOTTOMLEFT", 0, -4)
    ui.pMet = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.pMet:SetPoint("TOPLEFT", ui.pWho, "BOTTOMLEFT", 0, -6)
    ui.pMet:SetPoint("RIGHT", -24, 0)
    ui.pMet:SetJustifyH("LEFT")
    ui.pMet:SetTextColor(0.75, 0.72, 0.66)

    ui.pTiles = {}
    local tileW = (CARD_W - 36) / #PERSON_TILES
    for k, spec in ipairs(PERSON_TILES) do
        local tile = CreateFrame("Frame", nil, card)
        tile:SetSize(tileW - 6, 52)
        tile:SetPoint("TOPLEFT", 18 + (k - 1) * tileW, -110)
        tile.label = tile:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        tile.label:SetPoint("TOPLEFT", 0, 0)
        tile.label:SetText(spec[2])
        tile.value = tile:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        tile.value:SetPoint("TOPLEFT", tile.label, "BOTTOMLEFT", 0, -4)
        tile.sub = tile:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        tile.sub:SetPoint("TOPLEFT", tile.value, "BOTTOMLEFT", 0, -2)
        ui.pTiles[k] = tile
    end

    ui.pNotes = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    ui.pNotes:SetPoint("TOPLEFT", 18, -172)
    ui.pNotes:SetPoint("RIGHT", -18, 0)
    ui.pNotes:SetJustifyH("LEFT")
    ui.pNotes:SetSpacing(4)

    ui.pListTitle = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    ui.pListTitle:SetText("Together")
    ui.pLine = card:CreateTexture(nil, "ARTWORK")
    ui.pLine:SetColorTexture(1, 0.82, 0, 0.35)
    ui.pLine:SetHeight(1)
    local scroll = CreateFrame("ScrollFrame", nil, card, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("BOTTOMRIGHT", -32, 14)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    scroll:SetScript("OnSizeChanged", function(_, w) child:SetWidth(w) end)
    ui.pScroll, ui.pChild, ui.pRows = scroll, child, {}
end

local function TogetherRow(n)
    local row = ui.pRows[n]
    if row then return row end
    row = CreateFrame("Button", nil, ui.pChild)
    row:SetHeight(TOGETHER_H)
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints()
    row.hl:SetColorTexture(1, 0.82, 0, 0.08)
    row.hl:Hide()
    row.when = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.when:SetPoint("LEFT", 4, 0)
    row.when:SetWidth(120)
    row.when:SetJustifyH("LEFT")
    row.place = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.place:SetPoint("LEFT", 128, 0)
    row.place:SetWidth(200)
    row.place:SetJustifyH("LEFT")
    row.place:SetWordWrap(false)
    row.did = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.did:SetPoint("LEFT", 334, 0)
    row.did:SetTextColor(0.75, 0.72, 0.66)
    row.level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.level:SetPoint("RIGHT", -6, 0)
    row:SetScript("OnEnter", function(self)
        self.hl:Show()
        if self.run then
            ns.Parties:ShowRunCard(self, self.run.e, self.run.t)
        elseif self.group then
            ns.Parties:ShowCard(self, self.group.e)
        end
    end)
    row:SetScript("OnLeave", function(self)
        self.hl:Hide()
        ns.Parties:HideCard()
    end)
    row:SetScript("OnClick", function(self)
        ns.Parties:HideCard()
        ClosePerson()
        local at = self.run or self.group
        ns.Screens:SetMode("map")
        ns.Map:JumpTo(at.t, at.c, at.x, at.y)
    end)
    ui.pRows[n] = row
    return row
end

function SocialScreen:ShowPerson(guid)
    local p = model and Social.Person(model, guid)
    if not p then return end
    if not ui.shade then CreatePerson() end
    local m = p.member
    ns.Parties:SetStack(ui.pFace, { members = { { m = m } } })
    ui.pName:SetText(ClassText(m[5], Name(m[2])))
    local who = ("Level %s %s %s"):format(m[6] or "?", ns.Parties.RaceName(m[3]), ns.ClassName(m[5]))
    if m[7] then who = who .. ("   |cff40ff40<%s>|r"):format(m[7]) end
    ui.pWho:SetText(who)
    local first = p.first
    local met = ("First met %s, in %s."):format(Day(first.t), first.run and first.run.name or ZoneName(first.zone))
    if p.firstLevel and p.myFirstLevel then
        met = met .. (" They were level %d, you were %d."):format(p.firstLevel, p.myFirstLevel)
    end
    local last = p.together[#p.together].group
    if #p.together > 1 then met = met .. (" Last seen %s."):format(Day(last.t)) end
    ui.pMet:SetText(met)

    local values = {
        groups = { Commas(p.groups), p.groups == 1 and "met once" or nil },
        seconds = { Duration(p.seconds) },
        runs = { Commas(p.runs) },
        kills = { Commas(p.kills) },
        deaths = { Commas(p.deaths), "in your groups" },
        dings = { Commas(p.dings + p.myDings), ("theirs %d, yours %d"):format(p.dings, p.myDings) },
    }
    for k, spec in ipairs(PERSON_TILES) do
        local v = values[spec[1]]
        ui.pTiles[k].value:SetText(v[1])
        ui.pTiles[k].sub:SetText(v[2] or "")
    end

    -- Notes: what made them stand out, only what the journey shows.
    local notes = {}
    local itemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    for _, gift in ipairs(p.gifts) do
        local name, link = itemInfo(gift.item or gift.itemID)
        notes[#notes + 1] = ("%s you %s, %s."):format(gift.how == "mail" and "Sent" or "Traded",
            link or ("[" .. (name or "an item") .. "]"), Day(gift.t))
    end
    if #p.killedMe > 0 then
        local spells = {}
        for _, k in ipairs(p.killedMe) do
            if k.spell and not spells[k.spell] then
                spells[k.spell] = true
                spells[#spells + 1] = k.spell
            end
        end
        notes[#notes + 1] = ("%sKilled you %s|r%s."):format(RED, Plural(#p.killedMe, "time"),
            #spells > 0 and (", with " .. table.concat(spells, ", ")) or "")
    end
    if #p.quests > 0 then
        local titles = {}
        for _, q in ipairs(p.quests) do titles[#titles + 1] = GOLD .. (q.title or "a quest") .. "|r" end
        notes[#notes + 1] = ("With you for %s: %s."):format(Plural(#p.quests, "quest"), List(titles))
    end
    if #p.rares > 0 then
        local names = {}
        for _, r in ipairs(p.rares) do names[#names + 1] = "|cffc0c0c0" .. (r.name or "a rare") .. "|r" end
        notes[#notes + 1] = ("Killed %s together."):format(List(names))
    end
    local higher = p.firstLevel and p.myFirstLevel and p.firstLevel - p.myFirstLevel
    if higher and higher >= Social.HIGHER then
        notes[#notes + 1] = ("%d levels above you when you met."):format(higher)
    end
    ui.pNotes:SetText(table.concat(notes, "\n"))

    local top = 176 + (#notes > 0 and ui.pNotes:GetStringHeight() + 12 or 0)
    ui.pListTitle:ClearAllPoints()
    ui.pListTitle:SetPoint("TOPLEFT", 18, -top)
    ui.pLine:ClearAllPoints()
    ui.pLine:SetPoint("TOPLEFT", 16, -top - 18)
    ui.pLine:SetPoint("TOPRIGHT", -16, -top - 18)
    ui.pScroll:SetPoint("TOPLEFT", 14, -top - 22)

    -- Newest first, as Lately.
    local y = 0
    for n = 1, #p.together do
        local x = p.together[#p.together - n + 1]
        local g, run = x.group, x.run
        local row = TogetherRow(n)
        row.group, row.run = g, run
        row.when:SetText(("%s, %s"):format(ShortDay(g.t), date("%H:%M", g.t)))
        row.place:SetText(run and (GOLD .. run.name .. "|r") or ZoneName(g.zone))
        local did = ("%s, %s"):format(Duration(g.duration), Plural(g.kills, "kill"))
        if run and #run.blues > 0 then did = did .. ", " .. Plural(#run.blues, "blue") end
        local quests = QuestsDone(g)
        if quests then did = did .. ", " .. (quests:gsub("^with you for ", "")) end
        row.did:SetText(did)
        local level = x.from and tostring(x.from) or "?"
        if x.to and x.from and x.to > x.from then level = ("%d |cffffd100>|r %d"):format(x.from, x.to) end
        row.level:SetText("level " .. level)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("RIGHT", ui.pChild, "RIGHT")
        row:Show()
        y = y + TOGETHER_H
    end
    for n = #p.together + 1, #ui.pRows do ui.pRows[n]:Hide() end
    ui.pChild:SetHeight(math.max(1, y))
    ui.pScroll:SetVerticalScroll(0)
    ui.shade:Show()
end

-- The screen ---------------------------------------------------------------------

local function Layout()
    local width = view:GetWidth() - 2 * PAD
    ui.summary:ClearAllPoints()
    ui.summary:SetPoint("TOPLEFT", PAD, -TOP)
    ui.summary:SetSize(width, SUMMARY_H)
    LayoutSummary()
    local below = TOP + SUMMARY_H + GAP
    local left = (width - GAP) * LATELY_SHARE
    ui.lately:ClearAllPoints()
    ui.lately:SetPoint("TOPLEFT", PAD, -below)
    ui.lately:SetPoint("BOTTOMLEFT", PAD, PAD)
    ui.lately:SetWidth(left)
    ui.instances:ClearAllPoints()
    ui.instances:SetPoint("TOPLEFT", PAD + left + GAP, -below)
    ui.instances:SetPoint("BOTTOMRIGHT", -PAD, PAD)
end

function SocialScreen:Redraw()
    if not (view and view:IsVisible()) then return end
    Model()
    local from, to = ns.Range.from, ns.Range.to
    if followT ~= math.huge then to = math.min(to or followT, followT) end
    local w = Social.Window(model, from, to, seen)
    ui.waiting = false
    FillSummary(w, from, to)
    FillLately(w)
    FillInstances(Social.Instances(model, followT ~= math.huge and followT or nil))
end

local function CreateView(frames)
    view = CreateFrame("Frame", nil, frames.window)
    view:SetPoint("TOPLEFT", frames.canvas)
    view:SetPoint("BOTTOMLEFT", frames.canvas)
    view:SetPoint("TOPRIGHT", frames.panel)
    view:SetFrameLevel(frames.canvas:GetFrameLevel() + 60)
    view:EnableMouse(true)
    view:Hide()
    viewEdges = CreateFrame("Frame", nil, frames.window, "BackdropTemplate")
    viewEdges:SetPoint("TOPLEFT", view, -4, 4)
    viewEdges:SetPoint("BOTTOMRIGHT", view, 4, -4)
    viewEdges:SetFrameLevel(view:GetFrameLevel() + 30)
    viewEdges:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
    viewEdges:SetBackdropBorderColor(0.6, 0.6, 0.6)
    viewEdges:Hide()
    local bg = view:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetAtlas("UI-Character-Info-General-BG")

    CreateSummary()
    CreateLately()
    CreateInstances()

    -- Showing reads when the screen was last looked at, for the new marks;
    -- hiding it (another mode, or the window closed) counts as having
    -- looked, so the next visit marks only what came after.
    view:SetScript("OnShow", function()
        local key = SeenKey()
        ns.db.socialSeen = ns.db.socialSeen or {}
        seen = key and ns.db.socialSeen[key] or nil
        ns.SafeShow(SocialScreen.Redraw, SocialScreen)
    end)
    view:SetScript("OnHide", function()
        local key = SeenKey()
        if key then
            ns.db.socialSeen = ns.db.socialSeen or {}
            ns.db.socialSeen[key] = ns.Now()
        end
        ns.Parties:HideCard()
    end)
    view:SetScript("OnSizeChanged", function()
        ns.SafeShow(function()
            Layout()
            SocialScreen:Redraw()
        end)
    end)
    -- A gift's item name can come a moment after it was asked for.
    view:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    view:SetScript("OnEvent", function()
        if ui.waiting then ns.SafeShow(SocialScreen.Redraw, SocialScreen) end
    end)
end

function SocialScreen:Show(frames)
    if not view then CreateView(frames) end
    viewEdges:Show()
    Layout()
    if view:IsShown() then self:Redraw() else view:Show() end
end

function SocialScreen:Hide()
    if not view then return end
    view:Hide()
    viewEdges:Hide()
    ns.Parties:HideCard()
    GameTooltip_Hide()
end

-- The replay moves its moment every frame; drawing a few times a second is
-- enough, and the last moment is always drawn.
local FOLLOW_SECONDS = 0.25
local followAt, followPending = 0, false
function SocialScreen:Follow(t)
    followT = t or math.huge
    if followPending then return end
    local wait = followAt + FOLLOW_SECONDS - GetTime()
    if wait <= 0 then
        followAt = GetTime()
        return self:Redraw()
    end
    followPending = true
    C_Timer.After(wait, function()
        followPending = false
        followAt = GetTime()
        ns.SafeShow(SocialScreen.Redraw, SocialScreen)
    end)
end

function SocialScreen:Rebuild()
    dirty = true
    self:Redraw()
end

ns.Screens:Add("social", "Social", SocialScreen)
