-- forever_live_fixes_spec.lua — pins the Forever 16001 (build 71346) live-playtest
-- fixes discovered on Mightie's Protection Paladin:
--
--   A. Comma-formatted integers (`1,257 Armor`, `12,345 Armor`, `+1,050 Bonus Armor`)
--      classify cleanly instead of failing with `cannot classify: 1,257 Armor`, while
--      malformed comma groups (`12,34 Armor`) still fail closed.
--   B. Tank live totals (`Tank.ReadTotals` + `Verdict.playerDefenseSkill` + `/mp status`):
--      * falls back cleanly to `UnitDefenseSkill("player")` when `UnitDefense` is absent
--      * falls back to `5 * level + GetCombatRatingBonus(CR_DEFENSE_SKILL)` when both are absent
--      * isolates optional `GetShieldBlock()`/`GetParryChance()` missing or secret returns
--        so HP/Armor/Defense still read cleanly
--      * reports exact `_lastReason` (e.g. `tank[unavailable: armor=nil]`) in `ModelsProbeLine`
--   C. `poolFromTotals` folds `totals.bonusDamage` into `SpellPower` (when unset), so
--      Prot Paladin `+1 Stamina, +21 Spell Damage` vs `+38 Spell Power, +2 Intellect`
--      is protected by the pool fence (TRADE_OFF, not a false UPGRADE).
--   D. `Verdict.compareWeapon` dispatches non-healer weapon TRADE_OFFs to
--      `Verdict.arbitrateModel` (Caster/Physical/Tank weapon arbitration).
--
-- Run from the repo root:  lua5.1 tests/forever_live_fixes_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

_G.UnitLevel = function() return 40 end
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

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. THOUSANDS-COMMA ARMOR & RATING NUMBERS (`1,257 Armor`)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local shield = {
    "Bulwark Shield", "Off Hand", "Shield",
    "1,257 Armor", "19 Block", "+10 Stamina",
  }
  local st = V.statTable(shield)
  check(type(st) == "table" and st.Armor == 1257 and st.Block == 19 and st.Stamina == 10,
    "A1. '1,257 Armor' parses as Armor=1257 (got " .. tostring(st and st.Armor) .. ")")

  local bigPlate = { "Colossus Plate", "Chest", "Plate", "12,345 Armor", "+1,050 Bonus Armor" }
  local st2 = V.statTable(bigPlate)
  check(type(st2) == "table" and st2.Armor == 12345 and st2.BonusArmor == 1050,
    "A2. '12,345 Armor' and '+1,050 Bonus Armor' parse cleanly (Armor="
      .. tostring(st2 and st2.Armor) .. ", BonusArmor=" .. tostring(st2 and st2.BonusArmor) .. ")")

  local shieldA = { "Shield A", "Off Hand", "Shield", "1,257 Armor", "19 Block", "+10 Stamina" }
  local shieldB = { "Shield B", "Off Hand", "Shield", "1,100 Armor", "15 Block", "+8 Stamina" }
  local vSh = V.evaluate(shieldA, shieldB, { class = "PALADIN", weightsKey = "prot", context = "dungeon", level = 40 }, nil, "Off Hand")
  check(vSh == "UPGRADE", "A3. Shield with '1,257 Armor' vs '1,100 Armor' judges UPGRADE cleanly (got " .. tostring(vSh) .. ")")

  local malformed = { "Bad Item", "Chest", "Plate", "12,34 Armor" }
  local stBad = V.statTable(malformed)
  check(stBad == nil or stBad.Armor == nil, "A4. Malformed comma group '12,34 Armor' is rejected (got " .. tostring(stBad and stBad.Armor) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. FOREVER 16001 TANK LIVE READER & DEFENSE FALLBACKS
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local protSp = { class = "PALADIN", weightsKey = "prot", context = "dungeon", level = 40 }

  -- B1. UnitDefense absent, UnitDefenseSkill present (Forever 16001 shape)
  _G.InCombatLockdown = function() return false end
  _G.issecretvalue = function() return false end
  _G.UnitHealthMax = function() return 2400 end
  _G.UnitArmor = function() return 400, 3100 end
  _G.UnitDefense = nil
  _G.UnitDefenseSkill = function() return 200, 12 end
  _G.GetDodgeChance = function() return 6.5 end
  _G.GetParryChance = function() return 5.0 end
  _G.GetBlockChance = function() return 14.0 end
  _G.GetShieldBlock = nil -- absent/nil must NOT abort tank read!
  T._cachedTank = nil

  check(V.playerDefenseSkill() == 212,
    "B1. Verdict.playerDefenseSkill falls back to UnitDefenseSkill (got " .. tostring(V.playerDefenseSkill()) .. ")")
  local snap = T.ReadTotals(protSp)
  check(type(snap) == "table" and snap.hpMax == 2400 and snap.armor == 3100
      and snap.defense == 212 and snap.blockChance == 14.0 and snap.blockValue == 0,
    "B2. Tank.ReadTotals succeeds via UnitDefenseSkill even when GetShieldBlock is nil")

  -- B3. Both UnitDefense and UnitDefenseSkill absent -> 5 * level + GetCombatRatingBonus(CR_DEFENSE_SKILL)
  _G.UnitDefenseSkill = nil
  _G.CR_DEFENSE_SKILL = 2
  _G.GetCombatRatingBonus = function(idx) return (idx == 2) and 15 or 0 end
  T._cachedTank = nil
  local snap2 = T.ReadTotals(protSp)
  check(type(snap2) == "table" and snap2.defense == 215,
    "B3. Tank.ReadTotals falls back to 5*level + GetCombatRatingBonus (got " .. tostring(snap2 and snap2.defense) .. ")")

  -- B4. ⚠ SUPERSEDED BY M8 (Dec 14 2026) — AND ONLY ON THE OWNER'S WORD.
  -- This leg used to pin the opposite rule: a secret OPTIONAL read degraded
  -- to 0 and the snapshot still built ("does NOT wipe required
  -- HP/Armor/Defense"). The M8 brief reverses it — a secret secondary read
  -- refuses the snapshot so the poisoned 0 is never cached — and a secret is
  -- not absence: B2 above still pins that an ABSENT GetShieldBlock degrades
  -- to 0 and builds.
  -- If the earlier rule is the one you want, revert the Tank half of this
  -- branch and this leg with it; the Healer and GearRadar halves stand alone.
  _G.GetShieldBlock = function() return 9999 end
  _G.issecretvalue = function(v) return v == 9999 end
  T._cachedTank = nil
  local snap3 = T.ReadTotals(protSp)
  check(snap3 == nil and T._lastReason == "secret:blockValue" and T._cachedTank == nil,
    "B4 (as amended by M8). A SECRET optional read refuses the snapshot and caches nothing (got "
    .. tostring(snap3) .. ", reason " .. tostring(T._lastReason) .. ")")

  -- B5. Required Armor missing sets diagnostic _lastReason = 'armor=nil'
  _G.issecretvalue = function() return false end
  _G.UnitArmor = nil
  T._cachedTank = nil
  local snapNil = T.ReadTotals(protSp)
  check(snapNil == nil and T._lastReason == "armor=nil",
    "B5. Missing required armor records _lastReason='armor=nil' (got " .. tostring(T._lastReason) .. ")")

  -- Clean up mocks
  _G.UnitHealthMax = nil
  _G.UnitArmor = nil
  _G.UnitDefense = nil
  _G.UnitDefenseSkill = nil
  _G.GetCombatRatingBonus = nil
  _G.CR_DEFENSE_SKILL = nil
  _G.GetDodgeChance = nil
  _G.GetParryChance = nil
  _G.GetBlockChance = nil
  _G.GetShieldBlock = nil
  T._cachedTank = nil
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. PROT PALADIN SPELLPOWER POOL FENCE (Goblin Nutcracker of the Physician)
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local sp = { class = "PALADIN", weightsKey = "prot", context = "dungeon", level = 40 }
  local tot = {
    level = 40,
    stats = { Stamina = 180, Intellect = 90, Strength = 120, Agility = 70, Spirit = 80 },
    bonusDamage = 71, crit = 6.8, haste = 15.0,
  }
  local pool = V.poolFromTotals(tot, sp)
  check(type(pool) == "table" and pool.SpellDamage == 71 and pool.SpellPower == nil,
    "C1. poolFromTotals keeps SpellDamage=71 without adding an unowned SpellPower key to the floor learner")

  -- +1 Stamina +21 SpellDamage vs +38 SpellPower (no Int difference!) must NOT be a false UPGRADE:
  -- 38 of 71 SpellPower (54%) trips the pool fence and lopsided-loss check -> NOT_UPGRADE!
  local nutcracker = { "Goblin Nutcracker", "One-Hand", "Mace", "+5 Stamina", "+21 Spell Damage" }
  local eqMace     = { "Equipped Mace",     "One-Hand", "Mace", "+4 Stamina", "+38 Spell Power" }
  local vNut, rNut = V.evaluate(nutcracker, eqMace, sp, nil, "Main Hand", tot)
  check(vNut == "NOT_UPGRADE" and type(rNut) == "string" and rNut:find("54%%", 1) ~= nil,
    "C2. Prot Paladin +1 Stam +21 SD vs +38 SP (bonusDamage=71) trips pool fence -> NOT_UPGRADE (got "
      .. tostring(vNut) .. ": " .. tostring(rNut) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- D. WEAPON SEAM DISPATCHES NON-HEALER TRADE_OFFS TO Verdict.arbitrateModel
-- ═══════════════════════════════════════════════════════════════════════════════
do
  _G.UnitLevel = function() return 60 end
  local fireSp = { class = "MAGE", weightsKey = "fire", context = "raid", level = 60, playerHit = 16 }
  local tot = {
    level = 60, pool = 6500, regenCasting = 40,
    crit = 15.0, bonusHealing = 0, bonusDamage = 400, haste = 0,
    stats = { Stamina = 260, Intellect = 360, Spirit = 210, Strength = 40, Agility = 50 },
    caster = { spellPower = 400, crit = 15.0, hit = 16.0, haste = 0, level = 60 },
  }
  local spStaff = {
    "SP Staff", "Two-Hand", "Staff",
    "100 - 150 Damage", "Speed 3.00", "(41.7 damage per second)",
    "Equip: Increases damage and healing done by magical spells and effects by up to 21.",
  }
  local critStaff = {
    "Crit Staff", "Two-Hand", "Staff",
    "100 - 150 Damage", "Speed 3.00", "(41.7 damage per second)",
    "Equip: Increases damage and healing done by magical spells and effects by up to 20.",
    "Equip: Improves your chance to get a critical strike with spells by 2%.",
  }
  local vWep, rWep, dWep = V.compareWeapon(spStaff, critStaff, true, fireSp, true, nil, nil, tot)
  check(vWep == "NOT_UPGRADE" and type(dWep) == "table" and dWep.arbitration
      and dWep.arbitration.model == "caster",
    "D1. compareWeapon dispatches Fire Mage weapon TRADE_OFF to Caster model (got "
      .. tostring(vWep) .. ": " .. tostring(rWep) .. ")")
end

if failed == 0 then
  print(string.format("forever_live_fixes_spec: %d check(s), 0 failed", checks))
  print("forever_live_fixes_spec: ok")
else
  print(string.format("forever_live_fixes_spec: %d of %d check(s) failed", failed, checks))
  os.exit(1)
end
