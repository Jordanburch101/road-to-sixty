local _, ns = ...

-- What all our own icons share (the dungeons', the flight masters', the
-- piers' and the townsfolk's, never other addons' marks): how large they are
-- (the setting iconSize), from how far off they show (iconsFrom: at 0 each
-- kind from its own distance, else all from so many times closer than the
-- whole world), and a level's colour for the character, as the quest log
-- has it.

local Icons = {}
ns.Icons = Icons

-- How large an icon is on the screen: small from far off, where it would cover the land it is on. least: how small, as a part
-- of large (the game's sign for a dungeon has much air round it).
function Icons.Size(perPixel, large, least)
    large = large * (ns.db.iconSize or 1)
    return math.max(large * (least or 0.42), math.min(large, large * (2.2 / perPixel) ^ 0.5))
end

-- Whether icons that show by themselves from fromFar (picture units a screen pixel covers) on in show now. closer: never further
-- out than that, only further in (the townsfolk, of which there are thousands), as OpenMap has it.
function Icons.Shown(fromFar, perPixel, closer)
    local from = ns.db.iconsFrom or 0
    local chosen = from <= 0 or ns.Map:Zoom() >= from * ns.Map:MinZoom() * 0.999
    if closer or from <= 0 then return perPixel < fromFar and chosen end
    return chosen
end

-- A level's colour, by how far it is from the character's, as quests are coloured: grey, green, yellow, orange, red.
function Icons.Colour(level, mine)
    local d = level - mine
    if d >= 5 then return 1, 0.1, 0.1 end
    if d >= 3 then return 1, 0.5, 0.25 end
    if d >= -2 then return 1, 1, 0 end
    -- (green down to the level from which on the game gives no more experience)
    local grey = mine <= 5 and 0 or mine <= 39 and mine - 5 - math.floor(mine / 10) or mine <= 59 and mine - 1 - math.floor(mine / 5) or mine - 9
    if level > grey then return 0.25, 0.75, 0.25 end
    return 0.5, 0.5, 0.5
end

-- From the lowest to the highest, as the game writes it: "24-32", or one level alone.
function Icons.Range(low, high)
    if not low or low <= 0 then return end
    if not high or high <= low then return tostring(low) end
    return ("%d-%d"):format(low, high)
end
