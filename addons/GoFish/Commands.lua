-- Go Fish: the /gf slash command.
local ADDON, ns = ...
local Print, Compat, btn = ns.Print, ns.Compat, ns.btn
local UpdateLabel, UpdateCounter, UpdateAutoLoot = ns.UpdateLabel, ns.UpdateCounter, ns.UpdateAutoLoot
local SetEasy, ApplyBinding, SetButtonShown = ns.SetEasy, ns.ApplyBinding, ns.SetButtonShown
local RodEquipped, FindRodInBags, Bags, RestoreGear = ns.RodEquipped, ns.FindRodInBags, ns.Bags, ns.RestoreGear
local FishingKnown, FishingSpellName, ZoneReq = ns.FishingKnown, ns.FishingSpellName, ns.ZoneReq
local FindLure, FindFood, HasWellFed, IsEating, ShowStats = ns.FindLure, ns.FindFood, ns.HasWellFed, ns.IsEating, ns.ShowStats
local db
ns.OnDB(function(d) db = d end)

SLASH_GOFISH1 = "/gf"
SLASH_GOFISH2 = "/gofish"
SlashCmdList["GOFISH"] = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "" or msg == "options" or msg == "config" or msg == "settings" then
        ns.OpenOptions()
    elseif msg == "show" then
        SetButtonShown(true)
    elseif msg == "hide" then
        SetButtonShown(false)
        Print("Button hidden. /gf show or the options window brings it back.")
    elseif msg == "lure" then
        db.noLure = not db.noLure
        UpdateLabel()
        Print("Auto-apply lure: " .. (db.noLure and "OFF" or "ON"))
    elseif msg == "food" then
        db.noFood = not db.noFood
        UpdateLabel()
        Print("Auto-eat food: " .. (db.noFood and "OFF" or "ON"))
    elseif msg == "debug" then
        local known = FishingKnown()
        Print("--- debug (copy this into a comment if something doesn't work) ---")
        Print("addon " .. tostring(Compat.AddonVersion(ADDON) or "?")
            .. ", client " .. tostring(Compat.Locale() or "?") .. ", interface " .. tostring(Compat.InterfaceNumber()))
        Print("Fishing spell name: " .. FishingSpellName() .. ", learned: " .. (known == nil and "unknown" or tostring(known)))
        Print("pole equipped: " .. tostring(RodEquipped()) .. ", pole in bags: " .. tostring(FindRodInBags() ~= nil)
            .. ", in combat: " .. tostring(InCombatLockdown()))
        Bags(true)   -- rescan so the lines below reflect what is really in your bags
        local lure = FindLure()
        Print("lure in bags: " .. (lure and lure.name or "none") .. ", lure on pole: " .. tostring(Compat.MainHandEnchanted()))
        local food = FindFood()
        Print("food in bags: " .. (food and (food.name .. " (id " .. food.id .. ")") or "none")
            .. ", Well Fed buff: " .. tostring(HasWellFed()) .. ", eating: " .. tostring(IsEating()) .. ", auto-eat: " .. (db.noFood and "OFF" or "ON"))
        Print("button: " .. tostring((btn:GetText())) .. ", click does: " .. tostring((btn:GetAttribute("type1"))) .. " " .. tostring((btn:GetAttribute("macrotext1"))))
        Print("auto-loot: addon " .. (db.noAutoLoot and "OFF" or "ON") .. ", game setting " .. tostring(Compat.GetCVar("autoLootDefault") or "?")
            .. ", auto-loot toggle key: " .. tostring(Compat.ModifiedClick("AUTOLOOTTOGGLE") or "?"))
        Print("easy mode: " .. tostring(db.easy or false) .. ", key: " .. tostring(db.key or "none")
            .. ", key-down cvar: " .. tostring(Compat.GetCVar("ActionButtonUseKeyDown") or "?"))
    elseif msg == "easy" then
        SetEasy(not db.easy)
    elseif msg == "sound" then
        db.sound = (not db.sound) or nil
        Print("Fishing sound boost: " .. (db.sound and "ON (splash louder, music/ambience muted while fishing)" or "OFF"))
    elseif msg:find("^key") then
        local k = msg:match("^key%s+(%S+)")
        if not k then
            Print("Usage: /gf key F   (or SHIFT-F, BUTTON4 ...)   /gf key none to clear. Current: " .. tostring(db.key or "none"))
        elseif k == "none" then
            db.key = nil
            ApplyBinding()
            Print("Key cleared.")
        else
            db.key = k:upper()
            ApplyBinding()
            Print("Key set to " .. db.key .. (db.easy and ". Easy mode is on." or ". Turn on Easy mode: /gf easy"))
        end
    elseif msg == "autoloot" then
        db.noAutoLoot = not db.noAutoLoot
        UpdateAutoLoot()
        Print("Auto-loot while fishing: " .. (db.noAutoLoot and "OFF" or "ON"))
    elseif msg == "stats" then
        ShowStats()
    elseif msg == "restore" then
        if InCombatLockdown() then Print("Can't swap gear in combat.") else RestoreGear() end
    elseif msg == "reset" then
        db.catches, db.session, db.items = 0, 0, {}
        ns.session.start = time()
        UpdateCounter()
        Print("Stats reset.")
    elseif msg:find("^req") then
        local zone = GetRealZoneText()
        local arg = msg:match("^req%s+(%S+)")
        db.req = db.req or {}
        if arg == "clear" then
            db.req[zone] = nil
            Print(zone .. ": back to the built-in value (" .. tostring(ZoneReq(zone)) .. ").")
        elseif tonumber(arg) then
            db.req[zone] = tonumber(arg)
            Print(zone .. ": fishing requirement set to " .. arg .. ".")
        else
            Print(zone .. " needs " .. tostring(ZoneReq(zone, GetSubZoneText())) .. "  (/gf req <number> to correct it, /gf req clear)")
        end
        UpdateCounter()
    elseif msg == "version" then
        Print("Client interface number: " .. tostring(Compat.InterfaceNumber()))
    else
        Print("/gf (options window) | easy | key <KEY> | sound | debug | lure | food | req <n> | autoloot | show | hide | stats | restore | reset | version")
        Print("Macro/keybind: /click GoFishButton")
    end
end
