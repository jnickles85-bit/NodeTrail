-- tank_arbitration_spec.lua — Phase 3 PR #2: Tank Survivability Counterfactual
-- Arbitration Model (MightiePack/Modules/Models/Tank.lua).
--
-- Pins:
--   A. Profile coverage (all 3 tank classes / 8 profiles) & exclusion of DPS/healers
--   B. Finite-difference survivability verdicts across Prot Warrior, Prot Paladin,
--      and Feral Bear (both T.judge and Verdict.evaluate)
--   C. 440 Defense crit-immunity breakpoint (margin drops cleanly above 440) &
--      antisymmetry on Prot Warrior +1 Stam vs +15 Defense
--   D. Fail-closed honesty: threat stats (SpellPower/Hit/Expertise/Crit) refused
--      as moves_unpriced; incomplete/secret totals refused; combat cache works
--   E. TEETH: T.ENABLED = false reverts Prot Warrior +1 Stam vs +15 Def back to TRADE_OFF
--
-- Run from the repo root:  lua5.1 tests/tank_arbitration_spec.lua

local here = (arg and arg[0] or "tests/tank_arbitration_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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

local pkg = {}
local physChunk = assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))
physChunk("MightiePack", pkg)
local tankChunk = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))
local T = tankChunk("MightiePack", pkg)
check(type(T) == "table" and pkg.Models.Tank == T, "setup: Tank model loads and attaches to pkg.Models")
check(type(V.models) == "table" and #V.models >= 2, "setup: Tank model registers alongside Physical on Verdict.models")
-- Card t_794d4051 (S2): the shipped stack also carries the threat model and
-- the Tank authority that prices a Protection paladin's armour pairs through
-- the two-axis gate. The authority module publishes itself on
-- Verdict.tankAuthority and reads pkg.Models.Tank / pkg.Models.Threat, so it
-- loads beside the models it calls.
local threatChunk = assert(loadfile(root .. "/MightiePack/Modules/Models/Threat.lua"))
local TH = threatChunk("MightiePack", pkg)
check(type(TH) == "table" and pkg.Models.Threat == TH, "setup: Threat model loads and attaches to pkg.Models")
local taChunk = assert(loadfile(root .. "/MightiePack/Modules/Models/TankAuthority.lua"))
local TA = taChunk("MightiePack", pkg)
check(type(TA) == "table" and pkg.Models.TankAuthority == TA and V.tankAuthority == TA,
  "setup: TankAuthority loads and publishes on Verdict.tankAuthority")
-- Card t_48df0c04: the Tank authority now owns all eight tank keys (PALADIN,
-- WARRIOR and DRUID bear). This spec pins the Tank model's own seams
-- (T.judge, the 4-arg arbitrateModel / modelVetoUpgrade paths through
-- evaluate) on the WARRIOR and FERAL BEAR fixtures, so those legs switch the
-- authority off (the documented control-run knob) with `legacy()`. The
-- authority's own PALADIN answers stay armed (B3) and its WARRIOR / DRUID
-- answers are pinned in touchstone_s3_tank_authority_rest_spec.lua sections J
-- and K.
local function legacy(fn)
  local saved = V.tankAuthority
  V.tankAuthority = nil
  local ok, err = pcall(fn)
  V.tankAuthority = saved
  if not ok then error(err, 0) end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. PROFILE COVERAGE (8 TANK PROFILES) & EXCLUSIONS
-- ═══════════════════════════════════════════════════════════════════════════════
local EXPECTED_TANK = {
  { "PALADIN", "prot" }, { "PALADIN", "prot_defensive" }, { "PALADIN", "prot_offensive" },
  { "WARRIOR", "prot" }, { "WARRIOR", "prot_defensive" }, { "WARRIOR", "prot_offensive" },
  { "DRUID",   "feral_bear" }, { "DRUID", "feral_bear_offensive" },
}
for _, pair in ipairs(EXPECTED_TANK) do
  check(T.applies({ class = pair[1], weightsKey = pair[2] }) == true,
    "A. Tank applies to " .. pair[1] .. "." .. pair[2])
end

local EXCLUDED = {
  { "PALADIN", "holy" }, { "PALADIN", "ret" },
  { "WARRIOR", "arms" }, { "WARRIOR", "fury" },
  { "DRUID", "feral_cat" }, { "DRUID", "balance" }, { "DRUID", "resto" },
  { "SHAMAN", "enhancement" }, { "SHAMAN", "elemental" }, { "SHAMAN", "resto" },
  { "ROGUE", "combat" }, { "HUNTER", "beast_mastery" }, { "MAGE", "fire" }, { "PRIEST", "holy" },
}
for _, pair in ipairs(EXCLUDED) do
  check(T.applies({ class = pair[1], weightsKey = pair[2] }) == false,
    "A. Tank excludes " .. pair[1] .. "." .. pair[2])
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. LIVE-STATS SURVIVABILITY VERDICTS (PROT WARRIOR, PROT PALADIN, FERAL BEAR)
-- ═══════════════════════════════════════════════════════════════════════════════
local function makeTankTotals(hpMax, armor, defense, dodge, parry, blockChance, blockValue, stats)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5, bonusHealing = 0, bonusDamage = 0, haste = 0,
    hpPerStamina = 15,
    stats = stats or { Strength = 220, Agility = 140, Stamina = 480, Intellect = 40, Spirit = 60, Armor = armor },
    tank = {
      hpMax = hpMax, armor = armor, defense = defense,
      dodge = dodge or 12, parry = parry or 10,
      blockChance = blockChance or 15, blockValue = blockValue or 120,
      hpPerStamina = 15, level = 60,
    },
  }
end

-- 1. Prot Warrior @410 Defense: +1 Stam vs +15 Defense => decisive NOT_UPGRADE (and reversed => UPGRADE)
do
  local sp = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 }
  local tot = makeTankTotals(7200, 7500, 410, 12, 10, 15, 120)
  local stam1 = { "Stam Chest", "Plate", "600 Armor", "+21 Stamina" }
  local def15 = { "Def Chest",  "Plate", "600 Armor", "+20 Stamina", "Equip: Increased Defense +15." }

  local vDown, rDown, dDown
  legacy(function() vDown, rDown, dDown = V.evaluate(stam1, def15, sp, nil, "Chest", tot) end)
  check(vDown == "NOT_UPGRADE",
    "B1. Prot Warrior +1 Stam vs +15 Def @410 => decisive NOT_UPGRADE (authority off: the 4-arg Tank seam; got "
      .. tostring(vDown) .. ": " .. tostring(rDown) .. ")")
  check(type(dDown) == "table" and type(dDown.arbitration) == "table"
      and dDown.arbitration.model == "tank",
    "B1. Prot Warrior detail carries tank arbitration record")

  local vUp, rUp
  legacy(function() vUp, rUp = V.evaluate(def15, stam1, sp, nil, "Chest", tot) end)
  check(vUp == "UPGRADE",
    "B1. Prot Warrior reversed (+15 Def vs +1 Stam @410) => decisive UPGRADE (got "
      .. tostring(vUp) .. ": " .. tostring(rUp) .. ")")
end

-- 2. Prot Warrior @455 Defense (over 440 cap): +30 Stam vs +10 Defense => decisive UPGRADE (health wins!)
do
  local sp = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 455 }
  local tot = makeTankTotals(7200, 7500, 455, 14, 12, 16, 130)
  local bigStam = { "Titan Chest", "Plate", "600 Armor", "+50 Stamina" }
  local smallDef = { "Def10 Chest", "Plate", "600 Armor", "+20 Stamina", "Equip: Increased Defense +10." }
  local vOver, rOver
  legacy(function() vOver, rOver = V.evaluate(bigStam, smallDef, sp, nil, "Chest", tot) end)
  check(vOver == "UPGRADE",
    "B2. Prot Warrior @455 (over 440 cap) +30 Stam vs +10 Def => UPGRADE (got "
      .. tostring(vOver) .. ": " .. tostring(rOver) .. ")")
end

-- 3. Prot Paladin @410 Defense: +1 Stam vs +15 Def => NOT_UPGRADE; +24 SP vs +10 Def => stays TRADE_OFF!
do
  local spDef = { class = "PALADIN", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 }
  local spBal = { class = "PALADIN", weightsKey = "prot", context = "raid", level = 60, playerDefense = 410 }
  local tot = makeTankTotals(7000, 7200, 410, 11, 10, 16, 110)

  local stam1 = { "Stam Plate", "Plate", "600 Armor", "+21 Stamina" }
  local def15 = { "Def Plate",  "Plate", "600 Armor", "+20 Stamina", "Equip: Increased Defense +15." }
  local vPP = V.evaluate(stam1, def15, spDef, nil, "Chest", tot)
  check(vPP == "NOT_UPGRADE", "B3. Prot Paladin +1 Stam vs +15 Def @410 => NOT_UPGRADE (got " .. tostring(vPP) .. ")")

  -- Card t_794d4051 (S2): this Prot paladin / "prot" pair is the Tank
  -- authority's now. The control run (Verdict.tankAuthority = nil) is the
  -- base answer the pre-S2 ladder gave: TRADE_OFF ("threat stat refused").
  -- The authority prices BOTH axes — the survival axis under AM1 (the Seal
  -- of Fury absorb prices the +24 spell damage, so it is no longer refused)
  -- and the A7(b) threat axis (+2.4%, positive) — and the Balanced gate's
  -- rule is "survival promotes; a decisive threat loss vetoes" — survival is
  -- a decisive LOSS here (-1.3%), so the answer is NOT_UPGRADE with the
  -- net-loss clause.
  local spPlate  = { "Spell Plate", "Plate", "600 Armor", "+15 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 24." }
  local defPlate = { "Wall Plate",  "Plate", "600 Armor", "+15 Stamina", "Equip: Increased Defense +10." }
  local savedTA = V.tankAuthority
  V.tankAuthority = nil
  local vThreatBase, rThreatBase = V.evaluate(spPlate, defPlate, spBal, nil, "Chest", tot)
  V.tankAuthority = savedTA
  check(vThreatBase == "TRADE_OFF",
    "B3. control (authority off): Prot Paladin +24 SP vs +10 Def is the base TRADE_OFF (got "
      .. tostring(vThreatBase) .. ": " .. tostring(rThreatBase) .. ")")
  local vThreat, rThreat, dThreat = V.evaluate(spPlate, defPlate, spBal, nil, "Chest", tot)
  check(vThreat == "NOT_UPGRADE",
    "B3. Prot Paladin +24 SP vs +10 Def is NOT_UPGRADE under the Tank authority (got "
      .. tostring(vThreat) .. ": " .. tostring(rThreat) .. ")")
  -- Phase 1B re-pin (Hammer removal + Holy Strike 2.4x normalization / rank curve / holy = true): survival -1.4% · threat +1.7%.
  check(rThreat == "net loss (survival -1.4% · threat +1.7%)",
    "B3. the reason is the posture gate's clause (got " .. tostring(rThreat) .. ")")
  check(type(dThreat) == "table" and type(dThreat.tankAuthority) == "table"
      and dThreat.tankAuthority.posture == "balanced"
      and dThreat.tankAuthority.survival.state == "neg"
      and dThreat.tankAuthority.threat.state == "pos",
    "B3. the authority detail records Balanced, survival neg, threat pos")
end

-- 4. Feral Bear @420 Defense: +1 Stam vs +15 Def => NOT_UPGRADE; big Armor gain beats tiny Stam loss => UPGRADE
do
  local sp = { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60, playerDefense = 420 }
  local tot = makeTankTotals(8500, 9000, 420, 22, 0, 0, 0,
    { Strength = 180, Agility = 220, Stamina = 560, Intellect = 100, Spirit = 110, Armor = 9000 })

  local vBearDef
  legacy(function()
    vBearDef = V.evaluate(
      { "Bear Stam", "Leather", "400 Armor", "+21 Stamina" },
      { "Bear Def",  "Leather", "400 Armor", "+20 Stamina", "Equip: Increased Defense +15." },
      sp, nil, "Chest", tot)
  end)
  check(vBearDef == "NOT_UPGRADE",
    "B4. Feral Bear +1 Stam vs +15 Def @420 => NOT_UPGRADE (authority off: the 4-arg Tank seam; got "
      .. tostring(vBearDef) .. ")")

  -- Pure judge: +600 Armor vs +2 Stamina -> Armor clearly wins on Bear EH!
  local rBearArm = T.judge({ Armor = 600 }, { Stamina = 2 }, sp, tot)
  check(type(rBearArm) == "table" and rBearArm.state == "UPGRADE" and rBearArm.driving == "armor",
    "B4. Feral Bear +600 Armor vs +2 Stamina => UPGRADE driven by armor (got "
      .. tostring(rBearArm and rBearArm.state) .. " / " .. tostring(rBearArm and rBearArm.driving) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. 440 DEFENSE CRIT-IMMUNITY BREAKPOINT PHYSICS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local spBelow = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 }
  local spAbove = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 445 }
  local totBelow = makeTankTotals(7200, 7500, 410, 12, 10, 15, 120)
  local totAbove = makeTankTotals(7200, 7500, 445, 12, 10, 15, 120)

  local rBelow = T.judge({ Defense = 15 }, {}, spBelow, totBelow)
  local rAbove = T.judge({ Defense = 15 }, {}, spAbove, totAbove)
  check(type(rBelow) == "table" and type(rAbove) == "table" and rBelow.margin > rAbove.margin * 1.4,
    "C. +15 Defense below 440 cap (" .. tostring(rBelow and rBelow.margin)
      .. ") has much higher value than above 440 (" .. tostring(rAbove and rAbove.margin) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. FAIL-CLOSED HONESTY & FOREVER CLIENT GUARDS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sp = { class = "PALADIN", weightsKey = "prot", context = "raid", level = 60, playerDefense = 410 }
  local bearSp = { class = "DRUID", weightsKey = "feral_bear", context = "raid", level = 60, playerDefense = 420 }
  local tot = makeTankTotals(7000, 7200, 410, 11, 10, 16, 110)

  local rSp, _, cSp = T.judge({ SpellPower = 24 }, { Defense = 10 }, sp, tot)
  check(rSp == nil and cSp == "moves_unpriced", "D1. SpellPower refused as moves_unpriced")

  local rHit, _, cHit = T.judge({ Hit = 10 }, { Defense = 10 }, sp, tot)
  check(rHit == nil and cHit == "moves_unpriced", "D2. Hit refused as moves_unpriced")

  local rParry, _, cParry = T.judge({ Parry = 15 }, { Stamina = 10 }, bearSp, tot)
  check(rParry == nil and cParry == "moves_unpriced", "D3. Bear refuses Parry as moves_unpriced")

  local rInc, _, cInc = T.judge({ Defense = 15 }, { Stamina = 1 }, sp, { level = 60, stats = { Stamina = 480 } })
  check(rInc == nil and cInc == "incomplete_totals", "D4. Missing tank totals fails closed as incomplete_totals")

  local rSec, _, cSec = T.judge({ Defense = 15 }, { Stamina = 1 }, sp, { secret = true })
  check(rSec == nil and cSec == "secret_totals", "D5. Secret totals fails closed as secret_totals")

  -- ReadTotals live reader + combat cache + secret screening
  _G.InCombatLockdown = function() return false end
  _G.UnitHealthMax = function() return 7400 end
  _G.UnitArmor = function() return 500, 7800 end
  _G.UnitDefense = function() return 300, 115 end
  _G.GetDodgeChance = function() return 13.5 end
  _G.GetParryChance = function() return 11.0 end
  _G.GetBlockChance = function() return 16.5 end
  _G.GetShieldBlock = function() return 125 end
  _G.UnitHPPerStamina = function() return 15 end
  _G.issecretvalue = function() return false end
  T._cachedTank = nil
  local snap = T.ReadTotals(sp)
  check(type(snap) == "table" and snap.hpMax == 7400 and snap.armor == 7800
      and snap.defense == 415 and snap.dodge == 13.5 and snap.parry == 11.0
      and snap.blockChance == 16.5 and snap.blockValue == 125,
    "D6. ReadTotals captures live out-of-combat HP, Armor, Defense, Dodge, Parry, Block")

  _G.InCombatLockdown = function() return true end
  _G.UnitHealthMax = function() error("should not be called in combat") end
  check(T.ReadTotals(sp) == snap, "D7. ReadTotals returns cached snapshot during combat lockdown")

  _G.InCombatLockdown = function() return false end
  _G.UnitHealthMax = function() return 9999 end
  _G.issecretvalue = function(v) return v == 9999 end
  check(T.ReadTotals(sp) == nil, "D8. ReadTotals fails closed on secret HP value")

  -- Audit F10: the Verdict defense-skill read used num() alone, so a
  -- secret value passed as a healthy number and satisfied the
  -- REQUIRED defense field. Screened, it falls through to the
  -- UnitDefense shapes — and to no snapshot when none answer.
  _G.UnitHealthMax = function() return 7400 end
  _G.issecretvalue = function(v) return v == 9999 end
  local realDefenseSkill = V.playerDefenseSkill
  V.playerDefenseSkill = function() return 9999 end
  _G.UnitDefense = nil
  T._cachedTank = nil
  check(T.ReadTotals(sp) == nil,
    "D9. ReadTotals refuses a secret defense skill with no fallback read")
  _G.UnitDefense = function() return 300, 115 end
  T._cachedTank = nil
  local snapDef = T.ReadTotals(sp)
  check(type(snapDef) == "table" and snapDef.defense == 415,
    "D10. A secret defense skill falls back to UnitDefense (got "
      .. tostring(type(snapDef) == "table" and snapDef.defense or nil) .. ")")
  V.playerDefenseSkill = realDefenseSkill
  _G.issecretvalue = function() return false end
  _G.UnitHealthMax = nil
  _G.UnitArmor = nil
  _G.UnitDefense = nil
  _G.GetDodgeChance = nil
  _G.GetParryChance = nil
  _G.GetBlockChance = nil
  _G.GetShieldBlock = nil
  _G.UnitHPPerStamina = nil
  T._cachedTank = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. TEETH: disabling Tank model reverts Prot Warrior verdict back to TRADE_OFF
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sp = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60, playerDefense = 410 }
  local tot = makeTankTotals(7200, 7500, 410, 12, 10, 15, 120)
  local stam1 = { "Stam Chest", "Plate", "600 Armor", "+21 Stamina" }
  local def15 = { "Def Chest",  "Plate", "600 Armor", "+20 Stamina", "Equip: Increased Defense +15." }

  T.ENABLED = false
  local vOff
  legacy(function() vOff = V.evaluate(stam1, def15, sp, nil, "Chest", tot) end)
  T.ENABLED = true
  local vOn
  legacy(function() vOn = V.evaluate(stam1, def15, sp, nil, "Chest", tot) end)
  check(vOff == "TRADE_OFF" and vOn == "NOT_UPGRADE",
    "E. TEETH: T.ENABLED=false reverts Prot Warrior to TRADE_OFF (" .. tostring(vOff) .. "), true => " .. tostring(vOn))
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. F-13: NaN spec.playerDefense is ignored instead of poisoning totals
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local spNan = { class = "WARRIOR", weightsKey = "prot_defensive", context = "raid", level = 60,
    playerDefense = 0 / 0 }
  local tot = makeTankTotals(7200, 7500, 410, 12, 10, 15, 120)
  local j = T.judge({ Stamina = 20 }, {}, spNan, tot)
  check(type(j) == "table" and j.margin == j.margin and j.margin > 0,
    "F/F-13. NaN spec.playerDefense ignored cleanly")
end

if failed == 0 then
  print(string.format("tank_arbitration_spec: %d check(s), 0 failed", checks))
  print("tank_arbitration_spec: ok")
else
  print(string.format("tank_arbitration_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
