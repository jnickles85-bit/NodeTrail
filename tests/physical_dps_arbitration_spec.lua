-- physical_dps_arbitration_spec.lua — Phase 3 PR #1: Physical DPS Counterfactual
-- Arbitration Model (MightiePack/Modules/Models/Physical.lua + Verdict.models seam).
--
-- Pins:
--   A. Profile coverage (all 6 physical classes / 11 profiles) & exclusion of tanks/casters/healers
--   B. Finite-difference verdicts across Warrior, Ret Paladin, Enhancement Shaman,
--      Feral Cat Druid, Combat Rogue, and BM Hunter (both P.judge and Verdict.evaluate)
--   C. Cap breakpoints (2H Hit stops at 8%; DW Rogue Hit keeps value past 8%) & context flip
--   D. Fail-closed honesty: unpriced stats (SpellPower/Intellect), incomplete totals,
--      secret values, combat cache
--   E. TEETH: toggling P.ENABLED = false reverts Verdict.evaluate back to order-only TRADE_OFF
--
-- Run from the repo root:  lua5.1 tests/physical_dps_arbitration_spec.lua

local here = (arg and arg[0] or "tests/physical_dps_arbitration_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
local P = physChunk("MightiePack", pkg)
check(type(P) == "table" and pkg.Models.Physical == P, "setup: Physical model loads and attaches to pkg.Models")
check(type(V.models) == "table" and #V.models >= 1, "setup: Physical model registers on Verdict.models")

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. PROFILE COVERAGE (11 PHYSICAL DPS PROFILES) & EXCLUSIONS
-- ═══════════════════════════════════════════════════════════════════════════════
local EXPECTED_PHYS = {
  { "WARRIOR", "arms" }, { "WARRIOR", "fury" },
  { "PALADIN", "ret" },
  { "SHAMAN", "enhancement" },
  { "DRUID", "feral_cat" },
  { "ROGUE", "assassination" }, { "ROGUE", "combat" }, { "ROGUE", "subtlety" },
  { "HUNTER", "beast_mastery" }, { "HUNTER", "marksmanship" }, { "HUNTER", "survival" },
}
for _, pair in ipairs(EXPECTED_PHYS) do
  check(P.applies({ class = pair[1], weightsKey = pair[2] }) == true,
    "A. Physical applies to " .. pair[1] .. "." .. pair[2])
end

local EXCLUDED = {
  { "PALADIN", "holy" }, { "PALADIN", "prot" }, { "PALADIN", "prot_defensive" },
  { "WARRIOR", "prot" }, { "WARRIOR", "prot_defensive" },
  { "SHAMAN", "elemental" }, { "SHAMAN", "resto" },
  { "DRUID", "balance" }, { "DRUID", "feral_bear" }, { "DRUID", "resto" },
  { "MAGE", "fire" }, { "WARLOCK", "destruction" }, { "PRIEST", "shadow" }, { "PRIEST", "holy" },
}
for _, pair in ipairs(EXCLUDED) do
  check(P.applies({ class = pair[1], weightsKey = pair[2] }) == false,
    "A. Physical excludes " .. pair[1] .. "." .. pair[2])
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. LIVE-STATS COUNTERFACTUAL VERDICTS ACROSS ALL 6 PHYSICAL CLASSES
-- ═══════════════════════════════════════════════════════════════════════════════
local function makeTotals(ap, wdps, crit, hit, exp, stats)
  return {
    level = 60, pool = 0, regenCasting = 0, crit = 5.0, bonusHealing = 0, bonusDamage = 0, haste = 0,
    stats = stats or { Strength = 320, Agility = 180, Stamina = 350, Intellect = 40, Spirit = 60, Armor = 4500 },
    physical = {
      attackPower = ap, weaponDps = wdps, crit = crit,
      hit = hit or 8, expertise = exp or 6.5, haste = 0, level = 60,
    },
  }
end

-- 1. Fury Warrior: +1% Crit vs +40 Strength (+80 AP) -> decisive NOT_UPGRADE (and reversed -> UPGRADE)
do
  local sp = { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60,
    playerHitPercent = 9, playerWeaponSkill = 305 }
  local tot = makeTotals(900, 55, 25, 9, 6.5)
  local critItem = { "Crit Plate", "Plate", "500 Armor", "Equip: Improves your chance to get a critical strike by 1%." }
  local strItem  = { "Str Plate",  "Plate", "500 Armor", "+40 Strength" }

  local vDown, rDown, dDown = V.evaluate(critItem, strItem, sp, nil, "Chest", tot)
  check(vDown == "NOT_UPGRADE",
    "B1. Fury +1% Crit vs +40 Str => decisive NOT_UPGRADE (got " .. tostring(vDown) .. ": " .. tostring(rDown) .. ")")
  check(type(dDown) == "table" and type(dDown.arbitration) == "table"
      and dDown.arbitration.model == "physical" and dDown.arbitration.driving == "attack power",
    "B1. Fury detail carries physical arbitration driven by attack power")

  local vUp, rUp = V.evaluate(strItem, critItem, sp, nil, "Chest", tot)
  check(vUp == "UPGRADE",
    "B1. Fury reversed (+40 Str vs +1% Crit) => UPGRADE (got " .. tostring(vUp) .. ": " .. tostring(rUp) .. ")")
end

-- 2. Ret Paladin: Hit below cap vs Strength (decisive UPGRADE, decisive NOT_UPGRADE, honest SIDEGRADE)
do
  local sp = { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60,
    playerHitPercent = 5, playerExpertisePercent = 6.5 }
  local tot = makeTotals(800, 60, 20, 5, 6.5)

  -- +2% Hit vs +5 Strength -> Hit (+2.06%) clearly beats 10 AP (-0.6%)
  local vHitWin = V.evaluate(
    { "Hit Plate", "Plate", "500 Armor", "Equip: Improves your chance to hit by 2%." },
    { "Str5 Plate", "Plate", "500 Armor", "+5 Strength" }, sp, nil, "Chest", tot)
  check(vHitWin == "UPGRADE", "B2. Ret Paladin +2% Hit (at 5%) vs +5 Str => UPGRADE (got " .. tostring(vHitWin) .. ")")

  -- +1% Hit vs +35 Strength -> 70 AP (+4.2%) clearly beats +1% Hit (+1.03%)
  local vStrWin = V.evaluate(
    { "Hit1 Plate", "Plate", "500 Armor", "Equip: Improves your chance to hit by 1%." },
    { "Str35 Plate", "Plate", "500 Armor", "+35 Strength" }, sp, nil, "Chest", tot)
  check(vStrWin == "NOT_UPGRADE", "B2. Ret Paladin +1% Hit (at 5%) vs +35 Str => NOT_UPGRADE (got " .. tostring(vStrWin) .. ")")

  -- Close call: +2% Hit (+2.06%) vs +18 Strength (+36 AP, ~+2.19%) -> honest SIDEGRADE / TRADE_OFF
  local vClose, rClose = V.evaluate(
    { "Hit2 Plate", "Plate", "500 Armor", "Equip: Improves your chance to hit by 2%." },
    { "Str18 Plate", "Plate", "500 Armor", "+18 Strength" }, sp, nil, "Chest", tot)
  check(vClose == "TRADE_OFF" and type(rClose) == "string" and rClose:find("under the band", 1, true) ~= nil,
    "B2. Ret Paladin close +2% Hit vs +18 Str => honest under-the-band TRADE_OFF (got "
      .. tostring(vClose) .. ": " .. tostring(rClose) .. ")")
end

-- 3. Enhancement Shaman: +1% Crit vs +40 Strength -> decisive NOT_UPGRADE
do
  local sp = { class = "SHAMAN", weightsKey = "enhancement", context = "raid", level = 60,
    playerHitPercent = 8, playerExpertisePercent = 6.5 }
  local tot = makeTotals(850, 58, 22, 8, 6.5)
  local vEnh = V.evaluate(
    { "Crit Mail", "Mail", "350 Armor", "Equip: Improves your chance to get a critical strike by 1%." },
    { "Str Mail",  "Mail", "350 Armor", "+40 Strength" }, sp, nil, "Chest", tot)
  check(vEnh == "NOT_UPGRADE", "B3. Enh Shaman +1% Crit vs +40 Str => NOT_UPGRADE (got " .. tostring(vEnh) .. ")")
end

-- 4. Feral Cat Druid: resolves the same-tier Agility vs Strength tie cleanly!
do
  local sp = { class = "DRUID", weightsKey = "feral_cat", context = "raid", level = 60,
    playerHitPercent = 8, playerExpertisePercent = 6.5 }
  local tot = makeTotals(850, 48, 24, 8, 6.5)

  -- +25 Agi / +5 Str (+35 AP, +1.25% Crit) vs +10 Agi / +30 Str (+70 AP, +0.5% Crit): -35 AP outweighs +0.75% Crit
  local vCatDown = V.evaluate(
    { "Agi Vest", "Leather", "220 Armor", "+25 Agility", "+5 Strength" },
    { "Str Vest", "Leather", "220 Armor", "+10 Agility", "+30 Strength" }, sp, nil, "Chest", tot)
  check(vCatDown == "NOT_UPGRADE",
    "B4. Feral Cat (+25 Agi/+5 Str vs +10 Agi/+30 Str) resolves tie => NOT_UPGRADE (got " .. tostring(vCatDown) .. ")")

  -- +30 Agi (+30 AP, +1.5% Crit) vs +15 Str (+30 AP, 0% Crit): equal AP, +1.5% Crit wins!
  local vCatUp = V.evaluate(
    { "Agi30 Vest", "Leather", "220 Armor", "+30 Agility" },
    { "Str15 Vest", "Leather", "220 Armor", "+15 Strength" }, sp, nil, "Chest", tot)
  check(vCatUp == "UPGRADE",
    "B4. Feral Cat (+30 Agi vs +15 Str) resolves tie => UPGRADE (got " .. tostring(vCatUp) .. ")")
end

-- 5. BM Hunter: Ranged AP (2 RAP/Agi) + Ranged Crit (1/53): +1% Crit vs +45 Agi => decisive NOT_UPGRADE
do
  local sp = { class = "HUNTER", weightsKey = "beast_mastery", context = "raid", level = 60,
    playerHitPercent = 9 }
  local tot = makeTotals(1050, 45, 22, 9, 0, { Strength = 60, Agility = 360, Stamina = 280, Intellect = 140, Spirit = 80, Armor = 3200 })
  local vHunt, rHunt = V.evaluate(
    { "Crit Mail", "Mail", "350 Armor", "Equip: Improves your chance to get a critical strike by 1%." },
    { "Agi Mail",  "Mail", "350 Armor", "+45 Agility" }, sp, nil, "Chest", tot)
  check(vHunt == "NOT_UPGRADE",
    "B5. BM Hunter +1% Crit vs +45 Agi => NOT_UPGRADE (got " .. tostring(vHunt) .. ": " .. tostring(rHunt) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. CAP BREAKPOINTS (2H vs DUAL-WIELD) & CONTEXT FLIP
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- 2H Arms Warrior: at 8% Hit in Raid, extra +2% Hit yields 0.0% margin!
  local armsSp = { class = "WARRIOR", weightsKey = "arms", context = "raid", level = 60, playerHitPercent = 8 }
  local tot8 = makeTotals(900, 60, 22, 8, 6.5)
  local resArms = P.judge({ Hit = 20 }, {}, armsSp, tot8)
  check(type(resArms) == "table" and math.abs(resArms.margin) < 0.0001 and resArms.state == "SIDEGRADE",
    "C1. 2H Arms at 8% Hit gets 0% margin from extra +2% Hit (got " .. tostring(resArms and resArms.margin) .. ")")

  -- Dual-Wield Combat Rogue at 8% Hit STILL gains white-swing DPS from +2% Hit (> 0.9%)!
  local rogSp = { class = "ROGUE", weightsKey = "combat", context = "raid", level = 60, playerHitPercent = 8 }
  local resRog = P.judge({ Hit = 20 }, {}, rogSp, tot8)
  check(type(resRog) == "table" and resRog.margin > 0.008,
    "C2. DW Combat Rogue at 8% Hit still gains positive white-hit margin (got "
      .. tostring(resRog and resRog.margin) .. ")")

  -- Context flip: Arms at 5% Hit, +2% Hit vs +12 Str (+24 AP, ~-1.4%):
  -- Raid (8% cap): +2.06% Hit beats -1.4% AP? Use +2% Hit vs +8 Str (~-0.95%) -> Raid UPGRADE, Leveling (5% cap!) NOT_UPGRADE? Wait: -0.95% is under 1% floor; use +3% Hit vs +14 Str (~-1.6%):
  -- Raid: +3.1% Hit - 1.6% AP = +1.5% (UPGRADE); Leveling (already capped at 5%!): 0% Hit - 1.6% AP = -1.6% (NOT_UPGRADE)!
  local armsFlipSp = { class = "WARRIOR", weightsKey = "arms", context = "raid", level = 60, playerHitPercent = 5 }
  local tot5 = makeTotals(900, 60, 22, 5, 6.5)
  local resFlip = P.judge({ Hit = 30 }, { Strength = 14 }, armsFlipSp, tot5)
  check(type(resFlip) == "table" and resFlip.state == "UPGRADE"
      and type(resFlip.flip) == "table" and resFlip.flip.context == "leveling"
      and resFlip.flip.state == "NOT_UPGRADE",
    "C3. Context flip detected: Raid UPGRADE flips to Leveling NOT_UPGRADE (got "
      .. tostring(resFlip and resFlip.state) .. ", flip=" .. tostring(resFlip and resFlip.flip and resFlip.flip.context) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. FAIL-CLOSED HONESTY & FOREVER CLIENT GUARDS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local retSp = { class = "PALADIN", weightsKey = "ret", context = "raid", level = 60, playerHitPercent = 8 }
  local tot = makeTotals(800, 60, 20, 8, 6.5)

  -- Dec 24, 2026 (Ret spell channel): SpellPower is PRICED for Ret now -- the
  -- SoR/JoR/Holy Strike component prices it on armour pairs too, so a pair
  -- moving it is judged, never refused. A word the model still has no term
  -- for (Spirit) refuses cleanly, never drops it silently.
  local rSp = P.judge({ Strength = 20 }, { SpellPower = 35 }, retSp, tot)
  check(type(rSp) == "table" and type(rSp.margin) == "number",
    "D1. Ret pair moving SpellPower is judged (the spell channel), not refused (got "
      .. tostring(rSp and rSp.margin) .. ")")
  local rUnp, _, cUnp = P.judge({ Strength = 20 }, { Spirit = 10 }, retSp, tot)
  check(rUnp == nil and cUnp == "moves_unpriced",
    "D1. Ret pair moving an unpriced word (Spirit) refused as moves_unpriced (got " .. tostring(cUnp) .. ")")

  -- Incomplete totals (no totals.physical and no live WoW APIs) -> fails closed
  local rInc, _, cInc = P.judge({ Strength = 20 }, { Crit = 14 }, retSp, { level = 60, stats = { Strength = 300 } })
  check(rInc == nil and cInc == "incomplete_totals",
    "D2. Missing physical totals fails closed as incomplete_totals (got " .. tostring(cInc) .. ")")

  -- Secret totals -> fails closed
  local rSec, _, cSec = P.judge({ Strength = 20 }, { Crit = 14 }, retSp, { secret = true })
  check(rSec == nil and cSec == "secret_totals",
    "D3. Secret totals fails closed as secret_totals (got " .. tostring(cSec) .. ")")

  -- ReadTotals live reader + combat cache + secret screening
  _G.InCombatLockdown = function() return false end
  _G.UnitAttackPower = function() return 800, 120, 0 end
  _G.GetCritChance = function() return 24.5 end
  _G.UnitDamage = function() return 180, 260 end
  _G.UnitAttackSpeed = function() return 2.6 end
  _G.issecretvalue = function() return false end
  P._cachedPhysical = nil
  local snap = P.ReadTotals(retSp)
  check(type(snap) == "table" and snap.attackPower == 920 and snap.crit == 24.5 and snap.weaponDps > 15,
    "D4. ReadTotals captures live out-of-combat AP, crit, and base weapon DPS")

  -- In combat: returns cached snapshot without calling combat-restricted APIs
  _G.InCombatLockdown = function() return true end
  _G.UnitAttackPower = function() error("should not be called in combat") end
  local combatSnap = P.ReadTotals(retSp)
  check(combatSnap == snap, "D5. ReadTotals returns cached snapshot during combat lockdown")

  -- Secret API return out of combat -> returns nil cleanly
  _G.InCombatLockdown = function() return false end
  _G.UnitAttackPower = function() return 999, 0, 0 end
  _G.issecretvalue = function(v) return v == 999 end
  check(P.ReadTotals(retSp) == nil, "D6. ReadTotals fails closed on secret AP value")

  -- Audit F10: the Verdict hit and expertise reads used num() alone,
  -- so a secret value passed as a healthy number and was cached in
  -- the snapshot while its screened siblings refused the read.
  _G.UnitAttackPower = function() return 800, 120, 0 end
  _G.issecretvalue = function(v) return v == 9999 end
  local realHit, realExpertise = V.playerHitPercent, V.playerExpertisePercent
  V.playerHitPercent = function() return 9999 end
  P._cachedPhysical = nil
  check(P.ReadTotals(retSp) == nil,
    "D7. ReadTotals fails closed on a secret hit value")
  V.playerHitPercent = realHit
  V.playerExpertisePercent = function() return 9999 end
  P._cachedPhysical = nil
  check(P.ReadTotals(retSp) == nil,
    "D8. ReadTotals fails closed on a secret expertise value")
  V.playerExpertisePercent = realExpertise
  _G.issecretvalue = function() return false end
  _G.UnitAttackPower = nil
  _G.GetCritChance = nil
  _G.UnitDamage = nil
  _G.UnitAttackSpeed = nil
  P._cachedPhysical = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- E. TEETH: disabling Physical model reverts Fury verdict back to TRADE_OFF
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sp = { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60,
    playerHitPercent = 9, playerWeaponSkill = 305 }
  local tot = makeTotals(900, 55, 25, 9, 6.5)
  local critItem = { "Crit Plate", "Plate", "500 Armor", "Equip: Improves your chance to get a critical strike by 1%." }
  local strItem  = { "Str Plate",  "Plate", "500 Armor", "+40 Strength" }

  P.ENABLED = false
  local vOff = V.evaluate(critItem, strItem, sp, nil, "Chest", tot)
  P.ENABLED = true
  local vOn = V.evaluate(critItem, strItem, sp, nil, "Chest", tot)
  check(vOff == "TRADE_OFF" and vOn == "NOT_UPGRADE",
    "E. TEETH: P.ENABLED=false reverts Fury to TRADE_OFF (" .. tostring(vOff) .. "), true => " .. tostring(vOn))
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- F. BATCH 1 REGRESSIONS (F-01, F-02, F-13, W-08)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- W-08: dungeon glancing is 30.0
  check(P.CONTEXTS.dungeon.glancing == 30.0,
    "F/W-08. dungeon glancing == 30.0 (got " .. tostring(P.CONTEXTS.dungeon.glancing) .. ")")

  -- F-01: prepareScorer baseM matches scoreDelta(nil) and scoreDelta({}) with eqIsDagger vs candIsDagger
  local spRog = { class = "ROGUE", weightsKey = "combat", context = "dungeon", level = 60 }
  local totRog = makeTotals(900, 50, 20, 6, 5)
  totRog.physical.weaponSpeed = 1.8
  local modeDagToSwd = { modeledWeapon = true, eqIsDagger = true, candIsDagger = false, isDagger = false }
  local sc = P.prepareScorer(spRog, totRog, modeDagToSwd)
  check(type(sc) == "table", "F/F-01. prepareScorer succeeds for dagger->sword mode")
  if type(sc) == "table" then
    local mNil = sc.scoreDelta(nil)
    local mEmpty = sc.scoreDelta({})
    local mCand = sc.scoreDelta({ Strength = 1 })
    check(math.abs(sc.baseM - mNil) < 1e-12 and math.abs(sc.baseM - mEmpty) < 1e-12,
      "F/F-01. baseM == scoreDelta(nil) == scoreDelta({}) (eq norm 1.7)")
    check(mCand > sc.baseM,
      "F/F-01. non-empty delta uses candidate norm speed (2.4 > 1.7) so mCand > baseM")
  end

  -- F-02: ReadTotals captures mhIsDagger from slot 16 link + GetItemInfoInstant, fails closed on secret
  local origLink = rawget(_G, "GetInventoryItemLink")
  local origInfo = rawget(_G, "GetItemInfoInstant")
  local origCItem = rawget(_G, "C_Item")
  _G.InCombatLockdown = function() return false end
  _G.issecretvalue = function(v) return v == "SECRET_LINK" end
  _G.UnitAttackPower = function() return 900, 0, 0 end
  _G.GetCritChance = function() return 20 end
  _G.UnitAttackSpeed = function() return 1.8, 1.8 end
  _G.UnitDamage = function() return 180, 180, 90, 90 end
  _G.C_Item = nil
  _G.GetInventoryItemLink = function(_, slot) return slot == 16 and "|Hitem:1234|h[Dagger]|h" or nil end
  _G.GetItemInfoInstant = function() return 1234, "Dagger", nil, "INVTYPE_WEAPON", 0, 2, 15 end
  P._cachedPhysical = nil
  local snapDag = P.ReadTotals(spRog)
  check(type(snapDag) == "table" and snapDag.mhIsDagger == true,
    "F/F-02. ReadTotals sets mhIsDagger = true for classID=2, subClassID=15")

  _G.GetItemInfoInstant = function() return 1235, "Sword", nil, "INVTYPE_WEAPON", 0, 2, 7 end
  P._cachedPhysical = nil
  local snapSwd = P.ReadTotals(spRog)
  check(type(snapSwd) == "table" and snapSwd.mhIsDagger == false,
    "F/F-02. ReadTotals sets mhIsDagger = false for classID=2, subClassID=7")

  -- OH buildWeaponCtx uses mhIsDagger for mhNormSpeed (1.7 vs 2.4)
  local scDagOH = P.prepareScorer(spRog, { level = 60, physical = snapDag },
    { modeledWeapon = true, weaponSlot = "oh" })
  local scSwdOH = P.prepareScorer(spRog, { level = 60, physical = snapSwd },
    { modeledWeapon = true, weaponSlot = "oh" })
  check(type(scDagOH) == "table" and type(scSwdOH) == "table" and scDagOH.baseM < scSwdOH.baseM,
    "F/F-02. OH scorer baseM is smaller with dagger MH (1.7 norm) than sword MH (2.4 norm)")

  _G.GetInventoryItemLink = function(_, slot) return slot == 16 and "SECRET_LINK" or nil end
  P._cachedPhysical = nil
  check(P.ReadTotals(spRog) == nil, "F/F-02. ReadTotals fails closed on secret slot 16 link")

  _G.GetInventoryItemLink = origLink
  _G.GetItemInfoInstant = origInfo
  _G.C_Item = origCItem
  _G.issecretvalue = function() return false end
  _G.UnitAttackPower = nil
  _G.GetCritChance = nil
  _G.UnitDamage = nil
  _G.UnitAttackSpeed = nil
  P._cachedPhysical = nil

  -- F-13: NaN playerHitPercent / playerExpertisePercent are ignored instead of poisoning totals
  local nan = 0 / 0
  local spNan = { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60,
    playerHitPercent = nan, playerExpertisePercent = nan }
  local jNan = P.judge({ Strength = 15 }, {}, spNan, makeTotals(900, 55, 25, 5, 2))
  check(type(jNan) == "table" and jNan.margin == jNan.margin and jNan.margin > 0,
    "F/F-13. NaN spec.playerHitPercent / playerExpertisePercent ignored cleanly")

  -- B4-11: ReadTotals fails closed when baseOnly <= 1 (does not double-count AP/14).
  local furySp = { class = "WARRIOR", weightsKey = "fury", context = "raid", level = 60 }
  _G.InCombatLockdown = function() return false end
  _G.issecretvalue = function() return false end
  _G.UnitLevel = function() return 60 end
  _G.UnitAttackPower = function() return 1400, 0, 0 end -- AP/14 = 100
  _G.GetCritChance = function() return 25.0 end
  _G.UnitAttackSpeed = function() return 2.5, 1.8 end
  _G.UnitDamage = function() return 100, 150, 40, 60 end -- MH totalDps 50 <= 100
  P._cachedPhysical = nil
  local snapBad = P.ReadTotals(furySp)
  check(snapBad == nil, "B4-11. ReadTotals fails closed when MH baseOnly <= 1")

  _G.UnitDamage = function() return 350, 450, 40, 60 end -- MH base 60 > 1, OH base <= 1
  P._cachedPhysical = nil
  local snapOhBad = P.ReadTotals(furySp)
  check(type(snapOhBad) == "table" and snapOhBad.ohWeaponDps == nil,
    "B4-11. ReadTotals refuses OH weaponDps when OH baseOnly <= 1")

  local hunterSp = { class = "HUNTER", weightsKey = "marksmanship", context = "raid", level = 60 }
  _G.UnitRangedAttackPower = function() return 1400, 0, 0 end -- AP/14 = 100
  _G.GetRangedCritChance = function() return 25.0 end
  _G.UnitRangedDamage = function() return 2.5, 100, 150 end -- totalDps 50 <= 100
  P._cachedPhysical = nil
  local snapRngBad = P.ReadTotals(hunterSp)
  check(snapRngBad == nil, "B4-11. ReadTotals fails closed when ranged baseOnly <= 1")

  _G.UnitAttackPower = nil
  _G.UnitRangedAttackPower = nil
  _G.GetCritChance = nil
  _G.GetRangedCritChance = nil
  _G.UnitAttackSpeed = nil
  _G.UnitDamage = nil
  _G.UnitRangedDamage = nil
  P._cachedPhysical = nil
end

if failed == 0 then
  print(string.format("physical_dps_arbitration_spec: %d check(s), 0 failed", checks))
  print("physical_dps_arbitration_spec: ok")
else
  print(string.format("physical_dps_arbitration_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
