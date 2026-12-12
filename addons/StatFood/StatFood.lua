-- StatFood (c) 2026 Status kuo
-- Reminds you to eat stat food while the "Well Fed" buff is missing or about to expire.

local BUFF_NAME = "Well Fed"
local WARN_SECONDS = 30    -- "wearing off" = this many seconds left or fewer
local CHECK_INTERVAL = 5   -- seconds between checks (covers the buff running down)

local DEFAULTS = { food = "", x = 0, y = 150, minimapAngle = 200 }

-- true once the player dismisses the reminder; lasts until the buff is seen healthy again.
-- Never saved, so logging in again always starts fresh.
local dismissed = false

----------------------------------------------------------------------
-- buff lookup
----------------------------------------------------------------------
-- returns seconds left on the Well Fed buff (math.huge if it has no timer), or nil if absent
local function WellFedRemaining()

    for i = 1, 40 do

        local name, expires

        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
            if not a then return nil end
            name, expires = a.name, a.expirationTime
        else
            local n, _, _, _, _, e = UnitBuff("player", i)
            if not n then return nil end
            name, expires = n, e
        end

        if name == BUFF_NAME then
            if not expires or expires == 0 then return math.huge end
            return expires - GetTime()
        end
    end

    return nil
end

----------------------------------------------------------------------
-- reminder frame
----------------------------------------------------------------------
local alert = CreateFrame("Frame", "StatFoodAlert", UIParent, "BackdropTemplate")
alert:SetSize(260, 80)
alert:SetFrameStrata("HIGH")
alert:SetMovable(true)
alert:EnableMouse(true)
alert:RegisterForDrag("LeftButton")
alert:SetClampedToScreen(true)
alert:Hide()

local title = alert:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
title:SetPoint("TOP", 0, -10)
title:SetTextColor(1, 0.82, 0)

title:SetText("Eat your stat food!")

local BUTTON_W, BUTTON_GAP, PAD = 70, 4, 10

local dismissButton = CreateFrame("Button", nil, alert, "UIPanelButtonTemplate")
dismissButton:SetSize(BUTTON_W, 20)
dismissButton:SetPoint("BOTTOM", 0, PAD)
dismissButton:SetText("Dismiss")

local OpenConfig   -- defined with the config panel below

local configButton = CreateFrame("Button", nil, alert, "UIPanelButtonTemplate")
configButton:SetSize(BUTTON_W, 20)
configButton:SetPoint("RIGHT", dismissButton, "LEFT", -BUTTON_GAP, 0)
configButton:SetText("Config")
configButton:SetScript("OnClick", function() OpenConfig() end)

-- fit the frame snugly around the text and the buttons
local function FitFrame()
    local w = math.max(title:GetStringWidth(), BUTTON_W * 3 + BUTTON_GAP * 2)
    alert:SetSize(w + PAD * 2, PAD + title:GetStringHeight() + 6 + 20 + PAD)
end

-- secure button: runs "/use <food>" so the name is looked up in your bags. Its attributes can't change in combat.
local eatButton = CreateFrame("Button", "StatFoodEatButton", alert, "SecureActionButtonTemplate,UIPanelButtonTemplate")
eatButton:SetSize(70, 20)
eatButton:SetPoint("RIGHT", configButton, "LEFT", -BUTTON_GAP, 0)
eatButton:SetText("Eat")
-- newer clients fire secure buttons on key-down, older ones on key-up; take both
eatButton:RegisterForClicks("AnyUp", "AnyDown")
eatButton:SetAttribute("type", "macro")

local appliedFood   -- food name currently on the eat button

local function ApplyEatButton()
    if InCombatLockdown() then return false end
    local food = StatFoodDB.food
    if food ~= appliedFood then
        eatButton:SetAttribute("macrotext", food ~= "" and ("/use " .. food) or nil)
        appliedFood = food
    end
    eatButton:SetShown(food ~= "")
    -- keep the visible buttons centered under the text
    dismissButton:ClearAllPoints()
    local buttons = food ~= "" and 3 or 2
    dismissButton:SetPoint("BOTTOM", (buttons - 1) * (BUTTON_W + BUTTON_GAP) / 2, PAD)
    return true
end

alert:SetScript("OnDragStart", alert.StartMoving)
alert:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local _, _, _, x, y = self:GetPoint()
    StatFoodDB.x, StatFoodDB.y = x, y
end)

local function Place()
    alert:ClearAllPoints()
    alert:SetPoint("CENTER", UIParent, "CENTER", StatFoodDB.x, StatFoodDB.y)
end

----------------------------------------------------------------------
-- decide whether to show
----------------------------------------------------------------------
local function Refresh()

    local left = WellFedRemaining()

    -- fed with time to spare: a later dip below the warning should remind again
    if left and left > WARN_SECONDS then
        dismissed = false
    end

    local needFood = not left or left <= WARN_SECONDS

    if not needFood or dismissed or UnitIsDeadOrGhost("player") then
        alert:Hide()
        return
    end

    ApplyEatButton()   -- in combat this waits; PLAYER_REGEN_ENABLED refreshes again
    alert:Show()
end

dismissButton:SetScript("OnClick", function()
    dismissed = true
    alert:Hide()
end)

----------------------------------------------------------------------
-- config panel (in the game's options window, AddOns tab)
----------------------------------------------------------------------
local panel = CreateFrame("Frame")
panel.name = "StatFood"

local heading = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
heading:SetPoint("TOPLEFT", 16, -16)
heading:SetText("StatFood")

local label = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
label:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -20)
label:SetText("Stat food to eat (type its name):")

local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
box:SetSize(300, 24)
box:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 6, -8)
box:SetAutoFocus(false)
box:SetMaxLetters(80)

local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -6, -8)
hint:SetText("Press Enter to save. Also: /statfood <name>")

local function SaveFood()
    if not StatFoodDB then return end
    StatFoodDB.food = strtrim(box:GetText())
    Refresh()
end

box:SetScript("OnEnterPressed", function(self) SaveFood() self:ClearFocus() end)
box:SetScript("OnEditFocusLost", SaveFood)
box:SetScript("OnEscapePressed", function(self)
    self:SetText(StatFoodDB.food)
    self:ClearFocus()
end)
panel:SetScript("OnShow", function() box:SetText(StatFoodDB.food) end)

local handle   -- Settings category (new API) or false (old Interface Options)
pcall(function()
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        handle = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(handle)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
        handle = false
    end
end)

function OpenConfig()
    if handle and Settings and Settings.OpenToCategory then
        if pcall(Settings.OpenToCategory, handle.GetID and handle:GetID() or handle.ID) then return end
    elseif handle == false and InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)   -- first call can land on the wrong page
        return
    end
    print("StatFood: open Options > AddOns > StatFood, or type /statfood <food name>")
end

----------------------------------------------------------------------
-- minimap button (pizza slice)
----------------------------------------------------------------------
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local mmButton

local function PlaceMinimapButton()
    local a = math.rad(StatFoodDB.minimapAngle)
    local radius = (Minimap:GetWidth() / 2) + 5
    mmButton:ClearAllPoints()
    mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
end

local function CreateMinimapButton()
    local b = CreateFrame("Button", "StatFoodMinimapButton", Minimap)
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
    icon:SetTexture("Interface\\AddOns\\StatFood\\Media\\pizza")
    icon:SetPoint("TOPLEFT", 7, -5)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            dismissed = false   -- bring the reminder back
            Refresh()
        else
            OpenConfig()
        end
    end)

    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            StatFoodDB.minimapAngle = math.deg(atan2(cy / scale - my, cx / scale - mx))
            PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("StatFood")
        local food = StatFoodDB.food
        GameTooltip:AddLine(food ~= "" and ("Food: " .. food) or "No food set", 1, 1, 1)
        GameTooltip:AddLine("Left-click: set your food", 1, 1, 1)
        GameTooltip:AddLine("Right-click: show the reminder again", 1, 1, 1)
        GameTooltip:AddLine("Drag: move this icon", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceMinimapButton()
end

SLASH_STATFOOD1 = "/statfood"
SLASH_STATFOOD2 = "/sf"
SlashCmdList["STATFOOD"] = function(msg)
    msg = strtrim(msg or "")
    if msg == "" then
        OpenConfig()
    elseif msg == "show" then
        dismissed = false
        Refresh()
    else
        StatFoodDB.food = msg
        print("StatFood: food set to " .. msg)
        Refresh()
    end
end

----------------------------------------------------------------------
-- events
----------------------------------------------------------------------
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("UNIT_AURA")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_DEAD")
events:RegisterEvent("PLAYER_ALIVE")
events:RegisterEvent("PLAYER_UNGHOST")

events:SetScript("OnEvent", function(_, event, arg1)

    if event == "ADDON_LOADED" then
        if arg1 ~= "StatFood" then return end
        StatFoodDB = StatFoodDB or {}
        for k, v in pairs(DEFAULTS) do
            if StatFoodDB[k] == nil then StatFoodDB[k] = v end
        end
        Place()
        CreateMinimapButton()
        title:SetFont(STANDARD_TEXT_FONT, 28, "OUTLINE")
        FitFrame()
        return
    end

    if event == "UNIT_AURA" and arg1 ~= "player" then return end

    if StatFoodDB then Refresh() end
end)

-- the buff running down produces no event, so look again every few seconds
C_Timer.NewTicker(CHECK_INTERVAL, function()
    if StatFoodDB then Refresh() end
end)
