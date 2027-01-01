-- truth_layer_metrics_spec.lua — Truth Layer Phase 3 metric expansion.
--
-- Pins the four ranked metrics added after Slice 1's intCritSlope:
--   #2 agiCritSlope  (% physical crit per 1 Agi; channel-tagged melee/ranged)
--   #3 agiDodgeSlope (% dodge per 1 Agi; TWO confounders: gear Dodge AND Defense)
--   #4 spPerInt      (spell power per 1 Intellect)
--   #4 apPerInt      (attack power per 1 Intellect; channel-tagged)
--
-- Sections:
--   A. Metric descriptors (design §5.1 guards: x/y, confounders, minDelta,
--      range, drift tolerance, channel tag).
--   B. ComputeSlope: exact slope math + fail-closed gates per metric
--      (confounders incl. BOTH dodge confounders, minDelta, range, channel
--      change, gearComplete, level/talents/aura mismatch).
--   C. Live ReadPoint: UnitStat("player", 2) agility, GetCritChance /
--      GetRangedCritChance channel split, GetDodgeChance, GetSpellBonusDamage
--      minimum across schools, UnitAttackPower / UnitRangedAttackPower; combat
--      wall; secret walls on every new field; gearStats confounder copy.
--   D. Store / Get: version-stamped invalidation (build, interface, level,
--      talents, class), channel + guard provenance on the record.
--   E. Capture + zero-vendored-edit _totals injection: passive capture of
--      agiCrit + agiDodge from ONE clean Agi swap, drift replacement, guided
--      capture for every new metric, totals.truth.agiCritSlope / agiCritChannel
--      / agiDodgeSlope / spPerInt / apPerInt, status text + probe line.
--   F. MPX export includes the new metrics (value, channel, guards).
--   G. Consumers: Physical (melee + ranged channel gating, spPerInt/apPerInt
--      overrides), Threat (Prot Paladin incl. the unscaled T.AGI_PER_CRIT fix,
--      Prot Warrior, Feral Bear), Tank (agiDodgeSlope). Zero-regression: every
--      model answers identically when truth is absent vs empty, and an
--      off-channel record never changes a verdict.
--   H. Plug-and-play UI: Measure buttons + status lines for the new metrics,
--      probe line, /mp cal dispatch.
--
-- Run from the repo root:  lua5.1 tests/truth_layer_metrics_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\\\]tests[/\\\\][^/\\\\]+$") or "."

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
  agility = 70,
  spellCrit = 5.4200,
  spellCritBySchool = nil,
  physCrit = 12.0,
  rangedCrit = 9.0,
  dodge = 11.0,
  spellPower = 40,
  spellPowerBySchool = nil,
  attackPower = { base = 700, pos = 0, neg = 0 },
  rangedAttackPower = { base = 500, pos = 0, neg = 0 },
  manaBase = 14.0,
  manaCast = 4.20,
  gearStats = { Crit = 0, MP5 = 0 },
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
  return "Player", state.class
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
  elseif idx == 2 then
    if state.secretField == "agility" then return 0, SECRET end
    return state.agility, state.agility, 0, 0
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
GetCritChance = function()
  if state.secretField == "physCrit" then return SECRET end
  return state.physCrit
end
GetRangedCritChance = function()
  if state.secretField == "rangedCrit" then return SECRET end
  return state.rangedCrit
end
GetDodgeChance = function()
  if state.secretField == "dodge" then return SECRET end
  return state.dodge
end
GetSpellBonusDamage = function(school)
  if state.secretField == "spellPower" then return SECRET end
  if type(state.spellPowerBySchool) == "table" then
    return state.spellPowerBySchool[school]
  end
  return state.spellPower
end
UnitAttackPower = function()
  local a = state.attackPower
  if state.secretField == "attackPower" then return SECRET, 0, 0 end
  return a.base, a.pos, a.neg
end
UnitRangedAttackPower = function()
  local a = state.rangedAttackPower
  if state.secretField == "attackPower" then return SECRET, 0, 0 end
  return a.base, a.pos, a.neg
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

local function copyTable(srcT, out)
  out = out or {}
  for k, v in pairs(srcT) do out[k] = v end
  return out
end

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
      stats = { Intellect = state.intellect, Spirit = state.spirit, Stamina = 150,
        Strength = 80, Agility = state.agility, Armor = 1800 },
      pool = 2400,
      bonusHealing = 90,
      bonusDamage = 40,
      bonusDamageSchool = state.spellPower,
      crit = state.spellCrit,
      meleeCrit = state.physCrit,
      rangedCrit = state.rangedCrit,
      haste = 0,
      regenCasting = state.manaCast,
      gearStats = copyTable(state.gearStats),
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
ChestAdvisorDB = { role = {} }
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
loadFile("Modules/Models/Physical.lua")
loadFile("Modules/Models/Tank.lua")
loadFile("Modules/Models/Threat.lua")
loadFile("Modules/Models/TruthLayer.lua")
loadFile("Modules/Models/SpiritCal.lua")
loadFile("BugReport.lua")
loadFile("Options.lua")

local TL = pkg.Models.TruthLayer
local Physical = pkg.Models.Physical
local Tank = pkg.Models.Tank
local Threat = pkg.Models.Threat

check(type(TL) == "table", "setup: pkg.Models.TruthLayer loaded")
check(type(Physical) == "table" and type(Physical.judge) == "function",
  "setup: Physical model loaded")
check(type(Tank) == "table" and type(Tank.judge) == "function", "setup: Tank model loaded")
check(type(Threat) == "table" and type(Threat.judge) == "function", "setup: Threat model loaded")

local function hasValue(t, v)
  for _, x in ipairs(t or {}) do
    if x == v then return true end
  end
  return false
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. METRIC DESCRIPTORS (design §5.1 guards)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local agiCrit = TL.METRICS.agiCritSlope
  check(type(agiCrit) == "table", "A1. agiCritSlope descriptor registered")
  check(type(agiCrit) == "table" and agiCrit.xField == "agility" and agiCrit.yField == "physCrit",
    "A2. agiCritSlope reads agility -> physCrit")
  check(type(agiCrit) == "table" and hasValue(agiCrit.confounders, "Crit"),
    "A3. agiCritSlope declares the gear Crit confounder")
  check(type(agiCrit) == "table" and agiCrit.minDelta == 5
    and agiCrit.minSlope == 0.005 and agiCrit.maxSlope == 0.50,
    "A4. agiCritSlope guards: |dAgi| >= 5, slope in [0.005, 0.50]")
  check(type(agiCrit) == "table" and agiCrit.requireChannel == true
    and type(agiCrit.driftTolerance) == "number",
    "A5. agiCritSlope is channel-tagged with a drift tolerance")

  local agiDodge = TL.METRICS.agiDodgeSlope
  check(type(agiDodge) == "table" and agiDodge.xField == "agility" and agiDodge.yField == "dodge",
    "A6. agiDodgeSlope reads agility -> dodge")
  check(type(agiDodge) == "table" and hasValue(agiDodge.confounders, "Dodge")
    and hasValue(agiDodge.confounders, "Defense"),
    "A7. agiDodgeSlope declares BOTH confounders (gear Dodge AND gear Defense)")
  check(type(agiDodge) == "table" and agiDodge.minDelta == 5
    and agiDodge.minSlope == 0.005 and agiDodge.maxSlope == 0.50,
    "A8. agiDodgeSlope guards: |dAgi| >= 5, slope in [0.005, 0.50]")

  local spInt = TL.METRICS.spPerInt
  check(type(spInt) == "table" and spInt.xField == "intellect" and spInt.yField == "spellPower",
    "A9. spPerInt reads intellect -> spellPower")
  check(type(spInt) == "table" and hasValue(spInt.confounders, "SpellPower")
    and hasValue(spInt.confounders, "Healing"),
    "A10. spPerInt declares the gear spell-power / healing confounders")
  check(type(spInt) == "table" and spInt.minDelta == 5
    and spInt.minSlope == 0.05 and spInt.maxSlope == 2.0,
    "A11. spPerInt guards: |dInt| >= 5, slope in [0.05, 2.0]")

  local apInt = TL.METRICS.apPerInt
  check(type(apInt) == "table" and apInt.xField == "intellect" and apInt.yField == "attackPower",
    "A12. apPerInt reads intellect -> attackPower")
  check(type(apInt) == "table" and hasValue(apInt.confounders, "AttackPower")
    and hasValue(apInt.confounders, "Strength") and hasValue(apInt.confounders, "Agility"),
    "A13. apPerInt declares the gear AP / Strength / Agility confounders")
  check(type(apInt) == "table" and apInt.requireChannel == true
    and apInt.minDelta == 5 and apInt.minSlope == 0.05 and apInt.maxSlope == 5.0,
    "A14. apPerInt is channel-tagged, |dInt| >= 5, slope in [0.05, 5.0]")

  for _, mid in ipairs({ "intCritSlope", "spiritSlope", "agiCritSlope", "agiDodgeSlope",
    "spPerInt", "apPerInt" }) do
    check(hasValue(TL.METRIC_ORDER, mid), "A15. METRIC_ORDER includes " .. mid)
  end
  for _, mid in ipairs({ "intCritSlope", "agiCritSlope", "agiDodgeSlope", "spPerInt", "apPerInt" }) do
    check(hasValue(TL.PASSIVE_METRICS, mid), "A16. PASSIVE_METRICS includes " .. mid)
  end
  check(not hasValue(TL.PASSIVE_METRICS, "spiritSlope"),
    "A17. PASSIVE_METRICS leaves spiritSlope to its own SpiritCal capture path")

  local okUnknown, whyUnknown = TL.ComputeSlope("notAMetric", {
    level = 60, talents = "0/0/0", auraHash = "", gearComplete = true,
  }, {
    level = 60, talents = "0/0/0", auraHash = "", gearComplete = true,
  })
  check(okUnknown == nil and type(whyUnknown) == "string" and whyUnknown:find("unknown metric", 1, true),
    "A18. ComputeSlope refuses an unknown metric id")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. PURE SLOPE MATH + FAIL-CLOSED GATES
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local function basePoint(over)
    local p = {
      level = 60, talents = "0/0/0", auraHash = "Blessing of Might",
      gearComplete = true, gearStats = { Crit = 0, MP5 = 0, Dodge = 0, Defense = 0,
        SpellPower = 0, Healing = 0, AttackPower = 0, Strength = 0, Agility = 0 },
      channel = "melee",
      agility = 100, physCrit = 20.00, dodge = 10.00,
      intellect = 100, spellPower = 40, attackPower = 700,
    }
    if type(over) == "table" then
      for k, v in pairs(over) do
        if k == "gearStats" then
          p.gearStats = copyTable(p.gearStats)
          for gk, gv in pairs(v) do p.gearStats[gk] = gv end
        else
          p[k] = v
        end
      end
    end
    return p
  end

  -- ── agiCritSlope ──────────────────────────────────────────────────────────
  local c1 = basePoint()
  local c2 = basePoint({ agility = 110, physCrit = 20.00 + 10 * 0.05 })
  local s, w = TL.ComputeSlope("agiCritSlope", c1, c2)
  check(near(s, 0.05, 1e-12) and w == nil,
    "B1. agiCritSlope computes exact 0.05 %/Agi (20 Agi per 1% at 60)")

  local cBadCrit = basePoint({ agility = 110, physCrit = 20.75, gearStats = { Crit = 14 } })
  local sBad, wBad = TL.ComputeSlope("agiCritSlope", c1, cBadCrit)
  check(sBad == nil and type(wBad) == "string" and wBad:find("Crit", 1, true),
    "B2. agiCritSlope refuses when gear Crit changes between samples")

  local cBadChannel = basePoint({ agility = 110, physCrit = 20.50, channel = "ranged" })
  local sCh, wCh = TL.ComputeSlope("agiCritSlope", c1, cBadChannel)
  check(sCh == nil and type(wCh) == "string" and wCh:find("channel", 1, true),
    "B3. agiCritSlope refuses a channel change between samples (melee vs ranged)")

  local cSmall = basePoint({ agility = 104, physCrit = 20.20 })
  check(TL.ComputeSlope("agiCritSlope", c1, cSmall) == nil,
    "B4. agiCritSlope refuses |dAgi| < 5")

  local cHigh = basePoint({ agility = 110, physCrit = 27.00 })
  check(TL.ComputeSlope("agiCritSlope", c1, cHigh) == nil,
    "B5. agiCritSlope refuses a slope above 0.50 %/Agi")
  local cLow = basePoint({ agility = 110, physCrit = 20.02 })
  check(TL.ComputeSlope("agiCritSlope", c1, cLow) == nil,
    "B6. agiCritSlope refuses a slope below 0.005 %/Agi")

  local cIncomplete = basePoint({ agility = 110, physCrit = 20.50, gearComplete = false })
  check(TL.ComputeSlope("agiCritSlope", c1, cIncomplete) == nil,
    "B7. agiCritSlope refuses gearComplete == false")
  check(TL.ComputeSlope("agiCritSlope", c1, basePoint({ level = 61, agility = 110, physCrit = 20.50 })) == nil,
    "B8. agiCritSlope refuses a level change")
  check(TL.ComputeSlope("agiCritSlope", c1, basePoint({ talents = "5/0/0", agility = 110, physCrit = 20.50 })) == nil,
    "B9. agiCritSlope refuses a talent change")
  check(TL.ComputeSlope("agiCritSlope", c1, basePoint({ auraHash = "", agility = 110, physCrit = 20.50 })) == nil,
    "B10. agiCritSlope refuses an aura change")

  -- ── agiDodgeSlope (TWO confounders) ───────────────────────────────────────
  local d1 = basePoint()
  local d2 = basePoint({ agility = 110, dodge = 10.00 + 10 * 0.05 })
  local sd, wd = TL.ComputeSlope("agiDodgeSlope", d1, d2)
  check(near(sd, 0.05, 1e-12) and wd == nil, "B11. agiDodgeSlope computes exact 0.05 %/Agi")

  local dBadDodge = basePoint({ agility = 110, dodge = 10.90, gearStats = { Dodge = 12 } })
  local sdd, wdd = TL.ComputeSlope("agiDodgeSlope", d1, dBadDodge)
  check(sdd == nil and type(wdd) == "string" and wdd:find("Dodge", 1, true),
    "B12. agiDodgeSlope refuses when gear Dodge changes between samples")

  local dBadDef = basePoint({ agility = 110, dodge = 10.90, gearStats = { Defense = 15 } })
  local sdf, wdf = TL.ComputeSlope("agiDodgeSlope", d1, dBadDef)
  check(sdf == nil and type(wdf) == "string" and wdf:find("Defense", 1, true),
    "B13. agiDodgeSlope refuses when gear Defense changes between samples (second confounder)")

  check(TL.ComputeSlope("agiDodgeSlope", d1, basePoint({ agility = 104, dodge = 10.20 })) == nil,
    "B14. agiDodgeSlope refuses |dAgi| < 5")
  check(TL.ComputeSlope("agiDodgeSlope", d1, basePoint({ agility = 110, dodge = 16.00 })) == nil,
    "B15. agiDodgeSlope refuses a slope above 0.50 %/Agi")
  check(TL.ComputeSlope("agiDodgeSlope", d1, basePoint({ agility = 110, dodge = 10.02 })) == nil,
    "B16. agiDodgeSlope refuses a slope below 0.005 %/Agi")

  -- ── spPerInt ──────────────────────────────────────────────────────────────
  local s1 = basePoint()
  local s2 = basePoint({ intellect = 110, spellPower = 40 + 10 * 0.30 })
  local ss, ws = TL.ComputeSlope("spPerInt", s1, s2)
  check(near(ss, 0.30, 1e-12) and ws == nil, "B17. spPerInt computes exact 0.30 SP/Int")

  local sBadSP = basePoint({ intellect = 110, spellPower = 43.0, gearStats = { SpellPower = 20 } })
  local ssp, wsp = TL.ComputeSlope("spPerInt", s1, sBadSP)
  check(ssp == nil and type(wsp) == "string" and wsp:find("SpellPower", 1, true),
    "B18. spPerInt refuses when gear SpellPower changes between samples")

  local sBadHeal = basePoint({ intellect = 110, spellPower = 43.0, gearStats = { Healing = 30 } })
  local ssh, wsh = TL.ComputeSlope("spPerInt", s1, sBadHeal)
  check(ssh == nil and type(wsh) == "string" and wsh:find("Healing", 1, true),
    "B19. spPerInt refuses when gear Healing changes between samples")

  check(TL.ComputeSlope("spPerInt", s1, basePoint({ intellect = 104, spellPower = 41.2 })) == nil,
    "B20. spPerInt refuses |dInt| < 5")
  check(TL.ComputeSlope("spPerInt", s1, basePoint({ intellect = 110, spellPower = 70 })) == nil,
    "B21. spPerInt refuses a slope above 2.0 SP/Int")
  check(TL.ComputeSlope("spPerInt", s1, basePoint({ intellect = 110, spellPower = 40.1 })) == nil,
    "B22. spPerInt refuses a slope below 0.05 SP/Int")

  -- ── apPerInt ──────────────────────────────────────────────────────────────
  local a1 = basePoint()
  local a2 = basePoint({ intellect = 110, attackPower = 700 + 10 * 1.0 })
  local sa, wa = TL.ComputeSlope("apPerInt", a1, a2)
  check(near(sa, 1.0, 1e-12) and wa == nil, "B23. apPerInt computes exact 1.0 AP/Int")

  local aBadAP = basePoint({ intellect = 110, attackPower = 710, gearStats = { AttackPower = 30 } })
  local sap, wap = TL.ComputeSlope("apPerInt", a1, aBadAP)
  check(sap == nil and type(wap) == "string" and wap:find("AttackPower", 1, true),
    "B24. apPerInt refuses when gear AttackPower changes between samples")

  local aBadStr = basePoint({ intellect = 110, attackPower = 710, gearStats = { Strength = 10 } })
  local sas, was = TL.ComputeSlope("apPerInt", a1, aBadStr)
  check(sas == nil and type(was) == "string" and was:find("Strength", 1, true),
    "B25. apPerInt refuses when gear Strength changes between samples")

  local aBadAgi = basePoint({ intellect = 110, attackPower = 710, gearStats = { Agility = 10 } })
  local saa, waa = TL.ComputeSlope("apPerInt", a1, aBadAgi)
  check(saa == nil and type(waa) == "string" and waa:find("Agility", 1, true),
    "B26. apPerInt refuses when gear Agility changes between samples")

  local aBadCh = basePoint({ intellect = 110, attackPower = 710, channel = "ranged" })
  local sac, wac = TL.ComputeSlope("apPerInt", a1, aBadCh)
  check(sac == nil and type(wac) == "string" and wac:find("channel", 1, true),
    "B27. apPerInt refuses a channel change between samples")

  check(TL.ComputeSlope("apPerInt", a1, basePoint({ intellect = 104, attackPower = 704 })) == nil,
    "B28. apPerInt refuses |dInt| < 5")
  check(TL.ComputeSlope("apPerInt", a1, basePoint({ intellect = 110, attackPower = 800 })) == nil,
    "B29. apPerInt refuses a slope above 5.0 AP/Int")
  check(TL.ComputeSlope("apPerInt", a1, basePoint({ intellect = 110, attackPower = 700.1 })) == nil,
    "B30. apPerInt refuses a slope below 0.05 AP/Int")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. LIVE READPOINT (client APIs, channel split, combat + secret walls)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Paladin (melee channel)
  state.class = "PALADIN"
  state.gearStats = { Crit = 0, MP5 = 0, Dodge = 12, Defense = 15 }
  local pt, why = TL.ReadPoint()
  check(pt ~= nil and why == nil, "C1. ReadPoint answers out of combat")
  check(pt ~= nil and pt.agility == state.agility and pt.physCrit == state.physCrit,
    "C2. ReadPoint reads agility (UnitStat 2) and melee crit (GetCritChance)")
  check(pt ~= nil and pt.channel == "melee", "C3. non-Hunter reads the melee channel")
  check(pt ~= nil and pt.dodge == state.dodge, "C4. ReadPoint reads dodge (GetDodgeChance)")
  check(pt ~= nil and pt.spellPower == state.spellPower,
    "C5. ReadPoint reads spell power (GetSpellBonusDamage minimum across schools)")
  check(pt ~= nil and pt.attackPower == state.attackPower.base,
    "C6. ReadPoint reads melee attack power (UnitAttackPower base + pos + neg)")
  check(pt ~= nil and type(pt.gearStats) == "table"
    and pt.gearStats.Dodge == 12 and pt.gearStats.Defense == 15,
    "C7. ReadPoint carries the worn-gear Dodge and Defense confounders off gearStats")

  -- Spell power is the MINIMUM across the six schools
  state.spellPowerBySchool = { [2] = 100, [3] = 90, [4] = 100, [5] = 100, [6] = 100, [7] = 100 }
  local ptMin = TL.ReadPoint()
  check(ptMin ~= nil and ptMin.spellPower == 90,
    "C8. spell power read takes the minimum across schools 2..7")
  state.spellPowerBySchool = nil

  -- Hunter: ranged channel
  state.class = "HUNTER"
  state.attackPower = { base = 300, pos = 0, neg = 0 }
  state.rangedAttackPower = { base = 950, pos = 40, neg = 0 }
  local ph = TL.ReadPoint()
  check(ph ~= nil and ph.channel == "ranged" and ph.physCrit == state.rangedCrit,
    "C9. Hunter reads the ranged channel (GetRangedCritChance)")
  check(ph ~= nil and ph.attackPower == 990,
    "C10. Hunter reads Ranged Attack Power (base + pos + neg)")
  state.class = "PALADIN"
  state.attackPower = { base = 700, pos = 0, neg = 0 }

  -- Combat wall
  state.inCombat = true
  local cpt, cwhy = TL.ReadPoint()
  check(cpt == nil and cwhy == "in combat", "C11. ReadPoint fails closed in combat")
  state.inCombat = false

  -- Secret walls on every new field
  local secretFields = {
    { "agility", "agility is secret" },
    { "physCrit", "physical crit is secret" },
    { "dodge", "dodge is secret" },
    { "spellPower", "spell power is secret" },
    { "attackPower", "attack power is secret" },
  }
  for _, sf in ipairs(secretFields) do
    state.secretField = sf[1]
    local sp, swhy = TL.ReadPoint()
    check(sp == nil and type(swhy) == "string" and swhy:find("secret", 1, true),
      "C12. ReadPoint fails closed on secret " .. sf[1] .. " (got " .. tostring(swhy) .. ")")
  end
  state.secretField = "rangedCrit"
  state.class = "HUNTER"
  local hsec, hwhy = TL.ReadPoint()
  check(hsec == nil and type(hwhy) == "string" and hwhy:find("secret", 1, true),
    "C13. Hunter ReadPoint fails closed on secret ranged crit")
  state.class = "PALADIN"
  state.secretField = nil
  state.gearStats = { Crit = 0, MP5 = 0 }
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. STORE / GET: provenance + version-stamped invalidation
-- ═══════════════════════════════════════════════════════════════════════════════
do
  TL.ClearAll()
  local okAgi = TL.StoreMetric("agiCritSlope", 0.045, {
    class = "PALADIN", level = 34, talents = "25/0/0", clientBuild = "70862",
    interface = "16001", source = "passive", dX = 10, channel = "melee", gearCrit = 0,
    guards = { Crit = 0, channel = "melee" },
  })
  check(okAgi == true, "D1. StoreMetric stores agiCritSlope")
  local rec = TL.GetRecord("agiCritSlope", 34, "25/0/0")
  check(type(rec) == "table" and near(rec.value, 0.045, 1e-12) and rec.channel == "melee",
    "D2. agiCritSlope record carries its channel tag")

  local okDodge = TL.StoreMetric("agiDodgeSlope", 0.0883, {
    class = "PALADIN", level = 34, talents = "25/0/0", clientBuild = "70862",
    interface = "16001", source = "passive", dX = 10, gearDodge = 0, gearDefense = 0,
  })
  check(okDodge == true, "D3. StoreMetric stores agiDodgeSlope")
  local drec = TL.GetRecord("agiDodgeSlope", 34, "25/0/0")
  check(type(drec) == "table" and near(drec.value, 0.0883, 1e-12)
    and drec.gearDodge == 0 and drec.gearDefense == 0,
    "D4. agiDodgeSlope record carries both confounder guards (gearDodge, gearDefense)")

  check(TL.StoreMetric("spPerInt", 0.30, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided", dX = 10,
    gearSpellPower = 0, gearHealing = 0,
  }) == true, "D5. StoreMetric stores spPerInt")
  check(TL.StoreMetric("apPerInt", 1.0, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided", dX = 10,
    channel = "melee", gearAttackPower = 0,
  }) == true, "D6. StoreMetric stores apPerInt")
  local arec = TL.GetRecord("apPerInt", 34, "25/0/0")
  check(type(arec) == "table" and arec.channel == "melee" and near(arec.value, 1.0, 1e-12),
    "D7. apPerInt record carries its channel tag")

  -- Out-of-range values never store
  check(TL.StoreMetric("agiCritSlope", 0.001, { level = 34, talents = "25/0/0" }) == false,
    "D8. StoreMetric refuses an out-of-range agiCritSlope value")
  check(TL.StoreMetric("agiDodgeSlope", 0.9, { level = 34, talents = "25/0/0" }) == false,
    "D9. StoreMetric refuses an out-of-range agiDodgeSlope value")
  check(TL.StoreMetric("spPerInt", 3.0, { level = 34, talents = "25/0/0" }) == false,
    "D10. StoreMetric refuses an out-of-range spPerInt value")
  check(TL.StoreMetric("apPerInt", 9.0, { level = 34, talents = "25/0/0" }) == false,
    "D11. StoreMetric refuses an out-of-range apPerInt value")

  -- Version-stamped invalidation on read
  check(near(TL.Get("agiCritSlope", 34, "25/0/0"), 0.045, 1e-12),
    "D12. Get returns agiCritSlope when build/interface/level/talents/class match")
  state.build = "71999"
  check(TL.Get("agiCritSlope", 34, "25/0/0") == nil and TL.Get("agiDodgeSlope", 34, "25/0/0") == nil,
    "D13. clientBuild change invalidates every new metric on read")
  state.build = "70862"
  state.interface = 16002
  check(TL.Get("agiCritSlope", 34, "25/0/0") == nil,
    "D14. interface change invalidates agiCritSlope on read")
  state.interface = 16001
  check(TL.Get("agiCritSlope", 35, "25/0/0") == nil, "D15. level change invalidates agiCritSlope")
  check(TL.Get("agiCritSlope", 34, "20/5/0") == nil, "D16. talent change invalidates agiCritSlope")
  state.class = "MAGE"
  check(TL.Get("agiCritSlope", 34, "25/0/0") == nil, "D17. class mismatch invalidates agiCritSlope")
  state.class = "PALADIN"
  check(TL.Get("agiDodgeSlope", 34, "25/0/0") ~= nil and TL.Get("spPerInt", 34, "25/0/0") ~= nil
    and TL.Get("apPerInt", 34, "25/0/0") ~= nil,
    "D18. the other new metrics still read on the matching character")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. CAPTURE, DRIFT, GUIDED, _totals INJECTION, STATUS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  TL.ClearAll()
  state.class = "PALADIN"
  state.agility = 100
  state.physCrit = 20.00
  state.dodge = 10.00
  state.inCombat = false

  -- Baseline then one clean +10 Agi swap (+0.05 %c/Agi melee, +0.0883 %dodge/Agi)
  check(TL.SeedPassive() == true, "E1. SeedPassive records the Agi baseline")
  local prevInv = invalidatedCount
  state.agility = 110
  state.physCrit = 20.00 + 10 * 0.05
  state.dodge = 10.00 + 10 * 0.0883
  check(TL.OnEquipmentChanged() == true, "E2. one clean Agi swap calibrates passive slopes")
  local acRec = TL.GetRecord("agiCritSlope", 34, "25/0/0")
  local adRec = TL.GetRecord("agiDodgeSlope", 34, "25/0/0")
  check(type(acRec) == "table" and near(acRec.value, 0.05, 1e-9) and acRec.channel == "melee",
    "E3. passive capture settles agiCritSlope = 0.05 %/Agi on the melee channel")
  check(type(adRec) == "table" and near(adRec.value, 0.0883, 1e-9),
    "E4. the SAME swap settles agiDodgeSlope = 0.0883 %/Agi")
  check(acRec ~= nil and acRec.source == "passive" and adRec ~= nil and adRec.source == "passive",
    "E5. passive records are stamped source = passive")
  check(invalidatedCount > prevInv, "E6. calibration invalidates ChestAdvisor judgements")

  -- _totals injection (zero vendored edit)
  TL.StoreMetric("spPerInt", 0.30, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided", dX = 10,
    gearSpellPower = 0, gearHealing = 0,
  })
  TL.StoreMetric("apPerInt", 1.0, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided", dX = 10,
    channel = "melee", gearAttackPower = 0,
  })
  local tot = ChestAdvisor._totals()
  check(type(tot) == "table" and type(tot.truth) == "table",
    "E7. ChestAdvisor._totals() carries the injected truth table")
  check(tot ~= nil and tot.truth ~= nil and near(tot.truth.agiCritSlope, 0.05, 1e-9)
    and tot.truth.agiCritChannel == "melee",
    "E8. totals.truth carries agiCritSlope + its channel tag")
  check(tot ~= nil and tot.truth ~= nil and near(tot.truth.agiDodgeSlope, 0.0883, 1e-9),
    "E9. totals.truth carries agiDodgeSlope")
  check(tot ~= nil and tot.truth ~= nil and near(tot.truth.spPerInt, 0.30, 1e-9)
    and near(tot.truth.apPerInt, 1.0, 1e-9) and tot.truth.apPerIntChannel == "melee",
    "E10. totals.truth carries spPerInt and apPerInt (+ its channel tag)")

  -- Drift replacement (> driftTolerance 0.001) on agiCritSlope
  check(TL.SeedPassive() == true, "E11. SeedPassive seeds a fresh baseline")
  state.agility = 120
  state.physCrit = 20.50 + 10 * 0.08
  state.dodge = 10.883 + 10 * 0.0883
  check(TL.OnEquipmentChanged() == true, "E12. drift > 0.001 replaces the agiCritSlope record")
  local driftRec = TL.GetRecord("agiCritSlope", 34, "25/0/0")
  check(type(driftRec) == "table" and near(driftRec.value, 0.08, 1e-9) and driftRec.driftReplaces == 1,
    "E13. drift replacement updates the value and increments driftReplaces")
  local dodgeRec2 = TL.GetRecord("agiDodgeSlope", 34, "25/0/0")
  check(type(dodgeRec2) == "table" and near(dodgeRec2.value, 0.0883, 1e-6),
    "E14. an unchanged agiDodgeSlope inside drift tolerance is not replaced")

  -- Guided capture: agiDodgeSlope
  TL.ClearAll()
  state.agility = 100
  state.dodge = 10.00
  check(TL.StartGuided("agiDodgeSlope") == true, "E15. StartGuided('agiDodgeSlope') arms guided capture")
  check(TL.PendingGuided() == "agiDodgeSlope", "E16. PendingGuided reports agiDodgeSlope")
  state.agility = 110
  state.dodge = 10.00 + 10 * 0.090
  check(TL.OnEquipmentChanged() == true, "E17. guided Agi swap completes agiDodgeSlope")
  check(TL.PendingGuided() == nil, "E18. PendingGuided clears after guided completion")
  local gd = TL.GetRecord("agiDodgeSlope", 34, "25/0/0")
  check(type(gd) == "table" and gd.source == "guided" and near(gd.value, 0.090, 1e-9),
    "E19. guided agiDodgeSlope record stores the exact slope with source = guided")

  -- Guided capture: spPerInt
  TL.ClearAll()
  state.intellect = 100
  state.spellPower = 40
  check(TL.StartGuided("spPerInt") == true, "E20. StartGuided('spPerInt') arms guided capture")
  state.intellect = 110
  state.spellPower = 40 + 10 * 0.42
  check(TL.OnEquipmentChanged() == true, "E21. guided Int swap completes spPerInt")
  local gs = TL.GetRecord("spPerInt", 34, "25/0/0")
  check(type(gs) == "table" and gs.source == "guided" and near(gs.value, 0.42, 1e-9),
    "E22. guided spPerInt record stores 0.42 SP/Int")

  -- Guided capture: apPerInt (melee channel on a Paladin)
  TL.ClearAll()
  state.intellect = 100
  state.attackPower = { base = 700, pos = 0, neg = 0 }
  check(TL.StartGuided("apPerInt") == true, "E23. StartGuided('apPerInt') arms guided capture")
  state.intellect = 110
  state.attackPower = { base = 700 + 10 * 1.0, pos = 0, neg = 0 }
  check(TL.OnEquipmentChanged() == true, "E24. guided Int swap completes apPerInt")
  local ga = TL.GetRecord("apPerInt", 34, "25/0/0")
  check(type(ga) == "table" and ga.source == "guided" and near(ga.value, 1.0, 1e-9)
    and ga.channel == "melee", "E25. guided apPerInt record stores 1.0 AP/Int, melee channel")

  -- A swap that moves no qualifying delta must NOT store (fail closed)
  TL.ClearAll()
  state.agility = 100
  state.physCrit = 25.0
  state.dodge = 12.0
  check(TL.SeedPassive() == true, "E26. SeedPassive seeds a baseline")
  state.agility = 102 -- |dAgi| = 2 < 5
  state.physCrit = 25.2
  state.dodge = 12.2
  check(TL.OnEquipmentChanged() == false, "E27. a swap below minDelta calibrates nothing")
  check(TL.Get("agiCritSlope", 34, "25/0/0") == nil and TL.Get("agiDodgeSlope", 34, "25/0/0") == nil,
    "E28. nothing was stored from the too-small swap")

  -- Status text + probe line
  check(type(TL.StatusText("agiCritSlope")) == "string"
    and TL.StatusText("agiCritSlope"):find("unmeasured", 1, true),
    "E29. unmeasured agiCritSlope renders an unmeasured status")
  TL.StoreMetric("agiCritSlope", 0.045, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided", dX = 10,
    channel = "melee", gearCrit = 0,
  })
  local acText = TL.StatusText("agiCritSlope")
  check(type(acText) == "string" and acText:find("%/Agi", 1, true) ~= nil
    and acText:find("melee", 1, true) ~= nil,
    "E30. measured agiCritSlope status prints %/Agi and the channel")
  local line = TL.ProbeLine()
  check(type(line) == "string" and line:find("truth cal:", 1, true) ~= nil
    and line:find("agiCrit", 1, true) ~= nil and line:find("agiDodge", 1, true) ~= nil
    and line:find("spPerInt", 1, true) ~= nil and line:find("apPerInt", 1, true) ~= nil,
    "E31. probe line reports the new metrics alongside intCrit and spirit")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. MPX EXPORT INCLUDES THE NEW METRICS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  TL.ClearAll()
  TL.StoreMetric("agiCritSlope", 0.045, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided",
    dX = 10, x1 = 100, x2 = 110, y1 = 20.0, y2 = 20.45, channel = "melee", gearCrit = 0,
  })
  TL.StoreMetric("agiDodgeSlope", 0.0883, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided",
    dX = 10, x1 = 100, x2 = 110, y1 = 10.0, y2 = 10.883, gearDodge = 0, gearDefense = 0,
  })
  TL.StoreMetric("spPerInt", 0.42, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided",
    dX = 10, x1 = 100, x2 = 110, y1 = 40, y2 = 44.2, gearSpellPower = 0, gearHealing = 0,
  })
  TL.StoreMetric("apPerInt", 1.0, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided",
    dX = 10, x1 = 100, x2 = 110, y1 = 700, y2 = 710, channel = "melee", gearAttackPower = 0,
  })
  local wire = TL.Serialize()
  check(wire:sub(1, 5) == "$MPX;" and wire:sub(-1) == "$" and wire:find("\n") == nil,
    "F1. MPX wire is single-line and framed")
  check(wire:find("agiCritSlope%.value=") ~= nil and near(tonumber(wire:match("agiCritSlope%.value=([^;$]+)")), 0.045, 1e-12),
    "F2. export carries agiCritSlope.value at full precision")
  check(wire:find("agiCritSlope.channel=melee", 1, true) ~= nil,
    "F3. export carries the agiCritSlope channel tag")
  check(wire:find("agiDodgeSlope%.value=") ~= nil and near(tonumber(wire:match("agiDodgeSlope%.value=([^;$]+)")), 0.0883, 1e-12),
    "F4. export carries agiDodgeSlope.value")
  check(wire:find("agiDodgeSlope.gearDodge=0", 1, true) ~= nil
    and wire:find("agiDodgeSlope.gearDefense=0", 1, true) ~= nil,
    "F5. export carries both agiDodgeSlope confounder guards")
  check(wire:find("spPerInt%.value=") ~= nil and near(tonumber(wire:match("spPerInt%.value=([^;$]+)")), 0.42, 1e-12),
    "F6. export carries spPerInt.value")
  check(wire:find("apPerInt%.value=") ~= nil and near(tonumber(wire:match("apPerInt%.value=([^;$]+)")), 1.0, 1e-12)
    and wire:find("apPerInt.channel=melee", 1, true) ~= nil,
    "F7. export carries apPerInt.value and its channel tag")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. CONSUMERS: Physical, Threat (3 kits), Tank — calibrated vs uncalibrated
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local function totalsWithTruth(base, truthTbl)
    local t = copyTable(base)
    if truthTbl ~= nil then t.truth = truthTbl end
    return t
  end

  -- ── 1. Physical, melee, sub-60 (L40 Arms Warrior) ────────────────────────
  local armsSpec = { class = "WARRIOR", weightsKey = "arms", context = "leveling",
    level = 40, playerHitPercent = 0 }
  local armsTotals = {
    level = 40, class = "WARRIOR",
    stats = { Strength = 180, Agility = 90, Stamina = 200, Intellect = 30 },
    physical = { attackPower = 700, weaponDps = 35, crit = 12, hit = 0,
      expertise = 0, haste = 0, level = 40 },
  }
  local baseArm = Physical.judge({ Agility = 20 }, {}, armsSpec, armsTotals)
  local emptyArm = Physical.judge({ Agility = 20 }, {}, armsSpec, totalsWithTruth(armsTotals, {}))
  check(type(baseArm) == "table" and type(emptyArm) == "table"
    and near(baseArm.margin, emptyArm.margin, 1e-15) and near(baseArm.band, emptyArm.band, 1e-15),
    "G1. Physical melee: truth absent vs empty answers identically (zero regression)")

  local calArm = Physical.judge({ Agility = 20 }, {}, armsSpec,
    totalsWithTruth(armsTotals, { agiCritSlope = 0.08, agiCritChannel = "melee" }))
  check(type(calArm) == "table" and calArm.margin > baseArm.margin + 1e-6,
    "G2. Physical melee: measured agiCritSlope 0.08 %/Agi beats the declared sub-60 0.0441 law")
  check(type(calArm) == "table" and calArm.band < baseArm.band,
    "G3. Physical melee: the +/-2% measured residual replaces the +/-30% sub-60 extrapolation leg")
  check(type(calArm) == "table" and type(calArm.bandSource) == "string"
    and calArm.bandSource:find("extrapolation", 1, true) == nil,
    "G4. Physical melee: calibrated band no longer cites Agi->Crit level extrapolation")

  local offChanArm = Physical.judge({ Agility = 20 }, {}, armsSpec,
    totalsWithTruth(armsTotals, { agiCritSlope = 0.08, agiCritChannel = "ranged" }))
  check(type(offChanArm) == "table" and near(offChanArm.margin, baseArm.margin, 1e-15)
    and near(offChanArm.band, baseArm.band, 1e-15),
    "G5. Physical melee: a ranged-channel record is ignored (channel tag enforced)")

  -- ── 2. Physical, ranged Hunter (marksmanship) ────────────────────────────
  local mmSpec = { class = "HUNTER", weightsKey = "marksmanship", context = "leveling",
    level = 60, playerHitPercent = 9 }
  local mmTotals = {
    level = 60, class = "HUNTER",
    stats = { Strength = 60, Agility = 360, Stamina = 280, Intellect = 140 },
    physical = { attackPower = 1050, weaponDps = 45, crit = 22, hit = 9,
      expertise = 0, haste = 0, level = 60 },
  }
  local baseMM = Physical.judge({ Agility = 20 }, {}, mmSpec, mmTotals)
  local emptyMM = Physical.judge({ Agility = 20 }, {}, mmSpec, totalsWithTruth(mmTotals, {}))
  check(type(baseMM) == "table" and type(emptyMM) == "table"
    and near(baseMM.margin, emptyMM.margin, 1e-15) and near(baseMM.band, emptyMM.band, 1e-15),
    "G6. Physical ranged: truth absent vs empty answers identically (zero regression)")

  local calMM = Physical.judge({ Agility = 20 }, {}, mmSpec,
    totalsWithTruth(mmTotals, { agiCritSlope = 0.031, agiCritChannel = "ranged" }))
  check(type(calMM) == "table" and calMM.margin > baseMM.margin + 1e-6,
    "G7. Physical ranged: measured ranged-channel agiCritSlope 0.031 applies to the Hunter")
  local meleeChanMM = Physical.judge({ Agility = 20 }, {}, mmSpec,
    totalsWithTruth(mmTotals, { agiCritSlope = 0.031, agiCritChannel = "melee" }))
  check(type(meleeChanMM) == "table" and near(meleeChanMM.margin, baseMM.margin, 1e-15),
    "G8. Physical ranged: a melee-channel record is ignored by the ranged profile")

  -- ── 3. Physical spPerInt (Retribution) and apPerInt (Enhancement) ────────
  local retSpec = { class = "PALADIN", weightsKey = "ret", context = "leveling",
    level = 60, playerHitPercent = 9 }
  local retTotals = {
    level = 60, class = "PALADIN",
    stats = { Strength = 200, Agility = 80, Stamina = 180, Intellect = 120 },
    physical = { attackPower = 760, weaponDps = 40, crit = 12, hit = 0,
      expertise = 0, haste = 0, level = 60, spellPower = 80 },
  }
  local baseRet = Physical.judge({ Intellect = 15 }, {}, retSpec, retTotals)
  local emptyRet = Physical.judge({ Intellect = 15 }, {}, retSpec, totalsWithTruth(retTotals, {}))
  check(type(baseRet) == "table" and type(emptyRet) == "table"
    and near(baseRet.margin, emptyRet.margin, 1e-15) and near(baseRet.band, emptyRet.band, 1e-15),
    "G9. Physical ret: truth absent vs empty answers identically (zero regression)")

  local sameRet = Physical.judge({ Intellect = 15 }, {}, retSpec,
    totalsWithTruth(retTotals, { spPerInt = 0.60 }))
  check(type(sameRet) == "table" and near(sameRet.margin, baseRet.margin, 1e-12),
    "G10. Physical ret: a measured spPerInt of 0.60 reproduces the declared constant's margin")
  local lowRet = Physical.judge({ Intellect = 15 }, {}, retSpec,
    totalsWithTruth(retTotals, { spPerInt = 0.30 }))
  check(type(lowRet) == "table" and lowRet.margin < baseRet.margin - 1e-6,
    "G11. Physical ret: a measured spPerInt of 0.30 lowers the Intellect gain vs the 0.60 constant")
  check(type(sameRet) == "table" and type(sameRet.bandSource) == "string"
    and sameRet.bandSource:find("Champion of the Light", 1, true) == nil,
    "G12. Physical ret: calibrated spPerInt replaces the declared Champion of the Light leg")

  local enhSpec = { class = "SHAMAN", weightsKey = "enhancement", context = "leveling",
    level = 60, playerHitPercent = 9 }
  local enhTotals = {
    level = 60, class = "SHAMAN",
    stats = { Strength = 190, Agility = 100, Stamina = 200, Intellect = 130 },
    physical = { attackPower = 720, weaponDps = 38, crit = 11, hit = 0,
      expertise = 0, haste = 0, level = 60, spellPower = 60 },
  }
  local baseEnh = Physical.judge({ Intellect = 20 }, {}, enhSpec, enhTotals)
  local emptyEnh = Physical.judge({ Intellect = 20 }, {}, enhSpec, totalsWithTruth(enhTotals, {}))
  check(type(baseEnh) == "table" and type(emptyEnh) == "table"
    and near(baseEnh.margin, emptyEnh.margin, 1e-15) and near(baseEnh.band, emptyEnh.band, 1e-15),
    "G13. Physical enhancement: truth absent vs empty answers identically (zero regression)")

  local halfEnh = Physical.judge({ Intellect = 20 }, {}, enhSpec,
    totalsWithTruth(enhTotals, { apPerInt = 0.5, apPerIntChannel = "melee" }))
  check(type(halfEnh) == "table" and halfEnh.margin < baseEnh.margin - 1e-6,
    "G14. Physical enhancement: a measured apPerInt of 0.5 lowers the Intellect gain vs 1.0")
  local offEnh = Physical.judge({ Intellect = 20 }, {}, enhSpec,
    totalsWithTruth(enhTotals, { apPerInt = 0.5, apPerIntChannel = "ranged" }))
  check(type(offEnh) == "table" and near(offEnh.margin, baseEnh.margin, 1e-15),
    "G15. Physical enhancement: a ranged-channel apPerInt record is ignored")

  -- ── 4. Threat Prot Paladin (the unscaled T.AGI_PER_CRIT = 20 fix) ────────
  local palSpec = { class = "PALADIN", weightsKey = "prot", level = 34, context = "dungeon" }
  local function palTotals()
    return {
      level = 34, class = "PALADIN",
      stats = { Intellect = 110, Strength = 120, Agility = 70, Stamina = 150 },
      bonusDamage = 45, bonusHealing = 45, crit = 6.0, meleeCrit = 7.0,
      threat = { spellPower = 45, holyPower = 0, spellDamage = 0, bonusHealing = 45,
        intellect = 110, strength = 120, agility = 70, crit = 6.0, meleeCrit = 7.0,
        hit = 0, blockChance = 15.0, weaponDps = 30, weaponSpeed = 2.4, manaPool = 1800,
        level = 34 },
    }
  end
  local pT = palTotals()
  local basePal = Threat.judge({ Agility = 20 }, {}, palSpec, pT)
  local emptyPal = Threat.judge({ Agility = 20 }, {}, palSpec, totalsWithTruth(pT, {}))
  check(type(basePal) == "table" and type(emptyPal) == "table"
    and near(basePal.margin, emptyPal.margin, 1e-15) and near(basePal.band, emptyPal.band, 1e-15),
    "G16. Threat Prot Pal: truth absent vs empty answers identically (zero regression)")

  local calPal = Threat.judge({ Agility = 20 }, {}, palSpec,
    totalsWithTruth(pT, { agiCritSlope = 0.08, agiCritChannel = "melee" }))
  check(type(calPal) == "table" and calPal.margin > basePal.margin + 1e-6,
    "G17. Threat Prot Pal: measured agiCritSlope 0.08 %/Agi replaces the unscaled T.AGI_PER_CRIT = 20")
  check(type(calPal) == "table" and type(calPal.bandSource) == "string"
    and calPal.bandSource:find("extrapolation", 1, true) == nil,
    "G18. Threat Prot Pal: calibrated band cites no level-extrapolation leg")
  local offPal = Threat.judge({ Agility = 20 }, {}, palSpec,
    totalsWithTruth(pT, { agiCritSlope = 0.08, agiCritChannel = "ranged" }))
  check(type(offPal) == "table" and near(offPal.margin, basePal.margin, 1e-15),
    "G19. Threat Prot Pal: a ranged-channel record is ignored")

  -- ── 5. Threat Prot Warrior ───────────────────────────────────────────────
  local warSpec = { class = "WARRIOR", weightsKey = "prot", level = 40, context = "dungeon" }
  local function warTotals()
    return {
      level = 40, class = "WARRIOR",
      stats = { Strength = 160, Agility = 80, Stamina = 190, Intellect = 30 },
      threat = { attackPower = 420, weaponDps = 30, weaponSpeed = 2.0, crit = 6.0,
        hit = 0, expertise = 0, blockValue = 40, strength = 160, agility = 80,
        level = 40 },
    }
  end
  local wT = warTotals()
  local baseWar = Threat.judge({ Agility = 20 }, {}, warSpec, wT)
  local emptyWar = Threat.judge({ Agility = 20 }, {}, warSpec, totalsWithTruth(wT, {}))
  check(type(baseWar) == "table" and type(emptyWar) == "table"
    and near(baseWar.margin, emptyWar.margin, 1e-15) and near(baseWar.band, emptyWar.band, 1e-15),
    "G20. Threat Prot Warrior: truth absent vs empty answers identically (zero regression)")
  local calWar = Threat.judge({ Agility = 20 }, {}, warSpec,
    totalsWithTruth(wT, { agiCritSlope = 0.08, agiCritChannel = "melee" }))
  check(type(calWar) == "table" and calWar.margin > baseWar.margin + 1e-6,
    "G21. Threat Prot Warrior: measured agiCritSlope 0.08 beats the declared sub-60 law")
  check(type(calWar) == "table" and calWar.band < baseWar.band,
    "G22. Threat Prot Warrior: measured residual shrinks the sub-60 Agi->crit band")
  check(type(calWar) == "table" and type(calWar.bandSource) == "string"
    and calWar.bandSource:find("Agi->crit level scaling", 1, true) == nil,
    "G23. Threat Prot Warrior: calibrated band no longer cites Agi->crit level scaling")

  -- ── 6. Threat Feral Bear ─────────────────────────────────────────────────
  local bearSpec = { class = "DRUID", weightsKey = "feral_bear", level = 40, context = "dungeon" }
  local function bearTotals()
    return {
      level = 40, class = "DRUID",
      stats = { Strength = 150, Agility = 170, Stamina = 420, Intellect = 80 },
      threat = { attackPower = 520, weaponDps = 28, crit = 8.0, hit = 0,
        expertise = 0, strength = 150, agility = 170, level = 40 },
    }
  end
  local bT = bearTotals()
  local baseBear = Threat.judge({ Agility = 20 }, {}, bearSpec, bT)
  local emptyBear = Threat.judge({ Agility = 20 }, {}, bearSpec, totalsWithTruth(bT, {}))
  check(type(baseBear) == "table" and type(emptyBear) == "table"
    and near(baseBear.margin, emptyBear.margin, 1e-15) and near(baseBear.band, emptyBear.band, 1e-15),
    "G24. Threat Feral Bear: truth absent vs empty answers identically (zero regression)")
  local calBear = Threat.judge({ Agility = 20 }, {}, bearSpec,
    totalsWithTruth(bT, { agiCritSlope = 0.08, agiCritChannel = "melee" }))
  check(type(calBear) == "table" and calBear.margin > baseBear.margin + 1e-6,
    "G25. Threat Feral Bear: measured agiCritSlope 0.08 beats the declared sub-60 law")
  check(type(calBear) == "table" and calBear.band < baseBear.band,
    "G26. Threat Feral Bear: measured residual shrinks the sub-60 Agi->crit band")

  -- ── 7. Tank agiDodgeSlope (Prot Warrior, sub-60 and L60) ─────────────────
  local function tankTotals(level, dodge, defense)
    return {
      level = level, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0,
      bonusDamage = 0, haste = 0, hpPerStamina = 15,
      stats = { Strength = 220, Agility = 140, Stamina = 480, Intellect = 40,
        Spirit = 60, Armor = 7500 },
      tank = { hpMax = 7200, armor = 7500, defense = defense, dodge = dodge,
        parry = 10, blockChance = 15, blockValue = 120, hpPerStamina = 15, level = level },
    }
  end
  local tankSpec40 = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid",
    level = 40, playerDefense = 280 }
  local tt40 = tankTotals(40, 12, 280)
  local baseTk = Tank.judge({ Agility = 20 }, {}, tankSpec40, tt40)
  local emptyTk = Tank.judge({ Agility = 20 }, {}, tankSpec40, totalsWithTruth(tt40, {}))
  check(type(baseTk) == "table" and type(emptyTk) == "table"
    and near(baseTk.margin, emptyTk.margin, 1e-15) and near(baseTk.band, emptyTk.band, 1e-15),
    "G27. Tank: truth absent vs empty answers identically (zero regression)")

  local calTk = Tank.judge({ Agility = 20 }, {}, tankSpec40,
    totalsWithTruth(tt40, { agiDodgeSlope = 0.12 }))
  check(type(calTk) == "table" and calTk.margin > baseTk.margin + 1e-6,
    "G28. Tank: measured agiDodgeSlope 0.12 %/Agi raises the Agility gain vs the declared sub-60 law")
  -- The measured slope is used at face value: the declared sub-60 law at L40 is
  -- 1 / (20 * 40/60) = 0.075 %/Agi, so a measured 0.075 must reproduce the
  -- uncalibrated margin exactly, and replacing the +/-30% extrapolation leg
  -- with the +/-2% residual leg can never widen the band.
  local faceTk = Tank.judge({ Agility = 20 }, {}, tankSpec40,
    totalsWithTruth(tt40, { agiDodgeSlope = 0.075 }))
  check(type(faceTk) == "table" and near(faceTk.margin, baseTk.margin, 1e-12),
    "G29. Tank: a measured agiDodgeSlope equal to the declared L40 law reproduces the uncalibrated margin")
  check(type(faceTk) == "table" and faceTk.band <= baseTk.band + 1e-15,
    "G29b. Tank: the +/-2% measured residual leg never widens the sub-60 band")
  check(type(calTk) == "table" and type(calTk.bandSource) == "string"
    and calTk.bandSource:find("extrapolation", 1, true) == nil
    and type(faceTk) == "table" and type(faceTk.bandSource) == "string"
    and faceTk.bandSource:find("extrapolation", 1, true) == nil,
    "G30. Tank: calibrated band no longer cites Agi->Dodge level extrapolation")

  local tankSpec60 = { class = "PALADIN", weightsKey = "prot_defensive", context = "raid",
    level = 60, playerDefense = 410 }
  local tt60 = tankTotals(60, 12, 410)
  local baseTk60 = Tank.judge({ Agility = 20 }, {}, tankSpec60, tt60)
  local calTk60 = Tank.judge({ Agility = 20 }, {}, tankSpec60,
    totalsWithTruth(tt60, { agiDodgeSlope = 0.12 }))
  check(type(baseTk60) == "table" and type(calTk60) == "table"
    and calTk60.margin > baseTk60.margin + 1e-6,
    "G31. Tank L60: measured agiDodgeSlope replaces the declared 20 Agi per 1% dodge")

  -- Tank prepareScorer parity on the measured slope
  local tkScorer = Tank.prepareScorer(tankSpec60, totalsWithTruth(tt60, { agiDodgeSlope = 0.12 }))
  local tkScored = tkScorer and tkScorer.evaluateDelta({ Agility = 20 }) or nil
  check(type(tkScored) == "table" and near(tkScored.margin, calTk60.margin, 1e-12),
    "G32. Tank prepareScorer matches Tank.judge on a calibrated agiDodgeSlope")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. PLUG-AND-PLAY UI (Options buttons + status lines + /mp cal dispatch)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  TL.ClearAll()
  pkg.SyncOptionsRows()
  local boxes = pkg.optionsBoxes
  check(type(boxes.CalAgiCrit) == "table" and type(boxes.CalAgiDodge) == "table"
    and type(boxes.CalSpInt) == "table" and type(boxes.CalApInt) == "table",
    "H1. Options exposes Measure buttons for agiCritSlope, agiDodgeSlope, spPerInt, apPerInt")

  local agiClick = boxes.CalAgiCrit:GetScript("OnClick")
  check(type(agiClick) == "function", "H2. CalAgiCrit has an OnClick handler")
  agiClick(boxes.CalAgiCrit)
  check(TL.PendingGuided() == "agiCritSlope", "H3. Clicking Measure Agi->Crit starts guided capture")
  check(boxes.CalAgiCrit:GetText() == "Cancel Agi->Crit",
    "H4. Measure Agi->Crit toggles to Cancel Agi->Crit")
  agiClick(boxes.CalAgiCrit)
  check(TL.PendingGuided() == nil and boxes.CalAgiCrit:GetText() == "Measure Agi->Crit",
    "H5. Clicking Cancel Agi->Crit cancels and restores the label")

  TL.StoreMetric("agiDodgeSlope", 0.0883, {
    class = "PALADIN", level = 34, talents = "25/0/0", source = "guided", dX = 10,
    gearDodge = 0, gearDefense = 0,
  })
  local sawDodge = false
  local function scanTexts(node, depth)
    if type(node) ~= "table" or depth > 8 then return end
    if type(node.GetText) == "function" then
      local ok, t = pcall(node.GetText, node)
      if ok and type(t) == "string" and t:find("0.0883% dodge/Agi", 1, true) then
        sawDodge = true
      end
    end
    local kids = type(node.GetChildren) == "function" and node:GetChildren() or node.children
    if type(kids) == "table" then
      for _, k in ipairs(kids) do scanTexts(k, depth + 1) end
    end
  end
  scanTexts(pkg.optionsPanel, 0)
  check(sawDodge, "H6. Pack Settings renders the live agiDodgeSlope status text")

  TL.HandleSlash("dodge")
  check(TL.PendingGuided() == "agiDodgeSlope", "H7. /mp cal dodge dispatches to agiDodgeSlope")
  TL.HandleSlash("cancel")
  TL.HandleSlash("spint")
  check(TL.PendingGuided() == "spPerInt", "H8. /mp cal spint dispatches to spPerInt")
  TL.HandleSlash("cancel")
  TL.HandleSlash("apint")
  check(TL.PendingGuided() == "apPerInt", "H9. /mp cal apint dispatches to apPerInt")
  TL.HandleSlash("cancel")
end

if failed == 0 then
  print(string.format("truth_layer_metrics_spec: ok (%d checks)", checks))
else
  print(string.format("truth_layer_metrics_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
