local _, ns = ...

-- The look all our windows and panels share, so that they are alike (Jordan asked for one look throughout, #378): the game's own
-- art throughout, as he picked it for What's New.
--   a window or panel: the game's gold window frame (Frame; PortraitFrameTemplate gives windows the same one), dark leather in a
--     warm light inside it (Leather: cropped, never stretched; dark for a panel over a picture), a title in its bar (Title), the
--     rod under a header (Rod), the game's close button (Close), the game's red buttons
--     (UIPanelButtonTemplate)
--   a small popup of words (the hours, a ferry's times): the game's tooltip frame (TooltipBackdropTemplate), as tooltips are
-- Whatever a patch takes away leaves a plain stand-in: a dark ground, a gold line, the frame's own ground.

local Look = {}
ns.Look = Look

Look.LEATHER, Look.ROD, Look.FRAME = "legacy-rewards-tracker-background-c60", "bank-divider-c60", "ButtonFrameTemplateNoPortrait"
Look.PAD = 12                   -- how far in from the gold frame's outer edge the contents of a panel lie

-- As much of an atlas's picture (info) as the texture's shape takes, from its middle.
local function Crop(tex, info)
    local w, h = tex:GetSize()
    if not (w and h and w > 0 and h > 0) then return end
    local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local aw, ah = info.width, info.height
    if w / h < aw / ah then
        local keep = (r - l) * (w / h) / (aw / ah)
        local mid = (l + r) / 2
        tex:SetTexCoord(mid - keep / 2, mid + keep / 2, t, b)
    else
        local keep = (b - t) * (aw / ah) / (w / h)
        local mid = (t + b) / 2
        tex:SetTexCoord(l, r, mid - keep / 2, mid + keep / 2)
    end
end

-- The leather over all of the region given (two points, or all of parent), a little lighter than it is, or with dark darker: never
-- stretched, but as much of it as the region's shape takes, from its middle (one picture, 813 by 510, laid in a tall panel would
-- be drawn out). Gives its texture.
function Look.Leather(parent, layer, sub, from, to, dark)
    local base = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 1)
    if from then base:SetPoint(unpack(from)) base:SetPoint(unpack(to)) else base:SetAllPoints() end
    base:SetColorTexture(0.07, 0.06, 0.05, 1)
    local info = C_Texture.GetAtlasInfo(Look.LEATHER)
    if not (info and info.file) then return base end
    local layers = { base }
    base:SetTexture(info.file)
    base:SetVertexColor(dark and 0.6 or 1, dark and 0.6 or 1, dark and 0.6 or 1)
    if not dark then
        local light = parent:CreateTexture(nil, layer or "BACKGROUND", nil, (sub or 1) + 1)
        light:SetAllPoints(base)
        light:SetTexture(info.file)
        light:SetVertexColor(0.55, 0.55, 0.55)
        light:SetBlendMode("ADD")
        layers[2] = light
    end
    local function Fit() for _, tex in ipairs(layers) do Crop(tex, info) end end
    parent:HookScript("OnSizeChanged", Fit)
    parent:HookScript("OnShow", Fit)
    Fit()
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

-- A title in the gold frame's bar along its top, as the game's windows have one. Gives its text. (Contents start under the bar:
-- Look.TOP from the frame's top.)
Look.TOP = 26
function Look.Title(frame, text)
    -- (on a frame of its own, over the gold frame's, which would cover the frame's own text)
    local bar = CreateFrame("Frame", nil, frame)
    bar:SetAllPoints()
    bar:SetFrameLevel(frame:GetFrameLevel() + 4)
    local title = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -5)
    title:SetText(text)
    return title
end

-- The game's close button in a frame's top right corner, as its windows have it. Gives the button.
function Look.Close(frame, onClick)
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 1, 1)
    close:SetScript("OnClick", onClick or function() frame:Hide() end)
    return close
end
