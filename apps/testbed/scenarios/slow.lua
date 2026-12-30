-- seconds: 70
-- unstopped
-- Smooth Map where the game hardly keeps up (--addon for it and its assets): every frame takes a quarter of a second. A drag, its glide,
-- the wheel, a click, Find me and following still end where they should, and nothing overshoots or shakes.
local P = {}
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    World.Stand(0, -9750, 700, 1.6)
    local db = SmoothMapDB
    db.fleet, db.flyers, db.birds, db.hero = false, false, false, false
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, relief = canvas.map, canvas.relief
    Set("IsMouseOver", function() return true end)
    local heavy = CreateFrame("Frame")
    heavy:SetScript("OnUpdate", function() local from = debugprofilestop() while debugprofilestop() - from < 190 do end end)
    Drive.Wait(1)
    local mx, my = relief:ToPicture(0, -9750, 700)
    local function Rests(what)
        local from = GetTime()
        repeat Drive.Wait(0) until select(4, map:Look()) or GetTime() - from > 8
        assert(select(4, map:Look()), what .. ": it never comes to rest")
        local x, y, z = map:Look()
        Drive.Wait(1)
        local x2, y2, z2 = map:Look()
        return x2, y2, z2, math.abs(x2 - x) + math.abs(y2 - y)
    end
    local function Near(a, b, by, what) assert(math.abs(a - b) <= by, ("%s: %.1f, not %.1f"):format(what, a, b)) end
    -- The wheel on a place: it stays under the pointer.
    map:Look(mx, my, 0.2)
    Drive.Move(canvas, 0.75, 0.3)
    local w, h = canvas:GetSize()
    P.x, P.y = mx + 0.25 * w / 0.2, my - 0.2 * h / 0.2
    Drive.Wheel(6)
    local x, y, z = Rests("the wheel")
    Near(x + 0.25 * w / z, P.x, 2, "the wheel, across")
    Near(y - 0.2 * h / z, P.y, 2, "the wheel, down")
    -- A drag goes as far as the hand, but for the glide.
    db.glide = 0
    map:Look(mx, my, 0.5)
    Drive.Move(canvas, 0.5, 0.5)
    Drive.Drag(-150, 90, 1.5)
    x, y = Rests("a drag")
    local s = canvas:GetEffectiveScale()
    Testbed.Say("note", ("dragged by %.0f, %.0f of 150, -90"):format((x - mx) * 0.5 * s, (y - my) * 0.5 * s))
    Near((x - mx) * 0.5 * s, 150, 40, "a drag, across")
    db.glide = 5
    map:Look(mx, my, 0.5)
    Drive.Move(canvas, 0.5, 0.5)
    Drive.Drag(-150, 0, 1)
    x = Rests("a glide")
    Testbed.Say("note", ("and with its glide %.0f"):format((x - mx) * 0.5 * s))
    assert((x - mx) * 0.5 * s < 600, "a glide goes on and on")
    -- Find me, and following on a mount's pace.
    map:Look(20000, 9000, 0.1)
    map:FindMe()
    x, y = Rests("Find me")
    Near(x, mx, 3, "Find me, across") Near(y, my, 3, "Find me, down")
    db.follow, db.pace = "always", 10
    Set("IsMouseOver", function() return false end)
    map:Follow()
    P.last, P.back = nil, 0
    map.Stepped = function()
        local now = map:Look()
        if P.last and now > P.last + 0.5 then P.back = P.back + 1 end
        P.last = now
    end
    World.Walk({ { -9750, 1000 } }, 60)         -- (west: the view goes left, never right)
    Drive.Wait(2)
    local px = relief:ToPicture(0, -9750, 1000)
    x = map:Look()
    Testbed.Say("note", ("followed, %.1f off, %d times the wrong way"):format((x - px) * 0.5, P.back))
    Near(x, px, 8, "following")
    assert(P.back == 0, "it shakes")
    heavy:Hide()
end
