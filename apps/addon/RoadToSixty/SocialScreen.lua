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
local ui = { asked = {}, waiting = {} }  -- asked and waiting: items whose names were asked for (ItemName)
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
-- again while the character plays, at most every REBUILD_SECONDS. Not while
-- a replay plays: it shows a moment before what was just recorded, as the
-- Stats screen does (#103).
local function Model()
    local journey = ns.view
    if model and builtFor == journey then
        if followT ~= math.huge then return model end
        if not dirty and (not Social.Changed(model, journey) or GetTime() - builtAt < REBUILD_SECONDS) then
            return model
        end
    end
    -- The character's own names, for the deaths by its own hand saved before
    -- 1.21 under its name: "First Last" on Forever, and the first name alone.
    local entry = ns.Roster:ViewEntry()
    local full = entry and entry.name or (journey == ns.char and UnitName("player")) or nil
    local names = { full, full and full:match("^(%S+)") }
    if journey == ns.char then names[#names + 1] = UnitName("player") end
    model = Social.Build(journey, names)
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
    { "runs", "dungeon and raid runs" },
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

-- Lists ----------------------------------------------------------------------------

-- Lately and Instances can hold thousands of rows on a long journey (all
-- time), so each is a list that makes frames only for the rows in view
-- and fills them again as it scrolls, as History does: an item is { kind,
-- h (its height), ... }, and each kind has a make (a new frame) and a fill.

local function Render(list)
    local scroll, items, tops = list.scroll, list.items, list.tops
    local top, bottom = scroll:GetVerticalScroll(), scroll:GetVerticalScroll() + scroll:GetHeight()
    -- The first item that ends below the top of the view.
    local lo, hi = 1, #items + 1
    while lo < hi do
        local mid = math.floor((lo + hi) / 2)
        if tops[mid] + items[mid].h <= top then lo = mid + 1 else hi = mid end
    end
    local used = {}
    for i = lo, #items do
        if tops[i] >= bottom then break end
        local item = items[i]
        local pool = list.pools[item.kind]
        local n = (used[item.kind] or 0) + 1
        used[item.kind] = n
        local f = pool[n]
        if not f then
            f = list.make[item.kind]()
            pool[n] = f
        end
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", list.child, "TOPLEFT", 0, -tops[i])
        f:SetPoint("RIGHT", list.child, "RIGHT")
        f:SetHeight(item.h)
        list.fill[item.kind](f, item)
        f:Show()
    end
    for kind, pool in pairs(list.pools) do
        for n = (used[kind] or 0) + 1, #pool do pool[n]:Hide() end
    end
end

local function CreateList(parent, top, kinds)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -top)
    scroll:SetPoint("BOTTOMRIGHT", -28, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    local list = { scroll = scroll, child = child, items = {}, tops = {}, pools = {}, make = {}, fill = {} }
    for kind, spec in pairs(kinds) do
        list.pools[kind], list.make[kind], list.fill[kind] = {}, function() return spec.make(child) end, spec.fill
    end
    scroll:SetScript("OnSizeChanged", function(_, w)
        child:SetWidth(w)
        ns.SafeShow(Render, list)
    end)
    scroll:HookScript("OnVerticalScroll", function() ns.SafeShow(Render, list) end)
    return list
end

-- Puts items in the list, keeping the place scrolled to when keep is set.
local function SetItems(list, items, keep)
    local y = 0
    list.items, list.tops = items, {}
    for i, item in ipairs(items) do
        list.tops[i] = y
        y = y + item.h
    end
    list.child:SetHeight(math.max(1, y))
    if not keep then list.scroll:SetVerticalScroll(0) end
    Render(list)
end

-- A day or section heading.
local function MakeHeader(parent)
    local h = CreateFrame("Frame", nil, parent)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("BOTTOMLEFT", 4, 5)
    h.right = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.right:SetPoint("BOTTOMRIGHT", -4, 6)
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetColorTexture(0.4, 0.35, 0.25, 0.6)
    h.line:SetHeight(1)
    h.line:SetPoint("BOTTOMLEFT", 0, 1)
    h.line:SetPoint("BOTTOMRIGHT", 0, 1)
    return h
end

local function FillHeader(h, item)
    h.text:SetFontObject(item.font or "GameFontNormal")
    h.text:SetText(item.text)
    h.right:SetText(item.right or "")
end

local function MakeShort(parent)
    local s = CreateFrame("Frame", nil, parent)
    s.text = s:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    s.text:SetPoint("LEFT", 44, 0)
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

-- A run's card on hover, when its "out" event has the summary the card is
-- made from; a run left without one has none.
local function ShowRunCard(owner, run, side)
    if run and run.e then ns.Parties:ShowRunCard(owner, run.e, run.t, side) end
end

-- An item's link for a tooltip: the gift's own item string when it is one,
-- else its item ID. A friend's journey can hold anything, so the tooltip
-- is asked in a pcall.
local function ShowItemTooltip(owner, gift)
    GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
    if pcall(GameTooltip.SetHyperlink, GameTooltip, gift.item or ("item:" .. gift.itemID)) then
        GameTooltip:Show()
    else
        GameTooltip_Hide()
    end
end

-- Lately --------------------------------------------------------------------------

-- A row of Lately: an icon or a portrait on the left, two lines of text,
-- and on the right tags, the blues looted and the party.
local function MakeRow(parent)
    local row = CreateFrame("Button", nil, parent)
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
    for k = 1, MAX_BLUES do row.blues[k] = ns.Screens.IconButton(row, 20) end
    row.tags = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row:SetScript("OnEnter", function(self)
        self.hl:Show()
        ns.Parties:Spread(self.party, true)
        if self.run then
            ShowRunCard(self, self.run, "left")
        elseif self.group then
            ns.Parties:ShowCard(self, self.group.e, "left")
        elseif self.gift then
            ShowItemTooltip(self, self.gift)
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
    return row
end

local function ItemIcon(link)
    local info = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    local ok, _, _, _, _, icon = pcall(info, link)
    return ok and icon or 134400
end

-- An item's name and quality, asked in a pcall (a friend's journey can
-- hold anything). The client may not have the name yet: the item is then
-- waited for, once, and the screen drawn again when it comes
-- (GET_ITEM_INFO_RECEIVED, CreateView).
local function ItemName(itemID)
    local itemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local ok, name, link, quality = pcall(itemInfo, itemID)
    if not ok then return nil end
    if not name and not ui.asked[itemID] then
        ui.asked[itemID] = true
        ui.waiting[itemID] = true
    end
    return name, link, quality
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

-- A level as saved, or "?" for one that isn't a level.
local function Level(l)
    return type(l) == "number" and l >= 1 and l <= 100 and ("%d"):format(l) or "?"
end

local function FillRow(row, item)
    local r = item.row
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
        if #run.dings > 0 then sub = sub .. (", you reached %s"):format(Level(run.dings[#run.dings].level)) end
        if run.deaths > 0 then sub = sub .. ", " .. Plural(run.deaths, "death") end
        -- The group's quests and rares while inside, not the hours around the run.
        local inside = { quests = {}, rares = {} }
        for _, q in ipairs(run.group.quests) do
            if q.t >= run.t and q.t <= run.finish then inside.quests[#inside.quests + 1] = q end
        end
        for _, x in ipairs(run.group.rares) do
            if x.t >= run.t and x.t <= run.finish then inside.rares[#inside.rares + 1] = x end
        end
        if #inside.quests > 0 then sub = sub .. ", " .. Plural(#inside.quests, "quest") end
        local rares = RaresKilled(inside)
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
        row.title:SetText(("%s, level %s, grouped with you"):format(ClassText(m[5], Name(m[2])), Level(m[6])))
        local sub = ("%s: %s in %s, when you were %s"):format(ZoneName(g.zone),
            Plural(g.kills, "kill"), Duration(g.duration), Level(g.level))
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
            first.runs[1] and first.runs[1].name or ZoneName(first.zone)))
    elseif r.kind == "killed" then
        local k = r.kill
        row.at = k
        row.icon:SetAtlas("DungeonSkull")
        row.icon:SetVertexColor(1, 0.3, 0.25)
        row.icon:SetSize(20, 20)
        row.icon:Show()
        row.title:SetText("Killed by " .. (k.class and ClassText(k.class, Name(k.killer)) or Name(k.killer)))
        local sub = k.spell or "a melee blow"
        if k.level then sub = sub .. (", level %s"):format(Level(k.level)) end
        row.sub:SetText(sub)
    elseif r.kind == "gift" then
        local gift = r.gift
        row.gift, row.at = gift, gift
        local name, _, quality = ItemName(gift.itemID)
        ns.Screens.SetIcon(row.item, ItemIcon(gift.itemID), quality)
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

local function FillShort(s, item)
    s.text:SetText(("and %s of a few minutes"):format(Plural(item.count, "short group")))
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
    ui.latelyList = CreateList(box, 40, {
        header = { make = MakeHeader, fill = FillHeader },
        short = { make = MakeShort, fill = FillShort },
        row = { make = MakeRow, fill = FillRow },
    })
end

local function FillLately(w, keep)
    local rows = w.rows
    local earlier = #rows == 0 and w.earlier
    local items = {}
    local count, fresh = 0, 0
    if earlier then
        items[1] = { kind = "header", h = HEADER_H + 4, font = "GameFontHighlight",
            text = #earlier > 0 and "Nothing with other people in this stretch. Before it:" or "Nothing with other people yet." }
        rows = earlier
    end
    local day
    for _, r in ipairs(rows) do
        local d = Day(r.t)
        if d ~= day then
            day = d
            items[#items + 1] = { kind = "header", h = HEADER_H, text = d }
        end
        if r.kind == "short" then
            items[#items + 1] = { kind = "short", h = SHORT_H, count = r.count }
        else
            items[#items + 1] = { kind = "row", h = ROW_H, row = r }
            count = count + 1
            if r.new then fresh = fresh + 1 end
        end
    end
    SetItems(ui.latelyList, items, keep)
    ui.latelyCount:SetText(not earlier and count > 0 and Plural(count, "moment") or "")
    ui.latelyHint:SetShown(count > 0)
    ui.latelyNew:SetText(fresh > 0 and ("%s since you last looked, %s"):format(GREEN .. fresh .. " new|r", Day(seen)) or "")
end

-- Instances -----------------------------------------------------------------------

local SECTIONS = {
    dungeon = { "Dungeons", "run" },
    raid = { "Raids", "run" },
    pvp = { "Battlegrounds", "match", "matches" },
}

-- A run's row, as Lately's: the kind's icon, the name in gold over a line
-- of numbers, and on the right the blues looted and the party. Hovering
-- shows the run's card, a click on a face that player's card, anywhere
-- else the map at the run.
local KIND_ICONS = {
    dungeon = { atlas = "Dungeon" },
    raid = { atlas = "Raid" },
    pvp = { file = "Interface\\Icons\\INV_BannerPVP_02" },
}

local function MakeInstanceRow(parent)
    local row = CreateFrame("Button", nil, parent)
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
        ShowRunCard(self, self.run, "left")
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

local function Count(n) return type(n) == "number" and n > 0 and n < math.huge and n or nil end

-- What a run did, in a line: a dungeon's or raid's length, kills, xp,
-- deaths and the level reached, a battleground's honor and score.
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
    if #run.dings > 0 then parts[#parts + 1] = GOLD .. ("reached %s"):format(Level(run.dings[#run.dings].level)) .. "|r" end
    return table.concat(parts, "  ·  ")
end

local function FillInstanceRow(row, item)
    local run, kind = item.run, item.section
    row.run = run
    local icon = KIND_ICONS[kind]
    if icon.atlas then row.icon:SetAtlas(icon.atlas) else row.icon:SetTexture(icon.file) end
    row.stripe:SetShown(item.even)
    local title = run.name
    if kind == "pvp" then title = title .. Result(run.pvp) end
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
    for b = 1, MAX_BLUES do
        local button, blue = row.blues[b], run.blues[b]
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
    row.title:ClearAllPoints()
    row.title:SetPoint("TOPLEFT", 36, -5)
    row.sub:ClearAllPoints()
    row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
    if right then
        row.title:SetPoint("RIGHT", right, "LEFT", -10, 0)
        row.sub:SetPoint("RIGHT", right, "LEFT", -10, 0)
    else
        row.title:SetPoint("RIGHT", -8, 0)
        row.sub:SetPoint("RIGHT", -8, 0)
    end
end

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
    ui.instancesList = CreateList(box, 40, {
        header = { make = MakeHeader, fill = FillHeader },
        run = { make = MakeInstanceRow, fill = FillInstanceRow },
    })
    ui.instancesEmpty = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    ui.instancesEmpty:SetPoint("TOPLEFT", 16, -50)
    ui.instancesEmpty:SetText("No dungeons, raids or battlegrounds yet.")
end

local function FillInstances(sections, keep)
    local items = {}
    for _, section in ipairs(sections) do
        local spec = SECTIONS[section.kind]
        items[#items + 1] = { kind = "header", h = SECTION_H, text = spec[1],
            right = Plural(#section.runs, spec[2], spec[3]) }
        for k, run in ipairs(section.runs) do
            items[#items + 1] = { kind = "run", h = INSTANCE_H, run = run, section = section.kind, even = k % 2 == 0 }
        end
    end
    SetItems(ui.instancesList, items, keep)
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
    { "groups", "Groups" }, { "seconds", "Together" }, { "runs", "Runs" },
    { "kills", "Kills" }, { "deaths", "Deaths" }, { "dings", "Level ups" },
}

local function ClosePerson()
    if ui.shade then ui.shade:Hide() end
end

local function CreatePerson()
    local shade = CreateFrame("Button", nil, view)
    shade:SetAllPoints()
    -- Above the window's own strata (HIGH), whose list rows the lists'
    -- scroll frames lift above any level given here, and below the party
    -- cards (TOOLTIP) its rows show on hover.
    shade:SetFrameStrata("DIALOG")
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
    -- The tooltip ground lets what is under it show through; the card is
    -- read on its own, so it gets a solid one inside its edge.
    local ground = card:CreateTexture(nil, "BACKGROUND", nil, -8)
    ground:SetPoint("TOPLEFT", 3, -3)
    ground:SetPoint("BOTTOMRIGHT", -3, 3)
    ground:SetColorTexture(0.05, 0.04, 0.03, 1)
    card:EnableMouse(true)          -- a click on the card is not one on the shade
    -- Escape closes the card only, not the map window under it (in
    -- UISpecialFrames). Every other key goes on to the game. Keeping a key
    -- from the game is not allowed in combat, so the card takes the
    -- keyboard only out of combat (ShowPerson) and lets it go when combat
    -- starts; Escape then closes the window as well.
    card:SetScript("OnKeyDown", function(self, key)
        if key ~= "ESCAPE" or InCombatLockdown() then return end
        self:SetPropagateKeyboardInput(false)
        ClosePerson()
    end)
    card:RegisterEvent("PLAYER_REGEN_DISABLED")
    card:SetScript("OnEvent", function(self) pcall(self.EnableKeyboard, self, false) end)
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
        if self.run and self.run.e then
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
    if InCombatLockdown() then
        pcall(ui.card.EnableKeyboard, ui.card, false)
    else
        ui.card:EnableKeyboard(true)
        ui.card:SetPropagateKeyboardInput(true)
    end
    local m = p.member
    ns.Parties:SetStack(ui.pFace, { members = { { m = m } } })
    ui.pName:SetText(ClassText(m[5], Name(m[2])))
    local who = ("Level %s %s %s"):format(Level(m[6]), ns.Parties.RaceName(m[3]), ns.ClassName(m[5]))
    if m[7] then who = who .. ("   |cff40ff40<%s>|r"):format(m[7]) end
    ui.pWho:SetText(who)
    local first = p.first
    local met = ("First met %s, in %s."):format(Day(first.t), first.runs[1] and first.runs[1].name or ZoneName(first.zone))
    if p.firstLevel and p.myFirstLevel then
        met = met .. (" They were level %s, you were %s."):format(Level(p.firstLevel), Level(p.myFirstLevel))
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
    for _, gift in ipairs(p.gifts) do
        local name, link = ItemName(gift.itemID)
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
    if higher and higher >= Social.HIGHER and p.firstLevel <= 100 then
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
        local g, runs = x.group, x.runs
        local run = runs[1]
        local row = TogetherRow(n)
        row.group, row.run = g, run
        row.when:SetText(("%s, %s"):format(ShortDay(g.t), date("%H:%M", g.t)))
        -- A group that ran several dungeons names them all, the blues of each counted.
        local names, blues = {}, 0
        for _, r in ipairs(runs) do
            names[#names + 1] = GOLD .. r.name .. "|r"
            blues = blues + #r.blues
        end
        row.place:SetText(#names > 0 and List(names) or ZoneName(g.zone))
        local did = ("%s, %s"):format(Duration(g.duration), Plural(g.kills, "kill"))
        if blues > 0 then did = did .. ", " .. Plural(blues, "blue") end
        local quests = QuestsDone(g)
        if quests then did = did .. ", " .. (quests:gsub("^with you for ", "")) end
        row.did:SetText(did)
        local level = Level(x.from)
        if x.to and x.from and x.to > x.from then level = ("%s |cffffd100>|r %s"):format(Level(x.from), Level(x.to)) end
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
    -- Range.lua leaves an end open as 0 or math.huge.
    local from, to = ns.Range.from, ns.Range.to
    if from and from <= 0 then from = nil end
    if to and to >= math.huge then to = nil end
    if followT ~= math.huge then to = math.min(to or followT, followT) end
    local w = Social.Window(model, from, to, seen)
    FillSummary(w, from, to)
    -- The lists keep their place while the same journey and range only move
    -- on (the replay, the journey growing); anything else starts at the top.
    local key = tostring(ns.view) .. "|" .. ns.Range:Key()
    local keep = key == ui.listsKey
    ui.listsKey = key
    FillLately(w, keep)
    FillInstances(Social.Instances(model, followT ~= math.huge and followT or nil), keep)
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
        ClosePerson()
    end)
    view:SetScript("OnSizeChanged", function()
        ns.SafeShow(function()
            Layout()
            SocialScreen:Redraw()
        end)
    end)
    -- A gift's item name can come a moment after it was asked for; only
    -- the items waited for draw the screen again, each once.
    view:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    view:SetScript("OnEvent", function(_, _, itemID)
        if itemID and ui.waiting[itemID] then
            ui.waiting[itemID] = nil
            ns.SafeShow(SocialScreen.Redraw, SocialScreen)
        end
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
    -- A player's card belongs to the journey it was opened on.
    if builtFor ~= ns.view then ClosePerson() end
    self:Redraw()
end

ns.Screens:Add("social", "Social", SocialScreen)
