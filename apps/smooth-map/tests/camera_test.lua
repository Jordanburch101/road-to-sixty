-- How the map keeps after the character: run from apps/smooth-map with `luajit tests/camera_test.lua`.
local ns = {}
assert(loadfile("SmoothMap/Camera.lua"))("SmoothMap", ns)
local C, failed = ns.Camera, 0
local function Check(ok, what) if not ok then failed = failed + 1 print(what) end end
local FPS, RUN = 60, 6.72
-- A walk: each stage is { seconds, vx, vy, kind, used }. The view goes where it is told; flown to at once.
local function Walk(o, stages, on, from)
    local c, view, me = {}, { x = from and from[1] or 0, y = from and from[2] or 0, zoom = 0.5 }, { x = 0, y = 0 }
    local seen = { far = 0, moves = 0, went = 0, time = 0, steps = 0 }
    C.Begin(c, on)
    for _, st in ipairs(stages) do
        for _ = 1, st[1] * FPS do
            me.x, me.y, seen.time = me.x + st[2] / FPS, me.y + st[3] / FPS, seen.time + 1 / FPS
            local what, x, y, zoom = C.Step(c, o, { elapsed = 1 / FPS, px = me.x, py = me.y, vx = st[2], vy = st[3], kind = st[4] or "foot", x = view.x, y = view.y, zoom = view.zoom, w = 700, h = 440, used = st[5] })
            if what then
                if zoom then
                    zoom = math.max(zoom, o.least or 0)
                    C.Went(c, view.zoom, zoom)
                end
                local by = math.abs(x - view.x) * view.zoom
                if what == "at" then seen.most = math.max(seen.most or 0, by) else seen.went, seen.wentAt = seen.went + 1, seen.time end
                view.x, view.y, view.zoom, seen.moves = x, y, zoom or view.zoom, seen.moves + 1
            end
            seen.far = math.max(seen.far, math.abs(me.x - view.x) * view.zoom)
        end
    end
    seen.off, seen.view, seen.on, seen.catching = (me.x - view.x) * view.zoom, view, c.on, c.catching
    return seen
end
local function Opts(t)
    local o = { follow = "always", wait = 30, leash = 15, pace = 5, ahead = 0, gears = false }
    for k, v in pairs(t or {}) do o[k] = v end
    return o
end

local r = Walk(Opts({ follow = "off" }), { { 60, RUN, 0 } }, true)
Check(r.moves == 0 and not r.on, "off, and it moves")
-- Left alone: only after the wait, and then with them.
r = Walk(Opts({ follow = "idle" }), { { 29, 0, 0 } }, false, { 500, 0 })
Check(r.moves == 0, "it goes before its time")
r = Walk(Opts({ follow = "idle" }), { { 31, 0, 0 } }, false, { 500, 0 })
Check(r.went == 1 and math.abs(r.wentAt - 30) < 0.1 and math.abs(r.off) < 1, "it doesn't go back after 30 s")
r = Walk(Opts({ follow = "idle", wait = 5 }), { { 4, 0, 0 }, { 1, 0, 0, nil, true }, { 4, 0, 0 } }, false, { 500, 0 })
Check(r.moves == 0, "used, and the time isn't counted anew")
-- All the time, on no leash: always in the middle, evenly.
r = Walk(Opts({ leash = 0 }), { { 60, RUN, 0 } }, true)
Check(r.far < 2 and r.most < 0.2, ("no leash: %.1f off, by %.2f at once"):format(r.far, r.most or 0))
-- On one: they go so far, then it catches up, stays with them, and rests once they do.
r = Walk(Opts(), { { 1, 0, 0 }, { 20, RUN, 0 } }, true)
Check(r.moves == 0 and r.off > 60, "it moves before the leash is out: " .. r.moves)
r = Walk(Opts(), { { 1, 0, 0 }, { 120, RUN, 0 } }, true)
Check(r.far > 100 and r.far < 110 and r.off < 2, ("on a leash: %.1f at most, %.1f in the end"):format(r.far, r.off))
r = Walk(Opts(), { { 1, 0, 0 }, { 60, RUN, 0 }, { 5, 0, 0 } }, true)
Check(math.abs(r.off) < 1.1 and not r.catching, "it doesn't come to rest")
-- Moved by hand it stays there, and comes back after the wait.
r = Walk(Opts(), { { 2, 0, 0 }, { 1, 0, 0, nil, true }, { 20, RUN, 0 } }, true)
Check(r.moves == 0 and not r.on, "dragged away, and it comes back at once")
r = Walk(Opts(), { { 2, 0, 0 }, { 1, 0, 0, nil, true }, { 31, RUN, 0 } }, true)
Check(r.went == 1 and r.on, "dragged away, and it never comes back")
-- What lies before them.
r = Walk(Opts({ leash = 0, ahead = 20 }), { { 30, RUN, 0 } }, true)
Check(math.abs(r.off + 88) < 4, ("20 ahead of 440: %.1f"):format(r.off))
r = Walk(Opts({ leash = 0, ahead = 20 }), { { 30, RUN, 0 }, { 8, 0, 0 } }, true)
Check(math.abs(r.off) < 2, "standing, and they aren't in the middle: " .. r.off)
-- Further out as they go faster, and back.
r = Walk(Opts({ gears = true }), { { 5, 0, 0 }, { 5, 2 * RUN, 0, "mount" } }, true)
Check(math.abs(r.view.zoom - 0.35) < 1e-6 and r.went == 1, "on a mount: " .. r.view.zoom)
r = Walk(Opts({ gears = true }), { { 5, 0, 0 }, { 5, 2 * RUN, 0, "mount" }, { 5, 30, 0, "flight" }, { 5, 0, 0 } }, true)
Check(math.abs(r.view.zoom - 0.5) < 1e-6 and r.went == 3, "and off it: " .. r.view.zoom)
r = Walk(Opts({ gears = true, least = 0.5 }), { { 5, 0, 0 }, { 5, 2 * RUN, 0, "mount" }, { 5, 0, 0 } }, true)
Check(math.abs(r.view.zoom - 0.5) < 1e-6, "no room to go out, and off the mount it goes in: " .. r.view.zoom)
r = Walk(Opts({ gears = true, least = 0.4 }), { { 5, 0, 0 }, { 5, 2 * RUN, 0, "mount" }, { 5, 0, 0 } }, true)
Check(math.abs(r.view.zoom - 0.5) < 1e-6, "some room to go out, and back it is elsewhere: " .. r.view.zoom)
r = Walk(Opts({ follow = "idle", gears = true }), { { 40, 2 * RUN, 0, "mount" } }, false)
Check(math.abs(r.view.zoom - 0.5) < 1e-6, "left alone on a mount it changes how close it is: " .. r.view.zoom)
r = Walk(Opts({ gears = true }), { { 5, 2 * RUN, 0, "mount" } }, true)
Check(r.view.zoom == 0.5 and r.went == 0, "begun on a mount it goes out: " .. r.view.zoom)
r = Walk(Opts(), { { 5, 2 * RUN, 0, "mount" } }, true)
Check(r.view.zoom == 0.5, "without gears it changes how close it is")
-- Quicker is quicker.
local slow, quick = Walk(Opts({ leash = 0, pace = 1 }), { { 20, 30, 0 } }, true), Walk(Opts({ leash = 0, pace = 10 }), { { 20, 30, 0 } }, true)
Check(slow.off > 3 * quick.off, "its pace makes no difference")
for _, list in ipairs({ C.FOLLOWS, C.WHEELS }) do Check(C.Is(list, list[1][2]) and not C.Is(list, "nonsense") and not C.Is(list, nil), "Is is wrong") end
Check(C.Closer(0) == 1 and math.abs(0.2 * C.Closer(4) - 0.6) < 0.001, "Find me isn't as close as it was")
print(failed == 0 and "Camera test passed." or failed .. " wrong")
os.exit(failed == 0 and 0 or 1)
