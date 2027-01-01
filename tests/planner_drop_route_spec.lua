-- tests/planner_drop_route_spec.lua — Upgrade Planner Phase 4: Drop Route unit & integration tests
-- (Modules/Sources/Core.lua + Modules/Planner/DropRoute.lua + Planner/Core.lua + TOC wiring).
--
-- Run from repo root:  lua5.1 tests/planner_drop_route_spec.lua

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
  if what == "Version" then return "0.4.43-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true, Forager = true, Sources = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {}, gearFor = "fury" }
MightiePackCharDB = nil

local mockTime = 1700000900
time = function() return mockTime end

GetBuildInfo = function()
  return "1.15.8", "63201", "Dec 2026", 16001
end

local mockPlayerLevel = 22
UnitLevel = function(unit)
  if unit == "player" then return mockPlayerLevel end
  return 1
end
UnitClass = function(unit)
  if unit == "player" then return "Warrior", "WARRIOR" end
  return "Warrior", "WARRIOR"
end

local mockInCombat = false
InCombatLockdown = function() return mockInCombat end
UnitAffectingCombat = function() return mockInCombat end

local proxies = {}
local realType = rawget(_G, "type")
local function makeSecret(kind, label)
  local v = setmetatable({}, { __tostring = function() return label or "secret" end })
  proxies[v] = kind
  return v
end
local SECRET_NUM = makeSecret("number", "secret-number")
local SECRET_STR = makeSecret("string", "secret-string")
_G.issecretvalue = function(v) return proxies[v] ~= nil end
_G.type = function(v)
  local k = proxies[v]
  if k ~= nil then return k end
  return realType(v)
end

local ITEMS = {
  -- Worn baseline
  [10]  = { name = "Worn Helm",            loc = "INVTYPE_HEAD",           ilvl = 18, minLevel = 15, qual = 2, sub = "Mail" },
  [11]  = { name = "Worn Chest",           loc = "INVTYPE_CHEST",          ilvl = 19, minLevel = 16, qual = 2, sub = "Mail" },
  [12]  = { name = "Worn Boots",           loc = "INVTYPE_FEET",           ilvl = 18, minLevel = 15, qual = 2, sub = "Mail" },
  -- Bag helm for per-slot dominance test
  [101] = { name = "Bag Valor Helm",       loc = "INVTYPE_HEAD",           ilvl = 24, minLevel = 20, qual = 3, sub = "Mail" },
  -- Drop candidates
  [701] = { name = "Cruel Barb",           loc = "INVTYPE_WEAPON",         ilvl = 24, minLevel = 19, qual = 3, sub = "One-Handed Swords", icon = 135275 },
  [702] = { name = "Defias Renegade Ring", loc = "INVTYPE_FINGER",         ilvl = 22, minLevel = 0,  qual = 2, sub = "Miscellaneous",     icon = 133345 },
  [703] = { name = "Blackened Defias Armor", loc = "INVTYPE_CHEST",        ilvl = 25, minLevel = nil, qual = 3, sub = "Leather",          icon = 132640 },
  [704] = { name = "High-Level Helm",      loc = "INVTYPE_HEAD",           ilvl = 45, minLevel = 40, qual = 3, sub = "Mail",              icon = 133131 },
  [705] = { name = "Weaker Drop Helm",     loc = "INVTYPE_HEAD",           ilvl = 22, minLevel = 18, qual = 2, sub = "Mail",              icon = 133132 },
  [706] = { name = "Stronger Drop Boots",  loc = "INVTYPE_FEET",           ilvl = 26, minLevel = 20, qual = 3, sub = "Mail",              icon = 132540 },
  [707] = { name = "Refused Drop Trinket", loc = "INVTYPE_TRINKET",        ilvl = 25, minLevel = 18, qual = 3, sub = "Miscellaneous",     icon = 133440 },
  [708] = { name = "Blocked Drop Shield",  loc = "INVTYPE_SHIELD",         ilvl = 25, minLevel = 18, qual = 3, sub = "Shields",           icon = 134955 },
  [709] = { name = "Cited No-Chance Cape", loc = "INVTYPE_CLOAK",          ilvl = 24, minLevel = 18, qual = 3, sub = "Cloth",             icon = 133768 },
  [710] = { name = "Quest-Row Cloak",      loc = "INVTYPE_CLOAK",          ilvl = 24, minLevel = 18, qual = 3, sub = "Cloth",             icon = 133769 },
  [711] = { name = "Craft-Row Belt",       loc = "INVTYPE_WAIST",          ilvl = 24, minLevel = 18, qual = 3, sub = "Mail",              icon = 132510 },
  [712] = { name = "Invalid-Basis Boots",  loc = "INVTYPE_FEET",           ilvl = 28, minLevel = 18, qual = 3, sub = "Mail",              icon = 132541 },
  [713] = { name = "Unnamed Observed Helm",loc = "INVTYPE_HEAD",           ilvl = 26, minLevel = 18, qual = 3, sub = "Mail",              icon = 133133 },
  -- Non-gear item (must never appear in drop candidates)
  [799] = { name = "Linen Cloth",          loc = "",                       ilvl = 5,  minLevel = 0,  qual = 1, sub = "Cloth",             icon = 132889 },
}

local function makeLink(id)
  local it = ITEMS[id]
  if not it then return nil end
  return string.format("|cff0070dd|Hitem:%d::::::::22:::::|h[%s]|h|r", id, it.name)
end

local itemInfoCalls = 0
C_Item = {
  GetItemInfoInstant = function(idOrLink)
    itemInfoCalls = itemInfoCalls + 1
    local id = realType(idOrLink) == "number" and idOrLink
      or (realType(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return id, (it.loc ~= "" and "Armor" or "Trade Goods"), it.sub, it.loc, it.icon or 134939
  end,
  GetItemInfo = function(idOrLink)
    itemInfoCalls = itemInfoCalls + 1
    local id = realType(idOrLink) == "number" and idOrLink
      or (realType(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return it.name, makeLink(id), it.qual, it.ilvl, it.minLevel,
      (it.loc ~= "" and "Armor" or "Trade Goods"), it.sub, 1, it.loc, it.icon or 134939, 100
  end,
  GetDetailedItemLevelInfo = function(idOrLink)
    local id = realType(idOrLink) == "number" and idOrLink
      or (realType(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    return it and it.ilvl or nil
  end,
  GetItemCount = function() return 0 end,
  GetItemIconByID = function(id)
    local it = ITEMS[id]
    return it and (it.icon or 134939) or nil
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
local printed = {}
pkg.Print = function(msg) printed[#printed + 1] = tostring(msg) end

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
pkg.Print = function(msg) printed[#printed + 1] = tostring(msg) end

for _, f in ipairs(C.allFrames) do
  local handler = f.GetScript and f:GetScript("OnEvent")
  if realType(handler) == "function" then
    pcall(handler, f, "ADDON_LOADED", "MightiePack")
  end
end

local SD = pkg.SourceData
local SRC = pkg.Sources
local PL = pkg.Planner
local DR = pkg.PlannerDrop
local AU = pkg.AuctionUpgrades

check(realType(SD) == "table", "pkg.SourceData exists")
check(realType(SRC) == "table", "pkg.Sources exists")
check(realType(PL) == "table", "pkg.Planner exists")
check(realType(DR) == "table", "pkg.PlannerDrop exists")
check(realType(PL) == "table" and PL.Drop == DR, "pkg.Planner.Drop aliases pkg.PlannerDrop")
check(realType(SRC.CandidateItemsForSlot) == "function" and SRC.ForSlot == SRC.CandidateItemsForSlot,
  "SRC.CandidateItemsForSlot and SRC.ForSlot alias exist")

-- Verify TOC ordering invariant: CraftRoute < DropRoute < Panel
do
  local craftIdx, dropIdx, panelIdx
  for i, l in ipairs(tocLines) do
    if l == "Modules/Planner/CraftRoute.lua" then craftIdx = i end
    if l == "Modules/Planner/DropRoute.lua" then dropIdx = i end
    if l == "Modules/AuctionUpgrades/Panel.lua" then panelIdx = i end
  end
  check(craftIdx and dropIdx and panelIdx and craftIdx < dropIdx and dropIdx < panelIdx,
    "TOC order: Planner/CraftRoute < Planner/DropRoute < AuctionUpgrades/Panel")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. FOREVER TRUTH DOCTRINE: Sources/Data.lua ships empty
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local okCount, totalCount = SD.Count()
  check(realType(SD.rows) == "table" and next(SD.rows) == nil,
    "1. Sources/Data.lua SD.rows remains empty (zero fabricated Classic tables)")
  check(okCount == 0 and totalCount == 0,
    "1. SD.Count() reports 0 of 0 shipped rows")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. SRC.CandidateItemsForSlot: observed, cited, validation, slot & level filter
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Seed observed drops (including unnamed record & non-gear item that must be skipped)
  MightiePackDB.sources = {
    schema = 1,
    seen = {
      [701] = {
        ["drop|Edwin VanCleef|The Deadmines"] = {
          kind = "drop", name = "Edwin VanCleef", zone = "The Deadmines", n = 3, first = 100, last = 200,
        },
      },
      [702] = {
        ["drop|Defias Miner|The Deadmines"] = {
          kind = "drop", name = "Defias Miner", zone = "The Deadmines", n = 1, first = 100, last = 150,
        },
      },
      [704] = {
        ["drop|High Boss|Uldaman"] = {
          kind = "drop", name = "High Boss", zone = "Uldaman", n = 2, first = 100, last = 200,
        },
      },
      [713] = {
        ["drop|unnamed|The Deadmines"] = {
          kind = "drop", name = nil, zone = "The Deadmines", n = 4, first = 100, last = 200,
        },
        ["drop|blank|The Deadmines"] = {
          kind = "drop", name = "   ", zone = "The Deadmines", n = 2, first = 100, last = 200,
        },
      },
      [799] = {
        ["drop|Defias Pillager|Westfall"] = {
          kind = "drop", name = "Defias Pillager", zone = "Westfall", n = 5, first = 100, last = 200,
        },
      },
    },
    observed = {},
  }

  -- Temporarily inject test SourceData rows (valid drop, invalid drop, nil chance, quest, craft)
  SD.rows = {
    [703] = {
      {
        kind = "drop",
        itemID = 703,
        name = "Edwin VanCleef",
        place = "The Deadmines",
        chance = 0.25,
        basis = "In-game dungeon journal / loot window probe",
      },
    },
    [709] = {
      {
        kind = "drop",
        itemID = 709,
        name = "Lord Cobrahn",
        place = "Wailing Caverns",
        chance = nil,
        basis = "Server patch note #42",
      },
    },
    [710] = {
      {
        kind = "quest",
        itemID = 710,
        questID = 888,
        name = "Some Quest",
        basis = "Quest reward log",
      },
    },
    [711] = {
      {
        kind = "craft",
        itemID = 711,
        profession = "Blacksmithing",
        basis = "Trained recipe",
      },
    },
    [712] = {
      {
        kind = "drop",
        itemID = 712,
        name = "Fake Mob",
        basis = "", -- invalid: empty basis MUST be rejected by SD.Validate
      },
      {
        kind = "drop",
        itemID = 712,
        name = "Bad Chance Mob",
        chance = 1.5, -- invalid: chance > 1 MUST be rejected by SD.Validate
        basis = "Some citation",
      },
    },
  }

  local all = SRC.CandidateItemsForSlot(nil, 22)
  local byID = {}
  for _, c in ipairs(all) do byID[c.itemID] = c end

  check(byID[701] ~= nil and byID[701].origin == "observed"
    and byID[701].sourceName == "Edwin VanCleef" and byID[701].count == 3
    and (byID[701].basis or ""):find("observed: looted 3x", 1, true) ~= nil,
    "2. Observed drop 701 returned with factual observation basis")
  check(byID[702] ~= nil and byID[702].minLevel == 0,
    "2. Item with minLevel == 0 is NOT falsely rejected")
  check(byID[703] ~= nil and byID[703].origin == "cited" and byID[703].minLevel == nil
    and byID[703].chance == 0.25 and byID[703].basis == "In-game dungeon journal / loot window probe",
    "2. Validated drop row 703 returned with nil minLevel allowed and exact basis")
  check(byID[709] ~= nil and byID[709].chance == nil,
    "2. Validated drop row 709 preserves chance == nil (never defaults to 100%)")
  check(byID[704] == nil,
    "2. Item 704 with minLevel 40 > playerLevel 22 is filtered out")
  check(byID[710] == nil and byID[711] == nil,
    "2. Quest (710) and Craft (711) rows in SourceData.rows are ignored by Drop slot query")
  check(byID[712] == nil,
    "2. Rows failing SD.Validate (empty basis / bad chance) are strictly rejected")
  check(byID[713] == nil,
    "2. Unnamed/blank observed loot records (713) are skipped")
  check(byID[799] == nil,
    "2. Non-gear items (799 Linen Cloth) are skipped")

  -- Deterministic sort order by itemID ascending
  local sortedOk = true
  for i = 2, #all do
    if all[i - 1].itemID >= all[i].itemID then sortedOk = false end
  end
  check(sortedOk and #all >= 4, "2. CandidateItemsForSlot returns deterministic itemID-sorted array")

  -- Strict equipLoc filter via SRC.ForSlot alias
  local cloaks = SRC.ForSlot("INVTYPE_CLOAK", 22)
  check(#cloaks == 1 and cloaks[1].itemID == 709,
    "2. SRC.ForSlot('INVTYPE_CLOAK', 22) strictly filters to cloak items")

  -- Observed beats cited when both exist for same itemID
  SD.rows[701] = {
    {
      kind = "drop",
      itemID = 701,
      name = "Cited Source Name",
      place = "The Deadmines",
      chance = 0.15,
      basis = "Dungeon journal",
    },
  }
  local weapons = SRC.CandidateItemsForSlot("INVTYPE_WEAPON", 22)
  check(#weapons == 1 and weapons[1].origin == "observed" and #weapons[1].sources == 2,
    "2. Observed source takes priority over cited row for same itemID while preserving sources list")

  -- Reset SD.rows cleanly after test
  SD.rows = {}
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. Formatting helpers (FormatEffort & FormatDetail)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local eff1 = DR.FormatEffort({ sourceName = "Edwin VanCleef", count = 3 })
  check(eff1:find("DROP", 1, true) ~= nil and eff1:find("Edwin VanCleef", 1, true) ~= nil
    and eff1:find("(3x)", 1, true) ~= nil,
    "3. FormatEffort shows DROP · Edwin VanCleef (3x): " .. tostring(eff1))

  local effLong = DR.FormatEffort({ sourceName = "Baroness Anastari LongName", count = 1 })
  check(effLong:find("...", 1, true) ~= nil and not effLong:find("(1x)", 1, true),
    "3. FormatEffort truncates >16 char sourceName and omits (1x): " .. tostring(effLong))

  -- B4-51: UTF-8 boundary truncation never leaves a trailing orphan lead/continuation byte
  local effUtf8 = DR.FormatEffort({ sourceName = "AlphaBetaGam\195\169MoreText", count = 1 })
  local truncatedPart = effUtf8:match("DROP %S+ (.*)%.%.%.$") or ""
  local lastByte = truncatedPart:byte(#truncatedPart)
  check(effUtf8:find("...", 1, true) ~= nil and (not lastByte or lastByte < 0x80 or lastByte >= 0xC0),
    "B4-51: FormatEffort never splits a UTF-8 sequence mid-codepoint (got " .. tostring(effUtf8) .. ")")

  local effEmpty = DR.FormatEffort({ sourceName = "" })
  check(effEmpty:find("DROP", 1, true) ~= nil and effEmpty:find("Observed", 1, true) ~= nil,
    "3. FormatEffort falls back to DROP · Observed when sourceName is empty: " .. tostring(effEmpty))

  local detObs = DR.FormatDetail({
    sourceName = "Edwin VanCleef",
    place = "The Deadmines",
    count = 3,
    origin = "observed",
    basis = "observed: looted 3x from Edwin VanCleef (The Deadmines)",
  })
  check(detObs:find("Edwin VanCleef in The Deadmines", 1, true) ~= nil
    and detObs:find("observed 3x", 1, true) ~= nil
    and detObs:find("observed: looted 3x", 1, true) ~= nil,
    "3. FormatDetail formats observed provenance: " .. tostring(detObs))

  local detNilChance = DR.FormatDetail({
    sourceName = "Lord Cobrahn",
    place = "Wailing Caverns",
    chance = nil,
    origin = "cited",
    basis = "Server patch note #42",
  })
  check(detNilChance:find("Lord Cobrahn in Wailing Caverns", 1, true) ~= nil
    and detNilChance:find("chance not stated", 1, true) ~= nil
    and not detNilChance:find("100%", 1, true)
    and detNilChance:find("Server patch note #42", 1, true) ~= nil,
    "3. FormatDetail formats 'chance not stated' (never 100%) when chance is nil: " .. tostring(detNilChance))

  local detNumChance = DR.FormatDetail({
    sourceName = "VanCleef",
    chance = 0.25,
    origin = "cited",
    basis = "Dungeon journal",
  })
  check(detNumChance:find("25%", 1, true) ~= nil and detNumChance:find("Dungeon journal", 1, true) ~= nil,
    "3. FormatDetail formats numeric chance as percentage: " .. tostring(detNumChance))
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 4. Planner.BuildPlan integration: Contract 1, Contract 7, Bag dominance & ties
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local mockSpec = {
    class = "WARRIOR",
    name = "Fury",
    weightsKey = "fury",
    role = "melee",
    clientRole = "DAMAGER",
    context = "leveling",
    level = 22,
  }
  local mockWorn = {
    [1] = makeLink(10),
    [5] = makeLink(11),
    [8] = makeLink(12),
  }
  local mockVerdicts = {
    -- Bag helm: +4.5% DPS
    [makeLink(101)] = {
      verdict = "UPGRADE",
      itemID = 101,
      equipLoc = "INVTYPE_HEAD",
      reason = "+4.5% DPS",
      qrow = { arbitration = { marginPercent = 4.5, model = "Physical" } },
    },
  }
  local mockJudgements = {
    -- Drop weapon: +7.0% DPS (strongest overall)
    [701] = { verdict = "UPGRADE", reason = "+7.0% DPS", qrow = { arbitration = { marginPercent = 7.0, model = "Physical" } } },
    -- Stronger drop boots: +5.2% DPS
    [706] = { verdict = "UPGRADE", reason = "+5.2% DPS", qrow = { arbitration = { marginPercent = 5.2, model = "Physical" } } },
    -- Weaker drop helm (+2.0% DPS) — must be suppressed by Bag Valor Helm (+4.5%)
    [705] = { verdict = "UPGRADE", reason = "+2.0% DPS", qrow = { arbitration = { marginPercent = 2.0, model = "Physical" } } },
    -- Exact tie with Bag (+4.5%) on cloak vs bag? Wait: test tiebreak via AH vs Drop on cloak
    [709] = { verdict = "UPGRADE", reason = "+3.0% DPS", qrow = { arbitration = { marginPercent = 3.0, model = "Physical" } } },
    -- Refusals (Contract 1)
    [707] = { verdict = "UNKNOWN", reason = "Set bonus unmodeled" },
    [708] = { verdict = "BLOCKED", reason = "Missing offhand model" },
    -- Non-upgrade (excluded from both upgrades & refused)
    [702] = { verdict = "NOT_UPGRADE", reason = "-1.5% DPS" },
  }

  ChestAdvisor._judgeEpoch = 5
  ChestAdvisor.gearForKey = function() return "fury" end
  ChestAdvisor.buildSpec = function() return mockSpec end
  ChestAdvisor._readWornLinks = function() return mockWorn end
  ChestAdvisor.readOffHandSpec = function() return nil end
  ChestAdvisor.getVerdicts = function() return mockVerdicts end
  ChestAdvisor._judgeQuestReward = function(link, _, id)
    local j = mockJudgements[id] or mockJudgements[link]
    if j then return j.verdict, j.reason or "", j.qrow end
    return "NOT_UPGRADE", "-1.0%", nil
  end
  pkg.GearRadar.Scan = function() return nil end
  pkg.Models.StatFocus.ReadLive = function() return nil end
  AU.ClearLastSnapshot()

  MightiePackDB.sources = {
    schema = 1,
    seen = {
      [701] = { ["drop|Edwin VanCleef|The Deadmines"] = { kind = "drop", name = "Edwin VanCleef", zone = "The Deadmines", n = 2, first = 100, last = 200 } },
      [702] = { ["drop|Defias Miner|The Deadmines"] = { kind = "drop", name = "Defias Miner", zone = "The Deadmines", n = 1, first = 100, last = 200 } },
      [705] = { ["drop|Rhahk'Zor|The Deadmines"] = { kind = "drop", name = "Rhahk'Zor", zone = "The Deadmines", n = 1, first = 100, last = 200 } },
      [706] = { ["drop|Sneed|The Deadmines"] = { kind = "drop", name = "Sneed", zone = "The Deadmines", n = 3, first = 100, last = 200 } },
      [707] = { ["drop|Gilnid|The Deadmines"] = { kind = "drop", name = "Gilnid", zone = "The Deadmines", n = 1, first = 100, last = 200 } },
      [708] = { ["drop|Mr. Smite|The Deadmines"] = { kind = "drop", name = "Mr. Smite", zone = "The Deadmines", n = 1, first = 100, last = 200 } },
      [709] = { ["drop|Cookie|The Deadmines"] = { kind = "drop", name = "Cookie", zone = "The Deadmines", n = 1, first = 100, last = 200 } },
    },
    observed = {},
  }

  local plan = PL.BuildPlan({ maxRows = 5 })
  check(realType(plan) == "table" and realType(plan.upgrades) == "table", "4. BuildPlan returns plan")

  local upgByID = {}
  for _, u in ipairs(plan.upgrades) do upgByID[u.itemID] = u end

  check(plan.upgrades[1] and plan.upgrades[1].itemID == 701 and plan.upgrades[1].route == "drop",
    "4. Stronger drop 701 (+7.0%) ranks #1 ahead of Bag (+4.5%) (Contract 7 pure Touchstone rank)")
  check(plan.upgrades[2] and plan.upgrades[2].itemID == 706 and plan.upgrades[2].route == "drop",
    "4. Stronger drop 706 (+5.2%) ranks #2 ahead of Bag (+4.5%)")
  check(plan.upgrades[3] and plan.upgrades[3].itemID == 101 and plan.upgrades[3].route == "bag",
    "4. Bag helm 101 (+4.5%) ranks #3")
  check(upgByID[705] == nil,
    "4. Per-slot Bag dominance suppresses weaker drop helm 705 (+2.0%)")
  check(upgByID[702] == nil,
    "4. NOT_UPGRADE drop 702 is excluded from upgrades")
  check(upgByID[701].buyout == nil and upgByID[701].price == nil,
    "4. Contract 7: drop candidates carry zero buyout/price fields")
  check(upgByID[701].action == "drop" and upgByID[701].isImmediate == false,
    "4. Drop candidate sets action='drop' and isImmediate=false")

  -- Contract 1: UNKNOWN & BLOCKED land in plan.refused with route = "drop"
  local refByID = {}
  for _, r in ipairs(plan.refused) do refByID[r.itemID] = r end
  check(refByID[707] ~= nil and refByID[707].route == "drop",
    "4. UNKNOWN drop 707 lands in plan.refused with route='drop'")
  check(refByID[708] ~= nil and refByID[708].route == "drop",
    "4. BLOCKED drop 708 lands in plan.refused with route='drop'")
  check(refByID[702] == nil,
    "4. NOT_UPGRADE drop 702 does NOT land in plan.refused")

  -- Route tiebreaker: on exact rank tie (+3.0% DPS), AH (priority 5) beats Drop (priority 7)
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 60,
    judgeEpoch = 5,
    specKey = "fury",
    level = 22,
    upgrades = {
      {
        itemID = 710,
        link = makeLink(710),
        name = "Quest-Row Cloak",
        equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE",
        reason = "+3.0% DPS",
        buyout = 5000,
        rank = { tier = 2, primary = 3.0, secondary = 24 },
        qrow = { arbitration = { marginPercent = 3.0, model = "Physical" } },
      },
    },
  })
  local planTie = PL.BuildPlan({ maxRows = 6 })
  local ahIdx, dropCloakIdx
  for idx, u in ipairs(planTie.upgrades) do
    if u.itemID == 710 and u.route == "ah" then ahIdx = idx end
    if u.itemID == 709 and u.route == "drop" then dropCloakIdx = idx end
  end
  check(ahIdx ~= nil and dropCloakIdx ~= nil and ahIdx < dropCloakIdx,
    "4. Route tiebreaker puts AH ahead of Drop on exact rank ties (ah="
      .. tostring(ahIdx) .. ", drop=" .. tostring(dropCloakIdx) .. ")")
  AU.ClearLastSnapshot()

  -- Boundary guard: DropRoute skips any candidate missing basis even if SRC returns one
  local savedCandFn = SRC.CandidateItemsForSlot
  SRC.CandidateItemsForSlot = function()
    return {
      {
        itemID = 701,
        link = makeLink(701),
        name = "Cruel Barb",
        equipLoc = "INVTYPE_WEAPON",
        sourceName = "No Basis Mob",
        basis = "",
      },
    }
  end
  local boundaryRes = DR.Collect({ spec = mockSpec, wornLinks = mockWorn })
  check(#boundaryRes.candidates == 0 and #boundaryRes.refused == 0,
    "4. DropRoute boundary guard skips any candidate lacking a non-empty basis")
  SRC.CandidateItemsForSlot = savedCandFn

  -- ExecuteAction prints factual drop provenance cleanly
  printed = {}
  local acted = PL.ExecuteAction(upgByID[701])
  check(acted == true and #printed == 1
    and printed[1]:find("Cruel Barb", 1, true) ~= nil
    and printed[1]:find("Edwin VanCleef", 1, true) ~= nil
    and printed[1]:find("The Deadmines", 1, true) ~= nil
    and printed[1]:find("observed 2x", 1, true) ~= nil,
    "4. PL.ExecuteAction(dropRow) prints factual item + source + place + basis: " .. tostring(printed[1]))
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 5. Combat & secret-value fail-closed gating
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Combat gating: zero live WoW API calls
  local beforeCalls = itemInfoCalls
  mockInCombat = true
  local combatItems = SRC.CandidateItemsForSlot(nil, 22)
  local combatCollect = DR.Collect({ spec = { level = 22 } })
  check(#combatItems == 0, "5. SRC.CandidateItemsForSlot returns {} in combat")
  check(#combatCollect.candidates == 0 and #combatCollect.refused == 0,
    "5. DR.Collect returns empty candidates and refused in combat")
  check(itemInfoCalls == beforeCalls, "5. Zero GetItemInfo/GetItemInfoInstant calls made in combat")
  mockInCombat = false

  -- Secret-value resilience: secret equipLoc, secret playerLevel, secret DB fields, secret UnitLevel
  local okLoc, resLoc = pcall(SRC.CandidateItemsForSlot, SECRET_STR, 22)
  check(okLoc and realType(resLoc) == "table" and #resLoc == 0,
    "5. Secret equipLoc fails closed cleanly without throwing")

  local okLvl, resLvl = pcall(SRC.CandidateItemsForSlot, nil, SECRET_NUM)
  check(okLvl and realType(resLvl) == "table",
    "5. Secret playerLevel is screened safely before any comparison")

  local savedSeen = MightiePackDB.sources.seen
  MightiePackDB.sources.seen = {
    [SECRET_NUM] = { ["drop|Mob|Zone"] = { kind = "drop", name = "Mob", zone = "Zone", n = 1 } },
    [701] = {
      ["drop|Secret|Zone"] = {
        kind = SECRET_STR,
        name = SECRET_STR,
        zone = SECRET_STR,
        n = SECRET_NUM,
        last = SECRET_NUM,
      },
    },
  }
  SD.rows = {
    [703] = {
      {
        kind = "drop",
        itemID = 703,
        name = SECRET_STR,
        basis = SECRET_STR,
        chance = SECRET_NUM,
      },
    },
  }
  local okSecretStore, resSecretStore = pcall(SRC.CandidateItemsForSlot, nil, 22)
  check(okSecretStore and realType(resSecretStore) == "table" and #resSecretStore == 0,
    "5. Secret fields in seen and SourceData.rows fail closed without throwing")

  local savedUnitLevel = _G.UnitLevel
  _G.UnitLevel = function() return SECRET_NUM end
  local okDrSecret, drSecretRes = pcall(DR.Collect, { spec = { level = SECRET_NUM } })
  check(okDrSecret and realType(drSecretRes) == "table" and #drSecretRes.candidates == 0,
    "5. Secret UnitLevel / ctx.spec.level fails closed cleanly in DR.Collect")

  local okFmt, fmtEff = pcall(DR.FormatEffort, { sourceName = SECRET_STR, count = SECRET_NUM })
  local okDet, fmtDet = pcall(DR.FormatDetail, { sourceName = SECRET_STR, place = SECRET_STR, chance = SECRET_NUM, basis = SECRET_STR })
  check(okFmt and realType(fmtEff) == "string" and okDet and realType(fmtDet) == "string",
    "5. FormatEffort and FormatDetail handle secret fields without throwing")

  _G.UnitLevel = savedUnitLevel
  MightiePackDB.sources.seen = savedSeen
  SD.rows = {}
end

_G.type = realType

print(("planner_drop_route_spec: %d check(s), %d failed"):format(checks, failed))
if failed == 0 then
  print("planner_drop_route_spec: ok")
else
  os.exit(1)
end
