-- about_even_tiebreak_verdict_spec.lua — Task 2 end-to-end specs for
-- Authority & Verdict attachment seams (*Authority.lua, Verdict.lua).
--
-- Run from the repo root:
--   C:\Users\Player\tools\lua51\lua5.1.exe tests\about_even_tiebreak_verdict_spec.lua

local here = (arg and arg[0] or "tests/about_even_tiebreak_verdict_spec.lua"):match("^(.*)[/\\][^/\\]*$") or "."
local root = here:gsub("[/\\]tests$", "")
if root == "tests" then root = "." end
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"

local failed, checks = 0, 0
local function ok(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function eq(actual, expected, msg)
  checks = checks + 1
  if actual ~= expected then
    failed = failed + 1
    io.stderr:write(string.format("FAIL: %s (expected=%q actual=%q)\n",
      tostring(msg), tostring(expected), tostring(actual)))
  end
end

local EMDASH = "\226\128\148"
local MINUS = "\226\136\146"
local MIDDOT = "\194\183"
local PLUSMINUS = "\194\177"

-- Minimal WoW API stubs (matching touchstone_s3_* specs)
local wc = dofile(root .. "/tests/support/wowclient.lua")
wc.Install({ width = 1920, height = 1080 })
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
function UnitClass(unit) if unit == "player" then return "Druid", "DRUID", 11 end end
function UnitLevel(unit) if unit == "player" then return 60 end end
function UnitName(unit) if unit == "player" then return "Tester" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_SHOULDER", 0, 14, 4 end,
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

local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg

local function loadFile(path, label)
  local chunk, err = loadfile(path)
  ok(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ran, e = pcall(chunk, "MightiePack", pkg)
  ok(ran, "load " .. label .. ": " .. tostring(e))
end

for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name) end
loadFile(MODELS .. "TieBreak.lua", "TieBreak.lua")
loadFile(MODELS .. "Physical.lua", "Physical.lua")
loadFile(MODELS .. "Tank.lua", "Tank.lua")
loadFile(MODELS .. "Threat.lua", "Threat.lua")
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
loadFile(MODELS .. "Healer.lua", "Healer.lua")
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua")
loadFile(MODELS .. "Caster.lua", "Caster.lua")
loadFile(MODELS .. "CasterAuthority.lua", "CasterAuthority.lua")
loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua")

local CA_MOD = _G.ChestAdvisor
if type(CA_MOD) == "table" and type(CA_MOD.Enable) == "function" then pcall(CA_MOD.Enable) end

local V = _G.Verdict
local TB = pkg.Models.TieBreak
local H = pkg.Models.Healer
local C = pkg.Models.Caster
local P = pkg.Models.Physical
local T = pkg.Models.Tank
local TH = pkg.Models.Threat
local HA = pkg.Models.HealerAuthority
local CA = pkg.Models.CasterAuthority
local PA = pkg.Models.PhysicalAuthority
local TA = pkg.Models.TankAuthority

ok(type(V) == "table" and type(TB) == "table", "Verdict and TieBreak loaded")
eq(V.tieBreak, TB, "Verdict.tieBreak published")

local function withStub(tbl, key, fn, body)
  local orig = tbl[key]
  tbl[key] = fn
  local ran, err = pcall(body)
  tbl[key] = orig
  if not ran then error(err, 0) end
end

local function makeTotals()
  return {
    level = 60,
    pool = 2735,
    bonusHealing = 205,
    bonusDamage = 159,
    crit = 12,
    haste = 0,
    regenCasting = 0,
    hpPerStamina = 15,
    caster = { spellPower = 300, crit = 12, hit = 16, haste = 0, level = 60 },
    physical = { attackPower = 900, weaponDps = 60, crit = 20, hit = 9, expertise = 0, haste = 0, level = 60 },
    stats = { Strength = 220, Agility = 120, Stamina = 240, Intellect = 220, Spirit = 140, Armor = 5000 },
    tank = { hpMax = 3600, armor = 5000, defense = 300, dodge = 10, parry = 5, blockChance = 5, blockValue = 54, hpPerStamina = 15, level = 60 },
  }
end

local RESTO_L26 = {
  class = "DRUID", weightsKey = "resto", role = "spell", clientRole = "HEALER",
  profileSource = "talents", talentTree = "Restoration",
  context = "leveling", level = 26, order = V.classRoleOrder("DRUID", "spell"),
}
local FROST_MAGE = {
  class = "MAGE", weightsKey = "frost", role = "spell", clientRole = "DAMAGER",
  profileSource = "talents", context = "raid", level = 60,
  playerSpellHitPercent = 17, order = V.classRoleOrder("MAGE", "spell"),
}
local ARMS_WAR = {
  class = "WARRIOR", weightsKey = "arms", role = "melee", clientRole = "DAMAGER",
  profileSource = "talents", context = "raid", level = 60,
  playerHitPercent = 9, playerExpertisePercent = 0,
  order = V.classRoleOrder("WARRIOR", "melee"),
}
local COMBAT_ROGUE = {
  class = "ROGUE", weightsKey = "combat", role = "melee", clientRole = "DAMAGER",
  profileSource = "talents", context = "raid", level = 60,
  playerHitPercent = 9, playerExpertisePercent = 0,
  order = V.classRoleOrder("ROGUE", "melee"),
}
local function protSpec(class, posture, over)
  local s = {
    class = class, weightsKey = "prot",
    role = (class == "PALADIN") and "spell" or "melee",
    clientRole = "TANK", profileSource = "talents",
    context = "raid", level = 60, tankPosture = posture,
    playerDefense = 410, playerHitPercent = 4, playerExpertisePercent = 2,
    order = V.classRoleOrder(class, (class == "PALADIN") and "spell" or "melee"),
  }
  if type(over) == "table" then
    for k, v in pairs(over) do s[k] = v end
  end
  return s
end

-- ── 1. L26 Resto Druid acceptance example (forward & reversed) ────────────
do
  local ARUGAL = { "|cff1eff00Belt of Arugal|r", "Soulbound", "Waist", "Cloth", "22 Armor",
    "+10 Intellect", "+3 Stamina", "+2 Spirit" }
  local OWL = { "|cff1eff00Scaled Leather Belt of the Owl|r", "Binds when equipped", "Waist", "Leather", "50 Armor",
    "+6 Intellect", "+6 Spirit" }
  local tot26 = { level = 26, pool = 1200, bonusHealing = 30, crit = 10, haste = 0, regenCasting = 0,
    stats = { Intellect = 70, Spirit = 60 } }

  local origJudge = H.judge
  withStub(H, "judge", function(cand, eq, spec, totals, mode)
    local isFwd = (cand.Intellect or 0) > (eq.Intellect or 0)
    return {
      margin = isFwd and 0.009 or -0.009,
      band = 0.015,
      bandSource = "base heal",
      state = "neu",
      ignored = {},
      driving = "Intellect",
      confidence = "low",
      reason = "acceptance stub",
    }
  end, function()
    local vf, rf, df = V.evaluate(ARUGAL, OWL, RESTO_L26, nil, "Waist", tot26)
    eq(vf, "NOT_UPGRADE", "Arugal fwd verdict token stays NOT_UPGRADE")
    ok(type(rf) == "string" and rf:find("about even", 1, true) ~= nil, "Arugal fwd keeps about even clause: " .. tostring(rf))
    ok(type(df) == "table" and type(df.tieBreak) == "table", "Arugal fwd attaches detail.tieBreak")
    if df and df.tieBreak then
      eq(df.healerAuthority.tieBreak, df.tieBreak, "Arugal fwd healerAuthority.tieBreak matches detail.tieBreak")
      eq(df.tieBreak.winner, "candidate", "Arugal fwd winner == candidate")
      eq(df.tieBreak.winnerItem, "Belt of Arugal", "Arugal fwd winnerItem strips color codes")
      eq(df.tieBreak.loserItem, "Scaled Leather Belt of the Owl", "Arugal fwd loserItem strips color codes")
      eq(df.tieBreak.rung, "modeled_lean", "Arugal fwd rung == modeled_lean")
      eq(df.tieBreak.symmetric, true, "Arugal fwd symmetric == true")
      eq(TB.formatHeadline(df.tieBreak),
        "About even " .. EMDASH .. " lean: Belt of Arugal (healing +0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
        "Arugal fwd exact acceptance headline")
    end

    local vr, rr, dr = V.evaluate(OWL, ARUGAL, RESTO_L26, nil, "Waist", tot26)
    eq(vr, "NOT_UPGRADE", "Arugal rev verdict token stays NOT_UPGRADE")
    ok(type(rr) == "string" and rr:find("about even", 1, true) ~= nil, "Arugal rev keeps about even clause: " .. tostring(rr))
    ok(type(dr) == "table" and type(dr.tieBreak) == "table", "Arugal rev attaches detail.tieBreak")
    if dr and dr.tieBreak then
      eq(dr.healerAuthority.tieBreak, dr.tieBreak, "Arugal rev healerAuthority.tieBreak matches detail.tieBreak")
      eq(dr.tieBreak.winner, "worn", "Arugal rev winner == worn")
      eq(dr.tieBreak.winnerItem, "Belt of Arugal", "Arugal rev winnerItem == Belt of Arugal (flip symmetry)")
      eq(dr.tieBreak.rung, "modeled_lean", "Arugal rev rung == modeled_lean")
      eq(dr.tieBreak.symmetric, true, "Arugal rev symmetric == true")
      eq(TB.formatHeadline(dr.tieBreak),
        "About even " .. EMDASH .. " keep Belt of Arugal (healing " .. MINUS .. "0.9% " .. MIDDOT .. " band " .. PLUSMINUS .. "1.5%)",
        "Arugal rev exact acceptance headline")
    end
  end)
  eq(H.judge, origJudge, "H.judge restored")
end

-- ── 2. Caster (MAGE.frost) through Verdict.evaluate ───────────────────────
do
  local tot = makeTotals()

  -- 2a. modeled_lean (real C.judge: SP14/Int4/Sta2 vs SP10/Int12/Sta3)
  local cA = { "Frost Mantle A", "Cloth", "80 Armor", "+4 Intellect", "+2 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 14." }
  local cB = { "Frost Mantle B", "Cloth", "80 Armor", "+12 Intellect", "+3 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local v1, r1, d1 = V.evaluate(cA, cB, FROST_MAGE, nil, "Shoulder", tot)
  eq(v1, "NOT_UPGRADE", "Mage lean stays NOT_UPGRADE")
  ok(type(d1) == "table" and type(d1.tieBreak) == "table", "Mage lean attaches detail.tieBreak")
  if d1 and d1.tieBreak then
    eq(d1.casterAuthority.tieBreak, d1.tieBreak, "Mage lean casterAuthority.tieBreak synced")
    eq(d1.tieBreak.rung, "modeled_lean", "Mage lean rung")
    eq(d1.tieBreak.winnerItem, "Frost Mantle A", "Mage lean winner")
    eq(d1.tieBreak.symmetric, true, "Mage lean symmetric")
  end
  -- Reversed flip symmetry (within symmetric band so both directions are about_even)
  withStub(C, "judge", function(cand, eq)
    local isFwd = (cand.SpellDamage or 0) > (eq.SpellDamage or 0)
    return { margin = isFwd and 0.003 or -0.003, band = 0.008, bandSource = "spell base damage", state = "neu", ignored = {} }
  end, function()
    local v1f, _, d1f = V.evaluate(cA, cB, FROST_MAGE, nil, "Shoulder", tot)
    local v1r, _, d1r = V.evaluate(cB, cA, FROST_MAGE, nil, "Shoulder", tot)
    eq(v1f, "NOT_UPGRADE", "Mage symmetric lean fwd stays NOT_UPGRADE")
    eq(v1r, "NOT_UPGRADE", "Mage symmetric lean rev stays NOT_UPGRADE")
    ok(d1f and d1f.tieBreak and d1f.tieBreak.winnerItem == "Frost Mantle A", "Mage lean fwd winner")
    ok(d1r and d1r.tieBreak and d1r.tieBreak.winnerItem == "Frost Mantle A", "Mage lean flip symmetry")
  end)

  -- 2b. priority_stat (capped Hit skipped, uncapped stat wins)
  withStub(C, "judge", function()
    return { margin = 0.0005, band = 0.008, bandSource = "spell base damage", state = "neu", ignored = {} }
  end, function()
    local cHit = { "Hit Hood", "Cloth", "60 Armor", "+10 Intellect", "+1 Stamina",
      "Equip: Improves your chance to hit with spells by 2%.",
      "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
    local cSp = { "Power Hood", "Cloth", "60 Armor", "+10 Intellect", "+1 Stamina",
      "Equip: Increases damage and healing done by magical spells and effects by up to 14." }
    local v2, _, d2 = V.evaluate(cHit, cSp, FROST_MAGE, nil, "Head", tot)
    eq(v2, "NOT_UPGRADE", "Mage priority_stat stays NOT_UPGRADE")
    ok(type(d2) == "table" and type(d2.tieBreak) == "table", "Mage priority_stat attaches detail.tieBreak")
    if d2 and d2.tieBreak then
      eq(d2.tieBreak.rung, "priority_stat", "Mage priority_stat rung")
      eq(d2.tieBreak.winnerItem, "Power Hood", "Mage priority_stat skips capped Hit, picks Spell Power")
      ok(d2.tieBreak.basis.statWord ~= "Hit", "Mage priority_stat did not choose capped Hit")
    end
  end)

  -- 2c. stamina (real dead-heat: equal SP, diff Stamina)
  local cStaA = { "Vitality Cord", "Cloth", "50 Armor", "+5 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local cStaB = { "Thin Cord", "Cloth", "50 Armor", "+2 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local v3, _, d3 = V.evaluate(cStaA, cStaB, FROST_MAGE, nil, "Waist", tot)
  eq(v3, "NOT_UPGRADE", "Mage stamina stays NOT_UPGRADE")
  ok(type(d3) == "table" and type(d3.tieBreak) == "table", "Mage stamina attaches detail.tieBreak")
  if d3 and d3.tieBreak then
    eq(d3.tieBreak.rung, "stamina", "Mage stamina rung")
    eq(d3.tieBreak.winnerItem, "Vitality Cord", "Mage stamina winner")
    eq(d3.tieBreak.symmetric, true, "Mage stamina symmetric")
  end

  -- 2d. incumbent (real dead-heat: equal SP, equal Stamina, diff Armor)
  local cIncA = { "Heavy Vest", "Cloth", "100 Armor", "+2 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local cIncB = { "Light Vest", "Cloth", "80 Armor", "+2 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
  local v4, _, d4 = V.evaluate(cIncA, cIncB, FROST_MAGE, nil, "Chest", tot)
  eq(v4, "NOT_UPGRADE", "Mage incumbent stays NOT_UPGRADE")
  ok(type(d4) == "table" and type(d4.tieBreak) == "table", "Mage incumbent attaches detail.tieBreak")
  if d4 and d4.tieBreak then
    eq(d4.tieBreak.rung, "incumbent", "Mage incumbent rung")
    eq(d4.tieBreak.winner, "worn", "Mage incumbent keeps worn")
    eq(d4.tieBreak.winnerItem, "Light Vest", "Mage incumbent winnerItem")
    eq(d4.tieBreak.symmetric, false, "Mage incumbent symmetric == false")
  end
end

-- ── 3. Physical (WARRIOR.arms & ROGUE.combat) through Verdict.evaluate ────
do
  local tot = makeTotals()

  -- 3a. Arms Warrior modeled_lean (real P.judge; +17 Str clears lean floor with Impale 2/2 critMult=2.20)
  local pA = { "Brawler Pauldrons", "Plate", "400 Armor", "+17 Strength", "+1 Stamina" }
  local pB = { "Skirmish Pauldrons", "Plate", "400 Armor", "+10 Strength", "+10 Agility", "+2 Stamina" }
  local v1, _, d1 = V.evaluate(pA, pB, ARMS_WAR, nil, "Shoulder", tot)
  eq(v1, "NOT_UPGRADE", "Arms lean stays NOT_UPGRADE")
  ok(type(d1) == "table" and type(d1.tieBreak) == "table", "Arms lean attaches detail.tieBreak")
  if d1 and d1.tieBreak then
    eq(d1.physicalAuthority.tieBreak, d1.tieBreak, "Arms physicalAuthority.tieBreak synced")
    eq(d1.tieBreak.rung, "modeled_lean", "Arms lean rung")
    eq(d1.tieBreak.winnerItem, "Brawler Pauldrons", "Arms lean winner")
    eq(d1.tieBreak.symmetric, true, "Arms lean symmetric")
  end
  withStub(P, "judge", function(cand, eq)
    local isFwd = (cand.Strength or 0) > (eq.Strength or 0)
    return { margin = isFwd and 0.0027 or -0.0027, band = 0.008, bandSource = "ap", state = "neu", ignored = {} }
  end, function()
    local v1f, _, d1f = V.evaluate(pA, pB, ARMS_WAR, nil, "Shoulder", tot)
    local v1r, _, d1r = V.evaluate(pB, pA, ARMS_WAR, nil, "Shoulder", tot)
    eq(v1f, "NOT_UPGRADE", "Arms symmetric lean fwd stays NOT_UPGRADE")
    eq(v1r, "NOT_UPGRADE", "Arms symmetric lean rev stays NOT_UPGRADE")
    ok(d1f and d1f.tieBreak and d1f.tieBreak.winnerItem == "Brawler Pauldrons", "Arms lean fwd winner")
    ok(d1r and d1r.tieBreak and d1r.tieBreak.winnerItem == "Brawler Pauldrons", "Arms lean flip symmetry")
  end)

  -- 3b. Arms Warrior priority_stat (capped Hit skipped, real dead-heat AP=20 vs Str=10)
  local pHit = { "Hit Belt", "Plate", "200 Armor", "+10 Strength", "+1 Stamina",
    "Equip: Improves your chance to hit by 2%.", "Equip: +20 Attack Power." }
  local pStr = { "Str Belt", "Plate", "200 Armor", "+20 Strength", "+1 Stamina" }
  local v2, _, d2 = V.evaluate(pHit, pStr, ARMS_WAR, nil, "Waist", tot)
  eq(v2, "NOT_UPGRADE", "Arms dead-heat stays NOT_UPGRADE")
  ok(type(d2) == "table" and type(d2.tieBreak) == "table", "Arms dead-heat attaches detail.tieBreak")
  if d2 and d2.tieBreak then
    eq(d2.tieBreak.rung, "priority_stat", "Arms priority_stat rung")
    eq(d2.tieBreak.winnerItem, "Str Belt", "Arms priority_stat picks Strength over capped Hit/AP")
  end

  -- 3c. Rogue combat stamina & incumbent (real dead-heat: AP=20 vs Str=10)
  local rA = { "Thick Bracers", "Leather", "100 Armor", "+5 Stamina", "Equip: +20 Attack Power." }
  local rB = { "Thin Bracers", "Leather", "100 Armor", "+1 Stamina", "Equip: +20 Attack Power." }
  local v3, _, d3 = V.evaluate(rA, rB, COMBAT_ROGUE, nil, "Wrists", tot)
  eq(v3, "NOT_UPGRADE", "Rogue stamina stays NOT_UPGRADE")
  ok(type(d3) == "table" and type(d3.tieBreak) == "table", "Rogue stamina attaches detail.tieBreak")
  if d3 and d3.tieBreak then
    eq(d3.tieBreak.rung, "stamina", "Rogue stamina rung")
    eq(d3.tieBreak.winnerItem, "Thick Bracers", "Rogue stamina winner")
  end

  local rIncA = { "Gloves A", "Leather", "110 Armor", "+2 Stamina", "+10 Agility" }
  local rIncB = { "Gloves B", "Leather", "90 Armor", "+2 Stamina", "+10 Agility" }
  local v4, _, d4 = V.evaluate(rIncA, rIncB, COMBAT_ROGUE, nil, "Hands", tot)
  eq(v4, "NOT_UPGRADE", "Rogue incumbent stays NOT_UPGRADE")
  ok(type(d4) == "table" and type(d4.tieBreak) == "table", "Rogue incumbent attaches detail.tieBreak")
  if d4 and d4.tieBreak then
    eq(d4.tieBreak.rung, "incumbent", "Rogue incumbent rung")
    eq(d4.tieBreak.winnerItem, "Gloves B", "Rogue incumbent keeps worn")
    eq(d4.tieBreak.symmetric, false, "Rogue incumbent symmetric == false")
  end
end

-- ── 4. Tank (PALADIN.prot & WARRIOR.prot) across all 3 postures ───────────
do
  local tot = makeTotals()

  -- 4a. Balanced: eligible modeled_lean on survival (|sMargin| >= 0.25%)
  withStub(T, "judge", function()
    return { margin = 0.004, band = 0.008, bandSource = "armor", state = "neu", ignored = {} }
  end, function()
    withStub(TH, "judge", function()
      return { margin = -0.001, band = 0.005, bandSource = "spell power", state = "neu", bracket = "60", stamp = "test" }
    end, function()
      local a = { "Bastion Plate", "Plate", "500 Armor", "+10 Stamina" }
      local b = { "Bulwark Plate", "Plate", "490 Armor", "+11 Stamina" }
      local v, _, d = V.evaluate(a, b, protSpec("PALADIN", "balanced"), nil, "Chest", tot)
      eq(v, "NOT_UPGRADE", "Tank balanced lean stays NOT_UPGRADE")
      ok(type(d) == "table" and type(d.tieBreak) == "table", "Tank balanced lean attaches detail.tieBreak")
      if d and d.tieBreak then
        eq(d.tankAuthority.tieBreak, d.tieBreak, "Tank tankAuthority.tieBreak synced")
        eq(d.tieBreak.rung, "modeled_lean", "Tank balanced primary survival lean")
        eq(d.tieBreak.winnerItem, "Bastion Plate", "Tank balanced survival lean winner")
      end
    end)
  end)

  -- 4b. Balanced: off_track_lean on threat (|sMargin| < 0.25%, |tMargin| >= 0.25%)
  withStub(T, "judge", function()
    return { margin = 0.001, band = 0.008, bandSource = "armor", state = "neu", ignored = {} }
  end, function()
    withStub(TH, "judge", function()
      return { margin = 0.004, band = 0.008, bandSource = "spell power", state = "neu", bracket = "60", stamp = "test" }
    end, function()
      local a = { "Holy Ward", "Plate", "500 Armor",
        "Equip: Increases damage and healing done by magical spells and effects by up to 8." }
      local b = { "Plain Ward", "Plate", "510 Armor" }
      local v, _, d = V.evaluate(a, b, protSpec("PALADIN", "balanced"), nil, "Chest", tot)
      eq(v, "NOT_UPGRADE", "Tank balanced off_track_lean stays NOT_UPGRADE")
      ok(type(d) == "table" and type(d.tieBreak) == "table", "Tank balanced off_track_lean attaches detail.tieBreak")
      if d and d.tieBreak then
        eq(d.tieBreak.rung, "off_track_lean", "Tank balanced off_track_lean rung")
        eq(d.tieBreak.winnerItem, "Holy Ward", "Tank balanced off_track_lean winner")
      end
    end)
  end)

  -- 4c. Survival-first: posture stat (Defense / Armor / Stamina) and incumbent
  withStub(T, "judge", function()
    return { margin = 0.0005, band = 0.008, bandSource = "armor", state = "neu", ignored = {} }
  end, function()
    withStub(TH, "judge", function()
      return { margin = 0.0005, band = 0.008, bandSource = "ap", state = "neu", bracket = "60", stamp = "test" }
    end, function()
      local a = { "Heavy Helm", "Plate", "560 Armor", "+10 Stamina" }
      local b = { "Light Helm", "Plate", "500 Armor", "+10 Stamina", "+1 Spirit" }
      local v, _, d = V.evaluate(a, b, protSpec("WARRIOR", "survival-first"), nil, "Head", tot)
      eq(v, "NOT_UPGRADE", "Tank survival-first dead-heat stays NOT_UPGRADE")
      ok(type(d) == "table" and type(d.tieBreak) == "table", "Tank survival-first attaches detail.tieBreak")
      if d and d.tieBreak then
        eq(d.tieBreak.rung, "priority_stat", "Tank survival-first priority_stat rung")
        eq(d.tieBreak.basis.statWord, "Armor", "Tank survival-first picks Armor")
        eq(d.tieBreak.winnerItem, "Heavy Helm", "Tank survival-first Armor winner")
      end

      -- Incumbent when Armor/Defense/Stamina tied (opposite unmeasured stat blocks dominance)
      local incA = { "Tied A", "Plate", "500 Armor", "+10 Stamina", "+1 Spirit" }
      local incB = { "Tied B", "Plate", "500 Armor", "+10 Stamina", "+1 Intellect" }
      local vi, _, di = V.evaluate(incA, incB, protSpec("WARRIOR", "survival-first"), nil, "Head", tot)
      eq(vi, "NOT_UPGRADE", "Tank incumbent stays NOT_UPGRADE")
      ok(type(di) == "table" and type(di.tieBreak) == "table", "Tank incumbent attaches detail.tieBreak")
      if di and di.tieBreak then
        eq(di.tieBreak.rung, "incumbent", "Tank incumbent rung")
        eq(di.tieBreak.winnerItem, "Tied B", "Tank incumbent keeps worn")
        eq(di.tieBreak.symmetric, false, "Tank incumbent symmetric == false")
      end
    end)
  end)

  -- 4d. Threat-first: posture threat stat (Strength / SpellPower) when both dead-heat
  withStub(T, "judge", function()
    return { margin = 0.0005, band = 0.008, bandSource = "armor", state = "neu", ignored = {} }
  end, function()
    withStub(TH, "judge", function()
      return { margin = 0.0005, band = 0.008, bandSource = "sp", state = "neu", bracket = "60", stamp = "test" }
    end, function()
      local a = { "Threat Belt", "Plate", "400 Armor", "+10 Stamina",
        "Equip: Increases damage and healing done by magical spells and effects by up to 10." }
      local b = { "Def Belt", "Plate", "450 Armor", "+10 Stamina" }
      local v, _, d = V.evaluate(a, b, protSpec("PALADIN", "threat-first"), nil, "Waist", tot)
      eq(v, "NOT_UPGRADE", "Tank threat-first dead-heat stays NOT_UPGRADE")
      ok(type(d) == "table" and type(d.tieBreak) == "table", "Tank threat-first attaches detail.tieBreak")
      if d and d.tieBreak then
        eq(d.tieBreak.rung, "priority_stat", "Tank threat-first priority_stat rung")
        eq(d.tieBreak.basis.statWord, "SpellPower", "Tank threat-first Paladin picks combined SpellPower")
        eq(d.tieBreak.basis.statLabel, "Spell Power", "Tank threat-first Paladin statLabel == Spell Power")
        eq(d.tieBreak.winnerItem, "Threat Belt", "Tank threat-first winner")
      end

      -- SP_eff sum check: 12 SpellDamage beats 5 SpellPower + 3 HolyPower (= 8)
      local _, _, dEff = TA.decide(
        { SpellPower = 5, HolyPower = 3, Armor = 450, Stamina = 10 },
        { SpellDamage = 12, Armor = 400, Stamina = 10 },
        protSpec("PALADIN", "threat-first"), tot, "Waist",
        { candName = "SP+Holy Belt", wornName = "SD12 Belt" })
      ok(type(dEff) == "table" and type(dEff.tieBreak) == "table", "TA.decide SP_eff attaches tieBreak")
      if dEff and dEff.tieBreak then
        eq(dEff.tieBreak.rung, "priority_stat", "TA.decide SP_eff rung == priority_stat")
        eq(dEff.tieBreak.basis.statWord, "SpellPower", "TA.decide SP_eff statWord == SpellPower")
        eq(dEff.tieBreak.basis.statLabel, "Spell Power", "TA.decide SP_eff statLabel == Spell Power")
        eq(dEff.tieBreak.winner, "worn", "TA.decide 12 SpellDamage beats 5 SpellPower + 3 HolyPower")
        eq(dEff.tieBreak.winnerItem, "SD12 Belt", "TA.decide SP_eff winnerItem == SD12 Belt")
        eq(dEff.tieBreak.basis.deltaStat, -4, "TA.decide SP_eff deltaStat == -4")
      end
    end)
  end)

  -- 4e. Tradeoff (balanced: sPos + tNeg) MUST leave detail.tieBreak == nil
  local sPosA = { "Armor Plate", "Plate", "500 Armor", "+20 Stamina" }
  local tPosB = { "Caster Plate", "Plate", "500 Armor",
    "Equip: Increases damage and healing done by magical spells and effects by up to 30." }
  local vt1, _, dt1 = V.evaluate(sPosA, tPosB, protSpec("PALADIN", "balanced"), nil, "Chest", tot)
  eq(vt1, "NOT_UPGRADE", "Balanced sPos+tNeg tradeoff is NOT_UPGRADE")
  eq(dt1 and dt1.tieBreak, nil, "Balanced sPos+tNeg tradeoff MUST NOT attach tieBreak")

  -- 4f. Tradeoff (threat-first: sNeg + tPos) MUST leave detail.tieBreak == nil
  local vt2, _, dt2 = V.evaluate(tPosB, sPosA, protSpec("PALADIN", "threat-first"), nil, "Chest", tot)
  eq(vt2, "NOT_UPGRADE", "Threat-first sNeg+tPos tradeoff is NOT_UPGRADE")
  eq(dt2 and dt2.tieBreak, nil, "Threat-first sNeg+tPos tradeoff MUST NOT attach tieBreak")

  -- 4g. Net loss (sNeg) MUST leave detail.tieBreak == nil
  local weakA = { "Weak Plate", "Plate", "400 Armor", "+1 Stamina" }
  local strongB = { "Strong Plate", "Plate", "700 Armor", "+1 Stamina" }
  local vt3, _, dt3 = V.evaluate(weakA, strongB, protSpec("WARRIOR", "balanced"), nil, "Chest", tot)
  eq(vt3, "NOT_UPGRADE", "Tank net loss sNeg is NOT_UPGRADE")
  eq(dt3 and dt3.tieBreak, nil, "Tank net loss sNeg MUST NOT attach tieBreak")

  -- 4h. Net loss (tNeg inside neutral s) MUST leave detail.tieBreak == nil
  withStub(T, "judge", function()
    return { margin = 0.001, band = 0.008, bandSource = "armor", state = "neu", ignored = {} }
  end, function()
    withStub(TH, "judge", function()
      return { margin = -0.02, band = 0.005, bandSource = "ap", state = "neg", bracket = "60", stamp = "test" }
    end, function()
      local vt4, _, dt4 = V.evaluate(sPosA, tPosB, protSpec("WARRIOR", "survival-first"), nil, "Chest", tot)
      eq(vt4, "NOT_UPGRADE", "Tank net loss tNeg is NOT_UPGRADE")
      eq(dt4 and dt4.tieBreak, nil, "Tank net loss tNeg MUST NOT attach tieBreak")
    end)
  end)
end

-- ── 5. Weapons through Verdict.compareWeapon ──────────────────────────────
do
  local tot = makeTotals()

  -- 5a & 5b. Dead-heat Weapon DPS and Arms Warrior slow-MH top-end (tightly scoped dead-heat stub)
  withStub(P, "judge", function()
    return { margin = 0.0005, band = 0.008, bandSource = "weapon dps", state = "neu", ignored = {} }
  end, function()
    local wA = { "Fast Axe", "One-Hand", "Axe", "38 - 58 Damage", "Speed 1.60", "(30.00 damage per second)", "+10 Strength" }
    local wB = { "Dull Axe", "One-Hand", "Axe", "35 - 55 Damage", "Speed 1.60", "(28.13 damage per second)", "+10 Strength", "+1 Spirit" }
    local vw, _, dw = V.compareWeapon(wA, wB, true, ARMS_WAR, true, nil, nil, tot)
    eq(vw, "NOT_UPGRADE", "Weapon DPS dead-heat stays NOT_UPGRADE")
    ok(type(dw) == "table" and type(dw.tieBreak) == "table", "Weapon DPS dead-heat attaches detail.tieBreak")
    if dw and dw.tieBreak then
      eq(dw.tieBreak.rung, "weapon_metric", "Weapon DPS dead-heat rung")
      eq(dw.tieBreak.basis.statWord, "WeaponDps", "Weapon DPS statWord")
      eq(dw.tieBreak.winnerItem, "Fast Axe", "Higher Weapon DPS wins")
      eq(dw.tieBreak.symmetric, true, "Weapon DPS symmetric")
    end

    -- 5b. Arms Warrior slow-MH top-end breaks exact DPS tie
    local slowA = { "Mighty Claymore", "Two-Hand", "Sword", "108 - 180 Damage", "Speed 3.60", "(40.00 damage per second)", "+15 Strength" }
    local fastB = { "Quick Greatsword", "Two-Hand", "Sword", "80 - 120 Damage", "Speed 2.50", "(40.00 damage per second)", "+15 Strength", "+1 Spirit" }
    local vs, _, ds = V.compareWeapon(slowA, fastB, true, ARMS_WAR, true, nil, nil, tot)
    eq(vs, "NOT_UPGRADE", "Arms slow-MH top-end tie stays NOT_UPGRADE")
    ok(type(ds) == "table" and type(ds.tieBreak) == "table", "Arms slow-MH top-end attaches detail.tieBreak")
    if ds and ds.tieBreak then
      eq(ds.tieBreak.rung, "weapon_metric", "Arms slow-MH rung == weapon_metric")
      eq(ds.tieBreak.basis.statWord, "TopEndDamage", "Arms slow-MH statWord == TopEndDamage")
      eq(ds.tieBreak.winnerItem, "Mighty Claymore", "Higher top-end wins")
      eq(ds.tieBreak.symmetric, true, "Top-end symmetric")
    end

    -- 5f. wLineName strips WoW color codes from ctx.candName / ctx.wornName override
    local wOvA = { "Plain A", "One-Hand", "Axe", "38 - 58 Damage", "Speed 1.60", "(30.00 damage per second)", "+10 Strength" }
    local wOvB = { "Plain B", "One-Hand", "Axe", "35 - 55 Damage", "Speed 1.60", "(28.13 damage per second)", "+10 Strength", "+1 Spirit" }
    local _, _, dOv = V.compareWeapon(wOvA, wOvB, true, ARMS_WAR, true, nil,
      { candName = "|cffa335ee Override Cand |r", wornName = "|cff1eff00 Override Worn |r" }, tot)
    ok(type(dOv) == "table" and type(dOv.tieBreak) == "table", "compareWeapon override names attach tieBreak")
    if dOv and dOv.tieBreak then
      eq(dOv.tieBreak.winnerItem, "Override Cand", "wLineName strips color codes and whitespace from ctx.candName")
      eq(dOv.tieBreak.loserItem, "Override Worn", "wLineName strips color codes and whitespace from ctx.wornName")
    end
  end)

  -- 5c. REAL UNSTUBBED 2H vs 1H+OH bundle in Verdict.compareWeapon MUST NOT route into same-config Physical.judge
  do
    local combined = CA_MOD._twoHandCombinedWorn(
      true, { "|cff0070ddQuick Blade|r", "One-Hand", "Sword", "38 - 52 Damage", "Speed 1.50", "(30.00 damage per second)", "+8 Strength" },
      true, { "Off Dagger", "Off Hand", "Dagger", "24 - 36 Damage", "Speed 1.50", "(20.00 damage per second)", "+7 Strength", "+4 Stamina" },
      "INVTYPE_WEAPONOFFHAND")
    local bundle2H = { "|cff0070ddTwo-Hander|r", "Two-Hand", "Sword", "108 - 180 Damage", "Speed 3.60", "(40.00 damage per second)", "+15 Strength" }
    local pJudgeCalls = 0
    local origJudge = P.judge
    withStub(P, "judge", function(...)
      pJudgeCalls = pJudgeCalls + 1
      return origJudge(...)
    end, function()
      local vb, _, db = V.compareWeapon(bundle2H, combined, true, ARMS_WAR, true, nil, { isBundle = true }, tot)
      eq(pJudgeCalls, 0, "2H vs 1H+OH bundle MUST NOT route into same-config Physical.judge")
      eq(vb, "NOT_UPGRADE", "2H vs 1H+OH bundle with +4 Stamina on combined worn is NOT_UPGRADE")
      ok(type(db) == "table" and db.decidedBy ~= nil, "2H vs 1H+OH bundle diffs combined stats on order path")
      eq(db and db.physicalAuthority, nil, "2H vs 1H+OH bundle carries no same-config physicalAuthority")

      -- Also verify order-path bundle tie enriches winnerItem/loserItem on compareWeapon (fully unstubbed)
      local combinedHealer = CA_MOD._twoHandCombinedWorn(
        true, { "|cff0070ddOak Mace|r", "Main Hand", "Mace", "20 - 40 Damage", "Speed 2.00", "(15.00 damage per second)", "+10 Intellect", "+4 Stamina" },
        true, { "Star Lantern", "Held In Off-hand", "+8 Intellect", "+6 Stamina" },
        "INVTYPE_HOLDABLE")
      local staff2H = { "|cff0070ddSage Staff|r", "Two-Hand", "Staff", "40 - 60 Damage", "Speed 3.00", "(16.67 damage per second)", "+18 Intellect", "+10 Stamina" }
      local vbh, _, dbh = V.compareWeapon(staff2H, combinedHealer, true,
        { class = "DRUID", weightsKey = "resto", role = "spell", clientRole = "HEALER", context = "raid", level = 60,
          order = V.classRoleOrder("DRUID", "spell") },
        true, nil, { isBundle = true, wornName = "|cff0070ddOak Mace + Star Lantern|r" }, tot)
      eq(vbh, "NOT_UPGRADE", "2H vs 1H+OH order-path bundle tie stays NOT_UPGRADE")
      ok(type(dbh) == "table" and type(dbh.tieBreak) == "table", "2H vs 1H+OH order-path bundle attaches detail.tieBreak")
      if dbh and dbh.tieBreak then
        eq(dbh.decidedBy, "tiebreak_incumbent", "2H vs 1H+OH equal combined stats settles on tiebreak_incumbent")
        eq(dbh.tieBreak.winner, "worn", "2H vs 1H+OH equal combined stats keeps worn bundle")
        eq(dbh.tieBreak.winnerItem, "Oak Mace + Star Lantern", "compareWeapon order-path enriches winnerItem from ctx.wornName")
        eq(dbh.tieBreak.loserItem, "Sage Staff", "compareWeapon order-path enriches loserItem from candLines[1]")
      end
    end)
  end

  -- 5d. REAL UNSTUBBED same-config weapon compareWeapon with REAL Physical.judge
  do
    local realWA = { "Edge Axe", "Two-Hand", "Axe", "108 - 180 Damage", "Speed 3.60", "(40.00 damage per second)", "+12 Strength", "+1 Spirit" }
    local realWB = { "Blunt Axe", "Two-Hand", "Axe", "108 - 180 Damage", "Speed 3.60", "(40.00 damage per second)", "+12 Strength", "+2 Intellect" }
    local vr, _, dr = V.compareWeapon(realWA, realWB, true, ARMS_WAR, true, nil, nil, tot)
    eq(vr, "NOT_UPGRADE", "Real unstubbed same-config 2H weapon tie stays NOT_UPGRADE")
    ok(type(dr) == "table" and type(dr.physicalAuthority) == "table", "Real unstubbed same-config 2H uses PhysicalAuthority")
    eq(dr and dr.physicalAuthority and dr.physicalAuthority.state, "neu", "Real unstubbed same-config 2H state == neu")
    ok(type(dr and dr.tieBreak) == "table", "Real unstubbed same-config 2H attaches detail.tieBreak")
    if dr and dr.tieBreak then
      eq(dr.tieBreak.rung, "incumbent", "Real unstubbed equal 2H axes settle on incumbent")
      eq(dr.tieBreak.winnerItem, "Blunt Axe", "Real unstubbed equal 2H axes keep Blunt Axe")
    end
  end

  -- 5e. Direct PA.decide and HA.decide with isBundle = true diff combined bundle stats only
  do
    withStub(P, "judge", function()
      return { margin = 0.0005, band = 0.008, bandSource = "weapon dps", state = "neu", ignored = {} }
    end, function()
      local _, _, dbTie = PA.decide(
        { WeaponDps = 40, Strength = 15 },
        { WeaponDps = 40, Strength = 15, Stamina = 4 },
        ARMS_WAR, tot, "two-hand", { is2H = true, isBundle = true },
        {
          candName = "Two-Hander",
          wornName = "Quick Blade",
          isWeapon = true,
          isBundle = true,
          weaponNumbers = {
            cand = { minDamage = 108, maxDamage = 180, speed = 3.6, dps = 40 },
            worn = { minDamage = 50, maxDamage = 70, speed = 1.5, dps = 40 },
          },
        })
      ok(type(dbTie) == "table" and type(dbTie.tieBreak) == "table", "Direct PA.decide isBundle attaches tieBreak")
      if dbTie and dbTie.tieBreak then
        ok(dbTie.tieBreak.rung ~= "weapon_metric", "Direct PA.decide isBundle skips slow-MH top-end on DPS tie")
        eq(dbTie.tieBreak.basis.statWord, "Stamina", "Direct PA.decide isBundle diffs combined stats (Stamina)")
        eq(dbTie.tieBreak.winner, "worn", "Direct PA.decide isBundle +4 Stamina wins")
      end

      local _, _, dbDps = PA.decide(
        { WeaponDps = 40, Strength = 15 },
        { WeaponDps = 48.33, Strength = 15 },
        ARMS_WAR, tot, "two-hand", { is2H = true, isBundle = true },
        {
          candName = "Two-Hander",
          wornName = "Quick Blade",
          isWeapon = true,
          isBundle = true,
          weaponNumbers = {
            cand = { minDamage = 108, maxDamage = 180, speed = 3.6, dps = 40 },
            worn = { minDamage = 50, maxDamage = 70, speed = 1.5, dps = 48.33 },
          },
        })
      ok(type(dbDps) == "table" and type(dbDps.tieBreak) == "table", "Direct PA.decide isBundle DPS diff attaches tieBreak")
      if dbDps and dbDps.tieBreak then
        eq(dbDps.tieBreak.rung, "weapon_metric", "Direct PA.decide isBundle DPS diff uses weapon_metric")
        eq(dbDps.tieBreak.basis.statWord, "WeaponDps", "Direct PA.decide isBundle DPS diff uses WeaponDps")
        eq(dbDps.tieBreak.winner, "worn", "Direct PA.decide isBundle higher combined DPS wins")
      end
    end)

    -- Direct HA.decide (real unstubbed Healer.judge) with isBundle = true diffs combined bundle stats only
    local resto60 = {
      class = "DRUID", weightsKey = "resto", role = "spell", clientRole = "HEALER",
      profileSource = "talents", talentTree = "Restoration",
      context = "raid", level = 60, order = V.classRoleOrder("DRUID", "spell"),
    }
    local _, _, dHaBundle = HA.decide(
      { Healing = 40, Intellect = 15, Stamina = 8, WeaponDps = 55 },
      { Healing = 40, Intellect = 15, Stamina = 14, WeaponDps = 30 },
      resto60, tot, "two-hand",
      {
        candName = "Healing Staff",
        wornName = "Mace + Off-Hand",
        isWeapon = true,
        isBundle = true,
        weaponMeta = { is2H = true, isBundle = true },
        weaponNumbers = {
          cand = { minDamage = 110, maxDamage = 190, speed = 3.2, dps = 55 },
          worn = { minDamage = 40, maxDamage = 80, speed = 2.0, dps = 30 },
        },
      })
    ok(type(dHaBundle) == "table" and type(dHaBundle.tieBreak) == "table", "Direct HA.decide isBundle attaches tieBreak")
    if dHaBundle and dHaBundle.tieBreak then
      eq(dHaBundle.tieBreak.rung, "stamina", "Direct HA.decide isBundle diffs combined stats only (skips WeaponDps/top-end)")
      eq(dHaBundle.tieBreak.winner, "worn", "Direct HA.decide isBundle combined +14 Stamina wins")
      eq(dHaBundle.tieBreak.winnerItem, "Mace + Off-Hand", "Direct HA.decide isBundle winnerItem")
    end
  end
end

-- ── 6. Set-tier crossing through Verdict.evaluate ─────────────────────────
do
  local tot = makeTotals()
  local SET_CAND = {
    "Arcanist Hood", "Cloth", "80 Armor", "+5 Intellect", "+2 Stamina",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10.",
    "Arcanist Regalia (1/3)",
    "Arcanist Hood", "Arcanist Robe", "Arcanist Gloves",
    "(2) Set: Increases damage and healing done by magical spells and effects by up to 6.",
    "(3) Set: +20 Intellect.",
  }
  local NON_SET_WORN = {
    "Plain Hood", "Cloth", "80 Armor", "+5 Intellect", "+2 Stamina", "+1 Agility",
    "Equip: Increases damage and healing done by magical spells and effects by up to 10.",
  }

  withStub(C, "judge", function(cand, eq)
    -- Confirm post-ablation flat-stat set bonus (+6 SpellDamage) was folded into cand before judge!
    local hasSetFold = (cand.SpellDamage or 0) >= 6 or (cand.SpellPower or 0) >= 16
    return {
      margin = hasSetFold and 0.001 or -0.001,
      band = 0.008,
      bandSource = "spell base damage",
      state = "neu",
      ignored = {},
    }
  end, function()
    local vs, _, ds = V.evaluate(SET_CAND, NON_SET_WORN, FROST_MAGE, nil, "Head", tot)
    eq(vs, "NOT_UPGRADE", "Set-tier crossing dead-heat stays NOT_UPGRADE")
    ok(type(ds) == "table" and type(ds.tieBreak) == "table", "Set-tier crossing attaches detail.tieBreak")
    if ds and ds.tieBreak then
      eq(ds.tieBreak.basis.postAblation, true, "Set-tier crossing basis.postAblation == true")
      eq(ds.tieBreak.rung, "priority_stat", "Flat-stat set bonus joins priority_stat")
      eq(ds.tieBreak.winnerItem, "Arcanist Hood", "Set-tier crossing flat-stat winner")
      local sawPostAblation = false
      for _, entry in ipairs(ds.tieBreak.rungsEvaluated or {}) do
        if type(entry.note) == "string" and entry.note:find("post%-ablation") then
          sawPostAblation = true
        end
      end
      ok(sawPostAblation, "rungsEvaluated note annotated with 'post-ablation'")
    end

    -- 6b. Unpriced namedTiers set-tier crossing skips priority_stat -> stamina -> incumbent
    local NAMED_SET_CAND = {
      "Shadow Hood", "Cloth", "80 Armor", "+5 Intellect", "+2 Stamina",
      "Equip: Increases damage and healing done by magical spells and effects by up to 14.",
      "Shadow Regalia (1/3)",
      "Shadow Hood", "Shadow Robe", "Shadow Gloves",
      "(2) Set: +5 Shadow Resistance",
      "(3) Set: +20 Intellect.",
    }
    local NAMED_WORN = {
      "Safe Hood", "Cloth", "80 Armor", "+5 Intellect", "+6 Stamina",
      "Equip: Increases damage and healing done by magical spells and effects by up to 10.",
    }
    local vn, _, dn = V.evaluate(NAMED_SET_CAND, NAMED_WORN, FROST_MAGE, nil, "Head", tot)
    eq(vn, "NOT_UPGRADE", "namedTiers set-tier crossing stays NOT_UPGRADE")
    ok(type(dn) == "table" and type(dn.tieBreak) == "table", "namedTiers set-tier crossing attaches detail.tieBreak")
    if dn and dn.tieBreak then
      eq(dn.tieBreak.basis.postAblation, true, "namedTiers basis.postAblation == true")
      eq(dn.tieBreak.rung, "stamina", "namedTiers skips priority_stat and decides on stamina")
      eq(dn.tieBreak.winner, "worn", "namedTiers worn +6 Stamina beats candidate +2 Stamina")
      eq(dn.tieBreak.winnerItem, "Safe Hood", "namedTiers winnerItem == Safe Hood")
      local sawSkippedPriority = false
      for _, entry in ipairs(dn.tieBreak.rungsEvaluated or {}) do
        if entry.rung == "priority_stat" and entry.status == "skipped" then
          sawSkippedPriority = true
        end
      end
      ok(sawSkippedPriority, "namedTiers records priority_stat as skipped")
    end

    -- Equal Stamina with unpriced namedTiers falls all the way through to incumbent
    local NAMED_WORN_EQ_STA = {
      "Even Hood", "Cloth", "80 Armor", "+5 Intellect", "+2 Stamina", "+1 Agility",
      "Equip: Increases damage and healing done by magical spells and effects by up to 10.",
    }
    local vni, _, dni = V.evaluate(NAMED_SET_CAND, NAMED_WORN_EQ_STA, FROST_MAGE, nil, "Head", tot)
    eq(vni, "NOT_UPGRADE", "namedTiers equal-Stamina stays NOT_UPGRADE")
    ok(type(dni) == "table" and type(dni.tieBreak) == "table", "namedTiers equal-Stamina attaches detail.tieBreak")
    if dni and dni.tieBreak then
      eq(dni.tieBreak.basis.postAblation, true, "namedTiers equal-Stamina postAblation == true")
      eq(dni.tieBreak.rung, "incumbent", "namedTiers equal-Stamina skips priority_stat -> stamina -> incumbent")
      eq(dni.tieBreak.winner, "worn", "namedTiers equal-Stamina keeps incumbent")
      eq(dni.tieBreak.winnerItem, "Even Hood", "namedTiers equal-Stamina winnerItem == Even Hood")
    end
  end)
end

-- ── 7. Order-path explicit tie state through Verdict.orderVerdict ─────────
do
  local prof = V.profileFor(FROST_MAGE)
  -- Stamina is unranked or bottom? Wait: check order where Stamina is unranked or tie!
  local tieSpec = {
    class = "MAGE", weightsKey = "frost", role = "spell", clientRole = "DAMAGER",
    context = "raid", level = 60, order = { "SpellPower" },
  }
  local tieProf = {
    name = "Test Tie Profile",
    kind = "order",
    tiers = {
      { name = "Spell Power", stats = { "SpellPower" } },
    },
  }
  local vo1, ro1, do1 = V.orderVerdict({ SpellPower = 10, Stamina = 12 }, { SpellPower = 10, Stamina = 6 }, tieSpec, nil, tieProf)
  eq(vo1, "NOT_UPGRADE", "Order tie Stamina stays NOT_UPGRADE")
  ok(type(ro1) == "string" and ro1:find("nothing ranked moves either way", 1, true) ~= nil, "Order tie Stamina keeps existing reason: " .. tostring(ro1))
  ok(type(do1) == "table", "Order tie Stamina returns detail")
  if do1 then
    eq(do1.orderOutcome, "no change", "Order tie Stamina keeps orderOutcome == 'no change'")
    eq(do1.decidedBy, "tiebreak_stamina", "Order tie Stamina sets decidedBy == 'tiebreak_stamina'")
    ok(type(do1.tieBreak) == "table", "Order tie Stamina attaches detail.tieBreak")
    if do1.tieBreak then
      eq(do1.tieBreak.rung, "stamina", "Order tie Stamina rung == stamina")
      eq(do1.tieBreak.winner, "candidate", "Order tie Stamina higher Stamina wins")
      eq(do1.tieBreak.symmetric, true, "Order tie Stamina symmetric == true")
    end
  end

  local vo2, ro2, do2 = V.orderVerdict({ SpellPower = 10, Stamina = 6 }, { SpellPower = 10, Stamina = 6 }, tieSpec, nil, tieProf)
  eq(vo2, "NOT_UPGRADE", "Order tie equal Stamina stays NOT_UPGRADE")
  ok(type(ro2) == "string" and ro2:find("nothing ranked moves either way", 1, true) ~= nil, "Order tie equal Stamina keeps existing reason: " .. tostring(ro2))
  if do2 then
    eq(do2.orderOutcome, "no change", "Order tie equal Stamina keeps orderOutcome == 'no change'")
    eq(do2.decidedBy, "tiebreak_incumbent", "Order tie equal Stamina sets decidedBy == 'tiebreak_incumbent'")
    ok(type(do2.tieBreak) == "table", "Order tie equal Stamina attaches detail.tieBreak")
    if do2.tieBreak then
      eq(do2.tieBreak.rung, "incumbent", "Order tie equal Stamina rung == incumbent")
      eq(do2.tieBreak.winner, "worn", "Order tie equal Stamina keeps worn")
      eq(do2.tieBreak.symmetric, false, "Order tie equal Stamina symmetric == false")
    end
  end
  ok(prof ~= nil, "FROST_MAGE profile exists")

  -- 7b. Verdict.evaluate enriches order-path tieBreak placeholder names from tooltip lines
  do
    local origCA = V.casterAuthority
    local origProfileFor = V.profileFor
    withStub(V, "casterAuthority", nil, function()
      withStub(V, "profileFor", function() return tieProf end, function()
        local eCand = { "|cff1eff00Cobalt Band|r", "Finger", "+10 Stamina" }
        local eWorn = { "|cff1eff00Iron Band|r", "Finger", "+4 Stamina" }
        local eSpec = {
          class = "MAGE", weightsKey = "frost", role = "spell", clientRole = "DAMAGER",
          context = "raid", level = 60, order = { "SpellPower" },
        }
        local ve, _, de = V.evaluate(eCand, eWorn, eSpec, nil, "Finger", makeTotals())
        eq(ve, "NOT_UPGRADE", "evaluate order tie stays NOT_UPGRADE")
        ok(type(de) == "table" and type(de.tieBreak) == "table", "evaluate order tie attaches detail.tieBreak")
        if de and de.tieBreak then
          eq(de.decidedBy, "tiebreak_stamina", "evaluate order tie decidedBy == tiebreak_stamina")
          eq(de.tieBreak.winnerItem, "Cobalt Band", "evaluate enriches order tie winnerItem")
          eq(de.tieBreak.loserItem, "Iron Band", "evaluate enriches order tie loserItem")
        end

        local ve2, _, de2 = V.evaluate(
          { "|cff1eff00Cobalt Band|r", "Finger", "+4 Stamina" },
          { "|cff1eff00Iron Band|r", "Finger", "+4 Stamina" },
          eSpec, nil, "Finger", makeTotals())
        eq(ve2, "NOT_UPGRADE", "evaluate order incumbent stays NOT_UPGRADE")
        if de2 and de2.tieBreak then
          eq(de2.decidedBy, "tiebreak_incumbent", "evaluate order incumbent decidedBy == tiebreak_incumbent")
          eq(de2.tieBreak.winnerItem, "Iron Band", "evaluate enriches order incumbent winnerItem")
          eq(de2.tieBreak.loserItem, "Cobalt Band", "evaluate enriches order incumbent loserItem")
        end
      end)
    end)
    eq(V.casterAuthority, origCA, "V.casterAuthority restored")
    eq(V.profileFor, origProfileFor, "V.profileFor restored")
  end
end

-- ── 8. End-to-end No Sign Inversion across Verdict.evaluate ───────────────
do
  local tot = makeTotals()
  local itemX = { "Item X", "Cloth", "80 Armor", "+5 Intellect", "+2 Stamina" }
  local itemY = { "Item Y", "Cloth", "80 Armor", "+6 Intellect", "+1 Stamina" }
  for _, m in ipairs({ -0.008, -0.0025, 0.0025, 0.008 }) do
    withStub(C, "judge", function()
      return { margin = m, band = 0.015, bandSource = "spell base damage", state = "neu", ignored = {} }
    end, function()
      local _, _, d = V.evaluate(itemX, itemY, FROST_MAGE, nil, "Shoulder", tot)
      ok(type(d) == "table" and type(d.tieBreak) == "table", "Sign invariant m=" .. m .. " attaches tieBreak")
      if d and d.tieBreak then
        local expected = (m > 0) and "candidate" or "worn"
        eq(d.tieBreak.winner, expected, "No sign inversion for margin=" .. m)
      end
    end)
  end
end

print(string.format("about_even_tiebreak_verdict_spec: %d checks, %d failed", checks, failed))
if failed > 0 then os.exit(1) end
