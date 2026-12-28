local _, ns = ...

-- Where the boats and zeppelins truly are, for who has the addon DockWatch.
--
-- The game doesn't tell. DockWatch's players note when one leaves, tell each
-- other, and as each keeps its round for as long as the server runs, it then
-- knows the times of all. It lets other addons ask for them (its API.md);
-- nothing but that is used here, and nothing of it is needed: without it
-- the boats keep the timetable of ours in Fleet.lua.
--
-- What happens between two times is the game's own (Crossings.lua): they
-- gather way for half a minute, slow down as long, and never sail the open
-- sea: near one coast they are gone, and at once near the other.

local Timetable = {}
ns.Timetable = Timetable

local SPEED, RAMP = 30, 30      -- yards a second, and the seconds to get there or to stop
local FADES = 3                 -- seconds in which one goes out of sight before it leaps, and comes back after
local OFTEN = 10                -- seconds after which DockWatch is asked about one again
local SLIPS, EASES = 20, 3      -- seconds its times may be off for it to be moved there gently, and how gently

-- DockWatch's name for the way from each stop to the next, by the game's number for the path, as Fleet.lua's stops are.
local WAYS = {
    [241] = { "bootybay-ratchet:ba", "bootybay-ratchet:ab" },
    [285] = { "gromgol-durotar:ab", "gromgol-durotar:ba" },
    [292] = { "baradin-theramore:ab", "baradin-theramore:ba" },
    [293] = { "mistsedge-rutheran:ba", "mistsedge-rutheran:ab" },
    [301] = { "gromgol-tirisfal:ab", "gromgol-tirisfal:ba" },
    [302] = { "tirisfal-durotar:ba", "tirisfal-durotar:ab" },
    [303] = { "forgottencoast-feathermoon:ba", "forgottencoast-feathermoon:ab" },
    [11167] = { "westernstrand-baradin:ba", "westernstrand-longwash:ab", "baradin-longwash:ba" },
    [11391] = { "powderfuse-steamwheedle:ba", "powderfuse-steamwheedle:ab" },
    [11398] = { "dalaran-valanaar:ab", "dalaran-valanaar:ba" },
    [11457] = { "valanaar-skywatcher:ba", "valanaar-skywatcher:ab" },
    [11616] = { "stormwind-mistsedge:ba", "stormwind-mistsedge:ab" },
}

-- The yards one has gone so long after it left, on a way that takes that long.
local function Gone(t, trip)
    local ramp = math.min(RAMP, trip / 2)
    if t < ramp then return t * t / 2 end
    local whole = ramp * (trip - ramp)
    if t > trip - ramp then return whole - (trip - t) ^ 2 / 2 end
    return ramp * ramp / 2 + (t - ramp) * ramp
end

-- r: a route of Fleet.lua's. Its legs, each: when in its round it leaves, how long it goes, where on the course from and how
-- far, and when, from where and to where it leaps.
function Timetable:Give(r, path)
    local crossings, ways = ns.Crossings[path], WAYS[path]
    if not (crossings and ways and #crossings == #r.stops) then return end
    -- (made for one course: on another, of older or newer assets, it would leap in the wrong places)
    if crossings.points ~= #r.x - 1 then return end
    for i, stop in ipairs(crossings.stops) do if stop ~= r.stops[i] then return end end
    local legs, at, last = {}, 0, 0
    for i, c in ipairs(crossings) do
        at = at + c[1]
        -- (a path's two ends can be at one pier: there is no way between them, and it waits there twice)
        if c[2] > 0 then
            local from, to = r.far[r.stops[i]], r.far[r.stops[i % #r.stops + 1]]
            local leg = { way = ways[i], leaves = at, waits = at - last, trip = c[2], stop = i, next = i % #r.stops + 1, from = from, long = (to - from) % r.long }
            if c[3] then
                leg.out, leg.back = (r.far[c[3]] - from) % r.long, (r.far[c[4]] - from) % r.long
                leg.long = leg.long - (leg.back - leg.out)
                -- (when it has gone as far as where it leaps: halved until it is close enough)
                local low, high, whole = 0, leg.trip, Gone(leg.trip, leg.trip)
                for _ = 1, 16 do
                    local middle = (low + high) / 2
                    if Gone(middle, leg.trip) / whole * leg.long < leg.out then low = middle else high = middle end
                end
                leg.leaps = low
            end
            legs[#legs + 1] = leg
            at = at + c[2]
            last = at
        end
    end
    -- (a wait can go on from the end of one round into the next)
    legs[1].waits = legs[1].waits + at - last
    r.legs, r.lasts = legs, at
end

-- What DockWatch knows of one: when its round began by the clock given, how long that takes, and whether it is only an estimate.
local function Ask(api, r, now)
    local best
    for _, leg in ipairs(r.legs) do
        local said, way = api.GetNextDeparture(leg.way), api.GetDirection(leg.way)
        if said and way and said.state == "scheduled" and said.departsIn and (way.period or 0) > 0 then
            local seen = said.approximate and 0 or said.confirmedAt or 1
            -- (the leg seen last tells most of where it is now)
            if not best or seen > best.seen then
                best = { seen = seen, about = said.approximate, period = way.period, began = now + said.departsIn - leg.leaves * way.period / r.lasts }
            end
        end
    end
    return best
end

local function Phase(r, now)
    local live = r.live
    return (now - live.began + live.slip * math.exp(-(now - live.since) / EASES)) % live.period * r.lasts / live.period
end

-- Asks again about one that is due, one a call: that isn't free.
function Timetable:Step(routes, now)
    local api = DockWatchAPI
    if not api or self.broken then return end
    for _, r in ipairs(routes) do
        if r.legs and now >= (r.asks or 0) then
            r.asks = now + OFTEN
            local ok, told = pcall(function() return api.IsReady() and Ask(api, r, now) end)
            -- (another version of it may answer in another way: then the boats go by ours again)
            if not ok then
                self.broken = told
                for _, other in ipairs(routes) do other.live = nil end
                return
            end
            local was = r.live and Phase(r, now)
            r.live = told or nil
            if told then
                told.slip, told.since = 0, now
                if was then
                    local off = (was - Phase(r, now) + r.lasts / 2) % r.lasts - r.lasts / 2
                    if math.abs(off) < SLIPS then told.slip = off * told.period / r.lasts end
                end
            end
            return
        end
    end
end

-- Where one is: how far along its course, the stop it is at if any, the one it goes to, how much of it shows, the seconds until
-- it leaves or gets there, and the yards since it left.
function Timetable:Where(r, now)
    local t = Phase(r, now)
    local leg
    for _, l in ipairs(r.legs) do
        if t < l.leaves + l.trip then leg = l break end
    end
    -- (after the last: at the first one's pier, where the round begins)
    local again = r.live.period / r.lasts
    if not leg then return r.far[r.stops[1]], 1, r.legs[1].next, 1, (r.lasts - t + r.legs[1].leaves) * again, 0 end
    if t < leg.leaves then return leg.from, leg.stop, leg.next, 1, (leg.leaves - t) * again, 0 end
    t = t - leg.leaves
    local gone, share = Gone(t, leg.trip) / Gone(leg.trip, leg.trip) * leg.long, 1
    local far = gone
    if leg.out then
        if t >= leg.leaps then far = gone + leg.back - leg.out end
        share = math.min(1, math.abs(t - leg.leaps) / FADES)
    end
    return (leg.from + far) % r.long, nil, leg.next, share, (leg.trip - t) * again, gone
end

-- Which leg it is on, or waits to begin; how much of that's time is gone, 0 while it waits; and the seconds until it gets there or
-- leaves.
function Timetable:Trip(r, now)
    local t, again = Phase(r, now), r.live.period / r.lasts
    for i, leg in ipairs(r.legs) do
        if t < leg.leaves then return i, 0, (leg.leaves - t) * again end
        if t < leg.leaves + leg.trip then return i, (t - leg.leaves) / leg.trip, (leg.leaves + leg.trip - t) * again end
    end
    return 1, 0, (r.lasts - t + r.legs[1].leaves) * again
end

-- The seconds until one leaves a stop, and how much is gone of the time from when it last left there until it is back, 1 while it
-- is; or nil.
function Timetable:Leaves(r, stop, now)
    if not r.live then return end
    local t = Phase(r, now)
    for i = 0, #r.stops - 1 do
        local s = (stop + i - 1) % #r.stops + 1
        -- (the other end of its path at the same pier is as good)
        if r.names[s] ~= r.names[stop] then return end
        for _, leg in ipairs(r.legs) do
            if leg.stop == s then
                local left = (leg.leaves - t) % r.lasts
                return left * r.live.period / r.lasts, math.min(1, (r.lasts - left) / (r.lasts - leg.waits))
            end
        end
    end
end

-- Seconds as they are written: "1:23", or "about 1:23" for an estimate.
function Timetable:Say(r, seconds)
    seconds = math.max(0, math.floor(seconds + 0.5))
    return ("%s%d:%02d"):format(r.live.about and "about " or "", math.floor(seconds / 60), seconds % 60)
end
