local _, ns = ...

-- How the map keeps after the character, by what is chosen in the settings.
-- No game calls, so tests/camera_test.lua walks a character about and looks
-- where the view goes; Map.lua tells it what there is and moves the view.
--
-- What is chosen (ns.db):
--   follow   "off"; "idle": once nobody has touched the map for `wait`
--            seconds; "always": from the start, and again `wait` seconds
--            after it was moved by hand
--   wait     those seconds
--   leash    how far they may go from the middle before the view comes
--            along, in hundredths of the window
--   pace     how quickly it does, 1 to 10
--   ahead    how much of the window the view keeps before them, the way they
--            go, in hundredths
--   gears    further out the faster they go: on a mount, and on a flight

local Camera = {}
ns.Camera = Camera

Camera.FOLLOWS = {
    { "Don't follow me", "off", "The map stays where you put it." },
    { "When I leave it alone", "idle", "Once you haven't touched the map for a while it goes back to you, and stays with you until you use it again." },
    { "All the time", "always", "The map stays with you as you go. Drag it away and it comes back after a while; Find me brings it back at once." },
}
Camera.WHEELS = {
    { "What I point at", "pointer", "Scrolling goes in on the spot under your pointer." },
    { "Me", "me", "Scrolling goes in on your character, wherever you point." },
    { "The middle of the map", "middle", "Scrolling goes straight in and out." },
}
Camera.GEARS = { foot = 1, mount = 0.7, flight = 0.45 }

local RUNS = 7 / (1600 / 3 / 512)       -- picture units a second, on foot
local TURNS = 1.4                       -- how quickly the view ahead turns with them

local abs, exp, min, sqrt = math.abs, math.exp, math.min, math.sqrt

-- One of a list like those above, by its key?
function Camera.Is(list, key)
    for _, one in ipairs(list) do if one[2] == key then return true end end
    return false
end

-- How many times closer than a zone is looked at from, for the settings' 0 to 10.
function Camera.Closer(step) return 1.316 ^ step end

-- The map has opened, or is to begin again. on: with them from the start.
function Camera.Begin(c, on)
    c.on, c.since, c.catching, c.gear, c.real, c.ax, c.ay = on, 0, on, nil, nil, 0, 0
end

-- One frame. c: the camera's own (Begin). o: what is chosen. s: how things are:
--   elapsed; px, py: the character, or no px; vx, vy: how they go, in picture units a second; kind: "foot", "mount" or "flight";
--   x, y, zoom: the view; w, h: the window; used: somebody moves the map by hand; busy: it is on its way somewhere
-- Gives nothing, or "go", x, y, zoom: to be flown to; or "at", x, y: where the view is now.
function Camera.Step(c, o, s)
    if o.follow == "off" then
        c.on = false
        return
    end
    -- (the map has no place for them now)
    if not s.px then return end
    if s.used then
        c.on, c.since, c.catching = false, 0, false
        return
    end
    c.since = c.since + s.elapsed
    -- (as close by as it is when it begins is right for how they go then: else it went further out each time they opened it on a mount)
    c.gear = c.gear or Camera.GEARS[s.kind]
    c.real = c.real or c.gear           -- (how far out it really is for it: the view may have had no room to go: Went)
    if not c.on then
        if s.busy or c.since < o.wait then return end
        c.on, c.catching, c.gear, c.real = true, true, Camera.GEARS[s.kind], Camera.GEARS[s.kind]
        return "go", s.px, s.py, s.zoom
    end
    -- The way they go, evened out, and how much of a run it is.
    local fast = sqrt(s.vx * s.vx + s.vy * s.vy)
    local k = 1 - exp(-TURNS * s.elapsed)
    local full = fast > 0.01 and min(1, fast / RUNS) / fast or 0
    c.ax, c.ay = c.ax + (s.vx * full - c.ax) * k, c.ay + (s.vy * full - c.ay) * k
    if s.busy then return end
    local reach = o.ahead / 100 * min(s.w, s.h) / s.zoom
    local tx, ty = s.px + c.ax * reach, s.py + c.ay * reach
    local gear = o.gears and Camera.GEARS[s.kind] or c.gear
    if gear ~= c.gear then
        local zoom = s.zoom * gear / c.real
        c.gear, c.catching = gear, true
        return "go", tx, ty, zoom
    end
    local dx, dy = tx - s.x, ty - s.y
    if abs(dx) * s.zoom > s.w * o.leash / 100 or abs(dy) * s.zoom > s.h * o.leash / 100 then c.catching = true end
    if not c.catching then return end
    -- (there, and nobody goes on)
    if (abs(dx) + abs(dy)) * s.zoom < 1 and fast < 0.01 then
        c.catching = false
        return
    end
    k = 1 - exp(-o.pace * s.elapsed)
    return "at", s.x + dx * k, s.y + dy * k
end

-- After a "go" for another gear: the view went from one zoom to another, which may be less far than it was to, or not at all.
function Camera.Went(c, from, to) c.real = c.real * to / from end
