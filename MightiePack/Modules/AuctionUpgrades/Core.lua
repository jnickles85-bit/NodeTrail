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

local _, pkg = ...

local AU = {}
pkg.AuctionUpgrades = AU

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
  if type(AU._onSettingsChanged) == "function" then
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
  out.recordedRole = (out.clientRole == "HEALER" and out.role == "spell") and "spell" or nil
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

  return {
    spec = evalSpec,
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

  local id = nil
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

  return {
    link = link,
    itemID = id,
    equipLoc = loc,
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
