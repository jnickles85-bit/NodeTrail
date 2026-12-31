-- healer_v2_arbitration_spec.lua — Phase 3 PR #4: Healer v2 Counterfactual
-- Arbitration Model (MightiePack/Modules/Models/Healer.lua) + Jia's Tank #2
-- fail-closed defense guard.
--
-- Pins:
--   A. Profile coverage (all 4 healer classes / 5 profiles) & exclusion of non-healers
--   B. Multi-class healing physics across Holy Paladin (Illumination 60% crit mana
--      refund), Resto Shaman, Resto Druid, Holy Priest (Spiritual Guidance + Meditation),
--      and Disc Priest (time-bound Haste vs mana-bound Raid), both H.judge & Verdict.evaluate.
--      Spirit prices ONLY from a measured totals.spiritSlope: unmeasured refuses.
--   C. Fail-closed honesty: unpriced stats refused; secret/incomplete totals never bypass
--      v1 decline; H.ReadTotals live reader + combat cache + issecretvalue screening;
--      Tank.ReadTotals fails closed (def=nil) when all three defense APIs are absent
--   D. TEETH: H.ENABLED = false reverts Holy Paladin +1 Healing vs +2% Crit to TRADE_OFF
--
-- Run from the repo root:  lua5.1 tests/healer_v2_arbitration_spec.lua

local here = (arg and arg[0] or "tests/healer_v2_arbitration_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
assert(loadfile(root .. "/MightiePack/Modules/Models/Physical.lua"))("MightiePack", pkg)
local T = assert(loadfile(root .. "/MightiePack/Modules/Models/Tank.lua"))("MightiePack", pkg)
assert(loadfile(root .. "/MightiePack/Modules/Models/Caster.lua"))("MightiePack", pkg)
local H = assert(loadfile(root .. "/MightiePack/Modules/Models/Healer.lua"))("MightiePack", pkg)
check(type(H) == "table" and pkg.Models.Healer == H, "setup: Healer v2 loads and attaches to pkg.Models")
check(type(V.models) == "table" and #V.models >= 4, "setup: Healer v2 registers as 4th model on Verdict.models")

local function makeHealerTotals(mana, bh, crit, haste, regen, intVal, level)
  return {
    level = level or 60,
    pool = mana,
    bonusHealing = bh,
    bonusDamage = 0,
    crit = crit,
    haste = haste or 0,
    regenCasting = regen or 35,
    stats = {
      Strength = 50, Agility = 50, Stamina = 280,
      Intellect = intVal or 340, Spirit = 240, Armor = 1200,
    },
  }
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. PROFILE COVERAGE & NON-HEALER EXCLUSION
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local healerSpecs = {
    { class = "PALADIN", weightsKey = "holy" },
    { class = "SHAMAN",  weightsKey = "resto" },
    { class = "DRUID",   weightsKey = "resto" },
    { class = "PRIEST",  weightsKey = "holy" },
    { class = "PRIEST",  weightsKey = "disc" },
  }
  for _, s in ipairs(healerSpecs) do
    check(H.applies(s) == true, "A. applies(" .. s.class .. "." .. s.weightsKey .. ") == true")
  end

  local nonHealers = {
    { class = "PALADIN", weightsKey = "prot" },
    { class = "PALADIN", weightsKey = "ret" },
    { class = "SHAMAN",  weightsKey = "elemental" },
    { class = "SHAMAN",  weightsKey = "enhancement" },
    { class = "DRUID",   weightsKey = "balance" },
    { class = "DRUID",   weightsKey = "feral_bear" },
    { class = "PRIEST",  weightsKey = "shadow" },
    { class = "MAGE",    weightsKey = "frost" },
    { class = "WARRIOR", weightsKey = "prot" },
    { class = "WARLOCK", weightsKey = "destruction" },
  }
  for _, s in ipairs(nonHealers) do
    check(H.applies(s) == false, "A. excludes non-healer " .. s.class .. "." .. s.weightsKey)
  end
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. MULTI-CLASS HEALER PHYSICS (H.judge + Verdict.evaluate via v1->v2 fallback)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local raidTot = makeHealerTotals(6200, 450, 14.0, 0, 35, 340, 60)

  -- 1. Holy Paladin: Illumination (70% crit mana refund) beats Resto Shaman Water Shield in Raid,
  --    and stays >2x Resto Shaman without Water Shield (waterShieldRank = 0).
  local hPalSp  = { class = "PALADIN", weightsKey = "holy",  context = "raid", level = 60 }
  local rShamSp = { class = "SHAMAN",  weightsKey = "resto", context = "raid", level = 60 }
  local rShamNoWsSp = { class = "SHAMAN", weightsKey = "resto", context = "raid", level = 60, waterShieldRank = 0 }
  local rPalCrit  = H.judge({ Crit = 28 }, {}, hPalSp,  raidTot)
  local rShamCrit = H.judge({ Crit = 28 }, {}, rShamSp, raidTot)
  local rShamNoWsCrit = H.judge({ Crit = 28 }, {}, rShamNoWsSp, raidTot)
  check(type(rPalCrit) == "table" and type(rShamCrit) == "table"
      and type(rShamNoWsCrit) == "table"
      and rPalCrit.margin > rShamCrit.margin
      and rPalCrit.margin > rShamNoWsCrit.margin * 2.0,
    "B1. Holy Paladin Illumination beats Resto Shaman Water Shield and >2x without WS in Raid (pal="
      .. tostring(rPalCrit and rPalCrit.margin) .. ", sham=" .. tostring(rShamCrit and rShamCrit.margin)
      .. ", shamNoWS=" .. tostring(rShamNoWsCrit and rShamNoWsCrit.margin) .. ")")

  -- End-to-end Verdict.evaluate: Arbitration v1 declines Crit (moves_unpriced) -> Healer v2 resolves!
  local heal1P  = { "Heal Plate", "Plate", "500 Armor",
    "Equip: Increases healing done by spells and effects by up to 21." }
  local crit2P  = { "Crit Plate", "Plate", "500 Armor",
    "Equip: Increases healing done by spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%." }
  local vPal, rPal, dPal = V.evaluate(heal1P, crit2P, hPalSp, nil, "Chest", raidTot)
  check(vPal == "NOT_UPGRADE" and type(dPal) == "table" and dPal.arbitration
      and dPal.arbitration.model == "healer",
    "B1. Holy Paladin +1 Healing vs +2% Crit => NOT_UPGRADE via Healer v2 fallback (got "
      .. tostring(vPal) .. ": " .. tostring(rPal) .. ")")

  -- 2. Resto Shaman (no spell record -> v1 declines -> Healer v2 resolves!)
  --    With Water Shield active, +1% Crit also refunds mana, so +60 Healing vs +1% Crit is decisive UPGRADE.
  local rSham = H.judge({ Healing = 60 }, { Crit = 14 }, rShamSp, raidTot)
  check(type(rSham) == "table" and rSham.state == "UPGRADE" and rSham.driving == "healing",
    "B2. Resto Shaman +60 Healing vs +1% Crit => UPGRADE driven by healing (got "
      .. tostring(rSham and rSham.state) .. " / " .. tostring(rSham and rSham.driving) .. ")")
  local heal1M = { "Heal Mail", "Mail", "350 Armor",
    "Equip: Increases healing done by spells and effects by up to 21." }
  local crit3M = { "Crit Mail", "Mail", "350 Armor",
    "Equip: Increases healing done by spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 3%." }
  local vSham, _, dSham = V.evaluate(heal1M, crit3M, rShamSp, nil, "Chest", raidTot)
  check(vSham == "NOT_UPGRADE" and type(dSham) == "table" and dSham.arbitration
      and dSham.arbitration.model == "healer",
    "B2. Resto Shaman Verdict.evaluate +1 Healing vs +3% Crit => NOT_UPGRADE via Healer v2 (got "
      .. tostring(vSham) .. ")")

  -- 3. Resto Druid: MP5 dominates Raid (mana-bound) and flips in Leveling (time-bound)!
  local rDruidRaid = { class = "DRUID", weightsKey = "resto", context = "raid", level = 60 }
  local rDruidFlip = H.judge({ MP5 = 18 }, { Healing = 40 }, rDruidRaid, raidTot)
  check(type(rDruidFlip) == "table" and rDruidFlip.state == "UPGRADE"
      and type(rDruidFlip.flip) == "table" and rDruidFlip.flip.state == "NOT_UPGRADE",
    "B3. Resto Druid +18 MP5 vs +40 Healing is UPGRADE in Raid (mana-bound) and flips in Leveling (state="
      .. tostring(rDruidFlip and rDruidFlip.state) .. ", flip="
      .. tostring(rDruidFlip and rDruidFlip.flip and rDruidFlip.flip.context) .. ")")

  -- 4. Spirit regen is priced ONLY from a MEASURED regen slope (Touchstone
  --    §8.8 discipline). No measurement on the totals => refused, never
  --    guessed. Exceptions: DRUID resto (Bloom, Dec 22, 2026) and PRIEST holy
  --    (spPerSpirit throughput leg, PRI-01; regen leg still reads nil slope as 0).
  local hPriestSp = { class = "PRIEST", weightsKey = "holy", context = "raid", level = 60 }
  local spiritSpecs = {
    { "PALADIN", "holy"  }, { "SHAMAN", "resto" },
    { "PRIEST", "disc"  },
  }
  for _, s in ipairs(spiritSpecs) do
    local spec = { class = s[1], weightsKey = s[2], context = "raid", level = 60 }
    local r, _, cause = H.judge({ Spirit = 40 }, {}, spec, raidTot)
    check(r == nil and cause == "spirit_slope_unmeasured",
      "B4a. " .. s[1] .. "." .. s[2] .. " Spirit with no measured slope refuses as spirit_slope_unmeasured (got "
        .. tostring(cause) .. ")")
  end
  local rHolyNil = H.judge({ Spirit = 40 }, {}, hPriestSp, raidTot)
  check(type(rHolyNil) == "table" and rHolyNil.margin > 0,
    "B4a. PRIEST.holy Spirit with no measured slope prices throughput via spPerSpirit (PRI-01)")

  -- ... and WITH a measured slope it prices cleanly, scaling with the measurement.
  local function withSlope(slope)
    local t = makeHealerTotals(6200, 450, 14.0, 0, 35, 340, 60)
    t.spiritSlope = slope
    return t
  end
  local rFull = H.judge({ Spirit = 40 }, {}, hPriestSp, withSlope(0.0375))
  local rHalf = H.judge({ Spirit = 40 }, {}, hPriestSp, withSlope(0.0375 / 2))
  check(type(rFull) == "table" and type(rFull.margin) == "number" and rFull.state ~= nil,
    "B4b. Spirit with a measured spiritSlope prices cleanly (got "
      .. tostring(rFull and rFull.state) .. ")")
  check(type(rHalf) == "table" and rFull ~= nil and rHalf.margin < rFull.margin
      and rHalf.margin > 0,
    "B4b. Margin scales with the measured slope (full=" .. tostring(rFull and rFull.margin)
      .. ", half=" .. tostring(rHalf and rHalf.margin) .. ")")

  -- The gate is NARROW: a pair that does not move Spirit still prices with no slope at all.
  local hPalNoSlope = H.judge({ Crit = 28 }, {}, hPalSp, raidTot)
  check(type(hPalNoSlope) == "table" and hPalNoSlope.state == "UPGRADE",
    "B4c. Non-Spirit pairs still price cleanly with no measured slope (got "
      .. tostring(hPalNoSlope and hPalNoSlope.state) .. ")")

  -- 5. Disc Priest: Spell Haste helps in time-bound Dungeon (30s) and yields 0% in strictly mana-bound Raid (300s)
  local discDung = { class = "PRIEST", weightsKey = "disc", context = "dungeon", level = 60 }
  local discRaid = { class = "PRIEST", weightsKey = "disc", context = "raid",    level = 60 }
  local rHasteDung = H.judge({ Haste = 30 }, {}, discDung, raidTot)
  local rHasteRaid = H.judge({ Haste = 30 }, {}, discRaid, raidTot)
  check(type(rHasteDung) == "table" and rHasteDung.state == "UPGRADE" and rHasteDung.margin > 0.02,
    "B5. Disc Priest +3% Haste is UPGRADE in time-bound Dungeon (got " .. tostring(rHasteDung and rHasteDung.margin) .. ")")
  check(type(rHasteRaid) == "table" and rHasteRaid.state == "SIDEGRADE" and math.abs(rHasteRaid.margin) < 1e-9,
    "B5. Disc Priest +3% Haste is 0% SIDEGRADE in strictly mana-bound Raid (got " .. tostring(rHasteRaid and rHasteRaid.margin) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. FAIL-CLOSED HONESTY, FOREVER CLIENT GUARDS & JIA'S TANK #2 GUARD
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local hPalSp = { class = "PALADIN", weightsKey = "holy", context = "raid", level = 60 }
  local raidTot = makeHealerTotals(6200, 450, 14.0, 0, 35, 340, 60)

  -- Unpriced non-healing stats refuse cleanly
  local rStr, _, cStr = H.judge({ Strength = 20 }, { Healing = 15 }, hPalSp, raidTot)
  check(rStr == nil and cStr == "moves_unpriced", "C1. Strength refused as moves_unpriced")

  local rDef, _, cDef = H.judge({ Defense = 15 }, { Healing = 15 }, hPalSp, raidTot)
  check(rDef == nil and cDef == "moves_unpriced", "C2. Defense refused as moves_unpriced")

  local rInc, _, cInc = H.judge({ Healing = 30 }, { Crit = 14 }, hPalSp, { level = 60, stats = { Intellect = 300 } })
  check(rInc == nil and cInc == "incomplete_totals", "C3. Incomplete totals fail closed")

  local rSec, _, cSec = H.judge({ Healing = 30 }, { Crit = 14 }, hPalSp, { secret = true })
  check(rSec == nil and cSec == "secret_totals", "C4. Secret totals fail closed")

  -- Live H.ReadTotals + combat cache + issecretvalue screening
  _G.InCombatLockdown = function() return false end
  _G.issecretvalue = function() return false end
  _G.UnitPowerMax = function() return 6400 end
  _G.GetSpellBonusHealing = function() return 510 end
  _G.GetSpellCritChance = function() return 16.5 end
  _G.UnitSpellHaste = function() return 4.0 end
  _G.GetManaRegen = function() return 90, 42 end
  _G.UnitStat = function() return 350, 350, 0, 0 end
  H._cachedHealer = nil
  local snap = H.ReadTotals()
  check(type(snap) == "table" and snap.manaPool == 6400 and snap.bonusHealing == 510
      and snap.crit == 16.5 and snap.haste == 4.0 and snap.regenCasting == 42,
    "C5. H.ReadTotals captures live mana, bonusHealing, crit, haste, and regenCasting")

  _G.InCombatLockdown = function() return true end
  _G.UnitPowerMax = function() error("should not be called in combat") end
  check(H.ReadTotals() == snap, "C6. H.ReadTotals returns cached snapshot during combat lockdown")

  _G.InCombatLockdown = function() return false end
  _G.UnitPowerMax = function() return 9999 end
  _G.issecretvalue = function(v) return v == 9999 end
  check(H.ReadTotals() == nil and H._lastReason == "secret:mana",
    "C7. H.ReadTotals fails closed on secret mana with _lastReason='secret:mana'")

  -- Jia's Tank #2 fail-closed defense guard: when ALL THREE defense APIs are absent,
  -- Tank.ReadTotals MUST return nil with def=nil (never fabricate bare 5 * level!)
  _G.issecretvalue = function() return false end
  _G.UnitHealthMax = function() return 7000 end
  _G.UnitArmor = function() return 500, 7200 end
  _G.UnitDefense = nil
  _G.UnitDefenseSkill = nil
  _G.GetCombatRatingBonus = nil
  T._cachedTank = nil
  local tankSnap = T.ReadTotals({ class = "PALADIN", weightsKey = "prot" })
  check(tankSnap == nil and T._lastReason == "def=nil",
    "C8. Jia guard: Tank.ReadTotals fails closed (def=nil) when all 3 defense APIs are absent (got "
      .. tostring(tankSnap and tankSnap.defense) .. " / " .. tostring(T._lastReason) .. ")")

  -- Clean up globals
  _G.UnitPowerMax = nil
  _G.GetSpellBonusHealing = nil
  _G.GetSpellCritChance = nil
  _G.UnitSpellHaste = nil
  _G.GetManaRegen = nil
  _G.UnitStat = nil
  _G.UnitHealthMax = nil
  _G.UnitArmor = nil
  H._cachedHealer = nil
  T._cachedTank = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. TEETH: disabling Healer v2 reverts Holy Paladin verdict back to TRADE_OFF
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local hPalSp = { class = "PALADIN", weightsKey = "holy", context = "raid", level = 60 }
  local raidTot = makeHealerTotals(6200, 450, 14.0, 0, 35, 340, 60)
  local heal1P = { "Heal Plate", "Plate", "500 Armor",
    "Equip: Increases healing done by spells and effects by up to 21." }
  local crit2P = { "Crit Plate", "Plate", "500 Armor",
    "Equip: Increases healing done by spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%." }

  H.ENABLED = false
  local vOff = V.evaluate(heal1P, crit2P, hPalSp, nil, "Chest", raidTot)
  H.ENABLED = true
  local vOn = V.evaluate(heal1P, crit2P, hPalSp, nil, "Chest", raidTot)
  check(vOff == "TRADE_OFF" and vOn == "NOT_UPGRADE",
    "D. TEETH: H.ENABLED=false reverts Holy Paladin to TRADE_OFF (" .. tostring(vOff) .. "), true => " .. tostring(vOn))
end

if failed == 0 then
  print(string.format("healer_v2_arbitration_spec: %d check(s), 0 failed", checks))
  print("healer_v2_arbitration_spec: ok")
else
  print(string.format("healer_v2_arbitration_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
