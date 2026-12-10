-- Go Fish: the Go Fish! button: what it says and what a click does.
local _, ns = ...
local Print, Compat, Data = ns.Print, ns.Compat, ns.Data
local RodEquipped, EquipRod, RestoreGear = ns.RodEquipped, ns.EquipRod, ns.RestoreGear
local ZoneReq, RankName, CastMacro, FishingKnown = ns.ZoneReq, ns.RankName, ns.CastMacro, ns.FishingKnown
local NextAction, LABELS, CONSUMABLE_BY_ACTION = ns.NextAction, ns.LABELS, ns.CONSUMABLE_BY_ACTION
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------
local btn = CreateFrame("Button", "GoFishButton", UIParent,
    "SecureActionButtonTemplate, UIPanelButtonTemplate")
btn:SetSize(140, 34)
local p = Data.DEFAULT_BUTTON_POSITION
btn:SetPoint(p[1], UIParent, p[2], p[3], p[4])
btn:SetMovable(true)
btn:SetClampedToScreen(true)
btn:RegisterForDrag("LeftButton")
btn:RegisterForClicks("AnyUp", "AnyDown")
btn:SetAttribute("useOnKeyDown", false)  -- always act on release, whatever the key-down cvar says
btn:SetAttribute("type1", "macro")
btn:SetAttribute("macrotext1", CastMacro())

-- Catch counter: sits above the button, follows it when moved, and is only
-- visible while the button reads "Cast line!" (rod equipped).
local counter = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
counter:SetPoint("BOTTOM", btn, "TOP", 0, 4)
counter:Hide()

-- Fishing skill line, shown above the catch counter.
local skillText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
skillText:SetPoint("BOTTOM", counter, "TOP", 0, 2)
skillText:Hide()

local zoneText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
zoneText:SetPoint("BOTTOM", skillText, "TOP", 0, 2)
zoneText:Hide()


local function UpdateCounter()
    if not db or not RodEquipped() then
        counter:Hide()
        skillText:Hide()
        zoneText:Hide()
        return
    end
    local s = db.session or 0
    local hours = ns.SessionHours()
    counter:SetText(string.format("Catches: %d  (%.0f/hr)", s, s / hours))
    counter:Show()

    local skill, maxSkill, mod = Compat.FishingSkill()
    if skill and maxSkill and maxSkill > 0 then
        local rank = RankName(maxSkill)
        local txt = string.format("Fishing: %s%d/%d", rank and ("|cffffd100" .. rank .. "|r ") or "", skill, maxSkill)
        if mod and mod > 0 then txt = txt .. string.format(" |cff33ff33(+%d)|r", mod) end
        if skill >= maxSkill then txt = txt .. " |cff888888(maxed - train up)|r" end
        skillText:SetText(txt)
        skillText:Show()
    else
        skillText:Hide()
    end

    -- Is my skill enough for the water I'm standing at?
    local zone = GetRealZoneText and GetRealZoneText() or nil
    local need = ZoneReq(zone, GetSubZoneText and GetSubZoneText() or nil)
    if need and skill then
        local effective = skill + ((mod and mod > 0) and mod or 0)
        if effective >= need then
            zoneText:SetText(string.format("|cff33ff33%s: skill OK|r |cff888888(needs %d)|r", zone, need))
        else
            zoneText:SetText(string.format("|cffff9933%s needs %d - expect junk/misses|r", zone, need))
        end
        zoneText:Show()
    else
        zoneText:Hide()
    end
end


local function UpdateLabel()
    btn:SetText(LABELS[(NextAction())])
    UpdateCounter()
end

btn:SetScript("OnDragStart", function(self)
    if IsShiftKeyDown() and not InCombatLockdown() then self:StartMoving() end
end)
btn:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if db then
        local p, _, rp, x, y = self:GetPoint()
        db.pos = { p, rp, x, y }
    end
end)

btn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Go Fish!")
    GameTooltip:AddLine("Left-click: equip rod, then cast Fishing", 1, 1, 1)
    GameTooltip:AddLine("Right-click: put your gear back", 1, 1, 1)
    GameTooltip:AddLine("Shift-drag: move", 0.7, 0.7, 0.7)
    if db and db.easy then
        GameTooltip:AddLine("Easy mode: " .. (db.key and ("press " .. db.key .. " to equip, cast, then hook + loot") or "set a key with /gf key F"), 0.5, 1, 0.5)
    end
    GameTooltip:Show()
end)
btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Runs just before the secure action, so we can decide what a left-click does.
btn:SetScript("PreClick", function(self, button, down)
    if down then return end   -- we are registered for both phases; act on release only
    if InCombatLockdown() then
        if button == "LeftButton" and not RodEquipped() then
            Print("Can't swap gear in combat.")
        end
        return
    end
    if button == "RightButton" then
        RestoreGear()
        return
    end
    local action, item = NextAction()
    if action == "equip" then
        self:SetAttribute("type1", nil)       -- this click only equips
        if EquipRod() then Print("Pole equipped. Click again to cast.") end
        return
    end
    if FishingKnown() == false then
        Print("You haven't learned Fishing yet - visit a fishing trainer first.")
    end
    local consumable = CONSUMABLE_BY_ACTION[action]
    if consumable then
        consumable.use(self, item)
    else
        self:SetAttribute("macrotext1", CastMacro())
    end
    self:SetAttribute("type1", "macro")
end)

btn:SetScript("PostClick", function(_, _, down)
    if not down then C_Timer.After(Data.TIMING.REFRESH_AFTER_CLICK, UpdateLabel) end
end)

ns.btn, ns.UpdateCounter, ns.UpdateLabel = btn, UpdateCounter, UpdateLabel
ns.OnSettingChanged("lure", UpdateLabel)
ns.OnSettingChanged("food", UpdateLabel)
