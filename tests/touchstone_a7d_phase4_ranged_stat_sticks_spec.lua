-- touchstone_a7d_phase4_ranged_stat_sticks_spec.lua — A7(d) Phase 4:
-- Bows, Guns, Crossbows, and Thrown judged as slot-18 stat sticks for
-- Warrior (Arms / Fury / Prot) and Rogue (Assassination / Combat / Subtlety).
--
-- Covers:
--   1. Real WoW tooltip shapes (Bow / Gun / Crossbow / Thrown) & parser output,
--      plus Scope / proc / Use: suppression fences.
--   2. PhysicalAuthority ownership, ZERO vs REFUSED isolation, Hunter non-leakage,
--      same-config routing (including Assassination Rogue melee-policy bypass),
--      and cross-family fences.
--   3. TankAuthority (Prot Warrior) ownership, dual-axis Tank + Threat zeroing,
--      Tank/Threat word-table semantics (Haste refused on Threat, RAP declared
--      zero), posture verdicts, and Prot Paladin / Bear Druid non-leakage.
--   4. Strict dominance composition (zeroed ranged words excluded; Armor fenced).
--   5. BestSet slot-18 unlock, same-family gating, empty-slot locking, scope/proc
--      filtering, and zero WeaponDps/WeaponSpeed leakage into slot 16/17 deltas.
--
-- Run from the worktree root:
--   lua tests/touchstone_a7d_phase4_ranged_stat_sticks_spec.lua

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
  "Phase 4 models and authorities loaded")

local UNM_FLAG = { unmeasured = true }
local RANGED_SS_MODE = { unmeasured = UNM_FLAG.unmeasured, rangedStatStick = true }
local THROWN_SS_MODE = { unmeasured = UNM_FLAG.unmeasured, thrownStatStick = true }
local HUNTER_MODELED_MODE = { unmeasured = UNM_FLAG.unmeasured, modeledWeapon = true }
local TANK_RSS_MODE = { am1 = true, unmeasured = UNM_FLAG.unmeasured, rangedStatStick = true }
local THREAT_RSS_MODE = { rangedStatStick = true }
local THREAT_MW_MODE = { modeledWeapon = true }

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

local function physSpec(class, wk, ctx, lv, tree, specName)
  return {
    class = class, weightsKey = wk, context = ctx or "dungeon", level = lv or 60,
    role = "melee", clientRole = "DAMAGER", profileSource = "talents",
    talentTree = tree or wk, name = specName,
    order = V.classRoleOrder(class, "melee"),
  }
end

local function tankTotals(lv, ws, opts)
  local lvl = lv or 60
  local o = opts or {}
  return {
    level = lvl, pool = 2500, regenCasting = 10,
    tank = {
      hpMax = o.hpMax or 5200, armor = o.armor or 6500, defense = o.defense or 380,
      dodge = o.dodge or 10, parry = o.parry or 10, blockChance = o.blockChance or 15,
      blockValue = o.blockValue or 140, hpPerStamina = 15, level = lvl,
      spellPower = o.spellPower or 0, bonusHealing = 0, hit = o.hit or 3,
      weaponSpeed = ws or 2.0,
    },
    threat = {
      attackPower = o.attackPower or 700, strength = o.strength or 220,
      weaponDps = o.weaponDps or 45, weaponSpeed = ws or 2.0,
      crit = o.crit or 10, hit = o.hit or 3, expertise = o.expertise or 0,
      blockValue = o.blockValue or 140, level = lvl,
    },
  }
end

local function physTotals(opts)
  local o = opts or {}
  return {
    level = o.level or 60, pool = 0, regenCasting = 0,
    physical = {
      attackPower = o.attackPower or 900,
      weaponDps = o.weaponDps or 50,
      weaponSpeed = o.weaponSpeed or 2.6,
      ohWeaponDps = o.ohWeaponDps or 38,
      ohWeaponSpeed = o.ohWeaponSpeed or 1.8,
      ammoDps = o.ammoDps,
      crit = o.crit or 20,
      hit = o.hit or 5,
      expertise = o.expertise or 0,
      haste = o.haste or 0,
      level = o.level or 60,
    },
  }
end

local function casterTotals(lv)
  return {
    level = lv or 60, pool = 4500, regenCasting = 35,
    caster = { spellPower = 260, crit = 14, hit = 5, haste = 0, intellect = 260, spirit = 160, mp5 = 15, manaMax = 4500, level = lv or 60 },
  }
end

local function healerTotals(lv)
  return {
    level = lv or 60, pool = 4500, regenCasting = 45,
    healer = { healing = 400, spellPower = 120, crit = 12, haste = 0, intellect = 260, spirit = 220, mp5 = 25, manaMax = 4500, level = lv or 60 },
  }
end

local function makeRangedLines(name, typeLine, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local lines = {
    name,
    "Binds when picked up",
    typeLine,
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do
    lines[#lines + 1] = select(i, ...)
  end
  return lines
end

local function makeBowLines(name, minD, maxD, speed, ...)
  return makeRangedLines(name, "Ranged  Bow", minD, maxD, speed, ...)
end

local function makeGunLines(name, minD, maxD, speed, ...)
  return makeRangedLines(name, "Ranged  Gun", minD, maxD, speed, ...)
end

local function makeCrossbowLines(name, minD, maxD, speed, ...)
  return makeRangedLines(name, "Ranged  Crossbow", minD, maxD, speed, ...)
end

local function makeThrownLines(name, typeLine, minD, maxD, speed, ...)
  return makeRangedLines(name, typeLine or "Ranged  Thrown", minD, maxD, speed, ...)
end

local function makeWandLines(name, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local lines = {
    name, "Binds when equipped", "Ranged  Wand",
    string.format("%d - %d Arcane Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do lines[#lines + 1] = select(i, ...) end
  return lines
end

local function make1HLines(name, slotLine, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local lines = {
    name, "Binds when picked up", slotLine .. "  Sword",
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do lines[#lines + 1] = select(i, ...) end
  return lines
end

local function make2HLines(name, minD, maxD, speed, ...)
  local dps = ((minD + maxD) / 2) / speed
  local lines = {
    name, "Binds when picked up", "Two-Hand  Sword",
    string.format("%d - %d Damage", minD, maxD),
    string.format("Speed %.2f", speed),
    string.format("(%.1f damage per second)", dps),
  }
  for i = 1, select("#", ...) do lines[#lines + 1] = select(i, ...) end
  return lines
end

local function findSwap(res, slot)
  if type(res) ~= "table" or type(res.swaps) ~= "table" then return nil end
  for _, sw in ipairs(res.swaps) do
    if sw.equipSlot == slot then return sw end
  end
  return nil
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. REAL TOOLTIP SHAPES & PARSER VERIFICATION (Trap #1)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- Pin each ranged family individually (both combined and split Damage/Speed lines).
  local familyCases = {
    {
      label = "Bow (combined dmg/speed)",
      fam = "bow",
      lines = { "Heartstriker", "Binds when picked up", "Ranged  Bow", "80 - 150 Damage  Speed 2.60", "(44.23 damage per second)", "+9 Stamina", "+24 Attack Power" },
      wantDps = 44.23, wantSpeed = 2.60, wantStat = "AttackPower", wantVal = 24,
    },
    {
      label = "Bow (split dmg/speed)",
      fam = "bow",
      lines = makeBowLines("Satyr's Bow", 55, 103, 2.40, "+3 Agility", "Equip: +14 Ranged Attack Power.", "Equip: Improves your chance to hit by 1%."),
      wantDps = 32.9, wantSpeed = 2.40, wantStat = "RangedAttackPower", wantVal = 14,
    },
    {
      label = "Gun (combined dmg/speed)",
      fam = "gun",
      lines = { "Core Marksman Rifle", "Binds when equipped", "Ranged  Gun", "64 - 120 Damage  Speed 2.50", "(36.80 damage per second)", "+6 Agility", "Equip: Improves your chance to hit by 1%." },
      wantDps = 36.80, wantSpeed = 2.50, wantStat = "Hit", wantVal = 10,
    },
    {
      label = "Crossbow (combined dmg/speed)",
      fam = "crossbow",
      lines = { "Fahrad's Reloading Repeater", "Binds when picked up", "Ranged  Crossbow", "75 - 140 Damage  Speed 3.20", "(33.59 damage per second)", "+8 Agility", "+6 Stamina" },
      wantDps = 33.59, wantSpeed = 3.20, wantStat = "Agility", wantVal = 8,
    },
    {
      label = "Thrown (Thrown  Thrown)",
      fam = "thrown",
      lines = { "Wicked Throwing Dagger", "Thrown  Thrown", "50 - 90 Damage  Speed 1.80", "(38.89 damage per second)", "+6 Agility" },
      wantDps = 38.89, wantSpeed = 1.80, wantStat = "Agility", wantVal = 6,
    },
  }
  for _, c in ipairs(familyCases) do
    local wSlot, wFam = V.weaponType(c.lines)
    eq(wSlot, "ranged", "1a. weaponType slot for " .. c.label)
    eq(wFam, c.fam, "1a. weaponType family for " .. c.label)

    local wsl = V.weaponStatLines(c.lines)
    local st, sup = V.statTable(wsl, "candidate")
    local wn = V.weaponNumbers(c.lines)
    check(sup == nil, "1a. " .. c.label .. " has no suppression (got " .. tostring(sup) .. ")")
    check(type(wn) == "table" and near(wn.dps, c.wantDps, 0.15) and near(wn.speed, c.wantSpeed, 0.01),
      "1a. " .. c.label .. " weaponNumbers yields dps/speed")
    check(type(st) == "table" and st.RangedDps == nil and st[c.wantStat] == c.wantVal,
      "1a. " .. c.label .. " statTable emits carried stat without RangedDps")
  end

  -- Scopes, Use: effects, and procs stay suppressed / flagged by parser
  local suppressedLines = {
    { label = "Scope (+7 Damage)",            line = "Scope (+7 Damage)" },
    { label = "Scope (+3% Hit)",              line = "Scope (+3% Hit)" },
    { label = "Colored Scope (+7 Damage)",    line = "|cff00ff00Scope (+7 Damage)|r" },
    { label = "Biznicks Accurascope",         line = "Biznicks 247x128 Accurascope" },
    { label = "Use: +50 AP for 20 sec",       line = "Use: Increases attack power by 50 for 20 sec." },
    { label = "Numeric proc",                 line = "Chance on hit: Deals 45 shadow damage." },
  }
  for _, c in ipairs(suppressedLines) do
    local lines = makeBowLines("Bad Bow", 60, 100, 2.60, "+8 Agility", c.line)
    local _, sup = V.statTable(V.weaponStatLines(lines), "candidate")
    check(sup ~= nil, "1b. " .. c.label .. " suppresses via Verdict.statTable")
  end
  check(V.weaponOnHit("Chance on hit: Sends a shadowy bolt at the enemy.") == true,
    "1b. Digit-less Chance on hit line is caught by Verdict.weaponOnHit")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. PHYSICAL AUTHORITY — BOW / GUN / CROSSBOW / THROWN FOR WARRIOR & ROGUE
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 2a. Complete ownership matrix across all 4 authorities and all 5 slot words
  local physCases = {
    { spec = physSpec("WARRIOR", "arms"),          bow = true,  gun = true,  crossbow = true,  thrown = true,  ranged = false, label = "WARRIOR arms" },
    { spec = physSpec("WARRIOR", "fury"),          bow = true,  gun = true,  crossbow = true,  thrown = true,  ranged = false, label = "WARRIOR fury" },
    { spec = physSpec("ROGUE",   "assassination"), bow = true,  gun = true,  crossbow = true,  thrown = true,  ranged = false, label = "ROGUE assassination" },
    { spec = physSpec("ROGUE",   "combat"),        bow = true,  gun = true,  crossbow = true,  thrown = true,  ranged = false, label = "ROGUE combat" },
    { spec = physSpec("ROGUE",   "subtlety"),      bow = true,  gun = true,  crossbow = true,  thrown = true,  ranged = false, label = "ROGUE subtlety" },
    { spec = physSpec("HUNTER",  "beast_mastery"), bow = true,  gun = true,  crossbow = true,  thrown = false, ranged = true,  label = "HUNTER bm" },
    { spec = physSpec("HUNTER",  "marksmanship"),  bow = true,  gun = true,  crossbow = true,  thrown = false, ranged = true,  label = "HUNTER mm" },
    { spec = physSpec("HUNTER",  "survival"),      bow = true,  gun = true,  crossbow = true,  thrown = true,  ranged = false, label = "HUNTER sv" },
    { spec = physSpec("PALADIN", "ret"),           bow = false, gun = false, crossbow = false, thrown = false, ranged = false, label = "PALADIN ret" },
    { spec = physSpec("SHAMAN",  "enhancement"),   bow = false, gun = false, crossbow = false, thrown = false, ranged = false, label = "SHAMAN enhancement" },
    { spec = physSpec("DRUID",   "feral_cat"),     bow = false, gun = false, crossbow = false, thrown = false, ranged = false, label = "DRUID feral_cat" },
  }
  for _, c in ipairs(physCases) do
    for _, sw in ipairs({ "bow", "gun", "crossbow", "thrown", "ranged" }) do
      eq(PA.owns(c.spec, sw), c[sw], "2a. PA.owns(" .. c.label .. ", '" .. sw .. "')")
    end
  end

  -- Caster & Healer authorities NEVER own bow / gun / crossbow / thrown / ranged
  local nonPhysSpecs = {
    { auth = CAuth, name = "CA", spec = casterSpec("MAGE", "fire", "dungeon", 60, "Fire") },
    { auth = CAuth, name = "CA", spec = casterSpec("WARLOCK", "destruction", "dungeon", 60, "Destruction") },
    { auth = CAuth, name = "CA", spec = casterSpec("PRIEST", "shadow", "dungeon", 60, "Shadow") },
    { auth = HAuth, name = "HA", spec = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy") },
    { auth = HAuth, name = "HA", spec = healerSpec("PALADIN", "holy", "dungeon", 60, "Holy") },
    { auth = HAuth, name = "HA", spec = healerSpec("DRUID", "resto", "dungeon", 60, "Restoration") },
  }
  for _, c in ipairs(nonPhysSpecs) do
    for _, sw in ipairs({ "bow", "gun", "crossbow", "thrown", "ranged" }) do
      eq(c.auth.owns(c.spec, sw), false, "2a. " .. c.name .. ".owns(" .. c.spec.class .. " " .. c.spec.weightsKey .. ", '" .. sw .. "') == false")
    end
  end

  -- 2b. Physical.wordClass ZERO != REFUSED & zero leakage into Hunter
  local spArms   = physSpec("WARRIOR", "arms",          "dungeon", 60, "Arms",          "Arms")
  local spFury   = physSpec("WARRIOR", "fury",          "dungeon", 60, "Fury",          "Fury")
  local spAssas  = physSpec("ROGUE",   "assassination", "dungeon", 60, "Assassination", "Assassination")
  local spCombat = physSpec("ROGUE",   "combat",        "dungeon", 60, "Combat",        "Combat")
  local spSub    = physSpec("ROGUE",   "subtlety",      "dungeon", 60, "Subtlety",      "Subtlety")
  local spHunter = physSpec("HUNTER",  "marksmanship",  "dungeon", 60, "Marksmanship",  "Marksmanship")
  local totPhys  = physTotals({ attackPower = 900, weaponDps = 50, weaponSpeed = 2.6 })

  for _, sp in ipairs({ spArms, spFury, spAssas, spCombat, spSub }) do
    local prof = P.profileFor(sp)
    for _, mode in ipairs({ RANGED_SS_MODE, THROWN_SS_MODE }) do
      eq(P.wordClass("WeaponDps",   prof, mode), "zero",       "2b. " .. sp.weightsKey .. " WeaponDps == zero")
      eq(P.wordClass("RangedDps",   prof, mode), "zero",       "2b. " .. sp.weightsKey .. " RangedDps == zero")
      eq(P.wordClass("WeaponSpeed", prof, mode), "zero",       "2b. " .. sp.weightsKey .. " WeaponSpeed == zero")
      eq(P.wordClass("WeaponSkill", prof, mode), "unmeasured", "2b. " .. sp.weightsKey .. " WeaponSkill == unmeasured (C1-12)")
      eq(P.wordClass("WandDps",     prof, mode), "refused",    "2b. " .. sp.weightsKey .. " WandDps == refused")
      eq(P.wordClass("Frobnitz",    prof, mode), "refused",    "2b. " .. sp.weightsKey .. " Frobnitz == refused")
      eq(P.wordClass("Agility",     prof, mode), "priced",     "2b. " .. sp.weightsKey .. " Agility == priced")
      eq(P.wordClass("RangedAttackPower", prof, mode), "unmeasured", "2b. " .. sp.weightsKey .. " RAP == unmeasured")
    end
  end

  local profHunter = P.profileFor(spHunter)
  eq(P.wordClass("WeaponDps",   profHunter, HUNTER_MODELED_MODE), "priced",  "2b. Hunter modeled WeaponDps == priced")
  eq(P.wordClass("RangedDps",   profHunter, HUNTER_MODELED_MODE), "priced",  "2b. Hunter modeled RangedDps == priced")
  eq(P.wordClass("WeaponSpeed", profHunter, HUNTER_MODELED_MODE), "priced",  "2b. Hunter modeled WeaponSpeed == priced")
  eq(P.wordClass("WeaponDps",   profHunter, RANGED_SS_MODE),      "refused", "2b. Hunter WeaponDps NOT zeroed under rangedStatStick")
  eq(P.wordClass("RangedDps",   profHunter, RANGED_SS_MODE),      "refused", "2b. Hunter RangedDps NOT zeroed under rangedStatStick")
  eq(P.wordClass("WeaponSpeed", profHunter, RANGED_SS_MODE),      "refused", "2b. Hunter WeaponSpeed NOT zeroed under rangedStatStick")

  -- 2c. End-to-end compareWeapon + evaluate for Bow / Gun / Crossbow across Arms, Fury, Assassination, Combat, Subtlety
  local familyBuilders = {
    { fam = "bow",      build = makeBowLines },
    { fam = "gun",      build = makeGunLines },
    { fam = "crossbow", build = makeCrossbowLines },
  }
  for _, fb in ipairs(familyBuilders) do
    local candBetterStatsLowerDps = fb.build("Stat " .. fb.fam, 40, 70, 2.40, "+12 Agility", "Equip: Improves your chance to hit by 1%.") -- 22.9 DPS
    local eqHigherDpsNoStats      = fb.build("Plain " .. fb.fam, 90, 150, 2.80) -- 42.9 DPS
    local eqHigherDpsSmallStat    = fb.build("SmallStat " .. fb.fam, 90, 150, 2.80, "+2 Agility")
    local eqSameStatsHigherDps    = fb.build("SameStat " .. fb.fam, 90, 150, 2.80, "+12 Agility", "Equip: Improves your chance to hit by 1%.")

    for _, sp in ipairs({ spArms, spFury, spAssas, spCombat, spSub }) do
      local vCW, rCW, dCW = V.compareWeapon(candBetterStatsLowerDps, eqHigherDpsNoStats, true, sp, true, nil, nil, totPhys)
      check(vCW == "UPGRADE" and type(dCW) == "table" and type(dCW.physicalAuthority) == "table"
          and dCW.physicalAuthority.upgrade == true and dCW.physicalAuthority.margin > 0,
        "2c. compareWeapon(" .. fb.fam .. ") " .. sp.weightsKey .. " +12 Agi/+1% Hit lower DPS -> UPGRADE: " .. fmt(vCW, rCW))

      local vEv, rEv, dEv = V.evaluate(V.weaponStatLines(candBetterStatsLowerDps), V.weaponStatLines(eqHigherDpsSmallStat), sp, nil, "ranged", totPhys)
      check(vEv == "UPGRADE" and type(dEv) == "table" and type(dEv.physicalAuthority) == "table"
          and dEv.physicalAuthority.upgrade == true,
        "2c. evaluate('ranged', " .. fb.fam .. ") " .. sp.weightsKey .. " -> UPGRADE: " .. fmt(vEv, rEv))

      local vPure, rPure, dPure = V.compareWeapon(candBetterStatsLowerDps, eqSameStatsHigherDps, true, sp, true, nil, nil, totPhys)
      check(vPure == "NOT_UPGRADE" and type(dPure) == "table" and type(dPure.physicalAuthority) == "table"
          and near(dPure.physicalAuthority.margin, 0, 1e-9) and dPure.physicalAuthority.state == "neu",
        "2c. compareWeapon(" .. fb.fam .. ") " .. sp.weightsKey .. " pure DPS/speed diff -> 0% about even (not refused): " .. fmt(vPure, rPure))
    end
  end

  -- Verify Assassination Rogue melee dagger policy is STILL active on melee weapons!
  local sword1H = make1HLines("Fast Sword", "One-Hand", 60, 100, 2.2, "+10 Agility")
  local dagger1H = makeRangedLines("Fast Dagger", "One-Hand  Dagger", 40, 70, 1.8, "+5 Agility")
  local vAssasSword, rAssasSword = V.compareWeapon(sword1H, dagger1H, true, spAssas, true, nil, nil, totPhys)
  check(vAssasSword == "UNKNOWN" and tostring(rAssasSword):find("not a weapon Assassination uses", 1, true) ~= nil,
    "2c. Assassination Rogue STILL refuses melee Sword while allowing slot-18 Bows/Guns/Crossbows: " .. fmt(vAssasSword, rAssasSword))

  -- 2d. Hunter stays modeled on Bow / Gun / Crossbow AND cross-family Bow <-> Gun
  local totHunter = physTotals({ attackPower = 900, weaponDps = 40, weaponSpeed = 2.6, ammoDps = 17.5 })
  local bowHiDps = makeBowLines("Hi DPS Bow", 90, 150, 2.80, "+6 Agility")
  local bowLoDps = makeBowLines("Lo DPS Bow", 45, 75,  2.80, "+6 Agility")
  local gunHiDps = makeGunLines("Hi DPS Gun", 90, 150, 2.80, "+6 Agility")
  local vHB, rHB, dHB = V.compareWeapon(bowHiDps, bowLoDps, true, spHunter, true, nil, nil, totHunter)
  local vHG, rHG, dHG = V.compareWeapon(gunHiDps, bowLoDps, true, spHunter, true, nil, nil, totHunter)
  check(vHB == "UPGRADE" and type(dHB) == "table" and type(dHB.physicalAuthority) == "table"
      and dHB.physicalAuthority.margin > 0.10,
    "2d. Hunter Bow vs Bow stays modeled (higher DPS = big UPGRADE): " .. fmt(vHB, rHB))
  check(vHG == "UPGRADE" and type(dHG) == "table" and type(dHG.physicalAuthority) == "table"
      and dHG.physicalAuthority.margin > 0.10,
    "2d. Hunter Gun vs Bow stays modeled cross-family: " .. fmt(vHG, rHG))

  -- 2e. Fences: Cross-family, Scopes, Procs, Use:, WeaponSkill, unknown word stay refused / off-authority
  local bowPlain = makeBowLines("Plain Bow", 60, 100, 2.60, "+6 Agility")
  local gunBetter = makeGunLines("Better Gun", 70, 110, 2.60, "+18 Agility")
  local xbowBetter = makeCrossbowLines("Better Xbow", 70, 110, 2.80, "+18 Agility")
  local thrownBetter = makeThrownLines("Better Thrown", "Ranged  Thrown", 40, 60, 1.80, "+18 Agility")
  local wandRef = makeWandLines("Wand Ref", 40, 60, 1.50, "+12 Intellect")
  local relicRef = { "Relic Ref", "Relic  Totem", "+12 Agility" }

  for _, sp in ipairs({ spArms, spCombat }) do
    for _, pair in ipairs({
      { name = "Bow vs Gun",      c = gunBetter,    e = bowPlain },
      { name = "Bow vs Crossbow", c = xbowBetter,   e = bowPlain },
      { name = "Gun vs Crossbow", c = xbowBetter,   e = gunBetter },
      { name = "Bow vs Thrown",   c = thrownBetter, e = bowPlain },
      { name = "Bow vs Wand",     c = bowPlain,     e = wandRef },
      { name = "Gun vs Relic",    c = gunBetter,    e = relicRef },
    }) do
      local _, _, dCW = V.compareWeapon(pair.c, pair.e, true, sp, true, nil, nil, totPhys)
      local _, _, dEv = V.evaluate(pair.c, pair.e, sp, nil, "ranged", totPhys)
      check((dCW == nil or dCW.physicalAuthority == nil) and (dEv == nil or dEv.physicalAuthority == nil),
        "2e. Cross-family " .. pair.name .. " stays off physicalAuthority for " .. sp.weightsKey)
    end
  end

  local scopedBow = makeBowLines("Scoped Bow", 60, 100, 2.60, "+18 Agility", "Scope (+7 Damage)")
  local procBow   = makeBowLines("Proc Bow",   60, 100, 2.60, "+18 Agility", "Chance on hit: Deals 45 shadow damage.")
  local procBowND = makeBowLines("Proc Bow 2", 60, 100, 2.60, "+18 Agility", "Chance on hit: Sends a shadowy bolt at the enemy.")
  local useGun    = makeGunLines("Use Gun",    60, 100, 2.60, "+18 Agility", "Use: Increases attack power by 50 for 20 sec.")
  local skillBow  = makeBowLines("Skill Bow",  60, 100, 2.60, "+18 Agility", "Equip: Increased Bows +5.")
  local unkBow    = makeBowLines("Unk Bow",    60, 100, 2.60, "+18 Agility", "+5 Frobnitz")

  for _, item in ipairs({
    { name = "Scoped Bow",      c = scopedBow, e = bowPlain },
    { name = "Numeric Proc",    c = procBow,   e = bowPlain },
    { name = "Digit-less Proc", c = procBowND, e = bowPlain },
    { name = "Use: Gun",        c = useGun,    e = gunBetter },
    { name = "WeaponSkill Bow", c = skillBow,  e = bowPlain },
    { name = "Unknown-word",    c = unkBow,    e = bowPlain },
  }) do
    local _, _, dBad = V.compareWeapon(item.c, item.e, true, spArms, true, nil, nil, totPhys)
    check(dBad == nil or dBad.physicalAuthority == nil,
      "2e. " .. item.name .. " stays refused / off physicalAuthority")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. TANK AUTHORITY — PROT WARRIOR THROWN + BOW / GUN / CROSSBOW
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 3a. Ownership matrix across all 8 tank specs and all 5 slot words
  local tankCases = {
    { spec = tankSpec("WARRIOR", "prot"),                 want = true,  label = "WARRIOR prot" },
    { spec = tankSpec("WARRIOR", "prot_defensive"),       want = true,  label = "WARRIOR prot_defensive" },
    { spec = tankSpec("WARRIOR", "prot_offensive"),       want = true,  label = "WARRIOR prot_offensive" },
    { spec = tankSpec("PALADIN", "prot"),                 want = false, label = "PALADIN prot" },
    { spec = tankSpec("PALADIN", "prot_defensive"),       want = false, label = "PALADIN prot_defensive" },
    { spec = tankSpec("PALADIN", "prot_offensive"),       want = false, label = "PALADIN prot_offensive" },
    { spec = tankSpec("DRUID",   "feral_bear"),           want = false, label = "DRUID feral_bear" },
    { spec = tankSpec("DRUID",   "feral_bear_offensive"), want = false, label = "DRUID feral_bear_offensive" },
  }
  for _, c in ipairs(tankCases) do
    for _, sw in ipairs({ "bow", "gun", "crossbow", "thrown" }) do
      eq(TA.owns(c.spec, sw), c.want, "3a. TA.owns(" .. c.label .. ", '" .. sw .. "')")
    end
    eq(TA.owns(c.spec, "ranged"), false, "3a. TA.owns(" .. c.label .. ", 'ranged') == false")
    eq(TA.owns(c.spec, "wand"),   false, "3a. TA.owns(" .. c.label .. ", 'wand') == false")
  end

  -- 3b. Tank.wordClass & Threat.wordClass ZERO != REFUSED & non-leakage
  local spProtBal = tankSpec("WARRIOR", "prot", "balanced", "dungeon", 60)
  local spProtDef = tankSpec("WARRIOR", "prot_defensive", "defensive", "dungeon", 60)
  local spProtOff = tankSpec("WARRIOR", "prot_offensive", "offensive", "dungeon", 60)
  local spPalProt = tankSpec("PALADIN", "prot", "balanced", "dungeon", 60)
  local spBear    = tankSpec("DRUID",   "feral_bear", "balanced", "dungeon", 60)
  local totTank   = tankTotals(60, 2.0)

  -- Prot Warrior zeroes WeaponDps / RangedDps / WeaponSpeed on BOTH axes under rangedStatStick
  for _, w in ipairs({ "WeaponDps", "RangedDps", "WeaponSpeed" }) do
    eq(Tank.wordClass(w, spProtBal, 60, TANK_RSS_MODE),     "zero", "3b. Prot Warrior Tank.wordClass(" .. w .. ", rss) == zero")
    eq(Threat.wordClass(w, 60, spProtBal, THREAT_RSS_MODE), "zero", "3b. Prot Warrior Threat.wordClass(" .. w .. ", rss) == zero")
  end
  -- WeaponSkill & unknown stay refused on BOTH axes; Haste stays refused on Threat (Tank/Threat seam difference)
  eq(Tank.wordClass("WeaponSkill", spProtBal, 60, TANK_RSS_MODE),       nil,       "3b. Prot Warrior Tank WeaponSkill == nil (refused)")
  eq(Threat.wordClass("WeaponSkill", 60, spProtBal, THREAT_RSS_MODE),   "refused", "3b. Prot Warrior Threat WeaponSkill == refused")
  eq(Tank.wordClass("Frobnitz", spProtBal, 60, TANK_RSS_MODE),          nil,       "3b. Prot Warrior Tank Frobnitz == nil (refused)")
  eq(Threat.wordClass("Frobnitz", 60, spProtBal, THREAT_RSS_MODE),      "refused", "3b. Prot Warrior Threat Frobnitz == refused")
  eq(Threat.wordClass("Haste", 60, spProtBal, THREAT_RSS_MODE),         "refused", "3b. Prot Warrior Threat Haste stays refused")
  eq(Tank.wordClass("RangedAttackPower", spProtBal, 60, TANK_RSS_MODE), "zero",    "3b. Prot Warrior Tank RAP == zero (AM1)")
  eq(Threat.wordClass("RangedAttackPower", 60, spProtBal, THREAT_RSS_MODE), "zero","3b. Prot Warrior Threat RAP == zero (AM1)")

  -- Zero leakage: Prot Warrior modeled 1H STILL prices WeaponDps/WeaponSpeed on Threat
  eq(Threat.wordClass("WeaponDps",   60, spProtBal, THREAT_MW_MODE), "priced", "3b. Prot Warrior modeled 1H WeaponDps stays priced on Threat")
  eq(Threat.wordClass("WeaponSpeed", 60, spProtBal, THREAT_MW_MODE), "priced", "3b. Prot Warrior modeled 1H WeaponSpeed stays priced on Threat")

  -- Zero leakage: Prot Paladin & Bear Druid NEVER zero WeaponDps/RangedDps/WeaponSpeed under rangedStatStick
  for _, sp in ipairs({ spPalProt, spBear }) do
    for _, w in ipairs({ "WeaponDps", "RangedDps", "WeaponSpeed" }) do
      eq(Tank.wordClass(w, sp, 60, TANK_RSS_MODE),     nil,       "3b. " .. sp.class .. " Tank " .. w .. " NOT zeroed under rss")
      eq(Threat.wordClass(w, 60, sp, THREAT_RSS_MODE), "refused", "3b. " .. sp.class .. " Threat " .. w .. " NOT zeroed under rss")
    end
  end

  -- 3c. End-to-end compareWeapon + evaluate for Prot Warrior across all 4 families
  local protFamilies = {
    { fam = "bow",      build = makeBowLines },
    { fam = "gun",      build = makeGunLines },
    { fam = "crossbow", build = makeCrossbowLines },
    { fam = "thrown",   build = function(n, lo, hi, sp, ...) return makeThrownLines(n, "Ranged  Thrown", lo, hi, sp, ...) end },
  }
  for _, pf in ipairs(protFamilies) do
    local candTankStats = pf.build("Tank " .. pf.fam, 30, 50, 2.40, "+12 Stamina", "+10 Strength", "Equip: Increases defense rating by 8.") -- lower DPS
    local eqHighDpsZero = pf.build("Plain " .. pf.fam, 90, 150, 2.80) -- higher DPS, no stats
    local eqHighDpsSmall = pf.build("Small " .. pf.fam, 90, 150, 2.80, "+2 Stamina")
    local eqSameStatsHi = pf.build("Same " .. pf.fam, 90, 150, 2.80, "+12 Stamina", "+10 Strength", "Equip: Increases defense rating by 8.")

    local vCW, rCW, dCW = V.compareWeapon(candTankStats, eqHighDpsZero, true, spProtBal, true, nil, nil, totTank)
    check(vCW == "UPGRADE" and type(dCW) == "table" and type(dCW.tankAuthority) == "table"
        and dCW.tankAuthority.upgrade == true and dCW.tankAuthority.survival.margin > 0
        and dCW.tankAuthority.threat.margin > 0,
      "3c. Prot Warrior compareWeapon(" .. pf.fam .. ") tank stats / lower DPS -> UPGRADE: " .. fmt(vCW, rCW))

    local vEv, rEv, dEv = V.evaluate(V.weaponStatLines(candTankStats), V.weaponStatLines(eqHighDpsSmall), spProtBal, nil, "ranged", totTank)
    check(vEv == "UPGRADE" and type(dEv) == "table" and type(dEv.tankAuthority) == "table"
        and dEv.tankAuthority.upgrade == true,
      "3c. Prot Warrior evaluate('ranged', " .. pf.fam .. ") -> UPGRADE: " .. fmt(vEv, rEv))

    local vPure, rPure, dPure = V.compareWeapon(candTankStats, eqSameStatsHi, true, spProtBal, true, nil, nil, totTank)
    check(vPure == "NOT_UPGRADE" and type(dPure) == "table" and type(dPure.tankAuthority) == "table"
        and near(dPure.tankAuthority.survival.margin, 0, 1e-9)
        and near(dPure.tankAuthority.threat.margin, 0, 1e-9),
      "3c. Prot Warrior compareWeapon(" .. pf.fam .. ") pure DPS/speed diff -> 0%/0% about even: " .. fmt(vPure, rPure))
  end

  -- Prot Warrior Satyr's Bow (+3 Agi, +14 RAP, +1% Hit) vs plain bow: judges cleanly (RAP is AM1 zero)
  local satyrBow = makeBowLines("Satyr's Bow", 55, 103, 2.40, "+3 Agility", "Equip: +14 Ranged Attack Power.", "Equip: Improves your chance to hit by 1%.")
  local plainBow = makeBowLines("Plain Bow",   70, 120, 2.60)
  local vSat, rSat, dSat = V.compareWeapon(satyrBow, plainBow, true, spProtOff, true, nil, nil, totTank)
  check(vSat == "UPGRADE" and type(dSat) == "table" and type(dSat.tankAuthority) == "table"
      and dSat.tankAuthority.threat.margin > 0,
    "3c. Prot Warrior (offensive) Satyr's Bow (+3 Agi/+14 RAP/+1% Hit) -> UPGRADE (RAP declared zero): " .. fmt(vSat, rSat))

  -- Prot Warrior defensive posture: pure threat gain (+2% Hit, no survival) vs survival gain (+15 Stamina)
  local survGun = makeGunLines("Surv Gun", 40, 70, 2.50, "+15 Stamina", "+100 Armor")
  local vDefSurv, _, dDefSurv = V.compareWeapon(survGun, makeGunLines("Plain Gun", 80, 120, 2.50), true, spProtDef, true, nil, nil, totTank)
  check(vDefSurv == "UPGRADE" and type(dDefSurv) == "table" and type(dDefSurv.tankAuthority) == "table"
      and dDefSurv.tankAuthority.survival.margin > 0,
    "3c. Prot Warrior (defensive) Gun with +15 Sta/+100 Armor -> UPGRADE via tankAuthority")

  -- Prot Warrior cross-family, scope, WeaponSkill, and Haste (Threat-refused) fences
  local bowP = makeBowLines("Bow P", 50, 90, 2.60, "+6 Stamina")
  local gunP = makeGunLines("Gun P", 50, 90, 2.60, "+15 Stamina")
  local thP  = makeThrownLines("Thrown P", "Ranged  Thrown", 30, 50, 1.80, "+15 Stamina")
  local _, _, dProtBG = V.compareWeapon(gunP, bowP, true, spProtBal, true, nil, nil, totTank)
  local _, _, dProtTB = V.compareWeapon(thP,  bowP, true, spProtBal, true, nil, nil, totTank)
  local _, _, dProtSc = V.compareWeapon(makeBowLines("Scoped", 50, 90, 2.60, "+15 Stamina", "Scope (+7 Damage)"), bowP, true, spProtBal, true, nil, nil, totTank)
  local _, _, dProtSk = V.compareWeapon(makeBowLines("Skill",  50, 90, 2.60, "+15 Stamina", "Equip: Increased Bows +5."), bowP, true, spProtBal, true, nil, nil, totTank)
  local _, _, dProtHa = V.compareWeapon(makeBowLines("Haste",  50, 90, 2.60, "+15 Stamina", "Equip: Increases haste rating by 10."), bowP, true, spProtBal, true, nil, nil, totTank)
  check(dProtBG == nil or dProtBG.tankAuthority == nil, "3c. Prot Warrior Bow vs Gun stays off tankAuthority")
  check(dProtTB == nil or dProtTB.tankAuthority == nil, "3c. Prot Warrior Thrown vs Bow stays off tankAuthority")
  check(dProtSc == nil or dProtSc.tankAuthority == nil, "3c. Prot Warrior Scoped Bow stays refused / off tankAuthority")
  check(dProtSk == nil or dProtSk.tankAuthority == nil, "3c. Prot Warrior +WeaponSkill Bow stays refused / off tankAuthority")
  check(dProtHa == nil or dProtHa.tankAuthority == nil, "3c. Prot Warrior +Haste Bow falls back (Threat refuses Haste)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. DOMINANCE COMPOSITION (Physical & Tank — Zeroed Ranged Words vs Armor)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local totPhys = physTotals({ attackPower = 900, weaponDps = 50, weaponSpeed = 2.6 })
  local spArms  = physSpec("WARRIOR", "arms",   "dungeon", 60, "Arms")
  local spRogue = physSpec("ROGUE",   "combat", "dungeon", 60, "Combat")

  for _, sw in ipairs({ "bow", "gun", "crossbow", "thrown" }) do
    for _, sp in ipairs({ spArms, spRogue }) do
      local tokDom, _, detDom = PA.decide(
        { Agility = 1, WeaponDps = 10, RangedDps = 10, WeaponSpeed = 1.5, Armor = 10 },
        { Agility = 0, WeaponDps = 55, RangedDps = 55, WeaponSpeed = 2.9, Armor = 10 },
        sp, totPhys, sw
      )
      check(tokDom == "UPGRADE" and type(detDom) == "table" and detDom.physicalAuthority.dominance == "upgrade",
        "4a. Physical " .. sp.weightsKey .. " (" .. sw .. ") +1 Agi losing WeaponDps/RangedDps/WeaponSpeed -> dominance UPGRADE")

      local tokArm, _, detArm = PA.decide(
        { Agility = 1, WeaponDps = 10, RangedDps = 10, WeaponSpeed = 1.5, Armor = 9 },
        { Agility = 0, WeaponDps = 55, RangedDps = 55, WeaponSpeed = 2.9, Armor = 10 },
        sp, totPhys, sw
      )
      check(tokArm == "NOT_UPGRADE" and type(detArm) == "table" and detArm.physicalAuthority.dominance == nil,
        "4a. Physical " .. sp.weightsKey .. " (" .. sw .. ") -1 Armor blocks dominance")
    end
  end

  -- Prot Warrior dominance composition across bow / gun / crossbow / thrown
  local spProtBal = tankSpec("WARRIOR", "prot", "balanced", "dungeon", 60)
  local totTank   = tankTotals(60, 2.0)
  for _, sw in ipairs({ "bow", "gun", "crossbow", "thrown" }) do
    local tokDom, _, detDom = TA.decide(
      { Stamina = 1, Strength = 1, WeaponDps = 10, RangedDps = 10, WeaponSpeed = 1.5, Armor = 50 },
      { Stamina = 0, Strength = 0, WeaponDps = 55, RangedDps = 55, WeaponSpeed = 2.9, Armor = 50 },
      spProtBal, totTank, sw
    )
    check(tokDom == "UPGRADE" and type(detDom) == "table" and detDom.tankAuthority.dominance == "upgrade",
      "4b. Prot Warrior (" .. sw .. ") +1 Sta/+1 Str losing WeaponDps/RangedDps/WeaponSpeed -> dominance UPGRADE")

    local tokArm, _, detArm = TA.decide(
      { Stamina = 1, Strength = 1, WeaponDps = 10, RangedDps = 10, WeaponSpeed = 1.5, Armor = 49 },
      { Stamina = 0, Strength = 0, WeaponDps = 55, RangedDps = 55, WeaponSpeed = 2.9, Armor = 50 },
      spProtBal, totTank, sw
    )
    check(tokArm == "NOT_UPGRADE" and type(detArm) == "table" and detArm.tankAuthority.dominance == nil,
      "4b. Prot Warrior (" .. sw .. ") -1 Armor blocks dominance")
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. BEST IN BAGS (BestSet.lua — Slot-18 Unlock, Same-Family & Delta Isolation)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local totPhys = physTotals({ attackPower = 900, weaponDps = 50, weaponSpeed = 2.6, ohWeaponDps = 38, ohWeaponSpeed = 1.8 })
  local totTank = tankTotals(60, 2.0)

  local worn2H = {
    id = 50001, name = "Worn 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Worn 2H", 160, 240, 3.2, "+15 Strength"),
  }
  local worn1HMH = {
    id = 50002, name = "Worn 1H MH", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Worn 1H MH", "One-Hand", 76, 104, 2.0, "+10 Strength"),
  }
  local worn1HOH = {
    id = 50003, name = "Worn 1H OH", equipLoc = "INVTYPE_WEAPONOFFHAND",
    lines = make1HLines("Worn 1H OH", "Off Hand", 60, 90, 1.8, "+8 Agility"),
  }
  local bagBetter1HMH = {
    id = 50004, name = "Better 1H MH", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Better 1H MH", "One-Hand", 95, 135, 2.0, "+15 Strength", "+10 Stamina"),
  }

  -- 5a. Physical (Arms, Fury, Assassination, Combat): Bow / Gun / Crossbow same-config unlock + cross-family rejection
  local familySets = {
    {
      fam = "bow",
      worn = { id = 50101, name = "Worn Bow", equipLoc = "INVTYPE_RANGED", lines = makeBowLines("Worn Bow", 90, 150, 2.8, "+4 Agility") },
      good = { id = 50102, name = "Better Stat Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true, lines = makeBowLines("Better Stat Bow", 30, 50, 2.4, "+16 Agility", "Equip: Improves your chance to hit by 1%.") },
      cross1 = { id = 50103, name = "Huge Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 3, canUse = true, lines = makeGunLines("Huge Gun", 90, 150, 2.6, "+40 Agility") },
      cross2 = { id = 50104, name = "Huge Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 4, canUse = true, lines = makeCrossbowLines("Huge Xbow", 90, 150, 2.8, "+40 Agility") },
      cross3 = { id = 50105, name = "Huge Thrown", equipLoc = "INVTYPE_THROWN", bag = 0, slot = 5, canUse = true, lines = makeThrownLines("Huge Thrown", "Ranged  Thrown", 60, 90, 1.8, "+40 Agility") },
      scoped = { id = 50106, name = "Scoped Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 6, canUse = true, lines = makeBowLines("Scoped Bow", 90, 150, 2.6, "+40 Agility", "Scope (+7 Damage)") },
      proc   = { id = 50107, name = "Proc Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 7, canUse = true, lines = makeBowLines("Proc Bow", 90, 150, 2.6, "+40 Agility", "Chance on hit: Sends a shadowy bolt at the enemy.") },
      skill  = { id = 50108, name = "Skill Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 8, canUse = true, lines = makeBowLines("Skill Bow", 90, 150, 2.6, "+40 Agility", "Equip: Increased Bows +5.") },
    },
    {
      fam = "gun",
      worn = { id = 50201, name = "Worn Gun", equipLoc = "INVTYPE_RANGEDRIGHT", lines = makeGunLines("Worn Gun", 90, 150, 2.8, "+4 Agility") },
      good = { id = 50202, name = "Better Stat Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 2, canUse = true, lines = makeGunLines("Better Stat Gun", 30, 50, 2.4, "+16 Agility", "Equip: Improves your chance to hit by 1%.") },
      cross1 = { id = 50203, name = "Huge Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 3, canUse = true, lines = makeBowLines("Huge Bow", 90, 150, 2.6, "+40 Agility") },
      cross2 = { id = 50204, name = "Huge Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 4, canUse = true, lines = makeCrossbowLines("Huge Xbow", 90, 150, 2.8, "+40 Agility") },
      cross3 = { id = 50205, name = "Huge Wand", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 5, canUse = true, lines = makeWandLines("Huge Wand", 40, 60, 1.5, "+40 Agility") },
      scoped = { id = 50206, name = "Scoped Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 6, canUse = true, lines = makeGunLines("Scoped Gun", 90, 150, 2.6, "+40 Agility", "Scope (+3% Hit)") },
      proc   = { id = 50207, name = "Use Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 7, canUse = true, lines = makeGunLines("Use Gun", 90, 150, 2.6, "+40 Agility", "Use: Increases attack power by 50 for 20 sec.") },
      skill  = { id = 50208, name = "Skill Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 8, canUse = true, lines = makeGunLines("Skill Gun", 90, 150, 2.6, "+40 Agility", "Equip: Increased Guns +5.") },
    },
    {
      fam = "crossbow",
      worn = { id = 50301, name = "Worn Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", lines = makeCrossbowLines("Worn Xbow", 90, 150, 3.0, "+4 Agility") },
      good = { id = 50302, name = "Better Stat Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 2, canUse = true, lines = makeCrossbowLines("Better Stat Xbow", 30, 50, 2.5, "+16 Agility", "Equip: Improves your chance to hit by 1%.") },
      cross1 = { id = 50303, name = "Huge Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 3, canUse = true, lines = makeBowLines("Huge Bow", 90, 150, 2.6, "+40 Agility") },
      cross2 = { id = 50304, name = "Huge Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 4, canUse = true, lines = makeGunLines("Huge Gun", 90, 150, 2.6, "+40 Agility") },
      cross3 = { id = 50305, name = "Huge Thrown", equipLoc = "INVTYPE_THROWN", bag = 0, slot = 5, canUse = true, lines = makeThrownLines("Huge Thrown", "Ranged  Thrown", 60, 90, 1.8, "+40 Agility") },
      scoped = { id = 50306, name = "Scoped Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 6, canUse = true, lines = makeCrossbowLines("Scoped Xbow", 90, 150, 3.0, "+40 Agility", "Scope (+7 Damage)") },
      proc   = { id = 50307, name = "Proc Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 7, canUse = true, lines = makeCrossbowLines("Proc Xbow", 90, 150, 3.0, "+40 Agility", "Chance on hit: Deals 45 shadow damage.") },
      skill  = { id = 50308, name = "Skill Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 8, canUse = true, lines = makeCrossbowLines("Skill Xbow", 90, 150, 3.0, "+40 Agility", "Equip: Increased Crossbows +5.") },
    },
  }

  local spArms   = physSpec("WARRIOR", "arms",          "dungeon", 60, "Arms")
  local spFury   = physSpec("WARRIOR", "fury",          "dungeon", 60, "Fury")
  local spAssas  = physSpec("ROGUE",   "assassination", "dungeon", 60, "Assassination", "Assassination")
  local spCombat = physSpec("ROGUE",   "combat",        "dungeon", 60, "Combat")

  for _, fs in ipairs(familySets) do
    local bags = { fs.good, fs.cross1, fs.cross2, fs.cross3, fs.scoped, fs.proc, fs.skill }
    for _, tc in ipairs({
      { sp = spArms,   worn = { [16] = worn2H,   [18] = fs.worn } },
      { sp = spFury,   worn = { [16] = worn1HMH, [17] = worn1HOH, [18] = fs.worn } },
      { sp = spAssas,  worn = { [16] = worn1HMH, [17] = worn1HOH, [18] = fs.worn } },
      { sp = spCombat, worn = { [16] = worn1HMH, [17] = worn1HOH, [18] = fs.worn } },
    }) do
      local res = BS.FindBestSet({
        spec = tc.sp, totals = totPhys,
        wornBySlot = tc.worn,
        bagItems = bags,
      })
      check(res.lockedSlots[18] == nil and res.status == "proposal"
          and findSwap(res, 18) ~= nil and findSwap(res, 18).id == fs.good.id,
        "5a. BestSet " .. tc.sp.weightsKey .. " (" .. fs.fam .. ") picks same-config lower-DPS stat upgrade (" .. tostring(fs.good.id) .. "), rejecting cross-family/scoped/proc/skill")
    end
  end

  -- Empty slot 18 stays weapon_locked even with valid Bow/Gun/Crossbow in bags
  local resEmptyPhys = BS.FindBestSet({
    spec = spArms, totals = totPhys,
    wornBySlot = { [16] = worn2H },
    bagItems = { familySets[1].good, familySets[2].good, familySets[3].good },
  })
  check(resEmptyPhys.lockedSlots[18] == "weapon_locked" and findSwap(resEmptyPhys, 18) == nil,
    "5a. Physical empty slot 18 stays weapon_locked even when bags hold Bows/Guns/Crossbows")

  -- 5b. Physical delta isolation: slot-18 Bow DPS/Speed NEVER leaks into slot-16/17 melee deltas
  local bowLoDpsIso = { id = 50401, name = "Iso Bow Lo", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true, lines = makeBowLines("Iso Bow Lo", 20, 30, 2.0, "+16 Agility") }
  local bowHiDpsIso = { id = 50402, name = "Iso Bow Hi", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true, lines = makeBowLines("Iso Bow Hi", 120, 180, 3.4, "+16 Agility") }
  local resPhysIsoLo = BS.FindBestSet({
    spec = spCombat, totals = totPhys,
    wornBySlot = { [16] = worn1HMH, [17] = worn1HOH, [18] = familySets[1].worn },
    bagItems = { bagBetter1HMH, bowLoDpsIso },
  })
  local resPhysIsoHi = BS.FindBestSet({
    spec = spCombat, totals = totPhys,
    wornBySlot = { [16] = worn1HMH, [17] = worn1HOH, [18] = familySets[1].worn },
    bagItems = { bagBetter1HMH, bowHiDpsIso },
  })
  check(resPhysIsoLo.status == "proposal" and resPhysIsoHi.status == "proposal"
      and findSwap(resPhysIsoLo, 16) ~= nil and findSwap(resPhysIsoLo, 18) ~= nil
      and findSwap(resPhysIsoHi, 16) ~= nil and findSwap(resPhysIsoHi, 18) ~= nil
      and near(resPhysIsoLo.eval.margin, resPhysIsoHi.eval.margin, 1e-9),
    "5b. Physical Bow WeaponDps/WeaponSpeed does NOT leak into slot 16/17 melee deltas")

  -- 5c. Prot Warrior BestSet: Bow / Gun / Crossbow / Thrown same-config unlock, empty-slot lock, Haste/scope/proc/cross-family rejection
  local spProtBal = tankSpec("WARRIOR", "prot", "balanced", "dungeon", 60)
  local spProtDef = tankSpec("WARRIOR", "prot_defensive", "defensive", "dungeon", 60)
  local spProtOff = tankSpec("WARRIOR", "prot_offensive", "offensive", "dungeon", 60)

  local protWornBow = { id = 50501, name = "Worn Tank Bow", equipLoc = "INVTYPE_RANGED", lines = makeBowLines("Worn Tank Bow", 90, 150, 2.8, "+3 Stamina") }
  local protGoodBow = { id = 50502, name = "Good Tank Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true, lines = makeBowLines("Good Tank Bow", 30, 50, 2.4, "+15 Stamina", "+12 Strength", "Equip: Increases defense rating by 10.") }
  local protCrossGun = { id = 50503, name = "Huge Tank Gun", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 3, canUse = true, lines = makeGunLines("Huge Tank Gun", 90, 150, 2.6, "+50 Stamina", "+50 Strength") }
  local protHasteBow = { id = 50504, name = "Haste Tank Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 4, canUse = true, lines = makeBowLines("Haste Tank Bow", 90, 150, 2.6, "+50 Stamina", "Equip: Increases haste rating by 10.") }
  local protScopedBow = { id = 50505, name = "Scoped Tank Bow", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 5, canUse = true, lines = makeBowLines("Scoped Tank Bow", 90, 150, 2.6, "+50 Stamina", "Scope (+7 Damage)") }

  for _, sp in ipairs({ spProtBal, spProtDef, spProtOff }) do
    local resPW = BS.FindBestSet({
      spec = sp, totals = totTank,
      wornBySlot = { [16] = worn1HMH, [18] = protWornBow },
      bagItems = { protGoodBow, protCrossGun, protHasteBow, protScopedBow },
    })
    check(resPW.lockedSlots[18] == nil and resPW.status == "proposal"
        and findSwap(resPW, 18) ~= nil and findSwap(resPW, 18).id == 50502,
      "5c. Prot Warrior (" .. sp.weightsKey .. ") BestSet picks same-config lower-DPS Bow (50502), rejecting Gun/Haste/Scope")
  end

  -- Prot Warrior Gun & Crossbow same-config unlock
  local resPWGun = BS.FindBestSet({
    spec = spProtBal, totals = totTank,
    wornBySlot = { [16] = worn1HMH, [18] = { id = 50511, name = "Old Gun", equipLoc = "INVTYPE_RANGEDRIGHT", lines = makeGunLines("Old Gun", 90, 150, 2.6, "+2 Stamina") } },
    bagItems = { protCrossGun, protGoodBow },
  })
  check(resPWGun.lockedSlots[18] == nil and resPWGun.status == "proposal"
      and findSwap(resPWGun, 18) ~= nil and findSwap(resPWGun, 18).id == 50503,
    "5c. Prot Warrior BestSet wearing Gun picks same-config Gun (50503), rejecting Bow")

  local protWornXbow = { id = 50521, name = "Old Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", lines = makeCrossbowLines("Old Xbow", 90, 150, 3.0, "+2 Stamina") }
  local protGoodXbow = { id = 50522, name = "Good Xbow", equipLoc = "INVTYPE_RANGEDRIGHT", bag = 0, slot = 2, canUse = true, lines = makeCrossbowLines("Good Xbow", 30, 50, 2.6, "+15 Stamina", "+12 Strength") }
  local resPWXbow = BS.FindBestSet({
    spec = spProtBal, totals = totTank,
    wornBySlot = { [16] = worn1HMH, [18] = protWornXbow },
    bagItems = { protGoodXbow, protCrossGun },
  })
  check(resPWXbow.lockedSlots[18] == nil and resPWXbow.status == "proposal"
      and findSwap(resPWXbow, 18) ~= nil and findSwap(resPWXbow, 18).id == 50522,
    "5c. Prot Warrior BestSet wearing Crossbow picks same-config Crossbow (50522), rejecting Gun")

  -- Prot Warrior empty slot 18 stays weapon_locked
  local resPWEmpty = BS.FindBestSet({
    spec = spProtBal, totals = totTank,
    wornBySlot = { [16] = worn1HMH },
    bagItems = { protGoodBow, protCrossGun, protGoodXbow },
  })
  check(resPWEmpty.lockedSlots[18] == "weapon_locked" and findSwap(resPWEmpty, 18) == nil,
    "5c. Prot Warrior empty slot 18 stays weapon_locked")

  -- 5d. Prot Warrior delta isolation: slot-18 Bow DPS/Speed NEVER leaks into slot-16 modeled 1H deltas
  local protBowLoIso = { id = 50531, name = "Tank Iso Lo", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true, lines = makeBowLines("Tank Iso Lo", 20, 30, 2.0, "+15 Stamina", "+12 Strength") }
  local protBowHiIso = { id = 50532, name = "Tank Iso Hi", equipLoc = "INVTYPE_RANGED", bag = 0, slot = 2, canUse = true, lines = makeBowLines("Tank Iso Hi", 120, 180, 3.4, "+15 Stamina", "+12 Strength") }
  local resTankIsoLo = BS.FindBestSet({
    spec = spProtBal, totals = totTank,
    wornBySlot = { [16] = worn1HMH, [18] = protWornBow },
    bagItems = { bagBetter1HMH, protBowLoIso },
  })
  local resTankIsoHi = BS.FindBestSet({
    spec = spProtBal, totals = totTank,
    wornBySlot = { [16] = worn1HMH, [18] = protWornBow },
    bagItems = { bagBetter1HMH, protBowHiIso },
  })
  check(resTankIsoLo.status == "proposal" and resTankIsoHi.status == "proposal"
      and findSwap(resTankIsoLo, 16) ~= nil and findSwap(resTankIsoLo, 18) ~= nil
      and findSwap(resTankIsoHi, 16) ~= nil and findSwap(resTankIsoHi, 18) ~= nil
      and near(resTankIsoLo.eval.survival.margin, resTankIsoHi.eval.survival.margin, 1e-9)
      and near(resTankIsoLo.eval.threat.margin, resTankIsoHi.eval.threat.margin, 1e-9),
    "5d. Prot Warrior Bow WeaponDps/WeaponSpeed does NOT leak into slot 16 modeled 1H survival/threat deltas")

  -- 5e. Non-Warrior/Rogue profiles stay fenced (Prot Paladin, Bear Druid, Ret Paladin, Mage)
  local resPalBow = BS.FindBestSet({
    spec = tankSpec("PALADIN", "prot", "balanced"), totals = totTank,
    wornBySlot = { [16] = worn1HMH, [18] = protWornBow },
    bagItems = { protGoodBow },
  })
  check(resPalBow.lockedSlots[18] == "weapon_locked" and findSwap(resPalBow, 18) == nil,
    "5e. Prot Paladin slot 18 stays weapon_locked on Bow")

  local resMageBow = BS.FindBestSet({
    spec = casterSpec("MAGE", "fire", "dungeon", 60, "Fire"), totals = casterTotals(60),
    wornBySlot = { [16] = worn2H, [18] = protWornBow },
    bagItems = { protGoodBow },
  })
  check(resMageBow.lockedSlots[18] == "weapon_locked" and findSwap(resMageBow, 18) == nil,
    "5e. Mage slot 18 stays weapon_locked on Bow")

  local resHealerBow = BS.FindBestSet({
    spec = healerSpec("PRIEST", "holy", "dungeon", 60, "Holy"), totals = healerTotals(60),
    wornBySlot = { [16] = worn2H, [18] = protWornBow },
    bagItems = { protGoodBow },
  })
  check(resHealerBow.lockedSlots[18] == "weapon_locked" and findSwap(resHealerBow, 18) == nil,
    "5e. Healer slot 18 stays weapon_locked on Bow")
end

if failed > 0 then
  io.stderr:write(string.format("touchstone_a7d_phase4_ranged_stat_sticks_spec: %d of %d failed\n", failed, checks))
  os.exit(1)
end
print(string.format("touchstone_a7d_phase4_ranged_stat_sticks_spec: %d check(s), 0 failed — ok", checks))
