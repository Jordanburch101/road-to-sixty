local _, ns = ...

-- What the game does by where the pointer is on the map. It asks the flat
-- map, which lies under ours at another place and size, so here it is done
-- by the place on the painted one:
--
--   a map pin: a click with Ctrl held, or after the pin button. The game's
--     own handler is told the place but reads the flat map once more. What
--     it sets by a click that isn't ours to take (on another pin, or by
--     another addon) is set again at the right place, by a hook
--   the names and objectives of quest areas: the game's own tooltip is taken
--     away, and one like it shown for the area that is under the pointer
--
-- Other addons ask the flat map as well. While a click is handed on to
-- them, that is slid to where it has the pointer over the right place (As);
-- for what they show as one points at something there is SmoothMapAPI.
--
-- Nothing of the map's is written to.

local Pointing = {}
ns.Pointing = Pointing

local map, canvas, Place        -- Place(): the zone under the pointer, and where in it (0 to 1), or nil

-- Whether a click is to put a pin.
function Pointing:Wants(button)
    if button ~= "LeftButton" then return false end
    local rule = Enum.GameRule and Enum.GameRule.WorldMapTrackingPinDisabled
    if rule and C_GameRules.IsGameRuleActive(rule) then return false end
    local toggle = map.WorldMapTrackingPinButton
    return IsControlKeyDown() or toggle ~= nil and toggle.isActive == true
end

local ours = false
function Pointing:Pin()
    local zone, at = Place()
    if not (zone and C_Map.CanSetUserWaypointOnMap(zone)) then
        UIErrorsFrame:AddMessage(MAP_PIN_INVALID_MAP, RED_FONT_COLOR:GetRGBA())
        return
    end
    PlaySound(IsControlKeyDown() and SOUNDKIT.UI_MAP_WAYPOINT_CONTROL_CLICK or SOUNDKIT.UI_MAP_WAYPOINT_CLICK_TO_PLACE)
    ours = true
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(zone, at.x, at.y))
    ours = false
    C_SuperTrack.SetSuperTrackedUserWaypoint(false)
end

local function Set(point)
    if ours or not ns.Map:Painted() or not canvas:IsMouseOver() or type(point) ~= "table" or point.uiMapID ~= map:GetMapID() then return end
    local x, y = map:GetNormalizedCursorPosition()
    if not (x and point.position) or math.abs(point.position.x - x) + math.abs(point.position.y - y) > 0.0005 then return end
    local zone, at = Place()
    if not (zone and C_Map.CanSetUserWaypointOnMap(zone)) then return end
    ours = true
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(zone, at.x, at.y))
    ours = false
end

-- Does something with the flat map slid so that the pointer is at x, y of it (0 to 1). It is back before anything is drawn. Which
-- way it goes, and how far, is tried first; where it doesn't move, all is as without this.
function Pointing:As(x, y, act)
    local scroll = map.ScrollContainer
    local was, across, down = { scroll:GetHorizontalScroll(), scroll:GetVerticalScroll() }, nil, nil
    local function At() return map:GetNormalizedCursorPosition() end
    local flat, s = map:GetCanvas(), map:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    local scale = map:GetCanvasScale() or 1
    -- (not by its own answer, which stops at the map's edges)
    local function Left() return flat:GetLeft() or 0 end
    local function Top() return flat:GetTop() or 0 end
    local left, top = Left(), Top()
    scroll:SetHorizontalScroll(was[1] + 10)
    scroll:SetVerticalScroll(was[2] + 10)
    across, down = (Left() - left) / 10, (Top() - top) / 10
    if across ~= 0 and down ~= 0 then
        scroll:SetHorizontalScroll(was[1] + (cx / s / scale - x * flat:GetWidth() - left) / across)
        scroll:SetVerticalScroll(was[2] + (cy / s / scale + y * flat:GetHeight() - top) / down)
    end
    local ok, why = pcall(act, At())
    scroll:SetHorizontalScroll(was[1])
    scroll:SetVerticalScroll(was[2])
    if not ok then geterrorhandler()(why) end
end

-- For other addons (API.md).
SmoothMapAPI = { version = 1 }
function SmoothMapAPI.IsPainted() return map ~= nil and ns.Map:Painted() == true end
function SmoothMapAPI.PlaceAtPointer(mapID)
    if not SmoothMapAPI.IsPainted() or not canvas:IsMouseOver() then return end
    local on, at = Place(mapID)
    if on then return on, at.x, at.y end
end

-- Quest areas: the frame the game draws them in knows which is at a place.
local blob, tip, since = nil, nil, 0
local function Hide()
    if tip and GameTooltip:GetOwner() == canvas then GameTooltip:Hide() end
    tip = nil
end
function Pointing:Found(pin)
    if blob or not (pin.UpdateMouseOverTooltip and pin.UpdateTooltip) then return end
    blob = pin
    hooksecurefunc(pin, "UpdateTooltip", function()
        if ns.Map:Painted() and GameTooltip:GetOwner() == pin and not pin:IsMouseMotionEnabled() then GameTooltip:Hide() end
    end)
end

function Pointing:Step(elapsed)
    since = since + elapsed
    if since < 0.1 then return end
    since = 0
    if not (blob and blob:IsVisible() and canvas:IsMouseMotionFocus()) then return Hide() end
    local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
    if owner and owner ~= canvas and owner ~= blob then return end
    if owner == canvas and not tip then return end          -- (a boat's, or some other of ours)
    local zone, at = Place(map:GetMapID())
    local quest, count = nil, nil
    if zone then quest, count = blob:UpdateMouseOverTooltip(at.x, at.y) end
    local index = quest and C_QuestLog.GetLogIndexForQuestID(quest)
    if not index then return Hide() end
    if tip == quest then return end
    tip = quest
    GameTooltip:SetOwner(canvas, "ANCHOR_CURSOR_RIGHT", 5, 2)
    GameTooltip:SetText(C_QuestLog.GetTitleForQuestID(quest) or "")
    local all = GetNumQuestLeaderBoards(index)
    for i = 1, all do
        local text, finished, _
        if count == all then
            text, _, finished = GetQuestPOILeaderBoard(blob:GetTooltipIndex(i), index)
        else
            text, _, finished = GetQuestLogLeaderBoard(i, index)
        end
        if text and not finished then GameTooltip:AddLine(QUEST_DASH .. text, 1, 1, 1, true) end
    end
    GameTooltip:Show()
end

function Pointing:Create(worldMap, painted, place)
    map, canvas, Place = worldMap, painted, place
    hooksecurefunc(C_Map, "SetUserWaypoint", Set)
end
