-- The player's hands, for scenarios: a cursor, clicks, drags and the wheel,
-- each given to the frame that would get it. A scenario runs a step at a
-- time between the client's own frames, so animations and timers go on.
local Drive = {}
Testbed.Drive = Drive

-- While a scenario runs the mouse is its own; once it has ended it is the player's again, in a window (testbed.ts open).
local cursor, down = { 0, 0 }, {}
local driving = true
local RealCursor, RealDown = GetCursorPosition, IsMouseButtonDown
function GetCursorPosition()
    if driving then return cursor[1], cursor[2] end
    return RealCursor()
end
function IsMouseButtonDown(button)
    if driving then return down[button or "LeftButton"] == true end
    return RealDown(button)
end

function Drive.Wait(seconds)
    local till = GetTime() + seconds
    repeat coroutine.yield() until GetTime() >= till
end

-- To a place in a frame: u, v from its left and top, 0 to 1.
function Drive.Move(frame, u, v)
    local s = frame:GetEffectiveScale()
    cursor[1] = (frame:GetLeft() + frame:GetWidth() * (u or 0.5)) * s
    cursor[2] = (frame:GetTop() - frame:GetHeight() * (v or 0.5)) * s
    coroutine.yield()
end

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
-- The frame on top under the cursor that takes this: by the wheel, or the mouse.
local function Under(wheel)
    local best, most
    local f = EnumerateFrames()
    while f do
        if f:IsVisible() and (wheel and f:IsMouseWheelEnabled() or not wheel and f:IsMouseClickEnabled()) and f:GetLeft() then
            local s = f:GetEffectiveScale()
            local x, y = cursor[1] / s, cursor[2] / s
            if x >= f:GetLeft() and x <= f:GetRight() and y >= f:GetBottom() and y <= f:GetTop() then
                local rank = (STRATA[f:GetFrameStrata()] or 0) * 100000 + f:GetFrameLevel()
                if not most or rank >= most then best, most = f, rank end
            end
        end
        f = EnumerateFrames(f)
    end
    return best
end
-- Calls the addon as a click or a key does. The simulator stops a frame's handler after 200 ms, by its own guess at the
-- client's limit and in a Lua slower than the client's: what is called from here isn't stopped, but said if it was slow.
local SLOW = 200
local function Act(what, fn, ...)
    local from = debugprofilestop()
    Testbed.hardware = true
    local ok = xpcall(fn, geterrorhandler(), ...)
    Testbed.hardware = false
    local took = debugprofilestop() - from
    if took > SLOW then Testbed.Say("slow", what, ("%.0f ms"):format(took)) end
    return ok
end
local function Call(frame, script, ...)
    local fn = frame and frame:HasScript(script) and frame:GetScript(script)
    if fn then return Act(script, fn, frame, ...) end
end

function Drive.Wheel(steps)
    for _ = 1, math.abs(steps) do
        Call(Under(true), "OnMouseWheel", steps > 0 and 1 or -1)
        Drive.Wait(0.05)
    end
end
function Drive.Press(button)
    button = button or "LeftButton"
    down[button] = true
    Drive.held = Under()
    Call(Drive.held, "OnMouseDown", button)
    coroutine.yield()
end
function Drive.Release(button)
    button = button or "LeftButton"
    down[button] = nil
    local f = Drive.held
    Drive.held = nil
    Call(f, "OnMouseUp", button)
    if f and f == Under() and f:HasScript("OnClick") and f:IsEnabled() then
        Act("OnClick", f.Click, f, button)
    end
    coroutine.yield()
end
function Drive.Click(frame, button)
    if frame then Drive.Move(frame) end
    Drive.Press(button)
    Drive.Release(button)
end
-- By screen pixels to the right and down, over some seconds.
function Drive.Drag(right, below, seconds)
    Drive.Press()
    local x, y, from, long = cursor[1], cursor[2], GetTime(), seconds or 0.4
    repeat
        local k = math.min(1, (GetTime() - from) / long)
        cursor[1], cursor[2] = x + right * k, y - below * k
        coroutine.yield()
    until k >= 1
    Drive.Release()
end
-- What can be clicked and says this: a button, a tab, a row of a list.
function Drive.Find(text)
    local f = EnumerateFrames()
    while f do
        if f:IsVisible() and f:IsMouseClickEnabled() then
            if f:IsObjectType("Button") and f:GetText() == text then return f end
            for _, region in ipairs({ f:GetRegions() }) do
                if region:IsObjectType("FontString") and region:IsVisible() and region:GetText() == text then return f end
            end
        end
        f = EnumerateFrames(f)
    end
    error("nothing to click says " .. text, 2)
end
function Drive.Slash(text)
    local command, rest = text:match("^/(%S+)%s*(.*)$")
    for key, fn in pairs(SlashCmdList) do
        local n = 1
        while _G["SLASH_" .. key .. n] do
            if _G["SLASH_" .. key .. n]:lower() == "/" .. command:lower() then
                return Act(text, fn, rest)
            end
            n = n + 1
        end
    end
    error("no command " .. command, 2)
end

-- A line of chat as the client sends it, with all that Blizzard's own chat reads of it.
local line = 0
function Drive.Chat(event, text)
    line = line + 1
    A_Admin.FireEvent(event, text, "", "", "", "", "", 0, 0, "", 0, line, "", 0, false, false, false, false, {})
end

-- Runs the scenario once the character is in the world, and says how it ended.
function Drive.Start(name, scenario)
    local frame, thread = CreateFrame("Frame"), nil
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:SetScript("OnEvent", function(self)
        self:UnregisterAllEvents()
        Testbed.World.live = true
        thread = coroutine.create(scenario)
        local function Step()        -- (from a timer, which isn't stopped)
            local ok, err = coroutine.resume(thread, Drive, Testbed.World)
            if coroutine.status(thread) == "dead" then
                driving = not Testbed.byHand       -- (a picture is still to be taken of a run)
                Testbed.hardware = Testbed.byHand       -- (a reload by the player's own click is let through)
            end
            if not ok then
                Testbed.Say("failed", name, err, (debugstack(thread) or ""):sub(1, 400))
            elseif coroutine.status(thread) == "dead" then
                Testbed.Say("done", name, ("%.1f s"):format(GetTime()))
            else
                C_Timer.After(0, Step)
            end
        end
        -- The simulator closes every window as the last of its start-up, after this event, and once more as its own window
        -- comes up: a map opened before that was shut again.
        local closings, from = Testbed.byHand and 2 or 1, GetTime()
        hooksecurefunc("CloseAllWindows", function() closings = closings - 1 end)
        local function Begin()
            if closings > 0 and GetTime() - from < (Testbed.byHand and 12 or 3) then return C_Timer.After(0.1, Begin) end
            C_Timer.After(0.5, Step)
        end
        C_Timer.After(0, Begin)
    end)
end
