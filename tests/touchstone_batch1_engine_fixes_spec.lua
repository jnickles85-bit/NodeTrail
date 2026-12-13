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

  -- Dec 15 Illumination buff.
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
  _G.UnitDamage = function() return 120, 260 end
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

if failed == 0 then
  print(string.format("touchstone_batch1_engine_fixes_spec: %d check(s), 0 failed", checks))
  print("touchstone_batch1_engine_fixes_spec: ok")
else
  print(string.format("touchstone_batch1_engine_fixes_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
