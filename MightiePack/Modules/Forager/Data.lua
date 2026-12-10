-- MightiePack / Forager — the shipped floor (design §2).
--
-- Zone-level knowledge that works on day one for a brand-new player. Plain
-- data in one place, so growing coverage is a data-only change: adding a
-- material or a zone never touches logic.
--
-- THE SOURCING RULE (design §2.2, the pack's Touchstone doctrine): nothing
-- invented ships. Every zone list, farming area and leather band below
-- carries a named published source, recorded here. Data that has not been
-- sourced does not ship as an answer — a material with no sourced floor
-- still appears in the lookup with the honest-gap line, and the memory
-- layer still records it (Felcloth is the shipped example).
--
-- Sources used for this starter set (consulted Dec 2, 2026):
--   [VWWH]  Vanilla WoW Wiki, "Herb" — per-node skill thresholds and the
--           zones it names outright (Wintersbite, Firebloom, Arthas'
--           Tears, Gromsblood, Plaguebloom, Icecap, Black Lotus,
--           Blindweed). Its "Wool Cloth" article names the Blackrock
--           clan's Redridge camps as a wool farm (the pin itself is
--           [KEL]'s).
--   [WG]    wow-guides.com, "WoW Classic Herbalism Leveling Guide" —
--           spawn-count-backed zone lists per skill band (13,004 recorded
--           spawns) for the early herbs the wiki only calls "low level
--           zones"; per-zone "mostly" breakdowns name the herbs.
--   [KEL]   keldurn.com, Classic herbalism / mining guides — spawn-count
--           tables (Bruiseweed, Gold Ore zones).
--   [WOWP]  Wowpedia, "Herb" — the zone specifics its table names for
--           Grave Moss and Purple Lotus / Mountain Silversage.
--   [WPRO]  wow-pro.com, "Mining Guide 1-300 (WoW Classic)" — the
--           at-a-glance vein table: skill per vein and where to find it.
--   [WH-S]  Wowhead, "Classic Skinning Guide" — the leather band table
--           (primary source for band edges).
--   [CF]    classicwowforever.com, skinning reference — corroborates the
--           bands; hides paired per tier.
--   [WGF]   wowgoldfarms.com, "Where to Farm Leather in WoW Forever" —
--           per-tier best zones and the beasts in them; also the cloth
--           tier top zones (with [WH-C] below).
--   [WH-C]  Wowhead, "Classic Cloth Farming Guide" — cloth tier level
--           bands (humanoid levels that drop each tier).
--   [WH-L]  Wowhead, "Best Leather Farming and Leveling 1-300 Routes" —
--           corroborating zones/beasts per leather tier (Loch Modan).
--   [GCY]   gamingcy.com, "WoW Classic Skinning Guide" — per-bracket best
--           zones with the beasts in them (Wetlands, Desolace, Tanaris,
--           Feralas, Eastern Plaguelands, Winterspring).
--   [WMAP]  Wowpedia, "UiMapID" — the Classic (1.13.2) uiMapID rows for
--           the two continents, cross-checked against AzerDex's WoW
--           Forever atlas (azerdex.com/zones), which publishes the
--           Forever client's own map list: the two agree on every zone
--           both name. Feeds D.ZoneMapIDs at the foot of this file.
--   [WT]    Warcraft Tavern, "WoW Classic Cloth Farming Guide" — per-tier
--           camps with the coordinates stated in the guide text (Wool in
--           Stonetalon/Ashenvale, Silk, Mageweave).
--   [BT]    ByteTavern's WoW Forever farming guides (the Linen, Runecloth
--           and leather pages) — camp tables that state each camp's zone
--           coordinates outright, Forever-frame.
--   [WC]    wowcamp.fun, "WoW Forever leather farming" — per-tier camps
--           with the coordinates stated in the guide text.
--   [WM]    WarcraftMaps, WoW Forever material and zone pages — the
--           "best stop" per zone for a material, computed from Classic
--           spawn positions on Forever's terrain; coordinates stated as
--           zone map percent on the page.
--   [WF]    wow-farming.info, Classic skinning maps — per-material farm
--           areas with the marker coordinates stated in the page text
--           (corroborates [WM] on Stonemaul Ruins).
--   [AG]    almostgaming.com, "AoE Leather Farming Guide" — camp table
--           with stated locations; consulted for the Barrens Light
--           Leather disagreement recorded below, not shipped.
--   [WP-H]  wow-professions.com, "WoW Classic Herbalism Leveling Guide
--           1-300" & per-herb farming pages (consulted Dec 10, 2026) —
--           skill thresholds and primary zones for mid/high Classic herbs
--           (Stranglekelp through Dreamfoil, including Ghost Mushroom caves).
--   [WT-H]  Warcraft Tavern / Wowisclassic Classic Herbalism guides
--           (consulted Dec 10, 2026) — corroborating zones for mid/high herbs.
--   [MGG]   method.gg, Classic Herbalism guide (consulted Dec 10, 2026) —
--           corroborates Ghost Mushroom open-world cave zones (The Hinterlands
--           and Un'Goro Crater).
--   [WT-F]  Warcraft Tavern, "WoW Classic Fishing Guide" & per-fish farming
--           guides (consulted Dec 10, 2026) — skill thresholds, zones,
--           pools, and day/night or seasonal windows for the Fishing starter
--           set (Deviate Fish, Oily Blackmouth, Firefin Snapper, Sagefish,
--           Stonescale Eel, Glossy Mightfish, Nightfin Snapper, Sunscale
--           Salmon, Summer Bass, Winter Squid).
--
-- ITEM KEYS: materials are keyed by item NAME in v1. The design (§2.1)
-- anchors on item IDs, but its own example IDs are marked "illustrative
-- until verified in-client" — an unverified ID is invented data, so v1
-- matches loot and reagents by the name the client itself reports, and
-- IDs can be pinned in-client later without changing behaviour.
--
-- FARMING-AREA COORDINATES (the Dec 2 pin sourcing pass): an `areas`
-- entry carries x/y ONLY where a named source states the coordinates
-- for that camp in its own text — [WT], [BT], [WC], [WM], [WF] and
-- [KEL] above. Coordinates are transcribed at the source's own
-- precision (percent ÷ 100); none is eyeballed off a map image, none
-- estimated, none carried in from another zone or game version.
-- Entries without x/y keep the v1 behaviour: the label is the answer
-- and the pin (§7.3) activates from the player's own recorded spots.
-- Coverage is partial on purpose: 45 of the 54 cloth/leather
-- material-zone pairs carry a pin; the gaps (Ruined Leather Scraps
-- everywhere, Light Leather in Mulgore, Light Hide in Ashenvale,
-- Rugged in Azshara, Runecloth in the Blasted Lands) are pairs no
-- consulted source states coordinates for.
--
-- Where sources disagreed, the Forever-specific source won and the
-- disagreement is recorded, not silently resolved: the Barrens Light
-- Leather camp is [WC]'s Crossroads spot (52, 28) over [WF]'s Camp
-- Taurajo (48, 62) and almostgaming's Sludge Fen (53, 30); Linen's
-- Loch Modan pin is [BT]'s Stonesplinter Valley (33, 79) over [WT]'s
-- western-hills pair (28, 56)/(31, 71), and its Barrens pin is [BT]'s
-- Thorn Hill (57, 26) over [WT]'s Kolkar camp (43, 24); Medium
-- Leather's Wetlands pin is [WM]'s Raptor Ridge (68.7, 31.3), with
-- [WC]'s Razormaw hills (63, 31) naming the same raptor ground;
-- Thick Leather's Tanaris pin is [WC]'s basilisk camp (43, 60) over
-- [WM]'s Gadgetzan stop (47.1, 28.2), while in Feralas the two agree
-- ((72, 44) [WC] ≈ (70.5, 44.9) [WM], east of Camp Mojache).
-- Hide pins ride on the paired leather's camp: a hide skins off the
-- same beasts as its leather ([WH-S]; [WGF] says it outright for
-- Light Hide), so a hide entry repeats its leather's sourced camp.
--
-- COVERAGE (stated honestly, per §2.2): the full Classic 1–300 open-world
-- herb ladder (all 28 herbs), all 8 leveling/endgame ores, all six cloth
-- tiers, the full leather ladder, and a sourced 11-fish Classic Fishing
-- starter set covering Alchemy oils, high-demand buff food, and seasonal/
-- time-of-day catches. Herbs and ores carry no floor pins (Fork 6: nodes
-- are findable in game); every zone listed below exists in D.ZoneMapIDs.

local _, pkg = ...

local D = {}
pkg.ForagerData = D

-- One entry per material, in the order the lookup lists them (grouped by
-- kind by the lookup itself). `skill` is the gathering skill the node
-- asks for (herbs/ore); `band` is the mob-level range that drops the
-- material (cloth). `areas` exists only for cloth and leather (§2.1):
-- farmed drops get a farming area; nodes do not.
D.Materials = {
  -- ── Herbs ────────────────────────────────────────────────────────────
  { name = "Peacebloom", kind = "herb", skill = 1, zones = {
    "Elwynn Forest", "Dun Morogh", "Teldrassil", "Durotar", "Mulgore", "Tirisfal Glades" } }, -- [WG]
  { name = "Silverleaf", kind = "herb", skill = 1, zones = {
    "Elwynn Forest", "Dun Morogh", "Teldrassil", "Durotar", "Mulgore", "Tirisfal Glades" } }, -- [WG]
  { name = "Earthroot", kind = "herb", skill = 15, zones = {
    "Elwynn Forest", "Dun Morogh", "Teldrassil", "Durotar", "Mulgore", "Tirisfal Glades" } }, -- [WG]
  { name = "Mageroyal", kind = "herb", skill = 50, zones = {
    "The Barrens", "Silverpine Forest", "Loch Modan", "Darkshore", "Westfall" } }, -- [WG][KEL]
  { name = "Briarthorn", kind = "herb", skill = 70, zones = {
    "The Barrens", "Silverpine Forest", "Westfall", "Wetlands", "Loch Modan", "Darkshore" } }, -- [WG][KEL]
  { name = "Stranglekelp", kind = "herb", skill = 85,
    note = "Underwater along coastlines, rivers & lakes", zones = {
    "Stranglethorn Vale", "Wetlands", "Ashenvale", "Hillsbrad Foothills", "Darkshore", "Westfall" } }, -- [WP-H][WT-H]
  { name = "Bruiseweed", kind = "herb", skill = 100, zones = {
    "Stonetalon Mountains", "The Barrens", "Westfall" } }, -- [KEL]
  { name = "Wild Steelbloom", kind = "herb", skill = 115, zones = {
    "Stranglethorn Vale", "Arathi Highlands", "Hillsbrad Foothills", "Stonetalon Mountains", "The Barrens" } }, -- [WP-H][WT-H]
  { name = "Grave Moss", kind = "herb", skill = 120, zones = {
    "Duskwood", "Wetlands", "Hillsbrad Foothills", "Arathi Highlands" } }, -- [WOWP]
  { name = "Kingsblood", kind = "herb", skill = 125, zones = {
    "Stranglethorn Vale", "Hillsbrad Foothills", "Arathi Highlands", "Wetlands", "Ashenvale", "Duskwood" } }, -- [WP-H][WT-H]
  { name = "Liferoot", kind = "herb", skill = 150, zones = {
    "Swamp of Sorrows", "Stranglethorn Vale", "The Hinterlands", "Duskwood", "Wetlands" } }, -- [WP-H][WT-H]
  { name = "Fadeleaf", kind = "herb", skill = 160, zones = {
    "Swamp of Sorrows", "Stranglethorn Vale", "Arathi Highlands", "Desolace" } }, -- [WP-H][WT-H]
  { name = "Goldthorn", kind = "herb", skill = 170, zones = {
    "Arathi Highlands", "Stranglethorn Vale", "Swamp of Sorrows", "The Hinterlands" } }, -- [WP-H][WT-H]
  { name = "Khadgar's Whisker", kind = "herb", skill = 185, zones = {
    "The Hinterlands", "Stranglethorn Vale", "Arathi Highlands", "Swamp of Sorrows", "Badlands", "Feralas" } }, -- [WP-H][WT-H]
  { name = "Wintersbite", kind = "herb", skill = 195, zones = {
    "Alterac Mountains" } }, -- [VWWH]
  { name = "Firebloom", kind = "herb", skill = 205, zones = {
    "Badlands", "Tanaris", "Searing Gorge", "Blasted Lands" } }, -- [VWWH]
  { name = "Purple Lotus", kind = "herb", skill = 210, zones = {
    "Felwood" } }, -- [WOWP]
  { name = "Arthas' Tears", kind = "herb", skill = 220, zones = {
    "Western Plaguelands", "Eastern Plaguelands", "Felwood" } }, -- [VWWH]
  { name = "Sungrass", kind = "herb", skill = 230, zones = {
    "The Hinterlands", "Feralas", "Eastern Plaguelands", "Un'Goro Crater", "Burning Steppes", "Azshara" } }, -- [WP-H][WT-H]
  { name = "Blindweed", kind = "herb", skill = 235, zones = {
    "Swamp of Sorrows" } }, -- [VWWH]
  { name = "Ghost Mushroom", kind = "herb", skill = 245,
    note = "Caves only (e.g. Skulk Rock, Jintha'Alor, Fungal Rock)", zones = {
    "The Hinterlands", "Un'Goro Crater" } }, -- [WP-H][MGG]
  { name = "Gromsblood", kind = "herb", skill = 250, zones = {
    "Felwood", "Blasted Lands", "Desolace", "Ashenvale" } }, -- [VWWH]
  { name = "Golden Sansam", kind = "herb", skill = 260, zones = {
    "Azshara", "Un'Goro Crater", "Felwood", "Feralas", "Eastern Plaguelands", "Silithus" } }, -- [WP-H][BT]
  { name = "Dreamfoil", kind = "herb", skill = 270, zones = {
    "Un'Goro Crater", "Eastern Plaguelands", "Azshara", "Felwood", "Burning Steppes", "Silithus" } }, -- [WP-H][WT-H]
  { name = "Mountain Silversage", kind = "herb", skill = 280, zones = {
    "Winterspring", "Un'Goro Crater", "Blasted Lands", "Silithus" } }, -- [WOWP]
  { name = "Plaguebloom", kind = "herb", skill = 285, zones = {
    "Eastern Plaguelands", "Western Plaguelands", "Felwood" } }, -- [VWWH]
  { name = "Icecap", kind = "herb", skill = 290, zones = {
    "Winterspring" } }, -- [VWWH]
  { name = "Black Lotus", kind = "herb", skill = 300, zones = {
    "Winterspring", "Eastern Plaguelands", "Burning Steppes", "Silithus" } }, -- [VWWH]

  -- ── Ore ──────────────────────────────────────────────────────────────
  { name = "Copper Ore", kind = "ore", skill = 1, zones = {
    "Elwynn Forest", "Dun Morogh", "Durotar", "Mulgore", "Tirisfal Glades",
    "Darkshore", "Westfall", "Loch Modan", "The Barrens" } }, -- [WPRO]
  { name = "Tin Ore", kind = "ore", skill = 65, zones = {
    "Redridge Mountains", "Loch Modan", "Hillsbrad Foothills", "Ashenvale",
    "The Barrens", "Stonetalon Mountains", "Wetlands" } }, -- [WPRO]
  { name = "Silver Ore", kind = "ore", skill = 75, zones = {
    "Arathi Highlands", "Thousand Needles", "Desolace", "Hillsbrad Foothills", "The Barrens" } }, -- [WPRO]
  { name = "Iron Ore", kind = "ore", skill = 125, zones = {
    "Arathi Highlands", "Desolace", "Stranglethorn Vale", "Thousand Needles",
    "Alterac Mountains", "Badlands" } }, -- [WPRO]
  { name = "Gold Ore", kind = "ore", skill = 155, zones = {
    "Desolace", "Stranglethorn Vale", "Arathi Highlands" } }, -- [KEL]
  { name = "Mithril Ore", kind = "ore", skill = 175, zones = {
    "The Hinterlands", "Azshara", "Tanaris", "Searing Gorge", "Badlands",
    "Felwood", "Feralas", "Blasted Lands" } }, -- [WPRO]
  { name = "Truesilver Ore", kind = "ore", skill = 230, zones = {
    "The Hinterlands", "Winterspring", "Azshara", "Felwood" } }, -- [WPRO]
  { name = "Thorium Ore", kind = "ore", skill = 245, zones = {
    "Un'Goro Crater", "Silithus", "Burning Steppes", "Felwood",
    "Blasted Lands", "Western Plaguelands" } }, -- [WPRO]

  -- ── Cloth (farmed drops: areas allowed) ──────────────────────────────
  { name = "Linen Cloth", kind = "cloth", band = { 5, 20 }, zones = {
    "Loch Modan", "Westfall", "The Barrens" }, areas = { -- [WH-C][WGF]
      -- The design's own worked example (§2.1). The Westfall camp now
      -- carries [BT]'s stated coordinates for the Jangolode Mine camp
      -- (its best Alliance linen camp); see the header's pin rule.
      { zone = "Westfall", label = "Defias camps at Jangolode Mine", x = 0.47, y = 0.19 }, -- [BT]
      { zone = "Loch Modan", label = "Stonesplinter Valley", x = 0.33, y = 0.79 }, -- [BT]
      { zone = "The Barrens", label = "Thorn Hill", x = 0.57, y = 0.26 }, -- [BT]
    } },
  { name = "Wool Cloth", kind = "cloth", band = { 16, 30 }, zones = {
    "Redridge Mountains", "Stonetalon Mountains", "Ashenvale" }, areas = { -- [WH-C][WGF]
      -- Redridge: the Blackrock clan is the wool answer [VWWH]; the pin
      -- is [KEL]'s Blackrock Gladiator spawn centre ("most of them
      -- around 68.2, 54.9"), the camp's wool mob.
      { zone = "Redridge Mountains", label = "Blackrock orc camps", x = 0.682, y = 0.549 }, -- [KEL]
      { zone = "Stonetalon Mountains", label = "Charred Vale", x = 0.37, y = 0.67 }, -- [WT]
      { zone = "Ashenvale", label = "Thistlefur furbolgs", x = 0.31, y = 0.46 }, -- [WT]
    } },
  { name = "Silk Cloth", kind = "cloth", band = { 28, 40 }, zones = {
    "Desolace", "Thousand Needles", "Stranglethorn Vale" }, areas = { -- [WH-C][WGF]
      { zone = "Desolace", label = "Burning Blade camp", x = 0.57, y = 0.31 }, -- [WT]
      { zone = "Thousand Needles", label = "Galak centaur camps", x = 0.19, y = 0.22 }, -- [WT]
      { zone = "Stranglethorn Vale", label = "Bloodscalp ruins", x = 0.29, y = 0.20 }, -- [WT]
    } },
  { name = "Mageweave Cloth", kind = "cloth", band = { 38, 50 }, zones = {
    "Felwood", "Tanaris", "Feralas" }, areas = { -- [WH-C][WGF]
      { zone = "Felwood", label = "Deadwood Village", x = 0.49, y = 0.89 }, -- [WT]
      { zone = "Tanaris", label = "Dunemaul Compound", x = 0.43, y = 0.56 }, -- [WT]
      { zone = "Feralas", label = "Grimtotem camps", x = 0.70, y = 0.41 }, -- [WT]
    } },
  { name = "Runecloth", kind = "cloth", band = { 50, 60 }, zones = {
    "Eastern Plaguelands", "Western Plaguelands", "Blasted Lands" }, areas = { -- [WH-C][WGF]
      { zone = "Eastern Plaguelands", label = "Zul'Mashar", x = 0.61, y = 0.12 }, -- [BT]
      { zone = "Western Plaguelands", label = "Gahrron's Withering", x = 0.63, y = 0.58 }, -- [BT]
      -- Blasted Lands: [WT] names Dreadmaul Hold but states no
      -- coordinates for it, so this area stays unmarked on purpose.
      { zone = "Blasted Lands", label = "Dreadmaul Hold" }, -- [WT]
    } },
  -- Felcloth: the tier and its demon band are sourced [WH-C]; no consulted
  -- source names its zones with confidence, so the floor is honestly empty
  -- (§2.2) — the lookup shows the gap line and memory still records it.
  { name = "Felcloth", kind = "cloth", band = { 50, 60 }, zones = {} },

  -- ── Leather (farmed drops: areas with the beasts, per the Dec 2 ruling)
  { name = "Ruined Leather Scraps", kind = "leather", zones = {
    "Mulgore", "Durotar", "Elwynn Forest", "Dun Morogh" } }, -- [WGF]
  { name = "Light Leather", kind = "leather", zones = {
    "The Barrens", "Darkshore", "Loch Modan", "Elwynn Forest", "Mulgore" }, areas = { -- [WGF][WH-L]
      { zone = "The Barrens", label = "Raptors, Plainstriders, Zhevras", beasts = { "Raptors", "Plainstriders", "Zhevras" }, x = 0.52, y = 0.28 }, -- [WC]
      { zone = "Darkshore", label = "Bears, Foreststriders", beasts = { "Bears", "Foreststriders" }, x = 0.46, y = 0.40 }, -- [WC]
      { zone = "Loch Modan", label = "Boars, Bears, Crocolisks", beasts = { "Boars", "Bears", "Crocolisks" }, x = 0.61, y = 0.53 }, -- [WC]
      { zone = "Elwynn Forest", label = "Tower of Azora", x = 0.604, y = 0.713 }, -- [WM]
    } },
  { name = "Light Hide", kind = "leather", zones = {
    "The Barrens", "Darkshore", "Ashenvale" }, areas = { -- [WGF]
      -- The hide pins repeat the paired leather's camps (see header):
      -- the same beasts, the same stated coordinates.
      { zone = "The Barrens", label = "Raptors, Plainstriders, Zhevras", beasts = { "Raptors", "Plainstriders", "Zhevras" }, x = 0.52, y = 0.28 }, -- [WC]
      { zone = "Darkshore", label = "Bears, Foreststriders", beasts = { "Bears", "Foreststriders" }, x = 0.46, y = 0.40 }, -- [WC]
    } },
  { name = "Medium Leather", kind = "leather", zones = {
    "The Barrens", "Ashenvale", "Thousand Needles", "Wetlands" }, areas = { -- [WGF]
      { zone = "Wetlands", label = "Crocolisks, Raptors", beasts = { "Crocolisks", "Raptors" }, x = 0.687, y = 0.313 }, -- [GCY][WM]
      { zone = "Thousand Needles", label = "Tortoises", beasts = { "Tortoises" } }, -- [WGF]
      { zone = "Thousand Needles", label = "Hyenas, Cougars", beasts = { "Hyenas", "Cougars" }, x = 0.31, y = 0.36 }, -- [WC]
      { zone = "Ashenvale", label = "Stags, Wolves, Terrowulfs", beasts = { "Stags", "Wolves", "Terrowulfs" }, x = 0.62, y = 0.49 }, -- [WC]
      { zone = "The Barrens", label = "Stormhide, Hecklefang Stalkers", beasts = { "Stormhide", "Hecklefang Stalkers" }, x = 0.47, y = 0.77 }, -- [WC]
    } },
  { name = "Medium Hide", kind = "leather", zones = {
    "The Barrens", "Ashenvale", "Thousand Needles" }, areas = { -- [WGF]
      -- The paired leather's camps, repeated for the hide (see header).
      { zone = "The Barrens", label = "Stormhide, Hecklefang Stalkers", beasts = { "Stormhide", "Hecklefang Stalkers" }, x = 0.47, y = 0.77 }, -- [WC]
      { zone = "Ashenvale", label = "Stags, Wolves, Terrowulfs", beasts = { "Stags", "Wolves", "Terrowulfs" }, x = 0.62, y = 0.49 }, -- [WC]
      { zone = "Thousand Needles", label = "Hyenas, Cougars", beasts = { "Hyenas", "Cougars" }, x = 0.31, y = 0.36 }, -- [WC]
    } },
  { name = "Heavy Leather", kind = "leather", zones = {
    "Dustwallow Marsh", "Stranglethorn Vale", "Tanaris", "Desolace" }, areas = { -- [WGF]
      { zone = "Desolace", label = "Hyenas, Scorpids, Basilisks", beasts = { "Hyenas", "Scorpids", "Basilisks" } }, -- [GCY]
      { zone = "Stranglethorn Vale", label = "Beasts around Nesingwary's camp" }, -- [GCY]
      { zone = "Dustwallow Marsh", label = "Bloodfen Raptors, Drywallow Crocolisks", beasts = { "Bloodfen Raptors", "Drywallow Crocolisks" }, x = 0.42, y = 0.60 }, -- [WC]
      { zone = "Stranglethorn Vale", label = "Panthers, Tigresses", beasts = { "Panthers", "Tigresses" }, x = 0.40, y = 0.33 }, -- [WC]
      { zone = "Desolace", label = "Kodo Graveyard", beasts = { "Kodos", "Basilisks" }, x = 0.55, y = 0.52 }, -- [WC]
      -- Tanaris: [WC]'s western camp, whose Glasshide and Blisterpaw
      -- beasts [WGF]'s table shows yielding Heavy at this level.
      { zone = "Tanaris", label = "Basilisks, Hyenas", beasts = { "Glasshide Basilisks", "Blisterpaw Hyenas" }, x = 0.43, y = 0.60 }, -- [WC][WGF]
    } },
  { name = "Heavy Hide", kind = "leather", zones = {
    "Dustwallow Marsh", "Stranglethorn Vale", "Tanaris" }, areas = { -- [WGF]
      -- The paired leather's camps, repeated for the hide (see header).
      { zone = "Dustwallow Marsh", label = "Bloodfen Raptors, Drywallow Crocolisks", beasts = { "Bloodfen Raptors", "Drywallow Crocolisks" }, x = 0.42, y = 0.60 }, -- [WC]
      { zone = "Stranglethorn Vale", label = "Panthers, Tigresses", beasts = { "Panthers", "Tigresses" }, x = 0.40, y = 0.33 }, -- [WC]
      { zone = "Tanaris", label = "Basilisks, Hyenas", beasts = { "Glasshide Basilisks", "Blisterpaw Hyenas" }, x = 0.43, y = 0.60 }, -- [WC][WGF]
    } },
  { name = "Thick Leather", kind = "leather", zones = {
    "Dustwallow Marsh", "Tanaris", "Feralas", "Azshara" }, areas = { -- [WGF]
      { zone = "Tanaris", label = "Scorpids, Basilisks, Hyenas", beasts = { "Scorpids", "Basilisks", "Hyenas" }, x = 0.43, y = 0.60 }, -- [GCY][WC]
      { zone = "Feralas", label = "Bears, Wolves, Hippogryphs", beasts = { "Bears", "Wolves", "Hippogryphs" }, x = 0.72, y = 0.44 }, -- [GCY][WC]
      { zone = "Dustwallow Marsh", label = "Stonemaul Ruins", beasts = { "Dragonkin" }, x = 0.447, y = 0.663 }, -- [WM][WF]
      { zone = "Azshara", label = "Lake Mennar", x = 0.429, y = 0.796 }, -- [WM]
    } },
  { name = "Thick Hide", kind = "leather", zones = {
    "Tanaris", "Azshara", "Feralas" }, areas = { -- [WGF]
      -- The paired leather's camps, repeated for the hide (see header).
      { zone = "Tanaris", label = "Scorpids, Basilisks, Hyenas", beasts = { "Scorpids", "Basilisks", "Hyenas" }, x = 0.43, y = 0.60 }, -- [WC]
      { zone = "Azshara", label = "Lake Mennar", x = 0.429, y = 0.796 }, -- [WM]
      { zone = "Feralas", label = "Bears, Wolves, Hippogryphs", beasts = { "Bears", "Wolves", "Hippogryphs" }, x = 0.72, y = 0.44 }, -- [WC]
    } },
  { name = "Rugged Leather", kind = "leather", zones = {
    "Azshara", "Eastern Plaguelands", "Winterspring" }, areas = { -- [WGF]
      { zone = "Eastern Plaguelands", label = "Plaguehounds, Plaguebats", beasts = { "Plaguehounds", "Plaguebats" }, x = 0.48, y = 0.40 }, -- [GCY][WC]
      { zone = "Winterspring", label = "Bears, Chimerae", beasts = { "Bears", "Chimerae" } }, -- [GCY]
      { zone = "Winterspring", label = "Frostsabers", beasts = { "Frostsabers", "Shardtooth Bears", "Chillwinds" }, x = 0.55, y = 0.25 }, -- [WC]
    } },
  { name = "Rugged Hide", kind = "leather", zones = {
    "Winterspring", "Eastern Plaguelands", "Azshara" }, areas = { -- [WGF]
      -- The paired leather's camps, repeated for the hide (see header).
      { zone = "Winterspring", label = "Frostsabers", beasts = { "Frostsabers", "Shardtooth Bears", "Chillwinds" }, x = 0.55, y = 0.25 }, -- [WC]
      { zone = "Eastern Plaguelands", label = "Plaguehounds, Plaguebats", beasts = { "Plaguehounds", "Plaguebats" }, x = 0.48, y = 0.40 }, -- [WC]
    } },

  -- ── Fishing (open to every character; exact looted item names) ───────
  { name = "Deviate Fish", kind = "fish", skill = 1,
    note = "Inland oasis pools around Wailing Caverns", zones = {
    "The Barrens" } }, -- [WT-F]
  { name = "Oily Blackmouth", kind = "fish", skill = 55,
    note = "Coastal waters & Oily Blackmouth Schools", zones = {
    "The Barrens", "Darkshore", "Wetlands", "Silverpine Forest", "Westfall",
    "Hillsbrad Foothills", "Stranglethorn Vale" } }, -- [WT-F][CF]
  { name = "Firefin Snapper", kind = "fish", skill = 55,
    note = "Coastal waters & Firefin Snapper Schools", zones = {
    "Wetlands", "Hillsbrad Foothills", "Stranglethorn Vale", "Ashenvale",
    "Desolace", "Dustwallow Marsh", "Tanaris" } }, -- [WT-F][CF]
  { name = "Raw Sagefish", kind = "fish", skill = 100,
    note = "Inland rivers & Sagefish Schools", zones = {
    "Hillsbrad Foothills", "Ashenvale", "Stonetalon Mountains", "Silverpine Forest" } }, -- [WM][WT-F]
  { name = "Raw Greater Sagefish", kind = "fish", skill = 205,
    note = "Inland rivers & Greater Sagefish Schools", zones = {
    "The Hinterlands", "Alterac Mountains", "Hillsbrad Foothills", "Arathi Highlands", "Desolace" } }, -- [WT-F]
  { name = "Stonescale Eel", kind = "fish", skill = 205,
    note = "Coastal waters, Stonescale Eel Schools & Wreckage", zones = {
    "Azshara", "Tanaris", "Stranglethorn Vale", "Feralas", "The Hinterlands" } }, -- [WT-F][CF]
  { name = "Raw Glossy Mightfish", kind = "fish", skill = 205,
    note = "High-level open coastal waters", zones = {
    "Feralas", "Azshara", "Tanaris", "The Hinterlands", "Stranglethorn Vale" } }, -- [WG][WT-F]
  { name = "Raw Nightfin Snapper", kind = "fish", skill = 205,
    note = "Nighttime only (6 PM–6 AM server time), inland freshwater", zones = {
    "Feralas", "The Hinterlands", "Azshara", "Eastern Plaguelands",
    "Western Plaguelands", "Un'Goro Crater" } }, -- [WT-F]
  { name = "Raw Sunscale Salmon", kind = "fish", skill = 205,
    note = "Daytime only (6 AM–6 PM server time), inland freshwater", zones = {
    "Feralas", "The Hinterlands", "Azshara", "Eastern Plaguelands", "Un'Goro Crater" } }, -- [WT-F]
  { name = "Raw Summer Bass", kind = "fish", skill = 205,
    note = "Spring/Summer only (Mar 21–Sep 21), coastal waters", zones = {
    "Azshara", "Tanaris", "Stranglethorn Vale", "Feralas",
    "The Hinterlands", "Swamp of Sorrows" } }, -- [WG][WT-F]
  { name = "Winter Squid", kind = "fish", skill = 225,
    note = "Fall/Winter only (Sep 23–Mar 19), coastal waters", zones = {
    "Azshara", "Tanaris", "Stranglethorn Vale", "Feralas", "The Hinterlands" } }, -- [WT-F][CF]
}

-- Name index, built once at load: the recorder and the reagent buttons
-- ask "is this one of ours?" by the name the client reports.
D.ByName = {}
for _, mat in ipairs(D.Materials) do
  D.ByName[mat.name] = mat
end

-- ── Leather bands (design §3.1) ────────────────────────────────────────
-- Beast level → leather tier (+ hide). Band edges are the UNION of the
-- named sources, because adjacent tiers genuinely overlap (a level-30
-- beast yields Medium and Heavy): [WH-S] gives Light 6–17 / Medium 16–35
-- / Heavy 25–45 / Thick 36–63 / Rugged 46–63 with hides paired per tier;
-- [CF]/[WGF] extend Light's top to 25 and start it at 1. The tooltip
-- reads the tier with the highest `min` at a level as the primary and any
-- other in-range tier as the secondary — never an average of sources.
-- Hide ranges: Light Hide 11–25, Thick Hide 40–60, Rugged Hide 46–63
-- [WH-S][WGF]; the paired hides share their leather's range [CF].
D.LeatherBands = {
  { min = 1,  max = 25, leather = "Light Leather",  hide = "Light Hide",  hideMin = 11, hideMax = 25 },
  { min = 16, max = 35, leather = "Medium Leather", hide = "Medium Hide", hideMin = 16, hideMax = 35 },
  { min = 25, max = 45, leather = "Heavy Leather",  hide = "Heavy Hide",  hideMin = 25, hideMax = 45 },
  { min = 36, max = 63, leather = "Thick Leather",  hide = "Thick Hide",  hideMin = 40, hideMax = 60 },
  { min = 46, max = 63, leather = "Rugged Leather", hide = "Rugged Hide", hideMin = 46, hideMax = 63 },
}

-- ── Zone maps: zone name → uiMapID [WMAP] ──────────────────────────────
-- What makes an answer panel's zone rows clickable: a click opens the
-- world map at the zone. The IDs are transcribed from Wowpedia's
-- UiMapID listing (the Classic 1.13.2 rows) and cross-checked against
-- AzerDex's WoW Forever atlas — the two agree on every zone both name,
-- and Elwynn Forest's 1429 is the ID this client's own map API reports
-- for the zone. The three Forever-new zones (Riverglades, Mount Hyjal,
-- Shen'dralas) rest on AzerDex alone, the only published Forever list.
--
-- A zone with no row here is NOT clickable, by the sourcing rule: the
-- tab renders it as plain text rather than guess an ID. Zephras Isle is
-- deliberately absent — AzerDex lists two different maps under that one
-- name, so no single ID can be honestly transcribed for it.
D.ZoneMapIDs = {
  ["Durotar"] = 1411, ["Mulgore"] = 1412, ["The Barrens"] = 1413,
  ["Alterac Mountains"] = 1416, ["Arathi Highlands"] = 1417,
  ["Badlands"] = 1418, ["Blasted Lands"] = 1419,
  ["Tirisfal Glades"] = 1420, ["Silverpine Forest"] = 1421,
  ["Western Plaguelands"] = 1422, ["Eastern Plaguelands"] = 1423,
  ["Hillsbrad Foothills"] = 1424, ["The Hinterlands"] = 1425,
  ["Dun Morogh"] = 1426, ["Searing Gorge"] = 1427,
  ["Burning Steppes"] = 1428, ["Elwynn Forest"] = 1429,
  ["Duskwood"] = 1431, ["Loch Modan"] = 1432,
  ["Redridge Mountains"] = 1433, ["Stranglethorn Vale"] = 1434,
  ["Swamp of Sorrows"] = 1435, ["Westfall"] = 1436, ["Wetlands"] = 1437,
  ["Teldrassil"] = 1438, ["Darkshore"] = 1439, ["Ashenvale"] = 1440,
  ["Thousand Needles"] = 1441, ["Stonetalon Mountains"] = 1442,
  ["Desolace"] = 1443, ["Feralas"] = 1444, ["Dustwallow Marsh"] = 1445,
  ["Tanaris"] = 1446, ["Azshara"] = 1447, ["Felwood"] = 1448,
  ["Un'Goro Crater"] = 1449, ["Silithus"] = 1451,
  ["Winterspring"] = 1452,
  ["Riverglades"] = 2548, ["Mount Hyjal"] = 2482, ["Shen'dralas"] = 2652,
}
