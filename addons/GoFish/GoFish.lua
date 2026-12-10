-- Go Fish v1.0.0
-- Left-click:  rod not equipped -> save your weapon/shield and equip the rod
--              rod equipped     -> cast Fishing
-- Right-click: put your saved weapon/shield back
-- Shift-drag to move. /gf for options.
-- Minimap icon: left-click shows/hides all of the above, right-click or shift-click opens options.

local ADDON = "GoFish"
local MAINHAND, OFFHAND = 16, 17

local db
local sessionStart = time()
local lastLootTime = 0

local function Print(msg)
    print("|cff33ccff[Go Fish]|r " .. tostring(msg))
end

---------------------------------------------------------------------------
-- Zone fishing requirements: the skill at which fish stop getting away.
-- Taken from WoW Forever's own fishing spot data (wowf.io fishing spots page),
-- checked Nov 2026. A few zones may still be off, so you can correct any zone
-- with  /gf req <number>  while standing in it.
---------------------------------------------------------------------------
local ZONE_REQ = {}
do
    local groups = {
        [25]  = { "Dun Morogh", "Durotar", "Elwynn Forest", "Mulgore", "Teldrassil", "Tirisfal Glades" },
        [75]  = { "Loch Modan", "Westfall", "Silverpine Forest", "Undercity", "Stormwind City", "Stormwind",
                  "Ironforge", "The Barrens", "Northern Barrens", "Darkshore", "Orgrimmar", "Thunder Bluff",
                  "Darnassus", "Blackfathom Deeps", "The Deadmines", "Wailing Caverns", "Southern Barrens" },
        [150] = { "Duskwood", "Wetlands", "Redridge Mountains", "Hillsbrad Foothills", "Ashenvale",
                  "Stonetalon Mountains" },
        [225] = { "Swamp of Sorrows", "Stranglethorn Vale", "Northern Stranglethorn", "Cape of Stranglethorn",
                  "Alterac Mountains", "Arathi Highlands", "Dustwallow Marsh", "Thousand Needles", "Desolace",
                  "Scarlet Monastery" },
        [300] = { "Western Plaguelands", "The Hinterlands", "Hinterlands", "Azshara", "Feralas", "Felwood",
                  "Tanaris", "Un'Goro Crater", "Moonglade", "Badlands", "Blasted Lands", "Searing Gorge",
                  "Temple of Atal'Hakkar", "Dire Maul", "Scholomance", "Stratholme" },
        [425] = { "Deadwind Pass", "Burning Steppes", "Eastern Plaguelands", "Winterspring", "Silithus" },
    }
    for need, zones in pairs(groups) do
        for _, z in ipairs(zones) do ZONE_REQ[z] = need end
    end
end
local SUBZONE_REQ = {
    ["Stranglethorn Vale"] = { ["Jaguero Isle"] = 300 },
    ["Feralas"] = { ["Jademir Lake"] = 425 },
    ["Azshara"] = { ["Hetaera's Clutch"] = 425, ["Bay of Storms"] = 425, ["Scalebeard's Cave"] = 425 },
}

local function ZoneReq(zone, sub)
    if not zone then return nil end
    if db and db.req and db.req[zone] then return db.req[zone] end
    local subs = SUBZONE_REQ[zone]
    if subs and sub and subs[sub] then return subs[sub] end
    return ZONE_REQ[zone]
end

---------------------------------------------------------------------------
-- Item helpers
---------------------------------------------------------------------------
local function GetInstant(item)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return end
    return fn(item)
end

-- Fishing poles are weapon class 2, subclass 20.
local function IsRod(itemID)
    if not itemID then return false end
    local _, _, _, _, _, classID, subClassID = GetInstant(itemID)
    return classID == 2 and subClassID == 20
end

local function RodEquipped()
    return IsRod(GetInventoryItemID("player", MAINHAND))
end

-- One pass over your bags. Returns
--   byID   itemID -> true
--   byName item name -> itemID   (from the item link, so English-client names)
--   rod    link (or itemID) of the first fishing pole, or nil
local function ScanBags()
    local byID, byName, rod = {}, {}, nil
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, lastBag do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                byID[info.itemID] = true
                local name = info.hyperlink and info.hyperlink:match("|h%[(.-)%]|h")
                if name then byName[name] = info.itemID end
                if not rod and IsRod(info.itemID) then rod = info.hyperlink or info.itemID end
            end
        end
    end
    return byID, byName, rod
end

-- The scan result is kept until the bags change (BAG_UPDATE_DELAYED clears it),
-- so label refreshes don't walk every bag slot each time. Pass fresh=true when
-- an action is about to depend on what is really there.
local bagCache
local function Bags(fresh)
    if fresh or not bagCache then bagCache = { ScanBags() } end
    return bagCache[1], bagCache[2], bagCache[3]
end

local function FindRodInBags()
    local _, _, rod = Bags(true)
    return rod
end

local function Equip(item, slot)
    local fn = (C_Item and C_Item.EquipItemByName) or EquipItemByName
    local ok, err = pcall(fn, item, slot)
    if not ok then Print("Equip failed: " .. tostring(err)) end
    return ok
end

---------------------------------------------------------------------------
-- Gear swap
---------------------------------------------------------------------------
local function SaveGear()
    -- Only save when we are NOT already holding a rod, so a second click
    -- never overwrites your real weapon with the rod.
    if RodEquipped() then return end
    db.saved = {
        mh = GetInventoryItemLink("player", MAINHAND),
        oh = GetInventoryItemLink("player", OFFHAND),
    }
end

local function EquipRod()
    local rod = FindRodInBags()
    if not rod then
        Print("No fishing pole found in your bags.")
        return false
    end
    SaveGear()
    Equip(rod, MAINHAND)
    return true
end

local function RestoreGear()
    local saved = db.saved
    if not saved or (not saved.mh and not saved.oh) then
        Print("Nothing saved to restore.")
        return
    end
    if saved.mh then Equip(saved.mh, MAINHAND) end
    if saved.oh then
        -- give the main hand a moment to land before the shield/off-hand
        C_Timer.After(0.6, function()
            if InCombatLockdown() then return end
            Equip(saved.oh, OFFHAND)
        end)
    end
    db.saved = nil
    Print("Gear restored.")
end

---------------------------------------------------------------------------
-- Auto-loot while the rod is equipped (your own setting is put back after)
---------------------------------------------------------------------------
local function UpdateAutoLoot()
    if not db or InCombatLockdown() then return end
    if RodEquipped() and not db.noAutoLoot then
        if db.origAutoLoot == nil then db.origAutoLoot = GetCVar("autoLootDefault") end
        pcall(SetCVar, "autoLootDefault", 1)
    elseif db.origAutoLoot ~= nil then
        pcall(SetCVar, "autoLootDefault", db.origAutoLoot)
        db.origAutoLoot = nil
    end
end

-- Spell names are translated by the game client, so never hardcode "Fishing":
-- ask the client for the name of the Fishing spell (id 7620) instead.
local FISHING_SPELL_IDS = { 7620, 7731, 7732, 18248, 33095, 51294 }

local function FishingSpellName()
    local name
    if C_Spell and C_Spell.GetSpellName then name = C_Spell.GetSpellName(7620) end
    if not name and GetSpellInfo then name = (GetSpellInfo(7620)) end
    return name or "Fishing"
end

local function CastMacro()
    return "/cast " .. FishingSpellName()
end

-- true / false, or nil when the client gives us no way to tell
local function FishingKnown()
    local fn = IsPlayerSpell or IsSpellKnown
    if not fn then return nil end
    for _, id in ipairs(FISHING_SPELL_IDS) do
        local ok, known = pcall(fn, id)
        if ok and known then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- The button
---------------------------------------------------------------------------
local btn = CreateFrame("Button", "GoFishButton", UIParent,
    "SecureActionButtonTemplate, UIPanelButtonTemplate")
btn:SetSize(140, 34)
btn:SetPoint("CENTER", UIParent, "CENTER", 0, -200)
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

local RANKS = {
    { 75, "Apprentice" }, { 150, "Journeyman" }, { 225, "Expert" }, { 300, "Artisan" },
    { 375, "Master" }, { 450, "Grand Master" }, { 525, "Illustrious" }, { 600, "Zen Master" },
}

local function RankName(maxSkill)
    for _, r in ipairs(RANKS) do
        if maxSkill <= r[1] then return r[2] end
    end
end

-- returns skill, maxSkill, modifier  (nil if Fishing isn't learned)
local function GetFishingSkill()
    local skill, maxSkill, mod
    pcall(function()
        if GetProfessions and GetProfessionInfo then
            local _, _, _, fishing = GetProfessions()
            if fishing then
                local _, _, sk, mx, _, _, _, md = GetProfessionInfo(fishing)
                skill, maxSkill, mod = sk, mx, md
            end
        end
        if not skill and GetNumSkillLines and GetSkillLineInfo then
            local fname = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(7620) or "Fishing"
            for i = 1, GetNumSkillLines() do
                local name, header, _, rank, _, md, mx = GetSkillLineInfo(i)
                if not header and name == fname then
                    skill, maxSkill, mod = rank, mx, md
                    break
                end
            end
        end
    end)
    return skill, maxSkill, mod
end

---------------------------------------------------------------------------
-- Consumables: something the button uses before it casts (a lure, food).
-- Each one says when it is switched off, whether its effect is already
-- active, what to use from your bags, and what the click does. The shared
-- rules live here: pole equipped, not switched off, not just used, not active.
---------------------------------------------------------------------------
-- Whether an item is still needed comes from the game itself (the weapon enchant,
-- the food buffs), not from a timer. This only stops a fast double-click from
-- using a second one before the game has registered the first.
local CLICK_GUARD = 1   -- seconds

local function Consumable(o)
    local lastUse = 0
    local c = { action = o.action, label = o.label }

    -- the item to use right now, or nil
    function c.pending()
        if not db or db[o.offFlag] or not RodEquipped() then return nil end
        if GetTime() - lastUse < CLICK_GUARD then return nil end
        if o.active() then return nil end
        return o.find()
    end

    -- point the button's click at the item
    function c.use(button, item)
        button:SetAttribute("macrotext1", o.macro(item))
        lastUse = GetTime()
        Print(o.announce(item))
    end
    return c
end

---------------------------------------------------------------------------
-- Lures: if you carry one and none is on the pole, the button applies it
-- (one click), then the next click casts. Best lure your skill allows.
---------------------------------------------------------------------------
local LURES = {   -- best first; matched by item ID so it works on any client language
    { id = 6533, name = "Aquadynamic Fish Attractor", min = 100 },
    { id = 6532, name = "Bright Baubles",             min = 100 },
    { id = 7307, name = "Flesh Eating Worm",          min = 100 },
    { id = 6530, name = "Nightcrawlers",              min = 50 },
    { id = 6811, name = "Aquadynamic Fish Lens",      min = 50 },
    { id = 6529, name = "Shiny Bauble",               min = 1 },
}

local function FindLure()
    local skill = GetFishingSkill() or 0
    local have = Bags()
    for _, l in ipairs(LURES) do
        if have[l.id] and skill >= l.min then
            local shown = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(l.id) or l.name
            return { name = shown or l.name, id = l.id }
        end
    end
end

local LureConsumable = Consumable{
    action = "lure", label = "Apply lure!", offFlag = "noLure",
    active = function() return GetWeaponEnchantInfo and GetWeaponEnchantInfo() end,
    find = FindLure,
    -- use the lure, then click it onto the main-hand pole
    macro = function(lure) return "/use item:" .. lure.id .. "\n/use 16" end,
    announce = function(lure) return "Applying " .. lure.name .. " - click again to cast." end,
}

---------------------------------------------------------------------------
-- Food: with the pole equipped and no "Well Fed" buff, the button eats the
-- first listed food found in your bags (one click), then the next click casts.
-- Foods are matched by item name (English client); the buff by its name too.
---------------------------------------------------------------------------
local FOODS = { "Filet of Redgill", "Rockscale Cod" }   -- best first
local WELL_FED = "Well Fed"
local EATING = "Food"   -- the buff you have while sitting and eating (English client)

local function HasBuff(wanted)
    for i = 1, 40 do
        local name
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
            if not a then return false end
            name = a.name
        else
            name = UnitBuff("player", i)
            if not name then return false end
        end
        if name == wanted then return true end
    end
    return false
end

local function HasWellFed() return HasBuff(WELL_FED) end
local function IsEating() return HasBuff(EATING) end

local function FindFood()
    local _, have = Bags()
    for _, name in ipairs(FOODS) do
        if have[name] then return { name = name, id = have[name] } end
    end
end

local FoodConsumable = Consumable{
    action = "eat", label = "Eat food!", offFlag = "noFood",
    active = function() return HasWellFed() or IsEating() end,   -- fed, or still eating
    find = FindFood,
    macro = function(food) return "/use item:" .. food.id end,
    announce = function(food) return "Eating " .. food.name .. " - stand still, then click again." end,
}

-- in the order the button tries them: food first, then the lure
local CONSUMABLES = { FoodConsumable, LureConsumable }
local CONSUMABLE_BY_ACTION = {}
for _, c in ipairs(CONSUMABLES) do CONSUMABLE_BY_ACTION[c.action] = c end

local function UpdateCounter()
    if not db or not RodEquipped() then
        counter:Hide()
        skillText:Hide()
        zoneText:Hide()
        return
    end
    local s = db.session or 0
    local hours = math.max((time() - sessionStart) / 3600, 1 / 3600)
    counter:SetText(string.format("Catches: %d  (%.0f/hr)", s, s / hours))
    counter:Show()

    local skill, maxSkill, mod = GetFishingSkill()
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

-- What the next left-click does. The label and the click both ask this, so
-- they can never disagree. Returns the action and, for "eat" / "lure", the item.
--   "equip"  swap in the fishing pole
--   "eat"    eat food (item = { name, id })
--   "lure"   put a lure on the pole (item = { name, id })
--   "cast"   cast Fishing
local function NextAction()
    if not RodEquipped() then return "equip" end
    for _, c in ipairs(CONSUMABLES) do
        local item = c.pending()
        if item then return c.action, item end
    end
    return "cast"
end

local LABELS = { equip = "Go Fish!", cast = "Cast line!" }
for _, c in ipairs(CONSUMABLES) do LABELS[c.action] = c.label end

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
    if not down then C_Timer.After(0.3, UpdateLabel) end
end)

---------------------------------------------------------------------------
-- Easy mode (opt-in): one key does everything. The key clicks the button
-- (equip / lure / cast); while the line is out it becomes Blizzard's own
-- "interact with target" key, which hooks and loots the bobber. Needs a key:
-- /gf key F. Also: optional fishing sound boost (/gf sound), off by default.
---------------------------------------------------------------------------
local FISHING_IDS = { [7620] = true, [7731] = true, [7732] = true,
                      [18248] = true, [33095] = true, [51294] = true }
local fishing = false
local pendingBinding = false
local savedCV            -- original settings, restored when the line comes in

local function SpellNameOf(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function IsFishingChannel()
    local ok, name, _, _, _, _, _, _, spellID = pcall(UnitChannelInfo, "player")
    if not ok then return false end
    return (spellID and FISHING_IDS[spellID]) or (name and name == SpellNameOf(7620)) or false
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

local function SafeSetCVar(name, value)
    if value ~= nil then pcall(SetCVar, name, value) end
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
                if savedCV[n] == nil then savedCV[n] = GetCVar(n) end
            end
            db.cv = savedCV   -- survives a /reload or logout mid-fishing
        end
        if db.easy then
            SafeSetCVar("SoftTargetInteractArc", 2)
            SafeSetCVar("SoftTargetInteractRange", 30)
            if savedCV.SoftTargetInteract ~= "2" and savedCV.SoftTargetInteract ~= "3" then
                SafeSetCVar("SoftTargetInteract", 3)
            end
        end
        if db.sound then
            SafeSetCVar("Sound_MasterVolume", 1)
            SafeSetCVar("Sound_SFXVolume", 1)
            SafeSetCVar("Sound_MusicVolume", 0)
            SafeSetCVar("Sound_AmbienceVolume", 0)
        end
    elseif savedCV or db.cv then
        local cv = savedCV or db.cv
        for n, v in pairs(cv) do SafeSetCVar(n, v) end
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

---------------------------------------------------------------------------
-- Fishing log window: zone > sub-zone > items. Zone and sub-zone headers
-- collapse/expand on click. Each item is tagged [recipe] (used in a recipe /
-- cooking ingredient), [worth a look] (quest item, bag, green+ quality) or
-- [vendor] (nothing to craft with it).
---------------------------------------------------------------------------
local logFrame = CreateFrame("Frame", "GoFishLog", UIParent, "BasicFrameTemplateWithInset")
logFrame:SetSize(520, 460)
logFrame:SetPoint("CENTER")
logFrame:SetFrameStrata("DIALOG")
logFrame:SetMovable(true)
logFrame:SetClampedToScreen(true)
logFrame:EnableMouse(true)
logFrame:RegisterForDrag("LeftButton")
logFrame:SetScript("OnDragStart", logFrame.StartMoving)
logFrame:SetScript("OnDragStop", logFrame.StopMovingOrSizing)
logFrame:Hide()
tinsert(UISpecialFrames, "GoFishLog")  -- Esc closes it

local logTitle = logFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
logTitle:SetPoint("TOP", 0, -6)
logTitle:SetText("Fishing Log")

local logScroll = CreateFrame("ScrollFrame", "GoFishLogScroll", logFrame, "UIPanelScrollFrameTemplate")
logScroll:SetPoint("TOPLEFT", 12, -56)
logScroll:SetPoint("BOTTOMRIGHT", -32, 12)
local logContent = CreateFrame("Frame", nil, logScroll)
logContent:SetSize(470, 10)
logScroll:SetScrollChild(logContent)

local ROW_H = 16
local rows = {}
local RefreshLog  -- forward declaration

local function GetRow(i)
    local r = rows[i]
    if not r then
        r = CreateFrame("Button", nil, logContent)
        r:SetSize(470, ROW_H)
        r:SetPoint("TOPLEFT", logContent, "TOPLEFT", 0, -(i - 1) * ROW_H)
        r:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
        local hl = r:GetHighlightTexture()
        if hl then hl:SetAlpha(0.2) end   -- soft hover tint, keeps the row text readable
        r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.text:SetPoint("LEFT", 0, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r:SetScript("OnClick", function(self)
            if self.key and db then
                db.collapsed[self.key] = not db.collapsed[self.key] or nil
                RefreshLog()
            end
        end)
        r:SetScript("OnEnter", function(self)
            if not self.itemID then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local ok = pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID)
            if not ok then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.itemID) end
            if self.extra then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(self.extra, 0.6, 0.8, 1)
            end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        rows[i] = r
    end
    return r
end

local function SortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

-- Item metadata (id + quality) is saved when the catch happens.
local function RecordMeta(name, link)
    local id = tonumber(link and link:match("item:(%d+)"))
    if not id then return end
    db.meta = db.meta or {}
    local q
    if C_Item and C_Item.GetItemQualityByID then
        local ok, v = pcall(C_Item.GetItemQualityByID, id)
        if ok then q = v end
    end
    db.meta[name] = { id = id, q = q }
end

local function ItemIDFor(name)
    local meta = db.meta and db.meta[name]
    if meta and meta.id then return meta.id end
    local ok, i = pcall(GetInstant, name)
    return ok and i or nil
end

local function InvCount(id)
    if not id then return nil end
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    local ok, n = pcall(fn, id)
    return ok and n or nil
end

-- tiny inline icon (14px) for an item, or "" if we can't tell what it is
local function IconFor(name)
    local id = ItemIDFor(name)
    if not id then return "" end
    local _, _, _, _, icon = GetInstant(id)
    if not icon then return "" end
    return "|T" .. icon .. ":14:14:0:0|t "
end

-- "recipe": a reagent of a recipe we've seen, or a cooking ingredient.
-- "look": not craftable, but a quest item, bag, or green-or-better quality.
-- "vendor": nothing to craft with it.  nil: can't tell.
local function Classify(name)
    local meta = db.meta and db.meta[name]
    local id = meta and meta.id
    if not id then
        local ok, i = pcall(GetInstant, name)
        id = ok and i or nil
    end
    if not id then return nil end
    if db.reagents and db.reagents[id] then return "recipe" end
    local _, _, _, _, _, classID, subClassID = GetInstant(id)
    if classID == 7 and subClassID == 8 then return "recipe" end  -- Trade Goods: Cooking
    -- not craftable, but maybe not junk: quest items, bags, green-or-better quality
    local q = meta and meta.q
    if not q and C_Item and C_Item.GetItemQualityByID then
        local ok, v = pcall(C_Item.GetItemQualityByID, id)
        if ok then q = v end
    end
    if classID == 12 or classID == 1 or (q and q >= 2) then return "look" end
    return "vendor"
end

local TAGS = {
    recipe = "|cff33ff33[recipe]|r",
    vendor = "|cff888888[vendor]|r",
    look   = "|cffff9933[worth a look]|r",
}

local function QualityHex(name)
    local meta = db.meta and db.meta[name]
    local q = meta and meta.q
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    return (c and c.hex) or "|cffffffff"
end

RefreshLog = function()
    if not logFrame:IsShown() or not db then return end
    db.collapsed = db.collapsed or {}
    local n = 0
    local function Add(text, key, itemID, extra)
        n = n + 1
        local r = GetRow(n)
        r.text:SetText(text)
        r.key = key
        r.itemID = itemID
        r.extra = extra
        r:Show()
    end

    for _, zone in ipairs(SortedKeys(db.log or {})) do
        local subs = db.log[zone]
        local total = 0
        for _, items in pairs(subs) do
            for _, c in pairs(items) do total = total + c end
        end
        local zkey = "Z:" .. zone
        local zopen = not db.collapsed[zkey]
        local zreq = ZoneReq(zone)
        Add(string.format("%s |cffffd100%s|r  (%d)%s", zopen and "[-]" or "[+]", zone, total,
            zreq and ("  |cff888888needs " .. zreq .. "|r") or ""), zkey)
        if zopen then
            for _, sub in ipairs(SortedKeys(subs)) do
                local items, stotal = subs[sub], 0
                for _, c in pairs(items) do stotal = stotal + c end
                local skey = "S:" .. zone .. "\31" .. sub
                local sopen = not db.collapsed[skey]
                Add(string.format("    %s |cff99ccff%s|r  (%d)", sopen and "[-]" or "[+]", sub, stotal), skey)
                if sopen then
                    local list = {}
                    for name, c in pairs(items) do list[#list + 1] = { name, c } end
                    table.sort(list, function(x, y)
                        if x[2] ~= y[2] then return x[2] > y[2] end
                        return x[1] < y[1]
                    end)
                    for _, e in ipairs(list) do
                        local tag = TAGS[Classify(e[1])] or ""
                        local id = ItemIDFor(e[1])
                        local inv = InvCount(id)
                        Add(string.format("            %dx %s %s%s%s|r  %s", e[2],
                                inv and ("|cff888888(" .. inv .. ")|r") or "",
                                IconFor(e[1]), QualityHex(e[1]), e[1], tag),
                            nil, id,
                            string.format("Caught in %s - %s: %d%s", zone, sub, e[2],
                                inv and ("\nIn your bags now: " .. inv) or ""))
                    end
                end
            end
        end
    end
    if n == 0 then Add("Nothing caught yet. Go fish!", nil) end
    for i = n + 1, #rows do rows[i]:Hide() end
    logContent:SetHeight(n * ROW_H + 4)
end

local collapseBtn = CreateFrame("Button", nil, logFrame, "UIPanelButtonTemplate")
collapseBtn:SetSize(100, 22)
collapseBtn:SetPoint("TOPLEFT", 14, -28)
collapseBtn:SetText("Collapse all")
collapseBtn:SetScript("OnClick", function()
    db.collapsed = {}
    for zone in pairs(db.log or {}) do db.collapsed["Z:" .. zone] = true end
    RefreshLog()
end)

local expandBtn = CreateFrame("Button", nil, logFrame, "UIPanelButtonTemplate")
expandBtn:SetSize(100, 22)
expandBtn:SetPoint("LEFT", collapseBtn, "RIGHT", 6, 0)
expandBtn:SetText("Expand all")
expandBtn:SetScript("OnClick", function()
    db.collapsed = {}
    RefreshLog()
end)

-- Little checkbox next to the button that opens/closes the log.
local logCheck = CreateFrame("CheckButton", "GoFishLogCheck", btn, "UICheckButtonTemplate")
logCheck:SetSize(24, 24)
logCheck:SetPoint("LEFT", btn, "RIGHT", 2, 0)
do
    local label = logCheck.Text or _G["GoFishLogCheckText"]
    if label then label:SetText("Log") end
end
logCheck:SetScript("OnClick", function(self)
    logFrame:SetShown(self:GetChecked())
end)
logFrame:SetScript("OnShow", function() logCheck:SetChecked(true); RefreshLog() end)
logFrame:SetScript("OnHide", function() logCheck:SetChecked(false) end)

-- Easy mode checkbox, under the Log one.
local easyCheck = CreateFrame("CheckButton", "GoFishEasyCheck", btn, "UICheckButtonTemplate")
easyCheck:SetSize(24, 24)
easyCheck:SetPoint("TOPLEFT", logCheck, "BOTTOMLEFT", 0, 4)
do
    local label = easyCheck.Text or _G["GoFishEasyCheckText"]
    if label then label:SetText("Easy") end
end
local RefreshOptions   -- filled in by the options panel below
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
    if RefreshOptions then RefreshOptions() end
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
    if RefreshOptions then RefreshOptions() end
end

---------------------------------------------------------------------------
-- Minimap button: click toggles the fishing UI, drag moves it round the minimap
---------------------------------------------------------------------------
local mmButton
local OpenOptions   -- defined with the options panel below

local function PlaceMinimapButton()
    local a = math.rad((db and db.minimapAngle) or 200)
    local radius = (Minimap:GetWidth() / 2) + 5
    mmButton:ClearAllPoints()
    mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
end

local function ToggleFishingUI()
    if not db then return end
    local show = db.hidden and true or false
    SetButtonShown(show)
    if not show then logFrame:Hide() end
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
        if button == "RightButton" or IsShiftKeyDown() then OpenOptions() else ToggleFishingUI() end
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
local openLog = CreateFrame("Button", "GoFishOptLog", panel, "UIPanelButtonTemplate")
openLog:SetSize(170, 24)
openLog:SetPoint("LEFT", resetPos, "RIGHT", 10, 0)
openLog:SetText("Open fishing log")
openLog:SetScript("OnClick", function()
    if logFrame:IsShown() then logFrame:Hide() else logFrame:Show() end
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

RefreshOptions = function()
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

-- register with the game's settings window (new API first, old one as fallback)
local optionsCategory
do
    local ok = pcall(function()
        if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
            optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
            Settings.RegisterAddOnCategory(optionsCategory)
        elseif InterfaceOptions_AddCategory then
            InterfaceOptions_AddCategory(panel)
            optionsCategory = false
        end
    end)
    if not ok then optionsCategory = nil end
end

OpenOptions = function()
    local ok = false
    if optionsCategory and Settings and Settings.OpenToCategory then
        ok = pcall(Settings.OpenToCategory, optionsCategory.GetID and optionsCategory:GetID() or optionsCategory.ID)
    elseif optionsCategory == false and InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)   -- first call can land on the wrong page
        ok = true
    end
    if not ok then Print("Couldn't open the options window on this client. Use the /gf commands instead (/gf help).") end
end

local function AddToLog(zone, sub, name, qty)
    db.log = db.log or {}
    local z = db.log[zone]
    if not z then z = {}; db.log[zone] = z end
    local sz = z[sub]
    if not sz then sz = {}; z[sub] = sz end
    sz[name] = (sz[name] or 0) + qty
end

-- Learn which items are recipe reagents whenever a profession window opens.
local lastScan = 0
local function ScanRecipes()
    if not db or GetTime() - lastScan < 3 then return end
    lastScan = GetTime()
    db.reagents = db.reagents or {}
    pcall(function()
        if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeSchematic then
            for _, rid in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
                local schem = C_TradeSkillUI.GetRecipeSchematic(rid, false)
                for _, slot in ipairs((schem and schem.reagentSlotSchematics) or {}) do
                    for _, r in ipairs(slot.reagents or {}) do
                        if r.itemID then db.reagents[r.itemID] = true end
                    end
                end
            end
        elseif GetNumTradeSkills then  -- older-style profession API
            for i = 1, GetNumTradeSkills() do
                for j = 1, (GetTradeSkillNumReagents(i) or 0) do
                    local link = GetTradeSkillReagentItemLink(i, j)
                    local id = tonumber(link and link:match("item:(%d+)"))
                    if id then db.reagents[id] = true end
                end
            end
        end
    end)
    RefreshLog()
end

---------------------------------------------------------------------------
-- Catch tracking
---------------------------------------------------------------------------
local function ItemNameFromLink(link)
    return link and link:match("|h%[(.-)%]|h")
end

local function CountCatch()
    if not (IsFishingLoot and IsFishingLoot()) then return end
    local now = GetTime()
    if now - lastLootTime < 1 then return end  -- LOOT_READY can fire twice
    lastLootTime = now

    db.catches = (db.catches or 0) + 1
    db.session = (db.session or 0) + 1
    db.items = db.items or {}
    local zone = GetRealZoneText() or GetZoneText() or "Unknown"
    local sub = GetSubZoneText()
    if not sub or sub == "" then sub = "(open area)" end
    for i = 1, (GetNumLootItems() or 0) do
        local link = GetLootSlotLink(i)
        local name = ItemNameFromLink(link)
        if name then
            local ok, _, _, qty = pcall(GetLootSlotInfo, i)
            qty = (ok and tonumber(qty)) or 1
            db.items[name] = (db.items[name] or 0) + qty
            RecordMeta(name, link)
            AddToLog(zone, sub, name, qty)
        end
    end
    UpdateCounter()
    RefreshLog()
end

local function ShowStats()
    local hours = math.max((time() - sessionStart) / 3600, 1 / 3600)
    local s = db.session or 0
    Print(string.format("This session: %d catches (%.0f/hour). All time: %d.",
        s, s / hours, db.catches or 0))
    local list = {}
    for name, n in pairs(db.items or {}) do list[#list + 1] = { name, n } end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(#list, 10) do
        print(string.format("  %dx %s", list[i][2], list[i][1]))
    end
end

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
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "CHAT_MSG_SKILL", "SKILL_LINES_CHANGED",
    "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "BAG_UPDATE_DELAYED", "UNIT_INVENTORY_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        GoFishDB = GoFishDB or {}
        db = GoFishDB
        db.session = 0
        db.log = db.log or {}
        db.collapsed = db.collapsed or {}
        db.reagents = db.reagents or {}
    elseif event == "PLAYER_LOGIN" then
        if db and db.pos then
            btn:ClearAllPoints()
            btn:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
        end
        UpdateLabel()
        UpdateAutoLoot()
        easyCheck:SetChecked(db and db.easy)
        ApplyShown()
        CreateMinimapButton()
        if db and db.cv then SetFishingCVars(false) end   -- settings left over from a crash/logout
        ApplyBinding()
        C_Timer.NewTicker(10, UpdateLabel)  -- keeps the /hr figure and the food prompt fresh
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        OnChannelStart()
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        OnChannelStop()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingBinding then ApplyBinding() end
        if pendingShown then ApplyShown() end
        if not fishing and (savedCV or (db and db.cv)) then SetFishingCVars(false) end
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        UpdateLabel()
        UpdateAutoLoot()
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        ScanRecipes()
    elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
        UpdateCounter()
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 == "player" then C_Timer.After(0.3, UpdateLabel) end
    elseif event == "BAG_UPDATE_DELAYED" then
        bagCache = nil
        UpdateLabel()
        RefreshLog()  -- keeps the (in-bag) numbers live; does nothing while the log is closed
    elseif event == "CHAT_MSG_SKILL" or event == "SKILL_LINES_CHANGED" then
        C_Timer.After(0.5, UpdateCounter)
    elseif event == "LOOT_READY" then
        if db then CountCatch() end
    end
end)

SLASH_GOFISH1 = "/gf"
SLASH_GOFISH2 = "/gofish"
SlashCmdList["GOFISH"] = function(msg)
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if msg == "" or msg == "options" or msg == "config" or msg == "settings" then
        OpenOptions()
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
        local _, _, _, toc = GetBuildInfo()
        local known = FishingKnown()
        Print("--- debug (copy this into a comment if something doesn't work) ---")
        Print("addon " .. tostring(GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version") or (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "?")
            .. ", client " .. tostring(GetLocale and GetLocale() or "?") .. ", interface " .. tostring(toc))
        Print("Fishing spell name: " .. FishingSpellName() .. ", learned: " .. (known == nil and "unknown" or tostring(known)))
        Print("pole equipped: " .. tostring(RodEquipped()) .. ", pole in bags: " .. tostring(FindRodInBags() ~= nil)
            .. ", in combat: " .. tostring(InCombatLockdown()))
        Bags(true)   -- rescan so the lines below reflect what is really in your bags
        local lure = FindLure()
        Print("lure in bags: " .. (lure and lure.name or "none") .. ", lure on pole: " .. tostring((GetWeaponEnchantInfo and (GetWeaponEnchantInfo())) or false))
        local food = FindFood()
        Print("food in bags: " .. (food and (food.name .. " (id " .. food.id .. ")") or "none")
            .. ", Well Fed buff: " .. tostring(HasWellFed()) .. ", eating: " .. tostring(IsEating()) .. ", auto-eat: " .. (db.noFood and "OFF" or "ON"))
        Print("button: " .. tostring((btn:GetText())) .. ", click does: " .. tostring((btn:GetAttribute("type1"))) .. " " .. tostring((btn:GetAttribute("macrotext1"))))
        local okk, alk = pcall(GetModifiedClick, "AUTOLOOTTOGGLE")
        Print("auto-loot: addon " .. (db.noAutoLoot and "OFF" or "ON") .. ", game setting " .. tostring((GetCVar and (GetCVar("autoLootDefault"))) or "?")
            .. ", auto-loot toggle key: " .. tostring(okk and alk or "?"))
        Print("easy mode: " .. tostring(db.easy or false) .. ", key: " .. tostring(db.key or "none")
            .. ", key-down cvar: " .. tostring((GetCVar and (GetCVar("ActionButtonUseKeyDown"))) or "?"))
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
    elseif msg == "log" then
        logFrame:SetShown(not logFrame:IsShown())
    elseif msg == "clearlog" then
        db.log = {}
        RefreshLog()
        Print("Fishing log cleared.")
    elseif msg == "stats" then
        ShowStats()
    elseif msg == "restore" then
        if InCombatLockdown() then Print("Can't swap gear in combat.") else RestoreGear() end
    elseif msg == "reset" then
        db.catches, db.session, db.items = 0, 0, {}
        sessionStart = time()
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
        RefreshLog()
    elseif msg == "version" then
        local _, _, _, toc = GetBuildInfo()
        Print("Client interface number: " .. tostring(toc))
    else
        Print("/gf (options window) | easy | key <KEY> | sound | debug | lure | food | req <n> | log | autoloot | clearlog | show | hide | stats | restore | reset | version")
        Print("Macro/keybind: /click GoFishButton")
    end
end
