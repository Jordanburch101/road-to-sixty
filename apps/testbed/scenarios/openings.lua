-- seconds: 85
-- unstopped
-- Smooth Map opened in every way there is to choose, wherever one may be (--addon for it and its assets; `opening` has what each way
-- means): in the open, in a city, in a mine, in the air, on Zephras Isle, at the world's edge and where no map knows of. Each time it
-- shows a place on the picture at once, with the character in sight where that is asked for, and doesn't move off by itself.
local P = {}
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    local indoors = false
    IsIndoors = function() return indoors end
    IsOutdoors = function() return not indoors end
    World.Stand(0, -9464, 62, 0.6)
    local db = SmoothMapDB
    db.fleet, db.flyers, db.birds, db.glow, db.hero = false, false, false, false, false
    Drive.Slash("/sm")
    Drive.Wait(1)
    Set("IsMouseOver", function() return false end)
    local canvas = SmoothMapCanvas
    local map, relief, places = canvas.map, canvas.relief, canvas.places
    local PLACES = {
        { "in the open", 0, -9464, 62 }, { "in a city", 0, -8830, 620 }, { "in a mine", 0, -9840, 150, indoors = true }, { "in the air", 1, -500, -2600, flies = true },
        { "on the isle", 2991, 3102, 1450 }, { "in the far north", 1, 11500, 1200 }, { "in the far south", 0, -14800, 400 }, { "nowhere", 0, -9464, 62, inside = true },
    }
    local wrong, n, slowest = {}, 0, 0
    local function Wrong(...) wrong[#wrong + 1] = (...):format(select(2, ...)) end
    for _, at in ipairs(PLACES) do
        for _, way in ipairs({ "auto", "me", "zoom", "zone", "always", "visible" }) do
            for _, follow in ipairs({ "off", "always" }) do
                P.what = ("%s, %s, %s"):format(at[1], way, follow)
                map:Look(28000, 9000, way == "zoom" and 0.9 or 0.4)
                WorldMapFrame:Hide()
                World.inside, World.flying, indoors = at.inside, at.flies, at.indoors or false
                World.Stand(at[2], at[3], at[4], 1)
                db.opens, db.follow = way, follow
                Drive.Wait(0.05)
                local began = debugprofilestop()
                Drive.Slash("/sm")
                slowest = math.max(slowest, debugprofilestop() - began)
                Drive.Wait(0.15)
                n = n + 1
                if not canvas:IsVisible() then
                    if not at.inside then Wrong("%s: it isn't painted", P.what) end
                    if not WorldMapFrame:IsVisible() then WorldMapFrame:Show() Drive.Wait(0.05) end
                else
                    local x, y, zoom = map:Look()
                    if not (x == x and y == y and zoom > 0) then Wrong("%s: no place", P.what) end
                    local w, h = canvas:GetSize()
                    local mx, my = relief:ToPicture(at[2], at[3], at[4])
                    local seen = mx and math.abs(mx - x) * zoom < w / 2 and math.abs(my - y) * zoom < h / 2 + 260 * zoom
                    if (way == "me" or way == "zoom" or way == "zone") and not at.inside and not seen then
                        Wrong("%s: the character is out of sight, %.0f, %.0f from %.0f, %.0f at %.2f", P.what, mx, my, x, y, zoom)
                    end
                    if way == "always" and not at.inside and follow == "off" and math.abs(x - 28000) + math.abs(y - 9000) > 5 then Wrong("%s: not where it was left", P.what) end
                    if follow == "off" then
                        Drive.Wait(0.3)
                        local x2, y2, z2 = map:Look()
                        if (math.abs(x2 - x) + math.abs(y2 - y)) * zoom > 2 or math.abs(z2 / zoom - 1) > 0.01 then Wrong("%s: it goes on by itself, from %.0f, %.0f, %.2f to %.0f, %.0f, %.2f", P.what, x, y, zoom, x2, y2, z2) end
                    end
                end
            end
        end
    end
    Testbed.Say("note", n, "openings, the slowest", ("%.0f ms"):format(slowest))
    for _, w in ipairs(wrong) do Testbed.Say("off", w) end
    World.inside = nil
    assert(#wrong == 0, #wrong .. " wrong")
end
