-- Go Fish: the options panel (Esc > Options > AddOns > Go Fish!, or /gf).
local _, ns = ...
local Print, Compat, btn = ns.Print, ns.Compat, ns.btn
local UpdateLabel, UpdateAutoLoot = ns.UpdateLabel, ns.UpdateAutoLoot
local SetEasy, ApplyBinding, SetButtonShown = ns.SetEasy, ns.ApplyBinding, ns.SetButtonShown
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- Options panel (Esc > Options > AddOns > Go Fish!, or /gf)
---------------------------------------------------------------------------
local panel = CreateFrame("Frame", "GoFishOptions", UIParent)
panel.name = "Go Fish!"
panel:Hide()

local function MakeCheck(name, text, y, onClick)
    local cb = CreateFrame("CheckButton", name, panel, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, y)
    local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    fs:SetText(text)
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return cb
end

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
title:SetText("Go Fish!")
local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
sub:SetText("Changes apply right away.")

local optShow = MakeCheck("GoFishOptShow", "Show the button on screen", -64, function(on) SetButtonShown(on) end)
local optEasy = MakeCheck("GoFishOptEasy", "Easy mode: one key equips, casts, then hooks and loots the bobber", -96, function(on) SetEasy(on) end)

-- key picker
local keyLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
keyLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 52, -132)
keyLabel:SetText("Easy mode key:")
local keyBtn = CreateFrame("Button", "GoFishOptKey", panel, "UIPanelButtonTemplate")
keyBtn:SetSize(150, 24)
keyBtn:SetPoint("LEFT", keyLabel, "RIGHT", 10, 0)
local keyClear = CreateFrame("Button", "GoFishOptKeyClear", panel, "UIPanelButtonTemplate")
keyClear:SetSize(60, 24)
keyClear:SetPoint("LEFT", keyBtn, "RIGHT", 6, 0)
keyClear:SetText("Clear")
local keyHint = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
keyHint:SetPoint("TOPLEFT", keyLabel, "BOTTOMLEFT", 0, -8)
keyHint:SetText("Click the box, then press a key, a key with Shift/Ctrl/Alt, or a mouse button. Esc cancels.")

local optLure = MakeCheck("GoFishOptLure", "Apply lures automatically", -196, function(on)
    if not db then return end
    db.noLure = (not on) or nil
    UpdateLabel()
end)
local optFood = MakeCheck("GoFishOptFood", "Eat Food", -292, function(on)
    if not db then return end
    db.noFood = (not on) or nil
    UpdateLabel()
end)
local optLoot = MakeCheck("GoFishOptLoot", "Auto-loot while fishing", -228, function(on)
    if not db then return end
    db.noAutoLoot = (not on) or nil
    UpdateAutoLoot()
end)
local optSound = MakeCheck("GoFishOptSound", "Fishing sound boost (louder splash, music and ambience muted while fishing)", -260, function(on)
    if not db then return end
    db.sound = on or nil
end)

local resetPos = CreateFrame("Button", "GoFishOptResetPos", panel, "UIPanelButtonTemplate")
resetPos:SetSize(170, 24)
resetPos:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -336)
resetPos:SetText("Reset button position")
resetPos:SetScript("OnClick", function()
    if InCombatLockdown() then Print("Can't move the button in combat.") return end
    if db then db.pos = nil end
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", UIParent, "CENTER", 0, -200)
    Print("Button position reset.")
end)
local warn = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
warn:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -376)
warn:SetWidth(520)
warn:SetJustifyH("LEFT")
warn:SetTextColor(1, 0.6, 0.2)
local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
note:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -422)
note:SetWidth(520)
note:SetJustifyH("LEFT")
note:SetText("With the button hidden you can still fish using the Easy mode key, or a macro / keybind with:  /click GoFishButton")

-- key capture
local listening = false
local MODIFIER_KEYS = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1 }
local MOUSE_NAMES = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function KeyText()
    return (db and db.key) or "not set"
end

local function RefreshOptions()
    if not db then return end
    optShow:SetChecked(not db.hidden)
    optEasy:SetChecked(db.easy and true or false)
    optLure:SetChecked(not db.noLure)
    optFood:SetChecked(not db.noFood)
    optLoot:SetChecked(not db.noAutoLoot)
    optSound:SetChecked(db.sound and true or false)
    keyBtn:SetText(listening and "Press a key..." or KeyText())
    if db.hidden and not (db.easy and db.key) then
        warn:SetText("The button is hidden and Easy mode has no key, so you have no way to cast. Show the button or set an Easy mode key.")
    elseif db.easy and not db.key then
        warn:SetText("Easy mode is on but no key is set. Click the key box above and press a key.")
    else
        warn:SetText("")
    end
end

local function StopListening()
    listening = false
    keyBtn:EnableKeyboard(false)
    RefreshOptions()
end

local function SetKey(k)
    if not db then return end
    db.key = k
    ApplyBinding()
    Print("Easy mode key set to " .. k .. (db.easy and "." or ". Tick Easy mode to use it."))
end

keyBtn:RegisterForClicks("LeftButtonUp")
keyBtn:SetScript("OnClick", function(self)
    if listening then StopListening() return end
    listening = true
    self:EnableKeyboard(true)
    pcall(self.SetPropagateKeyboardInput, self, false)
    RefreshOptions()
end)
keyBtn:SetScript("OnKeyDown", function(self, key)
    if not listening then return end
    if key == "ESCAPE" then StopListening() return end
    if MODIFIER_KEYS[key] then return end
    local mods = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "")
    SetKey(mods .. key)
    StopListening()
end)
keyBtn:SetScript("OnMouseDown", function(self, button)
    if not listening then return end
    local name = MOUSE_NAMES[button]
    if name then
        local mods = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "")
        SetKey(mods .. name)
        StopListening()
    end
end)
keyClear:SetScript("OnClick", function()
    if not db then return end
    db.key = nil
    ApplyBinding()
    Print("Easy mode key cleared.")
    StopListening()
end)

panel:SetScript("OnShow", RefreshOptions)
panel:SetScript("OnHide", function() if listening then StopListening() end end)

local optionsHandle = Compat.RegisterOptionsPanel(panel)

function ns.OpenOptions()
    if not Compat.OpenOptionsPanel(optionsHandle, panel) then
        Print("Couldn't open the options window on this client. Use the /gf commands instead (/gf help).")
    end
end

ns.RefreshOptions = RefreshOptions
