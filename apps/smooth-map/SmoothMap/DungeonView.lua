local _, ns = ...

-- A dungeon's own map (#378): the relief's cut-away picture of it, laid over
-- the map window's map on the game's leather, with its bosses numbered as the
-- game orders them, grey and ticked once this character saw them die in this
-- copy (Runs.lua), a click opening its loot in a panel on the map's other side, with a
-- button to its page (both from Dungeon Journal or AtlasLoot, BossPage.lua),
-- a right-click marking it killed, or not, by hand. Where the
-- character is inside isn't shown: the game doesn't tell. A door's icon with
-- a picture opens it (Doors.lua); inside the dungeon it opens with the map
-- (setting dungeonMaps), unless Dungeon Journal's own overlay on the world map
-- is on (its ForeverDungeonJournalDB.worldMapOverlay, read, never written).
-- The wheel zooms in on the pointer, a drag moves it, Back goes to the world.
--
-- SmoothMapAssets.dungeons[the instance's map] = { file, w, h, tile, across,
--   down, view = { x0, x1, y0, y1, tilt } }: w by h pixels in across by down
--   tiles of tile pixels, row by row from the top left, each file .. "_" .. n
--   (DXT1) with its mask file .. "_mask_" .. n (white, its alpha where the
--   picture is). view is the relief's frame of the picture: east yards across,
--   north leaning back by tilt degrees, as the website's caves.
--
-- SPOTS: each boss by encounter ID: where it stands, as the game's
-- coordinates (X north, Y west, Z up), and its look (a creature display ID),
-- drawn as a round portrait (SetPortraitTextureFromCreatureDisplayID, as Dungeon
-- Journal does) in a ring, dimmed and crossed once defeated as the game's own
-- encounter journal pins are (whose template Forever's client leaves out); a
-- skull in the ring where the game draws no portrait. From the spawn points and
-- models of a classic server's database (CMaNGOS classic-db), which come from
-- the game itself; Sneed rides in his Shredder and has its spot. A boss that
-- stands at one of several places each run has a pin at each, the others
-- (`more`) fainter.

local DungeonView = {}
ns.DungeonView = DungeonView

DungeonView.SPOTS = {
    [36] = {
        [2741] = { -191.7, -453.2, 54.5, 14403 },     -- Rhahk'Zor
        [2742] = { -309.3, -508.9, 57.3, 7125 },      -- Sneed (in Sneed's Shredder, 1269)
        [3676] = { -153.1, -532.1, 49.7, 556 },       -- Miner Johnson
        [2743] = { -178.0, -576.7, 19.3, 7124 },      -- Gilnid
        [2744] = { -64.1, -832.9, 41.2, 7113 },       -- Captain Greenskin
        [2745] = { -22.8, -797.3, 20.4, 2026 },       -- Mr. Smite
        [2746] = { -69.3, -850.1, 16.9, 1305 },       -- Cookie
        [2747] = { -87.4, -819.9, 39.3, 2029 },       -- Edwin VanCleef
    },
    -- (Targorr and Dextren Ward stand at one of several places each run: the others are `more`)
    [34] = {
        [2756] = { 159.6, 1.3, -25.6, 517, more = { { 103.7, 29.5, -26.5 }, { 81.5, -28.9, -26.4 }, { 118.4, 71.5, -34.9 } } },   -- Targorr the Dread
        [2757] = { 142.6, -71.9, -34.9, 825 },        -- Kam Deepfury
        [2758] = { 105.5, -105.8, -35.1, 3250 },      -- Hamhock
        [2759] = { 166.8, 134.8, -33.9, 2149, more = { { 179.0, 95.4, -33.9 }, { 115.4, 123.8, -33.9 } } },     -- Dextren Ward
        [2760] = { 92.0, -134.4, -33.9, 1621 },       -- Bazil Thredd
    },
}

local BAR, PIN, CLOSEST = 30, 38, 4     -- the strip along the top, a boss's icon, how many times its whole size one may zoom in
local SKULL, TICK = "worldquest-icon-boss", "common-icon-checkmark"
local RING, CROSS, MASK = "voicechat-portrait-ring", "Map-MarkedDefeated", 130924       -- (the mask: CharacterFrame's TempPortraitAlphaMask)
local GREY = { 0.55, 0.55, 0.55 }

-- Where a place (the game's X, Y, Z) lies on the picture d, in its pixels from the top left. No game calls (tests/dungeonview_test.lua).
function DungeonView.Spot(d, x, y, z)
    local v = d.view
    local east, north, t = -y, x, math.rad(v.tilt)
    local up = north * math.cos(t) + z * math.sin(t)
    return (east - v.x0) / (v.x1 - v.x0) * d.w, (v.y1 - up) / (v.y1 - v.y0) * d.h
end

-- The scale and offset that show all of a w by h picture in a pw by ph port, in its middle. No game calls.
function DungeonView.Fit(w, h, pw, ph)
    local s = math.min(pw / w, ph / h)
    return s, (pw - w * s) / 2, (ph - h * s) / 2
end

-- An offset that keeps the picture over the port where it is larger, and in its middle where it isn't. No game calls.
function DungeonView.Clamp(o, size, port)
    if size <= port then return (port - size) / 2 end
    return math.max(port - size, math.min(0, o))
end

-- Points { x, y } closer than apart pushed away from each other until none are, a little at a time, so that bosses standing
-- close together (the Deadmines' ship) don't hide one another when the map is zoomed out. No game calls.
function DungeonView.Apart(points, apart)
    for _ = 1, 30 do
        local moved = false
        for i = 1, #points do
            for k = i + 1, #points do
                local a, b = points[i], points[k]
                local dx, dy = b[1] - a[1], b[2] - a[2]
                local far = math.sqrt(dx * dx + dy * dy)
                if far < apart then
                    -- (two on one spot go apart sideways)
                    if far < 0.01 then dx, dy, far = 1, 0, 1 end
                    local push = (apart - far) / 2 + 0.01
                    a[1], a[2] = a[1] - dx / far * push, a[2] - dy / far * push
                    b[1], b[2] = b[1] + dx / far * push, b[2] + dy / far * push
                    moved = true
                end
            end
        end
        if not moved then return end
    end
end

local function Picture(map)
    local all = rawget(_G, "SmoothMapAssets") and SmoothMapAssets.dungeons
    local d = type(all) == "table" and all[map]
    if type(d) == "table" and d.file and d.w and d.view then return d end
end
function DungeonView:Has(map) return Picture(map) ~= nil end

local world, frame, port, content, pins, title, count
local panel, Fill               -- (the loot panel, and what fills it: below)
local shown, d, s, ox, oy, least, drag

local function Lay()
    if not d then return end
    content:SetScale(1)
    content:SetSize(d.w * s, d.h * s)
    ox, oy = DungeonView.Clamp(ox, d.w * s, port:GetWidth()), DungeonView.Clamp(oy, d.h * s, port:GetHeight())
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", port, "TOPLEFT", ox, -oy)
    for _, t in ipairs(content.tiles) do
        t:SetSize(d.tile * s, d.tile * s)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", content, "TOPLEFT", t.c * d.tile * s, -t.r * d.tile * s)
    end
    local at = {}
    for i, pin in ipairs(pins) do if pin.px and pin:IsShown() then at[#at + 1] = { pin.px * s, pin.py * s, pin = pin } end end
    DungeonView.Apart(at, PIN * 0.95)
    for _, a in ipairs(at) do
        a.pin:ClearAllPoints()
        a.pin:SetPoint("CENTER", content, "TOPLEFT", a[1], -a[2])
    end
end

-- Who's down: the pins grey and ticked, and the count.
local function Mark()
    if not shown then return end
    local facts = ns.DUNGEON_FACTS[shown]
    local run = ns.Runs:Of(shown)
    local down, of = ns.Progress:Count(run, facts)
    count:SetText(run and down > 0 and ("%d of %d bosses down"):format(down, of) or ("%d bosses"):format(of))
    for _, pin in ipairs(pins) do
        local dead = run and pin.eid and run.killed[pin.eid]
        pin.dead = dead
        pin.face:SetDesaturated(dead and true or false)
        pin.face:SetVertexColor(unpack(dead and { 0.55, 0.55, 0.55 } or { 1, 1, 1 }))
        pin.cross:SetShown(dead and true or false)
        pin.number:SetTextColor(unpack(dead and GREY or { 1, 0.82, 0 }))
    end
    if panel and panel:IsShown() and panel.pin then Fill(panel.pin) end
end

-- A boss's tooltip is short: its name, whether it is down, what a click does.
local function Tip(pin)
    ns.Tip():SetOwner(pin, "ANCHOR_RIGHT")
    ns.Tip():SetText(("%d. %s"):format(pin.n, pin.name))
    local more = pin.at and pin.at.more
    if more then ns.Tip():AddLine(("Stands at one of %d places each run"):format(#more + 1), 1, 1, 1) end
    if pin.dead then ns.Tip():AddLine("Killed in this run", 0.6, 0.6, 0.6) end
    ns.Tip():AddLine("Click for its loot", 0.6, 0.6, 0.6)
    ns.Tip():AddLine(pin.dead and "Right-click if it isn't dead after all" or "Right-click to mark it killed", 0.6, 0.6, 0.6)
    ns.Tip():Show()
end

-- Its loot is in a panel on one side of the map, as tall as its items need, opened by a click on it (another boss's click turns it to that one, its own
-- closes it): the boss's portrait, name and whether it is down, then each item as the bags show one (the game's tooltip on hover,
-- a modified click as the game's, a Shift-click into chat), from Dungeon Journal or AtlasLoot (BossPage.lua), and a button for
-- each of the two there is that opens the boss there. One the game hasn't loaded yet shows by the other addon's name, and the panel is filled again when it comes.
local PANEL, ROW, FACE = 260, 26, 46
local function Row(n)
    local row = panel.rows[n]
    if row then return row end
    row = CreateFrame("Button", nil, panel)
    row:SetFrameLevel(panel:GetFrameLevel() + 4)
    row:SetHeight(ROW)
    row:SetPoint("LEFT", panel.pad, 0)
    row:SetPoint("RIGHT", -panel.pad, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW - 4, ROW - 4)
    row.icon:SetPoint("LEFT")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT")
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    if C_Texture.GetAtlasInfo("Options_List_Hover") then row:SetHighlightAtlas("Options_List_Hover", "ADD") end
    row:SetScript("OnEnter", function(self)
        ns.Tip():SetOwner(self, "ANCHOR_LEFT")
        if not pcall(ns.Tip().SetItemByID, ns.Tip(), self.id) then ns.Tip():SetText(self.name:GetText()) end
        ns.Tip():Show()
    end)
    row:SetScript("OnLeave", function() ns.Tip():Hide() end)
    row:SetScript("OnClick", function(self)
        local _, link = C_Item.GetItemInfo(self.id)
        if link then pcall(HandleModifiedItemClick, link) end
    end)
    panel.rows[n] = row
    return row
end

function Fill(pin)
    panel.pin = pin
    if pin.at and pin.at[4] and SetPortraitTextureFromCreatureDisplayID and pcall(SetPortraitTextureFromCreatureDisplayID, panel.face, pin.at[4]) then
        panel.face:SetVertexColor(1, 1, 1)
    else
        panel.face:SetAtlas(SKULL)
    end
    panel.face:SetDesaturated(pin.dead and true or false)
    panel.cross:SetShown(pin.dead and true or false)
    panel.name:SetText(pin.name)
    panel.state:SetText(pin.dead and "Killed in this run" or ("Boss %d of %d"):format(pin.n, #ns.DUNGEON_FACTS[shown][3]))
    if not pin.loot then
        pin.loot, pin.called = ns.BossPage:Loot(shown, pin.eid, pin.name, { title:GetText() }, function(got, called)
            pin.loot, pin.called = got, called
            if panel.pin == pin and panel:IsShown() then Fill(pin) end
        end)
    end
    local items = pin.loot or {}
    -- (as tall as its items need, the header over them and the button under them, up to the map's height: past that it scrolls)
    local over, under = ns.Look.TOP + FACE + 18, panel.pad + 34
    local most = math.max(1, math.floor((port:GetHeight() - 16 - over - under - 18) / ROW))
    local room = math.min(most, math.max(#items, 1))
    local high = over + under + room * ROW + ((#items == 0 or #items > room) and 18 or 0)
    if math.abs(panel:GetHeight() - high) > 0.5 then panel:SetHeight(high) end
    if panel.pin ~= panel.was then panel.first, panel.was = 0, panel.pin end
    panel.first = math.max(0, math.min(panel.first or 0, #items - room))
    panel.room, panel.count = room, #items
    local waiting = false
    for _, row in ipairs(panel.rows) do row:Hide() end
    for i = 1, math.min(room, #items - panel.first) do
        local id = items[panel.first + i]
        local row = Row(i)
        row:SetPoint("TOP", panel.head, "BOTTOM", 0, -6 - (i - 1) * ROW)
        row.id = id
        local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(id)
        local theirs = pin.called and pin.called[id]
        if not name then
            waiting = true
            pcall(C_Item.RequestLoadItemDataByID, id)
            name, quality = theirs and theirs[1] or ("Item " .. id), theirs and theirs[2]
        end
        local r, g, b = 0.8, 0.8, 0.8
        local ok, cr, cg, cb = pcall(C_Item.GetItemQualityColor, quality or 1)
        if ok and cr then r, g, b = cr, cg, cb end
        row.icon:SetTexture(icon or 134400)
        row.name:SetText(name)
        row.name:SetTextColor(r, g, b)
        row:Show()
    end
    panel.waiting = waiting
    local other = ns.BossPage:Which()
    if #items == 0 then
        panel.note:SetText(other and "No loot listed for this boss." or "Install Dungeon Journal or AtlasLoot to see its loot here.")
    elseif #items > room then
        panel.note:SetText(("%d to %d of %d: scroll for more"):format(panel.first + 1, math.min(#items, panel.first + room), #items))
    else
        panel.note:SetText("")
    end
    local all = ns.BossPage:All()
    local wide = (PANEL - 2 * panel.pad - (#all - 1) * 4) / math.max(1, #all)
    for i, open in ipairs(panel.opens) do
        local which = all[i]
        open.which = which
        open:SetShown(which ~= nil)
        if which then
            open:ClearAllPoints()
            open:SetWidth(wide)
            open:SetPoint("BOTTOMLEFT", panel.pad + (i - 1) * (wide + 4), panel.pad)
            open:SetText(#all > 1 and which or ("Open in %s"):format(which))
        end
    end
end

-- (the look of every window of ours, Look.lua: the gold frame, the leather, the rod under the header, the game's close button)
local function Panel()
    panel = CreateFrame("Frame", nil, frame)
    panel:SetWidth(PANEL)
    panel:SetFrameLevel(port:GetFrameLevel() + 40)
    panel:EnableMouse(true)
    ns.Look.Leather(panel, "BACKGROUND", 1, { "TOPLEFT", 4, -4 }, { "BOTTOMRIGHT", -4, 4 }, true)
    ns.Look.Frame(panel)
    local pad = ns.Look.PAD
    panel.pad = pad
    panel.rows = {}
    -- (the boss's portrait as its pin has it, larger)
    local head = CreateFrame("Frame", nil, panel)
    head:SetPoint("TOPLEFT", pad, -ns.Look.TOP - 4)
    head:SetPoint("TOPRIGHT", -pad, -ns.Look.TOP - 4)
    head:SetHeight(FACE + 8)
    panel.head = head
    panel.face = ns.Soft(head:CreateTexture(nil, "ARTWORK"))
    panel.face:SetSize(FACE * 0.78, FACE * 0.78)
    panel.face:SetPoint("TOPLEFT", FACE * 0.11, -FACE * 0.11)
    local mask = head:CreateMaskTexture()
    mask:SetAllPoints(panel.face)
    mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    panel.face:AddMaskTexture(mask)
    local ring = ns.Soft(head:CreateTexture(nil, "OVERLAY"))
    ring:SetSize(FACE, FACE)
    ring:SetPoint("TOPLEFT")
    if C_Texture.GetAtlasInfo(RING) then ring:SetAtlas(RING) else ring:Hide() end
    panel.cross = head:CreateTexture(nil, "OVERLAY", nil, 2)
    panel.cross:SetSize(FACE * 0.5, FACE * 0.5)
    panel.cross:SetPoint("BOTTOMRIGHT", ring, "BOTTOMRIGHT", 3, -3)
    if C_Texture.GetAtlasInfo(CROSS) then panel.cross:SetAtlas(CROSS) end
    panel.name = head:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    panel.name:SetPoint("TOPLEFT", ring, "TOPRIGHT", 8, -6)
    panel.name:SetPoint("RIGHT")
    panel.name:SetJustifyH("LEFT")
    panel.state = head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.state:SetPoint("TOPLEFT", panel.name, "BOTTOMLEFT", 0, -4)
    ns.Look.Title(panel, "Loot")
    ns.Look.Rod(head, PANEL - 8, "ARTWORK"):SetPoint("CENTER", head, "BOTTOM", 0, -3)
    ns.Look.Close(panel, function() panel:Hide() end)
    panel.note = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.note:SetPoint("BOTTOMLEFT", pad + 2, pad + 30)
    panel.note:SetPoint("BOTTOMRIGHT", -pad - 2, pad + 30)
    panel.note:SetJustifyH("LEFT")
    -- (a button for each addon there is to open the boss in: one is the whole width, two share it; Opens lays them out)
    panel.opens = {}
    for i = 1, 2 do
        local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        open:SetHeight(22)
        open:SetScript("OnClick", function(self)
            if panel.pin then ns.BossPage:Open(shown, panel.pin.name, { title:GetText() }, self.which) end
        end)
        panel.opens[i] = open
    end
    panel:SetScript("OnSizeChanged", function(self) if self == panel and self:IsShown() and self.pin then Fill(self.pin) end end)
    -- (the wheel scrolls the list here, not the map under it)
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(self, delta)
        if not (self == panel and panel.pin and panel.count and panel.count > panel.room) then return end
        panel.first = (panel.first or 0) - delta * 3
        Fill(panel.pin)
    end)
    ns.Look.Over(panel)
    panel:Hide()
    return panel
end


-- A boss clicked: its loot shown, or put away where it was this boss's already. The panel lies on the side the boss isn't, so
-- that it never covers the one it is about.
local function Choose(pin)
    if not panel then Panel() end
    if panel:IsShown() and panel.pin == pin then return panel:Hide() end
    local x = pin:GetCenter()
    local side = x and x > port:GetLeft() + port:GetWidth() / 2 and "LEFT" or "RIGHT"
    panel:ClearAllPoints()
    panel:SetPoint("TOP" .. side, port, "TOP" .. side, side == "LEFT" and 8 or -8, -8)
    panel:Show()
    Fill(pin)
end

local function Pin(n)
    local pin = pins[n]
    if pin then return pin end
    pin = CreateFrame("Button", nil, port)
    pin:SetSize(PIN, PIN)
    pin.face = ns.Soft(pin:CreateTexture(nil, "ARTWORK"))
    pin.face:SetPoint("CENTER")
    pin.face:SetSize(PIN * 0.78, PIN * 0.78)
    local mask = pin:CreateMaskTexture()
    mask:SetAllPoints(pin.face)
    mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    pin.face:AddMaskTexture(mask)
    pin.ring = ns.Soft(pin:CreateTexture(nil, "OVERLAY"))
    pin.ring:SetAllPoints()
    if C_Texture.GetAtlasInfo(RING) then pin.ring:SetAtlas(RING) else pin.ring:Hide() end
    pin.cross = pin:CreateTexture(nil, "OVERLAY", nil, 2)
    pin.cross:SetSize(PIN * 0.55, PIN * 0.55)
    pin.cross:SetPoint("BOTTOMRIGHT", 3, -3)
    if C_Texture.GetAtlasInfo(CROSS) then pin.cross:SetAtlas(CROSS) elseif C_Texture.GetAtlasInfo(TICK) then pin.cross:SetAtlas(TICK) end
    pin.cross:Hide()
    pin:SetHighlightAtlas(RING, "ADD")
    pin:SetFrameLevel(port:GetFrameLevel() + 10)
    pin:Show()
    pin.number = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    pin.number:SetPoint("LEFT", pin, "RIGHT", -2, 0)
    pin.number:SetShadowColor(0, 0, 0, 1)
    pin.number:SetShadowOffset(1, -1)
    pin:SetScript("OnEnter", Tip)
    pin:SetScript("OnLeave", function() ns.Tip():Hide() end)
    pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pin:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ns.Runs:Toggle(shown, self.eid)
            return Tip(self)
        end
        ns.Tip():Hide()
        Choose(self)
    end)
    pins[n] = pin
    return pin
end

local function Zoom(at, by)
    local x, y = ns.Cursor()
    local scale = port:GetEffectiveScale()
    local px, py = x / scale - port:GetLeft(), port:GetTop() - y / scale
    if at == "middle" then px, py = port:GetWidth() / 2, port:GetHeight() / 2 end
    local was = s
    s = math.max(least, math.min(least * CLOSEST, s * by))
    ox, oy = px - (px - ox) * s / was, py - (py - oy) * s / was
    Lay()
end

local function Make()
    frame = CreateFrame("Frame", "SmoothMapDungeon", UIParent)
    ns.Window.Float(frame, world)
    frame:SetAllPoints(world.ScrollContainer)
    frame:EnableMouse(true)
    frame:Hide()
    -- (the look every window of ours shares, Look.lua: the leather, a dark strip for the header, the rod under it; the map window
    -- round it is the frame)
    ns.Look.Leather(frame, "BACKGROUND", 1)
    local strip = frame:CreateTexture(nil, "ARTWORK")
    strip:SetPoint("TOPLEFT")
    strip:SetPoint("TOPRIGHT")
    strip:SetHeight(BAR)
    strip:SetColorTexture(0, 0, 0, 0.55)
    local rod = ns.Look.Rod(frame, 100)
    rod:SetPoint("LEFT", frame, "TOPLEFT", -3, -BAR)
    rod:SetPoint("RIGHT", frame, "TOPRIGHT", 3, -BAR)
    local back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    back:SetSize(110, 22)
    back:SetPoint("TOPLEFT", 6, -3)
    back:SetText("Back to the map")
    back:SetScript("OnClick", function() DungeonView:Close() end)
    title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -7)
    count = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    count:SetPoint("TOPRIGHT", -12, -9)
    port = CreateFrame("Frame", nil, frame)
    port:SetPoint("TOPLEFT", 0, -BAR)
    port:SetPoint("BOTTOMRIGHT")
    port:SetClipsChildren(true)
    content = CreateFrame("Frame", nil, port)
    content.tiles = {}
    pins = {}
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta) Zoom("pointer", 1.25 ^ delta) end)
    frame:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local x, y = ns.Cursor()
        drag = { x = x, y = y, ox = ox, oy = oy }
    end)
    frame:SetScript("OnMouseUp", function() drag = nil end)
    frame:SetScript("OnUpdate", function()
        if not drag then return end
        local x, y = ns.Cursor()
        local scale = port:GetEffectiveScale()
        ox, oy = drag.ox + (x - drag.x) / scale, drag.oy - (y - drag.y) / scale
        Lay()
    end)
    frame:SetScript("OnSizeChanged", function()
        if not d then return end
        least = DungeonView.Fit(d.w, d.h, port:GetWidth(), port:GetHeight())
        s = math.max(least, math.min(least * CLOSEST, s or least))
        Lay()
        if panel and panel:IsShown() and panel.pin then Fill(panel.pin) end      -- (its height is capped by the map's)
    end)
    frame:SetScript("OnHide", function() drag = nil ns.Tip():Hide() end)
    table.insert(ns.Runs.told, Mark)
    local items = CreateFrame("Frame", nil, frame)
    items:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    items:SetScript("OnEvent", function()
        if panel and panel:IsShown() and panel.waiting then ns.Part("boss loot", Fill, panel.pin) end
    end)
end

-- Its name in the client's language: inside, the instance's; outside, the map's where the client gives that (not the zone one
-- is in, as for a map it doesn't know); else the assets' doors' English.
local function Name(map)
    if ns.Runs:Inside() == map then
        local here = GetInstanceInfo()
        if type(here) == "string" and here ~= "" and not (issecretvalue and issecretvalue(here)) then return here end
    end
    local name = GetRealZoneText(map)
    if name and name ~= "" and name ~= GetRealZoneText() then return name end
    for _, door in ipairs(SmoothMapAssets.doors or {}) do if door[1] == map then return door[2] end end
    return "Dungeon"
end

-- The map of the dungeon on map, if there is a picture of it. Gives whether it opened.
function DungeonView:Open(map)
    local picture = Picture(map)
    if not (picture and world) then return false end
    if not frame then Make() end
    if panel then panel:Hide() end
    shown, d = map, picture
    for _, t in ipairs(content.tiles) do t:Hide() end
    for n = 0, d.across * d.down - 1 do
        local t = content.tiles[n + 1]
        if not t then
            t = ns.Soft(content:CreateTexture(nil, "ARTWORK"))
            t.mask = ns.Soft(content:CreateMaskTexture())
            t.mask:SetAllPoints(t)
            t:AddMaskTexture(t.mask)
            content.tiles[n + 1] = t
        end
        t.r, t.c = math.floor(n / d.across), n % d.across
        t:SetTexture(("%s_%d"):format(d.file, n))
        t.mask:SetTexture(("%s_mask_%d"):format(d.file, n), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        t:Show()
    end
    local facts = ns.DUNGEON_FACTS[map]
    title:SetText(Name(map))
    for _, pin in ipairs(pins) do pin:Hide() end
    local spots = self.SPOTS[map] or {}
    for n, boss in ipairs(facts and facts[3] or {}) do
        local eid = facts[4][n]
        local at = spots[eid]
        local pin = Pin(n)
        if pin.eid ~= eid then pin.loot = nil end
        pin.n, pin.name, pin.eid, pin.at = n, boss, eid, at
        pin.number:SetText(n)
        -- (where the game draws no portrait, as without the call, a skull)
        if not (at and at[4] and SetPortraitTextureFromCreatureDisplayID and pcall(SetPortraitTextureFromCreatureDisplayID, pin.face, at[4])) then
            pin.face:SetAtlas(SKULL)
        end
        if at then pin.px, pin.py = self.Spot(d, at[1], at[2], at[3]) else pin.px = nil end
        pin:SetShown(at ~= nil)
        pin:SetAlpha(1)
    end
    -- (where else one may stand: the same boss, fainter)
    local k = #(facts and facts[3] or {})
    for n, boss in ipairs(facts and facts[3] or {}) do
        local eid = facts[4][n]
        local at = spots[eid]
        for _, other in ipairs(at and at.more or {}) do
            k = k + 1
            local pin = Pin(k)
            if pin.eid ~= eid then pin.loot = nil end
            pin.n, pin.name, pin.eid, pin.at = n, boss, eid, at
            pin.number:SetText(n)
            if not (at[4] and SetPortraitTextureFromCreatureDisplayID and pcall(SetPortraitTextureFromCreatureDisplayID, pin.face, at[4])) then
                pin.face:SetAtlas(SKULL)
            end
            pin.px, pin.py = self.Spot(d, other[1], other[2], other[3])
            pin:SetAlpha(0.6)
            pin:Show()
        end
    end
    frame:Show()
    least, ox, oy = self.Fit(d.w, d.h, port:GetWidth(), port:GetHeight())
    s = least
    Lay()
    Mark()
    return true
end

function DungeonView:Close()
    if frame then frame:Hide() end
    shown = nil
end
function DungeonView:Shown() return shown end

-- Inside a dungeon with a picture, its map opens with the window, when it is wanted and Dungeon Journal's overlay isn't on.
local function Theirs()
    local db = rawget(_G, "ForeverDungeonJournalDB")
    return type(db) == "table" and db.worldMapOverlay == true and rawget(_G, "ForeverDungeonJournal_NS") ~= nil
end
local function Inside()
    if not (world and world:IsShown()) then return end
    local map = ns.Runs:Inside()
    if map and ns.db.dungeonMaps and not Theirs() and DungeonView:Has(map) then
        if shown ~= map then DungeonView:Open(map) end
    elseif shown and not map and frame and frame:IsShown() and frame.inside then
        DungeonView:Close()
    end
    if frame then frame.inside = map ~= nil and shown == map end
end

function DungeonView:Create(on)
    world = on
    world:HookScript("OnShow", function() ns.Part("dungeon map", Inside) end)
    world:HookScript("OnHide", function() DungeonView:Close() end)
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    events:SetScript("OnEvent", function() ns.Part("dungeon map", Inside) end)
end
