-- truth_layer_spec.lua — Slice 1: Self-Calibrating Truth Layer end-to-end spec.
--
-- Pins:
--   A. MightiePackCharDB store init, _corrupt preservation, and transparent
--      read-through migration of ChestAdvisorDB.spiritCal.
--   B. intCritSlope pure slope math (ComputeSlope) + fail-closed gates
--      (combat, secret values, incomplete gear, Crit confounder, school
--      mismatch, small dInt, out-of-range slope, level/talents/aura mismatch).
--   C. Version-stamped persistence & fail-closed invalidation on clientBuild,
--      interface, level, talents, and class changes.
--   D. Passive LRU capture, drift replacement (> 0.0005), guided capture,
--      and zero-vendored-edit ChestAdvisor._totals injection (totals.truth).
--   E. End-to-end model consumption across Caster, Healer, and Threat (Prot
--      Paladin) including prepareScorer and the approved +/-2% residual floor
--      replacing the +/-30% sub-60 extrapolation leg (with unchanged unmeasured
--      fallback).
--   F. MPX v0.2 serializer (mpx-format-spec-v0.2.md): E1 escaping order &
--      round-trip, 7 required header keys, .id (incl. anonymize), .spec, .mode
--      (Prot-only posture), .totals (fresh=1, fresh=0 stale, omitted when
--      never observed, mitigation excluded), .cal dotted keys & full-precision
--      floats, single-line printable ASCII with zero unescaped $.
--   G. Plug-and-play UI: BugReport pkg.OpenCopyPopup(showSelectAll=true),
--      Options.lua T.ScrollList + CALIBRATION status & 4 buttons + OnChange
--      live updates, /mp status TruthLayerProbeLine, and /mp cal dispatch.
--
-- Run from the repo root:  lua5.1 tests/truth_layer_spec.lua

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

local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= (eps or 1e-6)
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

-- Live client test harness globals
local state = {
  inCombat = false,
  class = "PALADIN",
  race = "Human",
  faction = "Alliance",
  realm = "Bidwell;East=1",
  name = "Mightie$Test%1",
  level = 34,
  talents = { 25, 0, 0 },
  intellect = 100,
  spirit = 80,
  spellCrit = 5.4200,
  spellCritBySchool = nil,
  manaBase = 14.0,
  manaCast = 4.20,
  gearCrit = 0,
  gearMP5 = 0,
  gearComplete = true,
  auras = {},
  build = "70862",
  version = "1.60.1",
  interface = 16001,
  serverTime = 1798171200,
  secretField = nil,
}

local SECRET = setmetatable({ __secret = true }, {
  __eq = function() error("compared secret sentinel", 2) end,
  __lt = function() error("compared secret sentinel", 2) end,
  __le = function() error("compared secret sentinel", 2) end,
})
issecretvalue = function(v) return rawequal(v, SECRET) end
InCombatLockdown = function() return state.inCombat end
UnitAffectingCombat = function() return state.inCombat end
UnitClass = function()
  if state.secretField == "class" then return "Paladin", SECRET end
  return "Paladin", state.class
end
UnitLevel = function()
  if state.secretField == "level" then return SECRET end
  return state.level
end
UnitStat = function(_, idx)
  if idx == 4 then
    if state.secretField == "intellect" then return 0, SECRET end
    return state.intellect, state.intellect, 0, 0
  elseif idx == 5 then
    if state.secretField == "spirit" then return 0, SECRET end
    return state.spirit, state.spirit, 0, 0
  end
  return 50, 50, 0, 0
end
GetSpellCritChance = function(school)
  if state.secretField == "spellCrit" then return SECRET end
  if type(state.spellCritBySchool) == "table" and school ~= nil then
    return state.spellCritBySchool[school]
  end
  return state.spellCrit
end
GetManaRegen = function()
  if state.secretField == "manaRegen" then return SECRET, SECRET end
  return state.manaBase, state.manaCast
end
GetNumTalentTabs = function() return #state.talents end
GetTalentTabInfo = function(i) return "Tab" .. tostring(i), "", state.talents[i] or 0 end
UnitBuff = function(_, i) return state.auras[i] end
GetBuildInfo = function() return state.version, state.build, "Dec 24 2026", state.interface end
GetServerTime = function() return state.serverTime end
GetRealmName = function() return state.realm end
UnitName = function() return state.name end
UnitRace = function() return state.race, state.race end
UnitFactionGroup = function() return state.faction end
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.4.42" end
  if what == "Interface" then return tostring(state.interface) end
  return nil
end

tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

local printed = {}
DEFAULT_CHAT_FRAME = {
  AddMessage = function(_, m) printed[#printed + 1] = tostring(m) end,
  GetName = function() return "ChatFrame1" end,
}

-- Fake ChestAdvisor stub sufficient to exercise _totals wrapping & invalidation
local invalidatedCount = 0
local currentSpec = {
  class = "PALADIN",
  weightsKey = "holy",
  name = "Holy",
  role = "spell",
  clientRole = "HEALER",
  talentTree = "Holy",
  context = "dungeon",
  tankPosture = "balanced",
  level = 34,
}
ChestAdvisor = {
  _judgeEpoch = 1,
  _totalsCache = nil,
  _invalidateJudgements = function()
    invalidatedCount = invalidatedCount + 1
    ChestAdvisor._judgeEpoch = ChestAdvisor._judgeEpoch + 1
    ChestAdvisor._totalsCache = nil
  end,
  _totals = function()
    if state.inCombat then return nil, "in combat" end
    return {
      level = state.level,
      class = state.class,
      stats = { Intellect = state.intellect, Spirit = state.spirit, Stamina = 150, Strength = 80, Agility = 60, Armor = 1800 },
      pool = 2400,
      bonusHealing = 90,
      bonusDamage = 40,
      crit = state.spellCrit,
      haste = 0,
      regenCasting = state.manaCast,
      gearStats = { Crit = state.gearCrit, MP5 = state.gearMP5 },
      gearComplete = state.gearComplete,
      mitigation = function(a) return a / (a + 3290) end,
    }, nil
  end,
  buildSpec = function() return currentSpec end,
  context = function() return currentSpec.context end,
  tankPosture = function() return currentSpec.tankPosture end,
}
StatForge = { VERSION = "0.8.3", RefreshActiveTab = function() end }

MightiePackDB = {
  modules = { Touchstone = true, Forager = true, OnTheGrind = true, CalmUI = false },
  seen = { firstRun = true },
  bugCount = 0,
}
ChestAdvisorDB = {
  role = {},
  spiritCal = {
    slope = 0.0375,
    level = 34,
    talents = "25/0/0",
    dSpirit = 10,
    source = "manual",
    class = "PALADIN",
    spirit = 90,
    base = 15.0,
    casting = 4.5,
    baseSlope = 0.125,
    castingRatio = 0.30,
    mp5 = 0,
  },
}
MightiePackCharDB = nil

local pkg = {}
local function loadFile(rel)
  local chunk, err = loadfile(root .. "/MightiePack/" .. rel)
  check(chunk ~= nil, "loadfile " .. rel .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. rel .. ": " .. tostring(e))
end

loadFile("ErrorHandler.lua")
loadFile("Core.lua")
loadFile("Modules.lua")
loadFile("Theme.lua")
loadFile("Modules/Models/Caster.lua")
loadFile("Modules/Models/Healer.lua")
loadFile("Modules/Models/Tank.lua")
loadFile("Modules/Models/Threat.lua")
loadFile("Modules/Models/TruthLayer.lua")
loadFile("Modules/Models/SpiritCal.lua")
loadFile("BugReport.lua")
loadFile("Options.lua")

local TL = pkg.Models.TruthLayer
local SC = pkg.Models.SpiritCal
local Caster = pkg.Models.Caster
local Healer = pkg.Models.Healer
local Threat = pkg.Models.Threat

check(type(TL) == "table", "setup: pkg.Models.TruthLayer loaded")
check(type(SC) == "table", "setup: pkg.Models.SpiritCal loaded")
check(type(pkg.TruthLayerProbeLine) == "function", "setup: pkg.TruthLayerProbeLine published")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. MightiePackCharDB INIT, _corrupt PRESERVATION, & SPIRITCAL MIGRATION
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Transparent read-through migration ran at boot from ChestAdvisorDB.spiritCal
  check(type(MightiePackCharDB) == "table" and type(MightiePackCharDB.truthLayer) == "table",
    "A1. MightiePackCharDB.truthLayer initialized on migration")
  local spiRec = TL.GetRecord("spiritSlope", 34, "25/0/0")
  check(type(spiRec) == "table" and near(spiRec.value, 0.0375, 1e-6) and spiRec.source == "migrated",
    "A2. ChestAdvisorDB.spiritCal migrated transparently into MightiePackCharDB.truthLayer.metrics.spiritSlope")
  check(type(ChestAdvisorDB.spiritCal) == "table" and near(ChestAdvisorDB.spiritCal.slope, 0.0375, 1e-6),
    "A3. legacy ChestAdvisorDB.spiritCal preserved for backward compatibility")

  -- Corrupt root & sub-table preservation
  MightiePackCharDB = "corrupt-root-value"
  local okStore = TL.StoreMetric("intCritSlope", 0.0288, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "passive", dX = 12,
  })
  check(okStore == true, "A4. StoreMetric repairs corrupt MightiePackCharDB root")
  check(type(MightiePackCharDB) == "table" and MightiePackCharDB._corrupt == "corrupt-root-value",
    "A5. corrupt MightiePackCharDB root preserved under _corrupt")

  MightiePackCharDB.truthLayer = "corrupt-sub-value"
  local okStore2 = TL.StoreMetric("intCritSlope", 0.0288, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "passive", dX = 12,
  })
  check(okStore2 == true and MightiePackCharDB._corruptTruthLayer == "corrupt-sub-value",
    "A6. corrupt truthLayer sub-table preserved under _corruptTruthLayer")

  TL.ClearAll()
  -- Re-seed SpiritCal legacy migration check when ChestAdvisorDB.spiritCal is absent
  check(TL.Get("spiritSlope", 34, "25/0/0") == nil, "A7. ClearAll clears migrated spiritSlope")
  check(ChestAdvisorDB.spiritCal == nil, "A8. ClearAll clears legacy ChestAdvisorDB.spiritCal too")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. intCritSlope PURE MATH & FAIL-CLOSED GATES
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local p1 = {
    level = 34, talents = "25/0/0", auraHash = "Arcane Intellect",
    gearComplete = true, intellect = 100, spellCrit = 5.4200,
    spellCritSchool = 2, gearStats = { Crit = 0, MP5 = 0 },
  }
  local p2 = {
    level = 34, talents = "25/0/0", auraHash = "Arcane Intellect",
    gearComplete = true, intellect = 112, spellCrit = 5.4200 + 12 * 0.0288,
    spellCritSchool = 2, gearStats = { Crit = 0, MP5 = 0 },
  }

  local slope, why = TL.ComputeSlope("intCritSlope", p1, p2)
  check(near(slope, 0.0288, 1e-9) and why == nil,
    "B1. ComputeSlope computes exact 0.0288 %/Int across clean +12 Int swap")

  -- Fail-closed: Crit rating confounder changed
  local pBadCrit = {
    level = 34, talents = "25/0/0", auraHash = "Arcane Intellect",
    gearComplete = true, intellect = 112, spellCrit = 6.7656,
    spellCritSchool = 2, gearStats = { Crit = 14, MP5 = 0 },
  }
  local sBad, wBad = TL.ComputeSlope("intCritSlope", p1, pBadCrit)
  check(sBad == nil and type(wBad) == "string" and wBad:find("Crit", 1, true) ~= nil,
    "B2. ComputeSlope refuses when gearStats.Crit changes between samples")

  -- Fail-closed: incomplete gear
  local pIncomp = {
    level = 34, talents = "25/0/0", auraHash = "Arcane Intellect",
    gearComplete = false, intellect = 112, spellCrit = 5.7656,
    spellCritSchool = 2, gearStats = { Crit = 0, MP5 = 0 },
  }
  check(TL.ComputeSlope("intCritSlope", p1, pIncomp) == nil,
    "B3. ComputeSlope refuses when gearComplete == false")

  -- Fail-closed: spell crit school mismatch
  local pSchool = {
    level = 34, talents = "25/0/0", auraHash = "Arcane Intellect",
    gearComplete = true, intellect = 112, spellCrit = 5.7656,
    spellCritSchool = 5, gearStats = { Crit = 0, MP5 = 0 },
  }
  check(TL.ComputeSlope("intCritSlope", p1, pSchool) == nil,
    "B4. ComputeSlope refuses when spellCritSchool differs")

  -- Fail-closed: delta too small (< 5 Int)
  local pSmall = {
    level = 34, talents = "25/0/0", auraHash = "Arcane Intellect",
    gearComplete = true, intellect = 104, spellCrit = 5.4200 + 4 * 0.0288,
    spellCritSchool = 2, gearStats = { Crit = 0, MP5 = 0 },
  }
  check(TL.ComputeSlope("intCritSlope", p1, pSmall) == nil,
    "B5. ComputeSlope refuses when |dInt| < 5")

  -- Fail-closed: out-of-range slope (> 0.25 or < 0.002)
  local pWild = {
    level = 34, talents = "25/0/0", auraHash = "Arcane Intellect",
    gearComplete = true, intellect = 110, spellCrit = 15.4200,
    spellCritSchool = 2, gearStats = { Crit = 0, MP5 = 0 },
  }
  check(TL.ComputeSlope("intCritSlope", p1, pWild) == nil,
    "B6. ComputeSlope refuses slope out of plausible range [0.002, 0.25]")

  -- Fail-closed: level / talents / auraHash mismatch
  local pLvl = { level = 35, talents = "25/0/0", auraHash = "Arcane Intellect", gearComplete = true, intellect = 112, spellCrit = 5.7656, spellCritSchool = 2, gearStats = { Crit = 0 } }
  local pTal = { level = 34, talents = "20/5/0", auraHash = "Arcane Intellect", gearComplete = true, intellect = 112, spellCrit = 5.7656, spellCritSchool = 2, gearStats = { Crit = 0 } }
  local pAura = { level = 34, talents = "25/0/0", auraHash = "", gearComplete = true, intellect = 112, spellCrit = 5.7656, spellCritSchool = 2, gearStats = { Crit = 0 } }
  check(TL.ComputeSlope("intCritSlope", p1, pLvl) == nil, "B7. ComputeSlope refuses level mismatch")
  check(TL.ComputeSlope("intCritSlope", p1, pTal) == nil, "B8. ComputeSlope refuses talents mismatch")
  check(TL.ComputeSlope("intCritSlope", p1, pAura) == nil, "B9. ComputeSlope refuses auraHash mismatch")

  -- Fail-closed live ReadPoint in combat & on secret values
  state.inCombat = true
  local cp, cwhy = TL.ReadPoint()
  check(cp == nil and cwhy == "in combat", "B10. ReadPoint fails closed in combat")
  state.inCombat = false

  for _, field in ipairs({ "class", "level", "intellect", "spellCrit", "manaRegen" }) do
    state.secretField = field
    local sp, swhy = TL.ReadPoint()
    check(sp == nil and type(swhy) == "string" and swhy:find("secret", 1, true) ~= nil,
      "B11. ReadPoint fails closed on secret " .. field)
  end
  state.secretField = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. VERSION-STAMP INVALIDATION (build / interface / level / talents / class)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  TL.ClearAll()
  TL.StoreMetric("intCritSlope", 0.0288, {
    class = "PALADIN", level = 34, talents = "25/0/0",
    clientBuild = "70862", interface = "16001", source = "passive", dX = 12,
  })
  check(near(TL.Get("intCritSlope", 34, "25/0/0"), 0.0288, 1e-9),
    "C1. Get returns stored intCritSlope when build/interface/class/level/talents match")

  state.build = "71999"
  check(TL.Get("intCritSlope", 34, "25/0/0") == nil,
    "C2. Get fails closed to nil when clientBuild changes (Forever patch/hotfix)")
  state.build = "70862"

  state.interface = 16002
  check(TL.Get("intCritSlope", 34, "25/0/0") == nil,
    "C3. Get fails closed to nil when interface changes")
  state.interface = 16001

  check(TL.Get("intCritSlope", 35, "25/0/0") == nil, "C4. Get fails closed on level change")
  check(TL.Get("intCritSlope", 34, "20/5/0") == nil, "C5. Get fails closed on talents change")

  state.class = "MAGE"
  check(TL.Get("intCritSlope", 34, "25/0/0") == nil, "C6. Get fails closed on class mismatch")
  state.class = "PALADIN"
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. PASSIVE CAPTURE, DRIFT REPLACEMENT, GUIDED CAPTURE, & _totals INJECTION
-- ═══════════════════════════════════════════════════════════════════════════════
do
  TL.ClearAll()
  local changeLog = {}
  TL.OnChange(function(ev, mid) changeLog[#changeLog + 1] = tostring(ev) .. ":" .. tostring(mid) end)

  -- Seed passive baseline at Int=100, SpellCrit=5.42%
  state.intellect = 100
  state.spellCrit = 5.4200
  state.gearCrit = 0
  state.gearComplete = true
  check(TL.SeedPassive() == true, "D1. SeedPassive succeeds out of combat")

  -- Swap to +12 Int -> SpellCrit rises by 12 * 0.0288 = 0.3456%
  local prevInv = invalidatedCount
  state.intellect = 112
  state.spellCrit = 5.4200 + 12 * 0.0288
  check(TL.OnEquipmentChanged() == true, "D2. Passive equipment swap calibrates intCritSlope")
  check(near(TL.Get("intCritSlope", 34, "25/0/0"), 0.0288, 1e-9),
    "D3. Passive calibrated slope matches exact 0.0288")
  check(invalidatedCount > prevInv, "D4. Calibration invalidates ChestAdvisor judgements")

  -- Verify zero-vendored-edit ChestAdvisor._totals wrapper injects totals.truth
  local tot = ChestAdvisor._totals()
  check(type(tot) == "table" and type(tot.truth) == "table" and near(tot.truth.intCritSlope, 0.0288, 1e-9),
    "D5. ChestAdvisor._totals() carries injected value.truth.intCritSlope")

  -- Drift replacement: seed baseline at 112, swap +10 Int with hotfixed slope 0.0310 (> 0.0005 drift)
  check(TL.SeedPassive() == true, "D6. SeedPassive seeds new baseline while record stands")
  state.intellect = 122
  state.spellCrit = (5.4200 + 12 * 0.0288) + 10 * 0.0310
  check(TL.OnEquipmentChanged() == true, "D7. Drift > 0.0005 replaces standing intCritSlope record")
  local driftRec = TL.GetRecord("intCritSlope", 34, "25/0/0")
  check(type(driftRec) == "table" and near(driftRec.value, 0.0310, 1e-9) and driftRec.driftReplaces == 1,
    "D8. Drift replacement updates value and increments driftReplaces")

  -- Guided capture
  TL.ClearAll()
  state.intellect = 100
  state.spellCrit = 5.4200
  check(TL.StartGuided("intCritSlope") == true, "D9. StartGuided('intCritSlope') arms guided capture")
  check(TL.PendingGuided() == "intCritSlope", "D10. PendingGuided reports intCritSlope")
  state.intellect = 110
  state.spellCrit = 5.4200 + 10 * 0.0288
  check(TL.OnEquipmentChanged() == true, "D11. Guided swap completes intCritSlope calibration")
  check(TL.PendingGuided() == nil, "D12. PendingGuided clears after completion")
  local gRec = TL.GetRecord("intCritSlope", 34, "25/0/0")
  check(type(gRec) == "table" and gRec.source == "guided" and near(gRec.value, 0.0288, 1e-9),
    "D13. Guided record stored with source='guided' and exact slope")
  check(#changeLog >= 3, "D14. OnChange listeners notified on store/guided/clear")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. END-TO-END MODEL CONSUMPTION (CASTER, HEALER, THREAT) + +/-2% FLOOR
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- 1. Caster (L34 Frost Mage): +15 Int vs +0
  local cSpec = { class = "MAGE", weightsKey = "frost", level = 34, context = "dungeon" }
  local cBaseTotals = {
    level = 34, class = "MAGE",
    stats = { Intellect = 140, Spirit = 80, Stamina = 100 },
    bonusDamage = 40, crit = 8.0, hit = 0.0, haste = 0.0,
    caster = { level = 34, spellPower = 40, crit = 8.0, hit = 0.0, haste = 0.0, intellect = 140 },
  }
  local cCalTotals = {
    level = 34, class = "MAGE",
    stats = { Intellect = 140, Spirit = 80, Stamina = 100 },
    bonusDamage = 40, crit = 8.0, hit = 0.0, haste = 0.0,
    caster = { level = 34, spellPower = 40, crit = 8.0, hit = 0.0, haste = 0.0, intellect = 140 },
    truth = { intCritSlope = 0.0288 },
  }
  local cjUncal = Caster.judge({ Intellect = 15 }, {}, cSpec, cBaseTotals)
  local cjCal   = Caster.judge({ Intellect = 15 }, {}, cSpec, cCalTotals)
  check(cjUncal ~= nil and cjCal ~= nil, "E1. Caster.judge answers both uncalibrated and calibrated")
  check(cjCal.margin ~= cjUncal.margin,
    "E2. Caster margin changes when calibrated intCritSlope differs from linear formula")
  check(cjCal.band < cjUncal.band,
    "E3. Caster uncertainty band shrinks with +/-2% measured residual vs +/-30% sub-60 extrapolation")
  check(type(cjCal.bandSource) == "string" and cjCal.bandSource:find("extrapolation", 1, true) == nil,
    "E4. Caster calibrated verdict no longer cites sub-60 Int->Crit extrapolation")

  -- Caster prepareScorer parity
  local cScorer = Caster.prepareScorer(cSpec, cCalTotals)
  local cScored = cScorer and cScorer.evaluateDelta({ Intellect = 15 }) or nil
  check(cScored ~= nil and near(cScored.margin, cjCal.margin, 1e-9) and near(cScored.band, cjCal.band, 1e-9),
    "E5. Caster prepareScorer matches Caster.judge on calibrated intCritSlope")

  -- 2. Healer (L34 Holy Paladin): +15 Int vs +0 (also feeds Illumination crit refund!)
  local hSpec = { class = "PALADIN", weightsKey = "holy", level = 34, context = "dungeon" }
  local hUncalTotals = {
    level = 34, class = "PALADIN",
    stats = { Intellect = 140, Spirit = 80, Stamina = 120 },
    pool = 2400, bonusHealing = 90, crit = 8.0, haste = 0, regenCasting = 4.0,
    spiritSlope = 0.0375,
  }
  local hCalTotals = {
    level = 34, class = "PALADIN",
    stats = { Intellect = 140, Spirit = 80, Stamina = 120 },
    pool = 2400, bonusHealing = 90, crit = 8.0, haste = 0, regenCasting = 4.0,
    truth = { intCritSlope = 0.0288, spiritSlope = 0.0375 },
  }
  local hjUncal = Healer.judge({ Intellect = 15 }, {}, hSpec, hUncalTotals)
  local hjCal   = Healer.judge({ Intellect = 15 }, {}, hSpec, hCalTotals)
  check(hjUncal ~= nil and hjCal ~= nil, "E6. Healer.judge answers both uncalibrated and calibrated")
  check(hjCal.margin < hjUncal.margin,
    "E7. L34 Holy Pal calibrated 0.0288%/Int lowers Int gain vs overstated linear 30.60 Int/% formula")
  -- Also test pure Int-crit-only sensitivity via prepareScorer parity
  local hScorer = Healer.prepareScorer(hSpec, hCalTotals)
  local hScored = hScorer and hScorer.evaluateDelta({ Intellect = 15 }) or nil
  check(hScored ~= nil and near(hScored.margin, hjCal.margin, 1e-9) and near(hScored.band, hjCal.band, 1e-9),
    "E8. Healer prepareScorer matches Healer.judge on totals.truth.{intCritSlope,spiritSlope}")

  -- 3. Threat (L34 Prot Paladin): +20 Int vs +0
  local tSpec = { class = "PALADIN", weightsKey = "prot", level = 34, context = "dungeon" }
  local tUncalTotals = {
    level = 34, class = "PALADIN",
    stats = { Intellect = 110, Strength = 120, Agility = 70, Stamina = 150 },
    bonusDamage = 45, bonusHealing = 45, crit = 6.0, meleeCrit = 7.0,
    blockChance = 15.0, pool = 1800,
  }
  local tCalTotals = {
    level = 34, class = "PALADIN",
    stats = { Intellect = 110, Strength = 120, Agility = 70, Stamina = 150 },
    bonusDamage = 45, bonusHealing = 45, crit = 6.0, meleeCrit = 7.0,
    blockChance = 15.0, pool = 1800,
    truth = { intCritSlope = 0.0288 },
  }
  local tjUncal = Threat.judge({ Intellect = 20 }, {}, tSpec, tUncalTotals)
  local tjCal   = Threat.judge({ Intellect = 20 }, {}, tSpec, tCalTotals)
  check(tjUncal ~= nil and tjCal ~= nil, "E9. Threat.judge (Prot Pal) answers both uncalibrated and calibrated")
  check(tjCal.margin ~= tjUncal.margin,
    "E10. Threat.judge (Prot Pal) margin reflects calibrated intCritSlope")
  check(tjCal.band < tjUncal.band,
    "E11. Threat.judge (Prot Pal) band shrinks with +/-2% residual vs +/-30% sub-60 scaling")
  local tScorer = Threat.prepareScorer(tSpec, tCalTotals)
  local tScored = tScorer and tScorer.evaluateDelta({ Intellect = 20 }) or nil
  check(tScored ~= nil and near(tScored.margin, tjCal.margin, 1e-9) and near(tScored.band, tjCal.band, 1e-9),
    "E12. Threat prepareScorer matches Threat.judge on calibrated intCritSlope")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. MPX v0.2 SERIALIZER (mpx-format-spec-v0.2.md)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- E1 escaping order (% first!) & round-trip decode-once
  local tricky = "100% Pure;a,b=c|d:e\n$end" .. string.char(1, 13, 195, 169)
  local esc = TL.EscapeMPX(tricky)
  check(esc:find("%25", 1, true) ~= nil, "F1. EscapeMPX escapes % to %25 first")
  check(esc:find(";", 1, true) == nil and esc:find("$", 1, true) == nil
    and esc:find("\n", 1, true) == nil and esc:find("[^ -~]") == nil,
    "F2. EscapeMPX produces single-line printable ASCII with zero raw delimiters or $")
  check(TL.UnescapeMPX(esc) == tricky, "F3. UnescapeMPX round-trips E1-escaped string losslessly")

  -- Re-store both metrics and serialize out of combat (fresh=1 totals)
  TL.StoreMetric("intCritSlope", 0.0288, {
    class = "PALADIN", level = 34, talents = "25/0/0",
    clientBuild = "70862", interface = "16001", source = "guided",
    dX = 10, x1 = 100, x2 = 110, y1 = 5.42, y2 = 5.708, school = 2, gearCrit = 0,
  })
  TL.StoreMetric("spiritSlope", 0.0375, {
    class = "PALADIN", level = 34, talents = "25/0/0",
    clientBuild = "70862", interface = "16001", source = "manual",
    dX = 10, x1 = 80, x2 = 90, y1 = 4.2, y2 = 4.575, mp5 = 0, baseSlope = 0.125, castingRatio = 0.30,
  })

  -- Non-Prot spec: posture MUST be omitted from .mode per MPX v0.2 §5
  currentSpec.weightsKey = "holy"
  local wire = TL.Serialize()
  check(wire:sub(1, 5) == "$MPX;" and wire:sub(-1) == "$",
    "F4. MPX wire starts with '$MPX;' and ends with '$'")
  local inner = wire:sub(5, -2)
  check(inner:find("%$") == nil, "F5. Zero unescaped $ inside MPX payload")
  check(wire:find("\n") == nil and wire:find("[^ -~]") == nil,
    "F6. MPX payload is strictly single-line printable ASCII")

  for _, req in ipairs({ "ver=1", "app=0.4.42", "product=0.8.3", "stampHealer=", "stampThreat=", "build=70862", "ts=1798171200" }) do
    check(wire:find(req, 1, true) ~= nil, "F7. MPX header contains required key " .. req)
  end
  check(wire:find(";.id;", 1, true) ~= nil and wire:find("class=PALADIN", 1, true) ~= nil and wire:find("level=34", 1, true) ~= nil,
    "F8. MPX .id carries class and level")
  check(wire:find("realm=Bidwell%3BEast%3D1", 1, true) ~= nil and wire:find("name=Mightie%24Test%251", 1, true) ~= nil,
    "F9. MPX .id escapes realm and name per E1")
  check(wire:find(";.mode;", 1, true) ~= nil and wire:find("posture=", 1, true) == nil,
    "F10. MPX .mode omits posture for non-Prot Paladin spec (§5)")
  check(wire:find(";.cal;schema=1;", 1, true) ~= nil, "F11. MPX .cal section present with schema=1")
  local parsedInt = tonumber(wire:match("intCritSlope%.value=([^;$]+)"))
  local parsedSpi = tonumber(wire:match("spiritSlope%.value=([^;$]+)"))
  check(near(parsedInt, 0.0288, 1e-12) and near(parsedSpi, 0.0375, 1e-12),
    "F12. MPX .cal carries both calibrated metrics at full double precision")
  check(wire:find("mitigation=", 1, true) == nil, "F13. MPX .totals never serializes mitigation function")

  -- Anonymize option omits realm and name
  local anon = TL.Serialize(nil, { anonymize = true })
  check(anon:find(";realm=", 1, true) == nil and anon:find(";name=", 1, true) == nil,
    "F14. Serialize({ anonymize = true }) omits realm and name")

  -- Prot Paladin includes posture in .mode
  currentSpec.weightsKey = "prot"
  local protWire = TL.Serialize()
  check(protWire:find("posture=balanced", 1, true) ~= nil,
    "F15. MPX .mode includes posture for Protection Paladin")
  currentSpec.weightsKey = "holy"

  -- Combat export degrades totals cleanly to fresh=0 when lastTotals exists (or omits when none)
  state.inCombat = true
  local combatWire = TL.Serialize()
  check(combatWire:find(";.totals;fresh=0;", 1, true) ~= nil or combatWire:find(";.totals;", 1, true) == nil,
    "F16. In-combat MPX export never claims fresh=1 totals")
  state.inCombat = false
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. PLUG-AND-PLAY UI (BugReport OpenCopyPopup, Options ScrollList + Calibration, Core)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- BugReport exported OpenCopyPopup with showSelectAll=true
  check(type(pkg.OpenCopyPopup) == "function", "G1. BugReport exports pkg.OpenCopyPopup")
  check(TL.OpenExportPopup() == true, "G2. TruthLayer.OpenExportPopup opens MPX copy popup")
  local expFrame = _G.MightiePackTruthExportFrame
  local expEdit = _G.MightiePackTruthExportEdit
  local expSelAll = _G.MightiePackTruthExportFrameSelectAll
  check(type(expFrame) == "table" and expFrame:IsShown() == true, "G3. Calibration export popup is shown")
  check(type(expEdit) == "table" and type(expEdit:GetText()) == "string" and expEdit:GetText():sub(1, 5) == "$MPX;",
    "G4. Calibration export popup EditBox holds the MPX v0.2 string")
  check(type(expSelAll) == "table", "G5. Calibration export popup includes Select All button")

  -- Options.lua ScrollList & Calibration buttons
  pkg.SyncOptionsRows()
  check(type(pkg.optionsScrollList) == "table", "G6. Options.lua wraps content in T.ScrollList")
  local boxes = pkg.optionsBoxes
  check(type(boxes.CalIntCrit) == "table" and type(boxes.CalSpirit) == "table"
    and type(boxes.CalReset) == "table" and type(boxes.CalExport) == "table",
    "G7. Options.lua exposes all 4 plug-and-play Calibration buttons")

  -- Status text rendered cleanly (not "unavailable")
  local sawIntStatus = false
  local function scanTexts(node, depth)
    if type(node) ~= "table" or depth > 8 then return end
    if type(node.GetText) == "function" then
      local ok, t = pcall(node.GetText, node)
      if ok and type(t) == "string" and t:find("0.0288%/Int", 1, true) then
        sawIntStatus = true
      end
    end
    local kids = type(node.GetChildren) == "function" and node:GetChildren() or node.children
    if type(kids) == "table" then
      for _, k in ipairs(kids) do scanTexts(k, depth + 1) end
    end
  end
  scanTexts(pkg.optionsPanel, 0)
  check(sawIntStatus, "G8. Pack Settings displays live formatted intCritSlope status text")

  -- Click Measure Int->Crit toggles label to Cancel Int->Crit, clicking again cancels
  local intClick = boxes.CalIntCrit:GetScript("OnClick")
  check(type(intClick) == "function", "G9. CalIntCrit has OnClick handler")
  intClick(boxes.CalIntCrit)
  check(TL.PendingGuided() == "intCritSlope", "G10. Clicking Measure Int->Crit starts guided capture")
  check(boxes.CalIntCrit:GetText() == "Cancel Int->Crit", "G11. Measure Int->Crit button toggles to Cancel Int->Crit")
  intClick(boxes.CalIntCrit)
  check(TL.PendingGuided() == nil and boxes.CalIntCrit:GetText() == "Measure Int->Crit",
    "G12. Clicking Cancel Int->Crit cancels guided capture and restores label")

  -- Click Reset clears all metrics
  local resetClick = boxes.CalReset:GetScript("OnClick")
  resetClick(boxes.CalReset)
  check(TL.Get("intCritSlope", 34, "25/0/0") == nil and TL.Get("spiritSlope", 34, "25/0/0") == nil,
    "G13. Clicking Reset clears all character calibration records")

  -- /mp status probe line
  local line = pkg.TruthLayerProbeLine()
  check(type(line) == "string" and line:find("truth cal:", 1, true) ~= nil,
    "G14. TruthLayerProbeLine returns formatted status probe")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. F-07 MULTI-TREE C_Traits SUPPORT (ReadTalentFingerprint + readBestEffortTraits)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local savedClassTalents = rawget(_G, "C_ClassTalents")
  local savedTraits = rawget(_G, "C_Traits")
  local singleTreeIDs = { 10 }
  local multiTreeIDs = { 10, SECRET, 20 }
  local activeTrees = singleTreeIDs

  rawset(_G, "C_ClassTalents", {
    GetActiveConfigID = function() return 777 end,
  })
  rawset(_G, "C_Traits", {
    GetConfigInfo = function() return { treeIDs = activeTrees } end,
    GetGroupDisplayInfoByTreeID = function(treeID)
      if treeID == 10 then
        return {
          { orderIndex = 1, groupID = 101 },
          { orderIndex = 0, groupID = 100 },
        }
      elseif treeID == 20 then
        return {
          { orderIndex = 1, groupID = 201 },
          { orderIndex = 0, groupID = 200 },
        }
      end
      return {}
    end,
    GetGroupCurrencyInfo = function(_, groupIDs)
      local spent = { [100] = 20, [101] = 5, [200] = 10, [201] = 3 }
      local out = {}
      for i, gid in ipairs(groupIDs) do
        out[i] = { traitNodeGroupID = gid, currencyInfos = { { spent = spent[gid] or 0 } } }
      end
      return out
    end,
    GetTreeNodes = function(treeID)
      if treeID == 10 then return { 300, 100 } end
      if treeID == 20 then return { 300, 200 } end -- 300 intentionally duplicated to check dedupe
      return {}
    end,
    GetNodeInfo = function(_, nid)
      local ranks = { [100] = 2, [200] = 1, [300] = 3 }
      return { ranksPurchased = ranks[nid] or 0 }
    end,
    GetTreeHash = function(treeID)
      if treeID == 10 then return { 0x0a, 0xbc } end
      if treeID == 20 then return { 0xde, 0x0f } end
      return nil
    end,
  })

  -- Single-tree output stays unchanged
  activeTrees = singleTreeIDs
  TL.InvalidateTalentCache()
  check(TL.ReadTalentFingerprint(true) == "20/5",
    "H1. single-tree ReadTalentFingerprint remains '20/5'")
  local snap1 = TL.CollectExportSnapshot({ anonymize = true })
  check(type(snap1) == "table" and type(snap1.spec) == "table"
    and snap1.spec.tal == "100=2,300=3" and snap1.spec.tree == "0abc",
    "H2. single-tree CollectExportSnapshot tal/tree unchanged (got "
      .. tostring(snap1 and snap1.spec and snap1.spec.tal) .. " / "
      .. tostring(snap1 and snap1.spec and snap1.spec.tree) .. ")")

  -- Multi-tree output collects across both trees (skipping secret treeID) and dedupes/sorts nodes
  activeTrees = multiTreeIDs
  TL.InvalidateTalentCache()
  local multiFp = TL.ReadTalentFingerprint(true)
  check(multiFp == "20/5/10/3",
    "H3. multi-tree ReadTalentFingerprint includes tree 10 and tree 20 (got " .. tostring(multiFp) .. ")")
  local snap2 = TL.CollectExportSnapshot({ anonymize = true })
  check(type(snap2) == "table" and type(snap2.spec) == "table"
    and snap2.spec.tal == "100=2,200=1,300=3" and snap2.spec.tree == "0abc,de0f",
    "H4. multi-tree CollectExportSnapshot tal dedupes+sorts and tree joins hashes (got "
      .. tostring(snap2 and snap2.spec and snap2.spec.tal) .. " / "
      .. tostring(snap2 and snap2.spec and snap2.spec.tree) .. ")")

  rawset(_G, "C_ClassTalents", savedClassTalents)
  rawset(_G, "C_Traits", savedTraits)
  TL.InvalidateTalentCache()
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- I. B4-03 / B4-04 / B4-08 / B4-25 REGRESSIONS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- B4-04: secret c.spent in C_Traits or secret pointsSpent in legacy tabs fails closed
  -- without fabricating "0/0/0" and without caching TL._cachedTalents.
  local savedCT, savedTr = rawget(_G, "C_ClassTalents"), rawget(_G, "C_Traits")
  rawset(_G, "C_ClassTalents", { GetActiveConfigID = function() return 777 end })
  rawset(_G, "C_Traits", {
    GetConfigInfo = function() return { treeIDs = { 10 } } end,
    GetGroupDisplayInfoByTreeID = function()
      return { { orderIndex = 0, groupID = 100 }, { orderIndex = 1, groupID = 101 } }
    end,
    GetGroupCurrencyInfo = function()
      return {
        { traitNodeGroupID = 100, currencyInfos = { { spent = 20 } } },
        { traitNodeGroupID = 101, currencyInfos = { { spent = SECRET } } },
      }
    end,
  })
  TL.InvalidateTalentCache()
  local fpSecret = TL.ReadTalentFingerprint(true)
  check(fpSecret == "none", "I1. secret c.spent fails closed to 'none' (got " .. tostring(fpSecret) .. ")")
  check(TL._cachedTalents == nil, "I2. secret c.spent does not cache _cachedTalents")

  -- Secret legacy tab pointsSpent fails closed and does not cache.
  rawset(_G, "C_ClassTalents", nil)
  rawset(_G, "C_Traits", nil)
  local savedGetTab = rawget(_G, "GetTalentTabInfo")
  rawset(_G, "GetTalentTabInfo", function(i)
    if i == 2 then return "Tab2", "", SECRET end
    return "Tab" .. tostring(i), "", 10
  end)
  TL.InvalidateTalentCache()
  local fpLegacy = TL.ReadTalentFingerprint(true)
  check(fpLegacy == "none", "I3. secret legacy pointsSpent fails closed to 'none' (got " .. tostring(fpLegacy) .. ")")
  check(TL._cachedTalents == nil, "I4. secret legacy pointsSpent does not cache _cachedTalents")
  rawset(_G, "GetTalentTabInfo", savedGetTab)
  rawset(_G, "C_ClassTalents", savedCT)
  rawset(_G, "C_Traits", savedTr)
  TL.InvalidateTalentCache()

  -- B4-08: reopenOnChange uses uppercase "MP5" and MigrateSpiritCal writes guards.MP5.
  check(type(TL.METRICS.spiritSlope.reopenOnChange) == "table"
    and TL.METRICS.spiritSlope.reopenOnChange[1] == "MP5",
    "I5. spiritSlope.reopenOnChange uses uppercase 'MP5'")
  MightiePackCharDB = {}
  ChestAdvisorDB = {
    spiritCal = {
      level = 60, talents = "20/5", slope = 0.04, mp5 = 12,
      spirit = 100, casting = 10.0, dSpirit = 10,
    },
  }
  TL.MigrateSpiritCal()
  local rec = MightiePackCharDB.truthLayer and MightiePackCharDB.truthLayer.metrics
    and MightiePackCharDB.truthLayer.metrics.spiritSlope
  check(type(rec) == "table" and type(rec.guards) == "table" and rec.guards.MP5 == 12 and rec.guards.mp5 == nil,
    "I6. MigrateSpiritCal writes guards = { MP5 = leg.mp5 }")

  -- B4-25: TL.ApplySpiritSlope is pure and registered on ca._freshTotalsDecorators.
  local mockCA = { _totals = function() return { level = 60, gearComplete = true } end }
  check(TL.Install(mockCA) == true, "I7. TL.Install succeeds on mockCA")
  check(type(mockCA._freshTotalsDecorators) == "table" and mockCA._freshTotalsDecorators[1] == TL.ApplySpiritSlope,
    "I8. TL.Install registers TL.ApplySpiritSlope on _freshTotalsDecorators")
  local fresh = { level = 60, truth = { spiritSlope = 0.04 } }
  TL.ApplySpiritSlope(fresh)
  check(fresh.spiritSlopeCasting == 0.04 and fresh.spiritSlope == 0.04,
    "I9. TL.ApplySpiritSlope attaches spiritSlopeCasting and spiritSlope")

  -- B4-08: TL.Install calls ScheduleReseed even when intCritSlope is calibrated
  -- if another PASSIVE_METRICS entry is missing.
  local origSched = TL.ScheduleReseed
  local schedCalls = 0
  TL.ScheduleReseed = function() schedCalls = schedCalls + 1; return true end
  TL._baselines = {}
  ChestAdvisorDB.truth = ChestAdvisorDB.truth or { version = 1, metrics = {} }
  ChestAdvisorDB.truth.metrics.intCritSlope = {
    level = 60, talents = "20/5", slope = 0.017, source = "manual",
    school = 2, gearCrit = 0,
  }
  local prevCT, prevTr = rawget(_G, "C_ClassTalents"), rawget(_G, "C_Traits")
  rawset(_G, "C_ClassTalents", nil)
  rawset(_G, "C_Traits", nil)
  TL.InvalidateTalentCache()
  local curTal = TL.ReadTalentFingerprint(true)
  ChestAdvisorDB.truth.metrics.intCritSlope.talents = curTal
  mockCA._totals()
  TL.ScheduleReseed = origSched
  rawset(_G, "C_ClassTalents", prevCT)
  rawset(_G, "C_Traits", prevTr)
  TL.InvalidateTalentCache()
  check(schedCalls >= 1, "I10. TL.Install checks all PASSIVE_METRICS before skipping ScheduleReseed")
end

-- B5-28 (B4-H-04): TL.StoreMetric refuses talents = "none" and secret talents.
do
  local savedCharDB = MightiePackCharDB
  MightiePackCharDB = {}
  local okNone = TL.StoreMetric("spiritSlope", 0.04, {
    level = 60, talents = "none", dX = 10, source = "manual",
  })
  check(okNone == false, "I11. B4-H-04: TL.StoreMetric refuses talents == 'none'")
  local stored = MightiePackCharDB.truthLayer and MightiePackCharDB.truthLayer.metrics
    and MightiePackCharDB.truthLayer.metrics.spiritSlope
  check(stored == nil, "I12. B4-H-04: TL.StoreMetric writes nothing on talents == 'none'")

  local SEC = setmetatable({ __secret = true }, {
    __eq = function() error("compared secret sentinel", 2) end,
  })
  local origIsSec = rawget(_G, "issecretvalue")
  rawset(_G, "issecretvalue", function(v) return rawequal(v, SEC) end)
  local okSec = TL.StoreMetric("spiritSlope", 0.04, {
    level = 60, talents = SEC, dX = 10, source = "manual",
  })
  check(okSec == false, "I13. B4-H-04: TL.StoreMetric refuses secret talents")
  local storedSec = MightiePackCharDB.truthLayer and MightiePackCharDB.truthLayer.metrics
    and MightiePackCharDB.truthLayer.metrics.spiritSlope
  check(storedSec == nil, "I14. B4-H-04: TL.StoreMetric writes nothing on secret talents")
  rawset(_G, "issecretvalue", origIsSec)
  MightiePackCharDB = savedCharDB
end

if failed == 0 then
  print(string.format("truth_layer_spec: ok (%d checks)", checks))
else
  print(string.format("truth_layer_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
