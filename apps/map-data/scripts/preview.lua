-- Runs the relief probe's own code (ReliefProbe.lua, Relief.lua, the real
-- table) on client.lua's stand-in frames, for preview.py to draw.
--
--   luajit scripts/preview.lua <map> <world x> <world y> <zoom> [flat]
--
-- from apps/map-data. The view is centred on that place, with a made-up path
-- (WALK below) on the ground. flat leaves out the height correction, to see
-- what it is for. client.lua has what it prints.

local ADDON = "../addon/RoadToSixty/"
local Client = assert(loadfile("scripts/client.lua"))()
local UI_HEIGHT, regions = Client.UI_HEIGHT, Client.regions
C_AddOns = { LoadAddOn = Client.LoadRelief }

-- What the probe takes from the rest of the addon.
local commands, WALK = {}, nil
local ns = {
    Print = function(text) io.stderr:write(text, "\n") end,
    Command = function(name, _, fn) commands[name] = fn end,
    Map = { Timelines = function() return {} end },
    char = { events = {} },
}
assert(loadfile(ADDON .. "Style.lua"))("RoadToSixty", ns)

-- A made-up walk by places on the ground, a point every 20 yards: from
-- Northshire Abbey by Goldshire, Stormwind's gate and the city to Westfall,
-- then a flight over the Burning Steppes; one up to Everlook, one through
-- Mulgore up on to Thunder Bluff, one over Zephras Isle.
WALK = {
    { m = "w", c = 0, { -8914, -133 }, { -9050, -45 }, { -9170, -80 }, { -9300, 35 }, { -9464, 62 }, { -9390, 180 },
        { -9250, 330 }, { -9110, 395 }, { -8990, 485 }, { -8850, 640 }, { -8960, 520 }, { -9110, 395 }, { -9464, 62 },
        { -9640, 330 }, { -9760, 690 }, { -9850, 910 }, { -10110, 1010 }, { -10400, 1060 }, { -10629, 1037 } },
    { m = "t", c = 0, { -10629, 1037 }, { -9500, 700 }, { -8833, 479 }, { -8300, -400 }, { -7500, -2180 } },
    { m = "w", c = 1, { -2360, -370 }, { -2000, -300 }, { -1500, -150 }, { -1300, 60 }, { -1197, 30 }, { -1250, 130 } },
    { m = "w", c = 1, { 6400, -4400 }, { 6600, -4600 }, { 6799, -4742 }, { 6720, -4640 } },
    { m = "w", c = 2991, { 2000, 1200 }, { 2300, 1100 }, { 2650, 1000 } },
}
local at = { tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3]) }
ns.Recorder = {
    Position = function() return at[1], at[2], at[3] end,
    GetPaths = function()
        local out = {}
        for _, leg in ipairs(WALK) do
            local p = { m = leg.m, c = leg.c, x = {}, y = {}, t = {} }
            for i = 2, #leg do
                local a, b = leg[i - 1], leg[i]
                local n = math.ceil(math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) / 20)
                for k = i == 2 and 0 or 1, n do
                    local j = #p.x + 1
                    p.x[j], p.y[j], p.t[j] = a[1] + (b[1] - a[1]) * k / n, a[2] + (b[2] - a[2]) * k / n, j
                end
            end
            out[#out + 1] = p
        end
        return out
    end,
}
assert(loadfile(ADDON .. "ReliefProbe.lua"))("RoadToSixty", ns)

if arg[5] == "flat" then
    C_AddOns.LoadAddOn("RoadToSixty_Relief")
    local to = RoadToSixtyRelief.ToPicture
    function RoadToSixtyRelief:ToPicture(c, x, y) return to(self, c, x, y, 0) end
end
commands.reliefprobe("")
-- "Find me" has centred the view on the place: zoom by the wheel, whose
-- steps are a fifth in and a quarter out, to the nearest to the one asked.
local canvas, content
for _, r in ipairs(regions) do
    if r._scripts.OnMouseWheel then canvas = r end
end
for _, r in ipairs(regions) do
    if r._kind == "Frame" and r._parent == canvas and r._scale ~= 1 then content = r end
end
local l, t, r, b = canvas:Rect()
function canvas:GetLeft() return l / self:Scale() end
function canvas:GetTop() return (UI_HEIGHT - t) / self:Scale() end
function GetCursorPosition() return (l + r) / 2, UI_HEIGHT - (t + b) / 2 end
local want = tonumber(arg[4])
for _ = 1, 60 do
    local z = content._scale
    if math.abs(math.log(want / z)) < 0.12 then break end
    canvas._scripts.OnMouseWheel(canvas, want > z and 1 or -1)
end
canvas._parent._scripts.OnUpdate(canvas._parent, 0.6)

Client.Draw(canvas)
