-- seconds: 120
-- unstopped
-- Smooth Map's townsfolk (#374; --addon for it, its assets, QuestieDB and Questie): each kind is made from Questie's database
-- once it is on, every icon lies where Questie puts that NPC (the land's own pictures say where that is, not Smooth Map), with
-- its name on hover; with declutter none lies on another, nor on a dungeon's or flight master's; the size follows the setting.
-- --part 1 Goldshire, 2 Stormwind's Trade District, 3 Ironforge (on its floor: not compared with the land over it), 4 Goldshire
-- with QuestieDB alone (--addon for it, not Questie), 5 and 6 Goldshire and Stormwind with neither: the list
-- that comes with Smooth Map; 7 the same with a Questie that can't be read.
local PLACES = { { 1429, 0.42, 0.65, 3 }, { 1453, 0.62, 0.70, 3 }, { 1455, 0.30, 0.60, 2.4 }, { 1429, 0.42, 0.65, 3 }, { 1429, 0.42, 0.65, 3 }, { 1453, 0.62, 0.70, 3 }, { 1429, 0.42, 0.65, 3 } }
return function(Drive, World)
    -- (--part 4: Goldshire with QuestieDB alone, without Questie)
    local alone, ours = Testbed.part == 4, (Testbed.part or 1) >= 5
    assert(SlashCmdList.SMOOTHMAP and (ours or QuestieLoader or alone and LibQuestieDB), "give Smooth Map, QuestieDB and Questie with --addon")
    assert(not ours or not QuestieLoader and not LibQuestieDB, "parts 5 to 7 are for a player without Questie")
    if Testbed.part == 7 then QuestieLoader = { ImportModule = function() error("not the Questie we know") end } end
    local db = SmoothMapDB
    db.birds, db.flyers, db.glow, db.mist, db.clouds = false, false, false, 0, 0
    for _, key in ipairs({ "vendor", "repair", "innkeeper", "banker", "mailbox", "auctioneer", "classTrainer", "alchemy", "cooking", "spirit", "otherTrainer" }) do db["folk_" .. key] = true end
    db.declutter = false
    World.Stand(0, -9464, 62, 0.6)
    if not (alone or ours) then Testbed.Land.Questie(Drive) end
    Drive.Slash("/sm")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, folk = canvas.map, canvas.folk
    local place = PLACES[Testbed.part or 1] or PLACES[1]
    local function Go()
        local land = Testbed.Land.Now(canvas)
        local sx, sy = land(place[1], place[2], place[3])
        -- (the place on the picture: the middle of the view moved by how far off that is on the screen)
        local vx, vy, zoom = map:Look()
        local cx, cy = canvas:GetCenter()
        local s = canvas:GetEffectiveScale()
        map:Look(vx + (sx / s - cx) / zoom, vy - (sy / s - cy) / zoom, place[4])
        Drive.Wait(0.5)
    end
    Go()
    local from = GetTime()
    while not (folk.made.vendor == true and folk.made.spirit == true) and GetTime() - from < 10 do Drive.Wait(0.1) end
    assert(folk.made.vendor == true, "the vendors were never made")
    -- (ours at once, then Questie's in their place)
    while not ours and not (folk.theirs.vendor and folk.theirs.spirit) and GetTime() - from < 60 do Drive.Wait(0.5) end
    assert(ours or folk.theirs.vendor, "Questie's never took the place of ours")
    if Testbed.part == 7 then Drive.Wait(5) end
    assert(not ours or not folk.theirs.vendor and folk.made.vendor == true and next(folk.entries.vendor), "ours are gone")
    -- (those Questie lacks stay when its own come, and trainers stay ours with QuestieDB alone)
    local extra
    for _, cell in pairs(folk.entries.vendor) do for _, e in ipairs(cell) do extra = extra or e.info.name == "Lieutenant Karter" end end
    assert(extra, "who Questie lacks is gone")
    assert(not alone or folk.theirs.classTrainer == false and next(folk.entries.classTrainer), "QuestieDB alone has taken the trainers over")
    assert(not folk.theirs.mailbox and next(folk.entries.mailbox), "the mailboxes aren't ours")
    if alone or ours then
        local boxes = 0
        for _, cell in pairs(folk.entries.mailbox or {}) do boxes = boxes + #cell end
        Testbed.Say("note", "without Questie: " .. boxes .. " mailboxes")
        assert(boxes > 20, "no mailboxes of our own")
    end
    local cost = folk.cost
    Testbed.Say("note", ("made in %.1f s: %d frames, the longest %.0f ms, %.0f ms in all"):format(GetTime() - from, cost.chunks, cost.most, cost.all))
    local n = 0
    for _, all in pairs(folk.entries) do for _, cell in pairs(all) do n = n + #cell end end
    assert(n > 500, "only " .. n .. " townsfolk")
    Go()
    Drive.Wait(0.5)
    assert(folk.many > 5, "only " .. folk.many .. " in view")
    -- Where Questie has them, on the land (not in a city under it).
    local land = Testbed.Land.Now(canvas)
    local worst, worstName, compared = 0, "", 0
    local buttons = {}
    for _, all in pairs(folk.entries) do
        for _, cell in pairs(all) do
            for _, e in ipairs(cell) do
                if e.button and e.button:IsVisible() then
                    buttons[#buttons + 1] = e.button
                    if not canvas.places:Town(e.map) then
                        local wx, wy = land(e.map, e.mx, e.my)
                        local bx, by = e.button:GetCenter()
                        local s = e.button:GetEffectiveScale()
                        local off = math.sqrt((bx * s - wx) ^ 2 + (by * s - wy) ^ 2)
                        compared = compared + 1
                        if off > worst then worst, worstName = off, e.info.name end
                    end
                end
            end
        end
    end
    Testbed.Say("note", ("%d shown, %d compared, worst %.1f px (%s)"):format(#buttons, compared, worst, worstName))
    assert(worst < 3, ("%s is %.1f pixels from its place"):format(worstName, worst))
    -- A tooltip with its name, and no clicks: those are the map's.
    local b = buttons[1]
    assert(b:IsMouseMotionEnabled() and not b:IsMouseClickEnabled(), "a townsfolk icon takes clicks")
    b:GetScript("OnEnter")(b)
    assert(GameTooltip:IsVisible() and GameTooltip:NumLines() >= 2, "no tooltip")
    b:GetScript("OnLeave")(b)
    -- Larger as chosen.
    local before = b:GetWidth()
    db.iconSize = 2
    map:Refresh()
    Drive.Wait(0.2)
    assert(math.abs(b:GetWidth() - 2 * before) < 0.5 or not b:IsVisible(), ("2x is %.1f, from %.1f"):format(b:GetWidth(), before))
    db.iconSize = 1
    -- Apart: none on another, nor on a dungeon's or a flight master's.
    db.declutter = true
    map:Refresh()
    Drive.Wait(0.2)
    local shown = {}
    for _, all in pairs(folk.entries) do
        for _, cell in pairs(all) do
            for _, e in ipairs(cell) do if e.button and e.button:IsVisible() then shown[#shown + 1] = e.button end end
        end
    end
    for i = 1, #shown do
        local ax, ay = shown[i]:GetCenter()
        for k = i + 1, #shown do
            local bx, by = shown[k]:GetCenter()
            local need = (shown[i]:GetWidth() + shown[k]:GetWidth()) * 0.38
            assert(math.abs(ax - bx) >= need or math.abs(ay - by) >= need, "two lie on one another")
        end
    end
    Testbed.Say("note", ("apart: %d of %d"):format(#shown, #buttons))
    -- From far off, with all from the whole world on: no more than so many, and what it costs to lay the map out.
    local function Cost()
        local began = debugprofilestop()
        for _ = 1, 10 do map:Refresh() end
        return (debugprofilestop() - began) / 10
    end
    Testbed.Say("note", ("close by: %d shown, %.1f ms a layout"):format(folk.many, Cost()))
    for _, k in ipairs(folk.KINDS) do db["folk_" .. k.key .. "_was"], db["folk_" .. k.key] = db["folk_" .. k.key], false end
    Drive.Wait(0.3)
    Testbed.Say("note", ("close by, none on: %.1f ms a layout"):format(Cost()))
    for _, k in ipairs(folk.KINDS) do db["folk_" .. k.key], db["folk_" .. k.key .. "_was"] = db["folk_" .. k.key .. "_was"], nil end
    local vx, vy = map:Look()
    map:Look(vx, vy, 0.12)
    Drive.Wait(0.5)
    Testbed.Say("note", ("from far off: %d shown, %.1f ms a layout"):format(folk.many, Cost()))
    assert(folk.many == 0, "townsfolk from far off")
    -- Icons from the whole world: never townsfolk further out than their own, as OpenMap.
    db.iconsFrom = 1
    Drive.Wait(0.3)
    assert(folk.many == 0, "townsfolk from far off with icons from the whole world")
    local n = 0
    for _, k in ipairs(folk.KINDS) do for _, cell in pairs(folk.entries[k.key] or {}) do n = n + #cell end end
    Testbed.Say("note", n .. " made in all")
    assert(folk.many <= 300, folk.many .. " shown at once")
    db.iconsFrom = 0
    -- Off: gone.
    for _, k in ipairs(folk.KINDS) do db["folk_" .. k.key] = false end
    map:Refresh()
    Drive.Wait(0.2)
    assert(folk.many == 0, "still there when all are off")
    for _, key in ipairs({ "vendor", "repair", "innkeeper", "banker", "mailbox", "auctioneer", "classTrainer", "alchemy", "cooking", "spirit", "otherTrainer" }) do db["folk_" .. key] = true end
    map:Refresh()
    Drive.Wait(0.5)
end
