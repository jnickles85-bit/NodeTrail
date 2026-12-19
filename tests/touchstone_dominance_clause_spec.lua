-- touchstone_dominance_clause_spec.lua — Strict dominance clause across all four
-- authorities (Caster, Healer, Physical, Tank) with zero-regression fence,
-- strictest Armor guard, posture-respecting Tank dominance, antisymmetry,
-- refusal precedence, and Best in Bags floor preservation.
--
-- Run from the repo root: lua5.1 tests/touchstone_dominance_clause_spec.lua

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
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_FEET", 0, 14, 4 end,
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
local HA = pkg.Models.HealerAuthority
local PA = pkg.Models.PhysicalAuthority
local TA = pkg.Models.TankAuthority
local BS = pkg.Models.BestSet

local function casterTotals()
  return {
    level = 49,
    bonusDamage = 180,
    crit = 10.0,
    haste = 4.0,
    stats = { Intellect = 160, Stamina = 210, Spirit = 120, Armor = 2400 },
    caster = { spellPower = 180, crit = 10.0, hit = 3.0, haste = 4.0, level = 49 },
  }
end

local function healerTotals()
  return {
    level = 49,
    pool = 4200,
    regenCasting = 20,
    bonusHealing = 240,
    crit = 10,
    haste = 0,
    stats = { Intellect = 220, Spirit = 180, Stamina = 180, Armor = 1200 },
  }
end

local function physicalTotals()
  return {
    level = 49,
    physical = {
      attackPower = 600,
      weaponDps = 45,
      crit = 15,
      hit = 2,
      expertise = 0,
      haste = 0,
      level = 49,
    },
  }
end

local function tankTotals()
  local lv = 48
  return {
    level = lv,
    pool = 0,
    regenCasting = 0,
    crit = 5,
    haste = 0,
    hpPerStamina = 15,
    bonusHealing = 200,
    bonusDamage = 159,
    stats = { Strength = 170, Agility = 75, Stamina = 190, Intellect = 130, Spirit = 95, Armor = 3100 },
    tank = {
      hpMax = 5000,
      armor = 3165,
      defense = 240,
      dodge = 5,
      parry = 5,
      blockChance = 5,
      blockValue = 43.2,
      hpPerStamina = 15,
      level = lv,
    },
  }
end

-- ═══════════════════════════════════════════════════════════════════════════
-- A. CASTER BOOTS ACCEPTANCE CASE + ANTISYMMETRY + ARMOR/STAMINA FENCE
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = { class = "MAGE", weightsKey = "fire", context = "dungeon", level = 49 }
  local tot = casterTotals()

  -- Boots pair: +10 Intellect (~+0.2%, below 0.5% floor), equal Armor and Stamina -> strict dominance UPGRADE.
  local wornLines = { "Worn Silk Boots", "Feet", "Cloth", "42 Armor", "+5 Intellect", "+4 Stamina" }
  local candLines = { "Better Silk Boots", "Feet", "Cloth", "42 Armor", "+15 Intellect", "+4 Stamina" }

  local v, r, d = V.evaluate(candLines, wornLines, spec, nil, "Feet", tot)
  check(v == "UPGRADE", "A. Caster boots (+10 Int, same Armor/Stam): UPGRADE (got " .. fmt(v, r) .. ")")
  check(type(r) == "string" and r:find("^caster DPS %+") ~= nil and r:find("about even", 1, true) == nil,
    "A. Caster boots: standard Upgrade phrasing (got " .. tostring(r) .. ")")
  check(type(d) == "table" and type(d.casterAuthority) == "table" and d.casterAuthority.state == "pos",
    "A. Caster boots: detail records pos state")

  -- Reverse boots pair: strict dominance DOWNGRADE (antisymmetric).
  local rv, rr, rd = V.evaluate(wornLines, candLines, spec, nil, "Feet", tot)
  check(rv == "NOT_UPGRADE", "A. Caster boots reverse: NOT_UPGRADE (got " .. fmt(rv, rr) .. ")")
  check(type(rr) == "string" and rr:find("^net loss %(caster DPS %-") ~= nil,
    "A. Caster boots reverse: standard net loss phrasing (got " .. tostring(rr) .. ")")
  check(type(rd) == "table" and type(rd.casterAuthority) == "table" and rd.casterAuthority.state == "neg",
    "A. Caster boots reverse: detail records neg state")

  -- Ruling 2: ANY Armor loss (-1 Armor) blocks strict dominance -> falls back to normal gate (about even).
  local minusArmorLines = { "Thinner Silk Boots", "Feet", "Cloth", "41 Armor", "+15 Intellect", "+4 Stamina" }
  local av, ar = V.evaluate(minusArmorLines, wornLines, spec, nil, "Feet", tot)
  check(av == "NOT_UPGRADE" and type(ar) == "string" and ar:find("^about even") ~= nil,
    "A. Caster boots -1 Armor blocks dominance -> about even (got " .. fmt(av, ar) .. ")")

  -- Stamina loss (-1 Stamina) also blocks strict dominance -> about even.
  local minusStamLines = { "Fragile Silk Boots", "Feet", "Cloth", "42 Armor", "+15 Intellect", "+3 Stamina" }
  local sv, sr = V.evaluate(minusStamLines, wornLines, spec, nil, "Feet", tot)
  check(sv == "NOT_UPGRADE" and type(sr) == "string" and sr:find("^about even") ~= nil,
    "A. Caster boots -1 Stamina blocks dominance -> about even (got " .. fmt(sv, sr) .. ")")

  -- Pure unmodeled gain (+10 Armor, +5 Stamina, 0 DPS gain) does NOT trigger dominance.
  local unmodLines = { "Thick Silk Boots", "Feet", "Cloth", "52 Armor", "+5 Intellect", "+9 Stamina" }
  local uv, ur = V.evaluate(unmodLines, wornLines, spec, nil, "Feet", tot)
  check(uv == "NOT_UPGRADE" and type(ur) == "string" and ur:find("^about even") ~= nil,
    "A. Caster pure unmodeled gain does NOT promote (got " .. fmt(uv, ur) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- B. HEALER DOMINANCE + STRICTEST ARMOR FENCE (ARMOR IS UNMEASURED IN HEALER)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = { class = "PRIEST", weightsKey = "holy", context = "dungeon", level = 49,
    role = "spell", clientRole = "HEALER", profileSource = "talents", talentTree = "Holy" }
  local tot = healerTotals()

  local tok, clause, det = HA.decide(
    { Armor = 42, Intellect = 13, Stamina = 4 },
    { Armor = 42, Intellect = 5, Stamina = 4 },
    spec, tot, "Feet"
  )
  check(tok == "UPGRADE" and type(clause) == "string" and clause:find("^healing %+") ~= nil,
    "B. Healer sub-floor +8 Int zero loss -> UPGRADE (got " .. fmt(tok, clause) .. ")")
  check(type(det) == "table" and det.healerAuthority and det.healerAuthority.state == "pos",
    "B. Healer dominance detail state pos")

  -- Reverse: strict downgrade even inside band.
  local rtok, rclause, rdet = HA.decide(
    { Armor = 42, Intellect = 5, Stamina = 4 },
    { Armor = 42, Intellect = 13, Stamina = 4 },
    spec, tot, "Feet"
  )
  check(rtok == "NOT_UPGRADE" and type(rclause) == "string" and rclause:find("^net loss %(healing %-") ~= nil,
    "B. Healer reverse -> net loss (got " .. fmt(rtok, rclause) .. ")")
  check(type(rdet) == "table" and rdet.healerAuthority and rdet.healerAuthority.state == "neg",
    "B. Healer reverse detail state neg")

  -- Ruling 2 in Healer: -1 Armor MUST block dominance even though Armor is UNMEASURED in Healer!
  local atok, aclause = HA.decide(
    { Armor = 41, Intellect = 13, Stamina = 4 },
    { Armor = 42, Intellect = 5, Stamina = 4 },
    spec, tot, "Feet"
  )
  check(atok == "NOT_UPGRADE" and type(aclause) == "string" and aclause:find("^about even") ~= nil,
    "B. Healer -1 Armor blocks dominance -> about even (got " .. fmt(atok, aclause) .. ")")

  -- Pure unmodeled gain (Armor/Stamina only) does NOT promote.
  local utok, uclause = HA.decide(
    { Armor = 60, Intellect = 5, Stamina = 8 },
    { Armor = 42, Intellect = 5, Stamina = 4 },
    spec, tot, "Feet"
  )
  check(utok == "NOT_UPGRADE" and type(uclause) == "string" and uclause:find("^about even") ~= nil,
    "B. Healer pure Armor/Stam gain stays about even (got " .. fmt(utok, uclause) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- C. PHYSICAL DOMINANCE + ARMOR FENCE + ANTISYMMETRY
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = { class = "ROGUE", weightsKey = "combat", context = "dungeon", level = 49 }
  local tot = physicalTotals()

  local tok, clause, det = PA.decide(
    { Armor = 95, Agility = 6, Stamina = 5 },
    { Armor = 95, Agility = 5, Stamina = 5 },
    spec, tot, "Feet"
  )
  check(tok == "UPGRADE" and type(clause) == "string" and clause:find("^physical DPS %+") ~= nil,
    "C. Physical sub-floor +1 Agi zero loss -> UPGRADE (got " .. fmt(tok, clause) .. ")")
  check(type(det) == "table" and det.physicalAuthority and det.physicalAuthority.state == "pos",
    "C. Physical dominance detail state pos")

  local rtok, rclause = PA.decide(
    { Armor = 95, Agility = 5, Stamina = 5 },
    { Armor = 95, Agility = 6, Stamina = 5 },
    spec, tot, "Feet"
  )
  check(rtok == "NOT_UPGRADE" and type(rclause) == "string" and rclause:find("^net loss %(physical DPS %-") ~= nil,
    "C. Physical reverse -> net loss (got " .. fmt(rtok, rclause) .. ")")

  -- Ruling 2: -1 Armor blocks dominance.
  local atok, aclause = PA.decide(
    { Armor = 94, Agility = 6, Stamina = 5 },
    { Armor = 95, Agility = 5, Stamina = 5 },
    spec, tot, "Feet"
  )
  check(atok == "NOT_UPGRADE" and type(aclause) == "string" and aclause:find("^about even") ~= nil,
    "C. Physical -1 Armor blocks dominance -> about even (got " .. fmt(atok, aclause) .. ")")

  -- Pure unmodeled gain (Intellect + Armor) stays about even.
  local utok, uclause = PA.decide(
    { Armor = 110, Intellect = 8, Agility = 5, Stamina = 5 },
    { Armor = 95, Agility = 5, Stamina = 5 },
    spec, tot, "Feet"
  )
  check(utok == "NOT_UPGRADE" and type(uclause) == "string" and uclause:find("^about even") ~= nil,
    "C. Physical pure Intellect/Armor gain stays about even (got " .. fmt(utok, uclause) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- D. TANK DOMINANCE RESPECTS POSTURE (RULING 4) + ARMOR FENCE
-- ═══════════════════════════════════════════════════════════════════════════
do
  local tot = tankTotals()
  local function tankSpec(posture)
    return { class = "PALADIN", weightsKey = "prot", context = "dungeon", level = 48, tankPosture = posture }
  end

  -- D1. Sub-floor survival-only gain (+1 Stamina, identical Armor): promotes under ALL 3 postures.
  local candSurv = { Armor = 320, Stamina = 6 }
  local eqSurv   = { Armor = 320, Stamina = 5 }
  for _, p in ipairs({ "balanced", "survival-first", "threat-first" }) do
    local tok, clause, det = TA.decide(candSurv, eqSurv, tankSpec(p), tot, "Feet")
    check(tok == "UPGRADE" and type(clause) == "string" and clause:find("^survival %+") ~= nil,
      "D1. Tank " .. p .. " sub-floor +1 Stam zero loss -> UPGRADE (got " .. fmt(tok, clause) .. ")")
    check(type(det) == "table" and det.tankAuthority and det.tankAuthority.upgrade == true,
      "D1. Tank " .. p .. " detail upgrade true")
  end

  -- D2. -1 Armor blocks survival dominance under Balanced.
  local candSurvMinusArmor = { Armor = 319, Stamina = 6 }
  local atok, aclause = TA.decide(candSurvMinusArmor, eqSurv, tankSpec("balanced"), tot, "Feet")
  check(atok == "NOT_UPGRADE" and type(aclause) == "string" and aclause:find("^about even") ~= nil,
    "D2. Tank -1 Armor blocks dominance -> about even (got " .. fmt(atok, aclause) .. ")")

  -- D3. Threat-only sub-floor gain (+2 Hit on Prot Paladin: sMargin == 0, tMargin > 0 < 0.5%, zero loss):
  -- (Note: SpellPower moves Prot Paladin AM1 survival; Hit is pure threat.)
  -- Ruling 4: Balanced and Survival-first do NOT promote; Threat-first DOES promote!
  local candThr = { Armor = 320, Stamina = 5, Hit = 2 }
  local eqThr   = { Armor = 320, Stamina = 5 }
  local btok, bclause, bdet = TA.decide(candThr, eqThr, tankSpec("balanced"), tot, "Feet")
  check(btok == "NOT_UPGRADE" and type(bclause) == "string" and bclause:find("^about even") ~= nil,
    "D3. Tank Balanced: threat-only gain does NOT trigger dominance (got " .. fmt(btok, bclause) .. ")")
  check(type(bdet) == "table" and bdet.tankAuthority and bdet.tankAuthority.survival.margin == 0,
    "D3. Tank Balanced: Hit-only fixture truly has survival margin == 0")

  local stok, sclause = TA.decide(candThr, eqThr, tankSpec("survival-first"), tot, "Feet")
  check(stok == "NOT_UPGRADE" and type(sclause) == "string" and sclause:find("^about even") ~= nil,
    "D3. Tank Survival-first: threat-only gain does NOT trigger dominance (got " .. fmt(stok, sclause) .. ")")

  local ttok, tclause, tdet = TA.decide(candThr, eqThr, tankSpec("threat-first"), tot, "Feet")
  check(ttok == "UPGRADE" and type(tclause) == "string" and tclause:find("^threat %+") ~= nil,
    "D3. Tank Threat-first: threat-only strict dominance promotes -> UPGRADE (got " .. fmt(ttok, tclause) .. ")")
  check(type(tdet) == "table" and tdet.tankAuthority and tdet.tankAuthority.upgrade == true,
    "D3. Tank Threat-first detail upgrade true")

  -- D4. Reverse of D3 under Threat-first: strict downgrade (net loss), never about even.
  local rttok, rtclause = TA.decide(eqThr, candThr, tankSpec("threat-first"), tot, "Feet")
  check(rttok == "NOT_UPGRADE" and type(rtclause) == "string" and rtclause:find("^net loss") ~= nil,
    "D4. Tank Threat-first reverse threat dominance -> net loss (got " .. fmt(rttok, rtclause) .. ")")

  -- D5. Inside-band antisymmetry check via postureVerdict: a -0.2% survival loss
  -- inside a ±0.5% band with eqNoLoss=true demotes to net loss under Balanced,
  -- while a -0.2% threat-only loss inside ±0.5% band stays about even under Balanced
  -- (matching D3's non-promotion) and demotes under Threat-first.
  local TH = pkg.Models.Threat
  local gSurvRev = TH.postureVerdict("balanced", { margin = -0.002, band = 0.005 },
    { margin = 0, band = 0.005 }, "dungeon", { eqNoLoss = true })
  check(gSurvRev.upgrade == false and gSurvRev.sState == "neg"
      and gSurvRev.reason:find("net loss", 1, true) ~= nil,
    "D5. Balanced inside-band reverse survival dominance -> net loss (got " .. tostring(gSurvRev.reason) .. ")")
  local gThrBalRev = TH.postureVerdict("balanced", { margin = 0, band = 0.005 },
    { margin = -0.002, band = 0.005 }, "dungeon", { eqNoLoss = true })
  check(gThrBalRev.upgrade == false and gThrBalRev.tState == "neu"
      and gThrBalRev.reason:find("about even", 1, true) ~= nil,
    "D5. Balanced inside-band reverse threat-only -> stays about even (antisymmetric with D3)")
  local gThrTFRev = TH.postureVerdict("threat-first", { margin = 0, band = 0.005 },
    { margin = -0.002, band = 0.005 }, "dungeon", { eqNoLoss = true })
  check(gThrTFRev.upgrade == false and gThrTFRev.tState == "neg"
      and gThrTFRev.reason:find("net loss", 1, true) ~= nil,
    "D5. Threat-first inside-band reverse threat-only -> net loss (got " .. tostring(gThrTFRev.reason) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- E. REFUSAL PRECEDENCE (DOMINANCE NEVER OVERRIDES REFUSED)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = { class = "MAGE", weightsKey = "fire", context = "dungeon", level = 49 }
  local tok, _, _, fb = CAu.decide(
    { Intellect = 7, WeaponDps = 18 },
    { Intellect = 5 },
    spec, casterTotals(), "Feet"
  )
  check(tok == nil and type(fb) == "table" and fb.cause == "moves_unpriced",
    "E. Refused word still falls back (dominance never overrides REFUSED)")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- F. BEST IN BAGS UNCHANGED (MIN MARGIN > 0.5% FLOOR STILL HOLDS)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local spec = { class = "MAGE", weightsKey = "fire", context = "dungeon", level = 49 }
  local res = BS.FindBestSet({
    spec = spec,
    totals = casterTotals(),
    wornBySlot = {
      [8] = { id = 1001, name = "Worn Silk Boots", equipLoc = "INVTYPE_FEET",
        lines = { "Worn Silk Boots", "Feet", "Cloth", "42 Armor", "+5 Intellect", "+4 Stamina" } },
    },
    bagItems = {
      { id = 1002, name = "Better Silk Boots", equipLoc = "INVTYPE_FEET", bag = 0, slot = 1, canUse = true,
        lines = { "Better Silk Boots", "Feet", "Cloth", "42 Armor", "+15 Intellect", "+4 Stamina" } },
    },
  })
  check(type(res) == "table" and res.status == "about_even",
    "F. BiB keeps its >0.5% improvement floor (sub-floor dominating boots -> about_even, got "
      .. tostring(res and res.status) .. ")")
end

if failed > 0 then
  io.stderr:write(string.format("touchstone_dominance_clause_spec: %d of %d failed\n", failed, checks))
  os.exit(1)
end
print(string.format("touchstone_dominance_clause_spec: %d check(s), 0 failed — ok", checks))
