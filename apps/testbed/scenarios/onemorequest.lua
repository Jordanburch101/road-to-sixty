-- seconds: 70
-- unstopped
-- Smooth Map with OneMoreQuest (each --addon: Smooth Map, its assets, QuestieDB and OneMoreQuest, the real ones). It hangs its marks,
-- areas and lines in layers of its own over the map, two and three deep. Each is looked at on the flat map first, and then has to lie on
-- the same place of the land, near and far; and what a quest had there has to go with the quest.
-- (The run ends in FAILED for an error of the simulator's own, "bad argument #1 to 'rawget'"; look for "failed" said by itself.)
return function(Drive, World)
    assert(SlashCmdList.SMOOTHMAP and OneMoreQuestAPI, "give Smooth Map, its assets, QuestieDB and OneMoreQuest with --addon")
    -- A log of two quests of Elwynn: kobolds in the Fargodeep Mine and the Jasperlode Mine, and gnolls and murlocs.
    local log = { 60, 11 }
    local titles = { [60] = "Kobold Candles", [11] = "Riverpaw Gnoll Bounty" }
    local Q, done = C_QuestLog, {}
    local function At(id) for i, q in ipairs(log) do if q == id then return i end end end
    Q.GetNumQuestLogEntries = function() return #log, #log end
    Q.GetInfo = function(i) return log[i] and { title = titles[log[i]], questID = log[i], questLogIndex = i, level = 8, difficultyLevel = 8, suggestedGroup = 0, isHeader = false, isHidden = false } end
    Q.GetLogIndexForQuestID = At
    Q.IsOnQuest = function(id) return At(id) ~= nil end
    Q.GetTitleForQuestID = function(id) return titles[id] end
    Q.GetQuestObjectives = function(id) return At(id) and { { text = "Thing: 0/8", type = "item", finished = done[id] == true, numFulfilled = done[id] and 8 or 0, numRequired = 8 } } or {} end
    Q.IsComplete, Q.IsFailed = function(id) return done[id] == true end, function() return false end
    Q.GetQuestDifficultyLevel, Q.GetSuggestedGroupSize, Q.GetTimeAllowed = function() return 8 end, function() return 0 end, function() end
    Q.GetNumQuestWatches = function() return #log end
    Q.GetQuestIDForQuestWatchIndex = function(i) return log[i] end
    local function Told() for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_WATCH_LIST_CHANGED" }) do A_Admin.FireEvent(event) end end

    hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", function(_, text)
        if text:find("Smooth Map") then Testbed.Say("note", text) end
    end)
    World.Stand(0, -9464, 62, 0.6)
    Told()
    local flat = WorldMapFrame:GetCanvas()
    local MAP = 1429

    -- Everything it has on the map: { [region] = { kind, x, y } }, places in the screen's pixels.
    local function Seen()
        local seen, count = {}, {}
        local function Add(kind, r, x, y)
            if x then seen[r], count[kind] = { kind = kind, x = x, y = y }, (count[kind] or 0) + 1 end
        end
        local function End(line, point, to, x, y)
            local s, t = to:GetEffectiveScale(), line:GetEffectiveScale()
            local left, top = to:GetLeft(), to:GetTop()
            if point == "CENTER" then left, top = to:GetCenter() end
            return left * s + x * t, top * s + y * t
        end
        local function Look(f)
            for _, r in ipairs({ f:GetRegions() }) do
                if r:IsVisible() and r:IsObjectType("Line") then
                    local p1, to1, x1, y1 = r:GetStartPoint()
                    local p2, to2, x2, y2 = r:GetEndPoint()
                    local ax, ay = End(r, p1, to1, x1, y1)
                    local bx, by = End(r, p2, to2, x2, y2)
                    Add("line", {}, ax, ay)
                    Add("line", {}, bx, by)
                end
                if r:IsVisible() and r:IsObjectType("Texture") and tostring(r:GetTexture()):find("OneMoreQuest") then
                    local x, y = r:GetCenter()
                    local s = r:GetEffectiveScale()
                    Add(r.picture and "area" or "spawn", r, x and x * s, x and y * s)
                end
            end
            for _, c in ipairs({ f:GetChildren() }) do
                if c:IsVisible() then
                    if c.mark then
                        local x, y = c:GetCenter()
                        local s = c:GetEffectiveScale()
                        Add("mark", c, x and x * s, x and y * s)
                    elseif c ~= SmoothMapCanvas then
                        Look(c)
                    end
                end
            end
        end
        for _, c in ipairs({ flat:GetChildren() }) do
            if c:IsVisible() and c ~= SmoothMapCanvas and not c.pinTemplate and not c.layerIndex and not c:IsMouseEnabled() then
                Look(c)
            end
        end
        return seen, count
    end
    local function Told2(what, count)
        local all = {}
        for kind, n in pairs(count) do all[#all + 1] = n .. " " .. kind end
        table.sort(all)
        Testbed.Say("note", what, table.concat(all, ", "))
    end

    local function Whose()
        local all = {}
        for r, p in pairs((Seen())) do
            all[#all + 1] = p.kind == "mark" and ("%s of %s"):format(r.mark.kind, tostring(r.mark.questId)) or p.kind
        end
        table.sort(all)
        return table.concat(all, ", "), #all
    end

    -- On the flat map: each one's place on it, 0 to 1.
    local places, count
    local function Flat(what)
        Drive.Slash("/sm off")
        Testbed.Land.Go(Drive, MAP)
        Drive.Wait(3)               -- (it draws a little with each frame)
        places, count = Seen()
        Told2(what, count)
        local s = flat:GetEffectiveScale()
        local left, top, w, h = flat:GetLeft() * s, flat:GetTop() * s, flat:GetWidth() * s, flat:GetHeight() * s
        for _, p in pairs(places) do p.x, p.y = (p.x - left) / w, (top - p.y) / h end
        local whose, n = Whose()
        Drive.Slash("/sm on")
        Drive.Wait(1)
        return whose, n
    end
    -- On the painted one: how far each is from the nearest place where the flat map has one. (Not by which it is: its owner uses
    -- them again for others.)
    local function Compare(what)
        local land, unit = Testbed.Land.Now(SmoothMapCanvas)
        local seen, n = Seen()
        local off = {}
        for _, p in pairs(seen) do
            local least = math.huge
            for _, was in pairs(places) do
                if was.kind == p.kind then
                    local x, y = land(MAP, was.x, was.y)
                    least = math.min(least, math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2))
                end
            end
            off[p.kind] = math.max(off[p.kind] or 0, least)
        end
        Told2(what, n)
        for kind in pairs(count) do
            local d = off[kind]
            Testbed.Say("note", what, kind, ("furthest off %.1f px (a yard is %.2f)"):format(d or -1, unit))
            if not d or d > math.max(2, unit * 6) then Testbed.Say("failed", what, kind .. (d and " in the wrong place" or " missing")) end
        end
        return n
    end
    Drive.Wait(2)
    Flat("the flat map:")
    assert((count.mark or 0) > 0 and (count.spawn or 0) > 0 and (count.area or 0) > 0, "OneMoreQuest has not drawn all kinds")
    local before = count
    Compare("painted:")
    -- Pointed at where the flat map under ours has a spawn: its tooltip stays away. (The simulator doesn't say what the pointer is
    -- on, so that is said here.)
    local Foci, container = GetMouseFoci, WorldMapFrame.ScrollContainer
    local Over = container.IsMouseOver
    GetMouseFoci, container.IsMouseOver = function() return { SmoothMapCanvas } end, function() return true end
    for _, p in pairs(places) do
        if p.kind == "spawn" then
            Drive.Move(SmoothMapCanvas, p.x, p.y)
            local _, y = WorldMapFrame:GetNormalizedCursorPosition()
            Drive.Move(SmoothMapCanvas, p.x, p.y * p.y / y)
            Drive.Wait(0.5)
            if GameTooltip:IsShown() then Testbed.Say("failed", "a tooltip of the flat map under ours:", GameTooltipTextLeft1:GetText()) end
            break
        end
    end
    GetMouseFoci, container.IsMouseOver = Foci, Over
    Drive.Move(SmoothMapCanvas, 0.5, 0.5)
    Drive.Wheel(4)
    Drive.Wait(1)
    Compare("closer:")

    -- A quest finished, and then handed in, on the painted map: it must come to the same marks as the flat one has.
    local function Same(what)
        Told()
        Drive.Wait(3)
        local painted, n = Whose()
        local was, m = Flat(what .. ", flat:")
        Testbed.Say("note", what .. ":", (painted:gsub("spawn, ", ""):gsub("area, ", "")))
        if painted ~= was then Testbed.Say("failed", what, n .. " on the painted map and " .. m .. " on the flat one:", (was:gsub("spawn, ", ""):gsub("area, ", ""))) end
        Compare(what .. ", painted:")
    end
    done[60] = true
    Same("one finished")
    table.remove(log, 1)
    A_Admin.FireEvent("QUEST_REMOVED", 60, false)
    Same("one handed in")
    Testbed.Land.Go(Drive, 1432)
    Testbed.Land.Go(Drive, MAP)
    Drive.Wait(1)
    Compare("another zone and back:")
    Drive.Slash("/sm report")
end
