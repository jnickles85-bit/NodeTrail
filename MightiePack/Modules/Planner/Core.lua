-- MightiePack / Modules / Planner — Full-Character Upgrade Planner Core (Phase 2).
--
-- Aggregates actionable gear upgrades across Bags (via ChestAdvisor.getVerdicts),
-- Completed/Verified Quests (16001 quest-log qid probe gated), Auction House
-- last-scan snapshots (4h TTL, epoch/level/spec invalidated), and extensible
-- route providers into a single Touchstone-ranked plan with milestone context
-- and honest Gear Radar gap leads.
--
-- Guardrails (Forever / Midnight client):
--   1. CONTRACT 1 (REFUSALS STAY REFUSALS): only verdict == "UPGRADE" ranks.
--      UNKNOWN and BLOCKED collect into plan.refused; NOT_UPGRADE & TRADE_OFF
--      are excluded.
--   2. CONTRACT 3 (MANUAL CONTEXT): never calls IsInInstance(); reads context
--      from ChestAdvisor.buildSpec() / StatFocus.ReadLive().
--   3. CONTRACT 7 (NO % PER GOLD): sorts strictly by Touchstone rank
--      (tier -> primary -> secondary), with buyout only as factual effort text
--      and final AH tiebreaker.
--   4. COMBAT & SECRET SAFE: delegates combat check to pkg.InCombat() with
--      fail-closed fallback; returns cached read-only state with zero live API
--      calls in combat; screens every client return with pcall + issecretvalue.
--   5. PURE LOGIC: zero frame creation, zero colour literals, zero NodeTrailDB.

local addonName, pkg = ...

local ADDON_NAME = (type(addonName) == "string" and addonName ~= "") and addonName or "MightiePack"
local DOT = "\194\183"
local CHECK_MARK = "\226\156\147"

local PL = {}
pkg.Planner = PL

PL._routeProviders = {}
PL._cachedPlan = nil
PL._dirty = true
PL._bootFrame = nil
PL._eventFrame = nil

-- ── Safety & client helpers ───────────────────────────────────────────────
local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function num(v)
  return not safeIsSecret(v) and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function safeStr(v)
  if safeIsSecret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end

local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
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

local function touchstoneModuleAllowed()
  if type(pkg.IsModuleEnabled) == "function" and not pkg.IsModuleEnabled("Touchstone") then
    return false
  end
  if type(pkg.IsModuleInert) == "function" and pkg.IsModuleInert("Touchstone") then
    return false
  end
  return true
end

-- ── Slot mapping & item helpers (AU fallback when AuctionUpgrades absent) ─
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

local function equipLocToSlots(equipLoc)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.EquipLocToSlots) == "function" then
    return au.EquipLocToSlots(equipLoc)
  end
  if type(equipLoc) ~= "string" or safeIsSecret(equipLoc) then return nil end
  local mapped = EQUIP_LOC_SLOTS[equipLoc]
  if type(mapped) ~= "table" then return nil end
  local out = {}
  for i = 1, #mapped do out[i] = mapped[i] end
  return out
end

local function slotLabelForLoc(equipLoc)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.SlotLabelForLoc) == "function" then
    return au.SlotLabelForLoc(equipLoc)
  end
  if type(equipLoc) ~= "string" or safeIsSecret(equipLoc) then return "Gear" end
  return EQUIP_LOC_LABELS[equipLoc] or "Gear"
end

local function itemIDOf(link)
  if type(link) ~= "string" or safeIsSecret(link) then return nil end
  local id = link:match("item:(%d+)")
  return id and tonumber(id) or nil
end

local function linkItemName(link)
  if safeIsSecret(link) or type(link) ~= "string" then return nil end
  local bracket = link:match("%[(.-)%]")
  if type(bracket) == "string" and bracket ~= "" then return bracket end
  return nil
end

local function equipLocation(id)
  if not num(id) or id <= 0 then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, loc = pcall(ci.GetItemInfoInstant, id)
    if ok then
      local s = safeStr(loc)
      if s then return s end
    end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, loc = pcall(fn, id)
    if ok then
      local s = safeStr(loc)
      if s then return s end
    end
  end
  return nil
end

local function getItemInfoFields(idOrLink)
  if safeIsSecret(idOrLink) or idOrLink == nil then return nil, nil, nil, nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, name, link, _, _, _, _, _, _, loc, icon = pcall(ci.GetItemInfo, idOrLink)
    if ok then
      local nm = safeStr(name)
      local lnk = safeStr(link)
      local eloc = safeStr(loc)
      local ic = (not safeIsSecret(icon) and (num(icon) or safeStr(icon))) and icon or nil
      if nm or lnk or eloc or ic then return nm, lnk, eloc, ic end
    end
  end
  local gii = rawget(_G, "GetItemInfo")
  if type(gii) == "function" then
    local ok, name, link, _, _, _, _, _, _, loc, icon = pcall(gii, idOrLink)
    if ok then
      local nm = safeStr(name)
      local lnk = safeStr(link)
      local eloc = safeStr(loc)
      local ic = (not safeIsSecret(icon) and (num(icon) or safeStr(icon))) and icon or nil
      if nm or lnk or eloc or ic then return nm, lnk, eloc, ic end
    end
  end
  return nil, nil, nil, nil
end

local function getItemIcon(id)
  if not num(id) or id <= 0 then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetItemIconByID) == "function" then
    local ok, ic = pcall(ci.GetItemIconByID, id)
    if ok and not safeIsSecret(ic) and (num(ic) or safeStr(ic)) then return ic end
  end
  if type(ci) == "table" and type(ci.GetItemInfoInstant) == "function" then
    local ok, _, _, _, _, ic = pcall(ci.GetItemInfoInstant, id)
    if ok and not safeIsSecret(ic) and (num(ic) or safeStr(ic)) then return ic end
  end
  local fn = rawget(_G, "GetItemInfoInstant")
  if type(fn) == "function" then
    local ok, _, _, _, _, ic = pcall(fn, id)
    if ok and not safeIsSecret(ic) and (num(ic) or safeStr(ic)) then return ic end
  end
  return nil
end

local function itemLevelOf(link)
  if safeIsSecret(link) or type(link) ~= "string" or link == "" then return nil end
  local ci = rawget(_G, "C_Item")
  if type(ci) == "table" and type(ci.GetDetailedItemLevelInfo) == "function" then
    local ok, ilvl = pcall(ci.GetDetailedItemLevelInfo, link)
    if ok and num(ilvl) and ilvl > 0 then return ilvl end
  end
  local detFn = rawget(_G, "GetDetailedItemLevelInfo")
  if type(detFn) == "function" then
    local ok, ilvl = pcall(detFn, link)
    if ok and num(ilvl) and ilvl > 0 then return ilvl end
  end
  if type(ci) == "table" and type(ci.GetItemInfo) == "function" then
    local ok, _, _, _, ilvl = pcall(ci.GetItemInfo, link)
    if ok and num(ilvl) and ilvl > 0 then return ilvl end
  end
  local infoFn = rawget(_G, "GetItemInfo")
  if type(infoFn) == "function" then
    local ok, _, _, _, ilvl = pcall(infoFn, link)
    if ok and num(ilvl) and ilvl > 0 then return ilvl end
  end
  return nil
end

-- ── Rank & formatting helpers (identical fallback if AU absent) ───────────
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

local function extractRank(verdict, reason, qrow, candIlvl, wornIlvl)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.ExtractRank) == "function" then
    local r = au.ExtractRank(verdict, reason, qrow, candIlvl, wornIlvl)
    if type(r) == "table" then return r end
  end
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

local function formatGainText(slotLabel, reason, qrow)
  local au = pkg.AuctionUpgrades
  if type(au) == "table" and type(au.FormatGainText) == "function" then
    return au.FormatGainText(slotLabel, reason, qrow)
  end
  local safeReason = safeStr(reason)
  local safeQrow = (not safeIsSecret(qrow) and type(qrow) == "table") and qrow or nil
  local detail
  local pct = extractModelPct(safeReason, safeQrow)
  if num(pct) then
    local pctText = string.format("%+.1f%%", pct)
    local arb = (safeQrow and not safeIsSecret(safeQrow.arbitration) and type(safeQrow.arbitration) == "table")
      and safeQrow.arbitration or nil
    local model = arb and safeStr(arb.model) or nil
    detail = (model and model ~= "") and (pctText .. " (" .. model .. ")") or pctText
  elseif safeQrow and num(safeQrow.weighted) and safeQrow.weighted > 0 then
    detail = string.format("Upgrade (+%.1f)", safeQrow.weighted)
  else
    detail = "Upgrade"
  end
  if safeStr(slotLabel) then
    return slotLabel .. " " .. DOT .. " " .. detail
  end
  return detail
end

-- ── SavedVariables (MightiePackDB.planner) ────────────────────────────────
local function featureSettings()
  if type(pkg.GetSettings) ~= "function" then return nil end
  local ok, s = pcall(pkg.GetSettings)
  if not ok or type(s) ~= "table" then return nil end
  if s.planner ~= nil and type(s.planner) ~= "table" then
    local bad = s.planner
    s.planner = {}
    if type(s._corrupt) == "table" then
      s._corrupt.planner = bad
    elseif s._corrupt == nil then
      s._corrupt = { planner = bad }
    else
      s._corrupt = { kept = s._corrupt, planner = bad }
    end
    if type(pkg.Print) == "function" then
      pkg.Print("MightiePackDB.planner was not a table; the old value was kept under "
        .. "MightiePackDB._corrupt.planner and the setting was reset.")
    end
  end
  if type(s.planner) ~= "table" then s.planner = {} end
  return s.planner
end

-- ── 16001 Quest-Log Probe ─────────────────────────────────────────────────
function PL.GetClientEnv()
  local build, iface = nil, nil
  local gbi = rawget(_G, "GetBuildInfo")
  if type(gbi) == "function" then
    local ok, a, b, c, d = pcall(gbi)
    if ok then
      if safeIsSecret(a) then a = nil end
      if safeIsSecret(b) then b = nil end
      if safeIsSecret(c) then c = nil end
      if safeIsSecret(d) then d = nil end
      if type(a) == "string" and type(b) == "string" and type(c) == "string"
        and a ~= "" and not a:find("%d+%.%d+") and not a:find("%s") then
        if d ~= nil and tostring(d) ~= "" then build = tostring(d) end
      else
        if b ~= nil and tostring(b) ~= "" then build = tostring(b) end
        if d ~= nil and tostring(d) ~= "" then iface = tostring(d) end
      end
    end
  end
  if iface == nil and type(pkg.GetAddOnMeta) == "function" then
    local okM, val = pcall(pkg.GetAddOnMeta, ADDON_NAME, "Interface")
    if okM then
      local s = safeStr(val)
      if s then iface = s end
    end
  end
  return { clientBuild = build, interface = iface }
end

function PL.GetQuestProbeStatus()
  local cfg = featureSettings()
  local probe = type(cfg) == "table" and cfg.questProbe or nil
  local live = PL.GetClientEnv()
  if type(probe) ~= "table" or type(probe.status) ~= "string"
    or probe.clientBuild ~= live.clientBuild
    or probe.interface ~= live.interface then
    return {
      status = "unprobed",
      summary = "In-progress quest rewards unprobed on this build.",
    }
  end
  return probe
end

function PL.InProgressQuestScanAllowed()
  return PL.GetQuestProbeStatus().status == "passed"
end

function PL.ProbeQuestLogAPI()
  if inCombat() then return nil, "in combat" end
  local env = PL.GetClientEnv()
  local cq = rawget(_G, "C_QuestLog")
  local numChoicesFn = rawget(_G, "GetNumQuestLogChoices")
  local choiceInfoFn = rawget(_G, "GetQuestLogChoiceInfo")
  local numRewardsFn = rawget(_G, "GetNumQuestLogRewards")
  local rewardInfoFn = rawget(_G, "GetQuestLogRewardInfo")

  local questCount = 0
  local rewardQuests = {}
  local seenQuests = {}

  if type(cq) == "table" and type(cq.GetNumQuestLogEntries) == "function"
    and type(cq.GetInfo) == "function" then
    local okN, nRaw = pcall(cq.GetNumQuestLogEntries)
    local n = (okN and num(nRaw) and nRaw > 0) and math.floor(nRaw) or 0
    for i = 1, n do
      local okI, info = pcall(cq.GetInfo, i)
      local qid = (okI and type(info) == "table" and not safeIsSecret(info)
        and num(info.questID) and info.questID > 0) and info.questID or nil
      if qid and not safeIsSecret(info.isHeader) and not info.isHeader and not seenQuests[qid] then
        seenQuests[qid] = true
        questCount = questCount + 1
        local ids = {}
        if type(numChoicesFn) == "function" and type(choiceInfoFn) == "function" then
          local okC, cnt = pcall(numChoicesFn, qid)
          if okC and num(cnt) and cnt > 0 then
            for idx = 1, math.floor(cnt) do
              local okR, _, _, _, _, _, itemID = pcall(choiceInfoFn, idx, qid)
              if okR and num(itemID) and itemID > 0 then
                ids[#ids + 1] = math.floor(itemID)
              end
            end
          end
        end
        if type(numRewardsFn) == "function" and type(rewardInfoFn) == "function" then
          local okC, cnt = pcall(numRewardsFn, qid)
          if okC and num(cnt) and cnt > 0 then
            for idx = 1, math.floor(cnt) do
              local okR, _, _, _, _, _, itemID = pcall(rewardInfoFn, idx, qid)
              if okR and num(itemID) and itemID > 0 then
                ids[#ids + 1] = math.floor(itemID)
              end
            end
          end
        end
        if #ids > 0 then
          table.sort(ids)
          local strIds = {}
          for k = 1, #ids do strIds[k] = tostring(ids[k]) end
          rewardQuests[#rewardQuests + 1] = {
            questID = qid,
            sig = table.concat(strIds, ","),
          }
        end
      end
    end
  end

  local rewardQuestCount = #rewardQuests
  local status, summary
  if rewardQuestCount < 2 then
    status = "inconclusive"
    summary = "Need 2+ quests with item rewards in quest log to verify 16001 qid routing."
  else
    local distinctSigs = {}
    local distinctCount = 0
    for _, rq in ipairs(rewardQuests) do
      if not distinctSigs[rq.sig] then
        distinctSigs[rq.sig] = true
        distinctCount = distinctCount + 1
      end
    end
    if distinctCount >= 2 then
      status = "passed"
      summary = "16001 quest-log qid verified (" .. tostring(distinctCount)
        .. " distinct reward sets). In-progress quest scan enabled."
    else
      status = "failed"
      summary = "16001 ignores qid on GetQuestLogChoiceInfo/RewardInfo "
        .. "\226\128\148 in-progress quest scan disabled to prevent wrong attribution."
    end
  end

  local probe = {
    status = status,
    summary = summary,
    clientBuild = env.clientBuild,
    interface = env.interface,
    probedAt = nowSec(),
    questCount = questCount,
    rewardQuestCount = rewardQuestCount,
  }
  local cfg = featureSettings()
  if type(cfg) == "table" then
    cfg.questProbe = probe
  end
  PL._dirty = true
  return probe
end

-- ── Extensible Route Provider Registry ────────────────────────────────────
function PL.RegisterRoute(id, fn)
  if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return false end
  for _, entry in ipairs(PL._routeProviders) do
    if entry.id == id then
      entry.collect = fn
      PL._dirty = true
      return true
    end
  end
  PL._routeProviders[#PL._routeProviders + 1] = { id = id, collect = fn }
  PL._dirty = true
  return true
end

function PL.UnregisterRoute(id)
  if type(id) ~= "string" or id == "" then return false end
  for i = #PL._routeProviders, 1, -1 do
    if PL._routeProviders[i].id == id then
      table.remove(PL._routeProviders, i)
      PL._dirty = true
      return true
    end
  end
  return false
end

-- ── Canonical Evaluation Context & Judge Helper ───────────────────────────
local function wornIlvlForEval(equipLoc, qrow, ctx, slotIds)
  if type(qrow) == "table" and not safeIsSecret(qrow) then
    local wLink = safeStr(qrow.wornLink)
    if wLink then
      local ilvl = itemLevelOf(wLink)
      if num(ilvl) and ilvl > 0 then return ilvl end
    end
  end
  local wornBySlot = type(ctx) == "table" and ctx.wornIlvlBySlot or nil
  local slots = slotIds or equipLocToSlots(equipLoc)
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

function PL.BuildEvalContext()
  if inCombat() then return nil end

  local ca = rawget(_G, "ChestAdvisor")
  local tsAllowed = touchstoneModuleAllowed()
  local spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc = nil, {}, nil, nil, nil
  local wornIlvlBySlot = {}
  local judgeEpoch = nil
  local tsReady = false

  if tsAllowed and type(ca) == "table" and not safeIsSecret(ca) then
    if num(ca._judgeEpoch) then judgeEpoch = ca._judgeEpoch end
    if type(ca.buildSpec) == "function" then
      local okS, s = pcall(ca.buildSpec)
      if okS and type(s) == "table" and not safeIsSecret(s) then spec = s end
    end
    if type(ca._readWornLinks) == "function" then
      local okW, wl = pcall(ca._readWornLinks)
      if okW and type(wl) == "table" and not safeIsSecret(wl) then wornLinks = wl end
    end
    if type(ca.readOffHandSpec) == "function" then
      local okO, off = pcall(ca.readOffHandSpec)
      if okO and type(off) == "table" and not safeIsSecret(off) then offHandSpec = off end
    end
    if type(wornLinks[16]) == "string" and not safeIsSecret(wornLinks[16]) then
      mainHandLoc = equipLocation(itemIDOf(wornLinks[16]))
    end
    if type(wornLinks[17]) == "string" and not safeIsSecret(wornLinks[17]) then
      wornOffLoc = equipLocation(itemIDOf(wornLinks[17]))
    end
    for slotId, wLink in pairs(wornLinks) do
      if num(slotId) and type(wLink) == "string" and not safeIsSecret(wLink) and wLink ~= "" then
        local ilvl = itemLevelOf(wLink)
        if num(ilvl) and ilvl > 0 then wornIlvlBySlot[slotId] = ilvl end
      end
    end
    tsReady = type(spec) == "table" and type(ca._judgeQuestReward) == "function"
  end

  local radar = nil
  local gr = pkg.GearRadar
  if type(gr) == "table" and type(gr.Scan) == "function" then
    local okR, r = pcall(gr.Scan)
    if okR and type(r) == "table" and not safeIsSecret(r) then radar = r end
  end

  local focus = nil
  local models = pkg.Models
  local sf = type(models) == "table" and models.StatFocus or nil
  if type(sf) == "table" and type(sf.ReadLive) == "function" then
    local okF, f = pcall(sf.ReadLive)
    if okF and type(f) == "table" and not safeIsSecret(f) then focus = f end
  end

  local truth = nil
  local tl = type(models) == "table" and models.TruthLayer or nil
  if type(tl) == "table" and type(tl.StatusFor) == "function" then
    local okI, stInt = pcall(tl.StatusFor, "intCritSlope")
    local okSp, stSpi = pcall(tl.StatusFor, "spiritSlope")
    truth = {
      intCritSlope = (okI and type(stInt) == "table") and stInt or nil,
      spiritSlope = (okSp and type(stSpi) == "table") and stSpi or nil,
    }
  end

  return {
    spec = spec,
    wornLinks = wornLinks,
    offHandSpec = offHandSpec,
    mainHandLoc = mainHandLoc,
    wornOffLoc = wornOffLoc,
    wornIlvlBySlot = wornIlvlBySlot,
    radar = radar,
    focus = focus,
    truth = truth,
    judgeEpoch = judgeEpoch,
    touchstoneReady = tsReady,
  }
end

function PL.JudgeLink(link, itemID, equipLoc, ctx)
  if inCombat() or not touchstoneModuleAllowed() then return nil end
  if type(ctx) ~= "table" or type(ctx.spec) ~= "table" then return nil end
  if safeIsSecret(link) or type(link) ~= "string" or link == "" then return nil end

  local id = itemID
  if id ~= nil then
    if safeIsSecret(id) or not num(id) or id <= 0 then return nil end
  else
    id = itemIDOf(link)
    if not num(id) or id <= 0 then return nil end
  end

  local loc = safeStr(equipLoc)
  if loc == nil then
    loc = equipLocation(id)
  end
  local slotIds = equipLocToSlots(loc)
  if type(slotIds) ~= "table" or #slotIds == 0 then return nil end

  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" or type(ca._judgeQuestReward) ~= "function" then return nil end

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
  if not ok or safeIsSecret(verdict) or type(verdict) ~= "string" then return nil end
  if safeIsSecret(reason) or type(reason) ~= "string" then reason = "" end
  if safeIsSecret(qrow) or type(qrow) ~= "table" then qrow = nil end

  local candIlvl = itemLevelOf(link) or 0
  local wornIlvl = wornIlvlForEval(loc, qrow, ctx, slotIds)
  local slotLabel = slotLabelForLoc(loc)
  local rank = extractRank(verdict, reason, qrow, candIlvl, wornIlvl)
  local gainText = formatGainText(slotLabel, reason, qrow)

  return verdict, reason, qrow, rank, gainText, slotIds, slotLabel
end

-- ── Built-In Phase 2 Routes ───────────────────────────────────────────────
local function collectBagCandidates(ctx)
  local candidates, refused = {}, {}
  if not touchstoneModuleAllowed() then
    return { candidates = candidates, refused = refused }
  end
  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" or type(ca.getVerdicts) ~= "function" then
    return { candidates = candidates, refused = refused }
  end
  local ok, verdicts = pcall(ca.getVerdicts)
  if not ok or type(verdicts) ~= "table" or safeIsSecret(verdicts) then
    return { candidates = candidates, refused = refused }
  end

  for link, row in pairs(verdicts) do
    if type(link) == "string" and not safeIsSecret(link) and link ~= ""
      and type(row) == "table" and not safeIsSecret(row) then
      local verdict = safeStr(row.verdict)
      if verdict == "UPGRADE" or verdict == "UNKNOWN" or verdict == "BLOCKED" then
        local id = (not safeIsSecret(row.itemID) and num(row.itemID) and row.itemID > 0 and row.itemID)
          or itemIDOf(link)
        local loc = safeStr(row.equipLoc) or equipLocation(id)
        local slotIds = equipLocToSlots(loc)
        if num(id) and id > 0 and type(slotIds) == "table" and #slotIds > 0 then
          local slotLabel = safeStr(row.slotLabel) or slotLabelForLoc(loc)
          local name = safeStr(row.name) or linkItemName(link)
          if not name then
            local infoName = getItemInfoFields(link)
            if not infoName then infoName = getItemInfoFields(id) end
            name = infoName or ("Item #" .. tostring(id))
          end
          local reason = safeStr(row.reason) or ""
          if verdict == "UNKNOWN" or verdict == "BLOCKED" then
            refused[#refused + 1] = {
              link = link,
              name = name,
              itemID = id,
              route = "bag",
              verdict = verdict,
              reason = reason,
            }
          else
            local qrow = (not safeIsSecret(row.qrow) and type(row.qrow) == "table") and row.qrow or row
            local candIlvl = (not safeIsSecret(row.ilvl) and num(row.ilvl) and row.ilvl)
              or itemLevelOf(link) or 0
            local wornIlvl = wornIlvlForEval(loc, qrow, ctx, slotIds)
            local rank
            if not safeIsSecret(row.rank) and type(row.rank) == "table" then
              rank = {
                tier = num(row.rank.tier) and row.rank.tier or 0,
                primary = num(row.rank.primary) and row.rank.primary or 0,
                secondary = num(row.rank.secondary) and row.rank.secondary or 0,
              }
            else
              rank = extractRank("UPGRADE", reason, qrow, candIlvl, wornIlvl)
            end
            local gainText = safeStr(row.gainText) or formatGainText(slotLabel, reason, qrow)
            local icon = (not safeIsSecret(row.icon) and row.icon) or getItemIcon(id)
            candidates[#candidates + 1] = {
              route = "bag",
              action = "upgrades",
              isImmediate = true,
              effortText = "BAG " .. DOT .. " Now",
              itemID = id,
              link = link,
              name = name,
              icon = icon,
              equipLoc = loc,
              slotIds = slotIds,
              slotLabel = slotLabel,
              verdict = "UPGRADE",
              reason = reason,
              qrow = qrow,
              rank = rank,
              gainText = gainText,
            }
          end
        end
      end
    end
  end
  return { candidates = candidates, refused = refused }
end

local function collectQuestCandidates(ctx)
  local candidates, refused = {}, {}
  if not touchstoneModuleAllowed() or type(ctx) ~= "table" or type(ctx.spec) ~= "table" then
    return { candidates = candidates, refused = refused }
  end
  local cq = rawget(_G, "C_QuestLog")
  if type(cq) ~= "table" or type(cq.GetNumQuestLogEntries) ~= "function"
    or type(cq.GetInfo) ~= "function" then
    return { candidates = candidates, refused = refused }
  end
  local numChoicesFn = rawget(_G, "GetNumQuestLogChoices")
  local choiceInfoFn = rawget(_G, "GetQuestLogChoiceInfo")
  local numRewardsFn = rawget(_G, "GetNumQuestLogRewards")
  local rewardInfoFn = rawget(_G, "GetQuestLogRewardInfo")
  if not (type(numChoicesFn) == "function" and type(choiceInfoFn) == "function")
    and not (type(numRewardsFn) == "function" and type(rewardInfoFn) == "function") then
    return { candidates = candidates, refused = refused }
  end

  local allowInProgress = PL.InProgressQuestScanAllowed()
  local okN, nRaw = pcall(cq.GetNumQuestLogEntries)
  local n = (okN and num(nRaw) and nRaw > 0) and math.floor(nRaw) or 0
  local seenQuests = {}
  local seenRewards = {}

  local function handleRewardItem(qid, title, isComplete, rawName, itemID)
    if not num(itemID) or itemID <= 0 then return end
    local id = math.floor(itemID)
    local rk = tostring(qid) .. ":" .. tostring(id)
    if seenRewards[rk] then return end
    seenRewards[rk] = true

    local loc = equipLocation(id)
    local slotIds = equipLocToSlots(loc)
    if type(slotIds) ~= "table" or #slotIds == 0 then return end

    local infoName, link, _, infoIcon = getItemInfoFields(id)
    if not link then return end

    local verdict, reason, qrow, rank, gainText, judgedSlots, slotLabel = PL.JudgeLink(link, id, loc, ctx)
    if verdict == nil then return end

    local itemName = infoName or safeStr(rawName) or linkItemName(link) or ("Item #" .. tostring(id))
    if verdict == "UPGRADE" then
      candidates[#candidates + 1] = {
        route = "quest",
        questID = qid,
        questTitle = title,
        isComplete = isComplete,
        isImmediate = isComplete,
        action = "quest",
        effortText = isComplete and ("QUEST " .. DOT .. " Turn in") or ("QUEST " .. DOT .. " Log"),
        itemID = id,
        link = link,
        name = itemName,
        icon = infoIcon or getItemIcon(id),
        equipLoc = loc,
        slotIds = judgedSlots or slotIds,
        slotLabel = slotLabel or slotLabelForLoc(loc),
        verdict = "UPGRADE",
        reason = reason,
        qrow = qrow,
        rank = rank,
        gainText = gainText,
      }
    elseif verdict == "UNKNOWN" or verdict == "BLOCKED" then
      refused[#refused + 1] = {
        link = link,
        name = itemName,
        itemID = id,
        route = "quest",
        verdict = verdict,
        reason = reason or "",
      }
    end
  end

  for i = 1, n do
    local okI, info = pcall(cq.GetInfo, i)
    local qid = (okI and type(info) == "table" and not safeIsSecret(info)
      and num(info.questID) and info.questID > 0) and math.floor(info.questID) or nil
    if qid and not safeIsSecret(info.isHeader) and not info.isHeader and not seenQuests[qid] then
      seenQuests[qid] = true
      local isComplete = false
      if type(cq.IsComplete) == "function" then
        local okC, done = pcall(cq.IsComplete, qid)
        if okC and not safeIsSecret(done) and done == true then
          isComplete = true
        end
      end
      if isComplete or allowInProgress then
        local title = safeStr(info.title) or ("Quest " .. tostring(qid))
        if type(numChoicesFn) == "function" and type(choiceInfoFn) == "function" then
          local okC, cnt = pcall(numChoicesFn, qid)
          if okC and num(cnt) and cnt > 0 then
            for idx = 1, math.floor(cnt) do
              local okR, rawName, _, _, _, _, itemID = pcall(choiceInfoFn, idx, qid)
              if okR then handleRewardItem(qid, title, isComplete, rawName, itemID) end
            end
          end
        end
        if type(numRewardsFn) == "function" and type(rewardInfoFn) == "function" then
          local okC, cnt = pcall(numRewardsFn, qid)
          if okC and num(cnt) and cnt > 0 then
            for idx = 1, math.floor(cnt) do
              local okR, rawName, _, _, _, _, itemID = pcall(rewardInfoFn, idx, qid)
              if okR then handleRewardItem(qid, title, isComplete, rawName, itemID) end
            end
          end
        end
      end
    end
  end

  return { candidates = candidates, refused = refused }
end

local function formatAge(ageSeconds)
  local age = num(ageSeconds) and math.max(0, ageSeconds) or 0
  if age < 60 then return "<1m" end
  if age < 3600 then return tostring(math.floor(age / 60)) .. "m" end
  return tostring(math.floor(age / 3600)) .. "h"
end

local function formatCompactMoney(copper)
  local total = num(copper) and math.floor(math.max(0, copper)) or 0
  if total >= 10000 then
    return tostring(math.floor(total / 10000)) .. "g"
  elseif total >= 100 then
    return tostring(math.floor(total / 100)) .. "s"
  end
  return tostring(total) .. "c"
end

local function collectAHCandidates(ctx)
  local candidates, refused = {}, {}
  local au = pkg.AuctionUpgrades
  if type(au) ~= "table" or type(au.GetLastSnapshot) ~= "function" then
    return { candidates = candidates, refused = refused }
  end
  local ok, snap = pcall(au.GetLastSnapshot)
  if not ok or type(snap) ~= "table" or safeIsSecret(snap) then
    if type(ctx) == "table" then ctx._ahAge = nil end
    return { candidates = candidates, refused = refused }
  end
  local ageSeconds = num(snap.ageSeconds) and snap.ageSeconds or 0
  if type(ctx) == "table" then ctx._ahAge = ageSeconds end
  if type(snap.upgrades) ~= "table" or #snap.upgrades == 0 then
    return { candidates = candidates, refused = refused }
  end

  local ageStr = formatAge(ageSeconds)
  for _, row in ipairs(snap.upgrades) do
    if type(row) == "table" and not safeIsSecret(row) then
      local id = (not safeIsSecret(row.itemID) and num(row.itemID) and row.itemID > 0) and row.itemID
        or itemIDOf(row.link)
      local loc = safeStr(row.equipLoc) or equipLocation(id)
      local slotIds = equipLocToSlots(loc)
      if type(slotIds) == "table" and #slotIds > 0 then
        local verdict = safeStr(row.verdict) or "UPGRADE"
        local name = safeStr(row.name) or linkItemName(row.link) or ("Item #" .. tostring(id or 0))
        if verdict == "UNKNOWN" or verdict == "BLOCKED" then
          refused[#refused + 1] = {
            link = safeStr(row.link),
            name = name,
            itemID = id,
            route = "ah",
            verdict = verdict,
            reason = safeStr(row.reason) or "",
          }
        elseif verdict == "UPGRADE" then
          local buyoutSecret = safeIsSecret(row.buyout)
          local bo = (not buyoutSecret and num(row.buyout) and row.buyout > 0)
            and row.buyout or nil
          local bid = (not safeIsSecret(row.bid) and num(row.bid) and row.bid > 0 and row.bid)
            or (not safeIsSecret(row.minBid) and num(row.minBid) and row.minBid > 0 and row.minBid)
            or nil
          local isBidOnly = (not buyoutSecret) and ((row.bidOnly == true) or (bo == nil and bid ~= nil))
          local rawPrice = (not safeIsSecret(row.price) and num(row.price) and row.price > 0)
            and row.price or nil
          local priceNum = bo or bid or rawPrice
          local priceStr
          if isBidOnly and priceNum then
            priceStr = "bid " .. formatCompactMoney(priceNum)
          elseif priceNum then
            priceStr = formatCompactMoney(priceNum)
          else
            priceStr = "?"
          end
          local slotLabel = safeStr(row.slotLabel) or slotLabelForLoc(loc)
          local rank
          if not safeIsSecret(row.rank) and type(row.rank) == "table" then
            rank = {
              tier = num(row.rank.tier) and row.rank.tier or 0,
              primary = num(row.rank.primary) and row.rank.primary or 0,
              secondary = num(row.rank.secondary) and row.rank.secondary or 0,
            }
          else
            rank = extractRank("UPGRADE", row.reason, row.qrow, 0, 0)
          end
          local gainText = safeStr(row.gainText) or formatGainText(slotLabel, row.reason, row.qrow)
          candidates[#candidates + 1] = {
            route = "ah",
            action = "ah",
            isImmediate = false,
            effortText = "AH " .. DOT .. " " .. priceStr .. " " .. ageStr,
            ahEntry = row,
            buyout = bo,
            minBid = (not safeIsSecret(row.minBid) and num(row.minBid)) and row.minBid or nil,
            bid = bid,
            bidOnly = isBidOnly,
            price = priceNum,
            scannedAt = snap.scannedAt,
            ageSeconds = ageSeconds,
            itemID = id,
            link = safeStr(row.link),
            name = name,
            icon = (not safeIsSecret(row.icon) and row.icon) or getItemIcon(id),
            equipLoc = loc,
            slotIds = slotIds,
            slotLabel = slotLabel,
            verdict = "UPGRADE",
            reason = safeStr(row.reason) or "",
            qrow = row.qrow,
            rank = rank,
            gainText = gainText,
          }
        end
      end
    end
  end
  return { candidates = candidates, refused = refused }
end

-- ── Ranking, Bag Dominance & Deduplication ────────────────────────────────
local function routePriority(cand)
  if type(cand) ~= "table" then return 99 end
  local r = cand.route
  if r == "bag" then return 1 end
  if r == "quest_turnin" or (r == "quest" and cand.isComplete == true) then return 2 end
  if r == "craft_now" or (r == "craft" and cand.isImmediate == true) then return 3 end
  if r == "quest_log" or r == "quest" then return 4 end
  if r == "ah" then return 5 end
  if r == "craft_mats" or r == "craft" then return 6 end
  if r == "drop" then return 7 end
  return 8
end

local function compareRanks(ra, rb)
  local ta = (type(ra) == "table" and num(ra.tier)) and ra.tier or 0
  local tb = (type(rb) == "table" and num(rb.tier)) and rb.tier or 0
  if ta ~= tb then return (ta > tb) and 1 or -1 end
  local pa = (type(ra) == "table" and num(ra.primary)) and ra.primary or 0
  local pb = (type(rb) == "table" and num(rb.primary)) and rb.primary or 0
  if pa ~= pb then return (pa > pb) and 1 or -1 end
  local sa = (type(ra) == "table" and num(ra.secondary)) and ra.secondary or 0
  local sb = (type(rb) == "table" and num(rb.secondary)) and rb.secondary or 0
  if sa ~= sb then return (sa > sb) and 1 or -1 end
  return 0
end

local function positivePrice(cand)
  if type(cand) ~= "table" or safeIsSecret(cand) then return nil end
  if num(cand.buyout) and cand.buyout > 0 then return cand.buyout end
  if num(cand.price) and cand.price > 0 then return cand.price end
  return nil
end

function PL.CompareCandidates(a, b)
  if rawequal(a, b) then return false end
  local ra = type(a) == "table" and not safeIsSecret(a) and a.rank or nil
  local rb = type(b) == "table" and not safeIsSecret(b) and b.rank or nil
  local cmp = compareRanks(ra, rb)
  if cmp ~= 0 then return cmp > 0 end

  local rpa = routePriority(a)
  local rpb = routePriority(b)
  if rpa ~= rpb then return rpa < rpb end

  local pa = positivePrice(a) or math.huge
  local pb = positivePrice(b) or math.huge
  if pa ~= pb then return pa < pb end

  local idA = (type(a) == "table" and num(a.itemID)) and a.itemID or math.huge
  local idB = (type(b) == "table" and num(b.itemID)) and b.itemID or math.huge
  if idA ~= idB then return idA < idB end

  local nameA = (type(a) == "table" and safeStr(a.name)) or ""
  local nameB = (type(b) == "table" and safeStr(b.name)) or ""
  if nameA ~= nameB then return nameA < nameB end

  local linkA = (type(a) == "table" and safeStr(a.link)) or ""
  local linkB = (type(b) == "table" and safeStr(b.link)) or ""
  return linkA < linkB
end

local function slotFamilyFor(cand)
  if type(cand) ~= "table" then return nil, 1 end
  local loc = safeStr(cand.equipLoc)
  local slots = type(cand.slotIds) == "table" and cand.slotIds or equipLocToSlots(loc)
  if loc == "INVTYPE_FINGER" or (type(slots) == "table" and (slots[1] == 11 or slots[1] == 12)) then
    return "FINGER", 2
  end
  if loc == "INVTYPE_TRINKET" or (type(slots) == "table" and (slots[1] == 13 or slots[1] == 14)) then
    return "TRINKET", 2
  end
  if loc == "INVTYPE_WEAPON" or (type(slots) == "table" and slots[1] == 16 and slots[2] == 17) then
    return "WEAPON_1H", 2
  end
  if type(slots) == "table" and num(slots[1]) then
    return "SLOT_" .. tostring(slots[1]), 1
  end
  return nil, 1
end

-- ── Milestone Calculator & Cap-Delta Badges ───────────────────────────────
local HEALER_KEYS = {
  holy = true, restoration = true, resto = true, discipline = true,
  disc = true, healer = true,
}

local CASTER_KEYS = {
  fire = true, frost = true, arcane = true, shadow = true,
  affliction = true, demonology = true, destruction = true,
  elemental = true, balance = true, caster = true,
}

local TANK_KEYS = {
  prot = true, protection = true, bear = true, feral_tank = true, tank = true,
}

local function detectRole(spec, focus)
  local fm = type(focus) == "table" and safeStr(focus.model) or nil
  if fm then
    local low = fm:lower()
    if low == "tank" or low == "healer" or low == "caster" or low == "physical" then
      return low
    end
  end
  if type(spec) == "table" then
    local sm = safeStr(spec.model)
    if sm then
      local low = sm:lower()
      if low == "tank" or low == "healer" or low == "caster" or low == "physical" then
        return low
      end
    end
    local cr = safeStr(spec.clientRole)
    if cr == "TANK" then return "tank" end
    if cr == "HEALER" then return "healer" end
    local wk = safeStr(spec.weightsKey) or safeStr(spec.key) or safeStr(spec.spec)
    if wk then
      local low = wk:lower()
      if TANK_KEYS[low] then return "tank" end
      if HEALER_KEYS[low] then return "healer" end
      if CASTER_KEYS[low] then return "caster" end
    end
    local r = safeStr(spec.role)
    if r then
      local low = r:lower()
      if low == "tank" or low == "healer" or low == "caster" or low == "physical" then
        return low
      end
      if low == "spell" then return "caster" end
    end
  end
  return "physical"
end

local function readDefenseSkill(spec)
  local v = rawget(_G, "Verdict")
  if type(v) == "table" and type(v.playerDefenseSkill) == "function" then
    local ok, val = pcall(v.playerDefenseSkill)
    if ok and num(val) and val > 0 then return val end
  end
  if type(spec) == "table" and num(spec.playerDefense) and spec.playerDefense > 0 then
    return spec.playerDefense
  end
  return nil
end

local function readHitPercent(spec, kind)
  local v = rawget(_G, "Verdict")
  if type(v) == "table" and type(v.playerHitPercent) == "function" then
    local ok, val = pcall(v.playerHitPercent, kind)
    if ok and num(val) then return val end
  end
  if type(spec) == "table" and num(spec.playerHitPercent) then
    return spec.playerHitPercent
  end
  return nil
end

local function readExpertisePercent(spec)
  local v = rawget(_G, "Verdict")
  if type(v) == "table" and type(v.playerExpertisePercent) == "function" then
    local ok, val = pcall(v.playerExpertisePercent)
    if ok and num(val) then return val end
  end
  if type(spec) == "table" and num(spec.playerExpertisePercent) then
    return spec.playerExpertisePercent
  end
  return nil
end

function PL.ComputeMilestone(ctx)
  local spec = type(ctx) == "table" and ctx.spec or nil
  local focus = type(ctx) == "table" and ctx.focus or nil
  local radar = type(ctx) == "table" and ctx.radar or nil
  local truth = type(ctx) == "table" and ctx.truth or nil
  if truth == nil and type(pkg.Models) == "table" and type(pkg.Models.TruthLayer) == "table"
    and type(pkg.Models.TruthLayer.StatusFor) == "function" then
    local okI, stInt = pcall(pkg.Models.TruthLayer.StatusFor, "intCritSlope")
    local okSp, stSpi = pcall(pkg.Models.TruthLayer.StatusFor, "spiritSlope")
    truth = {
      intCritSlope = (okI and type(stInt) == "table") and stInt or nil,
      spiritSlope = (okSp and type(stSpi) == "table") and stSpi or nil,
    }
  end

  local rawCtx = (type(focus) == "table" and safeStr(focus.context))
    or (type(spec) == "table" and safeStr(spec.context))
    or "leveling"
  local context = rawCtx:lower()
  local role = detectRole(spec, focus)

  local intCal = type(truth) == "table" and type(truth.intCritSlope) == "table"
    and truth.intCritSlope.measured == true
  local spiritCal = type(truth) == "table" and type(truth.spiritSlope) == "table"
    and truth.spiritSlope.measured == true
  local cls = type(spec) == "table" and safeStr(spec.class) or nil
  local calNeeded = false
  if role == "healer" then
    calNeeded = (not spiritCal) or (not intCal)
  elseif role == "caster" or (role == "tank" and cls == "PALADIN") then
    calNeeded = not intCal
  end
  local calLabel = calNeeded and "Cal" or ("Cal " .. CHECK_MARK)

  local weakCount = 0
  local totalSlots, cleanSlots = 0, 0
  if type(radar) == "table" then
    totalSlots = num(radar.totalSlots) and radar.totalSlots
      or (type(radar.slots) == "table" and #radar.slots or 0)
    local urgent = (num(radar.emptyCount) and radar.emptyCount or 0)
      + (num(radar.wrongArmorCount) and radar.wrongArmorCount or 0)
    local outleveled = num(radar.outleveledCount) and radar.outleveledCount or 0
    weakCount = urgent + outleveled
    cleanSlots = math.max(0, totalSlots - weakCount)
  end

  local text
  local capKind, capTarget, capCurrent, capDeficit = nil, nil, nil, 0

  if context == "leveling" then
    text = ("Leveling %s %d/%d slots current"):format(DOT, cleanSlots, totalSlots)
  elseif role == "tank" then
    local target = (context == "raid") and 440 or 435
    local def = readDefenseSkill(spec)
    if num(def) and def < target then
      local deficit = target - def
      capKind = "defense"
      capTarget = target
      capCurrent = def
      capDeficit = deficit
      text = ("Def %d/%d (%d to cap)"):format(math.floor(def), target, math.ceil(deficit))
    elseif num(def) then
      local tail = (weakCount > 0) and (tostring(weakCount) .. " weak slot(s)") or "Gear healthy"
      text = "Crit-immune " .. DOT .. " " .. tail
    else
      local tail = (weakCount > 0) and (tostring(weakCount) .. " weak slot(s)") or "Gear healthy"
      text = ("Def target %d %s %s"):format(target, DOT, tail)
    end
  elseif role == "caster" then
    local hitTarget = (context == "raid") and 17 or 6
    local hit = readHitPercent(spec, "spell")
    if num(hit) and hit < hitTarget then
      capKind = "hit"
      capTarget = hitTarget
      capCurrent = hit
      capDeficit = hitTarget - hit
      text = ("Spell Hit %.1f%%/%d%% (%.1f%% to cap)"):format(hit, hitTarget, hitTarget - hit)
    else
      local topSeek = (type(focus) == "table" and type(focus.seek) == "table"
        and type(focus.seek[1]) == "table" and safeStr(focus.seek[1].label)) or "Spell Power"
      text = "Hit capped " .. DOT .. " Seek " .. topSeek
    end
  elseif role == "healer" then
    local regime = (type(focus) == "table" and focus.regime == "throughput-bound")
      and "Throughput-bound" or "Mana-bound"
    text = regime .. " " .. DOT .. " Spirit " .. (spiritCal and "calibrated" or "unmeasured")
  else
    local hitTarget = (context == "raid") and 8 or 6
    local expTarget = (context == "raid") and 6.5 or 5.5
    local hitKind = (cls == "HUNTER") and "ranged" or "melee"
    local hit = readHitPercent(spec, hitKind)
    local exp = (cls ~= "HUNTER") and readExpertisePercent(spec) or nil
    if num(hit) and hit < hitTarget then
      capKind = "hit"
      capTarget = hitTarget
      capCurrent = hit
      capDeficit = hitTarget - hit
      text = ("Hit %.1f%%/%d%% (%.1f%% to cap)"):format(hit, hitTarget, hitTarget - hit)
    elseif num(exp) and exp < expTarget then
      capKind = "expertise"
      capTarget = expTarget
      capCurrent = exp
      capDeficit = expTarget - exp
      text = ("Exp %.1f%%/%.1f%% (%.1f%% to cap)"):format(exp, expTarget, expTarget - exp)
    else
      local topSeek = (type(focus) == "table" and type(focus.seek) == "table"
        and type(focus.seek[1]) == "table" and safeStr(focus.seek[1].label)) or "AP / Crit"
      text = "Caps met " .. DOT .. " Seek " .. topSeek
    end
  end

  return {
    context = context,
    role = role,
    text = text,
    capKind = capKind,
    capTarget = capTarget,
    capCurrent = capCurrent,
    capDeficit = capDeficit,
    calNeeded = calNeeded,
    calLabel = calLabel,
  }
end

local function radarFlagsBySlot(radar)
  local map = {}
  if type(radar) ~= "table" or type(radar.slots) ~= "table" then return map end
  for _, row in ipairs(radar.slots) do
    if type(row) == "table" and num(row.slotId) and type(row.flags) == "table" then
      local flags = {}
      for _, f in ipairs(row.flags) do flags[f] = true end
      map[row.slotId] = flags
    end
  end
  return map
end

local function candidateHasCapStat(cand, capKind)
  if type(cand) ~= "table" or type(capKind) ~= "string" then return false end
  local reason = safeStr(cand.reason)
  if reason then
    local low = reason:lower()
    if capKind == "defense" and (low:find("defense", 1, true) or low:find("def", 1, true)) then
      return true
    end
    if capKind == "hit" and low:find("hit", 1, true) then
      return true
    end
    if capKind == "expertise" and (low:find("expertise", 1, true) or low:find("exp", 1, true)) then
      return true
    end
  end
  local qrow = cand.qrow
  if type(qrow) == "table" and not safeIsSecret(qrow) then
    for _, tblKey in ipairs({ "statDelta", "stats", "delta", "arbitration" }) do
      local tbl = qrow[tblKey]
      if type(tbl) == "table" and not safeIsSecret(tbl) then
        if capKind == "defense" and num(tbl.Defense or tbl.defense) and (tbl.Defense or tbl.defense) > 0 then
          return true
        end
        if capKind == "hit" and num(tbl.Hit or tbl.hit) and (tbl.Hit or tbl.hit) > 0 then
          return true
        end
        if capKind == "expertise" and num(tbl.Expertise or tbl.expertise) and (tbl.Expertise or tbl.expertise) > 0 then
          return true
        end
      end
    end
  end
  return false
end

local function badgeForCandidate(cand, milestone, slotFlags)
  if type(cand) ~= "table" then return nil end
  if type(slotFlags) == "table" and type(cand.slotIds) == "table" then
    for _, sid in ipairs(cand.slotIds) do
      local fl = slotFlags[sid]
      if type(fl) == "table" and fl.empty then return "Fixes empty" end
    end
    for _, sid in ipairs(cand.slotIds) do
      local fl = slotFlags[sid]
      if type(fl) == "table" and fl.wrong_armor then return "Fixes armor" end
    end
  end
  if type(milestone) == "table" and num(milestone.capDeficit) and milestone.capDeficit > 0
    and candidateHasCapStat(cand, milestone.capKind) then
    if milestone.capKind == "defense" and num(milestone.capTarget) then
      return "-> " .. tostring(milestone.capTarget) .. " Def"
    elseif milestone.capKind == "hit" then
      return "-> Hit cap"
    elseif milestone.capKind == "expertise" then
      return "-> Exp cap"
    end
  end
  return nil
end

-- ── Honest Gap Leads ──────────────────────────────────────────────────────
local function buildGapLeads(ctx, usedSlots, neededCount)
  local gaps = {}
  if not num(neededCount) or neededCount <= 0 then return gaps end
  local radar = type(ctx) == "table" and ctx.radar or nil
  if type(radar) ~= "table" or type(radar.slots) ~= "table" then return gaps end

  local focus = type(ctx) == "table" and ctx.focus or nil
  local spec = type(ctx) == "table" and ctx.spec or nil
  local topStat = (type(focus) == "table" and type(focus.seek) == "table"
    and type(focus.seek[1]) == "table" and safeStr(focus.seek[1].label))
    or (type(spec) == "table" and type(spec.order) == "table" and safeStr(spec.order[1]))
    or "upgrade stats"

  local candidates = {}
  for _, row in ipairs(radar.slots) do
    if type(row) == "table" and num(row.slotId) and not (type(usedSlots) == "table" and usedSlots[row.slotId])
      and type(row.flags) == "table" then
      local hasEmpty, hasWrongArmor, hasOutleveled = false, false, false
      for _, fl in ipairs(row.flags) do
        if fl == "empty" then hasEmpty = true
        elseif fl == "wrong_armor" then hasWrongArmor = true
        elseif fl == "outleveled" then hasOutleveled = true
        end
      end
      local sevRank, flagLabel, primaryFlag
      if hasEmpty then
        sevRank, flagLabel, primaryFlag = 3, "Empty", "empty"
      elseif hasWrongArmor then
        sevRank, flagLabel, primaryFlag = 2, "Wrong armor", "wrong_armor"
      elseif hasOutleveled then
        sevRank, flagLabel, primaryFlag = 1, "Outleveled", "outleveled"
      end
      if sevRank then
        candidates[#candidates + 1] = {
          row = row,
          sevRank = sevRank,
          flagLabel = flagLabel,
          primaryFlag = primaryFlag,
          score = num(row.score) and row.score or 0,
          orderIdx = num(row.orderIdx) and row.orderIdx or 999,
        }
      end
    end
  end

  table.sort(candidates, function(a, b)
    if a.sevRank ~= b.sevRank then return a.sevRank > b.sevRank end
    if a.score ~= b.score then return a.score > b.score end
    return a.orderIdx < b.orderIdx
  end)

  local gr = pkg.GearRadar
  local craftFn = (type(gr) == "table" and type(gr.CraftingMaterialForSlot) == "function")
    and gr.CraftingMaterialForSlot or nil

  for i = 1, math.min(neededCount, #candidates) do
    local rec = candidates[i]
    local row = rec.row
    local slotLabel = safeStr(row.slotLabel) or "Slot"
    local mat = nil
    if craftFn then
      local okM, m = pcall(craftFn, row, radar.level, radar.bestArmor, radar.classToken)
      if okM then mat = safeStr(m) end
    end
    local effortText, action, detail
    if mat then
      effortText = "GAP " .. DOT .. " Gather"
      action = "forager"
      detail = "Seek " .. topStat .. " " .. DOT .. " Gather " .. mat
    else
      effortText = "GAP " .. DOT .. " Radar"
      action = "radar"
      detail = "Seek " .. topStat .. " " .. DOT .. " Check AH / quests"
    end
    gaps[#gaps + 1] = {
      isGap = true,
      route = "gap",
      slotId = row.slotId,
      slotLabel = slotLabel,
      flag = rec.primaryFlag,
      name = slotLabel .. " (" .. rec.flagLabel .. ")",
      effortText = effortText,
      action = action,
      material = mat,
      detail = detail,
    }
  end
  return gaps
end

-- ── Plan Assembly ─────────────────────────────────────────────────────────
local function addRefused(refusedList, refusedSeen, entry)
  if type(entry) ~= "table" or safeIsSecret(entry) then return end
  local id = num(entry.itemID) and entry.itemID or itemIDOf(entry.link)
  local link = safeStr(entry.link)
  local key = (id and ("id:" .. tostring(id))) or (link and ("link:" .. link))
  if not key or refusedSeen[key] then return end
  refusedSeen[key] = true
  refusedList[#refusedList + 1] = {
    link = link,
    name = safeStr(entry.name) or linkItemName(link) or ("Item #" .. tostring(id or 0)),
    itemID = id,
    route = safeStr(entry.route) or "unknown",
    reason = safeStr(entry.reason) or "",
  }
end

function PL.BuildPlan(opts)
  if inCombat() then
    local cached = PL._cachedPlan
    if type(cached) == "table" then
      return {
        rows = cached.rows,
        upgrades = cached.upgrades,
        gaps = cached.gaps,
        refused = cached.refused,
        milestone = cached.milestone,
        questProbe = cached.questProbe,
        ahAge = cached.ahAge,
        builtAt = cached.builtAt,
        inCombat = true,
      }
    end
    return {
      rows = {},
      upgrades = {},
      gaps = {},
      refused = {},
      milestone = {
        context = "leveling",
        role = "physical",
        text = "In combat",
        capDeficit = 0,
        calNeeded = false,
        calLabel = "Cal",
      },
      questProbe = { status = "unprobed", summary = "In combat." },
      ahAge = nil,
      builtAt = 0,
      inCombat = true,
    }
  end

  local maxRows = (type(opts) == "table" and num(opts.maxRows) and opts.maxRows > 0)
    and math.floor(opts.maxRows) or 3
  local function copyTableShallow(tbl)
    if type(tbl) ~= "table" then return tbl end
    local out = {}
    for k, v in pairs(tbl) do out[k] = v end
    return out
  end
  local function copyPlanEntry(entry)
    if type(entry) ~= "table" then return entry end
    local out = {}
    for k, v in pairs(entry) do
      out[k] = type(v) == "table" and copyTableShallow(v) or v
    end
    return out
  end
  local function copyPlanList(list)
    if type(list) ~= "table" then return list end
    local out = {}
    for i = 1, #list do out[i] = copyPlanEntry(list[i]) end
    return out
  end
  local function copyPlan(p)
    local out = {}
    for k, v in pairs(p) do
      if k == "rows" or k == "upgrades" or k == "gaps" or k == "refused" then
        out[k] = copyPlanList(v)
      elseif type(v) == "table" then
        out[k] = copyPlanEntry(v)
      else
        out[k] = v
      end
    end
    return out
  end
  if not PL._dirty and type(PL._cachedPlan) == "table" and PL._cachedPlanMaxRows == maxRows then
    return copyPlan(PL._cachedPlan)
  end
  local ctx = PL.BuildEvalContext() or {
    spec = nil, wornLinks = {}, wornIlvlBySlot = {}, radar = nil, focus = nil, truth = nil,
  }

  local rawCandidates = {}
  local refused = {}
  local refusedSeen = {}

  local function absorbResult(res)
    if type(res) ~= "table" or safeIsSecret(res) then return end
    if type(res.refused) == "table" then
      for _, r in ipairs(res.refused) do
        addRefused(refused, refusedSeen, r)
      end
    end
    if type(res.candidates) == "table" then
      for _, c in ipairs(res.candidates) do
        if type(c) == "table" and not safeIsSecret(c) then
          local v = safeStr(c.verdict) or "UPGRADE"
          if v == "UNKNOWN" or v == "BLOCKED" then
            addRefused(refused, refusedSeen, c)
          elseif v == "UPGRADE" then
            rawCandidates[#rawCandidates + 1] = c
          end
        end
      end
    end
  end

  absorbResult(collectBagCandidates(ctx))
  absorbResult(collectQuestCandidates(ctx))
  absorbResult(collectAHCandidates(ctx))
  for _, provider in ipairs(PL._routeProviders) do
    if type(provider) == "table" and type(provider.collect) == "function" then
      local okP, resP = pcall(provider.collect, ctx)
      if okP then absorbResult(resP) end
    end
  end

  -- Per-itemID dedup: keep most immediately attainable route, then best rank.
  local deduped = {}
  local byItemID = {}
  for _, cand in ipairs(rawCandidates) do
    local id = num(cand.itemID) and cand.itemID or itemIDOf(cand.link)
    if id and id > 0 then
      cand.itemID = id
      local idx = byItemID[id]
      if idx == nil then
        deduped[#deduped + 1] = cand
        byItemID[id] = #deduped
      else
        local existing = deduped[idx]
        local rpNew = routePriority(cand)
        local rpOld = routePriority(existing)
        if rpNew < rpOld or (rpNew == rpOld and PL.CompareCandidates(cand, existing)) then
          deduped[idx] = cand
        end
      end
    else
      deduped[#deduped + 1] = cand
    end
  end

  -- Per-slot Bag dominance: record bag upgrade ranks per slot family and
  -- suppress weaker non-bag upgrades once bag upgrades fill that slot family.
  local bagRanksByFamily = {}
  for _, cand in ipairs(deduped) do
    if cand.route == "bag" then
      local fam = slotFamilyFor(cand)
      if fam then
        bagRanksByFamily[fam] = bagRanksByFamily[fam] or {}
        bagRanksByFamily[fam][#bagRanksByFamily[fam] + 1] = cand.rank
      end
    end
  end

  local surviving = {}
  for _, cand in ipairs(deduped) do
    local suppressed = false
    if cand.route ~= "bag" then
      local fam, limit = slotFamilyFor(cand)
      local bagRanks = fam and bagRanksByFamily[fam] or nil
      if type(bagRanks) == "table" and #bagRanks >= limit then
        local beating = 0
        for _, br in ipairs(bagRanks) do
          if compareRanks(br, cand.rank) >= 0 then
            beating = beating + 1
          end
        end
        if beating >= limit then
          suppressed = true
        end
      end
    end
    if not suppressed then
      surviving[#surviving + 1] = cand
    end
  end

  table.sort(surviving, PL.CompareCandidates)

  local milestone = PL.ComputeMilestone(ctx)
  local slotFlags = radarFlagsBySlot(ctx.radar)

  for _, cand in ipairs(surviving) do
    cand.milestoneBadge = badgeForCandidate(cand, milestone, slotFlags)
  end

  -- Top-N selection with per-slot / dual-slot deduplication.
  local top = {}
  local usedFamilyCount = {}
  local usedSlots = {}
  for _, cand in ipairs(surviving) do
    if #top >= maxRows then break end
    local fam, limit = slotFamilyFor(cand)
    local count = fam and (usedFamilyCount[fam] or 0) or 0
    if fam == nil or count < limit then
      top[#top + 1] = cand
      if fam then
        usedFamilyCount[fam] = count + 1
      end
      if type(cand.slotIds) == "table" then
        if limit == 2 then
          for _, sid in ipairs(cand.slotIds) do
            if not usedSlots[sid] then
              usedSlots[sid] = true
              break
            end
          end
        else
          for _, sid in ipairs(cand.slotIds) do
            usedSlots[sid] = true
          end
        end
      end
    end
  end

  local gaps = {}
  if #top < maxRows then
    gaps = buildGapLeads(ctx, usedSlots, maxRows - #top)
  end

  local rows = {}
  for _, cand in ipairs(top) do rows[#rows + 1] = cand end
  for _, gap in ipairs(gaps) do rows[#rows + 1] = gap end

  local plan = {
    rows = rows,
    upgrades = surviving,
    gaps = gaps,
    refused = refused,
    milestone = milestone,
    questProbe = PL.GetQuestProbeStatus(),
    ahAge = ctx._ahAge,
    builtAt = nowSec(),
    inCombat = false,
  }
  PL._cachedPlan = plan
  PL._cachedPlanMaxRows = maxRows
  PL._dirty = false
  return copyPlan(plan)
end

-- ── Actions, Slash Command, Status Probe & Events ─────────────────────────
function PL.ExecuteAction(row)
  if type(row) ~= "table" or safeIsSecret(row) then return false end
  local action = safeStr(row.action) or safeStr(row.route) or "upgrades"
  local W = pkg.Window

  if action == "bag" or action == "upgrades" then
    if type(W) == "table" and type(W.SelectNav) == "function" then
      return W.SelectNav("upgrades")
    end
    return false
  elseif action == "quest" then
    if not inCombat() and num(row.questID) then
      local cq = rawget(_G, "C_QuestLog")
      if type(cq) == "table" and type(cq.SetSelectedQuest) == "function" then
        pcall(cq.SetSelectedQuest, row.questID)
      end
      local tql = rawget(_G, "ToggleQuestLog")
      if type(tql) == "function" then
        pcall(tql)
        return true
      end
      local showPanel = rawget(_G, "ShowUIPanel")
      local qlFrame = rawget(_G, "QuestLogFrame")
      if type(showPanel) == "function" and type(qlFrame) == "table" then
        pcall(showPanel, qlFrame)
        return true
      end
    end
    if type(W) == "table" and type(W.SelectNav) == "function" then
      return W.SelectNav("upgrades")
    end
    return false
  elseif action == "ah" then
    local ah = rawget(_G, "AuctionHouseFrame")
    local shown = false
    if type(ah) == "table" and not safeIsSecret(ah) then
      if type(ah.IsShown) == "function" then
        local ok, s = pcall(ah.IsShown, ah)
        shown = ok and not safeIsSecret(s) and s == true
      else
        shown = not safeIsSecret(ah.shown) and ah.shown == true
      end
    end
    local au = pkg.AuctionUpgrades
    if shown and type(au) == "table" and type(au.OpenInAH) == "function" and type(row.ahEntry) == "table" then
      return au.OpenInAH(row.ahEntry)
    end
    local name = safeStr(row.name) or "upgrade"
    local ageStr = formatAge(row.ageSeconds)
    if type(pkg.Print) == "function" then
      pkg.Print(("Visit an Auctioneer to view %s (scanned %s ago)."):format(name, ageStr))
    end
    return false
  elseif action == "forager" or action == "craft" then
    local fg = pkg.Forager
    if safeStr(row.material) and type(fg) == "table" and type(fg.OpenLookup) == "function" then
      pcall(fg.OpenLookup, row.material)
      return true
    end
    if action == "craft" and type(pkg.Print) == "function" and (safeStr(row.profession) or safeStr(row.name)) then
      local name = safeStr(row.name) or "item"
      local prof = safeStr(row.profession) or "Profession"
      if row.craftableNow == true then
        pkg.Print(("Craft %s in %s (materials ready in bags)."):format(name, prof))
      else
        pkg.Print(("Open %s to craft %s."):format(prof, name))
      end
      return true
    end
    if type(W) == "table" and type(W.SelectNav) == "function" then
      return W.SelectNav("forager")
    end
    return false
  elseif action == "drop" then
    if type(pkg.Print) == "function" then
      local itemText = safeStr(row.link) or safeStr(row.name) or "Item"
      local srcName = safeStr(row.sourceName) or "Observed source"
      local place = safeStr(row.place)
      local where = place and (" in " .. place) or ""
      local prov
      if safeStr(row.origin) == "observed" then
        local cnt = num(row.observedCount) and math.floor(row.observedCount) or 1
        prov = "observed " .. tostring(cnt) .. "x"
      elseif num(row.chance) then
        prov = ("%.0f%%"):format(row.chance * 100)
      else
        prov = "chance not stated"
      end
      local basis = safeStr(row.basis)
      local basisSuffix = basis and (" [" .. basis .. "]") or ""
      pkg.Print(("Drop lead: %s %s %s%s (%s)%s"):format(
        itemText, DOT, srcName, where, prov, basisSuffix))
      return true
    end
    return false
  elseif action == "radar" then
    if type(W) == "table" and type(W.SelectNav) == "function" then
      return W.SelectNav("radar")
    end
    return false
  end
  return false
end

function PL.HandleSlash(rest)
  local sub = ""
  if not safeIsSecret(rest) and type(rest) == "string" then
    sub = (rest:match("^%s*(%S*)") or ""):lower()
  end

  if sub == "" or sub == "open" then
    local W = pkg.Window
    if type(W) == "table" and type(W.Open) == "function" and type(W.SelectNav) == "function" then
      W.Open("touchstone")
      W.SelectNav("home")
    elseif type(pkg.Print) == "function" then
      pkg.Print("planner home unavailable (Window module did not load)")
    end
  elseif sub == "probe" then
    if inCombat() then
      if type(pkg.Print) == "function" then
        pkg.Print("Cannot probe quest log while in combat.")
      end
      return
    end
    local probe, err = PL.ProbeQuestLogAPI()
    if type(probe) == "table" and type(pkg.Print) == "function" then
      pkg.Print(("planner probe (%s): %s"):format(tostring(probe.status), tostring(probe.summary)))
    elseif type(pkg.Print) == "function" then
      pkg.Print("planner probe failed: " .. tostring(err))
    end
  elseif sub == "status" then
    if type(pkg.Print) == "function" then
      pkg.Print(pkg.PlannerProbeLine())
      local plan = PL.BuildPlan()
      for i = 1, math.min(3, #(plan.rows or {})) do
        local r = plan.rows[i]
        local detail = safeStr(r.gainText) or safeStr(r.detail) or ""
        local effort = safeStr(r.effortText) or ""
        pkg.Print(("  #%d %s (%s%s%s)"):format(
          i, tostring(r.name or "Item"), effort,
          (effort ~= "" and detail ~= "") and (" " .. DOT .. " ") or "",
          detail))
      end
    end
  else
    local cmd = pkg.SlashShort or pkg.SlashCommand or "/mpack"
    if type(pkg.Print) == "function" then
      pkg.Print(cmd .. " plan [open|probe|status]")
    end
  end
end

function pkg.PlannerProbeLine()
  local plan = PL.BuildPlan()
  local upgCount = type(plan.upgrades) == "table" and #plan.upgrades or 0
  local gapCount = type(plan.gaps) == "table" and #plan.gaps or 0
  local refCount = type(plan.refused) == "table" and #plan.refused or 0
  local probeStatus = (type(plan.questProbe) == "table" and safeStr(plan.questProbe.status)) or "unprobed"
  local upgLabel = (upgCount == 1) and "1 upgrade" or (tostring(upgCount) .. " upgrades")
  local gapLabel = (gapCount == 1) and "1 gap" or (tostring(gapCount) .. " gaps")
  return ("planner: %s, %s (%d refused), quest probe %s"):format(
    upgLabel, gapLabel, refCount, probeStatus)
end

if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = {
      "PLAYER_EQUIPMENT_CHANGED",
      "BAG_UPDATE_DELAYED",
      "QUEST_LOG_UPDATE",
      "PLAYER_LEVEL_UP",
      "PLAYER_REGEN_ENABLED",
    },
    onBoot = function(boot) PL._bootFrame = boot end,
    onArmed = function(evf) PL._eventFrame = evf end,
    onEvent = function()
      PL._dirty = true
    end,
  })
end

return PL
