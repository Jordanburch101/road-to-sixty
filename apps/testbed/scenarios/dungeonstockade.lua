-- seconds: 40
-- unstopped
-- The Stockade's own map on Smooth Map (#378; with --addon for it and for a copy of Smooth Map Assets that has the Stockade's
-- picture): five bosses, Targorr and Dextren Ward also at the other places they may stand, fainter, every pin on the picture.
return function(Drive, World)
    World.Stand(0, -8780, 840, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local view = SmoothMapCanvas.dungeon
    assert(view:Open(34), "the assets have no picture of the Stockade")
    Drive.Wait(1.5)
    local dungeon = SmoothMapDungeon
    local pins, faint = 0, 0
    local l, r, t, b = dungeon:GetLeft(), dungeon:GetRight(), dungeon:GetTop(), dungeon:GetBottom()
    for _, child in ipairs({ dungeon:GetChildren() }) do
        for _, c in ipairs({ child:GetChildren() }) do
            if c.eid and c:IsShown() then
                pins = pins + 1
                if c:GetAlpha() < 1 then faint = faint + 1 end
                local x, y = c:GetCenter()
                assert(x > l and x < r and y > b and y < t, c.name .. " is off the map")
            end
        end
    end
    assert(pins == 10 and faint == 5, ("%d pins, %d faint"):format(pins, faint))
end
