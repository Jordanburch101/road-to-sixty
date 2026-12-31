local _, ns = ...

-- The look all our windows and panels share, so that they are alike (Jordan asked for one look throughout, #378): the game's own
-- art throughout, as he picked it for What's New.
--   a window or panel: the game's gold window frame (Frame; PortraitFrameTemplate gives windows the same one), dark leather in a
--     warm light inside it (Leather), the rod under a header (Rod), the game's close button (Close), the game's red buttons
--     (UIPanelButtonTemplate)
--   a small popup of words (the hours, a ferry's times): the game's tooltip frame (TooltipBackdropTemplate), as tooltips are
-- Whatever a patch takes away leaves a plain stand-in: a dark ground, a gold line, the frame's own ground.

local Look = {}
ns.Look = Look

Look.LEATHER, Look.ROD, Look.FRAME = "legacy-rewards-tracker-background-c60", "bank-divider-c60", "ButtonFrameTemplateNoPortrait"
Look.PAD = 12                   -- how far in from the gold frame's outer edge the contents of a panel lie

-- The leather over all of the region given (two points, or all of parent), a little lighter than it is. Gives its texture.
function Look.Leather(parent, layer, sub, from, to)
    local base = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 1)
    if from then base:SetPoint(unpack(from)) base:SetPoint(unpack(to)) else base:SetAllPoints() end
    base:SetColorTexture(0.07, 0.06, 0.05, 1)
    if not C_Texture.GetAtlasInfo(Look.LEATHER) then return base end
    base:SetAtlas(Look.LEATHER)
    base:SetVertexColor(1, 1, 1)
    local light = parent:CreateTexture(nil, layer or "BACKGROUND", nil, (sub or 1) + 1)
    light:SetAllPoints(base)
    light:SetAtlas(Look.LEATHER)
    light:SetVertexColor(0.55, 0.55, 0.55)
    light:SetBlendMode("ADD")
    return base
end

-- The rod: wide, centred on a point given by the caller (SetPoint), or a thin gold line. Gives its texture.
function Look.Rod(parent, wide, layer)
    local rod = parent:CreateTexture(nil, layer or "OVERLAY")
    if C_Texture.GetAtlasInfo(Look.ROD) then
        rod:SetAtlas(Look.ROD)
        rod:SetSize(wide + 6, 20)
    else
        rod:SetColorTexture(0.72, 0.55, 0.2)
        rod:SetSize(wide, 2)
    end
    return rod
end

-- The gold window frame round a frame of ours, over its ground and under its contents (raise them with Look.Over). Gives the
-- frame that holds it, or nothing where the client has no such layout.
function Look.Frame(frame)
    if not (NineSliceUtil and NineSliceUtil.ApplyLayoutByName) then return end
    local ok, edge = pcall(CreateFrame, "Frame", nil, frame, "NineSlicePanelTemplate")
    if not (ok and edge) then return end
    edge:SetAllPoints()
    edge:SetFrameLevel(frame:GetFrameLevel() + 1)
    if not pcall(NineSliceUtil.ApplyLayoutByName, edge, Look.FRAME) then edge:Hide() return end
    frame.edge = edge
    return edge
end

-- A frame's children lifted over its gold frame.
function Look.Over(frame)
    for _, child in ipairs({ frame:GetChildren() }) do
        if child ~= frame.edge then child:SetFrameLevel(frame:GetFrameLevel() + 4) end
    end
end

-- The game's close button in a frame's top right corner, as its windows have it. Gives the button.
function Look.Close(frame, onClick)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 1, 1)
    close:SetScript("OnClick", onClick or function() frame:Hide() end)
    return close
end
