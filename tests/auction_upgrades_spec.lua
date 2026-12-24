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
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
loadFile("Modules/AuctionUpgrades/Core.lua")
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
  AU._onSettingsChanged = nil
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

if failed == 0 then
  print(string.format("auction_upgrades_spec: %d check(s), 0 failed", checks))
  print("auction_upgrades_spec: ok")
else
  print(string.format("auction_upgrades_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
