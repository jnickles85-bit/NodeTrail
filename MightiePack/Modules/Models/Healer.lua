-- MightiePack / Models / Healer — Healer v2 Counterfactual Arbitration Model.
--
-- Phase 3 PR #4: extends Touchstone's healer throughput arbitration across all
-- 4 healer classes / 5 profiles and all levels 1..60, pricing Spell Crit,
-- Spell Haste, MP5, Spirit, Intellect, Healing, and SpellPower:
--   * Paladin: holy (Illumination 5/5 — a 100% chance at max rank on a critical
--     heal to refund 70% of the spell's base cost, 50% before the Dec 15, 2026
--     tuning, so the expected refund per crit is 0.70; ranks 1-4 are
--     20/40/60/80% chance and the model has no rank scaling — it assumes 5/5,
--     which both level-60 Holy builds take: raid/dungeon 31/7/13 and PvP
--     32/7/12)
--   * Shaman:  resto (Healing Wave / Chain Heal, MP5-heavy)
--   * Druid:   resto (Healing Touch, Intensity in-combat Spirit regen, Bloom:
--     one HoT-expiry heal of 100% of Spirit per fight — owner ruling,
--     Dec 22, 2026; see bloomPerSpirit below)
--   * Priest:  holy (Meditation + Spiritual Guidance Spirit->Healing), disc (Meditation)
--
-- Closed-form finite-difference healing throughput model:
--   H(T)          = baseHeal(level) + (bonusHealing + dHeal + dSP + dSpirit * spPerSpirit) * coef
--   critFactor(T) = 1 + (critPct / 100) * (critMult - 1)
--   castSec(T)    = castTime / (1 + (hastePct / 100) * hasteEff)
--   effCost(T)    = cost(level) * (1 - (critPct / 100) * critRefund)
--   C_time(T)     = fightLength / castSec(T)
--   B_mana(T)     = manaPool(T) + regenCasting(T) * window
--   C_mana(T)     = B_mana(T) / effCost(T)
--   M(T)          = H(T) * critFactor(T) * min(C_time(T), C_mana(T))
--   M(T)         += bloomPerSpirit * Spirit(T)   (Bloom profiles only: a
--     single per-fight HoT-expiry heal, added AFTER the cast product — never
--     per cast, never scaled by coef / crit / perturbations)
--   margin        = (M(T') - M(T)) / M(T)
--
-- Seam discipline:
--   * Touchstone's built-in `Arbitration.lua` (v1) runs FIRST on measured L34
--     Holy Light pairs. Healer v2 steps in cleanly when v1 declines for missing
--     spell records, unmeasured Spirit slopes, or Crit/Haste/MP5 trades — and
--     NEVER bypasses no_totals / secret_totals / incomplete_totals / no_role.
--   * Spirit regen is priced only from a MEASURED regen slope
--     (`totals.spiritSlope`); with none, the pair is refused
--     (`spirit_slope_unmeasured`) rather than valued on an assumed constant.
--     Touchstone §8.8 makes the same refusal. ONE exception (owner ruling,
--     Dec 22, 2026): a Bloom profile's Spirit also carries the deterministic
--     Bloom heal, which needs no slope — the regen leg prices at 0 and the
--     pair is judged on the Bloom leg instead of refused.
--   * Non-healing stats (Strength, Agility, AttackPower, Defense, Hit, Expertise,
--     SpellDamage-only, SpellPenetration) are refused (`moves_unpriced`).
--   * Out-of-combat `ReadTotals` screens every client return with `issecretvalue`
--     and serves its cached snapshot during combat lockdown.

local _, pkg = ...

local H = {}
H.name = "healer"
H.ENABLED = true
H.FLOOR = 0.01

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.Healer = H
end

-- ── Class / spec healer profiles ──────────────────────────────────────────
-- baseHeal60: representative L60 main heal average base value.
-- cost60: representative L60 mana cost per cast.
-- castTime: cast time in seconds (2.5s main efficient heal).
-- coef: spell-power / healing coefficient per cast.
-- critMult: healing crit multiplier (1.5x base).
-- critRefund: the fraction of the spell's base mana cost expected back from one
-- critical heal. Paladin Illumination reads "you have a 20%/40%/60%/80%/100%
-- chance to gain Mana equal to 50% (70% from the Dec 15, 2026 tuning) of the
-- base cost of the spell": the 20% is RANK 1. Both level-60 Holy builds
-- (raid/dungeon 31/7/13 and PvP 32/7/12) take Illumination 5/5 = a 100% chance,
-- so the expected refund per crit is 1.00 x 0.70 = 0.70 (0.50 before the
-- tuning). Ranks 1-4 give 20/40/60/80%; this model carries no rank scaling and
-- assumes 5/5. (Audit 2026-12-15: F-B1 withdrawn — its 20% was rank 1.)
-- spPerSpirit: bonus Healing per point of Spirit (Holy Priest Spiritual Guidance).
-- 0.25 for Holy Priest (Spiritual Guidance, 25% of Spirit, live 1.60.1
-- tooltip; Priest dossier Dec 22, 2026); 0.0 elsewhere.
-- bloomPerSpirit: Bloom profiles only (DRUID resto). Bloom heals the target
-- for 100% of the druid's Spirit when Rejuvenation or Regrowth expires by
-- duration (50% if dispelled — the dispel case is NOT priced). Dec 22, 2026
-- (measured live on the owner's L25 resto druid): Bloom healed 92 at Spirit 92 (Bloom 1/1).
-- Owner ruling (Dec 22, 2026): price it CONSERVATIVELY — exactly ONE Bloom
-- per fight, whatever the context window. It is an event heal, not a
-- per-cast conversion: it must never ride spPerSpirit (that knob prices
-- Spirit on every representative Healing Touch cast, x coef).
-- intPerCrit60: Intellect per 1% Spell Crit at level 60.
H.SPEC_PROFILES = {
  PALADIN = {
    holy = {
      baseHeal60 = 1350, cost60 = 380, castTime = 2.5, coef = 0.714,
      critMult = 1.50, critRefund = 0.70,
      castMixFast = { castTime = 1.5, baseScale = 0.60, coefScale = 0.60, costScale = 0.50 },
      spPerSpirit = 0.0, intPerCrit60 = 59.9,
    },
  },
  SHAMAN = {
    resto = {
      baseHeal60 = 1520, cost60 = 420, castTime = 2.5, coef = 0.714,
      critMult = 1.50, critRefund = 0.0, wsManaPoolRefund = 0.02,
      spPerSpirit = 0.0, intPerCrit60 = 59.2,
    },
  },
  DRUID = {
    -- LIVING SPIRIT (spell 1309631, 0..3, +5%/rank Spirit; owner-measured
    -- Jan 1, 2027): when spec.livingSpiritRank arrives, effHs.spiritMult =
    -- 1.0 + 0.05 * r scales raw item Spirit deltas once inside buildCandDelta
    -- on every path (both measured spiritSlope per B12-01 and Bloom). Sheet
    -- totals (hs.spirit, totals) are untouched; absent rank keeps 1.0.
    resto = {
      baseHeal60 = 1600, cost60 = 440, castTime = 2.5, coef = 0.857,
      critMult = 1.50, critRefund = 0.0,
      hotShare = 0.55, hotShareDelta = 0.15,
      bloomPeriodSec = 12.0, bloomScaleDelta = 0.50,
      spPerSpirit = 0.0, bloomPerSpirit = 1.0, intPerCrit60 = 59.9,
    },
  },
  PRIEST = {
    holy = {
      baseHeal60 = 1550, cost60 = 430, castTime = 2.5, coef = 0.857,
      critMult = 1.50, critRefund = 0.0,
      spPerSpirit = 0.25, intPerCrit60 = 59.5,
    },
    disc = {
      baseHeal60 = 1400, cost60 = 400, castTime = 2.5, coef = 0.857,
      critMult = 1.50, critRefund = 0.0, aegisPct = 0.15,
      spPerSpirit = 0.0, intPerCrit60 = 59.5,
    },
  },
}

-- Match Arbitration.lua context fight lengths and casting-regen windows.
H.CONTEXTS = {
  leveling = { key = "leveling", label = "Leveling", fightLength = 12,  window = 0   },
  dungeon  = { key = "dungeon",  label = "Dungeon",  fightLength = 30,  window = 30  },
  raid     = { key = "raid",     label = "Raid",     fightLength = 300, window = 300 },
}
H.CONTEXT_ORDER = { "leveling", "dungeon", "raid" }

-- Parser rating units matching Verdict.statTable (Verdict.lua).
H.CRIT_RATING_PER_PCT  = 14
H.HASTE_RATING_PER_PCT = 10
H.MANA_PER_INT         = 15.0
H.INT_BREAK            = 20
-- NOTE: there is deliberately NO assumed Spirit -> regen constant here. Spirit
-- enters M only through a slope MEASURED on the character; with no measurement
-- the pair is refused (`spirit_slope_unmeasured`). See H.judge.

H.PERTURB = {
  coef            = 0.20, -- +/-20% healing coefficient
  baseHeal        = 0.15, -- +/-15% representative spell base heal at 60
  fight           = 0.25, -- +/-25% fight length
  cost            = 0.05, -- +/-5% spell mana cost
  spirit          = 0.30, -- +/-30% Spirit casting-regen slope
  critMultHigh    = 1.65, -- talent/proc healing crit variance
  critRefund      = 0.15, -- +/-15% Illumination refund variance on Holy Paladin
  wsLockoutSec    = 4.0,  -- Water Shield proc lockout (D-10 declared)
  wsLockoutLow    = 2.5,  -- Water Shield short lockout bound (D-10)
  wsLockoutHigh   = 6.0,  -- Water Shield long lockout bound (D-10)
  hasteEffLow     = 0.80, -- instant casts / GCD slightly reduce haste scaling
  hasteEffHigh    = 1.00, -- pure cast-time scaling
  levelScale      = 0.30, -- +/-30% sub-60 spell rank & Int->Crit extrapolation
  intCritMeasured = 0.02, -- +/-2% residual measurement floor when intCritSlope is TruthLayer-calibrated
}

-- A7(d) Phase 2: wands are owned on wand-using healer classes only (PRIEST).
-- Declared Shoot weight per context (Spell Power / Healing adds zero to
-- Shoot damage per Blizzard beta note / Dec 9 hotfix).
H.WAND_CLASSES = { PRIEST = true }
H.WAND_WEIGHT = { leveling = 0.25, dungeon = 0.04, raid = 0.01 }

local PRICED_WORDS = {
  Healing = true,
  SpellPower = true,
  Intellect = true,
  Spirit = true,
  MP5 = true,
  Crit = true,
  Haste = true,
}

local SURVIVAL_WORDS = {
  Stamina = true,
  Armor = true,
}

-- ── The unmeasured class (S3, design 2026-12-16 §5.1) ─────────────────────
-- UNMEASURED — a word the healer model has NO term for and cannot call a
-- declared zero. Under `mode.unmeasured == true` the model ignores the word
-- and the authority NAMES it on the verdict line (guardrail 2: no silent
-- judging); it never blocks a pair. A CLOSED 43-word list — every KNOWN
-- non-weapon word the healer does not price — so the weapon family
-- (WeaponDps, WeaponSpeed, WeaponSkill, WandDps) and any word not listed here
-- stay REFUSED (fail-closed, A7(d)). Precedence: PRICED > UNMEASURED > REFUSED.
-- Canonical order below is also the print order of the authority's tail.
local UNMEASURED_ORDER = {
  "Armor", "Stamina", "Strength", "Agility",
  "Block", "BlockChance", "BonusArmor", "Defense", "Dodge", "Parry",
  "Hit", "HP5", "Expertise", "ExpertiseRating", "SpellPenetration",
  "SpellDamage",
  "HolyPower", "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "AttackPower", "RangedAttackPower", "FeralAttackPower",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid", "Enchanting",
  "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring", "Engineering",
}
local UNMEASURED = {}
local UNMEASURED_INDEX = {}
for i, w in ipairs(UNMEASURED_ORDER) do
  UNMEASURED[w] = true
  UNMEASURED_INDEX[w] = i
end
H.UNMEASURED_ORDER = UNMEASURED_ORDER
H.UNMEASURED = UNMEASURED

-- A7(d) Phase 0: melee/staff damage-rate words treated as UNMEASURED on Healer
-- stat-stick weapon slots (16/17). Precedence stays PRICED > UNMEASURED >
-- REFUSED (WeaponSkill and WandDps stay REFUSED).
local STAT_STICK_WEAPON_WORDS = {
  WeaponDps = true,
  WeaponSpeed = true,
}
local STAT_STICK_ORDER = { WeaponDps = 1, WeaponSpeed = 2 }

-- A5 three-state stamp (design §9): every constant on this sheet is DECLARED —
-- nothing in the healer model is measured on live characters; the character's
-- own totals are inputs, not a calibration.
H.STAMP = {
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
    "baseHeal60", "cost60", "castTime", "coef", "critMult", "critRefund",
    "spPerSpirit", "bloomPerSpirit", "intPerCrit60", "contexts", "perturbations", "rating units",
    "wand Shoot weight (leveling/dungeon/raid)",
    "wsManaPoolRefund (Water Shield, D-10)",
  },
  source = "S3 design §9 (2026-12-16): Healer.lua SPEC_PROFILES / CONTEXTS / PERTURB are declared constants",
  note = "formula-derived from a declared sheet: no cell is measured on live characters; the character's totals are inputs",
}

-- Canonical print order for the ignored list: H.UNMEASURED_ORDER; an unlisted
-- word (Spirit without a measured slope; nothing else reaches here) sorts last.
local function unmeasuredLess(a, b)
  local ia, ib = UNMEASURED_INDEX[a], UNMEASURED_INDEX[b]
  if ia == nil and ib == nil then
    local sa, sb = STAT_STICK_ORDER[a], STAT_STICK_ORDER[b]
    if sa ~= nil and sb ~= nil then return sa < sb end
    if sa ~= nil then return true end
    if sb ~= nil then return false end
    return a < b
  end
  if ia == nil then return false end
  if ib == nil then return true end
  return ia < ib
end

--- The class of one moved word (S3 design §5.1): "priced" for the 7 words the
--- model has a term for, "unmeasured" for the closed 43-word list ONLY under
--- `mode.unmeasured == true` (plus WeaponDps / WeaponSpeed when
--- `mode.statStick == true` on stat-stick weapon slots), "refused" for
--- WeaponSkill, WandDps, unknown words and non-strings.
function H.wordClass(word, mode)
  if type(word) ~= "string" then return "refused" end
  if PRICED_WORDS[word] then return "priced" end
  if type(mode) == "table" and mode.unmeasured == true then
    if UNMEASURED[word] then return "unmeasured" end
    if mode.statStick == true and STAT_STICK_WEAPON_WORDS[word] then
      return "unmeasured"
    end
    if mode.wand == true then
      if word == "WandDps" then return "priced" end
      if word == "WeaponSpeed" then return "unmeasured" end
    end
  end
  return "refused"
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
  local byClass = H.SPEC_PROFILES[spec.class]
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

--- True when this model owns the given spec (all 4 healer classes / 5 profiles).
function H.applies(spec)
  local prof = resolveProfile(spec)
  if prof == nil then return false end
  -- Audit S2-04 (Wonder A-6): the vendored seams withhold the healing
  -- evaluation from a healer spec that has not chosen a role
  -- (Verdict.healingContext), but their non-healing branches still call
  -- Verdict.arbitrateModel, which walks every registered model — so this
  -- model holds the same gate itself, or it answers the very pairs the gate
  -- kept back and the promised HEALER_ROLE_HINT never shows. The gate is
  -- consulted for every spec the client identifies as a healer
  -- (clientRole "HEALER") — no narrower subject test: buildSpec derives
  -- `role` from the recorded /up role word first, so a healer who recorded
  -- "melee" carries role "melee", and a test that also required role
  -- "spell" would never consult the gate for the very population it
  -- refuses (Ara's review of this fix's first cut). A spec the client does
  -- not identify as a healer is not the gate's subject and keeps the
  -- profile-only answer above. A gate that cannot be consulted reads
  -- closed, as the vendored helpers beside it do.
  if spec.clientRole == "HEALER" then
    local V = rawget(_G, "Verdict")
    if type(V) ~= "table" or type(V.healingContext) ~= "function" then return false end
    local ok, res = pcall(V.healingContext, spec)
    return ok and res == true
  end
  return true
end

-- ── Out-of-combat live healer totals reader ───────────────────────────────
H._cachedHealer = nil
H._lastReason = nil

--- Read live healer totals out of combat (pcall + issecretvalue).
--- Returns `{ manaPool, bonusHealing, crit, haste, regenCasting, intellect, level }` or nil.
function H.ReadTotals()
  if inCombat() then
    if H._cachedHealer == nil then H._lastReason = "combat" end
    return H._cachedHealer
  end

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

  local manaPool = nil
  local manaFn = rawget(_G, "UnitPowerMax")
  if type(manaFn) == "function" then
    local ok, p = pcall(manaFn, "player", 0)
    if ok then manaPool = readRequired(p, "mana") end
  end

  local bonusHealing = nil
  local bhFn = rawget(_G, "GetSpellBonusHealing")
  if type(bhFn) == "function" then
    local ok, bh = pcall(bhFn)
    if ok then bonusHealing = readRequired(bh, "bonusHealing") end
  end

  local crit = nil
  local critFn = rawget(_G, "GetSpellCritChance")
  if type(critFn) == "function" then
    local ok, v = pcall(critFn, 2)
    local critSecret = false
    if ok then
      if safeIsSecret(v) then
        secretField = secretField or "crit"
        critSecret = true
      else
        crit = readOptional(v)
      end
    end
    if crit == nil and not critSecret then
      local ok2, v2 = pcall(critFn)
      if ok2 then crit = readRequired(v2, "crit") end
    end
  end

  local haste = 0
  local hasteFn = rawget(_G, "UnitSpellHaste")
  if type(hasteFn) == "function" then
    local ok, v = pcall(hasteFn, "player")
    -- M8 (Dec 14 2026): a secret secondary read refuses the snapshot rather
    -- than caching the default (0 haste / 0 regen / 200 int / level 60).
    if ok then local n = readRequired(v, "haste"); if n ~= nil and n >= 0 then haste = n end end
  end

  local regenCasting = 0
  local regFn = rawget(_G, "GetManaRegen")
  if type(regFn) == "function" then
    local ok, _, casting = pcall(regFn)
    if ok then local n = readRequired(casting, "manaRegen"); if n ~= nil and n >= 0 then regenCasting = n end end
  end

  local intellect = nil
  local statFn = rawget(_G, "UnitStat")
  if type(statFn) == "function" then
    local ok, _, eff = pcall(statFn, "player", 4)
    if ok then intellect = readRequired(eff, "intellect") end
  end

  local level = nil
  local lvlFn = rawget(_G, "UnitLevel")
  if type(lvlFn) == "function" then
    local ok, v = pcall(lvlFn, "player")
    if ok then level = readRequired(v, "level") end
  end

  if secretField ~= nil then
    H._lastReason = "secret:" .. secretField
    return nil
  end
  if not num(manaPool) or manaPool <= 0 then
    H._lastReason = "mana=nil"
    return nil
  end
  if not num(bonusHealing) or bonusHealing < 0 then
    H._lastReason = "heal=nil"
    return nil
  end
  if not num(crit) or crit < 0 then
    H._lastReason = "crit=nil"
    return nil
  end
  H._lastReason = nil
  local snap = {
    manaPool = manaPool,
    bonusHealing = bonusHealing,
    crit = crit,
    haste = haste,
    regenCasting = regenCasting,
    intellect = intellect,
    level = level,
  }
  H._cachedHealer = snap
  return snap
end

-- ── Refusal ladder (fail-closed) ──────────────────────────────────────────
local function resolveHealerTotals(totals)
  if type(totals) ~= "table" then return nil, "no totals: the model needs the character's own numbers", "no_totals" end
  if totals.secret == true then return nil, "totals are secret: the client would not hand them over", "secret_totals" end
  local hs = type(totals.healer) == "table" and totals.healer or nil
  if hs == nil and num(totals.pool) and totals.pool > 0 and num(totals.bonusHealing) and num(totals.crit) then
    hs = {
      manaPool = totals.pool,
      bonusHealing = totals.bonusHealing,
      crit = totals.crit,
      haste = num(totals.haste) and totals.haste or 0,
      regenCasting = num(totals.regenCasting) and totals.regenCasting or 0,
      intellect = type(totals.stats) == "table" and num(totals.stats.Intellect) and totals.stats.Intellect or nil,
      level = num(totals.level) and totals.level or nil,
    }
  end
  if hs == nil then
    hs = H.ReadTotals()
  end
  if type(hs) ~= "table" then
    return nil, "healer totals are incomplete: manaPool, bonusHealing and crit are required", "incomplete_totals"
  end
  if not num(hs.manaPool) or hs.manaPool <= 0 then
    return nil, "healer totals are incomplete: manaPool is not positive", "incomplete_totals"
  end
  if not num(hs.bonusHealing) or hs.bonusHealing < 0 then
    return nil, "healer totals are incomplete: bonusHealing is not a number", "incomplete_totals"
  end
  if not num(hs.crit) or hs.crit < 0 then
    return nil, "healer totals are incomplete: crit is not a number", "incomplete_totals"
  end
  return hs, nil, nil
end

local function checkPair(cand, eq, mode)
  local unmeasured = type(mode) == "table" and mode.unmeasured == true
  local statStick = type(mode) == "table" and mode.statStick == true
  local wand = type(mode) == "table" and mode.wand == true
  local moved, pricedMove, unpriced = false, false, nil
  local ignored, seenIgnored = {}, {}
  local seen = {}
  for _, side in ipairs({ cand, eq }) do
    for word in pairs(side) do
      if type(word) == "string" and not seen[word] then
        seen[word] = true
        local cv = num(cand[word]) and cand[word] or 0
        local ev = num(eq[word]) and eq[word] or 0
        if word == "SpellDamage" then
          -- Combined / split spell-line gate (Dec 2026), mirroring Caster's
          -- excess-healing gate: the parser lands "damage and healing ... by up
          -- to N" as Healing N AND SpellDamage N, and a 1/3 split as Healing 3N
          -- + SpellDamage N. The model prices the Healing half and the
          -- SpellDamage half is the same budget on the same line, so what is
          -- genuinely unpriced is SpellDamage ABOVE the side's own Healing.
          -- Compare that excess per side: combined-vs-combined and
          -- split-vs-armour pairs now arbitrate on the armour trade, while a
          -- pure or excess-SpellDamage line still refuses (`moves_unpriced`).
          -- S3 D7: under `mode.unmeasured` that same excess is
          -- unmeasured-and-named as `Spell Damage` instead of refusing.
          local ch = num(cand.Healing) and cand.Healing or 0
          local eh = num(eq.Healing) and eq.Healing or 0
          cv = math.max(0, cv - ch)
          ev = math.max(0, ev - eh)
        end
        if cv ~= ev then
          moved = true
          if PRICED_WORDS[word] or (wand and word == "WandDps") then
            pricedMove = true
          elseif unmeasured and (UNMEASURED[word] or (statStick and STAT_STICK_WEAPON_WORDS[word])
            or (wand and word == "WeaponSpeed")) then
            -- S3 D5 / A7(d) Phase 0 / Phase 2: ignored by the margin, NAMED on
            -- the verdict line by the authority (guardrail 2).
            if not seenIgnored[word] then
              seenIgnored[word] = true
              ignored[#ignored + 1] = word
            end
          elseif not SURVIVAL_WORDS[word] then
            unpriced = unpriced or word
          end
        end
      end
    end
  end
  if not moved then return "the pair moves nothing: there is no trade to arbitrate", "moves_nothing" end
  if unpriced ~= nil then
    return "the pair moves " .. unpriced .. ", which the healer v2 model does not price", "moves_unpriced"
  end
  -- S5 D3's rule, carried over: a pair that moves ONLY unmeasured words still
  -- answers (margin 0.000%) — the tail names what was ignored.
  if not pricedMove and #ignored == 0 then
    return "the pair moves no healing stat", "not_healer_pair"
  end
  if #ignored > 1 then table.sort(ignored, unmeasuredLess) end
  return nil, nil, ignored
end

-- ── Core finite-difference healing throughput M(T) ────────────────────────
local function delta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

local function manaFromInt(intVal)
  if intVal <= H.INT_BREAK then return intVal end
  return H.INT_BREAK + H.MANA_PER_INT * (intVal - H.INT_BREAK)
end

-- Spiritual Guidance (L35): Holy Priest gains 5% of Spirit per rank (up to
-- 0.25 at 5/5). Below L35 without an explicit spiritualGuidanceRank it gates
-- to 0 so unlearned characters do not assume Spirit-to-Healing. The profile
-- table keeps spPerSpirit = 0.25.
local function effectiveSpPerSpirit(prof, level, hs)
  if prof == nil then return 0 end
  if prof == H.SPEC_PROFILES.PRIEST.holy then
    if type(hs) == "table" and type(hs.spiritualGuidanceRank) == "number" then
      local r = math.floor(hs.spiritualGuidanceRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      return r * 0.05
    end
    local lv = num(level) and level or 60
    if lv < 35 then return 0 end
  end
  return num(prof.spPerSpirit) and prof.spPerSpirit or 0
end

-- Divine Aegis (D-7): Disc Priest gains 5% per rank (15% at 3/3 template
-- assumption) of non-periodic critical heals as a capped absorb (level * 20).
local function effectiveAegisPct(prof, hs)
  if prof == nil then return 0 end
  if prof == H.SPEC_PROFILES.PRIEST.disc then
    if type(hs) == "table" and type(hs.divineAegisRank) == "number" then
      local r = math.floor(hs.divineAegisRank)
      if r < 0 then r = 0 elseif r > 3 then r = 3 end
      return r * 0.05
    end
  end
  return num(prof.aegisPct) and prof.aegisPct or 0
end

-- Water Shield (D-10, spell 408510, 0..1): Resto Shaman crit-refund of 2%
-- mana pool per proc, isolated from Paladin Illumination critRefund.
-- Active when waterShieldRank >= 1 or (nil and level >= 20); 0 when 0 or < 20.
local function effectiveWsRefund(prof, level, hs)
  local base = num(prof and prof.wsManaPoolRefund) and prof.wsManaPoolRefund or 0
  if base <= 0 then return 0 end
  local lv = num(level) and level or 60
  if lv < 20 then return 0 end
  if type(hs) == "table" and type(hs.waterShieldRank) == "number" then
    return (hs.waterShieldRank >= 1) and base or 0
  end
  return base
end

-- Tidal Focus (spell 16179, 0..5): Resto Shaman reduces heal mana cost by
-- 2% per rank (Dec 15: 2/4/6/8/10%). Fallback when nil: 5 at level >= 15,
-- level - 9 for 10..14, 0 below 10.
local function effectiveTidalFocusRank(prof, level, hs)
  if prof ~= H.SPEC_PROFILES.SHAMAN.resto then return 0 end
  if type(hs) == "table" and type(hs.tidalFocusRank) == "number" then
    local r = math.floor(hs.tidalFocusRank)
    if r < 0 then r = 0 elseif r > 5 then r = 5 end
    return r
  end
  local lv = num(level) and level or 60
  if lv >= 15 then return 5 end
  if lv >= 10 then return math.floor(lv) - 9 end
  return 0
end

local function computeOutput(hs, prof, ctx, d, p, wandCtx)
  p = p or {}
  local level = num(hs.level) and hs.level or 60
  if level < 1 then level = 1 end
  local levelFactor = (level / 60) ^ 1.65

  local baseHeal = prof.baseHeal60 * levelFactor * (p.baseScale or 1.0)
  local cost = prof.cost60 * levelFactor * (p.costScale or 1.0)
  local tfRank = effectiveTidalFocusRank(prof, level, hs)
  if tfRank > 0 then
    cost = cost * (1.0 - 0.02 * tfRank)
  end
  if baseHeal <= 0 or cost <= 0 then return nil end

  local coef = prof.coef * (p.coefScale or 1.0)
  local bonusHeal = hs.bonusHealing + d.dHealing + d.dSpirit * effectiveSpPerSpirit(prof, level, hs)
  if bonusHeal < 0 then bonusHeal = 0 end
  local perCast = baseHeal + bonusHeal * coef
  if perCast <= 0 then return nil end

  -- Spell Crit (including Intellect -> Spell Crit)
  local intCritScale = p.intCritScale or 1.0
  local dIntCrit
  if num(hs.intCritSlope) and hs.intCritSlope > 0 then
    dIntCrit = d.dInt * hs.intCritSlope * intCritScale
  else
    local intPerCrit = prof.intPerCrit60 * (level / 60)
    if intPerCrit < 10 then intPerCrit = 10 end
    dIntCrit = (d.dInt / intPerCrit) * intCritScale
  end
  local critPct = hs.crit + d.dCritPct + dIntCrit
  if critPct < 0 then critPct = 0 elseif critPct > 100 then critPct = 100 end
  local critMult = p.critMult or prof.critMult
  local critFactor = 1.0 + (critPct / 100.0) * (critMult - 1.0)
  if critFactor <= 0 then return nil end
  local aegisPct = effectiveAegisPct(prof, hs)
  local aegisPerCrit = (aegisPct > 0) and math.min(perCast * critMult * aegisPct, level * 20) or 0
  local effPerCast = perCast * critFactor + (critPct / 100.0) * aegisPerCrit

  -- Spell Haste -> cast time
  local hastePct = (num(hs.haste) and hs.haste or 0) + d.dHastePct
  if hastePct < 0 then hastePct = 0 end
  local hasteEff = p.hasteEff or 0.90
  local baseCast = p.castTime or prof.castTime
  local castSec = baseCast / (1.0 + (hastePct / 100.0) * hasteEff)
  if castSec <= 0.5 then castSec = 0.5 end

  local fightLen = ctx.fightLength * (p.fightScale or 1.0)
  local window = ctx.window * (p.fightScale or 1.0)
  if fightLen <= 0 then return nil end
  local cTime = fightLen / castSec

  -- Mana pool (exact 20-point Int break) + casting regen (MP5 + Spirit)
  local curInt = num(hs.intellect) and hs.intellect or 200
  local newInt = curInt + d.dInt
  if newInt < 0 then newInt = 0 end
  local manaPool = hs.manaPool + (manaFromInt(newInt) - manaFromInt(curInt))
  if manaPool <= 0 then return nil end

  local spiritSlope = (hs.spiritSlope or 0) * (p.spiritScale or 1.0)
  local regen = (num(hs.regenCasting) and hs.regenCasting or 0) + (d.dMP5 / 5.0) + d.dSpirit * spiritSlope
  if regen < 0 then regen = 0 end
  local bMana = manaPool + regen * window
  local wsRefund = effectiveWsRefund(prof, level, hs)
  if wsRefund > 0 then
    local critRate = (critPct / 100.0) / castSec
    local wsLockout = p.wsLockoutSec or H.PERTURB.wsLockoutSec
    local wsProcsPerSec = critRate / (1.0 + critRate * wsLockout)
    local wsManaPerSec = wsProcsPerSec * (manaPool * wsRefund)
    bMana = manaPool + (regen + wsManaPerSec) * window
  end

  -- Effective mana cost per cast (Holy Paladin Illumination crit refund!)
  local refund = p.critRefund ~= nil and p.critRefund or prof.critRefund
  if refund < 0 then refund = 0 elseif refund > 0.85 then refund = 0.85 end
  local effCost = cost * (1.0 - (critPct / 100.0) * refund)
  if effCost <= 1 then effCost = 1 end
  local cMana = bMana / effCost

  local casts = (cTime < cMana) and cTime or cMana
  local boundBy = (cTime <= cMana) and "time" or "mana"
  local M_heal
  if (prof.hotShare or 0) > 0 then
    local hsShare = p.hotShare or prof.hotShare
    if hsShare < 0.10 then hsShare = 0.10 elseif hsShare > 0.90 then hsShare = 0.90 end
    local castsDirect = (cTime < cMana) and cTime or cMana
    local cTimeHot = fightLen / baseCast
    local castsHot = (cTimeHot < cMana) and cTimeHot or cMana
    casts = (1.0 - hsShare) * castsDirect + hsShare * castsHot
    M_heal = casts * effPerCast
  else
    M_heal = effPerCast * casts
  end
  if not num(M_heal) or M_heal <= 0 then return nil end

  -- Bloom (DRUID resto only): HoT-expiry heal scaled by fight length
  -- (fightLen / bloomPeriodSec), at bloomPerSpirit x the side's Spirit.
  -- Added AFTER the cast product: no coef, no crit factor. The side's Spirit
  -- is the equipped total (`hs.spirit`, when present) plus the pair's delta.
  local bloom = 0
  local bloomRate = prof.bloomPerSpirit or 0
  if bloomRate > 0 then
    local spiritSide = (num(hs.spirit) and hs.spirit or 0) + d.dSpirit
    if spiritSide < 0 then spiritSide = 0 end
    local bloomPeriod = prof.bloomPeriodSec or 12.0
    local bloomExpirations = (fightLen / bloomPeriod) * (p.bloomScale or 1.0)
    bloom = spiritSide * bloomRate * bloomExpirations
  end

  if wandCtx == nil then
    return M_heal + bloom, {
      healTerm  = perCast,
      critTerm  = critFactor,
      castsTerm = casts,
      boundBy   = boundBy,
      cTime = cTime, cMana = cMana,
    }
  end

  local wandDps = wandCtx.baseWandDps + (d.dWandDps or 0)
  if not num(wandDps) or wandDps <= 0 then return nil end
  local w = (H.WAND_WEIGHT[ctx.key] or 0.04) * (p.wandWeightScale or 1.0)
  if w < 0.002 then w = 0.002 elseif w > 0.60 then w = 0.60 end
  local wandFactor = 1.0 + w * ((wandDps / wandCtx.baseWandDps) - 1.0)
  if not num(wandFactor) or wandFactor <= 0 then return nil end
  local M = M_heal * wandFactor + bloom
  if not num(M) or M <= 0 then return nil end

  return M, {
    healTerm  = perCast,
    critTerm  = critFactor,
    castsTerm = casts,
    boundBy   = boundBy,
    cTime = cTime, cMana = cMana,
    wandTerm  = wandFactor,
  }
end

local function perturbations(hs, prof, d, wandCtx)
  local pt = H.PERTURB
  local level = num(hs.level) and hs.level or 60
  local baseSpread = (level == 60) and pt.baseHeal or pt.levelScale
  local out = {
    { name = "coefficient high",  p = { coefScale = 1 + pt.coef } },
    { name = "coefficient low",   p = { coefScale = 1 - pt.coef } },
    { name = "base heal high",    p = { baseScale = 1 + baseSpread } },
    { name = "base heal low",     p = { baseScale = 1 - baseSpread } },
    { name = "fight length long", p = { fightScale = 1 + pt.fight } },
    { name = "fight length short",p = { fightScale = 1 - pt.fight } },
    { name = "spell cost high",   p = { costScale = 1 + pt.cost } },
    { name = "spell cost low",    p = { costScale = 1 - pt.cost } },
  }
  if d.dSpirit ~= 0 then
    out[#out + 1] = { name = "Spirit regen slope high", p = { spiritScale = 1 + pt.spirit } }
    out[#out + 1] = { name = "Spirit regen slope low",  p = { spiritScale = 1 - pt.spirit } }
    if (prof.bloomPerSpirit or 0) > 0 then
      local bDelta = prof.bloomScaleDelta or 0.50
      out[#out + 1] = { name = "Bloom expiration rate high", p = { bloomScale = 1.0 + bDelta } }
      out[#out + 1] = { name = "Bloom expiration rate low",  p = { bloomScale = 1.0 - bDelta } }
    end
  end
  if d.dCritPct ~= 0 or d.dInt ~= 0 then
    out[#out + 1] = { name = "crit multiplier high", p = { critMult = pt.critMultHigh } }
    if prof.critRefund > 0 then
      out[#out + 1] = { name = "crit mana refund low",  p = { critRefund = prof.critRefund - pt.critRefund } }
      out[#out + 1] = { name = "crit mana refund high", p = { critRefund = prof.critRefund + pt.critRefund } }
    end
    if effectiveWsRefund(prof, level, hs) > 0 then
      out[#out + 1] = { name = "Water Shield lockout short (D-10)", p = { wsLockoutSec = pt.wsLockoutLow } }
      out[#out + 1] = { name = "Water Shield lockout long (D-10)",  p = { wsLockoutSec = pt.wsLockoutHigh } }
    end
  end
  if d.dHastePct ~= 0 then
    out[#out + 1] = { name = "haste scaling low",  p = { hasteEff = pt.hasteEffLow } }
    out[#out + 1] = { name = "haste scaling high", p = { hasteEff = pt.hasteEffHigh } }
    if (prof.hotShare or 0) > 0 then
      local hsDelta = prof.hotShareDelta or 0.15
      out[#out + 1] = { name = "HoT share high", p = { hotShare = prof.hotShare + hsDelta } }
      out[#out + 1] = { name = "HoT share low",  p = { hotShare = prof.hotShare - hsDelta } }
    end
  end
  if d.dInt ~= 0 and num(hs.intCritSlope) and hs.intCritSlope > 0 then
    local meas = pt.intCritMeasured or 0.02
    out[#out + 1] = { name = "Int->Crit measured residual +2%", p = { intCritScale = 1 + meas } }
    out[#out + 1] = { name = "Int->Crit measured residual -2%", p = { intCritScale = 1 - meas } }
  elseif d.dInt ~= 0 and level ~= 60 then
    out[#out + 1] = { name = "Int->Crit level extrapolation +30%", p = { intCritScale = 1 + pt.levelScale } }
    out[#out + 1] = { name = "Int->Crit level extrapolation -30%", p = { intCritScale = 1 - pt.levelScale } }
  end
  if wandCtx ~= nil and (d.dWandDps or 0) ~= 0 then
    out[#out + 1] = { name = "wand weight +50%", p = { wandWeightScale = 1.50 } }
    out[#out + 1] = { name = "wand weight -50%", p = { wandWeightScale = 0.50 } }
  end
  if type(prof.castMixFast) == "table" then
    out[#out + 1] = { name = "Paladin cast-mix fast (FoL/Holy Shock)", p = prof.castMixFast }
  end
  return out
end

local function evaluateContext(hs, prof, ctx, candD, zeroD, wandCtx)
  local c0, cp = computeOutput(hs, prof, ctx, candD, nil, wandCtx)
  local e0, ep = computeOutput(hs, prof, ctx, zeroD, nil, wandCtx)
  if c0 == nil or e0 == nil then return nil end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil end

  local band, worst = 0, nil
  for _, item in ipairs(perturbations(hs, prof, candD, wandCtx)) do
    local c = computeOutput(hs, prof, ctx, candD, item.p, wandCtx)
    local e = computeOutput(hs, prof, ctx, zeroD, item.p, wandCtx)
    if c ~= nil and e ~= nil then
      local spread = math.abs((c - e) / e - margin)
      if spread > band then band, worst = spread, item.name end
    end
  end

  local decisive = math.abs(margin) > band and math.abs(margin) > H.FLOOR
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
  local castsAxis = (cp.boundBy == "mana") and "mana" or "haste"
  -- A REGIME CROSSING (boundBy changes between the two items) is not the old
  -- axis: going mana-bound -> time-bound at zero haste raises the casts term
  -- purely from mana and used to be labelled "haste". Decompose by the log
  -- share each driver contributes across the crossing.
  if cp.boundBy ~= ep.boundBy then
    local function mag(a, b)
      if type(a) ~= "number" or type(b) ~= "number" or a <= 0 or b <= 0 then
        return nil
      end
      return math.abs(math.log(a / b))
    end
    local hasteShare = mag(cp.cTime, ep.cTime)
    local manaShare
    if cp.boundBy == "mana" then
      manaShare = mag(cp.cMana, cp.cTime)
    else
      manaShare = mag(ep.cTime, ep.cMana)
    end
    if hasteShare ~= nil and manaShare ~= nil then
      if hasteShare > manaShare then
        castsAxis = "haste"
      else
        castsAxis = "mana"
      end
    end
  end
  local axes = {
    { "healing",   math.abs(math.log(cp.healTerm / ep.healTerm)) },
    { "spell crit",math.abs(math.log(cp.critTerm / ep.critTerm)) },
    { castsAxis,   math.abs(math.log(cp.castsTerm / ep.castsTerm)) },
  }
  if cp.wandTerm and ep.wandTerm then
    axes[#axes + 1] = { "wand DPS", math.abs(math.log(cp.wandTerm / ep.wandTerm)) }
  end
  local bestName, bestVal = "healing", -1
  for _, a in ipairs(axes) do
    if a[2] > bestVal then bestName, bestVal = a[1], a[2] end
  end
  return bestName
end

local function formatReason(verdict, ctx, driving, flip)
  local label = ctx.label .. " healing"
  local flipNote = ""
  if type(flip) == "table" then
    local fword = (flip.state == "UPGRADE") and "an upgrade" or "not an upgrade"
    flipNote = " It reads as " .. fword .. " for "
      .. H.CONTEXTS[flip.context].label:lower() .. " healing."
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
local ZERO_DELTA = {
  dHealing = 0, dInt = 0, dSpirit = 0, dMP5 = 0, dCritPct = 0, dHastePct = 0, dWandDps = 0,
}

local function buildCandDelta(cand, eq, mode, spiritMult)
  local wand = type(mode) == "table" and mode.wand == true
  local sMult = (type(spiritMult) == "number" and spiritMult > 0) and spiritMult or 1.0
  return {
    dHealing  = delta(cand, eq, "Healing") + delta(cand, eq, "SpellPower"),
    dInt      = delta(cand, eq, "Intellect"),
    dSpirit   = delta(cand, eq, "Spirit") * sMult,
    dMP5      = delta(cand, eq, "MP5"),
    dCritPct  = delta(cand, eq, "Crit") / H.CRIT_RATING_PER_PCT,
    dHastePct = delta(cand, eq, "Haste") / H.HASTE_RATING_PER_PCT,
    dWandDps  = wand and delta(cand, eq, "WandDps") or 0,
  }
end

--- True when the profile prices Spirit without a measured regen slope:
--- Druid Resto (`bloomPerSpirit`) and Holy Priest (`spPerSpirit`, throughput
--- only — the regen leg still reads nil `spiritSlope` as 0).
local function bloomPriced(prof, level, hs)
  return prof ~= nil and (
    (num(prof.bloomPerSpirit) and prof.bloomPerSpirit > 0) or
    effectiveSpPerSpirit(prof, level, hs) > 0
  )
end

local function resolveHealerSetup(spec, totals)
  local prof = resolveProfile(spec)
  if prof == nil then return nil, nil, nil, nil, "spec is not a healer profile", "not_healer_spec" end

  local hs, hWhy, hCause = resolveHealerTotals(totals)
  if hs == nil then return nil, nil, nil, nil, hWhy, hCause end

  local effHs = {}
  for k, v in pairs(hs) do effHs[k] = v end
  if effHs.level == nil then
    effHs.level = num(totals.level) and totals.level or (num(spec.level) and spec.level or 60)
  end
  if type(spec.spiritualGuidanceRank) == "number" then
    effHs.spiritualGuidanceRank = spec.spiritualGuidanceRank
  end
  if type(spec.divineAegisRank) == "number" then
    effHs.divineAegisRank = spec.divineAegisRank
  end
  if type(spec.waterShieldRank) == "number" then
    effHs.waterShieldRank = spec.waterShieldRank
  end
  if type(spec.tidalFocusRank) == "number" then
    effHs.tidalFocusRank = spec.tidalFocusRank
  end
  effHs.spiritMult = 1.0
  if prof == H.SPEC_PROFILES.DRUID.resto and not safeIsSecret(spec.livingSpiritRank) then
    local rawLS = spec.livingSpiritRank
    if type(rawLS) == "string" then rawLS = tonumber(rawLS) end
    if num(rawLS) then
      local r = math.floor(rawLS)
      if r < 0 then r = 0 elseif r > 3 then r = 3 end
      effHs.spiritMult = 1.0 + 0.05 * r
    end
  end

  -- Spirit prices ONLY through a slope MEASURED on the character. Touchstone's
  -- own §8.8 rule refuses a Spirit-moving pair without one rather than guessing,
  -- and v2 inherits that rule: an invented slope decides real gear choices while
  -- claiming an error band it cannot honour. Both spellings are accepted —
  -- `totals.spiritSlope` (this model's name) and `totals.spiritSlopeCasting`
  -- (the field Touchstone's measured edge already carries).
  effHs.spiritSlope =
    (num(hs.spiritSlope) and hs.spiritSlope >= 0 and hs.spiritSlope) or
    (num(totals.spiritSlope) and totals.spiritSlope >= 0 and totals.spiritSlope) or
    (num(totals.spiritSlopeCasting) and totals.spiritSlopeCasting >= 0 and totals.spiritSlopeCasting) or
    (type(totals.truth) == "table" and not safeIsSecret(totals.truth.spiritSlope)
      and num(totals.truth.spiritSlope) and totals.truth.spiritSlope >= 0 and totals.truth.spiritSlope) or
    nil

  local intCritSlope = nil
  if type(hs) == "table" and not safeIsSecret(hs.intCritSlope)
    and num(hs.intCritSlope) and hs.intCritSlope > 0 then
    intCritSlope = hs.intCritSlope
  elseif type(totals.truth) == "table" and not safeIsSecret(totals.truth.intCritSlope)
    and num(totals.truth.intCritSlope) and totals.truth.intCritSlope > 0 then
    intCritSlope = totals.truth.intCritSlope
  elseif not safeIsSecret(totals.intCritSlope)
    and num(totals.intCritSlope) and totals.intCritSlope > 0 then
    intCritSlope = totals.intCritSlope
  end
  effHs.intCritSlope = intCritSlope

  -- Absolute equipped Spirit, for the Bloom term: the healer snapshot when
  -- it carries one, else the arbitration totals' stat table (the shape
  -- Verdict hands every model). Absent both, Bloom falls back to the pair's
  -- Spirit delta alone (see computeOutput).
  effHs.spirit =
    (num(hs.spirit) and hs.spirit >= 0 and hs.spirit) or
    (type(totals.stats) == "table" and num(totals.stats.Spirit)
      and totals.stats.Spirit >= 0 and totals.stats.Spirit) or
    nil

  local ctxKey = (type(spec.context) == "string" and H.CONTEXTS[spec.context]) and spec.context or "leveling"
  local ctx = H.CONTEXTS[ctxKey]
  return prof, effHs, ctxKey, ctx, nil, nil
end

--- Prepare a cached counterfactual healer v2 scorer (Best in Bags v2).
--- Resolves profile, totals, Spirit slope, and baseline M once so candidate
--- stat-deltas can be scored and band-evaluated directly.
function H.prepareScorer(spec, totals, mode)
  local unmeasured = type(mode) == "table" and mode.unmeasured == true
  local prof, effHs, ctxKey, ctx, why, cause = resolveHealerSetup(spec, totals)
  if prof == nil then return nil, why, cause end

  local wandCtx = nil
  if type(mode) == "table" and mode.wand == true then
    local baseWandDps = (type(mode.wornWand) == "table" and num(mode.wornWand.dps) and mode.wornWand.dps > 0)
      and mode.wornWand.dps
      or (num(effHs.wandDps) and effHs.wandDps or nil)
    if not num(baseWandDps) or baseWandDps <= 0 then
      return nil, "healer totals are incomplete: WandDps is required for wand comparisons", "incomplete_totals"
    end
    wandCtx = { baseWandDps = baseWandDps }
  end

  local baseM, baseMeta = computeOutput(effHs, prof, ctx, ZERO_DELTA, nil, wandCtx)
  if baseM == nil or not num(baseM) or baseM <= 0 then
    return nil, "the healer v2 model could not produce a positive output", "no_output"
  end

  local spiritMeasured = effHs.spiritSlope ~= nil
  local bloom = bloomPriced(prof, effHs.level, effHs)
  local pricedWords = {
    Healing = true,
    SpellPower = true,
    Intellect = true,
    MP5 = true,
    Crit = true,
    Haste = true,
  }
  -- Spirit is priced with a measured slope — or, on a Bloom profile, by the
  -- Bloom leg alone (the regen leg still prices at 0 without a slope).
  if spiritMeasured or bloom then pricedWords.Spirit = true end
  if wandCtx ~= nil then pricedWords.WandDps = true end

  local baseByPerturb = {}
  local function getPerturbedBase(item)
    local cached = baseByPerturb[item.name]
    if cached == nil then
      local e = computeOutput(effHs, prof, ctx, ZERO_DELTA, item.p, wandCtx)
      cached = (e ~= nil and num(e) and e > 0) and e or false
      baseByPerturb[item.name] = cached
    end
    return cached or nil
  end

  local function resolveNetDelta(netStatDelta)
    if type(netStatDelta) ~= "table" then return ZERO_DELTA end
    local candD = buildCandDelta(netStatDelta, EMPTY_STATS, mode, effHs.spiritMult)
    if candD.dSpirit ~= 0 and not spiritMeasured and not bloom then
      if not unmeasured then
        return nil, "Spirit moves and the regen slope is unmeasured", "spirit_slope_unmeasured"
      end
      candD.dSpirit = 0
    end
    -- Bloom profile with no slope: dSpirit is PRESERVED — computeOutput
    -- prices the Bloom leg from it while the regen leg contributes 0
    -- (spiritSlope is nil, read as 0 there).
    return candD
  end

  local function scoreDelta(netStatDelta)
    local candD, sWhy, sCause = resolveNetDelta(netStatDelta)
    if candD == nil then return nil, sWhy, sCause end
    return computeOutput(effHs, prof, ctx, candD, nil, wandCtx)
  end

  local function evaluateDelta(netStatDelta)
    local candD, sWhy, sCause = resolveNetDelta(netStatDelta)
    if candD == nil then return nil, sWhy, sCause end
    local c0, cp = computeOutput(effHs, prof, ctx, candD, nil, wandCtx)
    if c0 == nil then
      return nil, "the healer v2 model could not produce a positive output", "no_output"
    end
    local margin = (c0 - baseM) / baseM
    if not num(margin) then
      return nil, "the healer v2 model could not produce a positive output", "no_output"
    end

    local band, bandSource = 0, nil
    local minMargin, minSource = margin, "nominal"
    local maxMargin, maxSource = margin, "nominal"
    for _, item in ipairs(perturbations(effHs, prof, candD, wandCtx)) do
      local c = computeOutput(effHs, prof, ctx, candD, item.p, wandCtx)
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
    model = "healer",
    context = ctxKey,
    baseM = baseM,
    baseMeta = baseMeta,
    pricedWords = pricedWords,
    -- The flag means "Spirit carries no price at all" (BestSet classifies
    -- the word unmeasured off it); a Bloom profile prices Spirit, so it
    -- stays false there even with no regen slope measured.
    spiritUnmeasured = unmeasured and not spiritMeasured and not bloom,
    spiritRegenUnmeasured = (unmeasured and not spiritMeasured and bloom) == true,
    scoreDelta = scoreDelta,
    evaluateDelta = evaluateDelta,
  }
end

--- Pure counterfactual healer v2 judge.
--- Returns `{ model="healer", state, reason, driving, margin, band, context, confidence }`
--- or `nil, why, cause` when refused.
---
--- `mode` is the optional fifth argument (S3 D8). With it omitted (every
--- legacy caller keeps the four-argument call) behaviour is exactly today's:
--- only the 7 PRICED words are priced and the result table has no `ignored`
--- key. With `mode.unmeasured == true` the closed 43-word unmeasured class is
--- ignored-and-named instead of refused, and Spirit without a measured slope
--- joins it (dSpirit zeroed) rather than refusing `spirit_slope_unmeasured`.
--- Only HealerAuthority passes the flag. Bloom profiles (DRUID resto) are
--- the one exception in both modes: dSpirit is preserved and judged on the
--- Bloom leg (regen leg 0), never refused or zeroed for the missing slope.
function H.judge(candStats, eqStats, spec, totals, mode)
  local unmeasured = type(mode) == "table" and mode.unmeasured == true
  local prof, effHs, ctxKey, ctx, why, cause = resolveHealerSetup(spec, totals)
  if prof == nil then return nil, why, cause end

  local cand = type(candStats) == "table" and candStats or {}
  local eq   = type(eqStats)   == "table" and eqStats   or {}
  local pWhy, pCause, pIgnored = checkPair(cand, eq, mode)
  if pWhy ~= nil then return nil, pWhy, pCause end
  local ignored = pIgnored or {}

  local wandCtx = nil
  if type(mode) == "table" and mode.wand == true then
    local baseWandDps = (num(eq.WandDps) and eq.WandDps > 0) and eq.WandDps
      or (num(effHs.wandDps) and effHs.wandDps or nil)
    if not num(baseWandDps) or baseWandDps <= 0 then
      return nil, "healer totals are incomplete: WandDps is required for wand comparisons", "incomplete_totals"
    end
    wandCtx = { baseWandDps = baseWandDps }
  end

  local candD = buildCandDelta(cand, eq, mode, effHs.spiritMult)
  local spiritRegenUnmeasured = (candD.dSpirit ~= 0 and effHs.spiritSlope == nil
    and bloomPriced(prof, effHs.level, effHs))

  if candD.dSpirit ~= 0 and effHs.spiritSlope == nil and not bloomPriced(prof, effHs.level, effHs) then
    if not unmeasured then
      return nil, "Spirit moves and the regen slope is unmeasured", "spirit_slope_unmeasured"
    end
    -- S3 D6: under the authority's mode Spirit without a measured slope is
    -- unmeasured-and-named, never a refusal: dSpirit is zeroed so it
    -- contributes nothing to the margin or the perturbations, and the word
    -- joins the ignored list (canonical order puts it last).
    candD.dSpirit = 0
    ignored[#ignored + 1] = "Spirit"
    if #ignored > 1 then table.sort(ignored, unmeasuredLess) end
  end
  -- Bloom profile with no slope: fall through with dSpirit intact. The
  -- regen leg contributes 0 (spiritSlope nil reads as 0 in computeOutput)
  -- and the Bloom leg prices the move; Spirit is NOT named as ignored,
  -- because it was priced.

  local verdict = evaluateContext(effHs, prof, ctx, candD, ZERO_DELTA, wandCtx)
  if verdict == nil then
    return nil, "the healer v2 model could not produce a positive output", "no_output"
  end

  local byContext, flip = {}, nil
  for _, key in ipairs(H.CONTEXT_ORDER) do
    local v = (key == ctxKey) and verdict or evaluateContext(effHs, prof, H.CONTEXTS[key], candD, ZERO_DELTA, wandCtx)
    if v ~= nil then
      byContext[key] = v
      if flip == nil and v.decisive and verdict.decisive and (v.margin > 0) ~= (verdict.margin > 0) then
        flip = { context = key, state = v.state, margin = v.margin }
      end
    end
  end

  local driving = drivingTerm(verdict.cp, verdict.ep)
  local reason = formatReason(verdict, ctx, driving, flip)
  local confidence = (effHs.level == 60) and "model" or "low"
  local out = {
    model = "healer",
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
  -- the unmeasured class (HealerAuthority). Without the flag the table is
  -- exactly today's — no `ignored` key.
  if unmeasured then out.ignored = ignored end
  if spiritRegenUnmeasured then out.spiritRegenUnmeasured = true end
  return out
end

-- Register cleanly into Verdict.models
local function registerWithVerdict()
  local V = rawget(_G, "Verdict")
  if type(V) ~= "table" then return end
  if type(V.registerModel) == "function" then
    pcall(V.registerModel, H)
  else
    V.models = V.models or {}
    local found = false
    for _, m in ipairs(V.models) do
      if m == H or (type(m) == "table" and m.name == H.name) then found = true break end
    end
    if not found then V.models[#V.models + 1] = H end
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
    unitEvents = { "UNIT_STATS", "UNIT_MAXPOWER", "UNIT_SPELL_HASTE" },
    onLoaded = registerWithVerdict,
    onEvent = function()
      if not inCombat() then H._cachedHealer = nil end
    end,
  })
end

return H
