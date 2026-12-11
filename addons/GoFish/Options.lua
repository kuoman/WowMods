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

-- A checkbox with a label. Position it with Below() so rows follow each other.
local function MakeCheck(name, text, onClick)
    local cb = CreateFrame("CheckButton", name, panel, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    local fs = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    fs:SetText(text)
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return cb
end

-- place a control under another one, so nothing needs a hand-counted offset
local function Below(frame, previous, x, y)
    frame:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", x or 0, y or -6)
end

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -16)
title:SetText("Go Fish!")
local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
sub:SetText("Changes apply right away.")

local optShow = MakeCheck("GoFishOptShow", "Show the button on screen", function(on) SetButtonShown(on) end)
Below(optShow, sub, 0, -14)
local optEasy = MakeCheck("GoFishOptEasy", "Easy mode: one key equips, casts, then hooks and loots the bobber", function(on) SetEasy(on) end)
Below(optEasy, optShow)

-- key pickers: Easy mode can have two keys, each doing the same thing
local pickers = {
    { setting = "key",  name = "GoFishOptKey",  label = "Easy mode key:",         said = "Easy mode key" },
    { setting = "key2", name = "GoFishOptKey2", label = "Easy mode second key:",  said = "Easy mode second key" },
}
local lastLabel = optEasy
for i, p in ipairs(pickers) do
    p.labelText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    if i == 1 then Below(p.labelText, optEasy, 36, -10) else Below(p.labelText, lastLabel, 0, -10) end
    p.labelText:SetText(p.label)
    p.btn = CreateFrame("Button", p.name, panel, "UIPanelButtonTemplate")
    p.btn:SetSize(150, 24)
    p.btn:SetPoint("LEFT", p.labelText, "RIGHT", 10, 0)
    p.clear = CreateFrame("Button", p.name .. "Clear", panel, "UIPanelButtonTemplate")
    p.clear:SetSize(60, 24)
    p.clear:SetPoint("LEFT", p.btn, "RIGHT", 6, 0)
    p.clear:SetText("Clear")
    lastLabel = p.labelText
end
local keyLabel = lastLabel
local keyHint = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
Below(keyHint, keyLabel, 0, -8)
keyHint:SetText("Click the box, then press a key, a key with Shift/Ctrl/Alt, or a mouse button. Esc cancels.")

-- The yes/no switches. Each is a setting (see Core.lua) with a checkbox; to add one,
-- add a row here and a default in Core.lua.
local TOGGLES = {
    { name = "GoFishOptLure",  setting = "lure",     text = "Apply lures automatically" },
    { name = "GoFishOptFood",  setting = "food",     text = "Eat Food" },
    { name = "GoFishOptLoot",  setting = "autoLoot", text = "Auto-loot while fishing" },
    { name = "GoFishOptSound", setting = "sound",    text = "Fishing sound boost (louder splash, music and ambience muted while fishing)" },
}
local toggleChecks = {}   -- setting -> checkbox
local lastToggle
for i, t in ipairs(TOGGLES) do
    local cb = MakeCheck(t.name, t.text, function(on) ns.SetSetting(t.setting, on) end)
    if lastToggle then Below(cb, lastToggle) else Below(cb, keyHint, -36, -16) end
    toggleChecks[t.setting] = cb
    lastToggle = cb
end

local resetPos = CreateFrame("Button", "GoFishOptResetPos", panel, "UIPanelButtonTemplate")
resetPos:SetSize(170, 24)
Below(resetPos, lastToggle, 4, -14)
resetPos:SetText("Reset button position")
resetPos:SetScript("OnClick", function()
    if InCombatLockdown() then Print("Can't move the button in combat.") return end
    if db then db.pos = nil end
    btn:ClearAllPoints()
    local p = ns.Data.DEFAULT_BUTTON_POSITION
    btn:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    Print("Button position reset.")
end)
local warn = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
Below(warn, resetPos, 0, -16)
warn:SetWidth(520)
warn:SetJustifyH("LEFT")
warn:SetTextColor(1, 0.6, 0.2)
local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
Below(note, warn, 0, -10)
note:SetWidth(520)
note:SetJustifyH("LEFT")
note:SetText("With the button hidden you can still fish using the Easy mode key, or a macro / keybind with:  /click GoFishButton")

-- key capture
local listening = nil   -- the picker waiting for a key, if any
local MODIFIER_KEYS = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1 }
local MOUSE_NAMES = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }


local function RefreshOptions()
    if not db then return end
    optShow:SetChecked(not db.hidden)
    optEasy:SetChecked(db.easy and true or false)
    for setting, cb in pairs(toggleChecks) do cb:SetChecked(db[setting]) end
    for _, p in ipairs(pickers) do
        p.btn:SetText(listening == p and "Press a key..." or db[p.setting] or "not set")
    end
    local hasKey = db.key or db.key2
    if db.hidden and not (db.easy and hasKey) then
        warn:SetText("The button is hidden and Easy mode has no key, so you have no way to cast. Show the button or set an Easy mode key.")
    elseif db.easy and not hasKey then
        warn:SetText("Easy mode is on but no key is set. Click the key box above and press a key.")
    else
        warn:SetText("")
    end
end

local function StopListening()
    if listening then listening.btn:EnableKeyboard(false) end
    listening = nil
    RefreshOptions()
end

local function SetKey(p, k)
    if not db then return end
    db[p.setting] = k
    ApplyBinding()
    Print(p.said .. " set to " .. k .. (db.easy and "." or ". Tick Easy mode to use it."))
end

local function Modifiers()
    return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "") .. (IsShiftKeyDown() and "SHIFT-" or "")
end

for _, p in ipairs(pickers) do
    local b = p.btn
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function(self)
        if listening == p then StopListening() return end
        StopListening()   -- the other picker, if it was waiting
        listening = p
        self:EnableKeyboard(true)
        pcall(self.SetPropagateKeyboardInput, self, false)
        RefreshOptions()
    end)
    b:SetScript("OnKeyDown", function(_, key)
        if listening ~= p then return end
        if key == "ESCAPE" then StopListening() return end
        if MODIFIER_KEYS[key] then return end
        SetKey(p, Modifiers() .. key)
        StopListening()
    end)
    b:SetScript("OnMouseDown", function(_, button)
        if listening ~= p then return end
        local name = MOUSE_NAMES[button]
        if name then
            SetKey(p, Modifiers() .. name)
            StopListening()
        end
    end)
    p.clear:SetScript("OnClick", function()
        if not db then return end
        db[p.setting] = nil
        ApplyBinding()
        Print(p.said .. " cleared.")
        StopListening()
    end)
end

panel:SetScript("OnShow", RefreshOptions)
panel:SetScript("OnHide", function() if listening then StopListening() end end)

local optionsHandle = Compat.RegisterOptionsPanel(panel)

function ns.OpenOptions()
    if not Compat.OpenOptionsPanel(optionsHandle, panel) then
        Print("Couldn't open the options window on this client. Use the /gf commands instead (/gf help).")
    end
end

ns.RefreshOptions = RefreshOptions
