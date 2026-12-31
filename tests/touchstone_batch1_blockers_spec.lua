-- touchstone_batch1_blockers_spec.lua — focused regression tests for the five
-- ChestAdvisor/Verdict.lua patch fixes in fix/touchstone-batch1-and-blockers:
--   F-10: exact integer cross-multiplication when rest == 0 in the gain fence
--   F-12: Verdict.currentCapPercent hitKind == "ranged" branch
--   HUN-09: OFF_HAND_BUCKETS.HUNTER.roles.offHandWeapon = true
--   N31-T2: parseEnchantPayload gates folded stat words on KNOWN[...]
--   N31-T3: wAuthorityOwned guards healer weapon seam and arbitrateModel
--
-- Synthetic fictional data only (Alice).
-- Run from the repo root:  lua5.1 tests/touchstone_batch1_blockers_spec.lua

local here = (arg and arg[0] or "tests/touchstone_batch1_blockers_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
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
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
check(type(V) == "table", "Verdict.lua loads")

-- ═══════════════════════════════════════════════════════════════════════════════
-- 1. F-10: exact integer cross-multiplication when rest == 0 in the gain fence
-- ═══════════════════════════════════════════════════════════════════════════════
do
  -- Use PRIEST.holy leveling (PR #401 preserves Spirit AND keeps the leveling
  -- unpriced WeaponDps arm live for the fractional rest > 0 check).
  local spec = { class = "PRIEST", weightsKey = "holy", level = 39, context = "leveling" }
  local prof = V.profileFor(spec)

  -- Dominant gain Healing +8 / 100 (<= 1/10, and > each individual loss share so
  -- reverseTier does not fire ahead of the gain fence).
  -- Loss amounts are kept above poolFenceMinLoss so fencePool measures every term.
  -- Two integer losses summing to exactly 1/10: Intellect 10/200 + Spirit 5/100 = 1/10.
  local vEq, rEq, dEq = V.orderVerdict(
    { Healing = 38, Intellect = 190, Spirit = 95 },
    { Healing = 30, Intellect = 200, Spirit = 100 },
    spec, nil, prof, nil,
    { Healing = 100, Intellect = 200, Spirit = 100 }
  )
  check(vEq == "UPGRADE" and not (type(dEq) == "table" and dEq.gainFenced),
    "F-10: exact 10/200 + 5/100 == 1/10 stays UPGRADE (got " .. tostring(vEq) .. ": " .. tostring(rEq) .. ")")

  -- Strictly over 1/10: Intellect 10/200 + Spirit 6/100 = 11/100 > 1/10.
  local vOver, rOver, dOver = V.orderVerdict(
    { Healing = 38, Intellect = 190, Spirit = 94 },
    { Healing = 30, Intellect = 200, Spirit = 100 },
    spec, nil, prof, nil,
    { Healing = 100, Intellect = 200, Spirit = 100 }
  )
  check(vOver == "TRADE_OFF" and type(dOver) == "table" and type(dOver.gainFenced) == "table",
    "F-10: 10/200 + 6/100 == 11/100 trips gain fence (got " .. tostring(vOver) .. ": " .. tostring(rOver) .. ")")

  -- Float-crumb guard: in IEEE 754 Lua 5.1, 0.1 + 0.2 > 0.3 is true, so a float
  -- compare would wrongly trip a 3/10 fence at exact 10/100 + 20/100 == 3/10.
  -- Raise POOL_FENCE_NUM/DEN to 3/10 temporarily so the pool fence does not
  -- intercept the 20% Spirit loss ahead of the gain fence's exact check.
  local origNum, origDen = V.GAIN_FENCE_NUM, V.GAIN_FENCE_DEN
  local origPNum, origPDen = V.POOL_FENCE_NUM, V.POOL_FENCE_DEN
  V.GAIN_FENCE_NUM, V.GAIN_FENCE_DEN = 3, 10
  V.POOL_FENCE_NUM, V.POOL_FENCE_DEN = 3, 10
  local vExact, rExact, dExact = V.orderVerdict(
    { Healing = 51, Intellect = 90, Spirit = 80 },
    { Healing = 30, Intellect = 100, Spirit = 100 },
    spec, nil, prof, nil,
    { Healing = 100, Intellect = 100, Spirit = 100 }
  )
  V.GAIN_FENCE_NUM, V.GAIN_FENCE_DEN = origNum, origDen
  V.POOL_FENCE_NUM, V.POOL_FENCE_DEN = origPNum, origPDen
  check(vExact == "UPGRADE" and not (type(dExact) == "table" and dExact.gainFenced),
    "F-10: exact 1/10 + 2/10 == 3/10 stays UPGRADE with cross-multiplication (got "
      .. tostring(vExact) .. ": " .. tostring(rExact) .. ")")

  -- Fractional rest > 0 still runs the float arm and trips when over 1/10
  -- (WeaponDps loss 0.9 / 11.5 = 7.8% < 10% so levelingVeto does not fire;
  -- Intellect 5% + WeaponDps 7.8% = 12.8% > 10% trips gainFence).
  local vFrac, rFrac, dFrac = V.orderVerdict(
    { Healing = 38, Intellect = 190, WeaponDps = 10.6 },
    { Healing = 30, Intellect = 200, WeaponDps = 11.5 },
    spec, nil, prof, nil,
    { Healing = 100, Intellect = 200 }
  )
  check(vFrac == "TRADE_OFF" and type(dFrac) == "table" and type(dFrac.gainFenced) == "table",
    "F-10: fractional rest > 0 (10/200 + 0.9/11.5 > 1/10) still trips gain fence (got "
      .. tostring(vFrac) .. ": " .. tostring(rFrac) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 2. F-12: Verdict.currentCapPercent ranged branch
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local rangedNum = { playerRangedHitPercent = 4.5, playerHitPercent = 9.0, playerSpellHitPercent = 12.0 }
  check(V.currentCapPercent("Hit", rangedNum, "ranged") == 4.5,
    "F-12: ranged prefers numeric playerRangedHitPercent over playerHitPercent")
  check(V.currentCapPercent("Hit", rangedNum, "spell") == 12.0,
    "F-12: spell still reads playerSpellHitPercent")
  check(V.currentCapPercent("Hit", rangedNum, "melee") == 9.0,
    "F-12: melee ignores playerRangedHitPercent and reads playerHitPercent")

  local rangedFalse = { playerRangedHitPercent = false, playerHitPercent = 9.0 }
  check(V.currentCapPercent("Hit", rangedFalse, "ranged") == nil,
    "F-12: playerRangedHitPercent == false forces nil even when playerHitPercent is set")

  local rangedFallback = { playerHitPercent = 6.0 }
  check(V.currentCapPercent("Hit", rangedFallback, "ranged") == 6.0,
    "F-12: ranged falls back to numeric playerHitPercent when playerRangedHitPercent is nil")

  local rangedFallbackFalse = { playerHitPercent = false }
  check(V.currentCapPercent("Hit", rangedFallbackFalse, "ranged") == nil,
    "F-12: ranged falls back to playerHitPercent == false -> nil")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 3. HUN-09: OFF_HAND_BUCKETS.HUNTER.roles.offHandWeapon = true
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local hRoles = V.OFF_HAND_BUCKETS and V.OFF_HAND_BUCKETS.HUNTER and V.OFF_HAND_BUCKETS.HUNTER.roles
  check(type(hRoles) == "table" and hRoles.offHandWeapon == true,
    "HUN-09: OFF_HAND_BUCKETS.HUNTER.roles.offHandWeapon is true")
  check(type(hRoles) == "table" and hRoles.shield == "irrelevant",
    "HUN-09: Hunter shield policy remains irrelevant")

  local hSpec = { class = "HUNTER", role = "DAMAGER", name = "Marksmanship", classDisplay = "Hunter" }
  check(V.offHandHoldsWeapon(hSpec) == true,
    "HUN-09: Verdict.offHandHoldsWeapon returns true for Hunter")

  local gWeapon = V.offHandGate("INVTYPE_WEAPONOFFHAND", "INVTYPE_WEAPONOFFHAND", "INVTYPE_WEAPONMAINHAND", hSpec)
  check(gWeapon == nil,
    "HUN-09: Hunter off-hand weapon passes offHandGate (got " .. tostring(gWeapon) .. ")")

  local gShield = V.offHandGate("INVTYPE_SHIELD", "INVTYPE_SHIELD", "INVTYPE_WEAPONMAINHAND", hSpec)
  check(gShield ~= nil,
    "HUN-09: Hunter shield is still declined by offHandGate")

  local gHold = V.offHandGate("INVTYPE_HOLDABLE", "INVTYPE_HOLDABLE", "INVTYPE_WEAPONMAINHAND", hSpec)
  check(gHold ~= nil,
    "HUN-09: Hunter off-hand frill is still declined by G2 (shield=irrelevant)")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 4. N31-T2: parseEnchantPayload gates folded stat words on KNOWN[...]
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local function wornWith(enc)
    return { "Alice's Leather Gloves", "Hands  Leather", "55 Armor", "+5 Agility", "+5 Intellect", enc }
  end
  local cand = { "Braidfur Gloves", "Hands  Leather", "66 Armor", "+5 Stamina", "+7 Intellect", "+4 Spirit" }
  -- Use dungeon context (Maxroll MM leveling ties Agility & Spirit, whereas
  -- MM dungeon ranks Agility above Spirit so base stats decide NOT_UPGRADE).
  local mm = {
    class = "HUNTER", role = "ranged", clientRole = "DAMAGER",
    weightsKey = "marksmanship", profileSource = "talents",
    talentTree = "Marksmanship", level = 60, context = "dungeon",
    order = V.classRoleOrder("HUNTER", "ranged"),
  }

  local fooEnc = "Enchanted: Foo +5"
  local sFoo, _, igFoo = V.statTable(wornWith(fooEnc), "worn")
  check(sFoo.Foo == nil and sFoo.Agility == 5 and sFoo.Armor == 55 and sFoo.Intellect == 5,
    "N31-T2: unknown single-word enchant does not fold phantom stat Foo")
  check(type(igFoo) == "table" and #igFoo == 1 and igFoo[1] == fooEnc,
    "N31-T2: unknown single-word enchant routes to ignored disclosure")
  local vFoo = V.evaluate({ canUse = true, line = cand }, { line = wornWith(fooEnc) }, mm, nil)
  check(vFoo == "NOT_UPGRADE",
    "N31-T2: unknown single-word enchant evaluates on base stats (got " .. tostring(vFoo) .. ")")

  local mixEnc = "Enchanted: Stamina +2 and Bar +3"
  local sMix, _, igMix = V.statTable(wornWith(mixEnc), "worn")
  check(sMix.Stamina == nil and sMix.Bar == nil and sMix.Armor == 55,
    "N31-T2: mixed two-pair enchant does not partially fold Stamina or phantom Bar")
  check(type(igMix) == "table" and #igMix == 1 and igMix[1] == mixEnc,
    "N31-T2: mixed two-pair enchant routes to ignored disclosure")

  local ok1 = "Enchanted: Stamina +2"
  local sOk1, _, igOk1 = V.statTable(wornWith(ok1), "worn")
  check(sOk1.Stamina == 2 and type(igOk1) == "table" and #igOk1 == 0,
    "N31-T2: known single-word enchant still folds cleanly")

  local ok2 = "Enchanted: Stamina +1 and Armor +8"
  local sOk2, _, igOk2 = V.statTable(wornWith(ok2), "worn")
  check(sOk2.Stamina == 1 and sOk2.Armor == 63 and type(igOk2) == "table" and #igOk2 == 0,
    "N31-T2: known two-pair enchant still folds cleanly")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- 5. N31-T3: wAuthorityOwned guards healer weapon seam and arbitrateModel
-- ═══════════════════════════════════════════════════════════════════════════════
do
  local origArbGlobal = _G.Arbitration
  local origArbitrate = V.arbitrate
  local origArbitrateModel = V.arbitrateModel
  local origHA = V.healerAuthority
  local origCA = V.casterAuthority
  local origTA = V.tankAuthority
  local origPA = V.physicalAuthority

  local arbCalls, modelCalls = 0, 0
  _G.Arbitration = { ENABLED = true }
  V.arbitrate = function()
    arbCalls = arbCalls + 1
    return nil, "spy", { declined = true, cause = "spy", why = "spy" }
  end
  V.arbitrateModel = function()
    modelCalls = modelCalls + 1
    return nil
  end

  local totals = { level = 60, mana = 5000, health = 4000, stats = { Intellect = 200, Spirit = 150, Stamina = 180, Agility = 120, Strength = 120 } }

  -- A trade-off healer weapon pair (wand and 1H mace)
  local wandCand = { "Alice's Wand A", "Ranged  Wand", "30 - 50 Damage  Speed 1.50", "(26.7 damage per second)", "+10 Intellect", "+5 Spirit" }
  local wandWorn = { "Alice's Wand B", "Ranged  Wand", "30 - 50 Damage  Speed 1.50", "(26.7 damage per second)", "+5 Intellect", "+10 Spirit" }
  local maceCand = { "Alice's Mace A", "Main Hand  Mace", "40 - 60 Damage  Speed 2.00", "(25.0 damage per second)", "+10 Intellect", "+5 Spirit" }
  local maceWorn = { "Alice's Mace B", "Main Hand  Mace", "40 - 60 Damage  Speed 2.00", "(25.0 damage per second)", "+5 Intellect", "+10 Spirit" }
  local thrownCand = { "Alice's Knife A", "Thrown", "20 - 40 Damage  Speed 1.80", "(16.7 damage per second)", "+10 Agility", "+5 Stamina" }
  local thrownWorn = { "Alice's Knife B", "Thrown", "20 - 40 Damage  Speed 1.80", "(16.7 damage per second)", "+5 Agility", "+10 Stamina" }

  local healSpec = {
    class = "PRIEST", role = "spell", clientRole = "HEALER",
    weightsKey = "holy", profileSource = "talents", talentTree = "Holy",
    level = 60, context = "raid", order = V.classRoleOrder("PRIEST", "spell"),
  }
  local dpsSpec = {
    class = "ROGUE", role = "melee", clientRole = "DAMAGER",
    weightsKey = "combat", profileSource = "talents", talentTree = "Combat",
    level = 60, context = "raid", order = V.classRoleOrder("ROGUE", "melee"),
  }

  -- Healer wand owned, decide returns nil WITH nil fallback -> neither seam runs
  V.healerAuthority = { owns = function(_, slot) return slot == "wand" end, decide = function() return nil, nil, nil, nil end }
  V.casterAuthority = nil
  V.tankAuthority = nil
  V.physicalAuthority = nil
  arbCalls, modelCalls = 0, 0
  local vw1 = V.compareWeapon(wandCand, wandWorn, true, healSpec, true, nil, nil, totals)
  check(vw1 == "TRADE_OFF" and arbCalls == 0 and modelCalls == 0,
    "N31-T3: healerAuthority-owned wand returning nil+nil skips both seams (v=" .. tostring(vw1) .. " arb=" .. arbCalls .. " model=" .. modelCalls .. ")")

  -- Caster wand owned, decide returns nil WITH nil fallback -> arbitrateModel skipped
  local mageSpec = {
    class = "MAGE", role = "spell", clientRole = "DAMAGER",
    weightsKey = "frost", profileSource = "talents", talentTree = "Frost",
    level = 60, context = "raid", order = V.classRoleOrder("MAGE", "spell"),
  }
  V.healerAuthority = nil
  V.casterAuthority = { owns = function(_, slot) return slot == "wand" end, decide = function() return nil, nil, nil, nil end }
  arbCalls, modelCalls = 0, 0
  local vw2 = V.compareWeapon(wandCand, wandWorn, true, mageSpec, true, nil, nil, totals)
  check(vw2 == "TRADE_OFF" and arbCalls == 0 and modelCalls == 0,
    "N31-T3: casterAuthority-owned wand returning nil+nil skips both seams (v=" .. tostring(vw2) .. " arb=" .. arbCalls .. " model=" .. modelCalls .. ")")

  -- Healer weaponAuthoritySameConfig owned, decide returns nil WITH nil fallback -> neither seam runs
  V.healerAuthority = { owns = function() return true end, decide = function() return nil, nil, nil, nil end }
  V.casterAuthority = nil
  arbCalls, modelCalls = 0, 0
  local vm1 = V.compareWeapon(maceCand, maceWorn, true, healSpec, true, nil, nil, totals)
  check(vm1 == "TRADE_OFF" and arbCalls == 0 and modelCalls == 0,
    "N31-T3: healerAuthority-owned main hand returning nil+nil skips both seams (v=" .. tostring(vm1) .. " arb=" .. arbCalls .. " model=" .. modelCalls .. ")")

  -- Physical thrown owned, decide returns nil WITH nil fallback -> arbitrateModel skipped
  V.healerAuthority = nil
  V.physicalAuthority = { owns = function(_, slot) return slot == "thrown" end, decide = function() return nil, nil, nil, nil end }
  arbCalls, modelCalls = 0, 0
  local vt1 = V.compareWeapon(thrownCand, thrownWorn, true, dpsSpec, true, nil, nil, totals)
  check(vt1 == "TRADE_OFF" and arbCalls == 0 and modelCalls == 0,
    "N31-T3: physicalAuthority-owned thrown returning nil+nil skips arbitrateModel (v=" .. tostring(vt1) .. " model=" .. modelCalls .. ")")

  -- Control: when NO authority owns the slot, healer weapon trade-off STILL calls Verdict.arbitrate
  V.healerAuthority = { owns = function() return false end, decide = function() return nil end }
  V.casterAuthority = nil
  V.tankAuthority = nil
  V.physicalAuthority = nil
  arbCalls, modelCalls = 0, 0
  local vc1 = V.compareWeapon(maceCand, maceWorn, true, healSpec, true, nil, nil, totals)
  check(vc1 == "TRADE_OFF" and arbCalls == 1 and modelCalls == 0,
    "N31-T3 control: unowned healer main hand still calls Verdict.arbitrate (v=" .. tostring(vc1) .. " arb=" .. arbCalls .. " model=" .. modelCalls .. ")")

  -- Control: when NO authority owns the slot, non-healer weapon trade-off STILL calls Verdict.arbitrateModel
  local mageCand = { "Alice's Staff A", "Two-Hand  Staff", "40 - 60 Damage  Speed 2.00", "(25.0 damage per second)", "+10 Intellect", "+5 Spirit" }
  local mageWorn = { "Alice's Staff B", "Two-Hand  Staff", "40 - 60 Damage  Speed 2.00", "(25.0 damage per second)", "+5 Intellect", "+10 Spirit" }
  arbCalls, modelCalls = 0, 0
  local vc2 = V.compareWeapon(mageCand, mageWorn, true, mageSpec, true, nil, nil, totals)
  check(vc2 == "TRADE_OFF" and arbCalls == 0 and modelCalls == 1,
    "N31-T3 control: unowned non-healer weapon still calls Verdict.arbitrateModel (v=" .. tostring(vc2) .. " arb=" .. arbCalls .. " model=" .. modelCalls .. ")")

  _G.Arbitration = origArbGlobal
  V.arbitrate = origArbitrate
  V.arbitrateModel = origArbitrateModel
  V.healerAuthority = origHA
  V.casterAuthority = origCA
  V.tankAuthority = origTA
  V.physicalAuthority = origPA
end

print(failed == 0 and ("touchstone_batch1_blockers_spec: ok (" .. checks .. " checks)")
  or ("touchstone_batch1_blockers_spec: " .. failed .. " of " .. checks .. " failed"))
os.exit(failed == 0 and 0 or 1)
