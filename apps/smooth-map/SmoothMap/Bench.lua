local _, ns = ...

-- Developer only: what the painted map costs in the game itself. /sm bench opens it and goes through some places, by day
-- and by night, at rest and on the move, then takes away one thing after another at one of them. For each it says how long
-- a frame took, on the mean and for the slowest of each hundred, and how much of that was this addon's own code; the
-- rest of what a scene costs over the flat map's is the graphics card's. A frame can't be shorter than the game's limit
-- on frames a second allows, so that is said too. The lines go to the chat and to SmoothMapDB.bench. The settings are
-- left alone: while it runs, the map goes by a copy of them. (tests/bench.lua counts the same work out of the game.)

local Bench = {}
ns.Bench = Bench

local SETTLES, LASTS = 1.8, 3   -- seconds a scene is there before it is measured, and while it is
-- what it is called, the hour, a place in the world (continent, x, y), the zoom, how it moves, and what is changed
local ELWYNN, STORMWIND, BOOTY, STEPPES = { 0, -9464, 62 }, { 0, -8830, 620 }, { 0, -14300, 480 }, { 0, -7900, -1600 }
local SCENES = {
    { "the game's own map", 12, ELWYNN, 0.6, nil, { on = false } },
    { "Elwynn, noon", 12, ELWYNN, 0.6 },
    { "Elwynn, night", 23, ELWYNN, 0.6 },
    { "Stormwind close, night", 23, STORMWIND, 1.8 },
    { "Booty Bay, noon", 12, BOOTY, 0.8 },
    { "Burning Steppes, night", 23, STEPPES, 0.5 },
    { "the Maelstrom, noon", 12, { x = 29300, y = 15700 }, 0.25 },
    { "all of it, noon", 12, { x = 23296, y = 11953 }, 0.03 },
    { "a continent, ten in the air", 12, { x = 38000, y = 15000 }, 0.25 },
    { "the same without them", 12, { x = 38000, y = 15000 }, 0.25, nil, { flyers = false } },
    { "a drag, noon", 12, ELWYNN, 0.6, "drag" },
    { "a drag, night", 23, ELWYNN, 0.6, "drag" },
    { "zooming, noon", 12, ELWYNN, 0.6, "zoom" },
    { "Elwynn, night, no water", 23, ELWYNN, 0.6, nil, { water = 0 } },
    { "Elwynn, night, no mist", 23, ELWYNN, 0.6, nil, { mist = 0, clouds = 0 } },
    { "Elwynn, night, no lights", 23, ELWYNN, 0.6, nil, { lights = 0 } },
    { "Elwynn, night, no slopes", 23, ELWYNN, 0.6, nil, { slopes = 0 } },
    { "Elwynn, night, no boats", 23, ELWYNN, 0.6, nil, { fleet = false } },
}

local runner, own, step         -- the frame that runs it, the player's settings, and the map's own work for each frame
local at, since, spent, times, worked, lines, x, y

local function Say(text)
    lines[#lines + 1] = text
    ns.Print(text)
end

local function Set(scene)
    for key, value in pairs(own) do ns.db[key] = value end
    ns.db.on, ns.db.time, ns.db.hour = true, "hour", scene[2]
    for key, value in pairs(scene[6] or {}) do ns.db[key] = value end
    ns.Map:Switch()
    ns.Living.light = nil       -- (the hour's light at once)
    local place = scene[3]
    x, y = place.x, place.y
    if not x then x, y = ns.Relief:ToPicture(place[1], place[2], place[3]) end
    if ns.db.on then ns.Map:Look(x, y, scene[4]) end
    since, times, worked = 0, {}, 0
end

local function Stop(why)
    runner:Hide()
    SmoothMapCanvas:SetScript("OnUpdate", step)
    ns.db = own
    ns.Living.light = nil
    ns.Map:Switch()
    ns.Map:Refresh()
    if why then return ns.Print("The measuring was stopped: " .. why) end
    own.bench = table.concat(lines, "\n")
    ns.Print("Done. Kept in SmoothMapDB.bench once you log out or /reload.")
end

local function Step(_, elapsed)
    if not WorldMapFrame:IsShown() then return Stop("the map was closed.") end
    if InCombatLockdown() then return Stop("you are in combat.") end
    local scene = SCENES[at]
    since = since + elapsed
    -- (moving the map is our work too, and most of it in these scenes, but is done here and not in the map's own frame)
    local began = debugprofilestop()
    if scene[5] == "drag" then
        ns.Map:Look(x + 700 * math.sin(since * 1.4), y + 300 * math.sin(since * 0.9), scene[4])
    elseif scene[5] == "zoom" then
        ns.Map:Look(x, y, scene[4] * 6 ^ (0.5 * math.cos(since * 1.6) - 0.5))
    end
    spent = spent + debugprofilestop() - began
    if since < SETTLES then
        spent = 0
        return
    end
    times[#times + 1] = elapsed * 1000
    worked, spent = worked + spent, 0
    if since < SETTLES + LASTS then return end
    local sum = 0
    for _, t in ipairs(times) do sum = sum + t end
    table.sort(times)
    Say(("%s: %.2f ms a frame (%.0f a second), slowest of a hundred %.1f ms, our code %.3f ms"):format(scene[1], sum / #times,
        1000 * #times / sum, times[math.ceil(#times * 0.99)], worked / #times))
    at = at + 1
    if SCENES[at] then Set(SCENES[at]) else Stop() end
end

function Bench:Start()
    if InCombatLockdown() then return ns.Print("Not in combat.") end
    if runner and runner:IsShown() then return end
    if not WorldMapFrame:IsShown() then ns.Map:Toggle() end
    if not SmoothMapCanvas then return ns.Print("The painted map did not open.") end
    own, lines, at, spent = ns.db, {}, 1, 0
    ns.db = {}
    step = SmoothMapCanvas:GetScript("OnUpdate")
    SmoothMapCanvas:SetScript("OnUpdate", function(...)
        local began = debugprofilestop()
        step(...)
        spent = spent + debugprofilestop() - began
    end)
    runner = runner or CreateFrame("Frame")
    runner:SetScript("OnUpdate", Step)
    local wide, high = GetPhysicalScreenSize()
    Say(("%s, %s: screen %d x %d, limit %s frames a second%s"):format(date("%Y-%m-%d %H:%M"), (GetBuildInfo()), wide, high,
        GetCVarBool("useMaxFPS") and GetCVar("maxFPS") or "no", GetCVar("vsync") == "1" and ", and the screen's own" or ""))
    ns.Print(("Measuring for %d seconds: leave the mouse and the map alone."):format(#SCENES * (SETTLES + LASTS)))
    Set(SCENES[1])
    runner:Show()
end
