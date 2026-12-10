-- Go Fish: the fishing pole, your bags, and swapping gear.
local _, ns = ...
local Print, Compat, Data = ns.Print, ns.Compat, ns.Data
local MAINHAND, OFFHAND = ns.MAINHAND, ns.OFFHAND
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- Item helpers
---------------------------------------------------------------------------
local function IsRod(itemID)
    if not itemID then return false end
    local _, _, _, _, _, classID, subClassID = Compat.ItemInfoInstant(itemID)
    return classID == Data.POLE.class and subClassID == Data.POLE.subclass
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
    for _, info in ipairs(Compat.BagItems()) do
        if info.itemID then
            byID[info.itemID] = true
            local name = info.hyperlink and info.hyperlink:match("|h%[(.-)%]|h")
            if name then byName[name] = info.itemID end
            if not rod and IsRod(info.itemID) then rod = info.hyperlink or info.itemID end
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
    local ok, err = Compat.EquipItem(item, slot)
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
        C_Timer.After(Data.TIMING.OFFHAND_EQUIP_DELAY, function()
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
    if RodEquipped() and db.autoLoot then
        if db.origAutoLoot == nil then db.origAutoLoot = Compat.GetCVar("autoLootDefault") end
        Compat.SetCVar("autoLootDefault", 1)
    elseif db.origAutoLoot ~= nil then
        Compat.SetCVar("autoLootDefault", db.origAutoLoot)
        db.origAutoLoot = nil
    end
end

function ns.InvalidateBags() bagCache = nil end
ns.RodEquipped, ns.FindRodInBags, ns.Bags = RodEquipped, FindRodInBags, Bags
ns.EquipRod, ns.RestoreGear, ns.UpdateAutoLoot = EquipRod, RestoreGear, UpdateAutoLoot
ns.OnSettingChanged("autoLoot", UpdateAutoLoot)
