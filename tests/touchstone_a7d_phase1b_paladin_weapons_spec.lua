-- touchstone_a7d_phase1b_paladin_weapons_spec.lua — A7(d) Phase 1B: modeled
-- weapons for Prot Paladin (1H) and Retribution Paladin (2H / 1H), across
-- models (Threat, Tank, Physical), authorities (TankAuthority,
-- PhysicalAuthority), Verdict.compareWeapon, and BestSet.
--
-- Run from the repo root: lua5.1 tests/touchstone_a7d_phase1b_paladin_weapons_spec.lua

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
function UnitClass(unit) if unit == "player" then return "Paladin", "PALADIN", 2 end end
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

local Tank   = pkg.Models.Tank
local Threat = pkg.Models.Threat
local TA     = pkg.Models.TankAuthority
local P      = pkg.Models.Physical
local PA     = pkg.Models.PhysicalAuthority
local BS     = pkg.Models.BestSet

check(type(Tank) == "table" and type(Threat) == "table" and type(TA) == "table"
    and type(P) == "table" and type(PA) == "table" and type(BS) == "table",
  "Phase 1B models and authorities loaded")

local UNM_FLAG = { unmeasured = true }
local TANK_WEP_MODE = { am1 = true, unmeasured = UNM_FLAG.unmeasured, modeledWeapon = true }
local THREAT_WEP_MODE = { modeledWeapon = true }
local PHYS_WEP_MODE_2H = { unmeasured = UNM_FLAG.unmeasured, modeledWeapon = true, is2H = true }
local PHYS_ARMOUR_MODE = { unmeasured = UNM_FLAG.unmeasured }

-- ── Spec, Totals & Tooltip Line Builders ───────────────────────────────────

local function protPalSpec(posture, lv, ctx, wk)
  return {
    class = "PALADIN", weightsKey = wk or "prot", context = ctx or "dungeon", level = lv or 60,
    role = "spell", clientRole = "TANK", profileSource = "talents", talentTree = "Protection",
    tankPosture = posture or "balanced",
    order = V.classRoleOrder("PALADIN", "spell"),
  }
end

local function protPalTotals(lv, ws, opts)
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
      level = lvl, weaponSpeed = ws,
      spellPower = o.spellPower,
      hit = o.hit,
    },
    threat = o.threat,
  }
end

local function retPalSpec(lv, ctx)
  return {
    class = "PALADIN", weightsKey = "ret", context = ctx or "dungeon", level = lv or 60,
    role = "melee", clientRole = "DAMAGER", profileSource = "talents", talentTree = "Retribution",
    order = V.classRoleOrder("PALADIN", "melee"),
  }
end

local function retTotals(lv, ap, wdps, speed, sp, crit, hit)
  local lvl = lv or 60
  return {
    level = lvl,
    physical = {
      attackPower = ap or 900,
      weaponDps = wdps or 40,
      weaponSpeed = speed or 3.3,
      spellPower = sp or 0,
      crit = crit or 12,
      hit = hit or 2,
      expertise = 0,
      haste = 0,
      level = lvl,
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
-- 1. PROT PALADIN THREAT (Threat.lua — Results 1, 2, 4 + ReadTotals + weapons)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 1a. Hammer of the Righteous completely removed from sheets, talents, and judge terms.
  for _, b in ipairs(Threat.BRACKETS) do
    local sh = Threat.SHEETS[b.key]
    check(type(sh) == "table" and type(sh.abilities) == "table",
      "1a. Sheet exists for bracket " .. tostring(b.key))
    for _, ab in ipairs(sh.abilities) do
      local lowId = tostring(ab.id or ""):lower()
      local lowLbl = tostring(ab.label or ""):lower()
      check(lowId:find("hammer", 1, true) == nil and lowLbl:find("hammer", 1, true) == nil,
        "1a. Hammer absent from Threat.SHEETS[" .. b.key .. "].abilities (" .. tostring(ab.id) .. ")")
    end
    local tal = Threat.TALENT_BY_BRACKET[b.key]
    check(type(tal) == "table" and tal.hammerOfTheRighteous == nil and tal.hammer == nil,
      "1a. Hammer absent from TALENT_BY_BRACKET[" .. b.key .. "]")
  end

  local spPal60 = protPalSpec("threat-first", 60, "dungeon")
  local totPal60 = protPalTotals(60, 2.0)
  local jHammer, jHammerWhy = Threat.judge(
    { WeaponDps = 45, WeaponSpeed = 2.0 },
    { WeaponDps = 30, WeaponSpeed = 2.0 },
    spPal60, totPal60, THREAT_WEP_MODE
  )
  check(type(jHammer) == "table", "1a. Prot Paladin L60 T.judge succeeds: " .. tostring(jHammerWhy))
  local hasHammerTerm = false
  for k in pairs(jHammer.terms or {}) do
    if tostring(k):lower():find("hammer", 1, true) ~= nil then hasHammerTerm = true end
  end
  check(not hasHammerTerm, "1a. Zero hammer term in T.judge output")

  -- 1b. Holy Strike rank curve (0.25 -> 0.50, R6=0.43 at L46-49, R8=0.50 at L60), holy=true, 2.4s norm.
  check(near(Threat.PALADIN_1H_NORM_SPEED, 2.4, 1e-9), "1b. PALADIN_1H_NORM_SPEED == 2.4")
  local function findAbility(sheet, id)
    for _, ab in ipairs(sheet.abilities or {}) do
      if ab.id == id then return ab end
    end
    return nil
  end
  local hs5  = findAbility(Threat.SHEETS["5-9"], "holy_strike_weapon")
  local hs49 = findAbility(Threat.SHEETS["45-49"], "holy_strike_weapon")
  local hs60 = findAbility(Threat.SHEETS["60"], "holy_strike_weapon")
  check(hs5 ~= nil and near(hs5.weaponM, 0.25, 1e-9) and hs5.holy == true,
    "1b. L5-9 Holy Strike weaponM == 0.25 and holy == true")
  check(hs49 ~= nil and near(hs49.weaponM, 0.43, 1e-9) and hs49.holy == true,
    "1b. L45-49 Holy Strike weaponM == 0.43 and holy == true")
  check(hs60 ~= nil and near(hs60.weaponM, 0.50, 1e-9) and hs60.holy == true,
    "1b. L60 Holy Strike weaponM == 0.50 and holy == true")

  -- Verify L49 Rune Sword stats: 1.60 speed, 20.2 WeaponDps, AP = 422
  local spPal49 = protPalSpec("threat-first", 49, "dungeon")
  local totRune49 = {
    level = 49,
    threat = {
      spellPower = 84,
      crit = 6,
      meleeCrit = 10,
      hit = 3,
      hitIncludesTalents = true,
      attackPower = 422,
      blockChance = 16,
      weaponDps = 20.2,
      weaponSpeed = 1.60,
    },
  }
  local jRune, jRuneWhy = Threat.judge(
    { WeaponDps = 20.2, WeaponSpeed = 1.60 },
    { WeaponDps = 18.0, WeaponSpeed = 1.60 },
    spPal49, totRune49, THREAT_WEP_MODE
  )
  check(type(jRune) == "table", "1b. L49 Rune Sword T.judge succeeds: " .. tostring(jRuneWhy))
  -- t_0acffaae: the melee-tagged terms now roll the target-avoidance channel
  -- (the shared declared T.WARRIOR_CONTEXTS row: dungeon dodge 5.5 / parry 11,
  -- a declared placeholder), so the melee hit factor is miss (6-3) + dodge +
  -- parry = 19.5% off, not miss-only 3% off.
  local hitFactor49 = (100 - (6 - 3) - 5.5 - 11) / 100 -- 0.805
  local critFactor49 = 1 + (10 / 100) * (2.0 - 1.0)
  local rf49 = 1.80
  local ic49 = 1 + 0.05 * 5
  -- C1-9: at L49 Shieldsworn is active, so Holy Strike runs on a 6 s CD (1/6).
  local expectedNormHS = (1 / 6) * hitFactor49 * critFactor49
    * (0.43 * (20.2 * 1.60 + (422 / 14) * 2.4)) * rf49 * ic49
  local unnormHS = (1 / 6) * hitFactor49 * critFactor49
    * (0.43 * (20.2 + 422 / 14) * 1.60) * rf49 * ic49
  local actualHS = jRune.terms and jRune.terms.holy_strike_weapon
  check(near(actualHS, expectedNormHS, 1e-6),
    "1b. L49 Rune Sword holy_strike_weapon TPS matches 2.4-normalized formula (expected "
    .. tostring(expectedNormHS) .. ", got " .. tostring(actualHS) .. ")")
  check(type(actualHS) == "number" and actualHS > unnormHS * 1.25,
    "1b. L49 Rune Sword normalized HS TPS (" .. tostring(actualHS)
    .. ") is materially larger than unnormalized (" .. tostring(unnormHS) .. ")")

  -- 1c. Seal of Fury untouched (k = 0.10, T.SOF.anchorSpellPower = 84, anchorValue = 32, slope = 0.10)
  local sof60 = findAbility(Threat.SHEETS["60"], "seal_of_fury")
  check(sof60 ~= nil and near(sof60.k, 0.10, 1e-9), "1c. Threat.SHEETS['60'] Seal of Fury k == 0.10")
  check(near(Tank.SOF.anchorSpellPower, 84, 1e-9)
      and near(Tank.SOF.anchorValue, 32, 1e-9)
      and near(Tank.SOF.slope, 0.10, 1e-9),
    "1c. Tank.SOF anchorSpellPower=84, anchorValue=32, slope=0.10")

  -- 1d. Threat.ReadTotals extended to prot_paladin
  Threat._cachedThreat = nil
  local apRead, critRead, wdpsRead, spdRead
  withGlobals({
    UnitAttackPower = function() return 400, 22, 0 end, -- 422 AP
    GetCritChance = function() return 9.5 end,
    UnitDamage = function() return 90, 110 end, -- mean 100 / 2.0s = 50 dps; own = 50 - 422/14 = 19.857
    UnitAttackSpeed = function() return 2.0 end,
    UnitLevel = function() return 49 end,
    Verdict = {
      playerHitPercent = function() return 3 end,
      playerExpertisePercent = function() return 0 end,
    },
  }, function()
    local snap = Threat.ReadTotals(spPal49)
    check(type(snap) == "table", "1d. Threat.ReadTotals(prot_paladin) returns snapshot")
    if type(snap) == "table" then
      apRead, critRead, wdpsRead, spdRead = snap.attackPower, snap.crit, snap.weaponDps, snap.weaponSpeed
      check(near(snap.attackPower, 422, 1e-9) and near(snap.crit, 9.5, 1e-9)
          and near(snap.weaponSpeed, 2.0, 1e-9)
          and near(snap.weaponDps, 50 - (422 / 14), 1e-6)
          and snap.level == 49,
        "1d. Threat.ReadTotals computes own weaponDps = (lo+hi)/2/speed - AP/14 and weaponSpeed")
    end
  end)
  check(type(apRead) == "number" and type(critRead) == "number"
      and type(wdpsRead) == "number" and type(spdRead) == "number",
    "1d. Captured ReadTotals fields verified")

  -- Verify T.judge uses live weaponDps / weaponSpeed rather than sheet.reference when totals.threat is absent
  Threat._cachedThreat = nil
  local liveJudgeFast, liveJudgeRef
  withGlobals({
    UnitAttackPower = function() return 560, 0, 0 end, -- 560 AP (40 dps)
    GetCritChance = function() return 10 end,
    UnitDamage = function() return 135, 165 end, -- mean 150 / 1.5s = 100 dps -> own = 60 dps at 1.5s
    UnitAttackSpeed = function() return 1.5 end,
    UnitLevel = function() return 60 end,
    Verdict = { playerHitPercent = function() return 4 end, playerExpertisePercent = function() return 0 end },
  }, function()
    local totNoThreat = protPalTotals(60, nil)
    liveJudgeFast = Threat.judge({ SpellPower = 20 }, { SpellPower = 0 }, spPal60, totNoThreat)
  end)
  Threat._cachedThreat = nil
  withGlobals({
    UnitAttackPower = function() return 560, 0, 0 end,
    GetCritChance = function() return 10 end,
    UnitDamage = false,
    UnitAttackSpeed = false,
    UnitLevel = function() return 60 end,
    Verdict = { playerHitPercent = function() return 4 end, playerExpertisePercent = function() return 0 end },
  }, function()
    local totNoThreat = protPalTotals(60, nil)
    liveJudgeRef = Threat.judge({ SpellPower = 20 }, { SpellPower = 0 }, spPal60, totNoThreat)
  end)
  Threat._cachedThreat = nil
  check(type(liveJudgeFast) == "table" and type(liveJudgeRef) == "table",
    "1d. T.judge works with live ReadTotals and falls back cleanly when UnitDamage/UnitAttackSpeed absent")
  if type(liveJudgeFast) == "table" and type(liveJudgeRef) == "table" then
    check(liveJudgeFast.zeroTerms.white > liveJudgeRef.zeroTerms.white
        and liveJudgeFast.zeroTerms.seal_of_fury > liveJudgeRef.zeroTerms.seal_of_fury,
      "1d. T.judge uses live weaponDps (60) and weaponSpeed (1.5s) over sheet.reference")
  end

  -- 1e. Prot Paladin 1H weapon pairs (Threat.judge + Verdict.compareWeapon)
  local tot1e = protPalTotals(60, 2.0, {
    threat = {
      spellPower = 180, crit = 6, meleeCrit = 8, hit = 3, hitIncludesTalents = true,
      attackPower = 500, blockChance = 16, weaponDps = 30, weaponSpeed = 2.0,
    },
  })
  local jHiDps = Threat.judge(
    { WeaponDps = 45, WeaponSpeed = 2.0 },
    { WeaponDps = 30, WeaponSpeed = 2.0 },
    spPal60, tot1e, THREAT_WEP_MODE
  )
  check(type(jHiDps) == "table" and jHiDps.margin > 0.05 and jHiDps.state == "pos",
    "1e. Prot Paladin higher WeaponDps increases threat")

  local jFastSoF = Threat.judge(
    { WeaponDps = 35, WeaponSpeed = 1.6 },
    { WeaponDps = 35, WeaponSpeed = 2.6 },
    spPal60, tot1e, THREAT_WEP_MODE
  )
  check(type(jFastSoF) == "table"
      and jFastSoF.terms.seal_of_fury > jFastSoF.zeroTerms.seal_of_fury
      and jFastSoF.margin > 0,
    "1e. Prot Paladin faster 1H (1.6s vs 2.6s, equal DPS) increases Seal of Fury TPS")

  local swordSlow = make1HLines("Slow Prot Sword", "One-Hand", 80, 102, 2.6, "+10 Stamina") -- 35.0 DPS
  local swordFast = make1HLines("Fast Prot Sword", "One-Hand", 48, 64, 1.6, "+10 Stamina")  -- 35.0 DPS
  local vFastW, rFastW, dFastW = V.compareWeapon(swordFast, swordSlow, true, spPal60, true, nil, nil, tot1e)
  check(vFastW == "UPGRADE" and type(dFastW) == "table" and type(dFastW.tankAuthority) == "table"
      and dFastW.tankAuthority.threat.margin > 0,
    "1e. Verdict.compareWeapon prices faster 1H positively on threat (got " .. fmt(vFastW, rFastW) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. PROT PALADIN SURVIVAL (Tank.lua — SoF grantRate + boss-swing cap)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spPal60 = protPalSpec("balanced", 60, "dungeon")
  local spPal10 = protPalSpec("balanced", 10, "leveling")
  local spPal8  = protPalSpec("balanced", 8, "leveling")

  -- 2a. Tank.wordClass under { am1 = true, unmeasured = true, modeledWeapon = true }
  eq(Tank.wordClass("WeaponDps", spPal60, 60, TANK_WEP_MODE), "zero", "2a. WeaponDps == zero at L60")
  eq(Tank.wordClass("WeaponSpeed", spPal60, 60, TANK_WEP_MODE), "priced", "2a. WeaponSpeed == priced at L60")
  eq(Tank.wordClass("WeaponSpeed", spPal10, 10, TANK_WEP_MODE), "priced", "2a. WeaponSpeed == priced at L10")
  eq(Tank.wordClass("WeaponSpeed", spPal8, 8, TANK_WEP_MODE), "zero", "2a. WeaponSpeed == zero at L8 (<10)")
  eq(Tank.wordClass("WeaponSkill", spPal60, 60, TANK_WEP_MODE), nil, "2a. WeaponSkill == nil (refused)")

  -- 2b. Faster 1H (1.8s vs 2.6s, equal DPS/stats) yields positive survival margin via SoF absorb grant rate
  local totPal = protPalTotals(60, 2.6, { spellPower = 180, hit = 2 })
  local sFast = Tank.judge(
    { WeaponDps = 35, WeaponSpeed = 1.8 },
    { WeaponDps = 35, WeaponSpeed = 2.6 },
    spPal60, totPal, TANK_WEP_MODE
  )
  check(type(sFast) == "table" and sFast.margin > 0 and sFast.driving == "absorb",
    "2b. Faster 1H (1.8s vs 2.6s) yields positive survival margin driven by absorb (margin="
    .. tostring(sFast and sFast.margin) .. ", driving=" .. tostring(sFast and sFast.driving) .. ")")

  -- 2c. Boss-swing cap 1 / bossInterval (0.50/s at 2.0s boss cadence): 1.6s -> 1.4s hits cap
  -- In dungeon hit=0 -> landProb = 0.94: 0.94/1.6 = 0.5875/s >= 0.50/s, 0.94/1.4 = 0.6714/s >= 0.50/s.
  local totCap = protPalTotals(60, 1.6, { spellPower = 180, hit = 0 })
  local sCap = Tank.judge(
    { WeaponDps = 35, WeaponSpeed = 1.4 },
    { WeaponDps = 35, WeaponSpeed = 1.6 },
    spPal60, totCap, TANK_WEP_MODE
  )
  check(type(sCap) == "table" and near(sCap.margin, 0, 1e-9),
    "2c. 1.4s vs 1.6s hits 1/bossInterval cap (~0% nominal margin, got " .. tostring(sCap and sCap.margin) .. ")")
  check(type(sCap) == "table" and sCap.band > 0
      and type(sCap.bandSource) == "string" and sCap.bandSource:find("SoF", 1, true) ~= nil,
    "2c. SoF perturbations still engage when nominal hits boss-swing cap (band="
    .. tostring(sCap and sCap.band) .. ", bandSource=" .. tostring(sCap and sCap.bandSource) .. ")")

  -- 2d. WeaponDps alone yields 0% survival margin (declared zero, not refused)
  local sDpsOnly = Tank.judge(
    { WeaponDps = 50, WeaponSpeed = 2.0 },
    { WeaponDps = 30, WeaponSpeed = 2.0 },
    spPal60, protPalTotals(60, 2.0), TANK_WEP_MODE
  )
  check(type(sDpsOnly) == "table" and near(sDpsOnly.margin, 0, 1e-9) and sDpsOnly.state == "SIDEGRADE",
    "2d. WeaponDps alone yields 0% survival margin and is not refused")

  -- 2e. Tank.ReadTotals reads optional UnitAttackSpeed("player")
  local baseTankGlobals = {
    UnitHealthMax = function() return 4200 end,
    UnitArmor = function() return 6200, 6200 end,
    UnitDefense = function() return 300, 20 end,
    UnitLevel = function() return 60 end,
    GetDodgeChance = function() return 8 end,
    GetParryChance = function() return 7 end,
    GetBlockChance = function() return 16 end,
    GetShieldBlock = function() return 90 end,
    GetSpellBonusDamage = function() return 180 end,
    GetSpellBonusHealing = function() return 200 end,
  }

  Tank._cachedTank = nil
  baseTankGlobals.UnitAttackSpeed = function() return 1.8 end
  withGlobals(baseTankGlobals, function()
    local snap = Tank.ReadTotals(spPal60)
    check(type(snap) == "table" and near(snap.weaponSpeed, 1.8, 1e-9),
      "2e. Tank.ReadTotals reads UnitAttackSpeed('player') onto snap.weaponSpeed")
  end)

  Tank._cachedTank = nil
  local secretToken = {}
  baseTankGlobals.UnitAttackSpeed = function() return secretToken end
  baseTankGlobals.issecretvalue = function(v) return v == secretToken end
  withGlobals(baseTankGlobals, function()
    local snap = Tank.ReadTotals(spPal60)
    check(snap == nil and Tank._lastReason == "secret:weaponSpeed",
      "2e. Tank.ReadTotals fails closed when UnitAttackSpeed returns secret value (reason="
      .. tostring(Tank._lastReason) .. ")")
  end)
  baseTankGlobals.issecretvalue = nil

  Tank._cachedTank = nil
  baseTankGlobals.UnitAttackSpeed = false
  withGlobals(baseTankGlobals, function()
    local snap = Tank.ReadTotals(spPal60)
    check(type(snap) == "table" and snap.weaponSpeed == nil,
      "2e. Tank.ReadTotals succeeds with weaponSpeed == nil when UnitAttackSpeed is absent")
  end)
  Tank._cachedTank = nil

  -- 2f. Baseline hygiene: pair's own eq.WeaponSpeed anchors Tank.judge; missing on both fails closed
  local sAnchored = Tank.judge(
    { WeaponDps = 35, WeaponSpeed = 1.9 },
    { WeaponDps = 35, WeaponSpeed = 2.6 },
    spPal60, protPalTotals(60, 1.4, { spellPower = 180, hit = 2 }), TANK_WEP_MODE
  )
  check(type(sAnchored) == "table" and sAnchored.margin > 0,
    "2f. eq.WeaponSpeed (2.6s) anchors Tank.judge rather than totals.tank.weaponSpeed (1.4s)")

  local sMissing, _, sMissingCause = Tank.judge(
    { WeaponDps = 45, WeaponSpeed = 2.0 },
    { WeaponDps = 30 },
    spPal60, protPalTotals(60, nil), TANK_WEP_MODE
  )
  check(sMissing == nil and sMissingCause == "incomplete_totals",
    "2f. Missing weaponSpeed on both eq and totals.tank fails closed (incomplete_totals, got "
    .. tostring(sMissingCause) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. PROT PALADIN AUTHORITY (TankAuthority + Verdict.compareWeapon + Dominance)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 3a. TA.owns across the three Prot Paladin keys
  for _, wk in ipairs({ "prot", "prot_defensive", "prot_offensive" }) do
    local sp = protPalSpec("balanced", 60, "dungeon", wk)
    check(TA.owns(sp, "main hand") == true and TA.owns(sp, "one-hand") == true,
      "3a. TA.owns == true for PALADIN " .. wk .. " on main hand / one-hand")
    check(TA.owns(sp, "two-hand") == false and TA.owns(sp, "ranged") == false
        and TA.owns(sp, "off hand weapon") == false,
      "3a. TA.owns == false for PALADIN " .. wk .. " on two-hand / ranged / off hand weapon")
  end

  -- 3b. Posture adjudication: high-DPS 1H with neutral survival -> UPGRADE under threat-first,
  -- NOT_UPGRADE under balanced; fast 1H gaining SoF survival + threat clears balanced.
  local spThr = protPalSpec("threat-first", 60, "dungeon")
  local spBal = protPalSpec("balanced", 60, "dungeon")
  local totP = protPalTotals(60, 2.8, {
    spellPower = 350, hit = 0,
    threat = {
      spellPower = 350, crit = 6, meleeCrit = 8, hit = 0, hitIncludesTalents = true,
      attackPower = 500, blockChance = 16, weaponDps = 30, weaponSpeed = 2.8,
    },
  })

  local wLo = make1HLines("Base Prot Sword", "One-Hand", 74, 94, 2.8, "+10 Stamina")         -- 30.0 DPS
  local wHiSameSpd = make1HLines("Heavy Prot Sword", "One-Hand", 122, 158, 2.8, "+10 Stamina") -- 50.0 DPS
  local wFastBoth  = make1HLines("Fast Upgrade Sword", "One-Hand", 70, 101, 1.9, "+10 Stamina") -- 45.0 DPS

  local vThr, rThr, dThr = V.compareWeapon(wHiSameSpd, wLo, true, spThr, true, nil, nil, totP)
  check(vThr == "UPGRADE" and type(dThr) == "table" and type(dThr.tankAuthority) == "table"
      and dThr.tankAuthority.threat.state == "pos" and dThr.tankAuthority.survival.state == "neu",
    "3b. High-DPS 1H (neutral survival) is UPGRADE under threat-first (got " .. fmt(vThr, rThr) .. ")")

  local vBal, rBal, dBal = V.compareWeapon(wHiSameSpd, wLo, true, spBal, true, nil, nil, totP)
  check(vBal == "NOT_UPGRADE" and type(dBal) == "table" and type(dBal.tankAuthority) == "table"
      and dBal.tankAuthority.threat.state == "pos" and dBal.tankAuthority.survival.state == "neu",
    "3b. High-DPS 1H (neutral survival) is NOT_UPGRADE under balanced (got " .. fmt(vBal, rBal) .. ")")

  local vFastBal, rFastBal, dFastBal = V.compareWeapon(wFastBoth, wLo, true, spBal, true, nil, nil, totP)
  check(vFastBal == "UPGRADE" and type(dFastBal) == "table" and type(dFastBal.tankAuthority) == "table"
      and dFastBal.tankAuthority.survival.state == "pos" and dFastBal.tankAuthority.threat.state == "pos",
    "3b. Fast 1H (1.9s vs 2.8s) gaining SoF survival + threat clears balanced (got " .. fmt(vFastBal, rFastBal) .. ")")

  -- 3c. Dominance composition: WeaponDps, WeaponSpeed, Armor, and posture respect
  local domOk, domOkClause, domOkDet = TA.decide(
    { WeaponDps = 30.2, WeaponSpeed = 2.0, Armor = 200, Stamina = 16 },
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Armor = 200, Stamina = 15 },
    spBal, totP, "main hand"
  )
  check(domOk == "UPGRADE" and type(domOkDet) == "table"
      and domOkDet.tankAuthority.dominance == "upgrade",
    "3c. Strict dominance UPGRADE with +1 Stam and no WeaponDps/WeaponSpeed/Armor loss (got "
    .. fmt(domOk, domOkClause) .. ")")

  local domLoseDps, domLoseDpsClause, domLoseDpsDet = TA.decide(
    { WeaponDps = 29.8, WeaponSpeed = 2.0, Armor = 200, Stamina = 16, SpellPower = 1 },
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Armor = 200, Stamina = 15, SpellPower = 0 },
    spBal, totP, "main hand"
  )
  check(domLoseDps == "NOT_UPGRADE" and type(domLoseDpsDet) == "table"
      and domLoseDpsDet.tankAuthority.dominance == nil,
    "3c. Losing WeaponDps blocks strict dominance (got " .. fmt(domLoseDps, domLoseDpsClause) .. ")")

  local domLoseSpd, domLoseSpdClause, domLoseSpdDet = TA.decide(
    { WeaponDps = 30.0, WeaponSpeed = 1.95, Armor = 200, Stamina = 16 },
    { WeaponDps = 30.0, WeaponSpeed = 2.00, Armor = 200, Stamina = 15 },
    spBal, totP, "main hand"
  )
  check(domLoseSpd == "NOT_UPGRADE" and type(domLoseSpdDet) == "table"
      and domLoseSpdDet.tankAuthority.dominance == nil,
    "3c. WeaponSpeed is not ignored in strictStatRelation (blocks dominance, got "
    .. fmt(domLoseSpd, domLoseSpdClause) .. ")")

  local domLoseArm, domLoseArmClause, domLoseArmDet = TA.decide(
    { WeaponDps = 30.2, WeaponSpeed = 2.0, Armor = 199, Stamina = 16 },
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Armor = 200, Stamina = 15 },
    spBal, totP, "main hand"
  )
  check(domLoseArm == "NOT_UPGRADE" and type(domLoseArmDet) == "table"
      and domLoseArmDet.tankAuthority.dominance == nil,
    "3c. Losing Armor blocks strict dominance (got " .. fmt(domLoseArm, domLoseArmClause) .. ")")

  -- Posture respected: threat-only sub-band gain does NOT trigger dominance under balanced, DOES under threat-first
  local domThrOnlyBal, _, domThrOnlyBalDet = TA.decide(
    { WeaponDps = 30.5, WeaponSpeed = 2.0, Armor = 200, Stamina = 15 },
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Armor = 200, Stamina = 15 },
    spBal, totP, "main hand"
  )
  check(domThrOnlyBal == "NOT_UPGRADE" and type(domThrOnlyBalDet) == "table"
      and domThrOnlyBalDet.tankAuthority.dominance == nil,
    "3c. Threat-only dominance does NOT fire under balanced")

  local domThrOnlyThr, _, domThrOnlyThrDet = TA.decide(
    { WeaponDps = 30.5, WeaponSpeed = 2.0, Armor = 200, Stamina = 15 },
    { WeaponDps = 30.0, WeaponSpeed = 2.0, Armor = 200, Stamina = 15 },
    spThr, totP, "main hand"
  )
  check(domThrOnlyThr == "UPGRADE" and type(domThrOnlyThrDet) == "table"
      and domThrOnlyThrDet.tankAuthority.dominance == "upgrade",
    "3c. Threat-only dominance fires under threat-first")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. RETRIBUTION PALADIN (Physical + PhysicalAuthority + compareWeapon — Result 3)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 4a. Constants & rank tables
  check(near(P.SOR_SP_LOW, 0.0765, 1e-9), "4a. P.SOR_SP_LOW == 0.0765")
  check(near(P.SOR_SP_HIGH, 0.12, 1e-9), "4a. P.SOR_SP_HIGH == 0.12")
  check(near(P.SOR_SP_MEAN, 0.09825, 1e-9), "4a. P.SOR_SP_MEAN == 0.09825")
  check(near(P.JOR_SP_COEF, 0.42, 1e-9), "4a. P.JOR_SP_COEF == 0.42")
  check(near(P.sorBase(49), 35.25, 1e-9) and P.SOR_RANKS[7].measured == true,
    "4a. P.sorBase(49) == 35.25 (R7 measured)")
  check(near(P.jorBase(49), 134.5, 1e-9) and P.JOR_RANKS[6].measured == true,
    "4a. P.jorBase(49) == 134.5 (R7 measured)")
  check(P.jorBase(9) == 0, "4a. P.jorBase(9) == 0 (unlocks L10)")

  -- 4b. Speed-independent SoR per swing: at L4 (instantShare == 0), faster 2H (2.4s vs 3.6s) of
  -- identical DPS produces strictly higher Ret DPS (margin > 0).
  local spRet4 = retPalSpec(4, "leveling")
  local totRet4 = retTotals(4, 100, 8.0, 3.6, 0, 5, 0)
  local twoH4Slow = make2HLines("Slow Starter 2H", 24, 34, 3.6) -- 8.055 DPS -> use exact: 8.0 * 3.6 = 28.8 -> 24..34? Let's pass direct table + tooltip
  local twoH4Fast = make2HLines("Fast Starter 2H", 16, 22, 2.4)
  -- Exact equal-DPS via P.judge and also via Verdict.compareWeapon
  local jRet4 = P.judge(
    { WeaponDps = 8.0, WeaponSpeed = 2.4 },
    { WeaponDps = 8.0, WeaponSpeed = 3.6 },
    spRet4, totRet4, PHYS_WEP_MODE_2H
  )
  check(type(jRet4) == "table" and jRet4.margin > 0.02,
    "4b. L4 Ret faster 2H (2.4s vs 3.6s, equal DPS) gives strictly higher DPS via SoR (margin="
    .. tostring(jRet4 and jRet4.margin) .. ")")

  local vRet4, rRet4, dRet4 = V.compareWeapon(
    make2HLines("Fast Starter 2H", 15, 23, 2.4), -- 19/2.4 = 7.917 -> 7.9 DPS
    make2HLines("Slow Starter 2H", 23, 34, 3.6), -- 28.5/3.6 = 7.917 -> 7.9 DPS
    true, spRet4, true, nil, nil, totRet4
  )
  check(vRet4 == "UPGRADE" and type(dRet4) == "table" and type(dRet4.physicalAuthority) == "table"
      and dRet4.physicalAuthority.margin > 0.02,
    "4b. Verdict.compareWeapon L4 Ret faster 2H beats slow 2H of equal DPS (got " .. fmt(vRet4, rRet4) .. ")")
  check(type(twoH4Slow) == "table" and type(twoH4Fast) == "table", "4b. 2H lines constructed")

  -- 4c. L49 / L60: slow vs fast 2H balances melee instants (3.3 AP norm) against faster SoR swing rate,
  -- and SoR/JoR perturbations engage in the band.
  local spRet49 = retPalSpec(49, "dungeon")
  local totRet49NoSP = retTotals(49, 1200, 55.0, 2.4, 0, 12, 2)
  local totRet49HiSP = retTotals(49, 1200, 55.0, 2.4, 220, 12, 2)
  local jSlowVsFastNoSP = P.judge(
    { WeaponDps = 55.0, WeaponSpeed = 3.6 },
    { WeaponDps = 55.0, WeaponSpeed = 2.4 },
    spRet49, totRet49NoSP, PHYS_WEP_MODE_2H
  )
  local jSlowVsFastHiSP = P.judge(
    { WeaponDps = 55.0, WeaponSpeed = 3.6 },
    { WeaponDps = 55.0, WeaponSpeed = 2.4 },
    spRet49, totRet49HiSP, PHYS_WEP_MODE_2H
  )
  check(type(jSlowVsFastNoSP) == "table" and type(jSlowVsFastHiSP) == "table",
    "4c. L49 Ret slow vs fast 2H evaluates cleanly")
  -- Re-baselined (SS cast-cadence divisor, card §9.2): the ret slow-vs-fast sign
  -- flips inside the band — ret's Seal of Righteousness cadence term (1/sActual)
  -- now outweighs the smaller constant-cadence instant channel. Ret is the named
  -- exception to the "slow still wins" pin (which covers the pure-physical
  -- profiles): measured noSP = -0.483% inside band 0.694% (SIDEGRADE), hiSP =
  -- -2.121% (still shrinks as the SoR SP pool rises).
  check(jSlowVsFastNoSP.state == "SIDEGRADE" and math.abs(jSlowVsFastNoSP.margin) <= jSlowVsFastNoSP.band
      and jSlowVsFastHiSP.margin < jSlowVsFastNoSP.margin,
    "4c. L49 Ret slow vs fast 2H is speed-neutral inside the band and the SoR SP pool shrinks it (noSP="
    .. tostring(jSlowVsFastNoSP.margin) .. ", band=" .. tostring(jSlowVsFastNoSP.band)
    .. ", hiSP=" .. tostring(jSlowVsFastHiSP.margin) .. ")")

  -- Verify SoR/JoR perturbations engage: SP coefficient perturbation only fires when SP > 0 or dSP ~= 0,
  -- and rank base / Judgement cadence widen band on SP/speed swaps.
  local spRet60 = retPalSpec(60, "dungeon")
  local totRet60 = retTotals(60, 1000, 50.0, 3.3, 0, 14, 3)
  local jSpSwap = P.judge(
    { WeaponDps = 50.0, WeaponSpeed = 3.3, SpellPower = 60 },
    { WeaponDps = 50.0, WeaponSpeed = 3.3, SpellPower = 0 },
    spRet60, totRet60, PHYS_WEP_MODE_2H
  )
  -- Dec 24, 2026: the ret spell component's band legs are named "Ret spell ..."
  -- (rank base / SP coefficient; the component now covers Holy Strike too),
  -- plus the Judgement and Holy Strike cadence legs.
  check(type(jSpSwap) == "table" and jSpSwap.margin > 0.01 and jSpSwap.band > 0
      and type(jSpSwap.bandSource) == "string"
      and (jSpSwap.bandSource:find("Ret spell", 1, true) ~= nil
        or jSpSwap.bandSource:find("Judgement cadence", 1, true) ~= nil
        or jSpSwap.bandSource:find("Holy Strike cadence", 1, true) ~= nil),
    "4c. Ret +SP weapon swap engages Ret spell / Judgement / Holy Strike band perturbations (band="
    .. tostring(jSpSwap and jSpSwap.band) .. ", bandSource=" .. tostring(jSpSwap and jSpSwap.bandSource) .. ")")

  -- Compare L9 (< 10, no JoR) vs L10 (>= 10, Judgement cadence perturbation engages) on +SP weapon
  local spRet9  = retPalSpec(9, "leveling")
  local spRet10 = retPalSpec(10, "leveling")
  local jSp9 = P.judge(
    { WeaponDps = 15.0, WeaponSpeed = 3.0, SpellPower = 20 },
    { WeaponDps = 15.0, WeaponSpeed = 3.0, SpellPower = 0 },
    spRet9, retTotals(9, 150, 15.0, 3.0, 0, 5, 0), PHYS_WEP_MODE_2H
  )
  local jSp10 = P.judge(
    { WeaponDps = 15.0, WeaponSpeed = 3.0, SpellPower = 20 },
    { WeaponDps = 15.0, WeaponSpeed = 3.0, SpellPower = 0 },
    spRet10, retTotals(10, 150, 15.0, 3.0, 0, 5, 0), PHYS_WEP_MODE_2H
  )
  check(type(jSp9) == "table" and type(jSp10) == "table" and jSp10.margin ~= jSp9.margin,
    "4c. L10 JoR unlocks and alters Ret +SP weapon margin vs L9")

  -- 4d. Ret SP scaling on modeled weapons vs unmeasured on armour
  local retPlain2H = make2HLines("Plain Ret 2H", 130, 200, 3.3, "+15 Strength") -- 50.0 DPS
  local retSp2H    = make2HLines("Spellpower Ret 2H", 130, 200, 3.3, "+15 Strength", "+40 Spell Power")
  local vRetSp, rRetSp, dRetSp = V.compareWeapon(retSp2H, retPlain2H, true, spRet60, true, nil, nil, totRet60)
  check(vRetSp == "UPGRADE" and type(dRetSp) == "table" and type(dRetSp.physicalAuthority) == "table"
      and dRetSp.physicalAuthority.margin > 0.015,
    "4d. Ret 2H with +40 Spell Power decisively beats identical 2H without SP (got "
    .. fmt(vRetSp, rRetSp) .. ")")

  local armTok, armClause, armDet = PA.decide(
    { Armor = 600, Strength = 20, SpellPower = 40 },
    { Armor = 600, Strength = 20, SpellPower = 0 },
    spRet60, totRet60, "chest"
  )
  -- Dec 24, 2026 (the armour-pair fix): +40 SpellPower on an armour pair is
  -- now a real physical-DPS gain for Ret — UPGRADE, priced, no longer named
  -- unmeasured on the verdict line.
  check(armTok == "UPGRADE" and type(armDet) == "table" and type(armDet.physicalAuthority) == "table",
    "4d. Ret armour +40 SpellPower is UPGRADE under PhysicalAuthority")
  if type(armDet) == "table" and type(armDet.physicalAuthority) == "table" then
    local foundSpIgnored = false
    for _, w in ipairs(armDet.physicalAuthority.ignored or {}) do
      if w == "SpellPower" then foundSpIgnored = true end
    end
    check(not foundSpIgnored
        and type(armClause) == "string"
        and armClause:find("Spell Power not measured", 1, true) == nil
        and armDet.physicalAuthority.margin > 0.01,
      "4d. Ret armour prices SpellPower (not named unmeasured; margin="
      .. tostring(armDet.physicalAuthority.margin) .. ", clause=" .. tostring(armClause) .. ")")
  end
  eq(P.wordClass("SpellPower", P.profileFor(spRet60), PHYS_ARMOUR_MODE), "priced",
    "4d. P.wordClass SpellPower == priced in Ret armour mode")
  eq(P.wordClass("SpellPower", P.profileFor(spRet60), PHYS_WEP_MODE_2H), "priced",
    "4d. P.wordClass SpellPower == priced in Ret modeledWeapon mode")

  -- 4e. P.ReadTotals reads optional GetSpellBonusDamage(2) for Ret (and fails closed when secret)
  local basePhysGlobals = {
    UnitLevel = function() return 60 end,
    UnitAttackPower = function() return 900, 0, 0 end,
    GetCritChance = function() return 14 end,
    UnitDamage = function() return 310, 350 end, -- mean 330 / 3.3 = 100 dps; own = 100 - 900/14 = 35.714
    UnitAttackSpeed = function() return 3.3 end,
    GetMeleeHaste = function() return 0 end,
    Verdict = { playerHitPercent = function() return 2 end, playerExpertisePercent = function() return 0 end },
  }

  P._cachedPhysical = nil
  basePhysGlobals.GetSpellBonusDamage = function(school)
    if school == 2 then return 120 end
    return 0
  end
  withGlobals(basePhysGlobals, function()
    local snap = P.ReadTotals(spRet60)
    check(type(snap) == "table" and near(snap.spellPower, 120, 1e-9),
      "4e. P.ReadTotals reads GetSpellBonusDamage(2) for Ret")
  end)

  P._cachedPhysical = nil
  local secSP = {}
  basePhysGlobals.GetSpellBonusDamage = function() return secSP end
  basePhysGlobals.issecretvalue = function(v) return v == secSP end
  withGlobals(basePhysGlobals, function()
    local snap = P.ReadTotals(spRet60)
    check(snap == nil, "4e. P.ReadTotals fails closed when GetSpellBonusDamage(2) returns secret")
  end)
  basePhysGlobals.issecretvalue = nil

  P._cachedPhysical = nil
  basePhysGlobals.GetSpellBonusDamage = false
  withGlobals(basePhysGlobals, function()
    local snap = P.ReadTotals(spRet60)
    check(type(snap) == "table" and snap.spellPower == nil,
      "4e. P.ReadTotals succeeds with spellPower == nil when GetSpellBonusDamage absent")
  end)
  P._cachedPhysical = nil

  -- 4f. PA.owns for Ret Paladin
  check(PA.owns(spRet60, "main hand") == true
      and PA.owns(spRet60, "one-hand") == true
      and PA.owns(spRet60, "two-hand") == true,
    "4f. PA.owns == true for Ret on main hand / one-hand / two-hand")
  check(PA.owns(spRet60, "ranged") == false
      and PA.owns(spRet60, "off hand weapon") == false,
    "4f. PA.owns == false for Ret on ranged / off hand weapon")

  -- 4g. Ret dominance composition: WeaponDps, WeaponSpeed, and Armor losses block strict dominance
  local domRetOk, domRetOkCl, domRetOkDet = PA.decide(
    { WeaponDps = 50.0, WeaponSpeed = 3.3, Armor = 200, Strength = 11 },
    { WeaponDps = 50.0, WeaponSpeed = 3.3, Armor = 200, Strength = 10 },
    spRet60, totRet60, "two-hand"
  )
  check(domRetOk == "UPGRADE" and type(domRetOkDet) == "table"
      and domRetOkDet.physicalAuthority.dominance == "upgrade",
    "4g. Ret +1 Strength strict dominance UPGRADE (got " .. fmt(domRetOk, domRetOkCl) .. ")")

  local domRetDps, domRetDpsCl, domRetDpsDet = PA.decide(
    { WeaponDps = 49.9, WeaponSpeed = 3.3, Armor = 200, Strength = 12 },
    { WeaponDps = 50.0, WeaponSpeed = 3.3, Armor = 200, Strength = 10 },
    spRet60, totRet60, "two-hand"
  )
  check(domRetDps == "NOT_UPGRADE" and type(domRetDpsDet) == "table"
      and domRetDpsDet.physicalAuthority.dominance == nil,
    "4g. Ret losing WeaponDps blocks strict dominance (got " .. fmt(domRetDps, domRetDpsCl) .. ")")

  local domRetSpd, domRetSpdCl, domRetSpdDet = PA.decide(
    { WeaponDps = 50.0, WeaponSpeed = 3.25, Armor = 200, Strength = 12 },
    { WeaponDps = 50.0, WeaponSpeed = 3.30, Armor = 200, Strength = 10 },
    spRet60, totRet60, "two-hand"
  )
  check(domRetSpd == "NOT_UPGRADE" and type(domRetSpdDet) == "table"
      and domRetSpdDet.physicalAuthority.dominance == nil,
    "4g. Ret losing WeaponSpeed blocks strict dominance (got " .. fmt(domRetSpd, domRetSpdCl) .. ")")

  local domRetArm, domRetArmCl, domRetArmDet = PA.decide(
    { WeaponDps = 50.0, WeaponSpeed = 3.3, Armor = 199, Strength = 11 },
    { WeaponDps = 50.0, WeaponSpeed = 3.3, Armor = 200, Strength = 10 },
    spRet60, totRet60, "two-hand"
  )
  check(domRetArm == "NOT_UPGRADE" and type(domRetArmDet) == "table"
      and domRetArmDet.physicalAuthority.dominance == nil,
    "4g. Ret losing Armor blocks strict dominance (got " .. fmt(domRetArm, domRetArmCl) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. BEST IN BAGS (BestSet.lua — Prot Paladin + Ret Paladin + Pareto Guard)
-- ═══════════════════════════════════════════════════════════════════════════
do
  -- 5a. Prot Paladin wearing 1H + Shield unlocks 16 & 17, keeps 18 locked, excludes 2H, picks 1H + Shield upgrades
  local spPalThr = protPalSpec("threat-first", 60, "dungeon")
  local totPal60 = protPalTotals(60, 2.8, {
    spellPower = 350, hit = 0,
    threat = {
      spellPower = 350, crit = 6, meleeCrit = 8, hit = 0, hitIncludesTalents = true,
      attackPower = 500, blockChance = 16, weaponDps = 30, weaponSpeed = 2.8,
    },
  })
  local worn1H = {
    id = 20101, name = "Old Prot 1H", equipLoc = "INVTYPE_WEAPON",
    lines = make1HLines("Old Prot 1H", "One-Hand", 74, 94, 2.8, "+10 Stamina"), -- 30.0 DPS
  }
  local wornShield = {
    id = 20102, name = "Old Prot Shield", equipLoc = "INVTYPE_SHIELD",
    lines = { "Old Prot Shield", "Off Hand", "Shield", "1500 Armor", "+30 Block", "+10 Stamina" },
  }
  local upg1H = {
    id = 20103, name = "Upgrade Prot 1H", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Upgrade Prot 1H", "One-Hand", 80, 110, 1.9, "+12 Stamina", "+20 Spell Power"), -- 50.0 DPS
  }
  local upgShield = {
    id = 20104, name = "Upgrade Prot Shield", equipLoc = "INVTYPE_SHIELD", bag = 0, slot = 2, canUse = true,
    lines = { "Upgrade Prot Shield", "Off Hand", "Shield", "2500 Armor", "+70 Block", "+24 Stamina", "+15 Spell Power" },
  }
  local trap2H = {
    id = 20105, name = "Forbidden Prot 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 3, canUse = true,
    lines = make2HLines("Forbidden Prot 2H", 200, 280, 3.6, "+40 Stamina", "+50 Spell Power"),
  }

  local resProt = BS.FindBestSet({
    spec = spPalThr,
    totals = totPal60,
    wornBySlot = { [16] = worn1H, [17] = wornShield },
    bagItems = { upg1H, upgShield, trap2H },
  })
  check(resProt.lockedSlots[16] == nil and resProt.lockedSlots[17] == nil
      and resProt.lockedSlots[18] == "weapon_locked",
    "5a. Prot Paladin BestSet unlocks slots 16 & 17 and locks slot 18")
  local got16, got17 = nil, nil
  for _, sw in ipairs(resProt.swaps or {}) do
    if sw.equipSlot == 16 then got16 = sw.id end
    if sw.equipSlot == 17 then got17 = sw.id end
  end
  check(resProt.status == "proposal" and got16 == 20103 and got17 == 20104,
    "5a. Prot Paladin BestSet picks 1H (20103) + Shield (20104) and excludes 2H (20105)")

  -- Also check balanced posture picks fast +SP 1H upgrade
  local resProtBal = BS.FindBestSet({
    spec = protPalSpec("balanced", 60, "dungeon"),
    totals = totPal60,
    wornBySlot = { [16] = worn1H, [17] = wornShield },
    bagItems = { upg1H, trap2H },
  })
  check(resProtBal.status == "proposal" and #resProtBal.swaps == 1 and resProtBal.swaps[1].id == 20103,
    "5a. Prot Paladin BestSet under balanced picks 1H upgrade (20103)")

  -- 5b. Prot Paladin wearing unreadable/speedless 1H locks slot 16 (unreadable_worn) and still searches armour/shield
  local speedlessWorn16 = {
    id = 20110, name = "Speedless Worn Sword", equipLoc = "INVTYPE_WEAPON",
    lines = { "Speedless Worn Sword", "One-Hand  Sword", "60 - 84 Damage", "(30.0 damage per second)", "+10 Stamina" },
  }
  local totNoSpeed = protPalTotals(60, nil, {
    spellPower = 180, hit = 2,
    threat = {
      spellPower = 180, crit = 6, meleeCrit = 8, hit = 2, hitIncludesTalents = true,
      attackPower = 500, blockChance = 16, weaponDps = 30, weaponSpeed = nil,
    },
  })
  local resDeg = BS.FindBestSet({
    spec = protPalSpec("balanced", 60, "dungeon"),
    totals = totNoSpeed,
    wornBySlot = { [16] = speedlessWorn16, [17] = wornShield },
    bagItems = { upg1H, upgShield },
  })
  check(resDeg.lockedSlots[16] == "unreadable_worn" and resDeg.lockedSlots[17] == nil,
    "5b. Prot Paladin wearing speedless 1H locks slot 16 as unreadable_worn (got "
    .. tostring(resDeg.lockedSlots[16]) .. ")")
  check(resDeg.status == "proposal" and #resDeg.swaps == 1 and resDeg.swaps[1].id == 20104,
    "5b. Prot Paladin BestSet still searches and upgrades shield (20104) when slot 16 is unreadable_worn")

  -- 5c. Ret Paladin wearing 2H unlocks slots 16 & 17 (cross-config bundle), locks 18, picks +SP 2H, does NOT leak armour SP
  local spRet60 = retPalSpec(60, "dungeon")
  local totRet60 = retTotals(60, 1000, 40.0, 3.3, 0, 14, 3)
  local wornRet2H = {
    id = 20201, name = "Old Ret 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Old Ret 2H", 110, 154, 3.3, "+10 Strength"), -- 40.0 DPS
  }
  local wornRetChest = {
    id = 20202, name = "Old Ret Chest", equipLoc = "INVTYPE_CHEST",
    lines = { "Old Ret Chest", "Chest", "Plate", "600 Armor", "+20 Strength", "+15 Stamina" },
  }
  local bagRet2H = {
    id = 20203, name = "Spellpower Ret 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
    lines = make2HLines("Spellpower Ret 2H", 132, 198, 3.3, "+10 Strength", "+50 Spell Power"), -- 50.0 DPS + 50 SP
  }
  local bagRetChestWithSP = {
    id = 20204, name = "SP Chest", equipLoc = "INVTYPE_CHEST", bag = 0, slot = 2, canUse = true,
    lines = { "SP Chest", "Chest", "Plate", "600 Armor", "+20 Strength", "+15 Stamina", "+60 Spell Power" },
  }
  local resRet = BS.FindBestSet({
    spec = spRet60,
    totals = totRet60,
    wornBySlot = { [16] = wornRet2H, [5] = wornRetChest },
    bagItems = { bagRet2H, bagRetChestWithSP },
  })
  check(resRet.lockedSlots[16] == nil and resRet.lockedSlots[17] == nil
      and resRet.lockedSlots[18] == "weapon_locked",
    "5c. Ret Paladin BestSet unlocks slots 16 & 17 (cross-config) and locks slot 18")
  -- Dec 24, 2026: with the Ret spell component priced on armour pairs, the
  -- equal-Str/Sta +60 SP chest is a real gain too — BestSet proposes BOTH the
  -- +SP 2H (20203) and the +60 SP chest (20204).
  local retSwapIds = {}
  for _, sw in ipairs(resRet.swaps or {}) do retSwapIds[sw.id] = true end
  check(resRet.status == "proposal" and #resRet.swaps == 2
      and retSwapIds[20203] == true and retSwapIds[20204] == true,
    "5c. Ret Paladin BestSet picks +SP 2H (20203) AND the +60 SP chest (20204) (got "
    .. tostring(#resRet.swaps) .. " swaps)")

  -- Also test chest +10 Strength +60 SpellPower vs +10 Strength alone to confirm armour SpellPower
  -- never leaks into netDelta (identical eval.margin, SpellPower reported as ignored).
  local bagRetChestStrOnly = {
    id = 20205, name = "Str Chest", equipLoc = "INVTYPE_CHEST", bag = 0, slot = 3, canUse = true,
    lines = { "Str Chest", "Chest", "Plate", "600 Armor", "+30 Strength", "+15 Stamina" },
  }
  local bagRetChestStrSP = {
    id = 20206, name = "Str+SP Chest", equipLoc = "INVTYPE_CHEST", bag = 0, slot = 4, canUse = true,
    lines = { "Str+SP Chest", "Chest", "Plate", "600 Armor", "+30 Strength", "+15 Stamina", "+60 Spell Power" },
  }
  local resRetArmOnly = BS.FindBestSet({
    spec = spRet60,
    totals = totRet60,
    wornBySlot = { [16] = wornRet2H, [5] = wornRetChest },
    bagItems = { bagRetChestStrOnly },
  })
  local resRetArmLeak = BS.FindBestSet({
    spec = spRet60,
    totals = totRet60,
    wornBySlot = { [16] = wornRet2H, [5] = wornRetChest },
    bagItems = { bagRetChestStrSP },
  })
  local armHasSP = false
  for _, w in ipairs(resRetArmLeak.ignored or {}) do
    if w == "SpellPower" then armHasSP = true end
  end
  -- Dec 24, 2026: the old "armour SpellPower is ignored in BestSet" fence is
  -- retired with the model change — the +60 SP chest now scores HIGHER than
  -- the Str-only chest and SpellPower is not in the ignored list.
  check(resRetArmOnly.status == "proposal" and resRetArmLeak.status == "proposal"
      and resRetArmLeak.eval.margin > resRetArmOnly.eval.margin
      and not armHasSP,
    "5c. Ret Paladin armour SpellPower counts in BestSet netDelta (leak margin "
      .. tostring(resRetArmLeak.eval.margin) .. " vs Str-only " .. tostring(resRetArmOnly.eval.margin) .. ")")

  -- 5d. Non-monotonic WeaponSpeed Pareto guard in BestSet (Prot Paladin + Ret Paladin)
  -- Prot Paladin: fast 1.9s vs slow 2.8s equal-DPS 1H regardless of bag order -> always picks faster 1.9s
  local palFast = {
    id = 20301, name = "Fast Prot Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 1, canUse = true,
    lines = make1HLines("Fast Prot Sword", "One-Hand", 66, 86, 1.9, "+12 Stamina"), -- 40.0 DPS
  }
  local palSlow = {
    id = 20302, name = "Slow Prot Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 2, canUse = true,
    lines = make1HLines("Slow Prot Sword", "One-Hand", 98, 126, 2.8, "+12 Stamina"), -- 40.0 DPS
  }
  local resPalOrderA = BS.FindBestSet({
    spec = protPalSpec("balanced", 60, "dungeon"),
    totals = totPal60,
    wornBySlot = { [16] = worn1H, [17] = wornShield },
    bagItems = { palFast, palSlow },
  })
  local resPalOrderB = BS.FindBestSet({
    spec = protPalSpec("balanced", 60, "dungeon"),
    totals = totPal60,
    wornBySlot = { [16] = worn1H, [17] = wornShield },
    bagItems = { palSlow, palFast },
  })
  check(resPalOrderA.status == "proposal" and #resPalOrderA.swaps == 1 and resPalOrderA.swaps[1].id == 20301,
    "5d. Prot Paladin BestSet picks fast 1.9s sword when fast comes first (got "
    .. tostring(resPalOrderA.swaps and resPalOrderA.swaps[1] and resPalOrderA.swaps[1].id) .. ")")
  check(resPalOrderB.status == "proposal" and #resPalOrderB.swaps == 1 and resPalOrderB.swaps[1].id == 20301,
    "5d. Prot Paladin BestSet picks fast 1.9s sword when slow comes first (got "
    .. tostring(resPalOrderB.swaps and resPalOrderB.swaps[1] and resPalOrderB.swaps[1].id) .. ")")

  -- Also test asymmetric stats where slow carries more Stamina (+12 vs +10): slow MUST NOT
  -- Pareto-prune fast (1.9s) despite having >= every non-speed stat; fast still wins via SoF.
  local palSlowMoreStam = {
    id = 20303, name = "Slow +12 Sta Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 3, canUse = true,
    lines = make1HLines("Slow +12 Sta Sword", "One-Hand", 98, 126, 2.8, "+12 Stamina"), -- 40.0 DPS
  }
  local palFastLessStam = {
    id = 20304, name = "Fast +10 Sta Sword", equipLoc = "INVTYPE_WEAPON", bag = 0, slot = 4, canUse = true,
    lines = make1HLines("Fast +10 Sta Sword", "One-Hand", 66, 86, 1.9, "+10 Stamina"), -- 40.0 DPS
  }
  local resPalAsym = BS.FindBestSet({
    spec = protPalSpec("balanced", 60, "dungeon"),
    totals = totPal60,
    wornBySlot = { [16] = worn1H, [17] = wornShield },
    bagItems = { palSlowMoreStam, palFastLessStam },
  })
  check(resPalAsym.status == "proposal" and #resPalAsym.swaps == 1 and resPalAsym.swaps[1].id == 20304,
    "5d. Prot Paladin slow +12 Sta sword does not Pareto-prune fast +10 Sta sword (got "
    .. tostring(resPalAsym.swaps and resPalAsym.swaps[1] and resPalAsym.swaps[1].id) .. ")")

  -- Ret Paladin at L4 (SoR favors faster 2H): preserves fast vs slow equal-DPS 2H regardless of bag order
  local spRet4 = retPalSpec(4, "leveling")
  local totRet4 = retTotals(4, 100, 6.0, 3.0, 0, 5, 0)
  local wornRet4 = {
    id = 20310, name = "Worn L4 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Worn L4 2H", 15, 21, 3.0), -- 6.0 DPS
  }
  local retFast = {
    id = 20311, name = "Fast L4 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
    lines = make2HLines("Fast L4 2H", 16, 22, 2.4, "+2 Strength"), -- 7.9 DPS
  }
  local retSlow = {
    id = 20312, name = "Slow L4 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 2, canUse = true,
    lines = make2HLines("Slow L4 2H", 24, 33, 3.6, "+2 Strength"), -- 7.9 DPS
  }
  local resRetOrderA = BS.FindBestSet({
    spec = spRet4, totals = totRet4,
    wornBySlot = { [16] = wornRet4 },
    bagItems = { retFast, retSlow },
  })
  local resRetOrderB = BS.FindBestSet({
    spec = spRet4, totals = totRet4,
    wornBySlot = { [16] = wornRet4 },
    bagItems = { retSlow, retFast },
  })
  check(resRetOrderA.status == "proposal" and #resRetOrderA.swaps == 1 and resRetOrderA.swaps[1].id == 20311,
    "5d. Ret Paladin L4 BestSet picks faster 2.4s 2H when fast comes first (got "
    .. tostring(resRetOrderA.swaps and resRetOrderA.swaps[1] and resRetOrderA.swaps[1].id) .. ")")
  check(resRetOrderB.status == "proposal" and #resRetOrderB.swaps == 1 and resRetOrderB.swaps[1].id == 20311,
    "5d. Ret Paladin L4 BestSet picks faster 2.4s 2H when slow comes first (got "
    .. tostring(resRetOrderB.swaps and resRetOrderB.swaps[1] and resRetOrderB.swaps[1].id) .. ")")

  -- Asymmetric Pareto guard for Ret L4: slow 3.6s has +3 Strength vs fast 2.4s +2 Strength;
  -- slow MUST NOT Pareto-prune fast despite >= every non-speed stat.
  local retSlowMoreStr = {
    id = 20313, name = "Slow L4 +3 Str 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 3, canUse = true,
    lines = make2HLines("Slow L4 +3 Str 2H", 24, 33, 3.6, "+3 Strength"), -- 7.9 DPS
  }
  local retFastLessStr = {
    id = 20314, name = "Fast L4 +2 Str 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 4, canUse = true,
    lines = make2HLines("Fast L4 +2 Str 2H", 16, 22, 2.4, "+2 Strength"), -- 7.9 DPS
  }
  local resRetAsym = BS.FindBestSet({
    spec = spRet4, totals = totRet4,
    wornBySlot = { [16] = wornRet4 },
    bagItems = { retSlowMoreStr, retFastLessStr },
  })
  check(resRetAsym.status == "proposal" and #resRetAsym.swaps == 1 and resRetAsym.swaps[1].id == 20314,
    "5d. Ret L4 slow +3 Str 2H does not Pareto-prune fast +2 Str 2H (got "
    .. tostring(resRetAsym.swaps and resRetAsym.swaps[1] and resRetAsym.swaps[1].id) .. ")")

  -- Ret Paladin L60: slow 3.6s (80 DPS, +15 Str) vs fast 2.4s (80 DPS, +15 Str) — slow wins via instants,
  -- and Pareto guard preserves both speeds regardless of bag order.
  local totRet60Hi = retTotals(60, 1200, 60.0, 3.3, 0, 14, 3)
  local wornRet2H60 = {
    id = 20320, name = "Old L60 2H", equipLoc = "INVTYPE_2HWEAPON",
    lines = make2HLines("Old L60 2H", 165, 231, 3.3, "+10 Strength"), -- 60.0 DPS
  }
  local retFast60 = {
    id = 20321, name = "Fast L60 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true,
    lines = make2HLines("Fast L60 2H", 168, 216, 2.4, "+15 Strength"), -- 80.0 DPS
  }
  local retSlow60 = {
    id = 20322, name = "Slow L60 2H", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 2, canUse = true,
    lines = make2HLines("Slow L60 2H", 252, 324, 3.6, "+15 Strength"), -- 80.0 DPS
  }
  local resRet60A = BS.FindBestSet({
    spec = spRet60, totals = totRet60Hi,
    wornBySlot = { [16] = wornRet2H60 },
    bagItems = { retFast60, retSlow60 },
  })
  local resRet60B = BS.FindBestSet({
    spec = spRet60, totals = totRet60Hi,
    wornBySlot = { [16] = wornRet2H60 },
    bagItems = { retSlow60, retFast60 },
  })
  check(resRet60A.status == "proposal" and #resRet60A.swaps == 1 and resRet60A.swaps[1].id == 20322,
    "5d. Ret Paladin L60 BestSet picks slower 3.6s 2H when fast comes first (got "
    .. tostring(resRet60A.swaps and resRet60A.swaps[1] and resRet60A.swaps[1].id) .. ")")
  check(resRet60B.status == "proposal" and #resRet60B.swaps == 1 and resRet60B.swaps[1].id == 20322,
    "5d. Ret Paladin L60 BestSet picks slower 3.6s 2H when slow comes first (got "
    .. tostring(resRet60B.swaps and resRet60B.swaps[1] and resRet60B.swaps[1].id) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 6. OUT-OF-SCOPE / FAIL-CLOSED INVARIANTS (PHASE 2)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spPal = protPalSpec("threat-first", 60, "dungeon")
  local totPal = protPalTotals(60, 2.0, {
    spellPower = 180, hit = 2,
    threat = {
      spellPower = 180, crit = 6, meleeCrit = 8, hit = 2, hitIncludesTalents = true,
      attackPower = 500, blockChance = 16, weaponDps = 30, weaponSpeed = 2.0,
    },
  })
  local spRet = retPalSpec(60, "dungeon")
  local totRet = retTotals(60, 1000, 40.0, 3.3, 0, 14, 3)

  -- 6a. Cross-config (2H vs 1H) stays off authorities
  local pal1H = make1HLines("Pal 1H", "One-Hand", 60, 84, 2.4, "+10 Stamina")
  local pal2H = make2HLines("Pal 2H", 130, 180, 3.4, "+20 Strength")
  local _, _, dCrossPal = V.compareWeapon(pal2H, pal1H, true, spPal, true, nil, nil, totPal)
  check(not (type(dCrossPal) == "table" and type(dCrossPal.tankAuthority) == "table"),
    "6a. Prot Paladin 2H vs 1H cross-config stays off tankAuthority")
  local _, _, dCrossRet = V.compareWeapon(pal1H, pal2H, true, spRet, true, nil, nil, totRet)
  check(not (type(dCrossRet) == "table" and type(dCrossRet.physicalAuthority) == "table"),
    "6a. Ret Paladin 1H vs 2H cross-config stays off physicalAuthority")

  -- 6b. Prot Paladin 2H vs 2H stays off tankAuthority and locks slot 16 in BestSet
  local pal2HHi = make2HLines("Pal 2H Hi", 160, 220, 3.4, "+25 Stamina")
  local _, _, dPal2H = V.compareWeapon(pal2HHi, pal2H, true, spPal, true, nil, nil, totPal)
  check(not (type(dPal2H) == "table" and type(dPal2H.tankAuthority) == "table"),
    "6b. Prot Paladin 2H vs 2H stays off tankAuthority")
  local resPal2H = BS.FindBestSet({
    spec = spPal, totals = totPal,
    wornBySlot = { [16] = { id = 20401, name = "Pal 2H", equipLoc = "INVTYPE_2HWEAPON", lines = pal2H } },
    bagItems = {
      { id = 20402, name = "Pal 2H Hi", equipLoc = "INVTYPE_2HWEAPON", bag = 0, slot = 1, canUse = true, lines = pal2HHi },
    },
  })
  check(resPal2H.lockedSlots[16] == "weapon_locked",
    "6b. Prot Paladin wearing 2H keeps slot 16 weapon_locked in BestSet")

  -- 6c. DW off-hand melee weapon stays off authorities
  check(PA.owns(spRet, "off hand weapon") == false and TA.owns(spPal, "off hand weapon") == false,
    "6c. Off hand weapon stays off authority for both Ret and Prot Paladin")

  -- 6d. Wands and Thrown stay off Paladin authorities; Phase 3 plain Relics unlock slot 18 in BestSet
  --     (while empty slot 18 stays weapon_locked and equip-effect Libram is refused)
  local relicA = { "Libram A", "Relic  Libram", "+10 Spell Power" }
  local relicB = { "Libram B", "Relic  Libram", "+20 Spell Power" }
  local _, _, dRelicPal = V.compareWeapon(relicB, relicA, true, spPal, true, nil, nil, totPal)
  local _, _, dRelicRet = V.compareWeapon(relicB, relicA, true, spRet, true, nil, nil, totRet)
  check(not (type(dRelicPal) == "table" and type(dRelicPal.tankAuthority) == "table"),
    "6d. Relic stays off tankAuthority")
  check(not (type(dRelicRet) == "table" and type(dRelicRet.physicalAuthority) == "table"),
    "6d. Relic stays off physicalAuthority")

  local wandA = { "Wand A", "Ranged  Wand", "15 - 25 Arcane Damage", "Speed 1.50", "(13.3 damage per second)" }
  local wandB = { "Wand B", "Ranged  Wand", "30 - 50 Arcane Damage", "Speed 1.50", "(26.7 damage per second)" }
  local _, _, dWandRet = V.compareWeapon(wandB, wandA, true, spRet, true, nil, nil, totRet)
  check(not (type(dWandRet) == "table" and type(dWandRet.physicalAuthority) == "table"),
    "6d. Wand stays off physicalAuthority on Paladin")

  local thrownA = { "Thrown A", "Ranged  Thrown", "15 - 25 Damage", "Speed 1.50", "(13.3 damage per second)" }
  local thrownB = { "Thrown B", "Ranged  Thrown", "30 - 50 Damage", "Speed 1.50", "(26.7 damage per second)" }
  local _, _, dThrownRet = V.compareWeapon(thrownB, thrownA, true, spRet, true, nil, nil, totRet)
  check(not (type(dThrownRet) == "table" and type(dThrownRet.physicalAuthority) == "table"),
    "6d. Thrown stays off physicalAuthority on Paladin")

  local resRelicBS = BS.FindBestSet({
    spec = spPal, totals = totPal,
    wornBySlot = {
      [16] = { id = 20410, name = "Pal 1H", equipLoc = "INVTYPE_WEAPON", lines = pal1H },
      [18] = { id = 20411, name = "Libram A", equipLoc = "INVTYPE_RELIC", lines = relicA },
    },
    bagItems = {
      { id = 20412, name = "Libram B", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true, lines = relicB },
    },
  })
  check(resRelicBS.lockedSlots[18] == nil and resRelicBS.status == "proposal"
      and #resRelicBS.swaps == 1 and resRelicBS.swaps[1].equipSlot == 18 and resRelicBS.swaps[1].id == 20412,
    "6d. Paladin BestSet unlocks Relic slot 18 and proposes Libram B (20412) under threat-first")

  local resRelicEmptyBS = BS.FindBestSet({
    spec = spPal, totals = totPal,
    wornBySlot = {
      [16] = { id = 20410, name = "Pal 1H", equipLoc = "INVTYPE_WEAPON", lines = pal1H },
    },
    bagItems = {
      { id = 20412, name = "Libram B", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true, lines = relicB },
    },
  })
  check(resRelicEmptyBS.lockedSlots[18] == "weapon_locked" and #resRelicEmptyBS.swaps == 0,
    "6d. Paladin BestSet keeps empty Relic slot 18 weapon_locked")

  local relicEquip = { "Libram Equip", "Relic  Libram", "+25 Spell Power", "Equip: Increases the damage of your Judgement by 33." }
  local resRelicEquipBS = BS.FindBestSet({
    spec = spPal, totals = totPal,
    wornBySlot = {
      [16] = { id = 20410, name = "Pal 1H", equipLoc = "INVTYPE_WEAPON", lines = pal1H },
      [18] = { id = 20411, name = "Libram A", equipLoc = "INVTYPE_RELIC", lines = relicA },
    },
    bagItems = {
      { id = 20413, name = "Libram Equip", equipLoc = "INVTYPE_RELIC", bag = 0, slot = 1, canUse = true, lines = relicEquip },
    },
  })
  check(resRelicEquipBS.lockedSlots[18] == nil and resRelicEquipBS.status == "nothing_searchable"
      and #resRelicEquipBS.swaps == 0,
    "6d. Paladin BestSet refuses equip-effect Libram in bags")

  -- 6e. WeaponSkill, WandDps, RangedDps, on-hit proc line, unknown stat word stay REFUSED / off-authority
  for _, badWord in ipairs({ "WeaponSkill", "RangedDps", "Frobnitz" }) do
    local tTok, _, tDet, tFb = TA.decide(
      { WeaponDps = 40, WeaponSpeed = 2.0, [badWord] = 5 },
      { WeaponDps = 35, WeaponSpeed = 2.0 },
      spPal, totPal, "main hand"
    )
    check(tTok == nil and tDet == nil and type(tFb) == "table" and tFb.cause == "moves_unpriced",
      "6e. Prot Paladin TA.decide refuses " .. badWord .. " (got cause=" .. tostring(tFb and tFb.cause) .. ")")
  end
  -- C1-12: WeaponSkill moved to UNMEASURED_ORDER (ignored & named, not refused).
  for _, badWord in ipairs({ "WandDps", "RangedDps", "Frobnitz" }) do
    local pTok, _, pDet, pFb = PA.decide(
      { WeaponDps = 55, WeaponSpeed = 3.3, [badWord] = 5 },
      { WeaponDps = 50, WeaponSpeed = 3.3 },
      spRet, totRet, "two-hand"
    )
    check(pTok == nil and pDet == nil and type(pFb) == "table" and pFb.cause == "moves_unpriced",
      "6e. Ret Paladin PA.decide refuses " .. badWord .. " (got cause=" .. tostring(pFb and pFb.cause) .. ")")
  end
  do
    local pTok, _, pDet = PA.decide(
      { WeaponDps = 55, WeaponSpeed = 3.3, WeaponSkill = 5 },
      { WeaponDps = 50, WeaponSpeed = 3.3 },
      spRet, totRet, "two-hand"
    )
    local ign = type(pDet) == "table" and type(pDet.physicalAuthority) == "table" and pDet.physicalAuthority.ignored or {}
    check(pTok ~= nil and ign[1] == "WeaponSkill",
      "6e. Ret Paladin PA.decide names WeaponSkill unmeasured (C1-12)")
  end
  -- WandDps on Prot Paladin is declared zero (paladins cannot use wands), while Wand tooltips stay off-authority
  local tWandTok, _, tWandDet = TA.decide(
    { WeaponDps = 35, WeaponSpeed = 2.0, WandDps = 20 },
    { WeaponDps = 35, WeaponSpeed = 2.0 },
    spPal, totPal, "main hand"
  )
  check(tWandTok == "NOT_UPGRADE" and type(tWandDet) == "table"
      and near(tWandDet.tankAuthority.survival.margin, 0, 1e-9)
      and near(tWandDet.tankAuthority.threat.margin, 0, 1e-9),
    "6e. Prot Paladin WandDps alone is declared zero (0% survival & 0% threat)")
  local _, _, dWandPal = V.compareWeapon(wandB, wandA, true, spPal, true, nil, nil, totPal)
  check(not (type(dWandPal) == "table" and type(dWandPal.tankAuthority) == "table"),
    "6e. Wand vs Wand stays off tankAuthority on Prot Paladin")

  local procSword = make1HLines("Proc Prot Sword", "One-Hand", 76, 104, 2.0, "Chance on hit: Deals 45 shadow damage.")
  local plainSword = make1HLines("Plain Prot Sword", "One-Hand", 60, 84, 2.0)
  local _, _, dProcPal = V.compareWeapon(procSword, plainSword, true, spPal, true, nil, nil, totPal)
  check(not (type(dProcPal) == "table" and type(dProcPal.tankAuthority) == "table"),
    "6e. On-hit proc weapon stays off tankAuthority in compareWeapon")

  local proc2H = make2HLines("Proc Ret 2H", 160, 220, 3.3, "Chance on hit: Deals 45 shadow damage.")
  local _, _, dProcRet = V.compareWeapon(proc2H, pal2H, true, spRet, true, nil, nil, totRet)
  check(not (type(dProcRet) == "table" and type(dProcRet.physicalAuthority) == "table"),
    "6e. On-hit proc weapon stays off physicalAuthority in compareWeapon")

  local _, _, dSkillPal = V.compareWeapon(
    make1HLines("Skill Prot Sword", "One-Hand", 76, 104, 2.0, "+5 Sword Skill"),
    plainSword, true, spPal, true, nil, nil, totPal
  )
  check(not (type(dSkillPal) == "table" and type(dSkillPal.tankAuthority) == "table"),
    "6e. WeaponSkill stays off tankAuthority in compareWeapon")

  local _, _, dUnknownRet = V.compareWeapon(
    make2HLines("Mystery Ret 2H", 160, 220, 3.3, "+10 Frobnitz"),
    pal2H, true, spRet, true, nil, nil, totRet
  )
  check(not (type(dUnknownRet) == "table" and type(dUnknownRet.physicalAuthority) == "table"),
    "6e. Unknown stat word stays off physicalAuthority in compareWeapon")
end

if failed > 0 then
  io.stderr:write(string.format("touchstone_a7d_phase1b_paladin_weapons_spec: %d of %d failed\n", failed, checks))
  os.exit(1)
end
print(string.format("touchstone_a7d_phase1b_paladin_weapons_spec: %d check(s), 0 failed — ok", checks))
