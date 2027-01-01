-- proof_inspector_seam_spec.lua — Proof Inspector Stage 1 (Seams A & B).
--
-- Verifies:
--   1. Verdict.parsePairSnapshot returns candStats, eqStats, plan, proc/unknown,
--      and a fresh shallow copy of wornEnchantBonus[eqStats] (mutating the
--      returned table never mutates the internal weak table).
--   2. PhysicalAuthority.decide skips PlayerTraits.EnrichSpec when
--      spec._traitsSnapshot == true, and still calls it when nil.
--   3. Tank.lua armorMitigation skips C_PaperDollInfo.GetArmorEffectiveness
--      when in combat and falls through to the pure armor formula.
--   4. ChestAdvisor._inspectPair:
--      - fails closed on combat (Contract 2)
--      - fails closed on nil / empty / secret link
--      - fails closed on non-equippable item
--      - evaluates armor swap into frozen snapshot matching Verdict.evaluate
--      - handles dual-slot rings (dualSlots 11 & 12, slotOverride = 12)
--      - handles dual-wield INVTYPE_WEAPON (dualSlots 16 & 17, weaponMeta,
--        slotOverride = 17)
--      - captures spec._traitsSnapshot == true and totalsSnapshot with truth
--        and pre-populated physical/caster/tank tables.
--
-- Run from repo root: lua5.1 tests/proof_inspector_seam_spec.lua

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

local C = dofile(root .. "/tests/support/wowclient.lua")
C.Install({ width = 1920, height = 1080 })
tinsert = table.insert
tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
MightiePackDB = { modules = {} }
StatForgeDB = { ui = { scale = 1 }, firstUse = false }
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
ChestAdvisorDB = { gearFor = "auto", context = "dungeon", role = {}, tooltip = { detail = "full" } }

local IN_COMBAT = false
local SECRET_LINKS = {}
InCombatLockdown = function() return IN_COMBAT end
UnitAffectingCombat = function() return IN_COMBAT end
issecretvalue = function(v) return SECRET_LINKS[v] == true end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum = { TooltipDataType = { Item = 0 } }
CreateColor = function(r, g, b)
  return { GetRGB = function() return r, g, b end }
end

local PCLASS, PCTOKEN, PCLSID = "Warrior", "WARRIOR", 1
function UnitClass(unit)
  if unit == "player" then return PCLASS, PCTOKEN, PCLSID end
end
function UnitLevel(unit)
  if unit == "player" then return 60 end
end
function UnitName(unit)
  if unit == "player" then return "Inspector" end
end

local WORN_LINKS = {}
local WORN_IDS = {}
function GetInventoryItemLink(unit, slot)
  if unit == "player" then return WORN_LINKS[slot] end
end
function GetInventoryItemID(unit, slot)
  if unit == "player" then return WORN_IDS[slot] end
end

local ITEMS = {}
local ITEM_LINES = {}
local ITEM_STATS = {}
local CAN_USE = {}

C_Item = {
  GetItemInfoInstant = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return id, it.name, nil, it.equipLoc, it.icon, 4, 0
  end,
  GetItemInfo = function(idOrLink)
    local id = type(idOrLink) == "number" and idOrLink
      or (type(idOrLink) == "string" and tonumber(idOrLink:match("item:(%d+)")))
    local it = id and ITEMS[id]
    if not it then return nil end
    return it.name, idOrLink, it.quality or 3, it.ilvl or 60, 60, "Armor", "Plate", 1, it.equipLoc, it.icon, 100
  end,
  GetItemIconByID = function(id)
    local it = id and ITEMS[id]
    return it and it.icon or nil
  end,
  GetItemStats = function(arg)
    local id = type(arg) == "string" and tonumber(arg:match("item:(%d+)"))
    return id and ITEM_STATS[id] or {}
  end,
}

C_PlayerInfo = {
  CanUseItem = function(id)
    if CAN_USE[id] ~= nil then return CAN_USE[id] end
    return true
  end,
}

C_TooltipInfo = {
  GetHyperlink = function(link)
    local lines = ITEM_LINES[link]
    if not lines then return nil end
    local out = {}
    for _, l in ipairs(lines) do
      out[#out + 1] = { leftText = l }
    end
    return { lines = out }
  end,
}

local armorEffCalls = 0
C_PaperDollInfo = {
  GetArmorEffectiveness = function(armor, attackerLevel)
    armorEffCalls = armorEffCalls + 1
    return 0.42
  end,
}

-- Minimal out-of-combat player stats so _totals() returns a table when desired.
local ENABLE_UNIT_STAT = true
function UnitStat(unit, idx)
  if not ENABLE_UNIT_STAT then return nil end
  return 100, 100, 0, 0
end
function GetCombatRatingBonus() return 3.0 end
function GetHitModifier() return 2.0 end
function GetSpellHitModifier() return 1.0 end
function GetExpertisePercent() return 2.5 end
function UnitDefense() return 300, 10 end
function UnitAttackBothHands() return 300, 5, 300, 0 end
function UnitHealthMax() return 4500 end
function UnitArmor() return 100, 3800, 0, 0, 0 end
function UnitAttackPower() return 800, 0, 0 end
function UnitRangedAttackPower() return 600, 0, 0 end
-- UnitDamage includes AP/14 (800/14 = 57.14); avg 225 / 2.4 = 93.75 -> base ~36.6 dps.
function UnitDamage() return 200, 250, 0, 0, 0, 0, 0 end
function UnitAttackSpeed() return 2.4, 1.6 end
function GetCritChance() return 20.0 end
function GetRangedCritChance() return 18.0 end
function GetDodgeChance() return 10.0 end
function GetParryChance() return 8.0 end
function GetBlockChance() return 12.0 end
function GetShieldBlock() return 80 end
function GetSpellBonusDamage() return 400 end
function GetSpellCritChance() return 15.0 end
function GetHaste() return 0 end
function GetTime() return 1234.5 end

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
loadFile(MODELS .. "Physical.lua", "Physical.lua", pkg)
loadFile(MODELS .. "PlayerTraits.lua", "PlayerTraits.lua", pkg)
loadFile(MODELS .. "Tank.lua", "Tank.lua", pkg)
loadFile(MODELS .. "Threat.lua", "Threat.lua", pkg)
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua", pkg)
loadFile(MODELS .. "Caster.lua", "Caster.lua", pkg)
loadFile(MODELS .. "CasterAuthority.lua", "CasterAuthority.lua", pkg)
loadFile(MODELS .. "Healer.lua", "Healer.lua", pkg)
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua", pkg)
loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua", pkg)

local CA = _G.ChestAdvisor
local V = _G.Verdict
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end

local PT = pkg.Models.PlayerTraits
local PA = pkg.Models.PhysicalAuthority
local T  = pkg.Models.Tank

check(type(V.parsePairSnapshot) == "function", "Verdict.parsePairSnapshot exists")
check(type(CA._inspectPair) == "function", "ChestAdvisor._inspectPair exists")

-- ── 1. Verdict.parsePairSnapshot + wornEnchant isolation ────────────────────
do
  local candLines = { "+25 Strength", "+15 Stamina" }
  local wornLines = { "+18 Strength", "+12 Stamina", "Enchanted: Strength +4" }
  local snap1 = V.parsePairSnapshot(candLines, wornLines, nil)
  check(type(snap1) == "table", "parsePairSnapshot returns table")
  check(type(snap1.candStats) == "table" and snap1.candStats.Strength == 25,
    "parsePairSnapshot candStats parsed")
  check(type(snap1.eqStats) == "table" and snap1.eqStats.Strength == 22,
    "parsePairSnapshot eqStats parsed including enchant")
  check(type(snap1.wornEnchant) == "table" and snap1.wornEnchant.Strength == 4,
    "parsePairSnapshot returns wornEnchant bonus table")

  -- Mutating returned wornEnchant must NOT mutate internal wornEnchantBonus.
  snap1.wornEnchant.Strength = 999
  snap1.wornEnchant.Stamina = 777
  local snap2 = V.parsePairSnapshot(candLines, wornLines, nil)
  check(type(snap2.wornEnchant) == "table" and snap2.wornEnchant.Strength == 4
    and snap2.wornEnchant.Stamina == nil,
    "mutating returned wornEnchant does not mutate internal wornEnchantBonus")

  local snapNoEnc = V.parsePairSnapshot(candLines, { "+18 Strength" }, nil)
  check(snapNoEnc.wornEnchant == nil, "parsePairSnapshot returns nil wornEnchant when unenchanted")
end

-- ── 2. PhysicalAuthority.decide _traitsSnapshot guard ───────────────────────
do
  local enrichCalls = 0
  local origEnrich = PT.EnrichSpec
  PT.EnrichSpec = function(s)
    enrichCalls = enrichCalls + 1
    return origEnrich(s)
  end

  local specBase = {
    class = "WARRIOR", weightsKey = "arms", level = 60,
    context = "dungeon", role = "melee", clientRole = "DAMAGER",
    order = V.classRoleOrder("WARRIOR", "melee"),
  }
  local totals = {
    level = 60,
    physical = { attackPower = 900, weaponDps = 60, crit = 20, hit = 5, expertise = 2, haste = 0, level = 60 },
  }
  local cand = { Strength = 25, Agility = 10 }
  local eq   = { Strength = 15, Agility = 10 }

  enrichCalls = 0
  local t1 = PA.decide(cand, eq, specBase, totals, "chest")
  check(t1 == "UPGRADE", "PA.decide prices normal physical pair without snapshot flag")
  check(enrichCalls == 1, "PA.decide calls PlayerTraits.EnrichSpec when _traitsSnapshot is nil (got " .. enrichCalls .. ")")

  local specSnap = {}
  for k, v in pairs(specBase) do specSnap[k] = v end
  specSnap._traitsSnapshot = true

  enrichCalls = 0
  local t2 = PA.decide(cand, eq, specSnap, totals, "chest")
  check(t2 == "UPGRADE", "PA.decide still prices normal physical pair with _traitsSnapshot=true")
  check(enrichCalls == 0, "PA.decide skips PlayerTraits.EnrichSpec when _traitsSnapshot == true (got " .. enrichCalls .. ")")

  PT.EnrichSpec = origEnrich
end

-- ── 3. Tank.lua armorMitigation combat guard ────────────────────────────────
do
  local specTank = { class = "WARRIOR", weightsKey = "prot", level = 60, context = "raid" }
  local totalsTank = {
    level = 60,
    tank = { hpMax = 5000, armor = 4000, defense = 400, dodge = 10, parry = 10, blockChance = 15, blockValue = 100, level = 60 },
    mitigation = function() return 0.35 end,
  }
  local cand = { Stamina = 20, Armor = 600 }
  local eq   = { Stamina = 15, Armor = 400 }

  IN_COMBAT = false
  armorEffCalls = 0
  local resOut, errOut = T.judge(cand, eq, specTank, totalsTank)
  check(resOut ~= nil and type(resOut.margin) == "number",
    "Tank.judge returns result out of combat: " .. tostring(errOut))
  check(armorEffCalls > 0, "Tank.judge calls C_PaperDollInfo.GetArmorEffectiveness out of combat on raid target")

  IN_COMBAT = true
  armorEffCalls = 0
  local resIn, errIn = T.judge(cand, eq, specTank, totalsTank)
  check(resIn ~= nil and type(resIn.margin) == "number",
    "Tank.judge returns result in combat using pure formula: " .. tostring(errIn))
  check(armorEffCalls == 0, "Tank.judge skips C_PaperDollInfo.GetArmorEffectiveness when InCombatLockdown() is true (got " .. armorEffCalls .. ")")
  check(resIn ~= nil and resOut ~= nil and resIn.margin > resOut.margin,
    "in-combat pure formula prices the +200 armor delta instead of constant mock 0.42")
  IN_COMBAT = false
end

-- ── 4. ChestAdvisor._inspectPair ────────────────────────────────────────────
do
  -- Setup items
  local candChest = "|Hitem:1001|h[Valor Breastplate]|h"
  local wornChest = "|Hitem:1002|h[Old Breastplate]|h"
  ITEMS[1001] = { name = "Valor Breastplate", equipLoc = "INVTYPE_CHEST", icon = 111001, quality = 4 }
  ITEMS[1002] = { name = "Old Breastplate", equipLoc = "INVTYPE_CHEST", icon = 111002, quality = 3 }
  ITEM_LINES[candChest] = { "Valor Breastplate", "Chest", "Plate", "500 Armor", "+30 Strength", "+20 Stamina" }
  ITEM_LINES[wornChest] = { "Old Breastplate", "Chest", "Plate", "400 Armor", "+15 Strength", "+15 Stamina", "Enchanted: Strength +4" }

  local potionLink = "|Hitem:1003|h[Healing Potion]|h"
  ITEMS[1003] = { name = "Healing Potion", equipLoc = "", icon = 111003, quality = 1 }

  local secretLink = "|Hitem:1004|h[Secret Item]|h"
  SECRET_LINKS[secretLink] = true

  -- 4a. Combat gate (Contract 2)
  IN_COMBAT = true
  local sCombat, codeCombat, msgCombat = CA._inspectPair(candChest)
  check(sCombat == nil and codeCombat == "in_combat" and type(msgCombat) == "string",
    "_inspectPair fails closed in combat: " .. tostring(codeCombat))
  IN_COMBAT = false

  -- 4b. Invalid links (nil / empty / secret)
  local sNil, codeNil = CA._inspectPair(nil)
  check(sNil == nil and codeNil == "invalid_link", "_inspectPair rejects nil link")
  local sEmpty, codeEmpty = CA._inspectPair("")
  check(sEmpty == nil and codeEmpty == "invalid_link", "_inspectPair rejects empty link")
  local sSec, codeSec = CA._inspectPair(secretLink)
  check(sSec == nil and codeSec == "invalid_link", "_inspectPair rejects secret link")

  -- 4c. Not equippable
  local sPot, codePot = CA._inspectPair(potionLink)
  check(sPot == nil and codePot == "not_equippable", "_inspectPair rejects non-equippable item")

  -- 4d. Normal armor swap + totalsSnapshot.truth preservation
  WORN_LINKS[5] = wornChest
  WORN_IDS[5] = 1002
  ChestAdvisorDB.gearFor = "arms"
  CA._invalidateJudgements("test reset")
  local origTotalsFn = CA._totals
  CA._totals = function(...)
    local v, w = origTotalsFn(...)
    if type(v) == "table" then
      v.truth = { agiCritSlope = 0.05 }
    end
    return v, w
  end

  local snap, errCode = CA._inspectPair(candChest)
  check(type(snap) == "table" and errCode == nil, "_inspectPair succeeds on normal armor swap")
  if type(snap) == "table" then
    check(snap.link == candChest and snap.itemID == 1001, "snapshot link and itemID match")
    check(snap.name == "Valor Breastplate" and snap.icon == 111001 and snap.quality == 4, "snapshot metadata populated")
    check(snap.slot == 5 and snap.slotWord == "chest" and snap.isWeapon == false, "snapshot slot fields match")
    check(snap.wornLink == wornChest and snap.wornName == "Old Breastplate", "snapshot worn fields match")
    check(type(snap.candStats) == "table" and snap.candStats.Strength == 30, "snapshot candStats parsed")
    check(type(snap.eqStats) == "table" and snap.eqStats.Strength == 19, "snapshot eqStats parsed")
    check(type(snap.wornEnchant) == "table" and snap.wornEnchant.Strength == 4, "snapshot wornEnchant copied")
    check(type(snap.spec) == "table" and snap.spec._traitsSnapshot == true, "snapshot spec stamped _traitsSnapshot=true")
    check(type(snap.spec.playerHitPercent) == "number" and type(snap.spec.playerDefense) == "number",
      "snapshot spec pre-populated cap reads")
    check(type(snap.totals) == "table" and type(snap.totals.truth) == "table" and snap.totals.truth.agiCritSlope == 0.05,
      "snapshot totals preserves truth")
    check(type(snap.totals.physical) == "table" and type(snap.totals.caster) == "table" and type(snap.totals.tank) == "table",
      "snapshot totals pre-populated physical/caster/tank")
    local evV, evR, evD = V.evaluate({ canUse = true, line = snap.candLines }, { line = snap.wornLines },
      snap.spec, snap.apiBySide, snap.slotWord, snap.totals)
    check(snap.verdict == evV and snap.reason == evR,
      "snapshot verdict & reason match Verdict.evaluate (" .. tostring(snap.verdict) .. " vs " .. tostring(evV) .. ")")
    check((snap.detail == nil) == (evD == nil), "snapshot detail presence matches Verdict.evaluate")
  end
  CA._totals = origTotalsFn

  -- 4e. Dual-slot ring (INVTYPE_FINGER) + slotOverride = 12
  local candRing = "|Hitem:2001|h[Signet of Might]|h"
  local wornRing1 = "|Hitem:2002|h[Strong Ring]|h"
  local wornRing2 = "|Hitem:2003|h[Weak Ring]|h"
  ITEMS[2001] = { name = "Signet of Might", equipLoc = "INVTYPE_FINGER", icon = 222001, quality = 3 }
  ITEMS[2002] = { name = "Strong Ring", equipLoc = "INVTYPE_FINGER", icon = 222002, quality = 3 }
  ITEMS[2003] = { name = "Weak Ring", equipLoc = "INVTYPE_FINGER", icon = 222003, quality = 2 }
  ITEM_LINES[candRing] = { "Signet of Might", "Finger", "+12 Strength", "+10 Stamina" }
  ITEM_LINES[wornRing1] = { "Strong Ring", "Finger", "+20 Strength", "+15 Stamina" }
  ITEM_LINES[wornRing2] = { "Weak Ring", "Finger", "+6 Strength", "+5 Stamina" }
  WORN_LINKS[11] = wornRing1
  WORN_IDS[11] = 2002
  WORN_LINKS[12] = wornRing2
  WORN_IDS[12] = 2003

  local ringSnap = CA._inspectPair(candRing)
  check(type(ringSnap) == "table", "ring snapshot returned")
  if type(ringSnap) == "table" then
    check(type(ringSnap.dualSlots) == "table" and #ringSnap.dualSlots == 2, "ring dualSlots has 2 entries")
    check(ringSnap.dualSlots[1].slot == 11 and ringSnap.dualSlots[2].slot == 12, "ring dualSlots are 11 and 12")
    check(ringSnap.slot == 12 and ringSnap.wornLink == wornRing2 and ringSnap.verdict == "UPGRADE",
      "ring default resolution picks weaker slot 12 (got slot=" .. tostring(ringSnap.slot) .. ", v=" .. tostring(ringSnap.verdict) .. ")")
  end

  local ringOverride = CA._inspectPair(candRing, 11)
  check(type(ringOverride) == "table" and ringOverride.slot == 11
    and ringOverride.wornLink == wornRing1 and ringOverride.verdict == "NOT_UPGRADE",
    "ring slotOverride=11 evaluates against slot 11 (" .. tostring(ringOverride and ringOverride.verdict) .. ")")

  local ringOverride12 = CA._inspectPair(candRing, 12)
  check(type(ringOverride12) == "table" and ringOverride12.slot == 12
    and ringOverride12.wornLink == wornRing2 and ringOverride12.verdict == "UPGRADE",
    "ring slotOverride=12 evaluates against slot 12")

  -- 4f. Dual-wield INVTYPE_WEAPON (Fury warrior) + slotOverride = 17 + weaponMeta
  ChestAdvisorDB.gearFor = "fury"
  CA._invalidateJudgements("fury test")
  local candWep = "|Hitem:3001|h[Brutal Axe]|h"
  local wornMH  = "|Hitem:3002|h[Strong Sword]|h"
  local wornOH  = "|Hitem:3003|h[Weak Dagger]|h"
  ITEMS[3001] = { name = "Brutal Axe", equipLoc = "INVTYPE_WEAPON", icon = 333001, quality = 3 }
  ITEMS[3002] = { name = "Strong Sword", equipLoc = "INVTYPE_WEAPON", icon = 333002, quality = 3 }
  ITEMS[3003] = { name = "Weak Dagger", equipLoc = "INVTYPE_WEAPON", icon = 333003, quality = 2 }
  ITEM_LINES[candWep] = { "Brutal Axe", "One-Hand  Axe", "100 - 150 Damage  Speed 2.50", "(50.0 damage per second)", "+10 Strength" }
  ITEM_LINES[wornMH]  = { "Strong Sword", "One-Hand  Sword", "120 - 180 Damage  Speed 2.50", "(60.0 damage per second)", "+15 Strength" }
  ITEM_LINES[wornOH]  = { "Weak Dagger", "One-Hand  Dagger", "40 - 60 Damage  Speed 1.50", "(33.3 damage per second)" }
  WORN_LINKS[16] = wornMH
  WORN_IDS[16] = 3002
  WORN_LINKS[17] = wornOH
  WORN_IDS[17] = 3003

  local wepSnap = CA._inspectPair(candWep)
  check(type(wepSnap) == "table", "DW weapon snapshot returned")
  if type(wepSnap) == "table" then
    check(wepSnap.isWeapon == true, "DW weapon isWeapon == true")
    check(type(wepSnap.dualSlots) == "table" and #wepSnap.dualSlots == 2
      and wepSnap.dualSlots[1].slot == 16 and wepSnap.dualSlots[2].slot == 17,
      "DW weapon dualSlots are 16 and 17")
    check(type(wepSnap.weaponMeta) == "table" and wepSnap.weaponMeta.is2H == false,
      "DW weapon weaponMeta populated")
  end

  local wepOH = CA._inspectPair(candWep, 17)
  check(type(wepOH) == "table" and wepOH.slot == 17 and wepOH.wornLink == wornOH
    and type(wepOH.weaponMeta) == "table" and wepOH.weaponMeta.isOffHand == true
    and wepOH.weaponMeta.eqIsDagger == true and wepOH.weaponMeta.candIsDagger == false,
    "DW weapon slotOverride=17 inspects OH with weaponMeta.isOffHand=true and eqIsDagger=true")
end

print(("proof_inspector_seam_spec: %d check(s), %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
print("proof_inspector_seam_spec: ok")
