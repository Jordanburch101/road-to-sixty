-- seconds: 70
-- unstopped
-- Pictures of Smooth Map's icon settings (#374; --addon for it and its assets, and QuestieDB and Questie for the townsfolk):
-- --part 1 the dungeons' icons from a little way off, and a tooltip with the levels; 2 to 4 the settings' pages Icons, Townsfolk and
-- Trainers; 5 townsfolk in Goldshire, close by, with the icons larger; 6 a spirit healer in Elwynn Forest; 7 every
-- profession's trainers in Stormwind; 8 the land alone, no icons.
return function(Drive, World)
    local db = SmoothMapDB
    db.birds, db.flyers, db.glow = false, false, false
    World.Stand(0, -9464, 62, 0.6)
    if QuestieLoader then Testbed.Land.Questie(Drive) end
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, doors = canvas.map, canvas.doors
    local part = Testbed.part or 1
    if part == 1 then
        local rock, dead
        for _, d in ipairs(doors.doors) do
            if d.name == "Molten Core" then rock = d end
            if d.name == "Deadmines" then dead = d end
        end
        map:Look((rock.x + dead.x) / 2, (rock.y + dead.y) / 2, 0.16)
        Drive.Wait(1.5)
        for i = 1, doors.buttons.n do
            local b = doors.buttons[i]
            if #b.here == 1 and b.here[1] == dead then
                b:GetScript("OnEnter")(b)
                Testbed.Say("note", "tooltip on " .. dead.name, GameTooltip:NumLines() .. " lines")
            end
        end
        Drive.Wait(0.3)
    elseif part == 8 then
        -- (the land alone, every icon of ours off: a ground for pictures of icons)
        db.doors, db.flights, db.fleet, db.names, db.towns, db.hero = false, false, false, false, false, false
        local land = Testbed.Land.Now(canvas)
        local sx, sy = land(1429, 0.43, 0.655)
        local vx, vy, zoom = map:Look()
        local cx, cy = canvas:GetCenter()
        local s = canvas:GetEffectiveScale()
        map:Look(vx + (sx / s - cx) / zoom, vy - (sy / s - cy) / zoom, 3.5)
        Drive.Wait(1)
    elseif part == 7 then
        -- (every profession's trainers and the pet trainers, in Stormwind)
        for _, k in ipairs(canvas.folk.KINDS) do if k.prof or k.key == "petTrainer" then db["folk_" .. k.key] = true end end
        db.declutter, db.iconSize = false, 1.4
        local from = GetTime()
        while canvas.folk.made.alchemy ~= true and GetTime() - from < 30 do Drive.Wait(0.5) end
        local land = Testbed.Land.Now(canvas)
        local sx, sy = land(1453, 0.5, 0.5)
        local vx, vy, zoom = map:Look()
        local cx, cy = canvas:GetCenter()
        local s = canvas:GetEffectiveScale()
        map:Look(vx + (sx / s - cx) / zoom, vy - (sy / s - cy) / zoom, 0.9)
        Drive.Wait(1)
        local kinds = {}
        for key, cell in pairs(canvas.folk.entries) do
            for _, c in pairs(cell) do for _, e in ipairs(c) do if e.button and e.button:IsVisible() then kinds[key] = (kinds[key] or 0) + 1 end end end
        end
        local list = {}
        for key, n in pairs(kinds) do list[#list + 1] = key .. " " .. n end
        table.sort(list)
        Testbed.Say("note", table.concat(list, ", "))
        -- (where each enchanting trainer's sign is on the screen, to look at it closely)
        for _, c in pairs(canvas.folk.entries.enchanting or {}) do
            for _, e in ipairs(c) do
                if e.button and e.button:IsVisible() then
                    local bx, by = e.button:GetCenter()
                    local sc = e.button:GetEffectiveScale()
                    Testbed.Say("note", ("enchanting at %.0f, %.0f, %s"):format(bx * sc, by * sc, tostring(e.button.art:GetAtlas())))
                end
            end
        end
    elseif part == 6 then
        -- (a spirit healer: the one nearest Goldshire)
        db.folk_spirit = true
        local from = GetTime()
        while canvas.folk.made.spirit ~= true and GetTime() - from < 30 do Drive.Wait(0.5) end
        -- (the character stands in Goldshire)
        local gx, gy = map:Me()
        local best, far
        for _, cell in pairs(canvas.folk.entries.spirit) do
            for _, e in ipairs(cell) do
                local d = (e.x - gx) ^ 2 + (e.y - gy) ^ 2
                if e.map == 1429 and (not far or d < far) then best, far = e, d end
            end
        end
        map:Look(best.x, best.y, 2.5)
        Drive.Wait(1)
        Testbed.Say("note", ("spirit healer at %.0f, %.0f; %d shown"):format(best.x, best.y, canvas.folk.many))
    elseif part <= 4 then
        canvas.settings:Toggle()
        Drive.Wait(0.3)
        canvas.settings.panel.Turn(part + 3)
        Drive.Wait(0.3)
    else
        for _, key in ipairs({ "vendor", "repair", "innkeeper", "banker", "mailbox", "classTrainer", "cooking", "otherTrainer" }) do db["folk_" .. key] = true end
        db.iconSize = 1.4
        local land = Testbed.Land.Now(canvas)
        local from = GetTime()
        while canvas.folk.made.vendor ~= true and GetTime() - from < 30 do Drive.Wait(0.5) end
        Testbed.Say("note", ("made after %.1f s"):format(GetTime() - from))
        local sx, sy = land(1429, 0.43, 0.655)
        local vx, vy, zoom = map:Look()
        local cx, cy = canvas:GetCenter()
        local s = canvas:GetEffectiveScale()
        map:Look(vx + (sx / s - cx) / zoom, vy - (sy / s - cy) / zoom, 3.5)
        Drive.Wait(1)
        Testbed.Say("note", ("looked after %.1f s, %d shown"):format(GetTime() - from, canvas.folk.many))
    end
end
