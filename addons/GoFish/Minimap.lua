-- Go Fish: showing and hiding the button, and the minimap icon.
local _, ns = ...
local Print, btn, Data = ns.Print, ns.btn, ns.Data
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- Show / hide the button (remembered between sessions)
---------------------------------------------------------------------------
local pendingShown = false
local function ApplyShown()
    if InCombatLockdown() then pendingShown = true return end
    pendingShown = false
    if db and db.hidden then btn:Hide() else btn:Show() end
end
local function SetButtonShown(on)
    if not db then return end
    db.hidden = (not on) or nil
    if InCombatLockdown() then Print("The button will " .. (on and "show" or "hide") .. " after combat.") end
    ApplyShown()
    if ns.RefreshOptions then ns.RefreshOptions() end
end

---------------------------------------------------------------------------
-- Minimap button: click toggles the fishing UI, drag moves it round the minimap
---------------------------------------------------------------------------
local mmButton

local function PlaceMinimapButton()
    local a = math.rad((db and db.minimapAngle) or Data.MINIMAP.DEFAULT_ANGLE)
    local radius = (Minimap:GetWidth() / 2) + Data.MINIMAP.EDGE_OFFSET
    mmButton:ClearAllPoints()
    mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
end

local function ToggleFishingUI()
    if not db then return end
    local show = db.hidden and true or false
    SetButtonShown(show)
end

local function CreateMinimapButton()
    local b = CreateFrame("Button", "GoFishMinimapButton", Minimap)
    mmButton = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetTexture("Interface\\AddOns\\GoFish\\Media\\fish")
    icon:SetPoint("TOPLEFT", 7, -5)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" or IsShiftKeyDown() then ns.OpenOptions() else ToggleFishingUI() end
    end)

    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            cx, cy = cx / scale, cy / scale
            db.minimapAngle = math.deg((math.atan2 or math.atan)(cy - my, cx - mx))
            PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Go Fish!")
        GameTooltip:AddLine("Left-click: show/hide the fishing button", 1, 1, 1)
        GameTooltip:AddLine("Right-click or Shift-click: options", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this icon", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceMinimapButton()
end

function ns.ShownOnCombatEnd() if pendingShown then ApplyShown() end end
ns.ApplyShown, ns.SetButtonShown, ns.CreateMinimapButton = ApplyShown, SetButtonShown, CreateMinimapButton
