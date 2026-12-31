-- The fog of war (Fog.lua) on a stand-in for the game: which pieces show for what the game says is uncovered, a piece
-- going as its part is uncovered, nothing at all with the setting off. Run from apps/smooth-map with `luajit tests/fog_test.lua`.
local failed = 0
local function Check(ok, what)
    if ok then return end
    failed = failed + 1
    print(what)
end

-- The game, as far as Fog.lua asks it.
local textures = {}
local function Texture()
    local t = { shown = false, alpha = 1 }
    function t:SetTexture(file) self.file = file end
    function t:SetTexCoord() end
    function t:SetPoint() end
    function t:SetSize(w, h) self.w, self.h = w, h end
    function t:SetVertexColor(r, g, b) self.r, self.g, self.b = r, g, b end
    function t:SetAlpha(a) self.alpha = a end
    function t:Show() self.shown = true end
    function t:Hide() self.shown = false end
    textures[#textures + 1] = t
    return t
end
local handler
function CreateFrame()
    return { RegisterEvent = function() end, SetScript = function(_, _, fn) handler = fn end }
end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function CreateVector2D(x, y) return { x = x, y = y } end
local uncovered = {}
C_MapExplorationInfo = {
    GetExploredMapTextures = function(map) return uncovered[map] or {} end,
    GetExploredAreaIDsAtPosition = function(map) return uncovered[map] and uncovered[map].area or nil end,
}
-- Two overlays of one zone side by side, a city with none, and Zephras Isle, far apart.
SmoothMapAssets = { fog = { size = 2048, px = 4, sheets = 1,
    keys = { { map = 1429, file = 101 }, { map = 1429, file = 102 }, { map = 1453 }, { isle = 2991 } },
    pieces = { "1,1,0,0,100,100,1000,1000", "2,1,100,0,100,100,1400,1000", "3,1,200,0,50,50,900,1100", "4,1,0,200,100,100,20000,8000" } } }
local ns = { db = { fog = true } }
function ns.Soft(t) return t end
local layer = { CreateTexture = function() return Texture() end }
assert(loadfile("SmoothMap/Fog.lua"))("SmoothMap", ns)
local Fog = ns.Fog
Fog:Create(layer)
Check(#Fog.pieces == 4, "pieces read: " .. #Fog.pieces)

local function Shown()
    local n = 0
    for _ in pairs(Fog.shown) do n = n + 1 end
    return n
end

-- Nothing uncovered: all that is in view shows, as one texture each, the isle being out of it.
Fog:Open()
Fog:Update(0, 0, 3000, 3000)
Check(Shown() == 3, "nothing uncovered, pieces shown: " .. Shown())
Check(#textures == 3, "a texture each: " .. #textures)
Check(Fog.pieces[1].tex.w == 400 and Fog.pieces[3].tex.w == 200, "a piece's size in picture units")
-- One overlay uncovered while the map is open: it burns away over FADES, the rest stays.
uncovered[1429] = { { fileDataIDs = { 101, 1 } } }
handler()
Check(Fog:Again(), "the view isn't laid out again")
Check(not Fog:Again(), "it is laid out again more than once")
Fog:Update(0, 0, 3000, 3000)
Check(Shown() == 3, "the uncovered one goes at once, not burning away")
Fog:Draw(0.5, 1, 1, 1)
local going = Fog.pieces[1]
Check(going.tex.shown and going.tex.alpha < 1 and going.tex.alpha > 0, "half way through, not fading: " .. going.tex.alpha)
Fog:Draw(2, 1, 1, 1)
Check(not going.tex.shown and Shown() == 2, "not gone after it burned away")
-- The city with no overlays: as soon as anything of it is uncovered.
uncovered[1453] = { area = { 5 } }
handler()
Fog:Update(0, 0, 3000, 3000)
Fog:Draw(2, 1, 1, 1)
Check(Shown() == 1, "the city still shows")
-- Opened again: what is uncovered shows as it is, nothing fades.
uncovered[1429] = nil
Fog:Open()
Fog:Update(0, 0, 3000, 3000)
Check(Shown() == 2 and Fog.pieces[1].tex.alpha == 1, "opened again, not as it is")
-- By night the paper keeps some of its tone.
Fog:Draw(0.1, 0.1, 0.1, 0.2)
Check(Fog.pieces[1].tex.r > 0.4, "the paper is as dark as the night")
-- Where it lies, for what is drawn over it.
Check(Fog:Hidden(1100, 1100) and not Fog:Hidden(5000, 5000), "Hidden() doesn't say where the paper is")
-- The setting off: none.
ns.db.fog = false
Fog:Update(0, 0, 3000, 3000)
Check(Shown() == 0, "with the setting off, pieces shown: " .. Shown())

if failed > 0 then
    print(failed .. " failed")
    os.exit(1)
end
print("fog: all passed")
