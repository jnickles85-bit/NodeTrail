-- touchstone_batch1_engine_fixes_spec.lua — PR 1 of the Touchstone full-audit
-- fix series: core engine and counterfactual-model bug fixes.
--
-- Pins (behaviour, never string/text pins):
--   A1. Caster: Forever spell-hit caps are 17/6/4 with NO 1% resist floor;
--       a wand's WandDps does not block a caster-stat arbitration; the live
--       reader takes Hit from Verdict.playerHitPercent("spell"); a spec's
--       playerSpellHitPercent wins over playerHit.
--   A2. Healer: combined (Healing N + SpellDamage N) and 1/3-split healing
--       lines arbitrate on an armour trade-off instead of refusing; a pure
--       SpellDamage line still refuses; Holy Paladin Illumination is 0.70.
--   A3. Physical: a Hunter prices WeaponDps (the parser puts bows/guns on
--       that word); Feral Cat prices FeralAttackPower; a dual-wield spec's
--       crit gain falls away above the white-swing crit cap; the live reader
--       takes Haste from the client instead of hardcoding 0.
--   A4. Tank prices BonusArmor; StatFocus reads the DUNGEON defense cap (435)
--       in dungeon context and the raid cap (440) everywhere else.
--
-- Run from the repo root:  lua5.1 tests/touchstone_batch1_engine_fixes_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$")
if root == nil or root == "" then root = "." end

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

_G.UnitLevel = function() return 60 end
assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = {}
for _, m in ipairs({ "Physical", "Tank", "Caster", "Healer", "SpiritCal", "StatFocus" }) do
  assert(loadfile(root .. "/MightiePack/Modules/Models/" .. m .. ".lua"))("MightiePack", pkg)
end
local C = pkg.Models.Caster
local H = pkg.Models.Healer
local P = pkg.Models.Physical
local T = pkg.Models.Tank
local SF = pkg.Models.StatFocus
check(type(C) == "table" and type(H) == "table" and type(P) == "table"
  and type(T) == "table" and type(SF) == "table",
  "setup: all five models load")

-- ---- fixtures -------------------------------------------------------------

local function casterTotals(sp, crit, hit, haste)
  return {
    level = 60, pool = 6500, regenCasting = 40,
    crit = crit, bonusHealing = 0, bonusDamage = sp, haste = haste or 0,
    stats = { Strength = 40, Agility = 50, Stamina = 260, Intellect = 360, Spirit = 210, Armor = 900 },
    caster = { spellPower = sp, crit = crit, hit = hit or 0, haste = haste or 0, level = 60 },
  }
end

local function healerTotals()
  return {
    level = 60, pool = 7200, bonusHealing = 900, crit = 15.0, haste = 0, regenCasting = 55,
    stats = { Intellect = 380, Spirit = 220, Stamina = 420, Armor = 900 },
  }
end

local function physicalTotals(ap, crit, hit)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0, haste = 0,
    stats = { Strength = 320, Agility = 240, Stamina = 350, Intellect = 40, Spirit = 60, Armor = 4500 },
    physical = { attackPower = ap, weaponDps = 95, crit = crit or 20.0, hit = hit or 8.0,
                 expertise = 6.5, haste = 0, level = 60 },
  }
end

local function tankTotals(armor)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0, haste = 0,
    stats = { Strength = 200, Agility = 100, Stamina = 700, Intellect = 40, Spirit = 60, Armor = 9000 },
    tank = { hpMax = 9000, armor = armor or 9000, defense = 440, dodge = 8, parry = 8,
             blockChance = 15, blockValue = 100, hpPerStamina = 10, level = 60 },
  }
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A1. CASTER — Forever hit caps, wand trade-offs, live hit, spec override
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local frostRaid = { class = "MAGE", weightsKey = "frost", context = "raid", level = 60 }

  -- +1% Spell Hit below the 17% raid cap still buys throughput; at 17% it is dead.
  local at16 = C.judge({ Hit = 10 }, {}, frostRaid, casterTotals(400, 15.0, 16.0))
  local at17 = C.judge({ Hit = 10 }, {}, frostRaid, casterTotals(400, 15.0, 17.0))
  check(type(at16) == "table" and at16.margin > 0.002,
    "A1a. +1% Spell Hit at 16% raid hit still gains (got 16% margin "
      .. tostring(at16 and at16.margin) .. ")")
  check(type(at17) == "table" and math.abs(at17.margin) < 1e-12,
    "A1b. +1% Spell Hit at the 17% raid cap yields exactly zero (got "
      .. tostring(at17 and at17.margin) .. ")")

  -- Leveling cap is 4%, dungeon 6%: no 1% irreducible resist floor.
  local frostLev = { class = "MAGE", weightsKey = "frost", context = "leveling", level = 60 }
  local frostDun = { class = "MAGE", weightsKey = "frost", context = "dungeon", level = 60 }
  local levCapped = C.judge({ Hit = 10 }, {}, frostLev, casterTotals(400, 15.0, 4.0))
  local dunCapped = C.judge({ Hit = 10 }, {}, frostDun, casterTotals(400, 15.0, 6.0))
  check(type(levCapped) == "table" and math.abs(levCapped.margin) < 1e-12,
    "A1c. Leveling hit cap is 4% (got margin " .. tostring(levCapped and levCapped.margin) .. ")")
  check(type(dunCapped) == "table" and math.abs(dunCapped.margin) < 1e-12,
    "A1d. Dungeon hit cap is 6% (got margin " .. tostring(dunCapped and dunCapped.margin) .. ")")

  -- A wand moves WandDps alongside caster stats: that must arbitrate, not refuse.
  local wandCand = { WandDps = 30, SpellPower = 10 }
  local wandEq   = { SpellPower = 14 }
  local wandV, wandWhy, wandCause = C.judge(wandCand, wandEq, frostRaid, casterTotals(400, 15.0, 16.0))
  check(type(wandV) == "table" and wandV.state ~= nil,
    "A1e. WandDps does not block a caster-stat trade-off (got "
      .. tostring(wandWhy) .. " / " .. tostring(wandCause) .. ")")

  -- The live reader prefers Verdict.playerHitPercent("spell") over the modifier alone.
  local savedPHP = V.playerHitPercent
  local seenKind = nil
  V.playerHitPercent = function(kind) seenKind = kind; return 12.5 end
  _G.GetSpellBonusDamage = function() return 400 end
  _G.GetSpellCritChance = function() return 15.0 end
  _G.GetSpellHitModifier = function() return 3.0 end
  _G.UnitSpellHaste = function() return 0 end
  _G.issecretvalue = function() return false end
  C._cachedCaster = nil
  local snap = C.ReadTotals(frostRaid)
  check(type(snap) == "table" and snap.hit == 12.5,
    "A1f. Caster ReadTotals takes Hit from Verdict.playerHitPercent (got "
      .. tostring(snap and snap.hit) .. ")")
  check(seenKind == "spell",
    "A1g. Caster ReadTotals asks for the spell hit kind (got " .. tostring(seenKind) .. ")")
  V.playerHitPercent = nil
  C._cachedCaster = nil
  local fallback = C.ReadTotals(frostRaid)
  check(type(fallback) == "table" and fallback.hit == 3.0,
    "A1h. Caster ReadTotals falls back to GetSpellHitModifier with no Verdict reader (got "
      .. tostring(fallback and fallback.hit) .. ")")
  V.playerHitPercent = savedPHP
  _G.GetSpellBonusDamage = nil
  _G.GetSpellCritChance = nil
  _G.GetSpellHitModifier = nil
  _G.UnitSpellHaste = nil
  _G.issecretvalue = nil
  C._cachedCaster = nil

  -- A spec's own spell hit percent wins over the generic one.
  local specBoth = { class = "MAGE", weightsKey = "frost", context = "raid", level = 60,
                     playerHit = 17, playerSpellHitPercent = 5 }
  local overridden = C.judge({ Hit = 10 }, {}, specBoth, casterTotals(400, 15.0, 0.0))
  check(type(overridden) == "table" and overridden.margin > 0.002,
    "A1i. spec.playerSpellHitPercent (5%) wins over playerHit (17%) (got margin "
      .. tostring(overridden and overridden.margin) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A2. HEALER — combined/split spell line, Illumination 0.70
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local priestHoly = { class = "PRIEST", weightsKey = "holy", context = "raid", level = 60 }

  -- Combined line: "Healing N + SpellDamage N" is one budget; the armour move
  -- is the only real trade, so the pair must arbitrate.
  local combV, combWhy, combCause = H.judge(
    { Healing = 20, SpellDamage = 20, Stamina = 10 }, { Stamina = 20 },
    priestHoly, healerTotals())
  check(type(combV) == "table",
    "A2a. Combined Healing+SpellDamage line arbitrates on an armour trade (got "
      .. tostring(combWhy) .. " / " .. tostring(combCause) .. ")" .. "\n")

  -- 1/3 split: +42 Healing, +14 SpellDamage is still one budget.
  local splitV, splitWhy, splitCause = H.judge(
    { Healing = 42, SpellDamage = 14, Stamina = 10 }, { Stamina = 20 },
    priestHoly, healerTotals())
  check(type(splitV) == "table",
    "A2b. 1/3-split Healing/SpellDamage line arbitrates on an armour trade (got "
      .. tostring(splitWhy) .. " / " .. tostring(splitCause) .. ")")

  -- Pure SpellDamage is still not a healer stat: refuse rather than price it.
  local pureV, _, pureCause = H.judge({ SpellDamage = 30 }, { Stamina = 20 }, priestHoly, healerTotals())
  check(pureV == nil and pureCause == "moves_unpriced",
    "A2c. Pure SpellDamage still refuses as moves_unpriced (got "
      .. tostring(pureV) .. " / " .. tostring(pureCause) .. ")")

  -- Illumination at 5/5 is a 100% chance on a critical heal to refund 70% of
  -- the spell's base cost (Dec 15, 2026 tuning; 50% before) -> expected
  -- refund per crit 1.00 x 0.70 = 0.70. The 20% in the tooltip is RANK 1
  -- (20/40/60/80/100% across five ranks); the model assumes 5/5, which the
  -- level-60 Holy builds take. (Audit 2026-12-15: F-B1 withdrawn — rank misread.)
  local holyPal = H.SPEC_PROFILES.PALADIN.holy
  check(holyPal.critRefund == 0.70,
    "A2d. Holy Paladin Illumination critRefund is 0.70 (got " .. tostring(holyPal.critRefund) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A3. PHYSICAL — Hunter weapon DPS, Feral AP, DW white crit cap, live haste
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local hunter = { class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60,
                   playerHitPercent = 8, playerExpertisePercent = 0 }
  local wdpsV, wdpsWhy, wdpsCause = P.judge({ WeaponDps = 5 }, {}, hunter, physicalTotals(1800, 25.0, 8.0))
  check(type(wdpsV) == "table" and wdpsV.state == "UPGRADE",
    "A3a. Hunter prices WeaponDps (bows/guns parse onto that word) (got "
      .. tostring(wdpsV and wdpsV.state) .. " / " .. tostring(wdpsWhy) .. " / " .. tostring(wdpsCause) .. ")")

  local cat = { class = "DRUID", weightsKey = "feral_cat", context = "raid", level = 60,
                playerHitPercent = 8, playerExpertisePercent = 6.5 }
  local fapV, fapWhy, fapCause = P.judge({ FeralAttackPower = 40 }, {}, cat, physicalTotals(900, 30.0, 8.0))
  check(type(fapV) == "table" and fapV.state == "UPGRADE",
    "A3b. Feral Cat prices FeralAttackPower (got " .. tostring(fapV and fapV.state)
      .. " / " .. tostring(fapWhy) .. " / " .. tostring(fapCause) .. ")")

  -- Above the white-swing crit cap only the yellow share of a crit still pays.
  local fury = { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60,
                 playerHitPercent = 8, playerExpertisePercent = 6.5 }
  local midCrit  = P.judge({ Crit = 14 }, {}, fury, physicalTotals(1400, 20.0, 8.0))
  local highCrit = P.judge({ Crit = 14 }, {}, fury, physicalTotals(1400, 45.0, 8.0))
  check(type(midCrit) == "table" and type(highCrit) == "table"
      and highCrit.margin < midCrit.margin * 0.6,
    "A3c. Dual-wield crit falls away above the white crit cap (20%: "
      .. tostring(midCrit and midCrit.margin) .. ", 45%: " .. tostring(highCrit and highCrit.margin) .. ")")

  -- Live haste is read, not hardcoded to zero.
  _G.UnitAttackPower = function() return 1400, 0, 0 end
  _G.GetCritChance = function() return 22.0 end
  -- UnitDamage includes AP/14 (1400/14 = 100); avg 450 / 2.6 = 173.1 -> base ~73.1 dps.
  _G.UnitDamage = function() return 380, 520 end
  _G.UnitAttackSpeed = function() return 2.6 end
  _G.GetMeleeHaste = function() return 7.0 end
  _G.GetCombatRatingBonus = function() return 0 end
  _G.issecretvalue = function() return false end
  P._cachedPhysical = nil
  local psnap = P.ReadTotals(fury)
  check(type(psnap) == "table" and psnap.haste == 7.0,
    "A3d. Physical ReadTotals reads live melee haste (got " .. tostring(psnap and psnap.haste) .. ")")
  P._cachedPhysical = nil
  _G.UnitAttackPower = nil
  _G.GetCritChance = nil
  _G.UnitDamage = nil
  _G.UnitAttackSpeed = nil
  _G.GetMeleeHaste = nil
  _G.GetCombatRatingBonus = nil
  _G.issecretvalue = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A4. TANK BonusArmor + StatFocus dungeon defense cap
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local protWar = { class = "WARRIOR", weightsKey = "prot", context = "raid", level = 60 }
  local baV, baWhy, baCause = T.judge({ BonusArmor = 50 }, {}, protWar, tankTotals())
  check(type(baV) == "table",
    "A4a. Tank prices BonusArmor (got " .. tostring(baWhy) .. " / " .. tostring(baCause) .. ")")

  local bear = { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60 }
  local bearV, bearWhy, bearCause = T.judge({ BonusArmor = 50 }, {}, bear, tankTotals())
  check(type(bearV) == "table",
    "A4b. Feral Bear prices BonusArmor (got " .. tostring(bearWhy) .. " / " .. tostring(bearCause) .. ")")

  check(SF.DEF_CAP == 440, "A4c. StatFocus keeps the 440 raid defense cap")
  check(SF.DEF_CAP_DUNGEON == 435,
    "A4d. StatFocus declares the 435 dungeon defense cap (got " .. tostring(SF.DEF_CAP_DUNGEON) .. ")")

  -- 436 Defense is crit-immune in a dungeon (435 cap) but still short in a raid.
  local function tankSpec(context)
    return { class = "WARRIOR", weightsKey = "prot_defensive", context = context, level = 60 }
  end
  local function defTotals(defense)
    local t = tankTotals()
    t.tank.defense = defense
    return t
  end
  local dun = SF.Evaluate(tankSpec("dungeon"), defTotals(436))
  local raid = SF.Evaluate(tankSpec("raid"), defTotals(436))
  check(type(dun) == "table" and dun.regime == "crit-immune",
    "A4e. 436 Defense reads crit-immune in dungeon context (got "
      .. tostring(dun and dun.regime) .. ")")
  check(type(raid) == "table" and raid.regime == "below 440 def",
    "A4f. 436 Defense reads below 440 def in raid context (got "
      .. tostring(raid and raid.regime) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. VENDORED ENGINE (Verdict.lua)
-- ═══════════════════════════════════════════════════════════════════════════════

-- B1. Ranged hit percent reads the ranged hit rating plus the modifier.
do
  _G.CR_HIT_RANGED, _G.CR_HIT, _G.CR_HIT_MELEE = 94, 95, 96
  _G.GetCombatRatingBonus = function(idx) if idx == 94 then return 4.0 end return 0 end
  _G.GetHitModifier = function() return 1.5 end
  local ranged = V.playerHitPercent("ranged")
  check(ranged == 5.5, "B1. playerHitPercent(\"ranged\") = CR_HIT_RANGED + GetHitModifier (got "
    .. tostring(ranged) .. ")")
  _G.CR_HIT_RANGED, _G.CR_HIT, _G.CR_HIT_MELEE = nil, nil, nil
  _G.GetCombatRatingBonus, _G.GetHitModifier = nil, nil
end

-- B2. The pool carries Hit, Expertise and a physical Crit in rating units.
do
  local function poolFor(spec, extra)
    local t = {
      level = 60, crit = 15.0, bonusHealing = 0, bonusDamage = 400, haste = 0,
      stats = { Intellect = 360, Stamina = 400, Spirit = 200 },
    }
    for k, v in pairs(extra or {}) do t[k] = v end
    return V.poolFromTotals(t, spec)
  end

  local warlock = { class = "WARLOCK", weightsKey = "affliction", context = "raid", level = 60,
                    playerHitPercent = 8.0 }
  local wp = poolFor(warlock)
  local wantHit = V.ratingFromPercent("Hit", 8.0)
  check(type(wp) == "table" and type(wp.Hit) == "number" and wantHit ~= nil
      and math.abs(wp.Hit - wantHit) < 1e-9,
    "B2a. Affliction Warlock pool carries a below-cap Hit pool (got " .. tostring(wp and wp.Hit)
      .. ", want " .. tostring(wantHit) .. ")")

  -- With no readable hit, no pool is invented.
  local wpNil = poolFor({ class = "WARLOCK", weightsKey = "affliction", context = "raid", level = 60 })
  check(type(wpNil) == "table" and wpNil.Hit == nil,
    "B2a2. an unreadable hit invents no Hit pool (got " .. tostring(wpNil and wpNil.Hit) .. ")")

  local protPal = { class = "PALADIN", weightsKey = "prot", context = "raid", level = 60,
                    playerHitPercent = 6.0, playerExpertisePercent = 6.5 }
  local pp = poolFor(protPal)
  check(type(pp) == "table" and type(pp.Expertise) == "number"
      and math.abs(pp.Expertise - 6.5) < 1e-9,
    "B2b. Prot Paladin pool carries an Expertise pool (got " .. tostring(pp and pp.Expertise) .. ")")

  local ret = { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60 }
  local rp = poolFor(ret, { physical = { crit = 22.0 }, meleeCrit = 22.0 })
  local wantCrit = V.ratingFromPercent("Crit", 22.0)
  check(type(rp) == "table" and type(rp.Crit) == "number" and wantCrit ~= nil
      and math.abs(rp.Crit - wantCrit) < 1e-9,
    "B2c. Ret Paladin gets a Crit pool from its physical crit (got "
      .. tostring(rp and rp.Crit) .. ", want " .. tostring(wantCrit) .. ")")

  -- A caster keeps the spell crit read: the physical branch must not steal it.
  local mage = { class = "MAGE", weightsKey = "frost", context = "raid", level = 60 }
  local mp = poolFor(mage, { physical = { crit = 22.0 }, meleeCrit = 22.0 })
  local wantSpellCrit = V.ratingFromPercent("Crit", 15.0)
  check(type(mp) == "table" and wantSpellCrit ~= nil and math.abs(mp.Crit - wantSpellCrit) < 1e-9,
    "B2d. Frost Mage keeps its spell-crit pool (got " .. tostring(mp and mp.Crit) .. ")")

  -- B4-H-06: Defensive-tank profiles (hasDef == true) must still measure pool.Crit
  -- across BOTH critPool branches (spell+defense at Verdict.lua:10003 and
  -- physical+defense at Verdict.lua:10011).
  local palDef = { class = "PALADIN", weightsKey = "prot_defensive", context = "raid", level = 60 }
  local pdp = poolFor(palDef, { physical = { crit = 22.0 }, meleeCrit = 22.0 })
  local wantPalDefCrit = V.ratingFromPercent("Crit", 15.0)
  check(type(pdp) == "table" and type(pdp.Crit) == "number" and pdp.Crit > 0
      and wantPalDefCrit ~= nil and math.abs(pdp.Crit - wantPalDefCrit) < 1e-9,
    "B2e. Defensive Prot Paladin (hasSpell+hasDef) keeps its spell-crit pool (got "
      .. tostring(pdp and pdp.Crit) .. ", want " .. tostring(wantPalDefCrit) .. ")")

  local warDef = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60 }
  local wdp = poolFor(warDef, { physical = { crit = 22.0 }, meleeCrit = 22.0 })
  local wantWarDefCrit = V.ratingFromPercent("Crit", 22.0)
  check(type(wdp) == "table" and type(wdp.Crit) == "number" and wdp.Crit > 0
      and wantWarDefCrit ~= nil and math.abs(wdp.Crit - wantWarDefCrit) < 1e-9,
    "B2f. Defensive Prot Warrior (hasPhys+hasDef) keeps its physical-crit pool (got "
      .. tostring(wdp and wdp.Crit) .. ", want " .. tostring(wantWarDefCrit) .. ")")

  local bearDef = { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60 }
  local bdp = poolFor(bearDef, { physical = { crit = 22.0 }, meleeCrit = 22.0 })
  check(type(bdp) == "table" and type(bdp.Crit) == "number" and bdp.Crit > 0
      and wantWarDefCrit ~= nil and math.abs(bdp.Crit - wantWarDefCrit) < 1e-9,
    "B2g. Feral Bear (hasPhys+hasDef) keeps its physical-crit pool (got "
      .. tostring(bdp and bdp.Crit) .. ", want " .. tostring(wantWarDefCrit) .. ")")
end

-- B3. The v1 seam strips the combined line's SpellDamage before Arbitration
-- sees it. The collaborator is observed, not reimplemented: Arbitration.judge
-- itself is not what these legs test (it needs a measured spell record, which a
-- bare harness has none of), the STRIP in Verdict.arbitrate is.
do
  local holy = { class = "PALADIN", weightsKey = "holy", context = "raid", level = 60 }
  local function totals()
    return {
      level = 60, pool = 7200, bonusHealing = 900, crit = 15.0, haste = 0, regenCasting = 55,
      stats = { Intellect = 380, Spirit = 220, Stamina = 420, Armor = 900 },
    }
  end
  local savedJudge = A.judge
  local seen = nil
  local function capture(candS, eqS)
    seen = { cand = candS, eq = eqS }
    return nil, "captured", "captured"
  end
  A.judge = function(candS, eqS, spec, tot) return capture(candS, eqS) end

  V.arbitrate({ Healing = 20, SpellDamage = 20, Stamina = 10 }, { Stamina = 20 }, holy, totals())
  check(type(seen) == "table" and seen.cand.SpellDamage == nil and seen.cand.Healing == 20,
    "B3a. combined Healing 20 + SpellDamage 20 reaches the model with SpellDamage stripped")

  seen = nil
  V.arbitrate({ Healing = 42, SpellDamage = 14, Stamina = 10 }, { Stamina = 20 }, holy, totals())
  check(type(seen) == "table" and seen.cand.SpellDamage == nil and seen.cand.Healing == 42,
    "B3b. the 1/3 split (Healing 42 + SpellDamage 14) is stripped too")

  -- Pure / excess SpellDamage is NOT a healing line: it must reach the model.
  seen = nil
  V.arbitrate({ SpellDamage = 30 }, { Stamina = 20 }, holy, totals())
  check(type(seen) == "table" and seen.cand.SpellDamage == 30,
    "B3c. a pure SpellDamage 30 line still reaches the model and keeps declining (got "
      .. tostring(seen and seen.cand and seen.cand.SpellDamage) .. ")")

  -- A caster is not a healer: the strip must never fire for one.
  local mage = { class = "MAGE", weightsKey = "frost", context = "raid", level = 60 }
  seen = nil
  V.arbitrate({ Healing = 20, SpellDamage = 20 }, { SpellPower = 5 }, mage, totals())
  check(seen == nil or seen.cand.SpellDamage == 20,
    "B3d. the strip never fires for a caster")
  A.judge = savedJudge
end

-- B4. Fury dual-wields; Arms does not.
do
  check(V.offHandHoldsWeapon({ class = "WARRIOR", weightsKey = "fury" }) == true,
    "B4a. Fury Warrior's off hand holds a weapon")
  check(V.offHandHoldsWeapon({ class = "WARRIOR", weightsKey = "arms" }) == false,
    "B4b. Arms Warrior's off hand does not")
end

-- B5. BonusArmor is displayable.
do
  check(V.orderStatLabel("BonusArmor") == "Bonus Armor",
    "B5. BonusArmor displays as \"Bonus Armor\" (got " .. tostring(V.orderStatLabel("BonusArmor")) .. ")")
end

-- B6. An inactive levelingOnly tier is not on the board at L60.
do
  local resto = { class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60 }
  local profile = V.profileFor(resto)
  -- The Resto Shaman endgame list used to end on a "Spell Damage (Only while leveling)"
  -- tail, which is what this leg exercised. The PR 2 defect fix (ruling 2026-12-13)
  -- removed that tail and put Stamina in its place, so the shipped board is now seven
  -- ACTIVE tiers. The levelingOnly-skip below still runs — it is the shipped code — but
  -- on this profile it no longer has an inactive tier to skip, and the assertions now
  -- record that. COVERAGE NOTE: no shipped endgame list carries a leveling-only tail any
  -- more, so the skip's remaining coverage needs a constructed fixture.
  check(type(profile) == "table" and #profile.tiers == 7,
    "B6a. SHAMAN.resto carries 7 entries, all active since the leveling-only tail was "
      .. "removed as a defect")

  -- The tier weight's N is the number of ACTIVE positions, so a leveling-only
  -- tail no longer dilutes every other tier...
  local w60, n60 = V.lopsidedTierRank(1, profile, 60)
  local w59, n59 = V.lopsidedTierRank(1, profile, 59)
  check(n60 == 7, "B6b. at L60 the board has 7 positions — nothing is inactive now (got " .. tostring(n60) .. ")")
  check(n59 == 7, "B6c. below 60 the board still counts all 7 (got " .. tostring(n59) .. ")")
  check(w60 == 7 and w59 == 7,
    "B6d. the top tier still carries full weight (got " .. tostring(w60) .. " / " .. tostring(w59) .. ")")

  -- ... and it is not the bottom slot, so the last ACTIVE tier can be forgiven.
  check(type(V.minorLossFloor) == "function",
    "B6e. Verdict.minorLossFloor is the shipped bottom-slot rule")
  if type(V.minorLossFloor) == "function" then
    local at60 = V.minorLossFloor(profile, V.MINOR_LOSS_BOTTOM_TIERS, 60)
    local at59 = V.minorLossFloor(profile, V.MINOR_LOSS_BOTTOM_TIERS, 59)
    check(at60 == 7,
      "B6f. at L60 the bottom slot is Stamina (tier 7) (got " .. tostring(at60) .. ")")
    check(at59 == 7,
      "B6g. below 60 the bottom slot is the leveling-only tier 7 itself (got " .. tostring(at59) .. ")")
  end

  -- Backward compatibility: no level argument keeps the old answer.
  local _, nLegacy = V.lopsidedTierRank(1, profile)
  check(nLegacy == 7, "B6h. calling without a level keeps the pre-fix N (got " .. tostring(nLegacy) .. ")")
end

-- B7. The pool fence's minLoss floor is MONOTONIC in the small-pool regime.
-- The floor used to be nested INSIDE the proportional test, so a loss below
-- the word's minimum but also below a tenth of a small pool skipped `floored`
-- and was re-weighed (and demoted) by the reverse tier. With pool.Hit = 80 and
-- minLoss(Hit) = 10, a 1..10 Hit loss must all read the same way, and 11+ must
-- be blocked by the fence itself.
do
  local spec = { class = "WARLOCK", weightsKey = "affliction", context = "raid", level = 60,
                 playerHitPercent = 8.0 }
  local profile = V.profileFor(spec)
  local pool = V.poolFromTotals({
    level = 60, crit = 15.0, bonusHealing = 0, bonusDamage = 400, haste = 0,
    stats = { Intellect = 360, Stamina = 400, Spirit = 200 },
  }, spec)
  check(type(pool) == "table" and pool.Hit == 80,
    "B7a. the pool carries Hit = 80 for an 8% hit warlock (got " .. tostring(pool and pool.Hit) .. ")")
  check(V.poolFenceMinLoss("Hit", 60) == 10,
    "B7b. minLoss(Hit) at 60 is the parser's own 1% (got "
      .. tostring(V.poolFenceMinLoss("Hit", 60)) .. ")")

  local function verdictFor(hitLoss)
    return (V.orderVerdict({ SpellDamage = 5, Hit = 0 }, { SpellDamage = 0, Hit = hitLoss },
      spec, nil, profile, nil, pool))
  end
  -- Below the minimum: every one of these is the SAME kind of loss (a floored
  -- one), so the verdict must not wander between them.
  for _, n in ipairs({ 1, 8, 10 }) do
    check(verdictFor(n) == "UPGRADE",
      "B7c. a -" .. n .. " Hit loss is floored and forgives (+5 SpellDamage => UPGRADE), got "
        .. tostring(verdictFor(n)))
  end
  -- Past both tests, the fence blocks: the loss counts.
  for _, n in ipairs({ 11, 30 }) do
    check(verdictFor(n) == "TRADE_OFF",
      "B7d. a -" .. n .. " Hit loss clears the fence and counts (=> TRADE_OFF), got "
        .. tostring(verdictFor(n)))
  end
end

-- B8. End-to-end, on the shipped L60 SHAMAN.resto board. RE-PINNED (Jeremy, Dec 13,
-- 2026): the board used to end on a leveling-only Spell Damage tail, which is what the
-- levelingOnly-skip legs above exercised; the PR 2 defect fix removed that tail and put
-- Stamina in its place, and the same-day owner healer order moved Spirit to tier 6.
-- The bottom-slot rule still forgives the LAST tier — Stamina — while a loss on Spirit,
-- one tier above it, is not forgiven. That is the rule working, pinned against the board
-- that actually ships.
do
  local spec = { class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60 }
  local profile = V.profileFor(spec)
  check(type(profile) == "table" and #profile.tiers == 7
      and profile.tiers[7].name == "Stamina"
      and profile.tiers[7].levelingOnly ~= true,
    "B8a. the shipped board is 7 ACTIVE tiers ending on Stamina (the leveling-only tail was "
      .. "removed as a defect)")
  local pool = V.poolFromTotals({
    level = 60, crit = 15.0, bonusHealing = 900, haste = 0,
    stats = { Intellect = 380, Spirit = 220, Stamina = 420 },
  }, spec)
  local vSta = V.orderVerdict({ Intellect = 5 }, { Stamina = 2 }, spec, nil, profile, nil, pool)
  check(vSta == "UPGRADE",
    "B8b. +5 Intellect vs -2 Stamina is forgiven at L60 — Stamina is the bottom slot — got "
      .. tostring(vSta))
  local vNear = V.orderVerdict({ Intellect = 5 }, { Spirit = 2 }, spec, nil, profile, nil, pool)
  check(vNear == "TRADE_OFF",
    "B8c. +5 Intellect vs -2 Spirit is NOT forgiven: Spirit is tier 6, one above the bottom slot — got "
      .. tostring(vNear))
  local vBig = V.orderVerdict({ Intellect = 5 }, { Stamina = 6 }, spec, nil, profile, nil, pool)
  check(vBig == "TRADE_OFF",
    "B8d. a Stamina loss past the floor is not forgiven either — got " .. tostring(vBig))
end

if failed == 0 then
  print(string.format("touchstone_batch1_engine_fixes_spec: %d check(s), 0 failed", checks))
  print("touchstone_batch1_engine_fixes_spec: ok")
else
  print(string.format("touchstone_batch1_engine_fixes_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
