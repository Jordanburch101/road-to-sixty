-- seconds: 75
-- unstopped
-- Road to Sixty's journey window in the hands of somebody who tries everything (--part: the seed), on a made-up 1-30: whatever can be
-- clicked in it, the wheel and drags, its screens and the replay, closed and opened. What goes wrong is said as an error.
local SEED = Testbed.part
return function(Drive, World)
    local state = SEED * 7919 + 17
    local function R(n) state = (state * 1103515245 + 12345) % 2147483648 return math.floor(state / 65536) % n + 1 end
    local function U() return (R(900) + 50) / 1000 end
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/rts seed confirm")
    Drive.Wait(1)
    Drive.Slash("/rts map")
    Drive.Wait(2)
    local w = assert(RoadToSixtyJourneyFrame, "no journey window")
    local did, clicked = {}, 0
    local function Buttons()
        local list = {}
        local function Look(f)
            if not f:IsVisible() then return end
            if f:IsObjectType("Button") and f:IsEnabled() and f:GetScript("OnClick") and f ~= w.CloseButton then list[#list + 1] = f end
            for _, c in ipairs({ f:GetChildren() }) do Look(c) end
        end
        Look(w)
        return list
    end
    local from = GetTime()
    while GetTime() - from < 45 do
        local roll = R(10)
        if not w:IsVisible() then
            Drive.Slash("/rts map")
            Drive.Wait(0.3)
            assert(w:IsVisible(), "it doesn't open after: " .. table.concat(did, ", ", math.max(1, #did - 8)))
        elseif roll <= 5 then
            local list = Buttons()
            local b = list[R(#list)]
            local name = b and (b:GetText() or b:GetDebugName():sub(-30)) or "nothing"
            did[#did + 1] = name
            if b then b:Click(R(6) == 1 and "RightButton" or "LeftButton") clicked = clicked + 1 end
        elseif roll <= 7 then
            did[#did + 1] = "wheel"
            Drive.Move(w, U(), U())
            Drive.Wheel(R(2) == 1 and R(4) or -R(4))
        elseif roll <= 9 then
            did[#did + 1] = "drag"
            Drive.Move(w, U() * 0.7, 0.2 + U() * 0.6)
            Drive.Drag(R(300) - 150, R(200) - 100, 0.15)
        else
            did[#did + 1] = "closed"
            w:Hide()
            Drive.Wait(0.1)
        end
        Drive.Wait(0.1)
        local l, b, wide, high = w:GetRect()
        assert(not w:IsVisible() or l == l and wide > 100 and high > 100, "the window is gone")
    end
    Testbed.Say("note", "seed", SEED, #did, "things done,", clicked, "clicks; the last:", table.concat(did, ", ", math.max(1, #did - 12)))
end
