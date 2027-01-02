-- MightiePack / Models / Tank — Tank Survivability Counterfactual Arbitration Model.
--
-- Phase 3 PR #2: extends Touchstone's finite-difference + parameter-uncertainty
-- error-band methodology to all 3 tank classes / 8 tank profiles:
--   * Paladin: prot, prot_defensive, prot_offensive
--   * Warrior: prot, prot_defensive, prot_offensive
--   * Druid:   feral_bear, feral_bear_offensive
--
-- Closed-form finite-difference survivability model:
--   HP(T)          = hpMax + dStamina * hpPerStamina      (15 on Forever, Dec 1 hotfix)
--   Mit(T)         = min(0.75, Armor / (Armor + 400 + 85 * attackerLevel))
--   EH(T)          = HP(T) / ((1 - Mit(T)) * (1 + critTaken% * critSpikeWeight))
--   critTaken(T)   = max(0, 5.0 + 0.04 * (5 * attackerLevel - Defense))   (0% at 440 vs L63!)
--   Avoid(T)       = Miss + Dodge + Parry                 (Bear: no Parry)
--   BlockRed(T)    = BlockChance% * min(0.50, BlockValue / bossSwing)     (Shield tanks only)
--   TTD(T)         = EH(T) / ((1 - Avoid) * (1 - BlockRed))
--   M(T)           = EH(T)^wEH * TTD(T)^(1 - wEH)         (wEH = 0.50, perturbed 0.35..0.65)
--   margin         = (M(T') - M(T)) / M(T)
--
-- Fail-closed honesty:
--   * Threat/caster stats are NOT priced by a pure survivability model and are
--     refused (`moves_unpriced`), so threat-vs-survival pairs stay honest
--     TRADE_OFFs. AM1 (2026-12-15, shadow-only via `mode.am1`): PALADIN shield
--     profiles price the spell-power family through the Seal of Fury absorb
--     term from level 10 and declare a zero table for words with no survival
--     channel. P1 (2026-12-17, card t_37ba809b): the three WARRIOR shield
--     profiles and the two DRUID bear profiles carry their own declared-zero
--     columns (`ZERO_WARRIOR` 28, `ZERO_BEAR` 29: AM1 §2.3) and the S5
--     unmeasured list; neither class has the Seal of Fury (`prof.sof` nil), so
--     the spell-power family is a declared zero for them. Everything outside
--     priced / zero / unmeasured stays refused.
--   * Out-of-combat live reader (`ReadTotals`) screens every return with issecretvalue
--     and returns the cached snapshot during combat lockdown.
--   * Plugs directly into `Verdict.models` with ZERO edits to vendored files.

local _, pkg = ...

local T = {}
T.name = "tank"
T.ENABLED = true
T.FLOOR = 0.01
-- Fix 2 (audit 2026-12-15): the survivability model may DEMOTE an order-walk
-- Upgrade to Trade-off when it priced every word the pair moved and its answer
-- is decisive (Verdict.modelVetoUpgrade). Veto only; never promotes.
T.VETO_UPGRADE = true

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.Tank = T
end

-- ── Class / spec tank profiles ────────────────────────────────────────────
-- canParry / canBlock: plate+shield tanks parry & block; Bear does neither.
-- agiPerDodge60: Agility per 1% Dodge at level 60 (scales by level/60).
-- strPerBV: Block Value per Strength (0.05 = 20 Str per 1 BV for shield tanks).
-- ehWeight: nominal blend weight on Effective Health vs sustained TTD.
T.SPEC_PROFILES = {
  PALADIN = {
    prot           = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.50 },
    prot_defensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.55 },
    prot_offensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.45 },
  },
  WARRIOR = {
    prot           = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.50 },
    prot_defensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.55 },
    prot_offensive = { canParry = true,  canBlock = true,  agiPerDodge60 = 20, strPerBV = 0.05, ehWeight = 0.45 },
  },
  DRUID = {
    feral_bear           = { canParry = false, canBlock = false, agiPerDodge60 = 20, strPerBV = 0, ehWeight = 0.55, bearForm = true },
    feral_bear_offensive = { canParry = false, canBlock = false, agiPerDodge60 = 20, strPerBV = 0, ehWeight = 0.45, bearForm = true },
  },
}

-- B3-29: Bear / Dire Bear delta multipliers (no form Stamina multiplier:
-- Dire Bear Health is flat +1,240, Bear +560).
T.DIRE_BEAR_ARMOR_MULT = 4.6  -- level >= 40
T.BEAR_ARMOR_MULT      = 2.8  -- level < 40
T.HOTW_STAM_PER_RANK   = 0.04 -- Heart of the Wild (17003): +4/8/12/16/20% Stamina

-- Context attacker-level offset and nominal unmitigated melee swing at L60.
T.CONTEXTS = {
  leveling = { key = "leveling", label = "Leveling", levelOffset = 0, swing60 = 180  },
  dungeon  = { key = "dungeon",  label = "Dungeon",  levelOffset = 2, swing60 = 450  },
  raid     = { key = "raid",     label = "Raid",     levelOffset = 3, swing60 = 1400 },
}
T.CONTEXT_ORDER = { "leveling", "dungeon", "raid" }

-- Parser rating units matching Verdict.statTable (verified via Verdict.ratingFromPercent).
T.DODGE_RATING_PER_PCT = 12
T.PARRY_RATING_PER_PCT = 15
T.BLOCK_RATING_PER_PCT = 5
T.DEFAULT_HP_PER_STAMINA = 15 -- Forever Dec 1, 2026 hotfix

T.PERTURB = {
  ehWeightDelta   = 0.15, -- e.g. 0.50 -> 0.35 / 0.65
  critSpikeLow    = 1.00, -- pure expected average crit damage (2x)
  critSpikeHigh   = 2.25, -- burst-death spike weight when uncrittable cap is broken
  swingScale      = 0.25, -- +/-25% boss swing size (affects Block Value share)
  levelScale      = 0.30, -- +/-30% Agi->Dodge extrapolation away from 60
  agiDodgeMeasured = 0.02, -- +/-2% residual floor on a TruthLayer-calibrated Agi->Dodge slope
  soFSlopeLow     = 0.5,  -- seal slope resolution: 0.10/SP +/-50% [M]
  soFSlopeHigh    = 1.5,
  soFRateLow      = 0.6,  -- landed swings/s 0.40 x 0.6..1.4 [D]
  soFRateHigh     = 1.4,
  soFBossLow      = 0.75, -- boss swing cadence 2.0 s x 0.75..1.25 [D]
  soFBossHigh     = 1.25,
  soFUptime       = 0.7,  -- seal uptime 1.0 -> 0.7 [D]
  soFBaseDelta    = 0.30, -- declared-reference rank base x 0.7..1.3 [D]
}

-- Owner-ruled Jan 2, 2027 (amended): HP5 sustained-only pricing.
-- Combat HP5 tick rate (HP5/5 HP/s, in and out of combat) is measured in
-- wowsims/forever PR #655; the 60 s sustained window is a declared assumption.
-- Zero burst/spike (EH) credit.
T.HP5_SUSTAINED_WINDOW_SEC = 60
T.HP5_PROOF_NOTE = "Sustained only (TTD, zero EH burst credit): measured rate HP5/5 HP/s "
  .. "(wowsims/forever PR #655), declared " .. T.HP5_SUSTAINED_WINDOW_SEC .. " s sustained window"

-- A5 three-state stamp: sheet constants are DECLARED; HP5 combat tick rate
-- (HP5/5 HP/s) is sourced from wowsims/forever PR #655 and paired with a
-- declared 60 s sustained window (TTD only, zero EH burst credit).
T.STAMP = {
  state = "formula-derived from a declared sheet",
  verified = false,
  unverified = true,
  states = {
    "measured on live characters",
    "formula-derived from a declared sheet",
    "unverified",
  },
  measuredCells = {
    "HP5 combat regen rate: HP5/5 HP/s (wowsims/forever PR #655)",
  },
  declaredCells = {
    "spec profiles (PALADIN/WARRIOR/DRUID)",
    "contexts (leveling/dungeon/raid)",
    "perturbations (armor/avoidance/block/levelScale)",
    "rating units (Dodge/Parry/Block, HP per Stamina)",
    "Seal of Fury absorb & Bear/Dire Bear multipliers",
    "HP5 sustained window (HP5_SUSTAINED_WINDOW_SEC = 60 s)",
  },
  source = "S2 tank design (2026-12-16): Tank.lua SPEC_PROFILES / CONTEXTS / PERTURB are declared constants; "
    .. "HP5 rate HP5/5 HP/s from wowsims/forever PR #655",
  note = "formula-derived from a declared sheet: HP5 combat tick rate (HP5/5 HP/s, wowsims/forever PR #655) "
    .. "paired with declared 60 s sustained window (TTD only, zero EH burst credit); character totals are inputs",
}

-- ── Seal of Fury absorb (AM1, re-based 2026-12-19) ────────────────────────
-- Paladin shield profiles, level >= minLevel only. Each landed seal swing
-- grants an absorb shield of absorbRatio (100% [T]) of the seal's Holy damage
-- per swing; the per-swing value is a measured line in Holy spell damage:
--   V(SP)  = anchorValue + slope * (SP - anchorSpellPower)
--   SP     = SpellPower + HolyPower + SpellDamage  (Healing adds 0)
-- Owner Dec 18-19 measurements (three-state tooltip test + combat text + AH
-- sweep): healing's coefficient is ~0 on every moving read and every +Healing
-- item already carries its printed round(H/3) damage line. healConversion is
-- retired (0); empty-hand GetSpellBonusDamage(2) = 84, SoF Rank 6 tooltip = 32,
-- slope = 0.10/SP.
T.SOF = {
  minLevel          = 10,     -- Seal of Fury trained at 10 [T]
  anchorSpellPower  = 84,     -- Dec 19 empty-hand GetSpellBonusDamage(2) [M]
  anchorHealing     = 0,      -- retired (Dec 18-19: Healing adds 0) [M]
  anchorValue       = 32,     -- Dec 18-19 Rank 6 tooltip Holy per swing at SP 84 [M]
  slope             = 0.10,   -- Dec 18 three-state slope (32 -> 35 at +27, 32 -> 36 at +43) [M]
  absorbRatio       = 1.00,   -- tooltip: 100% of the Holy damage dealt [T]
  healConversion    = 0,      -- retired (Dec 18-19: Healing adds 0; damage-only) [M]
  swingsPerSec      = 0.40,   -- declared: 1H 2.4 s x ~96% land [D]
  bossSwingInterval = 2.0,    -- declared [D]
  uptime            = 1.0,    -- declared [D]
  absorbCap         = 0.50,   -- mirrors the block term's ceiling [D]
  refSpellPowerAt47 = 159,    -- A7(b) 4.2 reference pool, x L/47 below 60 [D]
  refHealingAt47    = 200,
}

--- Absorb per seal swing for the given spell-power pool (central constants;
--- healConversion is retired at 0 unless an explicit q override is passed).
--- Zero-clamped: a shield absorbs no less than nothing.
function T.soFValue(spellPower, healing, q)
  if q == nil then q = T.SOF.healConversion end
  local spEff = (spellPower or 0) + q * (healing or 0)
  local anchor = T.SOF.anchorSpellPower + q * T.SOF.anchorHealing
  local v = T.SOF.anchorValue + T.SOF.slope * (spEff - anchor)
  if v < 0 then v = 0 end
  return T.SOF.absorbRatio * v
end

-- BonusArmor is flat armour from a shield/consumable/attachment line, and the
-- tank model's armour->survivability term prices it exactly like Armor.
-- Bonus Armor: priced on survivability (Tank, 1:1 as Armor — mechanically
-- identical in mitigation), unmeasured on DPS (Physical), zero on threat
-- (Threat). One stat, three axes, no conversion invented: no approved source
-- publishes a Bonus Armor rate (Warrior dossier gap G-01; owner's ruling,
-- Dec 22, 2026 — the three models' treatments are per-axis, not a
-- disagreement).
local PRICED_SHIELD = {
  Stamina = true, Armor = true, BonusArmor = true, Defense = true,
  Dodge = true, Parry = true, Block = true, BlockChance = true,
  Agility = true, Strength = true, HP5 = true,
}
local PRICED_BEAR = {
  Stamina = true, Armor = true, BonusArmor = true, Defense = true,
  Dodge = true, Agility = true, HP5 = true,
}

-- ── Survival-axis word classes (AM1, 2026-12-15) ───────────────────────────
-- PRICED   — the model has a term for the word (directly, or the spell-power
--            family through the Seal of Fury absorb term).
-- ZERO     — DECLARED ZERO: the client record shows NO survival channel for
--            this profile (client-read kit/tooltip fact or a measured slope —
--            never "unmeasured, assume 0", Bruce AM1). A pair that moves only
--            zero words is NOT refused: the model returns margin 0 (SIDEGRADE,
--            survival-neutral) and the pair is decided on the other axis.
-- REFUSED  — anything not listed: fail-closed. checkPair names the first moved
--            refused word and returns the existing "moves_unpriced" cause so
--            the pair falls back to the ladder. Never a silent zero.
-- Paladin shield profiles, level >= T.SOF.minLevel only: the Seal of Fury
-- absorb is a survival channel of spell power (measured 0.10/swing per SP,
-- rank 6, 100% of the Holy damage dealt). HolyPower and SpellDamage ride the
-- same SP pool; Healing is declared ZERO (Dec 18-19: healing contributes ~0 to
-- SoF damage/absorb; moving it to ZERO rather than REFUSED keeps combined
-- "damage and healing" items priced on SpellDamage without falling back).
-- Below level 10 the seal is not trained -> declared zero.
local PRICED_PALADIN_SOF = {
  SpellPower = true, HolyPower = true, SpellDamage = true,
}
-- Declared zeros for the PALADIN shield profiles — each one a claim with a
-- premise in the client record (design 2026-12-15-am1 §2.2 / §5.1):
--   AttackPower        no survival channel: melee swing damage only; the seal's
--                      per-swing Holy damage is a flat, spell-power-scaled add
--                      (the tooltip prints a constant number, no weapon-damage
--                      term; the measured slope is against SP) [T]/[M].
--   RangedAttackPower  no ranged attack in the paladin kit (Judgement is spell
--                      damage) [T] kit.
--   FeralAttackPower   feral forms only (client tooltip wording) [T].
--   FirePower..ArcanePower  no such-school ability in the paladin kit; the seal
--                      is Holy [T] kit.
--   WandDps            paladins cannot use wands [T].
--   professions (12)   non-combat skill lines (Verdict KNOWN note) [T].
local ZERO_SHIELD = {
  Healing = true,
  AttackPower = true, RangedAttackPower = true, FeralAttackPower = true,
  FirePower = true, FrostPower = true, ShadowPower = true,
  NaturePower = true, ArcanePower = true, WandDps = true,
  Herbalism = true, Mining = true, Skinning = true, Fishing = true,
  Cooking = true, FirstAid = true, Enchanting = true, Alchemy = true,
  Blacksmithing = true, Leatherworking = true, Tailoring = true, Engineering = true,
}
-- ── Warrior and Druid-bear declared zeros (AM1 §2.3, P1 card t_37ba809b) ───
-- Same three-class rule as the PALADIN shield profiles, with class-kit
-- premises from the client-read kit (design 2026-12-15-am1 §2.3; restated in
-- the S3 tank-rest design §6.3 / §8.2). Neither class carries `sof`: no Seal
-- of Fury, so the spell-power family is a declared zero, never priced.
local function mergeSets(...)
  local out = {}
  for i = 1, select("#", ...) do
    for k in pairs(select(i, ...)) do out[k] = true end
  end
  return out
end
-- Shared 21, restated for a WARRIOR (the paladin's premises replaced where
-- the class kit differs):
--   AttackPower        melee swing/ability damage only — damage dealt, no
--                      damage-taken / survival term [T] kit.
--   RangedAttackPower  ranged-weapon damage dealt only (a warrior may carry a
--                      bow/gun, but it is not a survival channel) [T] kit.
--   FeralAttackPower   feral forms only (client tooltip wording) [T].
--   FirePower..ArcanePower  no spell-school ability in the warrior kit [T] kit.
--   WandDps            wand ranged damage only; no survival term [T].
--   professions (12)   non-combat skill lines (Verdict KNOWN note) [T].
-- Plus (AM1 §2.3):
--   SpellPower, HolyPower, SpellDamage, Healing  no spell-damage ability in
--                      the Warrior tank kit [T] kit (no Seal of Fury term).
--   Intellect, Spirit, MP5  no mana pool: the warrior's resource is rage [T].
local ZERO_WARRIOR = mergeSets(ZERO_SHIELD, {
  SpellPower = true, HolyPower = true, SpellDamage = true, Healing = true,
  Intellect = true, Spirit = true, MP5 = true,
})
-- The shared 21 restated for a DRUID feral bear:
--   AttackPower        attack power feeds melee damage only — no survival term
--                      (the threat stat) [T] kit.
--   RangedAttackPower  no ranged weapon attack in the bear-form kit — damage
--                      dealt only, no survival term [T] kit.
--   FeralAttackPower   feral attack power feeds melee damage in feral forms
--                      only — no survival term (the threat stat) [T].
--   FirePower..ArcanePower  no spell-damage ability in the bear-form kit; the
--                      one spell effect (Faerie Fire) deals no damage and is
--                      flat, not spell-power-scaled [T] kit.
--   WandDps            wand ranged damage only; no survival term [T].
--   professions (12)   non-combat skill lines (Verdict KNOWN note) [T].
-- Plus (AM1 §2.3):
--   SpellPower, HolyPower, SpellDamage, Healing  no spell damage in form
--                      [T] kit (no Seal of Fury term).
--   Strength           buys attack power and block value only; a bear has
--                      strPerBV = 0 and canBlock = false (no block value) [T].
--   Parry              canParry = false — a bear cannot parry [T] profile flag.
--   Block, BlockChance canBlock = false — a bear carries no shield and cannot
--                      block [T] profile flag.
local ZERO_BEAR = mergeSets(ZERO_SHIELD, {
  SpellPower = true, HolyPower = true, SpellDamage = true, Healing = true,
  Strength = true, Parry = true, Block = true, BlockChance = true,
})
T.ZERO_WARRIOR = ZERO_WARRIOR
T.ZERO_BEAR = ZERO_BEAR
-- ── The unmeasured class (S5, design 2026-12-16 §3) ───────────────────────
-- UNMEASURED — a word the tank survivability model has NO term for and cannot
-- call a declared zero (no client-read premise for a zero claim). Under
-- `mode.unmeasured == true` the survival axis ignores the word and the
-- authority NAMES it on the verdict line (guardrail 2: no silent judging);
-- it never blocks a pair. A CLOSED 15-word list — every non-weapon word the
-- Tank shield model refuses — so the weapon family (WeaponDps, WeaponSpeed,
-- WeaponSkill) and any word not listed here stay REFUSED (fail-closed for a
-- future weapon word, A7(d)). Precedence: PRICED > ZERO > UNMEASURED > nil.
-- Canonical order below is also the print order of the authority's tail.
local UNMEASURED_ORDER = {
  "Intellect", "Spirit", "MP5", "Hit", "Crit", "Haste", "Expertise",
  "ExpertiseRating", "SpellPenetration",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}
local UNMEASURED_SHIELD = {}
local UNMEASURED_INDEX = {}
for i, w in ipairs(UNMEASURED_ORDER) do
  UNMEASURED_SHIELD[w] = true
  UNMEASURED_INDEX[w] = i
end
T.UNMEASURED_ORDER = UNMEASURED_ORDER
T.UNMEASURED_SHIELD = UNMEASURED_SHIELD
-- Wire the three PALADIN shield profiles (AM1, 2026-12-15): the Seal of Fury
-- spell-power family plus the paladin zero table and the S5 unmeasured list.
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local prof = T.SPEC_PROFILES.PALADIN[key]
  prof.sof = PRICED_PALADIN_SOF
  prof.zero = ZERO_SHIELD
  prof.unmeasured = UNMEASURED_SHIELD
end
-- P1 (card t_37ba809b): the three WARRIOR shield profiles and the two DRUID
-- bear profiles carry their own declared-zero columns (AM1 §2.3) and the S5
-- unmeasured list, and NO `sof` (no Seal of Fury for either class). Counts
-- over Verdict.KNOWN (54) under the AM1 + unmeasured mode: warrior
-- 11/28/12/3, bear 7/29/15/3. Under `mode.am1` alone the unmeasured words
-- stay refused (11/28/15 and 7/29/18); with no mode nothing changes
-- (11/0/0/43 and 7/0/0/47). TankAuthority passes the { am1, unmeasured }
-- modes for these keys and owns the non-weapon slots for all eight tank
-- keys.
for _, key in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
  local prof = T.SPEC_PROFILES.WARRIOR[key]
  prof.zero = ZERO_WARRIOR
  prof.unmeasured = UNMEASURED_SHIELD
end
for _, key in ipairs({ "feral_bear", "feral_bear_offensive" }) do
  local prof = T.SPEC_PROFILES.DRUID[key]
  prof.zero = ZERO_BEAR
  prof.unmeasured = UNMEASURED_SHIELD
end

local function num(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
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
  local byClass = T.SPEC_PROFILES[spec.class]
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
  return byClass[key], key
end

--- True when this model owns the given spec (Prot Pal/War or Feral Bear).
function T.applies(spec)
  local prof = resolveProfile(spec)
  return prof ~= nil
end

-- ── Out-of-combat live tank totals reader ─────────────────────────────────
T._cachedTank = nil
T._lastReason = nil

--- Read live tank survivability totals out of combat (pcall + issecretvalue).
--- Returns `{ hpMax, armor, defense, dodge, parry, blockChance, blockValue,
--- hpPerStamina, level, spellPower, bonusHealing }` or nil. `spellPower`
--- (GetSpellBonusDamage(2), the Holy school) and `bonusHealing`
--- (GetSpellBonusHealing) are optional: a secret or unreadable value leaves
--- the field nil and the Seal of Fury baseline falls back to the declared
--- reference pools — never the secretField refusal.
function T.ReadTotals(spec)
  if inCombat() then
    if T._cachedTank == nil then T._lastReason = "combat" end
    return T._cachedTank
  end
  local prof = resolveProfile(spec)

  local secretField = nil
  local function readRequired(v, fieldName)
    if safeIsSecret(v) then secretField = secretField or fieldName; return nil end
    if num(v) then return v end
    return nil
  end
  local function readOptional(v)
    if safeIsSecret(v) then return nil end
    if num(v) then return v end
    return nil
  end

  local hpMax = nil
  local hpFn = rawget(_G, "UnitHealthMax")
  if type(hpFn) == "function" then
    local ok, hp = pcall(hpFn, "player")
    if ok then hpMax = readRequired(hp, "hp") end
  end

  local armor = nil
  local armFn = rawget(_G, "UnitArmor")
  if type(armFn) == "function" then
    local ok, baseA, effA = pcall(armFn, "player")
    if ok then
      if effA ~= nil then
        armor = readRequired(effA, "armor")
      else
        armor = readRequired(baseA, "armor")
      end
    end
  end

  local level = nil
  local lvlFn = rawget(_G, "UnitLevel")
  if type(lvlFn) == "function" then
    local ok, v = pcall(lvlFn, "player")
    if ok then level = readOptional(v) end
  end

  local defense = nil
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.playerDefenseSkill) == "function" then
    local ok, def = pcall(V.playerDefenseSkill)
    -- Through readOptional, like the fallbacks below (audit F10):
    -- this read used num() alone, so a secret defense value passed
    -- as a healthy number and satisfied a REQUIRED field while its
    -- screened siblings refused. A secret read now falls through
    -- to the UnitDefense shapes, and to no snapshot at all.
    if ok then
      local d = readOptional(def)
      if d ~= nil and d > 0 then defense = d end
    end
  end
  if defense == nil then
    local defFn = rawget(_G, "UnitDefense")
    if type(defFn) == "function" then
      local ok, baseD, modD = pcall(defFn, "player")
      if ok then
        local b = readOptional(baseD)
        local m = readOptional(modD)
        if b ~= nil and b > 0 then defense = b + (m or 0) end
      end
    end
  end
  if defense == nil then
    -- Forever 16001 exposes UnitDefenseSkill("player") (Diagnostics.lua / Probe.lua)
    local dsFn = rawget(_G, "UnitDefenseSkill")
    if type(dsFn) == "function" then
      local ok, baseD, modD = pcall(dsFn, "player")
      if ok then
        local b = readOptional(baseD)
        local m = readOptional(modD)
        if b ~= nil and b > 0 then defense = b + (m or 0) end
      end
    end
  end
  if defense == nil and num(level) and level > 0 then
    -- Fallback when neither UnitDefense nor UnitDefenseSkill answered:
    -- only compute 5 * level + crBonus when GetCombatRatingBonus actually
    -- returns a valid number (fail closed to def=nil if all three APIs are absent).
    local crFn = rawget(_G, "GetCombatRatingBonus")
    local crIdx = rawget(_G, "CR_DEFENSE_SKILL")
    if type(crIdx) ~= "number" then crIdx = 2 end
    if type(crFn) == "function" then
      local ok, v = pcall(crFn, crIdx)
      if ok then
        local n = readOptional(v)
        if n ~= nil and n >= 0 then
          defense = 5 * level + n
        end
      end
    end
  end

  local dodge, parry, blockChance, blockValue = 0, 0, 0, 0
  local dodgeFn = rawget(_G, "GetDodgeChance")
  if type(dodgeFn) == "function" then
    local ok, v = pcall(dodgeFn)
    if ok then local n = readOptional(v); if n ~= nil then dodge = n end end
  end
  if type(prof) ~= "table" or prof.canParry then
    local parryFn = rawget(_G, "GetParryChance")
    if type(parryFn) == "function" then
      local ok, v = pcall(parryFn)
      if ok then local n = readOptional(v); if n ~= nil then parry = n end end
    end
  end
  if type(prof) ~= "table" or prof.canBlock then
    local bcFn = rawget(_G, "GetBlockChance")
    if type(bcFn) == "function" then
      local ok, v = pcall(bcFn)
      if ok then local n = readOptional(v); if n ~= nil then blockChance = n end end
    end
    local bvFn = rawget(_G, "GetShieldBlock")
    if type(bvFn) == "function" then
      local ok, v = pcall(bvFn)
      if ok then local n = readOptional(v); if n ~= nil then blockValue = n end end
    end
  end

  local hpPerSta = T.DEFAULT_HP_PER_STAMINA
  local hpsFn = rawget(_G, "UnitHPPerStamina")
  if type(hpsFn) == "function" then
    local ok, v = pcall(hpsFn, "player")
    if ok then local n = readOptional(v); if n ~= nil and n > 0 then hpPerSta = n end end
  end

  -- Seal of Fury baseline pools (AM1): optional reads. A secret value yields
  -- nil through readOptional — never the required-field secretField path.
  local spellPower = nil
  local spFn = rawget(_G, "GetSpellBonusDamage")
  if type(spFn) == "function" then
    local ok, v = pcall(spFn, 2) -- 2 = Holy school
    if ok then spellPower = readOptional(v) end
  end
  local bonusHealing = nil
  local bhFn = rawget(_G, "GetSpellBonusHealing")
  if type(bhFn) == "function" then
    local ok, v = pcall(bhFn)
    if ok then bonusHealing = readOptional(v) end
  end
  local hit = nil
  if type(V) == "table" and type(V.playerHitPercent) == "function" then
    local ok, v = pcall(V.playerHitPercent, "melee")
    if ok then hit = readOptional(v) end
  end

  local weaponSpeed = nil
  local spdFn = rawget(_G, "UnitAttackSpeed")
  if type(spdFn) == "function" then
    local ok, ms = pcall(spdFn, "player")
    if ok then
      if safeIsSecret(ms) then
        secretField = secretField or "weaponSpeed"
      else
        local ws = readOptional(ms)
        if ws ~= nil and ws > 0 then weaponSpeed = ws end
      end
    end
  end

  if secretField ~= nil then
    T._lastReason = "secret:" .. secretField
    return nil
  end
  if not num(hpMax) or hpMax <= 0 then
    T._lastReason = "hp=nil"
    return nil
  end
  if not num(armor) or armor < 0 then
    T._lastReason = "armor=nil"
    return nil
  end
  if not num(defense) or defense <= 0 then
    T._lastReason = "def=nil"
    return nil
  end
  T._lastReason = nil
  local snap = {
    hpMax = hpMax,
    armor = armor,
    defense = defense,
    dodge = dodge,
    parry = parry,
    blockChance = blockChance,
    blockValue = blockValue,
    hpPerStamina = hpPerSta,
    level = level,
    spellPower = spellPower,
    bonusHealing = bonusHealing,
    hit = hit,
    weaponSpeed = weaponSpeed,
  }
  T._cachedTank = snap
  return snap
end

-- ── Refusal ladder (fail-closed) ──────────────────────────────────────────
local function resolveTankTotals(spec, totals)
  if type(totals) ~= "table" then return nil, "no totals: the model needs the character's own numbers", "no_totals" end
  if totals.secret == true then return nil, "totals are secret: the client would not hand them over", "secret_totals" end
  local tk = type(totals.tank) == "table" and totals.tank or nil
  if tk == nil then
    tk = T.ReadTotals(spec)
  end
  if type(tk) ~= "table" then
    return nil, "tank totals are incomplete: hpMax, armor and defense are required", "incomplete_totals"
  end
  if not num(tk.hpMax) or tk.hpMax <= 0 then
    return nil, "tank totals are incomplete: hpMax is not positive", "incomplete_totals"
  end
  if not num(tk.armor) or tk.armor < 0 then
    return nil, "tank totals are incomplete: armor is not a number", "incomplete_totals"
  end
  if not num(tk.defense) or tk.defense <= 0 then
    return nil, "tank totals are incomplete: defense is not positive", "incomplete_totals"
  end
  return tk, nil, nil
end

-- Class of one moved word on the survival axis (AM1, design §5.1):
--   "priced" — enters the delta;
--   "zero"   — declared zero: does not refuse and does not enter the delta;
--   nil      — refused (fail-closed).
-- PRICED first; then the Paladin SoF set where prof.sof ~= nil and
-- level >= T.SOF.minLevel (below 10 those four words are "zero"); then the
-- profile's own declared-zero table (PALADIN `ZERO_SHIELD`, WARRIOR
-- `ZERO_WARRIOR`, DRUID `ZERO_BEAR`); then the S5 unmeasured list; else nil.
-- `am1` is the explicit shadow mode: with it false the classes are exactly
-- today's (only PRICED_SHIELD / PRICED_BEAR).
-- A7(d) Phase 1A/1B: Bear and Prot Warrior weapon slots have no survival
-- channel for WeaponDps / WeaponSpeed (declared zero under modeledWeapon
-- mode). Prot Paladin (`prof.sof ~= nil`) has no survival channel for
-- WeaponDps (declared zero), while WeaponSpeed enters Seal of Fury swing
-- cadence from T.SOF.minLevel (10+) and is declared zero below 10.
-- A7(d) Phase 4: Prot Warrior ranged stat sticks (thrown / bow / gun /
-- crossbow) have no survival channel for WeaponDps / RangedDps / WeaponSpeed
-- (declared zero under rangedStatStick mode, mutually exclusive with
-- modeledWeapon). WeaponSkill remains refused everywhere.
local MODELED_WEAPON_ZERO = {
  WeaponDps = true,
  WeaponSpeed = true,
}
local RANGED_STAT_STICK_ZERO = {
  WeaponDps = true,
  RangedDps = true,
  WeaponSpeed = true,
}

local function wordClass(word, prof, level, am1, unmeasured, modeledWeapon, rangedStatStick)
  local pricedSet = prof.canBlock and PRICED_SHIELD or PRICED_BEAR
  if pricedSet[word] then return "priced" end
  if am1 then
    if prof.sof ~= nil and prof.sof[word] then
      if (level or 0) >= T.SOF.minLevel then return "priced" end
      return "zero"
    end
    if rangedStatStick then
      if prof.zero == ZERO_WARRIOR and RANGED_STAT_STICK_ZERO[word] then
        return "zero"
      end
    elseif modeledWeapon then
      if prof.sof ~= nil then
        if word == "WeaponDps" then return "zero" end
        if word == "WeaponSpeed" then
          if (level or 0) >= T.SOF.minLevel then return "priced" end
          return "zero"
        end
      elseif MODELED_WEAPON_ZERO[word] then
        return "zero"
      end
    end
    if prof.zero ~= nil and prof.zero[word] then return "zero" end
    if unmeasured and prof.unmeasured ~= nil and prof.unmeasured[word] then
      return "unmeasured"
    end
  end
  return nil
end

--- Public read of the same classification for one tank spec (used by the
--- specs; the judge uses the local above). `level` defaults to spec.level;
--- `mode` follows T.judge's optional fifth argument.
function T.wordClass(word, spec, level, mode)
  local prof = resolveProfile(spec)
  if prof == nil then return nil end
  local lv = num(level) and level or (type(spec) == "table" and num(spec.level) and spec.level or nil)
  local am1 = type(mode) == "table" and mode.am1 == true
  local unm = type(mode) == "table" and mode.unmeasured == true
  local rangedStatStick = type(mode) == "table" and (mode.rangedStatStick == true or mode.thrownStatStick == true)
  local mw = type(mode) == "table" and mode.modeledWeapon == true and not rangedStatStick
  return wordClass(word, prof, lv, am1, unm, mw, rangedStatStick)
end

-- Canonical print order for the ignored list: Tank.UNMEASURED_ORDER, an
-- unlisted word (cannot happen with the closed list) falls back to alphabetical.
local function unmeasuredLess(a, b)
  local ia, ib = UNMEASURED_INDEX[a], UNMEASURED_INDEX[b]
  if ia == nil and ib == nil then return a < b end
  if ia == nil then return false end
  if ib == nil then return true end
  return ia < ib
end

local function checkPair(cand, eq, prof, level, am1, unmeasured, modeledWeapon, rangedStatStick)
  local moved, unpriced = false, nil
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
          local cls = wordClass(word, prof, level, am1, unmeasured, modeledWeapon, rangedStatStick)
          if cls == nil then
            unpriced = unpriced or word          -- refused only
          elseif cls == "unmeasured" and not seenIgnored[word] then
            seenIgnored[word] = true
            ignored[#ignored + 1] = word
          end
          -- "priced": enters the deltas below; "zero": moved, contributes 0,
          -- does not refuse (margin 0 -> survival-neutral SIDEGRADE).
        end
      end
    end
  end
  if not moved then return "the pair moves nothing: there is no trade to arbitrate", "moves_nothing" end
  if unpriced ~= nil then
    return "the pair moves " .. unpriced .. ", which the tank survivability model does not price", "moves_unpriced"
  end
  if #ignored > 1 then table.sort(ignored, unmeasuredLess) end
  return nil, nil, ignored
end

-- ── Core finite-difference survivability output M(T) ──────────────────────
local function delta(cand, eq, word)
  local cv = (cand ~= nil and num(cand[word])) and cand[word] or 0
  if eq == nil then return cv end
  return cv - (num(eq[word]) and eq[word] or 0)
end

local ZERO_DELTA = {
  dStamina = 0, dArmor = 0, dArmorItem = 0, dBonusArmor = 0, dDefense = 0, dDodgePct = 0,
  dParryPct = 0, dBlockChancePct = 0, dBlock = 0, dAgi = 0, dStr = 0, dHP5 = 0,
  dSoFPerSwing = 0, dWeaponSpeed = 0,
}

local function buildCandDelta(cand, eq, soFActive, modeledWeapon)
  local dSoFPerSwing = 0
  if soFActive then
    local dSoFSpell = delta(cand, eq, "SpellPower") + delta(cand, eq, "HolyPower")
      + delta(cand, eq, "SpellDamage")
    dSoFPerSwing = T.SOF.slope * dSoFSpell
  end
  local dArmorItem = delta(cand, eq, "Armor")
  local dBonusArmor = delta(cand, eq, "BonusArmor")
  return {
    dStamina        = delta(cand, eq, "Stamina"),
    dArmor          = dArmorItem + dBonusArmor,
    dArmorItem      = dArmorItem,
    dBonusArmor     = dBonusArmor,
    dDefense        = delta(cand, eq, "Defense"),
    dDodgePct       = delta(cand, eq, "Dodge") / T.DODGE_RATING_PER_PCT,
    dParryPct       = delta(cand, eq, "Parry") / T.PARRY_RATING_PER_PCT,
    dBlockChancePct = delta(cand, eq, "BlockChance") / T.BLOCK_RATING_PER_PCT,
    dBlock          = delta(cand, eq, "Block"),
    dAgi            = delta(cand, eq, "Agility"),
    dStr            = delta(cand, eq, "Strength"),
    dHP5            = delta(cand, eq, "HP5"),
    dSoFPerSwing    = dSoFPerSwing,
    dWeaponSpeed    = (soFActive and modeledWeapon) and delta(cand, eq, "WeaponSpeed") or 0,
  }
end

local function combatActiveNow()
  if type(pkg) == "table" and type(pkg.InCombat) == "function" then
    local ok, v = pcall(pkg.InCombat)
    if not ok or v then return true end
  end
  local icl = rawget(_G, "InCombatLockdown")
  if type(icl) == "function" then
    local ok, v = pcall(icl)
    if not ok or v then return true end
  end
  local uac = rawget(_G, "UnitAffectingCombat")
  if type(uac) == "function" then
    local ok, v = pcall(uac, "player")
    if not ok or v then return true end
  end
  return false
end

local function armorMitigation(armor, attackerLevel, mitFn, playerLevel)
  if armor < 0 then armor = 0 end
  if (playerLevel == nil or attackerLevel == playerLevel) and type(mitFn) == "function" then
    local ok, m = pcall(mitFn, armor)
    if ok and not safeIsSecret(m) and num(m) and m >= 0 and m < 0.95 then
      return m
    end
  end
  -- ChestAdvisor binds totals.mitigation to playerLevel (ctx.levelOffset == 0).
  -- For dungeon (+2) and raid (+3) targets, query C_PaperDollInfo directly with
  -- attackerLevel before falling back to the Classic formula (audit T-10).
  if ((playerLevel ~= nil and attackerLevel ~= playerLevel) or type(mitFn) ~= "function")
    and not combatActiveNow() then
    local pdi = rawget(_G, "C_PaperDollInfo")
    local fn = type(pdi) == "table" and pdi.GetArmorEffectiveness or nil
    if type(fn) == "function" then
      local ok, m = pcall(fn, armor, attackerLevel)
      if ok and not safeIsSecret(m) and num(m) and m >= 0 and m < 0.95 then
        return m
      end
    end
  end
  local denom = armor + 400 + 85 * attackerLevel
  if denom <= 0 then return 0 end
  local m = armor / denom
  if m < 0 then m = 0 elseif m > 0.75 then m = 0.75 end
  return m
end

local function computeOutput(tk, prof, ctx, d, p, mitFn)
  p = p or {}
  local level = num(tk.level) and tk.level or 60
  local attackerLevel = level + ctx.levelOffset
  local hpPerSta = num(tk.hpPerStamina) and tk.hpPerStamina or T.DEFAULT_HP_PER_STAMINA

  local formArmorMult = 1.0
  local thickHideRank = 0
  local hotwRank = 0
  if prof.bearForm then
    formArmorMult = (level >= 40) and T.DIRE_BEAR_ARMOR_MULT or T.BEAR_ARMOR_MULT
    thickHideRank = num(tk.thickHideRank) and tk.thickHideRank or (level >= 10 and 3 or 0)
    hotwRank = num(tk.hotwRank) and tk.hotwRank
      or (level >= 39 and 5 or (level >= 35 and (level - 34) or 0))
  end

  local stamMult = 1 + T.HOTW_STAM_PER_RANK * hotwRank
  local hp = tk.hpMax + d.dStamina * stamMult * hpPerSta
  if hp <= 0 then return nil end

  -- Classic/Forever: +1 Agility also grants +2 Armor.
  -- B3-29: Bear/Dire Bear applies Thick Hide (per Defense above 5*level)
  -- BEFORE formArmorMult; BonusArmor is flat (post-form).
  local dArmorItem = d.dArmorItem ~= nil and d.dArmorItem or (d.dArmor or 0)
  local dBonusArmor = d.dBonusArmor or 0
  local dThickHideArmor = 0
  if thickHideRank > 0 then
    local defBefore = num(tk.defense) and tk.defense or (5 * level)
    local defAfter = defBefore + (d.dDefense or 0)
    dThickHideArmor = thickHideRank
      * (math.max(0, defAfter - 5 * level) - math.max(0, defBefore - 5 * level))
  end
  local armor = tk.armor + (dArmorItem + dThickHideArmor) * formArmorMult + dBonusArmor + d.dAgi * 2
  if armor < 0 then armor = 0 end
  local mit = armorMitigation(armor, attackerLevel, mitFn, level)
  local armorFactor = 1 - mit
  if armorFactor <= 0 then return nil end
  local ehBase = hp / armorFactor

  local defSkill = tk.defense + d.dDefense
  if defSkill < 1 then defSkill = 1 end

  -- Crit chance taken: 5.0 + 0.04 * (5 * attackerLevel - defSkill), floored at 0%
  -- Exact 440 cap vs L63 Raid Boss (5 * 63 = 315; 5.0 + 0.04*(315-440) = 0.0%).
  -- Boss crits hit for 2x damage and cut straight into burst-spike Effective Health,
  -- so critFactor penalizes both spike EH and sustained TTD.
  local critTakenPct = 5.0 + 0.04 * (5 * attackerLevel - defSkill)
  if critTakenPct < 0 then critTakenPct = 0 end
  local critSpikeWeight = p.critSpikeWeight or 1.60
  local critFactor = 1 + (critTakenPct / 100) * critSpikeWeight
  local eh = ehBase / critFactor

  -- Avoidance: Miss + Dodge + Parry (each +1 Defense adds 0.04% per available table roll)
  -- Agility -> Dodge: a TruthLayer-measured slope (tk.agiDodgeSlope, resolved
  -- in resolveTankSetup from totals.truth) replaces the declared per-level
  -- law; uncalibrated, the law is byte-identical to before.
  local dodgeScale = p.agiDodgeScale or 1.0
  local agiDodgeSlope
  if num(tk.agiDodgeSlope) and tk.agiDodgeSlope > 0 then
    agiDodgeSlope = tk.agiDodgeSlope * dodgeScale
  else
    local agiPerDodge = prof.agiPerDodge60 * (level / 60)
    if agiPerDodge < 1 then agiPerDodge = 1 end
    agiDodgeSlope = (1 / agiPerDodge) * dodgeScale
  end

  local baseMiss = 5.0 + 0.04 * (defSkill - 5 * attackerLevel)
  if baseMiss < 0 then baseMiss = 0 end
  local dodgePct = (num(tk.dodge) and tk.dodge or 0) + d.dDodgePct + d.dAgi * agiDodgeSlope + d.dDefense * 0.04
  if dodgePct < 0 then dodgePct = 0 end
  local parryPct = 0
  if prof.canParry then
    parryPct = (num(tk.parry) and tk.parry or 0) + d.dParryPct + d.dDefense * 0.04
    if parryPct < 0 then parryPct = 0 end
  end
  local avoidPct = baseMiss + dodgePct + parryPct
  if avoidPct > 85 then avoidPct = 85 end
  local avoidFactor = 1 - (avoidPct / 100)
  if avoidFactor <= 0 then return nil end

  -- Block mitigation (shield tanks only, gated on ohIsShield)
  local baseHasShield = (tk.baseOhIsShield ~= false)
  local hasShield
  if d.ohIsShield ~= nil then
    hasShield = (d.ohIsShield == true)
  else
    hasShield = baseHasShield
  end
  local blockFactor = 1.0
  if prof.canBlock and hasShield then
    local bcPct
    if not baseHasShield and (not num(tk.blockChance) or tk.blockChance <= 0) then
      bcPct = math.max(0, 5.0 + 0.04 * (defSkill - 5 * attackerLevel)) + d.dBlockChancePct
    else
      bcPct = (num(tk.blockChance) and tk.blockChance or 0) + d.dBlockChancePct + d.dDefense * 0.04
    end
    if bcPct < 0 then bcPct = 0 elseif bcPct > 100 then bcPct = 100 end
    local bv = (num(tk.blockValue) and tk.blockValue or 0) + d.dBlock + d.dStr * prof.strPerBV
    if bv < 0 then bv = 0 end
    local swing = ctx.swing60 * (level / 60) * (p.swingScale or 1.0)
    if swing < 20 then swing = 20 end
    local absorbed = bv / swing
    if absorbed > 0.50 then absorbed = 0.50 end
    blockFactor = 1 - (bcPct / 100) * absorbed
    if blockFactor <= 0.1 then blockFactor = 0.1 end
  end

  -- HP5 sustained-only credit (owner ruling, Jan 2, 2027, amended):
  -- measured tick rate HP5/5 HP/s (wowsims/forever PR #655), declared 60 s
  -- sustained window. Zero burst/spike credit: `eh` is untouched.
  local hp5Gain = (d.dHP5 or 0) * (T.HP5_SUSTAINED_WINDOW_SEC / 5)
  local ttdNum = eh + hp5Gain
  if not num(ttdNum) or ttdNum <= 0 then return nil end
  local hp5Factor = ttdNum / eh

  local absorbTerm = 1.0
  local ttd = ttdNum / (avoidFactor * blockFactor)
  -- Seal of Fury absorb (AM1): a damage-rate factor on TTD beside block,
  -- Paladin shield profiles level >= T.SOF.minLevel only (tk.soFActive),
  -- gated on ohIsShield (a shield is required).
  --   perSwing   = baseline per-swing absorb + d.dSoFPerSwing
  --   grantRate  = min(swings/s x uptime, 1 / boss swing interval)
  --   postDps    = (boss swing / interval) x avoidFactor x blockFactor
  --   absorbFrac = clamp(absorbDps / postDps, 0, absorbCap)
  if tk.soFActive and hasShield then
    local S = T.SOF
    local slopeScale = p.soFSlopeScale or 1
    local baseScale = p.soFBaseScale or 1
    local rateScale = p.soFRateScale or 1
    local bossInterval = S.bossSwingInterval * (p.soFBossIntervalScale or 1)
    local uptime = p.soFUptime or S.uptime
    local perSwing = tk.soFPerSwing * baseScale + d.dSoFPerSwing * slopeScale
    if perSwing < 0 then perSwing = 0 end
    local grantRate
    if tk.useWeaponSpeed == true and num(tk.weaponSpeed) and tk.weaponSpeed > 0 then
      local speed = tk.weaponSpeed + (d.dWeaponSpeed or 0)
      if not num(speed) or speed <= 0 then return nil end
      local meleeMissCap = (ctx.key == "raid" and 8) or (ctx.key == "dungeon" and 6) or 5
      local hitPct = num(tk.hit) and tk.hit or 0
      local miss = meleeMissCap - hitPct
      if miss < 0 then miss = 0 elseif miss > 100 then miss = 100 end
      local landProb = (100 - miss) / 100
      local swingsPerSec = landProb / speed
      grantRate = swingsPerSec * rateScale * uptime
    else
      grantRate = S.swingsPerSec * rateScale * uptime
    end
    local bossHitRate = 1 / bossInterval
    if grantRate > bossHitRate then grantRate = bossHitRate end
    local absorbDps = perSwing * grantRate
    local bossSwing = ctx.swing60 * (level / 60) * (p.swingScale or 1.0)
    if bossSwing < 20 then bossSwing = 20 end
    local postDps = (bossSwing / bossInterval) * avoidFactor * blockFactor
    local absorbFrac = 0
    if postDps > 0 then
      absorbFrac = absorbDps / postDps
      if absorbFrac < 0 then absorbFrac = 0 elseif absorbFrac > S.absorbCap then absorbFrac = S.absorbCap end
    end
    ttd = ttdNum / (avoidFactor * blockFactor * (1 - absorbFrac))
    absorbTerm = 1 / (1 - absorbFrac)
  end
  local wEH = p.ehWeight or prof.ehWeight
  if wEH < 0 then wEH = 0 elseif wEH > 1 then wEH = 1 end

  -- Geometric blend M = EH^wEH * TTD^(1 - wEH)
  local M = (eh ^ wEH) * (ttd ^ (1 - wEH))
  if not num(M) or M <= 0 then return nil end

  -- Decomposed factor contributions (higher = better) for exact log-ratio attribution
  local surviveWeight = 1 - wEH
  return M, {
    hpTerm      = hp,
    armorTerm   = 1 / armorFactor,
    defenseTerm = 1 / critFactor,
    avoidTerm   = 1 / (avoidFactor ^ surviveWeight),
    blockTerm   = 1 / (blockFactor ^ surviveWeight),
    absorbTerm  = absorbTerm ^ surviveWeight,
    hp5Term     = hp5Factor ^ surviveWeight,
    eh = eh, ttd = ttd, critTakenPct = critTakenPct,
  }
end

local function perturbations(tk, prof, d)
  local pt = T.PERTURB
  local out = {
    { name = "EH vs avoidance weight (EH-heavy)",       p = { ehWeight = prof.ehWeight + pt.ehWeightDelta } },
    { name = "EH vs avoidance weight (avoidance-heavy)", p = { ehWeight = prof.ehWeight - pt.ehWeightDelta } },
  }
  if d.dDefense ~= 0 then
    out[#out + 1] = { name = "crit spike risk low",  p = { critSpikeWeight = pt.critSpikeLow } }
    out[#out + 1] = { name = "crit spike risk high", p = { critSpikeWeight = pt.critSpikeHigh } }
  end
  local baseHasShield = (tk.baseOhIsShield ~= false)
  local shieldChanged = (d.ohIsShield ~= nil) and ((d.ohIsShield == true) ~= baseHasShield)
  if prof.canBlock and (shieldChanged or d.dBlock ~= 0 or d.dBlockChancePct ~= 0 or d.dStr ~= 0 or d.dDefense ~= 0) then
    out[#out + 1] = { name = "boss swing +25%", p = { swingScale = 1 + pt.swingScale } }
    out[#out + 1] = { name = "boss swing -25%", p = { swingScale = 1 - pt.swingScale } }
  end
  local level = num(tk.level) and tk.level or 60
  if d.dAgi ~= 0 and num(tk.agiDodgeSlope) and tk.agiDodgeSlope > 0 then
    local meas = pt.agiDodgeMeasured or 0.02
    out[#out + 1] = { name = "Agi->Dodge measured residual +2%", p = { agiDodgeScale = 1 + meas } }
    out[#out + 1] = { name = "Agi->Dodge measured residual -2%", p = { agiDodgeScale = 1 - meas } }
  elseif d.dAgi ~= 0 and level ~= 60 then
    out[#out + 1] = { name = "Agi->Dodge level extrapolation +30%", p = { agiDodgeScale = 1 + pt.levelScale } }
    out[#out + 1] = { name = "Agi->Dodge level extrapolation -30%", p = { agiDodgeScale = 1 - pt.levelScale } }
  end
  -- Seal of Fury perturbations (AM1, design §5.2): one at a time through the
  -- same computeOutput path, when the pair moves a spell-power word, weapon speed, or shield state.
  if tk.soFActive and (shieldChanged or d.dSoFPerSwing ~= 0 or (d.dWeaponSpeed or 0) ~= 0) then
    out[#out + 1] = { name = "SoF slope -50%", p = { soFSlopeScale = pt.soFSlopeLow } }
    out[#out + 1] = { name = "SoF slope +50%", p = { soFSlopeScale = pt.soFSlopeHigh } }
    out[#out + 1] = { name = "SoF swing rate x0.6", p = { soFRateScale = pt.soFRateLow } }
    out[#out + 1] = { name = "SoF swing rate x1.4", p = { soFRateScale = pt.soFRateHigh } }
    out[#out + 1] = { name = "SoF boss cadence x0.75", p = { soFBossIntervalScale = pt.soFBossLow } }
    out[#out + 1] = { name = "SoF boss cadence x1.25", p = { soFBossIntervalScale = pt.soFBossHigh } }
    out[#out + 1] = { name = "SoF uptime 0.7", p = { soFUptime = pt.soFUptime } }
    if tk.soFFromReference then
      out[#out + 1] = { name = "SoF rank base +30%", p = { soFBaseScale = 1 + pt.soFBaseDelta } }
      out[#out + 1] = { name = "SoF rank base -30%", p = { soFBaseScale = 1 - pt.soFBaseDelta } }
    end
  end
  return out
end

local function evaluateContext(tk, prof, ctx, candD, zeroD, mitFn)
  local c0, cp = computeOutput(tk, prof, ctx, candD, nil, mitFn)
  local e0, ep = computeOutput(tk, prof, ctx, zeroD, nil, mitFn)
  if c0 == nil or e0 == nil then return nil end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil end

  local band, worst = 0, nil
  for _, item in ipairs(perturbations(tk, prof, candD)) do
    local c = computeOutput(tk, prof, ctx, candD, item.p, mitFn)
    local e = computeOutput(tk, prof, ctx, zeroD, item.p, mitFn)
    if c ~= nil and e ~= nil then
      local spread = math.abs((c - e) / e - margin)
      if spread > 1e-12 and spread > band then band, worst = spread, item.name end
    end
  end

  local decisive = math.abs(margin) > band and math.abs(margin) > T.FLOOR
  local state = "SIDEGRADE"
  if decisive then
    state = (margin > 0) and "UPGRADE" or "NOT_UPGRADE"
  end
  return {
    context = ctx.key, margin = margin, band = band, bandSource = worst,
    state = state, decisive = decisive,
    cp = cp, ep = ep,
  }
end

local function drivingTerm(cp, ep)
  local axes = {
    { "health",    math.abs(math.log(cp.hpTerm / ep.hpTerm)) },
    { "armor",     math.abs(math.log(cp.armorTerm / ep.armorTerm)) },
    { "defense",   math.abs(math.log(cp.defenseTerm / ep.defenseTerm)) },
    { "avoidance",    math.abs(math.log(cp.avoidTerm / ep.avoidTerm)) },
    { "block",        math.abs(math.log(cp.blockTerm / ep.blockTerm)) },
    { "absorb",       math.abs(math.log(cp.absorbTerm / ep.absorbTerm)) },
    { "regeneration", math.abs(math.log((cp.hp5Term or 1) / (ep.hp5Term or 1))) },
  }
  local bestName, bestVal = "health", -1
  for _, a in ipairs(axes) do
    if a[2] > bestVal then bestName, bestVal = a[1], a[2] end
  end
  return bestName
end

local function formatReason(verdict, ctx, driving, flip)
  local label = ctx.label .. " tank survivability"
  local flipNote = ""
  if type(flip) == "table" then
    local fword = (flip.state == "UPGRADE") and "an upgrade" or "not an upgrade"
    flipNote = " It reads as " .. fword .. " for "
      .. T.CONTEXTS[flip.context].label:lower() .. " tank survivability."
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

-- Truth Layer Agi->Dodge slope: a caller-injected snapshot value wins, then
-- the zero-vendored-edit totals.truth injection (ChestAdvisor._totals), then
-- a flat totals field. Secret values fail closed to nil.
local function resolveAgiDodgeSlope(tk, totals)
  if type(tk) == "table" and not safeIsSecret(tk.agiDodgeSlope)
    and num(tk.agiDodgeSlope) and tk.agiDodgeSlope > 0 then
    return tk.agiDodgeSlope
  end
  local truth = type(totals) == "table" and totals.truth or nil
  if type(truth) == "table" and not safeIsSecret(truth.agiDodgeSlope)
    and num(truth.agiDodgeSlope) and truth.agiDodgeSlope > 0 then
    return truth.agiDodgeSlope
  end
  if type(totals) == "table" and not safeIsSecret(totals.agiDodgeSlope)
    and num(totals.agiDodgeSlope) and totals.agiDodgeSlope > 0 then
    return totals.agiDodgeSlope
  end
  return nil
end

local function resolveTankSetup(spec, totals, am1)
  local prof = resolveProfile(spec)
  if prof == nil then return nil, nil, nil, nil, nil, "spec is not a tank profile", "not_tank_spec" end

  local tk, tWhy, tCause = resolveTankTotals(spec, totals)
  if tk == nil then return nil, nil, nil, nil, nil, tWhy, tCause end

  local effTk = {}
  for k, v in pairs(tk) do effTk[k] = v end
  if num(spec.playerDefense) then effTk.defense = spec.playerDefense end
  if effTk.level == nil then
    effTk.level = num(totals.level) and totals.level or (num(spec.level) and spec.level or 60)
  end
  if effTk.hpPerStamina == nil and num(totals.hpPerStamina) then
    effTk.hpPerStamina = totals.hpPerStamina
  end
  effTk.agiDodgeSlope = resolveAgiDodgeSlope(tk, totals)

  -- Seal of Fury baseline (AM1, design §5.2): only for a PALADIN shield
  -- profile at or above the seal's training level. Live pools come from the
  -- tank snapshot (ReadTotals spellPower/bonusHealing); when either is absent
  -- the declared reference pool at this level stands in.
  local lv = num(effTk.level) and effTk.level or 60
  if prof.bearForm then
    local th = num(spec.thickHideRank) and math.floor(spec.thickHideRank) or (lv >= 10 and 3 or 0)
    if th < 0 then th = 0 elseif th > 3 then th = 3 end
    local hotw = num(spec.hotwRank) and math.floor(spec.hotwRank)
      or (lv >= 39 and 5 or (lv >= 35 and (lv - 34) or 0))
    if hotw < 0 then hotw = 0 elseif hotw > 5 then hotw = 5 end
    effTk.thickHideRank = th
    effTk.hotwRank = hotw
  end
  if am1 and prof.sof ~= nil and lv >= T.SOF.minLevel then
    local sp = num(effTk.spellPower) and effTk.spellPower
      or (T.SOF.refSpellPowerAt47 * lv / 47)
    local heal = num(effTk.bonusHealing) and effTk.bonusHealing
      or (T.SOF.refHealingAt47 * lv / 47)
    local fromRef = not num(effTk.spellPower)
    effTk.soFActive = true
    effTk.soFFromReference = fromRef
    effTk.soFSpellPower = sp
    effTk.soFHealing = heal
    effTk.soFPerSwing = T.soFValue(sp, heal, T.SOF.healConversion)
  end

  local mitFn = type(totals.mitigation) == "function" and totals.mitigation or nil
  local ctxKey = (type(spec.context) == "string" and T.CONTEXTS[spec.context]) and spec.context or "leveling"
  local ctx = T.CONTEXTS[ctxKey]
  return prof, effTk, mitFn, ctxKey, ctx, nil, nil
end

--- Prepare a cached counterfactual tank survivability scorer (Best in Bags v2).
--- Resolves profile, totals, SoF baseline, and baseline M once so candidate
--- stat-deltas can be scored and band-evaluated directly.
function T.prepareScorer(spec, totals, mode)
  local am1 = type(mode) == "table" and mode.am1 == true
  local rangedStatStick = type(mode) == "table" and (mode.rangedStatStick == true or mode.thrownStatStick == true)
  local modeledWeapon = type(mode) == "table" and mode.modeledWeapon == true and not rangedStatStick
  local prof, effTk, mitFn, ctxKey, ctx, why, cause = resolveTankSetup(spec, totals, am1)
  if prof == nil then return nil, why, cause end

  effTk.baseOhIsShield = (type(mode) ~= "table" or mode.baseOhIsShield ~= false)

  if modeledWeapon and effTk.soFActive then
    effTk.weaponSpeed = (type(mode.wornWeapon) == "table" and num(mode.wornWeapon.speed) and mode.wornWeapon.speed > 0)
      and mode.wornWeapon.speed or effTk.weaponSpeed
    if not num(effTk.weaponSpeed) or effTk.weaponSpeed <= 0 then
      return nil, "tank totals are incomplete: weaponSpeed is required for Paladin modeled weapons", "incomplete_totals"
    end
    effTk.useWeaponSpeed = true
  end

  local baseM, baseMeta = computeOutput(effTk, prof, ctx, ZERO_DELTA, nil, mitFn)
  if baseM == nil or not num(baseM) or baseM <= 0 then
    return nil, "the tank model could not produce a positive output", "no_output"
  end

  local pricedSet = prof.canBlock and PRICED_SHIELD or PRICED_BEAR
  local pricedWords = {}
  for w in pairs(pricedSet) do pricedWords[w] = true end
  if effTk.soFActive and prof.sof ~= nil then
    for w in pairs(prof.sof) do pricedWords[w] = true end
    if modeledWeapon then pricedWords.WeaponSpeed = true end
  end

  local baseByPerturb = {}
  local function getPerturbedBase(item)
    local cached = baseByPerturb[item.name]
    if cached == nil then
      local e = computeOutput(effTk, prof, ctx, ZERO_DELTA, item.p, mitFn)
      cached = (e ~= nil and num(e) and e > 0) and e or false
      baseByPerturb[item.name] = cached
    end
    return cached or nil
  end

  local function deltaFromNet(netStatDelta)
    local net = type(netStatDelta) == "table" and netStatDelta or nil
    local candD = buildCandDelta(net or {}, nil, effTk.soFActive, modeledWeapon)
    if net ~= nil and type(net._weaponCfg) == "table" and net._weaponCfg.ohIsShield ~= nil then
      candD.ohIsShield = (net._weaponCfg.ohIsShield == true)
    else
      candD.ohIsShield = effTk.baseOhIsShield
    end
    return candD
  end

  local function scoreDelta(netStatDelta)
    return computeOutput(effTk, prof, ctx, deltaFromNet(netStatDelta), nil, mitFn)
  end

  local function evaluateDelta(netStatDelta)
    local candD = deltaFromNet(netStatDelta)
    local c0, cp = computeOutput(effTk, prof, ctx, candD, nil, mitFn)
    if c0 == nil then
      return nil, "the tank model could not produce a positive output", "no_output"
    end
    local margin = (c0 - baseM) / baseM
    if not num(margin) then
      return nil, "the tank model could not produce a positive output", "no_output"
    end

    local band, bandSource = 0, nil
    local minMargin, minSource = margin, "nominal"
    local maxMargin, maxSource = margin, "nominal"
    for _, item in ipairs(perturbations(effTk, prof, candD)) do
      local c = computeOutput(effTk, prof, ctx, candD, item.p, mitFn)
      local e = getPerturbedBase(item)
      if c ~= nil and e ~= nil then
        local m = (c - e) / e
        if num(m) then
          local spread = math.abs(m - margin)
          if spread > 1e-12 and spread > band then band, bandSource = spread, item.name end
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
    model = "tank",
    context = ctxKey,
    baseM = baseM,
    baseMeta = baseMeta,
    pricedWords = pricedWords,
    scoreDelta = scoreDelta,
    evaluateDelta = evaluateDelta,
  }
end

--- Pure counterfactual tank survivability judge.
--- Returns `{ model="tank", state, reason, driving, margin, band, context, confidence }`
--- or `nil, why, cause` when refused.
---
--- `mode` is the optional fifth argument (AM1, spec §12.2). With it omitted
--- (every shipped caller keeps the four-argument call) behaviour is exactly
--- today's: only PRICED_SHIELD / PRICED_BEAR are priced and there is no Seal
--- of Fury term. With `mode.am1 == true` the AM1 survival word classes and the
--- SoF absorb term are in force (PALADIN shield profiles with `sof`; the
--- WARRIOR shield and DRUID bear profiles carry the P1 zero columns and no
--- `sof`; shadow-only).
function T.judge(candStats, eqStats, spec, totals, mode)
  local am1 = type(mode) == "table" and mode.am1 == true
  local unmeasured = type(mode) == "table" and mode.unmeasured == true
  local rangedStatStick = type(mode) == "table" and (mode.rangedStatStick == true or mode.thrownStatStick == true)
  local modeledWeapon = type(mode) == "table" and mode.modeledWeapon == true and not rangedStatStick
  local prof, effTk, mitFn, ctxKey, ctx, why, cause = resolveTankSetup(spec, totals, am1)
  if prof == nil then return nil, why, cause end

  local cand = type(candStats) == "table" and candStats or {}
  local eq   = type(eqStats)   == "table" and eqStats   or {}

  local pWhy, pCause, pIgnored = checkPair(cand, eq, prof, effTk.level, am1, unmeasured, modeledWeapon, rangedStatStick)
  if pWhy ~= nil then return nil, pWhy, pCause end

  if modeledWeapon and effTk.soFActive then
    effTk.weaponSpeed = (num(eq.WeaponSpeed) and eq.WeaponSpeed > 0) and eq.WeaponSpeed or effTk.weaponSpeed
    if not num(effTk.weaponSpeed) or effTk.weaponSpeed <= 0 then
      return nil, "tank totals are incomplete: weaponSpeed is required for Paladin modeled weapons", "incomplete_totals"
    end
    effTk.useWeaponSpeed = true
  end

  local candD = buildCandDelta(cand, eq, effTk.soFActive, modeledWeapon)
  local verdict = evaluateContext(effTk, prof, ctx, candD, ZERO_DELTA, mitFn)
  if verdict == nil then
    return nil, "the tank model could not produce a positive output", "no_output"
  end

  local byContext, flip = {}, nil
  for _, key in ipairs(T.CONTEXT_ORDER) do
    local v = (key == ctxKey) and verdict or evaluateContext(effTk, prof, T.CONTEXTS[key], candD, ZERO_DELTA, mitFn)
    if v ~= nil then
      byContext[key] = v
      if flip == nil and v.decisive and verdict.decisive and (v.margin > 0) ~= (verdict.margin > 0) then
        flip = { context = key, state = v.state, margin = v.margin }
      end
    end
  end

  local driving = drivingTerm(verdict.cp, verdict.ep)
  local reason = formatReason(verdict, ctx, driving, flip)
  local confidence = (effTk.level == 60) and "model" or "low"
  local out = {
    model = "tank",
    state = verdict.state,
    reason = reason,
    driving = driving,
    margin = verdict.margin,
    band = verdict.band,
    bandSource = verdict.bandSource,
    decisive = verdict.decisive,
    context = ctxKey,
    confidence = confidence,
    byContext = byContext,
    flip = flip,
    buffed = totals.buffed == true,
  }
  -- S5: the ignored words ride the result ONLY when the caller asked for the
  -- unmeasured class (TankAuthority). Without the flag the table is today's.
  if unmeasured then out.ignored = pIgnored or {} end
  return out
end

-- Register cleanly into Verdict.models (zero edits to vendored files!)
local function registerWithVerdict()
  local V = rawget(_G, "Verdict")
  if type(V) ~= "table" then return end
  if type(V.registerModel) == "function" then
    pcall(V.registerModel, T)
  else
    V.models = V.models or {}
    local found = false
    for _, m in ipairs(V.models) do
      if m == T or (type(m) == "table" and m.name == T.name) then found = true break end
    end
    if not found then V.models[#V.models + 1] = T end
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
      "UPDATE_SHAPESHIFT_FORM",
    },
    unitEvents = { "UNIT_STATS", "UNIT_MAXHEALTH", "UNIT_ATTACK_SPEED" },
    onLoaded = registerWithVerdict,
    onEvent = function()
      if not inCombat() then T._cachedTank = nil end
    end,
  })
end

return T
