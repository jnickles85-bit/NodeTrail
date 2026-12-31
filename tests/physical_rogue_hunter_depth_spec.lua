-- physical_rogue_hunter_depth_spec.lua — Batch 3 PR 5b:
-- B3-06 (Rogue DW OH penalty 0.75 Combat vs 0.50 Ass/Sub)
-- B3-07 (Rogue hasteScope = white_and_poison + 0.80/1.00 perturbation)
-- C1-1  (Rogue 3-spec split, poison channel, all 5 wp=="rogue" sites)
-- C1-12 (WeaponSkill global unmeasured: 45 unmeasured / 4 weapon words)
-- B3-11 (Aimed Shot rank 1 flat 40 -> 42)
-- B3-12 (Careful Aim apPerInt = 1.0 on BM + explicit carefulAimRank)
-- B3-13 (Mortal Shots critMult = 2.30 + explicit mortalShotsRank)
-- B3-14 (Predator's Edge both halves: critMult 2.30 + ohPenalty 0.75)
-- B3-15 (Lone Wolf 0.15 + BM pet suppression)
-- C1-3  (hunter_survival melee/DW + ranged stance + BM pet band + BestSet + TruthLayer)
-- C1-4  (Surefooted not read; no talent API calls in Physical.lua)
--
-- Run from repo root: lua5.1 tests/physical_rogue_hunter_depth_spec.lua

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
function UnitClass(unit) if unit == "player" then return "Rogue", "ROGUE", 4 end end
function UnitLevel(unit) if unit == "player" then return 60 end end
function UnitName(unit) if unit == "player" then return "Shadowblade" end end
C_Item = {
  GetItemInfoInstant = function(id) return id, "Item " .. tostring(id), nil, "INVTYPE_WEAPON", 0, 2, 15 end,
  GetItemInfo = function() return nil end,
  GetItemStats = function() return {} end,
}
C_PlayerInfo = { CanUseItem = function() return true end }
C_TooltipInfo = { GetHyperlink = function() return nil end }

local pkg = { PackVersion = function() return "0.5.0" end, Models = {} }
_G.MightiePack = pkg
local function loadFile(path, label)
  local chunk, err = loadfile(path)
  check(chunk ~= nil, "loadfile " .. label .. ": " .. tostring(err))
  if not chunk then return nil end
  local ok, res = pcall(chunk, "MightiePack", pkg)
  check(ok, "load " .. label .. ": " .. tostring(res))
  return res
end
for _, name in ipairs({
  "Bootstrap.lua", "Constants.lua", "Weights.lua", "UI.lua",
  "UpgradesTab.lua", "LogTab.lua",
  "ChestAdvisor/Marks.lua", "ChestAdvisor/Verdict.lua",
  "ChestAdvisor/StatOrders.lua", "ChestAdvisor/Arbitration.lua",
  "ChestAdvisor/ChestAdvisor.lua", "GearAPI.lua",
}) do loadFile(TOUCH .. name, name) end

local P = loadFile(MODELS .. "Physical.lua", "Physical.lua")
local PA = loadFile(MODELS .. "PhysicalAuthority.lua", "PhysicalAuthority.lua")
local BS = loadFile(MODELS .. "BestSet.lua", "BestSet.lua")
local TL = loadFile(MODELS .. "TruthLayer.lua", "TruthLayer.lua")
local V = _G.Verdict
local CA = _G.ChestAdvisor
if type(CA) == "table" and type(CA.Enable) == "function" then pcall(CA.Enable) end

local function makeTotals(overrides)
  local p = {
    attackPower = 900, weaponDps = 45, weaponSpeed = 2.6,
    ohWeaponDps = 35, ohWeaponSpeed = 1.8,
    crit = 20, spellCrit = 10, hit = 5, spellHit = 0, expertise = 0, haste = 0, level = 60,
  }
  if type(overrides) == "table" then
    for k, v in pairs(overrides) do p[k] = v end
  end
  return { level = p.level, physical = p }
end

local function makeSpec(cls, wk, extra)
  local s = {
    class = cls, weightsKey = wk, context = "raid", level = 60,
    role = "melee", clientRole = "DAMAGER",
    order = V.classRoleOrder(cls, "melee"),
  }
  if type(extra) == "table" then
    for k, v in pairs(extra) do s[k] = v end
  end
  return s
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 1. C1-1 & B3-06: Rogue 3-spec split & DW OH penalty
-- ═══════════════════════════════════════════════════════════════════════════
do
  local rAss = P.SPEC_PROFILES.ROGUE.assassination
  local rCom = P.SPEC_PROFILES.ROGUE.combat
  local rSub = P.SPEC_PROFILES.ROGUE.subtlety

  check(rAss.weaponProfile == "rogue_assassination", "C1-1: assassination weaponProfile")
  check(rCom.weaponProfile == "rogue_combat", "C1-1: combat weaponProfile")
  check(rSub.weaponProfile == "rogue_subtlety", "C1-1: subtlety weaponProfile")

  check(rAss.ohPenalty == 0.50, "B3-06: assassination ohPenalty = 0.50")
  check(rCom.ohPenalty == 0.75, "B3-06: combat ohPenalty = 0.75")
  check(rSub.ohPenalty == 0.50, "B3-06: subtlety ohPenalty = 0.50")

  check(rAss.whiteShare == 0.42 and rAss.poisonShare == 0.28 and rAss.critMult == 2.30 and rAss.prefersDaggers == true,
    "C1-1: assassination shape")
  check(rCom.whiteShare == 0.50 and rCom.poisonShare == 0.18 and rCom.critMult == 2.15,
    "C1-1: combat shape")
  check(rSub.whiteShare == 0.38 and rSub.poisonShare == 0.14 and rSub.critMult == 2.30,
    "C1-1: subtlety shape")

  check(rAss.hasteScope == "white_and_poison"
    and rCom.hasteScope == "white_and_poison"
    and rSub.hasteScope == "white_and_poison",
    "B3-07: all 3 Rogue specs have hasteScope = white_and_poison")

  -- ReadTotals honors Combat 0.75 vs Assassination/Subtlety 0.50 when unscaling UnitDamage OH.
  _G.UnitAttackPower = function() return 700, 0, 0 end
  _G.GetCritChance = function() return 20 end
  _G.GetSpellCritChance = function() return 10 end
  _G.UnitAttackSpeed = function() return 2.0, 2.0 end
  -- Raw OH total DPS = 75 -> unscaled base:
  --   Combat (0.75): 75/0.75 - 50 = 50
  --   Assassination (0.50): 75/0.50 - 50 = 100
  _G.UnitDamage = function() return 180, 220, 150, 150 end
  P._cachedPhysical = nil
  local tCom = P.ReadTotals(makeSpec("ROGUE", "combat"))
  P._cachedPhysical = nil
  local tAss = P.ReadTotals(makeSpec("ROGUE", "assassination"))
  P._cachedPhysical = nil
  local tSub = P.ReadTotals(makeSpec("ROGUE", "subtlety"))
  check(tCom ~= nil and near(tCom.ohWeaponDps, 50, 1e-6),
    "B3-06: ReadTotals combat uses ohPenalty 0.75 (got " .. tostring(tCom and tCom.ohWeaponDps) .. ")")
  check(tAss ~= nil and near(tAss.ohWeaponDps, 100, 1e-6),
    "B3-06: ReadTotals assassination uses ohPenalty 0.50 (got " .. tostring(tAss and tAss.ohWeaponDps) .. ")")
  check(tSub ~= nil and near(tSub.ohWeaponDps, 100, 1e-6),
    "B3-06: ReadTotals subtlety uses ohPenalty 0.50 (got " .. tostring(tSub and tSub.ohWeaponDps) .. ")")
  check(tCom ~= nil and near(tCom.spellCrit, 10, 1e-6),
    "C1-1: ReadTotals reads Rogue spellCrit (Nature) for poison channel")

  -- computeOutput OH DPS swap: Combat 0.75 values OH DPS higher than Subtlety 0.50 (at comparable poison share).
  local tot = makeTotals({ weaponDps = 50, weaponSpeed = 2.6, ohWeaponDps = 30, ohWeaponSpeed = 1.8 })
  local ohMode = { unmeasured = true, modeledWeapon = true, weaponSlot = "oh" }
  local resCom = P.judge({ WeaponDps = 45, WeaponSpeed = 1.8 }, { WeaponDps = 30, WeaponSpeed = 1.8 },
    makeSpec("ROGUE", "combat"), tot, ohMode)
  local resSub = P.judge({ WeaponDps = 45, WeaponSpeed = 1.8 }, { WeaponDps = 30, WeaponSpeed = 1.8 },
    makeSpec("ROGUE", "subtlety"), tot, ohMode)
  check(resCom ~= nil and resSub ~= nil and resCom.margin > resSub.margin,
    "B3-06: combat (0.75 OH, 0.35 fInst) values OH DPS swap more than subtlety (0.50 OH, 0.45 fInst)")

  -- All 5 wp=="rogue" sites: ranged stat stick ownership in PA + Physical + BestSet
  for _, wk in ipairs({ "assassination", "combat", "subtlety" }) do
    local sp = makeSpec("ROGUE", wk)
    check(PA.owns(sp, "thrown") == true, "C1-1: PA.owns thrown for rogue_" .. wk)
    check(PA.owns(sp, "bow") == true, "C1-1: PA.owns bow for rogue_" .. wk)
    local prof = P.profileFor(sp)
    check(P.wordClass("WeaponDps", prof, { unmeasured = true, rangedStatStick = true }) == "zero",
      "C1-1: Physical RANGED_STAT_STICK_PROFILES includes rogue_" .. wk)
  end

  -- BestSet recognizes all 3 Rogue specs as DW (locks 2H slot 16) and ranged stat sticks.
  local mhSword = { link = "|cff0070dd|Hitem:101:0:0:0:0:0:0:0|h[Test MH]|h|r", equipLoc = "INVTYPE_WEAPON",
    lines = { "Test MH", "One-Hand  Sword", "52 - 78 Damage", "Speed 2.60", "(25.0 damage per second)" } }
  local ohDagger = { link = "|cff0070dd|Hitem:102:0:0:0:0:0:0:0|h[Test OH]|h|r", equipLoc = "INVTYPE_WEAPONOFFHAND",
    lines = { "Test OH", "Off Hand  Dagger", "26 - 38 Damage", "Speed 1.60", "(20.0 damage per second)" } }
  local twoHander = { link = "|cff0070dd|Hitem:103:0:0:0:0:0:0:0|h[Test 2H]|h|r", equipLoc = "INVTYPE_2HWEAPON",
    lines = { "Test 2H", "Two-Hand  Sword", "100 - 150 Damage", "Speed 3.50", "(35.7 damage per second)" } }
  local thrown = { link = "|cff0070dd|Hitem:104:0:0:0:0:0:0:0|h[Test Thrown]|h|r", equipLoc = "INVTYPE_THROWN",
    lines = { "Test Thrown", "Thrown", "10 - 20 Damage", "Speed 2.00", "(7.5 damage per second)", "+5 Agility" } }
  for _, wk in ipairs({ "assassination", "combat", "subtlety" }) do
    local bsRes = BS.FindBestSet({
      spec = makeSpec("ROGUE", wk),
      totals = tot,
      wornBySlot = { [16] = twoHander, [18] = thrown },
      bagItems = { { item = mhSword, bag = 0, slot = 1 }, { item = ohDagger, bag = 0, slot = 2 } },
    })
    check(type(bsRes) == "table" and bsRes.lockedSlots and bsRes.lockedSlots[16] == "weapon_locked",
      "C1-1: BestSet isRogueDW locks 2H slot 16 for rogue_" .. wk)
  end
  for _, wk in ipairs({ "assassination", "combat", "subtlety" }) do
    local bsRes = BS.FindBestSet({
      spec = makeSpec("ROGUE", wk),
      totals = tot,
      wornBySlot = { [16] = mhSword, [17] = ohDagger, [18] = thrown },
      bagItems = {},
    })
    check(type(bsRes) == "table" and bsRes.lockedSlots and bsRes.lockedSlots[18] == nil,
      "C1-1: BestSet RANGED_STAT_STICK_PROFILES unlocks slot 18 for rogue_" .. wk)
  end
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 2. B3-07: Rogue haste scoping (white + poison only, NOT yellow Energy strikes)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local tot = makeTotals({ haste = 0, hit = 8, spellHit = 0, crit = 20, spellCrit = 10 })
  -- +10% Haste (100 rating)
  local rAss = P.judge({ Haste = 100 }, {}, makeSpec("ROGUE", "assassination"), tot)
  local rCom = P.judge({ Haste = 100 }, {}, makeSpec("ROGUE", "combat"), tot)
  local rSub = P.judge({ Haste = 100 }, {}, makeSpec("ROGUE", "subtlety"), tot)
  local rArm = P.judge({ Haste = 100 }, {}, makeSpec("WARRIOR", "arms"), tot)
  check(rAss ~= nil and rCom ~= nil and rSub ~= nil and rArm ~= nil, "B3-07: haste judges all 4")
  -- Effective haste weight = margin / 0.10. Non-rogue Arms is 0.75; Rogues are ~0.45-0.59 (well below 0.75).
  local wAss = rAss.margin / 0.10
  local wCom = rCom.margin / 0.10
  local wSub = rSub.margin / 0.10
  local wArm = rArm.margin / 0.10
  check(near(wArm, 0.75, 1e-4), "B3-07: Arms effective haste weight stays 0.75 (got " .. tostring(wArm) .. ")")
  check(wAss > 0.45 and wAss < 0.65, "B3-07: Ass effective haste weight in white+poison range (got " .. tostring(wAss) .. ")")
  check(wCom > 0.45 and wCom < 0.65, "B3-07: Combat effective haste weight in white+poison range (got " .. tostring(wCom) .. ")")
  check(wSub > 0.40 and wSub < 0.55, "B3-07: Subtlety effective haste weight in white+poison range (got " .. tostring(wSub) .. ")")
  check(wSub < wAss and wSub < wCom, "B3-07: Subtlety (lowest white+poison share) has lowest haste weight")
  -- Perturbation band uses 0.80 / 1.00 for Rogue (asymmetric, non-zero spread from 0.80)
  check(rCom.band > 0 and rCom.bandSource == "haste scaling -20%",
    "B3-07: Rogue haste band driven by haste scaling -20% (got " .. tostring(rCom.bandSource) .. ")")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 3. C1-1: Poison channel (spell hit without dodge, 1.50x crit excl. Agi-crit)
-- ═══════════════════════════════════════════════════════════════════════════
do
  local tot = makeTotals({ attackPower = 900, weaponDps = 45, hit = 8, spellHit = 0, expertise = 0, crit = 20, spellCrit = 10 })
  -- Expertise reduces melee dodge ONLY, NOT poison -> Assassination (28% poison) gains LESS from Expertise than Arms (0% poison).
  local eAss = P.judge({ Expertise = 5 }, {}, makeSpec("ROGUE", "assassination"), tot)
  local eSub = P.judge({ Expertise = 5 }, {}, makeSpec("ROGUE", "subtlety"), tot)
  check(eAss ~= nil and eSub ~= nil and eAss.margin < eSub.margin,
    "C1-1: Assassination (28% poison) gains less from Expertise than Subtlety (14% poison)")
  check(eAss.breakdown ~= nil and eAss.breakdown.terms.poison == 0,
    "C1-1: Expertise does NOT move poison term")

  -- Agility crit is EXCLUDED from poison crit (poison crit stays at baseSpellCrit = 10%).
  local agiAss = P.judge({ Agility = 29 }, {}, makeSpec("ROGUE", "assassination"), tot)
  local apAss = P.judge({ AttackPower = 29 }, {}, makeSpec("ROGUE", "assassination"), tot)
  check(agiAss ~= nil and apAss ~= nil and agiAss.margin > apAss.margin,
    "C1-1: Agility beats equal AP (gives melee crit)")
  -- Compare poison DPS delta between +29 Agi and +29 AP: must be IDENTICAL (Agi does NOT crit poison!).
  local scAss = P.prepareScorer(makeSpec("ROGUE", "assassination"), tot)
  local _, mAgi = scAss.scoreDelta({ Agility = 29 })
  local _, mAP  = scAss.scoreDelta({ AttackPower = 29 })
  check(mAgi ~= nil and mAP ~= nil and near(mAgi.poisonDps, mAP.poisonDps, 1e-9),
    "C1-1: poisonDps excludes Agility crit (Agi " .. tostring(mAgi and mAgi.poisonDps)
    .. " vs AP " .. tostring(mAP and mAP.poisonDps) .. ")")

  -- Item Crit (+14 rating = +1% crit) DOES raise poison crit at 1.50x!
  local _, mBase = scAss.scoreDelta({})
  local _, mCrit = scAss.scoreDelta({ Crit = 14 })
  check(near(mCrit.mPoisonCrit, 1 + 0.11 * 0.50, 1e-9),
    "C1-1: item Crit raises mPoisonCrit 10% -> 11% at 1.50x (got " .. tostring(mCrit.mPoisonCrit) .. ")")
  check(mCrit.poisonDps > mBase.poisonDps, "C1-1: item Crit raises poisonDps")

  -- Spell hit: Hit rating raises poison pSpellHit (raid spell base miss 17%)
  local _, mHit = scAss.scoreDelta({ Hit = 10 })
  check(near(mBase.pSpellHit, 0.83, 1e-9) and near(mHit.pSpellHit, 0.84, 1e-9),
    "C1-1: Hit moves poison pSpellHit from 0.83 to 0.84 on raid boss")

  -- Poison share perturbations fire on Rogue
  local scEval = scAss.evaluateDelta({ Hit = 10 })
  check(scEval ~= nil and scEval.band > 0, "C1-1: Rogue scorer evaluates poison share perturbation band")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 4. C1-12: WeaponSkill global unmeasured (45 unmeasured, 4 weapon words)
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(#P.UNMEASURED_ORDER == 45, "C1-12: UNMEASURED_ORDER has 45 words (got " .. #P.UNMEASURED_ORDER .. ")")
  check(P.UNMEASURED.WeaponSkill == true, "C1-12: P.UNMEASURED.WeaponSkill == true")
  check(P.WEAPON_WORDS.WeaponSkill == nil, "C1-12: WeaponSkill removed from P.WEAPON_WORDS")
  local wc = 0
  for _ in pairs(P.WEAPON_WORDS) do wc = wc + 1 end
  check(wc == 4, "C1-12: P.WEAPON_WORDS has 4 words (got " .. wc .. ")")
  local prof = P.profileFor(makeSpec("WARRIOR", "arms"))
  check(P.wordClass("WeaponSkill", prof, { unmeasured = true }) == "unmeasured",
    "C1-12: WeaponSkill classifies as unmeasured under mode")
  check(P.wordClass("WeaponSkill", prof) == "refused",
    "C1-12: WeaponSkill stays refused without mode")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 5. B3-11: Aimed Shot rank 1 flat = 42
-- ═══════════════════════════════════════════════════════════════════════════
do
  check(P.AIMED_SHOT_RANKS[1].flat == 42, "B3-11: AIMED_SHOT_RANKS[1].flat == 42")
  check(P.aimedShotFlat(20) == 42, "B3-11: aimedShotFlat(20) == 42")
  check(P.aimedShotFlat(28) == 70 and P.aimedShotFlat(36) == 115
    and P.aimedShotFlat(44) == 185 and P.aimedShotFlat(52) == 260
    and P.aimedShotFlat(60) == 350, "B3-11: ranks 2-6 preserved")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 6. B3-12, B3-13, B3-14, B3-15, C1-3: Hunter depth
-- ═══════════════════════════════════════════════════════════════════════════
do
  local hBM = P.SPEC_PROFILES.HUNTER.beast_mastery
  local hMM = P.SPEC_PROFILES.HUNTER.marksmanship
  local hSV = P.SPEC_PROFILES.HUNTER.survival

  -- B3-12: BM apPerInt = 1.0 + carefulAimRank override
  check(hBM.apPerInt == 1.0, "B3-12: BM default apPerInt = 1.0")
  check(hMM.apPerInt == 1.0, "B3-12: MM default apPerInt = 1.0")
  check(hSV.apPerInt == nil, "B3-12: SV default apPerInt = nil")
  local tot = makeTotals({ attackPower = 1000, weaponDps = 50, weaponSpeed = 2.8, crit = 25, hit = 8 })
  local bmCA0 = P.judge({ Intellect = 20 }, {}, makeSpec("HUNTER", "beast_mastery", { carefulAimRank = 0 }), tot)
  local bmCA3 = P.judge({ Intellect = 20 }, {}, makeSpec("HUNTER", "beast_mastery", { carefulAimRank = 3 }), tot)
  local bmCA5 = P.judge({ Intellect = 20 }, {}, makeSpec("HUNTER", "beast_mastery"), tot)
  check(bmCA0 ~= nil and near(bmCA0.margin, 0, 1e-9), "B3-12: BM carefulAimRank=0 gives 0 Int->AP")
  check(bmCA3 ~= nil and bmCA5 ~= nil and bmCA3.margin > 0 and bmCA3.margin < bmCA5.margin,
    "B3-12: BM carefulAimRank=3 scales 60% of 5/5")
  local mmCA2 = P.judge({ Intellect = 20 }, {}, makeSpec("HUNTER", "marksmanship", { carefulAimRank = 2 }), tot)
  local mmCA5 = P.judge({ Intellect = 20 }, {}, makeSpec("HUNTER", "marksmanship"), tot)
  check(mmCA2 ~= nil and mmCA5 ~= nil and mmCA2.margin < mmCA5.margin,
    "B3-12: MM carefulAimRank=2 overrides baked 5/5")
  local svCA0 = P.judge({ Intellect = 20 }, {}, makeSpec("HUNTER", "survival"), tot, { unmeasured = true })
  local svCA5 = P.judge({ Intellect = 20 }, {}, makeSpec("HUNTER", "survival", { carefulAimRank = 5 }), tot)
  check(svCA0 ~= nil and svCA0.ignored[1] == "Intellect", "B3-12: SV omits Int without carefulAimRank")
  check(svCA5 ~= nil and svCA5.margin > 0, "B3-12: SV prices Int when carefulAimRank > 0")
  -- Regression: Survival spec without spec.weightsKey (resolved via Verdict.weightsKeyFor) + carefulAimRank = 0
  -- must keep Intellect unmeasured (nil), NOT priced at 0.
  local savedWKF = V.weightsKeyFor
  V.weightsKeyFor = function(sp) if sp.class == "HUNTER" then return "survival" end return savedWKF(sp) end
  local svNoKey = { class = "HUNTER", context = "raid", level = 60, role = "melee", clientRole = "DAMAGER", carefulAimRank = 0 }
  local svNoKeyUnm = P.judge({ Intellect = 20 }, {}, svNoKey, tot, { unmeasured = true })
  local svNoKeyRef, _, svNoKeyCause = P.judge({ Intellect = 20 }, {}, svNoKey, tot)
  V.weightsKeyFor = savedWKF
  check(svNoKeyUnm ~= nil and svNoKeyUnm.ignored[1] == "Intellect",
    "B3-12: SV without weightsKey + carefulAimRank=0 keeps Intellect unmeasured")
  check(svNoKeyRef == nil and svNoKeyCause == "moves_unpriced",
    "B3-12: SV without weightsKey + carefulAimRank=0 refuses Intellect on 4-arg path")

  -- B3-13: Mortal Shots ranged critMult = 2.30 + override
  check(hBM.critMult == 2.30 and hMM.critMult == 2.30, "B3-13: BM & MM critMult = 2.30")
  local mmMS0 = P.judge({ Crit = 28 }, {}, makeSpec("HUNTER", "marksmanship", { mortalShotsRank = 0 }), tot)
  local mmMS5 = P.judge({ Crit = 28 }, {}, makeSpec("HUNTER", "marksmanship"), tot)
  check(mmMS0 ~= nil and mmMS5 ~= nil and mmMS5.margin > mmMS0.margin,
    "B3-13: MM Mortal Shots 5/5 (2.30) beats 0/5 (2.00) on crit")

  -- B3-14: Predator's Edge both halves on melee/DW Survival
  check(hSV.critMult == 2.30 and hSV.ohPenalty == 0.75, "B3-14: SV default critMult = 2.30, ohPenalty = 0.75")
  local svPE0 = P.judge({ Crit = 28 }, {}, makeSpec("HUNTER", "survival", { predatorsEdgeRank = 0 }), tot)
  local svPE5 = P.judge({ Crit = 28 }, {}, makeSpec("HUNTER", "survival"), tot)
  check(svPE0 ~= nil and svPE5 ~= nil and svPE5.margin > svPE0.margin,
    "B3-14: SV Predator's Edge 5/5 (2.30) beats 0/5 (2.00) on crit")
  local ohMode = { unmeasured = true, modeledWeapon = true, weaponSlot = "oh" }
  local svOh0 = P.judge({ WeaponDps = 45, WeaponSpeed = 1.8 }, { WeaponDps = 30, WeaponSpeed = 1.8 },
    makeSpec("HUNTER", "survival", { predatorsEdgeRank = 0 }), tot, ohMode)
  local svOh5 = P.judge({ WeaponDps = 45, WeaponSpeed = 1.8 }, { WeaponDps = 30, WeaponSpeed = 1.8 },
    makeSpec("HUNTER", "survival"), tot, ohMode)
  check(svOh0 ~= nil and svOh5 ~= nil and svOh5.margin > svOh0.margin,
    "B3-14: SV Predator's Edge 5/5 (0.75 OH) beats 0/5 (0.50 OH) on OH swap")

  -- B3-15: Lone Wolf 0.15 + pet suppression
  check(P.LONE_WOLF_BONUS == 0.15, "B3-15: P.LONE_WOLF_BONUS == 0.15")
  local scBM = P.prepareScorer(makeSpec("HUNTER", "beast_mastery"), tot)
  local scLW = P.prepareScorer(makeSpec("HUNTER", "beast_mastery", { loneWolfRank = 1 }), tot)
  local scNP = P.prepareScorer(makeSpec("HUNTER", "beast_mastery", { noPet = true }), tot)
  local _, bmMeta = scBM.scoreDelta({})
  local _, lwMeta = scLW.scoreDelta({})
  local _, npMeta = scNP.scoreDelta({})
  check(bmMeta.petDps > 0, "B3-15: BM default has positive petDps")
  check(lwMeta.petDps == 0, "B3-15: loneWolfRank=1 suppresses BM petDps to 0")
  check(npMeta.petDps == 0, "B3-15: noPet=true suppresses BM petDps to 0")
  check(near(lwMeta.meleeDps, npMeta.meleeDps * 1.15, 1e-6),
    "B3-15: loneWolfRank=1 applies 1.15x Lone Wolf bonus")

  -- C1-3: BM pet band (weapon DPS/speed scale only 1-petShare; pet inherits pYellowHit + petApScale*dAP)
  local wMode = { unmeasured = true, modeledWeapon = true }
  local bmW = P.judge({ WeaponDps = 60, WeaponSpeed = 2.8 }, { WeaponDps = 50, WeaponSpeed = 2.8 },
    makeSpec("HUNTER", "beast_mastery"), tot, wMode)
  local mmW = P.judge({ WeaponDps = 60, WeaponSpeed = 2.8 }, { WeaponDps = 50, WeaponSpeed = 2.8 },
    makeSpec("HUNTER", "marksmanship"), tot, wMode)
  check(bmW ~= nil and mmW ~= nil and bmW.margin < mmW.margin,
    "C1-3: BM (30% pet share) gains less than MM from pure weapon DPS upgrade")
  local _, bmAp0 = scBM.scoreDelta({})
  local _, bmAp1 = scBM.scoreDelta({ AttackPower = 100 })
  check(bmAp1.petDps > bmAp0.petDps, "C1-3: BM pet scales with petApScale * dAP")
  local totLowHit = makeTotals({ attackPower = 1000, weaponDps = 50, weaponSpeed = 2.8, crit = 25, hit = 0 })
  local scBMLow = P.prepareScorer(makeSpec("HUNTER", "beast_mastery"), totLowHit,
    { unmeasured = true, modeledWeapon = true })
  local _, bmH0 = scBMLow.scoreDelta({})
  local _, bmH1 = scBMLow.scoreDelta({ Hit = 10 })
  check(bmH1.petDps > bmH0.petDps, "C1-3: BM pet gains from Hit when under ranged cap")
  local bmEv = scBMLow.evaluateDelta({ WeaponDps = 5 })
  check(bmEv ~= nil and (bmEv.bandSource == "BM pet share high" or bmEv.bandSource == "BM pet share low"),
    "C1-3: BM weapon swap band driven by pet share perturbation (got " .. tostring(bmEv and bmEv.bandSource) .. ")")

  -- C1-3: Survival melee/DW default + ranged stance override
  check(hSV.weaponProfile == "hunter_survival" and hSV.ranged == false
    and hSV.canDW == true and hSV.dualWield == true
    and hSV.apPerStr == 1 and hSV.apPerAgi == 1 and hSV.agiPerCrit60 == 53
    and hSV.whiteShare == 0.45 and hSV.weapon1A == true,
    "C1-3: hunter_survival default melee/DW shape")
  local svRangedSpec = makeSpec("HUNTER", "survival", { survivalStance = "ranged" })
  local svRangedProf = P.profileFor(svRangedSpec)
  check(svRangedProf.ranged == true and svRangedProf.weaponProfile == "hunter"
    and svRangedProf.apPerStr == 0 and svRangedProf.apPerAgi == 2 and svRangedProf.critMult == 2.30,
    "C1-3: Survival ranged stance resolves cleanly")
  check(PA.owns(makeSpec("HUNTER", "survival"), "thrown") == true, "C1-3: PA.owns thrown for hunter_survival")
  check(PA.owns(makeSpec("HUNTER", "survival"), "bow") == true, "C1-3: PA.owns bow for hunter_survival")
  check(P.wordClass("WeaponDps", hSV, { unmeasured = true, rangedStatStick = true }) == "zero",
    "C1-3: Physical RANGED_STAT_STICK_PROFILES includes hunter_survival")

  -- BestSet allows 2H <-> DW cross-config melee for hunter_survival
  local twoH = { link = "|cff0070dd|Hitem:201:0:0:0:0:0:0:0|h[Surv 2H]|h|r", equipLoc = "INVTYPE_2HWEAPON",
    lines = { "Surv 2H", "Two-Hand  Polearm", "100 - 150 Damage", "Speed 3.50", "(35.7 damage per second)" } }
  local mh1H = { link = "|cff0070dd|Hitem:202:0:0:0:0:0:0:0|h[Surv MH]|h|r", equipLoc = "INVTYPE_WEAPON",
    lines = { "Surv MH", "One-Hand  Axe", "52 - 78 Damage", "Speed 2.60", "(25.0 damage per second)" } }
  local oh1H = { link = "|cff0070dd|Hitem:203:0:0:0:0:0:0:0|h[Surv OH]|h|r", equipLoc = "INVTYPE_WEAPONOFFHAND",
    lines = { "Surv OH", "Off Hand  Axe", "40 - 60 Damage", "Speed 2.00", "(25.0 damage per second)" } }
  local bsSv = BS.FindBestSet({
    spec = makeSpec("HUNTER", "survival"),
    totals = tot,
    wornBySlot = { [16] = twoH },
    bagItems = { { item = mh1H, bag = 0, slot = 1 }, { item = oh1H, bag = 0, slot = 2 } },
  })
  check(type(bsSv) == "table" and bsSv.lockedSlots and bsSv.lockedSlots[16] == nil,
    "C1-3: BestSet isCrossConfigMelee unlocks 2H slot 16 for hunter_survival")
  local svThrown = { link = "|cff0070dd|Hitem:204:0:0:0:0:0:0:0|h[Surv Thrown]|h|r", equipLoc = "INVTYPE_THROWN",
    lines = { "Surv Thrown", "Thrown", "10 - 20 Damage", "Speed 2.00", "(7.5 damage per second)", "+5 Agility" } }
  local bsSv18 = BS.FindBestSet({
    spec = makeSpec("HUNTER", "survival"),
    totals = tot,
    wornBySlot = { [16] = twoH, [18] = svThrown },
    bagItems = {},
  })
  check(type(bsSv18) == "table" and bsSv18.lockedSlots and bsSv18.lockedSlots[18] == nil,
    "C1-3: BestSet RANGED_STAT_STICK_PROFILES unlocks slot 18 for hunter_survival")

  -- TruthLayer.critChannelFor
  check(TL.critChannelFor("HUNTER", makeSpec("HUNTER", "survival")) == "melee",
    "C1-3: TruthLayer.critChannelFor HUNTER survival -> melee")
  check(TL.critChannelFor("HUNTER", makeSpec("HUNTER", "survival", { survivalStance = "ranged" })) == "ranged",
    "C1-3: TruthLayer.critChannelFor HUNTER survival ranged -> ranged")
  -- Regression: Survival spec with NO explicit weightsKey (resolved via Physical.profileFor -> Verdict.weightsKeyFor)
  local savedWKF = V.weightsKeyFor
  V.weightsKeyFor = function(sp) if sp.class == "HUNTER" then return "survival" end return savedWKF(sp) end
  local svNoKeyMelee = { class = "HUNTER", context = "raid", level = 60, role = "melee", clientRole = "DAMAGER" }
  local svNoKeyRanged = { class = "HUNTER", context = "raid", level = 60, role = "melee", clientRole = "DAMAGER", survivalStance = "ranged" }
  local chNoKeyMelee = TL.critChannelFor("HUNTER", svNoKeyMelee)
  local chNoKeyRanged = TL.critChannelFor("HUNTER", svNoKeyRanged)
  V.weightsKeyFor = savedWKF
  check(chNoKeyMelee == "melee",
    "C1-3: TruthLayer.critChannelFor HUNTER survival (no weightsKey) -> melee")
  check(chNoKeyRanged == "ranged",
    "C1-3: TruthLayer.critChannelFor HUNTER survival ranged (no weightsKey) -> ranged")
  check(TL.critChannelFor("HUNTER", makeSpec("HUNTER", "beast_mastery")) == "ranged",
    "C1-3: TruthLayer.critChannelFor HUNTER BM -> ranged")
  check(TL.critChannelFor("HUNTER", makeSpec("HUNTER", "marksmanship")) == "ranged",
    "C1-3: TruthLayer.critChannelFor HUNTER MM -> ranged")
  check(TL.critChannelFor("HUNTER") == "ranged",
    "C1-3: TruthLayer.critChannelFor HUNTER (no spec) -> ranged")
end

-- ═══════════════════════════════════════════════════════════════════════════
-- 7. C1-4: No talent APIs or Surefooted read in Physical.lua
-- ═══════════════════════════════════════════════════════════════════════════
do
  local f = assert(io.open(MODELS .. "Physical.lua", "rb"))
  local srcText = f:read("*a")
  f:close()
  local codeLines = {}
  for line in srcText:gmatch("[^\r\n]+") do
    local trimmed = line:match("^%s*(.-)$")
    if trimmed:sub(1, 2) ~= "--" then
      codeLines[#codeLines + 1] = line:gsub("%-%-.*$", "")
    end
  end
  local codeText = table.concat(codeLines, "\n")
  check(not codeText:find('rawget(_G, "C_Traits")', 1, true)
    and not codeText:find("C_Traits%.", 1, false), "C1-4: no C_Traits call in Physical.lua")
  check(not codeText:find("GetNodeInfo", 1, true), "C1-4: no GetNodeInfo call in Physical.lua")
  check(not codeText:find("GetTalentInfo", 1, true), "C1-4: no GetTalentInfo call in Physical.lua")
  check(not codeText:find("GetNumTalentTabs", 1, true), "C1-4: no GetNumTalentTabs call in Physical.lua")
  check(not codeText:find("surefootedRank", 1, true), "C1-4: no surefootedRank read in Physical.lua")
end

io.stdout:write(string.format("physical_rogue_hunter_depth_spec: %d checks, %d failed\n", checks, failed))
os.exit(failed == 0 and 0 or 1)
