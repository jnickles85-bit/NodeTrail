-- MightiePack / Models / Physical — Physical DPS Counterfactual Arbitration Model.
--
-- Phase 3 PR #1: extends Touchstone's finite-difference + parameter-uncertainty
-- error-band methodology (Arbitration.lua) to Physical DPS across all 6 physical
-- classes (11 profiles):
--   * Warrior:  arms, fury
--   * Paladin:  ret
--   * Shaman:   enhancement
--   * Druid:    feral_cat
--   * Rogue:    assassination, combat, subtlety
--   * Hunter:   beast_mastery, marksmanship, survival
--
-- Closed-form finite-difference model:
--   BaseDPS(T) = WeaponDPS(T) + (AP(T) / 14) * apWeight
--   P_hit(T)   = (1 - whiteShare) * P_yellowHit(T) + whiteShare * P_whiteHit(T)
--   P_exp(T)   = 1 - max(0, dodgeBase - Expertise%(T))   (1.0 for Hunters)
--   m_crit(T)  = 1 + (Crit%(T) / 100) * (CritMult - 1)
--   m_haste(T) = 1 + (Haste%(T) / 100) * hasteWeight
--   M(T)       = BaseDPS(T) * P_hit(T) * P_exp(T) * m_crit(T) * m_haste(T)
--   margin     = (M(T') - M(T)) / M(T)
--
-- Parameter-uncertainty error band:
--   Perturbs apWeight (+/-20%), critMult (2.0 vs 2.2), whiteShare (+/-20%),
--   hasteWeight (+/-20%), and agi->crit level extrapolation (+/-30% away from 60).
--   DECISIVE iff |margin| > band AND |margin| > 0.01 (same 1% floor as Arbitration).
--
-- Forever client guardrails:
--   * Zero combat-log usage, zero addon comms, zero work before ADDON_LOADED.
--   * Live totals reader (ReadTotals) runs out of combat only, screens every
--     return with issecretvalue, and fails closed when totals are incomplete.
--   * Unpriced stats (e.g. SpellPower, Intellect, Defense) are refused rather
--     than silently ignored (fail-closed honesty).
--   * S3 authority mode (`mode.unmeasured`, the optional fifth argument of
--     P.judge): the closed 44-word unmeasured class is ignored-and-named by
--     PhysicalAuthority instead of refused; the 4-arg path is byte-identical.

local _, pkg = ...

local P = {}
P.name = "physical"
P.ENABLED = true
P.FLOOR = 0.01
P.DW_OH_PENALTY = 0.50

-- ── Instant-strike cast cadence (option A) ────────────────────────────────
-- Instant strikes are priced at a real cast cadence — Energy regenerated per
-- second ÷ Sinister Strike's Energy cost — not at the worn weapon's swing
-- speed. Energy refills at a fixed rate that neither weapon speed nor haste
-- touches (Rogue dossier W1-W6, W17), so the cast rate is a constant and the
-- slow weapon wins on per-swing damage at an unchanged cadence.
--
-- The two legs have different evidence, and the stamp/provenance says so:
--   * SS Energy cost = 45 base — CITED owner read (Dec 25, 2026; dossier
--     §12.5, C-26, WS-36–WS-45): the 30-Energy tooltip reconciles as
--     45 − 5 (Efficient Strikes 2/2) − 10 (Poised, out of combat at max
--     Energy), cross-checked by 18 dmg = 15 × 1.20 (Aggression 2/3).
--   * Energy regen = 10/s — CANDIDATE, NOT a read (G-10). The owner
--     confirmed only that the bar fills smoothly (no ticks). Every stamp and
--     provenance line that prints this rate must flag it candidate.
--
-- Efficient Strikes (ex-Improved Sinister Strike; spell 13732, Combat tier
-- 1, 2 ranks) reduces the SS Energy cost by 3 (rank 1) / 5 (rank 2) — WS-38;
-- the tooltip's "by 5" is the known single-value display artefact (C-24).
-- Effective SS cost is therefore 45 / 42 / 40 for ranks 0 / 1 / 2.
--
-- The rate is per-character: the live C_Traits rank read (PlayerTraits,
-- outside this pure module) arrives as `spec.efficientStrikesRank`. When no
-- rank/cost input arrives, the model uses the baked FALLBACK — rank 2,
-- cost 40, rate 10/40 = 0.25 casts/s, 4.0 s cadence — and reports
-- `instantStrike.source = "fallback"` with the rank it assumed. A fixed
-- 2/2 assumption with no provenance would be wrong for every rogue who did
-- not take the talent; the fallback is honest only because it says so.
P.SS_ENERGY_COST       = 45  -- cited owner read, see above
P.ENERGY_REGEN_PER_SEC = 10  -- CANDIDATE, NOT a read (G-10): smooth fill only
P.ENERGY_REGEN_IS_CANDIDATE = true
P.EFFICIENT_STRIKES_SPELL_ID = 13732
P.EFFICIENT_STRIKES_COST_REDUCTION = { [0] = 0, [1] = 3, [2] = 5 }
P.EFFICIENT_STRIKES_FALLBACK_RANK = 2

-- Warrior Furious Precision (spell 1323963): off-hand white hit % bonus by
-- rank. D-5 flagged assumption: sheet headline Hit already folds FP in, so
-- this bonus is applied ONLY to off-hand white swings and is NEVER deducted
-- from effPhys.hit or playerHitPercent.
P.FURIOUS_PRECISION_OH_HIT = { [0] = 0, [1] = 4, [2] = 7, [3] = 10 }

-- Base spell miss chance by context (same-level / +1..+2 / boss +3).
P.SPELL_BASE_MISS = { leveling = 4.0, dungeon = 6.0, raid = 17.0 }

-- Hunter Lone Wolf (Dec 4 hotfix: 15%, NOT 20%).
P.LONE_WOLF_BONUS = 0.15

-- Enhancement Maelstrom Weapon (spell 408498): silent spell hit % offset
-- (D-5 flagged assumption) and per-stack Lightning Bolt damage bonus by rank.
P.MAELSTROM_SPELL_HIT = { [0] = 0, [1] = 1, [2] = 3, [3] = 5, [4] = 7, [5] = 9 }
P.MAELSTROM_LB_DMG_PER_STACK = { [0] = 0, [1] = 0.03, [2] = 0.06, [3] = 0.09, [4] = 0.12, [5] = 0.15 }

local function validEfficientStrikesRank(rank)
  return type(rank) == "number" and rank == math.floor(rank) and rank >= 0 and rank <= 2
end

-- Effective SS Energy cost for an Efficient Strikes rank (0..2), or nil
-- for any other input — callers fall back rather than price a guessed rank.
function P.efficientStrikesCost(rank)
  if not validEfficientStrikesRank(rank) then return nil end
  return P.SS_ENERGY_COST - (P.EFFICIENT_STRIKES_COST_REDUCTION[rank] or 0)
end

-- Casts per second for a given effective SS Energy cost, or nil when the
-- cost (or the regen candidate) is not a positive number.
function P.instantStrikeRateForCost(cost)
  if type(cost) ~= "number" or cost <= 0 then return nil end
  if type(P.ENERGY_REGEN_PER_SEC) ~= "number" or P.ENERGY_REGEN_PER_SEC <= 0 then return nil end
  return P.ENERGY_REGEN_PER_SEC / cost
end

-- Casts per second for an Efficient Strikes rank (0..2), or nil for any
-- other input. rank 0 -> 10/45, rank 1 -> 10/42, rank 2 -> 10/40.
function P.instantStrikeRateForRank(rank)
  return P.instantStrikeRateForCost(P.efficientStrikesCost(rank))
end

-- Default rate when no rank/cost input arrives: the baked 2/2 fallback
-- (10/40 = 0.25 casts/s, 4.0 s cadence). Per-character rates override this
-- through resolvePhysicalSetup's effPhys.instantStrikeRate.
P.INSTANT_STRIKE_RATE = P.instantStrikeRateForRank(P.EFFICIENT_STRIKES_FALLBACK_RANK)
P.INSTANT_STRIKE_CADENCE = 1 / P.INSTANT_STRIKE_RATE

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.Physical = P
end

-- ── Class / spec physical conversion tables (Classic / Forever 1.60.1) ────
-- apPerStr, apPerAgi: Attack Power (or Ranged AP for Hunter) per stat point.
-- apPerInt: Attack Power per Intellect point, present ONLY on a profile whose
-- spec converts Intellect to attack power (Marksmanship / Careful Aim, ranged;
-- Enhancement / Mental Dexterity, melee).
-- spPerInt: spell power per Intellect point, on the two profiles with an
-- Intellect -> spell conversion: enhancement (Mental Quickness 2/2, 0.30) and
-- ret (Champion of the Light 5/5, 0.60 -- see RET_COTL_SP_PER_INT below).
-- spellK: the declared DPS value of one effective spell-power point for the
-- enhancement profile's spell component (see ENH_SPELL_BASE). Ret has its own
-- spell component instead (retSpell = true; SoR + JoR + Holy Strike, priced
-- from the owner's measured coefficients -- see RET_HS_SP_COEF).
-- agiPerCrit60: Agility per 1% physical crit at level 60 (scales by level/60).
-- dualWield: true when white swings suffer the 19% DW miss penalty.
-- ranged: true for Hunter (uses RAP, ranged crit, no target dodge/expertise).
-- whiteShare: nominal white-swing share of total damage (perturbed +/-20%).
P.SPEC_PROFILES = {
  WARRIOR = {
    arms = { apPerStr = 2, apPerAgi = 0, agiPerCrit60 = 20, critMult = 2.20, dualWield = false, canDW = false, ranged = false, whiteShare = 0.35, weapon1A = true, weaponProfile = "arms" },
    fury = { apPerStr = 2, apPerAgi = 0, agiPerCrit60 = 20, ohPenalty = 0.625, critMult = 2.20, dualWield = true,  canDW = true,  ranged = false, whiteShare = 0.45, weapon1A = true, weaponProfile = "fury" },
  },
  PALADIN = {
    -- Retribution (Dec 24, 2026: the spell channel). Ret is a hybrid: Seal of
    -- Righteousness, Judgement of Righteousness and Holy Strike all scale with
    -- spell power, and Champion of the Light (Ret tree, 12/24/36/48/60% of
    -- Intellect -> spell damage, W17) turns Intellect into spell damage too.
    -- spPerInt = 0.60 at 5/5 and retSpell = true carry that component on EVERY
    -- branch -- armour pairs included (see the ret spell component in
    -- computeOutput). THE ASSUMPTIONS, same as enhancement's and marksmanship's:
    -- max rank baked because the comparator sees no talents (W3: the talent is
    -- reached around L39, so a sub-39 Ret reads high on Intellect here), the
    -- rank bases and the Holy Strike cadence are DECLARED, not measured.
    ret  = { apPerStr = 2, apPerAgi = 0, spPerInt = 0.60, retSpell = true, intPerCrit60 = 59.9, agiPerCrit60 = 20, dualWield = false, canDW = false, ranged = false, whiteShare = 0.40, weapon1A = true, weaponProfile = "ret" },
  },
  SHAMAN = {
    -- Mental Dexterity + Mental Quickness (owner-ruled Dec 22, 2026; live
    -- 1.60.1 tooltips in obsidian/wow-forever/shaman-reference.md):
    -- Mental Dexterity converts Intellect to Attack Power at 33/66/100% --
    -- at 3/3 one Intellect is one AP, so enhancement carries apPerInt = 1.0
    -- and Intellect is PRICED for this profile instead of named unmeasured.
    -- Mental Quickness converts Intellect to spell damage and healing at
    -- 15/30% -- at 2/2 spPerInt = 0.30, priced through the declared spell
    -- component below (spellK / ENH_SPELL_BASE); SpellPower and SpellDamage
    -- are priced for this profile on the same term. THE ASSUMPTIONS, same
    -- as marksmanship's: max ranks baked because the comparator sees no
    -- talents; an Enhancement build with fewer points reads high here.
    -- ANCESTRAL KNOWLEDGE (B5-16, spell 17485, +2%/rank Int up to 5/5):
    -- when spec.ancestralKnowledgeRank arrives, effProf.intMult scales raw
    -- Intellect deltas once inside buildCandDelta on every path (TruthLayer
    -- slopes are per sheet/effective stat, so item->sheet intMult applies
    -- there too). Sheet totals are untouched. Absent rank keeps intMult = 1.0
    -- (zero drift from earlier baselines).
    -- The healing leg of Mental Quickness is deliberately NOT priced (an
    -- Enhancement shaman's off-healing is judged nowhere in this pack).
    -- NaturePower and FirePower are priced through the declared school shares
    -- (spellSchools, perturbed +/-0.15 in the band); FrostPower stays
    -- unmeasured-named.
    enhancement = { apPerStr = 2, apPerAgi = 0, apPerInt = 1.0, spPerInt = 0.30, spellK = 0.10, intPerCrit60 = 59.2, spellSchools = { NaturePower = 0.75, FirePower = 0.25 }, agiPerCrit60 = 20, dualWield = false, canDW = false, ranged = false, whiteShare = 0.45, weapon1A = true, weaponProfile = "enhancement" },
  },
  DRUID = {
    feral_cat = { apPerStr = 2, apPerAgi = 1, agiPerCrit60 = 20, dualWield = false, canDW = false, ranged = false, whiteShare = 0.40, feral = true, weapon1A = true, weaponProfile = "feral_cat" },
  },
  ROGUE = {
    assassination = { apPerStr = 1, apPerAgi = 1, agiPerCrit60 = 29, ohPenalty = 0.50, critMult = 2.30, dualWield = true, canDW = true, ranged = false, whiteShare = 0.42, poisonShare = 0.28, prefersDaggers = true, hasteScope = "white_and_poison", weapon1A = true, weaponProfile = "rogue_assassination" },
    combat        = { apPerStr = 1, apPerAgi = 1, agiPerCrit60 = 29, ohPenalty = 0.75, critMult = 2.15, dualWield = true, canDW = true, ranged = false, whiteShare = 0.50, poisonShare = 0.18, hasteScope = "white_and_poison", weapon1A = true, weaponProfile = "rogue_combat" },
    subtlety      = { apPerStr = 1, apPerAgi = 1, agiPerCrit60 = 29, ohPenalty = 0.50, critMult = 2.30, dualWield = true, canDW = true, ranged = false, whiteShare = 0.38, poisonShare = 0.14, hasteScope = "white_and_poison", weapon1A = true, weaponProfile = "rogue_subtlety" },
  },
  HUNTER = {
    beast_mastery = { apPerStr = 0, apPerAgi = 2, apPerInt = 1.0, agiPerCrit60 = 53, critMult = 2.30, petShare = 0.30, petShareDelta = 0.10, petApScale = 0.22, dualWield = false, canDW = false, ranged = true, whiteShare = 0.55, weapon1A = true, weaponProfile = "hunter" },
    -- Careful Aim (owner-raised Dec 20, 2026): "Increases melee and ranged
    -- Attack Power by 20/40/60/80/100% of the Hunter's Intellect." At 5/5 one
    -- Intellect is one Ranged AP, so marksmanship and beast_mastery carry
    -- apPerInt = 1.0 (overridden when spec.carefulAimRank 0..5 is supplied).
    -- Survival keeps no default apPerInt unless explicit spec.carefulAimRank > 0.
    marksmanship  = { apPerStr = 0, apPerAgi = 2, apPerInt = 1.0, agiPerCrit60 = 53, critMult = 2.30, dualWield = false, canDW = false, ranged = true, whiteShare = 0.50, weapon1A = true, weaponProfile = "hunter" },
    survival      = { apPerStr = 1, apPerAgi = 1, agiPerCrit60 = 53, ohPenalty = 0.75, critMult = 2.30, dualWield = true, canDW = true, ranged = false, whiteShare = 0.45, weapon1A = true, weaponProfile = "hunter_survival" },
  },
}

-- Optional ranged Survival stance override (spec.survivalStance == "ranged").
local HUNTER_SURVIVAL_RANGED = {
  apPerStr = 0, apPerAgi = 2, agiPerCrit60 = 53, critMult = 2.30,
  dualWield = false, canDW = false, ranged = true, whiteShare = 0.45,
  weapon1A = true, weaponProfile = "hunter",
}

-- Context target-defense parameters (same-level / +1..+2 / boss +3).
-- glancing: the flat percentage of white swings that glance and therefore
-- cannot crit, which puts a second, lower crit ceiling under a dual-wielder.
P.CONTEXTS = {
  leveling = { key = "leveling", label = "Leveling", yellowMiss = 5.0, dwPenalty = 19.0, dodge = 5.0, glancing = 10.0, spellMiss = P.SPELL_BASE_MISS.leveling },
  dungeon  = { key = "dungeon",  label = "Dungeon",  yellowMiss = 6.0, dwPenalty = 19.0, dodge = 5.5, glancing = 30.0, spellMiss = P.SPELL_BASE_MISS.dungeon },
  raid     = { key = "raid",     label = "Raid",     yellowMiss = 8.0, dwPenalty = 19.0, dodge = 6.5, glancing = 40.0, spellMiss = P.SPELL_BASE_MISS.raid },
}
P.CONTEXT_ORDER = { "leveling", "dungeon", "raid" }

P.PERTURB = {
  apWeight       = 0.20,
  whiteShare     = 0.20,
  hasteWeight    = 0.20,
  critMultDelta  = 0.15,
  levelScale     = 0.30,
  instantCadence = 0.25,
  measured       = 0.02, -- +/-2% residual floor on a TruthLayer-calibrated slope
}

-- Parser rating units matching Verdict.statTable (Verdict.lua).
P.HIT_RATING_PER_PCT   = 10
P.CRIT_RATING_PER_PCT  = 14
P.HASTE_RATING_PER_PCT = 10

-- A7(d) Phase 1A (Forever 1.60.1, build 71542): declared ammo DPS tiers and
-- Aimed Shot rank flats. Multi-Shot unlocks at level 18 with flat bonus 0
-- (Forever collapsed single rank).
P.AMMO_DPS_BY_LEVEL = {
  { minLevel = 1,  dps = 1.5 },
  { minLevel = 10, dps = 3.5 },
  { minLevel = 25, dps = 7.5 },
  { minLevel = 40, dps = 13.0 },
  { minLevel = 50, dps = 15.5 },
  { minLevel = 55, dps = 17.5 },
}

P.AIMED_SHOT_RANKS = {
  { learn = 20, flat = 42 },  -- D-8: rank 1 updated 40 -> 42; ranks 2-6 provisional
  { learn = 28, flat = 70 },
  { learn = 36, flat = 115 },
  { learn = 44, flat = 185 },
  { learn = 52, flat = 260 },
  { learn = 60, flat = 350 },
}

-- A7(d) Phase 1B (Result 3 — owner-measured Dec 19, 2026 on L49 Mightie):
-- Seal of Righteousness per-swing damage does NOT scale with weapon speed;
-- Judgement of Righteousness unleash uses k = 0.42 on a 10 s cooldown.
P.SOR_SP_LOW  = 0.0765
P.SOR_SP_HIGH = 0.12
P.SOR_SP_MEAN = (0.0765 + 0.12) / 2
P.JOR_SP_COEF = 0.42
P.JOR_CD      = 10.0

P.SOR_RANKS = {
  { rank = 1, learn = 1,  mean = 3.5,   declared = true },
  { rank = 2, learn = 8,  mean = 6.5,   declared = true },
  { rank = 3, learn = 16, mean = 11.0,  declared = true },
  { rank = 4, learn = 24, mean = 16.5,  declared = true },
  { rank = 5, learn = 32, mean = 22.5,  declared = true },
  { rank = 6, learn = 40, mean = 28.5,  declared = true },
  { rank = 7, learn = 48, mean = 35.25, low = 15.5, high = 55.0, measured = true },
  { rank = 8, learn = 56, mean = 43.0,  declared = true },
}

P.JOR_RANKS = {
  { rank = 2, learn = 10, mean = 28.0,  declared = true },
  { rank = 3, learn = 16, mean = 44.0,  declared = true },
  { rank = 4, learn = 24, mean = 65.0,  declared = true },
  { rank = 5, learn = 32, mean = 88.0,  declared = true },
  { rank = 6, learn = 40, mean = 112.0, declared = true },
  { rank = 7, learn = 48, mean = 134.5, low = 128.0, high = 141.0, measured = true },
  { rank = 8, learn = 56, mean = 162.0, declared = true },
}

-- Enhancement spell component (owner-ruled Dec 22, 2026, Option 1: declared
-- low-end rotation sketch, stamped declared/unverified -- NOT measured, and
-- no tooltip or guide publishes an Enhancement spell share to measure it
-- against). The sketch, low end: Earth Shock on its 6 s cooldown plus one
-- Lightning Bolt per ~20 s. Its SP slope is 0.385/6 + 0.857/20 ~= 0.107 DPS
-- per spell-power point, rounded DOWN to the profile's spellK = 0.10.
-- ENH_SPELL_BASE is the same sketch's non-SP part: average shock base
-- damage on the 6 s cadence, tiered by level (at 60, ~330 / 6 ~= 55,
-- declared low at 50). The component is FULL, not delta-only -- the
-- equipped side carries base + totals spellPower x spellK -- because the
-- margin's denominator is M(eq) at totals: a delta-only term would shrink
-- the denominator by the whole baseline spell DPS and inflate every %.
-- The component rides the model's global hit/crit/haste factors like
-- Ret's SoR/JoR terms do; that is a declared simplification.
P.ENH_SPELL_BASE = {
  { learn = 4,  dps = 8 },
  { learn = 10, dps = 14 },
  { learn = 20, dps = 22 },
  { learn = 30, dps = 30 },
  { learn = 40, dps = 38 },
  { learn = 50, dps = 45 },
  { learn = 60, dps = 50 },
}

-- P.enhSpellBase(level) is defined beside P.sorBase below (it needs the
-- file's `num` helper, declared later than this constants block).

-- ── Retribution spell component (owner-measured Dec 19, 2026, L49 Mightie) ──
-- Ret is a hybrid: three of its channels scale with spell power, and the
-- owner's Dec 19 sitting measured the coefficients (same sheet Threat.lua's
-- paladin abilities carry):
--   * Judgement of Righteousness -- SP k = 0.42 [M] (P.JOR_SP_COEF), R7 base
--     128-141 [M] (P.JOR_RANKS), 10 s cooldown (P.JOR_CD). Unlocks L10.
--   * Seal of Righteousness -- SP 0.0765 low / 0.12 high per swing [M] ->
--     mean 0.09825 (P.SOR_SP_MEAN); the per-swing figure does NOT scale with
--     weapon speed (Result 3), so its DPS is per-swing / swing speed.
--   * Holy Strike (Holy part) -- SP k = 0.19 [M] (second owner reading Dec 19
--     -> honest range 0.19-0.23), declared rank base 93 at L60 (the Threat.lua
--     sheet's declared base60), unlocks L6. The CADENCE is a DECLARED rotation
--     sketch -- one Holy Strike per 12 s, Threat.lua's own declared rate -- NOT
--     measured: the same honesty standard as enhancement's spellK.
-- The component is FULL (rank base + totals spell power x coefficient) on
-- EVERY branch, armour pairs included, shaped like enhancement's
-- ENH_SPELL_BASE / spellK component: the margin denominator M(eq) must carry
-- the baseline spell DPS or every spell margin inflates. Before Dec 24, 2026
-- the SoR/JoR terms existed only inside the modeled-weapon branches, so an
-- armour pair moving spell power read +0.0% for Ret.
-- Champion of the Light (Ret tree, 5 ranks, 12/24/36/48/60% of Intellect ->
-- spell damage; W17, W3) is baked at max rank 5/5 (spPerInt = 0.60) -- the
-- same precedent as enhancement's Mental Quickness 2/2 and marksmanship's
-- Careful Aim 5/5, because the comparator sees no talents. W3 places the
-- talent around L39: a sub-39 Ret reads high on Intellect. Perturbed in the
-- band (cotlScale 0 = the 0/5 rank) on any pair that moves Intellect.
-- NOT priced in this component (declared omissions, not measured): Consecration
-- (Threat.lua carries its measured 0.35 per 8 s cast, but no Ret rotation
-- share is declared here), Seal of Command / Judgement of Command, and the
-- non-Holy school words (HolyPower is priced across all Retribution slots via wordPricedFor and buildCandDelta).
P.RET_HS_SP_COEF   = 0.19
P.RET_HS_SP_LOW    = 0.19
P.RET_HS_SP_HIGH   = 0.23
P.RET_HS_RATE      = 1 / 12   -- declared rotation sketch (one HS per 12 s)
P.RET_HS_BASE60    = 93       -- declared rank base at L60 (Threat.lua sheet)
P.RET_COTL_SP_PER_INT = 0.60  -- 5/5 Champion of the Light (baked max rank)
-- Swing speed for the Seal of Righteousness term when an armour pair's
-- snapshot carries no weaponSpeed: the model's own two-hand normalization
-- speed (3.3 s, declared). Ret weapon pairs carry the compared weapon's speed.
P.RET_ARMOR_SWING_SPEED = 3.3

-- A5 three-state stamp (S3 design §9): every constant on this sheet is DECLARED —
-- nothing in the physical model is measured on live characters; the character's
-- own totals are inputs, not a calibration.
P.STAMP = {
  state = "formula-derived from a declared sheet",
  verified = false,
  unverified = true,
  states = {
    "measured on live characters",
    "formula-derived from a declared sheet",
    "unverified",
  },
  measuredCells = {},
  declaredCells = {
    "spec profiles (11: arms, fury, ret, enhancement, feral_cat, assassination, combat, subtlety, beast_mastery, marksmanship, survival)",
    "contexts (leveling/dungeon/raid: yellowMiss, dwPenalty, dodge, glancing, spellMiss)",
    "perturbations (apWeight, whiteShare, hasteWeight, critMultDelta, levelScale, instantCadence)",
    "instant-strike cast cadence (rate = Energy regen/s ÷ SS cost: SS cost 45 cited owner read, regen 10/s CANDIDATE not a read (G-10); Efficient Strikes spell 13732 rank -3/-5 -> cost 45/42/40; live C_Traits rank via spec.efficientStrikesRank, baked fallback rank 2 -> 0.25 casts/s, 4.0 s, provenance in instantStrike) — replaces the worn-weapon-speed divisor",
    "rating units (Hit 10, Crit 14, Haste 10 per 1%)",
    "dual-wield off-hand penalty (0.50, declared)",
    "enhancement Intellect conversions (Mental Dexterity apPerInt 1.0, Mental Quickness spPerInt 0.30: live 1.60.1 tooltips, Dec 22 2026 dossier)",
    "enhancement spell component (spellK 0.10 DPS per spell-power point, ENH_SPELL_BASE tiers: declared low-end rotation sketch, owner-ruled Dec 22 2026, NOT measured)",
    "retribution spell component (SoR SP 0.0765-0.12/swing, JoR k 0.42, Holy Strike Holy k 0.19: owner-measured Dec 19 2026; rank bases and the 1/12 s Holy Strike cadence DECLARED)",
    "retribution Champion of the Light spPerInt 0.60 (5/5 max rank baked, W17 tooltip; talent reached ~L39 -- declared, not measured)",
  },
  source = "S3 physical design §9 (2026-12-17): Physical.lua SPEC_PROFILES / CONTEXTS / PERTURB are declared constants",
  note = "formula-derived from a declared sheet: no cell is measured on live characters; the character's totals are inputs",
}

-- Words the model prices for EVERY physical profile. Strength STAYS here on
-- purpose, hunters included: real mail and leather drops routinely carry
-- incidental +Strength beside +Agility/+Stamina, and apPerStr = 0 prices its
-- zero ranged contribution honestly instead of refusing every real upgrade
-- that happens to roll it. Do not "fix" that (M9, Dec 14 2026).
local PRICED_WORDS = {
  Strength = true, Agility = true, AttackPower = true,
  Crit = true, Hit = true, Haste = true, WeaponDps = true,
}
local SURVIVAL_WORDS = {
  Stamina = true, Armor = true,
}

-- ── S3 physical authority (design 2026-12-17 §5.1, §9) ─────────────────────
-- WEAPON_WORDS — the four weapon words A7(d) keeps out of scope. Under the
-- authority's mode they are REFUSED (the pair falls back to the ladder with the
-- A3 sentence, and the authority never prices a weapon swap); the 4-arg path
-- keeps its own rules (WeaponDps priced; RangedDps is the hunter's WeaponDps
-- alias and is not a KNOWN tooltip word). WeaponSkill moved to UNMEASURED_ORDER
-- (C1-12: 4 weapon words, 45 unmeasured words).
P.WEAPON_WORDS = {
  WeaponDps = true, RangedDps = true, WeaponSpeed = true, WandDps = true,
}

-- A7(d) Phase 0: melee stat-stick words zeroed ONLY for Hunter (prof.ranged)
-- on melee weapon slots (16/17). RangedDps and WandDps stay REFUSED.
local STAT_STICK_WEAPON_WORDS = {
  WeaponDps = true,
  WeaponSpeed = true,
}

-- A7(d) Phase 3 + Phase 4: slot-18 ranged stat-stick words (thrown, bow, gun,
-- crossbow) zeroed for Warrior (arms/fury), Rogue (all 3 specs), and melee
-- Survival Hunter profiles. WandDps stays REFUSED.
local RANGED_STAT_STICK_WORDS = { WeaponDps = true, RangedDps = true, WeaponSpeed = true }
local RANGED_STAT_STICK_PROFILES = {
  arms = true, fury = true,
  rogue_assassination = true, rogue_combat = true, rogue_subtlety = true,
  hunter_survival = true,
}

-- A7(d) Phase 1B: Holy/Spell Power words used by prepareScorer weapon and
-- cross-config modes for Retribution Paladin (feeds SoR + JoR SP terms).
-- HolyPower itself is priced for Retribution across all slots via wordPricedFor.
local RET_SP_WORDS = {
  SpellPower = true,
  HolyPower = true,
  SpellDamage = true,
}

-- UNMEASURED — a word the physical model has NO term for and cannot call a
-- declared zero. Under `mode.unmeasured == true` the model ignores the word
-- and the authority NAMES it on the verdict line (guardrail 2: no silent
-- judging); it never blocks a pair. A CLOSED 44-word list — every KNOWN
-- non-weapon word the model does not price generically — so the weapon family
-- (P.WEAPON_WORDS), the six generic priced words and any word not listed here
-- stay REFUSED (fail-closed, A7(d)). Precedence: PRICED > UNMEASURED > REFUSED.
-- The profile-conditional priced words (Expertise for the 8 melee
-- profiles, RangedAttackPower for the 3 hunters, FeralAttackPower for
-- feral_cat, Intellect for marksmanship via Careful Aim and for
-- enhancement via Mental Dexterity, SpellPower/SpellDamage for
-- enhancement via Mental Quickness) are IN this list:
-- priced only for the profile the model has a
-- term for, unmeasured-named on the others (F6). Stamina and Armor (today's
-- silent survival words), SpellPower, SpellDamage, Healing and ExpertiseRating
-- (today refused) move into the named class.
-- Canonical order below is also the print order of the authority's tail.
-- BonusArmor sits in this list as unmeasured on DPS (Physical): Bonus Armor
-- is priced on survivability (Tank, 1:1 as Armor — mechanically identical
-- in mitigation), unmeasured on DPS (Physical), zero on threat (Threat).
-- One stat, three axes, no conversion invented: no approved source
-- publishes a Bonus Armor rate (Warrior dossier gap G-01; owner's ruling,
-- Dec 22, 2026).
P.UNMEASURED_ORDER = {
  "Intellect", "Spirit", "Stamina", "Armor",
  "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "Parry",
  "HP5", "MP5", "Expertise", "ExpertiseRating", "WeaponSkill", "SpellPenetration",
  "Healing", "SpellDamage", "SpellPower",
  "HolyPower", "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "RangedAttackPower", "FeralAttackPower",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance", "ShadowResistance", "ArcaneResistance",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting", "Alchemy",
  "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
}
P.UNMEASURED = {}
local UNMEASURED_INDEX = {}
for i, w in ipairs(P.UNMEASURED_ORDER) do
  P.UNMEASURED[w] = true
  UNMEASURED_INDEX[w] = i
end

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function effectiveOhPenalty(prof, physOrSpec)
  local base = (type(prof) == "table" and num(prof.ohPenalty)) and prof.ohPenalty or P.DW_OH_PENALTY
  local isWarrior = (type(prof) == "table" and (prof.weaponProfile == "fury" or prof.weaponProfile == "arms"))
    or (type(physOrSpec) == "table" and physOrSpec.class == "WARRIOR")
  if isWarrior and type(physOrSpec) == "table" and num(physOrSpec.dwSpecRank) then
    local r = math.floor(physOrSpec.dwSpecRank)
    if r < 0 then r = 0 elseif r > 5 then r = 5 end
    return P.DW_OH_PENALTY * (1 + 0.05 * r)
  end
  if type(prof) == "table" and prof.weaponProfile == "hunter_survival"
    and type(physOrSpec) == "table" and num(physOrSpec.predatorsEdgeRank) then
    local r = math.floor(physOrSpec.predatorsEdgeRank)
    if r < 0 then r = 0 elseif r > 5 then r = 5 end
    return P.DW_OH_PENALTY * (1 + 0.10 * r)
  end
  -- B5-08: Rogue DW Spec (Forever: 2 ranks, +25/+50% OH damage:
  -- 0.50 -> rank 1 0.625, rank 2 0.75). Separate field rogueDwSpecRank.
  if type(prof) == "table" and type(prof.weaponProfile) == "string"
    and prof.weaponProfile:sub(1, 6) == "rogue_"
    and type(physOrSpec) == "table" and num(physOrSpec.rogueDwSpecRank) then
    local r = math.floor(physOrSpec.rogueDwSpecRank)
    if r < 0 then r = 0 elseif r > 2 then r = 2 end
    return P.DW_OH_PENALTY * (1 + 0.25 * r)
  end
  return base
end

local function effectiveCritMult(prof, physOrSpec)
  local base = (type(prof) == "table" and num(prof.critMult)) and prof.critMult or 2.0
  local isWarrior = (type(prof) == "table" and (prof.weaponProfile == "fury" or prof.weaponProfile == "arms"))
    or (type(physOrSpec) == "table" and physOrSpec.class == "WARRIOR")
  if isWarrior and type(physOrSpec) == "table" and num(physOrSpec.impaleRank) then
    local r = math.floor(physOrSpec.impaleRank)
    if r < 0 then r = 0 elseif r > 2 then r = 2 end
    return 2.0 + 0.10 * r
  end
  if type(prof) == "table" and type(physOrSpec) == "table" then
    if prof.weaponProfile == "hunter" and prof.ranged == true and num(physOrSpec.mortalShotsRank) then
      local r = math.floor(physOrSpec.mortalShotsRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      return 2.0 + 0.06 * r
    end
    if prof.weaponProfile == "hunter_survival" and num(physOrSpec.predatorsEdgeRank) then
      local r = math.floor(physOrSpec.predatorsEdgeRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      return 2.0 + 0.06 * r
    end
    -- B5-09: Rogue Lethality (Forever: 2 ranks, +10/+20% builder crit damage).
    -- Pack modelling choice: critMult(r) = baked - builderShare * 0.10 * (2 - r),
    -- where builderShare = 1 - whiteShare - poisonShare (Assassination 0.30,
    -- Combat 0.32, Subtlety 0.48). At r = 2 nothing moves from baked critMult.
    if type(prof.weaponProfile) == "string" and prof.weaponProfile:sub(1, 6) == "rogue_"
      and num(physOrSpec.lethalityRank) then
      local r = math.floor(physOrSpec.lethalityRank)
      if r < 0 then r = 0 elseif r > 2 then r = 2 end
      local builderShare = 1 - (prof.whiteShare or 0) - (prof.poisonShare or 0)
      return base - builderShare * 0.10 * (2 - r)
    end
  end
  return base
end

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

-- Combat read (S4-01): delegates to the pack's one fail-closed helper,
-- pkg.InCombat (Core.lua). The local body below answers only when Core.lua
-- never loaded (a bare spec harness); it keeps the same fail-closed
-- polarity -- a throwing read counts as combat.
local function inCombat()
  if type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

local function resolveProfile(spec)
  if type(spec) ~= "table" or type(spec.class) ~= "string" then return nil, nil end
  local byClass = P.SPEC_PROFILES[spec.class]
  if type(byClass) ~= "table" then return nil, nil end
  local key = spec.weightsKey
  if type(key) ~= "string" then
    local V = rawget(_G, "Verdict")
    if type(V) == "table" and type(V.weightsKeyFor) == "function" then
      local ok, wk = pcall(V.weightsKeyFor, spec)
      if ok and type(wk) == "string" then key = wk end
    end
  end
  if type(key) ~= "string" then return nil, nil end
  if spec.class == "HUNTER" and key == "survival" and spec.survivalStance == "ranged" then
    return HUNTER_SURVIVAL_RANGED, key
  end
  return byClass[key], key
end

--- True when this model owns the given spec (physical DPS, not tank/caster/healer).
function P.applies(spec)
  local prof = resolveProfile(spec)
  return prof ~= nil
end

--- The physical profile this spec resolves to (S3 design D1/D8): the model's own
--- profile resolution. Returns `profile, weightsKey` (both nil for a spec that
--- is not one of the 11 physical DPS profiles).
function P.profileFor(spec)
  local prof, key = resolveProfile(spec)
  if prof == nil then return nil, nil end
  return prof, key
end

-- ── Out-of-combat live physical totals reader ─────────────────────────────
P._cachedPhysical = nil

--- Declared level-tier ammo DPS fallback (Forever 1.60.1).
function P.ammoDpsForLevel(level)
  local lvl = num(level) and level or 60
  local best = P.AMMO_DPS_BY_LEVEL[1].dps
  for _, tier in ipairs(P.AMMO_DPS_BY_LEVEL) do
    if lvl >= tier.minLevel then
      best = tier.dps
    end
  end
  return best
end

--- Declared Aimed Shot flat damage bonus by level (Forever 1.60.1).
function P.aimedShotFlat(level)
  local lvl = num(level) and level or 60
  if lvl < 20 then return 0 end
  local best = 0
  for _, rank in ipairs(P.AIMED_SHOT_RANKS) do
    if lvl >= rank.learn then
      best = rank.flat
    end
  end
  return best
end

--- Enhancement baseline spell DPS by level (declared sketch, ENH_SPELL_BASE).
function P.enhSpellBase(level)
  local lvl = num(level) and level or 60
  if lvl < 4 then return 0 end
  local best = 0
  for _, tier in ipairs(P.ENH_SPELL_BASE) do
    if lvl >= tier.learn then
      best = tier.dps
    end
  end
  return best
end

--- Seal of Righteousness per-swing base damage by level (R7 owner-measured).
function P.sorBase(level)
  local lvl = num(level) and level or 60
  local best = P.SOR_RANKS[1].mean
  for _, rank in ipairs(P.SOR_RANKS) do
    if lvl >= rank.learn then
      best = rank.mean
    end
  end
  return best
end

--- Judgement of Righteousness base damage by level (unlocks L10; R7 owner-measured).
function P.jorBase(level)
  local lvl = num(level) and level or 60
  if lvl < 10 then return 0 end
  local best = 0
  for _, rank in ipairs(P.JOR_RANKS) do
    if lvl >= rank.learn then
      best = rank.mean
    end
  end
  return best
end

--- Holy Strike (Holy part) declared rank base by level (unlocks L6; base60 93,
--- the Threat.lua sheet's declared shape: base = base60 * level / 60).
function P.holyStrikeBase(level)
  local lvl = num(level) and level or 60
  if lvl < 6 then return 0 end
  return P.RET_HS_BASE60 * (lvl / 60)
end

--- True when this profile carries a spell-power component the model prices:
--- enhancement (declared spellK sketch) or ret (SoR + JoR + Holy Strike).
local function hasSpellComponent(prof)
  return type(prof) == "table" and (type(prof.spellK) == "number" or prof.retSpell == true)
end

local function extractAmmoDpsFromText(txt)
  if type(txt) ~= "string" then return nil end
  local clean = txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "")
  local cap = clean:lower():match("adds%s+([%d%.]+)%s+damage per second")
  if cap then
    local dps = tonumber(cap)
    if num(dps) and dps > 0 then return dps end
  end
  return nil
end

local function scanAmmoTooltipInfo(info)
  if safeIsSecret(info) then return nil, true end
  if type(info) ~= "table" then return nil, false end
  if safeIsSecret(info.lines) then return nil, true end
  if type(info.lines) ~= "table" then return nil, false end
  for _, line in ipairs(info.lines) do
    if safeIsSecret(line) then return nil, true end
    if type(line) == "string" then
      local d = extractAmmoDpsFromText(line)
      if d ~= nil then return d, false end
    elseif type(line) == "table" then
      if safeIsSecret(line.leftText) or safeIsSecret(line.rightText) then
        return nil, true
      end
      local d = extractAmmoDpsFromText(line.leftText) or extractAmmoDpsFromText(line.rightText)
      if d ~= nil then return d, false end
    end
  end
  return nil, false
end

--- Read equipped slot-0 ammo DPS out of combat (pcall + issecretvalue screened).
--- Returns `ammoDps, ammoFromTier, secret`.
function P.ReadAmmoDps(level)
  if inCombat() then
    return P.ammoDpsForLevel(level), true, false
  end
  local link = nil
  local linkFn = rawget(_G, "GetInventoryItemLink")
  if type(linkFn) == "function" then
    local ok, res = pcall(linkFn, "player", 0)
    if ok then
      if safeIsSecret(res) then
        return nil, false, true
      end
      if type(res) == "string" and res ~= "" then
        link = res
      end
    end
  end
  if type(link) == "string" and link ~= "" then
    local cti = rawget(_G, "C_TooltipInfo")
    if type(cti) == "table" then
      if type(cti.GetHyperlink) == "function" then
        local ok, info = pcall(cti.GetHyperlink, link, nil, nil, true)
        if ok then
          local dps, isSec = scanAmmoTooltipInfo(info)
          if isSec then return nil, false, true end
          if dps ~= nil then return dps, false, false end
        end
      end
      if type(cti.GetInventoryItem) == "function" then
        local ok, info = pcall(cti.GetInventoryItem, "player", 0)
        if ok then
          local dps, isSec = scanAmmoTooltipInfo(info)
          if isSec then return nil, false, true end
          if dps ~= nil then return dps, false, false end
        end
      end
    end
  end
  return P.ammoDpsForLevel(level), true, false
end

--- Read live physical character totals out of combat (pcall + issecretvalue).
--- Returns `{ attackPower, weaponDps, crit, hit, expertise, haste, level, ... }` or nil.
function P.ReadTotals(spec)
  if inCombat() then return P._cachedPhysical end
  local prof = resolveProfile(spec)
  local isRanged = type(prof) == "table" and prof.ranged == true

  local secret = false
  local function cleanNum(v)
    if safeIsSecret(v) then secret = true; return nil end
    if num(v) then return v end
    return nil
  end

  local level = nil
  local lvlFn = rawget(_G, "UnitLevel")
  if type(lvlFn) == "function" then
    local okL, l = pcall(lvlFn, "player")
    if okL then level = cleanNum(l) end
  end

  local ap = nil
  local apFn = rawget(_G, isRanged and "UnitRangedAttackPower" or "UnitAttackPower")
  if type(apFn) == "function" then
    local ok, base, pos, neg = pcall(apFn, "player")
    if ok then
      local b, p, n = cleanNum(base), cleanNum(pos), cleanNum(neg)
      if b ~= nil then ap = b + (p or 0) + (n or 0) end
    end
  end

  local crit = nil
  local critFn = rawget(_G, isRanged and "GetRangedCritChance" or "GetCritChance")
  if type(critFn) == "function" then
    local ok, c = pcall(critFn)
    if ok then crit = cleanNum(c) end
  end

  local weaponDps = nil
  local weaponSpeed = nil
  local ohWeaponDps = nil
  local ohWeaponSpeed = nil
  local mhIsDagger = nil
  local ammoDps, ammoFromTier = nil, nil
  if isRanged then
    local aDps, aFromTier, aSecret = P.ReadAmmoDps(level or 60)
    if aSecret then
      secret = true
    else
      ammoDps = aDps
      ammoFromTier = aFromTier
    end
    local dmgFn = rawget(_G, "UnitRangedDamage")
    if type(dmgFn) == "function" then
      local ok, speed, minD, maxD = pcall(dmgFn, "player")
      if ok then
        local sp, lo, hi = cleanNum(speed), cleanNum(minD), cleanNum(maxD)
        if sp ~= nil and sp > 0 then
          weaponSpeed = sp
          if lo ~= nil and hi ~= nil and (lo + hi) > 0 then
            local totalDps = ((lo + hi) / 2) / sp
            local sub = (ap ~= nil and (ap / 14) or 0) + (ammoDps or 0)
            local baseOnly = totalDps - sub
            if baseOnly > 1 then
              weaponDps = baseOnly
            end
          end
        end
      end
    end
  else
    local dmgFn = rawget(_G, "UnitDamage")
    local spdFn = rawget(_G, "UnitAttackSpeed")
    local offSp = nil
    if type(spdFn) == "function" then
      local okS, mainSpeed, offSpeed = pcall(spdFn, "player")
      if okS then
        local sp = cleanNum(mainSpeed)
        if sp ~= nil and sp > 0 then weaponSpeed = sp end
        local osp = cleanNum(offSpeed)
        if osp ~= nil and osp > 0 then offSp = osp end
      end
    end
    if type(dmgFn) == "function" and weaponSpeed ~= nil then
      local okD, minD, maxD, minOffD, maxOffD = pcall(dmgFn, "player")
      if okD then
        local lo, hi = cleanNum(minD), cleanNum(maxD)
        if lo ~= nil and hi ~= nil and (lo + hi) > 0 then
          -- UnitDamage includes AP contribution; subtract AP/14 floor safely
          local totalDps = ((lo + hi) / 2) / weaponSpeed
          local baseOnly = (ap ~= nil) and (totalDps - (ap / 14)) or totalDps
          if baseOnly > 1 then
            weaponDps = baseOnly
          end
        end
        local loOff, hiOff = cleanNum(minOffD), cleanNum(maxOffD)
        if offSp ~= nil and offSp > 0 and loOff ~= nil and hiOff ~= nil and (loOff + hiOff) > 0 then
          local ohPen = effectiveOhPenalty(prof, spec)
          local ohRawTotal = (((loOff + hiOff) / 2) / offSp) / ohPen
          local ohBase = (ap ~= nil) and (ohRawTotal - (ap / 14)) or ohRawTotal
          if ohBase > 1 then
            ohWeaponDps = ohBase
            ohWeaponSpeed = offSp
          end
        end
      end
    end
    local linkFn = rawget(_G, "GetInventoryItemLink")
    if type(linkFn) == "function" then
      local okL, link = pcall(linkFn, "player", 16)
      if okL then
        if safeIsSecret(link) then
          secret = true
        elseif type(link) == "string" then
          local CItem = rawget(_G, "C_Item")
          local infoFn = (type(CItem) == "table" and type(CItem.GetItemInfoInstant) == "function")
            and CItem.GetItemInfoInstant
            or rawget(_G, "GetItemInfoInstant")
          if type(infoFn) == "function" then
            local okI, _, _, _, _, _, classID, subClassID = pcall(infoFn, link)
            if okI then
              if safeIsSecret(classID) or safeIsSecret(subClassID) then
                secret = true
              elseif classID == 2 and subClassID == 15 then
                mhIsDagger = true
              elseif num(classID) and num(subClassID) then
                mhIsDagger = false
              end
            end
          end
        end
      end
    end
  end

  local hit, spellHit, expertise = 0, 0, 0
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then
    -- Through cleanNum, like every other read in this function
    -- (audit F10): these two used num() alone, so a secret hit or
    -- expertise value passed as a healthy number and was cached in
    -- the snapshot while its screened siblings refused the read.
    if type(V.playerHitPercent) == "function" then
      local okH, h = pcall(V.playerHitPercent, isRanged and "ranged" or "melee")
      if okH then local hv = cleanNum(h); if hv ~= nil then hit = hv end end
      local okSH, sh = pcall(V.playerHitPercent, "spell")
      if okSH then local shv = cleanNum(sh); if shv ~= nil then spellHit = shv end end
    end
    if type(V.playerExpertisePercent) == "function" then
      local okE, e = pcall(V.playerExpertisePercent)
      if okE then local ev = cleanNum(e); if ev ~= nil then expertise = ev end end
    end
  end

  -- Haste: the client's own haste percentage (Skyborne's +2% and gear haste
  -- both live here). This used to be hardcoded 0, so every haste item priced
  -- as worthless. Direct percent readers first, then the combat-rating bonus.
  local haste = 0
  local hasteFn = isRanged and rawget(_G, "GetRangedHaste") or rawget(_G, "GetMeleeHaste")
  if type(hasteFn) == "function" then
    local okH, h = pcall(hasteFn)
    if okH then
      local hv = cleanNum(h)
      if hv ~= nil and hv >= 0 then haste = hv end
    end
  end
  if haste == 0 then
    local ratingFn = rawget(_G, "GetCombatRatingBonus")
    if type(ratingFn) == "function" then
      local names = isRanged and { "CR_HASTE_RANGED", "CR_HASTE" } or { "CR_HASTE_MELEE", "CR_HASTE" }
      for _, name in ipairs(names) do
        local idx = rawget(_G, name)
        if idx ~= nil then
          local okB, hb = pcall(ratingFn, idx)
          if okB then
            local hv = cleanNum(hb)
            if hv ~= nil and hv > 0 then haste = hv break end
          end
        end
      end
    end
  end

  local spellPower, spellCrit = nil, nil
  if type(prof) == "table" and prof.weaponProfile == "ret" then
    local spFn = rawget(_G, "GetSpellBonusDamage")
    if type(spFn) == "function" then
      local okSP, spVal = pcall(spFn, 2) -- 2 = Holy school
      if okSP then spellPower = cleanNum(spVal) end
    end
    local scFn = rawget(_G, "GetSpellCritChance")
    if type(scFn) == "function" then
      local okSC, scVal = pcall(scFn, 2) -- 2 = Holy school
      if okSC then spellCrit = cleanNum(scVal) end
    end
  elseif type(prof) == "table" and prof.weaponProfile == "enhancement" then
    -- Enhancement spell component (Dec 22, 2026): the totals spell power is
    -- the denominator's baseline, so it must be captured or every spell
    -- margin inflates. Nature (4) is the primary school (shocks, Lightning);
    -- generic spell power reads identically in every school.
    local spFn = rawget(_G, "GetSpellBonusDamage")
    if type(spFn) == "function" then
      local okSP, spVal = pcall(spFn, 4) -- 4 = Nature school
      if okSP then spellPower = cleanNum(spVal) end
    end
    local scFn = rawget(_G, "GetSpellCritChance")
    if type(scFn) == "function" then
      local okSC, scVal = pcall(scFn, 4) -- 4 = Nature school
      if okSC then spellCrit = cleanNum(scVal) end
    end
  elseif type(prof) == "table" and num(prof.poisonShare) and prof.poisonShare > 0 then
    -- Rogue poison channel crits on item/spell crit (Nature school), no Agi-crit.
    local scFn = rawget(_G, "GetSpellCritChance")
    if type(scFn) == "function" then
      local okSC, scVal = pcall(scFn, 4) -- 4 = Nature school
      if okSC then spellCrit = cleanNum(scVal) end
    end
  end

  if secret then return nil end
  if not num(ap) or not num(crit) or not num(weaponDps) or weaponDps <= 0 then
    return nil
  end
  local snap = {
    attackPower = ap,
    weaponDps = weaponDps,
    weaponSpeed = weaponSpeed,
    ohWeaponDps = ohWeaponDps,
    ohWeaponSpeed = ohWeaponSpeed,
    mhIsDagger = mhIsDagger,
    ammoDps = ammoDps,
    ammoFromTier = ammoFromTier,
    crit = crit,
    hit = hit,
    spellHit = spellHit,
    expertise = expertise,
    haste = haste,
    level = level,
    spellPower = spellPower,
    spellCrit = spellCrit,
  }
  P._cachedPhysical = snap
  return snap
end

-- ── Refusal ladder (fail-closed) ──────────────────────────────────────────
local function resolvePhysicalTotals(spec, totals)
  if type(totals) ~= "table" then return nil, "no totals: the model needs the character's own numbers", "no_totals" end
  if totals.secret == true then return nil, "totals are secret: the client would not hand them over", "secret_totals" end
  local phys = type(totals.physical) == "table" and totals.physical or nil
  if phys == nil then
    phys = P.ReadTotals(spec)
  end
  if type(phys) ~= "table" then
    return nil, "physical totals are incomplete: attackPower, weaponDps and crit are required", "incomplete_totals"
  end
  if not num(phys.attackPower) or phys.attackPower < 0 then
    return nil, "physical totals are incomplete: attackPower is not a number", "incomplete_totals"
  end
  if not num(phys.weaponDps) or phys.weaponDps <= 0 then
    return nil, "physical totals are incomplete: weaponDps is not positive", "incomplete_totals"
  end
  if not num(phys.crit) or phys.crit < 0 then
    return nil, "physical totals are incomplete: crit is not a number", "incomplete_totals"
  end
  return phys, nil, nil
end

-- Role-gated words (M9, Dec 14 2026). A stat this model cannot price for
-- THIS profile has to refuse the pair (moves_unpriced) rather than price it
-- at 0 and hand back a bogus SIDEGRADE:
--   * RangedAttackPower / RangedDps — judge() ignores them unless the profile
--     is ranged, so a melee pair priced them at 0.
--   * Expertise — ranged attacks cannot be dodged or parried, so
--     computeOutput() skips dExpPct for a hunter and priced it at 0.
--   * FeralAttackPower — the cat's own attack power (DRUID.feral_cat).
--   * Intellect — priced ONLY for a profile carrying apPerInt (marksmanship
--     via Careful Aim, enhancement via Mental Dexterity) or spPerInt (ret via
--     Champion of the Light, enhancement via Mental Quickness); every other
--     profile leaves it unmeasured/refused as before.
--   * SpellPower / SpellDamage — priced ONLY for a profile carrying a spell
--     component (enhancement's spellK, ret's retSpell: SoR + JoR + Holy Strike
--     -- Dec 24, 2026, the armour-pair fix); every other profile leaves them
--     unmeasured/refused as before.
--   * HolyPower — priced for Ret profiles (prof.retSpell == true).
local function wordPricedFor(word, prof)
  if PRICED_WORDS[word] then return true end
  if type(prof) ~= "table" then return false end
  if word == "FeralAttackPower" then return prof.feral == true end
  if word == "Intellect" then
    return type(prof.apPerInt) == "number" or type(prof.spPerInt) == "number"
  end
  if word == "SpellPower" or word == "SpellDamage" then
    return type(prof.spellK) == "number" or prof.retSpell == true
  end
  if word == "HolyPower" then return prof.retSpell == true end
  if type(prof.spellSchools) == "table" and prof.spellSchools[word] then return true end
  if word == "RangedAttackPower" or word == "RangedDps" then return prof.ranged == true end
  if word == "Expertise" then return prof.ranged ~= true end
  return false
end

-- Canonical print order for the ignored list: P.UNMEASURED_ORDER; an unlisted
-- word sorts last (nothing reaches here with an unlisted word under the flag).
local function unmeasuredLess(a, b)
  local ia, ib = UNMEASURED_INDEX[a], UNMEASURED_INDEX[b]
  if ia == nil and ib == nil then return a < b end
  if ia == nil then return false end
  if ib == nil then return true end
  return ia < ib
end

local function isPricedWeaponMode(prof, mode)
  return type(mode) == "table" and type(prof) == "table"
    and mode.modeledWeapon == true and prof.weapon1A == true
    and mode.statStick ~= true
    and mode.thrownStatStick ~= true
    and mode.rangedStatStick ~= true
end

local function isRetWeaponMode(prof, mode)
  if type(mode) ~= "table" or type(prof) ~= "table" then return false end
  if prof.retSpell ~= true and prof.weaponProfile ~= "ret" then return false end
  if mode.crossConfig == true then return true end
  return isPricedWeaponMode(prof, mode) and mode.weaponSlot ~= "oh"
end

--- S3: the mode-aware priced test — single source of truth shared by
--- wordClass, buildCandDelta, and prepareScorer. Under `mode.crossConfig`
--- weapon DPS/speed (and Ret SP words) are priced; under `mode.unmeasured`
--- (or `mode.modeledWeapon`) weapon words are priced only for modeled Phase 1A
--- weapon profiles; the 4-arg path keeps wordPricedFor byte-for-byte.
local function wordPricedForMode(word, prof, mode)
  if type(mode) == "table" and mode.crossConfig == true then
    if word == "WeaponDps" or word == "WeaponSpeed" then return true end
    if isRetWeaponMode(prof, mode) and RET_SP_WORDS[word] then return true end
  end
  if type(mode) == "table" and (mode.unmeasured == true or mode.modeledWeapon == true) then
    if P.WEAPON_WORDS[word] then
      if mode.thrownStatStick == true or mode.rangedStatStick == true then
        return false
      end
      if isPricedWeaponMode(prof, mode) then
        if mode.weaponSlot == "oh" then
          if prof.canDW == true then
            return word == "WeaponDps" or word == "WeaponSpeed"
          end
          return false
        end
        if prof.feral == true then
          return word == "WeaponDps"
        elseif prof.ranged == true then
          return word == "WeaponDps" or word == "RangedDps" or word == "WeaponSpeed"
        else
          return word == "WeaponDps" or word == "WeaponSpeed"
        end
      end
      return false
    end
    if isRetWeaponMode(prof, mode) and RET_SP_WORDS[word] then
      return true
    end
  end
  return wordPricedFor(word, prof)
end

--- The class of one moved word (S3 design §5.1): "priced" for the 6 generic
--- words and the profile's own conditional word (Expertise for the 8 melee
--- profiles, RangedAttackPower for the 3 hunters, FeralAttackPower for
--- feral_cat, Intellect for marksmanship), "unmeasured" for the closed 44-word list ONLY under
--- `mode.unmeasured == true`, "refused" for the 5 weapon words, an unknown word
--- and anything that is not a string. Precedence PRICED > UNMEASURED > REFUSED.
function P.wordClass(word, prof, mode)
  if type(word) ~= "string" or type(prof) ~= "table" then return "refused" end
  if wordPricedForMode(word, prof, mode) then return "priced" end
  if type(mode) == "table" and mode.unmeasured == true then
    if mode.statStick == true and prof.ranged == true and STAT_STICK_WEAPON_WORDS[word] then
      return "zero"
    end
    if (mode.thrownStatStick == true or mode.rangedStatStick == true)
      and RANGED_STAT_STICK_PROFILES[prof.weaponProfile]
      and RANGED_STAT_STICK_WORDS[word] then
      return "zero"
    end
    if mode.modeledWeapon == true and prof.weapon1A == true and prof.feral == true
      and mode.weaponSlot ~= "oh" and word == "WeaponSpeed" then
      return "zero"
    end
    if P.UNMEASURED[word] then
      return "unmeasured"
    end
  end
  return "refused"
end

local function checkPair(cand, eq, prof, mode)
  local unmeasuredOn = type(mode) == "table" and mode.unmeasured == true
  local moved, pricedMove, statStickZeroMove, unpriced = false, false, false, nil
  local ignored, seenIgnored = {}, {}
  local seen = {}
  for _, side in ipairs({ cand, eq }) do
    for word in pairs(side) do
      if type(word) == "string" and not seen[word] then
        seen[word] = true
        local cv = num(cand[word]) and cand[word] or 0
        local ev = num(eq[word]) and eq[word] or 0
        if cv ~= ev then
          moved = true
          if unmeasuredOn then
            -- S3 authority mode: three classes, profile-aware. Unmeasured words
            -- are ignored by the margin and NAMED on the verdict line (guardrail
            -- 2); Hunter melee stat-stick weapon words resolve as zero; other
            -- weapon words or unknown words refuse (moves_unpriced).
            local cls = P.wordClass(word, prof, mode)
            if cls == "priced" then
              pricedMove = true
            elseif cls == "zero" then
              statStickZeroMove = true
            elseif cls == "unmeasured" then
              if not seenIgnored[word] then
                seenIgnored[word] = true
                ignored[#ignored + 1] = word
              end
            else
              unpriced = unpriced or word
            end
          elseif wordPricedFor(word, prof) then
            -- Priced for THIS profile, or refused (M9): the shipped 4-arg path.
            pricedMove = true
          elseif not SURVIVAL_WORDS[word] then
            unpriced = unpriced or word
          end
        end
      end
    end
  end
  if not moved then return "the pair moves nothing: there is no trade to arbitrate", "moves_nothing" end
  if unpriced ~= nil then
    return "the pair moves " .. unpriced .. ", which the physical model does not price", "moves_unpriced"
  end
  if not unmeasuredOn then
    if not pricedMove then return "the pair moves no physical DPS stat", "not_physical_pair" end
    return nil, nil
  end
  -- S5 D3's rule, carried over: a pair that moves ONLY unmeasured words (or
  -- declared-zero Hunter stat-stick weapon words in Phase 0) still answers.
  if not pricedMove and #ignored == 0 and not statStickZeroMove then
    return "the pair moves no physical DPS stat", "not_physical_pair"
  end
  if #ignored > 1 then table.sort(ignored, unmeasuredLess) end
  return nil, nil, ignored
end

-- ── Core finite-difference output M(T) ────────────────────────────────────
local function delta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

-- fInst — KEEP (option A of the SS cast-cadence card §6). The table is the
-- blend weight on the instant-strike channel priced at
-- P.INSTANT_STRIKE_RATE × the main-hand's per-swing damage; it is NOT a share
-- of output. The instant channel moved from the worn weapon's swing rate to the
-- constant cast cadence (sEq × rate of its old level), so the weight now
-- multiplies a smaller channel: at 1.8 s with fInst 0.35 the channel is 0.45×
-- its old level (an implied ~19.5% of baseDps if the channel were 0.45× white).
-- Re-deriving fInst' = fInst / (sNorm × rate) was rejected: it pushes the rogue
-- weight to 0.82, multiplies the rogue band ×6.5, and needs a speed to divide
-- by — reintroducing the speed dependence this change removes. No table
-- values move.
local function meleeInstantShare(prof, level)
  local wp = type(prof) == "table" and prof.weaponProfile or nil
  local lvl = num(level) and level or 60
  if wp == "arms" then
    if lvl >= 40 then return 0.50 end
    if lvl >= 36 then return 0.35 end
    if lvl >= 12 then return 0.15 end
    return 0.0
  elseif wp == "fury" then
    if lvl >= 36 then return 0.25 end
    return 0.0
  elseif wp == "rogue_assassination" then
    return 0.40
  elseif wp == "rogue_combat" then
    return 0.35
  elseif wp == "rogue_subtlety" then
    return 0.45
  elseif wp == "hunter_survival" then
    return 0.35
  elseif wp == "enhancement" then
    if lvl >= 40 then return 0.25 end
    return 0.0
  elseif wp == "ret" then
    if lvl >= 40 then return 0.25 end
    if lvl >= 6 then return 0.20 end
    return 0.0
  end
  return 0.0
end

local EMPTY_STATS = {}
local ZERO_DELTA = {
  dAP = 0, dAgi = 0, dHitPct = 0, dCritPct = 0, dExpPct = 0, dHastePct = 0,
  dWeaponDps = 0, dWeaponSpeed = 0, dOhWeaponDps = 0, dOhWeaponSpeed = 0,
  dSpellEff = 0, dIntAP = 0, dIntRaw = 0, dIntSpell = 0,
  dNaturePower = 0, dFirePower = 0,
}

local function isValidWeaponCfg(cfg)
  if type(cfg) ~= "table" then return false end
  if not num(cfg.mhDps) or cfg.mhDps <= 0 or not num(cfg.mhSpeed) or cfg.mhSpeed <= 0 then
    return false
  end
  if cfg.hasOH then
    if not num(cfg.ohDps) or cfg.ohDps <= 0 or not num(cfg.ohSpeed) or cfg.ohSpeed <= 0 then
      return false
    end
  end
  return true
end

local function computeOutput(phys, prof, ctx, d, p, weaponCtx, isBase)
  if isBase == nil then isBase = (d == ZERO_DELTA) end
  p = p or {}
  local apWeight = p.apWeight or 1.0
  local baseCritMult = effectiveCritMult(prof, phys)
  local critMult = p.critMult or baseCritMult
  local ohPen = effectiveOhPenalty(prof, phys)
  local hasteWeight = p.hasteWeight or 0.75
  local whiteShare = prof.whiteShare * (p.whiteShareScale or 1.0)
  if whiteShare < 0 then whiteShare = 0 elseif whiteShare > 1 then whiteShare = 1 end

  local level = num(phys.level) and phys.level or 60
  -- Per-character instant-strike rate resolved in resolvePhysicalSetup
  -- (spec.efficientStrikesRank / spec.ssEnergyCost); the baked fallback
  -- P.INSTANT_STRIKE_RATE when no input arrived. Perturbations scale it
  -- through p.instantCadenceScale at each site below.
  local baseInstRate = (type(phys.instantStrikeRate) == "number" and phys.instantStrikeRate > 0)
    and phys.instantStrikeRate or P.INSTANT_STRIKE_RATE
  -- Agility -> physical crit: a TruthLayer-measured slope (phys.agiCritSlope,
  -- set by resolvePhysicalSetup from totals.truth) replaces the declared
  -- per-level law; uncalibrated, the law is byte-identical to before.
  local critScale = p.agiCritScale or 1.0
  local agiCritSlope
  if num(phys.agiCritSlope) and phys.agiCritSlope > 0 then
    agiCritSlope = phys.agiCritSlope * critScale
  else
    local agiPerCrit = prof.agiPerCrit60 * (level / 60)
    if agiPerCrit < 1 then agiPerCrit = 1 end
    agiCritSlope = (1 / agiPerCrit) * critScale
  end

  local ap = phys.attackPower + d.dAP + (d.dIntAP or 0) * (p.apIntScale or 1)
  if ap < 0 then ap = 0 end
  local isCrossConfig = type(weaponCtx) == "table" and weaponCtx.crossConfig == true
  local isOhSlot = type(weaponCtx) == "table" and weaponCtx.slot == "oh"
  local wdps = phys.weaponDps + d.dWeaponDps
  if not isCrossConfig and not isOhSlot and wdps <= 0 then return nil end

  local isRogueHaste = (prof.hasteScope == "white_and_poison")
  local activeDW = (prof.dualWield == true)
  local ohWhiteFrac = nil
  local baseDps
  local meleeWhiteRaw, meleeInstRaw = nil, nil
  local poisonRefBase = nil
  local petRefBase = nil
  -- The swing speed the Ret spell component's Seal of Righteousness term
  -- divides by: the candidate weapon's speed on the weapon branches, the worn
  -- weapon's speed on an armour pair (see RET_ARMOR_SWING_SPEED when absent).
  local retSpeed = nil
  if isCrossConfig then
    local cfg = (type(d) == "table" and type(d.weaponCfg) == "table") and d.weaponCfg or weaponCtx.baseCfg
    if not isValidWeaponCfg(cfg) then return nil end
    activeDW = (cfg.activeDW == true)
    local dWhiteMh = cfg.mhDps + (ap / 14) * apWeight
    local dWhiteOh = cfg.hasOH and (ohPen * (cfg.ohDps + (ap / 14) * apWeight)) or 0
    if cfg.hasOH and (dWhiteMh + dWhiteOh) > 0 then
      ohWhiteFrac = dWhiteOh / (dWhiteMh + dWhiteOh)
    else
      ohWhiteFrac = 0
    end
    local fInst = meleeInstantShare(prof, level) * (p.instantShareScale or 1.0)
    if fInst < 0 then fInst = 0 elseif fInst > 1 then fInst = 1 end
    local meleeBaseDps
    if fInst <= 0 then
      meleeBaseDps = dWhiteMh + dWhiteOh
      meleeWhiteRaw = meleeBaseDps
      meleeInstRaw = 0
    else
      local sNorm = cfg.is2H and 3.3 or (cfg.isDagger and 1.7 or 2.4)
      if not cfg.is2H then
        if p.unnormalizedAP == true then
          sNorm = cfg.mhSpeed
        elseif p.normSpeedScale then
          sNorm = sNorm * p.normSpeedScale
        end
      end
      local instRate = baseInstRate * (p.instantCadenceScale or 1.0)
      local dInstMh = (cfg.mhDps * cfg.mhSpeed + (ap / 14) * sNorm * apWeight) * instRate
      meleeWhiteRaw = (1 - fInst) * (dWhiteMh + dWhiteOh)
      meleeInstRaw = fInst * dInstMh
      meleeBaseDps = meleeWhiteRaw + meleeInstRaw
    end
    local bcfg = weaponCtx.baseCfg
    if isValidWeaponCfg(bcfg) then
      local bWhite = (bcfg.mhDps + (ap / 14) * apWeight)
        + (bcfg.hasOH and (ohPen * (bcfg.ohDps + (ap / 14) * apWeight)) or 0)
      if fInst <= 0 then
        poisonRefBase = bWhite
      else
        local bNorm = bcfg.is2H and 3.3 or (bcfg.isDagger and 1.7 or 2.4)
        local instRate = baseInstRate * (p.instantCadenceScale or 1.0)
        local bInst = (bcfg.mhDps * bcfg.mhSpeed + (ap / 14) * bNorm * apWeight) * instRate
        poisonRefBase = (1 - fInst) * bWhite + fInst * bInst
      end
    end
    retSpeed = cfg.mhSpeed
    baseDps = meleeBaseDps
  elseif isOhSlot then
    local mhDps = weaponCtx.mhDps
    local mhSpeed = weaponCtx.mhSpeed
    if not num(mhDps) or mhDps <= 0 or not num(mhSpeed) or mhSpeed <= 0 then return nil end
    if not num(weaponCtx.ohDps) or not num(weaponCtx.ohSpeed) then return nil end
    local ohDps = weaponCtx.ohDps + (d.dOhWeaponDps or 0)
    local ohSpeed = weaponCtx.ohSpeed + (d.dOhWeaponSpeed or 0)
    if not num(ohDps) or ohDps <= 0 or not num(ohSpeed) or ohSpeed <= 0 then return nil end
    activeDW = true
    local dWhiteMh = mhDps + (ap / 14) * apWeight
    local dWhiteOh = ohPen * (ohDps + (ap / 14) * apWeight)
    if (dWhiteMh + dWhiteOh) > 0 then
      ohWhiteFrac = dWhiteOh / (dWhiteMh + dWhiteOh)
    end
    local fInst = meleeInstantShare(prof, level) * (p.instantShareScale or 1.0)
    if fInst < 0 then fInst = 0 elseif fInst > 1 then fInst = 1 end
    local sNorm = weaponCtx.mhNormSpeed or 2.4
    local instRate = baseInstRate * (p.instantCadenceScale or 1.0)
    local dInstMh = (mhDps * mhSpeed + (ap / 14) * sNorm * apWeight) * instRate
    meleeWhiteRaw = (1 - fInst) * (dWhiteMh + dWhiteOh)
    meleeInstRaw = fInst * dInstMh
    local bWhiteOh = ohPen * (weaponCtx.ohDps + (ap / 14) * apWeight)
    poisonRefBase = (1 - fInst) * (dWhiteMh + bWhiteOh) + fInst * dInstMh
    retSpeed = mhSpeed
    baseDps = meleeWhiteRaw + meleeInstRaw
  elseif weaponCtx == nil or prof.feral == true then
    retSpeed = (num(phys.weaponSpeed) and phys.weaponSpeed > 0) and phys.weaponSpeed or P.RET_ARMOR_SWING_SPEED
    baseDps = wdps + (ap / 14) * apWeight
    if isRogueHaste then
      meleeWhiteRaw = whiteShare * baseDps
      meleeInstRaw = (1 - whiteShare) * baseDps
    else
      meleeWhiteRaw = baseDps
      meleeInstRaw = 0
    end
    poisonRefBase = phys.weaponDps + (ap / 14) * apWeight
    petRefBase = phys.weaponDps + (phys.attackPower / 14) * apWeight
  elseif prof.ranged == true then
    local sBase = weaponCtx.baseSpeed
    if not num(sBase) or sBase <= 0 then return nil end
    local sActual = sBase + (d.dWeaponSpeed or 0)
    if not num(sActual) or sActual <= 0 then return nil end
    local ammoDps = (weaponCtx.ammoDps or P.ammoDpsForLevel(level)) * (p.ammoScale or 1.0)
    local dAuto = wdps + ammoDps + (ap / 14) * apWeight
    local rateScale = p.instantRateScale or 1.0
    local rAimed = (level >= 20) and ((1 / 9) * rateScale) or 0
    local rMulti = (level >= 18) and ((1 / 10) * rateScale) or 0
    local hitAimed = (level >= 20) and ((wdps + ammoDps) * sActual + (ap / 14) * 2.8 * apWeight + P.aimedShotFlat(level)) or 0
    local hitMulti = (level >= 18) and ((wdps + ammoDps) * sActual + (ap / 14) * 2.8 * apWeight) or 0
    baseDps = dAuto + rAimed * hitAimed + rMulti * hitMulti
    local eqAuto = phys.weaponDps + ammoDps + (phys.attackPower / 14) * apWeight
    local eqAimed = (level >= 20) and ((phys.weaponDps + ammoDps) * sBase + (phys.attackPower / 14) * 2.8 * apWeight + P.aimedShotFlat(level)) or 0
    local eqMulti = (level >= 18) and ((phys.weaponDps + ammoDps) * sBase + (phys.attackPower / 14) * 2.8 * apWeight) or 0
    petRefBase = eqAuto + rAimed * eqAimed + rMulti * eqMulti
  else
    local sBase = weaponCtx.baseSpeed
    if not num(sBase) or sBase <= 0 then return nil end
    local sActual = sBase + (d.dWeaponSpeed or 0)
    if not num(sActual) or sActual <= 0 then return nil end
    local fInst = meleeInstantShare(prof, level) * (p.instantShareScale or 1.0)
    if fInst < 0 then fInst = 0 elseif fInst > 1 then fInst = 1 end
    local dWhite = wdps + (ap / 14) * apWeight
    local meleeBaseDps
    if fInst <= 0 then
      meleeBaseDps = dWhite
      meleeWhiteRaw = dWhite
      meleeInstRaw = 0
    else
      local eqNorm = weaponCtx.eqNormSpeed or (weaponCtx.is2H and 3.3 or (weaponCtx.isDagger and 1.7 or 2.4))
      local candNorm = weaponCtx.candNormSpeed or eqNorm
      local sNorm = isBase and eqNorm or candNorm
      if p.unnormalizedAP == true then
        sNorm = sActual
      elseif p.normSpeedScale then
        sNorm = sNorm * p.normSpeedScale
      end
      local instRate = baseInstRate * (p.instantCadenceScale or 1.0)
      local dInst = (wdps * sActual + (ap / 14) * sNorm * apWeight) * instRate
      meleeWhiteRaw = (1 - fInst) * dWhite
      meleeInstRaw = fInst * dInst
      meleeBaseDps = meleeWhiteRaw + meleeInstRaw
    end
    local bWhite = phys.weaponDps + (ap / 14) * apWeight
    if fInst <= 0 then
      poisonRefBase = bWhite
    else
      local eqNorm = weaponCtx.eqNormSpeed or (weaponCtx.is2H and 3.3 or (weaponCtx.isDagger and 1.7 or 2.4))
      local instRate = baseInstRate * (p.instantCadenceScale or 1.0)
      local bInst = (phys.weaponDps * sBase + (ap / 14) * eqNorm * apWeight) * instRate
      poisonRefBase = (1 - fInst) * bWhite + fInst * bInst
    end
    retSpeed = sActual
    baseDps = meleeBaseDps
  end
  local meleeDps = baseDps
  if meleeWhiteRaw == nil then meleeWhiteRaw = meleeDps; meleeInstRaw = 0 end

  -- Rogue poison channel (C1-1): splits (1 - pShare) melee + pShare poison.
  -- Poison scales with AP and auto-attack haste (mHasteWhite), uses spell hit
  -- (no melee dodge pExp), and crits at 1.50x on item/spell crit ONLY (no Agi crit).
  local pShare = 0
  if num(prof.poisonShare) and prof.poisonShare > 0 then
    pShare = (p.poisonShare ~= nil) and p.poisonShare or prof.poisonShare
    if pShare < 0 then pShare = 0 elseif pShare > 0.9 then pShare = 0.9 end
  end
  local poisonRawDps = 0
  if pShare > 0 then
    poisonRawDps = (poisonRefBase or meleeDps) * pShare
    meleeDps = meleeDps * (1 - pShare)
    meleeWhiteRaw = meleeWhiteRaw * (1 - pShare)
    meleeInstRaw = meleeInstRaw * (1 - pShare)
  end

  -- BM Hunter pet-damage share band (C1-3 / B3-15): suppressed when Lone Wolf
  -- or noPet is active. Weapon DPS/speed scale ONLY (1 - petShare).
  local effPetShare = 0
  if not phys.noPet and num(prof.petShare) and prof.petShare > 0 then
    effPetShare = (p.petShare ~= nil) and p.petShare or prof.petShare
    if effPetShare < 0 then effPetShare = 0 elseif effPetShare > 0.9 then effPetShare = 0.9 end
  end
  local petRawDps = 0
  if effPetShare > 0 then
    local dApTotal = ap - phys.attackPower
    petRawDps = effPetShare * (petRefBase or meleeDps) + (dApTotal * (prof.petApScale or 0.22)) / 14
    if petRawDps < 0 then petRawDps = 0 end
    meleeDps = meleeDps * (1 - effPetShare)
    meleeWhiteRaw = meleeWhiteRaw * (1 - effPetShare)
    meleeInstRaw = meleeInstRaw * (1 - effPetShare)
  elseif phys.loneWolfActive == true then
    meleeDps = meleeDps * (1 + P.LONE_WOLF_BONUS)
    meleeWhiteRaw = meleeWhiteRaw * (1 + P.LONE_WOLF_BONUS)
    meleeInstRaw = meleeInstRaw * (1 + P.LONE_WOLF_BONUS)
  end
  local sealDps, judgementDps, holystrikeDps, spellDps = 0, 0, 0, 0
  -- Hybrid spell channel (Ret SoR + JoR + Holy Strike; Enhancement spell
  -- sketch; extensible for future poison channel). Routed through pSpellHit
  -- and mSpellCrit only -- exempt from melee Expertise/dodge, Agi-crit, and
  -- melee Haste.
  if prof.retSpell == true then
    local spEff = (num(phys.spellPower) and phys.spellPower or 0) + (d.dSpellEff or 0)
    -- Champion of the Light's Intellect leg is perturbable (cotlScale 0 = 0/5).
    if (d.dIntSpell or 0) ~= 0 then
      spEff = spEff - d.dIntSpell + d.dIntSpell * (p.cotlScale or 1.0)
    end
    if spEff < 0 then spEff = 0 end
    local speed = retSpeed
    if not num(speed) or speed <= 0 then speed = P.RET_ARMOR_SWING_SPEED end
    local rankScale = p.sorBaseScale or 1.0
    local spScale = p.sorSpScale or 1.0
    sealDps = (P.sorBase(level) * rankScale
      + spEff * P.SOR_SP_MEAN * spScale) / speed
    if level >= 10 then
      judgementDps = (1 / P.JOR_CD) * (p.jorRateScale or 1.0)
        * (P.jorBase(level) * rankScale + spEff * P.JOR_SP_COEF * spScale)
    end
    if level >= 6 then
      holystrikeDps = P.RET_HS_RATE * (p.hsRateScale or 1.0)
        * (P.holyStrikeBase(level) * rankScale + spEff * P.RET_HS_SP_COEF * spScale)
    end
  end
  if type(prof.spellK) == "number" then
    local dSchoolSP = 0
    if type(prof.spellSchools) == "table" then
      local shift = p.schoolShift or 0
      local wNat = (num(prof.spellSchools.NaturePower) and prof.spellSchools.NaturePower or 0) + shift
      local wFire = (num(prof.spellSchools.FirePower) and prof.spellSchools.FirePower or 0) - shift
      if wNat < 0.05 then wNat = 0.05 elseif wNat > 1.0 then wNat = 1.0 end
      if wFire < 0.05 then wFire = 0.05 elseif wFire > 1.0 then wFire = 1.0 end
      dSchoolSP = (d.dNaturePower or 0) * wNat + (d.dFirePower or 0) * wFire
    end
    local spEff = (num(phys.spellPower) and phys.spellPower or 0)
      + (d.dSpellEff or 0) - (d.dIntSpell or 0) + (d.dIntSpell or 0) * (p.spIntScale or 1.0)
      + dSchoolSP
    if spEff < 0 then spEff = 0 end
    local mwScale = 1.0
    if phys.mwExplicit == true and num(phys.maelstromWeaponRank) and phys.maelstromWeaponRank < 5 then
      local r = math.floor(phys.maelstromWeaponRank)
      if r < 0 then r = 0 end
      local perStack = P.MAELSTROM_LB_DMG_PER_STACK[r] or 0
      mwScale = (1 + 5 * perStack) / (1 + 5 * 0.15)
    end
    spellDps = P.enhSpellBase(level) * mwScale * (p.enhBaseScale or 1.0)
      + spEff * prof.spellK * (p.spKScale or 1.0)
  end
  local spellRawDps = sealDps + judgementDps + holystrikeDps + spellDps
  baseDps = meleeDps + spellRawDps + poisonRawDps + petRawDps
  if baseDps <= 0 then return nil end

  -- Silent D-5 hit offsets (never deducted from effPhys.hit / spellHit / playerHitPercent).
  local tfHitOffset = num(phys.tfHitOffset) and phys.tfHitOffset or 0
  local mwSpellHitOffset = num(phys.mwSpellHitOffset) and phys.mwSpellHitOffset or 0

  -- Melee channel multipliers.
  local hitPct = (num(phys.hit) and phys.hit or 0) + d.dHitPct + tfHitOffset
  if hitPct < 0 then hitPct = 0 end
  local yellowMiss = ctx.yellowMiss - hitPct
  if yellowMiss < 0 then yellowMiss = 0 end
  local pYellowHit = 1 - (yellowMiss / 100)

  local whiteMissBase = activeDW and (ctx.yellowMiss + ctx.dwPenalty) or ctx.yellowMiss
  local whiteMiss = whiteMissBase - hitPct
  if whiteMiss < 0 then whiteMiss = 0 end
  local pWhiteHit = 1 - (whiteMiss / 100)

  local pHit
  local ohHitBonus = num(phys.ohHitBonus) and phys.ohHitBonus or 0
  if activeDW and ohHitBonus > 0 then
    local ohFrac = ohWhiteFrac
    if ohFrac == nil then
      ohFrac = ohPen / (1 + ohPen)
    end
    if ohFrac > 0 then
      local ohWhiteMiss = whiteMissBase - (hitPct + ohHitBonus)
      if ohWhiteMiss < 0 then ohWhiteMiss = 0 end
      local pOhHit = 1 - (ohWhiteMiss / 100)
      local pWhiteEff = (1 - ohFrac) * pWhiteHit + ohFrac * pOhHit
      pHit = (1 - whiteShare) * pYellowHit + whiteShare * pWhiteEff
    else
      pHit = (1 - whiteShare) * pYellowHit + whiteShare * pWhiteHit
    end
  else
    pHit = (1 - whiteShare) * pYellowHit + whiteShare * pWhiteHit
  end
  if pHit <= 0 then return nil end

  local pExp = 1.0
  local dodgePct = 0
  if not prof.ranged then
    local expPct = (num(phys.expertise) and phys.expertise or 0) + d.dExpPct
    if expPct < 0 then expPct = 0 end
    local dodge = ctx.dodge - expPct
    if dodge < 0 then dodge = 0 end
    dodgePct = dodge
    pExp = 1 - (dodge / 100)
  end
  if pExp <= 0 then return nil end

  -- Hybrid spell channel multipliers (spell hit + spell crit 1.50x; no pExp,
  -- no Agi-crit, no melee Haste).
  local spellBaseMiss = num(ctx.spellMiss) and ctx.spellMiss
    or (ctx.key and P.SPELL_BASE_MISS[ctx.key]) or P.SPELL_BASE_MISS.leveling
  local effSpellHit = num(phys.spellHit) and phys.spellHit or 0
  local spellHitPct = effSpellHit + d.dHitPct + mwSpellHitOffset + tfHitOffset
  if spellHitPct < 0 then spellHitPct = 0 end
  local spellMiss = spellBaseMiss - spellHitPct
  if spellMiss < 0 then spellMiss = 0 end
  local pSpellHit = 1 - (spellMiss / 100)
  if pSpellHit < 0 then pSpellHit = 0 end

  local baseSpellCrit = num(phys.spellCrit) and phys.spellCrit or 0
  local spellCritFromInt = 0
  if (d.dInt or d.dIntRaw or 0) ~= 0 and num(prof.intPerCrit60) and prof.intPerCrit60 > 0 then
    local intPerCrit = prof.intPerCrit60 * (level / 60)
    if intPerCrit < 1 then intPerCrit = 1 end
    spellCritFromInt = (d.dInt or d.dIntRaw) / intPerCrit
  end
  local effSpellCritPct = baseSpellCrit + spellCritFromInt + d.dCritPct
  if effSpellCritPct < 0 then effSpellCritPct = 0 end
  if effSpellCritPct > 100 then effSpellCritPct = 100 end
  local mSpellCrit = 1 + (effSpellCritPct / 100) * (1.50 - 1)

  -- Elemental Devastation (Enhancement): +3/6/9% melee crit weighted by
  -- spell-crit uptime when live-read > 0.
  local edBonus = 0
  local edRank = num(phys.elementalDevastationRank) and phys.elementalDevastationRank or 0
  if edRank > 0 then
    edBonus = (3 * edRank) * (effSpellCritPct / 100)
  end

  local critPct = phys.crit + d.dCritPct
    + d.dAgi * agiCritSlope
    + edBonus
  if critPct < 0 then critPct = 0 end
  if critPct > 100 then critPct = 100 end
  -- WHITE-SWING CRIT CAP: a dual-wielder's white swings glance, and glancing
  -- blows cannot crit, so the white share stops gaining at
  -- 100 - whiteMiss - dodge - glancing. Only the yellow share keeps paying
  -- above that ceiling, which is why crit stacked past it is worth far less to
  -- a Fury warrior or a rogue than to a two-hander.
  local effCritPct = critPct
  local whiteCritCap = nil
  if activeDW then
    whiteCritCap = 100 - whiteMiss - dodgePct - (ctx.glancing or 40.0)
    if whiteCritCap < 0 then whiteCritCap = 0 end
    effCritPct = (1 - whiteShare) * critPct + whiteShare * math.min(critPct, whiteCritCap)
  end
  local mCrit = 1 + (effCritPct / 100) * (critMult - 1)
  if mCrit <= 0 then return nil end

  local hastePct = (num(phys.haste) and phys.haste or 0) + d.dHastePct
  if hastePct < 0 then hastePct = 0 end
  local mHaste, mHasteWhite
  if isRogueHaste then
    local rogueHasteEff = p.hasteWeight or 1.0
    mHasteWhite = 1 + (hastePct / 100) * rogueHasteEff
    if mHasteWhite <= 0 then return nil end
    mHaste = (meleeDps > 0) and ((meleeWhiteRaw * mHasteWhite + meleeInstRaw) / meleeDps) or mHasteWhite
  else
    mHaste = 1 + (hastePct / 100) * hasteWeight
    if mHaste <= 0 then return nil end
    mHasteWhite = mHaste
  end

  local meleeOut
  if isRogueHaste then
    meleeOut = (meleeWhiteRaw * mHasteWhite + meleeInstRaw) * pHit * pExp * mCrit
  else
    local meleeMult = pHit * pExp * mCrit * mHaste
    meleeOut = meleeDps * meleeMult
  end
  local spellMult = pSpellHit * mSpellCrit
  local hybridSpellOut = spellRawDps * spellMult

  local poisonOut = 0
  local mPoisonCrit = 1.0
  if poisonRawDps > 0 then
    local poisonCritPct = baseSpellCrit + d.dCritPct
    if poisonCritPct < 0 then poisonCritPct = 0 elseif poisonCritPct > 100 then poisonCritPct = 100 end
    mPoisonCrit = 1 + (poisonCritPct / 100) * (1.50 - 1)
    poisonOut = poisonRawDps * pSpellHit * mPoisonCrit * mHasteWhite
  end

  local petOut = petRawDps * pYellowHit

  local M = meleeOut + hybridSpellOut + poisonOut + petOut
  if not num(M) or M <= 0 then return nil end
  return M, {
    baseDps = baseDps, totalDps = M,
    meleeDps = meleeOut, hybridSpellDps = hybridSpellOut,
    poisonDps = poisonOut, petDps = petOut,
    pHit = pHit, pExp = pExp, mCrit = mCrit, mHaste = mHaste,
    mHasteWhite = mHasteWhite,
    pSpellHit = pSpellHit, mSpellCrit = mSpellCrit, mPoisonCrit = mPoisonCrit,
    yellowMiss = yellowMiss, dodgePct = dodgePct, whiteCritCap = whiteCritCap,
    -- Effective DPS parts of M (margin breakdown): melee (white + instants),
    -- ret seal / judgement / holy strike, enhancement spell, rogue poison, BM pet.
    terms = {
      melee = meleeOut,
      seal = sealDps * spellMult,
      judgement = judgementDps * spellMult,
      holystrike = holystrikeDps * spellMult,
      spell = spellDps * spellMult,
      poison = poisonOut,
      pet = petOut,
    },
  }
end

local function perturbations(phys, d, prof, weaponCtx)
  local pt = P.PERTURB
  local baseCritMult = effectiveCritMult(prof, phys)
  local out = {
    { name = "AP share +20%",        p = { apWeight = 1 + pt.apWeight } },
    { name = "AP share -20%",        p = { apWeight = 1 - pt.apWeight } },
    { name = "crit multiplier high", p = { critMult = baseCritMult + pt.critMultDelta } },
    { name = "crit multiplier low",  p = { critMult = math.max(1.50, baseCritMult - pt.critMultDelta) } },
    { name = "white share +20%",     p = { whiteShareScale = 1 + pt.whiteShare } },
    { name = "white share -20%",     p = { whiteShareScale = 1 - pt.whiteShare } },
  }
  if d.dHastePct ~= 0 then
    if type(prof) == "table" and prof.hasteScope == "white_and_poison" then
      out[#out + 1] = { name = "haste scaling +20%", p = { hasteWeight = 1.00 } }
      out[#out + 1] = { name = "haste scaling -20%", p = { hasteWeight = 0.80 } }
    else
      out[#out + 1] = { name = "haste scaling +20%", p = { hasteWeight = 0.75 * (1 + pt.hasteWeight) } }
      out[#out + 1] = { name = "haste scaling -20%", p = { hasteWeight = 0.75 * (1 - pt.hasteWeight) } }
    end
  end
  if type(prof) == "table" and num(prof.poisonShare) and prof.poisonShare > 0 then
    out[#out + 1] = { name = "poison share +20%", p = { poisonShare = prof.poisonShare * 1.20 } }
    out[#out + 1] = { name = "poison share -20%", p = { poisonShare = prof.poisonShare * 0.80 } }
  end
  if type(prof) == "table" and num(prof.petShare) and prof.petShare > 0 and not phys.noPet then
    local psDelta = num(prof.petShareDelta) and prof.petShareDelta or 0.10
    out[#out + 1] = { name = "BM pet share high", p = { petShare = prof.petShare + psDelta } }
    out[#out + 1] = { name = "BM pet share low",  p = { petShare = math.max(0, prof.petShare - psDelta) } }
  end
  -- Enhancement spellK is a declared sketch constant, not a measurement:
  -- perturb it +/-20% (owner-ruled Dec 22, 2026) whenever the spell
  -- component can move this pair -- a spell delta, school-word delta, or a
  -- totals spellPower the denominator carries. Not gated on weaponCtx:
  -- armor pairs are this component's main surface.
  if type(prof) == "table" and type(prof.spellK) == "number"
    and ((d.dSpellEff or 0) ~= 0 or (d.dNaturePower or 0) ~= 0 or (d.dFirePower or 0) ~= 0
      or (num(phys.spellPower) and phys.spellPower > 0)) then
    out[#out + 1] = { name = "enhancement spell K +20%", p = { spKScale = 1.20 } }
    out[#out + 1] = { name = "enhancement spell K -20%", p = { spKScale = 0.80 } }
  end
  if type(prof) == "table" and type(prof.spellSchools) == "table"
    and ((d.dNaturePower or 0) ~= 0 or (d.dFirePower or 0) ~= 0) then
    out[#out + 1] = { name = "Enhancement school share +15%", p = { schoolShift = 0.15 } }
    out[#out + 1] = { name = "Enhancement school share -15%", p = { schoolShift = -0.15 } }
  end
  -- Retribution spell component (see RET_HS_SP_COEF): the measured SP
  -- coefficients ride one +/-25% leg (SoR 0.0765-0.12 is +/-22% around the
  -- mean, JoR 0.42 measured, Holy Strike 0.19-0.23 is +21%); the rank bases
  -- ride the +/-15% leg; Judgement and Holy Strike cadences are declared
  -- rotation sketches and get their own +/-25% legs; Champion of the Light's
  -- baked 5/5 is carried as its 0/5 alternative (cotlScale 0) on any pair that
  -- moves Intellect. Fires whenever the component can move the pair -- armour
  -- pairs included (its main surface, not gated on weaponCtx).
  if type(prof) == "table" and prof.retSpell == true
    and ((d.dSpellEff or 0) ~= 0 or (num(phys.spellPower) and phys.spellPower > 0)) then
    out[#out + 1] = { name = "Ret spell rank base +15%", p = { sorBaseScale = 1.15 } }
    out[#out + 1] = { name = "Ret spell rank base -15%", p = { sorBaseScale = 0.85 } }
    out[#out + 1] = { name = "Ret spell SP coefficient +25%", p = { sorSpScale = 1.25 } }
    out[#out + 1] = { name = "Ret spell SP coefficient -25%", p = { sorSpScale = 0.75 } }
    if (num(phys.level) and phys.level or 60) >= 10 then
      out[#out + 1] = { name = "Judgement cadence +25%", p = { jorRateScale = 1.25 } }
      out[#out + 1] = { name = "Judgement cadence -25%", p = { jorRateScale = 0.75 } }
    end
    if (num(phys.level) and phys.level or 60) >= 6 then
      out[#out + 1] = { name = "Holy Strike cadence +25% (declared sketch)", p = { hsRateScale = 1.25 } }
      out[#out + 1] = { name = "Holy Strike cadence -25% (declared sketch)", p = { hsRateScale = 0.75 } }
    end
  end
  -- Champion of the Light's baked 5/5 (or its TruthLayer-measured replacement)
  -- fires whenever a Ret pair moves Intellect, even if net dSpellEff cancels
  -- to 0 and baseline phys.spellPower is 0.
  if type(prof) == "table" and prof.retSpell == true and (d.dIntRaw or 0) ~= 0 then
    if prof.spPerIntMeasured then
      local meas = pt.measured or 0.02
      out[#out + 1] = { name = "Int->SP measured residual +2%", p = { cotlScale = 1 + meas } }
      out[#out + 1] = { name = "Int->SP measured residual -2%", p = { cotlScale = 1 - meas } }
    else
      out[#out + 1] = { name = "Champion of the Light 5/5 -> 0/5", p = { cotlScale = 0 } }
    end
  end
  -- A TruthLayer-measured Intellect conversion replaces its declared talent
  -- constant, so the declared rank alternative is replaced by a +/-2% residual
  -- floor on the measured value (same precedent as the measured Int->Crit leg).
  if type(prof) == "table" and (d.dIntRaw or 0) ~= 0 then
    local meas = pt.measured or 0.02
    if prof.spPerIntMeasured and prof.retSpell ~= true then
      out[#out + 1] = { name = "Int->SP measured residual +2%", p = { spIntScale = 1 + meas } }
      out[#out + 1] = { name = "Int->SP measured residual -2%", p = { spIntScale = 1 - meas } }
    end
    if prof.apPerIntMeasured then
      out[#out + 1] = { name = "Int->AP measured residual +2%", p = { apIntScale = 1 + meas } }
      out[#out + 1] = { name = "Int->AP measured residual -2%", p = { apIntScale = 1 - meas } }
    end
  end
  local level = num(phys.level) and phys.level or 60
  if d.dAgi ~= 0 and num(phys.agiCritSlope) and phys.agiCritSlope > 0 then
    local meas = pt.measured or 0.02
    out[#out + 1] = { name = "Agi->Crit measured residual +2%", p = { agiCritScale = 1 + meas } }
    out[#out + 1] = { name = "Agi->Crit measured residual -2%", p = { agiCritScale = 1 - meas } }
  elseif d.dAgi ~= 0 and level ~= 60 then
    out[#out + 1] = { name = "Agi->Crit level extrapolation +30%", p = { agiCritScale = 1 + pt.levelScale } }
    out[#out + 1] = { name = "Agi->Crit level extrapolation -30%", p = { agiCritScale = 1 - pt.levelScale } }
  end
  if weaponCtx ~= nil and type(prof) == "table" then
    -- Constant instant-strike cadence is itself a declared baseline (passive
    -- Energy regen ÷ SS cost only: Relentless Strikes, Shank, Adrenaline Rush
    -- and pooling are ignored). A build with those talents casts faster, so the
    -- baseline reads the instant channel low on such a build; perturb the
    -- cadence ±25% on every melee instant channel (cross-config, main-hand
    -- speed swap, off-hand alike) and never present the baseline as measured.
    if not prof.feral and meleeInstantShare(prof, level) > 0 then
      out[#out + 1] = { name = "instant strike cadence +25% (energy-return talents ignored)", p = { instantCadenceScale = 1 + pt.instantCadence } }
      out[#out + 1] = { name = "instant strike cadence -25% (energy-return talents ignored)", p = { instantCadenceScale = 1 - pt.instantCadence } }
    end
    if weaponCtx.crossConfig == true then
      local cfg = (type(d) == "table" and type(d.weaponCfg) == "table") and d.weaponCfg or weaponCtx.baseCfg
      local baseCfg = weaponCtx.baseCfg
      local hasBothCfgs = type(cfg) == "table" and type(baseCfg) == "table"
      if not prof.feral and hasBothCfgs and (cfg.mhSpeed ~= baseCfg.mhSpeed or cfg.is2H ~= baseCfg.is2H) then
        if meleeInstantShare(prof, level) > 0 then
          out[#out + 1] = { name = "instant strike share +25%", p = { instantShareScale = 1.25 } }
          out[#out + 1] = { name = "instant strike share -25%", p = { instantShareScale = 0.75 } }
          if not (cfg.is2H and baseCfg.is2H) then
            out[#out + 1] = { name = "AP normalization speed +15%", p = { normSpeedScale = 1.15 } }
            out[#out + 1] = { name = "AP normalization speed -15%", p = { normSpeedScale = 0.85 } }
            out[#out + 1] = { name = "unnormalized AP on instants", p = { unnormalizedAP = true } }
          end
        end
      end
    elseif weaponCtx.slot ~= "oh" then
      if prof.ranged == true then
        if weaponCtx.ammoFromTier == true and ((d.dWeaponDps or 0) ~= 0 or (d.dWeaponSpeed or 0) ~= 0 or (d.dAP or 0) ~= 0) then
          out[#out + 1] = { name = "ammo DPS +30%", p = { ammoScale = 1.30 } }
          out[#out + 1] = { name = "ammo DPS -30%", p = { ammoScale = 0.70 } }
        end
        if (d.dWeaponSpeed or 0) ~= 0 and level >= 18 then
          out[#out + 1] = { name = "instant shot cadence +25%", p = { instantRateScale = 1.25 } }
          out[#out + 1] = { name = "instant shot cadence -25%", p = { instantRateScale = 0.75 } }
        end
      elseif not prof.feral and (d.dWeaponSpeed or 0) ~= 0 then
        if meleeInstantShare(prof, level) > 0 then
          out[#out + 1] = { name = "instant strike share +25%", p = { instantShareScale = 1.25 } }
          out[#out + 1] = { name = "instant strike share -25%", p = { instantShareScale = 0.75 } }
          if not weaponCtx.is2H then
            out[#out + 1] = { name = "AP normalization speed +15%", p = { normSpeedScale = 1.15 } }
            out[#out + 1] = { name = "AP normalization speed -15%", p = { normSpeedScale = 0.85 } }
            out[#out + 1] = { name = "unnormalized AP on instants", p = { unnormalizedAP = true } }
          end
        end
      end
    end
  end
  return out
end

local function evaluateContext(phys, prof, ctx, candD, zeroD, weaponCtx)
  local c0, cp = computeOutput(phys, prof, ctx, candD, nil, weaponCtx, false)
  local e0, ep = computeOutput(phys, prof, ctx, zeroD, nil, weaponCtx, true)
  if c0 == nil or e0 == nil then return nil end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil end

  local band, worst = 0, nil
  for _, item in ipairs(perturbations(phys, candD, prof, weaponCtx)) do
    local c = computeOutput(phys, prof, ctx, candD, item.p, weaponCtx, false)
    local e = computeOutput(phys, prof, ctx, zeroD, item.p, weaponCtx, true)
    if c ~= nil and e ~= nil then
      local spread = math.abs((c - e) / e - margin)
      if spread > band then band, worst = spread, item.name end
    end
  end

  local decisive = math.abs(margin) > band and math.abs(margin) > P.FLOOR
  local state = "SIDEGRADE"
  if decisive then
    state = (margin > 0) and "UPGRADE" or "NOT_UPGRADE"
  end
  -- Margin breakdown: each baseDps part's move as a share of the equipped
  -- baseDps, plus the multiplicative legs (hit / expertise / crit / haste) as
  -- their ratio move. Sum of the terms is the baseDps move; the legs multiply.
  -- `terms.spell` is the profile's whole spell component (ret: seal +
  -- judgement + holystrike; enhancement: the ENH_SPELL_BASE/spellK component),
  -- with the ret parts also listed on their own.
  local breakdown = nil
  local denom = (num(ep.totalDps) and ep.totalDps > 0) and ep.totalDps or ep.baseDps
  if type(cp.terms) == "table" and type(ep.terms) == "table" and num(denom) and denom > 0 then
    local terms = {}
    for _, key in ipairs({ "melee", "seal", "judgement", "holystrike", "spell", "poison", "pet" }) do
      local c = num(cp.terms[key]) and cp.terms[key] or 0
      local e = num(ep.terms[key]) and ep.terms[key] or 0
      terms[key] = (c - e) / denom
    end
    terms.spell = (terms.spell or 0) + (terms.seal or 0) + (terms.judgement or 0) + (terms.holystrike or 0)
    breakdown = {
      terms = terms,
      multipliers = {
        hit = (cp.pHit / ep.pHit) - 1,
        expertise = (cp.pExp / ep.pExp) - 1,
        crit = (cp.mCrit / ep.mCrit) - 1,
        haste = (cp.mHaste / ep.mHaste) - 1,
      },
    }
  end
  return {
    context = ctx.key, margin = margin, band = band, bandSource = worst,
    state = state, decisive = decisive,
    cp = cp, ep = ep, breakdown = breakdown,
  }
end

local function drivingTerm(cp, ep)
  -- N-07: baseDps carries both melee and the hybrid spell channel (Ret
  -- seal/judgement/holystrike; Enhancement spell). Label the axis by whichever
  -- component moved more so pure spell-power or Intellect swaps report
  -- "spell power" instead of "attack power". Text only — margins unchanged.
  local baseLabel = "attack power"
  if type(cp.terms) == "table" and type(ep.terms) == "table" then
    local cMelee = num(cp.terms.melee) and cp.terms.melee or 0
    local eMelee = num(ep.terms.melee) and ep.terms.melee or 0
    local cSpell = (num(cp.terms.spell) and cp.terms.spell or 0)
      + (num(cp.terms.seal) and cp.terms.seal or 0)
      + (num(cp.terms.judgement) and cp.terms.judgement or 0)
      + (num(cp.terms.holystrike) and cp.terms.holystrike or 0)
    local eSpell = (num(ep.terms.spell) and ep.terms.spell or 0)
      + (num(ep.terms.seal) and ep.terms.seal or 0)
      + (num(ep.terms.judgement) and ep.terms.judgement or 0)
      + (num(ep.terms.holystrike) and ep.terms.holystrike or 0)
    if math.abs(cSpell - eSpell) > math.abs(cMelee - eMelee) then
      baseLabel = "spell power"
    end
  end
  local axes = {
    { baseLabel,   math.abs(math.log(cp.baseDps / ep.baseDps)) },
    { "hit",       math.abs(math.log(cp.pHit / ep.pHit)) },
    { "expertise", math.abs(math.log(cp.pExp / ep.pExp)) },
    { "crit",      math.abs(math.log(cp.mCrit / ep.mCrit)) },
    { "haste",     math.abs(math.log(cp.mHaste / ep.mHaste)) },
  }
  local bestName, bestVal = baseLabel, -1
  for _, a in ipairs(axes) do
    if a[2] > bestVal then bestName, bestVal = a[1], a[2] end
  end
  return bestName
end

local function formatReason(verdict, ctx, driving, flip)
  local label = ctx.label .. " physical DPS"
  local flipNote = ""
  if type(flip) == "table" then
    local fword = (flip.state == "UPGRADE") and "an upgrade" or "not an upgrade"
    flipNote = " It reads as " .. fword .. " for "
      .. P.CONTEXTS[flip.context].label:lower() .. " physical DPS."
  end
  if verdict.state == "SIDEGRADE" then
    return label .. ": under the band either way — pick the one you like." .. flipNote
  end
  local pct = string.format("%+.1f%%", verdict.margin * 100)
  if verdict.state == "UPGRADE" then
    return label .. ": an upgrade (" .. pct .. ", driven by " .. driving .. ")." .. flipNote
  end
  return label .. ": not an upgrade (" .. pct .. ", driven by " .. driving .. ")." .. flipNote
end

local CONDITIONAL_PRICED_WORDS = {
  "FeralAttackPower", "RangedAttackPower", "RangedDps", "Expertise",
  "Intellect", "SpellPower", "SpellDamage", "HolyPower",
  "NaturePower", "FirePower",
}

local function buildCandDelta(cand, eq, prof, mode)
  local dStr = delta(cand, eq, "Strength")
  -- B5-17 (B5-C1): %-stat multiplier (Lightning Reflexes agiMult) applied to
  -- raw item-stat deltas exactly once here; sheet totals stay untouched.
  local agiMult = (type(prof.agiMult) == "number" and prof.agiMult > 0) and prof.agiMult or 1.0
  local dAgi = delta(cand, eq, "Agility") * agiMult
  local dAPDirect = delta(cand, eq, "AttackPower")
  if prof.ranged then
    dAPDirect = dAPDirect + delta(cand, eq, "RangedAttackPower")
  end
  -- A cat's FeralAttackPower is attack power for the model's purposes: it
  -- folds into the same /14 AP->DPS term as a plain AttackPower line.
  if prof.feral == true then
    dAPDirect = dAPDirect + delta(cand, eq, "FeralAttackPower")
  end
  -- Careful Aim / Mental Dexterity: on a profile carrying apPerInt
  -- (marksmanship, enhancement), an Intellect move is an attack-power move
  -- at that rate and folds into dAP the same way. Profiles without apPerInt
  -- never reach here with a priced Intellect word (wordPricedFor gates it),
  -- so their dAP is unchanged.
  -- B5-16 (B5-C1): %-stat multiplier (Ancestral Knowledge intMult) applied
  -- once to raw Intellect deltas on every path (TruthLayer slopes are per
  -- sheet/effective stat, so item->sheet intMult applies there too).
  local dIntRaw = delta(cand, eq, "Intellect")
  local intMult = (type(prof.intMult) == "number" and prof.intMult > 0) and prof.intMult or 1.0
  local dIntEff = dIntRaw * intMult
  local dIntAP = 0
  if type(prof.apPerInt) == "number" then
    dIntAP = dIntEff * prof.apPerInt
  end
  -- Spell component (enhancement via Mental Quickness; ret via Champion of the
  -- Light + the SoR/JoR/Holy Strike spell coefficients): the effective
  -- spell-power move is the generic spell words' move plus the Intellect move
  -- at spPerInt -- and, for Retribution (prof.retSpell), HolyPower across
  -- all slots (armour, jewellery, and weapons). It feeds computeOutput's spell component
  -- (totals spellPower + dSpellEff), never dAP. Computed below, after the
  -- mode/stat-stick flags are known.
  -- Verdict.lua parses bows/guns/crossbows onto "WeaponDps", so a Hunter's
  -- weapon move usually lands there. "RangedDps" stays as the fallback for a
  -- caller that spells it that way, consulted only when WeaponDps did not move.
  -- Under A7(d) Phase 0 statStick mode (Hunter melee slots 16/17), WeaponDps is
  -- a declared zero and MUST NOT feed dWeaponDps.
  local dWeaponDps = 0
  local dWeaponSpeed = 0
  local dOhWeaponDps = 0
  local dOhWeaponSpeed = 0
  local isOhMode = type(mode) == "table" and mode.modeledWeapon == true
    and mode.weaponSlot == "oh" and prof.canDW == true
  if isOhMode then
    if wordPricedForMode("WeaponDps", prof, mode) then
      dOhWeaponDps = delta(cand, eq, "WeaponDps")
    end
    if wordPricedForMode("WeaponSpeed", prof, mode) then
      dOhWeaponSpeed = delta(cand, eq, "WeaponSpeed")
    end
  else
    if wordPricedForMode("WeaponDps", prof, mode) then
      dWeaponDps = delta(cand, eq, "WeaponDps")
    end
    if dWeaponDps == 0 and wordPricedForMode("RangedDps", prof, mode) then
      dWeaponDps = delta(cand, eq, "RangedDps")
    end
    if wordPricedForMode("WeaponSpeed", prof, mode) then
      dWeaponSpeed = delta(cand, eq, "WeaponSpeed")
    end
  end
  local dSpellWords = 0
  if wordPricedForMode("SpellPower", prof, mode) then
    dSpellWords = dSpellWords + delta(cand, eq, "SpellPower")
  end
  if wordPricedForMode("SpellDamage", prof, mode) then
    dSpellWords = dSpellWords + delta(cand, eq, "SpellDamage")
  end
  if wordPricedForMode("HolyPower", prof, mode) then
    dSpellWords = dSpellWords + delta(cand, eq, "HolyPower")
  end
  local dNaturePower = 0
  local dFirePower = 0
  if type(prof.spellSchools) == "table" then
    if prof.spellSchools.NaturePower then dNaturePower = delta(cand, eq, "NaturePower") end
    if prof.spellSchools.FirePower then dFirePower = delta(cand, eq, "FirePower") end
  end
  local dIntSpell = 0
  local dSpellEff = 0
  if hasSpellComponent(prof) then
    dIntSpell = dIntEff * (prof.spPerInt or 0)
    dSpellEff = dSpellWords + dIntSpell
  end
  local weaponCfg = (type(cand) == "table" and type(cand._weaponCfg) == "table") and cand._weaponCfg or nil
  return {
    dAP            = dStr * prof.apPerStr + dAgi * prof.apPerAgi + dAPDirect,
    dIntAP         = dIntAP,
    dAgi           = dAgi,
    dHitPct        = delta(cand, eq, "Hit") / P.HIT_RATING_PER_PCT,
    dCritPct       = delta(cand, eq, "Crit") / P.CRIT_RATING_PER_PCT,
    dExpPct        = delta(cand, eq, "Expertise"),
    dHastePct      = delta(cand, eq, "Haste") / P.HASTE_RATING_PER_PCT,
    dWeaponDps     = dWeaponDps,
    dWeaponSpeed   = dWeaponSpeed,
    dOhWeaponDps   = dOhWeaponDps,
    dOhWeaponSpeed = dOhWeaponSpeed,
    dInt           = dIntEff,
    dIntRaw        = dIntRaw,
    dIntSpell      = dIntSpell,
    dSpellEff      = dSpellEff,
    dNaturePower   = dNaturePower,
    dFirePower     = dFirePower,
    weaponCfg      = weaponCfg,
  }
end

local function buildWeaponCtx(prof, effPhys, mode, eq)
  if type(mode) ~= "table" or mode.modeledWeapon ~= true
    or prof.weapon1A ~= true or mode.statStick == true
    or mode.thrownStatStick == true or mode.rangedStatStick == true
    or prof.feral == true then
    return nil, nil, nil
  end
  if mode.weaponSlot == "oh" then
    if prof.canDW ~= true then
      return nil, nil, nil
    end
    local ohDps = (type(eq) == "table" and num(eq.WeaponDps) and eq.WeaponDps > 0)
      and eq.WeaponDps or effPhys.ohWeaponDps
    local ohSpeed = (type(eq) == "table" and num(eq.WeaponSpeed) and eq.WeaponSpeed > 0)
      and eq.WeaponSpeed or effPhys.ohWeaponSpeed
    if not num(ohDps) or ohDps <= 0 or not num(ohSpeed) or ohSpeed <= 0 then
      return nil, "physical totals are incomplete: off-hand weaponDps and weaponSpeed are required", "incomplete_totals"
    end
    local mhDps = effPhys.weaponDps
    local mhSpeed = (num(effPhys.weaponSpeed) and effPhys.weaponSpeed > 0) and effPhys.weaponSpeed or 2.4
    local mhIsDagger = (mode.mhIsDagger == true)
      or (mode.mhIsDagger ~= false and effPhys.mhIsDagger == true)
    return {
      slot = "oh",
      mhDps = mhDps,
      mhSpeed = mhSpeed,
      ohDps = ohDps,
      ohSpeed = ohSpeed,
      mhNormSpeed = mhIsDagger and 1.7 or 2.4,
    }, nil, nil
  end
  local baseSpeed = (type(eq) == "table" and num(eq.WeaponSpeed) and eq.WeaponSpeed > 0)
    and eq.WeaponSpeed or effPhys.weaponSpeed
  if not num(baseSpeed) or baseSpeed <= 0 then
    return nil, "physical totals are incomplete: weaponSpeed is required for modeled weapons", "incomplete_totals"
  end
  if prof.ranged then
    local aDps = num(effPhys.ammoDps) and effPhys.ammoDps or P.ammoDpsForLevel(effPhys.level)
    local aFromTier = (not num(effPhys.ammoDps)) or (effPhys.ammoFromTier == true)
    return {
      baseSpeed = baseSpeed,
      ammoDps = aDps,
      ammoFromTier = aFromTier,
    }, nil, nil
  end
  local is2H = mode.is2H == true
  local eqIsDagger = (mode.eqIsDagger == true) or (mode.isDagger == true)
  local candIsDagger = (mode.candIsDagger == true) or (mode.isDagger == true)
  return {
    baseSpeed = baseSpeed,
    is2H = is2H,
    isDagger = eqIsDagger or candIsDagger,
    eqNormSpeed = is2H and 3.3 or (eqIsDagger and 1.7 or 2.4),
    candNormSpeed = is2H and 3.3 or (candIsDagger and 1.7 or 2.4),
  }, nil, nil
end

-- Instant-strike provenance for one evaluation: which path produced the
-- rate (live rank / explicit cost / baked fallback), the rank it used,
-- the effective SS cost, and the rate/cadence in effect. The regen leg is
-- always flagged candidate (P.ENERGY_REGEN_IS_CANDIDATE).
local function instantStrikeProvenance(effPhys)
  local rate = (type(effPhys.instantStrikeRate) == "number" and effPhys.instantStrikeRate > 0)
    and effPhys.instantStrikeRate or P.INSTANT_STRIKE_RATE
  return {
    rate = rate,
    cadence = rate > 0 and (1 / rate) or nil,
    source = effPhys.instantStrikeRateSource or "fallback",
    efficientStrikesRank = effPhys.efficientStrikesRank,
    ssEnergyCost = effPhys.ssEnergyCost,
    energyRegenPerSec = P.ENERGY_REGEN_PER_SEC,
    regenCandidate = P.ENERGY_REGEN_IS_CANDIDATE == true,
  }
end

-- Resolve the instant-strike rate input for one evaluation, PURE: only
-- reads spec fields, never the client. Returns rank, effectiveCost,
-- source, rate (nil rate = use P.INSTANT_STRIKE_RATE, the fallback).
--   spec.ssEnergyCost > 0          -> source "cost", that cost directly
--   spec.efficientStrikesRank 0..2 -> source "rank", cost via -3/-5
--   anything else / absent          -> source "fallback", baked rank 2
local function resolveInstantStrikeInput(spec)
  if type(spec) == "table" and type(spec.ssEnergyCost) == "number" and spec.ssEnergyCost > 0 then
    local rate = P.instantStrikeRateForCost(spec.ssEnergyCost)
    if rate then return nil, spec.ssEnergyCost, "cost", rate end
  end
  if type(spec) == "table" and type(spec.efficientStrikesRank) == "number"
    and P.efficientStrikesCost(spec.efficientStrikesRank) ~= nil then
    local rank = spec.efficientStrikesRank
    return rank, P.efficientStrikesCost(rank), "rank", P.instantStrikeRateForRank(rank)
  end
  local fb = P.EFFICIENT_STRIKES_FALLBACK_RANK
  return fb, P.efficientStrikesCost(fb), "fallback", nil
end

-- One TruthLayer-measured slope off totals.truth (zero-vendored-edit
-- injection). `channel` is the channel the model is asking for: a tagged
-- metric is only accepted when the record's channel matches, so a ranged
-- Hunter record can never price a melee model (and the reverse).
local function truthSlope(totals, id, channelKey, channel)
  local t = type(totals) == "table" and totals.truth or nil
  if type(t) ~= "table" then return nil end
  local raw = t[id]
  if safeIsSecret(raw) or not num(raw) or raw <= 0 then return nil end
  if channel ~= nil then
    local ch = t[channelKey]
    if safeIsSecret(ch) or ch ~= channel then return nil end
  end
  return raw
end

local function resolvePhysicalSetup(spec, totals)
  local prof, key = resolveProfile(spec)
  if prof == nil then return nil, nil, nil, nil, "spec is not a physical DPS profile", "not_physical_spec" end

  local phys, tWhy, tCause = resolvePhysicalTotals(spec, totals)
  if phys == nil then return nil, nil, nil, nil, tWhy, tCause end

  -- Resolve live hit/spellHit/expertise overrides from spec (unit tests or live client)
  local effPhys = {}
  for k, v in pairs(phys) do effPhys[k] = v end
  if num(spec.playerHitPercent) then effPhys.hit = spec.playerHitPercent end
  if num(spec.playerSpellHitPercent) then effPhys.spellHit = spec.playerSpellHitPercent end
  if num(spec.playerExpertisePercent) then effPhys.expertise = spec.playerExpertisePercent end
  if effPhys.level == nil then
    effPhys.level = num(totals.level) and totals.level or (num(spec.level) and spec.level or 60)
  end

  -- Warrior talent overrides: Furious Precision (OH-only hit bonus, D-5),
  -- Dual Wield Specialization (OH damage multiplier), Impale (crit mult).
  if spec.class == "WARRIOR" then
    if num(spec.furiousPrecisionRank) then
      local fpRank = math.floor(spec.furiousPrecisionRank)
      if fpRank < 0 then fpRank = 0 elseif fpRank > 3 then fpRank = 3 end
      effPhys.ohHitBonus = P.FURIOUS_PRECISION_OH_HIT[fpRank] or 0
    end
    if num(spec.dwSpecRank) then
      local dwRank = math.floor(spec.dwSpecRank)
      if dwRank < 0 then dwRank = 0 elseif dwRank > 5 then dwRank = 5 end
      effPhys.dwSpecRank = dwRank
    end
    if num(spec.impaleRank) then
      local impRank = math.floor(spec.impaleRank)
      if impRank < 0 then impRank = 0 elseif impRank > 2 then impRank = 2 end
      effPhys.impaleRank = impRank
    end
  end

  -- Rogue talent overrides (B5-08, B5-09): Dual Wield Specialization
  -- (rogueDwSpecRank, 0..2) and Lethality (lethalityRank, 0..2).
  if spec.class == "ROGUE" then
    if num(spec.rogueDwSpecRank) then
      local dwRank = math.floor(spec.rogueDwSpecRank)
      if dwRank < 0 then dwRank = 0 elseif dwRank > 2 then dwRank = 2 end
      effPhys.rogueDwSpecRank = dwRank
    end
    if num(spec.lethalityRank) then
      local lRank = math.floor(spec.lethalityRank)
      if lRank < 0 then lRank = 0 elseif lRank > 2 then lRank = 2 end
      effPhys.lethalityRank = lRank
    end
  end

  -- Enhancement Shaman talent overrides: Maelstrom Weapon (spell hit offset
  -- D-5 + base scale when explicit < 5), Tidal Focus (melee + spell hit
  -- offset D-5), Elemental Devastation (melee crit weighted by spell-crit
  -- uptime when live-read > 0).
  if spec.class == "SHAMAN" and prof.weaponProfile == "enhancement" then
    local mwExplicit = num(spec.maelstromWeaponRank)
    local mwRank
    if mwExplicit then
      mwRank = math.floor(spec.maelstromWeaponRank)
    else
      local lvl = effPhys.level
      if lvl >= 40 then mwRank = 5
      elseif lvl >= 35 then mwRank = lvl - 34
      else mwRank = 0 end
    end
    if mwRank < 0 then mwRank = 0 elseif mwRank > 5 then mwRank = 5 end
    effPhys.maelstromWeaponRank = mwRank
    effPhys.mwExplicit = mwExplicit
    effPhys.mwSpellHitOffset = P.MAELSTROM_SPELL_HIT[mwRank] or 0

    local tfRank = 0
    if num(spec.tidalFocusRank) then
      tfRank = math.floor(spec.tidalFocusRank)
      if tfRank < 0 then tfRank = 0 elseif tfRank > 5 then tfRank = 5 end
    end
    effPhys.tidalFocusRank = tfRank
    effPhys.tfHitOffset = tfRank

    local edRank = 0
    if num(spec.elementalDevastationRank) then
      edRank = math.floor(spec.elementalDevastationRank)
      if edRank < 0 then edRank = 0 elseif edRank > 3 then edRank = 3 end
    end
    effPhys.elementalDevastationRank = edRank
  end

  -- Hunter talent overrides (B3-12/13/14/15, C1-3/4): Careful Aim, Mortal
  -- Shots, Predator's Edge, Lone Wolf / noPet. Surefooted is NOT read (D-5).
  local caExplicit = false
  local caRank = nil
  if spec.class == "HUNTER" then
    if num(spec.mortalShotsRank) then
      local msr = math.floor(spec.mortalShotsRank)
      if msr < 0 then msr = 0 elseif msr > 5 then msr = 5 end
      effPhys.mortalShotsRank = msr
    end
    if num(spec.predatorsEdgeRank) then
      local per = math.floor(spec.predatorsEdgeRank)
      if per < 0 then per = 0 elseif per > 5 then per = 5 end
      effPhys.predatorsEdgeRank = per
    end
    if num(spec.carefulAimRank) then
      caExplicit = true
      caRank = math.floor(spec.carefulAimRank)
      if caRank < 0 then caRank = 0 elseif caRank > 5 then caRank = 5 end
    end
    local lwActive = (num(spec.loneWolfRank) and spec.loneWolfRank >= 1) == true
    if lwActive then
      effPhys.loneWolfActive = true
      effPhys.noPet = true
    elseif spec.noPet == true then
      effPhys.noPet = true
    end
  end

  -- Truth Layer slopes (Phase 3): agiCrit is channel-gated (ranged Hunter
  -- profiles read the ranged crit slope, melee profiles the melee one); the
  -- Intellect conversions (spPerInt, apPerInt) override the declared talent
  -- constant ONLY on a profile that carries that conversion.
  local channel = prof.ranged and "ranged" or "melee"
  effPhys.agiCritSlope = truthSlope(totals, "agiCritSlope", "agiCritChannel", channel)
  local spPerInt = truthSlope(totals, "spPerInt", nil, nil)
  local apPerInt = truthSlope(totals, "apPerInt", "apPerIntChannel", channel)
  local cotlExplicit = prof.retSpell == true and num(spec.cotlRank)
  local mdExplicit = (spec.class == "SHAMAN" and prof.weaponProfile == "enhancement" and num(spec.mentalDexterityRank))
  local mqExplicit = (spec.class == "SHAMAN" and prof.weaponProfile == "enhancement" and num(spec.mentalQuicknessRank))
  local akExplicit = (spec.class == "SHAMAN" and prof.weaponProfile == "enhancement" and num(spec.ancestralKnowledgeRank))
  local lrExplicit = (spec.class == "HUNTER" and num(spec.lightningReflexesRank))
  local isSvCarefulAim = (spec.class == "HUNTER" and key == "survival" and caExplicit and caRank > 0)
  local effProf = prof
  if cotlExplicit
    or caExplicit
    or mdExplicit
    or mqExplicit
    or akExplicit
    or lrExplicit
    or (spPerInt ~= nil and type(prof.spPerInt) == "number")
    or (apPerInt ~= nil and type(prof.apPerInt) == "number") then
    effProf = {}
    for k, v in pairs(prof) do effProf[k] = v end
    if cotlExplicit then
      local cr = math.floor(spec.cotlRank)
      if cr < 0 then cr = 0 elseif cr > 5 then cr = 5 end
      effProf.spPerInt = 0.12 * cr
    end
    if caExplicit then
      if key == "survival" then
        effProf.apPerInt = (caRank > 0) and (0.20 * caRank) or nil
      else
        effProf.apPerInt = 0.20 * caRank
      end
    end
    -- B5-10/11: Mental Dexterity (0..3 -> 0/0.33/0.66/1.0) + Mental Quickness
    -- (0..2 -> 0/0.15/0.30). Coupled: spPerInt is always derived from the
    -- effective apPerInt * MQ rank, never set independently.
    if mdExplicit then
      local mdRank = math.floor(spec.mentalDexterityRank)
      if mdRank < 0 then mdRank = 0 elseif mdRank > 3 then mdRank = 3 end
      effProf.apPerInt = (mdRank == 3 and 1.0) or (mdRank == 2 and 0.66) or (mdRank == 1 and 0.33) or 0.0
    end
    -- Apply measured apPerInt BEFORE Mental Quickness so MQ derives spPerInt
    -- from the effective (measured when present) apPerInt; measured spPerInt
    -- stays AFTER MQ so it still wins when present.
    if apPerInt ~= nil and (type(effProf.apPerInt) == "number" or isSvCarefulAim) then
      effProf.apPerInt = apPerInt
      effProf.apPerIntMeasured = true
    end
    if mdExplicit or mqExplicit then
      local mqRank = 2
      if mqExplicit then
        mqRank = math.floor(spec.mentalQuicknessRank)
        if mqRank < 0 then mqRank = 0 elseif mqRank > 2 then mqRank = 2 end
      end
      effProf.spPerInt = (effProf.apPerInt or 0) * (0.15 * mqRank)
    end
    -- B5-16/17 (B5-C1): %-stat multipliers read inside buildCandDelta.
    if akExplicit then
      local akRank = math.floor(spec.ancestralKnowledgeRank)
      if akRank < 0 then akRank = 0 elseif akRank > 5 then akRank = 5 end
      effProf.intMult = 1.0 + 0.02 * akRank
    end
    if lrExplicit then
      local lrRank = math.floor(spec.lightningReflexesRank)
      if lrRank < 0 then lrRank = 0 elseif lrRank > 5 then lrRank = 5 end
      effProf.agiMult = 1.0 + 0.03 * lrRank
    end
    if spPerInt ~= nil and type(prof.spPerInt) == "number" then
      effProf.spPerInt = spPerInt
      effProf.spPerIntMeasured = true
    end
  end

  -- Instant-strike cadence: rank/cost input (PlayerTraits live read, or a
  -- test's explicit input) or the baked fallback. Recorded on effPhys so
  -- computeOutput prices this evaluation at its own rate and the judge /
  -- scorer provenance can state the path taken.
  local instRank, instCost, instSource, instRate = resolveInstantStrikeInput(spec)
  effPhys.efficientStrikesRank = instRank
  effPhys.ssEnergyCost = instCost
  effPhys.instantStrikeRateSource = instSource
  if instRate then effPhys.instantStrikeRate = instRate end

  local ctxKey = (type(spec.context) == "string" and P.CONTEXTS[spec.context]) and spec.context or "leveling"
  local ctx = P.CONTEXTS[ctxKey]
  return effProf, effPhys, ctxKey, ctx, nil, nil
end

--- Prepare a cached counterfactual physical DPS scorer (Best in Bags v2).
--- Resolves profile, totals, and baseline M once so candidate stat-deltas
--- can be scored and band-evaluated directly.
function P.prepareScorer(spec, totals, mode)
  local prof, effPhys, ctxKey, ctx, why, cause = resolvePhysicalSetup(spec, totals)
  if prof == nil then return nil, why, cause end

  local weaponCtx, wWhy, wCause
  if type(mode) == "table" and mode.crossConfig == true and type(mode.baseWeaponCfg) == "table" then
    if not isValidWeaponCfg(mode.baseWeaponCfg) then
      return nil, "physical totals are incomplete: baseWeaponCfg requires positive mhDps and mhSpeed (and ohDps/ohSpeed when hasOH)", "incomplete_totals"
    end
    weaponCtx = {
      crossConfig = true,
      baseCfg = mode.baseWeaponCfg,
      refSpeed = mode.baseWeaponCfg.mhSpeed,
    }
  else
    if type(mode) == "table" and mode.modeledWeapon == true and prof.weapon1A == true
      and mode.statStick ~= true and mode.thrownStatStick ~= true and mode.rangedStatStick ~= true then
      if type(mode.wornWeapon) == "table" then
        if mode.weaponSlot == "oh" then
          if num(mode.wornWeapon.dps) and mode.wornWeapon.dps > 0 then
            effPhys.ohWeaponDps = mode.wornWeapon.dps
          end
          if num(mode.wornWeapon.speed) and mode.wornWeapon.speed > 0 then
            effPhys.ohWeaponSpeed = mode.wornWeapon.speed
          end
        else
          if num(mode.wornWeapon.dps) and mode.wornWeapon.dps > 0 then
            effPhys.weaponDps = mode.wornWeapon.dps
          end
          if num(mode.wornWeapon.speed) and mode.wornWeapon.speed > 0 then
            effPhys.weaponSpeed = mode.wornWeapon.speed
          end
        end
      end
    end

    weaponCtx, wWhy, wCause = buildWeaponCtx(prof, effPhys, mode, nil)
    if wWhy ~= nil then return nil, wWhy, wCause end
  end

  local baseM, baseMeta = computeOutput(effPhys, prof, ctx, ZERO_DELTA, nil, weaponCtx, true)
  if baseM == nil or not num(baseM) or baseM <= 0 then
    return nil, "the physical model could not produce a positive output", "no_output"
  end

  local pricedWords = {}
  for w in pairs(PRICED_WORDS) do
    if wordPricedForMode(w, prof, mode) then pricedWords[w] = true end
  end
  for _, w in ipairs(CONDITIONAL_PRICED_WORDS) do
    if wordPricedForMode(w, prof, mode) then pricedWords[w] = true end
  end
  for w in pairs(P.WEAPON_WORDS) do
    if wordPricedForMode(w, prof, mode) then pricedWords[w] = true end
  end

  local baseByPerturb = {}
  local function getPerturbedBase(item)
    local cached = baseByPerturb[item.name]
    if cached == nil then
      local e = computeOutput(effPhys, prof, ctx, ZERO_DELTA, item.p, weaponCtx, true)
      cached = (e ~= nil and num(e) and e > 0) and e or false
      baseByPerturb[item.name] = cached
    end
    return cached or nil
  end

  local function scoreDelta(netStatDelta)
    local isBase = type(netStatDelta) ~= "table" or next(netStatDelta) == nil
    local candD = (not isBase)
      and buildCandDelta(netStatDelta, EMPTY_STATS, prof, mode)
      or ZERO_DELTA
    return computeOutput(effPhys, prof, ctx, candD, nil, weaponCtx, isBase)
  end

  local function evaluateDelta(netStatDelta)
    local isBase = type(netStatDelta) ~= "table" or next(netStatDelta) == nil
    local candD = (not isBase)
      and buildCandDelta(netStatDelta, EMPTY_STATS, prof, mode)
      or ZERO_DELTA
    local c0, cp = computeOutput(effPhys, prof, ctx, candD, nil, weaponCtx, isBase)
    if c0 == nil then
      return nil, "the physical model could not produce a positive output", "no_output"
    end
    local margin = (c0 - baseM) / baseM
    if not num(margin) then
      return nil, "the physical model could not produce a positive output", "no_output"
    end

    local band, bandSource = 0, nil
    local minMargin, minSource = margin, "nominal"
    local maxMargin, maxSource = margin, "nominal"
    for _, item in ipairs(perturbations(effPhys, candD, prof, weaponCtx)) do
      local c = computeOutput(effPhys, prof, ctx, candD, item.p, weaponCtx, isBase)
      local e = getPerturbedBase(item)
      if c ~= nil and e ~= nil then
        local m = (c - e) / e
        if num(m) then
          local spread = math.abs(m - margin)
          if spread > band then band, bandSource = spread, item.name end
          if m < minMargin then minMargin, minSource = m, item.name end
          if m > maxMargin then maxMargin, maxSource = m, item.name end
        end
      end
    end

    return {
      context = ctxKey,
      margin = margin,
      minMargin = minMargin,
      maxMargin = maxMargin,
      band = band,
      bandSource = bandSource,
      minSource = minSource,
      maxSource = maxSource,
      cp = cp,
      ep = baseMeta,
    }
  end

  return {
    model = "physical",
    context = ctxKey,
    baseM = baseM,
    baseMeta = baseMeta,
    pricedWords = pricedWords,
    instantStrike = instantStrikeProvenance(effPhys),
    scoreDelta = scoreDelta,
    evaluateDelta = evaluateDelta,
  }
end

--- Pure counterfactual physical DPS judge.
--- Returns verdict table `{ state, reason, driving, margin, band, context, confidence }`
--- or `nil, why, cause` when refused.
---
--- `mode` is the optional fifth argument (S3 design D8). With it omitted (every
--- legacy caller keeps the four-argument call) behaviour is exactly today's:
--- WeaponDps stays priced, Stamina/Armor stay silent, and the result table has
--- no `ignored` key. With `mode.unmeasured == true` the closed 44-word
--- unmeasured class is ignored-and-named instead of refused, the five weapon
--- words refuse, and the ignored list rides the result. Only PhysicalAuthority
--- passes the flag.
function P.judge(candStats, eqStats, spec, totals, mode)
  local unmeasured = type(mode) == "table" and mode.unmeasured == true
  local prof, effPhys, ctxKey, ctx, why, cause = resolvePhysicalSetup(spec, totals)
  if prof == nil then return nil, why, cause end

  local cand = type(candStats) == "table" and candStats or {}
  local eq   = type(eqStats)   == "table" and eqStats   or {}
  local pWhy, pCause, pIgnored = checkPair(cand, eq, prof, mode)
  if pWhy ~= nil then return nil, pWhy, pCause end
  local ignored = pIgnored or {}

  if type(mode) == "table" and mode.modeledWeapon == true and prof.weapon1A == true
    and mode.statStick ~= true and mode.thrownStatStick ~= true and mode.rangedStatStick ~= true
    and mode.weaponSlot ~= "oh" then
    local eqDps = num(eq.WeaponDps) and eq.WeaponDps or nil
    if prof.ranged and not (eqDps and eqDps > 0) then
      eqDps = num(eq.RangedDps) and eq.RangedDps or nil
    end
    if eqDps and eqDps > 0 then
      effPhys.weaponDps = eqDps
    end
  end
  local weaponCtx, wWhy, wCause = buildWeaponCtx(prof, effPhys, mode, eq)
  if wWhy ~= nil then return nil, wWhy, wCause end

  local candD = buildCandDelta(cand, eq, prof, mode)
  local verdict = evaluateContext(effPhys, prof, ctx, candD, ZERO_DELTA, weaponCtx)
  if verdict == nil then
    return nil, "the physical model could not produce a positive output", "no_output"
  end

  local byContext, flip = {}, nil
  for _, key in ipairs(P.CONTEXT_ORDER) do
    local v = (key == ctxKey) and verdict or evaluateContext(effPhys, prof, P.CONTEXTS[key], candD, ZERO_DELTA, weaponCtx)
    if v ~= nil then
      byContext[key] = v
      if flip == nil and v.decisive and verdict.decisive and (v.margin > 0) ~= (verdict.margin > 0) then
        flip = { context = key, state = v.state, margin = v.margin }
      end
    end
  end

  local driving = drivingTerm(verdict.cp, verdict.ep)
  local reason = formatReason(verdict, ctx, driving, flip)
  local confidence = (effPhys.level == 60) and "model" or "low"
  local out = {
    model = "physical",
    state = verdict.state,
    reason = reason,
    driving = driving,
    margin = verdict.margin,
    band = verdict.band,
    bandSource = verdict.bandSource,
    context = ctxKey,
    confidence = confidence,
    byContext = byContext,
    flip = flip,
    breakdown = verdict.breakdown,
    instantStrike = instantStrikeProvenance(effPhys),
    buffed = totals.buffed == true,
  }
  -- S3 D8: the ignored words ride the result ONLY when the caller asked for
  -- the unmeasured class (PhysicalAuthority). Without the flag the table is
  -- exactly today's — no `ignored` key.
  if unmeasured then out.ignored = ignored end
  return out
end

-- Register with Verdict.models when Touchstone's Verdict is loaded
local function registerWithVerdict()
  local V = rawget(_G, "Verdict")
  if type(V) ~= "table" then return end
  if type(V.registerModel) == "function" then
    pcall(V.registerModel, P)
  else
    V.models = V.models or {}
    local found = false
    for _, m in ipairs(V.models) do
      if m == P or (type(m) == "table" and m.name == P.name) then found = true break end
    end
    if not found then V.models[#V.models + 1] = P end
  end
end
registerWithVerdict()

-- Out-of-combat cache invalidation (self-armed on ADDON_LOADED; zero work
-- before load) — the shared skeleton is pkg.WatchEvents (audit Bruce-P4);
-- this model states only its unit events and its cache.
if type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = {
      "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED",
    },
    unitEvents = { "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_RANGEDDAMAGE", "UNIT_INVENTORY_CHANGED" },
    onLoaded = registerWithVerdict,
    onEvent = function()
      if not inCombat() then P._cachedPhysical = nil end
    end,
  })
end

return P
