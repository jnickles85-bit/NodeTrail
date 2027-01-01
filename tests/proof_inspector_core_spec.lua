-- proof_inspector_core_spec.lua — Proof Inspector Stage 1 Task 2 unit tests.
--
-- Exercises ProofInspector/Core.lua against the real loaded Models (Physical,
-- Caster, Healer, Tank, Threat) and Touchstone (Arbitration, Verdict,
-- ChestAdvisor._inspectPair):
--   1. Physical MODEL: waterfall bars + synergy residual == headline margin (<0.001),
--      asymmetric_a2 gate (gainFloor >= 0.005), 3-entry contextStrip with flip,
--      channelBreakdown propagated.
--   2. WEAPON_MODEL (Dagger <-> Non-Dagger — Review Focus #1): +10 Agi bar equals
--      pure Agi contribution (zero dagger-norm jump), joint Weapon profile bar
--      captures DPS/speed/normalization, bars + residual == headline margin.
--   3. Healer MODEL (Combined Healing + SpellDamage — Review Focus #2): does NOT
--      fail with moves_unpriced; produces valid bars + residual; standalone
--      excess SpellDamage lands in unmeasured.
--   4. Phase 2B Set Bonus isolation: emits dedicated kind="setbonus" bar
--      separated from item stat deltas.
--   5. Tank Two-Track MODEL: Survival vs Threat posture veto populates
--      tankTracks.survival and tankTracks.threat with separate bars and
--      decidingTrack == "threat".
--   6. Legacy Arbitration (symmetric_1pct — Review Focus #3): gate.kind ==
--      "symmetric_1pct", gainFloor == max(band, 0.01), lossFloor == -max(band, 0.01).
--   7. Calibration status: measured Truth Layer -> "calibrated"; unmeasured
--      extrapolation leg -> "uncalibrated" + canOpenSettings = true; model -> "model".
--   8. ORDER mode: fallback verdict -> mode == "ORDER", #proof.bars == 0,
--      ladder populated with fallbackWhy, order, gains, losses, rules.
--   9. REFUSAL mode & Combat fail-closed (Review Focus #4): UNKNOWN proc trinket
--      -> mode == "REFUSAL" with parsedStats + gateReason; InspectLink in combat
--      never invokes _inspectPair and returns combat refusal; InspectLink(nil)
--      in combat returns _lastProof with inCombatReadOnly = true; InspectHovered /
--      InspectCursor / secret values / ReportCaughtError wiring.
--  10. Historical Log banner (Review Focus #5) + BuildProof pure-Lua guarantee.
--
-- Run from repo root: lua5.1 tests/proof_inspector_core_spec.lua

local src = debug.getinfo(1, "S").source:gsub("^@", "")
local root = src:match("^(.*)/tests/[^/]+$") or "."
local TOUCH = root .. "/MightiePack/Modules/Touchstone/"
local MODELS = root .. "/MightiePack/Modules/Models/"
local PI_PATH = root .. "/MightiePack/Modules/ProofInspector/Core.lua"

local failed, checks = 0, 0
local function check(cond, msg)
  checks = checks + 1
  if not cond then
    failed = failed + 1
    io.stderr:write("FAIL: " .. tostring(msg) .. "\n")
  end
end

local function approx(a, b, eps)
  eps = eps or 1e-6
  return type(a) == "number" and type(b) == "number" and math.abs(a - b) <= eps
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
local SECRET_VALUES = {}
InCombatLockdown = function() return IN_COMBAT end
UnitAffectingCombat = function() return IN_COMBAT end
issecretvalue = function(v) return SECRET_VALUES[v] == true end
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

C_PaperDollInfo = {
  GetArmorEffectiveness = function(armor, attackerLevel)
    return 0.42
  end,
}

function UnitStat() return 100, 100, 0, 0 end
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
function UnitDamage() return 100, 150, 0, 0, 0, 0, 0 end
function UnitAttackSpeed() return 2.4, 1.6 end
function GetCritChance() return 20.0 end
function GetRangedCritChance() return 18.0 end
function GetDodgeChance() return 10.0 end
function GetParryChance() return 8.0 end
function GetBlockChance() return 12.0 end
function GetShieldBlock() return 80 end
function GetSpellBonusDamage() return 400 end
function GetSpellBonusHealing() return 500 end
function GetSpellCritChance() return 15.0 end
function GetHaste() return 0 end
function UnitSpellHaste() return 0 end
function UnitPowerMax() return 4000 end
function GetManaRegen() return 120, 40 end
function GetTime() return 1234.5 end

local caughtErrors = {}
local pkg = {
  PackVersion = function() return "0.5.0" end,
  Models = {},
  InCombat = function() return IN_COMBAT end,
  ReportCaughtError = function(site, err)
    caughtErrors[#caughtErrors + 1] = { site = site, err = err }
  end,
}
_G.MightiePack = pkg

local TOUCH_FILES = {
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua",
  "ChestAdvisor/Arbitration.lua", "ChestAdvisor/ChestAdvisor.lua",
  "GearAPI.lua",
}
local function loadFile(path, label)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return end
  local ok, e = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(e))
end

for _, name in ipairs(TOUCH_FILES) do loadFile(TOUCH .. name, name) end
loadFile(MODELS .. "Physical.lua", "Physical.lua")
loadFile(MODELS .. "PlayerTraits.lua", "PlayerTraits.lua")
loadFile(MODELS .. "Tank.lua", "Tank.lua")
loadFile(MODELS .. "Threat.lua", "Threat.lua")
loadFile(MODELS .. "TankAuthority.lua", "TankAuthority.lua")
loadFile(MODELS .. "Caster.lua", "Caster.lua")
loadFile(MODELS .. "CasterAuthority.lua", "CasterAuthority.lua")
loadFile(MODELS .. "Healer.lua", "Healer.lua")
loadFile(MODELS .. "HealerAuthority.lua", "HealerAuthority.lua")
loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua")
loadFile(PI_PATH, "ProofInspector/Core.lua")

local CA = _G.ChestAdvisor
local V  = _G.Verdict
local Arb = _G.Arbitration
local PI = pkg.ProofInspector
local P  = pkg.Models.Physical
local PA = pkg.Models.PhysicalAuthority
local CMod = pkg.Models.Caster
local CAu = pkg.Models.CasterAuthority
local H  = pkg.Models.Healer
local HA = pkg.Models.HealerAuthority
local T  = pkg.Models.Tank
local Th = pkg.Models.Threat
local TA = pkg.Models.TankAuthority

if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end

check(type(PI) == "table" and _G.MightiePackProofInspector == PI,
  "ProofInspector exported as pkg.ProofInspector and _G.MightiePackProofInspector")

-- ── 0. Settings default ON + SetEnabled ─────────────────────────────────────
do
  check(PI.Enabled() == true, "ProofInspector.Enabled() defaults to true (Contract 15)")
  PI.SetEnabled(false)
  check(PI.Enabled() == false and MightiePackDB.proofInspector == false,
    "SetEnabled(false) persists false")
  PI.SetEnabled(true)
  check(PI.Enabled() == true and MightiePackDB.proofInspector == true,
    "SetEnabled(true) persists true")
end

-- Helper to sum bars
local function sumBarMargins(bars)
  local s = 0
  for _, b in ipairs(bars or {}) do s = s + (b.margin or 0) end
  return s
end

local function findBar(bars, wordOrKind)
  for _, b in ipairs(bars or {}) do
    if b.word == wordOrKind or b.kind == wordOrKind then return b end
  end
  return nil
end

-- ── 1. Physical MODEL (waterfall + synergy + gate + contextStrip + breakdown) ─
do
  local spec = {
    class = "WARRIOR", weightsKey = "fury", level = 60,
    context = "dungeon", role = "melee", clientRole = "DAMAGER",
    name = "Fury", classDisplay = "Warrior",
    order = V.classRoleOrder("WARRIOR", "melee"),
    playerHitPercent = 4.0, playerExpertisePercent = 2.0,
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    physical = {
      attackPower = 900, weaponDps = 65, weaponSpeed = 2.4,
      crit = 20, hit = 4, expertise = 2, haste = 0, level = 60,
    },
  }
  local candStats = { Strength = 25, Hit = 20, Agility = 10, Stamina = 15 }
  local eqStats   = { Strength = 10, Hit = 0,  Agility = 18, Stamina = 10 }
  local candLines = { "Lionheart Chest", "Chest", "Plate", "+25 Strength", "+20 Hit Rating", "+10 Agility", "+15 Stamina" }
  local eqLines   = { "Old Chest", "Chest", "Plate", "+10 Strength", "+18 Agility", "+10 Stamina" }
  local verdict, reason, detail = V.evaluate(
    { canUse = true, line = candLines },
    { line = eqLines },
    spec, nil, "chest", totals
  )
  check(verdict ~= nil and type(detail) == "table" and type(detail.physicalAuthority) == "table",
    "Physical evaluate produced physicalAuthority detail (v=" .. tostring(verdict) .. ", r=" .. tostring(reason) .. ")")

  -- Also test a pair with a real context flip (e.g. Hit helps raid/boss cap more than leveling)
  local flipCand = { Hit = 20, Strength = 0 }
  local flipEq   = { Hit = 0,  Strength = 8 }
  local flipCandLines = { "Hit Plate", "Chest", "Plate", "+20 Hit Rating" }
  local flipEqLines   = { "Str Plate", "Chest", "Plate", "+8 Strength" }
  local fv, fr, fd = V.evaluate(
    { canUse = true, line = flipCandLines },
    { line = flipEqLines },
    spec, nil, "chest", totals
  )
  check(type(fd) == "table" and type(fd.physicalAuthority) == "table", "flip test physicalAuthority present")

  local snap = {
    link = "|Hitem:5001|h[Lionheart Chest]|h",
    name = "Lionheart Chest",
    icon = 555001,
    slot = 5,
    slotWord = "chest",
    wornLink = "|Hitem:5002|h[Old Chest]|h",
    wornName = "Old Chest",
    wornIcon = 555002,
    candStats = candStats,
    eqStats = eqStats,
    isWeapon = false,
    spec = spec,
    totals = totals,
    verdict = verdict,
    reason = reason,
    detail = detail,
  }

  local proof = PI.BuildProof(snap)
  check(proof.mode == "MODEL", "Physical chest proof.mode == MODEL (got " .. tostring(proof.mode) .. ")")
  check(proof.authorityKind == "physical", "authorityKind == physical")
  check(proof.roleLabel == "Fury Warrior", "roleLabel == 'Fury Warrior' (got " .. tostring(proof.roleLabel) .. ")")
  check(proof.contextKey == "dungeon" and proof.contextLabel == "Dungeon", "contextKey/Label match")
  check(proof.gate and proof.gate.kind == "asymmetric_a2" and proof.gate.gainFloor >= 0.005,
    "Physical gate is asymmetric_a2 with gainFloor >= 0.005")
  check(approx(proof.gate.lossFloor, -proof.band, 1e-9), "lossFloor == -band")
  check(type(proof.bars) == "table" and #proof.bars >= 3, "Physical bars emitted for Str, Hit, Agi")
  check(findBar(proof.bars, "Strength") ~= nil, "Strength bar emitted")
  check(findBar(proof.bars, "Hit") ~= nil, "Hit bar emitted")
  check(findBar(proof.bars, "Agility") ~= nil, "Agility bar emitted")
  check(approx(sumBarMargins(proof.bars), proof.margin, 0.001),
    "sum(bars) matches headline margin within 0.001 (diff=" .. tostring(math.abs(sumBarMargins(proof.bars) - proof.margin)) .. ")")
  check(type(proof.channelBreakdown) == "table", "channelBreakdown propagated from marginBreakdown")
  check(#proof.unmeasured >= 1, "unmeasured lists ignored Stamina")
  check(type(proof.contextStrip) == "table" and #proof.contextStrip == 3,
    "contextStrip has 3 entries (leveling, dungeon, raid)")
  check(proof.contextStrip[1].key == "leveling"
    and proof.contextStrip[2].key == "dungeon"
    and proof.contextStrip[3].key == "raid",
    "contextStrip in canonical order")

  -- Check contextStrip flip detection on the Hit-vs-Strength pair
  local flipSnap = {
    link = "|Hitem:5003|h[Hit Plate]|h",
    name = "Hit Plate",
    slot = 5, slotWord = "chest",
    candStats = flipCand, eqStats = flipEq,
    isWeapon = false, spec = spec, totals = totals,
    verdict = fv, reason = fr, detail = fd,
  }
  local flipProof = PI.BuildProof(flipSnap)
  local anyFlipped = false
  for _, c in ipairs(flipProof.contextStrip) do
    if c.flipped then anyFlipped = true end
  end
  if fd.physicalAuthority.flip ~= nil then
    check(anyFlipped, "contextStrip marks flipped=true when authority.flip is present")
  end
end

-- ── 2. WEAPON_MODEL: Dagger (1.7) vs Sword (2.4) + +10 Agi (Review Focus #1) ─
do
  local spec = {
    class = "ROGUE", weightsKey = "combat", level = 60,
    context = "dungeon", role = "melee", clientRole = "DAMAGER",
    name = "Combat", classDisplay = "Rogue",
    playerHitPercent = 5.0, playerExpertisePercent = 2.0,
    efficientStrikesRank = 2,
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    physical = {
      attackPower = 850, weaponDps = 50, weaponSpeed = 1.7,
      crit = 22, hit = 5, expertise = 2, haste = 0, level = 60,
    },
  }
  local candStats = { WeaponDps = 60, WeaponSpeed = 2.4, Agility = 20 }
  local eqStats   = { WeaponDps = 50, WeaponSpeed = 1.7, Agility = 10 }
  local weaponMeta = { is2H = false, eqIsDagger = true, candIsDagger = false, isOffHand = false }

  local pt, pr, pd = PA.decide(candStats, eqStats, spec, totals, "main hand", weaponMeta)
  check(pt ~= nil and type(pd) == "table" and type(pd.physicalAuthority) == "table",
    "Rogue Dagger->Sword PA.decide succeeded")

  local snap = {
    link = "|Hitem:5101|h[Krol Blade]|h",
    name = "Krol Blade",
    icon = 555101,
    equipLoc = "INVTYPE_WEAPONMAINHAND",
    slot = 16,
    slotWord = "main hand",
    wornLink = "|Hitem:5102|h[Heartseeker]|h",
    wornName = "Heartseeker",
    wornIcon = 555102,
    candStats = candStats,
    eqStats = eqStats,
    weaponMeta = weaponMeta,
    isWeapon = true,
    spec = spec,
    totals = totals,
    verdict = pt,
    reason = pr,
    detail = pd,
  }

  local proof = PI.BuildProof(snap)
  check(proof.mode == "WEAPON_MODEL", "Dagger->Sword swap sets mode == WEAPON_MODEL")
  local agiBar = findBar(proof.bars, "Agility")
  local wepBar = findBar(proof.bars, "WeaponProfile")
  check(agiBar ~= nil, "Agility stat bar emitted separately")
  check(wepBar ~= nil and wepBar.kind == "weapon", "Joint WeaponProfile bar emitted")

  -- Verify +10 Agi bar equals pure +10 Agi contribution with eqIsDagger=true on both sides (NO 1.7->2.4 norm jump!)
  local pureStatScorer = P.prepareScorer(spec, totals, {
    unmeasured = true,
    modeledWeapon = true,
    is2H = false,
    isDagger = true,
    eqIsDagger = true,
    candIsDagger = true,
    wornWeapon = { dps = 50, speed = 1.7 },
  })
  local pureAgi = pureStatScorer.evaluateDelta({ Agility = 10 })
  check(agiBar ~= nil and pureAgi ~= nil and approx(agiBar.margin, pureAgi.margin, 1e-9),
    "Review Focus #1: +10 Agi bar equals pure Agi contribution without dagger-norm jump ("
    .. tostring(agiBar and agiBar.margin) .. " vs " .. tostring(pureAgi and pureAgi.margin) .. ")")

  -- Verify WeaponProfile bar captures the exact joint DPS + speed + 1.7->2.4 normalization shift
  local fullWepScorer = P.prepareScorer(spec, totals, {
    unmeasured = true,
    modeledWeapon = true,
    is2H = false,
    isDagger = false,
    eqIsDagger = true,
    candIsDagger = false,
    wornWeapon = { dps = 50, speed = 1.7 },
  })
  local pureWep = fullWepScorer.evaluateDelta({ WeaponDps = 10, WeaponSpeed = 0.7 })
  check(wepBar ~= nil and pureWep ~= nil and approx(wepBar.margin, pureWep.margin, 1e-9),
    "Dagger->Sword WeaponProfile bar matches exact normalization shift ("
    .. tostring(wepBar and wepBar.margin) .. " vs " .. tostring(pureWep and pureWep.margin) .. ")")
  check(math.abs(proof.residual or 0) < 0.005,
    "Dagger->Sword Synergy residual is tiny (< 0.005), not dumped normalization shift (got "
    .. tostring(proof.residual) .. ")")

  -- And full bars + synergy == headline margin
  check(approx(sumBarMargins(proof.bars), proof.margin, 0.001),
    "WEAPON_MODEL bars + synergy sum to headline margin within 0.001")
  if math.abs(proof.residual or 0) < 0.001 then
    check(approx(sumBarMargins(proof.bars) + (proof.residual or 0), proof.margin, 1e-9),
      "WEAPON_MODEL bars + residual == headline margin")
  end

  -- Sword (2.4) -> Dagger (1.7) negative normalization shift test
  local totalsSw = {
    level = 60,
    physical = {
      attackPower = 850, weaponDps = 50, weaponSpeed = 2.4,
      crit = 22, hit = 5, expertise = 2, haste = 0, level = 60,
    },
  }
  local swCand = { WeaponDps = 50, WeaponSpeed = 1.7, Agility = 20 }
  local swEq   = { WeaponDps = 50, WeaponSpeed = 2.4, Agility = 10 }
  local swMeta = { is2H = false, eqIsDagger = false, candIsDagger = true, isOffHand = false }
  local spt, spr, spd = PA.decide(swCand, swEq, spec, totalsSw, "main hand", swMeta)
  check(spt ~= nil and type(spd) == "table", "Rogue Sword->Dagger PA.decide succeeded")
  local swProof = PI.BuildProof({
    link = "|Hitem:5103|h[Perdition's Blade]|h", name = "Perdition's Blade",
    equipLoc = "INVTYPE_WEAPONMAINHAND", slot = 16, slotWord = "main hand",
    wornLink = "|Hitem:5104|h[Brutality Blade]|h", wornName = "Brutality Blade",
    candStats = swCand, eqStats = swEq, weaponMeta = swMeta,
    isWeapon = true, spec = spec, totals = totalsSw,
    verdict = spt, reason = spr, detail = spd,
  })
  local swAgiBar = findBar(swProof.bars, "Agility")
  local swWepBar = findBar(swProof.bars, "WeaponProfile")
  local swStatScorer = P.prepareScorer(spec, totalsSw, {
    unmeasured = true, modeledWeapon = true,
    is2H = false, isDagger = false, eqIsDagger = false, candIsDagger = false,
    wornWeapon = { dps = 50, speed = 2.4 },
  })
  local swPureAgi = swStatScorer.evaluateDelta({ Agility = 10 })
  check(swAgiBar ~= nil and swPureAgi ~= nil and approx(swAgiBar.margin, swPureAgi.margin, 1e-9),
    "Sword->Dagger +10 Agi bar matches pure Sword-baseline Agi contribution")
  local swFullScorer = P.prepareScorer(spec, totalsSw, {
    unmeasured = true, modeledWeapon = true,
    is2H = false, isDagger = false, eqIsDagger = false, candIsDagger = true,
    wornWeapon = { dps = 50, speed = 2.4 },
  })
  local swPureWep = swFullScorer.evaluateDelta({ WeaponDps = 0, WeaponSpeed = -0.7 })
  check(swWepBar ~= nil and swPureWep ~= nil and approx(swWepBar.margin, swPureWep.margin, 1e-9) and swWepBar.margin < 0,
    "Sword->Dagger WeaponProfile bar captures exact negative normalization shift ("
    .. tostring(swWepBar and swWepBar.margin) .. " vs " .. tostring(swPureWep and swPureWep.margin) .. ")")
  check(math.abs(swProof.residual or 0) < 0.005,
    "Sword->Dagger Synergy residual is tiny (< 0.005, got " .. tostring(swProof.residual) .. ")")
end

-- ── 3. Healer MODEL: Combined Healing + SpellDamage (Review Focus #2) ───────
do
  local spec = {
    class = "PRIEST", weightsKey = "holy", level = 60,
    context = "raid", role = "spell", clientRole = "HEALER",
    recordedRole = "spell", name = "Holy", classDisplay = "Priest",
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    spiritSlope = 0.05,
    healer = {
      manaPool = 6000, bonusHealing = 500, crit = 15, haste = 0,
      regenCasting = 60, intellect = 300, spiritSlope = 0.05, level = 60,
    },
  }
  local candStats = { Healing = 44, SpellDamage = 15, Intellect = 10 }
  local eqStats   = { Healing = 18, SpellDamage = 0,  Intellect = 12 }

  local ht, hr, hd = HA.decide(candStats, eqStats, spec, totals, "chest")
  check(ht ~= nil and type(hd) == "table" and type(hd.healerAuthority) == "table",
    "Healer combined Healing+SpellDamage decided without moves_unpriced")

  local snap = {
    link = "|Hitem:5201|h[Vestments of Faith]|h",
    name = "Vestments of Faith",
    slot = 5, slotWord = "chest",
    candStats = candStats, eqStats = eqStats,
    isWeapon = false, spec = spec, totals = totals,
    verdict = ht, reason = hr, detail = hd,
  }
  local proof = PI.BuildProof(snap)
  check(proof.mode == "MODEL" and proof.authorityKind == "healer", "Healer proof.mode == MODEL")
  check(findBar(proof.bars, "Healing") ~= nil, "Healer Healing bar emitted")
  check(findBar(proof.bars, "Intellect") ~= nil, "Healer Intellect bar emitted")
  check(findBar(proof.bars, "SpellDamage") == nil, "SpellDamage is NOT passed standalone to Healer")
  check(approx(sumBarMargins(proof.bars), proof.margin, 0.001),
    "Healer bars + synergy match headline margin within 0.001")

  -- Excess standalone SpellDamage should appear in unmeasured without crashing ablation
  local exCand = { Healing = 10, SpellDamage = 30, Intellect = 12 }
  local exEq   = { Healing = 10, SpellDamage = 0,  Intellect = 10 }
  local eht, ehr, ehd = HA.decide(exCand, exEq, spec, totals, "chest")
  check(eht ~= nil and type(ehd) == "table", "Healer excess SpellDamage handled via unmeasured mode")
  local exProof = PI.BuildProof({
    link = "|Hitem:5202|h[Hybrid Robe]|h", name = "Hybrid Robe",
    slot = 5, slotWord = "chest",
    candStats = exCand, eqStats = exEq,
    isWeapon = false, spec = spec, totals = totals,
    verdict = eht, reason = ehr, detail = ehd,
  })
  local foundSD = false
  for _, s in ipairs(exProof.unmeasured) do
    if s:find("Spell Damage", 1, true) then foundSD = true end
  end
  check(foundSD, "Excess standalone SpellDamage listed in unmeasured")
end

-- ── 4. Phase 2B Set Bonus Isolation ─────────────────────────────────────────
do
  local spec = {
    class = "MAGE", weightsKey = "fire", level = 60,
    context = "dungeon", role = "spell", clientRole = "DAMAGER",
    name = "Fire", classDisplay = "Mage",
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    caster = {
      spellPower = 450, hit = 4, crit = 16, haste = 0,
      intellect = 320, level = 60,
    },
  }
  -- Simulate folded set bonus: worn lost (2) set (-10 Intellect folded into eqStats as +10)
  local candStats = { SpellPower = 35, Intellect = 15 }
  local eqStats   = { SpellPower = 20, Intellect = 22 } -- item had 12 Int + 10 from broken set
  local ct, cr, cd = CAu.decide(candStats, eqStats, spec, totals, "chest")
  check(ct ~= nil and type(cd) == "table" and type(cd.casterAuthority) == "table",
    "Caster set bonus pair decided")
  cd.setBonus = {
    setName = "Netherwind Regalia",
    direction = "lost",
    tier = 2,
    stats = { Intellect = -10 },
    statText = "-10 Int",
  }

  local proof = PI.BuildProof({
    link = "|Hitem:5301|h[Robe of Volatile Power]|h",
    name = "Robe of Volatile Power",
    slot = 5, slotWord = "chest",
    candStats = candStats, eqStats = eqStats,
    isWeapon = false, spec = spec, totals = totals,
    verdict = ct, reason = cr, detail = cd,
  })
  check(proof.mode == "MODEL" and proof.authorityKind == "caster", "Caster proof.mode == MODEL")
  local setBar = findBar(proof.bars, "setbonus")
  check(setBar ~= nil, "Phase 2B setbonus bar emitted")
  check(setBar ~= nil and setBar.label == "Breaks (2) Netherwind Regalia",
    "setbonus bar label matches 'Breaks (2) Netherwind Regalia' (got " .. tostring(setBar and setBar.label) .. ")")
  check(setBar ~= nil and setBar.deltaText == "-10 Int" and setBar.margin < 0,
    "setbonus bar has deltaText and negative margin")
  local intBar = findBar(proof.bars, "Intellect")
  -- Item itself has 15 - 12 = +3 Int (not 15 - 22 = -7!)
  check(intBar ~= nil and intBar.delta == 3 and intBar.margin > 0,
    "Item Intellect delta isolated from broken set bonus (expected +3, got " .. tostring(intBar and intBar.delta) .. ")")
  check(approx(sumBarMargins(proof.bars), proof.margin, 0.001),
    "Caster set-bonus waterfall + synergy matches headline margin within 0.001")
end

-- ── 5. Tank Two-Track MODEL (Survival vs Threat posture veto) ───────────────
do
  local spec = {
    class = "WARRIOR", weightsKey = "prot", level = 60,
    context = "raid", role = "melee", clientRole = "TANK",
    tankPosture = "balanced",
    name = "Protection", classDisplay = "Warrior",
    playerHitPercent = 4.0, playerExpertisePercent = 2.0, playerDefense = 400,
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    mitigation = function() return 0.45 end,
    tank = {
      hpMax = 6500, armor = 6500, defense = 400,
      dodge = 12, parry = 10, blockChance = 15, blockValue = 120,
      attackPower = 800, crit = 15, hit = 4, expertise = 2,
      weaponDps = 55, weaponSpeed = 2.0, level = 60,
    },
    physical = {
      attackPower = 800, weaponDps = 55, weaponSpeed = 2.0,
      crit = 15, hit = 4, expertise = 2, haste = 0, level = 60,
    },
  }
  -- Big Stamina/Armor gain (survival UPGRADE), big Hit/Strength loss (threat VETO)
  local candStats = { Stamina = 35, Armor = 400, Strength = 0, Hit = 0 }
  local eqStats   = { Stamina = 10, Armor = 100, Strength = 25, Hit = 30 }

  local tt, tr, td = TA.decide(candStats, eqStats, spec, totals, "chest")
  check(tt == "NOT_UPGRADE" and type(td) == "table" and type(td.tankAuthority) == "table",
    "Tank balanced posture vetoed survival gain on threat loss (got " .. tostring(tt) .. ")")

  local proof = PI.BuildProof({
    link = "|Hitem:5401|h[Bulwark Chest]|h", name = "Bulwark Chest",
    slot = 5, slotWord = "chest",
    candStats = candStats, eqStats = eqStats,
    isWeapon = false, spec = spec, totals = totals,
    verdict = tt, reason = tr, detail = td,
  })
  check(proof.mode == "MODEL" and proof.authorityKind == "tank", "Tank proof.mode == MODEL")
  check(type(proof.tankTracks) == "table", "tankTracks populated")
  check(proof.tankTracks.posture == "balanced", "tankTracks.posture == balanced")
  check(proof.tankTracks.decidingTrack == "threat",
    "tankTracks.decidingTrack == 'threat' on threat veto (got " .. tostring(proof.tankTracks.decidingTrack) .. ")")
  check(type(proof.tankTracks.survival) == "table" and #proof.tankTracks.survival.bars >= 2,
    "survival track has per-stat bars")
  check(type(proof.tankTracks.threat) == "table" and #proof.tankTracks.threat.bars >= 2,
    "threat track has per-stat bars")
  check(approx(proof.margin, proof.tankTracks.threat.margin, 1e-9),
    "top-level margin matches deciding threat track")
  check(approx(sumBarMargins(proof.bars), proof.margin, 0.001),
    "deciding threat track bars + residual match margin")
  check(approx(sumBarMargins(proof.tankTracks.survival.bars), proof.tankTracks.survival.margin, 0.001),
    "survival track bars + residual match survival margin")
end

-- ── 6. Legacy Arbitration (symmetric_1pct — Review Focus #3) ────────────────
do
  local spec = {
    class = "PALADIN", weightsKey = "holy", level = 60,
    context = "dungeon", role = "spell", clientRole = "HEALER",
    recordedRole = "spell", name = "Holy", classDisplay = "Paladin",
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    pool = 5200,
    bonusHealing = 420,
    crit = 14,
    haste = 0,
    regenCasting = 45,
    intellect = 280,
    spiritSlopeCasting = 0.04,
    stats = { Intellect = 280 },
    spell = { name = "Holy Light", rank = 5, id = 19939, cost = 580, castTimeMs = 2500 },
  }
  local candStats = { Healing = 45, Intellect = 5 }
  local eqStats   = { Healing = 10, Intellect = 14 }
  local arbRes, aWhy = Arb.judge(candStats, eqStats, spec, totals)
  check(type(arbRes) == "table", "Arbitration.judge returned table: " .. tostring(aWhy))

  local snap = {
    link = "|Hitem:5501|h[Mender's Mace]|h", name = "Mender's Mace",
    slot = 16, slotWord = "main hand",
    candStats = candStats, eqStats = eqStats,
    isWeapon = true, spec = spec, totals = totals,
    verdict = arbRes.state == "SIDEGRADE" and "TRADE_OFF" or arbRes.state,
    reason = arbRes.reason,
    detail = { arbitration = arbRes },
  }
  local proof = PI.BuildProof(snap)
  check(proof.authorityKind == "arbitration", "authorityKind == arbitration")
  check(proof.gate ~= nil and proof.gate.kind == "symmetric_1pct",
    "Review Focus #3: arbitration gate.kind == 'symmetric_1pct'")
  local expectedFloor = math.max(proof.band, 0.01)
  check(approx(proof.gate.gainFloor, expectedFloor, 1e-9)
    and approx(proof.gate.lossFloor, -expectedFloor, 1e-9),
    "Review Focus #3: symmetric_1pct floors == +-max(band, 0.01)")
  check(findBar(proof.bars, "Healing") ~= nil and findBar(proof.bars, "Intellect") ~= nil,
    "Arbitration ablation produced Healing and Intellect bars")
end

-- ── 7. Calibration Status (calibrated vs uncalibrated vs model) ─────────────
do
  local spec35 = {
    class = "WARRIOR", weightsKey = "fury", level = 35,
    context = "dungeon", role = "melee", clientRole = "DAMAGER",
    name = "Fury", classDisplay = "Warrior",
    playerHitPercent = 2.0, playerExpertisePercent = 0,
    _traitsSnapshot = true,
  }
  local totalsUncal = {
    level = 35,
    physical = {
      attackPower = 400, weaponDps = 30, weaponSpeed = 2.4,
      crit = 12, hit = 2, expertise = 0, haste = 0, level = 35,
    },
  }
  local candAgi = { Agility = 25 }
  local eqAgi   = { Agility = 5 }
  local pt1, pr1, pd1 = PA.decide(candAgi, eqAgi, spec35, totalsUncal, "chest")
  check(type(pd1) == "table" and type(pd1.physicalAuthority) == "table", "sub-60 uncal PA.decide ok")
  local proofUncal = PI.BuildProof({
    link = "|Hitem:5601|h[Wolf Belt]|h", name = "Wolf Belt",
    slot = 6, slotWord = "waist",
    candStats = candAgi, eqStats = eqAgi,
    isWeapon = false, spec = spec35, totals = totalsUncal,
    verdict = pt1, reason = pr1, detail = pd1,
  })
  check(proofUncal.calibration ~= nil and proofUncal.calibration.status == "uncalibrated"
    and proofUncal.calibration.canOpenSettings == true,
    "Uncalibrated sub-60 Agi->Crit leg sets calibration.status == 'uncalibrated' & canOpenSettings=true (got "
    .. tostring(proofUncal.calibration and proofUncal.calibration.status) .. ", bandSource=" .. tostring(proofUncal.bandSource) .. ")")

  local totalsCal = {
    level = 35,
    truth = { agiCritSlope = 0.05, agiCritChannel = "melee" },
    physical = {
      attackPower = 400, weaponDps = 30, weaponSpeed = 2.4,
      crit = 12, hit = 2, expertise = 0, haste = 0, level = 35,
    },
  }
  local pt2, pr2, pd2 = PA.decide(candAgi, eqAgi, spec35, totalsCal, "chest")
  local proofCalModel = PI.BuildProof({
    link = "|Hitem:5601|h[Wolf Belt]|h", name = "Wolf Belt",
    slot = 6, slotWord = "waist",
    candStats = candAgi, eqStats = eqAgi,
    isWeapon = false, spec = spec35, totals = totalsCal,
    verdict = pt2, reason = pr2, detail = pd2,
  })
  check(proofCalModel.calibration ~= nil and proofCalModel.calibration.status == "model"
    and proofCalModel.calibration.canOpenSettings == false,
    "Sub-60 with Truth Layer present drops extrapolation and reports model sensitivity (got "
    .. tostring(proofCalModel.calibration and proofCalModel.calibration.status) .. ")")

  -- When the Truth Layer measured residual itself is the binding bandSource -> status == "calibrated"
  local pdMeas = {}
  for k, v in pairs(pd2) do pdMeas[k] = v end
  local paMeas = {}
  for k, v in pairs(pd2.physicalAuthority) do paMeas[k] = v end
  paMeas.bandSource = "Agi->Crit measured residual +2%"
  pdMeas.physicalAuthority = paMeas
  local proofCal = PI.BuildProof({
    link = "|Hitem:5601|h[Wolf Belt]|h", name = "Wolf Belt",
    slot = 6, slotWord = "waist",
    candStats = candAgi, eqStats = eqAgi,
    isWeapon = false, spec = spec35, totals = totalsCal,
    verdict = pt2, reason = pr2, detail = pdMeas,
  })
  check(proofCal.calibration ~= nil and proofCal.calibration.status == "calibrated"
    and proofCal.calibration.canOpenSettings == false,
    "Measured Truth Layer bandSource sets calibration.status == 'calibrated' & canOpenSettings=false (got "
    .. tostring(proofCal.calibration and proofCal.calibration.status) .. ")")

  -- Guard: "not client-measured" must NOT trigger "calibrated"
  local paNeg = {}
  for k, v in pairs(pd2.physicalAuthority) do paNeg[k] = v end
  paNeg.bandSource = "Consecration crit excluded (owner-reported, not client-measured)"
  local proofNeg = PI.BuildProof({
    link = "|Hitem:5601|h[Wolf Belt]|h", name = "Wolf Belt",
    slot = 6, slotWord = "waist",
    candStats = candAgi, eqStats = eqAgi,
    isWeapon = false, spec = spec35, totals = totalsCal,
    verdict = pt2, reason = pr2, detail = { physicalAuthority = paNeg },
  })
  check(proofNeg.calibration ~= nil and proofNeg.calibration.status == "model",
    "Negated 'not client-measured' bandSource stays 'model', not 'calibrated'")
end

-- ── 8. ORDER mode (no fake % bars + ladder fields) ──────────────────────────
do
  local orderSnap = {
    link = "|Hitem:5701|h[Officer's Cloak]|h",
    name = "Officer's Cloak",
    slot = 15, slotWord = "back",
    candStats = { Strength = 12, Stamina = 15, Armor = 80 },
    eqStats   = { Strength = 8,  Stamina = 18, Armor = 60 },
    isWeapon = false,
    spec = {
      class = "WARRIOR", role = "melee", name = "Arms", classDisplay = "Warrior",
      context = "leveling",
      order = { "Strength", "Agility", "Stamina", "Armor" },
    },
    verdict = "TRADE_OFF",
    reason = "Trade-off: +4 Strength vs -3 Stamina — judged by priority",
    detail = {
      physicalFallback = { why = "Player totals unavailable for physical model." },
      decidedByLabel = "Strength",
      caveat = "Hit past the listed 8% melee minimum is not scored.",
      sized = {
        gains = { { word = "Strength", label = "Strength", amount = 4 } },
        losses = { { word = "Stamina", label = "Stamina", amount = 3 } },
      },
      poolFenced = { { word = "Stamina", loss = 3, pool = 200 } },
    },
  }
  local proof = PI.BuildProof(orderSnap)
  check(proof.mode == "ORDER", "ORDER verdict builds mode == 'ORDER'")
  check(proof.verdictWord == "Trade-off", "TRADE_OFF -> verdictWord == 'Trade-off'")
  check(type(proof.bars) == "table" and #proof.bars == 0, "Contract Y: ORDER mode emits ZERO % bars")
  check(type(proof.ladder) == "table", "ladder populated")
  check(proof.ladder.fallbackWhy == "Player totals unavailable for physical model.", "fallbackWhy extracted")
  check(#proof.ladder.order == 4 and proof.ladder.order[1] == "Strength", "order copied")
  check(#proof.ladder.gains == 1 and proof.ladder.gains[1].word == "Strength" and proof.ladder.gains[1].amount == 4,
    "ladder gains populated")
  check(#proof.ladder.losses == 1 and proof.ladder.losses[1].word == "Stamina" and proof.ladder.losses[1].amount == 3,
    "ladder losses populated")
  check(#proof.ladder.rules >= 3, "ladder rules extracted (" .. tostring(#proof.ladder.rules) .. ")")
end

-- ── 9. REFUSAL mode & Combat fail-closed (Review Focus #4) ──────────────────
do
  local procSnap = {
    link = "|Hitem:5801|h[Hand of Justice]|h",
    name = "Hand of Justice",
    slot = 13, slotWord = "trinket",
    candStats = { AttackPower = 20, Strength = 10 },
    eqStats = { Stamina = 12 },
    spec = { class = "WARRIOR", name = "Fury", classDisplay = "Warrior", context = "raid" },
    verdict = "UNKNOWN",
    reason = "Equip proc cannot be modeled: 2% chance on melee hit for an extra attack.",
  }
  local refusal = PI.BuildProof(procSnap)
  check(refusal.mode == "REFUSAL" and refusal.verdictWord == "Can't judge",
    "UNKNOWN proc trinket -> mode == REFUSAL, verdictWord == 'Can't judge'")
  check(#refusal.bars == 0, "Contract 1: REFUSAL has 0 bars")
  check(refusal.refusal ~= nil and refusal.refusal.headline == "Can't judge this item",
    "refusal headline set")
  check(refusal.refusal.gateReason == procSnap.reason, "refusal gateReason matches reason")
  check(#refusal.refusal.parsedStats == 2,
    "refusal parsedStats lists flat stats (" .. tostring(#refusal.refusal.parsedStats) .. ")")

  -- Live orchestration out of combat -> stores _lastProof & notifies panel
  local panelCalls = {}
  PI.SetPanelHandler(function(p) panelCalls[#panelCalls + 1] = p end)

  local armorCand = "|Hitem:5901|h[Test Helm]|h"
  local armorWorn = "|Hitem:5902|h[Old Helm]|h"
  ITEMS[5901] = { name = "Test Helm", equipLoc = "INVTYPE_HEAD", icon = 559001, quality = 4 }
  ITEMS[5902] = { name = "Old Helm", equipLoc = "INVTYPE_HEAD", icon = 559002, quality = 3 }
  ITEM_LINES[armorCand] = { "Test Helm", "Head", "Plate", "400 Armor", "+25 Strength", "+15 Stamina" }
  ITEM_LINES[armorWorn] = { "Old Helm", "Head", "Plate", "300 Armor", "+10 Strength", "+10 Stamina" }
  WORN_LINKS[1] = armorWorn
  WORN_IDS[1] = 5902
  ChestAdvisorDB.gearFor = "fury"
  CA._invalidateJudgements("core spec")

  IN_COMBAT = false
  local pOut = PI.InspectLink(armorCand)
  check(type(pOut) == "table" and pOut.mode ~= "REFUSAL" and PI.LastProof() == pOut,
    "InspectLink out of combat evaluates and caches _lastProof")
  check(#panelCalls >= 1 and panelCalls[#panelCalls] == pOut, "panelHandler notified")

  -- Combat fail-closed: _inspectPair MUST NEVER be called in combat!
  local inspectPairCalls = 0
  local origInspectPair = CA._inspectPair
  CA._inspectPair = function(...)
    inspectPairCalls = inspectPairCalls + 1
    return origInspectPair(...)
  end

  IN_COMBAT = true
  local pCombatNew = PI.InspectLink(armorCand)
  check(inspectPairCalls == 0, "Review Focus #4: InspectLink in combat NEVER calls _inspectPair")
  check(pCombatNew.mode == "REFUSAL" and pCombatNew.verdict == "BLOCKED"
    and pCombatNew.inCombatReadOnly == true and pCombatNew.refusal.headline == "Paused in combat",
    "InspectLink(link) in combat returns BLOCKED combat refusal")

  local pCombatNil = PI.InspectLink(nil)
  check(inspectPairCalls == 0, "InspectLink(nil) in combat NEVER calls _inspectPair")
  check(pCombatNil.inCombatReadOnly == true and pCombatNil.item.link == armorCand
    and pCombatNil.mode == pOut.mode,
    "Review Focus #4: InspectLink(nil) in combat returns _lastProof with inCombatReadOnly=true")

  local pCombatHover = PI.InspectHovered()
  check(inspectPairCalls == 0 and pCombatHover.inCombatReadOnly == true,
    "InspectHovered in combat stays read-only and never calls _inspectPair")

  local pCombatDrop = PI.InspectCursor()
  check(inspectPairCalls == 0 and pCombatDrop.mode == "REFUSAL" and pCombatDrop.inCombatReadOnly == true,
    "InspectCursor in combat returns combat refusal")

  -- Out-of-combat InspectHovered + secret guard + InspectCursor + ReportCaughtError
  IN_COMBAT = false
  GameTooltip = {
    GetItem = function() return "Test Helm", armorCand end,
  }
  local pHover = PI.InspectHovered()
  check(inspectPairCalls == 1 and pHover.item.link == armorCand,
    "InspectHovered out of combat inspects hovered tooltip item")

  local secretHover = "|Hitem:5999|h[Secret]|h"
  SECRET_VALUES[secretHover] = true
  GameTooltip = {
    GetItem = function() return "Secret", secretHover end,
  }
  local pSecretHover = PI.InspectHovered()
  check(inspectPairCalls == 1 and pSecretHover == pHover,
    "InspectHovered rejects secret link without calling _inspectPair")

  -- B4-34 (R1): verify safeIsSecret runs BEFORE any equality/find on r2 or r1.
  do
    local secretSentinel = setmetatable({}, {
      __eq = function() error("secret equality invoked") end,
    })
    local secretR1 = "|Hitem:5998|h[SecretR1]|h"
    SECRET_VALUES[secretSentinel] = true
    SECRET_VALUES[secretR1] = true
    local checked = {}
    local origIsSecret = _G.issecretvalue
    _G.issecretvalue = function(v)
      checked[#checked + 1] = v
      return SECRET_VALUES[v] == true
    end
    GameTooltip = {
      GetItem = function() return secretR1, secretSentinel end,
    }
    local okSecret, pSecretSentinel = pcall(PI.InspectHovered)
    _G.issecretvalue = origIsSecret
    check(okSecret and inspectPairCalls == 1 and pSecretSentinel == pHover,
      "R1: InspectHovered rejects throwing-on-equality secret sentinel without calling _inspectPair")
    check(checked[1] == secretSentinel and checked[2] == secretR1,
      "R1: InspectHovered checks issecretvalue on r2 then r1 before string/equality checks")
  end
  do
    local piFile = io.open(PI_PATH, "r")
    local piSrc = piFile and piFile:read("*a") or ""
    if piFile then piFile:close() end
    local ihStart = piSrc:find("function PI.InspectHovered()", 1, true) or 1
    local ihEnd = piSrc:find("function PI.InspectCursor()", ihStart, true) or #piSrc
    local ihBody = piSrc:sub(ihStart, ihEnd)
    local r2Sec = ihBody:find("not safeIsSecret(r2)", 1, true)
    local r2Eq  = ihBody:find('r2 ~= ""', 1, true)
    local r1Sec = ihBody:find("not safeIsSecret(r1)", 1, true)
    local r1Eq  = ihBody:find('r1 ~= ""', 1, true)
    check(r2Sec ~= nil and r2Eq ~= nil and r2Sec < r2Eq,
      "R1: InspectHovered guards r2 with safeIsSecret before r2 ~= ''")
    check(r1Sec ~= nil and r1Eq ~= nil and r1Sec < r1Eq,
      "R1: InspectHovered guards r1 with safeIsSecret before r1 ~= ''")
  end

  local cleared = 0
  ClearCursor = function() cleared = cleared + 1 end
  GetCursorInfo = function() return "item", 5901, armorCand end
  local pCursor = PI.InspectCursor()
  check(cleared == 1 and inspectPairCalls == 2 and pCursor.item.link == armorCand,
    "InspectCursor clears cursor and inspects dropped item")

  -- Contract 17: error inside _inspectPair routes through pkg.ReportCaughtError and returns clean REFUSAL
  CA._inspectPair = function() error("boom test") end
  local errBefore = #caughtErrors
  local pErr = PI.InspectLink(armorCand)
  check(#caughtErrors == errBefore + 1 and caughtErrors[#caughtErrors].site == "ProofInspector.InspectLink",
    "Contract 17: _inspectPair error routed to pkg.ReportCaughtError")
  check(pErr.mode == "REFUSAL" and pErr.refusal.headline == "Inspection error",
    "Contract 17: _inspectPair error returns clean REFUSAL card")

  CA._inspectPair = origInspectPair
  PI.SetPanelHandler(nil)
end

-- ── 10. Historical Log banner (Review Focus #5) & BuildProof zero WoW API ───
do
  local spec = {
    class = "WARRIOR", weightsKey = "fury", level = 60,
    context = "dungeon", role = "melee", clientRole = "DAMAGER",
    name = "Fury", classDisplay = "Warrior",
    playerHitPercent = 4.0, playerExpertisePercent = 2.0,
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    physical = {
      attackPower = 900, weaponDps = 65, weaponSpeed = 2.4,
      crit = 20, hit = 4, expertise = 2, haste = 0, level = 60,
    },
  }
  local candStats = { Strength = 25 }
  local eqStats   = { Strength = 10 }
  local pt, pr, pd = PA.decide(candStats, eqStats, spec, totals, "chest")

  -- Temporarily replace WoW APIs with error traps to prove BuildProof is 100% pure Lua
  local savedInCombat = pkg.InCombat
  local savedUnitClass = UnitClass
  local savedUnitLevel = UnitLevel
  local savedGetTime = GetTime
  local savedCItem = C_Item
  pkg.InCombat = function() error("WoW API called in BuildProof") end
  UnitClass = function() error("WoW API called in BuildProof") end
  UnitLevel = function() error("WoW API called in BuildProof") end
  GetTime = function() error("WoW API called in BuildProof") end
  C_Item = setmetatable({}, { __index = function() error("WoW API called in BuildProof") end })

  local ok, proof = pcall(PI.BuildProof, {
    link = "|Hitem:6001|h[Log Plate]|h", name = "Log Plate",
    slot = 5, slotWord = "chest",
    candStats = candStats, eqStats = eqStats,
    isWeapon = false, spec = spec, totals = totals,
    verdict = pt, reason = pr, detail = pd,
  }, { source = "log", historicalVerdict = "Not an upgrade" })

  pkg.InCombat = savedInCombat
  UnitClass = savedUnitClass
  UnitLevel = savedUnitLevel
  GetTime = savedGetTime
  C_Item = savedCItem

  check(ok and type(proof) == "table", "BuildProof executes with zero WoW API calls: " .. tostring(proof))
  check(type(proof.historicalNote) == "string"
    and proof.historicalNote:find("Re%-inspected against current gear") ~= nil
    and proof.historicalNote:find("Not an upgrade", 1, true) ~= nil,
    "Review Focus #5: historicalNote populated with logged verdict (" .. tostring(proof.historicalNote) .. ")")
end

-- ── 11. B4-35 (F-09) intentional divergence & B4-36 (F-18) SIDEGRADE/driving ─
do
  local spec = {
    class = "WARRIOR", weightsKey = "fury", level = 60,
    context = "dungeon", role = "melee", clientRole = "DAMAGER",
    name = "Fury", classDisplay = "Warrior",
    playerHitPercent = 4.0, playerExpertisePercent = 2.0,
    _traitsSnapshot = true,
  }
  local totals = {
    level = 60,
    physical = {
      attackPower = 900, weaponDps = 65, weaponSpeed = 2.4,
      crit = 20, hit = 4, expertise = 2, haste = 0, level = 60,
    },
  }
  -- B4-35 (F-09, B4-C3): ProofInspector intentionally renders in-band neutral
  -- outcomes as "Sidegrade" while ChestAdvisor keeps "Not an upgrade".
  local neuSnap = {
    link = "|Hitem:6010|h[Neutral Band]|h", name = "Neutral Band",
    slot = 5, slotWord = "chest",
    candStats = { Strength = 10 }, eqStats = { Strength = 10 },
    isWeapon = false, spec = spec, totals = totals,
    verdict = "NOT_UPGRADE",
    reason = "Within uncertainty band",
    detail = {
      authorityKind = "physical",
      physicalAuthority = {
        state = "neu",
        margin = 0.001,
        band = 0.004,
        bandSource = "calibrated",
        confidence = "model",
        driving = "melee_dps",
      },
    },
  }
  local neuProof = PI.BuildProof(neuSnap)
  check(neuProof.verdictWord == "Sidegrade",
    "B4-35 (F-09): ProofInspector intentionally reports neutral NOT_UPGRADE as 'Sidegrade' (got "
      .. tostring(neuProof.verdictWord) .. ")")
  check(neuProof.driving == "melee_dps",
    "B4-36 (F-18): ProofInspector preserves single-track auth.driving ('melee_dps', got "
      .. tostring(neuProof.driving) .. ")")

  -- B4-36 (F-18): Arbitration SIDEGRADE parity + driving field propagation.
  local arbSpec = {
    class = "PALADIN", weightsKey = "holy", level = 60,
    context = "dungeon", role = "healer", clientRole = "HEALER",
    name = "Holy", classDisplay = "Paladin",
  }
  local arbSidegrade = PI.BuildProof({
    link = "|Hitem:6011|h[Even Mace]|h", name = "Even Mace",
    slot = 16, slotWord = "main hand",
    candStats = { Healing = 10 }, eqStats = { Healing = 10 },
    isWeapon = true, spec = arbSpec, totals = totals,
    verdict = "TRADE_OFF",
    reason = "Within symmetric band",
    detail = {
      arbitration = {
        state = "SIDEGRADE",
        margin = 0.002,
        band = 0.005,
        bandSource = "calibrated",
        confidence = "model",
        driving = "healing_power",
      },
    },
  })
  check(arbSidegrade.verdictWord == "Sidegrade",
    "B4-36 (F-18): Arbitration SIDEGRADE renders verdictWord == 'Sidegrade' (got "
      .. tostring(arbSidegrade.verdictWord) .. ")")
  check(arbSidegrade.driving == "healing_power",
    "B4-36 (F-18): Arbitration proof preserves auth.driving ('healing_power', got "
      .. tostring(arbSidegrade.driving) .. ")")
  check(arbSidegrade.gate ~= nil
    and approx(arbSidegrade.gate.lossFloor, -0.01, 1e-9)
    and approx(arbSidegrade.gate.gainFloor, 0.01, 1e-9),
    "B4-36 (F-18): Arbitration symmetric_1pct gate uses -0.01 / +0.01 inclusive band")
end

print(("proof_inspector_core_spec: %d check(s), %d failed"):format(checks, failed))
if failed > 0 then os.exit(1) end
print("proof_inspector_core_spec: ok")
