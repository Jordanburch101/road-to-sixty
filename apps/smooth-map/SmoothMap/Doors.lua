local _, ns = ...

-- The entrances of the dungeons and raids: an icon at each, the game's own,
-- which says on hover what is there and for whom; a click goes to look at it
-- from close by. From far off, those that would lie on one another are one
-- icon that names them all, as in Blackrock Mountain.
--
-- SmoothMapAssets.doors[n] = { the instance's map, its name, "Dungeon" or
--   "Raid", the continent, x and y in the world, the level it is for, or for
--   a raid how many it takes, and in Blackrock Mountain the height }
--   (the assets' doors.py)
--
-- The game has pins for them too, but on Forever no journal to take them
-- from. Leatrix Maps shows its own: with those on, ours stay away.
--
-- Under each, the levels it is for in the colour the quest log would give
-- them (setting doorLevels), and on hover its bosses (doorBosses): both from
-- DungeonFacts.lua, kept by the instance's map, so that they need no new
-- Smooth Map Assets.
-- Bosses seen dying in a copy the character is in, or left not long ago,
-- are grey there (Runs.lua). A Shift-click opens it in Dungeon Journal or
-- AtlasLoot, where one is there (BossPage.lua).

local Doors = {}
ns.Doors = Doors

local FROM_FAR = 24             -- picture units a screen pixel covers, from which on none show
local CLOSE = 0.8               -- icons nearer than so many of their widths are one
local LOOK = 1.2                -- how close a click goes, in frame units a picture unit

local parent, ToCanvas
local doors, buttons = {}, {}
local sized                     -- how large they were when last put together, and with what: { perPixel, icon size, levels shown }

Doors.Size = ns.Icons.Size      -- (the boats' stops and the flight masters' are sized so too)

local GOLD, PALE, GREY = { 1, 0.82, 0 }, { 0.9, 0.85, 0.75 }, { 0.5, 0.5, 0.5 }

-- What it is and for whom: "Dungeon, levels 24-32", "Raid, 40 players, level 60".
local function Says(d)
    local range = d.low and ns.Icons.Range(d.low, d.high)
    if d.raid then return ("Raid, %d players"):format(d.many) .. (range and (", level%s %s"):format(d.low == d.high and "" or "s", range) or "") end
    if range then return ("Dungeon, level%s %s"):format(d.low == d.high and "" or "s", range) end
    return ("Dungeon, from about level %d"):format(d.many)
end

local function Tip(self)
    ns.Tip():SetOwner(self, "ANCHOR_RIGHT")
    -- (the bosses of one alone: of all in Blackrock Mountain together they would be far too many)
    local alone = #self.here == 1 and ns.db.doorBosses
    for i, d in ipairs(self.here) do
        if i == 1 then ns.Tip():SetText(d.name) else ns.Tip():AddLine(d.name) end
        ns.Tip():AddLine(Says(d), 1, 1, 1)
        if alone and d.bosses and #d.bosses > 0 then
            -- (those this character saw die, in the copy they are in or left not long ago, grey and ticked: Runs.lua)
            local run = ns.Runs:Of(d.map)
            local down, of = ns.Progress:Count(run, ns.DUNGEON_FACTS[d.map])
            ns.Tip():AddLine(" ")
            ns.Tip():AddLine(run and down > 0 and ("Bosses (%d of %d down)"):format(down, of) or "Bosses", unpack(GOLD))
            for n, boss in ipairs(d.bosses) do
                if run and run.killed[d.eids[n]] then
                    ns.Tip():AddLine(("|A:common-icon-checkmark:12:12|a %s"):format(boss), unpack(GREY))
                else
                    ns.Tip():AddLine(("%d. %s"):format(n, boss), unpack(PALE))
                end
            end
        end
    end
    if not (#self.here == 1 and ns.DungeonView:Has(self.here[1].map)) then
        ns.Tip():AddLine((#self.here > 1 and ns.db.doorBosses) and "Click to look closer, and to see their bosses" or "Click to look closer", 0.6, 0.6, 0.6)
    end
    local inside = #self.here == 1 and ns.DungeonView:Has(self.here[1].map)
    if inside then ns.Tip():AddLine("Click to see inside", 0.6, 0.6, 0.6) end
    local other = #self.here == 1 and ns.BossPage:Which()
    if other then ns.Tip():AddLine(("Shift-click to open it in %s"):format(other), 0.6, 0.6, 0.6) end
    ns.Tip():Show()
end

local function Button(n)
    local button = buttons[n]
    if button then return button end
    button = CreateFrame("Button", nil, parent)
    button.here = {}            -- (what is there)
    button.art, button.over = button:CreateTexture(nil, "ARTWORK"), button:CreateTexture(nil, "HIGHLIGHT")
    button.art:SetAllPoints()
    button.over:SetAllPoints()
    button.over:SetBlendMode("ADD")
    button.over:SetAlpha(0.35)
    -- (under it, the levels it is for)
    button.levels = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.levels:SetPoint("TOP", button, "BOTTOM", 0, 4)
    button.levels:SetShadowColor(0, 0, 0, 1)
    button.levels:SetShadowOffset(1, -1)
    button:SetScript("OnEnter", Tip)
    button:SetScript("OnLeave", function() ns.Tip():Hide() end)
    button:SetScript("OnClick", function(self)
        ns.Tip():Hide()
        local d = #self.here == 1 and self.here[1]
        if d and IsShiftKeyDown() and ns.BossPage:Open(d.map, nil, { d.name, d.english }) then return end
        if d and ns.DungeonView:Open(d.map) then return end
        ns.Map:GoTo(self.x, self.y, LOOK)
    end)
    buttons[n] = button
    return button
end

-- toCanvas gives where on parent a place of the picture is.
function Doors:Create(over, toCanvas)
    parent, ToCanvas = over, toCanvas
    for _, d in ipairs(SmoothMapAssets.doors or {}) do
        -- (on the floor inside, also while the hill over it is whole: it would slip away from under the pointer as that opens)
        local x, y = ns.Relief:ToPicture(d[4], d[5], d[6], ns.Places:Under(d[4], d[5], d[6], d[8]) or d[8])
        -- (in the client's language, where it has one)
        local name = GetRealZoneText(d[1])
        if not name or name == "" or name == GetRealZoneText() then name = d[2] end
        local facts = ns.DUNGEON_FACTS[d[1]]
        local low, high = facts and facts[1] > 0 and facts[1] or nil, facts and facts[2] or nil
        if x then doors[#doors + 1] = { name = name, raid = d[3] == "Raid", x = x, y = y, many = d[7], low = low, high = high, map = d[1], english = d[2], bosses = facts and facts[3], eids = facts and facts[4] } end
    end
    self.doors, self.buttons = doors, buttons       -- (for the test)
end

-- The levels under one: from the lowest of what is there to the highest, in the colour of their middle for the character.
local function Levels(button, size)
    local low, high
    for _, d in ipairs(button.here) do
        if d.low then low, high = math.min(low or 99, d.low), math.max(high or 0, d.high or d.low) end
    end
    local range = ns.db.doorLevels and ns.Icons.Range(low, high)
    button.levels:SetText(range or "")
    if range then
        button.levels:SetTextColor(ns.Icons.Colour(math.floor((low + high) / 2 + 0.5), UnitLevel("player") or 1))
        -- (as large as suits the icon, but never so small it can't be read)
        local font, _, flags = button.levels:GetFont()
        if font then button.levels:SetFont(font, math.max(9, math.min(13, size * 0.3)), flags) end
    end
end

-- Puts together those that would lie on one another: each joins the first one near enough.
local function Join(size)
    local n = 0
    local near = size * CLOSE / ns.Map:Zoom()
    for _, button in ipairs(buttons) do wipe(button.here) end
    for _, d in ipairs(doors) do
        local at
        for i = 1, n do
            local first = buttons[i].here[1]
            if math.abs(first.x - d.x) < near and math.abs(first.y - d.y) < near then at = buttons[i] break end
        end
        if not at then
            n = n + 1
            at = Button(n)
        end
        at.here[#at.here + 1] = d
    end
    for i = 1, n do
        local button = buttons[i]
        local x, y, raid = 0, 0, true
        for _, d in ipairs(button.here) do x, y, raid = x + d.x / #button.here, y + d.y / #button.here, raid and d.raid end
        button.x, button.y = x, y
        button:SetSize(size, size)
        if button.raid ~= raid then
            button.raid = raid
            button.art:SetAtlas(raid and "Raid" or "Dungeon")
            button.over:SetAtlas(raid and "Raid" or "Dungeon")
        end
        Levels(button, size)
    end
    for i = n + 1, #buttons do buttons[i].seen = false buttons[i]:Hide() end
    buttons.n = n
end

-- Whether Leatrix Maps, where it is loaded, puts them on the map itself.
local function Others()
    local set = C_AddOns.IsAddOnLoaded("Leatrix_Maps") and LeaMapsDB
    return type(set) == "table" and set.ShowPointsOfInterest == "On" and set.ShowDungeonIcons == "On"
end

-- What is on the map now, for the names to keep out of its way: tell(x, y, size) of each.
function Doors:Icons(tell)
    for i = 1, buttons.n or 0 do
        local b = buttons[i]
        if b.seen then tell(b.x, b.y, b:GetWidth()) end
    end
end

function Doors:Update(x1, y1, x2, y2, perPixel)
    local show = ns.db.doors and ns.Icons.Shown(FROM_FAR, perPixel) and not Others()
    -- (while zooming in steps too small to be seen; again whenever their size or the levels under them are chosen anew, or the
    -- character's level changes their colour)
    if show and (not sized or math.abs(sized[1] / perPixel - 1) > 0.02 or sized[2] ~= ns.db.iconSize or sized[3] ~= ns.db.doorLevels
        or sized[4] ~= UnitLevel("player")) then
        sized = sized or {}
        sized[1], sized[2], sized[3], sized[4] = perPixel, ns.db.iconSize, ns.db.doorLevels, UnitLevel("player")
        Join(Doors.Size(perPixel, 40, 0.55))
    end
    for i = 1, buttons.n or 0 do
        local b = buttons[i]
        local seen = show and b.x > x1 and b.x < x2 and b.y > y1 and b.y < y2 or false
        if b.seen ~= seen then
            b.seen = seen
            b:SetShown(seen)
        end
        if seen then b:SetPoint("CENTER", parent, "TOPLEFT", ToCanvas(b.x, b.y)) end
    end
end
