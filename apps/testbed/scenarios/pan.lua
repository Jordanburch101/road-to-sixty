-- seconds: 40
-- unstopped
-- Dragging Smooth Map along a coast and over lava (with --addon for it and for Smooth Map Assets): in no frame is what moves on it
-- left as it was for the view before, as waves drawn out over another shape or a whole sheet of surf at once.
return function(Drive, World)
    World.Stand(0, -14300, 480, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    WorldMapFrame:HandleUserActionMaximizeSelf()
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local wrong, seen, frames = {}, 0, 0
    local function Look(f)
        for _, region in ipairs({ f:GetRegions() }) do
            local file = region:IsObjectType("Texture") and region:IsVisible() and region:GetAlpha() > 0.01 and tostring(region:GetTexture())
            local kind = file and (file:find("Living\\waves", 1, true) and "waves" or file:find("Living\\surf", 1, true) and "surf"
                or file:find("Living\\molten", 1, true) and "molten" or file:find("Living\\mist", 1, true) and file:find("_f", 1, true) and "mist")
            if kind then
                local u1, v1, _, v2, u2 = region:GetTexCoord()
                seen = seen + 1
                local across = region:GetWidth() / math.max(u2 - u1, 1e-6)
                local ok
                if kind == "surf" then
                    ok = u2 - u1 < 0.26 and v2 - v1 < 0.51
                else
                    -- (a pattern's own width is a power of two, or for the mist one of a few: the same over and down, leant)
                    local down = region:GetHeight() / math.max(v2 - v1, 1e-6)
                    ok = math.abs(down / across - 0.8192) < 0.02 or math.abs(down / across - 1) < 0.02
                end
                if not ok then wrong[kind] = (wrong[kind] or 0) + 1 end
            end
        end
        for _, child in ipairs({ f:GetChildren() }) do if child:IsVisible() then Look(child) end end
    end
    local on = false
    -- (after the map's own work of that frame: a timer runs before the picture is drawn, but not always after the map)
    hooksecurefunc(frame.map, "Stepped", function() if on then frames = frames + 1 Look(frame) end end)
    for _, at in ipairs({ { 38800, 20900, 1.2 }, { 40600, 15300, 0.8 }, { 28900, 9400, 0.8 } }) do
        frame.map:Look(at[1], at[2], at[3])
        Drive.Wait(1.5)
        Drive.Move(frame, 0.7, 0.6)
        on = true
        Drive.Drag(-420, -260, 1.6)
        Drive.Wait(0.4)
        on = false
    end
    local out = {}
    for kind, n in pairs(wrong) do out[#out + 1] = n .. " of " .. kind end
    Testbed.Say("note", frames .. " frames, " .. seen .. " pictures looked at")
    assert(#out == 0, "left as they were for the view before: " .. table.concat(out, ", "))
end
