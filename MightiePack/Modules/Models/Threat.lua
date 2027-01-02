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
--   SP_eff      = SPOW + SPHOLY + SpellDamage   (Healing retired to ZERO, Dec 18-19)
--   AP          = 2 x STR + AP_gear
--   mainDPS     = WDN + AP / 14
--   critMelee%  = totals.meleeCrit (all-in) + dCRIT/14 + dAGI/agiPerCrit
--   critSpell%  = totals.crit (all-in) + dCRIT/14 + dINT/intPerCrit(level)
--                 (§7.3, owner 2026-12-15: Agility feeds MELEE crit only —
--                  spell-tagged abilities take no AGI/agiPerCrit term)
--   hit%        = gearHIT (or all-in live hit) + talent precision (when not included)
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
-- spell-power coefficients were re-measured by the owner in the 2026-12-18..19
-- in-game sittings (three-state + empty-vs-Rune-Sword tooltip/combat-text
-- reads): Holy Strike Holy 0.19, Seal of Fury 0.10, Judgement (SoF unleash)
-- 0.35, Consecration 0.35 / 8 = 0.04375 per tick (the main number 64 never
-- moves while the first-4-enemies rider moves 188 / 197 / 203 across 0 / +27 /
-- +43), and Holy Shield 0.07. Healing's coefficient is ~0 on every moving
-- read and +Healing items already carry their printed round(H/3) SpellDamage
-- line, so Healing is retired to ZERO. Those five cells carry A5's measured
-- state plus the measured-by-owner marker; everything else stays
-- `formula-derived from a declared sheet`. The sheet's overall stamp stays
--   state = "formula-derived from a declared sheet", verified = false
-- and the band is produced by perturbing the declared numbers (§4.6): every
-- k_a +-25%, every base_a +-15%, critMult +-0.2, every rotation rate +-25%,
-- incomingSwingsPerSec +-25%, Holy Shield charges +-1, sub-60 Int->crit level
-- scaling +-30%, the disputed Consecration spell-hit segment, the contested
-- dungeon spell-hit cap (6% vs 11%), and the owner-reported (not
-- client-measured) Consecration-crit alternative (crit excluded).
--
-- THE WORD CLASSES (design §3, updated Dec 19):
--   PRICED   SpellPower, HolyPower, SpellDamage,
--            Intellect, Crit, Hit, Strength, AttackPower, Agility,
--            BlockChance, Defense (0.04% block chance per point only),
--            Expertise (the percent word: off the target's dodge AND parry on
--            the melee-tagged terms — card t_0acffaae, parity with the
--            warrior/bear kits).
--   ZERO     Healing (retired from damage/SP fold Dec 18-19; ZERO not REFUSED
--            so combined "+damage and healing" items stay priced on SpellDamage),
--            Stamina, Armor, BonusArmor, Block (block value), Dodge, Parry,
--            RangedAttackPower, FeralAttackPower, HP5, the five off-school
--            powers, WandDps, the parser's 12 profession words and 6
--            resistance words (design §3: PRICED ZERO, declared, no
--            fallback); Spirit and MP5 from bracket 20-24 up.
--            A declared zero means "no threat effect" — the pair does NOT
--            fall back on this axis.
--   REFUSED  WeaponDps, WeaponSpeed, WeaponSkill (A7(d) owns weapons),
--            ExpertiseRating (no sourced rating->percent conversion),
--            Haste, SpellPenetration (no weight
--            key), Spirit and MP5 below 20-24 (mana sub-model unmeasured, §7.8),
--            and any word the parser knows but this model does not classify.
--            A refused word makes the pair fall back (fail-closed).
--
-- CLIENT READS: Warrior (`prot_warrior`) and Bear (`prot_bear`) expose
-- `T.ReadTotals(spec)` (out of combat, cached, issecretvalue-screened).
-- The Paladin path (`prot_paladin`) reads the caller-supplied `totals` (a
-- `threat` table, or the live ChestAdvisor totals shape: bonusDamage /
-- bonusHealing / crit / stats.* / tank.blockChance / level); a missing weapon
-- read or block-chance read falls back to the declared reference sheet.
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
--   §7.11 Haste still refused (no key); Expertise is PRICED from card
--        t_0acffaae (Dec 27 2026) — threat axis only, wide band: the target
--        avoidance table is the warrior/bear kits' declared one
--        (T.WARRIOR_CONTEXTS, ONE definition: leveling 5/5, dungeon 5.5/11
--        placeholder-unverified, raid 6.5/14 verified), the melee-tagged terms
--        (white, Seal of Fury, Holy Strike both parts, Reckoning) see target
--        dodge AND parry, the dodge-only reading is the band leg
--        `expOnParry = false`, every point past the 6.5 pp soft cap counts
--        half (dossier conflict C-17: one source prints 6%; 6.5 is used), and
--        both channels clamp at the target bases. ExpertiseRating stays
--        refused everywhere (no conversion invented). Parry haste (fewer boss
--        parries -> fewer hasted swings) is real on this client, tiny, and
--        NOT modelled: disclosed, no weight term. The survival axis never
--        sees Expertise (Tank.lua UNMEASURED_ORDER), so the posture veto
--        cannot be outvoted by it, and the authority's threat tail
--        auto-corrects via TankAuthority.dropThreatPriced. §7.12 the
--        perturbation list above is the declared band sheet.
--
-- The per-bracket reference character (design §4.2) is the owner's live L47
-- read scaled by level/47: Int 130, Spirit 95, Healing 200, SpellPower 159,
-- Strength 170, Agility 75; plus hit 0%, crit 5% base, block chance 5% sub-60 /
-- 16% at 60, and a declared reference 1H weapon (50 DPS at 60, speed 2.0).

--
-- WARRIOR (kit `prot_warrior`, design `2026-12-17-a7b-warrior-threat-sheet-design.md`,
-- card t_6f846b3e; director rulings F1-F10). A SECOND declared sheet inside
-- this module, selected by `SPEC_PROFILES.WARRIOR = { prot, prot_defensive,
-- prot_offensive }` -> kit `prot_warrior`. The paladin path (prot_paladin) is
-- untouched: same sheets, same compute, same bands, same pins.
--
-- THE WARRIOR FORMULA (design §5.1):
--   Threat = SUM_a rate_a x hitAvoid_a x [ threatMult_a x dmg_a x crit_a + flat_a ]
--                x stance x defiance
--   dmg_a  = base_a + kAP_a x AP + weaponM_a x swing + bvCoef_a x BlockValue
--   swing  = weaponSpeed x (weaponDPS + AP / 14)
--   AP     = attackPower + 2 x dStrength + dAttackPower
--   crit%  = crit + dCritRating/14 + (agility + dAgility) / agiPerCrit(level)
--   hit%   = hit + dHitRating/10        (miss = ctx.miss - hit%)
--   exp%   = expertise + dExpertise     (subtracts from target dodge AND parry)
--   stance = 1.80 (Defensive Stance "Increases all threat generated by 80%")
--   defiance = 1 + 0.07/0.13/0.20 (Defiance 1/2/3)   bastion = 1 + 0.02/rank
-- Three deliberate differences from the paladin kit: the stance x Defiance
-- multiplier applies to ALL threat (damage and flat); flat threat is NOT
-- crit-multiplied; an ability's own threatMult is on damage only
-- (`mult x dmg x crit + flat`). The weapon term uses the weapon's OWN DPS
-- (AP excluded: `weaponDps = (min+max)/2/speed - AP/14`), never the paper-doll
-- DPS, or AP would be counted twice.
--
-- THE DECLARED WARRIOR SHEET: 13 bracket sheets (`T.WARRIOR_SHEETS`), the
-- reference character (`T.WARRIOR_REFERENCE`), the per-bracket talent profile
-- (`T.WARRIOR_TALENT_BY_BRACKET`) and the ability sheet (`T.WARRIOR_ABILITIES`,
-- 9 defs) are DECLARED. No cell is measured on live characters for the warrior
-- kit: `T.WARRIOR_STAMP` carries measuredByOwner = false, measuredCells = {},
-- pendingMeasurement = the 8 cells a threat-meter sitting would settle
-- (shield_slam.flat, shield_slam.bvCoef, revenge.flat, revenge.mult,
-- thunder_clap.mult, sunder_armor.kAP, target avoidance, expertise-rating
-- conversion). The band carries every pending alternative
-- (`T.WARRIOR_PERTURB` / `buildWarriorPerturbations`): Sunder Armor's AP term
-- on, Shield Slam flat x1.5, Thunder Clap multiplier 1.0, Revenge flat 0/x2,
-- expertise on dodge only, the raid 9% melee hit cap, Agi->crit level scaling.
--
-- THE WARRIOR WORD CLASSES over the parser's 54 KNOWN words (design §8.1):
--   PRICED (7)  Strength, Agility, AttackPower, Hit, Crit, Expertise, Block
--   ZERO (41)   Stamina, Armor, BonusArmor, Intellect, Spirit, MP5, HP5,
--               SpellPower, HolyPower, SpellDamage, Healing, Dodge, Parry,
--               BlockChance, Defense, RangedAttackPower, FeralAttackPower,
--               FirePower, FrostPower, ShadowPower, NaturePower, ArcanePower,
--               WandDps, the 12 profession words, the 6 resistance words
--   REFUSED (6) WeaponDps, WeaponSpeed, WeaponSkill, ExpertiseRating, Haste,
--               SpellPenetration; unknown words are refused (fail-closed)
-- `T.wordClass(word, level, spec)` with a warrior spec classifies against the
-- warrior sheet; no spec (or a non-warrior spec) keeps the paladin answer.
-- `TankAuthority`'s two `Threat.wordClass` call sites pass `spec`.
--
-- THE WARRIOR TOTALS READER: `T.ReadTotals(spec)` (warrior kit only, out of
-- combat, cached `T._cachedThreat`, every value issecretvalue-screened) reads
-- attack power, weapon DPS (AP excluded) + weapon speed, GetCritChance,
-- playerHitPercent("melee"), playerExpertisePercent() and level. Block value
-- comes from `totals.tank.blockValue`; strength/agility from `totals.stats`.
-- A missing weapon read falls back to the declared reference weapon. Bear
-- also has `T.ReadTotals(spec)`; the paladin path reads only caller-supplied
-- `totals` (`totals.threat` or `_totals`).
-- S2 remains gated: `T.ENABLED = false`, not on `Verdict.models`.
--
-- DRUID (Feral Bear) (kit `prot_bear`, design `2026-12-17-a7b-bear-threat-sheet-design.md`,
-- card t_74232ed1; director rulings F1-F10). A THIRD declared sheet inside
-- this module, selected by `SPEC_PROFILES.DRUID = { feral_bear,
-- feral_bear_offensive }` -> kit `prot_bear`. The paladin and warrior paths
-- are untouched.
--
-- THE BEAR FORMULA (design §5.1):
--   Threat = SUM_a rate_a x hitAvoid_a x [ mult_a x dmg_a x crit_a + flat_a ] x form
--   dmg_a  = base_a + kAP_a x AP + weaponM_a x swing
--   swing  = (weaponDps + AP / 14) x 2.5          (form speed, a sheet constant)
--   AP     = attackPower + 2 x dStrength + dAttackPower + dFeralAttackPower
--   crit%  = crit + dCritRating/14 + dAgility / agiPerCrit(level)   (all-in crit)
--   hit%   = hit + dHitRating/10        (miss = ctx.miss - hit%)
--   exp%   = expertise + dExpertise     (subtracts from target dodge AND parry)
--   form   = 2.15 (Bear Form +115% threat, Nov 2 2026 notes)
-- The form multiplier applies to ALL threat (damage and flat); flat threat is
-- NOT crit-multiplied and an ability's own multiplier is on damage only.
-- Agility is a crit channel only for a bear (the 1 AP/Agi conversion is Cat
-- Form's); the weapon term uses the weapon's OWN DPS (`weaponDps = (min+max)/2
-- /speed - AP/14`), never the paper-doll DPS, or AP would be counted twice.
--
-- THE DECLARED BEAR SHEET: 13 bracket sheets (`T.BEAR_SHEETS`), the reference
-- character (`T.BEAR_REFERENCE`), the per-bracket talent profile
-- (`T.BEAR_TALENT_BY_BRACKET`) and the ability sheet (`T.BEAR_ABILITIES`, 8
-- defs) are DECLARED. No cell is measured on live characters for the bear kit:
-- `T.BEAR_STAMP` carries measuredByOwner = false, measuredCells = {},
-- pendingMeasurement = the 12 cells a sitting would settle. The band carries
-- every pending alternative (`T.BEAR_PERTURB` / `buildBearPerturbations`):
-- the form multiplier at 1.50 / 1.30, the pre-Dec 4 ability multipliers
-- (Maul 1.75, Lacerate 3.33/3.33, Primal Bite 3.0), Lacerate's direct-hit
-- share at 0 and at 100% swing, Faerie Fire at 2 x level, the roar rank
-- ladder, expertise on dodge only, Lacerate bleed ticks critting, the raid
-- 9% melee hit cap, sub-60 Agi->crit scaling and the dungeon spell-hit cap.
--
-- THE BEAR WORD CLASSES over the parser's 54 KNOWN words (design §8.1):
--   PRICED (7)  Strength, Agility, AttackPower, FeralAttackPower, Hit, Crit,
--               Expertise
--   ZERO (41)   Stamina, Armor, BonusArmor, Intellect, Spirit, MP5, HP5,
--               SpellPower, HolyPower, SpellDamage, Healing, Dodge, Parry,
--               Block, BlockChance, Defense, RangedAttackPower, FirePower,
--               FrostPower, ShadowPower, NaturePower, ArcanePower, WandDps,
--               the 12 profession words, the 6 resistance words
--   REFUSED (6) WeaponDps, WeaponSpeed, WeaponSkill, ExpertiseRating, Haste,
--               SpellPenetration; unknown words are refused (fail-closed)
--
-- THE BEAR TOTALS READER: `T.ReadTotals(spec)` bear branch (out of combat,
-- cached `T._cachedThreat`, issecretvalue-screened) reads attack power, weapon
-- DPS (AP excluded), GetCritChance (the all-in melee crit — never the spell
-- crit), playerHitPercent("melee"), playerExpertisePercent() and level. The
-- bear needs NO weapon speed (the form swing is the 2.5 s constant) and NO
-- `totals.tank` (a bear has neither block value nor parry/block); a missing
-- weapon read falls back to the declared reference weapon. S2 remains gated:
-- `T.ENABLED = false`, not on `Verdict.models`.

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
local MEASURED_BY_OWNER = "measured by owner — in-game sittings 2026-12-18..19 (three-state + empty-vs-Rune-Sword reads)"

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
  source = "A7(b) design §4.2-§4.4; owner L47 live read [C7] scaled x level/47; owner in-game sittings 2026-12-18..19",
  note = "spell-power coefficients re-measured by the owner 2026-12-18..19 (damage-only SP, Healing/3 retired to ZERO): Seal of Fury 0.10, Judgement 0.35, Consecration 0.35/8 = 0.04375 per tick (main number 64 static, first-4-enemies rider moves 188/197/203 across 0/+27/+43), Holy Strike Holy 0.19, Holy Shield 0.07; rank bases, rotation rates, reference pools and weapon remain declared; Consecration tick crit is owner-reported / community source — not client-measured (unverified, carried in the band)",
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
T.INT_PER_CRIT60 = 59.9    -- Paladin intPerCrit60 law (Healer); L48 ~= 47.92
T.CRIT_MULT = 2.0          -- declared, §4.3; perturbed +-0.2
T.RF_MULT = 1.80           -- Righteous Fury, Dec 7 hotfix [C4]; +80%
T.HS_CHARGES = 4           -- Holy Shield charges per 10 s
T.HS_DURATION = 10
-- Expertise soft cap, percentage points removed from target dodge/parry.
-- Dossier conflict C-17: one source prints 6%, the other three (and the
-- Verdict cap window, capPercent = 6.5) print 6.5 — 6.5 is used here. Every
-- point past it counts half (the Wowhead rule "any value gained past 6% is
-- cut in half"); the hard cap is the target's own base (dodge/parry clamp at 0).
T.EXPERTISE_SOFT_CAP = 6.5
-- Owner-measured Dec 19, 2026: normalized 1H speed 2.4 predicts 41-49 vs
-- observed 43-50 on 1.60 Rune Sword (actual-speed 30-39 refuted).
T.PALADIN_1H_NORM_SPEED = 2.4
T.HOLY_STRIKE_WEAPON_M = {
  { learn = 6,  m = 0.25 },
  { learn = 14, m = 0.29 },
  { learn = 22, m = 0.33 },
  { learn = 30, m = 0.36 },
  { learn = 38, m = 0.40 },
  { learn = 46, m = 0.43 },
  { learn = 54, m = 0.47 },
  { learn = 60, m = 0.50 },
}

local function holyStrikeWeaponM(level)
  local m = 0.25
  for _, r in ipairs(T.HOLY_STRIKE_WEAPON_M) do
    if level >= r.learn then m = r.m end
  end
  return m
end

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
  coeff           = 0.25, -- every k_a +-25%
  base            = 0.15, -- every base_a +-15%
  critMult        = 0.20, -- critMult +-0.2
  uptime          = 0.25, -- every rotation rate +-25%
  incoming        = 0.25, -- incomingSwingsPerSec +-25%
  avoid           = 0.25, -- target avoidance table +-25% (Expertise channel)
  intCrit         = 0.30, -- sub-60 Int->crit level scaling +-30%
  intCritMeasured = 0.02, -- +/-2% residual measurement floor when intCritSlope is TruthLayer-calibrated
  agiCritMeasured = 0.02, -- +/-2% residual measurement floor when agiCritSlope is TruthLayer-calibrated
}

-- ── Profiles (the declared tank threat kits) ─────────────────────────────────
-- Three declared kits: the Protection paladin kit (`prot_paladin`, the original
-- sheet), the Protection warrior kit (`prot_warrior`, design
-- `2026-12-17-a7b-warrior-threat-sheet-design.md`, director F1) and the Feral
-- bear kit (`prot_bear`, design `2026-12-17-a7b-bear-threat-sheet-design.md`,
-- director F1). The tank weights keys of each class share its kit; every
-- other tank class/spec has no declared threat sheet and is excluded
-- (fail-closed).
T.SPEC_PROFILES = {
  PALADIN = {
    prot = { kit = "prot_paladin" },
    prot_defensive = { kit = "prot_paladin" },
    prot_offensive = { kit = "prot_paladin" },
  },
  WARRIOR = {
    prot = { kit = "prot_warrior" },
    prot_defensive = { kit = "prot_warrior" },
    prot_offensive = { kit = "prot_warrior" },
  },
  DRUID = {
    feral_bear = { kit = "prot_bear" },
    feral_bear_offensive = { kit = "prot_bear" },
  },
}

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

local function effectiveExpertise(exp)
  if exp < 0 then exp = 0 end
  local softCap = T.EXPERTISE_SOFT_CAP
  if exp > softCap then return softCap + (exp - softCap) * 0.5 end
  return exp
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

--- True when this model owns the given spec (the declared tank threat kits:
--- Protection paladin `prot_paladin`, Protection warrior `prot_warrior` and
--- Feral bear `prot_bear`).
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
-- tracked per bracket (`shieldsworn`, false 1-4..35-39, true 40-44..60) and
-- overridable live via `spec.shieldswornRank`. When active, Holy Strike CD
-- drops from base 12 s to 6 s and (with Holy Shield active + shield equipped)
-- adds 1/6 Holy Shield procs/sec without consuming block-cap charges. The 6 s
-- spell-block survival channel remains unmodelled in Tank.lua. Block value is
-- not converted to damage, so BLOCK stays threat-zero.
-- Owner live check (L49, Dec 19, 2026) confirmed Hammer of the Righteous
-- does not exist on the live build -> removed from TALENT_BY_BRACKET and ABILITY_DEFS.
local TALENT_BY_BRACKET = {
  ["1-4"]   = { precision = 0, ironCreed = 0, reckoning = 0, shieldSpecialization = 0, redoubt = 0, righteousFury = false, holyShield = false, shieldsworn = false },
  ["5-9"]   = { precision = 0, ironCreed = 0, reckoning = 0, shieldSpecialization = 0, redoubt = 0, righteousFury = false, holyShield = false, shieldsworn = false },
  ["10-14"] = { precision = 3, ironCreed = 2, reckoning = 0, shieldSpecialization = 0, redoubt = 0, righteousFury = true,  holyShield = false, shieldsworn = false },
  ["15-19"] = { precision = 3, ironCreed = 5, reckoning = 2, shieldSpecialization = 0, redoubt = 0, righteousFury = true,  holyShield = false, shieldsworn = false },
  ["20-24"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 0, righteousFury = true,  holyShield = false, shieldsworn = false },
  ["25-29"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 4, righteousFury = true,  holyShield = false, shieldsworn = false },
  ["30-34"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 5, righteousFury = true,  holyShield = false, shieldsworn = false },
  ["35-39"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 5, righteousFury = true,  holyShield = false, shieldsworn = false },
  ["40-44"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 5, righteousFury = true,  holyShield = true,  shieldsworn = true },
  ["45-49"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 5, righteousFury = true,  holyShield = true,  shieldsworn = true },
  ["50-54"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 5, righteousFury = true,  holyShield = true,  shieldsworn = true },
  ["55-59"] = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 5, righteousFury = true,  holyShield = true,  shieldsworn = true },
  ["60"]    = { precision = 3, ironCreed = 5, reckoning = 5, shieldSpecialization = 2, redoubt = 5, righteousFury = true,  holyShield = true,  shieldsworn = true },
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
-- Aura 6, Seal of Fury 10, Judgement 10, Righteous Fury 10, Consecration 20,
-- Holy Shield 40 (owner live check L49 Dec 19, 2026 confirmed Hammer of the
-- Righteous does not exist on the live build). Righteous Fury (1.80) applies
-- to all threat (B3-08; improvedRighteousFuryThreatBonus stays 0, flagged D-1).
-- `ironCreed=true` takes +5%/rank on Holy Strike.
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
  -- Holy Strike (unlock 6): "43% weapon damage plus an additional 38-45 as
  -- Holy damage" at empty SP 84, moving to 46-53 at +43 Rune Sword (+8/43 ~= 0.19,
  -- owner Dec 19 read; second owner reading Dec 19: +10 / +43 SP -> honest
  -- range 0.19-0.23, inside the +-25% coeff band). Result 1 & 2 (owner Dec 19
  -- combat-text read): the whole strike lands as a single Holy line in combat
  -- text (not armor-mitigated -> holy = true / Righteous Fury applies!) and
  -- uses normalized 2.4 s 1H weapon speed (`PALADIN_1H_NORM_SPEED`), with
  -- rank-curved `weaponM` set per bracket in `buildSheet` via
  -- `T.HOLY_STRIKE_WEAPON_M`. The Holy part's rank base stays declared (base60 93).
  -- §7.10 Shieldsworn (Rank 1/1 passive, at 40 per the leveling note; owner
  -- tooltip read 2026-12-15): base Holy Strike CD is 12 s; Shieldsworn cuts
  -- it to 6 s and triggers an active Holy Shield without consuming charges
  -- (added on top of blockEvents in computeThreat when holyShield + shield
  -- are active). The 6 s spell-block survival channel remains unmodelled in
  -- Tank.lua. Block value is NOT converted to damage.
  {
    id = "holy_strike_weapon", label = "Holy Strike (weapon part)", unlockTop = 6,
    base60 = 0, k = 0, rate = 1 / 12,
    hitType = "melee", crit = true, critType = "melee", holy = true,
    weaponKind = "hs", threatMult = 1, ironCreed = true,
  },
  {
    -- k = 0.19 [M]; second owner reading Dec 19 (+10 / +43 SP -> honest range
    -- 0.19-0.23, inside the +-25% coeff band).
    id = "holy_strike_holy", label = "Holy Strike (Holy part)", unlockTop = 6,
    base60 = 93, k = 0.19, rate = 1 / 12,
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "melee", crit = true, critType = "melee", holy = true, threatMult = 1, ironCreed = true,
  },
  -- Seal of Fury (unlock 10): Dec 18 three-state tooltip read: 32 / 35 / 36
  -- across 0 / +27 / +43 SP (k = 0.10); combat text 36-37 confirms damage-only
  -- (Healing adds 0). The rank base stays declared (base60 35).
  -- R-1 (owner / community summary, not client-measured beyond the tooltip):
  -- while a shield is equipped each landed melee swing that triggers this
  -- Seal's Holy damage also builds an absorb shield equal to 100% of the
  -- Holy damage dealt (Dec 7 hotfix); it scales with SP through this swing
  -- (measured swing k = 0.10), bonus healing does NOT inflate it, a shield is
  -- required, and the amount banked per swing is tagged declared. The absorb
  -- is a survival channel, not a threat term here (design §7.14 / R-1).
  {
    id = "seal_of_fury", label = "Seal of Fury", unlockTop = 10,
    base60 = 35, k = 0.10, rateKind = "swing",
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "melee", crit = true, critType = "melee", holy = true, threatMult = 1,
  },
  -- Judgement (unlock 10): ranged hit since the Nov 11 hotfix [S: C5]. The
  -- tooltip carries no numbers (seal-dependent); the SP coefficient is the
  -- Dec 18 three-state Seal of Fury unleash slope 0.35 (126-135 / 136-145 /
  -- 141-150 across 0 / +27 / +43 SP). The rank base stays declared (base60 60).
  -- §7.3: a spell-tagged ability (spell crit, not melee crit).
  {
    id = "judgement", label = "Judgement (Seal of Fury unleash)", unlockTop = 10,
    base60 = 60, k = 0.35, rate = 1 / 10,
    kState = STATE_MEASURED, kMeasuredByOwner = true, kTag = MEASURED_BY_OWNER,
    baseState = STATE_DECLARED,
    hitType = "ranged", crit = true, critType = "spell", holy = true, threatMult = 1,
  },
  -- Consecration (unlock 20): one tick/s, 8 ticks per 8 s cast. Dec 18
  -- three-state tooltip read: the main damage number (64) never moves, while
  -- the first-4-enemies rider moves 188 / 197 / 203 across 0 / +27 / +43 SP
  -- -> 0.35 per SP per 8 s cast. The sheet's k is PER TICK (the formula
  -- multiplies k by rate = 1 tick/s), so k = 0.35 / 8 = 0.04375 per tick.
  -- The SP coefficient is measured; the rank base stays declared (base60 30
  -- is per tick: 24/tick at L48 = 192 over 8 s ~ tooltip 188).
  -- §7.2: ticks CAN crit — owner-reported / community source, NOT
  -- client-measured: crit=true tagged `unverified`, and the no-crit
  -- alternative is perturbed into the band. Its spell-hit tagging is the
  -- disputed segment carried inside the band (§7.5a).
  {
    id = "consecration", label = "Consecration", unlockTop = 20,
    base60 = 30, k = 0.04375, rate = 1.0,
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
  -- Owner live check (L49, Dec 19, 2026) confirmed Hammer of the Righteous
  -- does not exist on the live build (removed from ABILITY_DEFS).
  -- Holy Shield (unlock ~40): 110-221 per block (client-read), Dec 7 -18% cut
  -- -> declared average ~136; +20% threat [S: C2/C12], 4 charges / 10 s.
  -- Declared no hit roll (block damage; §7.5) and crit=false. Measured SP
  -- coefficient 0.07 per block (Dec 19 empty vs +43 Rune Sword: 130 -> 133,
  -- +3/43 ~= 0.07); the rank base stays declared. Block value is flat-vs-BV
  -- confirmed NOT converted to damage by Shieldsworn (§7.10) -> BLOCK stays
  -- threat-zero.
  {
    id = "holy_shield", label = "Holy Shield", unlockTop = 40,
    base60 = 136, k = 0.07, rateKind = "block",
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
      if def.id == "holy_strike_weapon" then
        a.weaponM = holyStrikeWeaponM(top)
      end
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

-- ═══════════════════════════════════════════════════════════════════════════
-- WARRIOR tank threat sheet (kit `prot_warrior`) — design
-- `2026-12-17-a7b-warrior-threat-sheet-design.md` (card t_6f846b3e; director
-- rulings F1-F10). Declared sheet only; the paladin path above is untouched.
-- ═══════════════════════════════════════════════════════════════════════════

-- A5 stamp for the warrior kit: NOTHING is measured on live characters.
-- The paladin's five measured SP cells are not warrior cells; claiming
-- measuredByOwner would be false. The pending list is the sitting agenda.
T.WARRIOR_STAMP = {
  state = "formula-derived from a declared sheet",
  verified = false,
  unverified = true,
  states = {
    "measured on live characters",
    "formula-derived from a declared sheet",
    "unverified",
  },
  measuredByOwner = false,
  measuredCells = {},
  pendingMeasurement = {
    "shield_slam.flat", "shield_slam.bvCoef", "revenge.flat", "revenge.mult",
    "thunder_clap.mult", "sunder_armor.kAP", "target avoidance", "expertise-rating conversion",
    "thunder_clap.kAP",
  },
  declaredCells = {
    "all rank bases", "all rotation rates", "reference pools", "reference weapon",
    "talent profiles", "flat threat values", "threat multipliers",
    "block value coefficient", "target avoidance table", "glancing table",
    "leveling weapon+AP threat share (declared 50%, sub-60 Warrior leveling only)",
    "weapon-pair threat band cap (declared 2.5%)",
  },
  source = "Forever client build 1.60.1.71346 tooltips/effects (read 2026-12-17) + Blizzard Development Notes "
    .. "Oct 8 / Nov 2 2026 + Classic live threat measurements 1.13.6 (declared Classic baseline) "
    .. "— no warrior live read; owner sitting 2026-12-15 is paladin only",
  note = "no cell measured on live characters for the warrior kit; Sunder Armor's AP term is declared 0 in the "
    .. "point estimate and carried in the band; Shield Slam's 'very high' wording and Thunder Clap's 'reduced' "
    .. "wording are band alternatives; rank bases, rates, reference pools and weapon are declared",
}

-- The warrior attack table per context (design §12.1, D6): melee miss cap,
-- target dodge/parry/block %, glancing chance and average glancing penalty.
T.WARRIOR_CONTEXTS = {
  leveling = { key = "leveling", label = "Leveling", miss = 5, dodge = 5.0, parry = 5.0, block = 5.0, glancing = 10, glancePenalty = 0.05 },
  dungeon  = { key = "dungeon",  label = "Dungeon",  miss = 6, dodge = 5.5, parry = 11.0, block = 5.0, glancing = 30, glancePenalty = 0.15 },
  raid     = { key = "raid",     label = "Raid",     miss = 8, dodge = 6.5, parry = 14.0, block = 5.0, glancing = 40, glancePenalty = 0.35 },
}

T.WARRIOR_STANCE_MULT = 1.80 -- Defensive Stance: "Increases all threat generated by 80%"
T.WARRIOR_DEFIANCE_PCT = { 0, 0.07, 0.13, 0.20 } -- 1-based: index = rank + 1, Defiance 0/1/2/3
T.WARRIOR_AGI_PER_CRIT60 = 20 -- 20 Agi = 1% crit at 60, scaled by top/60
T.WARRIOR_HS_RATE_CAP = 0.20  -- Heroic Strike: min(0.20 s^-1, 1/weaponSpeed)
T.WARRIOR_REVENGE_RATE_CAP = 0.20 -- Revenge: min(1/5 s, own avoidance)
-- Owner-ruled Jan 2, 2027 (declared assumptions; sub-60 Warrior leveling only):
-- rage-starved leveling tanks derive more threat from white swings + AP-fed
-- weapon hits than from the endgame flat-threat rotation.
T.LEVELING_WEAPON_THREAT_SHARE = 0.50
-- Owner-ruled Jan 2, 2027 (declared assumption; weapon pairs only inside
-- T.postureVerdict): caps the weapon-pair threat "about even" band at 2.5%.
T.WEAPON_THREAT_BAND_CAP = 0.025
-- B3-05 / C1-8 (flagged D-2): Thunder Clap AP coefficient perturbation band.
T.THUNDER_CLAP_KAP_CENTER = 0.031 -- ~3.1% AP (Foreverhead log fit)
T.THUNDER_CLAP_KAP_HIGH = 0.09    -- ~9.0% AP (forum upper bound)

-- The declared warrior reference character (design §4.1), scaled by top/47
-- (the paladin reference's scale rule). No owner warrior live read exists
-- (tank-rest F8): the pools are the S2 L48 fixture the design declares.
T.WARRIOR_REFERENCE = {
  scaleLevel = 47,
  strength = 170,
  agility = 75,
  stamina = 190,
  armor = 3100,
  crit = 5,
  hit = 0,
  expertise = 0,
  weaponDps60 = 50,      -- declared reference 1H weapon, scaled by top/60
  weaponSpeed = 2.0,
  blockValue60 = 25,     -- declared shield Block Value, scaled by top/60
  blockChanceSub60 = 5,  -- 5% base sub-60
  blockChance60 = 5,     -- 5% base (Shield Specialization added in revRate)
  dodge = 4,             -- own avoidance, for the Revenge rate only
  parry = 5,
  agiPerCrit60 = 20,
}

-- Declared threat-relevant Protection talents per bracket (design §4.2, AM3
-- shape). Non-threat / rage-only talents (Improved Sunder Armor, Improved
-- Thunder Clap, Focused Rage, ...) are deliberately absent.
local WARRIOR_TALENT_BY_BRACKET = {
  ["1-4"]   = { points = 0,  spec = "Protection", defiance = 0, shieldSpec = 0, improvedRevenge = 0, bastion = 0 },
  ["5-9"]   = { points = 0,  spec = "Protection", defiance = 0, shieldSpec = 0, improvedRevenge = 0, bastion = 0 },
  ["10-14"] = { points = 5,  spec = "Protection", defiance = 0, shieldSpec = 5, improvedRevenge = 0, bastion = 0 },
  ["15-19"] = { points = 10, spec = "Protection", defiance = 2, shieldSpec = 5, improvedRevenge = 3, bastion = 0 },
  ["20-24"] = { points = 15, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 0 },
  ["25-29"] = { points = 20, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 0 },
  ["30-34"] = { points = 25, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 0 },
  ["35-39"] = { points = 30, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 1 },
  ["40-44"] = { points = 35, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 2 },
  ["45-49"] = { points = 40, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 3 },
  ["50-54"] = { points = 45, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 5 },
  ["55-59"] = { points = 50, spec = "Protection", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 5 },
  ["60"]    = { points = 51, spec = "Prot 32 / Fury 15 / Arms 4", defiance = 3, shieldSpec = 5, improvedRevenge = 3, bastion = 5 },
}
for _, tal in pairs(WARRIOR_TALENT_BY_BRACKET) do
  tal.note = "declared threat-relevant talents only; non-threat points not listed"
end
T.WARRIOR_TALENT_BY_BRACKET = WARRIOR_TALENT_BY_BRACKET

-- The declared warrior ability sheet (design §3), 9 defs. `base60` is the L60
-- rank mean damage, `flat60` the L60 threat; per bracket the sheet stores
-- `base = base60 * top/60`, `flat = flat60 * top/60` (the paladin declared
-- linear rank curve). `unlockTop` gates the row. Cleave and Shield Bash carry
-- rate 0 (single-target reference rotation does not press them) and stay out
-- of `sheet.abilities`; every other def is in the rotation once unlocked.
-- Every cell is `formula-derived from a declared sheet`; the cells the stamp
-- lists as `pendingMeasurement` carry their pending flag (no measured tag).
local WARRIOR_ABILITY_DEFS = {
  -- White swings: main-hand DPS through the weapon term; 1/weaponSpeed minus
  -- the Heroic Strike rate (Heroic Strike replaces a white swing).
  {
    id = "white", label = "white swings", unlockTop = 1,
    base60 = 0, kAP = 0, weaponM = 1.0, bvCoef = 0, flat60 = 0, threatMult = 1.0,
    hit = true, crit = true, rateKind = "white",
  },
  -- Heroic Strike R9: weaponDamage (yellow, no glancing, weaponM = 1.0 matching
  -- Bear Maul) + bonus 157; flat threat 173 at R9 (Classic live, files unchanged).
  {
    id = "heroic_strike", label = "Heroic Strike (bonus)", unlockTop = 1,
    base60 = 157, kAP = 0, weaponM = 1.0, bvCoef = 0, flat60 = 173, threatMult = 1.0,
    hit = true, crit = true, rateKind = "hs",
  },
  -- Thunder Clap R6: base 103, Classic measured multiplier 2.5 ("reduced" on
  -- Forever -> band alternative 1.0, pending); 6 s cooldown, slow upkeep.
  -- B3-05 / C1-8: AP term declared 0 in point estimate, perturbed at 3.1% / 9.0%.
  {
    id = "thunder_clap", label = "Thunder Clap", unlockTop = 6,
    base60 = 103, kAP = 0, weaponM = 0, bvCoef = 0, flat60 = 0, threatMult = 2.5,
    hit = true, crit = true, rate = 1 / 30,
    multPending = true, kAPPending = true,
    pendingMeasurement = { "thunder_clap.mult", "thunder_clap.kAP" },
  },
  -- Sunder Armor R5: flat 206 (client effect). The AP term is server-side and
  -- declared 0 in the point estimate (D16, pending; carried in the band at
  -- 25% of the flat at the reference AP).
  {
    id = "sunder_armor", label = "Sunder Armor", unlockTop = 10,
    base60 = 0, kAP = 0, weaponM = 0, bvCoef = 0, flat60 = 206, threatMult = 1.0,
    hit = true, crit = false, rate = 0.40,
    kAPPending = true, pendingMeasurement = { "sunder_armor.kAP" },
  },
  -- Revenge R6: base 153 (mean 138-168) + 22.5% AP; Classic flat 270 x2.25
  -- (pending: conflicting 355 flat, band 0/x2); Improved Revenge +20%/rank on
  -- damage only; the declared rate is the reference's own avoidance (frozen).
  {
    id = "revenge", label = "Revenge", unlockTop = 14,
    base60 = 153, kAP = 0.225, weaponM = 0, bvCoef = 0, flat60 = 270, threatMult = 2.25,
    hit = true, crit = true, rateKind = "revenge",
    flatPending = true, multPending = true, pendingMeasurement = { "revenge.flat", "revenge.mult" },
  },
  -- Demoralizing Shout R5: 43 + 0.8 x level = 91 at 60 (client effect); flat
  -- only, no damage, no hit roll, no crit.
  {
    id = "demoralizing_shout", label = "Demoralizing Shout", unlockTop = 14,
    base60 = 0, kAP = 0, weaponM = 0, bvCoef = 0, flat60 = 91, threatMult = 1.0,
    hit = false, crit = false, rate = 1 / 45,
  },
  -- Shield Slam R4: base 655 (mean 640-670) + 1.0 x Block Value; Classic flat
  -- 254 (pending: "very high" -> band flat x1.5); bvCoef 1.0 pending.
  {
    id = "shield_slam", label = "Shield Slam", unlockTop = 40,
    base60 = 655, kAP = 0, weaponM = 0, bvCoef = 1.0, flat60 = 254, threatMult = 1.0,
    hit = true, crit = true, rate = 1 / 6,
    flatPending = true, bvPending = true, pendingMeasurement = { "shield_slam.flat", "shield_slam.bvCoef" },
  },
  -- Cleave R5 / Shield Bash R3: rate 0, not in the single-target rotation
  -- (AoE / interrupt rows kept in the declared ability table only).
  {
    id = "cleave", label = "Cleave (multi-target only)", unlockTop = 20,
    base60 = 50, kAP = 0, weaponM = 1.0, bvCoef = 0, flat60 = 100, threatMult = 1.0,
    hit = true, crit = true, rate = 0,
  },
  {
    id = "shield_bash", label = "Shield Bash (interrupt)", unlockTop = 12,
    base60 = 45, kAP = 0, weaponM = 0, bvCoef = 0, flat60 = 156, threatMult = 1.5,
    hit = true, crit = true, rate = 0,
  },
}
T.WARRIOR_ABILITIES = WARRIOR_ABILITY_DEFS

local function buildWarriorSheet(key, top)
  local tal = WARRIOR_TALENT_BY_BRACKET[key]
  local refdef = T.WARRIOR_REFERENCE
  local scale = top / refdef.scaleLevel
  local abilities = {}
  for _, def in ipairs(WARRIOR_ABILITY_DEFS) do
    local inRotation = def.rateKind ~= nil or (def.rate or 0) > 0
    if top >= def.unlockTop and inRotation then
      local a = {}
      for k, v in pairs(def) do a[k] = v end
      a.base = (def.base60 or 0) * (top / 60)
      a.flat = (def.flat60 or 0) * (top / 60)
      a.kAP = def.kAP or 0
      a.weaponM = def.weaponM or 0
      a.bvCoef = def.bvCoef or 0
      a.threatMult = def.threatMult or 1.0
      -- Per-cell A5 states: every warrior cell is declared; the pending cells
      -- keep their pending flag and carry no measured-by-owner tag.
      a.baseState = STATE_DECLARED
      a.flatState = STATE_DECLARED
      a.kState = STATE_DECLARED
      a.rateState = STATE_DECLARED
      a.critState = STATE_DECLARED
      a.multState = STATE_DECLARED
      a.bvState = STATE_DECLARED
      abilities[#abilities + 1] = a
    end
  end
  local blockChance = (top >= 60) and refdef.blockChance60 or refdef.blockChanceSub60
  local ref = {
    strength = refdef.strength * scale,
    agility = refdef.agility * scale,
    stamina = refdef.stamina * scale,
    armor = refdef.armor * scale,
    attackPower = 2 * refdef.strength * scale,
    weaponDps = refdef.weaponDps60 * (top / 60),
    weaponSpeed = refdef.weaponSpeed,
    crit = refdef.crit,
    hit = refdef.hit,
    expertise = refdef.expertise,
    blockValue = refdef.blockValue60 * (top / 60),
    blockChance = blockChance,
    dodge = refdef.dodge,
    parry = refdef.parry,
    agiPerCrit = refdef.agiPerCrit60 * (top / 60),
  }
  -- Revenge's declared rotation rate is frozen from the REFERENCE character's
  -- own avoidance (design D5/§6): min(1/5 s, dodge+parry+blockChance+shieldSpec).
  local revRate = (refdef.dodge + refdef.parry + blockChance + (tal.shieldSpec or 0)) / 100
  if revRate > T.WARRIOR_REVENGE_RATE_CAP then revRate = T.WARRIOR_REVENGE_RATE_CAP end
  return {
    kit = "prot_warrior",
    key = key,
    top = top,
    declared = true,
    talentProfile = tal,
    abilities = abilities,
    reference = ref,
    stanceMult = T.WARRIOR_STANCE_MULT,
    defiancePct = T.WARRIOR_DEFIANCE_PCT,
    critMult = T.CRIT_MULT,
    agiPerCrit = ref.agiPerCrit,
    revengeRate = revRate,
    stamp = T.WARRIOR_STAMP,
    unit = T.UNIT,
    unverifiedReason = "declared sheet: no warrior cell is measured on live characters; pending coefficients are carried in the band",
  }
end

T.WARRIOR_SHEETS = {}
for _, b in ipairs(T.BRACKETS) do T.WARRIOR_SHEETS[b.key] = buildWarriorSheet(b.key, b.top) end

-- ── Warrior word classification (design §8.1) ───────────────────────────────
-- PRICED (7): each has a client- or measurement-sourced channel in the kit.
-- ZERO (41): declared priced-at-zero with a premise (no fallback).
-- REFUSED (6): weapons (A7(d)), ExpertiseRating (no sourced conversion), Haste
-- (no melee-haste term), SpellPenetration (no mechanism); unknown -> refused.
local WARRIOR_PRICED_WORDS = {
  Strength = true, Agility = true, AttackPower = true, Hit = true,
  Crit = true, Expertise = true, Block = true,
}
local WARRIOR_PRICED_ORDER = {
  "Strength", "Agility", "AttackPower", "Hit", "Crit", "Expertise", "Block",
}

-- BonusArmor is declared zero on threat (Threat) only: Bonus Armor is
-- priced on survivability (Tank, 1:1 as Armor — mechanically identical in
-- mitigation), unmeasured on DPS (Physical), zero on threat (Threat). One
-- stat, three axes, no conversion invented: no approved source publishes a
-- Bonus Armor rate (Warrior dossier gap G-01; owner's ruling, Dec 22, 2026).
local WARRIOR_ZERO_WORDS = {
  Stamina = true, Armor = true, BonusArmor = true,
  Intellect = true, Spirit = true, MP5 = true, HP5 = true,
  SpellPower = true, HolyPower = true, SpellDamage = true, Healing = true,
  Dodge = true, Parry = true, BlockChance = true, Defense = true,
  RangedAttackPower = true, FeralAttackPower = true,
  FirePower = true, FrostPower = true, ShadowPower = true,
  NaturePower = true, ArcanePower = true, WandDps = true,
  Herbalism = true, Mining = true, Skinning = true, Fishing = true,
  Cooking = true, FirstAid = true, Enchanting = true, Alchemy = true,
  Blacksmithing = true, Leatherworking = true, Tailoring = true,
  Engineering = true,
  HolyResistance = true, FireResistance = true, NatureResistance = true,
  FrostResistance = true, ShadowResistance = true, ArcaneResistance = true,
}
local WARRIOR_ZERO_ORDER = {
  "Stamina", "Armor", "BonusArmor",
  "Intellect", "Spirit", "MP5", "HP5",
  "SpellPower", "HolyPower", "SpellDamage", "Healing",
  "Dodge", "Parry", "BlockChance", "Defense",
  "RangedAttackPower", "FeralAttackPower",
  "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "WandDps",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
  "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring",
  "Engineering",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}

local WARRIOR_REFUSED_WORDS = {
  WeaponDps = true, WeaponSpeed = true, WeaponSkill = true,
  ExpertiseRating = true, Haste = true, SpellPenetration = true,
}
local WARRIOR_REFUSED_ORDER = {
  "WeaponDps", "WeaponSpeed", "WeaponSkill",
  "ExpertiseRating", "Haste", "SpellPenetration",
}

T.WARRIOR_PRICED_ORDER = WARRIOR_PRICED_ORDER
T.WARRIOR_ZERO_ORDER = WARRIOR_ZERO_ORDER
T.WARRIOR_REFUSED_ORDER = WARRIOR_REFUSED_ORDER

-- A7(d) Phase 4: Prot Warrior ranged stat sticks (thrown / bow / gun /
-- crossbow) have no threat channel for ranged weapon DPS or speed; declared
-- zero under rangedStatStick mode (mutually exclusive with modeledWeapon).
local WARRIOR_RANGED_STAT_STICK_ZERO = {
  WeaponDps = true,
  RangedDps = true,
  WeaponSpeed = true,
}

local function warriorWordClass(word, mode)
  if type(word) ~= "string" then return nil end
  if WARRIOR_PRICED_WORDS[word] then return "priced" end
  if type(mode) == "table" and (mode.rangedStatStick == true or mode.thrownStatStick == true)
    and WARRIOR_RANGED_STAT_STICK_ZERO[word] then
    return "zero"
  end
  if type(mode) == "table" and mode.modeledWeapon == true
    and mode.rangedStatStick ~= true and mode.thrownStatStick ~= true
    and (word == "WeaponDps" or word == "WeaponSpeed") then
    return "priced"
  end
  if WARRIOR_ZERO_WORDS[word] then return "zero" end
  if WARRIOR_REFUSED_WORDS[word] then return "refused" end
  return "refused" -- unknown word: fail closed, never a silent zero
end

local function warriorDelta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

local function buildWarriorDelta(cand, eq, mode)
  local mw = type(mode) == "table" and mode.modeledWeapon == true
    and mode.rangedStatStick ~= true and mode.thrownStatStick ~= true
  return {
    dStr = warriorDelta(cand, eq, "Strength"),
    dAgi = warriorDelta(cand, eq, "Agility"),
    dAP = warriorDelta(cand, eq, "AttackPower"),
    dHitRating = warriorDelta(cand, eq, "Hit"),
    dCritRating = warriorDelta(cand, eq, "Crit"),
    dExp = warriorDelta(cand, eq, "Expertise"),
    dBV = warriorDelta(cand, eq, "Block"),
    dWeaponDps = mw and warriorDelta(cand, eq, "WeaponDps") or 0,
    dWeaponSpeed = mw and warriorDelta(cand, eq, "WeaponSpeed") or 0,
  }
end
local ZERO_WARRIOR_DELTA = {
  dStr = 0, dAgi = 0, dAP = 0, dHitRating = 0, dCritRating = 0, dExp = 0, dBV = 0,
  dWeaponDps = 0, dWeaponSpeed = 0,
}

local function checkWarriorPair(cand, eq, top, spec, mode)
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
          local cls = warriorWordClass(word, mode)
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

-- ── Warrior core calculator (design §5.1) ───────────────────────────────────
local function computeWarriorThreat(snap, sheet, ctx, d, p, otherScale, collectParts)
  p = p or {}
  d = d or ZERO_WARRIOR_DELTA
  local tal = sheet.talentProfile or {}
  local top = sheet.top
  local baseSpeed = snap.weaponSpeed or sheet.reference.weaponSpeed
  local speed = (num(baseSpeed) and baseSpeed or 0) + (d.dWeaponSpeed or 0)
  if not num(speed) or speed <= 0 then return nil end

  local stance = p.stance or sheet.stanceMult or T.WARRIOR_STANCE_MULT
  local defiancePct = sheet.defiancePct or T.WARRIOR_DEFIANCE_PCT
  -- 1-based table: talent rank 0/1/2/3 -> index 1/2/3/4 -> 0/0.07/0.13/0.20
  local defiance = 1 + (defiancePct[(tal.defiance or 0) + 1] or 0)
  local bastion = 1 + 0.02 * (tal.bastion or 0)
  local critMult = p.critMult or sheet.critMult or T.CRIT_MULT
  if critMult < 1 then critMult = 1 end

  -- Agi->crit: a TruthLayer-measured melee slope (snap.agiCritSlope, resolved
  -- in resolveWarriorTotals from totals.truth) replaces the declared
  -- level-scaled law; the perturbation still divides agiPerCrit by its scale
  -- (so +30% is a tighter curve) and, uncalibrated, this is byte-identical to
  -- the law before.
  local agiPerCrit = sheet.agiPerCrit or T.WARRIOR_AGI_PER_CRIT60
  if snap ~= nil and num(snap.agiCritSlope) and snap.agiCritSlope > 0 then
    agiPerCrit = 1 / snap.agiCritSlope
  end
  if p.agiCritScale then agiPerCrit = agiPerCrit / p.agiCritScale end

  local ap = (snap.attackPower or (2 * (snap.strength or 0)))
    + 2 * (d.dStr or 0) + (d.dAP or 0)
  if ap < 0 then ap = 0 end
  local wdps = (snap.weaponDps or sheet.reference.weaponDps or 0) + (d.dWeaponDps or 0)
  if not num(wdps) or wdps <= 0 then return nil end
  local mainDPS = wdps + (ap / 14) * (p.apWeight or 1.0)
  local swing = mainDPS * speed

  local crit = (snap.crit or 0) + ((d.dCritRating or 0) / T.CRIT_RATING_PER_PCT)
    + ((d.dAgi or 0) / agiPerCrit)
  if crit < 0 then crit = 0 elseif crit > 100 then crit = 100 end

  local hit = (snap.hit or 0) + ((d.dHitRating or 0) / T.HIT_RATING_PER_PCT)
    + (p.hitExtra or 0)
  if hit < 0 then hit = 0 end

  local exp = effectiveExpertise((snap.expertise or 0) + (d.dExp or 0))

  local bv = (snap.blockValue or sheet.reference.blockValue or 0) + (d.dBV or 0) + 0.05 * (d.dStr or 0)
  if bv < 0 then bv = 0 end

  local avoidScale = p.avoidScale or 1
  local miss = ctx.miss + (p.missExtra or 0) - hit
  if miss < 0 then miss = 0 end
  -- Expertise (the percent word) comes off target dodge AND parry; the
  -- "dodge only" reading is the band perturbation expOnParry = false.
  local dodge = ctx.dodge * avoidScale - exp
  if dodge < 0 then dodge = 0 end
  local parry = ctx.parry * avoidScale - ((p.expOnParry == false) and 0 or exp)
  if parry < 0 then parry = 0 end
  local block = ctx.block * avoidScale
  if block < 0 then block = 0 end
  local glance = ctx.glancing * (p.glanceScale or 1)

  local land = 1 - (miss + dodge + parry + block) / 100
  local special = land < 0 and 0 or land
  local whiteRaw = 1 - (miss + dodge + parry + block) / 100
    - glance * ctx.glancePenalty / 100
  local white = whiteRaw < 0 and 0 or whiteRaw
  local whiteCritCap = 100 - miss - dodge - parry - block - glance
  if whiteCritCap < 0 then whiteCritCap = 0 end
  local whiteCrit = crit < whiteCritCap and crit or whiteCritCap

  local hsCap = p.hsRateCap or T.WARRIOR_HS_RATE_CAP
  local hsRate = 1 / speed
  if hsRate > hsCap then hsRate = hsCap end
  local hasShield = (d.ohIsShield ~= false)
  local effBastion = hasShield and bastion or 1
  local effDefiance = hasShield and defiance or 1

  local total, terms = 0, {}
  local totalW, totalO = 0, 0
  local splitActive = (collectParts == true) or (otherScale ~= nil and otherScale < 1.0)
  for _, a in ipairs(sheet.abilities) do
    if top >= (a.unlockTop or 1) then
      local id = a.id
      local rate
      if id == "shield_slam" and not hasShield then
        rate = 0
      elseif a.rateKind == "white" then
        rate = 1 / speed - hsRate
      elseif a.rateKind == "hs" then
        rate = hsRate
      elseif a.rateKind == "revenge" then
        if not hasShield then
          rate = math.min(T.WARRIOR_REVENGE_RATE_CAP,
            ((sheet.reference.dodge or 4) + (sheet.reference.parry or 5)) / 100)
        else
          rate = sheet.revengeRate or 0
        end
      else
        rate = a.rate or 0
      end
      if p.rateScale ~= nil and p.rateScale[id] ~= nil then
        rate = rate * p.rateScale[id]
      end

      local base = a.base or 0
      if p.baseScale ~= nil and p.baseScale[id] ~= nil then
        base = base * p.baseScale[id]
      end
      local flat = a.flat or 0
      if p.flatScale ~= nil and p.flatScale[id] ~= nil then
        flat = flat * p.flatScale[id]
      end
      local kAP = a.kAP or 0
      if p.kAPScale ~= nil then kAP = kAP * p.kAPScale end
      if id == "sunder_armor" and p.sunderAP then kAP = p.sunderAP end
      if id == "thunder_clap" and p.thunderClapAP then kAP = p.thunderClapAP end
      local wm = a.weaponM or 0
      if p.weaponScale ~= nil then wm = wm * p.weaponScale end
      local bvcoef = a.bvCoef or 0
      if p.bvScale ~= nil then bvcoef = bvcoef * p.bvScale end

      local dmg = base + kAP * ap + wm * swing + bvcoef * bv
      if id == "revenge" then
        dmg = dmg * (1 + 0.20 * (tal.improvedRevenge or 0))
      end
      local dmgMult = 1.0
      if a.crit then
        local cpct = (a.rateKind == "white") and whiteCrit or crit
        dmgMult = 1.0 + (cpct / 100) * (critMult - 1.0)
      end
      dmg = dmg * effBastion

      local mult = a.threatMult or 1.0
      if p.multScale ~= nil and p.multScale[id] ~= nil then
        mult = mult * p.multScale[id]
      end
      local factor = 1.0
      if a.hit then
        factor = (a.rateKind == "white") and white or special
      end
      -- Classic threat structure: the ability's multiplier is on damage only
      -- and the flat is added after it; the stance/Defiance multiplier applies
      -- to ALL threat (damage and flat) [C1 "Increases all threat ... by 80%"].
      local contrib
      if splitActive then
        local revMult = (id == "revenge") and (1 + 0.20 * (tal.improvedRevenge or 0)) or 1.0
        local dmgW = (kAP * ap + wm * swing) * revMult * effBastion
        local dmgO = (base + bvcoef * bv) * revMult * effBastion
        local cW = rate * factor * (mult * dmgW * dmgMult) * stance * effDefiance
        local cO = rate * factor * (mult * dmgO * dmgMult + flat) * stance * effDefiance
        if not num(cW) or cW < 0 then cW = 0 end
        if not num(cO) or cO < 0 then cO = 0 end
        totalW = totalW + cW
        totalO = totalO + cO
        contrib = cW + cO * (otherScale or 1.0)
      else
        contrib = rate * factor * (mult * dmg * dmgMult + flat) * stance * effDefiance
      end
      if not num(contrib) or contrib < 0 then contrib = 0 end
      total = total + contrib
      terms[id] = contrib
    end
  end
  if not num(total) or total <= 0 then return nil end
  if collectParts then return total, terms, totalW, totalO end
  return total, terms
end

-- Declared sub-60 Warrior leveling reweight (owner ruling, Jan 2, 2027):
-- scale the non-(weapon+AP) leg so the pure weapon+AP-fed leg
-- (`wm * swing + kAP * ap`) represents `T.LEVELING_WEAPON_THREAT_SHARE` (0.50)
-- at the nominal equipped baseline. Never increases non-weapon threat (> 1.0),
-- and never fires for dungeon, raid, or level >= 60.
local function warriorLevelingOtherScale(snap, sheet, ctx, baseDelta)
  if ctx == nil or ctx.key ~= "leveling" or (sheet.top or 60) >= 60 then
    return 1.0
  end
  local _, _, w0, o0 = computeWarriorThreat(
    snap, sheet, ctx, baseDelta or ZERO_WARRIOR_DELTA, nil, 1.0, true
  )
  if num(w0) and w0 > 0 and num(o0) and o0 > 0 then
    local share = T.LEVELING_WEAPON_THREAT_SHARE
    local sc = (w0 * (1 - share)) / (o0 * share)
    if sc < 1.0 then return sc end
  end
  return 1.0
end

-- ── Warrior band: perturb the declared sheet (design §7) ───────────────────
T.WARRIOR_PERTURB = {
  coeff = 0.25,     -- kAP / weapon / block-value coefficients +-25%
  base = 0.15,      -- every rank base +-15%
  flat = 0.15,      -- every declared flat +-15%
  critMult = 0.20,  -- critMult 2.0 +- 0.2
  uptime = 0.25,    -- every rotation rate +-25%
  avoid = 0.25,     -- target avoidance table +-25%
  glance = 0.25,    -- glancing penalty +-25%
  stance = 0.15,    -- Defensive Stance +80% -> +65% / +95%
  agiCrit = 0.30,   -- sub-60 Agi->crit level scaling +-30%
  agiCritMeasured = 0.02, -- +/-2% residual measurement floor when agiCritSlope is TruthLayer-calibrated
  apConv = 0.10,    -- 14 AP = 1 DPS +-10%
}

local function buildWarriorPerturbations(sheet, ctx, snap, d)
  local P = T.WARRIOR_PERTURB
  local out = {}
  local function add(name, p) out[#out + 1] = { name = name, p = p } end
  local top = sheet.top
  local sunderFlat = 0
  for _, a in ipairs(sheet.abilities) do
    if a.id == "sunder_armor" then sunderFlat = a.flat or 0 end
  end
  local refAP = (snap ~= nil and num(snap.attackPower)) and snap.attackPower
    or (2 * (sheet.reference.strength or 0))
  local addedWeapon = false
  for _, a in ipairs(sheet.abilities) do
    local id = a.id
    if (a.flat or 0) > 0 then
      local up, dn = {}, {}
      up[id] = 1 + P.flat
      dn[id] = 1 - P.flat
      add("flat threat " .. id .. " +15%", { flatScale = up })
      add("flat threat " .. id .. " -15%", { flatScale = dn })
    end
    if (a.base or 0) > 0 then
      local up, dn = {}, {}
      up[id] = 1 + P.base
      dn[id] = 1 - P.base
      add("damage " .. id .. " +15%", { baseScale = up })
      add("damage " .. id .. " -15%", { baseScale = dn })
    end
    if (a.kAP or 0) > 0 then
      add("AP damage coefficient " .. id .. " +25%", { kAPScale = 1 + P.coeff })
      add("AP damage coefficient " .. id .. " -25%", { kAPScale = 1 - P.coeff })
    end
    if (a.weaponM or 0) > 0 and not addedWeapon then
      addedWeapon = true
      add("weapon term +25%", { weaponScale = 1 + P.coeff })
      add("weapon term -25%", { weaponScale = 1 - P.coeff })
    end
    if (a.bvCoef or 0) > 0 then
      add("block value scaling +25%", { bvScale = 1 + P.coeff })
      add("block value scaling -25%", { bvScale = 1 - P.coeff })
    end
    if a.rateKind ~= "white"
      and ((a.rate or 0) > 0 or a.rateKind == "hs" or a.rateKind == "revenge") then
      local up, dn = {}, {}
      up[id] = 1 + P.uptime
      dn[id] = 1 - P.uptime
      add("rotation rate " .. id .. " +25%", { rateScale = up })
      add("rotation rate " .. id .. " -25%", { rateScale = dn })
    end
  end
  add("crit multiplier +0.2", { critMult = (sheet.critMult or T.CRIT_MULT) + P.critMult })
  add("crit multiplier -0.2", { critMult = (sheet.critMult or T.CRIT_MULT) - P.critMult })
  add("AP->DPS conversion +10% (14 AP = 1 DPS)", { apWeight = 1 + P.apConv })
  add("AP->DPS conversion -10% (14 AP = 1 DPS)", { apWeight = 1 - P.apConv })
  add("Defensive Stance +80% -> +65%", { stance = 1.65 })
  add("Defensive Stance +80% -> +95%", { stance = 1.95 })
  add("target avoidance +25%", { avoidScale = 1 + P.avoid })
  add("target avoidance -25%", { avoidScale = 1 - P.avoid })
  add("glancing penalty +25%", { glanceScale = 1 + P.glance })
  add("glancing penalty -25%", { glanceScale = 1 - P.glance })
  -- Design §7 item 12: the Classic +3 hit suppression (9% melee cap) is a
  -- RAID-only alternative and is absent from the leveling/dungeon lists.
  if ctx.key == "raid" then
    local extra = 9 - ctx.miss
    if extra > 0 then
      add("melee hit cap 9% (1% suppression)", { missExtra = extra })
    end
  end
  -- Pending-measurement alternatives (design §7 items 13-17).
  add("Sunder Armor AP term on (25% of flat at ref AP)",
    { sunderAP = 0.25 * sunderFlat / math.max(1, refAP) })
  add("Thunder Clap AP term center (3.1% AP, Foreverhead fit)",
    { thunderClapAP = T.THUNDER_CLAP_KAP_CENTER })
  add("Thunder Clap AP term high (9.0% AP, forum upper bound)",
    { thunderClapAP = T.THUNDER_CLAP_KAP_HIGH })
  add("Shield Slam flat threat x1.5 ('very high')", { flatScale = { shield_slam = 1.5 } })
  add("Thunder Clap threat multiplier 1.0 (reduced)", { multScale = { thunder_clap = 1.0 / 2.5 } })
  add("Revenge flat excluded (multiplier only)", { flatScale = { revenge = 0.0 } })
  add("Revenge flat x2", { flatScale = { revenge = 2.0 } })
  add("expertise reduces dodge only", { expOnParry = false })
  if type(snap) == "table" and num(snap.agiCritSlope) and snap.agiCritSlope > 0 then
    local meas = P.agiCritMeasured or 0.02
    add("Agi->crit measured residual +2%", { agiCritScale = 1 + meas })
    add("Agi->crit measured residual -2%", { agiCritScale = 1 - meas })
  elseif top < 60 then
    add("Agi->crit level scaling +30%", { agiCritScale = 1 + P.agiCrit })
    add("Agi->crit level scaling -30%", { agiCritScale = 1 - P.agiCrit })
  end
  -- A7(d) Phase 1A: when weapon speed changes, add the rage-flooded Heroic
  -- Strike cadence alternative (up to 1/speed, where faster 1H weapons dump
  -- more HS bonus + flat threat per second vs the nominal rage-capped 0.20/s
  -- where slower 1H weapons convert more glancing white swings to yellow HS).
  if type(d) == "table" and ((d.dWeaponSpeed or 0) ~= 0 or d.includeSpeedPerturb == true) then
    out[#out + 1] = {
      name = "Heroic Strike rage-flooded cadence (up to 1/speed)",
      p = { hsRateCap = 1.0 },
      speedOnly = true,
    }
  end
  return out
end

local function evaluateWarriorContext(snap, sheet, ctx, d, perturbList)
  local otherScale = warriorLevelingOtherScale(snap, sheet, ctx, ZERO_WARRIOR_DELTA)
  local c0, cp = computeWarriorThreat(snap, sheet, ctx, d, nil, otherScale)
  local e0, ep = computeWarriorThreat(snap, sheet, ctx, ZERO_WARRIOR_DELTA, nil, otherScale)
  if c0 == nil or e0 == nil then return nil, "no_output" end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil, "no_output" end

  local band, worst, produced = 0, nil, 0
  local items = perturbList or buildWarriorPerturbations(sheet, ctx, snap, d)
  for _, item in ipairs(items) do
    local c = computeWarriorThreat(snap, sheet, ctx, d, item.p, otherScale)
    local e = computeWarriorThreat(snap, sheet, ctx, ZERO_WARRIOR_DELTA, item.p, otherScale)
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
    levelingWeaponShareApplied = (otherScale < 1.0) or nil,
  }
end
-- Exported for the spec's band-refusal path (optional perturbation list:
-- produced == 0 -> no_band is otherwise unreachable with the declared list).
T.evaluateWarriorContext = evaluateWarriorContext

local function validWarriorSheet(sheet)
  if type(sheet) ~= "table" then return false end
  if sheet.kit ~= "prot_warrior" then return false end
  if sheet.declared ~= true then return false end
  if type(sheet.stamp) ~= "table" or type(sheet.talentProfile) ~= "table" then return false end
  if type(sheet.abilities) ~= "table" or #sheet.abilities == 0 then return false end
  local ref = sheet.reference
  if type(ref) ~= "table" then return false end
  for _, f in ipairs({ "strength", "agility", "crit", "hit", "expertise",
    "blockValue", "blockChance", "dodge", "parry", "weaponDps", "weaponSpeed",
    "agiPerCrit" }) do
    if not num(ref[f]) then return false end
  end
  return true
end

local function warriorReferenceSnapshot(sheet)
  local ref = sheet.reference
  return {
    strength = ref.strength,
    agility = ref.agility,
    attackPower = 2 * ref.strength,
    weaponDps = ref.weaponDps,
    weaponSpeed = ref.weaponSpeed,
    crit = ref.crit + ref.agility / ref.agiPerCrit,
    hit = ref.hit,
    expertise = ref.expertise,
    blockValue = ref.blockValue,
    agiPerCrit = ref.agiPerCrit,
    level = sheet.top,
  }
end

-- ── Warrior totals: live reader + totals screen (design §9) ────────────────
local function inCombat()
  if type(pkg) == "table" and type(pkg.InCombat) == "function" then return pkg.InCombat() end
  local fn = rawget(_G, "InCombatLockdown")
  if type(fn) ~= "function" then return false end
  local ok, res = pcall(fn)
  if not ok or res then return true end
  return false
end

T._cachedThreat = nil

-- Truth Layer Agi->Physical-Crit slope (Phase 3): every tank threat kit is a
-- MELEE channel, so a TruthLayer record is only accepted when its channel is
-- "melee". A flat totals.agiCritSlope (caller-injected) is honoured untagged,
-- the same precedence the intCritSlope path uses. Secret values fail closed.
local function attachAgiCritSlope(snap, totals)
  local truth = type(totals) == "table" and totals.truth or nil
  local raw = type(truth) == "table" and truth.agiCritSlope or nil
  local ch = type(truth) == "table" and truth.agiCritChannel or nil
  if safeIsSecret(raw) or safeIsSecret(ch) then return false end
  if num(snap.agiCritSlope) and snap.agiCritSlope > 0 then return true end
  local flat = type(totals) == "table" and totals.agiCritSlope or nil
  if safeIsSecret(flat) then return false end
  snap.agiCritSlope = nil
  if num(raw) and raw > 0 and ch == "melee" then
    snap.agiCritSlope = raw
  elseif num(flat) and flat > 0 then
    snap.agiCritSlope = flat
  end
  return true
end

--- Read the live tank character totals out of combat (design §9.2).
--- Called from resolveWarriorTotals and resolveBearTotals (tank kits only).
--- Returns `{ attackPower, weaponDps, crit, hit, expertise, level }` plus
--- `weaponSpeed` for the warrior kit (the bear swing is the declared 2.5 s
--- form constant, so the bear snapshot carries no weapon speed), or nil (in
--- combat with no cache, or any secret value). weaponDps is the weapon's OWN
--- DPS — AP/14 subtracted from the UnitDamage range — so AP is never counted
--- twice; nil means no weapon was read (the resolver then uses the declared
--- reference weapon, never the paper-doll DPS).
function T.ReadTotals(spec)
  if inCombat() then return T._cachedThreat end
  local prof = resolveProfile(spec)
  local kit = prof and prof.kit or nil
  local secret = false
  local function cleanNum(v)
    if safeIsSecret(v) then secret = true; return nil end
    if num(v) then return v end
    return nil
  end

  local ap = nil
  local apFn = rawget(_G, "UnitAttackPower")
  if type(apFn) == "function" then
    local ok, base, pos, neg = pcall(apFn, "player")
    if ok then
      local b, p, n = cleanNum(base), cleanNum(pos), cleanNum(neg)
      if b ~= nil then ap = b + (p or 0) + (n or 0) end
    end
  end

  local crit = nil
  local critFn = rawget(_G, "GetCritChance")
  if type(critFn) == "function" then
    local ok, c = pcall(critFn)
    if ok then crit = cleanNum(c) end
  end

  local weaponDps, weaponSpeed = nil, nil
  local dmgFn = rawget(_G, "UnitDamage")
  local spdFn = rawget(_G, "UnitAttackSpeed")
  if type(dmgFn) == "function" and type(spdFn) == "function" then
    local okD, minD, maxD = pcall(dmgFn, "player")
    local okS, mainSpeed = pcall(spdFn, "player")
    if okD and okS then
      local lo, hi, sp = cleanNum(minD), cleanNum(maxD), cleanNum(mainSpeed)
      if sp ~= nil and sp > 0 and lo ~= nil and hi ~= nil and (lo + hi) > 0 then
        weaponSpeed = sp
        if ap ~= nil then
          local own = ((lo + hi) / 2) / sp - (ap / 14)
          if own > 0 then weaponDps = own end
        end
      end
    end
  end

  local hit, expertise = 0, 0
  local V = rawget(_G, "Verdict")
  if type(V) == "table" then
    if type(V.playerHitPercent) == "function" then
      local okH, h = pcall(V.playerHitPercent, "melee")
      if okH then local hv = cleanNum(h); if hv ~= nil then hit = hv end end
    end
    if type(V.playerExpertisePercent) == "function" then
      local okE, e = pcall(V.playerExpertisePercent)
      if okE then local ev = cleanNum(e); if ev ~= nil then expertise = ev end end
    end
  end

  local level = nil
  local lvlFn = rawget(_G, "UnitLevel")
  if type(lvlFn) == "function" then
    local okL, l = pcall(lvlFn, "player")
    if okL then level = cleanNum(l) end
  end

  if secret then return nil end
  if not num(ap) or ap < 0 or not num(crit) or crit < 0 then return nil end
  local snap = {
    attackPower = ap,
    weaponDps = weaponDps,
    weaponSpeed = weaponSpeed,
    crit = crit,
    hit = hit,
    expertise = expertise,
    level = level,
  }
  -- Bear branch: the bear kit needs no weapon speed (the form swing is the
  -- 2.5 s sheet constant) and no totals.tank; the snapshot omits weaponSpeed.
  if kit == "prot_bear" then snap.weaponSpeed = nil end
  T._cachedThreat = snap
  return snap
end

-- Cache invalidation on the same events as Physical, through the shared
-- pkg.WatchEvents skeleton (zero work before ADDON_LOADED). A shapeshift-form
-- change invalidates too: the form AP rides `UnitAttackPower` (and the bear
-- form is the whole threat multiplier), so a form change must drop the cache
-- (event name from the pinned client docs, SpellBookDocumentation
-- UPDATE_SHAPESHIFT_FORM).
if type(pkg) == "table" and type(pkg.WatchEvents) == "function" then
  pkg.WatchEvents({
    events = {
      "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED",
      "UPDATE_SHAPESHIFT_FORM",
    },
    unitEvents = { "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_DAMAGE", "UNIT_ATTACK_SPEED" },
    onEvent = function()
      if not inCombat() then T._cachedThreat = nil end
    end,
  })
end

local function resolveWarriorTotals(spec, totals, sheet)
  if type(totals) ~= "table" then
    return nil, "no totals: the model needs the character's own numbers", "no_totals"
  end
  if totals.secret == true then
    return nil, "totals are secret: the client would not hand them over", "secret_totals"
  end
  local ref = sheet.reference
  local ts = type(totals.threat) == "table" and totals.threat or nil
  local snap
  if ts ~= nil then
    snap = {
      attackPower = ts.attackPower,
      weaponDps = ts.weaponDps,
      weaponSpeed = ts.weaponSpeed,
      crit = ts.crit,
      hit = ts.hit,
      expertise = ts.expertise,
      blockValue = (ts.blockValue ~= nil and ts.blockValue)
        or (type(totals.tank) == "table" and totals.tank.blockValue or nil),
      strength = (ts.strength ~= nil and ts.strength)
        or (type(totals.stats) == "table" and totals.stats.Strength or nil),
      agility = (ts.agility ~= nil and ts.agility)
        or (type(totals.stats) == "table" and totals.stats.Agility or nil),
      level = (ts.level ~= nil and ts.level) or totals.level,
    }
  else
    local live = T.ReadTotals(spec)
    if type(live) ~= "table" then
      return nil, "threat totals are incomplete: attack power, weapon and crit are required",
        "incomplete_totals"
    end
    local stats = type(totals.stats) == "table" and totals.stats or {}
    local tank = type(totals.tank) == "table" and totals.tank or {}
    snap = {
      attackPower = live.attackPower,
      weaponDps = live.weaponDps,
      weaponSpeed = live.weaponSpeed,
      crit = live.crit,
      hit = live.hit,
      expertise = live.expertise,
      blockValue = tank.blockValue,
      strength = stats.Strength,
      agility = stats.Agility,
      level = (num(totals.level) and totals.level) or live.level,
    }
  end

  -- Secret screen over every numeric pool (before any validation/default).
  for _, k in ipairs({ "attackPower", "weaponDps", "weaponSpeed", "crit", "hit",
    "expertise", "blockValue", "strength", "agility", "agiCritSlope" }) do
    if safeIsSecret(snap[k]) then
      return nil, "totals are secret: the client would not hand them over", "secret_totals"
    end
  end
  if not attachAgiCritSlope(snap, totals) then
    return nil, "totals are secret: the client would not hand them over", "secret_totals"
  end

  -- Required: attack power >= 0, crit >= 0.
  if not num(snap.attackPower) or snap.attackPower < 0 then
    return nil, "threat totals are incomplete: attack power is not a number", "incomplete_totals"
  end
  if not num(snap.crit) or snap.crit < 0 then
    return nil, "threat totals are incomplete: crit is not a number", "incomplete_totals"
  end

  -- Weapon: an ABSENT read falls back to the declared reference weapon; a
  -- present value that is not > 0 is incomplete (never the paper-doll DPS).
  if snap.weaponDps == nil then
    snap.weaponDps = ref.weaponDps
  elseif not num(snap.weaponDps) or snap.weaponDps <= 0 then
    return nil, "threat totals are incomplete: weapon damage per second is not a number",
      "incomplete_totals"
  end
  if snap.weaponSpeed == nil then
    snap.weaponSpeed = ref.weaponSpeed
  elseif not num(snap.weaponSpeed) or snap.weaponSpeed <= 0 then
    return nil, "threat totals are incomplete: weapon speed is not a number", "incomplete_totals"
  end

  if snap.hit == nil then
    snap.hit = 0
  elseif not num(snap.hit) then
    return nil, "threat totals are incomplete: hit is not a number", "incomplete_totals"
  end
  if snap.expertise == nil then
    snap.expertise = 0
  elseif not num(snap.expertise) then
    return nil, "threat totals are incomplete: expertise is not a number", "incomplete_totals"
  end
  if snap.blockValue == nil then
    snap.blockValue = ref.blockValue
  elseif not num(snap.blockValue) then
    return nil, "threat totals are incomplete: block value is not a number", "incomplete_totals"
  end
  if snap.strength == nil then snap.strength = ref.strength
  elseif not num(snap.strength) then
    return nil, "threat totals are incomplete: strength is not a number", "incomplete_totals"
  end
  if snap.agility == nil then snap.agility = ref.agility
  elseif not num(snap.agility) then
    return nil, "threat totals are incomplete: agility is not a number", "incomplete_totals"
  end
  if snap.level == nil then snap.level = sheet.top
  elseif not num(snap.level) then
    return nil, "threat totals are incomplete: level is not a number", "incomplete_totals"
  end
  return snap, nil, nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- DRUID (Feral Bear) tank threat sheet (kit `prot_bear`) — design
-- `2026-12-17-a7b-bear-threat-sheet-design.md` (card t_74232ed1; director
-- rulings F1-F10). Declared sheet only; the paladin and warrior paths above
-- are untouched.
-- ═══════════════════════════════════════════════════════════════════════════

-- A5 stamp for the bear kit: B3-30 flips measuredByOwner = true (owner Dec 31
-- ruling: official Blizzard patch notes count as owner-grade) and promotes the
-- 5 patch-note-verified threat multipliers from pendingMeasurement (12 -> 7)
-- into measuredCells (0 -> 5). Zero constant changes.
T.BEAR_STAMP = {
  state = "formula-derived from a declared sheet",
  verified = false,
  unverified = true,
  states = {
    "measured on live characters",
    "formula-derived from a declared sheet",
    "unverified",
  },
  measuredByOwner = true,
  measuredCells = {
    "bear_form.threatMult", "maul.threatMult", "lacerate.hitMult", "lacerate.bleedMult",
    "primal_bite.threatMult",
  },
  pendingMeasurement = { -- the remaining cells a sitting would settle (§16)
    "faerie_fire.flat", "lacerate.directHitWeaponShare",
    "swipe.threatMult", "swipe.apCoef", "demoralizing_roar.rankLadder", "target avoidance",
    "expertise-rating conversion",
  },
  declaredCells = {
    "all rank bases", "all rotation rates", "reference pools", "reference weapon", "form speed 2.5 s",
    "form AP 3 x level", "talent profiles", "flat threat values", "threat multipliers",
    "lacerate mean existing stacks", "target avoidance table", "glancing table",
  },
  source = "Forever client build 1.60.1.71346 tooltips/effects and checked notes (read 2026-12-17) + Blizzard "
    .. "Development Notes Nov 2 2026 (bear form +115% threat) + Class Tuning incoming Dec 4/7 2026 (Maul 1.2, "
    .. "Lacerate 1.5 / 2.3, Primal Bite 2.1) + Class Deep Dive Hunter and Druid Sep 30 2026 + Classic live "
    .. "baseline (Warcraft Tavern) — no bear live read; owner sitting 2026-12-15 is paladin only",
  note = "no cell measured on live characters for the bear kit; the form multiplier and the four Dec 4 ability "
    .. "multipliers are announcements (server-side; the client shows a server-script dummy) and are carried at their "
    .. "pre-Dec 4 / beta / Classic alternatives in the band; Faerie Fire's flat is declared at the Classic 108 "
    .. "(the client threat effect is 0); Lacerate's direct-hit weapon share is declared at 20% x 2.0 mean stacks; "
    .. "rank bases, rates, reference pools, form speed, form AP and weapon are declared",
}

-- The bear attack table per context (design §12.1, D6): melee miss, target
-- dodge/parry/block %, glancing chance and average glancing penalty. The hit
-- caps are the shared T.CONTEXTS[k].hitCaps (melee 5/6/8, spell 4/11/17).
T.BEAR_CONTEXTS = {
  leveling = { key = "leveling", label = "Leveling", miss = 5, dodge = 5.0, parry = 5.0, block = 5.0, glancing = 10, glancePenalty = 0.05 },
  dungeon  = { key = "dungeon",  label = "Dungeon",  miss = 6, dodge = 5.5, parry = 11.0, block = 5.0, glancing = 30, glancePenalty = 0.15 },
  raid     = { key = "raid",     label = "Raid",     miss = 8, dodge = 6.5, parry = 14.0, block = 5.0, glancing = 40, glancePenalty = 0.35 },
}

T.BEAR_FORM_MULT = 2.15            -- Bear/Dire Bear: +115% threat (Nov 2 2026 notes)
T.BEAR_FORM_ALTERNATIVES = { 1.50, 1.30 } -- Oct 8 beta value / Classic value (band)
T.BEAR_FORM_SPEED = 2.5            -- form attack speed, SpellShapeshiftForm (seconds)
T.BEAR_MAUL_RATE_CAP = 0.20        -- Maul: min(0.20 s^-1, 1/formSpeed), on-next-swing
T.BEAR_CRIT_MULT = 2.0             -- base crit multiplier; Natural Instinct lifts it
T.BEAR_AGI_PER_CRIT60 = 20         -- 20 Agi = 1% crit at 60, scaled by top/60
T.BEAR_LACERATE_STACKS = 2.0       -- declared mean existing applications (D16)

-- The declared bear reference character (design §4.1), scaled by top/47.
-- No owner bear live read exists (tank-rest F8): the pools are the S2 L48
-- fixture the design declares.
T.BEAR_REFERENCE = {
  scaleLevel = 47,
  strength = 170,
  agility = 75,
  stamina = 190,
  armor = 3100,
  critBase = 5,                -- base 5% melee crit
  sharpenedClawsPerRank = 3,   -- +3% crit per rank in form
  leaderOfThePackCrit = 3,     -- +3% crit (party and the druid itself)
  hit = 0,                     -- declared reference gear hit
  expertise = 0,
  formApPerLevel = 3,          -- Bear +120 @ 40 / Dire Bear +180 @ 60
  predatoryStrikesPerRank = 0.5, -- 1.5 x top x rank/3 = 0.5 x top per rank
  weaponDps60 = 50,            -- declared reference weapon, scaled by top/60
  agiPerCrit60 = 20,
  maulRate = 0.20,
  lacerateStacks = 2.0,
}

-- Declared threat-relevant Feral talents per bracket (design §4.2, AM3 shape).
-- Threat-neutral / rage-only points are deliberately absent. `primalBite` is a
-- talent flag, but its row is gated at unlockTop 40 (the rank-1 spell stores
-- level 40).
local BEAR_TALENT_BY_BRACKET = {
  ["1-4"]   = { points = 0,  sharpenedClaws = 0, feralInstinct = 0, savageFury = 0, predatoryStrikes = 0, lacerate = 0, leaderOfThePack = 0, primalBite = 0, naturalInstinct = 0, rendAndTear = 0 },
  ["5-9"]   = { points = 0,  sharpenedClaws = 0, feralInstinct = 0, savageFury = 0, predatoryStrikes = 0, lacerate = 0, leaderOfThePack = 0, primalBite = 0, naturalInstinct = 0, rendAndTear = 0 },
  ["10-14"] = { points = 5,  sharpenedClaws = 0, feralInstinct = 3, savageFury = 0, predatoryStrikes = 0, lacerate = 0, leaderOfThePack = 0, primalBite = 0, naturalInstinct = 0, rendAndTear = 0 },
  ["15-19"] = { points = 10, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 0, lacerate = 0, leaderOfThePack = 0, primalBite = 0, naturalInstinct = 0, rendAndTear = 0 },
  ["20-24"] = { points = 15, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 0, leaderOfThePack = 0, primalBite = 0, naturalInstinct = 0, rendAndTear = 0 },
  ["25-29"] = { points = 20, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 0, primalBite = 0, naturalInstinct = 2, rendAndTear = 0 },
  ["30-34"] = { points = 25, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 1, primalBite = 0, naturalInstinct = 2, rendAndTear = 2 },
  ["35-39"] = { points = 30, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 1, primalBite = 1, naturalInstinct = 2, rendAndTear = 3 },
  ["40-44"] = { points = 35, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 1, primalBite = 1, naturalInstinct = 2, rendAndTear = 5 },
  ["45-49"] = { points = 40, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 1, primalBite = 1, naturalInstinct = 2, rendAndTear = 5 },
  ["50-54"] = { points = 45, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 1, primalBite = 1, naturalInstinct = 2, rendAndTear = 5 },
  ["55-59"] = { points = 50, sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 1, primalBite = 1, naturalInstinct = 2, rendAndTear = 5 },
  ["60"]    = { points = 51, spec = "Archon 9/32/10 (Naturalist 5, Genesis 5)", sharpenedClaws = 2, feralInstinct = 3, savageFury = 2, predatoryStrikes = 3, lacerate = 1, leaderOfThePack = 1, primalBite = 1, naturalInstinct = 2, rendAndTear = 5, naturalist = 5, genesis = 5 },
}
for _, tal in pairs(BEAR_TALENT_BY_BRACKET) do
  tal.note = "declared threat-relevant talents only; non-threat points not listed"
  if tal.naturalist == nil then tal.naturalist = 0 end
  if tal.genesis == nil then tal.genesis = 0 end
end
T.BEAR_TALENT_BY_BRACKET = BEAR_TALENT_BY_BRACKET

-- The declared bear ability sheet (design §3), 8 defs. `base60` is the L60
-- rank damage and `flat60` the L60 flat threat; per bracket the sheet stores
-- `base = base60 * top/60`, `flat = flat60 * top/60` (the paladin declared
-- linear rank curve). `unlockTop` gates the row; `talent` gates a talent row
-- (Lacerate hit + bleed: `lacerate`; Primal Bite: `primalBite`). `weaponM`
-- multiplies the form swing `(weaponDps + AP/14) * 2.5`; `kAP` multiplies AP;
-- `mult` is the ability's own threat multiplier on damage. Swipe is kept as a
-- row at rate 0 (AoE only: 3 targets) so the AoE story and the 3% AP channel
-- are declared. Every cell is `formula-derived from a declared sheet`; the
-- pending cells keep their pending flag and carry no measured-by-owner tag.
local BEAR_ABILITY_DEFS = {
  -- Form auto-attacks: one damage = one threat, x form. White swings replace
  -- nothing; Maul takes the next swing (white rate = 1/2.5 - maulRate).
  {
    id = "white", label = "white swings", unlockTop = 1,
    base60 = 0, kAP = 0, weaponM = 1.0, flat60 = 0, mult = 1.0,
    hitType = "melee", crit = true, rateKind = "white",
  },
  -- Maul R7: swing + 128, threat multiplier 1.2 (Dec 4; pre-Dec 4 1.75 in the
  -- band). Savage Fury +5%/rank and Rend and Tear +3%/rank while bleeding.
  {
    id = "maul", label = "Maul (bonus)", unlockTop = 10,
    base60 = 128, kAP = 0, weaponM = 1.0, flat60 = 0, mult = 1.2,
    hitType = "melee", crit = true, rateKind = "maul",
    savageFury = true, rendAndTear = true,
    multPending = true, pendingMeasurement = { "maul.threatMult" },
  },
  -- Demoralizing Roar R5: flat 42 + 0.8 x level = 90 at 60 (client effect);
  -- no damage, no hit roll, no crit.
  {
    id = "demoralizing_roar", label = "Demoralizing Roar", unlockTop = 10,
    base60 = 0, kAP = 0, weaponM = 0, flat60 = 90, mult = 1.0,
    hitType = "none", crit = false, rate = 1 / 30,
    flatPending = true, pendingMeasurement = { "demoralizing_roar.rankLadder" },
  },
  -- Swipe R5: 83 + 3% AP per target (Oct 1 note, server-side), multiplier 1.75
  -- (Classic); AoE only -> rate 0 in the single-target reference rotation.
  {
    id = "swipe", label = "Swipe (AoE only)", unlockTop = 16,
    base60 = 83, kAP = 0.03, weaponM = 0, flat60 = 0, mult = 1.75,
    hitType = "melee", crit = true, rate = 0,
    savageFury = true, feralInstinct = true, rendAndTear = true,
    kAPPending = true, multPending = true,
    pendingMeasurement = { "swipe.threatMult", "swipe.apCoef" },
  },
  -- Faerie Fire R4: flat 108 (Classic baseline; the client threat effect is 0)
  -- rolled on spell hit; no damage, no crit; 40 s debuff -> 1/40 upkeep.
  {
    id = "faerie_fire", label = "Faerie Fire", unlockTop = 18,
    base60 = 0, kAP = 0, weaponM = 0, flat60 = 108, mult = 1.0,
    hitType = "spell", crit = false, rate = 1 / 40,
    flatPending = true, pendingMeasurement = { "faerie_fire.flat" },
  },
  -- Lacerate (Feral row-4 talent, 1 point): bleed 75 over 15 s per application
  -- (multiplier 2.3) plus 20% weapon damage per existing stack on the
  -- application (multiplier 1.5); mean 2.0 existing stacks -> weaponM 0.40
  -- (declared, D16; carried in the band at 0 and at 100% swing).
  {
    id = "lacerate_hit", label = "Lacerate (weapon damage)", unlockTop = 25,
    base60 = 0, kAP = 0, weaponM = 0.40, flat60 = 0, mult = 1.5,
    hitType = "melee", crit = true, rate = 1 / 3,
    talent = "lacerate", laceratePair = true, rendAndTear = true,
    weaponMPending = true, multPending = true,
    pendingMeasurement = { "lacerate.hitMult", "lacerate.directHitWeaponShare" },
  },
  {
    id = "lacerate_bleed", label = "Lacerate (bleed, 15 s)", unlockTop = 25,
    base60 = 75, kAP = 0, weaponM = 0, flat60 = 0, mult = 2.3,
    hitType = "melee", crit = false, rate = 1 / 3, periodic = true,
    talent = "lacerate", laceratePair = true,
    multPending = true, pendingMeasurement = { "lacerate.bleedMult" },
  },
  -- Primal Bite R3: swing + 77, threat multiplier 2.1 (Dec 4; 3.0 in the
  -- band); 6 s cooldown; Feral row-7 talent (rank 1 stores level 40).
  {
    id = "primal_bite", label = "Primal Bite", unlockTop = 40,
    base60 = 77, kAP = 0, weaponM = 1.0, flat60 = 0, mult = 2.1,
    hitType = "melee", crit = true, rate = 1 / 6,
    talent = "primalBite", rendAndTear = true,
    multPending = true, pendingMeasurement = { "primal_bite.threatMult" },
  },
}
T.BEAR_ABILITIES = BEAR_ABILITY_DEFS

local function buildBearSheet(key, top)
  local tal = BEAR_TALENT_BY_BRACKET[key]
  local refdef = T.BEAR_REFERENCE
  local scale = top / refdef.scaleLevel
  local abilities = {}
  for _, def in ipairs(BEAR_ABILITY_DEFS) do
    local gated = true
    if def.talent ~= nil and (tal[def.talent] or 0) <= 0 then gated = false end
    if top >= def.unlockTop and gated then
      local a = {}
      for k, v in pairs(def) do a[k] = v end
      a.base = (def.base60 or 0) * (top / 60)
      a.flat = (def.flat60 or 0) * (top / 60)
      a.kAP = def.kAP or 0
      a.weaponM = def.weaponM or 0
      a.mult = def.mult or 1.0
      -- Per-cell A5 states: every bear cell is declared; the pending cells keep
      -- their pending flag and carry no measured-by-owner tag.
      a.baseState = STATE_DECLARED
      a.flatState = STATE_DECLARED
      a.kState = STATE_DECLARED
      a.rateState = STATE_DECLARED
      a.critState = STATE_DECLARED
      a.multState = STATE_DECLARED
      a.weaponMState = STATE_DECLARED
      abilities[#abilities + 1] = a
    end
  end
  local strength = refdef.strength * scale
  local agility = refdef.agility * scale
  local agiPerCrit = refdef.agiPerCrit60 * (top / 60)
  local formAp = refdef.formApPerLevel * top
  local psAp = refdef.predatoryStrikesPerRank * top * (tal.predatoryStrikes or 0)
  local attackPower = 2 * strength + formAp + psAp
  -- The all-in reference crit: base 5 + Agility/agiPerCrit + Sharpened Claws +
  -- Leader of the Pack (§4.1); the same meaning as GetCritChance in form.
  local crit = refdef.critBase + agility / agiPerCrit
    + refdef.sharpenedClawsPerRank * (tal.sharpenedClaws or 0)
    + (tal.leaderOfThePack or 0) * refdef.leaderOfThePackCrit
  local ref = {
    strength = strength,
    agility = agility,
    stamina = refdef.stamina * scale,
    armor = refdef.armor * scale,
    attackPower = attackPower,
    weaponDps = refdef.weaponDps60 * (top / 60),
    formSpeed = T.BEAR_FORM_SPEED,
    crit = crit,
    hit = refdef.hit,
    expertise = refdef.expertise,
    agiPerCrit = agiPerCrit,
    formAp = formAp,
    predatoryStrikesAp = psAp,
  }
  return {
    kit = "prot_bear",
    key = key,
    top = top,
    declared = true,
    talentProfile = tal,
    abilities = abilities,
    reference = ref,
    formMult = T.BEAR_FORM_MULT,
    formSpeed = T.BEAR_FORM_SPEED,
    critMult = T.BEAR_CRIT_MULT * (1 + 0.10 * (tal.naturalInstinct or 0)),
    agiPerCrit = agiPerCrit,
    lacerateStacks = T.BEAR_LACERATE_STACKS,
    maulRate = math.min(T.BEAR_MAUL_RATE_CAP, 1 / T.BEAR_FORM_SPEED),
    stamp = T.BEAR_STAMP,
    unit = T.UNIT,
    unverifiedReason = "declared sheet: no bear cell is measured on live characters; pending coefficients are carried in the band",
  }
end

T.BEAR_SHEETS = {}
for _, b in ipairs(T.BRACKETS) do T.BEAR_SHEETS[b.key] = buildBearSheet(b.key, b.top) end

-- ── Bear word classification (design §8.1) ──────────────────────────────────
-- PRICED (7): Strength, Agility (crit only — NOT AP), AttackPower,
-- FeralAttackPower, Hit, Crit, Expertise.
-- ZERO (41): declared priced-at-zero with a premise (no fallback). Block is
-- zero (a bear has no shield; canBlock = false); FeralAttackPower is priced
-- (swapped vs the warrior sheet).
-- REFUSED (6): the three weapon words (A7(d)), ExpertiseRating (no sourced
-- conversion), Haste (no melee-haste term; the 2.5 s swing is a constant),
-- SpellPenetration; unknown -> refused.
local BEAR_PRICED_WORDS = {
  Strength = true, Agility = true, AttackPower = true, FeralAttackPower = true,
  Hit = true, Crit = true, Expertise = true,
}
local BEAR_PRICED_ORDER = {
  "Strength", "Agility", "AttackPower", "FeralAttackPower", "Hit", "Crit", "Expertise",
}

local BEAR_ZERO_WORDS = {
  Stamina = true, Armor = true, BonusArmor = true,
  Intellect = true, Spirit = true, MP5 = true, HP5 = true,
  SpellPower = true, HolyPower = true, SpellDamage = true, Healing = true,
  Dodge = true, Parry = true, Block = true, BlockChance = true, Defense = true,
  RangedAttackPower = true,
  FirePower = true, FrostPower = true, ShadowPower = true,
  NaturePower = true, ArcanePower = true, WandDps = true,
  Herbalism = true, Mining = true, Skinning = true, Fishing = true,
  Cooking = true, FirstAid = true, Enchanting = true, Alchemy = true,
  Blacksmithing = true, Leatherworking = true, Tailoring = true,
  Engineering = true,
  HolyResistance = true, FireResistance = true, NatureResistance = true,
  FrostResistance = true, ShadowResistance = true, ArcaneResistance = true,
}
local BEAR_ZERO_ORDER = {
  "Stamina", "Armor", "BonusArmor",
  "Intellect", "Spirit", "MP5", "HP5",
  "SpellPower", "HolyPower", "SpellDamage", "Healing",
  "Dodge", "Parry", "Block", "BlockChance", "Defense",
  "RangedAttackPower",
  "FirePower", "FrostPower", "ShadowPower", "NaturePower", "ArcanePower",
  "WandDps",
  "Herbalism", "Mining", "Skinning", "Fishing", "Cooking", "FirstAid",
  "Enchanting", "Alchemy", "Blacksmithing", "Leatherworking", "Tailoring",
  "Engineering",
  "HolyResistance", "FireResistance", "NatureResistance", "FrostResistance",
  "ShadowResistance", "ArcaneResistance",
}

local BEAR_REFUSED_WORDS = {
  WeaponDps = true, WeaponSpeed = true, WeaponSkill = true,
  ExpertiseRating = true, Haste = true, SpellPenetration = true,
}
local BEAR_REFUSED_ORDER = {
  "WeaponDps", "WeaponSpeed", "WeaponSkill",
  "ExpertiseRating", "Haste", "SpellPenetration",
}

T.BEAR_PRICED_ORDER = BEAR_PRICED_ORDER
T.BEAR_ZERO_ORDER = BEAR_ZERO_ORDER
T.BEAR_REFUSED_ORDER = BEAR_REFUSED_ORDER

local function bearWordClass(word, mode)
  if type(word) ~= "string" then return nil end
  if BEAR_PRICED_WORDS[word] then return "priced" end
  if type(mode) == "table" and mode.modeledWeapon == true then
    if word == "WeaponDps" then return "priced" end
    if word == "WeaponSpeed" then return "zero" end -- fixed 2.5 s form speed
  end
  if BEAR_ZERO_WORDS[word] then return "zero" end
  if BEAR_REFUSED_WORDS[word] then return "refused" end
  return "refused" -- unknown word: fail closed, never a silent zero
end

-- The bear delta (design §5.1): dAP = 2*dStr + dAttackPower + dFeralAttackPower;
-- Agility adds no AP for a bear (the 1 AP/Agi conversion is Cat Form only).
local function bearDelta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

local function buildBearDelta(cand, eq, mode)
  local mw = type(mode) == "table" and mode.modeledWeapon == true
  local dStr = bearDelta(cand, eq, "Strength")
  return {
    dStr = dStr,
    dAgi = bearDelta(cand, eq, "Agility"),
    dAP = 2 * dStr + bearDelta(cand, eq, "AttackPower") + bearDelta(cand, eq, "FeralAttackPower"),
    dHitRating = bearDelta(cand, eq, "Hit"),
    dCritRating = bearDelta(cand, eq, "Crit"),
    dExp = bearDelta(cand, eq, "Expertise"),
    dWeaponDps = mw and bearDelta(cand, eq, "WeaponDps") or 0,
  }
end
local ZERO_BEAR_DELTA = {
  dStr = 0, dAgi = 0, dAP = 0, dHitRating = 0, dCritRating = 0, dExp = 0,
  dWeaponDps = 0,
}

local function checkBearPair(cand, eq, top, spec, mode)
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
          local cls = bearWordClass(word, mode)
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

-- Design §7 item 18: Demoralizing Roar's true client rank ladder — the five
-- ranks' threat effect 8/16/26/34/42 plus 0.8 per level, at the highest rank
-- learned by the bracket's top level (rank learn levels 10/20/32/42/52).
local BEAR_ROAR_LADDER = {
  { learn = 10, flat = 8 },
  { learn = 20, flat = 16 },
  { learn = 32, flat = 26 },
  { learn = 42, flat = 34 },
  { learn = 52, flat = 42 },
}
local function bearRoarLadder(top)
  local best = BEAR_ROAR_LADDER[1].flat
  for _, r in ipairs(BEAR_ROAR_LADDER) do
    if top >= r.learn then best = r.flat end
  end
  return best + 0.8 * top
end

-- ── Bear core calculator (design §5.1) ───────────────────────────────────────
-- Threat = SUM_a rate_a x hitAvoid_a x [ mult_a x dmg_a x crit_a + flat_a ] x form
-- dmg_a  = base_a + kAP_a x AP + weaponM_a x swing
-- swing  = (weaponDps + AP / 14) x 2.5
-- The form multiplier applies to ALL threat (damage and flat); flat threat is
-- NOT crit-multiplied and an ability's own multiplier is on damage only.
local function computeBearThreat(snap, sheet, ctx, d, p)
  p = p or {}
  d = d or ZERO_BEAR_DELTA
  local tal = (snap and snap.tal) or sheet.talentProfile or {}
  local top = sheet.top
  local formSpeed = sheet.formSpeed or T.BEAR_FORM_SPEED
  if not num(formSpeed) or formSpeed <= 0 then return nil end

  local form = p.formMult or sheet.formMult or T.BEAR_FORM_MULT
  local critMult = p.critMult or sheet.critMult or T.BEAR_CRIT_MULT
  if critMult < 1 then critMult = 1 end
  -- Agi->crit: a TruthLayer-measured melee slope (snap.agiCritSlope, resolved
  -- in resolveBearTotals from totals.truth) replaces the declared level-scaled
  -- law; uncalibrated, this is byte-identical to the law before.
  local agiPerCrit
  if snap ~= nil and num(snap.agiCritSlope) and snap.agiCritSlope > 0 then
    agiPerCrit = 1 / snap.agiCritSlope
  else
    agiPerCrit = sheet.agiPerCrit or T.BEAR_AGI_PER_CRIT60
  end
  if p.agiCritScale then agiPerCrit = agiPerCrit / p.agiCritScale end
  if not num(agiPerCrit) or agiPerCrit <= 0 then agiPerCrit = 1 end

  local ap = (snap.attackPower or (2 * (snap.strength or 0))) + (d.dAP or 0)
  if ap < 0 then ap = 0 end
  local wdps = (snap.weaponDps or sheet.reference.weaponDps or 0) + (d.dWeaponDps or 0)
  if not num(wdps) or wdps <= 0 then return nil end
  local mainDPS = wdps + (ap / 14) * (p.apWeight or 1.0)
  local swing = mainDPS * formSpeed * (p.weaponScale or 1.0)

  local crit = (snap.crit or 0) + ((d.dCritRating or 0) / T.CRIT_RATING_PER_PCT)
    + ((d.dAgi or 0) / agiPerCrit)
  if crit < 0 then crit = 0 elseif crit > 100 then crit = 100 end

  local hit = (snap.hit or 0) + ((d.dHitRating or 0) / T.HIT_RATING_PER_PCT)
    + (p.hitExtra or 0)
  if hit < 0 then hit = 0 end

  local exp = effectiveExpertise((snap.expertise or 0) + (d.dExp or 0))

  local avoidScale = p.avoidScale or 1
  local miss = ctx.miss + (p.missExtra or 0) - hit
  if miss < 0 then miss = 0 end
  -- Expertise (the percent word) comes off target dodge AND parry; the
  -- "dodge only" reading is the band perturbation expOnParry = false.
  local dodge = ctx.dodge * avoidScale - exp
  if dodge < 0 then dodge = 0 end
  local parry = ctx.parry * avoidScale - ((p.expOnParry == false) and 0 or exp)
  if parry < 0 then parry = 0 end
  local block = ctx.block * avoidScale
  if block < 0 then block = 0 end
  local glance = ctx.glancing * (p.glanceScale or 1)

  local land = 1 - (miss + dodge + parry + block) / 100
  local special = land < 0 and 0 or land
  local whiteRaw = land - glance * ctx.glancePenalty / 100
  local white = whiteRaw < 0 and 0 or whiteRaw
  local whiteCritCap = 100 - miss - dodge - parry - block - glance
  if whiteCritCap < 0 then whiteCritCap = 0 end
  local whiteCrit = crit < whiteCritCap and crit or whiteCritCap

  local shared = T.CONTEXTS[ctx.key]
  local spellCap = (shared and shared.hitCaps and shared.hitCaps.spell) or 0
  if ctx.key == "dungeon" and p.spellDungeonCap then spellCap = p.spellDungeonCap end
  local spellMiss = spellCap - hit
  if spellMiss < 0 then spellMiss = 0 elseif spellMiss > 100 then spellMiss = 100 end
  local spellHit = (100 - spellMiss) / 100

  local maulRate = sheet.maulRate or math.min(T.BEAR_MAUL_RATE_CAP, 1 / formSpeed)
  -- White swings and Maul move together (design §7 item 6): a Maul rate
  -- perturbation also shrinks the swing pool Maul consumes.
  if p.rateScale ~= nil and p.rateScale.maul ~= nil then
    maulRate = maulRate * p.rateScale.maul
  end
  local lacerateUp = (tal.lacerate or 0) > 0 and top >= 25
  local savageFury = tal.savageFury or 0
  local feralInstinct = tal.feralInstinct or 0
  local rendAndTear = tal.rendAndTear or 0
  local naturalist = tal.naturalist or 0
  local genesis = tal.genesis or 0

  local total, terms = 0, {}
  local totalW, totalO = 0, 0
  local splitActive = (collectParts == true) or (otherScale ~= nil and otherScale < 1.0)
  for _, a in ipairs(sheet.abilities) do
    if top >= (a.unlockTop or 1)
      and (a.talent == nil or (tal[a.talent] or 0) > 0) then
      local id = a.id
      local rate
      if a.rateKind == "white" then
        rate = 1 / formSpeed - maulRate
        if p.rateScale ~= nil and p.rateScale[id] ~= nil then
          rate = rate * p.rateScale[id]
        end
      elseif a.rateKind == "maul" then
        rate = maulRate
      else
        rate = a.rate or 0
        if p.rateScale ~= nil and p.rateScale[id] ~= nil then
          rate = rate * p.rateScale[id]
        end
      end

      local base = a.base or 0
      if p.baseScale ~= nil and p.baseScale[id] ~= nil then
        base = base * p.baseScale[id]
      end
      local flat = a.flat or 0
      if p.flatScale ~= nil and p.flatScale[id] ~= nil then
        flat = flat * p.flatScale[id]
      end
      if id == "faerie_fire" and p.ffFlat2Level then flat = 2 * top end
      if id == "demoralizing_roar" and p.roarRankLadder then flat = bearRoarLadder(top) end
      local kAP = a.kAP or 0
      if p.kAPScale ~= nil and p.kAPScale[id] ~= nil then
        kAP = kAP * p.kAPScale[id]
      end
      local wm = a.weaponM or 0
      if p.weaponMScale ~= nil and p.weaponMScale[id] ~= nil then
        wm = wm * p.weaponMScale[id]
      end

      local dmg = base + kAP * ap + wm * swing
      if a.savageFury then dmg = dmg * (1 + 0.05 * savageFury) end
      if a.feralInstinct then dmg = dmg * (1 + 0.10 * feralInstinct) end
      if a.rendAndTear and lacerateUp then dmg = dmg * (1 + 0.03 * rendAndTear) end
      if (base > 0 or kAP > 0 or wm > 0) and naturalist > 0 then
        dmg = dmg * (1 + 0.02 * naturalist)
      end
      if (id == "lacerate_bleed" or a.periodic == true) and genesis > 0 then
        dmg = dmg * (1 + 0.02 * genesis)
      end

      local mult = a.mult or 1.0
      if p.multScale ~= nil and p.multScale[id] ~= nil then
        mult = mult * p.multScale[id]
      end

      local canCrit = a.crit
      if id == "lacerate_bleed" and p.bleedCritOff == false then canCrit = true end
      local critF = 1.0
      if canCrit then
        local cpct = (a.rateKind == "white") and whiteCrit or crit
        critF = 1 + (cpct / 100) * (critMult - 1.0)
      end

      local factor = 1.0
      if a.hitType == "spell" then
        factor = spellHit
      elseif a.hitType == "melee" then
        factor = (a.rateKind == "white") and white or special
      end

      local contrib = rate * factor * (mult * dmg * critF + flat) * form
      if not num(contrib) or contrib < 0 then contrib = 0 end
      total = total + contrib
      terms[id] = contrib
    end
  end
  if not num(total) or total <= 0 then return nil end
  return total, terms
end

-- ── Bear band: perturb the declared sheet (design §7) ──────────────────────
T.BEAR_PERTURB = {
  coeff = 0.25,     -- kAP / weapon / multiplier coefficients +-25%
  base = 0.15,      -- every rank base +-15%
  flat = 0.15,      -- every declared flat +-15%
  critMult = 0.20,  -- critMult +-0.2
  uptime = 0.25,    -- every rotation rate +-25%
  avoid = 0.25,     -- target avoidance table +-25%
  glance = 0.25,    -- glancing penalty +-25%
  form = 0.15,      -- bear form threat multiplier 2.15 +-15%
  agiCrit = 0.30,   -- sub-60 Agi->crit level scaling +-30%
  agiCritMeasured = 0.02, -- +/-2% residual measurement floor when agiCritSlope is TruthLayer-calibrated
  apConv = 0.10,    -- 14 AP = 1 DPS +-10%
}

local function buildBearPerturbations(sheet, ctx, snap)
  local P = T.BEAR_PERTURB
  local out = {}
  local function add(name, p) out[#out + 1] = { name = name, p = p } end
  local top = sheet.top
  local hasLacerate, hasPrimal = false, false
  for _, a in ipairs(sheet.abilities) do
    if a.id == "lacerate_hit" then hasLacerate = true end
    if a.id == "primal_bite" then hasPrimal = true end
  end
  for _, a in ipairs(sheet.abilities) do
    local id = a.id
    if (a.flat or 0) > 0 then
      add("flat threat " .. id .. " +15%", { flatScale = { [id] = 1 + P.flat } })
      add("flat threat " .. id .. " -15%", { flatScale = { [id] = 1 - P.flat } })
    end
    if (a.base or 0) > 0 then
      add("damage " .. id .. " +15%", { baseScale = { [id] = 1 + P.base } })
      add("damage " .. id .. " -15%", { baseScale = { [id] = 1 - P.base } })
    end
    if (a.kAP or 0) > 0 then
      add("AP damage coefficient " .. id .. " +25%", { kAPScale = { [id] = 1 + P.coeff } })
      add("AP damage coefficient " .. id .. " -25%", { kAPScale = { [id] = 1 - P.coeff } })
    end
    if (a.weaponM or 0) > 0 then
      add("weapon term " .. id .. " +25%", { weaponMScale = { [id] = 1 + P.coeff } })
      add("weapon term " .. id .. " -25%", { weaponMScale = { [id] = 1 - P.coeff } })
    end
    if (a.mult or 1.0) ~= 1.0 then
      add("threat multiplier " .. id .. " +25%", { multScale = { [id] = 1 + P.coeff } })
      add("threat multiplier " .. id .. " -25%", { multScale = { [id] = 1 - P.coeff } })
    end
    -- A lacerate hit and its bleed share one cast (one rate, 1/3 s^-1): one
    -- pair of rate items moves both. Swipe is rate 0 (AoE only).
    if (a.rateKind == "white" or a.rateKind == "maul" or (a.rate or 0) > 0)
      and not a.laceratePair then
      if a.rateKind == "white" then
        -- "white and Maul move together" (design §7 item 6).
        add("rotation rate white +25%", { rateScale = { white = 1 + P.uptime, maul = 1 + P.uptime } })
        add("rotation rate white -25%", { rateScale = { white = 1 - P.uptime, maul = 1 - P.uptime } })
      else
        add("rotation rate " .. id .. " +25%", { rateScale = { [id] = 1 + P.uptime } })
        add("rotation rate " .. id .. " -25%", { rateScale = { [id] = 1 - P.uptime } })
      end
    end
  end
  if hasLacerate then
    add("rotation rate lacerate +25%",
      { rateScale = { lacerate_hit = 1 + P.uptime, lacerate_bleed = 1 + P.uptime } })
    add("rotation rate lacerate -25%",
      { rateScale = { lacerate_hit = 1 - P.uptime, lacerate_bleed = 1 - P.uptime } })
  end
  add("AP->DPS conversion +10% (14 AP = 1 DPS)", { apWeight = 1 + P.apConv })
  add("AP->DPS conversion -10% (14 AP = 1 DPS)", { apWeight = 1 - P.apConv })
  add("crit multiplier +0.2", { critMult = (sheet.critMult or T.BEAR_CRIT_MULT) + P.critMult })
  add("crit multiplier -0.2", { critMult = (sheet.critMult or T.BEAR_CRIT_MULT) - P.critMult })
  add("bear form threat multiplier +15%",
    { formMult = (sheet.formMult or T.BEAR_FORM_MULT) * (1 + P.form) })
  add("bear form threat multiplier -15%",
    { formMult = (sheet.formMult or T.BEAR_FORM_MULT) * (1 - P.form) })
  add("bear form threat multiplier 1.50 (Oct 8 value)", { formMult = T.BEAR_FORM_ALTERNATIVES[1] })
  add("bear form threat multiplier 1.30 (Classic value)", { formMult = T.BEAR_FORM_ALTERNATIVES[2] })
  add("target avoidance +25%", { avoidScale = 1 + P.avoid })
  add("target avoidance -25%", { avoidScale = 1 - P.avoid })
  add("glancing penalty +25%", { glanceScale = 1 + P.glance })
  add("glancing penalty -25%", { glanceScale = 1 - P.glance })
  -- Pending-measurement alternatives (design §7 items 13-20). The static
  -- alternatives stay in every bracket's list (they produce a zero spread
  -- when their row is not unlocked); the Lacerate and Primal Bite blocks are
  -- only carried where the talent row exists.
  add("Maul threat multiplier 1.75 (pre-Dec 4)", { multScale = { maul = 1.75 / 1.2 } })
  if hasLacerate then
    add("Lacerate hit threat multiplier 3.33 (pre-Dec 4)",
      { multScale = { lacerate_hit = 3.33 / 1.5 } })
    add("Lacerate bleed threat multiplier 3.33 (pre-Dec 4)",
      { multScale = { lacerate_bleed = 3.33 / 2.3 } })
    add("Lacerate direct hit = 100% form swing (no stack share)",
      { weaponMScale = { lacerate_hit = 1.0 / 0.40 } })
    add("Lacerate direct hit = 0 weapon damage",
      { weaponMScale = { lacerate_hit = 0.0 } })
  end
  if hasPrimal then
    add("Primal Bite threat multiplier 3.0 (pre-Dec 4)",
      { multScale = { primal_bite = 3.0 / 2.1 } })
  end
  add("Faerie Fire flat = 2 x level (120 at 60)", { ffFlat2Level = true })
  add("Demoralizing Roar flat on the client rank ladder", { roarRankLadder = true })
  add("expertise reduces dodge only", { expOnParry = false })
  add("Lacerate bleed ticks can crit", { bleedCritOff = false })
  -- Design §7 item 21: the Classic +3 hit suppression (9% melee cap) is a
  -- RAID-only alternative and is absent from the leveling/dungeon lists.
  if ctx.key == "raid" then
    local extra = 9 - ctx.miss
    if extra > 0 then
      add("melee hit cap 9% (1% suppression)", { missExtra = extra })
    end
  end
  -- Design §7 item 22: the level/60 Agility->crit law away from 60.
  if type(snap) == "table" and num(snap.agiCritSlope) and snap.agiCritSlope > 0 then
    local meas = P.agiCritMeasured or 0.02
    add("Agi->crit measured residual +2%", { agiCritScale = 1 + meas })
    add("Agi->crit measured residual -2%", { agiCritScale = 1 - meas })
  elseif top < 60 then
    add("Agi->crit level scaling +30%", { agiCritScale = 1 + P.agiCrit })
    add("Agi->crit level scaling -30%", { agiCritScale = 1 - P.agiCrit })
  end
  -- Design §7 item 23: the shared paladin dungeon spell-hit segment
  -- (Faerie Fire's spell hit), dungeon only.
  if ctx.key == "dungeon" then
    add("dungeon spell-hit cap 6%", { spellDungeonCap = 6 })
  end
  return out
end

local function evaluateBearContext(snap, sheet, ctx, d, perturbList)
  local c0, cp = computeBearThreat(snap, sheet, ctx, d, nil)
  local e0, ep = computeBearThreat(snap, sheet, ctx, ZERO_BEAR_DELTA, nil)
  if c0 == nil or e0 == nil then return nil, "no_output" end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil, "no_output" end

  local band, worst, produced = 0, nil, 0
  local items = perturbList or buildBearPerturbations(sheet, ctx, snap)
  for _, item in ipairs(items) do
    local c = computeBearThreat(snap, sheet, ctx, d, item.p)
    local e = computeBearThreat(snap, sheet, ctx, ZERO_BEAR_DELTA, item.p)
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
-- Exported for the spec's band-refusal path (optional perturbation list:
-- produced == 0 -> no_band is otherwise unreachable with the declared list).
T.evaluateBearContext = evaluateBearContext

local function validBearSheet(sheet)
  if type(sheet) ~= "table" then return false end
  if sheet.kit ~= "prot_bear" then return false end
  if sheet.declared ~= true then return false end
  if type(sheet.stamp) ~= "table" or type(sheet.talentProfile) ~= "table" then return false end
  if type(sheet.abilities) ~= "table" or #sheet.abilities == 0 then return false end
  local ref = sheet.reference
  if type(ref) ~= "table" then return false end
  for _, f in ipairs({ "strength", "agility", "crit", "hit", "expertise",
    "weaponDps", "formSpeed", "agiPerCrit" }) do
    if not num(ref[f]) then return false end
  end
  return true
end

local function bearReferenceSnapshot(sheet)
  local ref = sheet.reference
  return {
    strength = ref.strength,
    agility = ref.agility,
    attackPower = ref.attackPower,
    weaponDps = ref.weaponDps,
    crit = ref.crit,
    hit = ref.hit,
    expertise = ref.expertise,
    level = sheet.top,
  }
end

-- ── Bear totals screen (design §9.3) ────────────────────────────────────────
-- No totals.tank dependency: the bear threat axis reads no block value and no
-- parry/block (a bear has neither); the form speed is the 2.5 s sheet constant.
local function resolveBearTotals(spec, totals, sheet)
  if type(totals) ~= "table" then
    return nil, "no totals: the model needs the character's own numbers", "no_totals"
  end
  if totals.secret == true then
    return nil, "totals are secret: the client would not hand them over", "secret_totals"
  end
  local ref = sheet.reference
  local ts = type(totals.threat) == "table" and totals.threat or nil
  local snap
  if ts ~= nil then
    snap = {
      attackPower = ts.attackPower,
      weaponDps = ts.weaponDps,
      crit = ts.crit,
      hit = ts.hit,
      expertise = ts.expertise,
      strength = (ts.strength ~= nil and ts.strength)
        or (type(totals.stats) == "table" and totals.stats.Strength or nil),
      agility = (ts.agility ~= nil and ts.agility)
        or (type(totals.stats) == "table" and totals.stats.Agility or nil),
      level = (ts.level ~= nil and ts.level) or totals.level,
    }
  else
    local live = T.ReadTotals(spec)
    if type(live) ~= "table" then
      return nil, "threat totals are incomplete: attack power, weapon and crit are required",
        "incomplete_totals"
    end
    local stats = type(totals.stats) == "table" and totals.stats or {}
    snap = {
      attackPower = live.attackPower,
      weaponDps = live.weaponDps,
      crit = live.crit,
      hit = live.hit,
      expertise = live.expertise,
      strength = stats.Strength,
      agility = stats.Agility,
      level = (num(totals.level) and totals.level) or live.level,
    }
  end

  -- Secret screen over every numeric pool (before any validation/default).
  for _, k in ipairs({ "attackPower", "weaponDps", "crit", "hit", "expertise",
    "strength", "agility", "agiCritSlope" }) do
    if safeIsSecret(snap[k]) then
      return nil, "totals are secret: the client would not hand them over", "secret_totals"
    end
  end
  if not attachAgiCritSlope(snap, totals) then
    return nil, "totals are secret: the client would not hand them over", "secret_totals"
  end

  if snap.strength == nil then snap.strength = ref.strength
  elseif not num(snap.strength) then
    return nil, "threat totals are incomplete: strength is not a number", "incomplete_totals"
  end
  if snap.agility == nil then snap.agility = ref.agility
  elseif not num(snap.agility) then
    return nil, "threat totals are incomplete: agility is not a number", "incomplete_totals"
  end
  -- attackPower is required in a caller-injected snapshot (design §9.3 step 2,
  -- AC6: "missing attackPower -> incomplete_totals"); the live path takes it
  -- from ReadTotals and falls back to 2 x strength only if absent there.
  if ts == nil and snap.attackPower == nil then snap.attackPower = 2 * snap.strength end
  if not num(snap.attackPower) or snap.attackPower < 0 then
    return nil, "threat totals are incomplete: attack power is not a number", "incomplete_totals"
  end
  if not num(snap.crit) or snap.crit < 0 then
    return nil, "threat totals are incomplete: crit is not a number", "incomplete_totals"
  end
  -- Weapon: an ABSENT read falls back to the declared reference weapon; a
  -- present value that is not > 0 is incomplete (never the paper-doll DPS).
  if snap.weaponDps == nil then
    snap.weaponDps = ref.weaponDps
  elseif not num(snap.weaponDps) or snap.weaponDps <= 0 then
    return nil, "threat totals are incomplete: weapon damage per second is not a number",
      "incomplete_totals"
  end
  if snap.hit == nil then
    snap.hit = 0
  elseif not num(snap.hit) then
    return nil, "threat totals are incomplete: hit is not a number", "incomplete_totals"
  end
  if snap.expertise == nil then
    snap.expertise = 0
  elseif not num(snap.expertise) then
    return nil, "threat totals are incomplete: expertise is not a number", "incomplete_totals"
  end
  if snap.level == nil then snap.level = sheet.top
  elseif not num(snap.level) then
    return nil, "threat totals are incomplete: level is not a number", "incomplete_totals"
  end
  -- C1-6: live Bear trait overrides from PlayerTraits (non-mutating).
  if type(spec) == "table" and (num(spec.predatoryStrikesRank) or num(spec.hotwRank)
    or num(spec.naturalistRank) or num(spec.genesisRank)) then
    local effTal = {}
    for k, v in pairs(sheet.talentProfile or {}) do effTal[k] = v end
    if num(spec.predatoryStrikesRank) then
      local r = math.floor(spec.predatoryStrikesRank)
      if r < 0 then r = 0 elseif r > 3 then r = 3 end
      effTal.predatoryStrikes = r
    end
    if num(spec.hotwRank) then
      local r = math.floor(spec.hotwRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      effTal.hotw = r
    end
    if num(spec.naturalistRank) then
      local r = math.floor(spec.naturalistRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      effTal.naturalist = r
    end
    if num(spec.genesisRank) then
      local r = math.floor(spec.genesisRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      effTal.genesis = r
    end
    snap.tal = effTal
  end
  return snap, nil, nil
end

-- ── Word classification (design §3) ─────────────────────────────────────────
local PRICED_WORDS = {
  SpellPower = true, HolyPower = true, SpellDamage = true,
  Intellect = true, Crit = true, Hit = true, Strength = true,
  AttackPower = true, Agility = true, BlockChance = true, Defense = true,
  Expertise = true,
}
local PRICED_ORDER = {
  "SpellPower", "SpellDamage", "HolyPower", "Intellect", "Crit",
  "Hit", "Strength", "AttackPower", "Agility", "BlockChance", "Defense",
  "Expertise",
}

local DECLARED_ZERO_WORDS = {
  Healing = true,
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
  "Healing",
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
  ExpertiseRating = true, Haste = true,
  SpellPenetration = true,
}
local REFUSED_ORDER = {
  "WeaponDps", "WeaponSpeed", "WeaponSkill",
  "ExpertiseRating", "Haste", "SpellPenetration",
}

local function classifyWord(word, top, mode)
  if PRICED_WORDS[word] then return "priced" end
  if type(mode) == "table" and mode.modeledWeapon == true
    and (word == "WeaponDps" or word == "WeaponSpeed") then
    return "priced"
  end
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
function T.wordClass(word, level, spec, mode)
  if type(word) ~= "string" then return nil end
  -- Optional third argument (design D10): a warrior or bear tank spec
  -- classifies against that kit's sheet; absent or non-tank (paladin) keeps
  -- the paladin answer. Optional fourth argument (`mode.modeledWeapon`)
  -- unlocks A7(d) Phase 1A/1B weapon words.
  local prof = resolveProfile(spec)
  if prof ~= nil and prof.kit == "prot_warrior" then
    return warriorWordClass(word, mode)
  end
  if prof ~= nil and prof.kit == "prot_bear" then
    return bearWordClass(word, mode)
  end
  local lv = num(level) and level or 60
  local sheet = T.SHEETS[T.bracketFor(lv)]
  local top = (sheet and num(sheet.top)) and sheet.top or lv
  return classifyWord(word, top, mode)
end

local function delta(cand, eq, word)
  return (num(cand[word]) and cand[word] or 0) - (num(eq[word]) and eq[word] or 0)
end

local function buildDelta(cand, eq, mode)
  local dStr = delta(cand, eq, "Strength")
  local mw = type(mode) == "table" and mode.modeledWeapon == true
  return {
    dSP_eff = delta(cand, eq, "SpellPower") + delta(cand, eq, "HolyPower")
      + delta(cand, eq, "SpellDamage"),
    dInt = delta(cand, eq, "Intellect"),
    dAgi = delta(cand, eq, "Agility"),
    dCritRating = delta(cand, eq, "Crit"),
    dHitRating = delta(cand, eq, "Hit"),
    dAP = delta(cand, eq, "AttackPower") + 2 * dStr,
    dBlockChanceRating = delta(cand, eq, "BlockChance"),
    dDefense = delta(cand, eq, "Defense"),
    -- Expertise is the parser's percentage-point word (Verdict.lua:2204-2216);
    -- ExpertiseRating is refused and never converted (card t_0acffaae).
    dExp = delta(cand, eq, "Expertise"),
    dWDN = (mode == nil or mw) and delta(cand, eq, "WeaponDps") or 0,
    dWeaponSpeed = mw and delta(cand, eq, "WeaponSpeed") or 0,
  }
end
local ZERO_DELTA = {
  dSP_eff = 0, dInt = 0, dAgi = 0, dCritRating = 0, dHitRating = 0,
  dAP = 0, dBlockChanceRating = 0, dDefense = 0, dExp = 0, dWDN = 0, dWeaponSpeed = 0,
}

local function checkPair(cand, eq, top, mode)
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
          local cls = classifyWord(word, top, mode)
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

-- ── Totals snapshot ──────────────────────────────────────────────────────────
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
    for _, k in ipairs({ "spellPower", "holyPower", "spellDamage", "bonusHealing",
      "intellect", "strength", "agility", "crit", "meleeCrit", "hit",
      "attackPower", "blockChance", "weaponDps", "weaponSpeed", "manaPool",
      "intCritSlope", "expertise" }) do
      if safeIsSecret(ts[k]) then
        return nil, "totals are secret: the client would not hand them over", "secret_totals"
      end
    end
    snap = {
      spellPower = num(ts.spellPower) and ts.spellPower or nil,
      holyPower = num(ts.holyPower) and ts.holyPower or 0,
      spellDamage = num(ts.spellDamage) and ts.spellDamage or 0,
      bonusHealing = num(ts.bonusHealing) and ts.bonusHealing or 0,
      intellect = num(ts.intellect) and ts.intellect or 0,
      strength = num(ts.strength) and ts.strength or 0,
      agility = num(ts.agility) and ts.agility or 0,
      crit = num(ts.crit) and ts.crit or nil,
      meleeCrit = num(ts.meleeCrit) and ts.meleeCrit or nil,
      hit = num(ts.hit) and ts.hit or 0,
      hitIncludesTalents = (ts.hitIncludesTalents == true),
      attackPower = num(ts.attackPower) and ts.attackPower or nil,
      blockChance = num(ts.blockChance) and ts.blockChance or nil,
      weaponDps = num(ts.weaponDps) and ts.weaponDps or nil,
      weaponSpeed = num(ts.weaponSpeed) and ts.weaponSpeed or nil,
      manaPool = num(ts.manaPool) and ts.manaPool or 0,
      intCritSlope = (num(ts.intCritSlope) and ts.intCritSlope > 0) and ts.intCritSlope or nil,
      -- Expertise baseline (percentage points); the reference character has
      -- none unless totals say so (card t_0acffaae).
      expertise = num(ts.expertise) and ts.expertise or nil,
    }
  else
    local stats = type(totals.stats) == "table" and totals.stats or {}
    local tank = type(totals.tank) == "table" and totals.tank or nil
    local rawTankSP = tank ~= nil and tank.spellPower or nil
    local rawTankHit = tank ~= nil and tank.hit or nil
    local rawTankBC = tank ~= nil and tank.blockChance or nil
    local rawSpecHit = type(spec) == "table" and spec.playerHit or nil
    local rawSpecHitPct = type(spec) == "table" and spec.playerHitPercent or nil
    if safeIsSecret(rawTankSP) or safeIsSecret(rawTankHit) or safeIsSecret(rawTankBC)
      or safeIsSecret(totals.bonusDamage) or safeIsSecret(totals.spellPower)
      or safeIsSecret(totals.holyPower) or safeIsSecret(totals.spellDamage)
      or safeIsSecret(totals.bonusHealing) or safeIsSecret(totals.crit)
      or safeIsSecret(totals.meleeCrit) or safeIsSecret(totals.spellHit)
      or safeIsSecret(totals.hit) or safeIsSecret(rawSpecHit)
      or safeIsSecret(rawSpecHitPct) or safeIsSecret(totals.attackPower)
      or safeIsSecret(totals.blockChance) or safeIsSecret(totals.pool)
      or safeIsSecret(stats.Intellect) or safeIsSecret(totals.intellect)
      or safeIsSecret(stats.Strength) or safeIsSecret(totals.strength)
      or safeIsSecret(stats.Agility) or safeIsSecret(totals.agility) then
      return nil, "totals are secret: the client would not hand them over", "secret_totals"
    end
    local sp = (num(rawTankSP) and rawTankSP)
      or (num(totals.bonusDamage) and totals.bonusDamage)
      or (num(totals.spellPower) and totals.spellPower)
      or nil
    local crit = num(totals.crit) and totals.crit or nil
    if sp == nil or crit == nil then
      return nil, "threat totals are incomplete: spell power and crit are required", "incomplete_totals"
    end
    local meleeCrit = num(totals.meleeCrit) and totals.meleeCrit or nil

    local hit, hitIncludesTalents
    if num(totals.spellHit) then
      hit = totals.spellHit
      hitIncludesTalents = (totals.hitIncludesTalents == true)
    elseif num(totals.hit) then
      hit = totals.hit
      hitIncludesTalents = (totals.hitIncludesTalents == true)
    elseif num(rawSpecHit) then
      hit = rawSpecHit
      hitIncludesTalents = (totals.hitIncludesTalents == true)
    elseif num(rawSpecHitPct) then
      hit = rawSpecHitPct
      hitIncludesTalents = true
    elseif num(rawTankHit) then
      hit = rawTankHit
      hitIncludesTalents = true
    else
      local V = rawget(_G, "Verdict")
      if not inCombat() and type(V) == "table" and type(V.playerHitPercent) == "function" then
        local okH, h = pcall(V.playerHitPercent, "melee")
        if okH then
          if safeIsSecret(h) then
            return nil, "totals are secret: the client would not hand them over", "secret_totals"
          elseif num(h) then
            hit = h
            hitIncludesTalents = true
          end
        end
      end
    end
    if hit == nil then
      hit = 0
      hitIncludesTalents = false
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
      meleeCrit = meleeCrit,
      hit = hit,
      hitIncludesTalents = hitIncludesTalents,
      attackPower = num(totals.attackPower) and totals.attackPower or nil,
      blockChance = num(totals.blockChance) and totals.blockChance
        or (num(rawTankBC) and rawTankBC or nil),
      weaponDps = nil,
      weaponSpeed = nil,
      manaPool = num(totals.pool) and totals.pool or 0,
      expertise = num(totals.expertise) and totals.expertise or nil,
    }
    local live = T.ReadTotals(spec)
    if type(live) == "table" then
      snap.weaponDps = live.weaponDps
      snap.weaponSpeed = live.weaponSpeed
      snap.attackPower = snap.attackPower or live.attackPower
      snap.meleeCrit = snap.meleeCrit or live.crit
      snap.expertise = snap.expertise or live.expertise
    end
  end

  local rawTruthIntCrit = type(totals.truth) == "table" and totals.truth.intCritSlope or nil
  if safeIsSecret(rawTruthIntCrit) or safeIsSecret(totals.intCritSlope) then
    return nil, "totals are secret: the client would not hand them over", "secret_totals"
  end
  if not (num(snap.intCritSlope) and snap.intCritSlope > 0) then
    if num(rawTruthIntCrit) and rawTruthIntCrit > 0 then
      snap.intCritSlope = rawTruthIntCrit
    elseif num(totals.intCritSlope) and totals.intCritSlope > 0 then
      snap.intCritSlope = totals.intCritSlope
    else
      snap.intCritSlope = nil
    end
  end

  -- Secret screen over every numeric pool (a secret value must never be used
  -- in arithmetic — and must never be cached).
  for _, k in ipairs({ "spellPower", "holyPower", "spellDamage", "bonusHealing",
    "intellect", "strength", "agility", "crit", "meleeCrit", "hit", "attackPower",
    "blockChance", "weaponDps", "weaponSpeed", "manaPool", "intCritSlope",
    "agiCritSlope", "expertise" }) do
    if safeIsSecret(snap[k]) then
      return nil, "totals are secret: the client would not hand them over", "secret_totals"
    end
  end
  if not attachAgiCritSlope(snap, totals) then
    return nil, "totals are secret: the client would not hand them over", "secret_totals"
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
  if snap.expertise == nil or not num(snap.expertise) then snap.expertise = 0 end
  -- C1-9: live Paladin trait overrides from PlayerTraits (non-mutating).
  if type(spec) == "table" then
    local hasTalOverride = num(spec.paladinPrecisionRank) or num(spec.ironCreedRank)
      or num(spec.reckoningRank) or num(spec.shieldswornRank)
    if hasTalOverride then
      local effTal = {}
      for k, v in pairs(sheet.talentProfile or {}) do effTal[k] = v end
      if num(spec.paladinPrecisionRank) then
        local r = math.floor(spec.paladinPrecisionRank)
        if r < 0 then r = 0 elseif r > 3 then r = 3 end
        effTal.precision = r
      end
      if num(spec.ironCreedRank) then
        local r = math.floor(spec.ironCreedRank)
        if r < 0 then r = 0 elseif r > 5 then r = 5 end
        effTal.ironCreed = r
      end
      if num(spec.reckoningRank) then
        local r = math.floor(spec.reckoningRank)
        if r < 0 then r = 0 elseif r > 5 then r = 5 end
        effTal.reckoning = r
      end
      if num(spec.shieldswornRank) then
        local r = math.floor(spec.shieldswornRank)
        if r < 0 then r = 0 elseif r > 1 then r = 1 end
        effTal.shieldsworn = (r >= 1)
      end
      snap.tal = effTal
    end
    if num(spec.cotlRank) then
      local r = math.floor(spec.cotlRank)
      if r < 0 then r = 0 elseif r > 5 then r = 5 end
      snap.cotlRank = r
    end
  end
  return snap, nil, nil
end

-- ── Core relative-TPS calculator (design §4.3) ─────────────────────────────
local function computeThreat(snap, sheet, ctx, d, p)
  p = p or {}
  local tal = (snap and snap.tal) or sheet.talentProfile
  local top = sheet.top
  local weaponSpeed = (snap.weaponSpeed or sheet.reference.weaponSpeed) + (d.dWeaponSpeed or 0)
  if not num(weaponSpeed) or weaponSpeed <= 0 then return nil end

  -- Agi->crit: a TruthLayer-measured melee slope (snap.agiCritSlope, resolved
  -- in resolveThreatTotals from totals.truth) replaces the declared
  -- T.AGI_PER_CRIT constant (unscaled today); uncalibrated, this is
  -- byte-identical to the constant before.
  local agiPerCrit = sheet.agiPerCrit or T.AGI_PER_CRIT
  if snap ~= nil and num(snap.agiCritSlope) and snap.agiCritSlope > 0 then
    agiPerCrit = 1 / snap.agiCritSlope
  elseif agiPerCrit < 1 then
    agiPerCrit = 1
  end

  -- §7.3 (owner 2026-12-15) + T-03 (Dec 19): GetSpellCritChance() and
  -- GetCritChance() are already all-in; baseline Int/Agi are NOT added on top
  -- of snap.crit / snap.meleeCrit (only gear deltas dInt / dAgi enter).
  local dCritPct = (d.dCritRating or 0) / T.CRIT_RATING_PER_PCT
  local dIntCrit
  if num(snap.intCritSlope) and snap.intCritSlope > 0 then
    dIntCrit = (d.dInt or 0) * snap.intCritSlope * (p.intCritScale or 1)
  else
    local intPerCrit = (sheet.intPerCrit60 or T.INT_PER_CRIT60) * (top / 60)
      * (p.intCritScale or 1)
    if intPerCrit < 1 then intPerCrit = 1 end
    dIntCrit = (d.dInt or 0) / intPerCrit
  end
  local dAgiCrit = ((d.dAgi or 0) / agiPerCrit) * (p.agiCritScale or 1)
  local function clampPct(v)
    if v < 0 then return 0 elseif v > 100 then return 100 end
    return v
  end
  local baseMeleeCrit = num(snap.meleeCrit) and snap.meleeCrit or (snap.crit or 0)
  local meleeCritPct = clampPct(baseMeleeCrit + dCritPct + dAgiCrit)
  local spellCritPct = clampPct((snap.crit or 0) + dCritPct + dIntCrit)
  local critMult = p.critMult or sheet.critMult or T.CRIT_MULT
  if critMult < 1 then critMult = 1 end

  local hitPct = (snap.hit or 0)
    + (snap.hitIncludesTalents and 0 or ((tal.precision or 0) * 1.0))
    + ((d.dHitRating or 0) / T.HIT_RATING_PER_PCT)
  if hitPct < 0 then hitPct = 0 end

  local spellCap = ctx.hitCaps.spell
  if ctx.key == "dungeon" and p.spellDungeonCap then spellCap = p.spellDungeonCap end

  -- Expertise (the percent word, card t_0acffaae) and the target-avoidance
  -- channel. The target dodge/parry table is the warrior/bear kits' declared
  -- one (T.WARRIOR_CONTEXTS — ONE definition per context; leveling 5/5,
  -- dungeon 5.5/11 declared placeholder pending a threat-meter sitting,
  -- raid 6.5/14 verified against three dated Wowhead class pages). The
  -- paladin's melee hit roll was miss-only before this channel.
  -- dExp / expertise are in PERCENTAGE POINTS and come off target dodge AND
  -- parry on the melee-tagged terms; the dodge-only reading is the band
  -- perturbation expOnParry = false. Past the soft cap (T.EXPERTISE_SOFT_CAP
  -- = 6.5 pp, dossier C-17) every point counts half; both channels clamp at
  -- the target bases (never below 0). No weight term is added for parry haste
  -- (fewer boss parries -> fewer hasted swings): real on this client, tiny,
  -- unmodelled — disclosed, not weighted.
  local expEff = effectiveExpertise((snap.expertise or 0) + (d.dExp or 0))
  local avoidCtx = T.WARRIOR_CONTEXTS[ctx.key]
  local avoidScale = (p.avoidOff == true) and 0 or (p.avoidScale or 1)
  local dodgePct = (avoidCtx and avoidCtx.dodge or 0) * avoidScale - expEff
  if dodgePct < 0 then dodgePct = 0 end
  local parryPct = (avoidCtx and avoidCtx.parry or 0) * avoidScale
    - ((p.expOnParry == false) and 0 or expEff)
  if parryPct < 0 then parryPct = 0 end
  local meleeAvoid = dodgePct + parryPct

  local cotlRank = (snap and num(snap.cotlRank)) and snap.cotlRank or 0
  local dCotlSP = (cotlRank > 0) and ((d.dInt or 0) * (0.12 * cotlRank)) or 0
  local spEff = (snap.spellPower or 0) + (snap.holyPower or 0)
    + (snap.spellDamage or 0)
    + (d.dSP_eff or 0) + dCotlSP
  if spEff < 0 then spEff = 0 end

  local ap = (snap.attackPower or (2 * (snap.strength or 0))) + (d.dAP or 0)
  if ap < 0 then ap = 0 end
  local wdn = (snap.weaponDps or sheet.reference.weaponDps or 0) + (d.dWDN or 0)
  if not num(wdn) or wdn <= 0 then return nil end
  local mainDPS = wdn + ap / 14
  local weaponDamage = mainDPS * weaponSpeed
  local normWeaponDamage = wdn * weaponSpeed + (ap / 14) * T.PALADIN_1H_NORM_SPEED

  local hasShield = (d.ohIsShield ~= false)
  local incoming = (ctx.incomingSwingsPerSec or 1.0) * (p.incomingScale or 1.0)
  local hsCharges = p.hsCharges or T.HS_CHARGES
  local hsStrikeRate = tal.shieldsworn and (1 / 6) or (1 / 12)
  local blockEvents, reckonEvents = 0, 0
  if hasShield then
    local baseBC
    if d.baseOhIsShield == false and (not num(snap.blockChance) or snap.blockChance <= 0) then
      baseBC = sheet.reference.blockChance or 5
    else
      baseBC = snap.blockChance or sheet.reference.blockChance or 0
    end
    local bcPct = baseBC
      + ((d.dBlockChanceRating or 0) / T.BLOCK_RATING_PER_PCT)
      + ((d.dDefense or 0) * T.DEFENSE_BLOCK_PCT)
    if bcPct < 0 then bcPct = 0 elseif bcPct > 100 then bcPct = 100 end
    if tal.holyShield then
      blockEvents = (bcPct / 100) * incoming
      local cap = hsCharges / T.HS_DURATION
      if blockEvents > cap then blockEvents = cap end
      if tal.shieldsworn then
        blockEvents = blockEvents + (1 / 6)
      end
    end
    reckonEvents = (bcPct / 100) * incoming * 0.08 * (tal.reckoning or 0)
  end

  local total, terms = 0, {}
  local totalW, totalO = 0, 0
  local splitActive = (collectParts == true) or (otherScale ~= nil and otherScale < 1.0)
  for _, a in ipairs(sheet.abilities) do
    local rate
    if a.id == "holy_strike_weapon" or a.id == "holy_strike_holy" then
      rate = hsStrikeRate
    elseif a.rateKind == "swing" then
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
      -- A melee attack rolls the melee table: miss + target dodge + target
      -- parry (the Expertise channel above). Ranged / spell terms keep the
      -- miss-only roll.
      local avoidPct = 0
      if hitType == "melee" then avoidPct = meleeAvoid end
      hitFactor = (100 - miss - avoidPct) / 100
      if hitFactor < 0 then hitFactor = 0 end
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
    elseif a.weaponKind == "hs" then
      weaponTerm = (a.weaponM or 0.43) * normWeaponDamage
    end

    -- B3-08: Righteous Fury 1.80x applies to all threat (incl. white/reckoning).
    -- improvedRighteousFuryThreatBonus stays 0 (flagged D-1).
    local rf = 1.0
    if tal.righteousFury then rf = sheet.righteousFuryMult or T.RF_MULT end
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
local function buildPerturbations(sheet, ctx, snap)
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
  if type(snap) == "table" and num(snap.intCritSlope) and snap.intCritSlope > 0 then
    local meas = P.intCritMeasured or 0.02
    add("Int->crit measured residual +2%", { intCritScale = 1 + meas })
    add("Int->crit measured residual -2%", { intCritScale = 1 - meas })
  elseif sheet.top < 60 then
    add("Int->crit level scaling +30%", { intCritScale = 1 + P.intCrit })
    add("Int->crit level scaling -30%", { intCritScale = 1 - P.intCrit })
  end
  -- Agi->crit: when the melee slope is TruthLayer-measured its +/-2% residual
  -- floor replaces the declared T.AGI_PER_CRIT constant; uncalibrated the
  -- paladin sheet carries no Agi->crit leg and gains none here.
  if type(snap) == "table" and num(snap.agiCritSlope) and snap.agiCritSlope > 0 then
    local meas = P.agiCritMeasured or 0.02
    add("Agi->crit measured residual +2%", { agiCritScale = 1 + meas })
    add("Agi->crit measured residual -2%", { agiCritScale = 1 - meas })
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
  -- Expertise / target-avoidance legs (card t_0acffaae, mirroring the
  -- warrior/bear band): the shared declared target dodge/parry table +-25%,
  -- the dodge-only reading (Exp. on dodge, not parry), and the melee-tagged
  -- share of the rotation +-25% (which of the paladin's terms actually ride
  -- the melee attack table). The table itself is T.WARRIOR_CONTEXTS — ONE
  -- definition; dungeon parry 11 is a declared placeholder (unverified).
  add("target avoidance +25%", { avoidScale = 1 + P.avoid })
  add("target avoidance -25%", { avoidScale = 1 - P.avoid })
  -- The paladin kit had NO target avoidance before this card: the whole
  -- channel is a declared addition (and the dungeon 5.5/11 row is a declared
  -- placeholder, a fourth-domain sim prints 6/6). Carrying the pre-card
  -- miss-only hit roll as the low end of the band keeps a lone 1% Expertise
  -- line (about +1.2% of reference TPS at 45-49 dungeon) from clearing the
  -- gain gate on its own.
  add("target avoidance off (pre-t_0acffaae miss-only hit roll)", { avoidOff = true })
  add("expertise reduces dodge only", { expOnParry = false })
  local meleeUp, meleeDown = {}, {}
  for _, a in ipairs(sheet.abilities) do
    if a.hitType == "melee" then
      meleeUp[a.id] = 1 + P.uptime
      meleeDown[a.id] = 1 - P.uptime
    end
  end
  add("melee-tagged rotation share +25%", { rateScale = meleeUp })
  add("melee-tagged rotation share -25%", { rateScale = meleeDown })
  return out
end

local function evaluateContext(snap, sheet, ctx, d)
  local c0, cp = computeThreat(snap, sheet, ctx, d, nil)
  local e0, ep = computeThreat(snap, sheet, ctx, ZERO_DELTA, nil)
  if c0 == nil or e0 == nil then return nil, "no_output" end
  local margin = (c0 - e0) / e0
  if not num(margin) then return nil, "no_output" end

  local band, worst, produced = 0, nil, 0
  for _, item in ipairs(buildPerturbations(sheet, ctx, snap)) do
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
function T.perturbationNames(bracketKey, contextKey, spec)
  local prof = resolveProfile(spec)
  if prof ~= nil and prof.kit == "prot_warrior" then
    local wsheet = T.WARRIOR_SHEETS[bracketKey]
    if not validWarriorSheet(wsheet) then return nil end
    local wctx = T.WARRIOR_CONTEXTS[contextKey or "dungeon"]
    if wctx == nil then return nil end
    local wnames = {}
    for _, item in ipairs(buildWarriorPerturbations(wsheet, wctx, nil)) do
      wnames[#wnames + 1] = item.name
    end
    return wnames
  end
  if prof ~= nil and prof.kit == "prot_bear" then
    local bsheet = T.BEAR_SHEETS[bracketKey]
    if not validBearSheet(bsheet) then return nil end
    local bctx = T.BEAR_CONTEXTS[contextKey or "dungeon"]
    if bctx == nil then return nil end
    local bnames = {}
    for _, item in ipairs(buildBearPerturbations(bsheet, bctx)) do
      bnames[#bnames + 1] = item.name
    end
    return bnames
  end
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

--- The declared reference character snapshot for a bracket (reads no client API).
function T.referenceSnapshot(sheet)
  if type(sheet) ~= "table" or type(sheet.reference) ~= "table" then return nil end
  local ref = sheet.reference
  local top = num(sheet.top) and sheet.top or 60
  local intPerCrit = (sheet.intPerCrit60 or T.INT_PER_CRIT60) * (top / 60)
  if intPerCrit < 1 then intPerCrit = 1 end
  local agiPerCrit = sheet.agiPerCrit or T.AGI_PER_CRIT
  if agiPerCrit < 1 then agiPerCrit = 1 end
  return {
    spellPower = ref.spellPower,
    holyPower = ref.holyPower or 0,
    spellDamage = ref.spellDamage or 0,
    bonusHealing = ref.bonusHealing,
    intellect = ref.intellect,
    strength = ref.strength,
    agility = ref.agility,
    crit = ref.crit + ref.intellect / intPerCrit,
    meleeCrit = ref.crit + ref.agility / agiPerCrit,
    hit = ref.hit,
    attackPower = 2 * ref.strength,
    blockChance = ref.blockChance,
    weaponDps = ref.weaponDps,
    weaponSpeed = ref.weaponSpeed,
    manaPool = 0,
  }
end

local EMPTY_STATS = {}

local THREAT_KITS = {
  prot_paladin = {
    getSheets = function() return T.SHEETS end,
    validSheet = validSheet,
    resolveTotals = resolveThreatTotals,
    getContexts = function() return T.CONTEXTS end,
    buildPerturbations = function(sheet, ctx, snap) return buildPerturbations(sheet, ctx, snap) end,
    compute = computeThreat,
    buildDelta = buildDelta,
    zeroDelta = ZERO_DELTA,
    pricedWords = PRICED_WORDS,
  },
  prot_warrior = {
    getSheets = function() return T.WARRIOR_SHEETS end,
    validSheet = validWarriorSheet,
    resolveTotals = resolveWarriorTotals,
    getContexts = function() return T.WARRIOR_CONTEXTS end,
    buildPerturbations = buildWarriorPerturbations,
    compute = computeWarriorThreat,
    buildDelta = buildWarriorDelta,
    zeroDelta = ZERO_WARRIOR_DELTA,
    pricedWords = WARRIOR_PRICED_WORDS,
  },
  prot_bear = {
    getSheets = function() return T.BEAR_SHEETS end,
    validSheet = validBearSheet,
    resolveTotals = resolveBearTotals,
    getContexts = function() return T.BEAR_CONTEXTS end,
    buildPerturbations = function(sheet, ctx, snap) return buildBearPerturbations(sheet, ctx, snap) end,
    compute = computeBearThreat,
    buildDelta = buildBearDelta,
    zeroDelta = ZERO_BEAR_DELTA,
    pricedWords = BEAR_PRICED_WORDS,
  },
}

--- Prepare a cached counterfactual tank threat scorer across all three kits
--- (`prot_paladin`, `prot_warrior`, `prot_bear`) for Best in Bags v2.
function T.prepareScorer(spec, totals, mode)
  local prof = resolveProfile(spec)
  if prof == nil then
    return nil, "spec is not a tank threat profile", "not_threat_spec"
  end
  local kit = THREAT_KITS[prof.kit]
  if kit == nil then
    return nil, "spec is not a tank threat profile", "not_threat_spec"
  end

  local level = nil
  if type(totals) == "table" and num(totals.level) then level = totals.level end
  if level == nil and type(spec) == "table" and num(spec.level) then level = spec.level end
  if level == nil then level = 60 end
  local bracket = T.bracketFor(level)
  local sheets = kit.getSheets()
  local sheet = bracket and type(sheets) == "table" and sheets[bracket] or nil
  if not kit.validSheet(sheet) then
    return nil, "threat sheet for level " .. tostring(level)
      .. " is undeclared: the model cannot produce a band", "no_band"
  end

  local snap, tWhy, tCause = kit.resolveTotals(spec, totals, sheet)
  if snap == nil then return nil, tWhy, tCause end

  local mw = type(mode) == "table" and mode.modeledWeapon == true
    and not (prof.kit == "prot_warrior" and (mode.rangedStatStick == true or mode.thrownStatStick == true))
    and (prof.kit == "prot_paladin" or prof.kit == "prot_warrior" or prof.kit == "prot_bear")
  if mw and type(mode.wornWeapon) == "table" then
    local copy = {}
    for k, v in pairs(snap) do copy[k] = v end
    if num(mode.wornWeapon.dps) and mode.wornWeapon.dps > 0 then
      copy.weaponDps = mode.wornWeapon.dps
    end
    if (prof.kit == "prot_paladin" or prof.kit == "prot_warrior")
      and num(mode.wornWeapon.speed) and mode.wornWeapon.speed > 0 then
      copy.weaponSpeed = mode.wornWeapon.speed
    end
    snap = copy
  end

  local contexts = kit.getContexts()
  local ctxKey = (type(spec) == "table" and type(spec.context) == "string"
    and contexts[spec.context]) and spec.context or "leveling"
  local ctx = contexts[ctxKey]

  local baseOhIsShield = (type(mode) ~= "table" or mode.baseOhIsShield ~= false)
  local baseZeroDelta = {}
  for k, v in pairs(kit.zeroDelta) do baseZeroDelta[k] = v end
  baseZeroDelta.ohIsShield = baseOhIsShield
  baseZeroDelta.baseOhIsShield = baseOhIsShield

  local computeFn = kit.compute
  if prof.kit == "prot_warrior" then
    local warriorOtherScale = warriorLevelingOtherScale(snap, sheet, ctx, baseZeroDelta)
    computeFn = function(sArg, shArg, cArg, dArg, pArg)
      return computeWarriorThreat(sArg, shArg, cArg, dArg, pArg, warriorOtherScale)
    end
  end

  local baseM, baseMeta = computeFn(snap, sheet, ctx, baseZeroDelta, nil)
  if baseM == nil or not num(baseM) or baseM <= 0 then
    return nil, "the threat model could not produce a positive output", "no_output"
  end

  local perturbSeed = (mw and prof.kit == "prot_warrior") and { includeSpeedPerturb = true } or nil
  local perturbEntries = {}
  local baseProduced = 0
  for i, item in ipairs(kit.buildPerturbations(sheet, ctx, snap, perturbSeed) or {}) do
    local e = computeFn(snap, sheet, ctx, baseZeroDelta, item.p)
    local validBase = (e ~= nil and num(e) and e > 0) and e or nil
    if validBase ~= nil and not item.speedOnly then baseProduced = baseProduced + 1 end
    perturbEntries[i] = { name = item.name, p = item.p, base = validBase, speedOnly = item.speedOnly == true }
  end
  if baseProduced == 0 then
    return nil, "the threat sheet cannot produce a band: refusing rather than defaulting to a fixed band",
      "no_band"
  end

  local pricedWords = {}
  for w in pairs(kit.pricedWords) do pricedWords[w] = true end
  if mw then
    pricedWords.WeaponDps = true
    if prof.kit == "prot_paladin" or prof.kit == "prot_warrior" then
      pricedWords.WeaponSpeed = true
    end
  end

  local activeMode = mw and { modeledWeapon = true } or nil
  local function deltaFromNet(netStatDelta)
    if type(netStatDelta) ~= "table" then return baseZeroDelta end
    local d = kit.buildDelta(netStatDelta, EMPTY_STATS, activeMode)
    if type(netStatDelta._weaponCfg) == "table" and netStatDelta._weaponCfg.ohIsShield ~= nil then
      d.ohIsShield = (netStatDelta._weaponCfg.ohIsShield == true)
    else
      d.ohIsShield = baseOhIsShield
    end
    d.baseOhIsShield = baseOhIsShield
    return d
  end

  local function scoreDelta(netStatDelta)
    return computeFn(snap, sheet, ctx, deltaFromNet(netStatDelta), nil)
  end

  local function evaluateDelta(netStatDelta)
    local d = deltaFromNet(netStatDelta)
    local c0, cp = computeFn(snap, sheet, ctx, d, nil)
    if c0 == nil or not num(c0) then
      return nil, "the threat model could not produce a positive output", "no_output"
    end
    local margin = (c0 - baseM) / baseM
    if not num(margin) then
      return nil, "the threat model could not produce a positive output", "no_output"
    end

    local band, bandSource, produced = 0, nil, 0
    local minMargin, minSource = margin, "nominal"
    local maxMargin, maxSource = margin, "nominal"
    local speedMoved = (d.dWeaponSpeed or 0) ~= 0
    for _, entry in ipairs(perturbEntries) do
      local e = entry.base
      if e ~= nil and (not entry.speedOnly or speedMoved) then
        local c = computeFn(snap, sheet, ctx, d, entry.p)
        if c ~= nil then
          local m = (c - e) / e
          if num(m) then
            produced = produced + 1
            local spread = math.abs(m - margin)
            if spread > band then band, bandSource = spread, entry.name end
            if m < minMargin then minMargin, minSource = m, entry.name end
            if m > maxMargin then maxMargin, maxSource = m, entry.name end
          end
        end
      end
    end
    if produced == 0 then
      return nil, "the threat sheet cannot produce a band: refusing rather than defaulting to a fixed band",
        "no_band"
    end

    return {
      context = ctxKey,
      kit = prof.kit,
      bracket = sheet.key,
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
    model = "threat",
    kit = prof.kit,
    context = ctxKey,
    bracket = sheet.key,
    level = sheet.top,
    stamp = sheet.stamp,
    baseM = baseM,
    baseMeta = baseMeta,
    pricedWords = pricedWords,
    scoreDelta = scoreDelta,
    evaluateDelta = evaluateDelta,
  }
end

--- Pure tank threat judge (shadow/gated — see the header).
--- Returns `{ model="threat", state="pos"|"neg"|"neu", margin, band, bandSource,
--- reason, driving, context, bracket, level, byContext, unit, stamp,
--- talentProfile, terms, ... }` or `nil, why, cause` when refused.
function T.judge(candStats, eqStats, spec, totals, mode)
  local prof = resolveProfile(spec)
  if prof == nil then
    return nil, "spec is not a tank threat profile", "not_threat_spec"
  end
  local mw = type(mode) == "table" and mode.modeledWeapon == true

  -- WARRIOR kit branch (design D1/D11/D12): the declared warrior sheet,
  -- its totals screen, its word classes and its band perturbations.
  if prof.kit == "prot_warrior" then
    local wlevel = nil
    if type(totals) == "table" and num(totals.level) then wlevel = totals.level end
    if wlevel == nil and type(spec) == "table" and num(spec.level) then wlevel = spec.level end
    if wlevel == nil then wlevel = 60 end
    local wbracket = T.bracketFor(wlevel)
    local wsheet = wbracket and T.WARRIOR_SHEETS[wbracket] or nil
    if not validWarriorSheet(wsheet) then
      return nil, "threat sheet for level " .. tostring(wlevel)
        .. " is undeclared: the model cannot produce a band", "no_band"
    end

    local wsnap, wtWhy, wtCause = resolveWarriorTotals(spec, totals, wsheet)
    if wsnap == nil then return nil, wtWhy, wtCause end

    local wcand = type(candStats) == "table" and candStats or {}
    local weq = type(eqStats) == "table" and eqStats or {}
    local wOk, wPriced, wCause, wWhy = checkWarriorPair(wcand, weq, wsheet.top, spec, mode)
    if not wOk then return nil, wWhy, wCause end

    local wMw = mw and mode.rangedStatStick ~= true and mode.thrownStatStick ~= true
    if wMw and ((num(weq.WeaponDps) and weq.WeaponDps > 0) or (num(weq.WeaponSpeed) and weq.WeaponSpeed > 0)) then
      local copy = {}
      for k, v in pairs(wsnap) do copy[k] = v end
      if num(weq.WeaponDps) and weq.WeaponDps > 0 then copy.weaponDps = weq.WeaponDps end
      if num(weq.WeaponSpeed) and weq.WeaponSpeed > 0 then copy.weaponSpeed = weq.WeaponSpeed end
      wsnap = copy
    end

    local wd = buildWarriorDelta(wcand, weq, mode)
    local wctxKey = (type(spec) == "table" and type(spec.context) == "string"
      and T.WARRIOR_CONTEXTS[spec.context]) and spec.context or "leveling"
    local wctx = T.WARRIOR_CONTEXTS[wctxKey]
    local wverdict, wwhy = evaluateWarriorContext(wsnap, wsheet, wctx, wd)
    if wverdict == nil then
      if wwhy == "no_band" then
        return nil, "the threat sheet cannot produce a band: refusing rather than defaulting to a fixed band",
          "no_band"
      end
      return nil, "the threat model could not produce a positive output", "no_output"
    end

    local wByContext = {}
    for _, key in ipairs(T.CONTEXT_ORDER) do
      local v = (key == wctxKey) and wverdict
        or evaluateWarriorContext(wsnap, wsheet, T.WARRIOR_CONTEXTS[key], wd)
      if v ~= nil then
        wByContext[key] = {
          context = v.context,
          margin = v.margin,
          band = v.band,
          bandSource = v.bandSource,
          state = v.state,
        }
      end
    end

    local wDriving = wPriced and drivingTerm(wsheet, wverdict.cp, wverdict.ep) or "none"
    local wReason = formatReason(wverdict, wctx, wDriving)
    return {
      model = "threat",
      kit = "prot_warrior",
      state = wverdict.state,
      margin = wverdict.margin,
      band = wverdict.band,
      bandSource = wverdict.bandSource,
      reason = wReason,
      driving = wDriving,
      context = wctxKey,
      bracket = wsheet.key,
      level = wsheet.top,
      byContext = wByContext,
      unit = T.UNIT,
      stamp = wsheet.stamp,
      talentProfile = wsheet.talentProfile,
      threatCand = wverdict.threatCand,
      threatEq = wverdict.threatEq,
      terms = wverdict.cp,
      zeroTerms = wverdict.ep,
      pricedMove = wPriced == true,
      levelingWeaponShareApplied = wverdict.levelingWeaponShareApplied,
    }
  end

  -- BEAR kit branch (design D1/D11/D12): the declared bear sheet, its totals
  -- screen (no totals.tank), its word classes and its band perturbations.
  if prof.kit == "prot_bear" then
    local blevel = nil
    if type(totals) == "table" and num(totals.level) then blevel = totals.level end
    if blevel == nil and type(spec) == "table" and num(spec.level) then blevel = spec.level end
    if blevel == nil then blevel = 60 end
    local bbracket = T.bracketFor(blevel)
    local bsheet = bbracket and T.BEAR_SHEETS[bbracket] or nil
    if not validBearSheet(bsheet) then
      return nil, "threat sheet for level " .. tostring(blevel)
        .. " is undeclared: the model cannot produce a band", "no_band"
    end

    local bsnap, btWhy, btCause = resolveBearTotals(spec, totals, bsheet)
    if bsnap == nil then return nil, btWhy, btCause end

    local bcand = type(candStats) == "table" and candStats or {}
    local beq = type(eqStats) == "table" and eqStats or {}
    local bOk, bPriced, bCause, bWhy = checkBearPair(bcand, beq, bsheet.top, spec, mode)
    if not bOk then return nil, bWhy, bCause end

    if mw and num(beq.WeaponDps) and beq.WeaponDps > 0 then
      local copy = {}
      for k, v in pairs(bsnap) do copy[k] = v end
      copy.weaponDps = beq.WeaponDps
      bsnap = copy
    end

    local bd = buildBearDelta(bcand, beq, mode)
    local bctxKey = (type(spec) == "table" and type(spec.context) == "string"
      and T.BEAR_CONTEXTS[spec.context]) and spec.context or "leveling"
    local bctx = T.BEAR_CONTEXTS[bctxKey]
    local bverdict, bwhy = evaluateBearContext(bsnap, bsheet, bctx, bd)
    if bverdict == nil then
      if bwhy == "no_band" then
        return nil, "the threat sheet cannot produce a band: refusing rather than defaulting to a fixed band",
          "no_band"
      end
      return nil, "the threat model could not produce a positive output", "no_output"
    end

    local bByContext = {}
    for _, key in ipairs(T.CONTEXT_ORDER) do
      local v = (key == bctxKey) and bverdict
        or evaluateBearContext(bsnap, bsheet, T.BEAR_CONTEXTS[key], bd)
      if v ~= nil then
        bByContext[key] = {
          context = v.context,
          margin = v.margin,
          band = v.band,
          bandSource = v.bandSource,
          state = v.state,
        }
      end
    end

    local bDriving = bPriced and drivingTerm(bsheet, bverdict.cp, bverdict.ep) or "none"
    local bReason = formatReason(bverdict, bctx, bDriving)
    return {
      model = "threat",
      kit = "prot_bear",
      state = bverdict.state,
      margin = bverdict.margin,
      band = bverdict.band,
      bandSource = bverdict.bandSource,
      reason = bReason,
      driving = bDriving,
      context = bctxKey,
      bracket = bsheet.key,
      level = bsheet.top,
      byContext = bByContext,
      unit = T.UNIT,
      stamp = bsheet.stamp,
      talentProfile = bsnap.tal or bsheet.talentProfile,
      threatCand = bverdict.threatCand,
      threatEq = bverdict.threatEq,
      terms = bverdict.cp,
      zeroTerms = bverdict.ep,
      pricedMove = bPriced == true,
    }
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
  local okPair, pricedMove, pCause, pWhy = checkPair(cand, eq, sheet.top, mode)
  if not okPair then return nil, pWhy, pCause end

  if mw and ((num(eq.WeaponDps) and eq.WeaponDps > 0) or (num(eq.WeaponSpeed) and eq.WeaponSpeed > 0)) then
    local copy = {}
    for k, v in pairs(snap) do copy[k] = v end
    if num(eq.WeaponDps) and eq.WeaponDps > 0 then copy.weaponDps = eq.WeaponDps end
    if num(eq.WeaponSpeed) and eq.WeaponSpeed > 0 then copy.weaponSpeed = eq.WeaponSpeed end
    snap = copy
  end

  local d = buildDelta(cand, eq, mode)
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
    kit = sheet.kit or "prot_paladin",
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
    talentProfile = snap.tal or sheet.talentProfile,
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
function T.weightTable(bracketKey, spec)
  local prof = resolveProfile(spec)
  if prof ~= nil and prof.kit == "prot_warrior" then
    local wsheet = T.WARRIOR_SHEETS[bracketKey]
    if not validWarriorSheet(wsheet) then
      return nil, "threat sheet for bracket " .. tostring(bracketKey)
        .. " is undeclared: the model cannot produce weights", "no_band"
    end
    local wsnap = warriorReferenceSnapshot(wsheet)
    local wout = {
      kit = "prot_warrior",
      bracket = wsheet.key,
      level = wsheet.top,
      unit = T.UNIT,
      stamp = T.WARRIOR_STAMP,
      talentProfile = wsheet.talentProfile,
      contexts = {},
      zero = {},
      refused = {},
    }
    for _, word in ipairs(WARRIOR_ZERO_ORDER) do wout.zero[word] = 0 end
    for _, word in ipairs(WARRIOR_REFUSED_ORDER) do wout.refused[word] = true end
    for _, key in ipairs(T.CONTEXT_ORDER) do
      local wctx = T.WARRIOR_CONTEXTS[key]
      local wrow = {}
      local wOtherScale = warriorLevelingOtherScale(wsnap, wsheet, wctx, ZERO_WARRIOR_DELTA)
      local we0 = computeWarriorThreat(wsnap, wsheet, wctx, ZERO_WARRIOR_DELTA, nil, wOtherScale)
      for _, word in ipairs(WARRIOR_PRICED_ORDER) do
        local wd = buildWarriorDelta({ [word] = 1 }, {})
        local wc0 = computeWarriorThreat(wsnap, wsheet, wctx, wd, nil, wOtherScale)
        if wc0 ~= nil and we0 ~= nil and we0 > 0 then
          wrow[word] = (wc0 - we0) / we0
        else
          wrow[word] = 0
        end
      end
      for word in pairs(wout.zero) do wrow[word] = 0 end
      wout.contexts[key] = wrow
    end
    return wout
  end
  if prof ~= nil and prof.kit == "prot_bear" then
    local bsheet = T.BEAR_SHEETS[bracketKey]
    if not validBearSheet(bsheet) then
      return nil, "threat sheet for bracket " .. tostring(bracketKey)
        .. " is undeclared: the model cannot produce weights", "no_band"
    end
    local bsnap = bearReferenceSnapshot(bsheet)
    local bout = {
      kit = "prot_bear",
      bracket = bsheet.key,
      level = bsheet.top,
      unit = T.UNIT,
      stamp = T.BEAR_STAMP,
      talentProfile = bsheet.talentProfile,
      contexts = {},
      zero = {},
      refused = {},
    }
    for _, word in ipairs(BEAR_ZERO_ORDER) do bout.zero[word] = 0 end
    for _, word in ipairs(BEAR_REFUSED_ORDER) do bout.refused[word] = true end
    for _, key in ipairs(T.CONTEXT_ORDER) do
      local bctx = T.BEAR_CONTEXTS[key]
      local brow = {}
      local be0 = computeBearThreat(bsnap, bsheet, bctx, ZERO_BEAR_DELTA, nil)
      for _, word in ipairs(BEAR_PRICED_ORDER) do
        local bd = buildBearDelta({ [word] = 1 }, {})
        local bc0 = computeBearThreat(bsnap, bsheet, bctx, bd, nil)
        if bc0 ~= nil and be0 ~= nil and be0 > 0 then
          brow[word] = (bc0 - be0) / be0
        else
          brow[word] = 0
        end
      end
      for word in pairs(bout.zero) do brow[word] = 0 end
      bout.contexts[key] = brow
    end
    return bout
  end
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
  if sNeg or tNeg then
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
function T.postureVerdict(posture, s, t, context, opts)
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

  local tBandCapped = false
  if type(opts) == "table" and opts.isWeaponPair == true
    and num(T.WEAPON_THREAT_BAND_CAP) and tBand > T.WEAPON_THREAT_BAND_CAP then
    tBand = T.WEAPON_THREAT_BAND_CAP
    tBandCapped = true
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

  -- Strict dominance clause (posture-respecting): fires only when one side has
  -- zero raw-stat regression (opts.candNoLoss / opts.eqNoLoss) and gains on an
  -- axis the active posture is allowed to promote (survival under Balanced /
  -- Survival-first; survival or threat under Threat-first).
  local dominance = nil
  local DOM_EPS = 1e-6
  local candNoLoss = type(opts) == "table" and opts.candNoLoss == true
  local eqNoLoss = type(opts) == "table" and opts.eqNoLoss == true
  if not upgrade and candNoLoss and sNet >= -DOM_EPS and tNet >= -DOM_EPS then
    if (pk == "survival-first" or pk == "balanced") and sNet > DOM_EPS then
      sPos = true
      upgrade = true
      dominance = "upgrade"
    elseif pk == "threat-first" and (sNet > DOM_EPS or tNet > DOM_EPS) then
      if sNet > DOM_EPS then sPos = true end
      if tNet > DOM_EPS then tPos = true end
      upgrade = true
      dominance = "upgrade"
    end
  elseif not upgrade and not sNeg and not tNeg and eqNoLoss
    and sNet <= DOM_EPS and tNet <= DOM_EPS then
    if (pk == "survival-first" or pk == "balanced") and sNet < -DOM_EPS then
      sNeg = true
      dominance = "downgrade"
    elseif pk == "threat-first" and (sNet < -DOM_EPS or tNet < -DOM_EPS) then
      if sNet < -DOM_EPS then sNeg = true end
      if tNet < -DOM_EPS then tNeg = true end
      dominance = "downgrade"
    end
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
    dominance = dominance,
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
    tBandCapped = tBandCapped or nil,
  }
end

-- Deliberately NOT registered with Verdict.models (S2 is gated; spec A9).
return T
