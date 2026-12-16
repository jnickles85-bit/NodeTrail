-- MightiePack / Models / Threat — Tank Threat Opinion (Prot Paladin, Forever).
--
-- A7(b) model module built from the approved design
-- (`2026-12-15-a7b-tank-threat-opinion-design.md`) with Bruce's amendments:
--   * AM3: the declared talent profile per bracket is part of the reference sheet.
--   * §4.3: a closed-form relative-TPS model, sibling of `Tank.lua`.
--   * §4.6: the band comes from perturbing the declared sheet; if no band can
--     be produced the model REFUSES (it never defaults to a fixed band).
--   * §5: `postureVerdict(posture, s, t)` is the pure three-posture gate.
--
-- SHADOW ONLY — S2 IS GATED (spec v1.1 A9). This module attaches to
-- `pkg.Models.Threat` for direct use and tests, but it is NOT registered on
-- `Verdict.models` and `T.ENABLED = false`: no shipped path calls it, so no
-- shipped verdict, reason, row, tooltip or notification can move. It becomes a
-- verdict input only when A7(a) + S2 land, and then deliberately.
--
-- THE FORMULA (design §4.3):
--   SP_eff      = SPOW + SPHOLY + SpellDamage + HEAL / 3
--   AP          = 2 x STR + AP_gear
--   mainDPS     = WDN + AP / 14
--   critMelee%  = base + gearCRIT + AGI / agiPerCrit + INT / intPerCrit(level)
--   critSpell%  = base + gearCRIT + INT / intPerCrit(level)
--                 (§7.3, owner 2026-12-15: Agility feeds MELEE crit only —
--                  spell-tagged abilities take no AGI/agiPerCrit term)
--   hit%        = gearHIT + talent precision
--   blockEvents = min(blockChance% x incomingSwingsPerSec, HS_charges / HS_duration)
--   Threat      = SUM_abilities rate_a x hit_a(hit%, ctx) x crit_a(crit%)
--                               x (base_a(level) + k_a x SP_eff
--                                  + m_a x weaponTerm_a(AP, WDN))
--                               x RF(each Holy-tagged ability) x threatMult_a
--   margin      = (Threat(cand) - Threat(eq)) / Threat(eq)
-- The unit of the per-bracket table is:
--   "% of the reference character's TPS per +1 tooltip point".
--
-- DECLARED SHEET (design §4.1-§4.2, §7.1-§7.14). The reference character, rank
-- bases, rotation rates and reference weapon below are DECLARED. Five
-- spell-power coefficients were MEASURED BY THE OWNER in the 2026-12-15
-- in-game sitting (record `2026-12-15-a7b-measurement-record.md`: ΔSP = -8,
-- tooltip integers, ±1/8 resolution). Consecration's measured 0.375 is PER
-- 8 s CAST ("additional 122 damage over 8 sec" moved 122 -> 119 at ΔSP -8);
-- the sheet's rate is 1 tick/s and k is PER TICK, so k = 0.375 / 8 =
-- 0.046875 per tick (Vera review, PR #352 round 2). The other four:
-- Holy Strike additional Holy 0.25, Holy Shield per block 0.125, Seal of Fury
-- swing 0.125, Seal of Fury unleash (Judgement) 0.25. Those cells carry A5's
-- measured state plus the measured-by-owner marker; everything else stays
-- `formula-derived from a declared sheet`. The sheet's overall stamp stays
--   state = "formula-derived from a declared sheet", verified = false
-- and the band is produced by perturbing the declared numbers (§4.6): every
-- k_a +-25%, every base_a +-15%, critMult +-0.2, every rotation rate +-25%,
-- incomingSwingsPerSec +-25%, Holy Shield charges +-1, sub-60 Int->crit level
-- scaling +-30%, the disputed Consecration spell-hit segment, the contested
-- dungeon spell-hit cap (6% vs 11%), and the owner-reported (not
-- client-measured) Consecration-crit alternative (crit excluded).
--
-- THE WORD CLASSES (design §3):
--   PRICED   SpellPower, HolyPower, SpellDamage, Healing (1/3 of SP),
--            Intellect, Crit, Hit, Strength, AttackPower, Agility,
--            BlockChance, Defense (0.04% block chance per point only).
--   ZERO     Stamina, Armor, BonusArmor, Block (block value), Dodge, Parry,
--            RangedAttackPower, FeralAttackPower, HP5, the five off-school
--            powers, WandDps, the parser's 12 profession words and 6
--            resistance words (design §3: PRICED ZERO, declared, no
--            fallback); Spirit and MP5 from bracket 20-24 up.
--            A declared zero means "no threat effect" — the pair does NOT
--            fall back on this axis.
--   REFUSED  WeaponDps, WeaponSpeed, WeaponSkill (A7(d) owns weapons),
--            Expertise, ExpertiseRating, Haste, SpellPenetration (no weight
--            key), Spirit and MP5 below 20-24 (mana sub-model unmeasured, §7.8),
--            and any word the parser knows but this model does not classify.
--            A refused word makes the pair fall back (fail-closed).
--
-- NO CLIENT READ. The caller passes the threat pools in `totals` (a `threat`
-- table, or the live ChestAdvisor totals shape: bonusDamage / bonusHealing /
-- crit / stats.* / tank.blockChance / level). A missing weapon read and a
-- missing block-chance read fall back to the declared reference sheet — they
-- never call the client.
--
-- OPEN QUESTIONS carried as `unverified` / settled by the owner's 2026-12-15
-- in-game sitting (no invented precision):
--   §7.1 SETTLED (measured, ±1/8) for the five coefficients above; rank bases
--        stay declared (the read's tooltip bases differ from the declared
--        ones, so they are NOT promoted). Seal of Righteousness swing 0.125 /
--        unleash 0.375 were measured but SoR is not in the reference rotation
--        (design §2.1: the tank seal is Seal of Fury). Consecration's base
--        (48 over 8 s) did not move with SP in the read -> kept declared and
--        flagged. The mana shift (Consecration 173->320, Holy Strike 15->17)
--        was resolved as Holy Conduit + Benediction in Holy spec before the
--        respec, not a rank change -> all six slopes stand.
--   §7.2 Consecration ticks CAN crit — owner-reported / community source,
--        NOT client-measured: crit=true tagged `unverified`, and the no-crit
--        alternative is perturbed into the band.
--   §7.3 SETTLED (owner): Agility does NOT feed spell crit. AGI is a melee-crit
--        channel only; spell-tagged abilities (Judgement, Consecration) take
--        base + gear CRIT + INT/intPerCrit with no AGI/agiPerCrit term.
--        Melee-tagged abilities keep the declared formula (Int's melee
--        participation is left as previously declared, not measured).
--   §7.4 Holy Strike's weapon part (declared physical, the Holy part carries
--        RF); §7.5 dungeon spell-hit 11% declared, 6% perturbed into the band.
--   §7.5a the stock character sheet shows NO Hit line ("not shown"); the
--        disputed spell-hit 6% vs 11% stays inside the band as declared.
--   §7.6 the 60 row is unverified (no measured L60 threat anchor).
--   §7.7 SETTLED by the owner's unequip test: the API does NOT fold HEAL/3 into
--        GetSpellBonusDamage (weapon tooltip carried +27 damage / +80 healing;
--        ΔD 27, ΔH 80) -> SP_eff = raw SpellDamage + HEAL/3 stands.
--   §7.8 the mana sub-model is a declared `manaSecure` boolean only (Spirit/MP5
--        refused below 20-24, zero above; Int's mana channel off).
--   §7.10 Shieldsworn (Rank 1/1 passive, owner tooltip read 2026-12-15): Holy
--        Strike cooldown -4 s (10 s -> 6 s, measured); Holy Strike strikes
--        with the shield, triggering Shield Specialization / an active Holy
--        Shield without consuming charges, and allowing the paladin to block
--        spells for 6 s. Block value is NOT converted to damage -> BLOCK
--        (block value) stays threat-zero, CONFIRMED for the threat axis. The
--        sheet does not model the cooldown change; new channels noted and not
--        priced here: a per-Holy-Strike Holy Shield proc (6 s) and a
--        spell-block survival channel the survival model lacks.
--   R-1 Seal of Fury absorb (owner / community summary, not client-measured
--        beyond the tooltip): 100% of the swing's Holy damage since the Dec 7
--        hotfix, scaling with SP through that swing (measured swing k =
--        0.125/SP); bonus healing does NOT inflate it; a shield is required;
--        each landed melee swing that triggers the Seal's Holy damage builds
--        the shield. Not a threat term in this model (the amount banked per
--        swing is tagged declared); the survival model does not price it yet.
--   §7.11 Expertise/Haste still refused (no keys); §7.12 the perturbation list
--        above is the declared band sheet.
--
-- The per-bracket reference character (design §4.2) is the owner's live L47
-- read scaled by level/47: Int 130, Spirit 95, Healing 200, SpellPower 159,
-- Strength 170, Agility 75; plus hit 0%, crit 5% base, block chance 5% sub-60 /
-- 16% at 60, and a declared reference 1H weapon (50 DPS at 60, speed 2.0).

local _, pkg = ...

local T = {}
T.name = "threat"

-- S2 is gated (spec v1.1 A9): this module is deliberately NOT registered on
-- `Verdict.models` and its ENABLED flag is false, so no shipped path can call
-- it. Direct callers (`Threat.judge`, `Threat.postureVerdict`, `Threat.weightTable`)
-- work regardless — an authority gate controls wiring, not the calculator.
T.ENABLED = false
T.REGISTERED_WITH_VERDICT = false
T.FLOOR = 0.005 -- A2 gain floor: Upgrade iff net > max(band, 0.5%)
T.UNIT = "% of the reference character's TPS per +1 tooltip point"

-- A5's three-state words (spec A5) and the owner-measurement marker.
local STATE_MEASURED = "measured on live characters"
local STATE_DECLARED = "formula-derived from a declared sheet"
local STATE_UNVERIFIED = "unverified"
local MEASURED_BY_OWNER = "measured by owner — in-game sitting 2026-12-15, tooltip integers, ±1/8 resolution"

-- A5's three-state stamp. Every sheet carries this exact table.
-- MIXED SHEET (card t_f43fe3d7): the sheet's overall state stays
-- `formula-derived from a declared sheet` (never upgraded to measured); the
-- cells the owner measured carry `measured on live characters` plus the
-- measured-by-owner marker (per-ability `kState`/`kMeasuredByOwner`/`kTag`),
-- and unmeasured cells stay formula-derived.
T.STAMP = {
  state = "formula-derived from a declared sheet",
  verified = false,
  unverified = true,
  states = {
    "measured on live characters",
    "formula-derived from a declared sheet",
    "unverified",
  },
  measuredByOwner = true,
  measuredTag = MEASURED_BY_OWNER,
  measuredCells = {
    "consecration.k", "holy_strike_holy.k", "holy_shield.k",
    "seal_of_fury.k", "judgement.k",
  },
  declaredCells = {
    "all rank bases", "all rotation rates", "reference pools",
    "reference weapon", "talent profiles",
  },
  source = "A7(b) design §4.2-§4.4; owner L47 live read [C7] scaled x level/47; owner in-game measurement sitting 2026-12-15",
  note = "spell-power coefficients measured by the owner (±1/8 resolution); Consecration's measured slope is per 8 s cast (0.375/SP) and is converted to the sheet's per-tick k (0.375/8 = 0.046875 at 1 tick/s); rank bases, rotation rates, reference pools and weapon remain declared; Consecration tick crit is owner-reported / community source — not client-measured (unverified, carried in the band)",
}

if type(pkg) == "table" then
  pkg.Models = pkg.Models or {}
  pkg.Models.Threat = T
end

-- ── Rating / conversion constants ──────────────────────────────────────────
-- Same unit of record as Verdict.PERCENT_TO_RATING (rating points per 1%).
T.HIT_RATING_PER_PCT = 10
T.CRIT_RATING_PER_PCT = 14
T.BLOCK_RATING_PER_PCT = 5
T.DEFENSE_BLOCK_PCT = 0.04 -- Tank.lua: +0.04% block chance per available roll
T.AGI_PER_CRIT = 20        -- 20 Agi = 1% crit [C5]; melee-crit channel only (§7.3)
T.INT_PER_CRIT60 = 59.5    -- pack's intPerCrit60 law (Caster/Healer); L48 ~= 47.6
T.CRIT_MULT = 2.0          -- declared, §4.3; perturbed +-0.2
T.RF_MULT = 1.80           -- Righteous Fury, Dec 7 hotfix [C4]; +80%
T.HS_CHARGES = 4           -- Holy Shield charges per 10 s
T.HS_DURATION = 10

-- ── Contexts (design §4.3) ──────────────────────────────────────────────────
-- Hit caps are per attack type: melee/ranged 5/6/8%, spell 4/11/17%
-- (dungeon spell hit is contested 6% vs 11%, §7.5; 11% is declared and 6% is
-- perturbed into the band). incomingSwingsPerSec is the declared attacker
-- swing rate (tunable, perturbed +-25%).
T.CONTEXTS = {
  leveling = {
    key = "leveling", label = "Leveling",
    hitCaps = { melee = 5, ranged = 5, spell = 4 },
    incomingSwingsPerSec = 1.0,
  },
  dungeon = {
    key = "dungeon", label = "Dungeon",
    hitCaps = { melee = 6, ranged = 6, spell = 11 },
    incomingSwingsPerSec = 1.0,
  },
  raid = {
    key = "raid", label = "Raid",
    hitCaps = { melee = 8, ranged = 8, spell = 17 },
    incomingSwingsPerSec = 1.0,
  },
}
T.CONTEXT_ORDER = { "leveling", "dungeon", "raid" }

T.PERTURB = {
  coeff = 0.25,    -- every k_a +-25%
  base = 0.15,     -- every base_a +-15%
  critMult = 0.20, -- critMult +-0.2
  uptime = 0.25,   -- every rotation rate +-25%
  incoming = 0.25, -- incomingSwingsPerSec +-25%
  intCrit = 0.30,  -- sub-60 Int->crit level scaling +-30%
}

-- ── Profiles (Prot Paladin kit; the design's tank set) ─────────────────────
-- The threat kit is the Protection paladin kit on Forever. The three Prot
-- paladin weights keys share it; other tank classes have no declared threat
-- sheet yet and are excluded (fail-closed).
T.SPEC_PROFILES = {
  PALADIN = {
    prot = { kit = "prot_paladin" },
    prot_defensive = { kit = "prot_paladin" },
    prot_offensive = { kit = "prot_paladin" },
  },
}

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

--- True when this model owns the given spec (Prot Paladin, the design's tank set).
function T.applies(spec)
  local prof = resolveProfile(spec)
  return prof ~= nil
end

-- ── Brackets (design §4.4 / A4) ─────────────────────────────────────────────
T.BRACKETS = {
  { key = "1-4",   min = 1,  top = 4  },
  { key = "5-9",   min = 5,  top = 9  },
  { key = "10-14", min = 10, top = 14 },
  { key = "15-19", min = 15, top = 19 },
  { key = "20-24", min = 20, top = 24 },
  { key = "25-29", min = 25, top = 29 },
  { key = "30-34", min = 30, top = 34 },
  { key = "35-39", min = 35, top = 39 },
  { key = "40-44", min = 40, top = 44 },
  { key = "45-49", min = 45, top = 49 },
  { key = "50-54", min = 50, top = 54 },
  { key = "55-59", min = 55, top = 59 },
  { key = "60",    min = 60, top = 60 },
}
T.BRACKET_ORDER = {}
for _, b in ipairs(T.BRACKETS) do T.BRACKET_ORDER[#T.BRACKET_ORDER + 1] = b.key end

function T.bracketFor(level)
  if not num(level) then return nil end
  if level <= 4 then return "1-4" end
  if level >= 60 then return "60" end
  for _, b in ipairs(T.BRACKETS) do
    if level >= b.min and level <= b.top then return b.key end
  end
  return nil
end

-- ── The declared reference pools (design §4.2) ──────────────────────────────
T.REFERENCE = {
  scaleLevel = 47,
  intellect = 130,
  spirit = 95,
  healing = 200,
  spellPower = 159, -- the live bonusDamage read; Verdict folds SpellDamage into SPOW
  strength = 170,
  agility = 75,
  stamina = 190,
  armor = 3100,
  crit = 5,         -- base 5% (the harness's protTotals.crit = 5)
  hit = 0,          -- declared reference gear hit
  blockChanceSub60 = 5,
  blockChance60 = 16,
  weaponDps60 = 50, -- declared reference 1H weapon at 60, scaled by level/60
  weaponSpeed = 2.0,
}

-- ── Declared talent profile per bracket (AM3) ──────────────────────────────
-- Only the threat-relevant talents are enumerated; unspent / non-threat points
-- are not listed. `improvedRighteousFuryThreatBonus = 0` is deliberate: the
-- Classic +50% threat talent is gone on Forever (it is damage reduction only,
-- design §2.3). Reckoning is what gives BlockChance a sub-40 threat value.
-- §7.10 Shieldsworn (Rank 1/1 passive, owner tooltip read 2026-12-15) is
-- deliberately NOT a per-bracket talent field here: the sheet does not model
-- its Holy Strike cooldown -4 s (10 s -> 6 s) or the per-Holy-Strike Holy
-- Shield / Shield Specialization proc and 6 s spell-block survival channel.
-- Those channels are recorded in the ABILITY_DEFS comments and the header;
-- block value is not converted to damage, so BLOCK stays threat-zero.
local TALENT_BY_BRACKET = {
  ["1-4"]   = { precision = 0, ironCreed = 0, reckoning = 0, shieldSpecialization = 0, redoubt = 0, righteousFury = false, holyShield = false, hammerOfTheRighteous = false },
  ["5-9"]   = { precision = 0, ironCreed = 0, reckoning = 0, shieldSpecialization = 0, redoubt = 0, righteousFury = false, holyShield = false, hammerOfTheRighteous = false },
  ["10-14"] = { precision = 3, ironCreed = 2, reckoning = 0, shieldSpecialization = 0, redoubt = 0, righteousFury = false, holyShield = false, hammerOfTheRighteous = false },
  ["15-19"] = { precision = 3, ironCreed = 5, reckoning = 2, shieldSpecialization = 0, redoubt = 0, righteousFury = true,  holyShield = false, hammerOfTheRighteous = false },
  ["20-24"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 0, righteousFury = true,  holyShield = false, hammerOfTheRighteous = false },
  ["25-29"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 4, righteousFury = true,  holyShield = false, hammerOfTheRighteous = false },
  ["30-34"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 5, righteousFury = true,  holyShield = false, hammerOfTheRighteous = false },
  ["35-39"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 5, righteousFury = true,  holyShield = false, hammerOfTheRighteous = false },
  ["40-44"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 5, righteousFury = true,  holyShield = true,  hammerOfTheRighteous = true },
  ["45-49"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 5, righteousFury = true,  holyShield = true,  hammerOfTheRighteous = true },
  ["50-54"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 5, righteousFury = true,  holyShield = true,  hammerOfTheRighteous = true },
  ["55-59"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 5, righteousFury = true,  holyShield = true,  hammerOfTheRighteous = true },
  ["60"]    = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 3, redoubt = 5, righteousFury = true,  holyShield = true,  hammerOfTheRighteous = true },
}
for _, tal in pairs(TALENT_BY_BRACKET) do
  tal.improvedRighteousFuryThreatBonus = 0
  tal.manaSecure = true -- overwritten per bracket below
  tal.note = "declared threat-relevant talents only; non-threat points not listed"
end
for _, b in ipairs(T.BRACKETS) do
  TALENT_BY_BRACKET[b.key].manaSecure = (b.top >= 20)
end
T.TALENT_BY_BRACKET = TALENT_BY_BRACKET

-- ── Declared ability sheet (design §4.3, §7.1) ──────────────────────────────
-- base60 is the declared rank base at L60, scaled down by level/60 in the
-- per-bracket sheet (a declared linear rank curve — unverified). k is the
-- declared spell-power coefficient. Unlock levels: Holy Strike 6, Retribution
-- Aura 6, Seal of Fury 10, Judgement 10, Righteous Fury 16, Consecration 20,
-- Hammer of the Righteous 40, Holy Shield 40. `holy=true` abilities take
-- Righteous Fury (1.80). `ironCreed=true` takes +5%/rank on Holy Strike.
-- `hitType`: melee / ranged / spell (per-ability caps) or none (no hit roll).
local ABILITY_DEFS = {
  -- white swings: main-hand DPS (weapon DPS + AP/14) through the weapon term.
  {
    id = "white", label = "white swings", unlockTop = 1,
    base60 = 0, k = 0, rateKind = "swing",
    hitType = "melee", crit = true, critType = "melee", holy = false,
    weaponKind = "white", weaponM = 1, threatMult = 1,
  },
  -- Retribution Aura: flat Holy damage to attackers, rank 5 = 30 vs 20 [S: C1];
  -- SP scaling unverified -> kept a constant in TPS (design §2.1).
  {
    id = "retribution_aura", label = "Retribution Aura", unlockTop = 6,
    base60 = 30, k = 0, rateKind = "incoming",
    hitType = "none", crit = false, holy = true, threatMult = 1,
  },
  -- Holy Strike (unlock 6): "43% weapon damage plus an additional 41-48 as
  -- Holy damage" (owner tooltip, Rank 6 at L48, 2026-12-15). Declared physical
  -- (no RF) for the weapon part (answers §7.4 by declaration); the Holy part's
  -- rank base stays declared (base60 93, from the client-read 81-105).
  -- §7.10 Shieldsworn (Rank 1/1 passive, at 40 per the leveling note; owner
  -- tooltip read 2026-12-15): Holy Strike cooldown -4 s (10 s -> 6 s measured)
  -- and it strikes with the shield, triggering Shield Specialization / an
  -- active Holy Shield without consuming charges and allowing the paladin to
  -- block spells for 6 s. NOT modelled here: rotation rates stay declared and
  -- the cooldown change is not applied; the new channels are noted (a
  -- per-Holy-Strike Holy Shield proc, a spell-block survival channel the
  -- survival model lacks). Block value is NOT converted to damage.
  {
    id = "holy_strike_weapon", label = "Holy Strike (weapon part)", unlockTop = 6,
    base60 = 0, k = 0, rate = 1 / 12,
    hitType = "melee", crit = true, critType = "melee", holy = false,
    weaponKind = "hs", weaponM = 0.40, threatMult = 1, ironCreed = true,
  },
  {
    id = "holy_strike_holy", label = "Holy Strike (Holy part)", unlockTop = 6,
    base60 = 93, k = 0.25, rate = 1 / 12,
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "melee", crit = true, critType = "melee", holy = true, threatMult = 1, ironCreed = true,
  },
  -- Seal of Fury (unlock 10): 29 Holy on a landed melee swing at Rank 5 / L48
  -- (owner tooltip, 2026-12-15); the SP coefficient is the measured swing
  -- slope 0.125 (29 -> 28 at ΔSP -8, ±1/8, owner sitting 2026-12-15); the
  -- rank base stays declared (base60 35).
  -- R-1 (owner / community summary, not client-measured beyond the tooltip):
  -- while a shield is equipped each landed melee swing that triggers this
  -- Seal's Holy damage also builds an absorb shield equal to 100% of the
  -- Holy damage dealt (Dec 7 hotfix); it scales with SP through this swing
  -- (measured swing k = 0.125), bonus healing does NOT inflate it, a shield is
  -- required, and the amount banked per swing is tagged declared. The absorb
  -- is a survival channel, not a threat term here (design §7.14 / R-1).
  {
    id = "seal_of_fury", label = "Seal of Fury", unlockTop = 10,
    base60 = 35, k = 0.125, rateKind = "swing",
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "melee", crit = true, critType = "melee", holy = true, threatMult = 1,
  },
  -- Judgement (unlock 10): ranged hit since the Nov 11 hotfix [S: C5]. The
  -- tooltip carries no numbers (seal-dependent); the SP coefficient is the
  -- measured Seal of Fury unleash slope 0.25 (126-135 -> 124-133 at ΔSP -8,
  -- ±1/8, owner sitting 2026-12-15). The rank base stays declared (base60 60).
  -- §7.3: a spell-tagged ability (spell crit, not melee crit).
  {
    id = "judgement", label = "Judgement (Seal of Fury unleash)", unlockTop = 10,
    base60 = 60, k = 0.25, rate = 1 / 10,
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "ranged", crit = true, critType = "spell", holy = true, threatMult = 1,
  },
  -- Consecration (unlock 20): one tick/s, 8 ticks per 8 s cast. The measured
  -- tooltip delta is PER CAST ("additional 122 damage over 8 sec" moved
  -- 122 -> 119 at ΔSP -8, ±1/8, owner sitting 2026-12-15): 0.375 per SP per
  -- cast. The sheet's k is PER TICK (the formula multiplies k by rate =
  -- 1 tick/s), so k = 0.375 / 8 = 0.046875 per tick. Entering 0.375 per tick
  -- made an 8 s cast deal 8x the measured slope (Vera review, PR #352 round
  -- 2). The SP coefficient is measured; the rank base stays declared
  -- (base60 30 is per tick: 24/tick at L48 = 192 over 8 s ~ tooltip 170).
  -- FLAG: the tooltip base (48 over 8 s) did not move with SP in the read,
  -- so it stays declared and is NOT promoted to measured.
  -- §7.2: ticks CAN crit — owner-reported / community source, NOT
  -- client-measured: crit=true tagged `unverified`, and the no-crit
  -- alternative is perturbed into the band. Its spell-hit tagging is the
  -- disputed segment carried inside the band (§7.5a). The mana shift across
  -- the sitting (173 -> 320) was resolved as Holy Conduit + Benediction in
  -- Holy spec, not a rank change -> the slope stands.
  {
    id = "consecration", label = "Consecration", unlockTop = 20,
    base60 = 30, k = 0.046875, rate = 1.0,
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "spell", crit = true, critType = "spell",
    critState = STATE_UNVERIFIED,
    critTag = "owner-reported / community source — not client-measured",
    holy = true, threatMult = 1,
  },
  -- Reckoning: 40% chance at 5/5 = 8%/rank after a melee block [S: C1/C2];
  -- the reason BlockChance has a sub-40 threat value (AM3).
  {
    id = "reckoning", label = "Reckoning", unlockTop = 15,
    base60 = 0, k = 0, rateKind = "reckon",
    hitType = "melee", crit = true, critType = "melee", holy = false,
    weaponKind = "swing", weaponM = 1, threatMult = 1,
  },
  -- Hammer of the Righteous (unlock 40): Holy damage = 3x main-hand DPS [S: C1/C2].
  {
    id = "hammer", label = "Hammer of the Righteous", unlockTop = 40,
    base60 = 0, k = 0, rate = 1 / 6,
    hitType = "melee", crit = true, critType = "melee", holy = true,
    weaponKind = "hammer", weaponM = 3, threatMult = 1,
  },
  -- Holy Shield (unlock ~40): 110-221 per block (client-read), Dec 7 -18% cut
  -- -> declared average ~136; +20% threat [S: C2/C12], 4 charges / 10 s.
  -- Declared no hit roll (block damage; §7.5) and crit=false. Measured SP
  -- coefficient 0.125 per block (96 -> 95 at ΔSP -8, ±1/8, owner sitting
  -- 2026-12-15); the rank base stays declared. Block value is flat-vs-BV
  -- confirmed NOT converted to damage by Shieldsworn (§7.10) -> BLOCK stays
  -- threat-zero.
  {
    id = "holy_shield", label = "Holy Shield", unlockTop = 40,
    base60 = 136, k = 0.125, rateKind = "block",
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "none", crit = false, holy = true, threatMult = 1.20,
  },
}
-- Measured by the owner but NOT in the reference rotation (design §2.1): the
-- tank seal is Seal of Fury. Seal of Righteousness swing k = 0.125 (23-65 ->
-- 22-64 at ΔSP -8) and unleash k = 0.375 (167-178 -> 164-175), ±1/8, owner
-- sitting 2026-12-15. SoR stays out of the rotation until confirmed.

local function buildSheet(key, top)
  local tal = TALENT_BY_BRACKET[key]
  local scale = top / T.REFERENCE.scaleLevel
  local abilities = {}
  for _, def in ipairs(ABILITY_DEFS) do
    local include = top >= def.unlockTop
    if def.id == "reckoning" and tal.reckoning <= 0 then include = false end
    if include then
      local a = {}
      for k, v in pairs(def) do a[k] = v end
      a.base = (def.base60 or 0) * (top / 60)
      -- Per-cell A5 states: only cells the owner measured carry the measured
      -- state + measured-by-owner marker; every other cell stays declared
      -- (spec A5; card t_f43fe3d7).
      a.kState = def.kState or STATE_DECLARED
      a.baseState = def.baseState or STATE_DECLARED
      a.rateState = def.rateState or STATE_DECLARED
      if a.critState == nil then a.critState = STATE_DECLARED end
      abilities[#abilities + 1] = a
    end
  end
  local ref = {
    intellect = T.REFERENCE.intellect * scale,
    spirit = T.REFERENCE.spirit * scale,
    bonusHealing = T.REFERENCE.healing * scale,
    spellPower = T.REFERENCE.spellPower * scale,
    holyPower = 0,
    spellDamage = 0, -- SpellDamage folds onto SPOW; the sheet stores it once
    strength = T.REFERENCE.strength * scale,
    agility = T.REFERENCE.agility * scale,
    crit = T.REFERENCE.crit,
    hit = T.REFERENCE.hit,
    blockChance = (top >= 60) and T.REFERENCE.blockChance60 or T.REFERENCE.blockChanceSub60,
    weaponDps = T.REFERENCE.weaponDps60 * (top / 60),
    weaponSpeed = T.REFERENCE.weaponSpeed,
  }
  return {
    key = key,
    top = top,
    declared = true,
    talentProfile = tal,
    abilities = abilities,
    reference = ref,
    agiPerCrit = T.AGI_PER_CRIT,
    intPerCrit60 = T.INT_PER_CRIT60,
    critMult = T.CRIT_MULT,
    righteousFuryMult = T.RF_MULT,
    stamp = T.STAMP,
    unit = T.UNIT,
    -- §7.6: no measured L60 threat anchor; the 60 row is unverified like the rest.
    unverifiedReason = (top >= 60)
      and "no measured L60 threat anchor (open question §7.6); declared sheet only"
      or "declared sheet: coefficients and rank bases unmeasured on Forever (open question §7.1)",
  }
end

T.SHEETS = {}
for _, b in ipairs(T.BRACKETS) do T.SHEETS[b.key] = buildSheet(b.key, b.top) end

-- ── Word classification (design §3) ─────────────────────────────────────────
local PRICED_WORDS = {
  SpellPower = true, HolyPower = true, SpellDamage = true, Healing = true,
  Intellect = true, Crit = true, Hit = true, Strength = true,
  AttackPower = true, Agility = true, BlockChance = true, Defense = true,
}
local PRICED_ORDER = {
  "SpellPower", "SpellDamage", "HolyPower", "Healing", "Intellect", "Crit",
  "Hit", "Strength", "AttackPower", "Agility", "BlockChance", "Defense",
}

local DECLARED_ZERO_WORDS = {
  Stamina = true, Armor = true, BonusArmor = true, Block = true,
  Dodge = true, Parry = true, RangedAttackPower = true,
  FeralAttackPower = true, HP5 = true,
  FirePower = true, FrostPower = true, ShadowPower = true,
  NaturePower = true, ArcanePower = true, WandDps = true,
  -- Design §3: the parser's 12 profession + 6 resistance KNOWN words
  -- (Verdict.lua's KNOWN table) are PRICED ZERO (declared, no fallback).
  -- They are not combat stats, so they must not fall through to refused.
  Herbalism = true, Mining = true, Skinning = true, Fishing = true,
  Cooking = true, FirstAid = true, Enchanting = true, Alchemy = true,
  Blacksmithing = true, Leatherworking = true, Tailoring = true,
  Engineering = true,
  HolyResistance = true, FireResistance = true, NatureResistance = true,
  FrostResistance = true, ShadowResistance = true, ArcaneResistance = true,
}
local ZERO_ORDER = {
  "Stamina", "Armor", "BonusArmor", "Block", "Dodge", "Parry",
  "RangedAttackPower", "FeralAttackPower", "HP5",
  "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "WandDps",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
  "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring",
  "Engineering",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}

local REFUSED_WORDS = {
  WeaponDps = true, WeaponSpeed = true, WeaponSkill = true,
  Expertise = true, ExpertiseRating = true, Haste = true,
  SpellPenetration = true,
}
local REFUSED_ORDER = {
  "WeaponDps", "WeaponSpeed", "WeaponSkill",
  "Expertise", "ExpertiseRating", "Haste", "SpellPenetration",
}

local function classifyWord(word, top)
  if PRICED_WORDS[word] then return "priced" end
  if word == "Spirit" or word == "MP5" then
    if top >= 20 then return "zero" end
    return "refused" -- mana sub-model unmeasured below 20-24 (§7.8)
  end
  if DECLARED_ZERO_WORDS[word] then return "zero" end
  if REFUSED_WORDS[word] then return "refused" end
  return "refused" -- unknown word: fail closed, never a silent zero
end

--- Public read of the same classification for one level (S2's A3 word walk):
--- the bracket's top level is what `classifyWord` reads (Spirit/MP5 below 20).
function T.wordClass(word, level)
  local lv = num(level) and level or 60
  local sheet = T.SHEETS[T.bracketFor(lv)]
  local top = (sheet and num(sheet.top)) and sheet.top or lv
  if type(word) ~= "string" then return nil end
  return classifyWord(word, top)
end

local function delta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

local function buildDelta(cand, eq)
  local dStr = delta(cand, eq, "Strength")
  return {
    dSP_eff = delta(cand, eq, "SpellPower") + delta(cand, eq, "HolyPower")
      + delta(cand, eq, "SpellDamage") + delta(cand, eq, "Healing") / 3,
    dInt = delta(cand, eq, "Intellect"),
    dAgi = delta(cand, eq, "Agility"),
    dCritRating = delta(cand, eq, "Crit"),
    dHitRating = delta(cand, eq, "Hit"),
    dAP = delta(cand, eq, "AttackPower") + 2 * dStr,
    dBlockChanceRating = delta(cand, eq, "BlockChance"),
    dDefense = delta(cand, eq, "Defense"),
    dWDN = delta(cand, eq, "WeaponDps"),
  }
end
local ZERO_DELTA = {
  dSP_eff = 0, dInt = 0, dAgi = 0, dCritRating = 0, dHitRating = 0,
  dAP = 0, dBlockChanceRating = 0, dDefense = 0, dWDN = 0,
}

local function checkPair(cand, eq, top)
  local moved, pricedMove, unpriced = false, false, nil
  local seen = {}
  for _, side in ipairs({ cand, eq }) do
    for word in pairs(side) do
      if type(word) == "string" and not seen[word] then
        seen[word] = true
        local cv = num(cand[word]) and cand[word] or 0
        local ev = num(eq[word]) and eq[word] or 0
        if cv ~= ev then
          moved = true
          local cls = classifyWord(word, top)
          if cls == "priced" then
            pricedMove = true
          elseif cls == "refused" then
            unpriced = unpriced or word
          end
        end
      end
    end
  end
  if not moved then
    return nil, false, "moves_nothing", "the pair moves nothing: there is no trade to arbitrate"
  end
  if unpriced ~= nil then
    return nil, false, "moves_unpriced",
      "the pair moves " .. unpriced .. ", which the tank threat model does not price"
  end
  return true, pricedMove, nil, nil
end

-- ── Totals snapshot (no client read) ───────────────────────────────────────
local function resolveThreatTotals(spec, totals, sheet)
  if type(totals) ~= "table" then
    return nil, "no totals: the model needs the character's own numbers", "no_totals"
  end
  if totals.secret == true then
    return nil, "totals are secret: the client would not hand them over", "secret_totals"
  end
  local ts = type(totals.threat) == "table" and totals.threat or nil
  local snap
  if ts ~= nil then
    snap = {
      spellPower = num(ts.spellPower) and ts.spellPower or nil,
      holyPower = num(ts.holyPower) and ts.holyPower or 0,
      spellDamage = num(ts.spellDamage) and ts.spellDamage or 0,
      bonusHealing = num(ts.bonusHealing) and ts.bonusHealing or 0,
      intellect = num(ts.intellect) and ts.intellect or 0,
      strength = num(ts.strength) and ts.strength or 0,
      agility = num(ts.agility) and ts.agility or 0,
      crit = num(ts.crit) and ts.crit or nil,
      hit = num(ts.hit) and ts.hit or 0,
      attackPower = num(ts.attackPower) and ts.attackPower or nil,
      blockChance = num(ts.blockChance) and ts.blockChance or nil,
      weaponDps = num(ts.weaponDps) and ts.weaponDps or nil,
      weaponSpeed = num(ts.weaponSpeed) and ts.weaponSpeed or nil,
      manaPool = num(ts.manaPool) and ts.manaPool or 0,
    }
  else
    local stats = type(totals.stats) == "table" and totals.stats or {}
    local sp = num(totals.bonusDamage) and totals.bonusDamage
      or (num(totals.spellPower) and totals.spellPower or nil)
    local crit = num(totals.crit) and totals.crit or nil
    if sp == nil or crit == nil then
      return nil, "threat totals are incomplete: spell power and crit are required", "incomplete_totals"
    end
    local str = num(stats.Strength) and stats.Strength
      or (num(totals.strength) and totals.strength or 0)
    snap = {
      spellPower = sp,
      holyPower = num(totals.holyPower) and totals.holyPower or 0,
      spellDamage = num(totals.spellDamage) and totals.spellDamage or 0,
      bonusHealing = num(totals.bonusHealing) and totals.bonusHealing or 0,
      intellect = num(stats.Intellect) and stats.Intellect
        or (num(totals.intellect) and totals.intellect or 0),
      strength = str,
      agility = num(stats.Agility) and stats.Agility
        or (num(totals.agility) and totals.agility or 0),
      crit = crit,
      hit = num(totals.spellHit) and totals.spellHit
        or (num(totals.hit) and totals.hit
          or (type(spec) == "table" and num(spec.playerHit) and spec.playerHit or 0)),
      attackPower = num(totals.attackPower) and totals.attackPower or nil,
      blockChance = num(totals.blockChance) and totals.blockChance
        or (type(totals.tank) == "table" and num(totals.tank.blockChance)
            and totals.tank.blockChance or nil),
      weaponDps = nil,
      weaponSpeed = nil,
      manaPool = num(totals.pool) and totals.pool or 0,
    }
  end

  -- Secret screen over every numeric pool (a secret value must never be used
  -- in arithmetic — and must never be cached).
  for _, k in ipairs({ "spellPower", "holyPower", "spellDamage", "bonusHealing",
    "intellect", "strength", "agility", "crit", "hit", "attackPower",
    "blockChance", "weaponDps", "weaponSpeed", "manaPool" }) do
    if safeIsSecret(snap[k]) then
      return nil, "totals are secret: the client would not hand them over", "secret_totals"
    end
  end

  if not num(snap.spellPower) or snap.spellPower < 0 then
    return nil, "threat totals are incomplete: spell power is not a number", "incomplete_totals"
  end
  if not num(snap.crit) or snap.crit < 0 then
    return nil, "threat totals are incomplete: crit is not a number", "incomplete_totals"
  end
  local ref = sheet.reference
  if snap.blockChance == nil then snap.blockChance = ref.blockChance end
  if snap.weaponDps == nil then snap.weaponDps = ref.weaponDps end
  if snap.weaponSpeed == nil then snap.weaponSpeed = ref.weaponSpeed end
  if snap.attackPower == nil then snap.attackPower = 2 * snap.strength end
  return snap, nil, nil
end

-- ── Core relative-TPS calculator (design §4.3) ─────────────────────────────
local function computeThreat(snap, sheet, ctx, d, p)
  p = p or {}
  local tal = sheet.talentProfile
  local top = sheet.top
  local weaponSpeed = snap.weaponSpeed or sheet.reference.weaponSpeed
  if not num(weaponSpeed) or weaponSpeed <= 0 then return nil end

  local intPerCrit = (sheet.intPerCrit60 or T.INT_PER_CRIT60) * (top / 60)
    * (p.intCritScale or 1)
  if intPerCrit < 1 then intPerCrit = 1 end
  local agiPerCrit = sheet.agiPerCrit or T.AGI_PER_CRIT
  if agiPerCrit < 1 then agiPerCrit = 1 end

  -- §7.3 (owner 2026-12-15): Agility feeds MELEE crit only. Spell-tagged
  -- abilities (Judgement, Consecration) take base + gear crit + Int; the
  -- AGI/agiPerCrit term is not a spell-crit channel. The merged gear crit stat
  -- and Int count for spells; melee-tagged abilities keep the declared formula.
  local critBase = (snap.crit or 0)
    + ((d.dCritRating or 0) / T.CRIT_RATING_PER_PCT)
  local intCritTerm = ((snap.intellect or 0) + (d.dInt or 0)) / intPerCrit
  local agiCritTerm = ((snap.agility or 0) + (d.dAgi or 0)) / agiPerCrit
  local function clampPct(v)
    if v < 0 then return 0 elseif v > 100 then return 100 end
    return v
  end
  local meleeCritPct = clampPct(critBase + agiCritTerm + intCritTerm)
  local spellCritPct = clampPct(critBase + intCritTerm)
  local critMult = p.critMult or sheet.critMult or T.CRIT_MULT
  if critMult < 1 then critMult = 1 end

  local hitPct = (snap.hit or 0) + (tal.precision or 0) * 1.0
    + ((d.dHitRating or 0) / T.HIT_RATING_PER_PCT)
  if hitPct < 0 then hitPct = 0 end

  local spellCap = ctx.hitCaps.spell
  if ctx.key == "dungeon" and p.spellDungeonCap then spellCap = p.spellDungeonCap end

  local spEff = (snap.spellPower or 0) + (snap.holyPower or 0)
    + (snap.spellDamage or 0) + ((snap.bonusHealing or 0) / 3)
    + (d.dSP_eff or 0)
  if spEff < 0 then spEff = 0 end

  local ap = (snap.attackPower or (2 * (snap.strength or 0))) + (d.dAP or 0)
  if ap < 0 then ap = 0 end
  local wdn = (snap.weaponDps or sheet.reference.weaponDps or 0) + (d.dWDN or 0)
  if wdn < 0 then wdn = 0 end
  local mainDPS = wdn + ap / 14
  local weaponDamage = mainDPS * weaponSpeed

  local bcPct = (snap.blockChance or sheet.reference.blockChance or 0)
    + ((d.dBlockChanceRating or 0) / T.BLOCK_RATING_PER_PCT)
    + ((d.dDefense or 0) * T.DEFENSE_BLOCK_PCT)
  if bcPct < 0 then bcPct = 0 elseif bcPct > 100 then bcPct = 100 end

  local incoming = (ctx.incomingSwingsPerSec or 1.0) * (p.incomingScale or 1.0)
  local hsCharges = p.hsCharges or T.HS_CHARGES
  local blockEvents = 0
  if tal.holyShield then
    blockEvents = (bcPct / 100) * incoming
    local cap = hsCharges / T.HS_DURATION
    if blockEvents > cap then blockEvents = cap end
  end
  local reckonEvents = (bcPct / 100) * incoming * 0.08 * (tal.reckoning or 0)

  local total, terms = 0, {}
  for _, a in ipairs(sheet.abilities) do
    local rate
    if a.rateKind == "swing" then
      rate = 1 / weaponSpeed
    elseif a.rateKind == "block" then
      rate = blockEvents
    elseif a.rateKind == "reckon" then
      rate = reckonEvents
    elseif a.rateKind == "incoming" then
      rate = incoming
    else
      rate = a.rate or 0
    end
    if p.rateScale ~= nil then
      local s = p.rateScale[a.id]
      if s ~= nil then rate = rate * s end
    end

    local hitFactor, hitType = 1.0, a.hitType or "none"
    if p.consecrationNoHit and a.id == "consecration" then hitType = "none" end
    if hitType ~= "none" then
      local cap = ctx.hitCaps[hitType] or 0
      if hitType == "spell" then cap = spellCap end
      local miss = cap - hitPct
      if miss < 0 then miss = 0 elseif miss > 100 then miss = 100 end
      hitFactor = (100 - miss) / 100
    end

    local critFactor = 1.0
    if a.crit then
      local critPct = (a.critType == "spell") and spellCritPct or meleeCritPct
      critFactor = 1.0 + (critPct / 100) * (critMult - 1.0)
      -- §7.2: the no-crit alternative for Consecration (owner-reported,
      -- not client-measured) is perturbed into the band.
      if p.consecrationNoCrit and a.id == "consecration" then critFactor = 1.0 end
    end

    local base = a.base or 0
    if p.baseScale ~= nil then
      local s = p.baseScale[a.id]
      if s ~= nil then base = base * s end
    end
    local k = a.k or 0
    if p.kScale ~= nil then
      local s = p.kScale[a.id]
      if s ~= nil then k = k * s end
    end

    local weaponTerm = 0
    if a.weaponKind == "white" or a.weaponKind == "swing" then
      weaponTerm = (a.weaponM or 1) * weaponDamage
    elseif a.weaponKind == "hammer" then
      weaponTerm = (a.weaponM or 1) * mainDPS
    end

    local rf = 1.0
    if a.holy and tal.righteousFury then rf = sheet.righteousFuryMult or T.RF_MULT end
    local mult = a.threatMult or 1.0
    if a.ironCreed then mult = mult * (1 + 0.05 * (tal.ironCreed or 0)) end

    local contrib = rate * hitFactor * critFactor
      * (base + k * spEff + weaponTerm) * rf * mult
    if not num(contrib) or contrib < 0 then contrib = 0 end
    total = total + contrib
    terms[a.id] = contrib
  end
  if not num(total) or total <= 0 then return nil end
  return total, terms
end

-- ── Band: perturb the declared sheet (design §4.6) ──────────────────────────
local function buildPerturbations(sheet, ctx)
  local P = T.PERTURB
  local out = {}
  local function add(name, p) out[#out + 1] = { name = name, p = p } end
  for _, a in ipairs(sheet.abilities) do
    if (a.k or 0) > 0 then
      local up, dn = {}, {}
      up[a.id] = 1 + P.coeff
      dn[a.id] = 1 - P.coeff
      add("spell coefficient " .. a.id .. " +25%", { kScale = up })
      add("spell coefficient " .. a.id .. " -25%", { kScale = dn })
    end
    if (a.base or 0) > 0 then
      local up, dn = {}, {}
      up[a.id] = 1 + P.base
      dn[a.id] = 1 - P.base
      add("base damage " .. a.id .. " +15%", { baseScale = up })
      add("base damage " .. a.id .. " -15%", { baseScale = dn })
    end
    if a.rateKind ~= nil or (a.rate or 0) > 0 then
      local up, dn = {}, {}
      up[a.id] = 1 + P.uptime
      dn[a.id] = 1 - P.uptime
      add("rotation uptime " .. a.id .. " +25%", { rateScale = up })
      add("rotation uptime " .. a.id .. " -25%", { rateScale = dn })
    end
  end
  add("crit multiplier +0.2", { critMult = sheet.critMult + P.critMult })
  add("crit multiplier -0.2", { critMult = sheet.critMult - P.critMult })
  add("incoming swings +25%", { incomingScale = 1 + P.incoming })
  add("incoming swings -25%", { incomingScale = 1 - P.incoming })
  if sheet.talentProfile.holyShield then
    add("Holy Shield charges +1", { hsCharges = T.HS_CHARGES + 1 })
    add("Holy Shield charges -1", { hsCharges = T.HS_CHARGES - 1 })
  end
  if sheet.top < 60 then
    add("Int->crit level scaling +30%", { intCritScale = 1 + P.intCrit })
    add("Int->crit level scaling -30%", { intCritScale = 1 - P.intCrit })
  end
  add("Consecration spell-hit segment excluded", { consecrationNoHit = true })
  -- §7.2: Consecration tick crit is owner-reported / community source, not
  -- client-measured — the no-crit alternative stays inside the band.
  for _, a in ipairs(sheet.abilities) do
    if a.id == "consecration" and a.crit then
      add("Consecration crit excluded (owner-reported, not client-measured)",
        { consecrationNoCrit = true })
      break
    end
  end
  if ctx.key == "dungeon" then
    add("dungeon spell-hit cap 6%", { spellDungeonCap = 6 })
  end
  return out
end

local function evaluateContext(snap, sheet, ctx, d)
  local c0, cp = computeThreat(snap, sheet, ctx, d, nil)
  local e0, ep = computeThreat(snap, sheet, ctx, ZERO_DELTA, nil)
  if c0 == nil or e0 == nil then return nil, "no_output" end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil, "no_output" end

  local band, worst, produced = 0, nil, 0
  for _, item in ipairs(buildPerturbations(sheet, ctx)) do
    local c = computeThreat(snap, sheet, ctx, d, item.p)
    local e = computeThreat(snap, sheet, ctx, ZERO_DELTA, item.p)
    if c ~= nil and e ~= nil and e > 0 then
      local m = (c - e) / e
      local spread = math.abs(m - margin)
      produced = produced + 1
      if spread > band then band, worst = spread, item.name end
    end
  end
  -- No perturbation produced a spread: refuse, never default to a fixed band.
  if produced == 0 then return nil, "no_band" end

  local state = "neu"
  if margin > math.max(band, T.FLOOR) then
    state = "pos"
  elseif margin < -band then
    state = "neg"
  end
  return {
    context = ctx.key,
    margin = margin,
    band = band,
    bandSource = worst,
    state = state,
    threatCand = c0,
    threatEq = e0,
    cp = cp,
    ep = ep,
  }
end

local function drivingTerm(sheet, cp, ep)
  local bestId, bestVal = nil, -1
  for _, a in ipairs(sheet.abilities) do
    local diff = math.abs((cp and cp[a.id] or 0) - (ep and ep[a.id] or 0))
    if diff > bestVal then bestId, bestVal = a.id, diff end
  end
  for _, a in ipairs(sheet.abilities) do
    if a.id == bestId then return a.label end
  end
  return bestId or "none"
end

local function formatReason(verdict, ctx, driving)
  local label = ctx.label .. " tank threat"
  local pct = string.format("%+.1f%%", verdict.margin * 100)
  local bpct = string.format("%.1f%%", verdict.band * 100)
  if verdict.state == "neu" then
    return label .. ": about even (" .. pct .. ", band " .. bpct .. ")."
  elseif verdict.state == "pos" then
    return label .. ": more threat (" .. pct .. ", driven by " .. driving .. ")."
  end
  return label .. ": less threat (" .. pct .. ", driven by " .. driving .. ")."
end

local function validSheet(sheet)
  if type(sheet) ~= "table" then return false end
  if sheet.declared ~= true then return false end
  if type(sheet.stamp) ~= "table" or type(sheet.talentProfile) ~= "table" then return false end
  if type(sheet.abilities) ~= "table" or #sheet.abilities == 0 then return false end
  local ref = sheet.reference
  if type(ref) ~= "table" then return false end
  for _, f in ipairs({ "spellPower", "bonusHealing", "intellect", "strength",
    "agility", "crit", "blockChance", "weaponDps", "weaponSpeed" }) do
    if not num(ref[f]) then return false end
  end
  return true
end

--- The declared band perturbation names for one bracket x context (design
--- §4.6 / §7.12). A pure read of the declared sheet: the band is the max
--- spread over these perturbations, so naming them makes the band sheet
--- inspectable (and lets a spec pin that the Consecration-crit alternative is
--- carried inside it).
function T.perturbationNames(bracketKey, contextKey)
  local sheet = T.SHEETS[bracketKey]
  if not validSheet(sheet) then return nil end
  local ctx = T.CONTEXTS[contextKey or "dungeon"]
  if ctx == nil then return nil end
  local names = {}
  for _, item in ipairs(buildPerturbations(sheet, ctx)) do
    names[#names + 1] = item.name
  end
  return names
end

--- The declared reference character snapshot for a bracket (no client read).
function T.referenceSnapshot(sheet)
  if type(sheet) ~= "table" or type(sheet.reference) ~= "table" then return nil end
  local ref = sheet.reference
  return {
    spellPower = ref.spellPower,
    holyPower = ref.holyPower or 0,
    spellDamage = ref.spellDamage or 0,
    bonusHealing = ref.bonusHealing,
    intellect = ref.intellect,
    strength = ref.strength,
    agility = ref.agility,
    crit = ref.crit,
    hit = ref.hit,
    attackPower = 2 * ref.strength,
    blockChance = ref.blockChance,
    weaponDps = ref.weaponDps,
    weaponSpeed = ref.weaponSpeed,
    manaPool = 0,
  }
end

--- Pure tank threat judge (shadow/gated — see the header).
--- Returns `{ model="threat", state="pos"|"neg"|"neu", margin, band, bandSource,
--- reason, driving, context, bracket, level, byContext, unit, stamp,
--- talentProfile, terms, ... }` or `nil, why, cause` when refused.
function T.judge(candStats, eqStats, spec, totals)
  local prof = resolveProfile(spec)
  if prof == nil then
    return nil, "spec is not a tank threat profile", "not_threat_spec"
  end

  local level = nil
  if type(totals) == "table" and num(totals.level) then level = totals.level end
  if level == nil and type(spec) == "table" and num(spec.level) then level = spec.level end
  if level == nil then level = 60 end
  local bracket = T.bracketFor(level)
  local sheet = bracket and T.SHEETS[bracket] or nil
  if not validSheet(sheet) then
    return nil, "threat sheet for level " .. tostring(level)
      .. " is undeclared: the model cannot produce a band", "no_band"
  end

  local snap, tWhy, tCause = resolveThreatTotals(spec, totals, sheet)
  if snap == nil then return nil, tWhy, tCause end

  local cand = type(candStats) == "table" and candStats or {}
  local eq = type(eqStats) == "table" and eqStats or {}
  local okPair, pricedMove, pCause, pWhy = checkPair(cand, eq, sheet.top)
  if not okPair then return nil, pWhy, pCause end

  local d = buildDelta(cand, eq)
  local ctxKey = (type(spec) == "table" and type(spec.context) == "string"
    and T.CONTEXTS[spec.context]) and spec.context or "leveling"
  local ctx = T.CONTEXTS[ctxKey]
  local verdict, why = evaluateContext(snap, sheet, ctx, d)
  if verdict == nil then
    if why == "no_band" then
      return nil, "the threat sheet cannot produce a band: refusing rather than defaulting to a fixed band",
        "no_band"
    end
    return nil, "the threat model could not produce a positive output", "no_output"
  end

  local byContext = {}
  for _, key in ipairs(T.CONTEXT_ORDER) do
    local v = (key == ctxKey) and verdict
      or evaluateContext(snap, sheet, T.CONTEXTS[key], d)
    if v ~= nil then
      byContext[key] = {
        context = v.context,
        margin = v.margin,
        band = v.band,
        bandSource = v.bandSource,
        state = v.state,
      }
    end
  end

  local driving = pricedMove and drivingTerm(sheet, verdict.cp, verdict.ep) or "none"
  local reason = formatReason(verdict, ctx, driving)
  return {
    model = "threat",
    state = verdict.state,
    margin = verdict.margin,
    band = verdict.band,
    bandSource = verdict.bandSource,
    reason = reason,
    driving = driving,
    context = ctxKey,
    bracket = sheet.key,
    level = sheet.top,
    byContext = byContext,
    unit = T.UNIT,
    stamp = sheet.stamp,
    talentProfile = sheet.talentProfile,
    threatCand = verdict.threatCand,
    threatEq = verdict.threatEq,
    terms = verdict.cp,
    zeroTerms = verdict.ep,
    pricedMove = pricedMove == true,
  }
end

-- ── Per-bracket weight table (design §4.4) ──────────────────────────────────
--- The declared linearisation at the bracket's reference character.
--- Unit: "% of the reference character's TPS per +1 tooltip point" (rating
--- words per rating point: Hit/10, Crit/14, BlockChance/5, Defense 0.04% block).
--- NOTE: under design §4.3's formula a hit-rolled ability's whole term — and
--- therefore SP/Holy/Heal/Int etc. — is multiplied by hit_a(hit%, ctx), so all
--- cells that ride a hit-rolled ability are context-dependent whenever the
--- reference is below cap. §4.4's "other cells are context-flat" expectation
--- does not hold for this formula; the columns are reported per context.
function T.weightTable(bracketKey)
  local sheet = T.SHEETS[bracketKey]
  if not validSheet(sheet) then
    return nil, "threat sheet for bracket " .. tostring(bracketKey)
      .. " is undeclared: the model cannot produce weights", "no_band"
  end
  local snap = T.referenceSnapshot(sheet)
  local out = {
    bracket = sheet.key,
    level = sheet.top,
    unit = T.UNIT,
    stamp = T.STAMP,
    talentProfile = sheet.talentProfile,
    contexts = {},
    zero = {},
    refused = {},
  }
  for _, word in ipairs(ZERO_ORDER) do out.zero[word] = 0 end
  for _, word in ipairs(REFUSED_ORDER) do out.refused[word] = true end
  if sheet.top >= 20 then
    out.zero.Spirit = 0
    out.zero.MP5 = 0
  else
    out.refused.Spirit = true
    out.refused.MP5 = true
  end

  for _, key in ipairs(T.CONTEXT_ORDER) do
    local ctx = T.CONTEXTS[key]
    local row = {}
    local e0 = computeThreat(snap, sheet, ctx, ZERO_DELTA, nil)
    for _, word in ipairs(PRICED_ORDER) do
      local d = buildDelta({ [word] = 1 }, {})
      local c0 = computeThreat(snap, sheet, ctx, d, nil)
      if c0 ~= nil and e0 ~= nil and e0 > 0 then
        row[word] = (c0 - e0) / e0
      else
        row[word] = 0
      end
    end
    for word in pairs(out.zero) do row[word] = 0 end
    out.contexts[key] = row
  end
  return out
end

T.PRICED_ORDER = PRICED_ORDER
T.ZERO_ORDER = ZERO_ORDER
T.REFUSED_ORDER = REFUSED_ORDER

-- ── The posture gate (design §5, A2 asymmetric floors) ──────────────────────
local POSTURE_ALIASES = {
  ["survival-first"] = "survival-first",
  ["survival_first"] = "survival-first",
  ["s-first"] = "survival-first",
  balanced = "balanced",
  ["threat-first"] = "threat-first",
  ["threat_first"] = "threat-first",
  ["t-first"] = "threat-first",
}
T.DEFAULT_POSTURE = "balanced"

local function normalizePosture(p)
  if type(p) ~= "string" then return nil end
  return POSTURE_ALIASES[p:lower()]
end

local function axisOf(rec)
  if num(rec) then return rec, 0 end
  if type(rec) ~= "table" then return nil end
  local net = rec.net
  if net == nil then net = rec.margin end
  local band = rec.band
  if not num(net) then return nil end
  if band == nil then band = 0 end
  if not num(band) then return nil end
  return net, band
end

local function fmtPct(v)
  return string.format("%+.1f%%", v * 100)
end

local function postureReason(pk, upgrade, sNet, tNet, sState, tState,
                             sPos, sNeg, tPos, tNeg, context)
  local tw = (context == "leveling") and "damage/threat" or "threat"
  if upgrade then
    if sPos then
      if tNeg then
        return "Upgrade — survival " .. fmtPct(sNet) .. " · costs " .. tw
          .. " (" .. fmtPct(tNet) .. ")"
      elseif tPos then
        return "Upgrade — survival " .. fmtPct(sNet) .. " · " .. tw
          .. " " .. fmtPct(tNet)
      end
      return "Upgrade — survival " .. fmtPct(sNet) .. " · " .. tw
        .. " " .. fmtPct(tNet) .. " (about even)"
    end
    -- Only Threat-first promotes a survival-neutral pair.
    local sAbout = (sState == "neu")
      and ("about even (" .. fmtPct(sNet) .. ")")
      or fmtPct(sNet)
    return "Upgrade — " .. tw .. " " .. fmtPct(tNet) .. " · survival " .. sAbout
  end
  if sPos and tNeg then
    return "Not an upgrade — better on survival (" .. fmtPct(sNet)
      .. "), costs " .. tw .. " (" .. fmtPct(tNet) .. ")"
  end
  if sNeg and tPos and pk == "threat-first" then
    return "Not an upgrade — better on " .. tw .. " (" .. fmtPct(tNet)
      .. "), costs survival (" .. fmtPct(sNet) .. ")"
  end
  if sNeg then
    return "Not an upgrade — net loss (survival " .. fmtPct(sNet)
      .. " · " .. tw .. " " .. fmtPct(tNet) .. ")"
  end
  return "Not an upgrade — about even (survival " .. fmtPct(sNet)
    .. " · " .. tw .. " " .. fmtPct(tNet) .. ")"
end

--- Pure posture gate (design §5). `s` and `t` are axis records `{ margin, band }`
--- (or `{ net, band }`; a bare number is read as a margin with band 0).
--- A2 floors: a gain needs `net > max(band, 0.5%)`, a loss only `net < -band`.
--- Returns `{ model="posture", posture, upgrade, verdict, reason, sState,
--- tState, sPos, sNeg, tPos, tNeg, sNet, sBand, tNet, tBand }`
--- or `nil, why, cause` on an unknown posture / malformed axis.
function T.postureVerdict(posture, s, t, context)
  local pk = normalizePosture(posture)
  if pk == nil then
    return nil, "unknown posture: " .. tostring(posture), "bad_posture"
  end
  local sNet, sBand = axisOf(s)
  if sNet == nil then
    return nil, "survival axis needs a numeric margin and band", "bad_axis"
  end
  local tNet, tBand = axisOf(t)
  if tNet == nil then
    return nil, "threat axis needs a numeric margin and band", "bad_axis"
  end

  local sPos = sNet > math.max(sBand, T.FLOOR)
  local sNeg = sNet < -sBand
  local tPos = tNet > math.max(tBand, T.FLOOR)
  local tNeg = tNet < -tBand

  local upgrade
  if pk == "survival-first" then
    upgrade = sPos
  elseif pk == "balanced" then
    upgrade = sPos and not tNeg
  else -- threat-first: Balanced's rule plus threat promotion when survival is not a decisive loss
    upgrade = (sPos and not tNeg) or (tPos and not sNeg)
  end

  local sState = sPos and "pos" or (sNeg and "neg" or "neu")
  local tState = tPos and "pos" or (tNeg and "neg" or "neu")
  local reason = postureReason(pk, upgrade, sNet, tNet, sState, tState,
    sPos, sNeg, tPos, tNeg, context)

  return {
    model = "posture",
    posture = pk,
    upgrade = upgrade,
    verdict = upgrade and "Upgrade" or "Not an upgrade",
    reason = reason,
    sState = sState,
    tState = tState,
    sPos = sPos,
    sNeg = sNeg,
    tPos = tPos,
    tNeg = tNeg,
    sNet = sNet,
    sBand = sBand,
    tNet = tNet,
    tBand = tBand,
  }
end

-- Deliberately NOT registered with Verdict.models (S2 is gated; spec A9).
return T
