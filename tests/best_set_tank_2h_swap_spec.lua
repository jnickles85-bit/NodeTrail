-- best_set_tank_2h_swap_spec.lua — Tank 2H-to-1H+Shield bundle search,
-- blocker riders, prune atomicity, Holdable vs Shield dominance, and guards.
--
-- Run from the repo root:  lua5.1 tests/best_set_tank_2h_swap_spec.lua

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

local function findSwap(res, equipSlot)
  if type(res) ~= "table" or type(res.swaps) ~= "table" then return nil end
  for _, sw in ipairs(res.swaps) do
    if sw.equipSlot == equipSlot then return sw end
  end
  return nil
end

local function contains(haystack, needle)
  return type(haystack) == "string" and type(needle) == "string"
    and haystack:find(needle, 1, true) ~= nil
end

local NO_WEAPONS_NOTE = "Weapons weren't judged: you're wearing a two-hander and have no one-hander or shield in your bags"
local NO_1H_NOTE = "Weapons weren't judged: you're wearing a two-hander and have no one-hander in your bags"

-- Minimal WoW client environment for Touchstone + Models
_G.UnitLevel = function() return 60 end
_G.UnitClass = function() return "Paladin", "PALADIN", 2 end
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
assert(loadfile(MODELS .. "Physical.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "Caster.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "Healer.lua"))("MightiePack", pkg)
local Tank = assert(loadfile(MODELS .. "Tank.lua"))("MightiePack", pkg)
local Threat = assert(loadfile(MODELS .. "Threat.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "TankAuthority.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "HealerAuthority.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "CasterAuthority.lua"))("MightiePack", pkg)
assert(loadfile(MODELS .. "PhysicalAuthority.lua"))("MightiePack", pkg)
local BS = assert(loadfile(MODELS .. "BestSet.lua"))("MightiePack", pkg)

-- ── Fixture helpers ───────────────────────────────────────────────────────────

local function itemLink(id, name)
  return string.format("|cffa335ee|Hitem:%d::::::::60:1::::::|h[%s]|h|r", id, name or ("Item " .. id))
end

local function makeItem(opts)
  local id = opts.id
  local name = opts.name or ("Item " .. tostring(id))
  return {
    bag = opts.bag,
    slot = opts.slot,
    equipSlot = opts.equipSlot,
    equipLoc = opts.equipLoc,
    id = id,
    name = name,
    link = opts.link or itemLink(id, name),
    lines = opts.lines,
    stats = opts.stats,
    sup = opts.sup,
    uniqueEquipped = opts.uniqueEquipped,
    canUse = opts.canUse,
  }
end

local function makeWeaponLines(name, headerLabel, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    headerLabel,
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
  return out
end

local function make2H(opts)
  local minD = math.floor(opts.dps * opts.speed * 0.8 + 0.5)
  local maxD = math.floor(opts.dps * opts.speed * 1.2 + 0.5)
  local extras = opts.extras or {}
  local lines = makeWeaponLines(opts.name, "Two-Hand  Mace", minD, maxD, opts.speed, unpack(extras))
  return makeItem({
    bag = opts.bag,
    slot = opts.slot,
    equipSlot = opts.equipSlot,
    equipLoc = "INVTYPE_2HWEAPON",
    id = opts.id,
    name = opts.name,
    lines = lines,
  })
end

local function make1H(opts)
  local minD = math.floor(opts.dps * opts.speed * 0.8 + 0.5)
  local maxD = math.floor(opts.dps * opts.speed * 1.2 + 0.5)
  local extras = opts.extras or {}
  local lines = makeWeaponLines(opts.name, opts.header or "One-Hand  Sword", minD, maxD, opts.speed, unpack(extras))
  return makeItem({
    bag = opts.bag,
    slot = opts.slot,
    equipSlot = opts.equipSlot,
    equipLoc = opts.equipLoc or "INVTYPE_WEAPON",
    id = opts.id,
    name = opts.name,
    lines = lines,
  })
end

local function protPalSpec(lv, posture, ctx)
  return {
    class = "PALADIN",
    weightsKey = "prot",
    level = lv or 60,
    context = ctx or "dungeon",
    role = "spell",
    clientRole = "TANK",
    tankPosture = posture or "balanced",
    order = V.classRoleOrder("PALADIN", "spell"),
  }
end

local function protPalTotals2H(lv, spd, opts)
  local o = opts or {}
  local lvl = lv or 60
  local rr = lvl / 60
  return {
    level = lvl,
    pool = 2400 * rr,
    regenCasting = 10,
    crit = o.crit or 6,
    meleeCrit = o.meleeCrit or 9,
    hit = o.hit or 0,
    haste = 0,
    hpPerStamina = 15,
    bonusDamage = o.spellPower or (150 * rr),
    bonusHealing = o.bonusHealing or (180 * rr),
    stats = {
      Strength = o.strength or (180 * rr),
      Agility = o.agility or (80 * rr),
      Stamina = o.stamina or (230 * rr),
      Intellect = o.intellect or (140 * rr),
      Spirit = 100 * rr,
      Armor = o.armor or (5000 * rr),
    },
    tank = {
      hpMax = o.hpMax or (4600 * rr),
      armor = o.armor or (5000 * rr),
      defense = o.defense or (5 * lvl),
      dodge = o.dodge or 10,
      parry = o.parry or 7,
      blockChance = o.blockChance or 0,
      blockValue = o.blockValue or 0,
      hpPerStamina = 15,
      level = lvl,
      weaponSpeed = spd or 3.6,
      spellPower = o.spellPower or (150 * rr),
      bonusHealing = o.bonusHealing or (180 * rr),
    },
  }
end

local function protWarSpec(lv, posture, ctx)
  return {
    class = "WARRIOR",
    weightsKey = "prot",
    level = lv or 60,
    context = ctx or "dungeon",
    role = "melee",
    clientRole = "TANK",
    tankPosture = posture or "balanced",
    order = V.classRoleOrder("WARRIOR", "tank"),
  }
end

local function protWarTotals2H(lv, spd, dps, opts)
  local o = opts or {}
  local lvl = lv or 60
  return {
    level = lvl,
    pool = 0,
    regenCasting = 0,
    crit = o.crit or 10,
    meleeCrit = o.meleeCrit or 10,
    hit = o.hit or 2,
    haste = 0,
    hpPerStamina = 15,
    stats = {
      Strength = o.strength or 210,
      Agility = o.agility or 110,
      Stamina = o.stamina or 280,
      Armor = o.armor or 5500,
    },
    tank = {
      hpMax = o.hpMax or 4800,
      armor = o.armor or 5500,
      defense = o.defense or (5 * lvl),
      dodge = o.dodge or 10,
      parry = o.parry or 8,
      blockChance = o.blockChance or 0,
      blockValue = o.blockValue or 0,
      hpPerStamina = 15,
      level = lvl,
      weaponSpeed = spd or 3.6,
    },
    threat = {
      attackPower = o.attackPower or 800,
      weaponDps = dps or 55,
      weaponSpeed = spd or 3.6,
      crit = o.crit or 10,
      hit = o.hit or 2,
      expertise = 0,
      blockChance = o.blockChance or 0,
      blockValue = o.blockValue or 0,
      strength = o.strength or 210,
      agility = o.agility or 110,
      level = lvl,
    },
  }
end

local function protPalTotals1H(lv, spd)
  return protPalTotals2H(lv, spd, { blockChance = 16, blockValue = 90, armor = 6500 })
end

local function protWarTotals1H(lv, spd, dps)
  return protWarTotals2H(lv, spd, dps, { blockChance = 16, blockValue = 110, armor = 7000 })
end

-- ── 0. Exported rider constants ───────────────────────────────────────────────
eq(BS.TANK_2H_NO_WEAPONS_NOTE, NO_WEAPONS_NOTE, "0: BS.TANK_2H_NO_WEAPONS_NOTE exact copy")
eq(BS.TANK_2H_NO_1H_NOTE, NO_1H_NOTE, "0: BS.TANK_2H_NO_1H_NOTE exact copy")

-- ── 1. Core: Prot Paladin L60 & L48 wearing 2H swap to 1H + Shield ────────────
do
  for _, case in ipairs({
    {
      label = "Prot Pal L60",
      lv = 60,
      worn2H = make2H({ equipSlot = 16, id = 3001, name = "Heavy Maul", dps = 52, speed = 3.6, extras = { "+20 Strength", "+20 Stamina" } }),
      cand1H = make1H({ bag = 0, slot = 1, id = 3002, name = "Bastion Blade", dps = 45, speed = 1.8, extras = { "+10 Strength", "+12 Stamina" } }),
      candSh = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_SHIELD", id = 3003, name = "Bulwark of Dawn", stats = { Armor = 1800, Stamina = 18, Defense = 12, Block = 45 } }),
    },
    {
      label = "Prot Pal L48",
      lv = 48,
      worn2H = make2H({ equipSlot = 16, id = 3011, name = "Sledge of Valor", dps = 36, speed = 3.5, extras = { "+14 Strength", "+14 Stamina" } }),
      cand1H = make1H({ bag = 0, slot = 1, id = 3012, name = "Warden's Longsword", dps = 32, speed = 1.9, extras = { "+8 Strength", "+8 Stamina" } }),
      candSh = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_SHIELD", id = 3013, name = "Aegis of Maraudon", stats = { Armor = 1300, Stamina = 14, Defense = 8, Block = 32 } }),
    },
  }) do
    local res = BS.FindBestSet({
      spec = protPalSpec(case.lv, "balanced", "dungeon"),
      totals = protPalTotals2H(case.lv, 3.6),
      wornBySlot = { [16] = case.worn2H },
      bagItems = { case.cand1H, case.candSh },
    })
    eq(res.status, "proposal", case.label .. ": proposes 1H+shield swap from worn 2H")
    eq(res.lockedSlots[16], nil, case.label .. ": slot 16 unlocked")
    eq(res.lockedSlots[17], nil, case.label .. ": slot 17 unlocked")
    eq(res.weaponNote, nil, case.label .. ": weaponNote is nil when judged")
    check(res.stats.evaluatedStates > 1, case.label .. ": evaluatedStates > 1 (got " .. tostring(res.stats.evaluatedStates) .. ")")
    local sw16 = findSwap(res, 16)
    local sw17 = findSwap(res, 17)
    check(sw16 ~= nil and sw16.id == case.cand1H.id and sw16.name == case.cand1H.name,
      case.label .. ": proposes exact 1H sword into slot 16")
    check(sw17 ~= nil and sw17.id == case.candSh.id and sw17.name == case.candSh.name,
      case.label .. ": proposes exact shield into slot 17")
  end
end

-- ── 2. Prot Warrior parity: L60 Dungeon/Balanced wearing 2H ───────────────────
do
  local worn2H = make2H({ equipSlot = 16, id = 3101, name = "Iron Greataxe", dps = 55, speed = 3.6, extras = { "+20 Strength", "+20 Stamina" } })
  local cand1H = make1H({ bag = 0, slot = 1, id = 3102, name = "Defender's Cleaver", dps = 48, speed = 1.8, extras = { "+10 Strength", "+12 Stamina" } })
  local candSh = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_SHIELD", id = 3103, name = "Drillborer Wall", stats = { Armor = 2000, Stamina = 20, Defense = 15, Block = 55 } })

  local res = BS.FindBestSet({
    spec = protWarSpec(60, "balanced", "dungeon"),
    totals = protWarTotals2H(60, 3.6, 55),
    wornBySlot = { [16] = worn2H },
    bagItems = { cand1H, candSh },
  })
  eq(res.status, "proposal", "Prot War L60: proposes 1H+shield swap from worn 2H")
  eq(res.lockedSlots[16], nil, "Prot War L60: slot 16 unlocked")
  eq(res.lockedSlots[17], nil, "Prot War L60: slot 17 unlocked")
  eq(res.weaponNote, nil, "Prot War L60: weaponNote is nil")
  check(res.stats.evaluatedStates > 1, "Prot War L60: evaluatedStates > 1")
  local sw16 = findSwap(res, 16)
  local sw17 = findSwap(res, 17)
  check(sw16 ~= nil and sw16.id == 3102 and sw16.name == "Defender's Cleaver",
    "Prot War L60: proposes Defender's Cleaver into slot 16")
  check(sw17 ~= nil and sw17.id == 3103 and sw17.name == "Drillborer Wall",
    "Prot War L60: proposes Drillborer Wall into slot 17")
end

-- ── 3. Multiple combos (2x 1H + 2x shields) in both bag orderings ─────────────
do
  local worn2H = make2H({ equipSlot = 16, id = 3201, name = "Old Warmaul", dps = 50, speed = 3.6, extras = { "+18 Strength", "+18 Stamina" } })
  local mhWeak = make1H({ bag = 0, slot = 1, id = 3202, name = "Dull Shortsword", dps = 34, speed = 2.0, extras = { "+5 Stamina" } })
  local mhBest = make1H({ bag = 0, slot = 2, id = 3203, name = "Quel'Serrar Clone", dps = 52, speed = 1.8, extras = { "+15 Stamina", "+10 Defense" } })
  local shWeak = makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_SHIELD", id = 3204, name = "Wooden Buckler", stats = { Armor = 1100, Stamina = 6, Block = 20 } })
  local shBest = makeItem({ bag = 0, slot = 4, equipLoc = "INVTYPE_SHIELD", id = 3205, name = "Elementium Wall", stats = { Armor = 2400, Stamina = 24, Defense = 14, Block = 60 } })

  for _, order in ipairs({
    { name = "weak-first", bags = { mhWeak, shWeak, mhBest, shBest } },
    { name = "best-first", bags = { mhBest, shBest, mhWeak, shWeak } },
    { name = "interleaved", bags = { mhWeak, shBest, mhBest, shWeak } },
  }) do
    local res = BS.FindBestSet({
      spec = protPalSpec(60, "balanced", "dungeon"),
      totals = protPalTotals2H(60, 3.6),
      wornBySlot = { [16] = worn2H },
      bagItems = order.bags,
    })
    eq(res.status, "proposal", "Multi-combo (" .. order.name .. "): proposal returned")
    check(res.stats.evaluatedStates >= 5,
      "Multi-combo (" .. order.name .. "): evaluatedStates >= 5 (got " .. tostring(res.stats.evaluatedStates) .. ")")
    local sw16 = findSwap(res, 16)
    local sw17 = findSwap(res, 17)
    check(sw16 ~= nil and sw16.id == 3203 and sw16.name == "Quel'Serrar Clone",
      "Multi-combo (" .. order.name .. "): picks best 1H (Quel'Serrar Clone)")
    check(sw17 ~= nil and sw17.id == 3205 and sw17.name == "Elementium Wall",
      "Multi-combo (" .. order.name .. "): picks best shield (Elementium Wall)")
  end
end

-- ── 4. Gate rejection: strong 2H vs weak 1H + tiny shield ─────────────────────
do
  local strong2H = make2H({ equipSlot = 16, id = 3301, name = "Titans' Greathammer", dps = 75, speed = 3.6, extras = { "+40 Strength", "+40 Stamina", "+50 Spell Power" } })
  local weak1H = make1H({ bag = 0, slot = 1, id = 3302, name = "Rusty Dirk", dps = 14, speed = 2.6 })
  local tinySh = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_SHIELD", id = 3303, name = "Cardboard Lid", stats = { Armor = 200, Block = 5 } })

  local res = BS.FindBestSet({
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals2H(60, 3.6, { spellPower = 200 }),
    wornBySlot = { [16] = strong2H },
    bagItems = { weak1H, tinySh },
  })
  eq(res.status, "about_even", "Gate rejection: strong 2H keeps worn gear (about_even)")
  eq(res.cause, "under_gate", "Gate rejection: cause == under_gate")
  eq(res.weaponNote, nil, "Gate rejection: weaponNote is nil because weapons were judged")
  check(res.stats.evaluatedStates >= 2,
    "Gate rejection: evaluatedStates >= 2 (got " .. tostring(res.stats.evaluatedStates) .. ")")
end

-- ── 5. 1H-only (no shield) and Holdable vs Shield dominance ───────────────────
do
  -- 5a: Only a 1H weapon in bags (no shield/holdable) -> (1H, nil) scored without crash
  local worn2H = make2H({ equipSlot = 16, id = 3401, name = "Worn Two-Hander", dps = 55, speed = 3.6, extras = { "+20 Strength", "+20 Stamina" } })
  local only1H = make1H({ bag = 0, slot = 1, id = 3402, name = "Lonely Sword", dps = 40, speed = 2.0, extras = { "+10 Stamina" } })
  local okCall, resOnly = pcall(BS.FindBestSet, {
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals2H(60, 3.6),
    wornBySlot = { [16] = worn2H },
    bagItems = { only1H },
  })
  check(okCall and type(resOnly) == "table", "5a 1H-only: does not crash")
  if okCall and type(resOnly) == "table" then
    eq(resOnly.lockedSlots[16], nil, "5a 1H-only: slot 16 unlocked")
    eq(resOnly.lockedSlots[17], nil, "5a 1H-only: slot 17 unlocked")
    eq(resOnly.weaponNote, nil, "5a 1H-only: weaponNote is nil")
    check(resOnly.stats.evaluatedStates >= 2,
      "5a 1H-only: (1H, nil) evaluated (got " .. tostring(resOnly.stats.evaluatedStates) .. ")")
  end

  -- 5b: High-Stamina Holdable must NOT unlock shield-gated value or Pareto-dominate Shield
  local cand1H = make1H({ bag = 0, slot = 1, id = 3412, name = "Sunforged Blade", dps = 46, speed = 1.8, extras = { "+12 Stamina", "+10 Strength" } })
  local holdable = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_HOLDABLE", id = 3413, name = "Orb of Massive Stamina", stats = { Stamina = 40, Armor = 100 } })
  local shield = makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_SHIELD", id = 3414, name = "Real Steel Shield", stats = { Armor = 1800, Stamina = 15, Defense = 10, Block = 45 } })

  for _, order in ipairs({
    { name = "holdable-first", bags = { cand1H, holdable, shield } },
    { name = "shield-first", bags = { cand1H, shield, holdable } },
  }) do
    local res = BS.FindBestSet({
      spec = protPalSpec(60, "balanced", "dungeon"),
      totals = protPalTotals2H(60, 3.6),
      wornBySlot = { [16] = worn2H },
      bagItems = order.bags,
    })
    eq(res.status, "proposal", "5b Holdable vs Shield (" .. order.name .. "): proposal returned")
    local sw16 = findSwap(res, 16)
    local sw17 = findSwap(res, 17)
    check(sw16 ~= nil and sw16.id == 3412, "5b (" .. order.name .. "): 1H proposed")
    check(sw17 ~= nil and sw17.id == 3414 and sw17.name == "Real Steel Shield",
      "5b (" .. order.name .. "): Shield wins over Holdable (got " .. tostring(sw17 and sw17.name) .. ")")
  end
end

-- ── 6. Prune-pass atomicity ───────────────────────────────────────────────────
do
  -- 6a: Winning (1H, Shield) bundle + ring upgrade -> both 16 and 17 stay paired atomically
  local worn2H = make2H({ equipSlot = 16, id = 3501, name = "Starter Maul", dps = 50, speed = 3.6, extras = { "+18 Strength", "+18 Stamina" } })
  local wornRing = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 3502, name = "Worn Band", stats = { Stamina = 5 } })
  local cand1H = make1H({ bag = 0, slot = 1, id = 3503, name = "Keeper Blade", dps = 46, speed = 1.8, extras = { "+10 Strength", "+12 Stamina" } })
  local candSh = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_SHIELD", id = 3504, name = "Keeper Shield", stats = { Armor = 1800, Stamina = 18, Defense = 12, Block = 45 } })
  local candRing = makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_FINGER", id = 3505, name = "Big Ring", stats = { Stamina = 30, Armor = 150 } })

  local resKeep = BS.FindBestSet({
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals2H(60, 3.6),
    wornBySlot = { [16] = worn2H, [11] = wornRing },
    bagItems = { cand1H, candSh, candRing },
  })
  eq(resKeep.status, "proposal", "6a Atomic keep: proposal returned")
  local k16 = findSwap(resKeep, 16)
  local k17 = findSwap(resKeep, 17)
  local kRing = findSwap(resKeep, 11) or findSwap(resKeep, 12)
  check((k16 ~= nil) == (k17 ~= nil), "6a Atomic keep: slot 16 and slot 17 stay paired atomically")
  check(k16 ~= nil and k17 ~= nil, "6a Atomic keep: both 1H and shield kept")
  check(kRing ~= nil and kRing.id == 3505, "6a Atomic keep: ring upgrade also kept")

  -- 6b: Huge chest upgrade + marginal (1H, Shield) bundle failing default pruneEps (0.001) -> BOTH 16 & 17 dropped cleanly
  local wornChest = makeItem({ equipSlot = 5, equipLoc = "INVTYPE_CHEST", id = 3511, name = "Cloth Tunic", stats = { Stamina = 5 } })
  local hugeChest = makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_CHEST", id = 3512, name = "Titan Breastplate", stats = { Stamina = 120, Armor = 2500, Defense = 25 } })
  local margin2H = make2H({ equipSlot = 16, id = 3513, name = "Even Maul", dps = 50, speed = 3.6, extras = { "+20 Strength", "+60 Stamina" } })
  local margin1H = make1H({ bag = 0, slot = 2, id = 3514, name = "Margin Sword", dps = 45, speed = 1.8, extras = { "+10 Strength" } })
  local marginSh = makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_SHIELD", id = 3515, name = "Margin Shield", stats = { Armor = 800, Stamina = 12, Block = 25 } })

  local palSpec = protPalSpec(60, "survival-first", "dungeon")
  local palTot = protPalTotals2H(60, 3.6, { armor = 5000, hpMax = 4600, blockChance = 0, blockValue = 0 })
  local scSurv = assert(Tank.prepareScorer(palSpec, palTot, { am1 = true, unmeasured = true, modeledWeapon = true, wornWeapon = { dps = 50, speed = 3.6, is2H = true }, baseOhIsShield = false }))
  local mAll = scSurv.scoreDelta({ Stamina = 115 - 48, Armor = 3300, Defense = 25, Strength = -10, Block = 25, WeaponDps = -5, WeaponSpeed = -1.8, _weaponCfg = { ohIsShield = true } })
  local mChestOnly = scSurv.scoreDelta({ Stamina = 115, Armor = 2500, Defense = 25, _weaponCfg = { ohIsShield = false } })
  local bundleLoss = (mAll - mChestOnly) / mAll
  check(bundleLoss > 0 and bundleLoss < BS.DEFAULT_PRUNE_EPS,
    "6b Atomic drop fixture: bundle gain is strictly positive yet < DEFAULT_PRUNE_EPS (got " .. tostring(bundleLoss) .. ")")

  local resDrop = BS.FindBestSet({
    spec = palSpec,
    totals = palTot,
    wornBySlot = { [5] = wornChest, [16] = margin2H },
    bagItems = { hugeChest, margin1H, marginSh },
  })
  eq(resDrop.status, "proposal", "6b Atomic drop: proposal returned for chest")
  local d16 = findSwap(resDrop, 16)
  local d17 = findSwap(resDrop, 17)
  local d5 = findSwap(resDrop, 5)
  check(d5 ~= nil and d5.id == 3512, "6b Atomic drop: huge chest upgrade kept")
  check((d16 ~= nil) == (d17 ~= nil), "6b Atomic drop: slot 16 and slot 17 dropped atomically together")
  check(d16 == nil and d17 == nil, "6b Atomic drop: both 1H and shield pruned together")
  eq(resDrop.stats.rawSwapCount, 3, "6b Atomic drop: beam picked chest + 1H + shield (rawSwapCount == 3)")
  eq(resDrop.stats.prunedSwaps, 2, "6b Atomic drop: prunedSwaps == 2")
end

-- ── 7. Rider disclosures ──────────────────────────────────────────────────────
do
  local worn2H = make2H({ equipSlot = 16, id = 3601, name = "Only Two-Hander", dps = 52, speed = 3.6, extras = { "+20 Strength", "+20 Stamina" } })

  -- 7a: Empty bags
  local resEmpty = BS.FindBestSet({
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals2H(60, 3.6),
    wornBySlot = { [16] = worn2H },
    bagItems = {},
  })
  eq(resEmpty.status, "nothing_searchable", "7a Empty bags: nothing_searchable")
  eq(resEmpty.lockedSlots[16], "weapon_locked", "7a Empty bags: slot 16 weapon_locked")
  eq(resEmpty.lockedSlots[17], "weapon_locked", "7a Empty bags: slot 17 weapon_locked")
  eq(resEmpty.weaponNote, NO_WEAPONS_NOTE, "7a Empty bags: exact weaponNote")
  check(contains(resEmpty.reason, NO_WEAPONS_NOTE), "7a Empty bags: reason contains verbatim rider")

  -- 7b: Non-weapon bag item only (weak ring causing about_even) -> never silent!
  local wornRing = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 3602, name = "Good Ring", stats = { Stamina = 25 } })
  local wornRing2 = makeItem({ equipSlot = 12, equipLoc = "INVTYPE_FINGER", id = 3612, name = "Good Ring 2", stats = { Stamina = 25 } })
  local weakRing = makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_FINGER", id = 3603, name = "Weak Ring", stats = { Stamina = 2 } })
  local resAboutEven = BS.FindBestSet({
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals2H(60, 3.6),
    wornBySlot = { [16] = worn2H, [11] = wornRing, [12] = wornRing2 },
    bagItems = { weakRing },
  })
  eq(resAboutEven.status, "about_even", "7b Non-weapon loser: about_even")
  eq(resAboutEven.weaponNote, NO_WEAPONS_NOTE, "7b Non-weapon loser: exact weaponNote")
  check(contains(resAboutEven.reason, NO_WEAPONS_NOTE), "7b Non-weapon loser: reason contains verbatim rider")

  -- 7c: Shield-only in bags (no 1H) -> no crash, NO_1H_NOTE
  local lonelySh = makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_SHIELD", id = 3604, name = "Lonely Shield", stats = { Armor = 1800, Stamina = 20, Block = 45 } })
  local okSh, resShieldOnly = pcall(BS.FindBestSet, {
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals2H(60, 3.6),
    wornBySlot = { [16] = worn2H },
    bagItems = { lonelySh },
  })
  check(okSh and type(resShieldOnly) == "table", "7c Shield-only: does not crash")
  eq(resShieldOnly.lockedSlots[16], "weapon_locked", "7c Shield-only: slot 16 weapon_locked")
  eq(resShieldOnly.lockedSlots[17], "weapon_locked", "7c Shield-only: slot 17 weapon_locked")
  eq(resShieldOnly.weaponNote, NO_1H_NOTE, "7c Shield-only: exact NO_1H_NOTE")
  check(contains(resShieldOnly.reason, NO_1H_NOTE), "7c Shield-only: reason contains NO_1H_NOTE")

  -- 7d: Non-weapon winning upgrade + no 1H/shield -> proposal carries weaponNote
  local strongRing = makeItem({ bag = 0, slot = 1, equipLoc = "INVTYPE_FINGER", id = 3605, name = "Great Ring", stats = { Stamina = 50, Armor = 400 } })
  local resRingWin = BS.FindBestSet({
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals2H(60, 3.6),
    wornBySlot = { [16] = worn2H, [11] = makeItem({ equipSlot = 11, equipLoc = "INVTYPE_FINGER", id = 3606, name = "Tiny Ring", stats = { Stamina = 2 } }) },
    bagItems = { strongRing },
  })
  eq(resRingWin.status, "proposal", "7d Ring win + no 1H/shield: proposal returned")
  check((findSwap(resRingWin, 11) or findSwap(resRingWin, 12)) ~= nil, "7d Ring win: proposes ring upgrade")
  eq(resRingWin.weaponNote, NO_WEAPONS_NOTE, "7d Ring win: carries exact NO_WEAPONS_NOTE")
end

-- ── 8. Guards (zero behaviour change) ─────────────────────────────────────────
do
  -- 8a: Druid Bear wearing 2H -> slot 16 unlocked, slot 17 weapon_locked, picks 2H upgrade, ignores 1H/shield
  local bearSpec = {
    class = "DRUID", weightsKey = "feral_bear", level = 60, context = "dungeon",
    role = "tank", clientRole = "TANK", tankPosture = "balanced",
    order = V.classRoleOrder("DRUID", "tank"),
  }
  local bearTotals = {
    level = 60, pool = 0, regenCasting = 0, crit = 15, meleeCrit = 15, haste = 0, hpPerStamina = 10,
    stats = { Strength = 180, Agility = 160, Stamina = 320, Intellect = 100, Spirit = 100, Armor = 9000 },
    tank = { hpMax = 5500, armor = 9000, defense = 300, dodge = 15, parry = 0, blockChance = 0, blockValue = 0, hpPerStamina = 10, level = 60 },
    threat = { attackPower = 900, weaponDps = 30, crit = 15, hit = 2, expertise = 0, strength = 180, agility = 160, level = 60 },
  }
  local wornStaff = make2H({ equipSlot = 16, id = 3701, name = "Old Bear Staff", dps = 30, speed = 3.0, extras = { "200 Armor", "+15 Stamina" } })
  local goodStaff = make2H({ bag = 0, slot = 1, id = 3702, name = "Warden Staff", dps = 45, speed = 3.0, extras = { "600 Armor", "+35 Stamina" } })
  local bag1H = make1H({ bag = 0, slot = 2, id = 3703, name = "Bear Ignored Mace", dps = 50, speed = 1.8, extras = { "+25 Stamina" } })
  local bagSh = makeItem({ bag = 0, slot = 3, equipLoc = "INVTYPE_SHIELD", id = 3704, name = "Bear Ignored Shield", stats = { Armor = 2500, Stamina = 40 } })

  local resBear = BS.FindBestSet({
    spec = bearSpec,
    totals = bearTotals,
    bearFormVerified = true,
    wornBySlot = { [16] = wornStaff },
    bagItems = { goodStaff, bag1H, bagSh },
  })
  eq(resBear.lockedSlots[16], nil, "8a Druid Bear 2H: slot 16 unlocked")
  eq(resBear.lockedSlots[17], "weapon_locked", "8a Druid Bear 2H: slot 17 weapon_locked")
  eq(resBear.weaponNote, nil, "8a Druid Bear 2H: weaponNote nil")
  eq(resBear.status, "proposal", "8a Druid Bear 2H: proposal returned")
  local b16 = findSwap(resBear, 16)
  check(b16 ~= nil and b16.id == 3702, "8a Druid Bear 2H: picks 2H upgrade (3702)")
  check(findSwap(resBear, 17) == nil, "8a Druid Bear 2H: ignores shield")

  -- 8b: Prot Paladin & Prot Warrior wearing 1H + Shield -> ignore bagged 2H
  local worn1HPal = make1H({ equipSlot = 16, id = 3711, name = "Pal Worn 1H", dps = 40, speed = 1.8, extras = { "+10 Stamina" } })
  local wornShPal = makeItem({ equipSlot = 17, equipLoc = "INVTYPE_SHIELD", id = 3712, name = "Pal Worn Shield", stats = { Armor = 1600, Stamina = 15, Block = 40 } })
  local mega2H = make2H({ bag = 0, slot = 1, id = 3713, name = "Bagged Mega 2H", dps = 90, speed = 3.6, extras = { "+60 Strength", "+60 Stamina" } })

  local resPal1H = BS.FindBestSet({
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = protPalTotals1H(60, 1.8),
    wornBySlot = { [16] = worn1HPal, [17] = wornShPal },
    bagItems = { mega2H },
  })
  eq(resPal1H.lockedSlots[16], nil, "8b Prot Pal 1H+Sh: slot 16 unlocked")
  eq(resPal1H.lockedSlots[17], nil, "8b Prot Pal 1H+Sh: slot 17 unlocked")
  eq(resPal1H.weaponNote, nil, "8b Prot Pal 1H+Sh: weaponNote nil")
  check(findSwap(resPal1H, 16) == nil, "8b Prot Pal 1H+Sh: ignores bagged 2H")

  local resWar1H = BS.FindBestSet({
    spec = protWarSpec(60, "balanced", "dungeon"),
    totals = protWarTotals1H(60, 1.8, 40),
    wornBySlot = { [16] = worn1HPal, [17] = wornShPal },
    bagItems = { mega2H },
  })
  eq(resWar1H.lockedSlots[16], nil, "8b Prot War 1H+Sh: slot 16 unlocked")
  eq(resWar1H.lockedSlots[17], nil, "8b Prot War 1H+Sh: slot 17 unlocked")
  eq(resWar1H.weaponNote, nil, "8b Prot War 1H+Sh: weaponNote nil")
  check(findSwap(resWar1H, 16) == nil, "8b Prot War 1H+Sh: ignores bagged 2H")
end

-- ── 9. Regression: wornWeapon local scope (no global leak, reaches prepareScorer) ──
do
  local seenTankMode, seenThreatMode = nil, nil
  local origTankPrep = Tank.prepareScorer
  local origThreatPrep = Threat.prepareScorer
  Tank.prepareScorer = function(spec, totals, mode)
    seenTankMode = mode
    return origTankPrep(spec, totals, mode)
  end
  Threat.prepareScorer = function(spec, totals, mode)
    seenThreatMode = mode
    return origThreatPrep(spec, totals, mode)
  end

  local worn2H = make2H({ equipSlot = 16, id = 3801, name = "Heavy Greathammer", dps = 75, speed = 3.6, extras = { "+25 Strength", "+25 Stamina" } })
  local cand1H = make1H({ bag = 0, slot = 1, id = 3802, name = "Fast Tank Sword", dps = 45, speed = 1.8, extras = { "+10 Strength", "+10 Stamina" } })
  local candSh = makeItem({ bag = 0, slot = 2, equipLoc = "INVTYPE_SHIELD", id = 3803, name = "Iron Wall", stats = { Armor = 1800, Stamina = 15, Defense = 10, Block = 45 } })

  -- Prot Paladin: totals.tank.weaponSpeed is nil and totals.threat is omitted
  local palTotNoSpeed = protPalTotals2H(60, 3.6)
  palTotNoSpeed.tank.weaponSpeed = nil
  palTotNoSpeed.threat = nil

  rawset(_G, "wornWeapon", nil)
  local okPal, resPal = pcall(BS.FindBestSet, {
    spec = protPalSpec(60, "balanced", "dungeon"),
    totals = palTotNoSpeed,
    wornBySlot = { [16] = worn2H },
    bagItems = { cand1H, candSh },
  })
  local globalAfterPal = rawget(_G, "wornWeapon")

  -- Prot Warrior: totals.tank.weaponSpeed is nil and totals.threat carries wrong DPS/speed
  local seenWarTankMode, seenWarThreatMode = nil, nil
  Tank.prepareScorer = function(spec, totals, mode)
    seenWarTankMode = mode
    return origTankPrep(spec, totals, mode)
  end
  Threat.prepareScorer = function(spec, totals, mode)
    seenWarThreatMode = mode
    return origThreatPrep(spec, totals, mode)
  end

  local warTotWrongWep = protWarTotals2H(60, 3.6, 10, {})
  warTotWrongWep.tank.weaponSpeed = nil
  warTotWrongWep.threat.weaponDps = 10
  warTotWrongWep.threat.weaponSpeed = 1.5

  local okWar, resWar = pcall(BS.FindBestSet, {
    spec = protWarSpec(60, "balanced", "dungeon"),
    totals = warTotWrongWep,
    wornBySlot = { [16] = worn2H },
    bagItems = { cand1H, candSh },
  })
  local globalAfterWar = rawget(_G, "wornWeapon")

  Tank.prepareScorer = origTankPrep
  Threat.prepareScorer = origThreatPrep

  check(okPal and type(resPal) == "table", "9a Prot Pal no weaponSpeed: FindBestSet succeeds")
  eq(globalAfterPal, nil, "9a Prot Pal: _G.wornWeapon is nil after FindBestSet")
  check(type(seenTankMode) == "table" and type(seenTankMode.wornWeapon) == "table",
    "9a Prot Pal: Tank.prepareScorer received non-nil wornWeapon")
  if type(seenTankMode) == "table" and type(seenTankMode.wornWeapon) == "table" then
    eq(seenTankMode.wornWeapon.dps, 75, "9a Prot Pal: Tank wornWeapon.dps == 75")
    eq(seenTankMode.wornWeapon.speed, 3.6, "9a Prot Pal: Tank wornWeapon.speed == 3.6")
    eq(seenTankMode.wornWeapon.is2H, true, "9a Prot Pal: Tank wornWeapon.is2H == true")
  end
  check(type(seenThreatMode) == "table" and type(seenThreatMode.wornWeapon) == "table",
    "9a Prot Pal: Threat.prepareScorer received non-nil wornWeapon")
  if type(seenThreatMode) == "table" and type(seenThreatMode.wornWeapon) == "table" then
    eq(seenThreatMode.wornWeapon.dps, 75, "9a Prot Pal: Threat wornWeapon.dps == 75")
    eq(seenThreatMode.wornWeapon.speed, 3.6, "9a Prot Pal: Threat wornWeapon.speed == 3.6")
  end

  check(okWar and type(resWar) == "table", "9b Prot War mismatched threat weapon: FindBestSet succeeds")
  eq(globalAfterWar, nil, "9b Prot War: _G.wornWeapon is nil after FindBestSet")
  check(type(seenWarTankMode) == "table" and type(seenWarTankMode.wornWeapon) == "table"
    and seenWarTankMode.wornWeapon.dps == 75 and seenWarTankMode.wornWeapon.speed == 3.6,
    "9b Prot War: Tank.prepareScorer received worn 2H dps=75, speed=3.6")
  check(type(seenWarThreatMode) == "table" and type(seenWarThreatMode.wornWeapon) == "table"
    and seenWarThreatMode.wornWeapon.dps == 75 and seenWarThreatMode.wornWeapon.speed == 3.6,
    "9b Prot War: Threat.prepareScorer received worn 2H dps=75, speed=3.6")
  if type(resWar) == "table" and type(resWar.eval) == "table" and type(resWar.eval.threat) == "table" then
    local expectedSc = assert(Threat.prepareScorer(protWarSpec(60, "balanced", "dungeon"), warTotWrongWep, {
      modeledWeapon = true, wornWeapon = { dps = 75, speed = 3.6, is2H = true }, baseOhIsShield = false,
    }))
    local wrongSc = assert(Threat.prepareScorer(protWarSpec(60, "balanced", "dungeon"), warTotWrongWep, {
      modeledWeapon = true, baseOhIsShield = false,
    }))
    local net = { Strength = -15, Stamina = 5, Defense = 10, Block = 45, WeaponDps = -30, WeaponSpeed = -1.8, _weaponCfg = { ohIsShield = true } }
    local expEv = expectedSc.evaluateDelta(net)
    local wrongEv = wrongSc.evaluateDelta(net)
    check(math.abs(resWar.eval.threat.margin - expEv.margin) < 1e-9,
      "9b Prot War: threat margin matches worn 2H tooltip (dps=75, speed=3.6)")
    check(wrongEv == nil or math.abs(resWar.eval.threat.margin - wrongEv.margin) > 0.01,
      "9b Prot War: threat margin differs from stale totals (dps=10, speed=1.5)")
  else
    check(false, "9b Prot War: resWar.eval.threat populated for margin check")
  end
end

print(string.format("best_set_tank_2h_swap_spec: %d/%d checks passed (%d failures)", checks - failed, checks, failed))
if failed > 0 then os.exit(1) end
