-- MightiePack / Models / Caster — Caster DPS Counterfactual Arbitration Model.
--
-- Phase 3 PR #3: extends Touchstone's finite-difference + parameter-uncertainty
-- error-band methodology to all 5 caster DPS classes / 9 profiles:
--   * Shaman:  elemental (Nature + Fire)
--   * Druid:   balance (Arcane + Nature)
--   * Mage:    arcane, fire, frost
--   * Warlock: affliction, demonology, destruction
--   * Priest:  shadow
--
-- Closed-form finite-difference spell throughput model:
--   EffSP(T)     = spellPower + dSpellPower + dSpellDamage + sum(dSchool * schoolShare)
--                  + dInt * intMult * spPerInt
--   HitDmg(T)    = baseDmg(level) + EffSP(T) * coeff
--   HitFactor(T) = (100 - clamp(baseMiss(ctx) - spellHit%, 0, 99)) / 100
--                  (no irreducible resist floor; 17% raid spell-hit cap vs L63 boss; 6% dungeon; 4% leveling)
--   CritFactor(T)= 1 + (critPct / 100) * (critMult - 1)
--                  (Intellect adds dInt / intPerCrit to critPct; DoT ticks and
--                  channels crit in Forever 1.60.1, so the WHOLE mix takes crit)
--   HasteFactor(T)= 1 + (hastePct / 100) * hasteEff * (1 - dotFrac)
--                  (haste does not speed DoT ticks, DoT durations or channels)
--   M(T)         = (HitDmg(T) / castTime) * HitFactor(T) * CritFactor(T) * HasteFactor(T)
--   margin       = (M(T') - M(T)) / M(T)
--
-- Fail-closed honesty:
--   * Sustain/resistance/non-caster stats (Spirit, MP5, SpellPenetration, Healing,
--     Defense, Strength, Agility, AttackPower, off-school spell power) are NOT
--     priced by a pure throughput model and are refused (`moves_unpriced`), so
--     sustain-vs-DPS or off-school pairs stay honest TRADE_OFFs.
--   * Out-of-combat live reader (`ReadTotals`) screens every return with issecretvalue
--     and returns the cached snapshot during combat lockdown.
--   * Plugs directly into `Verdict.models` with ZERO edits to vendored files.

local _, pkg = ...

local C = {}
C.name = "caster"
C.ENABLED = true
C.FLOOR = 0.01

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.Caster = C
end

-- ── Class / spec caster profiles ──────────────────────────────────────────
-- primarySchool: WoW spell school ID (2=Holy, 3=Fire, 4=Nature, 5=Frost, 6=Shadow, 7=Arcane).
-- schools: share of spec DPS scaling with each school-specific spell power stat.
-- baseDmg60: representative L60 main nuke unbuffed average base damage.
-- coeff: effective spell-power coefficient per cast.
-- castTime: representative cast time in seconds.
-- critMult: effective spell crit damage multiplier (1.5 base; 2.0 with Ele Fury
-- [rank-aware 0..1], Vengeance, Arcane Mind [rank-aware 0..5, also intMult
-- 1.00..1.10], Ice Shards [rank-aware 0..5], Shadowform [rank-aware 0..1],
-- Ruin / Pandemic 3/3 + Ruin 5/5; 2.10 Ignite [rank-aware 0..5, pack modelling
-- choice 2.00 + 0.02*r so rank 0 reads 2.00, not 1.50]). When no explicit
-- rank arrives on spec, each profile falls back to its baked default below.
-- dotFrac: fraction of DPS from DoT ticks/durations and channels, which haste
-- does not speed (Affliction, Shadow). DoT ticks DO crit in Forever 1.60.1
-- (Pandemic / Ruin), so crit applies to the whole mix (audit 2026-12-15, F-D1).
-- intPerCrit60: Intellect per 1% Spell Crit at level 60 (scales linearly with level/60).
C.SPEC_PROFILES = {
  SHAMAN = {
    elemental = {
      primarySchool = 4,
      schools = { NaturePower = 0.80, FirePower = 0.20 },
      baseDmg60 = 460, coeff = 0.857, castTime = 2.0,
      critMult = 2.00, dotFrac = 0.05, intPerCrit60 = 59.2,
    },
  },
  DRUID = {
    balance = {
      primarySchool = 7,
      schools = { ArcanePower = 0.65, NaturePower = 0.35 },
      baseDmg60 = 540, coeff = 0.90, castTime = 2.5,
      critMult = 1.95, dotFrac = 0.15, intPerCrit60 = 59.9,
    },
  },
  MAGE = {
    -- B3-16/19/20 (D-7 template defaults): Arcane Blast scales generic SP off
    -- Intellect (12%/stack, up to 4 stacks = 48%); Arcane Mind 5/5 adds +10% Int
    -- (intMult = 1.10) and lifts critMult to 2.00.
    arcane = {
      primarySchool = 7,
      schools = { ArcanePower = 0.72, FirePower = 0.28 },
      baseDmg60 = 480, coeff = 0.85, castTime = 2.2,
      critMult = 2.00, dotFrac = 0.05, intPerCrit60 = 59.5,
      spPerInt = 0.36, spPerIntLow = 0.24, spPerIntHigh = 0.48, intMult = 1.10,
    },
    -- B3-17/19/20 (D-7 template defaults): Fire weaves ~1-stack Arcane Blast
    -- (12% generic SP/Int) and carries Ignite 5/5 (critMult = 2.10).
    fire = {
      primarySchool = 3,
      schools = { FirePower = 0.82, ArcanePower = 0.18 },
      baseDmg60 = 680, coeff = 1.00, castTime = 3.0,
      critMult = 2.10, dotFrac = 0.05, intPerCrit60 = 59.5,
      spPerInt = 0.12, spPerIntLow = 0.00, spPerIntHigh = 0.18,
    },
    -- B3-18: Frost damage is pure Frost (Verdict half lives separately).
    frost = {
      primarySchool = 5,
      schools = { FrostPower = 1.00 },
      baseDmg60 = 535, coeff = 0.814, castTime = 2.5,
      critMult = 2.00, dotFrac = 0.00, intPerCrit60 = 59.5,
    },
  },
  WARLOCK = {
    affliction = {
      primarySchool = 6,
      schools = { ShadowPower = 1.00 },
      baseDmg60 = 560, coeff = 0.90, castTime = 2.5,
      -- critMult 2.00 (audit 2026-12-15, F-D1 R-1): the raid build runs
      -- Pandemic 3/3 (doubles the crit bonus on Corruption, Bane of Agony,
      -- Bane of Doom, Drain Soul, Drain Life, Siphon Life and Wrack) plus
      -- Ruin 5/5 (Shadow Bolt / Immolate) — "make almost every crit deal
      -- double damage" (captured Wowhead Affliction notes, 2026-11-11).
      -- The old 1.55 was hidden behind the Classic DoT discount; with DoT
      -- ticks critting it undervalued crit by roughly 45%.
      critMult = 2.00, dotFrac = 0.45, intPerCrit60 = 60.6,
    },
    demonology = {
      primarySchool = 6,
      schools = { ShadowPower = 0.70, FirePower = 0.30 },
      baseDmg60 = 540, coeff = 0.857, castTime = 2.5,
      critMult = 1.90, dotFrac = 0.20, intPerCrit60 = 60.6,
    },
    destruction = {
      primarySchool = 3,
      schools = { FirePower = 0.65, ShadowPower = 0.35 },
      baseDmg60 = 560, coeff = 0.857, castTime = 2.5,
      critMult = 2.00, dotFrac = 0.10, intPerCrit60 = 60.6,
    },
  },
  PRIEST = {
    -- Shadowform (Forever 1.60.1): +10% Shadow damage and +100% crit damage.
    -- The crit half is priced in the profile below (critMult = 2.00). The
    -- +10% damage half is deliberately NOT a term: this model answers with a
    -- ratio between two items under identical totals, and this profile's
    -- spell output is 100% Shadow (schools share 1.00), so a flat x1.10
    -- multiplies candidate and equipped alike and cancels in the margin,
    -- the band and the scorer's ratio to base. It would NOT cancel in wand
    -- mode, where Shoot DPS is not Shadow damage and enters M as a weighted
    -- addend -- a further reason it stays out rather than being applied to
    -- the spell component alone. Baked assumption, as with every talent
    -- assumption in this file (the comparator sees no talents): the shadow
    -- profile is judged in Shadowform. Out-of-form healing is the Healer
    -- model's surface, not this profile's.
    shadow = {
      primarySchool = 6,
      schools = { ShadowPower = 1.00 },
      baseDmg60 = 500, coeff = 0.80, castTime = 2.5,
      critMult = 2.00, dotFrac = 0.55, intPerCrit60 = 59.5,
    },
  },
}

-- Context target-level spell miss rates — these ARE the Forever 1.60.1 caps
-- (no irreducible resist floor; Verdict.WEIGHTS and the live client agree).
-- Leveling (L+0): 4% miss -> 4% spell hit cap.
-- Dungeon  (L+2): 6% miss -> 6% spell hit cap.
-- Raid     (L+3): 17% miss -> 17% spell hit cap.
C.CONTEXTS = {
  leveling = { key = "leveling", label = "Leveling", baseMiss = 4.0  },
  dungeon  = { key = "dungeon",  label = "Dungeon",  baseMiss = 6.0  },
  raid     = { key = "raid",     label = "Raid",     baseMiss = 17.0 },
}
C.CONTEXT_ORDER = { "leveling", "dungeon", "raid" }

-- Parser rating units matching Verdict.statTable (Verdict.lua).
C.HIT_RATING_PER_PCT   = 10
C.CRIT_RATING_PER_PCT  = 14
C.HASTE_RATING_PER_PCT = 10

C.PERTURB = {
  baseDmgScale    = 0.20, -- +/-20% representative spell base damage / rank spread
  critMultDelta   = 0.15, -- +/-0.15 effective crit damage multiplier
  dotFracDelta    = 0.15, -- +/-0.15 haste-inert DoT/channel share on DoT-bearing specs
  hasteEffLow     = 0.75, -- instant casts / GCD floor partially reduce haste scaling
  hasteEffHigh    = 1.00, -- pure cast-time scaling
  schoolDelta     = 0.15, -- +/-15% school split on multi-school casters
  levelScale      = 0.30, -- +/-30% sub-60 spell rank & Int->Crit extrapolation
  intCritMeasured = 0.02, -- +/-2% residual measurement floor when intCritSlope is TruthLayer-calibrated
}

-- A7(d) Phase 2: wands are owned on wand-using caster classes only (MAGE,
-- WARLOCK, PRIEST). Declared Shoot DPS share per context (Spell Power adds
-- zero to Shoot damage per Blizzard beta note / Dec 9 hotfix).
C.WAND_CLASSES = { MAGE = true, WARLOCK = true, PRIEST = true }
C.WAND_SHARE = { leveling = 0.25, dungeon = 0.05, raid = 0.02 }

local GENERIC_PRICED = {
  SpellPower = true,
  SpellDamage = true,
  Hit = true,
  Crit = true,
  Haste = true,
  Intellect = true,
}

-- WandDps is a caster stat the model cannot turn into throughput on its own,
-- but it rides wands that also carry SpellPower/Crit/Intellect. Refusing the
-- pair outright (`moves_unpriced: WandDps`) made every wand unjudgeable, so
-- the wand's weapon DPS is treated as survival-class noise: the caster half
-- decides, exactly as a Stamina rider does on armour.
local SURVIVAL_WORDS = {
  Stamina = true,
  Armor = true,
  WandDps = true,
}

local SCHOOL_WORDS = {
  "ArcanePower", "FirePower", "FrostPower", "NaturePower", "ShadowPower",
}

-- ── S3 caster authority (design 2026-12-17 §5.1, §9) ─────────────────────────
-- WEAPON_WORDS — the four weapon words A7(d) keeps out of scope. Under the
-- authority's mode they are REFUSED (the pair falls back to the ladder with
-- the A3 sentence); the 4-arg path keeps its own rules (WandDps stays
-- survival-class noise for a weapon swap).
C.WEAPON_WORDS = {
  WeaponDps = true,
  WeaponSpeed = true,
  WeaponSkill = true,
  WandDps = true,
}

-- A7(d) Phase 0: the two melee/staff damage-rate words that are declared zero
-- on Caster stat-stick weapon slots (16/17). WeaponSkill and WandDps stay
-- REFUSED even under statStick mode.
local STAT_STICK_WEAPON_WORDS = {
  WeaponDps = true,
  WeaponSpeed = true,
}

-- UNMEASURED — a word the caster model has NO term for and cannot call a
-- declared zero. Under `mode.unmeasured == true` the model ignores the word
-- and the authority NAMES it on the verdict line (guardrail 2: no silent
-- judging); it never blocks a pair. A CLOSED 44-word list — every KNOWN
-- non-weapon word the caster does not price generically — so the weapon
-- family (C.WEAPON_WORDS) and any word not listed here stay REFUSED
-- (fail-closed, A7(d)). Precedence: PRICED > UNMEASURED > REFUSED.
-- The six school-power words are IN this list: they are priced only for the
-- profiles whose `schools` split names them; off-school they are a declared
-- zero and get named (F6).
-- Canonical order below is also the print order of the authority's tail.
local UNMEASURED_ORDER = {
  "Strength", "Agility", "Stamina", "Spirit", "Armor",
  "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "Parry",
  "HP5", "MP5", "Expertise", "ExpertiseRating", "SpellPenetration",
  "Healing",
  "HolyPower", "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "AttackPower", "RangedAttackPower", "FeralAttackPower",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance", "ShadowResistance", "ArcaneResistance",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting", "Alchemy", "Blacksmithing",
  "Leatherworking", "Tailoring", "Engineering",
}
local UNMEASURED = {}
local UNMEASURED_INDEX = {}
for i, w in ipairs(UNMEASURED_ORDER) do
  UNMEASURED[w] = true
  UNMEASURED_INDEX[w] = i
end
C.UNMEASURED_ORDER = UNMEASURED_ORDER
C.UNMEASURED = UNMEASURED

-- A5 three-state stamp (design §9): every constant on this sheet is DECLARED —
-- nothing in the caster model is measured on live characters; the character's
-- own totals are inputs, not a calibration.
C.STAMP = {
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
    "spec profiles (9)", "contexts (leveling/dungeon/raid)", "perturbations",
    "rating units (Hit 10, Crit 14, Haste 10 per 1%)",
    "wand Shoot share (leveling/dungeon/raid)",
  },
  source = "S3 caster design §9 (2026-12-17): Caster.lua SPEC_PROFILES / CONTEXTS / PERTURB are declared constants",
  note = "formula-derived from a declared sheet: no cell is measured on live characters; the character's totals are inputs",
}

-- Canonical print order for the ignored list: C.UNMEASURED_ORDER; an unlisted
-- word sorts last (nothing reaches here with an unlisted word under the flag).
local function unmeasuredLess(a, b)
  local ia, ib = UNMEASURED_INDEX[a], UNMEASURED_INDEX[b]
  if ia == nil and ib == nil then return a < b end
  if ia == nil then return false end
  if ib == nil then return true end
  return ia < ib
end

local function safeIsSecret(v)
  if v == nil then return false end
  local fn = rawget(_G, "issecretvalue")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn, v)
  return ok and res == true
end

local function num(v)
  if safeIsSecret(v) then return false end
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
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
  local byClass = C.SPEC_PROFILES[spec.class]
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

--- True when this model owns the given spec (all 5 caster DPS classes / 9 profiles).
function C.applies(spec)
  local prof = resolveProfile(spec)
  return prof ~= nil
end

--- The caster profile this spec resolves to (S3 design D1/D8): the model's own
--- profile resolution. Returns `profile, weightsKey` (both nil for a spec that
--- is not one of the 9 caster DPS profiles).
function C.profileFor(spec)
  local prof, key = resolveProfile(spec)
  if prof == nil then return nil, nil end
  return prof, key
end

-- ── Out-of-combat live caster totals reader ───────────────────────────────
C._cachedCaster = nil

--- Read live caster DPS totals out of combat (pcall + issecretvalue).
--- Returns `{ spellPower, crit, hit, haste, level }` or nil.
function C.ReadTotals(spec)
  if inCombat() then return C._cachedCaster end
  local prof = resolveProfile(spec)
  local school = type(prof) == "table" and prof.primarySchool or 7

  local secret = false
  local function cleanNum(v)
    if safeIsSecret(v) then secret = true; return nil end
    if num(v) then return v end
    return nil
  end

  local spellPower = nil
  local spFn = rawget(_G, "GetSpellBonusDamage")
  if type(spFn) == "function" then
    local ok, sp = pcall(spFn, school)
    if ok then spellPower = cleanNum(sp) end
    if spellPower == nil and not secret then
      local best = nil
      for s = 2, 7 do
        local okS, v = pcall(spFn, s)
        if okS then
          local n = cleanNum(v)
          if n ~= nil and (best == nil or n < best) then best = n end
        end
      end
      spellPower = best
    end
  end

  local crit = nil
  local critFn = rawget(_G, "GetSpellCritChance")
  if type(critFn) == "function" then
    local ok, v = pcall(critFn, school)
    if ok then crit = cleanNum(v) end
    if crit == nil and not secret then
      local ok2, v2 = pcall(critFn)
      if ok2 then crit = cleanNum(v2) end
    end
  end

  -- Hit: the live client's own spell-hit percent when Verdict can read it
  -- (CR_HIT_SPELL/CR_HIT plus GetSpellHitModifier — the same figure the cap
  -- physics uses), falling back to the raw modifier only when that reader is
  -- absent (a bare harness, or a stripped client).
  local hit = 0
  local V = rawget(_G, "Verdict")
  if type(V) == "table" and type(V.playerHitPercent) == "function" then
    local okP, php = pcall(V.playerHitPercent, "spell")
    if okP then
      local n = cleanNum(php)
      if n ~= nil and n >= 0 then hit = n end
    end
  else
    local hitFn = rawget(_G, "GetSpellHitModifier")
    if type(hitFn) == "function" then
      local ok, v = pcall(hitFn)
      if ok then
        local n = cleanNum(v)
        if n ~= nil and n >= 0 then hit = n end
      end
    end
  end

  local haste = 0
  local hasteFn = rawget(_G, "UnitSpellHaste")
  if type(hasteFn) == "function" then
    local ok, v = pcall(hasteFn, "player")
    if ok then
      local n = cleanNum(v)
      if n ~= nil and n >= 0 then haste = n end
    end
  end

  local level = nil
  local lvlFn = rawget(_G, "UnitLevel")
  if type(lvlFn) == "function" then
    local ok, v = pcall(lvlFn, "player")
    if ok then level = cleanNum(v) end
  end

  if secret then return nil end
  if not num(spellPower) or spellPower < 0 or not num(crit) or crit < 0 then
    return nil
  end
  local snap = {
    spellPower = spellPower,
    crit = crit,
    hit = hit,
    haste = haste,
    level = level,
  }
  C._cachedCaster = snap
  return snap
end

-- ── Refusal ladder (fail-closed) ──────────────────────────────────────────
local function resolveCasterTotals(spec, totals)
  if type(totals) ~= "table" then return nil, "no totals: the model needs the character's own numbers", "no_totals" end
  if totals.secret == true then return nil, "totals are secret: the client would not hand them over", "secret_totals" end
  local cs = type(totals.caster) == "table" and totals.caster or nil
  if cs == nil then
    cs = C.ReadTotals(spec)
  end
  if cs == nil and num(totals.bonusDamage) and num(totals.crit) then
    cs = {
      spellPower = totals.bonusDamage,
      crit = totals.crit,
      hit = num(totals.spellHit) and totals.spellHit or 0,
      haste = num(totals.haste) and totals.haste or 0,
      level = num(totals.level) and totals.level or nil,
    }
  end
  if type(cs) ~= "table" then
    return nil, "caster totals are incomplete: spellPower and crit are required", "incomplete_totals"
  end
  if not num(cs.spellPower) or cs.spellPower < 0 then
    return nil, "caster totals are incomplete: spellPower is not a number", "incomplete_totals"
  end
  if not num(cs.crit) or cs.crit < 0 then
    return nil, "caster totals are incomplete: crit is not a number", "incomplete_totals"
  end
  return cs, nil, nil
end

local function isPricedWord(word, prof)
  if GENERIC_PRICED[word] then return true end
  if type(prof.schools) == "table" and num(prof.schools[word]) and prof.schools[word] > 0 then
    return true
  end
  return false
end

--- The class of one moved word (S3 design §5.1): "priced" for the 6 generic
--- words and the profile's own school words (schools share > 0), "unmeasured"
--- for the closed 44-word list ONLY under `mode.unmeasured == true`, "refused"
--- for the 4 weapon words, an unknown word and anything that is not a string.
--- Precedence PRICED > UNMEASURED > REFUSED.
function C.wordClass(word, prof, mode)
  if type(word) ~= "string" then return "refused" end
  if GENERIC_PRICED[word] then return "priced" end
  if type(prof) == "table" and type(prof.schools) == "table"
    and num(prof.schools[word]) and prof.schools[word] > 0 then
    return "priced"
  end
  if type(mode) == "table" and mode.statStick == true and STAT_STICK_WEAPON_WORDS[word] then
    return "zero"
  end
  if type(mode) == "table" and mode.unmeasured == true and mode.wand == true then
    if word == "WandDps" then return "priced" end
    if word == "WeaponSpeed" then return "zero" end
  end
  if type(mode) == "table" and mode.unmeasured == true and UNMEASURED[word] then
    return "unmeasured"
  end
  return "refused"
end

local function checkPair(cand, eq, prof, mode)
  local unmeasured = type(mode) == "table" and mode.unmeasured == true
  local statStick = type(mode) == "table" and mode.statStick == true
  local wand = type(mode) == "table" and mode.wand == true
  local moved, pricedMove, statStickZeroMove, unpriced = false, false, false, nil
  local ignored, seenIgnored = {}, {}
  local seen = {}
  for _, side in ipairs({ cand, eq }) do
    for word in pairs(side) do
      if type(word) == "string" and not seen[word] then
        seen[word] = true
        local cv = num(cand[word]) and cand[word] or 0
        local ev = num(eq[word]) and eq[word] or 0
        if word == "Healing" then
          -- Excess-healing gate (combined spell-line fix, Dec 2026): the
          -- combined sentence "damage and healing ... by up to N" lands
          -- as Healing N AND SpellDamage N, so raw Healing moves on
          -- nearly every caster pair -- and this gate would refuse them
          -- all, though the model prices the damage half and the healing
          -- half is the same budget on the same line. What the model
          -- genuinely cannot price is DEDICATED healing: a side's
          -- Healing above its own SpellDamage. Compare that excess per
          -- side in place of the raw word: combined-vs-combined and
          -- damage-vs-combined pairs keep their model verdicts, while a
          -- split or healing-only item, whose excess really moves,
          -- still refuses.
          local csd = num(cand.SpellDamage) and cand.SpellDamage or 0
          local esd = num(eq.SpellDamage) and eq.SpellDamage or 0
          cv = math.max(0, cv - csd)
          ev = math.max(0, ev - esd)
        end
        if cv ~= ev then
          moved = true
          if isPricedWord(word, prof) or (wand and word == "WandDps") then
            pricedMove = true
          elseif (statStick and STAT_STICK_WEAPON_WORDS[word]) or (wand and word == "WeaponSpeed") then
            statStickZeroMove = true
          elseif unmeasured and UNMEASURED[word] then
            -- S3 D5: ignored by the margin, NAMED on the verdict line by the
            -- authority (guardrail 2). Never a refusal under the mode.
            if not seenIgnored[word] then
              seenIgnored[word] = true
              ignored[#ignored + 1] = word
            end
          elseif not SURVIVAL_WORDS[word] or unmeasured then
            -- Under the mode the survival exception does not apply: Stamina
            -- and Armor are named above and WandDps is a refused weapon word
            -- (S3 D12). The 4-arg path keeps today's silent survival words.
            unpriced = unpriced or word
          end
        end
      end
    end
  end
  if not moved then return "the pair moves nothing: there is no trade to arbitrate", "moves_nothing" end
  if unpriced ~= nil then
    return "the pair moves " .. unpriced .. ", which the caster DPS model does not price", "moves_unpriced"
  end
  -- S5 D3's rule, carried over: a pair that moves ONLY unmeasured words (or
  -- declared-zero stat-stick weapon words in Phase 0) still answers (0.000%).
  if not pricedMove and #ignored == 0 and not statStickZeroMove then
    return "the pair moves no caster DPS stat", "not_caster_pair"
  end
  if #ignored > 1 then table.sort(ignored, unmeasuredLess) end
  return nil, nil, ignored
end

-- ── Core finite-difference spell throughput M(T) ──────────────────────────
local function delta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

-- Rank-aware spell crit multipliers (absent rank falls back to prof.critMult):
--   - Priest shadow (Shadowform, L40): 2.00 only at/above L40 or rank >= 1.
--   - Shaman elemental (Elemental Fury, 0..1): 1.50 + 0.50 * r.
--   - Mage frost (Ice Shards, 0..5): 1.50 + 0.10 * r.
--   - Mage arcane (Arcane Mind, 0..5): 1.50 + 0.10 * r.
--   - Mage fire (Ignite, 0..5): 2.00 + 0.02 * r. Pack modelling choice:
--     rank 0 reads 2.00, not the 1.50 spell base.
local function effectiveCritMult(prof, cs)
  if prof == C.SPEC_PROFILES.PRIEST.shadow then
    if type(cs) == "table" and type(cs.shadowformRank) == "number" then
      return (cs.shadowformRank >= 1) and prof.critMult or 1.50
    end
    local level = (type(cs) == "table" and num(cs.level)) and cs.level or 60
    if level < 40 then return 1.50 end
  elseif type(cs) == "table" then
    if prof == C.SPEC_PROFILES.SHAMAN.elemental and num(cs.elementalFuryRank) then
      local r = math.floor(cs.elementalFuryRank)
      if r < 0 then r = 0 elseif r > 1 then r = 1 end
      return (r >= 1) and 2.00 or 1.50
    elseif prof == C.SPEC_PROFILES.MAGE.frost and num(cs.iceShardsRank) then
      local r = math.floor(cs.iceShardsRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      return 1.50 + 0.10 * r
    elseif prof == C.SPEC_PROFILES.MAGE.arcane and num(cs.arcaneMindRank) then
      local r = math.floor(cs.arcaneMindRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      return 1.50 + 0.10 * r
    elseif prof == C.SPEC_PROFILES.MAGE.fire and num(cs.igniteRank) then
      local r = math.floor(cs.igniteRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      -- Pack modelling choice: rank 0 reads 2.00, not the 1.50 spell base.
      return 2.00 + 0.02 * r
    end
  end
  return prof.critMult
end

-- Arcane Mind intMult (0..5 -> 1.00..1.10); routed through effCs because
-- Caster has no effProf copy.
local function effectiveIntMult(prof, cs)
  if prof == C.SPEC_PROFILES.MAGE.arcane and type(cs) == "table" and num(cs.arcaneMindRank) then
    local r = math.floor(cs.arcaneMindRank)
    if r < 0 then r = 0 elseif r > 5 then r = 5 end
    return 1.0 + 0.02 * r
  end
  return prof.intMult or 1.0
end

local function computeOutput(cs, prof, ctx, d, p, wandCtx)
  p = p or {}
  local level = num(cs.level) and cs.level or 60
  if level < 1 then level = 1 end

  local levelFactor = (level / 60) ^ 1.8
  local baseDmg = prof.baseDmg60 * levelFactor * (p.baseDmgScale or 1.0)
  if baseDmg <= 0 then return nil end

  -- Generic + school-specific spell power delta
  local schoolShift = p.schoolShift or 0
  local dSchoolSP = 0
  for _, sw in ipairs(SCHOOL_WORDS) do
    local ds = d.schools[sw] or 0
    if ds ~= 0 then
      local w = (prof.schools and prof.schools[sw]) or 0
      if w > 0 and w < 1 and schoolShift ~= 0 then
        w = w + schoolShift
        if w < 0.05 then w = 0.05 elseif w > 1.0 then w = 1.0 end
      end
      dSchoolSP = dSchoolSP + ds * w
    end
  end

  local effSpPerInt = (p.spPerInt ~= nil) and p.spPerInt or (cs.spPerInt or prof.spPerInt or 0)
  local dIntSp = d.dInt * effectiveIntMult(prof, cs)
  local effSP = cs.spellPower + d.dSpellPower + dSchoolSP + dIntSp * effSpPerInt
  if effSP < 0 then effSP = 0 end
  local hitDmg = baseDmg + effSP * prof.coeff
  if hitDmg <= 0 then return nil end

  -- Spell Hit factor: Forever 1.60.1 has NO irreducible resist floor, so the
  -- caps ARE the context miss rates (17% raid / 6% dungeon / 4% leveling) and
  -- hit at or past the cap adds exactly nothing. The 1% floor this used to
  -- carry made every cap 3%->4%, 5%->6%, 16%->17% short of the live client.
  local hitPct = (num(cs.hit) and cs.hit or 0) + (cs.precisionHitOffset or 0)
    + (cs.shadowFocusHitOffset or 0) + d.dHitPct
  if hitPct < 0 then hitPct = 0 end
  local missPct = ctx.baseMiss - hitPct
  if missPct < 0.0 then missPct = 0.0 elseif missPct > 99.0 then missPct = 99.0 end
  local hitFactor = (100.0 - missPct) / 100.0

  -- Spell Crit factor: Intellect -> Spell Crit. Forever 1.60.1: DoT ticks CAN
  -- crit ("DoT ticks can crit. Pandemic (DoTs/drains/Wrack) and Ruin (Shadow
  -- Bolt/Immolate) make almost every crit deal double damage" — captured
  -- Wowhead Affliction notes, 2026-11-11), so crit scales the whole mix
  -- (audit 2026-12-15, F-D1; the old (1 - dotFrac) discount was Classic's).
  local intCritScale = p.intCritScale or 1.0
  local dIntCrit
  if num(cs.intCritSlope) and cs.intCritSlope > 0 then
    dIntCrit = d.dInt * cs.intCritSlope * intCritScale
  else
    local intPerCrit = prof.intPerCrit60 * (level / 60)
    if intPerCrit < 10 then intPerCrit = 10 end
    dIntCrit = (dIntSp / intPerCrit) * intCritScale
  end
  local critPct = cs.crit + d.dCritPct + dIntCrit
  if critPct < 0 then critPct = 0 elseif critPct > 100 then critPct = 100 end

  local critMult = p.critMult or effectiveCritMult(prof, cs)
  if critMult < 1.50 then critMult = 1.50 end
  local dotFrac = p.dotFrac or prof.dotFrac
  if dotFrac < 0 then dotFrac = 0 elseif dotFrac > 0.90 then dotFrac = 0.90 end
  local critFactor = 1.0 + (critPct / 100.0) * (critMult - 1.0)
  if critFactor <= 0 then return nil end

  -- Spell Haste factor — haste does not speed DoT ticks, DoT durations or
  -- channels, so the dotFrac share gets no haste scaling (captured Wowhead
  -- Affliction notes, 2026-11-11; Wowhead, Warcraft Tavern and Mobalytics
  -- agree). Conflict recorded, not adopted: Icy Veins' Destruction page says
  -- haste shortens drain channels — this model follows Wowhead.
  local hastePct = (num(cs.haste) and cs.haste or 0) + d.dHastePct
  if hastePct < 0 then hastePct = 0 end
  local hasteEff = p.hasteEff or 0.90
  local hasteFactor = 1.0 + (hastePct / 100.0) * hasteEff * (1.0 - dotFrac)
  if hasteFactor <= 0 then return nil end

  local M_spell = (hitDmg / prof.castTime) * hitFactor * critFactor * hasteFactor
  if not num(M_spell) or M_spell <= 0 then return nil end

  if wandCtx == nil then
    return M_spell, {
      spTerm    = hitDmg,
      hitTerm   = hitFactor,
      critTerm  = critFactor,
      hasteTerm = hasteFactor,
      missPct   = missPct,
      critPct   = critPct,
    }
  end

  local wandDps = wandCtx.baseWandDps + (d.dWandDps or 0)
  if not num(wandDps) or wandDps <= 0 then return nil end
  local w = (C.WAND_SHARE[ctx.key] or 0.05) * (p.wandShareScale or 1.0)
  if w < 0.005 then w = 0.005 elseif w > 0.60 then w = 0.60 end
  local M = (1 - w) * M_spell + w * wandDps
  if not num(M) or M <= 0 then return nil end

  return M, {
    spTerm    = hitDmg,
    hitTerm   = hitFactor,
    critTerm  = critFactor,
    hasteTerm = hasteFactor,
    missPct   = missPct,
    critPct   = critPct,
    wandTerm  = wandDps,
    wandShare = w,
  }
end

local function hasPartialSchoolMove(prof, d)
  for _, sw in ipairs(SCHOOL_WORDS) do
    local ds = d.schools[sw] or 0
    local w = (prof.schools and prof.schools[sw]) or 0
    if ds ~= 0 and w > 0 and w < 1 then return true end
  end
  return false
end

local function perturbations(cs, prof, d, wandCtx)
  local pt = C.PERTURB
  local level = num(cs.level) and cs.level or 60
  local dmgSpread = (level == 60) and pt.baseDmgScale or pt.levelScale
  local out = {
    { name = "spell base damage high", p = { baseDmgScale = 1 + dmgSpread } },
    { name = "spell base damage low",  p = { baseDmgScale = 1 - dmgSpread } },
  }
  if d.dCritPct ~= 0 or d.dInt ~= 0 then
    local cm = effectiveCritMult(prof, cs)
    out[#out + 1] = { name = "crit multiplier low",  p = { critMult = cm - pt.critMultDelta } }
    out[#out + 1] = { name = "crit multiplier high", p = { critMult = cm + pt.critMultDelta } }
  end
  if d.dHastePct ~= 0 then
    out[#out + 1] = { name = "haste scaling low",  p = { hasteEff = pt.hasteEffLow } }
    out[#out + 1] = { name = "haste scaling high", p = { hasteEff = pt.hasteEffHigh } }
    if prof.dotFrac > 0 then
      out[#out + 1] = { name = "DoT share low",  p = { dotFrac = prof.dotFrac - pt.dotFracDelta } }
      out[#out + 1] = { name = "DoT share high", p = { dotFrac = prof.dotFrac + pt.dotFracDelta } }
    end
  end
  if hasPartialSchoolMove(prof, d) then
    out[#out + 1] = { name = "school share low",  p = { schoolShift = -pt.schoolDelta } }
    out[#out + 1] = { name = "school share high", p = { schoolShift =  pt.schoolDelta } }
  end
  if d.dInt ~= 0 and (prof.spPerInt or 0) > 0 then
    out[#out + 1] = { name = "Arcane Blast SP/Int low",  p = { spPerInt = prof.spPerIntLow } }
    out[#out + 1] = { name = "Arcane Blast SP/Int high", p = { spPerInt = prof.spPerIntHigh } }
  end
  if d.dInt ~= 0 and num(cs.intCritSlope) and cs.intCritSlope > 0 then
    local meas = pt.intCritMeasured or 0.02
    out[#out + 1] = { name = "Int->Crit measured residual +2%", p = { intCritScale = 1 + meas } }
    out[#out + 1] = { name = "Int->Crit measured residual -2%", p = { intCritScale = 1 - meas } }
  elseif d.dInt ~= 0 and level ~= 60 then
    out[#out + 1] = { name = "Int->Crit level extrapolation +30%", p = { intCritScale = 1 + pt.levelScale } }
    out[#out + 1] = { name = "Int->Crit level extrapolation -30%", p = { intCritScale = 1 - pt.levelScale } }
  end
  if wandCtx ~= nil and ((d.dWandDps or 0) ~= 0 or d.dSpellPower ~= 0 or d.dInt ~= 0
    or d.dHitPct ~= 0 or d.dCritPct ~= 0 or d.dHastePct ~= 0) then
    out[#out + 1] = { name = "wand share +50%", p = { wandShareScale = 1.50 } }
    out[#out + 1] = { name = "wand share -50%", p = { wandShareScale = 0.50 } }
  end
  return out
end

local function evaluateContext(cs, prof, ctx, candD, zeroD, wandCtx)
  local c0, cp = computeOutput(cs, prof, ctx, candD, nil, wandCtx)
  local e0, ep = computeOutput(cs, prof, ctx, zeroD, nil, wandCtx)
  if c0 == nil or e0 == nil then return nil end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil end

  local band, worst = 0, nil
  for _, item in ipairs(perturbations(cs, prof, candD, wandCtx)) do
    local c = computeOutput(cs, prof, ctx, candD, item.p, wandCtx)
    local e = computeOutput(cs, prof, ctx, zeroD, item.p, wandCtx)
    if c ~= nil and e ~= nil then
      local spread = math.abs((c - e) / e - margin)
      if spread > band then band, worst = spread, item.name end
    end
  end

  local decisive = math.abs(margin) > band and math.abs(margin) > C.FLOOR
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
    { "spell power", math.abs(math.log(cp.spTerm / ep.spTerm)) },
    { "spell hit",   math.abs(math.log(cp.hitTerm / ep.hitTerm)) },
    { "spell crit",  math.abs(math.log(cp.critTerm / ep.critTerm)) },
    { "spell haste", math.abs(math.log(cp.hasteTerm / ep.hasteTerm)) },
  }
  if cp.wandTerm and ep.wandTerm then
    axes[#axes + 1] = { "wand DPS", math.abs(math.log(cp.wandTerm / ep.wandTerm)) * (cp.wandShare or 0.05) }
  end
  local bestName, bestVal = "spell power", -1
  for _, a in ipairs(axes) do
    if a[2] > bestVal then bestName, bestVal = a[1], a[2] end
  end
  return bestName
end

local function formatReason(verdict, ctx, driving, flip)
  local label = ctx.label .. " caster DPS"
  local flipNote = ""
  if type(flip) == "table" then
    local fword = (flip.state == "UPGRADE") and "an upgrade" or "not an upgrade"
    flipNote = " It reads as " .. fword .. " for "
      .. C.CONTEXTS[flip.context].label:lower() .. " caster DPS."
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

local EMPTY_STATS = {}
local ZERO_SCHOOLS = {}
for _, sw in ipairs(SCHOOL_WORDS) do ZERO_SCHOOLS[sw] = 0 end
local ZERO_DELTA = {
  dSpellPower = 0, dHitPct = 0, dCritPct = 0, dHastePct = 0, dInt = 0, dWandDps = 0,
  schools = ZERO_SCHOOLS,
}

local function buildCandDelta(cand, eq, _, mode)
  local candSchools = {}
  for _, sw in ipairs(SCHOOL_WORDS) do
    candSchools[sw] = delta(cand, eq, sw)
  end
  local wand = type(mode) == "table" and mode.wand == true
  return {
    dSpellPower = delta(cand, eq, "SpellPower") + delta(cand, eq, "SpellDamage"),
    dHitPct     = delta(cand, eq, "Hit") / C.HIT_RATING_PER_PCT,
    dCritPct    = delta(cand, eq, "Crit") / C.CRIT_RATING_PER_PCT,
    dHastePct   = delta(cand, eq, "Haste") / C.HASTE_RATING_PER_PCT,
    dInt        = delta(cand, eq, "Intellect"),
    dWandDps    = wand and delta(cand, eq, "WandDps") or 0,
    schools     = candSchools,
  }
end

local function resolveCasterSetup(spec, totals)
  local prof = resolveProfile(spec)
  if prof == nil then return nil, nil, nil, nil, "spec is not a caster DPS profile", "not_caster_spec" end

  local cs, cWhy, cCause = resolveCasterTotals(spec, totals)
  if cs == nil then return nil, nil, nil, nil, cWhy, cCause end

  local effCs = {}
  for k, v in pairs(cs) do effCs[k] = v end
  -- A spec's own spell-hit percent is the tightest reading available and wins;
  -- playerHit stays the generic fallback for callers that only know one number.
  if num(spec.playerSpellHitPercent) then
    effCs.hit = spec.playerSpellHitPercent
  elseif num(spec.playerHit) then
    effCs.hit = spec.playerHit
  end
  if effCs.level == nil then
    effCs.level = num(totals.level) and totals.level or (num(spec.level) and spec.level or 60)
  end
  if type(spec.shadowformRank) == "number" then
    effCs.shadowformRank = spec.shadowformRank
  end
  if num(spec.elementalFuryRank) then
    local r = math.floor(spec.elementalFuryRank)
    if r < 0 then r = 0 elseif r > 1 then r = 1 end
    effCs.elementalFuryRank = r
  end
  if num(spec.iceShardsRank) then
    local r = math.floor(spec.iceShardsRank)
    if r < 0 then r = 0 elseif r > 5 then r = 5 end
    effCs.iceShardsRank = r
  end
  if num(spec.arcaneMindRank) then
    local r = math.floor(spec.arcaneMindRank)
    if r < 0 then r = 0 elseif r > 5 then r = 5 end
    effCs.arcaneMindRank = r
  end
  if num(spec.igniteRank) then
    local r = math.floor(spec.igniteRank)
    if r < 0 then r = 0 elseif r > 5 then r = 5 end
    effCs.igniteRank = r
  end

  local slope = nil
  if type(cs) == "table" and not safeIsSecret(cs.intCritSlope)
    and num(cs.intCritSlope) and cs.intCritSlope > 0 then
    slope = cs.intCritSlope
  elseif type(totals.truth) == "table" and not safeIsSecret(totals.truth.intCritSlope)
    and num(totals.truth.intCritSlope) and totals.truth.intCritSlope > 0 then
    slope = totals.truth.intCritSlope
  elseif not safeIsSecret(totals.intCritSlope)
    and num(totals.intCritSlope) and totals.intCritSlope > 0 then
    slope = totals.intCritSlope
  end
  effCs.intCritSlope = slope

  -- B3-20: pass through calibrated spPerInt when available (never secret).
  local spPerInt = nil
  if type(cs) == "table" and not safeIsSecret(cs.spPerInt)
    and num(cs.spPerInt) and cs.spPerInt > 0 then
    spPerInt = cs.spPerInt
  elseif type(totals.truth) == "table" and not safeIsSecret(totals.truth.spPerInt)
    and num(totals.truth.spPerInt) and totals.truth.spPerInt > 0 then
    spPerInt = totals.truth.spPerInt
  end
  effCs.spPerInt = spPerInt

  -- C1-5 (D-5 / D-7): Mage Precision (spell 29438, +2% spell hit per rank, max 3).
  -- Never subtract from sheet cs.hit; when cs.hitIncludesPrecision is true the
  -- sheet hit already includes Precision so the offset stays 0. D-5 check owed.
  effCs.precisionHitOffset = 0
  if prof == C.SPEC_PROFILES.MAGE.arcane
    or prof == C.SPEC_PROFILES.MAGE.fire
    or prof == C.SPEC_PROFILES.MAGE.frost then
    if effCs.hitIncludesPrecision ~= true and num(spec.magePrecisionRank) then
      local r = math.floor(spec.magePrecisionRank)
      if r < 0 then r = 0 elseif r > 3 then r = 3 end
      effCs.precisionHitOffset = r * 2.0
    end
  end

  -- B5-07 (D-5 check owed alongside Precision): Priest Shadow Focus (spell
  -- 15260, +1% spell hit per rank, max 5). Uses its own offset field (never
  -- reuses precisionHitOffset); suppressed when cs.hitIncludesShadowFocus is true.
  effCs.shadowFocusHitOffset = 0
  if prof == C.SPEC_PROFILES.PRIEST.shadow then
    if effCs.hitIncludesShadowFocus ~= true and num(spec.shadowFocusRank) then
      local r = math.floor(spec.shadowFocusRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      effCs.shadowFocusHitOffset = r * 1.0
    end
  end

  local ctxKey = (type(spec.context) == "string" and C.CONTEXTS[spec.context]) and spec.context or "leveling"
  local ctx = C.CONTEXTS[ctxKey]
  return prof, effCs, ctxKey, ctx, nil, nil
end

--- Prepare a cached counterfactual caster DPS scorer (Best in Bags v2).
--- Resolves profile, totals, and baseline M once so candidate stat-deltas
--- can be scored and band-evaluated directly.
function C.prepareScorer(spec, totals, mode)
  local prof, effCs, ctxKey, ctx, why, cause = resolveCasterSetup(spec, totals)
  if prof == nil then return nil, why, cause end

  local wandCtx = nil
  if type(mode) == "table" and mode.wand == true then
    local baseWandDps = (type(mode.wornWand) == "table" and num(mode.wornWand.dps) and mode.wornWand.dps > 0)
      and mode.wornWand.dps
      or (num(effCs.wandDps) and effCs.wandDps or nil)
    if not num(baseWandDps) or baseWandDps <= 0 then
      return nil, "caster totals are incomplete: WandDps is required for wand comparisons", "incomplete_totals"
    end
    wandCtx = { baseWandDps = baseWandDps }
  end

  local baseM, baseMeta = computeOutput(effCs, prof, ctx, ZERO_DELTA, nil, wandCtx)
  if baseM == nil or not num(baseM) or baseM <= 0 then
    return nil, "the caster model could not produce a positive output", "no_output"
  end

  local pricedWords = {}
  for w in pairs(GENERIC_PRICED) do pricedWords[w] = true end
  if type(prof.schools) == "table" then
    for sw, w in pairs(prof.schools) do
      if num(w) and w > 0 then pricedWords[sw] = true end
    end
  end
  if wandCtx ~= nil then pricedWords.WandDps = true end

  local baseByPerturb = {}
  local function getPerturbedBase(item)
    local cached = baseByPerturb[item.name]
    if cached == nil then
      local e = computeOutput(effCs, prof, ctx, ZERO_DELTA, item.p, wandCtx)
      cached = (e ~= nil and num(e) and e > 0) and e or false
      baseByPerturb[item.name] = cached
    end
    return cached or nil
  end

  local function scoreDelta(netStatDelta)
    local candD = type(netStatDelta) == "table"
      and buildCandDelta(netStatDelta, EMPTY_STATS, prof, mode)
      or ZERO_DELTA
    return computeOutput(effCs, prof, ctx, candD, nil, wandCtx)
  end

  local function evaluateDelta(netStatDelta)
    local candD = type(netStatDelta) == "table"
      and buildCandDelta(netStatDelta, EMPTY_STATS, prof, mode)
      or ZERO_DELTA
    local c0, cp = computeOutput(effCs, prof, ctx, candD, nil, wandCtx)
    if c0 == nil then
      return nil, "the caster model could not produce a positive output", "no_output"
    end
    local margin = (c0 - baseM) / baseM
    if not num(margin) then
      return nil, "the caster model could not produce a positive output", "no_output"
    end

    local band, bandSource = 0, nil
    local minMargin, minSource = margin, "nominal"
    local maxMargin, maxSource = margin, "nominal"
    for _, item in ipairs(perturbations(effCs, prof, candD, wandCtx)) do
      local c = computeOutput(effCs, prof, ctx, candD, item.p, wandCtx)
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
    model = "caster",
    context = ctxKey,
    baseM = baseM,
    baseMeta = baseMeta,
    pricedWords = pricedWords,
    scoreDelta = scoreDelta,
    evaluateDelta = evaluateDelta,
  }
end

--- Pure counterfactual caster DPS judge.
--- Returns `{ model="caster", state, reason, driving, margin, band, context, confidence }`
--- or `nil, why, cause` when refused.
---
--- `mode` is the optional fifth argument (S3 caster design D8). With it omitted
--- (every legacy caller keeps the four-argument call) behaviour is exactly
--- today's: `WandDps` stays survival-class noise, the survival words stay
--- silent, and the result table has no `ignored` key. With
--- `mode.unmeasured == true` the closed 44-word unmeasured class is
--- ignored-and-named instead of refused, and the four weapon words refuse.
--- Only CasterAuthority passes the flag.
function C.judge(candStats, eqStats, spec, totals, mode)
  local unmeasured = type(mode) == "table" and mode.unmeasured == true
  local prof, effCs, ctxKey, ctx, why, cause = resolveCasterSetup(spec, totals)
  if prof == nil then return nil, why, cause end

  local cand = type(candStats) == "table" and candStats or {}
  local eq   = type(eqStats)   == "table" and eqStats   or {}
  local pWhy, pCause, pIgnored = checkPair(cand, eq, prof, mode)
  if pWhy ~= nil then return nil, pWhy, pCause end
  local ignored = pIgnored or {}

  local wandCtx = nil
  if type(mode) == "table" and mode.wand == true then
    local baseWandDps = (num(eq.WandDps) and eq.WandDps > 0) and eq.WandDps
      or (num(effCs.wandDps) and effCs.wandDps or nil)
    if not num(baseWandDps) or baseWandDps <= 0 then
      return nil, "caster totals are incomplete: WandDps is required for wand comparisons", "incomplete_totals"
    end
    wandCtx = { baseWandDps = baseWandDps }
  end

  local candD = buildCandDelta(cand, eq, prof, mode)
  local verdict = evaluateContext(effCs, prof, ctx, candD, ZERO_DELTA, wandCtx)
  if verdict == nil then
    return nil, "the caster model could not produce a positive output", "no_output"
  end

  local byContext, flip = {}, nil
  for _, key in ipairs(C.CONTEXT_ORDER) do
    local v = (key == ctxKey) and verdict or evaluateContext(effCs, prof, C.CONTEXTS[key], candD, ZERO_DELTA, wandCtx)
    if v ~= nil then
      byContext[key] = v
      if flip == nil and v.decisive and verdict.decisive and (v.margin > 0) ~= (verdict.margin > 0) then
        flip = { context = key, state = v.state, margin = v.margin }
      end
    end
  end

  local driving = drivingTerm(verdict.cp, verdict.ep)
  local reason = formatReason(verdict, ctx, driving, flip)
  local confidence = (effCs.level == 60) and "model" or "low"
  local out = {
    model = "caster",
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
    buffed = totals.buffed == true,
  }
  -- S3 D8: the ignored words ride the result ONLY when the caller asked for
  -- the unmeasured class (CasterAuthority). Without the flag the table is
  -- exactly today's — no `ignored` key.
  if unmeasured then out.ignored = ignored end
  return out
end

-- Register cleanly into Verdict.models (zero edits to vendored files!)
local function registerWithVerdict()
  local V = rawget(_G, "Verdict")
  if type(V) ~= "table" then return end
  if type(V.registerModel) == "function" then
    pcall(V.registerModel, C)
  else
    V.models = V.models or {}
    local found = false
    for _, m in ipairs(V.models) do
      if m == C or (type(m) == "table" and m.name == C.name) then found = true break end
    end
    if not found then V.models[#V.models + 1] = C end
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
    unitEvents = { "UNIT_STATS", "UNIT_SPELL_HASTE" },
    onLoaded = registerWithVerdict,
    onEvent = function()
      if not inCombat() then C._cachedCaster = nil end
    end,
  })
end

return C
