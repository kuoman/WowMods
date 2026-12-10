-- Go Fish: zone requirements, skill ranks and the Fishing spell.
local _, ns = ...
local Compat, Data = ns.Compat, ns.Data
local db
ns.OnDB(function(d) db = d end)

local ZONE_REQ, SUBZONE_REQ = Data.ZONE_REQ, Data.SUBZONE_REQ

local function ZoneReq(zone, sub)
    if not zone then return nil end
    if db and db.req and db.req[zone] then return db.req[zone] end
    local subs = SUBZONE_REQ[zone]
    if subs and sub and subs[sub] then return subs[sub] end
    return ZONE_REQ[zone]
end


local RANKS = Data.RANKS

local function RankName(maxSkill)
    for _, r in ipairs(RANKS) do
        if maxSkill <= r[1] then return r[2] end
    end
end


local function FishingSpellName()
    return Compat.SpellName(Data.FISHING_SPELL) or "Fishing"
end

local function CastMacro()
    return "/cast " .. FishingSpellName()
end

-- true / false, or nil when the client gives us no way to tell
local function FishingKnown()
    for _, id in ipairs(Data.FISHING_SPELL_IDS) do
        local known = Compat.IsSpellKnown(id)
        if known == nil then return nil end
        if known then return true end
    end
    return false
end

ns.ZoneReq, ns.RankName = ZoneReq, RankName
ns.FishingSpellName, ns.CastMacro, ns.FishingKnown = FishingSpellName, CastMacro, FishingKnown
