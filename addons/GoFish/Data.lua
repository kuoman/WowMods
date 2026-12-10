-- Go Fish data: the numbers and names the addon looks things up in.
-- No logic lives here, so correcting a zone or adding a lure is a one-line edit.
local _, ns = ...
local Data = {}
ns.Data = Data

---------------------------------------------------------------------------
-- Zone fishing requirements: the skill at which fish stop getting away.
-- Taken from WoW Forever's own fishing spot data (wowf.io fishing spots page),
-- checked Nov 2026. A few zones may still be off, so you can correct any zone
-- with  /gf req <number>  while standing in it.
---------------------------------------------------------------------------
Data.ZONE_REQ = {}
do
    local groups = {
        [25]  = { "Dun Morogh", "Durotar", "Elwynn Forest", "Mulgore", "Teldrassil", "Tirisfal Glades" },
        [75]  = { "Loch Modan", "Westfall", "Silverpine Forest", "Undercity", "Stormwind City", "Stormwind",
                  "Ironforge", "The Barrens", "Northern Barrens", "Darkshore", "Orgrimmar", "Thunder Bluff",
                  "Darnassus", "Blackfathom Deeps", "The Deadmines", "Wailing Caverns", "Southern Barrens" },
        [150] = { "Duskwood", "Wetlands", "Redridge Mountains", "Hillsbrad Foothills", "Ashenvale",
                  "Stonetalon Mountains" },
        [225] = { "Swamp of Sorrows", "Stranglethorn Vale", "Northern Stranglethorn", "Cape of Stranglethorn",
                  "Alterac Mountains", "Arathi Highlands", "Dustwallow Marsh", "Thousand Needles", "Desolace",
                  "Scarlet Monastery" },
        [300] = { "Western Plaguelands", "The Hinterlands", "Hinterlands", "Azshara", "Feralas", "Felwood",
                  "Tanaris", "Un'Goro Crater", "Moonglade", "Badlands", "Blasted Lands", "Searing Gorge",
                  "Temple of Atal'Hakkar", "Dire Maul", "Scholomance", "Stratholme" },
        [425] = { "Deadwind Pass", "Burning Steppes", "Eastern Plaguelands", "Winterspring", "Silithus" },
    }
    for need, zones in pairs(groups) do
        for _, z in ipairs(zones) do Data.ZONE_REQ[z] = need end
    end
end
Data.SUBZONE_REQ = {
    ["Stranglethorn Vale"] = { ["Jaguero Isle"] = 300 },
    ["Feralas"] = { ["Jademir Lake"] = 425 },
    ["Azshara"] = { ["Hetaera's Clutch"] = 425, ["Bay of Storms"] = 425, ["Scalebeard's Cave"] = 425 },
}


-- Lures, best first; matched by item ID so it works on any client language.
Data.LURES = {
    { id = 6533, name = "Aquadynamic Fish Attractor", min = 100 },
    { id = 6532, name = "Bright Baubles",             min = 100 },
    { id = 7307, name = "Flesh Eating Worm",          min = 100 },
    { id = 6530, name = "Nightcrawlers",              min = 50 },
    { id = 6811, name = "Aquadynamic Fish Lens",      min = 50 },
    { id = 6529, name = "Shiny Bauble",               min = 1 },
}

-- Foods, best first; matched by item name (English client).
Data.FOODS = { "Filet of Redgill", "Rockscale Cod" }
Data.WELL_FED = "Well Fed"
Data.EATING = "Food"   -- the buff you have while sitting and eating (English client)

Data.RANKS = {
    { 75, "Apprentice" }, { 150, "Journeyman" }, { 225, "Expert" }, { 300, "Artisan" },
    { 375, "Master" }, { 450, "Grand Master" }, { 525, "Illustrious" }, { 600, "Zen Master" },
}

-- Spell names are translated by the game client, so never hardcode "Fishing":
-- ask the client for the name of the Fishing spell (id 7620) instead.
Data.FISHING_SPELL_IDS = { 7620, 7731, 7732, 18248, 33095, 51294 }
Data.FISHING_SPELL_SET = {}
for _, id in ipairs(Data.FISHING_SPELL_IDS) do Data.FISHING_SPELL_SET[id] = true end
