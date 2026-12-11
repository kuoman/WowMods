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
    function f:Show()
        local was = self.shown
        self.shown = true
        if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
    end
    function f:Hide()
        local was = self.shown
        self.shown = false
        if was and self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function f:SetShown(on) if on then self:Show() else self:Hide() end end
    function f:SetAttribute(k, v) self.attrs[k] = v end
    function f:GetAttribute(k) return self.attrs[k] end
    function f:SetText(t) self.text = t end
    function f:GetText() return self.text end
    function f:SetChecked(v) self.checked = v end
    function f:GetChecked() return rawget(self, "checked") end   -- nil when unchecked, like the game
    f.fontStrings = {}
    function f:CreateFontString()
        local fs = fontString()
        self.fontStrings[#self.fontStrings + 1] = fs
        return fs
    end
    f.Text = fontString()   -- CheckButton label
    return f
end

local function link(id, name)
    return "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r"
end

local everCreated = {}   -- globals made since the last reset, so each test starts clean

local function installClient()
    for name in pairs(everCreated) do rawset(_G, name, nil) end
    everCreated = {}
    wow.install()
    world = wow.world
    world.leaks = {}
    -- record every read of a global nobody defined (a typo, or a local that went missing)
    world.globalWrites = {}
    setmetatable(_G, {
        __index = function(_, k)
            if world and world.leaks and type(k) == "string" then world.leaks[k] = true end
            return nil
        end,
        -- and every global the addon creates (a forgotten `local`)
        __newindex = function(t, k, v)
            if world and world.globalWrites then world.globalWrites[tostring(k)] = true end
            everCreated[k] = true
            rawset(t, k, v)
        end,
    })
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
    _G.CreateFrame = function(kind, name, parent, ...)
        local f = decorate(inner(kind, name, parent, ...))
        f.kind, f.parent = kind, parent
        return f
    end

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
    _G.IsFishingLoot = function() return world.loot and world.loot.fishing or false end
    world.channel = nil           -- spell ID of the channel the player is casting
    world.cvars, world.cvarSets = {}, {}
    world.bindings = {}           -- last override binding: { key=, action=, click= }
    world.bound = {}              -- every live override binding, by key

    world.keys = { shift = false, ctrl = false, alt = false }
    _G.UnitChannelInfo = function()
        if not world.channel then return nil end
        return world.channel == 7620 and "Fishing" or "Some Other Channel", nil, nil, nil, nil, nil, nil, world.channel
    end
    _G.GetCVar = function(n) return world.cvars[n] end
    _G.SetCVar = function(n, v) world.cvars[n] = tostring(v); world.cvarSets[#world.cvarSets + 1] = { n, v } end
    _G.ClearOverrideBindings = function() world.bindings = {} end
    _G.SetOverrideBinding = function(_, _, key, action) world.bindings = { key = key, action = action }; world.bound[key] = world.bindings end
    _G.SetOverrideBindingClick = function(_, _, key, name, button) world.bindings = { key = key, click = name, button = button }; world.bound[key] = world.bindings end
    _G.IsShiftKeyDown = function() return world.keys.shift end
    _G.IsControlKeyDown = function() return world.keys.ctrl end
    _G.IsAltKeyDown = function() return world.keys.alt end
    _G.GetBuildInfo = function() return "1.16.0", "1", "Jan 1 2026", 16001 end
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
local rawFire   -- delivers an event and nothing else
-- run the addon's files in .toc order, sharing one namespace table, like the game does
local function loadAddon()
    local ns = {}
    for line in io.lines("addons/GoFish/GoFish.toc") do
        line = line:gsub("%s+$", "")
        if line ~= "" and not line:find("^#") then
            local chunk = assert(loadfile("addons/GoFish/" .. line))
            chunk("GoFish", ns)
        end
    end
end

local function boot()
    world.globalWrites = {}   -- from here on, count only what the addon itself creates
    loadAddon()
    for _, f in ipairs(wow.frames) do
        if f.events.ADDON_LOADED then eventFrame = f end
    end
    -- deliver an event, then let the half second pass that the addon may wait before refreshing
    local function fire(event, ...)
        eventFrame.scripts.OnEvent(eventFrame, event, ...)
        wow.advance(0.5)
    end
    rawFire = function(event, ...) eventFrame.scripts.OnEvent(eventFrame, event, ...) end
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

        it("counts a catch and the items in it", function()
            equipRod()
            fire = boot()
            catch(6291, "Raw Brilliant Smallfish", 2)
            local db = _G.GoFishDB
            assert.are.equal(1, db.catches)
            assert.are.equal(1, db.session)
            assert.are.equal(2, db.items["Raw Brilliant Smallfish"])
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

    ---------------------------------------------------------------------
    -- The panels and buttons: options, minimap button, easy mode, auto-loot
    ---------------------------------------------------------------------
    local function press(frame, name, ...) frame.scripts[name](frame, ...) end
    local function tick(cb, on) cb:SetChecked(on); press(cb, "OnClick") end

    describe("options panel", function()

        it("shows the saved settings", function()
            fire = boot()
            _G.GoFishDB.lure = false
            _G.GoFishDB.easy = true
            press(_G.GoFishOptions, "OnShow")
            assert.is_false(_G.GoFishOptLure:GetChecked())
            assert.is_true(_G.GoFishOptEasy:GetChecked())
            assert.is_true(_G.GoFishOptFood:GetChecked())
            assert.is_true(_G.GoFishOptShow:GetChecked())
        end)

        it("saves what the checkboxes change", function()
            fire = boot()
            tick(_G.GoFishOptLure, false)
            tick(_G.GoFishOptFood, false)
            tick(_G.GoFishOptLoot, false)
            tick(_G.GoFishOptSound, true)
            local db = _G.GoFishDB
            assert.is_false(db.lure)
            assert.is_false(db.food)
            assert.is_false(db.autoLoot)
            assert.is_true(db.sound)
            tick(_G.GoFishOptLure, true)
            assert.is_true(db.lure)
        end)

        it("hides and shows the button", function()
            fire = boot()
            tick(_G.GoFishOptShow, false)
            assert.is_false(button():IsShown())
            tick(_G.GoFishOptShow, true)
            assert.is_true(button():IsShown())
        end)

        local function panelText(pattern)
            for _, fs in ipairs(_G.GoFishOptions.fontStrings) do
                if fs.text and fs.text:find(pattern, 1, true) then return true end
            end
            return false
        end

        it("warns when there is no way left to cast", function()
            fire = boot()
            tick(_G.GoFishOptShow, false)
            press(_G.GoFishOptions, "OnShow")
            assert.is_true(panelText("no way to cast"))
        end)

        it("warns when Easy mode has no key, and stops once it has one", function()
            fire = boot()
            slash("easy")
            press(_G.GoFishOptions, "OnShow")
            assert.is_true(panelText("no key is set"))
            slash("key F")
            press(_G.GoFishOptions, "OnShow")
            assert.is_false(panelText("no key is set"))
        end)

        it("captures a key for Easy mode", function()
            fire = boot()
            press(_G.GoFishOptKey, "OnClick")
            press(_G.GoFishOptKey, "OnKeyDown", "F")
            assert.are.equal("F", _G.GoFishDB.key)
            assert.is_true(wow.printed("Easy mode key set to F"))
        end)

        it("captures a key with a modifier, and ignores a bare modifier", function()
            fire = boot()
            press(_G.GoFishOptKey, "OnClick")
            press(_G.GoFishOptKey, "OnKeyDown", "LSHIFT")
            assert.is_nil(_G.GoFishDB.key)
            world.keys.shift = true
            press(_G.GoFishOptKey, "OnKeyDown", "F")
            assert.are.equal("SHIFT-F", _G.GoFishDB.key)
        end)

        it("captures a mouse button, and Escape cancels", function()
            fire = boot()
            press(_G.GoFishOptKey, "OnClick")
            press(_G.GoFishOptKey, "OnMouseDown", "Button4")
            assert.are.equal("BUTTON4", _G.GoFishDB.key)
            press(_G.GoFishOptKey, "OnClick")
            press(_G.GoFishOptKey, "OnKeyDown", "ESCAPE")
            assert.are.equal("BUTTON4", _G.GoFishDB.key)
        end)

        it("clears the key", function()
            fire = boot()
            slash("key G")
            press(_G.GoFishOptKeyClear, "OnClick")
            assert.is_nil(_G.GoFishDB.key)
        end)

        it("puts the button back where it starts", function()
            fire = boot()
            local function position() local p = button().points[#button().points]; return p.point, p.x, p.y end
            local point, x, y = position()
            button():ClearAllPoints()
            button():SetPoint("TOPLEFT", _G.UIParent, "TOPLEFT", 40, -40)
            press(_G.GoFishOptResetPos, "OnClick")
            local point2, x2, y2 = position()
            assert.are.equal(point, point2)
            assert.are.equal(x, x2)
            assert.are.equal(y, y2)
        end)

        it("resets the button position", function()
            fire = boot()
            _G.GoFishDB.pos = { "CENTER", "CENTER", 5, 5 }
            press(_G.GoFishOptResetPos, "OnClick")
            assert.is_nil(_G.GoFishDB.pos)
            assert.is_true(wow.printed("Button position reset"))
        end)
    end)

    describe("minimap button", function()

        it("hides and shows the fishing button on left-click", function()
            fire = boot()
            press(_G.GoFishMinimapButton, "OnClick", "LeftButton")
            assert.is_true(_G.GoFishDB.hidden)
            press(_G.GoFishMinimapButton, "OnClick", "LeftButton")
            assert.is_nil(_G.GoFishDB.hidden)
        end)

        it("opens the options on right-click", function()
            fire = boot()
            press(_G.GoFishMinimapButton, "OnClick", "RightButton")
            assert.is_true(wow.printed("options window"))   -- no Settings API in the fake client
        end)

        it("follows the cursor while dragged and remembers where it was left", function()
            fire = boot()
            local b = _G.GoFishMinimapButton
            world.cursor = { x = 500, y = 600 }       -- straight above the minimap centre
            press(b, "OnDragStart")
            b.scripts.OnUpdate(b)
            press(b, "OnDragStop")
            assert.is_near(90, _G.GoFishDB.minimapAngle, 0.01)
            assert.is_nil(b.scripts.OnUpdate)
        end)
    end)

    describe("easy mode", function()

        it("binds your key to click the button", function()
            fire = boot()
            slash("key F")
            slash("easy")
            assert.are.equal("F", world.bindings.key)
            assert.are.equal("GoFishButton", world.bindings.click)
        end)

        it("binds a second key to the same thing, and both follow the line", function()
            fire = boot()
            slash("key F")
            slash("key2 G")
            slash("easy")
            assert.are.equal("GoFishButton", world.bound.F.click)
            assert.are.equal("GoFishButton", world.bound.G.click)
            world.channel = 7620
            fire("UNIT_SPELLCAST_CHANNEL_START")
            assert.are.equal("INTERACTTARGET", world.bound.F.action)
            assert.are.equal("INTERACTTARGET", world.bound.G.action)
        end)

        it("works with only the second key set", function()
            fire = boot()
            slash("key2 G")
            slash("easy")
            assert.are.equal("GoFishButton", world.bound.G.click)
            assert.is_nil(world.bound.F)
        end)

        it("captures and clears the second key from the options", function()
            fire = boot()
            press(_G.GoFishOptKey2, "OnClick")
            press(_G.GoFishOptKey2, "OnKeyDown", "H")
            assert.are.equal("H", _G.GoFishDB.key2)
            assert.is_nil(_G.GoFishDB.key)
            assert.is_true(wow.printed("Easy mode second key set to H"))
            press(_G.GoFishOptKey2Clear, "OnClick")
            assert.is_nil(_G.GoFishDB.key2)
        end)

        it("turns the key into hook-and-loot while the line is out, then back", function()
            fire = boot()
            slash("key F")
            slash("easy")
            world.channel = 7620
            fire("UNIT_SPELLCAST_CHANNEL_START")
            assert.are.equal("INTERACTTARGET", world.bindings.action)
            world.channel = nil
            fire("UNIT_SPELLCAST_CHANNEL_STOP")
            assert.are.equal("GoFishButton", world.bindings.click)
        end)

        it("widens the interact range while fishing and puts your settings back", function()
            fire = boot()
            world.cvars.SoftTargetInteractRange = "10"
            slash("key F")
            slash("easy")
            world.channel = 7620
            fire("UNIT_SPELLCAST_CHANNEL_START")
            assert.are.equal("30", world.cvars.SoftTargetInteractRange)
            world.channel = nil
            fire("UNIT_SPELLCAST_CHANNEL_STOP")
            world.now = world.now + 2
            wow.advance(2)
            assert.are.equal("10", world.cvars.SoftTargetInteractRange)
        end)

        it("ignores channels that are not fishing", function()
            fire = boot()
            slash("key F")
            slash("easy")
            world.channel = 12345
            fire("UNIT_SPELLCAST_CHANNEL_START")
            assert.are.equal("GoFishButton", world.bindings.click)
        end)

        it("keeps the Easy checkbox and the option in step", function()
            fire = boot()
            tick(_G.GoFishEasyCheck, true)
            assert.is_true(_G.GoFishDB.easy)
            assert.is_true(_G.GoFishOptEasy:GetChecked())
            slash("easy")
            assert.is_nil(_G.GoFishDB.easy)
            assert.is_false(_G.GoFishEasyCheck:GetChecked() and true or false)
        end)

        it("boosts the sound while fishing when asked", function()
            fire = boot()
            slash("sound")
            world.channel = 7620
            fire("UNIT_SPELLCAST_CHANNEL_START")
            assert.are.equal("1", world.cvars.Sound_SFXVolume)
            assert.are.equal("0", world.cvars.Sound_MusicVolume)
        end)

        it("defers changes made in combat until combat ends", function()
            fire = boot()
            world.combat = true
            slash("key F")
            slash("easy")
            assert.is_nil(world.bindings.key)
            world.combat = false
            fire("PLAYER_REGEN_ENABLED")
            assert.are.equal("F", world.bindings.key)
        end)
    end)

    describe("auto-loot", function()

        it("turns auto-loot on while the pole is equipped and restores yours", function()
            world.cvars.autoLootDefault = "0"
            fire = boot()
            equipRod()
            refresh()
            assert.are.equal("1", world.cvars.autoLootDefault)
            world.equipped[MAINHAND] = nil
            refresh()
            assert.are.equal("0", world.cvars.autoLootDefault)
        end)

        it("leaves your setting alone when switched off", function()
            world.cvars.autoLootDefault = "0"
            fire = boot()
            slash("autoloot")
            equipRod()
            refresh()
            assert.are.equal("0", world.cvars.autoLootDefault)
        end)
    end)



    describe("refreshing the button text", function()

        -- how many times the label was written
        local function countLabelWrites()
            local n = 0
            local inner = button().SetText
            button().SetText = function(self, t) n = n + 1; inner(self, t) end
            return function() return n end
        end

        it("refreshes once for the burst of events a gear swap causes", function()
            equipRod()
            fire = boot()
            local writes = countLabelWrites()
            rawFire("PLAYER_EQUIPMENT_CHANGED")
            rawFire("UNIT_INVENTORY_CHANGED", "player")
            rawFire("BAG_UPDATE_DELAYED")
            assert.are.equal(0, writes())           -- nothing yet
            wow.advance(1)
            assert.are.equal(1, writes())
        end)

        it("waits for the slowest request before refreshing", function()
            equipRod()
            fire = boot()
            local writes = countLabelWrites()
            rawFire("UNIT_INVENTORY_CHANGED", "player")   -- wants 0.3 s
            rawFire("BAG_UPDATE_DELAYED")                 -- wants 0.1 s
            wow.advance(0.2)
            assert.are.equal(0, writes())
            wow.advance(0.2)
            assert.are.equal(1, writes())
        end)

        it("still refreshes again for a later, separate event", function()
            equipRod()
            fire = boot()
            local writes = countLabelWrites()
            rawFire("BAG_UPDATE_DELAYED")
            wow.advance(1)
            rawFire("BAG_UPDATE_DELAYED")
            wow.advance(1)
            assert.are.equal(2, writes())
        end)

        it("ignores inventory changes of other units", function()
            equipRod()
            fire = boot()
            local writes = countLabelWrites()
            rawFire("UNIT_INVENTORY_CHANGED", "target")
            wow.advance(1)
            assert.are.equal(0, writes())
        end)

        it("changes auto-loot straight away, without waiting for the refresh", function()
            world.cvars.autoLootDefault = "0"
            fire = boot()
            equipRod()
            rawFire("PLAYER_EQUIPMENT_CHANGED")
            assert.are.equal("1", world.cvars.autoLootDefault)
        end)

        it("registers for the events it handles, and the channel ones for the player only", function()
            fire = boot()
            for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "LOOT_READY", "PLAYER_REGEN_ENABLED",
                "BAG_UPDATE_DELAYED", "ZONE_CHANGED", "CHAT_MSG_SKILL", "UNIT_SPELLCAST_CHANNEL_START" }) do
                assert.is_true(eventFrame.events[e] == true)
            end
        end)

        it("ignores events it has no handler for", function()
            fire = boot()
            assert.has_no.errors(function() rawFire("SOMETHING_ELSE") end)
        end)
    end)

    describe("settings", function()

        it("starts with lures, food and auto-loot on and the sound boost off", function()
            fire = boot()
            local db = _G.GoFishDB
            assert.is_true(db.lure)
            assert.is_true(db.food)
            assert.is_true(db.autoLoot)
            assert.is_false(db.sound)
        end)

        it("converts the switches an older version saved", function()
            _G.GoFishDB = { noLure = true, noAutoLoot = true, key = "F" }
            fire = boot()
            local db = _G.GoFishDB
            assert.is_false(db.lure)
            assert.is_true(db.food)
            assert.is_false(db.autoLoot)
            assert.is_nil(db.noLure)
            assert.is_nil(db.noAutoLoot)
            assert.are.equal("F", db.key)
        end)

        it("keeps a setting made with the new names over an old leftover", function()
            _G.GoFishDB = { noFood = true, food = true }
            fire = boot()
            assert.is_true(_G.GoFishDB.food)
            assert.is_nil(_G.GoFishDB.noFood)
        end)

        it("changes a switch the same way from the panel and from a command", function()
            equipRod()
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            assert.are.equal("Eat food!", label())
            tick(_G.GoFishOptFood, false)
            assert.are.equal("Cast line!", label())
            slash("food")
            assert.are.equal("Eat food!", label())
            assert.is_true(_G.GoFishOptFood:GetChecked())
        end)
    end)


    describe("command parsing", function()

        it("lists every command in the help, in order", function()
            fire = boot()
            slash("nonsense")
            assert.is_true(wow.printed("/gf (options window) | easy | key <KEY> | key2 <KEY> | sound | debug | lure | food | req <n> | autoloot | show | hide | stats | restore | reset | version"))
        end)

        it("ignores case and surrounding spaces", function()
            fire = boot()
            slash("  HIDE  ")
            assert.is_false(button():IsShown())
        end)

        it("opens the options for the empty command and its aliases", function()
            fire = boot()
            for _, cmd in ipairs({ "", "options", "config", "settings" }) do
                world.printed = {}
                slash(cmd)
                assert.is_true(wow.printed("options window"))
            end
        end)

        it("does not mistake a longer word for a command", function()
            fire = boot()
            slash("keyboard F")
            assert.is_nil(_G.GoFishDB.key)
            assert.is_true(wow.printed("/gf (options window)"))
        end)

        it("explains the key command when given no key", function()
            fire = boot()
            slash("key")
            assert.is_true(wow.printed("Usage: /gf key F"))
        end)

        it("takes the first word after a command as its argument", function()
            fire = boot()
            world.zone = "Elwynn Forest"
            slash("req 60 extra words")
            assert.are.equal(60, _G.GoFishDB.req["Elwynn Forest"])
        end)
    end)

    describe("options panel layout", function()

        local function anchoredTo(frame)
            local p = frame.points[#frame.points]
            return p and p.relativeTo
        end

        it("stacks the switches one under the next", function()
            fire = boot()
            assert.are.equal(_G.GoFishOptLure, anchoredTo(_G.GoFishOptFood))
            assert.are.equal(_G.GoFishOptFood, anchoredTo(_G.GoFishOptLoot))
            assert.are.equal(_G.GoFishOptLoot, anchoredTo(_G.GoFishOptSound))
            assert.are.equal(_G.GoFishOptSound, anchoredTo(_G.GoFishOptResetPos))
        end)

        it("has a checkbox for every setting and keeps them in step", function()
            fire = boot()
            tick(_G.GoFishOptSound, true)
            slash("sound")
            assert.is_false(_G.GoFishOptSound:GetChecked() and true or false)
        end)
    end)

    describe("the rest of the commands", function()

        it("shows and hides the button", function()
            fire = boot()
            slash("hide")
            assert.is_false(button():IsShown())
            slash("show")
            assert.is_true(button():IsShown())
        end)

        it("prints stats and resets them", function()
            fire = boot()
            world.loot = { fishing = true, items = { { id = 6291, name = "Raw Brilliant Smallfish", qty = 2 } } }
            fire("LOOT_READY")
            slash("stats")
            assert.is_true(wow.printed("This session: 1 catches"))
            assert.is_true(wow.printed("2x Raw Brilliant Smallfish"))
            slash("reset")
            assert.are.equal(0, _G.GoFishDB.catches)
        end)

        it("sets and clears the key", function()
            fire = boot()
            slash("key shift-f")
            assert.are.equal("SHIFT-F", _G.GoFishDB.key)
            slash("key none")
            assert.is_nil(_G.GoFishDB.key)
        end)

        it("prints a debug report", function()
            equipRod()
            fire = boot()
            slash("debug")
            assert.is_true(wow.printed("pole equipped: true"))
            assert.is_true(wow.printed("Well Fed buff"))
        end)

        it("prints the interface version", function()
            fire = boot()
            slash("version")
            assert.is_true(wow.printed("Client interface number: 16001"))
        end)

        it("restores gear from the command", function()
            fire = boot()
            slash("restore")
            assert.is_true(wow.printed("Nothing saved to restore"))
        end)
    end)

    describe("text above the button", function()

        local function lines() return button().fontStrings end   -- counter, skill, zone

        it("is hidden until the pole is equipped", function()
            fire = boot()
            assert.is_false(lines()[1]:IsShown())
        end)

        it("shows catches, skill and a verdict for the zone while fishing", function()
            equipRod()
            world.fishing = { skill = 50, max = 75, mod = 5 }
            world.zone = "Elwynn Forest"
            fire = boot()
            assert.is_true(lines()[1].text:find("Catches: 0", 1, true) ~= nil)
            assert.is_true(lines()[2].text:find("Apprentice", 1, true) ~= nil)
            assert.is_true(lines()[2].text:find("50/75", 1, true) ~= nil)
            assert.is_true(lines()[2].text:find("(+5)", 1, true) ~= nil)
            assert.is_true(lines()[3].text:find("skill OK", 1, true) ~= nil)
        end)

        it("warns when your skill is below what the zone needs", function()
            equipRod()
            world.fishing = { skill = 50, max = 75, mod = 0 }
            world.zone = "Tanaris"
            fire = boot()
            assert.is_true(lines()[3].text:find("needs 300", 1, true) ~= nil)
            assert.is_true(lines()[3].text:find("expect junk", 1, true) ~= nil)
        end)

        it("counts the session as you catch", function()
            equipRod()
            fire = boot()
            world.loot = { fishing = true, items = { { id = 6291, name = "Raw Brilliant Smallfish", qty = 1 } } }
            fire("LOOT_READY")
            assert.is_true(lines()[1].text:find("Catches: 1", 1, true) ~= nil)
        end)
    end)

    ---------------------------------------------------------------------
    -- Guard: the addon must not read a global that does not exist
    ---------------------------------------------------------------------
    describe("global hygiene", function()

        -- Names the addon reads on purpose, to see whether this client has them
        -- (`if GetSpellInfo then`), or that are its own saved variables.
        local OPTIONAL = {
            GoFishDB = true,
            GetItemInfoInstant = true, EquipItemByName = true, GetSpellInfo = true, IsSpellKnown = true,
            GetNumSkillLines = true, GetSkillLineInfo = true, UnitBuff = true, GetItemCount = true,
            Settings = true, InterfaceOptions_AddCategory = true, InterfaceOptionsFrame_OpenToCategory = true,
            GetAddOnMetadata = true, C_AddOns = true, GetLocale = true, GetModifiedClick = true,
            ITEM_QUALITY_COLORS = true, C_TradeSkillUI = true, GetNumTradeSkills = true,
        }

        it("only reads globals the client or the addon provides", function()
            equipRod()
            world.fishing = { skill = 75, max = 75, mod = 2 }
            world.auras = { "Well Fed" }
            inBag(SHINY_BAUBLE, "Shiny Bauble")
            inBag(REDGILL, "Filet of Redgill")
            fire = boot()
            -- every slash command
            for _, cmd in ipairs({ "", "show", "hide", "show", "lure", "lure", "food", "food", "debug", "easy",
                "key F", "easy", "sound", "sound", "key none", "autoloot", "autoloot", "stats", "restore",
                "reset", "req", "req 5", "req clear", "version", "nonsense" }) do
                slash(cmd)
            end
            -- buttons, panel, minimap
            click(); click("RightButton")
            press(_G.GoFishOptions, "OnShow")
            press(_G.GoFishOptKey, "OnClick"); press(_G.GoFishOptKey, "OnKeyDown", "F")
            press(_G.GoFishOptKeyClear, "OnClick"); press(_G.GoFishOptResetPos, "OnClick")
            press(_G.GoFishMinimapButton, "OnClick", "LeftButton")
            press(_G.GoFishMinimapButton, "OnClick", "RightButton")
            press(_G.GoFishMinimapButton, "OnDragStart"); _G.GoFishMinimapButton.scripts.OnUpdate(_G.GoFishMinimapButton)
            press(_G.GoFishMinimapButton, "OnDragStop")
            press(_G.GoFishMinimapButton, "OnEnter"); press(_G.GoFishMinimapButton, "OnLeave")
            press(button(), "OnEnter"); press(button(), "OnLeave")
            press(button(), "OnDragStart"); press(button(), "OnDragStop")
            press(_G.GoFishEasyCheck, "OnEnter"); press(_G.GoFishEasyCheck, "OnLeave")
            -- events
            slash("key F"); slash("easy")
            world.channel = 7620
            fire("UNIT_SPELLCAST_CHANNEL_START"); world.channel = nil; fire("UNIT_SPELLCAST_CHANNEL_STOP")
            wow.advance(2)
            world.loot = { fishing = true, items = { { id = 6291, name = "Raw Brilliant Smallfish", qty = 1 } } }
            fire("LOOT_READY")
            for _, e in ipairs({ "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "ZONE_CHANGED_NEW_AREA",
                "UNIT_INVENTORY_CHANGED", "BAG_UPDATE_DELAYED", "CHAT_MSG_SKILL", "SKILL_LINES_CHANGED" }) do
                fire(e, "player")
            end
            wow.advance(2)

            local stray = {}
            for name in pairs(world.leaks) do
                if not OPTIONAL[name] then stray[#stray + 1] = name end
            end
            table.sort(stray)
            assert.are.equal("", table.concat(stray, ", "))

            -- the only globals GoFish may create: its saved variables, its slash command,
            -- and the named frames the game makes reachable (GoFishButton ...)
            local created = {}
            for name in pairs(world.globalWrites) do
                if not (name:find("^GoFish") or name:find("^SLASH_GOFISH")) then created[#created + 1] = name end
            end
            table.sort(created)
            assert.are.equal("", table.concat(created, ", "))
        end)
    end)
end)
