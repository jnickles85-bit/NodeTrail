-- MightiePack / AuctionUpgrades — Core Engine.
--
-- Pure settings, slot mapping, Gear Radar weak-slot filtering, random-suffix
-- budgeting, AH search listing aggregation, Touchstone ranking/formatting,
-- spec-override cloning (never mutating ChestAdvisorDB), and single-link
-- evaluation strictly via ChestAdvisor._judgeQuestReward (upgrades only).
--
-- Guardrails (Forever / Midnight client):
--   1. ZERO DUPLICATED VERDICT MATH: every judgement delegates to
--      ChestAdvisor._judgeQuestReward.
--   2. UPGRADES ONLY: non-UPGRADE verdicts (TRADE_OFF, NOT_UPGRADE, BLOCKED,
--      UNKNOWN) return nil.
--   3. SECRET-VALUE & COMBAT SAFE: every client read is pcall'd and screened
--      through issecretvalue; fail-closed pkg.InCombat() guard; zero runtime
--      work before ADDON_LOADED.
--   4. SAVEDVARIABLES SAFETY: MightiePackDB.auctionUpgrades preserves corrupt
--      non-table values under MightiePackDB._corrupt.auctionUpgrades.

local addonName, pkg = ...

local AU = {}
pkg.AuctionUpgrades = AU

-- ── Scanner & click-through tuning constants ─────────────────────────────
AU.LEVEL_LOOKBACK = 10
AU.MAX_BROWSE_RESULTS = 2000
AU.MAX_BROWSE_PER_PASS = 1500
AU.BROWSE_TIMEOUT_SEC = 15
AU.ITEM_LOAD_TIMEOUT_SEC = 2.5
AU.QUERY_PACE_SEC = 0.15
AU.SEARCH_TIMEOUT_SEC = 3.0
AU.MAX_BUYOUT_CHECKS = 40
AU.MAX_SUFFIX_PER_SLOT = 3
AU.MAX_SUFFIX_QUERIES = 25
AU.MAX_LINKS_PER_KEY = 6
AU.PICKER_SELECT_DELAY_SEC = 0.1
AU.PICKER_TIMEOUT_SEC = 3.0
AU.SNAPSHOT_TTL_SEC = 4 * 3600

local handleSettingsChanged
local onOverrideSpecChanged

-- ── Safety & client helpers ───────────────────────────────────────────────
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function safeNum(v)
  return not safeIsSecret(v) and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local num = safeNum

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) == "function" then
    local ok, res = pcall(fn)
    if not ok or res then return true end
  end
  local uac = rawget(_G, "UnitAffectingCombat")
  if type(uac) == "function" then
    local ok, res = pcall(uac, "player")
    if not ok or res then return true end
  end
  return false
end

local function playerClass()
  local fn = rawget(_G, "UnitClass")
  if type(fn) ~= "function" then return nil end
  local ok, _, token = pcall(fn, "player")
  if ok and type(token) == "string" and not safeIsSecret(token) and token ~= "" then
    return token
  end
  return nil
end

local function nowSec()
  local tf = rawget(_G, "time")
  if type(tf) == "function" then
    local ok, t = pcall(tf)
    if ok and not safeIsSecret(t) and num(t) and t > 0 then
      return math.floor(t)
    end
  end
  local osTbl = rawget(_G, "os")
  if type(osTbl) == "table" and type(osTbl.time) == "function" then
    local ok, t = pcall(osTbl.time)
    if ok and not safeIsSecret(t) and num(t) and t > 0 then
      return math.floor(t)
    end
  end
  return 0
end

local function currentJudgeEpoch()
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and not safeIsSecret(ca) and num(ca._judgeEpoch) then
    return ca._judgeEpoch
  end
  return nil
end

local function currentPlayerLevel()
  local fn = rawget(_G, "UnitLevel")
  if type(fn) ~= "function" then return nil end
  local ok, lvl = pcall(fn, "player")
  if ok and not safeIsSecret(lvl) and num(lvl) and lvl > 0 then
    return math.floor(lvl)
  end
  return nil
end

local function currentSpecKey(specTable)
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and not safeIsSecret(ca) and type(ca.gearForKey) == "function" then
    local okK, key = pcall(ca.gearForKey)
    if okK and not safeIsSecret(key) and type(key) == "string" and key ~= "" then
      return key
    end
  end
  local spec = specTable
  if type(spec) ~= "table" and type(ca) == "table" and not safeIsSecret(ca)
    and type(ca.buildSpec) == "function" then
    local okS, s = pcall(ca.buildSpec)
    if okS and not safeIsSecret(s) and type(s) == "table" then
      spec = s
    end
  end
  if type(spec) == "table" and not safeIsSecret(spec) then
    for _, field in ipairs({ "spec", "weightsKey", "key", "name", "role" }) do
      local v = spec[field]
      if not safeIsSecret(v) and type(v) == "string" and v ~= "" then
        return v
      end
    end
  end
  return nil
end

local function itemIDOf(link)
  if type(link) ~= "string" or safeIsSecret(link) then return nil end
  local id = link:match("item:(%d+)")
  return id and tonumber(id) or nil
end

local function equipLocation(id)
  if not num(id) or safeIsSecret(id) then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, loc = pcall(ci.GetItemInfoInstant, id)
    if ok and type(loc) == "string" and not safeIsSecret(loc) and loc ~= "" then
      return loc
    end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, loc = pcall(fn, id)
    if ok and type(loc) == "string" and not safeIsSecret(loc) and loc ~= "" then
      return loc
    end
  end
  return nil
end

local function itemLevelOf(link)
  if safeIsSecret(link) or type(link) ~= "string" or link == "" then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetDetailedItemLevelInfo) == "function" then
    local ok, ilvl = pcall(ci.GetDetailedItemLevelInfo, link)
    if ok and not safeIsSecret(ilvl) and num(ilvl) and ilvl > 0 then
      return ilvl
    end
  end
  local detFn = rawget(_G, "GetDetailedItemLevelInfo")
  if type(detFn) == "function" then
    local ok, ilvl = pcall(detFn, link)
    if ok and not safeIsSecret(ilvl) and num(ilvl) and ilvl > 0 then
      return ilvl
    end
  end
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, _, _, _, ilvl = pcall(ci.GetItemInfo, link)
    if ok and not safeIsSecret(ilvl) and num(ilvl) and ilvl > 0 then
      return ilvl
    end
  end
  local infoFn = rawget(_G, "GetItemInfo")
  if type(infoFn) == "function" then
    local ok, _, _, _, ilvl = pcall(infoFn, link)
    if ok and not safeIsSecret(ilvl) and num(ilvl) and ilvl > 0 then
      return ilvl
    end
  end
  return nil
end

local function touchstoneModuleAllowed()
  if type(pkg.IsModuleEnabled) == "function" and not pkg.IsModuleEnabled("Touchstone") then
    return false
  end
  if type(pkg.IsModuleInert) == "function" and pkg.IsModuleInert("Touchstone") then
    return false
  end
  return true
end

local function touchstoneReady()
  if not touchstoneModuleAllowed() then return false end
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" then return false end
  if type(ca._judgeQuestReward) ~= "function" then return false end
  if type(ca.buildSpec) ~= "function" then return false end
  if type(ca._readWornLinks) ~= "function" then return false end
  return true
end

-- ── Settings (MightiePackDB.auctionUpgrades) ─────────────────────────────
local function featureSettings()
  if type(pkg.GetSettings) ~= "function" then return nil end
  local ok, s = pcall(pkg.GetSettings)
  if not ok or type(s) ~= "table" then return nil end
  if s.auctionUpgrades ~= nil and type(s.auctionUpgrades) ~= "table" then
    local bad = s.auctionUpgrades
    s.auctionUpgrades = {}
    if type(s._corrupt) == "table" then
      s._corrupt.auctionUpgrades = bad
    elseif s._corrupt == nil then
      s._corrupt = { auctionUpgrades = bad }
    else
      s._corrupt = { kept = s._corrupt, auctionUpgrades = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("MightiePackDB.auctionUpgrades was not a table; the old value was kept under "
        .. "MightiePackDB._corrupt.auctionUpgrades and the setting was reset.")
    end
  end
  if type(s.auctionUpgrades) ~= "table" then s.auctionUpgrades = {} end
  local cfg = s.auctionUpgrades
  if cfg.enabled == nil then cfg.enabled = true end
  if cfg.autoOpen == nil then cfg.autoOpen = true end
  if cfg.scope ~= "all" and cfg.scope ~= "weak" then cfg.scope = "all" end
  if cfg.includeRandom == nil then cfg.includeRandom = true end
  if type(cfg.dock) ~= "table" then
    cfg.dock = { x = 4, y = 0 }
  else
    if not num(cfg.dock.x) then cfg.dock.x = 4 end
    if not num(cfg.dock.y) then cfg.dock.y = 0 end
  end
  return cfg
end

function AU.Enabled()
  local s = featureSettings()
  if type(s) == "table" then return s.enabled and true or false end
  return true
end

function AU.SetEnabled(on)
  on = on and true or false
  local s = featureSettings()
  if type(s) == "table" then s.enabled = on end
  if type(handleSettingsChanged) == "function" then
    handleSettingsChanged("enabled", on)
  end
  if type(AU._onSettingsChanged) == "function" and AU._onSettingsChanged ~= handleSettingsChanged then
    pcall(AU._onSettingsChanged, on)
  end
end

function AU.AutoOpen()
  local s = featureSettings()
  if type(s) == "table" then return s.autoOpen and true or false end
  return true
end

function AU.SetAutoOpen(on)
  on = on and true or false
  local s = featureSettings()
  if type(s) == "table" then s.autoOpen = on end
end

function AU.Scope()
  local s = featureSettings()
  if type(s) == "table" and (s.scope == "all" or s.scope == "weak") then
    return s.scope
  end
  return "all"
end

function AU.SetScope(scope)
  if scope ~= "all" and scope ~= "weak" then return end
  local s = featureSettings()
  if type(s) == "table" then s.scope = scope end
  if type(handleSettingsChanged) == "function" then
    handleSettingsChanged("scope", scope)
  end
  if type(AU._onSettingsChanged) == "function" and AU._onSettingsChanged ~= handleSettingsChanged then
    pcall(AU._onSettingsChanged, "scope", scope)
  end
end

function AU.IncludeRandom()
  local s = featureSettings()
  if type(s) == "table" then return s.includeRandom and true or false end
  return true
end

function AU.SetIncludeRandom(on)
  on = on and true or false
  local s = featureSettings()
  if type(s) == "table" then s.includeRandom = on end
  if type(handleSettingsChanged) == "function" then
    handleSettingsChanged("includeRandom", on)
  end
  if type(AU._onSettingsChanged) == "function" and AU._onSettingsChanged ~= handleSettingsChanged then
    pcall(AU._onSettingsChanged, "includeRandom", on)
  end
end

function AU.GetDock()
  local s = featureSettings()
  if type(s) == "table" and type(s.dock) == "table" then
    return {
      x = num(s.dock.x) and s.dock.x or 4,
      y = num(s.dock.y) and s.dock.y or 0,
    }
  end
  return { x = 4, y = 0 }
end

function AU.SetDock(x, y)
  if not num(x) or not num(y) then return end
  local s = featureSettings()
  if type(s) == "table" then
    s.dock = { x = x, y = y }
  end
end

-- ── Slot mapping & pure filtering ─────────────────────────────────────────
local EQUIP_LOC_SLOTS = {
  INVTYPE_HEAD           = { 1 },
  INVTYPE_NECK           = { 2 },
  INVTYPE_SHOULDER       = { 3 },
  INVTYPE_CLOAK          = { 15 },
  INVTYPE_CHEST          = { 5 },
  INVTYPE_ROBE           = { 5 },
  INVTYPE_WRIST          = { 9 },
  INVTYPE_HAND           = { 10 },
  INVTYPE_WAIST          = { 6 },
  INVTYPE_LEGS           = { 7 },
  INVTYPE_FEET           = { 8 },
  INVTYPE_FINGER         = { 11, 12 },
  INVTYPE_TRINKET        = { 13, 14 },
  INVTYPE_WEAPON         = { 16, 17 },
  INVTYPE_2HWEAPON       = { 16 },
  INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_SHIELD         = { 17 },
  INVTYPE_HOLDABLE       = { 17 },
  INVTYPE_WEAPONOFFHAND  = { 17 },
  INVTYPE_RANGED         = { 18 },
  INVTYPE_RANGEDRIGHT    = { 18 },
  INVTYPE_THROWN         = { 18 },
  INVTYPE_RELIC          = { 18 },
}

local EQUIP_LOC_LABELS = {
  INVTYPE_HEAD           = "Head",
  INVTYPE_NECK           = "Neck",
  INVTYPE_SHOULDER       = "Shoulder",
  INVTYPE_CLOAK          = "Back",
  INVTYPE_CHEST          = "Chest",
  INVTYPE_ROBE           = "Chest",
  INVTYPE_WRIST          = "Wrist",
  INVTYPE_HAND           = "Hands",
  INVTYPE_WAIST          = "Waist",
  INVTYPE_LEGS           = "Legs",
  INVTYPE_FEET           = "Feet",
  INVTYPE_FINGER         = "Finger",
  INVTYPE_TRINKET        = "Trinket",
  INVTYPE_WEAPON         = "One-Hand",
  INVTYPE_2HWEAPON       = "Two-Hand",
  INVTYPE_WEAPONMAINHAND = "Main Hand",
  INVTYPE_SHIELD         = "Shield",
  INVTYPE_HOLDABLE       = "Off-Hand",
  INVTYPE_WEAPONOFFHAND  = "Off-Hand",
  INVTYPE_RANGED         = "Ranged",
  INVTYPE_RANGEDRIGHT    = "Ranged",
  INVTYPE_THROWN         = "Thrown",
  INVTYPE_RELIC          = "Relic",
}

local WEAK_FLAGS = {
  empty = true,
  wrong_armor = true,
  outleveled = true,
}

function AU.EquipLocToSlots(equipLoc)
  if type(equipLoc) ~= "string" or safeIsSecret(equipLoc) then return nil end
  local mapped = EQUIP_LOC_SLOTS[equipLoc]
  if type(mapped) ~= "table" then return nil end
  local out = {}
  for i = 1, #mapped do
    out[i] = mapped[i]
  end
  return out
end

function AU.SlotLabelForLoc(equipLoc)
  if type(equipLoc) ~= "string" or safeIsSecret(equipLoc) then return "Gear" end
  return EQUIP_LOC_LABELS[equipLoc] or "Gear"
end

function AU.IsCombatEquipLoc(equipLoc)
  return AU.EquipLocToSlots(equipLoc) ~= nil
end

function AU.WeakSlotSet(auditReport)
  local weak = {}
  if type(auditReport) ~= "table" or type(auditReport.slots) ~= "table" then
    return weak
  end
  for _, row in ipairs(auditReport.slots) do
    if type(row) == "table" and num(row.slotId) and type(row.flags) == "table" then
      for _, flag in ipairs(row.flags) do
        if WEAK_FLAGS[flag] then
          weak[row.slotId] = true
          break
        end
      end
    end
  end
  return weak
end

function AU.MatchesScope(equipLoc, scope, weakSet)
  if scope ~= "weak" then return true end
  if type(weakSet) ~= "table" then return false end
  local slots = AU.EquipLocToSlots(equipLoc)
  if type(slots) ~= "table" then return false end
  for _, slotId in ipairs(slots) do
    if weakSet[slotId] then return true end
  end
  return false
end

-- ── Ranking & formatting ──────────────────────────────────────────────────
local function parseSignedPct(reason)
  if type(reason) ~= "string" or safeIsSecret(reason) then return nil end
  local sign, digits = reason:match("([%+%-])(%d+%.?%d*)%%")
  if sign and digits then
    local val = tonumber(sign .. digits)
    if num(val) then return val end
  end
  return nil
end

local function extractModelPct(reason, qrow)
  local pct = parseSignedPct(reason)
  if pct ~= nil then return pct end
  if type(qrow) == "table" and not safeIsSecret(qrow)
    and type(qrow.arbitration) == "table" and not safeIsSecret(qrow.arbitration) then
    local arb = qrow.arbitration
    if num(arb.marginPercent) then return arb.marginPercent end
    if num(arb.pct) then return arb.pct end
    if num(arb.margin) then return arb.margin * 100 end
  end
  return nil
end

function AU.ExtractRank(verdict, reason, qrow, candIlvl, wornIlvl)
  local secondary = (num(candIlvl) and candIlvl or 0) - (num(wornIlvl) and wornIlvl or 0)
  local pct = extractModelPct(reason, qrow)
  if num(pct) then
    return { tier = 2, primary = pct, secondary = secondary }
  end
  if type(qrow) == "table" and not safeIsSecret(qrow) and num(qrow.weighted) and qrow.weighted > 0 then
    return { tier = 1, primary = qrow.weighted, secondary = secondary }
  end
  return { tier = 0, primary = secondary, secondary = secondary }
end

function AU.CompareUpgradeRows(a, b)
  if rawequal(a, b) then return false end
  local ra = type(a) == "table" and not safeIsSecret(a) and type(a.rank) == "table" and a.rank or nil
  local rb = type(b) == "table" and not safeIsSecret(b) and type(b.rank) == "table" and b.rank or nil
  local ta = (ra and num(ra.tier)) and ra.tier or 0
  local tb = (rb and num(rb.tier)) and rb.tier or 0
  if ta ~= tb then return ta > tb end

  local pa = (ra and num(ra.primary)) and ra.primary or 0
  local pb = (rb and num(rb.primary)) and rb.primary or 0
  if pa ~= pb then return pa > pb end

  local sa = (ra and num(ra.secondary)) and ra.secondary or 0
  local sb = (rb and num(rb.secondary)) and rb.secondary or 0
  if sa ~= sb then return sa > sb end

  local priceA = (type(a) == "table" and not safeIsSecret(a) and num(a.buyout) and a.buyout > 0 and a.buyout)
    or (type(a) == "table" and not safeIsSecret(a) and num(a.price) and a.price > 0 and a.price)
    or math.huge
  local priceB = (type(b) == "table" and not safeIsSecret(b) and num(b.buyout) and b.buyout > 0 and b.buyout)
    or (type(b) == "table" and not safeIsSecret(b) and num(b.price) and b.price > 0 and b.price)
    or math.huge
  if priceA ~= priceB then return priceA < priceB end

  local idA = (type(a) == "table" and not safeIsSecret(a) and num(a.itemID)) and a.itemID or math.huge
  local idB = (type(b) == "table" and not safeIsSecret(b) and num(b.itemID)) and b.itemID or math.huge
  if idA ~= idB then return idA < idB end

  local nameA = (type(a) == "table" and not safeIsSecret(a) and not safeIsSecret(a.name) and type(a.name) == "string")
    and a.name or ""
  local nameB = (type(b) == "table" and not safeIsSecret(b) and not safeIsSecret(b.name) and type(b.name) == "string")
    and b.name or ""
  if nameA ~= nameB then return nameA < nameB end

  local linkA = (type(a) == "table" and not safeIsSecret(a) and not safeIsSecret(a.link) and type(a.link) == "string")
    and a.link or ""
  local linkB = (type(b) == "table" and not safeIsSecret(b) and not safeIsSecret(b.link) and type(b.link) == "string")
    and b.link or ""
  return linkA < linkB
end

function AU.FormatGainText(slotLabel, reason, qrow)
  local DOT = "\194\183"
  local safeReason = (not safeIsSecret(reason) and type(reason) == "string") and reason or nil
  local safeQrow = (not safeIsSecret(qrow) and type(qrow) == "table") and qrow or nil
  local detail
  local pct = extractModelPct(safeReason, safeQrow)
  if num(pct) then
    local pctText = string.format("%+.1f%%", pct)
    local arb = (safeQrow and not safeIsSecret(safeQrow.arbitration) and type(safeQrow.arbitration) == "table")
      and safeQrow.arbitration or nil
    local model = (arb and not safeIsSecret(arb.model) and type(arb.model) == "string") and arb.model or nil
    if model and model ~= "" then
      detail = pctText .. " (" .. model .. ")"
    else
      detail = pctText
    end
  elseif safeQrow and num(safeQrow.weighted) and safeQrow.weighted > 0 then
    detail = string.format("Upgrade (+%.1f)", safeQrow.weighted)
  else
    detail = "Upgrade"
  end

  if not safeIsSecret(slotLabel) and type(slotLabel) == "string" and slotLabel ~= "" then
    return slotLabel .. " " .. DOT .. " " .. detail
  end
  return detail
end

-- ── Suffix budgeting & AH search listing aggregation ──────────────────────
function AU.SelectSuffixBudget(suffixList, wornIlvlBySlot, weakSet, maxPerSlot, maxTotal)
  if type(suffixList) ~= "table" then return {} end
  local perSlotCap = (num(maxPerSlot) and maxPerSlot >= 0) and math.floor(maxPerSlot) or 3
  local totalCap = (num(maxTotal) and maxTotal >= 0) and math.floor(maxTotal) or 25
  if perSlotCap == 0 or totalCap == 0 then return {} end

  local buckets = {}
  local bucketOrder = {}

  for idx, entry in ipairs(suffixList) do
    if type(entry) == "table" then
      local key = type(entry.itemKey) == "table" and entry.itemKey or nil
      local itemID = (num(entry.itemID) and entry.itemID)
        or (key and num(key.itemID) and key.itemID) or 0
      local itemLevel = (num(entry.itemLevel) and entry.itemLevel)
        or (key and num(key.itemLevel) and key.itemLevel) or 0
      local equipLoc = (not safeIsSecret(entry.equipLoc) and type(entry.equipLoc) == "string"
        and entry.equipLoc ~= "" and entry.equipLoc) or equipLocation(itemID)
      local slots = AU.EquipLocToSlots(equipLoc)
      if type(slots) == "table" and #slots > 0 then
        local skip = false
        if itemLevel > 0 and type(wornIlvlBySlot) == "table" then
          local allHaveWorn = true
          local anyWeak = false
          local minWorn = math.huge
          for _, slotId in ipairs(slots) do
            if type(weakSet) == "table" and weakSet[slotId] then
              anyWeak = true
            end
            local worn = wornIlvlBySlot[slotId]
            if num(worn) and worn > 0 then
              if worn < minWorn then minWorn = worn end
            else
              allHaveWorn = false
            end
          end
          if allHaveWorn and not anyWeak and itemLevel < (minWorn - 12) then
            skip = true
          end
        end

        if not skip then
          local bucketId = slots[1]
          if not buckets[bucketId] then
            buckets[bucketId] = {}
            bucketOrder[#bucketOrder + 1] = bucketId
          end
          local price = (num(entry.minPrice) and entry.minPrice > 0) and entry.minPrice or math.huge
          local list = buckets[bucketId]
          list[#list + 1] = {
            raw = entry,
            ilvl = itemLevel,
            price = price,
            id = itemID,
            idx = idx,
          }
        end
      end
    end
  end

  table.sort(bucketOrder)
  for _, bucketId in ipairs(bucketOrder) do
    local list = buckets[bucketId]
    table.sort(list, function(a, b)
      if a.ilvl ~= b.ilvl then return a.ilvl > b.ilvl end
      if a.price ~= b.price then return a.price < b.price end
      if a.id ~= b.id then return a.id < b.id end
      return a.idx < b.idx
    end)
    while #list > perSlotCap do
      list[#list] = nil
    end
  end

  local out = {}
  for round = 1, perSlotCap do
    for _, bucketId in ipairs(bucketOrder) do
      local rec = buckets[bucketId][round]
      if rec ~= nil then
        out[#out + 1] = rec.raw
        if #out >= totalCap then return out end
      end
    end
  end
  return out
end

function AU.AggregateSearchListings(rows, maxLinks)
  if type(rows) ~= "table" then return {} end
  local cap = (num(maxLinks) and maxLinks >= 0) and math.floor(maxLinks) or 6
  if cap == 0 then return {} end

  local byLink = {}
  local out = {}
  local distinct = 0

  for _, row in ipairs(rows) do
    if type(row) == "table" then
      local link = row.itemLink
      if not safeIsSecret(link) and type(link) == "string" and link ~= "" then
        local group = byLink[link]
        if group == nil then
          if distinct < cap then
            distinct = distinct + 1
            group = { link = link, buyout = nil, bid = nil, qty = 0 }
            byLink[link] = group
            out[#out + 1] = group
          end
        end
        if group ~= nil then
          local bo = row.buyoutAmount
          if not safeIsSecret(bo) and num(bo) and bo > 0 then
            if group.buyout == nil or bo < group.buyout then
              group.buyout = bo
            end
          end
          local bidVal = nil
          if not safeIsSecret(row.bidAmount) and num(row.bidAmount) and row.bidAmount > 0 then
            bidVal = row.bidAmount
          elseif not safeIsSecret(row.minBid) and num(row.minBid) and row.minBid > 0 then
            bidVal = row.minBid
          end
          if bidVal ~= nil and (group.bid == nil or bidVal < group.bid) then
            group.bid = bidVal
          end
          local q = row.quantity
          if not safeIsSecret(q) and num(q) and q > 0 then
            group.qty = group.qty + q
          end
        end
      end
    end
  end

  table.sort(out, function(a, b)
    local pa = a.buyout or a.bid or math.huge
    local pb = b.buyout or b.bid or math.huge
    if pa ~= pb then return pa < pb end
    return a.link < b.link
  end)
  return out
end

-- ── Spec selection, cloning & evaluation ──────────────────────────────────
AU._overrideSpecKey = nil

function AU.SpecsForPlayer()
  local cls = playerClass()
  local ca = rawget(_G, "ChestAdvisor")
  if type(cls) ~= "string" or type(ca) ~= "table" or type(ca.specsFor) ~= "function" then
    return {}
  end
  local ok, list = pcall(ca.specsFor, cls)
  if ok and type(list) == "table" then return list end
  return {}
end

local function findSpecEntry(key)
  if safeIsSecret(key) or type(key) ~= "string" or key == "" then return nil end
  for _, entry in ipairs(AU.SpecsForPlayer()) do
    if type(entry) == "table" and entry.key == key then
      return entry
    end
  end
  local ca = rawget(_G, "ChestAdvisor")
  local cls = playerClass()
  if type(cls) == "string" and type(ca) == "table" and type(ca.lookupSpec) == "function" then
    local ok, entry = pcall(ca.lookupSpec, cls, key)
    if ok and type(entry) == "table" then return entry end
  end
  return nil
end

function AU.GetOverrideSpec()
  return AU._overrideSpecKey
end

function AU.SetOverrideSpec(keyOrNil)
  if safeIsSecret(keyOrNil) then
    return false
  end
  if keyOrNil == nil or keyOrNil == "" then
    AU._overrideSpecKey = nil
    if type(onOverrideSpecChanged) == "function" then
      onOverrideSpecChanged()
    end
    return true
  end
  if type(keyOrNil) ~= "string" then
    return false
  end
  local entry = findSpecEntry(keyOrNil)
  if type(entry) ~= "table" then
    return false
  end
  AU._overrideSpecKey = entry.key or keyOrNil
  if type(onOverrideSpecChanged) == "function" then
    onOverrideSpecChanged()
  end
  return true
end

function AU.ActiveSpecLabel()
  if AU._overrideSpecKey ~= nil then
    local entry = findSpecEntry(AU._overrideSpecKey)
    if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
      return entry.name
    end
  end
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) == "table" and type(ca.buildSpec) == "function" then
    local ok, spec = pcall(ca.buildSpec)
    if ok and type(spec) == "table" and type(spec.name) == "string" and spec.name ~= "" then
      return spec.name
    end
  end
  return "Follow Touchstone"
end

-- Local clone fallback matching pkg.OffSpec.BuildSpec (OffSpec/Core.lua:259-292).
local function buildOverrideSpecLocal(mainSpec, entry)
  if type(mainSpec) ~= "table" or type(entry) ~= "table" then return nil end
  local out = {}
  for k, v in pairs(mainSpec) do out[k] = v end
  out.weightsKey = entry.weightsKey or entry.key
  out.role = entry.orderWord or mainSpec.role
  out.clientRole = entry.role or mainSpec.clientRole
  out.name = entry.name
  out.profileLabel = entry.name
  out.profileSource = "auction_override"
  out.specSource = "auction_override"
  out.specName = entry.name
  out.talentTree = nil
  out.recordedRole = (out.clientRole == "HEALER" and (out.role == "spell" or out.role == "healer")) and "spell" or nil
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.classRoleOrder) == "function" then
    local okOrd, ord = pcall(V.classRoleOrder, out.class, out.role)
    out.order = (okOrd and type(ord) == "table") and ord or nil
  end
  return out
end

local function cloneEvalSpec(mainSpec, entry)
  local os = pkg.OffSpec
  if type(os) == "table" and type(os.BuildSpec) == "function" then
    local ok, spec = pcall(os.BuildSpec, mainSpec, entry)
    if ok and type(spec) == "table" then return spec end
  end
  return buildOverrideSpecLocal(mainSpec, entry)
end

function AU.BuildEvalContext(overrideKey)
  if inCombat() or not touchstoneReady() then return nil end
  local ca = rawget(_G, "ChestAdvisor")

  local okMain, mainSpec = pcall(ca.buildSpec)
  if not okMain or type(mainSpec) ~= "table" then return nil end

  local okWorn, wornLinks = pcall(ca._readWornLinks)
  if not okWorn or type(wornLinks) ~= "table" then wornLinks = {} end

  local mainHandLoc, wornOffLoc = nil, nil
  if type(wornLinks[16]) == "string" and not safeIsSecret(wornLinks[16]) then
    mainHandLoc = equipLocation(itemIDOf(wornLinks[16]))
  end
  if type(wornLinks[17]) == "string" and not safeIsSecret(wornLinks[17]) then
    wornOffLoc = equipLocation(itemIDOf(wornLinks[17]))
  end

  local wornIlvlBySlot = {}
  for slotId, wLink in pairs(wornLinks) do
    if num(slotId) and type(wLink) == "string" and not safeIsSecret(wLink) and wLink ~= "" then
      local ilvl = itemLevelOf(wLink)
      if num(ilvl) and ilvl > 0 then
        wornIlvlBySlot[slotId] = ilvl
      end
    end
  end

  local baseOffHand = nil
  if type(ca.readOffHandSpec) == "function" then
    local okOff, off = pcall(ca.readOffHandSpec)
    if okOff and type(off) == "table" then baseOffHand = off end
  end

  local evalSpec = mainSpec
  local offHandSpec = baseOffHand
  local specName = (type(mainSpec.name) == "string" and mainSpec.name ~= "")
    and mainSpec.name or "Follow Touchstone"
  local isOverride = false

  if safeIsSecret(overrideKey) then return nil end
  if overrideKey ~= nil then
    if type(overrideKey) ~= "string" or overrideKey == "" then
      return nil
    end
    local cls = (type(mainSpec.class) == "string" and mainSpec.class ~= "") and mainSpec.class or playerClass()
    local entry = nil
    if type(cls) == "string" and type(ca.lookupSpec) == "function" then
      local okEntry, res = pcall(ca.lookupSpec, cls, overrideKey)
      if okEntry and type(res) == "table" then entry = res end
    end
    if entry == nil then
      entry = findSpecEntry(overrideKey)
    end
    if type(entry) ~= "table" then return nil end

    evalSpec = cloneEvalSpec(mainSpec, entry)
    if type(evalSpec) ~= "table" then return nil end

    offHandSpec = {
      class = evalSpec.class or mainSpec.class or (baseOffHand and baseOffHand.class or nil),
      role = entry.role or evalSpec.clientRole,
      name = entry.name or evalSpec.name,
      weightsKey = entry.weightsKey or entry.key or evalSpec.weightsKey,
      level = evalSpec.level or mainSpec.level,
      classDisplay = evalSpec.classDisplay or mainSpec.classDisplay
        or (baseOffHand and baseOffHand.classDisplay or nil),
    }
    specName = (type(entry.name) == "string" and entry.name ~= "") and entry.name or overrideKey
    isOverride = true
  end

  local specKey = overrideKey or currentSpecKey(evalSpec) or specName

  return {
    spec = evalSpec,
    specKey = specKey,
    specName = specName,
    isOverride = isOverride,
    wornLinks = wornLinks,
    offHandSpec = offHandSpec,
    mainHandLoc = mainHandLoc,
    wornOffLoc = wornOffLoc,
    wornIlvlBySlot = wornIlvlBySlot,
  }
end

local function wornIlvlForEval(equipLoc, qrow, ctx)
  if type(qrow) == "table" and type(qrow.wornLink) == "string" and not safeIsSecret(qrow.wornLink) then
    local ilvl = itemLevelOf(qrow.wornLink)
    if num(ilvl) and ilvl > 0 then return ilvl end
  end
  local wornBySlot = type(ctx) == "table" and ctx.wornIlvlBySlot or nil
  local slots = AU.EquipLocToSlots(equipLoc)
  if type(wornBySlot) ~= "table" or type(slots) ~= "table" then return 0 end
  local minIlvl = nil
  for _, slotId in ipairs(slots) do
    local w = wornBySlot[slotId]
    local val = (num(w) and w > 0) and w or 0
    if minIlvl == nil or val < minIlvl then
      minIlvl = val
    end
  end
  return minIlvl or 0
end

function AU.EvaluateItemLink(link, itemID, equipLoc, ctx)
  if inCombat() then return nil end
  if not touchstoneModuleAllowed() then return nil end
  if type(ctx) ~= "table" or type(ctx.spec) ~= "table" then return nil end
  if safeIsSecret(link) or type(link) ~= "string" or link == "" then return nil end

  local id
  if itemID ~= nil then
    if safeIsSecret(itemID) or not num(itemID) or itemID <= 0 then return nil end
    id = itemID
  else
    id = itemIDOf(link)
    if safeIsSecret(id) or not num(id) or id <= 0 then return nil end
  end

  local loc = nil
  if equipLoc ~= nil then
    if safeIsSecret(equipLoc) or type(equipLoc) ~= "string" then return nil end
    if equipLoc ~= "" then
      loc = equipLoc
    end
  end
  if loc == nil then
    loc = equipLocation(id)
  end
  if type(loc) ~= "string" or safeIsSecret(loc) or not AU.IsCombatEquipLoc(loc) then
    return nil
  end

  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" or type(ca._judgeQuestReward) ~= "function" then
    return nil
  end

  local ok, verdict, reason, qrow = pcall(
    ca._judgeQuestReward,
    link,
    loc,
    id,
    ctx.spec,
    ctx.wornLinks or {},
    ctx.offHandSpec,
    ctx.mainHandLoc,
    ctx.wornOffLoc
  )
  if not ok or safeIsSecret(verdict) or verdict ~= "UPGRADE" then
    return nil
  end

  if safeIsSecret(reason) or type(reason) ~= "string" then
    reason = ""
  end
  if safeIsSecret(qrow) or type(qrow) ~= "table" then
    qrow = nil
  end

  local candIlvl = itemLevelOf(link) or 0
  local wornIlvl = wornIlvlForEval(loc, qrow, ctx)
  local slotLabel = AU.SlotLabelForLoc(loc)
  local rank = AU.ExtractRank(verdict, reason, qrow, candIlvl, wornIlvl)
  local gainText = AU.FormatGainText(slotLabel, reason, qrow)
  local slot = (qrow and not safeIsSecret(qrow.equipSlot) and num(qrow.equipSlot)) and qrow.equipSlot or nil
  if slot == nil then
    local slots = AU.EquipLocToSlots(loc)
    if type(slots) == "table" and num(slots[1]) then
      slot = slots[1]
    end
  end

  return {
    link = link,
    itemID = id,
    equipLoc = loc,
    slot = slot,
    slotLabel = slotLabel,
    verdict = "UPGRADE",
    reason = reason,
    qrow = qrow,
    rank = rank,
    gainText = gainText,
    specName = ctx.specName,
    isOverride = ctx.isOverride == true,
  }
end

-- ── Two-Stage Live AH Scanner State Machine & Click-Through ──────────────
local listeners = {}
local scanGen = 0
local pickerGen = 0
local waitingThrottle = nil
local scanFrame = nil
local pickerFrame = nil
local runtimeFrame = nil

local addonLoaded = false
AU._runtime = false
AU._deferredShow = false

local scan = {
  phase = "idle",
  gen = 0,
  ctx = nil,
  weakSet = nil,
  browseResults = {},
  browseSeen = {},
  browsePasses = {},
  browsePassIdx = 0,
  browseMinLevel = 1,
  browseMaxLevel = 60,
  passCount = 0,
  passWaitingSend = false,
  browseHadFailure = false,
  browseHadTimeout = false,
  fixedPool = {},
  suffixPool = {},
  upgrades = {},
  upgradesByKey = {},
  detailQueue = {},
  activeDetail = nil,
  pendingLoadIds = nil,
  morePending = false,
  moreSeq = 0,
  checked = 0,
  total = 0,
  error = nil,
}

local lastCache = {
  browse = {},
  byKey = {},
  resolvedSuffix = {},
  priceByKey = {},
}

local lastSnapshot = nil

local function cloneTableShallow(tbl)
  if type(tbl) ~= "table" or safeIsSecret(tbl) then return nil end
  local copy = {}
  for k, v in pairs(tbl) do
    if not safeIsSecret(v) then
      copy[k] = v
    end
  end
  return copy
end

local function cloneUpgradeRow(row)
  if type(row) ~= "table" or safeIsSecret(row) then return nil end
  local copy = {
    itemID = (not safeIsSecret(row.itemID) and num(row.itemID)) and row.itemID or nil,
    link = (not safeIsSecret(row.link) and type(row.link) == "string") and row.link or nil,
    name = (not safeIsSecret(row.name) and type(row.name) == "string") and row.name or nil,
    icon = (not safeIsSecret(row.icon)) and row.icon or nil,
    equipLoc = (not safeIsSecret(row.equipLoc) and type(row.equipLoc) == "string") and row.equipLoc or nil,
    slot = (not safeIsSecret(row.slot) and num(row.slot)) and row.slot or nil,
    slotLabel = (not safeIsSecret(row.slotLabel) and type(row.slotLabel) == "string") and row.slotLabel or nil,
    verdict = (not safeIsSecret(row.verdict) and type(row.verdict) == "string") and row.verdict or nil,
    reason = (not safeIsSecret(row.reason) and type(row.reason) == "string") and row.reason or nil,
    gainText = (not safeIsSecret(row.gainText) and type(row.gainText) == "string") and row.gainText or nil,
    buyout = (not safeIsSecret(row.buyout) and num(row.buyout)) and row.buyout or nil,
    minBid = (not safeIsSecret(row.minBid) and num(row.minBid)) and row.minBid or nil,
    bid = (not safeIsSecret(row.bid) and num(row.bid)) and row.bid or nil,
    bidOnly = (not safeIsSecret(row.bidOnly) and type(row.bidOnly) == "boolean") and row.bidOnly or nil,
    price = (not safeIsSecret(row.price) and num(row.price)) and row.price or nil,
    qty = (not safeIsSecret(row.qty) and num(row.qty)) and row.qty or nil,
    keyStr = (not safeIsSecret(row.keyStr) and type(row.keyStr) == "string") and row.keyStr or nil,
    specName = (not safeIsSecret(row.specName) and type(row.specName) == "string") and row.specName or nil,
  }
  if type(row.rank) == "table" and not safeIsSecret(row.rank) then
    copy.rank = {
      tier = num(row.rank.tier) and row.rank.tier or 0,
      primary = num(row.rank.primary) and row.rank.primary or 0,
      secondary = num(row.rank.secondary) and row.rank.secondary or 0,
    }
  end
  if type(row.qrow) == "table" and not safeIsSecret(row.qrow) then
    local qcopy = cloneTableShallow(row.qrow)
    if type(qcopy) == "table" and type(row.qrow.arbitration) == "table"
      and not safeIsSecret(row.qrow.arbitration) then
      qcopy.arbitration = cloneTableShallow(row.qrow.arbitration)
    end
    copy.qrow = qcopy
  end
  if type(row.itemKey) == "table" and not safeIsSecret(row.itemKey) then
    copy.itemKey = cloneTableShallow(row.itemKey)
  end
  if copy.slot == nil and type(row.qrow) == "table" and not safeIsSecret(row.qrow)
    and not safeIsSecret(row.qrow.equipSlot) and num(row.qrow.equipSlot) then
    copy.slot = row.qrow.equipSlot
  end
  if copy.slot == nil and type(copy.equipLoc) == "string" then
    local slots = AU.EquipLocToSlots(copy.equipLoc)
    if type(slots) == "table" and num(slots[1]) then
      copy.slot = slots[1]
    end
  end
  return copy
end

local function cloneUpgradeList(list)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, row in ipairs(list) do
    local c = cloneUpgradeRow(row)
    if c ~= nil then
      out[#out + 1] = c
    end
  end
  return out
end

local function captureSnapshot()
  if type(scan.ctx) ~= "table" or scan.ctx.isOverride == true then return end
  local specKey = (type(scan.ctx.specKey) == "string" and scan.ctx.specKey ~= "" and scan.ctx.specKey)
    or currentSpecKey(scan.ctx.spec) or scan.ctx.specName
  lastSnapshot = {
    scannedAt = nowSec(),
    judgeEpoch = currentJudgeEpoch(),
    specKey = specKey,
    specName = scan.ctx.specName,
    level = currentPlayerLevel(),
    upgrades = cloneUpgradeList(scan.upgrades),
  }
  if type(pkg.Planner) == "table" then pkg.Planner._dirty = true end
end

function AU.ClearLastSnapshot()
  lastSnapshot = nil
  if type(pkg.Planner) == "table" then pkg.Planner._dirty = true end
end

function AU._setLastSnapshotForTest(snap)
  if snap == nil then
    lastSnapshot = nil
    if type(pkg.Planner) == "table" then pkg.Planner._dirty = true end
    return
  end
  if type(snap) ~= "table" then return end
  lastSnapshot = {
    scannedAt = num(snap.scannedAt) and snap.scannedAt or 0,
    judgeEpoch = num(snap.judgeEpoch) and snap.judgeEpoch or nil,
    specKey = (type(snap.specKey) == "string" and snap.specKey ~= "") and snap.specKey or nil,
    specName = (type(snap.specName) == "string" and snap.specName ~= "") and snap.specName or nil,
    level = num(snap.level) and snap.level or nil,
    upgrades = cloneUpgradeList(snap.upgrades),
  }
  if type(pkg.Planner) == "table" then pkg.Planner._dirty = true end
end

function AU.GetLastSnapshot()
  if lastSnapshot == nil then return nil, "none" end
  local now = nowSec()
  if now > 0 and num(lastSnapshot.scannedAt) and lastSnapshot.scannedAt > 0
    and (now - lastSnapshot.scannedAt) > AU.SNAPSHOT_TTL_SEC then
    return nil, "stale"
  end
  local liveEpoch = currentJudgeEpoch()
  if liveEpoch ~= nil and lastSnapshot.judgeEpoch ~= nil and liveEpoch ~= lastSnapshot.judgeEpoch then
    return nil, "epoch_changed"
  end
  if not inCombat() then
    local liveLevel = currentPlayerLevel()
    if liveLevel ~= nil and lastSnapshot.level ~= nil and liveLevel ~= lastSnapshot.level then
      return nil, "level_changed"
    end
    local liveSpecKey = currentSpecKey(nil)
    if liveSpecKey ~= nil and lastSnapshot.specKey ~= nil and liveSpecKey ~= lastSnapshot.specKey then
      return nil, "spec_changed"
    end
  end
  local ageSeconds = (now > 0 and num(lastSnapshot.scannedAt) and lastSnapshot.scannedAt > 0)
    and math.max(0, now - lastSnapshot.scannedAt) or 0
  return {
    scannedAt = lastSnapshot.scannedAt,
    ageSeconds = ageSeconds,
    judgeEpoch = lastSnapshot.judgeEpoch,
    specKey = lastSnapshot.specKey,
    specName = lastSnapshot.specName,
    level = lastSnapshot.level,
    upgrades = lastSnapshot.upgrades,
  }
end

local function clearLastCache()
  lastCache.browse = {}
  lastCache.byKey = {}
  lastCache.resolvedSuffix = {}
  lastCache.priceByKey = {}
end

local function hasCachedResults()
  return #lastCache.browse > 0 or next(lastCache.resolvedSuffix) ~= nil
end

local function auctionHouseApiReady()
  local cah = rawget(_G, "C_AuctionHouse")
  return type(cah) == "table" and type(cah.SendBrowseQuery) == "function"
end

local function auctionHouseShown()
  local ah = rawget(_G, "AuctionHouseFrame")
  if type(ah) ~= "table" or safeIsSecret(ah) then return false end
  if type(ah.IsShown) == "function" then
    local ok, shown = pcall(ah.IsShown, ah)
    return ok and not safeIsSecret(shown) and shown == true
  end
  return not safeIsSecret(ah.shown) and ah.shown == true
end

local function afterDelay(sec, fn)
  if type(fn) ~= "function" then return end
  local ct = rawget(_G, "C_Timer")
  if type(ct) == "table" and type(ct.After) == "function" then
    pcall(ct.After, sec, fn)
  elseif sec == 0 then
    pcall(fn)
  end
end

local function formatStatusText()
  local p = scan.phase
  if p == "error" then
    return scan.error or "Scan error."
  elseif p == "browse" then
    local pass = scan.browsePasses and scan.browsePasses[scan.browsePassIdx]
    if type(pass) == "table" and pass.kind == "uncommon" then
      return string.format("Browsing Auction House (greens, %d items)...", #scan.browseResults)
    end
    return string.format("Browsing AH (%d items)...", #scan.browseResults)
  elseif p == "load_fixed" then
    return string.format("Loading %d item(s)...", #scan.fixedPool)
  elseif p == "details" then
    return string.format("Found %d upgrade(s) \194\183 checking %d/%d",
      #scan.upgrades, scan.checked, scan.total)
  elseif p == "done" then
    if #scan.upgrades > 0 then
      return string.format("Found %d upgrade(s) \194\183 checked %d listings",
        #scan.upgrades, scan.checked)
    end
    return string.format("No upgrades found \194\183 checked %d listings", scan.checked)
  elseif p == "stopped" then
    return string.format("Stopped \194\183 %d upgrade(s) found", #scan.upgrades)
  end
  return "Ready to scan."
end

function AU.IsScanning()
  return scan.phase == "browse" or scan.phase == "load_fixed" or scan.phase == "details"
end

function AU.GetResults()
  return scan.upgrades
end

function AU.GetStatus()
  return {
    phase = scan.phase,
    text = formatStatusText(),
    found = #scan.upgrades,
    checked = scan.checked,
    total = scan.total,
    scanning = AU.IsScanning(),
    error = scan.error,
  }
end

local function notifyListeners()
  if #listeners == 0 then return end
  local status = AU.GetStatus()
  local results = scan.upgrades
  local snapshot = {}
  for i = 1, #listeners do
    snapshot[i] = listeners[i]
  end
  for _, fn in ipairs(snapshot) do
    pcall(fn, status, results)
  end
end

function AU.OnChange(fn)
  if type(fn) ~= "function" then return end
  for _, existing in ipairs(listeners) do
    if existing == fn then return end
  end
  listeners[#listeners + 1] = fn
end

-- ── Client item metadata & Gear Radar helpers ────────────────────────────
local function readWeakSlots()
  local gr = pkg.GearRadar
  if type(gr) ~= "table" or type(gr.Scan) ~= "function" then return {} end
  local ok, report = pcall(gr.Scan)
  if not ok or type(report) ~= "table" or safeIsSecret(report) then return {} end
  return AU.WeakSlotSet(report)
end

local function ownedItemCount(id)
  if not num(id) or id <= 0 then return 0 end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemCount) == "function" then
    local ok, cnt = pcall(ci.GetItemCount, id, false)
    if ok and num(cnt) then return cnt end
  end
  local fn = rawget(_G, "GetItemCount")
  if type(fn) == "function" then
    local ok, cnt = pcall(fn, id, false)
    if ok and num(cnt) then return cnt end
  end
  return 0
end

local function getItemKeyInfo(itemKey)
  if type(itemKey) ~= "table" or safeIsSecret(itemKey) then return nil, nil, nil end
  local cah = rawget(_G, "C_AuctionHouse")
  if type(cah) == "table" and type(cah.GetItemKeyInfo) == "function" then
    local ok, info = pcall(cah.GetItemKeyInfo, itemKey)
    if ok and type(info) == "table" and not safeIsSecret(info) then
      local nm = (not safeIsSecret(info.itemName) and type(info.itemName) == "string"
        and info.itemName ~= "") and info.itemName or nil
      local ql = (not safeIsSecret(info.quality) and num(info.quality)) and info.quality or nil
      local ic = (not safeIsSecret(info.iconFileID) and num(info.iconFileID)
        and info.iconFileID > 0) and info.iconFileID or nil
      return nm, ql, ic
    end
  end
  return nil, nil, nil
end

local function getItemInfoFields(idOrLink)
  if safeIsSecret(idOrLink) or idOrLink == nil then return nil, nil, nil, nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, name, link, quality, _, _, _, _, _, _, icon = pcall(ci.GetItemInfo, idOrLink)
    if ok then
      local nm = (not safeIsSecret(name) and type(name) == "string" and name ~= "") and name or nil
      local lnk = (not safeIsSecret(link) and type(link) == "string" and link ~= "") and link or nil
      local ql = (not safeIsSecret(quality) and num(quality)) and quality or nil
      local ic = (not safeIsSecret(icon) and (num(icon) or (type(icon) == "string" and icon ~= "")))
        and icon or nil
      if nm or lnk or ql or ic then return nm, lnk, ql, ic end
    end
  end
  local gii = rawget(_G, "GetItemInfo")
  if type(gii) == "function" then
    local ok, name, link, quality, _, _, _, _, _, _, icon = pcall(gii, idOrLink)
    if ok then
      local nm = (not safeIsSecret(name) and type(name) == "string" and name ~= "") and name or nil
      local lnk = (not safeIsSecret(link) and type(link) == "string" and link ~= "") and link or nil
      local ql = (not safeIsSecret(quality) and num(quality)) and quality or nil
      local ic = (not safeIsSecret(icon) and (num(icon) or (type(icon) == "string" and icon ~= "")))
        and icon or nil
      if nm or lnk or ql or ic then return nm, lnk, ql, ic end
    end
  end
  return nil, nil, nil, nil
end

local function getItemIcon(id)
  if not num(id) or id <= 0 then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemIconByID) == "function" then
    local ok, ic = pcall(ci.GetItemIconByID, id)
    if ok and not safeIsSecret(ic) and (num(ic) or (type(ic) == "string" and ic ~= "")) then
      return ic
    end
  end
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, _, ic = pcall(ci.GetItemInfoInstant, id)
    if ok and not safeIsSecret(ic) and (num(ic) or (type(ic) == "string" and ic ~= "")) then
      return ic
    end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, _, ic = pcall(fn, id)
    if ok and not safeIsSecret(ic) and (num(ic) or (type(ic) == "string" and ic ~= "")) then
      return ic
    end
  end
  local gic = rawget(_G, "GetItemIcon")
  if type(gic) == "function" then
    local ok, ic = pcall(gic, id)
    if ok and not safeIsSecret(ic) and (num(ic) or (type(ic) == "string" and ic ~= "")) then
      return ic
    end
  end
  return nil
end

local function linkItemName(link)
  if safeIsSecret(link) or type(link) ~= "string" then return nil end
  local bracket = link:match("%[(.-)%]")
  if type(bracket) == "string" and bracket ~= "" then return bracket end
  return nil
end

local function linkItemQuality(link)
  if safeIsSecret(link) or type(link) ~= "string" then return nil end
  local hex = link:match("^|c[fF][fF](%x%x%x%x%x%x)")
  if hex then
    local h = hex:lower()
    if h == "9d9d9d" then return 0 end
    if h == "ffffff" then return 1 end
    if h == "1eff00" then return 2 end
    if h == "0070dd" then return 3 end
    if h == "a335ee" then return 4 end
    if h == "ff8000" then return 5 end
  end
  return nil
end

local function resolveItemQuality(itemID, itemKey, link)
  local _, _, infoQual = getItemInfoFields(link or itemID)
  if infoQual == nil and link ~= nil and itemID ~= nil then
    _, _, infoQual = getItemInfoFields(itemID)
  end
  if infoQual ~= nil then return infoQual end
  local lq = linkItemQuality(link)
  if lq ~= nil then return lq end
  local _, keyQual = getItemKeyInfo(itemKey)
  if keyQual ~= nil then return keyQual end
  return nil
end

local function isItemCached(id)
  if not num(id) or id <= 0 then return false end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.IsItemDataCachedByID) == "function" then
    local ok, cached = pcall(ci.IsItemDataCachedByID, id)
    if ok and not safeIsSecret(cached) and cached == true then return true end
  end
  local nm = getItemInfoFields(id)
  return nm ~= nil
end

local function requestLoadItem(id)
  if not num(id) or id <= 0 then return end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.RequestLoadItemDataByID) == "function" then
    pcall(ci.RequestLoadItemDataByID, id)
    return
  end
  local fn = rawget(_G, "RequestLoadItemDataByID")
  if type(fn) == "function" then
    pcall(fn, id)
  end
end

local function readPlayerLevel()
  local fn = rawget(_G, "UnitLevel")
  if type(fn) == "function" then
    local ok, lvl = pcall(fn, "player")
    if ok and num(lvl) and lvl > 0 then
      local n = math.floor(lvl)
      if n < 1 then n = 1 end
      if n > 60 then n = 60 end
      return n
    end
  end
  return 60
end

local function priceSorts()
  local enumTbl = rawget(_G, "Enum")
  local sortOrder = 0
  if type(enumTbl) == "table" and not safeIsSecret(enumTbl)
    and type(enumTbl.AuctionHouseSortOrder) == "table"
    and not safeIsSecret(enumTbl.AuctionHouseSortOrder) then
    local p = enumTbl.AuctionHouseSortOrder.Price
    if num(p) then sortOrder = p end
  end
  return { { sortOrder = sortOrder, reverseSort = false } }
end

local function uncommonSorts()
  local enumTbl = rawget(_G, "Enum")
  if type(enumTbl) == "table" and not safeIsSecret(enumTbl)
    and type(enumTbl.AuctionHouseSortOrder) == "table"
    and not safeIsSecret(enumTbl.AuctionHouseSortOrder) then
    local lvl = enumTbl.AuctionHouseSortOrder.Level
    if num(lvl) then
      return { { sortOrder = lvl, reverseSort = true } }
    end
  end
  return priceSorts()
end

local function filterValues(filterNames)
  local filters = {}
  local enumTbl = rawget(_G, "Enum")
  if type(enumTbl) == "table" and not safeIsSecret(enumTbl)
    and type(enumTbl.AuctionHouseFilter) == "table"
    and not safeIsSecret(enumTbl.AuctionHouseFilter) then
    local ahf = enumTbl.AuctionHouseFilter
    for _, fname in ipairs(filterNames) do
      local val = ahf[fname]
      if val ~= nil and not safeIsSecret(val) then
        filters[#filters + 1] = val
      end
    end
  end
  return filters
end

local function itemClassFiltersList()
  local enumTbl = rawget(_G, "Enum")
  local armorClass, weaponClass = 4, 2
  if type(enumTbl) == "table" and not safeIsSecret(enumTbl)
    and type(enumTbl.ItemClass) == "table"
    and not safeIsSecret(enumTbl.ItemClass) then
    if num(enumTbl.ItemClass.Armor) then armorClass = enumTbl.ItemClass.Armor end
    if num(enumTbl.ItemClass.Weapon) then weaponClass = enumTbl.ItemClass.Weapon end
  end
  return {
    { classID = armorClass },
    { classID = weaponClass },
  }
end

local function hasUncommonFilter()
  local enumTbl = rawget(_G, "Enum")
  if type(enumTbl) ~= "table" or safeIsSecret(enumTbl) then return false end
  local ahf = enumTbl.AuctionHouseFilter
  if type(ahf) ~= "table" or safeIsSecret(ahf) then return false end
  return ahf.UncommonQuality ~= nil and not safeIsSecret(ahf.UncommonQuality)
end

local function buildBrowseFilters(passKind)
  local filterNames
  if passKind == "uncommon" then
    filterNames = { "UsableOnly", "UncommonQuality" }
  elseif passKind == "rare_epic" then
    filterNames = { "UsableOnly", "RareQuality", "EpicQuality" }
  else
    filterNames = AU.IncludeRandom()
      and { "UsableOnly", "UncommonQuality", "RareQuality", "EpicQuality" }
      or  { "UsableOnly", "RareQuality", "EpicQuality" }
  end
  return filterValues(filterNames), itemClassFiltersList()
end

local function buildBrowsePasses()
  local rareFilters, classFilters = buildBrowseFilters("rare_epic")
  local passes = {
    {
      kind = "rare_epic",
      filters = rareFilters,
      itemClassFilters = classFilters,
      sorts = priceSorts(),
    },
  }
  if AU.IncludeRandom() and hasUncommonFilter() then
    local greenFilters = buildBrowseFilters("uncommon")
    passes[#passes + 1] = {
      kind = "uncommon",
      filters = greenFilters,
      itemClassFilters = classFilters,
      sorts = uncommonSorts(),
    }
  end
  return passes
end

local function itemKeysMatch(a, b)
  if a == nil then return true end
  if safeIsSecret(a) or type(a) ~= "table" then return false end
  if safeIsSecret(b) or type(b) ~= "table" then return false end
  local aid = num(a.itemID) and a.itemID or 0
  local bid = num(b.itemID) and b.itemID or 0
  if aid ~= bid then return false end
  local ail = num(a.itemLevel) and a.itemLevel or 0
  local bil = num(b.itemLevel) and b.itemLevel or 0
  if ail ~= bil then return false end
  local asuf = num(a.itemSuffix) and a.itemSuffix or 0
  local bsuf = num(b.itemSuffix) and b.itemSuffix or 0
  return asuf == bsuf
end

-- ── Scanner event frame & throttle gate ──────────────────────────────────
local SCAN_EVENTS = {
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
  "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
  "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
  "AUCTION_HOUSE_BROWSE_FAILURE",
  "GET_ITEM_INFO_RECEIVED",
  "ITEM_DATA_LOAD_RESULT",
  "ITEM_SEARCH_RESULTS_UPDATED",
}

local function unregisterScannerEvents()
  if type(scanFrame) ~= "table" or type(scanFrame.UnregisterEvent) ~= "function" then return end
  for _, ev in ipairs(SCAN_EVENTS) do
    pcall(scanFrame.UnregisterEvent, scanFrame, ev)
  end
end

local function registerScanEvent(ev)
  if type(scanFrame) == "table" and type(scanFrame.RegisterEvent) == "function" then
    pcall(scanFrame.RegisterEvent, scanFrame, ev)
  end
end

local function unregisterScanEvent(ev)
  if type(scanFrame) == "table" and type(scanFrame.UnregisterEvent) == "function" then
    pcall(scanFrame.UnregisterEvent, scanFrame, ev)
  end
end

local function whenThrottleReady(gen, fn)
  if gen ~= scanGen or type(fn) ~= "function" then return end
  local cah = rawget(_G, "C_AuctionHouse")
  local ready = true
  if type(cah) == "table" and type(cah.IsThrottledMessageSystemReady) == "function" then
    local ok, res = pcall(cah.IsThrottledMessageSystemReady)
    if ok and not safeIsSecret(res) then
      ready = (res == true)
    else
      ready = false
    end
  end
  if ready then
    fn()
  else
    waitingThrottle = { gen = gen, fn = fn }
    registerScanEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  end
end

local function finishError(msg)
  scanGen = scanGen + 1
  scan.gen = scanGen
  waitingThrottle = nil
  scan.activeDetail = nil
  scan.pendingLoadIds = nil
  scan.morePending = false
  scan.passWaitingSend = false
  scan.passCount = 0
  unregisterScannerEvents()
  scan.phase = "error"
  scan.error = msg
  notifyListeners()
end

local function enrichFixedEntry(eval, rec, cachedPrice)
  local keyName, keyQual, keyIcon = getItemKeyInfo(rec.itemKey)
  local infoName, infoLink, infoQual, infoIcon = getItemInfoFields(
    (cachedPrice and cachedPrice.link) or rec.itemID)
  local finalLink = (cachedPrice and type(cachedPrice.link) == "string" and cachedPrice.link ~= ""
    and cachedPrice.link) or infoLink or eval.link
  local finalName = keyName or infoName or linkItemName(finalLink) or ("Item #" .. tostring(rec.itemID))
  local finalQuality = infoQual or linkItemQuality(finalLink) or keyQual or 1
  local finalIcon = keyIcon or infoIcon or getItemIcon(rec.itemID)

  eval.link = finalLink
  eval.itemKey = rec.itemKey
  eval.keyStr = rec.keyStr
  eval.browseResult = rec.browseResult
  eval.name = finalName
  eval.quality = finalQuality
  eval.icon = finalIcon
  eval.minPrice = rec.minPrice
  eval.buyout = cachedPrice and cachedPrice.buyout or nil
  eval.bid = cachedPrice and cachedPrice.bid or nil
  eval.qty = (cachedPrice and cachedPrice.qty) or rec.totalQuantity or 0
  eval.price = eval.buyout or eval.bid or eval.minPrice
  eval.priceChecked = (cachedPrice and cachedPrice.priceChecked == true) or false
  eval.isRandomSuffix = false
  return eval
end

local function enrichSuffixEntry(eval, rec, grp)
  local keyName, keyQual, keyIcon = getItemKeyInfo(rec.itemKey)
  local infoName, _, infoQual, infoIcon = getItemInfoFields(grp.link)
  local finalName = linkItemName(grp.link) or infoName or keyName or ("Item #" .. tostring(rec.itemID))
  local finalQuality = infoQual or keyQual or linkItemQuality(grp.link) or 2
  local finalIcon = infoIcon or keyIcon or getItemIcon(rec.itemID)

  eval.itemKey = rec.itemKey
  eval.keyStr = rec.keyStr
  eval.browseResult = rec.browseResult
  eval.name = finalName
  eval.quality = finalQuality
  eval.icon = finalIcon
  eval.minPrice = rec.minPrice
  eval.buyout = grp.buyout
  eval.bid = grp.bid
  eval.qty = grp.qty or rec.totalQuantity or 0
  eval.price = grp.buyout or grp.bid or rec.minPrice
  eval.priceChecked = true
  eval.isRandomSuffix = true
  return eval
end

local function bestSuffixEvaluation(groups, itemID, equipLoc, ctx)
  if type(groups) ~= "table" or #groups == 0 then return nil, nil end
  local bestEval, bestGroup = nil, nil
  for _, grp in ipairs(groups) do
    if type(grp) == "table" and type(grp.link) == "string" and not safeIsSecret(grp.link)
      and grp.link ~= "" then
      local ev = AU.EvaluateItemLink(grp.link, itemID, equipLoc, ctx)
      if type(ev) == "table" then
        ev.buyout = grp.buyout
        ev.bid = grp.bid
        ev.price = grp.buyout or grp.bid or math.huge
        ev.name = linkItemName(grp.link) or ""
        if bestEval == nil or AU.CompareUpgradeRows(ev, bestEval) then
          bestEval = ev
          bestGroup = grp
        end
      end
    end
  end
  return bestEval, bestGroup
end

-- Forward declaration for Stage 2 transition
local startDetails

local function evaluateFixedPool(gen)
  if gen ~= scanGen then return end
  unregisterScanEvent("GET_ITEM_INFO_RECEIVED")
  unregisterScanEvent("ITEM_DATA_LOAD_RESULT")
  scan.pendingLoadIds = nil

  local includeRand = AU.IncludeRandom()
  scan.upgrades = {}
  scan.upgradesByKey = {}
  for _, rec in ipairs(scan.fixedPool) do
    local evalLink = "item:" .. tostring(rec.itemID)
    local q = not includeRand and resolveItemQuality(rec.itemID, rec.itemKey, evalLink) or nil
    if includeRand or q == nil or q > 2 then
      local eval = AU.EvaluateItemLink(evalLink, rec.itemID, rec.equipLoc, scan.ctx)
      if type(eval) == "table" then
        local enriched = enrichFixedEntry(eval, rec, nil)
        local resolvedQ = not includeRand and resolveItemQuality(rec.itemID, rec.itemKey, enriched.link) or nil
        if includeRand or resolvedQ == nil or resolvedQ > 2 then
          scan.upgrades[#scan.upgrades + 1] = enriched
          scan.upgradesByKey[rec.keyStr] = enriched
        end
      end
    end
  end
  table.sort(scan.upgrades, AU.CompareUpgradeRows)
  notifyListeners()

  startDetails(gen)
end

local function finishBrowseAndLoadFixed(gen)
  if gen ~= scanGen or scan.phase ~= "browse" then return end
  unregisterScanEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  unregisterScanEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  unregisterScanEvent("AUCTION_HOUSE_BROWSE_FAILURE")
  scan.morePending = false
  scan.passWaitingSend = false
  scan.moreSeq = scan.moreSeq + 1

  clearLastCache()
  scan.fixedPool = {}
  scan.suffixPool = {}

  local scope = AU.Scope()
  local includeRand = AU.IncludeRandom()

  for _, rec in ipairs(scan.browseResults) do
    if not rec.containsOnlyMine and AU.IsCombatEquipLoc(rec.equipLoc) then
      lastCache.browse[#lastCache.browse + 1] = rec
      lastCache.byKey[rec.keyStr] = rec
      if AU.MatchesScope(rec.equipLoc, scope, scan.weakSet) then
        if rec.itemSuffix == 0 then
          if ownedItemCount(rec.itemID) == 0 then
            scan.fixedPool[#scan.fixedPool + 1] = rec
          end
        elseif includeRand then
          scan.suffixPool[#scan.suffixPool + 1] = rec
        end
      end
    end
  end

  -- Check which fixed items need async item data loading.
  local pending = {}
  local hasPending = false
  for _, rec in ipairs(scan.fixedPool) do
    if not isItemCached(rec.itemID) and not pending[rec.itemID] then
      pending[rec.itemID] = true
      hasPending = true
    end
  end

  if not hasPending then
    evaluateFixedPool(gen)
    return
  end

  scan.phase = "load_fixed"
  scan.pendingLoadIds = pending
  registerScanEvent("GET_ITEM_INFO_RECEIVED")
  registerScanEvent("ITEM_DATA_LOAD_RESULT")
  notifyListeners()

  local toLoad = {}
  for id in pairs(pending) do
    toLoad[#toLoad + 1] = id
  end
  for _, id in ipairs(toLoad) do
    if gen ~= scanGen or scan.phase ~= "load_fixed" then return end
    requestLoadItem(id)
  end

  if gen ~= scanGen or scan.phase ~= "load_fixed" then return end
  if not scan.pendingLoadIds or not next(scan.pendingLoadIds) then
    evaluateFixedPool(gen)
    return
  end

  afterDelay(AU.ITEM_LOAD_TIMEOUT_SEC, function()
    if gen ~= scanGen or scan.phase ~= "load_fixed" then return end
    evaluateFixedPool(gen)
  end)
end

local function absorbBrowseRows(rows, replaceAll)
  if replaceAll then
    scan.browseResults = {}
    scan.browseSeen = {}
    scan.passCount = 0
  end
  if safeIsSecret(rows) or type(rows) ~= "table" then return end
  for _, r in ipairs(rows) do
    if #scan.browseResults >= AU.MAX_BROWSE_RESULTS or scan.passCount >= AU.MAX_BROWSE_PER_PASS then
      break
    end
    if type(r) == "table" and not safeIsSecret(r) then
      local k = r.itemKey
      if type(k) == "table" and not safeIsSecret(k) then
        local itemID = k.itemID
        if num(itemID) and itemID > 0 then
          local itemLevel = num(k.itemLevel) and k.itemLevel or 0
          local itemSuffix = num(k.itemSuffix) and k.itemSuffix or 0
          local keyStr = tostring(itemID) .. ":" .. tostring(itemLevel) .. ":" .. tostring(itemSuffix)
          if not scan.browseSeen[keyStr] then
            local onlyMine = (not safeIsSecret(r.containsOnlyMine) and r.containsOnlyMine == true)
            if not onlyMine then
              local loc = equipLocation(itemID)
              local minPrice = (num(r.minPrice) and r.minPrice > 0) and r.minPrice or nil
              local totalQty = (num(r.totalQuantity) and r.totalQuantity > 0) and r.totalQuantity or 0
              scan.browseSeen[keyStr] = true
              scan.passCount = scan.passCount + 1
              scan.browseResults[#scan.browseResults + 1] = {
                itemKey = k,
                itemID = itemID,
                itemLevel = itemLevel,
                itemSuffix = itemSuffix,
                keyStr = keyStr,
                equipLoc = loc,
                containsOnlyMine = false,
                minPrice = minPrice,
                totalQuantity = totalQty,
                browseResult = r,
              }
            end
          end
        end
      end
    end
  end
end

local advanceOrFinishBrowse

local function scheduleBrowseTimeout(gen, passIdx)
  afterDelay(AU.BROWSE_TIMEOUT_SEC, function()
    if gen ~= scanGen or scan.phase ~= "browse" or scan.browsePassIdx ~= passIdx then return end
    scan.browseHadTimeout = true
    advanceOrFinishBrowse(gen)
  end)
end

local function sendBrowsePass(gen, passIdx)
  if gen ~= scanGen or scan.phase ~= "browse" then return end
  local pass = scan.browsePasses and scan.browsePasses[passIdx]
  if type(pass) ~= "table" then
    finishBrowseAndLoadFixed(gen)
    return
  end

  scan.browsePassIdx = passIdx
  scan.passCount = 0
  scan.morePending = false
  scan.moreSeq = scan.moreSeq + 1
  scan.passWaitingSend = true
  notifyListeners()

  whenThrottleReady(gen, function()
    if gen ~= scanGen or scan.phase ~= "browse" or scan.browsePassIdx ~= passIdx then return end
    local cah = rawget(_G, "C_AuctionHouse")
    if type(cah) ~= "table" or type(cah.SendBrowseQuery) ~= "function" then
      finishError("Auction House search API unavailable.")
      return
    end
    scan.passWaitingSend = false
    local ok = pcall(cah.SendBrowseQuery, {
      searchString = "",
      minLevel = scan.browseMinLevel,
      maxLevel = scan.browseMaxLevel,
      filters = pass.filters,
      itemClassFilters = pass.itemClassFilters,
      sorts = pass.sorts,
    })
    if not ok then
      if gen == scanGen and scan.phase == "browse" and scan.browsePassIdx == passIdx then
        scan.browseHadFailure = true
        advanceOrFinishBrowse(gen)
      end
      return
    end
    if gen == scanGen and scan.phase == "browse" and scan.browsePassIdx == passIdx then
      scheduleBrowseTimeout(gen, passIdx)
    end
  end)
end

advanceOrFinishBrowse = function(gen)
  if gen ~= scanGen or scan.phase ~= "browse" then return end
  if scan.browsePassIdx < #scan.browsePasses and #scan.browseResults < AU.MAX_BROWSE_RESULTS then
    local nextPassIdx = scan.browsePassIdx + 1
    scan.browsePassIdx = nextPassIdx
    scan.passCount = 0
    scan.morePending = false
    scan.moreSeq = scan.moreSeq + 1
    scan.passWaitingSend = true
    notifyListeners()
    afterDelay(AU.QUERY_PACE_SEC, function()
      if gen ~= scanGen or scan.phase ~= "browse" or scan.browsePassIdx ~= nextPassIdx then return end
      sendBrowsePass(gen, nextPassIdx)
    end)
    return
  end

  if #scan.browseResults > 0 then
    finishBrowseAndLoadFixed(gen)
  elseif scan.browseHadFailure then
    finishError("Auction House search failed \226\128\148 try again.")
  elseif scan.browseHadTimeout then
    finishError("Auction House search timed out \226\128\148 try again.")
  else
    finishBrowseAndLoadFixed(gen)
  end
end

local function handleBrowseProgress(gen)
  if gen ~= scanGen or scan.phase ~= "browse" then return end
  local cah = rawget(_G, "C_AuctionHouse")
  local hasFull = true
  if type(cah) == "table" and type(cah.HasFullBrowseResults) == "function" then
    local ok, full = pcall(cah.HasFullBrowseResults)
    if ok and not safeIsSecret(full) then
      hasFull = (full == true)
    end
  end

  if not hasFull
    and #scan.browseResults < AU.MAX_BROWSE_RESULTS
    and scan.passCount < AU.MAX_BROWSE_PER_PASS
    and type(cah) == "table"
    and type(cah.RequestMoreBrowseResults) == "function" then
    notifyListeners()
    if not scan.morePending then
      scan.morePending = true
      scan.moreSeq = scan.moreSeq + 1
      local mySeq = scan.moreSeq
      local myPass = scan.browsePassIdx
      afterDelay(AU.QUERY_PACE_SEC, function()
        if gen ~= scanGen or scan.phase ~= "browse" or scan.moreSeq ~= mySeq or scan.browsePassIdx ~= myPass then return end
        whenThrottleReady(gen, function()
          if gen ~= scanGen or scan.phase ~= "browse" or scan.moreSeq ~= mySeq or scan.browsePassIdx ~= myPass then return end
          scan.morePending = false
          pcall(cah.RequestMoreBrowseResults)
        end)
      end)
    end
  else
    advanceOrFinishBrowse(gen)
  end
end

local function runNextDetail(gen, qIndex)
  if gen ~= scanGen or scan.phase ~= "details" then return end
  if qIndex > #scan.detailQueue then
    scan.phase = "done"
    scan.activeDetail = nil
    unregisterScannerEvents()
    captureSnapshot()
    notifyListeners()
    return
  end

  whenThrottleReady(gen, function()
    if gen ~= scanGen or scan.phase ~= "details" then return end
    local cah = rawget(_G, "C_AuctionHouse")
    if type(cah) ~= "table" or type(cah.SendSearchQuery) ~= "function" then
      scan.phase = "done"
      scan.activeDetail = nil
      unregisterScannerEvents()
      captureSnapshot()
      notifyListeners()
      return
    end

    local task = scan.detailQueue[qIndex]
    local detail = { gen = gen, qIndex = qIndex, task = task, done = false }
    scan.activeDetail = detail

    local ok = pcall(cah.SendSearchQuery, task.itemKey, priceSorts(), false)
    if not ok then
      if not detail.done and gen == scanGen and scan.phase == "details" then
        detail.done = true
        scan.checked = scan.checked + 1
        notifyListeners()
        afterDelay(AU.QUERY_PACE_SEC, function()
          runNextDetail(gen, qIndex + 1)
        end)
      end
      return
    end

    if detail.done or gen ~= scanGen or scan.phase ~= "details" then return end

    afterDelay(AU.SEARCH_TIMEOUT_SEC, function()
      if gen ~= scanGen or scan.phase ~= "details" then return end
      if scan.activeDetail ~= detail or detail.done then return end
      detail.done = true
      scan.checked = scan.checked + 1
      notifyListeners()
      afterDelay(AU.QUERY_PACE_SEC, function()
        runNextDetail(gen, qIndex + 1)
      end)
    end)
  end)
end

startDetails = function(gen)
  if gen ~= scanGen then return end
  local queue = {}
  local buyoutCap = math.min(#scan.upgrades, AU.MAX_BUYOUT_CHECKS)
  for i = 1, buyoutCap do
    local row = scan.upgrades[i]
    queue[#queue + 1] = {
      kind = "buyout",
      itemKey = row.itemKey,
      keyStr = row.keyStr,
      itemID = row.itemID,
      equipLoc = row.equipLoc,
      qty = row.qty,
      link = row.link,
    }
  end

  if AU.IncludeRandom() and #scan.suffixPool > 0 then
    local picked = AU.SelectSuffixBudget(
      scan.suffixPool,
      scan.ctx and scan.ctx.wornIlvlBySlot or nil,
      scan.weakSet,
      AU.MAX_SUFFIX_PER_SLOT,
      AU.MAX_SUFFIX_QUERIES
    )
    for _, rec in ipairs(picked) do
      requestLoadItem(rec.itemID)
      queue[#queue + 1] = {
        kind = "suffix",
        itemKey = rec.itemKey,
        keyStr = rec.keyStr,
        itemID = rec.itemID,
        equipLoc = rec.equipLoc,
        rec = rec,
      }
    end
  end

  scan.detailQueue = queue
  scan.checked = 0
  scan.total = #queue
  scan.activeDetail = nil

  local cah = rawget(_G, "C_AuctionHouse")
  local canSearch = type(cah) == "table" and type(cah.SendSearchQuery) == "function"
    and type(cah.GetItemSearchResultInfo) == "function"

  if #queue == 0 or not canSearch then
    scan.phase = "done"
    unregisterScannerEvents()
    captureSnapshot()
    notifyListeners()
    return
  end

  scan.phase = "details"
  registerScanEvent("ITEM_SEARCH_RESULTS_UPDATED")
  notifyListeners()
  runNextDetail(gen, 1)
end

local function processDetailRows(task, rows)
  local groups = AU.AggregateSearchListings(rows, AU.MAX_LINKS_PER_KEY)
  if task.kind == "buyout" then
    local entry = scan.upgradesByKey[task.keyStr]
    local bestGroup = nil
    local totalQty = 0
    if #groups > 0 then
      for _, g in ipairs(groups) do
        totalQty = totalQty + (num(g.qty) and g.qty or 0)
        if num(g.buyout) and g.buyout > 0 then
          if bestGroup == nil or g.buyout < bestGroup.buyout then
            bestGroup = g
          end
        end
      end
      if bestGroup == nil then
        bestGroup = groups[1]
      end
    elseif #rows > 0 then
      -- Fallback if fixed-stat search rows lack itemLink
      local minBo, minBid, sumQty = nil, nil, 0
      for _, r in ipairs(rows) do
        if type(r) == "table" and not safeIsSecret(r) then
          if not safeIsSecret(r.buyoutAmount) and num(r.buyoutAmount) and r.buyoutAmount > 0 then
            if minBo == nil or r.buyoutAmount < minBo then minBo = r.buyoutAmount end
          end
          local bVal = nil
          if not safeIsSecret(r.bidAmount) and num(r.bidAmount) and r.bidAmount > 0 then
            bVal = r.bidAmount
          elseif not safeIsSecret(r.minBid) and num(r.minBid) and r.minBid > 0 then
            bVal = r.minBid
          end
          if bVal and (minBid == nil or bVal < minBid) then minBid = bVal end
          if not safeIsSecret(r.quantity) and num(r.quantity) and r.quantity > 0 then
            sumQty = sumQty + r.quantity
          end
        end
      end
      bestGroup = { buyout = minBo, bid = minBid, qty = sumQty }
      totalQty = sumQty
    end

    local priceRec = {
      buyout = entry and entry.buyout or nil,
      bid = entry and entry.bid or nil,
      qty = (entry and entry.qty) or task.qty or 0,
      link = (entry and entry.link) or task.link,
      priceChecked = true,
    }
    if bestGroup then
      priceRec.buyout = bestGroup.buyout
      priceRec.bid = bestGroup.bid
      if totalQty > 0 then priceRec.qty = totalQty end
      if not safeIsSecret(bestGroup.link) and type(bestGroup.link) == "string" and bestGroup.link ~= "" then
        priceRec.link = bestGroup.link
      end
    end
    lastCache.priceByKey[task.keyStr] = priceRec

    if type(entry) == "table" then
      if bestGroup then
        entry.buyout = priceRec.buyout
        entry.bid = priceRec.bid
        if priceRec.qty and priceRec.qty > 0 then entry.qty = priceRec.qty end
        if type(priceRec.link) == "string" and priceRec.link ~= "" then
          entry.link = priceRec.link
          local lnkName = linkItemName(priceRec.link)
          if lnkName and (not entry.name or entry.name:match("^Item #")) then
            entry.name = lnkName
          end
        end
        entry.price = entry.buyout or entry.bid or entry.minPrice
      end
      entry.priceChecked = true
      if not AU.IncludeRandom() then
        local q = resolveItemQuality(task.itemID, task.itemKey, priceRec.link)
        if q ~= nil and q <= 2 then
          scan.upgradesByKey[task.keyStr] = nil
          for i = 1, #scan.upgrades do
            if scan.upgrades[i] == entry then
              table.remove(scan.upgrades, i)
              break
            end
          end
          return
        end
      end
      table.sort(scan.upgrades, AU.CompareUpgradeRows)
    end
  elseif task.kind == "suffix" then
    lastCache.resolvedSuffix[task.keyStr] = groups
    if not AU.IncludeRandom() then return end
    local bestEval, bestGroup = bestSuffixEvaluation(groups, task.itemID, task.equipLoc, scan.ctx)
    if type(bestEval) == "table" and type(bestGroup) == "table" then
      local enriched = enrichSuffixEntry(bestEval, task.rec, bestGroup)
      local existing = scan.upgradesByKey[task.keyStr]
      if existing then
        for i = 1, #scan.upgrades do
          if scan.upgrades[i] == existing then
            scan.upgrades[i] = enriched
            break
          end
        end
      else
        scan.upgrades[#scan.upgrades + 1] = enriched
      end
      scan.upgradesByKey[task.keyStr] = enriched
      table.sort(scan.upgrades, AU.CompareUpgradeRows)
    end
  end
end

local function onScanEvent(_, event, arg1)
  if event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
    unregisterScanEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    local w = waitingThrottle
    waitingThrottle = nil
    if type(w) == "table" and w.gen == scanGen and type(w.fn) == "function" then
      w.fn()
    end
    return
  end

  local gen = scan.gen
  if gen ~= scanGen then return end

  if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then
    if scan.phase ~= "browse" or scan.passWaitingSend then return end
    scan.morePending = false
    scan.moreSeq = scan.moreSeq + 1
    local cah = rawget(_G, "C_AuctionHouse")
    if type(cah) == "table" and type(cah.GetBrowseResults) == "function" then
      local ok, rows = pcall(cah.GetBrowseResults)
      if ok then absorbBrowseRows(rows, false) end
    end
    handleBrowseProgress(gen)
    return
  end

  if event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
    if scan.phase ~= "browse" or scan.passWaitingSend then return end
    scan.morePending = false
    scan.moreSeq = scan.moreSeq + 1
    if not safeIsSecret(arg1) and type(arg1) == "table" and #arg1 > 0 then
      absorbBrowseRows(arg1, false)
    else
      local cah = rawget(_G, "C_AuctionHouse")
      if type(cah) == "table" and type(cah.GetBrowseResults) == "function" then
        local ok, rows = pcall(cah.GetBrowseResults)
        if ok then absorbBrowseRows(rows, false) end
      end
    end
    handleBrowseProgress(gen)
    return
  end

  if event == "AUCTION_HOUSE_BROWSE_FAILURE" then
    if scan.phase ~= "browse" or scan.passWaitingSend then return end
    scan.browseHadFailure = true
    advanceOrFinishBrowse(gen)
    return
  end

  if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
    if scan.phase ~= "load_fixed" or type(scan.pendingLoadIds) ~= "table" then return end
    if num(arg1) and scan.pendingLoadIds[arg1] then
      scan.pendingLoadIds[arg1] = nil
      if not next(scan.pendingLoadIds) then
        evaluateFixedPool(gen)
      end
    end
    return
  end

  if event == "ITEM_SEARCH_RESULTS_UPDATED" then
    if scan.phase ~= "details" then return end
    local detail = scan.activeDetail
    if type(detail) ~= "table" or detail.done or detail.gen ~= scanGen then return end
    local task = detail.task
    if not itemKeysMatch(arg1, task.itemKey) then return end

    detail.done = true
    local cah = rawget(_G, "C_AuctionHouse")
    local rows = {}
    if type(cah) == "table" and type(cah.GetItemSearchResultInfo) == "function" then
      local n = 0
      if type(cah.GetNumItemSearchResults) == "function" then
        local okN, cnt = pcall(cah.GetNumItemSearchResults, task.itemKey)
        if okN and num(cnt) and cnt > 0 then n = math.floor(cnt) end
      end
      for i = 1, n do
        local okR, info = pcall(cah.GetItemSearchResultInfo, task.itemKey, i)
        if okR and type(info) == "table" and not safeIsSecret(info) then
          rows[#rows + 1] = info
        end
      end
    end

    processDetailRows(task, rows)
    scan.checked = scan.checked + 1

    local nextIdx = detail.qIndex + 1
    if nextIdx > #scan.detailQueue then
      scan.phase = "done"
      scan.activeDetail = nil
      unregisterScannerEvents()
      captureSnapshot()
      notifyListeners()
    else
      notifyListeners()
      afterDelay(AU.QUERY_PACE_SEC, function()
        runNextDetail(gen, nextIdx)
      end)
    end
  end
end

local function ensureScanFrame()
  if type(scanFrame) == "table" then return scanFrame end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return nil end
  local ok, f = pcall(cf, "Frame")
  if not ok or type(f) ~= "table" then return nil end
  scanFrame = f
  if type(f.SetScript) == "function" then
    pcall(f.SetScript, f, "OnEvent", onScanEvent)
  end
  return f
end

local function cancelPicker()
  pickerGen = pickerGen + 1
  if type(pickerFrame) == "table" and type(pickerFrame.UnregisterEvent) == "function" then
    pcall(pickerFrame.UnregisterEvent, pickerFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  end
end

function AU.StopScan(keepResults)
  scanGen = scanGen + 1
  scan.gen = scanGen
  waitingThrottle = nil
  scan.activeDetail = nil
  scan.pendingLoadIds = nil
  scan.morePending = false
  scan.passWaitingSend = false
  scan.passCount = 0
  scan.browseHadFailure = false
  scan.browseHadTimeout = false
  unregisterScannerEvents()
  scan.error = nil

  if keepResults then
    scan.phase = "stopped"
  else
    scan.phase = "idle"
    scan.upgrades = {}
    scan.upgradesByKey = {}
    scan.browseResults = {}
    scan.browseSeen = {}
    scan.browsePasses = {}
    scan.browsePassIdx = 0
    scan.fixedPool = {}
    scan.suffixPool = {}
    scan.detailQueue = {}
    clearLastCache()
    scan.checked = 0
    scan.total = 0
  end
  notifyListeners()
end

function AU.StartScan()
  local function failPreflight(msg)
    if AU.IsScanning() then
      scanGen = scanGen + 1
      scan.gen = scanGen
      waitingThrottle = nil
      scan.activeDetail = nil
      scan.pendingLoadIds = nil
      scan.morePending = false
      scan.passWaitingSend = false
      unregisterScannerEvents()
    end
    scan.phase = "error"
    scan.error = msg
    notifyListeners()
    return false, msg
  end

  if not AU.Enabled() then
    return failPreflight("AH Upgrade Scanner is disabled.")
  end
  if inCombat() then
    return failPreflight("Cannot scan while in combat.")
  end
  if not auctionHouseApiReady() then
    return failPreflight("Auction House search API unavailable.")
  end
  if not touchstoneReady() then
    return failPreflight("Enable Touchstone to scan for upgrades.")
  end
  if not auctionHouseShown() then
    return failPreflight("Open the Auction House first.")
  end
  local ctx = AU.BuildEvalContext(AU.GetOverrideSpec())
  if type(ctx) ~= "table" then
    return failPreflight("Could not read character gear or spec.")
  end

  cancelPicker()
  scanGen = scanGen + 1
  local gen = scanGen
  waitingThrottle = nil
  unregisterScannerEvents()
  ensureScanFrame()

  local maxLevel = readPlayerLevel()
  local minLevel = math.max(1, maxLevel - AU.LEVEL_LOOKBACK)

  scan.phase = "browse"
  scan.gen = gen
  scan.ctx = ctx
  scan.weakSet = (AU.Scope() == "weak") and readWeakSlots() or nil
  scan.browseResults = {}
  scan.browseSeen = {}
  scan.browsePasses = buildBrowsePasses()
  scan.browsePassIdx = 1
  scan.browseMinLevel = minLevel
  scan.browseMaxLevel = maxLevel
  scan.passCount = 0
  scan.passWaitingSend = false
  scan.browseHadFailure = false
  scan.browseHadTimeout = false
  scan.fixedPool = {}
  scan.suffixPool = {}
  scan.upgrades = {}
  scan.upgradesByKey = {}
  scan.detailQueue = {}
  scan.activeDetail = nil
  scan.pendingLoadIds = nil
  scan.morePending = false
  scan.checked = 0
  scan.total = 0
  scan.error = nil
  clearLastCache()

  registerScanEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  registerScanEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
  registerScanEvent("AUCTION_HOUSE_BROWSE_FAILURE")

  sendBrowsePass(gen, 1)

  return true
end

function AU.RescoreCached()
  if inCombat() or not touchstoneReady() then
    return #scan.upgrades
  end
  local ctx = AU.BuildEvalContext(AU.GetOverrideSpec())
  if type(ctx) ~= "table" then
    return #scan.upgrades
  end
  if scan.phase ~= "browse" then
    scan.ctx = ctx
  end

  local scope = AU.Scope()
  local weakSet = (scope == "weak") and readWeakSlots() or nil
  local includeRand = AU.IncludeRandom()

  local newUpgrades = {}
  local newByKey = {}

  for _, rec in ipairs(lastCache.browse) do
    if rec.itemSuffix == 0 and AU.MatchesScope(rec.equipLoc, scope, weakSet)
      and ownedItemCount(rec.itemID) == 0 then
      local cachedPrice = lastCache.priceByKey[rec.keyStr]
      local evalLink = (cachedPrice and type(cachedPrice.link) == "string" and cachedPrice.link ~= ""
        and cachedPrice.link) or ("item:" .. tostring(rec.itemID))
      local q = not includeRand and resolveItemQuality(rec.itemID, rec.itemKey, evalLink) or nil
      if includeRand or q == nil or q > 2 then
        local eval = AU.EvaluateItemLink(evalLink, rec.itemID, rec.equipLoc, ctx)
        if type(eval) == "table" then
          local enriched = enrichFixedEntry(eval, rec, cachedPrice)
          local resolvedQ = not includeRand and resolveItemQuality(rec.itemID, rec.itemKey, enriched.link) or nil
          if includeRand or resolvedQ == nil or resolvedQ > 2 then
            newUpgrades[#newUpgrades + 1] = enriched
            newByKey[rec.keyStr] = enriched
          end
        end
      end
    end
  end

  if includeRand then
    for keyStr, groups in pairs(lastCache.resolvedSuffix) do
      local rec = lastCache.byKey[keyStr]
      if type(rec) == "table" and AU.MatchesScope(rec.equipLoc, scope, weakSet) then
        local bestEval, bestGroup = bestSuffixEvaluation(groups, rec.itemID, rec.equipLoc, ctx)
        if type(bestEval) == "table" and type(bestGroup) == "table" then
          local enriched = enrichSuffixEntry(bestEval, rec, bestGroup)
          newUpgrades[#newUpgrades + 1] = enriched
          newByKey[keyStr] = enriched
        end
      end
    end
  end

  table.sort(newUpgrades, AU.CompareUpgradeRows)
  scan.upgrades = newUpgrades
  scan.upgradesByKey = newByKey
  captureSnapshot()
  notifyListeners()
  return #scan.upgrades
end

-- ── Row click-through navigation (OpenInAH) ──────────────────────────────
local function selectBestBrowseMatch(targetKey, cachedBrowse)
  local cah = rawget(_G, "C_AuctionHouse")
  local results = nil
  if type(cah) == "table" and type(cah.GetBrowseResults) == "function" then
    local ok, list = pcall(cah.GetBrowseResults)
    if ok and not safeIsSecret(list) and type(list) == "table" then
      results = list
    end
  end

  local tID = (type(targetKey) == "table" and num(targetKey.itemID)) and targetKey.itemID or nil
  local tIlvl = (type(targetKey) == "table" and num(targetKey.itemLevel)) and targetKey.itemLevel or 0
  local tSuf = (type(targetKey) == "table" and num(targetKey.itemSuffix)) and targetKey.itemSuffix or 0

  if results and tID then
    local exact, sameSuffix, sameID = nil, nil, nil
    for _, r in ipairs(results) do
      if type(r) == "table" and not safeIsSecret(r) then
        local k = r.itemKey
        if type(k) == "table" and not safeIsSecret(k) and num(k.itemID) and k.itemID == tID then
          local suf = num(k.itemSuffix) and k.itemSuffix or 0
          local ilvl = num(k.itemLevel) and k.itemLevel or 0
          if suf == tSuf and ilvl == tIlvl then
            exact = r
            break
          elseif suf == tSuf and sameSuffix == nil then
            sameSuffix = r
          elseif sameID == nil then
            sameID = r
          end
        end
      end
    end
    local picked = exact or sameSuffix or sameID
    if picked then return picked end
  end

  return cachedBrowse
end

local function selectInAHFrame(browseResult)
  if type(browseResult) ~= "table" or safeIsSecret(browseResult) then return end
  if inCombat() or not auctionHouseShown() then return end
  local ah = rawget(_G, "AuctionHouseFrame")
  if type(ah) == "table" and type(ah.SelectBrowseResult) == "function" then
    pcall(ah.SelectBrowseResult, ah, browseResult)
  end
end

local function ensurePickerFrame()
  if type(pickerFrame) == "table" then return pickerFrame end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return nil end
  local ok, f = pcall(cf, "Frame")
  if not ok or type(f) ~= "table" then return nil end
  pickerFrame = f
  if type(f.SetScript) == "function" then
    pcall(f.SetScript, f, "OnEvent", function(_, event)
      if event ~= "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then return end
      local ctx = pickerFrame._ctx
      if type(ctx) ~= "table" or ctx.gen ~= pickerGen then return end
      pickerFrame._ctx = nil
      if type(pickerFrame.UnregisterEvent) == "function" then
        pcall(pickerFrame.UnregisterEvent, pickerFrame, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
      end
      afterDelay(AU.PICKER_SELECT_DELAY_SEC, function()
        if ctx.gen ~= pickerGen then return end
        pickerGen = pickerGen + 1
        local best = selectBestBrowseMatch(ctx.targetKey, ctx.cachedBrowse)
        selectInAHFrame(best)
      end)
    end)
  end
  return f
end

function AU.OpenInAH(entry)
  if inCombat() or not auctionHouseShown() then return false end
  if safeIsSecret(entry) or type(entry) ~= "table" then return false end

  AU.StopScan(true)

  local targetKey = (type(entry.itemKey) == "table" and not safeIsSecret(entry.itemKey))
    and entry.itemKey or (num(entry.itemID) and { itemID = entry.itemID, itemLevel = 0, itemSuffix = 0 } or nil)

  local searchName = nil
  if not safeIsSecret(entry.name) and type(entry.name) == "string" and entry.name ~= "" then
    searchName = entry.name
  end
  if not searchName and targetKey then
    searchName = getItemKeyInfo(targetKey)
  end
  if not searchName then
    local infoName = getItemInfoFields(entry.link or entry.itemID)
    searchName = infoName or linkItemName(entry.link)
  end
  searchName = searchName or ""

  local ah = rawget(_G, "AuctionHouseFrame")
  local modes = rawget(_G, "AuctionHouseFrameDisplayMode")
  if type(ah) == "table" and type(ah.SetDisplayMode) == "function"
    and type(modes) == "table" and not safeIsSecret(modes)
    and modes.Buy ~= nil and not safeIsSecret(modes.Buy) then
    pcall(ah.SetDisplayMode, ah, modes.Buy)
  end

  if type(ah) == "table" and type(ah.SearchBar) == "table"
    and type(ah.SearchBar.SearchBox) == "table"
    and type(ah.SearchBar.SearchBox.SetText) == "function" then
    pcall(ah.SearchBar.SearchBox.SetText, ah.SearchBar.SearchBox, searchName)
  end

  cancelPicker()
  local myGen = pickerGen

  local cah = rawget(_G, "C_AuctionHouse")
  if searchName ~= "" and type(cah) == "table" and type(cah.SendBrowseQuery) == "function" then
    local pf = ensurePickerFrame()
    if type(pf) == "table" then
      pf._ctx = {
        gen = myGen,
        targetKey = targetKey,
        cachedBrowse = entry.browseResult,
      }
      if type(pf.RegisterEvent) == "function" then
        pcall(pf.RegisterEvent, pf, "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
      end
    end

    local ok = pcall(cah.SendBrowseQuery, {
      searchString = searchName,
      sorts = priceSorts(),
      filters = {},
      itemClassFilters = {},
    })

    if not ok then
      cancelPicker()
      selectInAHFrame(entry.browseResult)
      return true
    end

    if myGen == pickerGen then
      afterDelay(AU.PICKER_TIMEOUT_SEC, function()
        if myGen ~= pickerGen then return end
        cancelPicker()
        selectInAHFrame(entry.browseResult)
      end)
    end
  else
    selectInAHFrame(entry.browseResult)
  end

  return true
end

-- ── Settings wiring, runtime lifecycle, slash & probe ────────────────────
handleSettingsChanged = function(key, val)
  if type(key) == "boolean" then
    val = key
    key = "enabled"
  end
  if key == "enabled" then
    if val == false then
      AU.StopScan(false)
      if type(AU.Panel) == "table" and type(AU.Panel.OnDisabled) == "function" then
        pcall(AU.Panel.OnDisabled)
      end
    elseif val == true then
      if addonLoaded then
        AU.EnableRuntime()
      end
      if type(AU.Panel) == "table" and type(AU.Panel.OnEnabled) == "function" then
        pcall(AU.Panel.OnEnabled)
      end
      notifyListeners()
    end
  elseif key == "scope" or key == "includeRandom" then
    if not AU.IsScanning() and hasCachedResults() then
      AU.RescoreCached()
    else
      notifyListeners()
    end
  end
end

AU._onSettingsChanged = handleSettingsChanged

onOverrideSpecChanged = function()
  if scan.phase == "browse" then
    if not inCombat() and touchstoneReady() then
      local newCtx = AU.BuildEvalContext(AU.GetOverrideSpec())
      if type(newCtx) == "table" then
        scan.ctx = newCtx
      end
    end
    notifyListeners()
  elseif hasCachedResults() then
    AU.RescoreCached()
  else
    if AU.IsScanning() and not inCombat() and touchstoneReady() then
      local newCtx = AU.BuildEvalContext(AU.GetOverrideSpec())
      if type(newCtx) == "table" then
        scan.ctx = newCtx
      end
    end
    notifyListeners()
  end
end

local function onRuntimeEvent(_, event)
  if event == "AUCTION_HOUSE_SHOW" then
    if inCombat() then
      AU._deferredShow = true
      return
    end
    afterDelay(0, function()
      if not auctionHouseShown() then return end
      if inCombat() then
        AU._deferredShow = true
        return
      end
      if type(AU.Panel) == "table" and type(AU.Panel.OnAuctionHouseShow) == "function" then
        pcall(AU.Panel.OnAuctionHouseShow)
      end
    end)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if AU._deferredShow then
      AU._deferredShow = false
      if not inCombat() and auctionHouseShown()
        and type(AU.Panel) == "table" and type(AU.Panel.OnAuctionHouseShow) == "function" then
        pcall(AU.Panel.OnAuctionHouseShow)
      end
    end
  elseif event == "AUCTION_HOUSE_CLOSED" then
    AU._deferredShow = false
    if (scan.phase == "done" or scan.phase == "details" or scan.phase == "stopped")
      and type(scan.upgrades) == "table" and #scan.upgrades > 0 then
      captureSnapshot()
    end
    AU.StopScan(false)
    cancelPicker()
    if type(AU.Panel) == "table" and type(AU.Panel.OnAuctionHouseClosed) == "function" then
      pcall(AU.Panel.OnAuctionHouseClosed)
    end
  end
end

function AU.EnableRuntime()
  addonLoaded = true
  if AU._runtime then return true end
  local cf = rawget(_G, "CreateFrame")
  if type(cf) ~= "function" then return false end
  local okF, f = pcall(cf, "Frame")
  if not okF or type(f) ~= "table" then return false end
  runtimeFrame = f
  if type(f.SetScript) == "function" then
    pcall(f.SetScript, f, "OnEvent", onRuntimeEvent)
  end
  if type(f.RegisterEvent) == "function" then
    for _, ev in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "PLAYER_REGEN_ENABLED" }) do
      pcall(f.RegisterEvent, f, ev)
    end
  end
  AU._runtime = true
  return true
end

AU._runtimeFrame = function() return runtimeFrame end

function AU.HandleSlash(rest)
  local cmd = ""
  if not safeIsSecret(rest) and type(rest) == "string" then
    cmd = (rest:match("^%s*(%S*)") or ""):lower()
  end

  if cmd == "scan" then
    if auctionHouseShown() then
      if type(AU.Panel) == "table" and type(AU.Panel.Show) == "function" then
        pcall(AU.Panel.Show)
      end
      local ok, err = AU.StartScan()
      if not ok and err and type(pkg.Print) == "function" then
        pkg.Print(err)
      end
    elseif type(pkg.Print) == "function" then
      pkg.Print("Open the Auction House first.")
    end
  elseif cmd == "on" then
    AU.SetEnabled(true)
    if type(pkg.Print) == "function" then
      pkg.Print("AH Upgrade Scanner enabled.")
    end
  elseif cmd == "off" then
    AU.SetEnabled(false)
    if type(pkg.Print) == "function" then
      pkg.Print("AH Upgrade Scanner disabled.")
    end
  elseif cmd == "status" then
    if type(pkg.Print) == "function" then
      pkg.Print(AU.ProbeLine())
    end
  else
    if auctionHouseShown() then
      if not AU.Enabled() then
        if type(pkg.Print) == "function" then
          pkg.Print("AH Upgrade Scanner is disabled (use /mp ah on).")
        end
      elseif inCombat() then
        if type(pkg.Print) == "function" then
          pkg.Print("Cannot open AH Upgrades while in combat.")
        end
      elseif type(AU.Panel) == "table" and type(AU.Panel.Toggle) == "function" then
        pcall(AU.Panel.Toggle)
      end
    elseif type(pkg.Print) == "function" then
      pkg.Print("Open the Auction House to scan for upgrades (or /mp ah on|off|status).")
    end
  end
end

function AU.ProbeLine()
  if not AU.Enabled() then
    return "ah upgrades: off"
  end
  if not touchstoneReady() then
    return "ah upgrades: waiting (Touchstone off)"
  end
  if not AU._runtime then
    return "ah upgrades: waiting (runtime not armed)"
  end
  return string.format("ah upgrades: on (phase %s, %d found, scope %s)",
    tostring(scan.phase), #scan.upgrades, AU.Scope())
end
pkg.AuctionUpgradesProbeLine = function() return AU.ProbeLine() end

-- Self-arm on MightiePack ADDON_LOADED (zero work before addon load).
do
  local cf = rawget(_G, "CreateFrame")
  if type(cf) == "function" then
    local okB, boot = pcall(cf, "Frame")
    if okB and type(boot) == "table" then
      if type(boot.RegisterEvent) == "function" then
        pcall(boot.RegisterEvent, boot, "ADDON_LOADED")
      end
      if type(boot.SetScript) == "function" then
        pcall(boot.SetScript, boot, "OnEvent", function(_, event, arg1)
          local target = addonName or pkg.addonName or "MightiePack"
          if event == "ADDON_LOADED" and not safeIsSecret(arg1) and arg1 == target then
            addonLoaded = true
            pcall(AU.EnableRuntime)
            if type(boot.UnregisterEvent) == "function" then
              pcall(boot.UnregisterEvent, boot, "ADDON_LOADED")
            end
          end
        end)
      end
    end
  end
end
