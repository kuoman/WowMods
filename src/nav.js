// Shared site navigation. Add a page here once and every page gets the link.
(function () {
  var PAGES = [
    ["main.html", "Home"],
    ["HordeLevelingZones.html", "Horde Leveling Zones"],
    ["EngineeringLeveling.html", "Pragmatic Hunter Engineering Leveling"],
    ["TailoringLeveling.html", "Horde Tailoring 1-300"],
    ["ArtisanTrainers.html", "Horde Artisan Trainers"],
    ["HunterFastPets.html", "Hunter Fast Pets"],
    ["WeaponTrainers.html", "Horde Weapon Trainers"]
  ];
  var here = location.pathname.split("/").pop() || "main.html";
  var links = PAGES.map(function (p) {
    return '<a href="' + p[0] + '"' + (p[0] === here ? ' aria-current="page"' : '') + '>' + p[1] + '</a>';
  }).join("\n    ");
  var el = document.getElementById("site-nav");
  if (el) el.innerHTML = '<nav aria-label="Site">\n    <span class="brand">WoW Forever Guides</span>\n    ' + links + '\n  </nav>';
})();
