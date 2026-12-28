-- seconds: 25
-- unstopped
-- Nefarian about Blackrock Mountain on Smooth Map (--addon for it and its assets): before it he is all there, and on its far side
-- the mountain's mask is on him and his shadow, and off again after. The picture has his wings over the peak.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    SmoothMapDB.fleet, SmoothMapDB.whirl, SmoothMapDB.water, SmoothMapDB.mist, SmoothMapDB.clouds = false, 0, 0, 0, 0
    Drive.Slash("/sm") Drive.Slash("/sm time 13")
    Drive.Wait(0.5)
    local map, flyers = SmoothMapCanvas.map, SmoothMapCanvas.flyers
    SmoothMapCanvas.models.off = true           -- (our pictures: the simulator draws none of the game's models)
    local he
    for _, one in ipairs(flyers.all) do if one.p and one.p.kind == "nefarian" then he = one end end
    assert(he, "no Nefarian")
    map:Look(40470, 15800, 0.7)
    Drive.Wait(0.5)
    -- (so far through his two rounds)
    local function At(share) flyers.ahead = 100 * he.p.seconds + share * he.p.seconds - GetTime() Drive.Wait(0.3) end
    for _, step in ipairs({ { 0.25, false }, { 0, true }, { 0.13, false }, { 0.75, false }, { 0.95, true } }) do
        At(step[1])
        assert(he.on and he.art:IsShown(), "he is not there at " .. step[1])
        assert(he.behind == step[2], "at " .. step[1] .. " he is " .. (he.behind and "behind it" or "before it"))
        assert(he.art:GetNumMaskTextures() == (step[2] and 1 or 0) and he.shadow:GetNumMaskTextures() == (step[2] and 1 or 0), "the mask at " .. step[1])
    end
    map:Look(40470, 15600, 0.7)
    -- (held there for the picture)
    local draw = flyers.Draw
    flyers.Draw = function(self, now, ...)
        self.ahead = 100.485 * he.p.seconds - now
        return draw(self, now, ...)
    end
    Drive.Wait(0.5)
end
