-- Go Fish: events: wires the game's events to the rest of the addon.
local ADDON, ns = ...
local btn, UpdateLabel, UpdateCounter = ns.btn, ns.UpdateLabel, ns.UpdateCounter
local UpdateAutoLoot, CountCatch = ns.UpdateAutoLoot, ns.CountCatch
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- Events & slash command
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("LOOT_READY")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_CHANNEL_START", "player")
pcall(ev.RegisterUnitEvent, ev, "UNIT_SPELLCAST_CHANNEL_STOP", "player")
for _, e in ipairs({ "CHAT_MSG_SKILL", "SKILL_LINES_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "BAG_UPDATE_DELAYED", "UNIT_INVENTORY_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        GoFishDB = GoFishDB or {}
        ns.SetDB(GoFishDB)
        db.session = 0
    elseif event == "PLAYER_LOGIN" then
        if db and db.pos then
            btn:ClearAllPoints()
            btn:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
        end
        UpdateLabel()
        UpdateAutoLoot()
        ns.easyCheck:SetChecked(db and db.easy)
        ns.ApplyShown()
        ns.CreateMinimapButton()
        ns.EasyOnLogin()
        C_Timer.NewTicker(10, UpdateLabel)  -- keeps the /hr figure and the food prompt fresh
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        ns.OnChannelStart()
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        ns.OnChannelStop()
    elseif event == "PLAYER_REGEN_ENABLED" then
        ns.EasyOnCombatEnd()
        ns.ShownOnCombatEnd()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        UpdateLabel()
        UpdateAutoLoot()
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
        UpdateCounter()
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 == "player" then C_Timer.After(0.3, UpdateLabel) end
    elseif event == "BAG_UPDATE_DELAYED" then
        ns.InvalidateBags()
        UpdateLabel()
    elseif event == "CHAT_MSG_SKILL" or event == "SKILL_LINES_CHANGED" then
        C_Timer.After(0.5, UpdateCounter)
    elseif event == "LOOT_READY" then
        if db then CountCatch() end
    end
end)
