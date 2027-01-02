-- tests/planner_spec.lua — Upgrade Planner Phase 2 unit & integration tests
-- (AuctionUpgrades snapshot retention + Modules/Planner/Core.lua + Core.lua wiring).
--
-- Run from repo root:  lua5.1 tests/planner_spec.lua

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
  if what == "Version" then return "0.3.99-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

-- Contract 3 guard: Planner must NEVER call IsInInstance().
IsInInstance = function()
  error("Contract 3 violation: IsInInstance() must never be called")
end

MightiePackDB = { modules = { Touchstone = true, Forager = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {}, gearFor = "ret" }

-- Controlled clock & client build
local mockTime = 1700000000
time = function() return mockTime end

local mockBuild = "63201"
local mockInterface = 16001
GetBuildInfo = function()
  return "1.15.8", mockBuild, "Dec 2026", mockInterface
end

local mockLevel = 60
UnitLevel = function(unit)
  if unit == "player" then return mockLevel end
  return 1
end
UnitClass = function(unit)
  if unit == "player" then return "Paladin", "PALADIN" end
  return "Warrior", "WARRIOR"
end

local mockInCombat = false
InCombatLockdown = function() return mockInCombat end
UnitAffectingCombat = function() return mockInCombat end

local SECRET_SENTINEL = {}
issecretvalue = function(v)
  return v == SECRET_SENTINEL
end

-- Item metadata registry
local ITEMS = {
  -- Worn baseline
  [10] = { name = "Worn Chest",     loc = "INVTYPE_CHEST",     ilvl = 50, qual = 3, sub = "Plate" },
  [11] = { name = "Worn Ring 1",    loc = "INVTYPE_FINGER",    ilvl = 48, qual = 3, sub = "Miscellaneous" },
  [12] = { name = "Worn Ring 2",    loc = "INVTYPE_FINGER",    ilvl = 48, qual = 3, sub = "Miscellaneous" },
  [15] = { name = "Worn Cloak",     loc = "INVTYPE_CLOAK",     ilvl = 46, qual = 2, sub = "Cloth" },
  [16] = { name = "Worn Sword",     loc = "INVTYPE_WEAPONMAINHAND", ilvl = 50, qual = 3, sub = "One-Handed Swords" },
  -- Bag upgrades & refusals
  [101] = { name = "Bag Valor Chest",   loc = "INVTYPE_CHEST",  ilvl = 58, qual = 3, sub = "Plate" },
  [102] = { name = "Bag Signet Ring",   loc = "INVTYPE_FINGER", ilvl = 58, qual = 3, sub = "Miscellaneous" },
  [103] = { name = "Bag Second Ring",   loc = "INVTYPE_FINGER", ilvl = 57, qual = 3, sub = "Miscellaneous" },
  [104] = { name = "Bag Set Helm",      loc = "INVTYPE_HEAD",   ilvl = 60, qual = 4, sub = "Plate" },
  [105] = { name = "Bag Proc Trinket",  loc = "INVTYPE_TRINKET", ilvl = 60, qual = 4, sub = "Miscellaneous" },
  [106] = { name = "Bag Trash Boots",   loc = "INVTYPE_FEET",   ilvl = 40, qual = 2, sub = "Plate" },
  [107] = { name = "Bag Sidegrade",     loc = "INVTYPE_WAIST",  ilvl = 55, qual = 3, sub = "Plate" },
  -- Quest rewards
  [201] = { name = "Quest Turn-In Blade", loc = "INVTYPE_WEAPONMAINHAND", ilvl = 61, qual = 3, sub = "One-Handed Swords" },
  [202] = { name = "Quest InProgress Helm", loc = "INVTYPE_HEAD", ilvl = 62, qual = 3, sub = "Plate" },
  [203] = { name = "Quest Unknown Relic", loc = "INVTYPE_TRINKET", ilvl = 60, qual = 3, sub = "Miscellaneous" },
  -- AH candidates
  [301] = { name = "AH Expensive Cloak", loc = "INVTYPE_CLOAK", ilvl = 60, qual = 3, sub = "Cloth" },
  [302] = { name = "AH Cheap Cloak",     loc = "INVTYPE_CLOAK", ilvl = 54, qual = 2, sub = "Cloth" },
  [303] = { name = "AH Mid Cloak",       loc = "INVTYPE_CLOAK", ilvl = 56, qual = 3, sub = "Cloth" },
  [304] = { name = "AH Weak Chest",      loc = "INVTYPE_CHEST", ilvl = 55, qual = 3, sub = "Plate" },
  [305] = { name = "AH Strong Chest",    loc = "INVTYPE_CHEST", ilvl = 64, qual = 4, sub = "Plate" },
  [306] = { name = "AH Weak Ring",       loc = "INVTYPE_FINGER", ilvl = 53, qual = 3, sub = "Miscellaneous" },
  [307] = { name = "AH Strong Ring",     loc = "INVTYPE_FINGER", ilvl = 63, qual = 4, sub = "Miscellaneous" },
  [308] = { name = "AH Defense Shield",  loc = "INVTYPE_SHIELD", ilvl = 60, qual = 3, sub = "Shields" },
  [309] = { name = "AH Hit Belt",        loc = "INVTYPE_WAIST",  ilvl = 60, qual = 3, sub = "Plate" },
}

local function makeLink(id)
  local it = ITEMS[id]
  if not it then return nil end
  return string.format("|cff0070dd|Hitem:%d::::::::60:::::|h[%s]|h|r", id, it.name)
end

C_Item = {
  GetItemInfoInstant = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return id, "Armor", it.sub, it.loc, 134939
  end,
  GetItemInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return it.name, makeLink(id), it.qual, it.ilvl, 50, "Armor", it.sub, 1, it.loc, 134939
  end,
  GetDetailedItemLevelInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    return it and it.ilvl or nil
  end,
  GetItemCount = function() return 0 end,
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

-- Fire ADDON_LOADED on all boot frames so WatchEvents / AU runtime arm
local function fireAddonLoaded()
  for _, f in ipairs(C.allFrames) do
    local handler = f.GetScript and f:GetScript("OnEvent")
    if type(handler) == "function" then
      pcall(handler, f, "ADDON_LOADED", "MightiePack")
    end
  end
end
fireAddonLoaded()

local AU = pkg.AuctionUpgrades
local PL = pkg.Planner
check(type(AU) == "table", "pkg.AuctionUpgrades exists")
check(type(PL) == "table", "pkg.Planner exists")

-- Verify TOC ordering invariant (Planner/Core.lua after AuctionUpgrades/Core.lua, before Panel.lua)
do
  local auIdx, plIdx, panelIdx
  for i, l in ipairs(tocLines) do
    if l == "Modules/AuctionUpgrades/Core.lua" then auIdx = i end
    if l == "Modules/Planner/Core.lua" then plIdx = i end
    if l == "Modules/AuctionUpgrades/Panel.lua" then panelIdx = i end
  end
  check(auIdx and plIdx and panelIdx and auIdx < plIdx and plIdx < panelIdx,
    "TOC order: AuctionUpgrades/Core < Planner/Core < AuctionUpgrades/Panel")
end

-- Mock Touchstone & client helpers cleanly per test section
local mockVerdicts = {}
local mockJudgements = {}
local mockGearForKey = "ret"
local mockSpec = {
  class = "PALADIN",
  name = "Retribution",
  weightsKey = "ret",
  role = "melee",
  clientRole = "DAMAGER",
  context = "leveling",
  level = 60,
}
local mockWorn = {
  [5] = makeLink(10),
  [11] = makeLink(11),
  [12] = makeLink(12),
  [15] = makeLink(15),
  [16] = makeLink(16),
}

local function installMockTouchstone()
  ChestAdvisor._judgeEpoch = 10
  ChestAdvisor.gearForKey = function() return mockGearForKey end
  ChestAdvisor.buildSpec = function() return mockSpec end
  ChestAdvisor._readWornLinks = function() return mockWorn end
  ChestAdvisor.readOffHandSpec = function() return nil end
  ChestAdvisor.getVerdicts = function() return mockVerdicts end
  ChestAdvisor.specsFor = function()
    return {
      { key = "ret", name = "Retribution", role = "DAMAGER", orderWord = "melee", weightsKey = "ret" },
      { key = "holy", name = "Holy", role = "HEALER", orderWord = "spell", weightsKey = "holy" },
      { key = "prot", name = "Protection", role = "TANK", orderWord = "melee", weightsKey = "prot" },
    }
  end
  ChestAdvisor.lookupSpec = function(_, key)
    for _, s in ipairs(ChestAdvisor.specsFor()) do
      if s.key == key then return s end
    end
    return nil
  end
  ChestAdvisor._judgeQuestReward = function(link, _, id)
    local j = mockJudgements[id] or mockJudgements[link]
    if j then
      return j.verdict, j.reason or "", j.qrow
    end
    return "NOT_UPGRADE", "-2.0% DPS", nil
  end
end
installMockTouchstone()

-- Override GearRadar.Scan / StatFocus.ReadLive cleanly where needed
local mockRadarReport = nil
pkg.GearRadar.Scan = function() return mockRadarReport end
local mockFocus = nil
pkg.Models.StatFocus.ReadLive = function() return mockFocus end

-- Mock Auction House API
local ahShown = false
AuctionHouseFrame = {
  IsShown = function() return ahShown end,
  SetDisplayMode = function() end,
  SelectBrowseResult = function() end,
  SearchBar = { SearchBox = { SetText = function() end } },
}
AuctionHouseFrameDisplayMode = { Buy = 1 }
Enum = Enum or {}
Enum.AuctionHouseFilter = { UsableOnly = 1, UncommonQuality = 2, RareQuality = 3, EpicQuality = 4 }
Enum.AuctionHouseSortOrder = { Price = 0, Level = 1 }
Enum.ItemClass = { Armor = 4, Weapon = 2 }

local mockBrowseRows = {}
local mockSearchRows = {}
C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return true end,
  SendBrowseQuery = function()
    for _, f in ipairs(C.allFrames) do
      local h = f.GetScript and f:GetScript("OnEvent")
      if h then pcall(h, f, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
    end
  end,
  GetBrowseResults = function() return mockBrowseRows end,
  HasFullBrowseResults = function() return true end,
  SendSearchQuery = function(itemKey)
    for _, f in ipairs(C.allFrames) do
      local h = f.GetScript and f:GetScript("OnEvent")
      if h then pcall(h, f, "ITEM_SEARCH_RESULTS_UPDATED", itemKey) end
    end
  end,
  GetNumItemSearchResults = function(itemKey)
    local list = itemKey and mockSearchRows[itemKey.itemID]
    return list and #list or 0
  end,
  GetItemSearchResultInfo = function(itemKey, i)
    local list = itemKey and mockSearchRows[itemKey.itemID]
    return list and list[i] or nil
  end,
}

local function fireRuntime(event)
  local rf = AU._runtimeFrame and AU._runtimeFrame()
  local h = rf and rf.GetScript and rf:GetScript("OnEvent")
  if type(h) == "function" then pcall(h, rf, event) end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. AH Last-Scan Snapshot Retention
-- ═══════════════════════════════════════════════════════════════════════════════
do
  AU.ClearLastSnapshot()
  local snap, why = AU.GetLastSnapshot()
  check(snap == nil and why == "none", "1. GetLastSnapshot returns nil, 'none' initially")

  ahShown = true
  mockGearForKey = "ret"
  mockSpec.weightsKey = "ret"
  mockSpec.name = "Retribution"
  mockJudgements[301] = { verdict = "UPGRADE", reason = "+4.0% DPS", qrow = { arbitration = { model = "Physical", marginPercent = 4.0 } } }
  mockJudgements[302] = { verdict = "UPGRADE", reason = "+1.5% DPS", qrow = { arbitration = { model = "Physical", marginPercent = 1.5 } } }
  mockBrowseRows = {
    { itemKey = { itemID = 301, itemLevel = 60, itemSuffix = 0 }, minPrice = 5000000, totalQuantity = 1 },
    { itemKey = { itemID = 302, itemLevel = 54, itemSuffix = 0 }, minPrice = 10000, totalQuantity = 1 },
  }
  mockSearchRows = {
    [301] = { { itemLink = makeLink(301), buyoutAmount = 5000000, quantity = 1 } },
    [302] = { { itemLink = makeLink(302), buyoutAmount = 10000, quantity = 1 } },
  }

  local okScan = AU.StartScan()
  check(okScan == true, "1. Real AU.StartScan succeeds")
  check(#AU.GetResults() == 2, "1. AU scan finds 2 upgrades")

  -- Close AH: live results clear, snapshot persists!
  ahShown = false
  fireRuntime("AUCTION_HOUSE_CLOSED")
  check(#AU.GetResults() == 0, "1. AUCTION_HOUSE_CLOSED still clears AU.GetResults() to 0")

  snap, why = AU.GetLastSnapshot()
  check(type(snap) == "table" and #snap.upgrades == 2,
    "1. AU.GetLastSnapshot persists 2 upgrades across AUCTION_HOUSE_CLOSED")
  check(snap.specKey == "ret" and snap.level == 60 and snap.judgeEpoch == 10,
    "1. Snapshot records specKey, level, judgeEpoch")
  check(snap.upgrades[1].itemID == 301 and snap.upgrades[1].buyout == 5000000,
    "1. Snapshot preserves ranked order and buyout")

  -- Override-spec scan does NOT overwrite main-spec snapshot
  ahShown = true
  AU.SetOverrideSpec("holy")
  mockJudgements[303] = { verdict = "UPGRADE", reason = "+9.0% Healing" }
  mockBrowseRows = {
    { itemKey = { itemID = 303, itemLevel = 56, itemSuffix = 0 }, minPrice = 20000, totalQuantity = 1 },
  }
  mockSearchRows = { [303] = { { itemLink = makeLink(303), buyoutAmount = 20000, quantity = 1 } } }
  AU.StartScan()
  ahShown = false
  fireRuntime("AUCTION_HOUSE_CLOSED")
  AU.SetOverrideSpec(nil)

  snap = AU.GetLastSnapshot()
  check(type(snap) == "table" and #snap.upgrades == 2 and snap.upgrades[1].itemID == 301,
    "1. Override-spec scan does NOT overwrite main-spec Planner snapshot")

  -- TTL invalidation (> 4 hours)
  mockTime = mockTime + AU.SNAPSHOT_TTL_SEC + 1
  snap, why = AU.GetLastSnapshot()
  check(snap == nil and why == "stale", "1. Snapshot invalidates as 'stale' after 4h TTL")
  mockTime = mockTime - (AU.SNAPSHOT_TTL_SEC + 1)
  check(AU.GetLastSnapshot() ~= nil, "1. Snapshot valid again within TTL")

  -- judgeEpoch invalidation
  ChestAdvisor._judgeEpoch = 11
  snap, why = AU.GetLastSnapshot()
  check(snap == nil and why == "epoch_changed", "1. Snapshot invalidates on judgeEpoch bump")
  ChestAdvisor._judgeEpoch = 10

  -- level invalidation
  mockLevel = 61
  snap, why = AU.GetLastSnapshot()
  check(snap == nil and why == "level_changed", "1. Snapshot invalidates on player level change")
  mockLevel = 60

  -- specKey invalidation
  mockGearForKey = "prot"
  snap, why = AU.GetLastSnapshot()
  check(snap == nil and why == "spec_changed", "1. Snapshot invalidates on specKey change")
  mockGearForKey = "ret"
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. 16001 Quest-Log Probe & Gating
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local quests = {}
  local selectedQid = 1001
  local simulateBrokenQid = false

  C_QuestLog = {
    GetNumQuestLogEntries = function() return #quests end,
    GetInfo = function(i) return quests[i] end,
    IsComplete = function(qid)
      for _, q in ipairs(quests) do
        if q.questID == qid then return q.isComplete end
      end
      return false
    end,
    GetSelectedQuest = function() return selectedQid end,
    SetSelectedQuest = function(qid) selectedQid = qid end,
  }
  GetNumQuestLogChoices = function(qid)
    local target = simulateBrokenQid and selectedQid or qid
    for _, q in ipairs(quests) do
      if q.questID == target then return #(q.choices or {}) end
    end
    return 0
  end
  GetQuestLogChoiceInfo = function(idx, qid)
    local target = simulateBrokenQid and selectedQid or qid
    for _, q in ipairs(quests) do
      if q.questID == target and q.choices and q.choices[idx] then
        local id = q.choices[idx]
        return ITEMS[id].name, 134939, 1, 3, true, id
      end
    end
    return nil
  end
  GetNumQuestLogRewards = function(qid)
    local target = simulateBrokenQid and selectedQid or qid
    for _, q in ipairs(quests) do
      if q.questID == target then return #(q.rewards or {}) end
    end
    return 0
  end
  GetQuestLogRewardInfo = function(idx, qid)
    local target = simulateBrokenQid and selectedQid or qid
    for _, q in ipairs(quests) do
      if q.questID == target and q.rewards and q.rewards[idx] then
        local id = q.rewards[idx]
        return ITEMS[id].name, 134939, 1, 3, true, id
      end
    end
    return nil
  end

  -- Unprobed state fails closed
  MightiePackDB.planner = nil
  check(PL.GetQuestProbeStatus().status == "unprobed", "2. Unprobed state initially")
  check(PL.InProgressQuestScanAllowed() == false, "2. InProgressQuestScanAllowed is false when unprobed")

  -- 1 completed quest (201) and 1 in-progress quest (202)
  quests = {
    { questID = 1001, title = "Completed Duty", isHeader = false, isComplete = true, choices = { 201 } },
    { questID = 1002, title = "Ongoing Trial",  isHeader = false, isComplete = false, choices = { 202 } },
  }
  mockJudgements[201] = { verdict = "UPGRADE", reason = "+3.0% DPS" }
  mockJudgements[202] = { verdict = "UPGRADE", reason = "+5.0% DPS" }
  AU.ClearLastSnapshot()
  mockVerdicts = {}
  local plan = PL.BuildPlan()
  local saw201, saw202 = false, false
  for _, u in ipairs(plan.upgrades) do
    if u.itemID == 201 then saw201 = true end
    if u.itemID == 202 then saw202 = true end
  end
  check(saw201 == true and saw202 == false,
    "2. Unprobed state scans completed quests (201) and skips in-progress quests (202)")

  -- Probe with < 2 reward quests -> inconclusive
  quests = {
    { questID = 1001, title = "Completed Duty", isHeader = false, isComplete = true, choices = { 201 } },
    { questID = 1003, title = "No Gear Quest",  isHeader = false, isComplete = false, choices = {} },
  }
  local pInc = PL.ProbeQuestLogAPI()
  check(pInc.status == "inconclusive", "2. Probe with < 2 reward quests returns 'inconclusive'")
  check(PL.InProgressQuestScanAllowed() == false, "2. Inconclusive keeps in-progress scan locked")

  -- Probe where non-selected quest mirrors selected quest -> failed
  quests = {
    { questID = 1001, title = "Completed Duty", isHeader = false, isComplete = true, choices = { 201 } },
    { questID = 1002, title = "Ongoing Trial",  isHeader = false, isComplete = false, choices = { 202 } },
  }
  simulateBrokenQid = true
  local pFail = PL.ProbeQuestLogAPI()
  check(pFail.status == "failed", "2. Probe with identical/mirrored reward sets returns 'failed'")
  check(PL.InProgressQuestScanAllowed() == false, "2. Failed probe keeps in-progress scan locked")

  -- Probe with >= 2 distinct reward sets -> passed
  simulateBrokenQid = false
  local pPass = PL.ProbeQuestLogAPI()
  check(pPass.status == "passed", "2. Probe with >= 2 distinct reward sets returns 'passed'")
  check(PL.InProgressQuestScanAllowed() == true, "2. Passed probe unlocks in-progress quest scan")

  -- Now both 201 and 202 appear!
  PL._dirty = true
  plan = PL.BuildPlan()
  saw201, saw202 = false, false
  for _, u in ipairs(plan.upgrades) do
    if u.itemID == 201 then saw201 = true check(u.effortText == "QUEST \194\183 Turn in", "2. Complete quest effortText") end
    if u.itemID == 202 then saw202 = true check(u.effortText == "QUEST \194\183 Log", "2. In-progress quest effortText") end
  end
  check(saw201 and saw202, "2. Passed probe allows both complete and in-progress quest upgrades")

  -- Client build change invalidates passed probe back to unprobed
  mockBuild = "63202"
  check(PL.GetQuestProbeStatus().status == "unprobed", "2. Build change invalidates passed probe to 'unprobed'")
  check(PL.InProgressQuestScanAllowed() == false, "2. Build change locks in-progress scan")
  mockBuild = "63201"
  PL.ProbeQuestLogAPI() -- re-pass for subsequent tests if needed, or clear

  -- Corrupt MightiePackDB.planner preserved
  MightiePackDB.planner = "corrupt_planner"
  check(PL.GetQuestProbeStatus().status == "unprobed", "2. Corrupt planner SV resets cleanly")
  check(type(MightiePackDB._corrupt) == "table" and MightiePackDB._corrupt.planner == "corrupt_planner",
    "2. Corrupt planner SV preserved under _corrupt.planner")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. Contract 1 (Refusals Stay Refusals) & Exclusion of NOT_UPGRADE / TRADE_OFF
-- ═══════════════════════════════════════════════════════════════════════════════
do
  MightiePackDB.planner = nil
  AU.ClearLastSnapshot()
  C_QuestLog.GetNumQuestLogEntries = function() return 1 end
  C_QuestLog.GetInfo = function() return { questID = 1005, title = "Relic Quest", isHeader = false } end
  C_QuestLog.IsComplete = function() return true end
  GetNumQuestLogChoices = function() return 1 end
  GetQuestLogChoiceInfo = function() return ITEMS[203].name, 134939, 1, 3, true, 203 end
  GetNumQuestLogRewards = function() return 0 end

  mockJudgements[203] = { verdict = "UNKNOWN", reason = "Equip-effect trinket cannot be modeled" }
  mockVerdicts = {
    [makeLink(104)] = { verdict = "BLOCKED", reason = "Set bonus piece", itemID = 104, equipLoc = "INVTYPE_HEAD" },
    [makeLink(105)] = { verdict = "UNKNOWN", reason = "Proc trinket unmodeled", itemID = 105, equipLoc = "INVTYPE_TRINKET" },
    [makeLink(106)] = { verdict = "NOT_UPGRADE", reason = "-12.0% DPS", itemID = 106, equipLoc = "INVTYPE_FEET" },
    [makeLink(107)] = { verdict = "TRADE_OFF", reason = "+1.0% DPS / -3.0% Surv", itemID = 107, equipLoc = "INVTYPE_WAIST" },
    [makeLink(101)] = { verdict = "UPGRADE", reason = "+3.2% DPS", itemID = 101, equipLoc = "INVTYPE_CHEST" },
  }

  local plan = PL.BuildPlan()
  check(#plan.upgrades == 1 and plan.upgrades[1].itemID == 101,
    "3. Only verdict == 'UPGRADE' ranks in plan.upgrades")
  check(#plan.refused == 3, "3. UNKNOWN and BLOCKED collect into plan.refused (3 items)")
  for _, r in ipairs(plan.refused) do
    check(r.itemID ~= 101 and r.itemID ~= 106 and r.itemID ~= 107,
      "3. plan.refused holds only UNKNOWN/BLOCKED, never UPGRADE/NOT_UPGRADE/TRADE_OFF")
    check(type(r.route) == "string" and type(r.reason) == "string" and r.reason ~= "",
      "3. Refused entries carry route and reason")
  end
  for _, row in ipairs(plan.rows) do
    check(row.itemID ~= 104 and row.itemID ~= 105 and row.itemID ~= 106 and row.itemID ~= 107,
      "3. Refusals, NOT_UPGRADE, and TRADE_OFF never appear in plan.rows")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 4. Contract 7 (No %/gold) + Bag Dominance + Slot Dedup + ItemID Dedup
-- ═══════════════════════════════════════════════════════════════════════════════
do
  C_QuestLog.GetNumQuestLogEntries = function() return 0 end
  mockVerdicts = {}

  -- 4a. Contract 7: +4.0% 500g ALWAYS outranks +1.5% 1g
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 120,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 302, link = makeLink(302), name = "AH Cheap Cloak", equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE", reason = "+1.5% DPS", rank = { tier = 2, primary = 1.5, secondary = 8 }, buyout = 10000 },
      { itemID = 301, link = makeLink(301), name = "AH Expensive Cloak", equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE", reason = "+4.0% DPS", rank = { tier = 2, primary = 4.0, secondary = 14 }, buyout = 5000000 },
    },
  })
  local plan = PL.BuildPlan()
  check(plan.rows[1] and plan.rows[1].itemID == 301,
    "4a. Contract 7: +4.0% 500g AH upgrade outranks +1.5% 1g AH upgrade")
  check(plan.rows[1].effortText == "AH \194\183 500g 2m",
    "4a. AH effortText shows compact gold and age ('AH · 500g 2m'), got: " .. tostring(plan.rows[1].effortText))

  -- 4b. Single-slot Bag dominance: +4.0% Bag chest suppresses +2.5% AH chest, allows +6.0% AH chest
  mockVerdicts = {
    [makeLink(101)] = { verdict = "UPGRADE", reason = "+4.0% DPS", itemID = 101, equipLoc = "INVTYPE_CHEST",
      rank = { tier = 2, primary = 4.0, secondary = 8 } },
  }
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 60,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 304, link = makeLink(304), name = "AH Weak Chest", equipLoc = "INVTYPE_CHEST",
        verdict = "UPGRADE", reason = "+2.5% DPS", rank = { tier = 2, primary = 2.5, secondary = 5 }, buyout = 10000 },
    },
  })
  plan = PL.BuildPlan()
  local sawWeakChest = false
  for _, u in ipairs(plan.upgrades) do if u.itemID == 304 then sawWeakChest = true end end
  check(sawWeakChest == false, "4b. Single-slot: +4.0% Bag chest suppresses weaker +2.5% AH chest")

  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 60,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 305, link = makeLink(305), name = "AH Strong Chest", equipLoc = "INVTYPE_CHEST",
        verdict = "UPGRADE", reason = "+6.0% DPS", rank = { tier = 2, primary = 6.0, secondary = 14 }, buyout = 80000 },
    },
  })
  plan = PL.BuildPlan()
  check(plan.upgrades[1] and plan.upgrades[1].itemID == 305 and plan.upgrades[2] and plan.upgrades[2].itemID == 101,
    "4b. Single-slot: stronger +6.0% AH chest still appears alongside +4.0% Bag chest")

  -- 4c. Dual-slot Bag dominance: 1 Bag ring allows 2nd ring; 2 Bag rings suppress weaker AH ring
  mockVerdicts = {
    [makeLink(102)] = { verdict = "UPGRADE", reason = "+4.0% DPS", itemID = 102, equipLoc = "INVTYPE_FINGER",
      rank = { tier = 2, primary = 4.0, secondary = 10 } },
  }
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 60,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 306, link = makeLink(306), name = "AH Weak Ring", equipLoc = "INVTYPE_FINGER",
        verdict = "UPGRADE", reason = "+2.5% DPS", rank = { tier = 2, primary = 2.5, secondary = 5 }, buyout = 10000 },
    },
  })
  plan = PL.BuildPlan()
  check(#plan.rows == 2 and plan.rows[1].itemID == 102 and plan.rows[2].itemID == 306,
    "4c. Dual-slot: 2 distinct ring upgrades can both appear in Top-3 when only 1 Bag ring owned")

  mockVerdicts[makeLink(103)] = { verdict = "UPGRADE", reason = "+3.5% DPS", itemID = 103, equipLoc = "INVTYPE_FINGER",
    rank = { tier = 2, primary = 3.5, secondary = 9 } }
  PL._dirty = true
  plan = PL.BuildPlan()
  local sawWeakRing = false
  for _, u in ipairs(plan.upgrades) do if u.itemID == 306 then sawWeakRing = true end end
  check(sawWeakRing == false, "4c. Dual-slot: 2 stronger Bag rings suppress weaker +2.5% AH ring")

  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 60,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 307, link = makeLink(307), name = "AH Strong Ring", equipLoc = "INVTYPE_FINGER",
        verdict = "UPGRADE", reason = "+6.0% DPS", rank = { tier = 2, primary = 6.0, secondary = 15 }, buyout = 90000 },
    },
  })
  plan = PL.BuildPlan()
  check(plan.upgrades[1] and plan.upgrades[1].itemID == 307,
    "4c. Dual-slot: stronger +6.0% AH ring still outranks 2 Bag rings")

  -- 4d. 3 AH cloaks dedup to 1 cloak in Top-3 so Chest and Weapon show
  mockVerdicts = {}
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 60,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 301, link = makeLink(301), name = "AH Cloak A", equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE", reason = "+7.0% DPS", rank = { tier = 2, primary = 7.0, secondary = 14 }, buyout = 50000 },
      { itemID = 303, link = makeLink(303), name = "AH Cloak B", equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE", reason = "+6.5% DPS", rank = { tier = 2, primary = 6.5, secondary = 10 }, buyout = 40000 },
      { itemID = 302, link = makeLink(302), name = "AH Cloak C", equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE", reason = "+6.0% DPS", rank = { tier = 2, primary = 6.0, secondary = 8 }, buyout = 30000 },
      { itemID = 304, link = makeLink(304), name = "AH Chest",   equipLoc = "INVTYPE_CHEST",
        verdict = "UPGRADE", reason = "+5.0% DPS", rank = { tier = 2, primary = 5.0, secondary = 5 }, buyout = 20000 },
      { itemID = 201, link = makeLink(201), name = "AH Sword",   equipLoc = "INVTYPE_WEAPONMAINHAND",
        verdict = "UPGRADE", reason = "+4.0% DPS", rank = { tier = 2, primary = 4.0, secondary = 11 }, buyout = 20000 },
    },
  })
  plan = PL.BuildPlan()
  check(#plan.rows == 3
    and plan.rows[1].itemID == 301
    and plan.rows[2].itemID == 304
    and plan.rows[3].itemID == 201,
    "4d. 3 AH cloaks deduplicate to 1 cloak in Top-3 so Chest and Weapon show")

  -- 4e. Same itemID in Bag and AH deduplicates to Bag
  mockVerdicts = {
    [makeLink(301)] = { verdict = "UPGRADE", reason = "+7.0% DPS", itemID = 301, equipLoc = "INVTYPE_CLOAK",
      rank = { tier = 2, primary = 7.0, secondary = 14 } },
  }
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 60,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 301, link = makeLink(301), name = "AH Cloak A", equipLoc = "INVTYPE_CLOAK",
        verdict = "UPGRADE", reason = "+7.0% DPS", rank = { tier = 2, primary = 7.0, secondary = 14 }, buyout = 50000 },
    },
  })
  plan = PL.BuildPlan()
  check(#plan.upgrades == 1 and plan.upgrades[1].route == "bag",
    "4e. Same itemID in Bag and AH deduplicates to Bag")

  -- 4f. Strict weak ordering in PL.CompareCandidates when one tied item has price = nil
  do
    local lowP  = { itemID = 401, name = "Low",  route = "ah", rank = { tier = 2, primary = 3.0, secondary = 5 }, price = 1000 }
    local nilP  = { itemID = 400, name = "Nil",  route = "ah", rank = { tier = 2, primary = 3.0, secondary = 5 }, price = nil }
    local highP = { itemID = 402, name = "High", route = "ah", rank = { tier = 2, primary = 3.0, secondary = 5 }, price = 50000 }
    check(PL.CompareCandidates(lowP, highP) == true, "4f. low < high")
    check(PL.CompareCandidates(highP, nilP) == true, "4f. high < nilPrice (math.huge)")
    check(PL.CompareCandidates(lowP, nilP) == true, "4f. transitivity: low < nilPrice")
    check(PL.CompareCandidates(nilP, highP) == false and PL.CompareCandidates(nilP, lowP) == false,
      "4f. asymmetry: nilPrice is never before priced items")
    local list = { nilP, highP, lowP }
    table.sort(list, PL.CompareCandidates)
    check(list[1] == lowP and list[2] == highP and list[3] == nilP,
      "4f. table.sort orders tied candidates strictly as low, high, nilPrice")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 5. Milestones & Cap Badges (Contract 3)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  mockVerdicts = {}
  AU.ClearLastSnapshot()
  local mockDefense = 425
  local mockHit = 4.0
  local mockExp = 3.0
  Verdict = Verdict or {}
  Verdict.playerDefenseSkill = function() return mockDefense end
  Verdict.playerHitPercent = function() return mockHit end
  Verdict.playerExpertisePercent = function() return mockExp end

  -- 5a. Tank in raid context with 425 Defense -> "Def 425/440 (15 to cap)" + "-> 440 Def" badge
  mockSpec = {
    class = "WARRIOR", name = "Protection", weightsKey = "prot",
    role = "melee", clientRole = "TANK", context = "raid", level = 60,
  }
  mockFocus = { model = "tank", context = "raid", seek = { { key = "Defense", label = "Defense" } } }
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 30,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 308, link = makeLink(308), name = "AH Defense Shield", equipLoc = "INVTYPE_SHIELD",
        verdict = "UPGRADE", reason = "+5.0% Surv (+15 Defense)",
        rank = { tier = 2, primary = 5.0, secondary = 10 }, buyout = 50000 },
    },
  })
  local plan = PL.BuildPlan()
  check(plan.milestone.text == "Def 425/440 (15 to cap)",
    "5a. Tank raid milestone text: " .. tostring(plan.milestone.text))
  check(plan.rows[1] and plan.rows[1].milestoneBadge == "-> 440 Def",
    "5a. Tank raid defense upgrade gets '-> 440 Def' badge, got: " .. tostring(plan.rows[1] and plan.rows[1].milestoneBadge))

  -- 5b. Tank in dungeon context -> 435 target
  mockSpec.context = "dungeon"
  mockFocus.context = "dungeon"
  PL._dirty = true
  plan = PL.BuildPlan()
  check(plan.milestone.text == "Def 425/435 (10 to cap)",
    "5b. Tank dungeon milestone text: " .. tostring(plan.milestone.text))
  check(plan.rows[1] and plan.rows[1].milestoneBadge == "-> 435 Def",
    "5b. Tank dungeon defense upgrade gets '-> 435 Def' badge")

  -- 5c. Physical DPS hit deficit & badge
  mockSpec = {
    class = "WARRIOR", name = "Fury", weightsKey = "fury",
    role = "melee", clientRole = "DAMAGER", context = "raid", level = 60,
  }
  mockFocus = { model = "physical", context = "raid", seek = { { key = "Hit", label = "Hit" } } }
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 30,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 309, link = makeLink(309), name = "AH Hit Belt", equipLoc = "INVTYPE_WAIST",
        verdict = "UPGRADE", reason = "+4.0% DPS (+2% Hit)",
        rank = { tier = 2, primary = 4.0, secondary = 10 }, buyout = 50000 },
    },
  })
  plan = PL.BuildPlan()
  check(plan.milestone.capKind == "hit" and plan.milestone.capTarget == 8,
    "5c. Physical DPS raid hit target is 8%")
  check(plan.rows[1] and plan.rows[1].milestoneBadge == "-> Hit cap",
    "5c. Hit upgrade gets '-> Hit cap' badge")

  -- 5d. Leveling context -> "Leveling · X/Y slots current"
  mockSpec.context = "leveling"
  mockFocus = { model = "physical", context = "leveling", seek = { { key = "Strength", label = "Strength" } } }
  mockRadarReport = {
    level = 35, classToken = "PALADIN", bestArmor = "Mail",
    totalSlots = 16, emptyCount = 1, wrongArmorCount = 1, outleveledCount = 1,
    slots = {},
  }
  PL._dirty = true
  plan = PL.BuildPlan()
  check(plan.milestone.text == "Leveling \194\183 13/16 slots current",
    "5d. Leveling milestone text: " .. tostring(plan.milestone.text))

  -- 5e. Fixes empty / Fixes armor badges on upgrade rows
  mockRadarReport = {
    level = 35, classToken = "PALADIN", bestArmor = "Mail",
    totalSlots = 16, emptyCount = 1, wrongArmorCount = 1, outleveledCount = 0,
    slots = {
      { slotId = 17, slotLabel = "Off Hand", flags = { "empty" }, score = 100, orderIdx = 16 },
      { slotId = 6,  slotLabel = "Waist",    flags = { "wrong_armor" }, score = 80, orderIdx = 8 },
    },
  }
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 30,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 308, link = makeLink(308), name = "AH Shield", equipLoc = "INVTYPE_SHIELD",
        verdict = "UPGRADE", reason = "+5.0% Surv", rank = { tier = 2, primary = 5.0, secondary = 10 }, buyout = 50000 },
      { itemID = 309, link = makeLink(309), name = "AH Belt", equipLoc = "INVTYPE_WAIST",
        verdict = "UPGRADE", reason = "+4.0% DPS", rank = { tier = 2, primary = 4.0, secondary = 10 }, buyout = 40000 },
    },
  })
  plan = PL.BuildPlan()
  check(plan.rows[1].milestoneBadge == "Fixes empty", "5e. Empty slot upgrade gets 'Fixes empty' badge")
  check(plan.rows[2].milestoneBadge == "Fixes armor", "5e. Wrong-armor slot upgrade gets 'Fixes armor' badge")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 6. Honest Gap Leads
-- ═══════════════════════════════════════════════════════════════════════════════
do
  AU.ClearLastSnapshot()
  mockVerdicts = {
    [makeLink(101)] = { verdict = "UPGRADE", reason = "+4.0% DPS", itemID = 101, equipLoc = "INVTYPE_CHEST",
      rank = { tier = 2, primary = 4.0, secondary = 8 } },
  }
  mockFocus = { model = "physical", context = "leveling", seek = { { key = "Strength", label = "Strength" } } }
  -- Mock Forager proficiency + CraftingMaterialForSlot behavior
  pkg.Forager = pkg.Forager or {}
  pkg.Forager.Professions = function() return { Tailoring = 150 } end
  pkg.Forager.Covered = function() return true end
  mockRadarReport = {
    level = 35, classToken = "PRIEST", bestArmor = "Cloth",
    totalSlots = 16, emptyCount = 1, wrongArmorCount = 0, outleveledCount = 2,
    slots = {
      { slotId = 5,  slotKey = "Chest", slotLabel = "Chest", flags = { "outleveled" }, score = 50, orderIdx = 5 },
      { slotId = 15, slotKey = "Back",  slotLabel = "Back",  flags = { "empty" },      score = 100, orderIdx = 4 },
      { slotId = 1,  slotKey = "Head",  slotLabel = "Head",  flags = { "outleveled" }, score = 55, orderIdx = 1 },
    },
  }
  local plan = PL.BuildPlan()
  check(#plan.rows == 3, "6. Top-3 fills to 3 rows (1 upgrade + 2 gaps)")
  check(plan.rows[1].itemID == 101 and not plan.rows[1].isGap, "6. Row 1 is concrete Bag upgrade")
  check(plan.rows[2].isGap == true and plan.rows[2].slotId == 15 and plan.rows[2].effortText == "GAP \194\183 Radar",
    "6. Row 2 is highest-severity empty Back gap lead (not Chest which already has upgrade)")
  check(plan.rows[3].isGap == true and plan.rows[3].slotId == 1 and plan.rows[3].effortText == "GAP \194\183 Gather"
    and plan.rows[3].material == "Silk Cloth",
    "6. Row 3 is outleveled Head gap lead with Forager material 'Silk Cloth'")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 7. Combat & Secret Safety (Zero live API calls in combat)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local cachedBefore = PL.BuildPlan()
  check(#cachedBefore.rows == 3, "7. Pre-warmed cached plan has 3 rows")

  local savedUnitLevel = UnitLevel
  local savedJudge = ChestAdvisor._judgeQuestReward
  local savedBuildSpec = ChestAdvisor.buildSpec
  local savedReadWorn = ChestAdvisor._readWornLinks
  local savedScan = pkg.GearRadar.Scan
  local savedFocus = pkg.Models.StatFocus.ReadLive
  local savedGetNumEntries = C_QuestLog.GetNumQuestLogEntries

  UnitLevel = function() error("UnitLevel called in combat") end
  ChestAdvisor._judgeQuestReward = function() error("_judgeQuestReward called in combat") end
  ChestAdvisor.buildSpec = function() error("buildSpec called in combat") end
  ChestAdvisor._readWornLinks = function() error("_readWornLinks called in combat") end
  pkg.GearRadar.Scan = function() error("GearRadar.Scan called in combat") end
  pkg.Models.StatFocus.ReadLive = function() error("StatFocus.ReadLive called in combat") end
  C_QuestLog.GetNumQuestLogEntries = function() error("C_QuestLog called in combat") end

  mockInCombat = true
  local combatPlan = PL.BuildPlan()
  check(combatPlan.inCombat == true and #combatPlan.rows == 3 and combatPlan.rows[1].itemID == 101,
    "7. In combat, BuildPlan returns cached plan with zero live API calls")

  local probeRes, probeErr = PL.ProbeQuestLogAPI()
  check(probeRes == nil and probeErr == "in combat", "7. ProbeQuestLogAPI fails closed in combat")

  mockInCombat = false
  UnitLevel = savedUnitLevel
  ChestAdvisor._judgeQuestReward = savedJudge
  ChestAdvisor.buildSpec = savedBuildSpec
  ChestAdvisor._readWornLinks = savedReadWorn
  pkg.GearRadar.Scan = savedScan
  pkg.Models.StatFocus.ReadLive = savedFocus
  C_QuestLog.GetNumQuestLogEntries = savedGetNumEntries

  -- Secret-value screening
  mockVerdicts = {
    [makeLink(101)] = { verdict = SECRET_SENTINEL, itemID = 101, equipLoc = "INVTYPE_CHEST" },
  }
  C_QuestLog.GetNumQuestLogEntries = function() return SECRET_SENTINEL end
  Verdict.playerDefenseSkill = function() return SECRET_SENTINEL end
  PL._dirty = true
  local secPlan = PL.BuildPlan()
  check(type(secPlan) == "table" and #secPlan.upgrades == 0,
    "7. Secret API returns are screened cleanly without error")
end

-- ── B4-49: secret buyout not bid-only, INVTYPE_WEAPON cap 2, BuildPlan cache ──
do
  -- Secret buyout must NOT mislabel as bid-only (stub GetLastSnapshot so SECRET_SENTINEL reaches Planner)
  mockVerdicts = {}
  C_QuestLog.GetNumQuestLogEntries = function() return 0 end
  local origGetSnap = AU.GetLastSnapshot
  AU.GetLastSnapshot = function()
    return {
      scannedAt = mockTime - 30,
      ageSeconds = 30,
      judgeEpoch = 10,
      specKey = "ret",
      level = 60,
      upgrades = {
        { itemID = 390, link = makeLink(390), name = "Secret BO Blade", equipLoc = "INVTYPE_WEAPON",
          verdict = "UPGRADE", reason = "+5.0% DPS", rank = { tier = 2, primary = 5.0, secondary = 10 },
          buyout = SECRET_SENTINEL, bid = 50000 },
      },
    }
  end
  PL._dirty = true
  local sboPlan = PL.BuildPlan()
  AU.GetLastSnapshot = origGetSnap
  local sboRow = sboPlan.upgrades[1]
  check(sboRow ~= nil and sboRow.bidOnly == false
    and type(sboRow.effortText) == "string" and sboRow.effortText:find("bid ", 1, true) == nil,
    "B4-49: secret buyout is not mislabeled as bid-only (got " .. tostring(sboRow and sboRow.effortText) .. ")")

  -- Dual-wieldable INVTYPE_WEAPON allows 2 distinct 1H weapons in Top-3
  AU._setLastSnapshotForTest({
    scannedAt = mockTime - 30,
    judgeEpoch = 10,
    specKey = "ret",
    level = 60,
    upgrades = {
      { itemID = 391, link = makeLink(391), name = "Swift Blade A", equipLoc = "INVTYPE_WEAPON",
        verdict = "UPGRADE", reason = "+5.0% DPS", rank = { tier = 2, primary = 5.0, secondary = 10 }, buyout = 50000 },
      { itemID = 392, link = makeLink(392), name = "Swift Blade B", equipLoc = "INVTYPE_WEAPON",
        verdict = "UPGRADE", reason = "+4.0% DPS", rank = { tier = 2, primary = 4.0, secondary = 8 }, buyout = 40000 },
    },
  })
  local dwPlan = PL.BuildPlan({ maxRows = 3 })
  check(#dwPlan.upgrades == 2 and dwPlan.rows[1].itemID == 391 and dwPlan.rows[2].itemID == 392,
    "B4-49: two INVTYPE_WEAPON upgrades both fit in Top-3 (cap 2)")

  -- BuildPlan returns a copy of the cached plan out of combat when not dirty and maxRows matches
  local cachedSame = PL.BuildPlan({ maxRows = 3 })
  check(cachedSame ~= dwPlan and #cachedSame.rows == #dwPlan.rows
    and cachedSame.rows[1].itemID == dwPlan.rows[1].itemID,
    "B4-49/H-15: BuildPlan returns a copy of cached plan when not _dirty and maxRows matches")
  cachedSame.rows[1].itemID = 999999
  cachedSame.rows[99] = { itemID = 888888 }
  local cachedAgain = PL.BuildPlan({ maxRows = 3 })
  check(#cachedAgain.rows == #dwPlan.rows and cachedAgain.rows[1].itemID == 391,
    "H-15: mutating returned cached plan cannot corrupt cache")
  local differentMax = PL.BuildPlan({ maxRows = 1 })
  check(#differentMax.rows == 1, "B4-49: BuildPlan rebuilds when maxRows changes")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 8. Extensible Route Registry, Slash, ProbeLine & Event Dirty Flag
-- ═══════════════════════════════════════════════════════════════════════════════
do
  mockVerdicts = {}
  AU.ClearLastSnapshot()
  C_QuestLog.GetNumQuestLogEntries = function() return 0 end

  PL._dirty = false
  PL.RegisterRoute("custom", function()
    return {
      candidates = {
        {
          route = "craft_now",
          action = "forager",
          isImmediate = true,
          effortText = "CRAFT \194\183 Now",
          itemID = 901,
          link = "|cff1eff00|Hitem:901::::::::60:::::|h[Custom Crafted Helm]|h|r",
          name = "Custom Crafted Helm",
          equipLoc = "INVTYPE_HEAD",
          slotIds = { 1 },
          slotLabel = "Head",
          verdict = "UPGRADE",
          reason = "+8.5% DPS",
          rank = { tier = 2, primary = 8.5, secondary = 12 },
          gainText = "Head \194\183 +8.5%",
        },
      },
      refused = {
        {
          link = "|cff1eff00|Hitem:902::::::::60:::::|h[Custom Unknown Trinket]|h|r",
          name = "Custom Unknown Trinket",
          itemID = 902,
          route = "craft",
          reason = "Unmodeled proc",
        },
      },
    }
  end)

  local plan = PL.BuildPlan()
  check(#plan.upgrades == 1 and plan.upgrades[1].itemID == 901,
    "8. RegisterRoute('custom') feeds candidate into ranking")
  check(#plan.refused == 1 and plan.refused[1].itemID == 902,
    "8. RegisterRoute('custom') feeds refused item into plan.refused")

  local probeLine = pkg.PlannerProbeLine()
  check(type(probeLine) == "string" and probeLine:find("planner: 1 upgrade", 1, true) ~= nil,
    "8. pkg.PlannerProbeLine formats summary: " .. tostring(probeLine))

  C.ClearChat()
  SlashCmdList.MIGHTIEPACK("plan status")
  local sawPlanLine = false
  for _, line in ipairs(C.chat) do
    if line:find("Custom Crafted Helm", 1, true) then sawPlanLine = true end
  end
  check(sawPlanLine, "8. /mp plan status prints top-3 row")

  -- Event marks _dirty without wiping _cachedPlan
  PL._dirty = false
  local ef = PL._eventFrame
  local eh = ef and ef.GetScript and ef:GetScript("OnEvent")
  check(type(eh) == "function", "8. WatchEvents armed Planner event frame")
  if type(eh) == "function" then
    pcall(eh, ef, "PLAYER_EQUIPMENT_CHANGED")
    check(PL._dirty == true and PL._cachedPlan ~= nil,
      "8. Event marks _dirty=true without clearing _cachedPlan")
  end

  PL.UnregisterRoute("custom")
  check(PL._dirty == true, "H-15: UnregisterRoute marks _dirty=true")
  plan = PL.BuildPlan()
  check(#plan.upgrades == 0, "8. UnregisterRoute('custom') removes custom provider")
end

print(("planner_spec: %d check(s), %d failed"):format(checks, failed))
if failed == 0 then
  print("planner_spec: ok")
else
  os.exit(1)
end
