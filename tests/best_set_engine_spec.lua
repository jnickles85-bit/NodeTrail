-- best_set_engine_spec.lua — Best in Bags v2 §1-§7, §9, §10 engine TDD spec.
--
-- Covers ALL 15 engine specs (#1-#8, #10-#16) plus bonus guardrails:
--   Bear out-of-form refusal, Healer uncalibrated Spirit zeroed + disclosed,
--   Tank Haste refusal (Tank U Threat), Caster/Healer excess-line rules,
--   SearchLive combat refusal, and SearchLive bags-only (bank bags ignored).
--
-- Run from the repo root:  lua5.1 tests/best_set_engine_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function eq(a, b, msg)
  check(a == b, string.format("%s (got %s, want %s)", tostring(msg), tostring(a), tostring(b)))
end

local function hasValue(list, val)
  if type(list) ~= "table" then return false end
  for _, v in ipairs(list) do
    if v == val then return true end
  end
  return false
end

local function findSwap(res, equipSlot)
  if type(res) ~= "table" or type(res.swaps) ~= "table" then return nil end
  for _, sw in ipairs(res.swaps) do
    if sw.equipSlot == equipSlot then return sw end
  end
  return nil
end

-- Minimal WoW client environment for Touchstone + Models
_G.UnitLevel = function() return 60 end
_G.UnitClass = function() return "Warrior", "WARRIOR", 1 end
_G.InCombatLockdown = function() return false end
_G.UnitAffectingCombat = function() return false end

assert(loadfile(TOUCH .. "Constants.lua"))()
assert(loadfile(TOUCH .. "Weights.lua"))()
assert(loadfile(TOUCH .. "ChestAdvisor/StatOrders.lua"))()
local V = assert(loadfile(TOUCH .. "ChestAdvisor/Verdict.lua"))()
_G.Verdict = V
local A = assert(loadfile(TOUCH .. "ChestAdvisor/Arbitration.lua"))()
_G.Arbitration = A

local pkg = { Models = {} }
-- R-29: the pack's event seam, recorded rather than armed. Core.lua owns the
-- real event frame; the spec captures the registration and fires the event
-- itself, so the cache-invalidation contract is testable without a client.
local WATCH = {}
pkg.WatchEvents = function(spec) WATCH[#WATCH + 1] = spec end
local Physical = assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
local Caster   = assert(loadfile(MODELS .. "Caster.lua"))("MightiePack", pkg)
local Healer   = assert(loadfile(MODELS .. "Healer.lua"))("MightiePack", pkg)
local Tank     = assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)
local Threat   = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "TankAuthority.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "HealerAuthority.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "CasterAuthority.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "PhysicalAuthority.lua"))("MightiePack", pkg)

local bsChunk, bsLoadErr = loadfile(MODELS .. "BestSet.lua")
if bsChunk == nil then
  io.stderr:write("RED: BestSet.lua not loaded: " .. tostring(bsLoadErr) .. "\n")
  os.exit(1)
end
local BS = assert(bsChunk("MightiePack", pkg))
check(type(BS) == "table" and pkg.Models.BestSet == BS, "setup: BestSet registered on pkg.Models.BestSet")
check(type(BS.ENCHANT_NOTE) == "string" and #BS.ENCHANT_NOTE > 20, "setup: BS.ENCHANT_NOTE defined")

-- ── Fixture helpers ───────────────────────────────────────────────────────────

local function itemLink(id, name)
  return string.format("|cffa335ee|Hitem:%d::::::::60:1::::::|h[%s]|h|r", id, name or ("Item " .. id))
end

local function makeItem(opts)
  local id = opts.id
  local name = opts.name or ("Item " .. tostring(id or "X"))
  return {
    bag = opts.bag,
    slot = opts.slot,
    equipSlot = opts.equipSlot,
    equipLoc = opts.equipLoc,
    id = id,
    name = name,
    link = opts.link or (id and itemLink(id, name) or nil),
    icon = opts.icon or (id and (130000 + id) or nil),
    lines = opts.lines,
    stats = opts.stats,
    sup = opts.sup,
    secret = opts.secret,
    uniqueEquipped = opts.uniqueEquipped,
    canUse = opts.canUse,
  }
end

local function physTotals(opts)
  opts = opts or {}
  return {
    level = opts.level or 60,
    physical = {
      attackPower = opts.attackPower or 850,
      weaponDps = opts.weaponDps or 58,
      crit = opts.crit or 22,
      hit = opts.hit or 4,
      expertise = opts.expertise or 2,
      haste = opts.haste or 3,
      level = opts.level or 60,
    },
  }
end

local function casterTotals(opts)
  opts = opts or {}
  return {
    level = opts.level or 60,
    caster = {
      spellPower = opts.spellPower or 380,
      crit = opts.crit or 16,
      hit = opts.hit or 5,
      haste = opts.haste or 2,
      level = opts.level or 60,
    },
  }
end

local function healerTotals(opts)
  opts = opts or {}
  return {
    level = opts.level or 60,
    spiritSlope = opts.spiritSlope,
    healer = {
      manaPool = opts.manaPool or 5800,
      bonusHealing = opts.bonusHealing or 420,
      crit = opts.crit or 12,
      haste = opts.haste or 0,
      regenCasting = opts.regenCasting or 35,
      intellect = opts.intellect or 320,
      level = opts.level or 60,
      spiritSlope = opts.spiritSlope,
    },
  }
end

local function tankTotals(opts)
  opts = opts or {}
  local lv = opts.level or 60
  return {
    level = lv,
    hpPerStamina = 15,
    tank = {
      hpMax = opts.hpMax or 5200,
      armor = opts.armor or 6200,
      defense = opts.defense or 440,
      dodge = opts.dodge or 14,
      parry = opts.parry or 8,
      blockChance = opts.blockChance or 15,
      blockValue = opts.blockValue or 85,
      hpPerStamina = 15,
      level = lv,
      spellPower = opts.spellPower,
      bonusHealing = opts.bonusHealing,
    },
    threat = opts.threat or {
      attackPower = 520,
      weaponDps = 55,
      weaponSpeed = 2.0,
      crit = 12,
      hit = 2,
      expertise = 1,
      blockValue = 85,
      strength = 200,
      agility = 100,
      level = lv,
    },
  }
end

-- ── 1. Spec #1: Two-swap valley + 1-slot greedy hill-climb negative control ──
do
  -- Resto Shaman dungeon: fightLength = 30, window = 30, castTime = 2.5, cost60 = 420.
  -- cTime = 12.0. manaPool = 3900, regenCasting = 38 => bMana = 5040 => cMana = 12.0 == cTime.
  -- Swap 1 (Chest): worn +2 Healing vs bag +35 Haste (0 Healing). Alone: cTime rises, casts stays 12.0, -2 Healing => M < baseM!
  -- Swap 2 (Legs):  worn +2 Healing vs bag +60 MP5   (0 Healing). Alone: cMana rises, casts stays 12.0, -2 Healing => M < baseM!
  -- Together: BOTH cTime and cMana rise => casts jumps and clears the whole-set gate!
  -- Synthetic cTime==cMana ridge (Tidal Focus 0, Water Shield 0 to hold exact 420 cost & 5040 bMana).
  local spec = { class = "SHAMAN", weightsKey = "resto", level = 60, context = "dungeon", clientRole = "HEALER", role = "spell", tidalFocusRank = 0, waterShieldRank = 0 }
  local totals = healerTotals({ manaPool = 3900, bonusHealing = 400, crit = 10, haste = 0, regenCasting = 38 })
  local scorer = assert(Healer.prepareScorer(spec, totals, { unmeasured = true }))

  local wornChest = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1001, name = "Worn Healing Chest", stats = { Healing = 2 } })
  local bagChest  = makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1002, name = "Haste Chest", stats = { Haste = 35 } })
  local wornLegs  = makeItem({ equipSlot = 7, equipLoc = "INVTYPE_LEGS", id = 1003, name = "Worn Healing Legs", stats = { Healing = 2 } })
  local bagLegs   = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_LEGS", id = 1004, name = "MP5 Legs", stats = { MP5 = 60 } })

  -- 1-slot greedy hill-climb negative control: neither single swap improves M over baseM
  local mChestOnly = scorer.scoreDelta({ Haste = 35, Healing = -2 })
  local mLegsOnly  = scorer.scoreDelta({ MP5 = 60, Healing = -2 })
  check(mChestOnly < scorer.baseM, "Spec #1 control: Chest swap alone loses M (greedy 1-slot hill-climb rejects)")
  check(mLegsOnly < scorer.baseM, "Spec #1 control: Legs swap alone loses M (greedy 1-slot hill-climb rejects)")

  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = { [5] = wornChest, [7] = wornLegs },
    bagItems = { bagChest, bagLegs },
  })
  eq(res.status, "proposal", "Spec #1: two-swap valley succeeds where 1-slot hill-climb fails")
  eq(#res.swaps, 2, "Spec #1: proposes both swaps")
  check(findSwap(res, 5) ~= nil and findSwap(res, 5).id == 1002, "Spec #1: Chest swap selected")
  check(findSwap(res, 7) ~= nil and findSwap(res, 7).id == 1004, "Spec #1: Legs swap selected")
end

-- ── 2. Spec #2: Healer ridge (+Haste alone = 0, +MP5 alone = 0, both gain) ────
do
  -- Synthetic cTime==cMana ridge (Tidal Focus 0, Water Shield 0 to hold exact 420 cost & 5040 bMana).
  local spec = { class = "SHAMAN", weightsKey = "resto", level = 60, context = "dungeon", clientRole = "HEALER", role = "spell", tidalFocusRank = 0, waterShieldRank = 0 }
  local totals = healerTotals({ manaPool = 3900, bonusHealing = 400, crit = 10, haste = 0, regenCasting = 38 })
  local scorer = assert(Healer.prepareScorer(spec, totals, { unmeasured = true }))
  check(scorer.scoreDelta({ Haste = 30 }) == scorer.baseM, "Spec #2 control: +Haste alone adds 0 M at cTime==cMana")
  check(scorer.scoreDelta({ MP5 = 50 }) == scorer.baseM, "Spec #2 control: +MP5 alone adds 0 M at cTime==cMana")

  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1101, stats = {} }),
      [7] = makeItem({ equipSlot = 7, equipLoc = "INVTYPE_LEGS", id = 1102, stats = {} }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1103, name = "Swift Tunic", stats = { Haste = 30 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_LEGS", id = 1104, name = "Regen Kilt", stats = { MP5 = 50 } }),
    },
  })
  eq(res.status, "proposal", "Spec #2: Healer ridge finds combined Haste+MP5 proposal")
  eq(#res.swaps, 2, "Spec #2: both ridge pieces proposed")
end

-- ── 3. Spec #3: Defense cliff (2-slot stays crit-capped; 1-slot does not) ───
do
  -- Baseline defense = 440 (exact L63 cap).
  -- Worn Chest has +20 Defense. Bag Chest has +120 Stamina, 0 Defense (drops defense to 420 -> critTakenPct > 0!).
  -- Worn Legs has 0 Defense. Bag Legs has +20 Defense, 0 Stamina.
  -- Alone: Bag Chest loses crit-cap (critSpikeHigh ruins minMargin); Bag Legs has tiny dodge above cap.
  -- Together: Bag Chest + Bag Legs keeps defense == 440 (critTakenPct == 0) + gains 120 Stamina!
  local spec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid", tankPosture = "survival-first" }
  local totals = tankTotals({ defense = 440, hpMax = 5200, armor = 6500 })

  local bagLegs  = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_LEGS", id = 1204, name = "Def Legs", stats = { Defense = 20 } })
  local wornChest = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1201, name = "Worn Def Chest", stats = { Defense = 20 } })
  local wornLegs  = makeItem({ equipSlot = 7, equipLoc = "INVTYPE_LEGS", id = 1202, name = "Worn Plain Legs", stats = {} })

  local tkScorer = assert(Tank.prepareScorer(spec, totals, { am1 = true, unmeasured = true }))
  local evSingle = tkScorer.evaluateDelta({ Stamina = 10, Defense = -20 })
  local evPair   = tkScorer.evaluateDelta({ Stamina = 10 })
  check(evSingle.minMargin <= 0.005, "Spec #3 fixture check: single-slot dropping cap fails minMargin > 0.005 (got " .. tostring(evSingle.minMargin) .. ")")
  check(evPair.minMargin > 0.005, "Spec #3 fixture check: 2-slot keeping cap passes minMargin > 0.005 (got " .. tostring(evPair.minMargin) .. ")")

  local bagChestTuned = makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1205, name = "Tuned Stam Chest", stats = { Stamina = 10 } })
  local resSingleTuned = BS.FindBestSet({
    spec = spec, totals = totals,
    wornBySlot = { [5] = wornChest, [7] = wornLegs },
    bagItems = { bagChestTuned },
  })
  eq(resSingleTuned.status, "about_even", "Spec #3: single-slot dropping below defense cap is NOT proposed")

  local resBoth = BS.FindBestSet({
    spec = spec, totals = totals,
    wornBySlot = { [5] = wornChest, [7] = wornLegs },
    bagItems = { bagChestTuned, bagLegs },
  })
  eq(resBoth.status, "proposal", "Spec #3: 2-slot combination staying crit-capped wins")
  eq(#resBoth.swaps, 2, "Spec #3: proposes both Chest and Legs")
  eq(resBoth.eval.survival.cp.critTakenPct, 0, "Spec #3: winning set remains crit-capped (critTakenPct == 0)")
end

-- ── 4. Spec #4: Band honesty (fails whole-set gate -> about_even) ─────────────
do
  local spec = { class = "WARRIOR", weightsKey = "arms", level = 60, context = "raid" }
  local totals = physTotals({ attackPower = 900, weaponDps = 60, crit = 25, hit = 6, expertise = 4 })
  -- Tiny gain +4 Strength -> margin < 0.005 (and < band)
  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1301, stats = { Strength = 20 } }) },
    bagItems = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1302, stats = { Strength = 22 } }) },
  })
  eq(res.status, "about_even", "Spec #4: sub-band gain returns about_even")
  eq(#res.swaps, 0, "Spec #4: about_even emits 0 swaps")
end

-- ── 5. Spec #5: Pinned REFUSED word (worn locked; bag candidate excluded) ─────
do
  local spec = { class = "WARRIOR", weightsKey = "arms", level = 60, context = "raid" }
  local totals = physTotals()
  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1401, name = "Refused Worn Chest", stats = { Strength = 5, WeaponDps = 4 } }),
      [7] = makeItem({ equipSlot = 7, equipLoc = "INVTYPE_LEGS", id = 1402, name = "Normal Worn Legs", stats = { Strength = 5 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1403, name = "Huge Bag Chest", stats = { Strength = 80 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_LEGS", id = 1404, name = "Refused Bag Legs", stats = { Strength = 90, WeaponDps = 5 } }),
      makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_LEGS", id = 1405, name = "Clean Bag Legs", stats = { Strength = 30 } }),
    },
  })
  eq(res.lockedSlots[5], "refused_worn", "Spec #5: worn piece with REFUSED word locks slot 5")
  check(res.lockedSlots[7] == nil, "Spec #5: refused bag candidate does NOT lock slot 7")
  eq(res.status, "proposal", "Spec #5: valid slot still proposes clean bag item")
  check(findSwap(res, 5) == nil, "Spec #5: slot 5 is never swapped")
  local sw7 = findSwap(res, 7)
  check(sw7 ~= nil and sw7.id == 1405, "Spec #5: bag candidate 1404 with REFUSED word excluded; clean 1405 proposed")
end

-- ── 6. Spec #6: Tie churn (equal-score sidegrade -> worn kept) ────────────────
do
  local spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" }
  local totals = casterTotals()
  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1501, stats = { SpellPower = 25, Crit = 14 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1502, stats = { SpellPower = 25, Crit = 14 } }),
    },
  })
  eq(res.status, "about_even", "Spec #6: equal-score sidegrade keeps worn piece")
  eq(#res.swaps, 0, "Spec #6: no swaps on equal score")
end

-- ── 7. Spec #7: Prune (6-swap winner where 2 swaps contribute < 0.1% -> 4) ────
do
  local spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" }
  local totals = casterTotals({ spellPower = 400, crit = 15, hit = 5, haste = 0 })
  local sc = assert(Caster.prepareScorer(spec, totals, { unmeasured = true }))
  -- Check how much +1 Intellect contributes (~1 Int / 59.5 Int/crit * 0.5 / 1.075 ~= 0.05% < 0.1%!)
  local mPlus1Int = sc.scoreDelta({ Intellect = 1 })
  local frac1Int = (mPlus1Int - sc.baseM) / sc.baseM
  check(frac1Int > 0 and frac1Int < 0.001, "Spec #7 fixture: +1 Int gives < 0.1% (" .. tostring(frac1Int) .. ")")

  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [1]  = makeItem({ equipSlot = 1,  equipLoc = "INVTYPE_HEAD",     id = 1601, stats = {} }),
      [2]  = makeItem({ equipSlot = 2,  equipLoc = "INVTYPE_NECK",     id = 1602, stats = {} }),
      [3]  = makeItem({ equipSlot = 3,  equipLoc = "INVTYPE_SHOULDER", id = 1603, stats = {} }),
      [5]  = makeItem({ equipSlot = 5,  equipLoc = "INVTYPE_CHEST",    id = 1604, stats = {} }),
      [9]  = makeItem({ equipSlot = 9,  equipLoc = "INVTYPE_WRIST",    id = 1605, stats = {} }),
      [10] = makeItem({ equipSlot = 10, equipLoc = "INVTYPE_HAND",     id = 1606, stats = {} }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_HEAD",     id = 1611, stats = { SpellPower = 30 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_NECK",     id = 1612, stats = { SpellPower = 25 } }),
      makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_SHOULDER", id = 1613, stats = { SpellPower = 25 } }),
      makeItem({ bag = 0, slot = 4, equipLoc = "INVTYPE_CHEST",    id = 1614, stats = { SpellPower = 35 } }),
      makeItem({ bag = 0, slot = 5, equipLoc = "INVTYPE_WRIST",    id = 1615, stats = { Intellect = 1 } }),
      makeItem({ bag = 0, slot = 6, equipLoc = "INVTYPE_HAND",     id = 1616, stats = { Intellect = 1 } }),
    },
  })
  eq(res.status, "proposal", "Spec #7: pruned proposal succeeds")
  eq(res.stats.rawSwapCount, 6, "Spec #7: rawSwapCount == 6 before prune")
  eq(res.stats.prunedSwaps, 2, "Spec #7: prunedSwaps == 2")
  eq(#res.swaps, 4, "Spec #7: final swaps count == 4")
end

-- ── 8. Spec #8: Tank balanced vs survival-first ───────────────────────────────
do
  local totals = tankTotals({ defense = 440, hpMax = 5000, armor = 6000 })
  local worn = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1701, stats = { Strength = 25, Crit = 14 } }) }
  local bags = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1702, name = "Turtle Plate", stats = { Stamina = 80, Armor = 400 } }) }

  local resBal = BS.FindBestSet({
    spec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid", tankPosture = "balanced" },
    totals = totals, wornBySlot = worn, bagItems = bags,
  })
  eq(resBal.status, "about_even", "Spec #8: Tank balanced vetoes threat-losing survival upgrade")
  eq(#resBal.swaps, 0, "Spec #8: balanced returns 0 swaps")

  local resSurv = BS.FindBestSet({
    spec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid", tankPosture = "survival-first" },
    totals = totals, wornBySlot = worn, bagItems = bags,
  })
  eq(resSurv.status, "proposal", "Spec #8: same fixture under survival-first IS proposed")
  eq(#resSurv.swaps, 1, "Spec #8: survival-first proposes the chest")
end

-- ── 9. Spec #10: Upside asymmetry (Healer fightScale & Tank crit-cliff) ───────
do
  -- Healer fightScale crossing cTime == cMana: minMargin > 0.005 while band > margin
  local hSpec = { class = "SHAMAN", weightsKey = "resto", level = 60, context = "dungeon", clientRole = "HEALER", role = "spell" }
  local hTot = healerTotals({ manaPool = 3900, bonusHealing = 400, crit = 10, haste = 0, regenCasting = 38 })
  local hScorer = assert(Healer.prepareScorer(hSpec, hTot, { unmeasured = true }))
  local hEv = hScorer.evaluateDelta({ Healing = 20, MP5 = 150 })
  check(hEv.minMargin > 0.005 and hEv.band > hEv.margin, "Spec #10a fixture: Healer minMargin > 0.005 with band > margin")

  local hRes = BS.FindBestSet({
    spec = hSpec, totals = hTot,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1801, stats = {} }) },
    bagItems = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1802, stats = { Healing = 20, MP5 = 150 } }) },
  })
  eq(hRes.status, "proposal", "Spec #10a: Healer upside asymmetry clears §6 set gate")

  -- Tank crit-cliff: defense = 340 -> +100 Defense, -20 Stamina, -500 Armor
  local tSpec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid", tankPosture = "balanced" }
  local tTot = tankTotals({ defense = 340, hpMax = 5000, armor = 6000 })
  local tScorer = assert(Tank.prepareScorer(tSpec, tTot, { am1 = true, unmeasured = true }))
  local tEv = tScorer.evaluateDelta({ Defense = 100, Stamina = -20, Armor = -500 })
  check(tEv.minMargin > 0.005 and tEv.maxMargin > tEv.margin + 0.015,
    "Spec #10b fixture: Tank minMargin > 0.005 with large upside (minMargin=" .. tostring(tEv.minMargin) .. ", margin=" .. tostring(tEv.margin) .. ", maxMargin=" .. tostring(tEv.maxMargin) .. ")")

  local tRes = BS.FindBestSet({
    spec = tSpec, totals = tTot,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 1811, stats = { Stamina = 20, Armor = 500 } }) },
    bagItems = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 1812, stats = { Defense = 100 } }) },
  })
  eq(tRes.status, "proposal", "Spec #10b: Tank crit-cliff upside asymmetry clears §6 set gate")
end

-- ── 10. Spec #11: sup pinning (worn proc/Set locked; bag proc/Set excluded) ──
do
  local spec = { class = "WARRIOR", weightsKey = "arms", level = 60, context = "raid" }
  local totals = physTotals()
  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [13] = makeItem({
        equipSlot = 13, equipLoc = "INVTYPE_TRINKET", id = 1901, name = "Hand of Justice",
        lines = { "Hand of Justice", "Trinket", "Equip: 2% chance on hit to gain 1 extra attack." },
      }),
      [14] = makeItem({
        equipSlot = 14, equipLoc = "INVTYPE_TRINKET", id = 1902, name = "Plain Trinket",
        lines = { "Plain Trinket", "Trinket", "+5 Strength" },
      }),
    },
    bagItems = {
      makeItem({
        bag = 0, slot = 1, equipLoc = "INVTYPE_TRINKET", id = 1903, name = "Bag Proc Trinket",
        lines = { "Bag Proc Trinket", "Trinket", "+100 Attack Power", "Equip: Chance on hit to strike for 50 fire damage." },
      }),
      makeItem({
        bag = 0, slot = 2, equipLoc = "INVTYPE_TRINKET", id = 1904, name = "Set Bonus Trinket",
        lines = { "Set Bonus Trinket", "Trinket", "+100 Attack Power", "Set: +20 Strength" },
      }),
      makeItem({
        bag = 0, slot = 3, equipLoc = "INVTYPE_TRINKET", id = 1905, name = "Stat Stick Trinket",
        lines = { "Stat Stick Trinket", "Trinket", "+35 Strength" },
      }),
    },
  })
  eq(res.lockedSlots[13], "suppressive_worn", "Spec #11: worn proc trinket pins slot 13")
  eq(res.status, "proposal", "Spec #11: clean stat-stick proposed for unlocked slot 14")
  eq(#res.swaps, 1, "Spec #11: exactly 1 swap")
  local sw14 = findSwap(res, 14)
  check(sw14 ~= nil and sw14.id == 1905, "Spec #11: bag proc/set pieces excluded; stat-stick 1905 proposed into 14")
end

-- ── 11. Spec #12: 2H equipped -> slot 17 locked; no shield proposal ───────────
do
  local spec = { class = "PALADIN", weightsKey = "prot", level = 60, context = "dungeon" }
  local totals = {
    level = 60,
    hpPerStamina = 15,
    bonusDamage = 159,
    bonusHealing = 200,
    crit = 8,
    meleeCrit = 10,
    hit = 0,
    stats = { Strength = 180, Agility = 80, Stamina = 200, Intellect = 140, Spirit = 100, Armor = 6000 },
    tank = { hpMax = 5200, armor = 6200, defense = 440, dodge = 14, parry = 8, blockChance = 16, blockValue = 85, hpPerStamina = 15, level = 60, spellPower = 159, bonusHealing = 200 },
  }
  local res2H = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [16] = makeItem({ equipSlot = 16, equipLoc = "INVTYPE_2HWEAPON", id = 2001, lines = { "Two-Hand Sword", "Two-Hand", "Sword" } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_SHIELD", id = 2002, name = "Mega Shield", stats = { Stamina = 50, Armor = 2000, Block = 60, Defense = 20 } }),
    },
  })
  eq(res2H.lockedSlots[16], "weapon_locked", "Spec #12: slot 16 locked")
  eq(res2H.lockedSlots[17], "weapon_locked", "Spec #12: 2H equipped locks slot 17")
  eq(res2H.lockedSlots[18], "weapon_locked", "Spec #12: slot 18 locked")
  check(findSwap(res2H, 17) == nil, "Spec #12: no shield proposed when 2H equipped")

  -- Also verify off-hand weapon in slot 17 locks slot 17
  local resOHW = BS.FindBestSet({
    spec = { class = "ROGUE", weightsKey = "combat", level = 60, context = "raid" },
    totals = physTotals(),
    wornBySlot = {
      [16] = makeItem({ equipSlot = 16, equipLoc = "INVTYPE_WEAPONMAINHAND", id = 2003, lines = { "Main Sword", "Main Hand", "(50.0 damage per second)" } }),
      [17] = makeItem({ equipSlot = 17, equipLoc = "INVTYPE_WEAPONOFFHAND", id = 2004, lines = { "Off Sword", "Off Hand", "(40.0 damage per second)" } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_HOLDABLE", id = 2005, stats = { Agility = 40 } }),
    },
  })
  eq(resOHW.lockedSlots[17], "weapon_locked", "Spec #12b: off-hand weapon locks slot 17")
end

-- ── 12. Spec #13: Unique-Equipped & physical copy identity ────────────────────
do
  local spec = { class = "WARRIOR", weightsKey = "arms", level = 60, context = "raid" }
  local totals = physTotals()

  -- 13a: Two bag copies of same Unique-Equipped ring (id = 2101) -> never both equipped
  local uLine = { "Unique Ring", "Finger", "|cffffffffUnique-Equipped|r", "+40 Strength" }
  check(BS.IsUniqueEquipped(uLine) == true, "Spec #13 helper: BS.IsUniqueEquipped parses colored Unique-Equipped")
  check(BS.IsUniqueEquipped({ "Plain Ring", "Unique", "+10 Strength" }) == true, "Spec #13 helper: BS.IsUniqueEquipped parses Unique")
  check(BS.IsUniqueEquipped({ "Plain Ring", "+10 Strength" }) == false, "Spec #13 helper: non-unique returns false")

  local res13a = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [11] = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 2100, stats = { Strength = 2 } }),
      [12] = makeItem({ equipSlot = 12, equipLoc = "INVTYPE_FINGER", id = 2109, stats = { Strength = 2 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_FINGER", id = 2101, name = "Unique Ring A", lines = uLine }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_FINGER", id = 2101, name = "Unique Ring A", lines = uLine }),
    },
  })
  eq(res13a.status, "proposal", "Spec #13a: proposes 1 copy of Unique-Equipped ring")
  eq(#res13a.swaps, 1, "Spec #13a: NEVER proposes same Unique-Equipped itemID into both slots")

  -- 13b: Slot 11 already wears Unique-Equipped ring (id = 2101); bag has another copy (id = 2101)
  local res13b = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [11] = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 2101, name = "Worn Unique", lines = { "Unique Ring", "Unique-Equipped", "+40 Strength" } }),
      [12] = makeItem({ equipSlot = 12, equipLoc = "INVTYPE_FINGER", id = 2102, name = "Weak Ring", stats = { Strength = 2 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_FINGER", id = 2101, name = "Bag Unique Copy", lines = uLine }),
    },
  })
  eq(res13b.status, "about_even", "Spec #13b: refuses to pair bag copy of Unique-Equipped id with identical worn Unique-Equipped ring")
  eq(#res13b.swaps, 0, "Spec #13b: 0 swaps")

  -- 13c: Two distinct physical bag copies of NON-unique ring (id = 2105) CAN fill both 11 & 12
  local res13c = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [11] = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 2100, stats = { Strength = 2 } }),
      [12] = makeItem({ equipSlot = 12, equipLoc = "INVTYPE_FINGER", id = 2109, stats = { Strength = 2 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_FINGER", id = 2105, name = "Double Ring", stats = { Strength = 30 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_FINGER", id = 2105, name = "Double Ring", stats = { Strength = 30 } }),
    },
  })
  eq(res13c.status, "proposal", "Spec #13c: two physical copies of non-unique ring both proposed")
  eq(#res13c.swaps, 2, "Spec #13c: fills both ring slots")
  check(res13c.swaps[1].slot ~= res13c.swaps[2].slot, "Spec #13c: distinct physical bag slots used")
end

-- ── 13. Spec #14: Prune budget (0.25% cap) AND Tank crit-cap guard ───────────
do
  -- 14a: Five ~0.08% swaps + 1 big swap -> budget 0.25% stops pruning before dropping all 5
  local spec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" }
  local totals = casterTotals({ spellPower = 400, crit = 15, hit = 5, haste = 0 })
  local sc = assert(Caster.prepareScorer(spec, totals, { unmeasured = true }))
  -- Check +1 SpellPower gain: coeff = 0.857, baseDmg + effSP*coeff ~ 600 + 343 = 943 -> +1 SP is ~0.091% (< 0.1%!)
  local m1SP = sc.scoreDelta({ SpellPower = 1 })
  local frac1SP = (m1SP - sc.baseM) / sc.baseM
  check(frac1SP > 0.0005 and frac1SP < 0.001, "Spec #14a fixture: +1 SP gives ~0.08-0.095% (" .. tostring(frac1SP) .. ")")

  local res14a = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [1]  = makeItem({ equipSlot = 1,  equipLoc = "INVTYPE_HEAD",     id = 2201, stats = {} }),
      [2]  = makeItem({ equipSlot = 2,  equipLoc = "INVTYPE_NECK",     id = 2202, stats = {} }),
      [3]  = makeItem({ equipSlot = 3,  equipLoc = "INVTYPE_SHOULDER", id = 2203, stats = {} }),
      [5]  = makeItem({ equipSlot = 5,  equipLoc = "INVTYPE_CHEST",    id = 2204, stats = {} }),
      [6]  = makeItem({ equipSlot = 6,  equipLoc = "INVTYPE_WAIST",    id = 2205, stats = {} }),
      [7]  = makeItem({ equipSlot = 7,  equipLoc = "INVTYPE_LEGS",     id = 2206, stats = {} }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_HEAD",     id = 2211, stats = { SpellPower = 40 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_NECK",     id = 2212, stats = { SpellPower = 1 } }),
      makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_SHOULDER", id = 2213, stats = { SpellPower = 1 } }),
      makeItem({ bag = 0, slot = 4, equipLoc = "INVTYPE_CHEST",    id = 2214, stats = { SpellPower = 1 } }),
      makeItem({ bag = 0, slot = 5, equipLoc = "INVTYPE_WAIST",    id = 2215, stats = { SpellPower = 1 } }),
      makeItem({ bag = 0, slot = 6, equipLoc = "INVTYPE_LEGS",     id = 2216, stats = { SpellPower = 1 } }),
    },
  })
  eq(res14a.status, "proposal", "Spec #14a: proposal returned")
  eq(res14a.stats.rawSwapCount, 6, "Spec #14a: rawSwapCount == 6")
  check(res14a.stats.prunedSwaps > 0 and res14a.stats.prunedSwaps < 5,
    "Spec #14a: cumulative 0.25% budget binds (pruned " .. tostring(res14a.stats.prunedSwaps) .. " of 5)")
  check(#res14a.swaps >= 4, "Spec #14a: at least 3 small swaps + 1 big swap kept (got " .. tostring(#res14a.swaps) .. ")")

  -- 14b: Tank < 0.1% swap whose removal breaks crit-cap is refused by prune
  -- Baseline defense = 439.9 (0.004% crit taken). Bag slot 6 adds +1 Defense (brings to 440.9 -> critTakenPct == 0!).
  -- Dropping that +1 Defense loses < 0.1% M_surv yet breaks critTakenPct == 0!
  local tSpec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid", tankPosture = "survival-first" }
  local tTot = tankTotals({ defense = 439.9, hpMax = 5200, armor = 6500 })
  local tkSc = assert(Tank.prepareScorer(tSpec, tTot, { am1 = true, unmeasured = true }))
  local mBig = tkSc.scoreDelta({ Stamina = 40, Defense = 1 })
  local mNoDef = tkSc.scoreDelta({ Stamina = 40 })
  local defLoss = (mBig - mNoDef) / mBig
  check(defLoss > 0 and defLoss < 0.001, "Spec #14b fixture: dropping +1 Def loses < 0.1% (" .. tostring(defLoss) .. ")")

  local res14b = BS.FindBestSet({
    spec = tSpec,
    totals = tTot,
    wornBySlot = {
      [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2221, stats = {} }),
      [6] = makeItem({ equipSlot = 6, equipLoc = "INVTYPE_WAIST", id = 2222, stats = {} }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2223, name = "Big Stam", stats = { Stamina = 40 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_WAIST", id = 2224, name = "Cap Belt", stats = { Defense = 1 } }),
    },
  })
  eq(res14b.status, "proposal", "Spec #14b: proposal succeeds")
  eq(res14b.stats.prunedSwaps, 0, "Spec #14b: prune refuses to drop < 0.1% Defense swap that preserves crit-cap")
  eq(#res14b.swaps, 2, "Spec #14b: both swaps preserved")
  eq(res14b.eval.survival.cp.critTakenPct, 0, "Spec #14b: crit-cap preserved")
end

-- ── 14. Spec #15: Threat-first fallback ───────────────────────────────────────
do
  -- Under threat-first, with NO threat-promoting set (no tPos), a pure survival set
  -- with neutral threat (tNeg == false, sPos == true) IS proposed!
  local spec = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid", tankPosture = "threat-first" }
  local totals = tankTotals({ defense = 440, hpMax = 5000, armor = 6000 })
  local res = BS.FindBestSet({
    spec = spec,
    totals = totals,
    wornBySlot = {
      [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2301, stats = {} }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2302, name = "Pure Survival", stats = { Stamina = 50, Armor = 400 } }),
    },
  })
  eq(res.status, "proposal", "Spec #15: threat-first falls back to survival-promoting neutral-threat set")
  eq(res.posture, "threat-first", "Spec #15: posture recorded as threat-first")
  eq(#res.swaps, 1, "Spec #15: swap proposed")
end

-- ── 15. Spec #16: Worn-enchant floor (real Verdict.statTable) ─────────────────
do
  local spec = { class = "WARRIOR", weightsKey = "arms", level = 60, context = "raid" }
  local totals = physTotals()
  local wornLines = {
    "Worn Enchanted Chest",
    "Chest",
    "+20 Strength",
    "Enchanted: Strength +15",
  }
  -- Bag piece has +28 Strength (beats 20 base, loses to 20 + 15 = 35!) AND its own enchant is ignored on candidate side
  local bagSmallerLines = {
    "Unenchanted-Effective Bag Chest",
    "Chest",
    "+28 Strength",
    "Enchanted: Strength +15",
  }
  local resKeep = BS.FindBestSet({
    spec = spec, totals = totals,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2401, lines = wornLines }) },
    bagItems   = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2402, lines = bagSmallerLines }) },
  })
  eq(resKeep.status, "about_even", "Spec #16: worn enchant (+15 Str) makes 20+15=35 beat bag 28 (candidate enchant dropped)")
  eq(#resKeep.swaps, 0, "Spec #16: keeps enchanted worn piece")

  -- Bag piece with +45 Strength beats 35 even without counting candidate enchant
  local bagBiggerLines = {
    "Strong Bag Chest",
    "Chest",
    "+45 Strength",
  }
  local resWin = BS.FindBestSet({
    spec = spec, totals = totals,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2401, lines = wornLines }) },
    bagItems   = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2403, lines = bagBiggerLines }) },
  })
  eq(resWin.status, "proposal", "Spec #16b: +45 Str beats worn 20+15=35")
  eq(resWin.enchantNote, BS.ENCHANT_NOTE, "Spec #16b: ENCHANT_NOTE attached")
end

-- ── 16. Bonus Guardrails ──────────────────────────────────────────────────────
do
  -- 16a: Feral Bear out-of-form refusal + VerifyBearForm probe
  _G.GetShapeshiftFormID = function() return 0 end
  local okB, msgB = BS.VerifyBearForm()
  eq(okB, false, "Guardrail 16a: VerifyBearForm fails in humanoid form (0)")
  check(type(msgB) == "string" and msgB:find("Bear Form", 1, true) ~= nil, "Guardrail 16a: clear bear form message")

  local bearSpec = { class = "DRUID", weightsKey = "feral_bear", level = 60, context = "raid" }
  local bearTot = tankTotals({ defense = 440, hpMax = 6500, armor = 11000 })
  local resBlocked = BS.FindBestSet({
    spec = bearSpec, totals = bearTot,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2501, stats = {} }) },
    bagItems = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2502, stats = { Stamina = 40, Armor = 800 } }) },
  })
  eq(resBlocked.status, "blocked", "Guardrail 16a: Bear out-of-form blocks search")
  eq(resBlocked.cause, "bear_out_of_form", "Guardrail 16a: cause == bear_out_of_form")

  _G.GetShapeshiftFormID = function() return 8 end -- Dire Bear
  local okDire = BS.VerifyBearForm()
  eq(okDire, true, "Guardrail 16a: VerifyBearForm accepts Dire Bear (8)")
  local resBearOk = BS.FindBestSet({
    spec = bearSpec, totals = bearTot,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2501, stats = {} }) },
    bagItems = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2502, stats = { Stamina = 40, Armor = 800 } }) },
  })
  eq(resBearOk.status, "proposal", "Guardrail 16a: Bear in Dire Bear form succeeds")

  -- Fallback when GetShapeshiftFormID is absent
  _G.GetShapeshiftFormID = nil
  _G.GetShapeshiftForm = function() return 1 end
  _G.GetShapeshiftFormInfo = function(idx)
    if idx == 1 then return "Interface\\Icons\\Ability_Racial_BearForm", "Dire Bear Form", true, true end
  end
  eq(BS.VerifyBearForm(), true, "Guardrail 16a: fallback GetShapeshiftFormInfo Bear Form succeeds")
  _G.GetShapeshiftForm = function() return 0 end
  eq(BS.VerifyBearForm(), false, "Guardrail 16a: fallback fails closed when idx == 0")
  _G.GetShapeshiftForm = nil
  _G.GetShapeshiftFormInfo = nil
  eq(BS.VerifyBearForm(), false, "Guardrail 16a: fails closed when all shapeshift APIs absent")

  -- 16b: Healer uncalibrated Spirit zeroed + disclosed in ignored (PRIEST.disc;
  -- PRIEST.holy now prices spPerSpirit throughput per PRI-01)
  local hSpec = { class = "PRIEST", weightsKey = "disc", level = 60, context = "raid", clientRole = "HEALER", role = "spell" }
  local hTot = healerTotals({ spiritSlope = nil })
  local resSpirit = BS.FindBestSet({
    spec = hSpec, totals = hTot,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2511, stats = { Healing = 10 } }) },
    bagItems = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2512, stats = { Healing = 60, Spirit = 25 } }) },
  })
  eq(resSpirit.status, "proposal", "Guardrail 16b: Healer with uncalibrated Spirit proposes Healing upgrade (not refused)")
  check(hasValue(resSpirit.ignored, "Spirit"), "Guardrail 16b: Spirit disclosed in result.ignored")
  check(type(resSpirit.ignoredText) == "string" and resSpirit.ignoredText:find("Spirit", 1, true) ~= nil,
    "Guardrail 16b: Spirit appears in ignoredText (" .. tostring(resSpirit.ignoredText) .. ")")

  -- 16c: Tank (Tank U Threat) Haste refusal
  local tSpec = { class = "PALADIN", weightsKey = "prot", level = 60, context = "raid" }
  local tTot = {
    level = 60,
    hpPerStamina = 15,
    bonusDamage = 159,
    bonusHealing = 200,
    crit = 8,
    meleeCrit = 10,
    hit = 0,
    stats = { Strength = 180, Agility = 80, Stamina = 200, Intellect = 140, Spirit = 100, Armor = 6000 },
    tank = { hpMax = 5200, armor = 6200, defense = 440, dodge = 14, parry = 8, blockChance = 16, blockValue = 85, hpPerStamina = 15, level = 60, spellPower = 159, bonusHealing = 200 },
  }
  local resHaste = BS.FindBestSet({
    spec = tSpec, totals = tTot,
    wornBySlot = {
      [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2521, stats = { Stamina = 10, Haste = 10 } }),
      [7] = makeItem({ equipSlot = 7, equipLoc = "INVTYPE_LEGS",  id = 2522, stats = { Stamina = 10 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2523, stats = { Stamina = 50, Armor = 400 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_LEGS",  id = 2524, stats = { Stamina = 50, Haste = 15 } }),
      makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_LEGS",  id = 2525, stats = { Stamina = 35, Defense = 10 } }),
    },
  })
  eq(resHaste.lockedSlots[5], "refused_worn", "Guardrail 16c: Tank worn piece with Haste locks slot 5")
  check(resHaste.lockedSlots[7] == nil, "Guardrail 16c: Tank bag candidate with Haste does not lock slot 7")
  local sw7 = findSwap(resHaste, 7)
  check(sw7 ~= nil and sw7.id == 2525, "Guardrail 16c: Haste bag leg 2524 excluded; clean 2525 proposed")

  -- 16d: Caster excess-Healing & Healer excess-SpellDamage per-item gating
  local cSpec = { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" }
  local cTot = casterTotals()
  local eqSpellLines = { "Spellcaster Robe", "Chest", "Equip: Increases damage and healing done by magical spells and effects by up to 40." }
  local resExcess = BS.FindBestSet({
    spec = cSpec, totals = cTot,
    wornBySlot = { [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2531, stats = { SpellDamage = 10 } }) },
    bagItems = { makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2532, lines = eqSpellLines }) },
  })
  eq(resExcess.status, "proposal", "Guardrail 16d: Caster proposes combined damage+healing robe")
  check(not hasValue(resExcess.ignored, "Healing"), "Guardrail 16d: balanced Healing+SpellDamage has 0 excess Healing -> NOT in ignored")

  -- 16e: SearchLive combat refusal + bags-only (bank bags ignored)
  local COMBAT = true
  _G.InCombatLockdown = function() return COMBAT end
  _G.UnitAffectingCombat = function() return COMBAT end
  local containerCalls = 0
  _G.NUM_BAG_SLOTS = 4
  _G.C_Container = {
    GetContainerNumSlots = function() containerCalls = containerCalls + 1; return 4 end,
    GetContainerItemInfo = function() containerCalls = containerCalls + 1; return nil end,
  }
  local resCombat = BS.SearchLive({ spec = cSpec, totals = cTot })
  eq(resCombat.status, "blocked", "Guardrail 16e: SearchLive blocks in combat")
  eq(resCombat.cause, "combat", "Guardrail 16e: SearchLive combat cause == combat")
  eq(containerCalls, 0, "Guardrail 16e: SearchLive makes zero container reads in combat")

  COMBAT = false
  local bankTouched = false
  local liveLinks = {
    worn5 = itemLink(2601, "Weak Live Robe"),
    bag5  = itemLink(2602, "Bag Upgrade Robe"),
    bank5 = itemLink(2603, "Bank Mega Robe"),
  }
  local liveLines = {
    [liveLinks.worn5] = { "Weak Live Robe", "Chest", "+10 Spell Power" },
    [liveLinks.bag5]  = { "Bag Upgrade Robe", "Chest", "+35 Spell Power" },
    [liveLinks.bank5] = { "Bank Mega Robe", "Chest", "+200 Spell Power" },
  }
  local liveLoc = { [2601] = "INVTYPE_CHEST", [2602] = "INVTYPE_CHEST", [2603] = "INVTYPE_CHEST" }
  _G.GetInventoryItemLink = function(_, slot)
    if slot == 5 then return liveLinks.worn5 end
    return nil
  end
  _G.GetInventoryItemID = function(_, slot)
    if slot == 5 then return 2601 end
    return nil
  end
  _G.C_Item = {
    GetItemInfoInstant = function(id) return id, "Item", nil, liveLoc[id], 0, 4, 1 end,
    GetItemInfo = function(l) return nil, l end,
    GetItemIconByID = function(id) return 130000 + id end,
  }
  _G.C_PlayerInfo = { CanUseItem = function() return true end }
  _G.C_TooltipInfo = {
    GetHyperlink = function(l)
      local ls = liveLines[l]
      return ls and { lines = ls } or nil
    end,
  }
  _G.C_Container = {
    GetContainerNumSlots = function(bag)
      if bag == -1 or bag >= 5 then bankTouched = true end
      if bag == 0 then return 1 end
      if bag == 5 then return 1 end
      return 0
    end,
    GetContainerItemInfo = function(bag, slot)
      if bag == -1 or bag >= 5 then bankTouched = true end
      if bag == 0 and slot == 1 then return { hyperlink = liveLinks.bag5, itemID = 2602, iconFileID = 132602 } end
      if bag == 5 and slot == 1 then return { hyperlink = liveLinks.bank5, itemID = 2603, iconFileID = 132603 } end
      return nil
    end,
  }
  _G.ChestAdvisor = {
    _bankOpen = true,
    _bankBags = function() return { -1, 5, 6, 7, 8, 9, 10, 11 } end,
    buildSpec = function() return cSpec end,
    _totals = function() return cTot end,
  }
  local resLive = BS.SearchLive()
  eq(bankTouched, false, "Guardrail 16e: SearchLive NEVER touches bank bags (-1, 5..11) even when bank is open")
  eq(resLive.status, "proposal", "Guardrail 16e: SearchLive finds bag upgrade")
  eq(#resLive.swaps, 1, "Guardrail 16e: SearchLive proposes bag item")
  eq(resLive.swaps[1].id, 2602, "Guardrail 16e: SearchLive proposes 2602 (bag), never 2603 (bank)")

  -- 16f: Secret worn slot & half-locked pair slot & Physical/Caster multi-slot beam
  local resSec = BS.FindBestSet({
    spec = cSpec, totals = cTot,
    wornBySlot = {
      [11] = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 2701, secret = true }),
      [12] = makeItem({ equipSlot = 12, equipLoc = "INVTYPE_FINGER", id = 2702, stats = { SpellPower = 5 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_FINGER", id = 2703, stats = { SpellPower = 30 } }),
    },
  })
  eq(resSec.lockedSlots[11], "unreadable_worn", "Guardrail 16f: secret worn slot 11 locked as unreadable_worn")
  eq(resSec.status, "proposal", "Guardrail 16f: unlocked partner slot 12 still searches")
  eq(#resSec.swaps, 1, "Guardrail 16f: proposes into unlocked slot 12")
  eq(resSec.swaps[1].equipSlot, 12, "Guardrail 16f: swap targets slot 12")

  local pSpec = { class = "ROGUE", weightsKey = "combat", level = 60, context = "raid" }
  local pTot = physTotals({ attackPower = 800, weaponDps = 55, crit = 20, hit = 2, expertise = 1 })
  local resPhys = BS.FindBestSet({
    spec = pSpec, totals = pTot,
    wornBySlot = {
      [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 2711, stats = { Agility = 10 } }),
      [7] = makeItem({ equipSlot = 7, equipLoc = "INVTYPE_LEGS",  id = 2712, stats = { Agility = 10 } }),
    },
    bagItems = {
      makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 2713, stats = { Agility = 25, Hit = 20 } }),
      makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_LEGS",  id = 2714, stats = { Agility = 25, Expertise = 2 } }),
    },
  })
  eq(resPhys.status, "proposal", "Guardrail 16f: Physical multi-slot proposal succeeds")
  eq(#resPhys.swaps, 2, "Guardrail 16f: Physical proposes both Chest and Legs")

  -- 16g (audit R-29): the tooltip-line cache is the MODULE's, not one per
  -- search. Every click used to re-parse every candidate's lines; now a second
  -- search over the same bags reads none of them again, and a bag change
  -- invalidates the cache through the pack's own WatchEvents seam.
  local reg = nil
  for _, s in ipairs(WATCH) do
    for _, ev in ipairs(s.events or {}) do
      if ev == "BAG_UPDATE" then reg = s end
    end
  end
  check(type(reg) == "table",
    "Guardrail 16g: BestSet registers a bag/equipment watcher on pkg.WatchEvents")
  if type(reg) == "table" then
    local watchedEquip = false
    for _, ev in ipairs(reg.events or {}) do
      if ev == "PLAYER_EQUIPMENT_CHANGED" then watchedEquip = true end
    end
    check(watchedEquip, "Guardrail 16g: and it watches PLAYER_EQUIPMENT_CHANGED too")
  end

  local tipReads = 0
  _G.C_TooltipInfo = {
    GetHyperlink = function(l)
      tipReads = tipReads + 1
      local ls = liveLines[l]
      return ls and { lines = ls } or nil
    end,
  }

  -- Start from a known-dirty cache: 16e above already searched these bags, and
  -- a warm cache would hide the fill this leg is measuring.
  if type(reg) == "table" and type(reg.onEvent) == "function" then
    reg.onEvent(nil, "BAG_UPDATE")
  end
  tipReads = 0
  local firstRes = BS.SearchLive()
  local firstReads = tipReads
  check(firstReads > 0,
    "Guardrail 16g: the first search reads candidate tooltip lines (got " .. tostring(firstReads) .. ")")
  eq(firstRes.status, "proposal", "Guardrail 16g: the first search still proposes")

  tipReads = 0
  local secondRes = BS.SearchLive()
  eq(tipReads, 0,
    "Guardrail 16g: a second search over the same bags reads no tooltip lines again")
  eq(secondRes.status, "proposal", "Guardrail 16g: the second search answers from the cache")
  eq(#secondRes.swaps, 1, "Guardrail 16g: and proposes the same swap")

  -- A bag change marks it dirty: the next search re-reads.
  if type(reg) == "table" and type(reg.onEvent) == "function" then
    reg.onEvent(nil, "BAG_UPDATE")
    tipReads = 0
    BS.SearchLive()
    check(tipReads > 0,
      "Guardrail 16g: a bag change invalidates the cache — the next search re-reads ("
        .. tostring(tipReads) .. ")")

    -- A burst coalesces: twenty events cost one refill, not twenty.
    for _ = 1, 20 do reg.onEvent(nil, "BAG_UPDATE") end
    tipReads = 0
    BS.SearchLive()
    eq(tipReads, firstReads,
      "Guardrail 16g: a burst of bag events coalesces into one cache refill")

    reg.onEvent(nil, "PLAYER_EQUIPMENT_CHANGED")
    tipReads = 0
    BS.SearchLive()
    check(tipReads > 0, "Guardrail 16g: an equipment change invalidates the cache too")
  end
  -- N31-T1: Unique-Equipped ID in a locked worn slot blocks a duplicate bag copy
  do
    local resU = BS.FindBestSet({
      spec = { class = "WARRIOR", weightsKey = "fury", level = 60, context = "raid" },
      totals = { level = 60, physical = { attackPower = 900, weaponDps = 55, weaponSpeed = 2.4, crit = 25, hit = 6, expertise = 0, haste = 0, level = 60 } },
      wornBySlot = {
        -- Slot 11 is locked as unreadable_worn (unknown stat line) while carrying a Unique-Equipped item ID.
        [11] = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 9901, uniqueEquipped = true,
          lines = { "Alice's Locked Ring", "Unique-Equipped", "Finger", "+500 MysteryStat" } }),
        [12] = makeItem({ equipSlot = 12, equipLoc = "INVTYPE_FINGER", id = 9902, stats = { Strength = 5 } }),
      },
      bagItems = {
        makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_FINGER", id = 9901, uniqueEquipped = true,
          stats = { Strength = 40 } }),
      },
    })
    check(resU.lockedSlots[11] ~= nil, "N31-T1: locked worn ring slot 11 is locked")
    eq(resU.status, "about_even", "N31-T1: duplicate Unique-Equipped bag ring blocked by locked slot 11")
  end

  -- B4-10: Secret container fields (data, data.lines, ln, non-string field)
  do
    local SEC = setmetatable({ __sec = true }, {
      __tostring = function() error("tostring on secret sentinel") end,
    })
    local origIsSec = _G.issecretvalue
    _G.issecretvalue = function(v) return rawequal(v, SEC) end
    local cLink = itemLink(2801, "Secret Test Chest")
    local wLink = itemLink(2802, "Normal Chest")
    _G.GetInventoryItemLink = function(_, slot) return slot == 5 and wLink or nil end
    _G.GetInventoryItemID = function(_, slot) return slot == 5 and 2802 or nil end
    _G.C_Item = {
      GetItemInfoInstant = function(id) return id, "Item", nil, "INVTYPE_CHEST", 0, 4, 1 end,
      GetItemInfo = function(l) return nil, l end,
      GetItemIconByID = function(id) return 130000 + id end,
    }
    _G.C_Container = {
      GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
      GetContainerItemInfo = function(bag, slot)
        if bag == 0 and slot == 1 then return { hyperlink = cLink, itemID = 2801, iconFileID = 132801 } end
        return nil
      end,
    }
    local tipMode = "secret_data"
    local tipCalls = 0
    _G.C_TooltipInfo = {
      GetHyperlink = function(l)
        if l == wLink then return { lines = { "Normal Chest", "Chest", "+5 Spell Power" } } end
        tipCalls = tipCalls + 1
        if tipMode == "secret_data" then return SEC end
        if tipMode == "secret_lines" then return { lines = SEC } end
        if tipMode == "secret_ln" then return { lines = { SEC, { leftText = SEC, rightText = "x" } } } end
        if tipMode == "nil_transient" then return nil end
        return { lines = { "Secret Test Chest", "Chest", "+20 Spell Power" } }
      end,
    }
    _G.ChestAdvisor = {
      buildSpec = function() return { class = "MAGE", weightsKey = "fire", level = 60, context = "raid" } end,
      _totals = function() return casterTotals() end,
    }
    for _, mode in ipairs({ "secret_data", "secret_lines", "secret_ln" }) do
      tipMode = mode
      if reg then reg.onEvent(nil, "BAG_UPDATE") end
      local okS, rS = pcall(BS.SearchLive)
      check(okS and type(rS) == "table", "B4-10: SearchLive survives " .. mode)
    end
    -- B4-12: transient nil read must NOT be cached permanently as false.
    tipMode = "nil_transient"
    if reg then reg.onEvent(nil, "BAG_UPDATE") end
    tipCalls = 0
    BS.SearchLive()
    local callsAfterNil = tipCalls
    tipMode = "ok"
    BS.SearchLive()
    check(callsAfterNil >= 1 and tipCalls > callsAfterNil,
      "B4-12: transient nil tooltip read is retried on next search (not pinned as false)")
    _G.issecretvalue = origIsSec
  end

  -- B4-13: O(N log N) sweep-line extractTankFrontier equivalence + scale
  do
    local function refFrontier(states)
      local f = {}
      for i = 1, #states do
        local b = states[i]
        local dom = false
        for j = 1, #states do
          if i ~= j then
            local a = states[j]
            if a.M_surv >= b.M_surv - 1e-12 and a.M_threat >= b.M_threat - 1e-12 then
              if a.M_surv > b.M_surv + 1e-12 or a.M_threat > b.M_threat + 1e-12
                or a.swapCount < b.swapCount
                or (a.swapCount == b.swapCount and a.swapKey < b.swapKey) then
                dom = true
                break
              end
            end
          end
        end
        if not dom then f[#f + 1] = b end
      end
      return f
    end
    local seed = 42
    local function rnd()
      seed = (seed * 1103515245 + 12345) % 2147483648
      return seed / 2147483648
    end
    -- Build states with exact ties, epsilon-close values, and distinct points.
    local items = {}
    for i = 1, 120 do
      local m1 = (i % 10 == 0) and 1.0 or (i % 10 == 1 and (1.0 + 5e-13) or (0.8 + rnd() * 0.4))
      local m2 = (i % 7 == 0) and 1.0 or (0.8 + rnd() * 0.4)
      items[#items + 1] = { M_surv = m1, M_threat = m2, swapCount = (i % 4), swapKey = string.format("%04d", i) }
    end
    local tSpec = { class = "PALADIN", weightsKey = "prot", level = 60, context = "raid", tankPosture = "balanced" }
    local tTot = {
      level = 60, hpPerStamina = 15, bonusDamage = 159, bonusHealing = 200, crit = 8, meleeCrit = 10, hit = 0,
      stats = { Strength = 180, Agility = 80, Stamina = 200, Intellect = 140, Spirit = 100, Armor = 6000 },
      tank = { hpMax = 5200, armor = 6200, defense = 440, dodge = 14, parry = 8, blockChance = 16, blockValue = 85, hpPerStamina = 15, level = 60, spellPower = 159, bonusHealing = 200 },
    }
    -- Smoke-test FindBestSet tank beam (calls extractTankFrontier) with many bag items.
    local bags = {}
    for i = 1, 20 do
      bags[#bags + 1] = makeItem({ bag = 0, slot = i, equipLoc = (i <= 10 and "INVTYPE_CHEST" or "INVTYPE_LEGS"),
        id = 7000 + i, stats = { Stamina = 10 + i * 2, Armor = 100 + i * 10, Strength = (i % 5) * 4 } })
    end
    local resTank = BS.FindBestSet({
      spec = tSpec, totals = tTot,
      wornBySlot = {
        [5] = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 7901, stats = { Stamina = 5 } }),
        [7] = makeItem({ equipSlot = 7, equipLoc = "INVTYPE_LEGS",  id = 7902, stats = { Stamina = 5 } }),
      },
      bagItems = bags,
    })
    check(resTank.status == "proposal" and #refFrontier(items) > 0,
      "B4-13: tank FindBestSet beam runs cleanly with O(N log N) frontier sweep")

    -- Direct regression test against the shipped extractTankFrontier body for
    -- equal-M_surv epsilon-cluster pairs where a later state (j > i) dominates
    -- via swapCount/swapKey tie-breaker.
    local bsFile = assert(io.open(root .. "/MightiePack/Modules/Models/BestSet.lua", "r"))
    local bsSrc = bsFile:read("*a")
    bsFile:close()
    local fnSrc = bsSrc:match("(local function extractTankFrontier%(states%).-\nend)\n\nlocal function selectTankBeam")
    check(type(fnSrc) == "string", "B4-13: extracted shipped extractTankFrontier source")
    local chunk = fnSrc and assert(loadstring(fnSrc .. "\nreturn extractTankFrontier"))
    local shippedFrontier = chunk and chunk()
    local function keysOf(list)
      local k = {}
      for _, st in ipairs(list) do k[#k + 1] = st.swapKey end
      table.sort(k)
      return table.concat(k, ",")
    end
    local repro1 = {
      { M_surv = 1.0, M_threat = 1.0 + 5e-13, swapCount = 5, swapKey = "b" },
      { M_surv = 1.0, M_threat = 1.0,         swapCount = 1, swapKey = "a" },
    }
    local f1 = shippedFrontier(repro1)
    eq(keysOf(f1), keysOf(refFrontier(repro1)), "B4-13 repro1: matches O(N^2) reference")
    eq(keysOf(f1), "a", "B4-13 repro1: later state 'a' dominates 'b' via swapCount/swapKey")

    local repro2 = {
      { M_surv = 1.0, M_threat = 1.0 + 8e-13, swapCount = 5, swapKey = "c" },
      { M_surv = 1.0, M_threat = 1.0 + 4e-13, swapCount = 3, swapKey = "b" },
      { M_surv = 1.0, M_threat = 1.0,         swapCount = 1, swapKey = "a" },
    }
    local f2 = shippedFrontier(repro2)
    eq(keysOf(f2), keysOf(refFrontier(repro2)), "B4-13 repro2: matches O(N^2) reference")
    eq(keysOf(f2), "a", "B4-13 repro2: later state 'a' dominates 'b' and 'c' via swapCount/swapKey")

    -- Randomized epsilon-cluster equivalence check (500 trials).
    local clusterDiffs = 0
    for _ = 1, 500 do
      local trial = {}
      local m = 2 + math.floor(rnd() * 10)
      for k = 1, m do
        local sOff = (math.floor(rnd() * 5) - 2) * 4e-13
        local tOff = (math.floor(rnd() * 5) - 2) * 4e-13
        trial[k] = {
          M_surv = 1.0 + sOff,
          M_threat = 1.0 + tOff,
          swapCount = math.floor(rnd() * 6),
          swapKey = string.char(96 + k),
        }
      end
      if keysOf(shippedFrontier(trial)) ~= keysOf(refFrontier(trial)) then
        clusterDiffs = clusterDiffs + 1
      end
    end
    eq(clusterDiffs, 0, "B4-13: 500 randomized epsilon-cluster trials match O(N^2) reference")
  end
end

print(string.format("best_set_engine_spec: %d/%d checks passed", checks - failed, checks))
os.exit(failed == 0 and 0 or 1)
