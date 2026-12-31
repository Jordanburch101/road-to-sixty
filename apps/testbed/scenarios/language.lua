-- seconds: 45
-- unstopped
-- Smooth Map in a client in another language (--addon for it and its assets): its names are plain text there, in the game's own words,
-- none over another; and its bar, settings, glow and boats do as they do in English.
local LOCALE = "deDE"
local WORDS = { [1429] = "Wald von Elwynn", [1436] = "Westfall", [1431] = "D\195\164mmerwald", [1434] = "Schlingendorntal", [1433] = "Rotkammgebirge", [1415] = "\195\150stliche K\195\182nigreiche", [1419] = "Verw\195\188stete Lande" }
GetLocale = function() return LOCALE end
local Info = C_Map.GetMapInfo
C_Map.GetMapInfo = function(id)
    local info = Info(id)
    if info and WORDS[id] then info.name = WORDS[id] end
    return info
end
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/sm") Drive.Slash("/sm time 12")
    Drive.Wait(1)
    local canvas = SmoothMapCanvas
    local map, names = canvas.map, canvas.names
    local function Text(what)
        local found
        local function Look(f)
            for _, r in ipairs({ f:GetRegions() }) do
                if r:IsObjectType("FontString") and r:IsVisible() and (r:GetText() or ""):lower():find(what:lower(), 1, true) then found = r end
            end
            for _, c in ipairs({ f:GetChildren() }) do if c:IsVisible() then Look(c) end end
        end
        Look(canvas)
        return found
    end
    local plain, pictures = 0, 0
    local function At(x, y, zoom)
        map:Look(x, y, zoom)
        Drive.Wait(0.8)
        local all = {}
        for n in pairs(names.shown) do
            if n.plain then plain = plain + 1 else pictures = pictures + 1 end
            local cx, cy = n.art:GetCenter()
            all[#all + 1] = { cx, cy, n.plain and n.art:GetStringWidth() / 2 or n.long * n.size / 2, n.size * 0.45 }
            for i = 1, #all - 1 do
                local o, t = all[i], all[#all]
                assert(math.abs(o[1] - t[1]) >= o[3] + t[3] - 2 or math.abs(o[2] - t[2]) >= o[4] + t[4] - 2, "two lie on each other at " .. zoom)
            end
        end
    end
    for _, zoom in ipairs({ 0.001, 0.05, 0.09, 0.2, 0.4, 0.8 }) do At(38800, 17000, zoom) end
    Testbed.Say("note", plain, "names as text,", pictures, "as pictures")
    assert(plain > 10 and pictures == 0, "names in English")
    map:Look(38800, 17000, 0.09)
    Drive.Wait(0.5)
    assert(Text("Wald von Elwynn") or Text("Westfall"), "no zone in its own words")
    assert(canvas.bar.you:GetText():find("Wald von Elwynn", 1, true), "the bar says " .. canvas.bar.you:GetText())
    canvas.settings:Toggle()
    for i = 1, canvas.settings.panel.pages do canvas.settings.panel.Turn(i) Drive.Wait(0.1) end
    canvas.settings:Toggle()
    Drive.Slash("/sm changes")
    Drive.Wait(0.3)
    SmoothMapWhatsNew:Hide()
    map:Look(38800, 17000, 0.12)
    Drive.Wait(1)
end
