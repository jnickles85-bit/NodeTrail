-- MightiePack / Modules / ProofInspector — Core Engine.
--
-- Pure-Lua counterfactual proof builder (`PI.BuildProof`) + fail-closed live
-- inspection orchestration (`InspectLink`, `InspectHovered`, `InspectCursor`,
-- `OpenEmpty`).
--
-- Guardrails:
--   1. ZERO WOW API CALLS IN BuildProof: operates strictly on the frozen
--      snapshot from ChestAdvisor._inspectPair and pure model modules.
--   2. ZERO MODEL MATH EDITS: uses existing `prepareScorer` / `evaluateDelta`
--      APIs (or `Arbitration.judge` for legacy arbitration) via pcall.
--   3. CONTRACT 1 (REFUSALS STAY REFUSALS): UNKNOWN / BLOCKED never fabricate
--      bars; ORDER verdicts never fabricate `%` bars.
--   4. CONTRACT 2 (FAIL-CLOSED IN COMBAT): `InspectLink` / `InspectHovered` /
--      `InspectCursor` never call `_inspectPair` in combat; `InspectLink(nil)`
--      returns a read-only copy of the last proof when available.
--   5. ZERO INLINE RGB/HEX/TEXTURE LITERALS: pure logic only.

local _, pkg = ...
pkg = pkg or rawget(_G, "MightiePack") or {}

local PI = {}
pkg.ProofInspector = PI
_G.MightiePackProofInspector = PI

local SYNERGY_THRESHOLD = 0.001
local A2_GAIN_FLOOR = 0.005
local ARB_FLOOR = 0.01
local ZERO_EPS = 1e-9
local BAR_EPS = 1e-6

local CONTEXT_ORDER = { "leveling", "dungeon", "raid" }
local CONTEXT_LABELS = {
  leveling = "Leveling",
  dungeon = "Dungeon",
  raid = "Raid",
}

local WEAPON_KEYS = {
  WeaponDps = true,
  RangedDps = true,
  WeaponSpeed = true,
  WandDps = true,
}

local ARB_WORDS = {
  Intellect = true,
  Spirit = true,
  Healing = true,
  MP5 = true,
  Stamina = true,
  Armor = true,
}

local ARB_PRICED = {
  Intellect = true,
  Spirit = true,
  Healing = true,
  MP5 = true,
}

local _lastProof = nil
local _panelHandler = nil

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

local function inCombat()
  if type(pkg.InCombat) == "function" then
    local ok, res = pcall(pkg.InCombat)
    if not ok or res then return true end
    return false
  end
  local icl = rawget(_G, "InCombatLockdown")
  if type(icl) == "function" then
    local ok, res = pcall(icl)
    if not ok or res then return true end
  end
  local uac = rawget(_G, "UnitAffectingCombat")
  if type(uac) == "function" then
    local ok, res = pcall(uac, "player")
    if not ok or res then return true end
  end
  return false
end

local function shallowCopy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- ── Settings & handler ────────────────────────────────────────────────────
function PI.Enabled()
  local db = rawget(_G, "MightiePackDB")
  if type(db) == "table" and db.proofInspector == false then
    return false
  end
  return true
end

function PI.SetEnabled(on)
  local db = rawget(_G, "MightiePackDB")
  if type(db) ~= "table" then
    db = {}
    _G.MightiePackDB = db
  end
  db.proofInspector = (on ~= false)
end

function PI.LastProof()
  return _lastProof
end

function PI.SetPanelHandler(fn)
  if type(fn) == "function" or fn == nil then
    _panelHandler = fn
  end
end

local function notifyPanel(proof)
  if type(_panelHandler) == "function" then
    pcall(_panelHandler, proof)
  end
end

-- ── Pure formatting & metadata helpers ────────────────────────────────────
local function modelsTable()
  local m = type(pkg) == "table" and pkg.Models or nil
  if type(m) == "table" then return m end
  local mp = rawget(_G, "MightiePack")
  if type(mp) == "table" and type(mp.Models) == "table" then
    return mp.Models
  end
  return nil
end

local function getVerdictEvidence()
  local m = modelsTable()
  if type(m) == "table" and type(m.VerdictEvidence) == "table" then
    return m.VerdictEvidence
  end
  return nil
end

local function evaluateEvidence(snapshot, isShieldSwap)
  local VE = getVerdictEvidence()
  if VE == nil or type(VE.Evaluate) ~= "function" then return nil end
  local d = type(snapshot) == "table" and type(snapshot.detail) == "table" and snapshot.detail or nil
  local ok, ev = pcall(VE.Evaluate, {
    verdict = type(snapshot) == "table" and snapshot.verdict or nil,
    reason = type(snapshot) == "table" and snapshot.reason or nil,
    detail = d,
    spec = type(snapshot) == "table" and snapshot.spec or nil,
    totals = type(snapshot) == "table" and snapshot.totals or nil,
    candStats = type(snapshot) == "table" and snapshot.candStats or nil,
    eqStats = type(snapshot) == "table" and snapshot.eqStats or nil,
    slotWord = type(snapshot) == "table" and snapshot.slotWord or nil,
    isWeapon = type(snapshot) == "table" and snapshot.isWeapon == true or false,
    isShieldSwap = (isShieldSwap == true) or (d ~= nil and d.shieldGiveUp ~= nil),
  })
  if ok and type(ev) == "table" then return ev end
  return nil
end

local function getTieBreak()
  local m = modelsTable()
  if type(m) == "table" and type(m.TieBreak) == "table" then return m.TieBreak end
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.tieBreak) == "table" then return V.tieBreak end
  return nil
end

local function formatTieBreakHeadline(tb)
  if type(tb) ~= "table" then return nil end
  local TB = getTieBreak()
  if type(TB) == "table" and type(TB.formatHeadline) == "function" then
    local ok, h = pcall(TB.formatHeadline, tb, { compact = true })
    if ok and type(h) == "string" and h ~= "" then return h end
  end
  local w = (type(tb.winnerItem) == "string" and tb.winnerItem ~= "")
    and tb.winnerItem
    or ((tb.winner == "candidate") and "candidate" or "equipped item")
  local action = (tb.winner == "candidate") and ("lean: " .. w) or ("keep " .. w)
  return "About even \226\128\148 " .. action
end

local function statLabel(word)
  if type(word) ~= "string" then return tostring(word) end
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then
    if type(V.orderStatLabel) == "function" then
      local ok, l = pcall(V.orderStatLabel, word)
      if ok and type(l) == "string" and l ~= "" then return l end
    end
    if type(V.statLabel) == "function" then
      local ok, l = pcall(V.statLabel, word)
      if ok and type(l) == "string" and l ~= "" then return l end
    end
  end
  return word
end

local function formatSignedNumber(n)
  if not num(n) then return "0" end
  local sign = n >= 0 and "+" or "-"
  local absVal = math.abs(n)
  if math.abs(absVal - math.floor(absVal + 0.5)) < 1e-6 then
    return string.format("%s%d", sign, math.floor(absVal + 0.5))
  end
  local s = string.format("%.2f", absVal):gsub("0+$", ""):gsub("%.$", "")
  return sign .. s
end

local function formatStatDelta(word, val)
  return formatSignedNumber(val) .. " " .. statLabel(word)
end

--- The worn side's enchant, said out loud (owner request, Dec 26 2026: the
--- panel leaned to the candidate and never said the worn item's readable
--- enchant was inside its numbers). snapshot.wornEnchant is a copy of the
--- part of the worn stats that came from a readable "Enchanted:" line —
--- already folded into the worn numbers before the % is computed, so this
--- is disclosure only: no verdict number moves. Empty/absent = no line; an
--- unreadable payload is not in wornEnchant (it stays in the ignored
--- channel) and is never reported twice.
local function buildWornEnchantLine(snapshot)
  if type(snapshot) ~= "table" then return nil end
  local ench = snapshot.wornEnchant
  if type(ench) ~= "table" then return nil end
  local words = {}
  for w, v in pairs(ench) do
    if type(w) == "string" and num(v) and math.abs(v) > ZERO_EPS then
      words[#words + 1] = w
    end
  end
  if #words == 0 then return nil end
  table.sort(words)
  local parts = {}
  for _, w in ipairs(words) do
    parts[#parts + 1] = formatStatDelta(w, ench[w])
  end
  local subject = "The worn item"
  if type(snapshot.wornName) == "string" and snapshot.wornName ~= "" then
    subject = "Worn " .. snapshot.wornName
  end
  return subject .. ": its enchant adds " .. table.concat(parts, ", ")
    .. " \226\128\148 counted in the numbers above."
end

local function formatFlatStats(stats)
  local out = {}
  if type(stats) ~= "table" then return out end
  local words = {}
  for w, v in pairs(stats) do
    if type(w) == "string" and num(v) and math.abs(v) > ZERO_EPS then
      words[#words + 1] = w
    end
  end
  table.sort(words)
  for _, w in ipairs(words) do
    out[#out + 1] = formatStatDelta(w, stats[w])
  end
  return out
end

local function resolveRoleLabel(spec)
  if type(spec) ~= "table" then return "Character" end
  if type(spec.label) == "string" and spec.label ~= "" then
    return spec.label
  end
  local base = (type(spec.profileLabel) == "string" and spec.profileLabel ~= "" and spec.profileLabel)
    or (type(spec.name) == "string" and spec.name ~= "" and spec.name)
    or nil
  local cls = (type(spec.classDisplay) == "string" and spec.classDisplay ~= "" and spec.classDisplay)
    or nil
  if base and cls then
    if base:lower():find(cls:lower(), 1, true) then
      return base
    end
    return base .. " " .. cls
  end
  if base then return base end
  if type(spec.weightsKey) == "string" and spec.weightsKey ~= "" then
    if cls then return spec.weightsKey .. " " .. cls end
    return spec.weightsKey
  end
  if type(spec.role) == "string" and spec.role ~= "" then
    if cls then return spec.role .. " " .. cls end
    return spec.role
  end
  return cls or (type(spec.class) == "string" and spec.class) or "Character"
end

local function resolveContext(snapshot, authority)
  local key = (type(authority) == "table" and type(authority.context) == "string" and CONTEXT_LABELS[authority.context] and authority.context)
    or (type(snapshot) == "table" and type(snapshot.spec) == "table" and type(snapshot.spec.context) == "string" and CONTEXT_LABELS[snapshot.spec.context] and snapshot.spec.context)
    or "leveling"
  return key, CONTEXT_LABELS[key] or "Leveling"
end

local function buildHistoricalNote(opts)
  if type(opts) ~= "table" or opts.source ~= "log" then return nil end
  local tail = opts.historicalVerdict
    and (" (logged verdict was: " .. tostring(opts.historicalVerdict) .. ")")
    or "."
  return "Re-inspected against current gear & spec" .. tail
end

local function baseProofTable(snapshot, opts, authority)
  local ctxKey, ctxLabel = resolveContext(snapshot, authority)
  local item = type(snapshot) == "table" and {
    link = snapshot.link,
    name = snapshot.name,
    icon = snapshot.icon,
    slotWord = snapshot.slotWord,
  } or {}
  local worn = type(snapshot) == "table" and {
    link = snapshot.wornLink,
    name = snapshot.wornName,
    icon = snapshot.wornIcon,
  } or {}
  return {
    mode = "REFUSAL",
    verdict = (type(snapshot) == "table" and snapshot.verdict) or "UNKNOWN",
    verdictWord = "Can't judge",
    reason = (type(snapshot) == "table" and type(snapshot.reason) == "string") and snapshot.reason or "",
    roleLabel = resolveRoleLabel(type(snapshot) == "table" and snapshot.spec or nil),
    contextKey = ctxKey,
    contextLabel = ctxLabel,
    item = item,
    worn = worn,
    dualSlots = type(snapshot) == "table" and snapshot.dualSlots or nil,
    activeSlot = type(snapshot) == "table" and snapshot.slot or nil,
    authorityKind = nil,
    margin = nil,
    band = nil,
    bandSource = nil,
    confidence = nil,
    evidence = nil,
    driving = nil,
    gate = nil,
    bars = {},
    residual = nil,
    unmeasured = {},
    channelBreakdown = nil,
    tankTracks = nil,
    calibration = nil,
    contextStrip = {},
    ladder = nil,
    refusal = nil,
    tieBreak = nil,
    wornEnchantLine = nil,
    historicalNote = buildHistoricalNote(opts),
    inCombatReadOnly = false,
  }
end

-- ── Gate & Context Strip helpers ──────────────────────────────────────────
local function gateOutcome(margin, band, gateKind)
  if not num(margin) or not num(band) then return "Sidegrade", 0, false end
  local gainFloor = math.max(band, (gateKind == "symmetric_1pct") and ARB_FLOOR or A2_GAIN_FLOOR)
  local lossFloor = (gateKind == "symmetric_1pct") and -gainFloor or -band
  if margin > gainFloor then
    return "Upgrade", 1, true
  elseif margin < lossFloor then
    return "Not an upgrade", -1, true
  end
  return "Sidegrade", 0, false
end

local function buildContextStrip(byContext, activeMargin, activeBand, gateKind)
  local strip = {}
  if type(byContext) ~= "table" then return strip end
  local _, activeSign, activeDecisive = gateOutcome(activeMargin, activeBand, gateKind)
  for _, key in ipairs(CONTEXT_ORDER) do
    local entry = byContext[key]
    if type(entry) == "table" and num(entry.margin) and num(entry.band) then
      local vWord, ctxSign, ctxDecisive = gateOutcome(entry.margin, entry.band, gateKind)
      local flipped = (ctxSign ~= activeSign) and ctxDecisive and activeDecisive
      strip[#strip + 1] = {
        key = key,
        label = CONTEXT_LABELS[key] or key,
        margin = entry.margin,
        band = entry.band,
        verdictWord = vWord,
        flipped = flipped,
      }
    end
  end
  return strip
end

-- ── Calibration status ────────────────────────────────────────────────────
local function buildCalibration(bandSource, confidence, totals)
  local src = type(bandSource) == "string" and bandSource or nil
  local lowSrc = src and src:lower() or ""
  local negatedMeasured = lowSrc:find("unmeasured", 1, true)
    or lowSrc:find("not client-measured", 1, true)
    or lowSrc:find("not measured", 1, true)
  if not negatedMeasured and (lowSrc:find("measured", 1, true) or lowSrc:find("truth", 1, true)) then
    return {
      status = "calibrated",
      text = "Narrow band: calibrated on this character (±2% measurement floor).",
      canOpenSettings = false,
    }
  end
  local uncalPattern = lowSrc:find("level", 1, true)
    or lowSrc:find("intcrit", 1, true)
    or lowSrc:find("int->crit", 1, true)
    or lowSrc:find("agicrit", 1, true)
    or lowSrc:find("agi->crit", 1, true)
    or lowSrc:find("agidodge", 1, true)
    or lowSrc:find("agi->dodge", 1, true)
    or lowSrc:find("spperint", 1, true)
    or lowSrc:find("apperint", 1, true)
    or lowSrc:find("spirit", 1, true)
  local hasTruth = type(totals) == "table" and type(totals.truth) == "table" and next(totals.truth) ~= nil
  if uncalPattern or (confidence == "low" and not hasTruth) then
    return {
      status = "uncalibrated",
      text = "Wide band: " .. tostring(bandSource or "character scaling")
        .. " is estimated — open Calibration in Pack Settings to measure it on this character.",
      canOpenSettings = true,
    }
  end
  return {
    status = "model",
    text = "Band reflects model sensitivity (" .. tostring(bandSource or "assumptions") .. ").",
    canOpenSettings = false,
  }
end

-- ── Weapon & mode resolution ──────────────────────────────────────────────
local function detectWeaponDetails(snapshot)
  local candStats = type(snapshot.candStats) == "table" and snapshot.candStats or {}
  local eqStats = type(snapshot.eqStats) == "table" and snapshot.eqStats or {}
  local wm = type(snapshot.weaponMeta) == "table" and snapshot.weaponMeta or nil
  local slotWord = type(snapshot.slotWord) == "string" and snapshot.slotWord:lower() or ""
  local equipLoc = type(snapshot.equipLoc) == "string" and snapshot.equipLoc or ""
  local candSlot, candFam = nil, nil
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.weaponType) == "function" and type(snapshot.candLines) == "table" then
    local ok, s, f = pcall(V.weaponType, snapshot.candLines)
    if ok then candSlot, candFam = s, f end
  end

  local isWand = (slotWord == "wand")
    or (candFam == "wand")
    or (candStats.WandDps ~= nil)
    or (eqStats.WandDps ~= nil)

  local isThrown = (slotWord == "thrown")
    or (equipLoc == "INVTYPE_THROWN")
    or (candFam == "thrown")

  local isRanged = (not isWand and not isThrown)
    and (slotWord == "ranged" or slotWord == "bow" or slotWord == "gun" or slotWord == "crossbow"
      or equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT"
      or candSlot == "ranged" or snapshot.slot == 18)

  local isOffHandWeapon = snapshot.isWeapon == true and (
    slotWord == "off hand weapon"
    or (wm and wm.isOffHand == true)
    or (snapshot.slot == 17)
    or (equipLoc == "INVTYPE_WEAPONOFFHAND")
  )

  local is2H = (wm and wm.is2H == true)
    or (slotWord == "two-hand")
    or (equipLoc == "INVTYPE_2HWEAPON")
    or (candSlot == "two-hand")

  local eqIsDagger = wm and wm.eqIsDagger == true or false
  local candIsDagger = wm and wm.candIsDagger == true or false

  local weaponDiffers = (eqIsDagger ~= candIsDagger)
  if not weaponDiffers then
    for k in pairs(WEAPON_KEYS) do
      local dv = (num(candStats[k]) and candStats[k] or 0) - (num(eqStats[k]) and eqStats[k] or 0)
      if math.abs(dv) > ZERO_EPS then
        weaponDiffers = true
        break
      end
    end
  end

  return {
    isWand = isWand,
    isThrown = isThrown,
    isRanged = isRanged,
    isOffHandWeapon = isOffHandWeapon,
    is2H = is2H,
    eqIsDagger = eqIsDagger,
    candIsDagger = candIsDagger,
    weaponDiffers = weaponDiffers,
    slotWord = slotWord,
    candFam = candFam,
  }
end

local function resolveAuthoritySlotWord(snapshot, winfo)
  if winfo.isWand then return "wand" end
  if winfo.isThrown then return "thrown" end
  if winfo.isRanged then
    if winfo.candFam == "bow" or winfo.candFam == "gun" or winfo.candFam == "crossbow" then
      return winfo.candFam
    end
    if winfo.slotWord == "bow" or winfo.slotWord == "gun" or winfo.slotWord == "crossbow" then
      return winfo.slotWord
    end
    return "bow"
  end
  if snapshot.isWeapon == true then
    if winfo.isOffHandWeapon then return "off hand weapon" end
    if winfo.is2H then return "two-hand" end
    if winfo.slotWord ~= "" then return winfo.slotWord end
    return "main hand"
  end
  if winfo.slotWord ~= "" then return winfo.slotWord end
  return snapshot.slotWord
end

local function deriveModes(authorityKind, snapshot, winfo, eqStats, Models)
  local spec = type(snapshot.spec) == "table" and snapshot.spec or {}
  local eqDps = num(eqStats.WeaponDps) and eqStats.WeaponDps or (num(eqStats.RangedDps) and eqStats.RangedDps or nil)
  local eqSpeed = num(eqStats.WeaponSpeed) and eqStats.WeaponSpeed or nil
  local eqWandDps = num(eqStats.WandDps) and eqStats.WandDps or (num(eqStats.WeaponDps) and eqStats.WeaponDps or nil)
  local effSlotWord = resolveAuthoritySlotWord(snapshot, winfo)
  local weaponMeta = {
    is2H = winfo.is2H,
    eqIsDagger = winfo.eqIsDagger,
    candIsDagger = winfo.candIsDagger,
  }

  if authorityKind == "physical" then
    local PA = Models and Models.PhysicalAuthority or nil
    local base = (PA and type(PA.ModeForSlot) == "function")
      and PA.ModeForSlot(spec, effSlotWord, weaponMeta)
      or {}
    local fullMode = shallowCopy(base)
    if fullMode.modeledWeapon == true then
      local wornWeapon = (eqDps or eqSpeed) and { dps = eqDps, speed = eqSpeed } or nil
      if wornWeapon then
        fullMode.wornWeapon = wornWeapon
      end
      local Phys = Models and Models.Physical or nil
      local prof = nil
      if Phys and type(Phys.profileFor) == "function" then
        local ok, p = pcall(Phys.profileFor, spec)
        if ok and type(p) == "table" then prof = p end
      end
      if type(prof) == "table" and prof.weapon1A == true and not winfo.isWand then
        fullMode.isDagger = false
        fullMode.eqIsDagger = winfo.eqIsDagger
        fullMode.candIsDagger = winfo.candIsDagger
        local statMode = shallowCopy(fullMode)
        statMode.candIsDagger = winfo.eqIsDagger
        statMode.isDagger = winfo.eqIsDagger
        return fullMode, statMode
      end
    end
    return fullMode, nil
  end

  if authorityKind == "caster" or authorityKind == "healer" then
    local Auth = (authorityKind == "caster")
      and (Models and Models.CasterAuthority or nil)
      or (Models and Models.HealerAuthority or nil)
    local base = (Auth and type(Auth.ModeForSlot) == "function")
      and Auth.ModeForSlot(spec, effSlotWord)
      or {}
    local fullMode = shallowCopy(base)
    if fullMode.wand == true and eqWandDps then
      fullMode.wornWand = { dps = eqWandDps }
    end
    return fullMode, nil
  end

  if authorityKind == "tank" then
    local TA = Models and Models.TankAuthority or nil
    local base = (TA and type(TA.ModeForSlot) == "function")
      and TA.ModeForSlot(spec, effSlotWord, weaponMeta)
      or {}
    local tankMode = type(base.tankMode) == "table" and shallowCopy(base.tankMode) or {}
    local threatMode = type(base.threatMode) == "table" and shallowCopy(base.threatMode) or nil
    if (tankMode.modeledWeapon == true or (threatMode and threatMode.modeledWeapon == true))
      and (eqDps or eqSpeed) then
      local wornWeapon = { dps = eqDps, speed = eqSpeed }
      if tankMode.modeledWeapon == true then tankMode.wornWeapon = wornWeapon end
      if threatMode and threatMode.modeledWeapon == true then threatMode.wornWeapon = wornWeapon end
    end
    return {
      tankMode = tankMode,
      threatMode = threatMode,
    }, nil
  end

  return nil, nil
end

-- ── Ablation engine ───────────────────────────────────────────────────────
local function computeDeltas(candStats, eqStats, detail)
  local totalDelta, itemDelta = {}, {}
  local seen = {}
  for _, tbl in ipairs({ candStats, eqStats }) do
    if type(tbl) == "table" then
      for w in pairs(tbl) do
        if type(w) == "string" and not seen[w] then
          seen[w] = true
          local cv = num(candStats and candStats[w]) and candStats[w] or 0
          local ev = num(eqStats and eqStats[w]) and eqStats[w] or 0
          local d = cv - ev
          if math.abs(d) > ZERO_EPS then
            totalDelta[w] = d
          end
        end
      end
    end
  end

  local setBonus = type(detail) == "table" and type(detail.setBonus) == "table"
    and type(detail.setBonus.stats) == "table" and detail.setBonus or nil
  local setDelta = setBonus and setBonus.stats or nil

  for w, d in pairs(totalDelta) do
    local sd = (setDelta and num(setDelta[w])) and setDelta[w] or 0
    local rem = d - sd
    if math.abs(rem) > ZERO_EPS then
      itemDelta[w] = rem
    end
  end
  if setDelta then
    for w, sd in pairs(setDelta) do
      if type(w) == "string" and num(sd) and totalDelta[w] == nil then
        local rem = -sd
        if math.abs(rem) > ZERO_EPS then
          itemDelta[w] = rem
        end
      end
    end
  end

  return totalDelta, itemDelta, setBonus, setDelta
end

local function formatWeaponDeltaText(weaponDelta, winfo, authorityKind)
  local parts = {}
  if num(weaponDelta.WandDps) and math.abs(weaponDelta.WandDps) > ZERO_EPS then
    parts[#parts + 1] = formatSignedNumber(weaponDelta.WandDps) .. " Wand DPS"
  end
  local dps = num(weaponDelta.WeaponDps) and weaponDelta.WeaponDps
    or (num(weaponDelta.RangedDps) and weaponDelta.RangedDps or nil)
  if dps and math.abs(dps) > ZERO_EPS then
    parts[#parts + 1] = formatSignedNumber(dps) .. " DPS"
  end
  if num(weaponDelta.WeaponSpeed) and math.abs(weaponDelta.WeaponSpeed) > ZERO_EPS then
    parts[#parts + 1] = formatSignedNumber(weaponDelta.WeaponSpeed) .. " spd"
  end
  if authorityKind == "physical" and winfo.eqIsDagger ~= winfo.candIsDagger then
    parts[#parts + 1] = winfo.candIsDagger and "Non-dagger -> Dagger" or "Dagger -> Non-dagger"
  end
  return table.concat(parts, ", ")
end

local function ablateTrack(scorer, statScorer, itemDelta, setBonus, setDelta, winfo, isWeaponMode, headlineMargin, authorityKind)
  local bars = {}
  if type(scorer) ~= "table" or type(scorer.evaluateDelta) ~= "function" then
    return bars, headlineMargin
  end
  local sScorer = statScorer or scorer
  local pricedWords = type(sScorer.pricedWords) == "table" and sScorer.pricedWords or {}

  local statWords = {}
  local weaponDelta = {}
  local daggerSwap = (authorityKind == "physical") and (winfo.eqIsDagger ~= winfo.candIsDagger)
  local hasWeaponMove = isWeaponMode and daggerSwap
  for w, d in pairs(itemDelta) do
    if WEAPON_KEYS[w] then
      weaponDelta[w] = d
      hasWeaponMove = true
    elseif pricedWords[w] == true then
      statWords[#statWords + 1] = w
    end
  end

  local statBars = {}
  for _, w in ipairs(statWords) do
    local ok, res = pcall(sScorer.evaluateDelta, { [w] = itemDelta[w] })
    if ok and type(res) == "table" and num(res.margin) and math.abs(res.margin) >= BAR_EPS then
      local barNote = nil
      if authorityKind == "tank" and w == "HP5" then
        local Models = modelsTable()
        barNote = (Models and type(Models.Tank) == "table" and Models.Tank.HP5_PROOF_NOTE)
          or "Sustained only (TTD, zero EH burst credit): measured rate HP5/5 HP/s (wowsims/forever PR #655), declared 60 s sustained window"
      end
      statBars[#statBars + 1] = {
        kind = "stat",
        word = w,
        label = statLabel(w),
        delta = itemDelta[w],
        deltaText = formatStatDelta(w, itemDelta[w]),
        margin = res.margin,
        note = barNote,
      }
    end
  end

  table.sort(statBars, function(a, b)
    local aa, ab = math.abs(a.margin), math.abs(b.margin)
    if aa ~= ab then return aa > ab end
    return tostring(a.word) < tostring(b.word)
  end)

  for i = 1, #statBars do
    bars[#bars + 1] = statBars[i]
  end

  if isWeaponMode and hasWeaponMove then
    local okW, wres = pcall(scorer.evaluateDelta, weaponDelta)
    if okW and type(wres) == "table" and num(wres.margin) and (math.abs(wres.margin) >= BAR_EPS or daggerSwap) then
      bars[#bars + 1] = {
        kind = "weapon",
        word = "WeaponProfile",
        label = "Weapon profile (DPS / speed)",
        delta = nil,
        deltaText = formatWeaponDeltaText(weaponDelta, winfo, authorityKind),
        margin = wres.margin,
        note = daggerSwap and "Includes weapon normalization shift" or nil,
      }
    end
  end

  if setBonus and type(setDelta) == "table" then
    local okS, sres = pcall(sScorer.evaluateDelta, setDelta)
    local setMargin = (okS and type(sres) == "table" and num(sres.margin)) and sres.margin or 0
    bars[#bars + 1] = {
      kind = "setbonus",
      word = "SetBonus",
      label = string.format("%s (%d) %s",
        setBonus.direction == "lost" and "Breaks" or "Activates",
        setBonus.tier or 0,
        setBonus.setName or "Set"),
      delta = nil,
      deltaText = setBonus.statText or "",
      margin = setMargin,
      note = nil,
    }
  end

  local sumBars = 0
  for i = 1, #bars do
    sumBars = sumBars + (bars[i].margin or 0)
  end
  local residual = (num(headlineMargin) and (headlineMargin - sumBars)) or 0
  if math.abs(residual) >= SYNERGY_THRESHOLD then
    bars[#bars + 1] = {
      kind = "synergy",
      word = "Synergy",
      label = "Stat synergy / interaction",
      delta = nil,
      deltaText = "",
      margin = residual,
      note = (authorityKind == "healer" or authorityKind == "arbitration")
        and "Time vs. mana cap interaction"
        or "Combined stat scaling",
    }
  end

  return bars, residual
end

local function buildArbitrationBase(eqStats)
  local base = {}
  if type(eqStats) ~= "table" then return base end
  for w in pairs(ARB_WORDS) do
    if num(eqStats[w]) and eqStats[w] ~= 0 then
      base[w] = eqStats[w]
    end
  end
  if num(eqStats.SpellPower) and eqStats.SpellPower ~= 0 then
    base.Healing = (base.Healing or 0) + eqStats.SpellPower
  end
  return base
end

local function ablateArbitration(Arb, snapshot, itemDelta, setBonus, setDelta, headlineMargin)
  local bars = {}
  if type(Arb) ~= "table" or type(Arb.judge) ~= "function" then
    return bars, headlineMargin
  end
  local eqStats = type(snapshot.eqStats) == "table" and snapshot.eqStats or {}
  local arbEq = buildArbitrationBase(eqStats)

  -- Fold SpellPower delta into Healing delta when Arbitration runs via healerView
  local arbItemDelta = shallowCopy(itemDelta)
  if num(arbItemDelta.SpellPower) then
    arbItemDelta.Healing = (arbItemDelta.Healing or 0) + arbItemDelta.SpellPower
    arbItemDelta.SpellPower = nil
  end

  local statBars = {}
  for w in pairs(ARB_PRICED) do
    local d = arbItemDelta[w]
    if num(d) and math.abs(d) > ZERO_EPS then
      local singleCand = shallowCopy(arbEq)
      singleCand[w] = (singleCand[w] or 0) + d
      local ok, res = pcall(Arb.judge, singleCand, arbEq, snapshot.spec, snapshot.totals)
      if ok and type(res) == "table" and num(res.margin) and math.abs(res.margin) >= BAR_EPS then
        statBars[#statBars + 1] = {
          kind = "stat",
          word = w,
          label = statLabel(w),
          delta = d,
          deltaText = formatStatDelta(w, d),
          margin = res.margin,
          note = nil,
        }
      end
    end
  end

  table.sort(statBars, function(a, b)
    local aa, ab = math.abs(a.margin), math.abs(b.margin)
    if aa ~= ab then return aa > ab end
    return tostring(a.word) < tostring(b.word)
  end)
  for i = 1, #statBars do
    bars[#bars + 1] = statBars[i]
  end

  if setBonus and type(setDelta) == "table" then
    local singleCand = shallowCopy(arbEq)
    for w, sd in pairs(setDelta) do
      local targetWord = (w == "SpellPower") and "Healing" or w
      if ARB_WORDS[targetWord] and num(sd) then
        singleCand[targetWord] = (singleCand[targetWord] or 0) + sd
      end
    end
    local okS, sres = pcall(Arb.judge, singleCand, arbEq, snapshot.spec, snapshot.totals)
    local setMargin = (okS and type(sres) == "table" and num(sres.margin)) and sres.margin or 0
    bars[#bars + 1] = {
      kind = "setbonus",
      word = "SetBonus",
      label = string.format("%s (%d) %s",
        setBonus.direction == "lost" and "Breaks" or "Activates",
        setBonus.tier or 0,
        setBonus.setName or "Set"),
      delta = nil,
      deltaText = setBonus.statText or "",
      margin = setMargin,
      note = nil,
    }
  end

  local sumBars = 0
  for i = 1, #bars do
    sumBars = sumBars + (bars[i].margin or 0)
  end
  local residual = (num(headlineMargin) and (headlineMargin - sumBars)) or 0
  if math.abs(residual) >= SYNERGY_THRESHOLD then
    bars[#bars + 1] = {
      kind = "synergy",
      word = "Synergy",
      label = "Stat synergy / interaction",
      delta = nil,
      deltaText = "",
      margin = residual,
      note = "Time vs. mana cap interaction",
    }
  end

  return bars, residual
end

local function collectUnmeasured(ignoredList, totalDelta, candStats, eqStats, authorityKind)
  local out, seen = {}, {}
  local function addWord(w)
    if type(w) ~= "string" or seen[w] then return end
    seen[w] = true
    local d = totalDelta and totalDelta[w]
    if num(d) and math.abs(d) > ZERO_EPS then
      out[#out + 1] = formatStatDelta(w, d)
    else
      out[#out + 1] = statLabel(w)
    end
  end

  if type(ignoredList) == "table" then
    for _, w in ipairs(ignoredList) do
      addWord(w)
    end
  end

  if authorityKind == "arbitration" and type(totalDelta) == "table" then
    for _, w in ipairs({ "Stamina", "Armor" }) do
      if num(totalDelta[w]) and math.abs(totalDelta[w]) > ZERO_EPS then
        addWord(w)
      end
    end
  elseif authorityKind == "healer" and type(candStats) == "table" and type(eqStats) == "table" then
    -- Standalone/excess SpellDamage is already reported in auth.ignored if moved;
    -- if somehow absent from auth.ignored when excess > 0, ensure it is named.
    local cExcess = math.max(0, (num(candStats.SpellDamage) and candStats.SpellDamage or 0) - (num(candStats.Healing) and candStats.Healing or 0))
    local eExcess = math.max(0, (num(eqStats.SpellDamage) and eqStats.SpellDamage or 0) - (num(eqStats.Healing) and eqStats.Healing or 0))
    if math.abs(cExcess - eExcess) > ZERO_EPS and not seen.SpellDamage then
      addWord("SpellDamage")
    end
  end
  return out
end

-- ── Tank deciding track resolution ────────────────────────────────────────
local function resolveTankDecidingTrack(ta)
  local posture = type(ta.posture) == "string" and ta.posture or "balanced"
  local sState = type(ta.survival) == "table" and ta.survival.state or "neu"
  local tState = type(ta.threat) == "table" and ta.threat.state or "neu"
  local upgrade = ta.upgrade == true

  if posture == "balanced" then
    if sState == "pos" and tState == "neg" and not upgrade then
      return "threat"
    end
    return "survival"
  elseif posture == "threat-first" then
    if sState == "pos" and tState == "neg" and not upgrade then
      return "threat"
    end
    if sState == "neu" and tState == "pos" and upgrade then
      return "threat"
    end
    if ta.dominance == "upgrade" and upgrade then
      local sMargin = type(ta.survival) == "table" and num(ta.survival.margin) and ta.survival.margin or 0
      local tMargin = type(ta.threat) == "table" and num(ta.threat.margin) and ta.threat.margin or 0
      if sMargin <= 1e-6 and tMargin > 1e-6 then
        return "threat"
      end
    end
    return "survival"
  end
  return "survival"
end

-- ── Mode builders ─────────────────────────────────────────────────────────
local function buildRefusalProof(snapshot, opts)
  local proof = baseProofTable(snapshot, opts, nil)
  proof.mode = "REFUSAL"
  proof.verdict = (type(snapshot) == "table" and snapshot.verdict) or "UNKNOWN"
  proof.verdictWord = "Can't judge"
  proof.bars = {}
  proof.refusal = {
    headline = (proof.verdict == "BLOCKED") and "Blocked by rule" or "Can't judge this item",
    gateReason = (type(snapshot) == "table" and type(snapshot.reason) == "string" and snapshot.reason ~= "")
      and snapshot.reason or "Unmodeled item effect.",
    parsedStats = formatFlatStats(type(snapshot) == "table" and snapshot.candStats or nil),
  }
  return proof
end

local function buildOrderProof(snapshot, opts)
  local proof = baseProofTable(snapshot, opts, nil)
  proof.mode = "ORDER"
  proof.bars = {}
  local v = snapshot.verdict
  local d = type(snapshot.detail) == "table" and snapshot.detail or {}
  local tieBreak = (type(d.tieBreak) == "table") and d.tieBreak or nil
  proof.tieBreak = tieBreak

  if type(tieBreak) == "table" and v == "NOT_UPGRADE" then
    proof.verdictWord = formatTieBreakHeadline(tieBreak) or "Not an upgrade"
  elseif v == "UPGRADE" then
    proof.verdictWord = "Upgrade"
  elseif v == "TRADE_OFF" then
    proof.verdictWord = "Trade-off"
  else
    proof.verdictWord = "Not an upgrade"
  end

  local fallbackWhy = (type(d.physicalFallback) == "table" and d.physicalFallback.why)
    or (type(d.casterFallback) == "table" and d.casterFallback.why)
    or (type(d.healerFallback) == "table" and d.healerFallback.why)
    or (type(d.tankFallback) == "table" and d.tankFallback.why)
    or (type(d.arbitration) == "table" and d.arbitration.declined and d.arbitration.why)
    or "Evaluated by stat priority order."

  -- THE LADDER SHOWN IS THE LADDER THAT JUDGED THE PAIR (card t_3086d661).
  -- `snapshot.spec.order` is the legacy class-role order the caller's
  -- buildSpec fills from Verdict.classRoleOrder — three words (PALADIN melee:
  -- Strength > Intellect > Stamina), with no rung for Spell Damage, Crit,
  -- Haste or Weapon Skill. An order-only verdict is walked on the WEIGHTS KIT
  -- in force (Verdict.profileFor(spec).tiers), so a panel that printed
  -- spec.order showed a ladder that had not decided anything: a Shockadin
  -- pair decided by Spell Damage, or a paladin pair decided by Crit, against
  -- a three-word ladder that names neither. Read the kit's own tiers here and
  -- fall back to spec.order only when no kit resolves (a synthetic snapshot,
  -- a class with no weights table).
  local orderCopy, wordOrder = {}, {}
  local profile = nil
  do
    local V = rawget(_G, "Verdict")
    if type(V) == "table" and type(V.profileFor) == "function"
      and type(snapshot.spec) == "table" then
      local okP, p = pcall(V.profileFor, snapshot.spec)
      if okP and type(p) == "table" then profile = p end
    end
  end
  if type(profile) == "table" and type(profile.tiers) == "table" then
    for _, tier in ipairs(profile.tiers) do
      if type(tier) == "table" then
        if type(tier.name) == "string" and tier.name ~= "" then
          orderCopy[#orderCopy + 1] = tier.name
        end
        for _, w in ipairs(type(tier.stats) == "table" and tier.stats or {}) do
          if type(w) == "string" then wordOrder[#wordOrder + 1] = w end
        end
      end
    end
  end
  if #orderCopy == 0 and type(snapshot.spec) == "table" and type(snapshot.spec.order) == "table" then
    for _, w in ipairs(snapshot.spec.order) do
      orderCopy[#orderCopy + 1] = tostring(w)
      wordOrder[#wordOrder + 1] = tostring(w)
    end
  end

  local gains, losses = {}, {}
  if type(d.sized) == "table" and (type(d.sized.gains) == "table" or type(d.sized.losses) == "table") then
    for _, g in ipairs(d.sized.gains or {}) do
      gains[#gains + 1] = { word = g.word, label = g.label or statLabel(g.word), amount = g.amount }
    end
    for _, l in ipairs(d.sized.losses or {}) do
      losses[#losses + 1] = { word = l.word, label = l.label or statLabel(l.word), amount = l.amount }
    end
  else
    local candStats = type(snapshot.candStats) == "table" and snapshot.candStats or {}
    local eqStats = type(snapshot.eqStats) == "table" and snapshot.eqStats or {}
    local seen = {}
    local function pushStat(w)
      if type(w) ~= "string" or seen[w] then return end
      seen[w] = true
      local delta = (num(candStats[w]) and candStats[w] or 0) - (num(eqStats[w]) and eqStats[w] or 0)
      if math.abs(delta) > ZERO_EPS then
        local row = { word = w, label = statLabel(w), amount = math.abs(delta) }
        if delta > 0 then gains[#gains + 1] = row else losses[#losses + 1] = row end
      end
    end
    for _, w in ipairs(wordOrder) do pushStat(w) end
    local rest = {}
    for _, tbl in ipairs({ candStats, eqStats }) do
      for w in pairs(tbl) do
        if type(w) == "string" and not seen[w] then rest[#rest + 1] = w end
      end
    end
    table.sort(rest)
    for _, w in ipairs(rest) do pushStat(w) end
  end

  local rules = {}
  if type(d.decidedByLabel) == "string" and d.decidedByLabel ~= "" then
    rules[#rules + 1] = "Decided by " .. d.decidedByLabel
  elseif type(d.decidedBy) == "string" and d.decidedBy ~= "" then
    -- The bare deciding tier name (card t_3086d661): an order verdict's
    -- decidedBy is the tier that decided the pair ("Spell Damage", "Crit"),
    -- and the panel must say so — a labelled decider (Champion of the Light)
    -- still wins above, and decidedByLabel stays nil everywhere else.
    rules[#rules + 1] = "Decided by " .. d.decidedBy
  end
  if type(d.lopsidedNote) == "string" and d.lopsidedNote ~= "" then
    rules[#rules + 1] = d.lopsidedNote
  end
  if type(d.minorNote) == "string" and d.minorNote ~= "" then
    rules[#rules + 1] = d.minorNote
  end
  if type(d.enchantNote) == "string" and d.enchantNote ~= "" then
    rules[#rules + 1] = d.enchantNote
  end
  if d.poolFenced ~= nil and d.poolFenced ~= false then
    if type(d.poolFenced) == "string" then
      rules[#rules + 1] = d.poolFenced
    elseif type(d.poolFenced) == "table" and #d.poolFenced > 0 then
      for _, f in ipairs(d.poolFenced) do
        if type(f) == "table" and f.word then
          rules[#rules + 1] = "Pool fence on " .. statLabel(f.word)
            .. " (" .. tostring(f.loss or "?") .. " / " .. tostring(f.pool or "?") .. ")"
        end
      end
    else
      rules[#rules + 1] = "Pool fence applied"
    end
  end
  if d.mirrorFenced ~= nil and d.mirrorFenced ~= false then
    if type(d.mirrorFenced) == "string" then
      rules[#rules + 1] = d.mirrorFenced
    elseif type(d.mirrorFenced) == "table" and type(d.mirrorFenced.word) == "string" then
      rules[#rules + 1] = "Mirror fence on " .. statLabel(d.mirrorFenced.word)
    else
      rules[#rules + 1] = "Mirror fence applied"
    end
  end
  if type(d.setBonus) == "table" then
    local sb = d.setBonus
    local verb = (sb.direction == "lost") and "Breaks" or "Completes"
    local text = string.format("%s (%d) %s", verb, sb.tier or 0, sb.setName or "Set")
    if type(sb.statText) == "string" and sb.statText ~= "" then
      text = text .. ": " .. sb.statText
    end
    rules[#rules + 1] = text
  end
  if d.poolFloor ~= nil and d.poolFloor ~= false then
    if type(d.poolFloor) == "string" then
      rules[#rules + 1] = "Pool floor applied on " .. statLabel(d.poolFloor)
    else
      rules[#rules + 1] = "Pool floor applied"
    end
  end
  if type(d.speedNote) == "string" and d.speedNote ~= "" then
    rules[#rules + 1] = d.speedNote
  end
  if type(d.caveat) == "string" and d.caveat ~= "" then
    rules[#rules + 1] = d.caveat
  end
  local w0Notes = type(snapshot.w0Notes) == "table" and snapshot.w0Notes
    or (type(d.w0Notes) == "table" and d.w0Notes or nil)
  if type(w0Notes) == "table" then
    for _, note in ipairs(w0Notes) do
      if type(note) == "string" and note ~= "" then
        rules[#rules + 1] = note
      end
    end
  end

  proof.ladder = {
    fallbackWhy = fallbackWhy,
    order = orderCopy,
    gains = gains,
    losses = losses,
    rules = rules,
  }
  local ev = evaluateEvidence(snapshot, d.shieldGiveUp ~= nil)
  proof.evidence = ev
  if ev ~= nil and ev.tier ~= nil then
    proof.confidence = ev.tier
  end
  return proof
end

local function prepareSingleTrackScorers(authorityKind, snapshot, fullMode, statMode, Models)
  if not Models then return nil, nil end
  local modName = (authorityKind == "physical" and "Physical")
    or (authorityKind == "caster" and "Caster")
    or (authorityKind == "healer" and "Healer")
    or nil
  local mod = modName and Models[modName] or nil
  if type(mod) ~= "table" or type(mod.prepareScorer) ~= "function" then
    return nil, nil
  end
  local okF, fullScorer = pcall(mod.prepareScorer, snapshot.spec, snapshot.totals, fullMode)
  if not okF or type(fullScorer) ~= "table" then fullScorer = nil end

  local statScorer = fullScorer
  if statMode ~= nil then
    local okS, sScorer = pcall(mod.prepareScorer, snapshot.spec, snapshot.totals, statMode)
    if okS and type(sScorer) == "table" then
      statScorer = sScorer
    end
  end
  return fullScorer, statScorer
end

local function buildModeledProof(snapshot, opts, authorityKind, auth)
  local proof = baseProofTable(snapshot, opts, auth)
  local candStats = type(snapshot.candStats) == "table" and snapshot.candStats or {}
  local eqStats = type(snapshot.eqStats) == "table" and snapshot.eqStats or {}
  local detail = type(snapshot.detail) == "table" and snapshot.detail or {}
  local tieBreak = (type(detail.tieBreak) == "table" and detail.tieBreak)
    or (type(auth) == "table" and type(auth.tieBreak) == "table" and auth.tieBreak)
    or nil
  proof.tieBreak = tieBreak
  local Models = modelsTable()

  local winfo = detectWeaponDetails(snapshot)
  local isWeaponMode = (snapshot.isWeapon == true)
    and (authorityKind == "physical" or authorityKind == "caster" or authorityKind == "healer" or authorityKind == "tank")
    and winfo.weaponDiffers

  proof.mode = isWeaponMode and "WEAPON_MODEL" or "MODEL"
  proof.authorityKind = authorityKind
  -- Disclosure only: the worn side's readable enchant is already inside the
  -- numbers the model just used — say so on the panel. NOT on the weapon
  -- path: Verdict.compareWeapon deliberately does not price the equipped
  -- weapon's enchant (its own reason says "unpriced enchant on the equipped
  -- weapon"), so "counted in the numbers above" would be a false claim under
  -- a score that excludes it (audit B1). The armor path folds it in and the
  -- line is true there.
  if proof.mode == "MODEL" then
    proof.wornEnchantLine = buildWornEnchantLine(snapshot)
  end

  local totalDelta, itemDelta, setBonus, setDelta = computeDeltas(candStats, eqStats, detail)

  if authorityKind == "tank" then
    local decidingTrack = resolveTankDecidingTrack(auth)
    local surv = type(auth.survival) == "table" and auth.survival or {}
    local thrt = type(auth.threat) == "table" and auth.threat or {}
    local modes = deriveModes("tank", snapshot, winfo, eqStats, Models) or {}
    local tankScorer, threatScorer = nil, nil
    if Models and type(Models.Tank) == "table" and type(Models.Tank.prepareScorer) == "function" then
      local okT, ts = pcall(Models.Tank.prepareScorer, snapshot.spec, snapshot.totals, modes.tankMode)
      if okT and type(ts) == "table" then tankScorer = ts end
    end
    if Models and type(Models.Threat) == "table" and type(Models.Threat.prepareScorer) == "function" then
      local okTh, ths = pcall(Models.Threat.prepareScorer, snapshot.spec, snapshot.totals, modes.threatMode)
      if okTh and type(ths) == "table" then threatScorer = ths end
    end

    local survBars, survRes = ablateTrack(tankScorer, nil, itemDelta, setBonus, setDelta, winfo, isWeaponMode, surv.margin, "tank")
    local thrtBars, thrtRes = ablateTrack(threatScorer, nil, itemDelta, setBonus, setDelta, winfo, isWeaponMode, thrt.margin, "tank")

    local survBandSrc = surv.bandSource
      or (type(surv.byContext) == "table" and type(surv.byContext[proof.contextKey]) == "table" and surv.byContext[proof.contextKey].bandSource)
      or nil
    if survBandSrc == nil and tankScorer then
      local okE, ev = pcall(tankScorer.evaluateDelta, totalDelta)
      if okE and type(ev) == "table" then survBandSrc = ev.bandSource end
    end

    local thrtBandSrc = thrt.bandSource
      or (type(thrt.byContext) == "table" and type(thrt.byContext[proof.contextKey]) == "table" and thrt.byContext[proof.contextKey].bandSource)
      or nil
    if thrtBandSrc == nil and threatScorer then
      local okE, ev = pcall(threatScorer.evaluateDelta, totalDelta)
      if okE and type(ev) == "table" then thrtBandSrc = ev.bandSource end
    end

    local posture = type(auth.posture) == "string" and auth.posture or "balanced"
    local postureReason = (type(snapshot.reason) == "string" and snapshot.reason ~= "")
      and snapshot.reason
      or string.format("%s posture decided by %s", posture, decidingTrack)

    local hp5Note = nil
    if num(totalDelta.HP5) and math.abs(totalDelta.HP5) > ZERO_EPS then
      hp5Note = (Models and type(Models.Tank) == "table" and Models.Tank.HP5_PROOF_NOTE)
        or "Sustained only (TTD, zero EH burst credit): measured rate HP5/5 HP/s (wowsims/forever PR #655), declared 60 s sustained window"
    end

    local thrtDeclaredNotes = {}
    if num(thrt.levelingWeaponShare) then
      thrtDeclaredNotes[#thrtDeclaredNotes + 1] = string.format(
        "Leveling weapon+AP threat share: declared %d%% (sub-60 Warrior)",
        math.floor(thrt.levelingWeaponShare * 100 + 0.5)
      )
    end
    if num(thrt.rawBand) and num(thrt.band) and thrt.rawBand > thrt.band then
      thrtDeclaredNotes[#thrtDeclaredNotes + 1] = string.format(
        "Weapon-pair threat band capped at declared %.1f%% (raw %.1f%%)",
        thrt.band * 100, thrt.rawBand * 100
      )
    end

    proof.tankTracks = {
      posture = posture,
      postureReason = postureReason,
      decidingTrack = decidingTrack,
      survival = {
        margin = surv.margin,
        band = surv.band,
        bandSource = survBandSrc,
        state = surv.state,
        driving = surv.driving,
        bars = survBars,
        residual = survRes,
        hp5Note = hp5Note,
      },
      threat = {
        margin = thrt.margin,
        band = thrt.band,
        bandSource = thrtBandSrc,
        state = thrt.state,
        driving = thrt.driving,
        bars = thrtBars,
        residual = thrtRes,
        declaredNote = (#thrtDeclaredNotes > 0) and table.concat(thrtDeclaredNotes, " \194\183 ") or nil,
      },
    }

    local activeTrack = (decidingTrack == "threat") and proof.tankTracks.threat or proof.tankTracks.survival
    local rawTrack = (decidingTrack == "threat") and thrt or surv
    local bandVal = num(activeTrack.band) and activeTrack.band or 0
    proof.margin = activeTrack.margin
    proof.band = bandVal
    proof.bandSource = activeTrack.bandSource
    proof.confidence = (type(snapshot.spec) == "table" and snapshot.spec.level == 60) and "model" or "low"
    proof.driving = activeTrack.driving
    proof.gate = {
      kind = "asymmetric_a2",
      lossFloor = -bandVal,
      gainFloor = math.max(bandVal, A2_GAIN_FLOOR),
    }
    proof.bars = activeTrack.bars
    proof.residual = activeTrack.residual
    proof.unmeasured = collectUnmeasured(auth.ignored, totalDelta, candStats, eqStats, "tank")
    proof.calibration = buildCalibration(proof.bandSource, proof.confidence, snapshot.totals)
    proof.contextStrip = buildContextStrip(rawTrack.byContext, proof.margin, bandVal, "asymmetric_a2")
    proof.evidence = evaluateEvidence(snapshot, detail.shieldGiveUp ~= nil)
    if proof.evidence ~= nil and proof.evidence.tier ~= nil then
      proof.confidence = proof.evidence.tier
    end

    if type(proof.tieBreak) == "table" and snapshot.verdict == "NOT_UPGRADE" then
      proof.verdictWord = formatTieBreakHeadline(proof.tieBreak) or "Sidegrade"
    elseif snapshot.verdict == "UPGRADE" then
      proof.verdictWord = "Upgrade"
    elseif activeTrack.state == "neu" or (surv.state == "neu" and thrt.state == "neu") then
      proof.verdictWord = "Sidegrade"
    else
      proof.verdictWord = "Not an upgrade"
    end
    return proof
  end

  if authorityKind == "arbitration" then
    local Arb = rawget(_G, "Arbitration")
    local bandVal = num(auth.band) and auth.band or 0
    local floor = math.max(bandVal, ARB_FLOOR)
    proof.margin = auth.margin
    proof.band = bandVal
    proof.bandSource = auth.bandSource
    proof.confidence = auth.confidence
    proof.driving = auth.driving
    proof.gate = {
      kind = "symmetric_1pct",
      lossFloor = -floor,
      gainFloor = floor,
    }
    proof.bars, proof.residual = ablateArbitration(Arb, snapshot, itemDelta, setBonus, setDelta, auth.margin)
    proof.unmeasured = collectUnmeasured(detail.unverifiedIgnored, totalDelta, candStats, eqStats, "arbitration")
    proof.calibration = buildCalibration(proof.bandSource, proof.confidence, snapshot.totals)
    proof.contextStrip = buildContextStrip(auth.byContext, auth.margin, bandVal, "symmetric_1pct")
    proof.evidence = evaluateEvidence(snapshot, detail.shieldGiveUp ~= nil)
    if proof.evidence ~= nil and proof.evidence.tier ~= nil then
      proof.confidence = proof.evidence.tier
    end

    if type(proof.tieBreak) == "table" and snapshot.verdict == "NOT_UPGRADE" then
      proof.verdictWord = formatTieBreakHeadline(proof.tieBreak) or "Sidegrade"
    elseif snapshot.verdict == "UPGRADE" then
      proof.verdictWord = "Upgrade"
    elseif auth.state == "SIDEGRADE" or auth.state == "neu" then
      proof.verdictWord = "Sidegrade"
    elseif snapshot.verdict == "TRADE_OFF" then
      if num(auth.margin) and math.abs(auth.margin) <= floor then
        proof.verdictWord = "Sidegrade"
      else
        proof.verdictWord = "Trade-off"
      end
    else
      proof.verdictWord = "Not an upgrade"
    end
    return proof
  end

  -- Physical / Caster / Healer single-track authority
  local bandVal = num(auth.band) and auth.band or 0
  proof.margin = auth.margin
  proof.band = bandVal
  proof.bandSource = auth.bandSource
  proof.confidence = auth.confidence
  proof.driving = auth.driving
  proof.gate = {
    kind = "asymmetric_a2",
    lossFloor = -bandVal,
    gainFloor = math.max(bandVal, A2_GAIN_FLOOR),
  }
  if authorityKind == "physical" and type(auth.marginBreakdown) == "table" then
    proof.channelBreakdown = auth.marginBreakdown
  end

  local fullMode, statMode = deriveModes(authorityKind, snapshot, winfo, eqStats, Models)
  local fullScorer, statScorer = prepareSingleTrackScorers(authorityKind, snapshot, fullMode, statMode, Models)
  proof.bars, proof.residual = ablateTrack(fullScorer, statScorer, itemDelta, setBonus, setDelta, winfo, isWeaponMode, auth.margin, authorityKind)
  proof.unmeasured = collectUnmeasured(auth.ignored, totalDelta, candStats, eqStats, authorityKind)
  proof.calibration = buildCalibration(proof.bandSource, proof.confidence, snapshot.totals)
  proof.contextStrip = buildContextStrip(auth.byContext, auth.margin, bandVal, "asymmetric_a2")
  proof.evidence = evaluateEvidence(snapshot, detail.shieldGiveUp ~= nil)
  if proof.evidence ~= nil and proof.evidence.tier ~= nil then
    proof.confidence = proof.evidence.tier
  end

  if type(proof.tieBreak) == "table" and snapshot.verdict == "NOT_UPGRADE" then
    proof.verdictWord = formatTieBreakHeadline(proof.tieBreak) or "Sidegrade"
  elseif snapshot.verdict == "UPGRADE" then
    proof.verdictWord = "Upgrade"
  elseif auth.state == "neu" then
    proof.verdictWord = "Sidegrade"
  elseif snapshot.verdict == "TRADE_OFF" then
    proof.verdictWord = "Trade-off"
  else
    proof.verdictWord = "Not an upgrade"
  end
  return proof
end

function PI.BuildProof(snapshot, opts)
  if type(snapshot) ~= "table"
    or snapshot.verdict == nil
    or snapshot.verdict == "UNKNOWN"
    or snapshot.verdict == "BLOCKED" then
    return buildRefusalProof(snapshot, opts)
  end

  local d = type(snapshot.detail) == "table" and snapshot.detail or nil
  if d ~= nil then
    if type(d.physicalAuthority) == "table" then
      return buildModeledProof(snapshot, opts, "physical", d.physicalAuthority)
    end
    if type(d.casterAuthority) == "table" then
      return buildModeledProof(snapshot, opts, "caster", d.casterAuthority)
    end
    if type(d.healerAuthority) == "table" then
      return buildModeledProof(snapshot, opts, "healer", d.healerAuthority)
    end
    if type(d.tankAuthority) == "table" then
      return buildModeledProof(snapshot, opts, "tank", d.tankAuthority)
    end
    if type(d.arbitration) == "table"
      and not d.arbitration.declined
      and type(d.arbitration.state) == "string" then
      return buildModeledProof(snapshot, opts, "arbitration", d.arbitration)
    end
  end

  return buildOrderProof(snapshot, opts)
end

-- ── Live Inspection Orchestration (Combat Fail-Closed) ────────────────────
local function makeCombatRefusal(opts, link)
  local proof = buildRefusalProof({
    link = link,
    verdict = "BLOCKED",
    reason = "Finish combat to inspect a new item.",
  }, opts)
  proof.refusal.headline = "Paused in combat"
  proof.refusal.gateReason = "Finish combat to inspect a new item."
  proof.inCombatReadOnly = true
  return proof
end

function PI.OpenEmpty()
  if inCombat() and _lastProof ~= nil then
    local ro = shallowCopy(_lastProof)
    ro.inCombatReadOnly = true
    notifyPanel(ro)
    return ro
  end
  notifyPanel(_lastProof)
  return _lastProof
end

function PI.InspectLink(link, opts)
  if inCombat() then
    if link == nil and _lastProof ~= nil then
      local ro = shallowCopy(_lastProof)
      ro.inCombatReadOnly = true
      notifyPanel(ro)
      return ro
    end
    local combatProof = makeCombatRefusal(opts, (type(link) == "string" and not safeIsSecret(link)) and link or nil)
    notifyPanel(combatProof)
    return combatProof
  end

  if link == nil then
    notifyPanel(_lastProof)
    return _lastProof
  end

  local ca = rawget(_G, "ChestAdvisor")
  if type(ca) ~= "table" or type(ca._inspectPair) ~= "function" then
    local errProof = buildRefusalProof({
      link = (type(link) == "string" and not safeIsSecret(link)) and link or nil,
      verdict = "UNKNOWN",
      reason = "Touchstone ChestAdvisor is not ready.",
    }, opts)
    notifyPanel(errProof)
    return errProof
  end

  local okI, snapshot, cause, reason = pcall(ca._inspectPair, link, type(opts) == "table" and opts.slotOverride or nil)
  if not okI then
    if type(pkg.ReportCaughtError) == "function" then
      pcall(pkg.ReportCaughtError, "ProofInspector.InspectLink", snapshot)
    end
    local errProof = buildRefusalProof({
      link = (type(link) == "string" and not safeIsSecret(link)) and link or nil,
      verdict = "UNKNOWN",
      reason = tostring(snapshot or "Unexpected error during inspection."),
    }, opts)
    errProof.refusal.headline = "Inspection error"
    notifyPanel(errProof)
    return errProof
  end

  if type(snapshot) ~= "table" then
    local failVerdict = (cause == "in_combat") and "BLOCKED" or "UNKNOWN"
    local failProof = buildRefusalProof({
      link = (type(link) == "string" and not safeIsSecret(link)) and link or nil,
      verdict = failVerdict,
      reason = reason or "Could not inspect this item.",
    }, opts)
    if cause == "in_combat" then
      failProof.refusal.headline = "Paused in combat"
      failProof.inCombatReadOnly = true
    end
    notifyPanel(failProof)
    return failProof
  end

  local okB, proof = pcall(PI.BuildProof, snapshot, opts)
  if not okB or type(proof) ~= "table" then
    if type(pkg.ReportCaughtError) == "function" then
      pcall(pkg.ReportCaughtError, "ProofInspector.BuildProof", proof)
    end
    local errProof = buildRefusalProof({
      link = snapshot.link,
      name = snapshot.name,
      icon = snapshot.icon,
      slotWord = snapshot.slotWord,
      verdict = "UNKNOWN",
      reason = tostring(proof or "Unexpected error building proof."),
    }, opts)
    errProof.refusal.headline = "Inspection error"
    notifyPanel(errProof)
    return errProof
  end

  _lastProof = proof
  notifyPanel(proof)
  return proof
end

function PI.InspectHovered()
  if inCombat() then
    if _lastProof ~= nil then
      return PI.InspectLink(nil, { source = "hover" })
    end
    local combatProof = makeCombatRefusal({ source = "hover" }, nil)
    notifyPanel(combatProof)
    return combatProof
  end

  local gt = rawget(_G, "GameTooltip")
  if type(gt) == "table" and type(gt.GetItem) == "function" then
    local ok, r1, r2 = pcall(gt.GetItem, gt)
    if ok then
      local link = nil
      if not safeIsSecret(r2) and type(r2) == "string" and r2 ~= "" then
        link = r2
      elseif not safeIsSecret(r1) and type(r1) == "string" and r1 ~= "" and r1:find("item:", 1, true) then
        link = r1
      end
      if link ~= nil then
        return PI.InspectLink(link, { source = "hover" })
      end
    end
  end

  return PI.OpenEmpty()
end

function PI.InspectCursor()
  if inCombat() then
    local combatProof = makeCombatRefusal({ source = "drop" }, nil)
    notifyPanel(combatProof)
    return combatProof
  end

  local gci = rawget(_G, "GetCursorInfo")
  if type(gci) ~= "function" then return nil end
  local ok, kind, _, link = pcall(gci)
  if not ok or safeIsSecret(kind) or kind ~= "item" then
    return nil
  end
  if safeIsSecret(link) or type(link) ~= "string" or link == "" then
    return nil
  end

  local cc = rawget(_G, "ClearCursor")
  if type(cc) == "function" then
    pcall(cc)
  end
  return PI.InspectLink(link, { source = "drop" })
end

return PI
