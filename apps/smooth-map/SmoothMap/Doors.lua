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
-- On hover, the levels it is for in the colour the quest log would give
-- them (only there, not under the icon: Jordan's word), from DungeonFacts.lua,
-- kept by the instance's map, so that they need no new Smooth Map Assets; how many of its
-- bosses the character saw die in the copy they are in or left not long ago
-- (Runs.lua; the bosses themselves are on its map, by Jordan's choice). A
-- click opens its map where the assets have a picture of it (DungeonView.lua),
-- else goes to look at it from close by; a Shift-click opens it in Dungeon
-- Journal or AtlasLoot, where one is there (BossPage.lua).

local Doors = {}
ns.Doors = Doors

local FROM_FAR = 24             -- picture units a screen pixel covers, from which on none show
local CLOSE = 0.8               -- icons nearer than so many of their widths are one
local LOOK = 1.2                -- how close a click goes, in frame units a picture unit

local parent, ToCanvas
local doors, buttons = {}, {}
local sized                     -- how large they were when last put together, and with what: { perPixel, icon size }

-- How much of its square the game's sign fills, by which: drawn larger by that, so that what is seen is as large as the flight
-- masters' and the stops' (Icons.lua).
local FILL = { dungeon = 0.68, raid = 0.72 }

local GOLD = { 1, 0.82, 0 }

-- What it is and for whom: "Dungeon, levels 24-32", "Raid, 40 players, level 60".
local function Says(d)
    local range = d.low and ns.Icons.Range(d.low, d.high)
    if d.raid then return ("Raid, %d players"):format(d.many) .. (range and (", level%s %s"):format(d.low == d.high and "" or "s", range) or "") end
    if range then return ("Dungeon, level%s %s"):format(d.low == d.high and "" or "s", range) end
    return ("Dungeon, from about level %d"):format(d.many)
end

local function Tip(self)
    ns.Tip():SetOwner(self, "ANCHOR_RIGHT")
    local alone = #self.here == 1 and self.here[1]
    for i, d in ipairs(self.here) do
        if i == 1 then ns.Tip():SetText(d.name) else ns.Tip():AddLine(d.name) end
        -- (in the colour of the middle of its levels for the character, as the quest log has them)
        local r, g, b = 1, 1, 1
        if d.low then r, g, b = ns.Icons.Colour(math.floor((d.low + (d.high or d.low)) / 2 + 0.5), UnitLevel("player") or 1) end
        ns.Tip():AddLine(Says(d), r, g, b)
    end
    -- (how many bosses this character saw die, in the copy they are in or left not long ago: Runs.lua)
    local run = alone and ns.Runs:Of(alone.map)
    local down, of = ns.Progress:Count(run, alone and ns.DUNGEON_FACTS[alone.map])
    if run and down > 0 then ns.Tip():AddLine(("%d of %d bosses killed"):format(down, of), unpack(GOLD)) end
    local inside = alone and ns.DungeonView:Has(alone.map)
    ns.Tip():AddLine(inside and "Click to see inside" or "Click to look closer", 0.6, 0.6, 0.6)
    local other = alone and ns.BossPage:Which()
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
        if x then doors[#doors + 1] = { name = name, raid = d[3] == "Raid", x = x, y = y, many = d[7], low = low, high = high, map = d[1], english = d[2] } end
    end
    self.doors, self.buttons = doors, buttons       -- (for the test)
end

-- Puts together those that would lie on one another: each joins the first one near enough. seen: how large what is seen of one is.
local function Join(seen)
    local n = 0
    local size = seen / FILL.dungeon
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
        local drawn = seen / (raid and FILL.raid or FILL.dungeon)
        button:SetSize(drawn, drawn)
        if button.raid ~= raid then
            button.raid = raid
            button.art:SetAtlas(raid and "Raid" or "Dungeon")
            button.over:SetAtlas(raid and "Raid" or "Dungeon")
        end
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
    -- (while zooming in steps too small to be seen; again whenever their size is chosen anew)
    if show and (not sized or math.abs(sized[1] / perPixel - 1) > 0.02 or sized[2] ~= ns.db.iconSize) then
        sized = sized or {}
        sized[1], sized[2] = perPixel, ns.db.iconSize
        Join(ns.Icons.Seen(perPixel, "place"))
    end
    for i = 1, buttons.n or 0 do
        local b = buttons[i]
        local seen = show and b.x > x1 and b.x < x2 and b.y > y1 and b.y < y2 and not ns.Icons.Fogged(b.x, b.y) or false
        if b.seen ~= seen then
            b.seen = seen
            b:SetShown(seen)
        end
        if seen then b:SetPoint("CENTER", parent, "TOPLEFT", ToCanvas(b.x, b.y)) end
    end
end
