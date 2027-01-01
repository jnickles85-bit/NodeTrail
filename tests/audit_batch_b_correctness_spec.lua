-- audit_batch_b_correctness_spec.lua — Batch B user-visible correctness:
--   T-11a: OffSpec off-hand rules (off-spec-derived offHandSpec, not main spec's)
--   T-13:  StatFocus strip (level-scaled defense cap + AM1 & Threat tank probes)
--   T-12:  UpgradesTab equipRow pre-click cursor guard & stale bag-slot check
--
-- Run from repo root:  lua5.1 tests/audit_batch_b_correctness_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)[/\\]tests[/\\][^/\\]+$") or "."

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end
local function eq(a, b, msg)
  check(a == b, ("%s (got %s, want %s)"):format(msg, tostring(a), tostring(b)))
end

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })

local classDisplay, classToken = "Paladin", "PALADIN"
local playerLevel = 60
local specIdx, specName, specRole = 3, "Retribution", "DAMAGER"
local COMBAT = false

UnitClass = function() return classDisplay, classToken end
UnitLevel = function() return playerLevel end
UnitName = function() return "Testpaladin" end
InCombatLockdown = function() return COMBAT end
UnitAffectingCombat = function() return COMBAT end
GetAddOnMetadata = function(name, what)
  if name ~= "MightiePack" then return nil end
  if what == "Version" then return "0.5.0-dev" end
  if what == "Interface" then return "16001" end
  return nil
end
C_SpecializationInfo = {
  GetSpecialization = function() return specIdx end,
  GetSpecializationInfo = function(i)
    return i, specName, "desc", 0, specRole
  end,
}
CreateColor = function(r, g, b) return { GetRGB = function() return r, g, b end } end
tinsert, tremove, tsort = table.insert, table.remove, table.sort
format = string.format
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

MightiePackDB = { modules = { Touchstone = true }, seen = { firstRun = true }, bugCount = 0 }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
ChestAdvisorDB = { role = {}, context = "dungeon" }

Enum = { TooltipDataType = { Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function() end }

local function linkOf(id, name)
  return ("|cnIQ3:|Hitem:%d::::::::60:1::::::|h[%s]|h|r"):format(id, name)
end

-- Shared item/container/tooltip tables mutated per section
local LINES = {}
local TOKEN = {}
local WORN, WORN_IDS = {}, {}
local BAGS = { [0] = {}, [-1] = {} }
local EQUIP_LOG = {}

function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN[slot] end
  return nil
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
  return nil
end

C_Item = {
  GetItemInfoInstant = function(id)
    return id, "Item " .. tostring(id), nil, TOKEN[id] or "INVTYPE_CHEST", 0, 14, 4
  end,
  GetItemInfo = function(l)
    local lines = LINES[l]
    local id = l and tonumber(l:match("item:(%d+)")) or nil
    return lines and lines[1] or nil, l, 3, 60, 1, "Armor", "Plate",
      1, (id and TOKEN[id]) or "INVTYPE_CHEST", nil, 500
  end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = {
  GetHyperlink = function(l)
    local lines = LINES[l]
    if lines == nil then return nil end
    return { lines = lines }
  end,
}
C_Container = {
  GetContainerNumSlots = function(bag) return #(BAGS[bag] or {}) end,
  GetContainerItemInfo = function(bag, slot) return (BAGS[bag] or {})[slot] end,
  PickupContainerItem = function(bag, slot)
    EQUIP_LOG[#EQUIP_LOG + 1] = { api = "C_Container.PickupContainerItem", bag = bag, slot = slot }
  end,
}
function PickupInventoryItem(invSlot)
  EQUIP_LOG[#EQUIP_LOG + 1] = { api = "PickupInventoryItem", slot = invSlot }
end

local pkg = {}
local function loadFile(path)
  if not path:match("%.lua$") then return end -- harness: skip non-.lua TOC entries (client loads .xml)
  local chunk, err = loadfile(root .. "/MightiePack/" .. path)
  check(chunk ~= nil, "loadfile " .. path .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. path .. ": " .. tostring(e))
end

local toc = assert(io.open(root .. "/MightiePack/MightiePack.toc", "r"))
local tocText = toc:read("*a")
toc:close()
for line in tocText:gmatch("[^\r\n]+") do
  local t = line:gsub("^%s+", ""):gsub("%s+$", "")
  if t ~= "" and not t:match("^##") then loadFile(t) end
end
check(pcall(pkg.EnableModules), "setup: enabled modules start cleanly")

local OS = pkg.OffSpec
local SF_Model = pkg.Models and pkg.Models.StatFocus or nil
local CA = rawget(_G, "ChestAdvisor")
local SF = rawget(_G, "StatForge")
local V = rawget(_G, "Verdict")

check(type(OS) == "table" and type(SF_Model) == "table" and type(CA) == "table"
  and type(SF) == "table" and type(V) == "table",
  "setup: core tables loaded")

-- Save real CA._totals so Section A/C can stub and restore if needed
local origTotalsFn = CA._totals

-- ═══════════════════════════════════════════════════════════════════════════════
-- A. T-11a: OffSpec off-hand rules use off-spec identity, not main spec's
-- ═══════════════════════════════════════════════════════════════════════════════
print("== A. T-11a: OffSpec off-hand rules")
do
  classDisplay, classToken = "Paladin", "PALADIN"
  playerLevel = 60
  specIdx, specName, specRole = 3, "Retribution", "DAMAGER"
  ChestAdvisorDB.gearFor = nil
  ChestAdvisorDB.context = "dungeon"
  ChestAdvisorDB.role = {}

  -- Real Retribution off-hand identity is DAMAGER / irrelevant for shields & holdables
  local mainOffHand = CA.readOffHandSpec()
  eq(mainOffHand and mainOffHand.role, "DAMAGER", "A0: main readOffHandSpec is DAMAGER")
  eq(V.shieldPolicy(mainOffHand), "irrelevant", "A0: main Ret shieldPolicy is irrelevant")

  local MH_1H        = linkOf(9801, "Templar's Gavel")
  local SHIELD_WEAK  = linkOf(9802, "Battered Buckler")
  local SHIELD_TANK  = linkOf(9803, "Aegis of the Bulwark")
  local SHIELD_HEAL  = linkOf(9804, "Crest of Radiance")
  local HOLD_HEAL    = linkOf(9805, "Tome of Restoration")

  LINES[MH_1H]       = { "Templar's Gavel", "One-Hand  Mace", "45 - 85 Damage  Speed 2.20", "(29.5 damage per second)", "+10 Stamina", "Item Level 60" }
  LINES[SHIELD_WEAK] = { "Battered Buckler", "Shield", "400 Armor", "+4 Stamina", "Item Level 35" }
  LINES[SHIELD_TANK] = { "Aegis of the Bulwark", "Shield", "2400 Armor", "+22 Stamina", "+14 Defense", "Equip: Increases your chance to block attacks with a shield by 2%.", "Item Level 62" }
  LINES[SHIELD_HEAL] = { "Crest of Radiance", "Shield", "2100 Armor", "+16 Intellect", "+10 Stamina", "Equip: Increases healing done by up to 44 for all magical spells and effects.", "Item Level 62" }
  LINES[HOLD_HEAL]   = { "Tome of Restoration", "Held In Off-hand", "+15 Intellect", "Equip: Increases healing done by up to 40 for all magical spells and effects.", "Item Level 62" }

  TOKEN[9801] = "INVTYPE_WEAPON"
  TOKEN[9802] = "INVTYPE_SHIELD"
  TOKEN[9803] = "INVTYPE_SHIELD"
  TOKEN[9804] = "INVTYPE_SHIELD"
  TOKEN[9805] = "INVTYPE_HOLDABLE"

  local PAL_TOTALS = {
    level = 60, pool = 3000, regenCasting = 25, crit = 6, meleeCrit = 10,
    bonusHealing = 120, bonusDamage = 120, haste = 0,
    stats = { Strength = 180, Agility = 80, Stamina = 420, Intellect = 140, Spirit = 90, Armor = 6000 },
    tank = { hpMax = 6500, armor = 6000, defense = 410, dodge = 7, parry = 7,
             blockChance = 12, blockValue = 80, hpPerStamina = 15, level = 60,
             spellPower = 120, bonusHealing = 120 },
  }
  CA._totals = function()
    local copy = {}
    for k, v in pairs(PAL_TOTALS) do copy[k] = v end
    return copy
  end

  -- 1. Ret Paladin (wearing 1H + weak shield) tracking Protection off-spec
  WORN = { [16] = MH_1H, [17] = SHIELD_WEAK }
  WORN_IDS = { [16] = 9801, [17] = 9802 }

  OS.Set("prot")
  OS.ClearCache()
  local rShield = OS.EvaluateLink(SHIELD_TANK)
  check(type(rShield) == "table" and rShield.verdict == "UPGRADE" and rShield.specKey == "prot",
    "A1: Ret Paladin with Protection off-spec sees strong Tank Shield as Off-spec UPGRADE (got "
    .. tostring(rShield and rShield.verdict or "nil") .. ")")

  -- 2. Ret Paladin with Protection off-spec (empty off-hand): holdable is STILL refused (shield required -> G4)
  WORN = { [16] = MH_1H }
  WORN_IDS = { [16] = 9801 }
  OS.ClearCache()
  local rHoldForProt = OS.EvaluateLink(HOLD_HEAL)
  check(rHoldForProt == nil,
    "A2: Ret Paladin with Protection off-spec (shield required) does not mark holdable as off-spec upgrade")

  -- 3. Ret Paladin (empty off-hand) tracking Holy off-spec: caster/healer holdable is UPGRADE
  OS.Set("holy")
  OS.ClearCache()
  local rHoldForHoly = OS.EvaluateLink(HOLD_HEAL)
  check(type(rHoldForHoly) == "table" and rHoldForHoly.verdict == "UPGRADE" and rHoldForHoly.specKey == "holy",
    "A3: Ret Paladin with Holy off-spec sees healer Holdable as Off-spec UPGRADE (got "
    .. tostring(rHoldForHoly and rHoldForHoly.verdict or "nil") .. ")")

  -- 4. Ret Paladin (wearing weak shield) tracking Holy off-spec: healing shield is UPGRADE (Holy allows shields)
  WORN = { [16] = MH_1H, [17] = SHIELD_WEAK }
  WORN_IDS = { [16] = 9801, [17] = 9802 }
  OS.ClearCache()
  local rHealShield = OS.EvaluateLink(SHIELD_HEAL)
  check(type(rHealShield) == "table" and rHealShield.verdict == "UPGRADE" and rHealShield.specKey == "holy",
    "A4: Ret Paladin with Holy off-spec sees Healing Shield as Off-spec UPGRADE (got "
    .. tostring(rHealShield and rHealShield.verdict or "nil") .. ")")

  -- 5. Spy on _judgeQuestReward to verify exact offHandSpec contract passed for off-spec
  OS.Set("prot")
  OS.ClearCache()
  local calls = {}
  local realJudgeQR = CA._judgeQuestReward
  CA._judgeQuestReward = function(link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
    calls[#calls + 1] = {
      weightsKey = spec and spec.weightsKey,
      offHandSpec = offHandSpec,
    }
    return realJudgeQR(link, loc, id, spec, wornLinks, offHandSpec, mainHandLoc, wornOffLoc)
  end
  OS.EvaluateLink(SHIELD_TANK)
  CA._judgeQuestReward = realJudgeQR
  eq(#calls, 2, "A5: EvaluateLink calls _judgeQuestReward twice (main + offspec)")
  if #calls == 2 then
    local ohMain = calls[1].offHandSpec
    local ohOff  = calls[2].offHandSpec
    eq(ohMain and ohMain.role, "DAMAGER", "A5a: main call receives main offHandSpec role DAMAGER")
    eq(ohMain and ohMain.name, "Retribution", "A5b: main call receives main offHandSpec name Retribution")
    check(type(ohOff) == "table", "A5c: off-spec call receives a table offHandSpec")
    if type(ohOff) == "table" then
      eq(ohOff.class, "PALADIN", "A5d: off-spec offHandSpec carries class PALADIN")
      eq(ohOff.role, "TANK", "A5e: off-spec offHandSpec carries role TANK (Protection)")
      eq(ohOff.name, "Protection", "A5f: off-spec offHandSpec carries name Protection")
      eq(ohOff.weightsKey, "prot", "A5g: off-spec offHandSpec carries weightsKey prot")
      eq(ohOff.classDisplay, "Paladin", "A5h: off-spec offHandSpec carries classDisplay Paladin")
      eq(ohOff.level, 60, "A5i: off-spec offHandSpec carries level 60")
    end
  end

  OS.Set("off")
  OS.ClearCache()
  CA._totals = origTotalsFn
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- B. T-13: StatFocus level-scaled defense cap + AM1 & Threat tank probes
-- ═══════════════════════════════════════════════════════════════════════════════
print("== B. T-13: StatFocus strip")
do
  local function findEntry(list, key)
    for _, e in ipairs(list or {}) do
      if e.key == key then return e end
    end
    return nil
  end
  local function inSeekOrHelp(res, key)
    return findEntry(res and res.seek, key) or findEntry(res and res.helpful, key)
  end

  -- 1. Level-scaled defense cap in regimeFor: 5 * (level + levelOffset) + 125
  local function makeTankTotals(level, defense, extra)
    local t = {
      level = level, pool = 2000, regenCasting = 20, crit = 5,
      bonusHealing = 100, bonusDamage = 100, haste = 0,
      stats = { Strength = 130, Agility = 60, Stamina = 300, Intellect = 130, Spirit = 95, Armor = 4500 },
      tank = {
        hpMax = 4000, armor = 4500, defense = defense,
        dodge = 6, parry = 6, blockChance = 10, blockValue = 60,
        hpPerStamina = 15, level = level, spellPower = 100, bonusHealing = 100,
      },
    }
    if type(extra) == "table" then
      for k, v in pairs(extra) do t[k] = v end
    end
    return t
  end

  local pal48Dun = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Protection",
                     name = "Protection", weightsKey = "prot", role = "TANK", context = "dungeon", level = 48 }
  local r48Cap = SF_Model.Evaluate(pal48Dun, makeTankTotals(48, 375))
  eq(r48Cap and r48Cap.regime, "crit-immune",
    "B1: L48 dungeon at 375 defense reads crit-immune (cap = 5*(48+2)+125 = 375)")

  local r48Short = SF_Model.Evaluate(pal48Dun, makeTankTotals(48, 374))
  eq(r48Short and r48Short.regime, "below 375 def",
    "B2: L48 dungeon at 374 defense reads 'below 375 def', not 'below 435 def'")

  local pal48Raid = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Protection",
                      name = "Protection", weightsKey = "prot", role = "TANK", context = "raid", level = 48 }
  local r48RaidCap = SF_Model.Evaluate(pal48Raid, makeTankTotals(48, 380))
  eq(r48RaidCap and r48RaidCap.regime, "crit-immune",
    "B3: L48 raid at 380 defense reads crit-immune (cap = 5*(48+3)+125 = 380)")
  local r48RaidShort = SF_Model.Evaluate(pal48Raid, makeTankTotals(48, 379))
  eq(r48RaidShort and r48RaidShort.regime, "below 380 def",
    "B4: L48 raid at 379 defense reads 'below 380 def'")

  -- L60 caps remain 435 (dungeon) and 440 (raid)
  local pal60Dun = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Protection",
                     name = "Protection", weightsKey = "prot", role = "TANK", context = "dungeon", level = 60 }
  eq(SF_Model.Evaluate(pal60Dun, makeTankTotals(60, 435)).regime, "crit-immune",
    "B5: L60 dungeon at 435 defense reads crit-immune")
  eq(SF_Model.Evaluate(pal60Dun, makeTankTotals(60, 434)).regime, "below 435 def",
    "B6: L60 dungeon at 434 defense reads 'below 435 def'")

  local pal60Raid = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Protection",
                      name = "Protection", weightsKey = "prot", role = "TANK", context = "raid", level = 60 }
  eq(SF_Model.Evaluate(pal60Raid, makeTankTotals(60, 440)).regime, "crit-immune",
    "B7: L60 raid at 440 defense reads crit-immune")
  eq(SF_Model.Evaluate(pal60Raid, makeTankTotals(60, 439)).regime, "below 440 def",
    "B8: L60 raid at 439 defense reads 'below 440 def'")

  -- Level fallback via spec.level when totals.tank.level & totals.level are nil
  local totSpecLvl = makeTankTotals(nil, 375)
  totSpecLvl.level = nil
  totSpecLvl.tank.level = nil
  eq(SF_Model.Evaluate(pal48Dun, totSpecLvl).regime, "crit-immune",
    "B9: L48 via spec.level fallback at 375 defense reads crit-immune")

  -- 2. Prot Paladin tank probes combine Tank AM1 + Threat
  local pal60Totals = {
    level = 60, pool = 3000, regenCasting = 25, crit = 6,
    bonusHealing = 100, bonusDamage = 150, haste = 0,
    stats = { Strength = 180, Agility = 80, Stamina = 500, Intellect = 140, Spirit = 90, Armor = 7500 },
    tank = {
      hpMax = 8000, armor = 7500, defense = 440,
      dodge = 7, parry = 7, blockChance = 15, blockValue = 100,
      hpPerStamina = 15, level = 60, spellPower = 150, bonusHealing = 100,
    },
  }
  local rPal60 = SF_Model.Evaluate(pal60Dun, pal60Totals)
  check(type(rPal60) == "table" and rPal60.source == "live" and rPal60.model == "tank",
    "B10: L60 Prot Paladin evaluates live under tank model")
  check(inSeekOrHelp(rPal60, "SpellPower") ~= nil,
    "B11: L60 Prot Paladin sees SpellPower in seek/helpful")
  check(inSeekOrHelp(rPal60, "Hit") ~= nil,
    "B12: L60 Prot Paladin sees Hit in seek/helpful")
  check(findEntry(rPal60.seek, "BlockChance") ~= nil,
    "B13: L60 Prot Paladin sees BlockChance in seek")

  -- Posture shifts SpellPower/Hit vs Stamina weights cleanly
  local pal60Threat = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Protection",
                        name = "Protection", weightsKey = "prot", role = "TANK", context = "dungeon",
                        level = 60, tankPosture = "threat-first" }
  local rPalThreat = SF_Model.Evaluate(pal60Threat, pal60Totals)
  local spThreat = inSeekOrHelp(rPalThreat, "SpellPower")
  local spBal    = inSeekOrHelp(rPal60, "SpellPower")
  check(spThreat ~= nil and spBal ~= nil and spThreat.margin > spBal.margin,
    "B14: threat-first posture raises SpellPower margin above balanced")

  -- When Threat totals are unavailable (bonusDamage/crit nil, tank totals present),
  -- AM1 Seal of Fury still surfaces SpellPower on Prot Paladin, while unmeasured
  -- Hit is dropped rather than placed into capped at 0.
  local palSurvivalOnlyTotals = {
    level = 60, pool = 0, regenCasting = 0,
    stats = { Strength = 180, Agility = 80, Stamina = 500, Armor = 7500 },
    tank = {
      hpMax = 8000, armor = 7500, defense = 440,
      dodge = 7, parry = 7, blockChance = 15, blockValue = 100,
      hpPerStamina = 15, level = 60, spellPower = 150, bonusHealing = 100,
    },
  }
  local savedMaxHelp = SF_Model.MAX_HELP
  SF_Model.MAX_HELP = 10
  local rPalAm1Only = SF_Model.Evaluate(pal60Dun, palSurvivalOnlyTotals)
  SF_Model.MAX_HELP = savedMaxHelp
  -- B4-08: sOk-only now scales by pw[1] (balanced = 0.50), so AM1's 0.00161
  -- margin becomes 0.000805 (> 0, below HELP_MIN 0.001 -> capped under balanced;
  -- under survival-first pw[1] = 0.75 -> 0.00121 > HELP_MIN -> helpful).
  local spBalOnly = findEntry(rPalAm1Only.capped, "SpellPower") or inSeekOrHelp(rPalAm1Only, "SpellPower")
  check(spBalOnly ~= nil and spBalOnly.margin > 0,
    "B15: Prot Paladin without Threat totals still gets positive SpellPower via AM1 Seal of Fury")
  local pal60SurvOnly = { class = "PALADIN", classDisplay = "Paladin", profileLabel = "Protection",
                          name = "Protection", weightsKey = "prot", role = "TANK", context = "dungeon",
                          level = 60, tankPosture = "survival-first" }
  SF_Model.MAX_HELP = 10
  local rPalAm1Surv = SF_Model.Evaluate(pal60SurvOnly, palSurvivalOnlyTotals)
  SF_Model.MAX_HELP = savedMaxHelp
  check(inSeekOrHelp(rPalAm1Surv, "SpellPower") ~= nil,
    "B15b: survival-first posture (pw[1]=0.75) places AM1 SpellPower in seek/helpful")
  check(findEntry(rPalAm1Only.capped, "Hit") == nil,
    "B16: without Threat totals, unmeasured Hit is dropped rather than falsely marked capped")

  -- Prot Warrior skips SpellPower and gets Hit + Expertise when threat totals exist
  local war60 = { class = "WARRIOR", classDisplay = "Warrior", profileLabel = "Protection",
                  name = "Protection", weightsKey = "prot", role = "TANK", context = "dungeon", level = 60 }
  local warTotals = {
    level = 60, pool = 0, crit = 5,
    stats = { Strength = 200, Agility = 100, Stamina = 700, Armor = 9000 },
    tank = { hpMax = 9000, armor = 9000, defense = 440, dodge = 8, parry = 8,
             blockChance = 15, blockValue = 100, hpPerStamina = 15, level = 60 },
    threat = { attackPower = 500, weaponDps = 50, weaponSpeed = 2.0, crit = 10,
               hit = 0, expertise = 0, blockValue = 100, strength = 200, agility = 100, level = 60 },
  }
  local rWarTank = SF_Model.Evaluate(war60, warTotals)
  check(inSeekOrHelp(rWarTank, "SpellPower") == nil and findEntry(rWarTank.capped, "SpellPower") == nil,
    "B17: Prot Warrior skips SpellPower completely")
  check(inSeekOrHelp(rWarTank, "Hit") ~= nil and inSeekOrHelp(rWarTank, "Expertise") ~= nil,
    "B18: Prot Warrior sees Hit and Expertise when threat totals exist")

  -- Feral Bear skips Parry, BlockChance, SpellPower
  local bear60 = { class = "DRUID", classDisplay = "Druid", profileLabel = "Feral (Bear)",
                   name = "Feral (Bear)", weightsKey = "feral_bear", role = "melee", context = "dungeon", level = 60 }
  local bearTotals = {
    level = 60, pool = 0, crit = 10,
    stats = { Strength = 220, Agility = 180, Stamina = 700, Armor = 11000 },
    tank = { hpMax = 10000, armor = 11000, defense = 415, dodge = 15, hpPerStamina = 15, level = 60 },
    threat = { attackPower = 900, weaponDps = 50, crit = 15, hit = 2,
               expertise = 0, strength = 220, agility = 180, level = 60 },
  }
  local rBear = SF_Model.Evaluate(bear60, bearTotals)
  check(inSeekOrHelp(rBear, "Parry") == nil and findEntry(rBear.capped, "Parry") == nil,
    "B19: Feral Bear skips Parry")
  check(inSeekOrHelp(rBear, "BlockChance") == nil and findEntry(rBear.capped, "BlockChance") == nil,
    "B20: Feral Bear skips BlockChance")
  check(inSeekOrHelp(rBear, "SpellPower") == nil and findEntry(rBear.capped, "SpellPower") == nil,
    "B21: Feral Bear skips SpellPower")
end

-- ═══════════════════════════════════════════════════════════════════════════════
-- C. T-12: UpgradesTab equipRow busy-cursor & stale-slot guards
-- ═══════════════════════════════════════════════════════════════════════════════
print("== C. T-12: UpgradesTab equipRow guards")
do
  classDisplay, classToken = "Rogue", "ROGUE"
  playerLevel = 40
  specIdx, specName, specRole = 2, "Combat", "DAMAGER"
  ChestAdvisorDB.gearFor = "combat"
  ChestAdvisorDB.context = "leveling"
  ChestAdvisorDB.role = {}
  COMBAT = false

  local R_STRONG = linkOf(9901, "Band of the Tiger")
  local R_CAND   = linkOf(9903, "Ring of the Bear")
  local R_OTHER  = linkOf(9904, "Other Ring")

  LINES[R_STRONG] = { "Band of the Tiger", "Finger", "+20 Agility", "Item Level 40" }
  LINES[R_CAND]   = { "Ring of the Bear", "Finger", "+8 Agility", "Item Level 40" }
  LINES[R_OTHER]  = { "Other Ring", "Finger", "+2 Stamina", "Item Level 40" }
  TOKEN[9901] = "INVTYPE_FINGER"
  TOKEN[9903] = "INVTYPE_FINGER"
  TOKEN[9904] = "INVTYPE_FINGER"

  local ROGUE_TOTALS = {
    stats = { Strength = 90, Agility = 130, Stamina = 95,
              Intellect = 40, Spirit = 45, Armor = 900, AttackPower = 220 },
  }
  CA._totals = function()
    local t = {}
    for k, v in pairs(ROGUE_TOTALS) do t[k] = v end
    return t
  end

  WORN = { [11] = R_STRONG }
  WORN_IDS = { [11] = 9901 }
  BAGS = { [0] = { { hyperlink = R_CAND, itemID = 9903 } }, [-1] = {} }

  local slotLinks = { [0] = { [1] = R_CAND } }
  local cursorBusy = false
  local secretVal = nil
  local savedCursorHasItem = _G.CursorHasItem
  local savedIsSecret = _G.issecretvalue
  local savedGetContainerItemLink = _G.GetContainerItemLink
  local savedCGetLink = C_Container.GetContainerItemLink
  local savedPickupBag = C_Container.PickupContainerItem
  local savedPickupInv = _G.PickupInventoryItem

  _G.CursorHasItem = function() return cursorBusy end
  C_Container.PickupContainerItem = function(bag, slot)
    cursorBusy = true
    savedPickupBag(bag, slot)
  end
  _G.PickupInventoryItem = function(invSlot)
    cursorBusy = false
    savedPickupInv(invSlot)
  end
  _G.issecretvalue = function(v) return secretVal ~= nil and v == secretVal end
  C_Container.GetContainerItemLink = function(bag, slot)
    return slotLinks[bag] and slotLinks[bag][slot] or nil
  end

  for i = 1, 8 do _G["Bag0Slot" .. i] = CreateFrame("Button", "Bag0Slot" .. i) end

  CA._invalidateJudgements("batch b equip spec")
  local verdicts = CA.scan()
  check(type(verdicts[R_CAND]) == "table" and verdicts[R_CAND].verdict == "UPGRADE",
    "C0: candidate ring scans as UPGRADE")
  SF.ShowMain("upgrades")

  local function findUpgradeRow(name)
    for i = 1, 12 do
      local row = _G["TouchstoneUpgradeRow" .. i]
      if type(row) == "table" and type(row.itemName) == "table"
        and row.itemName:GetText() == name then
        return row
      end
    end
    return nil
  end

  local row = findUpgradeRow("Ring of the Bear")
  check(row ~= nil and type(row.equip) == "table", "C0b: Ring of the Bear row is bound with Equip button")

  local function click(r)
    EQUIP_LOG = {}
    C.lastScriptError = nil
    C.FireScript(r.equip, "OnClick")
  end

  -- 1. Busy cursor blocks before calling bagFn
  if row then
    cursorBusy = true
    local printed = {}
    local origSFPrint = SF.Print
    SF.Print = function(msg) printed[#printed + 1] = tostring(msg) end
    click(row)
    SF.Print = origSFPrint
    eq(#EQUIP_LOG, 0, "C1: busy cursor refuses without calling PickupContainerItem")
    eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().refused, "cursorbusy",
      "C2: busy cursor records refused='cursorbusy'")
    check(#printed > 0, "C3: busy cursor prints a polite message")
    cursorBusy = false

    -- 2. Stale slot (empty) refuses and triggers rescan
    slotLinks[0][1] = nil
    local rescans = 0
    local origScan = CA.scan
    CA.scan = function(...) rescans = rescans + 1; return {} end
    click(row)
    CA.scan = origScan
    eq(#EQUIP_LOG, 0, "C4: empty slot refuses without calling PickupContainerItem")
    eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().refused, "stale",
      "C5: empty slot records refused='stale'")
    eq(rescans, 1, "C6: empty slot triggers ChestAdvisor rescan")

    -- 3. Stale slot (different item link) refuses and triggers rescan
    slotLinks[0][1] = R_OTHER
    rescans = 0
    CA.scan = function(...) rescans = rescans + 1; return {} end
    click(row)
    CA.scan = origScan
    eq(#EQUIP_LOG, 0, "C7: mismatched link refuses without calling PickupContainerItem")
    eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().refused, "stale",
      "C8: mismatched link records refused='stale'")
    eq(rescans, 1, "C9: mismatched link triggers ChestAdvisor rescan")

    -- 4. Stale slot (secret link) refuses cleanly
    secretVal = "|Hitem:9999::::::::60:::::|h[Secret]|h|r"
    slotLinks[0][1] = secretVal
    click(row)
    eq(#EQUIP_LOG, 0, "C10: secret slot link refuses without calling PickupContainerItem")
    eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().refused, "stale",
      "C11: secret slot link records refused='stale'")
    secretVal = nil

    -- 5. Matching slot link + free cursor equips normally
    slotLinks[0][1] = R_CAND
    click(row)
    eq(#EQUIP_LOG, 2, "C12: matching slot link with clear cursor equips cleanly")
    eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().ok, true,
      "C13: matching slot link records ok=true")

    -- 6. Legacy GetContainerItemLink fallback (C_Container.GetContainerItemLink absent)
    C_Container.GetContainerItemLink = nil
    _G.GetContainerItemLink = function(bag, slot)
      return slotLinks[bag] and slotLinks[bag][slot] or nil
    end
    slotLinks[0][1] = R_OTHER
    click(row)
    eq(#EQUIP_LOG, 0, "C14: legacy GetContainerItemLink catches stale slot")
    eq(SF.UpgradesTabLastEquip() and SF.UpgradesTabLastEquip().refused, "stale",
      "C15: legacy GetContainerItemLink stale records refused='stale'")

    slotLinks[0][1] = R_CAND
    click(row)
    eq(#EQUIP_LOG, 2, "C16: legacy GetContainerItemLink matching link equips cleanly")

    -- 7. Minimal test harness (neither link reader exists) still works
    _G.GetContainerItemLink = nil
    click(row)
    eq(#EQUIP_LOG, 2, "C17: absent container link API degrades gracefully and equips")
  end

  _G.CursorHasItem = savedCursorHasItem
  _G.issecretvalue = savedIsSecret
  _G.GetContainerItemLink = savedGetContainerItemLink
  C_Container.GetContainerItemLink = savedCGetLink
  C_Container.PickupContainerItem = savedPickupBag
  _G.PickupInventoryItem = savedPickupInv
  CA._totals = origTotalsFn
end

print(("audit_batch_b_correctness_spec: %d checks, %d failures"):format(checks, failed))
if failed > 0 then os.exit(1) end
