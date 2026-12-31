-- The fog of war (Fog.lua) on a stand-in for the game: which pieces show for what the game says is uncovered, a piece
-- burning away as its part is uncovered (live, and as the map opens for what was found while it was shut), the charred
-- edge only beside what is uncovered, nothing at all with the setting off. Run from apps/smooth-map with
-- `luajit tests/fog_test.lua`.
local failed = 0
local function Check(ok, what)
    if ok then return end
    failed = failed + 1
    print(what)
end

-- The game, as far as Fog.lua asks it.
local function Region()
    local t = { shown = false, alpha = 1, masks = {} }
    function t:SetTexture(file) self.file = file end
    function t:SetTexCoord() end
    function t:SetPoint() end
    function t:ClearAllPoints() end
    function t:SetAllPoints() end
    function t:SetSize(w, h) self.w, self.h = w, h end
    function t:SetVertexColor(r, g, b) self.r, self.g, self.b = r, g, b end
    function t:SetAlpha(a) self.alpha = a end
    function t:SetBlendMode() end
    function t:Show() self.shown = true end
    function t:Hide() self.shown = false end
    function t:SetShown(on) self.shown = on and true or false end
    function t:IsShown() return self.shown end
    function t:IsObjectLoaded() return not slow end
    function t:AddMaskTexture(m) self.masks[m] = true end
    function t:RemoveMaskTexture(m) self.masks[m] = nil end
    return t
end
local handler
function CreateFrame()
    return { RegisterEvent = function() end, SetScript = function(_, _, fn) handler = fn end }
end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CreateVector2D(x, y) return { x = x, y = y } end
function UnitGUID() return "Player-1-0001" end
local uncovered = {}
C_MapExplorationInfo = {
    GetExploredMapTextures = function(map) return uncovered[map] or {} end,
    GetExploredAreaIDsAtPosition = function(map) return uncovered[map] and uncovered[map].area or nil end,
}
-- Two overlays of one zone side by side, a city with none beside them, and Zephras Isle, far apart.
SmoothMapAssets = { fog = { size = 2048, px = 4, sheets = 1,
    keys = { { map = 1429, file = 101 }, { map = 1429, file = 102 }, { map = 1453 }, { isle = 2991 } },
    near = { [1] = "2,3", [2] = "1", [3] = "1" },
    -- (cells of 128 picture units: rows 8 to 11 hold part 1 from 1000 to 1400 and part 2 from 1400 to 1800)
    cell = 128, cells = { [8] = "0:7;1:10;2:14;0:400", [9] = "0:7;1:10;2:14;0:400", [10] = "0:7;1:10;2:14;0:400", [63] = "0:156;4:160;0:400" },
    pieces = { "1,1,0,0,100,100,1000,1000", "2,1,100,0,100,100,1400,1000", "3,1,200,0,50,50,900,1100", "4,1,0,200,100,100,20000,8000" } } }
local ns = { db = { fog = true } }
function ns.Soft(t) return t end
ns.Map = { Me = function() return 1100, 1100 end, Under = function() end, Look = function() return 1100, 1100 end }
local visible = false
local layer = { CreateTexture = function() return Region() end, CreateMaskTexture = function() return Region() end, IsVisible = function() return visible end }
assert(loadfile("SmoothMap/Fog.lua"))("SmoothMap", ns)
local Fog = ns.Fog
Fog:Create(layer)
Check(#Fog.pieces == 4, "pieces read: " .. #Fog.pieces)

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end
local function Open()
    visible = true
    Fog:Open()
    Fog:Update(0, 0, 3000, 3000)
    Fog:Draw(0.01, 1, 1, 1)
end
local function Burn(seconds)
    for _ = 1, seconds * 40 do
        Fog:Draw(0.025, 1, 1, 1)
        if Fog:Again() then Fog.seen = nil end
        Fog:Update(0, 0, 3000, 3000 + math.random())     -- (laid out again, as the map does when asked)
    end
end

-- A first look, nothing uncovered: all that is in view shows, as one texture each, the isle being out of it; no edge is
-- charred, as no neighbour is uncovered; nothing burns, as nothing was kept.
Open()
-- Its masks are read first, a few a frame: until the game says all are there no burn goes on.
slow = true
for _ = 1, 40 do Fog:Draw(0.01, 1, 1, 1) end
Check(not Fog.ready, "ready before its masks are read")
slow = false
Fog:Draw(0.01, 1, 1, 1)
Check(Fog.ready, "not ready with all of them read")
Check(Count(Fog.shown) == 3, "nothing uncovered, pieces shown: " .. Count(Fog.shown))
Check(Fog.pieces[1].tex.w == 400 and Fog.pieces[3].tex.w == 200, "a piece's size in picture units")
Check(not Fog.pieces[1].skirt.shown, "charred with nothing uncovered")
Check(ns.db.fogLeft and ns.db.fogLeft["Player-1-0001"] and ns.db.fogLeft["Player-1-0001"]["1429:101"], "what is paper isn't kept")
-- One overlay uncovered while the map is open: it burns away, its neighbours' edges are charred after.
uncovered[1429] = { { fileDataIDs = { 101, 1 } } }
handler()
Fog:Update(0, 0, 3000, 3000.5)
Fog:Draw(0.01, 1, 1, 1)
local p1 = Fog.pieces[1]
Check(Fog.burning[p1], "uncovered with the map open, it doesn't burn")
Check(Fog:Again(), "the view isn't laid out again")
Burn(1)
local burn = Fog.burning[p1]
Check(burn and #burn.cells == 4, "a piece over four squares of the grid isn't laid as four")
Check(burn and burn.cells[1].textures[1].shown and not p1.tex.shown, "half way through, not burning")
Check(burn and burn.cells[1].masks[1].file:match("hole%d+$"), "a square has no step of the hole")
-- (what shows of the paper is the way from one step to the next: the next one whole, and what goes until then fading over it)
do
    local c = burn.cells[1]
    local step, going
    for i, tex in ipairs(c.textures) do
        local kind, n = (c.masks[i].file or ""):match("(%a+)(%d+)$")
        if tex.shown and kind == "paper" and tex.alpha == 1 then step = tonumber(n) end
        if tex.shown and kind == "going" and tex.alpha > 0.01 then going = tonumber(n) end
    end
    Check(step and going and step == going + 1, "the paper doesn't pass from one step to the next")
    -- No copy takes another mask while it is seen (it would flash while that is read), at any frame rate from 60 up.
    local seen, was = 0, {}
    for _ = 1, 90 do
        for i, tex in ipairs(c.textures) do was[i] = { c.masks[i].file, tex.shown and tex.alpha or 0 } end
        Fog:Draw(1 / 60, 1, 1, 1)
        for i, tex in ipairs(c.textures) do
            if c.masks[i].file ~= was[i][1] and tex.shown and tex.alpha > 0.01 then seen = seen + 1 end
        end
    end
    Check(seen == 0, "masks changed while they are seen: " .. seen)
end
Check(burn and burn.cells[1].textures[1].w <= 1024, "a square's copy is larger than the square")
Burn(3)
Check(not Fog.burning[p1] and not p1.tex.shown and Count(Fog.shown) == 2, "not gone after it burned")
Check(next(p1.tex.masks) == nil, "the hole is left on it")
Check(Fog.pieces[2].skirt.shown and Fog.pieces[3].skirt.shown, "its neighbours' edges aren't charred")
-- Shut, the city uncovered meanwhile, opened again: the city burns as it opens.
Fog:Close()
visible = false
uncovered[1453] = { area = { 5 } }
handler()
Open()
local p3 = Fog.pieces[3]
Check(Fog.burning[p3] and Fog.burning[p3].cells[1].textures[1].shown, "found while the map was shut, it doesn't burn as it opens")
Burn(4)
Check(not p3.tex.shown and Count(Fog.shown) == 1, "the city still shows")
-- Opened again with nothing new: nothing burns.
Fog:Close()
visible = false
Open()
Check(Count(Fog.burning) == 0, "it burns again with nothing new")
-- Zephras Isle, far off, uncovered while the map is shut: banked as the map opens, still paper, and kept so if the map is
-- shut again before it is seen; it burns once the view comes to it.
Fog:Close()
visible = false
uncovered[2521] = { area = { 7 } }
handler()
Open()
local p4 = Fog.pieces[4]
Check(Fog.banked[p4] and not Fog.burning[p4], "uncovered out of view, it isn't banked, or burns unseen")
Check(Fog:Hidden(20100, 8100), "banked, it isn't paper for what flies over it")
Fog:Close()
visible = false
Check(ns.db.fogLeft["Player-1-0001"]["i2991"], "shut before it was seen, it isn't kept for the next look")
Open()
Check(Fog.banked[p4], "opened again, it isn't banked any more")
Fog:Update(19000, 7000, 22000, 10000)
Fog:Draw(0.01, 1, 1, 1)
Check(Fog.burning[p4] and not Fog.banked[p4], "come into view, it doesn't burn")
for _ = 1, 100 do Fog:Draw(0.05, 1, 1, 1) end
Check(not Fog.burning[p4] and not ns.db.fogLeft["Player-1-0001"]["i2991"], "burned, it is still kept as paper")
Fog:Update(0, 0, 3000, 3000)
-- By night the paper keeps some of its tone.
Fog:Draw(0.1, 0.1, 0.1, 0.2)
Check(Fog.pieces[2].tex.r > 0.4, "the paper is as dark as the night")
-- A piece out of view while the light changes takes the new light when it comes back.
Fog:Update(19000, 7000, 22000, 10000)
Fog:Draw(0.1, 0.8, 0.8, 0.8)
Fog:Update(0, 0, 3000, 3000)
Check(math.abs(Fog.pieces[2].tex.r - 0.8) < 1e-6, "shown again, a piece keeps the light it had: " .. tostring(Fog.pieces[2].tex.r))
Fog:Draw(0.1, 0.1, 0.1, 0.2)
-- Where it lies, for what is drawn over it: part 2 is still paper, part 1 uncovered, and nothing at all far off.
Check(Fog:Hidden(1500, 1100) and not Fog:Hidden(1100, 1100) and not Fog:Hidden(30000, 1100), "Hidden() doesn't say where the paper is")
-- A creature going over the paper fades out over half a second, and in again once it is past.
local bird = {}
Check(Fog:Veil(bird, 1100, 1100, 10) == 1, "a creature over uncovered land doesn't show")
local mid = Fog:Veil(bird, 1500, 1100, 10.25)
Check(mid > 0 and mid < 1, "a creature over paper doesn't fade, but is " .. mid)
Check(Fog:Veil(bird, 1500, 1100, 10.6) == 0, "a creature over paper still shows")
Check(Fog:Veil(bird, 1100, 1100, 11.2) == 1, "it doesn't come back once past")
-- An open city's box: part 1 (uncovered) and part 2 (paper) side by side.
do
    local under, found = Fog:Over(1150, 1050, 300, 200)
    Check(under and found, "a city under two parts, one of them paper, isn't known for it")
    under, found = Fog:Over(1550, 1150, 60, 60)
    Check(under and not found, "a cave all under paper counts as found")
    under = Fog:Over(1010, 1150, 60, 60)
    Check(not under, "a cave far from any paper counts as under it")
end
-- For a zone's glow: the paper in its box, each piece where it lies, and not one that is uncovered.
do
    local laid, wanted = {}, {}
    local pool = { active = {} }
    function pool:Place(p, _, _, _, _, left, top, right, bottom, box)
        laid[p] = { left + box[1] * (right - left), top + box[2] * (bottom - top), left + box[3] * (right - left), top + box[4] * (bottom - top) }
    end
    Fog:Light(pool, wanted, { 900, 900, 1000, 1000 })
    local p2 = Fog.pieces[2]
    local at = laid[p2]
    Check(Count(laid) == 1 and wanted[p2], "the paper lit up in a box: " .. Count(laid) .. " pieces")
    Check(at and math.abs(at[1] - p2.x) + math.abs(at[2] - p2.y) + math.abs(at[3] - p2.r) + math.abs(at[4] - p2.b) < 0.01, "its light lies elsewhere than the paper")
end
-- Two found while the map is shut, which is then opened and shut at once: the second, whose turn to burn hadn't come, is kept, and
-- burns the next time.
do
    local p1, p2 = Fog.pieces[1], Fog.pieces[2]
    Fog:Close()
    uncovered = {}
    Fog:Open()
    ns.db.fogLeft["Player-1-0001"] = { ["1429:101"] = true, ["1429:102"] = true }
    uncovered = { [1429] = { { fileDataIDs = { 101 } }, { fileDataIDs = { 102 } } } }
    Open()
    Check(Fog.burning[p1] and Fog.burning[p2] and not Fog.banked[p1] and Fog.banked[p2], "the nearest doesn't burn first, or the next isn't banked as it waits")
    Check(Fog:Hidden(1500, 1100), "waiting for its turn to burn, it isn't paper for what flies over it")
    local lit = {}
    Fog:Light({ active = {}, Place = function() end }, lit, { 900, 900, 1000, 1000 })
    Check(lit[p2] and not lit[p1], "of the paper that waits to burn and what burns, not only the first lights up")
    Fog:Close()
    visible = false
    Check(ns.db.fogLeft["Player-1-0001"]["1429:102"] and not ns.db.fogLeft["Player-1-0001"]["1429:101"], "shut before its turn came, its burn is lost")
    Open()
    Check(Fog.burning[p2] and not Fog.burning[p1], "opened again, the one that had waited doesn't burn")
    Burn(5)
    Check(not next(Fog.burning) and not ns.db.fogLeft["Player-1-0001"]["1429:102"], "burned with the map open, it is still kept as paper")
    -- Found while the game's flat map shows in the same window (ours hides, and comes back without being opened): it burns then.
    Fog:Close()
    visible = false
    uncovered[1453] = { area = { 5 } }
    handler()
    visible = true
    Fog:Update(0, 0, 3000, 3000)
    Fog:Draw(0.01, 1, 1, 1)
    Check(Fog.burning[Fog.pieces[3]], "found while the flat map showed, it goes without burning")
    -- Found just as the map is shut, before the view is laid out again: kept, and it burns the next time.
    Burn(5)
    Fog:Close()
    uncovered = {}
    Open()
    Fog:Close()
    Open()
    uncovered = { [1429] = { { fileDataIDs = { 101 } } } }
    handler()
    Fog:Close()
    visible = false
    Check(ns.db.fogLeft["Player-1-0001"]["1429:101"], "found just as the map is shut, its burn is lost")
    Open()
    Check(Fog.burning[p1], "found just as the map was shut, it doesn't burn as it opens")
    -- Switched off as it burns: gone at once.
    ns.db.fog = false
    Fog:Update(0, 0, 3000, 3000)
    Check(not next(Fog.burning) and Count(Fog.shown) == 0, "switched off as it burns, it still shows")
    ns.db.fog = true
    uncovered = {}
    Open()
end
-- A piece laid out only because it lies a little past the view isn't seen: it stays banked, and burns once the view comes to it.
do
    local p1, p2 = Fog.pieces[1], Fog.pieces[2]
    Fog:Close()
    ns.db.fogLeft["Player-1-0001"] = { ["1429:101"] = true, ["1429:102"] = true }
    uncovered = { [1429] = { { fileDataIDs = { 101 } }, { fileDataIDs = { 102 } } } }
    Fog:Open()
    Fog:Update(1850, 900, 2850, 1500)
    Fog:Draw(0.01, 1, 1, 1)
    Check(Fog.shown[p2] and not Fog.burning[p2] and Fog.banked[p2], "just past the view, it burns unseen")
    -- Both in view: the second waits its turn, and the view leaves it before that comes. It is kept, and burns when seen again.
    Fog:Update(0, 0, 3000, 3000)
    Fog:Draw(0.01, 1, 1, 1)
    Check(Fog.burning[p1] and Fog.burning[p2] and Fog.banked[p2], "come into view, they don't burn")
    Fog:Update(0, 900, 1300, 1500)
    for _ = 1, 20 do Fog:Draw(0.025, 1, 1, 1) end
    Check(Fog.burning[p1] and not Fog.burning[p2] and Fog.banked[p2], "out of view as its turn comes, it burns unseen")
    Check(Fog:Again(), "its turn given up, the view isn't laid out again")
    Fog:Update(0, 0, 3000, 3000)
    Fog:Draw(0.025, 1, 1, 1)
    Fog:Draw(0.025, 1, 1, 1)
    Check(Fog.burning[p2] and not Fog.banked[p2], "seen again, it doesn't burn")
    Burn(5)
    Fog:Close()
    uncovered = {}
    Open()
end
-- One burned while another still burns, and a third part is found just then: what has burned stays gone, also once the map is shut.
do
    local p1, p2 = Fog.pieces[1], Fog.pieces[2]
    Fog:Close()
    ns.db.fogLeft["Player-1-0001"] = { ["1429:101"] = true, ["1429:102"] = true, ["m1453"] = true }
    uncovered = { [1429] = { { fileDataIDs = { 101 } }, { fileDataIDs = { 102 } } } }
    Open()
    while Fog.burning[p1] do Fog:Draw(0.025, 1, 1, 1) end
    Check(Fog.burning[p2], "both end at once, so this tests nothing")
    uncovered[1453] = { area = { 5 } }
    handler()
    Fog:Update(0, 0, 3000, 3000)
    Fog:Draw(0.01, 1, 1, 1)
    Check(not Fog.banked[p1] and not Fog.burning[p1] and not Fog.shown[p1], "burned already, it comes back as paper and burns again")
    Check(Fog.burning[Fog.pieces[3]], "found while another burns, it doesn't burn")
    handler()
    Fog:Close()
    Check(not ns.db.fogLeft["Player-1-0001"]["1429:101"] and not ns.db.fogLeft["Player-1-0001"]["1429:102"], "seen burning, it is kept to burn again")
    uncovered = {}
    Open()
end
-- Switched on for the first time with the map open, and a part found before it is shut: that burns too.
do
    ns.db.fog = false
    Fog:Close()
    ns.db.fogLeft, uncovered = nil, {}
    Open()
    ns.db.fog = true
    Fog:Update(0, 0, 3000, 3000)
    Fog:Draw(0.01, 1, 1, 1)
    Check(not next(Fog.burning), "switched on, it burns with nothing found")
    uncovered = { [1429] = { { fileDataIDs = { 101 } } } }
    handler()
    Fog:Update(0, 0, 3000, 3000)
    Fog:Draw(0.01, 1, 1, 1)
    Check(Fog.burning[Fog.pieces[1]], "the first part found after it was switched on goes without burning")
    uncovered = {}
    Open()
end
-- The setting off: none.
ns.db.fog = false
Fog:Update(0, 0, 3000, 3001)
Check(Count(Fog.shown) == 0, "with the setting off, pieces shown: " .. Count(Fog.shown))

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("fog: all passed")
