-- seconds: 50
-- unstopped
-- A boss's loot on the dungeon's map (#378; with --addon for Smooth Map, a copy of Smooth Map Assets with the Deadmines' picture,
-- and the game's own ForeverDungeonJournal, AtlasLoot's three folders, or both): Sneed's tooltip stays short; a click on him opens a
-- panel with his loot and his Shredder's, as the other addon has it, and a button to open him there; a click on another boss
-- turns it to that one, a second click on that one closes it.
return function(Drive, World)
    World.Stand(0, -11000, 1550, 0.6)
    Drive.Slash("/sm")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    assert(frame.dungeon:Open(36), "no picture of the Deadmines")
    Drive.Wait(1)
    local dungeon = SmoothMapDungeon
    local pins = {}
    for _, child in ipairs({ dungeon:GetChildren() }) do
        for _, c in ipairs({ child:GetChildren() }) do if c.eid then pins[c.eid] = c end end
    end
    local sneed, van = assert(pins[2742], "no Sneed"), assert(pins[2747], "no VanCleef")
    sneed:GetScript("OnEnter")(sneed)
    assert(GameTooltip:NumLines() <= 4, GameTooltip:NumLines() .. " lines in the tooltip")
    sneed:GetScript("OnLeave")(sneed)

    -- (a panel is the frame of ours with rows that carry an item ID)
    local function Panel()
        for _, child in ipairs({ dungeon:GetChildren() }) do
            if child.rows and child.head then return child end
        end
    end
    sneed:GetScript("OnClick")(sneed, "LeftButton")
    Drive.Wait(3)               -- (unstopped, the test bed runs a click a frame late; AtlasLoot loads its tables; item names come)
    local panel = assert(Panel(), "no loot panel")
    assert(panel:IsShown() and panel.pin == sneed, "the panel isn't Sneed's")
    assert(panel.name:GetText() == "Sneed", tostring(panel.name:GetText()))
    local shown, names = 0, {}
    for _, row in ipairs(panel.rows) do
        if row:IsShown() then shown, names[#names + 1] = shown + 1, row.name:GetText() end
    end
    assert(shown >= 4, ("only %d items: %s"):format(shown, table.concat(names, ", ")))
    -- A button for each addon there is: with both, side by side and named; with one, "Open in" it.
    local both = rawget(_G, "ForeverDungeonJournal_NS") and rawget(_G, "AtlasLoot")
    local a, b = panel.opens[1], panel.opens[2]
    if both then
        assert(a:IsShown() and b:IsShown() and a:GetText() == "Dungeon Journal" and b:GetText() == "AtlasLoot", "not a button for each")
        assert(a:GetRight() <= b:GetLeft() + 1, "the two buttons overlap")
    else
        assert(a:IsShown() and not b:IsShown() and a:GetText():find("^Open in "), "not one button to the other addon")
    end
    -- An item's own tooltip.
    local row = panel.rows[1]
    row:GetScript("OnEnter")(row)
    assert(GameTooltip:IsShown(), "no tooltip on an item")
    row:GetScript("OnLeave")(row)
    -- Another boss turns it; his own click again closes it.
    van:GetScript("OnClick")(van, "LeftButton")
    Drive.Wait(0.5)
    assert(panel:IsShown() and panel.name:GetText() == "Edwin VanCleef", "it didn't turn to VanCleef")
    -- (as tall as the items need: VanCleef's many fill the map's height and scroll, Miner Johnson's two leave it short)
    local full = panel:GetHeight()
    local miner = assert(pins[3676], "no Miner Johnson")
    miner:GetScript("OnClick")(miner, "LeftButton")
    Drive.Wait(0.5)
    assert(panel.name:GetText() == "Miner Johnson" and panel:GetHeight() < full - 3 * 26, ("Miner Johnson's %.0f, VanCleef's %.0f tall"):format(panel:GetHeight(), full))
    van:GetScript("OnClick")(van, "LeftButton")
    Drive.Wait(0.5)
    assert(panel:GetBottom() >= SmoothMapDungeon:GetBottom() - 1, "it runs past the map")
    local vx = van:GetCenter()
    assert(vx < panel:GetLeft() or vx > panel:GetRight(), "the panel covers VanCleef")
    -- His long list scrolls with the wheel.
    local top = panel.rows[1].id
    panel:GetScript("OnMouseWheel")(panel, -1)
    Drive.Wait(0.3)             -- (the wheel too runs a frame late)
    assert(panel.rows[1].id ~= top and not panel.note:GetText():find("^1 to "), "the wheel didn't scroll: " .. tostring(panel.note:GetText()))
    panel:GetScript("OnMouseWheel")(panel, 5)
    Drive.Wait(0.3)
    assert(panel.rows[1].id == top, "it didn't scroll back to the top")
    van:GetScript("OnClick")(van, "LeftButton")
    Drive.Wait(0.5)
    assert(not panel:IsShown(), "a second click didn't close it")
    -- (VanCleef's again, for the picture: on the other side)
    van:GetScript("OnClick")(van, "LeftButton")
    Drive.Wait(1)
    print(table.concat(names, ", "))
end
