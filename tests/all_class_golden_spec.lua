-- all_class_golden_spec.lua — All-Class Golden Regression Matrix &
-- Crit/Defense pool-fence pins (Phase 1, fix/crit-defense-pool-fence).
--
-- Covers all 9 WoW Forever classes (34 shipped spec profiles: the 33 Wowhead
-- packs plus the hand-written Shockadin kit, card t_42499400), putting
-- the crew's mains (Paladin, Warrior, Shaman, Druid) first alongside all
-- 5 alt classes (Hunter, Rogue, Priest, Mage, Warlock), and pins the
-- poolFromTotals folds for Spell Crit (caster/healer profiles) and bonus
-- Defense above base 5*level (defensive tank profiles).
--
-- Run from the repo root:  lua5.1 tests/all_class_golden_spec.lua

local here = (arg and arg[0] or "tests/all_class_golden_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A
check(type(V) == "table" and type(A) == "table", "Touchstone Verdict and Arbitration load")

local CLASSES = { "PALADIN", "WARRIOR", "SHAMAN", "DRUID", "HUNTER", "ROGUE", "PRIEST", "MAGE", "WARLOCK" }

local TOTALS_MELEE = {
  level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0, haste = 0,
  stats = { Strength = 320, Agility = 180, Stamina = 350, Intellect = 40, Spirit = 60, Armor = 4500 },
}
local TOTALS_TANK = {
  level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0, haste = 0,
  stats = { Strength = 220, Agility = 140, Stamina = 480, Intellect = 40, Spirit = 60, Armor = 7500 },
}
local TOTALS_CASTER = {
  level = 60, pool = 6200, regenCasting = 35, crit = 16.0, bonusHealing = 280, bonusDamage = 350, haste = 0,
  stats = { Strength = 30, Agility = 40, Stamina = 240, Intellect = 340, Spirit = 180, Armor = 1200 },
}

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. STRUCTURAL MATRIX: all 9 classes / 34 profiles (33 Wowhead packs + Shockadin; endgame + leveling + caps)
-- ═══════════════════════════════════════════════════════════════════════════════
local totalProfiles = 0
for _, cls in ipairs(CLASSES) do
  local byRole = V.WEIGHTS[cls]
  check(type(byRole) == "table", "A. class exists in Verdict.WEIGHTS: " .. cls)
  if type(byRole) == "table" then
    local keys = {}
    for k in pairs(byRole) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local p = byRole[k]
      if type(p) == "table" and p.tiers then
        totalProfiles = totalProfiles + 1
        check(V.isOrderProfile(p), "A. " .. cls .. "." .. k .. " is an order profile")
        check(type(p.leveling) == "table" and V.isOrderProfile(p.leveling),
          "A. " .. cls .. "." .. k .. " carries a valid leveling profile")
        local function checkCaps(tiers, tag)
          for _, t in ipairs(tiers or {}) do
            if type(t) == "table" and (t.capPercent or t.afterPercent or t.capValue or t.afterValue) then
              local okScale = (t.capUnit == "raw") or (t.valueUnit == "percent")
                or (type(t.ratingPerPercent) == "number" and t.ratingPerPercent > 0)
              check(okScale, "A. cap has valid scale: " .. cls .. "." .. k .. " " .. tag)
            end
          end
        end
        checkCaps(p.tiers, "endgame")
        if p.leveling then checkCaps(p.leveling.tiers, "leveling") end

        local sp = {
          class = cls, weightsKey = k, context = "raid", level = 60,
          playerHitPercent = 4, playerSpellHitPercent = 10,
          playerExpertisePercent = 2, playerDefense = 410,
        }
        local armorType = V.bestArmor(cls, 60) or "Cloth"
        local eq = { "Base Vest", armorType, "200 Armor", "+10 Stamina", "+10 Intellect", "+10 Strength", "+10 Agility" }
        local up = { "Better Vest", armorType, "200 Armor", "+20 Stamina", "+20 Intellect", "+20 Strength", "+20 Agility" }
        local vUp = V.evaluate(up, eq, sp, nil, "Chest")
        check(vUp == "UPGRADE", "A. " .. cls .. "." .. k .. " clean dominant upgrade => UPGRADE (got " .. tostring(vUp) .. ")")
      end
    end
  end
end
check(totalProfiles == 34, "A. all 34 shipped profiles verified: 33 Wowhead packs + the hand-written Shockadin kit (got " .. tostring(totalProfiles) .. ")")

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. POOL FOLD UNIT CHECKS: Spell Crit & bonus Defense above base 5*level
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local fireSp = { class = "MAGE", weightsKey = "fire", context = "raid", level = 60 }
  local pFire = V.poolFromTotals(TOTALS_CASTER, fireSp)
  check(type(pFire) == "table" and pFire.Crit == 16.0 * 14,
    "B. Fire Mage poolFromTotals folds totals.crit into rating units (expected 224, got "
      .. tostring(pFire and pFire.Crit) .. ")")

  local holySp = { class = "PALADIN", weightsKey = "holy", context = "raid", level = 60 }
  local pHoly = V.poolFromTotals(TOTALS_CASTER, holySp)
  check(type(pHoly) == "table" and pHoly.Crit == 16.0 * 14,
    "B. Holy Paladin poolFromTotals folds spell crit into Crit pool")

  -- Physical and tank specs must NOT fold GetSpellCritChance (totals.crit) as physical crit
  local furySp = { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60 }
  local pFury = V.poolFromTotals(TOTALS_MELEE, furySp)
  check(type(pFury) == "table" and pFury.Crit == nil,
    "B. Fury Warrior does not fold spell crit into Crit pool (got " .. tostring(pFury and pFury.Crit) .. ")")

  local retSp = { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60 }
  local pRet = V.poolFromTotals(TOTALS_MELEE, retSp)
  check(type(pRet) == "table" and pRet.Crit == nil,
    "B. Ret Paladin does not fold spell crit into Crit pool")

  local enhSp = { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60 }
  local pEnh = V.poolFromTotals(TOTALS_MELEE, enhSp)
  check(type(pEnh) == "table" and pEnh.Crit == nil,
    "B. Enhancement Shaman does not fold spell crit into Crit pool")

  -- Defensive tank profiles fold bonus Defense above base 5*level
  local protWarSp = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 }
  local pProtWar = V.poolFromTotals(TOTALS_TANK, protWarSp)
  check(type(pProtWar) == "table" and pProtWar.Defense == 110,
    "B. Prot Warrior L60 @410 Def folds bonus Defense = 110 (got " .. tostring(pProtWar and pProtWar.Defense) .. ")")

  local protPalSp = { class = "PALADIN", weightsKey = "prot", context = "raid", level = 60, playerDefense = 410 }
  local pProtPal = V.poolFromTotals(TOTALS_TANK, protPalSp)
  check(type(pProtPal) == "table" and pProtPal.Defense == 110,
    "B. Prot Paladin L60 @410 Def folds bonus Defense = 110")

  local bearSp = { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60, playerDefense = 420 }
  local pBear = V.poolFromTotals(TOTALS_TANK, bearSp)
  check(type(pBear) == "table" and pBear.Defense == 120,
    "B. Feral Bear L60 @420 Def folds bonus Defense = 120")

  -- Bare poolFromTotals(TOTALS) with no spec stays backward-compatible (no Crit/Defense invented)
  local pBare = V.poolFromTotals(TOTALS_CASTER)
  check(type(pBare) == "table" and pBare.Crit == nil and pBare.Defense == nil,
    "B. bare poolFromTotals(totals) without spec does not invent Crit or Defense")

  -- Explicit stats.Crit or stats.Defense on totals is preserved untouched
  local explicit = {
    level = 60, crit = 16.0, bonusDamage = 350,
    stats = { Intellect = 300, Crit = 199, Defense = 99 },
  }
  local pExpFire = V.poolFromTotals(explicit, fireSp)
  local pExpTank = V.poolFromTotals(explicit, protWarSp)
  check(pExpFire.Crit == 199, "B. explicit totals.stats.Crit is preserved")
  check(pExpTank.Defense == 99, "B. explicit totals.stats.Defense is preserved")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. CREW MAINS (PALADIN, WARRIOR, SHAMAN, DRUID) — GOLDEN VERDICTS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Prot Warrior: +1 Stamina vs +15 Defense at 410 (below 440 cap) MUST be fenced!
  local protBelow = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 }
  local stam1 = { "Stam Chest", "Plate", "600 Armor", "+21 Stamina" }
  local def15 = { "Def Chest",  "Plate", "600 Armor", "+20 Stamina", "Equip: Increased Defense +15." }
  local vPW, rPW = V.evaluate(stam1, def15, protBelow, nil, "Chest", TOTALS_TANK)
  check(vPW == "TRADE_OFF",
    "C. Prot Warrior +1 Stam vs +15 Def @410 (with totals) is fenced to TRADE_OFF (got "
      .. tostring(vPW) .. ": " .. tostring(rPW) .. ")")
  -- TEETH: without totals, the top-stat dominance rule yields UPGRADE
  local vPWNoTot = V.evaluate(stam1, def15, protBelow, nil, "Chest")
  check(vPWNoTot == "UPGRADE",
    "C. TEETH: Prot Warrior +1 Stam vs +15 Def without totals stays UPGRADE (got " .. tostring(vPWNoTot) .. ")")

  -- Prot Warrior over 440 cap (455 -> 450): a genuinely small -5 Defense (3.2% of 155)
  -- is still forgiven for +20 Stamina (4.2% of 480), while -10 Defense vs +10 Stam stays TRADE_OFF.
  local protOver = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 455 }
  local stam20 = { "Big Stam Chest", "Plate", "600 Armor", "+40 Stamina" }
  local def5   = { "Overcap Def 5",  "Plate", "600 Armor", "+20 Stamina", "Equip: Increased Defense +5." }
  local vPWOver = V.evaluate(stam20, def5, protOver, nil, "Chest", TOTALS_TANK)
  check(vPWOver == "UPGRADE",
    "C. Prot Warrior +20 Stam vs -5 over-cap Def @455 stays UPGRADE (got " .. tostring(vPWOver) .. ")")

  -- Prot Warrior cap flip: +10 Defense vs +250 Armor at 410 (below 440) vs 445 (at cap)
  local defOnly = { "Def Chest", "Plate", "600 Armor", "+15 Stamina", "Equip: Increased Defense +10." }
  local armOnly = { "Arm Chest", "Plate", "850 Armor", "+15 Stamina" }
  local vDefBelow, rDefBelow = V.evaluate(defOnly, armOnly, protBelow, nil, "Chest")
  local vDefAtCap, rDefAtCap = V.evaluate(defOnly, armOnly,
    { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 445 },
    nil, "Chest")
  check(vDefBelow == "TRADE_OFF" and vDefAtCap == "NOT_UPGRADE"
      and rDefBelow:find("below 440 cap", 1, true) ~= nil
      and rDefAtCap:find("decided by Armor", 1, true) ~= nil,
    "C. Prot Warrior Defense cap flip at 410 vs 445 (got " .. tostring(vDefBelow) .. " / " .. tostring(vDefAtCap) .. ")")
  -- With totals at 445, the mirror fence sees the 145 bonus Defense pool and quotes it
  local vDefMirror, rDefMirror = V.evaluate(defOnly, armOnly,
    { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 445 },
    nil, "Chest", TOTALS_TANK)
  check(vDefMirror == "TRADE_OFF" and rDefMirror:find("145 Defense", 1, true) ~= nil,
    "C. Prot Warrior @445 mirror fence uses bonus Defense pool (got " .. tostring(vDefMirror) .. ": " .. tostring(rDefMirror) .. ")")

  -- Arms Warrior Hit cap flip (5% below 8% cap vs 9% over cap)
  local hitChest = { "Hit Plate", "Plate", "500 Armor", "+10 Strength", "Equip: Improves your chance to hit by 2%." }
  local strChest = { "Str Plate", "Plate", "500 Armor", "+25 Strength", "+10 Stamina" }
  local vArmsLow, rArmsLow = V.evaluate(hitChest, strChest,
    { class = "WARRIOR", weightsKey = "arms", context = "raid", level = 60, playerHitPercent = 5 }, nil, "Chest")
  local vArmsCap, rArmsCap = V.evaluate(hitChest, strChest,
    { class = "WARRIOR", weightsKey = "arms", context = "raid", level = 60, playerHitPercent = 9 }, nil, "Chest")
  check(vArmsLow == "TRADE_OFF" and vArmsCap == "NOT_UPGRADE"
      and rArmsLow:find("below 8% cap", 1, true) ~= nil
      and rArmsCap:find("decided by Strength", 1, true) ~= nil,
    "C. Arms Warrior Hit cap flip at 5% vs 9% (got " .. tostring(vArmsLow) .. " / " .. tostring(vArmsCap) .. ")")

  -- Fury Warrior: +1% Crit vs +40 Str (with totals) is fenced to TRADE_OFF
  local vFury = V.evaluate(
    { "Crit Plate", "Plate", "500 Armor", "Equip: Improves your chance to get a critical strike by 1%." },
    { "Str Plate",  "Plate", "500 Armor", "+40 Strength" },
    { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60, playerHitPercent = 9, playerWeaponSkill = 305 },
    nil, "Chest", TOTALS_MELEE)
  check(vFury == "TRADE_OFF", "C. Fury Warrior +1% Crit vs +40 Str (with totals) is TRADE_OFF (got " .. tostring(vFury) .. ")")

  -- Prot Paladin: Defense fenced below 440; leveling SP against Defense
  -- trades since the Dec 13, 2026 list put Defense third (was: SP won
  -- outright while Defense stood last)
  local protPalBelow = { class = "PALADIN", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 }
  local vPPDef = V.evaluate(stam1, def15, protPalBelow, nil, "Chest", TOTALS_TANK)
  check(vPPDef == "TRADE_OFF",
    "C. Prot Paladin +1 Stam vs +15 Def @410 (with totals) is fenced to TRADE_OFF (got " .. tostring(vPPDef) .. ")")
  local vPPLvl = V.evaluate(
    { "Spell Plate", "Plate", "500 Armor", "+15 Stamina", "Equip: Increases damage and healing done by magical spells and effects by up to 24." },
    { "Def Plate",   "Plate", "500 Armor", "+15 Stamina", "Equip: Increased Defense +10." },
    { class = "PALADIN", weightsKey = "prot", context = "leveling", level = 42, playerDefense = 220 }, nil, "Chest")
  check(vPPLvl == "TRADE_OFF", "C. Prot Paladin L42 leveling: Spell Power over Defense is a Trade-off (got " .. tostring(vPPLvl) .. ")")

  -- Enhancement Shaman: Hit cap caveat preserved & Crit vs +40 Str fenced
  local vEnh, rEnh = V.evaluate(
    { "Crit Mail", "Mail", "350 Armor", "Equip: Improves your chance to get a critical strike by 1%." },
    { "Str Mail",  "Mail", "350 Armor", "+40 Strength" },
    { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, playerHitPercent = 8, playerExpertisePercent = 6.5 },
    nil, "Chest", TOTALS_MELEE)
  check(vEnh == "TRADE_OFF" and type(rEnh) == "string" and rEnh:find("8% melee minimum", 1, true) ~= nil,
    "C. Enhancement Shaman fences +1% Crit vs +40 Str and keeps caveat (got " .. tostring(vEnh) .. ")")

  -- Elemental Shaman & Balance Druid: +1 SP vs +2% Spell Crit fenced with totals
  local sp21 = { "SP Chest", "Leather", "200 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
  local sp20c2 = { "Crit Chest", "Leather", "200 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%." }
  local vBal = V.evaluate(sp21, sp20c2,
    { class = "DRUID", weightsKey = "balance", context = "raid", level = 60, playerSpellHitPercent = 17 },
    nil, "Chest", TOTALS_CASTER)
  -- RE-PINNED (Jeremy, Dec 13, 2026): the owner caster order ranks Crit above the
  -- spell line on Balance, so +1 SP against +2% Spell Crit is the lower-tier side.
  check(vBal == "NOT_UPGRADE",
    "C. Balance Druid +1 SP vs +2% Spell Crit (with totals) is NOT_UPGRADE (got " .. tostring(vBal) .. ")")

  -- Feral Bear: +1 Stam vs +15 Def @420 fenced; Feral Cat prefers Agi over Armor/Stam
  local bearStam = { "Bear Stam", "Leather", "400 Armor", "+21 Stamina" }
  local bearDef  = { "Bear Def",  "Leather", "400 Armor", "+20 Stamina", "Equip: Increased Defense +15." }
  local vBearDef = V.evaluate(bearStam, bearDef,
    { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60, playerDefense = 420 },
    nil, "Chest", TOTALS_TANK)
  check(vBearDef == "TRADE_OFF",
    "C. Feral Bear +1 Stam vs +15 Def @420 (with totals) is fenced to TRADE_OFF (got " .. tostring(vBearDef) .. ")")
  local vCat = V.evaluate(
    { "Cat Vest",  "Leather", "220 Armor", "+25 Agility", "+12 Stamina" },
    { "Bear Vest", "Leather", "480 Armor", "+10 Agility", "+26 Stamina" },
    { class = "DRUID", weightsKey = "feral_cat", context = "raid", level = 60, playerHitPercent = 8 }, nil, "Chest")
  check(vCat == "UPGRADE", "C. Feral Cat prefers +Agi over +Armor/+Stam (got " .. tostring(vCat) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. ALT CLASSES (MAGE, WARLOCK, PRIEST, HUNTER, ROGUE) + TEETH
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sp21 = { "SP Robe", "Cloth", "120 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
  local sp20c2 = { "Crit Robe", "Cloth", "120 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%." }
  local fireSp = { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, playerSpellHitPercent = 17 }
  local vFire, rFire = V.evaluate(sp21, sp20c2, fireSp, nil, "Chest", TOTALS_CASTER)
  check(vFire == "TRADE_OFF",
    "D. Fire Mage +1 SP vs +2% Spell Crit (with totals) is fenced to TRADE_OFF (got "
      .. tostring(vFire) .. ": " .. tostring(rFire) .. ")")
  -- TEETH: without totals, the same Fire Mage pair yields UPGRADE
  local vFireNoTot = V.evaluate(sp21, sp20c2, fireSp, nil, "Chest")
  check(vFireNoTot == "UPGRADE",
    "D. TEETH: Fire Mage +1 SP vs +2% Spell Crit without totals stays UPGRADE (got " .. tostring(vFireNoTot) .. ")")

  -- Arcane Mage & Destruction Warlock: +1 SP vs +2% Spell Crit fenced with totals
  local vArc = V.evaluate(sp21, sp20c2,
    { class = "MAGE", weightsKey = "arcane", context = "raid", level = 60, playerSpellHitPercent = 17 },
    nil, "Chest", TOTALS_CASTER)
  check(vArc == "TRADE_OFF",
    "D. Arcane Mage +1 SP vs +2% Spell Crit (with totals) is fenced to TRADE_OFF (got " .. tostring(vArc) .. ")")

  local vLock = V.evaluate(sp21, sp20c2,
    { class = "WARLOCK", weightsKey = "destruction", context = "raid", level = 60, playerSpellHitPercent = 17 },
    nil, "Chest", TOTALS_CASTER)
  check(vLock == "TRADE_OFF",
    "D. Destruction Warlock +1 SP vs +2% Spell Crit (with totals) is fenced to TRADE_OFF (got " .. tostring(vLock) .. ")")

  -- Shadow Priest ranks Crit above Spell Power already, so +1 SP vs +2% Crit is NOT_UPGRADE
  local vShadow = V.evaluate(sp21, sp20c2,
    { class = "PRIEST", weightsKey = "shadow", context = "raid", level = 60, playerSpellHitPercent = 17 },
    nil, "Chest", TOTALS_CASTER)
  -- RE-PINNED (Batch 4 PR 6, B4-71 / C2-7 / PRI-06): Shadow ranks Crit above
  -- the spell bundle (Wowhead 2026-12-08), so +1 SP vs +2% Crit is NOT_UPGRADE.
  check(vShadow == "NOT_UPGRADE",
    "D. Shadow Priest +1 SP vs +2% Spell Crit is NOT_UPGRADE (Crit ranks above spell bundle; got " .. tostring(vShadow) .. ")")

  -- Hunter BM: +1% Crit vs +45 Agi fenced with totals
  local vHunt = V.evaluate(
    { "Crit Mail", "Mail", "350 Armor", "Equip: Improves your chance to get a critical strike by 1%." },
    { "Agi Mail",  "Mail", "350 Armor", "+45 Agility" },
    { class = "HUNTER", weightsKey = "beast_mastery", context = "raid", level = 60, playerHitPercent = 9 },
    nil, "Chest", TOTALS_MELEE)
  -- RE-PINNED (Jeremy, Dec 13, 2026): the owner physical order ranks Agility above
  -- Crit on Beast Mastery, so a +45 Agility item against +1% Crit is the ranked
  -- gain on the higher tier — a Downgrade for the Crit chest, not a Trade-off.
  check(vHunt == "NOT_UPGRADE", "D. BM Hunter +1% Crit vs +45 Agi (with totals) is NOT_UPGRADE (got " .. tostring(vHunt) .. ")")

  -- Rogue Combat: Hit cap flip at 5% vs 18% (above both 8% melee and 17% poison windows)
  local hitLthr = { "Hit Vest", "Leather", "220 Armor", "+8 Agility", "Equip: Improves your chance to hit by 2%." }
  local agiLthr = { "Agi Vest", "Leather", "220 Armor", "+28 Agility" }
  local vRogLow = V.evaluate(hitLthr, agiLthr,
    { class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, playerHitPercent = 5, playerExpertisePercent = 6.5, playerWeaponSkill = 308 },
    nil, "Chest", TOTALS_MELEE)
  local vRogCap = V.evaluate(hitLthr, agiLthr,
    { class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, playerHitPercent = 18, playerExpertisePercent = 6.5, playerWeaponSkill = 308 },
    nil, "Chest", TOTALS_MELEE)
  check(vRogLow == "TRADE_OFF" and vRogCap == "NOT_UPGRADE",
    "D. Combat Rogue Hit cap flip at 5% vs 18% (got " .. tostring(vRogLow) .. " / " .. tostring(vRogCap) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. PHASE 3 SLICE — PHYSICAL DPS COUNTERFACTUAL MODEL ACROSS ALL 6 PHYSICAL CLASSES
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local physMod = assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", {})
  check(type(physMod) == "table", "E. Physical DPS model loads into golden matrix")
  local function physTotals(ap, wdps, crit, hit, exp, stats)
    return {
      level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0, bonusDamage = 0, haste = 0,
      stats = stats or TOTALS_MELEE.stats,
      physical = { attackPower = ap, weaponDps = wdps, crit = crit, hit = hit, expertise = exp, haste = 0, level = 60 },
    }
  end
  local crit1 = { "Crit1", "Plate", "500 Armor", "Equip: Improves your chance to get a critical strike by 1%." }
  local str40 = { "Str40", "Plate", "500 Armor", "+40 Strength" }
  local crit1M = { "Crit1M", "Mail", "350 Armor", "Equip: Improves your chance to get a critical strike by 1%." }
  local str40M = { "Str40M", "Mail", "350 Armor", "+40 Strength" }
  local agi45M = { "Agi45M", "Mail", "350 Armor", "+45 Agility" }

  check(V.evaluate(crit1, str40,
    { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60, playerHitPercent = 9, playerWeaponSkill = 305 },
    nil, "Chest", physTotals(900, 55, 25, 9, 6.5)) == "NOT_UPGRADE",
    "E. Golden Physical: Fury +1% Crit vs +40 Str => NOT_UPGRADE")
  check(V.evaluate(
    { "Hit2", "Plate", "500 Armor", "Equip: Improves your chance to hit by 2%." },
    { "Str5", "Plate", "500 Armor", "+5 Strength" },
    { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60, playerHitPercent = 5, playerExpertisePercent = 6.5 },
    nil, "Chest", physTotals(800, 60, 20, 5, 6.5)) == "UPGRADE",
    "E. Golden Physical: Ret +2% Hit (at 5%) vs +5 Str => UPGRADE")
  check(V.evaluate(crit1M, str40M,
    { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60, playerHitPercent = 8, playerExpertisePercent = 6.5 },
    nil, "Chest", physTotals(850, 58, 22, 8, 6.5)) == "NOT_UPGRADE",
    "E. Golden Physical: Enhancement +1% Crit vs +40 Str => NOT_UPGRADE")
  check(V.evaluate(
    { "Agi30", "Leather", "220 Armor", "+30 Agility" },
    { "Str15", "Leather", "220 Armor", "+15 Strength" },
    { class = "DRUID", weightsKey = "feral_cat", context = "raid", level = 60, playerHitPercent = 8, playerExpertisePercent = 6.5 },
    nil, "Chest", physTotals(850, 48, 24, 8, 6.5)) == "UPGRADE",
    "E. Golden Physical: Feral Cat +30 Agi vs +15 Str => UPGRADE")
  check(V.evaluate(crit1M, agi45M,
    { class = "HUNTER", weightsKey = "beast_mastery", context = "raid", level = 60, playerHitPercent = 9 },
    nil, "Chest", physTotals(1050, 45, 22, 9, 0, { Strength = 60, Agility = 360, Stamina = 280, Intellect = 140, Spirit = 80, Armor = 3200 })) == "NOT_UPGRADE",
    "E. Golden Physical: BM Hunter +1% Crit vs +45 Agi => NOT_UPGRADE")
  check(V.evaluate(
    { "Hit1L", "Leather", "220 Armor", "Equip: Improves your chance to hit by 1%." },
    { "Agi40L", "Leather", "220 Armor", "+40 Agility" },
    { class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, playerHitPercent = 5, playerExpertisePercent = 6.5, playerWeaponSkill = 308 },
    nil, "Chest", physTotals(900, 52, 26, 5, 6.5)) == "NOT_UPGRADE",
    "E. Golden Physical: Combat Rogue +1% Hit vs +40 Agi => NOT_UPGRADE")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. PHASE 3 SLICE — TANK SURVIVABILITY COUNTERFACTUAL MODEL (WAR, PAL, BEAR)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local tankMod = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", {})
  check(type(tankMod) == "table", "F. Tank survivability model loads into golden matrix")
  local function tankTotals(hp, arm, def, dodge, parry, bc, bv)
    return {
      level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0, bonusDamage = 0, haste = 0,
      hpPerStamina = 15,
      stats = { Strength = 220, Agility = 140, Stamina = 480, Intellect = 40, Spirit = 60, Armor = arm },
      tank = {
        hpMax = hp, armor = arm, defense = def,
        dodge = dodge, parry = parry, blockChance = bc, blockValue = bv,
        hpPerStamina = 15, level = 60,
      },
    }
  end
  local stam1 = { "Stam1", "Plate", "600 Armor", "+21 Stamina" }
  local def15 = { "Def15", "Plate", "600 Armor", "+20 Stamina", "Equip: Increased Defense +15." }
  local bearStam1 = { "BearStam1", "Leather", "400 Armor", "+21 Stamina" }
  local bearDef15 = { "BearDef15", "Leather", "400 Armor", "+20 Stamina", "Equip: Increased Defense +15." }

  check(V.evaluate(stam1, def15,
    { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 },
    nil, "Chest", tankTotals(7200, 7500, 410, 12, 10, 15, 120)) == "NOT_UPGRADE",
    "F. Golden Tank: Prot Warrior +1 Stam vs +15 Def @410 => NOT_UPGRADE")
  check(V.evaluate(def15, stam1,
    { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 },
    nil, "Chest", tankTotals(7200, 7500, 410, 12, 10, 15, 120)) == "UPGRADE",
    "F. Golden Tank: Prot Warrior +15 Def vs +1 Stam @410 => UPGRADE")
  check(V.evaluate(stam1, def15,
    { class = "PALADIN", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 },
    nil, "Chest", tankTotals(7000, 7200, 410, 11, 10, 16, 110)) == "NOT_UPGRADE",
    "F. Golden Tank: Prot Paladin +1 Stam vs +15 Def @410 => NOT_UPGRADE")
  check(V.evaluate(bearStam1, bearDef15,
    { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60, playerDefense = 420 },
    nil, "Chest", tankTotals(8500, 9000, 420, 22, 0, 0, 0)) == "NOT_UPGRADE",
    "F. Golden Tank: Feral Bear +1 Stam vs +15 Def @420 => NOT_UPGRADE")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- G. PHASE 3 SLICE — CASTER DPS COUNTERFACTUAL MODEL (SHAM, DRU, MAGE, LOCK, PRI)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local casterMod = assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", {})
  check(type(casterMod) == "table", "G. Caster DPS model loads into golden matrix")
  local function casterTotals(sp, crit, hit, haste)
    return {
      level = 60, pool = 6500, regenCasting = 40,
      crit = crit, bonusHealing = 0, bonusDamage = sp, haste = haste or 0,
      stats = { Strength = 40, Agility = 50, Stamina = 260, Intellect = 360, Spirit = 210, Armor = 900 },
      caster = { spellPower = sp, crit = crit, hit = hit or 16, haste = haste or 0, level = 60 },
    }
  end
  local crit1M  = { "Crit1M",  "Mail",    "350 Armor", "Equip: Improves your chance to get a critical strike with spells by 1%." }
  local sp45M   = { "SP45M",   "Mail",    "350 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 45." }
  local sp21L   = { "SP21L",   "Leather", "200 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
  local sp20c2L = { "SP20C2L", "Leather", "200 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 20.", "Equip: Improves your chance to get a critical strike with spells by 2%." }
  local sp21C   = { "SP21C",   "Cloth",   "120 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 21." }
  local sp20c2C = { "SP20C2C", "Cloth",   "120 Armor", "Equip: Increases damage and healing done by magical spells and effects by up to 20.", "Equip: Improves your chance to get a critical strike with spells by 2%." }

  check(V.evaluate(crit1M, sp45M,
    { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, playerHit = 16 },
    nil, "Chest", casterTotals(400, 15, 16, 0)) == "NOT_UPGRADE",
    "G. Golden Caster: Elemental Shaman +1% Crit vs +45 SP => NOT_UPGRADE")
  check(V.evaluate(sp45M, crit1M,
    { class = "SHAMAN", weightsKey = "elemental", context = "raid", level = 60, playerHit = 16 },
    nil, "Chest", casterTotals(400, 15, 16, 0)) == "UPGRADE",
    "G. Golden Caster: Elemental Shaman +45 SP vs +1% Crit => UPGRADE")
  check(V.evaluate(sp21L, sp20c2L,
    { class = "DRUID", weightsKey = "balance", context = "raid", level = 60, playerHit = 16 },
    nil, "Chest", casterTotals(400, 15, 16, 0)) == "NOT_UPGRADE",
    "G. Golden Caster: Balance Druid +1 SP vs +2% Crit => NOT_UPGRADE")
  check(V.evaluate(sp21C, sp20c2C,
    { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, playerHit = 16 },
    nil, "Chest", casterTotals(400, 15, 16, 0)) == "NOT_UPGRADE",
    "G. Golden Caster: Fire Mage +1 SP vs +2% Crit => NOT_UPGRADE")
  check(V.evaluate(sp21C, sp20c2C,
    { class = "WARLOCK", weightsKey = "destruction", context = "raid", level = 60, playerHit = 16 },
    nil, "Chest", casterTotals(400, 15, 16, 0)) == "NOT_UPGRADE",
    "G. Golden Caster: Destruction Warlock +1 SP vs +2% Crit => NOT_UPGRADE")
  check(V.evaluate(
    { "Shad30", "Cloth", "120 Armor", "Equip: Increases damage done by Shadow spells and effects by up to 30." },
    { "Crit1",  "Cloth", "120 Armor", "Equip: Improves your chance to get a critical strike with spells by 1%." },
    { class = "PRIEST", weightsKey = "shadow", context = "raid", level = 60, playerHit = 16 },
    nil, "Chest", casterTotals(400, 15, 16, 0)) == "UPGRADE",
    "G. Golden Caster: Shadow Priest +30 ShadowPower vs +1% Crit => UPGRADE")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- H. PHASE 3 SLICE — HEALER V2 COUNTERFACTUAL MODEL (PAL, SHAM, DRU, PRI)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local healMod = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", {})
  check(type(healMod) == "table", "H. Healer v2 model loads into golden matrix")
  local hTot = {
    level = 60, pool = 6200, regenCasting = 35,
    crit = 14.0, bonusHealing = 450, bonusDamage = 0, haste = 0,
    stats = { Strength = 50, Agility = 50, Stamina = 280, Intellect = 340, Spirit = 240, Armor = 1200 },
  }
  check(V.evaluate(
    { "Heal1P", "Plate", "500 Armor", "Equip: Increases healing done by spells and effects by up to 21." },
    { "Crit2P", "Plate", "500 Armor", "Equip: Increases healing done by spells and effects by up to 20.", "Equip: Improves your chance to get a critical strike with spells by 2%." },
    { class = "PALADIN", weightsKey = "holy", context = "raid", level = 60 },
    nil, "Chest", hTot) == "NOT_UPGRADE",
    "H. Golden Healer v2: Holy Paladin +1 Healing vs +2% Crit => NOT_UPGRADE")
  check(V.evaluate(
    { "Heal1M", "Mail", "350 Armor", "Equip: Increases healing done by spells and effects by up to 21." },
    { "Crit3M", "Mail", "350 Armor", "Equip: Increases healing done by spells and effects by up to 20.", "Equip: Improves your chance to get a critical strike with spells by 3%." },
    { class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60 },
    nil, "Chest", hTot) == "NOT_UPGRADE",
    "H. Golden Healer v2: Resto Shaman +1 Healing vs +3% Crit => NOT_UPGRADE")
  -- RE-PINNED (Batch 4 PR 6, B4-68 / C2-4 / D-05): Resto Druid uses Maxroll
  -- 2026-12-30 5-stat list (Spirit > Healing Power > MP5 > Intellect > Stamina);
  -- Crit is unranked, so +1 Healing vs +3% Crit is UPGRADE.
  check(V.evaluate(
    { "Heal1L", "Leather", "200 Armor", "Equip: Increases healing done by spells and effects by up to 21." },
    { "Crit3L", "Leather", "200 Armor", "Equip: Increases healing done by spells and effects by up to 20.", "Equip: Improves your chance to get a critical strike with spells by 3%." },
    { class = "DRUID", weightsKey = "resto", context = "raid", level = 60 },
    nil, "Chest", hTot) == "UPGRADE",
    "H. Golden Healer v2: Resto Druid +1 Healing vs +3% Crit => UPGRADE (Crit unranked)")
  check(V.evaluate(
    { "Heal1C", "Cloth", "120 Armor", "Equip: Increases healing done by spells and effects by up to 21." },
    { "Crit3C", "Cloth", "120 Armor", "Equip: Increases healing done by spells and effects by up to 20.", "Equip: Improves your chance to get a critical strike with spells by 3%." },
    { class = "PRIEST", weightsKey = "holy", context = "raid", level = 60 },
    nil, "Chest", hTot) == "NOT_UPGRADE",
    "H. Golden Healer v2: Holy Priest +1 Healing vs +3% Crit => NOT_UPGRADE")
end

if failed == 0 then
  print(string.format("all_class_golden_spec: %d check(s), 0 failed", checks))
  print("all_class_golden_spec: ok")
else
  print(string.format("all_class_golden_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
