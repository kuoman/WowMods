-- Go Fish: events: wires the game's events to the rest of the addon.
local ADDON, ns = ...
local btn, UpdateLabel = ns.btn, ns.UpdateLabel
local UpdateAutoLoot, CountCatch = ns.UpdateAutoLoot, ns.CountCatch
local db
ns.OnDB(function(d) db = d end)

---------------------------------------------------------------------------
-- Refreshing the button text. Several events usually arrive together (swapping
-- gear fires equipment, inventory and bag events within a frame or two), so
-- they ask for a refresh and one happens, after the latest delay requested.
---------------------------------------------------------------------------
local REFRESH_DELAY = 0.1      -- let the client settle after an event
local INVENTORY_DELAY = 0.3    -- weapon enchants show up a little later than the swap
local SKILL_DELAY = 0.5        -- the skill number updates after the chat message
local refreshDue               -- when the refresh already scheduled will run

local function RequestRefresh(delay)
    local due = GetTime() + delay
    if refreshDue and refreshDue >= due then return end   -- one is already coming, late enough
    refreshDue = due
    C_Timer.After(delay, function()
        if refreshDue ~= due then return end              -- a later request took over
        refreshDue = nil
        UpdateLabel()
    end)
end

---------------------------------------------------------------------------
-- One handler per event. Add an event by adding a function here.
---------------------------------------------------------------------------
local handlers = {}

function handlers.ADDON_LOADED(name)
    if name ~= ADDON then return end
    GoFishDB = GoFishDB or {}
    ns.SetDB(GoFishDB)
    db.session = 0
end

function handlers.PLAYER_LOGIN()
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
end

function handlers.UNIT_SPELLCAST_CHANNEL_START() ns.OnChannelStart() end
function handlers.UNIT_SPELLCAST_CHANNEL_STOP() ns.OnChannelStop() end

function handlers.PLAYER_REGEN_ENABLED()
    ns.EasyOnCombatEnd()
    ns.ShownOnCombatEnd()
end

function handlers.PLAYER_EQUIPMENT_CHANGED()
    UpdateAutoLoot()
    RequestRefresh(REFRESH_DELAY)
end

function handlers.UNIT_INVENTORY_CHANGED(unit)
    if unit == "player" then RequestRefresh(INVENTORY_DELAY) end
end

function handlers.BAG_UPDATE_DELAYED()
    ns.InvalidateBags()
    RequestRefresh(REFRESH_DELAY)
end

local function ZoneChanged() RequestRefresh(REFRESH_DELAY) end
handlers.ZONE_CHANGED_NEW_AREA = ZoneChanged
handlers.ZONE_CHANGED = ZoneChanged
handlers.ZONE_CHANGED_INDOORS = ZoneChanged

local function SkillChanged() RequestRefresh(SKILL_DELAY) end
handlers.CHAT_MSG_SKILL = SkillChanged
handlers.SKILL_LINES_CHANGED = SkillChanged

function handlers.LOOT_READY()
    if db then CountCatch() end
end

---------------------------------------------------------------------------
-- Register for exactly the events that have a handler.
---------------------------------------------------------------------------
local PLAYER_ONLY = { UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_CHANNEL_STOP = true }

local ev = CreateFrame("Frame")
for event in pairs(handlers) do
    if PLAYER_ONLY[event] then
        pcall(ev.RegisterUnitEvent, ev, event, "player")
    else
        pcall(ev.RegisterEvent, ev, event)
    end
end
ev:SetScript("OnEvent", function(_, event, ...)
    local handler = handlers[event]
    if handler then handler(...) end
end)
