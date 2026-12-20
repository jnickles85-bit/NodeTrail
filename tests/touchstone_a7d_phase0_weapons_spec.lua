-- touchstone_a7d_phase0_weapons_spec.lua — A7(d) Phase 0: stat-stick weapons
-- for Caster, Healer, and Hunter (melee slots 16/17 only), same-configuration
-- only, across pair verdicts (authority + compareWeapon) and Best in Bags.
--
-- Run from the repo root: lua5.1 tests/touchstone_a7d_phase0_weapons_spec.lua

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

local function fmt(v, r)
  return tostring(v) .. " | " .. tostring(r)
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
function UnitClass(unit) if unit == "player" then return "Mage", "MAGE", 8 end end
function UnitLevel(unit) if unit == "player" then return 49 end end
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

local pkg = { PackVersion = function() return "0.4.23" end, Models = {} }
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
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end

local CAu = pkg.Models.CasterAuthority
local HA  = pkg.Models.HealerAuthority
local PA  = pkg.Models.PhysicalAuthority
local TA  = pkg.Models.TankAuthority
local BS  = pkg.Models.BestSet

local function casterSpec(lv, ctx)
  return {
    class = "MAGE", weightsKey = "fire", context = ctx or "dungeon", level = lv or 49,
    role = "spell", clientRole = "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder("MAGE", "spell"),
  }
end

local function healerSpec(class, key, lv, ctx)
  return {
    class = class or "PALADIN", weightsKey = key or "holy", context = ctx or "dungeon", level = lv or 49,
    role = "spell", clientRole = "HEALER", profileSource = "talents", talentTree = "Holy",
    order = V.classRoleOrder(class or "PALADIN", "spell"),
  }
end

local function hunterSpec(lv, ctx)
  return {
    class = "HUNTER", weightsKey = "marksmanship", context = ctx or "dungeon", level = lv or 25,
    role = "melee", clientRole = "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder("HUNTER", "melee"),
  }
end

local function warriorSpec(lv, ctx)
  return {
    class = "WARRIOR", weightsKey = "arms", context = ctx or "dungeon", level = lv or 49,
    role = "melee", clientRole = "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder("WARRIOR", "melee"),
  }
end

local function tankSpec(lv, ctx)
  return {
    class = "PALADIN", weightsKey = "prot", context = ctx or "dungeon", level = lv or 48,
    role = "spell", clientRole = "TANK", profileSource = "talents", talentTree = "Protection",
    order = V.classRoleOrder("PALADIN", "spell"), tankPosture = "balanced",
  }
end

local function casterTotals(lv)
  return {
    level = lv or 49, bonusDamage = 180, crit = 10.0, haste = 4.0,
    stats = { Intellect = 160, Stamina = 210, Spirit = 120, Armor = 800 },
    caster = { spellPower = 180, crit = 10.0, hit = 3.0, haste = 4.0, level = lv or 49 },
  }
end

local function healerTotals(lv)
  return {
    level = lv or 49, pool = 4200, regenCasting = 20, bonusHealing = 240, crit = 10, haste = 0,
    stats = { Intellect = 220, Spirit = 180, Stamina = 180, Armor = 2200 },
  }
end

local function hunterTotals(lv)
  return {
    level = lv or 25,
    physical = { attackPower = 300, weaponDps = 22, crit = 12, hit = 1, expertise = 0, haste = 0, level = lv or 25 },
  }
end

local function meleeTotals(lv)
  return {
    level = lv or 49,
    physical = { attackPower = 600, weaponDps = 45, crit = 15, hit = 2, expertise = 0, haste = 0, level = lv or 49 },
  }
end

local function tankTotals()
  return {
    level = 48, pool = 0, regenCasting = 0, crit = 5, haste = 0, hpPerStamina = 15,
    bonusHealing = 200, bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130, Spirit = 95, Armor = 3100 },
    tank = { hpMax = 2910, armor = 3165, defense = 240, dodge = 5, parry = 5, blockChance = 5, blockValue = 43.2, hpPerStamina = 15, level = 48 },
  }
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. SLICE 0A: CASTER STAT-STICK WEAPONS (AUTHORITY + compareWeapon)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sp = casterSpec()
  local tot = casterTotals()

  check(CAu.owns(sp, "Main Hand") == true, "A1. CasterAuthority owns Main Hand")
  check(CAu.owns(sp, "main hand") == true, "A1. CasterAuthority owns main hand")
  check(CAu.owns(sp, "Off Hand") == true, "A1. CasterAuthority owns Off Hand")
  check(CAu.owns(sp, "Ranged") == false, "A1. CasterAuthority does NOT own Ranged (Wand guard)")
  check(CAu.owns(sp, "ranged") == false, "A1. CasterAuthority does NOT own ranged (Wand guard)")

  -- A2. 2H Staff vs 2H Staff: lower WeaponDps + higher SP wins (overturning Rule B!).
  local staffHiDpsLowSp = {
    "Battle Staff", "Two-Hand", "Staff", "80 - 120 Damage", "Speed 3.00", "(33.3 damage per second)",
    "+8 Intellect", "Equip: Increases damage and healing done by magical spells and effects by up to 8.",
  }
  local staffLoDpsHiSp = {
    "Arcane Seer Staff", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.20", "(15.6 damage per second)",
    "+14 Intellect", "Equip: Increases damage and healing done by magical spells and effects by up to 24.",
  }
  local v, r, d = V.compareWeapon(staffLoDpsHiSp, staffHiDpsLowSp, true, sp, true, nil, nil, tot)
  check(v == "UPGRADE", "A2. Caster 2H lower-DPS higher-SP staff -> UPGRADE (got " .. fmt(v, r) .. ")")
  check(type(d) == "table" and type(d.casterAuthority) == "table",
    "A2. Caster 2H judged by casterAuthority (got detail=" .. tostring(d and d.casterAuthority) .. ")")
  check(type(r) == "string" and r:find("^caster DPS %+") ~= nil and r:find("Weapon DPS", 1, true) == nil,
    "A2. Caster 2H clause uses caster DPS with WeaponDps zeroed (not in tail) (got " .. tostring(r) .. ")")

  -- A3. 1H vs 1H caster dagger swap (different DPS/speed).
  local dagA = { "Apprentice Dagger", "Main Hand", "Dagger", "18 - 34 Damage", "Speed 1.60", "(16.3 damage per second)",
    "+4 Intellect", "Equip: Increases damage and healing done by magical spells and effects by up to 6." }
  local dagB = { "Archmage Blade", "Main Hand", "Dagger", "12 - 22 Damage", "Speed 1.90", "(8.9 damage per second)",
    "+8 Intellect", "Equip: Increases damage and healing done by magical spells and effects by up to 20." }
  local v1, r1, d1 = V.compareWeapon(dagB, dagA, true, sp, true, nil, nil, tot)
  check(v1 == "UPGRADE" and type(d1) == "table" and type(d1.casterAuthority) == "table",
    "A3. Caster 1H vs 1H judged by casterAuthority (got " .. fmt(v1, r1) .. ")")

  -- A4. Cross-config (2H Staff vs 1H Dagger): MUST NOT be judged by CasterAuthority!
  local vx, rx, dx = V.compareWeapon(staffLoDpsHiSp, dagA, true, sp, true, nil, nil, tot)
  check(not (type(dx) == "table" and type(dx.casterAuthority) == "table"),
    "A4. Caster 2H vs 1H cross-config NOT judged by casterAuthority (got " .. fmt(vx, rx) .. ")")

  -- A5. Slot 18 Wand vs Wand: MUST NOT be judged by CasterAuthority!
  local wandLo = { "Lesser Wand", "Ranged", "Wand", "10 - 20 Arcane Damage", "Speed 1.50", "(10.0 damage per second)", "+2 Spirit" }
  local wandHi = { "Greater Wand", "Ranged", "Wand", "40 - 60 Arcane Damage", "Speed 1.50", "(33.3 damage per second)" }
  local vw, rw, dw = V.compareWeapon(wandLo, wandHi, true, sp, true, nil, nil, tot)
  check(not (type(dw) == "table" and type(dw.casterAuthority) == "table"),
    "A5. Caster Wand vs Wand stays off casterAuthority (got " .. fmt(vw, rw) .. ")")

  -- A6. WeaponSkill and Chance-on-hit proc stay REFUSED by CasterAuthority.
  local staffSkill = { "Staff of Mastery", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.20", "(15.6 damage per second)",
    "+14 Intellect", "+5 Staff Skill" }
  local vs, rs, ds = V.compareWeapon(staffSkill, staffHiDpsLowSp, true, sp, true, nil, nil, tot)
  check(not (type(ds) == "table" and type(ds.casterAuthority) == "table"),
    "A6. Caster staff with WeaponSkill falls back from authority (got " .. fmt(vs, rs) .. ")")

  local staffProc = { "Staff of Storms", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.20", "(15.6 damage per second)",
    "+14 Intellect", "Chance on hit: Blasts target for 30 nature damage." }
  local vp, rp, dp = V.compareWeapon(staffProc, staffHiDpsLowSp, true, sp, true, nil, nil, tot)
  check(not (type(dp) == "table" and type(dp.casterAuthority) == "table"),
    "A6. Caster staff with Chance-on-hit proc stays off authority (got " .. fmt(vp, rp) .. ")")

  -- A7. Pre-L10 purity: L5 Mage comparing two stat-less white staves -> about even (+0.0%), no melee fallback.
  local whiteA = { "Bent Staff", "Two-Hand", "Staff", "4 - 8 Damage", "Speed 3.00", "(2.0 damage per second)" }
  local whiteB = { "Sturdy Staff", "Two-Hand", "Staff", "10 - 16 Damage", "Speed 2.80", "(4.6 damage per second)" }
  local v5, r5, d5 = V.compareWeapon(whiteB, whiteA, true, casterSpec(5, "leveling"), true, nil, nil, casterTotals(5))
  check(v5 == "NOT_UPGRADE" and type(d5) == "table" and type(d5.casterAuthority) == "table"
      and type(r5) == "string" and r5:find("^about even %(caster DPS %+0%.0%%") ~= nil,
    "A7. L5 Mage stat-less staves -> pure stat stick about even +0.0% (got " .. fmt(v5, r5) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. SLICE 0A: HEALER STAT-STICK WEAPONS (AUTHORITY + compareWeapon)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local sp = healerSpec("PALADIN", "holy")
  local tot = healerTotals()

  check(HA.owns(sp, "Main Hand") == true, "B1. HealerAuthority owns Main Hand")
  check(HA.owns(sp, "Off Hand") == true, "B1. HealerAuthority owns Off Hand")
  check(HA.owns(sp, "Ranged") == false, "B1. HealerAuthority does NOT own Ranged (Wand guard)")

  -- B2. Healer 1H Mace vs 1H Mace (different DPS/speed): HealerAuthority decides, Weapon DPS/Speed in UNMEASURED tail.
  local maceA = { "Iron Hammer", "Main Hand", "Mace", "45 - 85 Damage", "Speed 2.60", "(25.0 damage per second)",
    "+5 Intellect", "Equip: Increases healing done by spells and effects by up to 10." }
  local maceB = { "Mace of Light", "Main Hand", "Mace", "25 - 45 Damage", "Speed 1.90", "(18.4 damage per second)",
    "+12 Intellect", "Equip: Increases healing done by spells and effects by up to 35." }
  local v, r, d = V.compareWeapon(maceB, maceA, true, sp, true, nil, nil, tot)
  check(v == "UPGRADE" and type(d) == "table" and type(d.healerAuthority) == "table",
    "B2. Healer 1H vs 1H judged by healerAuthority -> UPGRADE (got " .. fmt(v, r) .. ")")
  check(type(r) == "string" and r:find("^healing %+") ~= nil
      and r:find("Weapon DPS", 1, true) ~= nil and r:find("Weapon Speed", 1, true) ~= nil,
    "B2. Healer 1H tail names Weapon DPS, Weapon Speed (UNMEASURED precedence) (got " .. tostring(r) .. ")")

  -- B3. Healer cross-config 2H vs 1H NOT judged by HealerAuthority.
  local staffH = { "Holy Staff", "Two-Hand", "Staff", "50 - 90 Damage", "Speed 3.20", "(21.9 damage per second)",
    "+20 Intellect", "Equip: Increases healing done by spells and effects by up to 40." }
  local vx, rx, dx = V.compareWeapon(staffH, maceA, true, sp, true, nil, nil, tot)
  check(not (type(dx) == "table" and type(dx.healerAuthority) == "table"),
    "B3. Healer 2H vs 1H cross-config NOT judged by healerAuthority (got " .. fmt(vx, rx) .. ")")

  -- B4. Healer Priest Wand vs Wand NOT judged by HealerAuthority.
  local priestSp = healerSpec("PRIEST", "holy")
  local wand1 = { "Wand A", "Ranged", "Wand", "10 - 20 Shadow Damage", "Speed 1.50", "(10.0 damage per second)", "+3 Intellect" }
  local wand2 = { "Wand B", "Ranged", "Wand", "30 - 50 Shadow Damage", "Speed 1.50", "(26.7 damage per second)" }
  local vw, rw, dw = V.compareWeapon(wand1, wand2, true, priestSp, true, nil, nil, tot)
  check(not (type(dw) == "table" and type(dw.healerAuthority) == "table"),
    "B4. Healer Wand vs Wand stays off healerAuthority (got " .. fmt(vw, rw) .. ")")

  -- B5. Healer weapon with WeaponSkill or proc stays off HealerAuthority.
  local maceSkill = { "Mace of Skill", "Main Hand", "Mace", "25 - 45 Damage", "Speed 1.90", "(18.4 damage per second)",
    "+12 Intellect", "+5 Mace Skill" }
  local vs, rs, ds = V.compareWeapon(maceSkill, maceA, true, sp, true, nil, nil, tot)
  check(not (type(ds) == "table" and type(ds.healerAuthority) == "table"),
    "B5. Healer WeaponSkill falls back from authority (got " .. fmt(vs, rs) .. ")")

  -- B6. Holy Paladin Slot 17 Shield vs Holdable judged by HealerAuthority.
  local shield = { "Holy Shield", "Off Hand", "Shield", "1200 Armor", "+25 Block", "+8 Intellect",
    "Equip: Increases healing done by spells and effects by up to 12." }
  local book = { "Tome of Dawn", "Held In Off-hand", "+14 Intellect",
    "Equip: Increases healing done by spells and effects by up to 28." }
  local voh, roh, doh = V.evaluate(book, shield, sp, nil, "Off Hand", tot)
  check(voh == "UPGRADE" and type(doh) == "table" and type(doh.healerAuthority) == "table",
    "B6. Holy Paladin Slot 17 Holdable vs Shield judged by healerAuthority (got " .. fmt(voh, roh) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. SLICE 0B: HUNTER MELEE INSIDE PHYSICAL (PROFILE-LEVEL SLOT ROUTING)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local hSp = hunterSpec()
  local wSp = warriorSpec()
  local hTot = hunterTotals()
  local mTot = meleeTotals()

  local retSp = {
    class = "PALADIN", weightsKey = "ret", context = "dungeon", level = 49,
    role = "melee", clientRole = "DAMAGER", profileSource = "talents",
    order = V.classRoleOrder("PALADIN", "melee"),
  }

  check(PA.owns(hSp, "Main Hand") == true, "C1. PhysicalAuthority owns Hunter Main Hand")
  check(PA.owns(hSp, "Off Hand") == true, "C1. PhysicalAuthority owns Hunter Off Hand")
  check(PA.owns(hSp, "Ranged") == true, "C1. PhysicalAuthority owns Hunter Ranged (Phase 1A)")
  check(PA.owns(retSp, "Main Hand") == true, "C1. PhysicalAuthority owns Ret Paladin Main Hand (Phase 1B)")
  check(PA.owns(wSp, "Main Hand") == true, "C2. PhysicalAuthority owns Warrior Main Hand (Phase 1A)")
  check(PA.owns(wSp, "Ranged") == false, "C2. PhysicalAuthority does NOT own Warrior Ranged")
  check(TA.owns(tankSpec(), "Main Hand") == true, "C2. TankAuthority owns Prot Paladin Main Hand (Phase 1B)")

  -- C3. Hunter 2H vs 2H melee stat stick: higher Agi wins even with lower WeaponDps!
  local poleHiDps = { "Heavy Polearm", "Two-Hand", "Polearm", "60 - 90 Damage", "Speed 3.20", "(23.4 damage per second)", "+2 Agility" }
  local poleHiAgi = { "Hunter's Spear", "Two-Hand", "Polearm", "30 - 50 Damage", "Speed 2.90", "(13.8 damage per second)", "+12 Agility" }
  local vh, rh, dh = V.compareWeapon(poleHiAgi, poleHiDps, true, hSp, true, nil, nil, hTot)
  check(vh == "UPGRADE" and type(dh) == "table" and type(dh.physicalAuthority) == "table",
    "C3. Hunter 2H stat stick lower-DPS higher-Agi -> UPGRADE via physicalAuthority (got " .. fmt(vh, rh) .. ")")

  -- C4. Hunter 2H vs 1H cross-config NOT judged by PhysicalAuthority.
  local sw1H = { "Scout Blade", "One-Hand", "Sword", "20 - 36 Damage", "Speed 2.20", "(12.7 damage per second)", "+5 Agility" }
  local vhx, rhx, dhx = V.compareWeapon(poleHiAgi, sw1H, true, hSp, true, nil, nil, hTot)
  check(not (type(dhx) == "table" and type(dhx.physicalAuthority) == "table"),
    "C4. Hunter 2H vs 1H cross-config NOT judged by physicalAuthority (got " .. fmt(vhx, rhx) .. ")")

  -- C5. Hunter Ranged Slot 18 Bow vs Bow is judged by PhysicalAuthority (Phase 1A);
  -- Caster Wand vs Wand stays off authority (Phase 2).
  local bowA = { "Short Bow", "Ranged", "Bow", "12 - 24 Damage", "Speed 2.20", "(8.2 damage per second)", "+2 Agility" }
  local bowB = { "Long Bow", "Ranged", "Bow", "28 - 52 Damage", "Speed 2.80", "(14.3 damage per second)", "+4 Agility" }
  local vhb, rhb, dhb = V.compareWeapon(bowB, bowA, true, hSp, true, nil, nil, hTot)
  check(vhb == "UPGRADE" and type(dhb) == "table" and type(dhb.physicalAuthority) == "table"
      and type(rhb) == "string" and rhb:find("^physical DPS %+") ~= nil,
    "C5. Hunter Ranged Bow vs Bow judged by physicalAuthority -> UPGRADE (got " .. fmt(vhb, rhb) .. ")")
  local wandA = { "Lesser Wand", "Ranged", "Wand", "10 - 20 Arcane Damage", "Speed 1.50", "(10.0 damage per second)", "+2 Spirit" }
  local wandB = { "Greater Wand", "Ranged", "Wand", "40 - 60 Arcane Damage", "Speed 1.50", "(33.3 damage per second)" }
  local vcw, rcw, dcw = V.compareWeapon(wandA, wandB, true, casterSpec(), true, nil, nil, casterTotals())
  check(not (type(dcw) == "table" and type(dcw.casterAuthority) == "table"),
    "C5. Caster Wand vs Wand stays off authority (Phase 2) (got " .. fmt(vcw, rcw) .. ")")

  -- C6. Warrior 2H vs 2H (Phase 1A) and Ret Paladin 2H vs 2H (Phase 1B) are judged by PhysicalAuthority.
  local vw, rw, dw = V.compareWeapon(poleHiAgi, poleHiDps, true, wSp, true, nil, nil, mTot)
  check(vw == "NOT_UPGRADE" and type(dw) == "table" and type(dw.physicalAuthority) == "table"
      and type(rw) == "string" and rw:find("^net loss %(physical DPS %-") ~= nil,
    "C6. Warrior 2H vs 2H judged by physicalAuthority -> NOT_UPGRADE net loss (got " .. fmt(vw, rw) .. ")")
  local vret, rret, dret = V.compareWeapon(poleHiAgi, poleHiDps, true, retSp, true, nil, nil, mTot)
  check(vret == "NOT_UPGRADE" and type(dret) == "table" and type(dret.physicalAuthority) == "table"
      and type(rret) == "string" and rret:find("^net loss %(physical DPS %-") ~= nil,
    "C6. Ret Paladin 2H vs 2H judged by physicalAuthority -> NOT_UPGRADE net loss (got " .. fmt(vret, rret) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. BEST IN BAGS LOCK-TABLE UNLOCK (PHASE 0)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- D1. Caster wearing 2H Staff: Slots 16 & 17 unlocked for Phase 2 cross-config bundle; 18 locked;
  -- 2003 (1H with higher SP) legally selected over 2002 (2H Staff), skipping proc/skill/wand.
  local resC2H = BS.FindBestSet({
    spec = casterSpec(),
    totals = casterTotals(),
    wornBySlot = {
      [16] = { id = 2001, name = "Old Staff", equipLoc = "INVTYPE_2HWEAPON",
        lines = { "Old Staff", "Two-Hand", "Staff", "70 - 105 Damage", "Speed 3.00", "(29.2 damage per second)",
          "+5 Intellect", "Equip: Increases damage and healing done by magical spells and effects by up to 8." } },
    },
    bagItems = {
      { id = 2002, name = "Seer Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "Seer Staff", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.20", "(15.6 damage per second)",
          "+14 Intellect", "Equip: Increases damage and healing done by magical spells and effects by up to 24." } },
      { id = 2003, name = "Huge 1H Dagger", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
        lines = { "Huge 1H Dagger", "One-Hand", "Dagger", "20 - 30 Damage", "Speed 1.80", "(13.9 damage per second)",
          "+40 Intellect", "Equip: Increases damage and healing done by magical spells and effects by up to 80." } },
      { id = 2004, name = "Proc Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 3, canUse = true,
        lines = { "Proc Staff", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.20", "(15.6 damage per second)",
          "+50 Intellect", "Chance on hit: Blasts target for 50 fire damage." } },
      { id = 2005, name = "Skill Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 4, canUse = true,
        lines = { "Skill Staff", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.20", "(15.6 damage per second)",
          "+50 Intellect", "+5 Staff Skill" } },
      { id = 2006, name = "Wand", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 5, canUse = true,
        lines = { "Wand", "Ranged", "Wand", "30 - 50 Arcane Damage", "Speed 1.50", "(26.7 damage per second)", "+40 Intellect" } },
    },
  })
  check(resC2H.lockedSlots[16] == nil, "D1. Caster 2H: slot 16 unlocked (got " .. tostring(resC2H.lockedSlots[16]) .. ")")
  check(resC2H.lockedSlots[17] == nil, "D1. Caster 2H: slot 17 unlocked for Phase 2 cross-config bundle (got "
      .. tostring(resC2H.lockedSlots[17]) .. ")")
  check(resC2H.lockedSlots[18] == "weapon_locked", "D1. Caster 2H: slot 18 stays weapon_locked")
  check(resC2H.status == "proposal" and #resC2H.swaps == 1 and resC2H.swaps[1].equipSlot == 16
      and resC2H.swaps[1].id == 2003,
    "D1. Caster 2H: swaps 1H Dagger (2003) via cross-config bundle, skipping proc/skill/wand (got status="
      .. tostring(resC2H.status) .. " id=" .. tostring(resC2H.swaps[1] and resC2H.swaps[1].id) .. ")")

  -- D2. Healer wearing 1H + Shield: Slot 16 unlocked for 1H MH-legal, Slot 17 unlocked for Holdable/Shield; 2H ignored.
  local resH1H = BS.FindBestSet({
    spec = healerSpec("PALADIN", "holy"),
    totals = healerTotals(),
    wornBySlot = {
      [16] = { id = 2101, name = "Old Mace", equipLoc = "INVTYPE_WEAPONMAINHAND",
        lines = { "Old Mace", "Main Hand", "Mace", "40 - 70 Damage", "Speed 2.50", "(22.0 damage per second)",
          "+4 Intellect", "Equip: Increases healing done by spells and effects by up to 8." } },
      [17] = { id = 2102, name = "Old Shield", equipLoc = "INVTYPE_SHIELD",
        lines = { "Old Shield", "Off Hand", "Shield", "1200 Armor", "+20 Block", "+4 Intellect" } },
    },
    bagItems = {
      { id = 2103, name = "Light Mace", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "Light Mace", "One-Hand", "Mace", "20 - 35 Damage", "Speed 1.90", "(14.5 damage per second)",
          "+10 Intellect", "Equip: Increases healing done by spells and effects by up to 30." } },
      { id = 2104, name = "Tome of Dawn", equipLoc = "INVTYPE_HOLDABLE", bag = 0, slot = 2, canUse = true,
        lines = { "Tome of Dawn", "Held In Off-hand", "+12 Intellect",
          "Equip: Increases healing done by spells and effects by up to 28." } },
      { id = 2105, name = "Giant 2H Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 3, canUse = true,
        lines = { "Giant 2H Staff", "Two-Hand", "Staff", "50 - 90 Damage", "Speed 3.20", "(21.9 damage per second)",
          "+40 Intellect", "Equip: Increases healing done by spells and effects by up to 90." } },
    },
  })
  check(resH1H.lockedSlots[16] == nil and resH1H.lockedSlots[17] == nil,
    "D2. Healer 1H+Shield: slots 16 & 17 both unlocked")
  check(resH1H.status == "proposal" and #resH1H.swaps == 2,
    "D2. Healer 1H+Shield: upgrades both slot 16 and slot 17, ignoring 2H staff (got status="
      .. tostring(resH1H.status) .. " swaps=" .. tostring(#resH1H.swaps) .. ")")

  -- D3. Empty Slot 16 stays locked.
  local resEmpty = BS.FindBestSet({
    spec = casterSpec(),
    totals = casterTotals(),
    wornBySlot = {},
    bagItems = {
      { id = 2002, name = "Seer Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "Seer Staff", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.20", "(15.6 damage per second)", "+14 Intellect" } },
    },
  })
  check(resEmpty.lockedSlots[16] == "weapon_locked" and resEmpty.lockedSlots[17] == "weapon_locked",
    "D3. Empty Slot 16 keeps slots 16 & 17 locked")

  -- D4. Hunter dual-wielding 1H + 1H: single bag 1H never duplicated; two bag 1Hs fill both hands; MH/OH legality & Unique-Equipped honored.
  local resHDW1 = BS.FindBestSet({
    spec = hunterSpec(),
    totals = hunterTotals(),
    wornBySlot = {
      [16] = { id = 3001, name = "Worn Sword A", equipLoc = "INVTYPE_WEAPON",
        lines = { "Worn Sword A", "One-Hand", "Sword", "20 - 36 Damage", "Speed 2.20", "(12.7 damage per second)", "+2 Agility" } },
      [17] = { id = 3002, name = "Worn Sword B", equipLoc = "INVTYPE_WEAPON",
        lines = { "Worn Sword B", "One-Hand", "Sword", "18 - 32 Damage", "Speed 2.00", "(12.5 damage per second)", "+2 Agility" } },
    },
    bagItems = {
      { id = 3003, name = "Lone Agile Blade", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "Lone Agile Blade", "One-Hand", "Sword", "15 - 25 Damage", "Speed 1.90", "(10.5 damage per second)", "+12 Agility" } },
      { id = 3004, name = "Big Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true,
        lines = { "Big Bow", "Ranged", "Bow", "30 - 50 Damage", "Speed 2.80", "(14.3 damage per second)", "+30 Agility" } },
    },
  })
  check(resHDW1.lockedSlots[16] == nil and resHDW1.lockedSlots[17] == nil and resHDW1.lockedSlots[18] == "weapon_locked",
    "D4a. Hunter DW: slots 16 & 17 unlocked, slot 18 stays locked")
  check(resHDW1.status == "proposal" and #resHDW1.swaps == 1 and resHDW1.swaps[1].id == 3003,
    "D4a. Hunter DW: single 1H in bag swapped into ONE hand only (no duplication), bow ignored (got swaps="
      .. tostring(#resHDW1.swaps) .. ")")

  local resHDW2 = BS.FindBestSet({
    spec = hunterSpec(),
    totals = hunterTotals(),
    wornBySlot = {
      [16] = { id = 3001, name = "Worn Sword A", equipLoc = "INVTYPE_WEAPON",
        lines = { "Worn Sword A", "One-Hand", "Sword", "20 - 36 Damage", "Speed 2.20", "(12.7 damage per second)", "+2 Agility" } },
      [17] = { id = 3002, name = "Worn Sword B", equipLoc = "INVTYPE_WEAPON",
        lines = { "Worn Sword B", "One-Hand", "Sword", "18 - 32 Damage", "Speed 2.00", "(12.5 damage per second)", "+2 Agility" } },
    },
    bagItems = {
      { id = 3010, name = "MH Only Blade", equipLoc = "INVTYPE_WEAPONMAINHAND", bag = 0, slot = 1, canUse = true,
        lines = { "MH Only Blade", "Main Hand", "Sword", "15 - 25 Damage", "Speed 2.00", "(10.0 damage per second)", "+12 Agility" } },
      { id = 3011, name = "OH Only Shiv", equipLoc = "INVTYPE_WEAPONOFFHAND", bag = 0, slot = 2, canUse = true,
        lines = { "OH Only Shiv", "Off Hand", "Dagger", "10 - 18 Damage", "Speed 1.60", "(8.8 damage per second)", "+10 Agility" } },
    },
  })
  check(resHDW2.status == "proposal" and #resHDW2.swaps == 2,
    "D4b. Hunter DW: equips MH-only into slot 16 and OH-only into slot 17 (got swaps=" .. tostring(#resHDW2.swaps) .. ")")
  local mhOk, ohOk = false, false
  for _, sw in ipairs(resHDW2.swaps) do
    if sw.equipSlot == 16 and sw.id == 3010 then mhOk = true end
    if sw.equipSlot == 17 and sw.id == 3011 then ohOk = true end
  end
  check(mhOk and ohOk, "D4b. Hunter DW: slot legality respected (3010->16, 3011->17)")

  -- Unique-Equipped across 16 & 17 for Hunter DW: two copies of same Unique-Equipped ID -> equips only ONE.
  local resHDWU = BS.FindBestSet({
    spec = hunterSpec(),
    totals = hunterTotals(),
    wornBySlot = {
      [16] = { id = 3001, name = "Worn Sword A", equipLoc = "INVTYPE_WEAPON",
        lines = { "Worn Sword A", "One-Hand", "Sword", "20 - 36 Damage", "Speed 2.20", "(12.7 damage per second)", "+2 Agility" } },
      [17] = { id = 3002, name = "Worn Sword B", equipLoc = "INVTYPE_WEAPON",
        lines = { "Worn Sword B", "One-Hand", "Sword", "18 - 32 Damage", "Speed 2.00", "(12.5 damage per second)", "+2 Agility" } },
    },
    bagItems = {
      { id = 3099, name = "Unique Fang", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "Unique Fang", "Unique-Equipped", "One-Hand", "Dagger", "12 - 20 Damage", "Speed 1.70", "(9.4 damage per second)", "+14 Agility" } },
      { id = 3099, name = "Unique Fang", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
        lines = { "Unique Fang", "Unique-Equipped", "One-Hand", "Dagger", "12 - 20 Damage", "Speed 1.70", "(9.4 damage per second)", "+14 Agility" } },
    },
  })
  check(resHDWU.status == "proposal" and #resHDWU.swaps == 1,
    "D4c. Hunter DW: Unique-Equipped prevents equipping two copies of 3099 (got swaps=" .. tostring(#resHDWU.swaps) .. ")")

  -- D5. Warrior 2H, Ret Paladin 2H (Phase 1B), and Prot Paladin 1H (Phase 1B) unlock slot 16;
  -- Warrior/Ret 2H unlock slot 17 for Phase 2 cross-config bundles and keep slot 18 weapon_locked;
  -- Prot Paladin keeps slot 18 weapon_locked.
  local resWar = BS.FindBestSet({
    spec = warriorSpec(),
    totals = meleeTotals(),
    wornBySlot = {
      [16] = { id = 4001, name = "Old Greatsword", equipLoc = "INVTYPE_2HWEAPON",
        lines = { "Old Greatsword", "Two-Hand", "Sword", "60 - 90 Damage", "Speed 3.40", "(22.1 damage per second)", "+5 Strength" } },
    },
    bagItems = {
      { id = 4002, name = "New Greatsword", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "New Greatsword", "Two-Hand", "Sword", "70 - 110 Damage", "Speed 3.40", "(26.5 damage per second)", "+15 Strength" } },
    },
  })
  check(resWar.lockedSlots[16] == nil and resWar.lockedSlots[17] == nil and resWar.lockedSlots[18] == "weapon_locked",
    "D5. Warrior 2H unlocks slots 16 & 17 (cross-config) and keeps slot 18 weapon_locked (got 16="
      .. tostring(resWar.lockedSlots[16]) .. " 17=" .. tostring(resWar.lockedSlots[17]) .. ")")

  local resTank = BS.FindBestSet({
    spec = tankSpec(),
    totals = tankTotals(),
    wornBySlot = {
      [16] = { id = 4101, name = "Rune Sword", equipLoc = "INVTYPE_WEAPON",
        lines = { "Rune Sword", "One-Hand", "Sword", "40 - 70 Damage", "Speed 2.40", "(22.9 damage per second)", "+5 Stamina" } },
    },
    bagItems = {
      { id = 4102, name = "Tank Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "Tank Sword", "One-Hand", "Sword", "45 - 80 Damage", "Speed 2.20", "(28.4 damage per second)", "+15 Stamina" } },
    },
  })
  check(resTank.lockedSlots[16] == nil and resTank.lockedSlots[18] == "weapon_locked",
    "D5. Prot Paladin 1H unlocks slot 16 and keeps slot 18 weapon_locked (Phase 1B) (got 16="
      .. tostring(resTank.lockedSlots[16]) .. ")")

  local resRet = BS.FindBestSet({
    spec = { class = "PALADIN", weightsKey = "ret", context = "dungeon", level = 49, role = "melee", clientRole = "DAMAGER",
      order = V.classRoleOrder("PALADIN", "melee") },
    totals = meleeTotals(),
    wornBySlot = {
      [16] = { id = 4201, name = "Old Ret 2H", equipLoc = "INVTYPE_2HWEAPON",
        lines = { "Old Ret 2H", "Two-Hand", "Sword", "60 - 90 Damage", "Speed 3.40", "(22.1 damage per second)", "+5 Strength" } },
    },
    bagItems = {
      { id = 4202, name = "New Ret 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
        lines = { "New Ret 2H", "Two-Hand", "Sword", "70 - 110 Damage", "Speed 3.40", "(26.5 damage per second)", "+15 Strength" } },
    },
  })
  check(resRet.lockedSlots[16] == nil and resRet.lockedSlots[17] == nil and resRet.lockedSlots[18] == "weapon_locked",
    "D5. Ret Paladin 2H unlocks slots 16 & 17 (cross-config) and keeps slot 18 weapon_locked (got 16="
      .. tostring(resRet.lockedSlots[16]) .. " 17=" .. tostring(resRet.lockedSlots[17]) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. PHASE 0 x DOMINANCE COMPOSITION (STAT-STICK WEAPON WORDS IGNORED, ARMOR FENCED)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- E1. Caster 2H Staff: lower WeaponDps & different WeaponSpeed, sub-floor +8 Int (~+0.16%),
  -- zero loss on any non-weapon stat -> strict dominance UPGRADE (reverse -> net loss).
  -- Adding a -1 Armor loss blocks dominance -> about even.
  local spC, totC = casterSpec(), casterTotals()
  local cTok, cClause, cDet = CAu.decide(
    { WeaponDps = 15.0, WeaponSpeed = 3.2, Armor = 40, Intellect = 13, Stamina = 5 },
    { WeaponDps = 30.0, WeaponSpeed = 2.8, Armor = 40, Intellect = 5,  Stamina = 5 },
    spC, totC, "Main Hand"
  )
  check(cTok == "UPGRADE" and type(cClause) == "string" and cClause:find("^caster DPS %+") ~= nil
      and type(cDet) == "table" and cDet.casterAuthority and cDet.casterAuthority.dominance == "upgrade",
    "E1. Caster stat-stick lower WeaponDps + sub-floor +8 Int -> dominance UPGRADE (got " .. fmt(cTok, cClause) .. ")")

  local cArmTok, cArmClause = CAu.decide(
    { WeaponDps = 15.0, WeaponSpeed = 3.2, Armor = 39, Intellect = 13, Stamina = 5 },
    { WeaponDps = 30.0, WeaponSpeed = 2.8, Armor = 40, Intellect = 5,  Stamina = 5 },
    spC, totC, "Main Hand"
  )
  check(cArmTok == "NOT_UPGRADE" and type(cArmClause) == "string" and cArmClause:find("^about even") ~= nil,
    "E1. Caster stat-stick -1 Armor still blocks dominance -> about even (got " .. fmt(cArmTok, cArmClause) .. ")")

  -- E2. Healer 1H Mace: lower WeaponDps & different WeaponSpeed, sub-floor +8 Int,
  -- zero loss on Armor/Stam -> strict dominance UPGRADE; -1 Armor still blocks dominance.
  local spH, totH = healerSpec("PRIEST", "holy"), healerTotals()
  local hTok, hClause, hDet = HA.decide(
    { WeaponDps = 14.0, WeaponSpeed = 2.4, Armor = 40, Intellect = 13, Stamina = 5 },
    { WeaponDps = 26.0, WeaponSpeed = 1.8, Armor = 40, Intellect = 5,  Stamina = 5 },
    spH, totH, "Main Hand"
  )
  check(hTok == "UPGRADE" and type(hClause) == "string" and hClause:find("^healing %+") ~= nil
      and type(hDet) == "table" and hDet.healerAuthority and hDet.healerAuthority.dominance == "upgrade",
    "E2. Healer stat-stick lower WeaponDps + sub-floor +8 Int -> dominance UPGRADE (got " .. fmt(hTok, hClause) .. ")")

  local hArmTok, hArmClause = HA.decide(
    { WeaponDps = 14.0, WeaponSpeed = 2.4, Armor = 39, Intellect = 13, Stamina = 5 },
    { WeaponDps = 26.0, WeaponSpeed = 1.8, Armor = 40, Intellect = 5,  Stamina = 5 },
    spH, totH, "Main Hand"
  )
  check(hArmTok == "NOT_UPGRADE" and type(hArmClause) == "string" and hArmClause:find("^about even") ~= nil,
    "E2. Healer stat-stick -1 Armor still blocks dominance -> about even (got " .. fmt(hArmTok, hArmClause) .. ")")

  -- E3. Hunter melee stat stick (Main Hand and Off Hand Weapon): lower WeaponDps & different
  -- WeaponSpeed, sub-floor +1 Agi -> strict dominance UPGRADE; -1 Armor still blocks dominance.
  local spP, totP = hunterSpec(49), {
    level = 49,
    physical = { attackPower = 900, weaponDps = 50, crit = 18, hit = 2, expertise = 0, haste = 0, level = 49 },
  }
  for _, sw in ipairs({ "Main Hand", "off hand weapon" }) do
    local pTok, pClause, pDet = PA.decide(
      { WeaponDps = 12.0, WeaponSpeed = 2.9, Armor = 40, Agility = 6, Stamina = 5 },
      { WeaponDps = 28.0, WeaponSpeed = 2.0, Armor = 40, Agility = 5, Stamina = 5 },
      spP, totP, sw
    )
    check(pTok == "UPGRADE" and type(pClause) == "string" and pClause:find("^physical DPS %+") ~= nil
        and type(pDet) == "table" and pDet.physicalAuthority and pDet.physicalAuthority.dominance == "upgrade",
      "E3. Hunter " .. sw .. " lower WeaponDps + sub-floor +1 Agi -> dominance UPGRADE (got " .. fmt(pTok, pClause) .. ")")

    local pArmTok, pArmClause = PA.decide(
      { WeaponDps = 12.0, WeaponSpeed = 2.9, Armor = 39, Agility = 6, Stamina = 5 },
      { WeaponDps = 28.0, WeaponSpeed = 2.0, Armor = 40, Agility = 5, Stamina = 5 },
      spP, totP, sw
    )
    check(pArmTok == "NOT_UPGRADE" and type(pArmClause) == "string" and pArmClause:find("^about even") ~= nil,
      "E3. Hunter " .. sw .. " -1 Armor still blocks dominance -> about even (got " .. fmt(pArmTok, pArmClause) .. ")")
  end
end

if failed > 0 then
  io.stderr:write(string.format("touchstone_a7d_phase0_weapons_spec: %d of %d failed\n", failed, checks))
  os.exit(1)
end
print(string.format("touchstone_a7d_phase0_weapons_spec: %d check(s), 0 failed — ok", checks))
