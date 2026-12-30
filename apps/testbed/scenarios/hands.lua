-- seconds: 50
-- unstopped
-- Everything of Smooth Map's that says something when it is pointed at (--addon for it and its assets): on the map, its bar, the hour strip,
-- every page of the settings, the window's edges and what is new: pointed at it does so, and afterwards nothing stays. And the
-- pages, the hours and the link of what is new clicked by hand.
local P = {}
local function Bad(frame) frame.GetWidth = function() error("its owner has it otherwise") end end
return function(Drive, World)
    World.Stand(0, -8850, 640, 1.6)
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local canvas, db = SmoothMapCanvas, SmoothMapDB
    local map, bar, settings = canvas.map, canvas.bar, canvas.settings
    local wrong, n, tips = {}, 0, 0
    local function Wrong(...) wrong[#wrong + 1] = (...):format(select(2, ...)) end
    local function Tipped() return GameTooltip:IsVisible() and GameTooltip:NumLines() > 0 end
    local function Point(top, where)
        local list = {}
        local function Look(f)
            if not f:IsVisible() then return end
            if f:HasScript("OnEnter") and f:GetScript("OnEnter") then list[#list + 1] = f end
            for _, c in ipairs({ f:GetChildren() }) do Look(c) end
        end
        Look(top)
        for _, f in ipairs(list) do
            n = n + 1
            GameTooltip:Hide()
            f:GetScript("OnEnter")(f, true)
            if Tipped() then tips = tips + 1 end
            local leave = f:GetScript("OnLeave")
            if leave then leave(f, true) end
            if Tipped() then Wrong("%s: the tip of %s stays", where, f:GetDebugName()) end
        end
        return #list
    end
    for _, at in ipairs({ { 38900, 14700, 0.3 }, { 21000, 17000, 0.4 }, { 26000, 13000, 0.06 } }) do
        map:Look(at[1], at[2], at[3])
        Drive.Wait(0.5)
        Point(canvas, "the map")
    end
    assert(tips > 6, "only " .. tips .. " things on the map say anything")
    P.before = tips
    Point(bar.frame, "the bar")
    assert(tips - P.before >= 3, "the bar's buttons say nothing")
    Point(WorldMapFrame.BorderFrame, "the window")
    -- The hours by their words.
    bar.time:Click()
    Drive.Wait(0.2)
    Point(bar.day, "the hours")
    P.hours = {}
    for _, f in ipairs({ bar.day:GetChildren() }) do
        if f:IsObjectType("Button") and f ~= bar.day.server then
            f:Click()
            Drive.Wait(0.05)
            assert(db.time == "hour", "a word of the hours does nothing")
            P.hours[#P.hours + 1] = db.hour
        end
    end
    Testbed.Say("note", "hours by their words:", table.concat(P.hours, ", "))
    assert(#P.hours >= 3, "no words for the hours")
    bar.time:Click()
    -- The settings' pages by their entries.
    bar.cog:Click()
    Drive.Wait(0.3)
    for _, name in ipairs({ "Opening the map", "Following me", "Moving the map", "What it shows", "Light and weather" }) do
        local entry = Drive.Find(name)
        entry:Click()
        Drive.Wait(0.1)
        assert(entry.on:IsShown(), name .. " doesn't come up")
        P.before = tips
        local all = Point(settings.panel, name)
        Testbed.Say("note", name .. ":", all, "to point at,", tips - P.before, "tips")
        assert(tips - P.before >= 5, name .. ": too few of them say anything")
    end
    settings.panel.CloseButton:Click()
    -- What is new, and its link.
    Drive.Slash("/sm changes")
    Drive.Wait(0.4)
    local w = SmoothMapWhatsNew
    P.before = tips
    Point(w, "what is new")
    assert(tips > P.before, "the credit says nothing")
    Drive.Find("Made by Hotdoghands. Enjoying it? patreon.com/Hotdoghands"):Click()
    Drive.Wait(0.3)
    local dialog
    for i = 1, 4 do local d = _G["StaticPopup" .. i] if d and d:IsVisible() then dialog = d end end
    assert(dialog, "no link to copy")
    local box = dialog.GetEditBox and dialog:GetEditBox() or dialog.editBox
    assert(box and box:GetText():find("patreon.com/Hotdoghands", 1, true), "the link isn't in it")
    assert(dialog:GetFrameStrata() == "FULLSCREEN_DIALOG", "it lies under the window")
    dialog:Hide()
    Drive.Wait(0.2)
    assert(dialog:GetFrameStrata() == "DIALOG", "the game's box is left as it isn't")
    w:Hide()
    -- What /sm report says of a mark that can't be placed: whose it is.
    map:Look(38900, 14700, 0.3)
    local mark = CreateFrame("Frame", "SomebodysMark", WorldMapFrame:GetCanvas())
    Bad(mark)
    mark:SetFrameLevel(3000)
    mark:SetSize(12, 12)
    mark:CreateTexture():SetTexture("Interface\\AddOns\\Somebody\\mark")
    mark:SetPoint("CENTER", WorldMapFrame:GetCanvas(), "TOPLEFT", 200, -200)
    Drive.Wait(1)
    P.said = ""
    hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", function(_, text) P.said = P.said .. text .. " " end)
    Drive.Slash("/sm report")
    assert(P.said:find("SomebodysMark", 1, true), "the report doesn't name it: " .. P.said)
    Testbed.Say("note", P.said:match("Left where.*"))
    mark:Hide()
    Testbed.Say("note", n, "pointed at,", tips, "tips")
    for _, what in ipairs(wrong) do Testbed.Say("off", what) end
    assert(#wrong == 0, #wrong .. " wrong")
end
