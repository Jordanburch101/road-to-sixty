-- seconds: 70
-- unstopped
-- Shortest Path Forever's release, on a way of its own from Goldshire to Westfall (--addon for Smooth Map, its assets and it; its
-- toc without the "[AllowLoadGameType ...]" marks, which the simulator doesn't know): the way is drawn anew as one walks, and no
-- piece of it may be seen where the flat map has it, but for the one frame in which it has a line more than before; and a goal set by a click with its key held (Shift) is
-- where the click was. That each piece lies on its place of the land is `anyaddon`'s to see.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    -- (the simulator's own gives nothing back, and the addon stops at that)
    CreateSecureDelegate = function(fn) return function(...) return fn(...) end end
    Drive.Wait(4)
    local flat, API = WorldMapFrame:GetCanvas(), ShortestPathForever.API
    for _ = 1, 10 do
        if API.Navigate("Testbed", 1436, 0.563, 0.476, "Sentinel Hill") == true then break end
        Drive.Wait(1)
    end
    Testbed.Land.Go(Drive, 1429)
    Drive.Wait(2)
    local function Count(f, depth)
        local n, off = 0, 0
        for _, r in ipairs({ f:GetRegions() }) do
            if r:IsVisible() and r:IsObjectType("Line") then
                n = n + 1
                local _, from = r:GetStartPoint()
                local _, to = r:GetEndPoint()
                if from == f or from == f:GetParent() or to == f or to == f:GetParent() then off = off + 1 end
            end
        end
        for _, c in ipairs(depth > 0 and { f:GetChildren() } or {}) do
            local a, b = Count(c, depth - 1)
            n, off = n + a, off + b
        end
        return n, off
    end
    local watch, frames, up, bad = CreateFrame("Frame"), 0, 0, 0
    watch:SetScript("OnUpdate", function()
        local n, off = 0, 0
        for _, c in ipairs({ flat:GetChildren() }) do
            if c ~= SmoothMapCanvas then
                local a, b = Count(c, 5)
                n, off = n + a, off + b
            end
        end
        frames, up, bad = frames + 1, up + (n > 0 and 1 or 0), bad + (off > 0 and 1 or 0)
    end)
    World.Walk({ { -9480, 40 }, { -9510, 0 }, { -9560, 30 }, { -9600, 90 }, { -9640, 150 } }, 14)
    Drive.Wait(1)
    watch:Hide()
    Testbed.Say("note", ("walking: the way is up in %d of %d frames, and where the flat map has it in %d"):format(up, frames, bad))
    if up < frames * 0.9 or bad > frames * 0.01 then Testbed.Say("failed", "the way comes and goes") end

    local held = false
    IsShiftKeyDown = function() return held end
    IsModifierKeyDown = IsShiftKeyDown
    SmoothMapCanvas.IsMouseOver = function() return true end
    -- (in the game a scrolled map lies elsewhere: see pins.lua)
    local scroll, Left, Top = WorldMapFrame.ScrollContainer, flat.GetLeft, flat.GetTop
    flat.GetLeft = function(self) return Left(self) - scroll:GetHorizontalScroll() end
    flat.GetTop = function(self) return Top(self) + scroll:GetVerticalScroll() end
    local last = { x = 0.563, y = 0.476 }
    for i, at in ipairs({ { 0.4, 0.45 }, { 0.65, 0.6 }, { 0.3, 0.7 } }) do
        Drive.Move(SmoothMapCanvas, at[1], at[2])
        if i == 2 then
            Drive.Wheel(2)
            Drive.Wait(1)
            Drive.Move(SmoothMapCanvas, at[1], at[2])
        end
        Drive.Wait(0.3)
        local mx, my = GetCursorPosition()
        held = true
        Drive.Click(nil, "LeftButton")
        Drive.Wait(0.3)
        held = false
        -- (it takes its time to plan one)
        local goal
        for _ = 1, 20 do
            local journey = API.Journey()
            goal = journey and journey.goal
            if goal and (goal.x ~= last.x or goal.y ~= last.y) then break end
            Drive.Wait(0.4)
        end
        last = goal or last
        local px, py = 0, 0
        if goal then px, py = Testbed.Land.Now(SmoothMapCanvas)(goal.map, goal.x, goal.y) end
        local off = math.sqrt((px - mx) ^ 2 + (py - my) ^ 2)
        Testbed.Say("note", ("a goal by a click: %.1f px off"):format(off))
        if off > 3 then Testbed.Say("failed", "the goal isn't where the click was") end
    end
end
