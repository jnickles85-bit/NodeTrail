-- touchstone_a7d_phase3_relics_thrown_spec.lua — A7(d) Phase 3:
-- Relics (Tank, Healer, Caster, Physical) and Thrown stat sticks (Physical),
-- including tooltip parsing, authority ownership & verdicts, dominance
-- composition, fail-closed fences, and BestSet slot-18 unlocking/isolation.
--
-- Run from the worktree root:
--   lua5.1 tests/touchstone_a7d_phase3_relics_thrown_spec.lua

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
  "Phase 3 models and authorities loaded")

local UNM_FLAG = { unmeasured = true }
local THROWN_MODE = { unmeasured = UNM_FLAG.unmeasured, thrownStatStick = true }
local HUNTER_MODELED_MODE = { unmeasured = UNM_FLAG.unmeasured, modeledWeapon = true }

-- ── Spec, Totals & Tooltip Line Builders ───────────────────────────────────

local function tankSpec(class, wk, posture, ctx, lv)
  local tree = (class == "DRUID") and "Feral Combat" or "Protection"
  return {
    class = class, weightsKey = wk or "prot", context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "TANK", profileSource = "talents", talentTree = tree,
    tankPosture = posture or "balanced",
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

local function casterSpec(class, wk, ctx, lv, tree)
  return {
    class = class, weightsKey = wk, context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "DAMAGER", profileSource = "talents",
    talentTree = tree or wk,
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
  }
end

local function casterTotals(sp, crit, hit, haste, lv)
  local lvl = lv or 60
  return {
    level = lvl,
    caster = {
      spellPower = sp or 250,
      crit = crit or 10,
      hit = hit or 3,
      haste = haste or 0,
      level = lvl,
    },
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

local function makeThrownLines(name, typeLine, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    typeLine,
    string.format("%d - %d Damage", minD, maxD),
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

local function makeGunLines(name, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    "Ranged  Gun",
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

local function make1HLines(name, slotLabel, subType, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local out = {
    name,
    slotLabel .. "  " .. (subType or "Sword"),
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
    "Two-Hand  Staff",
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

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. REAL TOOLTIP PARSER VERIFICATION (Trap #2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 1a. All three WoW Thrown tooltip shapes
  local thrownShapes = {
    "Thrown",
    "Thrown  Thrown",
    "Ranged  Thrown",
  }
  for _, shape in ipairs(thrownShapes) do
    local lines = {
      "Fine Throwing Knives",
      shape,
      "18 - 34 Damage",
      "Speed 1.80",
      "(14.4 damage per second)",
      "+5 Agility",
      "+3 Stamina",
    }
    local wSlot, wFam = V.weaponType(lines)
    eq(wSlot, "ranged", "1a. weaponType slot for '" .. shape .. "'")
    eq(wFam, "thrown", "1a. weaponType family for '" .. shape .. "'")

    local wn = V.weaponNumbers(lines)
    check(type(wn) == "table" and near(wn.dps, 14.4, 1e-6) and near(wn.speed, 1.8, 1e-6),
      "1a. weaponNumbers extracts dps=14.4, speed=1.8 for '" .. shape .. "'")

    local wsl = V.weaponStatLines(lines)
    local stClean, supClean = V.statTable(wsl, "candidate")
    check(supClean == nil and type(stClean) == "table"
        and stClean.Agility == 5 and stClean.Stamina == 3
        and stClean.WeaponDps == nil and stClean.WeaponSpeed == nil,
      "1a. statTable(weaponStatLines) extracts { Agility = 5, Stamina = 3 } with sup=nil for '" .. shape .. "'")

    -- Raw lines without weaponStatLines strip emit WeaponDps (pinning emitted word!)
    local stRaw = V.statTable(lines, "candidate")
    check(type(stRaw) == "table"
        and near(stRaw.WeaponDps, 14.4, 1e-6)
        and near(stRaw.WeaponSpeed, 1.8, 1e-6)
        and stRaw.Agility == 5 and stRaw.Stamina == 3,
      "1a. raw statTable emits WeaponDps=14.4 for '" .. shape .. "'")
  end

  -- 1b. Real Relic tooltips (plain stats vs equip-effect)
  local plainRelics = {
    { label = "Relic  Libram",   lines = { "Libram of Fortitude", "Relic  Libram", "+8 Stamina", "+4 Defense" }, want = { Stamina = 8, Defense = 4 } },
    { label = "Relic  Idol",     lines = { "Idol of Ferocity", "Relic  Idol", "+10 Agility", "+6 Stamina" }, want = { Agility = 10, Stamina = 6 } },
    { label = "Relic  Totem",    lines = { "Totem of Wrath", "Relic  Totem", "+15 Spell Power" }, want = { SpellPower = 15 } },
    { label = "Relic + Idol",    lines = { "Idol of the Moon", "Relic", "Idol", "+12 Intellect" }, want = { Intellect = 12 } },
  }
  for _, case in ipairs(plainRelics) do
    local st, sup = V.statTable(case.lines, "candidate")
    check(sup == nil and type(st) == "table",
      "1b. plain relic '" .. case.label .. "' parses cleanly with sup=nil (got sup=" .. tostring(sup) .. ")")
    for k, v in pairs(case.want) do
      eq(st and st[k], v, "1b. plain relic '" .. case.label .. "' extracts " .. k .. "=" .. tostring(v))
    end
  end

  -- Equip-effect relic (alone and alongside plain stats) sets sup ~= nil
  local effAlone = {
    "Libram of Fervor",
    "Relic  Libram",
    "Equip: Increases the melee attack power bonus of your Seal of the Crusader by 48.",
  }
  local effWithStat = {
    "Libram of Fervor",
    "Relic  Libram",
    "+6 Strength",
    "Equip: Increases the melee attack power bonus of your Seal of the Crusader by 48.",
  }
  local _, supAlone = V.statTable(effAlone, "candidate")
  local _, supWith  = V.statTable(effWithStat, "candidate")
  check(supAlone ~= nil, "1b. equip-effect relic alone sets sup ~= nil (got " .. tostring(supAlone) .. ")")
  check(supWith ~= nil, "1b. equip-effect relic + plain stat sets sup ~= nil (got " .. tostring(supWith) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. RELICS — AUTHORITIES & PAIR VERDICTS (Verdict.evaluate)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 2a. Ownership matrix for "relic" across all 4 authorities
  -- TA.owns
  for _, case in ipairs({
    { spec = tankSpec("PALADIN", "prot"),                 want = true,  label = "PALADIN prot" },
    { spec = tankSpec("PALADIN", "prot_defensive"),       want = true,  label = "PALADIN prot_defensive" },
    { spec = tankSpec("PALADIN", "prot_offensive"),       want = true,  label = "PALADIN prot_offensive" },
    { spec = tankSpec("DRUID",   "feral_bear"),           want = true,  label = "DRUID feral_bear" },
    { spec = tankSpec("DRUID",   "feral_bear_offensive"), want = true,  label = "DRUID feral_bear_offensive" },
    { spec = tankSpec("WARRIOR", "prot"),                 want = false, label = "WARRIOR prot" },
    { spec = tankSpec("WARRIOR", "prot_defensive"),       want = false, label = "WARRIOR prot_defensive" },
    { spec = tankSpec("WARRIOR", "prot_offensive"),       want = false, label = "WARRIOR prot_offensive" },
  }) do
    eq(TA.owns(case.spec, "relic"), case.want, "2a. TA.owns(" .. case.label .. ", 'relic')")
  end

  -- HA.owns
  for _, case in ipairs({
    { spec = healerSpec("PALADIN", "holy",  "dungeon", 60, "Holy"),        want = true,  label = "PALADIN holy" },
    { spec = healerSpec("DRUID",   "resto", "dungeon", 60, "Restoration"), want = true,  label = "DRUID resto" },
    { spec = healerSpec("SHAMAN",  "resto", "dungeon", 60, "Restoration"), want = true,  label = "SHAMAN resto" },
    { spec = healerSpec("PRIEST",  "holy",  "dungeon", 60, "Holy"),        want = false, label = "PRIEST holy" },
    { spec = healerSpec("PRIEST",  "disc",  "dungeon", 60, "Discipline"),  want = false, label = "PRIEST disc" },
  }) do
    eq(HAuth.owns(case.spec, "relic"), case.want, "2a. HA.owns(" .. case.label .. ", 'relic')")
  end

  -- CA.owns
  for _, case in ipairs({
    { spec = casterSpec("DRUID",   "balance",     "dungeon", 60, "Balance"),     want = true,  label = "DRUID balance" },
    { spec = casterSpec("SHAMAN",  "elemental",   "dungeon", 60, "Elemental"),   want = true,  label = "SHAMAN elemental" },
    { spec = casterSpec("MAGE",    "fire",        "dungeon", 60, "Fire"),        want = false, label = "MAGE fire" },
    { spec = casterSpec("MAGE",    "frost",       "dungeon", 60, "Frost"),       want = false, label = "MAGE frost" },
    { spec = casterSpec("MAGE",    "arcane",      "dungeon", 60, "Arcane"),      want = false, label = "MAGE arcane" },
    { spec = casterSpec("WARLOCK", "affliction",  "dungeon", 60, "Affliction"),  want = false, label = "WARLOCK affliction" },
    { spec = casterSpec("WARLOCK", "demonology",  "dungeon", 60, "Demonology"),  want = false, label = "WARLOCK demonology" },
    { spec = casterSpec("WARLOCK", "destruction", "dungeon", 60, "Destruction"), want = false, label = "WARLOCK destruction" },
    { spec = casterSpec("PRIEST",  "shadow",      "dungeon", 60, "Shadow"),      want = false, label = "PRIEST shadow" },
  }) do
    eq(CAuth.owns(case.spec, "relic"), case.want, "2a. CA.owns(" .. case.label .. ", 'relic')")
  end

  -- PA.owns
  for _, case in ipairs({
    { spec = physSpec("PALADIN", "ret",           "dungeon", 60, "Retribution"),   want = true,  label = "PALADIN ret" },
    { spec = physSpec("DRUID",   "feral_cat",     "dungeon", 60, "Feral Combat"),  want = true,  label = "DRUID feral_cat" },
    { spec = physSpec("SHAMAN",  "enhancement",   "dungeon", 60, "Enhancement"),   want = true,  label = "SHAMAN enhancement" },
    { spec = physSpec("WARRIOR", "arms",          "dungeon", 60, "Arms"),          want = false, label = "WARRIOR arms" },
    { spec = physSpec("WARRIOR", "fury",          "dungeon", 60, "Fury"),          want = false, label = "WARRIOR fury" },
    { spec = physSpec("ROGUE",   "combat",        "dungeon", 60, "Combat"),        want = false, label = "ROGUE combat" },
    { spec = physSpec("HUNTER",  "marksmanship",  "dungeon", 60, "Marksmanship"),  want = false, label = "HUNTER marksmanship" },
  }) do
    eq(PA.owns(case.spec, "relic"), case.want, "2a. PA.owns(" .. case.label .. ", 'relic')")
  end

  -- 2b. End-to-end Verdict.evaluate (both slotWord = "relic" AND slotWord = "ranged")
  local totTank = tankTotals(60, 2.0)
  local totHeal = healerTotals(350, 8, 35, 5200)
  local totCast = casterTotals(300, 10, 3, 0, 60)
  local totPhys = physTotals({ attackPower = 900, weaponDps = 45, weaponSpeed = 2.6 })

  for _, slotWord in ipairs({ "relic", "ranged" }) do
    -- Prot Paladin Libram (survival+defense upgrade) + posture check
    local libCand = { "Libram B", "Relic  Libram", "+12 Stamina", "+6 Defense" }
    local libEq   = { "Libram A", "Relic  Libram", "+4 Stamina" }
    local spProtBal = tankSpec("PALADIN", "prot", "balanced")
    local vPB, rPB, dPB = V.evaluate(libCand, libEq, spProtBal, nil, slotWord, totTank)
    check(vPB == "UPGRADE" and type(dPB) == "table" and type(dPB.tankAuthority) == "table"
        and dPB.tankAuthority.posture == "balanced" and dPB.tankAuthority.upgrade == true,
      "2b. Prot Paladin Libram (" .. slotWord .. ", balanced) -> UPGRADE via tankAuthority: " .. fmt(vPB, rPB))

    -- Threat-first vs balanced posture respected on Libram (Intellect moves Threat only, 0 Survival)
    local libThreatCand = { "Libram Threat", "Relic  Libram", "+25 Intellect", "+4 Stamina" }
    local libThreatEq   = { "Libram Base",   "Relic  Libram", "+4 Stamina" }
    local spProtThreat  = tankSpec("PALADIN", "prot", "threat-first")
    local vPTBal, _, dPTBal = V.evaluate(libThreatCand, libThreatEq, spProtBal, nil, slotWord, totTank)
    local vPTThr, _, dPTThr = V.evaluate(libThreatCand, libThreatEq, spProtThreat, nil, slotWord, totTank)
    check(vPTBal == "NOT_UPGRADE" and dPTBal and dPTBal.tankAuthority and dPTBal.tankAuthority.posture == "balanced",
      "2b. Prot Paladin threat-only Libram (" .. slotWord .. ") under balanced -> NOT_UPGRADE")
    check(vPTThr == "UPGRADE" and dPTThr and dPTThr.tankAuthority and dPTThr.tankAuthority.posture == "threat-first",
      "2b. Prot Paladin threat-only Libram (" .. slotWord .. ") under threat-first -> UPGRADE")

    -- Feral Bear Idol
    local idolBearCand = { "Bear Idol B", "Relic  Idol", "+14 Stamina", "+10 Agility" }
    local idolBearEq   = { "Bear Idol A", "Relic  Idol", "+6 Stamina" }
    local vFB, rFB, dFB = V.evaluate(idolBearCand, idolBearEq, tankSpec("DRUID", "feral_bear", "balanced"), nil, slotWord, totTank)
    check(vFB == "UPGRADE" and type(dFB) == "table" and type(dFB.tankAuthority) == "table",
      "2b. Feral Bear Idol (" .. slotWord .. ") -> UPGRADE via tankAuthority: " .. fmt(vFB, rFB))

    -- Holy Paladin Libram
    local healLibCand = { "Holy Libram B", "Relic  Libram", "+22 Healing", "+6 Intellect" }
    local healLibEq   = { "Holy Libram A", "Relic  Libram", "+8 Healing" }
    local vHP, rHP, dHP = V.evaluate(healLibCand, healLibEq, healerSpec("PALADIN", "holy"), nil, slotWord, totHeal)
    check(vHP == "UPGRADE" and type(dHP) == "table" and type(dHP.healerAuthority) == "table",
      "2b. Holy Paladin Libram (" .. slotWord .. ") -> UPGRADE via healerAuthority: " .. fmt(vHP, rHP))

    -- Balance Druid Idol & Elemental Shaman Totem
    local balIdolCand = { "Moon Idol B", "Relic  Idol", "+20 Spell Power" }
    local balIdolEq   = { "Moon Idol A", "Relic  Idol", "+8 Spell Power" }
    local vBD, rBD, dBD = V.evaluate(balIdolCand, balIdolEq, casterSpec("DRUID", "balance", "dungeon", 60, "Balance"), nil, slotWord, totCast)
    check(vBD == "UPGRADE" and type(dBD) == "table" and type(dBD.casterAuthority) == "table",
      "2b. Balance Druid Idol (" .. slotWord .. ") -> UPGRADE via casterAuthority: " .. fmt(vBD, rBD))

    local eleTotCand = { "Ele Totem B", "Relic  Totem", "+20 Spell Power" }
    local eleTotEq   = { "Ele Totem A", "Relic  Totem", "+8 Spell Power" }
    local vES, rES, dES = V.evaluate(eleTotCand, eleTotEq, casterSpec("SHAMAN", "elemental", "dungeon", 60, "Elemental"), nil, slotWord, totCast)
    check(vES == "UPGRADE" and type(dES) == "table" and type(dES.casterAuthority) == "table",
      "2b. Elemental Shaman Totem (" .. slotWord .. ") -> UPGRADE via casterAuthority: " .. fmt(vES, rES))

    -- Ret Paladin Libram, Feral Cat Idol, Enhancement Shaman Totem
    local retLibCand = { "Ret Libram B", "Relic  Libram", "+14 Strength" }
    local retLibEq   = { "Ret Libram A", "Relic  Libram", "+4 Strength" }
    local vRP, rRP, dRP = V.evaluate(retLibCand, retLibEq, physSpec("PALADIN", "ret", "dungeon", 60, "Retribution"), nil, slotWord, totPhys)
    check(vRP == "UPGRADE" and type(dRP) == "table" and type(dRP.physicalAuthority) == "table",
      "2b. Ret Paladin Libram (" .. slotWord .. ") -> UPGRADE via physicalAuthority: " .. fmt(vRP, rRP))

    local catIdolCand = { "Cat Idol B", "Relic  Idol", "+14 Agility" }
    local catIdolEq   = { "Cat Idol A", "Relic  Idol", "+4 Agility" }
    local vFC, rFC, dFC = V.evaluate(catIdolCand, catIdolEq, physSpec("DRUID", "feral_cat", "dungeon", 60, "Feral Combat"), nil, slotWord, totPhys)
    check(vFC == "UPGRADE" and type(dFC) == "table" and type(dFC.physicalAuthority) == "table",
      "2b. Feral Cat Idol (" .. slotWord .. ") -> UPGRADE via physicalAuthority: " .. fmt(vFC, rFC))

    local enhTotCand = { "Enh Totem B", "Relic  Totem", "+14 Strength" }
    local enhTotEq   = { "Enh Totem A", "Relic  Totem", "+4 Strength" }
    local vEN, rEN, dEN = V.evaluate(enhTotCand, enhTotEq, physSpec("SHAMAN", "enhancement", "dungeon", 60, "Enhancement"), nil, slotWord, totPhys)
    check(vEN == "UPGRADE" and type(dEN) == "table" and type(dEN.physicalAuthority) == "table",
      "2b. Enhancement Shaman Totem (" .. slotWord .. ") -> UPGRADE via physicalAuthority: " .. fmt(vEN, rEN))
  end

  -- 2c. Fences preserved on Relics
  local libPlainBase = { "Libram Base", "Relic  Libram", "+4 Strength" }
  local libEffPure   = { "Libram Effect", "Relic  Libram", "Equip: Increases the melee attack power bonus of your Seal of the Crusader by 48." }
  local libEffMixed  = { "Libram Mixed", "Relic  Libram", "+20 Strength", "Equip: Increases the melee attack power bonus of your Seal of the Crusader by 48." }
  local wandRef      = makeWandLines("Wand Ref", 24, 36, 1.5, "+10 Spell Power")
  local idolPlain    = { "Idol Plain", "Relic  Idol", "+14 Strength" }

  for _, slotWord in ipairs({ "relic", "ranged" }) do
    local vEff1, _, dEff1 = V.evaluate(libEffPure, libPlainBase, physSpec("PALADIN", "ret"), nil, slotWord, totPhys)
    local vEff2, _, dEff2 = V.evaluate(libEffMixed, libPlainBase, physSpec("PALADIN", "ret"), nil, slotWord, totPhys)
    local vEffT, _, dEffT = V.evaluate(libEffMixed, { "Libram Base", "Relic  Libram", "+4 Stamina" }, tankSpec("PALADIN", "prot"), nil, slotWord, totTank)
    check(vEff1 == "UNKNOWN" and (dEff1 == nil or dEff1.physicalAuthority == nil),
      "2c. Pure equip-effect relic (" .. slotWord .. ") stays UNKNOWN / refused")
    check(vEff2 == "UNKNOWN" and (dEff2 == nil or dEff2.physicalAuthority == nil),
      "2c. Mixed plain-stats + equip-effect relic (" .. slotWord .. ") stays UNKNOWN / refused")
    check(vEffT == "UNKNOWN" and (dEffT == nil or dEffT.tankAuthority == nil),
      "2c. Tank equip-effect relic (" .. slotWord .. ") stays UNKNOWN / refused")

    -- Relic vs Wand stays off-authority
    local _, _, dRW_H = V.evaluate({ "Holy Libram", "Relic  Libram", "+22 Healing" }, wandRef, healerSpec("PALADIN", "holy"), nil, slotWord, totHeal)
    local _, _, dRW_C = V.evaluate({ "Moon Idol", "Relic  Idol", "+20 Spell Power" }, wandRef, casterSpec("DRUID", "balance", "dungeon", 60, "Balance"), nil, slotWord, totCast)
    local _, _, dRW_T = V.evaluate({ "Tank Libram", "Relic  Libram", "+12 Stamina" }, wandRef, tankSpec("PALADIN", "prot"), nil, slotWord, totTank)
    local _, _, dRW_P = V.evaluate({ "Ret Libram", "Relic  Libram", "+14 Strength" }, wandRef, physSpec("PALADIN", "ret"), nil, slotWord, totPhys)
    check((dRW_H == nil or dRW_H.healerAuthority == nil)
        and (dRW_C == nil or dRW_C.casterAuthority == nil)
        and (dRW_T == nil or dRW_T.tankAuthority == nil)
        and (dRW_P == nil or dRW_P.physicalAuthority == nil),
      "2c. Relic vs Wand (" .. slotWord .. ") stays off-authority across all 4 authorities")

    -- Mismatched relic subtypes stay off-authority
    local _, _, dSubMismatch = V.evaluate(idolPlain, libPlainBase, physSpec("PALADIN", "ret"), nil, slotWord, totPhys)
    local _, _, dSubMisTank  = V.evaluate(idolPlain, { "Libram Base", "Relic  Libram", "+4 Stamina" }, tankSpec("PALADIN", "prot"), nil, slotWord, totTank)
    check((dSubMismatch == nil or dSubMismatch.physicalAuthority == nil)
        and (dSubMisTank == nil or dSubMisTank.tankAuthority == nil),
      "2c. Mismatched relic subtypes Libram vs Idol (" .. slotWord .. ") stay off-authority")
  end

  -- Relic carrying WeaponDps, WeaponSkill, WandDps, or Frobnitz stays refused / off-authority
  local relicRefCases = {
    { auth = "tank",     fn = TA.decide,    spec = tankSpec("PALADIN", "prot"),                           tot = totTank, base = { Stamina = 4 },  words = { "WeaponDps", "WeaponSkill", "Frobnitz" } },
    { auth = "healer",   fn = HAuth.decide, spec = healerSpec("PALADIN", "holy"),                        tot = totHeal, base = { Healing = 10 }, words = { "WeaponDps", "WeaponSkill", "WandDps", "Frobnitz" } },
    { auth = "caster",   fn = CAuth.decide, spec = casterSpec("DRUID", "balance", "dungeon", 60, "Balance"), tot = totCast, base = { SpellPower = 10 }, words = { "WeaponDps", "WeaponSkill", "WandDps", "Frobnitz" } },
    { auth = "physical", fn = PA.decide,    spec = physSpec("PALADIN", "ret"),                           tot = totPhys, base = { Strength = 4 }, words = { "WeaponDps", "WandDps", "Frobnitz" } },
  }
  for _, rc in ipairs(relicRefCases) do
    for _, badWord in ipairs(rc.words) do
      local cand = {}
      for k, v in pairs(rc.base) do cand[k] = v + 5 end
      cand[badWord] = 5
      local tok, _, det, fb = rc.fn(cand, rc.base, rc.spec, rc.tot, "relic")
      check(tok == nil and det == nil and type(fb) == "table" and fb.cause == "moves_unpriced",
        "2c. " .. rc.auth .. " relic refuses " .. badWord .. " (cause=" .. tostring(fb and fb.cause) .. ")")
    end
  end

  -- Also via Verdict.evaluate for unknown word, WeaponSkill, WandDps & WeaponDps on a relic
  local unkRelicLines = { "Bad Relic", "Relic  Libram", "+10 Frobnitz" }
  local vUnkRel, _, dUnkRel = V.evaluate(unkRelicLines, libPlainBase, physSpec("PALADIN", "ret"), nil, "relic", totPhys)
  check(vUnkRel == "UNKNOWN" and (dUnkRel == nil or dUnkRel.physicalAuthority == nil),
    "2c. Relic with +10 Frobnitz stays UNKNOWN via Verdict.evaluate")

  local skRelicLines = { "Skill Relic", "Relic  Libram", "+5 Swords" }
  local vSkRel, _, dSkRel = V.evaluate(skRelicLines, libPlainBase, physSpec("PALADIN", "ret"), nil, "relic", totPhys)
  check(type(dSkRel) == "table" and type(dSkRel.physicalAuthority) == "table"
      and type(dSkRel.physicalAuthority.ignored) == "table"
      and dSkRel.physicalAuthority.ignored[1] == "WeaponSkill",
    "2c. Relic with +5 Swords (WeaponSkill) is answered by physicalAuthority with WeaponSkill named unmeasured (C1-12, v=" .. tostring(vSkRel) .. ")")

  local dpsRelicLines = { "DPS Relic", "Relic  Libram", "+10 Strength", "(15.0 damage per second)" }
  local _, _, dDpsRel = V.evaluate(dpsRelicLines, libPlainBase, physSpec("PALADIN", "ret"), nil, "relic", totPhys)
  check(dDpsRel == nil or dDpsRel.physicalAuthority == nil,
    "2c. Relic carrying WeaponDps line stays off-authority via Verdict.evaluate")

  local vWandDpsTank, _, dWandDpsTank = V.evaluate(
    { "WandDps Relic", "Relic  Libram", "+10 Stamina", "10 - 20 Arcane Damage", "Speed 1.50", "(10.0 damage per second)" },
    { "Libram Base", "Relic  Libram", "+4 Stamina" },
    tankSpec("PALADIN", "prot"), nil, "relic", totTank
  )
  check(vWandDpsTank == "UNKNOWN" and (dWandDpsTank == nil or dWandDpsTank.tankAuthority == nil),
    "2c. Tank Relic carrying wand damage/DPS lines stays UNKNOWN and off tankAuthority via Verdict.evaluate")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. THROWN — STAT-STICK JUDGING (Physical, PhysicalAuthority, Verdict)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 3a. Ownership matrix for "thrown"
  for _, case in ipairs({
    { spec = physSpec("WARRIOR", "arms"),          want = true,  label = "WARRIOR arms" },
    { spec = physSpec("WARRIOR", "fury"),          want = true,  label = "WARRIOR fury" },
    { spec = physSpec("ROGUE",   "assassination"), want = true,  label = "ROGUE assassination" },
    { spec = physSpec("ROGUE",   "combat"),        want = true,  label = "ROGUE combat" },
    { spec = physSpec("ROGUE",   "subtlety"),      want = true,  label = "ROGUE subtlety" },
    { spec = physSpec("HUNTER",  "beast_mastery"), want = false, label = "HUNTER beast_mastery" },
    { spec = physSpec("HUNTER",  "marksmanship"),  want = false, label = "HUNTER marksmanship" },
    { spec = physSpec("HUNTER",  "survival"),      want = true,  label = "HUNTER survival" },
    { spec = physSpec("PALADIN", "ret"),           want = false, label = "PALADIN ret" },
    { spec = physSpec("DRUID",   "feral_cat"),     want = false, label = "DRUID feral_cat" },
    { spec = physSpec("SHAMAN",  "enhancement"),   want = false, label = "SHAMAN enhancement" },
  }) do
    eq(PA.owns(case.spec, "thrown"), case.want, "3a. PA.owns(" .. case.label .. ", 'thrown')")
  end

  -- Phase 4: Prot Warrior now owns thrown (and bow/gun/crossbow) as Tank-authority stat sticks.
  eq(TA.owns(tankSpec("WARRIOR", "prot"), "thrown"), true, "3a. TA.owns(WARRIOR prot, 'thrown') == true (Phase 4)")
  eq(TA.owns(tankSpec("PALADIN", "prot"), "thrown"), false, "3a. TA.owns(PALADIN prot, 'thrown') == false")
  eq(TA.owns(tankSpec("DRUID", "feral_bear"), "thrown"), false, "3a. TA.owns(DRUID bear, 'thrown') == false")
  eq(HAuth.owns(healerSpec("PRIEST", "holy"), "thrown"), false, "3a. HA.owns(PRIEST holy, 'thrown') == false")
  eq(CAuth.owns(casterSpec("MAGE", "fire"), "thrown"), false, "3a. CA.owns(MAGE fire, 'thrown') == false")

  -- 3b. ZERO != REFUSED (Trap #1)
  local spArms   = physSpec("WARRIOR", "arms", "dungeon", 60, "Arms")
  local spFury   = physSpec("WARRIOR", "fury", "dungeon", 60, "Fury")
  local spRogue  = physSpec("ROGUE",   "combat", "dungeon", 60, "Combat")
  local spHunter = physSpec("HUNTER",  "marksmanship", "dungeon", 60, "Marksmanship")
  local totPhys  = physTotals({ attackPower = 900, weaponDps = 50, weaponSpeed = 2.6 })

  for _, sp in ipairs({ spArms, spFury, spRogue }) do
    local prof = P.profileFor(sp)
    eq(P.wordClass("WeaponDps",   prof, THROWN_MODE), "zero",    "3b. " .. sp.weightsKey .. " thrown WeaponDps == zero")
    eq(P.wordClass("RangedDps",   prof, THROWN_MODE), "zero",    "3b. " .. sp.weightsKey .. " thrown RangedDps == zero")
    eq(P.wordClass("WeaponSpeed", prof, THROWN_MODE), "zero",    "3b. " .. sp.weightsKey .. " thrown WeaponSpeed == zero")
    eq(P.wordClass("WeaponSkill", prof, THROWN_MODE), "unmeasured", "3b. " .. sp.weightsKey .. " thrown WeaponSkill == unmeasured (C1-12)")
    eq(P.wordClass("WandDps",     prof, THROWN_MODE), "refused", "3b. " .. sp.weightsKey .. " thrown WandDps == refused")
    eq(P.wordClass("Frobnitz",    prof, THROWN_MODE), "refused", "3b. " .. sp.weightsKey .. " thrown Frobnitz == refused")
  end

  -- Pure DPS/speed thrown pair -> 0% NOT_UPGRADE (about even) via physicalAuthority, NOT refused!
  local tokPure, clPure, detPure, fbPure = PA.decide(
    { WeaponDps = 25, WeaponSpeed = 1.8, Agility = 5 },
    { WeaponDps = 14, WeaponSpeed = 2.0, Agility = 5 },
    spRogue, totPhys, "thrown"
  )
  check(tokPure == "NOT_UPGRADE" and fbPure == nil
      and type(detPure) == "table" and type(detPure.physicalAuthority) == "table"
      and near(detPure.physicalAuthority.margin, 0, 1e-9)
      and detPure.physicalAuthority.state == "neu",
    "3b. Pure DPS/speed thrown pair -> 0% NOT_UPGRADE (about even) via physicalAuthority, not refused: " .. tostring(clPure))

  -- Also via Verdict.compareWeapon with real tooltip lines (only DPS/speed differs)
  local pureHi = makeThrownLines("Hi DPS Thrown", "Ranged  Thrown", 40, 50, 1.8, "+5 Agility") -- 25.0 DPS
  local pureLo = makeThrownLines("Lo DPS Thrown", "Ranged  Thrown", 24, 32, 2.0, "+5 Agility") -- 14.0 DPS
  local vPureCW, rPureCW, dPureCW = V.compareWeapon(pureHi, pureLo, true, spRogue, true, nil, nil, totPhys)
  check(vPureCW == "NOT_UPGRADE" and type(dPureCW) == "table" and type(dPureCW.physicalAuthority) == "table"
      and near(dPureCW.physicalAuthority.margin, 0, 1e-9),
    "3b. Verdict.compareWeapon pure DPS/speed thrown -> 0% NOT_UPGRADE via physicalAuthority: " .. fmt(vPureCW, rPureCW))

  -- Thrown upgrade with +12 Agility and LOWER WeaponDps (10.0 vs 18.0) -> decisive UPGRADE on ALL THREE shapes!
  for _, shape in ipairs({ "Thrown", "Thrown  Thrown", "Ranged  Thrown" }) do
    local candLowDpsAgi = makeThrownLines("Agi Star",   shape, 15, 25, 2.0, "+12 Agility") -- 10.0 DPS, +12 Agi
    local eqHighDpsZero = makeThrownLines("Plain Dart", shape, 27, 45, 2.0)                -- 18.0 DPS, 0 stats
    local vTh, rTh, dTh = V.compareWeapon(candLowDpsAgi, eqHighDpsZero, true, spRogue, true, nil, nil, totPhys)
    check(vTh == "UPGRADE" and type(dTh) == "table" and type(dTh.physicalAuthority) == "table"
        and dTh.physicalAuthority.upgrade == true and dTh.physicalAuthority.margin > 0,
      "3b. compareWeapon('" .. shape .. "') +12 Agi / lower DPS (10 vs 18) -> decisive UPGRADE: " .. fmt(vTh, rTh))

    local vThW, rThW, dThW = V.compareWeapon(candLowDpsAgi, eqHighDpsZero, true, spArms, true, nil, nil, totPhys)
    check(vThW == "UPGRADE" and type(dThW) == "table" and type(dThW.physicalAuthority) == "table"
        and dThW.physicalAuthority.upgrade == true,
      "3b. compareWeapon('" .. shape .. "') for Arms Warrior -> decisive UPGRADE: " .. fmt(vThW, rThW))
  end

  -- Direct RangedDps stat move on thrown slot -> zeroed cleanly
  local tokRd, _, detRd, fbRd = PA.decide(
    { Agility = 12, RangedDps = 10 },
    { RangedDps = 20 },
    spRogue, totPhys, "thrown"
  )
  check(tokRd == "UPGRADE" and fbRd == nil and type(detRd) == "table" and detRd.physicalAuthority.upgrade == true,
    "3b. Direct RangedDps move on thrown slot is zeroed (+12 Agi, RangedDps=10 beats RangedDps=20)")

  -- Zero leakage checks:
  -- 1) Hunter keeps RangedDps and WeaponDps "priced" on slot 18 (modeledWeapon = true)
  --    and does NOT zero RangedDps under thrownStatStick = true!
  local profHunter = P.profileFor(spHunter)
  eq(P.wordClass("RangedDps", profHunter, HUNTER_MODELED_MODE), "priced",
    "3b. Hunter RangedDps stays 'priced' under modeledWeapon=true")
  eq(P.wordClass("WeaponDps", profHunter, HUNTER_MODELED_MODE), "priced",
    "3b. Hunter WeaponDps stays 'priced' under modeledWeapon=true")
  eq(P.wordClass("RangedDps", profHunter, THROWN_MODE), "refused",
    "3b. Hunter RangedDps is NOT zeroed under thrownStatStick=true")

  -- 2) Non-18 armour slot ("chest") carrying RangedDps on Warrior/Rogue STILL refuses (moves_unpriced)!
  for _, sp in ipairs({ spArms, spRogue }) do
    local tokCh, _, detCh, fbCh = PA.decide(
      { Agility = 12, RangedDps = 10 },
      { RangedDps = 20 },
      sp, totPhys, "chest"
    )
    check(tokCh == nil and detCh == nil and type(fbCh) == "table" and fbCh.cause == "moves_unpriced",
      "3b. Chest slot carrying RangedDps on " .. sp.weightsKey .. " refuses (moves_unpriced)")
  end

  -- 3c. Same-config & Phase 3 scope fence
  local thrownRef = makeThrownLines("Thrown Ref", "Ranged  Thrown", 20, 30, 1.8, "+10 Agility")
  local bowRef    = makeBowLines("Bow Ref", 30, 50, 2.0, "+5 Agility")
  local gunRef    = makeGunLines("Gun Ref", 30, 50, 2.0, "+5 Agility")
  local wandRef2  = makeWandLines("Wand Ref", 30, 50, 1.5, "+5 Intellect")
  local bowHi     = makeBowLines("Bow Hi", 40, 60, 2.0, "+15 Agility")

  for _, sp in ipairs({ spRogue, spArms }) do
    local _, _, dTB  = V.compareWeapon(thrownRef, bowRef,   true, sp, true, nil, nil, totPhys)
    local _, _, dTG  = V.compareWeapon(thrownRef, gunRef,   true, sp, true, nil, nil, totPhys)
    local _, _, dTW  = V.compareWeapon(thrownRef, wandRef2, true, sp, true, nil, nil, totPhys)
    local _, _, dBG  = V.compareWeapon(bowHi,     gunRef,   true, sp, true, nil, nil, totPhys)
    local _, _, dBB  = V.compareWeapon(bowHi,     bowRef,   true, sp, true, nil, nil, totPhys)
    local _, _, dTBe = V.evaluate(V.weaponStatLines(thrownRef), V.weaponStatLines(bowRef), sp, nil, "ranged", totPhys)
    local _, _, dBGe = V.evaluate(V.weaponStatLines(bowHi),     V.weaponStatLines(gunRef), sp, nil, "ranged", totPhys)
    local _, _, dBBe = V.evaluate(V.weaponStatLines(bowHi),     V.weaponStatLines(bowRef), sp, nil, "ranged", totPhys)

    check((dTB == nil or dTB.physicalAuthority == nil)
        and (dTG == nil or dTG.physicalAuthority == nil)
        and (dTW == nil or dTW.physicalAuthority == nil)
        and (dTBe == nil or dTBe.physicalAuthority == nil),
      "3c. Thrown vs Bow/Gun/Wand stays off physicalAuthority for " .. sp.weightsKey)
    check((dBG == nil or dBG.physicalAuthority == nil)
        and (dBGe == nil or dBGe.physicalAuthority == nil),
      "3c. Cross-family Bow vs Gun stays off physicalAuthority for " .. sp.weightsKey)
    -- Phase 4: same-config Bow vs Bow now routes to physicalAuthority as a stat stick.
    check(type(dBB) == "table" and type(dBB.physicalAuthority) == "table"
        and type(dBBe) == "table" and type(dBBe.physicalAuthority) == "table",
      "3c. Same-config Bow vs Bow routes to physicalAuthority for " .. sp.weightsKey .. " (Phase 4)")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. DOMINANCE COMPOSITION (Scope Item 4)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local totPhys = physTotals({ attackPower = 900, weaponDps = 50, weaponSpeed = 2.6 })
  local spRogue = physSpec("ROGUE",   "combat", "dungeon", 60, "Combat")
  local spArms  = physSpec("WARRIOR", "arms",   "dungeon", 60, "Arms")

  -- 4a. Thrown (Rogue & Warrior): +1 Agility with LOWER WeaponDps + LOWER RangedDps + LOWER WeaponSpeed
  --     STILL triggers strict dominance, while ANY Armor loss (-1 Armor) blocks strict dominance!
  for _, sp in ipairs({ spRogue, spArms }) do
    local tokDom, _, detDom = PA.decide(
      { Agility = 1, WeaponDps = 10, RangedDps = 10, WeaponSpeed = 1.5, Armor = 10 },
      { Agility = 0, WeaponDps = 25, RangedDps = 25, WeaponSpeed = 2.0, Armor = 10 },
      sp, totPhys, "thrown"
    )
    check(tokDom == "UPGRADE" and type(detDom) == "table" and detDom.physicalAuthority.dominance == "upgrade",
      "4a. Thrown (" .. sp.weightsKey .. ") +1 Agi with lower WeaponDps+RangedDps+WeaponSpeed -> strict dominance UPGRADE")

    local tokArmLoss, _, detArmLoss = PA.decide(
      { Agility = 1, WeaponDps = 25, RangedDps = 25, WeaponSpeed = 2.0, Armor = 9 },
      { Agility = 0, WeaponDps = 25, RangedDps = 25, WeaponSpeed = 2.0, Armor = 10 },
      sp, totPhys, "thrown"
    )
    check(tokArmLoss == "NOT_UPGRADE" and type(detArmLoss) == "table" and detArmLoss.physicalAuthority.dominance == nil,
      "4a. Thrown (" .. sp.weightsKey .. ") -1 Armor blocks strict dominance")
  end

  -- 4b. Relics (Prot Paladin, Caster Shaman):
  --     +1 Stamina (Prot Paladin) / +1 Intellect (Caster Shaman) triggers strict dominance;
  --     Prot Paladin threat-only dominance respects balanced vs threat-first posture;
  --     ANY Armor loss (-1 Armor) blocks strict dominance!
  local totTank = tankTotals(60, 2.0)
  local spProtBal = tankSpec("PALADIN", "prot", "balanced")
  local spProtThr = tankSpec("PALADIN", "prot", "threat-first")

  local tokPalSta, _, detPalSta = TA.decide(
    { Stamina = 1, Armor = 10 },
    { Stamina = 0, Armor = 10 },
    spProtBal, totTank, "relic"
  )
  check(tokPalSta == "UPGRADE" and type(detPalSta) == "table" and detPalSta.tankAuthority.dominance == "upgrade",
    "4b. Prot Paladin Relic +1 Stamina triggers strict dominance UPGRADE")

  local tokPalArm, _, detPalArm = TA.decide(
    { Stamina = 1, Armor = 9 },
    { Stamina = 0, Armor = 10 },
    spProtBal, totTank, "relic"
  )
  check(tokPalArm == "NOT_UPGRADE" and type(detPalArm) == "table" and detPalArm.tankAuthority.dominance == nil,
    "4b. Prot Paladin Relic -1 Armor blocks strict dominance")

  -- Threat-only (+1 Intellect on Prot Paladin Libram: survival margin = 0, threat margin > 0 inside band)
  local tokPalIntBal, _, detPalIntBal = TA.decide(
    { Intellect = 1, Armor = 10 },
    { Intellect = 0, Armor = 10 },
    spProtBal, totTank, "relic"
  )
  local tokPalIntThr, _, detPalIntThr = TA.decide(
    { Intellect = 1, Armor = 10 },
    { Intellect = 0, Armor = 10 },
    spProtThr, totTank, "relic"
  )
  check(tokPalIntBal == "NOT_UPGRADE" and type(detPalIntBal) == "table" and detPalIntBal.tankAuthority.dominance == nil,
    "4b. Prot Paladin Relic threat-only (+1 Int) under balanced posture does NOT dominate")
  check(tokPalIntThr == "UPGRADE" and type(detPalIntThr) == "table" and detPalIntThr.tankAuthority.dominance == "upgrade",
    "4b. Prot Paladin Relic threat-only (+1 Int) under threat-first posture triggers strict dominance")

  -- Caster Shaman Totem: +1 Intellect triggers strict dominance, -1 Armor blocks it
  local spEle = casterSpec("SHAMAN", "elemental", "dungeon", 60, "Elemental")
  local totCast = casterTotals(300, 10, 3, 0, 60)
  local tokEleDom, _, detEleDom = CAuth.decide(
    { Intellect = 1, Armor = 10 },
    { Intellect = 0, Armor = 10 },
    spEle, totCast, "relic"
  )
  check(tokEleDom == "UPGRADE" and type(detEleDom) == "table" and detEleDom.casterAuthority.dominance == "upgrade",
    "4b. Caster Shaman Totem +1 Intellect triggers strict dominance UPGRADE")

  local tokEleArm, _, detEleArm = CAuth.decide(
    { Intellect = 1, Armor = 9 },
    { Intellect = 0, Armor = 10 },
    spEle, totCast, "relic"
  )
  check(tokEleArm == "NOT_UPGRADE" and type(detEleArm) == "table" and detEleArm.casterAuthority.dominance == nil,
    "4b. Caster Shaman Totem -1 Armor blocks strict dominance")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. BEST IN BAGS (BestSet.lua — Relics & Thrown, Traps #3/#4)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local totTank = tankTotals(60, 2.0)
  local totHeal = healerTotals(350, 8, 35, 5200)
  local totCast = casterTotals(300, 10, 3, 0, 60)
  local totPhys = physTotals({ attackPower = 900, weaponDps = 50, weaponSpeed = 2.4, ohWeaponDps = 40, ohWeaponSpeed = 1.8 })

  -- Common worn weapons/armour for BiB fixtures
  local worn1HMace = {
    id = 40001, name = "Prot 1H Mace", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Prot 1H Mace", "One-Hand", "Mace", 60, 80, 2.0, "+5 Stamina"),
  }
  local wornCasterStaff = {
    id = 40002, name = "Caster Staff", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Caster Staff", 80, 120, 3.0, "+20 Spell Power"),
  }
  local wornChest = {
    id = 40003, name = "Old Chest", equipLoc = "INVTYPE_CHEST",
    lines = { "Old Chest", "Chest  Plate", "200 Armor", "+5 Stamina" },
  }
  local bagChestBetter = {
    id = 40004, name = "Better Chest", equipLoc = "INVTYPE_CHEST", bag = 0, slot = 9, canUse = true,
    lines = { "Better Chest", "Chest  Plate", "250 Armor", "+25 Stamina" },
  }

  -- 5a. Prot Paladin wearing plain Libram:
  --     unlocks slot 18, picks better plain Libram, ignores equip-effect Libram,
  --     ignores Druid Idol, Shaman Totem, and Wand in bags!
  local wornLib = {
    id = 40101, name = "Worn Libram", equipLoc = "INVTYPE_RELIC",
    lines = { "Worn Libram", "Relic  Libram", "+4 Stamina" },
  }
  local bagLibGood = {
    id = 40102, name = "Good Libram", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
    lines = { "Good Libram", "Relic  Libram", "+15 Stamina", "+8 Defense" },
  }
  local bagLibEffect = {
    id = 40103, name = "Effect Libram", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 2, canUse = true,
    lines = { "Effect Libram", "Relic  Libram", "+40 Stamina", "Equip: Increases the melee attack power bonus of your Seal of the Crusader by 48." },
  }
  local bagIdolHuge = {
    id = 40104, name = "Huge Idol", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 3, canUse = true,
    lines = { "Huge Idol", "Relic  Idol", "+50 Stamina", "+30 Defense" },
  }
  local bagTotemHuge = {
    id = 40105, name = "Huge Totem", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 4, canUse = true,
    lines = { "Huge Totem", "Relic  Totem", "+50 Stamina", "+30 Defense" },
  }
  local bagWand = {
    id = 40106, name = "Ignore Wand", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 5, canUse = true,
    lines = makeWandLines("Ignore Wand", 36, 54, 1.5, "+50 Stamina"),
  }

  local resProtLib = BS.FindBestSet({
    spec = tankSpec("PALADIN", "prot", "balanced"), totals = totTank,
    wornBySlot = { [16] = worn1HMace, [18] = wornLib },
    bagItems = { bagLibGood, bagLibEffect, bagIdolHuge, bagTotemHuge, bagWand },
  })
  local swProt18 = findSwap(resProtLib, 18)
  check(resProtLib.lockedSlots[18] == nil and resProtLib.status == "proposal"
      and swProt18 ~= nil and swProt18.id == 40102,
    "5a. BestSet Prot Paladin unlocks slot 18 and picks plain Libram (40102), ignoring effect/Idol/Totem/Wand")

  -- 5b. Holy Paladin, Balance Druid, Elemental Shaman, Ret Paladin, Feral Cat
  local resHolyLib = BS.FindBestSet({
    spec = healerSpec("PALADIN", "holy"), totals = totHeal,
    wornBySlot = { [16] = wornCasterStaff, [18] = { id = 40110, name = "Old Holy Lib", equipLoc = "INVTYPE_RELIC", lines = { "Old Holy Lib", "Relic  Libram", "+6 Healing" } } },
    bagItems = {
      { id = 40111, name = "Good Holy Lib", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "Good Holy Lib", "Relic  Libram", "+30 Healing", "+8 Intellect" } },
      bagIdolHuge,
    },
  })
  check(resHolyLib.lockedSlots[18] == nil and resHolyLib.status == "proposal"
      and findSwap(resHolyLib, 18) ~= nil and findSwap(resHolyLib, 18).id == 40111,
    "5b. BestSet Holy Paladin unlocks slot 18 and upgrades Libram (40111)")

  local resBalIdol = BS.FindBestSet({
    spec = casterSpec("DRUID", "balance", "dungeon", 60, "Balance"), totals = totCast,
    wornBySlot = { [16] = wornCasterStaff, [18] = { id = 40120, name = "Old Bal Idol", equipLoc = "INVTYPE_RELIC", lines = { "Old Bal Idol", "Relic  Idol", "+5 Spell Power" } } },
    bagItems = {
      { id = 40121, name = "Good Bal Idol", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "Good Bal Idol", "Relic  Idol", "+25 Spell Power" } },
    },
  })
  check(resBalIdol.lockedSlots[18] == nil and resBalIdol.status == "proposal"
      and findSwap(resBalIdol, 18) ~= nil and findSwap(resBalIdol, 18).id == 40121,
    "5b. BestSet Balance Druid unlocks slot 18 and upgrades Idol (40121)")

  local resEleTot = BS.FindBestSet({
    spec = casterSpec("SHAMAN", "elemental", "dungeon", 60, "Elemental"), totals = totCast,
    wornBySlot = { [16] = wornCasterStaff, [18] = { id = 40130, name = "Old Ele Totem", equipLoc = "INVTYPE_RELIC", lines = { "Old Ele Totem", "Relic  Totem", "+5 Spell Power" } } },
    bagItems = {
      { id = 40131, name = "Good Ele Totem", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "Good Ele Totem", "Relic  Totem", "+25 Spell Power" } },
    },
  })
  check(resEleTot.lockedSlots[18] == nil and resEleTot.status == "proposal"
      and findSwap(resEleTot, 18) ~= nil and findSwap(resEleTot, 18).id == 40131,
    "5b. BestSet Elemental Shaman unlocks slot 18 and upgrades Totem (40131)")

  local spRet = physSpec("PALADIN", "ret", "dungeon", 60, "Retribution")
  local wornRet2H = {
    id = 40140, name = "Ret 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = { "Ret 2H", "Two-Hand  Sword", "120 - 180 Damage", "Speed 3.50", "(42.9 damage per second)", "+10 Strength" },
  }
  local resRetLib = BS.FindBestSet({
    spec = spRet, totals = totPhys,
    wornBySlot = {
      [16] = wornRet2H,
      [18] = { id = 40141, name = "Old Ret Lib", equipLoc = "INVTYPE_RELIC", lines = { "Old Ret Lib", "Relic  Libram", "+4 Strength" } },
    },
    bagItems = {
      { id = 40142, name = "Good Ret Lib", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "Good Ret Lib", "Relic  Libram", "+16 Strength", "+10 Agility" } },
    },
  })
  check(resRetLib.lockedSlots[18] == nil and resRetLib.status == "proposal"
      and findSwap(resRetLib, 18) ~= nil and findSwap(resRetLib, 18).id == 40142,
    "5b. BestSet Ret Paladin unlocks slot 18 and upgrades Libram (40142)")

  -- Dec 24, 2026 (Ret spell channel): the model now prices SpellPower on Ret
  -- armour/relic pairs (SoR + JoR + Holy Strike), so BestSet must COUNT it —
  -- the old "must not leak" fence is retired with the fix. A +40 SP relic is a
  -- real upgrade over the plain one.
  local resRetNoSpLeak = BS.FindBestSet({
    spec = spRet, totals = totPhys,
    wornBySlot = {
      [16] = wornRet2H,
      [18] = { id = 40143, name = "Plain Ret Lib", equipLoc = "INVTYPE_RELIC", lines = { "Plain Ret Lib", "Relic  Libram", "+10 Strength" } },
    },
    bagItems = {
      { id = 40144, name = "SP Ret Lib", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "SP Ret Lib", "Relic  Libram", "+10 Strength", "+40 Spell Power" } },
    },
  })
  check(resRetNoSpLeak.lockedSlots[18] == nil and resRetNoSpLeak.status == "proposal"
      and findSwap(resRetNoSpLeak, 18) ~= nil and findSwap(resRetNoSpLeak, 18).id == 40144,
    "5b. BestSet Ret Paladin COUNTS SpellPower on a Relic (proposed 40144, status="
      .. tostring(resRetNoSpLeak.status) .. ")")

  -- And when Strength upgrades alongside SpellPower on a Relic, the margin is
  -- the pure Strength delta PLUS the spell term (withSP > pureStr).
  local resRetPureStr = BS.FindBestSet({
    spec = spRet, totals = totPhys,
    wornBySlot = {
      [16] = wornRet2H,
      [18] = { id = 40145, name = "Base Ret Lib", equipLoc = "INVTYPE_RELIC", lines = { "Base Ret Lib", "Relic  Libram", "+4 Strength" } },
    },
    bagItems = {
      { id = 40146, name = "Str Ret Lib", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "Str Ret Lib", "Relic  Libram", "+14 Strength" } },
    },
  })
  local resRetWithSp = BS.FindBestSet({
    spec = spRet, totals = totPhys,
    wornBySlot = {
      [16] = wornRet2H,
      [18] = { id = 40145, name = "Base Ret Lib", equipLoc = "INVTYPE_RELIC", lines = { "Base Ret Lib", "Relic  Libram", "+4 Strength" } },
    },
    bagItems = {
      { id = 40147, name = "Str+SP Ret Lib", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "Str+SP Ret Lib", "Relic  Libram", "+14 Strength", "+40 Spell Power" } },
    },
  })
  check(resRetPureStr.status == "proposal" and resRetWithSp.status == "proposal"
      and resRetWithSp.eval.margin > resRetPureStr.eval.margin,
    "5b. BestSet Ret Paladin Relic margin includes SpellPower (pure="
    .. tostring(resRetPureStr.eval and resRetPureStr.eval.margin) .. ", withSP="
    .. tostring(resRetWithSp.eval and resRetWithSp.eval.margin) .. ")")

  local resCatIdol = BS.FindBestSet({
    spec = physSpec("DRUID", "feral_cat", "dungeon", 60, "Feral Combat"), totals = totPhys,
    wornBySlot = {
      [16] = wornCasterStaff,
      [18] = { id = 40150, name = "Old Cat Idol", equipLoc = "INVTYPE_RELIC", lines = { "Old Cat Idol", "Relic  Idol", "+4 Agility" } },
    },
    bagItems = {
      { id = 40151, name = "Good Cat Idol", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true,
        lines = { "Good Cat Idol", "Relic  Idol", "+16 Agility" } },
    },
  })
  check(resCatIdol.lockedSlots[18] == nil and resCatIdol.status == "proposal"
      and findSwap(resCatIdol, 18) ~= nil and findSwap(resCatIdol, 18).id == 40151,
    "5b. BestSet Feral Cat unlocks slot 18 and upgrades Idol (40151)")

  -- Empty slot 18 stays weapon_locked even when bags hold a valid Relic!
  local resEmptyRelic18 = BS.FindBestSet({
    spec = tankSpec("PALADIN", "prot", "balanced"), totals = totTank,
    wornBySlot = { [16] = worn1HMace },
    bagItems = { bagLibGood },
  })
  check(resEmptyRelic18.lockedSlots[18] == "weapon_locked" and findSwap(resEmptyRelic18, 18) == nil,
    "5b. Empty slot 18 stays weapon_locked even when bags hold a valid Relic")

  -- Equip-effect worn Relic locks slot 18 as suppressive_worn without blocking armour search!
  local wornEffRelic = {
    id = 40160, name = "Worn Effect Libram", equipLoc = "INVTYPE_RELIC",
    lines = { "Worn Effect Libram", "Relic  Libram", "Equip: Increases the melee attack power bonus of your Seal of the Crusader by 48." },
  }
  local resSupRelic = BS.FindBestSet({
    spec = tankSpec("PALADIN", "prot", "balanced"), totals = totTank,
    wornBySlot = { [5] = wornChest, [16] = worn1HMace, [18] = wornEffRelic },
    bagItems = { bagLibGood, bagChestBetter },
  })
  check(resSupRelic.lockedSlots[18] == "suppressive_worn"
      and resSupRelic.status == "proposal"
      and findSwap(resSupRelic, 5) ~= nil and findSwap(resSupRelic, 5).id == 40004
      and findSwap(resSupRelic, 18) == nil,
    "5b. Equip-effect worn Relic locks slot 18 as suppressive_worn without blocking chest upgrade")

  -- 5c. Thrown BiB + isolation:
  --     Combat Rogue & Arms/Fury Warrior wearing Thrown unlock slot 18,
  --     pick higher-Agi/Str Thrown even with lower thrown DPS,
  --     ignore Bows/Guns/Wands/Relics in bags,
  --     and do NOT leak thrown WeaponDps/WeaponSpeed into slot 16/17 melee deltas!
  local wornMeleeMH = {
    id = 40201, name = "Worn MH", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Worn MH", "Main Hand", "Sword", 100, 150, 2.5, "+5 Agility"), -- 50 DPS
  }
  local wornMeleeOH = {
    id = 40202, name = "Worn OH", equipLoc = "INVTYPE_WEAPONOFFHAND",
    lines = make1HLines("Worn OH", "Off Hand", "Sword", 63, 81, 1.8, "+5 Agility"), -- 40 DPS
  }
  local wornMelee2H = {
    id = 40203, name = "Worn 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = { "Worn 2H", "Two-Hand  Sword", "150 - 200 Damage", "Speed 3.50", "(50.0 damage per second)", "+10 Strength" },
  }
  local wornThrown = {
    id = 40210, name = "Old Thrown", equipLoc = "INVTYPE_THROWN",
    lines = makeThrownLines("Old Thrown", "Thrown", 30, 42, 1.8, "+2 Agility"), -- 20.0 DPS, +2 Agi
  }
  local bagThrownLowDpsBetter = {
    id = 40211, name = "Agi Thrown", equipLoc = "INVTYPE_THROWN", bag = 0, slot = 1, canUse = true,
    lines = makeThrownLines("Agi Thrown", "Thrown  Thrown", 14, 22, 1.5, "+16 Agility", "+10 Strength"), -- 12.0 DPS (lower!), +16 Agi +10 Str
  }
  local bagBowHuge = {
    id = 40212, name = "Huge Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true,
    lines = makeBowLines("Huge Bow", 60, 90, 2.5, "+40 Agility", "+40 Strength"),
  }
  local bagGunHuge = {
    id = 40213, name = "Huge Gun", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 3, canUse = true,
    lines = makeGunLines("Huge Gun", 60, 90, 2.5, "+40 Agility", "+40 Strength"),
  }

  local spCombat = physSpec("ROGUE",   "combat", "dungeon", 60, "Combat")
  local spArms   = physSpec("WARRIOR", "arms",   "dungeon", 60, "Arms")
  local spFury   = physSpec("WARRIOR", "fury",   "dungeon", 60, "Fury")

  local resRogueTh = BS.FindBestSet({
    spec = spCombat, totals = totPhys,
    wornBySlot = { [16] = wornMeleeMH, [17] = wornMeleeOH, [18] = wornThrown },
    bagItems = { bagThrownLowDpsBetter, bagBowHuge, bagGunHuge, bagWand, bagLibGood },
  })
  check(resRogueTh.lockedSlots[18] == nil and resRogueTh.status == "proposal"
      and findSwap(resRogueTh, 18) ~= nil and findSwap(resRogueTh, 18).id == 40211,
    "5c. BestSet Combat Rogue unlocks slot 18 and picks higher-stat lower-DPS Thrown (40211)")

  -- Arms (2H) & Fury (DW)
  local resArmsTh = BS.FindBestSet({
    spec = spArms, totals = totPhys,
    wornBySlot = { [16] = wornMelee2H, [18] = wornThrown },
    bagItems = { bagThrownLowDpsBetter, bagBowHuge, bagGunHuge, bagWand },
  })
  check(resArmsTh.lockedSlots[18] == nil and resArmsTh.status == "proposal"
      and findSwap(resArmsTh, 18) ~= nil and findSwap(resArmsTh, 18).id == 40211,
    "5c. BestSet Arms Warrior unlocks slot 18 and picks higher-stat lower-DPS Thrown (40211)")

  local resFuryTh = BS.FindBestSet({
    spec = spFury, totals = totPhys,
    wornBySlot = { [16] = wornMeleeMH, [17] = wornMeleeOH, [18] = wornThrown },
    bagItems = { bagThrownLowDpsBetter, bagBowHuge, bagGunHuge, bagWand },
  })
  check(resFuryTh.lockedSlots[18] == nil and resFuryTh.status == "proposal"
      and findSwap(resFuryTh, 18) ~= nil and findSwap(resFuryTh, 18).id == 40211,
    "5c. BestSet Fury Warrior unlocks slot 18 and picks higher-stat lower-DPS Thrown (40211)")

  -- Isolation check: Thrown WeaponDps / WeaponSpeed MUST NOT leak into slot 16/17 melee deltas!
  -- Compare margin when swapping MH + Thrown(DPS=5) vs MH + Thrown(DPS=90) with identical Agi/Str.
  local bagBetterMH = {
    id = 40220, name = "Better MH", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 4, canUse = true,
    lines = make1HLines("Better MH", "Main Hand", "Sword", 130, 170, 2.5, "+10 Agility"), -- 60 DPS
  }
  local bagThrownLoDps = {
    id = 40221, name = "LoDps Thrown", equipLoc = "INVTYPE_THROWN", bag = 0, slot = 5, canUse = true,
    lines = makeThrownLines("LoDps Thrown", "Ranged  Thrown", 8, 12, 2.0, "+12 Agility"), -- 5.0 DPS
  }
  local bagThrownHiDps = {
    id = 40222, name = "HiDps Thrown", equipLoc = "INVTYPE_THROWN", bag = 0, slot = 5, canUse = true,
    lines = makeThrownLines("HiDps Thrown", "Ranged  Thrown", 140, 220, 2.0, "+12 Agility"), -- 90.0 DPS
  }
  local resIsoLo = BS.FindBestSet({
    spec = spCombat, totals = totPhys,
    wornBySlot = { [16] = wornMeleeMH, [17] = wornMeleeOH, [18] = wornThrown },
    bagItems = { bagBetterMH, bagThrownLoDps },
  })
  local resIsoHi = BS.FindBestSet({
    spec = spCombat, totals = totPhys,
    wornBySlot = { [16] = wornMeleeMH, [17] = wornMeleeOH, [18] = wornThrown },
    bagItems = { bagBetterMH, bagThrownHiDps },
  })
  check(resIsoLo.status == "proposal" and resIsoHi.status == "proposal"
      and (findSwap(resIsoLo, 16) ~= nil or findSwap(resIsoLo, 17) ~= nil) and findSwap(resIsoLo, 18) ~= nil
      and (findSwap(resIsoHi, 16) ~= nil or findSwap(resIsoHi, 17) ~= nil) and findSwap(resIsoHi, 18) ~= nil
      and near(resIsoLo.eval.margin, resIsoHi.eval.margin, 1e-9),
    "5c. Thrown WeaponDps/WeaponSpeed does NOT leak into slot 16/17 melee deltas (lo="
    .. tostring(resIsoLo.eval and resIsoLo.eval.margin) .. ", hi=" .. tostring(resIsoHi.eval and resIsoHi.eval.margin) .. ")")

  -- Empty slot 18 stays weapon_locked even when bags hold a valid Thrown weapon!
  local resEmptyTh18 = BS.FindBestSet({
    spec = spCombat, totals = totPhys,
    wornBySlot = { [16] = wornMeleeMH, [17] = wornMeleeOH },
    bagItems = { bagThrownLowDpsBetter },
  })
  check(resEmptyTh18.lockedSlots[18] == "weapon_locked" and findSwap(resEmptyTh18, 18) == nil,
    "5c. Empty slot 18 stays weapon_locked even when bags hold a valid Thrown weapon")

  -- 5d. Unchanged profiles:
  --     Hunter slot 18 stays modeled (still excludes Thrown/Relic)
  local spHunter = physSpec("HUNTER", "marksmanship", "dungeon", 60, "Marksmanship")
  local totHunter = physTotals({ attackPower = 900, weaponDps = 45, weaponSpeed = 2.6 })
  local wornHunterBow = {
    id = 40301, name = "Worn Bow", equipLoc = "INVTYPE_RANGED",
    lines = makeBowLines("Worn Bow", 40, 60, 2.5, "+5 Agility"),
  }
  local bagHunterBow = {
    id = 40302, name = "Better Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 1, canUse = true,
    lines = makeBowLines("Better Bow", 70, 90, 2.5, "+10 Agility"),
  }
  local bagHunterThrown = {
    id = 40303, name = "Huge Stat Thrown", equipLoc = "INVTYPE_THROWN", bag = 0, slot = 2, canUse = true,
    lines = makeThrownLines("Huge Stat Thrown", "Ranged  Thrown", 80, 120, 2.0, "+50 Agility"),
  }
  local resHunter = BS.FindBestSet({
    spec = spHunter, totals = totHunter,
    wornBySlot = { [16] = wornMelee2H, [18] = wornHunterBow },
    bagItems = { bagHunterBow, bagHunterThrown, bagIdolHuge },
  })
  check(resHunter.lockedSlots[18] == nil and resHunter.status == "proposal"
      and findSwap(resHunter, 18) ~= nil and findSwap(resHunter, 18).id == 40302,
    "5d. Hunter slot 18 stays modeled Bow (40302), excluding Thrown/Relic")

  --     Mage/Warlock/Priest slot 18 stays Phase 2 Wand (still excludes Relic/Thrown)
  local wornWand18 = {
    id = 40310, name = "Old Wand", equipLoc = "INVTYPE_RANGEDRIGHT",
    lines = makeWandLines("Old Wand", 24, 36, 1.5, "+5 Spell Power"),
  }
  local bagWand18 = {
    id = 40311, name = "Better Wand", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 1, canUse = true,
    lines = makeWandLines("Better Wand", 36, 54, 1.5, "+25 Spell Power"),
  }
  local bagRelicHugeSp = {
    id = 40312, name = "Huge SP Totem", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 2, canUse = true,
    lines = { "Huge SP Totem", "Relic  Totem", "+99 Spell Power" },
  }
  local bagThrownHugeSp = {
    id = 40313, name = "Huge SP Thrown", equipLoc = "INVTYPE_THROWN", bag = 0, slot = 3, canUse = true,
    lines = makeThrownLines("Huge SP Thrown", "Ranged  Thrown", 40, 60, 1.5, "+99 Spell Power"),
  }
  for _, case in ipairs({
    { label = "MAGE fire",      spec = casterSpec("MAGE", "fire", "dungeon", 60, "Fire"),           tot = totCast },
    { label = "WARLOCK destro", spec = casterSpec("WARLOCK", "destruction", "dungeon", 60, "Destruction"), tot = totCast },
    { label = "PRIEST shadow",  spec = casterSpec("PRIEST", "shadow", "dungeon", 60, "Shadow"),       tot = totCast },
  }) do
    local resW = BS.FindBestSet({
      spec = case.spec, totals = case.tot,
      wornBySlot = { [16] = wornCasterStaff, [18] = wornWand18 },
      bagItems = { bagWand18, bagRelicHugeSp, bagThrownHugeSp },
    })
    check(resW.lockedSlots[18] == nil and resW.status == "proposal"
        and findSwap(resW, 18) ~= nil and findSwap(resW, 18).id == 40311,
      "5d. " .. case.label .. " slot 18 stays Phase 2 Wand (40311), excluding Relic/Thrown")
  end

  local resPrHeal = BS.FindBestSet({
    spec = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy"), totals = totHeal,
    wornBySlot = { [16] = wornCasterStaff, [18] = wornWand18 },
    bagItems = {
      { id = 40314, name = "Heal Wand", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 1, canUse = true,
        lines = makeWandLines("Heal Wand", 36, 54, 1.5, "+25 Healing") },
      bagRelicHugeSp, bagThrownHugeSp,
    },
  })
  check(resPrHeal.lockedSlots[18] == nil and resPrHeal.status == "proposal"
      and findSwap(resPrHeal, 18) ~= nil and findSwap(resPrHeal, 18).id == 40314,
    "5d. PRIEST holy slot 18 stays Phase 2 Wand (40314), excluding Relic/Thrown")

  --     Phase 4: Prot Warrior wearing Thrown unlocks slot 18 (same-config only,
  --     rejecting cross-family Bow and Relic); empty slot 18 stays weapon_locked.
  local resProtWar = BS.FindBestSet({
    spec = tankSpec("WARRIOR", "prot", "balanced"), totals = totTank,
    wornBySlot = { [16] = worn1HMace, [18] = wornThrown },
    bagItems = { bagThrownLowDpsBetter, bagBowHuge, bagLibGood },
  })
  check(resProtWar.lockedSlots[18] == nil and resProtWar.status == "proposal"
      and findSwap(resProtWar, 18) ~= nil and findSwap(resProtWar, 18).id == 40211,
    "5d. Prot Warrior slot 18 unlocks same-config Thrown (40211), rejecting Bow and Relic (Phase 4)")
  local resProtWarEmpty = BS.FindBestSet({
    spec = tankSpec("WARRIOR", "prot", "balanced"), totals = totTank,
    wornBySlot = { [16] = worn1HMace },
    bagItems = { bagThrownLowDpsBetter, bagBowHuge, bagLibGood },
  })
  check(resProtWarEmpty.lockedSlots[18] == "weapon_locked" and findSwap(resProtWarEmpty, 18) == nil,
    "5d. Prot Warrior empty slot 18 stays weapon_locked (Phase 4)")
end

if failed > 0 then
  io.stderr:write(string.format("touchstone_a7d_phase3_relics_thrown_spec: %d of %d failed\n", failed, checks))
  os.exit(1)
end
print(string.format("touchstone_a7d_phase3_relics_thrown_spec: %d check(s), 0 failed — ok", checks))
