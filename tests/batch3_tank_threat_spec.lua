-- batch3_tank_threat_spec.lua — focused coverage for Batch 3 PR 2:
--   B3-04      Bastion scales physical dmg only, never flat threat
--   B3-05/C1-8 Thunder Clap AP perturbation band (0.031 center / 0.09 high)
--   B3-08      Righteous Fury 1.80x applies to all threat (incl. white/reckoning)
--   C1-9       Shieldsworn 6s HS + free HS proc, shieldSpec cap 2, Paladin PlayerTraits
--   B3-29      Bear delta multipliers (Dire Bear 4.6 / Bear 2.8, pre-form Thick Hide, HotW Stam)
--   B3-30      Bear stamp flip (measuredByOwner = true, 5 measured, 7 pending)
--   C1-6       Bear 9/32/10 talent bracket + naturalist / genesis + live overrides
--
-- Run from the repo root:  lua5.1 tests/batch3_tank_threat_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end
local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-9)
end

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
local pkg = { Models = {} }
assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
local Tank = assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)
local T = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)

-- ── 1. B3-05 / C1-8: Thunder Clap AP perturbation band ──────────────────────
do
  check(near(T.THUNDER_CLAP_KAP_CENTER, 0.031, 1e-12),
    "B3-05. T.THUNDER_CLAP_KAP_CENTER == 0.031")
  check(near(T.THUNDER_CLAP_KAP_HIGH, 0.09, 1e-12),
    "B3-05. T.THUNDER_CLAP_KAP_HIGH == 0.09")
  check(#(T.WARRIOR_STAMP.pendingMeasurement or {}) == 9,
    "B3-05. T.WARRIOR_STAMP.pendingMeasurement has 9 entries")
  local tcDef = nil
  for _, d in ipairs(T.WARRIOR_ABILITIES) do
    if d.id == "thunder_clap" then tcDef = d end
  end
  check(tcDef ~= nil and tcDef.kAP == 0 and tcDef.kAPPending == true
    and table.concat(tcDef.pendingMeasurement or {}, ",") == "thunder_clap.mult,thunder_clap.kAP",
    "B3-05. thunder_clap keeps kAP=0, sets kAPPending=true, lists both pending cells")
  local wSpec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "dungeon" }
  local names = T.perturbationNames("60", "dungeon", wSpec) or {}
  local hasCenter, hasHigh = false, false
  for _, n in ipairs(names) do
    if n == "Thunder Clap AP term center (3.1% AP, Foreverhead fit)" then hasCenter = true end
    if n == "Thunder Clap AP term high (9.0% AP, forum upper bound)" then hasHigh = true end
  end
  check(hasCenter and hasHigh,
    "B3-05. warrior perturbationNames includes both Thunder Clap AP alternatives")
  -- Evaluate with Thunder Clap AP perturbation active vs absent.
  local wSnap = {
    strength = 217, agility = 95, attackPower = 434,
    weaponDps = 50, weaponSpeed = 2.0, crit = 5, hit = 0, expertise = 0,
    blockValue = 25, level = 60,
  }
  local sheet = T.WARRIOR_SHEETS["60"]
  local ctx = T.WARRIOR_CONTEXTS.dungeon
  local dAP = { dStr = 0, dAgi = 0, dAP = 100, dHitRating = 0, dCritRating = 0, dExp = 0, dBV = 0 }
  local vNone = T.evaluateWarriorContext(wSnap, sheet, ctx, dAP,
    { { name = "none", p = {} } })
  local vHigh = T.evaluateWarriorContext(wSnap, sheet, ctx, dAP,
    { { name = "tcHigh", p = { thunderClapAP = T.THUNDER_CLAP_KAP_HIGH } } })
  check(type(vNone) == "table" and type(vHigh) == "table" and vHigh.band > 0,
    "B3-05. thunderClapAP perturbation produces a non-zero spread on +AP delta")
end

-- ── 2. B3-04: Bastion scales dmg only, never flat threat ────────────────────
do
  local wSnap = {
    strength = 217, agility = 95, attackPower = 434,
    weaponDps = 50, weaponSpeed = 2.0, crit = 5, hit = 0, expertise = 0,
    blockValue = 25, level = 60,
  }
  local tal = T.WARRIOR_SHEETS["60"].talentProfile
  local saved = tal.bastion
  tal.bastion = 0
  local j0 = T.judge({ Strength = 10 }, {}, { class = "WARRIOR", weightsKey = "prot", level = 60, context = "dungeon" },
    { level = 60, threat = wSnap })
  tal.bastion = 5
  local j5 = T.judge({ Strength = 10 }, {}, { class = "WARRIOR", weightsKey = "prot", level = 60, context = "dungeon" },
    { level = 60, threat = wSnap })
  tal.bastion = saved
  check(near(j5.zeroTerms.white / j0.zeroTerms.white, 1.10, 1e-9),
    "B3-04. Bastion 5/5 multiplies white dmg by 1.10x")
  check(j5.zeroTerms.shield_slam > j0.zeroTerms.shield_slam,
    "B3-04. Bastion 5/5 increases Shield Slam dmg term")
  check(near(j5.zeroTerms.sunder_armor, j0.zeroTerms.sunder_armor, 1e-12),
    "B3-04. Bastion 5/5 adds zero to flat-only Sunder Armor (dmg == 0)")
end

-- ── 3. B3-08: Righteous Fury 1.80x applies to all threat ────────────────────
do
  local palTotals = {
    level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    bonusHealing = 200 * 48 / 47, bonusDamage = 159 * 48 / 47,
    stats = { Strength = 170 * 48 / 47, Agility = 75 * 48 / 47, Stamina = 190 * 48 / 47,
      Intellect = 130 * 48 / 47, Spirit = 95 * 48 / 47, Armor = 3100 * 48 / 47 },
  }
  local tal45 = T.TALENT_BY_BRACKET["45-49"]
  check(tal45.improvedRighteousFuryThreatBonus == 0,
    "B3-08. improvedRighteousFuryThreatBonus stays 0 (flagged D-1)")
  local savedRF = tal45.righteousFury
  tal45.righteousFury = false
  local jNoRF = T.judge({ Strength = 1 }, {}, { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon" }, palTotals)
  tal45.righteousFury = true
  local jRF = T.judge({ Strength = 1 }, {}, { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon" }, palTotals)
  tal45.righteousFury = savedRF
  check(near(jRF.zeroTerms.white / jNoRF.zeroTerms.white, 1.80, 1e-9),
    "B3-08. Righteous Fury multiplies white swings by 1.80x")
  check(near(jRF.zeroTerms.reckoning / jNoRF.zeroTerms.reckoning, 1.80, 1e-9),
    "B3-08. Righteous Fury multiplies reckoning swings by 1.80x")
end

-- ── 4. C1-9: Shieldsworn + Paladin PlayerTraits + shieldSpec cap 2 ──────────
do
  for _, bk in ipairs({ "25-29", "30-34", "35-39", "40-44", "45-49", "50-54", "55-59", "60" }) do
    check(T.TALENT_BY_BRACKET[bk].shieldSpecialization == 2,
      "C1-9. shieldSpecialization capped at 2 for " .. bk)
  end
  for _, bk in ipairs({ "1-4", "5-9", "10-14", "15-19", "20-24", "25-29", "30-34", "35-39" }) do
    check(T.TALENT_BY_BRACKET[bk].shieldsworn == false,
      "C1-9. shieldsworn false for " .. bk)
  end
  for _, bk in ipairs({ "40-44", "45-49", "50-54", "55-59", "60" }) do
    check(T.TALENT_BY_BRACKET[bk].shieldsworn == true,
      "C1-9. shieldsworn true for " .. bk)
  end

  local palTotals = {
    level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0,
    bonusHealing = 200 * 48 / 47, bonusDamage = 159 * 48 / 47,
    stats = { Strength = 170 * 48 / 47, Agility = 75 * 48 / 47, Stamina = 190 * 48 / 47,
      Intellect = 130 * 48 / 47, Spirit = 95 * 48 / 47, Armor = 3100 * 48 / 47 },
  }
  local baseSpec = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon" }
  local noSW = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
    shieldswornRank = 0 }
  local withSW = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
    shieldswornRank = 1 }
  local jNoSW = T.judge({ Strength = 1 }, {}, noSW, palTotals)
  local jSW = T.judge({ Strength = 1 }, {}, withSW, palTotals)
  check(near(jSW.zeroTerms.holy_strike_weapon / jNoSW.zeroTerms.holy_strike_weapon, 2.0, 1e-9),
    "C1-9. Shieldsworn doubles holy_strike_weapon rate (1/12 -> 1/6)")
  check(near(jSW.zeroTerms.holy_strike_holy / jNoSW.zeroTerms.holy_strike_holy, 2.0, 1e-9),
    "C1-9. Shieldsworn doubles holy_strike_holy rate (1/12 -> 1/6)")
  -- Free Holy Shield proc: at 5% block chance, base blockEvents = 0.05; Shieldsworn adds 1/6.
  check(near(jSW.zeroTerms.holy_shield / jNoSW.zeroTerms.holy_shield, (0.05 + 1/6) / 0.05, 1e-9),
    "C1-9. Shieldsworn adds 1/6 free Holy Shield procs/sec without consuming charges")
  -- Non-mutating check: T.TALENT_BY_BRACKET["45-49"] stays untouched.
  check(T.TALENT_BY_BRACKET["45-49"].shieldsworn == true
    and T.TALENT_BY_BRACKET["45-49"].ironCreed == 5
    and T.TALENT_BY_BRACKET["45-49"].reckoning == 5
    and T.TALENT_BY_BRACKET["45-49"].precision == 3,
    "C1-9. live overrides never mutate T.TALENT_BY_BRACKET")
  -- Live precision, ironCreed, reckoning overrides.
  local lowTraits = { class = "PALADIN", weightsKey = "prot", level = 48, context = "dungeon",
    paladinPrecisionRank = 0, ironCreedRank = 0, reckoningRank = 0 }
  local jDef = T.judge({ Strength = 1 }, {}, baseSpec, palTotals)
  local jLow = T.judge({ Strength = 1 }, {}, lowTraits, palTotals)
  check(jLow.zeroTerms.reckoning == 0 and jDef.zeroTerms.reckoning > 0,
    "C1-9. reckoningRank = 0 zeroes Reckoning TPS")
  check(near(jDef.zeroTerms.holy_strike_holy / jLow.zeroTerms.holy_strike_holy,
    (1.25 / 1.00) * ((100 - (6 - 3) - 16.5) / (100 - 6 - 16.5)), 1e-9),
    "C1-9. ironCreedRank and paladinPrecisionRank scale HS and hit factor cleanly")
  -- Live cotlRank adds dInt * 0.12 * r to spEff (0 when absent/0).
  local jCotl0 = T.judge({ Intellect = 20 }, {}, { class = "PALADIN", weightsKey = "prot", level = 48,
    context = "dungeon", cotlRank = 0 }, palTotals)
  local jCotl5 = T.judge({ Intellect = 20 }, {}, { class = "PALADIN", weightsKey = "prot", level = 48,
    context = "dungeon", cotlRank = 5 }, palTotals)
  check(jCotl5.threatCand > jCotl0.threatCand and near(jCotl5.threatEq, jCotl0.threatEq, 1e-12),
    "C1-9. cotlRank=5 adds dInt * 0.60 SP delta without inflating baseline")
  -- prepareScorer threads live Paladin traits too.
  local scNoSW = T.prepareScorer(noSW, palTotals)
  local scSW = T.prepareScorer(withSW, palTotals)
  check(type(scNoSW) == "table" and type(scSW) == "table" and scSW.baseM > scNoSW.baseM,
    "C1-9. prepareScorer threads live shieldswornRank")
  -- BLOCK stays threat-zero.
  local jBlk = T.judge({ Block = 25 }, {}, baseSpec, palTotals)
  check(jBlk.margin == 0 and jBlk.state == "neu",
    "C1-9. BLOCK stays threat-zero with Shieldsworn")
end

-- ── 5. B3-29: Bear delta multipliers in Tank.lua ────────────────────────────
do
  check(Tank.SPEC_PROFILES.DRUID.feral_bear.bearForm == true
    and Tank.SPEC_PROFILES.DRUID.feral_bear_offensive.bearForm == true,
    "B3-29. DRUID bear profiles carry bearForm = true")
  check(Tank.DIRE_BEAR_ARMOR_MULT == 4.6 and Tank.BEAR_ARMOR_MULT == 2.8
    and near(Tank.HOTW_STAM_PER_RANK, 0.04, 1e-12),
    "B3-29. exported Bear constants (4.6 / 2.8 / 0.04)")

  local function bearTot(lv, def)
    return {
      level = lv, hpPerStamina = 15,
      tank = { hpMax = 3000, armor = 3000, defense = def or (5 * lv),
        dodge = 10, parry = 0, blockChance = 0, blockValue = 0,
        hpPerStamina = 15, level = lv },
    }
  end
  local b30 = { class = "DRUID", weightsKey = "feral_bear", level = 30, context = "dungeon",
    thickHideRank = 0, hotwRank = 0 }
  local b40 = { class = "DRUID", weightsKey = "feral_bear", level = 40, context = "dungeon",
    thickHideRank = 0, hotwRank = 0 }
  -- Compare +100 item Armor vs +100 BonusArmor at L30 (2.8x) and L40 (4.6x).
  local a30Item = Tank.judge({ Armor = 100 }, {}, b30, bearTot(30), { am1 = true })
  local a30Bonus = Tank.judge({ BonusArmor = 100 }, {}, b30, bearTot(30), { am1 = true })
  local a40Item = Tank.judge({ Armor = 100 }, {}, b40, bearTot(40), { am1 = true })
  local a40Bonus = Tank.judge({ BonusArmor = 100 }, {}, b40, bearTot(40), { am1 = true })
  check(a30Item.margin > a30Bonus.margin and a40Item.margin > a40Bonus.margin,
    "B3-29. item Armor receives form multiplier while BonusArmor stays flat")
  check(a40Item.margin > a30Item.margin,
    "B3-29. Dire Bear (L40, 4.6x) multiplies item Armor more than Bear (L30, 2.8x)")
  -- Thick Hide pre-form: +10 Defense above 5*level adds 30 armor * 4.6 = 138 armor at rank 3.
  local b48TH0 = { class = "DRUID", weightsKey = "feral_bear", level = 48, context = "dungeon",
    thickHideRank = 0, hotwRank = 0 }
  local b48TH3 = { class = "DRUID", weightsKey = "feral_bear", level = 48, context = "dungeon",
    thickHideRank = 3, hotwRank = 0 }
  local jTH0 = Tank.judge({ Defense = 10 }, {}, b48TH0, bearTot(48, 240), { am1 = true })
  local jTH3 = Tank.judge({ Defense = 10 }, {}, b48TH3, bearTot(48, 240), { am1 = true })
  check(jTH3.margin > jTH0.margin,
    "B3-29. thickHideRank=3 adds pre-form armor for Defense above 5*level")
  -- Exact pre-form equivalence: +10 Def at TH=3 minus TH=0 equals +138 flat BonusArmor added on TH=0 baseline.
  local scTH0 = Tank.prepareScorer(b48TH0, bearTot(48, 240), { am1 = true })
  local scTH3 = Tank.prepareScorer(b48TH3, bearTot(48, 240), { am1 = true })
  local mDefTH3 = scTH3.scoreDelta({ Defense = 10 })
  local mDefPlusBA = scTH0.scoreDelta({ Defense = 10, BonusArmor = 3 * 10 * 4.6 })
  check(near(mDefTH3, mDefPlusBA, 1e-9),
    "B3-29. Thick Hide armor matches 3 * 10 * 4.6 = 138 effective armor (pre-form)")
  -- HotW Stamina: NO form Stamina multiplier; hotwRank=0 gives 1.0x, hotwRank=5 gives 1.20x.
  local b48H0 = { class = "DRUID", weightsKey = "feral_bear", level = 48, context = "dungeon",
    thickHideRank = 0, hotwRank = 0 }
  local b48H5 = { class = "DRUID", weightsKey = "feral_bear", level = 48, context = "dungeon",
    thickHideRank = 0, hotwRank = 5 }
  local sH0 = Tank.judge({ Stamina = 10 }, {}, b48H0, bearTot(48), { am1 = true })
  local sH5 = Tank.judge({ Stamina = 10 }, {}, b48H5, bearTot(48), { am1 = true })
  check(near(sH0.margin, (10 * 15) / 3000, 1e-9),
    "B3-29. hotwRank=0 has NO form Stamina multiplier (exact 10*15/3000 = +5.0%)")
  check(near(sH5.margin, (10 * 1.20 * 15) / 3000, 1e-9),
    "B3-29. hotwRank=5 gives exact +20% Stamina multiplier (+6.0%)")
end

-- ── 6. B3-30: Bear stamp flip ───────────────────────────────────────────────
do
  local S = T.BEAR_STAMP
  check(S.measuredByOwner == true, "B3-30. BEAR_STAMP.measuredByOwner == true")
  check(#(S.measuredCells or {}) == 5, "B3-30. BEAR_STAMP.measuredCells has 5 entries")
  check(#(S.pendingMeasurement or {}) == 7, "B3-30. BEAR_STAMP.pendingMeasurement has 7 entries")
  check(T.BEAR_FORM_MULT == 2.15, "B3-30. BEAR_FORM_MULT unchanged (2.15)")
end

-- ── 7. C1-6: Bear 9/32/10 + naturalist / genesis + live overrides ───────────
do
  local tal60 = T.BEAR_TALENT_BY_BRACKET["60"]
  check(tal60.naturalist == 5 and tal60.genesis == 5
    and tal60.primalBite == 1 and tal60.lacerate == 1 and tal60.rendAndTear == 5,
    "C1-6. L60 bear bracket is Archon 9/32/10 (naturalist=5, genesis=5)")
  check(T.BEAR_TALENT_BY_BRACKET["45-49"].naturalist == 0
    and T.BEAR_TALENT_BY_BRACKET["45-49"].genesis == 0,
    "C1-6. sub-60 bear brackets keep naturalist=0, genesis=0")
  local snap60 = {
    strength = 170 * 60 / 47, agility = 75 * 60 / 47,
    attackPower = 2 * 170 * 60 / 47 + 180 + 90, weaponDps = 50,
    crit = 5 + (75 * 60 / 47) / 20 + 6 + 3, hit = 0, expertise = 0, level = 60,
  }
  local savedNat, savedGen = tal60.naturalist, tal60.genesis
  tal60.naturalist, tal60.genesis = 0, 0
  local j0 = T.judge({ Strength = 1 }, {}, { class = "DRUID", weightsKey = "feral_bear", level = 60, context = "dungeon" },
    { level = 60, threat = snap60 })
  tal60.naturalist, tal60.genesis = 5, 5
  local j5 = T.judge({ Strength = 1 }, {}, { class = "DRUID", weightsKey = "feral_bear", level = 60, context = "dungeon" },
    { level = 60, threat = snap60 })
  tal60.naturalist, tal60.genesis = savedNat, savedGen
  check(near(j5.zeroTerms.white / j0.zeroTerms.white, 1.10, 1e-9),
    "C1-6. naturalist 5/5 scales white dmg by 1.10x")
  check(near(j5.zeroTerms.lacerate_bleed / j0.zeroTerms.lacerate_bleed, 1.10 * 1.10, 1e-9),
    "C1-6. naturalist 5/5 + genesis 5/5 scale lacerate_bleed by 1.21x")
  check(near(j5.zeroTerms.demoralizing_roar, j0.zeroTerms.demoralizing_roar, 1e-12),
    "C1-6. flat Demoralizing Roar is unaffected by naturalist/genesis")
  -- Live predatoryStrikesRank / hotwRank overrides do not mutate template table.
  local ov = T.judge({ Strength = 1 }, {}, { class = "DRUID", weightsKey = "feral_bear", level = 60,
    context = "dungeon", predatoryStrikesRank = 1, hotwRank = 2 }, { level = 60, threat = snap60 })
  check(ov.talentProfile.predatoryStrikes == 1 and ov.talentProfile.hotw == 2
    and T.BEAR_TALENT_BY_BRACKET["60"].predatoryStrikes == 3
    and T.BEAR_TALENT_BY_BRACKET["60"].hotw == nil,
    "C1-6. live predatoryStrikesRank/hotwRank override returned talentProfile without mutating bracket table")
end

if failed == 0 then
  print(string.format("batch3_tank_threat_spec: %d check(s), 0 failed", checks))
  print("batch3_tank_threat_spec: ok")
else
  print(string.format("batch3_tank_threat_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
