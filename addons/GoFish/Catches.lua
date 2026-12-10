-- Go Fish: counting catches.
local _, ns = ...
local Print, UpdateCounter = ns.Print, ns.UpdateCounter
local db
ns.OnDB(function(d) db = d end)

local lastLootTime = 0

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
    for i = 1, (GetNumLootItems() or 0) do
        local name = ItemNameFromLink(GetLootSlotLink(i))
        if name then
            local ok, _, _, qty = pcall(GetLootSlotInfo, i)
            db.items[name] = (db.items[name] or 0) + ((ok and tonumber(qty)) or 1)
        end
    end
    UpdateCounter()
end

local function ShowStats()
    local hours = math.max((time() - ns.session.start) / 3600, 1 / 3600)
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

ns.CountCatch, ns.ShowStats = CountCatch, ShowStats
