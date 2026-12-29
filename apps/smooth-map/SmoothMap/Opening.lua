local _, ns = ...

-- Where the map opens: the ways to choose from in the settings (db.opens),
-- and which view each means. No game calls, so tests/opening_test.lua tries
-- them all. A map opened for a quest and a cave gone into come before any of
-- them (Map.lua, Kept and Told).

local Opening = {}
ns.Opening = Opening

Opening.LEFT = 30               -- seconds: closed for longer, the map was left (as an open one nobody touches is)

-- Each: its name in the settings, the key saved, and what is said of it.
Opening.WAYS = {
    { "Where I left it, then on me", "auto", "Within half a minute it shows what you were looking at. After that, or once you have walked out of that view, it is on you, as close as you last had it." },
    { "On me", "me", "Always on you, close enough to see your zone." },
    { "On me, as close as I last had it", "zoom", "Always on you, and as far in or out as when you closed the map." },
    { "My whole zone", "zone", "All of the zone you are in, wherever in it you are." },
    { "Where I left it", "always", "What you were looking at when you closed the map, however long ago. After a login it starts on you." },
    { "Where I left it, if I'm in view", "visible", "What you were looking at when you closed the map, as long as you are somewhere in it. Else on you." },
}

function Opening:Is(way)
    for _, w in ipairs(self.WAYS) do if w[2] == way then return true end end
    return false
end

-- way: one of the above. v: the view kept as the map was closed (Map:Keep), or nil. x, y: the character on the picture, or nil.
-- w, h: the window's size. now: the time.
-- Gives "kept", "me" or "zone", and how close by (nil: as a zone is looked at); nothing where there is nowhere to go.
function Opening:Where(way, v, x, y, w, h, now)
    if not v then
        if x then return way == "zone" and "zone" or "me" end
        return
    end
    -- (as much of the map in a window of another size)
    local zoom = v.zoom * w / v.wide
    if not x or way == "always" then return "kept", zoom end
    if way == "zone" then return "zone" end
    if way == "me" then return "me" end
    if way == "zoom" then return "me", zoom end
    local seen = math.abs(x - v.x) <= w / 2 / zoom and math.abs(y - v.y) <= h / 2 / zoom
    if way == "visible" then
        if seen then return "kept", zoom end
        return "me", zoom
    end
    if v.near and not seen or now - v.at >= self.LEFT then return "me", zoom end
    return "kept", zoom
end
