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

-- The saved variables table arrives at ADDON_LOADED. Files that need it call
-- ns.OnDB(function(d) db = d end) and get it as soon as it exists.
local dbListeners = {}
function ns.OnDB(fn)
    dbListeners[#dbListeners + 1] = fn
    if ns.db then fn(ns.db) end
end
function ns.SetDB(d)
    ns.db = d
    for _, fn in ipairs(dbListeners) do fn(d) end
end

function ns.Print(msg)
    print("|cff33ccff[Go Fish]|r " .. tostring(msg))
end
