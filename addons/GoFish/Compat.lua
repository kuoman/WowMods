-- Go Fish: Compat (see below).
local _, ns = ...

---------------------------------------------------------------------------
-- Compat: the only place that knows which WoW client API exists. Clients
-- differ (Classic, Retail, older builds), so each function tries the newer
-- call, then the older one, and the rest of the addon just calls these.
---------------------------------------------------------------------------
local Compat = {}
ns.Compat = Compat

local MAX_AURAS = 40   -- the most buffs a player can show

-- itemID, type, subtype, equipLoc, icon, classID, subClassID  (nil if unknown)
function Compat.ItemInfoInstant(item)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return end
    return fn(item)
end

-- the item's name if the client has it cached, else nil
function Compat.ItemName(id)
    return C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) or nil
end

-- returns ok, err
function Compat.EquipItem(item, slot)
    local fn = (C_Item and C_Item.EquipItemByName) or EquipItemByName
    return pcall(fn, item, slot)
end

-- every item in your bags, as the client describes it
function Compat.BagItems()
    local items = {}
    local lastBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, lastBag do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then items[#items + 1] = info end
        end
    end
    return items
end

-- the (translated) name of a spell, or nil
function Compat.SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if GetSpellInfo then return (GetSpellInfo(id)) end
end

-- true / false, or nil when the client gives us no way to tell
function Compat.IsSpellKnown(id)
    local fn = IsPlayerSpell or IsSpellKnown
    if not fn then return nil end
    local ok, known = pcall(fn, id)
    return ok and known and true or false
end

-- does the player have a buff with this (translated) name?
function Compat.HasPlayerBuff(wanted)
    for i = 1, MAX_AURAS do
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

-- is something already applied to the main-hand weapon (a lure)?
function Compat.MainHandEnchanted()
    return (GetWeaponEnchantInfo and GetWeaponEnchantInfo()) and true or false
end

-- returns skill, maxSkill, modifier  (nil if Fishing isn't learned)
function Compat.FishingSkill()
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
            local fname = Compat.SpellName(ns.Data.FISHING_SPELL) or "Fishing"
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

-- the spell the player is channelling: name, spellID  (nil if none or unreadable)
function Compat.PlayerChannel()
    local ok, name, _, _, _, _, _, _, spellID = pcall(UnitChannelInfo, "player")
    if not ok then return nil end
    return name, spellID
end

function Compat.GetCVar(name)
    return GetCVar and GetCVar(name) or nil
end

-- sets a setting; does nothing for nil, and never errors
function Compat.SetCVar(name, value)
    if value ~= nil then pcall(SetCVar, name, value) end
end

function Compat.ModifiedClick(action)
    local ok, v = pcall(GetModifiedClick, action)
    return ok and v or nil
end

function Compat.AddonVersion(addon)
    local fn = GetAddOnMetadata or (C_AddOns and C_AddOns.GetAddOnMetadata)
    return fn and fn(addon, "Version") or nil
end

function Compat.InterfaceNumber()
    local _, _, _, toc = GetBuildInfo()
    return toc
end

function Compat.Locale()
    return GetLocale and GetLocale() or nil
end

-- Put a panel in the game's options window. Returns a handle for OpenOptionsPanel
-- (the new Settings API first, the old Interface Options as fallback), or nil.
function Compat.RegisterOptionsPanel(panel)
    local handle
    local ok = pcall(function()
        if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
            handle = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
            Settings.RegisterAddOnCategory(handle)
        elseif InterfaceOptions_AddCategory then
            InterfaceOptions_AddCategory(panel)
            handle = false
        end
    end)
    if not ok then return nil end
    return handle
end

-- true if a window was opened
function Compat.OpenOptionsPanel(handle, panel)
    if handle and Settings and Settings.OpenToCategory then
        return (pcall(Settings.OpenToCategory, handle.GetID and handle:GetID() or handle.ID))
    elseif handle == false and InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)   -- first call can land on the wrong page
        return true
    end
    return false
end
