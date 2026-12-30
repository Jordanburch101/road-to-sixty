-- seconds: 40
-- unstopped
-- The entrances of the dungeons and raids on Smooth Map (with --addon for it and for Smooth Map Assets): all of them, none over
-- another however far off, those in Blackrock Mountain apart from close by, and small from far off, as the boats' stops are.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm")
    Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local frame = assert(SmoothMapCanvas, "the map did not open")
    local map, doors, fleet = frame.map, frame.doors, frame.fleet
    assert(#doors.doors >= 35, "only " .. #doors.doors)
    local rock
    for _, d in ipairs(doors.doors) do
        assert(d.name and d.x > 0 and d.x < 46592 and d.y > 0 and d.y < 23906, "one is off the picture")
        if d.name == "Molten Core" then rock = d end
    end
    local function At(zoom)
        map:Look(rock.x, rock.y, zoom)
        Drive.Wait(1)
        local many, with = 0, nil
        for i = 1, doors.buttons.n do
            local b = doors.buttons[i]
            many = many + #b.here
            for _, d in ipairs(b.here) do if d == rock then with = b end end
            for k = 1, i - 1 do
                local o = doors.buttons[k]
                local apart = math.max(math.abs(o.x - b.x), math.abs(o.y - b.y)) * map:Zoom()
                assert(apart > b:GetWidth() * 0.4, ("%s lies on %s at %g"):format(b.here[1].name, o.here[1].name, zoom))
            end
        end
        assert(many == #doors.doors, "some are lost at " .. zoom)
        return with
    end
    local near = At(1)
    assert(#near.here == 1 and near:IsShown() and near:GetWidth() > 28, "Molten Core isn't alone close by")
    local far = At(0.05)
    assert(#far.here >= 3 and far:IsShown() and far:GetWidth() < 23, ("%d in one, %.0f wide from far off"):format(#far.here, far:GetWidth()))
    for _, p in ipairs(fleet.places) do assert(not p.button:IsShown() or p.button:GetWidth() < 17, "a stop is too large from far off") end
    far:GetScript("OnEnter")(far)
    assert(GameTooltip:IsShown() and GameTooltip:NumLines() >= 7, "no tooltip")
    far:GetScript("OnClick")(far)
    Drive.Wait(3)
    assert(map:Zoom() > 1.1, "a click doesn't go there")
    SmoothMapDB.doors = false
    map:Refresh()
    Drive.Wait(0.5)
    for i = 1, doors.buttons.n do assert(not doors.buttons[i]:IsShown(), "still there when switched off") end
    SmoothMapDB.doors = true
end
