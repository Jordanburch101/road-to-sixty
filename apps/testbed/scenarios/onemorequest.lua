-- seconds: 85
-- unstopped
-- Smooth Map with OneMoreQuest (each --addon: Smooth Map, its assets, QuestieDB and OneMoreQuest, the real ones). It hangs its marks,
-- areas and lines in layers of its own over the map, two and three deep. Each has to lie on the land where the flat map has it, near and
-- far, in a zone they were never drawn in and as they are drawn anew; and what a quest had there has to go with the quest.
-- (The run ends in FAILED for an error of the simulator's own, "bad argument #1 to 'rawget'"; look for "failed" said by itself.)
-- (For its lines, which it draws with its other look of areas, put Drive.Slash("/omq ovals") before the first zone.)
return function(Drive, World)
    assert(SlashCmdList.SMOOTHMAP and OneMoreQuestAPI, "give Smooth Map, its assets, QuestieDB and OneMoreQuest with --addon")
    -- A log of three quests: kobolds and gnolls in Elwynn, wendigos in Dun Morogh.
    local log = { 60, 11, 313 }
    local titles = { [60] = "Kobold Candles", [11] = "Riverpaw Gnoll Bounty", [313] = "The Grizzled Den" }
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
        if not text:find("Smooth Map") then return end
        Testbed.Say("note", text)
        if text:find("left alone:") or (tonumber(text:match("(%d+) left alone")) or 0) > 0 then Testbed.Say("failed", text) end
    end)
    World.Stand(0, -9464, 62, 0.6)
    Told()
    local flat = WorldMapFrame:GetCanvas()

    -- Everything it has on the map: { [region] = { kind, x, y } }, places in the screen's pixels.
    local function Seen()
        local seen, count = {}, {}
        local function Add(kind, r, x, y)
            if x then seen[r], count[kind] = { kind = kind, x = x, y = y, of = r.mark and r.mark.kind, quest = r.mark and r.mark.questId }, (count[kind] or 0) + 1 end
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
                        Add(c.mark.kind == "giver" and "giver" or "mark", c, x and x * s, x and y * s)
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

    -- What there is on the painted map now, looked at later: only then is the flat map up, where it has them from its owner.
    local shots = {}
    local function Shot(what, map, quiet)
        local land, unit = Testbed.Land.Now(SmoothMapCanvas)
        local seen, n = Seen()
        if WorldMapFrame:GetMapID() ~= map then return Testbed.Say("note", what, "not looked at, as the map went on to", WorldMapFrame:GetMapID()) end
        shots[#shots + 1] = { what = what, map = map, land = land, unit = unit, seen = seen, n = n, redraw = quiet }
        if not quiet then Told2(what .. ", painted:", n) end
    end
    local function Whose(seen)
        -- (but those who give quests: they are looked up a while after the rest)
        local all = {}
        for r, p in pairs(seen) do
            if p.kind == "mark" then all[#all + 1] = ("%s of %s"):format(p.of, tostring(p.quest)) end
        end
        table.sort(all)
        return table.concat(all, ", ")
    end
    local places
    local function Flat(map)
        Testbed.Land.Go(Drive, map)
        Drive.Wait(map == 1415 and 3.5 or 2)        -- (it draws a little with each frame)
        local count
        places, count = Seen()
        Told2(map .. ", flat:", count)
        local s = flat:GetEffectiveScale()
        local left, top, w, h = flat:GetLeft() * s, flat:GetTop() * s, flat:GetWidth() * s, flat:GetHeight() * s
        for _, p in pairs(places) do p.x, p.y = (p.x - left) / w, (top - p.y) / h end
        -- Every shot of this map: how far each is from the nearest place where the flat one has one. (Not by which it is: its owner
        -- uses them again for others.)
        local late = 0
        for _, shot in ipairs(shots) do
            if shot.map == map then
                local off = {}
                for _, p in pairs(shot.seen) do
                    local least = math.huge
                    for _, was in pairs(places) do
                        if was.kind == p.kind then
                            local x, y = shot.land(map, was.x, was.y)
                            least = math.min(least, math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2))
                        end
                    end
                    off[p.kind] = math.max(off[p.kind] or 0, least)
                end
                for kind, n in pairs(count) do
                    local d = off[kind]
                    if not shot.redraw then Testbed.Say("note", shot.what, kind, ("furthest off %.1f px (a yard is %.2f)"):format(d or -1, shot.unit)) end
                    -- (a small icon that has just come may lie wrong for a tenth of a second, as nobody says that it came)
                    -- (and those who give quests come and go on either map)
                    local wrong = not d and kind ~= "giver" or d and d > math.max(2, shot.unit * 6)
                    if wrong and shot.redraw and (kind == "spawn" or kind == "giver") and late < 3 then wrong, late = false, late + 1 end
                    if wrong then Testbed.Say("failed", shot.what, kind .. (d and " in the wrong place" or " missing")) end
                end
                if Whose(shot.seen) ~= Whose(places) then Testbed.Say("failed", shot.what, Whose(shot.seen), "and on the flat map", Whose(places)) end
            end
        end
    end

    -- Straight to the painted map, where its owner hasn't drawn anything yet; near; in every frame as it draws anew; then on to a
    -- zone it has never drawn, and the continent.
    Testbed.Land.Go(Drive, 1429)
    -- (those who give quests are looked up a while after the rest, and all is drawn anew then)
    for _ = 1, 20 do
        Drive.Wait(0.5)
        local _, n = Seen()
        if n.giver then break end
    end
    Drive.Wait(4)
    Shot("Elwynn", 1429)
    Drive.Slash("/sm report")
    Drive.Move(SmoothMapCanvas, 0.5, 0.5)
    Drive.Wheel(4)
    Drive.Wait(1)
    Shot("Elwynn, close", 1429)
    Told()
    for i = 1, 12 do
        Drive.Wait(0.03)
        Shot("Elwynn, drawn anew " .. i, 1429, true)
    end
    Testbed.Land.Go(Drive, 1426)
    Drive.Wait(2.5)
    Shot("Dun Morogh", 1426)
    Testbed.Land.Go(Drive, 1415)
    Drive.Wait(7)               -- (it draws a little with each frame, and the first sea in sight has the boats' wakes made, which is slow here)
    Shot("the continent", 1415)
    Testbed.Land.Go(Drive, 1429)
    Drive.Wait(1)
    Shot("Elwynn again", 1429)
    Drive.Slash("/sm report")
    Drive.Slash("/sm off")
    Drive.Wait(0.5)
    Drive.Slash("/sm on")
    Drive.Wait(1)
    Shot("off and on", 1429)
    -- The flat map, for all of these.
    Drive.Slash("/sm off")
    Flat(1429)
    local places0, elwynn = places, nil
    Flat(1426)
    Flat(1415)

    -- One finished, and one handed in: the painted map comes to the same marks as the flat one.
    Drive.Slash("/sm on")
    Testbed.Land.Go(Drive, 1429)
    done[11] = true
    table.remove(log, 1)
    A_Admin.FireEvent("QUEST_REMOVED", 60, false)
    Told()
    Drive.Wait(2)
    local painted = Whose((Seen()))
    shots = {}
    Shot("after that", 1429)
    Drive.Slash("/sm report")
    Drive.Slash("/sm off")
    elwynn = {}
    for r, p in pairs(places0) do elwynn[r] = p end
    Flat(1429)
    local was = Whose(places)
    Testbed.Say("note", "one finished, one handed in:", painted)
    if painted ~= was then Testbed.Say("failed", "and on the flat map", was) end
    done[11] = nil
    table.insert(log, 1, 60)
    Told()

    -- Pointed at where the flat map under ours has a spawn: its tooltip stays away. (The simulator doesn't say what the pointer is
    -- on, so that is said here, to the end of the run.)
    Drive.Slash("/sm on")
    Testbed.Land.Go(Drive, 1429)
    Drive.Wait(1)
    GetMouseFoci = function() return { SmoothMapCanvas } end
    WorldMapFrame.ScrollContainer.IsMouseOver = function() return true end
    local function Tip(marked)
        SmoothMapCanvas.mark = marked
        local _, p = next(elwynn)
        Drive.Move(SmoothMapCanvas, p.x, p.y)
        local _, y = WorldMapFrame:GetNormalizedCursorPosition()
        Drive.Move(SmoothMapCanvas, p.x, p.y * p.y / y)
        Drive.Wait(0.5)
        return GameTooltip:IsShown() and GameTooltipTextLeft1:GetText()
    end
    for r, p in pairs(elwynn) do
        if p.kind ~= "spawn" or p.x < 0.15 or p.x > 0.85 or p.y < 0.15 or p.y > 0.8 then elwynn[r] = nil end
    end
    local tip = Tip(SmoothMapCanvas.mark)
    if tip then Testbed.Say("failed", "a tooltip of the flat map under ours:", tip) end
    if not Tip(nil) then Testbed.Say("failed", "nothing would come up there in any case: this shows nothing") end
    SmoothMapCanvas.mark = true
end
