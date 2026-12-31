-- touchstone_a7d_phase1a_weapons_spec.lua — A7(d) Phase 1A: modeled weapons
-- for Bear Druid, Prot Warrior, Feral Cat, Physical Melee DPS, and Hunter Ranged
-- (slot 18), across models (Tank, Threat, Physical), authorities (TankAuthority,
-- PhysicalAuthority), Verdict.compareWeapon, and BestSet.
--
-- Run from the repo root: lua5.1 tests/touchstone_a7d_phase1a_weapons_spec.lua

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

local function near(a, b, eps)
  return type(a) == "number" and type(b) == "number"
    and math.abs(a - b) <= (eps or 1e-6)
end

local function eq(a, b, msg)
  check(a == b, tostring(msg) .. " (expected " .. tostring(b) .. ", got " .. tostring(a) .. ")")
end

local function fmt(v, r)
  return tostring(v) .. " | " .. tostring(r):sub(1, 140)
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }
InCombatLockdown = function() return false end
UnitAffectingCombat = function() return false end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
function GetInventoryItemID() return nil end
function UnitClass(unit) if unit == "player" then return "Warrior", "WARRIOR", 1 end end
function UnitLevel(unit) if unit == "player" then return 60 end end
function UnitName(unit) if unit == "player" then return "Mightie" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_2HWEAPON", 0, 2, 10 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local TOUCH_FILES = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}
local function loadFile(path, label, pkg)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end

local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name, pkg) end
loadFile(MODELS .. "Tank.lua", "Tank.lua", pkg)
loadFile(MODELS .. "Threat.lua", "Threat.lua", pkg)
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua", pkg)
loadFile(MODELS .. "Caster.lua", "Caster.lua", pkg)
loadFile(MODELS .. "CasterAuthority.lua", "CasterAuthority.lua", pkg)
loadFile(MODELS .. "Healer.lua", "Healer.lua", pkg)
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua", pkg)
loadFile(MODELS .. "Physical.lua", "Physical.lua", pkg)
loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua", pkg)
loadFile(MODELS .. "BestSet.lua", "BestSet.lua", pkg)

local CA = _G.ChestAdvisor
local V  = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end

local Threat = pkg.Models.Threat
local TA     = pkg.Models.TankAuthority
local P      = pkg.Models.Physical
local PA     = pkg.Models.PhysicalAuthority
local BS     = pkg.Models.BestSet

check(type(Threat) == "table" and type(TA) == "table" and type(P) == "table"
    and type(PA) == "table" and type(BS) == "table",
  "Phase 1A models and authorities loaded")

-- ── Spec & Totals Builders ─────────────────────────────────────────────────

local function bearSpec(posture, lv, ctx)
  return {
    class = "DRUID", weightsKey = "feral_bear", context = ctx or "dungeon", level = lv or 60,
    role = "tank", clientRole = "TANK", profileSource = "talents", talentTree = "Feral Combat",
    tankPosture = posture or "balanced",
    order = V.classRoleOrder("DRUID", "tank"),
  }
end

local function bearTotals(lv)
  local lvl = lv or 60
  return {
    level = lvl, pool = 0, regenCasting = 0, crit = 15, meleeCrit = 15, haste = 0, hpPerStamina = 10,
    stats = { Strength = 180, Agility = 160, Stamina = 320, Intellect = 100, Spirit = 100, Armor = 9000 },
    tank = { hpMax = 5500, armor = 9000, defense = 300, dodge = 15, parry = 0, blockChance = 0, blockValue = 0, hpPerStamina = 10, level = lvl },
    threat = { attackPower = 900, weaponDps = 30, crit = 15, hit = 2, expertise = 0, strength = 180, agility = 160, level = lvl },
  }
end

local function protWarSpec(posture, lv, ctx)
  return {
    class = "WARRIOR", weightsKey = "prot", context = ctx or "dungeon", level = lv or 60,
    role = "melee", clientRole = "TANK", profileSource = "talents", talentTree = "Protection",
    tankPosture = posture or "threat-first",
    order = V.classRoleOrder("WARRIOR", "tank"),
  }
end

local function protWarTotals(lv)
  local lvl = lv or 60
  return {
    level = lvl, pool = 0, regenCasting = 0, crit = 10, meleeCrit = 10, haste = 0, hpPerStamina = 10,
    stats = { Strength = 210, Agility = 110, Stamina = 300, Armor = 6500 },
    tank = { hpMax = 4800, armor = 6500, defense = 340, dodge = 10, parry = 8, blockChance = 16, blockValue = 110, hpPerStamina = 10, level = lvl },
    threat = { attackPower = 800, weaponDps = 35, weaponSpeed = 2.0, crit = 10, hit = 2, expertise = 0, blockValue = 110, strength = 210, agility = 110, level = lvl },
  }
end

local function protPalSpec(posture, lv, ctx)
  return {
    class = "PALADIN", weightsKey = "prot", context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "TANK", profileSource = "talents", talentTree = "Protection",
    tankPosture = posture or "balanced",
    order = V.classRoleOrder("PALADIN", "spell"),
  }
end

local function protPalTotals(lv)
  local lvl = lv or 60
  return {
    level = lvl, pool = 2500, regenCasting = 10, crit = 6, meleeCrit = 8, haste = 0, hpPerStamina = 10,
    bonusHealing = 200, bonusDamage = 180,
    stats = { Strength = 180, Agility = 80, Stamina = 260, Intellect = 140, Spirit = 100, Armor = 6200 },
    tank = { hpMax = 4200, armor = 6200, defense = 320, dodge = 8, parry = 7, blockChance = 16, blockValue = 90, hpPerStamina = 10, level = lvl },
  }
end

local function physSpec(class, key, lv, ctx, clientRole)
  return {
    class = class, weightsKey = key, context = ctx or "dungeon", level = lv or 60,
    role = "melee", clientRole = clientRole or "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder(class, "melee"),
  }
end

local function physTotals(lv, ap, wdps, speed, ammoDps, ammoFromTier)
  local lvl = lv or 60
  return {
    level = lvl,
    physical = {
      attackPower = ap or 800,
      weaponDps = wdps or 35,
      weaponSpeed = speed or 2.5,
      ammoDps = ammoDps,
      ammoFromTier = ammoFromTier,
      crit = 15,
      hit = 2,
      expertise = 0,
      haste = 0,
      level = lvl,
    },
  }
end

local function makeMelee2HLines(name, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    "Two-Hand  Staff",
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
  return out
end

local function makeSwordLines(name, slotLabel, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    slotLabel .. "  Sword",
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
  return out
end

local function makeRangedLines(name, family, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    "Ranged  " .. family,
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
  return out
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. FERAL BEAR TANK (Tank + Threat + TankAuthority + compareWeapon + BestSet)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spBal = bearSpec("balanced", 60)
  local spThr = bearSpec("threat-first", 60)
  local tot   = bearTotals(60)

  check(TA.owns(spBal, "main hand") == true, "1. Bear TankAuthority owns main hand")
  check(TA.owns(spBal, "two-hand") == true, "1. Bear TankAuthority owns two-hand")
  check(TA.owns(spBal, "ranged") == false, "1. Bear TankAuthority does NOT own ranged")

  -- 1a. Fixed 2.5s form speed: equal DPS (30.0) & stats, different speeds (2.0s vs 3.6s) -> 0% deltas.
  local staffFast = makeMelee2HLines("Fast Bear Staff", 48, 72, 2.0, "200 Armor", "+15 Stamina")
  local staffSlow = makeMelee2HLines("Slow Bear Staff", 86, 130, 3.6, "200 Armor", "+15 Stamina")
  local vEq, rEq, dEq = V.compareWeapon(staffSlow, staffFast, true, spThr, true, nil, nil, tot)
  check(vEq == "NOT_UPGRADE" and type(dEq) == "table" and type(dEq.tankAuthority) == "table",
    "1a. Bear speed-only swap judged by tankAuthority (got " .. fmt(vEq, rEq) .. ")")
  check(near(dEq.tankAuthority.threat.margin, 0, 1e-9)
      and near(dEq.tankAuthority.survival.margin, 0, 1e-9),
    "1a. Bear 2.0s vs 3.6s equal-DPS yields 0% threat and 0% survival margin")

  -- 1b. Higher WeaponDps staff -> threat-first UPGRADE; balanced (equal survival) -> NOT_UPGRADE about even.
  local staffLoDps = makeMelee2HLines("Low DPS Staff", 75, 105, 3.0, "200 Armor", "+15 Stamina")  -- 30.0 DPS
  local staffHiDps = makeMelee2HLines("High DPS Staff", 114, 156, 3.0, "200 Armor", "+15 Stamina") -- 45.0 DPS
  local vHiT, rHiT, dHiT = V.compareWeapon(staffHiDps, staffLoDps, true, spThr, true, nil, nil, tot)
  check(vHiT == "UPGRADE" and type(dHiT) == "table" and type(dHiT.tankAuthority) == "table"
      and dHiT.tankAuthority.threat.margin > 0.05 and dHiT.tankAuthority.threat.state == "pos",
    "1b. Bear higher WeaponDps under threat-first -> UPGRADE (got " .. fmt(vHiT, rHiT) .. ")")

  local vHiB, rHiB, dHiB = V.compareWeapon(staffHiDps, staffLoDps, true, spBal, true, nil, nil, tot)
  check(vHiB == "NOT_UPGRADE" and type(dHiB) == "table" and type(dHiB.tankAuthority) == "table"
      and dHiB.tankAuthority.threat.state == "pos" and dHiB.tankAuthority.survival.state == "neu",
    "1b. Bear higher WeaponDps under balanced (equal survival) -> NOT_UPGRADE (got " .. fmt(vHiB, rHiB) .. ")")

  -- 1c. Dominance composition for Bear:
  --   * +1 Stamina (sub-floor) + lower WeaponSpeed (equal WeaponDps) -> strict dominance UPGRADE.
  local domOkTok, domOkClause, domOkDet = TA.decide(
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Armor = 200, Stamina = 16 },
    { WeaponDps = 30.0, WeaponSpeed = 3.6, Armor = 200, Stamina = 15 },
    spBal, tot, "two-hand"
  )
  check(domOkTok == "UPGRADE" and type(domOkDet) == "table"
      and domOkDet.tankAuthority and domOkDet.tankAuthority.dominance == "upgrade",
    "1c. Bear +1 Stam + lower WeaponSpeed -> strict dominance UPGRADE (got " .. fmt(domOkTok, domOkClause) .. ")")

  --   * +1 Stamina + +5 Strength (positive sub-floor threat & survival) + LOWER WeaponDps -> NO dominance.
  local domDpsTok, domDpsClause, domDpsDet = TA.decide(
    { WeaponDps = 29.8, WeaponSpeed = 3.0, Armor = 200, Stamina = 16, Strength = 5 },
    { WeaponDps = 30.0, WeaponSpeed = 3.0, Armor = 200, Stamina = 15, Strength = 0 },
    spBal, tot, "two-hand"
  )
  check(domDpsTok == "NOT_UPGRADE" and type(domDpsDet) == "table"
      and domDpsDet.tankAuthority and domDpsDet.tankAuthority.dominance == nil,
    "1c. Bear +1 Stam + lower WeaponDps blocks strict dominance (got " .. fmt(domDpsTok, domDpsClause) .. ")")

  --   * +1 Stamina + lower WeaponSpeed + -1 Armor -> NO dominance.
  local domArmTok, domArmClause, domArmDet = TA.decide(
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Armor = 199, Stamina = 16 },
    { WeaponDps = 30.0, WeaponSpeed = 3.6, Armor = 200, Stamina = 15 },
    spBal, tot, "two-hand"
  )
  check(domArmTok == "NOT_UPGRADE" and type(domArmDet) == "table"
      and domArmDet.tankAuthority and domArmDet.tankAuthority.dominance == nil,
    "1c. Bear -1 Armor blocks strict dominance (got " .. fmt(domArmTok, domArmClause) .. ")")

  -- 1d. BestSet: Bear in Bear Form unlocks slot 16, picks higher WeaponDps/FeralAP 2H, ignores 1H, locks 17 & 18.
  local resBear = BS.FindBestSet({
    spec = spThr,
    totals = tot,
    bearFormVerified = true,
    wornBySlot = {
      [16] = {
        id = 10001, name = "Worn Bear Staff", equipLoc = "INVTYPE_2HWEAPON",
        lines = makeMelee2HLines("Worn Bear Staff", 75, 105, 3.0, "200 Armor", "+15 Stamina"),
      },
    },
    bagItems = {
      {
        id = 10002, name = "Feral Threat Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
        lines = makeMelee2HLines("Feral Threat Staff", 114, 156, 3.0, "200 Armor", "+15 Stamina"),
        api = { ITEM_MOD_FERAL_ATTACK_POWER = 60 },
      },
      {
        id = 10003, name = "Cross-Config 1H Mace", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
        lines = { "Cross-Config 1H Mace", "One-Hand", "Mace", "90 - 130 Damage", "Speed 2.00", "(55.0 damage per second)", "+40 Stamina", "+40 Strength" },
      },
    },
  })
  check(resBear.lockedSlots[16] == nil and resBear.lockedSlots[17] == "weapon_locked" and resBear.lockedSlots[18] == "weapon_locked",
    "1d. Bear BestSet unlocks slot 16 and locks slots 17 & 18")
  check(resBear.status == "proposal" and #resBear.swaps == 1 and resBear.swaps[1].equipSlot == 16 and resBear.swaps[1].id == 10002,
    "1d. Bear BestSet picks 2H upgrade (10002) and ignores cross-config 1H (10003)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. FERAL CAT DPS (Physical + PhysicalAuthority + compareWeapon + BestSet)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spCat = physSpec("DRUID", "feral_cat", 60)
  local tot   = physTotals(60, 1000, 30)

  check(PA.owns(spCat, "main hand") == true, "2. Feral Cat PhysicalAuthority owns main hand")
  check(PA.owns(spCat, "two-hand") == true, "2. Feral Cat PhysicalAuthority owns two-hand")

  -- 2a. Fixed 1.0s form speed: equal DPS & stats, 2.0s vs 3.5s -> 0% physical DPS margin.
  local catFast = makeMelee2HLines("Fast Cat Staff", 48, 72, 2.0, "+12 Agility")  -- 30.0 DPS
  local catSlow = makeMelee2HLines("Slow Cat Staff", 84, 126, 3.5, "+12 Agility") -- 30.0 DPS
  local vEq, rEq, dEq = V.compareWeapon(catSlow, catFast, true, spCat, true, nil, nil, tot)
  check(vEq == "NOT_UPGRADE" and type(dEq) == "table" and type(dEq.physicalAuthority) == "table"
      and near(dEq.physicalAuthority.margin, 0, 1e-9),
    "2a. Feral Cat 2.0s vs 3.5s equal-DPS yields 0% margin (got " .. fmt(vEq, rEq) .. ")")

  -- 2b. Higher WeaponDps and/or FeralAttackPower staff -> decisive UPGRADE.
  local catHiDps = makeMelee2HLines("High DPS Cat Staff", 114, 156, 3.0, "+12 Agility") -- 45.0 DPS
  local vDps, rDps, dDps = V.compareWeapon(catHiDps, catFast, true, spCat, true, nil, nil, tot)
  check(vDps == "UPGRADE" and type(dDps) == "table" and type(dDps.physicalAuthority) == "table"
      and dDps.physicalAuthority.margin > 0.05,
    "2b. Feral Cat higher WeaponDps staff -> UPGRADE (got " .. fmt(vDps, rDps) .. ")")

  local catFapApi = {
    candidate = { FeralAttackPower = 140 },
    worn      = {},
  }
  local catFap = makeMelee2HLines("FAP Cat Staff", 48, 72, 2.0, "+12 Agility",
    "Equip: Increases attack power by 140 in Cat, Bear, Dire Bear, and Moonkin forms only.")
  local vFap, rFap, dFap = V.compareWeapon(catFap, catFast, true, spCat, true, catFapApi, nil, tot)
  check(vFap == "UPGRADE" and type(dFap) == "table" and type(dFap.physicalAuthority) == "table"
      and dFap.physicalAuthority.margin > 0.05,
    "2b. Feral Cat FeralAttackPower staff -> UPGRADE (got " .. fmt(vFap, rFap) .. ")")

  -- 2c. Dominance composition for Cat:
  --   * +1 Agility + different WeaponSpeed (equal WeaponDps) -> strict dominance UPGRADE.
  local domCatOk, domCatClause, domCatDet = PA.decide(
    { WeaponDps = 30.0, WeaponSpeed = 3.5, Agility = 13 },
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Agility = 12 },
    spCat, tot, "two-hand"
  )
  check(domCatOk == "UPGRADE" and type(domCatDet) == "table"
      and domCatDet.physicalAuthority and domCatDet.physicalAuthority.dominance == "upgrade",
    "2c. Feral Cat +1 Agi + WeaponSpeed move -> strict dominance UPGRADE (got " .. fmt(domCatOk, domCatClause) .. ")")

  --   * +1 Agility + +2 FeralAttackPower (sub-floor positive margin) + LOWER WeaponDps -> NO dominance.
  local domCatNo, domCatNoClause, domCatNoDet = PA.decide(
    { WeaponDps = 29.9, WeaponSpeed = 2.0, Agility = 13, FeralAttackPower = 2 },
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Agility = 12, FeralAttackPower = 0 },
    spCat, tot, "two-hand"
  )
  check(domCatNo == "NOT_UPGRADE" and type(domCatNoDet) == "table"
      and domCatNoDet.physicalAuthority and domCatNoDet.physicalAuthority.dominance == nil,
    "2c. Feral Cat +1 Agi + lower WeaponDps blocks strict dominance (got " .. fmt(domCatNo, domCatNoClause) .. ")")

  -- 2d. BestSet: Feral Cat unlocks slot 16 same-config (2H vs 2H), picks higher WeaponDps/FAP staff, locks 17 & 18.
  local resCat = BS.FindBestSet({
    spec = spCat,
    totals = tot,
    wornBySlot = {
      [16] = {
        id = 10101, name = "Worn Cat Staff", equipLoc = "INVTYPE_2HWEAPON",
        lines = catFast,
      },
    },
    bagItems = {
      {
        id = 10102, name = "Best Cat Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
        lines = catHiDps,
        api = { ITEM_MOD_FERAL_ATTACK_POWER = 80 },
      },
      {
        id = 10103, name = "Cat 1H Trap", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
        lines = makeSwordLines("Cat 1H Trap", "One-Hand", 80, 120, 2.0, "+50 Agility"),
      },
    },
  })
  check(resCat.lockedSlots[16] == nil and resCat.lockedSlots[17] == "weapon_locked" and resCat.lockedSlots[18] == "weapon_locked",
    "2d. Feral Cat BestSet unlocks slot 16 and locks slots 17 & 18")
  check(resCat.status == "proposal" and #resCat.swaps == 1 and resCat.swaps[1].id == 10102,
    "2d. Feral Cat BestSet picks 2H upgrade (10102) and ignores 1H (10103)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. PROT WARRIOR TANK (Tank + Threat + TankAuthority + compareWeapon + BestSet)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spW = protWarSpec("threat-first", 60)
  local tot = protWarTotals(60)

  -- 3a. Slot 16 1H same-config modeled; 2H stays out for shield tank.
  check(TA.owns(spW, "main hand") == true, "3a. Prot Warrior TankAuthority owns main hand")
  check(TA.owns(spW, "one-hand") == true, "3a. Prot Warrior TankAuthority owns one-hand")
  check(TA.owns(spW, "two-hand") == false, "3a. Prot Warrior TankAuthority does NOT own two-hand")

  -- 3b. Higher WeaponDps 1H produces decisive threat upgrade.
  local wLo = makeSwordLines("Worn Tank Sword", "One-Hand", 48, 72, 2.0, "+10 Stamina")   -- 30.0 DPS
  local wHi = makeSwordLines("Upgraded Tank Sword", "One-Hand", 72, 108, 2.0, "+10 Stamina") -- 45.0 DPS
  local vHi, rHi, dHi = V.compareWeapon(wHi, wLo, true, spW, true, nil, nil, tot)
  check(vHi == "UPGRADE" and type(dHi) == "table" and type(dHi.tankAuthority) == "table"
      and dHi.tankAuthority.threat.margin > 0.015 and dHi.tankAuthority.threat.state == "pos",
    "3b. Prot Warrior higher WeaponDps 1H -> UPGRADE (got " .. fmt(vHi, rHi) .. ")")

  -- 3c. Speed trade-off & hsRageFlood perturbation: 1.6s vs 2.6s equal-DPS triggers HS rage-flooded cadence
  -- and widens the threat band compared to a same-speed swap.
  local jSame, jSameWhy = Threat.judge(
    { WeaponDps = 35.0, WeaponSpeed = 2.0, Strength = 1 },
    { WeaponDps = 35.0, WeaponSpeed = 2.0, Strength = 0 },
    spW, tot, { modeledWeapon = true }
  )
  local jSpd, jSpdWhy = Threat.judge(
    { WeaponDps = 35.0, WeaponSpeed = 1.6 },
    { WeaponDps = 35.0, WeaponSpeed = 2.6 },
    spW, tot, { modeledWeapon = true }
  )
  check(type(jSame) == "table" and type(jSpd) == "table",
    "3c. Prot Warrior Threat.judge modeledWeapon returns tables (" .. tostring(jSameWhy) .. ", " .. tostring(jSpdWhy) .. ")")
  check(jSpd.band > jSame.band,
    "3c. Prot Warrior 1.6s vs 2.6s widens band (" .. tostring(jSpd.band) .. " > " .. tostring(jSame.band) .. ")")
  check(type(jSpd.bandSource) == "string" and jSpd.bandSource:find("Heroic Strike rage-flooded cadence", 1, true) ~= nil,
    "3c. Prot Warrior speed trade-off bandSource names Heroic Strike rage-flooded cadence (got " .. tostring(jSpd.bandSource) .. ")")

  -- 3d. Rule B tank carve-out retired: a small survival dip (under survival band) + +15 WeaponDps
  -- -> UPGRADE under threat-first posture (not trapped by Rule B's zero-survival-loss carve-out!).
  local wDip = makeSwordLines("Threat Dip Sword", "One-Hand", 72, 108, 2.0, "+9 Stamina", "+4 Agility") -- 45.0 DPS (-1 Stam, +4 Agi vs wLo)
  local vDip, rDip, dDip = V.compareWeapon(wDip, wLo, true, spW, true, nil, nil, tot)
  check(vDip == "UPGRADE" and type(dDip) == "table" and type(dDip.tankAuthority) == "table"
      and dDip.tankAuthority.survival.margin < 0 and dDip.tankAuthority.survival.state == "neu"
      and dDip.tankAuthority.threat.state == "pos",
    "3d. Prot Warrior small survival dip (under band) + +15 WeaponDps -> UPGRADE under threat-first (got " .. fmt(vDip, rDip) .. ")")

  -- 3e. BestSet: Prot Warrior wearing 1H + Shield unlocks BOTH slot 16 (1H) and slot 17 (Shield),
  -- locks slot 18, and does NOT propose 2H weapons into slot 16.
  local resPW = BS.FindBestSet({
    spec = spW,
    totals = tot,
    wornBySlot = {
      [16] = { id = 10201, name = "Old 1H Sword", equipLoc = "INVTYPE_WEAPON", lines = wLo },
      [17] = {
        id = 10202, name = "Old Shield", equipLoc = "INVTYPE_SHIELD",
        lines = { "Old Shield", "Off Hand", "Shield", "1500 Armor", "+30 Block", "+10 Stamina" },
      },
    },
    bagItems = {
      { id = 10203, name = "Upgrade 1H Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true, lines = wHi },
      {
        id = 10204, name = "Upgrade Shield", equipLoc = "INVTYPE_SHIELD", bag = 0, slot = 2, canUse = true,
        lines = { "Upgrade Shield", "Off Hand", "Shield", "2400 Armor", "+60 Block", "+22 Stamina" },
      },
      {
        id = 10205, name = "Forbidden 2H Axe", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 3, canUse = true,
        lines = makeMelee2HLines("Forbidden 2H Axe", 180, 260, 3.6, "+40 Stamina", "+40 Strength"),
      },
    },
  })
  check(resPW.lockedSlots[16] == nil and resPW.lockedSlots[17] == nil and resPW.lockedSlots[18] == "weapon_locked",
    "3e. Prot Warrior BestSet unlocks slots 16 & 17 and locks slot 18")
  local got16, got17 = nil, nil
  for _, sw in ipairs(resPW.swaps or {}) do
    if sw.equipSlot == 16 then got16 = sw.id end
    if sw.equipSlot == 17 then got17 = sw.id end
  end
  check(resPW.status == "proposal" and got16 == 10203 and got17 == 10204,
    "3e. Prot Warrior BestSet picks 1H (10203) + Shield (10204) and ignores 2H (10205)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. PHYSICAL MELEE DPS (Arms/Fury Warrior, Rogue, Enhancement Shaman)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 4a. L4 Arms Warrior (instantShare == 0): same-DPS 2.8s vs 3.6s -> 0% margin; higher DPS -> UPGRADE.
  local spArms4 = physSpec("WARRIOR", "arms", 4, "leveling")
  local tot4    = physTotals(4, 120, 8, 2.8)
  local twoH_4fast = makeMelee2HLines("Starter 2H Fast", 18, 27, 2.8, "+2 Strength") -- 8.0 DPS
  local d4Tok, d4Clause, d4Det = PA.decide(
    { WeaponDps = 8.0, WeaponSpeed = 3.6, Strength = 2 },
    { WeaponDps = 8.0, WeaponSpeed = 2.8, Strength = 2 },
    spArms4, tot4, "two-hand", { is2H = true }
  )
  check(d4Tok == "NOT_UPGRADE" and type(d4Det) == "table" and near(d4Det.physicalAuthority.margin, 0, 1e-9),
    "4a. L4 Arms Warrior (instantShare=0) speed-only swap -> 0% margin (got " .. fmt(d4Tok, d4Clause) .. ")")

  local twoH_4hi = makeMelee2HLines("Starter 2H Strong", 28, 42, 2.8, "+2 Strength") -- 12.5 DPS
  local v4Hi, r4Hi, det4Hi = V.compareWeapon(twoH_4hi, twoH_4fast, true, spArms4, true, nil, nil, tot4)
  check(v4Hi == "UPGRADE" and type(det4Hi) == "table" and type(det4Hi.physicalAuthority) == "table"
      and det4Hi.physicalAuthority.margin > 0.10,
    "4a. L4 Arms Warrior higher WeaponDps -> UPGRADE (got " .. fmt(v4Hi, r4Hi) .. ")")

  -- 4a-bis. L36+ Fury Warrior (instantShare == 0.25): slower 1H beats faster 1H of equal DPS, and DW unlocks MH + OH.
  -- Re-baselined (SS cast-cadence divisor): the instant channel is now priced at the
  -- constant cast cadence (0.25 casts/s illustrative) instead of the worn weapon's
  -- spin rate, so the speed-margin magnitude drops while direction and verdict stay.
  -- Measured 2026-12-24: margin +1.901% (was +6.140% on the canonical probe; this
  -- pair's own margin drops from above 2% to +1.901%), state still UPGRADE.
  local spFury = physSpec("WARRIOR", "fury", 60, "dungeon")
  local totFury = physTotals(60, 1100, 40, 1.8)
  local furyFast = makeSwordLines("Fast Fury 1H", "Main Hand", 58, 86, 1.8)
  local furySlow = makeSwordLines("Slow Fury 1H", "Main Hand", 83, 125, 2.6)
  local vFury, rFury, dFury = V.compareWeapon(furySlow, furyFast, true, spFury, true, nil, nil, totFury)
  check(vFury == "UPGRADE" and type(dFury) == "table" and type(dFury.physicalAuthority) == "table"
      and dFury.physicalAuthority.margin > 0.018,
    "4a-bis. L60 Fury Warrior slower 2.6s 1H beats faster 1.8s of equal DPS (got " .. fmt(vFury, rFury) .. ")")
  local resFuryDW = BS.FindBestSet({
    spec = spFury, totals = totFury,
    wornBySlot = {
      [16] = { id = 10291, name = "Fast Fury 1H", equipLoc = "INVTYPE_WEAPON", lines = furyFast },
      [17] = { id = 10292, name = "Worn Fury OH", equipLoc = "INVTYPE_WEAPONOFFHAND",
        lines = makeSwordLines("Worn Fury OH", "Off Hand", 45, 65, 1.5) },
    },
    bagItems = {
      { id = 10293, name = "Slow Fury 1H", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true, lines = furySlow },
      { id = 10294, name = "Better Fury OH", equipLoc = "INVTYPE_WEAPONOFFHAND", bag = 0, slot = 2, canUse = true,
        lines = makeSwordLines("Better Fury OH", "Off Hand", 90, 130, 1.8, "+25 Strength") },
    },
  })
  local furyBySlot = {}
  for _, sw in ipairs(resFuryDW.swaps or {}) do furyBySlot[sw.equipSlot] = sw.id end
  check(resFuryDW.lockedSlots[16] == nil and resFuryDW.lockedSlots[17] == nil
      and resFuryDW.lockedSlots[18] == "weapon_locked"
      and resFuryDW.status == "proposal" and #resFuryDW.swaps == 2
      and furyBySlot[16] == 10293 and furyBySlot[17] == 10294,
    "4a-bis. Fury Warrior DW unlocks MH + OH and upgrades both (16=10293, 17=10294)")

  -- 4b. L40 Arms Warrior (instantShare == 0.50, 2H norm 3.3): slower 3.6s beats faster 2.6s of equal DPS.
  local spArms40 = physSpec("WARRIOR", "arms", 40, "dungeon")
  local tot40    = physTotals(40, 700, 30, 2.6)
  local twoH_40fast = makeMelee2HLines("Fast 40 2H", 65, 91, 2.6)   -- 30.0 DPS
  local twoH_40slow = makeMelee2HLines("Slow 40 2H", 90, 126, 3.6)  -- 30.0 DPS
  local v40, r40, d40 = V.compareWeapon(twoH_40slow, twoH_40fast, true, spArms40, true, nil, nil, tot40)
  check(v40 == "UPGRADE" and type(d40) == "table" and type(d40.physicalAuthority) == "table"
      and d40.physicalAuthority.margin > 0.05,
    "4b. L40 Arms Warrior slower 3.6s beats faster 2.6s of equal DPS (got " .. fmt(v40, r40) .. ")")

  -- 4c. L60 Combat Rogue (instantShare == 0.35, 1H norm 2.4): slower 2.6s 1H sword beats faster 1.8s 1H sword,
  -- and inherited 1H normalization widens the band compared to same-speed swap.
  -- Re-baselined (SS cast-cadence divisor): the instant channel no longer divides by
  -- the worn 1.8 s swing rate, so the margin shrinks (measured +2.804%, was above 4%)
  -- while direction and UPGRADE stay. Band pin below is unchanged (speed swap still
  -- widens the band vs same-speed).
  local spRog = physSpec("ROGUE", "combat", 60, "dungeon")
  local tot60 = physTotals(60, 1100, 40, 1.8)
  local rogFast = makeSwordLines("Fast Combat Sword", "Main Hand", 58, 86, 1.8)  -- 40.0 DPS
  local rogSlow = makeSwordLines("Slow Combat Sword", "Main Hand", 83, 125, 2.6) -- 40.0 DPS
  -- Re-baselined (PR 5b): combat poisonShare = 0.18 + ohPenalty = 0.75 scales
  -- weapon swap margin to +2.3% (was +2.804%).
  local vRog, rRog, dRog = V.compareWeapon(rogSlow, rogFast, true, spRog, true, nil, nil, tot60)
  check(vRog == "UPGRADE" and type(dRog) == "table" and type(dRog.physicalAuthority) == "table"
      and dRog.physicalAuthority.margin > 0.020,
    "4c. L60 Combat Rogue slower 2.6s sword beats faster 1.8s of equal DPS (got " .. fmt(vRog, rRog) .. ")")

  local jRogSame = P.judge(
    { WeaponDps = 41.0, WeaponSpeed = 1.8 },
    { WeaponDps = 40.0, WeaponSpeed = 1.8 },
    spRog, tot60, { unmeasured = true, modeledWeapon = true }
  )
  local jRogSpd = P.judge(
    { WeaponDps = 40.0, WeaponSpeed = 2.6 },
    { WeaponDps = 40.0, WeaponSpeed = 1.8 },
    spRog, tot60, { unmeasured = true, modeledWeapon = true }
  )
  check(type(jRogSame) == "table" and type(jRogSpd) == "table" and jRogSpd.band > jRogSame.band,
    "4c. Combat Rogue 1H normalization widens band on speed swap (" .. tostring(jRogSpd and jRogSpd.band)
      .. " > " .. tostring(jRogSame and jRogSame.band) .. ")")
  check(type(jRogSpd.bandSource) == "string"
      and (jRogSpd.bandSource:find("AP normalization speed", 1, true) ~= nil
        or jRogSpd.bandSource:find("unnormalized AP", 1, true) ~= nil
        or jRogSpd.bandSource:find("instant strike share", 1, true) ~= nil),
    "4c. Combat Rogue speed swap bandSource reflects instant/normalization uncertainty (got " .. tostring(jRogSpd.bandSource) .. ")")

  -- 4d. L20 vs L40 Enhancement Shaman: L20 speed-neutral (instantShare=0), L40 prefers slower 2H (instantShare=0.25).
  -- Re-baselined (SS cast-cadence divisor): instant channel priced at the constant
  -- cadence shrinks the L40 2H speed margin to +1.657% (was above 2%); direction and
  -- UPGRADE stand (band 0.436%).
  local spEnh20 = physSpec("SHAMAN", "enhancement", 20, "leveling")
  local spEnh40 = physSpec("SHAMAN", "enhancement", 40, "dungeon")
  local _, _, detEnh20 = PA.decide(
    { WeaponDps = 20.0, WeaponSpeed = 3.6 },
    { WeaponDps = 20.0, WeaponSpeed = 2.6 },
    spEnh20, physTotals(20, 300, 20, 2.6), "two-hand", { is2H = true }
  )
  local tokEnh40, _, detEnh40 = PA.decide(
    { WeaponDps = 30.0, WeaponSpeed = 3.6 },
    { WeaponDps = 30.0, WeaponSpeed = 2.6 },
    spEnh40, physTotals(40, 700, 30, 2.6), "two-hand", { is2H = true }
  )
  check(type(detEnh20) == "table" and near(detEnh20.physicalAuthority.margin, 0, 1e-9),
    "4d. L20 Enhancement Shaman is speed-neutral (0% margin)")
  check(tokEnh40 == "UPGRADE" and type(detEnh40) == "table" and detEnh40.physicalAuthority.margin > 0.015,
    "4d. L40 Enhancement Shaman prefers slower 2H (got " .. tostring(tokEnh40) .. ")")

  -- 4e. Dominance on modeled melee: lower WeaponSpeed or lower WeaponDps blocks strict dominance (neither ignored).
  local domSpdTok, domSpdClause, domSpdDet = PA.decide(
    { WeaponDps = 40.0, WeaponSpeed = 1.99, Agility = 1, AttackPower = 1 },
    { WeaponDps = 40.0, WeaponSpeed = 2.00, Agility = 0, AttackPower = 0 },
    spRog, tot60, "main hand"
  )
  check(domSpdTok == "NOT_UPGRADE" and type(domSpdDet) == "table" and domSpdDet.physicalAuthority.dominance == nil,
    "4e. Modeled melee lower WeaponSpeed blocks strict dominance (got " .. fmt(domSpdTok, domSpdClause) .. ")")

  local domWDpsTok, domWDpsClause, domWDpsDet = PA.decide(
    { WeaponDps = 39.9, WeaponSpeed = 2.00, Agility = 1, AttackPower = 2 },
    { WeaponDps = 40.0, WeaponSpeed = 2.00, Agility = 0, AttackPower = 0 },
    spRog, tot60, "main hand"
  )
  check(domWDpsTok == "NOT_UPGRADE" and type(domWDpsDet) == "table"
      and domWDpsDet.physicalAuthority.margin > 0 and domWDpsDet.physicalAuthority.dominance == nil,
    "4e. Modeled melee lower WeaponDps blocks strict dominance (got " .. fmt(domWDpsTok, domWDpsClause) .. ")")

  -- 4f. BestSet: Arms 2H unlocks slots 16 & 17 (cross-config); Combat Rogue DW unlocks slots 16 & 17 (MH + OH).
  local resArms = BS.FindBestSet({
    spec = spArms40,
    totals = tot40,
    wornBySlot = { [16] = { id = 10301, name = "Fast 40 2H", equipLoc = "INVTYPE_2HWEAPON", lines = twoH_40fast } },
    bagItems = {
      { id = 10302, name = "Slow 40 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true, lines = twoH_40slow },
    },
  })
  check(resArms.lockedSlots[16] == nil and resArms.lockedSlots[17] == nil
      and resArms.lockedSlots[18] == "weapon_locked"
      and resArms.status == "proposal" and resArms.swaps[1].id == 10302,
    "4f. Arms BestSet unlocks slots 16 & 17 (cross-config) and picks slower 3.6s 2H")

  local resRogDW = BS.FindBestSet({
    spec = spRog,
    totals = tot60,
    wornBySlot = {
      [16] = { id = 10311, name = "Fast Combat Sword", equipLoc = "INVTYPE_WEAPON", lines = rogFast },
      [17] = { id = 10312, name = "Worn OH Sword", equipLoc = "INVTYPE_WEAPONOFFHAND",
        lines = makeSwordLines("Worn OH Sword", "Off Hand", 45, 65, 1.5) },
    },
    bagItems = {
      { id = 10313, name = "Slow Combat Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true, lines = rogSlow },
      { id = 10314, name = "Better OH Sword", equipLoc = "INVTYPE_WEAPONOFFHAND", bag = 0, slot = 2, canUse = true,
        lines = makeSwordLines("Better OH Sword", "Off Hand", 90, 130, 1.8, "+25 Agility") },
    },
  })
  local rogBySlot = {}
  for _, sw in ipairs(resRogDW.swaps or {}) do rogBySlot[sw.equipSlot] = sw.id end
  check(resRogDW.lockedSlots[16] == nil and resRogDW.lockedSlots[17] == nil
      and resRogDW.lockedSlots[18] == "weapon_locked",
    "4f. Combat Rogue DW unlocks slots 16 & 17 and keeps slot 18 weapon_locked")
  check(resRogDW.status == "proposal" and #resRogDW.swaps == 2
      and rogBySlot[16] == 10313 and rogBySlot[17] == 10314,
    "4f. Combat Rogue DW upgrades both MH (10313) and OH (10314)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. HUNTER RANGED SLOT 18 + ReadTotals FIX + AMMO OPTION A + FOREVER PHYSICS
-- ═══════════════════════════════════════════════════════════════════════════
do
  local savedUnitLevel = _G.UnitLevel
  local savedRAP       = _G.UnitRangedAttackPower
  local savedRDmg      = _G.UnitRangedDamage
  local savedRCrit     = _G.GetRangedCritChance
  local savedInvLink   = _G.GetInventoryItemLink
  local savedGetHyp    = C_TooltipInfo.GetHyperlink
  local savedIsSecret  = _G.issecretvalue

  local spH25 = physSpec("HUNTER", "marksmanship", 25, "dungeon")

  -- 5a. P.ReadTotals ranged bug fix:
  --   UnitRangedAttackPower = 280 (20 DPS), UnitRangedDamage = (2.8, 126, 154) -> 50 total DPS,
  --   slot-0 Razor Arrow = 7.5 DPS -> snap.weaponDps == 50 - 20 - 7.5 == 22.5.
  P._cachedPhysical = nil
  _G.UnitLevel = function(u) if u == "player" then return 25 end end
  _G.UnitRangedAttackPower = function(u) if u == "player" then return 280, 0, 0 end end
  _G.UnitRangedDamage = function(u) if u == "player" then return 2.8, 126, 154 end end
  _G.GetRangedCritChance = function() return 12.0 end
  _G.GetInventoryItemLink = function(u, s) if u == "player" and s == 0 then return "|Hitem:3030|h[Razor Arrow]|h" end end
  C_TooltipInfo.GetHyperlink = function(link)
    if type(link) == "string" and link:find("Razor Arrow", 1, true) then
      return { lines = { { leftText = "Razor Arrow" }, { leftText = "Adds 7.5 damage per second" } } }
    end
    return nil
  end

  local snapArrow = P.ReadTotals(spH25)
  check(type(snapArrow) == "table", "5a. Hunter ReadTotals with Razor Arrow returns snapshot")
  check(near(snapArrow.weaponSpeed, 2.8, 1e-6) and near(snapArrow.ammoDps, 7.5, 1e-6)
      and snapArrow.ammoFromTier == false and near(snapArrow.weaponDps, 22.5, 1e-6),
    "5a. Hunter ReadTotals subtracts RAP/14 + slot-0 ammo (got weaponDps=" .. tostring(snapArrow and snapArrow.weaponDps) .. ")")

  -- 5b. Ammo Option A fallback when slot 0 returns nil -> ammoDpsForLevel(25) == 7.5, ammoFromTier == true,
  -- and P.judge includes "ammo DPS +30%" / "-30%" in band perturbations.
  P._cachedPhysical = nil
  _G.GetInventoryItemLink = function() return nil end
  local snapTier = P.ReadTotals(spH25)
  check(type(snapTier) == "table" and near(snapTier.ammoDps, 7.5, 1e-6)
      and snapTier.ammoFromTier == true and near(snapTier.weaponDps, 22.5, 1e-6),
    "5b. Hunter ReadTotals nil slot 0 falls back to tier ammo (7.5, ammoFromTier=true)")

  local lowApNoTier = physTotals(25, 100, 20.0, 2.8, 7.5, false).physical
  local lowApTier   = physTotals(25, 100, 20.0, 2.8, 7.5, true).physical
  local jNoTier = P.judge(
    { WeaponDps = 26.0, WeaponSpeed = 2.8 },
    { WeaponDps = 20.0, WeaponSpeed = 2.8 },
    spH25, { level = 25, physical = lowApNoTier }, { unmeasured = true, modeledWeapon = true }
  )
  local jTier = P.judge(
    { WeaponDps = 26.0, WeaponSpeed = 2.8 },
    { WeaponDps = 20.0, WeaponSpeed = 2.8 },
    spH25, { level = 25, physical = lowApTier }, { unmeasured = true, modeledWeapon = true }
  )
  check(type(jNoTier) == "table" and type(jTier) == "table" and jTier.band > jNoTier.band,
    "5b. Hunter ammoFromTier=true widens band (" .. tostring(jTier and jTier.band) .. " > " .. tostring(jNoTier and jNoTier.band) .. ")")
  check(type(jTier.bandSource) == "string" and jTier.bandSource:find("ammo DPS", 1, true) ~= nil,
    "5b. Hunter ammoFromTier=true includes ammo DPS +/-30% in band (got " .. tostring(jTier.bandSource) .. ")")

  -- 5c. Ammo Option A secret screen: secret slot-0 link -> ReadTotals fails closed (nil).
  P._cachedPhysical = nil
  local SECRET_SENTINEL = { __secret = true }
  _G.issecretvalue = function(v) return v == SECRET_SENTINEL end
  _G.GetInventoryItemLink = function(u, s) if u == "player" and s == 0 then return SECRET_SENTINEL end end
  local snapSecret = P.ReadTotals(spH25)
  check(snapSecret == nil, "5c. Hunter ReadTotals fails closed on secret slot-0 ammo link")

  -- Restore mocked globals
  _G.UnitLevel            = savedUnitLevel
  _G.UnitRangedAttackPower = savedRAP
  _G.UnitRangedDamage     = savedRDmg
  _G.GetRangedCritChance  = savedRCrit
  _G.GetInventoryItemLink = savedInvLink
  C_TooltipInfo.GetHyperlink = savedGetHyp
  _G.issecretvalue        = savedIsSecret
  P._cachedPhysical       = nil

  -- 5d. Forever physics: Aimed Shot rank flats & Multi-Shot 0 flat & speed preference by level.
  eq(P.aimedShotFlat(19), 0,   "5d. aimedShotFlat(19)")
  eq(P.aimedShotFlat(20), 42,  "5d. aimedShotFlat(20)")
  eq(P.aimedShotFlat(28), 70,  "5d. aimedShotFlat(28)")
  eq(P.aimedShotFlat(36), 115, "5d. aimedShotFlat(36)")
  eq(P.aimedShotFlat(44), 185, "5d. aimedShotFlat(44)")
  eq(P.aimedShotFlat(52), 260, "5d. aimedShotFlat(52)")
  eq(P.aimedShotFlat(60), 350, "5d. aimedShotFlat(60)")

  -- Multi-Shot flat bonus = 0 (L18 has Multi-Shot only; L20 unlocks Aimed Shot +40 flat -> distinct speed/DPS margins).
  local spH10 = physSpec("HUNTER", "marksmanship", 10, "leveling")
  local spH18 = physSpec("HUNTER", "marksmanship", 18, "leveling")
  local spH20 = physSpec("HUNTER", "marksmanship", 20, "leveling")
  local spH60 = physSpec("HUNTER", "marksmanship", 60, "dungeon")

  local _, _, dH10 = PA.decide(
    { WeaponDps = 12.0, WeaponSpeed = 3.2 },
    { WeaponDps = 12.0, WeaponSpeed = 1.8 },
    spH10, physTotals(10, 140, 12, 1.8, 3.5, true), "ranged"
  )
  check(type(dH10) == "table" and near(dH10.physicalAuthority.margin, 0, 1e-9),
    "5d. L10 Hunter is speed-neutral (0% margin)")

  local _, _, dH18 = PA.decide(
    { WeaponDps = 18.0, WeaponSpeed = 3.2 },
    { WeaponDps = 18.0, WeaponSpeed = 1.8 },
    spH18, physTotals(18, 220, 18, 1.8, 3.5, true), "ranged"
  )
  local _, _, dH20 = PA.decide(
    { WeaponDps = 18.0, WeaponSpeed = 3.2 },
    { WeaponDps = 18.0, WeaponSpeed = 1.8 },
    spH20, physTotals(20, 220, 18, 1.8, 3.5, true), "ranged"
  )
  check(type(dH18) == "table" and type(dH20) == "table" and dH18.physicalAuthority.margin > 0
      and dH20.physicalAuthority.margin > dH18.physicalAuthority.margin,
    "5d. L20 Aimed Shot (+40 flat) increases slow-bow advantage vs L18 Multi-Shot (0 flat)")

  local bowFast25 = makeRangedLines("Fast Bow 25", "Bow", 27, 45, 1.8) -- 20.0 DPS
  local bowSlow25 = makeRangedLines("Slow Bow 25", "Bow", 48, 80, 3.2) -- 20.0 DPS
  local v25, r25, det25 = V.compareWeapon(bowSlow25, bowFast25, true, spH25, true, nil, nil,
    physTotals(25, 320, 20, 1.8, 7.5, false))
  check(v25 == "UPGRADE" and type(det25) == "table" and det25.physicalAuthority.margin > 0.05,
    "5d. L25 Hunter slow bow beats fast bow of equal DPS (got " .. fmt(v25, r25) .. ")")

  local bowFast60 = makeRangedLines("Fast Bow 60", "Bow", 54, 90, 1.8)  -- 40.0 DPS
  local bowSlow60 = makeRangedLines("Slow Bow 60", "Bow", 96, 160, 3.2) -- 40.0 DPS
  local v60, r60, det60 = V.compareWeapon(bowSlow60, bowFast60, true, spH60, true, nil, nil,
    physTotals(60, 1100, 40, 1.8, 17.5, false))
  check(v60 == "UPGRADE" and type(det60) == "table" and det60.physicalAuthority.margin > 0.05,
    "5d. L60 Hunter slow bow beats fast bow of equal DPS (got " .. fmt(v60, r60) .. ")")

  -- 5e. Bow <-> Gun same-config swap via Verdict.compareWeapon -> PhysicalAuthority using ammo tier proxy.
  local gunSlow60 = makeRangedLines("Upgrade Gun 60", "Gun", 110, 178, 3.2, "+10 Agility") -- 45.0 DPS
  local vBG, rBG, dBG = V.compareWeapon(gunSlow60, bowFast60, true, spH60, true, nil, nil,
    physTotals(60, 1100, 40, 1.8))
  check(vBG == "UPGRADE" and type(dBG) == "table" and type(dBG.physicalAuthority) == "table"
      and dBG.physicalAuthority.margin > 0.10,
    "5e. Hunter Bow <-> Gun same-config swap judged by physicalAuthority (got " .. fmt(vBG, rBG) .. ")")

  -- 5f. Hunter BestSet: searches slot 16 melee stat-stick AND slot 18 ranged bow simultaneously.
  -- High-DPS melee stat-stick (0 stats) MUST NOT replace a +10 Agi melee weapon, while a low-DPS +20 Agi
  -- stat-stick upgrades slot 16 AND a real bow upgrade is selected for slot 18.
  local resH = BS.FindBestSet({
    spec = spH60,
    totals = physTotals(60, 1100, 40, 1.8, 17.5, false),
    wornBySlot = {
      [16] = {
        id = 10401, name = "Worn Agi Polearm", equipLoc = "INVTYPE_2HWEAPON",
        lines = makeMelee2HLines("Worn Agi Polearm", 70, 110, 3.0, "+10 Agility"),
      },
      [18] = {
        id = 10402, name = "Worn Bow", equipLoc = "INVTYPE_RANGED",
        lines = bowFast60,
      },
    },
    bagItems = {
      {
        id = 10403, name = "High DPS Statless Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
        lines = makeMelee2HLines("High DPS Statless Staff", 210, 270, 3.0), -- 80 DPS, 0 stats
      },
      {
        id = 10404, name = "Low DPS High Agi Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 2, canUse = true,
        lines = makeMelee2HLines("Low DPS High Agi Staff", 30, 42, 3.0, "+25 Agility"),
      },
      {
        id = 10405, name = "Upgrade Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 3, canUse = true,
        lines = gunSlow60,
      },
    },
  })
  check(resH.lockedSlots[16] == nil and resH.lockedSlots[17] == "weapon_locked" and resH.lockedSlots[18] == nil,
    "5f. Hunter BestSet unlocks slots 16 & 18 while keeping slot 17 locked for 2H")
  local h16, h18 = nil, nil
  for _, sw in ipairs(resH.swaps or {}) do
    if sw.equipSlot == 16 then h16 = sw.id end
    if sw.equipSlot == 18 then h18 = sw.id end
  end
  check(resH.status == "proposal" and h16 == 10404 and h18 == 10405,
    "5f. Hunter BestSet picks Agi stat-stick (10404) for slot 16 (ignoring 80 DPS statless 10403) AND Gun (10405) for slot 18")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 6. NON-MONOTONIC WeaponSpeed PARETO GUARD IN BestSet
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spRog = physSpec("ROGUE", "combat", 60, "dungeon")
  local tot60 = physTotals(60, 1100, 30, 1.8)
  local worn16 = {
    id = 10500, name = "Worn Weak Sword", equipLoc = "INVTYPE_WEAPON",
    lines = makeSwordLines("Worn Weak Sword", "Main Hand", 45, 63, 1.8, "+5 Agility"), -- 30.0 DPS
  }
  local fastCand = {
    id = 10501, name = "Fast Equal-Stat Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = makeSwordLines("Fast Equal-Stat Sword", "Main Hand", 56, 72, 1.6, "+10 Agility"), -- 40.0 DPS
  }
  local slowCand = {
    id = 10502, name = "Slow Equal-Stat Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = makeSwordLines("Slow Equal-Stat Sword", "Main Hand", 91, 117, 2.6, "+10 Agility"), -- 40.0 DPS
  }

  -- Order A: fast first, slow second
  local resOrderA = BS.FindBestSet({
    spec = spRog, totals = tot60,
    wornBySlot = { [16] = worn16 },
    bagItems = { fastCand, slowCand },
  })
  -- Order B: slow first, fast second
  local resOrderB = BS.FindBestSet({
    spec = spRog, totals = tot60,
    wornBySlot = { [16] = worn16 },
    bagItems = { slowCand, fastCand },
  })
  local orderABySlot, orderBBySlot = {}, {}
  for _, sw in ipairs(resOrderA.swaps or {}) do orderABySlot[sw.equipSlot] = sw.id end
  for _, sw in ipairs(resOrderB.swaps or {}) do orderBBySlot[sw.equipSlot] = sw.id end
  check(resOrderA.status == "proposal" and #resOrderA.swaps == 2
      and orderABySlot[16] == 10502 and orderABySlot[17] == 10501,
    "6. Combat Rogue selects slower 2.6s sword in MH (10502) and fast in OH (10501) when fast comes first (got 16="
      .. tostring(orderABySlot[16]) .. " 17=" .. tostring(orderABySlot[17]) .. ")")
  check(resOrderB.status == "proposal" and #resOrderB.swaps == 2
      and orderBBySlot[16] == 10502 and orderBBySlot[17] == 10501,
    "6. Combat Rogue selects slower 2.6s sword in MH (10502) and fast in OH (10501) when slow comes first (got 16="
      .. tostring(orderBBySlot[16]) .. " 17=" .. tostring(orderBBySlot[17]) .. ")")

  -- Prot Warrior: slow candidate with equal WeaponDps does NOT Pareto-prune a fast candidate with +2 Strength.
  local spPW = protWarSpec("threat-first", 60)
  local totPW = protWarTotals(60)
  local pwFastBetter = {
    id = 10511, name = "Fast +Str Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = makeSwordLines("Fast +Str Sword", "One-Hand", 56, 72, 1.6, "+10 Stamina", "+12 Strength"), -- 40.0 DPS
  }
  local pwSlowPlain = {
    id = 10512, name = "Slow Plain Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = makeSwordLines("Slow Plain Sword", "One-Hand", 91, 117, 2.6, "+10 Stamina"), -- 40.0 DPS
  }
  local resPWGuard = BS.FindBestSet({
    spec = spPW, totals = totPW,
    wornBySlot = {
      [16] = { id = 10510, name = "Worn Tank Sword", equipLoc = "INVTYPE_WEAPON",
        lines = makeSwordLines("Worn Tank Sword", "One-Hand", 40, 60, 2.0, "+10 Stamina") },
    },
    bagItems = { pwSlowPlain, pwFastBetter },
  })
  check(resPWGuard.status == "proposal" and #resPWGuard.swaps == 1 and resPWGuard.swaps[1].id == 10511,
    "6. Prot Warrior slow sword does not prune fast +12 Str sword (got id=" .. tostring(resPWGuard.swaps and resPWGuard.swaps[1] and resPWGuard.swaps[1].id) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 7. PHASE 1B OWNED PALADIN WEAPONS & PHASE 2 OUT-OF-SCOPE INVARIANTS
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 7a. Prot Paladin slot 16 (Phase 1B): TankAuthority.owns main hand / one-hand == true
  -- (two-hand, ranged, off hand weapon stay false), compareWeapon judged by tankAuthority,
  -- BestSet unlocks slot 16 (keeps slot 18 weapon_locked).
  local spPal = protPalSpec("balanced", 60)
  local totPal = protPalTotals(60)
  check(TA.owns(spPal, "main hand") == true and TA.owns(spPal, "one-hand") == true
      and TA.owns(spPal, "two-hand") == false and TA.owns(spPal, "ranged") == false
      and TA.owns(spPal, "off hand weapon") == false,
    "7a. Prot Paladin TankAuthority owns main hand / one-hand (two-hand/ranged/off hand weapon stay false)")
  local palA = makeSwordLines("Pal Sword A", "One-Hand", 36, 54, 2.0, "+8 Stamina")
  local palB = makeSwordLines("Pal Sword B", "One-Hand", 54, 78, 2.0, "+12 Stamina")
  local vPal, _, dPal = V.compareWeapon(palB, palA, true, spPal, true, nil, nil, totPal)
  check(vPal == "UPGRADE" and type(dPal) == "table" and type(dPal.tankAuthority) == "table",
    "7a. Prot Paladin compareWeapon judged by tankAuthority -> UPGRADE")
  local resPal = BS.FindBestSet({
    spec = spPal, totals = totPal,
    wornBySlot = { [16] = { id = 10601, name = "Pal Sword A", equipLoc = "INVTYPE_WEAPON", lines = palA } },
    bagItems = { { id = 10602, name = "Pal Sword B", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true, lines = palB } },
  })
  check(resPal.lockedSlots[16] == nil and resPal.lockedSlots[18] == "weapon_locked",
    "7a. Prot Paladin BestSet unlocks slot 16 and keeps slot 18 weapon_locked")

  -- 7b. Ret Paladin slot 16 (Phase 1B): PhysicalAuthority.owns main hand / two-hand == true
  -- (ranged, off hand weapon stay false), compareWeapon judged by physicalAuthority,
  -- BestSet unlocks slot 16 (keeps slots 17 & 18 weapon_locked).
  local spRet = physSpec("PALADIN", "ret", 60)
  local totRet = physTotals(60, 900, 40, 3.4)
  check(PA.owns(spRet, "main hand") == true and PA.owns(spRet, "two-hand") == true
      and PA.owns(spRet, "ranged") == false and PA.owns(spRet, "off hand weapon") == false,
    "7b. Ret Paladin PhysicalAuthority owns main hand / two-hand (ranged/off hand weapon stay false)")
  local retA = makeMelee2HLines("Ret 2H A", 100, 140, 3.4, "+10 Strength")
  local retB = makeMelee2HLines("Ret 2H B", 130, 180, 3.4, "+16 Strength")
  local vRet, _, dRet = V.compareWeapon(retB, retA, true, spRet, true, nil, nil, totRet)
  check(vRet == "UPGRADE" and type(dRet) == "table" and type(dRet.physicalAuthority) == "table",
    "7b. Ret Paladin compareWeapon judged by physicalAuthority -> UPGRADE")
  local resRet = BS.FindBestSet({
    spec = spRet, totals = totRet,
    wornBySlot = { [16] = { id = 10611, name = "Ret 2H A", equipLoc = "INVTYPE_2HWEAPON", lines = retA } },
    bagItems = { { id = 10612, name = "Ret 2H B", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true, lines = retB } },
  })
  check(resRet.lockedSlots[16] == nil and resRet.lockedSlots[17] == nil and resRet.lockedSlots[18] == "weapon_locked",
    "7b. Ret Paladin BestSet unlocks slots 16 & 17 (cross-config) and keeps slot 18 weapon_locked")

  -- 7c. Cross-config (2H vs 1H), Hunter Wand / Thrown in slot 18, Melee DW OH weapon stay off authorities & locked.
  local spArms = physSpec("WARRIOR", "arms", 60)
  local tot60  = physTotals(60, 1000, 40, 3.3)
  local arms2H = makeMelee2HLines("Arms 2H", 110, 154, 3.3, "+10 Strength")
  local arms1H = makeSwordLines("Arms 1H", "One-Hand", 72, 108, 2.0, "+20 Strength")
  local _, _, dCross = V.compareWeapon(arms1H, arms2H, true, spArms, true, nil, nil, tot60)
  check(not (type(dCross) == "table" and type(dCross.physicalAuthority) == "table"),
    "7c. Arms 2H vs 1H cross-config stays off physicalAuthority")

  local spHunter = physSpec("HUNTER", "marksmanship", 60)
  local totH60   = physTotals(60, 1100, 40, 2.8, 17.5, false)
  local wandA = { "Lesser Wand", "Ranged  Wand", "15 - 25 Arcane Damage", "Speed 1.50", "(13.3 damage per second)" }
  local wandB = { "Greater Wand", "Ranged  Wand", "30 - 50 Arcane Damage", "Speed 1.50", "(26.7 damage per second)" }
  local _, _, dWand = V.compareWeapon(wandB, wandA, true, spHunter, true, nil, nil, totH60)
  check(not (type(dWand) == "table" and type(dWand.physicalAuthority) == "table"),
    "7c. Hunter Wand vs Wand stays off physicalAuthority")

  local thrownA = { "Simple Throwing Knife", "Ranged  Thrown", "15 - 25 Damage", "Speed 1.50", "(13.3 damage per second)" }
  local thrownB = { "Heavy Throwing Axe", "Ranged  Thrown", "30 - 50 Damage", "Speed 1.50", "(26.7 damage per second)" }
  local _, _, dThrown = V.compareWeapon(thrownB, thrownA, true, spHunter, true, nil, nil, totH60)
  check(not (type(dThrown) == "table" and type(dThrown.physicalAuthority) == "table"),
    "7c. Hunter Thrown vs Thrown stays off physicalAuthority")

  local resHThrown = BS.FindBestSet({
    spec = spHunter, totals = totH60,
    wornBySlot = { [18] = { id = 10621, name = "Simple Throwing Knife", equipLoc = "INVTYPE_THROWN", lines = thrownA } },
    bagItems = {
      { id = 10622, name = "Upgrade Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 1, canUse = true,
        lines = makeRangedLines("Upgrade Bow", "Bow", 110, 178, 3.2, "+15 Agility") },
    },
  })
  check(resHThrown.lockedSlots[18] == "weapon_locked",
    "7c. Hunter BestSet wearing Thrown in slot 18 keeps slot 18 weapon_locked")

  local spRog = physSpec("ROGUE", "combat", 60)
  check(PA.owns(spRog, "off hand weapon") == true,
    "7c. Combat Rogue PhysicalAuthority owns off hand weapon (Phase 2 DW)")
  check(PA.owns(spArms, "off hand weapon") == false,
    "7c. Arms Warrior PhysicalAuthority does NOT own off hand weapon")
  check(PA.owns(physSpec("DRUID", "feral_cat", 60), "off hand weapon") == false,
    "7c. Feral Cat PhysicalAuthority does NOT own off hand weapon")

  -- 7d. WeaponSkill, WandDps, RangedDps (on Warrior/Rogue), on-hit proc line, unknown stat word stay REFUSED everywhere.
  local spPW = protWarSpec("threat-first", 60)
  local totPW = protWarTotals(60)
  for _, badWord in ipairs({ "WeaponSkill", "RangedDps", "Frobnitz" }) do
    local tTok, _, tDet, tFb = TA.decide(
      { WeaponDps = 40, WeaponSpeed = 2.0, [badWord] = 5 },
      { WeaponDps = 35, WeaponSpeed = 2.0 },
      spPW, totPW, "main hand"
    )
    check(tTok == nil and tDet == nil and type(tFb) == "table" and tFb.cause == "moves_unpriced",
      "7d. Prot Warrior TA.decide refuses " .. badWord .. " (got cause=" .. tostring(tFb and tFb.cause) .. ")")
  end
  -- C1-12: WeaponSkill moved from WEAPON_WORDS to UNMEASURED_ORDER (ignored & named, not refused).
  for _, badWord in ipairs({ "WandDps", "RangedDps", "Frobnitz" }) do
    local pTok, _, pDet, pFb = PA.decide(
      { WeaponDps = 45, WeaponSpeed = 2.6, [badWord] = 5 },
      { WeaponDps = 40, WeaponSpeed = 2.6 },
      spRog, tot60, "main hand"
    )
    check(pTok == nil and pDet == nil and type(pFb) == "table" and pFb.cause == "moves_unpriced",
      "7d. Combat Rogue PA.decide refuses " .. badWord .. " (got cause=" .. tostring(pFb and pFb.cause) .. ")")
  end
  do
    local pTok, _, pDet = PA.decide(
      { WeaponDps = 45, WeaponSpeed = 2.6, WeaponSkill = 5 },
      { WeaponDps = 40, WeaponSpeed = 2.6 },
      spRog, tot60, "main hand"
    )
    local ign = type(pDet) == "table" and type(pDet.physicalAuthority) == "table" and pDet.physicalAuthority.ignored or {}
    check(pTok ~= nil and ign[1] == "WeaponSkill",
      "7d. Combat Rogue PA.decide names WeaponSkill unmeasured (C1-12)")
  end

  local procSword = makeSwordLines("Proc Sword", "Main Hand", 80, 120, 2.4, "Chance on hit: Deals 45 shadow damage.")
  local plainSword = makeSwordLines("Plain Sword", "Main Hand", 60, 90, 2.4)
  local _, _, dProc = V.compareWeapon(procSword, plainSword, true, spRog, true, nil, nil, tot60)
  check(not (type(dProc) == "table" and type(dProc.physicalAuthority) == "table"),
    "7d. On-hit proc weapon stays off physicalAuthority in compareWeapon")

  -- C1-12: WeaponSkill is now unmeasured-named on physicalAuthority.
  local _, _, dSkill = V.compareWeapon(
    makeSwordLines("Skill Sword", "Main Hand", 80, 120, 2.4, "+5 Sword Skill"),
    plainSword, true, spRog, true, nil, nil, tot60
  )
  check(type(dSkill) == "table" and type(dSkill.physicalAuthority) == "table"
      and type(dSkill.physicalAuthority.ignored) == "table"
      and dSkill.physicalAuthority.ignored[1] == "WeaponSkill",
    "7d. WeaponSkill weapon is answered with WeaponSkill named unmeasured (C1-12)")

  local _, _, dUnknown = V.compareWeapon(
    makeSwordLines("Mystery Sword", "Main Hand", 80, 120, 2.4, "+10 Frobnitz"),
    plainSword, true, spRog, true, nil, nil, tot60
  )
  check(not (type(dUnknown) == "table" and type(dUnknown.physicalAuthority) == "table"),
    "7d. Unknown stat word stays off physicalAuthority in compareWeapon")
end

if failed > 0 then
  io.stderr:write(string.format("touchstone_a7d_phase1a_weapons_spec: %d of %d failed\n", failed, checks))
  os.exit(1)
end
print(string.format("touchstone_a7d_phase1a_weapons_spec: %d check(s), 0 failed — ok", checks))
