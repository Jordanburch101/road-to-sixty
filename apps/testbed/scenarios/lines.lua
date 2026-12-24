-- seconds: 4
-- Lines drawn the ways the map draws its path: does the simulator draw each? (From the left: plain, thin, in a scaled child, clipped and scaled, by a texture.)
return function(Drive)
    local back = CreateFrame("Frame", nil, UIParent)
    back:SetFrameStrata("DIALOG")
    back:SetSize(1000, 300)
    back:SetPoint("CENTER")
    local bg = back:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.1, 0.1, 0.1)
    local function Put(parent, x, scale, thick, how)
        local line = parent:CreateLine(nil, "ARTWORK")
        line:SetThickness(thick / scale)
        if how then line:SetTexture(how) line:SetVertexColor(0.25, 0.6, 1) else line:SetColorTexture(0.25, 0.6, 1, 1) end
        line:SetStartPoint("TOPLEFT", parent, x / scale, -40 / scale)
        line:SetEndPoint("TOPLEFT", parent, (x + 120) / scale, -260 / scale)
        line:Show()
    end
    Put(back, 40, 1, 4)
    Put(back, 200, 1, 1.2)
    local clip = CreateFrame("Frame", nil, back)
    clip:SetPoint("TOPLEFT")
    clip:SetSize(1000, 200)
    clip:SetClipsChildren(true)
    for i, scale in ipairs({ 1, 30, 0.05 }) do
        local child = CreateFrame("Frame", nil, clip)
        child:SetScale(scale)
        child:SetSize(10, 10)
        child:SetPoint("TOPLEFT")
        Put(child, 200 + i * 160, scale, 4)
    end
    Put(back, 840, 1, 4, "Interface\\Buttons\\WHITE8X8")
    Drive.Wait(1)
end
