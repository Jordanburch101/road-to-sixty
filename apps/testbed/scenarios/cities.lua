-- seconds: 45
-- unstopped
-- The relief map's cities open under the pointer (with --addon for Road to Sixty and for Smooth Map Assets): the
-- Undercity, then Ironforge, which the picture shows. Both are held to having opened, and the first to having shut.
return function(Drive, World)
    World.Stand(0, -9464, 62, 0.6)
    Drive.Slash("/rts seed confirm")
    Drive.Wait(1)
    Drive.Slash("/rts map")
    Drive.Wait(1)
    local canvas = EnumerateFrames()
    while canvas and not (canvas:IsVisible() and canvas:DoesClipChildren() and canvas:IsMouseWheelEnabled()
        and canvas:GetWidth() > 400) do canvas = EnumerateFrames(canvas) end
    assert(canvas and SmoothMapAssets, "no map, or none on the relief")

    -- How many textures of an open city show.
    local function Open(city)
        local n = 0
        local function Count(frame)
            for _, region in ipairs({ frame:GetRegions() }) do
                if region:IsObjectType("Texture") and region:IsVisible() and region:GetAlpha() > 0.9
                    and tostring(region:GetTexture()):find("open\\" .. city, 1, true) then n = n + 1 end
            end
            for _, child in ipairs({ frame:GetChildren() }) do Count(child) end
        end
        Count(canvas)
        return n
    end
    -- A place on the picture, from where one of its textures lies: "...Tiles\\4\\2_1" is the third across, second down.
    local function Aim(x, y)
        local at
        local function Look(frame)
            for _, region in ipairs({ frame:GetRegions() }) do
                local file = region:IsObjectType("Texture") and region:IsVisible() and region:GetTexture()
                local level, col, row = tostring(file):match("Tiles\\(%d)\\(%d+)_(%d+)$")
                if col then at = { region, tonumber(col), tonumber(row), tonumber(level) } end
            end
            for _, child in ipairs({ frame:GetChildren() }) do if not at then Look(child) end end
        end
        Look(canvas)
        local tile, side = at[1], (SmoothMapAssets.size - 2 * SmoothMapAssets.gutter) * 2 ^ (8 - at[4])
        local k = tile:GetEffectiveScale() / canvas:GetEffectiveScale()
        local left = (tile:GetLeft() + (x / side - at[2]) * tile:GetWidth()) * k
        local top = (tile:GetTop() - (y / side - at[3]) * tile:GetHeight()) * k
        Drive.Move(canvas, (left - canvas:GetLeft()) / canvas:GetWidth(), (canvas:GetTop() - top) / canvas:GetHeight())
    end
    local function Visit(name)
        Drive.Wheel(-18)
        Drive.Wait(1)
        for _, city in ipairs(SmoothMapAssets.cities) do
            if city.name == name then
                for _ = 1, 3 do
                    Aim(city.x + city.w / 2, city.y + city.h / 2)
                    Drive.Wheel(4)
                    Drive.Wait(0.6)
                end
                Aim(city.x + city.w / 2, city.y + city.h / 2)
            end
        end
        Drive.Wait(1)
    end
    Visit("underpit")
    assert(Open("underpit") > 0, "the Undercity did not open")
    Visit("ironhill")
    assert(Open("ironhill") > 0, "Ironforge did not open")
    assert(Open("underpit") == 0, "the Undercity stayed open")
end
