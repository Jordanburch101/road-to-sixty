-- The test bed's own part inside the simulated client: it loads before every
-- other addon, so what it sets right is right for all of them. Testbed is
-- the one global it adds. What runs is said by Run.lua, which testbed.ts
-- writes for each run.
Testbed = { log = {} }

-- To the terminal, by way of the error handler: print goes to the chat window only. testbed.ts takes these lines out of
-- the simulator's log again, and none of them counts as an addon's error.
function Testbed.Say(kind, ...)
    local out = {}
    for i = 1, select("#", ...) do out[i] = tostring((select(i, ...))) end
    addframetext("TESTBED|" .. kind .. "|" .. table.concat(out, " "):gsub("\n", " ") .. "|END")
end

-- One of the client's functions, replaced for every frame there is or will be. kinds: the frames whose method it is.
function Testbed.Method(kinds, name, make)
    local done = {}
    for _, kind in ipairs(kinds) do
        local ok, frame = pcall(CreateFrame, kind)
        local methods = ok and frame and getmetatable(frame).__index
        if type(methods) == "table" and methods[name] and not done[methods] then
            done[methods] = true
            methods[name] = make(methods[name])
        end
    end
end
