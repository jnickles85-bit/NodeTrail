-- tests/planner_craft_route_spec.lua — Upgrade Planner Phase 3: Craft Route unit & integration tests
-- (Modules/Planner/CraftRoute.lua + Planner/Core.lua + TOC wiring).
--
-- Run from repo root:  lua5.1 tests/planner_craft_route_spec.lua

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

-- Globals expected by MightiePack TOC modules
C_Timer = {
  After = function(_, fn) if type(fn) == "function" then fn() end end,
}
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.42-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {}, gearFor = "ret" }
MightiePackCharDB = nil

local mockTime = 1700000500
time = function() return mockTime end

GetBuildInfo = function()
  return "1.15.8", "63201", "Dec 2026", 16001
end

UnitLevel = function(unit)
  if unit == "player" then return 60 end
  return 1
end
UnitClass = function(unit)
  if unit == "player" then return "Warrior", "WARRIOR" end
  return "Warrior", "WARRIOR"
end

local mockInCombat = false
InCombatLockdown = function() return mockInCombat end
UnitAffectingCombat = function() return mockInCombat end

local SECRET_SENTINEL = {}
issecretvalue = function(v)
  return v == SECRET_SENTINEL
end

-- Item metadata & bag counts
local ITEMS = {
  -- Worn baseline
  [10] = { name = "Worn Helm",         loc = "INVTYPE_HEAD",  ilvl = 48, qual = 3, sub = "Plate" },
  [11] = { name = "Worn Chest",        loc = "INVTYPE_CHEST", ilvl = 50, qual = 3, sub = "Plate" },
  [12] = { name = "Worn Boots",        loc = "INVTYPE_FEET",  ilvl = 46, qual = 2, sub = "Plate" },
  -- Bag helm for per-slot dominance test
  [101] = { name = "Bag Valor Helm",   loc = "INVTYPE_HEAD",  ilvl = 59, qual = 3, sub = "Plate" },
  -- Crafted combat gear items
  [401] = { name = "Lionheart Helm",       loc = "INVTYPE_HEAD",  ilvl = 62, qual = 4, sub = "Plate" },
  [402] = { name = "Imperial Plate Chest", loc = "INVTYPE_CHEST", ilvl = 58, qual = 3, sub = "Plate" },
  [403] = { name = "Imperial Plate Boots", loc = "INVTYPE_FEET",  ilvl = 56, qual = 3, sub = "Plate" },
  [404] = { name = "Proc Craft Trinket",   loc = "INVTYPE_TRINKET", ilvl = 60, qual = 4, sub = "Miscellaneous" },
  [405] = { name = "Blocked Craft Shield", loc = "INVTYPE_SHIELD",  ilvl = 60, qual = 3, sub = "Shields" },
  [406] = { name = "Unlearned Helm",       loc = "INVTYPE_HEAD",  ilvl = 63, qual = 4, sub = "Plate" },
  [407] = { name = "Classic Truesilver Breastplate", loc = "INVTYPE_CHEST", ilvl = 55, qual = 3, sub = "Plate" },
  [408] = { name = "Thorium Bracers",      loc = "INVTYPE_WRIST", ilvl = 54, qual = 2, sub = "Plate" },
  -- Non-gear consumable (must be skipped)
  [501] = { name = "Major Healing Potion", loc = "",              ilvl = 45, qual = 1, sub = "Consumable" },
  -- Reagents
  [601] = { name = "Thorium Bar",       loc = "", ilvl = 1, qual = 1, sub = "Metal & Stone", vendor = 500 },
  [602] = { name = "Arcanite Bar",      loc = "", ilvl = 1, qual = 2, sub = "Metal & Stone", vendor = 2500 },
  [603] = { name = "Rugged Leather",    loc = "", ilvl = 1, qual = 1, sub = "Leather",       vendor = 250 },
  [604] = { name = "Truesilver Bar",    loc = "", ilvl = 1, qual = 2, sub = "Metal & Stone", vendor = 1000 },
}

local function makeLink(id)
  local it = ITEMS[id]
  if not it then return nil end
  return string.format("|cff0070dd|Hitem:%d::::::::60:::::|h[%s]|h|r", id, it.name)
end

local bagCounts = {}
local bankCounts = {}
local countCalls = {}

C_Item = {
  GetItemInfoInstant = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return id, (it.loc ~= "" and "Armor" or "Consumable"), it.sub, it.loc, 134939
  end,
  GetItemInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return it.name, makeLink(id), it.qual, it.ilvl, 50,
      (it.loc ~= "" and "Armor" or "Consumable"), it.sub, 1, it.loc, 134939, it.vendor or 0
  end,
  GetDetailedItemLevelInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    return it and it.ilvl or nil
  end,
  GetItemCount = function(id, includeBank)
    countCalls[#countCalls + 1] = { id = id, includeBank = includeBank }
    local bags = bagCounts[id]
    if bags == SECRET_SENTINEL then return SECRET_SENTINEL end
    local total = bags or 0
    if includeBank == true then
      total = total + (bankCounts[id] or 0)
    end
    return total
  end,
  GetItemIconByID = function(id)
    return ITEMS[id] and 134939 or nil
  end,
  IsItemDataCachedByID = function(id) return ITEMS[id] ~= nil end,
  RequestLoadItemDataByID = function() end,
}
GetItemInfoInstant = C_Item.GetItemInfoInstant
GetItemInfo = C_Item.GetItemInfo
GetDetailedItemLevelInfo = C_Item.GetDetailedItemLevelInfo
GetItemCount = C_Item.GetItemCount

-- Load TOC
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
local tocLines = {}
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then
    tocLines[#tocLines + 1] = t
    loadFile(t)
  end
end
check(pcall(pkg.EnableModules), "TOC modules enable cleanly")

-- Fire ADDON_LOADED on all boot frames so WatchEvents arm
for _, f in ipairs(C.allFrames) do
  local handler = f.GetScript and f:GetScript("OnEvent")
  if type(handler) == "function" then
    pcall(handler, f, "ADDON_LOADED", "MightiePack")
  end
end

local PL = pkg.Planner
local CR = pkg.PlannerCraft
local FG = pkg.Forager
local W = pkg.Window

check(type(PL) == "table", "pkg.Planner exists")
check(type(CR) == "table", "pkg.PlannerCraft exists")
check(type(PL) == "table" and PL.Craft == CR, "pkg.Planner.Craft aliases pkg.PlannerCraft")

-- Verify TOC ordering invariant: Core < CraftRoute < Panel
do
  local coreIdx, craftIdx, panelIdx
  for i, l in ipairs(tocLines) do
    if l == "Modules/Planner/Core.lua" then coreIdx = i end
    if l == "Modules/Planner/CraftRoute.lua" then craftIdx = i end
    if l == "Modules/AuctionUpgrades/Panel.lua" then panelIdx = i end
  end
  check(coreIdx and craftIdx and panelIdx and coreIdx < craftIdx and craftIdx < panelIdx,
    "TOC order: Planner/Core < Planner/CraftRoute < AuctionUpgrades/Panel")
end

-- Mock Touchstone & Window navigation
local mockVerdicts = {}
local mockJudgements = {}
local mockSpec = {
  class = "WARRIOR",
  name = "Fury",
  weightsKey = "fury",
  role = "melee",
  clientRole = "DAMAGER",
  context = "leveling",
  level = 60,
}
local mockWorn = {
  [1] = makeLink(10),
  [5] = makeLink(11),
  [8] = makeLink(12),
}

ChestAdvisor._judgeEpoch = 1
ChestAdvisor.gearForKey = function() return "fury" end
ChestAdvisor.buildSpec = function() return mockSpec end
ChestAdvisor._readWornLinks = function() return mockWorn end
ChestAdvisor.readOffHandSpec = function() return nil end
ChestAdvisor.getVerdicts = function() return mockVerdicts end
ChestAdvisor._judgeQuestReward = function(link, _, id)
  local j = mockJudgements[id] or mockJudgements[link]
  if j then
    return j.verdict, j.reason or "", j.qrow
  end
  return "NOT_UPGRADE", "-2.0% DPS", nil
end

pkg.GearRadar.Scan = function() return nil end
pkg.Models.StatFocus.ReadLive = function() return nil end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. Corrupt DB preservation, MAX_RECIPES cap & C_TradeSkillUI observer
-- ═══════════════════════════════════════════════════════════════════════════════
do
  MightiePackCharDB = { plannerCrafts = "corrupt_string_value" }
  local recs = CR.GetRecipes()
  check(type(recs) == "table" and next(recs) == nil,
    "1. Corrupt plannerCrafts resets to empty recipes table")
  check(type(MightiePackCharDB._corrupt) == "table"
    and MightiePackCharDB._corrupt.plannerCrafts == "corrupt_string_value",
    "1. Corrupt plannerCrafts value preserved under MightiePackCharDB._corrupt.plannerCrafts")

  -- Mock modern C_TradeSkillUI
  local modernRecipes = {
    [1001] = {
      learned = true,
      isRecraft = false,
      itemID = 401,
      reagents = {
        { itemID = 601, name = "Thorium Bar",  qty = 12 },
        { itemID = 602, name = "Arcanite Bar", qty = 4 },
      },
    },
    [1002] = {
      learned = true,
      isRecraft = false,
      itemID = 402,
      reagents = {
        { itemID = 601, name = "Thorium Bar",    qty = 10 },
        { itemID = 603, name = "Rugged Leather", qty = 4 },
      },
    },
    [1003] = {
      learned = false, -- unlearned schematic must be skipped
      isRecraft = false,
      itemID = 406,
      reagents = { { itemID = 601, name = "Thorium Bar", qty = 8 } },
    },
    [1004] = {
      learned = true,
      isRecraft = false,
      itemID = 501, -- consumable (non-combat gear) must be skipped
      reagents = { { itemID = 601, name = "Thorium Bar", qty = 1 } },
    },
    [1005] = {
      learned = true,
      isRecraft = true, -- recraft must be skipped
      itemID = 403,
      reagents = { { itemID = 601, name = "Thorium Bar", qty = 6 } },
    },
  }

  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing" } end,
    GetAllRecipeIDs = function() return { 1001, 1002, 1003, 1004, 1005 } end,
    GetRecipeInfo = function(rid)
      local r = modernRecipes[rid]
      if not r then return nil end
      return { learned = r.learned, isRecraft = r.isRecraft, outputItemID = r.itemID }
    end,
    GetRecipeItemLink = function(rid)
      local r = modernRecipes[rid]
      return r and makeLink(r.itemID) or nil
    end,
    GetRecipeSchematic = function(rid)
      local r = modernRecipes[rid]
      if not r then return nil end
      local slots = {}
      for _, rg in ipairs(r.reagents) do
        slots[#slots + 1] = {
          required = true,
          quantityRequired = rg.qty,
          reagents = { { itemID = rg.itemID, name = rg.name } },
        }
      end
      return { outputItemID = r.itemID, reagentSlotSchematics = slots }
    end,
  }

  local count = CR.ScanOpenProfession()
  check(count == 2, "1. Modern C_TradeSkillUI records 2 learned combat recipes (got " .. tostring(count) .. ")")
  check(CR.CountRecipes() == 2, "1. CountRecipes() == 2")
  local stored = CR.GetRecipes()
  check(stored[1001] ~= nil and stored[1001].itemID == 401 and stored[1001].profession == "Blacksmithing",
    "1. Recipe 1001 recorded with Blacksmithing profession")
  check(stored[1002] ~= nil and stored[1002].itemID == 402, "1. Recipe 1002 recorded")
  check(stored[1003] == nil, "1. Unlearned recipe 1003 skipped")
  check(stored[1004] == nil, "1. Non-gear consumable 1004 skipped")
  check(stored[1005] == nil, "1. Recraft recipe 1005 skipped")

  -- WatchEvents handler scans on TRADE_SKILL_SHOW and marks Planner._dirty
  PL._dirty = false
  CR.ClearRecipes()
  check(CR.CountRecipes() == 0, "1. ClearRecipes empties store")
  local evf = CR._eventFrame
  local eh = evf and evf.GetScript and evf:GetScript("OnEvent")
  check(type(eh) == "function", "1. WatchEvents armed CraftRoute event frame")
  if type(eh) == "function" then
    eh(evf, "TRADE_SKILL_SHOW")
    check(CR.CountRecipes() == 2 and PL._dirty == true,
      "1. TRADE_SKILL_SHOW scans open profession and marks Planner._dirty")
  end

  -- MAX_RECIPES eviction test
  local savedMax = CR.MAX_RECIPES
  CR.MAX_RECIPES = 2
  CR.ClearRecipes()
  modernRecipes[1006] = {
    learned = true,
    isRecraft = false,
    itemID = 403,
    reagents = { { itemID = 601, name = "Thorium Bar", qty = 6 } },
  }
  C_TradeSkillUI.GetAllRecipeIDs = function() return { 1001 } end
  mockTime = 100
  CR.ScanOpenProfession()
  C_TradeSkillUI.GetAllRecipeIDs = function() return { 1002 } end
  mockTime = 200
  CR.ScanOpenProfession()
  C_TradeSkillUI.GetAllRecipeIDs = function() return { 1006 } end
  mockTime = 300
  CR.ScanOpenProfession()
  check(CR.CountRecipes() == 2 and CR.GetRecipes()[1001] == nil and CR.GetRecipes()[1006] ~= nil,
    "1. MAX_RECIPES cap evicts oldest observedAt recipe cleanly")
  CR.MAX_RECIPES = savedMax
  mockTime = 1700000500
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. Classic GetTradeSkill* fallback observer
-- ═══════════════════════════════════════════════════════════════════════════════
do
  CR.ClearRecipes()
  C_TradeSkillUI = nil -- absent on Classic client

  local classicSkills = {
    { name = "Armor", skillType = "header" },
    { name = "Truesilver Breastplate", skillType = "optimal", itemID = 407, icon = 132624,
      reagents = { { name = "Truesilver Bar", itemID = 604, count = 12 } } },
    { name = "Thorium Bracers", skillType = "medium", itemID = 408, icon = 132606,
      reagents = { { name = "Thorium Bar", itemID = 601, count = 8 } } },
    { name = "Major Healing Potion", skillType = "easy", itemID = 501, icon = 134830,
      reagents = { { name = "Thorium Bar", itemID = 601, count = 1 } } },
  }
  GetTradeSkillLine = function() return "Classic Blacksmithing", 285, 300 end
  GetNumTradeSkills = function() return #classicSkills end
  GetTradeSkillInfo = function(i)
    local s = classicSkills[i]
    return s and s.name, s and s.skillType
  end
  GetTradeSkillItemLink = function(i)
    local s = classicSkills[i]
    return (s and s.itemID) and makeLink(s.itemID) or nil
  end
  GetTradeSkillIcon = function(i)
    local s = classicSkills[i]
    return s and s.icon or nil
  end
  GetTradeSkillNumReagents = function(i)
    local s = classicSkills[i]
    return (s and s.reagents) and #s.reagents or 0
  end
  GetTradeSkillReagentInfo = function(i, j)
    local rg = classicSkills[i] and classicSkills[i].reagents and classicSkills[i].reagents[j]
    if not rg then return nil end
    return rg.name, 134939, rg.count, 0
  end
  GetTradeSkillReagentItemLink = function(i, j)
    local rg = classicSkills[i] and classicSkills[i].reagents and classicSkills[i].reagents[j]
    return rg and makeLink(rg.itemID) or nil
  end

  local count = CR.ScanOpenProfession()
  check(count == 2, "2. Classic GetTradeSkill* fallback records 2 combat gear recipes (got " .. tostring(count) .. ")")
  local stored = CR.GetRecipes()
  local rec407 = nil
  for k, v in pairs(stored) do
    if k:match("^item:407:") then rec407 = v end
  end
  check(rec407 ~= nil and rec407.profession == "Classic Blacksmithing"
    and #rec407.reagents == 1 and rec407.reagents[1].itemID == 604 and rec407.reagents[1].required == 12,
    "2. Classic recipe keyed by item:407:<name> with reagent Truesilver Bar x12")
  local rec501 = nil
  for k in pairs(stored) do
    if k:match("^item:501:") then rec501 = true end
  end
  check(rec501 == nil, "2. Classic fallback skips non-gear consumable")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. Combat & secret-value fail-closed gating
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local apiCalledInCombat = false
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function()
      apiCalledInCombat = true
      return { professionName = "Blacksmithing" }
    end,
    GetAllRecipeIDs = function()
      apiCalledInCombat = true
      return { 2001 }
    end,
  }
  mockInCombat = true
  local cCount, err = CR.ScanOpenProfession()
  check(cCount == 0 and err == "in combat" and not apiCalledInCombat,
    "3. ScanOpenProfession fails closed in combat with zero live API calls")
  bagCounts[601] = 20
  check(CR.CountBagItem(601) == 0, "3. CountBagItem returns 0 in combat")
  local cRes = CR.Collect({})
  check(#cRes.candidates == 0 and #cRes.refused == 0,
    "3. CR.Collect fails closed in combat")
  mockInCombat = false

  -- Secret itemID & secret reagent count skipped
  CR.ClearRecipes()
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing" } end,
    GetAllRecipeIDs = function() return { 2001, 2002 } end,
    GetRecipeInfo = function(rid)
      if rid == 2001 then
        return { learned = true, isRecraft = false, outputItemID = SECRET_SENTINEL }
      end
      return { learned = true, isRecraft = false, outputItemID = 408 }
    end,
    GetRecipeItemLink = function(rid)
      if rid == 2001 then return SECRET_SENTINEL end
      return makeLink(408)
    end,
    GetRecipeSchematic = function(rid)
      if rid == 2002 then
        return {
          outputItemID = 408,
          reagentSlotSchematics = {
            { required = true, quantityRequired = SECRET_SENTINEL, reagents = { { itemID = 601 } } },
            { required = true, quantityRequired = 4, reagents = { { itemID = 604, name = "Truesilver Bar" } } },
          },
        }
      end
      return nil
    end,
  }
  local sCount = CR.ScanOpenProfession()
  check(sCount == 1 and CR.GetRecipes()[2001] == nil and CR.GetRecipes()[2002] ~= nil,
    "3. Secret output itemID recipe skipped cleanly")
  check(#CR.GetRecipes()[2002].reagents == 1 and CR.GetRecipes()[2002].reagents[1].required == 4,
    "3. Secret reagent count skipped cleanly without storing secret value")

  bagCounts[604] = SECRET_SENTINEL
  check(CR.CountBagItem(604) == 0, "3. Secret GetItemCount return yields 0")
  bagCounts[604] = 0
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 4. Bag-only reagent counting (Contract 6) & craft_now vs craft_mats priority
-- ═══════════════════════════════════════════════════════════════════════════════
do
  CR.ClearRecipes()
  GetNumTradeSkills = nil
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing" } end,
    GetAllRecipeIDs = function() return { 3001, 3002 } end,
    GetRecipeInfo = function(rid)
      return { learned = true, isRecraft = false, outputItemID = (rid == 3001) and 401 or 402 }
    end,
    GetRecipeItemLink = function(rid)
      return makeLink((rid == 3001) and 401 or 402)
    end,
    GetRecipeSchematic = function(rid)
      if rid == 3001 then
        return {
          outputItemID = 401,
          reagentSlotSchematics = {
            { required = true, quantityRequired = 12, reagents = { { itemID = 601, name = "Thorium Bar" } } },
          },
        }
      end
      return {
        outputItemID = 402,
        reagentSlotSchematics = {
          { required = true, quantityRequired = 10, reagents = { { itemID = 601, name = "Thorium Bar" } } },
          { required = true, quantityRequired = 4,  reagents = { { itemID = 603, name = "Rugged Leather" } } },
        },
      }
    end,
  }
  CR.ScanOpenProfession()

  -- Bank has 100 Thorium Bars & 100 Rugged Leather; bags have 12 Thorium Bars & 0 Rugged Leather.
  -- Recipe 3001 (needs 12 Thorium) -> CRAFT · Now
  -- Recipe 3002 (needs 10 Thorium + 4 Leather) -> CRAFT · 10/14 mats (bank excluded!)
  bagCounts[601] = 12
  bagCounts[603] = 0
  bankCounts[601] = 100
  bankCounts[603] = 100
  countCalls = {}

  mockJudgements = {
    [401] = { verdict = "UPGRADE", reason = "+4.0% DPS" },
    [402] = { verdict = "UPGRADE", reason = "+4.0% DPS" }, -- equal Touchstone % to test craft_now > craft_mats tiebreak
  }

  Auctionator = nil
  TSM_API = nil
  TSMAPI = nil

  local plan = PL.BuildPlan()
  check(#countCalls > 0, "4. Bag counting queried GetItemCount")
  local allBagOnly = true
  for _, c in ipairs(countCalls) do
    if c.includeBank ~= false then allBagOnly = false end
  end
  check(allBagOnly, "4. Contract 6: every GetItemCount call passes includeBank = false")
  check(#plan.upgrades == 2, "4. Both craftable upgrades ranked (got " .. tostring(#plan.upgrades) .. ")")
  check(plan.upgrades[1].itemID == 401 and plan.upgrades[1].craftableNow == true
    and plan.upgrades[1].effortText == "CRAFT \194\183 Now",
    "4. Full bag mats yields 'CRAFT · Now' and ranks ahead of partial craft on equal %")
  check(plan.upgrades[2].itemID == 402 and plan.upgrades[2].craftableNow == false
    and plan.upgrades[2].effortText == "CRAFT \194\183 10/14 mats",
    "4. Partial bag mats excludes bank and yields 'CRAFT · 10/14 mats' (got "
      .. tostring(plan.upgrades[2].effortText) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 5. Honest OTG pricing (VendorValue rejected, zero sentinel, full AH prices)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Case A: VendorValue only (no Auctionator / TSM) -> estMatCost == nil
  bagCounts[601] = 6
  bagCounts[603] = 0
  local resVendorOnly = CR.Collect(PL.BuildEvalContext())
  local r402
  for _, c in ipairs(resVendorOnly.candidates) do
    if c.itemID == 402 then r402 = c end
  end
  check(r402 ~= nil and r402.estMatCost == nil and r402.effortText == "CRAFT \194\183 6/14 mats",
    "5a. VendorValue-only OTG never fabricates a gold estimate (estMatCost == nil)")

  -- Case B: Auctionator available, ALL missing reagents priced > 0 -> shows (~Xg)
  -- Missing for 402: 4x Thorium Bar (601 @ 2g = 20000c) + 4x Rugged Leather (603 @ 50s = 5000c) = 100000c = 10g
  local auctPrices = { [601] = 20000, [603] = 5000 }
  Auctionator = {
    API = {
      v1 = {
        GetAuctionPriceByItemID = function(_, id) return auctPrices[id] or 0 end,
      },
    },
  }
  local resFullAH = CR.Collect(PL.BuildEvalContext())
  r402 = nil
  for _, c in ipairs(resFullAH.candidates) do
    if c.itemID == 402 then r402 = c end
  end
  check(r402 ~= nil and r402.estMatCost == 100000 and r402.estPriceSource == "Auctionator"
    and r402.effortText == "CRAFT \194\183 6/14 (~10g)",
    "5b. Full Auctionator prices show honest total 'CRAFT · 6/14 (~10g)' (got "
      .. tostring(r402 and r402.effortText) .. ")")

  -- Case C: Auctionator available, ONE missing reagent returns 0 sentinel -> estMatCost == nil
  auctPrices[603] = 0
  local resPartialZero = CR.Collect(PL.BuildEvalContext())
  r402 = nil
  for _, c in ipairs(resPartialZero.candidates) do
    if c.itemID == 402 then r402 = c end
  end
  check(r402 ~= nil and r402.estMatCost == nil and r402.effortText == "CRAFT \194\183 6/14 mats",
    "5c. Zero sentinel on one missing reagent suppresses gold estimate completely (got "
      .. tostring(r402 and r402.estMatCost) .. " / " .. tostring(r402 and r402.effortText) .. ")")

  -- Case D: TSM preference via OnTheGrind.EffectiveSourceKey
  Auctionator = nil
  TSM_API = {
    GetCustomPriceValue = function(tsmKey, itemStr)
      if tsmKey == "DBMarket" then
        if itemStr == "i:601" then return 30000 end
        if itemStr == "i:603" then return 10000 end
      end
      return 0
    end,
  }
  pkg.OnTheGrind.Settings().priceSource = "TSM_DBMarket"
  local resTSM = CR.Collect(PL.BuildEvalContext())
  r402 = nil
  for _, c in ipairs(resTSM.candidates) do
    if c.itemID == 402 then r402 = c end
  end
  -- 4*30000 + 4*10000 = 160000c = 16g
  check(r402 ~= nil and r402.estMatCost == 160000 and r402.estPriceSource == "TSM_DBMarket"
    and r402.effortText == "CRAFT \194\183 6/14 (~16g)",
    "5d. TSM_DBMarket source yields honest 16g estimate")
  TSM_API = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 6. Contract 7: +4.5% expensive craft ALWAYS outranks +1.8% cheap craft
-- ═══════════════════════════════════════════════════════════════════════════════
do
  bagCounts[601] = 0
  bagCounts[603] = 0
  Auctionator = {
    API = {
      v1 = {
        GetAuctionPriceByItemID = function(_, id)
          -- Item 401 (Thorium Bar x12) = 12 * 50g = 600g expensive
          -- Item 402 (Thorium Bar x10 + Leather x4) = 10*1s + 4*1s = cheap
          if id == 601 then return 500000 end
          if id == 603 then return 100 end
          return 0
        end,
      },
    },
  }
  mockJudgements = {
    [401] = { verdict = "UPGRADE", reason = "+4.5% DPS" },
    [402] = { verdict = "UPGRADE", reason = "+1.8% DPS" },
  }
  local plan = PL.BuildPlan()
  check(#plan.upgrades == 2 and plan.upgrades[1].itemID == 401 and plan.upgrades[2].itemID == 402,
    "6. Contract 7: +4.5% expensive craft outranks +1.8% cheap craft (zero %/gold)")
  Auctionator = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 7. Contract 1: UNKNOWN / BLOCKED craftable recipes go to plan.refused, never Top-3
-- ═══════════════════════════════════════════════════════════════════════════════
do
  CR.ClearRecipes()
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing" } end,
    GetAllRecipeIDs = function() return { 4001, 4002, 4003 } end,
    GetRecipeInfo = function(rid)
      local map = { [4001] = 401, [4002] = 404, [4003] = 405 }
      return { learned = true, isRecraft = false, outputItemID = map[rid] }
    end,
    GetRecipeItemLink = function(rid)
      local map = { [4001] = 401, [4002] = 404, [4003] = 405 }
      return makeLink(map[rid])
    end,
    GetRecipeSchematic = function(rid)
      local map = { [4001] = 401, [4002] = 404, [4003] = 405 }
      return {
        outputItemID = map[rid],
        reagentSlotSchematics = {
          { required = true, quantityRequired = 2, reagents = { { itemID = 601, name = "Thorium Bar" } } },
        },
      }
    end,
  }
  CR.ScanOpenProfession()
  bagCounts[601] = 10

  mockJudgements = {
    [401] = { verdict = "UPGRADE", reason = "+4.0% DPS" },
    [404] = { verdict = "UNKNOWN", reason = "Unmodeled proc effect" },
    [405] = { verdict = "BLOCKED", reason = "Incompatible armor/shield rule" },
  }
  local plan = PL.BuildPlan()
  check(#plan.upgrades == 1 and plan.upgrades[1].itemID == 401,
    "7. Only UPGRADE craft ranks in plan.upgrades")
  check(#plan.refused == 2, "7. Both UNKNOWN and BLOCKED crafts land in plan.refused (got " .. tostring(#plan.refused) .. ")")
  local saw404, saw405 = false, false
  for _, r in ipairs(plan.refused) do
    if r.itemID == 404 and r.route == "craft" then saw404 = true end
    if r.itemID == 405 and r.route == "craft" then saw405 = true end
  end
  check(saw404 and saw405, "7. Refused entries carry route='craft' and never appear in Top-3 rows")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 8. Per-slot Bag dominance over Craft
-- ═══════════════════════════════════════════════════════════════════════════════
do
  CR.ClearRecipes()
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing" } end,
    GetAllRecipeIDs = function() return { 5001 } end,
    GetRecipeInfo = function() return { learned = true, isRecraft = false, outputItemID = 401 } end,
    GetRecipeItemLink = function() return makeLink(401) end,
    GetRecipeSchematic = function()
      return {
        outputItemID = 401,
        reagentSlotSchematics = {
          { required = true, quantityRequired = 2, reagents = { { itemID = 601, name = "Thorium Bar" } } },
        },
      }
    end,
  }
  CR.ScanOpenProfession()
  bagCounts[601] = 0

  -- Case A: Owned +5% Bag helm suppresses +3% Craft helm
  mockVerdicts = {
    [makeLink(101)] = {
      itemID = 101,
      name = "Bag Valor Helm",
      equipLoc = "INVTYPE_HEAD",
      verdict = "UPGRADE",
      reason = "+5.0% DPS",
      ilvl = 59,
    },
  }
  mockJudgements = {
    [401] = { verdict = "UPGRADE", reason = "+3.0% DPS" },
  }
  local planA = PL.BuildPlan()
  check(#planA.upgrades == 1 and planA.upgrades[1].route == "bag" and planA.upgrades[1].itemID == 101,
    "8a. Owned +5% Bag helm suppresses weaker +3% Craft helm")

  -- Case B: Stronger +6% Craft helm outranks +4% Bag helm
  mockVerdicts[makeLink(101)].reason = "+4.0% DPS"
  mockJudgements[401] = { verdict = "UPGRADE", reason = "+6.0% DPS" }
  PL._dirty = true
  local planB = PL.BuildPlan()
  check(#planB.upgrades == 2 and planB.upgrades[1].route == "craft" and planB.upgrades[1].itemID == 401
    and planB.upgrades[2].route == "bag" and planB.upgrades[2].itemID == 101,
    "8b. Stronger +6% Craft helm outranks +4% Bag helm")
  mockVerdicts = {}
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 9. Forager lookup bridge & PL.ExecuteAction
-- ═══════════════════════════════════════════════════════════════════════════════
do
  bagCounts[601] = 0
  local openedTab = nil
  W.Open = function(tab) openedTab = tab end
  W.SelectNav = function(nav) openedTab = nav; return true end

  mockJudgements = {
    [401] = { verdict = "UPGRADE", reason = "+6.0% DPS" },
  }
  PL._dirty = true
  local plan = PL.BuildPlan()
  local row = plan.rows[1]
  check(row ~= nil and row.route == "craft" and row.action == "forager"
    and row.material == "Thorium Ore",
    "9. Missing 'Thorium Bar' resolves Forager material 'Thorium Ore' and action='forager' (got "
      .. tostring(row and row.action) .. " / " .. tostring(row and row.material) .. ")")

  local execOK = PL.ExecuteAction(row)
  check(execOK == true and FG.SelectedMaterial() == "Thorium Ore" and openedTab == "forager",
    "9. PL.ExecuteAction opens Forager Lookup on 'Thorium Ore'")

  -- Also verify ExecuteAction on craftableNow row (action == 'craft', material == nil)
  bagCounts[601] = 10
  PL._dirty = true
  local planNow = PL.BuildPlan()
  local rowNow = planNow.rows[1]
  check(rowNow ~= nil and rowNow.action == "craft" and rowNow.material == nil
    and rowNow.craftableNow == true,
    "9. Craftable-now row has action='craft' and material=nil")
  C.ClearChat()
  local execNow = PL.ExecuteAction(rowNow)
  local sawCraftMsg = false
  for _, line in ipairs(C.chat) do
    if line:find("Lionheart Helm", 1, true) and line:find("Blacksmithing", 1, true) then
      sawCraftMsg = true
    end
  end
  check(execNow == true and sawCraftMsg,
    "9. PL.ExecuteAction on craftable-now row prints profession & recipe guidance")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 10. B4-49: Bronze Bar maps both Copper Ore & Tin Ore; TRADE_SKILL_LIST_UPDATE throttled
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local savedAnswer = FG.Answer
  local queried = {}
  FG.Answer = function(mat)
    queried[#queried + 1] = mat
    if mat == "Tin Ore" then return { material = "Tin Ore", hits = {} } end
    return nil
  end
  local found = CR.FindForagerMaterial({ { name = "Bronze Bar", itemID = 2841, missing = 4 } })
  FG.Answer = savedAnswer
  check(found == "Tin Ore",
    "B4-49: Bronze Bar resolves Tin Ore when Copper Ore has no Forager answer (got " .. tostring(found) .. ")")

  -- TRADE_SKILL_LIST_UPDATE coalesces rapid events via C_Timer.After
  local evf = CR._eventFrame
  local onEvent = type(evf) == "table" and evf.GetScript and evf:GetScript("OnEvent") or nil
  local savedTimer = rawget(_G, "C_Timer")
  local savedScan = CR.ScanOpenProfession
  local queuedTimers, scanCount = {}, 0
  rawset(_G, "C_Timer", { After = function(_, fn) queuedTimers[#queuedTimers + 1] = fn end })
  CR.ScanOpenProfession = function() scanCount = scanCount + 1 return 1 end
  if type(onEvent) == "function" then
    onEvent(evf, "TRADE_SKILL_LIST_UPDATE")
    onEvent(evf, "TRADE_SKILL_LIST_UPDATE")
    onEvent(evf, "TRADE_SKILL_LIST_UPDATE")
    check(#queuedTimers == 1 and scanCount == 0,
      "B4-49: rapid TRADE_SKILL_LIST_UPDATE events coalesce into one timer")
    queuedTimers[1]()
    check(scanCount == 1, "B4-49: coalesced timer runs scan once")
  end
  CR.ScanOpenProfession = savedScan
  rawset(_G, "C_Timer", savedTimer)
end

print(("planner_craft_route_spec: %d check(s), %d failed"):format(checks, failed))
if failed == 0 then
  print("planner_craft_route_spec: ok")
else
  os.exit(1)
end
