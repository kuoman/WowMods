-- Go Fish v1.0.0
-- Left-click:  rod not equipped -> save your weapon/shield and equip the rod
--              rod equipped     -> cast Fishing
-- Right-click: put your saved weapon/shield back
-- Shift-drag to move. /gf for options.
-- Minimap icon: left-click shows/hides all of the above, right-click or shift-click opens options.
--
-- Core: the things every other file shares. Files load in .toc order and hand
-- each other what they offer through the `ns` table the game passes to all of them.
local _, ns = ...

ns.MAINHAND, ns.OFFHAND = 16, 17
ns.session = { start = time() }   -- when this session's catch count began

-- hours since then, never zero (so catches per hour can be worked out at once)
function ns.SessionHours()
    return math.max((time() - ns.session.start) / 3600, 1 / 3600)
end

-- The saved variables table arrives at ADDON_LOADED. Files that need it call
-- ns.OnDB(function(d) db = d end) and get it as soon as it exists.
local dbListeners = {}
function ns.OnDB(fn)
    dbListeners[#dbListeners + 1] = fn
    if ns.db then fn(ns.db) end
end

-- Yes/no switches live in the saved variables as plain positive flags. Older
-- versions stored the opposite (noLure = true); those are converted on load.
local DEFAULTS = { lure = true, food = true, autoLoot = true, sound = false }
local LEGACY = { noLure = "lure", noFood = "food", noAutoLoot = "autoLoot" }

function ns.SetDB(d)
    for old, new in pairs(LEGACY) do
        if d[old] ~= nil then
            if d[new] == nil then d[new] = not d[old] end
            d[old] = nil
        end
    end
    for key, value in pairs(DEFAULTS) do
        if d[key] == nil then d[key] = value end
    end
    ns.db = d
    for _, fn in ipairs(dbListeners) do fn(d) end
end

-- One way to change a switch, whether it comes from the options panel or a
-- slash command. Files that must react register with ns.OnSettingChanged.
local settingListeners = {}
function ns.OnSettingChanged(key, fn)
    settingListeners[key] = settingListeners[key] or {}
    table.insert(settingListeners[key], fn)
end
function ns.SetSetting(key, value)
    ns.db[key] = value
    for _, fn in ipairs(settingListeners[key] or {}) do fn(value) end
    if ns.RefreshOptions then ns.RefreshOptions() end
end

function ns.Print(msg)
    print("|cff33ccff[Go Fish]|r " .. tostring(msg))
end
