-- seconds: 45
-- unstopped
-- Adventure Guide Forever's own numbered stops (--addon for Smooth Map, its assets, QuestieDB and Adventure Guide Forever's
-- release), at the places a player had them in the Blasted Lands on 2026-12-29: each lies on the land where its step is, on the zone's
-- map and the next one's, near and far and after a drag, also when they are put anew. Its map layer is one that its
-- family shares (Shortest Path Forever has its own, `shortest`): pins in a layer in a layer, tied to the map itself.
return function(Drive, World)
    World.Stand(0, -10950, -3300, 0.6)
    local canvas = ForeverCore.Register("AdventureGuideForever").MapCanvas
    local pool = canvas.Pool(WorldMapFrame, AdventureGuideForeverPinMixin, { template = "AdventureGuideForeverPinTemplate" })
    local STOPS = { [1419] = { { 0.665, 0.225 }, { 0.667, 0.328 }, { 0.601, 0.399 }, { 0.532, 0.41 } }, [1435] = { { 0.3, 0.5 }, { 0.7, 0.55 } } }
    local pins = {}
    local function Put(map)
        pool:ReleaseAll()
        pins = {}
        for i, at in ipairs(STOPS[map]) do
            pins[i] = pool:Acquire({ kind = "turnin", map = map, x = at[1], y = at[2] }, i, nil, at[1], at[2])
        end
    end
    local function Check(map, what)
        local place, most, seen = Testbed.Land.Now(SmoothMapCanvas), 0, 0
        for i, at in ipairs(STOPS[map]) do
            local x, y = pins[i]:GetCenter()
            local s = pins[i]:GetEffectiveScale()
            local px, py = place(map, at[1], at[2])
            most = math.max(most, math.sqrt((x * s - px) ^ 2 + (y * s - py) ^ 2))
            if pins[i]:IsVisible() and pins[i].Icon:IsVisible() and pins[i]:GetFrameLevel() > SmoothMapCanvas:GetFrameLevel() then seen = seen + 1 end
        end
        Testbed.Say("note", map, what, ("%d stops, %d to be seen, furthest off %.1f px"):format(#STOPS[map], seen, most))
        if most > 2 or seen < #STOPS[map] then Testbed.Say("failed", map, what, "the stops are in the wrong place") end
    end
    for _, map in ipairs({ 1419, 1435, 1419 }) do
        Testbed.Land.Go(Drive, map)
        Put(map)
        Drive.Wait(0.6)
        Check(map, "whole")
        Put(map)
        Drive.Wait(0.6)
        Check(map, "put anew")
        Drive.Move(SmoothMapCanvas, 0.55, 0.45)
        Drive.Wheel(2)
        Drive.Wait(1)
        Check(map, "closer")
        Drive.Drag(-60, 40, 0.4)
        Drive.Wait(1)
        Check(map, "dragged")
    end
    Testbed.Land.Go(Drive, 1435)
    Testbed.Land.Go(Drive, 1419)
    Put(1419)
    Drive.Wait(1)
    Testbed.Say("note", "done")
end
