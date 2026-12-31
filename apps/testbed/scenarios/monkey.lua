-- seconds: 62
-- unstopped
-- Smooth Map in the hands of somebody who tries everything (--addon for it and its assets): wheel, drags, clicks, the settings, the window,
-- the character walking, riding, flying and taken elsewhere, other maps, fights, a group, on and off, in an order made up from
-- SEED (--part). After every few of them the view has to be a place on the picture and come to rest, and what is on the map has to lie on it.
local SEED = Testbed.part
-- (by a function of its own: the simulator loses a local of whoever sets a field of a frame)
local function Set(field, value) SmoothMapCanvas[field] = value end
return function(Drive, World)
    local state = SEED * 7919 + 17
    local function R(n) state = (state * 1103515245 + 12345) % 2147483648 return math.floor(state / 65536) % n + 1 end
    local function U() return (R(1000) - 0.5) / 1000 end
    local function Pick(list) return list[R(#list)] end
    World.Stand(0, -9464, 62, 0.6)
    local mounted, fights = false, false
    local size = 0
    IsMounted = function() return mounted end
    local Fights = InCombatLockdown
    InCombatLockdown = function() return fights end
    GetNumGroupMembers = function() return size end
    IsInRaid = function() return size > 5 end
    local best, spot = C_Map.GetBestMapForUnit, C_Map.GetPlayerMapPosition
    C_Map.GetBestMapForUnit = function(unit) if unit == "player" then return best(unit) end return size > 0 and Pick({ 1429, 1413, 1436 }) or nil end
    C_Map.GetPlayerMapPosition = function(id, unit) if unit == "player" then return spot(id, unit) end return R(3) > 1 and CreateVector2D(U(), U()) or nil end
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas, db = SmoothMapCanvas, SmoothMapDB
    local map, relief, world = canvas.map, canvas.relief, WorldMapFrame
    local function Over()
        local x, y = GetCursorPosition()
        local s = canvas:GetEffectiveScale()
        return canvas:IsVisible() and x / s > canvas:GetLeft() and x / s < canvas:GetRight() and y / s > canvas:GetBottom() and y / s < canvas:GetTop()
    end
    Set("IsMouseOver", Over)
    local ZONES = {}
    for id, m in pairs(Testbed.Maps) do if m.type == 3 then ZONES[#ZONES + 1] = id end end
    table.sort(ZONES)
    local RANGES = { close = { 0, 8 }, wait = { 5, 20 }, leash = { 0, 45 }, pace = { 1, 10 }, ahead = { 0, 40 }, step = { 1, 10 }, glide = { 0, 10 }, find = { 0, 10 } }
    local TICKS = { "inside", "gears", "window", "names", "towns", "fleet", "flights", "doors", "glow", "flyers", "hero" }
    local KINDS = { opens = { "auto", "me", "zoom", "zone", "always", "visible" }, follow = { "off", "idle", "always" }, wheel = { "pointer", "me", "middle" } }
    local STRONG = { "water", "mist", "clouds", "whirl", "lights", "night", "slopes" }
    local did, n = {}, 0
    local acts = {
        { 14, "wheel", function() if not canvas:IsVisible() then return end Drive.Move(canvas, U(), U()) Drive.Wheel(R(2) == 1 and R(4) or -R(4)) end },
        { 14, "drag", function() if not canvas:IsVisible() then return end Drive.Move(canvas, U(), U()) Drive.Drag(R(600) - 300, R(400) - 200, 0.15) end },
        { 6, "click", function() if not canvas:IsVisible() then return end Drive.Move(canvas, U(), U()) Drive.Press("LeftButton") Drive.Release("LeftButton") end },
        { 5, "right click", function() if not canvas:IsVisible() then return end Drive.Move(canvas, U(), U()) Drive.Press("RightButton") Drive.Release("RightButton") end },
        { 4, "point", function() if not canvas:IsVisible() then return end Drive.Move(canvas, U(), U()) Drive.Wait(0.3) end },
        { 10, "slider", function() local k = Pick({ "close", "wait", "leash", "pace", "ahead", "step", "glide", "find" }) local r = RANGES[k] db[k] = r[1] + R(r[2] - r[1] + 1) - 1 map:Refresh() return k .. "=" .. db[k] end },
        { 8, "tick", function() local k = Pick(TICKS) db[k] = not db[k] map:Refresh() return k .. "=" .. tostring(db[k]) end },
        { 8, "choice", function() local k = Pick({ "opens", "follow", "follow", "wheel" }) db[k] = Pick(KINDS[k]) if k == "follow" then map:Follow() end map:Refresh() return k .. "=" .. db[k] end },
        { 4, "strength", function() local k = Pick(STRONG) db[k] = Pick({ 0, 0.05, 0.5, 1 }) map:Refresh() return k .. "=" .. db[k] end },
        { 4, "hour", function() db.time, db.hour = Pick({ "hour", "hour", "server", "cycle" }), U() * 24 end },
        { 3, "settings", function() if canvas:IsVisible() then canvas.settings:Toggle() if canvas.settings.panel then canvas.settings.panel.Turn(R(canvas.settings.panel.pages)) end end end },
        { 6, "go", function() local r = Testbed.Maps[Pick(ZONES)][1] World.Stand(r[1], r[2] + (r[4] - r[2]) * U(), r[3] + (r[5] - r[3]) * U(), U() * 6.28) return tostring(World.map) end },
        { 5, "walk", function() World.Walk({ { World.x + R(200) - 100, World.y + R(200) - 100 } }, 300) end },
        { 5, "ride", function() mounted = not mounted return tostring(mounted) end },
        { 3, "fly", function() World.flying = not World.flying return tostring(World.flying) end },
        { 5, "map", function() local id = Pick({ 947, 1414, 1415, 1459, 2521, 2524, Pick(ZONES), Pick(ZONES), Pick(ZONES) }) C_Map.OpenWorldMap(id) return tostring(id) end },
        { 4, "close", function() world:Hide() Drive.Wait(0.1) if R(2) == 1 then Drive.Slash("/sm") else world:Show() end end },
        { 2, "off", function() Drive.Slash("/sm off") Drive.Wait(0.1) Drive.Slash("/sm on") end },
        { 3, "large", function() if world:IsVisible() then if world:IsMaximized() then world:HandleUserActionMinimizeSelf() else world:HandleUserActionMaximizeSelf() end end end },
        { 3, "size", function()
            if not world:IsVisible() or canvas.window.other or not db.window then return end
            Drive.Move(world.BorderFrame, 0.5, 0.998) Drive.Drag(0, R(200) - 100, 0.1)
            Drive.Move(world.BorderFrame, 0.998, 0.5) Drive.Drag(R(300) - 150, 0, 0.1)
        end },
        { 3, "fight", function() fights = not fights return tostring(fights) end },
        { 3, "group", function() size = Pick({ 0, 3, 5, 12 }) canvas:GetScript("OnEvent")(canvas) return tostring(size) end },
        { 3, "find me", function() if canvas:IsVisible() then map:FindMe() end end },
        { 2, "nowhere", function() World.inside = not World.inside return tostring(World.inside) end },
        { 1, "news", function() Drive.Slash("/sm changes") end },
        { 1, "report", function() Drive.Slash("/sm report") end },
    }
    local all = 0
    for _, a in ipairs(acts) do all = all + a[1] end
    local function Say(why)
        local from = math.max(1, #did - 14)
        error(("seed %d, after %d: %s. Before it: %s"):format(SEED, n, why, table.concat(did, ", ", from)), 0)
    end
    local function Sane(resting)
        local x, y, zoom, still = map:Look()
        if x ~= x or y ~= y or zoom ~= zoom or math.abs(x) == math.huge then Say("no place") end
        if not canvas:IsVisible() then return true end
        if not resting then return still end         -- (sized a moment ago, it is laid out in the next frame)
        local w, h = canvas:GetSize()
        local least = w / relief.width
        if zoom < least * 0.999 or zoom > 6.001 then Say(("zoom %.4f, least %.4f"):format(zoom, least)) end
        if x - w / 2 / zoom < -2 or x + w / 2 / zoom > relief.width + 2 then Say(("over the side: %.0f of %d at %.3f"):format(x, relief.width, zoom)) end
        if h / zoom <= relief.height and (y - h / 2 / zoom < -2 or y + h / 2 / zoom > relief.height + 2) then Say(("over the top or the bottom: %.0f at %.3f"):format(y, zoom)) end
        return still
    end
    -- What there is of the character: at their place, by the map's own reckoning of where that is on the screen.
    local You
    function You(again)
        if not canvas:IsVisible() or World.inside or World.flying or db.hero then return end
        local at = { relief:ToPicture(World.c, World.x, World.y) }
        if not at[1] or not map.arrow:IsShown() then
            if at[1] and db.on and not map.arrow:IsShown() then Say("no arrow") end
            return
        end
        local s = map.arrow:GetEffectiveScale()
        local ax, ay = map.arrow:GetCenter()
        local x, y = map:OnScreen(at[1], at[2])
        local _, _, zoom = map:Look()
        -- (in a cave or on a bridge they stand elsewhere than on the land: as far as those go)
        -- (looked up ten times a second: on a busy computer that may not have been yet)
        if not again and (math.abs(ax * s - x) > 3 + 60 * zoom or math.abs(ay * s - y) > 3 + 250 * zoom) then
            Drive.Wait(0.5)
            return You(true)
        end
        if math.abs(ax * s - x) > 3 + 60 * zoom or math.abs(ay * s - y) > 3 + 250 * zoom then Say(("the arrow is %.0f, %.0f from its place at %.2f"):format(ax * s - x, ay * s - y, zoom)) end
    end
    local from, counts = GetTime(), {}
    while GetTime() - from < 45 do
        for _ = 1, R(5) do
            local roll = R(all)
            for _, a in ipairs(acts) do
                roll = roll - a[1]
                if roll <= 0 then
                    n = n + 1
                    counts[a[2]] = (counts[a[2]] or 0) + 1
                    did[#did + 1] = a[2]
                    local more = a[3]()
                    if more then did[#did] = a[2] .. " " .. more end
                    break
                end
            end
            Sane()
        end
        -- It comes to rest. (After them on their way it goes on: they stand still now.)
        local began = GetTime()
        while not Sane() do
            Drive.Wait(0.1)
            if GetTime() - began > 6 then Say("it doesn't come to rest") end
        end
        Drive.Wait(0.35)
        Sane(true)
        You()
        if not world:IsVisible() then fights = false Drive.Slash("/sm") Drive.Wait(0.2) if not world:IsVisible() then Say("it doesn't open") end end
    end
    local out = {}
    for k, v in pairs(counts) do out[#out + 1] = k .. " " .. v end
    table.sort(out)
    Testbed.Say("note", "seed", SEED, n, "things done:", table.concat(out, ", "))
    InCombatLockdown = Fights
end
