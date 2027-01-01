-- caster_arbitration_spec.lua — Phase 3 PR #3: Caster DPS Counterfactual
-- Arbitration Model (MightiePack/Modules/Models/Caster.lua).
--
-- Pins:
--   A. Profile coverage (all 5 caster classes / 9 profiles) & exclusion of melee/tanks/healers
--   B. Finite-difference caster verdicts across Elemental Shaman, Balance Druid,
--      Mage (Arcane/Fire/Frost), Warlock (Affliction/Demonology/Destruction),
--      and Shadow Priest (both C.judge and Verdict.evaluate), including Forever
--      DoT crits (DoT ticks crit — F-D1) and the haste-inert DoT share
--   C. 17% Raid Spell Hit cap physics (value drops to 0% at cap) & Raid-vs-Dungeon
--      context flip when dungeon-hit-capped (6%) but raid-hit-uncapped (<17%)
--   D. Fail-closed honesty: sustain/resistance/off-school stats (Spirit, SpellPenetration,
--      off-school FirePower on Frost Mage) refused as moves_unpriced; ChestAdvisor
--      bonusDamage+crit fallback works; incomplete/secret totals fail closed;
--      ReadTotals combat cache + issecretvalue screening
--   E. TEETH: C.ENABLED = false reverts Fire Mage +1 SP vs +2% Crit back to TRADE_OFF
--
-- Run from the repo root:  lua5.1 tests/caster_arbitration_spec.lua

local here = (arg and arg[0] or "tests/caster_arbitration_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = {}
assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
local C = assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", pkg)
check(type(C) == "table" and pkg.Models.Caster == C, "setup: Caster model loads and attaches to pkg.Models")
check(type(V.models) == "table" and #V.models >= 3, "setup: Caster model registers alongside Physical and Tank on Verdict.models")

local function makeCasterTotals(sp, crit, hit, haste, level)
  return {
    level = level or 60,
    pool = 6500, regenCasting = 40,
    crit = crit, bonusHealing = 0, bonusDamage = sp, haste = haste or 0,
    stats = { Strength = 40, Agility = 50, Stamina = 260, Intellect = 360, Spirit = 210, Armor = 900 },
    caster = {
      spellPower = sp,
      crit = crit,
      hit = hit or 0,
      haste = haste or 0,
      level = level or 60,
    },
  }
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. PROFILE COVERAGE & NON-CASTER EXCLUSION
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local casterSpecs = {
    { class = "SHAMAN",  weightsKey = "elemental" },
    { class = "DRUID",   weightsKey = "balance" },
    { class = "MAGE",    weightsKey = "arcane" },
    { class = "MAGE",    weightsKey = "fire" },
    { class = "MAGE",    weightsKey = "frost" },
    { class = "WARLOCK", weightsKey = "affliction" },
    { class = "WARLOCK", weightsKey = "demonology" },
    { class = "WARLOCK", weightsKey = "destruction" },
    { class = "PRIEST",  weightsKey = "shadow" },
  }
  for _, s in ipairs(casterSpecs) do
    check(C.applies(s) == true, "A. applies(" .. s.class .. "." .. s.weightsKey .. ") == true")
  end

  local nonCasters = {
    { class = "SHAMAN",  weightsKey = "resto" },
    { class = "SHAMAN",  weightsKey = "enhancement" },
    { class = "DRUID",   weightsKey = "resto" },
    { class = "DRUID",   weightsKey = "feral_bear" },
    { class = "DRUID",   weightsKey = "feral_cat" },
    { class = "PRIEST",  weightsKey = "holy" },
    { class = "PRIEST",  weightsKey = "disc" },
    { class = "PALADIN", weightsKey = "holy" },
    { class = "PALADIN", weightsKey = "prot" },
    { class = "PALADIN", weightsKey = "ret" },
    { class = "WARRIOR", weightsKey = "fury" },
    { class = "ROGUE",   weightsKey = "combat" },
    { class = "HUNTER",  weightsKey = "marksmanship" },
  }
  for _, s in ipairs(nonCasters) do
    check(C.applies(s) == false, "A. excludes non-caster " .. s.class .. "." .. s.weightsKey)
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. CLASS VERDICTS ACROSS ALL 5 CASTER CLASSES (C.judge + Verdict.evaluate)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local tot = makeCasterTotals(400, 15.0, 16.0, 0)

  -- 1. Elemental Shaman: +1% Crit vs +45 SP => NOT_UPGRADE (and reversed => UPGRADE) via Caster model
  local eleSp = { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, playerHit = 16 }
  local crit1M = { "Crit Mail", "Mail", "350 Armor",
    "Equip: Improves your chance to get a critical strike with spells by 1%." }
  local sp45M  = { "SP Mail",   "Mail", "350 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 45." }
  local vEleDown, rEleDown, dEleDown = V.evaluate(crit1M, sp45M, eleSp, nil, "Chest", tot)
  -- RE-PINNED (Jeremy, Dec 13, 2026): the owner caster order puts Spell Damage
  -- above Crit on Elemental, so this pair is decided by the WALK and never reaches
  -- the Caster model. The model's own arbitration is pinned below through C.judge
  -- (the NaturePower leg), which does not depend on which tier leads the list.
  check(vEleDown == "NOT_UPGRADE" and not (type(dEleDown) == "table" and dEleDown.arbitration),
    "B1. Ele Shaman +1% Crit vs +45 SP => NOT_UPGRADE by the walk, model not asked (got "
      .. tostring(vEleDown) .. ": " .. tostring(rEleDown) .. ")")
  local vEleUp, rEleUp, dEleUp = V.evaluate(sp45M, crit1M, eleSp, nil, "Chest", tot)
  check(vEleUp == "UPGRADE" and not (type(dEleUp) == "table" and dEleUp.arbitration),
    "B1. Ele Shaman antisymmetry +45 SP vs +1% Crit => UPGRADE by the walk (got "
      .. tostring(vEleUp) .. ": " .. tostring(rEleUp) .. ")")

  local rEleNat = C.judge({ NaturePower = 40 }, { Crit = 14 }, eleSp, tot)
  check(type(rEleNat) == "table" and rEleNat.state == "UPGRADE" and rEleNat.driving == "spell power",
    "B1. Ele Shaman +40 NaturePower vs +1% Crit => UPGRADE driven by spell power (got "
      .. tostring(rEleNat and rEleNat.state) .. " / " .. tostring(rEleNat and rEleNat.driving) .. ")")

  -- 2. Balance Druid: +1 SP vs +2% Spell Crit => NOT_UPGRADE; +40 ArcanePower beats +15 Intellect
  local balSp = { class = "DRUID", weightsKey = "balance", context = "raid", level = 60, playerHit = 16 }
  local sp21L   = { "SP Leather",   "Leather", "200 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
  local sp20c2L = { "Crit Leather", "Leather", "200 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%." }
  local vBal = V.evaluate(sp21L, sp20c2L, balSp, nil, "Chest", tot)
  check(vBal == "NOT_UPGRADE", "B2. Balance Druid +1 SP vs +2% Crit => NOT_UPGRADE (got " .. tostring(vBal) .. ")")

  local rBalArc = C.judge({ ArcanePower = 40 }, { Intellect = 15 }, balSp, tot)
  check(type(rBalArc) == "table" and rBalArc.state == "UPGRADE" and rBalArc.driving == "spell power",
    "B2. Balance Druid +40 ArcanePower vs +15 Int => UPGRADE driven by spell power (got "
      .. tostring(rBalArc and rBalArc.state) .. " / " .. tostring(rBalArc and rBalArc.driving) .. ")")

  -- 3. Mage (Fire, Frost, Arcane)
  local sp21C   = { "SP Robe",   "Cloth", "120 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
  local sp20c2C = { "Crit Robe", "Cloth", "120 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%." }
  local fireSp  = { class = "MAGE", weightsKey = "fire",   context = "raid", level = 60, playerHit = 16 }
  local frostSp = { class = "MAGE", weightsKey = "frost",  context = "raid", level = 60, playerHit = 16 }
  local arcSp   = { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, playerHit = 16 }

  local vFire, _, dFire = V.evaluate(sp21C, sp20c2C, fireSp, nil, "Chest", tot)
  check(vFire == "NOT_UPGRADE" and type(dFire) == "table" and dFire.arbitration
      and dFire.arbitration.model == "caster",
    "B3. Fire Mage +1 SP vs +2% Crit => NOT_UPGRADE via Caster model")
  local rFireRev = C.judge({ SpellPower = 20, Crit = 28 }, { SpellPower = 21 }, fireSp, tot)
  check(type(rFireRev) == "table" and rFireRev.state == "UPGRADE" and rFireRev.driving == "spell crit",
    "B3. Fire Mage C.judge antisymmetry +2% Crit vs +1 SP => UPGRADE driven by spell crit")

  local rFrost = C.judge({ FrostPower = 40 }, { Crit = 14 }, frostSp, tot)
  check(type(rFrost) == "table" and rFrost.state == "UPGRADE" and rFrost.driving == "spell power",
    "B3. Frost Mage +40 FrostPower vs +1% Crit => UPGRADE driven by spell power")

  local rArc = C.judge({ SpellPower = 35 }, { Crit = 14 }, arcSp, tot)
  check(type(rArc) == "table" and rArc.state == "UPGRADE" and rArc.driving == "spell power",
    "B3. Arcane Mage +35 SpellPower vs +1% Crit => UPGRADE driven by spell power")

  -- 4. Warlock (Destruction vs Affliction DoT crit share)
  local destroSp = { class = "WARLOCK", weightsKey = "destruction", context = "raid", level = 60, playerHit = 16 }
  local affSp    = { class = "WARLOCK", weightsKey = "affliction",  context = "raid", level = 60, playerHit = 16 }
  check(V.evaluate(sp21C, sp20c2C, destroSp, nil, "Chest", tot) == "NOT_UPGRADE",
    "B4. Destruction Warlock +1 SP vs +2% Crit => NOT_UPGRADE")

  local rDestroCrit = C.judge({ Crit = 28 }, {}, destroSp, tot)
  local rAffCrit    = C.judge({ Crit = 28 }, {}, affSp,    tot)
  -- Forever 1.60.1: DoT ticks CAN crit (captured Wowhead Affliction notes,
  -- 2026-11-11), so Affliction's +2% Crit is NOT discounted by its DoT share:
  -- the full crit gain lands. With F-D1 R-1 (Affliction critMult 2.00 —
  -- Pandemic 3/3 + Ruin 5/5) it now equals Destruction's (critMult 2.00) at
  -- 0.01739 of throughput; under the old (1 - dotFrac) discount times a 1.55
  -- critMult it read ~0.61%.
  check(type(rDestroCrit) == "table" and type(rAffCrit) == "table"
      and rAffCrit.margin > 0.016 and rAffCrit.margin < 0.019
      and math.abs(rAffCrit.margin - rDestroCrit.margin) < 1e-6,
    "B4. Affliction +2% Crit is the full crit gain and equals Destruction's at critMult 2.00 (aff="
      .. tostring(rAffCrit and rAffCrit.margin) .. ", destro=" .. tostring(rDestroCrit and rDestroCrit.margin) .. ")")

  -- Haste is the stat the DoT share really does not see: haste does not speed
  -- DoT ticks, DoT durations or channels (same captured notes). +20 Haste
  -- (+2%) must be worth less for Affliction (dotFrac 0.45) than for
  -- Destruction (dotFrac 0.10).
  local rDestroHaste = C.judge({ Haste = 20 }, {}, destroSp, tot)
  local rAffHaste    = C.judge({ Haste = 20 }, {}, affSp,    tot)
  check(type(rDestroHaste) == "table" and type(rAffHaste) == "table"
      and rAffHaste.margin > 0 and rAffHaste.margin < rDestroHaste.margin * 0.70,
    "B4. Affliction +20 Haste is worth less than Destruction's — the DoT share is haste-inert (aff="
      .. tostring(rAffHaste and rAffHaste.margin) .. ", destro=" .. tostring(rDestroHaste and rDestroHaste.margin) .. ")")

  -- 5. Shadow Priest: +30 ShadowPower vs +1% Crit (crit now covers the DoT ticks too)
  local spSp = { class = "PRIEST", weightsKey = "shadow", context = "raid", level = 60, playerHit = 16 }
  local rShadow = C.judge({ ShadowPower = 30 }, { Crit = 14 }, spSp, tot)
  check(type(rShadow) == "table" and rShadow.state == "UPGRADE" and rShadow.driving == "spell power",
    "B5. Shadow Priest +30 ShadowPower vs +1% Crit => UPGRADE driven by spell power")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. 16% RAID SPELL HIT CAP & RAID-VS-DUNGEON CONTEXT FLIP
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local mageRaid = { class = "MAGE", weightsKey = "frost", context = "raid", level = 60 }
  local totUncapped = makeCasterTotals(400, 15.0, 6.0)
  local totCapped   = makeCasterTotals(400, 15.0, 17.0)

  local rUncapped = C.judge({ Hit = 20 }, {}, mageRaid, totUncapped)
  local rCapped   = C.judge({ Hit = 20 }, {}, mageRaid, totCapped)
  check(type(rUncapped) == "table" and rUncapped.state == "UPGRADE" and rUncapped.margin > 0.02,
    "C1. +2% Spell Hit below 17% raid cap is decisive UPGRADE (>2%; got "
      .. tostring(rUncapped and rUncapped.margin) .. ")")
  check(type(rCapped) == "table" and rCapped.state == "SIDEGRADE" and math.abs(rCapped.margin) < 1e-9,
    "C2. +2% Spell Hit at 17% raid cap yields 0% margin SIDEGRADE (got "
      .. tostring(rCapped and rCapped.margin) .. ")")

  -- Context flip: at 6% hit (dungeon-capped at 6%, raid-uncapped below 17%),
  -- +3% Spell Hit vs +20 Spell Power is UPGRADE in Raid and NOT_UPGRADE in Dungeon!
  local rFlip = C.judge({ Hit = 30 }, { SpellPower = 20 }, mageRaid, totUncapped)
  check(type(rFlip) == "table" and rFlip.state == "UPGRADE"
      and type(rFlip.flip) == "table" and rFlip.flip.state == "NOT_UPGRADE",
    "C3. +3% Hit vs +20 SP at 6% hit is UPGRADE in Raid and flips to NOT_UPGRADE in Dungeon/Leveling (state="
      .. tostring(rFlip and rFlip.state) .. ", flip=" .. tostring(rFlip and rFlip.flip and rFlip.flip.context) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. FAIL-CLOSED HONESTY, CHESTADVISOR FALLBACK & FOREVER CLIENT GUARDS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local frostSp = { class = "MAGE", weightsKey = "frost", context = "raid", level = 60 }
  local tot = makeCasterTotals(400, 15.0, 10.0, 0)

  -- Unpriced sustain / penetration / off-school stats refuse cleanly
  local rSpi, _, cSpi = C.judge({ Spirit = 20 }, { SpellPower = 15 }, frostSp, tot)
  check(rSpi == nil and cSpi == "moves_unpriced", "D1. Spirit refused as moves_unpriced")

  local rPen, _, cPen = C.judge({ SpellPenetration = 15 }, { SpellPower = 10 }, frostSp, tot)
  check(rPen == nil and cPen == "moves_unpriced", "D2. SpellPenetration refused as moves_unpriced")

  local rOff, _, cOff = C.judge({ FirePower = 35 }, { Crit = 14 }, frostSp, tot)
  check(rOff == nil and cOff == "moves_unpriced", "D3. Off-school FirePower on Frost Mage refused as moves_unpriced")

  -- Unpriced SpellPenetration vs SpellPower through Verdict.evaluate stays honest TRADE_OFF
  local eleSp = { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, playerHit = 16 }
  local vPen = V.evaluate(
    { "Pen Mail", "Mail", "350 Armor", "Equip: Increases your spell penetration by 10." },
    { "SP Mail",  "Mail", "350 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 30." },
    eleSp, nil, "Chest", tot)
  -- Batch 2 Ruling 5 removed SpellPenetration from all ranked caster tiers, so
  -- +10 SpellPen vs +30 SP is now judged as NOT_UPGRADE (SP dominates; Pen is unranked).
  check(vPen == "NOT_UPGRADE", "D4. SpellPenetration unranked vs Spell Power reads NOT_UPGRADE in Verdict.evaluate (got " .. tostring(vPen) .. ")")

  -- Live ChestAdvisor snapshot (bonusDamage + crit, no explicit totals.caster subtable) works!
  local liveSnap = { level = 60, bonusDamage = 400, crit = 15.0, haste = 0, stats = { Intellect = 360 } }
  local rLive = C.judge({ SpellPower = 40 }, { Crit = 14 }, frostSp, liveSnap)
  check(type(rLive) == "table" and rLive.state == "UPGRADE",
    "D5. Live ChestAdvisor totals (bonusDamage + crit) accepted cleanly without totals.caster")

  -- Incomplete / secret totals fail closed
  local rInc, _, cInc = C.judge({ SpellPower = 40 }, { Crit = 14 }, frostSp, { level = 60, stats = { Intellect = 360 } })
  check(rInc == nil and cInc == "incomplete_totals", "D6. Missing spellPower/crit fails closed as incomplete_totals")

  local rSec, _, cSec = C.judge({ SpellPower = 40 }, { Crit = 14 }, frostSp, { secret = true })
  check(rSec == nil and cSec == "secret_totals", "D7. Secret totals fails closed as secret_totals")

  -- ReadTotals live reader + combat cache + issecretvalue screening
  _G.InCombatLockdown = function() return false end
  _G.GetSpellBonusDamage = function(school) return (school == 5) and 465 or 420 end
  _G.GetSpellCritChance = function() return 17.5 end
  _G.GetSpellHitModifier = function() return 8.0 end
  _G.UnitSpellHaste = function() return 3.0 end
  _G.issecretvalue = function() return false end
  C._cachedCaster = nil
  local snap = C.ReadTotals(frostSp)
  check(type(snap) == "table" and snap.spellPower == 465 and snap.crit == 17.5
      and snap.hit == 8.0 and snap.haste == 3.0,
    "D8. ReadTotals captures school-specific SP (465 Frost), crit, spell hit, and haste")

  _G.InCombatLockdown = function() return true end
  _G.GetSpellBonusDamage = function() error("should not be called in combat") end
  check(C.ReadTotals(frostSp) == snap, "D9. ReadTotals returns cached snapshot during combat lockdown")

  _G.InCombatLockdown = function() return false end
  _G.GetSpellBonusDamage = function() return 9999 end
  _G.issecretvalue = function(v) return v == 9999 end
  check(C.ReadTotals(frostSp) == nil, "D10. ReadTotals fails closed on secret spell power")
  _G.issecretvalue = function() return false end
  _G.GetSpellBonusDamage = nil
  _G.GetSpellCritChance = nil
  _G.GetSpellHitModifier = nil
  _G.UnitSpellHaste = nil
  C._cachedCaster = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. TEETH: disabling Caster model reverts Fire Mage verdict back to TRADE_OFF
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local fireSp = { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, playerHit = 16 }
  local tot = makeCasterTotals(400, 15.0, 16.0, 0)
  local sp21   = { "SP Robe",   "Cloth", "120 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
  local sp20c2 = { "Crit Robe", "Cloth", "120 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%." }

  C.ENABLED = false
  local vOff = V.evaluate(sp21, sp20c2, fireSp, nil, "Chest", tot)
  C.ENABLED = true
  local vOn = V.evaluate(sp21, sp20c2, fireSp, nil, "Chest", tot)
  check(vOff == "TRADE_OFF" and vOn == "NOT_UPGRADE",
    "E. TEETH: C.ENABLED=false reverts Fire Mage to TRADE_OFF (" .. tostring(vOff) .. "), true => " .. tostring(vOn))
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. B4-07 regressions: mode=true rejected; secret playerSpellHitPercent screened
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local fireSp = { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, playerHit = 10 }
  local tot = makeCasterTotals(400, 15.0, 10.0, 0)
  local vTrue, _, cTrue = C.judge({ SpellPower = 10, Spirit = 5 }, {}, fireSp, tot, true)
  check(vTrue == nil and cTrue == "moves_unpriced",
    "F1. Caster.judge rejects bare boolean mode=true instead of treating it as unmeasured")

  local SEC = setmetatable({ __sec = true }, {
    __eq = function() error("compared secret sentinel") end,
  })
  local origIsSec = _G.issecretvalue
  _G.issecretvalue = function(v) return rawequal(v, SEC) end
  local secretSpec = { class = "MAGE", weightsKey = "fire", context = "raid", level = 60,
    playerSpellHitPercent = SEC, playerHit = SEC }
  local okS, vSec = pcall(C.judge, { Hit = 10 }, {}, secretSpec, tot)
  _G.issecretvalue = origIsSec
  check(okS and type(vSec) == "table",
    "F2. Caster.judge screens secret playerSpellHitPercent/playerHit without throwing")
end

if failed == 0 then
  print(string.format("caster_arbitration_spec: %d check(s), 0 failed", checks))
  print("caster_arbitration_spec: ok")
else
  print(string.format("caster_arbitration_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
