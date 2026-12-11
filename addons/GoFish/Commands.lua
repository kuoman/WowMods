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

---------------------------------------------------------------------------
-- /gf <command> [argument]. Each command is one row: its names, how it is
-- listed in the help, and what it does. `run` gets the rest of the line.
---------------------------------------------------------------------------
local COMMANDS = {}

local function Add(names, usage, run)
    COMMANDS[#COMMANDS + 1] = { names = type(names) == "table" and names or { names }, usage = usage, run = run }
end

-- a command that flips one of the yes/no settings and says where it ended up
local function AddToggle(name, setting, label, onNote)
    Add(name, name, function()
        ns.SetSetting(setting, not db[setting])
        Print(label .. ": " .. (db[setting] and ("ON" .. (onNote or "")) or "OFF"))
    end)
end

local function Debug()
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
        .. ", Well Fed buff: " .. tostring(HasWellFed()) .. ", eating: " .. tostring(IsEating()) .. ", auto-eat: " .. (db.food and "ON" or "OFF"))
    Print("button: " .. tostring((btn:GetText())) .. ", click does: " .. tostring((btn:GetAttribute("type1"))) .. " " .. tostring((btn:GetAttribute("macrotext1"))))
    Print("auto-loot: addon " .. (db.autoLoot and "ON" or "OFF") .. ", game setting " .. tostring(Compat.GetCVar("autoLootDefault") or "?")
        .. ", auto-loot toggle key: " .. tostring(Compat.ModifiedClick("AUTOLOOTTOGGLE") or "?"))
    Print("easy mode: " .. tostring(db.easy or false) .. ", keys: " .. tostring(db.key or "none") .. ", " .. tostring(db.key2 or "none")
        .. ", key-down cvar: " .. tostring(Compat.GetCVar("ActionButtonUseKeyDown") or "?"))
end

Add({ "", "options", "config", "settings" }, nil, function() ns.OpenOptions() end)

Add("easy", "easy", function() SetEasy(not db.easy) end)

-- /gf key sets the first Easy mode key, /gf key2 the second; either one works
for _, setting in ipairs({ "key", "key2" }) do
    Add(setting, setting .. " <KEY>", function(arg)
        local k = arg:match("^(%S+)")
        if not k then
            Print("Usage: /gf " .. setting .. " F   (or SHIFT-F, BUTTON4 ...)   /gf " .. setting .. " none to clear. Current: " .. tostring(db[setting] or "none"))
        elseif k == "none" then
            db[setting] = nil
            ApplyBinding()
            Print("Key cleared.")
        else
            db[setting] = k:upper()
            ApplyBinding()
            Print("Key set to " .. db[setting] .. (db.easy and ". Easy mode is on." or ". Turn on Easy mode: /gf easy"))
        end
    end)
end

AddToggle("sound", "sound", "Fishing sound boost", " (splash louder, music/ambience muted while fishing)")
Add("debug", "debug", Debug)
AddToggle("lure", "lure", "Auto-apply lure")
AddToggle("food", "food", "Auto-eat food")

Add("req", "req <n>", function(arg)
    local zone = GetRealZoneText()
    local value = arg:match("^(%S+)")
    db.req = db.req or {}
    if value == "clear" then
        db.req[zone] = nil
        Print(zone .. ": back to the built-in value (" .. tostring(ZoneReq(zone)) .. ").")
    elseif tonumber(value) then
        db.req[zone] = tonumber(value)
        Print(zone .. ": fishing requirement set to " .. value .. ".")
    else
        Print(zone .. " needs " .. tostring(ZoneReq(zone, GetSubZoneText())) .. "  (/gf req <number> to correct it, /gf req clear)")
    end
    UpdateCounter()
end)

AddToggle("autoloot", "autoLoot", "Auto-loot while fishing")
Add("show", "show", function() SetButtonShown(true) end)
Add("hide", "hide", function()
    SetButtonShown(false)
    Print("Button hidden. /gf show or the options window brings it back.")
end)
Add("stats", "stats", function() ShowStats() end)
Add("restore", "restore", function()
    if InCombatLockdown() then Print("Can't swap gear in combat.") else RestoreGear() end
end)
Add("reset", "reset", function()
    db.catches, db.session, db.items = 0, 0, {}
    ns.session.start = time()
    UpdateCounter()
    Print("Stats reset.")
end)
Add("version", "version", function()
    Print("Client interface number: " .. tostring(Compat.InterfaceNumber()))
end)

local BY_NAME = {}
local usages = {}
for _, c in ipairs(COMMANDS) do
    for _, name in ipairs(c.names) do BY_NAME[name] = c end
    if c.usage then usages[#usages + 1] = c.usage end
end

local function Help()
    Print("/gf (options window) | " .. table.concat(usages, " | "))
    Print("Macro/keybind: /click GoFishButton")
end

SLASH_GOFISH1 = "/gf"
SLASH_GOFISH2 = "/gofish"
SlashCmdList["GOFISH"] = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local name, arg = msg:match("^(%S*)%s*(.-)$")
    local command = BY_NAME[name]
    if command then command.run(arg) else Help() end
end
