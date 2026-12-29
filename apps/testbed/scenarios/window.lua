-- seconds: 40
-- unstopped
-- Smooth Map's window (with --addon for it and for Smooth Map Assets): dragged by its title and by its sides, as large as it was
-- after a toggle and once opened again, no black round the maximised one, and the game's own again with the settings' Defaults.
-- (The simulator lacks something the game's gamepad code asks for as the quest log changes and as a window closes: "rawget" and
-- "SecureHelper" errors, with or without this addon. Any other is ours.)
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame, world = assert(SmoothMapCanvas, "the map did not open"), WorldMapFrame
    local window, border = frame.window, WorldMapFrame.BorderFrame
    assert(not window.other, "another addon has the window")
    local function At() return world:GetLeft(), world:GetTop(), world:GetWidth(), world:GetHeight() end
    local function Near(a, b) return math.abs(a - b) < 3 end
    local function Pull(u, v, right, down)
        Drive.Move(border, u, v)
        Drive.Drag(right, down, 0.4)
        Drive.Wait(0.3)
    end
    local x, y, w, h = At()
    local _, _, zoom = frame.map:Look()
    Pull(0.5, 0.015, 120, 60)
    local x2, y2, w2, h2 = At()
    assert(Near(x2, x + 120) and Near(y2, y - 60) and Near(w2, w) and Near(h2, h), ("moved to %.0f %.0f from %.0f %.0f"):format(x2, y2, x, y))
    Pull(0.998, 0.5, 200, 0)
    local _, _, w3, h3 = At()
    assert(Near(w3, w + 200) and Near(h3, h), "not wider by its right side: " .. w3 .. " from " .. w)
    Pull(0.5, 0.998, 0, 90)
    assert(Near(select(4, At()), h + 90), "not higher by its lower side: " .. select(4, At()) .. " from " .. h)
    assert(Near(frame:GetWidth() * frame:GetEffectiveScale() / world:GetEffectiveScale(), world.ScrollContainer:GetWidth()), "the map does not fill it")
    local _, _, after = frame.map:Look()
    assert(math.abs(after / zoom - 1) < 0.01, ("the map changed its size: %.3f from %.3f"):format(after, zoom))
    local kept = { At() }
    -- The maximised one: no black, and a size of its own.
    world:HandleUserActionMaximizeSelf()
    Drive.Wait(1)
    assert(world.BlackoutFrame:GetAlpha() == 0 and not world.BlackoutFrame:IsMouseEnabled(), "black round the map")
    local _, _, big = At()
    Pull(0.002, 0.5, 150, 0)
    assert(Near(select(3, At()), big - 150), "not narrower by its left side")
    world:HandleUserActionMinimizeSelf()
    Drive.Wait(1)
    local now = { At() }
    for i = 1, 4 do assert(Near(now[i], kept[i]), "the small window came back otherwise: " .. table.concat(now, " ") .. " / " .. table.concat(kept, " ")) end
    -- With the quest log away and back, and closed and opened.
    world:HandleUserActionToggleSidePanel()
    Drive.Wait(0.5)
    assert(Near(world:GetWidth(), kept[3] - 333) or Near(world:GetWidth(), kept[3] + 333), "the quest log changed the map's own size: " .. world:GetWidth())
    world:HandleUserActionToggleSidePanel()
    Drive.Wait(0.5)
    HideUIPanel(world)
    Drive.Wait(0.3)
    Drive.Slash("/sm")
    Drive.Wait(1)
    now = { At() }
    for i = 1, 4 do assert(Near(now[i], kept[i]), "it opened otherwise") end
    -- A wide one, for the picture; and Defaults puts all of it back.
    window:Reset()
    now = { At() }
    assert(Near(now[3], w) and Near(now[4], h) and Near(now[1], x) and Near(now[2], y), "not the game's own again: " .. table.concat(now, " ") .. " / " .. table.concat({ x, y, w, h }, " "))
    world:HandleUserActionMaximizeSelf()
    Drive.Wait(1)
    Pull(0.002, 0.5, 80, 0)
    Pull(0.998, 0.5, 60, 0)
    Pull(0.5, 0.998, 0, -160)
    Drive.Wait(0.5)
    local container = world.ScrollContainer
    assert(Near(frame:GetLeft() * frame:GetEffectiveScale(), container:GetLeft() * container:GetEffectiveScale()), "the map lies beside its window")
    frame.map:Look(39000, 14500, 0.35)
end
