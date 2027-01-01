-- auction_upgrades_spec.lua — AuctionUpgrades Core Engine unit tests
-- (Modules/AuctionUpgrades/Core.lua).
--
-- Covers:
--   A. Load + SavedVariables defaults, setters, invalid-value guards & _corrupt preservation
--   B. Slot mapping, WeakSlotSet (excluding no_enchant-only), MatchesScope
--   C. ExtractRank (tier 2/1/0, fractional margin vs reason %), CompareUpgradeRows, FormatGainText
--   D. SelectSuffixBudget (worn ilvl - 12 filter, weak-slot/empty exemption, per-slot cap, round-robin)
--   E. AggregateSearchListings (grouping by itemLink, bid-only, 6-link cap, secret-link skip)
--   F. Spec override, ChestAdvisorDB isolation, BuildEvalContext (with & without OffSpec)
--   G. EvaluateItemLink (UPGRADE only; TRADE_OFF/NOT_UPGRADE/BLOCKED/UNKNOWN -> nil; combat & secret fail-closed)
--
--   P. Panel rows, tooltips, click-through
--   Q. Spec dropdown, scope, greens checkbox, AH close hook
--   R. Pack integration (TOC wiring, Pack Settings live toggle, /mp status, /mp ah)
--
-- Run from the repo root:  lua5.1 tests/auction_upgrades_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

C_Timer = {
  After = function(_, fn) if type(fn) == "function" then fn() end end,
}

GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.3.93-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {}, gearFor = "ret", offSpec = "holy" }

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
local frameCountBeforePanel, frameCountAfterPanel
local tocLoaded = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then
    tocLoaded[t] = true
    if t == "Modules/AuctionUpgrades/Panel.lua" then
      frameCountBeforePanel = #C.allFrames
      loadFile(t)
      frameCountAfterPanel = #C.allFrames
    else
      loadFile(t)
    end
  end
end
check(tocLoaded["Modules/AuctionUpgrades/Core.lua"] == true,
  "A. MightiePack.toc loads Modules/AuctionUpgrades/Core.lua")
check(tocLoaded["Modules/AuctionUpgrades/Panel.lua"] == true,
  "A. MightiePack.toc loads Modules/AuctionUpgrades/Panel.lua")
check(pcall(pkg.EnableModules), "A. enabled modules start cleanly")

local AU = pkg.AuctionUpgrades
check(type(AU) == "table", "A. pkg.AuctionUpgrades table exists")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. Settings defaults, setters, hook & _corrupt preservation
-- ═══════════════════════════════════════════════════════════════════════════════
check(AU.Enabled() == true, "A. Enabled defaults to true")
check(AU.AutoOpen() == true, "A. AutoOpen defaults to true")
check(AU.Scope() == "all", "A. Scope defaults to 'all'")
check(AU.IncludeRandom() == true, "A. IncludeRandom defaults to true")
do
  local d1 = AU.GetDock()
  check(d1.x == 4 and d1.y == 0, "A. GetDock defaults to { x = 4, y = 0 }")
  d1.x = 999
  local d2 = AU.GetDock()
  check(d2.x == 4, "A. GetDock returns a defensive copy")
end

do
  local hookCalls = {}
  local prevOnSettingsChanged = AU._onSettingsChanged
  AU._onSettingsChanged = function(on) hookCalls[#hookCalls + 1] = on end
  AU.SetEnabled(false)
  check(AU.Enabled() == false and MightiePackDB.auctionUpgrades.enabled == false,
    "A. SetEnabled(false) persists false")
  check(#hookCalls == 1 and hookCalls[1] == false,
    "A. SetEnabled(false) calls AU._onSettingsChanged(false)")

  AU.SetEnabled(true)
  check(AU.Enabled() == true and MightiePackDB.auctionUpgrades.enabled == true,
    "A. SetEnabled(true) persists true")
  check(#hookCalls == 2 and hookCalls[2] == true,
    "A. SetEnabled(true) calls AU._onSettingsChanged(true)")
  check(AU._runtime == false,
    "A. SetEnabled(true) before ADDON_LOADED does not arm runtime prematurely")
  AU._onSettingsChanged = prevOnSettingsChanged
end

AU.SetAutoOpen(false)
check(AU.AutoOpen() == false, "A. SetAutoOpen(false) persists")
AU.SetAutoOpen(true)

AU.SetScope("weak")
check(AU.Scope() == "weak", "A. SetScope('weak') persists")
AU.SetScope("invalid_scope")
check(AU.Scope() == "weak", "A. SetScope ignores invalid values")
AU.SetScope("all")

AU.SetIncludeRandom(false)
check(AU.IncludeRandom() == false, "A. SetIncludeRandom(false) persists")
AU.SetIncludeRandom(true)

AU.SetDock(18, -24)
do
  local d = AU.GetDock()
  check(d.x == 18 and d.y == -24, "A. SetDock persists numeric x, y")
  AU.SetDock("bad", 0)
  d = AU.GetDock()
  check(d.x == 18 and d.y == -24, "A. SetDock ignores non-numeric values")
end

-- Corrupt MightiePackDB.auctionUpgrades preservation
C.ClearChat()
MightiePackDB.auctionUpgrades = "corrupt_string"
check(AU.Enabled() == true, "A. corrupt auctionUpgrades resets cleanly to default enabled=true")
check(type(MightiePackDB._corrupt) == "table" and MightiePackDB._corrupt.auctionUpgrades == "corrupt_string",
  "A. corrupt auctionUpgrades kept under MightiePackDB._corrupt.auctionUpgrades")
check(type(MightiePackDB.auctionUpgrades) == "table"
  and MightiePackDB.auctionUpgrades.scope == "all"
  and MightiePackDB.auctionUpgrades.dock.x == 4,
  "A. corrupt auctionUpgrades restored with full defaults")
check(C.ChatHas("_corrupt.auctionUpgrades"), "A. corrupt reset prints one-time chat notice")

-- Corrupt when _corrupt itself was non-table
MightiePackDB._corrupt = "prior_non_table"
MightiePackDB.auctionUpgrades = 42
check(AU.AutoOpen() == true, "A. corrupt repair works when _corrupt is non-table")
check(type(MightiePackDB._corrupt) == "table"
  and MightiePackDB._corrupt.kept == "prior_non_table"
  and MightiePackDB._corrupt.auctionUpgrades == 42,
  "A. prior non-table _corrupt preserved under _corrupt.kept")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. Pure slot mapping, WeakSlotSet & MatchesScope
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sFinger = AU.EquipLocToSlots("INVTYPE_FINGER")
  check(type(sFinger) == "table" and #sFinger == 2 and sFinger[1] == 11 and sFinger[2] == 12,
    "B. INVTYPE_FINGER maps to {11, 12}")
  sFinger[1] = 999
  local sFinger2 = AU.EquipLocToSlots("INVTYPE_FINGER")
  check(sFinger2[1] == 11, "B. EquipLocToSlots returns fresh copy")

  local sWep = AU.EquipLocToSlots("INVTYPE_WEAPON")
  check(type(sWep) == "table" and sWep[1] == 16 and sWep[2] == 17, "B. INVTYPE_WEAPON -> {16, 17}")
  local s2H = AU.EquipLocToSlots("INVTYPE_2HWEAPON")
  check(type(s2H) == "table" and #s2H == 1 and s2H[1] == 16, "B. INVTYPE_2HWEAPON -> {16}")
  local sOH = AU.EquipLocToSlots("INVTYPE_HOLDABLE")
  check(type(sOH) == "table" and #sOH == 1 and sOH[1] == 17, "B. INVTYPE_HOLDABLE -> {17}")
  local sRelic = AU.EquipLocToSlots("INVTYPE_RELIC")
  check(type(sRelic) == "table" and #sRelic == 1 and sRelic[1] == 18, "B. INVTYPE_RELIC -> {18}")

  check(AU.EquipLocToSlots("INVTYPE_BAG") == nil, "B. INVTYPE_BAG -> nil")
  check(AU.EquipLocToSlots("INVTYPE_TABARD") == nil, "B. INVTYPE_TABARD -> nil")
  check(AU.EquipLocToSlots("INVTYPE_NON_EQUIP_IGNORE") == nil, "B. INVTYPE_NON_EQUIP_IGNORE -> nil")
  check(AU.IsCombatEquipLoc("INVTYPE_HEAD") == true, "B. IsCombatEquipLoc true for head")
  check(AU.IsCombatEquipLoc("INVTYPE_AMMO") == false, "B. IsCombatEquipLoc false for ammo")

  check(AU.SlotLabelForLoc("INVTYPE_SHOULDER") == "Shoulder", "B. SlotLabel Shoulder")
  check(AU.SlotLabelForLoc("INVTYPE_SHIELD") == "Shield", "B. SlotLabel Shield")
  check(AU.SlotLabelForLoc("INVTYPE_RELIC") == "Relic", "B. SlotLabel Relic")
  check(AU.SlotLabelForLoc("INVTYPE_2HWEAPON") == "Two-Hand", "B. SlotLabel Two-Hand")
  check(AU.SlotLabelForLoc("INVTYPE_WEAPONMAINHAND") == "Main Hand", "B. SlotLabel Main Hand")
end

do
  local audit = {
    slots = {
      { slotId = 1,  flags = { "no_enchant" } },          -- excluded
      { slotId = 3,  flags = { "wrong_armor" } },         -- included
      { slotId = 5,  flags = { "outleveled", "no_enchant" } }, -- included
      { slotId = 12, flags = { "empty" } },               -- included
      { slotId = 8,  flags = {} },                        -- excluded
    },
  }
  local weak = AU.WeakSlotSet(audit)
  check(weak[1] == nil, "B. WeakSlotSet excludes no_enchant-only slot")
  check(weak[8] == nil, "B. WeakSlotSet excludes clean slot")
  check(weak[3] == true and weak[5] == true and weak[12] == true,
    "B. WeakSlotSet includes empty, wrong_armor, outleveled slots")

  check(AU.MatchesScope("INVTYPE_HEAD", "all", weak) == true, "B. MatchesScope 'all' accepts any slot")
  check(AU.MatchesScope("INVTYPE_HEAD", "weak", weak) == false, "B. MatchesScope 'weak' rejects clean/no_enchant head")
  check(AU.MatchesScope("INVTYPE_SHOULDER", "weak", weak) == true, "B. MatchesScope 'weak' accepts wrong_armor shoulder")
  check(AU.MatchesScope("INVTYPE_FINGER", "weak", weak) == true,
    "B. MatchesScope 'weak' accepts multi-slot finger when slot 12 is weak")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. ExtractRank, CompareUpgradeRows & FormatGainText
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local rModelFrac = AU.ExtractRank("UPGRADE", "Tank (dungeon): +12.4% (Armor)", {
    arbitration = { model = "tank", margin = 0.1243 },
  }, 60, 52)
  check(rModelFrac.tier == 2 and math.abs(rModelFrac.primary - 12.4) < 0.001 and rModelFrac.secondary == 8,
    "C. ExtractRank prefers explicit % from reason and sets tier=2")

  local rModelMarginOnly = AU.ExtractRank("UPGRADE", "no pct here", {
    arbitration = { model = "caster", margin = 0.095 },
  }, 58, 50)
  check(rModelMarginOnly.tier == 2 and math.abs(rModelMarginOnly.primary - 9.5) < 0.001,
    "C. ExtractRank converts fractional arbitration.margin to pct")

  local rModelPctField = AU.ExtractRank("UPGRADE", "no pct", {
    arbitration = { pct = 15.2 },
  }, 60, 55)
  check(rModelPctField.tier == 2 and math.abs(rModelPctField.primary - 15.2) < 0.001,
    "C. ExtractRank reads arbitration.pct")

  local rWeighted = AU.ExtractRank("UPGRADE", "better on Intellect", {
    weighted = 18.2,
  }, 56, 50)
  check(rWeighted.tier == 1 and math.abs(rWeighted.primary - 18.2) < 0.001 and rWeighted.secondary == 6,
    "C. ExtractRank tier=1 for weighted > 0")

  local rFallback = AU.ExtractRank("UPGRADE", "empty slot", {}, 45, 0)
  check(rFallback.tier == 0 and rFallback.primary == 45 and rFallback.secondary == 45,
    "C. ExtractRank tier=0 fallback uses ilvl delta")

  check(AU.FormatGainText("Shoulder", "Tank: +12.4%", { arbitration = { model = "tank", margin = 0.124 } })
    == "Shoulder \194\183 +12.4% (tank)",
    "C. FormatGainText formats model margin + model tag with middle dot")
  check(AU.FormatGainText("Head", "weighted", { weighted = 18.2 })
    == "Head \194\183 Upgrade (+18.2)",
    "C. FormatGainText formats weighted delta")
  check(AU.FormatGainText("Finger", "empty slot", nil)
    == "Finger \194\183 Upgrade",
    "C. FormatGainText formats clean fallback")

  -- Sorting / CompareUpgradeRows strict weak ordering
  local rows = {
    { itemID = 10, name = "A", buyout = 5000, rank = { tier = 0, primary = 15, secondary = 15 } },
    { itemID = 20, name = "B", buyout = 9000, rank = { tier = 2, primary = 5.0, secondary = 2 } },
    { itemID = 30, name = "C", buyout = 2000, rank = { tier = 1, primary = 20, secondary = 4 } },
    { itemID = 40, name = "D", buyout = 3000, rank = { tier = 2, primary = 5.0, secondary = 6 } },
    { itemID = 41, name = "E", buyout = 1000, rank = { tier = 2, primary = 5.0, secondary = 6 } },
  }
  for _, x in ipairs(rows) do
    check(AU.CompareUpgradeRows(x, x) == false, "C. CompareUpgradeRows irreflexive for id=" .. x.itemID)
  end
  table.sort(rows, AU.CompareUpgradeRows)
  check(rows[1].itemID == 41 and rows[2].itemID == 40 and rows[3].itemID == 20
    and rows[4].itemID == 30 and rows[5].itemID == 10,
    "C. CompareUpgradeRows orders tier -> primary -> secondary -> buyout")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. SelectSuffixBudget (ilvl filter, weak-slot exemption, caps, round-robin)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local wornIlvl = { [1] = 55, [3] = 50, [11] = 52, [12] = 40 }
  local weak = { [3] = true } -- Shoulder is weak -> exempt from ilvl - 12 filter
  local suffixList = {
    -- Head (slot 1, worn 55, not weak): ilvl 40 < 55-12 (43) -> filtered; ilvl 43 -> kept
    { itemID = 101, itemLevel = 40, equipLoc = "INVTYPE_HEAD", minPrice = 100 },
    { itemID = 102, itemLevel = 58, equipLoc = "INVTYPE_HEAD", minPrice = 500 },
    { itemID = 103, itemLevel = 56, equipLoc = "INVTYPE_HEAD", minPrice = 200 },
    { itemID = 104, itemLevel = 56, equipLoc = "INVTYPE_HEAD", minPrice = 100 },
    { itemID = 105, itemLevel = 45, equipLoc = "INVTYPE_HEAD", minPrice = 50 }, -- 4th head -> dropped by cap=3
    -- Shoulder (slot 3, worn 50, weak): ilvl 30 < 38, kept because weak
    { itemID = 201, itemLevel = 30, equipLoc = "INVTYPE_SHOULDER", minPrice = 80 },
    { itemID = 202, itemLevel = 52, equipLoc = "INVTYPE_SHOULDER", minPrice = 300 },
    -- Finger (slots 11, 12 -> minWorn 40): ilvl 35 >= 28 -> kept
    { itemID = 301, itemLevel = 35, equipLoc = "INVTYPE_FINGER", minPrice = 90 },
    -- Chest (slot 5, empty/no worn ilvl): ilvl 20 -> kept
    { itemID = 401, itemLevel = 20, equipLoc = "INVTYPE_CHEST", minPrice = 60 },
  }
  local picked = AU.SelectSuffixBudget(suffixList, wornIlvl, weak, 3, 25)
  -- Buckets sorted by slotId: 1 (Head), 3 (Shoulder), 5 (Chest), 11 (Finger)
  -- Round 1: Head#1(102, ilvl 58), Shoulder#1(202, ilvl 52), Chest#1(401), Finger#1(301)
  -- Round 2: Head#2(104, ilvl 56 price 100), Shoulder#2(201, ilvl 30)
  -- Round 3: Head#3(103, ilvl 56 price 200)
  check(#picked == 7, "D. SelectSuffixBudget kept 7 items (got " .. tostring(#picked) .. ")")
  check(picked[1].itemID == 102 and picked[2].itemID == 202 and picked[3].itemID == 401 and picked[4].itemID == 301,
    "D. Round 1 interleaves top item from each slot bucket")
  check(picked[5].itemID == 104 and picked[6].itemID == 201 and picked[7].itemID == 103,
    "D. Round 2-3 preserve ilvl desc then minPrice asc and drop 4th head (105)")

  local capped = AU.SelectSuffixBudget(suffixList, wornIlvl, weak, 3, 4)
  check(#capped == 4, "D. SelectSuffixBudget enforces maxTotal=4")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. AggregateSearchListings (grouping, bid-only, 6-link cap, secret links)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local secretLink = "|cff1eff00|Hitem:9999::::::::60:::::|h[Secret]|h|r"
  issecretvalue = function(v) return v == secretLink end

  local rows = {
    { itemLink = nil, buyoutAmount = 100, quantity = 1 },
    { itemLink = "", buyoutAmount = 100, quantity = 1 },
    { itemLink = secretLink, buyoutAmount = 50, quantity = 1 },
    { itemLink = "L_A", buyoutAmount = 500, bidAmount = 400, quantity = 1 },
    { itemLink = "L_B", buyoutAmount = 0, bidAmount = 0, minBid = 200, quantity = 2 }, -- bid-only
    { itemLink = "L_A", buyoutAmount = 300, bidAmount = 250, quantity = 3 }, -- lowers L_A buyout & adds qty
    { itemLink = "L_C", buyoutAmount = 600, quantity = 1 },
    { itemLink = "L_D", buyoutAmount = 700, quantity = 1 },
    { itemLink = "L_E", buyoutAmount = 800, quantity = 1 },
    { itemLink = "L_F", buyoutAmount = 900, quantity = 1 },
    { itemLink = "L_G", buyoutAmount = 10, quantity = 1 }, -- 7th distinct link -> excluded by cap=6
    { itemLink = "L_A", buyoutAmount = 250, quantity = 1 }, -- existing link still updates!
  }
  local agg = AU.AggregateSearchListings(rows, 6)
  check(#agg == 6, "E. AggregateSearchListings caps at 6 distinct links (got " .. tostring(#agg) .. ")")
  -- Sorted by buyout or bid: L_B (bid 200), L_A (buyout 250), L_C (600), L_D (700), L_E (800), L_F (900)
  check(agg[1].link == "L_B" and agg[1].buyout == nil and agg[1].bid == 200 and agg[1].qty == 2,
    "E. Bid-only listing tracks nil buyout, positive minBid, and sorts first at 200")
  check(agg[2].link == "L_A" and agg[2].buyout == 250 and agg[2].bid == 250 and agg[2].qty == 5,
    "E. Existing link aggregates lowest buyout (250) and total qty (5) even after cap reached")
  for _, g in ipairs(agg) do
    check(g.link ~= "L_G" and g.link ~= secretLink, "E. Excluded 7th and secret links")
  end

  issecretvalue = function() return false end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. Spec selection, ChestAdvisorDB isolation & BuildEvalContext
-- ═══════════════════════════════════════════════════════════════════════════════
UnitClass = function() return "Paladin", "PALADIN" end

local paladinSpecs = {
  { key = "holy", name = "Holy", role = "HEALER", weightsKey = "holy", orderWord = "spell" },
  { key = "prot", name = "Protection", role = "TANK", weightsKey = "prot", orderWord = "tank" },
  { key = "ret",  name = "Retribution", role = "DAMAGER", weightsKey = "ret", orderWord = "melee" },
}

local worn16 = "|cff0070dd|Hitem:2001::::::::60:::::|h[Main Hand Mace]|h|r"
local worn17 = "|cff0070dd|Hitem:2002::::::::60:::::|h[Shield of Valor]|h|r"
local candHelm = "|cff0070dd|Hitem:3001::::::::60:::::|h[Helm of Justice]|h|r"
local candTrade = "|cff0070dd|Hitem:3002::::::::60:::::|h[Helm of Tradeoff]|h|r"
local candNot = "|cff0070dd|Hitem:3003::::::::60:::::|h[Helm of Junk]|h|r"
local candBlocked = "|cff0070dd|Hitem:3004::::::::60:::::|h[Shield of Block]|h|r"
local candBag = "|cffffffff|Hitem:3005::::::::60:::::|h[Traveler's Backpack]|h|r"

local itemLocMap = {
  [2001] = "INVTYPE_WEAPONMAINHAND",
  [2002] = "INVTYPE_SHIELD",
  [3001] = "INVTYPE_HEAD",
  [3002] = "INVTYPE_HEAD",
  [3003] = "INVTYPE_HEAD",
  [3004] = "INVTYPE_SHIELD",
  [3005] = "INVTYPE_BAG",
}
local itemIlvlMap = {
  [worn16] = 55,
  [worn17] = 54,
  [candHelm] = 62,
  [candTrade] = 58,
  [candNot] = 45,
  [candBlocked] = 60,
}

C_Item = {
  GetItemInfoInstant = function(id)
    local loc = itemLocMap[id]
    if not loc then return nil end
    return id, "Armor", "Plate", loc
  end,
  GetDetailedItemLevelInfo = function(link)
    return itemIlvlMap[link]
  end,
}

ChestAdvisor.specsFor = function(cls)
  if cls == "PALADIN" then return paladinSpecs end
  return {}
end
ChestAdvisor.lookupSpec = function(cls, key)
  if cls ~= "PALADIN" then return nil end
  for _, s in ipairs(paladinSpecs) do
    if s.key == key then return s end
  end
  return nil
end
ChestAdvisor.buildSpec = function()
  return {
    class = "PALADIN",
    classDisplay = "Paladin",
    level = 60,
    context = "dungeon",
    weightsKey = "ret",
    role = "melee",
    clientRole = "DAMAGER",
    name = "Retribution",
    talentTree = 3,
    order = { "Strength", "Crit" },
  }
end
ChestAdvisor.readOffHandSpec = function()
  return { class = "PALADIN", role = "DAMAGER", name = "Retribution", classDisplay = "Paladin" }
end
ChestAdvisor._readWornLinks = function()
  return { [1] = "|cff1eff00|Hitem:2000::::::::60:::::|h[Old Helm]|h|r", [16] = worn16, [17] = worn17 }
end
itemIlvlMap["|cff1eff00|Hitem:2000::::::::60:::::|h[Old Helm]|h|r"] = 50

check(#AU.SpecsForPlayer() == 3, "F. SpecsForPlayer returns class specs")
check(AU.ActiveSpecLabel() == "Retribution", "F. ActiveSpecLabel reflects main spec when override nil")
check(AU.SetOverrideSpec("bad_spec") == false and AU.GetOverrideSpec() == nil,
  "F. SetOverrideSpec rejects unknown spec key")
check(AU.SetOverrideSpec("prot") == true and AU.GetOverrideSpec() == "prot",
  "F. SetOverrideSpec accepts valid spec key")
check(AU.ActiveSpecLabel() == "Protection", "F. ActiveSpecLabel reflects override spec name")
check(ChestAdvisorDB.gearFor == "ret" and ChestAdvisorDB.offSpec == "holy",
  "F. SetOverrideSpec does NOT mutate ChestAdvisorDB")

do
  local ctxMain = AU.BuildEvalContext(nil)
  check(type(ctxMain) == "table" and ctxMain.isOverride == false and ctxMain.spec.weightsKey == "ret",
    "F. BuildEvalContext(nil) uses mainSpec with isOverride=false")
  check(ctxMain.mainHandLoc == "INVTYPE_WEAPONMAINHAND" and ctxMain.wornOffLoc == "INVTYPE_SHIELD",
    "F. BuildEvalContext resolves mainHandLoc and wornOffLoc")
  check(ctxMain.wornIlvlBySlot[1] == 50 and ctxMain.wornIlvlBySlot[16] == 55,
    "F. BuildEvalContext populates wornIlvlBySlot")

  local ctxProt = AU.BuildEvalContext("prot")
  check(type(ctxProt) == "table" and ctxProt.isOverride == true and ctxProt.specName == "Protection",
    "F. BuildEvalContext('prot') clones override spec")
  check(ctxProt.spec.weightsKey == "prot" and ctxProt.spec.role == "tank" and ctxProt.spec.clientRole == "TANK",
    "F. override spec swaps weightsKey/role/clientRole")
  check(ctxProt.spec.talentTree == nil, "F. override spec clears talentTree")
  check(ctxProt.offHandSpec.role == "TANK" and ctxProt.offHandSpec.name == "Protection",
    "F. override offHandSpec carries override identity")
  check(ChestAdvisorDB.gearFor == "ret" and ChestAdvisorDB.offSpec == "holy",
    "F. BuildEvalContext('prot') leaves ChestAdvisorDB untouched")

  -- Local clone fallback when pkg.OffSpec is unavailable
  local savedOffSpec = pkg.OffSpec
  pkg.OffSpec = nil
  local ctxHoly = AU.BuildEvalContext("holy")
  check(type(ctxHoly) == "table" and ctxHoly.spec.weightsKey == "holy"
    and ctxHoly.spec.recordedRole == "spell" and ctxHoly.specName == "Holy",
    "F. BuildEvalContext local clone fallback works when pkg.OffSpec is nil")
  pkg.OffSpec = savedOffSpec

  -- Invalid override fails closed
  check(AU.BuildEvalContext("nonexistent") == nil, "F. BuildEvalContext rejects unknown override key")
end

-- Combat and Touchstone-disabled fail-closed guards for BuildEvalContext
InCombatLockdown = function() return true end
check(AU.BuildEvalContext(nil) == nil, "F. BuildEvalContext returns nil in combat")
InCombatLockdown = function() return false end

MightiePackDB.modules.Touchstone = false
check(AU.BuildEvalContext(nil) == nil, "F. BuildEvalContext returns nil when Touchstone disabled")
MightiePackDB.modules.Touchstone = true

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. EvaluateItemLink (UPGRADE only; non-upgrades & fail-closed guards -> nil)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local seenSpec = nil
  ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
    seenSpec = spec
    if id == 3001 then
      return "UPGRADE", "Tank (dungeon): +12.4% (Armor)", {
        verdict = "UPGRADE",
        arbitration = { model = "tank", margin = 0.124 },
      }
    elseif id == 3002 then
      return "TRADE_OFF", "gains Crit, loses Strength", { verdict = "TRADE_OFF" }
    elseif id == 3003 then
      return "NOT_UPGRADE", "worse stats", { verdict = "NOT_UPGRADE" }
    elseif id == 3004 then
      return "BLOCKED", "requires shield proficiency", { verdict = "BLOCKED" }
    end
    return "UNKNOWN", "unreadable", { verdict = "UNKNOWN" }
  end

  local ctxProt = AU.BuildEvalContext("prot")
  local res = AU.EvaluateItemLink(candHelm, 3001, "INVTYPE_HEAD", ctxProt)
  check(type(res) == "table", "G. UPGRADE item returns evaluation table")
  check(seenSpec == ctxProt.spec, "G. EvaluateItemLink passes ctx.spec to _judgeQuestReward")
  check(res.verdict == "UPGRADE" and res.slotLabel == "Head" and res.specName == "Protection" and res.isOverride == true,
    "G. EvaluateItemLink populates verdict, slotLabel, specName, isOverride")
  check(res.rank.tier == 2 and math.abs(res.rank.primary - 12.4) < 0.001 and res.rank.secondary == 12,
    "G. EvaluateItemLink computes rank (candIlvl 62 - wornIlvl 50 = 12)")
  check(res.gainText == "Head \194\183 +12.4% (tank)", "G. EvaluateItemLink computes gainText")

  check(AU.EvaluateItemLink(candTrade, 3002, "INVTYPE_HEAD", ctxProt) == nil, "G. TRADE_OFF returns nil")
  check(AU.EvaluateItemLink(candNot, 3003, "INVTYPE_HEAD", ctxProt) == nil, "G. NOT_UPGRADE returns nil")
  check(AU.EvaluateItemLink(candBlocked, 3004, "INVTYPE_SHIELD", ctxProt) == nil, "G. BLOCKED returns nil")
  check(AU.EvaluateItemLink("|cff0070dd|Hitem:3999::::::::60:::::|h[Unknown]|h|r", 3999, "INVTYPE_HEAD", ctxProt) == nil,
    "G. UNKNOWN returns nil")
  check(AU.EvaluateItemLink(candBag, 3005, "INVTYPE_BAG", ctxProt) == nil, "G. non-combat equipLoc returns nil")
  check(AU.EvaluateItemLink("", 3001, "INVTYPE_HEAD", ctxProt) == nil, "G. empty link returns nil")
  check(AU.EvaluateItemLink(candHelm, 3001, "INVTYPE_HEAD", nil) == nil, "G. missing ctx returns nil")

  -- Secret link / secret itemID / secret equipLoc fail-closed (even when verdict would be UPGRADE)
  -- Use a metatable sentinel whose __eq/__lt throw if compared before issecretvalue().
  local prevJudge = ChestAdvisor._judgeQuestReward
  ChestAdvisor._judgeQuestReward = function()
    return "UPGRADE", "test", { verdict = "UPGRADE" }
  end
  local trapMeta = {
    __eq = function() error("secret value compared before issecretvalue!") end,
    __lt = function() error("secret value ordered before issecretvalue!") end,
  }
  local secretTrap = setmetatable({}, trapMeta)
  issecretvalue = function(v)
    return v == secretTrap or v == candHelm or v == 3001 or v == "INVTYPE_HEAD"
  end
  check(AU.EvaluateItemLink(candHelm, 3002, "INVTYPE_CHEST", ctxProt) == nil, "G. secret link fails closed")
  check(AU.EvaluateItemLink(candTrade, 3001, "INVTYPE_CHEST", ctxProt) == nil, "G. secret itemID fails closed")
  check(AU.EvaluateItemLink(candTrade, 3002, "INVTYPE_HEAD", ctxProt) == nil, "G. secret equipLoc fails closed")
  check(AU.EvaluateItemLink(secretTrap, 3002, "INVTYPE_CHEST", ctxProt) == nil,
    "G. secretTrap link fails closed before string comparison")
  check(AU.EvaluateItemLink(candTrade, 3002, secretTrap, ctxProt) == nil,
    "G. secretTrap equipLoc fails closed before string comparison")
  check(AU.SetOverrideSpec(secretTrap) == false and AU.BuildEvalContext(secretTrap) == nil,
    "G. secretTrap spec key fails closed before string comparison")
  check(#AU.AggregateSearchListings({
    { itemLink = secretTrap, buyoutAmount = secretTrap, bidAmount = secretTrap, quantity = secretTrap },
  }, 6) == 0, "G. secretTrap listing skipped cleanly")
  check(AU.FormatGainText(secretTrap, secretTrap, secretTrap) == "Upgrade",
    "G. FormatGainText handles secretTrap arguments safely")
  local cmpOk = pcall(AU.CompareUpgradeRows,
    { itemID = 1, name = secretTrap, link = secretTrap, rank = { tier = 0, primary = 1, secondary = 1 } },
    { itemID = 1, name = "Normal", link = "L", rank = { tier = 0, primary = 1, secondary = 1 } })
  check(cmpOk == true, "G. CompareUpgradeRows screens secret name/link without throwing")
  issecretvalue = function() return false end
  ChestAdvisor._judgeQuestReward = prevJudge

  -- Combat lockdown fail-closed
  InCombatLockdown = function() return true end
  check(AU.EvaluateItemLink(candHelm, 3001, "INVTYPE_HEAD", ctxProt) == nil, "G. combat lockdown fails closed")
  InCombatLockdown = function() return false end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. Task 2 Constants, ADDON_LOADED self-arm, Pre-flight & Listeners
-- ═══════════════════════════════════════════════════════════════════════════════
check(AU.LEVEL_LOOKBACK == 10, "H. LEVEL_LOOKBACK == 10")
check(AU.MAX_BROWSE_RESULTS == 2000, "H. MAX_BROWSE_RESULTS == 2000")
check(AU.MAX_BROWSE_PER_PASS == 1500, "H. MAX_BROWSE_PER_PASS == 1500")
check(AU.BROWSE_TIMEOUT_SEC == 15, "H. BROWSE_TIMEOUT_SEC == 15")
check(AU.ITEM_LOAD_TIMEOUT_SEC == 2.5, "H. ITEM_LOAD_TIMEOUT_SEC == 2.5")
check(AU.QUERY_PACE_SEC == 0.15, "H. QUERY_PACE_SEC == 0.15")
check(AU.SEARCH_TIMEOUT_SEC == 3.0, "H. SEARCH_TIMEOUT_SEC == 3.0")
check(AU.MAX_BUYOUT_CHECKS == 40, "H. MAX_BUYOUT_CHECKS == 40")
check(AU.MAX_SUFFIX_PER_SLOT == 3, "H. MAX_SUFFIX_PER_SLOT == 3")
check(AU.MAX_SUFFIX_QUERIES == 25, "H. MAX_SUFFIX_QUERIES == 25")
check(AU.MAX_LINKS_PER_KEY == 6, "H. MAX_LINKS_PER_KEY == 6")
check(AU.PICKER_SELECT_DELAY_SEC == 0.1, "H. PICKER_SELECT_DELAY_SEC == 0.1")
check(AU.PICKER_TIMEOUT_SEC == 3.0, "H. PICKER_TIMEOUT_SEC == 3.0")

-- Helper: dispatch an event to all frames that registered for it
local function fireEvent(ev, ...)
  for _, f in ipairs(C.allFrames) do
    if type(f._registered) == "table" and f._registered[ev] then
      C.FireScript(f, "OnEvent", ev, ...)
    end
  end
end

-- Controllable timer queue for Task 2 state machine tests
local timerQueue = {}
local function clearTimers()
  for i = #timerQueue, 1, -1 do timerQueue[i] = nil end
end
local function flushTimers(predicate)
  local ran = 0
  local pending = {}
  for i = 1, #timerQueue do pending[i] = timerQueue[i] end
  clearTimers()
  for _, t in ipairs(pending) do
    if not predicate or predicate(t.delay) then
      ran = ran + 1
      t.fn()
    else
      timerQueue[#timerQueue + 1] = t
    end
  end
  return ran
end
C_Timer = {
  After = function(delay, fn)
    if type(fn) == "function" then
      timerQueue[#timerQueue + 1] = { delay = delay, fn = fn }
    end
  end,
}

-- Zero runtime work before ADDON_LOADED; arms only on MightiePack
check(AU._runtime == false, "H. AU._runtime is false before ADDON_LOADED")
check(AU.ProbeLine() == "ah upgrades: waiting (runtime not armed)",
  "H. ProbeLine reports waiting before ADDON_LOADED")
fireEvent("ADDON_LOADED", "SomeOtherAddon")
check(AU._runtime == false, "H. ADDON_LOADED for another addon does not arm runtime")
fireEvent("ADDON_LOADED", "MightiePack")
check(AU._runtime == true, "H. ADDON_LOADED for MightiePack arms runtime")

-- Mock AuctionHouseFrame, Enum, UnitLevel, and C_AuctionHouse
Enum = {
  AuctionHouseFilter = {
    UsableOnly = 1,
    UncommonQuality = 2,
    RareQuality = 3,
    EpicQuality = 4,
  },
  ItemClass = {
    Armor = 4,
    Weapon = 2,
  },
  AuctionHouseSortOrder = {
    Price = 0,
  },
}
AuctionHouseFrameDisplayMode = { Buy = 1, Sell = 2 }

local ahShown = false
local ahCalls = { displayMode = nil, searchText = nil, selected = nil }
AuctionHouseFrame = {
  IsShown = function() return ahShown end,
  SetDisplayMode = function(_, mode) ahCalls.displayMode = mode end,
  SelectBrowseResult = function(_, res) ahCalls.selected = res end,
  SearchBar = {
    SearchBox = {
      SetText = function(_, txt) ahCalls.searchText = txt end,
    },
  },
}

local playerLevelVal = 45
UnitLevel = function(unit)
  if unit == "player" then return playerLevelVal end
  return 60
end

local ahState = {
  throttledReady = true,
  hasFullBrowse = true,
  browseResults = {},
  searchResults = {},
  browseQueries = {},
  moreRequests = 0,
  searchQueries = {},
}

C_Item.IsItemDataCachedByID = function() return true end

local function resetAHMock()
  ahState.throttledReady = true
  ahState.hasFullBrowse = true
  ahState.browseResults = {}
  ahState.searchResults = {}
  ahState.browseQueries = {}
  ahState.moreRequests = 0
  ahState.searchQueries = {}
  ahCalls.displayMode = nil
  ahCalls.searchText = nil
  ahCalls.selected = nil
  clearTimers()
end

local function keyToStr(k)
  if type(k) ~= "table" then return "" end
  return tostring(k.itemID or 0) .. ":" .. tostring(k.itemLevel or 0) .. ":" .. tostring(k.itemSuffix or 0)
end

C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return ahState.throttledReady end,
  SendBrowseQuery = function(q) ahState.browseQueries[#ahState.browseQueries + 1] = q end,
  HasFullBrowseResults = function() return ahState.hasFullBrowse end,
  RequestMoreBrowseResults = function() ahState.moreRequests = ahState.moreRequests + 1 end,
  GetBrowseResults = function() return ahState.browseResults end,
  SendSearchQuery = function(k, sorts, sep)
    ahState.searchQueries[#ahState.searchQueries + 1] = { itemKey = k, sorts = sorts, separate = sep }
  end,
  GetNumItemSearchResults = function(k)
    local list = ahState.searchResults[keyToStr(k)]
    return list and #list or 0
  end,
  GetItemSearchResultInfo = function(k, i)
    local list = ahState.searchResults[keyToStr(k)]
    return list and list[i] or nil
  end,
  GetItemKeyInfo = function(k)
    if type(k) ~= "table" then return nil end
    return { itemName = "Item " .. tostring(k.itemID), quality = 3 }
  end,
}

-- Listener tracking & deduplication
local listenerLog = {}
local function testListener(status, results)
  listenerLog[#listenerLog + 1] = { phase = status.phase, found = #results, text = status.text }
end
AU.OnChange(testListener)
AU.OnChange(testListener) -- deduplicated

-- Pre-flight checks
do
  resetAHMock()
  AU.SetOverrideSpec(nil)
  AU.SetScope("all")
  AU.SetIncludeRandom(true)

  for i = #listenerLog, 1, -1 do listenerLog[i] = nil end
  AU.SetEnabled(false)
  check(#listenerLog == 1 and listenerLog[1].phase == "idle" and listenerLog[1].found == 0
    and type(listenerLog[1].text) == "string",
    "H. OnChange deduplicates testListener (1 call on SetEnabled(false)) and passes status/results")
  local ok1, err1 = AU.StartScan()
  check(ok1 == false and err1 == "AH Upgrade Scanner is disabled." and AU.GetStatus().phase == "error",
    "H. StartScan fails closed when disabled")
  check(#listenerLog == 2 and listenerLog[2].phase == "error"
    and listenerLog[2].text == "AH Upgrade Scanner is disabled.",
    "H. OnChange delivers error status once on pre-flight failure")
  AU.SetEnabled(true)

  InCombatLockdown = function() return true end
  local ok2, err2 = AU.StartScan()
  check(ok2 == false and err2 == "Cannot scan while in combat.",
    "H. StartScan fails closed in combat")
  InCombatLockdown = function() return false end

  local savedSendBrowse = C_AuctionHouse.SendBrowseQuery
  C_AuctionHouse.SendBrowseQuery = nil
  local ok3, err3 = AU.StartScan()
  check(ok3 == false and err3 == "Auction House search API unavailable.",
    "H. StartScan fails closed when SendBrowseQuery missing")
  C_AuctionHouse.SendBrowseQuery = savedSendBrowse

  MightiePackDB.modules.Touchstone = false
  local ok4, err4 = AU.StartScan()
  check(ok4 == false and err4 == "Enable Touchstone to scan for upgrades.",
    "H. StartScan fails closed when Touchstone disabled")
  MightiePackDB.modules.Touchstone = true

  ahShown = false
  local ok5, err5 = AU.StartScan()
  check(ok5 == false and err5 == "Open the Auction House first.",
    "H. StartScan fails closed when AH hidden")
  ahShown = true

  local savedBuildSpec = ChestAdvisor.buildSpec
  ChestAdvisor.buildSpec = function() return nil end
  local ok6, err6 = AU.StartScan()
  check(ok6 == false and err6 == "Could not read character gear or spec.",
    "H. StartScan fails closed when BuildEvalContext returns nil")
  ChestAdvisor.buildSpec = savedBuildSpec

  check(#ahState.browseQueries == 0, "H. None of the pre-flight failures called SendBrowseQuery")
  check(AU.IsScanning() == false, "H. IsScanning is false after pre-flight failures")
end

local function finishBrowsePasses()
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  if AU.GetStatus().phase == "browse" then
    flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
    ahState.browseResults = {}
    fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- I. Stage 1 Two-Pass Browse Query Shape, Pagination, Failure, Timeout & Monotonicity
-- ═══════════════════════════════════════════════════════════════════════════════
do
  resetAHMock()
  ahShown = true
  playerLevelVal = 45
  ahState.hasFullBrowse = false

  local okStart = AU.StartScan()
  check(okStart == true and AU.IsScanning() == true and AU.GetStatus().phase == "browse",
    "I. StartScan enters browse phase")
  check(#ahState.browseQueries == 1, "I. StartScan issues Pass 1 SendBrowseQuery immediately")
  local q1 = ahState.browseQueries[1]
  check(q1.searchString == "" and q1.minLevel == 35 and q1.maxLevel == 45,
    "I. Pass 1 query uses searchString='' and [level-10 .. level] (35..45)")
  check(#q1.filters == 3 and q1.filters[1] == 1 and q1.filters[2] == 3 and q1.filters[3] == 4,
    "I. Pass 1 query uses UsableOnly + RareQuality + EpicQuality (never UncommonQuality)")
  check(#q1.itemClassFilters == 2 and q1.itemClassFilters[1].classID == 4 and q1.itemClassFilters[2].classID == 2,
    "I. Pass 1 query includes Armor and Weapon itemClassFilters")
  check(q1.sorts[1].sortOrder == 0 and q1.sorts[1].reverseSort == false,
    "I. Pass 1 query sorts by Price ascending")

  -- Page 1 arrives (incomplete), rapid second UPDATED before 0.15s timer fires must not double-request
  ahState.browseResults = {
    { itemKey = { itemID = 3003, itemLevel = 45, itemSuffix = 0 }, minPrice = 1000, totalQuantity = 1 },
  }
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  check(ahState.moreRequests == 0, "I. RequestMoreBrowseResults is paced by 0.15s delay")
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  check(ahState.moreRequests == 1, "I. RequestMoreBrowseResults fires only once after 0.15s despite duplicate UPDATED")

  -- Page 2 arrives via ADDED and completes Pass 1 -> advances to Pass 2 (greens)
  ahState.hasFullBrowse = true
  local page2 = {
    { itemKey = { itemID = 3002, itemLevel = 58, itemSuffix = 0 }, minPrice = 2000, totalQuantity = 1 },
  }
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", page2)
  check(AU.GetStatus().phase == "browse" and #ahState.browseQueries == 1,
    "I. Pass 1 completion with Greens checked stays in browse and paces Pass 2 by 0.15s")
  check(AU.GetStatus().text:find("greens", 1, true) ~= nil,
    "I. Status text indicates greens pass while waiting for Pass 2")

  -- Flush 0.15s -> Pass 2 SendBrowseQuery fires with UncommonQuality
  ahState.browseResults = {}
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  check(#ahState.browseQueries == 2, "I. Greens checked issues 2 sequential SendBrowseQuery calls (Rare+Epic, then Uncommon)")
  local q2 = ahState.browseQueries[2]
  check(#q2.filters == 2 and q2.filters[1] == 1 and q2.filters[2] == 2,
    "I. Pass 2 query uses UsableOnly + UncommonQuality")
  check(q2.sorts[1].sortOrder == 0 and q2.sorts[1].reverseSort == false,
    "I. Pass 2 falls back to Price ascending when Enum.AuctionHouseSortOrder.Level is absent")

  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  check(AU.GetStatus().phase == "done" and #AU.GetResults() == 0,
    "I. Browse completes cleanly after Pass 2 when only non-upgrade items were found")

  -- Pass 2 prefers Level descending sort when Enum.AuctionHouseSortOrder.Level exists
  resetAHMock()
  Enum.AuctionHouseSortOrder.Level = 5
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  check(#ahState.browseQueries == 2
    and ahState.browseQueries[2].sorts[1].sortOrder == 5
    and ahState.browseQueries[2].sorts[1].reverseSort == true,
    "I. Pass 2 uses Enum.AuctionHouseSortOrder.Level descending when available")
  AU.StopScan(false)
  Enum.AuctionHouseSortOrder.Level = nil

  -- Browse with Greens unchecked sends ONLY 1 SendBrowseQuery (RareQuality + EpicQuality)
  resetAHMock()
  playerLevelVal = 45
  AU.SetIncludeRandom(false)
  AU.StartScan()
  local qNoGreen = ahState.browseQueries[1]
  check(#ahState.browseQueries == 1 and qNoGreen ~= nil and #qNoGreen.filters == 3
    and qNoGreen.filters[1] == 1 and qNoGreen.filters[2] == 3 and qNoGreen.filters[3] == 4,
    "I. Browse with Greens unchecked sends 1 query with UsableOnly, RareQuality, EpicQuality")
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  check(#ahState.browseQueries == 1 and AU.GetStatus().phase == "done",
    "I. Browse with Greens unchecked never sends a second Uncommon query")
  AU.SetIncludeRandom(true)

  -- Low-level player clamps minLevel to 1
  resetAHMock()
  playerLevelVal = 5
  AU.StartScan()
  check(ahState.browseQueries[1].minLevel == 1 and ahState.browseQueries[1].maxLevel == 5,
    "I. Low-level browse clamps minLevel to 1")
  AU.StopScan(false)

  -- Browse failure with Greens unchecked (1 pass) and 0 results -> error
  resetAHMock()
  AU.SetIncludeRandom(false)
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  check(AU.GetStatus().phase == "error" and AU.IsScanning() == false
    and AU.GetStatus().text == "Auction House search failed \226\128\148 try again.",
    "I. AUCTION_HOUSE_BROWSE_FAILURE with 0 results ends in error")

  -- Browse timeout (15s) with Greens unchecked and 0 results -> error
  resetAHMock()
  AU.StartScan()
  flushTimers(function(d) return d == AU.BROWSE_TIMEOUT_SEC end)
  check(AU.GetStatus().phase == "error" and AU.IsScanning() == false
    and AU.GetStatus().text == "Auction House search timed out \226\128\148 try again.",
    "I. BROWSE_TIMEOUT_SEC with 0 results ends in error")
  AU.SetIncludeRandom(true)

  -- Browse failure across BOTH passes with Greens checked and 0 results -> error
  resetAHMock()
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  check(AU.GetStatus().phase == "browse", "I. Pass 1 failure with Greens checked advances to Pass 2")
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  check(#ahState.browseQueries == 2, "I. Pass 2 query sent after Pass 1 failure")
  fireEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  check(AU.GetStatus().phase == "error"
    and AU.GetStatus().text == "Auction House search failed \226\128\148 try again.",
    "I. All passes failing with 0 results ends in search failed error")

  -- Pass 1 succeeds with blue upgrade, Pass 2 fails -> keeps Pass 1 Rare/Epic results intact!
  resetAHMock()
  local savedJudgeFail2 = ChestAdvisor._judgeQuestReward
  ChestAdvisor._judgeQuestReward = function(link, loc, id)
    if id == 3001 then
      return "UPGRADE", "Ret: +8.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.08 } }
    end
    return "NOT_UPGRADE", "", { verdict = "NOT_UPGRADE" }
  end
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
  }
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  ahState.browseResults = {}
  fireEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  check(AU.GetStatus().phase == "details" and #AU.GetResults() == 1 and AU.GetResults()[1].itemID == 3001,
    "I. Pass 2 AUCTION_HOUSE_BROWSE_FAILURE still proceeds with Pass 1 Rare/Epic results intact")
  AU.StopScan(false)

  -- Pass 1 succeeds with blue upgrade, Pass 2 times out -> keeps Pass 1 Rare/Epic results intact!
  resetAHMock()
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
  }
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  flushTimers(function(d) return d == AU.BROWSE_TIMEOUT_SEC end)
  check(AU.GetStatus().phase == "details" and #AU.GetResults() == 1 and AU.GetResults()[1].itemID == 3001,
    "I. Pass 2 BROWSE_TIMEOUT_SEC still proceeds with Pass 1 Rare/Epic results intact")
  AU.StopScan(false)
  ChestAdvisor._judgeQuestReward = savedJudgeFail2

  -- Strict Monotonicity Regression: Results(Greens=OFF) subset of Results(Greens=ON)
  -- even when >500 green items exist on the AH.
  resetAHMock()
  playerLevelVal = 60
  local savedJudgeMono = ChestAdvisor._judgeQuestReward
  local savedGetInfoMono = C_Item.GetItemInfo
  local savedIsCachedMono = C_Item.IsItemDataCachedByID
  local savedGetKeyMono = C_AuctionHouse.GetItemKeyInfo

  local blueIDs = {
    [5001] = { name = "Battlechaser's Greaves", loc = "INVTYPE_FEET", margin = 0.14 },
    [5002] = { name = "Warbear Woolies",        loc = "INVTYPE_LEGS", margin = 0.12 },
    [5003] = { name = "Elven Chain Boots",      loc = "INVTYPE_FEET", margin = 0.09 },
  }
  local greenUpgradeID = 5100
  for id, info in pairs(blueIDs) do itemLocMap[id] = info.loc end
  itemLocMap[greenUpgradeID] = "INVTYPE_WAIST"
  for i = 1, 550 do
    itemLocMap[6000 + i] = "INVTYPE_WRIST"
  end

  C_Item.IsItemDataCachedByID = function() return true end
  C_AuctionHouse.GetItemKeyInfo = function(k)
    if type(k) == "table" and blueIDs[k.itemID] then
      return { itemName = blueIDs[k.itemID].name, quality = 3 }
    elseif type(k) == "table" and k.itemID == greenUpgradeID then
      return { itemName = "Girdle of the Hawk", quality = 2 }
    end
    return { itemName = "Trash Green " .. tostring(k and k.itemID), quality = 2 }
  end
  C_Item.GetItemInfo = function(id)
    local numId = type(id) == "number" and id or tonumber(tostring(id):match("item:(%d+)"))
    if numId and blueIDs[numId] then
      local info = blueIDs[numId]
      return info.name,
        string.format("|cff0070dd|Hitem:%d::::::::60:::::|h[%s]|h|r", numId, info.name),
        3, 58, 52, "Armor", "Mail", 1, info.loc, 160000 + numId
    elseif numId == greenUpgradeID then
      return "Girdle of the Hawk",
        "|cff1eff00|Hitem:5100::::::::60:::::|h[Girdle of the Hawk]|h|r",
        2, 57, 52, "Armor", "Mail", 1, "INVTYPE_WAIST", 165100
    elseif numId and numId > 6000 then
      return "Bracer " .. numId,
        string.format("|cff1eff00|Hitem:%d::::::::60:::::|h[Bracer %d]|h|r", numId, numId),
        2, 54, 50, "Armor", "Mail", 1, "INVTYPE_WRIST", 160000 + numId
    end
    return nil
  end
  ChestAdvisor._judgeQuestReward = function(link, loc, id)
    if blueIDs[id] then
      return "UPGRADE", string.format("Ret: +%.1f%%", blueIDs[id].margin * 100),
        { verdict = "UPGRADE", arbitration = { model = "physical", margin = blueIDs[id].margin } }
    elseif id == greenUpgradeID then
      return "UPGRADE", "Ret: +4.0%",
        { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.04 } }
    end
    return "NOT_UPGRADE", "worse", { verdict = "NOT_UPGRADE" }
  end

  local pass1Blues = {
    { itemKey = { itemID = 5001, itemLevel = 58, itemSuffix = 0 }, minPrice = 10000, totalQuantity = 1 },
    { itemKey = { itemID = 5002, itemLevel = 58, itemSuffix = 0 }, minPrice = 15000, totalQuantity = 1 },
    { itemKey = { itemID = 5003, itemLevel = 56, itemSuffix = 0 }, minPrice = 8000,  totalQuantity = 1 },
  }
  local pass2Greens = {}
  for i = 1, 550 do
    pass2Greens[i] = { itemKey = { itemID = 6000 + i, itemLevel = 54, itemSuffix = 0 }, minPrice = 500 + i, totalQuantity = 1 }
  end
  pass2Greens[#pass2Greens + 1] = {
    itemKey = { itemID = greenUpgradeID, itemLevel = 57, itemSuffix = 0 }, minPrice = 1200, totalQuantity = 1,
  }

  -- Scan 1: Greens CHECKED -> Pass 1 gets 3 blues, Pass 2 gets 551 greens (exceeding old 500 cap!)
  AU.SetIncludeRandom(true)
  ahState.browseResults = pass1Blues
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  ahState.browseResults = pass2Greens
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")

  local resGreensOn = AU.GetResults()
  local foundOn = {}
  for _, row in ipairs(resGreensOn) do foundOn[row.itemID] = true end
  check(#resGreensOn == 4
    and foundOn[5001] and foundOn[5002] and foundOn[5003] and foundOn[greenUpgradeID],
    "I. Monotonicity (Greens=ON): all 3 blues + 1 green upgrade found despite >500 green listings")
  AU.StopScan(false)

  -- Scan 2: Greens UNCHECKED -> Pass 1 gets exact same 3 blues
  resetAHMock()
  AU.SetIncludeRandom(false)
  ahState.browseResults = pass1Blues
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  local resGreensOff = AU.GetResults()
  local foundOff = {}
  for _, row in ipairs(resGreensOff) do foundOff[row.itemID] = true end
  check(#resGreensOff == 3 and foundOff[5001] and foundOff[5002] and foundOff[5003],
    "I. Monotonicity (Greens=OFF): exact same 3 blue upgrades found")
  local subsetOk = true
  for id in pairs(foundOff) do
    if not foundOn[id] then subsetOk = false end
  end
  check(subsetOk, "I. Strict monotonicity: Results(Greens=OFF) subset of Results(Greens=ON)")
  AU.StopScan(false)
  AU.SetIncludeRandom(true)

  ChestAdvisor._judgeQuestReward = savedJudgeMono
  C_Item.GetItemInfo = savedGetInfoMono
  C_Item.IsItemDataCachedByID = savedIsCachedMono
  C_AuctionHouse.GetItemKeyInfo = savedGetKeyMono
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- J. Pre-filter, Item Load, Fixed Upgrades, Stage 2 Buyout & Bid-only
-- ═══════════════════════════════════════════════════════════════════════════════
do
  resetAHMock()
  playerLevelVal = 60
  local ownedSet = { [3010] = 1 }
  local cachedSet = { [3001] = true, [3002] = true, [3010] = true, [3013] = true }
  local requestedLoads = {}

  itemLocMap[3010] = "INVTYPE_HEAD"     -- owned fixed -> skipped
  itemLocMap[3011] = "INVTYPE_CHEST"    -- uncached fixed upgrade -> loads async
  itemLocMap[3012] = "INVTYPE_SHOULDER" -- weak-slot test item
  itemLocMap[3013] = "INVTYPE_HEAD"     -- containsOnlyMine test item

  local nameMap = {
    [3001] = "Helm of Justice",
    [3011] = "Breastplate of Might",
    [3012] = "Pauldrons of Valor",
    [3013] = "My Own Helm",
  }

  local savedGetItemInfo = C_Item.GetItemInfo
  local savedIsCached = C_Item.IsItemDataCachedByID
  local savedRequestLoad = C_Item.RequestLoadItemDataByID
  local savedGetCount = C_Item.GetItemCount
  local savedGetIcon = C_Item.GetItemIconByID

  C_Item.GetItemInfo = function(id)
    local numId = type(id) == "number" and id or tonumber(tostring(id):match("item:(%d+)"))
    if numId and cachedSet[numId] then
      return nameMap[numId] or ("Item " .. numId),
        string.format("|cff0070dd|Hitem:%d::::::::60:::::|h[%s]|h|r", numId, nameMap[numId] or "Item"),
        3, 62, 60, "Armor", "Plate", 1, itemLocMap[numId], 135000 + numId
    end
    return nil
  end
  C_Item.IsItemDataCachedByID = function(id) return cachedSet[id] == true end
  C_Item.RequestLoadItemDataByID = function(id) requestedLoads[#requestedLoads + 1] = id end
  C_Item.GetItemCount = function(id) return ownedSet[id] or 0 end
  C_Item.GetItemIconByID = function(id) return 135000 + id end

  local savedJudge = ChestAdvisor._judgeQuestReward
  ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
    if id == 3001 or id == 3013 then
      return "UPGRADE", "Ret: +8.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.08 } }
    elseif id == 3011 then
      return "UPGRADE", "Ret: +15.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.15 } }
    elseif id == 3002 then
      return "TRADE_OFF", "sidegrade", { verdict = "TRADE_OFF" }
    elseif id == 3012 then
      return "UPGRADE", "Ret: +5.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.05 } }
    end
    return "NOT_UPGRADE", "worse", { verdict = "NOT_UPGRADE" }
  end

  local secretRow = setmetatable({}, { __eq = function() error("secret row compared!") end })
  issecretvalue = function(v) return v == secretRow end

  ahState.browseResults = {
    secretRow,
    -- Non-combat bag -> filtered
    { itemKey = { itemID = 3005, itemLevel = 1, itemSuffix = 0 }, minPrice = 500, totalQuantity = 1 },
    -- Player's own auction -> filtered
    { itemKey = { itemID = 3013, itemLevel = 62, itemSuffix = 0 }, minPrice = 100, totalQuantity = 1, containsOnlyMine = true },
    -- Owned fixed item -> filtered
    { itemKey = { itemID = 3010, itemLevel = 60, itemSuffix = 0 }, minPrice = 100, totalQuantity = 1 },
    -- Uncached fixed upgrade (3011) -> triggers load_fixed
    { itemKey = { itemID = 3011, itemLevel = 62, itemSuffix = 0 }, minPrice = 9000, totalQuantity = 1 },
    -- Cached fixed upgrade (3001)
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 2 },
    -- Fixed TRADE_OFF (3002) -> excluded from upgrades
    { itemKey = { itemID = 3002, itemLevel = 58, itemSuffix = 0 }, minPrice = 2000, totalQuantity = 1 },
  }

  AU.StartScan()
  finishBrowsePasses()
  check(AU.GetStatus().phase == "load_fixed", "J. Uncached fixed item transitions to load_fixed")
  check(#requestedLoads == 1 and requestedLoads[1] == 3011, "J. RequestLoadItemDataByID called for uncached 3011")

  -- Simulate item data arrival for 3011
  cachedSet[3011] = true
  fireEvent("GET_ITEM_INFO_RECEIVED", 3011, true)

  -- Fixed upgrades appear immediately before Stage 2 responses arrive!
  local resBefore = AU.GetResults()
  check(#resBefore == 2, "J. Fixed pass emits 2 upgrades only (excludes owned, mine, bag, trade_off)")
  check(resBefore[1].itemID == 3011 and resBefore[2].itemID == 3001,
    "J. Fixed upgrades sorted best-first (+15% > +8%)")
  check(resBefore[1].priceChecked == false and resBefore[1].buyout == nil and resBefore[1].minPrice == 9000,
    "J. Fixed upgrade starts with priceChecked=false and browse minPrice")

  -- Stage 2 Priority A: buyout + bid-only
  check(AU.GetStatus().phase == "details" and #ahState.searchQueries == 1
    and ahState.searchQueries[1].itemKey.itemID == 3011,
    "J. Stage 2 starts Priority A SendSearchQuery for top upgrade (3011)")

  -- 3011 has exact buyout
  ahState.searchResults["3011:62:0"] = {
    { itemLink = "|cff0070dd|Hitem:3011::::::::60:::::|h[Breastplate of Might]|h|r",
      buyoutAmount = 12000, bidAmount = 8000, quantity = 1 },
    { itemLink = "|cff0070dd|Hitem:3011::::::::60:::::|h[Breastplate of Might]|h|r",
      buyoutAmount = 9500, bidAmount = 7000, quantity = 2 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3011, itemLevel = 62, itemSuffix = 0 })
  check(resBefore[1].priceChecked == true and resBefore[1].buyout == 9500
    and resBefore[1].bid == 7000 and resBefore[1].qty == 3,
    "J. Priority A updates lowest buyout (9500), bid (7000), qty (3), priceChecked=true")

  -- Advance 0.15s pace to query 3001
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  check(#ahState.searchQueries == 2 and ahState.searchQueries[2].itemKey.itemID == 3001,
    "J. Stage 2 advances after 0.15s to query 3001")

  -- 3001 is bid-only (buyoutAmount = 0, minBid = 4200)
  ahState.searchResults["3001:62:0"] = {
    { itemLink = candHelm, buyoutAmount = 0, bidAmount = 0, minBid = 4200, quantity = 1 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3001, itemLevel = 62, itemSuffix = 0 })
  check(resBefore[2].priceChecked == true and resBefore[2].buyout == nil and resBefore[2].bid == 4200,
    "J. Priority A handles bid-only listing (buyout=nil, bid=4200)")
  check(AU.GetStatus().phase == "done" and AU.IsScanning() == false,
    "J. Scan transitions to done after last Priority A query")

  -- Weak-slot scope filter during scan
  local savedGR = pkg.GearRadar
  pkg.GearRadar = {
    Scan = function()
      return { slots = { { slotId = 3, flags = { "outleveled" } }, { slotId = 1, flags = { "no_enchant" } } } }
    end,
  }
  resetAHMock()
  AU.SetScope("weak")
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 }, -- head (no_enchant only -> skip)
    { itemKey = { itemID = 3012, itemLevel = 60, itemSuffix = 0 }, minPrice = 3000, totalQuantity = 1 }, -- shoulder (outleveled -> keep)
  }
  cachedSet[3012] = true
  AU.StartScan()
  finishBrowsePasses()
  check(#AU.GetResults() == 1 and AU.GetResults()[1].itemID == 3012,
    "J. Scope 'weak' filters scan to Gear Radar weak slots only")
  AU.StopScan(false)
  AU.SetScope("all")

  -- Restore mocks
  issecretvalue = function() return false end
  pkg.GearRadar = savedGR
  ChestAdvisor._judgeQuestReward = savedJudge
  C_Item.GetItemInfo = savedGetItemInfo
  C_Item.IsItemDataCachedByID = savedIsCached
  C_Item.RequestLoadItemDataByID = savedRequestLoad
  C_Item.GetItemCount = savedGetCount
  C_Item.GetItemIconByID = savedGetIcon
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- K. Stage 2 Priority B Random-Suffix Grouping, Multi-Link Eval & RescoreCached
-- ═══════════════════════════════════════════════════════════════════════════════
do
  resetAHMock()
  itemLocMap[4001] = "INVTYPE_HEAD"
  itemLocMap[4002] = "INVTYPE_CHEST"

  local linkBear  = "|cff1eff00|Hitem:4001::::::101:0:60:::::|h[Plate Helm of the Bear]|h|r"
  local linkTiger = "|cff1eff00|Hitem:4001::::::102:0:60:::::|h[Plate Helm of the Tiger]|h|r"
  local linkOwl   = "|cff1eff00|Hitem:4001::::::103:0:60:::::|h[Plate Helm of the Owl]|h|r"
  local linkBad   = "|cff1eff00|Hitem:4002::::::201:0:60:::::|h[Tunic of the Whale]|h|r"

  local savedGetIcon = C_Item.GetItemIconByID
  C_Item.GetItemIconByID = function(id) return 140000 + id end

  local savedJudge = ChestAdvisor._judgeQuestReward
  ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
    -- Fixed item 3001: UPGRADE for ret, NOT_UPGRADE for prot
    if id == 3001 then
      if spec.weightsKey == "ret" then
        return "UPGRADE", "Ret: +6.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.06 } }
      end
      return "NOT_UPGRADE", "not tanky", { verdict = "NOT_UPGRADE" }
    end
    -- Random-suffix 4001:
    --   Ret: Tiger (+14%) > Bear (+4%), Owl is TRADE_OFF
    --   Prot: Bear (+18%), Tiger/Owl are NOT_UPGRADE
    if link == linkTiger then
      if spec.weightsKey == "ret" then
        return "UPGRADE", "Ret: +14.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.14 } }
      end
      return "NOT_UPGRADE", "no stam", { verdict = "NOT_UPGRADE" }
    elseif link == linkBear then
      if spec.weightsKey == "ret" then
        return "UPGRADE", "Ret: +4.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.04 } }
      elseif spec.weightsKey == "prot" then
        return "UPGRADE", "Tank: +18.0%", { verdict = "UPGRADE", arbitration = { model = "tank", margin = 0.18 } }
      end
    elseif link == linkOwl then
      return "TRADE_OFF", "int only", { verdict = "TRADE_OFF" }
    elseif link == linkBad then
      return "NOT_UPGRADE", "worse", { verdict = "NOT_UPGRADE" }
    end
    return "UNKNOWN", "unreadable", { verdict = "UNKNOWN" }
  end

  AU.SetOverrideSpec(nil) -- Retribution
  AU.SetIncludeRandom(true)
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
    { itemKey = { itemID = 4001, itemLevel = 58, itemSuffix = 101 }, minPrice = 1200, totalQuantity = 4 },
    { itemKey = { itemID = 4002, itemLevel = 56, itemSuffix = 201 }, minPrice = 800, totalQuantity = 1 },
  }

  AU.StartScan()
  finishBrowsePasses()
  -- Queue should be: Priority A (3001), Priority B (4001, 4002)
  check(AU.GetStatus().total == 3, "K. Detail queue has 1 buyout + 2 suffix queries")

  -- 1. 3001 buyout
  ahState.searchResults["3001:62:0"] = {
    { itemLink = candHelm, buyoutAmount = 4500, quantity = 1 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3001, itemLevel = 62, itemSuffix = 0 })
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)

  -- 2. 4001 random suffix with multiple links
  ahState.searchResults["4001:58:101"] = {
    { itemLink = linkOwl, buyoutAmount = 500, quantity = 1 },
    { itemLink = linkBear, buyoutAmount = 1200, quantity = 2 },
    { itemLink = linkTiger, buyoutAmount = 3400, quantity = 1 },
    { itemLink = linkTiger, buyoutAmount = 2900, quantity = 2 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4001, itemLevel = 58, itemSuffix = 101 })

  local resRet = AU.GetResults()
  check(#resRet == 2 and resRet[1].itemID == 4001 and resRet[1].link == linkTiger
    and resRet[1].buyout == 2900 and resRet[1].qty == 3 and resRet[1].isRandomSuffix == true,
    "K. Random-suffix picks best UPGRADE link (Tiger +14%) with its exact lowest buyout (2900) & qty (3)")

  -- 3. 4002 random suffix (all NOT_UPGRADE)
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  ahState.searchResults["4002:56:201"] = {
    { itemLink = linkBad, buyoutAmount = 800, quantity = 1 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4002, itemLevel = 56, itemSuffix = 201 })
  check(AU.GetStatus().phase == "done" and #AU.GetResults() == 2,
    "K. Non-upgrade random-suffix item is excluded and scan finishes")

  -- Instant RescoreCached on spec switch (zero AH queries!)
  local browseCountBefore = #ahState.browseQueries
  local searchCountBefore = #ahState.searchQueries
  check(AU.SetOverrideSpec("prot") == true, "K. SetOverrideSpec('prot') succeeds")
  check(#ahState.browseQueries == browseCountBefore and #ahState.searchQueries == searchCountBefore,
    "K. SetOverrideSpec re-scores cached items with zero new AH queries")

  local resProt = AU.GetResults()
  check(#resProt == 1 and resProt[1].itemID == 4001 and resProt[1].link == linkBear
    and resProt[1].buyout == 1200 and resProt[1].specName == "Protection",
    "K. RescoreCached drops 3001 and switches 4001 to Bear roll (+18%, buyout 1200) for Protection")

  -- Switch back to Retribution -> 3001 returns with cached buyout=4500 preserved!
  AU.SetOverrideSpec(nil)
  local resBack = AU.GetResults()
  check(#resBack == 2 and resBack[2].itemID == 3001 and resBack[2].buyout == 4500
    and resBack[2].priceChecked == true,
    "K. Switching back restores 3001 with preserved cached buyout=4500 and priceChecked=true")

  -- Unchecking Greens (SetIncludeRandom(false)) immediately hides cached random-suffix upgrades
  AU.SetIncludeRandom(false)
  local resNoRand = AU.GetResults()
  check(#resNoRand == 1 and resNoRand[1].itemID == 3001,
    "K. SetIncludeRandom(false) immediately hides cached random-suffix upgrades via RescoreCached")
  AU.SetIncludeRandom(true)
  check(#AU.GetResults() == 2,
    "K. SetIncludeRandom(true) restores cached random-suffix upgrades via RescoreCached")

  -- Unchecking Greens (SetIncludeRandom(false)) immediately hides BOTH fixed-stat green (quality <= 2)
  -- AND random-suffix items while keeping Rare (quality 3) and Epic (quality 4) upgrades
  resetAHMock()
  AU.SetOverrideSpec(nil)
  AU.SetIncludeRandom(true)
  itemLocMap[3020] = "INVTYPE_CHEST" -- fixed green (quality 2)
  itemLocMap[3021] = "INVTYPE_LEGS"  -- fixed epic (quality 4)
  local linkGreenFixed = "|cff1eff00|Hitem:3020::::::::60:::::|h[Azure Silk Vest]|h|r"
  local linkEpicFixed  = "|cffa335ee|Hitem:3021::::::::60:::::|h[Legplates of Might]|h|r"
  local savedGetInfoK = C_Item.GetItemInfo
  local savedJudgeK = ChestAdvisor._judgeQuestReward
  C_Item.GetItemInfo = function(id)
    local numId = type(id) == "number" and id or tonumber(tostring(id):match("item:(%d+)"))
    if numId == 3020 then
      return "Azure Silk Vest", linkGreenFixed, 2, 60, 60, "Armor", "Cloth", 1, "INVTYPE_CHEST", 143020
    elseif numId == 3021 then
      return "Legplates of Might", linkEpicFixed, 4, 66, 60, "Armor", "Plate", 1, "INVTYPE_LEGS", 143021
    elseif numId == 3001 then
      return "Helm of Justice", candHelm, 3, 62, 60, "Armor", "Plate", 1, "INVTYPE_HEAD", 143001
    end
    return nil
  end
  ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
    if id == 3001 then
      return "UPGRADE", "Ret: +6.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.06 } }
    elseif id == 3020 then
      return "UPGRADE", "Ret: +9.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.09 } }
    elseif id == 3021 then
      return "UPGRADE", "Ret: +12.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.12 } }
    elseif link == linkTiger then
      return "UPGRADE", "Ret: +14.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.14 } }
    end
    return "NOT_UPGRADE", "worse", { verdict = "NOT_UPGRADE" }
  end

  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
    { itemKey = { itemID = 3020, itemLevel = 60, itemSuffix = 0 }, minPrice = 1500, totalQuantity = 1 },
    { itemKey = { itemID = 3021, itemLevel = 66, itemSuffix = 0 }, minPrice = 9000, totalQuantity = 1 },
    { itemKey = { itemID = 4001, itemLevel = 58, itemSuffix = 101 }, minPrice = 1200, totalQuantity = 2 },
  }
  AU.StartScan()
  finishBrowsePasses()
  -- Complete Stage 2 buyouts & suffix
  ahState.searchResults["3021:66:0"] = { { itemLink = linkEpicFixed, buyoutAmount = 9000, quantity = 1 } }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3021, itemLevel = 66, itemSuffix = 0 })
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  ahState.searchResults["3020:60:0"] = { { itemLink = linkGreenFixed, buyoutAmount = 1500, quantity = 1 } }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3020, itemLevel = 60, itemSuffix = 0 })
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  ahState.searchResults["3001:62:0"] = { { itemLink = candHelm, buyoutAmount = 5000, quantity = 1 } }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3001, itemLevel = 62, itemSuffix = 0 })
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  ahState.searchResults["4001:58:101"] = { { itemLink = linkTiger, buyoutAmount = 2900, quantity = 1 } }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4001, itemLevel = 58, itemSuffix = 101 })
  check(#AU.GetResults() == 4, "K. Scan with Greens checked finds 4 upgrades (random, epic, fixed green, rare)")

  AU.SetIncludeRandom(false)
  local resRareEpic = AU.GetResults()
  check(#resRareEpic == 2 and resRareEpic[1].itemID == 3021 and resRareEpic[2].itemID == 3001,
    "K. SetIncludeRandom(false) hides BOTH fixed-stat green (3020) and random-suffix (4001), keeping Epic (3021) and Rare (3001)")

  -- Starting a fresh scan with Greens unchecked also skips fixed-stat green items in evaluateFixedPool
  resetAHMock()
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
    { itemKey = { itemID = 3020, itemLevel = 60, itemSuffix = 0 }, minPrice = 1500, totalQuantity = 1 },
    { itemKey = { itemID = 3021, itemLevel = 66, itemSuffix = 0 }, minPrice = 9000, totalQuantity = 1 },
    { itemKey = { itemID = 4001, itemLevel = 58, itemSuffix = 101 }, minPrice = 1200, totalQuantity = 2 },
  }
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  local resFreshNoGreen = AU.GetResults()
  check(#resFreshNoGreen == 2 and resFreshNoGreen[1].itemID == 3021 and resFreshNoGreen[2].itemID == 3001,
    "K. Fresh scan with Greens unchecked skips fixed-stat green (3020) in evaluateFixedPool while keeping Epic/Rare")
  AU.StopScan(false)
  AU.SetIncludeRandom(true)
  ChestAdvisor._judgeQuestReward = savedJudgeK
  C_Item.GetItemInfo = savedGetInfoK

  -- Switching spec mid-details does not mutate dropped row and still caches incoming price for 3001
  resetAHMock()
  AU.SetOverrideSpec(nil) -- Retribution: 3001 is UPGRADE
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
  }
  AU.StartScan()
  finishBrowsePasses()
  check(AU.GetStatus().phase == "details" and #AU.GetResults() == 1,
    "K. Mid-details spec switch setup: 3001 in details queue")
  AU.SetOverrideSpec("prot") -- Protection: 3001 is NOT_UPGRADE -> dropped from upgrades
  check(#AU.GetResults() == 0 and AU.GetStatus().phase == "details",
    "K. Mid-details SetOverrideSpec('prot') drops 3001 while keeping details phase active")
  ahState.searchResults["3001:62:0"] = {
    { itemLink = candHelm, buyoutAmount = 3700, quantity = 2 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3001, itemLevel = 62, itemSuffix = 0 })
  check(#AU.GetResults() == 0 and AU.GetStatus().phase == "done",
    "K. Mid-details ITEM_SEARCH_RESULTS_UPDATED does not resurrect dropped 3001")
  AU.SetOverrideSpec(nil) -- Back to Retribution: 3001 now has cached buyout=3700!
  local resMidSwitch = AU.GetResults()
  check(#resMidSwitch == 1 and resMidSwitch[1].buyout == 3700 and resMidSwitch[1].qty == 2
    and resMidSwitch[1].priceChecked == true,
    "K. Mid-details cached buyout (3700) is preserved when switching back to Retribution")

  ChestAdvisor._judgeQuestReward = savedJudge
  C_Item.GetItemIconByID = savedGetIcon
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- L. Throttle Gate, Stale Generation Guard & Search Timeout
-- ═══════════════════════════════════════════════════════════════════════════════
do
  resetAHMock()
  ahState.throttledReady = false

  AU.StartScan()
  check(#ahState.browseQueries == 0,
    "L. StartScan waits when IsThrottledMessageSystemReady() is false")
  local timeoutBeforeReady = 0
  for _, t in ipairs(timerQueue) do
    if t.delay == AU.BROWSE_TIMEOUT_SEC then timeoutBeforeReady = timeoutBeforeReady + 1 end
  end
  check(timeoutBeforeReady == 0,
    "B4-53: BROWSE_TIMEOUT_SEC is NOT scheduled before throttle clears and query fires")
  fireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  check(#ahState.browseQueries == 1,
    "L. AUCTION_HOUSE_THROTTLED_SYSTEM_READY resumes SendBrowseQuery")
  local timeoutAfterReady = 0
  for _, t in ipairs(timerQueue) do
    if t.delay == AU.BROWSE_TIMEOUT_SEC then timeoutAfterReady = timeoutAfterReady + 1 end
  end
  check(timeoutAfterReady == 1,
    "B4-53: BROWSE_TIMEOUT_SEC IS scheduled once SendBrowseQuery fires")

  -- Capture timers from first scan, cancel/restart, and ensure stale timers & events do nothing
  local savedJudge = ChestAdvisor._judgeQuestReward
  ChestAdvisor._judgeQuestReward = function(link, loc, id)
    if id == 3001 then
      return "UPGRADE", "Ret: +6.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.06 } }
    end
    return "NOT_UPGRADE", "", { verdict = "NOT_UPGRADE" }
  end

  local staleTimers = {}
  for i, t in ipairs(timerQueue) do staleTimers[i] = t end
  ahState.throttledReady = true
  AU.StartScan() -- increments scanGen; stale scan's 15s timeout must be ignored
  for _, t in ipairs(staleTimers) do t.fn() end
  check(AU.GetStatus().phase == "browse" and AU.IsScanning() == true,
    "L. Stale generation timeout does not corrupt new scan")

  -- Now test Stage 2 SEARCH_TIMEOUT_SEC (3.0s) advancing past a stalled query
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
  }
  finishBrowsePasses()
  check(AU.GetStatus().phase == "details" and AU.GetStatus().checked == 0,
    "L. Scan entered details phase for 3001")

  -- Mismatched ITEM_SEARCH_RESULTS_UPDATED key is ignored
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 9999, itemLevel = 1, itemSuffix = 0 })
  check(AU.GetStatus().checked == 0 and AU.GetStatus().phase == "details",
    "L. Mismatched ITEM_SEARCH_RESULTS_UPDATED key is ignored")

  -- Fire 3.0s search timeout -> advances checked to 1 and schedules 0.15s next -> done
  flushTimers(function(d) return d == AU.SEARCH_TIMEOUT_SEC end)
  check(AU.GetStatus().checked == 1, "L. SEARCH_TIMEOUT_SEC increments checked")
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  check(AU.GetStatus().phase == "done", "L. Scan finishes cleanly after search timeout")

  ChestAdvisor._judgeQuestReward = savedJudge
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- M. OpenInAH Click-Through Navigation (Exact Match & Timeout Fallback)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  resetAHMock()
  local savedJudge = ChestAdvisor._judgeQuestReward
  ChestAdvisor._judgeQuestReward = function(link, loc, id)
    if id == 3001 then
      return "UPGRADE", "Ret: +6.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.06 } }
    end
    return "NOT_UPGRADE", "", { verdict = "NOT_UPGRADE" }
  end

  -- Start a scan, finish fixed pass so results exist, leave in details phase
  ahState.browseResults = {
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
  }
  AU.StartScan()
  finishBrowsePasses()
  check(AU.IsScanning() == true and #AU.GetResults() == 1, "M. Scan active with 1 result before OpenInAH")

  local entry = AU.GetResults()[1]

  -- Combat & AH hidden fail-closed
  InCombatLockdown = function() return true end
  check(AU.OpenInAH(entry) == false and AU.IsScanning() == true,
    "M. OpenInAH fails closed in combat without stopping scan")
  InCombatLockdown = function() return false end

  ahShown = false
  check(AU.OpenInAH(entry) == false and AU.IsScanning() == true,
    "M. OpenInAH fails closed when AH hidden")
  ahShown = true

  -- Click-through succeeds: stops scan keeping results, sets Buy mode, sets SearchBox, sends browse
  ahState.browseQueries = {}
  local okOpen = AU.OpenInAH(entry)
  check(okOpen == true, "M. OpenInAH returns true")
  check(AU.IsScanning() == false and AU.GetStatus().phase == "stopped" and #AU.GetResults() == 1,
    "M. OpenInAH stops active scan while preserving found upgrades")
  check(ahCalls.displayMode == AuctionHouseFrameDisplayMode.Buy,
    "M. OpenInAH switches AuctionHouseFrame to Buy mode")
  check(type(ahCalls.searchText) == "string" and ahCalls.searchText ~= "",
    "M. OpenInAH populates SearchBox text")
  check(#ahState.browseQueries == 1 and ahState.browseQueries[1].searchString == ahCalls.searchText,
    "M. OpenInAH sends fresh browse query for item name")

  local wrongIlvl = { itemKey = { itemID = 3001, itemLevel = 55, itemSuffix = 0 }, minPrice = 2000 }
  local exactRow  = { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000 }
  ahState.browseResults = { wrongIlvl, exactRow }
  fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  check(ahCalls.selected == nil, "M. SelectBrowseResult waits 0.1s defer")
  flushTimers(function(d) return d == AU.PICKER_SELECT_DELAY_SEC end)
  check(ahCalls.selected == exactRow, "M. OpenInAH selects exact itemID+itemLevel+itemSuffix match")

  -- Timeout fallback when browse event never arrives
  ahCalls.selected = nil
  clearTimers()
  AU.OpenInAH(entry)
  flushTimers(function(d) return d == AU.PICKER_TIMEOUT_SEC end)
  check(ahCalls.selected == entry.browseResult,
    "M. OpenInAH falls back to cached entry.browseResult on 3.0s timeout")

  ChestAdvisor._judgeQuestReward = savedJudge
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- N. SetEnabled(false) Stop, Runtime Show/Close/Combat-Defer, Slash & ProbeLine
-- ═══════════════════════════════════════════════════════════════════════════════
do
  resetAHMock()
  local savedPanel = AU.Panel
  local panelLog = {}
  AU.Panel = {
    OnAuctionHouseShow = function() panelLog[#panelLog + 1] = "show" end,
    OnAuctionHouseClosed = function() panelLog[#panelLog + 1] = "closed" end,
    OnDisabled = function() panelLog[#panelLog + 1] = "disabled" end,
    OnEnabled = function() panelLog[#panelLog + 1] = "enabled" end,
    Toggle = function() panelLog[#panelLog + 1] = "toggle" end,
    Show = function() panelLog[#panelLog + 1] = "panel_show" end,
  }

  -- AUCTION_HOUSE_SHOW deferred in combat, fires on PLAYER_REGEN_ENABLED
  InCombatLockdown = function() return true end
  fireEvent("AUCTION_HOUSE_SHOW")
  check(AU._deferredShow == true and #panelLog == 0,
    "N. AUCTION_HOUSE_SHOW defers during combat")
  InCombatLockdown = function() return false end
  ahShown = true
  fireEvent("PLAYER_REGEN_ENABLED")
  check(AU._deferredShow == false and panelLog[#panelLog] == "show",
    "N. PLAYER_REGEN_ENABLED triggers deferred OnAuctionHouseShow")

  -- Normal AUCTION_HOUSE_SHOW schedules 0s defer
  fireEvent("AUCTION_HOUSE_SHOW")
  flushTimers(function(d) return d == 0 end)
  check(panelLog[#panelLog] == "show", "N. Normal AUCTION_HOUSE_SHOW calls Panel.OnAuctionHouseShow")

  -- SetEnabled(false) stops active scan and calls Panel.OnDisabled
  AU.StartScan()
  check(AU.IsScanning() == true, "N. Scan active before SetEnabled(false)")
  AU.SetEnabled(false)
  check(AU.IsScanning() == false and AU.GetStatus().phase == "idle"
    and panelLog[#panelLog] == "disabled",
    "N. SetEnabled(false) stops scan and notifies Panel.OnDisabled")
  check(AU.ProbeLine() == "ah upgrades: off", "N. ProbeLine reports off when disabled")

  AU.SetEnabled(true)
  check(panelLog[#panelLog] == "enabled", "N. SetEnabled(true) notifies Panel.OnEnabled")
  check(AU.ProbeLine():find("^ah upgrades: on"), "N. ProbeLine reports on when enabled and armed")

  -- AUCTION_HOUSE_CLOSED stops scan & notifies panel
  AU.StartScan()
  fireEvent("AUCTION_HOUSE_CLOSED")
  check(AU.IsScanning() == false and panelLog[#panelLog] == "closed",
    "N. AUCTION_HOUSE_CLOSED stops active scan and calls Panel.OnAuctionHouseClosed")

  -- HandleSlash commands
  C.ClearChat()
  ahShown = true
  AU.HandleSlash("")
  check(panelLog[#panelLog] == "toggle", "N. HandleSlash('') toggles panel when AH is shown")

  AU.HandleSlash("scan")
  check(panelLog[#panelLog] == "panel_show" and AU.IsScanning() == true,
    "N. HandleSlash('scan') shows panel and starts scan")
  AU.StopScan(false)

  AU.HandleSlash("off")
  check(AU.Enabled() == false and C.ChatHas("disabled"), "N. HandleSlash('off') disables")
  AU.HandleSlash("on")
  check(AU.Enabled() == true and C.ChatHas("enabled"), "N. HandleSlash('on') enables")
  AU.HandleSlash("status")
  check(C.ChatHas("ah upgrades: on"), "N. HandleSlash('status') prints ProbeLine")

  ahShown = false
  C.ClearChat()
  AU.HandleSlash("")
  check(C.ChatHas("Open the Auction House"), "N. HandleSlash('') prints hint when AH closed")

  AU.Panel = savedPanel
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- O. Task 3 Panel Lazy Build, Anchoring, Guards & FormatMoney
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Build a real wowclient frame for AuctionHouseFrame with HookScript/SetScript spies
  local ahHooks = {}
  local ahSetScriptCalled = false
  local ahFrame = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
  ahFrame:SetSize(800, 540)
  ahFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 100, -100)
  ahFrame:SetFrameStrata("HIGH")
  ahFrame:SetFrameLevel(10)
  ahFrame.IsShown = function() return ahShown end
  ahFrame.SetDisplayMode = function(_, mode) ahCalls.displayMode = mode end
  ahFrame.SelectBrowseResult = function(_, res) ahCalls.selected = res end
  ahFrame.SearchBar = {
    SearchBox = {
      SetText = function(_, txt) ahCalls.searchText = txt end,
    },
  }
  ahFrame.HookScript = function(_, scriptName, fn)
    ahHooks[scriptName] = ahHooks[scriptName] or {}
    ahHooks[scriptName][#ahHooks[scriptName] + 1] = fn
  end
  ahFrame.SetScript = function()
    ahSetScriptCalled = true
  end

  local showUIPanelHooks = {}
  local savedHookSecureFunc = hooksecurefunc
  hooksecurefunc = function(name, fn)
    if name == "ShowUIPanel" and type(fn) == "function" then
      showUIPanelHooks[#showUIPanelHooks + 1] = fn
    end
  end

  -- Zero frames created at Panel.lua load time (loaded once from MightiePack.toc)
  local P = pkg.AuctionUpgradesPanel
  check(type(P) == "table" and AU.Panel == P, "O. Panel.lua exports pkg.AuctionUpgradesPanel and AU.Panel")
  check(frameCountBeforePanel ~= nil and frameCountAfterPanel == frameCountBeforePanel,
    "O. Zero frames created at Panel.lua load time")
  check(P.State().built == false and P.State().panelShown == false and P.State().buttonShown == false,
    "O. P.State() reports unbuilt before OnAuctionHouseShow")

  -- FormatMoney tests (including secret guard, currency providers, ~pending, bid )
  local trapMeta = {
    __eq = function() error("secret value compared!") end,
    __lt = function() error("secret value ordered!") end,
  }
  local secretVal = setmetatable({}, trapMeta)
  issecretvalue = function(v) return v == secretVal end
  check(P.FormatMoney(secretVal) == "", "O. FormatMoney screens secret value safely")
  issecretvalue = function() return false end

  check(P.FormatMoney(nil) == "" and P.FormatMoney(0) == "" and P.FormatMoney(-50) == "",
    "O. FormatMoney returns '' for nil/0/negative")
  check(P.FormatMoney(12345) == "1g 23s 45c", "O. FormatMoney fallback formats g/s/c")
  check(P.FormatMoney(12345, true, false) == "~1g 23s 45c", "O. FormatMoney prefixes ~ when pending")
  check(P.FormatMoney(12345, false, true) == "bid 1g 23s 45c", "O. FormatMoney prefixes 'bid ' when bidOnly")
  check(P.FormatMoney(12345, true, true) == "bid 1g 23s 45c", "O. FormatMoney prefers 'bid ' over ~ when bidOnly")

  GetCoinTextureString = function(c) return "GCT:" .. tostring(c) end
  check(P.FormatMoney(500) == "GCT:500", "O. FormatMoney uses GetCoinTextureString when available")
  C_CurrencyInfo = { GetCoinTextureString = function(c) return "CCI:" .. tostring(c) end }
  check(P.FormatMoney(500) == "CCI:500", "O. FormatMoney prefers C_CurrencyInfo.GetCoinTextureString")
  C_CurrencyInfo = nil
  GetCoinTextureString = nil

  -- Disabled guard: OnAuctionHouseShow builds nothing when AU.Enabled() == false
  AU.SetEnabled(false)
  ahShown = true
  check(P.OnAuctionHouseShow() == false and P.State().built == false,
    "O. OnAuctionHouseShow builds nothing when AU.Enabled() == false")

  -- Hidden AH guard: returns false and shows nothing when AuctionHouseFrame is hidden
  ahShown = false
  AU.SetEnabled(true)
  check(P.OnAuctionHouseShow() == false and P.State().built == false
    and P.State().panelShown == false and P.State().buttonShown == false,
    "O. OnAuctionHouseShow returns false and does not show panel/button when AuctionHouseFrame is hidden")

  -- Combat guard: defers build when InCombatLockdown() == true
  ahShown = true
  InCombatLockdown = function() return true end
  check(P.OnAuctionHouseShow() == false and P.State().built == false and P.State().deferred == true,
    "O. OnAuctionHouseShow defers build in combat")
  InCombatLockdown = function() return false end

  -- AutoOpen == false shows button only, keeps panel hidden until P.Show() / click
  AU.SetAutoOpen(false)
  AU.SetDock(8, -12)
  check(P.OnAuctionHouseShow() == true, "O. OnAuctionHouseShow builds UI out of combat")
  do
    local st = P.State()
    check(st.built == true and st.deferred == false and st.buttonShown == true and st.panelShown == false,
      "O. AutoOpen == false shows toggle button and keeps panel hidden")
  end
  check(ahSetScriptCalled == false, "O. Panel never calls SetScript on AuctionHouseFrame")
  check(ahHooks.OnShow and #ahHooks.OnShow == 1 and ahHooks.OnHide and #ahHooks.OnHide == 1,
    "O. Panel installs HookScript OnShow and OnHide on AuctionHouseFrame")
  check(#showUIPanelHooks == 1, "O. Panel hooks ShowUIPanel via hooksecurefunc")

  -- Verify exact anchor & geometry of MightiePackAHButton and MightiePackAHPanel
  local btn = rawget(_G, "MightiePackAHButton")
  local pnl = rawget(_G, "MightiePackAHPanel")
  check(type(btn) == "table" and type(pnl) == "table", "O. Named frames MightiePackAHButton and MightiePackAHPanel exist")
  do
    local pt, rel, relPt, ox, oy = btn:GetPoint(1)
    check(pt == "BOTTOMLEFT" and rel == ahFrame and relPt == "TOPLEFT" and ox == 0 and oy == 4,
      "O. MightiePackAHButton anchored BOTTOMLEFT to AuctionHouseFrame TOPLEFT (0, 4)")
    local ppt, prel, prelPt, pox, poy = pnl:GetPoint(1)
    check(ppt == "TOPLEFT" and prel == ahFrame and prelPt == "TOPRIGHT" and pox == 8 and poy == -12,
      "O. MightiePackAHPanel anchored TOPLEFT to AuctionHouseFrame TOPRIGHT at saved dock (8, -12)")
    check(pnl:GetWidth() == 352 and pnl:GetHeight() == 540,
      "O. MightiePackAHPanel size is 352 x 540")
    check(pnl:GetFrameStrata() == "HIGH" and pnl:GetFrameLevel() == 50,
      "O. Panel syncs AuctionHouseFrame strata ('HIGH') and level (min(10+40, 9000) = 50)")
    check(type(P.scrollList) == "table" and type(P.scrollList.cue) == "table"
      and P.scrollList.cue:GetFrameLevel() > pnl:GetFrameLevel(),
      "O. scrollList.cue frame level stays strictly above panel frame level after P.Dock()")
  end

  -- Clicking toggle button when panel hidden shows panel (and starts scan)
  resetAHMock()
  C.FireScript(btn, "OnClick")
  check(P.State().panelShown == true, "O. Clicking MightiePackAHButton shows hidden panel")
  check(AU.IsScanning() == true, "O. Clicking MightiePackAHButton starts scan when not scanning")
  check(btn:GetText() == "MightiePack: Scanning...", "O. Toggle button label updates while scanning")
  check(P.scanButton:GetText() == "Stop Scan", "O. Primary scan button updates to 'Stop Scan' while scanning")
  AU.StopScan(false)
  check(btn:GetText() == "MightiePack: Find Upgrades", "O. Toggle button label restores after stop")
  check(P.scanButton:GetText() == "Search Auction House", "O. Primary scan button restores after stop")

  -- ShowUIPanel hook steps panel level/strata cleanly when another panel opens
  local otherPanel = CreateFrame("Frame", "SpellBookFrame", UIParent)
  showUIPanelHooks[1](otherPanel)
  check(pnl:GetFrameStrata() == "HIGH" and pnl:GetFrameLevel() <= 11,
    "O. ShowUIPanel hook steps panel level down cleanly while matching AuctionHouseFrame strata")

  -- Close button hides panel only, keeps toggle button shown
  C.FireScript(P.closeButton, "OnClick")
  check(P.State().panelShown == false and P.State().buttonShown == true,
    "O. Close button hides panel while keeping toggle button visible")

  -- AutoOpen == true shows both button and panel
  AU.SetAutoOpen(true)
  P.OnAuctionHouseShow()
  check(P.State().panelShown == true and P.State().buttonShown == true,
    "O. AutoOpen == true shows both button and panel on OnAuctionHouseShow")

  -- OnDisabled hides immediately; OnEnabled restores when AH is shown
  AU.SetEnabled(false)
  check(P.State().panelShown == false and P.State().buttonShown == false,
    "O. AU.SetEnabled(false) hides panel and button immediately")
  AU.SetEnabled(true)
  check(P.State().panelShown == true and P.State().buttonShown == true,
    "O. AU.SetEnabled(true) while AH shown re-opens panel and button")

  -- OnDragStop computes offset relative to AuctionHouseFrame TOPRIGHT and persists dock
  pnl:ClearAllPoints()
  pnl:SetPoint("TOPLEFT", ahFrame, "TOPRIGHT", 24, -36)
  C.FireScript(pnl, "OnDragStart")
  C.FireScript(pnl, "OnDragStop")
  local savedDock = AU.GetDock()
  check(savedDock.x == 24 and savedDock.y == -36,
    "O. OnDragStop computes and persists dock offset (24, -36)")
  AU.SetDock(4, 0)
  P.Dock()

  -- ═══════════════════════════════════════════════════════════════════════════
  -- P. Task 3 Rows, Quality Colors, Hover Tooltip (Override vs Follow), Click
  -- ═══════════════════════════════════════════════════════════════════════════
  resetAHMock()
  ahShown = true
  AU.SetOverrideSpec(nil)
  AU.SetScope("all")
  AU.SetIncludeRandom(true)

  local savedGetInfo = C_Item.GetItemInfo
  local savedGetIcon = C_Item.GetItemIconByID
  local savedGetQual = C_Item.GetItemQualityColor
  local savedGetKeyInfo = C_AuctionHouse.GetItemKeyInfo
  local savedJudge = ChestAdvisor._judgeQuestReward

  C_AuctionHouse.GetItemKeyInfo = function() return nil end
  C_Item.GetItemIconByID = function(id) return 150000 + id end
  C_Item.GetItemQualityColor = function(q)
    if q == 4 then return 0.64, 0.21, 0.93 end
    if q == 3 then return 0.00, 0.44, 0.87 end
    return 0.12, 1.00, 0.00
  end
  C_Item.GetItemInfo = function(id)
    local numId = type(id) == "number" and id or tonumber(tostring(id):match("item:(%d+)"))
    if numId == 3001 then
      return "Helm of Justice", candHelm, 3, 62, 60, "Armor", "Plate", 1, "INVTYPE_HEAD", 153001
    elseif numId == 3011 then
      return "Breastplate of Might", "|cffa335ee|Hitem:3011::::::::60:::::|h[Breastplate of Might]|h|r", 4, 66, 60, "Armor", "Plate", 1, "INVTYPE_CHEST", 153011
    elseif numId == 3012 then
      return "Pauldrons of Valor", "|cff1eff00|Hitem:3012::::::::60:::::|h[Pauldrons of Valor]|h|r", 2, 58, 60, "Armor", "Plate", 1, "INVTYPE_SHOULDER", 153012
    end
    return nil
  end
  ChestAdvisor._judgeQuestReward = function(link, loc, id, spec)
    if id == 3011 then
      return "UPGRADE", "Ret: +15.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.15 } }
    elseif id == 3001 then
      return "UPGRADE", "Ret: +8.0%", { verdict = "UPGRADE", arbitration = { model = "physical", margin = 0.08 } }
    elseif id == 3012 then
      return "UPGRADE", "Tank: +11.0%", { verdict = "UPGRADE", arbitration = { model = "tank", margin = 0.11 } }
    end
    return "NOT_UPGRADE", "", { verdict = "NOT_UPGRADE" }
  end

  ahState.browseResults = {
    { itemKey = { itemID = 3011, itemLevel = 66, itemSuffix = 0 }, minPrice = 20000, totalQuantity = 2 },
    { itemKey = { itemID = 3001, itemLevel = 62, itemSuffix = 0 }, minPrice = 5000, totalQuantity = 1 },
    { itemKey = { itemID = 3012, itemLevel = 58, itemSuffix = 0 }, minPrice = 3000, totalQuantity = 3 },
  }

  AU.StartScan()
  finishBrowsePasses()
  -- Before Stage 2 finishes, all 3 rows have pending ~minPrice
  check(P.State().rowCount == 3, "P. Panel renders 3 upgrade rows after browse")
  check(P.rows[1].name:GetText() == "Breastplate of Might", "P. Row 1 shows top upgrade (+15%)")
  check(P.rows[1].gain:GetText() == "Chest \194\183 +15.0% (physical)", "P. Row 1 shows gainText")
  check(P.rows[1].price:GetText() == "~2g 0s 0c", "P. Row 1 shows pending ~minPrice before Stage 2")
  do
    local r, g, b = P.rows[1].name:GetTextColor()
    check(math.abs(r - 0.64) < 0.01 and math.abs(g - 0.21) < 0.01 and math.abs(b - 0.93) < 0.01,
      "P. Row 1 item name uses quality color")
  end

  -- Complete Stage 2 queries: 3011 exact buyout (15000), 3012 bid-only (4200), 3001 buyout (5000)
  ahState.searchResults["3011:66:0"] = {
    { itemLink = "|cffa335ee|Hitem:3011::::::::60:::::|h[Breastplate of Might]|h|r", buyoutAmount = 15000, quantity = 4 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3011, itemLevel = 66, itemSuffix = 0 })
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  ahState.searchResults["3012:58:0"] = {
    { itemLink = "|cff1eff00|Hitem:3012::::::::60:::::|h[Pauldrons of Valor]|h|r", buyoutAmount = 0, bidAmount = 0, minBid = 4200, quantity = 2 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3012, itemLevel = 58, itemSuffix = 0 })
  flushTimers(function(d) return d == AU.QUERY_PACE_SEC end)
  ahState.searchResults["3001:62:0"] = {
    { itemLink = candHelm, buyoutAmount = 5000, quantity = 1 },
  }
  fireEvent("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 3001, itemLevel = 62, itemSuffix = 0 })

  check(P.rows[1].price:GetText() == "1g 50s 0c", "P. Row 1 updates to exact buyout '1g 50s 0c'")
  check(P.rows[2].name:GetText() == "Pauldrons of Valor" and P.rows[2].price:GetText() == "bid 42s 0c",
    "P. Row 2 updates to bid-only 'bid 42s 0c'")

  -- Tooltip spy on GameTooltip
  local tipLog = { owner = nil, hyperlink = nil, lines = {}, shown = false, hidden = false }
  local savedGT = GameTooltip
  GameTooltip = {
    SetOwner = function(_, owner, anchor)
      tipLog.owner = owner
      tipLog.anchor = anchor
      tipLog.lines = {}
      tipLog.hyperlink = nil
      tipLog.shown = false
      tipLog.hidden = false
    end,
    SetHyperlink = function(_, link) tipLog.hyperlink = link end,
    SetItemByID = function(_, id) tipLog.itemID = id end,
    AddLine = function(_, text, r, g, b)
      tipLog.lines[#tipLog.lines + 1] = { text = text, r = r, g = g, b = b }
    end,
    Show = function() tipLog.shown = true end,
    Hide = function() tipLog.hidden = true end,
  }

  local function findTipLine(needle)
    for _, l in ipairs(tipLog.lines) do
      if type(l.text) == "string" and l.text:find(needle, 1, true) then
        return l
      end
    end
    return nil
  end

  -- Hover while following active Touchstone spec (override nil): NO "AH Scan (" line
  C.FireScript(P.rows[1].card, "OnEnter")
  check(tipLog.owner == P.rows[1].card and tipLog.anchor == "ANCHOR_RIGHT" and tipLog.shown == true,
    "P. Row OnEnter sets GameTooltip owner ANCHOR_RIGHT and calls Show")
  check(type(tipLog.hyperlink) == "string" and tipLog.hyperlink:find("3011", 1, true) ~= nil,
    "P. Row OnEnter calls GameTooltip:SetHyperlink with item link")
  check(findTipLine("AH Scan (") == nil,
    "P. Row OnEnter omits 'AH Scan (<Spec>):' line when following active Touchstone spec")
  check(findTipLine("Cheapest buyout: 1g 50s 0c") ~= nil,
    "P. Row OnEnter shows cheapest buyout line")
  check(findTipLine("4 listed") ~= nil, "P. Row OnEnter shows listed quantity")
  check(findTipLine("Click to view in Auction House") ~= nil, "P. Row OnEnter shows click hint")
  C.FireScript(P.rows[1].card, "OnLeave")
  check(tipLog.hidden == true, "P. Row OnLeave hides GameTooltip")

  -- Hover bid-only row
  C.FireScript(P.rows[2].card, "OnEnter")
  check(findTipLine("No buyout \226\128\148 bids only") ~= nil and findTipLine("Lowest bid: 42s 0c") ~= nil,
    "P. Bid-only row OnEnter shows 'No buyout — bids only' and 'Lowest bid'")
  C.FireScript(P.rows[2].card, "OnLeave")

  -- Hover with override spec active -> appends "AH Scan (<SpecName>): Upgrade — <reason>" colored ledgerUpgrade
  AU.SetOverrideSpec("prot")
  check(P.State().rowCount == 3, "P. Switching override spec to 'prot' refreshes rows")
  C.FireScript(P.rows[1].card, "OnEnter")
  local ovLine = findTipLine("AH Scan (Protection): Upgrade \226\128\148 ")
  check(ovLine ~= nil, "P. Override spec OnEnter appends 'AH Scan (Protection): Upgrade — <reason>'")
  if ovLine then
    local lr, lg, lb = pkg.Theme.R("ledgerUpgrade")
    check(math.abs(ovLine.r - lr) < 0.001 and math.abs(ovLine.g - lg) < 0.001 and math.abs(ovLine.b - lb) < 0.001,
      "P. Override spec tooltip line uses T.R('ledgerUpgrade') color")
  end
  C.FireScript(P.rows[1].card, "OnLeave")

  -- Row OnClick calls AU.OpenInAH(entry)
  ahCalls.displayMode = nil
  ahCalls.searchText = nil
  C.FireScript(P.rows[1].card, "OnClick")
  check(ahCalls.displayMode == AuctionHouseFrameDisplayMode.Buy
    and type(ahCalls.searchText) == "string" and ahCalls.searchText ~= "",
    "P. Row OnClick triggers AU.OpenInAH(entry)")

  GameTooltip = savedGT
  C_Item.GetItemInfo = savedGetInfo
  C_Item.GetItemIconByID = savedGetIcon
  C_Item.GetItemQualityColor = savedGetQual
  C_AuctionHouse.GetItemKeyInfo = savedGetKeyInfo
  ChestAdvisor._judgeQuestReward = savedJudge

  -- ═══════════════════════════════════════════════════════════════════════════
  -- Q. Spec Dropdown, Scope Controls, Greens Checkbox & AH Close Hook
  -- ═══════════════════════════════════════════════════════════════════════════
  local dd = P.specDropdown
  check(type(dd) == "table" and type(dd.button) == "table", "Q. Spec dropdown exists")
  check(dd.button:GetWidth() == 168, "Q. Spec dropdown trigger button width is 168")
  C.FireScript(dd.button, "OnClick")
  check(dd.menu:IsShown() == true, "Q. Clicking spec dropdown opens menu")
  check(dd.menu:GetWidth() >= 220 and dd.menu:GetWidth() == 224,
    "Q. Spec dropdown popup menu width is 224 (>= 220) to fit long spec names")
  local optLabels = {}
  local radarRow, followRow
  for _, rowBtn in ipairs(dd.rows) do
    if rowBtn:IsShown() and type(rowBtn._entry) == "table" then
      optLabels[#optLabels + 1] = rowBtn._entry.label
      if rowBtn._entry.value == "__radar__" then radarRow = rowBtn end
      if rowBtn._entry.value == "__auto__" then followRow = rowBtn end
    end
  end
  check(#optLabels == 5 and optLabels[1] == "Follow Touchstone"
    and optLabels[2] == "Holy" and optLabels[3] == "Protection"
    and optLabels[4] == "Retribution" and optLabels[5] == "Open Gear Radar",
    "Q. Spec dropdown lists Follow Touchstone, class specs, and Open Gear Radar")

  -- Clicking Follow Touchstone clears override spec
  check(type(followRow) == "table", "Q. Follow Touchstone menu row exists")
  C.FireScript(followRow, "OnClick")
  check(AU.GetOverrideSpec() == nil, "Q. Clicking Follow Touchstone clears override spec")

  -- Clicking Open Gear Radar opens touchstone/radar
  local winCalls = {}
  local savedWindow = pkg.Window
  pkg.Window = {
    Open = function(tab) winCalls[#winCalls + 1] = "open:" .. tostring(tab) end,
    SelectNav = function(nav) winCalls[#winCalls + 1] = "nav:" .. tostring(nav) end,
  }
  C.FireScript(dd.button, "OnClick")
  C.FireScript(radarRow, "OnClick")
  check(#winCalls == 2 and winCalls[1] == "open:touchstone" and winCalls[2] == "nav:radar",
    "Q. Clicking 'Open Gear Radar' calls Window.Open('touchstone') and Window.SelectNav('radar')")
  pkg.Window = savedWindow

  -- Scope buttons & Greens checkbox
  C.FireScript(P.weakSlotsButton, "OnClick")
  check(AU.Scope() == "weak", "Q. Clicking Weak slots sets AU.Scope('weak')")
  C.FireScript(P.allSlotsButton, "OnClick")
  check(AU.Scope() == "all", "Q. Clicking All slots sets AU.Scope('all')")

  P.greensCheckbox:SetChecked(false)
  C.FireScript(P.greensCheckbox, "OnClick")
  check(AU.IncludeRandom() == false, "Q. Unchecking Greens updates AU.IncludeRandom(false)")
  P.greensCheckbox:SetChecked(true)
  C.FireScript(P.greensCheckbox, "OnClick")
  check(AU.IncludeRandom() == true, "Q. Checking Greens updates AU.IncludeRandom(true)")

  -- Hovering Greens checkbox and scope buttons invokes GameTooltip with helpful text
  do
    local ctrlTip = { owner = nil, title = nil, lines = {}, shown = false, hidden = false }
    local savedGT2 = GameTooltip
    GameTooltip = {
      SetOwner = function(_, owner, anchor)
        ctrlTip.owner = owner
        ctrlTip.anchor = anchor
        ctrlTip.lines = {}
        ctrlTip.title = nil
        ctrlTip.shown = false
        ctrlTip.hidden = false
      end,
      SetText = function(_, txt) ctrlTip.title = txt end,
      AddLine = function(_, txt) ctrlTip.lines[#ctrlTip.lines + 1] = txt end,
      Show = function() ctrlTip.shown = true end,
      Hide = function() ctrlTip.hidden = true end,
    }

    C.FireScript(P.greensCheckbox, "OnEnter")
    check(ctrlTip.owner == P.greensCheckbox and ctrlTip.shown == true
      and ctrlTip.title == "Include Uncommon (green) gear"
      and type(ctrlTip.lines[1]) == "string"
      and ctrlTip.lines[1]:find("Rare (blue) and Epic (purple)", 1, true) ~= nil,
      "Q. Hovering Greens checkbox shows GameTooltip explaining Uncommon vs Rare/Epic gear")
    C.FireScript(P.greensCheckbox, "OnLeave")
    check(ctrlTip.hidden == true, "Q. Leaving Greens checkbox hides GameTooltip")

    C.FireScript(P.allSlotsButton, "OnEnter")
    check(ctrlTip.owner == P.allSlotsButton and ctrlTip.shown == true
      and ctrlTip.title == "All slots",
      "Q. Hovering All slots button shows GameTooltip")
    C.FireScript(P.allSlotsButton, "OnLeave")
    check(ctrlTip.hidden == true, "Q. Leaving All slots button hides GameTooltip")

    C.FireScript(P.weakSlotsButton, "OnEnter")
    check(ctrlTip.owner == P.weakSlotsButton and ctrlTip.shown == true
      and ctrlTip.title == "Weak slots (Gear Radar)",
      "Q. Hovering Weak slots button shows GameTooltip")
    C.FireScript(P.weakSlotsButton, "OnLeave")
    check(ctrlTip.hidden == true, "Q. Leaving Weak slots button hides GameTooltip")

    GameTooltip = savedGT2
  end

  -- AuctionHouseFrame OnHide HookScript hides panel & button (and closes dropdown menu)
  C.FireScript(dd.button, "OnClick")
  check(dd.menu:IsShown() == true, "Q. Menu open before AH close")
  ahHooks.OnHide[1]()
  check(P.State().panelShown == false and P.State().buttonShown == false and dd.menu:IsShown() == false,
    "Q. AuctionHouseFrame OnHide hook hides panel, button, and closes dropdown menu")

  -- Error status colors statusFS with T.R('warning')
  P.Show()
  AU.SetEnabled(false)
  AU.StartScan()
  do
    local wr, wg, wb = pkg.Theme.R("warning")
    local sr, sg, sb = P.statusFS:GetTextColor()
    check(math.abs(sr - wr) < 0.001 and math.abs(sg - wg) < 0.001 and math.abs(sb - wb) < 0.001,
      "Q. Error status colors statusFS with T.R('warning')")
  end
  AU.SetEnabled(true)
  ahShown = false
  P.OnAuctionHouseClosed()
  check(P.OnAuctionHouseShow() == false and P.State().panelShown == false and P.State().buttonShown == false,
    "O. OnAuctionHouseShow returns false and keeps panel/button hidden when AH is hidden after build")

  hooksecurefunc = savedHookSecureFunc
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- R. Pack Integration (TOC, Pack Settings Live Toggle, /mp status & /mp ah)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- 1. MightiePack.toc ships both AuctionUpgrades files in correct order
  local corePos = tocText:find("Modules/AuctionUpgrades/Core.lua", 1, true)
  local optPos = tocText:find("Options.lua", 1, true)
  local calmPos = tocText:find("Window/CalmUITab.lua", 1, true)
  local panelPos = tocText:find("Modules/AuctionUpgrades/Panel.lua", 1, true)
  check(corePos ~= nil and optPos ~= nil and corePos < optPos,
    "R. MightiePack.toc lists Modules/AuctionUpgrades/Core.lua before Options.lua")
  check(calmPos ~= nil and panelPos ~= nil and calmPos < panelPos,
    "R. MightiePack.toc lists Modules/AuctionUpgrades/Panel.lua after Window/CalmUITab.lua")

  -- 2. Pack Settings live toggle
  local W = pkg.Window
  local P = pkg.AuctionUpgradesPanel
  check(type(W) == "table" and type(W.Open) == "function", "R. pkg.Window.Open exists")
  W.Open("settings")
  local cb = pkg.optionsBoxes and pkg.optionsBoxes.AuctionUpgrades
  check(type(cb) == "table", "R. pkg.optionsBoxes.AuctionUpgrades checkbox exists")
  if type(cb) == "table" then
    check(cb:GetChecked() == true, "R. AuctionUpgrades checkbox starts checked")

    -- Start an active scan with panel & button visible, then uncheck live
    resetAHMock()
    AU.SetEnabled(true)
    AU.SetAutoOpen(true)
    ahShown = true
    P.OnAuctionHouseShow()
    AU.StartScan()
    check(AU.IsScanning() == true and P.State().panelShown == true and P.State().buttonShown == true,
      "R. Precondition: active scan and AH panel/button shown before unchecking")

    cb:SetChecked(false)
    C.FireScript(cb, "OnClick")
    check(AU.Enabled() == false, "R. Unchecking Pack Settings checkbox sets AU.Enabled() == false")
    check(AU.IsScanning() == false, "R. Unchecking stops active AH scan immediately without reload")
    check(P.State().panelShown == false and P.State().buttonShown == false,
      "R. Unchecking hides AH panel and button immediately without reload")

    -- Re-check live
    cb:SetChecked(true)
    C.FireScript(cb, "OnClick")
    check(AU.Enabled() == true, "R. Re-checking Pack Settings checkbox sets AU.Enabled() == true")
    check(P.State().panelShown == true and P.State().buttonShown == true,
      "R. Re-checking restores AH panel and button when AH is open")

    ahShown = false
    P.OnAuctionHouseClosed()
  end
  if type(W) == "table" and type(W.Close) == "function" then
    W.Close()
  end

  -- 3. /mp status and /mp ah dispatch via SlashCmdList.MIGHTIEPACK
  check(type(SlashCmdList.MIGHTIEPACK) == "function", "R. SlashCmdList.MIGHTIEPACK is registered")
  local captured = {}
  local savedPrint = pkg.Print
  pkg.Print = function(msg)
    captured[#captured + 1] = tostring(msg or "")
    if type(savedPrint) == "function" then
      return savedPrint(msg)
    end
  end
  local function clearCaptured()
    for i = #captured, 1, -1 do captured[i] = nil end
  end
  local function capturedHas(needle)
    for _, line in ipairs(captured) do
      if line:find(needle, 1, true) then return true end
    end
    return false
  end

  clearCaptured()
  local expectedProbe = AU.ProbeLine()
  SlashCmdList.MIGHTIEPACK("status")
  check(capturedHas(expectedProbe),
    "R. /mp status output contains AU.ProbeLine() ('" .. tostring(expectedProbe) .. "')")

  clearCaptured()
  SlashCmdList.MIGHTIEPACK("ah status")
  check(capturedHas(expectedProbe), "R. /mp ah status dispatches to AU.HandleSlash and prints ProbeLine")

  clearCaptured()
  SlashCmdList.MIGHTIEPACK("ah off")
  check(AU.Enabled() == false and capturedHas("disabled"),
    "R. /mp ah off disables AuctionUpgrades")

  clearCaptured()
  SlashCmdList.MIGHTIEPACK("ah on")
  check(AU.Enabled() == true and capturedHas("enabled"),
    "R. /mp ah on enables AuctionUpgrades")

  pkg.Print = savedPrint
end

if failed == 0 then
  print(string.format("auction_upgrades_spec: %d check(s), 0 failed", checks))
  print("auction_upgrades_spec: ok")
else
  print(string.format("auction_upgrades_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
