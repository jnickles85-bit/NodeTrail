-- touchstone_a7d_phase2_weapons_spec.lua — A7(d) Phase 2: cross-config BestSet
-- weapon bundles (Caster, Healer, Melee DPS + atomic prune/anti-churn),
-- dual-wield off-hand weapons (Physical, PhysicalAuthority, Verdict.compareWeapon),
-- and wands (Caster, Healer, CasterAuthority, HealerAuthority, BestSet, fail-closed).
--
-- Run from the worktree root:
--   lua5.1 tests/touchstone_a7d_phase2_weapons_spec.lua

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
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_WEAPON", 0, 2, 10 end,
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

local Adv    = _G.ChestAdvisor
local V      = _G.Verdict
if type(Adv) == "table" and type(Adv.Enable) == "function" then pcall(Adv.Enable) end

local Tank   = pkg.Models.Tank
local Threat = pkg.Models.Threat
local TA     = pkg.Models.TankAuthority
local Caster = pkg.Models.Caster
local CAuth  = pkg.Models.CasterAuthority
local Healer = pkg.Models.Healer
local HAuth  = pkg.Models.HealerAuthority
local P      = pkg.Models.Physical
local PA     = pkg.Models.PhysicalAuthority
local BS     = pkg.Models.BestSet

check(type(Tank) == "table" and type(Threat) == "table" and type(TA) == "table"
    and type(Caster) == "table" and type(CAuth) == "table"
    and type(Healer) == "table" and type(HAuth) == "table"
    and type(P) == "table" and type(PA) == "table" and type(BS) == "table",
  "Phase 2 models and authorities loaded")

local UNM_FLAG = { unmeasured = true }
local PHYS_MH_MODE = { unmeasured = UNM_FLAG.unmeasured, modeledWeapon = true }
local PHYS_OH_MODE = { unmeasured = UNM_FLAG.unmeasured, modeledWeapon = true, weaponSlot = "oh" }

-- ── Spec, Totals & Tooltip Line Builders ───────────────────────────────────

local function casterSpec(class, wk, ctx, lv, tree)
  return {
    class = class, weightsKey = wk, context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "DAMAGER", profileSource = "talents",
    talentTree = tree or wk,
    order = V.classRoleOrder(class, "spell"),
  }
end

local function healerSpec(class, wk, ctx, lv, tree)
  return {
    class = class, weightsKey = wk, context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "HEALER", profileSource = "talents",
    talentTree = tree or "Holy", recordedRole = "spell",
    order = V.classRoleOrder(class, "spell"),
  }
end

local function physSpec(class, wk, ctx, lv, tree)
  return {
    class = class, weightsKey = wk, context = ctx or "dungeon", level = lv or 60,
    role = "melee", clientRole = "DAMAGER", profileSource = "talents",
    talentTree = tree or wk,
    order = V.classRoleOrder(class, "melee"),
  }
end

local function tankSpec(class, wk, posture, ctx, lv)
  return {
    class = class, weightsKey = wk or "prot", context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "TANK", profileSource = "talents", talentTree = "Protection",
    tankPosture = posture or "balanced",
    order = V.classRoleOrder(class, "spell"),
  }
end

local function casterTotals(sp, crit, hit, haste, lv, wandDps)
  local lvl = lv or 60
  return {
    level = lvl,
    caster = {
      spellPower = sp or 250,
      crit = crit or 10,
      hit = hit or 3,
      haste = haste or 0,
      level = lvl,
      wandDps = wandDps,
    },
  }
end

local function healerTotals(bh, crit, regen, manaPool, opts)
  local o = opts or {}
  local lvl = o.level or 60
  return {
    level = lvl,
    pool = manaPool or 5200,
    regenCasting = regen or 35,
    bonusHealing = bh or 320,
    crit = crit or 8,
    haste = o.haste or 0,
    intellect = o.intellect or 260,
    spiritSlope = o.spiritSlope,
    wandDps = o.wandDps,
  }
end

local function physTotals(opts)
  local o = opts or {}
  local lvl = o.level or 60
  return {
    level = lvl,
    physical = {
      attackPower = o.attackPower or 900,
      weaponDps = o.weaponDps or 45,
      weaponSpeed = o.weaponSpeed or 2.6,
      ohWeaponDps = o.ohWeaponDps,
      ohWeaponSpeed = o.ohWeaponSpeed,
      spellPower = o.spellPower or 0,
      crit = o.crit or 15,
      hit = o.hit or 3,
      expertise = o.expertise or 0,
      haste = o.haste or 0,
      level = lvl,
    },
  }
end

local function tankTotals(lv, ws, opts)
  local lvl = lv or 60
  local o = opts or {}
  return {
    level = lvl, pool = 2500, regenCasting = 10,
    crit = o.crit or 6, meleeCrit = o.meleeCrit or 8, haste = 0, hpPerStamina = 10,
    bonusHealing = o.bonusHealing or 200,
    bonusDamage = o.bonusDamage or 180,
    stats = {
      Strength = o.strength or 180, Agility = o.agility or 80, Stamina = 260,
      Intellect = o.intellect or 140, Spirit = 100, Armor = 6200,
    },
    tank = {
      hpMax = 4200, armor = 6200, defense = 320, dodge = 8, parry = 7,
      blockChance = o.blockChance or 16, blockValue = 90, hpPerStamina = 10,
      level = lvl, weaponSpeed = ws or 2.0,
      spellPower = o.spellPower,
      hit = o.hit,
    },
    threat = o.threat or {
      spellPower = o.spellPower or 180, crit = 6, meleeCrit = 8, hit = o.hit or 2,
      hitIncludesTalents = true, attackPower = 500, blockChance = 16,
      weaponDps = o.weaponDps or 35, weaponSpeed = ws or 2.0,
    },
  }
end

local function make1HLines(name, slotLabel, minD, maxD, speed, ...)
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

local function make2HLines(name, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    "Two-Hand  Mace",
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
  return out
end

local function makeStaffLines(name, minD, maxD, speed, ...)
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

local function makeWandLines(name, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    "Ranged  Wand",
    string.format("%d - %d Arcane Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
  return out
end

local function makeBowLines(name, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    "Ranged  Bow",
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
  return out
end

local function findSwap(res, slot)
  if type(res) ~= "table" or type(res.swaps) ~= "table" then return nil end
  for _, sw in ipairs(res.swaps) do
    if sw.equipSlot == slot then return sw end
  end
  return nil
end

local function withGlobals(overrides, fn)
  local saved = {}
  local nilSentinel = {}
  for k, v in pairs(overrides) do
    local cur = rawget(_G, k)
    saved[k] = (cur == nil) and nilSentinel or cur
    rawset(_G, k, v)
  end
  local ok, err = pcall(fn)
  for k, v in pairs(saved) do
    if v == nilSentinel then
      rawset(_G, k, nil)
    else
      rawset(_G, k, v)
    end
  end
  if not ok then error(err, 2) end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. CROSS-CONFIG BEST IN BAGS BUNDLES (BestSet.lua)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 1a. Caster (MAGE fire): 2H Staff -> 1H Sword + Holdable (stat-stick rules)
  local spMage = casterSpec("MAGE", "fire", "dungeon", 60, "Fire")
  local totMage = casterTotals(250, 12, 3, 0, 60)

  local wornStaff = {
    id = 30101, name = "Old Fire Staff", equipLoc = "INVTYPE_2HWEAPON",
    lines = makeStaffLines("Old Fire Staff", 140, 210, 3.0, "+25 Spell Power", "+12 Intellect"),
  }
  local bagMage1H = {
    id = 30102, name = "Mage Spell Blade", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Mage Spell Blade", "One-Hand", 30, 50, 1.8, "+35 Spell Power", "+10 Intellect"),
  }
  local bagHoldable = {
    id = 30103, name = "Tome of Fire", equipLoc = "INVTYPE_HOLDABLE", bag = 0, slot = 2, canUse = true,
    lines = { "Tome of Fire", "Held In Off-hand", "+25 Spell Power", "+8 Intellect" },
  }

  local resMageTo1H = BS.FindBestSet({
    spec = spMage, totals = totMage,
    wornBySlot = { [16] = wornStaff },
    bagItems = { bagMage1H, bagHoldable },
  })
  local sw16 = findSwap(resMageTo1H, 16)
  local sw17 = findSwap(resMageTo1H, 17)
  check(resMageTo1H.status == "proposal" and sw16 ~= nil and sw16.id == 30102
      and sw17 ~= nil and sw17.id == 30103 and sw17.unequip ~= true,
    "1a. Caster MAGE fire 2H Staff -> 1H Sword (30102) + Holdable (30103) despite lower melee DPS/different speed")

  -- 1a reverse: Worn 1H Sword + Holdable -> stronger 2H Staff (slot 16 + slot 17 unequip)
  local wornMage1H = {
    id = 30104, name = "Weak Caster 1H", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Weak Caster 1H", "One-Hand", 40, 60, 2.0, "+12 Spell Power"),
  }
  local wornMageOH = {
    id = 30105, name = "Weak Orb", equipLoc = "INVTYPE_HOLDABLE",
    lines = { "Weak Orb", "Held In Off-hand", "+10 Spell Power" },
  }
  local bagBigStaff = {
    id = 30106, name = "Grand Fire Staff", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
    lines = makeStaffLines("Grand Fire Staff", 90, 140, 3.2, "+65 Spell Power", "+20 Intellect"),
  }
  local resMageTo2H = BS.FindBestSet({
    spec = spMage, totals = totMage,
    wornBySlot = { [16] = wornMage1H, [17] = wornMageOH },
    bagItems = { bagBigStaff },
  })
  local sw16_2h = findSwap(resMageTo2H, 16)
  local sw17_uneq = findSwap(resMageTo2H, 17)
  check(resMageTo2H.status == "proposal"
      and sw16_2h ~= nil and sw16_2h.id == 30106
      and sw17_uneq ~= nil and sw17_uneq.unequip == true and sw17_uneq.id == nil,
    "1a. Caster MAGE fire 1H + Holdable -> stronger 2H Staff (30106) + slot 17 unequip")

  -- 1b. Healer (PRIEST holy & DRUID resto): 2H Staff <-> 1H Mace + Holdable
  local function make1HMaceLines(name, minD, maxD, speed, ...)
    local dps = ((minD + maxD) / 2) / speed
    local out = {
      name,
      "One-Hand  Mace",
      string.format("%d - %d Damage", minD, maxD),
      string.format("Speed %.2f", speed),
      string.format("(%.1f damage per second)", dps),
    }
    for i = 1, select("#", ...) do out[#out + 1] = select(i, ...) end
    return out
  end

  local wornHealStaff = {
    id = 30201, name = "Old Healing Staff", equipLoc = "INVTYPE_2HWEAPON",
    api = { MP5 = 4 },
    lines = makeStaffLines("Old Healing Staff", 90, 140, 3.1, "+35 Healing", "Equip: Restores 4 mana per 5 sec."),
  }
  local bagHealMace = {
    id = 30202, name = "Mace of Renewal", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    api = { MP5 = 6 },
    lines = make1HMaceLines("Mace of Renewal", 40, 65, 2.2, "+48 Healing", "Equip: Restores 6 mana per 5 sec."),
  }
  local bagHealOH = {
    id = 30203, name = "Chalice of Light", equipLoc = "INVTYPE_HOLDABLE", bag = 0, slot = 2, canUse = true,
    api = { MP5 = 5 },
    lines = { "Chalice of Light", "Held In Off-hand", "+32 Healing", "Equip: Restores 5 mana per 5 sec." },
  }
  local wornHealMace = {
    id = 30204, name = "Old Healing Mace", equipLoc = "INVTYPE_WEAPON",
    api = { MP5 = 2 },
    lines = make1HMaceLines("Old Healing Mace", 40, 60, 2.2, "+15 Healing", "Equip: Restores 2 mana per 5 sec."),
  }
  local wornHealOH = {
    id = 30205, name = "Old Holdable", equipLoc = "INVTYPE_HOLDABLE",
    api = { MP5 = 2 },
    lines = { "Old Holdable", "Held In Off-hand", "+12 Healing", "Equip: Restores 2 mana per 5 sec." },
  }
  local bagBigHealStaff = {
    id = 30206, name = "Greatstaff of Grace", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
    api = { MP5 = 12 },
    lines = makeStaffLines("Greatstaff of Grace", 100, 150, 3.2, "+90 Healing", "Equip: Restores 12 mana per 5 sec."),
  }

  for _, case in ipairs({
    { label = "PRIEST holy", spec = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy") },
    { label = "DRUID resto", spec = healerSpec("DRUID", "resto", "dungeon", 60, "Restoration") },
  }) do
    local totH = healerTotals(320, 8, 35, 5200)
    local resH1 = BS.FindBestSet({
      spec = case.spec, totals = totH,
      wornBySlot = { [16] = wornHealStaff },
      bagItems = { bagHealMace, bagHealOH },
    })
    local h16, h17 = findSwap(resH1, 16), findSwap(resH1, 17)
    check(resH1.status == "proposal" and h16 ~= nil and h16.id == 30202
        and h17 ~= nil and h17.id == 30203 and h17.unequip ~= true,
      "1b. Healer " .. case.label .. " 2H Staff -> 1H Mace (30202) + Holdable (30203)")

    local resH2 = BS.FindBestSet({
      spec = case.spec, totals = totH,
      wornBySlot = { [16] = wornHealMace, [17] = wornHealOH },
      bagItems = { bagBigHealStaff },
    })
    local u16, u17 = findSwap(resH2, 16), findSwap(resH2, 17)
    check(resH2.status == "proposal" and u16 ~= nil and u16.id == 30206
        and u17 ~= nil and u17.unequip == true and u17.id == nil,
      "1b. Healer " .. case.label .. " 1H Mace + Holdable -> stronger 2H Staff (30206) + slot 17 unequip")
  end

  -- 1c. Melee DPS cross-config & DW bundles
  -- Fury Warrior: mediocre 2H -> two strong 1H swords (DW bundle)
  local spFury = physSpec("WARRIOR", "fury", "raid", 60, "Fury")
  local totFury = physTotals({ attackPower = 1100, weaponDps = 40.0, weaponSpeed = 3.3, crit = 18, hit = 6 })
  local wornMed2H = {
    id = 30301, name = "Mediocre 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Mediocre 2H", 110, 154, 3.3, "+10 Strength"), -- 40.0 DPS
  }
  local bagFuryMH = {
    id = 30302, name = "Strong Fury MH", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Strong Fury MH", "One-Hand", 130, 182, 2.6, "+15 Strength"), -- 60.0 DPS
  }
  local bagFuryOH = {
    id = 30303, name = "Strong Fury OH", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("Strong Fury OH", "One-Hand", 90, 126, 1.8, "+12 Strength"), -- 60.0 DPS
  }
  local resFuryToDW = BS.FindBestSet({
    spec = spFury, totals = totFury,
    wornBySlot = { [16] = wornMed2H },
    bagItems = { bagFuryMH, bagFuryOH },
  })
  local f16, f17 = findSwap(resFuryToDW, 16), findSwap(resFuryToDW, 17)
  check(resFuryToDW.status == "proposal"
      and f16 ~= nil and f16.id == 30302
      and f17 ~= nil and f17.id == 30303 and f17.unequip ~= true,
    "1c. Fury Warrior mediocre 2H -> strong 1H MH (30302) + 1H OH (30303) DW bundle")

  -- Fury Warrior: weak DW pair -> much stronger 2H (proposes 2H + slot 17 unequip & DW miss penalty drops off)
  local totFuryDW = physTotals({
    attackPower = 900, weaponDps = 35.0, weaponSpeed = 2.4,
    ohWeaponDps = 30.0, ohWeaponSpeed = 1.8, crit = 15, hit = 2,
  })
  local wornWeakMH = {
    id = 30304, name = "Weak DW MH", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Weak DW MH", "One-Hand", 72, 96, 2.4), -- 35.0 DPS
  }
  local wornWeakOH = {
    id = 30305, name = "Weak DW OH", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Weak DW OH", "One-Hand", 45, 63, 1.8), -- 30.0 DPS
  }
  local bagStrong2H = {
    id = 30306, name = "Strong Fury 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
    lines = make2HLines("Strong Fury 2H", 204, 272, 3.4, "+25 Strength"), -- 70.0 DPS
  }
  local resFuryTo2H = BS.FindBestSet({
    spec = spFury, totals = totFuryDW,
    wornBySlot = { [16] = wornWeakMH, [17] = wornWeakOH },
    bagItems = { bagStrong2H },
  })
  local f2h16, f2h17 = findSwap(resFuryTo2H, 16), findSwap(resFuryTo2H, 17)
  check(resFuryTo2H.status == "proposal"
      and f2h16 ~= nil and f2h16.id == 30306
      and f2h17 ~= nil and f2h17.unequip == true and f2h17.id == nil,
    "1c. Fury Warrior weak DW -> strong 2H (30306) + slot 17 unequip")
  check(resFuryTo2H.eval and resFuryTo2H.eval.cp and resFuryTo2H.eval.ep
      and resFuryTo2H.eval.cp.pHit > resFuryTo2H.eval.ep.pHit,
    "1c. Fury Warrior DW -> 2H drops 19% DW white miss penalty (cp.pHit > ep.pHit)")

  -- Enhancement Shaman: 2H -> DW and DW -> 2H
  local spEnh = physSpec("SHAMAN", "enhancement", "dungeon", 60, "Enhancement")
  local totEnh2H = physTotals({ attackPower = 900, weaponDps = 40.0, weaponSpeed = 3.3, crit = 14, hit = 5 })
  local resEnhToDW = BS.FindBestSet({
    spec = spEnh, totals = totEnh2H,
    wornBySlot = { [16] = wornMed2H },
    bagItems = { bagFuryMH, bagFuryOH },
  })
  local e16, e17 = findSwap(resEnhToDW, 16), findSwap(resEnhToDW, 17)
  check(resEnhToDW.status == "proposal" and e16 ~= nil and e16.id == 30302
      and e17 ~= nil and e17.id == 30303 and e17.unequip ~= true,
    "1c. Enhancement Shaman mediocre 2H -> strong DW bundle")

  local totEnhDW = physTotals({
    attackPower = 900, weaponDps = 35.0, weaponSpeed = 2.4,
    ohWeaponDps = 30.0, ohWeaponSpeed = 1.8, crit = 14, hit = 2,
  })
  local resEnhTo2H = BS.FindBestSet({
    spec = spEnh, totals = totEnhDW,
    wornBySlot = { [16] = wornWeakMH, [17] = wornWeakOH },
    bagItems = { bagStrong2H },
  })
  local e2h16, e2h17 = findSwap(resEnhTo2H, 16), findSwap(resEnhTo2H, 17)
  check(resEnhTo2H.status == "proposal" and e2h16 ~= nil and e2h16.id == 30306
      and e2h17 ~= nil and e2h17.unequip == true and e2h17.id == nil
      and resEnhTo2H.eval.cp.pHit > resEnhTo2H.eval.ep.pHit,
    "1c. Enhancement Shaman weak DW -> strong 2H + slot 17 unequip + DW miss penalty drops")

  -- Arms Warrior & Ret Paladin: 2H -> 1H+Shield/Holdable, 1H+Shield -> 2H + unequip 17, NEVER OH weapon
  local wornWeak1H = {
    id = 30310, name = "Weak 1H Sword", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Weak 1H Sword", "One-Hand", 60, 84, 2.4, "+5 Strength"), -- 30.0 DPS
  }
  local wornBasicShield = {
    id = 30311, name = "Basic Shield", equipLoc = "INVTYPE_SHIELD",
    lines = { "Basic Shield", "Off Hand  Shield", "1200 Armor", "+10 Strength", "+10 Stamina" },
  }
  local bagStrong1H = {
    id = 30312, name = "Strong 1H Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Strong 1H Sword", "One-Hand", 156, 208, 2.6, "+20 Strength"), -- 70.0 DPS
  }
  local bagStrongShield = {
    id = 30313, name = "Strong Str Shield", equipLoc = "INVTYPE_SHIELD", bag = 0, slot = 2, canUse = true,
    lines = { "Strong Str Shield", "Off Hand  Shield", "2200 Armor", "+25 Strength", "+20 Stamina" },
  }
  local trapOHWeapon = {
    id = 30314, name = "Trap Off-Hand Sword", equipLoc = "INVTYPE_WEAPONOFFHAND", bag = 0, slot = 3, canUse = true,
    lines = make1HLines("Trap Off-Hand Sword", "Off Hand", 200, 260, 2.0, "+50 Strength"), -- 115 DPS
  }
  local trapSecond1H = {
    id = 30315, name = "Trap Second 1H", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 4, canUse = true,
    lines = make1HLines("Trap Second 1H", "One-Hand", 100, 140, 2.0, "+30 Strength"), -- 60.0 DPS (only for OH test below)
  }

  for _, case in ipairs({
    { label = "Arms Warrior", spec = physSpec("WARRIOR", "arms", "dungeon", 60, "Arms") },
    { label = "Ret Paladin",  spec = physSpec("PALADIN", "ret",  "dungeon", 60, "Retribution") },
  }) do
    local tot2H = physTotals({ attackPower = 900, weaponDps = 40.0, weaponSpeed = 3.3, crit = 14, hit = 3 })
    -- 2H -> 1H + Shield
    local resTo1HShield = BS.FindBestSet({
      spec = case.spec, totals = tot2H,
      wornBySlot = { [16] = wornMed2H },
      bagItems = { bagStrong1H, bagStrongShield, trapOHWeapon },
    })
    local s16, s17 = findSwap(resTo1HShield, 16), findSwap(resTo1HShield, 17)
    check(resTo1HShield.status == "proposal"
        and s16 ~= nil and s16.id == 30312
        and s17 ~= nil and s17.id == 30313 and s17.unequip ~= true,
      "1c. " .. case.label .. " weak 2H -> strong 1H (30312) + Shield (30313), ignores Trap OH weapon (30314)")

    -- Even with ONLY OH weapons in bags (INVTYPE_WEAPONOFFHAND + second INVTYPE_WEAPON), never puts OH weapon in 17
    local resNoOHWeapon = BS.FindBestSet({
      spec = case.spec, totals = physTotals({ attackPower = 900, weaponDps = 70.0, weaponSpeed = 2.6, crit = 14, hit = 3 }),
      wornBySlot = { [16] = bagStrong1H },
      bagItems = { trapOHWeapon, trapSecond1H },
    })
    local no17 = findSwap(resNoOHWeapon, 17)
    check(no17 == nil,
      "1c. " .. case.label .. " never equips INVTYPE_WEAPONOFFHAND or second INVTYPE_WEAPON into slot 17")

    -- 1H + Shield -> strong 2H + unequip 17
    local tot1HShield = physTotals({ attackPower = 900, weaponDps = 30.0, weaponSpeed = 2.4, crit = 14, hit = 3 })
    local resTo2H = BS.FindBestSet({
      spec = case.spec, totals = tot1HShield,
      wornBySlot = { [16] = wornWeak1H, [17] = wornBasicShield },
      bagItems = { bagStrong2H },
    })
    local r16, r17 = findSwap(resTo2H, 16), findSwap(resTo2H, 17)
    check(resTo2H.status == "proposal"
        and r16 ~= nil and r16.id == 30306
        and r17 ~= nil and r17.unequip == true and r17.id == nil,
      "1c. " .. case.label .. " 1H + Shield -> strong 2H (30306) + slot 17 unequip")
  end

  -- Combat Rogue: DW joint (16, 17) stage
  local spRogue = physSpec("ROGUE", "combat", "dungeon", 60, "Combat")
  local totRogue = physTotals({
    attackPower = 950, weaponDps = 35.0, weaponSpeed = 2.4,
    ohWeaponDps = 30.0, ohWeaponSpeed = 1.8, crit = 18, hit = 5,
  })
  local rogueSlowHi = {
    id = 30321, name = "Slow Heavy Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Slow Heavy Sword", "One-Hand", 140, 196, 2.8, "+10 Agility"), -- 60.0 DPS, 2.8s
  }
  local rogueFastSec = {
    id = 30322, name = "Fast Secondary Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("Fast Secondary Sword", "One-Hand", 68, 94, 1.5, "+10 Agility"), -- 54.0 DPS, 1.5s
  }
  -- Test both bag orderings: slower high-DPS always lands in MH (16), secondary in OH (17)
  for _, orderCase in ipairs({
    { name = "slow-first", items = { rogueSlowHi, rogueFastSec } },
    { name = "fast-first", items = { rogueFastSec, rogueSlowHi } },
  }) do
    local resRog = BS.FindBestSet({
      spec = spRogue, totals = totRogue,
      wornBySlot = { [16] = wornWeakMH, [17] = wornWeakOH },
      bagItems = orderCase.items,
    })
    local r16, r17 = findSwap(resRog, 16), findSwap(resRog, 17)
    check(resRog.status == "proposal"
        and r16 ~= nil and r16.id == 30321
        and r17 ~= nil and r17.id == 30322,
      "1c. Combat Rogue DW (" .. orderCase.name .. ") puts slower high-DPS sword in MH (30321) and secondary in OH (30322)")
  end

  -- Never uses same physical bag item in both hands
  local resRogSingleCopy = BS.FindBestSet({
    spec = spRogue, totals = totRogue,
    wornBySlot = { [16] = wornWeakMH, [17] = wornWeakOH },
    bagItems = { rogueSlowHi },
  })
  local sc16, sc17 = findSwap(resRogSingleCopy, 16), findSwap(resRogSingleCopy, 17)
  check(resRogSingleCopy.status == "proposal" and sc16 ~= nil and sc16.id == 30321 and sc17 == nil,
    "1c. Combat Rogue never equips same physical bag item in both hands (30321 MH only)")

  -- Respects Unique-Equipped across hands (two distinct bag copies with same id + Unique-Equipped)
  local rogueUniq1 = {
    id = 30325, name = "Unique Twin Blade", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Unique Twin Blade", "One-Hand", 140, 196, 2.8, "Unique-Equipped", "+10 Agility"),
  }
  local rogueUniq2 = {
    id = 30325, name = "Unique Twin Blade", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("Unique Twin Blade", "One-Hand", 140, 196, 2.8, "Unique-Equipped", "+10 Agility"),
  }
  local resRogUnique = BS.FindBestSet({
    spec = spRogue, totals = totRogue,
    wornBySlot = { [16] = wornWeakMH, [17] = wornWeakOH },
    bagItems = { rogueUniq1, rogueUniq2 },
  })
  local ru16, ru17 = findSwap(resRogUnique, 16), findSwap(resRogUnique, 17)
  check(resRogUnique.status == "proposal" and not (ru16 ~= nil and ru17 ~= nil),
    "1c. Combat Rogue respects Unique-Equipped across both hands (cannot equip two copies of 30325)")

  -- Respects INVTYPE_WEAPONMAINHAND / INVTYPE_WEAPONOFFHAND legality
  local rogueMHOnly = {
    id = 30326, name = "MH Only Sword", equipLoc = "INVTYPE_WEAPONMAINHAND", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("MH Only Sword", "Main Hand", 110, 154, 2.4, "+15 Agility"), -- 55.0 DPS
  }
  local rogueOHOnly = {
    id = 30327, name = "OH Only Sword", equipLoc = "INVTYPE_WEAPONOFFHAND", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("OH Only Sword", "Off Hand", 126, 174, 2.0, "+20 Agility"), -- 75.0 DPS (higher DPS than MHOnly!)
  }
  local resRogHandLock = BS.FindBestSet({
    spec = spRogue, totals = totRogue,
    wornBySlot = { [16] = wornWeakMH, [17] = wornWeakOH },
    bagItems = { rogueMHOnly, rogueOHOnly },
  })
  local hl16, hl17 = findSwap(resRogHandLock, 16), findSwap(resRogHandLock, 17)
  check(resRogHandLock.status == "proposal"
      and hl16 ~= nil and hl16.id == 30326
      and hl17 ~= nil and hl17.id == 30327,
    "1c. Combat Rogue respects INVTYPE_WEAPONMAINHAND (30326->16) & INVTYPE_WEAPONOFFHAND (30327->17) even when OH-only has higher DPS")

  -- 1d. Unchanged / Excluded Profiles: Prot Paladin & Prot Warrior NEVER propose 2H; Hunter unchanged
  local wornProt1H = {
    id = 30401, name = "Prot 1H", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Prot 1H", "One-Hand", 60, 84, 2.0, "+10 Stamina"), -- 36.0 DPS
  }
  local wornProtShield = {
    id = 30402, name = "Prot Shield", equipLoc = "INVTYPE_SHIELD",
    lines = { "Prot Shield", "Off Hand  Shield", "1500 Armor", "+30 Block", "+12 Stamina" },
  }
  local trapProt2H = {
    id = 30403, name = "Huge Trap 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
    lines = make2HLines("Huge Trap 2H", 220, 300, 3.5, "+40 Stamina", "+30 Strength"),
  }
  for _, tSpec in ipairs({
    tankSpec("PALADIN", "prot", "balanced", "dungeon", 60),
    tankSpec("WARRIOR", "prot", "balanced", "dungeon", 60),
  }) do
    local resTank = BS.FindBestSet({
      spec = tSpec,
      totals = tankTotals(60, 2.0),
      wornBySlot = { [16] = wornProt1H, [17] = wornProtShield },
      bagItems = { trapProt2H },
    })
    check(findSwap(resTank, 16) == nil and findSwap(resTank, 17) == nil,
      "1d. Tank " .. tSpec.class .. " wearing 1H+Shield NEVER proposes 2H (stays 1H+Shield)")
  end

  -- Hunter: keeps slot 18 modeled and slots 16/17 Phase 0 stat-stick same-config
  local spHunter = physSpec("HUNTER", "beast_mastery", "dungeon", 60, "Beast Mastery")
  local totHunter = physTotals({ attackPower = 1000, weaponDps = 40.0, weaponSpeed = 2.8, crit = 15, hit = 3 })
  local wornHunt2H = {
    id = 30410, name = "Hunt 2H Polearm", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Hunt 2H Polearm", 100, 140, 3.0, "+15 Agility"),
  }
  local wornHuntBow = {
    id = 30411, name = "Old Bow", equipLoc = "INVTYPE_RANGED",
    lines = makeBowLines("Old Bow", 84, 140, 2.8), -- 40.0 DPS
  }
  local bagHunt1H = {
    id = 30412, name = "Hunt Stat 1H", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Hunt Stat 1H", "One-Hand", 50, 70, 2.0, "+25 Agility"),
  }
  local bagHuntOH = {
    id = 30413, name = "Hunt Stat OH", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("Hunt Stat OH", "One-Hand", 50, 70, 2.0, "+25 Agility"),
  }
  local bagHuntBowUpg = {
    id = 30414, name = "New Strong Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 3, canUse = true,
    lines = makeBowLines("New Strong Bow", 112, 168, 2.8, "+10 Agility"), -- 50.0 DPS
  }
  local resHunt = BS.FindBestSet({
    spec = spHunter, totals = totHunter,
    wornBySlot = { [16] = wornHunt2H, [18] = wornHuntBow },
    bagItems = { bagHunt1H, bagHuntOH, bagHuntBowUpg },
  })
  check(resHunt.lockedSlots[17] == "weapon_locked" and resHunt.lockedSlots[18] == nil
      and findSwap(resHunt, 16) == nil and findSwap(resHunt, 17) == nil
      and findSwap(resHunt, 18) ~= nil and findSwap(resHunt, 18).id == 30414,
    "1d. Hunter keeps slot 18 modeled (30414) and does NOT cross-config 2H -> 1H+1H")

  local wornHunt1Ha = {
    id = 30415, name = "Hunt Old 1Ha", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Hunt Old 1Ha", "One-Hand", 40, 60, 2.0, "+5 Agility"),
  }
  local wornHunt1Hb = {
    id = 30416, name = "Hunt Old 1Hb", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Hunt Old 1Hb", "One-Hand", 40, 60, 2.0, "+5 Agility"),
  }
  local bagHuntTrap2H = {
    id = 30417, name = "Hunt Huge 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 4, canUse = true,
    lines = make2HLines("Hunt Huge 2H", 200, 280, 3.4, "+60 Agility"),
  }
  local resHuntDW = BS.FindBestSet({
    spec = spHunter, totals = totHunter,
    wornBySlot = { [16] = wornHunt1Ha, [17] = wornHunt1Hb, [18] = wornHuntBow },
    bagItems = { bagHunt1H, bagHuntOH, bagHuntTrap2H, bagHuntBowUpg },
  })
  local hdw16, hdw17, hdw18 = findSwap(resHuntDW, 16), findSwap(resHuntDW, 17), findSwap(resHuntDW, 18)
  check(resHuntDW.status == "proposal"
      and hdw16 ~= nil and (hdw16.id == 30412 or hdw16.id == 30413)
      and hdw17 ~= nil and (hdw17.id == 30412 or hdw17.id == 30413) and hdw16.id ~= hdw17.id
      and hdw18 ~= nil and hdw18.id == 30414,
    "1d. Hunter DW stat-sticks stay same-config 1H+1H (excludes 2H 30417) while slot 18 upgrades bow (30414)")

  -- 1e. Atomic Cross-Config Prune & Sub-Floor Anti-Churn
  -- Big Chest upgrade + tiny marginal cross-config 2H -> 1H+OH bundle (gain <= 0.1% pruneEps):
  -- prune pass drops BOTH slot 16 and slot 17 atomically, leaving ONLY the chest swap.
  local wornMageStaffPrune = {
    id = 30510, name = "Mage 50 SP Staff", equipLoc = "INVTYPE_2HWEAPON",
    lines = makeStaffLines("Mage 50 SP Staff", 80, 120, 3.0, "+50 Spell Power"),
  }
  local bagMage1HPrune = {
    id = 30511, name = "Mage 26 SP 1H", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("Mage 26 SP 1H", "One-Hand", 40, 60, 2.0, "+26 Spell Power"),
  }
  local bagMageOHPrune = {
    id = 30512, name = "Mage 25 SP OH", equipLoc = "INVTYPE_HOLDABLE", bag = 0, slot = 3, canUse = true,
    lines = { "Mage 25 SP OH", "Held In Off-hand", "+25 Spell Power" }, -- +1 SP net gain (~0.08% <= 0.1% pruneEps!)
  }
  local wornMageRobe = {
    id = 30513, name = "Old Robe", equipLoc = "INVTYPE_CHEST",
    lines = { "Old Robe", "Chest", "Cloth", "100 Armor", "+5 Spell Power" },
  }
  local bagBigRobe = {
    id = 30514, name = "Big Robe", equipLoc = "INVTYPE_CHEST", bag = 0, slot = 4, canUse = true,
    lines = { "Big Robe", "Chest", "Cloth", "120 Armor", "+60 Spell Power" },
  }
  local resPruneCaster = BS.FindBestSet({
    spec = spMage, totals = casterTotals(600, 10, 6, 0, 60),
    wornBySlot = { [5] = wornMageRobe, [16] = wornMageStaffPrune },
    bagItems = { bagBigRobe, bagMage1HPrune, bagMageOHPrune },
  })
  check(resPruneCaster.status == "proposal"
      and #resPruneCaster.swaps == 1 and resPruneCaster.swaps[1].id == 30514
      and findSwap(resPruneCaster, 16) == nil and findSwap(resPruneCaster, 17) == nil
      and resPruneCaster.stats.prunedSwaps == 2,
    "1e. Caster atomic cross-config prune drops BOTH slot 16 & 17 together when marginal gain <= pruneEps, leaving only big chest (30514)")

  -- Also test Physical (Arms Warrior: 2H -> 1H + Shield with tiny marginal gain alongside big chest upgrade)
  local spArms = physSpec("WARRIOR", "arms", "dungeon", 60, "Arms")
  local totArmsPrune = physTotals({ attackPower = 1200, weaponDps = 60.0, weaponSpeed = 3.3, crit = 15, hit = 6 })
  local wornArmsChest = {
    id = 30501, name = "Old Chest", equipLoc = "INVTYPE_CHEST",
    lines = { "Old Chest", "Chest", "Plate", "500 Armor", "+10 Stamina" },
  }
  local bagArmsBigChest = {
    id = 30502, name = "Huge Crit Chest", equipLoc = "INVTYPE_CHEST", bag = 0, slot = 1, canUse = true,
    lines = { "Huge Crit Chest", "Chest", "Plate", "650 Armor", "+120 Crit", "+20 Stamina" },
  }
  local wornArms2H = {
    id = 30520, name = "Arms 60 DPS 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Arms 60 DPS 2H", 165, 231, 3.3, "+20 Strength"), -- 60.0 DPS, +20 Str
  }
  local bagArmsShieldMarg = {
    id = 30523, name = "Arms Marginal Shield", equipLoc = "INVTYPE_SHIELD", bag = 0, slot = 3, canUse = true,
    lines = { "Arms Marginal Shield", "Off Hand  Shield", "1500 Armor", "+10 Strength" },
  }
  local bagArms1HTiny = {
    id = 30524, name = "Arms Tiny 1H", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("Arms Tiny 1H", "One-Hand", 166, 233, 2.4, "+10 Strength"), -- 83.1 DPS (~0.055% marginal gain <= pruneEps)
  }
  local resPruneArms = BS.FindBestSet({
    spec = spArms, totals = totArmsPrune,
    wornBySlot = { [5] = wornArmsChest, [16] = wornArms2H },
    bagItems = { bagArmsBigChest, bagArms1HTiny, bagArmsShieldMarg },
  })
  local pa16, pa17, pa5 = findSwap(resPruneArms, 16), findSwap(resPruneArms, 17), findSwap(resPruneArms, 5)
  -- Re-baselined (SS cast-cadence divisor, card §9.3 — flagged as the one
  -- verdict-shaped move in the suite, for Ruth/Jeremy ruling): the 1H candidate's
  -- instant channel is no longer divided by the worn 2H speed (3.3 s), so the
  -- 83.1-DPS one-hander clears the prune epsilon in a 2H slot. Measured:
  -- raw=3, pruned=0; the proposal carries Arms Tiny 1H (30524) + Marginal Shield
  -- (30523) beside the chest (30502) instead of pruning slots 16+17.
  check(resPruneArms.status == "proposal" and pa5 ~= nil and pa5.id == 30502
      and pa16 ~= nil and pa16.id == 30524
      and pa17 ~= nil and pa17.id == 30523
      and resPruneArms.stats.rawSwapCount == 3 and resPruneArms.stats.prunedSwaps == 0,
    "1e. Arms Warrior cross-config bundle now survives prune (raw=3, pruned=0), keeping chest (30502) + 1H (30524) + shield (30523)")

  -- Sub-floor anti-churn: Caster 2H -> 1H+OH for +1 SP (< 0.5% floor) fails downside gate
  local resSubFloor = BS.FindBestSet({
    spec = spMage, totals = casterTotals(600, 10, 6, 0, 60),
    wornBySlot = { [16] = wornMageStaffPrune },
    bagItems = { bagMage1HPrune, bagMageOHPrune },
  })
  check(resSubFloor.status == "about_even" and resSubFloor.cause == "under_gate",
    "1e. Cross-config bundle with sub-floor gain (< 0.5%) fails downside gate (about_even / under_gate), got "
    .. tostring(resSubFloor.status) .. "/" .. tostring(resSubFloor.cause))
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. PAIR VERDICTS STAY SAME-CONFIG (Verdict.compareWeapon & Verdict.evaluate)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spMage = casterSpec("MAGE", "fire", "dungeon", 60, "Fire")
  local totMage = casterTotals(250, 12, 3, 0, 60)
  local spPriest = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy")
  local totPriest = healerTotals(320, 8, 35, 5200)
  local spFury = physSpec("WARRIOR", "fury", "dungeon", 60, "Fury")
  local totFury = physTotals({ attackPower = 950, weaponDps = 45, weaponSpeed = 2.6 })
  local spProt = tankSpec("WARRIOR", "prot", "balanced", "dungeon", 60)
  local totProt = tankTotals(60, 2.0)

  local w1H = make1HLines("Pair 1H", "One-Hand", 60, 90, 2.0, "+15 Stamina", "+15 Spell Power")
  local w2H = make2HLines("Pair 2H", 130, 190, 3.2, "+25 Stamina", "+30 Spell Power")

  for _, case in ipairs({
    { name = "Caster",   spec = spMage,   tot = totMage,   key = "casterAuthority" },
    { name = "Healer",   spec = spPriest, tot = totPriest, key = "healerAuthority" },
    { name = "Physical", spec = spFury,   tot = totFury,   key = "physicalAuthority" },
    { name = "Tank",     spec = spProt,   tot = totProt,   key = "tankAuthority" },
  }) do
    local _, _, dCW1 = V.compareWeapon(w1H, w2H, true, case.spec, true, nil, nil, case.tot)
    local _, _, dCW2 = V.compareWeapon(w2H, w1H, true, case.spec, true, nil, nil, case.tot)
    local _, _, dEV1 = V.evaluate(w1H, w2H, case.spec, nil, "main hand", case.tot)
    local _, _, dEV2 = V.evaluate(w2H, w1H, case.spec, nil, "main hand", case.tot)
    check(not (type(dCW1) == "table" and type(dCW1[case.key]) == "table")
        and not (type(dCW2) == "table" and type(dCW2[case.key]) == "table"),
      "2. Verdict.compareWeapon 2H vs 1H stays OFF " .. case.key)
    check(not (type(dEV1) == "table" and type(dEV1[case.key]) == "table")
        and not (type(dEV2) == "table" and type(dEV2[case.key]) == "table"),
      "2. Verdict.evaluate 2H vs 1H stays OFF " .. case.key)
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. DUAL-WIELD OFF-HAND WEAPONS (Physical.lua, PhysicalAuthority.lua, compareWeapon)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 3a. P.DW_OH_PENALTY == 0.50 declared in P.STAMP.declaredCells
  check(near(P.DW_OH_PENALTY, 0.50, 1e-9), "3a. P.DW_OH_PENALTY == 0.50")
  local foundOhDecl = false
  for _, cell in ipairs(P.STAMP.declaredCells or {}) do
    if tostring(cell):lower():find("off-hand", 1, true) and tostring(cell):find("0.50", 1, true) then
      foundOhDecl = true
    end
  end
  check(foundOhDecl, "3a. P.STAMP.declaredCells declares 0.50 DW off-hand penalty")

  -- 3b. P.ReadTotals recovers ohWeaponDps & ohWeaponSpeed, nil when not DW, nil on secret OH
  local spFury = physSpec("WARRIOR", "fury", "dungeon", 60, "Fury")
  P._cachedPhysical = nil
  withGlobals({
    UnitLevel = function() return 60 end,
    UnitAttackPower = function() return 700, 0, 0 end, -- AP/14 = 50
    GetCritChance = function() return 18.0 end,
    GetMeleeHaste = function() return 0 end,
    UnitAttackSpeed = function() return 2.4, 1.8 end,
    -- MH: 50 DPS + 50 AP/14 = 100 DPS * 2.4 = 240 avg
    -- OH: (40 DPS + 50 AP/14) * 0.50 = 45 DPS * 1.8 = 81 avg
    UnitDamage = function() return 240, 240, 81, 81 end,
  }, function()
    local snap = P.ReadTotals(spFury)
    check(type(snap) == "table"
        and near(snap.weaponDps, 50.0, 1e-6)
        and near(snap.weaponSpeed, 2.4, 1e-6)
        and near(snap.ohWeaponDps, 40.0, 1e-6)
        and near(snap.ohWeaponSpeed, 1.8, 1e-6),
      "3b. P.ReadTotals recovers ohWeaponDps=40.0 & ohWeaponSpeed=1.8 (undoing 50% OH penalty & AP/14)")
  end)

  P._cachedPhysical = nil
  withGlobals({
    UnitLevel = function() return 60 end,
    UnitAttackPower = function() return 700, 0, 0 end,
    GetCritChance = function() return 18.0 end,
    GetMeleeHaste = function() return 0 end,
    UnitAttackSpeed = function() return 2.4, nil end,
    UnitDamage = function() return 240, 240, 0, 0 end,
  }, function()
    local snap = P.ReadTotals(spFury)
    check(type(snap) == "table" and snap.ohWeaponDps == nil and snap.ohWeaponSpeed == nil,
      "3b. P.ReadTotals returns nil OH fields when not DW")
  end)

  local SECRET = {}
  P._cachedPhysical = nil
  withGlobals({
    issecretvalue = function(v) return v == SECRET end,
    UnitLevel = function() return 60 end,
    UnitAttackPower = function() return 700, 0, 0 end,
    GetCritChance = function() return 18.0 end,
    GetMeleeHaste = function() return 0 end,
    UnitAttackSpeed = function() return 2.4, SECRET end,
    UnitDamage = function() return 240, 240, 81, 81 end,
  }, function()
    local snap = P.ReadTotals(spFury)
    check(snap == nil, "3b. P.ReadTotals fails closed (nil) when OH return is secret")
  end)
  P._cachedPhysical = nil

  -- 3c. PA.owns(spec, "off hand weapon") ownership matrix
  for _, case in ipairs({
    { spec = physSpec("WARRIOR", "fury", "dungeon", 60),        want = true,  label = "Fury Warrior" },
    { spec = physSpec("ROGUE",   "assassination", "dungeon", 60), want = true, label = "Assassination Rogue" },
    { spec = physSpec("ROGUE",   "combat", "dungeon", 60),    want = true,  label = "Combat Rogue" },
    { spec = physSpec("ROGUE",   "subtlety", "dungeon", 60),  want = true,  label = "Subtlety Rogue" },
    { spec = physSpec("SHAMAN",  "enhancement", "dungeon", 60), want = true, label = "Enhancement Shaman" },
    { spec = physSpec("HUNTER",  "beast_mastery", "dungeon", 60), want = true, label = "BM Hunter" },
    { spec = physSpec("WARRIOR", "arms", "dungeon", 60),        want = false, label = "Arms Warrior" },
    { spec = physSpec("PALADIN", "ret",  "dungeon", 60),        want = false, label = "Ret Paladin" },
    { spec = physSpec("DRUID",   "feral_cat", "dungeon", 60),   want = false, label = "Feral Cat" },
  }) do
    eq(PA.owns(case.spec, "off hand weapon"), case.want,
      "3c. PA.owns(" .. case.label .. ", 'off hand weapon')")
  end

  -- 3d. P.judge / PA.decide / Verdict.compareWeapon (off-hand row): higher-DPS OH sword UPGRADE,
  --     and +10 DPS on OH yields smaller % margin than +10 DPS on MH (50% OH white penalty).
  local totOhCmp = physTotals({
    attackPower = 900, weaponDps = 50.0, weaponSpeed = 2.4,
    ohWeaponDps = 40.0, ohWeaponSpeed = 1.8, crit = 15, hit = 4,
  })
  local ohWornLines = make1HLines("Worn OH Sword", "Off Hand", 63, 81, 1.8) -- 40.0 DPS
  local ohCandLines = make1HLines("Upg OH Sword",  "Off Hand", 81, 99, 1.8) -- 50.0 DPS (+10 DPS)
  local mhWornLines = make1HLines("Worn MH Sword", "Main Hand", 108, 132, 2.4) -- 50.0 DPS
  local mhCandLines = make1HLines("Upg MH Sword",  "Main Hand", 132, 156, 2.4) -- 60.0 DPS (+10 DPS)

  local vOh, rOh, dOh = V.compareWeapon(ohCandLines, ohWornLines, true, spFury, true, nil, { offHand = true }, totOhCmp)
  local vMh, rMh, dMh = V.compareWeapon(mhCandLines, mhWornLines, true, spFury, true, nil, nil, totOhCmp)
  check(vOh == "UPGRADE" and type(dOh) == "table" and type(dOh.physicalAuthority) == "table"
      and dOh.physicalAuthority.upgrade == true,
    "3d. Verdict.compareWeapon off-hand row +10 DPS is decisive UPGRADE: " .. fmt(vOh, rOh))
  check(vMh == "UPGRADE" and type(dMh) == "table" and type(dMh.physicalAuthority) == "table",
    "3d. Verdict.compareWeapon main-hand row +10 DPS is decisive UPGRADE: " .. fmt(vMh, rMh))
  check(dOh.physicalAuthority.margin < dMh.physicalAuthority.margin,
    "3d. +10 DPS on OH (" .. tostring(dOh.physicalAuthority.margin) .. ") < +10 DPS on MH ("
    .. tostring(dMh.physicalAuthority.margin) .. ") due to 50% OH white penalty")

  local jOh = P.judge(
    { WeaponDps = 50.0, WeaponSpeed = 1.8 },
    { WeaponDps = 40.0, WeaponSpeed = 1.8 },
    spFury, totOhCmp, PHYS_OH_MODE
  )
  local jMh = P.judge(
    { WeaponDps = 60.0, WeaponSpeed = 2.4 },
    { WeaponDps = 50.0, WeaponSpeed = 2.4 },
    spFury, totOhCmp, PHYS_MH_MODE
  )
  check(type(jOh) == "table" and jOh.state == "UPGRADE"
      and type(jMh) == "table" and jMh.state == "UPGRADE"
      and jOh.margin < jMh.margin,
    "3d. P.judge OH +10 DPS margin < MH +10 DPS margin")

  -- 3e. Dominance composition on modeled OH: losing WeaponDps, WeaponSpeed, or Armor blocks strict dominance
  local tokDom, _, detDom = PA.decide(
    { WeaponDps = 40.1, WeaponSpeed = 1.8, Armor = 50 },
    { WeaponDps = 40.0, WeaponSpeed = 1.8, Armor = 50 },
    spFury, totOhCmp, "off hand weapon"
  )
  check(tokDom == "UPGRADE" and detDom and detDom.physicalAuthority.dominance == "upgrade",
    "3e. OH dominance fires when +0.1 WeaponDps with equal WeaponSpeed and Armor")

  local tokLoseSpd, _, detLoseSpd = PA.decide(
    { WeaponDps = 40.1, WeaponSpeed = 1.7, Armor = 50 },
    { WeaponDps = 40.0, WeaponSpeed = 1.8, Armor = 50 },
    spFury, totOhCmp, "off hand weapon"
  )
  check(tokLoseSpd == "NOT_UPGRADE" and detLoseSpd and detLoseSpd.physicalAuthority.dominance == nil,
    "3e. OH losing WeaponSpeed blocks strict dominance")

  local tokLoseDps, _, detLoseDps = PA.decide(
    { WeaponDps = 39.9, WeaponSpeed = 1.8, Agility = 1, Armor = 50 },
    { WeaponDps = 40.0, WeaponSpeed = 1.8, Agility = 0, Armor = 50 },
    spFury, totOhCmp, "off hand weapon"
  )
  check(tokLoseDps == "NOT_UPGRADE" and detLoseDps and detLoseDps.physicalAuthority.dominance == nil,
    "3e. OH losing WeaponDps blocks strict dominance")

  local tokLoseArm, _, detLoseArm = PA.decide(
    { WeaponDps = 40.1, WeaponSpeed = 1.8, Armor = 0 },
    { WeaponDps = 40.0, WeaponSpeed = 1.8, Armor = 50 },
    spFury, totOhCmp, "off hand weapon"
  )
  check(tokLoseArm == "NOT_UPGRADE" and detLoseArm and detLoseArm.physicalAuthority.dominance == nil,
    "3e. OH losing Armor blocks strict dominance")

  -- 3f. Missing OH WeaponDps or WeaponSpeed fails closed (incomplete_totals)
  local totNoOh = physTotals({ attackPower = 900, weaponDps = 50.0, weaponSpeed = 2.4, crit = 15, hit = 4 })
  local jMissDps, _, cMissDps = P.judge(
    { WeaponDps = 50.0, WeaponSpeed = 1.8 },
    { WeaponSpeed = 1.8 },
    spFury, totNoOh, PHYS_OH_MODE
  )
  eq(jMissDps, nil, "3f. P.judge missing OH WeaponDps returns nil")
  eq(cMissDps, "incomplete_totals", "3f. P.judge missing OH WeaponDps fails closed with incomplete_totals")

  local jMissSpd, _, cMissSpd = P.judge(
    { WeaponDps = 50.0, WeaponSpeed = 1.8 },
    { WeaponDps = 40.0 },
    spFury, totNoOh, PHYS_OH_MODE
  )
  eq(jMissSpd, nil, "3f. P.judge missing OH WeaponSpeed returns nil")
  eq(cMissSpd, "incomplete_totals", "3f. P.judge missing OH WeaponSpeed fails closed with incomplete_totals")

  local pMissTok, _, _, pMissFb = PA.decide(
    { WeaponDps = 50.0, WeaponSpeed = 1.8 },
    { WeaponDps = 40.0 },
    spFury, totNoOh, "off hand weapon"
  )
  check(pMissTok == nil and type(pMissFb) == "table" and pMissFb.cause == "incomplete_totals",
    "3f. PA.decide missing OH WeaponSpeed falls back with incomplete_totals")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. WANDS (Caster MAGE/WARLOCK/PRIEST + Healer PRIEST, Slot 18)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 4a. Ownership: CA.owns & HA.owns for "wand" vs "ranged"
  for _, case in ipairs({
    { spec = casterSpec("MAGE",    "fire", "dungeon", 60),        want = true,  label = "MAGE fire" },
    { spec = casterSpec("WARLOCK", "destruction", "dungeon", 60), want = true,  label = "WARLOCK destruction" },
    { spec = casterSpec("PRIEST",  "shadow", "dungeon", 60),      want = true,  label = "PRIEST shadow" },
    { spec = casterSpec("SHAMAN",  "elemental", "dungeon", 60),   want = false, label = "SHAMAN elemental" },
    { spec = casterSpec("DRUID",   "balance", "dungeon", 60),     want = false, label = "DRUID balance" },
  }) do
    eq(CAuth.owns(case.spec, "wand"), case.want, "4a. CA.owns(" .. case.label .. ", 'wand')")
    eq(CAuth.owns(case.spec, "ranged"), false, "4a. CA.owns(" .. case.label .. ", 'ranged') stays false")
  end

  for _, case in ipairs({
    { spec = healerSpec("PRIEST",  "holy",  "dungeon", 60, "Holy"),        want = true,  label = "PRIEST holy" },
    { spec = healerSpec("PRIEST",  "disc",  "dungeon", 60, "Discipline"),  want = true,  label = "PRIEST disc" },
    { spec = healerSpec("PALADIN", "holy",  "dungeon", 60, "Holy"),        want = false, label = "PALADIN holy" },
    { spec = healerSpec("DRUID",   "resto", "dungeon", 60, "Restoration"), want = false, label = "DRUID resto" },
    { spec = healerSpec("SHAMAN",  "resto", "dungeon", 60, "Restoration"), want = false, label = "SHAMAN resto" },
  }) do
    eq(HAuth.owns(case.spec, "wand"), case.want, "4a. HA.owns(" .. case.label .. ", 'wand')")
    eq(HAuth.owns(case.spec, "ranged"), false, "4a. HA.owns(" .. case.label .. ", 'ranged') stays false")
  end

  -- 4b. Zero SP Scaling on Shoot (official Blizzard ruling)
  local spMageLvl = casterSpec("MAGE", "fire", "leveling", 40, "Fire")
  local totMageLvlLow = casterTotals(50, 8, 0, 0, 40)
  local totMageLvlHi  = casterTotals(600, 8, 0, 0, 40)
  local spPriestLvl = healerSpec("PRIEST", "holy", "leveling", 40, "Holy")
  local totPriestLvlLow = healerTotals(50, 8, 20, 2500, { level = 40 })
  local totPriestLvlHi  = healerTotals(600, 8, 20, 2500, { level = 40 })

  local wand20 = makeWandLines("Wand 20", 24, 36, 1.5) -- 20.0 DPS
  local wand30 = makeWandLines("Wand 30", 36, 54, 1.5) -- 30.0 DPS

  local vMW, rMW, dMW = V.compareWeapon(wand30, wand20, true, spMageLvl, true, nil, nil, totMageLvlLow)
  check(vMW == "UPGRADE" and type(dMW) == "table" and type(dMW.casterAuthority) == "table"
      and dMW.casterAuthority.upgrade == true,
    "4b. Pure wand DPS upgrade (20 -> 30) in leveling is decisive UPGRADE for Mage: " .. fmt(vMW, rMW))

  local vPW, rPW, dPW = V.compareWeapon(wand30, wand20, true, spPriestLvl, true, nil, nil, totPriestLvlLow)
  check(vPW == "UPGRADE" and type(dPW) == "table" and type(dPW.healerAuthority) == "table"
      and dPW.healerAuthority.upgrade == true,
    "4b. Pure wand DPS upgrade (20 -> 30) in leveling is decisive UPGRADE for Holy Priest: " .. fmt(vPW, rPW))

  -- Verify Shoot term does NOT scale with SpellPower:
  -- Mage: higher baseline SP increases M_spell while wand Shoot delta stays unchanged -> fractional margin shrinks!
  local _, _, dMWH = V.compareWeapon(wand30, wand20, true, spMageLvl, true, nil, nil, totMageLvlHi)
  check(type(dMWH) == "table" and type(dMWH.casterAuthority) == "table"
      and dMWH.casterAuthority.margin < dMW.casterAuthority.margin,
    "4b. Caster WandDps margin shrinks as baseline SpellPower rises (50 SP -> "
    .. tostring(dMW.casterAuthority.margin) .. ", 600 SP -> " .. tostring(dMWH.casterAuthority.margin) .. ")")

  -- Healer Priest: higher baseline bonusHealing does not scale Shoot damage (margin invariant / does not grow with SP)
  local _, _, dPWH = V.compareWeapon(wand30, wand20, true, spPriestLvl, true, nil, nil, totPriestLvlHi)
  check(type(dPWH) == "table" and type(dPWH.healerAuthority) == "table"
      and near(dPWH.healerAuthority.margin, dPW.healerAuthority.margin, 1e-9),
    "4b. Healer WandDps margin does not grow with baseline Healing (50 BH -> "
    .. tostring(dPW.healerAuthority.margin) .. ", 600 BH -> " .. tostring(dPWH.healerAuthority.margin) .. ")")

  -- Carried spell stats price for spells in raid:
  -- Caster: +18 SpellPower wand beats +5 higher WandDps wand with 0 SP
  local spMageRaid = casterSpec("MAGE", "fire", "raid", 60, "Fire")
  local totMageRaid = casterTotals(450, 15, 6, 0, 60)
  local wandHiDpsNoSp = makeWandLines("High DPS Wand", 45, 69, 1.5) -- 38.0 DPS, 0 SP
  local wandSpCaster  = makeWandLines("Spell Wand",    39, 60, 1.5, "+18 Spell Power") -- 33.0 DPS (-5), +18 SP
  local vCStat, rCStat, dCStat = V.compareWeapon(wandSpCaster, wandHiDpsNoSp, true, spMageRaid, true, nil, nil, totMageRaid)
  check(vCStat == "UPGRADE" and type(dCStat) == "table" and type(dCStat.casterAuthority) == "table"
      and dCStat.casterAuthority.upgrade == true,
    "4b. Raid Caster wand with +18 SpellPower decisively beats +5 higher WandDps wand: " .. fmt(vCStat, rCStat))

  -- Healer Priest: +22 Healing, +4 MP5 wand beats +5 higher WandDps wand with 0 spell stats
  local spPriestRaid = healerSpec("PRIEST", "holy", "raid", 60, "Holy")
  local totPriestRaid = healerTotals(500, 10, 45, 6000)
  local wandSpHealer = makeWandLines("Healer Wand", 39, 60, 1.5, "+22 Healing", "Equip: Restores 4 mana per 5 sec.") -- 33.0 DPS (-5), +22 Heal, +4 MP5
  local vHStat, rHStat, dHStat = V.compareWeapon(
    wandSpHealer, wandHiDpsNoSp, true, spPriestRaid, true,
    { candidate = { MP5 = 4 } }, nil, totPriestRaid
  )
  check(vHStat == "UPGRADE" and type(dHStat) == "table" and type(dHStat.healerAuthority) == "table"
      and dHStat.healerAuthority.upgrade == true,
    "4b. Raid Healer Priest wand with +22 Healing +4 MP5 decisively beats +5 higher WandDps wand: " .. fmt(vHStat, rHStat))

  -- 4c. Dominance composition on wands:
  -- Higher WandDps + different WeaponSpeed triggers strict dominance (WeaponSpeed ignored),
  -- while lower WandDps or lower Armor blocks strict dominance.
  local spMageDng = casterSpec("MAGE", "fire", "dungeon", 60, "Fire")
  local totMageDng = casterTotals(400, 12, 3, 0, 60)
  local tokWandDom, _, detWandDom = CAuth.decide(
    { WandDps = 30.5, WeaponSpeed = 1.8, Armor = 10 },
    { WandDps = 30.0, WeaponSpeed = 1.5, Armor = 10 },
    spMageDng, totMageDng, "wand"
  )
  check(tokWandDom == "UPGRADE" and detWandDom and detWandDom.casterAuthority.dominance == "upgrade",
    "4c. Caster wand higher WandDps + different WeaponSpeed triggers strict dominance")

  local tokWandLoseDps, _, detWandLoseDps = CAuth.decide(
    { WandDps = 29.0, WeaponSpeed = 1.5, SpellPower = 1 },
    { WandDps = 30.0, WeaponSpeed = 1.5, SpellPower = 0 },
    spMageDng, totMageDng, "wand"
  )
  check(tokWandLoseDps == "NOT_UPGRADE" and detWandLoseDps and detWandLoseDps.casterAuthority.dominance == nil,
    "4c. Caster wand lower WandDps blocks strict dominance")

  local tokWandLoseArm, _, detWandLoseArm = CAuth.decide(
    { WandDps = 30.5, WeaponSpeed = 1.5, Armor = 0 },
    { WandDps = 30.0, WeaponSpeed = 1.5, Armor = 10 },
    spMageDng, totMageDng, "wand"
  )
  check(tokWandLoseArm == "NOT_UPGRADE" and detWandLoseArm and detWandLoseArm.casterAuthority.dominance == nil,
    "4c. Caster wand lower Armor blocks strict dominance")

  -- Also check Healer wand dominance composition.
  -- RE-PINNED Dec 20, 2026 (owner ruling): a WandDps-only gain no longer
  -- triggers Healer strict dominance — Shoot damage is priced into the
  -- healer output scalar, but it is not a healing gain, so this pair is
  -- about even now. The Caster twin above is unchanged (WandDps IS the
  -- caster axis). Full legs: touchstone_healer_wand_dominance_spec.lua.
  local spPriestDng = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy")
  local totPriestDng = healerTotals(400, 8, 35, 5200)
  local hTokDom, _, hDetDom = HAuth.decide(
    { WandDps = 30.5, WeaponSpeed = 1.8, Armor = 10 },
    { WandDps = 30.0, WeaponSpeed = 1.5, Armor = 10 },
    spPriestDng, totPriestDng, "wand"
  )
  check(hTokDom == "NOT_UPGRADE" and hDetDom and hDetDom.healerAuthority.dominance == nil,
    "4c. Healer wand WandDps-only gain no longer triggers strict dominance (owner ruling Dec 20, 2026)")

  local hTokLoseArm, _, hDetLoseArm = HAuth.decide(
    { WandDps = 30.5, WeaponSpeed = 1.5, Armor = 0 },
    { WandDps = 30.0, WeaponSpeed = 1.5, Armor = 10 },
    spPriestDng, totPriestDng, "wand"
  )
  check(hTokLoseArm == "NOT_UPGRADE" and hDetLoseArm and hDetLoseArm.healerAuthority.dominance == nil,
    "4c. Healer wand lower Armor blocks strict dominance")

  -- 4d. BestSet wands: unlocks slot 18 for Mage/Warlock/Shadow Priest & Holy/Disc Priest;
  --     locks slot 18 for non-wand Casters/Healers; degrades cleanly (unreadable_worn).
  local wornWand18 = {
    id = 30601, name = "Old Wand", equipLoc = "INVTYPE_RANGEDRIGHT",
    lines = makeWandLines("Old Wand", 24, 36, 1.5, "+5 Spell Power"), -- 20 DPS
  }
  local bagWand18 = {
    id = 30602, name = "Strong Spell Wand", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 1, canUse = true,
    lines = makeWandLines("Strong Spell Wand", 36, 54, 1.5, "+25 Spell Power"), -- 30 DPS
  }
  local bagWandHeal18 = {
    id = 30603, name = "Strong Healing Wand", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 1, canUse = true,
    api = { MP5 = 5 },
    lines = makeWandLines("Strong Healing Wand", 36, 54, 1.5, "+30 Healing", "Equip: Restores 5 mana per 5 sec."), -- 30 DPS
  }
  local wornCasterStaff = {
    id = 30604, name = "Caster Worn Staff", equipLoc = "INVTYPE_2HWEAPON",
    lines = makeStaffLines("Caster Worn Staff", 80, 120, 3.0, "+20 Spell Power"),
  }
  local bagCasterChest = {
    id = 30605, name = "Caster Chest Upg", equipLoc = "INVTYPE_CHEST", bag = 0, slot = 2, canUse = true,
    lines = { "Caster Chest Upg", "Chest", "Cloth", "120 Armor", "+30 Spell Power" },
  }
  local wornCasterChest = {
    id = 30606, name = "Caster Chest Old", equipLoc = "INVTYPE_CHEST",
    lines = { "Caster Chest Old", "Chest", "Cloth", "100 Armor", "+10 Spell Power" },
  }

  for _, case in ipairs({
    { label = "MAGE fire",       spec = casterSpec("MAGE", "fire", "dungeon", 60, "Fire"),           tot = totMageDng },
    { label = "WARLOCK destro",  spec = casterSpec("WARLOCK", "destruction", "dungeon", 60, "Destruction"), tot = totMageDng },
    { label = "PRIEST shadow",   spec = casterSpec("PRIEST", "shadow", "dungeon", 60, "Shadow"),       tot = totMageDng },
  }) do
    local resCW = BS.FindBestSet({
      spec = case.spec, totals = case.tot,
      wornBySlot = { [5] = wornCasterChest, [16] = wornCasterStaff, [18] = wornWand18 },
      bagItems = { bagWand18, bagCasterChest },
    })
    local w18 = findSwap(resCW, 18)
    local c5 = findSwap(resCW, 5)
    check(resCW.lockedSlots[18] == nil and resCW.status == "proposal"
        and w18 ~= nil and w18.id == 30602 and c5 ~= nil and c5.id == 30605,
      "4d. BestSet " .. case.label .. " unlocks slot 18 and upgrades wand (30602) alongside chest (30605)")
  end

  for _, case in ipairs({
    { label = "PRIEST holy", spec = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy") },
    { label = "PRIEST disc", spec = healerSpec("PRIEST", "disc", "dungeon", 60, "Discipline") },
  }) do
    local resHW = BS.FindBestSet({
      spec = case.spec, totals = totPriestDng,
      wornBySlot = { [5] = wornCasterChest, [16] = wornCasterStaff, [18] = wornWand18 },
      bagItems = { bagWandHeal18, bagCasterChest },
    })
    local w18 = findSwap(resHW, 18)
    check(resHW.lockedSlots[18] == nil and resHW.status == "proposal"
        and w18 ~= nil and w18.id == 30603,
      "4d. BestSet " .. case.label .. " unlocks slot 18 and upgrades wand (30603)")
  end

  -- Phase 3 Relic Casters/Healers unlock slot 18 when a matching Relic is worn (SHAMAN Totem, DRUID Idol, PALADIN Libram),
  -- still reject Wands in slot 18, and keep empty slot 18 weapon_locked.
  for _, case in ipairs({
    { label = "SHAMAN ele Totem",    spec = casterSpec("SHAMAN", "elemental", "dungeon", 60, "Elemental"), tot = totMageDng,
      relic    = { id = 30610, name = "Totem",     equipLoc = "INVTYPE_RELIC", lines = { "Totem", "Relic  Totem", "+10 Spell Power" } },
      bagRelic = { id = 30613, name = "Totem Hi",  equipLoc = "INVTYPE_RELIC", bag = 0, slot = 2, canUse = true, lines = { "Totem Hi", "Relic  Totem", "+25 Spell Power" } } },
    { label = "DRUID bal Idol",      spec = casterSpec("DRUID", "balance", "dungeon", 60, "Balance"),     tot = totMageDng,
      relic    = { id = 30611, name = "Idol",      equipLoc = "INVTYPE_RELIC", lines = { "Idol", "Relic  Idol", "+10 Spell Power" } },
      bagRelic = { id = 30614, name = "Idol Hi",   equipLoc = "INVTYPE_RELIC", bag = 0, slot = 2, canUse = true, lines = { "Idol Hi", "Relic  Idol", "+25 Spell Power" } } },
    { label = "PALADIN holy Libram", spec = healerSpec("PALADIN", "holy", "dungeon", 60, "Holy"),         tot = totPriestDng,
      relic    = { id = 30612, name = "Libram",    equipLoc = "INVTYPE_RELIC", lines = { "Libram", "Relic  Libram", "+15 Healing" } },
      bagRelic = { id = 30615, name = "Libram Hi", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 2, canUse = true, lines = { "Libram Hi", "Relic  Libram", "+35 Healing" } } },
  }) do
    local resRelic = BS.FindBestSet({
      spec = case.spec, totals = case.tot,
      wornBySlot = { [16] = wornCasterStaff, [18] = case.relic },
      bagItems = { bagWand18 },
    })
    check(resRelic.lockedSlots[18] == nil and findSwap(resRelic, 18) == nil,
      "4d. BestSet " .. case.label .. " unlocks slot 18 as Phase 3 relic and rejects Wand in bags")

    local resRelicEmpty = BS.FindBestSet({
      spec = case.spec, totals = case.tot,
      wornBySlot = { [16] = wornCasterStaff },
      bagItems = { bagWand18, case.bagRelic },
    })
    check(resRelicEmpty.lockedSlots[18] == "weapon_locked" and findSwap(resRelicEmpty, 18) == nil,
      "4d. BestSet " .. case.label .. " keeps empty slot 18 weapon_locked")
  end

  -- Worn wand lacking readable DPS degrades cleanly (unreadable_worn) while armour still upgrades
  local unreadableWand = {
    id = 30620, name = "Unreadable Wand", equipLoc = "INVTYPE_RANGEDRIGHT",
    lines = { "Unreadable Wand", "Ranged  Wand", "+5 Spell Power" }, -- no DPS line
  }
  local resDegWand = BS.FindBestSet({
    spec = spMageDng, totals = totMageDng,
    wornBySlot = { [5] = wornCasterChest, [16] = wornCasterStaff, [18] = unreadableWand },
    bagItems = { bagWand18, bagCasterChest },
  })
  check(resDegWand.lockedSlots[18] == "unreadable_worn"
      and resDegWand.status == "proposal"
      and findSwap(resDegWand, 5) ~= nil and findSwap(resDegWand, 5).id == 30605
      and findSwap(resDegWand, 18) == nil,
    "4d. BestSet degrades cleanly (slot 18 unreadable_worn) when worn wand lacks readable DPS, still upgrades chest")

  -- 4e. Wand vs Non-Wand & Refused Words (Fail-Closed)
  local relicLines = { "Totem A", "Relic  Totem", "+15 Spell Power" }
  local bowLines   = makeBowLines("Bow A", 30, 50, 2.0, "+15 Spell Power")
  local thrownA    = { "Thrown A", "Ranged  Thrown", "15 - 25 Damage", "Speed 1.50", "(13.3 damage per second)" }
  local thrownB    = { "Thrown B", "Ranged  Thrown", "30 - 50 Damage", "Speed 1.50", "(26.7 damage per second)" }

  local spRogueThrown   = physSpec("ROGUE", "combat", "dungeon", 60)
  local spWarriorThrown = physSpec("WARRIOR", "fury", "dungeon", 60, "Fury")
  local spHunterThrown  = physSpec("HUNTER", "beast_mastery", "dungeon", 60, "Beast Mastery")
  local spProtThrown    = tankSpec("WARRIOR", "prot", "balanced", "dungeon", 60)
  local spProtPalThrown = tankSpec("PALADIN", "prot", "balanced", "dungeon", 60)
  local totPhysThrown   = physTotals()
  local _, _, dWandRelic   = V.compareWeapon(wand30, relicLines, true, spMageDng, true, nil, nil, totMageDng)
  local _, _, dWandBow     = V.compareWeapon(wand30, bowLines, true, spMageDng, true, nil, nil, totMageDng)
  local _, _, dWandBowEv   = V.evaluate(wand30, bowLines, spMageDng, nil, "wand", totMageDng)
  local _, _, dThrownC     = V.compareWeapon(thrownB, thrownA, true, spMageDng, true, nil, nil, totMageDng)
  local _, _, dThrownH     = V.compareWeapon(thrownB, thrownA, true, spPriestDng, true, nil, nil, totPriestDng)
  local _, _, dThrownTank  = V.compareWeapon(thrownB, thrownA, true, spProtThrown, true, nil, nil, tankTotals())
  local _, _, dThrownPal   = V.compareWeapon(thrownB, thrownA, true, spProtPalThrown, true, nil, nil, tankTotals())
  local _, _, dThrownHunt  = V.compareWeapon(thrownB, thrownA, true, spHunterThrown, true, nil, nil, totPhysThrown)
  local _, _, dThrownBowR  = V.compareWeapon(thrownB, bowLines, true, spRogueThrown, true, nil, nil, totPhysThrown)
  local _, _, dThrownBowW  = V.compareWeapon(thrownB, bowLines, true, spWarriorThrown, true, nil, nil, totPhysThrown)
  local _, _, dThrownR     = V.compareWeapon(thrownB, thrownA, true, spRogueThrown, true, nil, nil, totPhysThrown)
  local _, _, dThrownW     = V.compareWeapon(thrownB, thrownA, true, spWarriorThrown, true, nil, nil, totPhysThrown)

  check(not (type(dWandRelic) == "table" and type(dWandRelic.casterAuthority) == "table"),
    "4e. Wand vs Relic stays off casterAuthority")
  check(not (type(dWandBow) == "table" and type(dWandBow.casterAuthority) == "table")
      and not (type(dWandBowEv) == "table" and type(dWandBowEv.casterAuthority) == "table"),
    "4e. Wand vs Bow stays off casterAuthority (compareWeapon & evaluate)")
  check(not (type(dThrownC) == "table" and type(dThrownC.casterAuthority) == "table")
      and not (type(dThrownH) == "table" and type(dThrownH.healerAuthority) == "table")
      and not (type(dThrownPal) == "table" and type(dThrownPal.tankAuthority) == "table")
      and not (type(dThrownHunt) == "table" and type(dThrownHunt.physicalAuthority) == "table"),
    "4e. Thrown weapon stays off Caster/Healer/Prot-Paladin and Hunter physicalAuthority")
  -- Phase 4: Prot Warrior thrown-vs-thrown now routes to tankAuthority as a stat stick.
  check(type(dThrownTank) == "table" and type(dThrownTank.tankAuthority) == "table",
    "4e. Prot Warrior Thrown vs Thrown is judged by tankAuthority (Phase 4)")
  check(not (type(dThrownBowR) == "table" and type(dThrownBowR.physicalAuthority) == "table")
      and not (type(dThrownBowW) == "table" and type(dThrownBowW.physicalAuthority) == "table"),
    "4e. Thrown vs Bow stays off Rogue/Warrior physicalAuthority")
  check(type(dThrownR) == "table" and type(dThrownR.physicalAuthority) == "table"
      and type(dThrownW) == "table" and type(dThrownW.physicalAuthority) == "table",
    "4e. Rogue/Warrior Thrown vs Thrown is judged by physicalAuthority")

  -- WeaponDps, WeaponSkill & Frobnitz on wand slots stay refused (moves_unpriced)
  for _, badWord in ipairs({ "WeaponDps", "WeaponSkill", "Frobnitz" }) do
    local cTok, _, cDet, cFb = CAuth.decide(
      { WandDps = 30, [badWord] = 5 },
      { WandDps = 20 },
      spMageDng, totMageDng, "wand"
    )
    check(cTok == nil and cDet == nil and type(cFb) == "table" and cFb.cause == "moves_unpriced",
      "4e. CasterAuthority wand refuses " .. badWord .. " (cause=" .. tostring(cFb and cFb.cause) .. ")")

    local hTok, _, hDet, hFb = HAuth.decide(
      { WandDps = 30, [badWord] = 5 },
      { WandDps = 20 },
      spPriestDng, totPriestDng, "wand"
    )
    check(hTok == nil and hDet == nil and type(hFb) == "table" and hFb.cause == "moves_unpriced",
      "4e. HealerAuthority wand refuses " .. badWord .. " (cause=" .. tostring(hFb and hFb.cause) .. ")")
  end

  -- Procs/on-hit & unknown words stay refused/off-authority in compareWeapon
  local procWand = makeWandLines("Proc Wand", 36, 54, 1.5, "Chance on hit: Deals 45 shadow damage.")
  local unkWand  = makeWandLines("Mystery Wand", 36, 54, 1.5, "+10 Frobnitz")
  local procOH   = make1HLines("Proc OH", "Off Hand", 81, 99, 1.8, "Chance on hit: Deals 45 shadow damage.")
  local unkOH    = make1HLines("Mystery OH", "Off Hand", 81, 99, 1.8, "+10 Frobnitz")

  local _, _, dProcWandC = V.compareWeapon(procWand, wand20, true, spMageDng, true, nil, nil, totMageDng)
  local _, _, dProcWandH = V.compareWeapon(procWand, wand20, true, spPriestDng, true, nil, nil, totPriestDng)
  local _, _, dUnkWandC  = V.compareWeapon(unkWand, wand20, true, spMageDng, true, nil, nil, totMageDng)
  local _, _, dUnkWandH  = V.compareWeapon(unkWand, wand20, true, spPriestDng, true, nil, nil, totPriestDng)
  local spFuryRef = physSpec("WARRIOR", "fury", "dungeon", 60, "Fury")
  local totFuryRef = physTotals({ attackPower = 900, weaponDps = 50, weaponSpeed = 2.4, ohWeaponDps = 40, ohWeaponSpeed = 1.8 })
  local ohBase = make1HLines("Plain OH", "Off Hand", 63, 81, 1.8)
  local _, _, dProcOH = V.compareWeapon(procOH, ohBase, true, spFuryRef, true, nil, { offHand = true }, totFuryRef)
  local _, _, dUnkOH  = V.compareWeapon(unkOH,  ohBase, true, spFuryRef, true, nil, { offHand = true }, totFuryRef)

  check(not (type(dProcWandC) == "table" and type(dProcWandC.casterAuthority) == "table")
      and not (type(dProcWandH) == "table" and type(dProcWandH.healerAuthority) == "table")
      and not (type(dProcOH) == "table" and type(dProcOH.physicalAuthority) == "table"),
    "4e. On-hit proc weapon stays off Caster/Healer wand & Physical OH authorities")
  check(not (type(dUnkWandC) == "table" and type(dUnkWandC.casterAuthority) == "table")
      and not (type(dUnkWandH) == "table" and type(dUnkWandH.healerAuthority) == "table")
      and not (type(dUnkOH) == "table" and type(dUnkOH.physicalAuthority) == "table"),
    "4e. Unknown stat word (+10 Frobnitz) stays off Caster/Healer wand & Physical OH authorities")
end

if failed > 0 then
  io.stderr:write(string.format("touchstone_a7d_phase2_weapons_spec: %d of %d failed\n", failed, checks))
  os.exit(1)
end
print(string.format("touchstone_a7d_phase2_weapons_spec: %d check(s), 0 failed — ok", checks))
