-- seconds: 60
-- unstopped
-- Smooth Map's settings (--addon for it and its assets): opened, nothing changes; every tick, dot and slider on every page does
-- something, and Defaults puts it all back; the window's own cross closes it; and in a small map it is no larger than that.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local db, settings = SmoothMapDB, SmoothMapCanvas.settings
    local function Copy()
        local c = {}
        for k, v in pairs(db) do if type(v) ~= "table" and k ~= "bench" then c[k] = v end end
        return c
    end
    local function Change(from)
        for k, v in pairs(from) do if db[k] ~= v then return k end end
        return nil
    end
    db.hour = 21.3
    local first = Copy()
    settings:Toggle()
    Drive.Wait(0.3)
    local panel = settings.panel
    assert(panel:IsVisible(), "it doesn't open")
    assert(not Change(first), "opening it changes " .. tostring(Change(first)))
    local top = panel:GetFrameLevel()
    for _, part in ipairs({ "NineSlice", "PortraitContainer", "TitleContainer", "CloseButton" }) do assert(panel[part]:GetFrameLevel() > top + 10, part .. " is under it") end
    -- Nothing on the map is over it, whatever level another addon gives its marks.
    local mark = CreateFrame("Frame", nil, WorldMapFrame:GetCanvas())
    mark:SetFrameLevel(9900)
    local ORDER = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
    local function Over(frame, what)
        local own, depth = ORDER[what:GetFrameStrata()], what:GetFrameLevel()
        for _, child in ipairs({ frame:GetChildren() }) do
            if child ~= what and child:IsVisible() then
                local at = ORDER[child:GetFrameStrata()]
                if at > own or at == own and child:GetFrameLevel() > depth then return child end
                local more = Over(child, what)
                if more then return more end
            end
        end
    end
    -- (as a part of the map's window it lay under other addons' icons in the game, whatever its layer: a window by itself)
    local within = panel
    while within do
        assert(within ~= WorldMapFrame, "it is a part of the map's window")
        within = within:GetParent()
    end
    local high = Over(WorldMapFrame, panel)
    assert(not high, "over it is " .. (high and high:GetDebugName() or ""))
    local seen = { ticks = 0, sliders = 0 }
    local function Try(frame)
        if not frame:IsVisible() then return end
        local kind = frame:GetObjectType()
        if kind == "CheckButton" and frame:IsEnabled() then
            local before, on = Copy(), frame:GetChecked()
            frame:Click()
            Drive.Wait(0.05)
            assert(Change(before) or on and frame:GetWidth() < 18, ("a tick does nothing: %s, %s, %.1f"):format(tostring(on), tostring(frame:GetChecked()), frame:GetWidth()))      -- (a dot that is on already)
            seen.ticks = seen.ticks + 1
        elseif kind == "Slider" then
            local before = Copy()
            local low, high = frame:GetMinMaxValues()
            frame:SetValue(frame:GetValue() > (low + high) / 2 and low or high)
            assert(Change(before), "a slider does nothing")
            seen.sliders = seen.sliders + 1
        end
        for _, child in ipairs({ frame:GetChildren() }) do Try(child) end
    end
    for n = 1, panel.pages do
        panel.Turn(n)
        Drive.Wait(0.1)
        Try(panel)
    end
    Testbed.Say("note", seen.ticks .. " ticks", seen.sliders .. " sliders")
    assert(seen.ticks == 57 and seen.sliders == 19, "not all of them are there")       -- (57 with "The dungeon's map inside", #378)
    Drive.Wait(1)
    Drive.Find("Defaults"):Click()
    Drive.Wait(0.3)
    for k, v in pairs({ opens = "me", follow = "off", pad = true, wait = 30, leash = 15, pace = 5, ahead = 0, gears = false, wheel = "pointer", step = 4, glide = 5, find = 4, close = 0, water = 1, time = "server", hero = false, glow = true,
        iconSize = 1, arrowSize = 1, iconsFrom = 0, doorLevels = true, doorBosses = true, declutter = true, folkModern = false, folk_vendor = false, folk_rare = false }) do
        assert(db[k] == v, "Defaults leaves " .. k .. " at " .. tostring(db[k]))
    end
    panel.CloseButton:Click()
    Drive.Wait(0.1)
    assert(not panel:IsShown(), "its cross doesn't close it")
    settings:Toggle()
    local over = settings.on
    local function Fits(w, h)
        local s = panel:GetEffectiveScale() / over:GetEffectiveScale()
        return panel:GetHeight() * s <= h and panel:GetWidth() * s <= w
    end
    assert(Fits(over:GetSize()), "it is larger than the map")
    -- (the lowest the window can be made)
    over:ClearAllPoints()
    over:SetPoint("TOPLEFT", SmoothMapCanvas)
    over:SetSize(500, 270)
    Drive.Wait(0.2)
    assert(Fits(500, 270), "in the smallest window it is cut off")
    over:SetAllPoints(SmoothMapCanvas)
    panel.Turn(2)
end
