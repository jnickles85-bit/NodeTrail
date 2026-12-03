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
--           Blindweed).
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
--
-- ITEM KEYS: materials are keyed by item NAME in v1. The design (§2.1)
-- anchors on item IDs, but its own example IDs are marked "illustrative
-- until verified in-client" — an unverified ID is invented data, so v1
-- matches loot and reagents by the name the client itself reports, and
-- IDs can be pinned in-client later without changing behaviour.
--
-- FARMING-AREA COORDINATES: no source consulted publishes coordinates
-- that can be transcribed with confidence, so every `areas` entry below
-- ships with x/y = nil: the label and its beasts are the sourced answer,
-- and the map pin (§7.3) activates from the player's own recorded spots
-- until coordinates are measured in-client. Nothing here invents a dot.
--
-- COVERAGE (stated honestly, per §2.2): the leveling set — herbs and ores
-- of the leveling zones with sourced zone lists, all six cloth tiers, and
-- the full leather ladder. Herbs whose published zone data is only a
-- generic "mid/high level zones" (Wild Steelbloom, Kingsblood, Liferoot,
-- Fadeleaf, Goldthorn, Khadgar's Whisker, Stranglekelp, Sungrass, Ghost
-- Mushroom, Golden Sansam, Dreamfoil) are NOT in this set yet: they join
-- when a source names their zones.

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
  { name = "Bruiseweed", kind = "herb", skill = 100, zones = {
    "Stonetalon Mountains", "The Barrens", "Westfall" } }, -- [KEL]
  { name = "Grave Moss", kind = "herb", skill = 120, zones = {
    "Duskwood", "Wetlands", "Hillsbrad Foothills", "Arathi Highlands" } }, -- [WOWP]
  { name = "Wintersbite", kind = "herb", skill = 195, zones = {
    "Alterac Mountains" } }, -- [VWWH]
  { name = "Firebloom", kind = "herb", skill = 205, zones = {
    "Badlands", "Tanaris", "Searing Gorge", "Blasted Lands" } }, -- [VWWH]
  { name = "Purple Lotus", kind = "herb", skill = 210, zones = {
    "Felwood" } }, -- [WOWP]
  { name = "Arthas' Tears", kind = "herb", skill = 220, zones = {
    "Western Plaguelands", "Eastern Plaguelands", "Felwood" } }, -- [VWWH]
  { name = "Blindweed", kind = "herb", skill = 235, zones = {
    "Swamp of Sorrows" } }, -- [VWWH]
  { name = "Gromsblood", kind = "herb", skill = 250, zones = {
    "Felwood", "Blasted Lands", "Desolace", "Ashenvale" } }, -- [VWWH]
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
      -- The design's own worked example (§2.1): the label is the answer;
      -- coordinates are measured in-client, never transcribed (see header).
      { zone = "Westfall", label = "Defias camps" },
    } },
  { name = "Wool Cloth", kind = "cloth", band = { 16, 30 }, zones = {
    "Redridge Mountains", "Stonetalon Mountains", "Ashenvale" } }, -- [WH-C][WGF]
  { name = "Silk Cloth", kind = "cloth", band = { 28, 40 }, zones = {
    "Desolace", "Thousand Needles", "Stranglethorn Vale" } }, -- [WH-C][WGF]
  { name = "Mageweave Cloth", kind = "cloth", band = { 38, 50 }, zones = {
    "Felwood", "Tanaris", "Feralas" } }, -- [WH-C][WGF]
  { name = "Runecloth", kind = "cloth", band = { 50, 60 }, zones = {
    "Eastern Plaguelands", "Western Plaguelands", "Blasted Lands" } }, -- [WH-C][WGF]
  -- Felcloth: the tier and its demon band are sourced [WH-C]; no consulted
  -- source names its zones with confidence, so the floor is honestly empty
  -- (§2.2) — the lookup shows the gap line and memory still records it.
  { name = "Felcloth", kind = "cloth", band = { 50, 60 }, zones = {} },

  -- ── Leather (farmed drops: areas with the beasts, per the Dec 2 ruling)
  { name = "Ruined Leather Scraps", kind = "leather", zones = {
    "Mulgore", "Durotar", "Elwynn Forest", "Dun Morogh" } }, -- [WGF]
  { name = "Light Leather", kind = "leather", zones = {
    "The Barrens", "Darkshore", "Loch Modan", "Elwynn Forest", "Mulgore" }, areas = { -- [WGF][WH-L]
      { zone = "The Barrens", label = "Raptors, Plainstriders, Zhevras", beasts = { "Raptors", "Plainstriders", "Zhevras" } },
      { zone = "Darkshore", label = "Bears, Foreststriders", beasts = { "Bears", "Foreststriders" } },
      { zone = "Loch Modan", label = "Boars, Bears, Crocolisks", beasts = { "Boars", "Bears", "Crocolisks" } },
    } },
  { name = "Light Hide", kind = "leather", zones = {
    "The Barrens", "Darkshore", "Ashenvale" }, areas = { -- [WGF]
      { zone = "The Barrens", label = "Raptors, Plainstriders, Zhevras", beasts = { "Raptors", "Plainstriders", "Zhevras" } },
      { zone = "Darkshore", label = "Bears, Foreststriders", beasts = { "Bears", "Foreststriders" } },
    } },
  { name = "Medium Leather", kind = "leather", zones = {
    "The Barrens", "Ashenvale", "Thousand Needles", "Wetlands" }, areas = { -- [WGF]
      { zone = "Wetlands", label = "Crocolisks, Raptors", beasts = { "Crocolisks", "Raptors" } }, -- [GCY]
      { zone = "Thousand Needles", label = "Tortoises", beasts = { "Tortoises" } }, -- [WGF]
    } },
  { name = "Medium Hide", kind = "leather", zones = {
    "The Barrens", "Ashenvale", "Thousand Needles" } }, -- [WGF]
  { name = "Heavy Leather", kind = "leather", zones = {
    "Dustwallow Marsh", "Stranglethorn Vale", "Tanaris", "Desolace" }, areas = { -- [WGF]
      { zone = "Desolace", label = "Hyenas, Scorpids, Basilisks", beasts = { "Hyenas", "Scorpids", "Basilisks" } }, -- [GCY]
      { zone = "Stranglethorn Vale", label = "Beasts around Nesingwary's camp" }, -- [GCY]
    } },
  { name = "Heavy Hide", kind = "leather", zones = {
    "Dustwallow Marsh", "Stranglethorn Vale", "Tanaris" } }, -- [WGF]
  { name = "Thick Leather", kind = "leather", zones = {
    "Dustwallow Marsh", "Tanaris", "Feralas", "Azshara" }, areas = { -- [WGF]
      { zone = "Tanaris", label = "Scorpids, Basilisks, Hyenas", beasts = { "Scorpids", "Basilisks", "Hyenas" } }, -- [GCY]
      { zone = "Feralas", label = "Bears, Wolves, Hippogryphs", beasts = { "Bears", "Wolves", "Hippogryphs" } }, -- [GCY]
    } },
  { name = "Thick Hide", kind = "leather", zones = {
    "Tanaris", "Azshara", "Feralas" } }, -- [WGF]
  { name = "Rugged Leather", kind = "leather", zones = {
    "Azshara", "Eastern Plaguelands", "Winterspring" }, areas = { -- [WGF]
      { zone = "Eastern Plaguelands", label = "Plaguehounds, Plaguebats", beasts = { "Plaguehounds", "Plaguebats" } }, -- [GCY]
      { zone = "Winterspring", label = "Bears, Chimerae", beasts = { "Bears", "Chimerae" } }, -- [GCY]
    } },
  { name = "Rugged Hide", kind = "leather", zones = {
    "Winterspring", "Eastern Plaguelands", "Azshara" } }, -- [WGF]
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
