-- Characterization tests for GoFish: they pin down what the addon does today,
-- so the refactors that follow can be checked against them.
local wow = require("wow_mock")

local ROD_ID, ROD_NAME = 6256, "Fishing Pole"
local MAINHAND = 16

-- ---------------------------------------------------------------------------
-- A fake client for GoFish, layered on the shared mock
-- ---------------------------------------------------------------------------
local world

local function fontString()
    local fs = setmetatable({ shown = true }, { __index = function() return function() end end })
    function fs:SetText(t) self.text = t end
    function fs:GetText() return self.text end
    function fs:Show() self.shown = true end
    function fs:Hide() self.shown = false end
    function fs:IsShown() return self.shown end
    return fs
end

local function decorate(f)
    f.attrs = {}
    function f:SetAttribute(k, v) self.attrs[k] = v end
    function f:GetAttribute(k) return self.attrs[k] end
    function f:SetText(t) self.text = t end
    function f:GetText() return self.text end
    function f:SetChecked(v) self.checked = v end
    function f:GetChecked() return self.checked end
    function f:CreateFontString() return fontString() end
    f.Text = fontString()   -- CheckButton label
    return f
end

local function link(id, name)
    return "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r"
end

local function installClient()
    wow.install()
    world = wow.world
    world.now = 1000   -- the real GetTime() is large; 0 would look like "just clicked"
    world.items = {}       -- [id] = { name=, class=, subclass= }
    world.equipped = {}    -- [slot] = id
    world.bag = {}         -- list of item ids in bag 0
    world.auras = {}       -- names of buffs on the player
    world.fishing = nil    -- { skill=, max=, mod= }
    world.zone, world.subzone = "Elwynn Forest", "Goldshire"
    world.weaponEnchant = false
    world.equipCalls = {}
    world.loot = nil       -- { fishing=true, items={ {id=, name=, qty=} } }

    local inner = _G.CreateFrame
    _G.CreateFrame = function(...) return decorate(inner(...)) end

    _G.tinsert = table.insert
    _G.UISpecialFrames = {}
    _G.GoFishDB = nil
    _G.NUM_BAG_SLOTS = 0
    _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS = 0

    world.spellNames[7620] = "Fishing"
    _G.GetTime = function() return world.now end
    _G.time = function() return math.floor(world.now) end
    _G.C_Timer.NewTicker = function() end

    local function info(item)
        if type(item) == "string" then
            for id, it in pairs(world.items) do if it.name == item then item = id break end end
        end
        local it = world.items[item]
        if not it then return nil end
        return item, nil, nil, nil, "icon", it.class or 0, it.subclass or 0
    end
    _G.C_Item = {
        GetItemInfoInstant = info,
        EquipItemByName = function(item, slot)
            world.equipCalls[#world.equipCalls + 1] = { item = item, slot = slot }
        end,
        GetItemCount = function(id)
            local n = 0
            for _, b in ipairs(world.bag) do if b == id then n = n + 1 end end
            return n
        end,
    }
    _G.C_Container = {
        GetContainerNumSlots = function(bag) return bag == 0 and #world.bag or 0 end,
        GetContainerItemInfo = function(bag, slot)
            local id = bag == 0 and world.bag[slot]
            if not id then return nil end
            return { itemID = id, hyperlink = link(id, world.items[id].name) }
        end,
    }
    _G.GetInventoryItemID = function(_, slot) return world.equipped[slot] end
    _G.GetInventoryItemLink = function(_, slot)
        local id = world.equipped[slot]
        return id and link(id, world.items[id].name) or nil
    end
    _G.GetWeaponEnchantInfo = function() return world.weaponEnchant end
    _G.GetProfessions = function() if world.fishing then return nil, nil, nil, 1 end end
    _G.GetProfessionInfo = function()
        local f = world.fishing
        return "Fishing", "icon", f.skill, f.max, nil, nil, nil, f.mod
    end
    _G.C_UnitAuras = {
        GetAuraDataByIndex = function(_, i)
            local name = world.auras[i]
            return name and { name = name } or nil
        end,
    }
    _G.GetRealZoneText = function() return world.zone end
    _G.GetZoneText = function() return world.zone end
    _G.GetSubZoneText = function() return world.subzone end
    _G.IsPlayerSpell = function() return true end
    _G.GetCVar = function() return nil end
    _G.SetCVar = function() end
    _G.ClearOverrideBindings = function() end
    _G.SetOverrideBinding = function() end
    _G.SetOverrideBindingClick = function() end
    _G.IsShiftKeyDown = function() return false end
    _G.IsFishingLoot = function() return world.loot and world.loot.fishing or false end
    _G.GetNumLootItems = function() return world.loot and #world.loot.items or 0 end
    _G.GetLootSlotLink = function(i)
        local it = world.loot.items[i]
        return link(it.id, it.name)
    end
    _G.GetLootSlotInfo = function(i) return "icon", world.loot.items[i].name, world.loot.items[i].qty end
end

local function addItem(id, name, class, subclass)
    world.items[id] = { name = name, class = class, subclass = subclass }
end

local function equipRod()
    addItem(ROD_ID, ROD_NAME, 2, 20)
    world.equipped[MAINHAND] = ROD_ID
end

local function inBag(id, name, class, subclass)
    addItem(id, name, class, subclass)
    world.bag[#world.bag + 1] = id
end

-- load the addon and run the events the game would deliver at login
local eventFrame
local function boot()
    wow.load("addons/GoFish/GoFish.lua")
    for _, f in ipairs(wow.frames) do
        if f.events.ADDON_LOADED then eventFrame = f end
    end
    local function fire(event, ...) eventFrame.scripts.OnEvent(eventFrame, event, ...) end
    fire("ADDON_LOADED", "GoFish")
    fire("PLAYER_LOGIN")
    return fire
end

local fire
local function button() return _G.GoFishButton end
local function refresh() fire("PLAYER_EQUIPMENT_CHANGED") end
local function label() return button():GetText() end
local function click(which)
    button().scripts.PreClick(button(), which or "LeftButton", false)
end
local function slash(msg) _G.SlashCmdList.GOFISH(msg) end

local SHINY_BAUBLE = 6529
local REDGILL = 13930

describe("GoFish", function()

    before_each(function()
        installClient()
    end)

    describe("button label", function()

        it("offers to equip a rod when none is equipped", function()
            fire = boot()
            assert.are.equal("Go Fish!", label())
        end)

        it("says Cast line! once the rod is equipped", function()
            equipRod()
            fire = boot()
            assert.are.equal("Cast line!", label())
        end)

        it("follows the rod being equipped and removed", function()
            fire = boot()
            equipRod()
            refresh()
            assert.are.equal("Cast line!", label())
            world.equipped[MAINHAND] = nil
            refresh()
            assert.are.equal("Go Fish!", label())
        end)

        it("offers a lure when one is in the bags and the pole is bare", function()
            equipRod()
            world.fishing = { skill = 75, max = 75 }
            inBag(SHINY_BAUBLE, "Shiny Bauble")
            fire = boot()
            assert.are.equal("Apply lure!", label())
        end)

        it("does not offer a lure while one is already on the pole", function()
            equipRod()
            world.fishing = { skill = 75, max = 75 }
            world.weaponEnchant = true
            inBag(SHINY_BAUBLE, "Shiny Bauble")
            fire = boot()
            assert.are.equal("Cast line!", label())
        end)

        it("does not offer a lure the skill is too low for", function()
            equipRod()
            world.fishing = { skill = 10, max = 75 }
            inBag(6530, "Nightcrawlers")   -- needs 50
            fire = boot()
            assert.are.equal("Cast line!", label())
        end)

        it("offers food when there is no Well Fed buff", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            assert.are.equal("Eat food!", label())
        end)

        it("does not offer food while Well Fed", function()
            equipRod()
            world.auras = { "Well Fed" }
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            assert.are.equal("Cast line!", label())
        end)

        it("does not offer food that is not in the bags", function()
            equipRod()
            fire = boot()
            assert.are.equal("Cast line!", label())
        end)

        it("offers food before a lure", function()
            equipRod()
            world.fishing = { skill = 75, max = 75 }
            inBag(SHINY_BAUBLE, "Shiny Bauble")
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            assert.are.equal("Eat food!", label())
        end)

        it("does not offer food when Eat Food is turned off", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            slash("food")
            assert.are.equal("Cast line!", label())
        end)
    end)

    describe("bag scanning", function()

        local function countScans()
            local calls = 0
            local inner = _G.C_Container.GetContainerItemInfo
            _G.C_Container.GetContainerItemInfo = function(...) calls = calls + 1; return inner(...) end
            return function() return calls end
        end

        it("does not rescan the bags on every label refresh", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            local scans = countScans()
            fire = boot()
            local afterBoot = scans()
            refresh(); refresh(); refresh()
            assert.are.equal(afterBoot, scans())
        end)

        it("notices when the food leaves the bags", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            assert.are.equal("Eat food!", label())
            world.bag = {}
            fire("BAG_UPDATE_DELAYED")
            assert.are.equal("Cast line!", label())
        end)

        it("notices when food arrives in the bags", function()
            equipRod()
            fire = boot()
            assert.are.equal("Cast line!", label())
            inBag(REDGILL, "Filet of Redgill")
            fire("BAG_UPDATE_DELAYED")
            assert.are.equal("Eat food!", label())
        end)

        it("looks for the pole fresh when you click to equip it", function()
            fire = boot()
            click()                              -- no pole yet: warns
            inBag(ROD_ID, ROD_NAME, 2, 20)       -- pole arrives, no bag event delivered
            world.equipCalls = {}
            click()
            assert.are.equal(1, #world.equipCalls)
        end)
    end)

    describe("clicking", function()

        it("equips the rod from the bags and remembers your weapon", function()
            addItem(1000, "Mace of Testing", 2, 4)
            world.equipped[MAINHAND] = 1000
            inBag(ROD_ID, ROD_NAME, 2, 20)
            fire = boot()
            click()
            assert.are.equal(1, #world.equipCalls)
            assert.are.equal(MAINHAND, world.equipCalls[1].slot)
            assert.is_truthy(world.equipCalls[1].item:find("item:" .. ROD_ID, 1, true))
            assert.is_truthy(_G.GoFishDB.saved.mh:find("Mace of Testing", 1, true))
        end)

        it("makes the equip click do nothing secure", function()
            inBag(ROD_ID, ROD_NAME, 2, 20)
            fire = boot()
            click()
            assert.is_nil(button():GetAttribute("type1"))
        end)

        it("says so when there is no pole in the bags", function()
            fire = boot()
            click()
            assert.is_true(wow.printed("No fishing pole found"))
            assert.are.equal(0, #world.equipCalls)
        end)

        it("casts Fishing when the rod is equipped and nothing else is needed", function()
            equipRod()
            fire = boot()
            click()
            assert.are.equal("macro", button():GetAttribute("type1"))
            assert.are.equal("/cast Fishing", button():GetAttribute("macrotext1"))
        end)

        it("eats the food, then casts on the next click", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            click()
            assert.are.equal("/use item:" .. REDGILL, button():GetAttribute("macrotext1"))
            click()
            assert.are.equal("/cast Fishing", button():GetAttribute("macrotext1"))
        end)

        it("does not eat a second time on a fast double-click", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            click()
            world.now = world.now + 0.3
            click()
            assert.are.equal("/cast Fishing", button():GetAttribute("macrotext1"))
        end)

        it("offers the food again if eating was interrupted", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            click()
            world.now = world.now + 2    -- no buff ever appeared
            click()
            assert.are.equal("/use item:" .. REDGILL, button():GetAttribute("macrotext1"))
        end)

        it("waits while you are still eating, however long that takes", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            click()
            world.auras = { "Food" }
            world.now = world.now + 15
            refresh()
            assert.are.equal("Cast line!", label())
            world.auras = {}             -- interrupted
            refresh()
            assert.are.equal("Eat food!", label())
        end)

        it("puts no timer on the lure: it is offered again the moment the enchant is gone", function()
            equipRod()
            world.fishing = { skill = 75, max = 75 }
            inBag(SHINY_BAUBLE, "Shiny Bauble")
            fire = boot()
            click()
            world.now = world.now + 2
            refresh()
            assert.are.equal("Apply lure!", label())
            world.weaponEnchant = true
            refresh()
            assert.are.equal("Cast line!", label())
        end)

        it("applies a lure to the main hand, then casts on the next click", function()
            equipRod()
            world.fishing = { skill = 75, max = 75 }
            inBag(SHINY_BAUBLE, "Shiny Bauble")
            fire = boot()
            click()
            assert.are.equal("/use item:" .. SHINY_BAUBLE .. "\n/use 16", button():GetAttribute("macrotext1"))
            click()
            assert.are.equal("/cast Fishing", button():GetAttribute("macrotext1"))
        end)

        it("does not change what the click does in combat", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            world.combat = true
            click()
            assert.are.equal("/cast Fishing", button():GetAttribute("macrotext1"))
        end)

        it("refuses to swap gear in combat", function()
            inBag(ROD_ID, ROD_NAME, 2, 20)
            fire = boot()
            world.combat = true
            click()
            assert.are.equal(0, #world.equipCalls)
            assert.is_true(wow.printed("Can't swap gear in combat"))
        end)

        it("puts the saved weapon back on right-click", function()
            addItem(1000, "Mace of Testing", 2, 4)
            world.equipped[MAINHAND] = 1000
            inBag(ROD_ID, ROD_NAME, 2, 20)
            fire = boot()
            click()                      -- equip the rod, saving the mace
            world.equipCalls = {}
            click("RightButton")
            assert.are.equal(1, #world.equipCalls)
            assert.is_truthy(world.equipCalls[1].item:find("Mace of Testing", 1, true))
            assert.is_nil(_G.GoFishDB.saved)
        end)

        it("has nothing to restore when nothing was saved", function()
            fire = boot()
            click("RightButton")
            assert.is_true(wow.printed("Nothing saved to restore"))
        end)

        it("never overwrites the saved weapon with the rod", function()
            addItem(1000, "Mace of Testing", 2, 4)
            world.equipped[MAINHAND] = 1000
            inBag(ROD_ID, ROD_NAME, 2, 20)
            fire = boot()
            click()                      -- saves the mace
            equipRod()                   -- the rod lands in the main hand
            refresh()
            click()                      -- cast click: must not re-save
            assert.is_truthy(_G.GoFishDB.saved.mh:find("Mace of Testing", 1, true))
        end)
    end)

    describe("zone requirements", function()

        it("reports the built-in requirement for a zone", function()
            fire = boot()
            world.zone = "Tanaris"
            slash("req")
            assert.is_true(wow.printed("Tanaris needs 300"))
        end)

        it("prefers a sub-zone requirement", function()
            fire = boot()
            world.zone, world.subzone = "Feralas", "Jademir Lake"
            slash("req")
            assert.is_true(wow.printed("Feralas needs 425"))
        end)

        it("lets you correct a zone and clear the correction", function()
            fire = boot()
            world.zone = "Elwynn Forest"
            slash("req 100")
            assert.are.equal(100, _G.GoFishDB.req["Elwynn Forest"])
            slash("req clear")
            assert.is_nil(_G.GoFishDB.req["Elwynn Forest"])
            assert.is_true(wow.printed("back to the built-in value (25)"))
        end)
    end)

    describe("catch tracking", function()

        local function catch(id, name, qty)
            world.loot = { fishing = true, items = { { id = id, name = name, qty = qty or 1 } } }
            fire("LOOT_READY")
        end

        it("counts a catch and logs it by zone and sub-zone", function()
            equipRod()
            fire = boot()
            catch(6291, "Raw Brilliant Smallfish", 2)
            local db = _G.GoFishDB
            assert.are.equal(1, db.catches)
            assert.are.equal(1, db.session)
            assert.are.equal(2, db.items["Raw Brilliant Smallfish"])
            assert.are.equal(2, db.log["Elwynn Forest"]["Goldshire"]["Raw Brilliant Smallfish"])
        end)

        it("ignores loot that did not come from fishing", function()
            fire = boot()
            world.loot = { fishing = false, items = { { id = 1, name = "Wolf Meat", qty = 1 } } }
            fire("LOOT_READY")
            assert.are.equal(0, _G.GoFishDB.session)
        end)

        it("counts a loot window once when LOOT_READY fires twice", function()
            fire = boot()
            catch(6291, "Raw Brilliant Smallfish")
            catch(6291, "Raw Brilliant Smallfish")
            assert.are.equal(1, _G.GoFishDB.session)
        end)

        it("files catches from open water under (open area)", function()
            fire = boot()
            world.subzone = ""
            catch(6291, "Raw Brilliant Smallfish")
            assert.are.equal(1, _G.GoFishDB.log["Elwynn Forest"]["(open area)"]["Raw Brilliant Smallfish"])
        end)
    end)

    describe("slash commands", function()

        it("toggles Eat Food", function()
            fire = boot()
            slash("food")
            assert.is_true(wow.printed("Auto-eat food: OFF"))
            slash("food")
            assert.is_true(wow.printed("Auto-eat food: ON"))
        end)

        it("toggles auto lure", function()
            fire = boot()
            slash("lure")
            assert.is_true(wow.printed("Auto-apply lure: OFF"))
        end)

        it("tells you the right macro line in the help", function()
            fire = boot()
            slash("nonsense")
            assert.is_true(wow.printed("/click GoFishButton"))
        end)
    end)
end)
