-- seconds: 75
-- unstopped
-- What is chosen in Smooth Map's settings shows on the map (--addon for it and its assets, --part 1 for what is drawn and 2 for the rest; `settings` sees that it is kept): each
-- tick and strength takes something off the picture and puts it back, `close` and `find` go as near as they say, and with "All the
-- time" chosen while the map is open it goes to the character at once.
-- (by a function of its own: the simulator loses a local of whoever sets a field of a frame)
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -8850, 640, 1.6)       -- (by Stormwind's gate: near the harbour, a dungeon, flight masters, and a town)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas, db = SmoothMapCanvas, SmoothMapDB
    local map = canvas.map
    Set("IsMouseOver", function() return false end)
    db.time, db.hour, db.mist, db.clouds, db.water = "hour", 23, 1, 1, 1
    local first = {}
    for k, v in pairs(db) do if type(v) ~= "table" then first[k] = v end end
    -- All that is drawn, as one number: how much each picture lets through, by its size.
    local function Sum()
        local sum, n = 0, 0
        local function Look(f, alpha)
            if not f:IsVisible() then return end
            alpha = alpha * f:GetAlpha()
            for _, r in ipairs({ f:GetRegions() }) do
                if r:IsVisible() and r:IsObjectType("Texture") then
                    local red, green, blue = r:GetVertexColor()
                    sum = sum + alpha * r:GetAlpha() * (0.2 + red + green + blue)
                    n = n + 1
                elseif r:IsVisible() then
                    sum, n = sum + alpha, n + 1
                end
            end
            for _, c in ipairs({ f:GetChildren() }) do Look(c, alpha) end
        end
        Look(canvas, 1)
        return sum, n
    end
    -- What it is as it stands, and how much it stirs by itself.
    local function Rest()
        local low, high = math.huge, -math.huge
        for _ = 1, 5 do
            local s = Sum()
            low, high = math.min(low, s), math.max(high, s)
            Drive.Wait(0.12)
        end
        return low, high
    end
    local wrong = {}
    local function Try(key, off, x, y, zoom, wait)
        map:Look(x, y, zoom)
        map:Refresh()
        Drive.Wait(wait or 1)
        local low, high = Rest()
        db[key] = off
        map:Refresh()
        Drive.Wait(0.8)
        local low2, high2 = Rest()
        db[key] = first[key]
        map:Refresh()
        Drive.Wait(wait or 1)
        local low3, high3 = Rest()
        local gone = low2 > high or high2 < low
        local back = high3 >= low - (high - low) - 1 and low3 <= high + (high - low) + 1
        Testbed.Say("note", key, ("%.1f-%.1f, without %.1f-%.1f, again %.1f-%.1f"):format(low, high, low2, high2, low3, high3), gone and "" or "NOTHING GOES", back and "" or "NOT AS IT WAS")
        if not gone then wrong[#wrong + 1] = key end
    end
    local sx, sy = map:Look()
    db.hero = false
    if Testbed.part == 1 then
    -- (what moves by itself is off for the others, or its stirring hides them)
    local function Still(key) for _, k in ipairs({ "water", "mist", "clouds", "lights", "flyers", "fleet" }) do db[k] = k == key and first[k] or not (k == "flyers" or k == "fleet") and 0 end end
    for _, t in ipairs({ { "names", false, 0.12 }, { "towns", false, 0.35 }, { "fleet", false, 0.3 }, { "doors", false, 0.12 }, { "flights", false, 0.12 }, { "flyers", false, 0.3 }, { "water", 0, 0.3 }, { "mist", 0, 0.3 }, { "clouds", 0, 0.1 },
        { "lights", 0, 0.3 }, { "night", 0, 0.3 }, { "slopes", 0, 0.3 } }) do
        Still(t[1])
        if t[1] == "slopes" then db.hour = 18.2 end
        Try(t[1], t[2], sx, sy, t[3], t[1] == "slopes" and 2 or nil)
    end
    db.hour = 12
    Still("whirl")
    Try("whirl", 0, 29300, 15700, 0.1, 3)
    for k, v in pairs(first) do db[k] = v end
    assert(#wrong == 0, "these change nothing: " .. table.concat(wrong, ", "))
    return
    end

    -- How close.
    local function Zoom() return (select(3, map:Look())) end
    local function Again() WorldMapFrame:Hide() Drive.Wait(0.2) Drive.Slash("/sm") Drive.Wait(0.4) return Zoom() end
    db.opens = "me"
    local zooms = {}
    for i, close in ipairs({ 0, 4, 8 }) do db.close = close zooms[i] = Again() end
    Testbed.Say("note", "opens at", zooms[1], zooms[2], zooms[3])
    assert(math.abs(zooms[2] / zooms[1] - 1.316 ^ 4) < 0.05 and (math.abs(zooms[3] / zooms[1] - 1.316 ^ 8) < 0.2 or zooms[3] == 6), "How close to me")
    db.close = 0
    for _, find in ipairs({ 0, 4, 10 }) do
        db.find = find
        map:Look(26000, 9000, 0.05)
        map:FindMe()
        Drive.Wait(2.5)
        local z = Zoom()
        assert(math.abs(z / math.min(6, 0.2 * 1.316 ^ find) - 1) < 0.02, ("Find me at %d goes to %.2f"):format(find, z))
        local x, y = map:Look()
        assert(math.abs(x - sx) < 60 and math.abs(y - sy) < 60, "Find me goes elsewhere")
    end
    -- (never further out than one is)
    db.find = 0
    map:Look(sx + 200, sy, 2)
    map:FindMe()
    Drive.Wait(2)
    assert(math.abs(Zoom() - 2) < 0.01, "Find me goes out to " .. Zoom())

    -- "All the time", chosen in the window with the map elsewhere.
    map:Look(26000, 9000, 0.3)
    canvas.settings:Toggle()
    Drive.Wait(0.3)
    canvas.settings.panel.Turn(2)
    Drive.Wait(0.2)
    Drive.Click(Drive.Find("All the time"))
    Drive.Wait(3)
    local x, y, zoom = map:Look()
    assert(db.follow == "always", "it isn't chosen: " .. tostring(db.follow))
    assert(math.abs(x - sx) * zoom < 60 and math.abs(y - sy) * zoom < 60, ("chosen, and the map stays at %.0f, %.0f"):format(x, y))
    canvas.settings.panel.CloseButton:Click()
    Drive.Wait(0.2)
end
