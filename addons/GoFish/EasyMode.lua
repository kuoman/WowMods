-- Go Fish: Easy mode: one key equips, casts, then hooks and loots.
local _, ns = ...
local Print, Compat, Data, btn = ns.Print, ns.Compat, ns.Data, ns.btn
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- Easy mode (opt-in): one key does everything. The key clicks the button
-- (equip / lure / cast); while the line is out it becomes Blizzard's own
-- "interact with target" key, which hooks and loots the bobber. Needs a key:
-- /gf key F. Also: optional fishing sound boost (/gf sound), off by default.
---------------------------------------------------------------------------
local fishing = false
local pendingBinding = false
local savedCV            -- original settings, restored when the line comes in

local function IsFishingChannel()
    local name, spellID = Compat.PlayerChannel()
    return (spellID and Data.FISHING_SPELL_SET[spellID]) or (name and name == Compat.SpellName(7620)) or false
end

local function ApplyBinding()
    if not db then return end
    if InCombatLockdown() then pendingBinding = true return end
    pendingBinding = false
    ClearOverrideBindings(btn)
    if not (db.easy and db.key) then return end
    if fishing then
        SetOverrideBinding(btn, true, db.key, "INTERACTTARGET")
    else
        SetOverrideBindingClick(btn, true, db.key, "GoFishButton", "LeftButton")
    end
end

local SOUND_CVARS = { "Sound_MasterVolume", "Sound_SFXVolume", "Sound_MusicVolume", "Sound_AmbienceVolume" }

-- on=true: widen the soft-target cone (easy mode) and/or boost the splash
-- sound (sound option). on=false: put every setting back.
local function SetFishingCVars(on)
    if InCombatLockdown() or not db then return end
    if on then
        if not (db.easy or db.sound) then return end
        if not savedCV then
            savedCV = db.cv or {}
            for _, n in ipairs({ "SoftTargetInteractArc", "SoftTargetInteractRange", "SoftTargetInteract",
                                 unpack(SOUND_CVARS) }) do
                if savedCV[n] == nil then savedCV[n] = Compat.GetCVar(n) end
            end
            db.cv = savedCV   -- survives a /reload or logout mid-fishing
        end
        if db.easy then
            Compat.SetCVar("SoftTargetInteractArc", 2)
            Compat.SetCVar("SoftTargetInteractRange", 30)
            if savedCV.SoftTargetInteract ~= "2" and savedCV.SoftTargetInteract ~= "3" then
                Compat.SetCVar("SoftTargetInteract", 3)
            end
        end
        if db.sound then
            Compat.SetCVar("Sound_MasterVolume", 1)
            Compat.SetCVar("Sound_SFXVolume", 1)
            Compat.SetCVar("Sound_MusicVolume", 0)
            Compat.SetCVar("Sound_AmbienceVolume", 0)
        end
    elseif savedCV or db.cv then
        local cv = savedCV or db.cv
        for n, v in pairs(cv) do Compat.SetCVar(n, v) end
        savedCV, db.cv = nil, nil
    end
end

local function OnChannelStart()
    if IsFishingChannel() then
        fishing = true
        SetFishingCVars(true)
        ApplyBinding()
    end
end

local function OnChannelStop()
    if fishing then
        fishing = false
        -- small delay so the hook/loot goes through before settings revert
        C_Timer.After(1.0, function()
            if not fishing then SetFishingCVars(false) end
        end)
        ApplyBinding()
    end
end

-- Easy mode checkbox, beside the button.
local easyCheck = CreateFrame("CheckButton", "GoFishEasyCheck", btn, "UICheckButtonTemplate")
easyCheck:SetSize(24, 24)
easyCheck:SetPoint("LEFT", btn, "RIGHT", 2, 0)
do
    local label = easyCheck.Text or _G["GoFishEasyCheckText"]
    if label then label:SetText("Easy") end
end
local function SetEasy(on)
    if not db then return end
    db.easy = on and true or nil
    easyCheck:SetChecked(db.easy)
    ApplyBinding()
    if db.easy then
        if db.key then
            Print("Easy mode ON: press " .. db.key .. " to equip, cast, then hook + loot.")
        else
            Print("Easy mode ON. Pick a key: /gf key F   (or SHIFT-F, BUTTON4 ...)")
        end
    else
        Print("Easy mode OFF.")
    end
    if ns.RefreshOptions then ns.RefreshOptions() end
end
easyCheck:SetScript("OnClick", function(self) SetEasy(self:GetChecked()) end)
easyCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Easy mode")
    GameTooltip:AddLine("One key equips, casts, then hooks and loots the bobber.", 1, 1, 1, true)
    GameTooltip:AddLine("Set the key with /gf key F", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end)
easyCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

function ns.EasyOnLogin()
    if db and db.cv then SetFishingCVars(false) end   -- settings left over from a crash/logout
    ApplyBinding()
end
function ns.EasyOnCombatEnd()
    if pendingBinding then ApplyBinding() end
    if not fishing and (savedCV or (db and db.cv)) then SetFishingCVars(false) end
end
ns.ApplyBinding, ns.SetEasy, ns.easyCheck = ApplyBinding, SetEasy, easyCheck
ns.OnChannelStart, ns.OnChannelStop = OnChannelStart, OnChannelStop
