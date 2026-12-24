-- seconds: 30
-- The recorder at work: a walk from Northshire by Goldshire, a kill, a level up, a hearthstone home and a walk there. What
-- it saved is then held to where the character really went.
return function(Drive, World)
    local FIRST = { { -9050, -45 }, { -9170, -80 }, { -9300, 35 }, { -9464, 62 }, { -9390, 180 } }
    local SECOND = { { -8850, -160 }, { -8800, -60 } }
    World.Stand(0, -8914, -133)
    Drive.Wait(1)
    World.Walk(FIRST, 55)
    Drive.Chat("CHAT_MSG_COMBAT_XP_GAIN", COMBATLOG_XPGAIN_FIRSTPERSON:format("Defias Thug", 45))
    A_Admin.SetPlayerLevel(21)
    A_Admin.FireEvent("PLAYER_LEVEL_UP", 21, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    Drive.Wait(1)
    A_Admin.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 8690)
    World.Stand(0, -8914, -133)
    Drive.Wait(1)
    World.Walk(SECOND, 55)
    Drive.Wait(1)
    A_Admin.FireEvent("PLAYER_LOGOUT")

    local char, farthest, points = RoadToSixtyCharDB, 0, 0
    local legs = { { { -8914, -133 }, unpack(FIRST) }, { { -8914, -133 }, unpack(SECOND) } }
    local function Off(x, y)            -- yards from the nearest place of either walk
        local best = math.huge
        for _, leg in ipairs(legs) do
            for i = 2, #leg do
                local a, b = leg[i - 1], leg[i]
                local dx, dy = b[1] - a[1], b[2] - a[2]
                local u = math.max(0, math.min(1, ((x - a[1]) * dx + (y - a[2]) * dy) / (dx * dx + dy * dy)))
                best = math.min(best, math.sqrt((a[1] + u * dx - x) ^ 2 + (a[2] + u * dy - y) ^ 2))
            end
        end
        return best
    end
    local why = {}
    for i, seg in ipairs(char.segments) do
        local x, y = seg.x, seg.y
        why[i] = seg.m .. (seg.j or "-")
        farthest, points = math.max(farthest, Off(x, y)), points + 1
        for _, dx, dy in seg.d:gmatch("(%-?%d+),(%-?%d+),(%-?%d+)") do
            x, y = x + dx, y + dy
            farthest, points = math.max(farthest, Off(x, y)), points + 1
        end
    end
    local kinds = {}
    for _, e in ipairs(char.events) do kinds[#kinds + 1] = tostring(e[2]) end
    Testbed.Say("note", #char.segments, "segments", table.concat(why, " "), "with", points, "points, at most", ("%.1f"):format(farthest), "yards off the road; events", table.concat(kinds, " "))
    assert(points > 25, "too few points were saved")
    assert(farthest < 6, "the saved path leaves the road")
    assert(table.concat(why, " "):find("wh"), "the hearthstone was not told as one")
    assert(table.concat(kinds, " "):find("lvl"), "the level up was not saved")
end
