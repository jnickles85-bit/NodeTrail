-- physical_enhancement_int_spec.lua — Enhancement Shaman Intellect scaling:
-- Mental Dexterity (Intellect -> Attack Power 33/66/100%) and Mental
-- Quickness (Intellect -> spell damage/healing 15/30%) are live 1.60.1
-- conversions (tooltips verified Dec 22, 2026, shaman-reference.md audit),
-- so the Physical model must PRICE Intellect, SpellPower and SpellDamage
-- for the enhancement profile instead of naming them unmeasured
-- (owner-ruled Dec 22, 2026: both fixes scoped together, Option 1 K).
--
-- The rates are baked at max rank (apPerInt = 1.0 at 3/3, spPerInt = 0.30
-- at 2/2), the same assumption Weights.lua and marksmanship's Careful Aim
-- carry, because the comparator sees no talents. Ancestral Knowledge's
-- +10% Intellect is NOT grossed up (house convention for %-stat talents;
-- a known ~10% undercount on Int deltas for AK builds). The Mental
-- Quickness healing leg is NOT priced, and the school words (NaturePower,
-- FirePower, FrostPower) stay unmeasured-named for v1 -- pricing them
-- would need school shares invented on top of spellK.
--
-- spellK = 0.10 DPS per effective spell-power point and ENH_SPELL_BASE
-- are a DECLARED low-end rotation sketch (Earth Shock on cooldown + one
-- Lightning Bolt per ~20 s), stamped declared/unverified, perturbed
-- +/-20% in the band. The spell component is FULL (base + totals SP):
-- the margin denominator M(eq) must carry the baseline spell DPS or
-- every spell margin inflates (section D pins the arithmetic).
--
-- Run from the repo root:  lua5.1 tests/physical_enhancement_int_spec.lua

local here = (arg and arg[0] or "tests/physical_enhancement_int_spec.lua")
  :match("^(.*)[/\\][^/\\]*$") or "."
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
_G.Arbitration = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()

local pkg = {}
local P = assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
check(type(P) == "table" and type(P.judge) == "function", "setup: Physical model loads")

local ENH = { class = "SHAMAN", weightsKey = "enhancement", context = "dungeon", level = 60 }
local UNMEAS = { unmeasured = true }

local function enhTotals(sp)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0,
    haste = 0,
    stats = { Strength = 200, Agility = 150, Stamina = 250, Intellect = 180,
      Spirit = 90, Armor = 3800 },
    physical = { attackPower = 800, weaponDps = 40, crit = 20, hit = 6,
      expertise = 0, haste = 0, level = 60, spellPower = sp },
  }
end

local profEnh = P.SPEC_PROFILES.SHAMAN.enhancement
local profMM = P.SPEC_PROFILES.HUNTER.marksmanship
local profRet = P.SPEC_PROFILES.PALADIN.ret
local profArms = P.SPEC_PROFILES.WARRIOR.arms

-- ── A. Profile shape ────────────────────────────────────────────────────
check(profEnh.apPerInt == 1.0, "A1. enhancement carries apPerInt = 1.0 (3/3 Mental Dexterity)")
check(profEnh.spPerInt == 0.30, "A2. enhancement carries spPerInt = 0.30 (2/2 Mental Quickness)")
check(profEnh.spellK == 0.10, "A3. enhancement carries spellK = 0.10 (declared low-end sketch K)")
-- Dec 24, 2026 (the Ret spell channel): ret carries spPerInt 0.60 (5/5
-- Champion of the Light, Int -> spell damage) and retSpell = true (its own
-- SoR + JoR + Holy Strike component), but still no apPerInt and no spellK.
check(profRet.apPerInt == nil and profRet.spellK == nil
    and profRet.spPerInt == 0.60 and profRet.retSpell == true,
  "A4. ret carries spPerInt 0.60 + retSpell (Champion of the Light is Int->spell damage, not AP)")
check(profArms.apPerInt == nil and profArms.spellK == nil, "A5. arms carries neither")
check(profMM.spellK == nil, "A6. marksmanship carries no spellK (Careful Aim is AP-only)")

-- ── B. Word classification ──────────────────────────────────────────────
check(P.wordClass("Intellect", profEnh, UNMEAS) == "priced", "B1. Intellect is priced for enhancement")
check(P.wordClass("SpellPower", profEnh, UNMEAS) == "priced", "B2. SpellPower is priced for enhancement")
check(P.wordClass("SpellDamage", profEnh, UNMEAS) == "priced", "B3. SpellDamage is priced for enhancement")
check(P.wordClass("NaturePower", profEnh, UNMEAS) == "priced",
  "B4. NaturePower is priced for enhancement (B3-25 declared 0.75 share)")
check(P.wordClass("FirePower", profEnh, UNMEAS) == "priced",
  "B5. FirePower is priced for enhancement (B3-25 declared 0.25 share)")
check(P.wordClass("FrostPower", profEnh, UNMEAS) == "unmeasured", "B6. FrostPower stays unmeasured-named")
check(P.wordClass("SpellPower", profArms, UNMEAS) == "unmeasured", "B7. SpellPower stays unmeasured for arms")
check(P.wordClass("SpellPower", profMM, UNMEAS) == "unmeasured", "B8. SpellPower stays unmeasured for marksmanship")
-- Dec 24, 2026: ret's Intellect is priced through Champion of the Light
-- (spPerInt 0.60), the same word rule enhancement's Mental Quickness uses.
check(P.wordClass("Intellect", profRet, UNMEAS) == "priced",
  "B9. Intellect is priced for ret via Champion of the Light")
check(P.wordClass("Intellect", profArms, UNMEAS) == "unmeasured",
  "B9. Intellect stays unmeasured for arms")

-- ── C. enhSpellBase tiers ───────────────────────────────────────────────
local function esb(lvl)
  if type(P.enhSpellBase) ~= "function" then return nil end
  return P.enhSpellBase(lvl)
end
check(esb(60) == 50, "C1. enhSpellBase(60) = 50 (declared low end)")
check(esb(50) == 45, "C2. enhSpellBase(50) = 45")
check(esb(3) == 0, "C3. enhSpellBase(3) = 0 (no shock yet)")

-- ── D. Denominator: the spell component is FULL, not delta-only ─────────
-- Split spell channel (Batch 3 PR 5a B3-24):
--   meleeOut = (40 + 800/14) * pHit(1.0) * pExp(0.945) * mCrit(1.20) = 110.16
--   spellOut = (50 + 100 * 0.10) * pSpellHit(1.0) * mSpellCrit(1.0) = 60.0
--   totalOut = 170.16; +30 SP moves spellOut by +3.0 -> 3 / 170.16 = 0.017630465
--   at 0 SP totals: totalOut = 160.16 -> 3 / 160.16 = 0.018731269
do
  local th = enhTotals(100)
  local okS, resS = pcall(P.judge, { SpellPower = 30 }, {}, ENH, th, UNMEAS)
  check(okS and resS ~= nil and math.abs(resS.margin - 3 / 170.16) < 1e-9,
    "D1. +30 SpellPower margin is 3/full-output (got " .. tostring(okS and resS and resS.margin) .. ")")
  local ok0, res0 = pcall(P.judge, { SpellPower = 30 }, {}, ENH, enhTotals(0), UNMEAS)
  check(ok0 and res0 ~= nil and math.abs(res0.margin - 3 / 160.16) < 1e-9,
    "D2. at 0 SP totals the denominator is meleeOut + spellBase (got "
    .. tostring(ok0 and res0 and res0.margin) .. ")")
  check(okS and resS ~= nil and resS.bandSource == "enhancement spell K -20%",
    "D3. the band's worst perturbation on a spell pair is the spell K +/-20% leg (got "
    .. tostring(okS and resS and resS.bandSource) .. ")")
end

-- ── E. Mental Dexterity + Mental Quickness + Int->spell crit on one Int move
-- +30 Int = +30 AP (MD), +9 effective SP (MQ), AND +30/59.2 spell crit on
-- the split hybrid spell channel (intPerCrit60 = 59.2, critMult = 1.50).
do
  local th = enhTotals(100)
  local okI, resI = pcall(P.judge, { Intellect = 30 }, {}, ENH, th, UNMEAS)
  local okC, resC = pcall(P.judge, { AttackPower = 30, SpellPower = 9 }, {}, ENH, th, UNMEAS)
  check(okI and resI ~= nil and resI.margin > 0, "E1. +30 Intellect alone is judged and positive")
  local spellCritBonus = 60.9 * (30 / 59.2 / 100) * 0.50
  local expectedDiff = spellCritBonus / 170.16
  check(okI and okC and resI ~= nil and resC ~= nil
    and math.abs((resI.margin - resC.margin) - expectedDiff) < 1e-9,
    "E2. +30 Intellect equals +30 AP + 9 SP + Int->spell crit (diff="
    .. tostring(okI and okC and resI and resC and (resI.margin - resC.margin)) .. ")")
  local okA, resA = pcall(P.judge, { AttackPower = 30 }, {}, ENH, th, UNMEAS)
  check(okI and okA and resI ~= nil and resA ~= nil and resI.margin > resA.margin,
    "E3. +30 Intellect beats +30 AttackPower alone (the MQ leg adds on top of MD)")
  local okL, resL = pcall(P.judge, {}, { Intellect = 30 }, ENH, th, UNMEAS)
  check(okL and resL ~= nil and resL.margin < 0, "E4. losing 30 Intellect is judged and negative")
end

-- ── F. Authority-mode tails ─────────────────────────────────────────────
do
  local th = enhTotals(100)
  local okN, resN = pcall(P.judge, { NaturePower = 30, Strength = 10 }, {}, ENH, th, UNMEAS)
  local ign = {}
  if okN and resN and type(resN.ignored) == "table" then
    for _, w in ipairs(resN.ignored) do ign[w] = true end
  end
  check(okN and resN ~= nil and ign.NaturePower == nil,
    "F1. NaturePower is priced and leaves the tail for enhancement (B3-25)")
  local okI, resI = pcall(P.judge, { Intellect = 10, Armor = 37 }, {}, ENH, th, UNMEAS)
  local ignI = {}
  if okI and resI and type(resI.ignored) == "table" then
    for _, w in ipairs(resI.ignored) do ignI[w] = true end
  end
  check(okI and resI ~= nil and ignI.Intellect == nil and ignI.Armor == true,
    "F2. Intellect leaves the tail for enhancement; Armor stays named")
end

-- ── G. Other profiles unchanged (4-arg path still refuses) ──────────────
do
  local th = enhTotals(100)
  local RET = { class = "PALADIN", weightsKey = "ret", context = "dungeon", level = 60 }
  -- Dec 24, 2026: ret judges an Intellect-only pair on the 4-arg path too
  -- (Champion of the Light); an unpriced word (Spirit) still refuses.
  local okR, resR = pcall(P.judge, { Intellect = 30 }, {}, RET, th)
  check(okR and resR ~= nil,
    "G1. ret judges an Intellect-only pair on the 4-arg path (got "
    .. tostring(okR and resR) .. ")")
  local okS, resS, _, causeS = pcall(P.judge, { Spirit = 10 }, {}, RET, th)
  check(okS and resS == nil and causeS == "moves_unpriced",
    "G1. ret still refuses an unpriced word (Spirit) on the 4-arg path (got "
    .. tostring(okS and causeS) .. ")")
  local okP, resP, _, causeP = pcall(P.judge, { SpellPower = 30 }, {}, ENH, th)
  check(okP and resP ~= nil,
    "G2. enhancement judges a SpellPower-only pair even on the 4-arg path (got "
    .. tostring(okP and causeP) .. ")")
end

io.stdout:write(string.format("physical_enhancement_int_spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
