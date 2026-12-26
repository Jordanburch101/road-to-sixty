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

local Doors = {}
ns.Doors = Doors

local FROM_FAR = 24             -- picture units a screen pixel covers, from which on none show
local CLOSE = 0.8               -- icons nearer than so many of their widths are one
local LOOK = 1.2                -- how close a click goes, in frame units a picture unit

local parent, ToCanvas
local doors, buttons = {}, {}
local sized                     -- how much of the picture a pixel covered when they were last put together

-- How large an icon is on the screen: small from far off, where it would cover the land it is on. least: how small, as a part
-- of large (the game's sign for a dungeon has much air round it).
function Doors.Size(perPixel, large, least)
    return math.max(large * (least or 0.42), math.min(large, large * (2.2 / perPixel) ^ 0.5))
end

local function Tip(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for i, d in ipairs(self.here) do
        if i == 1 then GameTooltip:SetText(d.name) else GameTooltip:AddLine(d.name) end
        GameTooltip:AddLine(d.raid and ("Raid, %d players"):format(d.many) or ("Dungeon, from about level %d"):format(d.many), 1, 1, 1)
    end
    GameTooltip:AddLine("Click to look closer", 0.6, 0.6, 0.6)
    GameTooltip:Show()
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
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnClick", function(self)
        GameTooltip:Hide()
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
        if x then doors[#doors + 1] = { name = name, raid = d[3] == "Raid", x = x, y = y, many = d[7] } end
    end
    self.doors, self.buttons = doors, buttons       -- (for the test)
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
    local show = ns.db.doors and perPixel < FROM_FAR and not Others()
    -- (while zooming in steps too small to be seen)
    if show and math.abs((sized or 0) / perPixel - 1) > 0.02 then
        sized = perPixel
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
