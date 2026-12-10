-- Go Fish: lures and food: things the button uses before it casts.
local _, ns = ...
local Print, Compat, Data = ns.Print, ns.Compat, ns.Data
local RodEquipped, Bags = ns.RodEquipped, ns.Bags
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- Consumables: something the button uses before it casts (a lure, food).
-- Each one says when it is switched off, whether its effect is already
-- active, what to use from your bags, and what the click does. The shared
-- rules live here: pole equipped, not switched off, not just used, not active.
---------------------------------------------------------------------------
-- Whether an item is still needed comes from the game itself (the weapon enchant,
-- the food buffs), not from a timer. This only stops a fast double-click from
-- using a second one before the game has registered the first.
local CLICK_GUARD = Data.TIMING.CLICK_GUARD

local function Consumable(o)
    local lastUse = 0
    local c = { action = o.action, label = o.label }

    -- the item to use right now, or nil
    function c.pending()
        if not db or not db[o.setting] or not RodEquipped() then return nil end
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

local function FindLure()
    local skill = Compat.FishingSkill() or 0
    local have = Bags()
    for _, l in ipairs(Data.LURES) do
        if have[l.id] and skill >= l.min then
            return { name = Compat.ItemName(l.id) or l.name, id = l.id }
        end
    end
end

local LureConsumable = Consumable{
    action = "lure", label = "Apply lure!", setting = "lure",
    active = Compat.MainHandEnchanted,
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
local function HasWellFed() return Compat.HasPlayerBuff(Data.WELL_FED) end
local function IsEating() return Compat.HasPlayerBuff(Data.EATING) end

local function FindFood()
    local _, have = Bags()
    for _, name in ipairs(Data.FOODS) do
        if have[name] then return { name = name, id = have[name] } end
    end
end

local FoodConsumable = Consumable{
    action = "eat", label = "Eat food!", setting = "food",
    active = function() return HasWellFed() or IsEating() end,   -- fed, or still eating
    find = FindFood,
    macro = function(food) return "/use item:" .. food.id end,
    announce = function(food) return "Eating " .. food.name .. " - stand still, then click again." end,
}

-- in the order the button tries them: food first, then the lure
local CONSUMABLES = { FoodConsumable, LureConsumable }
local CONSUMABLE_BY_ACTION = {}
for _, c in ipairs(CONSUMABLES) do CONSUMABLE_BY_ACTION[c.action] = c end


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

ns.NextAction, ns.LABELS, ns.CONSUMABLE_BY_ACTION = NextAction, LABELS, CONSUMABLE_BY_ACTION
ns.FindLure, ns.FindFood, ns.HasWellFed, ns.IsEating = FindLure, FindFood, HasWellFed, IsEating
