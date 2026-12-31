-- seconds: 60
-- unstopped
-- The zone under the pointer lights up on Smooth Map (--addon for it and its assets): the land, and its levels under its name. It
-- goes out as the pointer leaves, comes for the next, and not at all with the setting off, on a zone only passed over, or once the
-- zone is all one sees. (The simulated client takes zones for boxes, so whether the shapes are the game's is told by its
-- highlights, not here.)
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.fleet, SmoothMapDB.flyers, SmoothMapDB.birds = false, false, false
    Drive.Slash("/sm") Drive.Slash("/sm time 23")
    Drive.Wait(1)
    SmoothMapCanvas.IsMouseOver = function() return true end
    local canvas = SmoothMapCanvas
    local map, glow, names = canvas.map, canvas.glow, canvas.names
    local ELWYNN, WESTFALL = 1429, 1436
    -- The pointer to a place of the picture.
    local function Point(x, y)
        local vx, vy, zoom = map:Look()
        Drive.Move(canvas, 0.5 + (x - vx) * zoom / canvas:GetWidth(), 0.5 + (y - vy) * zoom / canvas:GetHeight())
    end
    local function On() return glow.now and glow.now.map end
    map:Look(39750, 17100, 0.17)
    Drive.Wait(0.6)
    Point(40000, 17450)
    Drive.Wait(0.3)
    assert(On() == ELWYNN, "Elwynn doesn't light up: " .. tostring(On()))
    local light = glow.now
    -- (a frame or two: on a busy PC one may take half a second)
    for _ = 1, 4 do if light.passes[1].shown == 0 then Drive.Wait(0) end end
    assert(light.passes[1].shown > 0, "its land gives no light")
    Drive.Wait(2)
    assert(names.below and names.below:IsShown() and names.below:GetText():find("1\226\128\14710"), "its levels aren't under its name")
    -- Passed over quickly, a zone stays dark; and the light goes as the pointer does.
    Point(38000, 18500)
    Drive.Wait(0.05)
    assert(On() == nil, "it lights up at once")
    Drive.Wait(1)
    assert(On() == WESTFALL or On() ~= ELWYNN, "Elwynn is lit still")
    assert(light.map ~= ELWYNN, "Elwynn's light hasn't gone out")
    -- Off by its setting.
    SmoothMapDB.glow = false
    Drive.Wait(0.7)
    for _, l in ipairs(glow.lights) do assert(not l.map, "it is switched off, and lit") end
    SmoothMapDB.glow = true
    -- So close that the zone is all there is, none.
    map:Look(40000, 17450, 2)
    Drive.Wait(0.8)
    Point(40000, 17450)
    Drive.Wait(0.8)
    assert(not glow.now or glow.now.passes[1].shown < 0.02, "it glows from close by")
    -- The snow west of Dun Morogh is past its own map's edge: it is Dun Morogh all the same, there and to a click.
    for _, y in ipairs({ -480, 1700, 1950 }) do
        local px, py = canvas.relief:ToPicture(0, -4900, y)
        map:Look(px + 200, py + 100, 0.17)
        Drive.Wait(0.4)
        Point(px, py)
        Drive.Wait(1)
        assert(On() == 1426 and map:Zone(px, py) == 1426, y .. " in Dun Morogh's snow: lit " .. tostring(On()) .. ", clicked " .. tostring(map:Zone(px, py)))
    end
    -- A city without a shape is itself, to a click and to the game's map beneath, and lights nothing up around it.
    local IRONFORGE = 1455
    local px, py = canvas.relief:ToPicture(0, -4860, -1100)
    World.Stand(0, -4860, -1100)
    map:Look(px + 100, py + 100, 0.17)
    Drive.Wait(0.4)
    Point(px, py)
    Drive.Wait(1)
    assert(map:Zone(px, py) == IRONFORGE and not On(), "in Ironforge: clicked " .. tostring(map:Zone(px, py)) .. ", lit " .. tostring(On()))
    C_Map.OpenWorldMap(IRONFORGE)
    Drive.Wait(0.3)
    map:Look(px, py, 0.6)
    Drive.Move(canvas, 0.5, 0.5)
    Drive.Wait(4)
    assert(WorldMapFrame:GetMapID() == IRONFORGE, "the game's map left the city for " .. WorldMapFrame:GetMapID())
    -- For the picture: settled, by night.
    map:Look(39750, 17100, 0.17)
    Drive.Wait(0.3)
    Point(40000, 17450)
    Drive.Wait(2.4)
    -- Under the fog of war (assets with it) the paper lights up, over the paper; with all of it uncovered there is none of that.
    if SmoothMapAssets.fog then
        local function Papers()
            local n = 0
            for _ in pairs(glow.now.papers[1].active) do n = n + 1 end
            return n
        end
        Drive.Slash("/sm fog all")
        Drive.Wait(1)
        assert(On() == ELWYNN and Papers() > 0 and glow.now.papers[1].shown > 0, "the paper over Elwynn gives no light")
        assert(glow.now.papers[1].parent:GetFrameLevel() > next(canvas.fog.shown).tex:GetParent():GetFrameLevel(), "its light is under the paper")
        Testbed.Say("note", ("Elwynn under paper: %d pieces lit"):format(Papers()))
        Drive.Slash("/sm fog none")
        Drive.Wait(1)
        assert(Papers() == 0, "paper that is gone is lit")
    end
    -- Zephras Isle, which hangs over mist: lit from its cliffs, lakes and gardens, not from the mist nor from the sea.
    for what, at in pairs({ west = { 27720, 8540, 2521 }, south = { 28840, 10140, 2521 }, east = { 29900, 9340, 2521 }, lake = { 28920, 8820, 2521 }, garden = { 29340, 10160, 2521 },
        mist = { 27520, 9940 }, below = { 28320, 10540 }, beyond = { 30360, 9740 }, over = { 29000, 7580 } }) do
        map:Look(at[1] + 200, at[2] + 100, 0.2)
        Drive.Wait(0.4)
        Point(at[1], at[2])
        Drive.Wait(1)
        assert(On() == at[3], "Zephras Isle, " .. what .. ": lit " .. tostring(On()))
    end
end
